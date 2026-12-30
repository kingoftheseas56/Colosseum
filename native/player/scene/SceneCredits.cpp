#include "SceneCredits.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkReply>
#include <QRegularExpression>
#include <QSet>
#include <QTimer>
#include <algorithm>

namespace {
constexpr int maxBytes = 1024 * 1024;
constexpr int maxRows = 32;
const QRegularExpression titlePattern(QStringLiteral(
    R"(^(tt[0-9]{5,12}|tmdb:movie:[1-9][0-9]{0,8}|tvdb:tv:[1-9][0-9]{0,8})(?::([0-9]{1,4}):([0-9]{1,5}))?\z)"));

bool animated(const QVariantList &genres)
{
    for (const auto &genre : genres) {
        const auto name = genre.toMap().value("name", genre).toString().trimmed();
        if (name.compare("Animation", Qt::CaseInsensitive) == 0
            || name.compare("Anime", Qt::CaseInsensitive) == 0)
            return true;
    }
    return false;
}

QVariantList portraits(const QJsonArray &items, bool movie, const QVariantList &regular = {})
{
    static const QRegularExpression tvImage(QStringLiteral(
        R"(^https://static[0-9]*\.tvmaze\.com/uploads/images/medium_portrait/[0-9]+/[0-9]+\.jpg\z)"));
    static const QRegularExpression movieImage(QStringLiteral(R"(^/[a-zA-Z0-9_-]+\.jpg\z)"));
    QSet<QString> seen;
    QVariantList rows;
    for (const auto &item : items) {
        const auto credit = item.toObject();
        if (credit.value("voice").toBool() || credit.value("self").toBool()) continue;
        const auto person = movie ? credit : credit.value("person").toObject();
        const auto role = movie ? credit.value("character").toString()
                                : credit.value("character").toObject().value("name").toString();
        const auto name = person.value("name").toString().trimmed();
        const int number = person.value("id").toInt();
        if (number <= 0 || name.isEmpty() || name.size() > 160 || role.size() > 256
            || role.contains("(voice)", Qt::CaseInsensitive)) continue;
        const auto id = (movie ? QStringLiteral("tmdb:") : QStringLiteral("tvmaze:")) + QString::number(number);
        if (seen.contains(id)) continue;
        auto art = person.value("image").toObject().value("medium").toString();
        if (movie) {
            const auto profile = person.value("profile_path").toString();
            if (!movieImage.match(profile).hasMatch()) continue;
            art = QStringLiteral("https://image.tmdb.org/t/p/w185") + profile;
        } else if (!tvImage.match(art).hasMatch()) {
            continue;
        }
        seen.insert(id);
        rows.append(QVariantMap{{"id", id}, {"name", name}, {"character", role}, {"portrait", art}});
        if (rows.size() == maxRows) break;
    }
    // An episode role wins over a different series role for the same person.
    for (const auto &row : regular) {
        if (rows.size() == maxRows) break;
        if (!seen.contains(row.toMap().value("id").toString())) rows.append(row);
    }
    return rows;
}
}

SceneCredits::SceneCredits(QObject *parent) : QObject(parent), m_network(new QNetworkAccessManager(this)) {}
SceneCredits::SceneCredits(QNetworkAccessManager &network, QObject *parent) : QObject(parent), m_network(&network) {}

void SceneCredits::cancel()
{
    if (m_reply) {
        disconnect(m_reply, nullptr, this, nullptr);
        m_reply->abort();
        m_reply->deleteLater();
        m_reply.clear();
    }
    m_regular.clear();
    m_portrait = 0;
}

QCache<QString, SceneCredits::Gallery> &SceneCredits::cache()
{
    // The popover is destroyed on close. Keep only public credits across opens,
    // and isolate injected transports from the real provider's results.
    static thread_local QCache<QString, Gallery> shared(64);
    return m_network->parent() == this ? shared : m_injectedCache;
}

