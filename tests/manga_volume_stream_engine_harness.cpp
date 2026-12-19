// Reading a manga volume while it downloads, through the REAL torrent engine and the real
// service: bare magnet -> file list from a peer -> page 1 -> a jump -> the finished volume.
// The only peer is a speed-limited seeder on this machine. Run by hand:
//   manga_volume_stream_engine_harness [file.cbz] [MB/s]
#include "engine/CbzArchive.h"
#include "engine/MangaSynopsisEnricher.h"
#include "engine/MangaTankobanService.h"
#include "engine/MangaVolumeArchiveIngestor.h"
#include "engine/MangaVolumeIndex.h"
#include "engine/MangaVolumePacker.h"
#include "torrent/engine/TorrentEngine.h"

#include <QCoreApplication>
#include <QElapsedTimer>
#include <QFile>
#include <QNetworkAccessManager>
#include <QRandomGenerator>
#include <QTemporaryDir>
#include <QUrl>

#include <libtorrent/add_torrent_params.hpp>
#include <libtorrent/bencode.hpp>
#include <libtorrent/create_torrent.hpp>
#include <libtorrent/session.hpp>
#include <libtorrent/settings_pack.hpp>
#include <libtorrent/torrent_info.hpp>

#include <cstdio>
#include <cstdlib>

using namespace MangaTankoban;

static void require(bool ok, const char* what)
{
    if (ok) return;
    std::printf("FAIL: %s\n", what);
    std::exit(1);
}

class NoSearch final : public IMangaNyaaSearch {
public:
    void search(const SeriesSnapshot&, const QString&) override {}
    void searchSeries(const SeriesSnapshot&) override {}
    void cancel() override {}
};

static QByteArray bytesOf(const QString& path)
{
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray();
}

