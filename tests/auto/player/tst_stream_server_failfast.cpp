#include "player/streamserver.h"

#include <QCoreApplication>
#include <QFile>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QRegularExpression>
#include <QSignalSpy>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTemporaryDir>
#include <QTest>

#include <memory>

namespace {

#if defined(Q_OS_WIN)
constexpr auto kEngineName = "colosseum-stream.exe";
#else
constexpr auto kEngineName = "colosseum-stream";
#endif
constexpr auto kUnavailableMessage =
    "Streaming engine unavailable. Repair or reinstall Colosseum.";

class ScopedEnvironment {
public:
    ScopedEnvironment(const char *name, const QByteArray &value)
        : m_name(name), m_wasSet(qEnvironmentVariableIsSet(name)), m_oldValue(qgetenv(name))
    {
        qputenv(m_name, value);
    }

    ~ScopedEnvironment()
    {
        if (m_wasSet)
            qputenv(m_name, m_oldValue);
        else
            qunsetenv(m_name);
    }

private:
    const char *m_name;
    bool m_wasSet;
    QByteArray m_oldValue;
};

bool stageFakeRuntime(const QString &runtimeDir)
{
    const QDir appDir(QCoreApplication::applicationDirPath());
    const QString fixture = appDir.filePath(QStringLiteral("fake_stream_engine")
#if defined(Q_OS_WIN)
                                             + QStringLiteral(".exe")
#endif
    );
    if (!QFile::copy(fixture, QDir(runtimeDir).filePath(QString::fromLatin1(kEngineName))))
        return false;
#if defined(Q_OS_WIN)
    for (const QString &dll : {QStringLiteral("Qt6Core.dll"), QStringLiteral("Qt6Network.dll")}) {
        if (!QFile::copy(appDir.filePath(dll), QDir(runtimeDir).filePath(dll)))
            return false;
    }
#endif
    return true;
}

} // namespace

class tst_stream_server_failfast : public QObject
{
    Q_OBJECT

private slots:
    void failedStartReportsAndCanRetry();
    void hungChildTimesOutAndCanRetry();
    void ownedChildWithDeadListenerRestartsPendingPlay();
    void readyChildShutdownIsNotReportedAsStartupFailure();
    void ownEngineAnswersSettings();
    void warmSourceRequestsExactRangeSilentlyAndKeepsPrefetch();
    void warmSourceCancelsOnSwitchCancelAndInvalidInput();
    void warmSourcePlayAdoptsMatchingAndCancelsOther();
    void warmSourceFailuresAndColdStartStaySilent();
    void warmSourceCancelWhileWaitingForEngine();
};

void tst_stream_server_failfast::hungChildTimesOutAndCanRetry()
{
    QTemporaryDir runtimeDir;
    QVERIFY(runtimeDir.isValid());

    QVERIFY(stageFakeRuntime(runtimeDir.path()));

    ScopedEnvironment runtimeOverride("COLOSSEUM_STREAM_SERVER", runtimeDir.path().toUtf8());
    ScopedEnvironment mode("COLOSSEUM_FAKE_ENGINE_MODE", QByteArrayLiteral("hang-before-ready"));
    StreamServer stream;
    QSignalSpy errorSpy(&stream, &StreamServer::streamError);

    stream.play(QStringLiteral("0123456789abcdef0123456789abcdef01234567"), 0);
    QTRY_VERIFY_WITH_TIMEOUT(stream.engineUnavailable(), 3000);
    QVERIFY(!stream.starting());
    QVERIFY(!stream.ready());
    QCOMPARE(errorSpy.count(), 1);

    stream.play(QStringLiteral("fedcba9876543210fedcba9876543210fedcba98"), 0);
    QTRY_COMPARE_WITH_TIMEOUT(errorSpy.count(), 2, 3000);
    QVERIFY(!stream.starting());
}

