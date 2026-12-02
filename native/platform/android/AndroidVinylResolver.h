#pragma once
#include <QObject>
#include <QVariantMap>

class AndroidVinylResolver : public QObject {
    Q_OBJECT
public:
    using QObject::QObject;
    Q_INVOKABLE int resolve(const QString &videoId);
signals:
    void resolved(int request, const QVariantMap &result);
private:
    int m_nextRequest = 0;
};
