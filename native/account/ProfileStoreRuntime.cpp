#include "ProfileStoreRuntime.h"

#include "ActivityStore.h"
#include "ConsumptionHistoryBridge.h"
#include "HistoryStore.h"
#include "ProfilePreferencesStore.h"
#include "RatingsReviewsStore.h"
#include "trackers/TrackerDeliveryRuntime.h"
#include "trackers/TrackerImportStore.h"
#include "trackers/TrackerProgressImportOwner.h"
#include "trackers/TrackerHistoryEvidenceStore.h"
#include "trackers/TrackerCredentialVault.h"
#include "trackers/SimklConnectionController.h"
#include "trackers/SimklApiClient.h"
#include "trackers/SimklSyncRuntime.h"
#include "trackers/MalApiClient.h"
#include "trackers/AniListApiClient.h"
#include "trackers/AniListConnectionController.h"
#include "trackers/AniListSyncRuntime.h"
#include "trackers/MalConnectionController.h"
#include "trackers/MalListStateStore.h"
#include "trackers/MalSyncRuntime.h"
#include "trackers/TraktApiClient.h"
#include "trackers/TraktConnectionController.h"
#include "trackers/TraktSyncRuntime.h"
#include "trackers/TrackerConnectionRouter.h"
#include "trackers/TrackerLifecycleCoordinator.h"
#include "trackers/TrackerScrobbleRuntime.h"
#include "trackers/TrackerSyncCenterModel.h"
#include "trackers/TrackerSyncSettingsStore.h"

#include "AudioPairingStore.h"
#include "CollectionStore.h"
#include "NamedCollectionsStore.h"
#include "ProgressStore.h"
#include "SearchHistoryStore.h"

#include <QDir>
#include <QFileInfo>
#include <QDebug>
#include <QCoreApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QTemporaryDir>

struct ProfileStoreRuntime::StoreSet {
    std::unique_ptr<ProgressStore> progress;
    std::unique_ptr<CollectionStore> collection;
    std::unique_ptr<NamedCollectionsStore> namedCollections;
    std::unique_ptr<SearchHistoryStore> searchHistory;
    std::unique_ptr<AudioPairingStore> audioPairing;
    std::unique_ptr<ProfilePreferencesStore> preferences;
    std::unique_ptr<HistoryStore> history;
    std::unique_ptr<RatingsReviewsStore> ratingsReviews;
    // ActivityStore joins the StoreSet for every profile mode (sealed,
    // legacy-local, explicit local, account — CPP-PORT-CONTRACT §2/§17).
    // Declared before its consumers so TrackerDeliveryRuntime and
    // ConsumptionHistoryBridge are destroyed first (member dtors run in
    // reverse declaration order), closing the SQL connection before the
    // surrounding profile directory is torn down. Construction never
    // blocks profile bring-up — activity is observational, per
    // CPP-PORT-CONTRACT §25.
    std::unique_ptr<ActivityStore> activity;
    std::unique_ptr<ConsumptionHistoryBridge> consumptionHistory;
    std::unique_ptr<TrackerDeliveryRuntime> trackerDelivery;
    std::unique_ptr<TrackerSyncSettingsStore> trackerSettings;
    std::unique_ptr<TrackerImportStore> trackerImports;
    std::unique_ptr<TrackerProgressImportOwner> trackerImportOwner;
    std::unique_ptr<TrackerHistoryEvidenceStore> trackerHistoryEvidence;
    std::unique_ptr<SimklApiClient> simklApi;
    std::unique_ptr<MalApiClient> malApi;
    std::unique_ptr<MalListStateStore> malListState;
    std::unique_ptr<AniListApiClient> aniListApi;
    std::unique_ptr<TraktApiClient> traktApi;
    std::unique_ptr<TrackerScrobbleRuntime> trackerScrobble;
    std::unique_ptr<TrackerSyncCenterModel> trackerSyncCenter;
    std::unique_ptr<SimklSyncRuntime> simklSync;
    std::unique_ptr<SimklConnectionController> simklConnection;
    std::unique_ptr<MalSyncRuntime> malSync;
    std::unique_ptr<MalConnectionController> malConnection;
    std::unique_ptr<AniListConnectionController> aniListConnection;
    std::unique_ptr<AniListSyncRuntime> aniListSync;
    std::unique_ptr<TraktSyncRuntime> traktSync;
    std::unique_ptr<TraktConnectionController> traktConnection;
    std::unique_ptr<TrackerConnectionRouter> trackerConnectionRouter;
};

ProfileStoreRuntime::ProfileStoreRuntime(
    QObject *parent)
    : ProfileStoreRuntime(
          LegacyPersonalStateStorage::forCurrentInstallation(),
          QString(),
          parent) {}

ProfileStoreRuntime::ProfileStoreRuntime(
    const LegacyPersonalStateStorage &legacyStorage,
    const QString &appDataRoot,
    QObject *parent)
    : QObject(parent),
      m_legacyStorage(legacyStorage),
      m_appDataRoot(appDataRoot) {
    setObjectName(QStringLiteral("profileStoreRuntime"));
    m_context.activateSealed(m_appDataRoot);
    m_stores = createSealedStores(nullptr);
    if (QCoreApplication *application = QCoreApplication::instance()) {
        connect(application, &QCoreApplication::aboutToQuit, this, [this] {
            QString trackerError;
            if (!prepareTrackerForDeactivation(&trackerError)) {
                qWarning() << "Tracker playback session could not be finalized before application shutdown:"
                           << trackerError;
            }
        });
    }
}

