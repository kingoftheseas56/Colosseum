// vault_launch_router_harness — Slice 7. Drives LocalLaunch (the launch router)
// and VaultPageStore (the comic-reader adapter) over real fixtures, proving:
//   1. a valid CBZ routes to comic + accepted + carries a vault id;
//   2. a corrupt CBZ is REJECTED as corrupt with NO vault id (no session);
//   3. a valid MP4 routes to video + accepted (real admission probe);
//   4. non-video bytes named .mp4 are REJECTED no-decoder;
//   5. an epub routes to book + accepted (Reader 2 validates at open);
//   6. a .png is unknown + unsupported;
//   7. a missing file is not-found;
//   8. VaultPageStore returns the reader's [{index,archive,entry,group}]
//      descriptors in natural reading order.
//
// House contract: prints VAULT_LAUNCH_ROUTER_OK on success; "FAIL: <msg>" per
// failure + exit(1). Links real libmpv (video validation) + CbzArchive; headless.

#include "engine/LocalLaunch.h"
#include "engine/CbzArchive.h"
#include "engine/VaultPageStore.h"

#include <QCoreApplication>
#include <QDir>
#include <QEventLoop>
#include <QFile>
#include <QString>
#include <QTemporaryDir>
#include <QUrl>
#include <QTimer>
#include <QVariantMap>

#include <cstdio>
#include <cstdlib>

namespace {
int g_fails = 0;
void check(bool ok, const char* msg)
{
    if (!ok) {
        std::fprintf(stderr, "FAIL: %s\n", msg);
        ++g_fails;
    }
}

bool replaceFile(const QString& source, const QString& target)
{
    QFile::remove(target);
    return QFile::copy(source, target);
}
} // namespace

