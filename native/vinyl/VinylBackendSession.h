#pragma once

#include <QObject>
#include <QPointer>
#include <QHash>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

#include <memory>
#include <optional>
#include <QVector>
#ifdef Q_OS_ANDROID
class AndroidMedia3Item;
using VinylPlayerItem = AndroidMedia3Item;
#else
class MpvItem;
using VinylPlayerItem = MpvItem;
#endif
namespace vinyl {
class QueueOccurrence;
class PlaybackWorkToken;
class PlaybackSeekCommand;
class PlaybackLoadInput;
struct PlaybackRequestHeader;
}

// One transient command/event owner. Persistence and identity remain host-owned.
class VinylBackendSession : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool nextFromTorrents READ nextFromTorrents WRITE setNextFromTorrents NOTIFY preparationChanged)
    Q_PROPERTY(bool nextPreparationEnabled READ nextPreparationEnabled WRITE setNextPreparationEnabled NOTIFY preparationChanged)
    Q_PROPERTY(QVariantMap preparationState READ preparationState NOTIFY preparationChanged)
    Q_PROPERTY(QObject *source READ source WRITE setSource NOTIFY sourceChanged)
    Q_PROPERTY(QObject *surface READ surface WRITE setSurface NOTIFY surfaceChanged)
    Q_PROPERTY(QObject *videoSurface READ videoSurface WRITE setVideoSurface NOTIFY videoSurfaceChanged)
    Q_PROPERTY(bool torrentAvailable READ torrentAvailable NOTIFY stateChanged)
    Q_PROPERTY(bool torrentBusy READ torrentBusy NOTIFY stateChanged)
    Q_PROPERTY(QString torrentError READ torrentError NOTIFY stateChanged)
    Q_PROPERTY(bool hasVideo READ hasVideo NOTIFY stateChanged)
    Q_PROPERTY(bool videoActive READ videoActive NOTIFY stateChanged)
    Q_PROPERTY(bool videoBusy READ videoBusy NOTIFY stateChanged)
    Q_PROPERTY(bool videoSwitchCancellable READ videoSwitchCancellable NOTIFY stateChanged)
    Q_PROPERTY(QString videoError READ videoError NOTIFY stateChanged)
    Q_PROPERTY(QObject *collectionStore READ collectionStore WRITE setCollectionStore NOTIFY collectionStoreChanged)
    Q_PROPERTY(QObject *preferences MEMBER m_preferences)
    Q_PROPERTY(QString profileScope READ profileScope WRITE setProfileScope NOTIFY profileScopeChanged)
    Q_PROPERTY(QVariantList rows READ rows NOTIFY queueChanged)
    Q_PROPERTY(QVariantMap queueProjection READ queueProjection NOTIFY queueChanged)
    Q_PROPERTY(int activeIndex READ activeIndex NOTIFY queueChanged)
    Q_PROPERTY(QObject *player READ player NOTIFY stateChanged)
    Q_PROPERTY(bool paused READ paused WRITE setPaused NOTIFY pausedChanged)
    Q_PROPERTY(int volume READ volume WRITE setVolume NOTIFY volumeChanged)
    Q_PROPERTY(bool mute READ mute WRITE setMute NOTIFY volumeChanged)
    Q_PROPERTY(bool loaded READ loaded NOTIFY stateChanged)
    Q_PROPERTY(bool seekPending READ seekPending NOTIFY stateChanged)
    Q_PROPERTY(bool shuffled READ shuffled NOTIFY stateChanged)
    Q_PROPERTY(double position READ position NOTIFY positionChanged)
    Q_PROPERTY(double duration READ duration NOTIFY durationChanged)
    Q_PROPERTY(QString sourceState READ sourceState NOTIFY stateChanged)
    Q_PROPERTY(QString error READ error NOTIFY stateChanged)
    Q_PROPERTY(QString skippedNotice READ skippedNotice NOTIFY skippedNoticeChanged)
    Q_PROPERTY(QString qualityLabel READ qualityLabel NOTIFY stateChanged)
    Q_PROPERTY(QString sourceKind READ sourceKind NOTIFY stateChanged)
    Q_PROPERTY(QString fallbackReason READ fallbackReason NOTIFY stateChanged)
    Q_PROPERTY(QString repeatMode READ repeatMode NOTIFY stateChanged)
    Q_PROPERTY(QString playbackEndingReason READ playbackEndingReason NOTIFY stateChanged)
    Q_PROPERTY(QString listeningOrigin READ listeningOrigin NOTIFY stateChanged)
    Q_PROPERTY(qint64 lastPlaybackAtMs READ lastPlaybackAtMs NOTIFY stateChanged)
    Q_PROPERTY(QVariantMap radioContext READ radioContext WRITE setRadioContext NOTIFY stateChanged)
    Q_PROPERTY(QVariantMap lyricsContext READ lyricsContext NOTIFY lyricsContextChanged)
    Q_PROPERTY(QVariant recordingTimeOffsetMs READ recordingTimeOffsetMs NOTIFY stateChanged)
