// ExtensionsStore.cpp — see ExtensionsStore.h for the contract.

#include "ExtensionsStore.h"
#include "../nuvio/NuvioManifest.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSet>
#include <QStandardPaths>
#include <QUrl>

#include <utility>

namespace {
constexpr int kManifestTimeoutMs = 12000;
constexpr int kDescriptionCap = 400;
// The slimmed-manifest shape. 1 (unmarked) dropped every extra's `options` and the catalog's
// `genres`, so installed addons offered no genres, years or languages in Discover. 2 keeps them;
// an installed row still on 1 is re-fetched once (refreshStaleManifests).
constexpr int kSlimVersion = 2;
constexpr int kMaxExtraOptions = 1000;
constexpr int kMaxProfileTheatreRows = 64;
constexpr int kMaxProfileTransportUrlLength = 2048;
constexpr auto kRetiredLibriVoxId = "colosseum.well.librivox";
constexpr auto kRetiredLibriVoxUrl = "colosseum://well/librivox";
constexpr auto kTankorentId = "colosseum.well.indexers";
constexpr auto kLegacyNyaaId = "colosseum.well.nyaa";
constexpr auto kLegacyNyaaUrl = "colosseum://well/nyaa";

QVariantMap optionalNativeSourceManifest(const QString &url)
{
    if (url != QStringLiteral("colosseum://well/tankoyomi-comics")) return {};
    QFile file(QStringLiteral(":/tankoyomi-comics/manifest.json"));
    if (!file.open(QIODevice::ReadOnly)) return {};
    return QJsonDocument::fromJson(file.readAll()).object().toVariantMap();
}

QStringList stringListValue(const QVariant &value)
{
    const QStringList direct = value.toStringList();
    if (!direct.isEmpty())
        return direct;
    QStringList result;
    for (const QVariant &entry : value.toList()) {
        const QString text = entry.toString();
        if (!text.isEmpty())
            result.append(text);
    }
    return result;
}

// Cached profiles and older remote manifests can still supply the old branding.
// Keep transport, configuration and identity intact. AddonLogo resolves local art by ID.
void applyNativeBrand(const QString &id, QVariantMap &manifest)
{
    QString name;
    if (id == QLatin1String(kTankorentId))
        name = QStringLiteral("Portus");
    else if (id == QLatin1String("colosseum.well.tankoyomi"))
        name = QStringLiteral("Folio");
    else if (id == QLatin1String("colosseum.well.tankoyomi-comics"))
        name = QStringLiteral("Mosaic");
    else
        return;

    manifest.insert(QStringLiteral("name"), name);
    manifest.remove(QStringLiteral("logo"));
    if (manifest.contains(QStringLiteral("description"))) {
        QString description = manifest.value(QStringLiteral("description")).toString();
        description.replace(QStringLiteral("Tankoyomi Comics"), QStringLiteral("Mosaic"));
        description.replace(QStringLiteral("Tankoyomi"), QStringLiteral("Folio"));
        description.replace(QStringLiteral("Tankorent"), QStringLiteral("Portus"));
        manifest.insert(QStringLiteral("description"), description);
    }
}

QVariantMap tankorentManifest(QVariantMap manifest)
{
    QStringList types = stringListValue(manifest.value(QStringLiteral("types")));
    if (!types.contains(QStringLiteral("manga")))
        types.append(QStringLiteral("manga"));
    if (!types.contains(QStringLiteral("audiobook")))
        types.append(QStringLiteral("audiobook"));
    if (!types.contains(QStringLiteral("comic")))
        types.append(QStringLiteral("comic"));
    manifest.insert(QStringLiteral("types"), types);
    return manifest;
}

QString transportIdentity(const QString &transportUrl)
{
    if (transportUrl.isEmpty() || transportUrl.size() > kMaxProfileTransportUrlLength
        || transportUrl.trimmed() != transportUrl) {
        return {};
    }
    const QUrl parsed(transportUrl, QUrl::StrictMode);
    const QString scheme = parsed.scheme().toLower();
    if (!parsed.isValid()
        || (scheme != QLatin1String("http") && scheme != QLatin1String("https"))
        || parsed.host().isEmpty() || !parsed.userInfo().isEmpty()
        || parsed.hasFragment()) {
        return {};
    }
    QString normalized = scheme + QStringLiteral("://") + parsed.host().toLower();
    if (parsed.port() >= 0)
        normalized += QStringLiteral(":%1").arg(parsed.port());
    const QString path = parsed.path(QUrl::FullyEncoded);
    normalized += path.isEmpty() ? QStringLiteral("/") : path;
    if (parsed.hasQuery())
        normalized += QLatin1Char('?') + parsed.query(QUrl::FullyEncoded);
    return normalized;
}
// Generation of the house roster. 1 = the original four Theatre rows. 2 added the
// Tankoban and Biblio catalogues and wells, so those two worlds stop being empty
// tabs. 3 retired the WeebCentral/GetComics catalogue rows and emptied the house
// descriptions. 4 renamed the vault row to "Colosseum Grand Database".
// 7 gave the universes their real names and artwork.
// 8 seeds the keyless VidKing hosted-player extension into Theatre (enabled, removable).
// 9 seeds NoTorrent as Theatre's direct-HTTP source (measured 18/18 coverage, House HTTP slice 3).
// 10 retires VidKing (House HTTP slice 4, Hemanth 2026-08-07): the hosted-player surface is
//    removed from the app, so the row is pulled from every installed profile.
// Bump this whenever a house row is added, retired, OR its manifest copy changes —
// the migration re-runs once and now refreshes existing rows as well as adding new ones.
// 26 refreshes only the names and artwork of installed native extensions.
constexpr int kHouseDefaultsVersion = 26;
}

ExtensionsStore::ExtensionsStore(QNetworkAccessManager* nam, QObject* parent)
    : QObject(parent), m_nam(nam)
{
    loadIndex();
    const auto retired = m_items.removeIf([](const QVariantMap &row) {
        return row.value(QStringLiteral("id")).toString() == QLatin1String(kRetiredLibriVoxId)
            || row.value(QStringLiteral("transportUrl")).toString()
                   .compare(QLatin1String(kRetiredLibriVoxUrl), Qt::CaseInsensitive) == 0;
    });
    if (m_items.isEmpty())
        seed();
    else if (m_defaultsVersion < kHouseDefaultsVersion)
        migrateDefaults();
    else if (retired)
        saveIndex();

    m_globalItems = m_items;
    // A migrated index must never re-publish its old Theatre rows while the
    // profile runtime is still sealed. Older defaults migrations can add house
    // rows back before this constructor reaches here, so remove them again and
    // retain only the public template used for brand-new profiles.
    if (m_legacyTheatreMigrated) {
        if (m_theatreDefaults.isEmpty()) {
            for (const QVariantMap &item : theatreRows(m_globalItems)) {
                if (isSafeTheatreDefault(item))
                    m_theatreDefaults.append(item);
            }
        }
        m_globalItems = nonTheatreRows(m_globalItems);
        m_items = m_globalItems;
        saveGlobalIndex(m_globalItems,
                        m_legacyTheatreMigrated,
                        m_legacyTheatreMigrationProfileId,
                        m_theatreDefaults);
    }
}

// ---------------------------------------------------------------- persistence

QString ExtensionsStore::indexPath() const
{
    const QString base = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    return base + QStringLiteral("/extensions/installed.json");
}

void ExtensionsStore::loadIndex()
{
    QFile f(indexPath());
    if (!f.open(QIODevice::ReadOnly))
        return;
    const QJsonDocument doc = QJsonDocument::fromJson(f.readAll());
    const QJsonObject root = doc.object();
    // Absent key = written before house defaults were versioned, i.e. generation 1.
    m_defaultsVersion = root.value(QStringLiteral("defaultsVersion")).toInt(1);
    m_tankorentNyaaSelected = root.value(QStringLiteral("tankorentNyaaSelected")).toBool(true);
    m_tankorentAbbSelected = root.value(QStringLiteral("tankorentAbbSelected")).toBool(true);
    m_tankorentGetComicsSelected = root.value(QStringLiteral("tankorentGetComicsSelected")).toBool(true);
    m_tankorentLibgenSelected = root.value(QStringLiteral("tankorentLibgenSelected")).toBool(true);
    const QJsonArray arr = root.value(QStringLiteral("extensions")).toArray();
    m_items.clear();
    for (const QJsonValue& v : arr) {
        const QVariantMap e = v.toObject().toVariantMap();
        const QString id = e.value(QStringLiteral("id")).toString();
        if (!id.isEmpty() && id != QLatin1String(VinylResolverId) && id != QLatin1String(TurntableId))
            m_items.append(e);
    }
    const QJsonObject migration = root.value(QStringLiteral("theatreProfileMigration")).toObject();
    m_legacyTheatreMigrated = migration.value(QStringLiteral("version")).toInt() == 1
        && migration.value(QStringLiteral("state")).toString() == QStringLiteral("committed")
        && !migration.value(QStringLiteral("profileId")).toString().isEmpty();
    m_legacyTheatreMigrationProfileId = migration.value(QStringLiteral("profileId")).toString();
    for (const QJsonValue &value : root.value(QStringLiteral("theatreDefaults")).toArray()) {
        const QVariantMap item = value.toObject().toVariantMap();
        if (isSafeTheatreDefault(item))
            m_theatreDefaults.append(item);
    }
}

