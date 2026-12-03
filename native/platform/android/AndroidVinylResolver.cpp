#include "AndroidVinylResolver.h"
#include <QJniObject>
#include <QJsonDocument>
#include <QJsonObject>
#include <QCoreApplication>
#include <QQmlEngine>
#include <QQmlContext>
#include "vinyl/VinylResolverAddon.h"

int AndroidVinylResolver::resolve(const QString &videoId)
{
    const int request = ++m_nextRequest;
    const QJsonObject input{{"operation", "resolve"}, {"value", videoId}, {"source", "youtube"}};
    auto *engine = qobject_cast<QQmlEngine *>(parent());
    auto *addon = engine ? qobject_cast<VinylResolverAddon *>(
        engine->rootContext()->contextProperty("VinylResolverAddon").value<QObject *>()) : nullptr;
    catalogueRequest(this, QJsonDocument(input).toJson(QJsonDocument::Compact),
        [this, request](QByteArray bytes) {
            const auto reply = QJsonDocument::fromJson(bytes).object();
            emit resolved(request, reply.value("ok").toBool()
                ? reply.value("data").toObject().toVariantMap()
                : QVariantMap{{"error", reply.value("error").toString()}});
        }, addon ? addon->archivePath() : QString());
    return request;
}

#include <QLocalSocket>
#include <QtEndian>
#include <unistd.h>
#include "vinyl/VinylBackgroundRead.h"

void AndroidVinylResolver::catalogueRequest(QObject *owner, const QByteArray &request,
                                           std::function<void(QByteArray)> done, const QString &archive)
{
    struct Channel {
        int fd = -1;
        ~Channel() {
            if (fd >= 0) ::close(fd);
        }
    };
    vinyl::backgroundRead(owner, [archive] {
        auto channel = std::make_shared<Channel>();
        const auto context = QNativeInterface::QAndroidApplication::context();
        const auto path = QJniObject::fromString(archive);
        channel->fd = QJniObject::callStaticMethod<jint>("org/colosseum/vinyl/CatalogueWorker",
            "open", "(Landroid/content/Context;Ljava/lang/String;)I", context.object(), path.object());
        return channel;
    }, [owner,request,done=std::move(done)](const std::shared_ptr<Channel> &channel) {
        auto *socket = new QLocalSocket(owner);
        if (channel->fd < 0 || !socket->setSocketDescriptor(channel->fd)) {
            socket->deleteLater();
            done(R"({"ok":false,"error":"The music catalogue could not start. Try again."})");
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
