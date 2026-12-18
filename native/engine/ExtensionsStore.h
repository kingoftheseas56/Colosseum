// ExtensionsStore.h
//
// The extension registry behind the Extensions page: which Stremio-protocol
// addons the house carries, in what order, on or off. Spec:
// docs/superpowers/specs/2026-07-05-colosseum-extensions-store-design.md
// (Brotherhood repo). Ratified mock: agents/colosseum-extensions-mock.html.
//
// What it is (plain): a list of {id, transportUrl, manifest} entries persisted
// to <appdata>/extensions/installed.json (QSaveFile atomic, the MangaDownloader
// index pattern). Install = fetch the manifest over HTTP, validate id+name,
// slim it (strip data-URIs, cap description), persist. Order = the array order;
// when Theatre asks its stream extensions for play sources it asks top-first.
//
// Law folded in at THIS layer (not a setting):
//   - adult extensions (behaviorHints.adult) are refused at preview AND install;
//   - no Stremio-account sync — the file is the only store;
//   - first run seeds the four house extensions Theatre already runs on
//     (Cinemeta core/locked, Torrentio, Anime Kitsu, OpenSubtitles v3), so the
//     store tells the truth about the present from day one.
//
// Threading: pure QNetworkAccessManager + lambdas on the main thread.

#pragma once

#include <QHash>
#include <QList>
#include <QObject>
#include <QVariantList>
#include <QVariantMap>

#include <functional>

class QNetworkAccessManager;
class QJsonObject;

class ExtensionsStore : public QObject
{
    Q_OBJECT
    // bump-on-change counter so QML rebinds: (Extensions.revision, Extensions.installed())
    Q_PROPERTY(int revision READ revision NOTIFY changed)
    Q_PROPERTY(bool tankorentNyaaSelected READ tankorentNyaaSelected NOTIFY changed)
    Q_PROPERTY(bool tankorentAbbSelected READ tankorentAbbSelected NOTIFY changed)
    Q_PROPERTY(bool tankorentGetComicsSelected READ tankorentGetComicsSelected NOTIFY changed)
    Q_PROPERTY(bool tankorentMangaEnabled READ tankorentMangaEnabled NOTIFY changed)
    Q_PROPERTY(bool tankorentAbbEnabled READ tankorentAbbEnabled NOTIFY changed)
    Q_PROPERTY(bool tankorentGetComicsEnabled READ tankorentGetComicsEnabled NOTIFY changed)
    Q_PROPERTY(bool tankorentLibgenSelected READ tankorentLibgenSelected NOTIFY changed)
    Q_PROPERTY(bool tankorentLibgenEnabled READ tankorentLibgenEnabled NOTIFY changed)
    // Mirrors the global ContentPreferences.showExplicit, bound from Main.qml. When false
    // (the default) an adult-flagged manifest is refused on preview/install, as it always
    // was; when true the user may install whatever they point at. Same preference the
    // community catalogue and every Discover surface honour.
    Q_PROPERTY(bool showExplicit READ showExplicit WRITE setShowExplicit NOTIFY showExplicitChanged)

public:
    using TheatreRowsCompletion = std::function<void(bool, const QString &)>;

    explicit ExtensionsStore(QNetworkAccessManager* nam, QObject* parent = nullptr);

    int revision() const { return m_revision; }
    bool tankorentNyaaSelected() const { return m_tankorentNyaaSelected; }
    bool tankorentAbbSelected() const { return m_tankorentAbbSelected; }
    bool tankorentGetComicsSelected() const { return m_tankorentGetComicsSelected; }
    bool tankorentMangaEnabled() const;
    bool tankorentAbbEnabled() const;
    bool tankorentGetComicsEnabled() const;
    bool tankorentLibgenSelected() const { return m_tankorentLibgenSelected; }
    bool tankorentLibgenEnabled() const;
    Q_INVOKABLE bool setTankorentNyaaSelected(bool selected);
    Q_INVOKABLE bool setTankorentAbbSelected(bool selected);
    Q_INVOKABLE bool setTankorentGetComicsSelected(bool selected);
    Q_INVOKABLE bool setTankorentLibgenSelected(bool selected);

    static constexpr auto VinylResolverId = "colosseum.vinyl.ytdlp";
    static constexpr auto TurntableId = "colosseum.catalogue.turntable";
    void registerVinylPackages(QString resolverUrl, std::function<QString()> resolverVersion,
                               std::function<void()> install, std::function<void()> uninstall);
    void vinylPackageChanged() { bump(); }
    void vinylInstallationFinished(bool success, const QString &error);

    bool showExplicit() const { return m_showExplicit; }
    void setShowExplicit(bool v);

    // Ordered entries: { id, transportUrl, installedAt, enabled, core, manifest }.
    Q_INVOKABLE QVariantList installed() const;

    // True if a transportUrl (any form) or manifest id is already carried.
    Q_INVOKABLE bool isInstalled(const QString& urlOrId) const;

    // Theatre-compatible configured addons belong to the active Colosseum
    // profile. The path comes from ProfilePaths, never QML. Native and
    // non-Theatre rows remain in the existing device-local index.
    Q_INVOKABLE bool activateProfile(const QString& profileId, const QString& theatreIndexPath);
    Q_INVOKABLE void deactivateProfile();
    QString activeProfileId() const { return m_activeProfileId; }

    // The bundled universe payload for an installed universe extension. C++ owns this read
    // because Qt blocks XMLHttpRequest on file:// by default (QML_XHR_ALLOW_FILE_READ) —
    // and because house doctrine keeps transport out of the GUI thread's JS. Returns the
    // raw JSON text; validation stays in UniverseExtApi.js. Empty string on any failure.
    Q_INVOKABLE QString universePayload(const QString& file) const;