bool ExtensionsStore::saveGlobalIndex(const QList<QVariantMap>& items,
                                      bool legacyTheatreMigrated,
                                      const QString& migrationProfileId,
                                      const QList<QVariantMap>& theatreDefaults) const
{
    QDir().mkpath(QFileInfo(indexPath()).absolutePath());
    QJsonArray arr;
    for (const QVariantMap& e : items)
        arr.append(QJsonObject::fromVariantMap(e));
    QJsonObject root;
    root.insert(QStringLiteral("v"), 1);
    root.insert(QStringLiteral("defaultsVersion"), kHouseDefaultsVersion);
    root.insert(QStringLiteral("tankorentNyaaSelected"), m_tankorentNyaaSelected);
    root.insert(QStringLiteral("tankorentAbbSelected"), m_tankorentAbbSelected);
    root.insert(QStringLiteral("tankorentGetComicsSelected"), m_tankorentGetComicsSelected);
    root.insert(QStringLiteral("tankorentLibgenSelected"), m_tankorentLibgenSelected);
    root.insert(QStringLiteral("extensions"), arr);

    if (legacyTheatreMigrated) {
        root.insert(QStringLiteral("theatreProfileMigration"), QJsonObject{
            {QStringLiteral("version"), 1},
            {QStringLiteral("state"), QStringLiteral("committed")},
            {QStringLiteral("profileId"), migrationProfileId}});
    }
    QJsonArray defaults;
    for (const QVariantMap &item : theatreDefaults)
        defaults.append(QJsonObject::fromVariantMap(item));
    root.insert(QStringLiteral("theatreDefaults"), defaults);

    QSaveFile f(indexPath());
    if (!f.open(QIODevice::WriteOnly))
        return false;
    if (f.write(QJsonDocument(root).toJson(QJsonDocument::Indented)) < 0)
        return false;
    return f.commit();
}

bool ExtensionsStore::saveProfileIndex(const QString& path,
                                       const QString& profileId,
                                       const QList<QVariantMap>& items)
{
    if (path.trimmed().isEmpty() || profileId.trimmed().isEmpty())
        return false;
    QDir().mkpath(QFileInfo(path).absolutePath());
    QJsonArray rows;
    for (const QVariantMap &item : items)
        rows.append(QJsonObject::fromVariantMap(item));
    const QJsonObject root{
        {QStringLiteral("version"), 1},
        {QStringLiteral("profileId"), profileId},
        {QStringLiteral("extensions"), rows}};
    QSaveFile f(path);
    if (!f.open(QIODevice::WriteOnly))
        return false;
    if (f.write(QJsonDocument(root).toJson(QJsonDocument::Indented)) < 0)
        return false;
    return f.commit();
}

bool ExtensionsStore::loadProfileIndex(const QString& path,
                                       const QString& profileId,
                                       QList<QVariantMap>* items)
{
    if (!items || path.trimmed().isEmpty() || profileId.trimmed().isEmpty())
        return false;
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        return false;
    const QJsonDocument document = QJsonDocument::fromJson(file.readAll());
    const QJsonObject root = document.object();
    if (root.value(QStringLiteral("version")).toInt() != 1
        || root.value(QStringLiteral("profileId")).toString() != profileId
        || !root.value(QStringLiteral("extensions")).isArray()
        || root.value(QStringLiteral("extensions")).toArray().size()
            > kMaxProfileTheatreRows) {
        return false;
    }
    QList<QVariantMap> loaded;
    QSet<QString> identities;
    for (const QJsonValue &value : root.value(QStringLiteral("extensions")).toArray()) {
        const QVariantMap item = value.toObject().toVariantMap();
        const QString identity = transportIdentity(
            item.value(QStringLiteral("transportUrl")).toString());
        if (!isTheatreCompatible(item) || identity.isEmpty()
            || identities.contains(identity)) {
            return false;
        }
        identities.insert(identity);
        loaded.append(item);
    }
    *items = loaded;
    return true;
}

bool ExtensionsStore::isTheatreCompatible(const QVariantMap& item)
{
    const QString id = item.value(QStringLiteral("id")).toString();
    if (id == QLatin1String(VinylResolverId) || id == QLatin1String(TurntableId))
        return false;
    const QString url = item.value(QStringLiteral("transportUrl")).toString();
    if (transportIdentity(url).isEmpty()) {
        return false;
    }
    const QStringList types = stringListValue(item.value(QStringLiteral("manifest")).toMap()
        .value(QStringLiteral("types")));
    return types.contains(QStringLiteral("movie"))
        || types.contains(QStringLiteral("series"))
        || types.contains(QStringLiteral("anime"));
}

bool ExtensionsStore::isSafeTheatreDefault(const QVariantMap& item)
{
    static const QSet<QString> safeUrls{
        QStringLiteral("https://v3-cinemeta.strem.io/manifest.json"),
        QStringLiteral("https://addon.notorrent2.workers.dev/manifest.json"),
        QStringLiteral("https://anime-kitsu.strem.fun/manifest.json")};
    return isTheatreCompatible(item)
        && safeUrls.contains(item.value(QStringLiteral("transportUrl")).toString().toLower());
}

QList<QVariantMap> ExtensionsStore::theatreRows(const QList<QVariantMap>& items)
{
    QList<QVariantMap> result;
    for (const QVariantMap &item : items) {
        if (isTheatreCompatible(item))
            result.append(item);
    }
    return result;
}

QList<QVariantMap> ExtensionsStore::nonTheatreRows(const QList<QVariantMap>& items)
{
    QList<QVariantMap> result;
    for (const QVariantMap &item : items) {
        if (!isTheatreCompatible(item))
            result.append(item);
    }
    return result;
}

void ExtensionsStore::rebuildActiveItems()
{
    m_items = m_globalItems;
    for (const QVariantMap &item : m_profileTheatreItems)
        m_items.append(item);
}

bool ExtensionsStore::saveIndex()
{
    if (m_activeTheatreIndexPath.isEmpty()) {
        if (!saveGlobalIndex(m_items,
                             m_legacyTheatreMigrated,
                             m_legacyTheatreMigrationProfileId,
                             m_theatreDefaults)) {
            return false;
        }
        m_globalItems = m_items;
        return true;
    }

    const QList<QVariantMap> globalItems = nonTheatreRows(m_items);
    const QList<QVariantMap> profileItems = theatreRows(m_items);
    const bool globalChanged = globalItems != m_globalItems;
    const bool profileChanged = profileItems != m_profileTheatreItems;
    if (globalChanged && profileChanged)
        return false;
    if (profileChanged
        && !saveProfileIndex(m_activeTheatreIndexPath, m_activeProfileId, profileItems)) {
        return false;
    }
    if (globalChanged
        && !saveGlobalIndex(globalItems,
                            m_legacyTheatreMigrated,
                            m_legacyTheatreMigrationProfileId,
                            m_theatreDefaults)) {
        return false;
    }
    if (globalChanged)
        m_globalItems = globalItems;
    if (profileChanged)
        m_profileTheatreItems = profileItems;
    return true;
}

