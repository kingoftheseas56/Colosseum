// Phase 1 exit gate — tankorent engine import (spec 2026-07-13).
// PROVES over live DHT/trackers, on the IMPORTED engine:
//   fresh lane:  magnet -> metadata -> per-file pick (smallest file only,
//                setFilePriorities) -> that file completes -> resume blob
//                persisted -> exit 0
//   resume lane (--resume): the .fastresume from the fresh lane parses with
//                progress intact (kill-and-restart survival, offline) -> exit 0
// Usage:
//   torrent_engine_download_harness.exe --controls   (offline, synthetic)
//   torrent_engine_download_harness.exe <workDir> [magnetUri]
//   torrent_engine_download_harness.exe --resume <workDir>
// Exit: 0 PASS · 1 FAIL · 2 TIMEOUT. Verdict rides the exit code; the watchdog
// guarantees the FRESH lane exits (house law: a hung harness is a failed
// harness). The resume lane is synchronous-by-construction — no event loop,
// so it cannot hang and needs no watchdog.
// Default torrent: Blender's Sintel (open movie, legal, seeded for a decade).
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonObject>
#include <QTimer>
#include <QElapsedTimer>
#include <QTemporaryDir>
#include <libtorrent/create_torrent.hpp>
#include <libtorrent/magnet_uri.hpp>
#include <libtorrent/read_resume_data.hpp>
#include <libtorrent/torrent_info.hpp>
#include <QVector>
#include <cstdio>
#include "torrent/engine/TorrentEngine.h"

namespace {
const char* kDefaultMagnet =
    "magnet:?xt=urn:btih:08ada5a7a6183aae1e09d831df6748d566095a10&dn=Sintel"
    "&tr=udp%3A%2F%2Ftracker.opentrackr.org%3A1337%2Fannounce"
    "&tr=udp%3A%2F%2Fopen.demonii.com%3A1337%2Fannounce"
    "&tr=udp%3A%2F%2Ftracker.torrent.eu.org%3A451%2Fannounce";
}

