#include "MangaDownloader.h"
#include <QTemporaryDir>
#include "DownloadOrder.h"
#include "DownloadBandwidth.h"
#include "CbzArchive.h"
#include "ComicCoverId.h"
#include "DownloadFileOps.h"
#include "DownloadMediaPaths.h"
#include "MangaPageTransport.h"
#include "WeebCentralScraper.h"
#include "TankoyomiChapterService.h"
#include "TankoyomiIdentity.h"
#include "TankoyomiNetworkPolicy.h"

#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QMutex>
#include <QPointer>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QSaveFile>
#include <QtConcurrent>
#include <QStandardPaths>
#include <QTimer>
#include <QUrl>
#include <QDebug>
#include <QImage>

#include <algorithm>
#include <utility>

namespace {
constexpr qint64 kLiveCacheBytes = 300LL * 1024 * 1024;
constexpr int kLiveCacheChapters = 3;
constexpr int kLiveReadAhead = 5;

QString liveSourceHash(const QString& url)
{
    return QString::fromLatin1(QCryptographicHash::hash(url.toUtf8(), QCryptographicHash::Sha256).toHex());
}

QJsonObject readLiveManifest(const QString& dir)
{
    QFile file(dir + QStringLiteral("/manifest.json"));
    if (!file.open(QIODevice::ReadOnly) || file.size() > 2 * 1024 * 1024) return {};
    return QJsonDocument::fromJson(file.readAll()).object();
}

bool writeLiveJson(const QString& path, const QJsonObject& object)
{
    const QByteArray bytes = QJsonDocument(object).toJson(QJsonDocument::Compact);
    QSaveFile file(path);
    return file.open(QIODevice::WriteOnly) && file.write(bytes) == bytes.size() && file.commit();
}

qint64 liveDirectoryBytes(const QString& path)
{
    qint64 bytes = 0;
    QDirIterator it(path, QDir::Files | QDir::NoSymLinks, QDirIterator::Subdirectories);
    while (it.hasNext()) { it.next(); bytes += it.fileInfo().size(); }
    return bytes;
}

// Called only on workers holding m_liveCacheMutex. The protected chapter is never evicted
// while its reader can use it; a single over-budget chapter fails honestly instead.
bool trimLiveCache(const QString& root, const QString& protectedDir = {}, qint64 incoming = 0)
{
    if (QFileInfo(root).isSymLink()) return false;
    struct Cached { QString path; qint64 used; qint64 bytes; };
    QList<Cached> chapters;
    qint64 total = 0;
    const QDir base(root);
    for (const QFileInfo& directory : base.entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot | QDir::NoSymLinks)) {
        const QString path = directory.absoluteFilePath();
        if (path != protectedDir && readLiveManifest(path).value(QStringLiteral("schemaVersion")).toInt() != 1) {
            if (!QDir(path).removeRecursively()) return false;
            continue; // interrupted preparation, not a reusable chapter
        }
        const QFileInfo touched(path + QStringLiteral("/access.json"));
        const qint64 bytes = liveDirectoryBytes(path);
        chapters.append({path, touched.lastModified().toMSecsSinceEpoch(), bytes});
        total += bytes;
    }
    std::sort(chapters.begin(), chapters.end(), [](const Cached& a, const Cached& b) {
        return a.used == b.used ? a.path < b.path : a.used < b.used;
    });
    int retained = chapters.size();
    for (const Cached& chapter : chapters) {
        if (retained <= kLiveCacheChapters && total + incoming <= kLiveCacheBytes) break;
        if (chapter.path == protectedDir) continue;
        if (!QDir(chapter.path).removeRecursively()) return false;
        total -= chapter.bytes;
        --retained;
    }
    return retained <= kLiveCacheChapters && total + incoming <= kLiveCacheBytes;
}

QString reusableLiveFile(const QString& directory, int page)
{
    const QDir dir(directory);
    const QString prefix = QStringLiteral("page_%1.").arg(page, 3, 10, QChar('0'));
    for (const QFileInfo& file : dir.entryInfoList({prefix + QLatin1Char('*')}, QDir::Files | QDir::NoSymLinks)) {
        if (file.size() <= 1024) continue;
        const QString suffix = file.suffix().toLower();
        if (suffix != QLatin1String("jpg") && suffix != QLatin1String("jpeg")
            && suffix != QLatin1String("png") && suffix != QLatin1String("webp")
            && suffix != QLatin1String("gif") && suffix != QLatin1String("avif")) continue;
        QFile source(file.absoluteFilePath());
        if (!source.open(QIODevice::ReadOnly)) continue;
        const QByteArray magic = source.read(32);
        if (magic.startsWith("<!DOCTYPE") || magic.startsWith("<!doctype")
            || magic.startsWith("<html")) continue;
        return file.fileName();
    }
    return {};
}
} // namespace

// ---------------------------------------------------------------------------
// ctor / dtor
// ---------------------------------------------------------------------------
MangaDownloader::MangaDownloader(QNetworkAccessManager* nam, QObject* parent,
                                 MangaImageHostResolver::Lookup lookup,
                                 DownloadFileOps::Remover cleanupRemover,
                                 TankoyomiChapterService* tankoyomi,
                                 RetryScheduler retryScheduler)
    : QObject(parent), m_nam(nam), m_tankoyomi(tankoyomi),
      m_hostResolver(std::move(lookup)), m_cleanupRemover(std::move(cleanupRemover)),
      m_liveCacheMutex(std::make_shared<QMutex>()), m_retryScheduler(std::move(retryScheduler))
{
    if (!m_tankoyomi) m_tankoyomi = new TankoyomiChapterService(nam, this);
    if (!m_retryScheduler) {
        m_retryScheduler = [](int delay, QObject* context, std::function<void()> callback) {
            QTimer::singleShot(delay, context, std::move(callback));
        };
    }
    loadIndex();
    initializeLiveCache();
}

MangaDownloader::~MangaDownloader()
{
    QSet<Job*> jobs = m_stoppingLiveJobs;
    if (m_liveJob) jobs.insert(m_liveJob);
    for (Job* job : std::as_const(m_active)) jobs.insert(job);
    for (Job* job : std::as_const(m_queue)) jobs.insert(job);
    // Worker tasks own values only. Retire callbacks before aborting replies, which can
    // emit finished synchronously. Pending timers keep a lifetime fence, never a raw Job.
    for (Job* job : std::as_const(jobs)) {
        if (job->lifetime) job->lifetime->job = nullptr;
        removePendingImageRequests(job);
        for (QNetworkReply* reply : std::as_const(job->replies)) {
            if (!reply) continue;
            QObject::disconnect(reply, nullptr, this, nullptr);
            reply->abort();
        }
        delete job;
    }
}

void MangaDownloader::initializeLiveCache()
{
    const QString root = liveCacheDir();
    const auto mutex = m_liveCacheMutex;
    QtConcurrent::run([root, mutex] {
        QMutexLocker lock(mutex.get());
        return trimLiveCache(root);
    }).then(this, [this](bool cleaned) {
        if (!cleaned) qWarning("[live-reading] could not fully trim the temporary cache");
        m_liveCacheReady = true;
        // Cache readiness only unblocks a live open. An unsolicited general pump
        // would promote permanent jobs while their cancellation cleanup is pending.
        if (m_liveJob) schedulePumps();
    });
}

bool MangaDownloader::jobIsActive(const Job* job) const
{
    return job && (job->live
        ? m_liveJob == job || m_stoppingLiveJobs.contains(const_cast<Job*>(job))
        : m_active.value(job->chapterId, nullptr) == job);
}

bool MangaDownloader::liveMatches(const QString& chapterId, qulonglong token) const
{
    return m_liveJob && !m_liveJob->cancelled && token != 0
        && m_liveJob->liveToken == token && m_liveJob->chapterId == chapterId;
}

void MangaDownloader::schedulePumps()
{
    if (m_pumpScheduled) return;
    m_pumpScheduled = true;
    QTimer::singleShot(0, this, [this] {
        m_pumpScheduled = false;
        if (m_liveJob) { pumpLive(); return; }
        if (!m_stoppingLiveJobs.isEmpty()) return;
        pumpQueue();
        QList<std::shared_ptr<JobLifetime>> active;
        for (Job* job : std::as_const(m_active)) active.append(job->lifetime);
        for (const auto& lifetime : std::as_const(active))
            if (lifetime && lifetime->job && !lifetime->job->scanPending)
                pumpImages(lifetime->job);
        pumpThumbs();
    });
}

void MangaDownloader::pumpLive()
{
    Job* job = m_liveJob;
    if (!job || job->cancelled || job->failedFlag || !m_liveCacheReady
        || !m_stoppingLiveJobs.isEmpty()) return;
    // Drain existing download/thumbnail waves before opening the live reader. Their
    // dispatch pumps are paused, so the live chapter then owns the three slots alone.
    for (const Job* other : std::as_const(m_active))
        if (other->inFlight > 0 || other->scanPending) return;
    if (m_thumbActive > 0) return;
    if (!job->liveStarted) {
        job->liveStarted = true;
        beginJob(job);
        return;
    }
    if (!job->scraperPending && !job->scanPending && job->total > 0) pumpImages(job);
}

// ---------------------------------------------------------------------------
// disk paths
// ---------------------------------------------------------------------------
QString MangaDownloader::baseDir() const
{
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
                        + QStringLiteral("/manga");
    QDir().mkpath(dir);
    return dir;
}

QString MangaDownloader::thumbCacheDir() const
{
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::CacheLocation)
                        + QStringLiteral("/manga-thumbs");
    QDir().mkpath(dir);
    return dir;
}

QString MangaDownloader::liveCacheDir() const
{
    return QStandardPaths::writableLocation(QStandardPaths::CacheLocation)
        + QStringLiteral("/manga-live");
}

QString MangaDownloader::liveChapterDir(const QString& chapterId) const
{
    const QString hash = QString::fromLatin1(
        QCryptographicHash::hash(chapterId.toUtf8(), QCryptographicHash::Sha256).toHex().left(20));
    return liveCacheDir() + QLatin1Char('/') + safeSeg(chapterId).left(48)
        + QLatin1Char('-') + hash;
}

QString MangaDownloader::safeSeg(const QString& v)
{
    QString s;
    s.reserve(v.size());
    for (const QChar c : v) {
        if (c.isLetterOrNumber() || c == '.' || c == '_' || c == '-')
            s.append(c);
        else
            s.append('_');
    }
    while (s.startsWith('.')) s.remove(0, 1);
    if (s.isEmpty()) s = QStringLiteral("_");
    return s;
}

QString MangaDownloader::chapterDir(const QString& seriesId, const QString& chapterId) const
{
    // chapter segment = readable prefix + short stable hash, so two different
    // chapterIds that sanitise to the same prefix never collide on disk.
    const QString hash = QString::fromLatin1(
        QCryptographicHash::hash(chapterId.toUtf8(), QCryptographicHash::Sha1).toHex().left(10));
    const QString chapterSeg = safeSeg(chapterId).left(48) + QStringLiteral("-") + hash;
    return baseDir() + QStringLiteral("/") + safeSeg(seriesId) + QStringLiteral("/") + chapterSeg;
}