int main(int argc, char** argv)
{
    QCoreApplication app(argc, argv);
    const QString tk = QStringLiteral(TANKOBAN_FIXTURES_DIR);
    const QString vx = QStringLiteral(VAULT_FIXTURES_DIR);

    using Family = LocalLaunch::Family;
    using Reject = LocalLaunch::Reject;

    const auto comic = LocalLaunch::route(tk + QStringLiteral("/tiny-volume.cbz"));
    check(comic.family == Family::Comic && comic.accepted, "CBZ must route comic + accepted");
    check(comic.vaultId.startsWith(QStringLiteral("vault:")), "accepted comic must carry a vault id");

    QTemporaryDir looseChapter;
    const auto chapter = looseChapter.filePath(QStringLiteral("Dragon Ball/Chapter 1"));
    check(looseChapter.isValid() && QDir().mkpath(chapter), "must create a numbered chapter folder");
    for (const auto& name : {QStringLiteral("page10.png"), QStringLiteral("page2.png")}) {
        QFile file(QDir(chapter).filePath(name));
        check(file.open(QIODevice::WriteOnly)
              && file.write(QByteArray::fromBase64("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aZ1sAAAAASUVORK5CYII=")) > 0,
              "must write the PNG chapter fixture");
    }
    const auto looseRoute = LocalLaunch::route(chapter);
    check(looseRoute.family == Family::Comic && looseRoute.accepted
          && looseRoute.vaultId.startsWith(QStringLiteral("vault:")),
          "numbered image chapter folder must open through the local comic route");
    const auto loosePages = VaultPageStore().localPages(chapter);
    check(loosePages.size() == 2
          && loosePages.first().toMap().value(QStringLiteral("entry")).toString() == QLatin1String("page2.png")
          && loosePages.last().toMap().value(QStringLiteral("entry")).toString() == QLatin1String("page10.png"),
          "comic reader must receive original folder pages in natural order");
    check(MangaTankoban::ComicArchive::readEntry(chapter, QStringLiteral("page2.png"))
              .startsWith(QByteArray::fromHex("89504e470d0a1a0a")),
          "comic reader must be able to load the original page bytes");

    const auto corrupt = LocalLaunch::route(vx + QStringLiteral("/corrupt/bad.cbz"));
    check(corrupt.family == Family::Comic && !corrupt.accepted && corrupt.reject == Reject::Corrupt,
          "corrupt CBZ must be REJECTED as corrupt");
    check(corrupt.vaultId.isEmpty(), "rejected file must carry NO vault id (no session)");

    // Extension alone must not turn malformed CBR data into a reader session.
    QTemporaryDir unsupportedComicDir;
    check(unsupportedComicDir.isValid(), "CBR temporary directory must be valid");
    if (unsupportedComicDir.isValid()) {
        const QString cbrPath = unsupportedComicDir.filePath(QStringLiteral("sample.cbr"));
        QFile cbr(cbrPath);
        check(cbr.open(QIODevice::WriteOnly | QIODevice::Truncate), "must create CBR fixture");
        if (cbr.isOpen()) {
            cbr.write("rar-looking-but-unreadable");
            cbr.close();
        }
        const auto cbrRoute = LocalLaunch::route(cbrPath);
        check(cbrRoute.family == Family::Comic && !cbrRoute.accepted
                  && cbrRoute.reject == Reject::Corrupt && !cbrRoute.detail.isEmpty(),
              "malformed CBR must report an unreadable archive and fail closed");
        check(cbrRoute.vaultId.isEmpty(), "unreadable CBR must create NO vault session");
    }
    const QString syntheticRar = vx + QStringLiteral("/media/rar-pages.cbr");
    const auto rarRoute = LocalLaunch::route(syntheticRar);
    if (rarRoute.reject != Reject::Unsupported) {
        check(rarRoute.family == Family::Comic && rarRoute.accepted && !rarRoute.vaultId.isEmpty(),
              "readable RAR comic must use the normal local comic route");
        const auto rarPages = VaultPageStore().localPages(syntheticRar);
        check(rarPages.size() == 5, "RAR local page store must retain each listed page");
        check(!rarPages.isEmpty() && rarPages.first().toMap().value(QStringLiteral("entry")).toString() == QLatin1String("01.png"),
              "RAR page order must be natural and deterministic");
    }

    const QString qualificationRar = qEnvironmentVariable("COLOSSEUM_VAULT_TEST_CBR");
    if (!qualificationRar.isEmpty()) {
        const auto realRoute = LocalLaunch::route(qualificationRar);
        check(realRoute.family == Family::Comic && realRoute.accepted && !realRoute.vaultId.isEmpty(),
              "read-only CBR qualification file must route through Vault");
        check(VaultPageStore().localPages(qualificationRar).size() >= 2,
              "read-only CBR qualification file must expose a second page to the reader");
    }

    const auto video = LocalLaunch::route(vx + QStringLiteral("/media/tiny.mp4"));
    check(video.family == Family::Video && video.accepted, "valid MP4 must route video + accepted");

    const auto notVideo = LocalLaunch::route(vx + QStringLiteral("/media/not-a-video.mp4"));
    check(notVideo.family == Family::Video && !notVideo.accepted && notVideo.reject == Reject::NoDecoder,
          "non-video .mp4 must be REJECTED no-decoder");

    const auto book = LocalLaunch::route(vx + QStringLiteral("/mixed-root/Dune/Dune.epub"));
    check(book.family == Family::Book && book.accepted, "epub must route book + accepted");

    QTemporaryDir audioDir;
    check(audioDir.isValid(), "audio temporary directory must be valid");
    if (audioDir.isValid()) {
        const QString path = audioDir.filePath(QStringLiteral("Track #1.mp3"));
        QFile audio(path);
        check(audio.open(QIODevice::WriteOnly), "must create audio route fixture");
        audio.close();
        LocalLaunch launcher;
        const auto route = launcher.routeInfo(path);
        check(route.value(QStringLiteral("family")).toString() == QLatin1String("audio")
                  && route.value(QStringLiteral("accepted")).toBool(),
              "a local audio file may open via its platform audio handler without video admission");
        check(route.value(QStringLiteral("openUrl")).toUrl().toLocalFile() == path,
              "the platform handler URL must round-trip the original local path");
        check(route.value(QStringLiteral("vaultId")).toString().startsWith(QLatin1String("vault:")),
              "generic audio opens must preserve their Vault identity");
    }

    // Arc 14 D6: AZW3 is KF8 in a PalmDB container — the vendored Reader 2 engine's mobi.js
    // opens it by content (PalmDB magic), the exact same path as .mobi. It must route + accept,
    // matching the ground-truthed engine capability matrix (see LocalLaunch::validateBook()).
    QTemporaryDir azw3Dir;
    check(azw3Dir.isValid(), "AZW3 temporary directory must be valid");
    if (azw3Dir.isValid()) {
        const QString azw3Path = azw3Dir.filePath(QStringLiteral("sample.azw3"));
        QFile azw3(azw3Path);
        check(azw3.open(QIODevice::WriteOnly | QIODevice::Truncate), "must create AZW3 fixture");
        if (azw3.isOpen()) {
            azw3.write("kf8-looking-placeholder-bytes");
            azw3.close();
        }
        const auto azw3Route = LocalLaunch::route(azw3Path);
        check(azw3Route.family == Family::Book && azw3Route.accepted && azw3Route.reject == Reject::None,
              "AZW3 must route book + accepted (KF8-in-PalmDB renders via the same MOBI path)");
        check(!azw3Route.vaultId.isEmpty(), "accepted AZW3 must carry a vault id");
    }

    // Arc 14 D6: DJVU has no path anywhere in the vendored engine — not zip, not '%PDF-', fails
    // the MOBI PalmDB magic check, not FB2 by name/type — book.js's getView() throws "File type
    // not supported". Admission must fail closed, mirroring the CBR pattern above.
    QTemporaryDir djvuDir;
    check(djvuDir.isValid(), "DJVU temporary directory must be valid");
    if (djvuDir.isValid()) {
        const QString djvuPath = djvuDir.filePath(QStringLiteral("sample.djvu"));
        QFile djvu(djvuPath);
        check(djvu.open(QIODevice::WriteOnly | QIODevice::Truncate), "must create DJVU fixture");
        if (djvu.isOpen()) {
            djvu.write("AT&TFORM-not-actually-djvu-but-right-magic-prefix");
            djvu.close();
        }
        const auto djvuRoute = LocalLaunch::route(djvuPath);
        check(djvuRoute.family == Family::Book && !djvuRoute.accepted
                  && djvuRoute.reject == Reject::Unsupported,
              "DJVU must fail closed as unsupported — no engine path exists for it");
        check(djvuRoute.vaultId.isEmpty(), "unsupported DJVU must create NO vault session");
    }

    const auto unknown = LocalLaunch::route(vx + QStringLiteral("/media/thumb.png"));
    check(unknown.family == Family::Unknown && !unknown.accepted && unknown.reject == Reject::Unsupported,
          "png must be unknown + unsupported");

    const auto missing = LocalLaunch::route(vx + QStringLiteral("/does-not-exist.mp4"));
    check(missing.reject == Reject::NotFound, "missing file must be not-found");

    VaultPageStore store;
    const QVariantList pages = store.localPages(tk + QStringLiteral("/tiny-volume.cbz"));
    check(pages.size() == 3, "page store must list 3 pages");
    if (pages.size() == 3) {
        const QVariantMap p0 = pages.at(0).toMap();
        check(p0.value(QStringLiteral("index")).toInt() == 0, "page 0 index == 0");
        check(p0.value(QStringLiteral("archive")).toString().endsWith(QStringLiteral("tiny-volume.cbz")),
              "page 0 archive is the CBZ path");
        check(p0.value(QStringLiteral("entry")).toString() == QStringLiteral("001.png"),
              "page 0 entry is natural-first (001.png)");
        check(p0.value(QStringLiteral("group")).toInt() == 0, "page 0 group == 0");
    }

    // Self-heal boundary: LocalLaunch freshly re-probes the bytes at a path on every open — it holds
    // no durable verdict and no VaultIndex writer. Same path, invalid bytes first (reject), then the
    // bytes are replaced by a valid MP4 (accept). A stale open-time cache would fail the second route.
    QTemporaryDir selfHealDir;
    check(selfHealDir.isValid(), "self-heal temporary directory must be valid");

    if (selfHealDir.isValid()) {
        const QString candidate =
            selfHealDir.filePath(QStringLiteral("candidate.mp4"));

        check(replaceFile(vx + QStringLiteral("/media/not-a-video.mp4"), candidate),
              "must stage invalid candidate");

        const auto first = LocalLaunch::route(candidate);
        check(first.family == Family::Video && !first.accepted,
              "invalid candidate must be rejected on first open");

        check(replaceFile(vx + QStringLiteral("/media/tiny.mp4"), candidate),
              "must replace candidate with valid MP4");

        const auto second = LocalLaunch::route(candidate);
        check(second.family == Family::Video && second.accepted,
              "second open must freshly re-probe replacement bytes");
    }

    // Slice 20: multi-file opens keep the first immediate, stage the rest in order, and never
    // record a staged item as Recent until its own explicit open succeeds. A failed staged item
    // is removed without disturbing the remaining queue; a fresh LocalLaunch has no tray state.
    QTemporaryDir trayDir;
    check(trayDir.isValid(), "tray temporary directory must be valid");
    if (trayDir.isValid()) {
        LocalLaunch launch(trayDir.path());
        const QString firstPath = tk + QStringLiteral("/tiny-volume.cbz");
        const QString secondPath = vx + QStringLiteral("/mixed-root/Dune/Dune.epub");
        const QString failedPath = vx + QStringLiteral("/media/not-a-video.mp4");
        const QVariantMap firstOpen = launch.open({firstPath, secondPath, failedPath});
        check(firstOpen.value(QStringLiteral("accepted")).toBool(),
              "first multi-file selection must open immediately");
        check(launch.stagedCount() == 2, "two remaining files must be staged");
        const QVariantList staged = launch.nextToOpenItems();
        check(staged.size() == 2, "staged tray must expose two rows");
        if (staged.size() == 2) {
            check(staged.at(0).toMap().value(QStringLiteral("path")).toString() == secondPath,
                  "staged ordering must preserve selection order");
            check(staged.at(1).toMap().value(QStringLiteral("path")).toString() == failedPath,
                  "failed candidate must remain behind the valid candidate");
        }
        check(launch.recentItems().size() == 1,
              "staged files must not pollute Open Recent");
        const QVariantMap failedOpen = launch.openNextToOpen(1);
        check(!failedOpen.value(QStringLiteral("accepted")).toBool(),
              "opening a failed staged file must return its rejection");
        check(launch.stagedCount() == 1,
              "failed staged item must be removed without discarding the rest");
        const QVariantMap secondOpen = launch.openNextToOpen(0);
        check(secondOpen.value(QStringLiteral("accepted")).toBool(),
              "explicitly opening the remaining staged file must succeed");
        check(launch.stagedCount() == 0, "tray must be empty after explicit opens");
        check(launch.recentItems().size() == 2,
              "only explicitly opened files enter Open Recent");
        LocalLaunch restarted(trayDir.path());
        check(restarted.stagedCount() == 0, "tray state must disappear on restart");
    }

    // The expensive admission path is also reachable through the queued
    // production seam. Two back-to-back requests cancel the stale result;
    // only the newest route may be delivered.
    {
        LocalLaunch launch;
        int readyCount = 0;
        QVariantMap asyncResult;
        QEventLoop loop;
        QTimer timeout;
        timeout.setSingleShot(true);
        QObject::connect(&launch, &LocalLaunch::openReady, &app,
                         [&](const QVariantMap& result) {
            ++readyCount;
            asyncResult = result;
            loop.quit();
        });
        QObject::connect(&timeout, &QTimer::timeout, &loop, &QEventLoop::quit);
        const QString bookPath = vx + QStringLiteral("/mixed-root/Dune/Dune.epub");
        const QString missingPath = vx + QStringLiteral("/missing/second.epub");
        launch.openAsync({bookPath, missingPath});
        launch.openAsync({bookPath});
        timeout.start(10000);
        loop.exec();
        check(readyCount == 1, "only the newest queued local-open request may complete");
        check(asyncResult.value(QStringLiteral("accepted")).toBool()
                  && asyncResult.value(QStringLiteral("family")).toString() == QStringLiteral("book"),
              "queued local-open result preserves book routing semantics");
        check(launch.stagedCount() == 0,
              "a superseded multi-file request must not publish stale staged entries");

        int nextReadyCount = 0;
        QVariantMap nextResult;
        QObject::connect(&launch, &LocalLaunch::openNextToOpenReady, &app,
                         [&](const QVariantMap& result) {
            ++nextReadyCount;
            nextResult = result;
            loop.quit();
        });
        launch.openAsync({bookPath, missingPath});
        timeout.start(10000);
        loop.exec();
        check(launch.stagedCount() == 1
                  && launch.nextToOpenItems().first().toMap().value(QStringLiteral("path"))
                         == missingPath,
              "queued local-open preserves input order in the staged tray");
        launch.openNextToOpenAsync(0);
        launch.removeNextToOpen(0);
        timeout.start(1000);
        loop.exec();
        check(nextReadyCount == 0 && launch.stagedCount() == 0,
              "removing a selected staged entry cancels its pending validation");
        launch.openAsync({bookPath, missingPath});
        timeout.start(10000);
        loop.exec();
        launch.openNextToOpenAsync(0);
        launch.openAsync({bookPath});
        timeout.start(10000);
        loop.exec();
        check(launch.stagedCount() == 1
                  && launch.nextToOpenItems().first().toMap().value(QStringLiteral("path"))
                         == missingPath,
              "a superseded staged-open request must retain its tray entry");
        launch.openNextToOpenAsync(0);
        timeout.start(10000);
        loop.exec();
        check(nextReadyCount == 1 && !nextResult.value(QStringLiteral("accepted")).toBool()
                  && launch.stagedCount() == 0,
              "queued staged recheck emits its rejection and removes the selected entry");

        int routeInfoReadyCount = 0;
        QVariantMap routeInfoResult;
        QObject::connect(&launch, &LocalLaunch::routeInfoReady, &app,
                         [&](const QVariantMap& result) {
            ++routeInfoReadyCount;
            routeInfoResult = result;
            loop.quit();
        });
        launch.routeInfoAsync(bookPath);
        timeout.start(10000);
        loop.exec();
        check(routeInfoReadyCount == 1
                  && routeInfoResult.value(QStringLiteral("accepted")).toBool()
                  && routeInfoResult.value(QStringLiteral("family")).toString()
                         == QStringLiteral("book"),
              "queued route-info recheck preserves identity-ceremony routing semantics");
    }

    if (g_fails == 0) {
        std::printf("VAULT_LAUNCH_ROUTER_OK\n");
        return 0;
    }
    std::fprintf(stderr, "VAULT_LAUNCH_ROUTER FAILED (%d checks)\n", g_fails);
    return 1;
}
