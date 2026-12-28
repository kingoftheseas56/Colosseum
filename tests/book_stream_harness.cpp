// A book opened without downloading it. Run by book_stream.py, which plays LibGen and shares a torrent.
//   book_stream_harness <engine port> <hash> <folder of the original files> <magnet> <library port> <md5>
#include "engine/BookDownloader.h"
#include "engine/BookStream.h"
#include "player/streamserver.h"
#include "torrent/BookTorrentMagnet.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QNetworkAccessManager>
#include <QTemporaryDir>
#include <cstdio>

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
static QByteArray bytes(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray();
}

class LocalEngine : public StreamServer {
public:
    using StreamServer::StreamServer;
    void requestMagnetManifest(const QString &token, const QString &hash, const QString &requested) override
    {
        requestedTrackers = BookTorrentMagnet::trackersOf(requested);
        StreamServer::requestMagnetManifest(token, hash, magnet);
    }
    QStringList requestedTrackers;
    QString magnet;
};

int main(int argc, char **argv) {
    QCoreApplication app(argc, argv);
    if (argc < 7) return 2;
    const QString hash = QString::fromLatin1(argv[2]), originals = QString::fromLocal8Bit(argv[3]);
    const QString library = "http://127.0.0.1:" + QString::fromLatin1(argv[5]), md5 = QString::fromLatin1(argv[6]);
    QStringList pages{"slow", "down", "one", "two"};
    QHash<QString, QString> racers, names;
    for (int i = 7; i < argc; ++i) {
        const auto pair = QString::fromLatin1(argv[i]).split('=');
        racers[pair[0]] = pair[1];
        names[pair[1]] = pair[0];
    }
    BookDownloader::setSource({
        [&](const QString &id) {
            QList<QUrl> out;
            if (names.contains(id)) {
                out.append(QUrl(library + "/race/" + names[id] + "?" + id));
                if (names[id] == "late") out.append(QUrl(library + "/race/late2?" + id));
                return out;
            }
            for (const auto &p : pages) out.append(QUrl(library + "/page/" + p + "?" + id)); return out; },
        [&](const QByteArray &html, const QUrl &) { QStringList out; for (const auto &l : html.split(' ')) out.append(library + l); return out; }});
    LocalEngine engine(quint16(atoi(argv[1])), nullptr);
    engine.magnet = QString::fromLatin1(argv[4]);
    engine.warmUp();
    until([&] { return engine.ready(); }, 5000);

    QTemporaryDir home;
    const QString root = home.filePath("books");
    QNetworkAccessManager net;
    BookStream stream(&engine, &net, root);
    QString done, path, named, spoken, refused, why;
    double seen = 0;
    QObject::connect(&stream, &BookStream::finished, &app, [&](const QString &id, const QString &p, const QString &t, const QString &l) { done = id; path = p; named = t; spoken = l; });
    QObject::connect(&stream, &BookStream::failed, &app, [&](const QString &id, const QString &w) { refused = id; why = w; });
    QObject::connect(&stream, &BookStream::progress, &app, [&](const QString &, double got, double) { seen = got; });
    const auto clear = [&] { done.clear(); path.clear(); named.clear(); refused.clear(); why.clear(); seen = 0; };
    const auto left = [&] { return QDir(root).entryList(QDir::Files); };

    QElapsedTimer clock;
    clock.start();
    stream.open(md5.toUpper(), "EPUB", "A Book", "Someone");
    expect(until([&] { return done == md5; }, 20000), "a LibGen book opens past a dead mirror, an error page, another book and a cut line");
    expect(clock.elapsed() < 8000, "without waiting for the slowest address");
    expect(QCryptographicHash::hash(bytes(path), QCryptographicHash::Md5).toHex() == md5.toLatin1() && seen > 0, "it is that very edition");
    expect(path == stream.localBook(md5, "A Book") && stream.owns(md5, path) && !stream.owns(hash, path), "and is known by its edition");
    expect(left() == QStringList{md5 + ".epub"}, "nothing half fetched is left behind");
    expect(named == "LibGen itself" && spoken == "pt-BR", "it says what the file calls itself, and its language");
    const QString first = path;
    QFile cached(first);
    if (!cached.open(QIODevice::ReadWrite)) return 3;
    cached.setFileTime(QDateTime::currentDateTime().addSecs(-60), QFileDevice::FileModificationTime);
    cached.close();
    const auto modified = QFileInfo(first).lastModified();
    clear();
    pages.clear();
    stream.open(md5, "epub", "A Book", "Someone");
    expect(done.isEmpty() && until([&] { return done == md5; }, 1000) && path == first, "the second time it is already here");
    expect(QFileInfo(first).lastModified() == modified, "reopening preserves the EPUB's saved narration timings");
    expect(named == "LibGen itself", "and still says it");
    QFile::remove(first);
    expect(stream.localBook(md5, "A Book").isEmpty() && stream.owns(md5, first), "a cleared copy is gone, but its place is still known");
    clear();
    stream.open(md5, "epub", "A Book", "Someone");
    expect(refused.isEmpty() && until([&] { return refused == md5; }, 1000) && !why.isEmpty(), "with no mirror left it says so, and not while being asked");
    pages = {"two"};
    clear();
    stream.open(md5, "epub", "A Book", "Someone");
    expect(until([&] { return done == md5; }, 20000) && path == first, "fetched again it is at the same path");
    for (const auto &[page, what] : {std::pair{"stall", "a download that stops does not hold up the book"},
                                     std::pair{"shaky", "LibGen is asked again after an error"}}) {
        pages = {page};
        QFile::remove(first);
        clear();
        clock.start();
        stream.open(md5, "epub", "A Book", "Someone");
        expect(until([&] { return done == md5; }, 20000) && clock.elapsed() < 10000, what);
        expect(left() == QStringList{md5 + ".epub"}, "and only the book is kept");
    }
    pages = {"down"};
    QFile::remove(first);
    clear();
    stream.open(md5, "epub", "A Book", "Someone");
    expect(until([&] { return refused == md5; }, 20000) && !why.isEmpty() && left().isEmpty(), "but not for ever");
    pages = {"two"};
    clear();
    stream.open(md5, "epub", "A Book", "Someone");
    until([&] { return done == md5; }, 20000);
    clear();
    stream.open("nonsense", "epub", "A Book", "Someone");
    expect(until([&] { return refused == "nonsense"; }, 1000), "an edition without an address is refused");

    clear();
    clock.start();
    const auto localTrackers = BookTorrentMagnet::trackersOf(engine.magnet);
    stream.open(hash, {}, "Dune", "Frank Herbert", localTrackers);
    expect(!localTrackers.isEmpty() && engine.requestedTrackers.contains(localTrackers.first()),
           "the EPUB request includes the source's own tracker");
    expect(until([&] { return done == hash; }, 25000), "a book opens out of a torrent");
    std::printf("torrent %lld ms\n", clock.elapsed());
    expect(!path.isEmpty() && bytes(path) == bytes(originals + "/Dune - Frank Herbert.epub"), "the EPUB of that title");
    expect(named == "Dune itself", "which says its name too");
    const QString dune = path;
    clear();
    expect(stream.localBook(hash, "Dune Messiah").isEmpty(), "another book of the same torrent is not mistaken for it");
    stream.open(hash, {}, "Dune Messiah", "Frank Herbert", localTrackers, true);
    expect(until([&] { return done == hash; }, 25000) && path != dune
           && bytes(path) == bytes(originals + "/Dune Messiah - Frank Herbert.epub"),
           "Read Along picks the matching EPUB even when a PDF has the exact title");
    expect(stream.owns(hash, path) && stream.owns(hash, dune), "both belong to that torrent");

    clear();
    QFile::remove(dune);
    const auto pdf = dune.chopped(4) + "pdf";
    expect(QFile::copy(originals + "/Dune - Frank Herbert.pdf", pdf)
           && stream.localBook(hash, "Dune") == pdf && stream.localBook(hash, "Dune", true).isEmpty(),
           "a cached PDF remains available to ordinary Read only");
    QFile::remove(pdf);
    stream.open(hash, {}, "Dune", "Frank Herbert");
    stream.cancel(hash);
    until([] { return false; }, 1500);
    expect(done.isEmpty() && refused.isEmpty(), "a cancelled book says nothing more");
    stream.open(hash, {}, "Dune", "Frank Herbert");
    stream.open(md5, "epub", "A Book", "Someone");
    expect(until([&] { return done == md5; }, 5000) && !QFile::exists(dune), "the last one asked for is the one that opens");

    // Several copies at once.
    const auto copies = [&](const QStringList &of) {
        QVariantList out;
        for (const auto &n : of) out.append(QVariantMap{{"id", n == "torrent" ? hash : racers.value(n, n)}, {"format", n == "torrent" ? "" : "epub"}});
        return out;
    };
    int told = 0;
    double most = 0;
    bool back = false;
    QObject::connect(&stream, &BookStream::progress, &app, [&](const QString &id, double got, double total) {
        told += id == racers["crawl"];
        back |= got / total < most;
        most = got / total;
    });
    clear();
    clock.start();
    stream.race(copies({"crawl", "steady", "quick"}), "Race", "Someone");
    const auto fetching = [&] { return QDir(root).entryList({"fetching*"}, QDir::Files).size(); };
    until([] { return false; }, 1500);
    const auto before = fetching();
    until([] { return false; }, 3000);
    expect(before == 3 && fetching() == 2 && done.isEmpty(), "after a few seconds the slowest copy leaves and a second one stays");
    expect(until([&] { return !done.isEmpty(); }, 20000) && done == racers["quick"], "the fastest copy opens");
    std::printf("race %lld ms\n", clock.elapsed());
    expect(clock.elapsed() < 9000 && QCryptographicHash::hash(bytes(path), QCryptographicHash::Md5).toHex() == done.toLatin1(), "as soon as it is whole");
    expect(told > 0 && !back, "the race is told as one book that only moves on");
    until([] { return false; }, 300);
    expect(QDir(root).entryList({"fetching*"}, QDir::Files).isEmpty() && stream.localBook(racers["crawl"], "Race").isEmpty(), "and the others leave nothing behind");

    clear();
    clock.start();
    stream.race(copies({"crawl", "steady", "quick"}), "Race", "Someone");
    expect(until([&] { return done == racers["quick"]; }, 1000), "a copy that is already here opens at once");

    clear();
    stream.race(copies({"crawl"}), "Race", "Someone", true, true);
    expect(until([&] { return fetching() > 0; }, 5000), "the first EPUB starts before the second catalogue answers");
    stream.finishLookup(racers["crawl"], copies({"quick"}));
    expect(until([&] { return done == racers["quick"]; }, 1500) && !fetching(),
           "a late EPUB joins and wins without restarting the original request");
    clear();
    stream.race(copies({"crawl"}), "Race", "Someone", true, true);
    stream.cancel(racers["crawl"]);
    stream.finishLookup(racers["crawl"], copies({"quick"}));
    until([] { return false; }, 250);
    expect(done.isEmpty() && refused.isEmpty() && !fetching(), "a late catalogue cannot reopen a cancelled book");

    clear();
    QFile::remove(dune);
    stream.race(copies({"crawl", "torrent"}), "Dune", "Frank Herbert");
    expect(until([&] { return !done.isEmpty(); }, 25000) && done == hash && path == dune, "a torrent wins from a crawling LibGen");

    clear();
    pages = {"down"};
    const QString gone(32, 'a'), lost(32, 'b');
    int refusals = 0;
    QObject::connect(&stream, &BookStream::failed, &app, [&] { ++refusals; });
    stream.race(copies({gone, lost}), "Race", "Someone");
    expect(until([&] { return !refused.isEmpty(); }, 25000) && refused == gone && done.isEmpty() && !why.isEmpty(), "when no copy comes the race says so");
    until([] { return false; }, 500);
    expect(refusals == 1, "once");
    clear();
    // An edition with no links fails immediately. A 503, in contrast, is retried.
    pages.clear();
    stream.race(copies({gone}), "Race", "Someone", true, true);
    until([] { return false; }, 500);
    expect(refused.isEmpty(), "the first missing EPUB does not reject a pending catalogue");
    stream.finishLookup(gone, {});
    expect(until([&] { return refused == gone; }, 5000) && !why.isEmpty(), "an empty late catalogue preserves the failure");
    pages = {"down"};
    clear();
    stream.race(copies({gone, "steady"}), "Race", "Someone");
    expect(until([&] { return !done.isEmpty(); }, 25000) && done == racers["steady"], "a dead copy does not stop the others");
    clear();
    stream.race(copies({"crawl", "late"}), "Race", "Someone");
    stream.cancel(racers["crawl"]);
    until([] { return false; }, 1500);
    expect(done.isEmpty() && refused.isEmpty() && QDir(root).entryList({"fetching*"}, QDir::Files).isEmpty(), "a cancelled race says nothing more");

    clear();
    clock.start();
    stream.open(racers["late"], "epub", "Race", "Someone");
    expect(until([&] { return done == racers["late"]; }, 40000) && clock.elapsed() < 15000, "an address that failed is asked again while the other one crawls");
    pages = {"two"};
    for (int i = 0; i < 45; ++i) {
        QFile old(root + QStringLiteral("/%1.epub").arg(i, 32, 16, QLatin1Char('0')));
        if (!old.open(QIODevice::ReadWrite)) return 3;
        old.setFileTime(QDateTime::currentDateTime().addDays(-1 - i), QFileDevice::FileModificationTime);
        old.setFileTime(QDateTime::currentDateTime().addDays(-1 - i), QFileDevice::FileAccessTime);
    }
    clear();
    QFile::remove(dune);
    stream.open(hash, {}, "Dune", "Frank Herbert");
    until([&] { return done == hash; }, 25000);
    expect(left().size() == 40 && QFile::exists(dune) && QFile::exists(first), "old copies make room, the latest stay");

    clear();
    const QString nobody(40, 'c');
    engine.magnet = "magnet:?xt=urn:btih:" + nobody + "&tr=udp://127.0.0.1:9/announce";
    clock.start();
    stream.open(nobody, {}, "Dune", "Frank Herbert");
    expect(until([&] { return refused == nobody; }, 40000) && clock.elapsed() < 30000, "a torrent nobody shares is given up soon");
    std::printf("nobody %lld ms\n", clock.elapsed());
    return failures;
}
