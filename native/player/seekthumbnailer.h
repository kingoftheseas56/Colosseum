#pragma once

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

Q_SIGNALS:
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
    QUrl m_source;
    QCache<qint64, QString> m_cache { 128 };
    QProcess *m_proc = nullptr;
    QTimer m_stallTimer;
    qint64 m_jobBucket = -1;
    qint64 m_pendingBucket = -1;
};
