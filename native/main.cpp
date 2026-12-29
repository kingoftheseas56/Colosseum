// Colosseum native launcher. Normal launches require the live qml/ tree to match the
// fingerprint emitted by the native build; explicit dev QML overrides remain opt-in.

#include "feedback/FeedbackRequestService.h"
#include "stream/SmartPlayBridge.h"

#include <QDir>
#include <QDesktopServices>
#include <QGuiApplication>
#include <QHash>
#include <QHostAddress>
#include <QIcon>
#include <QImageReader>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QNetworkDiskCache>
#include <QNetworkProxy>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QMetaObject>
#include <QPointer>
#include <QQmlApplicationEngine>
#include <QQmlNetworkAccessManagerFactory>
#if !defined(Q_OS_ANDROID)
#include <QtWebEngineQuick/QtWebEngineQuick>
#endif
#include <QQmlContext>
#include <QRegularExpression>
#include <QTcpServer>
#include <QTcpSocket>
#include <QQuickItem>
#include <QQuickWindow>
#include <QScreen>
#include <qqml.h>
#include <QStandardPaths>
#include <QString>
#include <QStringList>
#include <QUrl>
#include <QDebug>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QFileSystemWatcher>
#ifdef COLOSSEUM_ANDROID_QML_HOT_RELOAD
#include <QQmlComponent>
#include <QSaveFile>
#endif
#include <QThread>
#include <QTimer>

#ifdef Q_OS_WIN
#include "devtools/DockScreenshot.h"
#include "devtools/DockVideoRecorder.h"
#endif

#include <cstdio>
#include <cstring>
#include <memory>
#include <functional>

#include "ClipboardHelper.h"
#include "MangaEngine.h"
#include "ProgressStore.h"
#include "homeserver/HomeServerProgressOwner.h"
#include "CollectionStore.h"
#include "SearchHistoryStore.h"
#include "SessionStore.h"
#include "AudioPairingStore.h"
#ifdef COLOSSEUM_CAVAALIGN
#include "alignment/LiveNarration.h"
void installPlutoPaper(QQmlEngine &);
#endif
#include "account/AccountRuntime.h"
#include "account/ActivityPlaybackTracker.h"
#include "account/RatingsReviewsController.h"
#include "account/RatingsReviewsDelivery.h"
#include "account/ProfilePreferencesStore.h"
#include "homeserver/HomeServerService.h"
#include "update/InstalledChronicle.h"
#include "update/UpdateCache.h"
#include "update/UpdateDownload.h"
#ifdef Q_OS_WIN
#include "update/UpdateInstallBridge.h"
#endif
#include "update/UpdateReleaseClient.h"
#include "update/UpdateService.h"
#include "update/UpdateTrust.h"
#include "update/UpdateUserAgent.h"
#include "bootstrap/ApplicationShutdown.h"
#include "work/BackgroundActivityRegistry.h"
#include "work/BackgroundWorkCoordinator.h"
#include "work/ForegroundPriorityGovernor.h"
#include "platform/BackgroundDownloadBridge.h"
#include "platform/PlatformRuntime.h"
#include "third_party/miniz/miniz.h"  // gunzip for the Jikan Accept-Encoding workaround
#include "engine/MangaDownloader.h"
#include "devtools/LanistaServer.h"
#include "engine/BookDownloader.h"
#include "engine/AudiobookDownloader.h"
#include "engine/AudiobookRecordingMatch.h"
#ifndef COLOSSEUM_ANDROID_NUVIO_BACKEND
#include "engine/AudiobookStream.h"
#include "engine/BookStream.h"
#endif
#if defined(Q_OS_ANDROID) || defined(Q_OS_WIN)
#include "engine/AudiobookTorrentTransport.h"
#endif
#include "engine/ComicDownloader.h"
#include "engine/TankoyomiComics.h"
#include "engine/CatalogVaultClient.h"
#include "engine/SourceContentStore.h"
#include "engine/UniverseArtworkImageProvider.h"
#include "engine/ComicsCatalog.h"
#include "engine/MalCatalog.h"
#include "engine/TankobanCatalog.h"
#include "engine/ImdbCatalog.h"
#include "engine/AudiobookCatalog.h"
#include "engine/BiblioCatalog.h"
#include "engine/ColosseumTitleIdentityRegistry.h"
#include "engine/RatingsReviewsProviderReadProjection.h"
#include "engine/LocalDownloads.h"
#include "engine/DownloadPanel.h"
#include "engine/DownloadBandwidth.h"
#include "engine/DownloadLocation.h"
#include "engine/DownloadMediaPaths.h"
#include "engine/DownloadMoveController.h"
#include "engine/VaultBookStateMigrator.h"
#include "reader/BookStores.h"
#include "engine/AppLog.h"
#include "bootstrap/AppDataMigration.h"
#include "bootstrap/InstanceLock.h"
#include "bootstrap/StartupLayout.h"
#include "bootstrap/QmlModuleGuards.h"
#include "engine/ExtensionsStore.h"
#ifdef COLOSSEUM_NUVIO_PLUGINS
#include "nuvio/NuvioNetwork.h"
#include "nuvio/NuvioRepositoryStore.h"
#include "nuvio/NuvioSourceResolver.h"
#ifdef COLOSSEUM_NUVIO_ANDROID_PROOF
#include "nuvio/AndroidProof.h"
#endif
#endif
#include "engine/MangaTankobanService.h"
#ifdef COLOSSEUM_CINEMATIC
#include "engine/MangaVolumeStream.h"
#endif
#include "engine/LocalLaunch.h"
#include "engine/VaultPageStore.h"
#include "comicreader/ComicReaderPdf.h"
#include "engine/VaultIndex.h"
#include "engine/VaultConfig.h"
#include "engine/VaultIdentity.h"
#include "engine/VaultKit.h"
#include "engine/VaultScanner.h"
#include "engine/VaultLibrary.h"
#include "engine/VaultIdentifier.h"
#include "engine/VaultDownloadsRoot.h"
#include "engine/VaultEnricher.h"
#include "engine/VaultForensics.h"
#include "engine/VaultThumbnailer.h"
#if defined(COLOSSEUM_HAVE_DLNA)
#include "dlna/DlnaLibrary.h"
#include "dlna/DlnaServer.h"
#endif
#include "net/LoopbackPinProxy.h"
#include "net/Ipv4PinStore.h"
#include "net/PinProxyFactory.h"
#include "net/CachingNam.h"
#include "net/CoverDelivery.h"
#include "net/PosterScoreboard.h"
#include "net/PosterTimingProbe.h"
#include "FrameTimingProbe.h"
#include "net/BiblioImageDiag.h"
#include <QNetworkProxyFactory>
#include <QSet>
#include <QtConcurrent>
#include <QFutureWatcher>
#include <algorithm>
#include <memory>
#include "anime/AnimeOrderService.h"
#include "reader2/Reader2Bridge.h"
#include "comicreader/ComicReaderCore.h"
#include <QTemporaryDir>
#ifdef COLOSSEUM_CINEMATIC
#include "comicreader/CinematicReader.h"
#endif
#include "comicreader/ComicReaderProvider.h"
#include "engine/ComicCoverProvider.h"
#include "engine/VaultBookCoverProvider.h"
#include "engine/VaultShelfEnrichment.h"
#include "player/caststore.h"
#include "player/subsync/ReferenceSync.h"
#include "player/downloadstore.h"
#include "player/livestore.h"
#if defined(Q_OS_ANDROID)
#include "platform/android/AndroidBootstrap.h"
#else
#include "player/mpvitem.h"
#include "player/scene/SceneCoordinator.h"
#include "player/seekthumbnailer.h"
#include "player/windowmodestore.h"
#endif
#include "player/powerstore.h"
#include "player/roomstore.h"
#include "watchparty/WatchPartyPlayerSync.h"
#include "watchparty/WatchPartySource.h"
#include "watchparty/WatchPartyServiceEndpoint.h"
#include "watchparty/WatchPartyUiController.h"
#include "player/streamserver.h"
#include "torrent/TankorentSearchService.h"
#include "torrent/TankorentSite.h"
#include "torrent/TankorentSiteSync.h"
#include "torrent/TankorentSiteBridge.h"
#include "vinyl/VinylTorrentProvider.h"
#include "vinyl/VinylAlbumTorrents.h"
#include "torrent/BookTorrentDownloader.h"
#include "torrent/BookTorrents.h"
#include "torrent/AudiobookTorrents.h"
#include "torrent/engine/TorrentEngine.h"
// NOT Player-2 stuff: the stall probe is the app's own QGuiApplication subclass, used
// unconditionally in main(). It sat inside the COLOSSEUM_PLAYER2 block below for weeks and
// compiled only because P2 was always linked — the first stock (P2-off) build broke on it.
#include "ScrollProbe.h"     // diagnostic wheel-input probe (env-gated; see header)
#if !defined(Q_OS_ANDROID)
#include "feria/PorticoComposition.h"
#include "feria/FeriaBrowserPolicy.h"
#include "feria/FeriaBrowserRuntime.h"
#include "feria/FeriaAccountStore.h"
#endif
#ifdef Q_OS_ANDROID
#include "platform/android/AndroidVinylResolver.h"
#endif
#include "vinyl/VinylProvider.h"
#include "vinyl/VinylResolverAddon.h"
#include "vinyl/VinylCatalogueSource.h"
#include "vinyl/VinylLocalSource.h"
#include "vinyl/VinylBackendSession.h"
#include "vinyl/VinylLyricsService.h"
#include "vinyl/VinylGeniusService.h"
#include "vinyl/VinylRecommendationService.h"
#include "vinyl/VinylAvailability.h"
#if !defined(Q_OS_ANDROID)
#include "feria/FeriaAvailability.h"
#if defined(COLOSSEUM_ENABLE_COLLECTIONS_TEST_FIXTURES) && !defined(Q_OS_ANDROID)
#include "devtools/CollectionsTestProfileController.h"
#include "NamedCollectionsStore.h"
#endif
#if defined(COLOSSEUM_ENABLE_VINYL_TEST_FIXTURES) && !defined(Q_OS_ANDROID)
#include "devtools/VinylTestProfileController.h"
#include "account/ActivityStore.h"
#endif
#endif
#include "GuiStallProbe.h"   // diagnostic GUI-thread stall probe (env-gated; see header)
#include "devtools/RuntimeCaptureObserver.h"
// Player 2 LAST on purpose: its D3D11 headers drag in <windows.h>, and anything that pulls in the
// old WinSock.h before boost/asio (libtorrent, above) wants winsock2.h fails the build outright.
#ifdef COLOSSEUM_PLAYER2
#include "player2/Player2Backend.h"
#include "player2/video/Player2VideoItem.h"
#endif

// Package 1 has no production Ratings/Reviews writer.  This adapter exists
// only in the separately compiled, exact-tagged assembled-app fixture.
#ifdef COLOSSEUM_RATINGS_REVIEWS_TESTING
class RatingsReviewsTaggedFixtureAdapter final : public RatingsReviewsDeliveryAdapter
{
public:
    explicit RatingsReviewsTaggedFixtureAdapter(bool unknownFirstSend = false)
        : m_unknownFirstSend(unknownFirstSend) {}

    Result send(const RatingsReviewsDeliveryOperation &) override
    {
        ++m_sendCount;
        if (m_unknownFirstSend && m_sendCount == 1) {
            return {SendOutcome::UnknownAfterDispatch,
                    QStringLiteral("fixture_unknown"), {}, {}, std::nullopt};
        }
        return {SendOutcome::Success,
                QStringLiteral("fixture_ok"), {}, {}, std::nullopt};
    }

    ReconcileOutcome reconcile(const RatingsReviewsDeliveryOperation &) override
    {
        return ReconcileOutcome::MatchesIntendedState;
    }

private:
    bool m_unknownFirstSend = false;
    int m_sendCount = 0;
};
#endif

// Desktop watches local saves. Android QA waits for the ADB launcher to publish
// a completed batch of edits in the app's private runtime directory.
class QmlReloader : public QObject {
public:
    QmlReloader(QQmlApplicationEngine *engine, const QString &qmlPath, QObject *parent = nullptr)
        : QObject(parent), m_engine(engine) {
        m_qmlPath = QFileInfo(qmlPath).absoluteFilePath();
        m_watchDir = QFileInfo(m_qmlPath).absolutePath();

        m_debounce.setSingleShot(true);
        m_debounce.setInterval(150);  // coalesce an editor's save-burst into one reload
        QObject::connect(&m_debounce, &QTimer::timeout, this, [this] { reload(); });
        QObject::connect(&m_watcher, &QFileSystemWatcher::fileChanged, this,
                         [this](const QString &) { m_debounce.start(); });
        QObject::connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this,
                         [this](const QString &) { rescan(); m_debounce.start(); });
        rescan();
        qInfo("[dev] live-reload watching %s", qUtf8Printable(m_watchDir));
    }

#ifdef COLOSSEUM_ANDROID_QML_HOT_RELOAD
    QmlReloader(QQmlApplicationEngine *engine, const QString &qmlPath, const QString &stampPath,
                std::function<void(QObject *)> attachRoot, QObject *parent)
        : QObject(parent), m_engine(engine), m_qmlPath(qmlPath)
    {
        m_debounce.setInterval(200);
        connect(&m_debounce, &QTimer::timeout, this, [this, stampPath, attachRoot] {
            QFile stamp(stampPath);
            if (!stamp.open(QIODevice::ReadOnly))
                return;
            const QByteArray revision = stamp.read(64).trimmed();
            if (revision.isEmpty() || revision == m_revision)
                return;
            m_revision = revision;
            reloadAndroid(attachRoot);
        });
        m_debounce.start();
    }
#endif

private:
#ifdef COLOSSEUM_ANDROID_QML_HOT_RELOAD
    void reloadAndroid(const std::function<void(QObject *)> &attachRoot)
    {
        QObject *oldRoot = m_engine->rootObjects().value(0);
        QVariant world;
        if (oldRoot)
            QMetaObject::invokeMethod(oldRoot, "runtimeWorld", Q_RETURN_ARG(QVariant, world));

        const QString loaderName = QStringLiteral("worldLoader_") + world.toString();
        const auto worldItem = [loaderName](QObject *root) -> QObject * {
            auto *stack = root ? root->findChild<QQuickItem *>(QStringLiteral("shellWorldStack")) : nullptr;
            if (stack) {
                // Repeater delegates belong to the visual tree of its parent.
                for (QQuickItem *loader : stack->childItems()) {
                    if (loader->objectName() == loaderName)
                        return loader->property("item").value<QObject *>();
                }
            }
            return nullptr;
        };
        const auto *oldWorld = worldItem(oldRoot);
        const QVariant tab = oldWorld ? oldWorld->property("activeTab") : QVariant();

        m_engine->clearComponentCache();
        const QUrl url = QUrl::fromLocalFile(m_qmlPath);
        QQmlComponent candidate(m_engine, url);
        if (!candidate.isReady()) {
            qWarning() << "[qml-qa] rejected" << m_revision << candidate.errors();
            return;
        }
        // A component cache reset alone leaves QML singletons such as Theme alive.
        // Validate first so a syntax error leaves the old window's instances intact.
        m_engine->clearSingletons();
        m_engine->load(url);
        QObject *newRoot = m_engine->rootObjects().value(1);
        if (!newRoot) {
            qWarning("[qml-qa] rejected %s, keeping current window", m_revision.constData());
            return;
        }

        // Startup prefetch can take seconds. The current process already has its
        // artwork cache and catalogues, so finish the splash before restoring navigation.
        if (auto *splash = newRoot->findChild<QQuickItem *>(QStringLiteral("bootSplash"))) {
            splash->setProperty("skipWarmup", true);
            QMetaObject::invokeMethod(splash, "complete");
            splash->setVisible(false);
        }
        if (world.isValid())
            QMetaObject::invokeMethod(newRoot, "openWorld", Q_ARG(QVariant, world),
                                      Q_ARG(QVariant, QVariant()));
        if (tab.isValid()) {
            // World loaders incubate asynchronously, so the replacement's tab
            // is addressable only once the world item has been created.
            auto *restoreTab = new QTimer(newRoot);
            connect(restoreTab, &QTimer::timeout, newRoot,
                    [restoreTab, newRoot, worldItem, tab, attempts = 0]() mutable {
                if (auto *item = worldItem(newRoot)) {
                    item->setProperty("activeTab", tab);
                    restoreTab->deleteLater();
                } else if (++attempts >= 125) {
                    restoreTab->deleteLater();
                }
            });
            restoreTab->start(16);
        }

        attachRoot(newRoot);
        if (oldRoot)
            delete oldRoot;
        qInfo("[qml-qa] loaded %s", m_revision.constData());
        if (auto *window = qobject_cast<QQuickWindow *>(newRoot)) {
            connect(window, &QQuickWindow::frameSwapped, window, [revision = m_revision] {
                qInfo("[qml-qa] rendered %s", revision.constData());
            }, Qt::SingleShotConnection);
        }
    }
    QByteArray m_revision;
#endif

    // (Re)watch every .qml/.js under the tree. Many editors save via temp-file +
    // rename, which silently drops that file's watch — so we re-add on every pass.
    void rescan() {
        QStringList found;
        QDirIterator it(m_watchDir, {QStringLiteral("*.qml"), QStringLiteral("*.js")},
                        QDir::Files, QDirIterator::Subdirectories);
        while (it.hasNext()) found << it.next();
        const QStringList watched = m_watcher.files();
        QStringList toAdd;
        for (const QString &p : found)
            if (!watched.contains(p)) toAdd << p;
        if (!toAdd.isEmpty()) m_watcher.addPaths(toAdd);
        if (!m_watcher.directories().contains(m_watchDir)) m_watcher.addPath(m_watchDir);
    }

    void reload() {
        rescan();  // re-arm any watches dropped by atomic saves
        const QList<QObject *> oldRoots = m_engine->rootObjects();
        m_engine->clearComponentCache();
        // A window drives the engine's async loading only if no other window does. Release the
        // outgoing one first, or its deletion leaves every async Loader stuck in the new window.
        m_engine->setIncubationController(nullptr);
        m_engine->load(QUrl::fromLocalFile(m_qmlPath));
        for (QObject *o : oldRoots) o->deleteLater();  // drop the previous window
        qInfo("[dev] reloaded");
    }

    QQmlApplicationEngine *m_engine;
    QString m_qmlPath;
    QString m_watchDir;
    QFileSystemWatcher m_watcher;
    QTimer m_debounce;
};

