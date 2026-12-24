// MangaDownloader.h
//
// Chapter image acquisition. Permanent downloads publish an indexed, offline
// chapter. Opt-in live jobs share the same transport but publish incremental
// local files into a bounded temporary cache, never into the Downloads ledger.
// The reader always decodes local files; it does not fetch remote image URLs.
//
// Pipeline (mirrors TB2 + mangaDownloads.js):
//   1. WeebCentralScraper::fetchPages(chapterId)  -> [{index, imageUrl}]
//   2. for each page: GET image -> write <dir>/page_NNN.<ext>  (3 retries,
//      2/4/8s backoff; resume skips existing files > 1 KB; bounded concurrency)
//   3. pack permanent chapters into CBZ and persist their ordered entries
//   4. reader calls localPages(chapterId) for archive entries or legacy files
//
// On-disk layout (under QStandardPaths::AppDataLocation, NOT the purgeable
// CacheLocation the image cache uses):
//   <appdata>/manga/<series>/<chapter>/page_000.jpg ...
//   <appdata>/manga/index.json
//
// Threading: QNetworkAccessManager + QObject callbacks stay on the owner thread; interrupted
// download resume scanning, accepted-image publication, index persistence, and cancelled-job
// cleanup are value-only QtConcurrent jobs whose completions are published back to that owner
// thread through watchers.
// Index snapshots are serialized by the owner and written one-at-a-time so an older snapshot
// can never overwrite a newer chapter completion or deletion.

#pragma once
#include "../engine/DownloadQueue.h"

#include "DownloadLocation.h"

#include "DownloadFileOps.h"

#include "MangaResult.h"
#include "MangaImageHostResolver.h"

#include <QObject>
#include <QFutureWatcher>
#include <QNetworkReply>
#include <QHash>
#include <QList>
#include <QQueue>
#include <QSet>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>
#include <QUrl>

#include <functional>
#include <memory>

class QNetworkAccessManager;
class QNetworkReply;
class WeebCentralScraper;
class TankoyomiChapterService;
class QMutex;

class MangaDownloader : public QObject
{
    Q_OBJECT
public:
    // nam is shared with the rest of the app (carries the IPv4-pin / Host fix),
    // so image fetches use the same proven networking the streaming reader did.
    using RetryScheduler = std::function<void(int, QObject*, std::function<void()>)>;
    explicit MangaDownloader(QNetworkAccessManager* nam, QObject* parent = nullptr,
                             MangaImageHostResolver::Lookup lookup = {},
                             // Empty in production; injectable only for deterministic cleanup tests.
                             DownloadFileOps::Remover cleanupRemover = {},
                             TankoyomiChapterService* tankoyomi = nullptr,
                             RetryScheduler retryScheduler = {});
    ~MangaDownloader() override;
    void setSeriesCoverLookup(const std::function<QString(const QString&)> &lookup) { m_seriesCoverLookup = lookup; }

    // Host → IPv4 pins (dead-IPv6 machine). Manga art hosts publish AAAA records, so
    // on this ISP's dead IPv6 route Qt would stall ~21s/connection — same scar the
    // CachingNam / MangaEngine pins fix. Applied per image request in fetchImage.
    void setIpv4Pins(const QHash<QString, QString>& pins) { m_pins = pins; }

    // ---- QML entry points ----

    // Queue a single chapter for download. Idempotent: an already-downloaded or
    // already-active chapter is a no-op (re-emits finished for the downloaded one).
    Q_INVOKABLE void downloadChapter(const QString& chapterId,
                                     const QString& seriesId,
                                     const QString& seriesTitle,
                                     const QString& chapterLabel);

    // One live reader session, isolated from permanent downloads. Page indices are zero-based.
    // Every callback carries a token so a closed/reopened chapter cannot receive stale work.
    Q_INVOKABLE qulonglong startLive(QString chapterId, QString seriesId);
    using ComicResult = std::function<void(const QVariantList&, const QString&)>;
    using ComicResolver = std::function<void(QObject*, const QVariantMap&, ComicResult)>;
    void setComicResolver(ComicResolver resolver) { m_comicResolver = std::move(resolver); }
    Q_INVOKABLE qulonglong startComicIssue(const QVariantMap& issue, bool live);
    Q_INVOKABLE void setLiveFocus(QString chapterId, int page, qulonglong token);
    Q_INVOKABLE void stopLive(QString chapterId, qulonglong token);
    Q_INVOKABLE void retryLivePage(QString chapterId, int page, qulonglong token);
    Q_INVOKABLE QVariantList livePages(QString chapterId) const;
    Q_INVOKABLE QVariantMap liveStatus(QString chapterId) const;

