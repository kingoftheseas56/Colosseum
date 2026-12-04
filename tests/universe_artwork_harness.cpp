#include "engine/SourceContentStore.h"
#include "engine/UniverseArtworkImageProvider.h"

#include <QBuffer>
#include <QCryptographicHash>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QGuiApplication>
#include <QImage>
#include <QJsonArray>
#include <QJsonDocument>
#include <QNetworkAccessManager>
#include <QNetworkProxy>
#include <QNetworkRequest>
#include <QProcess>
#include <QQmlComponent>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQuickItem>
#include <QQuickWindow>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTemporaryDir>
#include <cstdio>
#include <cstdlib>
#include <memory>

namespace {
const QString volumeKey = QStringLiteral("assets/universes/catalogue/mal/651/volume-2.jpg");
const QString materialKey = QStringLiteral("assets/universes/ghibli/material.png");
const QRgb volumeColor = qRgb(200, 40, 50);
const QRgb materialColor = qRgb(40, 60, 50);

void require(bool condition, const char* description)
{
    if (condition) return;
    std::fprintf(stderr, "FAIL: %s\n", description);
    std::exit(1);
}

QByteArray png(QRgb color)
{
    QImage image(16, 25, QImage::Format_RGB32);
    image.fill(color);
    QByteArray bytes;
    QBuffer buffer(&bytes);
    buffer.open(QIODevice::WriteOnly);
    require(image.save(&buffer, "PNG"), "encode fixture image");
    return bytes;
}

QString digest(const QByteArray& bytes)
{
    return QString::fromLatin1(QCryptographicHash::hash(bytes, QCryptographicHash::Sha256).toHex());
}

QJsonObject object(const QByteArray& bytes)
{
    const auto sha = digest(bytes);
    return {{"sha256", sha}, {"path", "/assets/content/" + sha + ".png"}, {"bytes", bytes.size()}};
}

QString path(const QJsonObject& metadata)
{
    return metadata.value("path").toString();
}

template<class Predicate> void until(Predicate condition, const char* description)
{
    QElapsedTimer timer;
    timer.start();
    while (!condition() && timer.elapsed() < 7000)
        QCoreApplication::processEvents(QEventLoop::AllEvents, 10);
    require(condition(), description);
}

class FixtureNetwork final : public QNetworkAccessManager
{
public:
    explicit FixtureNetwork(const QUrl& route) : m_route(route) { setProxy(QNetworkProxy::NoProxy); }
    int requests = 0;
protected:
    QNetworkReply* createRequest(Operation operation, const QNetworkRequest& original,
                                 QIODevice* outgoing) override
    {
        ++requests;
        auto request = original;
        if (request.url().host() == QLatin1String("provider.example"))
            request.setUrl(m_route.resolved(QUrl(request.url().path())));
        return QNetworkAccessManager::createRequest(operation, request, outgoing);
    }
private:
    QUrl m_route;
};

void verifyDisplay(SourceContentStore& owner, const QUrl& base, QRgb expectedColor)
{
    const bool cold = owner.artworkGeneration() == 0;
    QQmlEngine engine;
    engine.addImageProvider("universe-art", new UniverseArtworkImageProvider(&owner));
    engine.rootContext()->setContextProperty("Content", &owner);
    engine.rootContext()->setContextProperty("ProbeSource", volumeKey);
    QQmlComponent component(&engine);
    component.setData("import QtQuick\n"
                      "import \"UniverseContentApi.js\" as UniverseContent\n"
                      "Image { source: UniverseContent.visual(ProbeSource, Content, \"\"); "
                      "width: 12; height: 19; sourceSize.width: 12; asynchronous: true }", base);
    QQuickWindow window;
    window.resize(12, 19);
    const std::unique_ptr<QObject> object(component.create());
    if (!object) qCritical().noquote() << component.errorString();
    auto* item = qobject_cast<QQuickItem*>(object.get());
    require(item, "real QML image constructed");
    if (cold) require(item->property("source").toUrl().isEmpty(), "cold binding initially uses its empty fallback");
    item->setParentItem(window.contentItem());
    window.show();
    const auto status = [&] { return item->property("status").toInt(); };
    until([&] { return status() == 1 || status() == 3; }, "QML provider completes");
    require(status() == 1, "verified artwork is usable by a QML Image");
    require(item->property("source").toUrl().scheme() == QLatin1String("image"),
            "real QML binding selects the native image provider");
    const QImage rendered = window.grabWindow();
    require(!rendered.isNull(), "QML Image renders an offscreen frame");
    require(rendered.pixelColor(rendered.width() / 2, rendered.height() / 2) == QColor::fromRgb(expectedColor),
            "QML Image paints the exact verified artwork color");
}

QUrl resolve(SourceContentStore& owner, const QString& key, const char* check)
{
    bool finished = false;
    QUrl result;
    owner.resolveArtwork(key, [&](const QUrl& file) {
        result = file;
        finished = true;
    });
    until([&] { return finished; }, check);
    return result;
}

QByteArray readLocal(const QUrl& file)
{
    require(file.isLocalFile(), "artwork has a disk-local URL");
    QFile source(file.toLocalFile());
    require(source.open(QIODevice::ReadOnly), "disk-local artwork opens");
    return source.readAll();
}

void verifyOfflineProcess(const QUrl& base, const QUrl& origin, const QString& cache)
{
    FixtureNetwork network(origin);
    SourceContentStore owner;
    owner.configureArtwork(&network, origin, cache);
    require(owner.artworkGeneration() == 1, "offline process reloads persisted artwork manifest");
    verifyDisplay(owner, base, volumeColor);
    require(readLocal(resolve(owner, volumeKey, "cached cover resolution completes")) == png(volumeColor),
            "offline process resolves first-open cover");
    require(readLocal(resolve(owner, materialKey, "cached material resolution completes")) == png(materialColor),
            "offline process resolves unseen warmed material");
    const auto materialSource = owner.artworkUrl(materialKey);
    require(readLocal(owner.artworkLocalFile(materialSource)) == png(materialColor),
            "offline material texture URL has exact verified bytes");
    require(network.requests == 0, "offline process reads verified cache without trying provider");
    std::puts("Offline artwork subprocess PASS");
}
}