int main(int argc, char *argv[]) {
    const QString vinylFixtureTag = qEnvironmentVariable("COLOSSEUM_APPDATA_TAG");
    const bool vinylV1OfflineBoot =
        qEnvironmentVariable("COLOSSEUM_VINYL_TEST_FIXTURES") == QLatin1String("1")
        && vinylFixtureTag.startsWith(QLatin1String("vinylv1"));
    if (vinylV1OfflineBoot) {
#if defined(COLOSSEUM_ENABLE_VINYL_TEST_FIXTURES) && defined(Q_OS_WIN)
        const QRegularExpression tagPattern(
            QStringLiteral(R"(\Avinylv1(?:-[a-z0-9][a-z0-9_-]{0,47})?\z)"));
        const QRegularExpression pipePattern(
            QStringLiteral(R"(\AColosseumLanista-[0-9]{8}-[0-9]{6}-[a-f0-9]{8}\z)"));
        if (!tagPattern.match(vinylFixtureTag).hasMatch()
            || !pipePattern.match(qEnvironmentVariable("COLOSSEUM_LANISTA_PIPE")).hasMatch()
            || qEnvironmentVariable("COLOSSEUM_LANISTA_DRIVE") != QLatin1String("1")) {
            qCritical("Vinyl V1 offline boot requires a valid fixture tag and Lanista drive session.");
            return 2;
        }
#else
        qCritical("Vinyl V1 offline boot requires a Windows Vinyl fixture build.");
        return 2;
#endif
    }
    if (argc == 2 && std::strcmp(argv[1], "--version") == 0) {
        std::printf("Colosseum %s\n", COLOSSEUM_VERSION);
        return 0;
    }
    // mpvqt renders through OpenGL, so the whole Quick scene must use the OpenGL RHI
    // backend (set process-wide, before the QGuiApplication). Proven 2026-06-27 that
    // Colosseum's frosted glass survives this — the player path's one prerequisite.
    // WebEngine also uses OpenGL: share contexts + init it
    // before the QGuiApplication, alongside the RHI pick. All three must precede app.
    // Player 2 draws through D3D11 texture sharing and REFUSES to initialise on any other RHI, while
    // mpvqt and WebEngine require OpenGL. Qt picks the RHI once per PROCESS, before QGuiApplication -
    // so the two video backends can never coexist in one running app, and the backend choice is a
    // BOOT choice, not a runtime one. Env var (not the ini) because this must be decided before any
    // Qt object exists. Default stays OpenGL: a normal launch is unchanged.
    // TASK 18 - THE DEFAULT FLIP (Hemanth's explicit go, 2026-07-26: "let's do it"). Player 2 is now
    // the default engine when it is compiled in, and mpv is the ESCAPE HATCH rather than the default.
    // He keeps a one-click way back: COLOSSEUM_PLAYER1=1 boots the old player, and there is a Desktop
    // launcher for it. This is deliberately still a BOOT choice both ways - the RHI is process-wide,
    // so it can never be a switch inside the running app.
    //
    // COLOSSEUM_PLAYER2 is still honoured as an explicit opt-IN so every existing launcher, probe and
    // gate keeps working unchanged; it simply is no longer required.
    // DEFAULT REVERTED to mpv, 2026-07-26 late evening - the Task 18 flip was PREMATURE and this is
    // the honest walk-back, on the day's own evidence: his first evenings on the flipped default hit
    // dead hotkeys (the rebuilt chrome never carried production's focus wiring), silent progress
    // tracking, a bare pause banner and seek-time frame drops. The ENGINE measured well all along;
    // the integration shell around it is what is not finished. So his daily driver goes back to the
    // player that is COMPLETE, and Player 2 stays fully built one launcher away (COLOSSEUM_PLAYER2=1,
    // the same opt-in it always honoured) while the shell is ported - not patched - to parity.
    // Re-flipping the default is Task 18 again, and it happens when HE cannot tell the two apart in
    // an evening of use - not when a ledger says so.
    QCoreApplication::setAttribute(Qt::AA_ShareOpenGLContexts);
#ifdef COLOSSEUM_PLAYER2
    const bool forcePlayer1 = qEnvironmentVariableIsSet("COLOSSEUM_PLAYER1")
                              || qEnvironmentVariableIsSet("COLOSSEUM_MPV");
    const bool bootPlayer2 = qEnvironmentVariableIsSet("COLOSSEUM_PLAYER2") && !forcePlayer1;
    if (bootPlayer2)
        QQuickWindow::setGraphicsApi(QSGRendererInterface::Direct3D11);
    else
        QQuickWindow::setGraphicsApi(QSGRendererInterface::OpenGL);
#else
    // Not compiled in: there is nothing to boot, and the old player is the only engine present.
    QQuickWindow::setGraphicsApi(QSGRendererInterface::OpenGL);
#endif
#if !defined(Q_OS_ANDROID)
    if (!vinylV1OfflineBoot)
        QtWebEngineQuick::initialize();
#endif

    // Qt Quick Controls style: the default on Windows is the NATIVE style, which refuses to
    // customize a control's contentItem/background — so HouseScrollBar's overrides were IGNORED
    // and a native white scrollbar rendered anyway (Hemanth's "ugly white bar", 2026-07-12).
    // ScrollBar is the ONLY Controls type this app instantiates (RoundButton is a local Item
    // component, not the Controls one), so forcing the fully-customizable Basic style has zero
    // blast radius beyond finally letting HouseScrollBar's gold sliver take. Set via env (pure
    // QtCore) so no QuickControls2 C++ module needs linking; must precede the QML engine.
    qputenv("QT_QUICK_CONTROLS_STYLE", "Basic");
#ifdef COLOSSEUM_ANDROID_QML_HOT_RELOAD
    // The launcher gives every replacement a fresh timestamp. Keep compiled
    // units for other files so a save does not recompile the whole window.
    qputenv("QML_FORCE_DISK_CACHE", "1");
#endif

    // Diagnostic only (2026-07-29 stutter investigation): ProbedGuiApplication IS a QGuiApplication
    // and behaves identically unless COLOSSEUM_GUI_STALL_PROBE is set, in which case it times every
    // GUI-thread event and ranks what blocks the thread. Frame pacing proved the stutter is a
    // GUI-thread stall, not the video engine; this names the work. See native/GuiStallProbe.h.
    ProbedGuiApplication app(argc, argv);
#ifdef COLOSSEUM_DEVELOPER_EDITION
    app.setApplicationName(QStringLiteral("Colosseum Developer"));
#else
    app.setApplicationName(QStringLiteral("Colosseum"));
#endif
    app.setApplicationVersion(QStringLiteral(COLOSSEUM_VERSION));
#ifdef Q_OS_ANDROID
    // Qt accepts activity arguments from other apps. Only run package checks
    // with a fixture staged in this installation's private cache.
    const auto check = app.arguments().value(1);
    if (check == QStringLiteral("--check-cinematic") || check == QStringLiteral("--check-read-along")) {
        const QDir cache(QStandardPaths::writableLocation(QStandardPaths::CacheLocation));
        const auto fixture = cache.filePath(check == QStringLiteral("--check-cinematic")
                                             ? QStringLiteral("cinematic-page.png") : QStringLiteral("speech.epub"));
        if (!QFileInfo(fixture).isFile() || QFileInfo(fixture).isSymLink()
            || QFileInfo(fixture) != QFileInfo(app.arguments().value(2))) {
            qWarning("Package check requires a staged fixture in the app cache");
            return 2;
        }
    }
#endif
    // Hosted Android tests translate ARM64 instructions on an x86 emulator.
    // Keep the longer timeout confined to the two command-line probes.
    constexpr int packageCheckTimeout = 300000;
#ifdef COLOSSEUM_CINEMATIC
    // Package check: run the installed reader on a local fixture before touching
    // the user's profile. An empty result or a missing model must fail the job.
    if (app.arguments().value(1) == QStringLiteral("--check-cinematic")) {
        if (app.arguments().size() != 3) {
            qWarning("Cinematic Reading: expected one local fixture");
            return 2;
        }
        const QDir root(QStandardPaths::writableLocation(QStandardPaths::CacheLocation));
        if (!root.mkpath(QStringLiteral("."))) return 2;
        QTemporaryDir cache(root.filePath(QStringLiteral("cinematic-check-XXXXXX")));
        if (!cache.isValid()) { qWarning() << cache.errorString(); return 2; }
        comicreader::CinematicReader reader(cache.path());
        if (!reader.available()) return 3;
        QObject::connect(&reader, &comicreader::CinematicReader::pageReady, &app,
                         [](int, const QVariantList &panels) {
            int bubbles = 0;
            for (const auto &panel : panels) {
                for (const auto &line : panel.toMap().value("lines").toList()) {
                    const auto cut = line.toMap().value("cut").toMap();
                    if (QFileInfo::exists(QUrl(cut.value("ink").toString()).toLocalFile())
                        && QFileInfo::exists(QUrl(cut.value("paper").toString()).toLocalFile())) ++bubbles;
                }
            }
            std::printf("Cinematic Reading: %lld panels, %d bubbles\n", static_cast<long long>(panels.size()), bubbles);
            std::fflush(stdout);
#ifdef Q_OS_ANDROID
            qInfo("Cinematic Reading: %lld panels, %d bubbles", static_cast<long long>(panels.size()), bubbles);
#endif
            QCoreApplication::exit(panels.size() >= 2 && bubbles > 0 ? 0 : 4);
        });
        QTimer::singleShot(packageCheckTimeout, &app, [] { QCoreApplication::exit(5); });
        const QUrl page = QUrl::fromLocalFile(QFileInfo(app.arguments().at(2)).absoluteFilePath());
        reader.open({QVariantMap{{"url", page.toString()}}}, 0);
        return app.exec();
    }
#endif
#if defined(COLOSSEUM_CAVAALIGN) && !defined(COLOSSEUM_ANDROID_NUVIO_BACKEND)
    if (app.arguments().value(1) == QStringLiteral("--check-read-along")) {
        const auto epub = app.arguments().value(2);
        const auto port = app.arguments().value(3).toUShort();
        if (app.arguments().size() != 4 || !QFileInfo(epub).isFile() || !port) {
            qWarning("Read Along: expected a local EPUB and tracker port");
            return 2;
        }
        // Only the public speech fixture in tests/installer/packaged_media.py.
        // The installed app must launch its own child and find the recording.
#ifdef Q_OS_ANDROID
        const auto tracker = QStringLiteral("udp://10.0.2.2:%1/announce").arg(port);
#else
        const auto tracker = QStringLiteral("udp://127.0.0.1:%1/announce").arg(port);
#endif
        // The ZIP and the mounted DMG are tested on the same machine. Each
        // installation must fetch the recording from its own test peer.
        // Android apps can write to their own cache even when the system's
        // temporary directory is inaccessible to the application UID.
        const QDir root(QStandardPaths::writableLocation(QStandardPaths::CacheLocation));
        if (!root.mkpath(QStringLiteral("."))) {
            qWarning("Read Along: could not prepare the app cache");
            return 2;
        }
        QTemporaryDir checkCache(root.filePath(QStringLiteral("read-along-check-XXXXXX")));
        if (!checkCache.isValid()) {
            qWarning() << "Read Along: could not isolate the stream cache" << checkCache.errorString();
            return 2;
        }
        StreamServer stream(0, nullptr, checkCache.path());
        AudiobookStream recordings(&stream, checkCache.filePath(QStringLiteral("recordings.json")));
        const QVariantMap recording{{"recordingKey", "check"},
                                    {"infoHash", "23fe505a3535f37eb938f01ff5a130a3b0831875"},
                                    {"trackers", QStringList{tracker}}};
        LiveNarration live(&app);
        int words = 0;
        QObject::connect(&stream, &StreamServer::audiobookProgress, &live, &LiveNarration::streamProgress);
        QObject::connect(&recordings, &AudiobookStream::found, &app,
                         [&](const QString &key, const QStringList &files) {
            if (files.size() != 1) {
                qWarning("Read Along: packaged server could not find the reference recording");
                QCoreApplication::exit(6);
                return;
            }
            recordings.stopFinding(key);
            recordings.remember(recording);
            recordings.open(key);
        });
        QObject::connect(&recordings, &AudiobookStream::ready, &app, [&](const QString &key) {
#ifdef Q_OS_ANDROID
            // The winning recording must still have a working server after lock.
            stream.setForeground(false);
            stream.setForeground(true);
#endif
            const auto files = recordings.files(key);
            if (!stream.ready() || files.size() != 1) {
                qWarning("Read Along: the paired recording lost its server");
                QCoreApplication::exit(6);
                return;
            }
            live.begin(key, epub, files.first(), 0, 0);
        });
        QObject::connect(&live, &LiveNarration::paintRequested, &app, [&] { ++words; });
        QObject::connect(&live, &LiveNarration::changed, &app, [&] {
            if (!live.error().isEmpty()) {
                qWarning() << live.error();
                QCoreApplication::exit(3);
            }
        });
        QObject::connect(&live, &LiveNarration::readyAt, &app, [&](qint64 start) {
            for (auto ms = start; ms < start + 22000; ms += 40)
                live.setPlayhead(QStringLiteral("check"), 0, ms);
            std::printf("Read Along: %d cues\n", words);
            std::fflush(stdout);
#ifdef Q_OS_ANDROID
            qInfo("Read Along: %d cues", words);
#endif
            QCoreApplication::exit(words > 12 ? 0 : 4);
        }, Qt::QueuedConnection);
        QTimer::singleShot(packageCheckTimeout, &app, [] { QCoreApplication::exit(5); });
        QTimer::singleShot(0, &app, [&] { recordings.find(recording); });
        return app.exec();
    }
#endif
    // App identity on the Windows taskbar / alt-tab / title: the amphitheatre glyph on a
    // dark tile (embedded via app_resources.qrc). The .exe file icon comes from app_icon.rc.
    app.setWindowIcon(QIcon(QStringLiteral(":/colosseum.ico")));
    // QSettings (every QML `Settings` block — reader prefs, player settings) keys on the
    // organization; without it QSettings::init fails (status 1) and NOTHING persists. This
    // was silently broken forever (Hemanth's log, 2026-07-09).
    // CAVEAT: on Windows, AppDataLocation *includes* the org — so setting it moves the data
    // dir (Roaming/Colosseum -> Roaming/Brotherhood/Colosseum), which would orphan the
    // existing downloads/books/videos/extensions. Capture the old path, set the org, then
    // MOVE the old tree to the new location ONCE (guarded), so nothing is lost.
    const QString oldAppData = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    app.setOrganizationName(QStringLiteral("Brotherhood"));
    app.setOrganizationDomain(QStringLiteral("colosseum.brotherhood"));
    const QString newAppData = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    const bool isolatedAppData = qEnvironmentVariableIsSet("COLOSSEUM_APPDATA_TAG");
    if (isolatedAppData) {
        app.setApplicationName(QStringLiteral("Colosseum-dltest-")
            + qEnvironmentVariable("COLOSSEUM_APPDATA_TAG"));
    }

    const QString instanceAppData =
        QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    QString vinylV1FixtureHelper;
    QString vinylV1FixtureViewport;
    QRect vinylV1FixtureScreen;
#if defined(COLOSSEUM_ENABLE_VINYL_TEST_FIXTURES) && !defined(Q_OS_ANDROID)
    // Check both fixture routes before opening any personal stores or the app log.
    if (vinylV1OfflineBoot) {
        const QDir sourceRoot(QDir::current().canonicalPath());
        const QFileInfo fixtureData(instanceAppData);
        const QFileInfo expectedMain(sourceRoot.filePath(QStringLiteral("qml/Main.qml")));
        const QFileInfo requestedMain(QCoreApplication::arguments().value(1));
        const QFileInfo helper(sourceRoot.filePath(QStringLiteral("tests/vinyl-live/fake_provider.py")));
        const QString bundledPython = QDir(QCoreApplication::applicationDirPath())
            .filePath(QStringLiteral("scripts/vinyl/runtime/python.exe"));
        const QFileInfo python(qEnvironmentVariable("COLOSSEUM_VINYL_PYTHON", bundledPython));

        if (!VinylTestProfileController::unredirectedDirectoryPath(instanceAppData)
            || !VinylTestProfileController::unredirectedDirectoryPath(
                QStandardPaths::writableLocation(QStandardPaths::CacheLocation))
            || fixtureData.fileName() != app.applicationName()
            || !expectedMain.isFile() || expectedMain.canonicalFilePath() != expectedMain.absoluteFilePath()
            || requestedMain.canonicalFilePath() != expectedMain.canonicalFilePath()
            || !helper.isFile() || !helper.isReadable()
            || helper.canonicalFilePath() != helper.absoluteFilePath()
            || !python.isAbsolute() || !python.isFile() || !python.isExecutable()
            || !qEnvironmentVariableIsEmpty("COLOSSEUM_TEST_CATALOGUE_ORIGIN")) {
            qCritical("Vinyl V1 offline boot requires unredirected tagged AppData/cache, source-root Main.qml, the fake provider and Python.");
            return 2;
        }
        vinylV1FixtureHelper = helper.canonicalFilePath();
        qputenv("COLOSSEUM_VINYL_PYTHON", python.canonicalFilePath().toUtf8());
        // Consume this optional request only after the full fixture identity and
        // containment checks. Reject malformed/unsupported dimensions before any
        // settings, store or rolling log is opened.
        vinylV1FixtureViewport = qEnvironmentVariable("COLOSSEUM_VINYL_FIXTURE_VIEWPORT");
        if (!vinylV1FixtureViewport.isEmpty()) {
            QScreen *screen = QGuiApplication::primaryScreen();
            vinylV1FixtureScreen = screen ? screen->geometry() : QRect();
            QRect viewport;
            if (!WindowModeStore::startupViewportGeometry(
                    vinylV1FixtureViewport, vinylV1FixtureScreen, &viewport)) {
                qCritical("Vinyl V1 fixture viewport requires a strict WxH request, at least 1024x640, at most 16384 per dimension, fitting the full screen.");
                return 2;
            }
        }
    } else if (qEnvironmentVariable("COLOSSEUM_VINYL_TEST_FIXTURES") == QLatin1String("1")
               && !VinylTestProfileController(instanceAppData, {}, {}).enabled()) {
        qCritical("Vinyl synthetic fixture launch containment check failed.");
        return 2;
    }
#endif
#if defined(COLOSSEUM_ENABLE_COLLECTIONS_TEST_FIXTURES) && !defined(Q_OS_ANDROID)
    if (qEnvironmentVariable("COLOSSEUM_COLLECTIONS_TEST_FIXTURES") == QLatin1String("1")
        && !CollectionsTestProfileController(instanceAppData, {}, {}).enabled()) {
        qCritical("Collections synthetic fixture launch containment check failed.");
        return 2;
    }
#endif
    // Install the rolling log after final identity selection so test launches write only
    // inside their disposable AppData sibling. Real launches reconcile the legacy root
    // afterwards, which makes any migration warning durable instead of stderr-only.
    AppLog::install();
    RuntimeCaptureObserver::installMessageHandler();
    // The existing verifier above has already validated the exact disposable
    // synthetic profile marker, canonical roots and settings containment.
    bool runtimeCaptureDemoProfile = false;
#if defined(COLOSSEUM_ENABLE_VINYL_TEST_FIXTURES) && !defined(Q_OS_ANDROID)
    runtimeCaptureDemoProfile = !vinylV1OfflineBoot && isolatedAppData
        && qEnvironmentVariable("COLOSSEUM_VINYL_TEST_FIXTURES") == QLatin1String("1");
#endif
    app.setProperty("runtimeCaptureDemoProfile",runtimeCaptureDemoProfile);
    app.setProperty("runtimeCaptureProfileId",runtimeCaptureDemoProfile
        ? QStringLiteral("vinyl075-synthetic-fixture") : QString());

    // Only one normal Colosseum process may use the shared AppDataLocation. This prevents
    // duplicate launches from racing the account refresh-token rotation and local sync stores.
    // Tagged test sessions have a different application name/AppDataLocation and therefore a
    // separate lock by design.
    ColosseumInstanceLock instanceLock(instanceAppData);
    if (!instanceLock.tryAcquire()) {
        if (instanceLock.wasBlockedByExistingInstance()) {
            qInfo("[boot] another Colosseum instance is already running; leaving it alone");
        } else {
            qWarning("[boot] could not establish the Colosseum instance lock");
        }
        return 0;
    }

    AppDataMigrationResult appDataMigration;
    if (!isolatedAppData)
        appDataMigration = reconcileAppData(oldAppData, newAppData);
    if (!appDataMigration.complete) {
        qWarning("[migrate] AppData reconciliation incomplete: %s (journal: %s)",
                 qUtf8Printable(appDataMigration.error),
                 qUtf8Printable(appDataMigration.logPath));
    } else if (appDataMigration.movedEntries > 0 || appDataMigration.conflicts > 0) {
        qInfo("[migrate] AppData reconciliation complete: moved=%d conflicts=%d journal=%s",
              appDataMigration.movedEntries, appDataMigration.conflicts,
              qUtf8Printable(appDataMigration.logPath));
    }

    qmlRegisterType<Colosseum::Player::ReferenceSync>("Colosseum.Player", 1, 0, "ReferenceSync");
    QString startupManifestPathOverride;
#if defined(Q_OS_ANDROID)
    if (!Colosseum::Platform::bootstrapAndroidStartup(instanceAppData, &startupManifestPathOverride))
        return -1;
#else
    // Shared QML binds to PlayerItem; each host supplies its native playback engine.
    qmlRegisterType<MpvItem>("Colosseum.Player", 1, 0, "PlayerItem");
    qmlRegisterType<MpvItem>("Colosseum.Player", 1, 0, "MpvItem");
    qmlRegisterType<SeekThumbnailer>("Colosseum.Player", 1, 0, "SeekThumbnailer");
    qmlRegisterType<SceneCoordinator>("Colosseum.Player", 1, 0, "SceneCoordinator");
#endif
#ifdef COLOSSEUM_PLAYER2
    // The Player 2 backend, opt-in (build flag COLOSSEUM_PLAYER2_IN_APP). Registering the types costs
    // nothing at runtime — the engine is only constructed if QML instantiates Player2Page.
    qmlRegisterType<Colosseum::Player2::Player2VideoItem>("Colosseum.Player2", 1, 0, "Player2VideoItem");
    qmlRegisterType<Colosseum::Player2::Player2Backend>("Colosseum.Player2", 1, 0, "Player2Backend");
#endif

    // "Your Colosseum" playback activity sampler (CPP-PORT-CONTRACT.md §8), reached from QML as
    // `import Colosseum.Activity`. One transient instance per lane (Player 1, Player 2, audiobook);
    // each binds its own `sink: ProfileActivity` (the profile-scoped ActivityStore context property).
    qmlRegisterType<ActivityPlaybackTracker>("Colosseum.Activity", 1, 0, "ActivityPlaybackTracker");

    QNetworkProxyFactory::setUseSystemConfiguration(false);
    std::unique_ptr<QTcpServer> vinylV1RejectProxy;
    if (vinylV1OfflineBoot) {
        vinylV1RejectProxy = std::make_unique<QTcpServer>();
        auto *rejectProxy = vinylV1RejectProxy.get();
        if (!rejectProxy->listen(QHostAddress::LocalHost, 0)) {
            qCritical("Vinyl V1 offline boot could not bind its loopback proxy.");
            return 2;
        }
        QObject::connect(rejectProxy, &QTcpServer::newConnection, rejectProxy, [rejectProxy] {
            while (auto *socket = rejectProxy->nextPendingConnection()) {
                socket->abort();
                socket->deleteLater();
            }
        });
        QNetworkProxy::setApplicationProxy(QNetworkProxy(
            QNetworkProxy::HttpProxy, QStringLiteral("127.0.0.1"), rejectProxy->serverPort()));
        qInfo("[vinyl] V1 offline boot fixture installed its rejecting Qt proxy");
    } else {
        QNetworkProxy::setApplicationProxy(QNetworkProxy::NoProxy);
    }

    // Backend stores and workers must finish while Qt and its event dispatcher
    // still exist. QML goes first so its destruction handlers can flush activity.
    QObject backendServices(&app);
#ifndef Q_OS_ANDROID
    std::unique_ptr<DownloadLocation> downloadLocation;
    if (!isolatedAppData && !QStandardPaths::isTestModeEnabled()) {
        downloadLocation = std::make_unique<DownloadLocation>(
            QDir(instanceAppData).filePath(QStringLiteral("download-location.json")));
        DownloadMediaPaths::install(downloadLocation->root(), downloadLocation->marker(),
                                    downloadLocation->aliases(), downloadLocation->knownLocations());
        DownloadMediaPaths::loadJobPaths(QDir(instanceAppData).filePath(QStringLiteral("download-job-paths.json")));
        DownloadMediaPaths::setMoving(!downloadLocation->pending().id.isEmpty());
    }
#endif
    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty(QStringLiteral("SmartPlay"), new SmartPlayBridge(&engine));
    engine.rootContext()->setContextProperty(QStringLiteral("FeedbackRequests"),
                                              new FeedbackRequestService(&engine));

    // One host/platform facade for lifecycle, Android Back, safe insets,
    // keyboard visibility, permissions/SAF requests and capability truth.
    // Product navigation remains in Main.qml; this object only forwards OS events.
    auto *platformRuntime = new Colosseum::Platform::Runtime(&app);
    engine.rootContext()->setContextProperty(
        QStringLiteral("PlatformRuntime"), platformRuntime);

    // The signed release check uses the same network manager on every host.
    auto *catalogNam = new QNetworkAccessManager(&app);

    const QString updateCacheRoot = Colosseum::Update::UpdateCache::productionRoot();
    Colosseum::Update::UpdateServiceHooks updateHooks;
    // Developer builds retain the installed chronicle but never connect to
    // release discovery, package downloads or the consumer installation.
#ifndef COLOSSEUM_DEVELOPER_EDITION
#ifdef Q_OS_WIN
    Colosseum::Update::UpdateInstallBridge updateBridgeStorage(&app);
    auto *updateBridge = &updateBridgeStorage;
    updateBridge->beginWindowsDeltaBoot(QCoreApplication::arguments());
    if (updateBridge->windowsDeltaBootBlocked()) {
        qWarning("[update] use the installed shortcut to recover the interrupted update");
        return 1;
    }
    auto updateCacheOwner = std::make_unique<Colosseum::Update::UpdateCache>(
        updateCacheRoot);
    auto *updateDownloader = new Colosseum::Update::UpdateDownload(
        catalogNam, std::move(updateCacheOwner), &app);
#endif
    Colosseum::Update::ReleaseClientConfig updateConfig;
#ifdef Q_OS_WIN
    updateConfig.windowsDeltaSupported = updateBridge->windowsDeltaAvailable();
#endif
#if defined(COLOSSEUM_UPDATE_TESTING) && defined(COLOSSEUM_UPDATE_TEST_FEED_URL)
    updateConfig.latestReleaseUrl = QUrl(QStringLiteral(COLOSSEUM_UPDATE_TEST_FEED_URL));
#else
    updateConfig.latestReleaseUrl = QUrl(
        QStringLiteral("https://getcolosseum.world/updates/stable.json"));
#endif
    updateConfig.publicKey = QByteArray(Colosseum::Update::embeddedUpdatePublicKey().data(),
                                        Colosseum::Update::embeddedUpdatePublicKey().size());
    Colosseum::Update::UpdateReleaseClient updateClientStorage(catalogNam, updateConfig, &app);
    auto *updateClient = &updateClientStorage;
    updateHooks.checkLatest = [updateClient](const QString& priorEtag,
                                              Colosseum::Update::UpdateReleaseClient::Callback done) {
        updateClient->checkLatest(priorEtag, std::move(done));
    };
#ifdef Q_OS_WIN
    struct ActiveUpdateCallbacks final {
        std::function<void(qint64, qint64, qint64)> progress;
        std::function<void(const QString&)> completed;
        std::function<void(const QString&, bool)> failed;
    };
    const auto updateCallbacks = std::make_shared<ActiveUpdateCallbacks>();
    QObject::connect(updateDownloader, &Colosseum::Update::UpdateDownload::progress,
                     &app, [updateCallbacks](qint64 received, qint64 total, qint64 speed) {
        if (updateCallbacks->progress)
            updateCallbacks->progress(received, total, speed);
    });
    QObject::connect(updateDownloader, &Colosseum::Update::UpdateDownload::completed,
                     &app, [updateCallbacks](const QString& path) {
        if (updateCallbacks->completed)
            updateCallbacks->completed(path);
    });
    QObject::connect(updateDownloader, &Colosseum::Update::UpdateDownload::failed,
                     &app, [updateCallbacks](const QString& code, bool resumable) {
        // A delta failure can immediately start the verified full download,
        // replacing the callback set while this invocation is in progress.
        const auto failed = updateCallbacks->failed;
        if (failed)
            failed(code, resumable);
    }, Qt::QueuedConnection);

    updateHooks.startDownload = [updateDownloader, updateCallbacks](
        const Colosseum::Update::DownloadRequest& request,
        Colosseum::Update::UpdateServiceHooks::DownloadProgress progress,
        Colosseum::Update::UpdateServiceHooks::DownloadCompleted completed,
        Colosseum::Update::UpdateServiceHooks::DownloadFailed failed) {
        updateCallbacks->progress = std::move(progress);
        updateCallbacks->completed = std::move(completed);
        updateCallbacks->failed = std::move(failed);
        updateDownloader->start(request);
    };
    updateHooks.cancelDownload = [updateDownloader] { updateDownloader->cancel(); };
    updateHooks.canUseWindowsDelta = [updateBridge](const Colosseum::Update::WindowsDelta& delta) {
        return updateBridge->canUseWindowsDelta(delta);
    };
    updateHooks.installWindowsDelta = [updateBridge](
            const QString& zip, const Colosseum::Update::WindowsDelta& delta,
            const QByteArray& descriptor, const QByteArray& descriptorSignature,
            const QByteArray& manifest, const QByteArray& manifestSignature, QString* error) {
        const auto launch = updateBridge->prepareWindowsDelta(
            zip, delta, descriptor, descriptorSignature, manifest, manifestSignature, error);
        return launch && updateBridge->launchDetached(*launch, error);
    };
    updateHooks.verifyAndInstallFull = [updateBridge, &app](
            const QString& installer, const Colosseum::Update::Manifest& manifest,
            std::function<void(bool)> complete) {
        const auto launch = updateBridge->prepare(installer, manifest.version, nullptr);
        if (!launch) {
            complete(false);
            return;
        }
        QtConcurrent::run([launch = *launch, manifest] {
            return Colosseum::Update::UpdateInstallBridge::verifyAndLaunchFull(launch, manifest);
        }).then(&app, std::move(complete));
    };
    // Installer waits on /WAITPID=<our PID>; the shell must drain browsers
    // before ending the event loop, just as it does for a user-requested quit.
    updateHooks.requestShutdown = [&app, &engine] {
        Colosseum::Bootstrap::requestApplicationShutdown(app, engine);
    };
#else
#if defined(Q_OS_ANDROID) && defined(Q_PROCESSOR_ARM_64)
    updateHooks.manualPackageKinds = {QStringLiteral("android-arm64-apk")};
#elif defined(Q_OS_MACOS) && defined(Q_PROCESSOR_ARM_64)
    updateHooks.manualPackageKinds = {QStringLiteral("macos-arm64-dmg")};
#elif defined(Q_OS_LINUX) && !defined(Q_OS_ANDROID) && defined(Q_PROCESSOR_X86_64)
    updateHooks.manualPackageKinds = {QStringLiteral("linux-x64-appimage"),
                                      QStringLiteral("linux-x64-deb")};
#endif
    updateHooks.openUrl = [](const QUrl& url) { return QDesktopServices::openUrl(url); };
#endif
    updateHooks.fetchArtwork = [catalogNam](const QString&, const QUrl& url, qint64 cap,
                                           Colosseum::Update::UpdateServiceHooks::ArtworkCompleted done,
                                           Colosseum::Update::UpdateServiceHooks::ArtworkFailed failed) {
        if (!url.isValid() || url.scheme() != QLatin1String("https")) {
            failed(QStringLiteral("unsafe_artwork_url"));
            return;
        }
        QNetworkRequest request(url);
        request.setRawHeader("User-Agent", Colosseum::Update::updateUserAgent());
        request.setAttribute(QNetworkRequest::RedirectPolicyAttribute,
                             QNetworkRequest::NoLessSafeRedirectPolicy);
        QNetworkReply *reply = catalogNam->get(request);
        const auto bytes = std::make_shared<QByteArray>();
        const auto settled = std::make_shared<bool>(false);
        QObject::connect(reply, &QNetworkReply::readyRead, reply, [reply, bytes, settled, cap, failed] {
            if (*settled)
                return;
            bytes->append(reply->readAll());
            if (bytes->size() > cap) {
                *settled = true;
                reply->abort();
                failed(QStringLiteral("artwork_too_large"));
            }
        });
        QObject::connect(reply, &QNetworkReply::finished, reply,
                         [reply, bytes, settled, done, failed] {
            if (*settled) {
                reply->deleteLater();
                return;
            }
            bytes->append(reply->readAll());
            *settled = true;
            const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
            if (reply->error() != QNetworkReply::NoError || status < 200 || status >= 300)
                failed(QStringLiteral("artwork_download_failed"));
            else
                done(*bytes);
            reply->deleteLater();
        });
    };

#endif // !COLOSSEUM_DEVELOPER_EDITION
    QString installedVersionText = QStringLiteral(COLOSSEUM_VERSION);
#ifdef COLOSSEUM_UPDATE_TESTING
    // Lanista's UpToDate fixture uses the same signed release chronicle as the
    // Available case, but boots the test binary at that release version so the
    // service can exercise its no-newer-release branch without a second signing key.
    if (qEnvironmentVariableIsSet("COLOSSEUM_UPDATE_TEST_INSTALLED_VERSION"))
        installedVersionText = qEnvironmentVariable("COLOSSEUM_UPDATE_TEST_INSTALLED_VERSION");
#endif
    const auto installedVersion = Colosseum::Update::Version::parseCanonical(installedVersionText);
    if (!installedVersion)
        return -1;
    // Bundled installed-chronicle seed: extract the signed manifest + signature +
    // artwork from the qrc to a cache subdir so the runtime highlightMap SHA256
    // check works on real files (qrc bytes cannot be memory-mapped/hashed by
    // QFile). Extracted once per launch; the loader re-verifies the signature
    // before use, so a stale or tampered extraction is rejected.
    {
        const QString chronicleCacheDir =
            QDir(updateCacheRoot).filePath(QStringLiteral("installed-chronicle"));
        const QString artworkCacheDir = QDir(chronicleCacheDir).filePath(QStringLiteral("artwork"));
        QDir().mkpath(artworkCacheDir);
        const auto extract = [](const QString& qrcPath, const QString& destName,
                                const QString& destDir) {
            return Colosseum::Update::InstalledChronicle::materializeAsset(
                QStringLiteral(":/installed-chronicle/") + qrcPath,
                QDir(destDir).filePath(destName));
        };
        if (extract(QStringLiteral("installed-manifest.json"), QStringLiteral("installed-manifest.json"), chronicleCacheDir)
            && extract(QStringLiteral("installed-manifest.json.sig"), QStringLiteral("installed-manifest.json.sig"), chronicleCacheDir)) {
            // Extract each artwork asset. The manifest lists them; we extract by
            // scanning the qrc artwork prefix (the manifest is already on disk).
            updateHooks.installedChronicleManifestPath =
                QDir(chronicleCacheDir).filePath(QStringLiteral("installed-manifest.json"));
            updateHooks.installedChronicleSignaturePath =
                QDir(chronicleCacheDir).filePath(QStringLiteral("installed-manifest.json.sig"));
            updateHooks.installedChronicleArtworkRoot = artworkCacheDir;
            // Extract artwork assets named in the manifest.
            QFile manifestFile(updateHooks.installedChronicleManifestPath);
            if (manifestFile.open(QIODevice::ReadOnly)) {
                const auto doc = QJsonDocument::fromJson(manifestFile.readAll());
                const auto artwork = doc.object().value(QStringLiteral("artwork")).toArray();
                for (const auto& value : artwork)
                    extract(QStringLiteral("artwork/") + value.toObject().value(QStringLiteral("asset")).toString(),
                            value.toObject().value(QStringLiteral("asset")).toString(),
                            artworkCacheDir);
            }
        }
    }
    auto *updates = new Colosseum::Update::UpdateService(
        *installedVersion, updateCacheRoot, std::move(updateHooks), &backendServices);
#ifdef COLOSSEUM_UPDATE_TESTING
    if (qEnvironmentVariableIsSet("COLOSSEUM_UPDATE_TEST_PRESENTATION_STATE")) {
        const QString requestedState = qEnvironmentVariable("COLOSSEUM_UPDATE_TEST_PRESENTATION_STATE");
        Colosseum::Update::UpdateService::State state = Colosseum::Update::UpdateService::Idle;
        if (requestedState == QStringLiteral("Downloading"))
            state = Colosseum::Update::UpdateService::Downloading;
        else if (requestedState == QStringLiteral("Paused"))
            state = Colosseum::Update::UpdateService::Paused;
        else if (requestedState == QStringLiteral("Verifying"))
            state = Colosseum::Update::UpdateService::Verifying;
        else if (requestedState == QStringLiteral("Ready"))
            state = Colosseum::Update::UpdateService::Ready;
        else
            qWarning("[update] ignored unknown test presentation state: %s",
                     requestedState.toUtf8().constData());

        bool receivedOk = false;
        bool totalOk = false;
        const qint64 received = qEnvironmentVariable("COLOSSEUM_UPDATE_TEST_RECEIVED_BYTES")
                                    .toLongLong(&receivedOk);
        const qint64 total = qEnvironmentVariable("COLOSSEUM_UPDATE_TEST_TOTAL_BYTES")
                                 .toLongLong(&totalOk);
        if (state != Colosseum::Update::UpdateService::Idle && receivedOk && totalOk)
            updates->setTestingPresentationState(state, received, total);
        else if (state != Colosseum::Update::UpdateService::Idle)
            qWarning("[update] ignored invalid test presentation byte counts");
    }
#endif
    engine.rootContext()->setContextProperty(QStringLiteral("Updates"), updates);
#ifdef COLOSSEUM_DEVELOPER_EDITION
    constexpr bool updateDiscoveryEligible = false;
#elif defined(Q_OS_WIN)
    const bool updateDiscoveryEligible = updateBridge->installedBuildEligible();
#else
    constexpr bool updateDiscoveryEligible = true;
#endif
#if defined(COLOSSEUM_UPDATE_TESTING) && !defined(COLOSSEUM_UPDATE_TEST_FEED_URL)
    constexpr bool updateDiscoveryConfigured = false;
#else
    constexpr bool updateDiscoveryConfigured = true;
#endif
    QString startupLayoutError;
    const auto startupLayout = resolveStartupLayout(
        QCoreApplication::arguments(), QCoreApplication::applicationDirPath(),
        &startupLayoutError, startupManifestPathOverride);
    if (!startupLayout) {
        qCritical("[boot] startup layout rejected: %s", qUtf8Printable(startupLayoutError));
        return -1;
    }
    if (!startupLayout->resourceRoot.isEmpty())
        QDir::setCurrent(startupLayout->resourceRoot);
    const QString qmlPath = startupLayout->qmlPath;
    const bool hasQmlOverride = startupLayout->qmlOverride;
    const QStringList pinnedHosts = {
        QStringLiteral("live.metahub.space"),
        QStringLiteral("images.metahub.space"),
        // Theatre search + genre browse hosts: both publish AAAA records and Qt tries IPv6
        // first — on this ISP's dead IPv6 route that's a ~21s stall per connection (the TB3
        // scar). Pin them to IPv4 like the poster hosts. (2026-07-05, Theatre search triage)
        QStringLiteral("v3-cinemeta.strem.io"),
        QStringLiteral("cinemeta-catalogs.strem.io"),
        // Manga art lane: AniList (API + banner CDN) and Kitsu (fallback API + media CDN)
        // all publish AAAA records — same dead-IPv6 stall. The API hosts are called from
        // MangaEngine's own NAM (pins passed via setIpv4Pins below); the CDNs are loaded
        // by QML Image through this factory. (2026-07-06, manga art ladder)
        QStringLiteral("graphql.anilist.co"),
        QStringLiteral("s4.anilist.co"),
        QStringLiteral("kitsu.io"),
        QStringLiteral("media.kitsu.app"),
        // Universe banners (2026-07-12 expansion): the Weekly Shonen Jump cover rides
        // Wikimedia, which publishes AAAA records — same dead-IPv6 stall as the rest.
        QStringLiteral("upload.wikimedia.org"),
        // Comics lane (2026-07-12, "no top-10 series has any issues"): BOTH comics API
        // hosts publish AAAA records (getcomics is Cloudflare-fronted) and were never
        // pinned — every attach/search/releases XHR ate the dead-IPv6 stall, so series
        // pages sat empty while curl (happy-eyeballs) worked and hid the root cause.
        // Probe: tests pattern _gc_net_probe — Qt-stack reachability, exit-code verdict.
        QStringLiteral("getcomics.org"),
        QStringLiteral("leagueofcomicgeeks.com"),
        // Book-torrent indexer hosts (2026-07-13): apibay/extto/torrents-csv publish AAAA
        // records → dead-IPv6 ~21s stall unless pinned to IPv4 (same scar as the comics lane).
        QStringLiteral("apibay.org"),
        QStringLiteral("extto.org"),
        QStringLiteral("torrents-csv.com"),
        // Jikan (2026-07-13, genre-pages triage): api.jikan.moe publishes AAAA and was
        // NEVER pinned — every manga genre / Jump registry / Theatre anime call rode the
        // dead-IPv6 stall on top of whatever Jikan itself was doing. Same scar, same fix.
        QStringLiteral("api.jikan.moe"),
        // Tankoban Mode (2026-07-15, eyes-on): cover thumbnails ride uploads.mangadex.org
        // (QML Image via this factory — still the source of Catalog.js's Monster tile);
        // Apple Books + Open Library per-volume synopsis lookups ride itunes.apple.com /
        // openlibrary.org. All publish a dead AAAA on this ISP → ~21s stall per request
        // (covers never painted; Apple synopses trickled a scattered few). Same scar, same
        // fix. NOTE: Open Library's IPv4 is ALSO ISP-firewalled — pinning only makes it fail
        // fast so the Apple fallback runs sooner; it never returns data here.
        // The MangaDex catalog API host was pinned here for the volume catalog; that client
        // is retired (2026-07-29, ComickCatalogClient) and nothing contacts the host now.
        QStringLiteral("uploads.mangadex.org"),
        QStringLiteral("itunes.apple.com"),
        QStringLiteral("openlibrary.org"),
        // Wallpaper CDN (WallpaperApi.js): unpinned, its requests rode the same dead-AAAA
        // ISP stall as Jikan, so wallpaper requests silently fell back to the default.
        QStringLiteral("wsrv.nl")
    };
    auto *pinStore = new Ipv4PinStore(QString(), Ipv4PinStore::Lookup(), &backendServices);
    const QHash<QString, QString> initialPins = pinStore->snapshot();
    for (auto it = initialPins.constBegin(); it != initialPins.constEnd(); ++it)
        qInfo("[net] cached IPv4 pin %s -> %s", qUtf8Printable(it.key()), qUtf8Printable(it.value()));

    // Instant posters (spec 2026-07-23): keep the hostname in metahub requests so
    // HTTP/2 negotiates (SNI / cert / :authority all correct → the whole poster wall
    // multiplexes over ONE connection), while a loopback CONNECT concierge pins the
    // CONNECTION to metahub's IPv4 — dodging the dead-IPv6 stall the URL-rewrite pin
    // exists for. GetComics now takes this same connection-pin path so its
    // persistent cache key remains the original URL. If binding fails, both
    // retain the existing URL-rewrite/HTTP1.1 fallback.
    const QSet<QString> connectionPinnedHosts = {
        QStringLiteral("live.metahub.space"), QStringLiteral("images.metahub.space"),
        // Keep the canonical GetComics URL as the QNetworkDiskCache key.
        QStringLiteral("getcomics.org")
    };
    bool conciergeOk = false;
    if (!vinylV1OfflineBoot) {
        auto *concierge = new LoopbackPinProxy(pinStore, &backendServices);
        conciergeOk = concierge->start();
        if (conciergeOk)
            qInfo("[net] connection concierge on 127.0.0.1:%u (metahub + GetComics hostname-preserved)", concierge->port());
        else
            qWarning("[net] concierge could not bind -> metahub + GetComics fall back to URL-pin + HTTP/1.1");
        QNetworkProxyFactory::setApplicationProxyFactory(
            new PinProxyFactory(connectionPinnedHosts, pinStore,
                                conciergeOk ? concierge->port() : quint16(0), conciergeOk));
    }

    // When the concierge is up, metahub and GetComics keep their hostnames for
    // TLS/h2 and canonical image-cache keys; the proxy pins their connections.
    // On concierge failure, both retain the existing URL-rewrite fallback.
    QStringList namPinnedHosts = pinnedHosts;
    if (conciergeOk)
        namPinnedHosts.erase(std::remove_if(namPinnedHosts.begin(), namPinnedHosts.end(),
            [&](const QString &h){ return connectionPinnedHosts.contains(h); }), namPinnedHosts.end());
    // Felt-speed Stage 0: the poster scoreboard. Counts every reply on the QML image
    // NAM; dumped at quit so a real run answers "did the posters actually arrive?"
    // with numbers instead of a shrug. The webp check is the dev-hack scar made loud:
    // the decoder must ship BESIDE the exe (deploy-runtime.bat), not live in the Qt install.
    auto *scoreboard = new PosterScoreboard(&backendServices);
    {
        const bool webpOk =
            QImageReader::supportedImageFormats().contains(QByteArrayLiteral("webp"));
        scoreboard->setWebpDecoderPresent(webpOk);
        if (webpOk)
            qInfo("[img] webp decoder present");
        else
            qWarning("[img] webp decoder MISSING -> every image/webp poster is UNDECODABLE "
                     "(run native/deploy-runtime.bat to bundle qwebp.dll)");
    }
    // Sweep zero-byte entries out of the image cache before any NAM can read them.
    //
    // A zero-byte cache file is served as a HIT: no request, no error, blank tile, forever.
    // That is what kept the KDE Plasma shelf and the comics covers empty for days while the
    // URLs, CDN, proxy, pin and delegates were all provably fine — found 2026-07-26 by
    // parking the cache directory and watching the shelf come back. The parked copy held
    // 168 sub-kilobyte entries out of 6029, many of them exactly 0 bytes.
    //
    // evictOnFailure() above stops us WRITING new ones. This heals what is already there,
    // including files truncated by a hard kill mid-write, which no reply handler can catch
    // because there is no reply. Cheap: a stat per file, once, before the UI exists.
    {
        const QString imgCacheDir =
            QStandardPaths::writableLocation(QStandardPaths::CacheLocation)
            + QStringLiteral("/colosseum-images");
        int swept = 0;
        QDirIterator it(imgCacheDir, QDir::Files, QDirIterator::Subdirectories);
        while (it.hasNext()) {
            it.next();
            if (it.fileInfo().size() > 0)
                continue;
            if (QFile::remove(it.filePath()))
                ++swept;
        }
        if (swept > 0)
            qInfo("[img] swept %d empty entries from the image cache (they render as blank "
                  "tiles and never re-fetch)", swept);
    }
    // Per-URL image diagnostics behind the Lanista biblio.imageDiag probe (decision
    // brief 2026-08-06 §4) — same lifetime contract as the scoreboard beside it.
    auto *imageDiag = new BiblioImageDiag(&backendServices);
    const bool posterTimingEnabled = qEnvironmentVariable("COLOSSEUM_POSTER_TIMING") == QLatin1String("1");
    const bool frameProbeEnabled = qEnvironmentVariable("COLOSSEUM_FRAME_PROBE") == QLatin1String("1");
    auto *posterTiming = new PosterTimingProbe(posterTimingEnabled, &backendServices);
    auto frameTiming = std::make_shared<FrameTimingProbe>(frameProbeEnabled);
    if (posterTimingEnabled) app.installEventFilter(posterTiming);
    // App-wide cover delivery state: per-host admission cap + durable Retry-After
    // ledger shared by every cache-enabled NAM the factory creates (the engine
    // creates NAMs on multiple threads). Loaded before the factory is installed;
    // flushed synchronously on shutdown. Metadata only — not an image cache.
    auto *coverState = new CoverDeliveryState(&backendServices);
    const QString coverLedgerPath =
        QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation)
        + QStringLiteral("/net/image-retry.json");
    if (coverState->loadLedger(coverLedgerPath))
        qInfo("[cover] retry ledger loaded: %s", qUtf8Printable(coverLedgerPath));
    else
        qWarning("[cover] retry ledger unreadable/corrupt at %s; starting empty",
                 qUtf8Printable(coverLedgerPath));
    QObject::connect(&app, &QCoreApplication::aboutToQuit, coverState, [coverState] {
        coverState->saveLedgerNow();
    });
    engine.setNetworkAccessManagerFactory(
        new CachingNamFactory(namPinnedHosts, pinStore, scoreboard, imageDiag,
                              posterTimingEnabled ? posterTiming : nullptr, coverState));
    engine.rootContext()->setContextProperty(QStringLiteral("NetScoreboard"), scoreboard);
    engine.rootContext()->setContextProperty(QStringLiteral("BiblioImageDiag"), imageDiag);
    QObject::connect(&app, &QCoreApplication::aboutToQuit, scoreboard, [scoreboard] {
        const QString text = scoreboard->summaryText();
        if (!text.isEmpty())
            qInfo("[net] poster scoreboard (arrived/failed/undecodable/bytes by host):\n%s",
                  qUtf8Printable(text));
    });
    if (posterTimingEnabled || frameProbeEnabled) {
        const QString probeDir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
                                 + QStringLiteral("/probes");
        qInfo("[probe] poster=%d frame=%d output=%s", posterTimingEnabled, frameProbeEnabled,
              qUtf8Printable(probeDir));
        QObject::connect(&app, &QCoreApplication::aboutToQuit, &app,
                         [posterTiming, frameTiming, probeDir] {
            if (posterTiming->enabled())
                posterTiming->writeArtifact(probeDir + QStringLiteral("/poster-timing.json"));
            if (frameTiming->enabled())
                frameTiming->writeArtifact(probeDir + QStringLiteral("/frame-timing.json"));
        });
    }

    // Native manga engine (WeebCentral) exposed to QML as `Manga`.
    auto *manga = new MangaEngine(&backendServices);
    manga->setIpv4Pins(initialPins);   // cached pins are available before async refresh
    engine.rootContext()->setContextProperty(QStringLiteral("Manga"), manga);

    // Download-fed reading backbone exposed to QML as `Downloads`. Reading is never
    // a live stream: a chapter is downloaded to loose local files once, then the
    // reader reads those offline. Own plain NAM (no cache) — it persists to disk itself.
    auto *dlNam = new QNetworkAccessManager(&backendServices);
    QDir().mkpath(instanceAppData);
    TransferJournal::instance().open(instanceAppData + QStringLiteral("/download-transfers.json"));
    DownloadQueue::instance().setSuspended(TransferJournal::instance().suspended());
    auto *downloads = new MangaDownloader(dlNam, &backendServices, {}, {}, manga->tankoyomiService());
    downloads->setIpv4Pins(initialPins);   // cached pins are available before async refresh
    pinStore->setPinChangedCallback([manga, downloads, pinStore](const QString&, const QString&) {
        const QHash<QString, QString> pins = pinStore->snapshot();
        manga->setIpv4Pins(pins);
        downloads->setIpv4Pins(pins);
    });
    engine.rootContext()->setContextProperty(QStringLiteral("Downloads"), downloads);
    if (qEnvironmentVariableIsSet("COLOSSEUM_DL_SELFTEST"))
        downloads->selfTest(qEnvironmentVariable("COLOSSEUM_DL_SELFTEST"));
    if (qEnvironmentVariableIsSet("COLOSSEUM_INDEX_SELFTEST"))
        downloads->indexSelfTest();

    // Book download backbone (LibGen → local .epub) exposed to QML as `Books`.
    // Same download-fed law as manga: a book is fetched to disk once, then the
    // reader opens the local file (never a stream). Shares the plain uncached NAM.
    auto *books = new BookDownloader(dlNam, &backendServices);
    engine.rootContext()->setContextProperty(QStringLiteral("Books"), books);
    if (qEnvironmentVariableIsSet("COLOSSEUM_BOOK_DLTEST"))
        books->selfTest(qEnvironmentVariable("COLOSSEUM_BOOK_DLTEST"));

    // Western-comics download backbone (GetComics release → archive → local page
    // dir) exposed to QML as `Comics`. BookDownloader lineage: ONE signed-link
    // file per release post, extracted so MangaReader reads it like a chapter.
    // The FRESH reader's native seam (Task 16 swap): Biblio's reader layer is
    // Progress and preferences are shared through the profile-scoped book stores.
    auto *reader2Bridge = new Reader2Bridge(&backendServices);
    engine.rootContext()->setContextProperty(QStringLiteral("Reader2Bridge"), reader2Bridge);