    // Returns reader page descriptors for a downloaded chapter, or an empty
    // list when the payload is unavailable.
    Q_INVOKABLE QVariantList localPages(const QString& chapterId) const;

    // True when the indexed copy is available and complete.
    Q_INVOKABLE bool isDownloaded(const QString& chapterId) const;
    bool hasIndexedChapter(const QString& chapterId) const { return m_index.contains(chapterId); }

    // Live status for binding a row's affordance without waiting for a signal:
    // { state:"none"|"queued"|"downloading"|"done"|"missing"|"offline"|"partial", done:int, total:int }.
    Q_INVOKABLE QVariantMap statusOf(const QString& chapterId) const;

    // Delete the chapter archive or legacy page folder and its index entry.
    Q_INVOKABLE QVariantMap deleteChapter(const QString& chapterId);
    QVariantMap dismissMissingChapter(const QString &chapterId, const QString &expectedPath, qint64 expectedAddedAt);
    Q_INVOKABLE QVariantMap removeIncompleteDownloads();
    // Cancel a queued or in-flight download (aborts replies, drops partials). Emits removed().
    Q_INVOKABLE void cancelDownload(const QString& chapterId);

    // Bulk views for the Downloads page facade. downloadedChapters() dumps the
    // whole index (missing:true when the first file vanished outside the app);
    // activeChapterJobs() lists in-flight + queued jobs with live page counts.
    Q_INVOKABLE QVariantList downloadedChapters() const;
    QList<DownloadLocation::Item> managedDownloadItems() const;
    void refreshDownloadPaths();
    void downloadLocationAvailable() { pumpQueue(); }
    Q_SIGNAL void downloadPathsChanged();
    Q_INVOKABLE QVariantList activeChapterJobs() const;

    // Resolve a chapter's THUMBNAIL = its first page. Downloaded -> local file (instant);
    // otherwise scrape the first page once (capped concurrency, cached). Always answers
    // exactly once via thumbReady(chapterId, url) ("" = no thumb).
    Q_INVOKABLE void fetchThumb(const QString& seriesId, const QString& chapterId);

    // Dev smoke (env COLOSSEUM_DL_SELFTEST=<title>): resolve a title -> its earliest
    // chapter -> download it, logging page count + localPages. Proves the whole
    // pipeline headlessly, without driving the GUI. Mirrors MangaEngine::selfTest.
    void selfTest(const QString& seriesTitle);

    // Dev smoke (env COLOSSEUM_INDEX_SELFTEST=1): plant a ghost index entry pointing at a
    // non-existent dir, save+reload, and assert the load-time self-heal pruned it. Logs
    // INDEX-SELFTEST OK/FAILED. Proves the ledger self-heal (2026-07-12) headlessly.
    Q_INVOKABLE void indexSelfTest();

signals:
    void comicStaged(const QString& id, const QString& series, const QString& title,
                     const QString& label, const QString& directory, const QStringList& files);
    void liveManifestReady(const QString& chapterId, int count, qulonglong token);
    void livePageReady(const QString& chapterId, int index, const QString& fileUrl, qulonglong token);
    void liveFailed(const QString& chapterId, int index, const QString& reason, qulonglong token);
    void progress(const QString& chapterId, int done, int total);
    void finished(const QString& chapterId);
    void failed(const QString& chapterId, const QString& reason);
    void removed(const QString& chapterId);
    void thumbReady(const QString& chapterId, const QString& url);
    // a rate-limited job is waiting out a soft-block; the reader shows "cooling down".
    // NOTE (2026-07-12): cutting the retired preset-pages source removed this signal's only
    // emitter. Kept declared
    // because DownloadsPage.qml (A0's lane) still listens; A0 follow-up to prune the
    // listener + signal together, or re-wire it if a future source needs cool-down pacing.
    void paused(const QString& chapterId, int resumeInMs);

private:
    struct Entry;
    struct Job;
    struct JobLifetime {
        Job* job = nullptr;
    };

