#include "SceneSoundtrack.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkReply>
#include <QRegularExpression>
#include <chrono>
#include <mutex>

namespace {
constexpr int maxBytes = 256 * 1024;
using Clock = std::chrono::steady_clock;
std::mutex rateMutex;
Clock::time_point nextRequest;

// MusicBrainz limits the whole client to an average of one request per second.
// Recheck at dispatch so cancellation never leaves queued reservations behind.
int delayMs()
{
    std::lock_guard lock(rateMutex);
    const auto now = Clock::now();
    if (now < nextRequest)
        return int(std::chrono::ceil<std::chrono::milliseconds>(nextRequest - now).count());
    nextRequest = now + std::chrono::milliseconds(1100);
    return 0;
}

QString englishName(const QJsonObject &obj, const QString &fallback)
{
    for (const auto &entry : obj.value("aliases").toArray()) {
        const auto alias = entry.toObject();
        const auto name = alias.value("name").toString().simplified();
        if (alias.value("primary").toBool() && alias.value("locale") == "en" && !name.isEmpty())
            return name;
    }
    return fallback.simplified();
}
}

SceneSoundtrack::SceneSoundtrack(QObject *parent) : QObject(parent)
{
    m_timer.setSingleShot(true);
    m_timer.setTimerType(Qt::PreciseTimer);
    connect(&m_timer, &QTimer::timeout, this, &SceneSoundtrack::request);
}

SceneSoundtrack::~SceneSoundtrack()
{
    cancel();
}

void SceneSoundtrack::cancel()
{
    m_timer.stop();
    if (m_reply) {
        disconnect(m_reply, nullptr, this, nullptr);
        m_reply->abort();
        m_reply->deleteLater();
        m_reply.clear();
    }
    m_group.clear();
    m_linkedTitle.clear();
    m_search.clear();
    m_resource.clear();
}

void SceneSoundtrack::lookup(const QString &mediaId, const QVariantMap &metadata)
{
    cancel();
    static const QRegularExpression imdb(QStringLiteral(R"(\A(tt[0-9]{5,12})(?::[0-9]+:[0-9]+)?\z)"));
    const auto id = imdb.match(mediaId).captured(1);
    if (id.isEmpty() || metadata.value("id").toString() != id) {
        Q_EMIT finished({});
        return;
    }
    m_resource = QStringLiteral("https://www.imdb.com/title/%1/").arg(id);
    // Only a catalogue name can seed a user-initiated search. The player's
    // display title may instead be a filename or a private stream URL.
    const auto name = metadata.value("name").toString().simplified();
    static const QRegularExpression unsafe(
        R"([/\\<>]|[?&][^ ]+=|\.(?:mkv|mp4|avi|mov|webm|m4v|ts|m3u8)$)",
        QRegularExpression::CaseInsensitiveOption);
    if (!name.isEmpty() && name.size() <= 160 && !unsafe.match(name).hasMatch())
        m_search = name + QStringLiteral(" soundtrack");
    if (const auto *hit = m_cache.object(m_resource)) {
        complete(*hit, false);
        return;
    }
    m_timer.start(0);
}

void SceneSoundtrack::complete(QVariantMap album, bool cache)
{
    if (cache)
        m_cache.insert(m_resource, new QVariantMap(album));
    // Negative cache entries must never retain a caller's search text.
    if (album.isEmpty() && !m_search.isEmpty())
        album.insert("query", m_search);
    cancel();
    Q_EMIT finished(album);
}

void SceneSoundtrack::unavailable()
{
    // An exact IMDb relation can seed a search even if the follow-up
    // request failed. Its title alone does not confirm a soundtrack.
    if (!m_linkedTitle.isEmpty())
        m_search = m_linkedTitle;
    complete({}, false);
}