#ifdef Q_OS_ANDROID
    Colosseum::Platform::installAndroidEngineBindings(&engine, &app);
#endif

    // From-scratch native Comic Reader backend (Agent 1, plan 2026-07-23, Task 7)
    // exposed to QML as `ComicReaderCore`: the ONE orchestrator over the five pure
    // comicreader/ engine units (types+pairing, pinned LRU cache, generation-safe
    // decode coordinator, auto-coupling probe, strip geometry). Its read-only
    // image://comicreader/ provider serves decoded pages from the pinned cache and
    // returns null for a superseded generation. The engine takes ownership of the
    // provider (addImageProvider); the core (parented to app) owns the cache + the
    // live-generation the provider reads. Registered now so the seam is live and
    // boot-tested; the QML surfaces (Task 9+) are what consume it. Scheme is
    // `comicreader`, distinct from Reader2's Biblio book reader.
    auto *comicReaderCore = new comicreader::ComicReaderCore(&backendServices);
    engine.rootContext()->setContextProperty(QStringLiteral("ComicReaderCore"), comicReaderCore);
    engine.addImageProvider(QStringLiteral("comicreader"), comicReaderCore->createProvider());

#ifdef COLOSSEUM_CINEMATIC
    // Cinematic Reading: analyses manga pages on this device and serves them to CinematicPlayer.qml.
    // Without its model pack `CinematicReader.available` is false and the manga page offers no button.
    {
        auto *cinematic = new comicreader::CinematicReader(
            QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + QStringLiteral("/cinematic"),
            &backendServices);
        engine.rootContext()->setContextProperty(QStringLiteral("CinematicReader"), cinematic);
        engine.addImageProvider(QStringLiteral("cinematic"), cinematic->createProvider());
    }
#endif

    // image://comiccover/ (2026-08-06 CBZ-in-place arc, Task 3): a fully
    // stateless cover-thumbnail provider for archive-shaped comic rows, which
    // have no loose page file for the library grid to point at. Engine takes
    // ownership via addImageProvider, same as the comicreader provider above.
    engine.addImageProvider(QStringLiteral("comiccover"), new Colosseum::ComicCoverProvider());
    // image://vaultbookcover/ (Vault Slice 17 foundation): stateless bounded EPUB cover decode.
    engine.addImageProvider(QStringLiteral("vaultbookcover"),
                            new Colosseum::VaultBookCoverProvider());

    // ── Vault local-media: the launch pillar (execution plan Slice 8) ──────────
    // LocalLaunch routes a handed-in file (taskbar Open Media…, OS drag-drop,
    // Ctrl+O) to the right reader/player and rejects the unopenable BEFORE any
    // session is created (no dead taskbar tiles). VaultPageStore adapts a local
    // CBZ to ComicReaderShell's injected-store contract so it reads with zero
    // reader edits. C++ decides the route; Main.qml paints the door.
    const QString vaultDir =
        QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
        + QStringLiteral("/vault");
    QDir().mkpath(vaultDir);
    auto *localLaunch = new LocalLaunch(vaultDir, &backendServices);
    engine.rootContext()->setContextProperty(QStringLiteral("LocalLaunch"), localLaunch);
    auto *vaultPageStore = new VaultPageStore(&backendServices);
    engine.rootContext()->setContextProperty(QStringLiteral("VaultPageStore"), vaultPageStore);
    // Biblio PDFs read in the comic reader: install the platform PDF page renderer
    // (Qt PDF on desktop, PdfRenderer on Android) and the PDF page-list store.
    comicreader::setPdfRenderer(&comicreader::renderPdfPage);
    engine.rootContext()->setContextProperty(QStringLiteral("PdfPageStore"),
                                             new PdfPageStore(&backendServices));

    // VaultLibrary — the Vault's single QML façade: the read-model the page + door + shelves
    // paint from, plus the scan/confirm commands. It wraps the rebuildable VaultIndex (SQLite at
    // <vaultDir>/index-v1.sqlite), the cancellable off-thread VaultScanner, and the VaultConfig
    // user-intent store (roots + kind overrides), so QML fires one gesture (addFolder/confirmRoot)
    // and C++ owns the scan/publish threading and multi-step sequence. VaultEnricher is
    // constructed below (UX-uplift S5): census facts still shelve first via the inline
    // static pass, then the instance fills video durations + local artwork.
    auto *vaultIndex = new VaultIndex(vaultDir + QStringLiteral("/index-v1.sqlite"), &backendServices);
    auto *vaultConfig = new VaultConfig(vaultDir, &backendServices);
    auto *vaultIdentity = new VaultIdentity(vaultDir, &backendServices);
    localLaunch->setIdentity(vaultIdentity);
    auto *vaultScanner = new VaultScanner(vaultIndex, vaultIdentity, &backendServices);
    vaultScanner->setDeferComicArchives(true); // Admit chapter archives and established manga groups.
    // Slice 15: VaultLibrary OWNS the VaultWatcher (per-root QFileSystemWatcher + debounce);
    // it needs the identity to build arrival rows identical to the census's.
    // Browse-artwork execution plan, Slice 3 part 2: `vaultDir` is reused as-is — the SAME
    // VaultStoreIo-managed dir vaultConfig/vaultIdentity/vaultIndex already sit under — so
    // VaultLibrary's owned VaultThumbnailer/VaultPosterFetcher (thumbs/, posters/ subdirs) land
    // beside config.json/identity.json/index-v1.sqlite instead of scattering a second cache root.
    auto *vaultLibrary =
        new VaultLibrary(vaultIndex, vaultScanner, vaultConfig, vaultIdentity, vaultDir, &backendServices);
    engine.rootContext()->setContextProperty(QStringLiteral("VaultLibrary"), vaultLibrary);
