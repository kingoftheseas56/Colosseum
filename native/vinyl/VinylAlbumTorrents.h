#pragma once
#include <QSet>
#include "../engine/DownloadQueue.h"
#include <QUuid>

#include <QHash>
#include <QObject>
#include <QVariantList>
#include <QVariantMap>
#include <functional>

class CollectionStore;
class DownloadStore;
class TankorentSearchService;
class TorrentEngine;

// Album discovery and download handoff. The indexers, torrent transport and
// local music library remain owned by their existing services.
class VinylAlbumTorrents final : public QObject {
    Q_OBJECT
    // Live album jobs (downloading + paused; failed rows are not live). Same meaning as
    // Audiobooks.activeCount: the shell folds it into the dock pop and the gold Downloads chip.
    Q_PROPERTY(int activeCount READ activeCount NOTIFY activeCountChanged)
public:
    VinylAlbumTorrents(TankorentSearchService *search, TorrentEngine *engine,
                       DownloadStore *downloads, std::function<bool()> enabled, QObject *parent);

    Q_INVOKABLE QString startSearch(const QString &category, const QString &query);
    Q_INVOKABLE void cancelSearch(const QString &handle);
    Q_INVOKABLE bool downloadAlbum(const QVariantMap &row, const QString &profileScope);
    Q_INVOKABLE QString lastError() const { return m_lastError; }
    int activeCount() const;
    void setProfileScope(const QString &scope, CollectionStore *collection = nullptr);

    // Downloads-page read model (world "vinyl"). Finished albums survive a
    // restart through a small JSON ledger; active ones are resumed from it.
    // Session-only consent. Only verified albums retain their original layout.
    bool setSeedLimit(const QString &id, const QString &scope, double ratio, int seconds);
    QVariantList seedingAlbums() const;
    void reapSeeds();
    void setLedgerPath(const QString &path);
    Q_INVOKABLE QVariantList activeDownloads() const;
    Q_INVOKABLE QVariantList downloadedAlbums();
    Q_INVOKABLE void pauseDownload(const QString &id, const QString &expectedProfileScope);
    Q_INVOKABLE void resumeDownload(const QString &id, const QString &expectedProfileScope);
    Q_INVOKABLE void cancelDownload(const QString &id, const QString &expectedProfileScope);
    Q_INVOKABLE void dismissFailure(const QString &id, const QString &expectedProfileScope);
    Q_INVOKABLE QVariantMap deleteAlbum(const QString &id, const QString &expectedProfileScope,
                                         const QString &expectedFolder = {}, qint64 expectedAddedAt = -1,
                                         bool allowIncomplete = false);
    Q_INVOKABLE QVariantMap dismissMissingAlbum(const QString &id, const QString &expectedProfileScope,
                                                 const QString &expectedFolder, qint64 expectedAddedAt);
    // A finished download is "Downloaded" the moment it lands; whether Vinyl has also filed it in the
    // Library is a separate, durable fact (ledger "imported"). A failed import never changes the
    // download's state: it stays Downloaded and is retried the next time Vinyl opens, or from the
    // completed row's Retry control (canRetry).
    Q_INVOKABLE QVariantList pendingImports(const QString &profileScope) const;
    Q_INVOKABLE void markImported(const QStringList &paths);
    Q_INVOKABLE bool retryImport(const QString &id, const QString &expectedProfileScope);

signals:
    void rowsReady(const QString &handle, const QVariantList &rows);
    void searchFinished(const QString &handle, const QString &error);
    void albumReady(const QString &profileScope, const QStringList &paths);
    void albumFailed(const QString &profileScope, const QString &error);
    void changed();
    void activeCountChanged();
    void downloadedChanged();   // the finished-albums list changed (finish, delete, ledger load)

private:
    bool isCurrentOwner(const QString &scope) const;
    bool forgetLocalAlbumsUnder(const QString &folder);
    void admitAlbum(const QString &id);
    void finishAlbum(const QString &hash);
    void failAlbum(const QString &hash);

    struct SearchState { bool answered = false; bool failed = false; };
    struct AlbumJob {
        DownloadQueue::Ticket admission;
        // A confirmation opened for a previous transfer must not cancel its replacement.
        QString jobToken = QUuid::createUuid().toString(QUuid::WithoutBraces);
        QString folder; QString profileScope;
        QString title; QString artist; QString magnet;
        QString albumEditionId;
        QString state = QStringLiteral("downloading");   // queued | downloading | paused | failed
        QString error;
        qint64 received = 0; qint64 total = 0; int speed = 0;
    };
    struct DoneAlbum {
        QString id; QString folder; QString profileScope; QString title; QString artist;
        QString albumEditionId;
        QStringList paths; qint64 bytes = 0; qint64 addedAt = 0;
        QString cover;
        bool coverRequested = false;
        bool imported = true;   // false from finish until Vinyl has filed it in the Library
    };
    // Every state change goes through here: changed() for the Downloads page and
    // activeCountChanged() only when the live count actually moved.
    void requestCover(DoneAlbum &album);
    void notifyChanged();
    void loadLedger();
    bool saveLedger() const;
    void restoreJobs();
    void onProgress(const QString &hash, float progress, int dlSpeed);
    static bool ownedFolder(const QString &folder);
    TankorentSearchService *m_search;
    TorrentEngine *m_engine;
    DownloadStore *m_downloads;
    std::function<bool()> m_enabled;
    QHash<QString, SearchState> m_searches;
    QHash<QString, QString> m_magnetHashes;
    QHash<QString, AlbumJob> m_jobs;
    QSet<QString> m_seedRequests;
    void releaseSeed(const QString &id);
    QList<DoneAlbum> m_done;
    QString m_ledgerPath;
    QString m_profileScope;
    CollectionStore *m_collection = nullptr;
    QString m_lastError;
    int m_lastActiveCount = 0;
};
