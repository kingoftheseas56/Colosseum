#pragma once
#include <QObject>
#include <QProcess>
#include <QThread>
#include <QTimer>
#include <QJsonArray>
#include <QJsonObject>
#include <QPointer>
#include <QVariantMap>
#include <QFutureWatcher>
#include <memory>
#include "RuntimeCaptureBundle.h"

class QQuickWindow;
class QTemporaryDir;

class DockVideoRecorder final : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool showOnDock READ showOnDock WRITE setShowOnDock NOTIFY showOnDockChanged)
    Q_PROPERTY(bool recording READ recording NOTIFY stateChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY stateChanged)
    Q_PROPERTY(QString lastCapturePath READ lastCapturePath NOTIFY stateChanged)
public:
    explicit DockVideoRecorder(QObject *parent = nullptr);
    ~DockVideoRecorder() override;
    bool showOnDock() const { return m_showOnDock; }
    void setShowOnDock(bool show);
    bool recording() const { return m_state == Recording; }
    bool recordsPerformance() const { return recording() && m_mode == QLatin1String("bug"); }
    bool busy() const { return m_state != Idle; }
    QString lastCapturePath() const { return m_lastCapturePath; }
    Q_INVOKABLE void toggle(QQuickWindow *window, const QVariantMap &context = {});
    Q_INVOKABLE bool begin(QQuickWindow *window, const QVariantMap &context = {},
                          const QString &mode = QStringLiteral("bug"));
    Q_INVOKABLE void stop();
    Q_INVOKABLE QJsonObject status() const;
signals:
    void showOnDockChanged();
    void stateChanged();
    void finished(bool saved, const QString &error);
private:
    enum State { Idle, Starting, Recording, Stopping, Cleaning };
    bool begin(QQuickWindow *window, const QVariantMap &context, const QString &mode, bool copyPaths);
    void setState(State state);
    void startEncoder(const QString &pipe);
    void readProgress();
    void sampleDiary();
    void encoderFinished(int exitCode, QProcess::ExitStatus status);
    void fail(const QString &error);
    void cleanup(bool saved);
    void complete();
    bool m_showOnDock;
    State m_state = Idle;
    QProcess m_process;
    QThread m_audioThread;
    QTimer m_timeout, m_diaryTimer;
    std::unique_ptr<QTemporaryDir> m_staging;
    QPointer<QQuickWindow> m_captureWindow;
    QFutureWatcher<RuntimeCaptureBundle::SavedPaths> *m_finalizeWatcher = nullptr;
    QString m_output, m_encoder, m_error, m_mode, m_recordingId, m_lastCapturePath;
    int m_outputWidth = 1280, m_outputHeight = 720;
    bool m_windowAspect = false;
    QByteArray m_progress;
    QJsonObject m_manifest;
    QJsonArray m_diaryEvents;
    quintptr m_window = 0;
    quintptr m_compositionKeeper = 0;  // see keepComposition() in the .cpp
    void keepComposition(bool keep);
    qint64 m_startedMs = -1, m_endedMs = -1, m_endSeq = -1, m_lastSeq = 0;
    bool m_hasFrames = false, m_saved = false, m_finalizing = false, m_diaryTruncated = false;
    bool m_copyPaths = false;
};
