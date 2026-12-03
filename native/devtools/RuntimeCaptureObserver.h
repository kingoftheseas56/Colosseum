#pragma once
#include <QObject>
#include <QString>
#include <QVariantMap>

class RuntimeCaptureObserver final : public QObject {
    Q_OBJECT
public:
    explicit RuntimeCaptureObserver(QObject *parent = nullptr);
    static void installMessageHandler();
    Q_INVOKABLE void record(const QString &kind, const QVariantMap &fields);
protected:
    bool eventFilter(QObject *watched, QEvent *event) override;
private:
    QString m_lastWorld, m_lastSurface;
    bool m_hasNavigation = false;
};