bool ExtensionsStore::activateProfile(const QString& profileId,
                                      const QString& theatreIndexPath)
{
    if (profileId.trimmed().isEmpty() || theatreIndexPath.trimmed().isEmpty())
        return false;

    const QString normalizedPath = QDir::cleanPath(
        QFileInfo(theatreIndexPath).absoluteFilePath());
    QList<QVariantMap> selected;
    if (!m_legacyTheatreMigrated) {
        const QList<QVariantMap> legacyTheatre = theatreRows(m_globalItems);
        const QList<QVariantMap> migratedGlobal = nonTheatreRows(m_globalItems);
        QList<QVariantMap> defaults;
        for (const QVariantMap &item : legacyTheatre) {
            if (isSafeTheatreDefault(item))
                defaults.append(item);
        }
        if (defaults.isEmpty())
            defaults = m_theatreDefaults;

        QList<QVariantMap> existing;
        if (loadProfileIndex(normalizedPath, profileId, &existing)) {
            selected = existing;
            for (const QVariantMap &item : legacyTheatre) {
                bool present = false;
                for (const QVariantMap &candidate : std::as_const(selected)) {
                    if (candidate.value(QStringLiteral("transportUrl"))
                        == item.value(QStringLiteral("transportUrl"))) {
                        present = true;
                        break;
                    }
                }
                if (!present)
                    selected.append(item);
            }
        } else {
            selected = legacyTheatre;
        }
        if (!saveProfileIndex(normalizedPath, profileId, selected)
            || !saveGlobalIndex(migratedGlobal, true, profileId, defaults)) {
            return false;
        }
        m_globalItems = migratedGlobal;
        m_theatreDefaults = defaults;
        m_legacyTheatreMigrated = true;
        m_legacyTheatreMigrationProfileId = profileId;
    } else if (!loadProfileIndex(normalizedPath, profileId, &selected)) {
        selected = m_theatreDefaults;
        if (!saveProfileIndex(normalizedPath, profileId, selected))
            return false;
    }

    if (selected.isEmpty()
        && !loadProfileIndex(normalizedPath, profileId, &selected)) {
        return false;
    }
    m_activeProfileId = profileId;
    m_activeTheatreIndexPath = normalizedPath;
    m_profileTheatreItems = selected;
    ++m_profileGeneration;
    m_previewCache.clear();
    rebuildActiveItems();
    bump();
    refreshStaleManifests();
    return true;
}

// Installed Theatre addons whose manifest copy predates kSlimVersion lost their filter options.
// Re-fetch each one quietly and replace only its manifest (switch, order, install time stay).
// A failed fetch keeps the old copy and tries again next launch.
void ExtensionsStore::refreshStaleManifests()
{
    if (!m_nam)
        return;
    for (const QVariantMap& item : std::as_const(m_profileTheatreItems)) {
        if (item.value(QStringLiteral("core")).toBool())
            continue;
        const QVariantMap manifest = item.value(QStringLiteral("manifest")).toMap();
        if (manifest.value(QStringLiteral("slimVersion")).toInt() >= kSlimVersion)
            continue;
        const QString transportUrl = item.value(QStringLiteral("transportUrl")).toString();
        const QUrl url(transportUrl);
        if (url.scheme() != QStringLiteral("https") && url.scheme() != QStringLiteral("http"))
            continue;
        const quint64 generation = m_profileGeneration;
        QNetworkRequest req{ url };
        req.setRawHeader("Accept", "application/json");
        req.setTransferTimeout(kManifestTimeoutMs);
        req.setAttribute(QNetworkRequest::RedirectPolicyAttribute,
                         QNetworkRequest::NoLessSafeRedirectPolicy);
        QNetworkReply* reply = m_nam->get(req);
        connect(reply, &QNetworkReply::finished, this, [this, reply, transportUrl, generation]() {
            reply->deleteLater();
            if (generation != m_profileGeneration || reply->error() != QNetworkReply::NoError)
                return;
            const QJsonDocument doc = QJsonDocument::fromJson(reply->readAll());
            if (!doc.isObject())
                return;
            const QVariantMap slim = slimManifest(doc.object());
            const int at = indexOfTransportUrl(transportUrl);
            if (at < 0)
                return;
            QVariantMap entry = m_items.at(at);
            const QString oldId = entry.value(QStringLiteral("manifest")).toMap()
                .value(QStringLiteral("id")).toString();
            if (slim.value(QStringLiteral("id")).toString() != oldId)
                return;                       // the address now serves another addon: leave it
            const QList<QVariantMap> previousItems = m_items;
            entry.insert(QStringLiteral("manifest"), slim);
            m_items[at] = entry;
            if (!saveIndex()) {
                m_items = previousItems;
                return;
            }
            bump();
        });
    }
}

void ExtensionsStore::deactivateProfile()
{
    if (m_activeTheatreIndexPath.isEmpty())
        return;
    m_activeProfileId.clear();
    m_activeTheatreIndexPath.clear();
    m_profileTheatreItems.clear();
    ++m_profileGeneration;
    m_previewCache.clear();
    m_items = m_globalItems;
    bump();
}

QVariantList ExtensionsStore::stremioRows() const
{
    QVariantList result;
    if (m_activeProfileId.isEmpty() || m_activeTheatreIndexPath.isEmpty())
        return result;
    for (const QVariantMap &item : m_profileTheatreItems) {
        if (!item.value(QStringLiteral("core")).toBool()
            && isTheatreCompatible(item)) {
            result.append(item);
        }
    }
    return result;
}

bool ExtensionsStore::applyTheatreRows(
    const QVariantList &rows,
    TheatreRowsCompletion completion)
{
    const auto fail = [&completion](const QString &message) {
        if (completion)
            completion(false, message);
        return false;
    };
    if (m_activeProfileId.isEmpty() || m_activeTheatreIndexPath.isEmpty()) {
        return fail(QStringLiteral("No active profile owns Theatre extensions."));
    }
    if (rows.size() > kMaxProfileTheatreRows) {
        return fail(QStringLiteral("The Theatre extension list is too large."));
    }

    QList<QVariantMap> next;
    QSet<QString> seenTransportUrls;
    for (const QVariant &value : rows) {
        const QVariantMap row = value.toMap();
        const QString transportUrl = row.value(QStringLiteral("transportUrl")).toString();
        const QString identity = transportIdentity(transportUrl);
        if (!isTheatreCompatible(row)
            || identity.isEmpty()
            || row.value(QStringLiteral("core")).toBool()
            || seenTransportUrls.contains(identity)) {
            return fail(QStringLiteral("The Theatre extension list is invalid."));
        }
        seenTransportUrls.insert(identity);
        next.append(row);
    }

    // Core Theatre rows are required local capability. The provider collection
    // carries only user-managed membership, so a successful remote readback
    // must never remove Cinemeta or another locked native row. Keep each core
    // row at its prior relative slot and let remote order fill the remaining
    // positions around it.
    QList<QVariantMap> withCore;
    qsizetype nextManaged = 0;
    for (const QVariantMap &current : std::as_const(m_profileTheatreItems)) {
        if (current.value(QStringLiteral("core")).toBool()) {
            withCore.append(current);
        } else if (nextManaged < next.size()) {
            withCore.append(next.at(nextManaged++));
        }
    }
    while (nextManaged < next.size())
        withCore.append(next.at(nextManaged++));

    if (withCore == m_profileTheatreItems) {
        if (completion)
            completion(true, QString());
        return true;
    }

    // Commit before exposing a changed owner snapshot. On failure neither the
    // active rows nor its private provider baseline can observe the candidate.
    if (!saveProfileIndex(m_activeTheatreIndexPath, m_activeProfileId, withCore)) {
        return fail(QStringLiteral("The Theatre extension list could not be saved."));
    }
    m_profileTheatreItems = withCore;
    rebuildActiveItems();
    bump();
    if (completion)
        completion(true, QString());
    return true;
}

void ExtensionsStore::bump()
{
    ++m_revision;
    emit changed();
}

// -------------------------------------------------------------------- seeding

// The house roster's embedded manifests seed defaults and refresh metadata for
// previously installed house add-ons. Optional Essentials require installation.
// Returns true if anything was actually added or refreshed — the caller cannot infer
// that from the row COUNT, because a generation can add as many rows as it retires and
// a manifest refresh changes no count at all.

