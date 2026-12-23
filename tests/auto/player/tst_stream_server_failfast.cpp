#include "player/streamserver.h"

#include <QFile>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QCoreApplication>
#include <QSignalSpy>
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

QTEST_MAIN(tst_stream_server_failfast)

#include "tst_stream_server_failfast.moc"