int main(int argc, char** argv)
{
    QGuiApplication app(argc, argv);
    const auto arguments = app.arguments();
    require(arguments.size() == 2 || (arguments.size() == 5 && arguments.at(2) == "--offline"),
            "repository path supplied to QML fixture");
    const QUrl base = QUrl::fromLocalFile(QDir(arguments.at(1)).filePath("qml/artwork-probe.qml"));
    if (arguments.size() == 5) {
        verifyOfflineProcess(base, QUrl(arguments.at(3)), arguments.at(4));
        return 0;
    }
    QTemporaryDir directory;
    require(directory.isValid(), "isolated durable cache");
    {
        const QUrl origin(QStringLiteral("https://colosseum-universe-art.colosseum-watchparty-relay.workers.dev"));
        FixtureNetwork network(origin);
        SourceContentStore owner;
        owner.configureArtwork(&network, origin, directory.filePath("release"),
                               arguments.at(1) + QStringLiteral("/assets/content-starter/universe-art.json"));
        require(owner.assetUrl("../assets/universes/hall/attack-on-titan/author.webp")
                    .startsWith(QStringLiteral("image://universe-art/")) && network.requests == 0,
                "the release index resolves Hall art before any network requests");
    }
    QTcpServer server;
    require(server.listen(QHostAddress::LocalHost), "loopback artwork Worker fixture");
    const QUrl origin(QStringLiteral("http://127.0.0.1:%1").arg(server.serverPort()));

    const auto volume = png(volumeColor);
    const auto advertisedPrimary = png(qRgb(200, 40, 51));
    const auto material = png(materialColor);
    auto coverMetadata = object(volume);
    coverMetadata.insert("primaryUrl", "https://provider.example/volume-2");
    coverMetadata.insert("sourceSha256", digest(advertisedPrimary));
    coverMetadata.insert("sourceBytes", advertisedPrimary.size());
    const auto materialMetadata = object(material);
    const auto manifest = QJsonDocument(QJsonObject{
        {"schemaVersion", 1},
        {"revision", digest(volume + material)},
        {"assets", QJsonObject{{volumeKey, coverMetadata}, {materialKey, materialMetadata}}},
        {"groups", QJsonObject{{"studio-ghibli", QJsonArray{volumeKey, materialKey}}}}
    }).toJson(QJsonDocument::Compact);
    QHash<QString, int> requests;
    QObject::connect(&server, &QTcpServer::newConnection, &app, [&] {
        while (server.hasPendingConnections()) {
            auto* socket = server.nextPendingConnection();
            const auto headers = std::make_shared<QByteArray>();
            QObject::connect(socket, &QTcpSocket::disconnected, socket, &QObject::deleteLater);
            QObject::connect(socket, &QTcpSocket::readyRead, socket, [&, socket, headers] {
                headers->append(socket->readAll());
                if (!headers->contains("\r\n\r\n")) return;
                const QString request = QString::fromLatin1(headers->split(' ').value(1));
                ++requests[request];
                QByteArray body;
                if (request == "/manifest.json") body = manifest;
                if (request == "/volume-2") body = QByteArray(advertisedPrimary.size(), 'x');
                if (request == path(coverMetadata)) body = volume;
                if (request == path(materialMetadata)) body = material;
                socket->write(QByteArray("HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Length: ")
                    + QByteArray::number(body.size()) + "\r\n\r\n" + body);
                socket->disconnectFromHost();
            });
        }
    });

    QUrl coverFile;
    {
        FixtureNetwork network(origin);
        SourceContentStore owner;
        owner.configureArtwork(&network, origin, directory.path());
        require(network.requests == 0, "fresh cache does not download before first artwork binding");
        verifyDisplay(owner, base, volumeColor);
        require(owner.artworkGeneration() == 1 && requests["/manifest.json"] == 1,
                "first artwork binding installs the manifest and re-evaluates when ready");
        require(owner.artworkUrl("assets/universes/catalogue/mal/651/volume-3.jpg").isEmpty(),
                "an adjacent volume inherits no series artwork");
        const auto coverSource = owner.artworkUrl("../" + volumeKey);
        const auto installedUrl = QUrl::fromLocalFile(QDir::current().filePath(volumeKey)).toString();
        require(owner.artworkUrl(installedUrl) == coverSource, "absolute installed URL uses the same remote key");
        owner.warmUniverseArtwork("studio-ghibli");
        coverFile = owner.artworkLocalFile(coverSource);
        require(readLocal(coverFile) == volume, "Quick 3D receives exact verified volume bytes on disk");
        require(requests["/volume-2"] == 1 && requests[path(coverMetadata)] == 1,
                "wrong primary image falls back once and warming coalesces with visible request");
        until([&] { return !owner.artworkLocalFile(owner.artworkUrl(materialKey)).isEmpty(); },
              "first open warms artwork that was never displayed");
        require(requests[path(materialMetadata)] == 1, "nonvisible material downloaded once");
        require(owner.generation() == 0, "artwork origin leaves catalogue data authority alone");
    }
    {
        QTemporaryDir installation;
        require(installation.isValid(), "isolated packaged artwork fixture");
        QFile packaged(installation.filePath("universe-art.json"));
        require(packaged.open(QIODevice::WriteOnly) && packaged.write(manifest) == manifest.size(),
                "write the index distributed with the native release");
        packaged.close();
        FixtureNetwork network(origin);
        SourceContentStore owner;
        owner.configureArtwork(&network, origin, installation.filePath("cache"), packaged.fileName());
        require(owner.assetUrl("../" + volumeKey).startsWith(QStringLiteral("image://universe-art/")),
                "a reference to stripped artwork resolves through the packaged index");
        verifyDisplay(owner, base, volumeColor);
        require(requests["/manifest.json"] == 1 && requests["/volume-2"] == 1
                && requests[path(coverMetadata)] == 2,
                "the packaged index fetches only its immutable object without refreshing data or consulting the provider");
        require(owner.generation() == 0, "no curated content revision was loaded from the network");
    }
    server.close();
    QProcess reopened;
    reopened.setProcessChannelMode(QProcess::ForwardedChannels);
    reopened.start(app.applicationFilePath(), {arguments.at(1), "--offline", origin.toString(), directory.path()});
    require(reopened.waitForStarted(), "fresh offline process starts");
    require(reopened.waitForFinished(15000), "fresh offline process completes");
    require(reopened.exitStatus() == QProcess::NormalExit && reopened.exitCode() == 0,
            "fresh offline process validates persisted artwork");

    QFile corrupted(coverFile.toLocalFile());
    require(corrupted.open(QIODevice::WriteOnly | QIODevice::Truncate), "open disk corruption fixture");
    require(corrupted.write(QByteArray(volume.size(), 'x')) == volume.size(), "corrupt exact bytes without size change");
    corrupted.close();
    {
        auto network = std::make_unique<FixtureNetwork>(origin);
        SourceContentStore owner;
        owner.configureArtwork(network.get(), origin, directory.path());
        network.reset();
        const auto coverSource = owner.artworkUrl(volumeKey);
        require(resolve(owner, volumeKey, "corrupt cache resolution completes").isEmpty(),
                "offline corrupt artwork is rejected");
        require(owner.artworkLocalFile(coverSource).isEmpty(), "corrupt cached file never reaches a 3D texture");
    }
    std::puts("Universe artwork loopback PASS (lazy open, pinned fallback, QML image, local texture, offline and corrupt-cache rejection)");
    return 0;
}