ProfileStoreRuntime::~ProfileStoreRuntime() {
    QString trackerError;
    if (!prepareTrackerForDeactivation(&trackerError))
        qWarning() << "Tracker playback session could not be finalized during profile runtime shutdown:" << trackerError;
    flushPersonalStores();
}

const ProfilePaths &ProfileStoreRuntime::activeProfile() const {
    return m_context.activeProfile();
}

QString ProfileStoreRuntime::activeProfileId() const {
    const auto &profile = activeProfile();
    return m_stores && profile.kind() != ProfilePaths::Kind::Sealed
        ? profile.profileId() : QString();
}

const LegacyPersonalStateStorage &
ProfileStoreRuntime::legacyStorage() const {
    return m_legacyStorage;
}


CollectionStore *
ProfileStoreRuntime::collectionStore() const {
    return m_stores
        ? m_stores->collection.get()
        : nullptr;
}

NamedCollectionsStore *
ProfileStoreRuntime::namedCollectionsStore() const {
    return m_stores ? m_stores->namedCollections.get() : nullptr;
}

SearchHistoryStore *
ProfileStoreRuntime::searchHistoryStore() const {
    return m_stores
        ? m_stores->searchHistory.get()
        : nullptr;
}

AudioPairingStore *
ProfileStoreRuntime::audioPairingStore() const {
    return m_stores
        ? m_stores->audioPairing.get()
        : nullptr;
}

ProgressStore *
ProfileStoreRuntime::progressStore() const {
    return m_stores
        ? m_stores->progress.get()
        : nullptr;
}

HistoryStore *
ProfileStoreRuntime::historyStore() const {
    return m_stores
        ? m_stores->history.get()
        : nullptr;
}

ProfilePreferencesStore *
ProfileStoreRuntime::preferencesStore() const {
    return m_stores
        ? m_stores->preferences.get()
        : nullptr;
}

ActivityStore *
ProfileStoreRuntime::activityStore() const {
    return m_stores
        ? m_stores->activity.get()
        : nullptr;
}

RatingsReviewsStore *
ProfileStoreRuntime::ratingsReviewsStore() const {
    return m_stores
        ? m_stores->ratingsReviews.get()
        : nullptr;
}

TrackerConnectionService *
ProfileStoreRuntime::trackerConnectionService() const {
    return m_stores && m_stores->trackerDelivery
        ? m_stores->trackerDelivery->connectionService()
        : nullptr;
}

void ProfileStoreRuntime::prepareForQml(
    QQmlApplicationEngine *engine) {
    Q_ASSERT(engine);
    if (!engine)
        return;

    QQmlContext *context =
        engine->rootContext();
    if (!context)
        return;

    m_qmlContext = context;
    m_qmlContext->setContextProperty(
        QStringLiteral("ProfileContext"),
        &m_context);
    m_qmlContext->setContextProperty(
        QStringLiteral("ProfileRuntime"),
        this);

    if (!m_stores
        && m_context.activeProfile().kind()
            == ProfilePaths::Kind::Sealed) {
        m_stores = createSealedStores(nullptr);
    }
    bindContextProperties();
}

void ProfileStoreRuntime::flushPersonalStores() {
    if (m_stores && m_stores->progress)
        m_stores->progress->flush();
    if (m_stores && m_stores->ratingsReviews)
        m_stores->ratingsReviews->flush(nullptr);
    // Best-effort WAL merge, not required for correctness (every activity
    // fact already commits transactionally on insert) — just keeps the
    // on-disk .sqlite file current for anything that reads it directly
    // (adoption's file-safe copy). A failure here is silently ignored:
    // activity is observational and must never block store bring-up/flush.
    if (m_stores && m_stores->activity)
        m_stores->activity->checkpointForSafeCopy(nullptr);
}

bool ProfileStoreRuntime::prepareTrackerForDeactivation(QString *error) {
    emit profileDeactivationRequested();
    if (m_stores && m_stores->trackerScrobble
        && !m_stores->trackerScrobble->prepareForProfileDeactivation()) {
        const QString detail = m_stores->trackerScrobble->lastError();
        return setError(error, detail.isEmpty()
            ? QStringLiteral("Tracker playback could not be finalized before profile change.")
            : detail);
    }
    if (m_stores && m_stores->trackerConnectionRouter
        && !m_stores->trackerConnectionRouter->prepareForProfileDeactivation()) {
        return setError(error, QStringLiteral(
            "A tracker connection change could not be finalized before profile change."));
    }
    if (m_stores && m_stores->traktApi)
        m_stores->traktApi->deactivate();
    emit profileDeactivationCommitted();
    return true;
}

