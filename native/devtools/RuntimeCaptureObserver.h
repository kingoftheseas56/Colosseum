#pragma once
#include <QObject>
#include <QString>
#include <QVariantMap>

class RuntimeCaptureObserver final : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool performanceRecording READ performanceRecording NOTIFY performanceRecordingChanged)
public:
    explicit RuntimeCaptureObserver(QObject *parent = nullptr);
    static void installMessageHandler();
    bool performanceRecording() const { return m_performanceRecording; }
    void setPerformanceRecording(bool recording);
    Q_INVOKABLE qint64 nowMs() const;
    Q_INVOKABLE void record(const QString &kind, const QVariantMap &fields);
signals:
    void performanceRecordingChanged();
protected:
    bool eventFilter(QObject *watched, QEvent *event) override;
private:
    QString m_lastWorld, m_lastSurface;
    bool m_hasNavigation = false;
    bool m_performanceRecording = false;
};
