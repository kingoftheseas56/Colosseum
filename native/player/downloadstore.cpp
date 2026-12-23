#include "downloadstore.h"
#include "engine/ParallelHttpReply.h"
#include "engine/DownloadFileOps.h"
#include "engine/HttpDownloadRange.h"
#include "engine/DownloadMediaPaths.h"
#include "vinyl/VinylPlaybackRecording.h"

#include <QCryptographicHash>
#include <QDateTime>
#include <QDesktopServices>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QUrl>
#include <QTimer>

namespace {

bool isTransientTransportError(QNetworkReply::NetworkError error) {
    switch (error) {
    case QNetworkReply::ConnectionRefusedError:
    case QNetworkReply::RemoteHostClosedError:
    case QNetworkReply::HostNotFoundError:
    case QNetworkReply::TimeoutError:
    case QNetworkReply::TemporaryNetworkFailureError:
    case QNetworkReply::NetworkSessionFailedError:
    case QNetworkReply::ProxyConnectionRefusedError:
    case QNetworkReply::ProxyConnectionClosedError:
    case QNetworkReply::ProxyNotFoundError:
    case QNetworkReply::ProxyTimeoutError:
        return true;
    default:
        return false;
    }
}

using HttpDownloadRange::completeRangeLength;
using HttpDownloadRange::strongTag;

QByteArray sourceKey(const QString &url, const QString &output) {
    return QCryptographicHash::hash(QUrl(url).toEncoded() + '\0' + output.toUtf8(),
                                    QCryptographicHash::Sha256).toHex();
}

bool hasExactTorrentIdentity(const QString &infoHash, int fileIdx) {
    static const QRegularExpression validHash(QStringLiteral("^(?:[0-9a-f]{40}|[0-9a-f]{64})$"));
    return fileIdx >= 0 && validHash.match(infoHash.trimmed().toLower()).hasMatch();
}

QString musicJobId(const QString &scope, const QString &videoId) {
    return QStringLiteral("music-") + QString::fromLatin1(QCryptographicHash::hash(
        scope.toUtf8() + '\0' + videoId.toUtf8(), QCryptographicHash::Sha256).toHex());
}

} // namespace

DownloadStore::DownloadStore(QObject *parent, RecoveryPolicy recoveryPolicy)
    : QObject(parent)
    , m_recoveryPolicy(recoveryPolicy == RecoveryPolicy::PlatformDefault
#ifdef Q_OS_ANDROID
          ? RecoveryPolicy::AndroidPinnedTorrent
#else
          ? RecoveryPolicy::Legacy
#endif
          : recoveryPolicy)
    , m_defaultDownloadDir(buildDefaultDownloadDir()) {
    loadIndex();
    loadQueue();
    if (!m_jobs.isEmpty())
        QMetaObject::invokeMethod(this, [this]() { pump(); }, Qt::QueuedConnection);
}

DownloadStore::~DownloadStore() {
    for (Job &j : m_jobs)
        cleanupJob(j);
}

// ── status: mirror of the active job (player panel contract) ──

QVariantMap DownloadStore::status() const {
    const int i = activeIndex();
    if (i < 0)
        return {{QStringLiteral("kind"), QStringLiteral("idle")}};
    const Job &j = m_jobs.at(i);
    return {
        {QStringLiteral("kind"), j.state == QStringLiteral("resolving")
                                     ? QStringLiteral("preparing") : QStringLiteral("downloading")},
        {QStringLiteral("receivedBytes"), j.received},
        {QStringLiteral("totalBytes"), j.total > 0 ? QVariant(j.total) : QVariant()},
        {QStringLiteral("ratio"), j.ratio},
        {QStringLiteral("path"), j.outputPath},
        {QStringLiteral("title"), j.request.value(QStringLiteral("title"))},
        {QStringLiteral("id"), j.id}
    };
}

// ── queue core ──

int DownloadStore::activeIndex() const {
    for (int i = 0; i < m_jobs.size(); ++i)
        if (m_jobs.at(i).state == QStringLiteral("resolving")
            || m_jobs.at(i).state == QStringLiteral("downloading"))
            return i;
    return -1;
}

int DownloadStore::jobIndex(const QString &id) const {
    for (int i = 0; i < m_jobs.size(); ++i)
        if (m_jobs.at(i).id == id)
            return i;
    return -1;
}

void DownloadStore::touch() {
    ++m_queueRevision;
    emit changed();
}

void DownloadStore::enqueue(const QVariantMap &request) {
    if (DownloadMediaPaths::moving())
        return;
    if (request.value(QStringLiteral("kind")) == QStringLiteral("music")) {
        if (!validMusicRequest(request)
            || request.value(QStringLiteral("profileScope")).toString() != m_musicProfileScope)
            return;
        const auto output = request.value(QStringLiteral("outputPath")).toString();
        if (!output.isEmpty() && !musicPathContained(output, m_musicProfileScope)) return;
    }
    QString id = request.value(QStringLiteral("id")).toString();
    if (id.isEmpty())
        id = QStringLiteral("video-%1").arg(QDateTime::currentMSecsSinceEpoch());
    if (jobIndex(id) >= 0 || (m_index.contains(id)
        && (request.value(QStringLiteral("kind")) != QStringLiteral("music")
            || !musicResource(m_musicProfileScope, request.value("music").toMap().value("videoId").toString()).isEmpty())))
        return;   // already queued or already on disk — idempotent
    Job j;
    j.request = request;
    j.request.insert(QStringLiteral("id"), id);
    j.request.insert(QStringLiteral("groupKey"), groupKeyFor(j.request));
    j.id = id;
    j.url = request.value(QStringLiteral("kind")) == QStringLiteral("music")
        ? QString() : request.value(QStringLiteral("url")).toString();
    j.state = QStringLiteral("queued");
    m_jobs.append(j);
    saveQueue();
    touch();
    pump();
}

bool DownloadStore::validMusicRequest(const QVariantMap &request) const {
    const auto scope = request.value("profileScope").toString();
    const auto music = request.value("music").toMap();
    const auto album = music.value("album").toMap();
    const auto tracks = album.value("tracks").toList();
    bool indexOk = false;
    const int index = music.value("trackIndex").toInt(&indexOk);
    const auto videoId = music.value("videoId").toString();
    if (scope.trimmed().isEmpty() || scope.size() > 512 || album.value("origin") != "youtube-music"
        || album.value("id").toString().isEmpty() || !indexOk || index < 0 || index >= tracks.size()
        || !vinyl::isPlaybackVideoId(videoId)
        || request.value("id").toString() != musicJobId(scope, videoId)
        || QJsonDocument::fromVariant(album).toJson(QJsonDocument::Compact).size() > 512 * 1024)
        return false;
    const auto track = tracks.at(index).toMap();
    // Keep older video-keyed files and queued transfers addressable by their
    // actual recording ID. Only new requests choose the paired album audio.
    const auto recording = vinyl::playbackRecordingId(track);
    return !recording.isEmpty() && !track.value("id").toString().isEmpty()
        && (recording == videoId || track.value("videoId") == videoId)
        && track.value("available", true).toBool();
}

QString DownloadStore::enqueueMusic(const QVariantMap &album, int trackIndex, const QString &profileScope) {
    const auto track = album.value("tracks").toList().value(trackIndex).toMap();
    const auto videoId = vinyl::playbackRecordingId(track);
    const auto id = musicJobId(profileScope, videoId);
    QVariantMap request{{"id", id}, {"kind", "music"}, {"profileScope", profileScope},
        {"title", track.value("title")}, {"subtitle", track.value("artist", album.value("artists").toStringList().join(", "))},
        {"art", album.value("cover")},
        {"music", QVariantMap{{"album", album}, {"trackIndex", trackIndex}, {"videoId", videoId}}}};
    if (profileScope != m_musicProfileScope || !validMusicRequest(request)) return {};
    if (musicJobState(profileScope, videoId) == QStringLiteral("failed"))
        retryJob(id);
    else
        enqueue(request);
    return jobIndex(id) >= 0 || !musicResource(profileScope, videoId).isEmpty() ? id : QString();
}

void DownloadStore::setMusicProfileScope(const QString &profileScope) {
    if (m_musicProfileScope == profileScope) return;
    m_musicProfileScope = profileScope;
    for (auto &job : m_jobs) {
        if (job.request.value("kind") != "music") continue;
        if (job.state == "resolving" || job.state == "downloading") {
            cleanupJob(job);
            job.state = "queued";
        }
        job.admission.reset();
        job.retryToken = 0;
        job.url.clear();
        job.request.remove("headers");
        job.resumeFromPart = false;
    }
    saveQueue();
    touch();
    emit libraryChanged();
    pump();
}

QVariantMap DownloadStore::musicRequest(const QString &id) const {
    const int i = jobIndex(id);
    if (i < 0 || m_jobs.at(i).state != "resolving") return {};
    const auto request = m_jobs.at(i).request;
    return request.value("kind") == "music" && request.value("profileScope").toString() == m_musicProfileScope
        ? request : QVariantMap{};
}

void DownloadStore::feedMusicSource(const QString &id, const QVariantMap &resource) {
    const auto request = musicRequest(id);
    if (request.isEmpty()) return;
    if (resource.value("videoId") != request.value("music").toMap().value("videoId")
        || resource.value("audioOnly").metaType().id() != QMetaType::Bool || !resource.value("audioOnly").toBool()
        || resource.value("url").toString().isEmpty()) {
        failJob(id, QStringLiteral("An audio-only download is unavailable."));
        return;
    }
    auto prepared = request;
    prepared["extension"] = resource.value("extension");
    const auto path = buildOutputPath(prepared);
    if (path.isEmpty()) {
        failJob(id, QStringLiteral("The music download format or destination is invalid."));
        return;
    }
    Job &job = m_jobs[jobIndex(id)];
    job.request = prepared;
    job.request["headers"] = resource.value("headers").toMap();
    job.url = resource.value("url").toString();
    job.outputPath = path;
    job.partPath = path + QStringLiteral(".part");
    startHttp(job);
}

