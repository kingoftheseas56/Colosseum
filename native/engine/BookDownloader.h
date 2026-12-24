// BookDownloader.h
//
// The book half of the download-fed backbone: reading is NEVER a live stream.
// A book is downloaded once — its .epub/.pdf lands as a loose file on disk —
// and the reader opens that local file, offline, forever. This ports Tankoban 2's
// HTTP / LibGen path. BookTorrentDownloader owns the distinct torrent transport.
//
// Pipeline (mirrors TB2 BookDownloader + LibGenScraper::resolveDownload):
//   1. resolve: GET the waiting page for <md5> on each LibGen address the
//      Tankorent site file lists, in order, and read its download links
//      (get.php?...key=Y) → the ephemeral direct-file URL(s). The key rotates ~60s, so resolve is
//      done immediately before streaming (fresh key = the safe pattern).
//   2. stream into <dir>/<name>.part in bounded chunks. Fail over on bad mirror
//      responses, and verify the digest and format before publishing the file.
//   3. index: persist {md5 → path, title, bytes, addedAt} to index.json.
//   4. reader calls localBook(md5) → the on-disk file path, or "" (UI then shows
//      "go download it" — it NEVER falls back to streaming).
//
// On-disk layout (under QStandardPaths::AppDataLocation, NOT the purgeable
// CacheLocation the image cache uses):
//   <appdata>/books/<name>.epub ...
//   <appdata>/books/index.json
//
// Threading: pure QNetworkAccessManager + QObject lambdas on the main thread.

#pragma once
#include "../engine/DownloadQueue.h"

#include "DownloadLocation.h"
#include "HttpDownloadRange.h"

#include <QCryptographicHash>
#include <QObject>
#include <QHash>
#include <QList>
#include <QUrl>
#include <QPointer>
#include <QString>
#include <QStringList>
#include <QVariantMap>
#include <functional>
#include <utility>

class QNetworkAccessManager;
class QNetworkReply;
class QFile;

class BookDownloader : public QObject
{
    Q_OBJECT
public:
    // nam is a plain (uncached) NAM owned by the app — book bytes must never be
    // served from the image disk-cache. Mirrors MangaDownloader's dlNam.
    explicit BookDownloader(QNetworkAccessManager* nam, QObject* parent = nullptr);
    ~BookDownloader() override;
    // Where LibGen lives comes from its Tankorent site file, never from this
    // class: `pages` gives the waiting pages for one file id, best address
    // first (empty when LibGen is off or its site file is missing); `links`
    // reads the download links from one waiting page. Process-wide.
    struct Source {
        std::function<QList<QUrl>(const QString& md5)> pages;
        std::function<QStringList(const QByteArray& html, const QUrl& page)> links;
    };
    static void setSource(Source source);
    static const Source &source();
    static QByteArray userAgent();      // some of its mirrors turn a bare Qt away

    void setCoverLookup(std::function<QString(const QString&, const QString&)> lookup) {
        m_coverLookup = std::move(lookup);
    }

    // ---- QML entry points ----

    // Resolve a LibGen md5 to its fresh direct URL, then stream it to disk.
    // Idempotent: an already-downloaded md5 re-emits finished() with its path;
    // an already-active/queued md5 is a no-op. `suggestedName` is the filename
    // to save as (e.g. "Dune.epub"); `title` is stored in the index for display.
    Q_INVOKABLE void downloadBook(const QString& md5,
                                  const QString& suggestedName,
                                  const QString& title = QString(),
                                  double expectedBytes = 0,
                                  const QString& author = QString());

    // The local-read FLIP. Returns the absolute on-disk path of a downloaded
    // book, or "" if it isn't downloaded — the reader shows "go download it" on
    // empty, it NEVER falls back to streaming.
    Q_INVOKABLE QString localBook(const QString& md5) const;

    // True once the book file is on disk.
    Q_INVOKABLE bool isDownloaded(const QString& md5) const;

    // Live status for binding a row's affordance without waiting for a signal:
    // { state:"none"|"resolving"|"downloading"|"queued"|"done", received, total }.
    Q_INVOKABLE QVariantMap statusOf(const QString& md5) const;