    std::function<QString(const QString&)> m_seriesCoverLookup;
    ComicResolver m_comicResolver;
    struct Job {
        QVariantMap comicIssue;
        std::shared_ptr<class QTemporaryDir> comicStaging;
        DownloadQueue::Ticket admission;
        QString coverUrl;
        std::unique_ptr<Entry> replacedEntry;
        std::shared_ptr<JobLifetime> lifetime;
        QString chapterId;
        QString seriesId;
        QString seriesTitle;
        QString chapterLabel;
        QString dir;                 // resolved chapter directory
        QString archive;             // completed CBZ while its index write is pending
        WeebCentralScraper* scraper = nullptr;
        QObject* pageResolverScope = nullptr;
        QList<PageInfo> pages;
        QStringList files;           // index-aligned saved filenames ("" until saved)
        int total = 0;
        int done = 0;
        int nextDispatch = 0;        // next page index to GET
        int inFlight = 0;
        qint64 bytes = 0;
        bool failedFlag = false;
        bool cancelled = false;
        bool scraperPending = false;
        bool cleanupPending = false;
        bool scanPending = false;
        bool packing = false;
        bool live = false;
        bool liveStarted = false;
        qulonglong liveToken = 0;
        int liveFocus = 0;
        QSet<int> liveInFlight;
        QSet<int> retryWaiting;
        QSet<int> liveFailedPages;
        QString liveError;
        QList<QNetworkReply*> replies;   // in-flight image GETs, for cancel/abort
    };

    enum class Readiness { Ready, Missing, Offline, Partial };

    struct Entry {
        QString coverUrl;
        QString seriesId;
        QString seriesTitle;
        QString chapterLabel;
        QString dir;
        QString archive;
        QStringList files;
        qint64 bytes = 0;
        qint64 addedAt = 0;
        mutable QString checkedArchive;
        mutable qint64 checkedSize = -1;
        mutable qint64 checkedModified = -1;
        mutable bool checkedComplete = false;
    };

    struct ResumeScan {
        QStringList files;
        int done = 0;
        qint64 bytes = 0;
        QString error;
    };

    struct ImageSaveResult {
        bool success = false;
        bool cacheFull = false;
        bool invalidImage = false;
        qint64 size = 0;
    };

    struct IndexWriteResult {
        bool committed = false;
    };

    // queue pump
    void pumpLive();
    void schedulePumps();
    void initializeLiveCache();
    bool jobIsActive(const Job* job) const;
    bool liveMatches(const QString& chapterId, qulonglong token) const;
    void imageFailed(Job* job, int pageIndex, const QString& reason);
    void retryImageLater(Job* job, int pageIndex, int attempt, const QString& unresolvedHost = {});
    QString liveCacheDir() const;
    QString liveChapterDir(const QString& chapterId) const;
    void pumpQueue();
    void beginJob(Job* job);
    void onPagesReady(Job* job, const QList<PageInfo>& pages);
    void startResumeScan(Job* job);
    void pumpImages(Job* job);
    void fetchImage(Job* job, int pageIndex, int attempt,
                    QUrl requestUrl = {}, int redirectDepth = 0);
    void saveImageAsync(Job* job, int pageIndex, int attempt,
                        const QString& fileName, const QByteArray& data);
    void queueImageForHost(Job* job, int pageIndex, int attempt, const QString& host,
                           QUrl requestUrl = {}, int redirectDepth = 0);
    void removePendingImageRequests(Job* job);
    void onImageSaved(Job* job, int pageIndex, const QString& fileName, qint64 size);
    void failJob(Job* job, const QString& reason);
    void finishJob(Job* job);
    void cleanupJob(Job* job);
    void finalizeCancel(Job* job);   // async-drop a cancelled job's partials + clean up