const SceneCredits::Gallery *SceneCredits::cached(const QString &key)
{
    const auto *entry = cache().object(key);
    if (entry && !entry->age.hasExpired(6 * 60 * 60 * 1000)) return entry;
    cache().remove(key);
    return nullptr;
}

void SceneCredits::remember(const QString &key, const QVariantList &rows)
{
    if (rows.isEmpty()) return;
    auto *entry = new Gallery{m_id, rows, {}};
    entry->age.start();
    cache().insert(key, entry);
}

void SceneCredits::fail(const QString &message)
{
    if (!m_regular.isEmpty()) {
        publish(m_regular);
        return;
    }
    Q_EMIT finished({}, {}, {}, message);
}

void SceneCredits::publish(QVariantList rows)
{
    if (rows.isEmpty()) {
        fail(tr("No usable cast portraits for this title."));
        return;
    }
    if (rows.first().toMap().value("displayOnly").toBool()) {
        Q_EMIT finished(rows, "TVmaze", QUrl("https://www.tvmaze.com/"), {});
        return;
    }
    const auto url = m_movie ? QStringLiteral("https://www.themoviedb.org/movie/%1")
                             : QStringLiteral("https://www.tvmaze.com/shows/%1");
    Q_EMIT finished(rows, m_movie ? QStringLiteral("TMDB") : QStringLiteral("TVmaze"), QUrl(url.arg(m_id)), {});
}

void SceneCredits::load(const QString &mediaId, const QVariantMap &metadata)
{
    cancel();
    const auto match = titlePattern.match(mediaId);
    m_root = match.captured(1);
    m_tvdb = m_root.startsWith("tvdb:tv:") ? m_root.section(':', 2).toInt() : 0;
    const int tmdb = m_root.startsWith("tmdb:movie:") ? m_root.section(':', 2).toInt() : 0;
    const auto type = metadata.value("type").toString();
    const auto root = metadata.value("id").toString();
    const bool numbered = match.capturedStart(2) >= 0;
    m_movie = !numbered && type == "movie";
    if (!match.hasMatch() || (!root.isEmpty() && root != m_root)
        || (tmdb && !m_movie) || (m_tvdb && m_movie)
        || (!m_movie && type != "series" && !(numbered && type.isEmpty()))
        || (!numbered && root.isEmpty())) {
        fail(tr("No verified cast gallery for this title."));
        return;
    }
    if (animated(metadata.value("genres").toList()) || animated(metadata.value("genre").toList())
        || animated({metadata.value("genre"), metadata.value("genres")})) {
        fail(tr("Face matching is off for animation."));
        return;
    }

    m_season = numbered ? match.captured(2).toInt() : -1;
    m_number = numbered ? match.captured(3).toInt() : -1;
    m_key = (m_movie ? QStringLiteral("movie:") : QStringLiteral("series:")) + mediaId;
    m_id = m_movie ? metadata.value("moviedb_id").toInt() : 0;
    if (tmdb) {
        if (m_id > 0 && m_id != tmdb) {
            fail(tr("This movie could not be verified."));
            return;
        }
        m_id = tmdb;
    }
    const bool publicCast = m_movie && !tmdb && qEnvironmentVariableIsEmpty("COLOSSEUM_TMDB_READ_TOKEN");
    if (const auto *hit = cached(m_key); hit && (m_id <= 0 || hit->id == m_id)) {
        m_id = hit->id;
        publish(hit->rows);
        return;
    }
    if (m_movie) {
        if (publicCast) {
            m_key.prepend("public:");
            if (const auto *hit = cached(m_key); hit && (m_id <= 0 || hit->id == m_id)) {
                publish(hit->rows);
                return;
            }
            // Re-read the public credits by ID. Never send a file, cue sheet or
            // extension-supplied name to a people search.
            request(Stage::Catalogue, QUrl("https://v3-cinemeta.strem.io/meta/movie/" + m_root + ".json"));
        } else if (qEnvironmentVariableIsEmpty("COLOSSEUM_TMDB_READ_TOKEN")) {
            fail(tr("Movie cast lookup needs a TMDB read token."));
        } else if (m_id <= 0) {
            request(Stage::FindMovie, QUrl(QStringLiteral("https://api.themoviedb.org/3/find/%1?external_source=imdb_id").arg(m_root)));
        } else {
            movie();
        }
        return;
    }
    if (const auto *show = cached("series:" + m_root)) {
        m_id = show->id;
        m_regular = show->rows;
        episode();
        return;
    }
    const auto query = m_tvdb ? QStringLiteral("thetvdb=%1").arg(m_tvdb) : QStringLiteral("imdb=") + m_root;
    request(Stage::Show, QUrl(QStringLiteral("https://api.tvmaze.com/lookup/shows?") + query));
}