QString MangaDownloader::extForContentType(const QString& ct, const QString& fallbackUrl)
{
    const QString c = ct.toLower();
    if (c.contains(QLatin1String("jpeg")) || c.contains(QLatin1String("jpg"))) return QStringLiteral("jpg");
    if (c.contains(QLatin1String("png")))  return QStringLiteral("png");
    if (c.contains(QLatin1String("webp"))) return QStringLiteral("webp");
    if (c.contains(QLatin1String("avif"))) return QStringLiteral("avif");
    if (c.contains(QLatin1String("gif")))  return QStringLiteral("gif");
    // fall back to the URL's own suffix
    const QString suffix = QUrl(fallbackUrl).fileName().section('.', -1).toLower();
    if (suffix == QLatin1String("jpg") || suffix == QLatin1String("jpeg")) return QStringLiteral("jpg");
    if (suffix == QLatin1String("png") || suffix == QLatin1String("webp")
        || suffix == QLatin1String("avif") || suffix == QLatin1String("gif")) return suffix;
    return QStringLiteral("jpg");
}

// ---------------------------------------------------------------------------
// index persistence  (<appdata>/manga/index.json)
// ---------------------------------------------------------------------------
void MangaDownloader::loadIndex()
{
    QFile f(baseDir() + QStringLiteral("/index.json"));
    if (!f.open(QIODevice::ReadOnly)) return;
    const QJsonObject root = QJsonDocument::fromJson(f.readAll()).object();
    const QJsonObject entries = root.value(QStringLiteral("entries")).toObject();
    bool healed = false;   // any repair or prune this load -> persist the healed index
    for (auto it = entries.constBegin(); it != entries.constEnd(); ++it) {
        const QJsonObject o = it.value().toObject();
        Entry e;
        e.seriesId     = o.value(QStringLiteral("seriesId")).toString();
        e.seriesTitle  = o.value(QStringLiteral("seriesTitle")).toString();
        e.coverUrl = o.value(QStringLiteral("coverUrl")).toString();
        e.chapterLabel = o.value(QStringLiteral("chapterLabel")).toString();
        e.dir          = DownloadMediaPaths::resolved(o.value(QStringLiteral("dir")).toString());
        e.archive      = DownloadMediaPaths::resolved(o.value(QStringLiteral("archive")).toString());
        e.bytes        = qint64(o.value(QStringLiteral("bytes")).toDouble());
        e.addedAt      = qint64(o.value(QStringLiteral("addedAt")).toDouble());
        const QJsonArray files = o.value(QStringLiteral("files")).toArray();
        for (const QJsonValue v : files)
            e.files.append(v.toString());
        if (!e.archive.isEmpty()) {
            if (!e.files.isEmpty())
                m_index.insert(it.key(), e);
            continue;
        }
        // self-heal, REPAIR-then-prune (2026-07-12): a dir that no longer exists is
        // first assumed MOVED, not gone — the org-rename relocated the whole manga
        // tree while the ledger kept old absolute paths (prune-only destroyed live
        // Bleach / One Piece entries; caught pre-commit). Re-root the path tail
        // (everything after the last "/manga/") onto the current base; only an entry
        // whose files are missing THERE TOO is a true ghost, and only then dropped.
        if (!e.dir.isEmpty() && !QDir(e.dir).exists() && !DownloadMediaPaths::waitingForDrive(e.dir)) {
            const QString marker = QStringLiteral("/manga/");
            const int at = e.dir.lastIndexOf(marker);
            QString repairedDir;
            if (at >= 0) {
                const QString tail = e.dir.mid(at + marker.size());
                const QString candidate = baseDir() + QStringLiteral("/") + tail;
                if (!tail.isEmpty() && QDir(candidate).exists())
                    repairedDir = candidate;
            }
            if (!repairedDir.isEmpty()) {
                qInfo("[downloads] repaired ledger path '%s' (%s -> %s)",
                      qUtf8Printable(it.key()), qUtf8Printable(e.dir),
                      qUtf8Printable(repairedDir));
                e.dir = repairedDir;
                healed = true;
            } else {
                qInfo("[downloads] pruning ghost entry '%s' (dir missing)",
                      qUtf8Printable(it.key()));
                healed = true;
                continue;
            }
        }
        if (!e.files.isEmpty())
            m_index.insert(it.key(), e);
    }
    qInfo("[downloads] loaded index: %d chapters", int(m_index.size()));
    if (healed) saveIndex();   // durable heal: repaired paths stick, ghosts stay gone
}

void MangaDownloader::saveIndex()
{
    QJsonObject entries;
    for (auto it = m_index.constBegin(); it != m_index.constEnd(); ++it) {
        const Entry& e = it.value();
        QJsonArray files;
        for (const QString& f : e.files) files.append(f);
        entries.insert(it.key(), QJsonObject{
            {QStringLiteral("seriesId"),     e.seriesId},
            {QStringLiteral("seriesTitle"),  e.seriesTitle},
            {QStringLiteral("coverUrl"), e.coverUrl},
            {QStringLiteral("chapterLabel"), e.chapterLabel},
            {QStringLiteral("dir"),          e.dir},
            {QStringLiteral("archive"),      e.archive},
            {QStringLiteral("bytes"),        double(e.bytes)},
            {QStringLiteral("addedAt"),      double(e.addedAt)},
            {QStringLiteral("files"),        files},
        });
    }
    const QJsonObject root{{QStringLiteral("schemaVersion"), 1},
                           {QStringLiteral("entries"), entries}};
    // Build the complete value on the owner thread, then publish it through a
    // single serialized worker. The worker never reaches into m_index or a Job.
    m_pendingIndexSnapshot = QJsonDocument(root).toJson(QJsonDocument::Indented);
    if (!m_indexWriteInFlight)
        startIndexWrite();
}

void MangaDownloader::startIndexWrite()
{
    if (m_pendingIndexSnapshot.isNull()) return;

    const QByteArray payload = std::exchange(m_pendingIndexSnapshot, QByteArray());
    const auto archiveCommits = std::exchange(m_pendingArchiveCommits, {});
    const QString outputPath = baseDir() + QStringLiteral("/index.json");
    m_indexWriteInFlight = true;

    auto* watcher = new QFutureWatcher<IndexWriteResult>(this);
    connect(watcher, &QFutureWatcher<IndexWriteResult>::finished, this,
            [this, watcher, archiveCommits]() {
        const IndexWriteResult result = watcher->result();
        watcher->deleteLater();
        if (!result.committed)
            qWarning("[downloads] index snapshot commit failed");
        for (const auto& lifetime : archiveCommits) {
            if (Job* job = lifetime->job)
                finishArchiveCommit(job, result.committed);
        }
        // Rollback must also remove failed archive rows from any newer snapshot.
        if (!result.committed && !archiveCommits.isEmpty() && !m_pendingIndexSnapshot.isNull())
            saveIndex();
        m_indexWriteInFlight = false;
        // A completion/delete may have superseded this payload while it was
        // writing. Start that newest snapshot only after this QSaveFile has
        // finished, preventing stale snapshots from winning on disk.
        if (!m_pendingIndexSnapshot.isNull())
            startIndexWrite();
    });
    watcher->setFuture(QtConcurrent::run([outputPath, payload]() {
        IndexWriteResult result;
        // Atomic replacement is deliberately retained on the worker: a failed
        // open/write/commit leaves the previous index intact.
        QSaveFile file(outputPath);
        if (file.open(QIODevice::WriteOnly)
            && file.write(payload) == payload.size()
            && file.commit()) {
            result.committed = true;
        }
        return result;
    }));
}

void MangaDownloader::runWhenIndexIdle(std::function<void()> continuation)
{
    if (!m_indexWriteInFlight && m_pendingIndexSnapshot.isNull()) {
        continuation();
        return;
    }
    QTimer::singleShot(10, this,
                       [this, continuation = std::move(continuation)]() mutable {
        runWhenIndexIdle(std::move(continuation));
    });
}

void MangaDownloader::writeEntry(Job* job, qint64 archiveBytes)
{
    Entry e;
    e.seriesId     = job->seriesId;
    e.seriesTitle  = job->seriesTitle;
    e.coverUrl = job->coverUrl;
    e.chapterLabel = job->chapterLabel;
    e.archive      = job->archive;
    e.files        = job->files;
    e.bytes        = archiveBytes;
    e.addedAt      = QDateTime::currentMSecsSinceEpoch();
    const auto previous = m_index.constFind(job->chapterId);
    if (previous != m_index.constEnd())
        job->replacedEntry = std::make_unique<Entry>(previous.value());
    m_index.insert(job->chapterId, e);
    m_pendingArchiveCommits.append(job->lifetime);
    saveIndex();
}

// ---------------------------------------------------------------------------
// QML entry points
// ---------------------------------------------------------------------------
qulonglong MangaDownloader::startComicIssue(const QVariantMap& issue, bool live)
{
    const auto id = issue.value("id").toString();
    const auto series = issue.value("seriesId").toString();
    if (!m_comicResolver || !m_nam || id.isEmpty() || !series.startsWith("gc:")
        || issue.value("title").toString().trimmed().isEmpty()) return 0;
    if (live) {
        if (m_liveJob && m_liveJob->chapterId == id)
            stopLive(id, m_liveJob->liveToken);
        const auto token = startLive(id, series);
        if (token) m_liveJob->comicIssue = issue;
        return token;
    }
    if (DownloadMediaPaths::moving() || !DownloadMediaPaths::ready() || m_active.contains(id)) return 0;
    for (auto *queued : m_queue) if (queued->chapterId == id) return 0;
    auto dir = std::make_shared<QTemporaryDir>(QDir::tempPath() + "/tc-XXXXXX");
    if (!dir->isValid()) return 0;
    auto *job = new Job;
    job->lifetime = std::make_shared<JobLifetime>();
    job->lifetime->job = job;
    job->comicIssue = issue;
    job->comicStaging = dir;
    job->dir = dir->path();
    job->chapterId = id;
    job->seriesId = series;
    job->seriesTitle = issue.value("title").toString();
    job->chapterLabel = issue.value("label").toString();
    m_queue.enqueue(job);
    emit progress(id, 0, 0);
    pumpQueue();
    return 1;
}

qulonglong MangaDownloader::startLive(QString chapterId, QString seriesId)
{
    if (chapterId.isEmpty() || !m_nam) return 0;
    if (m_liveJob && !m_liveJob->cancelled && m_liveJob->chapterId == chapterId)
        return m_liveJob->liveToken;
    if (m_liveJob) stopLive(m_liveJob->chapterId, m_liveJob->liveToken);
    auto* job = new Job;
    job->lifetime = std::make_shared<JobLifetime>();
    job->lifetime->job = job;
    job->live = true;
    job->liveToken = ++m_nextLiveToken;
    job->chapterId = chapterId;
    job->seriesId = seriesId;
    job->dir = liveChapterDir(chapterId);
    m_liveJob = job;
    // Always deferred: QML must receive/store the token before any ready/failure callback.
    schedulePumps();
    return job->liveToken;
}

void MangaDownloader::setLiveFocus(QString chapterId, int page, qulonglong token)
{
    if (!liveMatches(chapterId, token) || page < 0) return;
    Job* job = m_liveJob;
    job->liveFocus = job->total > 0 ? qMin(page, job->total - 1) : page;
    schedulePumps();
}

