#include "engine/ExtensionsStore.h"
#include "vinyl/VinylProvider.h"
#include "vinyl/VinylResolverAddon.h"

#include <QFile>
#include <QNetworkAccessManager>
#include <QSignalSpy>
#include <QStandardPaths>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTemporaryDir>
#include <QtTest>
#include <openssl/evp.h>

namespace {
constexpr auto packageId = "colosseum.vinyl.ytdlp";

QByteArray fixtureKey()
{
    return QByteArray::fromHex("d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a");
}

QByteArray manifest(const QByteArray &version, const QByteArray &package, bool badSignature)
{
    const auto digest = QCryptographicHash::hash(package, QCryptographicHash::Sha256).toHex();
    const auto size = QByteArray::number(package.size());
    const QByteArray message = QByteArray(packageId) + "/v1\n" + version + '\n' + digest + '\n' + size + '\n';
    // RFC 8032 test vector. This key cannot sign production releases.
    const auto seed = QByteArray::fromHex("9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60");
    auto *key = EVP_PKEY_new_raw_private_key(EVP_PKEY_ED25519, nullptr,
        reinterpret_cast<const unsigned char *>(seed.data()), size_t(seed.size()));
    auto *ctx = EVP_MD_CTX_new();
    QByteArray signature(64, Qt::Uninitialized);
    size_t length = 64;
    const bool signedOk = key && ctx && EVP_DigestSignInit(ctx, nullptr, nullptr, nullptr, key) == 1
        && EVP_DigestSign(ctx, reinterpret_cast<unsigned char *>(signature.data()), &length,
                         reinterpret_cast<const unsigned char *>(message.data()), size_t(message.size())) == 1;
    EVP_MD_CTX_free(ctx);
    EVP_PKEY_free(key);
    if (!signedOk || length != 64) qFatal("Fixture signing failed");
    if (badSignature) signature[0] = char(signature[0] ^ 1);
    return QJsonDocument(QJsonObject{{"id", packageId}, {"version", QString::fromLatin1(version)},
        {"sha256", QString::fromLatin1(digest)}, {"size", package.size()},
        {"signature", QString::fromLatin1(signature.toBase64())}}).toJson(QJsonDocument::Compact);
}

class Feed : public QTcpServer {
public:
    Feed()
    {
        connect(this, &QTcpServer::newConnection, this, [this] {
            auto *socket = nextPendingConnection();
            connect(socket, &QTcpSocket::readyRead, socket, [this, socket] {
                auto request = socket->property("request").toByteArray() + socket->readAll();
                if (!request.contains("\r\n\r\n")) {
                    socket->setProperty("request", request);
                    return;
                }
                const bool isManifest = request.startsWith("GET /manifest.json ");
                if (!isManifest) ++packageRequests;
                const auto body = isManifest ? manifestBody : packageBody;
                socket->write("HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Length: "
                              + QByteArray::number(body.size()) + "\r\n\r\n" + body);
                socket->disconnectFromHost();
            });
            connect(socket, &QTcpSocket::disconnected, socket, &QObject::deleteLater);
        });
    }

    QUrl url() const
    {
        return QUrl(QStringLiteral("http://127.0.0.1:%1/manifest.json").arg(serverPort()));
    }

    void publish(const QByteArray &version, const QByteArray &package, bool badSignature = false)
    {
        manifestBody = manifest(version, package, badSignature);
        packageBody = package;
    }

    QByteArray manifestBody;
    QByteArray packageBody;
    int packageRequests = 0;
};
}

class VinylResolverTest : public QObject {
    Q_OBJECT

private slots:
    void initTestCase() { QStandardPaths::setTestModeEnabled(true); }