bool ExtensionsStore::appendHouseDefaults(bool onlyMissing)
{
    bool touched = false;
    const qint64 now = QDateTime::currentSecsSinceEpoch();
    auto entry = [now](const char* id, const char* url, bool core,
                       const QVariantMap& manifest) {
        QVariantMap e;
        e.insert(QStringLiteral("id"), QString::fromLatin1(id));
        e.insert(QStringLiteral("transportUrl"), QString::fromLatin1(url));
        e.insert(QStringLiteral("installedAt"), now);
        // A removable stream provider included in the defaults starts disabled.
        // Other seeded capabilities start enabled. Metadata refreshes keep the saved switch.
        const bool removableWell = !core
            && manifest.value(QStringLiteral("resources")).toStringList().contains(QStringLiteral("stream"));
        e.insert(QStringLiteral("enabled"), !removableWell);
        e.insert(QStringLiteral("core"), core);
        e.insert(QStringLiteral("manifest"), manifest);
        return e;
    };
    auto manifest = [](const char* id, const char* name, const char* desc,
                       const QStringList& resources, const QStringList& types,
                       const QStringList& idPrefixes, bool configurable) {
        QVariantMap m;
        m.insert(QStringLiteral("id"), QString::fromLatin1(id));
        m.insert(QStringLiteral("name"), QString::fromLatin1(name));
        m.insert(QStringLiteral("description"), QString::fromUtf8(desc));
        m.insert(QStringLiteral("resources"), resources);
        m.insert(QStringLiteral("types"), types);
        if (!idPrefixes.isEmpty())
            m.insert(QStringLiteral("idPrefixes"), idPrefixes);
        if (configurable) {
            QVariantMap hints;
            hints.insert(QStringLiteral("configurable"), true);
            m.insert(QStringLiteral("behaviorHints"), hints);
        }
        return m;
    };

    // onlyMissing = the additive migration pass. It must never duplicate a row the
    // profile already carries, and never resurrect one the user deliberately removed
    // at an older defaults version (the version marker is what stops that).
    //
    // A row the profile already has still gets its MANIFEST refreshed, because a house
    // row's name and metadata are ours, not the user's — only its enabled flag and its
    // position are his, and those live outside the manifest. Without this, every change
    // to house copy reaches new installs only and silently skips every existing profile.
    // That bit twice in one day: the false descriptions stayed after they were deleted,
    // and "Colosseum Data" stayed after it was renamed. Remote add-ons are never touched
    // here — their manifest belongs to their author and arrives over the wire.
    auto add = [this, onlyMissing, &entry, &touched](const char* id, const char* url,
                                                     bool core, const QVariantMap& m,
                                                     bool installByDefault = true) {
        const int at = indexOfId(QString::fromLatin1(id));
        if (at >= 0) {
            if (onlyMissing
                && m_items.at(at).value(QStringLiteral("manifest")).toMap() != m) {
                m_items[at].insert(QStringLiteral("manifest"), m);
                touched = true;
            }
            return;
        }
        if (!installByDefault)
            return;
        m_items.append(entry(id, url, core, m));
        touched = true;
    };

    // ---- Theatre (defaults generation 1) -----------------------------------
    add("com.linvo.cinemeta", "https://v3-cinemeta.strem.io/manifest.json", true,
        manifest("com.linvo.cinemeta", "Cinemeta",
                 "The canonical catalog — every movie and show row Theatre wakes up with.",
                 { QStringLiteral("catalog"), QStringLiteral("meta") },
                 { QStringLiteral("movie"), QStringLiteral("series") },
                 { QStringLiteral("tt") }, false));
    add("com.stremio.torrentio.addon", "https://torrentio.strem.fun/manifest.json", false,
        manifest("com.stremio.torrentio.addon", "Torrentio",
                 "Play sources from twelve indexers, sorted by quality and health.",
                 { QStringLiteral("stream") },
                 { QStringLiteral("movie"), QStringLiteral("series"), QStringLiteral("anime") },
                 { QStringLiteral("tt"), QStringLiteral("kitsu") }, true),
        /*installByDefault=*/false);
    // NoTorrent is Theatre's seeded HTTP source and starts disabled.
    add("com.notorrent.addon", "https://addon.notorrent2.workers.dev/manifest.json", false,
        manifest("com.notorrent.addon", "NoTorrent",
                 "Direct HTTP streams — movies and shows that play instantly, no torrent, no seeding.",
                 { QStringLiteral("stream") },
                 { QStringLiteral("movie"), QStringLiteral("series") },
                 { QStringLiteral("tt"), QStringLiteral("tmdb_") }, false));
    add("community.anime.kitsu", "https://anime-kitsu.strem.fun/manifest.json", false,
        manifest("community.anime.kitsu", "Anime Kitsu",
                 "The anime shelf's brain — proper seasons, splits and episode orders.",
                 { QStringLiteral("catalog"), QStringLiteral("meta") },
                 { QStringLiteral("series"), QStringLiteral("movie"), QStringLiteral("anime") },
                 { QStringLiteral("kitsu"), QStringLiteral("mal") }, false));
    add("org.stremio.opensubtitlesv3", "https://opensubtitles-v3.strem.io/manifest.json", false,
        manifest("org.stremio.opensubtitlesv3", "OpenSubtitles v3",
                 "Subtitles in every language, matched to the exact episode playing.",
                 { QStringLiteral("subtitles") },
                 { QStringLiteral("movie"), QStringLiteral("series") },
                 {}, false),
        /*installByDefault=*/false);

    // ---- Catalogues: what fills the shelves. Locked (core), never ranked ----
    // Hemanth's ruling 2026-07-26: WeebCentral and GetComics are NOT our catalogues —
    // they are catalogues of what is available to DOWNLOAD, which is a well's job. Our
    // catalogues are the private data vault and AniList. Ground-truthed against the code:
    // the manga shelves wake on data/mal_catalog.db, comics on data/comics_catalog.db —
    // both shipped from the private Colosseum-Data repo — and AniList serves manga search
    // and series artwork. WeebCentral/GetComics are only consulted after a series opens.
    // Descriptions are gone by the same ruling: they needed no explaining, and the lines
    // we wrote were either obvious or false.
    add("colosseum.catalogue.vault", "colosseum://catalogue/vault", true,
        manifest("colosseum.catalogue.vault", "Colosseum Grand Database", "",
                 { QStringLiteral("catalog"), QStringLiteral("meta") },
                 { QStringLiteral("manga"), QStringLiteral("comic") }, {}, false));
    add("colosseum.catalogue.anilist", "colosseum://catalogue/anilist", true,
        manifest("colosseum.catalogue.anilist", "AniList", "",
                 { QStringLiteral("catalog"), QStringLiteral("meta") },
                 { QStringLiteral("manga") }, {}, false));
    add("colosseum.catalogue.applebooks", "colosseum://catalogue/applebooks", true,
        manifest("colosseum.catalogue.applebooks", "Apple Books", "",
                 { QStringLiteral("catalog"), QStringLiteral("meta") },
                 { QStringLiteral("book") }, {}, false));

    // ---- Wells: what actually fetches. Ranked, removable, asked top-first ----
    // Array order IS ask-order, and each world's rank is that world's filtered index.
    // This order gives Tankoban 1-4 and Biblio 1-3 exactly as the design's roster says,
    // with the one shared Torrent Indexers row landing 4th in Tankoban and 2nd in Biblio.
    add("colosseum.well.tankoyomi", "https://colosseum-tankoyomi.colosseum-watchparty-relay.workers.dev/manifest.json", false,
        manifest("colosseum.well.tankoyomi", "Folio",
                  "Language-aware chapter sources for Tankoban Chapter Mode.",
                  { QStringLiteral("stream") }, { QStringLiteral("manga") }, {}, true),
        /*installByDefault=*/false);
    // One well, two worlds. Hemanth overrode the four-separate-extensions recommendation,
    // so it carries a Configure sheet (stage 4). Named "Tankorent" on his word 2026-07-26 —
    // which is what the engine has called it all along (native/torrent/TankorentSearchService).
    // The id stays `colosseum.well.indexers`: renaming it would orphan the row in his profile.
    // OPEN, awaiting his ruling: the `audiobook` type below is a dead claim — the federated
    // search is only ever asked for "books" and "comics", never audiobooks. Left in place
    // rather than silently changed, because dropping it changes Biblio's roster.
    // Tankorent requires an explicit installation. Refresh an existing row
    // without changing its switch, but never seed or resurrect it. No version
    // bump: existing installations and their choices need no migration.
    if (indexOfId(QStringLiteral("colosseum.well.indexers")) >= 0)
        add("colosseum.well.indexers", "https://colosseum-tankorent.colosseum-watchparty-relay.workers.dev/manifest.json", false,
            manifest("colosseum.well.indexers", "Portus", "",
                     { QStringLiteral("stream") },
                     { QStringLiteral("comic"), QStringLiteral("book"), QStringLiteral("audiobook"),
                       QStringLiteral("manga") },
                     {}, true));

    // ---- Universes: an IP gathered across every medium it lives in ---------
    // A universe is classified by ROLE, not content: the `universe` resource is checked
    // BEFORE the type derivation, so One Piece lands in exactly one place instead of
    // appearing four times (manga + anime + film + its own). Universes design §5.1a, and
    // already guarded by tests/extension_worlds_derivation_test.mjs.
    //
    // They fetch nothing and are never ranked — Hemanth caught that an ask-order framing
    // breaks for them, which is why ExtensionsSources gives them a section with no ranks
    // and keeps them out of the chain entirely.
    //
    // Auto-installed for now on his word 2026-07-26 ("the 2 being auto-installed for now").
    // The spec's end state is remote manifests fetched over HTTPS (§5.5); seeding them here
    // is the honest interim — the roster is where every other house row already lives, and
    // it means the fourth row is real without inventing a server we have not built.
    //
    // Artwork is verified in each plan §2. One Piece's logo is a transparent wordmark;
    // DCAU has no metahub entry of its own so its identity art is anchored to BTAS, the
    // origin work. The page renders the NAME as Fraunces text, so `logo` is used only by
    // the Home carousel tile.
    auto universe = [&manifest](const char* id, const char* name,
                                const char* logo, const char* background) {
        QVariantMap m = manifest(id, name, "",
                                 { QStringLiteral("universe") },
                                 { QStringLiteral("universe") }, {}, false);
        m.insert(QStringLiteral("logo"), QString::fromLatin1(logo));
        m.insert(QStringLiteral("background"), QString::fromLatin1(background));
        return m;
    };
    add("com.colosseum.universe.onepiece", "colosseum://universe/onepiece", false,
        universe("com.colosseum.universe.onepiece", "One Piece",
                 "https://images.metahub.space/logo/medium/tt0388629/img",
                 "https://s4.anilist.co/file/anilistcdn/media/manga/banner/30013-hbbRZqC5MjYh.jpg"));
    // Cosmere — the Cognitive Atlas. A book universe with no film identity, so it carries no
    // metahub wordmark; the Home carousel and Hall render its name in Fraunces over the
    // Wikimedia "Window to the Cosmos" star field (the same banner Universes.js pins, already
    // IPv4-allowed). The page self-sources from CosmereApi/Universes.js. Restored slot 2, the
    // seat Hemanth gave it (promoteUniverse "Cosmere", 1).
    add("com.colosseum.universe.cosmere", "colosseum://universe/cosmere", false,
        universe("com.colosseum.universe.cosmere", "Cosmere",
                 "",
                 "https://upload.wikimedia.org/wikipedia/commons/thumb/9/99/Window_to_the_Cosmos.jpg/1920px-Window_to_the_Cosmos.jpg"));
    add("com.colosseum.universe.dcau", "colosseum://universe/dcau", false,
        universe("com.colosseum.universe.dcau", "DC Animated Universe",
                 "https://images.metahub.space/logo/medium/tt0103359/img",
                 "https://images.metahub.space/background/medium/tt0103359/img"));
    add("com.colosseum.universe.starwars", "colosseum://universe/starwars", false,
        universe("com.colosseum.universe.starwars", "Star Wars",
                 "https://images.metahub.space/logo/medium/tt0076759/img",
                 "https://images.metahub.space/background/medium/tt0076759/img"));
    add("com.colosseum.universe.dexter", "colosseum://universe/dexter", false,
        universe("com.colosseum.universe.dexter", "Dexter",
                 "https://live.metahub.space/logo/medium/tt0773262/img",
                 "https://live.metahub.space/background/medium/tt0773262/img"));
    // The Infinity Gauntlet Tribute (Hemanth 2026-11-09): the six stones open Phases I–VI.
    add("com.colosseum.universe.marvel", "colosseum://universe/marvel", false,
        universe("com.colosseum.universe.marvel", "Marvel Cinematic Universe",
                 "https://images.metahub.space/logo/medium/tt0848228/img",
                 "https://images.metahub.space/background/medium/tt0848228/img"));

    return touched;
}