void tst_stream_server_failfast::ownedChildWithDeadListenerRestartsPendingPlay()
{
    QTemporaryDir runtimeDir;
    QVERIFY(runtimeDir.isValid());

    QVERIFY(stageFakeRuntime(runtimeDir.path()));

    const QString marker = runtimeDir.filePath(QStringLiteral("listener-dropped"));
    ScopedEnvironment runtimeOverride("COLOSSEUM_STREAM_SERVER", runtimeDir.path().toUtf8());
    ScopedEnvironment mode("COLOSSEUM_FAKE_ENGINE_MODE", QByteArrayLiteral("drop-once"));
    ScopedEnvironment markerOverride("COLOSSEUM_FAKE_ENGINE_MARKER", marker.toUtf8());
    StreamServer stream;
    QSignalSpy readySpy(&stream, &StreamServer::streamReady);
    QSignalSpy errorSpy(&stream, &StreamServer::streamError);

    stream.warmUp();
    QTRY_VERIFY_WITH_TIMEOUT(stream.ready(), 3000);
    QTRY_VERIFY_WITH_TIMEOUT(QFile::exists(marker), 3000);

    const QString hash = QStringLiteral("0123456789abcdef0123456789abcdef01234567");
    // Every download survives the restart; of the plays, only the newest still matters.
    QSignalSpy fetchSpy(&stream, &StreamServer::fetchReady);
    constexpr int requestCount = 12;
    for (int fileIdx = 0; fileIdx < requestCount; ++fileIdx) {
        stream.prefetch(hash, fileIdx);
        stream.play(hash, fileIdx);
    }
    QTRY_COMPARE_WITH_TIMEOUT(fetchSpy.count(), requestCount, 12000);
    QTRY_COMPARE_WITH_TIMEOUT(readySpy.count(), 1, 6000);
    QCOMPARE(errorSpy.count(), 0);
    QCOMPARE(readySpy.at(0).at(1).toString(), hash);
    QCOMPARE(readySpy.at(0).at(2).toInt(), requestCount - 1);
    QVERIFY(stream.ready());
}

void tst_stream_server_failfast::readyChildShutdownIsNotReportedAsStartupFailure()
{
#if !defined(Q_OS_LINUX)
    QSKIP("Linux packaged-runtime shutdown regression");
#else
    QTemporaryDir runtimeDir;
    QVERIFY(runtimeDir.isValid());

    QFile runtime(runtimeDir.filePath(QString::fromLatin1(kEngineName)));
    QVERIFY(runtime.open(QIODevice::WriteOnly));
    const QByteArray script =
        "#!/bin/sh\n"
        "echo 'EngineFS server started at http://127.0.0.1:11470'\n"
        "trap 'exit 0' TERM INT\n"
        "while :; do sleep 1; done\n";
    QCOMPARE(runtime.write(script), script.size());
    runtime.close();
    QVERIFY(runtime.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner
                                   | QFileDevice::ExeOwner));

    ScopedEnvironment runtimeOverride("COLOSSEUM_STREAM_SERVER", runtimeDir.path().toUtf8());
    QTest::failOnWarning(QRegularExpression(QStringLiteral(".*engine failed before ready.*")));
    {
        StreamServer stream;
        stream.warmUp();
        QTRY_VERIFY_WITH_TIMEOUT(stream.ready(), 6000);
    }
#endif
}