void SceneCredits::nextPortrait()
{
    // A name match can illustrate a credit, never train the frame matcher.
    if (m_portrait < qMin(6, int(m_regular.size()))) {
        const auto name = m_regular.at(m_portrait).toMap().value("name").toString();
        request(Stage::Portrait, QUrl::fromEncoded("https://api.tvmaze.com/search/people?q=" + QUrl::toPercentEncoding(name)));
        return;
    }
    if (std::any_of(m_regular.cbegin(), m_regular.cend(), [](const QVariant &row) {
            return row.toMap().contains("portrait");
        }))
        remember(m_key, m_regular);
    publish(m_regular);
}

void SceneCredits::movie()
{
    // Verify the IMDb mapping and animation flag in the same response as the cast.
    request(Stage::Movie, QUrl(QStringLiteral("https://api.themoviedb.org/3/movie/%1?append_to_response=credits").arg(m_id)));
}

void SceneCredits::episode()
{
    if (m_number <= 0) {
        publish(m_regular);
        return;
    }
    request(Stage::Episode, QUrl(QStringLiteral("https://api.tvmaze.com/shows/%1/episodebynumber?season=%2&number=%3")
                                 .arg(m_id).arg(m_season).arg(m_number)));
}

void SceneCredits::request(Stage stage, const QUrl &url)
{
    QNetworkRequest req(url);
    req.setTransferTimeout(8000);
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::SameOriginRedirectPolicy);
    req.setMaximumRedirectsAllowed(2);
    req.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("Colosseum/Theatre"));
    if (stage == Stage::Movie || stage == Stage::FindMovie)
        req.setRawHeader("Authorization", "Bearer " + qgetenv("COLOSSEUM_TMDB_READ_TOKEN"));
    auto *reply = m_network->get(req);
    m_reply = reply;
    reply->setReadBufferSize(maxBytes + 1);
    QTimer::singleShot(8500, reply, [reply] { if (!reply->isFinished()) reply->abort(); });
    connect(reply, &QNetworkReply::readyRead, reply, [reply] {
        if (reply->bytesAvailable() > maxBytes) reply->abort();
    });
    connect(reply, &QNetworkReply::finished, this, [this, reply, stage] {
        if (m_reply != reply) return;
        m_reply.clear();
        reply->deleteLater();
        if (reply->error() != QNetworkReply::NoError || reply->bytesAvailable() > maxBytes) {
            if (stage == Stage::Portrait && reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt() != 429) {
                ++m_portrait;
                nextPortrait();
                return;
            }
            fail(tr("Cast lookup unavailable. Try again later."));
            return;
        }
        receive(stage, reply->readAll());
    });
}