public:
    explicit VinylBackendSession(QObject *parent=nullptr);
    ~VinylBackendSession() override;
    bool nextPreparationEnabled() const { return m_preparationEnabled; }
    void setNextPreparationEnabled(bool enabled);
    bool nextFromTorrents() const { return m_nextFromTorrents; }
    void setNextFromTorrents(bool enabled) { if(m_nextFromTorrents==enabled)return;m_nextFromTorrents=enabled;discardPreparation();emit preparationChanged(); }
    QVariantMap preparationState() const;
    QObject *source() const { return m_source; }
    void setSource(QObject *source);
    QObject *surface() const { return m_surface; }
    QObject *videoSurface() const { return m_videoSurface; }
    void setVideoSurface(QObject *surface);
    bool torrentAvailable() const;
    bool torrentBusy() const { return m_torrentRequest>=0; }
    QString torrentError() const { return m_torrentError; }
    bool hasVideo() const { return !m_videoCandidate.isEmpty(); }
    bool videoActive() const { return m_videoActive; }
    bool videoBusy() const { return m_videoBusy; }
    bool videoSwitchCancellable() const;
    QString videoError() const { return m_videoError; }
    QObject *collectionStore() const { return m_collection; }
    void setCollectionStore(QObject *store) { if(m_collection==store)return;m_collection=store;emit collectionStoreChanged(); }
    void setSurface(QObject *surface) { if(m_surface==surface)return;m_surface=surface;emit surfaceChanged(); }
    QString profileScope() const { return m_profile; }
    void setProfileScope(const QString &profile);
    QVariantList rows() const;
    QVariantMap queueProjection() const { return projectRows(true); }
    int activeIndex() const;
    QObject *player() const;
    bool paused() const { return m_paused; }
    int volume() const { return m_playerVolume; }
    void setVolume(int value);
    bool mute() const { return m_playerMute; }
    void setMute(bool value);
    bool loaded() const { return m_loaded; }
    bool seekPending() const;
    bool shuffled() const { return m_shuffleEnabled; }
    double position() const;
    double duration() const { return m_duration; }
    QString sourceState() const { return m_state; }
    QString error() const { return m_error; }
    QString skippedNotice() const { return m_skippedNotice; }
    QString qualityLabel() const { return m_quality; }
    QString sourceKind() const { return m_sourceKind; }
    QString fallbackReason() const { return m_fallbackReason; }
    QString repeatMode() const { return m_repeat; }
    QString playbackEndingReason() const {return m_endingReason;}
    QString listeningOrigin() const {return m_listeningOrigin;}
    qint64 lastPlaybackAtMs() const { return m_lastPlaybackAtMs; }
    QVariantMap radioContext() const { return m_radioContext; }
    void setRadioContext(const QVariantMap &context);
    Q_INVOKABLE QVariantMap listeningIdentity() const;
    QVariantMap lyricsContext() const;
    QVariant recordingTimeOffsetMs() const;

    Q_INVOKABLE bool replaceRows(const QVariantList &rows,int index,bool shuffle);
    // The canonical album of one recording, for lyrics and Genius matching only.
    Q_INVOKABLE void setAlbumCorrection(const QString &videoId,const QString &albumName);
    Q_INVOKABLE bool appendRows(const QVariantList &rows,bool playNext);
    Q_INVOKABLE void playQueue(int index);
    Q_INVOKABLE void removeQueue(int index);
    Q_INVOKABLE void moveQueue(int from,int to);
    Q_INVOKABLE void clearQueue();
    Q_INVOKABLE void setShuffle(bool enabled);
    Q_INVOKABLE void cycleRepeat();
    Q_INVOKABLE void setPaused(bool paused);
    Q_INVOKABLE void next(int delta);
    Q_INVOKABLE bool continueRadio();
    Q_INVOKABLE void seek(double seconds);
    Q_INVOKABLE void retry();
    Q_INVOKABLE void toggleVideo();
    Q_INVOKABLE void findTorrent();
    Q_INVOKABLE void cancelTorrent();
    Q_INVOKABLE void selectYouTube();
    Q_INVOKABLE void suspend();
    Q_INVOKABLE void clearProfile();
    Q_INVOKABLE void shutdown();
    Q_INVOKABLE QVariantMap checkpoint() const;
    Q_INVOKABLE QVariantMap checkpointSummary(const QVariantMap &checkpoint) const;
    Q_INVOKABLE bool restoreCheckpoint(const QVariantMap &checkpoint);
    Q_INVOKABLE bool restoreLegacy(const QVariantList &rows,int index,bool shuffle,
        const QStringList &originalOrder,const QString &repeat,double position,double duration);
    Q_INVOKABLE void beginListeningFacts();
    Q_INVOKABLE bool qualifyListeningSample(bool consuming);
    Q_INVOKABLE void endListeningFacts(bool natural);
    Q_INVOKABLE bool validateFeedbackSnapshot(const QString &snapshot) const;
    Q_INVOKABLE QVariantMap feedbackState() const;
    Q_INVOKABLE bool storeFeedbackSnapshot(const QString &snapshot);
    Q_INVOKABLE bool setSavedAlbum(const QVariantMap &entry,bool saved);
    Q_INVOKABLE QVariantMap personalRecords() const;
    Q_INVOKABLE QVariantMap mutatePersonal(const QString &operation,const QVariantMap &arguments);
    Q_INVOKABLE QString personalSongId(const QVariantMap &row) const;
    Q_INVOKABLE bool personalRowAvailable(const QVariantMap &row) const;
