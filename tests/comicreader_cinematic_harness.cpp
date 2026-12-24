// Cinematic Reading's engine: spread layout, look-ahead, remembered results and the page images.
//   comicreader_cinematic_harness <pack> <runtime> <page>...   (four or more single pages)
#include "comicreader/CinematicReader.h"

#include <QDir>
#include <QElapsedTimer>
#include <QGuiApplication>
#include <QQuickImageProvider>
#include <QTemporaryDir>
#include <QUrl>
#include <cstdio>

using namespace comicreader;

static int failures = 0;
static void expect(bool ok, const char *what) {
    std::printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    std::fflush(stdout);
    failures += !ok;
}
template <typename Done> static bool until(Done done, int ms) {
    QElapsedTimer clock;
    clock.start();
    while (!done() && clock.elapsed() < ms) QCoreApplication::processEvents(QEventLoop::WaitForMoreEvents, 50);
    return done();
}

int main(int argc, char **argv) {
    QGuiApplication app(argc, argv);
    const QStringList args = app.arguments().mid(1);
    if (args.size() < 6) return 2;
    const QString pack = args[0], runtime = args[1];
    QVariantList pages;
    for (const QString &file : args.mid(2)) pages.append(QVariantMap{{"url", QUrl::fromLocalFile(QDir::current().absoluteFilePath(file)).toString()}});

    QTemporaryDir cache;
    expect(!CinematicReader("missing", "missing", cache.path()).available(), "unavailable without the models");
    qint64 first = 0;
    for (int round = 0; round < 2; ++round) {
        CinematicReader reader(pack, runtime, cache.path());
        QVariantList spreads;
        QHash<int, QVariantList> ready;
        QObject::connect(&reader, &CinematicReader::opened, &app, [&](const QVariantList &s) { spreads = s; });
        QObject::connect(&reader, &CinematicReader::pageReady, &app, [&](int p, const QVariantList &panels) { ready.insert(p, panels); });
        QElapsedTimer clock;
        clock.start();
        const int ticket = reader.open(pages, 0);
        expect(until([&] { return !spreads.isEmpty(); }, 20000) && spreads.size() == pages.size(), "every page is laid out");
        expect(until([&] { return ready.size() == qMin(9, int(pages.size())); }, 240000), "pages are analysed ahead");
        // Sounds and spiked bubbles reach the player the same way fresh and remembered.
        bool told = true;
        for (const QVariantList &page : ready) for (const QVariant &p : page) {
            const QVariantMap panel = p.toMap();
            told &= panel.contains("loud") && panel.value("busy").toDouble() >= 0 && panel.value("busy").toDouble() <= 1;
            for (const QVariant &l : panel.value("lines").toList()) {
                const QVariantMap cut = l.toMap().value("cut").toMap();
                told &= cut.isEmpty() || (cut.contains("ragged") && cut.contains("bubble"));
            }
        }
        expect(told, "every panel says how loud and how busy it is, every bubble whether it is spiked");
        for (int p = 0; p < ready.size(); ++p) {
            double loud = 0;
            for (const QVariant &panel : ready.value(p)) loud = qMax(loud, panel.toMap().value("loud").toDouble());
            std::printf("page %d: %.2f%% sounds%s\n", p, loud, loud >= 2 ? ", shakes" : "");
        }
        if (!round) {
            first = clock.elapsed();
            int panels = 0, cuts = 0;
            bool files = true;
            for (const QVariantList &page : ready) for (const QVariant &p : page) {
                ++panels;
                for (const QVariant &l : p.toMap().value("lines").toList()) {
                    const QVariantMap cut = l.toMap().value("cut").toMap();
                    if (cut.isEmpty()) continue;
                    ++cuts;
                    for (const char *k : {"paper", "ink"}) files &= QFile::exists(QUrl(cut.value(k).toString()).toLocalFile());
                }
            }
            std::printf("%d panels, %d bubbles, %lld ms\n", panels, cuts, first);
            expect(panels > 0 && cuts > 0 && files, "panels and bubble pictures are there");
            expect(spreads.value(0).toMap().value("end").toInt() == 0, "the cover stands alone");
            const QVariantMap right = spreads.value(2).toMap(), left = spreads.value(3).toMap();
            expect(right.value("end").toInt() == 3 && right.value("x") == left.value("w") && left.value("x").toDouble() == 0,
                   "pages 3 and 4 face each other, the first one read on the right");
        } else {
            std::printf("again in %lld ms\n", clock.elapsed());
            expect(clock.elapsed() < first / 4, "a second visit uses the remembered results");
        }
        if (round) {   // the same chapter as a western comic
            spreads.clear(); ready.clear();
            reader.close(ticket);
            const int western = reader.open(pages, 2, true);
            expect(until([&] { return ready.contains(2); }, 240000), "a comic's page is analysed for itself");
            const QVariantMap left = spreads.value(2).toMap(), right = spreads.value(3).toMap();
            expect(left.value("end").toInt() == 3 && left.value("x").toDouble() == 0 && right.value("x") == left.value("w"),
                   "a comic's first page is on the left");
            reader.close(western);
            break;
        }
        std::unique_ptr<QQuickImageProvider> provider(reader.createProvider());
        const QString id = spreads.value(0).toMap().value("src").toString().section("cinematic/", 1);
        QSize size;
        expect(!provider->requestImage(id, &size, {}).isNull(), "a page's picture is served");
        expect(provider->requestImage(id, &size, QSize(0, 316)).height() == 316, "a thumbnail is served small");
        reader.close(ticket - 1);
        expect(!provider->requestImage(id, &size, {}).isNull(), "an older ticket cannot close this chapter");
        reader.close(ticket);
        expect(provider->requestImage(id, &size, {}).isNull(), "a closed chapter's pictures are not served");
    }
    {   // pages still arriving: the third one turns out to be a double page
        QTemporaryDir coming;
        const QImage art(QUrl(pages[0].toMap().value("url").toString()).toLocalFile());
        QVariantList late;
        for (int i = 0; i < 6; ++i)
            late.append(QVariantMap{{"url", QUrl::fromLocalFile(coming.filePath(QString::number(i) + ".png")).toString()}, {"pending", true}});
        const auto deliver = [&](int i) { art.scaled(i == 2 ? 1400 : 640, 960).save(coming.filePath(QString::number(i) + ".png")); };
        CinematicReader reader(pack, runtime, cache.path());
        QVariantList spreads;
        QList<int> ready;
        QObject::connect(&reader, &CinematicReader::opened, &app, [&](const QVariantList &s) { spreads = s; });
        QObject::connect(&reader, &CinematicReader::laidOut, &app, [&](const QVariantList &s) { spreads = s; });
        QObject::connect(&reader, &CinematicReader::pageReady, &app, [&](int p, const QVariantList &) { ready.append(p); });
        const int ticket = reader.open(late, 0);
        deliver(1);
        reader.arrived(1);   // before the chapter was even laid out
        expect(until([&] { return !spreads.isEmpty(); }, 20000) && spreads[0].toMap().value("pending").toBool()
               && !spreads[1].toMap().value("pending").toBool() && spreads[0].toMap().value("src").toString().isEmpty(), "a page that is not here has no picture");
        until([] { return false; }, 400);
        expect(ready.isEmpty() && spreads[2].toMap().value("end").toInt() == 3, "nothing is read before the first page is here");
        deliver(0); reader.arrived(0);
        expect(until([&] { return ready.size() == 2; }, 60000) && ready == QList<int>({0, 1}), "pages are read as they come, in order, up to the missing one");
        deliver(2); reader.arrived(2);
        expect(spreads[2].toMap().value("end").toInt() == 2
               && spreads[2].toMap().value("w").toDouble() > 1200, "a double page that arrives stands alone and moves the pairs");
        reader.arrived(2);
        reader.arrived(99);
        expect(until([&] { return ready.contains(2); }, 60000), "and is read");
        reader.close(ticket);
    }
    return failures;
}
