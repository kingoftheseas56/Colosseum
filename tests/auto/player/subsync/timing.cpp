#include "subsync/ReferenceSync.h"
#include <QCoreApplication>
#include <QTime>
#include <QTimer>
#include <cassert>
#include <cstdio>

using namespace Colosseum::Player;
static QString track(int shift, QString mode = {}, bool vtt = false)
{
    QString text = vtt ? "WEBVTT\n\n" : "";
    int t = 12000;
    auto stamp = [=](int ms) {
        return QTime(0, 0).addMSecs(ms).toString(vtt ? "hh:mm:ss.zzz" : "hh:mm:ss,zzz");
    };
    for (int i = 0; i < 96; ++i) {
        t += mode == "periodic" ? 3000 : 1400 + (i * i * 67 + 53 * i) % 3107;
        if (mode == "missing" && i % 5 == 0) continue;
        int start = t + shift;
        if (mode == "drift") start += i * 2;
        if (mode == "cut" && i >= 48) start += 8150;
        if (mode == "jitter") start += (i * 31 % 71) - 35;
        QString cue = stamp(start) + " --> " + stamp(start + 900)
                    + (vtt ? "\nRepeated line\n\n" : "\nOtra frase\n\n");
        text += cue;
        if (mode == "double") text += cue;
    }
    return text;
}

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    const QString ref = track(0, {}, true);
    std::atomic_bool stop{false};
    auto check = [&](QString name, QString a, QString b, int expected = 0) {
        auto result = referenceDelay(a, b, stop);
        const auto reason = result["reason"].toString();
        int delay = result.value("delayMs").toInt();
        printf("%s delay=%d confidence=%.3f reason=%s\n", qPrintable(name), delay,
               result["confidence"].toDouble(), qPrintable(reason));
        assert(result["accepted"].toBool() == (expected != 0));
        if (expected) assert(std::abs(delay - expected) <= 15 && reason.isEmpty());
        else assert(!reason.isEmpty() && !result.contains("delayMs"));
    };
    check("positive", ref, track(-3250), 3250);
    check("negative", ref, track(2120), -2120);
    check("missing external", ref, track(1500, "missing"), -1500);
    check("missing reference", track(0, "missing"), track(-900), 900);
    check("duplicate", ref, track(1750, "double"), -1750);
    check("jitter", ref, track(2000, "jitter"), -2000);
    check("repetitive", track(0, "periodic"), track(500, "periodic"));
    check("edition", ref, track(-300, "cut"));
    check("drift", ref, track(0, "drift"));
    check("weak", ref, "bad");
    stop = true;
    check("cancel", ref, ref);

    ReferenceSync service;
    int count = 0;
    QObject::connect(&service, &ReferenceSync::finished, [&](QVariantMap result) {
        ++count;
        assert(result["delayMs"].toInt() == 800);
        QTimer::singleShot(50, &app, &QCoreApplication::quit);
    });
    service.preview(ref, ref);
    service.cancel();
    service.preview(ref, track(700));
    service.preview(ref, track(-800));
    QTimer::singleShot(3000, &app, &QCoreApplication::quit);
    app.exec();
    assert(count == 1);
    puts("PASS SRT/WebVTT extraction, timing, asynchronous cancel/replace");
}
