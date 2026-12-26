// Plays an audiobook straight out of its torrent, without downloading it first.
//
// Colosseum's stream engine answers any byte range of any file in a torrent, so a streamed book is a
// list of addresses where a downloaded one is a list of files: the same audio files, in the same order.
// This service finds that list and remembers which torrent each recording came from, so that Listen and
// Read Along can open it again another day. One book is connected at a time. GUI thread only.
#pragma once

#include <functional>
#include <QHash>
#include <QObject>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

class StreamServer;

class AudiobookStream : public QObject {
    Q_OBJECT
    Q_PROPERTY(int revision READ revision NOTIFY changed)      // of what is remembered
public:
    AudiobookStream(StreamServer *stream, const QString &store, QObject *parent = nullptr);

    int revision() const { return m_revision; }
    // Remembers where a recording can be played from. `request` is what the download takes too.
    Q_INVOKABLE bool remember(const QVariantMap &request);
    Q_INVOKABLE bool rememberYoutube(const QVariantMap &request, const QString &url);
    void youtubeResolved(int requestId, const QVariantMap &result);
    std::function<int(const QString &)> resolveYoutube;
    Q_INVOKABLE void forget(const QString &recordingKey);
    Q_INVOKABLE bool has(const QString &recordingKey) const { return m_known.contains(recordingKey); }
    Q_INVOKABLE QVariantMap entry(const QString &recordingKey) const { return m_known.value(recordingKey); }
    // Newest first.
    Q_INVOKABLE QVariantList recordingsForWork(const QString &pairKey) const;

    // Answers with ready() or failed().
    Q_INVOKABLE void open(const QString &recordingKey);
    Q_INVOKABLE void close(const QString &recordingKey);
    // Addresses in playing order; empty until ready().
    Q_INVOKABLE QStringList files(const QString &recordingKey) const;
    // The same files' names; known from the first time on.
    Q_INVOKABLE QStringList names(const QString &recordingKey) const;
    // For Read Along's pairing, which hears several recordings at once: answers with found(), without
    // remembering or opening anything. No files means that nobody shares it right now. `names` are the
    // files' own paths in the torrent.
    Q_INVOKABLE void find(const QVariantMap &request);
    Q_INVOKABLE void stopFinding();
    // Which file is playing: the engine then fetches the next one behind it.
    Q_INVOKABLE void playing(const QString &recordingKey, int index);

    struct File { int index = 0; QString path; };
    static QList<File> audioFiles(const QVariantList &manifest);

signals:
    void changed();
    void ready(const QString &recordingKey);
    void failed(const QString &recordingKey, const QString &reason);
    void found(const QString &recordingKey, const QStringList &files, const QStringList &names);

private:
    QStringList addresses(const QString &hash, const QList<File> &files) const;
    void ask();
    void choose(const QVariantList &manifest);
    void fail(const QString &reason);
    void save();
    void keep(const QString &key, QVariantMap row);

    StreamServer *m_stream;
    QString m_store;
    int m_youtubeRequest = -1;
    QString m_pendingVideo, m_pendingUrl, m_playingUrl;
    QHash<QString, QVariantMap> m_known;
    QHash<QString, QString> m_finding;       // request → recording
    int m_revision = 0;
    QTimer m_retry, m_patience;
    QString m_key, m_hash, m_token;
    QList<File> m_files;
    quint64 m_run = 0;
};