void tst_stream_server_failfast::failedStartReportsAndCanRetry()
{
    QTemporaryDir runtimeDir;
    QVERIFY(runtimeDir.isValid());

    QFile invalidRuntime(runtimeDir.filePath(QString::fromLatin1(kEngineName)));
    QVERIFY(invalidRuntime.open(QIODevice::WriteOnly));
    QVERIFY(invalidRuntime.write("not a runtime executable") > 0);
    invalidRuntime.close();
    QVERIFY(invalidRuntime.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner
                                          | QFileDevice::ExeOwner));

    ScopedEnvironment runtimeOverride("COLOSSEUM_STREAM_SERVER", runtimeDir.path().toUtf8());
    StreamServer stream;
    QSignalSpy errorSpy(&stream, &StreamServer::streamError);

    stream.play(QStringLiteral("0123456789abcdef0123456789abcdef01234567"), 0);
    QTRY_VERIFY_WITH_TIMEOUT(stream.engineUnavailable(), 6000);
    QVERIFY(!stream.starting());
    QVERIFY(!stream.ready());
    QCOMPARE(errorSpy.count(), 1);
    QCOMPARE(errorSpy.at(0).at(0).toString(), QString::fromUtf8(kUnavailableMessage));

    // A FailedToStart callback must not leave m_proc/m_starting wedged: a later
    // play() must get a fresh probe and produce a fresh actionable error.
    stream.play(QStringLiteral("fedcba9876543210fedcba9876543210fedcba98"), 0);
    QTRY_COMPARE_WITH_TIMEOUT(errorSpy.count(), 2, 6000);
    QVERIFY(stream.engineUnavailable());
    QVERIFY(!stream.starting());
}

void tst_stream_server_failfast::ownEngineAnswersSettings()
{
    StreamServer stream;
    QSignalSpy errorSpy(&stream, &StreamServer::streamError);

    stream.warmUp();
    QTRY_VERIFY_WITH_TIMEOUT(stream.ready(), 3000);
    QCOMPARE(errorSpy.count(), 0);

    const QString hash = QStringLiteral("0123456789abcdef0123456789abcdef01234567");
    QUrl settings(stream.streamUrl(hash, 0));
    settings.setPath(QStringLiteral("/settings"));
    QNetworkAccessManager network;
    QNetworkRequest request(settings);
    request.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
    std::unique_ptr<QNetworkReply> reply(network.post(request, QByteArray("{\"btMaxConnections\":200}")));
    QTRY_VERIFY_WITH_TIMEOUT(reply->isFinished(), 3000);
    QCOMPARE(reply->error(), QNetworkReply::NoError);
    QVERIFY(reply->readAll().contains("\"btMaxConnections\":200"));
}

namespace {

struct RecordedRequest {
    QByteArray method;
    QByteArray path;
    QByteArray range;
    bool disconnected = false;
    bool heldOpen = false;
    QTcpSocket *socket = nullptr;
};

class LocalEngineStub : public QObject {
public:
    QTcpServer server;
    QList<std::shared_ptr<RecordedRequest>> requests;
    std::function<void(const std::shared_ptr<RecordedRequest> &, QTcpSocket *)> handler;

    bool start()
    {
        connect(&server, &QTcpServer::newConnection, this, [this]() {
            while (server.hasPendingConnections()) {
                QTcpSocket *socket = server.nextPendingConnection();
                auto buf = std::make_shared<QByteArray>();
                connect(socket, &QTcpSocket::readyRead, this, [this, socket, buf]() {
                    buf->append(socket->readAll());
                    const int headEnd = buf->indexOf("\r\n\r\n");
                    if (headEnd < 0)
                        return;
                    const QByteArray head = buf->left(headEnd);
                    buf->remove(0, headEnd + 4);
                    const QList<QByteArray> lines = head.split('\n');
                    if (lines.isEmpty())
                        return;
                    const QList<QByteArray> parts = lines.first().trimmed().split(' ');
                    auto rec = std::make_shared<RecordedRequest>();
                    rec->socket = socket;
                    rec->method = parts.value(0);
                    rec->path = parts.value(1);
                    for (int i = 1; i < lines.size(); ++i) {
                        const QByteArray line = lines.at(i).trimmed();
                        if (line.toLower().startsWith("range:"))
                            rec->range = line.mid(6).trimmed();
                    }
                    requests.append(rec);
                    connect(socket, &QTcpSocket::disconnected, this, [rec]() {
                        rec->disconnected = true;
                    });
                    if (handler)
                        handler(rec, socket);
                });
            }
        });
        return server.listen(QHostAddress::LocalHost, 0);
    }

