// StreamServer — turns a torrent (infoHash + fileIdx) into a localhost HTTP URL mpv can play.
//
// It runs Colosseum's own engine (native/streamengine, `colosseum-stream`) as a child
// process. The engine serves http://127.0.0.1:<port>/<infoHash>/<fileIdx> and we surface
// that URL to QML.
//
// Lifecycle: started by warmUp() or the first play() call, killed on app exit.
//
// QML contract (exposed as the context property `Stream`):
//   Stream.play(infoHash, fileIdx)      -> eventually emits streamReady(url, infoHash, fileIdx)
//   Stream.ready                         -> bool, true once the runtime's port is known
//   onStreamReady(url, infoHash, idx)    -> hand `url` to MpvItem.loadFile(url)
//   onStreamError(message)               -> show the message; playback won't start
#ifndef COLOSSEUM_STREAMSERVER_H
#define COLOSSEUM_STREAMSERVER_H

#include <QByteArray>
#include <QList>
#include <QObject>
#include <QString>
#include <QVariantMap>
#include <QHash>
#include <QPointer>

// The Android facade shape (backend member + Android declarations) is active
// on Android, and also on a host build that defines
// COLOSSEUM_ANDROID_NUVIO_BACKEND purely to compile the facade translation
// unit in focused tests. That host shape is compile/behavior coverage only;
// desktop production never defines the macro.
#if defined(Q_OS_ANDROID) || defined(COLOSSEUM_ANDROID_NUVIO_BACKEND)
#include <functional>
#include <memory>
namespace Colosseum::Nuvio { class NuvioStreamBackend; }
#endif

class QProcess;
class QNetworkAccessManager;
class QTimer;
class QFileSystemWatcher;
class QNetworkReply;

class StreamServer : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool ready READ ready NOTIFY readyChanged)
    Q_PROPERTY(bool starting READ starting NOTIFY startingChanged)
    Q_PROPERTY(bool engineUnavailable READ engineUnavailable NOTIFY engineUnavailableChanged)
public:
    explicit StreamServer(QObject *parent = nullptr);
#if !defined(Q_OS_ANDROID) && !defined(COLOSSEUM_ANDROID_NUVIO_BACKEND)
    // Tests: use the engine already listening on this port instead of launching one.
    StreamServer(quint16 servicePort, QObject *parent);
    // Available only while delivering streamReady for this exact video.
    Q_INVOKABLE QVariantList bundledSubtitles(const QString &videoUrl) const;
#endif
    ~StreamServer() override;

#if defined(Q_OS_ANDROID) || defined(COLOSSEUM_ANDROID_NUVIO_BACKEND)
    // Android: ready/starting delegate to the opt-in Nuvio backend (see
    // streamserver_android.cpp); the desktop inline accessors below stay the
    // single source of truth for the runtime-child implementation.
    bool ready() const;
    bool starting() const;
    // PlatformRuntime lifecycle gate: the backend quiesces in the background
    // and reconstructs fresh engine state on the next explicit demand.
    void setForeground(bool foreground);
    void setBackgroundDownloadsActive(bool active);
    void stopFetchDemand();
    // The live application foreground state. QML handlers of the same
    // lifecycle signal run before the C++ setForeground() slot, so a demand
    // issued from them syncs the backend first instead of being fenced.
    void setForegroundProbe(std::function<bool()> probe);
#else
    bool ready() const { return m_port > 0; }
    bool starting() const { return m_starting; }
#endif
    bool engineUnavailable() const { return m_engineUnavailable; }

    // Start the stream (spawning the runtime if needed) and emit streamReady when the
    // torrent is registered and a playable URL exists.
    Q_INVOKABLE void play(const QString &infoHash, int fileIdx);

    // Same warm-up, but for background DOWNLOADS: emits fetchReady instead of
    // streamReady, so the kept-alive player page never hijacks a download's url
    // into mpv. (PlayerPage.qml loads EVERY streamReady it hears.)
    Q_INVOKABLE void prefetch(const QString &infoHash, int fileIdx);
#ifdef Q_OS_ANDROID
    Q_INVOKABLE void warmSource(const QString &infoHash, int fileIdx);
#elif !defined(COLOSSEUM_ANDROID_NUVIO_BACKEND)
    // Desktop best-effort warm-up: registers the torrent and fetches the opening 8 MB
    // silently without emitting streamReady, fetchReady, or streamError.
    Q_INVOKABLE void warmSource(const QString &infoHash, int fileIdx);
    Q_INVOKABLE void cancelWarmSource();
#endif

    // Independent consumers admit an exact manifest/file without publishing the
    // legacy global streamReady/fetchReady events. A token owns its manifest.
#if !defined(Q_OS_ANDROID) && !defined(COLOSSEUM_ANDROID_NUVIO_BACKEND)
    virtual void requestManifest(const QString &token, const QString &infoHash);
    virtual void requestMagnetManifest(const QString &token, const QString &infoHash, const QString &magnet);
    virtual void requestFile(const QString &token, const QString &infoHash, int fileIdx);
    // Like requestFile, but the reply waits until the file's opening is here, and the rest keeps
    // arriving behind whatever is playing. One file at a time: preparing another lets the last one go.
    virtual void prepareFile(const QString &token, const QString &infoHash, int fileIdx);
    virtual void cancelRequest(const QString &token);
    void queueFiles(const QString &infoHash, const QList<int> &files, bool audiobook = false);