void ExtensionsStore::seed()
{
    appendHouseDefaults(/*onlyMissing=*/false);
    m_defaultsVersion = kHouseDefaultsVersion;
    saveIndex();
    bump();
}

// Rows the house once shipped and has since disowned. A profile that already carries
// one must have it taken away — additive migration alone would leave it sitting there
// forever. Generation 3 retires the WeebCentral and GetComics *catalogue* rows: both
// sites are where downloads come from, not where our shelves come from (Hemanth's
// ruling 2026-07-26). Their well rows are untouched — that role was always correct.
static const char* const kRetiredIds[] = {
    "colosseum.catalogue.weebcentral",
    "colosseum.catalogue.getcomics",
    "colosseum.well.weebcentral.pages",
    // Generation 10: the VidKing hosted player is gone from the app (House HTTP slice 4) —
    // a profile still carrying the row would render nothing for it.
    "net.vidking.player",
};

// An existing profile predates a house row that now ships. Add only what is absent,
// stamp the new generation, and never run again for that generation — so removing a
// well stays removed across restarts.
void ExtensionsStore::migrateDefaults()
{
    // Count is NOT a change signal: generation 3 retired two rows and added two, netting
    // zero, and a manifest refresh changes no count at all. Track the edit explicitly or
    // the UI never refreshes.
    bool changed = false;

    if (m_defaultsVersion < 22) {
        // The previous row carried explicit consent. An existing Tankorent
        // installation does not grant new manga acquisition on upgrade.
        const auto isLegacyNyaa = [](const QVariantMap& row) {
            return row.value(QStringLiteral("id")).toString() == QLatin1String(kLegacyNyaaId);
        };
        const int nyaaAt = indexOfId(QLatin1String(kLegacyNyaaId));
        if (nyaaAt >= 0 || indexOfId(QLatin1String(kTankorentId)) >= 0)
            m_tankorentNyaaSelected = nyaaAt >= 0
                && m_items[nyaaAt].value(QStringLiteral("enabled")).toBool();
        if (m_items.removeIf(isLegacyNyaa) > 0)
            changed = true;
    }
    if (m_defaultsVersion < 23) {
        const int abb = indexOfId(QStringLiteral("colosseum.well.audiobookbay"));
        if (abb >= 0 || indexOfId(QLatin1String(kTankorentId)) >= 0)
            m_tankorentAbbSelected = abb >= 0 && m_items[abb].value(QStringLiteral("enabled")).toBool();
        if (abb >= 0) {
            m_items.removeAt(abb);
            changed = true;
        }
    }
    // Each fold runs once, in its own generation. Run on every launch it would
    // read the already-removed row as "off" and clear the user's choice.
    if (m_defaultsVersion < 24) {
        const int gc = indexOfId(QStringLiteral("colosseum.well.getcomics.issues"));
        if (gc >= 0 || indexOfId(QLatin1String(kTankorentId)) >= 0)
            m_tankorentGetComicsSelected = gc >= 0 && m_items[gc].value(QStringLiteral("enabled")).toBool();
        if (gc >= 0) {
            m_items.removeAt(gc);
            changed = true;
        }
    }
    if (m_defaultsVersion < 25) {
        const int lg = indexOfId(QStringLiteral("colosseum.well.libgen"));
        if (lg >= 0 || indexOfId(QLatin1String(kTankorentId)) >= 0)
            m_tankorentLibgenSelected = lg >= 0 && m_items[lg].value(QStringLiteral("enabled")).toBool();
        if (lg >= 0) {
            m_items.removeAt(lg);
            changed = true;
        }
    }

    for (QVariantMap& row : m_items) {
        const QString id = row.value(QStringLiteral("id")).toString();
        const QVariantMap original = row.value(QStringLiteral("manifest")).toMap();
        QVariantMap updated = id == QLatin1String(kTankorentId) ? tankorentManifest(original) : original;
        applyNativeBrand(id, updated);
        if (updated != original) {
            row.insert(QStringLiteral("manifest"), updated);
            changed = true;
        }
    }

    // Generations 22–25 fold native sources into Tankorent. Reapplying earlier
    // defaults to a current roster would restore sources the user removed.
    if (m_defaultsVersion >= 21) {
        m_defaultsVersion = kHouseDefaultsVersion;
        saveIndex();
        if (changed)
            bump();
        return;
    }

    // Generation 12: Tankoyomi replaces the standalone WeebCentral chapter well.
    // Rename in place first so enabled state, install timestamp and user ordering survive.
    const int legacyWeebCentralAt = indexOfId(QStringLiteral("colosseum.well.weebcentral.pages"));
    if (legacyWeebCentralAt >= 0 && indexOfId(QStringLiteral("colosseum.well.tankoyomi")) < 0) {
        m_items[legacyWeebCentralAt].insert(QStringLiteral("id"), QStringLiteral("colosseum.well.tankoyomi"));
        m_items[legacyWeebCentralAt].insert(QStringLiteral("transportUrl"), QStringLiteral("https://colosseum-tankoyomi.colosseum-watchparty-relay.workers.dev/manifest.json"));
        changed = true;
    }

    const int tankoyomiAt = indexOfId(QStringLiteral("colosseum.well.tankoyomi"));
    if (tankoyomiAt >= 0 && m_items[tankoyomiAt].value(QStringLiteral("transportUrl")).toString()
                               == QLatin1String("colosseum://well/tankoyomi")) {
        m_items[tankoyomiAt].insert(QStringLiteral("transportUrl"),
            QStringLiteral("https://colosseum-tankoyomi.colosseum-watchparty-relay.workers.dev/manifest.json"));
        changed = true;
    }

    // Generation 16: move only the built-in Tankorent endpoint. Retain the
    // extension identity, rank, user enablement and any custom transport URL.
    const int tankorentAt = indexOfId(QStringLiteral("colosseum.well.indexers"));
    if (tankorentAt >= 0 && m_items[tankorentAt].value(QStringLiteral("transportUrl")).toString()
                               == QLatin1String("colosseum://well/indexers")) {
        m_items[tankorentAt].insert(QStringLiteral("transportUrl"),
            QStringLiteral("https://colosseum-tankorent.colosseum-watchparty-relay.workers.dev/manifest.json"));
        changed = true;
    }

    for (const char* id : kRetiredIds) {
        const int at = indexOfId(QString::fromLatin1(id));
        if (at >= 0) {
            m_items.removeAt(at);
            changed = true;
        }
    }

    if (appendHouseDefaults(/*onlyMissing=*/true))
        changed = true;

    m_defaultsVersion = kHouseDefaultsVersion;
    saveIndex();
    if (changed)
        bump();
}

