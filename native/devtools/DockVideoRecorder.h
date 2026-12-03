#pragma once

#include <QObject>
#include <QProcess>
#include <QThread>
#include <QTimer>
#include <memory>

class QQuickWindow;
class QTemporaryDir;

class DockVideoRecorder final : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool showOnDock READ showOnDock WRITE setShowOnDock NOTIFY showOnDockChanged)
    Q_PROPERTY(bool recording READ recording NOTIFY stateChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY stateChanged)

public:
    explicit DockVideoRecorder(QObject *parent = nullptr);
    ~DockVideoRecorder() override;

    bool showOnDock() const { return m_showOnDock; }
    void setShowOnDock(bool show);
    bool recording() const { return m_state == Recording; }
    bool busy() const { return m_state != Idle; }

    Q_INVOKABLE void toggle(QQuickWindow *window);
    Q_INVOKABLE void stop();

signals:
    void showOnDockChanged();
    void stateChanged();
    void finished(bool saved, const QString &error);

private:
    enum State { Idle, Starting, Recording, Stopping, Cleaning };

    void setState(State state);
    void start(QQuickWindow *window);
    void startEncoder(const QString &pipe);
    void readProgress();
    void encoderFinished(int exitCode, QProcess::ExitStatus status);
    void fail(const QString &error);
    void cleanup(bool saved);
    void complete();

    bool m_showOnDock;
    State m_state = Idle;
    QProcess m_process;
    QThread m_audioThread;
    QTimer m_timeout;
    std::unique_ptr<QTemporaryDir> m_staging;
    QString m_output;
    QString m_encoder;
    QString m_error;
    QByteArray m_progress;
    quintptr m_window = 0;
    quintptr m_compositionKeeper = 0;  // see keepComposition() in the .cpp
    void keepComposition(bool keep);
    bool m_hasFrames = false;
    bool m_saved = false;
};
