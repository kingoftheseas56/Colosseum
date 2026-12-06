#pragma once
#include <QObject>
#include <QFuture>
#include <QJsonObject>
#include <QQuickWindow>
#include <QVariantMap>
#include "RuntimeCaptureBundle.h"

class DockScreenshot final : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool showOnDock READ showOnDock WRITE setShowOnDock NOTIFY showOnDockChanged)
    Q_PROPERTY(bool capturePending READ capturePending NOTIFY captureStateChanged)
    Q_PROPERTY(QString lastCapturePath READ lastCapturePath NOTIFY captureStateChanged)
    Q_PROPERTY(QString lastError READ lastError NOTIFY captureStateChanged)
public:
    explicit DockScreenshot(bool showByDefault, QObject *parent = nullptr);
    ~DockScreenshot() override;
    bool showOnDock() const { return m_showOnDock; }
    void setShowOnDock(bool show);
    bool capturePending() const { return m_pending; }
    QString lastCapturePath() const { return m_lastPath; }
    QString lastError() const { return m_error; }
    Q_INVOKABLE bool capture(QQuickWindow *window, const QVariantMap &context = {});
    Q_INVOKABLE bool capture(QQuickWindow *window, const QVariantMap &context, const QString &mode);
    Q_INVOKABLE QJsonObject status() const;
signals:
    void showOnDockChanged();
    void captureStateChanged();
    void finished(bool saved);
private:
    bool capture(QQuickWindow *window, const QVariantMap &context, const QString &mode, bool copyPaths);
    bool m_showOnDock;
    bool m_pending = false;
    QString m_lastPath, m_error, m_captureId, m_mode;
    QFuture<RuntimeCaptureBundle::SavedPaths> m_future;
};