void MangaDownloader::stopLive(QString chapterId, qulonglong token)
{
    if (!liveMatches(chapterId, token)) return;
    Job* job = m_liveJob;
    const auto lifetime = job->lifetime;
    m_liveJob = nullptr;
    m_stoppingLiveJobs.insert(job);
    job->cancelled = true;
    job->scraperPending = false;
    if (job->scraper) QObject::disconnect(job->scraper, nullptr, this, nullptr);
    if (job->pageResolverScope) {
        delete job->pageResolverScope;
        job->pageResolverScope = nullptr;
    }
    removePendingImageRequests(job);
    job->inFlight -= job->retryWaiting.size();
    job->retryWaiting.clear();
    const auto replies = job->replies;
    for (QNetworkReply* reply : replies) {
        if (!lifetime->job) break;
        if (reply) reply->abort();
    }
    if (lifetime->job && job->inFlight == 0) finalizeCancel(job);
    schedulePumps();
}

void MangaDownloader::retryLivePage(QString chapterId, int page, qulonglong token)
{
    if (!liveMatches(chapterId, token)) return;
    Job* job = m_liveJob;
    if (job->scanPending || job->scraperPending || job->liveInFlight.contains(page)) return;
    if (job->total == 0 || job->liveFailedPages.contains(-1)) {
        if (job->inFlight > 0) return;
        job->total = 0;
        job->liveFailedPages.clear();
        job->failedFlag = false;
        job->liveError.clear();
        job->liveStarted = false;
        schedulePumps();
        return;
    }
    if (page < 0 || page >= job->total) return;
    if (!job->files.at(page).isEmpty()) return;
    job->liveFailedPages.remove(page);
    job->failedFlag = false;
    job->liveError.clear();
    job->liveFocus = page;
    // Retry a DNS miss rather than permanently remembering its empty result.
    const auto tried = m_pinTried;
    for (const QString& host : tried)
        if (!m_pins.contains(host)) m_pinTried.remove(host);
    schedulePumps();
}

QVariantList MangaDownloader::livePages(QString chapterId) const
{
    QVariantList out;
    const Job* job = m_liveJob;
    if (!job || job->cancelled || job->scanPending || job->chapterId != chapterId) return out;
    for (int i = 0; i < job->total; ++i) {
        const bool pending = job->files.at(i).isEmpty();
        const QString name = pending
            ? QStringLiteral("page_%1.%2").arg(i, 3, 10, QChar('0'))
                .arg(extForContentType({}, job->pages.at(i).imageUrl))
            : job->files.at(i);
        QVariantMap page{{QStringLiteral("index"), i},
            {QStringLiteral("group"), -1},
            {QStringLiteral("url"), QUrl::fromLocalFile(job->dir + QLatin1Char('/') + name).toString()},
            {QStringLiteral("pending"), pending}};
        if (job->liveFailedPages.contains(i))
            page.insert(QStringLiteral("error"), QStringLiteral("download_failed"));
        out.append(page);
    }
    return out;
}

QVariantMap MangaDownloader::liveStatus(QString chapterId) const
{
    const Job* job = m_liveJob;
    if (!job || job->cancelled || job->chapterId != chapterId)
        return {{QStringLiteral("state"), QStringLiteral("none")}};
    return {{QStringLiteral("state"), job->failedFlag ? QStringLiteral("paused")
                : job->total == 0 || job->scanPending ? QStringLiteral("resolving")
                : QStringLiteral("reading")},
            {QStringLiteral("token"), QVariant::fromValue(job->liveToken)},
            {QStringLiteral("total"), job->total}, {QStringLiteral("done"), job->done},
            {QStringLiteral("focus"), job->liveFocus}, {QStringLiteral("error"), job->liveError}};
}

void MangaDownloader::downloadChapter(const QString& chapterId, const QString& seriesId,
                                      const QString& seriesTitle, const QString& chapterLabel)
{
    if (chapterId.isEmpty()) return;
    if (isDownloaded(chapterId)) { emit finished(chapterId); return; }
    if (m_active.contains(chapterId)) return;
    for (const Job* q : m_queue) if (q->chapterId == chapterId) return;   // already queued
    if (DownloadMediaPaths::moving()) {
        emit failed(chapterId, tr("Downloads are moving. Try again when the move finishes."));
        return;
    }
    if (hasIndexedChapter(chapterId) && !DownloadMediaPaths::ready()) {
        emit failed(chapterId, tr("The download drive is unavailable. Reconnect it and try again."));
        return;
    }

    Job* job = new Job;
    job->lifetime = std::make_shared<JobLifetime>();
    job->lifetime->job = job;
    job->chapterId    = chapterId;
    job->seriesId     = seriesId;
    job->seriesTitle  = seriesTitle;
    if (m_seriesCoverLookup) job->coverUrl = m_seriesCoverLookup(seriesId);
    job->chapterLabel = chapterLabel;
    if (!DownloadMediaPaths::enabled()) {
        job->dir = chapterDir(seriesId, chapterId);
        const auto previous = m_index.constFind(chapterId);
        if (previous != m_index.constEnd() && previous->archive.isEmpty() && previous->dir == job->dir)
            job->dir += QStringLiteral("-repair");
    }
    TransferJournal::instance().remember("chapter:" + chapterId,
        {{"series", seriesId}, {"title", seriesTitle}, {"label", chapterLabel}});
    m_queue.enqueue(job);
    emit progress(chapterId, 0, 0);    // surfaces "queued" immediately
    pumpQueue();
}

MangaDownloader::Readiness MangaDownloader::readiness(const Entry& entry)
{
    const QString& payload = entry.archive.isEmpty() ? entry.dir : entry.archive;
    if (DownloadMediaPaths::waitingForDrive(payload)) {
        entry.checkedArchive.clear();
        return Readiness::Offline;
    }
    if (payload.isEmpty())
        return Readiness::Missing;
    if (entry.files.isEmpty())
        return Readiness::Partial;

    if (entry.archive.isEmpty()) {
        const QDir dir(payload);
        if (!dir.exists())
            return Readiness::Missing;
        for (const QString& file : entry.files) {
            const QFileInfo page(dir.filePath(file));
            if (file.isEmpty() || !page.isFile() || page.size() <= 0)
                return Readiness::Partial;
        }
        return Readiness::Ready;
    }

    const QFileInfo archive(payload);
    if (!archive.isFile()) {
        entry.checkedArchive.clear();
        return Readiness::Missing;
    }
    const qint64 size = archive.size();
    const qint64 modified = archive.lastModified().toMSecsSinceEpoch();
    if (entry.checkedArchive != payload || entry.checkedSize != size || entry.checkedModified != modified) {
        entry.checkedArchive = payload;
        entry.checkedSize = size;
        entry.checkedModified = modified;
        const auto probe = MangaTankoban::CbzArchive::probe(payload);
        if (!probe.nativelyReadable) {
            entry.checkedComplete = false;
            return Readiness::Partial;
        }
        QSet<QString> names;
        for (const auto& member : probe.entries) {
            if (member.uncompressedBytes > 0)
                names.insert(member.name);
        }
        entry.checkedComplete = probe.entries.size() == entry.files.size() && names.size() == entry.files.size();
        for (const QString& file : entry.files)
            entry.checkedComplete = entry.checkedComplete && names.remove(file);
    }
    return entry.checkedComplete ? Readiness::Ready : Readiness::Partial;
}

QString MangaDownloader::readinessState(Readiness value)
{
    switch (value) {
    case Readiness::Ready: return QStringLiteral("done");
    case Readiness::Missing: return QStringLiteral("missing");
    case Readiness::Offline: return QStringLiteral("offline");
    case Readiness::Partial: return QStringLiteral("partial");
    }
    return QStringLiteral("none");
}

QString MangaDownloader::pageUrl(const Entry& entry, const QString& file)
{
    if (entry.archive.isEmpty())
        return QUrl::fromLocalFile(QDir(entry.dir).filePath(file)).toString();
    return QStringLiteral("image://comiccover/") + Colosseum::buildComicCoverId(entry.archive, file);
}

QVariantList MangaDownloader::localPages(const QString& chapterId) const
{
    QVariantList out;
    const auto it = m_index.constFind(chapterId);
    if (it == m_index.constEnd() || m_active.contains(chapterId)) return out;
    const Entry& e = it.value();
    if (readiness(e) != Readiness::Ready)
        return out;
    for (int i = 0; i < e.files.size(); ++i) {
        if (e.files[i].isEmpty()) continue;
        QVariantMap page{
            {QStringLiteral("index"), i},
            {QStringLiteral("url"), pageUrl(e, e.files.at(i))},
            {QStringLiteral("group"), -1}};
        if (!e.archive.isEmpty()) {
            page.insert(QStringLiteral("archive"), e.archive);
            page.insert(QStringLiteral("entry"), e.files.at(i));
        }
        out.append(page);
    }
    return out;
}

bool MangaDownloader::isDownloaded(const QString& chapterId) const
{
    const auto it = m_index.constFind(chapterId);
    return it != m_index.constEnd() && !m_active.contains(chapterId) && readiness(it.value()) == Readiness::Ready;
}

QVariantMap MangaDownloader::statusOf(const QString& chapterId) const
{
    if (const Job* job = m_active.value(chapterId, nullptr)) {
        const bool started = job->total > 0;
        return {{QStringLiteral("state"),
                 started ? QStringLiteral("downloading") : QStringLiteral("queued")},
                {QStringLiteral("done"), job->done}, {QStringLiteral("total"), job->total}};
    }
    for (const Job* q : m_queue)
        if (q->chapterId == chapterId)
            return {{QStringLiteral("state"), QStringLiteral("queued")},
                    {QStringLiteral("done"), 0}, {QStringLiteral("total"), 0}};
    const auto it = m_index.constFind(chapterId);
    if (it != m_index.constEnd()) {
        const auto state = readiness(it.value());
        const int total = it->files.size();
        return {{QStringLiteral("state"), readinessState(state)},
                {QStringLiteral("done"), state == Readiness::Ready ? total : 0},
                {QStringLiteral("total"), total}};
    }
    return {{QStringLiteral("state"), QStringLiteral("none")},
            {QStringLiteral("done"), 0}, {QStringLiteral("total"), 0}};
}


QVariantList MangaDownloader::downloadedChapters() const
{
    QVariantList out;
    for (auto it = m_index.constBegin(); it != m_index.constEnd(); ++it) {
        if (m_active.contains(it.key()))
            continue;
        const Entry& e = it.value();
        const auto state = readiness(e);
        const bool missing = state != Readiness::Ready;
        out.append(QVariantMap{
            {QStringLiteral("id"), it.key()},
            {QStringLiteral("seriesId"), e.seriesId},
            {QStringLiteral("seriesTitle"), e.seriesTitle},
            {QStringLiteral("label"), e.chapterLabel},
            {QStringLiteral("pages"), e.files.size()},
            {QStringLiteral("bytes"), e.bytes},
            {QStringLiteral("addedAt"), e.addedAt},
            {QStringLiteral("missing"), missing},
            {QStringLiteral("localState"), readinessState(state)},
            {QStringLiteral("dismissPath"), e.archive.isEmpty() ? e.dir : e.archive},
            {QStringLiteral("localArt"), missing || e.files.isEmpty() ? QString() : pageUrl(e, e.files.first())},
            {QStringLiteral("art"), !e.coverUrl.isEmpty() ? e.coverUrl : missing
                ? QString() : pageUrl(e, e.files.first())}
        });
    }
    return out;
}

