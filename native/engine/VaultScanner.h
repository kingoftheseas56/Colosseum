#pragma once
// VaultScanner — the cancellable off-thread census (Slice 4). Turns a root path
// into a census: kind-pure slices for the confirmation card (Slice 11) and
// per-file rows for VaultIndex, off the GUI thread so a big drive never freezes
// the app. The filesystem walk + classify runs on a pool thread (the slow part);
// the thread-affine work — VaultIdentity reconcile + VaultIndex publish — runs
// back on the GUI thread. Modelled on ComicDownloader::runPackOrCopyThenPublish:
// by-value captures into the pool, a generation guard so a stale result from a
// superseded scan is dropped, and results marshalled back via QFutureWatcher.
//
// Testability: buildScan() is a pure static census (synchronous, no threads) and
// applyResult() is the generation-guarded commit — both are driven directly by
// the Qt Test. scanRoot()/cancel() are the thin async wrapper.

#include <QElapsedTimer>
#include <QList>
#include <QMap>
#include <QMutex>
#include <QObject>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QThreadPool>
#include <QTimer>
#include <functional>
#include <memory>

#include "VaultIdentity.h" // FileFacts
#include "VaultIndex.h"    // FileRow
#include "VaultKit.h"      // CancellationToken

class VaultScanner : public QObject
{
    Q_OBJECT

public:
    explicit VaultScanner(VaultIndex* index, VaultIdentity* identity,
                          QObject* parent = nullptr);

    ~VaultScanner() override;

    bool isScanning() const { return m_scanning; }
    void setDeferComicArchives(bool defer) { m_deferComicArchives = defer; }
    void setFileTracePath(const QString& path) { m_fileTracePath = path; }
    bool defersComicArchives() const { return m_deferComicArchives; }
    static bool comicArchive(const QString& path, const QString& indexedKind = {});
    static QString numberedMangaKey(const QString& path);
    static QString mangaImportArchiveKey(const QString& path);
    static void retainLocalMangaSeries(QMap<QString, QString>& overrides,
                                       const QList<VaultIndex::ScanLocation>& indexed);
    static bool mangaChapterArchive(const QString& path, const QString& groupKey = {});
    static bool mangaArchive(const QString& path, const QString& groupKey);
    static bool deferredComicArchive(const QString& path, const QString& indexedKind = {},
                                     const QString& groupKey = {});

    // Android "All files access" switched off: every user root reads as unreadable, so a
    // scan keeps the old rows (away) instead of publishing an empty folder. Process-wide.
    static void setStorageAccessDenied(bool denied);
    static bool storageAccessDenied();

    // ── Async API ──
    // Census `root` off-thread (scanIgnore needles usually from VaultConfig). A
    // scan requested while one runs BUFFERS and runs after — never dropped.
    Q_INVOKABLE void scanRoot(const QString& root, const QStringList& scanIgnore = {});
    Q_INVOKABLE void cancel();
    void invalidate();
    // Keep off-thread census work running, but park GUI-side candidate/publish commits
    // while an immersive reader/player owns the frame budget.
    void setApplySuspended(bool on);
    bool applySuspended() const { return m_applySuspended; }

    // Commit from one folder at a time, keeping coverage of all confirmed
    // owners for nested roots. Empty requestedRoots means all confirmed roots.
    // Synthetic downloads are supplied by their owner and never walked here.
    void publishConfirmed(const QStringList& confirmedRoots,
                          const QStringList& scanIgnore,
                          const QMap<QString, QString>& kindOverrides,
                          const QList<VaultIndex::FileRow>& extraRows,
                          const VaultLocation::PersonalPaths& personal = {},
                          const QStringList& requestedRoots = {},
                          const QString& syntheticRoot = {}, const QString& mangaReviewRoot = {},
                          const QString& presentedRoot = {});

    // ── Testable seams (also the internal scan lifecycle) ──
    struct RawResult {
        QString root;
        quint64 generation = 0;
        bool cancelled = false;
        bool scanned = false;
        // The root exists but cannot be read (permission off, locked card). Its last rows
        // stay in place and read as away; an unreadable root is never an empty census.
        bool unreadable = false;
        QString volume;
        bool complete = false;
        QVariantList sliceModel;                 // confirmation-card rows
        QList<VaultIndex::FileRow> rows;         // index rows (ids filled in applyResult)
        QList<VaultIdentity::FileFacts> facts;   // for identity reconcile
    };
    // Pure, synchronous census — no DB, no identity, no threads. Safe on a pool
    // thread. Honors the cancellation token at every group + file. kindOverrides
    // ({normSubtreePath → kind}) reshelve a slice to the user's chip choice; onProgress
    // (if set) fires per first-level subtree so the pill counts live.
    static RawResult buildScan(QString root, QStringList scanIgnore, quint64 generation,
                               std::shared_ptr<VaultKit::CancellationToken> cancel,
                               const QMap<QString, QString>& kindOverrides = {},
                               const std::function<void(int, int, const QString&)>& onProgress = {},
                               const VaultLocation::PersonalPaths& personal = {},
                               const std::function<void(bool processing, int files)>& onWork = {},
                               bool deferComicArchives = false,
                               QVariantList* mangaCandidates = nullptr);
    // Deliver a candidate census: dropped if its generation is stale; otherwise
    // emits scanFinished with the confirmation-card model. Does NOT publish — a
    // single root's census must never reach VaultIndex::publish() alone. GUI thread.
    void applyResult(const RawResult& result);
    // Aggregate publish: reconcile identity across EVERY result, assign ids, and
    // publish their union in one transaction. Dropped on a stale generation or if
    // any result is cancelled (no partial publish). Emits indexPublished ONLY on a
    // successful publish. GUI thread; the sync seam the Qt Test drives directly.
    // extraRows (Slice 18): pre-built rows folded into the union; they are NOT
    // reconciled through identity (their ids are assigned by the caller or left
    // empty for idForFile assignment here).
    void applyPublish(const QList<RawResult>& results, quint64 generation,
                      const QList<VaultIndex::FileRow>& extraRows);
    // 2-arg overload (pre-Slice-18 callers): no synthetic rows. Inline forward
    // avoids touching every existing test call site.
    void applyPublish(const QList<RawResult>& results, quint64 generation)
    { applyPublish(results, generation, {}); }
    // Begin a new scan generation (supersedes any in-flight result).
    quint64 nextGeneration() { return ++m_generation; }
    quint64 currentGeneration() const { return m_generation; }