void ProfileStoreRuntime::configureRetentionPolicy(StoreSet *stores) const {
    if (!stores || !stores->preferences || !stores->searchHistory || !stores->activity)
        return;
    stores->searchHistory->setRetentionEnabled(stores->preferences->rememberSearchHistory());
    stores->activity->setRetentionEnabled(stores->preferences->keepActivityHistory());
    connect(stores->preferences.get(), &ProfilePreferencesStore::rememberSearchHistoryChanged,
            stores->searchHistory.get(), [p = stores->preferences.get(), s = stores->searchHistory.get()] {
                s->setRetentionEnabled(p->rememberSearchHistory());
            });
    connect(stores->preferences.get(), &ProfilePreferencesStore::keepActivityHistoryChanged,
            stores->activity.get(), [p = stores->preferences.get(), a = stores->activity.get()] {
                a->setRetentionEnabled(p->keepActivityHistory());
            });
}

bool ProfileStoreRuntime::suspendPersonalStoresForMigration(QString *error) {
    if (!m_stores)
        return true;
    if (!prepareTrackerForDeactivation(error))
        return false;

    flushPersonalStores();
    emit storesAboutToChange();
    clearContextProperties();
    m_stores.reset();
    m_sealedRoot.reset();
    emit storesChanged();
    return true;
}

bool ProfileStoreRuntime::activateAccountProfile(
    const QString &accountId,
    QString *error) {
    const auto paths =
        ProfilePaths::account(
            accountId,
            m_appDataRoot);
    if (!paths.has_value()) {
        return setError(
            error,
            QStringLiteral(
                "The account profile identifier is invalid."));
    }

    const ProfilePaths &current =
        m_context.activeProfile();

    if (current.kind() == ProfilePaths::Kind::Account) {
        if (current.profileId()
            == paths->profileId()) {
            return true;
        }

        return setError(
            error,
            QStringLiteral(
                "The active account profile must be sealed before another account opens."));
    }

    if (!QFileInfo::exists(paths->profileRoot())) {
        return setError(
            error,
            QStringLiteral(
                "The account profile has not been prepared."));
    }

    std::unique_ptr<StoreSet> next =
        createProfileStores(*paths, error);
    if (!next)
        return false;

    if (!prepareTrackerForDeactivation(error))
        return false;

    flushPersonalStores();
    emit storesAboutToChange();

    std::unique_ptr<StoreSet> previous =
        std::move(m_stores);
    m_stores = std::move(next);
    bindContextProperties();
    previous.reset();
    m_sealedRoot.reset();

    if (!m_context.activateAccount(
            accountId,
            m_appDataRoot)) {
        return setError(
            error,
            QStringLiteral(
                "The account profile could not be activated."));
    }

    emit storesChanged();
    return true;
}

bool ProfileStoreRuntime::activateLocalOnlyProfile(
    QString *error) {
    const ProfilePaths paths =
        ProfilePaths::localOnly(
            m_appDataRoot);

    if (!QDir().mkpath(
            paths.profileRoot())) {
        return setError(
            error,
            QStringLiteral(
                "The local-only profile directory could not be created."));
    }

    std::unique_ptr<StoreSet> next =
        createProfileStores(
            paths,
            error);
    if (!next)
        return false;

    if (!prepareTrackerForDeactivation(error))
        return false;

    flushPersonalStores();
    emit storesAboutToChange();

    std::unique_ptr<StoreSet> previous =
        std::move(m_stores);
    m_stores = std::move(next);
    bindContextProperties();
    previous.reset();
    m_sealedRoot.reset();
    m_context.activateLocalOnly(
        m_appDataRoot);
    emit storesChanged();
    return true;
}

bool ProfileStoreRuntime::sealAccountProfile(
    const QString &accountId,
    QString *error) {
    const auto expected =
        ProfilePaths::account(
            accountId,
            m_appDataRoot);
    if (!expected.has_value()) {
        return setError(
            error,
            QStringLiteral(
                "The account profile identifier is invalid."));
    }

    const ProfilePaths &current =
        m_context.activeProfile();

    if (current.kind() == ProfilePaths::Kind::Sealed)
        return true;

    if (current.kind() != ProfilePaths::Kind::Account
        || current.profileId()
            != expected->profileId()) {
        return setError(
            error,
            QStringLiteral(
                "The active personal profile does not match the account being sealed."));
    }

    std::unique_ptr<StoreSet> sealed =
        createSealedStores(error);
    if (!sealed)
        return false;

    if (!prepareTrackerForDeactivation(error))
        return false;

    flushPersonalStores();
    emit storesAboutToChange();

    std::unique_ptr<StoreSet> previous =
        std::move(m_stores);
    m_stores = std::move(sealed);
    bindContextProperties();
    previous.reset();

    m_context.activateSealed(
        m_appDataRoot);
    emit storesChanged();
    return true;
}

bool ProfileStoreRuntime::reloadLegacyProfile(
    QString *error) {
    if (m_stores) {
        return setError(
            error,
            QStringLiteral(
                "Personal store owners must be suspended before legacy state is reloaded."));
    }

    std::unique_ptr<StoreSet> next =
        createLegacyStores(error);
    if (!next) {
        if (error && error->isEmpty()) {
            *error = QStringLiteral(
                "The restored local personal stores could not be reopened.");
        }
        return false;
    }

    emit storesAboutToChange();
    m_stores = std::move(next);
    bindContextProperties();
    m_sealedRoot.reset();
    m_context.activateLegacyLocal();
    emit storesChanged();
    return true;
}