    // Paste-a-link step 1: fetch + validate the manifest, emit previewReady with
    // the slimmed manifest so the sheet can show what it offers BEFORE anything
    // is added. Adult manifests are refused here (previewFailed).
    Q_INVOKABLE void preview(const QString& rawUrl);

    // Install (curated one-click or sheet confirm). Uses the preview cache when
    // present, otherwise fetches. Emits installFinished / installFailed.
    Q_INVOKABLE void install(const QString& rawUrl);

    Q_INVOKABLE void remove(const QString& id);          // core rows refuse
    // A configured Stremio instance is selected by its normalized transport
    // URL. This keeps distinct configurations of one manifest independently
    // removable without exposing the URL anywhere beyond native/QML actions.
    Q_INVOKABLE void removeInstance(const QString& transportUrl);
    Q_INVOKABLE void setEnabled(const QString& id, bool on);  // core rows refuse
    Q_INVOKABLE void setEnabledInstance(const QString& transportUrl, bool on);
    // Absolute reorder. NOT ±steps: a world-relative arrow press is not a global
    // neighbour swap, so QML resolves the destination (it owns world derivation) and
    // this just performs it. Core rows refuse — catalogues are never ranked.
    Q_INVOKABLE void moveTo(const QString& id, int index);
    Q_INVOKABLE void moveInstanceTo(const QString& transportUrl, int index);

    // Native provider/import boundary: its completion runs only after the
    // profile-local QSaveFile commit. This keeps Stremio's private baseline
    // from advancing ahead of the Theatre owner.
    // Core/native Theatre rows are intentionally omitted: they are required
    // local capability, not synchronized provider membership.
    QVariantList stremioRows() const;
    bool applyTheatreRows(const QVariantList &rows,
                          TheatreRowsCompletion completion = {});

    // "stremio://host/manifest.json" → "https://host/manifest.json";
    // bare host/path gets "/manifest.json" appended. Exposed for the sheet's echo.
    Q_INVOKABLE QString normalizeUrl(const QString& raw) const;

signals:
    void changed();
    void showExplicitChanged();
    void previewReady(const QString& transportUrl, const QVariantMap& manifest);
    void previewFailed(const QString& transportUrl, const QString& reason);
    void nuvioRepositoryPreviewed(const QString& transportUrl);
    void installFinished(const QString& id, const QString& name);
    void installFailed(const QString& transportUrl, const QString& reason);

private:
    void loadIndex();
    bool saveIndex();
    bool saveGlobalIndex(const QList<QVariantMap>& items,
                         bool legacyTheatreMigrated,
                         const QString& migrationProfileId,
                         const QList<QVariantMap>& theatreDefaults) const;
    static bool saveProfileIndex(const QString& path,
                                 const QString& profileId,
                                 const QList<QVariantMap>& items);
    static bool loadProfileIndex(const QString& path,
                                 const QString& profileId,
                                 QList<QVariantMap>* items);
    static bool isTheatreCompatible(const QVariantMap& item);
    static bool isSafeTheatreDefault(const QVariantMap& item);
    static QList<QVariantMap> theatreRows(const QList<QVariantMap>& items);
    static QList<QVariantMap> nonTheatreRows(const QList<QVariantMap>& items);
    void rebuildActiveItems();
    void seed();                       // first run: every house catalogue + well
    void migrateDefaults();            // existing install: add house rows a newer
                                       // defaults version introduced, once only
    bool appendHouseDefaults(bool onlyMissing);   // true if anything added or refreshed
    void bump();
    int  indexOfId(const QString& id) const;
    int  indexOfTransportUrl(const QString& transportUrl) const;
    QString indexPath() const;         // <appdata>/extensions/installed.json

    void fetchManifest(const QString& transportUrl, bool thenInstall);
    void refreshStaleManifests();      // re-fetch Theatre rows saved before kSlimVersion
    void finishInstall(const QString& transportUrl, const QVariantMap& slim);
    static QVariantMap slimManifest(const QJsonObject& m);
    static bool manifestIsAdult(const QVariantMap& slim);

    QList<QVariantMap> vinylPackages() const;
    QString m_vinylResolverUrl;
    std::function<QString()> m_vinylResolverVersion;
    std::function<void()> m_installVinylResolver;
    std::function<void()> m_uninstallVinylResolver;
    QNetworkAccessManager* m_nam = nullptr;
    QList<QVariantMap> m_items;                 // ordered — array order IS ask-order
    QList<QVariantMap> m_globalItems;
    QList<QVariantMap> m_profileTheatreItems;
    QList<QVariantMap> m_theatreDefaults;
    QHash<QString, QVariantMap> m_previewCache; // transportUrl → slim manifest
    int m_revision = 0;
    bool m_showExplicit = false;   // conservative default; Main.qml binds the real preference
    bool tankorentEnabled() const;
    bool setTankorentSelection(bool& setting, bool selected);
    bool m_tankorentNyaaSelected = true;
    bool m_tankorentAbbSelected = true;
    bool m_tankorentGetComicsSelected = true;
    bool m_tankorentLibgenSelected = true;
    // Which generation of house defaults this profile has already been given.
    // Absent from an older installed.json → treated as 1 (the original four).
    // Bumping kHouseDefaultsVersion adds the new rows once, and never again — so a
    // row the user deliberately removed does not come back.
    int m_defaultsVersion = 0;
    QString m_activeProfileId;
    QString m_activeTheatreIndexPath;
    QString m_legacyTheatreMigrationProfileId;
    quint64 m_profileGeneration = 0;
    bool m_legacyTheatreMigrated = false;
};
