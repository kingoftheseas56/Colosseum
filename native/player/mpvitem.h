// MpvItem — the playable mpv surface, a QQuickItem subclass of MpvQt's MpvAbstractItem.
// Lifted 1:1 from KDE mpvqt's video-player example (proven to play real video on our
// Qt 6.11 / MinGW), with one change: QML_ELEMENT is removed. Colosseum loads its QML
// live from disk (no qt_add_qml_module), so the type is registered by hand in main.cpp
//   qmlRegisterType<MpvItem>("Colosseum.Player", 1, 0, "MpvItem");
// and reached from QML with `import Colosseum.Player`.
#ifndef COLOSSEUM_MPVITEM_H
#define COLOSSEUM_MPVITEM_H

#include <QDir>
#include <QElapsedTimer>
#include <QImage>
#include <QMutex>
#include <QPointer>
#include <MpvAbstractItem>
#include <QTimer>
#include <QUrl>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>
#include <QWindow>
#include <memory>
#include <atomic>

#include "playerbackendcontract.h"

namespace MpvOutput { class Policy; }
class RefreshWorker;
class QProcess;
class QNetworkAccessManager;
class QNetworkReply;
class QTemporaryDir;

class MpvItem : public MpvAbstractItem, public PlayerBackendContract
{
    Q_OBJECT
public:
    explicit MpvItem(QQuickItem *parent = nullptr);
    ~MpvItem() override;
    static bool nativeVideoAvailable();
    bool requestVideoSample(bool forScene = false);
    Q_INVOKABLE bool enableNativeVideo(QWindow *host);
    Q_INVOKABLE void setNativeVideoPageVisible(bool visible);

    enum class AsyncIds {
        None,
        SetVolume,
        GetVolume,
        ExpandText,
        // Batch stats reads encode their property INDEX in the reply id: StatsBatch + i.
        // Kept far above the small ids so the switch in onAsyncReply stays clean.
        StatsBatch = 100,
    };
    Q_ENUM(AsyncIds)

    Q_PROPERTY(QVariantMap capabilities READ capabilities CONSTANT)
    QVariantMap capabilities() const override;

    Q_PROPERTY(QString mediaTitle READ mediaTitle NOTIFY mediaTitleChanged)
    QString mediaTitle();

    Q_PROPERTY(double position READ position WRITE setPosition NOTIFY positionChanged)
    double position();
    void setPosition(double value);

    Q_PROPERTY(double duration READ duration NOTIFY durationChanged)
    double duration();

    Q_PROPERTY(QString formattedPosition READ formattedPosition NOTIFY positionChanged)
    QString formattedPosition() const;

    Q_PROPERTY(QString formattedDuration READ formattedDuration NOTIFY durationChanged)
    QString formattedDuration() const;

    Q_PROPERTY(bool pause READ pause WRITE setPause NOTIFY pauseChanged)
    bool pause();
    void setPause(bool value);

    Q_PROPERTY(int volume READ volume WRITE setVolume NOTIFY volumeChanged)
    int volume();
    void setVolume(int value);

    Q_PROPERTY(bool mute READ mute WRITE setMute NOTIFY muteChanged)
    bool mute();
    void setMute(bool value);

    Q_PROPERTY(double speed READ speed WRITE setSpeed NOTIFY speedChanged)
    double speed();
    void setSpeed(double value);

    Q_PROPERTY(QString audioTrack READ audioTrack WRITE setAudioTrack NOTIFY audioTrackChanged)
    QString audioTrack();
    void setAudioTrack(const QString &value);

    Q_PROPERTY(QString subtitleTrack READ subtitleTrack WRITE setSubtitleTrack NOTIFY subtitleTrackChanged)
    QString subtitleTrack();
    void setSubtitleTrack(const QString &value);

    Q_PROPERTY(QVariantList audioTracks READ audioTracks NOTIFY trackListChanged)
    QVariantList audioTracks() const;

    Q_PROPERTY(QVariantList subtitleTracks READ subtitleTracks NOTIFY trackListChanged)
    QVariantList subtitleTracks() const;

    Q_PROPERTY(QVariantList chapters READ chapters NOTIFY chaptersChanged)
    QVariantList chapters() const;