    static void replyJson(QTcpSocket *socket, int status, const QByteArray &body)
    {
        const QByteArray reason = status == 200 ? "OK" : "Error";
        socket->write("HTTP/1.1 " + QByteArray::number(status) + " " + reason
                      + "\r\nContent-Type: application/json\r\nContent-Length: "
                      + QByteArray::number(body.size()) + "\r\nConnection: close\r\n\r\n" + body);
        socket->disconnectFromHost();
    }

    static void replyRange206(QTcpSocket *socket, qint64 len, const QByteArray &chunk, bool closeNow)
    {
        socket->write("HTTP/1.1 206 Partial Content\r\nContent-Type: application/octet-stream\r\n"
                      "Accept-Ranges: bytes\r\nContent-Length: " + QByteArray::number(len)
                      + "\r\nContent-Range: bytes 0-" + QByteArray::number(len - 1)
                      + "/100000000\r\nConnection: close\r\n\r\n" + chunk);
        if (closeNow)
            socket->disconnectFromHost();
    }
};

} // namespace

void tst_stream_server_failfast::warmSourceRequestsExactRangeSilentlyAndKeepsPrefetch()
{
    LocalEngineStub engine;
    QVERIFY(engine.start());
    int rangeCompleted = 0;
    const QString hash = QStringLiteral("0123456789abcdef0123456789abcdef01234567");
    engine.handler = [&rangeCompleted](const std::shared_ptr<RecordedRequest> &rec, QTcpSocket *s) {
        if (rec->path == "/settings") {
            LocalEngineStub::replyJson(s, 200, "{\"btMaxConnections\":200}");
        } else if (rec->path.endsWith("/create")) {
            LocalEngineStub::replyJson(s, 200, "{\"files\":[]}");
        } else if (rec->method == "GET") {
            LocalEngineStub::replyRange206(s, 8388608, QByteArray(65536, 'x'), false);
            for (int i = 1; i < 128; ++i)
                s->write(QByteArray(65536, 'x'));
            s->disconnectFromHost();
            ++rangeCompleted;
        }
    };

    StreamServer stream(engine.server.serverPort(), nullptr);
    QSignalSpy readySpy(&stream, &StreamServer::streamReady);
    QSignalSpy fetchSpy(&stream, &StreamServer::fetchReady);
    QSignalSpy errorSpy(&stream, &StreamServer::streamError);

    stream.warmSource(hash.toUpper(), 5);
    // Duplicate call while active must not issue a second /create or GET.
    stream.warmSource(hash, 5);
    QTRY_COMPARE_WITH_TIMEOUT(rangeCompleted, 1, 5000);
    QTest::qWait(50);

    int creates = 0, gets = 0, removes = 0;
    for (const auto &r : engine.requests) {
        if (r->path.endsWith("/remove")) ++removes;
        if (r->path == "/" + hash.toUtf8() + "/create" && r->method == "POST") ++creates;
        if (r->path == "/" + hash.toUtf8() + "/5" && r->method == "GET") {
            ++gets;
            QCOMPARE(r->range, QByteArrayLiteral("bytes=0-8388607"));
        }
    }
    QCOMPARE(creates, 1);
    QCOMPARE(gets, 1);
    QCOMPARE(removes, 0);
    QCOMPARE(readySpy.count(), 0);
    QCOMPARE(fetchSpy.count(), 0);
    QCOMPARE(errorSpy.count(), 0);

    // prefetch() continues to serve downloads without issuing a ranged GET.
    const QString dlHash = QStringLiteral("fedcba9876543210fedcba9876543210fedcba98");
    stream.prefetch(dlHash, 2);
    QTRY_COMPARE_WITH_TIMEOUT(fetchSpy.count(), 1, 3000);
    QCOMPARE(fetchSpy.at(0).at(1).toString(), dlHash);
    QCOMPARE(fetchSpy.at(0).at(2).toInt(), 2);
    QCOMPARE(readySpy.count(), 0);
    QCOMPARE(errorSpy.count(), 0);
    int dlGets = 0;
    for (const auto &r : engine.requests) {
        if (r->path == "/" + dlHash.toUtf8() + "/2" && r->method == "GET")
            ++dlGets;
    }
    QCOMPARE(dlGets, 0);
}

