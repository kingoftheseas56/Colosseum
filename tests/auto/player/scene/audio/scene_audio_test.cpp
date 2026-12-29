#include "SceneAudio.h"

#include <QDataStream>
#include <QFile>
#include <QProcess>
#include <QSignalSpy>
#include <QStandardPaths>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTemporaryDir>
#include <QtTest>

#include <cmath>
#include <random>

class SceneAudioTest : public QObject
{
    Q_OBJECT

    QTemporaryDir dir;
    SceneAudio audio;
    const QString track = dir.filePath("reference.wav");
    const QString other = dir.filePath("other.wav");
    const QString movie = dir.filePath("two tracks.mkv");

    // Deterministic, non-musical frequency sweeps. Each seed changes every sweep.
    static bool signalFile(const QString &path, unsigned seed)
    {
        constexpr int rate = 11025, block = 3308, blocks = 120;
        constexpr quint32 bytes = block * blocks * 2;
        QFile file(path);
        if (!file.open(QIODevice::WriteOnly))
            return false;
        QDataStream s(&file);
        s.setByteOrder(QDataStream::LittleEndian);
        s.writeRawData("RIFF", 4);
        s << quint32(bytes + 36);
        s.writeRawData("WAVEfmt ", 8);
        s << quint32(16) << quint16(1) << quint16(1) << quint32(rate) << quint32(rate * 2)
          << quint16(2) << quint16(16);
        s.writeRawData("data", 4);
        s << bytes;
        std::mt19937 rng(seed);
        for (int i = 0; i < blocks; ++i) {
            const auto a = 200 + rng() % 2800, b = 200 + rng() % 2800, c = 200 + rng() % 2800;
            for (int j = 0; j < block; ++j) {
                const double t = double(j) / rate;
                s << qint16(7000 * std::sin(6.283 * t * (a + b * t))
                           + 4000 * std::sin(6.283 * t * (c - a * t)));
            }
        }
        return s.status() == QDataStream::Ok;
    }

    static QVariantMap reference(const QString &path)
    {
        return {{"path", path}, {"title", "Sweep"}, {"artist", "Synthetic"},
                {"album", "Probe"}, {"vinylId", "local-test"}};
    }

    QVariantMap run(const QString &source, int aid, const QVariantList &refs, bool trusted = false,
                    qint64 position = 13750)
    {
        QSignalSpy spy(&audio, &SceneAudio::result);
        audio.identify(42, position, source, aid, refs, trusted);
        if (spy.size() != 1 || spy[0][2].toMap()["status"] != "loading" || !spy.wait(25000)
            || spy.size() != 2 || spy[1][0].toULongLong() != 42 || spy[1][1].toLongLong() != position)
            return {};
        return spy[1][2].toMap();
    }

private Q_SLOTS:
    void initTestCase()
    {
        QVERIFY(dir.isValid());
        const QString ffmpeg = QStandardPaths::findExecutable("ffmpeg");
        if (ffmpeg.isEmpty())
            QSKIP("Needs FFmpeg with Chromaprint on PATH");
        QProcess muxers;
        muxers.start(ffmpeg, {"-hide_banner", "-muxers"});
        QVERIFY(muxers.waitForFinished());
        if (!muxers.readAllStandardOutput().contains("chromaprint"))
            QSKIP("This FFmpeg does not support Chromaprint");
        QVERIFY(signalFile(track, 42));
        QVERIFY(signalFile(other, 43));
        QCOMPARE(QProcess::execute(ffmpeg, {"-loglevel", "error", "-nostdin",
                     "-f", "lavfi", "-i", "anullsrc=r=11025:cl=mono", "-i", track,
                     "-map", "0:a", "-map", "1:a", "-c:a", "flac", "-shortest", movie}), 0);
    }