    Q_PROPERTY(double audioDelay READ audioDelay WRITE setAudioDelay NOTIFY audioDelayChanged)
    double audioDelay();
    void setAudioDelay(double value);

    Q_PROPERTY(double subDelay READ subDelay WRITE setSubDelay NOTIFY subDelayChanged)
    double subDelay();
    void setSubDelay(double value);

    Q_PROPERTY(double panscan READ panscan WRITE setPanscan NOTIFY videoFillChanged)
    double panscan();
    void setPanscan(double value);

    Q_PROPERTY(double videoZoom READ videoZoom WRITE setVideoZoom NOTIFY videoFillChanged)
    double videoZoom();
    void setVideoZoom(double value);

    Q_PROPERTY(QString videoAspect READ videoAspect WRITE setVideoAspect NOTIFY videoFillChanged)
    QString videoAspect();
    void setVideoAspect(const QString &value);

    Q_PROPERTY(QUrl currentUrl READ currentUrl NOTIFY currentUrlChanged)
    QUrl currentUrl() const;

    // Monotonic generation for the current load request. Native event replies
    // carry this value so consumers can reject work from a replaced stream.
    Q_PROPERTY(quint64 playbackGeneration READ playbackGeneration NOTIFY playbackGenerationChanged)
    quint64 playbackGeneration() const;

    // Decoded-frame truth (Agent Visibility Phase 2, Slice J1-Video-Seam, 2026-08-13):
    // the SAME two mpv properties MediaAdmissionProbe.cpp:59-60 observes on its own
    // headless handle ("dwidth"/"dheight"), mirrored here on the LIVE playing instance
    // so a caller can tell "a route succeeded" / "mpv opened the file" apart from "a
    // real video frame actually decoded" — the exact vacuity MediaAdmissionProbe closes
    // for the Vault admission gate (MediaAdmissionProbe.cpp:99-123: FILE_LOADED fires
    // for audio-only sources too, but dwidth/dheight never go positive for them). Zero
    // until the first real decoded frame arrives; reset to zero at the start of every
    // new load so a same-size reload cannot read "ready" from a stale value mpv never
    // re-announces (dwidth/dheight are change-notified, not re-sent on every load).
    // Read-only, observability-only: no playback/control path reads these.
    Q_PROPERTY(int decodedWidth READ decodedWidth NOTIFY decodedDimensionsChanged)
    int decodedWidth() const;

    Q_PROPERTY(int decodedHeight READ decodedHeight NOTIFY decodedDimensionsChanged)
    int decodedHeight() const;
    Q_PROPERTY(QVariantMap sourceVideo READ sourceVideo NOTIFY sourceVideoChanged)
    QVariantMap sourceVideo() const { return m_sourceVideo; }

    Q_PROPERTY(double cacheTime READ cacheTime NOTIFY cacheTimeChanged)
    double cacheTime() const;

    // Cached mid-play buffering percentage (mpv cache-buffering-state). Watch Party
    // observes this without adding another blocking getProperty() call to PlayerPage's
    // hot path. 100 means no active cache refill; lower values mean mpv is buffering.
    Q_PROPERTY(double cacheBufferingState READ cacheBufferingState NOTIFY cacheBufferingStateChanged)
    double cacheBufferingState() const;

    Q_PROPERTY(bool coreSeeking READ coreSeeking NOTIFY coreSeekingChanged)
    bool coreSeeking() const;

    // True while FFmpeg is turning captured frames into a GIF in the background.
    Q_PROPERTY(bool gifEncoding READ gifEncoding NOTIFY gifEncodingChanged)
    bool gifEncoding() const;