void tst_stream_server_failfast::warmSourceCancelsOnSwitchCancelAndInvalidInput()
{
    LocalEngineStub engine;
    QVERIFY(engine.start());
    QList<std::shared_ptr<RecordedRequest>> heldGets;
    QTcpSocket *heldCreate = nullptr;
    const QString hash = QStringLiteral("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa");
    const QString hashB = QStringLiteral("bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb");
    engine.handler = [&heldGets, &heldCreate, hashB](const std::shared_ptr<RecordedRequest> &rec, QTcpSocket *s) {
        if (rec->path == "/settings") {
            LocalEngineStub::replyJson(s, 200, "{}");
        } else if (rec->path == "/" + hashB.toUtf8() + "/create") {
            rec->heldOpen = true;
            heldCreate = s;
        } else if (rec->path.endsWith("/create")) {
            LocalEngineStub::replyJson(s, 200, "{\"files\":[]}");
        } else if (rec->method == "GET") {
            rec->heldOpen = true;
            heldGets.append(rec);
            LocalEngineStub::replyRange206(s, 8388608, QByteArray(1024, 'a'), false);
        }
    };

    StreamServer stream(engine.server.serverPort(), nullptr);
    QSignalSpy readySpy(&stream, &StreamServer::streamReady);
    QSignalSpy fetchSpy(&stream, &StreamServer::fetchReady);
    QSignalSpy errorSpy(&stream, &StreamServer::streamError);

    // Same hash, different fileIdx cancels the first GET and warms the second.
    stream.warmSource(hash, 2);
    QTRY_COMPARE_WITH_TIMEOUT(heldGets.size(), 1, 3000);
    stream.warmSource(hash, 3);
    QTRY_VERIFY_WITH_TIMEOUT(heldGets.at(0)->disconnected, 3000);
    QTRY_COMPARE_WITH_TIMEOUT(heldGets.size(), 2, 3000);
    QCOMPARE(heldGets.at(1)->path, "/" + hash.toUtf8() + "/3");

    // Invalid input (fileIdx < 0) cancels the active warm-up silently.
    stream.warmSource(hash, -1);
    QTRY_VERIFY_WITH_TIMEOUT(heldGets.at(1)->disconnected, 3000);

    // Cancel while waiting for /create aborts it and never sends GET.
    stream.warmSource(hashB, 1);
    QTRY_VERIFY_WITH_TIMEOUT(heldCreate != nullptr, 3000);
    stream.cancelWarmSource();
    QTRY_VERIFY_WITH_TIMEOUT(heldCreate->state() == QAbstractSocket::UnconnectedState, 3000);
    QTest::qWait(50);

    int hashBGets = 0, removes = 0;
    for (const auto &r : engine.requests) {
        if (r->path.endsWith("/remove")) ++removes;
        if (r->path == "/" + hashB.toUtf8() + "/1" && r->method == "GET") ++hashBGets;
    }
    QCOMPARE(hashBGets, 0);
    QCOMPARE(removes, 0);
    QCOMPARE(readySpy.count(), 0);
    QCOMPARE(fetchSpy.count(), 0);
    QCOMPARE(errorSpy.count(), 0);
}

