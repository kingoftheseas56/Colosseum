#pragma once

#include <QObject>
#include <QQuickWindow>

class DockScreenshot final : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool showOnDock READ showOnDock WRITE setShowOnDock NOTIFY showOnDockChanged)

public:
    explicit DockScreenshot(bool showByDefault, QObject *parent = nullptr);

    bool showOnDock() const { return m_showOnDock; }
    void setShowOnDock(bool show);
    Q_INVOKABLE void capture(QQuickWindow *window);

signals:
    void showOnDockChanged();
    void finished(bool saved);

private:
    bool m_showOnDock;
};