#ifdef Q_OS_ANDROID
    // "All files access" off must read as away, never as deleted files: tell the engine at
    // startup and every time the app returns to the foreground (the user may have flipped it).
    vaultLibrary->setStorageAccessGranted(platformRuntime->allFilesAccessGranted());
    QObject::connect(platformRuntime, &Colosseum::Platform::Runtime::applicationStateChanged,
                     vaultLibrary, [vaultLibrary, platformRuntime]() {
        if (platformRuntime->foreground())
            vaultLibrary->setStorageAccessGranted(platformRuntime->allFilesAccessGranted());
    });
#endif

    // ── VaultEnricher, the instance the app never constructed (UX-uplift S5) ──────
    // main.cpp used the class's static fact helpers only, so durationSec stayed -1 on
    // every video row and the findLocalArtwork() convention (poster./folder./cover.
    // beside the film) never ran — comics and EPUBs got covers from the census pass,
    // videos never did. The instance owns the durations.json cache (load once here,
    // flush every 20 files) and commits through upsertManyIfRevision on the index
    // owner thread (its own resurrection barrier, commitRowsOnIndexThread), so a slow
    // ffprobe pass can never overwrite newer index data. Lives on the GUI thread;
    // enrich() itself runs on a worker.
    auto *vaultEnricher = new VaultEnricher(vaultIndex, vaultDir, &backendServices);

    auto* vaultShelfEnrichment = new VaultShelfEnrichment(vaultIndex, vaultConfig, vaultLibrary);
    QObject::connect(vaultScanner, &VaultScanner::scanBatchPublished, vaultShelfEnrichment,
                     &VaultShelfEnrichment::enqueue);
    QObject::connect(vaultLibrary, &VaultLibrary::shelfArtworkDemand, vaultShelfEnrichment,
                     &VaultShelfEnrichment::prioritize);
    QObject::connect(vaultLibrary, &VaultLibrary::personalPathsChanging, vaultShelfEnrichment,
                     &VaultShelfEnrichment::pause);
    QObject::connect(vaultShelfEnrichment, &VaultShelfEnrichment::videoReady, vaultLibrary,
                     &VaultLibrary::enqueueProgressiveVideoMatch);
    QObject::connect(&app, &QCoreApplication::aboutToQuit, vaultShelfEnrichment,
                     &VaultShelfEnrichment::stop);

    // Duration and audio tags remain a separate pass after scan and artwork work.
    // While the player/reader is open, defer disk-heavy work until it closes.
    auto vaultSyntheticRoots = [vaultConfig] {
        QSet<QString> paths;
        for (const auto& value : vaultConfig->roots()) {
            const auto root = value.toMap();
            if (root.value(QStringLiteral("synthetic")).toBool())
                paths.insert(root.value(QStringLiteral("path")).toString());
        }
        return paths;
    };
    auto isVaultRootAvailable = [](const QString& path, const QSet<QString>& syntheticRoots,
                                   QHash<QString, bool>& availableRoots) {
        const QString root = VaultLocation::normalize(path);
        auto found = availableRoots.find(root);
        if (found == availableRoots.end())
            found = availableRoots.insert(root, syntheticRoots.contains(root) || QDir(path).exists());
        return found.value();
    };

    bool vaultVideoEnrichInFlight = false;
    bool vaultVideoEnrichRerun = false;
    std::shared_ptr<VaultKit::CancellationToken> vaultVideoEnrichCancel;
    auto runVaultVideoEnrichment = [vaultIndex, vaultEnricher, vaultLibrary, vaultSyntheticRoots,
                                    isVaultRootAvailable, vaultShelfEnrichment,
                                    &vaultVideoEnrichInFlight, &vaultVideoEnrichRerun,
                                    &vaultVideoEnrichCancel]() {
        if (vaultVideoEnrichInFlight) {
            vaultVideoEnrichRerun = true; // one pass at a time; coalesce the later trigger
            return;
        }
        if (vaultIndex->isPreparingPersonalPaths() || vaultLibrary->scanning()
            || vaultShelfEnrichment->busy())
            return; // the current scan or artwork pass restarts enrichment
        if (vaultLibrary->immersive()) {
            vaultVideoEnrichRerun = true; // deferred until the immersive surface closes
            return;
        }
        vaultVideoEnrichRerun = false;
        QList<VaultIndex::FileRow> todo;
        for (const VaultIndex::FileRow& r : vaultIndex->rowsForKind(QStringLiteral("video"))) {
            if (!r.away && r.admissionVerdict == QLatin1String("Admitted")
                && r.durationSec <= 0.0)
                todo.append(r);
        }
        for (const VaultIndex::FileRow& row : vaultIndex->rowsForKind(QStringLiteral("audio"))) {
            if (!row.away && (row.metadataSource.isEmpty() || row.metadataSource == QLatin1String("Audio tags v2")))
                todo.append(row);
        }
        if (todo.isEmpty())
            return;
        vaultVideoEnrichInFlight = true;
        vaultVideoEnrichCancel = std::make_shared<VaultKit::CancellationToken>();
        const auto cancel = vaultVideoEnrichCancel;
        const auto personal = vaultIndex->personalPaths();
        const auto syntheticRoots = vaultSyntheticRoots();
        const quint64 baseRevision = vaultIndex->revision();
        (void)QtConcurrent::run([vaultEnricher, rows = std::move(todo), cancel, personal,
                                syntheticRoots, baseRevision, isVaultRootAvailable]() {
            QList<VaultIndex::FileRow> present;
            QHash<QString, bool> availableRoots;
            for (const auto& row : rows) {
                if (cancel->isCancelled())
                    break;
                if (!personal.excludes(row.path)
                    && isVaultRootAvailable(row.rootPath, syntheticRoots, availableRoots))
                    present.append(row);
            }
            vaultEnricher->enrichSnapshot(present, baseRevision, personal, cancel.get());
        });
    };
    QObject::connect(
        vaultEnricher, &VaultEnricher::enrichmentFinished, vaultLibrary,
        [&vaultVideoEnrichInFlight, &vaultVideoEnrichRerun, &vaultVideoEnrichCancel,
         &runVaultVideoEnrichment]() {
            vaultVideoEnrichInFlight = false;
            vaultVideoEnrichCancel.reset();
            if (vaultVideoEnrichRerun)
                runVaultVideoEnrichment();
        });
    QObject::connect(
        vaultLibrary, &VaultLibrary::immersiveChanged, vaultLibrary,
        [vaultLibrary, &vaultVideoEnrichInFlight, &vaultVideoEnrichRerun,
         &vaultVideoEnrichCancel, &runVaultVideoEnrichment]() {
            if (vaultLibrary->immersive()) {
                if (vaultVideoEnrichCancel) {
                    vaultVideoEnrichRerun = true;
                    vaultVideoEnrichCancel->cancel();
                }
            } else if (!vaultVideoEnrichInFlight && vaultVideoEnrichRerun) {
                runVaultVideoEnrichment();
            }
        });

    QObject::connect(vaultShelfEnrichment, &VaultShelfEnrichment::drained, vaultLibrary,
                     runVaultVideoEnrichment);
    QObject::connect(vaultLibrary, &VaultLibrary::scanningChanged, vaultLibrary,
                     [vaultLibrary, vaultShelfEnrichment, runVaultVideoEnrichment,
                      &vaultVideoEnrichCancel, &vaultVideoEnrichRerun]() {
        if (vaultLibrary->scanning()) {
            vaultShelfEnrichment->beginScan();
            if (vaultVideoEnrichCancel) {
                vaultVideoEnrichRerun = true;
                vaultVideoEnrichCancel->cancel();
            }
        } else {
            runVaultVideoEnrichment();
        }
    });

    // Comic covers still run after the census using the original batch path.
    auto *vaultCoverRetry = new QTimer(vaultLibrary);
    vaultCoverRetry->setSingleShot(true);
    vaultCoverRetry->setInterval(250);
    bool vaultCoverInFlight = false;
    bool vaultCoverRerun = false;
    std::shared_ptr<VaultKit::CancellationToken> vaultCoverCancel;
    auto runVaultCoverEnrichment = [vaultIndex, runVaultVideoEnrichment, vaultSyntheticRoots,
                                    vaultShelfEnrichment, isVaultRootAvailable, vaultCoverRetry,
                                    &vaultCoverInFlight, &vaultCoverRerun, &vaultCoverCancel]() {
        if (vaultCoverInFlight) {
            vaultCoverRerun = true;
            return;
        }
        if (vaultIndex->isPreparingPersonalPaths() || vaultShelfEnrichment->busy())
            return;
        vaultCoverRerun = false;
        // Capture the exact index snapshot this async work is derived from. Any successful
        // scanner publish, watcher reconciliation, away-state change, or other mutation advances
        // the revision and makes this worker's eventual write-back ineligible.
        const quint64 baseRevision = vaultIndex->revision();
        // Only comics still missing a cover — so a re-publish or a re-launch of an already
        // enriched library does no redundant CBZ reads (this returns nothing after the first pass).
        QList<VaultIndex::FileRow> todo;
        for (const VaultIndex::FileRow& r : vaultIndex->rowsForKind(QStringLiteral("comic"))) {
            if (!r.away && r.errorState.isEmpty() && r.coverRef.isEmpty())
                todo.append(r);
        }
        if (todo.isEmpty()) {
            // Duration and audio tags can proceed even if there are no comic covers to read.
            runVaultVideoEnrichment();
            return;
        }
        vaultCoverInFlight = true;
        const auto personal = vaultIndex->personalPaths();
        const auto syntheticRoots = vaultSyntheticRoots();
        const auto cancel = std::make_shared<VaultKit::CancellationToken>();
        vaultCoverCancel = cancel;
        auto *watcher = new QFutureWatcher<QList<VaultIndex::FileRow>>(vaultIndex);
        QObject::connect(
            watcher, &QFutureWatcher<QList<VaultIndex::FileRow>>::finished, vaultIndex,
            [vaultIndex, watcher, baseRevision, runVaultVideoEnrichment, vaultCoverRetry,
             cancel, &vaultCoverInFlight, &vaultCoverRerun, &vaultCoverCancel]() {
                const QList<VaultIndex::FileRow> enriched = watcher->result();
                watcher->deleteLater();
                // Conditional write-back is the resurrection barrier: stale workers cannot
                // reinsert rows after a scanner publish OR a live watcher deletion/replacement.
                const bool committed = !cancel->isCancelled()
                    && vaultIndex->upsertManyIfRevision(enriched, baseRevision);
                vaultCoverInFlight = false;
                vaultCoverCancel.reset();
                if (!committed || vaultCoverRerun)
                    vaultCoverRetry->start();
                // Run duration and audio tags after the comic cover commit.
                if (committed) runVaultVideoEnrichment();
            });
        watcher->setFuture(QtConcurrent::run([rows = std::move(todo), personal, syntheticRoots,
                                             cancel, isVaultRootAvailable]() {
            QList<VaultIndex::FileRow> out;
            out.reserve(rows.size());
            QHash<QString, bool> availableRoots;
            for (VaultIndex::FileRow r : rows) {
                if (cancel->isCancelled())
                    break;
                if (personal.excludes(r.path)
                    || !isVaultRootAvailable(r.rootPath, syntheticRoots, availableRoots)
                    || cancel->isCancelled() || personal.excludesPhysical(r.path)
                    || !QFileInfo::exists(r.path))
                    continue;
                if (cancel->isCancelled())
                    break;
                VaultEnricher::applyComicFacts(r, VaultEnricher::readComicFacts(r.path));
                out.append(r);
            }
            return out;
        }));
    };
    const auto cancelVaultEnrichment = [&vaultCoverCancel, &vaultVideoEnrichCancel]() {
        if (vaultCoverCancel) vaultCoverCancel->cancel();
        if (vaultVideoEnrichCancel) vaultVideoEnrichCancel->cancel();
    };
    QObject::connect(vaultLibrary, &VaultLibrary::personalPathsChanging, vaultCoverRetry,
                     cancelVaultEnrichment);
    // Leave at most the current file probe in flight during normal shutdown.
    QObject::connect(&app, &QCoreApplication::aboutToQuit, vaultCoverRetry,
                     [vaultCoverRetry, cancelVaultEnrichment]() {
        vaultCoverRetry->stop();
        cancelVaultEnrichment();
    });
    QObject::connect(vaultLibrary, &VaultLibrary::personalPathsChanged, vaultCoverRetry,
                     [vaultCoverRetry]() { vaultCoverRetry->start(); });
    QObject::connect(vaultIndex, &VaultIndex::personalPathsPrepared, vaultCoverRetry,
                     [vaultCoverRetry](bool success) {
        if (success) vaultCoverRetry->start();
    });
    QObject::connect(vaultScanner, &VaultScanner::publicationFinished, vaultShelfEnrichment,
                     [vaultShelfEnrichment](bool, bool, bool) { vaultShelfEnrichment->refresh(); });
    QObject::connect(vaultLibrary, &VaultLibrary::liveArrival, vaultShelfEnrichment,
                     &VaultShelfEnrichment::refresh);
    QObject::connect(vaultScanner, &VaultScanner::indexPublished, vaultLibrary,
                     [runVaultCoverEnrichment]() { runVaultCoverEnrichment(); });
    QObject::connect(vaultShelfEnrichment, &VaultShelfEnrichment::drained, vaultLibrary,
                     runVaultCoverEnrichment);
    QObject::connect(vaultCoverRetry, &QTimer::timeout, vaultLibrary, runVaultCoverEnrichment);
    QObject::connect(vaultLibrary, &VaultLibrary::liveArrival, vaultCoverRetry,
                     [vaultCoverRetry]() { vaultCoverRetry->start(); });
    // Enrich an already-indexed library once at boot too, so covers appear on a relaunch
    // without re-adding the folder (a fresh index published this run enriches via the signal).
    vaultShelfEnrichment->refresh();
    runVaultCoverEnrichment();

    // A single StreamServer owns playback, downloads and the readers.
    auto *stream = new StreamServer(&backendServices);
#ifdef Q_OS_ANDROID
    stream->setForegroundProbe([platformRuntime]() { return platformRuntime->foreground(); });
#endif
    engine.rootContext()->setContextProperty(QStringLiteral("Stream"), stream);
#if defined(COLOSSEUM_CINEMATIC) && !defined(COLOSSEUM_ANDROID_NUVIO_BACKEND)
    // Cinematic Reading plays a volume out of its torrent, page by page.
    engine.rootContext()->setContextProperty(QStringLiteral("VolumeStream"),
        new MangaTankoban::MangaVolumeStream(stream,
            QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + QStringLiteral("/cinematic-volumes"), &backendServices));
#endif
    // Warm the desktop helper after launch. Android starts it only on demand.
    if (!vinylV1OfflineBoot)
        QTimer::singleShot(3000, stream, [stream]() { stream->warmUp(); });

    auto *audiobooks = new AudiobookDownloader(dlNam, stream, &backendServices);
    engine.rootContext()->setContextProperty(QStringLiteral("Audiobooks"), audiobooks);