QList<DownloadLocation::Item> MangaDownloader::managedDownloadItems() const
{
    QList<DownloadLocation::Item> result;
    for (const Entry &entry : m_index) {
        if (!entry.archive.isEmpty()) {
            result.append({entry.archive, DownloadMediaPaths::mangaTitlePath(
                entry.seriesTitle, QStringLiteral("Chapter"), entry.chapterLabel, QStringLiteral("cbz")), {}});
            continue;
        }
        QStringList members = entry.files;
        members.removeAll(QString());
        if (!members.isEmpty()) {
            result.append({entry.dir, DownloadMediaPaths::mangaTitlePath(
                entry.seriesTitle, QStringLiteral("Chapter"), entry.chapterLabel), members});
        }
    }
    return result;
}

void MangaDownloader::refreshDownloadPaths()
{
    for (Entry &entry : m_index) {
        entry.dir = DownloadMediaPaths::resolved(entry.dir);
        entry.archive = DownloadMediaPaths::resolved(entry.archive);
    }
    m_thumbCache.clear();
    saveIndex();
    emit downloadPathsChanged();
}

QVariantList MangaDownloader::activeChapterJobs() const
{
    QVariantList out;
    auto jobRow = [](const Job* j, const QString& state) {
        return QVariantMap{
            {QStringLiteral("id"), j->chapterId},
            {QStringLiteral("seriesId"), j->seriesId},
            {QStringLiteral("seriesTitle"), j->seriesTitle},
            {QStringLiteral("label"), j->chapterLabel},
            {QStringLiteral("state"), state},
            {QStringLiteral("done"), j->done},
            {QStringLiteral("total"), j->total}
        };
    };
    for (auto it = m_active.constBegin(); it != m_active.constEnd(); ++it)
        out.append(jobRow(it.value(), it.value()->total > 0
                          ? QStringLiteral("downloading") : QStringLiteral("queued")));
    for (const Job* q : m_queue)
        out.append(jobRow(q, QStringLiteral("queued")));
    return out;
}

// ---------------------------------------------------------------------------
// delete / cancel
// ---------------------------------------------------------------------------
QVariantMap MangaDownloader::dismissMissingChapter(const QString &chapterId, const QString &expectedPath, qint64 expectedAddedAt)
{
    auto it = m_index.find(chapterId);
    if (it == m_index.end())
        return DownloadFileOps::toMap({true, {}});
    if (m_active.contains(chapterId))
        return DownloadFileOps::toMap({false, tr("The chapter download is still finishing.")});
    const QString &path = it->archive.isEmpty() ? it->dir : it->archive;
    const QString firstPage = it->archive.isEmpty() && !it->files.value(0).isEmpty()
        ? QDir(it->dir).filePath(it->files.first()) : QString();
    const auto result = DownloadFileOps::checkMissingDismissal(path, expectedPath,
        it->addedAt, expectedAddedAt, firstPage);
    if (!result.success)
        return DownloadFileOps::toMap(result);
    m_index.erase(it);
    m_thumbCache.remove(chapterId);
    saveIndex();
    emit removed(chapterId);
    return DownloadFileOps::toMap(result);
}

QVariantMap MangaDownloader::deleteChapter(const QString& chapterId)
{
    const auto it = m_index.constFind(chapterId);
    if (it == m_index.constEnd())
        return DownloadFileOps::toMap({true, QString()});
    if (m_active.contains(chapterId))
        return DownloadFileOps::toMap({false, tr("The chapter download is still finishing.")});
    const Entry& entry = it.value();
    const QString& dir = entry.dir;
    const QString& payload = entry.archive.isEmpty() ? dir : entry.archive;
    if (DownloadMediaPaths::moving() || DownloadMediaPaths::waitingForDrive(payload))
        return DownloadFileOps::toMap({false, tr("The download location is unavailable.")});
    auto result = DownloadFileOps::Result{true, QString()};
    if (!entry.archive.isEmpty()) {
        const QString root = DownloadMediaPaths::root();
        if (DownloadMediaPaths::isWithin(root, payload)
            && !DownloadMediaPaths::destinationParentsSafe(root, payload))
            return DownloadFileOps::toMap({false, tr("A download path is no longer safe to remove.")});
        result = DownloadFileOps::removeFile(payload);
    } else if (DownloadMediaPaths::enabled() && DownloadMediaPaths::isWithin(DownloadMediaPaths::root(), dir)) {
        for (const QString &page : entry.files) {
            if (page.isEmpty())
                continue;
            const QString path = QDir(dir).filePath(page);
            if (!DownloadMediaPaths::destinationParentsSafe(dir, path))
                return DownloadFileOps::toMap({false, tr("A download path is no longer safe to remove.")});
            result = DownloadFileOps::removeFile(path);
            if (!result.success)
                break;
        }
        if (result.success)
            QDir().rmdir(dir);
    } else {
        result = DownloadFileOps::removeTree(dir);
    }
    if (!result.success) {
        qWarning() << "[downloads] delete failed" << chapterId << result.message;
        return DownloadFileOps::toMap(result);
    }
    m_index.remove(chapterId);
    m_thumbCache.remove(chapterId);
    saveIndex();
    qInfo("[downloads] deleted '%s'", qUtf8Printable(chapterId));
    emit removed(chapterId);
    return DownloadFileOps::toMap(result);
}

QVariantMap MangaDownloader::removeIncompleteDownloads()
{
    if (!m_active.isEmpty() || !m_queue.isEmpty())
        return DownloadFileOps::toMap({false, QStringLiteral("Manga downloads are still stopping.")});
    // A failed deletion must retain its indexed payload. Only purge the owned
    // storage after every completed chapter has been successfully removed.
    if (!m_index.isEmpty())
        return DownloadFileOps::toMap({false, QStringLiteral("Some downloaded manga could not be deleted.")});
    const auto result = DownloadFileOps::removeTree(baseDir());
    if (result.success)
        m_thumbCache.clear();
    return DownloadFileOps::toMap(result);
}

void MangaDownloader::cancelDownload(const QString& chapterId)
{
    // queued (not yet started) -> drop it from the queue
    for (int i = 0; i < m_queue.size(); ++i) {
        if (m_queue.at(i)->chapterId == chapterId) {
            Job* j = m_queue.at(i);
            m_queue.removeAt(i);
            delete j;
            QTimer::singleShot(0, this, [this] { pumpQueue(); });
            emit removed(chapterId);
            return;
        }
    }
    // in-flight -> flag + abort replies; finalize once all slots have drained
    Job* job = m_active.value(chapterId, nullptr);
    if (!job || !job->archive.isEmpty()) return;
    job->cancelled = true;
    if (job->scraperPending) {
        // Stop future scraper signals before the Job can be reclaimed. Any
        // already-queued lambda still carries the shared lifetime fence.
        job->scraperPending = false;
        if (job->scraper) QObject::disconnect(job->scraper, nullptr, this, nullptr);
        if (job->pageResolverScope) {
            job->pageResolverScope->deleteLater();
            job->pageResolverScope = nullptr;
        }
    }
    removePendingImageRequests(job);
    job->inFlight -= job->retryWaiting.size();
    job->retryWaiting.clear();
    const QList<QNetworkReply*> replies = job->replies;
    for (QNetworkReply* r : replies) if (r) r->abort();   // abort -> finished -> cancelled branch
    if (m_active.value(chapterId, nullptr) == job && job->inFlight == 0) finalizeCancel(job);
}

void MangaDownloader::finalizeCancel(Job* job)
{
    if (job->cleanupPending || job->scanPending || job->packing) return;
    if (job->live) { cleanupJob(job); return; }
    job->cleanupPending = true;
    const QString id = job->chapterId;
    const QString dir = job->dir;
    const QStringList pages = job->files;
    const std::shared_ptr<JobLifetime> lifetime = job->lifetime;
    const auto remover = [pages, legacyRemover = m_cleanupRemover](const QString &dir) {
        if (DownloadMediaPaths::enabled() && DownloadMediaPaths::isWithin(DownloadMediaPaths::root(), dir)) {
            for (const QString &page : pages) {
                if (page.isEmpty())
                    continue;
                const QString path = QDir(dir).filePath(page);
                if (!DownloadMediaPaths::destinationParentsSafe(dir, path))
                    return DownloadFileOps::Result{false, QStringLiteral("A partial download path is no longer safe.")};
                const auto result = DownloadFileOps::removeFile(path);
                if (!result.success)
                    return result;
            }
            QDir().rmdir(dir);
            return DownloadFileOps::Result{true, QString()};
        }
        return legacyRemover ? DownloadFileOps::removeTree(dir, legacyRemover)
                             : DownloadFileOps::removeTree(dir);
    };
    QtConcurrent::run([dir, remover]() {
        return remover(dir);
    }).then(this, [this, lifetime, id](DownloadFileOps::Result result) {
        Job* job = lifetime ? lifetime->job : nullptr;
        if (!job) return;
        if (!result.success)
            qWarning() << "[downloads] cancel cleanup failed" << id << result.message;
        qInfo("[downloads] cancelled '%s'", qUtf8Printable(id));
        cleanupJob(job);
        emit removed(id);
    });
}

// ---------------------------------------------------------------------------
// chapter thumbnails — first page; downloaded -> local, else scrape once
// (capped concurrency, session cache). Always answers via thumbReady().
// ---------------------------------------------------------------------------
void MangaDownloader::fetchThumb(const QString& seriesId, const QString& chapterId)
{
    if (chapterId.isEmpty()) return;
    if (m_thumbCache.contains(chapterId)) { emit thumbReady(chapterId, m_thumbCache.value(chapterId)); return; }
    if (isDownloaded(chapterId)) {
        const QVariantList lp = localPages(chapterId);
        const QString url = lp.isEmpty() ? QString()
                          : lp.first().toMap().value(QStringLiteral("url")).toString();
        m_thumbCache.insert(chapterId, url);
        emit thumbReady(chapterId, url);
        return;
    }
    if (m_thumbInflight.contains(chapterId)) return;
    for (const ThumbReq& q : m_thumbQueue) if (q.chapterId == chapterId) return;
    m_thumbQueue.enqueue(ThumbReq{seriesId, chapterId});
    pumpThumbs();
}

void MangaDownloader::pumpThumbs()
{
    if (m_liveJob || !m_stoppingLiveJobs.isEmpty()) return;
    while (m_thumbActive < THUMB_CONCURRENCY && !m_thumbQueue.isEmpty()) {
        const ThumbReq req = m_thumbQueue.dequeue();
        const QString cid = req.chapterId;
        m_thumbActive++;
        m_thumbInflight.insert(cid);

        auto settle = [this, cid](const QString& url, bool cacheable) {
            if (!m_thumbInflight.contains(cid)) return;
            if (cacheable) m_thumbCache.insert(cid, url);
            emit thumbReady(cid, url);
            m_thumbInflight.remove(cid);
            m_thumbActive--;
            pumpThumbs();
            schedulePumps();
        };

        if (TankoyomiIdentity::isQualifiedChapter(cid)) {
            QObject* scope = new QObject(this);
            const QString requestId = QStringLiteral("thumb|") + cid;
            connect(m_tankoyomi, &TankoyomiChapterService::pagesReady, scope,
                    [this, scope, requestId, settle, cid](const QString& got,
                                                         const QVariantList& pages) {
                if (got != requestId) return;
                scope->deleteLater();
                const QList<PageInfo> parsed =
                    MangaPageTransport::normalizeTankoyomiPages(pages, cid);
                if (parsed.isEmpty()) {
                    settle(QString(), false);
                    return;
                }
                fetchThumbImage(cid, parsed.first(), settle);
            });
            connect(m_tankoyomi, &TankoyomiChapterService::pagesFailed, scope,
                    [scope, requestId, settle](const QString& got, const QString&) {
                if (got != requestId) return;
                scope->deleteLater();
                settle(QString(), false);
            });
            m_tankoyomi->fetchPages(requestId, cid);
            continue;
        }

        auto* sc = new WeebCentralScraper(m_nam, this);
        connect(sc, &MangaScraper::pagesReady, sc,
                [this, sc, settle, cid](const QList<PageInfo>& pages) {
            sc->deleteLater();
            if (pages.isEmpty()) {
                settle(QString(), false);
                return;
            }
            fetchThumbImage(cid, pages.first(), settle);
        });
        connect(sc, &MangaScraper::errorOccurred, sc,
                [sc, settle](const QString&) {
            sc->deleteLater();
            settle(QString(), false);
        });
        sc->fetchPages(cid);
    }
}

