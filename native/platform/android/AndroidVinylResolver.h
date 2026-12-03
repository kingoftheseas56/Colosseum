#pragma once
#include <QObject>
#include <functional>
#include <QVariantMap>

class AndroidVinylResolver : public QObject {
    Q_OBJECT
public:
    using QObject::QObject;
    static void catalogueRequest(QObject *owner, const QByteArray &request, std::function<void(QByteArray)> done,
                                 const QString &archive = {});
    Q_INVOKABLE int resolve(const QString &videoId);
signals:
    void resolved(int request, const QVariantMap &result);
private:
    int m_nextRequest = 0;
};