#ifndef COLOSSEUM_ANDROID_NUVIO_BACKEND
    // Listen to an audiobook out of its torrent, before (and without) downloading it.
    engine.rootContext()->setContextProperty(QStringLiteral("AudiobookStreams"), new AudiobookStream(stream,
        QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/audiobooks/streams.json"), &backendServices));
    // Read a book without keeping it: from LibGen, or out of its torrent.
    engine.rootContext()->setContextProperty(QStringLiteral("BookStreams"), new BookStream(stream, dlNam,
        QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + QStringLiteral("/books"), &backendServices));
#endif
#ifdef COLOSSEUM_CAVAALIGN
    auto *narration = new LiveNarration(&backendServices);
    QObject::connect(stream, &StreamServer::audiobookProgress, narration, &LiveNarration::streamProgress);
    engine.rootContext()->setContextProperty(QStringLiteral("ReadAlong"), narration);
#ifdef COLOSSEUM_UNIX_READER
    engine.rootContext()->setContextProperty(QStringLiteral("BuiltinReader4"), true);
#endif
    installPlutoPaper(engine);
#endif
    auto *audiobookMatcher = new AudiobookRecordingMatcher(&backendServices);
    engine.rootContext()->setContextProperty(QStringLiteral("AudiobookRecordingMatcher"), audiobookMatcher);

#if defined(COLOSSEUM_HAVE_DLNA)
    // ── DLNA MediaServer (Arc 71): project the Vault + audiobooks into an immutable
    // snapshot and serve it over pupnp as the top-bar `dlnaSharing` door. The library
    // rebuilds off the owners; the server only ever reads published snapshots, so pupnp
    // worker threads never touch a QObject. A saved enabled=true restarts sharing at
    // launch; aboutToQuit tears it down (byebye + UpnpFinish) before any owner dies. ──
    // The server is constructed BEFORE the library on purpose: backendServices deletes its
    // children in creation order, so the server (whose teardown still reads a snapshot) dies
    // while the library behind its provider is alive. The provider also holds the library
    // weakly and serves an empty tree once it is gone.
    auto *dlnaServer = new DlnaServer(&backendServices);
    auto *dlnaLibrary =
        new DlnaLibrary(vaultIndex, vaultConfig, audiobooks, vaultLibrary, &backendServices);
    {
        // Continue the persisted SystemUpdateID lineage so TVs see a monotonic id.
        QSettings settings;
        dlnaLibrary->setInitialSystemUpdateId(
            settings.value(QStringLiteral("dlnaSharing/systemUpdateId")).toUInt());
    }
    {
        // Cheap thread-safe cover hook: the enricher's adopted poster (coverRef file:/// URL)
        // or an already-grabbed VaultThumbnailer still. Read-only over the shared cache dir;
        // a second thumbnailer instance never spawns ffmpeg through cachedThumbPath.
        auto *dlnaThumbs = new VaultThumbnailer(vaultDir, &backendServices);
        dlnaLibrary->setCoverResolver([dlnaThumbs](const VaultIndex::FileRow& row) {
            if (row.coverRef.startsWith(QLatin1String("file:///")))
                return QUrl(row.coverRef).toLocalFile();
            return dlnaThumbs->cachedThumbPath(row.path, row.size, row.mtimeMs);
        });
    }
    // The projection only runs while sharing is wanted, so Vault churn costs nothing when off.
    auto syncDlnaLibrary = [dlnaLibrary, dlnaServer]() {
        if (dlnaServer->enabled())
            dlnaLibrary->start();
        else
            dlnaLibrary->stop();
    };
    QObject::connect(dlnaServer, &DlnaServer::enabledChanged, dlnaLibrary, syncDlnaLibrary);
    syncDlnaLibrary();
    dlnaServer->setSnapshotProvider([weakLibrary = QPointer<DlnaLibrary>(dlnaLibrary)] {
        if (weakLibrary)
            return weakLibrary->snapshot();
        static const std::shared_ptr<const DlnaSnapshot> empty = [] {
            auto snap = std::make_shared<DlnaSnapshot>();
            DlnaContainer root;
            root.id = QStringLiteral("0");
            root.parentId = QStringLiteral("-1");
            root.title = QStringLiteral("Colosseum");
            root.upnpClass = QStringLiteral("object.container.storageFolder");
            snap->containers.insert(root.id, root);
            return std::shared_ptr<const DlnaSnapshot>(std::move(snap));
        }();
        return empty;
    });
    QObject::connect(dlnaLibrary, &DlnaLibrary::snapshotChanged, dlnaServer,
                     &DlnaServer::handleSnapshotChanged);
    engine.rootContext()->setContextProperty(QStringLiteral("dlnaSharing"), dlnaServer);
    if (!vinylV1OfflineBoot)
        dlnaServer->maybeStartFromSettings();
    QObject::connect(&app, &QCoreApplication::aboutToQuit, dlnaServer,
                     [dlnaServer]() { dlnaServer->stopForQuit(); });
#endif

    // ── Tankorent engine (Phase 2 — books consume it) ───────────────────────
    // One engine per job (spec 2026-07-13): Stremio keeps watch-now; this
    // embedded libtorrent engine owns download-to-keep. BookTorrents is its
    // first consumer — it lazy-start()s the engine on the first book download,
    // so an idle app still touches no network (born-asleep, 4fbb1c2). Manga
    // volumes join in Phase 3. Session/resume state under Colosseum's OWN
    // appdata; download-and-stop seeding posture (pause 1 s after seeding).
    const QString torrentEngineDir =
        QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
        + QStringLiteral("/torrent-engine");
    QDir().mkpath(torrentEngineDir);
    auto *torrentEngine = new TorrentEngine(torrentEngineDir, &backendServices);
#if defined(Q_OS_ANDROID) || defined(Q_OS_WIN)
    auto *audiobookEngine = new AudiobookTorrentEngineAdapter(torrentEngine, audiobooks);
    audiobooks->setTorrentTransport(new AudiobookTorrentTransport(audiobookEngine, audiobooks));
#endif
    torrentEngine->setGlobalSeedingRules(0.f, 1);
    DownloadBandwidth::instance().bindTorrentEngine(torrentEngine, [torrentEngine](int bytesPerSecond) {
        torrentEngine->setGlobalSpeedLimits(bytesPerSecond, -1);
    });

    // Book torrents shelf (Biblio): federated indexer search + engine-fed single-file pull.
    // searchNam = pinned + UA-stamped + UNCACHED CachingNam (live seeder counts, no stale
    // cache); torrentEngine carries the download bytes. pinnedHosts/ipv4ByHost include the
    // 3 indexers.
    auto *searchNam = new CachingNam(pinnedHosts, pinStore, &backendServices, /*useCache=*/false);

    // Comics keeps one public reader/download identity (`Comics`) while privately
    // composing torrent search + archive download with its proven extraction/index.
    auto *comics = new ComicDownloader(dlNam, searchNam, torrentEngine, &backendServices);
    engine.rootContext()->setContextProperty(QStringLiteral("Comics"), comics);
    if (qEnvironmentVariableIsSet("COLOSSEUM_COMIC_DLTEST"))
        comics->selfTest(qEnvironmentVariable("COLOSSEUM_COMIC_DLTEST"));

    // Data-vault adoption Slice 2 (2026-08-22): each of the four catalogue seams below
    // resolves its db through the SAME ladder MalCatalog's constructor always used —
    // relative dev path, then applicationDirPath()/../../ — before falling back to the
    // per-user AppData vault directory that CatalogVaultClient (Slice 1, 085c1b0) keeps
    // fresh from the public Colosseum-Data GitHub release. A name that resolves via the
    // dev ladder is "dev-overridden": CatalogVaultClient never fetches it (see
    // setManagedNames below), so a dev machine with all four data/*.db files present
    // behaves byte-identically to before this slice — the vault client does no network
    // work at all in that case.
    const QString catalogVaultDir =
        QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
        + QStringLiteral("/catalog-vault");
    struct CatalogPathResolution { QString path; bool devOverridden; };
    auto resolveCatalogPath = [&catalogVaultDir](const QString& relDevPath,
                                                  const QString& assetName) {
        QString path = relDevPath;
        bool exists = QFileInfo::exists(path);
        if (!exists) {
            const QString beside = QCoreApplication::applicationDirPath()
                                   + QStringLiteral("/../../") + relDevPath;
            if (QFileInfo::exists(beside)) { path = beside; exists = true; }
        }
        if (exists)
            return CatalogPathResolution{path, true};
        return CatalogPathResolution{catalogVaultDir + QLatin1Char('/') + assetName, false};
    };

    const CatalogPathResolution comicsRes =
        resolveCatalogPath(QStringLiteral("data/comics_catalog.db"), QStringLiteral("comics_catalog.db"));
    const CatalogPathResolution malRes =
        resolveCatalogPath(QStringLiteral("data/mal_catalog.db"), QStringLiteral("mal_catalog.db"));
    const CatalogPathResolution tankobanRes =
        resolveCatalogPath(QStringLiteral("data/tankoban_catalog.db"), QStringLiteral("tankoban_catalog.db"));
    const CatalogPathResolution imdbRes =
        resolveCatalogPath(QStringLiteral("data/imdb_catalog.db"), QStringLiteral("imdb_catalog.db"));

    QUrl contentEndpoint;
#ifdef COLOSSEUM_CONTENT_API_URL
    contentEndpoint = QUrl(QStringLiteral(COLOSSEUM_CONTENT_API_URL));
#endif
    // Opt-in loopback qualification of the actual app, never the daily profile.
    // No arbitrary remote origin, visible window, default IPC or account override.
    const QString testCatalogueOrigin = qEnvironmentVariable("COLOSSEUM_TEST_CATALOGUE_ORIGIN");
    if (!testCatalogueOrigin.isEmpty()) {
        const QUrl testOrigin(testCatalogueOrigin);
        const bool isolatedFixture = isolatedAppData
            && qEnvironmentVariable("COLOSSEUM_APPDATA_TAG").startsWith(QLatin1String("i05-static-"))
            && qEnvironmentVariable("COLOSSEUM_LANISTA_PIPE").startsWith(QLatin1String("i05-static-"))
            && qEnvironmentVariableIntValue("COLOSSEUM_LANISTA_DRIVE") == 1
            && qEnvironmentVariable("QT_QPA_PLATFORM") == QLatin1String("offscreen");
        if (!isolatedFixture || !testOrigin.isValid() || testOrigin.scheme() != QLatin1String("http")
            || testOrigin.host() != QLatin1String("127.0.0.1") || testOrigin.port() <= 0
            || !testOrigin.userInfo().isEmpty() || !testOrigin.path().isEmpty()
            || !testOrigin.query().isEmpty() || !testOrigin.fragment().isEmpty())
            qFatal("Invalid isolated static catalogue qualification origin");
        contentEndpoint = testOrigin;
        if (qEnvironmentVariableIntValue("COLOSSEUM_TEST_CATALOGUE_OFFLINE") == 1) {
            // The fixture controller stops its own listener before this run.
            const QNetworkProxy offlineProxy(QNetworkProxy::HttpProxy,
                testOrigin.host(), quint16(testOrigin.port()));
            QNetworkProxy::setApplicationProxy(offlineProxy);
            catalogNam->setProxy(offlineProxy);
            qInfo("I05_OFFLINE process HTTP proxy points at the stopped fixture listener");
        }
        QObject::connect(catalogNam, &QNetworkAccessManager::finished, &backendServices,
            [](QNetworkReply* reply) {
                qInfo().noquote() << "I05_NETWORK" << reply->url().host() << reply->url().path()
                    << reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
            });
    }
    const bool contentApiConfigured = contentEndpoint.isValid() && !contentEndpoint.isEmpty()
        && contentEndpoint.userInfo().isEmpty() && contentEndpoint.query().isEmpty()
        && contentEndpoint.fragment().isEmpty() && (contentEndpoint.scheme() == QLatin1String("https")
            || (contentEndpoint.scheme() == QLatin1String("http")
                && (contentEndpoint.host() == QLatin1String("127.0.0.1") || contentEndpoint.host() == QLatin1String("localhost"))));
    // A configured API owns catalogue delivery, including upgrades retaining old DBs.
    // Existing local files are preserved but cannot shadow server revisions.

    // Availability-first SQLite catalogue (spec 2026-07-17): read-only seam; the db
    // is pipeline-deployed to data/ (cwd = repo root) on dev machines, vault-fed elsewhere.
    auto *comicsCatalog = new ComicsCatalog(contentApiConfigured ? QString() : comicsRes.path, &backendServices);
    engine.rootContext()->setContextProperty(QStringLiteral("ComicsCatalog"), comicsCatalog);

    // Baked MyAnimeList catalog (genre-page revival 2026-07-18): same doctrine —
    // read-only seam, script-built db in data/, dormant when absent (live ladder runs).
    auto *malCatalog = new MalCatalog(contentApiConfigured ? QString() : malRes.path, &backendServices);
    engine.rootContext()->setContextProperty(QStringLiteral("MalCatalog"), malCatalog);
    manga->setMangaCatalogueLookup([malCatalog](int id) { return malCatalog->mangaById(id); });
    const auto mangaCoverLookup = [malCatalog](const QString &seriesId) {
        const int id = TankoyomiSeriesMatcher::catalogueMalId(seriesId);
        if (id <= 0) return QString();
        return malCatalog->mangaById(id).value(QStringLiteral("images")).toMap()
            .value(QStringLiteral("jpg")).toMap().value(QStringLiteral("large_image_url")).toString();
    };
    downloads->setSeriesCoverLookup(mangaCoverLookup);

    // Baked Tankoban volume catalogue (catalogue-independence Slice 1, 2026-08-20): same
    // doctrine as MalCatalog — read-only seam, script-built db in data/, dormant when absent.
    auto *tankobanCatalog = new TankobanCatalog(tankobanRes.path, &backendServices);
#ifdef COLOSSEUM_CONTENT_API_URL
    tankobanCatalog->configureRemote(catalogNam, contentEndpoint,
                                    catalogVaultDir + QStringLiteral("/tankoban_remote_v1.json"));
#endif
    engine.rootContext()->setContextProperty(QStringLiteral("TankobanCatalog"), tankobanCatalog);
    vaultLibrary->setImportMangaIdentityCatalogue(malCatalog);
    auto* imdbCatalog = new ImdbCatalog(contentApiConfigured ? QString() : imdbRes.path, &backendServices);
    engine.rootContext()->setContextProperty(QStringLiteral("ImdbCatalog"), imdbCatalog);
    vaultLibrary->setImdbCatalog(imdbCatalog);
    // Audiobooks are served per query; no whole-catalogue download into the profile.
    // A local SQLite is explicitly opt-in for development and offline qualification.
    auto* audiobookCatalog = new AudiobookCatalog(qEnvironmentVariable("COLOSSEUM_AUDIOBOOK_CATALOG_PATH"), &backendServices);
    engine.rootContext()->setContextProperty(QStringLiteral("AudiobookCatalog"), audiobookCatalog);
    audiobooks->setCoverLookup([audiobookCatalog](const QString &workId, const QString &recordingId) {
        const auto work = audiobookCatalog->work(workId);
        QString cover = work.value(QStringLiteral("coverUrl")).toString();
        for (const auto &value : work.value(QStringLiteral("recordings")).toList()) {
            const auto recording = value.toMap();
            const auto recordingCover = recording.value(QStringLiteral("coverUrl")).toString();
            if (recordingCover.isEmpty()) continue;
            if (!recordingId.isEmpty() && recording.value(QStringLiteral("id")).toString() == recordingId)
                return recordingCover;
            if (cover.isEmpty()) cover = recordingCover;
        }
        return cover;
    });

    if (contentApiConfigured) {
        comicsCatalog->configureRemote(catalogNam, contentEndpoint, catalogVaultDir + QStringLiteral("/comics_api_v1.json"));
        malCatalog->configureRemote(catalogNam, contentEndpoint, catalogVaultDir + QStringLiteral("/mal_api_v1.json"));
        imdbCatalog->configureRemote(catalogNam, contentEndpoint, catalogVaultDir + QStringLiteral("/imdb_api_v1.json"));
        audiobookCatalog->configureRemote(catalogNam, contentEndpoint, catalogVaultDir + QStringLiteral("/audiobooks_api_v1.json"));
    }
    auto* sourceContent = new SourceContentStore(&backendServices);
    // Universe presentation data is versioned with the native pages that use it.
    sourceContent->configure(nullptr, {}, {},
                             QDir::current().filePath(QStringLiteral("assets/content-starter/bundle.json")));
    sourceContent->configureArtwork(engine.networkAccessManager(),
        QUrl(QStringLiteral("https://colosseum-universe-art.colosseum-watchparty-relay.workers.dev")),
        QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation) + QStringLiteral("/universe-artwork"),
        QDir::current().filePath(QStringLiteral("assets/content-starter/universe-art.json")));
    engine.addImageProvider(QStringLiteral("universe-art"), new UniverseArtworkImageProvider(sourceContent));
    engine.rootContext()->setContextProperty(QStringLiteral("Content"), sourceContent);

    auto *vaultIdentifier = new VaultIdentifier(vaultIndex, comicsCatalog, malCatalog,
                                                 imdbCatalog, &backendServices);
    vaultLibrary->setIdentifier(vaultIdentifier);

    // CatalogVaultClient (Slice 1) only manages the names that did NOT resolve via a
    // dev-machine override above. On Hemanth's dev machine, all four data/*.db files are
    // present, so this list — and the client's network work — is empty.
    QStringList catalogManagedNames;
    if (!comicsRes.devOverridden) catalogManagedNames << QStringLiteral("comics_catalog.db");
    if (!malRes.devOverridden) catalogManagedNames << QStringLiteral("mal_catalog.db");
    if (!tankobanRes.devOverridden) catalogManagedNames << QStringLiteral("tankoban_catalog.db");
    if (!imdbRes.devOverridden) catalogManagedNames << QStringLiteral("imdb_catalog.db");

    // Data-vault Slice 4 (2026-08-22) fix: this used to pass `{}` for apiBaseUrl, which
    // is an EXPLICIT empty QString, not "omitted" — C++ default arguments only apply when
    // the parameter is left out entirely, so the header's real default
    // (https://api.github.com/repos/kingoftheseas56/Colosseum-Data, CatalogVaultClient.h)
    // was silently discarded and every fetchManifest() request hit a bare "/releases/latest"
    // URL. On a dev machine (all four data/*.db present) this never showed: checkAndFetch()
    // takes the zero-network devOverridden branch before ever building a request. Caught
    // live in Slice 4's first-launch runtime session (an empty AppData + no reachable
    // data/ never fetched at all — WAIT_TIMEOUT on catalogVaultState.fetching==true).
    auto *catalogVaultClient = new CatalogVaultClient(catalogNam, catalogVaultDir,
        QStringLiteral("https://api.github.com/repos/kingoftheseas56/Colosseum-Data"), &backendServices);
    // API builds never recover from outages by downloading a whole catalogue
    // through GitHub REST. Empty is an explicitly managed empty set.
#ifdef COLOSSEUM_CONTENT_API_URL
    catalogManagedNames.clear();
#endif
    catalogVaultClient->setManagedNames(catalogManagedNames);
    // This follows validated configuration, never request health: API outages must
    // keep using cached/local Tankoban data without reviving the GitHub bulk download.
    catalogVaultClient->setTankobanApiEnabled(tankobanCatalog->remoteEnabled());
    engine.rootContext()->setContextProperty(QStringLiteral("CatalogVault"), catalogVaultClient);

    // aboutToReplace fires synchronously right before a fresh download is renamed over an
    // existing target — the matching catalog closes its SQLite handle in that instant so
    // the Windows rename can succeed. databaseUpdated fires right after, so the catalog
    // reopens at the (now current) path and starts answering queries again. Both are
    // effectively no-ops for a dev-overridden catalog, since CatalogVaultClient never
    // fetches that name (excluded from setManagedNames above).
    QObject::connect(catalogVaultClient, &CatalogVaultClient::aboutToReplace, &app,
                     [comicsCatalog, malCatalog, tankobanCatalog, imdbCatalog](const QString& name) {
        if (name == QStringLiteral("comics_catalog.db")) comicsCatalog->closeForSwap();
        else if (name == QStringLiteral("mal_catalog.db")) malCatalog->closeForSwap();
        else if (name == QStringLiteral("tankoban_catalog.db")) tankobanCatalog->closeForSwap();
        else if (name == QStringLiteral("imdb_catalog.db")) imdbCatalog->closeForSwap();
    });
    QObject::connect(catalogVaultClient, &CatalogVaultClient::databaseUpdated, &app,
                     [comicsCatalog, malCatalog, tankobanCatalog, imdbCatalog](const QString& name, const QString& path) {
        if (name == QStringLiteral("comics_catalog.db")) comicsCatalog->reopen(path);
        else if (name == QStringLiteral("mal_catalog.db")) malCatalog->reopen(path);
        else if (name == QStringLiteral("tankoban_catalog.db")) tankobanCatalog->reopen(path);
        else if (name == QStringLiteral("imdb_catalog.db")) imdbCatalog->reopen(path);
    });

    // A failed pass (an offline first launch, a transfer that died while the app was in the
    // background) used to stay failed until the next app start, leaving Discover empty with no
    // trace in the log. The client schedules nothing itself (its contract), so the retry lives
    // here: 30 s, doubling, five tries per run.
    auto *catalogVaultRetry = new QTimer(catalogVaultClient);
    catalogVaultRetry->setSingleShot(true);
    QObject::connect(catalogVaultRetry, &QTimer::timeout,
                     catalogVaultClient, &CatalogVaultClient::checkAndFetch);
    const auto catalogVaultAttempts = std::make_shared<int>(0);
    QObject::connect(catalogVaultClient, &CatalogVaultClient::fetchFailed, &app,
                     [catalogVaultRetry, catalogVaultAttempts](const QString& name, const QString& error) {
        qWarning("[catalog-vault] fetch failed (%s): %s", qUtf8Printable(name), qUtf8Printable(error));
        if (*catalogVaultAttempts >= 5) return;
        catalogVaultRetry->start(30000 << (*catalogVaultAttempts)++);
    });
    QObject::connect(catalogVaultClient, &CatalogVaultClient::allFresh, &app,
                     [catalogVaultAttempts](const QString&) { *catalogVaultAttempts = 0; });

    // Kick once, off the cold-launch critical path — never blocks boot. A no-op (zero
    // network) when every catalog is dev-overridden, per the comment above.
    QTimer::singleShot(0, catalogVaultClient, [catalogVaultClient] { catalogVaultClient->checkAndFetch(); });

#if !defined(Q_OS_ANDROID)
    // Agent Visibility Phase 2, Slice F1-Bridge: the live, app-owned Vault forensic
    // projection (F1-Core). Composes vaultLibrary only (F0's named safe seam,
    // docs/visibility/vault-forensic-owner-thread.md §10) — no second SQLite
    // connection, no writer. Parented to &app like every other Vault object (F0 §1),
    // so it shares vaultLibrary's GUI-thread lifetime; wired into LanistaServer below.
    VaultForensics vaultForensicsStorage(vaultLibrary, &app);
    auto *vaultForensics = &vaultForensicsStorage;
#endif

    // BiblioCatalog Discover/Explore keyless daily refresh service (spec
    // 2026-08-01, plan 2026-08-03 Task 4): a writable per-user SQLite cache
    // (unlike the pipeline-deployed read-only catalogues above), refreshed at
    // most once a local day from Apple Books + Open Library. Construction
    // never blocks startup: a prior day's cached snapshot (if any) is already
    // browsable through BiblioCatalog.ready/discoverPage before the first
    // network reply lands, and refreshIfDue() is fire-and-forget. The refresh
    // coordinator is started after first paint below: its synchronous
    // SQLite/enqueue bookkeeping does not belong on the cold-launch path.
    const QString biblioCatalogPath =
        QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
        + QStringLiteral("/catalog/biblio-v1.sqlite");
    auto *biblioCatalog = new BiblioCatalog(biblioCatalogPath, nullptr, &backendServices);
    engine.rootContext()->setContextProperty(QStringLiteral("BiblioCatalog"), biblioCatalog);
    vaultIdentifier->setBookCatalogLookup(biblioCatalog,
        [biblioCatalog](const QString &title, const QString &author) {
            return biblioCatalog->vaultWorkMatches(title, author);
        }, [biblioCatalog](const QString &title, const QString &author, const QString &filenameTitle) {
            return biblioCatalog->onlineWorkMatches(title, author, filenameTitle);
        }, [biblioCatalog](const BiblioIdentityCandidate &candidate) {
            return biblioCatalog->retainVaultWork(candidate);
        });
    vaultLibrary->setBookIdentityDisplay([biblioCatalog](const QString &id, const QString &title) {
        if (!id.startsWith(QLatin1String("biblio:")))
            return QVariantMap{};
        for (const auto &work : biblioCatalog->vaultWorkMatches(title, QString()).candidates)
            if (QStringLiteral("biblio:") + work.canonicalId == id)
                return QVariantMap{{QStringLiteral("author"), work.author}};
        return QVariantMap{};
    });
    QObject::connect(biblioCatalog, &BiblioCatalog::vaultLookupFinished,
                     vaultIdentifier, &VaultIdentifier::retryBookCatalog);
    QObject::connect(biblioCatalog, &BiblioCatalog::revisionChanged,
                     vaultIdentifier, &VaultIdentifier::retryBookCatalog);
    QObject::connect(biblioCatalog, &BiblioCatalog::vaultIdentityIndexReady,
                     vaultIdentifier, &VaultIdentifier::retryBookCatalog);
    QObject::connect(biblioCatalog, &BiblioCatalog::vaultIdentityIndexReady,
                     vaultLibrary, &VaultLibrary::refreshBookCatalog);

    auto *bookTorrents = new BookTorrents(searchNam, torrentEngine, &backendServices);
    engine.rootContext()->setContextProperty(QStringLiteral("BookTorrents"), bookTorrents);

    // Tankorent searches for audiobook releases. Audiobooks owns their downloads.
    auto *audiobookTorrents = new AudiobookTorrents(searchNam, &backendServices);
    engine.rootContext()->setContextProperty(QStringLiteral("AudiobookTorrents"), audiobookTorrents);

    // Tankoban "volume mode" façade exposed to QML as `TankobanVolumes` (Task 8).
    // ONE object composes the whole volume lifecycle: Nyaa search over the pinned
    // uncached searchNam, per-volume download through the shared TorrentEngine
    // (wrapped in a queued IMangaTorrentEngine adapter built inside), the
    // WeebCentral chapter-pack fallback + synopsis enrichment over the plain
    // dlNam, and ingestion into a durable local index under AppDataLocation.
    auto *tankobanVolumes = new MangaTankobanService(searchNam, dlNam, torrentEngine, QString(), &backendServices);
    tankobanVolumes->setSeriesCoverLookup(mangaCoverLookup);
    engine.rootContext()->setContextProperty(QStringLiteral("TankobanVolumes"), tankobanVolumes);
    if (qEnvironmentVariableIsSet("COLOSSEUM_TANKOBAN_DLTEST")) {
        // Honest end-to-end self-test (Task 11). Spec:
        //   "<magnet-or-infohash>|<seriesId>|<seriesTitle>|<volumeNumber>".
        // Drives search-cache-bypassed download → ingest → index and exits 0 on
        // ready pages / 2 on any failure (240 s backstop). Mirrors the
        // COLOSSEUM_COMIC_DLTEST / COLOSSEUM_TORRENT_DLTEST self-test idiom above.
        // Never runs unless the env var is set (an idle app touches no network).
        tankobanVolumes->runDownloadSelfTest(
            qEnvironmentVariable("COLOSSEUM_TANKOBAN_DLTEST"));
    }

    if (qEnvironmentVariableIsSet("COLOSSEUM_COMIC_PACK_DLTEST")) {
        // Honest end-to-end self-test (Task 11) for the Tankorent Comic
        // shared-infohash pack-selection transport. Spec:
        //   "<scenario>|<magnet>|<fixture-id>[|<fixture-id2>]"
        // scenario in {single, issues, shared, restart}. Drives the REAL
        // production downloadTorrentEdition() path against a legal loopback
        // seeder (tests/comic_torrent_pack_seed_harness.cpp), prints
        // "COMIC_PACK_<SCENARIO>_DONE pages=<n> [groups=<n>]" and exits 0, or
        // "[comic-pack-dltest] FAIL <reason>" and exits 2. Mirrors the
        // COLOSSEUM_TANKOBAN_DLTEST self-test idiom above. Never runs unless
        // the env var is set.
        comics->runPackSelfTest(qEnvironmentVariable("COLOSSEUM_COMIC_PACK_DLTEST"));
    }

    if (qEnvironmentVariableIsSet("COLOSSEUM_ABB_DLTEST")) {
        const QString spec = qEnvironmentVariable("COLOSSEUM_ABB_DLTEST");   // "<pairKey>|<infoHash>"
        const int bar = spec.lastIndexOf(QChar('|'));
        if (bar > 0) audiobooks->selfTest(spec.left(bar), spec.mid(bar + 1));
    }

    // Dev smoke: which book-torrent indexers still work? Runs on the SAME pinned +
    // UA-stamped + UNCACHED NAM production uses, so a slow-but-alive indexer isn't
    // falsely declared dead by an unpinned IPv6 stall. Ends on searchFinished.
    if (qEnvironmentVariableIsSet("COLOSSEUM_TORRENT_SEARCHTEST")) {
        auto *smokeNam = new CachingNam(pinnedHosts, pinStore, &backendServices, /*useCache=*/false);
        auto *svc = new TankorentSearchService(smokeNam, &backendServices);
        svc->selfTest(qEnvironmentVariable("COLOSSEUM_TORRENT_SEARCHTEST"));
        QTimer::singleShot(45000, &app, &QCoreApplication::quit);   // hard backstop only
    }
    if (qEnvironmentVariableIsSet("COLOSSEUM_TORRENT_DLTEST")) {
        // Book lane: "<infoHash>|<title>". Comics end-to-end lane:
        // "<infoHash>|<series title>|<edition title>" -> archive -> extract -> localPages.
        const QStringList a = qEnvironmentVariable("COLOSSEUM_TORRENT_DLTEST").split(QChar('|'));
        if (a.size() == 3) {
            comics->selfTestTorrent(a[0], a[1], a[2]);
        } else if (a.size() == 2) {
            auto* dl = new BookTorrentDownloader(torrentEngine, &backendServices);
            dl->selfTest(a[0], a[1]);
        }
        QTimer::singleShot(240000, &app, []() {   // >= live gate's 240s DHT wait
            qWarning() << "[bt-dl] FAIL timeout — no DONE/FAIL after 240s";
            QCoreApplication::exit(2);            // honest failing verdict, never a silent exit-0 green
        });
    }

    // Cast session state exposed to QML as `Cast`. Network discovery/control is the
    // later backend; this slice gives the player real device/session state today.
    auto *cast = new CastStore(&backendServices);
    engine.rootContext()->setContextProperty(QStringLiteral("Cast"), cast);

    // Current-player video download state exposed to QML as `Download`.
    auto *download = new DownloadStore(&backendServices);
    engine.rootContext()->setContextProperty(QStringLiteral("Download"), download);
    if (qEnvironmentVariableIsSet("COLOSSEUM_VIDEOQ_SELFTEST"))
        download->selfTest(qEnvironmentVariable("COLOSSEUM_VIDEOQ_SELFTEST"));

    // Unified downloads read-model exposed to QML as `LocalDownloads` — the
    // Downloads page renders this; every mutation still routes to the owning
    // backend (Downloads / Books / Comics / Download).
    auto *localDownloads = new LocalDownloads(downloads, books, comics, download,
                                              tankobanVolumes, &backendServices);
    engine.rootContext()->setContextProperty(QStringLiteral("LocalDownloads"), localDownloads);

    // OS-facing download progress seam. Android owns the notification/service
    // implementation; Colosseum publishes only the unified active-job snapshot.
    auto *platformDownloads = new Colosseum::Platform::BackgroundDownloadBridge(
        localDownloads, &app);
    engine.rootContext()->setContextProperty(
        QStringLiteral("PlatformDownloads"), platformDownloads);

#ifdef Q_OS_ANDROID
    const auto syncVideoForeground = [platformRuntime, platformDownloads, stream, download]() {
        const bool foreground = platformRuntime->foreground();
        platformDownloads->setForeground(foreground);
        const bool backgroundAllowed = platformDownloads->backgroundHostReady();
        const bool videoDownloadAllowed = backgroundAllowed && platformDownloads->videoRunningCount() > 0;
        if (foreground) {
            stream->setForeground(true);
            stream->setBackgroundDownloadsActive(videoDownloadAllowed);
            download->setForeground(true);
            download->setBackgroundExecutionAllowed(backgroundAllowed);
        } else {
            // Grant the backend before resumed resolution can ask for a route.
            if (videoDownloadAllowed) stream->setBackgroundDownloadsActive(true);
            download->setBackgroundExecutionAllowed(backgroundAllowed);
            download->setForeground(false);
            // Withdraw OS permission only after HTTP partials have been parked.
            if (!videoDownloadAllowed) stream->setBackgroundDownloadsActive(false);
            stream->setForeground(false);
        }
        // Completion/cancel can precede the service's asynchronous startup.
        // Release the download route even when no OS lease was ever granted.
        if (platformDownloads->videoRunningCount() == 0) stream->stopFetchDemand();
    };
    QObject::connect(platformRuntime,
                     &Colosseum::Platform::Runtime::applicationStateChanged,
                     stream, syncVideoForeground);
    QObject::connect(platformDownloads,
                     &Colosseum::Platform::BackgroundDownloadBridge::hostStateChanged,
                     stream, syncVideoForeground, Qt::QueuedConnection);
    QObject::connect(platformDownloads,
                     &Colosseum::Platform::BackgroundDownloadBridge::changed,
                     stream, syncVideoForeground, Qt::QueuedConnection);
    syncVideoForeground();
#endif

    // Slice 18 — the synthetic downloads root: derives VaultIndex::FileRows from
    // Colosseum's own download backbones (videos + CBZ comics + CBZ tankoban
    // volumes + epub/pdf books) so the Vault shelves them as ONE quiet, pre-
    // confirmed trusted root. The path is a logical identifier (the rows come
    // from the backbones, NOT a filesystem scan), pinned under AppData.
    auto *vaultDownloadsRoot = new VaultDownloadsRoot(download, books, comics,
                                                      tankobanVolumes, &backendServices);
    const QString vaultDownloadsRootPath =
        QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
        + QStringLiteral("/downloads");
    vaultLibrary->setDownloadsRoot(vaultDownloadsRoot, vaultDownloadsRootPath);
    // Heal stale derived Vault rows once per process after every download backbone is wired.
    QTimer::singleShot(0, vaultLibrary, [vaultLibrary]() { vaultLibrary->republishAtBoot(); });

    // Extension registry (Stremio-protocol addons) exposed to QML as `Extensions`.
    // Spec: Brotherhood docs/superpowers/specs/2026-07-05-colosseum-extensions-store-design.md.
    // Shares the plain uncached NAM — manifests are small JSON, never cache-served.
    auto *extensions = new ExtensionsStore(dlNam, &backendServices);
    TankoyomiComics::bind(downloads, comics, extensions, dlNam);
    engine.rootContext()->setContextProperty(QStringLiteral("Extensions"), extensions);
    const auto updateMangaTorrentConsent = [extensions, tankobanVolumes] {
        tankobanVolumes->setNyaaEnabled(extensions->tankorentMangaEnabled());
    };
    updateMangaTorrentConsent();
    QObject::connect(extensions, &ExtensionsStore::changed, tankobanVolumes, updateMangaTorrentConsent);
    // Tankorent's site files follow the add-on: installed or enabled fetches
    // them (search then runs on this device), removed or disabled deletes them.
    auto *tankorentSites = new TankorentSiteSync(dlNam, TankorentSiteCatalog::defaultDirectory(), extensions);
    const auto syncTankorentSites = [extensions, tankorentSites] {
        for (const auto &item : extensions->installed()) {
            const auto row = item.toMap();
            if (row.value(QStringLiteral("id")).toString() == QLatin1String("colosseum.well.indexers")
                && row.value(QStringLiteral("enabled")).toBool()) {
                tankorentSites->sync(QUrl(row.value(QStringLiteral("transportUrl")).toString()));
                return;
            }
        }
        tankorentSites->clear();
    };
    QTimer::singleShot(0, extensions, syncTankorentSites);
    QObject::connect(extensions, &ExtensionsStore::changed, tankorentSites, syncTankorentSites);
    // Screens run installed site files through this (Biblio's AudioBookBay editions).
    engine.rootContext()->setContextProperty(QStringLiteral("TankorentSites"),
        new TankorentSiteBridge(dlNam, TankorentSiteCatalog::defaultDirectory(), &backendServices, tankorentSites));
    const auto sourceEnabled = [extensions](const QString &id) {
        for (const auto &item : extensions->installed()) {
            const auto row = item.toMap();
            if (row.value(QStringLiteral("id")).toString() == id
                && row.value(QStringLiteral("enabled")).toBool())
                return true;
        }
        return false;
    };
    comics->setSourceEnabledCheck([extensions] {
        return extensions->tankorentGetComicsEnabled();
    });
    // LibGen's addresses, its waiting page and how to read the download links
    // all come from its Tankorent site file, so a moved mirror is an add-on update.
    BookDownloader::setSource({
        [extensions](const QString &md5) {
            QList<QUrl> pages;
            if (!extensions->tankorentLibgenEnabled()
                || !QRegularExpression(QStringLiteral("^[a-f0-9]{32}$")).match(md5).hasMatch())
                return pages;
            const auto site = TankorentSiteCatalog::load(TankorentSiteCatalog::defaultDirectory())
                                  .value(QStringLiteral("libgen"));
            if (!site.engineSupports() || site.links != QLatin1String("direct") || site.resolve.idPath.isEmpty())
                return pages;
            const QString path = TankorentSiteParse::fillTemplate(
                site.resolve.idPath, {{QStringLiteral("id"), md5}}, true);
            for (const QString &mirror : site.mirrors) {
                const QUrl page = QUrl(mirror).resolved(QUrl(path));
                if (page.isValid() && site.hostAllowed(page))
                    pages.append(page);
            }
            return pages;
        },
        [](const QByteArray &html, const QUrl &page) {
            const auto site = TankorentSiteCatalog::load(TankorentSiteCatalog::defaultDirectory())
                                  .value(QStringLiteral("libgen"));
            return TankorentSiteParse::directLinks(site, html, page);
        }});
    audiobooks->setSourceEnabledCheck([extensions] {
        return extensions->tankorentAbbEnabled();
    });
    audiobooks->setTankorentEnabledCheck([sourceEnabled] {
        return sourceEnabled(QStringLiteral("colosseum.well.indexers"));
    });
    auto *vinylAlbumTorrents = new VinylAlbumTorrents(new TankorentSearchService(searchNam, &backendServices),
        torrentEngine, download, [sourceEnabled] { return sourceEnabled(QStringLiteral("colosseum.well.indexers")); },
        &backendServices);
    vinylAlbumTorrents->setLedgerPath(instanceAppData + QStringLiteral("/vinyl/album-downloads.json"));
    engine.rootContext()->setContextProperty(QStringLiteral("VinylAlbumTorrents"), vinylAlbumTorrents);
#ifdef COLOSSEUM_NUVIO_PLUGINS
    const QString nuvioDirectory = instanceAppData + QStringLiteral("/extensions/nuvio");
    auto *nuvioRepos = new NuvioRepositoryStore(nuvioDirectory, NuvioNetwork::getRepositoryAsset,
                                               &backendServices);
#ifdef Q_OS_ANDROID
    const auto workerPath = QStringLiteral("android:private-nuvio-service");
#else
    auto workerPath = QCoreApplication::applicationDirPath() + QStringLiteral("/colosseum-nuvio-host");
#ifdef Q_OS_WIN
    workerPath += QStringLiteral(".exe");
#endif
#endif
    auto *nuvioSources = new NuvioSourceResolver(nuvioRepos, workerPath, &backendServices);
    engine.rootContext()->setContextProperty(QStringLiteral("NuvioRepos"), nuvioRepos);
    engine.rootContext()->setContextProperty(QStringLiteral("NuvioSources"), nuvioSources);
#endif

    // dev harness: COLOSSEUM_OPEN_EXTENSIONS=1 boots straight into the store, so
    // smoke runs exercise the page Loader (QML errors only surface on activation).
    engine.rootContext()->setContextProperty(
        QStringLiteral("DevOpenExtensions"),
        qEnvironmentVariableIsSet("COLOSSEUM_OPEN_EXTENSIONS"));
    // dev harness: COLOSSEUM_STREAMS_SELFTEST="movie|tt0816692" runs the multi-
    // extension stream ask headlessly at boot and logs row counts per extension.
    engine.rootContext()->setContextProperty(
        QStringLiteral("DevStreamsSelfTest"),
        qEnvironmentVariable("COLOSSEUM_STREAMS_SELFTEST"));
    // dev harness: COLOSSEUM_CATALOG_SELFTEST="movies" logs a tab's rows (house +
    // extension shelves) headlessly at boot.
    engine.rootContext()->setContextProperty(
        QStringLiteral("DevCatalogSelfTest"),
        qEnvironmentVariable("COLOSSEUM_CATALOG_SELFTEST"));
    // dev harness: COLOSSEUM_OPEN_WORLD="Theatre" boots straight into a world.
    engine.rootContext()->setContextProperty(
        QStringLiteral("DevOpenWorld"),
        qEnvironmentVariable("COLOSSEUM_OPEN_WORLD"));
    // dev harness: COLOSSEUM_OPEN_UNIVERSE="starwars" boots straight into a universe.
    engine.rootContext()->setContextProperty(
        QStringLiteral("DevOpenUniverse"),
        qEnvironmentVariable("COLOSSEUM_OPEN_UNIVERSE"));
    // bakeoff harness (long-strip reader bakeoff, spec 2026-07-15): point
    // COLOSSEUM_BAKEOFF_STRIP at an extracted fixture page directory and the shell
    // boots a page-only MangaReader over those exact bytes. Adapter only — the
    // production reader component and its scroll behavior are untouched.
    {
        const QString bakeoffDir = qEnvironmentVariable("COLOSSEUM_BAKEOFF_STRIP");
        QVariantList bakeoffPages;
        if (!bakeoffDir.isEmpty()) {
            QDir dir(bakeoffDir);
            const QStringList names = dir.entryList(
                QStringList() << QStringLiteral("*.jpg") << QStringLiteral("*.jpeg")
                              << QStringLiteral("*.png") << QStringLiteral("*.webp"),
                QDir::Files, QDir::Name);
            int idx = 0;
            for (const QString& name : names) {
                QVariantMap page;
                page[QStringLiteral("index")] = idx++;
                page[QStringLiteral("url")] =
                    QUrl::fromLocalFile(dir.absoluteFilePath(name)).toString();
                page[QStringLiteral("group")] = -1;
                bakeoffPages.append(page);
            }
            qInfo() << "[bakeoff] strip fixture pages:" << bakeoffPages.size()
                    << "from" << bakeoffDir;
        }
        engine.rootContext()->setContextProperty(
            QStringLiteral("DevBakeoffStripPages"), bakeoffPages);
    }
    // dev harness: COLOSSEUM_SUBS_SELFTEST="movie|tt0111161" logs subtitle rows
    // per source (multi-well proof) headlessly at boot.
    engine.rootContext()->setContextProperty(
        QStringLiteral("DevSubsSelfTest"),
        qEnvironmentVariable("COLOSSEUM_SUBS_SELFTEST"));

    // Live TV / DVR player state exposed to QML as `Live`.
    auto *live = new LiveStore(&backendServices);
    engine.rootContext()->setContextProperty(QStringLiteral("Live"), live);

    // Shared background-work spine: ONE coordinator (one worker) for every adopted
    // offline-analysis producer. The registry is the QML-facing activity/control surface
    // and is bound to the same scheduler so pause/resume cannot terminate in presentation.
    auto *backgroundWork = new work::BackgroundWorkCoordinator(1, &backendServices);
    auto *backgroundActivity = new work::BackgroundActivityRegistry(&backendServices);
    backgroundActivity->setCoordinator(backgroundWork);
    engine.rootContext()->setContextProperty(QStringLiteral("BackgroundActivity"),
                                             backgroundActivity);

    // Foreground-priority governor: direct user input gets a 350 ms latency-sensitive
    // lease; immersive player/reader ownership dominates as Suspended. One reasoned
    // pressure signal fans out to every adopted background seam.
    auto *foregroundPriority = new work::ForegroundPriorityGovernor(350, &backendServices);
    app.installEventFilter(foregroundPriority);
    engine.rootContext()->setContextProperty(QStringLiteral("ForegroundPriority"),
                                             foregroundPriority);
    QObject::connect(foregroundPriority, &work::ForegroundPriorityGovernor::pressureChanged,
                     &app, [backgroundWork, biblioCatalog,
                            vaultLibrary,
                            catalogVaultClient](int pressure) {
        work::Pressure nativePressure = work::Pressure::Normal;
        if (pressure >= work::ForegroundPriorityGovernor::Suspended)
            nativePressure = work::Pressure::Suspended;
        else if (pressure >= work::ForegroundPriorityGovernor::LatencySensitive)
            nativePressure = work::Pressure::LatencySensitive;
        backgroundWork->setPressure(nativePressure);

        const bool foregroundBusy = pressure >= work::ForegroundPriorityGovernor::LatencySensitive;
        const bool immersive = pressure >= work::ForegroundPriorityGovernor::Suspended;
        biblioCatalog->setForegroundPriorityActive(foregroundBusy);
        biblioCatalog->setBackgroundWorkSuspended(immersive);
        vaultLibrary->setImmersive(foregroundBusy);
        catalogVaultClient->setForegroundPressure(pressure);
    });

    // Watch-room / together backbone exposed to QML as `Room`. This first slice is
    // local and in-process, but it carries the participant/chat/sync model the
    // network transport will publish later.
    auto *room = new RoomStore(&backendServices);
    engine.rootContext()->setContextProperty(QStringLiteral("Room"), room);

    // Watch Party Slice 2: source eligibility is a separate, read-only decision seam.
    // The existing local RoomStore remains untouched; no room/network/account behavior
    // is adopted here. Player 1 asks this object only for a credential-free descriptor.
    auto *watchPartySource = new Colosseum::WatchParty::SourceInspector(&backendServices);
    engine.rootContext()->setContextProperty(QStringLiteral("WatchPartySource"),
                                             watchPartySource);

    // Watch Party Slice 3: narrow Player 1 timeline synchronization policy. It starts
    // inactive and owns neither room transport nor account/session state; later room
    // integration feeds it authoritative timeline state and consumes explicit commands.
    auto *watchPartySync = new Colosseum::WatchParty::PlayerSyncController(&backendServices);
    engine.rootContext()->setContextProperty(QStringLiteral("WatchPartySync"),
                                             watchPartySync);

    // Watch Party Slice 6: QML-facing room/UI coordinator. The production account bridge
    // is created after AccountRuntime and ownership is transferred into this controller;
    // until then only the accountless guest flow exists. The service endpoint is
    // deployment configuration, never room/shared state.
    auto *watchPartyUi = new Colosseum::WatchParty::UiController(watchPartySync, &backendServices);
    const QUrl watchPartyUrl = Colosseum::WatchParty::ServiceEndpoint::configuredUrl();
    if (!watchPartyUi->configureServiceUrl(watchPartyUrl))
        qWarning() << "[watch-party] ignored invalid service endpoint";
    engine.rootContext()->setContextProperty(QStringLiteral("WatchPartyUi"),
                                             watchPartyUi);

#if !defined(Q_OS_ANDROID)
    auto *windowMode = new WindowModeStore(&app);
    if (vinylV1OfflineBoot && !vinylV1FixtureViewport.isEmpty()
        && !windowMode->configureStartupViewport(vinylV1FixtureViewport, vinylV1FixtureScreen)) {
        qCritical("Vinyl V1 fixture viewport could not be configured before shell initialization.");
        return 2;
    }
    engine.rootContext()->setContextProperty(QStringLiteral("WindowMode"), windowMode);
#endif

    // Playback power-inhibit exposed to QML as `Power`, matching Harbor's play-only
    // OS/display sleep prevention.
    auto *power = new PowerStore(&backendServices);
    engine.rootContext()->setContextProperty(QStringLiteral("Power"), power);

    // Efficiency gate: auto-play this local file through the app's REAL player on startup. Both
    // backends are then measured inside the same application, playing the same file, through the
    // same session machinery - the only difference being which engine draws. That removes every
    // asymmetry a synthetic side-by-side introduces (the previous attempt compared a bare lab
    // harness against a probe window that decoded without ever painting).
    engine.rootContext()->setContextProperty(QStringLiteral("DevAbbaClip"),
                                             qEnvironmentVariable("COLOSSEUM_ABBA_CLIP"));

    // Whether THIS PROCESS actually booted on D3D11 - a boot fact, not a build flag or a saved
    // setting. False in a stock build (nothing linked in) and false whenever COLOSSEUM_PLAYER2 was
    // unset at launch, so QML can never route playback into a backend this process cannot render.
#ifdef COLOSSEUM_PLAYER2
    // Available only when the process ACTUALLY booted on D3D11. Reporting true on an OpenGL boot is
    // what made Player 2 take a playback it could never render (2026-07-25).
    engine.rootContext()->setContextProperty(QStringLiteral("Player2Available"), bootPlayer2);
#else
    engine.rootContext()->setContextProperty(QStringLiteral("Player2Available"), false);
#endif

#if defined(Q_OS_WIN) || (defined(Q_OS_LINUX) && !defined(Q_OS_ANDROID))
    engine.rootContext()->setContextProperty(QStringLiteral("NativeTheatreVideoAvailable"),
                                             MpvItem::nativeVideoAvailable());
#endif

    // Build edition identity (1.1.9 no-account edition): surfaces the compiled
    // edition to QML and diagnostics so edition-specific behavior and future
    // update targeting have one authoritative in-process source.
#ifdef COLOSSEUM_NO_ACCOUNT_EDITION
    engine.rootContext()->setContextProperty(QStringLiteral("ColosseumEdition"),
                                             QStringLiteral("no-account"));
#else
    engine.rootContext()->setContextProperty(QStringLiteral("ColosseumEdition"),
                                             QStringLiteral("standard"));
#endif

    // Account + personal-profile runtime (Bundle 8C adoption, 2026-08-16).
    // AccountRuntime owns the personal store runtime, which is now the SOLE
    // owner/binder of the Progress/Collection/SearchHistory/AudioPairing context
    // properties (plus ProfilePreferences/ProfileHistory/ProfileContext and the
    // AccountController/AccountRecoveryKey surfaces). Boot starts sealed behind
    // the onboarding gate; the user's choice (create account / continue local)
    // rebinds to the adopted account profile or the legacy stores exactly as
    // designed. Replaces the four raw store constructions this block used to
    // hold — the split-brain risk of two owners binding the same QML names is
    // closed by construction.
    // Vinyl uses the existing canonical local identity and profile-owned stores.
    // Register checkpoint callbacks before AccountRuntime installs store shutdown writers.
    int vinylResolutionDelayMs = 0;
#if defined(COLOSSEUM_ENABLE_VINYL_TEST_FIXTURES) && !defined(Q_OS_ANDROID)
    vinylResolutionDelayMs = VinylTestProfileController(instanceAppData, {}, {}).resolutionDelayMs();
#endif
    auto *vinylLocalSource = new VinylLocalSource(vaultIdentity, &backendServices, vinylResolutionDelayMs);
    qmlRegisterType<VinylBackendSession>("Colosseum.Vinyl", 1, 0, "VinylBackendSession");
    qmlRegisterType<VinylLyricsService>("Colosseum.Vinyl", 1, 0, "VinylLyricsService");
    qmlRegisterType<VinylGeniusService>("Colosseum.Vinyl", 1, 0, "VinylGeniusService");
    qmlRegisterType<VinylRecommendationService>("Colosseum.Vinyl", 1, 0, "VinylRecommendationService");
    QObject::connect(&app, &QCoreApplication::aboutToQuit,
                     vinylLocalSource, &VinylLocalSource::shuttingDown);
    // Prefer the assembled app's helper/runtime; source-tree launches retain an
    // explicit resource-root fallback. Never resolve Python through PATH.
    const auto vinylBundledHelper = QDir(QCoreApplication::applicationDirPath()).absoluteFilePath("scripts/vinyl/provider.py");
    auto *vinylProvider = new VinylProvider(
        vinylV1OfflineBoot ? vinylV1FixtureHelper :
            (QFileInfo::exists(vinylBundledHelper) ? vinylBundledHelper :
                QDir(startupLayout->resourceRoot.isEmpty() ? QDir::currentPath() : startupLayout->resourceRoot)
                    .absoluteFilePath("scripts/vinyl/provider.py")), &backendServices);
    QObject::connect(&app, &QCoreApplication::aboutToQuit,
                     vinylProvider, &VinylProvider::shuttingDown);
    VinylResolverAddon *vinylResolver = nullptr;
    if (Colosseum::vinylLiveEnabled() && VinylResolverAddon::supported()) {
        vinylResolver = new VinylResolverAddon(
            dlNam, QDir(instanceAppData).filePath(QStringLiteral("extensions/yt-dlp")),
            VinylResolverAddon::manifestUrl(), VinylResolverAddon::publicKey(), &backendServices);
        extensions->registerVinylPackages(VinylResolverAddon::manifestUrl().toString(),
            [vinylResolver] { return vinylResolver->version(); },
            [vinylResolver] { vinylResolver->install(); },
            [vinylResolver] { vinylResolver->uninstall(); });
        QObject::connect(vinylResolver, &VinylResolverAddon::changed,
                         extensions, &ExtensionsStore::vinylPackageChanged);
        QObject::connect(vinylResolver, &VinylResolverAddon::installationFinished,
                         extensions, &ExtensionsStore::vinylInstallationFinished);
        if (!vinylV1OfflineBoot) vinylResolver->startAutoUpdates();
    }
    if (!vinylV1OfflineBoot) {
        vinylProvider->setResolverArchive([vinylResolver] {
            return vinylResolver ? vinylResolver->archivePath() : QString();
        });
    }
#ifdef Q_OS_ANDROID
    vinylProvider->setCatalogueTransport([vinylResolver](QObject *owner, const QByteArray &request,
                                                       std::function<void(QByteArray)> done) {
        AndroidVinylResolver::catalogueRequest(owner, request, std::move(done),
            vinylResolver ? vinylResolver->archivePath() : QString());
    });
#endif
    auto *vinylCatalogueSource = new VinylCatalogueSource(vinylLocalSource, vinylProvider, nullptr, &backendServices);
    auto *accountRuntime = new AccountRuntime(&backendServices);
    auto *vaultProfileStores = accountRuntime->profileStores();
    // Biblio saves its exact book card before starting either acquisition lane.
    // Read the current profile at intake; persist the art with the job, not the profile.
    const auto bookCoverLookup = [vaultProfileStores](const QString &title, const QString &author) {
        const auto *collection = vaultProfileStores->collectionStore();
        if (!collection || title.isEmpty()) return QString();
        QString cover;
        for (const auto &value : collection->items(QStringLiteral("biblio"))) {
            const auto entry = value.toMap();
            const auto book = entry.value(QStringLiteral("payload")).toMap().value(QStringLiteral("book")).toMap();
            if (book.isEmpty() || entry.value(QStringLiteral("title")).toString() != title
                || book.value(QStringLiteral("author")).toString() != author) continue;
            QString candidate = entry.value(QStringLiteral("cover")).toString();
            if (candidate.isEmpty()) candidate = book.value(QStringLiteral("coverUrl")).toString();
            if (candidate.isEmpty()) continue;
            if (!cover.isEmpty() && cover != candidate) return QString();
            cover = candidate;
        }
        return cover;
    };
    books->setCoverLookup(bookCoverLookup);
    bookTorrents->setCoverLookup(bookCoverLookup);
    QObject::connect(vaultProfileStores, &ProfileStoreRuntime::storesAboutToChange,
                     vaultLibrary, &VaultLibrary::cancelDuplicateImport);
    vaultLibrary->setImportCopyProgressGuard([vaultProfileStores](const QString& id, const QString& path) {
        const auto* progress = vaultProfileStores->progressStore();
        const auto& profile = vaultProfileStores->activeProfile();
        if (!progress || !progress->healthy() || profile.kind() == ProfilePaths::Kind::Sealed)
            return false;
        for (const auto& kind : {QStringLiteral("video"), QStringLiteral("book"), QStringLiteral("comic"),
                                 QStringLiteral("manga"), QStringLiteral("audiobook"), QStringLiteral("music")}) {
            if (!progress->get(kind, id).isEmpty())
                return false;
        }
        if (progress->watchedMark(id) != 0
            || !progress->get(QStringLiteral("audiobook"), QStringLiteral("vault-audiobook:") + id).isEmpty())
            return false;
        if (VaultKit::kindForFile(path) != VaultKit::MediaKind::Book)
            return true;

        const auto bookKey = BookStores::keyFor(path);
        BookStores::ScopedStore activeReader;
        if (profile.kind() != ProfilePaths::Kind::LegacyLocal)
            activeReader.useProfileRoot(profile.profileRoot());
        for (const auto& name : {QStringLiteral("progress.json"), QStringLiteral("bookmarks.json"),
                                 QStringLiteral("annotations.json")}) {
            if (activeReader.readStore(name).contains(bookKey) || BookStores::readStore(name).contains(bookKey))
                return false;
        }
        return true;
    });
#ifdef COLOSSEUM_RATINGS_REVIEWS_TESTING
    std::unique_ptr<ProfilePreferencesStore> ratingsReviewsFixturePreferences;
    std::unique_ptr<RatingsReviewsTaggedFixtureAdapter> ratingsReviewsFixtureA;
    std::unique_ptr<RatingsReviewsTaggedFixtureAdapter> ratingsReviewsFixtureB;
    std::unique_ptr<RatingsReviewsTaggedFixtureAdapter> ratingsReviewsFixtureSpoilerBlocked;
    if (qEnvironmentVariable("COLOSSEUM_APPDATA_TAG")
        == QLatin1String("ratings-reviews-delivery-fixture")) {
        // This is the sole assembled-app writer seam in Package 1.  It is
        // isolated by both compile flag and exact AppData tag; daily launches
        // never register any Ratings/Reviews adapter.
        auto *delivery = accountRuntime->ratingsReviewsDelivery();
        const auto hook = RatingsReviewsConversionTestHook::syntheticDomains();
        ratingsReviewsFixturePreferences = std::make_unique<ProfilePreferencesStore>(
            QDir(instanceAppData).filePath(QStringLiteral("ratings-reviews-fixture-preferences.ini")),
            hook);
        const auto mapA = RatingsReviewsConversionMap::recommended(
            QStringLiteral("fixture-a"), QStringLiteral("fixture-halfpoint-v1"), 1, hook);
        const auto mapB = RatingsReviewsConversionMap::recommended(
            QStringLiteral("fixture-b"), QStringLiteral("fixture-halfpoint-v1"), 1, hook);
        if (!mapA || !mapB
            || !ratingsReviewsFixturePreferences->ratingsReviewsConversionMapsHealthy()
            || (!ratingsReviewsFixturePreferences->hasRatingsReviewsProviderOrder()
                && !ratingsReviewsFixturePreferences->setRatingsReviewsProviderOrder(
                    RatingsReviewsConversionMap::canonicalProviderIds()))
            || (!ratingsReviewsFixturePreferences->hasRatingsReviewsDefaultRatingDestinations()
                && !ratingsReviewsFixturePreferences->setRatingsReviewsDefaultRatingDestinations(
                    {QStringLiteral("fixture-a"), QStringLiteral("fixture-b")}))
            || (!ratingsReviewsFixturePreferences->hasRatingsReviewsDefaultReviewDestinations()
                && !ratingsReviewsFixturePreferences->setRatingsReviewsDefaultReviewDestinations(
                    {QStringLiteral("fixture-a")}))
            || (!ratingsReviewsFixturePreferences->ratingsReviewsConversionMap(QStringLiteral("fixture-a"))
                && !ratingsReviewsFixturePreferences->setRatingsReviewsConversionMap(*mapA))
            || (!ratingsReviewsFixturePreferences->ratingsReviewsConversionMap(QStringLiteral("fixture-b"))
                && !ratingsReviewsFixturePreferences->setRatingsReviewsConversionMap(*mapB))) {
            qWarning() << "Ratings/Reviews tagged fixture preferences could not be seeded";
        } else {
            delivery->setFixturePreferencesForTests(ratingsReviewsFixturePreferences.get());
            ratingsReviewsFixtureA = std::make_unique<RatingsReviewsTaggedFixtureAdapter>();
            ratingsReviewsFixtureB = std::make_unique<RatingsReviewsTaggedFixtureAdapter>(true);
            ratingsReviewsFixtureSpoilerBlocked = std::make_unique<RatingsReviewsTaggedFixtureAdapter>();
            RatingsReviewsDeliveryProviderCapability full;
            full.connected = true;
            full.connectionGeneration = 1;
            full.ratingCapable = true;
            full.reviewCapable = true;
            full.spoilerMetadata = true;
            delivery->setFixtureProviderForTests(
                QStringLiteral("fixture-a"), full, ratingsReviewsFixtureA.get());
            RatingsReviewsDeliveryProviderCapability unknown = full;
            unknown.reviewCapable = false;
            delivery->setFixtureProviderForTests(
                QStringLiteral("fixture-b"), unknown, ratingsReviewsFixtureB.get());
            RatingsReviewsDeliveryProviderCapability spoilerBlocked = full;
            spoilerBlocked.spoilerMetadata = false;
            delivery->setFixtureProviderForTests(
                QStringLiteral("fixture-spoiler-blocked"), spoilerBlocked,
                ratingsReviewsFixtureSpoilerBlocked.get());
            delivery->enableTaggedFixtureMappingForTests({
                QStringLiteral("theatre"), QStringLiteral("series"),
                QStringLiteral("fixture-provider-read-series")});
        }
    }
#endif
    accountRuntime->setDownloadSource(localDownloads);
    accountRuntime->setExtensionsStore(extensions);
    accountRuntime->prepareForQml(&engine);

    HomeServerServiceOptions homeServerOptions;
#ifdef Q_OS_ANDROID
    homeServerOptions.android = true;
    homeServerOptions.videoDecodeCapabilities = platformRuntime->videoDecodeCapabilities();
#endif
    auto *homeServers = new HomeServerService(homeServerOptions, &backendServices);
    engine.rootContext()->setContextProperty(QStringLiteral("HomeServers"), homeServers);
    auto bindHomeServerProfile = [accountRuntime, homeServers] {
        const auto &profile = accountRuntime->profileStores()->activeProfile();
        if (profile.kind() == ProfilePaths::Kind::Sealed) {
            homeServers->deactivate();
            return;
        }
        const QString root = profile.kind() == ProfilePaths::Kind::LegacyLocal
            ? accountRuntime->profileStores()->legacyStorage().devicePrivateProfileRoot()
            : profile.profileRoot();
        auto *progress = accountRuntime->profileStores()->progressStore();
        homeServers->activate(profile.profileId(), root, homeServerProgressBridge(progress));
        if (progress) {
            const auto generation = homeServers->profileGeneration();
            QObject::connect(progress, &ProgressStore::syncedEntryApplied, homeServers,
                [homeServers, generation](const QString &kind, const QString &id) {
                    if (generation == homeServers->profileGeneration()) homeServers->progressEntryApplied(kind, id);
                });
            QObject::connect(progress, &ProgressStore::videoProgressRecorded, homeServers,
                [homeServers](const QString &id) { homeServers->syncProgress(id); });
            QObject::connect(progress, &ProgressStore::watchStateChanged, homeServers,
                [homeServers] { homeServers->syncProgress(); });
        }
    };
    QObject::connect(accountRuntime->profileStores(), &ProfileStoreRuntime::storesAboutToChange,
                     homeServers, &HomeServerService::deactivate);
    QObject::connect(accountRuntime->profileStores(), &ProfileStoreRuntime::storesChanged,
                     homeServers, bindHomeServerProfile);
    bindHomeServerProfile();

    auto *ratingsReviewsIdentity = new ColosseumTitleIdentityRegistry(QString(), &backendServices);
    // Persist learned provider-id pivots (kitsu:/mal:… → tt…) under the tagged
    // AppData root; the tag re-rooting applied earlier keeps isolated test
    // sessions from touching the daily profile's learned unions.
    {
        const QString unionsDir = QStandardPaths::writableLocation(
            QStandardPaths::AppDataLocation) + QStringLiteral("/ratings-reviews");
        if (QDir().mkpath(unionsDir))
            ratingsReviewsIdentity->setAliasUnionsPath(
                unionsDir + QStringLiteral("/alias-unions-v1.json"));
    }
    auto *ratingsReviewsProviderRead = new RatingsReviewsProviderReadProjection(&backendServices);
    auto *ratingsReviewsController = new RatingsReviewsController(
        accountRuntime->profileStores(), ratingsReviewsIdentity,
        ratingsReviewsProviderRead, &backendServices, accountRuntime->ratingsReviewsDelivery());
    engine.rootContext()->setContextProperty(
        QStringLiteral("RatingsReviewsIdentity"), ratingsReviewsIdentity);
    engine.rootContext()->setContextProperty(
        QStringLiteral("CollectionsIdentity"), ratingsReviewsIdentity);
    engine.rootContext()->setContextProperty(
        QStringLiteral("NamedCollectionsProfileScope"), accountRuntime->profileStores());
    engine.rootContext()->setContextProperty(
        QStringLiteral("RatingsReviewsController"), ratingsReviewsController);
    engine.rootContext()->setContextProperty(
        QStringLiteral("ratingsReviewsDeliveryState"),
        accountRuntime->ratingsReviewsDelivery());
#ifdef COLOSSEUM_RATINGS_REVIEWS_TESTING
    const QString ratingsReviewsFixture =
        qEnvironmentVariable("COLOSSEUM_APPDATA_TAG")
                == QLatin1String("ratings-reviews-delivery-fixture")
            ? qEnvironmentVariable("COLOSSEUM_RR_PROVIDER_FIXTURE") : QString();
    engine.rootContext()->setContextProperty(
        QStringLiteral("RatingsReviewsProviderFixture"), ratingsReviewsFixture);
#endif

    // Reader2 private JSON follows the same profile lifecycle as the account-owned
    // stores. The runtime emits storesAboutToChange before destroying the old owner;
    // Reader2Bridge uses that window to flush/scrub QML,
    // and seal the old route before storesChanged installs the next profile root.
    reader2Bridge->bindProfileStoreRuntime(accountRuntime->profileStores());
    auto *bookmarkStores = accountRuntime->profileStores();
    const auto bindComicBookmarks = [comicReaderCore, bookmarkStores, instanceAppData] {
        const auto &profile = bookmarkStores->activeProfile();
        if (profile.kind() == ProfilePaths::Kind::Sealed) {
            comicReaderCore->setBookmarkStorePath({});
            return;
        }
        const auto root = profile.usesLegacySettings() ? instanceAppData : profile.profileRoot();
        comicReaderCore->setBookmarkStorePath(QDir(root).filePath(QStringLiteral("comic-reader-bookmarks.ini")));
    };
    QObject::connect(bookmarkStores, &ProfileStoreRuntime::storesAboutToChange, comicReaderCore,
                     [comicReaderCore] { comicReaderCore->setBookmarkStorePath({}); });
    QObject::connect(bookmarkStores, &ProfileStoreRuntime::storesChanged, comicReaderCore, bindComicBookmarks);
    bindComicBookmarks();

    // Arc 39 restores chapter mode. The 2026-08-20 one-time chapter purge is
    // intentionally retired: future boots must preserve <AppData>/manga and kind:"manga"
    // progress because those are live product data again. The migration implementation
    // remains in-tree as historical/tested code, but production no longer invokes it.

    // Watch Party account bridge (arc 03): signed-in identity + bearer stay native.
    // UiController owns the bridge it dereferences, so its teardown cannot outlive
    // a shorter-lived local unique_ptr. Identity changes still close authenticated sessions.
    watchPartyUi->setOwnedAccountBridge(accountRuntime->createWatchPartyAccountBridge());
    QObject::connect(accountRuntime->controller(), &AccountController::signedIn,
                     watchPartyUi, &Colosseum::WatchParty::UiController::handleAccountIdentityChanged);
    QObject::connect(accountRuntime->controller(), &AccountController::signedOut,
                     watchPartyUi, &Colosseum::WatchParty::UiController::handleAccountIdentityChanged);

    auto *audioPairing = accountRuntime->profileStores()->audioPairingStore();

    // (Deleted 2026-08-07 with BookBridge: two setters that handed the retired bridge the
    // audiobook library + pairing store. Nothing read them — the reader takes `AudioPairing`
    // straight as a context property, see qml/reader2/ReaderShell.qml:310-314.)

    // Read-along auto-attach (Task 12): when an audiobook finishes downloading from a
    // book's page, the downloader writes the pairing under the reader's bookId itself —
    // no pairing UI. Same store instance QML uses, so the reader's Audio tab reads it.
    audiobooks->setPairing(audioPairing);

    // (SearchHistory is owned + bound by the account runtime's profile stores above.)

    // System clipboard for QML — the sources sheet's copy-magnet button (spec 2026-07-08).
    auto *clipboard = new ClipboardHelper(&backendServices);
    engine.rootContext()->setContextProperty(QStringLiteral("Clipboard"), clipboard);

    // Open-sessions model exposed to QML as `Sessions` - the OS-shell's switcher state
    // (which surfaces are open, which is active, each one's saved-state blob).
    auto *sessions = new SessionStore(&backendServices);
    engine.rootContext()->setContextProperty(QStringLiteral("Sessions"), sessions);
    if (qEnvironmentVariableIsSet("COLOSSEUM_SESSION_SELFTEST"))
        sessions->selfTest();

#ifndef Q_OS_ANDROID
    if (downloadLocation) {
        localDownloads->setBookTorrentSource(bookTorrents);
        QObject::connect(bookTorrents, &BookTorrents::resolving, localDownloads, &LocalDownloads::refreshLocation);
        QObject::connect(bookTorrents, &BookTorrents::progress, localDownloads, &LocalDownloads::refreshLocation);
        QObject::connect(bookTorrents, &BookTorrents::finished, localDownloads, &LocalDownloads::refreshLocation);
        QObject::connect(bookTorrents, &BookTorrents::failed, localDownloads, &LocalDownloads::refreshLocation);
        QObject::connect(bookTorrents, &BookTorrents::removed, localDownloads, &LocalDownloads::refreshLocation);
        const auto inventory = [downloads, books, bookTorrents, comics, download, tankobanVolumes, audiobooks] {
            auto items = downloads->managedDownloadItems();
            items.append(books->managedDownloadItems());
            items.append(bookTorrents->managedDownloadItems());
            items.append(comics->managedDownloadItems());
            items.append(download->managedDownloadItems());
            items.append(audiobooks->managedDownloadItems());
            if (tankobanVolumes)
                items.append(tankobanVolumes->managedDownloadItems());
            return items;
        };
        const auto busy = [localDownloads, tankobanVolumes, audiobooks, bookTorrents, sessions, torrentEngine, inventory] {
            if (tankobanVolumes && !tankobanVolumes->recoveryReady())
                return QObject::tr("Wait for the manga download index to finish loading.");
            for (const QVariant &value : localDownloads->activeJobs()) {
                const QString state = value.toMap().value(QStringLiteral("state")).toString();
                if (state != QStringLiteral("done") && state != QStringLiteral("failed"))
                    return QObject::tr("Wait for active and paused downloads to finish before moving their files.");
            }
            if (audiobooks->activeCount() > 0)
                return QObject::tr("Wait for the audiobook downloads to finish.");
            if (bookTorrents->busy())
                return QObject::tr("Wait for ebook torrent downloads to finish.");
            const auto items = inventory();
            for (const TorrentStatus &torrent : torrentEngine->allStatuses()) {
                for (const auto &item : items) {
                    if (DownloadMediaPaths::pathKey(torrent.savePath) == DownloadMediaPaths::pathKey(item.source)
                        || DownloadMediaPaths::isWithin(torrent.savePath, item.source)) {
                        return QObject::tr("A torrent is using these files. Wait for it to release them before moving.");
                    }
                }
            }
            for (const QVariant &value : sessions->list()) {
                const auto target = value.toMap().value(QStringLiteral("target")).toMap();
                if (target.contains(QStringLiteral("chapterId")) || target.contains(QStringLiteral("vaultPath"))
                    || target.contains(QStringLiteral("localPath")) || target.contains(QStringLiteral("book"))) {
                    return QObject::tr("Close open local reader and player sessions before moving downloads.");
                }
            }
            return QString();
        };
        const auto apply = [downloads, books, bookTorrents, comics, download, tankobanVolumes, audiobooks,
                            audioPairing, localDownloads, vaultLibrary, vaultIdentity](const DownloadLocation::Plan &plan) {
            QList<QPair<QString, QString>> verifiedPaths;
            for (const auto &file : plan.files) {
                verifiedPaths.append({file.source, file.destination});
                if (QFileInfo(file.source).suffix().compare(QStringLiteral("epub"), Qt::CaseInsensitive) == 0
                    || QFileInfo(file.source).suffix().compare(QStringLiteral("pdf"), Qt::CaseInsensitive) == 0)
                    VaultBookStateMigrator::migrate(file.source, file.destination);
            }
            vaultIdentity->relocateVerifiedDownloads(verifiedPaths);
            for (const QVariant &value : audioPairing->allPairings()) {
                auto record = value.toMap();
                const QString bookPath = record.value(QStringLiteral("bookPath")).toString();
                const QString audioDir = record.value(QStringLiteral("audioDir")).toString();
                const QString newBook = DownloadMediaPaths::resolved(bookPath);
                const QString newAudio = DownloadMediaPaths::resolved(audioDir);
                if (newBook == bookPath && newAudio == audioDir)
                    continue;
                const QString oldId = record.value(QStringLiteral("bookId")).toString();
                const QString newId = newBook != bookPath && oldId == BookStores::keyFor(bookPath)
                    ? BookStores::keyFor(newBook) : oldId;
                record.insert(QStringLiteral("bookPath"), newBook);
                record.insert(QStringLiteral("audioDir"), newAudio);
                if (newId == oldId || audioPairing->getPairing(newId).isEmpty())
                    audioPairing->savePairing(newId, record);
            }
            downloads->refreshDownloadPaths();
            books->refreshDownloadPaths();
            bookTorrents->refreshDownloadPaths();
            comics->refreshDownloadPaths();
            download->refreshDownloadPaths();
            audiobooks->refreshDownloadPaths();
            if (tankobanVolumes)
                tankobanVolumes->refreshDownloadPaths();
            localDownloads->refreshLocation();
            vaultLibrary->republishAtBoot();
        };
        const auto guardPersonalDownloads = [vaultConfig, vaultIndex](const DownloadLocation::Plan &plan) {
            const auto choices = vaultConfig->personalPaths();
            const auto prepared = vaultIndex->personalPaths();
            if (std::any_of(plan.files.cbegin(), plan.files.cend(), [&](const DownloadLocation::File &file) {
                    return choices.excludes(file.source) || choices.excludes(file.canonicalSource)
                        || prepared.excludes(file.source) || prepared.excludes(file.canonicalSource);
                })) {
                return QObject::tr("This move includes downloads excluded from Vault.");
            }
            return QString();
        };
        auto *moveController = new DownloadMoveController(std::move(*downloadLocation), inventory, busy,
                                                          apply, guardPersonalDownloads, &backendServices);
        localDownloads->setLocation(moveController);
        QObject::connect(moveController, &DownloadMoveController::locationAvailableChanged, download,
                         [download, localDownloads, bookTorrents, downloads, books, audiobooks, vaultLibrary](bool available) {
            localDownloads->refreshLocation();
            if (available) {
                download->downloadLocationAvailable();
                bookTorrents->downloadLocationAvailable();
                downloads->downloadLocationAvailable();
                books->downloadLocationAvailable();
                audiobooks->downloadLocationAvailable();
                vaultLibrary->republishAtBoot();
            }
        });
    }
#endif

    // Keyless anime ordering (spec 2026-07-15): downloads two community mapping
    // datasets at runtime, caches immutable generations, and hands Theatre/player
    // a cheap synchronous resolver as `AnimeOrder`. Shares the plain download NAM;
    // never blocks first paint (progressive enhancement).
    auto *animeOrder = new AnimeOrderService(dlNam, &backendServices);
    engine.rootContext()->setContextProperty(QStringLiteral("AnimeOrder"), animeOrder);
    const bool devWorldWarmer = qEnvironmentVariableIntValue("COLOSSEUM_WORLD_WARMER") == 1;
    engine.rootContext()->setContextProperty(QStringLiteral("DevWorldWarmer"), devWorldWarmer);
#ifdef Q_OS_WIN
    const bool showDockCameraByDefault = qEnvironmentVariableIsSet("COLOSSEUM_DEV")
        || qEnvironmentVariableIntValue("COLOSSEUM_DEV_DOCK_CAMERA") == 1;
    engine.rootContext()->setContextProperty(QStringLiteral("DockScreenshot"),
        new DockScreenshot(showDockCameraByDefault, &app));
    auto *dockVideoRecorder = new DockVideoRecorder(&app);
    engine.rootContext()->setContextProperty(QStringLiteral("DockVideoRecorder"), dockVideoRecorder);
#endif
    // KeyboardSpatialNavigator's focus seams walk the whole item tree and re-run on every
    // child/focus/geometry change; only an automation session driving the app reads them.
    // COLOSSEUM_AUTOMATION_FOCUS_SEAMS=0 keeps them off in a driven session that measures
    // performance as users get it.
    engine.rootContext()->setContextProperty(QStringLiteral("AutomationFocusSeams"),
        qEnvironmentVariableIntValue("COLOSSEUM_LANISTA_DRIVE") == 1   // LanistaServer's drive gate
            && qEnvironmentVariable("COLOSSEUM_AUTOMATION_FOCUS_SEAMS") != QLatin1String("0"));
    // Diagnostic A/B: leave the normal catalog prefetch enabled unless explicitly disabled.
    engine.rootContext()->setContextProperty(
        QStringLiteral("BootSplashPrefetchEnabled"),
        qEnvironmentVariable("COLOSSEUM_DISABLE_BOOT_PREFETCH") != QLatin1String("1"));
    const bool scrollProbeEnabled = ScrollProbe::enabledFromEnv();
    ScrollProbe scrollProbe;
    if (scrollProbeEnabled)
        app.installEventFilter(&scrollProbe);
    engine.rootContext()->setContextProperty(QStringLiteral("ScrollProbeEnabled"), scrollProbeEnabled);
    auto *runtimeDiary = new RuntimeCaptureObserver(&app);
    app.installEventFilter(runtimeDiary);
    engine.rootContext()->setContextProperty(QStringLiteral("RuntimeDiary"),runtimeDiary);
#ifdef Q_OS_WIN
    QObject::connect(dockVideoRecorder, &DockVideoRecorder::stateChanged, &app,
                     [&app, dockVideoRecorder, runtimeDiary] {
        const bool recording = dockVideoRecorder->recordsPerformance();
        app.setCaptureStalls(recording);
        runtimeDiary->setPerformanceRecording(recording);
    });
#endif
    GuiStallProbeBridge guiStallProbe(&app);
    engine.rootContext()->setContextProperty(QStringLiteral("GuiStallProbe"), &guiStallProbe);
    engine.rootContext()->setContextProperty(QStringLiteral("CatalogueTraceEnabled"),
        qEnvironmentVariableIntValue("COLOSSEUM_CATALOGUE_TRACE") == 1);

    // Startup qualification is opt-in and intentionally marks only coarse boundaries. Keeping
    // the context explicit makes GUI_STALL_PROBE output distinguish boot work from later playback
    // stalls without adding work to every event delivery.
    app.setStallContext(QStringLiteral("startup"), QStringLiteral("qml-load"));
#if !defined(Q_OS_ANDROID)
    engine.rootContext()->setContextProperty(QStringLiteral("FeriaBrowserPolicy"), static_cast<QObject *>(nullptr));
    engine.rootContext()->setContextProperty(QStringLiteral("FeriaAccount"), static_cast<QObject *>(nullptr));
    std::unique_ptr<PorticoComposition> feriaDiscovery;
    FeriaBrowserPolicy *feriaBrowserPolicy = nullptr;
    FeriaAccountStore *feriaAccount = nullptr;
    auto ensureFeriaRuntime = [&app, &engine, &feriaDiscovery, &feriaBrowserPolicy, &feriaAccount, accountRuntime, sessions]() {
        if (!Colosseum::feriaLiveEnabled() || feriaDiscovery)
            return;
        feriaDiscovery = std::make_unique<PorticoComposition>();
        feriaDiscovery->exposeTo(engine.rootContext());
        feriaBrowserPolicy = new FeriaBrowserPolicy(&engine);
        QObject::connect(&app, &QCoreApplication::aboutToQuit,
                         feriaBrowserPolicy->runtime(), &FeriaBrowserRuntime::shutdown);
        feriaAccount = new FeriaAccountStore(&engine);
        auto bindFeriaProfile = [feriaAccount, feriaBrowserPolicy, accountRuntime, sessions] {
            const auto &profile = accountRuntime->profileStores()->activeProfile();
            QString root = profile.profileRoot();
            if (profile.kind() == ProfilePaths::Kind::LegacyLocal)
                root = QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation);
            sessions->setBrowserProfile(root);
            feriaAccount->setStoragePath(root.isEmpty() ? QString() : root + QStringLiteral("/feria/account.json"));
            feriaBrowserPolicy->setStorageRoot(root.isEmpty() ? QString() : root + QStringLiteral("/feria/browser"));
        };
        bindFeriaProfile();
        QObject::connect(accountRuntime->profileStores(), &ProfileStoreRuntime::storesAboutToChange,
                         feriaAccount, [feriaAccount, feriaBrowserPolicy, sessions] {
                             sessions->setBrowserProfile({});
                             feriaAccount->setStoragePath({});
                             feriaBrowserPolicy->setStorageRoot({});
                         });
        QObject::connect(accountRuntime->profileStores(), &ProfileStoreRuntime::storesChanged,
                         feriaAccount, bindFeriaProfile);
        engine.rootContext()->setContextProperty(QStringLiteral("FeriaBrowserPolicy"), feriaBrowserPolicy);
        engine.rootContext()->setContextProperty(QStringLiteral("FeriaAccount"), feriaAccount);
    };
