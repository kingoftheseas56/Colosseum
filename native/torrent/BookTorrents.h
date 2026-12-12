#pragma once
#include "TorrentResult.h"
#include "engine/DownloadLocation.h"
#include <QObject>
#include <QList>
#include <QString>
#include <QVariantList>
#include <QVariantMap>
#include <functional>
#include <utility>

class QNetworkAccessManager;
class TorrentEngine;
class TankorentSearchService;
class BookTorrentDownloader;

// One QML-facing object (`BookTorrents`) composing search + rank + download.
// A single app-lifetime instance serves every book page; opening book B supersedes
// book A's in-flight search (cancelSearch + handle guard), so results never cross pages.
class BookTorrents : public QObject {
    Q_OBJECT
public:
    // searchNam: pinned, UA-stamped, UNCACHED CachingNam for indexer HTTP.
    // engine: the imported libtorrent TorrentEngine that carries the download bytes.
    BookTorrents(QNetworkAccessManager* searchNam, TorrentEngine* engine, QObject* parent = nullptr);

    void setCoverLookup(std::function<QString(const QString&, const QString&)> lookup) {
        m_coverLookup = std::move(lookup);
    }
    Q_INVOKABLE void search(const QString& title, const QString& author);
    Q_INVOKABLE void download(const QString& infoHash, const QString& title, const QString& author);
    Q_INVOKABLE void deleteDownload(const QString& infoHash);   // remove the copy + files (one-per-book replace)
    Q_INVOKABLE bool    isDownloaded(const QString& infoHash) const;
    Q_INVOKABLE QString localFile(const QString& infoHash) const;
    Q_INVOKABLE QVariantMap statusOf(const QString& infoHash) const;
    Q_INVOKABLE QVariantList downloadedBooks() const;
    Q_INVOKABLE QVariantList activeBookJobs() const;
    Q_INVOKABLE void cancelDownload(const QString &infoHash);
    Q_INVOKABLE QVariantMap removeCompletedBook(const QString &infoHash);
    Q_INVOKABLE QVariantMap dismissMissingBook(const QString &infoHash, const QString &expectedPath,
                                             qint64 expectedAddedAt);
    bool busy() const;
    QList<DownloadLocation::Item> managedDownloadItems() const;
    void refreshDownloadPaths();
    void downloadLocationAvailable();

signals:
    void resultsReady(const QVariantList& rankedRows);
    void searchFinished();
    void resolving(const QString& infoHash);
    void progress(const QString& infoHash, double received, double total);
    void finished(const QString& infoHash, const QString& path);
    void failed(const QString& infoHash, const QString& reason);
    void removed(const QString& infoHash);

private slots:
    void onIndexerResults(const QString& handle, const QList<TorrentResult>& r);
    void onSearchDone(const QString& handle);

private:
    TankorentSearchService* m_search;
    BookTorrentDownloader*  m_dl;
    QString m_handle, m_title, m_author;
    std::function<QString(const QString&, const QString&)> m_coverLookup;
    QList<TorrentResult> m_accum;   // accumulator for the ACTIVE handle; reset per search — no heap, no lambda capture
};