void DownloadStore::enqueueBatch(const QVariantList &requests) {
    for (const QVariant &r : requests)
        enqueue(r.toMap());
}

QString DownloadStore::groupKeyFor(const QVariantMap &request) {
    const QString id = request.value(QStringLiteral("id")).toString();
    const int season = request.value(QStringLiteral("season")).toInt();
    if (request.value(QStringLiteral("kind")).toString() == QStringLiteral("episode")
        && season > 0) {
        // Series base = id minus the trailing ":season:episode" pair — handles both
        // Cinemeta (tt123:2:5 -> tt123) and anime (mal:12345:3:4 -> mal:12345) ids.
        // Fewer than 3 segments -> empty -> falls through to the per-id key.
        const QString base = id.section(QLatin1Char(':'), 0, -3);
        if (!base.isEmpty())
            return base + QStringLiteral(":s") + QString::number(season);
    }
    return id;
}

void DownloadStore::startDownload(const QVariantMap &request) {
    enqueue(request);
}

void DownloadStore::cancelDownload() {
    const int i = activeIndex();
    if (i >= 0)
        cancelJob(m_jobs.at(i).id);
}

bool DownloadStore::canControlJob(int index) const {
    if (index < 0) return false;
    const auto &request = m_jobs.at(index).request;
    return request.value("kind") != "music"
        || (!m_musicProfileScope.isEmpty() && request.value("profileScope").toString() == m_musicProfileScope);
}

void DownloadStore::cancelJob(const QString &id) {
    const int i = jobIndex(id);
    if (!canControlJob(i))
        return;
    if (DownloadMediaPaths::moving())
        return;
    const QString gk = m_jobs.at(i).request
                           .value(QStringLiteral("groupKey"), m_jobs.at(i).id).toString();
    cleanupJob(m_jobs[i]);
    // Cancelling always takes the job off the list. A partial file that is
    // locked, or on an unplugged drive, is deleted on a later start.
    const QString part = m_jobs.at(i).partPath;
    if (DownloadMediaPaths::waitingForDrive(part) || !DownloadFileOps::removeFile(part).success) {
        if (!m_leftovers.contains(part)) m_leftovers.append(part);
    }
    if (m_jobs.at(i).request.value("kind") != "music")
        TransferJournal::instance().settle("video:" + id, "cancelled");
    m_jobs.removeAt(i);
    pruneGroupIfSettled(gk);
    saveQueue();
    touch();
    pump();
}

void DownloadStore::retryJob(const QString &id) {
    const int i = jobIndex(id);
    if (!canControlJob(i) || m_jobs.at(i).state != QStringLiteral("failed"))
        return;
    Job &j = m_jobs[i];
    j.state = QStringLiteral("queued");
    j.url.clear();            // re-resolve before a manual retry
    j.retries = 0;
    // Torrent pins and direct HTTP validators are independent.
    if (pinnedRecovery())
        j.resumeFromPart = hasExactTorrentIdentity(j.partialInfoHash, j.partialFileIdx);
    j.error.clear();
    j.ratio = 0; j.received = 0; j.total = 0;
    j.speed = 0.0; j.etaSec = -1; j.lastSampleMs = 0; j.lastSampleBytes = 0; j.baseOffset = 0;
    saveQueue();
    touch();
    pump();
}

void DownloadStore::pauseJob(const QString &id) {
    const int i = jobIndex(id);
    if (!canControlJob(i))
        return;
    Job &j = m_jobs[i];
    if (j.state != QStringLiteral("queued") && j.state != QStringLiteral("resolving")
        && j.state != QStringLiteral("downloading"))
        return;
    cleanupJob(j);   // aborts the reply, closes the file; the .part STAYS on disk
    j.lifecyclePaused = false;
    j.state = QStringLiteral("paused");
    j.speed = 0.0; j.etaSec = -1; j.lastSampleMs = 0; j.lastSampleBytes = 0;
    saveQueue();
    touch();
    pump();          // paused rows don't hold the cap slot
}

void DownloadStore::resumeJob(const QString &id) {
    const int i = jobIndex(id);
    if (!canControlJob(i) || m_jobs.at(i).state != QStringLiteral("paused"))
        return;
    Job &j = m_jobs[i];
    // A fresh torrent route may serve the same immutable hash/file identity.
    // feedTorrentUrl checks that identity again before allowing an append.
    j.resumeFromPart = !j.url.isEmpty() || (pinnedRecovery() && !j.partialInfoHash.isEmpty());
    j.lifecyclePaused = false;
    j.state = QStringLiteral("queued");
    saveQueue();
    touch();
    pump();
}

bool DownloadStore::downloadNext(const QString &id) {
    const int i = jobIndex(id);
    if (!canControlJob(i) || m_jobs.at(i).state != QStringLiteral("queued")) return false;
    m_jobs.move(i, 0);
    if (!saveQueue()) {
        m_jobs.move(0, i);
        return false;
    }
    for (auto &job : m_jobs)
        if (job.state == QStringLiteral("queued") && job.id != id) job.admission.reset();
    touch();
    pump();
    return true;
}

void DownloadStore::pump() {
    if (!executionAllowed() || DownloadMediaPaths::moving())
        return;
    if (activeIndex() >= 0)
        return;   // MAX_ACTIVE_VIDEO = 1: one live job at a time
    for (int i = 0; i < m_jobs.size(); ++i) {
        Job &j = m_jobs[i];
        if (j.state != QStringLiteral("queued") || j.retryToken)
            continue;
        const bool music = j.request.value("kind") == "music";
        if (music && (m_musicProfileScope.isEmpty() || j.request.value("profileScope").toString() != m_musicProfileScope))
            continue;
        if (!DownloadQueue::instance().enter(j.admission, this,
                (music ? QStringLiteral("music:") : QStringLiteral("video:")) + j.id,
                [this] { pump(); })) return;
        if (j.url.isEmpty()) {
            j.state = QStringLiteral("resolving");
            touch();
            const QString mediaType = music ? QStringLiteral("music") :
                j.request.value(QStringLiteral("kind")).toString() == QStringLiteral("movie")
                    ? QStringLiteral("movie") : QStringLiteral("series");
            emit needResolve(j.id, music
                ? j.request.value("music").toMap().value("album").toMap().value("tracks").toList()
                    .value(j.request.value("music").toMap().value("trackIndex").toInt()).toMap().value("id").toString()
                : j.id, mediaType);
        } else {
            startHttp(j);
        }
        return;
    }
}

void DownloadStore::feedUrl(const QString &id, const QString &url) {
    feedSource(id, url, {});
}

void DownloadStore::feedSource(const QString &id, const QString &url, const QVariantMap &headers) {
    const int i = jobIndex(id);
    if (i < 0 || url.isEmpty() || !executionAllowed() || m_jobs.at(i).request.value("kind") == "music"
        || m_jobs.at(i).state != QStringLiteral("resolving"))
        return;
    Job &j = m_jobs[i];
    j.torrentRoute = false;
    j.url = url;
    j.request.insert(QStringLiteral("headers"), headers);
    // A direct source replacing a torrent cannot inherit the old file prefix.
    if (!j.partialInfoHash.isEmpty()) {
        j.resumeFromPart = false;
        j.partialInfoHash.clear();
        j.partialFileIdx = -1;
    }
    startHttp(j);
}

void DownloadStore::failJob(const QString &id, const QString &reason, bool keepPartial) {
    const int i = jobIndex(id);
    if (i < 0)
        return;
    Job &j = m_jobs[i];
    cleanupJob(j);
    if (!keepPartial)
        QFile::remove(j.partPath);
    if (j.request.value("kind") != "music")
        TransferJournal::instance().settle("video:" + id, "failed");
    j.state = QStringLiteral("failed");
    j.error = reason.isEmpty() ? QStringLiteral("Download failed") : reason;
    j.speed = 0.0;
    j.etaSec = -1;
    j.lastSampleMs = 0;
    j.lastSampleBytes = 0;
    saveQueue();
    touch();
    pump();
}

// ── HTTP transfer (unchanged mechanics, per-job state) ──

// Progress bookkeeping + EMA speed. `received`/`total` are reply-relative;
// baseOffset folds in bytes already on disk when a resume appended (slice 4).
void DownloadStore::sampleProgress(Job &job, qint64 received, qint64 total, qint64 nowMs) {
    job.received = job.baseOffset + received;
    job.total = total > 0 ? job.baseOffset + total : 0;
    job.ratio = job.total > 0
        ? qBound(0.0, double(job.received) / double(job.total), 1.0) : 0.0;
    if (job.lastSampleMs == 0) {
        job.lastSampleMs = nowMs;
        job.lastSampleBytes = job.received;
        return;
    }
    if (nowMs - job.lastSampleMs < 500)
        return;   // downloadProgress is chatty; sample at 2 Hz
    const double inst = double(job.received - job.lastSampleBytes) * 1000.0
                        / double(nowMs - job.lastSampleMs);
    job.speed = job.speed > 0.0 ? job.speed * 0.7 + inst * 0.3 : inst;
    job.etaSec = (job.speed > 1.0 && job.total > job.received)
                     ? int(double(job.total - job.received) / job.speed) : -1;
    job.lastSampleMs = nowMs;
    job.lastSampleBytes = job.received;
}

