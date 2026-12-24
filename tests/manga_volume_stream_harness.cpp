// A manga volume read out of its torrent, page by page. Run by manga_volume_stream.py, which shares a
// pack from a small local sender and starts the real stream engine.
//   manga_volume_stream_harness <port> <hash> <original vol. 2> <magnet of the local sender>
#include "engine/CbzArchive.h"
#include "engine/MangaVolumeStream.h"
#include "player/streamserver.h"

#include <QCoreApplication>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QTemporaryDir>
#include <QUrl>
#include <cstdio>

using namespace MangaTankoban;

static int failures = 0;
static void expect(bool ok, const char *what) {
    std::printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    std::fflush(stdout);
    failures += !ok;
}
template <typename Done> static bool until(Done done, int ms) {
    QElapsedTimer clock;
    clock.start();
    while (!done() && clock.elapsed() < ms) QCoreApplication::processEvents(QEventLoop::WaitForMoreEvents, 20);
    return done();
}

// The made-up pack is asked for at its own local tracker, not at public ones.
class LocalEngine : public StreamServer {
public:
    using StreamServer::StreamServer;
    void requestMagnetManifest(const QString &token, const QString &hash, const QString &) override
    { StreamServer::requestMagnetManifest(token, hash, magnet); }
    QString magnet;
};

int main(int argc, char **argv) {
    QCoreApplication app(argc, argv);
    if (argc < 5) return 2;
    const QString hash = QString::fromLatin1(argv[2]), original = QString::fromLocal8Bit(argv[3]);
    const auto entries = CbzArchive::imageEntries(original);
    QTemporaryDir root;
    LocalEngine engine(quint16(atoi(argv[1])), nullptr);
    engine.magnet = QString::fromLatin1(argv[4]);
    engine.warmUp();
    until([&] { return engine.ready(); }, 5000);

    QString volume, refused;
    QList<int> came;
    const auto watch = [&](MangaVolumeStream &s) {
        QObject::connect(&s, &MangaVolumeStream::listed, &app, [&](const QString &id) { volume = id; });
        QObject::connect(&s, &MangaVolumeStream::arrived, &app, [&](const QString &, int page) { came.append(page); });
        QObject::connect(&s, &MangaVolumeStream::failed, &app, [&](const QString &id, const QString &) { refused = id; });
    };
    const auto right = [&](const QVariantList &pages, int i) {
        QFile file(QUrl(pages[i].toMap().value("url").toString()).toLocalFile());
        return file.open(QIODevice::ReadOnly) && file.readAll() == CbzArchive::readEntry(original, entries[i].name);
    };
    {
        MangaVolumeStream stream(&engine, root.path());
        watch(stream);
        QElapsedTimer clock;
        clock.start();
        stream.open("v2", "2", hash.toUpper(), "Test Manga v01-04");
        expect(stream.localPages("v2").isEmpty(), "no pages before the list is here");
        expect(until([&] { return volume == "v2"; }, 20000) && stream.localPages("v2").size() == entries.size(), "the page list, in the archive's own order");
        if (volume != "v2") return failures;
        expect(stream.localPages("v2").first().toMap().value("pending").toBool() && stream.localPages("v1").isEmpty(), "pages are pending at first; other volumes have none");
        const qint64 list = clock.elapsed();
        expect(until([&] { return came.contains(0); }, 20000), "the first page");
        std::printf("list %lld ms, first page %lld ms\n", list, clock.elapsed());
        until([&] { return came.size() >= 6; }, 30000);
        const int far = int(entries.size()) - 6;
        came.clear();
        clock.start();
        stream.setFocus(far);
        expect(until([&] { return came.contains(far) && came.contains(far + 1); }, 20000), "a jump");
        std::printf("jump %lld ms, pages finished before it %d\n", clock.elapsed(), int(came.indexOf(far)));
        expect(came.indexOf(far) <= 4, "the page jumped to does not queue behind the old ones");
        until([&] { return came.contains(int(entries.size()) - 1); }, 30000);
        const auto pages = stream.localPages("v2");
        bool same = true;
        int here = 0;
        for (int i = 0; i < pages.size(); ++i) if (!pages[i].toMap().value("pending").toBool()) { ++here; same &= right(pages, i); }
        expect(same && here > 8, "every page that arrived is the page in the archive");
        expect(here < pages.size(), "pages nobody asked for are not fetched");
        expect(stream.holds("1") && !stream.holds("9"), "the pack is known to have volume 1 and not volume 9");
        expect(!stream.holds("3"), "a volume packed as a CBR cannot be streamed");

        volume.clear(); came.clear();
        clock.start();
        stream.open("v1", "1", hash);
        expect(until([&] { return volume == "v1" && came.contains(0); }, 20000), "the next volume of the same pack");
        std::printf("next volume %lld ms\n", clock.elapsed());
        expect(until([&] { return came.contains(2) && came.contains(4); }, 30000), "a page damaged inside the archive does not hold up the book");
        expect(stream.source("v1") == hash && stream.source("v2") == hash && stream.source("v7").isEmpty(), "each volume remembers its torrent");
        stream.open("v3", "3", hash);
        expect(until([&] { return refused == "v3"; }, 5000) && stream.localPages("v3").isEmpty(), "a CBR is refused, to be downloaded");
        stream.open("v4", "4", hash);
        expect(until([&] { return refused == "v4"; }, 20000), "a file that is no archive is refused");
        stream.open("v1", "1", hash);
        stream.close("v1");
        volume.clear();
        until([] { return false; }, 1500);
        expect(volume.isEmpty(), "a closed volume says nothing more");
    }
    {   // another day
        MangaVolumeStream stream(&engine, root.path());
        watch(stream);
        volume.clear();
        stream.open("v2", "2", stream.source("v2"));
        expect(until([&] { return volume == "v2"; }, 20000) && !stream.localPages("v2").first().toMap().value("pending").toBool(), "pages read before are still here");
        for (const char *id : {"x1", "x2", "x3"}) { volume.clear(); came.clear(); stream.open(id, "1", hash); until([&] { return came.contains(1); }, 20000); }
        int kept = 0;
        for (const QFileInfo &dir : QDir(root.path()).entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot))
            kept += !QDir(dir.absoluteFilePath()).entryList({"page_*"}, QDir::Files).isEmpty();
        expect(kept == 2 && stream.source("v2") == hash, "only two volumes keep their pages, all keep their torrent");
    }
    return failures;
}