    void registryAndAtomicUpdates()
    {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        Feed feed;
        QVERIFY(feed.listen(QHostAddress::LocalHost));
        QNetworkAccessManager network;
        VinylResolverAddon resolver(&network, dir.path(), feed.url(), fixtureKey());
        ExtensionsStore registry(&network);
        registry.registerVinylPackages(feed.url().toString(), [&] { return resolver.version(); },
            [&] { resolver.install(); }, [&] { resolver.uninstall(); });
        connect(&resolver, &VinylResolverAddon::changed, &registry, &ExtensionsStore::vinylPackageChanged);
        connect(&resolver, &VinylResolverAddon::installationFinished,
                &registry, &ExtensionsStore::vinylInstallationFinished);
        QSignalSpy installed(&registry, &ExtensionsStore::installFinished);
        QSignalSpy failed(&registry, &ExtensionsStore::installFailed);
        const auto turntable = QString::fromLatin1(ExtensionsStore::TurntableId);
        const auto resolverId = QString::fromLatin1(packageId);
        QVERIFY(registry.isInstalled(turntable));
        QVERIFY(!registry.isInstalled(resolverId));
        registry.remove(turntable);
        registry.setEnabled(turntable, false);
        const auto required = registry.installed().constLast().toMap();
        QCOMPARE(required.value("id").toString(), turntable);
        QVERIFY(required.value("enabled").toBool());
        QVERIFY(required.value("core").toBool());

        feed.publish("2026.11.23.1", "first fixture", true);
        registry.install(feed.url().toString());
        QTRY_COMPARE(failed.size(), 1);
        QCOMPARE(feed.packageRequests, 0);
        QVERIFY(!registry.isInstalled(resolverId));

        feed.publish("2026.11.23.1", "first fixture");
        registry.install(feed.url().toString());
        QTRY_COMPARE(installed.size(), 1);
        QVERIFY(registry.isInstalled(resolverId));
        const auto firstArchive = resolver.archivePath();
        QVERIFY(QFile::exists(firstArchive));

        feed.publish("2026.11.23.2", "second fixture");
        resolver.checkForUpdate();
        QTRY_VERIFY(resolver.updateAvailable());
        QCOMPARE(feed.packageRequests, 1);
        feed.packageBody[0] = 'x';
        registry.install(feed.url().toString());
        QTRY_COMPARE(failed.size(), 2);
        QCOMPARE(resolver.archivePath(), firstArchive);

        feed.publish("2026.11.23.2", "second fixture");
        registry.install(feed.url().toString());
        QTRY_COMPARE(installed.size(), 2);
        QCOMPARE(resolver.version(), QStringLiteral("2026.11.23.2"));
        QVERIFY(QFile::exists(firstArchive));
        const auto secondArchive = resolver.archivePath();
        QVERIFY(secondArchive != firstArchive);

        feed.publish("2026.11.23.1", "first fixture");
        registry.install(feed.url().toString());
        QTRY_COMPARE(installed.size(), 3);
        QCOMPARE(resolver.archivePath(), secondArchive);
        QCOMPARE(feed.packageRequests, 3);

        VinylResolverAddon reopened(&network, dir.path(), feed.url(), fixtureKey());
        QCOMPARE(reopened.archivePath(), secondArchive);
        // A failed local integrity check recovers the verified previous package.
        QFile damaged(secondArchive);
        QVERIFY(damaged.open(QIODevice::ReadWrite));
        QCOMPARE(damaged.write("x", 1), 1);
        damaged.close();
        VinylResolverAddon recovered(&network, dir.path(), feed.url(), fixtureKey());
        QCOMPARE(recovered.archivePath(), firstArchive);

        feed.publish("2026.11.23.2", "second fixture");
        registry.install(feed.url().toString());
        QTRY_COMPARE(installed.size(), 4);
        VinylResolverAddon repaired(&network, dir.path(), feed.url(), fixtureKey());
        QCOMPARE(repaired.archivePath(), secondArchive);
        registry.removeInstance(feed.url().toString());
        QVERIFY(!registry.isInstalled(resolverId));
        QVERIFY(!QFile::exists(firstArchive));
    }

    void noResolverBlocksOnlyMedia()
    {
        VinylProvider provider(QStringLiteral("fixture-missing.py"));
        provider.setResolverArchive([] { return QString(); });
        QSignalSpy replies(&provider, &VinylProvider::completed);
        provider.warmPlayback();
        const auto play = provider.request("play", "resolve", "dQw4w9WgXcQ");
        QVERIFY(play >= 0);
        QTRY_COMPARE(replies.size(), 1);
        QCOMPARE(replies[0][1].toInt(), play);
        QCOMPARE(replies[0][2].toMap().value("errorCode").toString(), QStringLiteral("yt_dlp_required"));
        QVERIFY(!replies[0][3].toString().isEmpty());
        const auto video = provider.request("video-stream", "resolveVideo", "dQw4w9WgXcQ");
        QVERIFY(video >= 0);
        provider.cancel("video-stream");
        const auto browse = provider.request("browse", "album", "abc");
        QVERIFY(browse >= 0);
        QTRY_COMPARE(replies.size(), 2);
        QCOMPARE(replies[1][1].toInt(), browse);
        QVERIFY(replies[1][2].toMap().value("errorCode").isNull());

        provider.setResolverArchive([] { return QStringLiteral("fixture-package.zip"); });
        const auto allowed = provider.request("play", "resolve", "dQw4w9WgXcQ");
        QVERIFY(allowed >= 0);
        QTRY_COMPARE(replies.size(), 3);
        QCOMPARE(replies[2][1].toInt(), allowed);
        QVERIFY(replies[2][2].toMap().value("errorCode").isNull());
    }

    void liveInstall()
    {
        if (!qEnvironmentVariableIsSet("COLOSSEUM_TEST_LIVE_YTDLP")) QSKIP("Live Worker check is opt-in");
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        QNetworkAccessManager network;
        VinylResolverAddon resolver(&network, dir.path(), VinylResolverAddon::manifestUrl(),
                                     VinylResolverAddon::publicKey());
        QSignalSpy completed(&resolver, &VinylResolverAddon::installationFinished);
        resolver.install();
        QTRY_COMPARE_WITH_TIMEOUT(completed.size(), 1, 65000);
        QVERIFY2(completed[0][0].toBool(), qPrintable(completed[0][1].toString()));
        QVERIFY(QFile::exists(resolver.archivePath()));

        if (!qEnvironmentVariableIsSet("COLOSSEUM_VINYL_PYTHON")) return;
        const QString helper = QFINDTESTDATA("../scripts/vinyl/provider.py");
        QVERIFY(!helper.isEmpty());
        VinylProvider provider(helper, nullptr, 1024 * 1024, {}, dir.filePath("cache"));
        provider.setResolverArchive([&] { return resolver.archivePath(); });
        QSignalSpy streams(&provider, &VinylProvider::completed);
        const int play = provider.request("play", "resolve", "dQw4w9WgXcQ");
        QVERIFY(play >= 0);
        QTRY_COMPARE_WITH_TIMEOUT(streams.size(), 1, 90000);
        QCOMPARE(streams[0][1].toInt(), play);
        const auto failure = streams[0][3].toString();
        QVERIFY2(failure.isEmpty(), qPrintable(failure));
        QVERIFY(QUrl(streams[0][2].toMap().value("url").toString()).scheme() == "https");
    }
};

QTEST_GUILESS_MAIN(VinylResolverTest)
#include "tst_vinyl_resolver_addon.moc"