std::unique_ptr<ProfileStoreRuntime::StoreSet>
ProfileStoreRuntime::createSealedStores(
    QString *error) {
    const QString appDataRoot =
        ProfilePaths::sealed(
            m_appDataRoot)
            .appDataRoot();
    const QString sessionRoot =
        QDir(appDataRoot).filePath(
            QStringLiteral("profile-session"));

    if (!QDir().mkpath(sessionRoot)) {
        setError(
            error,
            QStringLiteral(
                "The sealed profile session directory could not be created."));
        return {};
    }

    auto sealedRoot =
        std::make_unique<QTemporaryDir>(
            QDir(sessionRoot).filePath(
                QStringLiteral("sealed-XXXXXX")));
    if (!sealedRoot->isValid()) {
        setError(
            error,
            QStringLiteral(
                "The sealed profile placeholder could not be created."));
        return {};
    }

    const QString root =
        sealedRoot->path();

    auto stores =
        std::make_unique<StoreSet>();
    stores->progress =
        std::make_unique<ProgressStore>(
            QDir(root).filePath(
                QStringLiteral("progress.ini")));
    stores->collection =
        std::make_unique<CollectionStore>(
            QDir(root).filePath(
                QStringLiteral("collection.ini")));
    stores->namedCollections = std::make_unique<NamedCollectionsStore>(
        QDir(root).filePath(QStringLiteral("named-collections-v2.json")));
    stores->searchHistory =
        std::make_unique<SearchHistoryStore>(
            QDir(root).filePath(
                QStringLiteral("search-history.ini")));
    stores->audioPairing =
        std::make_unique<AudioPairingStore>(
            QDir(root).filePath(
                QStringLiteral("audio-pairing.ini")));
    stores->preferences =
        std::make_unique<ProfilePreferencesStore>(
            QDir(root).filePath(
                QStringLiteral("preferences.ini")));
    stores->history =
        std::make_unique<HistoryStore>(
            QDir(root).filePath(
                QStringLiteral("history.ini")));
    stores->activity =
        std::make_unique<ActivityStore>(
            QDir(root).filePath(
                QStringLiteral("activity.sqlite")));
    configureRetentionPolicy(stores.get());
    stores->consumptionHistory = std::make_unique<ConsumptionHistoryBridge>(
        stores->activity.get(), stores->progress.get(), stores->history.get());
    QString projectionError;
    if (!stores->consumptionHistory->replayExisting(&projectionError))
        qWarning() << "Consumption history replay failed:" << projectionError;

    stores->trackerSyncCenter = std::make_unique<TrackerSyncCenterModel>();

    m_sealedRoot =
        std::move(sealedRoot);
    return stores;
}

std::unique_ptr<ProfileStoreRuntime::StoreSet>
ProfileStoreRuntime::createLegacyStores(QString *error) const {
    auto stores =
        std::make_unique<StoreSet>();

    stores->progress =
        m_legacyStorage.progressUsesExplicitIni()
        ? std::make_unique<ProgressStore>(
              m_legacyStorage.progressIniPath())
        : std::make_unique<ProgressStore>();

    stores->collection =
        m_legacyStorage.collectionUsesExplicitIni()
        ? std::make_unique<CollectionStore>(
              m_legacyStorage.collectionIniPath())
        : std::make_unique<CollectionStore>();
    stores->namedCollections = std::make_unique<NamedCollectionsStore>(
        m_legacyStorage.namedCollectionsPath());

    stores->searchHistory =
        m_legacyStorage.searchHistoryUsesExplicitIni()
        ? std::make_unique<SearchHistoryStore>(
              m_legacyStorage.searchHistoryIniPath())
        : std::make_unique<SearchHistoryStore>();

    stores->audioPairing =
        m_legacyStorage.audioPairingUsesExplicitIni()
        ? std::make_unique<AudioPairingStore>(
              m_legacyStorage.audioPairingIniPath())
        : std::make_unique<AudioPairingStore>();

    stores->preferences =
        m_legacyStorage.preferencesUseExplicitIni()
        ? std::make_unique<ProfilePreferencesStore>(
              m_legacyStorage.preferencesIniPath())
        : std::make_unique<ProfilePreferencesStore>();

    stores->history =
        m_legacyStorage.historyUsesExplicitIni()
        ? std::make_unique<HistoryStore>(
              m_legacyStorage.historyIniPath())
        : std::make_unique<HistoryStore>();
    stores->ratingsReviews =
        std::make_unique<RatingsReviewsStore>(
            m_legacyStorage.ratingsReviewsPath());
    if (!stores->ratingsReviews->healthy(error))
        return {};

    // activity.sqlite has no QSettings-registry backend to fall back to —
    // LegacyPersonalStateStorage always resolves an explicit durable path for
    // it (CPP-PORT-CONTRACT §17 "Legacy-local mode").
    stores->activity =
        std::make_unique<ActivityStore>(
            m_legacyStorage.activityDbPath());
    configureRetentionPolicy(stores.get());
    stores->consumptionHistory = std::make_unique<ConsumptionHistoryBridge>(
        stores->activity.get(), stores->progress.get(), stores->history.get());
    QString projectionError;
    if (!stores->consumptionHistory->replayExisting(&projectionError))
        qWarning() << "Consumption history replay failed:" << projectionError;

    stores->trackerSyncCenter = std::make_unique<TrackerSyncCenterModel>();

    return stores;
}