#endif

    // Bring the engine up BEFORE anything is played. It used to spawn lazily on the first play(), so
    // every session paid a cold start at the worst possible moment -- the instant Play was pressed. A
    // cold server has an empty DHT and no tracker answers, so it must bootstrap, announce, handshake
    // and wait to be unchoked before one byte of video arrives; a warm one has already paid all of it.
    // That is why the SAME years-old torrent with a constant ~100 seeders loaded in a split second
    // sometimes and took minutes other times: with 100 full seeders piece availability is never the
    // constraint -- being CONNECTED is. (The seed count is a tracker scrape: it says those peers
    // exist, not that we have reached them.) Idempotent. (2026-07-30, Theatre lane)
    Q_INVOKABLE void warmUp();

    // The URL for an already-registered stream, or "" if the runtime isn't up yet.
    Q_INVOKABLE QString streamUrl(const QString &infoHash, int fileIdx) const;

    // Pre-play telemetry (Popcorn Time streamer.js parity, 2026-08-02): poll the engine's
    // /:infoHash/:fileIdx/stats.json once a second — PT's exact stats cadence — and surface
    // peers / downloaded / downloadSpeed so the loading face can narrate the wait instead of
    // sitting on a static "Starting stream...". Watch starts at streamReady, QML stops it the
    // moment playback (or an error) retires the loading face.
    Q_INVOKABLE void watchStats(const QString &infoHash, int fileIdx);
    Q_INVOKABLE void unwatchStats();

#ifdef Q_OS_ANDROID
    // When the player closes for good, retire the Android playback route and
    // remove the torrent's session demand. Minimizing keeps the route alive.
    Q_INVOKABLE void stopDemand();
#endif

Q_SIGNALS:
    void readyChanged();
    void startingChanged();
    void engineUnavailableChanged();
    void streamReady(const QString &url, const QString &infoHash, int fileIdx);
    void fetchReady(const QString &url, const QString &infoHash, int fileIdx);
    void streamError(const QString &message);
    void torrentManifestReady(const QString &token, const QString &infoHash, const QVariantList &files);
    void torrentStreamReady(const QString &token, const QString &url, const QString &infoHash, int fileIdx);
    void torrentRequestError(const QString &token, const QString &message);
    // keys: peers, unchoked, downloaded, downloadSpeed, streamProgress, streamLen
    void streamStats(const QString &infoHash, int fileIdx, const QVariantMap &stats);
    void audiobookProgress(const QString &url);

private:
#if defined(Q_OS_ANDROID) || defined(COLOSSEUM_ANDROID_NUVIO_BACKEND)
#ifdef COLOSSEUM_ANDROID_NUVIO_BACKEND
    std::unique_ptr<Colosseum::Nuvio::NuvioStreamBackend> m_backend;

#endif
    std::function<bool()> m_foregroundProbe;
    bool m_engineUnavailable = false;
    // Reflects runtime engine-unavailability (library resolve failure at
    // construction, engine create failure later) into the facade property
    // and its change notification.
    void setEngineUnavailable(bool unavailable);
#else
    struct Pending {
        QString infoHash;
        int fileIdx;
        bool fetch = false;   // true -> answer with fetchReady (download), not streamReady
        quint64 playGeneration = 0;
    };


    void ensureStarted();                 // launch the engine unless it is already up
    void launchChild();                   // spawn colosseum-stream
    void setEngineUnavailable(bool unavailable);
    void markEngineUnavailable(const QString &message);
    void onStdout();                      // scrape the "EngineFS server started at …:<port>" line
    void flushPending();
    void registerThenReady(const Pending &pending);  // POST /create, then emit URL
    void recoverDeadServer(int failedPort); // retire the matching unreachable server and retry once
    void pollStats();                     // one stats.json GET; single-flight behind m_statsInflight
    void pushTunedSettings();             // raise the engine's connection limit, THEN flush pending streams
    void startManifest(const QString &token, quint64 generation);
    void failRequest(const QString &token, quint64 generation, const QString &message);
    struct ScopedRequest {
        quint64 generation = 0;
        QString hash;
        QString magnet;
        QPointer<QNetworkReply> reply;
        QVariantList files;
        bool started = false;
        int port = -1;
    };
    struct WarmRequest {
        quint64 generation = 0;
        QString infoHash;
        int fileIdx = -1;
        int port = -1;
        bool waitingForEngine = false;
        bool promoted = false;
        QPointer<QNetworkReply> createReply;
        QPointer<QNetworkReply> rangeReply;
        bool active() const { return generation != 0; }
    };
    void startWarmSource(quint64 generation);
    void clearWarmSource();
    WarmRequest m_warm;
    quint64 m_warmGeneration = 0;
    bool m_warmOnlyStartup = false;

    QHash<QString, ScopedRequest> m_scoped;
    QString m_preparedHash;
    quint64 m_requestGeneration = 0;
    QPair<QString, QVariantList> m_readySubtitles;
    quint64 m_playGeneration = 0;
    quint16 m_servicePort = 0;

    QProcess *m_proc = nullptr;
    QNetworkAccessManager *m_nam = nullptr;
    int m_port = -1;
    bool m_starting = false;
    bool m_engineUnavailable = false;
    QString m_stdoutBuf;
    QList<Pending> m_pending;
    QTimer *m_statsTimer = nullptr;
    QString m_statsHash;
    int m_statsIdx = -1;
    bool m_statsInflight = false;
    int m_consecutiveHealthRestarts = 0;
#endif // Q_OS_ANDROID
};

#endif // COLOSSEUM_STREAMSERVER_H