void MangaDownloader::fetchThumbImage(
    const QString& chapterId, const PageInfo& page,
    std::function<void(const QString&, bool)> settle, int attempt,
    QUrl requestUrl, int redirectDepth)
{
    if (!m_thumbInflight.contains(chapterId)) return;
    if (!m_nam) {
        settle(QString(), false);
        return;
    }
    const bool qualified = TankoyomiIdentity::isQualifiedChapter(chapterId);
    const QString policy = qualified && m_tankoyomi
        ? m_tankoyomi->pageAccessPolicyForChapter(chapterId) : QString();
    if (requestUrl.isEmpty()) requestUrl = QUrl(page.imageUrl);
    if (qualified && !TankoyomiNetworkPolicy::pageUrlAllowedBeforeDns(requestUrl, policy)) {
        settle(QString(), false);
        return;
    }
    if (!requestUrl.isValid()
        || (requestUrl.scheme() != QLatin1String("http")
            && requestUrl.scheme() != QLatin1String("https"))) {
        settle(QString(), false);
        return;
    }

    const QByteArray digest = QCryptographicHash::hash(
        chapterId.toUtf8() + '\n' + page.imageUrl.toUtf8(),
        QCryptographicHash::Sha256).toHex();
    QDir cacheDir(thumbCacheDir());
    const QString prefix = QString::fromLatin1(digest);
    const QStringList cached = cacheDir.entryList(
        {prefix + QStringLiteral(".*")}, QDir::Files, QDir::Name);
    for (const QString& name : cached) {
        const QString path = cacheDir.filePath(name);
        if (QFileInfo(path).size() > MIN_VALID_BYTES) {
            settle(QUrl::fromLocalFile(path).toString(), true);
            return;
        }
    }

    const QString host = requestUrl.host().toLower();
    if (!host.isEmpty() && !m_pins.contains(host)
        && (!m_pinTried.contains(host) || m_hostResolver.hasInFlight(host))) {
        m_pinTried.insert(host);
        m_hostResolver.resolve(
            host,
            [this, host, chapterId, page, settle = std::move(settle), attempt,
             requestUrl, redirectDepth](const QString& ipv4) mutable {
                if (!m_thumbInflight.contains(chapterId)) return;
                m_pinTried.insert(host);
                if (!ipv4.isEmpty()) m_pins.insert(host, ipv4);
                fetchThumbImage(chapterId, page, std::move(settle), attempt, requestUrl, redirectDepth);
            });
        return;
    }

    const QString ipv4 = m_pins.value(host);
    if (qualified && !TankoyomiNetworkPolicy::resolvedAddressAllowed(QHostAddress(ipv4), policy)) {
        settle(QString(), false);
        return;
    }
    QNetworkRequest request = MangaPageTransport::requestForPage(page, chapterId);
    QUrl wireUrl = requestUrl;
    if (!ipv4.isEmpty()) {
        request.setRawHeader("Host", host.toUtf8());
        request.setPeerVerifyName(host);
        request.setAttribute(QNetworkRequest::Http2AllowedAttribute, false);
        wireUrl.setHost(ipv4);
    }
    request.setUrl(wireUrl);

    QNetworkReply* reply = m_nam->get(request);
    connect(reply, &QNetworkReply::finished, this,
            [this, reply, chapterId, page, settle = std::move(settle),
             attempt, prefix, qualified, policy, requestUrl, redirectDepth]() mutable {
        reply->deleteLater();
        if (!m_thumbInflight.contains(chapterId)) return;
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        if (qualified && status >= 300 && status < 400) {
            const QUrl location = reply->attribute(QNetworkRequest::RedirectionTargetAttribute).toUrl();
            const QUrl next = requestUrl.resolved(location);
            if (redirectDepth >= 5 || location.isEmpty() || !location.isValid()
                || !TankoyomiNetworkPolicy::pageUrlAllowedBeforeDns(next, policy)) {
                settle(QString(), false);
                return;
            }
            // Keep the original PageInfo/cache identity. Every redirected host
            // re-enters the same URL and resolved-address gate before its GET.
            fetchThumbImage(chapterId, page, std::move(settle), attempt, next, redirectDepth + 1);
            return;
        }
        const QNetworkReply::NetworkError error = reply->error();
        const QByteArray data = reply->readAll();
        const QString contentType = reply->header(QNetworkRequest::ContentTypeHeader).toString();
        if (classifyPageReply(error, data, contentType) == PageVerdict::Accept) {
            const QString extension = extForContentType(contentType, page.imageUrl);
            const QString outputPath = thumbCacheDir() + QLatin1Char('/')
                + prefix + QLatin1Char('.') + extension;
            auto* watcher = new QFutureWatcher<bool>(this);
            connect(watcher, &QFutureWatcher<bool>::finished, this,
                    [this, watcher, chapterId, page, settle = std::move(settle),
                     attempt, outputPath]() mutable {
                const bool saved = watcher->result();
                watcher->deleteLater();
                if (saved) {
                    settle(QUrl::fromLocalFile(outputPath).toString(), true);
                    return;
                }
                if (attempt + 1 < MAX_IMAGE_RETRIES) {
                    QTimer::singleShot(2000 << attempt, this,
                        [this, chapterId, page, settle = std::move(settle), attempt]() mutable {
                            fetchThumbImage(chapterId, page, std::move(settle), attempt + 1);
                        });
                    return;
                }
                settle(QString(), false);
            });
            watcher->setFuture(QtConcurrent::run([outputPath, data]() {
                QSaveFile file(outputPath);
                return file.open(QIODevice::WriteOnly)
                    && file.write(data) == data.size()
                    && file.commit();
            }));
            return;
        }
        if (attempt + 1 < MAX_IMAGE_RETRIES) {
            QTimer::singleShot(2000 << attempt, this,
                [this, chapterId, page, settle = std::move(settle), attempt]() mutable {
                    fetchThumbImage(chapterId, page, std::move(settle), attempt + 1);
                });
            return;
        }
        settle(QString(), false);
    });
}

// ---------------------------------------------------------------------------
// dev smoke — headless end-to-end proof of the pipeline
// ---------------------------------------------------------------------------
void MangaDownloader::selfTest(const QString& seriesTitle)
{
    connect(this, &MangaDownloader::finished, this, [this](const QString& cid) {
        qInfo("[dl-selftest] FINISHED %s -> localPages=%d",
              qUtf8Printable(cid), int(localPages(cid).size()));
    });
    connect(this, &MangaDownloader::failed, this, [](const QString& cid, const QString& reason) {
        qWarning("[dl-selftest] FAILED %s: %s", qUtf8Printable(cid), qUtf8Printable(reason));
    });

    auto* probe = new WeebCentralScraper(m_nam, this);
    connect(probe, &MangaScraper::searchFinished, this,
            [this, probe, seriesTitle](const QList<MangaResult>& r) {
        if (r.isEmpty()) { qWarning("[dl-selftest] '%s': 0 results", qUtf8Printable(seriesTitle)); return; }
        const QString sid = r.first().id;
        connect(probe, &MangaScraper::chaptersReady, this,
                [this, seriesTitle, sid](const QList<ChapterInfo>& ch) {
            if (ch.isEmpty()) { qWarning("[dl-selftest] '%s': 0 chapters", qUtf8Printable(seriesTitle)); return; }
            ChapterInfo pick = ch.first();
            for (const ChapterInfo& c : ch)   // earliest numbered chapter = the smallest download
                if (c.chapterNumber > 0 && (pick.chapterNumber <= 0 || c.chapterNumber < pick.chapterNumber))
                    pick = c;
            const QString label = pick.name.isEmpty()
                ? QStringLiteral("Chapter %1").arg(pick.chapterNumber) : pick.name;
            qInfo("[dl-selftest] %d chapters; downloading '%s' / '%s' (id=%s)",
                  int(ch.size()), qUtf8Printable(seriesTitle), qUtf8Printable(label), qUtf8Printable(pick.id));
            downloadChapter(pick.id, sid, seriesTitle, label);
        });
        probe->fetchChapters(sid);
    });
    probe->search(seriesTitle);
}

// ---------------------------------------------------------------------------
// ledger self-heal proof (env COLOSSEUM_INDEX_SELFTEST=1)
// ---------------------------------------------------------------------------
void MangaDownloader::indexSelfTest()
{
    const QString base = baseDir();

    // lane (a): true ghost — dir missing under the current base, no repair possible.
    Entry ghost;
    ghost.seriesId = QStringLiteral("selfheal:ghost");
    ghost.seriesTitle = QStringLiteral("SelfHeal Ghost");
    ghost.dir = base + QStringLiteral("/__selfheal_ghost_missing__");
    ghost.files.append(QStringLiteral("page_000.jpg"));
    m_index.insert(QStringLiteral("selfheal:ghost/issue-1"), ghost);

    // lane (b): repairable — the files REALLY exist under the current base, but the
    // ledger's dir points at a fake old root (the org-rename shape that destroyed the
    // Bleach / One Piece entries, caught pre-commit 2026-07-12). Must SURVIVE the
    // reload with dir re-rooted onto the current base — never be pruned.
    const QString realDir = base + QStringLiteral("/__selfheal_repair_target__");
    QDir().mkpath(realDir);
    QFile pageMarker(realDir + QStringLiteral("/page_000.jpg"));
    if (pageMarker.open(QIODevice::WriteOnly)) { pageMarker.write("x"); pageMarker.close(); }
    Entry stale;
    stale.seriesId = QStringLiteral("selfheal:repair");
    stale.seriesTitle = QStringLiteral("SelfHeal Repair");
    stale.dir = QStringLiteral("C:/__selfheal_fake_old_root__/manga/__selfheal_repair_target__");
    stale.files.append(QStringLiteral("page_000.jpg"));
    m_index.insert(QStringLiteral("selfheal:repair/issue-1"), stale);

    saveIndex();
    runWhenIndexIdle([this, realDir]() {
        // The index write is now asynchronous; reload only after the snapshot
        // containing both fixtures has committed, without blocking the owner.
        m_index.clear();
        loadIndex();

        const bool ghostPruned = !m_index.contains(QStringLiteral("selfheal:ghost/issue-1"));
        const bool staleRepaired = m_index.contains(QStringLiteral("selfheal:repair/issue-1"))
            && m_index.value(QStringLiteral("selfheal:repair/issue-1")).dir == realDir;
        if (ghostPruned && staleRepaired)
            qInfo("INDEX-SELFTEST OK");
        else
            qInfo("INDEX-SELFTEST FAILED (ghost pruned=%d, stale repaired=%d)",
                  int(ghostPruned), int(staleRepaired));

        // clean up both fixtures (ledger + disk)
        m_index.remove(QStringLiteral("selfheal:ghost/issue-1"));
        m_index.remove(QStringLiteral("selfheal:repair/issue-1"));
        saveIndex();
        QDir(realDir).removeRecursively();
    });
}