signals:
    void skippedNoticeChanged();
    void preparationChanged();
    void stateChanged();
    void positionChanged();
    void durationChanged();
    void pausedChanged();
    void volumeChanged();
    void queueChanged();
    void lyricsContextChanged();
    void sourceChanged();
    void surfaceChanged();
    void videoSurfaceChanged();
    void collectionStoreChanged();
    void profileScopeChanged();
    void playbackRequested();
    void resolverInstallationRequired();
    void playbackEnding(bool natural);
    void discontinuity(double seconds);
private slots:
    void sourceCompleted(const QString &lane,int request,const QVariant &data,const QString &error);
private:
    void warmPlayback();
    void invalidatePlaybackTransport();
    std::optional<vinyl::PlaybackLoadInput> inputFor(const vinyl::QueueOccurrence &);
    void loadFile(const vinyl::PlaybackWorkToken &,const QString &,const QString &);
    void loadFileWithHeaders(const vinyl::PlaybackWorkToken &,const QString &,
        const QVector<vinyl::PlaybackRequestHeader> &,const QString &);
    void setPaused(const vinyl::PlaybackWorkToken &,bool);
    void seekExact(const vinyl::PlaybackSeekCommand &,double);
    void stop(const vinyl::PlaybackWorkToken &);
    void beginActive(double seconds=0,bool play=true,bool fallback=false);
    bool tryFallback(const QString &reason,std::optional<double> resume=std::nullopt);
    // park keeps an idle audio core for the next track; otherwise the core is destroyed.
    void retirePlayer(bool park=false);
    void destroyParkedPlayer();
    void cancelResolution(const QString &retainPreparedOccurrence={});
    void discardPreparation(const QString &retainReadyOccurrence={});
    void updatePreparation();
    bool validPreparedResource(const QVariantMap &resource,const QVariantMap &row) const;
    void acceptAudioResource(const QVariantMap &resource,const QString &error);
    bool retryPreparedAudio();
    bool m_preparedAudioActive=false;
    bool m_preparationEnabled=false,m_nextFromTorrents=false;
    int m_preparationRequest=-1;
    quint64 m_preparationGeneration=0;
    QPointer<QObject> m_preparationSource;
    QString m_preparationProfile,m_preparationStatus="idle";
    QVariantMap m_preparationRow,m_preparedResource;
    qint64 m_preparationStarted=0,m_preparationElapsed=0;
    int m_preparationStarts=0,m_preparationHits=0,m_preparationMisses=0;
    void resetVideo();
    void torrentCompleted(const QVariantMap &,const QString &);
    void acceptSourceCompleted(const QString &,int,const QVariant &,const QString &);
    void discoverVideo();
    int requestSource(const QString &lane,const QString &operation,const QString &value,const QVariantMap &options={});
    void videoCompleted(const QString &lane,int request,const QVariantMap &data,const QString &error);
    void resolveVideoMode(bool video);
    void armVideoTimeout();
    // Background resolve of the matched video's stream so the camera click can commit at once.
    QString prefetchKey() const;
    bool prefetchAllowed() const;
    void maybePrefetchVideo();
    void prefetchCompleted(const QVariantMap &data,const QString &error);
    bool takeFreshPrefetch(QVariantMap &resource);
    void clearVideoPrefetch();
    bool commitVideoMode(bool video,const QVariantMap &resource);
    void attachVideoSurface();
    void fail(const QString &message);
    void failTrack(const QString &message);
    void setSkippedNotice(const QString &notice);
    void naturalEnd(const vinyl::PlaybackWorkToken &token);
    void dispatchSeek(const vinyl::PlaybackSeekCommand &command);
    void observeSeekRestart(const vinyl::PlaybackWorkToken &token,qint64 entry,double position,qint64 observedMs);
    QVariantMap activeRow() const;
    bool validRow(const QVariantMap &row) const;
    QVariantMap projectRows(bool keepTrack) const;
    bool inspectCheckpoint(const QVariantMap &checkpoint,QVariantList *rows,QString *activeId) const;
    std::optional<vinyl::QueueOccurrence> occurrence(const QVariantMap &row) const;
    static qint64 monotonicMs();
    void listeningPauseTransition(bool paused);
    void publishState();
    void endPlayback(const QString &reason);
    QPointer<QObject> m_source,m_surface;
    QPointer<QObject> m_videoSurface;
    QVariantMap m_videoCandidate,m_audioResource;
    QString m_videoError,m_videoAudioUrl,m_videoOccurrence;
    bool m_videoActive=false,m_videoBusy=false,m_targetVideo=false,m_resumeListeningFacts=false;
    bool m_startingExactVideo=false;
    int m_videoMatchRequest=-1,m_videoRequest=-1,m_prefetchRequest=-1;
    QVariantMap m_videoPrefetch;
    QString m_prefetchKey,m_prefetchTried;
    qint64 m_prefetchAtMs=0;
    int m_playerVolume=100;
    bool m_playerMute=false;
    double m_playerSpeed=1;
    QPointer<QObject> m_collection,m_preferences;
    QPointer<VinylPlayerItem> m_player;
    // An audio-only core kept between tracks so a track change does not rebuild mpv.
    QPointer<VinylPlayerItem> m_parkedPlayer;
    bool m_playerVideo=false;
    quint64 m_loadSerial=0,m_parkSerial=0;
    QString m_profile,m_repeat="off",m_state="idle",m_error,m_quality="Local audio";
    QString m_sourceKind,m_fallbackReason;
    QHash<QString,QString> m_albumCorrections;
    QString m_skippedNotice;
    quint64 m_noticeSerial=0;
    int m_consecutiveUnavailable=0,m_failureDirection=1;
    QString m_endingReason="stop",m_listeningOrigin="manual";
    QVariantMap m_radioContext;
    bool m_naturalAdvancing=false,m_navigationBack=false;
    bool m_forceFallback=false,m_fallbackAttempted=false;
    qint64 m_lastProgressMs=0;
    qint64 m_lastPlaybackAtMs=0;
    double m_lastProgress=0;
    bool m_paused=true,m_loaded=false,m_shutdown=false,m_profileActive=false,m_shuffleEnabled=false;
    bool m_publishedPaused=true;
    double m_resume=0,m_duration=0;
    quint64 m_epoch=0;
    int m_request=-1;
    int m_torrentRequest=-1;
    quint64 m_torrentSerial=0,m_torrentEpoch=0;
    QString m_torrentOccurrence,m_torrentTrack,m_torrentError;
    QString m_resolvingId;
    QHash<QString,QVariantMap> m_rows;
    struct Backend;
    std::unique_ptr<Backend> m_backend;
    bool m_seekAccepted=false;
    QTimer m_deadline;
};