bool ExtensionsStore::tankorentMangaEnabled() const
{
    return m_tankorentNyaaSelected && tankorentEnabled();
}

bool ExtensionsStore::tankorentAbbEnabled() const
{
    return m_tankorentAbbSelected && tankorentEnabled();
}

bool ExtensionsStore::tankorentGetComicsEnabled() const
{
    return m_tankorentGetComicsSelected && tankorentEnabled();
}

bool ExtensionsStore::tankorentLibgenEnabled() const
{
    return m_tankorentLibgenSelected && tankorentEnabled();
}

bool ExtensionsStore::tankorentEnabled() const
{
    for (const QVariantMap& row : m_items) {
        if (row.value(QStringLiteral("id")).toString() == QLatin1String(kTankorentId)
            && row.value(QStringLiteral("enabled")).toBool())
            return true;
    }
    return false;
}

bool ExtensionsStore::setTankorentNyaaSelected(bool selected)
{
    return setTankorentSelection(m_tankorentNyaaSelected, selected);
}

bool ExtensionsStore::setTankorentAbbSelected(bool selected)
{
    return setTankorentSelection(m_tankorentAbbSelected, selected);
}

bool ExtensionsStore::setTankorentGetComicsSelected(bool selected)
{
    return setTankorentSelection(m_tankorentGetComicsSelected, selected);
}

bool ExtensionsStore::setTankorentLibgenSelected(bool selected)
{
    return setTankorentSelection(m_tankorentLibgenSelected, selected);
}

bool ExtensionsStore::setTankorentSelection(bool& setting, bool selected)
{
    if (indexOfId(QLatin1String(kTankorentId)) < 0)
        return false;
    if (setting == selected)
        return true;
    const bool previous = setting;
    setting = selected;
    if (!saveGlobalIndex(nonTheatreRows(m_items), m_legacyTheatreMigrated,
                         m_legacyTheatreMigrationProfileId, m_theatreDefaults)) {
        setting = previous;
        return false;
    }
    bump();
    return true;
}

// ---------------------------------------------------------------------- reads

void ExtensionsStore::registerVinylPackages(QString resolverUrl, std::function<QString()> resolverVersion,
                                             std::function<void()> install, std::function<void()> uninstall)
{
    m_vinylResolverUrl = std::move(resolverUrl);
    m_vinylResolverVersion = std::move(resolverVersion);
    m_installVinylResolver = std::move(install);
    m_uninstallVinylResolver = std::move(uninstall);
    bump();
}

void ExtensionsStore::vinylInstallationFinished(bool success, const QString &error)
{
    if (success)
        emit installFinished(QString::fromLatin1(VinylResolverId), QStringLiteral("yt-dlp"));
    else
        emit installFailed(m_vinylResolverUrl, error);
}

QList<QVariantMap> ExtensionsStore::vinylPackages() const
{
    if (!m_vinylResolverVersion) return {};
    auto makeRow = [](const QString &id, const QString &url, const QString &name,
                      const QString &description, const QString &version, bool core) -> QVariantMap {
        return {{"id", id}, {"transportUrl", url}, {"enabled", true}, {"core", core},
                {"manifest", QVariantMap{{"id", id}, {"name", name}, {"description", description},
                                         {"types", QStringList{"music"}}, {"version", version}}}};
    };
    QList<QVariantMap> rows{
        makeRow(QString::fromLatin1(TurntableId), QStringLiteral("colosseum://catalogue/turntable"),
                QStringLiteral("Cithara"), tr("Vinyl catalogue, lyrics and music metadata."), {}, true)};
    const QString version = m_vinylResolverVersion();
    if (!version.isEmpty())
        rows.append(makeRow(QString::fromLatin1(VinylResolverId), m_vinylResolverUrl,
                            QStringLiteral("yt-dlp"), tr("YouTube playback for Vinyl."), version, false));
    return rows;
}

QVariantList ExtensionsStore::installed() const
{
    QVariantList out;
    for (const QVariantMap& e : m_items)
        out.append(e);
    for (const auto &entry : vinylPackages())
        out.append(entry);
    return out;
}

int ExtensionsStore::indexOfId(const QString& id) const
{
    for (int i = 0; i < m_items.size(); ++i)
        if (m_items.at(i).value(QStringLiteral("id")).toString() == id)
            return i;
    return -1;
}

int ExtensionsStore::indexOfTransportUrl(const QString& transportUrl) const
{
    if (transportUrl.startsWith(QLatin1String("colosseum://"))) {
        for (int i = 0; i < m_items.size(); ++i) {
            if (m_items.at(i).value(QStringLiteral("transportUrl")).toString() == transportUrl)
                return i;
        }
        return -1;
    }
    const QString identity = transportIdentity(transportUrl);
    if (identity.isEmpty())
        return -1;
    for (int i = 0; i < m_items.size(); ++i) {
        if (transportIdentity(m_items.at(i).value(
                QStringLiteral("transportUrl")).toString()) == identity) {
            return i;
        }
    }
    return -1;
}

bool ExtensionsStore::isInstalled(const QString& urlOrId) const
{
    const QString url = normalizeUrl(urlOrId);
    if (urlOrId == QLatin1String(TurntableId) || url == QLatin1String("colosseum://catalogue/turntable"))
        return bool(m_vinylResolverVersion);
    if (urlOrId == QLatin1String(VinylResolverId)
        || (!m_vinylResolverUrl.isEmpty() && url == m_vinylResolverUrl))
        return m_vinylResolverVersion && !m_vinylResolverVersion().isEmpty();
    for (const QVariantMap& e : m_items) {
        if (e.value(QStringLiteral("id")).toString() == urlOrId)
            return true;
        if (!url.isEmpty()
            && e.value(QStringLiteral("transportUrl")).toString() == url)
            return true;
    }
    return false;
}

QString ExtensionsStore::universePayload(const QString& file) const
{
    // `file` is a bare stem (e.g. "one-piece") from UniverseExtApi.fileFor(), never a path
    // and never an extension id. Reject anything else before it touches a path — this is
    // the only thing standing between an installed extension id and path traversal.
    static const QRegularExpression kStem(QStringLiteral("^[a-z0-9-]+$"));
    if (!kStem.match(file).hasMatch())
        return QString();

    // Same resolution order as MalCatalog: the relative path first (true when the
    // argless launch has anchored CWD on the repo root), then applicationDirPath()
    // + "/../../" (true for a dev/test harness launch that left CWD elsewhere — the
    // exe sits at <repo>/native/build-msvc/, so two hops up is the repo root).
    QString path = QStringLiteral("assets/universes/") + file + QStringLiteral(".json");
    if (!QFileInfo::exists(path)) {
        const QString beside = QCoreApplication::applicationDirPath()
                               + QStringLiteral("/../../") + path;
        if (QFileInfo::exists(beside)) path = beside;
    }

    QFile f(path);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text))
        return QString();
    return QString::fromUtf8(f.readAll());
}

// ------------------------------------------------------------------ mutations

void ExtensionsStore::remove(const QString& id)
{
    if (id == QLatin1String(VinylResolverId) && m_uninstallVinylResolver) {
        m_uninstallVinylResolver();
        return;
    }
    const int i = indexOfId(id);
    if (i < 0 || m_items.at(i).value(QStringLiteral("core")).toBool())
        return;                                  // core rows cannot leave
    const QVariantMap removed = m_items.takeAt(i);
    if (!saveIndex()) {
        m_items.insert(i, removed);
        return;
    }
    bump();
}

void ExtensionsStore::removeInstance(const QString& transportUrl)
{
    if (transportUrl == m_vinylResolverUrl && m_uninstallVinylResolver) {
        m_uninstallVinylResolver();
        return;
    }
    const int i = indexOfTransportUrl(transportUrl);
    if (i < 0 || m_items.at(i).value(QStringLiteral("core")).toBool())
        return;
    const QVariantMap removed = m_items.takeAt(i);
    if (!saveIndex()) {
        m_items.insert(i, removed);
        return;
    }
    bump();
}