// A finished row lingers (state "done") so an arriving season keeps its full
// picture; once NO row of the group is live, the group's done rows leave
// together ("the zone leaves when the last one lands").
void DownloadStore::pruneGroupIfSettled(const QString &groupKey) {
    for (const Job &j : m_jobs) {
        const QString gk = j.request.value(QStringLiteral("groupKey"), j.id).toString();
        if (gk == groupKey && j.state != QStringLiteral("done"))
            return;
    }
    for (int i = m_jobs.size() - 1; i >= 0; --i) {
        const QString gk = m_jobs.at(i).request
                               .value(QStringLiteral("groupKey"), m_jobs.at(i).id).toString();
        if (gk == groupKey)
            m_jobs.removeAt(i);
    }
}

void DownloadStore::startHttp(Job &job) {
    if (job.request.value("kind") == "music"
        && (job.request.value("profileScope").toString() != m_musicProfileScope
            || buildOutputPath(job.request).isEmpty()
            || (!job.outputPath.isEmpty() && !musicPathContained(job.outputPath, m_musicProfileScope)))) {
        failJob(job.id, QStringLiteral("The music download destination is invalid."));
        return;
    }
    if (job.outputPath.isEmpty()) {
        job.outputPath = buildOutputPath(job.request);
        job.partPath = job.outputPath + QStringLiteral(".part");
    }
    if (job.outputPath.isEmpty() || DownloadMediaPaths::waitingForDrive(job.outputPath)) {
        job.state = QStringLiteral("queued");
        job.admission.reset();
        job.error = tr("Waiting for the download drive.");
        saveQueue();
        touch();
        return;
    }
    job.state = QStringLiteral("downloading");
    if (!QDir().mkpath(QFileInfo(job.outputPath).absolutePath())) {
        failJob(job.id, tr("Colosseum could not create the download folder."));
        return;
    }
    job.error.clear();

    job.baseOffset = 0;
    job.responseValidated = false;
    job.responseBytes = 0;
    job.expectedResponseBytes = -1;
    const qint64 partSize = QFile::exists(job.partPath) ? QFileInfo(job.partPath).size() : 0;
    const bool directResume = !job.torrentRoute && !job.httpTag.isEmpty()
        && job.httpSource == sourceKey(job.url, job.outputPath)
        && (job.httpSize < 0 || partSize < job.httpSize);
    const bool tryResume = partSize > 0 && (job.torrentRoute ? job.resumeFromPart : directResume);
    if (!tryResume && !job.httpTag.isEmpty()) {
        job.httpTag.clear();
        job.httpSource.clear();
        job.httpResource.clear();
        job.httpSize = -1;
    }
    job.resumeFromPart = false;

    if (!saveQueue()) {
        failJob(job.id, tr("Could not save the download queue."), true);
        return;
    }
    job.file = new QFile(job.partPath, this);
    QIODevice::OpenMode openMode = QIODevice::WriteOnly | QIODevice::Unbuffered;
    if (tryResume)
        openMode |= QIODevice::Append;
    if (!job.file->open(openMode)) {
        const QString message = QStringLiteral("open: %1").arg(job.file->errorString());
        failJob(job.id, message, tryResume);
        return;
    }

    QNetworkRequest req{QUrl(job.url)};
    req.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("Colosseum"));
    const QVariantMap sourceHeaders = job.request.value(QStringLiteral("headers")).toMap();
    for (auto it = sourceHeaders.constBegin(); it != sourceHeaders.constEnd(); ++it) {
        const QByteArray name = it.key().toUtf8();
        const QByteArray value = it.value().toString().toUtf8();
        if (name.compare("Range", Qt::CaseInsensitive) == 0
            || name.compare("If-Range", Qt::CaseInsensitive) == 0) continue;
        if (!name.isEmpty() && !value.isEmpty())
            req.setRawHeader(name, value);
    }
    req.setRawHeader(QByteArrayLiteral("Accept-Encoding"), QByteArrayLiteral("identity"));
    if (!job.torrentRoute) req.setTransferTimeout(60000);
    if (tryResume) {
        job.baseOffset = partSize;
        if (directResume) req.setRawHeader("If-Range", job.httpTag);
        req.setRawHeader(QByteArrayLiteral("Range"),
                         QByteArrayLiteral("bytes=") + QByteArray::number(partSize) + "-");
        qInfo() << "[videoq] Range resume" << job.id << "offset" << partSize
                << "torrent" << job.partialInfoHash << "file" << job.partialFileIdx;
    }
    job.received = job.baseOffset;
    job.total = directResume && job.httpSize > 0 ? job.httpSize : 0;
    job.ratio = job.total > 0 ? double(job.received) / job.total : 0.0;
    job.parallel = false;
    job.reply = DownloadReply::get(&m_network, req, QStringLiteral("media:") + job.id);
    if (!job.torrentRoute) job.reply->setReadBufferSize(512 * 1024);
    watchHttp(job);
    touch();
}

void DownloadStore::watchHttp(Job &job) {
    const QString id = job.id;
    if (job.parallel) {
        connect(job.reply, &QNetworkReply::downloadProgress, this,
                [this, id, reply = job.reply](qint64 received, qint64 total) {
            const int i = jobIndex(id);
            if (i < 0 || m_jobs.at(i).reply != reply) return;
            Job &j = m_jobs[i];
            const auto previous = j.lastSampleMs;
            sampleProgress(j, received - j.baseOffset, total - j.baseOffset, QDateTime::currentMSecsSinceEpoch());
            if (previous != j.lastSampleMs) emit changed();
        });
    }
    connect(job.reply, &QNetworkReply::readyRead, this, [this, id, reply = job.reply]() {
        const int i = jobIndex(id);
        if (i < 0 || m_jobs.at(i).reply != reply)
            return;
        Job &j = m_jobs[i];
        if (j.reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt() >= 300)
            return; // Redirect or error body.
        const QString error = writeHttpBody(j);
        if (!error.isEmpty()) {
            failHttp(j, error);
            return;
        }
        if (j.parallel) return;
        if (!j.torrentRoute && !j.singleStream && reply->url() == QUrl(j.url)) {
            if (auto *ranges = HttpDownloadRange::ParallelReply::takeOver(this, &m_network, reply,
                    j.httpTag, j.baseOffset + j.responseBytes, j.httpSize)) {
                j.parallel = true;
                j.reply = ranges;
                watchHttp(j);
            }
        }
        const auto previousSample = j.lastSampleMs;
        sampleProgress(j, j.responseBytes, j.expectedResponseBytes, QDateTime::currentMSecsSinceEpoch());
        if (j.lastSampleMs != previousSample) emit changed();
    });
    connect(job.reply, &QNetworkReply::finished, this, [this, id, reply = job.reply]() {
        const int i = jobIndex(id);
        if (i >= 0 && m_jobs.at(i).reply == reply)
            finishHttp(m_jobs[i]);
    });
}

QString DownloadStore::writeHttpBody(Job &job) {
    if (!job.responseValidated) {
        const int status = job.reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const QByteArray lengthHeader = job.reply->rawHeader(QByteArrayLiteral("Content-Length"));
        bool lengthOk = false;
        const qint64 length = lengthHeader.toLongLong(&lengthOk);
        if (job.reply->hasRawHeader(QByteArrayLiteral("Content-Length")) && (!lengthOk || length <= 0))
            return tr("The server returned an invalid download length.");
        const QByteArray encoding = job.reply->rawHeader(QByteArrayLiteral("Content-Encoding"));
        if (!encoding.isEmpty() && encoding.trimmed().toLower() != QByteArrayLiteral("identity"))
            return tr("The server returned an encoded download.");
        if (status == 206) {
            const qint64 rangeLength = completeRangeLength(
                job.reply->rawHeader(QByteArrayLiteral("Content-Range")), job.baseOffset);
            if (rangeLength < 0 || (lengthOk && length != rangeLength))
                return tr("The server did not return the complete requested download range.");
            if (job.baseOffset > 0 && !job.torrentRoute) {
                if (job.httpTag.isEmpty()
                    || job.httpResource != sourceKey(job.reply->url().toString(), job.outputPath)
                    || (job.reply->hasRawHeader("ETag") && job.reply->rawHeader("ETag") != job.httpTag)
                    || (job.httpSize > 0 && job.httpSize - job.baseOffset != rangeLength))
                    return tr("The server changed the file during resume.");
            }
            job.expectedResponseBytes = rangeLength;
        } else if (status == 200) {
            if (job.reply->hasRawHeader(QByteArrayLiteral("Content-Range")))
                return tr("The server returned an unexpected download range.");
            if (job.baseOffset > 0) {
                // The server ignored Range. A full response replaces the prefix.
                job.file->close();
                if (!job.file->open(QIODevice::WriteOnly | QIODevice::Unbuffered))
                    return job.file->errorString();
                job.baseOffset = 0;
            }
            job.expectedResponseBytes = lengthOk ? length : -1;
        } else {
            return tr("The server did not return a downloadable response.");
        }
        if (!job.torrentRoute && job.baseOffset == 0) {
            job.httpTag = strongTag(job.reply->rawHeader("ETag"));
            job.httpSource = job.httpTag.isEmpty() ? QByteArray{} : sourceKey(job.url, job.outputPath);
            job.httpResource = sourceKey(job.reply->url().toString(), job.outputPath);
            job.httpSize = job.expectedResponseBytes;
            if (!saveQueue()) return tr("Could not save the download version.");
        }
        if (!DownloadQueue::instance().reserve(job.admission, job.partPath, job.expectedResponseBytes))
            return tr("There is not enough space for this download.");
        job.responseValidated = true;
    }

    const QByteArray bytes = job.reply->readAll();
    if (job.expectedResponseBytes >= 0 && bytes.size() > job.expectedResponseBytes - job.responseBytes)
        return tr("The server sent more bytes than the declared download length.");
    if (!bytes.isEmpty() && job.file->write(bytes) != bytes.size())
        return tr("Could not write the download: %1").arg(job.file->errorString());
    job.responseBytes += bytes.size();
    if (job.admission) job.admission->written(bytes.size());
    return {};
}

