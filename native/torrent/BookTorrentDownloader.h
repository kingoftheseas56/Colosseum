// BookTorrentDownloader.h
//
// Engine-direct transport (Phase 2): pulls the SINGLE best ebook file
// (BookTorrentFilePicker) through the imported libtorrent TorrentEngine —
// addMagnet -> metadataReady -> setFilePriorities -> torrentFinished -> finalize
// from disk. Keys everything by infoHash; concurrent (QHash of jobs, each its own Job).
//
// On-disk: <appdata>/books-torrent/<infoHash>/<torrent-relative path> + .../index.json
// (by infoHash). Multi-file packs keep their torrent-relative subfolders under the hash dir.
#pragma once
#include "../engine/DownloadQueue.h"

#include "engine/DownloadLocation.h"

#include <QObject>
#include <QHash>
#include <QJsonArray>
#include <QSet>
#include <QString>
#include <QVariantMap>

class TorrentEngine;

class BookTorrentDownloader : public QObject {
    Q_OBJECT
public:
    BookTorrentDownloader(TorrentEngine* engine, QObject* parent = nullptr);
    ~BookTorrentDownloader() override;

    Q_INVOKABLE void download(const QString& infoHash, const QString& title, const QString& author,
                              const QString& coverUrl = {});
    Q_INVOKABLE QString localFile(const QString& infoHash) const;   // path or ""
    Q_INVOKABLE bool    isDownloaded(const QString& infoHash) const;
    Q_INVOKABLE QVariantMap statusOf(const QString& infoHash) const; // {state,received,total}
    Q_INVOKABLE void cancelDownload(const QString& infoHash);
    Q_INVOKABLE void deleteDownload(const QString& infoHash);   // remove the copy and its files
    bool busy() const { return !m_active.isEmpty() || !m_deleting.isEmpty(); }
    QList<DownloadLocation::Item> managedDownloadItems() const;
    void refreshDownloadPaths();
    void downloadLocationAvailable();
    QVariantList downloadedBooks() const;
    QVariantList activeBookJobs() const;
    QVariantMap removeCompletedBook(const QString &infoHash);
    QVariantMap dismissMissingBook(const QString &infoHash, const QString &expectedPath, qint64 expectedAddedAt);

    void selfTest(const QString& infoHash, const QString& title); // COLOSSEUM_TORRENT_DLTEST

signals:
    void resolving(const QString& infoHash);
    void progress(const QString& infoHash, double received, double total);
    void finished(const QString& infoHash, const QString& path);
    void failed(const QString& infoHash, const QString& reason);
    void removed(const QString& infoHash);

private:
    struct Job {
        DownloadQueue::Ticket admission;
        QString infoHash, title, author, coverUrl;
        int     pickedIdx = -1;
        QString fileName;              // torrent-relative path from metadata (forward-slashed)
        QString settlementToken;
        QString destinationPath;
        bool released = false;
        bool copying = false;
        qint64  totalBytes = 0, received = 0;
        qint64  lastProgressEmit = 0;
        bool    picked = false;        // metadata resolved + priorities set
        bool    earlyFinishSeen = false; // a finish before the picked file existed
        int     diskChecks = 0;         // looks at a finished file still being written
    };

    struct DeferredDownload {
        QString title;
        QString author, coverUrl;
    };

    // engine handlers (TorrentEngine's addMagnet -> metadataReady -> progress/finished/error)
    void onMetadataReady(const QString& infoHash, const QString& name, qint64 totalSize, const QJsonArray& files);
    void onEngineProgress(const QString& infoHash, float progress, int dl, int ul, int peers, int seeds);
    void onEngineFinished(const QString& infoHash);
    void onEngineFailed(const QString& infoHash, const QString& message);
    void startPayload(Job *job);
    void applyMetadata(Job* job, const QJsonArray& files);   // pick+priorities+record (signal or synthesize)
    void finalizeJob(Job* job);
    void publishReleasedJob(Job* job);
    void indexFinishedJob(Job* job, const QString &path);
    void failJob(Job* job, const QString& reason);
    Job* jobForHash(const QString& infoHash) const;
    bool alive(Job* job) const;          // job is still the active entry for its hash
    // disk + index
    QString baseDir() const;
    QString dirFor(const QString& infoHash) const;
    void loadIndex();
    bool saveIndex() const;

    struct Entry { QString path, title, author; qint64 bytes = 0, addedAt = 0; QString coverUrl; };

    TorrentEngine* m_engine = nullptr;
    QHash<QString, Job*> m_active;       // infoHash(lowercased) -> job
    QHash<QString, Entry> m_index;       // infoHash(lowercased) -> entry
    QSet<QString> m_deleting;             // hash directories being removed off-thread
    QHash<QString, DeferredDownload> m_deferredDownloads; // latest request during deletion
};
