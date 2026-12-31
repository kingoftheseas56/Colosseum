#include "seekthumbnailer.h"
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
    thumbs.sample(&video, stream, 700);
    thumbs.request(QUrl("https://example.invalid/other"), 5);
    assert(result.isEmpty());
    for (int i = 0; i < 40; ++i) pump();
    thumbs.request(stream, 700);
    assert(result.isEmpty());
    puts("PASS JPEG pixels, 10000 hovers, miss, seek cancellation, same-URL reload, 128-entry eviction, source change");
}