// ---------------------------------------------------------------------------
// queue pump + per-job lifecycle
// ---------------------------------------------------------------------------
void MangaDownloader::pumpQueue()
{
    if (m_liveJob || !m_stoppingLiveJobs.isEmpty() || !DownloadMediaPaths::ready()) return;
    while (m_active.size() < MAX_CONCURRENT_CHAPTERS && !m_queue.isEmpty()) {
        selectDownloadHead(m_queue, [](auto &j) { return j; },
                           [](auto *j) { return "chapter:" + j->chapterId; });
        Job* job = m_queue.head();
        if (!DownloadQueue::instance().enter(job->admission, this,
                QStringLiteral("chapter:") + job->chapterId, [this] { pumpQueue(); })) return;
        m_queue.dequeue();
        if (job->dir.isEmpty()) {
            job->dir = DownloadMediaPaths::allocate(DownloadMediaPaths::mangaTitlePath(
                job->seriesTitle, QStringLiteral("Chapter"), job->chapterLabel), true, {},
                QStringLiteral("chapter:") + job->chapterId);
            if (job->dir.isEmpty()) {
                job->admission.reset();
                m_queue.prepend(job);
                return;
            }
        }
        m_active.insert(job->chapterId, job);
        beginJob(job);
    }
}

void MangaDownloader::beginJob(Job* job)
{
    if (!job->live) QDir().mkpath(job->dir);
    job->scraperPending = true;
    const std::shared_ptr<JobLifetime> lifetime = job->lifetime;
    if (!job->comicIssue.isEmpty()) {
        auto *scope = job->pageResolverScope = new QObject(this);
        m_comicResolver(scope, job->comicIssue, [this, scope, lifetime](const QVariantList& rows, const QString& error) {
            scope->deleteLater();
            auto *current = lifetime->job;
            if (!current || current->cancelled) return;
            current->scraperPending = false;
            current->pageResolverScope = nullptr;
            const auto pages = MangaPageTransport::normalizeTankoyomiPages(rows, QStringLiteral("tankoyomi:comic"));
            if (pages.isEmpty() || pages.size() != rows.size()) {
                failJob(current, error.isEmpty() ? tr("No complete issue was found.") : error);
                return;
            }
            onPagesReady(current, pages);
        });
        return;
    }

    if (TankoyomiIdentity::isQualifiedChapter(job->chapterId)) {
        job->pageResolverScope = new QObject(this);
        QObject* scope = job->pageResolverScope;
        const QString requestId = job->live
            ? QStringLiteral("live|%1|%2").arg(job->liveToken).arg(job->chapterId)
            : QStringLiteral("download|") + job->chapterId;
        connect(m_tankoyomi, &TankoyomiChapterService::pagesReady, scope,
                [this, lifetime, scope, requestId](const QString& got,
                                                   const QVariantList& rows) {
            if (got != requestId) return;
            Job* job = lifetime ? lifetime->job : nullptr;
            if (!job || job->cancelled) return;
            job->scraperPending = false;
            job->pageResolverScope = nullptr;
            scope->deleteLater();
            onPagesReady(job,
                         MangaPageTransport::normalizeTankoyomiPages(
                             rows, job->chapterId));
        });
        connect(m_tankoyomi, &TankoyomiChapterService::pagesFailed, scope,
                [this, lifetime, scope, requestId](const QString& got,
                                                   const QString& message) {
            if (got != requestId) return;
            Job* job = lifetime ? lifetime->job : nullptr;
            if (!job || job->cancelled) return;
            job->scraperPending = false;
            job->pageResolverScope = nullptr;
            scope->deleteLater();
            failJob(job, message);
        });
        m_tankoyomi->fetchPages(requestId, job->chapterId);
        return;
    }

    job->scraper = new WeebCentralScraper(m_nam, this);
    connect(job->scraper, &MangaScraper::pagesReady, this,
            [this, lifetime](const QList<PageInfo>& pages) {
        Job* job = lifetime ? lifetime->job : nullptr;
        if (!job || job->cancelled) return;
        job->scraperPending = false;
        onPagesReady(job, pages);
    });
    connect(job->scraper, &MangaScraper::errorOccurred, this,
            [this, lifetime](const QString& e) {
        Job* job = lifetime ? lifetime->job : nullptr;
        if (!job || job->cancelled) return;
        job->scraperPending = false;
        failJob(job, e);
    });
    job->scraper->fetchPages(job->chapterId);
}

void MangaDownloader::onPagesReady(Job* job, const QList<PageInfo>& pages)
{
    if (pages.isEmpty()) { failJob(job, QStringLiteral("no pages found")); return; }

    job->pages = pages;
    job->total = pages.size();
    job->files = QStringList(job->total, QString());

    startResumeScan(job);
}

void MangaDownloader::startResumeScan(Job* job)
{
    const QString dirPath = job->dir;
    const QString cacheRoot = liveCacheDir();
    const QString reuseDir = liveChapterDir(job->chapterId);
    const QString chapterId = job->chapterId;
    const bool live = job->live;
    const int total = job->total;
    QStringList sources;
    for (const auto& page : std::as_const(job->pages)) sources.append(liveSourceHash(page.imageUrl));
    const auto mutex = m_liveCacheMutex;
    const auto lifetime = job->lifetime;
    job->scanPending = true;
    auto* watcher = new QFutureWatcher<ResumeScan>(this);
    connect(watcher, &QFutureWatcher<ResumeScan>::finished, this,
            [this, watcher, lifetime]() {
        const ResumeScan scan = watcher->result();
        watcher->deleteLater();
        Job* job = lifetime ? lifetime->job : nullptr;
        if (!job) return;
        job->scanPending = false;
        if (job->cancelled) {
            if (job->inFlight == 0) finalizeCancel(job);
            return;
        }
        if (!scan.error.isEmpty()) { failJob(job, scan.error); return; }
        job->files = scan.files;
        job->done = scan.done;
        job->bytes = scan.bytes;
        if (job->live) {
            job->liveFocus = qBound(0, job->liveFocus, job->total - 1);
            emit liveManifestReady(job->chapterId, job->total, job->liveToken);
            if (!lifetime->job || job->cancelled) return;
            for (int i = 0; i < job->total; ++i) {
                if (job->files.at(i).isEmpty()) continue;
                emit livePageReady(job->chapterId, i,
                    QUrl::fromLocalFile(job->dir + QLatin1Char('/') + job->files.at(i)).toString(),
                    job->liveToken);
                if (!lifetime->job || job->cancelled) return;
            }
        } else {
            emit progress(job->chapterId, job->done, job->total);
            if (!lifetime->job || job->cancelled) return;
            if (job->done == job->total) { finishJob(job); return; }
        }
        pumpImages(job);
        schedulePumps();
    });
    watcher->setFuture(QtConcurrent::run([dirPath, cacheRoot, reuseDir, chapterId,
                                         live, total, sources, mutex]() {
        QMutexLocker lock(mutex.get());
        ResumeScan scan;
        scan.files = QStringList(total, QString());
        const QDir dir(dirPath);
        if (live && (QFileInfo(cacheRoot).isSymLink() || QFileInfo(dirPath).isSymLink()
                     || !QDir().mkpath(dirPath))) {
            scan.error = QStringLiteral("Could not create the temporary chapter cache.");
            return scan;
        }
        const QJsonObject old = QFileInfo(reuseDir).isSymLink() ? QJsonObject() : readLiveManifest(reuseDir);
        const QJsonArray oldSources = old.value(QStringLiteral("sources")).toArray();
        const bool sameChapter = old.value(QStringLiteral("schemaVersion")).toInt() == 1
            && old.value(QStringLiteral("chapterId")).toString() == chapterId;
        for (int i = 0; i < total; ++i) {
            const bool samePage = sameChapter && i < oldSources.size()
                && oldSources.at(i).toString() == sources.at(i);
            QString name;
            if (live) {
                if (samePage) name = reusableLiveFile(dirPath, i);
                if (name.isEmpty()) {
                    // A changed manifest must not decode bytes left for a different page.
                    for (const QString& stale : dir.entryList(
                             {QStringLiteral("page_%1.*").arg(i, 3, 10, QChar('0'))},
                             QDir::Files | QDir::NoSymLinks)) {
                        if (!QFile::remove(dir.filePath(stale))) {
                            scan.error = QStringLiteral("Could not replace a stale live page.");
                            return scan;
                        }
                    }
                }
            } else {
                // Keep the established interrupted permanent-download resume rule unchanged.
                for (const QString& existing : dir.entryList(
                         {QStringLiteral("page_%1.*").arg(i, 3, 10, QChar('0'))}, QDir::Files)) {
                    if (QFileInfo(dir.filePath(existing)).size() > MIN_VALID_BYTES) {
                        name = existing;
                        break;
                    }
                }
                if (name.isEmpty() && samePage) {
                    const QString cached = reusableLiveFile(reuseDir, i);
                    if (!cached.isEmpty()) {
                        QFile input(reuseDir + QLatin1Char('/') + cached);
                        QSaveFile output(dir.filePath(cached));
                        if (input.open(QIODevice::ReadOnly) && output.open(QIODevice::WriteOnly)) {
                            bool copied = true;
                            while (!input.atEnd()) {
                                const QByteArray bytes = input.read(256 * 1024);
                                if (bytes.isEmpty() || output.write(bytes) != bytes.size()) {
                                    copied = false;
                                    break;
                                }
                            }
                            if (copied && output.commit()) name = cached;
                        }
                    }
                }
            }
            if (!name.isEmpty()) {
                scan.files[i] = name;
                ++scan.done;
                scan.bytes += QFileInfo(dir.filePath(name)).size();
            }
        }
        if (live) {
            QJsonArray hashes;
            for (const auto& source : sources) hashes.append(source);
            const QJsonObject manifest{{QStringLiteral("schemaVersion"), 1},
                {QStringLiteral("chapterId"), chapterId}, {QStringLiteral("sources"), hashes}};
            if (!writeLiveJson(dir.filePath(QStringLiteral("manifest.json")), manifest)
                || !writeLiveJson(dir.filePath(QStringLiteral("access.json")),
                    {{QStringLiteral("accessedAt"), QDateTime::currentMSecsSinceEpoch()}})
                || !trimLiveCache(cacheRoot, dirPath)) {
                scan.error = QStringLiteral("The temporary chapter cache is full or unavailable.");
            }
        }
        return scan;
    }));
}