    void matchSelectedTrackAtOffset()
    {
        const auto result = run(QUrl::fromLocalFile(movie).toString(), 2,
                                {reference(other), reference(track)});
        QCOMPARE(result["status"], "ready");
        const auto hit = result["track"].toMap();
        QCOMPARE(hit["vinylId"], "local-test");
        QCOMPARE(hit["source"], "local");
        QVERIFY(hit["score"].toDouble() >= 0.84);
        QVERIFY(!hit.contains("path"));
    }

    void rejectSilenceAndWrongTrack()
    {
        QCOMPARE(run(movie, 1, {reference(track)})["status"], "empty");
        QCOMPARE(run(movie, 2, {reference(other)})["status"], "empty");
        QCOMPARE(run(movie, -1, {reference(track)})["status"], "unavailable");
        QCOMPARE(run(movie, 2, {})["status"], "unavailable");
    }

    void rejectAmbiguous()
    {
        const auto copy = dir.filePath("copy.wav");
        QVERIFY(QFile::copy(track, copy));
        QCOMPARE(run(movie, 2, {reference(track), reference(copy)})["status"], "empty");
    }

    void cancelAndReplace()
    {
        QSignalSpy spy(&audio, &SceneAudio::result);
        audio.identify(7, 2000, movie, 2, {reference(track)}, false);
        audio.cancel();
        audio.identify(8, 5000, movie, 2, {reference(track)}, false);
        audio.identify(9, 7000, movie, 2, {reference(track)}, false);
        QVERIFY(spy.wait(25000));
        QCOMPARE(spy.size(), 4);
        QCOMPARE(spy.last()[0].toULongLong(), 9);
        QCOMPARE(spy.last()[1].toLongLong(), 7000);
        QCOMPARE(spy.last()[2].toMap()["status"], "ready");
    }

    void missingBinary()
    {
        const QByteArray path = qgetenv("PATH");
        qputenv("PATH", dir.path().toLocal8Bit());
        const auto result = run(movie, 2, {reference(track)});
        qputenv("PATH", path);
        QCOMPARE(result["status"], "unavailable");
        QVERIFY(result["message"].toString().contains("Chromaprint"));
    }

    void verifiedLoopbackOnly()
    {
        QTcpServer server;
        QVERIFY(server.listen(QHostAddress::LocalHost));
        const QString url = QString("http://127.0.0.1:%1/%2/0").arg(server.serverPort())
                              .arg(QString(40, 'a'));
        QFile data(track);
        QVERIFY(data.open(QIODevice::ReadOnly));
        const auto wav = data.readAll();
        int count = 0;
        bool redirect = false;
        connect(&server, &QTcpServer::newConnection, &server, [&] {
            auto *socket = server.nextPendingConnection();
            connect(socket, &QTcpSocket::readyRead, socket, [&, socket] {
                if (!socket->peek(8192).contains("\r\n\r\n"))
                    return;
                socket->readAll();
                ++count;
                if (redirect)
                    socket->write("HTTP/1.1 302 Found\r\nLocation: /other\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
                else
                    socket->write("HTTP/1.1 200 OK\r\nContent-Type: audio/wav\r\nContent-Length: "
                                  + QByteArray::number(wav.size()) + "\r\nConnection: close\r\n\r\n" + wav);
                socket->disconnectFromHost();
            });
        });
        const QVariantList refs{reference(track)};
        QCOMPARE(run(url, 1, refs)["status"], "unavailable");
        QCOMPARE(run(url + "?extra", 1, refs, true)["status"], "unavailable");
        QCOMPARE(run(url + "/extra", 1, refs, true)["status"], "unavailable");
        QCOMPARE(count, 0);
        QCOMPARE(run(url, 1, refs, true, 0)["status"], "ready");
        QVERIFY(count > 0);
        count = 0;
        redirect = true;
        QCOMPARE(run(url, 1, refs, true, 0)["status"], "unavailable");
        QCOMPARE(count, 1);
    }
};

QTEST_GUILESS_MAIN(SceneAudioTest)
#include "scene_audio_test.moc"