std::unique_ptr<ProfileStoreRuntime::StoreSet>
ProfileStoreRuntime::createProfileStores(
    const ProfilePaths &paths,
    QString *error) const {
    if (paths.kind()
        == ProfilePaths::Kind::Sealed
        || paths.kind()
            == ProfilePaths::Kind::LegacyLocal) {
        setError(
            error,
            QStringLiteral(
                "Sealed and legacy-local persistence are not explicit personal profiles."));
        return {};
    }

    if (!QDir().mkpath(paths.profileRoot())) {
        setError(
            error,
            QStringLiteral(
                "The personal profile directory could not be opened."));
        return {};
    }

    auto stores =
        std::make_unique<StoreSet>();

    stores->progress =
        std::make_unique<ProgressStore>(
            paths.progressIniPath());
    stores->collection =
        std::make_unique<CollectionStore>(
            paths.collectionIniPath());
    stores->namedCollections = std::make_unique<NamedCollectionsStore>(
        paths.namedCollectionsPath());
    stores->searchHistory =
        std::make_unique<SearchHistoryStore>(
            paths.searchHistoryIniPath());
    stores->audioPairing =
        std::make_unique<AudioPairingStore>(
            paths.audioPairingIniPath());
    stores->preferences =
        std::make_unique<ProfilePreferencesStore>(
            paths.preferencesIniPath());
    stores->history =
        std::make_unique<HistoryStore>(
            paths.historyIniPath());
    stores->ratingsReviews =
        std::make_unique<RatingsReviewsStore>(
            paths.ratingsReviewsPath());
    if (!stores->ratingsReviews->healthy(error))
        return {};
    stores->activity =
        std::make_unique<ActivityStore>(
            paths.activityDbPath());
    configureRetentionPolicy(stores.get());
    stores->consumptionHistory = std::make_unique<ConsumptionHistoryBridge>(
        stores->activity.get(), stores->progress.get(), stores->history.get());
    QString projectionError;
    if (!stores->consumptionHistory->replayExisting(&projectionError))
        qWarning() << "Consumption history replay failed:" << projectionError;

    stores->trackerDelivery = std::make_unique<TrackerDeliveryRuntime>(
        paths, stores->progress.get(), stores->activity.get(), stores->history.get());
    QString trackerDeliveryError;
    if (!stores->trackerDelivery->start(&trackerDeliveryError))
        qWarning() << "Tracker delivery recovery is unavailable:" << trackerDeliveryError;
    stores->trackerSettings = std::make_unique<TrackerSyncSettingsStore>(paths);
    stores->trackerImports = std::make_unique<TrackerImportStore>(
        paths, stores->trackerDelivery->mappingStore(),
        stores->trackerDelivery->connectionStore());
    stores->trackerImportOwner = std::make_unique<TrackerProgressImportOwner>(
        stores->progress.get());
    stores->trackerImports->recoverAsync(stores->trackerImportOwner.get(),
        [](bool recovered, const QString &error) {
            if (!recovered)
                qWarning() << "Tracker import recovery remains pending:" << error;
        });
    stores->trackerHistoryEvidence = std::make_unique<TrackerHistoryEvidenceStore>(
        paths, stores->trackerDelivery->mappingStore());
    const auto simklConfiguration = simklProductionConfiguration();
    if (simklConfiguration) {
        stores->simklApi = std::make_unique<SimklApiClient>(
            paths, *simklConfiguration);
    }
    const auto malConfiguration = malProductionConfiguration();
    if (malConfiguration) {
        stores->malApi = std::make_unique<MalApiClient>(
            paths, *malConfiguration);
        stores->malListState = std::make_unique<MalListStateStore>(paths);
    }
    const auto aniListConfiguration = aniListProductionConfiguration();
    if (aniListConfiguration) {
        stores->aniListApi = std::make_unique<AniListApiClient>(
            paths, *aniListConfiguration);
    }
    stores->trackerScrobble = std::make_unique<TrackerScrobbleRuntime>(
        paths, stores->trackerDelivery->connectionStore(),
        stores->trackerDelivery->mappingStore(), stores->simklApi.get());
    const auto traktConfiguration = traktProductionConfiguration();
    if (traktConfiguration) {
        stores->traktApi = std::make_unique<TraktApiClient>(
            paths, *traktConfiguration);
        stores->trackerScrobble->setProviderTransport(
            TrackerProviderId::Trakt, stores->traktApi.get());
    }
    stores->trackerScrobble->setSyncSettingsStore(stores->trackerSettings.get());
    QString trackerScrobbleError;
    if (!stores->trackerScrobble->start(&trackerScrobbleError))
        qWarning() << "Tracker playback tracking is unavailable:" << trackerScrobbleError;
    TrackerScrobbleRuntime *scrobbleRuntime = stores->trackerScrobble.get();
    stores->trackerSyncCenter = std::make_unique<TrackerSyncCenterModel>(
        stores->trackerDelivery->connectionStore(), stores->trackerImports.get(),
        stores->trackerDelivery->deliveryStore(), stores->trackerScrobble->store(),
        stores->trackerSettings.get(), trackerBuiltInProviderCatalog(),
        [scrobbleRuntime](const QString &providerKey, bool enabled) {
            return scrobbleRuntime->setLivePlaybackTrackingEnabled(providerKey, enabled);
        },
        [scrobbleRuntime] { scrobbleRuntime->resumeAfterGlobalSyncEnabled(); },
        [paths, deliveryRuntime = stores->trackerDelivery.get(), scrobbleRuntime,
         simklApi = stores->simklApi.get(), malApi = stores->malApi.get(),
         aniListApi = stores->aniListApi.get(),
         traktApi = stores->traktApi.get(),
         malListState = stores->malListState.get()](
            const QString &providerKey, const QString &choice, QString *error) {
            const auto providerId = trackerProviderIdFromKey(providerKey);
            if (!providerId) {
                if (error)
                    *error = QStringLiteral("The tracker selection is invalid.");
                return false;
            }
            TrackerDisconnectChoice disconnectChoice;
            if (choice == QLatin1String("keep_paused"))
                disconnectChoice = TrackerDisconnectChoice::KeepPaused;
            else if (choice == QLatin1String("discard_known_unsent"))
                disconnectChoice = TrackerDisconnectChoice::DiscardKnownUnsent;
            else {
                if (error)
                    *error = QStringLiteral("The disconnect choice is invalid.");
                return false;
            }
            WindowsTrackerCredentialVault vault;
            const auto disconnect = [&] {
                const bool disconnected = TrackerLifecycleCoordinator::disconnect(
                    paths, *providerId, disconnectChoice, vault,
                    *deliveryRuntime->connectionStore(), *deliveryRuntime->mappingStore(),
                    *deliveryRuntime->deliveryStore(), *scrobbleRuntime->store(), error);
                if (disconnected && *providerId == TrackerProviderId::Mal
                    && malListState) {
                    QString ignored;
                    malListState->clear(&ignored);
                }
                return disconnected;
            };
            if (*providerId == TrackerProviderId::Simkl && simklApi)
                return simklApi->disconnectThenRevoke(disconnect);
            if (*providerId == TrackerProviderId::Mal && malApi)
                return malApi->disconnectThenForget(disconnect);
            if (*providerId == TrackerProviderId::AniList && aniListApi)
                return aniListApi->disconnectThenForget(disconnect);
            if (*providerId == TrackerProviderId::Trakt && traktApi)
                return traktApi->disconnectThenRevoke(disconnect);
            return disconnect();
        }, stores->trackerHistoryEvidence.get(),
        [deliveryRuntime = stores->trackerDelivery.get()](QString *error) {
            return deliveryRuntime->refreshCurrentFacts(error);
        });
    stores->trackerSyncCenter->setImportOwner(stores->trackerImportOwner.get());
    QObject::connect(stores->trackerSyncCenter.get(),
                     &TrackerSyncCenterModel::modelChanged,
                     stores->trackerScrobble.get(),
                     &TrackerScrobbleRuntime::refreshLegacyPlaybackRelaySuppression);
    stores->trackerSyncCenter->setTitleMatching(
        stores->trackerDelivery->mappingStore(), stores->trackerImportOwner.get());
    if (stores->simklApi) {
        stores->simklSync = std::make_unique<SimklSyncRuntime>(
            stores->trackerDelivery->connectionStore(),
            stores->trackerDelivery->mappingStore(), stores->trackerImports.get(),
            stores->trackerImportOwner.get(), stores->trackerHistoryEvidence.get(),
            stores->trackerDelivery->deliveryStore(),
            stores->trackerDelivery->canonicalSource(), stores->trackerSettings.get(),
            stores->trackerSyncCenter.get(), stores->simklApi.get());
        QObject::connect(stores->trackerSyncCenter.get(),
                         &TrackerSyncCenterModel::syncAllRequested,
                         stores->simklSync.get(), &SimklSyncRuntime::syncAll);
    }
    if (stores->malApi && stores->malListState) {
        stores->malSync = std::make_unique<MalSyncRuntime>(
            stores->trackerDelivery->connectionStore(),
            stores->trackerDelivery->mappingStore(), stores->trackerImports.get(),
            stores->trackerImportOwner.get(),
            stores->trackerDelivery->deliveryStore(),
            stores->trackerDelivery->canonicalSource(), stores->trackerSettings.get(),
            stores->trackerSyncCenter.get(), stores->malApi.get(),
            stores->malListState.get());
        QObject::connect(stores->trackerSyncCenter.get(),
                         &TrackerSyncCenterModel::syncAllRequested,
                         stores->malSync.get(), &MalSyncRuntime::syncAll);
    }
    if (stores->traktApi) {
        stores->traktSync = std::make_unique<TraktSyncRuntime>(
            stores->trackerDelivery->connectionStore(),
            stores->trackerDelivery->mappingStore(), stores->trackerImports.get(),
            stores->trackerImportOwner.get(), stores->trackerHistoryEvidence.get(),
            stores->trackerDelivery->deliveryStore(),
            stores->trackerDelivery->canonicalSource(), stores->trackerSettings.get(),
            stores->trackerSyncCenter.get(), stores->traktApi.get());
        QObject::connect(stores->trackerSyncCenter.get(),
                         &TrackerSyncCenterModel::syncAllRequested,
                         stores->traktSync.get(), &TraktSyncRuntime::syncAll);
    }
    // AniList's connection controller reports reconnect-required to its sync
    // runtime's owner; the Sync Center connect UI goes through the router.
    stores->aniListConnection = std::make_unique<AniListConnectionController>(
        paths, stores->trackerDelivery->connectionStore());
    QObject::connect(stores->aniListConnection.get(),
                     &AniListConnectionController::stateChanged,
                     stores->trackerSyncCenter.get(), &TrackerSyncCenterModel::refresh);
    if (stores->aniListApi) {
        stores->aniListSync = std::make_unique<AniListSyncRuntime>(
            stores->trackerDelivery->connectionStore(),
            stores->trackerDelivery->mappingStore(), stores->trackerImports.get(),
            stores->trackerImportOwner.get(),
            stores->trackerDelivery->deliveryStore(),
            stores->trackerDelivery->canonicalSource(), stores->trackerSettings.get(),
            stores->trackerSyncCenter.get(), stores->aniListApi.get(),
            stores->aniListConnection.get());
        QObject::connect(stores->trackerSyncCenter.get(),
                         &TrackerSyncCenterModel::syncAllRequested,
                         stores->aniListSync.get(), &AniListSyncRuntime::syncAll);
    }
    if (stores->simklSync || stores->malSync || stores->traktSync
        || stores->aniListSync) {
        SimklSyncRuntime *simklSync = stores->simklSync.get();
        MalSyncRuntime *malSync = stores->malSync.get();
        TraktSyncRuntime *traktSync = stores->traktSync.get();
        AniListSyncRuntime *aniListSync = stores->aniListSync.get();
        stores->trackerSyncCenter->setExportReview(
            stores->trackerDelivery->canonicalSource(),
            [simklSync, malSync, traktSync, aniListSync](
                const TrackerConnection &connection,
                const QList<TrackerDeliveryFact> &facts,
                TrackerSyncCenterModel::ExportSnapshotCompletion completion) {
                if (connection.providerId == TrackerProviderId::Simkl && simklSync) {
                    simklSync->readExportSnapshotAsync(connection, facts,
                                                       std::move(completion));
                    return;
                }
                if (connection.providerId == TrackerProviderId::Mal && malSync) {
                    malSync->readExportSnapshotAsync(connection, facts,
                                                     std::move(completion));
                    return;
                }
                if (connection.providerId == TrackerProviderId::Trakt && traktSync) {
                    traktSync->readExportSnapshotAsync(connection, facts,
                                                       std::move(completion));
                    return;
                }
                if (connection.providerId == TrackerProviderId::AniList && aniListSync) {
                    aniListSync->readExportSnapshotAsync(connection, facts,
                                                         std::move(completion));
                    return;
                }
                completion(std::nullopt);
            });
    } else {
        stores->trackerSyncCenter->setExportReview(
            stores->trackerDelivery->canonicalSource(), {});
    }
    stores->simklConnection = std::make_unique<SimklConnectionController>(
        paths, stores->trackerDelivery->connectionStore(),
        stores->trackerSyncCenter.get());
    stores->malConnection = std::make_unique<MalConnectionController>(
        paths, stores->trackerDelivery->connectionStore(),
        stores->trackerSyncCenter.get());
    stores->traktConnection = std::make_unique<TraktConnectionController>(
        paths, stores->trackerDelivery->connectionStore(),
        stores->trackerSyncCenter.get());
    stores->trackerConnectionRouter = std::make_unique<TrackerConnectionRouter>(
        stores->simklConnection.get(), stores->malConnection.get(),
        stores->traktConnection.get(), stores->aniListConnection.get(), nullptr);
    stores->trackerSyncCenter->setReconnectRequiredSource(
        [aniList = stores->aniListConnection.get()](TrackerProviderId providerId) {
            return providerId == TrackerProviderId::AniList && aniList
                && aniList->reconnectRequired();
        });
    // Connection readiness belongs to the concrete native provider action,
    // not the compile-time provider catalogue or a cross-provider OR gate.
    stores->trackerSyncCenter->setConnectionAvailabilitySource(
        [simkl = stores->simklConnection.get(),
         mal = stores->malConnection.get(),
         trakt = stores->traktConnection.get(),
         aniList = stores->aniListConnection.get(),
         aniListSync = stores->aniListSync.get()](TrackerProviderId providerId) {
            using Availability = TrackerSyncCenterModel::ConnectAvailability;
            WindowsTrackerCredentialVault vault;
            if (!vault.isAvailable())
                return Availability::CredentialStorageUnavailable;
            bool ready = false;
            switch (providerId) {
            case TrackerProviderId::Simkl: ready = simkl && simkl->available(); break;
            case TrackerProviderId::Mal: ready = mal && mal->available(); break;
            case TrackerProviderId::Trakt: ready = trakt && trakt->available(); break;
            case TrackerProviderId::AniList:
                ready = aniList && aniList->available()
                    && aniListSync && aniListSync->available();
                break;
            }
            return ready ? Availability::Ready : Availability::ProviderServiceUnavailable;
        });
    QObject::connect(stores->trackerConnectionRouter.get(),
                     &TrackerConnectionRouter::stateChanged,
                     stores->trackerSyncCenter.get(), &TrackerSyncCenterModel::refresh);
    if (stores->simklSync) {
        QObject::connect(stores->trackerConnectionRouter.get(),
                         &TrackerConnectionRouter::connectionEstablished,
                         stores->simklSync.get(),
                         &SimklSyncRuntime::connectionEstablished);
        stores->simklSync->start();
    }
    if (stores->malSync) {
        QObject::connect(stores->trackerConnectionRouter.get(),
                         &TrackerConnectionRouter::connectionEstablished,
                         stores->malSync.get(),
                         &MalSyncRuntime::connectionEstablished);
        stores->malSync->start();
    }
    if (stores->aniListSync) {
        QObject::connect(stores->aniListConnection.get(),
                         &AniListConnectionController::connectionEstablished,
                         stores->aniListSync.get(),
                         &AniListSyncRuntime::connectionEstablished);
        stores->aniListSync->start();
    }
    if (stores->traktSync) {
        QObject::connect(stores->trackerConnectionRouter.get(),
                         &TrackerConnectionRouter::connectionEstablished,
                         stores->traktApi.get(),
                         [api = stores->traktApi.get()](const QString &providerKey) {
                             if (providerKey == QLatin1String("trakt"))
                                 api->resetForConnection();
                         });
        QObject::connect(stores->trackerConnectionRouter.get(),
                         &TrackerConnectionRouter::connectionEstablished,
                         stores->traktSync.get(),
                         &TraktSyncRuntime::connectionEstablished);
        stores->traktSync->start();
    }
    QObject::connect(stores->progress.get(), &ProgressStore::healthChanged,
                     stores->trackerSyncCenter.get(), &TrackerSyncCenterModel::refresh);

    return stores;
}

