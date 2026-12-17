#pragma once

// LocalDownloads — the unified read-model behind the Downloads page.
// Normalizes all five download backbones (MangaDownloader, BookDownloader,
// ComicDownloader, player DownloadStore, and MangaTankobanService's volume
// lane) into one world → series → item shape so QML only renders. It owns NO
// files and NO network: every action routes to the owning backend. Progress
// (resume) is deliberately NOT consulted here — downloads answer "what exists
// locally", not "where do I resume".
// Design: chatgpt_requests/20260629-171426-…-plan-review/response.md (ratified),
// layout ratified 2026-07-04 (agents/colosseum-downloads-mock.html).
// 2026-07-16: Tankoban volume mode composed in — the page predated volume mode
// and silently omitted every volume it ingested (Hemanth eyes-on).

#include <QObject>
#include <QHash>
#include <QVariantList>
#include <QVariantMap>

class MangaDownloader;
class BookDownloader;
class ComicDownloader;
class DownloadStore;
class MangaTankobanService;
class DownloadIntentStore;
class QTimer;

class LocalDownloads : public QObject {
    Q_OBJECT
    Q_PROPERTY(int downloadLimitKiB READ downloadLimitKiB WRITE setDownloadLimitKiB NOTIFY downloadLimitChanged)
    Q_PROPERTY(int revision READ revision NOTIFY changed)
    Q_PROPERTY(QVariantMap totals READ totals NOTIFY changed)
    Q_PROPERTY(QObject *location READ location NOTIFY changed)

public:
    LocalDownloads(MangaDownloader *manga, BookDownloader *books,
                   ComicDownloader *comics, DownloadStore *videos,
                   MangaTankobanService *volumes = nullptr,
                   QObject *parent = nullptr);

    // Focused test seam: a QObject exposing Q_INVOKABLE activeVolumeJobs() and
    // failed(QString, QString) can drive the same retention path without
    // constructing the volume network/torrent pipeline. Production callers use
    // the typed MangaTankobanService overload above.
    LocalDownloads(MangaDownloader *manga, BookDownloader *books,
                   ComicDownloader *comics, DownloadStore *videos,
                   QObject *volumeSource, QObject *parent = nullptr);

    int revision() const { return m_revision; }
    QVariantMap totals() const;
    QObject *location() const { return m_location; }
    void setLocation(QObject *location) { m_location = location; emit changed(); }
    void setBookTorrentSource(QObject *source) { m_bookTorrents = source; }
    void refreshLocation() { armRevision(); }

    // worlds: "tankoban" | "biblio" | "theatre"
    Q_INVOKABLE QVariantList series(const QString &world) const;
    Q_INVOKABLE QVariantMap readingArtwork(const QString &kind) const;
    Q_INVOKABLE QVariantList items(const QString &world, const QString &seriesKey) const;
    int downloadLimitKiB() const;
    void setDownloadLimitKiB(int value);
    Q_INVOKABLE QVariantList transferQueue() const;
    Q_INVOKABLE int transferLimit() const;
    Q_INVOKABLE void setTransferLimit(int limit);
    Q_INVOKABLE bool queueSuspended() const;
    Q_INVOKABLE void suspendQueue(bool suspended);
    Q_INVOKABLE bool prioritizeTransfer(const QString &key);
    Q_INVOKABLE bool holdTransfer(const QString &key, bool held);
    Q_INVOKABLE QVariantList activeJobs() const;    // cross-world, for the Now-Arriving strip
    Q_INVOKABLE QVariantList portableDownloadIntents() const;
    Q_INVOKABLE QVariantList availableElsewhere() const;
    Q_INVOKABLE QVariantMap redownload(const QVariantMap &item);
    void setDownloadIntentStore(DownloadIntentStore *store);

    Q_INVOKABLE bool cancel(const QString &world, const QString &id);
    Q_INVOKABLE QVariantMap remove(const QString &world, const QString &id);
    Q_INVOKABLE QVariantMap dismissMissing(const QString &world, const QString &itemKind,
                                         const QString &id, const QString &expectedPath, qint64 expectedAddedAt);
    Q_INVOKABLE QVariantMap removeIncompleteDownloads();
    Q_INVOKABLE void retry(const QString &world, const QString &id);   // theatre only in v1
    Q_INVOKABLE void pause(const QString &world, const QString &id);    // theatre only in v1
    Q_INVOKABLE void resume(const QString &world, const QString &id);   // theatre only in v1
    Q_INVOKABLE void dismissFailure(const QString &world, const QString &id);

signals:
    void downloadLimitChanged();
    void changed();

private slots:
    void onTestVolumeFailed(const QString &id, const QString &reason);

private:
    void setWaitingHeld(const QString &world, const QString &id, bool held);
    void initialize();
    void armRevision();
    void bump();
    QVariantList tankobanItems() const;   // manga chapters + western issues, one lane
    QVariantList biblioItems() const;
    QVariantList theatreItems() const;
    QVariantList itemsForWorld(const QString &world) const;
    void rememberFailure(const QString &world, const QString &id, const QString &reason);
    void clearFailure(const QString &world, const QString &id);
    static QString failureKey(const QString &world, const QString &id);

    MangaDownloader *m_manga = nullptr;
    BookDownloader *m_books = nullptr;
    ComicDownloader *m_comics = nullptr;
    DownloadStore *m_videos = nullptr;
    MangaTankobanService *m_volumes = nullptr;   // Tankoban volume mode
    QObject *m_volumeSource = nullptr;           // test-only fake volume owner
    DownloadIntentStore *m_downloadIntents = nullptr;
    QObject *m_location = nullptr;
    QObject *m_bookTorrents = nullptr;
    QTimer *m_coalesce = nullptr;
    QHash<QString, QVariantMap> m_failures;
    int m_revision = 0;
};