    Q_INVOKABLE void loadFile(const QString &file);
    // Same as loadFile, but first installs `headers` as mpv's http-header-fields so a source that
    // requires a Referer/Origin actually plays. loadFile clears the field, so headers set here can
    // never leak into a later plain load. (Theatre House HTTP Source, slice 1.)
    Q_INVOKABLE void loadFileWithHeaders(const QString &url, const QVariantMap &headers);
    // Backend-neutral PlayerItem contract used by shared QML. Android supplies the
    // same surface without inheriting MpvQt.
    Q_INVOKABLE void loadSource(const QString &url);
    Q_INVOKABLE void loadTorrentSource(const QString &url, const QVariantList &subtitles);
    Q_INVOKABLE void cancelPendingTorrentSubtitles();
    Q_INVOKABLE void loadSource(const QString &url, const QVariantMap &headers) override;
    void loadSourceWithSubtitles(const QString &url, const QVariantMap &headers,
                                 const QList<PlayerExternalSubtitle> &subtitles) override;
    Q_INVOKABLE void stopPlayback() override;
    Q_INVOKABLE void setHostLifecycleState(const QString &state) override;
    Q_INVOKABLE void setAudioFocusState(const QString &state) override;
    Q_INVOKABLE void releaseVideoSurface() override;
    Q_INVOKABLE void restoreVideoSurface() override;
    Q_INVOKABLE void applyPlaybackProfile();
    // default | hdr (automatic display negotiation) | sdr. Empty codecs disable
    // passthrough. Only supply codecs confirmed for this named mpv audio device.
    Q_INVOKABLE bool configureOutput(const QString &video, const QString &device,
                                     const QStringList &codecs);
    Q_PROPERTY(QVariantMap outputStatus READ outputStatus NOTIFY outputStatusChanged)
    QVariantMap outputStatus() const {
        auto status = m_outputStatus;
        status.insert(m_displayStatus);
        if (m_refreshRestorePending)
            status.insert(QStringLiteral("refreshRestorePending"), true);
        return status;
    }
    Q_INVOKABLE void refreshDisplay();
    Q_INVOKABLE void setMatchRefreshRate(bool enabled);
    Q_INVOKABLE void refreshAudioOutput();
    Q_INVOKABLE QVariant playbackStat(const QString &name);
    Q_INVOKABLE void seekExact(double value);
    // Token-aware counterpart for native playback adapters. Runs on MpvQt's
    // existing controller thread and reports whether libmpv accepted the seek.
    Q_INVOKABLE void seekExactTracked(double seconds, quint64 requestSerial);
    // Fence native observations already produced on the decoder thread, even
    // when their queued GUI delivery crosses a new command in the same clock tick.
    Q_INVOKABLE quint64 nativeObservationSerial() const { return m_decodeEvents->observationSerial.load(); }
    Q_INVOKABLE void seekStep(double delta);
    Q_INVOKABLE void frameStep();
    Q_INVOKABLE void frameBackStep();
    // Add an EXTERNAL subtitle (e.g. an online .srt/.vtt URL) and select it. mpv loads
    // http(s) URLs directly. `select` true makes it the active sub immediately.
    Q_INVOKABLE void addSubtitle(const QString &url, const QString &title = QString(),
                                 const QString &lang = QString(), bool select = true);
    Q_INVOKABLE void setSubOption(const QString &key, const QVariant &value);
    Q_INVOKABLE void setAudioNormalization(const QString &mode);   // off, light, full, dialogue, night
    Q_INVOKABLE QVariant mpvProperty(const QString &name);
    // Ask for every stats-card property in one async batch. The GUI thread never waits on the
    // mpv core: each read is dispatched via getPropertyAsync and the single aggregated map comes
    // back as playbackStatsReady() once the whole batch has landed. mpvProperty() (sync) stays
    // available for rare one-off reads (pause card, state line), but periodic consumers must use
    // this path — on a stalling torrent feed the mpv core holds its lock in waves, and a 1 Hz
    // sync read of ~14 properties was blocking the GUI thread in exactly those waves
    // (2026-09-19 drop-burst diagnosis). Skips silently if a batch is already in flight; the
    // next timer tick wins, so one slow batch can never queue up behind another.
    Q_INVOKABLE void requestPlaybackStatsAsync();
    Q_PROPERTY(QVariantMap playbackDiagnostics READ playbackDiagnostics NOTIFY playbackDiagnosticsChanged)
    QVariantMap playbackDiagnostics() const { return m_playbackDiagnostics; }
    Q_INVOKABLE QString captureFrame(const QString &title = QString(), const QString &subtitle = QString());
    Q_INVOKABLE QUrl captureDockFrame(unsigned int frame)
    {
        // Finish the write before the dock loads the URL. Rotate a bounded set of previews.
        const QString path = QDir::temp().filePath(QStringLiteral("colosseum-dock-%1.jpg").arg(frame % 24));
        setProperty(QStringLiteral("screenshot-sw"), QStringLiteral("yes"));
        commandBlocking({QStringLiteral("screenshot-to-file"), path, QStringLiteral("video")});
        return QUrl::fromLocalFile(path);
    }
    Q_INVOKABLE void revealCaptureFolder(const QString &path = QString());
    Q_INVOKABLE bool startGifRecording();
    // Kicks off the FFmpeg encode asynchronously; the result arrives via
    // gifSaved(path) / gifFailed() — never blocks the UI thread.
    Q_INVOKABLE void stopGifRecording(const QString &title = QString(), const QString &subtitle = QString());
    Q_INVOKABLE void abortGifRecording();

Q_SIGNALS:
    void videoSampleReady(const QImage &image);
    void mediaTitleChanged();
    void currentUrlChanged();
    void playbackGenerationChanged();
    void positionChanged();
    void durationChanged();
    void pauseChanged();
    void volumeChanged();
    void muteChanged();
    void speedChanged();
    void audioTrackChanged();
    void subtitleTrackChanged();
    void trackListChanged();
    void chaptersChanged();
    void audioDelayChanged();
    void subDelayChanged();
    void videoFillChanged();
    void cacheTimeChanged();
    void cacheBufferingStateChanged();
    void coreSeekingChanged();
    void gifEncodingChanged();
    void gifSaved(QString path);
    void gifFailed();