// Offline control checks use the real engine, alert thread and disk jobs.
// Leave the session's listeners, DHT and discovery disabled throughout.
class TorrentControlTest {
public:
    static int run()
    {
        QTemporaryDir dir;
        if (!dir.isValid()) return 1;
        TorrentEngine engine(dir.path());
        engine.ensureDirs();
        lt::settings_pack settings;
        settings.set_int(lt::settings_pack::auto_manage_interval, 1);
        const auto mask = lt::alert_category::status | lt::alert_category::storage | lt::alert_category::error;
        settings.set_int(lt::settings_pack::alert_mask,
                         static_cast<int>(static_cast<lt::alert_category_t::underlying_type>(mask)));
        engine.m_session.apply_settings(settings);

        lt::file_storage files;
        files.add_file("fixture/first.cbz", 16384);
        files.add_file("fixture/second.cbz", 16384);
        lt::create_torrent creator(files, 16384, lt::create_torrent::v1_only);
        creator.set_hash(lt::piece_index_t{0}, lt::sha1_hash("12345678901234567890"));
        creator.set_hash(lt::piece_index_t{1}, lt::sha1_hash("12345678901234567891"));
        auto data = creator.generate_buf();
        lt::torrent_info ti(data.data(), int(data.size()));
        const auto magnet = QString::fromStdString(lt::make_magnet_uri(ti));
        const auto hash = engine.addMagnet(magnet, dir.path(), TorrentStartMode::MetadataOnly);
        if (hash.isEmpty()) return 1;
        auto h = engine.m_records.value(hash).handle;
        engine.startAlertWorker();
        const auto check = [](bool ok, const char* name) {
            std::printf("%s: %s\n", ok ? "PASS" : "FAIL", name);
            std::fflush(stdout);
            return ok;
        };
        const auto waitFor = [](auto predicate) {
            QElapsedTimer timer;
            timer.start();
            while (!predicate()) {
                if (timer.elapsed() > 8000) return false;
                QThread::msleep(20);
            }
            return true;
        };
        const auto mode = [&](bool paused, bool managed, bool metadataOnly) {
            const auto f = h.status().flags;
            return bool(f & lt::torrent_flags::paused) == paused
                && bool(f & lt::torrent_flags::auto_managed) == managed
                && bool(f & lt::torrent_flags::upload_mode) == metadataOnly;
        };
        if (!check(mode(false, false, true) && !engine.allStatuses().first().forceStarted,
                   "metadata-only is outside the queue and is not a forced start")) return 1;
        engine.pauseTorrent(hash);
        engine.resumeTorrent(hash);
        if (!check(mode(false, false, true), "resume before selection only resolves metadata")) return 1;
        if (!check(h.set_metadata(ti.info_section()) && waitFor([&]{ return engine.hasMetadata(hash); }),
                   "local two-file metadata accepted")) return 1;
        engine.forceRecheck(hash);
        if (!check(mode(false, false, true), "recheck cannot admit an unselected draft")) return 1;
        engine.setFilePriorities(hash, {0, 0});
        engine.forceStart(hash);
        QThread::msleep(1200);
        if (!check(mode(false, false, true), "force cannot bypass an empty selection")) return 1;
        engine.pauseTorrent(hash);
        engine.setFilePriorities(hash, {0, 4});
        engine.startTorrent(hash, {});
        QThread::msleep(2200);
        if (!check(mode(true, false, true), "pause wins over a late selection and queue ticks")) return 1;
        engine.resumeTorrent(hash);
        if (!check(waitFor([&]{ return mode(false, true, false); }), "selected transfer enters the queue")) return 1;
        const auto priorities = h.get_file_priorities();
        if (!check(priorities.size() == 2 && priorities[0] == lt::dont_download
                   && priorities[1] == lt::default_priority, "only the requested file is selected")) return 1;
        engine.pauseTorrent(hash);
        engine.addMagnet(magnet, dir.path(), TorrentStartMode::Queued);
        QThread::msleep(2200);
        if (!check(mode(true, false, false) && engine.allStatuses().size() == 1,
                   "paused transfer survives duplicate add and queue ticks")) return 1;
        engine.forceStart(hash);
        if (!check(mode(false, false, false) && engine.allStatuses().first().forceStarted,
                   "forced transfer bypasses queue")) return 1;
        engine.pauseTorrent(hash);
        engine.resumeTorrent(hash);
        if (!check(mode(false, true, false), "ordinary resume restores queue management")) return 1;

        const auto other = engine.addMagnet(QStringLiteral("magnet:?xt=urn:btih:1111111111111111111111111111111111111111"),
                                            dir.path(), TorrentStartMode::Paused);
        if (other.isEmpty()) return 1;
        {
            QMutexLocker lock(&engine.m_mutex);
            h = engine.m_records.value(other).handle;
        }
        QThread::msleep(2200);
        if (!check(mode(true, false, false), "paused album restore stays inert")) return 1;
        engine.resumeTorrent(other);
        if (!check(mode(false, true, false), "restored album resumes normally")) return 1;
        engine.pauseTorrent(hash);
        engine.stop();

        TorrentEngine restarted(dir.path());
        restarted.m_session.apply_settings(settings);
        const QString resumePath = dir.filePath("resume/" + hash + ".fastresume");
        if (!check(restarted.addFromResume(resumePath, dir.path(), true) == hash,
                   "fresh session restores the saved torrent identity")) return 1;
        h = restarted.m_records.value(hash).handle;
        restarted.startAlertWorker();
        QThread::msleep(2200);
        if (!check(mode(true, false, false), "saved pause survives restart and queue ticks")) return 1;
        const auto restored = h.get_file_priorities();
        if (!check(restored == priorities, "restart preserves file selection")) return 1;
        restarted.resumeTorrent(hash);
        if (!check(mode(false, true, false), "restored download rejoins the queue")) return 1;
        restarted.stop();

        TorrentEngine selected(dir.path());
        selected.m_session.apply_settings(settings);
        if (!check(!selected.openSelection(other, magnet, dir.path(), true),
                   "journal identity must match the magnet")) return 1;
        if (!check(selected.openSelection(hash, magnet, dir.path(), true)
                   && selected.torrentFiles(hash).size() == 2,
                   "journal replay exposes saved metadata without a peer")) return 1;
        h = selected.m_records.value(hash).handle;
        selected.startAlertWorker();
        if (!check(mode(true, false, true) && !selected.openSelection(hash, magnet, dir.path(), true),
                   "restoration holds one paused handle before selection")) return 1;
        selected.setFilePriorities(hash, {7, 0});
        selected.startTorrent(hash, dir.path());
        if (!check(waitFor([&]{ return mode(false, true, false); })
                   && h.get_file_priorities().size() == 2
                   && h.get_file_priorities()[1] == lt::dont_download,
                   "survivors replace stale priorities before queue admission")) return 1;
        selected.pauseTorrent(hash);
        selected.stop();

        TorrentEngine held(dir.path());
        if (!check(held.openSelection(hash, magnet, dir.path(), true), "restore explicit pause")) return 1;
        h = held.m_records.value(hash).handle;
        held.setFilePriorities(hash, {0, 7});
        held.startTorrent(hash, dir.path());
        if (!check(mode(true, false, true), "selection never overrides a saved user pause")) return 1;
        {
            // Drive the shutdown drain synchronously so in-flight saves and
            // move replies cannot race the assertions on the main thread.
            QTemporaryDir cache;
            QTemporaryDir payload;
            if (!cache.isValid() || !payload.isValid()) return 1;
            TorrentEngine disk(cache.path());
            disk.ensureDirs();
            disk.m_session.apply_settings(settings);
            if (disk.addFromResume(resumePath, payload.path(), true) != hash) return 1;
            const auto checkpoint = cache.filePath("resume/" + hash + ".fastresume");
            disk.pauseTorrent(hash);
            disk.pauseTorrent(hash);
            if (!check(disk.m_records.value(hash).saveAgain, "pending saves coalesce")) return 1;
            auto report = disk.saveAllResumeData();
            if (!check(report.saved == 1 && !report.failed && !report.timedOut
                       && QFileInfo(checkpoint).size() > 0, "final flush waits for its own save")) return 1;
            const auto read = [](const QString& path) {
                QFile f(path);
                return f.open(QIODevice::ReadOnly) ? f.readAll() : QByteArray{};
            };
            const auto before = read(checkpoint);
            QDir root(cache.path());
            if (!root.rename("resume", "backup")) return 1;
            QFile blocker(cache.filePath("resume"));
            if (!blocker.open(QIODevice::WriteOnly)) return 1;
            blocker.close();
            report = disk.saveAllResumeData();
            if (!check(report.failed == 1 && !report.saved && !report.timedOut,
                       "blocked checkpoint directory is a failure, never a save")) return 1;
            if (!blocker.remove() || !root.rename("backup", "resume")) return 1;
            if (!check(!before.isEmpty() && read(checkpoint) == before,
                       "previous checkpoint remains readable after failure")) return 1;

            const auto target = cache.filePath("moved");
            const auto next = cache.filePath("second");
            if (!QDir().mkpath(payload.filePath("fixture"))) return 1;
            QFile source(payload.filePath("fixture/first.cbz"));
            if (!source.open(QIODevice::WriteOnly) || !source.resize(16384)) return 1;
            source.close();
            QFile obstacle(target);
            if (!obstacle.open(QIODevice::WriteOnly)) return 1;
            obstacle.close();
            disk.moveStorage(hash, target);
            if (!check(disk.m_records.value(hash).savePath == payload.path(),
                       "move request does not publish an unconfirmed folder")) return 1;
            report = disk.saveAllResumeData();
            if (!check(!report.timedOut && disk.m_records.value(hash).moves.isEmpty()
                       && QDir(disk.m_records.value(hash).savePath) == QDir(payload.path()),
                       "failed move keeps the actual folder")) return 1;
            if (!obstacle.remove()) return 1;
            disk.moveStorage(hash, target);
            disk.moveStorage(hash, next);
            if (!check(disk.m_records.value(hash).moves.size() == 2,
                       "same destination can be retried and moves are serialized")) return 1;
            report = disk.saveAllResumeData();
            if (!check(report.saved == 1 && QDir(disk.m_records.value(hash).savePath) == QDir(next)
                       && QFileInfo::exists(next + "/fixture/first.cbz"),
                       "flush follows both confirmed moves")) return 1;
            disk.pauseTorrent(hash);
            disk.removeTorrent(hash, false);
            if (disk.addMagnet("magnet:?xt=urn:btih:" + other, payload.path(),
                               TorrentStartMode::Paused) != other) return 1;
            report = disk.saveAllResumeData();
            if (!check(report.saved == 1 && !QFileInfo::exists(checkpoint)
                       && QFileInfo::exists(cache.filePath("resume/" + other + ".fastresume")),
                       "late removed save neither resurrects nor satisfies another handle")) return 1;
        }

        {
            QTemporaryDir cache;
            if (!cache.isValid()) return 1;
            const QString third(40, '2');
            const auto add = [&](TorrentEngine& q, const QString& key) {
                return q.addMagnet("magnet:?xt=urn:btih:" + key, cache.path(),
                                   TorrentStartMode::Paused) == key;
            };
            {
                TorrentEngine q(cache.path());
                q.ensureDirs();
                q.m_session.apply_settings(settings);
                if (!add(q, hash) || !add(q, other) || !add(q, third)) return 1;
                q.queuePositionTop(third);
                if (!check(q.liveQueueLocked() == QStringList{third, hash, other},
                           "top shifts both displaced downloads")) return 1;
                q.queuePositionBottom(third);
                q.queuePositionUp(other);
                q.queuePositionDown(hash);
                if (!check(q.liveQueueLocked() == QStringList{other, third, hash},
                           "bottom, up and down preserve relative order")) return 1;
                if (!check(q.setQueuePosition(hash, 1)
                           && q.liveQueueLocked() == QStringList{other, hash, third}
                           && !q.setQueuePosition("unknown", 0), "absolute queue position and unknown key")) return 1;
            }
            TorrentEngine q(cache.path());
            q.m_session.apply_settings(settings);
            if (!check(q.allStatuses().isEmpty(), "queue file cannot create orphan jobs")) return 1;
            if (!add(q, third) || !add(q, hash) || !add(q, other)) return 1;
            if (!check(q.liveQueueLocked() == QStringList{other, hash, third},
                       "queue survives reverse-order restart")) return 1;
            q.removeTorrent(hash, false);
            if (!check(!q.m_queueOrder.contains(hash) && q.liveQueueLocked() == QStringList{other, third},
                       "cancel removes only its own rank")) return 1;
        }
        {
            QTemporaryDir cache;
            TorrentEngine q(cache.path());
            q.ensureDirs();
            q.m_session.apply_settings(settings);
            if (q.addFromResume(resumePath, cache.path(), true) != hash) return 1;
            if (q.addMagnet("magnet:?xt=urn:btih:" + other, cache.path(),
                            TorrentStartMode::Paused) != other) return 1;
            h = q.m_records.value(hash).handle;
            q.queuePositionTop(hash);
            // No alert worker yet. Issue commands in a deterministic window
            // before delivery, then exercise the missed-alert status path.
            const auto settle = [&] {
                return waitFor([&] {
                    QMutexLocker lock(&q.m_mutex);
                    auto& rec = q.m_records[hash];
                    q.reconcileCheckLocked(rec, h.status());
                    return !rec.afterCheck;
                });
            };
            q.forceRecheck(hash);
            q.forceRecheck(hash);
            if (!check(q.m_records.value(hash).afterCheck.has_value() && settle()
                       && mode(true, false, false) && q.liveQueueLocked().first() == hash,
                       "repeated check recovers a missed alert and preserves pause and rank")) return 1;
            q.forceStart(hash);
            q.forceRecheck(hash);
            q.pauseTorrent(hash);
            const auto flushed = q.saveAllResumeData();
            QFile mid(cache.filePath("resume/" + hash + ".fastresume"));
            if (!mid.open(QIODevice::ReadOnly)) return 1;
            const auto bytes = mid.readAll();
            mid.close();
            lt::error_code parseError;
            const auto saved = lt::read_resume_data({bytes.constData(), int(bytes.size())}, parseError);
            if (!check(flushed.saved == 2 && !parseError && (saved.flags & lt::torrent_flags::paused)
                       && !(saved.flags & (lt::torrent_flags::auto_managed | lt::torrent_flags::upload_mode)),
                       "shutdown during check saves user pause without temporary check flags")) return 1;
            if (!check(settle() && mode(true, false, false),
                       "pause during forced recheck wins")) return 1;
            q.forceRecheck(hash);
            q.resumeTorrent(hash);
            if (!check(settle() && mode(false, true, false),
                       "resume during check returns to managed queue")) return 1;
            q.forceRecheck(hash);
            q.forceStart(hash);
            if (!check(settle() && mode(false, false, false),
                       "new force command wins over prior queue policy")) return 1;
            q.forceRecheck(hash);
            auto errorStatus = h.status();
            errorStatus.errc = lt::errors::invalid_torrent_handle;
            q.reconcileCheckLocked(q.m_records[hash], errorStatus);
            if (!check(mode(true, false, false) && q.m_records.value(hash).userPaused,
                       "check error leaves a forced job paused")) return 1;
            q.forceStart(hash);
            q.forceRecheck(hash);
            q.startAlertWorker();
            if (!check(waitFor([&] {
                QMutexLocker lock(&q.m_mutex);
                return !q.m_records.value(hash).afterCheck && mode(false, false, false);
            }), "live alert worker preserves a forced transfer")) return 1;
            q.forceRecheck(hash);
            q.removeTorrent(hash, false);
            q.stop();
            if (!check(!q.hasTorrent(hash) && !QFileInfo::exists(cache.filePath("resume/" + hash + ".fastresume")),
                       "removal during recheck cannot resurrect the download")) return 1;
        }

        {
            QTemporaryDir cache;
            TorrentEngine backlog(cache.path());
            backlog.ensureDirs();
            backlog.m_session.apply_settings(settings);
            constexpr int jobs = 132; // exercise a second shutdown batch
            for (int i = 1; i <= jobs; ++i) {
                const QString key = QString("%1").arg(i, 40, 16, QLatin1Char('0'));
                if (backlog.addMagnet("magnet:?xt=urn:btih:" + key, cache.path(),
                                      TorrentStartMode::Paused) != key) return 1;
                if (i % 4 == 0) backlog.pauseTorrent(key);
            }
            QElapsedTimer clock;
            clock.start();
            const auto report = backlog.saveAllResumeData();
            const auto elapsed = clock.elapsed();
            std::printf("Backlog: %d saved, %d failed, %d timed out in %lld ms\n",
                        report.saved, report.failed, report.timedOut, static_cast<long long>(elapsed));
            if (!check(report.saved + report.failed + report.removed + report.unchanged + report.timedOut == jobs
                       && !report.failed && report.saved == QDir(cache.filePath("resume"))
                              .entryList({"*.fastresume"}, QDir::Files).size()
                       && elapsed < 6000, "shutdown accounts for each job once across batches")) return 1;
        }

        QFile corrupt(resumePath);
        if (!corrupt.open(QIODevice::WriteOnly | QIODevice::Truncate)) return 1;
        corrupt.write("bad checkpoint");
        corrupt.close();
        TorrentEngine fallback(dir.path());
        if (!check(fallback.openSelection(hash, magnet, dir.path(), true), "bad checkpoint falls back")) return 1;
        h = fallback.m_records.value(hash).handle;
        if (!check(mode(false, false, true) && fallback.torrentFiles(hash).isEmpty(),
                   "fallback admits metadata only")) return 1;
        std::puts("TORRENT_CONTROLS_OK");
        return 0;
    }
};