    // Path of a file relative to its subtree ("" for a file directly in the subtree) —
    // shared with VaultWatcher so live-shelf rows match census rows exactly.
    static QString subfolderOf(const QString& subtree, const QString& filePath);
    // Shared with live arrivals: a container can hold different shows. Physical
    // file identity never changes when its derived title group is corrected.
    static bool hasMixedVideoTitles(const QStringList& files);
    static void assignVideoGroup(VaultIndex::FileRow& row, bool loose, bool mixedTitles,
                                 const QStringList& siblings = {});
    // Books are individual titles even when their physical folder is shared.
    static void assignBookGroup(VaultIndex::FileRow& row);
    static QString volumeIdentity(const QString& path);

signals:
    void titleProgressChanged(const QVariantMap& progress);
    void progress(const QString& root, int done, int total, const QString& currentName);
    void scanFinished(const QString& root, const QVariantList& slices, bool cancelled);
    void fileCounts(int processed, int discovered, bool discoveryComplete);
    void scanActivity(const QString& root, int done, int discovered, const QString& phase);
    void publicationFinished(bool published, bool cancelled, bool scannedUserRoot);
    void indexPublished(const QString& root, int itemCount);
    void scanBatchPublished(const QList<VaultIndex::FileRow>& rows);
    void tracedFileReused(const QString& fileId, const QString& groupKey);
    void importCopiesFound(const QString& root, const QStringList& relationships);
    void titlesIndexed(const QStringList& keys, const QString& root);
    void activeTitleChanged(const QVariantMap& title);
    void mangaCandidatesFound(const QString& root, const QVariantList& candidates);

private:
    static RawResult buildRows(RawResult result, QMap<QString, QStringList> groups,
                               const VaultKit::CancellationToken* cancel,
                               const QMap<QString, QString>& kindOverrides,
                               const std::function<void(int, const VaultIndex::FileRow&)>& onRow);
    struct Activity {
        std::atomic<int> rootIndex{0};
        std::atomic<int> discovered{0};
        std::atomic<int> processed{0};
        std::atomic<bool> processing{false};
        QMutex titleLock;
        struct TitleCount { int done = 0; int total = 0; int firstDone = 0; bool discovered = false; QElapsedTimer timer; };
        QHash<QString, TitleCount> titles;
        bool titleDiscoveryComplete = false;
        QVariantMap changedTitles;
        void updateTitle(const QString& key, const TitleCount& title);
        void finishTitleDiscovery();
        void advanceTitles(const QHash<QString, int>& counts, bool completed);
        QString presentedRoot;
        QString sampledKey;
        QString firstSamplePath;
        QElapsedTimer sampleAge;
        QVariantMap titleSample;
        void sampleTitle(const VaultIndex::FileRow& row);
        QMutex folderLock;
        QString folder;
        std::atomic<int> folderTotal{0};
        std::atomic<int> folderDone{0};
        std::atomic<int> chapterFoldersDone{0};
        std::atomic<int> chapterFoldersTotal{0};
    };
    std::shared_ptr<Activity> beginActivity(const QStringList& roots);
    void reportActivity(bool publishing = false);
    QStringList m_activityRoots;
    std::shared_ptr<Activity> m_activity;
    QTimer m_activityTimer;
    QThreadPool m_scanPool;
    VaultIndex* m_index;
    QString m_fileTracePath;
    VaultIdentity* m_identity;
    enum class DeferredApplyKind { None, Result, Publish };
    bool m_scanning = false;
    bool m_applySuspended = false;
    bool m_deferComicArchives = false;
    std::function<void()> m_progressiveApply;
    QStringList m_progressiveRoots;
    DeferredApplyKind m_deferredApplyKind = DeferredApplyKind::None;
    RawResult m_deferredResult;
    QList<RawResult> m_deferredPublishResults;
    quint64 m_deferredPublishGeneration = 0;
    QList<VaultIndex::FileRow> m_deferredPublishExtraRows;
    quint64 m_generation = 0;
    quint64 m_asyncGeneration = 0;
    std::shared_ptr<VaultKit::CancellationToken> m_cancel;
    QList<QPair<QString, QStringList>> m_pending; // buffered scans (never dropped)
};