void DownloadStore::failHttp(Job &job, const QString &reason) {
    cleanupJob(job);
    // Roll back bytes from a response whose length or disk writes could not be trusted.
    bool keepPrefix = job.baseOffset > 0;
    if (keepPrefix && QFileInfo(job.partPath).size() != job.baseOffset) {
        QFile partial(job.partPath);
        keepPrefix = partial.size() >= job.baseOffset && partial.resize(job.baseOffset);
    }
    if (!keepPrefix) {
        job.partialInfoHash.clear();
        job.partialFileIdx = -1;
    }
    failJob(job.id, reason, keepPrefix);
}

bool DownloadStore::scheduleRetry(Job &job, int status) {
    if (job.torrentRoute || job.retries >= 2) return false;
    int delay = job.retries == 0 ? 500 : 1500;
    const auto retryAfter = job.reply->rawHeader("Retry-After").trimmed();
    if (!retryAfter.isEmpty()) {
        bool ok = false;
        const auto seconds = retryAfter.toLongLong(&ok);
        const auto wait = ok ? seconds : QDateTime::currentDateTimeUtc().secsTo(
            QDateTime::fromString(QString::fromLatin1(retryAfter), Qt::RFC2822Date));
        if (wait < 0 || wait > 60 || (!ok && wait == 0)) return false;
        delay = qMax(delay, int(wait) * 1000);
    } else if (status == 429) {
        delay = job.retries == 0 ? 5000 : 15000;
    } else if (status == 403) {
        // YouTube refuses its signed audio links in short stretches. Drop the
        // refused link so pump() asks the resolver for a fresh one, after a pause.
        delay = job.retries == 0 ? 5000 : 30000;
        job.url.clear();
        job.request.remove(QStringLiteral("headers"));
        job.httpTag.clear();
    }
    // A stale prefix is not evidence that the file is complete. Request
    // a fresh body once instead of repeating an unsatisfiable range.
    if (status == 416) job.httpTag.clear();
    cleanupJob(job);
    ++job.retries;
    job.state = QStringLiteral("queued");
    job.speed = 0;
    job.etaSec = -1;
    job.lastSampleMs = 0;
    job.lastSampleBytes = 0;
    job.error = tr("Connection interrupted. Retrying…");
    job.retryToken = ++m_nextRetry;
    QTimer::singleShot(delay, Qt::PreciseTimer, this, [this, id = job.id, token = job.retryToken] {
        const int i = jobIndex(id);
        if (i < 0 || m_jobs.at(i).retryToken != token) return;
        m_jobs[i].retryToken = 0;
        pump();
    });
    saveQueue();
    touch();
    pump(); // other jobs can use the slot during backoff
    return true;
}

void DownloadStore::finishHttp(Job &job) {
    if (!job.reply)
        return;
    const auto err = job.reply->error();
    const int status = job.reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    if (job.parallel && err != QNetworkReply::NoError) {
        job.singleStream = true;
        job.received = job.baseOffset + job.responseBytes;
        job.lastSampleMs = 0;
        job.speed = 0;
        if (status == 429 || status >= 500 || status == 408 || job.reply->hasRawHeader("Retry-After")) {
            if (!scheduleRetry(job, status))
                failJob(job.id, tr("The server is busy. Retry later."), true);
            return;
        }
        // Keep only the contiguous verified prefix. Never combine versions.
        if (status == 200 || status == 416 || (job.reply->hasRawHeader("ETag")
            && job.reply->rawHeader("ETag") != job.httpTag)) job.httpTag.clear();
        job.reply->deleteLater();
        job.reply = nullptr;
        job.file->close();
        delete job.file;
        job.file = nullptr;
        startHttp(job);
        return;
    }
    // Qt's errorString can include signed URLs. Only persist the status or error code.
    const QString errText = status >= 400 ? tr("Download failed (HTTP %1).").arg(status)
                                         : tr("Download failed (network error %1).").arg(int(err));

    if (status == 200 || status == 206) {
        const QString error = writeHttpBody(job);
        if (!error.isEmpty()) {
            failHttp(job, error);
            return;
        }
    }
    if (job.responseValidated && !job.file->flush()) {
        failHttp(job, tr("Could not flush the download: %1").arg(job.file->errorString()));
        return;
    }
    const qint64 bytes = job.file->size();
    if (bytes < job.baseOffset || bytes - job.baseOffset != job.responseBytes) {
        failHttp(job, tr("The downloaded file size does not match the bytes received."));
        return;
    }
    const bool incomplete = job.expectedResponseBytes >= 0
        && job.responseBytes != job.expectedResponseBytes;
    if (err != QNetworkReply::NoError || incomplete || !job.responseValidated || bytes <= 0) {
        // Only music re-resolves its link; elsewhere 403 stays a final refusal.
        const bool refusedMusicLink = status == 403
            && job.request.value(QStringLiteral("kind")).toString() == QStringLiteral("music");
        const bool transient = (status == 416 && job.baseOffset > 0) || refusedMusicLink
            || status == 408 || status == 429 || status == 500
            || status == 502 || status == 503 || status == 504
            || (status < 300 && (isTransientTransportError(err)
                || err == QNetworkReply::OperationCanceledError
                || (err == QNetworkReply::NoError && incomplete)));
        if (transient && scheduleRetry(job, status)) return;
        const bool directPrefix = !job.torrentRoute && !job.httpTag.isEmpty() && bytes > 0
            && (job.responseValidated || job.baseOffset > 0);
        if (directPrefix) {
            failJob(job.id, tr("The download was interrupted. Retry to continue."), true);
            return;
        }
        const bool verifiedPrefix = pinnedRecovery() && bytes > 0
            && hasExactTorrentIdentity(job.partialInfoHash, job.partialFileIdx)
            && (job.responseValidated || job.baseOffset > 0)
            && (isTransientTransportError(err) || (err == QNetworkReply::NoError && incomplete));
        if (!verifiedPrefix && (job.baseOffset > 0 || err == QNetworkReply::NoError)) {
            failHttp(job, err == QNetworkReply::NoError
                ? tr("The download ended before a complete file was received.") : errText);
            return;
        }
        if (verifiedPrefix)
            job.url.clear(); // the interrupted route is session-ephemeral
        failJob(job.id, err == QNetworkReply::NoError
            ? tr("The download ended before a complete file was received.") : errText, verifiedPrefix);
        return;
    }
    cleanupJob(job);
    if (QFileInfo(job.partPath).size() != bytes) {
        failHttp(job, tr("The downloaded file size changed before completion."));
        return;
    }
    if (!DownloadMediaPaths::enabled())
        QFile::remove(job.outputPath);
    if (!QFile::rename(job.partPath, job.outputPath)) {
        failJob(job.id, QStringLiteral("rename failed"));
        return;
    }
    m_lastDonePath = job.outputPath;
    recordFinished(job, bytes);
    if (job.request.value("kind") != "music")
        TransferJournal::instance().settle("video:" + job.id, "completed");
    job.state = QStringLiteral("done");
    job.ratio = 1.0;
    job.speed = 0.0;
    job.etaSec = -1;
    // May removeAt() the very row `job` refers to — the reference is dead below
    // this line; nothing after it may read `job`.
    pruneGroupIfSettled(job.request.value(QStringLiteral("groupKey"), job.id).toString());
    saveQueue();
    touch();
    pump();
}

void DownloadStore::cleanupJob(Job &job) {
    job.admission.reset();
    job.retryToken = 0;
    if (job.reply) {
        job.reply->disconnect(this);
        job.reply->abort();
        job.reply->deleteLater();
        job.reply = nullptr;
    }
    if (job.file) {
        job.file->close();
        delete job.file;
        job.file = nullptr;
    }
}

void DownloadStore::revealDownload() {
    QString path = m_lastDonePath;
    if (path.isEmpty()) {
        const int i = activeIndex();
        if (i >= 0)
            path = m_jobs.at(i).outputPath;
    }
    if (path.isEmpty())
        return;
    const QString folder = QFileInfo(path).absoluteDir().absolutePath();
    if (!folder.isEmpty())
        QDesktopServices::openUrl(QUrl::fromLocalFile(folder));
}

void DownloadStore::resetDownload() {
    // Player-panel "dismiss": nothing to do in queue-world; kept for compat.
    emit changed();
}

QVariantMap DownloadStore::jobSnapshot(const Job &j) const {
    return QVariantMap{
            {QStringLiteral("id"), j.id},
            {QStringLiteral("kind"), j.request.value(QStringLiteral("kind"))},
            {QStringLiteral("title"), j.request.value(QStringLiteral("title"))},
            {QStringLiteral("seriesTitle"), j.request.value(QStringLiteral("seriesTitle"))},
            {QStringLiteral("season"), j.request.value(QStringLiteral("season"))},
            {QStringLiteral("episode"), j.request.value(QStringLiteral("episode"))},
            {QStringLiteral("art"), j.request.value(QStringLiteral("art"))},
            {QStringLiteral("groupKey"), j.request.value(QStringLiteral("groupKey"), j.id)},
            {QStringLiteral("subtitle"), j.request.value(QStringLiteral("subtitle"))},
            // torrent-choice pin (spec 2026-07-11): Main.qml's resolver reads these
            // to skip the source search; empty when the job wasn't hand-picked.
            {QStringLiteral("infoHash"), j.request.value(QStringLiteral("infoHash"))},
            {QStringLiteral("fileIdx"), j.request.value(QStringLiteral("fileIdx"))},
            // play-while-arriving (2026-07-20): the resolved source url, "" until
            // resolved — the Downloads page offers Play only when this is non-empty.
            {QStringLiteral("url"), j.url},
            {QStringLiteral("headers"), j.request.value(QStringLiteral("headers"))},
            // disk-first arriving play (2026-07-31): the growing .part on disk, so the
            // player can read downloaded bytes instead of re-streaming them.
            {QStringLiteral("partPath"), j.partPath},
            {"parallel", j.parallel}, {"retryCount", j.retries}, {"torrentRoute", j.torrentRoute},
            {"resumable", !j.httpTag.isEmpty() && j.httpSize > 0},
            {QStringLiteral("state"), j.state},
            {QStringLiteral("error"), j.error},
            {QStringLiteral("ratio"), j.ratio},
            {QStringLiteral("received"), j.received},
            {QStringLiteral("total"), j.total},
            {QStringLiteral("speed"), j.speed},
            {QStringLiteral("etaSec"), j.etaSec}
        };
}

