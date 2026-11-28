#pragma once

#include <QHash>
#include <QObject>
#include <QVariantList>
#include <QVariantMap>
#include <functional>

class DownloadStore;
class TankorentSearchService;
class TorrentEngine;

// Album discovery and download handoff. The indexers, torrent transport and
// local music library remain owned by their existing services.
class VinylAlbumTorrents final : public QObject {
    Q_OBJECT
public:
    VinylAlbumTorrents(TankorentSearchService *search, TorrentEngine *engine,
                       DownloadStore *downloads, std::function<bool()> enabled, QObject *parent);

    Q_INVOKABLE QString startSearch(const QString &category, const QString &query);
    Q_INVOKABLE void cancelSearch(const QString &handle);
    Q_INVOKABLE bool downloadAlbum(const QVariantMap &row, const QString &profileScope);

signals:
    void rowsReady(const QString &handle, const QVariantList &rows);
    void searchFinished(const QString &handle, const QString &error);
    void albumReady(const QString &profileScope, const QStringList &paths);
    void albumFailed(const QString &profileScope, const QString &error);

private:
    void finishAlbum(const QString &hash);
    void failAlbum(const QString &hash);

    struct SearchState { bool answered = false; bool failed = false; };
    struct AlbumJob { QString folder; QString profileScope; };
    TankorentSearchService *m_search;
    TorrentEngine *m_engine;
    DownloadStore *m_downloads;
    std::function<bool()> m_enabled;
    QHash<QString, SearchState> m_searches;
    QHash<QString, QString> m_magnetHashes;
    QHash<QString, AlbumJob> m_jobs;
};