void ProfileStoreRuntime::bindContextProperties() {
    if (!m_qmlContext || !m_stores)
        return;

    m_qmlContext->setContextProperty(
        QStringLiteral("Progress"),
        m_stores->progress.get());
    m_qmlContext->setContextProperty(
        QStringLiteral("Collection"),
        m_stores->collection.get());
    m_qmlContext->setContextProperty(
        QStringLiteral("NamedCollections"),
        m_stores->namedCollections.get());
    m_qmlContext->setContextProperty(
        QStringLiteral("SearchHistory"),
        m_stores->searchHistory.get());
    m_qmlContext->setContextProperty(
        QStringLiteral("AudioPairing"),
        m_stores->audioPairing.get());
    m_qmlContext->setContextProperty(
        QStringLiteral("ProfilePreferences"),
        m_stores->preferences.get());
    m_qmlContext->setContextProperty(
        QStringLiteral("ProfileHistory"),
        m_stores->history.get());
    m_qmlContext->setContextProperty(
        QStringLiteral("ProfileActivity"),
        m_stores->activity.get());
    m_qmlContext->setContextProperty(
        QStringLiteral("ProfileTrackers"),
        m_stores->trackerScrobble.get());
    m_qmlContext->setContextProperty(
        QStringLiteral("TrackerSyncCenter"),
        m_stores->trackerSyncCenter.get());
    m_qmlContext->setContextProperty(
        QStringLiteral("TrackerConnection"),
        m_stores->trackerConnectionRouter.get());
    m_qmlContext->setContextProperty(
        QStringLiteral("ProfileConsumptionHistory"),
        m_stores->consumptionHistory.get());
}