void MangaDownloader::pumpImages(Job* job)
{
    if (job->cancelled) {
        if (job->inFlight == 0) finalizeCancel(job);
        return;
    }
    if (job->failedFlag) {
        if (!job->live && job->inFlight == 0) failJob(job, QStringLiteral("image download failed"));
        return;
    }
    if (job->scanPending || job->scraperPending) return;
    if (!job->live && (m_liveJob || !m_stoppingLiveJobs.isEmpty())) {
        schedulePumps();
        return;
    }
    while (job->inFlight < IMAGE_CONCURRENCY) {
        int i = -1;
        if (job->live) {
            const int end = qMin(job->total, job->liveFocus + kLiveReadAhead + 1);
            for (int candidate = job->liveFocus; candidate < end; ++candidate) {
                if (job->files.at(candidate).isEmpty()
                    && !job->liveInFlight.contains(candidate)
                    && !job->liveFailedPages.contains(candidate)) {
                    i = candidate;
                    break;
                }
            }
        } else {
            while (job->nextDispatch < job->total) {
                const int candidate = job->nextDispatch++;
                if (job->files.at(candidate).isEmpty()) { i = candidate; break; }
            }
        }
        if (i < 0) break;
        ++job->inFlight;
        if (job->live) job->liveInFlight.insert(i);
        const auto lifetime = job->lifetime;
        fetchImage(job, i, 0);
        if (!lifetime || lifetime->job != job || job->failedFlag || job->cancelled) return;
    }
}

void MangaDownloader::imageFailed(Job* job, int pageIndex, const QString& reason)
{
    --job->inFlight;
    if (job->live) {
        job->liveInFlight.remove(pageIndex);
        job->liveFailedPages.insert(pageIndex);
        job->liveError = reason;
        job->failedFlag = true;
        emit liveFailed(job->chapterId, pageIndex, reason, job->liveToken);
        schedulePumps();
        return;
    }
    job->failedFlag = true;
    pumpImages(job);
}

void MangaDownloader::retryImageLater(Job* job, int pageIndex, int attempt,
                                      const QString& unresolvedHost)
{
    const auto lifetime = job->lifetime;
    const QPointer<MangaDownloader> owner(this);
    job->retryWaiting.insert(pageIndex);
    m_retryScheduler(2000 << attempt, this, [owner, lifetime, pageIndex, attempt, unresolvedHost] {
        if (!owner || !lifetime || !lifetime->job) return;
        if (!lifetime->job->retryWaiting.remove(pageIndex)) return;
        if (!unresolvedHost.isEmpty() && !owner->m_pinLookupInFlight.contains(unresolvedHost))
            owner->m_pinTried.remove(unresolvedHost);
        owner->fetchImage(lifetime->job, pageIndex, attempt + 1);
    });
}