QVariantList DownloadStore::jobs() const {
    QVariantList out;
    for (const Job &job : m_jobs)
        if (job.request.value("kind") != "music") out.append(jobSnapshot(job));
    return out;
}

QVariantList DownloadStore::musicJobs(const QString &profileScope) const {
    QVariantList out;
    if (profileScope.isEmpty() || profileScope != m_musicProfileScope) return out;
    for (const Job &job : m_jobs)
        if (job.request.value("kind") == "music" && job.request.value("profileScope").toString() == profileScope)
        {
            auto row = jobSnapshot(job);
            // Project only the album identity and order, not the full tracklist on every tick.
            const auto music = job.request.value("music").toMap();
            const auto album = music.value("album").toMap();
            row.insert("albumId", album.value("id"));
            row.insert("albumTitle", album.value("title"));
            row.insert("trackIndex", music.value("trackIndex"));
            row.insert(QStringLiteral("jobToken"), job.jobToken);
            row.insert(QStringLiteral("profileScope"), profileScope);
            out.append(row);
        }
    return out;
}

QString DownloadStore::musicJobState(const QString &profileScope, const QString &videoId) const {
    if (profileScope.isEmpty() || profileScope != m_musicProfileScope) return {};
    const int index = jobIndex(musicJobId(profileScope, videoId));
    if (index < 0) return {};
    const auto &job = m_jobs.at(index);
    return job.request.value("kind") == "music" && job.request.value("profileScope").toString() == profileScope
        ? job.state : QString();
}

int DownloadStore::musicActiveCount() const {
    if (m_musicProfileScope.isEmpty()) return 0;
    int count = 0;
    for (const auto &job : m_jobs) {
        if (job.request.value("kind") == "music"
            && job.request.value("profileScope").toString() == m_musicProfileScope
            && job.state != QStringLiteral("failed")) ++count;
    }
    return count;
}

bool DownloadStore::hasVideo(const QString &id) const {
    return m_index.contains(id);
}

// ── paths / naming (unchanged) ──

QString DownloadStore::buildDefaultDownloadDir() const {
    if (DownloadMediaPaths::enabled())
        return QDir::toNativeSeparators(DownloadMediaPaths::root());
    QString base = QStandardPaths::writableLocation(QStandardPaths::DownloadLocation);
    if (base.isEmpty())
        base = QStandardPaths::writableLocation(QStandardPaths::MoviesLocation);
    if (base.isEmpty())
        base = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    if (base.isEmpty())
        base = QDir::homePath();
    const QString dir = QDir(base).filePath(QStringLiteral("Colosseum"));
    QDir().mkpath(dir);
    return QDir::toNativeSeparators(dir);
}

QString DownloadStore::musicDownloadDir(const QString &profileScope) const {
    if (profileScope.trimmed().isEmpty()) return {};
    const QString base = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    if (base.isEmpty() || !QDir::isAbsolutePath(base)) return {};
    const auto hash = QCryptographicHash::hash(profileScope.toUtf8(), QCryptographicHash::Sha256).toHex();
    return QDir::cleanPath(QDir(base).filePath(QStringLiteral("music/downloads/") + QString::fromLatin1(hash)));
}

bool DownloadStore::musicPathContained(const QString &path, const QString &profileScope) const {
    const QString root = musicDownloadDir(profileScope);
    const QString candidate = QDir::fromNativeSeparators(path);
    // Reject traversal/outside paths lexically before inspecting any filesystem prefix.
    if (root.isEmpty() || !QDir::isAbsolutePath(candidate)
        || QDir::cleanPath(candidate) != candidate) return false;
#ifdef Q_OS_WIN
    constexpr auto sensitivity = Qt::CaseInsensitive;
#else
    constexpr auto sensitivity = Qt::CaseSensitive;
#endif
    if (!candidate.startsWith(root + QLatin1Char('/'), sensitivity)) return false;
    QStringList prefixes;
    QString prefix = candidate;
    while (true) {
        prefixes.prepend(prefix);
        const QString parent = QFileInfo(prefix).absolutePath();
        if (parent == prefix) break;
        prefix = parent;
    }
    for (const auto &part : prefixes) {
        const QFileInfo info(part);
        // Check link status before exists/canonical lookup (including broken links).
        if (info.isSymLink() || info.isJunction()) return false;
        if (!info.exists()) return true;
        if (part != candidate && !info.isDir()) return false;
        if (part == candidate && !info.isFile()) return false;
        if (QString::compare(QDir::cleanPath(info.canonicalFilePath()), part, sensitivity) != 0) return false;
    }
    return true;
}

QString DownloadStore::buildOutputPath(const QVariantMap &request) const {
    if (request.value(QStringLiteral("kind")) == QStringLiteral("music")) {
        const QString scope = request.value(QStringLiteral("profileScope")).toString();
        const QString video = request.value(QStringLiteral("music")).toMap().value(QStringLiteral("videoId")).toString();
        const QString extension = request.value(QStringLiteral("extension")).toString();
        static const QRegularExpression videoId(QStringLiteral("\\A[A-Za-z0-9_-]{11}\\z"));
        static const QStringList extensions{QStringLiteral("m4a"), QStringLiteral("webm"), QStringLiteral("mp4"),
            QStringLiteral("opus"), QStringLiteral("ogg"), QStringLiteral("mp3"), QStringLiteral("aac"),
            QStringLiteral("flac"), QStringLiteral("wav")};
        if (scope.trimmed().isEmpty() || !videoId.match(video).hasMatch() || !extensions.contains(extension)) return {};
        const QString requested = request.value(QStringLiteral("outputPath")).toString();
        const QString path = requested.isEmpty()
            ? QDir(musicDownloadDir(scope)).filePath(video + QLatin1Char('.') + extension) : requested;
        if (!musicPathContained(path, scope) || QFileInfo(path).suffix() != extension) return {};
        return QDir::toNativeSeparators(path);
    }
    const QString requested = request.value(QStringLiteral("outputPath")).toString();
    if (!requested.isEmpty())
        return QDir::toNativeSeparators(requested);

    if (DownloadMediaPaths::enabled()) {
        return DownloadMediaPaths::allocate(DownloadMediaPaths::videoPath(
            request.value(QStringLiteral("kind")).toString(),
            request.value(QStringLiteral("title")).toString(),
            request.value(QStringLiteral("subtitle")).toString(),
            request.value(QStringLiteral("seriesTitle")).toString(),
            request.value(QStringLiteral("season")).toInt(),
            request.value(QStringLiteral("episode")).toInt(),
            extensionFromUrl(request.value(QStringLiteral("url")).toString())));
    }

    QString stem = sanitizeFilePart(request.value(QStringLiteral("title")).toString());
    if (stem.isEmpty())
        stem = QStringLiteral("video");
    const QString subtitle = sanitizeFilePart(request.value(QStringLiteral("subtitle")).toString());
    if (!subtitle.isEmpty())
        stem += QStringLiteral(" - ") + subtitle;
    stem += QStringLiteral(" - ") + QDateTime::currentDateTime().toString(QStringLiteral("yyyyMMdd_hhmmss"));
    return QDir::toNativeSeparators(QDir(m_defaultDownloadDir).filePath(stem + QStringLiteral(".") + extensionFromUrl(request.value(QStringLiteral("url")).toString())));
}

QString DownloadStore::sanitizeFilePart(const QString &value) const {
    QString out = value.simplified();
    out.replace(QRegularExpression(QStringLiteral("[\\\\/:*?\"<>|]+")), QStringLiteral("_"));
    out = out.trimmed();
    if (out.size() > 90)
        out = out.left(90).trimmed();
    return out;
}

QString DownloadStore::extensionFromUrl(const QString &url) const {
    const QString path = QUrl(url).path().toLower();
    const QString suffix = QFileInfo(path).suffix();
    if (suffix == QStringLiteral("mkv") || suffix == QStringLiteral("mp4") || suffix == QStringLiteral("webm") || suffix == QStringLiteral("mov"))
        return suffix;
    return QStringLiteral("mp4");
}

// ── persistence: library index + in-flight queue ──

QString DownloadStore::baseDir() const {
    const QString base = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
                         + QStringLiteral("/videos");
    QDir().mkpath(base);
    return base;
}

void DownloadStore::loadIndex() {
    QFile f(baseDir() + QStringLiteral("/index.json"));
    if (!f.open(QIODevice::ReadOnly))
        return;
    const QJsonObject rootObj = QJsonDocument::fromJson(f.readAll()).object();
    for (auto it = rootObj.constBegin(); it != rootObj.constEnd(); ++it) {
        const QJsonObject o = it.value().toObject();
        Entry e;
        e.id = it.key();
        e.kind = o.value(QStringLiteral("kind")).toString();
        if (e.kind == QStringLiteral("music")) {
            e.profileScope = o.value(QStringLiteral("profileScope")).toString();
            e.extension = o.value(QStringLiteral("extension")).toString();
            e.music = o.value(QStringLiteral("music")).toObject().toVariantMap();
        }
        e.title = o.value(QStringLiteral("title")).toString();
        e.subtitle = o.value(QStringLiteral("subtitle")).toString();
        e.seriesTitle = o.value(QStringLiteral("seriesTitle")).toString();
        e.season = o.value(QStringLiteral("season")).toInt();
        e.episode = o.value(QStringLiteral("episode")).toInt();
        e.path = DownloadMediaPaths::resolved(o.value(QStringLiteral("path")).toString());
        e.art = o.value(QStringLiteral("art")).toString();
        e.bytes = qint64(o.value(QStringLiteral("bytes")).toDouble());
        e.addedAt = qint64(o.value(QStringLiteral("addedAt")).toDouble());
        if (!e.path.isEmpty())
            m_index.insert(e.id, e);
    }
    qInfo("[download] loaded video index: %d files", int(m_index.size()));
}