int main(int argc, char** argv)
{
    QCoreApplication app(argc, argv);
    // Engine reads/writes QSettings (tankorent/bannedPeers); without these a bare
    // harness pollutes HKCU\Software\Unknown Organization (review M2, 2026-07-13).
    QCoreApplication::setOrganizationName(QStringLiteral("Brotherhood"));
    QCoreApplication::setApplicationName(QStringLiteral("ColosseumEngineHarness"));
    const QStringList args = app.arguments();
    if (args.contains(QStringLiteral("--controls"))) return TorrentControlTest::run();
    const bool resumeLane = args.contains(QStringLiteral("--resume"));
    QString workDir;
    QString magnet = QString::fromLatin1(kDefaultMagnet);
    if (resumeLane) {
        if (args.size() < 3) { std::printf("FAIL: --resume needs <workDir>\n"); return 1; }
        workDir = args.at(2);
    } else {
        if (args.size() < 2) { std::printf("FAIL: need <workDir> [magnet]\n"); return 1; }
        workDir = args.at(1);
        if (args.size() >= 3) magnet = args.at(2);
    }
    const QString cacheDir = workDir + QStringLiteral("/cache");
    const QString saveDir  = workDir + QStringLiteral("/files");
    QDir().mkpath(cacheDir);
    QDir().mkpath(saveDir);

    if (!resumeLane) {
        // Guard: a reused workDir false-greens the gate — libtorrent's recheck
        // finds the picked file complete and torrentFinished fires with zero
        // bytes downloaded. Fresh lane demands a fresh workDir (review 2026-07-13).
        const bool staleFiles = !QDir(saveDir).entryList(QDir::Files | QDir::Dirs | QDir::NoDotAndDotDot).isEmpty();
        const bool staleBlobs = !QDir(cacheDir).entryList({QStringLiteral("*.fastresume")}, QDir::Files).isEmpty();
        if (staleFiles || staleBlobs) {
            std::printf("FAIL: workDir not fresh (files=%d blobs=%d) — fresh lane needs an empty workDir\n",
                        staleFiles, staleBlobs);
            return 1;
        }
    }

    TorrentEngine engine(cacheDir);
    engine.setGlobalSeedingRules(0.f, 1);   // download-and-stop: pause 1 s after seeding starts

    QTimer watchdog;
    watchdog.setSingleShot(true);
    QObject::connect(&watchdog, &QTimer::timeout, &app, [&app]() {
        std::printf("TIMEOUT — watchdog fired\n");
        app.exit(2);
    });

    if (resumeLane) {
        // ---- kill-and-restart lane: OFFLINE BY CONSTRUCTION — start() is never
        // called, so the born-asleep session never enables listeners/DHT/UPnP.
        // resumeDataDiskState is pure file I/O; addFromResume adds paused.
        // Synchronous, no event loop, no watchdog. (Codex review 2026-07-13: the
        // old unconditional start() made this lane network-live.)
        // Every call below either returns or the engine dtor cleans up (verdict
        // cannot hang on a timer that can't fire).
        const QStringList blobs = QDir(cacheDir).entryList({QStringLiteral("*.fastresume")}, QDir::Files);
        if (blobs.isEmpty()) { std::printf("FAIL: no .fastresume in %s\n", qPrintable(cacheDir)); return 1; }
        const QString resumePath = cacheDir + QLatin1Char('/') + blobs.first();
        const auto st = engine.resumeDataDiskState(resumePath, saveDir);
        if (!st.parsed || !st.hadProgress || !st.anyFilePresent) {
            std::printf("FAIL: resume state parsed=%d hadProgress=%d anyFilePresent=%d\n",
                        st.parsed, st.hadProgress, st.anyFilePresent);
            return 1;
        }
        const QString hash = engine.addFromResume(resumePath, saveDir, /*paused=*/true);
        if (hash.isEmpty()) { std::printf("FAIL: addFromResume returned empty hash\n"); return 1; }
        std::printf("PASS resume: parsed + progress intact + files on disk + re-added %s\n",
                    qPrintable(hash));
        engine.stop();
        return 0;
    }

    // ---- fresh lane: live network ----
    engine.start();  // fresh lane only: bring the dormant session live (listeners + DHT) — the resume lane never does this
    watchdog.start(240000);  // metadata over DHT measured at 93-245 s in TB2
    QString ourHash;
    bool finished = false;

    QObject::connect(&engine, &TorrentEngine::torrentAddFailed, &app,
        [&app](const QString&, const QString& err) {
            std::printf("FAIL: add failed: %s\n", qPrintable(err));
            app.exit(1);
        });

    QObject::connect(&engine, &TorrentEngine::torrentError, &app,
        [&](const QString& infoHash, const QString& message) {
            if (infoHash != ourHash) return;
            std::printf("FAIL: torrent error: %s\n", qPrintable(message));
            app.exit(1);
        });

    QObject::connect(&engine, &TorrentEngine::metadataReady, &app,
        [&](const QString& infoHash, const QString& name, qint64, const QJsonArray& files) {
            if (infoHash != ourHash) return;
            std::printf("metadata: %s (%d files)\n", qPrintable(name), int(files.size()));
            // per-file pick: keep ONLY the smallest nonzero file (proves the
            // Phase-2/3 mechanism — one book out of a 5-book pack, one volume
            // out of a nyaa pack)
            int pickIdx = -1; qint64 pickSize = -1;
            for (const auto& v : files) {
                const auto o = v.toObject();
                const qint64 sz = qint64(o.value(QStringLiteral("size")).toDouble());
                if (sz > 0 && (pickSize < 0 || sz < pickSize)) {
                    pickSize = sz;
                    pickIdx = o.value(QStringLiteral("index")).toInt();
                }
            }
            if (pickIdx < 0) { std::printf("FAIL: no files in metadata\n"); app.exit(1); return; }
            QVector<int> prio(int(files.size()), 0);  // 0 = skip
            prio[pickIdx] = 4;                        // libtorrent default priority
            engine.setFilePriorities(infoHash, prio);
            engine.startTorrent(infoHash, {});
            watchdog.start(120000);  // download phase
            std::printf("picked file %d (%lld bytes), all others skipped\n",
                        pickIdx, static_cast<long long>(pickSize));
        });

    QObject::connect(&engine, &TorrentEngine::torrentFinished, &app,
        [&](const QString& infoHash) {
            if (infoHash != ourHash) return;
            finished = true;
            watchdog.start(60000);  // blob wait — auto-save tick is 30 s
            std::printf("finished: %s — waiting for resume blob\n", qPrintable(infoHash));
        });

    QObject::connect(&engine, &TorrentEngine::resumeDataAvailable, &app,
        [&](const QString& infoHash, const QByteArray& blob) {
            if (infoHash != ourHash) return;
            if (!finished) return;  // only persist the post-completion blob
            const QString path = cacheDir + QLatin1Char('/') + infoHash
                                 + QStringLiteral(".fastresume");
            QFile f(path);
            if (!f.open(QIODevice::WriteOnly)) {
                std::printf("FAIL: cannot write %s\n", qPrintable(path));
                app.exit(1);
                return;
            }
            const qint64 written = f.write(blob);
            f.close();
            if (written != blob.size()) {
                std::printf("FAIL: short resume write (%lld of %lld bytes)\n",
                            static_cast<long long>(written),
                            static_cast<long long>(blob.size()));
                app.exit(1);
                return;
            }
            std::printf("PASS fresh: downloaded picked file + resume blob at %s\n",
                        qPrintable(path));
            app.exit(0);
        });

    ourHash = engine.addMagnet(magnet, saveDir, TorrentStartMode::MetadataOnly);
    if (ourHash.isEmpty()) { std::printf("FAIL: addMagnet returned empty hash\n"); return 1; }
    std::printf("added %s — waiting on swarm...\n", qPrintable(ourHash));

    const int code = app.exec();
    engine.stop();
    return code;
}