// A downloaded page must be a REAL image. Some sources soft-block a bursty client by
// answering an image URL with HTTP 200 + their homepage HTML (the "blank pages" bug) —
// magic-byte + content-type validation rejects that so it's never saved as a .jpg.
// Accepts JPEG/PNG/GIF/WebP (everything WeebCentral serves).
static bool looksLikeImage(const QByteArray& d, const QString& ct)
{
    const QString c = ct.toLower();
    if (c.contains(QLatin1String("html")) || c.startsWith(QLatin1String("text/"))) return false;
    if (d.size() >= 12) {
        const unsigned char* b = reinterpret_cast<const unsigned char*>(d.constData());
        if (b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return true;                 // JPEG
        if (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return true; // PNG
        if (b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46) return true;                 // GIF
        if (qstrncmp(d.constData(), "RIFF", 4) == 0
            && qstrncmp(d.constData() + 8, "WEBP", 4) == 0) return true;               // WebP
    }
    if (d.startsWith("<!DOCTYPE") || d.startsWith("<!doctype") || d.startsWith("<html")) return false;
    return c.startsWith(QLatin1String("image/"));   // declared image, unknown magic — allow (rare CDN)
}

// Decide what a finished page-image reply IS, purely from the transport error + body.
// Some sources serve real image bytes on an HTTP error status (e.g. a 404 sets
// QNetworkReply::ContentNotFoundError yet readAll() still carries the real image) — trust
// magic bytes, not status. So the image check comes FIRST and wins regardless of err. Only
// if the body is NOT an image do we split by transport state: a clean HTTP 200 that returned
// sizeable HTML is the soft-block (throttle); anything else (connection error, empty,
// non-image on a real error status) is a plain error. Both non-image verdicts feed the
// same retry ladder now that the cool-wave pacing (the retired preset-pages source,
// cut 2026-07-12) is gone.
MangaDownloader::PageVerdict MangaDownloader::classifyPageReply(QNetworkReply::NetworkError err,
                                                               const QByteArray& body,
                                                               const QString& contentType)
{
    if (body.size() > MIN_VALID_BYTES && looksLikeImage(body, contentType))
        return PageVerdict::Accept;
    if (err == QNetworkReply::NoError && body.size() > MIN_VALID_BYTES)
        return PageVerdict::SoftBlock;   // clean 200 + sizeable non-image HTML = throttle
    return PageVerdict::Error;
}

void MangaDownloader::fetchImage(Job* job, int pageIndex, int attempt,
                                  QUrl requestUrl, int redirectDepth)
{
    if (job->cancelled) { job->inFlight--; if (job->inFlight == 0) finalizeCancel(job); return; }
    if (job->live && job->failedFlag) {
        job->liveInFlight.remove(pageIndex);
        --job->inFlight;
        schedulePumps();
        return;
    }

    const bool qualified = !job->comicIssue.isEmpty() || TankoyomiIdentity::isQualifiedChapter(job->chapterId);
    const QString policy = !job->comicIssue.isEmpty() ? QStringLiteral("public-https") : qualified && m_tankoyomi
        ? m_tankoyomi->pageAccessPolicyForChapter(job->chapterId) : QString();
    if (requestUrl.isEmpty()) requestUrl = QUrl(job->pages[pageIndex].imageUrl);
    if (qualified && !TankoyomiNetworkPolicy::pageUrlAllowedBeforeDns(requestUrl, policy)) {
        imageFailed(job, pageIndex, QStringLiteral("The image address or DNS result is not allowed for this source."));
        return;
    }
    const QString host = requestUrl.host().toLower();

    // CDN hosts are intentionally resolved lazily: a blocking DNS helper here would
    // stop the application's event loop on the first image request. Keep the
    // image slot held while the one coalesced lookup runs, then resume this same page
    // and retry attempt from its callback.
    if (!host.isEmpty() && !m_pins.contains(host)
        && (!m_pinTried.contains(host) || m_pinLookupInFlight.contains(host))) {
        queueImageForHost(job, pageIndex, attempt, host, requestUrl, redirectDepth);
        return;
    }

    QNetworkRequest req = MangaPageTransport::requestForPage(
        job->pages[pageIndex], job->comicIssue.isEmpty() ? job->chapterId : QStringLiteral("tankoyomi:comic"));
    QUrl wireUrl = requestUrl;

    // IPv4 pin (dead-IPv6 machine): rewrite host → IP, keep the real hostname for TLS
    // (peerVerifyName) and the Host header, HTTP/2 off — same recipe as CachingNam.
    // WeebCentral's page-image CDN hosts (hot.planeptune.us, lowee.us, …) DRIFT and were
    // never in the boot-time pin list, so they were the ONE network path still exposed to
    // this ISP's dead-IPv6 stall (curl/happy-eyeballs hid it; downloads intermittently
    // "Failed"). Resolve + cache their real IPv4 on first use so every page fetch takes the
    // working IPv4 route — the same fix every other host in the app already has.
    const QString ipv4 = m_pins.value(host);
    if (qualified && job->live && ipv4.isEmpty() && attempt + 1 < MAX_IMAGE_RETRIES) {
        retryImageLater(job, pageIndex, attempt, host);
        return;
    }
    if (qualified && !TankoyomiNetworkPolicy::resolvedAddressAllowed(QHostAddress(ipv4), policy)) {
        imageFailed(job, pageIndex, QStringLiteral("The image address or DNS result is not allowed for this source."));
        return;
    }
    if (!ipv4.isEmpty()) {
        req.setRawHeader("Host", host.toUtf8());
        req.setPeerVerifyName(host);
        req.setAttribute(QNetworkRequest::Http2AllowedAttribute, false);
        wireUrl.setHost(ipv4);
    }
    req.setUrl(wireUrl);

    QNetworkReply* reply = job->live ? m_nam->get(req)
        : DownloadReply::get(m_nam, req, "chapter:" + job->chapterId);
    job->replies.append(reply);
    const auto lifetime = job->lifetime;
    connect(reply, &QNetworkReply::finished, this,
            [this, lifetime, pageIndex, attempt, reply, qualified, policy, requestUrl, redirectDepth]() {
        reply->deleteLater();
        Job* job = lifetime ? lifetime->job : nullptr;
        if (!job) return;
        job->replies.removeOne(reply);
        if (job->cancelled) { job->inFlight--; if (job->inFlight == 0) finalizeCancel(job); return; }
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        if (qualified && status >= 300 && status < 400) {
            const QUrl location = reply->attribute(QNetworkRequest::RedirectionTargetAttribute).toUrl();
            const QUrl next = requestUrl.resolved(location);
            if (redirectDepth >= 5 || location.isEmpty() || !location.isValid()
                || !TankoyomiNetworkPolicy::pageUrlAllowedBeforeDns(next, policy)) {
                imageFailed(job, pageIndex, QStringLiteral("The source returned an unsafe image redirect."));
                return;
            }
            fetchImage(job, pageIndex, attempt, next, redirectDepth + 1);
            return;
        }
        // readAll() carries the body even on an error status (some sources serve real image
        // bytes on an HTTP 404), so we read it BEFORE branching on error() — the magic bytes,
        // not the status, decide.
        const QByteArray data = reply->readAll();
        const QString ct = reply->header(QNetworkRequest::ContentTypeHeader).toString();
        // classifyPageReply() accepts ANY reply whose body IS an image (trust magic bytes,
        // not status); a clean-200 sizeable non-image is a soft-block, everything else a real
        // error — both non-image verdicts feed the same retry ladder below.
        const PageVerdict verdict = classifyPageReply(reply->error(), data, ct);

        if (verdict == PageVerdict::Accept) {
            const QString ext = extForContentType(ct, job->pages[pageIndex].imageUrl);
            const QString name = QStringLiteral("page_%1.%2")
                                     .arg(pageIndex, 3, 10, QChar('0')).arg(ext);
            saveImageAsync(job, pageIndex, attempt, name, data);
            return;
        }

        // failure path (SoftBlock + Error alike): retry with 2/4/8s backoff, then mark failed
        if (attempt + 1 < MAX_IMAGE_RETRIES) {
            retryImageLater(job, pageIndex, attempt);
            return;   // slot stays held across the backoff
        }
        // Diagnostic: name the CDN host + the real Qt transport error, so an intermittent
        // dead-IPv6 / CDN stall is pinpointable from the log instead of a bare "failed".
        qWarning("[downloads] page %d of '%s' failed after %d attempts "
                 "(host=%s err=%d '%s' ct='%s' bytes=%lld)",
                 pageIndex, qUtf8Printable(job->chapterId), MAX_IMAGE_RETRIES,
                 qUtf8Printable(QUrl(job->pages[pageIndex].imageUrl).host()),
                 int(reply->error()), qUtf8Printable(reply->errorString()),
                 qUtf8Printable(ct), static_cast<long long>(data.size()));
        imageFailed(job, pageIndex, verdict == PageVerdict::SoftBlock
            ? QStringLiteral("The source returned a non-image response. Reading is paused; retry this page.")
            : QStringLiteral("Page %1 failed after %2 attempts: %3")
                .arg(pageIndex + 1).arg(MAX_IMAGE_RETRIES).arg(reply->errorString()));
    });
}

void MangaDownloader::saveImageAsync(Job* job, int pageIndex, int attempt,
                                     const QString& fileName, const QByteArray& data)
{
    const QString outputPath = job->dir + QStringLiteral("/") + fileName;
    const QString chapterPath = job->dir;
    const QString cacheRoot = liveCacheDir();
    const bool live = job->live;
    const auto mutex = m_liveCacheMutex;
    const auto lifetime = job->lifetime;
    const bool verifyPixels = live || !job->comicIssue.isEmpty();
    QtConcurrent::run([outputPath, chapterPath, cacheRoot, data, live, verifyPixels, mutex]() {
        ImageSaveResult result;
        // Check the actual pixels before publishing a live page. A valid header
        // alone can still be followed by a truncated or corrupt image.
        if (verifyPixels && QImage::fromData(data).isNull()) {
            result.invalidImage = true;
            return result;
        }
        QMutexLocker lock(live ? mutex.get() : nullptr);
        if (live && !trimLiveCache(cacheRoot, chapterPath, data.size())) {
            result.cacheFull = true;
            return result;
        }
        QSaveFile out(outputPath);
        if (out.open(QIODevice::WriteOnly) && out.write(data) == data.size() && out.commit()) {
            result.success = true;
            result.size = data.size();
        }
        return result;
    }).then(this, [this, lifetime, pageIndex, attempt, fileName](ImageSaveResult result) {
        Job* job = lifetime ? lifetime->job : nullptr;
        if (!job || job->cancelled) {
            if (job) {
                --job->inFlight;
                if (job->inFlight == 0) finalizeCancel(job);
            }
            return;
        }
        if (result.success) { onImageSaved(job, pageIndex, fileName, result.size); return; }
        if (result.cacheFull) {
            imageFailed(job, pageIndex, QStringLiteral("The temporary chapter cache is full. Use Download to keep this chapter."));
            return;
        }
        if (attempt + 1 < MAX_IMAGE_RETRIES) {
            retryImageLater(job, pageIndex, attempt);
            return;
        }
        imageFailed(job, pageIndex, result.invalidImage
            ? QStringLiteral("The source returned a corrupt image. Retry this page.")
            : QStringLiteral("Could not save this chapter page. Check available disk space, then retry."));
    });
}

void MangaDownloader::queueImageForHost(Job* job, int pageIndex, int attempt,
                                         const QString& host, QUrl requestUrl, int redirectDepth)
{
    m_pendingPinRequests[host].append(PendingImageRequest{job->lifetime, pageIndex, attempt, requestUrl, redirectDepth});
    if (m_pinLookupInFlight.contains(host)) return;

    m_pinTried.insert(host);
    m_pinLookupInFlight.insert(host);
    const MangaImageHostResolver::RequestId requestId = m_hostResolver.resolve(
        host, [this, host](const QString& ipv4) {
        if (!m_pinLookupInFlight.remove(host)) return;
        m_pinLookupRequests.remove(host);
        if (!ipv4.isEmpty()) {
            m_pins.insert(host, ipv4);
            qInfo("[downloads] pinned CDN host %s -> %s (dead-IPv6 guard)",
                  qUtf8Printable(host), qUtf8Printable(ipv4));
        } else {
            qWarning("[downloads] no IPv4 for CDN host %s; qualified pages fail closed",
                     qUtf8Printable(host));
        }

        const QList<PendingImageRequest> pending = m_pendingPinRequests.take(host);
        for (const PendingImageRequest& request : pending) {
            // A preceding request can synchronously fail and close the reader
            // while this batch is already out of the pending map.
            Job* job = request.lifetime->job;
            if (!jobIsActive(job))
                continue;
            fetchImage(job, request.pageIndex, request.attempt,
                       request.requestUrl, request.redirectDepth);
        }
    });
    // A test Lookup is allowed to complete synchronously. In that case the
    // callback already drained this host, so do not leave a stale id behind.
    if (m_pinLookupInFlight.contains(host))
        m_pinLookupRequests.insert(host, requestId);
}

void MangaDownloader::removePendingImageRequests(Job* job)
{
    if (!job) return;
    for (auto it = m_pendingPinRequests.begin(); it != m_pendingPinRequests.end();) {
        QList<PendingImageRequest> retained;
        retained.reserve(it.value().size());
        int removed = 0;
        for (const PendingImageRequest& request : it.value()) {
            if (request.lifetime == job->lifetime)
                ++removed;
            else
                retained.append(request);
        }
        job->inFlight -= removed;
        if (retained.isEmpty()) {
            const QString host = it.key();
            it = m_pendingPinRequests.erase(it);
            const auto lookupIt = m_pinLookupRequests.constFind(host);
            if (lookupIt != m_pinLookupRequests.constEnd()) {
                m_hostResolver.cancel(lookupIt.value());
                m_pinLookupRequests.erase(lookupIt);
                m_pinLookupInFlight.remove(host);
                m_pinTried.remove(host);
            }
        } else {
            it.value() = retained;
            ++it;
        }
    }
}

void MangaDownloader::onImageSaved(Job* job, int pageIndex, const QString& fileName, qint64 size)
{
    const auto lifetime = job->lifetime;
    job->files[pageIndex] = fileName;
    job->done++;
    job->bytes += size;
    job->inFlight--;
    if (job->live) {
        job->liveInFlight.remove(pageIndex);
        job->liveFailedPages.remove(pageIndex);
        emit livePageReady(job->chapterId, pageIndex,
            QUrl::fromLocalFile(job->dir + QLatin1Char('/') + fileName).toString(), job->liveToken);
        if (!lifetime->job || job->cancelled) return;
        pumpImages(job);
        return;
    }
    emit progress(job->chapterId, job->done, job->total);
    if (!lifetime->job || job->cancelled) return;
    if (job->done == job->total) { finishJob(job); return; }
    pumpImages(job);
    schedulePumps();
}

void MangaDownloader::finishJob(Job* job)
{
    if (job->live || job->packing || !job->archive.isEmpty()) return;
    if (job->comicStaging) {
        job->comicStaging->setAutoRemove(false);
        job->packing = true;
        emit comicStaged(job->chapterId, job->seriesId, job->seriesTitle, job->chapterLabel,
                         job->dir, job->files);
        cleanupJob(job);
        return;
    }
    const bool managed = DownloadMediaPaths::enabled();
    const QString root = managed ? DownloadMediaPaths::root() : baseDir();
    const QString dir = job->dir;
    const QString archive = managed
        ? DownloadMediaPaths::allocate(DownloadMediaPaths::mangaTitlePath(
              job->seriesTitle, QStringLiteral("Chapter"), job->chapterLabel, QStringLiteral("cbz")))
        : DownloadMediaPaths::availablePath(root, QDir(root).relativeFilePath(dir)
                                                 + QStringLiteral(".cbz"), false);
    if (archive.isEmpty()) {
        failJob(job, tr("Colosseum could not choose a file for the chapter archive."));
        return;
    }
    job->packing = true;
    const auto lifetime = job->lifetime;
    const QStringList files = job->files;
    QtConcurrent::run([root, dir, archive, files]() {
        if (!DownloadMediaPaths::destinationParentsSafe(root, archive))
            return QStringLiteral("chapter archive path is no longer safe");
        for (const QString& file : files) {
            const QString path = QDir(dir).filePath(file);
            if (!DownloadMediaPaths::destinationParentsSafe(root, path)
                || !DownloadMediaPaths::destinationParentsSafe(dir, path)
                || QFileInfo(path).isSymLink())
                return QStringLiteral("unsafe chapter page path");
        }
        QString error;
        if (!MangaTankoban::CbzArchive::writeImagesAtomic(archive, dir, files, &error))
            return error.isEmpty() ? QStringLiteral("chapter archive failed validation") : error;
        return QString();
    }).then(this, [this, lifetime, archive](const QString& error) {
        Job* job = lifetime->job;
        if (!job) return;
        job->packing = false;
        if (job->cancelled) {
            if (error.isEmpty() && !DownloadFileOps::removeFile(archive).success)
                qWarning("[downloads] could not remove a cancelled chapter archive");
            finalizeCancel(job);
            return;
        }
        if (!error.isEmpty()) {
            qWarning() << "[downloads] could not pack chapter:" << error;
            failJob(job, tr("Colosseum could not create the chapter archive."));
            return;
        }
        job->archive = archive;
        writeEntry(job, QFileInfo(archive).size());
    });
}

void MangaDownloader::finishArchiveCommit(Job* job, bool committed)
{
    if (!committed) {
        if (job->replacedEntry)
            m_index.insert(job->chapterId, *job->replacedEntry);
        else
            m_index.remove(job->chapterId);
        if (!DownloadFileOps::removeFile(job->archive).success)
            qWarning("[downloads] could not remove an unindexed chapter archive");
        failJob(job, tr("Colosseum could not save the chapter in the download index."));
        return;
    }
    const QString root = DownloadMediaPaths::enabled() ? DownloadMediaPaths::root() : baseDir();
    const QString dir = job->dir;
    const QStringList files = job->files;
    // The index and CBZ are durable. Remove only the loose files this download wrote.
    QtConcurrent::run([root, dir, files] {
        for (const QString& file : files) {
            const QString path = QDir(dir).filePath(file);
            if (!DownloadMediaPaths::destinationParentsSafe(root, path)
                || !DownloadMediaPaths::destinationParentsSafe(dir, path)
                || !DownloadFileOps::removeFile(path).success) {
                qWarning("[downloads] could not remove a staged chapter page");
                return;
            }
        }
        QDir().rmdir(dir);
    }).then(this, [] {});
    const QString id = job->chapterId;
    m_thumbCache.remove(id);
    qInfo("[downloads] finished '%s' - %d pages in CBZ",
          qUtf8Printable(id), job->total);
    cleanupJob(job);
    emit finished(id);
}

void MangaDownloader::failJob(Job* job, const QString& reason)
{
    if (job->live) {
        job->failedFlag = true;
        job->liveError = reason;
        job->liveFailedPages.insert(-1);
        emit liveFailed(job->chapterId, -1, reason, job->liveToken);
        return;
    }
    // Keep partial files on disk so a re-download resumes instead of restarting.
    qWarning("[downloads] FAILED '%s': %s", qUtf8Printable(job->chapterId), qUtf8Printable(reason));
    const QString id = job->chapterId;
    cleanupJob(job);
    emit failed(id, reason);
}

void MangaDownloader::cleanupJob(Job* job)
{
    if (job->lifetime) job->lifetime->job = nullptr;
    job->scraperPending = false;
    removePendingImageRequests(job);
    if (job->live) {
        if (m_liveJob == job) m_liveJob = nullptr;
        m_stoppingLiveJobs.remove(job);
    } else {
        m_active.remove(job->chapterId);
    }
    if (job->scraper) job->scraper->deleteLater();
    if (job->pageResolverScope) {
        job->pageResolverScope->deleteLater();
        job->pageResolverScope = nullptr;
    }
    delete job;
    pumpQueue(); // Preserve permanent cancellation's queue-before-removed signal contract.
    schedulePumps();
}