bool DownloadStore::saveIndex() const {
    QJsonObject rootObj;
    for (auto it = m_index.constBegin(); it != m_index.constEnd(); ++it) {
        const Entry &e = it.value();
        QJsonObject entry{
            {QStringLiteral("kind"), e.kind},
            {QStringLiteral("title"), e.title},
            {QStringLiteral("subtitle"), e.subtitle},
            {QStringLiteral("seriesTitle"), e.seriesTitle},
            {QStringLiteral("season"), e.season},
            {QStringLiteral("episode"), e.episode},
            {QStringLiteral("path"), e.path},
            {QStringLiteral("art"), e.art},
            {QStringLiteral("bytes"), double(e.bytes)},
            {QStringLiteral("addedAt"), double(e.addedAt)}
        };
        if (e.kind == QStringLiteral("music")) {
            entry.insert(QStringLiteral("profileScope"), e.profileScope);
            entry.insert(QStringLiteral("extension"), e.extension);
            entry.insert(QStringLiteral("music"), QJsonObject::fromVariantMap(e.music));
        }
        rootObj.insert(it.key(), entry);
    }
    QSaveFile f(baseDir() + QStringLiteral("/index.json"));
    const QByteArray bytes = QJsonDocument(rootObj).toJson(QJsonDocument::Compact);
    return f.open(QIODevice::WriteOnly) && f.write(bytes) == bytes.size() && f.commit();
}

void DownloadStore::loadQueue() {
    QFile f(baseDir() + QStringLiteral("/queue.json"));
    if (!f.open(QIODevice::ReadOnly))
        return;
    const QJsonArray arr = QJsonDocument::fromJson(f.readAll()).array();
    for (const QJsonValue &v : arr) {
        const QJsonObject o = v.toObject();
        const QString leftover = o.value(QStringLiteral("leftover")).toString();
        if (!leftover.isEmpty()) {
            m_leftovers.append(leftover);
            continue;
        }
        Job j;
        j.request = o.value(QStringLiteral("request")).toObject().toVariantMap();
        j.request.remove("headers");
        j.request.remove("url");
        j.id = j.request.value(QStringLiteral("id")).toString();
        if (j.id.isEmpty())
            continue;
        if (j.request.value("kind") == "music" && !validMusicRequest(j.request)) continue;
        if (j.request.value(QStringLiteral("groupKey")).toString().isEmpty())
            j.request.insert(QStringLiteral("groupKey"), groupKeyFor(j.request));
        const QString state = o.value(QStringLiteral("state")).toString();
        // failed and paused survive restarts as themselves; in-flight states
        // rehydrate as queued (their URL was session-ephemeral anyway).
        j.state = (state == QStringLiteral("failed") || state == QStringLiteral("paused"))
                      ? state : QStringLiteral("queued");
        j.outputPath = o.value(QStringLiteral("outputPath")).toString();
        if (j.request.value("kind") == "music"
            && !j.outputPath.isEmpty() && !musicPathContained(j.outputPath, j.request.value("profileScope").toString())) continue;
        if (!j.outputPath.isEmpty())
            j.partPath = j.outputPath + QStringLiteral(".part");
        j.error = o.value(QStringLiteral("error")).toString();
        j.httpTag = strongTag(o.value("httpETag").toString().toLatin1());
        j.httpSource = o.value("httpSource").toString().toLatin1();
        j.httpResource = o.value("httpResource").toString().toLatin1();
        j.httpSize = o.value("httpSize").toInteger(-1);
        if (pinnedRecovery()) {
            j.partialInfoHash = o.value(QStringLiteral("partialInfoHash")).toString();
            j.partialFileIdx = o.value(QStringLiteral("partialFileIdx")).toInt(-1);
            // Older queues already pinned an exact torrent before starting HTTP.
            // Preserve those partials on upgrade; hash-only/unpinned jobs cannot
            // establish the identity of existing bytes and must start cleanly.
            if (!o.contains(QStringLiteral("partialInfoHash")) && QFileInfo(j.partPath).isFile()) {
                const QString hash = j.request.value(QStringLiteral("infoHash")).toString().trimmed().toLower();
                bool indexOk = false;
                const int fileIdx = j.request.value(QStringLiteral("fileIdx")).toInt(&indexOk);
                static const QRegularExpression validHash(QStringLiteral("^(?:[0-9a-f]{40}|[0-9a-f]{64})$"));
                if (indexOk && fileIdx >= 0 && validHash.match(hash).hasMatch()) {
                    j.partialInfoHash = hash;
                    j.partialFileIdx = fileIdx;
                }
            }
        }
        m_jobs.append(j);
    }
    if (!m_jobs.isEmpty())
        qInfo("[download] restored %d queued video jobs", int(m_jobs.size()));
    sweepLeftovers();
}

void DownloadStore::sweepLeftovers() {
    if (m_leftovers.isEmpty() || DownloadMediaPaths::moving())
        return;
    m_leftovers.removeIf([this](const QString &part) {
        // Downloading the same title again reuses the path, so the file is wanted.
        for (const Job &job : std::as_const(m_jobs))
            if (job.partPath == part) return true;
        if (!part.endsWith(QStringLiteral(".part"))) return true;
        return !DownloadMediaPaths::waitingForDrive(part) && DownloadFileOps::removeFile(part).success;
    });
    saveQueue();
}

bool DownloadStore::saveQueue() const {
    QJsonArray arr;
    for (const Job &j : m_jobs) {
        if (j.state == QStringLiteral("done"))
            continue;   // display-only lingering; a restart starts the zone fresh
        auto durable = j.request;
        // Always resolve again after restart. Never serialize bearer headers
        // or the signed URL used for this attempt.
        durable.remove("url");
        durable.remove("headers");
        QJsonObject entry{
            {QStringLiteral("request"), QJsonObject::fromVariantMap(durable)},
            {QStringLiteral("state"), j.state},
            {QStringLiteral("error"), j.error},
            {QStringLiteral("outputPath"), j.outputPath}
        };
        if (!j.httpTag.isEmpty()) {
            entry.insert("httpETag", QString::fromLatin1(j.httpTag));
            entry.insert("httpSource", QString::fromLatin1(j.httpSource));
            entry.insert("httpSize", j.httpSize);
            entry.insert("httpResource", QString::fromLatin1(j.httpResource));
        }
        if (pinnedRecovery()) {
            entry.insert(QStringLiteral("partialInfoHash"), j.partialInfoHash);
            entry.insert(QStringLiteral("partialFileIdx"), j.partialFileIdx);
        }
        arr.append(entry);
    }
    for (const QString &part : m_leftovers)
        arr.append(QJsonObject{{QStringLiteral("leftover"), part}});
    QSaveFile f(baseDir() + QStringLiteral("/queue.json"));
    const auto data = QJsonDocument(arr).toJson(QJsonDocument::Compact);
    return f.open(QIODevice::WriteOnly) && f.write(data) == data.size() && f.commit();
}

void DownloadStore::recordFinished(const Job &job, qint64 bytes) {
    Entry e;
    e.id = job.id;
    e.kind = job.request.value(QStringLiteral("kind")).toString();
    if (e.kind == QStringLiteral("music")) {
        e.profileScope = job.request.value(QStringLiteral("profileScope")).toString();
        e.extension = job.request.value(QStringLiteral("extension")).toString();
        e.music = job.request.value(QStringLiteral("music")).toMap();
    }
    e.season = job.request.value(QStringLiteral("season")).toInt();
    e.episode = job.request.value(QStringLiteral("episode")).toInt();
    if (e.kind.isEmpty())
        e.kind = (e.season > 0 || e.episode > 0) ? QStringLiteral("episode") : QStringLiteral("movie");
    e.title = job.request.value(QStringLiteral("title")).toString();
    e.subtitle = job.request.value(QStringLiteral("subtitle")).toString();
    e.seriesTitle = job.request.value(QStringLiteral("seriesTitle")).toString();
    if (e.seriesTitle.isEmpty() && e.kind == QStringLiteral("episode"))
        e.seriesTitle = e.title;
    e.art = job.request.value(QStringLiteral("art")).toString();
    e.path = job.outputPath;
    e.bytes = bytes;
    e.addedAt = QDateTime::currentSecsSinceEpoch();
    m_index.insert(e.id, e);
    saveIndex();
    emit libraryChanged();
}

QVariantList DownloadStore::downloadedVideos() const {
    QVariantList out;
    for (auto it = m_index.constBegin(); it != m_index.constEnd(); ++it) {
        const Entry &e = it.value();
        if (e.kind == QStringLiteral("music")) continue;
        out.append(QVariantMap{
            {QStringLiteral("id"), e.id},
            {QStringLiteral("kind"), e.kind},
            {QStringLiteral("title"), e.title},
            {QStringLiteral("subtitle"), e.subtitle},
            {QStringLiteral("seriesTitle"), e.seriesTitle},
            {QStringLiteral("season"), e.season},
            {QStringLiteral("episode"), e.episode},
            {QStringLiteral("path"), e.path},
            {QStringLiteral("art"), e.art},
            {QStringLiteral("bytes"), e.bytes},
            {QStringLiteral("addedAt"), e.addedAt},
            {QStringLiteral("missing"), DownloadMediaPaths::waitingForDrive(e.path) || !QFile::exists(e.path)}
        });
    }
    return out;
}