    void outputStatusChanged();
    void fileStarted();
    void fileLoaded();
    void endFile(QString reason);
    void playbackError(QString code, QString message);
    void nativePlaybackEvent(const QString &kind, qint64 entryId,
                             double positionSeconds, double durationSeconds,
                             quint64 loadGeneration, qint64 monotonicMs, quint64 observationSerial);
    void trackedSeekReply(quint64 requestSerial, bool success, quint64 loadGeneration,
                          quint64 observationFence);
    void videoReconfig();
    void sourceVideoChanged();
    void decodedDimensionsChanged();
    // One aggregated stats map (mpv property names as keys) per requestPlaybackStatsAsync()
    // batch. Emitted once, only when every property of the batch has answered.
    void playbackStatsReady(QVariantMap stats);
    void playbackDiagnosticsChanged();

private:
    friend class tst_journey_play_video;
    void setupConnections();
    void syncOutput();
    QVariantMap m_outputStatus;
    QVariantMap m_displayStatus;
    QPointer<QWindow> m_displayHost;
    void updateRefreshRate();
    bool m_matchRefreshRate = false;
    bool m_refreshRestorePending = false;
    QPointer<QWindow> m_refreshHost;
    std::unique_ptr<RefreshWorker> m_refreshWorker;
    quint64 m_displaySerial{0};
    bool m_outputConfigured{false};
    void handlePlaybackEvent(const mpv_event &event);
    void emitNativePlaybackEvent(const QString &kind, qint64 entryId,
                                 quint64 generation);
    void refreshDecodedDimensions();
    // Shared body of loadFile / loadFileWithHeaders: update currentUrl, emit, issue `loadfile`.
    void issueLoadFile(const QString &file);
    void loadServerSubtitles();
    void publishBundledSubtitles();
    void clearServerSubtitles();
    void cancelServerSubtitleRequests();
    QNetworkAccessManager *m_serverSubtitleNetwork = nullptr;
    QList<QNetworkReply *> m_serverSubtitleReplies;
    QList<PlayerExternalSubtitle> m_pendingServerSubtitles;
    QMap<QString, PlayerExternalSubtitle> m_downloadedServerSubtitles;
    QVariantMap m_serverSubtitleHeaders;
    struct DownloadedBundledSubtitle {
        QString path;
        QByteArray digest;
        PlayerExternalSubtitle track;
    };
    QMap<qsizetype, DownloadedBundledSubtitle> m_downloadedBundledSubtitles;
    bool m_loadingBundledSubtitles = false;
    std::unique_ptr<QTemporaryDir> m_serverSubtitleDirectory;
    bool m_serverSubtitleReady = false;
    void onPropertyChanged(const QString &property, const QVariant &value);

