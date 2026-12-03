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

#include <QLocalSocket>
#include <QtEndian>
#include <unistd.h>
#include "vinyl/VinylBackgroundRead.h"

void AndroidVinylResolver::catalogueRequest(QObject *owner, const QByteArray &request,
                                           std::function<void(QByteArray)> done)
{
    struct Channel {
        int fd = -1;
        QJniObject provider;
        ~Channel() {
            if (fd >= 0) ::close(fd);
            if (provider.isValid()) provider.callMethod<void>("close");
        }
    };
    vinyl::backgroundRead(owner, [] {
        auto channel = std::make_shared<Channel>();
        auto context = QNativeInterface::QAndroidApplication::context();
        channel->provider = QJniObject::callStaticObjectMethod(
            "org/colosseum/vinyl/ResolverClient", "acquireCatalogue",
            "(Landroid/content/Context;)Landroid/content/ContentProviderClient;", context.object());
        if (!channel->provider.isValid()) return channel;
        channel->fd = QJniObject::callStaticMethod<jint>("org/colosseum/vinyl/ResolverClient",
            "openCatalogue","(Landroid/content/ContentProviderClient;)I",channel->provider.object());
        return channel;
    }, [owner,request,done=std::move(done)](const std::shared_ptr<Channel> &channel) {
        auto *socket = new QLocalSocket(owner);
        if (channel->fd < 0 || !socket->setSocketDescriptor(channel->fd)) {
            socket->deleteLater();
            done(R"({"ok":false,"error":"Install or update the Vinyl extension to use the online catalogue."})");
            return;
        }
        channel->fd = -1;
        auto response = std::make_shared<QByteArray>();
        constexpr int limit = 4 * 1024 * 1024;
        socket->setReadBufferSize(limit + 1);
        QObject::connect(socket,&QLocalSocket::readyRead,socket,[socket,response] {
            response->append(socket->readAll());
            if (response->size() > limit) socket->abort();
        });
        QObject::connect(socket,&QLocalSocket::disconnected,socket,[socket,response,done,channel] {
            response->append(socket->readAll());
            socket->deleteLater();
            done(response->size() <= limit ? *response : QByteArray());
        });
        const quint32 size = qToBigEndian(quint32(request.size()));
        socket->write(reinterpret_cast<const char *>(&size), sizeof(size));
        socket->write(request);
    });
}
