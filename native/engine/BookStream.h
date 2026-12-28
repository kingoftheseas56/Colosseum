// Opens a book without downloading it to keep.
//
// The reader needs the whole file, but a book is small: it is fetched from LibGen, or picked out of its
// torrent by Colosseum's stream engine, into a cache folder that Downloads never lists. A copy is always
// at the same path, named by its edition (LibGen md5 or torrent hash), so a place in it is still good
// after the cache let go of the file and it was fetched again. A torrent can hold many books, so there
// the title is part of the name. One book at a time. GUI thread only.
//
// Nothing outside can tell how fast a copy will come: LibGen's speed changes with every connection, and a
// torrent's seeders are a hint. So a race fetches several copies of one book at once, and after a few
// seconds only the two that will be whole first go on. What they fetched while being measured counts.
#pragma once

#include <QElapsedTimer>
#include <QList>
#include <QObject>
#include <QStringList>
#include <QTimer>
#include <QUrl>
#include <QVariantMap>

class QNetworkAccessManager;
class QNetworkReply;
class StreamServer;

class BookStream : public QObject {
    Q_OBJECT
public:
    BookStream(StreamServer *stream, QNetworkAccessManager *net, const QString &root, QObject *parent = nullptr);
    ~BookStream() override;

    // Answers with finished() or failed(). `format` is LibGen's; a torrent's file says its own.
    Q_INVOKABLE void open(const QString &edition, const QString &format, const QString &title, const QString &author,
                          const QStringList &trackers = {}, bool epubOnly = false);
    // The first whole one of these copies: [{id, format, trackers}]. The race goes by the first one's id; finished()
    // names the winner.
    Q_INVOKABLE void race(const QVariantList &copies, const QString &title, const QString &author,
                          bool epubOnly = false, bool awaitingCopies = false);
    // The other catalogue has settled. Add its copies without restarting the one already arriving.
    Q_INVOKABLE void finishLookup(const QString &edition, const QVariantList &copies);
    Q_INVOKABLE void cancel(const QString &edition);
    // The copy in the cache, or "".
    Q_INVOKABLE QString localBook(const QString &edition, const QString &title, bool epubOnly = false) const;
    // Whether this path is where that edition is kept, even when the file is gone.
    Q_INVOKABLE bool owns(const QString &edition, const QString &path) const;

signals:
    void progress(const QString &edition, double received, double total);
    void finished(const QString &edition, const QString &path, const QString &title, const QString &language);      // what the file says of itself
    void failed(const QString &edition, const QString &reason);

private:
    void ask();                                  // the torrent for its files
    void choose(const QVariantList &files);
    void askPages();                             // LibGen: every address at once, for its links
    void nextLink();
    void fetch(const QUrl &url);
    void landed(QNetworkReply *reply);
    void missed(QNetworkReply *reply, const QString &reason, bool again = true);   // this try; there may be another
    void fail(const QString &reason);
    void stop();
    void prune() const;
    void judge();                                // which copies go on
    void addCopies(const QVariantList &copies);
    void drop(BookStream *copy);
    double secondsLeft() const;                  // until this copy is whole; below 0 while nobody can say
    void forget(QNetworkReply *reply);
    static QString nameOf(const QString &edition, const QString &title);
    bool torrent() const { return m_edition.size() == 40; }

    StreamServer *m_stream;
    QNetworkAccessManager *m_net;
    QString m_root;
    QTimer m_next, m_patience;                   // patience: since something last arrived
    QString m_edition, m_format, m_title, m_author, m_token;
    QStringList m_trackers;
    bool m_epubOnly = false;                    // Read Along needs reflowable EPUB text
    QList<QNetworkReply *> m_pages;              // still to answer
    QStringList m_links;
    QList<QNetworkReply *> m_tries;              // each owns the file it fills; the first whole book wins
    int m_index = -1;
    int m_round = 0;                             // how often LibGen was asked
    bool m_again = false;                        // this round met an error that may be gone next time
    qint64 m_arrived = 0, m_most = 0;            // bytes since the last look, and of the try furthest along
    QElapsedTimer m_told;
    int m_atOnce = 3;                            // connections for one LibGen copy
    QElapsedTimer m_since;                       // since the furthest try's first bytes
    qint64 m_start = 0, m_total = 0;             // those first bytes, and the whole file
    QList<BookStream *> m_racers;                // the copies of a race, each a stream of its own
    bool m_awaitingCopies = false;
    QString m_lastFailure;
    QTimer m_judge;
    double m_ahead = 0;                          // the share of the book last told
    quint64 m_run = 0;
};