    // Latest values of the properties we already observe, so the QML-facing getters can answer from
    // memory instead of making a blocking cross-thread call into the mpv core. position/duration/
    // pause/volume/speed are all observed (see the observeProperty block in the constructor), so
    // onPropertyChanged keeps these current; the getters no longer need to ask. `mpv.position` alone
    // is referenced 27 times in PlayerPage.qml, and every one of those bindings used to take the mpv
    // core lock on the GUI thread each time it re-evaluated. (2026-07-30)
    double m_cachedPosition = 0.0;
    double m_cachedDuration = 0.0;
    bool   m_cachedPause = false;
    int    m_cachedVolume = 100;
    double m_cachedSpeed = 1.0;
    // Throttles positionChanged only — the cached value above is ALWAYS current. A seek (a jump, not
    // a tick) still emits immediately so the bar never lags a scrub.
    QElapsedTimer m_positionEmitClock;
    // In-flight async stats batch: reply id StatsBatch+i maps back to m_statsBatchProperties[i].
    // m_statsBatchPending counts properties still unanswered; when it reaches zero the map is
    // emitted as playbackStatsReady() and the batch slot frees for the next request.
    QStringList m_statsBatchProperties;
    QVariantMap m_statsBatchValues;
    int m_statsBatchPending = 0;
    quint64 m_statsGeneration = 0;
    QVariantMap m_playbackDiagnostics;
    quint64 m_profileGeneration = 0;
    QMap<int, QString> m_streamProfiles;
    void probeLocalProfiles();
    void onAsyncReply(const QVariant &data, mpv_event event);
    QString formatTime(const double time) const;
    QVariantList tracksForType(const QString &type) const;
    QString stringifyId(const QVariant &value) const;
    QString captureBaseName(const QString &title, const QString &subtitle) const;
    QString captureDirectory() const;
    QString sanitizeCapturePart(const QString &value) const;
    void gifCaptureFrame();
    QString gifOutputDirectory() const;
    void cleanGifTemp();

public:
    static QString findMediaTool(const QString &name);
    static QString findFfmpeg();   // shared with SeekThumbnailer (exe dir -> tools/ -> PATH)

private:

    double m_position{0.0};
    QString m_formattedPosition;
    double m_duration{0.0};
    QString m_formattedDuration;
    QUrl m_currentUrl;
    QPointer<QWindow> m_nativeVideoWindow;
    // generation is advanced on the GUI thread; event state belongs exclusively
    // to MpvQt's controller thread, at the ordered load-command boundary.
    quint64 m_decodeGeneration{0};
    bool m_samplingVideo = false;
    struct DecodeEvents {
        std::atomic<quint64> observationSerial{0};
        QObject *eventSource{nullptr}; // controller-thread owned native client
        quint64 reopenSeekSerial{0};
        std::shared_ptr<MpvOutput::Policy> output;
        QVariantMap lastOutput;
        quint64 audioWaitSerial{0};
        // Also fences a running direct adapter against derived destruction.
        QMutex lifetime;
        MpvItem *target{nullptr};
        quint64 generation{0};
        qint64 expectedEntry{-1};
        qint64 streamEntry{-1};
        bool acceptNextEntry{false};
        bool started{false};
        bool loaded{false};
        bool reconfigured{false};
    };
    std::shared_ptr<DecodeEvents> m_decodeEvents{std::make_shared<DecodeEvents>()};
    QThread *m_decodeWorker{nullptr}; // owned by MpvAbstractItem, outlives derived destructor
    void setDecodedDimensions(int width, int height, const QVariantMap &source = {});
    QVariantMap m_sourceVideo;
    int m_decodedWidth{0};
    int m_decodedHeight{0};
    QVariantList m_trackList;
    QVariantList m_chapters;
    double m_cacheTime = 0.0;
    double m_cacheBufferingState = 100.0;
    bool m_coreSeeking = false;
    QTimer m_gifTimer;
    QString m_gifTempDir;
    int m_gifFrame{0};
    qint64 m_gifStartedAt{0};
    bool m_gifRecording{false};
    bool m_gifEncoding{false};
    QProcess *m_gifEncodeProc = nullptr;
    QString m_gifEncodeOutPath;
};

#endif // COLOSSEUM_MPVITEM_H
