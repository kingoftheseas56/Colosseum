// Reads a manga volume out of a torrent page by page, before (and without) downloading it.
//
// Colosseum's stream engine answers any byte range of any file in a torrent. A .cbz lists its pages at
// its end: fetch that list, then each page's own range, starting where the reader is. Every page that
// arrives is unpacked, checked and written as a loose picture, which any page reader can open.
//
// A page store like TankobanVolumes (localPages), for one volume at a time. The last two volumes keep
// their pages on disk; every volume keeps the name of its torrent, so Continue does not ask again.
// GUI thread only, but for the unpacking.
#pragma once

#include <QHash>
#include <QList>
#include <QNetworkAccessManager>
#include <QObject>
#include <QSet>
#include <QThreadPool>
#include <QTimer>
#include <QVariantList>

class QNetworkReply;
class StreamServer;

namespace MangaTankoban {

class MangaVolumeStream : public QObject {
    Q_OBJECT
public:
    MangaVolumeStream(StreamServer *stream, const QString &root, QObject *parent = nullptr);
    ~MangaVolumeStream() override;

    // Answers with listed(), then arrived() for each page; or failed(), when this volume has to be
    // downloaded whole. `release` is the torrent's title, which helps to pick the volume's file.
    Q_INVOKABLE void open(const QString &volumeId, const QString &number, const QString &infoHash,
                          const QString &release = {});
    Q_INVOKABLE void close(const QString &volumeId);
    // The torrent a volume was last read from, or "".
    Q_INVOKABLE QString source(const QString &volumeId) const;
    // Whether the torrent being read has this volume too.
    Q_INVOKABLE bool holds(const QString &number) const;
    Q_INVOKABLE void setFocus(int page);
    // { index, url, pending } per page; empty until the list is here.
    Q_INVOKABLE QVariantList localPages(const QString &volumeId) const;

signals:
    void listed(const QString &volumeId);
    void arrived(const QString &volumeId, int page);
    void failed(const QString &volumeId, const QString &reason);

private:
    struct Page { QString entry, file; qint64 begin = 0, length = 0; bool here = false; int misses = 0; };

    void ask();                                        // for the torrent's files
    void choose(const QVariantList &files);
    void readList(qint64 from);
    void next();
    void unpack(int page, const QByteArray &bytes);
    void stop();
    void fail(const QString &reason);
    QNetworkReply *fetch(qint64 from, qint64 length);
    QString folder(const QString &volumeId) const;
    QString pick(const QString &number, int *index, qint64 *size) const;   // "" or why not

    StreamServer *m_stream;
    QString m_root;
    QNetworkAccessManager m_net;
    QThreadPool m_worker;
    QTimer m_retry, m_patience;

    QString m_volume, m_number, m_hash, m_release, m_token;
    QVariantList m_files;                              // of m_hash
    int m_file = -1;
    qint64 m_size = 0, m_listAt = 0;
    QByteArray m_list;                                 // the archive from m_listAt to its end
    QList<Page> m_pages;
    QHash<int, QNetworkReply *> m_coming;
    QSet<int> m_unpacking;
    QNetworkReply *m_listing = nullptr;
    int m_focus = 0;
    quint64 m_run = 0;                                 // late answers from an earlier volume are dropped
};

} // namespace MangaTankoban
