#pragma once
#include <QObject>
#include <QVariantMap>

class LocalDownloads;
class MangaDownloader;
class BookDownloader;
class BookTorrents;
class ComicDownloader;
class AudiobookDownloader;
class DownloadStore;
class VinylAlbumTorrents;
class TorrentEngine;

// One presentation boundary, no second library. Each owner validates and
// performs its own mutations. Re-resolve keys for every operation, including
// bulk actions where the previous command can have retired a whole group.
class DownloadPanel final : public QObject {
    Q_OBJECT
public:
    DownloadPanel(LocalDownloads *, MangaDownloader *, BookDownloader *, BookTorrents *,
                  ComicDownloader *, AudiobookDownloader *, DownloadStore *, VinylAlbumTorrents *,
                  TorrentEngine *, QObject *parent);
    void setScope(const QString &scope);
    Q_INVOKABLE QVariantList jobs() const;
    Q_INVOKABLE QVariantList activity() const;
    Q_INVOKABLE QVariantMap inspect(const QString &key) const;
    Q_INVOKABLE QVariantList apply(const QStringList &keys, const QString &action,
                                   const QVariantMap &options = {});
    Q_INVOKABLE QVariantMap policy() const;
    Q_INVOKABLE bool setPolicy(const QVariantMap &options);
signals:
    void changed();
private:
    void replay(const QString &key);
    void tick();
    bool dispatch(const QVariantMap &row, const QString &action, const QVariantMap &options);
    QVariantMap find(const QString &key) const;

    LocalDownloads *local;
    MangaDownloader *chapters;
    BookDownloader *books;
    BookTorrents *editions;
    ComicDownloader *comics;
    AudiobookDownloader *audio;
    DownloadStore *media;
    VinylAlbumTorrents *albums;
    TorrentEngine *engine;
    QString scope;
    QVariantMap limits;
    int lastUpload = -1;
    bool alternate = false;
};