void SceneSoundtrack::request()
{
    if (const int wait = delayMs()) {
        if (wait > 1100)
            unavailable(); // Backoff in effect. Leave the UI responsive.
        else
            m_timer.start(wait);
        return;
    }
    const QByteArray path = m_group.isEmpty()
        ? "url?resource=" + QUrl::toPercentEncoding(m_resource) + "&inc=release-group-rels"
        : "release-group/" + m_group.toLatin1() + "?inc=artist-credits";
    QNetworkRequest req(QUrl::fromEncoded("https://musicbrainz.org/ws/2/" + path + "&fmt=json"));
    req.setRawHeader("Accept", "application/json");
    req.setRawHeader("User-Agent", "Colosseum/1.9 (https://github.com/kingoftheseas56/Colosseum)");
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
    req.setTransferTimeout(8000);
    auto *reply = m_network.get(req);
    m_reply = reply;
    reply->setReadBufferSize(maxBytes + 1);
    connect(reply, &QNetworkReply::readyRead, reply, [reply] {
        if (reply->bytesAvailable() > maxBytes)
            reply->abort();
    });
    connect(reply, &QNetworkReply::finished, this, [this, reply] {
        m_reply.clear();
        reply->deleteLater();
        const auto status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        if (status == 429 || status == 503) {
            std::lock_guard lock(rateMutex);
            const int seconds = qBound(30, reply->rawHeader("Retry-After").toInt(), 3600);
            nextRequest = Clock::now() + std::chrono::seconds(seconds);
        }
        if (status != 200 || reply->error() != QNetworkReply::NoError
            || reply->bytesAvailable() > maxBytes || !reply->rawHeader("Content-Type").contains("json")) {
            qDebug() << "Scene MusicBrainz" << (m_group.isEmpty() ? "links" : "album")
                     << "HTTP" << status << "network error" << int(reply->error());
            if (status == 404)
                complete({}, true);
            else
                unavailable();
            return;
        }
        receive(QJsonDocument::fromJson(reply->readAll()).object());
    });
}

void SceneSoundtrack::receive(const QJsonObject &payload)
{
    if (m_group.isEmpty()) {
        // Never guess from similar titles, dates or search scores. Require one
        // distinct release group explicitly linked to this exact IMDb URL.
        if (payload.value("resource") != m_resource || !payload.value("relations").isArray()) {
            complete({}, false);
            return;
        }
        static const QRegularExpression mbid(QStringLiteral(
            R"(\A[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\z)"));
        for (const auto &entry : payload.value("relations").toArray()) {
            const auto rel = entry.toObject();
            if (rel.value("type") != "IMDb" || rel.value("target-type") != "release_group"
                || rel.value("ended").toBool())
                continue;
            const auto id = rel.value("release_group").toObject().value("id").toString();
            if (!mbid.match(id).hasMatch() || (!m_group.isEmpty() && id != m_group)) {
                complete({}, true);
                return;
            }
            m_group = id;
            m_linkedTitle = rel.value("release_group").toObject().value("title").toString().simplified();
            if (m_linkedTitle.size() > 240)
                m_linkedTitle.clear();
        }
        if (m_group.isEmpty())
            complete({}, true);
        else
            m_timer.start(0);
        return;
    }
    if (payload.value("id") != m_group) {
        complete({}, false);
        return;
    }
    const auto title = englishName(payload, payload.value("title").toString());
    QString artist;
    for (const auto &entry : payload.value("artist-credit").toArray()) {
        const auto credit = entry.toObject();
        artist += englishName(credit.value("artist").toObject(), credit.value("name").toString())
                  + credit.value("joinphrase").toString();
    }
    artist = artist.simplified();
    if (payload.value("primary-type") != "Album"
        || !payload.value("secondary-types").toArray().contains(QStringLiteral("Soundtrack"))
        || title.isEmpty() || artist.isEmpty()) {
        complete({}, true);
        return;
    }
    complete({{"title", title}, {"artist", artist}, {"source", "MusicBrainz"},
              {"sourceUrl", QStringLiteral("https://musicbrainz.org/release-group/") + m_group},
              {"query", title + " " + artist}}, true);
}