void ExtensionsStore::setEnabled(const QString& id, bool on)
{
    const int i = indexOfId(id);
    if (i < 0 || m_items.at(i).value(QStringLiteral("core")).toBool())
        return;                                  // the house catalog is always on
    if (m_items.at(i).value(QStringLiteral("enabled")).toBool() == on)
        return;
    m_items[i].insert(QStringLiteral("enabled"), on);
    if (!saveIndex()) {
        m_items[i].insert(QStringLiteral("enabled"), !on);
        return;
    }
    bump();
}

// Reorder is a WORLD-relative act performed on a GLOBAL array, and the two disagree
// whenever another world's row sits between two of this world's wells — which is the
// normal case, not the corner case.
//
// This replaces move(id, ±1), which swapped GLOBAL neighbours and was wrong twice over.
// Simulated against the shipped defaults: of Tankoban's 8 possible arrow presses, 4 moved
// a row past a Biblio-only row and changed nothing on screen — and 3 of those silently
// reordered BIBLIO's ask-order. A user curating his manga sources was editing his book
// sources, with no feedback in either world. (A5's audit P0-3, and worse than it read.)
//
// The destination is computed in QML because ExtensionsCatalog.js owns world derivation;
// duplicating that here would be a second source of truth for "the next well in Tankoban".
// This end does one thing: move a row to an absolute index, and refuse to rank a catalogue.
void ExtensionsStore::moveTo(const QString& id, int index)
{
    const int i = indexOfId(id);
    if (i < 0)
        return;
    if (m_items.at(i).value(QStringLiteral("core")).toBool())
        return;                                  // catalogues are never ranked
    const int j = qBound(0, index, int(m_items.size()) - 1);
    if (i == j)
        return;
    m_items.move(i, j);
    if (!saveIndex()) {
        m_items.move(j, i);
        return;
    }
    bump();
}

void ExtensionsStore::setEnabledInstance(const QString& transportUrl, bool on)
{
    const int i = indexOfTransportUrl(transportUrl);
    if (i < 0 || m_items.at(i).value(QStringLiteral("core")).toBool()
        || m_items.at(i).value(QStringLiteral("enabled")).toBool() == on) {
        return;
    }
    m_items[i].insert(QStringLiteral("enabled"), on);
    if (!saveIndex()) {
        m_items[i].insert(QStringLiteral("enabled"), !on);
        return;
    }
    bump();
}

void ExtensionsStore::moveInstanceTo(const QString& transportUrl, int index)
{
    const int i = indexOfTransportUrl(transportUrl);
    if (i < 0 || m_items.at(i).value(QStringLiteral("core")).toBool())
        return;
    const int j = qBound(0, index, int(m_items.size()) - 1);
    if (i == j)
        return;
    m_items.move(i, j);
    if (!saveIndex()) {
        m_items.move(j, i);
        return;
    }
    bump();
}

// ----------------------------------------------------------- manifest fetches

QString ExtensionsStore::normalizeUrl(const QString& raw) const
{
    QString url = raw.trimmed();
    if (url.isEmpty())
        return {};
    // House catalogues and wells live in-app on a local scheme. They have no manifest
    // document to fetch, so pass them through UNTOUCHED — the blind
    // "+= /manifest.json" below is what made directory-page installs 404.
    if (url.startsWith(QStringLiteral("colosseum://"), Qt::CaseInsensitive))
        return url;
    if (url.startsWith(QStringLiteral("stremio://"), Qt::CaseInsensitive))
        url = QStringLiteral("https://") + url.mid(10);
    if (!url.startsWith(QStringLiteral("https://"), Qt::CaseInsensitive)
        && !url.startsWith(QStringLiteral("http://"), Qt::CaseInsensitive))
        url = QStringLiteral("https://") + url;

    // Add the manifest suffix to the path, not after a query or fragment.
    // Configured Stremio URLs may carry state in either location.
    int pathEnd = url.size();
    const int query = url.indexOf(QLatin1Char('?'));
    const int fragment = url.indexOf(QLatin1Char('#'));
    if (query >= 0 && query < pathEnd)
        pathEnd = query;
    if (fragment >= 0 && fragment < pathEnd)
        pathEnd = fragment;
    QString path = url.left(pathEnd);
    const QString suffix = url.mid(pathEnd);
    while (path.endsWith(QLatin1Char('/')))
        path.chop(1);
    if (!path.endsWith(QStringLiteral("manifest.json"), Qt::CaseInsensitive))
        path += QStringLiteral("/manifest.json");

    const QString normalized = path + suffix;
    const QUrl parsed(normalized);
    if (!parsed.isValid()
        || (parsed.scheme() != QStringLiteral("http")
            && parsed.scheme() != QStringLiteral("https"))
        || parsed.host().isEmpty())
        return {};
    return normalized;
}

QVariantMap ExtensionsStore::slimManifest(const QJsonObject& m)
{
    QVariantMap out;
    out.insert(QStringLiteral("id"), m.value(QStringLiteral("id")).toString());
    out.insert(QStringLiteral("name"), m.value(QStringLiteral("name")).toString());
    const QString version = m.value(QStringLiteral("version")).toString();
    if (!version.isEmpty())
        out.insert(QStringLiteral("version"), version);
    QString desc = m.value(QStringLiteral("description")).toString();
    if (desc.size() > kDescriptionCap)
        desc = desc.left(kDescriptionCap);
    if (!desc.isEmpty())
        out.insert(QStringLiteral("description"), desc);
    const QString logo = m.value(QStringLiteral("logo")).toString();
    if (!logo.isEmpty() && !logo.startsWith(QStringLiteral("data:")))
        out.insert(QStringLiteral("logo"), logo);

    // resources kept verbatim (string OR {name,types,idPrefixes}) — AddonClient
    // runs Harbor's matching over exactly this shape.
    if (m.contains(QStringLiteral("resources")))
        out.insert(QStringLiteral("resources"),
                   m.value(QStringLiteral("resources")).toArray().toVariantList());
    if (m.contains(QStringLiteral("types")))
        out.insert(QStringLiteral("types"),
                   m.value(QStringLiteral("types")).toArray().toVariantList());
    if (m.contains(QStringLiteral("idPrefixes")))
        out.insert(QStringLiteral("idPrefixes"),
                   m.value(QStringLiteral("idPrefixes")).toArray().toVariantList());

    // catalogs slimmed to what row-loading and Discover's filters need: id, type, name, extra
    // name + isRequired + options (+ optionsLimit), legacy genres
    if (m.contains(QStringLiteral("catalogs"))) {
        QVariantList cats;
        const QJsonArray inCats = m.value(QStringLiteral("catalogs")).toArray();
        for (const QJsonValue& cv : inCats) {
            const QJsonObject c = cv.toObject();
            QVariantMap cat;
            cat.insert(QStringLiteral("id"), c.value(QStringLiteral("id")).toString());
            cat.insert(QStringLiteral("type"), c.value(QStringLiteral("type")).toString());
            cat.insert(QStringLiteral("name"), c.value(QStringLiteral("name")).toString());
            QVariantList extras;
            const QJsonArray inExtras = c.value(QStringLiteral("extra")).toArray();
            for (const QJsonValue& ev : inExtras) {
                const QJsonObject ex = ev.toObject();
                QVariantMap e;
                e.insert(QStringLiteral("name"), ex.value(QStringLiteral("name")).toString());
                if (ex.value(QStringLiteral("isRequired")).toBool())
                    e.insert(QStringLiteral("isRequired"), true);
                QVariantList options;
                for (const QJsonValue& ov : ex.value(QStringLiteral("options")).toArray()) {
                    if (ov.isString() && options.size() < kMaxExtraOptions)
                        options.append(ov.toString());
                }
                if (!options.isEmpty())
                    e.insert(QStringLiteral("options"), options);
                if (ex.contains(QStringLiteral("optionsLimit")))
                    e.insert(QStringLiteral("optionsLimit"), ex.value(QStringLiteral("optionsLimit")).toInt());
                extras.append(e);
            }
            if (!extras.isEmpty())
                cat.insert(QStringLiteral("extra"), extras);
            QVariantList genres;
            for (const QJsonValue& gv : c.value(QStringLiteral("genres")).toArray()) {
                if (gv.isString() && genres.size() < kMaxExtraOptions)
                    genres.append(gv.toString());
            }
            if (!genres.isEmpty())
                cat.insert(QStringLiteral("genres"), genres);
            cats.append(cat);
        }
        out.insert(QStringLiteral("catalogs"), cats);
    }
    out.insert(QStringLiteral("slimVersion"), kSlimVersion);

    const QJsonObject hintsIn = m.value(QStringLiteral("behaviorHints")).toObject();
    if (!hintsIn.isEmpty()) {
        QVariantMap hints;
        for (const char* key : { "adult", "p2p", "configurable", "configurationRequired" }) {
            const QString k = QString::fromLatin1(key);
            if (hintsIn.value(k).toBool())
                hints.insert(k, true);
        }
        if (!hints.isEmpty())
            out.insert(QStringLiteral("behaviorHints"), hints);
    }
    if (!out.value(QStringLiteral("name")).toString().isEmpty())
        applyNativeBrand(out.value(QStringLiteral("id")).toString(), out);
    return out;
}