void ProfileStoreRuntime::clearContextProperties() {
    if (!m_qmlContext)
        return;

    m_qmlContext->setContextProperty(
        QStringLiteral("Progress"),
        static_cast<QObject *>(nullptr));
    m_qmlContext->setContextProperty(
        QStringLiteral("Collection"),
        static_cast<QObject *>(nullptr));
    m_qmlContext->setContextProperty(
        QStringLiteral("NamedCollections"),
        static_cast<QObject *>(nullptr));
    m_qmlContext->setContextProperty(
        QStringLiteral("SearchHistory"),
        static_cast<QObject *>(nullptr));
    m_qmlContext->setContextProperty(
        QStringLiteral("AudioPairing"),
        static_cast<QObject *>(nullptr));
    m_qmlContext->setContextProperty(
        QStringLiteral("ProfilePreferences"),
        static_cast<QObject *>(nullptr));
    m_qmlContext->setContextProperty(
        QStringLiteral("ProfileHistory"),
        static_cast<QObject *>(nullptr));
    m_qmlContext->setContextProperty(
        QStringLiteral("ProfileActivity"),
        static_cast<QObject *>(nullptr));
    m_qmlContext->setContextProperty(
        QStringLiteral("ProfileTrackers"),
        static_cast<QObject *>(nullptr));
    m_qmlContext->setContextProperty(
        QStringLiteral("TrackerSyncCenter"),
        static_cast<QObject *>(nullptr));
    m_qmlContext->setContextProperty(
        QStringLiteral("TrackerConnection"),
        static_cast<QObject *>(nullptr));
    m_qmlContext->setContextProperty(
        QStringLiteral("ProfileConsumptionHistory"),
        static_cast<QObject *>(nullptr));
}

bool ProfileStoreRuntime::setError(
    QString *error,
    const QString &message) {
    if (error)
        *error = message;
    return false;
}
