#include "engine/AudiobookStream.h"

#include "player/streamserver.h"
#include "torrent/BookTorrentMagnet.h"

#include <QCollator>
#include <QDateTime>
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSet>
#include <QUrl>
#include <algorithm>
#include <utility>

namespace {
constexpr int kPatienceMs = 40000;     // no list of files by then: nobody is sharing this torrent
constexpr int kKept = 200;
}

AudiobookStream::AudiobookStream(StreamServer *stream, const QString &store, QObject *parent)
    : QObject(parent), m_stream(stream), m_store(store)
{
    QFile file(m_store);
    if (file.open(QIODevice::ReadOnly))
        for (const auto &row : QJsonDocument::fromJson(file.readAll()).array()) {
            const auto map = row.toObject().toVariantMap();
            const auto key = map.value(QStringLiteral("recordingKey")).toString();
            if (!key.isEmpty()) m_known.insert(key, map);
        }
    m_retry.setSingleShot(true);
    m_retry.setInterval(1000);
    m_patience.setSingleShot(true);
    m_patience.setInterval(kPatienceMs);
    connect(&m_retry, &QTimer::timeout, this, &AudiobookStream::ask);
    connect(&m_patience, &QTimer::timeout, this, [this] { fail(tr("Nobody is sharing this audiobook right now.")); });
    connect(m_stream, &StreamServer::torrentManifestReady, this,
            [this](const QString &token, const QString &hash, const QVariantList &files) {
        if (const auto key = m_finding.take(token); !key.isEmpty()) {
            const auto audio = audioFiles(files);
            QStringList names;
            for (const auto &file : audio) names.append(file.path);
            emit found(key, addresses(hash, audio), names);
        }
        if (!m_token.isEmpty() && token == m_token) choose(files);
    });
    connect(m_stream, &StreamServer::torrentRequestError, this, [this](const QString &token, const QString &message) {
        if (const auto key = m_finding.take(token); !key.isEmpty()) emit found(key, {}, {});
        if (m_token.isEmpty() || token != m_token) return;
        qWarning() << "AudiobookStream:" << message;
        if (m_files.isEmpty()) m_retry.start();      // until the patience runs out
    });
}

QList<AudiobookStream::File> AudiobookStream::audioFiles(const QVariantList &manifest)
{
    // The same choice and order as a downloaded torrent (AudiobookTorrentTransport::admit), so that a
    // place in a streamed book is the same place once it has been downloaded.
    static const QSet<QString> kinds{"m4b", "mp3", "m4a", "flac", "ogg", "opus", "aac", "wav"};
    QList<File> files;
    for (int i = 0; i < manifest.size(); ++i) {
        const auto path = manifest[i].toMap().value(QStringLiteral("path")).toString();
        if (kinds.contains(QFileInfo(path).suffix().toLower())) files.append({i, path});
    }
    QCollator order;
    order.setNumericMode(true);
    order.setCaseSensitivity(Qt::CaseInsensitive);
    std::stable_sort(files.begin(), files.end(), [&](const File &a, const File &b) { return order.compare(a.path, b.path) < 0; });
    return files;
}

bool AudiobookStream::remember(const QVariantMap &request)
{
    static const QRegularExpression hash(QStringLiteral("^[0-9a-f]{40}$"));
    const auto key = request.value(QStringLiteral("recordingKey")).toString();
    const auto infoHash = request.value(QStringLiteral("infoHash")).toString().trimmed().toLower();
    if (key.isEmpty() || request.value(QStringLiteral("bundle")).toBool() || !hash.match(infoHash).hasMatch()) return false;
    QVariantMap row;
    if (m_known.value(key).value(QStringLiteral("infoHash")) == infoHash) row = m_known.value(key);   // keeps the names
    row.insert(request);
    row.insert(QStringLiteral("infoHash"), infoHash);
    keep(key, row);
    return true;
}

static bool youtubeAudio(const QString &address)
{
    const QUrl url(address);
    return url.scheme() == "https" && url.host().endsWith(".googlevideo.com") && url.userInfo().isEmpty();
}

bool AudiobookStream::rememberYoutube(const QVariantMap &request, const QString &url)
{
    const auto video = request.value("videoId").toString();
    const auto pair = request.value("pairKey").toString();
    const auto key = pair + "#youtube:" + video;
    static const QRegularExpression valid("^[a-zA-Z0-9_-]{11}$");
    if (pair.isEmpty() || !valid.match(video).hasMatch() || !youtubeAudio(url)) return false;
    // Hand off the exact address already paired. Only the video identity goes to disk.
    m_pendingVideo = video;
    m_pendingUrl = url;
    keep(key, {{"pairKey", pair}, {"recordingKey", key}, {"videoId", video}, {"sourceKind", "youtube"},
               {"title", request.value("title")}, {"author", request.value("author")},
               {"workId", request.value("workId")}, {"names", QStringList{request.value("title").toString()}}});
    return true;
}

void AudiobookStream::keep(const QString &key, QVariantMap row)
{
    row.insert(QStringLiteral("streamed"), true);
    row.insert(QStringLiteral("playedAt"), QDateTime::currentMSecsSinceEpoch());
    m_known.insert(key, row);
    while (m_known.size() > kKept)
        m_known.erase(std::min_element(m_known.begin(), m_known.end(), [](const auto &a, const auto &b) {
            return a.value(QStringLiteral("playedAt")).toLongLong() < b.value(QStringLiteral("playedAt")).toLongLong();
        }));
    save();
}

void AudiobookStream::forget(const QString &recordingKey)
{
    close(recordingKey);
    if (m_known.remove(recordingKey)) save();
}