void tst_stream_server_failfast::warmSourcePlayAdoptsMatchingAndCancelsOther()
{
    LocalEngineStub engine;
    QVERIFY(engine.start());
    QList<std::shared_ptr<RecordedRequest>> heldGets;
    engine.handler = [&heldGets](const std::shared_ptr<RecordedRequest> &rec, QTcpSocket *s) {
        if (rec->path == "/settings") {
            LocalEngineStub::replyJson(s, 200, "{}");
        } else if (rec->path.endsWith("/create")) {
            LocalEngineStub::replyJson(s, 200, "{\"files\":[]}");
        } else if (rec->method == "GET") {
            rec->heldOpen = true;
            heldGets.append(rec);
            LocalEngineStub::replyRange206(s, 8388608, QByteArray(1024, 'p'), false);
        }
    };

    StreamServer stream(engine.server.serverPort(), nullptr);
    QSignalSpy readySpy(&stream, &StreamServer::streamReady);
    QSignalSpy errorSpy(&stream, &StreamServer::streamError);
    const QString hash = QStringLiteral("cccccccccccccccccccccccccccccccccccccccc");
    const QString otherHash = QStringLiteral("dddddddddddddddddddddddddddddddddddddddd");

    // Picking the same hash + fileIdx adopts the warm-up; later cancel does nothing.
    stream.warmSource(hash, 2);
    QTRY_COMPARE_WITH_TIMEOUT(heldGets.size(), 1, 3000);
    stream.play(hash.toUpper(), 2);
    QTRY_COMPARE_WITH_TIMEOUT(readySpy.count(), 1, 3000);
    stream.cancelWarmSource();
    QTest::qWait(100);
    QVERIFY(!heldGets.at(0)->disconnected);

    // Picking a different source cancels the previously adopted warm-up.
    stream.play(otherHash, 0);
    QTRY_VERIFY_WITH_TIMEOUT(heldGets.at(0)->disconnected, 3000);
    QTRY_COMPARE_WITH_TIMEOUT(readySpy.count(), 2, 3000);
    QCOMPARE(errorSpy.count(), 0);
}