bool ExtensionsStore::manifestIsAdult(const QVariantMap& slim)
{
    return slim.value(QStringLiteral("behaviorHints")).toMap()
               .value(QStringLiteral("adult")).toBool();
}

void ExtensionsStore::setShowExplicit(bool v)
{
    if (m_showExplicit == v)
        return;
    m_showExplicit = v;
    emit showExplicitChanged();
}

void ExtensionsStore::fetchManifest(const QString& transportUrl, bool thenInstall)
{
    // A configured addon belongs to whichever profile owned Theatre when the
    // request started. Network completion is never authority to mutate a
    // later profile (including A -> B -> A after a fresh activation).
    const quint64 requestProfileGeneration = m_profileGeneration;
    const QString requestProfileId = m_activeProfileId;
    QNetworkRequest req{ QUrl(transportUrl) };
    req.setRawHeader("Accept", "application/json");
    req.setTransferTimeout(kManifestTimeoutMs);
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute,
                     QNetworkRequest::NoLessSafeRedirectPolicy);

    QNetworkReply* reply = m_nam->get(req);
    connect(reply, &QNetworkReply::finished, this,
            [this, reply, transportUrl, thenInstall,
             requestProfileGeneration, requestProfileId]() {
        reply->deleteLater();
        if (requestProfileGeneration != m_profileGeneration
            || requestProfileId != m_activeProfileId) {
            return;
        }
        auto fail = [this, transportUrl, thenInstall](const QString& reason) {
            if (thenInstall)
                emit installFailed(transportUrl, reason);
            else
                emit previewFailed(transportUrl, reason);
        };
        if (reply->error() != QNetworkReply::NoError) {
            fail(QStringLiteral("The address didn't answer (%1).")
                     .arg(reply->errorString()));
            return;
        }
        const QJsonDocument doc = QJsonDocument::fromJson(reply->readAll());
        if (!doc.isObject()) {
            fail(QStringLiteral("That address didn't return an extension manifest."));
            return;
        }
        if (!thenInstall && NuvioManifest::isPreviewCandidate(doc.object())) {
            if (NuvioManifest::usableUrl(QUrl(transportUrl, QUrl::StrictMode)))
                emit nuvioRepositoryPreviewed(transportUrl);
            else
                fail(tr("Nuvio repositories require an HTTPS link without sign-in details, a query, or a fragment."));
            return;
        }
        const QVariantMap slim = slimManifest(doc.object());
        if (slim.value(QStringLiteral("id")).toString().isEmpty()
            || slim.value(QStringLiteral("name")).toString().isEmpty()) {
            fail(QStringLiteral("The manifest is missing its id or name."));
            return;
        }
        if (slim.value(QStringLiteral("id")).toString() == QLatin1String(kRetiredLibriVoxId)) {
            fail(tr("This extension is no longer available."));
            return;
        }
        // Follows the global Explicit Content preference (ContentPreferences.showExplicit,
        // bound in Main.qml) rather than refusing outright: with the setting on, the user
        // installs whatever they point at. The message names the switch so the refusal is
        // actionable instead of a dead end.
        if (!m_showExplicit && manifestIsAdult(slim)) {
            fail(QStringLiteral("This is an adult extension. Turn on Explicit Content in "
                                "Settings to install it."));
            return;
        }
        m_previewCache.insert(transportUrl, slim);
        if (thenInstall)
            finishInstall(transportUrl, slim);
        else
            emit previewReady(transportUrl, slim);
    });
}

void ExtensionsStore::preview(const QString& rawUrl)
{
    const QString url = normalizeUrl(rawUrl);
    if (url.compare(QLatin1String(kLegacyNyaaUrl), Qt::CaseInsensitive) == 0
        || url.compare(QStringLiteral("colosseum://well/audiobookbay"), Qt::CaseInsensitive) == 0
        || url.compare(QStringLiteral("colosseum://well/libgen"), Qt::CaseInsensitive) == 0) {
        emit previewFailed(url, tr("This source is configured in Portus."));
        return;
    }
    if (url == m_vinylResolverUrl && m_installVinylResolver) {
        emit previewReady(url, {{"id", QString::fromLatin1(VinylResolverId)}, {"name", QStringLiteral("yt-dlp")},
                                {"description", tr("YouTube playback for Vinyl.")}, {"types", QStringList{"music"}}});
        return;
    }
    if (url.compare(QLatin1String(kRetiredLibriVoxUrl), Qt::CaseInsensitive) == 0) {
        emit previewFailed(url, tr("This extension is no longer available."));
        return;
    }
    if (url.isEmpty()) {
        emit previewFailed(rawUrl, QStringLiteral("Paste an extension address first."));
        return;
    }
    const auto nativeManifest = optionalNativeSourceManifest(url);
    if (!nativeManifest.isEmpty()) {
        emit previewReady(url, nativeManifest);
        return;
    }
    fetchManifest(url, /*thenInstall=*/false);
}

void ExtensionsStore::install(const QString& rawUrl)
{
    const QString url = normalizeUrl(rawUrl);
    if (url.compare(QLatin1String(kLegacyNyaaUrl), Qt::CaseInsensitive) == 0
        || url.compare(QStringLiteral("colosseum://well/audiobookbay"), Qt::CaseInsensitive) == 0
        || url.compare(QStringLiteral("colosseum://well/libgen"), Qt::CaseInsensitive) == 0) {
        emit installFailed(url, tr("This source is configured in Portus."));
        return;
    }
    if (url == m_vinylResolverUrl && m_installVinylResolver) {
        m_installVinylResolver();
        return;
    }
    if (url.compare(QLatin1String(kRetiredLibriVoxUrl), Qt::CaseInsensitive) == 0) {
        emit installFailed(url, tr("This extension is no longer available."));
        return;
    }
    if (url.isEmpty()) {
        emit installFailed(rawUrl, QStringLiteral("Paste an extension address first."));
        return;
    }
    const auto nativeManifest = optionalNativeSourceManifest(url);
    if (!nativeManifest.isEmpty()) {
        finishInstall(url, nativeManifest);
        return;
    }
    if (m_previewCache.contains(url)) {
        finishInstall(url, m_previewCache.value(url));
        return;
    }
    fetchManifest(url, /*thenInstall=*/true);
}

void ExtensionsStore::finishInstall(const QString& transportUrl, const QVariantMap& slim)
{
    const QString id = slim.value(QStringLiteral("id")).toString();
    if (id == QLatin1String(kLegacyNyaaId) || id == QStringLiteral("colosseum.well.audiobookbay")
        || id == QStringLiteral("colosseum.well.libgen")) {
        emit installFailed(transportUrl, tr("This source is configured in Portus."));
        return;
    }
    if (id == QLatin1String(VinylResolverId) || id == QLatin1String(TurntableId)) {
        emit installFailed(transportUrl, tr("This extension ID is reserved for Vinyl."));
        return;
    }
    const QList<QVariantMap> previousItems = m_items;

    QVariantMap entry;
    entry.insert(QStringLiteral("id"), id);
    entry.insert(QStringLiteral("transportUrl"), transportUrl);
    entry.insert(QStringLiteral("installedAt"), QDateTime::currentSecsSinceEpoch());
    entry.insert(QStringLiteral("enabled"), true);
    entry.insert(QStringLiteral("core"), false);
    entry.insert(QStringLiteral("manifest"),
        id == QLatin1String(kTankorentId) ? tankorentManifest(slim) : slim);

    // A configured Stremio instance is the transport URL, not the manifest
    // identifier. One addon can legitimately expose different configuration at
    // two URLs; replacing by id loses one of those private device-local rows.
    const int existing = indexOfTransportUrl(transportUrl);
    if (existing >= 0) {
        // same id = update in place (keeps its position, its core flag and its switch)
        entry.insert(QStringLiteral("core"),
                     m_items.at(existing).value(QStringLiteral("core")));
        entry.insert(QStringLiteral("enabled"),
                     m_items.at(existing).value(QStringLiteral("enabled")));
        m_items[existing] = entry;
    } else {
        m_items.append(entry);
    }
    if (!saveIndex()) {
        m_items = previousItems;
        emit installFailed(transportUrl,
                           QStringLiteral("The extension could not be saved."));
        return;
    }
    bump();
    emit installFinished(id, slim.value(QStringLiteral("name")).toString());
}