void SceneCredits::receive(Stage stage, const QByteArray &body)
{
    const auto doc = QJsonDocument::fromJson(body);
    const auto obj = doc.object();
    switch (stage) {
    case Stage::Catalogue: {
        const auto meta = obj.value("meta").toObject();
        if (meta.value("id") != m_root || meta.value("type") != "movie"
            || (meta.contains("imdb_id") && meta.value("imdb_id") != m_root)
            || (m_id > 0 && meta.value("moviedb_id").toVariant().toInt() != m_id)
            || animated(meta.value("genres").toArray().toVariantList())) {
            fail(tr("This movie could not be verified."));
            return;
        }
        for (const auto &entry : meta.value("cast").toArray()) {
            const auto name = entry.toString().simplified();
            if (name.isEmpty() || name.size() > 120) continue;
            m_regular.append(QVariantMap{{"name", name}, {"displayOnly", true}});
            if (m_regular.size() == maxRows) break;
        }
        nextPortrait();
        return;
    }
    case Stage::Portrait: {
        const auto name = m_regular.at(m_portrait).toMap().value("name").toString();
        QJsonArray exact;
        for (const auto &hit : doc.array()) {
            const auto person = hit.toObject().value("person").toObject();
            if (!person.value("name").toString().simplified().compare(name, Qt::CaseInsensitive))
                exact.append(hit);
        }
        if (exact.size() == 1) {
            const auto rows = portraits(exact, false);
            if (!rows.isEmpty()) {
                auto row = rows.first().toMap();
                row.insert("displayOnly", true);
                m_regular[m_portrait] = row;
                if (m_portrait + 1 < qMin(6, int(m_regular.size()))) publish(m_regular);
            }
        }
        ++m_portrait;
        nextPortrait();
        return;
    }
    case Stage::Show: {
        m_id = obj.value("id").toInt();
        const auto ids = obj.value("externals").toObject();
        const bool verified = m_tvdb ? ids.value("thetvdb").toInt() == m_tvdb
                                     : ids.value("imdb").toString() == m_root;
        if (m_id <= 0 || !verified) {
            fail(tr("This series could not be verified."));
        } else if (obj.value("type").toString() == "Animation" || animated(obj.value("genres").toArray().toVariantList())) {
            fail(tr("Face matching is off for animation."));
        } else {
            request(Stage::Cast, QUrl(QStringLiteral("https://api.tvmaze.com/shows/%1/cast").arg(m_id)));
        }
        return;
    }
    case Stage::Cast:
        m_regular = portraits(doc.array(), false);
        remember("series:" + m_root, m_regular);
        episode();
        return;
    case Stage::Episode: {
        const int id = obj.value("id").toInt();
        const auto show = obj.value("_links").toObject().value("show").toObject().value("href").toString();
        if (id <= 0 || obj.value("season").toInt(-1) != m_season || obj.value("number").toInt(-1) != m_number
            || show != QStringLiteral("https://api.tvmaze.com/shows/%1").arg(m_id)) {
            fail(tr("This episode could not be verified."));
            return;
        }
        request(Stage::Guests, QUrl(QStringLiteral("https://api.tvmaze.com/episodes/%1/guestcast").arg(id)));
        return;
    }
    case Stage::Guests: {
        const auto rows = portraits(doc.array(), false, m_regular);
        if (doc.isArray() && !m_regular.isEmpty()) remember(m_key, rows);
        publish(rows);
        return;
    }
    case Stage::FindMovie: {
        const auto matches = obj.value("movie_results").toArray();
        m_id = matches.size() == 1 ? matches.first().toObject().value("id").toInt() : 0;
        if (m_id <= 0) fail(tr("This movie could not be verified."));
        else movie();
        return;
    }
    case Stage::Movie: {
        if (obj.value("id").toInt() != m_id
            || (m_root.startsWith("tt") && obj.value("imdb_id").toString() != m_root)) {
            fail(tr("This movie could not be verified."));
            return;
        }
        if (animated(obj.value("genres").toArray().toVariantList())) {
            fail(tr("Face matching is off for animation."));
            return;
        }
        const auto rows = portraits(obj.value("credits").toObject().value("cast").toArray(), true);
        remember(m_key, rows);
        publish(rows);
        return;
    }
    }
}
