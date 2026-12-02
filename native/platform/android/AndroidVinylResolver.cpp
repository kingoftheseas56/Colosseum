#include "AndroidVinylResolver.h"
#include <QFutureWatcher>
#include <QJniObject>
#include <QJsonDocument>
#include <QJsonObject>
#include <QCoreApplication>
#include <QtConcurrentRun>

int AndroidVinylResolver::resolve(const QString &videoId)
{
    const int request = ++m_nextRequest;
    auto *watcher = new QFutureWatcher<QVariantMap>(this);
    connect(watcher, &QFutureWatcher<QVariantMap>::finished, this, [this, watcher, request] {
        const auto result = watcher->result();
        watcher->deleteLater();
        emit resolved(request, result);
    });
    watcher->setFuture(QtConcurrent::run([videoId] {
        const auto context = QNativeInterface::QAndroidApplication::context();
        const auto id = QJniObject::fromString(videoId);
        const auto reply = QJniObject::callStaticObjectMethod(
            "org/colosseum/vinyl/ResolverClient", "resolve",
            "(Landroid/content/Context;Ljava/lang/String;)Ljava/lang/String;",
            context.object(), id.object());
        return QJsonDocument::fromJson(reply.toString().toUtf8()).object().toVariantMap();
    }));
    return request;
}