int main(int argc, char** argv)
{
    QCoreApplication app(argc, argv);
    std::setvbuf(stdout, nullptr, _IONBF, 0);
    QTemporaryDir root;
    const double rate = argc > 2 ? std::atof(argv[2]) : 2;

    const QString seedDir = root.filePath("seed"), name = QStringLiteral("Fixture v01.cbz");
    QDir().mkpath(seedDir);
    if (argc > 1) {
        require(QFile::copy(QString::fromLocal8Bit(argv[1]), seedDir + '/' + name), "copy the comic");
    } else {
        const QString pages = root.filePath("pages");
        QDir().mkpath(pages);
        QStringList names;
        QRandomGenerator rng(7);
        for (int i = 0; i < 60; ++i) {
            names << QStringLiteral("p%1.jpg").arg(i + 1);
            QByteArray bytes("\xFF\xD8\xFF", 3);
            for (int k = 0; k < 100000; ++k) { const quint32 v = rng.generate(); bytes.append(reinterpret_cast<const char*>(&v), 4); }
            QFile file(pages + '/' + names.last());
            require(file.open(QIODevice::WriteOnly) && file.write(bytes) == bytes.size(), "fixture page");
        }
        require(CbzArchive::writeImagesAtomic(seedDir + '/' + name, pages, names), "fixture comic");
    }
    const QString comic = seedDir + '/' + name;
    const auto entries = CbzArchive::imageEntries(comic);
    require(!entries.isEmpty(), "comic has pages");

    lt::settings_pack settings;
    settings.set_str(lt::settings_pack::listen_interfaces, "127.0.0.1:0");
    settings.set_bool(lt::settings_pack::enable_dht, false);
    settings.set_bool(lt::settings_pack::enable_lsd, false);
    settings.set_bool(lt::settings_pack::enable_upnp, false);
    settings.set_bool(lt::settings_pack::enable_natpmp, false);
    lt::session seeder(settings);
    lt::file_storage files;
    files.add_file(name.toStdString(), QFileInfo(comic).size());
    lt::create_torrent creator(files, 1 << 20, lt::create_torrent::v1_only);
    lt::set_piece_hashes(creator, seedDir.toStdString());
    std::vector<char> meta;
    lt::bencode(std::back_inserter(meta), creator.generate());
    lt::add_torrent_params seed;
    seed.ti = std::make_shared<lt::torrent_info>(meta, lt::from_span);
    seed.save_path = seedDir.toStdString();
    seed.flags = lt::torrent_flags::seed_mode;
    seed.upload_limit = int(rate * 1e6);
    const QString hash = QString::fromLatin1(QByteArray::fromStdString(seed.ti->info_hashes().v1.to_string()).toHex());
    seeder.add_torrent(seed);
    while (!seeder.listen_port()) QThread::msleep(10);

    QNetworkAccessManager nam;
    TorrentEngine engine(root.filePath("engine"));
    NoSearch search;
    MangaTorrentEngineAdapter adapter(&engine);
    MangaVolumeTorrentDownloader transport(&adapter, root.filePath("ledger.json"), root.filePath("torrent"));
    MangaVolumeIndex index(root.filePath("data"));
    MangaVolumeArchiveIngestor ingestor(&index);
    MangaSynopsisEnricher enricher(&nam, root.filePath("synopsis.json"));
    {
        MangaTankobanService service(&search, &transport, &index, &ingestor, &enricher, nullptr, nullptr, nullptr, nullptr);
        QElapsedTimer clock;
        QHash<int, QString> pages;
        int count = 0;
        double page1 = 0, jumped = 0, jumpStart = 0;
        bool finished = false, opened = false;
        const int target = int(entries.size()) * 7 / 10;
        QString problem;
        double token = 0;
        QObject::connect(&service, &MangaTankobanService::liveManifestReady, [&](const QString&, int n, double) { count = n; });
        QObject::connect(&service, &MangaTankobanService::livePageReady, [&](const QString& id, int page, const QUrl& url, double) {
            pages[page] = url.toLocalFile();
            if (page == 0) page1 = clock.elapsed() / 1000.;
            if (page == target && jumpStart > 0 && !jumped) jumped = clock.elapsed() / 1000. - jumpStart;
            if (page == 0) QTimer::singleShot(1500, &service, [&, id] {
                opened = true; jumpStart = clock.elapsed() / 1000.;
                if (pages.contains(target)) jumpStart = 0;
                service.setLiveFocus(id, target, token);
            });
        });
        QObject::connect(&service, &MangaTankobanService::liveFailed, [&](const QString&, int page, const QString& why, double) {
            problem = QString::number(page) + ' ' + why; });
        QObject::connect(&service, &MangaTankobanService::finished, [&] { finished = true; });
        QObject::connect(&service, &MangaTankobanService::failed, [&](const QString&, const QString& why) { problem = why; });

        VolumeRecord volume;
        volume.id = QStringLiteral("tankoban:fixture:volume:1");
        volume.seriesId = QStringLiteral("fixture");
        volume.number = QStringLiteral("1");
        MangaNyaaCandidate candidate;
        candidate.title = QStringLiteral("Fixture v01");
        candidate.infoHash = hash;
        // A dead local tracker keeps this fixture away from public ones.
        candidate.magnetUri = QStringLiteral("magnet:?xt=urn:btih:%1&tr=http%3A%2F%2F127.0.0.1%3A9%2Fannounce").arg(hash);
        clock.start();
        transport.download(volume, candidate);
        token = service.startLive(volume.id, volume.seriesId);
        require(token > 0, "a volume still finding its files can be read live");
        QTimer connectPeer;
        QObject::connect(&connectPeer, &QTimer::timeout, [&] {
            engine.addPeer(hash, QStringLiteral("127.0.0.1:%1").arg(seeder.listen_port())); });
        connectPeer.start(250);
        while (clock.elapsed() < 240000 && problem.isEmpty() && !(finished && pages.size() == entries.size()))
            app.processEvents(QEventLoop::AllEvents | QEventLoop::WaitForMoreEvents, 50);
        if (!problem.isEmpty()) std::printf("reported: %s\n", qPrintable(problem));
        require(problem.isEmpty(), "nothing failed");
        require(opened && count == entries.size(), "opened with the whole page list");
        require(finished && pages.size() == entries.size(), "every page arrived and the volume finished");
        const double total = clock.elapsed() / 1000.;
        const auto local = service.localPages(volume.id);
        require(local.size() == entries.size(), "the finished volume is in the library");
        for (int i = 0; i < entries.size(); ++i) {
            const auto right = CbzArchive::readEntry(comic, entries[i].name);
            require(!right.isEmpty() && bytesOf(pages[i]) == right, "live page is byte for byte right");
            require(local[i].toMap()["entry"].toString() == entries[i].name, "page numbers match the finished volume");
        }
        std::printf("%lld pages, %.0f MB at %.1f MB/s: page 1 %.1fs, jump to page %d %.1fs, all done %.1fs\n",
                    (long long)entries.size(), QFileInfo(comic).size() / 1e6, rate, page1, target + 1, jumped, total);
        const QString liveDir = QFileInfo(pages[0]).absolutePath();
        service.stopLive(volume.id, token);
        for (int i = 0; i < 50 && QFileInfo::exists(liveDir); ++i) { QCoreApplication::sendPostedEvents(nullptr, QEvent::DeferredDelete); app.processEvents(); QThread::msleep(10); }
        require(!QFileInfo::exists(liveDir), "closing the reader clears the live pages");
    }
    engine.stop();
    std::puts("MANGA_VOLUME_STREAM_ENGINE_OK");
    return 0;
}