    // disk + index
    QString baseDir() const;                       // <appdata>/manga
    QString thumbCacheDir() const;                 // <cache>/manga-thumbs
    QString chapterDir(const QString& seriesId, const QString& chapterId) const;
    static QString safeSeg(const QString& v);      // path-segment sanitiser
    static QString extForContentType(const QString& ct, const QString& fallbackUrl);
    void loadIndex();
    void saveIndex();
    void startIndexWrite();
    void runWhenIndexIdle(std::function<void()> continuation);
    void writeEntry(Job* job, qint64 archiveBytes);
    void finishArchiveCommit(Job* job, bool committed);
    static Readiness readiness(const Entry& entry);
    static QString readinessState(Readiness value);
    static QString pageUrl(const Entry& entry, const QString& file);

    QNetworkAccessManager* m_nam = nullptr;
    TankoyomiChapterService* m_tankoyomi = nullptr; // shared with MangaEngine in production
    MangaImageHostResolver m_hostResolver;
    DownloadFileOps::Remover m_cleanupRemover;
    QHash<QString, QString> m_pins;                // host -> IPv4 (dead-IPv6 machine)
    QSet<QString>          m_pinTried;             // hosts we've already tried to resolve+pin (incl. misses)
    struct PendingImageRequest {
        std::shared_ptr<JobLifetime> lifetime;
        int pageIndex = 0;
        int attempt = 0;
        QUrl requestUrl;
        int redirectDepth = 0;
    };
    QHash<QString, QList<PendingImageRequest>> m_pendingPinRequests;
    QSet<QString> m_pinLookupInFlight;
    QHash<QString, MangaImageHostResolver::RequestId> m_pinLookupRequests;
    QHash<QString, Entry> m_index;                 // chapterId -> entry
    QByteArray m_pendingIndexSnapshot;              // newest owner-thread snapshot awaiting write
    QList<std::shared_ptr<JobLifetime>> m_pendingArchiveCommits;
    bool m_indexWriteInFlight = false;              // at most one QSaveFile worker at a time
    QHash<QString, Job*>  m_active;                 // chapterId -> in-flight job
    QQueue<Job*>          m_queue;                  // waiting jobs
    Job* m_liveJob = nullptr;                       // never a Downloads/index entry
    QSet<Job*> m_stoppingLiveJobs;                  // drain async saves before cache reuse/eviction
    qulonglong m_nextLiveToken = 0;
    bool m_pumpScheduled = false;
    bool m_liveCacheReady = false;
    std::shared_ptr<QMutex> m_liveCacheMutex;
    RetryScheduler m_retryScheduler;

    // chapter thumbnails (first-page resolve; capped concurrency, session cache)
    struct ThumbReq { QString seriesId; QString chapterId; };
    QHash<QString, QString> m_thumbCache;           // chapterId -> url ("" = none)
    QSet<QString>           m_thumbInflight;
    QQueue<ThumbReq>        m_thumbQueue;
    int m_thumbActive = 0;
    void pumpThumbs();
    void fetchThumbImage(const QString& chapterId, const PageInfo& page,
                         std::function<void(const QString&, bool)> settle,
                         int attempt = 0, QUrl requestUrl = {}, int redirectDepth = 0);

    static constexpr int MAX_CONCURRENT_CHAPTERS = 2;
    static constexpr int THUMB_CONCURRENCY       = 3;
    static constexpr int IMAGE_CONCURRENCY       = 3;
    static constexpr int MAX_IMAGE_RETRIES       = 3;
    static constexpr qint64 MIN_VALID_BYTES      = 1024;   // < 1 KB = truncated/placeholder

public:
    // Pure classification of a finished page-image reply — extracted so the accept/
    // soft-block/error decision is testable in isolation (no live network). The reply
    // handler in fetchImage() dispatches on this verdict.
    enum class PageVerdict {
        Accept,     // body IS an image — save it, whatever the HTTP status says
        SoftBlock,  // arrived clean at HTTP 200 but is sizeable non-image HTML (throttle)
        Error       // connection error / empty / non-image on a real error status
        // SoftBlock + Error both feed the retry ladder (cool-wave pacing retired with the
        // preset-pages source, cut 2026-07-12)
    };
    static PageVerdict classifyPageReply(QNetworkReply::NetworkError err,
                                         const QByteArray& body,
                                         const QString& contentType);
};