#endif
    engine.rootContext()->setContextProperty(QStringLiteral("VinylLocalSource"), vinylLocalSource);
    engine.rootContext()->setContextProperty(QStringLiteral("VinylCatalogueSource"), vinylCatalogueSource);
    vinylCatalogueSource->setArtworkNetworkManager(engine.networkAccessManager());
#ifndef COLOSSEUM_ANDROID_NUVIO_BACKEND
    vinylCatalogueSource->setTorrentProvider(new VinylTorrentProvider(engine.networkAccessManager(),stream,&backendServices));
#endif
    vinylCatalogueSource->setDownloadedMusicResolver([download, accountRuntime](const QString &videoId) {
        return download->musicResource(accountRuntime->profileStores()->activeProfile().profileId(), videoId);
    });
    auto *downloadPanel = new DownloadPanel(localDownloads, downloads, books, bookTorrents, comics,
                                            audiobooks, download, vinylAlbumTorrents, torrentEngine, &backendServices);
    engine.rootContext()->setContextProperty(QStringLiteral("DownloadPanel"), downloadPanel);
    const auto bindVinylScope = [&engine, accountRuntime, download, vinylAlbumTorrents, downloadPanel] {
        auto *stores = accountRuntime->profileStores();
        const auto scope = stores->activeProfile().profileId();
        engine.rootContext()->setContextProperty(QStringLiteral("VinylProfileScope"),
            scope);
        download->setMusicProfileScope(scope);
        vinylAlbumTorrents->setProfileScope(stores->activeProfileId(), stores->collectionStore());
        downloadPanel->setScope(stores->activeProfileId());
    };
    struct MusicDownloadResolution { QString jobId; int requestId=-1; };
    const auto musicDownload = std::make_shared<MusicDownloadResolution>();
    QObject::connect(download, &DownloadStore::needResolve, vinylCatalogueSource,
        [download, vinylCatalogueSource, musicDownload](const QString &id, const QString &trackId, const QString &kind) {
            if (kind != QStringLiteral("music")) return;
            const auto request = download->musicRequest(id);
            if (request.isEmpty()) return;
            const auto videoId = request.value("music").toMap().value("videoId");
            musicDownload->jobId=id;
            musicDownload->requestId=vinylCatalogueSource->request("download", "resolve", trackId,
                {{"source", "youtube"}, {"downloadVideoId", videoId}});
            if (musicDownload->requestId < 0) {
                musicDownload->jobId.clear();
                download->failJob(id, QStringLiteral("The music download source is unavailable."));
            }
        });
    QObject::connect(vinylCatalogueSource, &VinylCatalogueSource::completed, download,
        [download, musicDownload](const QString &lane, int requestId, const QVariant &data, const QString &error) {
            if (lane != "download" || musicDownload->requestId != requestId || musicDownload->jobId.isEmpty()) return;
            const auto id=musicDownload->jobId;musicDownload->jobId.clear();musicDownload->requestId=-1;
            if (!error.isEmpty()) download->failJob(id, error);
            else download->feedMusicSource(id, data.toMap());
        });
    QObject::connect(download, &DownloadStore::changed, vinylCatalogueSource,
        [download, vinylCatalogueSource, musicDownload] {
            if (musicDownload->jobId.isEmpty() || !download->musicRequest(musicDownload->jobId).isEmpty()) return;
            vinylCatalogueSource->cancel("download");musicDownload->jobId.clear();musicDownload->requestId=-1;
        });
    QObject::connect(accountRuntime->profileStores(), &ProfileStoreRuntime::storesAboutToChange,
                     download, [download, vinylAlbumTorrents, downloadPanel] {
        downloadPanel->setScope({});
        download->setMusicProfileScope({});
        vinylAlbumTorrents->setProfileScope({});
    });
    bindVinylScope();
    QObject::connect(accountRuntime->profileStores(), &ProfileStoreRuntime::storesChanged,
                     &engine, bindVinylScope);
    engine.rootContext()->setContextProperty(QStringLiteral("VinylProvider"), vinylProvider);
    engine.rootContext()->setContextProperty(QStringLiteral("VinylResolverAddon"), vinylResolver);
    engine.rootContext()->setContextProperty(QStringLiteral("VinylLiveEnabled"),
        Colosseum::vinylLiveEnabled());