QVariantList DownloadStore::downloadedMusic(const QString &profileScope) const {
    QVariantList out;
    if (profileScope.trimmed().isEmpty() || profileScope != m_musicProfileScope) return out;
    for (auto it = m_index.constBegin(); it != m_index.constEnd(); ++it) {
        const Entry &e = it.value();
        if (e.kind != QStringLiteral("music") || e.profileScope != profileScope
            || !validMusicRequest({{"id", e.id}, {"profileScope", e.profileScope}, {"music", e.music}})
            || !musicPathContained(e.path, profileScope) || !QFileInfo(e.path).isFile()) continue;
        const auto album = e.music.value("album").toMap();
        const auto track = album.value("tracks").toList().at(e.music.value("trackIndex").toInt()).toMap();
        out.append(QVariantMap{{QStringLiteral("id"), e.id}, {QStringLiteral("kind"), QStringLiteral("music")},
            {QStringLiteral("path"), e.path}, {QStringLiteral("bytes"), e.bytes},
            {QStringLiteral("title"), e.title}, {QStringLiteral("artist"), track.value("artist", e.subtitle)},
            {QStringLiteral("cover"), e.art},
            {QStringLiteral("addedAt"), e.addedAt}, {QStringLiteral("music"), e.music},
            {QStringLiteral("available"), true}});
    }
    return out;
}

QVariantMap DownloadStore::musicResource(const QString &profileScope, const QString &videoId) const {
    static const QRegularExpression validId(QStringLiteral("\\A[A-Za-z0-9_-]{11}\\z"));
    if (!validId.match(videoId).hasMatch()) return {};
    for (const auto &value : downloadedMusic(profileScope)) {
        const auto entry = value.toMap();
        if (entry.value(QStringLiteral("music")).toMap().value(QStringLiteral("videoId")) != videoId) continue;
        return {{QStringLiteral("url"), QUrl::fromLocalFile(entry.value(QStringLiteral("path")).toString()).toString()},
            {QStringLiteral("headers"), QVariantMap{}}, {QStringLiteral("videoId"), videoId},
            {QStringLiteral("qualityLabel"), QStringLiteral("Downloaded")}};
    }
    return {};
}

QList<DownloadLocation::Item> DownloadStore::managedDownloadItems() const {
    QList<DownloadLocation::Item> result;
    for (const Entry &entry : m_index) {
        // Music downloads live in Vinyl's per-profile music folder, not the video layout.
        if (entry.kind == QStringLiteral("music"))
            continue;
        result.append({entry.path, DownloadMediaPaths::videoPath(entry.kind, entry.title,
            entry.subtitle, entry.seriesTitle, entry.season, entry.episode, QFileInfo(entry.path).suffix()), {}});
    }
    return result;
}

void DownloadStore::refreshDownloadPaths() {
    if (DownloadMediaPaths::enabled())
        m_defaultDownloadDir = QDir::toNativeSeparators(DownloadMediaPaths::root());
    for (Entry &entry : m_index)
        entry.path = DownloadMediaPaths::resolved(entry.path);
    m_lastDonePath = DownloadMediaPaths::resolved(m_lastDonePath);
    saveIndex();
    emit libraryChanged();
    touch();
}

QVariantMap DownloadStore::removeVideo(const QString &id) {
    const auto it = m_index.constFind(id);
    if (it != m_index.constEnd() && it.value().kind == QStringLiteral("music"))
        return DownloadFileOps::toMap({false, tr("This is a music download.")});
    return removeEntry(id);
}

QVariantMap DownloadStore::dismissMissingVideo(const QString &id, const QString &expectedPath, qint64 expectedAddedAt)
{
    auto it = m_index.find(id);
    if (it == m_index.end())
        return DownloadFileOps::toMap({true, {}});
    if (it->kind == QStringLiteral("music"))
        return DownloadFileOps::toMap({false, tr("This is a music download.")});
    const auto result = DownloadFileOps::checkMissingDismissal(it->path, expectedPath,
        it->addedAt, expectedAddedAt);
    if (!result.success)
        return DownloadFileOps::toMap(result);
    const Entry previous = it.value();
    m_index.erase(it);
    if (!saveIndex()) {
        m_index.insert(id, previous);
        return DownloadFileOps::toMap({false, tr("The Downloads entry could not be saved.")});
    }
    emit libraryChanged();
    emit removed(id);
    return DownloadFileOps::toMap(result);
}

QVariantMap DownloadStore::removeMusic(const QString &id, const QString &profileScope) {
    if (profileScope.isEmpty() || profileScope != m_musicProfileScope)
        return DownloadFileOps::toMap({false, tr("This music download is unavailable.")});
    const auto it = m_index.constFind(id);
    if (it == m_index.constEnd())
        return DownloadFileOps::toMap({true, QString()});
    const auto &entry = it.value();
    if (entry.kind != QStringLiteral("music") || entry.profileScope != profileScope
        || !musicPathContained(entry.path, profileScope))
        return DownloadFileOps::toMap({false, tr("This music download is unavailable.")});
    const auto result = removeEntry(id);
    if (result.value(QStringLiteral("success")).toBool()) touch();
    return result;
}

QVariantMap DownloadStore::removeEntry(const QString &id) {
    const auto it = m_index.constFind(id);
    if (it == m_index.constEnd())
        return DownloadFileOps::toMap({true, QString()});
    if (DownloadMediaPaths::moving() || DownloadMediaPaths::waitingForDrive(it.value().path))
        return DownloadFileOps::toMap({false, tr("The download location is unavailable.")});
    const auto result = DownloadFileOps::removeFile(it.value().path);
    if (!result.success) {
        qWarning() << "[downloads] delete failed" << id << result.message;
        return DownloadFileOps::toMap(result);
    }
    m_index.remove(id);
    saveIndex();
    emit libraryChanged();
    emit removed(id);
    return DownloadFileOps::toMap(result);
}

// ── dev selftest harness (headless proof, house pattern) ──

