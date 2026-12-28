// An audiobook played out of its torrent. Run by audiobook_stream.py, which shares a made-up book from a
// small local sender and starts the real stream engine.
//   audiobook_stream_harness <port> <hash> <folder of the original files> <magnet of the local sender> <hash nobody shares>
#include "engine/AudiobookStream.h"
#include "player/streamserver.h"

#include <QCoreApplication>
#include <QElapsedTimer>
#include <QFile>
#include <QHash>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QTemporaryDir>
#include <QUrl>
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

// The made-up book is asked for at its own local tracker, not at public ones.
class LocalEngine : public StreamServer {
public:
    using StreamServer::StreamServer;
    void requestMagnetManifest(const QString &token, const QString &hash, const QString &) override
    { ++requests; StreamServer::requestMagnetManifest(token, hash, magnet); }
    int requests = 0;
    QString magnet;
};

int main(int argc, char **argv) {
    QCoreApplication app(argc, argv);
    if (argc < 6) return 2;
    const QString hash = QString::fromLatin1(argv[2]), originals = QString::fromLocal8Bit(argv[3]), nobody = QString::fromLatin1(argv[5]);
    QTemporaryDir root;
    const QString store = root.filePath("streams.json");
    LocalEngine engine(quint16(atoi(argv[1])), nullptr);
    engine.magnet = QString::fromLatin1(argv[4]);
    engine.warmUp();
    until([&] { return engine.ready(); }, 5000);

    const QString key = "dune|herbert#src:" + hash;
    const QStringList order{"Part 1.mp3", "Part 2.mp3", "Part 10.mp3"};
    const QVariantMap request{{"recordingKey", key}, {"pairKey", "dune|herbert"}, {"infoHash", hash.toUpper()},
                              {"title", "Dune"}, {"author", "Frank Herbert"}, {"trackers", QStringList{}}};
    QString ready, refused;
    const auto watch = [&](AudiobookStream &s) {
        QObject::connect(&s, &AudiobookStream::ready, &app, [&](const QString &k) { ready = k; });
        QObject::connect(&s, &AudiobookStream::failed, &app, [&](const QString &k, const QString &) { refused = k; });
    };
    QNetworkAccessManager net;
    const auto fetch = [&](const QString &url, qint64 from, qint64 size) {
        QNetworkRequest ask{QUrl(url)};
        ask.setRawHeader("Range", "bytes=" + QByteArray::number(from) + '-' + QByteArray::number(from + size - 1));
        auto *reply = net.get(ask);
        until([&] { return reply->isFinished(); }, 30000);
        const auto data = reply->readAll();
        reply->deleteLater();
        return data;
    };
    const auto original = [&](const QString &name, qint64 from, qint64 size) {
        QFile file(originals + '/' + name);
        return file.open(QIODevice::ReadOnly) && file.seek(from) ? file.read(size) : QByteArray();
    };
    {
        AudiobookStream stream(&engine, store);
        watch(stream);
        auto bundle = request;
        bundle["bundle"] = true;
        expect(!stream.remember(bundle) && !stream.remember({{"recordingKey", "x"}, {"infoHash", "short"}}), "bundles and bad hashes are refused");
        expect(stream.remember(request) && stream.has(key), "a recording is remembered");
        expect(stream.files(key).isEmpty(), "no addresses before the list is here");
        QElapsedTimer clock;
        clock.start();
        stream.open(key);
        expect(until([&] { return ready == key; }, 20000), "the book opens");
        std::printf("list %lld ms\n", clock.elapsed());
        const auto files = stream.files(key);
        expect(files.size() == 3 && stream.names(key) == order, "only the audio files, in listening order");
        if (files.size() != 3) return failures;
        expect(QUrl(files.first()).query() == "audiobook=1", "the player and aligner request bounded audiobook ranges");
        bool same = true;
        for (int i = 0; i < 3; ++i) { const auto got = fetch(files[i], 200000, 70000); same &= got.size() == 70000 && got == original(order[i], 200000, 70000); }
        expect(same, "each address is that file, from the middle too");
        stream.playing(key, 0);
        stream.playing(key, 2);
        stream.playing(key, 9);
        expect(stream.recordingsForWork("dune|herbert").size() == 1 && stream.recordingsForWork({}).isEmpty(), "a book knows its streamed recordings");
        // Pairing looks up several recordings beside the one that plays.
        QHash<QString, QStringList> found, named;
        QObject::connect(&stream, &AudiobookStream::found, &app, [&](const QString &k, const QStringList &f, const QStringList &n) { found.insert(k, f); named.insert(k, n); });
        auto other = request;
        other["recordingKey"] = "raced";
        stream.find(other);
        stream.find({{"recordingKey", "bad"}, {"infoHash", "short"}});
        expect(until([&] { return found.size() == 2; }, 20000) && found["raced"] == files && found["bad"].isEmpty(), "recordings can be looked up side by side");
        expect(named["raced"].size() == 3 && named["raced"].first().endsWith(order.first()) && named["bad"].isEmpty(), "each with its files' own names");
        expect(!stream.has("raced") && stream.files(key) == files, "looking up remembers nothing and leaves the open book alone");
        stream.stopFinding("raced");
        const auto before = engine.requests;
        ready.clear();
        stream.remember(other);
        stream.open("raced");
        expect(ready.isEmpty() && until([&] { return ready == "raced"; }, 1000)
            && stream.files("raced") == files && engine.requests == before, "the winner plays without requesting the same manifest again");
        stream.forget("raced");
        bool reusable = true;
        for (int i = 0; i < 35; ++i) {
            found.clear();
            stream.find(other);
            if (!until([&] { return found.contains("raced"); }, 3000) || found["raced"] != files) { reusable = false; break; }
            stream.stopFinding();
        }
        expect(reusable, "completed lookups release the stream server's request slots");
        found.clear();
        stream.find(other);
        stream.stopFinding();
        until([] { return false; }, 1500);
        expect(found.isEmpty(), "a race that is over says nothing more");
        ready.clear();
        stream.open(key);
        stream.close(key);
        until([] { return false; }, 1500);
        expect(ready.isEmpty() && stream.files(key).isEmpty(), "a closed book says nothing more");
    }
    {   // another day
        AudiobookStream stream(&engine, store);
        watch(stream);
        expect(stream.has(key) && stream.names(key) == order && stream.entry(key)["title"] == "Dune", "remembered after a restart, with its chapters");
        stream.open(key);
        expect(until([&] { return ready == key; }, 20000) && stream.files(key).size() == 3, "and opens again");
        engine.magnet = "magnet:?xt=urn:btih:" + nobody;
        auto lost = request;
        lost["recordingKey"] = "lost";
        lost["infoHash"] = nobody;
        stream.remember(lost);
        stream.open("lost");
        expect(stream.files(key).isEmpty(), "one book at a time");
        until([] { return false; }, 2000);
        expect(refused.isEmpty() && ready != "lost", "a torrent nobody shares keeps trying for a while");
        stream.forget("lost");
        expect(!stream.has("lost") && stream.has(key), "a recording can be forgotten");
    }
    return failures;
}