#ifndef Q_OS_ANDROID
    engine.rootContext()->setContextProperty(QStringLiteral("FeriaLiveEnabled"),
        Colosseum::feriaLiveEnabled());
#endif
    QObject::connect(accountRuntime->profileStores(), &ProfileStoreRuntime::profileDeactivationRequested,
                     vinylLocalSource, &VinylLocalSource::checkpointRequested);
    QObject::connect(accountRuntime->profileStores(), &ProfileStoreRuntime::storesAboutToChange,
                     vinylLocalSource, &VinylLocalSource::profileLeaving);
    QObject::connect(accountRuntime->profileStores(), &ProfileStoreRuntime::storesChanged,
                     vinylLocalSource, &VinylLocalSource::profileEntered);
    QObject::connect(accountRuntime->profileStores(), &ProfileStoreRuntime::profileDeactivationRequested,
                     vinylProvider, &VinylProvider::checkpointRequested);
    QObject::connect(accountRuntime->profileStores(), &ProfileStoreRuntime::storesAboutToChange,
                     vinylProvider, &VinylProvider::profileLeaving);
    QObject::connect(accountRuntime->profileStores(), &ProfileStoreRuntime::storesChanged,
                     vinylProvider, &VinylProvider::profileEntered);

    engine.load(QUrl::fromLocalFile(qmlPath));
    if (engine.rootObjects().isEmpty())
        return -1;
