#pragma once

#include <functional>
#include <QCache>
#include <QObject>
#include <QProcess>
#include <QQuickItem>
#include <QQuickItemGrabResult>
#include <QTimer>
#include <QUrl>

// Seek-bar hover thumbnails (F9): local FFmpeg jobs or sampled stream frames,
// latest-wins, LRU-cached as data: URLs. QML paints the tooltip; this owns the
// process transport and cache (QML-paints/C++-decides doctrine).
class SeekThumbnailer : public QObject
{
    Q_OBJECT

public:
    explicit SeekThumbnailer(QObject *parent = nullptr);
    ~SeekThumbnailer() override;

    Q_INVOKABLE void request(const QUrl &source, double timeSec);
    Q_INVOKABLE void cancelSample();
    Q_INVOKABLE void reset();
    Q_INVOKABLE void sample(QQuickItem *video, const QUrl &source, double timeSec, bool nativeSurface = false);
    Q_INVOKABLE void sampleGlass(QQuickItem *video, const QUrl &source, bool nativeSurface);

    // Native decoder only. Complete each request on this object's thread,
    // with a null image on a miss. Use the decoded presentation timestamp (seconds), at most 320x240.
    void finishBufferedFrame(quint64 ticket, const QUrl &source, double pts, const QImage &frame);

Q_SIGNALS:
    // Only read already resident data. Never seek playback or fetch a missing range.
    void bufferedFrameRequested(quint64 ticket, const QUrl &source, qint64 bucketSec);
    void thumbReady(double bucketSec, const QString &imageUrl);
    void glassReady(const QUrl &source, const QString &imageUrl);

private:
    static qint64 bucketOf(double timeSec);
    void captureFrame(QQuickItem *video, const QUrl &source, qint64 bucket, bool nativeSurface);
    void cacheSample(QQuickItem *video, qint64 bucket, const QImage &image);
    QMetaObject::Connection m_nativeCapture;
    void startJob(qint64 bucket);
    void killJob();
    void onJobFinished(int exitCode, QProcess::ExitStatus status);
    const QString *nearestCached(qint64 bucket) const;

    QSharedPointer<QQuickItemGrabResult> m_capture;
    quint64 m_sampleGeneration = 0;
    qint64 m_hover = -1;
    void requestBufferedFrame();
    void decodeBufferedFrame(quint64 ticket, const QUrl &source, qint64 bucket);
    void readCached(qint64 offset, int limit, std::function<void(QByteArray)> next, bool optional = false);
    void decodeBytes(QByteArray bytes, double cue = -1);
    quint64 m_streamGeneration = 0;
    void stopBufferedFrame();
    class QNetworkReply *m_range = nullptr;
    QProcess *m_decoder = nullptr;
    QTimer m_decodeTimeout;
    quint64 m_ticket = 0;
    qint64 m_bufferedJob = -1;
    QString m_hoverPreview; // Transient, never competes with watched frames.
    QUrl m_source;
    QCache<qint64, QString> m_cache { 128 };
    QProcess *m_proc = nullptr;
    QTimer m_stallTimer;
    qint64 m_jobBucket = -1;
    qint64 m_pendingBucket = -1;
};
