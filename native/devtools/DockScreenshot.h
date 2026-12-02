#pragma once

#include <QObject>
#include <QQuickWindow>

class DockScreenshot final : public QObject
{
    Q_OBJECT

public:
    using QObject::QObject;

    Q_INVOKABLE void capture(QQuickWindow *window);

signals:
    void finished(bool saved);
};