QVariantList AudiobookStream::recordingsForWork(const QString &pairKey) const
{
    QList<QVariantMap> rows;
    for (const auto &row : m_known)
        if (row.value("sourceKind") != "youtube" && !pairKey.isEmpty() && row.value(QStringLiteral("pairKey")).toString() == pairKey) rows.append(row);
    std::sort(rows.begin(), rows.end(), [](const auto &a, const auto &b) {
        return a.value(QStringLiteral("playedAt")).toLongLong() > b.value(QStringLiteral("playedAt")).toLongLong();
    });
    return QVariantList(rows.cbegin(), rows.cend());
}

void AudiobookStream::open(const QString &recordingKey)
{
    if (!has(recordingKey)) return;
    close(m_key);
    ++m_run;
    m_key = recordingKey;
    m_hash = m_known.value(recordingKey).value(QStringLiteral("infoHash")).toString();
    m_patience.start();
    const auto video = m_known.value(recordingKey).value("videoId").toString();
    if (!video.isEmpty() && m_hash.isEmpty()) {
        if (video == m_pendingVideo && !m_pendingUrl.isEmpty()) {
            m_playingUrl = std::exchange(m_pendingUrl, {});
            m_patience.stop();
            emit ready(m_key);
        } else {
            m_youtubeRequest = resolveYoutube ? resolveYoutube(video) : -1;
            if (m_youtubeRequest < 0) fail(tr("YouTube is unavailable."));
        }
        return;
    }
    ask();
}

void AudiobookStream::youtubeResolved(int id, const QVariantMap &result)
{
    if (id < 0 || id != m_youtubeRequest) return;
    m_youtubeRequest = -1;
    m_patience.stop();
    const auto url = result.value("url").toString();
    if (result.value("videoId") != m_known.value(m_key).value("videoId") || !youtubeAudio(url))
        return fail(tr("Couldn’t reopen this YouTube audiobook."));
    m_playingUrl = url;
    emit ready(m_key);
}

void AudiobookStream::close(const QString &recordingKey)
{
    if (recordingKey.isEmpty() || recordingKey != m_key) return;
    m_retry.stop();
    m_patience.stop();
    if (!m_token.isEmpty()) m_stream->cancelRequest(std::exchange(m_token, {}));
    if (!m_files.isEmpty()) m_stream->queueFiles(m_hash, {});
    m_files.clear();
    m_youtubeRequest = -1;
    m_playingUrl.clear();
    m_key.clear();
    m_hash.clear();
}

void AudiobookStream::ask()
{
    m_token = QStringLiteral("audiobook-%1").arg(m_run);
    m_stream->requestMagnetManifest(m_token, m_hash, BookTorrentMagnet::buildMagnet(m_hash,
        m_known.value(m_key).value(QStringLiteral("trackers")).toStringList()));
}

void AudiobookStream::choose(const QVariantList &manifest)
{
    m_files = audioFiles(manifest);
    if (m_files.isEmpty()) { fail(tr("This source has no audio files.")); return; }
    m_retry.stop();
    m_patience.stop();
    QStringList names;
    for (const auto &file : std::as_const(m_files)) names.append(QFileInfo(file.path).fileName());
    auto &row = m_known[m_key];
    row.insert(QStringLiteral("names"), names);
    row.insert(QStringLiteral("fileCount"), names.size());
    save();
    emit ready(m_key);
}

void AudiobookStream::fail(const QString &reason)
{
    const auto key = m_key;
    qWarning() << "AudiobookStream:" << key << reason;
    close(key);
    emit failed(key, reason);
}

void AudiobookStream::find(const QVariantMap &request)
{
    const auto hash = request.value(QStringLiteral("infoHash")).toString().trimmed().toLower();
    const auto token = QStringLiteral("pairing-") + hash;
    m_finding.insert(token, request.value(QStringLiteral("recordingKey")).toString());
    m_stream->requestMagnetManifest(token, hash,
        BookTorrentMagnet::buildMagnet(hash, request.value(QStringLiteral("trackers")).toStringList()));
}

void AudiobookStream::stopFinding()
{
    for (const auto &token : std::exchange(m_finding, {}).keys()) m_stream->cancelRequest(token);
}

QStringList AudiobookStream::addresses(const QString &hash, const QList<File> &files) const
{
    QStringList out;
    for (const auto &file : files) out.append(m_stream->streamUrl(hash, file.index));
    return out.contains(QString()) ? QStringList() : out;      // the engine is not up
}

QStringList AudiobookStream::files(const QString &recordingKey) const
{
    if (recordingKey == m_key && !m_playingUrl.isEmpty()) return {m_playingUrl};
    return recordingKey == m_key ? addresses(m_hash, m_files) : QStringList();
}

QStringList AudiobookStream::names(const QString &recordingKey) const
{
    return m_known.value(recordingKey).value(QStringLiteral("names")).toStringList();
}

void AudiobookStream::playing(const QString &recordingKey, int index)
{
    if (recordingKey != m_key || index < 0 || index >= m_files.size()) return;
    m_stream->queueFiles(m_hash, index + 1 < m_files.size() ? QList<int>{m_files[index + 1].index} : QList<int>{});
}

void AudiobookStream::save()
{
    ++m_revision;
    QJsonArray rows;
    for (const auto &row : std::as_const(m_known)) rows.append(QJsonObject::fromVariantMap(row));
    QDir().mkpath(QFileInfo(m_store).absolutePath());
    QSaveFile file(m_store);
    if (!file.open(QIODevice::WriteOnly) || file.write(QJsonDocument(rows).toJson(QJsonDocument::Compact)) < 0 || !file.commit())
        qWarning() << "AudiobookStream: could not be remembered" << file.errorString();
    emit changed();
}