void DownloadStore::selfTest(const QString &mode) {
    auto check = [](bool ok, const char *what) {
        qInfo("[videoq-selftest] %s: %s", ok ? "PASS" : "FAIL", what);
    };
    if (!m_jobs.isEmpty()) {
        qWarning("[videoq-selftest] SKIPPED: %d real jobs in the queue - the harness "
                 "needs an empty queue (its pump would promote a real job before QML "
                 "can answer needResolve). Finish or cancel them first.",
                 int(m_jobs.size()));
        return;
    }
    if (mode == QStringLiteral("exactrow")) {
        // Job A promotes to resolving (the "active" job; no resolver answers in
        // the harness, so it just holds the slot). Job B stays queued.
        enqueue({{QStringLiteral("id"), QStringLiteral("selftest:1:1")},
                 {QStringLiteral("kind"), QStringLiteral("episode")},
                 {QStringLiteral("title"), QStringLiteral("Selftest A")},
                 {QStringLiteral("seriesTitle"), QStringLiteral("Selftest")},
                 {QStringLiteral("season"), 1}, {QStringLiteral("episode"), 1}});
        enqueue({{QStringLiteral("id"), QStringLiteral("selftest:1:2")},
                 {QStringLiteral("kind"), QStringLiteral("episode")},
                 {QStringLiteral("title"), QStringLiteral("Selftest B")},
                 {QStringLiteral("seriesTitle"), QStringLiteral("Selftest")},
                 {QStringLiteral("season"), 1}, {QStringLiteral("episode"), 2}});
        failJob(QStringLiteral("selftest:1:2"), QStringLiteral("selftest failure"));
        const int f = jobIndex(QStringLiteral("selftest:1:2"));
        check(f >= 0 && m_jobs.at(f).state == QStringLiteral("failed"),
              "job B failed and stays listed");
        check(f >= 0 && m_jobs.at(f).speed == 0.0 && m_jobs.at(f).etaSec == -1,
              "failed row reports no stale speed/ETA");
        cancelJob(QStringLiteral("selftest:1:2"));   // the bug's exact click
        check(jobIndex(QStringLiteral("selftest:1:2")) < 0, "failed row removed");
        const int a = jobIndex(QStringLiteral("selftest:1:1"));
        check(a >= 0 && m_jobs.at(a).state == QStringLiteral("resolving"),
              "active job untouched by exact-row cancel");
        cancelJob(QStringLiteral("selftest:1:1"));   // clean up
    }
    else if (mode == QStringLiteral("group")) {
        enqueueBatch({
            QVariantMap{{QStringLiteral("id"), QStringLiteral("selftest:2:1")},
                        {QStringLiteral("kind"), QStringLiteral("episode")},
                        {QStringLiteral("title"), QStringLiteral("Selftest S2E1")},
                        {QStringLiteral("seriesTitle"), QStringLiteral("Selftest")},
                        {QStringLiteral("season"), 2}, {QStringLiteral("episode"), 1}},
            QVariantMap{{QStringLiteral("id"), QStringLiteral("selftest:2:2")},
                        {QStringLiteral("kind"), QStringLiteral("episode")},
                        {QStringLiteral("title"), QStringLiteral("Selftest S2E2")},
                        {QStringLiteral("seriesTitle"), QStringLiteral("Selftest")},
                        {QStringLiteral("season"), 2}, {QStringLiteral("episode"), 2}}});
        const QString gk1 = m_jobs.at(jobIndex(QStringLiteral("selftest:2:1")))
                                .request.value(QStringLiteral("groupKey")).toString();
        const QString gk2 = m_jobs.at(jobIndex(QStringLiteral("selftest:2:2")))
                                .request.value(QStringLiteral("groupKey")).toString();
        check(gk1 == QStringLiteral("selftest:s2") && gk1 == gk2,
              "batch shares one derived groupKey");
        enqueue({{QStringLiteral("id"), QStringLiteral("mal:111:2:1")},
                 {QStringLiteral("kind"), QStringLiteral("episode")},
                 {QStringLiteral("title"), QStringLiteral("Selftest Anime A")},
                 {QStringLiteral("seriesTitle"), QStringLiteral("Anime A")},
                 {QStringLiteral("season"), 2}, {QStringLiteral("episode"), 1}});
        enqueue({{QStringLiteral("id"), QStringLiteral("mal:222:2:1")},
                 {QStringLiteral("kind"), QStringLiteral("episode")},
                 {QStringLiteral("title"), QStringLiteral("Selftest Anime B")},
                 {QStringLiteral("seriesTitle"), QStringLiteral("Anime B")},
                 {QStringLiteral("season"), 2}, {QStringLiteral("episode"), 1}});
        const QString ga = m_jobs.at(jobIndex(QStringLiteral("mal:111:2:1")))
                               .request.value(QStringLiteral("groupKey")).toString();
        const QString gb = m_jobs.at(jobIndex(QStringLiteral("mal:222:2:1")))
                               .request.value(QStringLiteral("groupKey")).toString();
        check(ga == QStringLiteral("mal:111:s2") && gb == QStringLiteral("mal:222:s2"),
              "different anime series never share a groupKey");
        enqueue({{QStringLiteral("id"), QStringLiteral("selftest-movie")},
                 {QStringLiteral("kind"), QStringLiteral("movie")},
                 {QStringLiteral("title"), QStringLiteral("Selftest Movie")}});
        check(m_jobs.at(jobIndex(QStringLiteral("selftest-movie")))
                  .request.value(QStringLiteral("groupKey")).toString()
                  == QStringLiteral("selftest-movie"),
              "a movie keys by its own id");
        // done-linger: E1 lands while E2 is still live -> E1 lingers as "done"
        m_jobs[jobIndex(QStringLiteral("selftest:2:1"))].state = QStringLiteral("done");
        pruneGroupIfSettled(QStringLiteral("selftest:s2"));
        check(jobIndex(QStringLiteral("selftest:2:1")) >= 0,
              "done row lingers while a sibling is live");
        m_jobs[jobIndex(QStringLiteral("selftest:2:2"))].state = QStringLiteral("done");
        pruneGroupIfSettled(QStringLiteral("selftest:s2"));
        check(jobIndex(QStringLiteral("selftest:2:1")) < 0
                  && jobIndex(QStringLiteral("selftest:2:2")) < 0,
              "group prunes when its last row lands");
        cancelJob(QStringLiteral("mal:111:2:1"));
        cancelJob(QStringLiteral("mal:222:2:1"));
        cancelJob(QStringLiteral("selftest-movie"));
    }
    else if (mode == QStringLiteral("speed")) {
        Job j;
        sampleProgress(j, 0, 10000000, 1000);          // first tick only records baseline
        sampleProgress(j, 1000000, 10000000, 2000);    // 1 MB in 1 s
        check(j.speed > 900000.0 && j.speed < 1100000.0, "EMA speed near 1 MB/s");
        check(j.etaSec == 9, "eta = remaining bytes / speed");
        sampleProgress(j, 1100000, 10000000, 2100);    // 100 ms later: throttled
        check(j.lastSampleMs == 2000, "sampling throttled to 2 Hz");
    }
    else if (mode == QStringLiteral("pause")) {
        enqueue({{QStringLiteral("id"), QStringLiteral("selftest:3:1")},
                 {QStringLiteral("kind"), QStringLiteral("episode")},
                 {QStringLiteral("title"), QStringLiteral("Selftest P1")},
                 {QStringLiteral("seriesTitle"), QStringLiteral("Selftest")},
                 {QStringLiteral("season"), 3}, {QStringLiteral("episode"), 1}});
        enqueue({{QStringLiteral("id"), QStringLiteral("selftest:3:2")},
                 {QStringLiteral("kind"), QStringLiteral("episode")},
                 {QStringLiteral("title"), QStringLiteral("Selftest P2")},
                 {QStringLiteral("seriesTitle"), QStringLiteral("Selftest")},
                 {QStringLiteral("season"), 3}, {QStringLiteral("episode"), 2}});
        pauseJob(QStringLiteral("selftest:3:2"));
        int p = jobIndex(QStringLiteral("selftest:3:2"));
        check(p >= 0 && m_jobs.at(p).state == QStringLiteral("paused"),
              "queued row pauses");
        pauseJob(QStringLiteral("selftest:3:1"));   // the resolving/active row
        const int a = jobIndex(QStringLiteral("selftest:3:1"));
        check(a >= 0 && m_jobs.at(a).state == QStringLiteral("paused"),
              "active row pauses and frees the slot");
        pump();
        p = jobIndex(QStringLiteral("selftest:3:2"));
        check(m_jobs.at(p).state == QStringLiteral("paused"), "pump skips paused rows");
        resumeJob(QStringLiteral("selftest:3:2"));
        p = jobIndex(QStringLiteral("selftest:3:2"));
        check(m_jobs.at(p).state == QStringLiteral("resolving")
                  || m_jobs.at(p).state == QStringLiteral("queued"),
              "resume re-queues (and may promote)");
        cancelJob(QStringLiteral("selftest:3:1"));
        cancelJob(QStringLiteral("selftest:3:2"));
    }
}


bool DownloadStore::executionAllowed() const {
    return !pinnedRecovery() || m_foreground || m_backgroundExecutionAllowed;
}


void DownloadStore::feedTorrentUrl(const QString &id, const QString &url,
                                   const QString &infoHash, int fileIdx) {
    const int i = jobIndex(id);
    if (i < 0 || url.isEmpty() || !executionAllowed() || m_jobs.at(i).request.value("kind") == "music"
        || m_jobs.at(i).state != QStringLiteral("resolving"))
        return;
    Job &j = m_jobs[i];
    if (pinnedRecovery()) {
        const QString hash = infoHash.trimmed().toLower();
        if (!hasExactTorrentIdentity(hash, fileIdx)) {
            failJob(id, QStringLiteral("Invalid resolved torrent identity"));
            return;
        }
        if (j.partialInfoHash != hash || j.partialFileIdx != fileIdx)
            j.resumeFromPart = false;
        j.partialInfoHash = hash;
        j.partialFileIdx = fileIdx;
        j.request.insert(QStringLiteral("infoHash"), hash);
        j.request.insert(QStringLiteral("fileIdx"), fileIdx);
    }
    j.torrentRoute = true;
    j.request.remove("headers");
    j.url = url;
    startHttp(j);
}


void DownloadStore::setForeground(bool foreground) {
    if (!pinnedRecovery() || m_foreground == foreground)
        return;
    const bool wasAvailable = executionAllowed();
    m_foreground = foreground;
    const bool available = executionAllowed();
    if (wasAvailable != available)
        transitionExecutionAvailability(available);
}


void DownloadStore::setBackgroundExecutionAllowed(bool allowed) {
    if (!pinnedRecovery() || m_backgroundExecutionAllowed == allowed)
        return;
    const bool wasAvailable = executionAllowed();
    m_backgroundExecutionAllowed = allowed;
    const bool available = executionAllowed();
    if (wasAvailable != available)
        transitionExecutionAvailability(available);
}


void DownloadStore::transitionExecutionAvailability(bool available) {
    if (!available) {
        // Fence source-search callbacks before disconnecting HTTP replies. A
        // service lease keeps the existing resolver/network work alive because
        // this transition runs only after foreground AND lease are both lost.
        emit resolutionReset();
        const auto retiringRoute = [](const Job &j) {
            const QString host = QUrl(j.url).host();
            return !j.partialInfoHash.isEmpty() || host == QStringLiteral("127.0.0.1")
                || host == QStringLiteral("::1") || host == QStringLiteral("localhost");
        };
        QStringList ids;
        for (const Job &j : m_jobs)
            if ((j.state == QStringLiteral("queued") || j.state == QStringLiteral("resolving")
                 || j.state == QStringLiteral("downloading")))
                ids.append(j.id);
        for (const QString &id : ids) {
            pauseJob(id);
            const int i = jobIndex(id);
            if (i < 0) continue;
            Job &j = m_jobs[i];
            j.lifecyclePaused = true;
            qInfo() << "[videoq] lifecycle paused" << id << "retained bytes"
                    << QFileInfo(j.partPath).size();
        }
        // Local/torrent URLs retire with the streaming engine. Direct HTTP URLs
        // remain available so their exact URL can Range-resume after a lease
        // returns. Manually paused jobs never enter lifecyclePaused.
        for (Job &j : m_jobs) {
            if (retiringRoute(j))
                j.url.clear();
        }
        saveQueue();
    } else {
        QStringList ids;
        for (const Job &j : m_jobs)
            if (j.lifecyclePaused) ids.append(j.id);
        for (const QString &id : ids)
            resumeJob(id);
        pump();
    }
}


bool DownloadStore::localFileAvailable(const QString &path) const {
    if (path.isEmpty())
        return false;

    QString localPath;
    // QUrl parses a Windows drive letter as a URI scheme. Keep absolute paths
    // in their filesystem representation before considering URL syntax.
    if (QDir::isAbsolutePath(path)) {
        localPath = path;
    } else {
        const QUrl url(path);
        if (url.scheme().isEmpty()) {
            localPath = path;
        } else if (url.scheme().compare(QStringLiteral("file"), Qt::CaseInsensitive) == 0
                   && url.isValid()) {
            localPath = url.toLocalFile();
        } else {
            return false;
        }
    }

    if (localPath.isEmpty())
        return false;

    const QString resolved = DownloadMediaPaths::resolved(localPath);
    if (DownloadMediaPaths::waitingForDrive(resolved))
        return false;
    const QFileInfo info(resolved);
    return info.isFile() && info.isReadable();
}