void tst_stream_server_failfast::warmSourceFailuresAndColdStartStaySilent()
{
    // 1. /create returning 500 stays silent and does not retry.
    {
        LocalEngineStub engine;
        QVERIFY(engine.start());
        int creates = 0, gets = 0;
        engine.handler = [&creates, &gets](const std::shared_ptr<RecordedRequest> &rec, QTcpSocket *s) {
            if (rec->path == "/settings") {
                LocalEngineStub::replyJson(s, 200, "{}");
            } else if (rec->path.endsWith("/create")) {
                ++creates;
                LocalEngineStub::replyJson(s, 500, "{}");
            } else if (rec->method == "GET") {
                ++gets;
                LocalEngineStub::replyJson(s, 500, "{}");
            }
        };
        StreamServer stream(engine.server.serverPort(), nullptr);
        QSignalSpy readySpy(&stream, &StreamServer::streamReady);
        QSignalSpy fetchSpy(&stream, &StreamServer::fetchReady);
        QSignalSpy errorSpy(&stream, &StreamServer::streamError);
        stream.warmSource(QStringLiteral("eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee"), 0);
        QTRY_COMPARE_WITH_TIMEOUT(creates, 1, 3000);
        QTest::qWait(100);
        QCOMPARE(creates, 1);
        QCOMPARE(gets, 0);
        QCOMPARE(readySpy.count(), 0);
        QCOMPARE(fetchSpy.count(), 0);
        QCOMPARE(errorSpy.count(), 0);
    }

    // 2. Connection refused drops warm-up silently without restarting/retrying.
    {
        LocalEngineStub engine;
        QVERIFY(engine.start());
        int settingsCount = 0;
        engine.handler = [&settingsCount](const std::shared_ptr<RecordedRequest> &rec, QTcpSocket *s) {
            if (rec->path == "/settings") {
                ++settingsCount;
                LocalEngineStub::replyJson(s, 200, "{}");
            } else {
                s->abort();
            }
        };
        StreamServer stream(engine.server.serverPort(), nullptr);
        QSignalSpy readySpy(&stream, &StreamServer::streamReady);
        QSignalSpy fetchSpy(&stream, &StreamServer::fetchReady);
        QSignalSpy errorSpy(&stream, &StreamServer::streamError);
        stream.warmUp();
        QTRY_COMPARE_WITH_TIMEOUT(settingsCount, 1, 3000);
        QTest::qWait(50);
        // Close the listener so warmSource's /create gets connection refused.
        engine.server.close();
        stream.warmSource(QStringLiteral("1111111111111111111111111111111111111111"), 0);
        QTest::qWait(150);
        QCOMPARE(readySpy.count(), 0);
        QCOMPARE(fetchSpy.count(), 0);
        QCOMPARE(errorSpy.count(), 0);
        QVERIFY(stream.ready()); // no restart/recoverDeadServer triggered by warm-up
    }

    // 3. Cold-start failure triggered solely by warmSource stays silent,
    //    while a subsequent play() still gets its error.
    {
        QTemporaryDir runtimeDir;
        QVERIFY(runtimeDir.isValid());
        QVERIFY(stageFakeRuntime(runtimeDir.path()));
        ScopedEnvironment runtimeOverride("COLOSSEUM_STREAM_SERVER", runtimeDir.path().toUtf8());
        ScopedEnvironment mode("COLOSSEUM_FAKE_ENGINE_MODE", QByteArrayLiteral("hang-before-ready"));
        StreamServer stream;
        QSignalSpy errorSpy(&stream, &StreamServer::streamError);

        stream.warmSource(QStringLiteral("2222222222222222222222222222222222222222"), 0);
        QTRY_VERIFY_WITH_TIMEOUT(stream.engineUnavailable(), 3000);
        QCOMPARE(errorSpy.count(), 0);

        // Now play() starts while warmSource is active -> play() must still emit streamError.
        stream.warmSource(QStringLiteral("3333333333333333333333333333333333333333"), 0);
        stream.play(QStringLiteral("4444444444444444444444444444444444444444"), 0);
        QTRY_COMPARE_WITH_TIMEOUT(errorSpy.count(), 1, 3000);
    }
}

void tst_stream_server_failfast::warmSourceCancelWhileWaitingForEngine()
{
    LocalEngineStub engine;
    QVERIFY(engine.start());
    engine.handler = [](const std::shared_ptr<RecordedRequest> &rec, QTcpSocket *s) {
        if (rec->path == "/settings")
            LocalEngineStub::replyJson(s, 200, "{}");
        else
            LocalEngineStub::replyJson(s, 200, "{\"files\":[]}");
    };
    StreamServer stream(engine.server.serverPort(), nullptr);
    QSignalSpy readySpy(&stream, &StreamServer::streamReady);
    QSignalSpy fetchSpy(&stream, &StreamServer::fetchReady);
    QSignalSpy errorSpy(&stream, &StreamServer::streamError);

    stream.warmSource(QStringLiteral("5555555555555555555555555555555555555555"), 0);
    stream.cancelWarmSource();
    QTRY_VERIFY_WITH_TIMEOUT(stream.ready(), 3000);
    QTest::qWait(100);

    int creates = 0, gets = 0;
    for (const auto &r : engine.requests) {
        if (r->path.endsWith("/create")) ++creates;
        if (r->method == "GET" && r->path != "/settings") ++gets;
    }
    QCOMPARE(creates, 0);
    QCOMPARE(gets, 0);
    QCOMPARE(readySpy.count(), 0);
    QCOMPARE(fetchSpy.count(), 0);
    QCOMPARE(errorSpy.count(), 0);
}

QTEST_MAIN(tst_stream_server_failfast)

#include "tst_stream_server_failfast.moc"