#ifdef COLOSSEUM_NUVIO_ANDROID_PROOF
    auto *nuvioProof = new AndroidProof(&engine, nuvioRepos, nuvioSources, extensions, &backendServices);
    nuvioProof->startFromIntent(qmlPath);
#endif
#if defined(Q_OS_ANDROID)
    qInfo("[boot] Main.qml loaded");
#else
    if (auto *feriaLayerItem = engine.rootObjects().constFirst()->findChild<QQuickItem *>(QStringLiteral("feriaLayer"))) {
        QObject::connect(feriaLayerItem, &QQuickItem::enabledChanged, &engine,
                         [feriaLayerItem, &ensureFeriaRuntime] {
            if (feriaLayerItem->isEnabled())
                ensureFeriaRuntime();
        });
        if (feriaLayerItem->isEnabled())
            ensureFeriaRuntime();
    }
#endif

    // Main has initialized the built-in types. Later player imports must reuse
    // that registration instead of resolving another QtQuick plugin instance.
    if (Colosseum::Bootstrap::sealQtQuickModule())
        qInfo("[boot] QtQuick 6 sealed for lazy player imports");
    else
        qWarning("[boot] QtQuick 6 module could not be sealed");

    if (!vinylV1OfflineBoot && !hasQmlOverride) {
        QTimer::singleShot(0, pinStore, [pinStore, pinnedHosts] {
            pinStore->refresh(pinnedHosts);
        });
    }

#if defined(Q_OS_WIN) && !defined(COLOSSEUM_DEVELOPER_EDITION)
    const QStringList launchArguments = QCoreApplication::arguments();
#endif
    QObject* rootObject = engine.rootObjects().constFirst();
#ifdef COLOSSEUM_RATINGS_REVIEWS_TESTING
    if (qEnvironmentVariable("COLOSSEUM_APPDATA_TAG")
        == QLatin1String("ratings-reviews-delivery-fixture")) {
        const QVariant fixtureTitle = QVariantMap{
            {QStringLiteral("id"), QStringLiteral("fixture-provider-read-series")},
            {QStringLiteral("type"), QStringLiteral("series")},
            {QStringLiteral("title"), QStringLiteral("Arc 49 Delivery Fixture")}};
        const bool routed = QMetaObject::invokeMethod(
            rootObject, "openTheatreSeries", Qt::DirectConnection,
            Q_ARG(QVariant, fixtureTitle));
        if (!routed) {
            qCritical("Arc 49 delivery fixture could not open its exact Theatre title route");
            return -1;
        }
    }
#endif
    QObject::connect(platformRuntime, &Colosseum::Platform::Runtime::backRequested,
                     rootObject, [rootObject] {
        if (!QMetaObject::invokeMethod(rootObject, "handleEscape", Qt::QueuedConnection))
            qWarning("[platform] root QML does not expose handleEscape()");
    });
    const bool scheduleUpdateChecks = updateDiscoveryEligible && updateDiscoveryConfigured
        && !hasQmlOverride;
    const auto acknowledgeFirstFrame = [&, biblioCatalog, updates, scheduleUpdateChecks
#if defined(Q_OS_WIN) && !defined(COLOSSEUM_DEVELOPER_EDITION)
                                        , updateBridge
#endif
                                       ](const QString &context) {
        app.setStallContext(QStringLiteral("startup"), context);
        app.markFirstFrame();
        guiStallProbe.notifyFirstFrame();
#if defined(Q_OS_WIN) && !defined(COLOSSEUM_DEVELOPER_EDITION)
        updateBridge->acknowledgeHealthyBoot(launchArguments);
        if (context == QStringLiteral("first-frame"))
            updateBridge->notifyWindowsDeltaBoot(true);
#endif
        QTimer::singleShot(0, biblioCatalog, [biblioCatalog] { biblioCatalog->refreshIfDue(); });
        if (scheduleUpdateChecks)
            QTimer::singleShot(0, updates, &Colosseum::Update::UpdateService::startAutomaticChecks);
    };

    if (auto* rootWindow = qobject_cast<QQuickWindow*>(rootObject)) {
#ifdef COLOSSEUM_DEVELOPER_EDITION
        rootWindow->setTitle(QStringLiteral("Colosseum Developer"));
#endif
#ifdef Q_OS_ANDROID
        Colosseum::Platform::attachAndroidRootWindow(rootWindow);
#endif
        platformRuntime->attachWindow(rootWindow);
        if (posterTimingEnabled) posterTiming->attach(rootWindow);
        if (frameProbeEnabled)
            QObject::connect(rootWindow, &QQuickWindow::frameSwapped, &app,
                             [frameTiming] { frameTiming->recordSwap(); }, Qt::DirectConnection);
        QObject::connect(rootWindow, &QQuickWindow::frameSwapped, &app,
                         [acknowledgeFirstFrame] {
            acknowledgeFirstFrame(QStringLiteral("first-frame"));
        }, Qt::SingleShotConnection);
    } else {
        QTimer::singleShot(0, &app, [acknowledgeFirstFrame] {
            acknowledgeFirstFrame(QStringLiteral("first-frame-fallback"));
        });
    }

    // BootSplash owns the last startup boundary. Its visibleChanged signal fires after the
    // reveal fade, so this is the first point at which the shell is actually interactive.
    if (auto *bootSplash = rootObject->findChild<QQuickItem*>(QStringLiteral("bootSplash"))) {
        const auto reveal = [&app
#if defined(Q_OS_WIN) && !defined(COLOSSEUM_DEVELOPER_EDITION)
                             , updateBridge
#endif
                             ] {
            app.markShellInteractive();
            app.setStallContext({}, {});
#if defined(Q_OS_WIN) && !defined(COLOSSEUM_DEVELOPER_EDITION)
            updateBridge->notifyWindowsDeltaBoot(false);
#endif
        };
        if (!bootSplash->isVisible()) {
            reveal();
        } else {
            QObject::connect(bootSplash, &QQuickItem::visibleChanged, &app, [bootSplash, reveal] {
                if (!bootSplash->isVisible())
                    reveal();
            });
        }
    } else {
        QTimer::singleShot(0, &app, [&app] {
            app.markShellInteractive();
            app.setStallContext({}, {});
        });
    }

    // Lanista dev-control bridge — ALWAYS ON for reads/grabs (Hemanth, spec
    // 2026-08-01 §3). Local named pipe only, never a network port. Driving and
    // mutation commands gate on env INSIDE the server, per command.
    LanistaServer lanistaServerStorage(&engine, &app);
    auto *lanistaServer = &lanistaServerStorage;
#if !defined(Q_OS_ANDROID)
    // F1-Bridge: hand the bridge the live forensic projection constructed above.
    lanistaServer->setVaultForensics(vaultForensics);
#if defined(COLOSSEUM_ENABLE_VINYL_TEST_FIXTURES) && !defined(Q_OS_ANDROID)
    // Synthetic-only fixture: no account authentication or arbitrary profile
    // identifier is exposed. Existing profile activation observers still run;
    // use only fresh credential-free, extension-free synthetic profiles.
    // The controller additionally
    // requires the explicit launch gate and a marked, isolated temporary root.
    const QPointer<ProfileStoreRuntime> vinylFixtureStores(accountRuntime->profileStores());
    const QString vinylFixtureA = QStringLiteral("11111111-1111-4111-8111-111111111175");
    const QString vinylFixtureB = QStringLiteral("11111111-1111-4111-8111-111111111176");
    struct VinylFixtureWriteObservation {
        quint64 generation = 0;
        bool accepted = false, pendingBeforeSwitch = false, completed = false;
        bool succeeded = false, ownerRetired = false, armed = false;
        bool identityMatched = false, writeError = false;
        double priorPosition = -1, finalPosition = -1;
    };
    const auto vinylWriteObservation = std::make_shared<VinylFixtureWriteObservation>();
    const auto armVinylPendingWrite = [vinylFixtureStores, vinylWriteObservation](bool shutdown) {
        if (!vinylFixtureStores || vinylWriteObservation->armed) return false;
        const QPointer<ProgressStore> outgoing(vinylFixtureStores->progressStore());
        if (!outgoing || outgoing->get("music-session", "vinyl").isEmpty()) return false;
        const quint64 generation = vinylWriteObservation->generation + 1;
        *vinylWriteObservation = VinylFixtureWriteObservation{};
        vinylWriteObservation->generation = generation;
        vinylWriteObservation->armed = true;
        const auto report = [vinylWriteObservation](const char *phase) {
            const auto &o = *vinylWriteObservation;
            qInfo().noquote() << "VinylPendingWrite" << QJsonDocument(QJsonObject{
                {"phase", QString::fromLatin1(phase)}, {"accepted", o.accepted},
                {"pendingBefore", o.pendingBeforeSwitch}, {"completed", o.completed},
                {"succeeded", o.succeeded}, {"ownerRetired", o.ownerRetired},
                {"identityMatched", o.identityMatched}, {"writeError", o.writeError},
                {"priorPosition", o.priorPosition}, {"finalPosition", o.finalPosition}
            }).toJson(QJsonDocument::Compact);
        };
        QObject::connect(outgoing, &QObject::destroyed, qApp,
            [vinylWriteObservation, generation, report] {
                if (vinylWriteObservation->generation != generation) return;
                vinylWriteObservation->ownerRetired = true;
                report("retired");
            });
        const auto boundary = [outgoing, vinylWriteObservation, generation, report] {
            if (!outgoing || vinylWriteObservation->generation != generation) return;
            vinylWriteObservation->armed = false;
            auto session = outgoing->get("music-session", "vinyl");
            auto resume = session.value("resume").toMap();
            const auto queue = resume.value("queue").toList();
            const auto editions = resume.value("editionTable").toList();
            const int index = resume.value("queueIndex", -1).toInt();
            const int edition = index >= 0 && index < queue.size()
                ? queue.at(index).toMap().value("editionKey", -1).toInt() : -1;
            const QString id = edition >= 0 && edition < editions.size()
                ? editions.at(edition).toMap().value("id").toString() : QString();
            auto music = outgoing->get("music", id);
            const auto musicResume = music.value("resume").toMap();
            const double prior = resume.value("position", -1).toDouble();
            const double duration = resume.value("duration").toDouble();
            if (id.isEmpty() || music.isEmpty() || prior < 0 || duration <= 7.5
                || resume.value("trackId").toString().isEmpty()
                || musicResume.value("trackId") != resume.value("trackId")
                || musicResume.value("position") != resume.value("position")) {
                vinylWriteObservation->writeError = true;
                report("invalid-existing-checkpoint");
                return;
            }
            outgoing->flush(); // The older checkpoint precedes the distinct final write.
            vinylWriteObservation->identityMatched = true;
            vinylWriteObservation->priorPosition = prior;
            const double finalPosition = prior == 6.25 ? 7.5 : 6.25;
            vinylWriteObservation->finalPosition = finalPosition;
            resume.insert("position", finalPosition);
            session.insert("resume", resume);
            music.insert("resume", resume);
            music.insert("progress", finalPosition / duration);
            outgoing->recordSilent(music);
            outgoing->recordSilent(session);
            vinylWriteObservation->accepted = outgoing->requestDurableReceipt(
                [vinylWriteObservation, generation, report](bool committed, const QString &error) {
                    if (vinylWriteObservation->generation != generation) return;
                    vinylWriteObservation->completed = true;
                    vinylWriteObservation->succeeded = committed;
                    vinylWriteObservation->writeError = !error.isEmpty();
                    report("completed");
                });
            vinylWriteObservation->pendingBeforeSwitch = vinylWriteObservation->accepted
                && !vinylWriteObservation->completed;
            report("pending");
        };
        if (shutdown) {
            QObject::connect(qApp, &QCoreApplication::aboutToQuit, outgoing,
                             boundary, Qt::SingleShotConnection);
        } else {
            QObject::connect(vinylFixtureStores, &ProfileStoreRuntime::storesAboutToChange,
                             outgoing, boundary, Qt::SingleShotConnection);
        }
        report("armed");
        return true;
    };
    auto vinylFixture = std::make_shared<VinylTestProfileController>(
        instanceAppData,
        [vinylFixtureStores, vinylFixtureA, vinylFixtureB, armVinylPendingWrite, instanceAppData](
            const QString &alias, bool withPendingWrite) {
            if (!vinylFixtureStores) return false;
            const QString targetId = alias == QLatin1String("A") ? vinylFixtureA : vinylFixtureB;
            if (withPendingWrite && vinylFixtureStores->activeProfile().profileId() == targetId)
                return false; // A pending-switch witness may not be a same-profile no-op.
            if (alias == QLatin1String("A") || alias == QLatin1String("B")) {
                const auto targetPaths = ProfilePaths::account(targetId, instanceAppData);
                if (!targetPaths || !QDir().mkpath(targetPaths->profileRoot())) return false;
            }
            if (withPendingWrite && !armVinylPendingWrite(false)) return false;
            QString error; // Never return store paths or detailed errors over this fixture.
            if (alias == QLatin1String("local"))
                return vinylFixtureStores->activateLocalOnlyProfile(&error);
            if (alias == QLatin1String("A") || alias == QLatin1String("B"))
            {
                // Exercise the existing departure boundary explicitly: account A
                // cannot activate B directly. This fixture performs A -> local -> B.
                const auto &current = vinylFixtureStores->activeProfile();
                if (current.kind() == ProfilePaths::Kind::Account
                    && current.profileId() != targetId
                    && !vinylFixtureStores->activateLocalOnlyProfile(&error)) return false;
                return vinylFixtureStores->activateAccountProfile(targetId, &error);
            }
            return false;
        },
        [vinylFixtureStores, vinylFixtureA, vinylFixtureB, vinylWriteObservation] {
            VinylTestProfileController::Status status;
            if (!vinylFixtureStores) return status;
            status.pendingWriteAccepted = vinylWriteObservation->accepted;
            status.pendingBeforeSwitch = vinylWriteObservation->pendingBeforeSwitch;
            status.pendingWriteCompleted = vinylWriteObservation->completed;
            status.pendingWriteSucceeded = vinylWriteObservation->succeeded;
            status.pendingOwnerRetired = vinylWriteObservation->ownerRetired;
            status.pendingWriteArmed = vinylWriteObservation->armed;
            status.pendingIdentityMatched = vinylWriteObservation->identityMatched;
            status.pendingWriteError = vinylWriteObservation->writeError;
            status.pendingPriorPosition = vinylWriteObservation->priorPosition;
            status.pendingFinalPosition = vinylWriteObservation->finalPosition;
            const auto &profile = vinylFixtureStores->activeProfile();
            if (profile.kind() == ProfilePaths::Kind::LocalOnly
                || profile.kind() == ProfilePaths::Kind::LegacyLocal)
                status.alias = QStringLiteral("local");
            else if (profile.kind() == ProfilePaths::Kind::Account) {
                if (profile.profileId() == vinylFixtureA) status.alias = QStringLiteral("A");
                if (profile.profileId() == vinylFixtureB) status.alias = QStringLiteral("B");
            }
            status.collectionHealthy = vinylFixtureStores->collectionStore()
                && vinylFixtureStores->collectionStore()->healthy();
            status.progressHealthy = vinylFixtureStores->progressStore()
                && vinylFixtureStores->progressStore()->healthy();
            status.activityHealthy = vinylFixtureStores->activityStore()
                && vinylFixtureStores->activityStore()->healthy();
            return status;
        }, [armVinylPendingWrite] { return armVinylPendingWrite(true); });
    lanistaServer->setVinylTestProfileHandler([vinylFixture](const QJsonObject &request) {
        return vinylFixture->execute(request);
    });
#endif
#endif // !Q_OS_ANDROID: Vault diagnostics and synthetic Vinyl profile seam

#if defined(COLOSSEUM_ENABLE_COLLECTIONS_TEST_FIXTURES) && !defined(Q_OS_ANDROID)
    const QPointer<ProfileStoreRuntime> collectionsFixtureStores(accountRuntime->profileStores());
    const QString collectionsFixtureA = QStringLiteral("11111111-1111-4111-8111-111111111181");
    const QString collectionsFixtureB = QStringLiteral("11111111-1111-4111-8111-111111111182");
    auto collectionsFixture = std::make_shared<CollectionsTestProfileController>(instanceAppData,
        [collectionsFixtureStores, collectionsFixtureA, collectionsFixtureB, instanceAppData](const QString &alias) {
            if (!collectionsFixtureStores) return false;
            QString error;
            if (alias == QLatin1String("local"))
                return collectionsFixtureStores->activateLocalOnlyProfile(&error);
            const QString target = alias == QLatin1String("A") ? collectionsFixtureA : collectionsFixtureB;
            const auto paths = ProfilePaths::account(target, instanceAppData);
            if (!paths || !QDir().mkpath(paths->profileRoot())) return false;
            const auto &current = collectionsFixtureStores->activeProfile();
            if (current.kind() == ProfilePaths::Kind::Account && current.profileId() != target
                && !collectionsFixtureStores->activateLocalOnlyProfile(&error)) return false;
            return collectionsFixtureStores->activateAccountProfile(target, &error);
        },
        [collectionsFixtureStores, collectionsFixtureA, collectionsFixtureB] {
            QJsonObject state;
            if (!collectionsFixtureStores) return state;
            const auto &profile = collectionsFixtureStores->activeProfile();
            QString alias;
            if (profile.kind() == ProfilePaths::Kind::LocalOnly || profile.kind() == ProfilePaths::Kind::LegacyLocal)
                alias = QStringLiteral("local");
            else if (profile.kind() == ProfilePaths::Kind::Account) {
                if (profile.profileId() == collectionsFixtureA) alias = QStringLiteral("A");
                if (profile.profileId() == collectionsFixtureB) alias = QStringLiteral("B");
            }
            auto *store = collectionsFixtureStores->namedCollectionsStore();
            state.insert("profileAlias", alias);
            state.insert("collectionsHealthy", store && store->healthy());
            state.insert("collectionsCount", store ? int(store->collections().size()) : -1);
            state.insert("collectionsRevision", store ? store->revision() : -1);
            state.insert("libraryHealthy", collectionsFixtureStores->collectionStore()
                && collectionsFixtureStores->collectionStore()->healthy());
            state.insert("progressHealthy", collectionsFixtureStores->progressStore()
                && collectionsFixtureStores->progressStore()->healthy());
            return state;
        });
    lanistaServer->setCollectionsTestProfileHandler([collectionsFixture](const QJsonObject &request) {
        return collectionsFixture->execute(request);
    });
#endif

#ifdef COLOSSEUM_ANDROID_QML_HOT_RELOAD
    const QDir qaRuntime(startupLayout->resourceRoot);
    QSaveFile qaEndpoint(QDir(instanceAppData).filePath(QStringLiteral("qml-hot-reload.runtime")));
    const QByteArray endpoint = "1\n" + qaRuntime.absolutePath().toUtf8() + '\n'
        + QByteArray::number(QCoreApplication::applicationPid()) + '\n';
    if (!qaEndpoint.open(QIODevice::WriteOnly) || qaEndpoint.write(endpoint) != endpoint.size()
        || !qaEndpoint.commit()) {
        qWarning("[qml-qa] could not publish the ADB sync path");
    } else {
        auto attachQaRoot = [platformRuntime](QObject *root) {
            QObject::connect(platformRuntime, &Colosseum::Platform::Runtime::backRequested,
                             root, [root] {
                QMetaObject::invokeMethod(root, "handleEscape", Qt::QueuedConnection);
            });
            if (auto *window = qobject_cast<QQuickWindow *>(root)) {
                Colosseum::Platform::attachAndroidRootWindow(window);
                platformRuntime->attachWindow(window);
            }
        };
        new QmlReloader(&engine, qaRuntime.filePath(QStringLiteral("qml-hot-reload/Main.qml")),
                        qaRuntime.filePath(QStringLiteral("qml-hot-reload.stamp")),
                        attachQaRoot, &backendServices);
    }
#else
    // Live-reload only in dev (dev.bat sets COLOSSEUM_DEV). Production is untouched.
    if (qEnvironmentVariableIsSet("COLOSSEUM_DEV")) {
        new QmlReloader(&engine, qmlPath, &backendServices);
        manga->selfTest(QStringLiteral("Berserk"));  // log WeebCentral chapter count at startup
        // DEBUG: log volume resolution. There is no WeebCentral id at startup, so this
        // exercises the LIVE Comick scrape + completeness gate only — the volume-DB read
        // is keyed by the WC id and is proved by opening a real series page.
        manga->volumes(QString(), QStringLiteral("One Piece"));
    }
#endif

    return app.exec();
}
