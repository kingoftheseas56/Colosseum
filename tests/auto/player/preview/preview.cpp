#include "seekthumbnailer.h"
#include "streampreview.h"
#include <QElapsedTimer>
#include <QTemporaryDir>
#include <QFile>
#include <QTcpServer>
#include <QTcpSocket>
#include <QGuiApplication>
#include <QPainter>
#include <QQuickPaintedItem>
#include <QQuickWindow>
#include <QThread>
#include <cassert>
#include <cstdio>

struct Video : QQuickPaintedItem {
    QImage frame;
    void paint(QPainter *p) override { p->drawImage(boundingRect(), frame); }
};

int main(int argc, char **argv)
{
    QGuiApplication app(argc, argv);
    QQuickWindow window;
    window.resize(320, 180);
    Video video;
    video.setParentItem(window.contentItem());
    video.setSize({320, 180});
    video.frame = QImage(320, 180, QImage::Format_RGB32);
    video.frame.fill(Qt::red);
    { QPainter p(&video.frame); p.fillRect(160, 0, 160, 180, Qt::blue); }
    window.show();
    auto pump = [] { QCoreApplication::processEvents(); QThread::msleep(1); };
    for (int i = 0; i < 20; ++i) pump();
    SeekThumbnailer thumbs;
    QString result;
    double last = -1;
    QObject::connect(&thumbs, &SeekThumbnailer::thumbReady, [&](double bucket, QString url) {
        result = url;
        last = bucket;
    });
    const QUrl stream("http://127.0.0.1:47999/movie");
    QString glass;
    const QUrl local = QUrl::fromLocalFile("scene.mp4");
    QObject::connect(&thumbs, &SeekThumbnailer::glassReady, [&](const QUrl &source, const QString &data) {
        assert(source == local);
        glass = data;
    });
    thumbs.sampleGlass(&video, local, false);
    for (int i = 0; glass.isEmpty() && i < 1000; ++i) pump();
    auto colours = QImage::fromData(QByteArray::fromBase64(glass.section(',', 1).toLatin1()));
    assert(colours.size() == QSize(80, 45) && last == -1);
    assert(colours.pixelColor(10, 20).red() > 200 && colours.pixelColor(70, 20).blue() > 200);
    glass.clear();
    thumbs.sampleGlass(&video, local, false);
    thumbs.reset();
    for (int i = 0; i < 40; ++i) pump();
    assert(glass.isEmpty());
    auto capture = [&](int t) {
        thumbs.request(stream, t);
        assert(result.isEmpty());
        thumbs.sample(&video, stream, t);
        for (int i = 0; result.isEmpty() && i < 1000; ++i) pump();
        assert(last == t && result.startsWith("data:image/jpeg;base64,"));
    };
    capture(0);
    auto decoded = QImage::fromData(QByteArray::fromBase64(result.section(',', 1).toLatin1()));
    assert(decoded.size() == video.frame.size());
    assert(decoded.pixelColor(30, 90).red() > 180);
    assert(decoded.pixelColor(280, 90).blue() > 180);
    thumbs.sample(&video, stream, 5);
    for (int i = 0; i < 10000; ++i) thumbs.request(stream, i % 2 ? 800 : 0);
    for (int i = 0; i < 40; ++i) pump();
    assert(result.isEmpty() && last == 800);
    thumbs.request(stream, 5);
    assert(!result.isEmpty());
    const QString played = result;
    thumbs.request(stream, 10);
    thumbs.sample(&video, stream, 10);
    thumbs.cancelSample();
    for (int i = 0; i < 40; ++i) pump();
    assert(result.isEmpty());
    thumbs.request(stream, 9.999);
    assert(last == 5 && result == played);
    thumbs.request(stream, 10);
    assert(last == 10 && result.isEmpty());

    // Playback resumes at the previous hover. Sampling must not reopen it.
    thumbs.cancelSample();
    thumbs.sample(&video, stream, 10);
    for (int i = 0; i < 40; ++i) pump();
    assert(result.isEmpty());
    thumbs.request(stream, 10);
    assert(!result.isEmpty());

    // Reloading even the identical URL invalidates both history and pending work.
    thumbs.sample(&video, stream, 15);
    thumbs.reset();
    thumbs.request(stream, 10);
    assert(result.isEmpty());
    thumbs.request(stream, 15);
    for (int i = 0; i < 40; ++i) pump();
    assert(result.isEmpty());
    thumbs.request(stream, 15);
    assert(result.isEmpty());
    for (int i = 0; i <= 128; ++i) capture(i * 5);
    thumbs.request(stream, 0);
    assert(result.isEmpty());
    thumbs.request(stream, 5);
    assert(!result.isEmpty());
    const QString watched = result;
    quint64 ticket = 0;
    int jobs = 0;
    qint64 requested = -1;
    auto provider = QObject::connect(&thumbs, &SeekThumbnailer::bufferedFrameRequested,
        [&](quint64 id, const QUrl &source, qint64 bucket) {
            assert(source == stream && id > ticket);
            ticket = id;
            requested = bucket;
            ++jobs;
        });
    QImage unseen(160, 90, QImage::Format_RGB32);
    unseen.fill(Qt::green);
    for (int t = 700; t <= 900; ++t) thumbs.request(stream, t);
    assert(jobs == 1 && requested == 700 && result.isEmpty());
    thumbs.finishBufferedFrame(ticket, stream, 701, unseen);
    assert(jobs == 2 && requested == 900 && result.isEmpty());
    thumbs.finishBufferedFrame(ticket, local, 902, unseen);
    assert(result.isEmpty());
    thumbs.finishBufferedFrame(ticket, stream, 905, unseen);
    assert(result.isEmpty());
    thumbs.request(stream, 902);
    const auto cancelled = ticket;
    thumbs.cancelSample();
    thumbs.request(stream, 902);
    thumbs.finishBufferedFrame(cancelled, stream, 902, unseen);
    assert(result.isEmpty() && ticket != cancelled);
    thumbs.finishBufferedFrame(ticket, stream, 902, unseen);
    decoded = QImage::fromData(QByteArray::fromBase64(result.section(',', 1).toLatin1()));
    assert(last == 900 && decoded.size() == unseen.size() && decoded.pixelColor(0, 0).green() > 200);
    thumbs.request(stream, 904);
    assert(!result.isEmpty() && jobs == 4);
    thumbs.request(stream, 5);
    assert(result == watched && jobs == 4);
    thumbs.request(stream, 900);
    assert(result.isEmpty());
    thumbs.finishBufferedFrame(ticket, stream, 901, {});
    thumbs.request(stream, 900);
    const auto beforeReload = ticket;
    thumbs.reset();
    thumbs.request(stream, 900);
    thumbs.finishBufferedFrame(beforeReload, stream, 901, unseen);
    assert(result.isEmpty() && ticket != beforeReload);
    thumbs.sample(&video, stream, 900);
    for (int i = 0; result.isEmpty() && i < 1000; ++i) pump();
    const auto rendered = result;
    thumbs.finishBufferedFrame(ticket, stream, 901, unseen);
    assert(!rendered.isEmpty() && result == rendered);
    QObject::disconnect(provider);
    puts("PASS buffered frame handoff, sweep coalescing, timestamp, cancellation, reload and watched precedence");
    thumbs.sample(&video, stream, 700);
    thumbs.request(QUrl("https://example.invalid/other"), 5);
    assert(result.isEmpty());
    for (int i = 0; i < 40; ++i) pump();
    thumbs.request(stream, 700);
    assert(result.isEmpty());
    puts("PASS JPEG pixels, 10000 hovers, miss, seek cancellation, same-URL reload, 128-entry eviction, source change");

    // Synthetic local cache owner. The second scene has never been rendered.
    QTcpServer cache;
    assert(cache.listen(QHostAddress::LocalHost));
    const QString path = "/" + QString(40, 'a') + "/2";
    const QUrl movie(QStringLiteral("http://127.0.0.1:%1").arg(cache.serverPort()) + path);
    assert(StreamPreview::endpoint(movie).isEmpty());
    StreamPreview::owner = &cache;
    StreamPreview::active = movie;
    assert(StreamPreview::endpoint(movie).path() == "/preview" + path + "/0/16777216");
    assert(StreamPreview::endpoint(QUrl(movie.toString() + "?x=1")).isEmpty());
    assert(StreamPreview::endpoint(stream).isEmpty());
    QProcess generate;
    generate.start("ffmpeg", {"-v", "error", "-f", "lavfi", "-i", "color=red:s=160x90:r=5:d=5",
        "-f", "lavfi", "-i", "color=blue:s=160x90:r=5:d=2", "-filter_complex",
        "[0:v][1:v]concat=n=2:v=1:a=0", "-c:v", "ffv1", "-f", "matroska", "pipe:1"});
    assert(generate.waitForFinished(15000) && generate.exitCode() == 0);
    const auto clip = generate.readAllStandardOutput();
    assert(!clip.isEmpty());
    int reads = 0;
    QByteArray late;
    QList<qint64> offsets;
    qint64 firstCluster = -1, cues = -1;
    bool hole = false, revoke = false, wrongTime = false;
    QObject::connect(&cache, &QTcpServer::newConnection, [&] {
        auto *socket = cache.nextPendingConnection();
        QObject::connect(socket, &QTcpSocket::readyRead, socket, [&, socket] {
            if (!socket->canReadLine()) return;
            const auto line = socket->readLine().trimmed();
            assert(line.startsWith("GET /preview" + path.toLatin1() + "/"));
            socket->readAll();
            ++reads;
            const auto parts = line.split(' ')[1].split('/');
            const auto offset = parts[4].toLongLong();
            const auto limit = parts[5].toInt();
            offsets.append(offset);
            QByteArray bytes;
            if (late.isEmpty()) {
                assert(offset == 0 && limit == StreamPreview::maxBytes);
                bytes = clip;
            } else if (!offset) {
                bytes = late.left(firstCluster + 16); // hole in the first cluster
            } else if (offset == cues) {
                assert(limit == (1 << 20));
                bytes = late.mid(cues);
            } else {
                assert(offset > StreamPreview::maxBytes && offset < cues && limit == (8 << 20));
                if (revoke) ++StreamPreview::generation;
                // The last cluster is also blue and in bucket 10, but at 11s.
                const auto start = wrongTime ? late.lastIndexOf(QByteArray::fromHex("1f43b675"), cues) : offset;
                if (wrongTime) assert(start > offset);
                bytes = late.mid(start, hole ? 16 : qMin<qint64>(limit, cues - start));
            }
            socket->write("HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\nConnection: close\r\nContent-Length: "
                + QByteArray::number(bytes.size()) + "\r\n\r\n" + bytes);
            socket->disconnectFromHost();
        });
    });
    thumbs.request(movie, 6);
    for (int i = 0; result.isEmpty() && i < 4000; ++i) pump();
    decoded = QImage::fromData(QByteArray::fromBase64(result.section(',', 1).toLatin1()));
    assert(reads == 1 && last == 5 && !decoded.isNull() && decoded.pixelColor(10, 10).blue() > 200);
    thumbs.request(movie, 7);
    assert(reads == 1 && !result.isEmpty());
    puts("PASS bounded cache request and decoded unseen blue scene at five seconds");

    QTemporaryDir dir;
    assert(dir.isValid());
    QFile film(dir.filePath("late.mkv"));
    generate.start("ffmpeg", {"-v", "error", "-f", "lavfi", "-i",
        "nullsrc=s=1920x1080:r=1:d=10,noise=alls=100:allf=t+u", "-f", "lavfi", "-i",
        "color=blue:s=1920x1080:r=1:d=2", "-filter_complex", "[0:v][1:v]concat=n=2:v=1:a=0",
        "-c:v", "ffv1", "-g", "1", "-cluster_time_limit", "500", film.fileName()});
    assert(generate.waitForFinished(30000) && !generate.exitCode() && film.open(QIODevice::ReadOnly));
    late = film.readAll();
    firstCluster = late.indexOf(QByteArray::fromHex("1f43b675"), 256);
    cues = late.lastIndexOf(QByteArray::fromHex("1c53bb6b"));
    assert(firstCluster > 0 && cues > StreamPreview::maxBytes);
    auto hoverLate = [&] {
        thumbs.reset();
        offsets.clear();
        thumbs.request(movie, 10);
        QElapsedTimer elapsed;
        elapsed.start();
        while (offsets.size() < 3 && elapsed.elapsed() < 3500) pump();
        assert(offsets.size() == 3 && offsets[0] == 0 && offsets[1] == cues);
        while (result.isEmpty() && elapsed.elapsed() < 3500) pump();
    };
    hoverLate();
    decoded = QImage::fromData(QByteArray::fromBase64(result.section(',', 1).toLatin1()));
    assert(last == 10 && !decoded.isNull() && decoded.pixelColor(10, 10).blue() > 200);
    printf("PASS unseen blue keyframe at 10s, cluster offset %lld, cues %lld\n", offsets[2], cues);
    hole = true;
    hoverLate();
    assert(result.isEmpty());
    hole = false;
    wrongTime = true;
    hoverLate();
    assert(result.isEmpty());
    wrongTime = false;
    revoke = true;
    hoverLate();
    assert(result.isEmpty());
    puts("PASS truncated late cluster, wrong keyframe timestamp and stale same-URL delivery rejected");
}