    // Bulk views for the Downloads page facade.
    Q_INVOKABLE QVariantList downloadedBooks() const;
    QList<DownloadLocation::Item> managedDownloadItems() const;
    void refreshDownloadPaths();
    void downloadLocationAvailable() { startQueuedDownload(); }
    Q_SIGNAL void downloadPathsChanged();
    Q_INVOKABLE QVariantList activeBookJobs() const;

    // Cancel a resolving / in-flight / queued download (aborts, drops partials).
    Q_INVOKABLE void cancelDownload(const QString& md5);

    // Delete a downloaded book (file + index entry). Emits removed().
    Q_INVOKABLE QVariantMap deleteBook(const QString& md5);
    QVariantMap dismissMissingBook(const QString &md5, const QString &expectedPath, qint64 expectedAddedAt);
    Q_INVOKABLE QVariantMap removeIncompleteDownloads();

    // Dev smoke (env COLOSSEUM_BOOK_DLTEST=<md5>): resolve + download a book,
    // logging the resolved URL(s) + final path. Proves the whole pipeline
    // headlessly, without driving the GUI. Mirrors MangaDownloader::selfTest.
    void selfTest(const QString& md5);

signals:
    void resolving(const QString& md5);
    void progress(const QString& md5, double received, double total);
    void finished(const QString& md5, const QString& filePath);
    void failed(const QString& md5, const QString& reason);
    void removed(const QString& md5);

private:
    // ── resolve (ads.php → get.php urls) ──
    void onResolveFinished(QNetworkReply* reply);

    // ── HTTP streaming download (ported from TB2 BookDownloader, HTTP path) ──
    struct InFlight {
        DownloadQueue::Ticket admission;
        HttpDownloadRange::Attempt transfer;
        QString     md5;
        QString     title;
        QList<QUrl> pages;         // waiting pages still to try, one per LibGen address
        QStringList urls;          // remaining URLs to try (front = current)
        int         urlIdx = 0;
        quint64     generation = 0; // distinguishes cancelled/recreated jobs
        QString     lastFailure;
        int         attempt = 0;   // retry attempt for the current URL (0-based)
        QString     suggestedName;
        QString     coverUrl;
        qint64      expectedBytes = 0;

        QPointer<QNetworkReply> reply;
        QFile*      file = nullptr;
        QString     partPath;
        QString     finalPath;

        bool        headersChecked = false;
        qint64      lastProgressEmit = 0;
        qint64      lastProgressBytes = 0;
        qint64      receivedBytes = 0;
    };

    void startResolution(InFlight job);
    void requestPage(InFlight job);
    void startDownload(InFlight job, const QStringList& urls);
    void startAttempt(InFlight& f);
    void issueAttempt(InFlight& f);
    void watchReply(InFlight& f, QNetworkReply *reply);
    void startQueuedDownload();
    void onReadyRead();
    bool drainReply(InFlight& f, bool finished);
    void onFinished();
    void onProgressFromReply(qint64 received, qint64 total);
    void retryOrFailover(InFlight& f, const QString& reason);
    void startNextUrlOrFail(InFlight& f);
    void failAndCleanup(InFlight& f, const QString& reason);
    void cancelAndCleanup(InFlight& f);
    void finalizeSuccess(InFlight& f);
    void closeAndDeletePart(InFlight& f);
    bool pickTargetFilename(InFlight& f);
    QString availablePrivatePath(const QString& name) const;

    bool isActive(const QString& md5) const;

    // ── disk + index ──
    QString baseDir() const;                 // <appdata>/books
    void loadIndex();
    bool saveIndex() const;
    bool writeEntry(const InFlight& f);

    struct Entry {
        QString path;
        QString title;
        QString author;    // optional; enables author clustering on the Downloads page
        QString coverUrl;
        qint64  bytes = 0;
        qint64  addedAt = 0;
    };

    std::function<QString(const QString&, const QString&)> m_coverLookup;
    QHash<QString, QString> m_pendingAuthor;   // md5 -> author, applied at writeEntry

    QNetworkAccessManager* m_nam = nullptr;
    QHash<QNetworkReply*, InFlight> m_resolving;   // ads.php fetches in flight
    quint64         m_nextGeneration = 0;
    InFlight*       m_active = nullptr;
    QCryptographicHash m_digest{QCryptographicHash::Md5};
    QList<InFlight> m_queue; // acquisition metadata only; resolve when the pipeline is free
    QHash<QString, Entry> m_index;                   // md5 → downloaded entry
};
