#pragma once
// VaultLibrary — the Vault's single QML façade: the Slice-10 read-model plus the Slice-11
// scan/confirm commands. QML paints from THIS object and fires gestures AT it; C++ owns the
// scan/publish threading and the multi-step confirm sequence, so QML never sequences
// addRoot→scan or setKind→confirm→publish itself (QML paints, C++ decides). It wraps
// VaultIndex (queryable truth), VaultScanner (the cancellable off-thread census + aggregate
// publish), and VaultConfig (user intent: roots + kind overrides). The read half mirrors
// LocalDownloads (revision + series + items) so shelves only render normalized results.
//
// revision bumps ONLY on committed truth (VaultIndex::changed(), emitted after a successful
// publish/upsert). scanning/scanningRoot drive the scan pill; candidate drives the confirmation
// card for legacy and live-arrival kind decisions. The desktop chooser records
// a folder selection before the confirmed roots are scanned and published.

#include "VaultLocation.h"
#include "VaultKit.h"

#include <QObject>
#include <QDeadlineTimer>
#include <QElapsedTimer>
class QTimer;
#include <atomic>
#include <memory>
#include <functional>
#include <QHash>
#include <QJsonObject>
#include <QMap>
#include <QPointer>
#include <QSet>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>

class VaultIndex;
class VaultScanner;
class VaultConfig;
class VaultDownloadsRoot;
class VaultIdentity;
class VaultWatcher;
class VaultIdentifier;
class VaultThumbnailer;
class VaultPosterFetcher;
class VaultArtworkResolver;
class ImdbCatalog;
class MalCatalog;

class VaultLibrary : public QObject {
    Q_OBJECT

    Q_PROPERTY(int revision READ revision NOTIFY changed)
    Q_PROPERTY(int shelfRevision READ shelfRevision NOTIFY changed)
    Q_PROPERTY(bool scanning READ scanning NOTIFY scanningChanged)
    Q_PROPERTY(bool firstFolderIndexing READ firstFolderIndexing NOTIFY firstFolderIndexingChanged)
    Q_PROPERTY(bool scanCanCancel READ scanCanCancel NOTIFY scanProgressChanged)
    Q_PROPERTY(int itemCount READ itemCount NOTIFY changed)
    // ── scan pill ──
    Q_PROPERTY(QString scanningRoot READ scanningRoot NOTIFY scanProgressChanged)
    Q_PROPERTY(QVariantMap scanCounts READ scanCounts NOTIFY scanProgressChanged)
    Q_PROPERTY(int scanDone READ scanDone NOTIFY scanProgressChanged)
    Q_PROPERTY(int scanTotal READ scanTotal NOTIFY scanProgressChanged)
    Q_PROPERTY(QJsonObject titleScanProgress READ titleScanProgress NOTIFY titleScanProgressChanged)
    Q_PROPERTY(QVariantMap folderScan READ folderScan NOTIFY folderScanChanged)
    Q_PROPERTY(QString scanPhase READ scanPhase NOTIFY scanProgressChanged)
    Q_PROPERTY(QString scanFolder READ scanFolder NOTIFY scanProgressChanged)
    Q_PROPERTY(int scanFolderDone READ scanFolderDone NOTIFY scanProgressChanged)
    Q_PROPERTY(int scanFolderTotal READ scanFolderTotal NOTIFY scanProgressChanged)
    Q_PROPERTY(QVariantList mangaReview READ mangaReview NOTIFY mangaReviewChanged)
    Q_PROPERTY(QVariantMap folderSelection READ folderSelection NOTIFY folderSelectionChanged)
    // ── confirmation card ──
    Q_PROPERTY(QVariantList candidate READ candidate NOTIFY candidateChanged)
    Q_PROPERTY(QString candidateRoot READ candidateRoot NOTIFY candidateChanged)
    Q_PROPERTY(bool cardVisible READ cardVisible NOTIFY candidateChanged)
    // ── the alive door (Slice 15) ──
    // arrivalTick: a monotone counter bumped on EVERY live-shelf landing (no counts — spec
    // §3); the door binds to it to time-box its "arrival" pulse. immersive: the gate that
    // defers watcher upserts while a reader/player is open (driven from Main.qml).
    Q_PROPERTY(int arrivalTick READ arrivalTick NOTIFY liveArrival)
    Q_PROPERTY(bool immersive READ immersive WRITE setImmersive NOTIFY immersiveChanged)
    Q_PROPERTY(QVariantList identityCeremonies READ identityCeremonies NOTIFY identityCeremoniesChanged)
    Q_PROPERTY(bool checkingImportDuplicates READ checkingImportDuplicates NOTIFY identityCeremoniesChanged)
    Q_PROPERTY(bool fileTraceEnabled READ fileTraceEnabled CONSTANT)

public:
    // `cacheDir` (browse-artwork execution plan, Slice 3 part 2) is the SAME VaultStoreIo-managed
    // dir every other Vault store already gets (main.cpp's `vaultDir`, the same one VaultConfig/
    // VaultIdentity/VaultIndex are constructed with) — so every Vault cache (config.json,
    // identity.json, index-v1.sqlite, and now thumbs/ + posters/) lives under one root. VaultLibrary
    // owns a VaultThumbnailer + VaultPosterFetcher + VaultArtworkResolver (parented to `this`) built
    // from it; either producer is harmless to construct against an empty/unwritable dir (its own
    // cache-miss path just never resolves), so `cacheDir` has no separate null/empty contract to
    // document beyond what VaultThumbnailer/VaultPosterFetcher already promise.
    explicit VaultLibrary(VaultIndex* index, VaultScanner* scanner, VaultConfig* config,
                          VaultIdentity* identity, QString cacheDir, QObject* parent = nullptr);

    // One deferred healing publish after all download backbones are wired. The guard is
    // intentionally here, rather than in QML, so an existing stale index is repaired once
    // per process without adding a rescan control to the Vault surface.
    void republishAtBoot();

    bool fileTraceEnabled() const { return !m_fileTracePath.isEmpty(); }
    QVariantMap fileTrace() const;
    Q_INVOKABLE void recordFileTraceSources(const QString& id, const QVariantMap& context,
                                            const QStringList& offeredFileIds);
    // Reuse the catalogue's local/remote presentation truth; no second type cache.
    void setImdbCatalog(ImdbCatalog* catalog);
    // Presentation-only lookup; never feeds catalogue facts back as embedded evidence.
    void setBookIdentityDisplay(std::function<QVariantMap(const QString&, const QString&)> lookup) {
        m_bookIdentityDisplay = std::move(lookup);
    }

    int revision() const { return m_revision; }
    // Episode links change detail and import results, not shelf membership or shelf items.
    int shelfRevision() const { return m_revision - m_episodeOnlyChanges; }
    bool scanning() const { return m_scanning || m_watcherScanning; }
    bool firstFolderIndexing() const { return m_firstFolderIndexing; }
    bool scanCanCancel() const { return m_scanning && m_scanPhase != QLatin1String("publishing"); }
    int itemCount() const;

    // Slice 18 — wire the synthetic downloads root. `path` is the synthetic root's
    // normalized path (stamped on every derived row + the config marker); `root`
    // derives the container-download rows from the backbones. Either may be null
    // (fresh runs / tests pass null → the synthetic root is a no-op).
    void setDownloadsRoot(VaultDownloadsRoot* root, const QString& path);

    QString scanningRoot() const { return m_scanningRoot; }
    QString scanFolder() const { return m_scanFolder; }
    int scanFolderDone() const { return m_scanFolderDone; }
    int scanFolderTotal() const { return m_scanFolderTotal; }
    QVariantList mangaReview() const { return m_mangaReview; }
    void setImportMangaIdentityCatalogue(MalCatalog* catalogue);
    Q_INVOKABLE void confirmMangaReview(const QStringList& selected);
    QVariantMap scanCounts() const { return m_scanCounts; }
    int scanDone() const { return m_scanDone; }
    int scanTotal() const { return m_scanTotal; }
    // JSON reaches QML as a plain object. A QVariantMap is converted whole again on every key lookup.
    QJsonObject titleScanProgress() const { return QJsonObject::fromVariantMap(m_titleScanProgress); }
    QVariantMap folderScan() const;
    QString scanPhase() const { return m_scanPhase; }
    QVariantMap folderSelection() const;

    QVariantList candidate() const { return m_candidate; }
    QString candidateRoot() const { return m_candidateRoot; }
    bool cardVisible() const { return !m_candidate.isEmpty(); }

    // Alive-door facts (Slice 15). arrivalTick increments on each watcher landing so QML's
    // door pulse fires even when two landings race (a pure NOTIFY without a value change
    // would not re-evaluate the door's binding).
    int arrivalTick() const { return m_arrivalTick; }
    bool immersive() const;
    void setImmersive(bool on);

    // Confirmed-root count for the marquee "· N folders" (revision-driven: a confirm publishes).
    // Includes the synthetic downloads root when it is present and not hidden.
    Q_INVOKABLE int rootCount() const;
    // The synthetic downloads root's normalized path, or "" when no synthetic root
    // is wired. QML uses this to flag the downloads chip as muted (the trusted root).
    Q_INVOKABLE QString downloadsRootPath() const { return m_downloadsRootPath; }

    // series(kind): normalization of VaultIndex::groupsForKind → { key, title, kind, count,
    // subtreePath }. items(kind, key) selects the exact indexed group and kind. A key that
    // is not any indexed group may use the kind-filtered physical subtree route for legacy
    // browse callers; an existing group of another kind never falls through to that route.
    Q_INVOKABLE QVariantList series(const QString& kind) const;
    Q_INVOKABLE QVariantList shelfKeys() const;
    Q_INVOKABLE QVariantMap shelfGroup(const QString& kind, const QString& key) const;
    Q_INVOKABLE void prioritizeShelfArtwork(const QStringList& groupKeys);
    Q_INVOKABLE QVariantList items(const QString& kind, const QString& seriesKey) const;
    Q_INVOKABLE QVariantList matchedMangaFiles(const QString& groupKey, const QString& identityId) const;
    Q_INVOKABLE QVariantList shelfItems(const QString& kind, const QString& seriesKey) const;
    Q_INVOKABLE QVariantList ebookCopies(const QString& identityId, const QString& selectedFileId) const;
    Q_INVOKABLE QVariantMap audiobookCopy(const QString& fileId) const;
    Q_INVOKABLE QVariantList audiobookCopiesForTitle(const QString& title) const;
    Q_INVOKABLE QVariantList musicAlbumEvidence(const QString& groupKey) const;
    Q_INVOKABLE QString availableMusicPath(const QString& groupKey, const QString& fileId) const;
    Q_INVOKABLE void requestTheatreCatalogue(const QString& identity);
    Q_INVOKABLE void receiveTheatreCatalogue(const QString& imdb, const QVariantList& videos);
    Q_INVOKABLE QVariantMap shelfEpisode(const QString& seriesKey, const QString& id) const;
    void refreshBookCatalog();
    Q_INVOKABLE bool attachExtrasToShow(const QString& groupKey, const QString& showGroupKey);
    Q_INVOKABLE QVariantList extrasForShow(const QString& showGroupKey) const;
    Q_INVOKABLE bool detachExtras(const QString& fileId);
    Q_INVOKABLE QVariantList hiddenSeries() const;

    // ── Browse projection spine (browse-face execution plan, Slice 1) ──
    // browseAt(rootOrPath): the collapsed rows for one folder level — VaultKit::planBrowseLevel
    // for structure (folder-is-one-film, sibling/nested season fold to show, season-presence
    // facts, the episode/clip leaf grammar), decorated here with what today's index already
    // knows: away (VaultIndex row state) and a best-effort identified/resolving/localOnly state
    // for film nodes (a single real file's own group is a reliable lookup; deeper per-episode
    // state and durable uncertainty are Slices 2/6's business, not this one's). coverRef
    // (browse-artwork execution plan, Slice 3 part 2): EVERY node this method returns — Film,
    // Episode/Clip leaves (VaultIndex::rowsForPath — their own path IS the video file, never a
    // group's folder-shaped key the way Film's is), AND Folder/Show/Season containers — is now
    // walked through VaultArtworkResolver::resolve(): local art the row already carries (a video
    // group's adopted "file://" ref, or the comic/book image://comiccover|vaultbookcover/<id>
    // translation) wins outright; failing that, a matched identity's canonical poster
    // (fetched+cached by VaultPosterFetcher) or, video-only, a cached frame-grab (VaultThumbnailer
    // — the locked design's Episode still / Clip real-footage frame). A remote `identityCoverUrl`
    // is consulted ONLY as resolve()'s input — it never lands in coverRef directly. A miss returns
    // "" (typographic fallback) and kicks that producer's async fetch/grab; VaultArtworkResolver::
    // artResolved(rowKey) then fires browseArtResolved(rowKey) (see that signal below) so the
    // caller re-projects the same level. Row shape:
    // {key, nodeType, displayTitle, physicalFact, state, away, counts:{items}, coverRef, path,
    //  kind, id}.
    // `id` (vault ux uplift S6) is the node's durable vault id on Film/Episode/Clip rows — the
    // live Progress join key (VaultApi.joinRow's progressFraction/progressed override and
    // ProgressStore.watchedMark both need it; it is not derivable from `path` in QML). Container
    // rows and away-fallback rows (offlineBrowseAt) carry no id: their tiles render no progress
    // chrome by the cards' own away/precedence rules.
    // `kind` is the STORED comic|book|video the index rows under a node carry (VaultScanner's own
    // per-file classification), never a re-derivation of the structural `nodeType` — QML's identify
    // gesture branches on it to choose IMDb over the comic/manga catalogues, and this projection
    // returning "" for every row is exactly why identifying a film from the browse face used to
    // search comics. Film/Episode/Clip take it from their own group/exact-path rows; a container
    // that IS a group takes its most common row kind; a pure ancestor folder (no rows of its own)
    // and anything not indexed yet honestly stay "".
    // Slice 6: away now flows to EVERY node type, not just Film — a whole level's owning root
    // going away marks every one of its tiles, not just the ones this method already had a
    // per-row lookup for. When the owning root's directory can no longer be walked at all,
    // browseAt() falls back to offlineBrowseAt() so the level's tiles hold position (marked
    // away) instead of the grid reading as empty (design §4.7 "nothing disappears").
    // `sort` (vault ux uplift S12): "natural" (default — planBrowseLevel's locked §4.2 order:
    // folders, then series, then films, each numeric-aware by title) | "title" (ONE merged
    // numeric-aware order across every node — VaultIndex::naturalSortKey, so "Vol 2" < "Vol
    // 10") | "newest" (node's newest row mtimeMs descending) | "size" (node's total row bytes
    // descending). Newest/size keys come from the rows each branch already fetches; a pure
    // ancestor folder or season node (no rows of its own) falls back to VaultIndex::subtreeFacts.
    // Ties break by the natural key ascending (deterministic, never by SQL/walk accident).
    // "Recently played" is deliberately NOT here: its key (lastReadMs) lives in the Progress
    // store, not the index, so QML sorts the joined rows (VaultApi.sortRowsRecentlyPlayed —
    // the VaultFolderView lastread precedent). An unknown sort string reads as "natural".
    Q_INVOKABLE QVariantList browseAt(const QString& rootOrPath,
                                      const QString& sort = QStringLiteral("natural"),
                                      const QVariantMap& filter = {}) const;
    // rootsDetail(): one row per confirmed/synthetic, non-hidden root — {path, name, available,
    // itemCount, fileCount} — the rail's data source once Slice 5 wires it. Vault ux uplift
    // S11 extends each row with the "needs attention" facts: `errorCount` (rows under the root
    // carrying any recorded error state), `errorItems` (capped [{path, reason}] — the plain
    // "path · reason" list the rail's attention panel shows; 8 cap, total stays in errorCount),
    // and `watcherDegraded` (root-watch registration failure OR the recursive-registration
    // 512-dir over-budget class — both state the rescan-on-open consequence).
    Q_INVOKABLE QVariantList rootsDetail() const;
    Q_INVOKABLE QVariantList folderImportTitles(const QString& path) const;
    Q_INVOKABLE QVariantMap folderScanTitle(const QString& key, bool withArtwork) const;
    Q_INVOKABLE QVariantList folderImportLocalFiles(const QString& path, const QString& groupKey) const;
    // recentArrivals(limit): the newest-mtime index groups, most-recent first — the carousel's
    // data source once Slice 5 wires it. Row shape mirrors browseAt's film/show rows.
    Q_INVOKABLE QVariantList recentArrivals(int limit) const;
    // searchLibrary(query, limit = 60) — vault ux uplift S14, the in-vault search: one row per
    // GROUP whose cleaned file title, adopted identity title, or real on-disk filename contains
    // the query (case-insensitive; %/_ in the query are literal — VaultIndex::rowsMatching
    // escapes them). Newest-hit-first; hidden items never surface (the Hidden shelf's own
    // population). Row shape is the FULL browseAt contract (key/nodeType/displayTitle/
    // physicalFact/path/state/away/counts/coverRef/kind/id) so the SAME grid cards render it;
    // physicalFact carries the hit's crumb ("root / subfolder") — the plan's own tagging law —
    // and `id` is the S6 Progress join key so progress/watched chrome survives on search tiles.
    // Multi-select/bulk actions over results are OUT of scope (Phase-4-style ruling pending).
    Q_INVOKABLE QVariantList searchLibrary(const QString& query, int limit = 60) const;
    // seasonFactsForShow(showFolderPath) — vault ux uplift S17: the DERIVED season/episode
    // structure behind one show folder ({seasons:[{season,key,label,supplemental,total,
    // episodes:[{path,id,season,episode,title}]}], total}). `key` is the real browse key for
    // a numbered season or media-bearing supplemental folder, so QML joins watched counts by
    // identity rather than parsing display text. Natural order within each entry; season ordinals
    // via VaultKit::seasonOrdinalFromDirName (planBrowseLevel's own rule). Derivation only: no
    // watched data (the page joins Progress against each episode id), no identity state, no
    // persistence. Empty for a path that holds no rows (an unscanned folder, a sibling-
    // collapsed sentinel key).
    Q_INVOKABLE QVariantMap seasonFactsForShow(const QString& showFolderPath) const;
    // browseDetail(key): the detail sheet's ONE projection (Slice 7) — copies you hold (same
    // canonical identity across roots where identity exists, else the single physical group),
    // companions, extras, evidence, and a best-quality line. `key` is a Film browse-row's own
    // key. See VaultBrowseDetail::detailFor for the returned shape; `{found: false}` on a stale
    // key. Never cast, synopsis, or related titles — the locked design's decision #11.
    Q_INVOKABLE QVariantMap browseDetail(const QString& key) const;
    Q_INVOKABLE QVariantMap presentationDetail(const QString& key) const;
    // Slice 9 — the grid's empty-cause classification (design §4.5's four distinct causes minus
    // the formerly deferred "filtered" — VaultBrowseEmpty.qml always rendered its copy; S13's
    // filter surface is the production trigger: with an ACTIVE filter whose projection is empty
    // while the level HAS rows unfiltered, this returns "filtered". "none" when the level
    // actually has rows. See VaultBrowseEmpty::classify for the pure logic.
    Q_INVOKABLE QString browseEmptyCause(const QString& rootOrPath,
                                         const QVariantMap& filter = {}) const;
    // The owning root's total known file count — the "all away" empty state's one physical fact
    // (design plate 6: "All N items live on a drive that is not connected"). 0 when the path
    // resolves to no confirmed root or that root has no durable rows at all.
    Q_INVOKABLE int browseEmptyAwayCount(const QString& rootOrPath) const;

    // Slice 17 identity actions. The index owns the reversible decoration; this façade owns
    // the QML-facing commands and the persistent hide surface.
    void setIdentifier(VaultIdentifier* identifier);
    void enqueueProgressiveVideoMatch(const QStringList& groupKeys);
    Q_INVOKABLE bool identifyGroup(const QString& groupKey);
    Q_INVOKABLE QVariantMap videoIdentifyEvidence(const QString& groupKey) const;
    Q_INVOKABLE bool identifyGroupWith(const QString& groupKey,
                                       const QVariantMap& chosenIdentity);
    Q_INVOKABLE bool unidentifyGroup(const QString& groupKey);
    Q_INVOKABLE bool reshelveGroup(const QString& groupKey, const QString& kind);
    Q_INVOKABLE bool hideGroup(const QString& groupKey);
    Q_INVOKABLE bool restoreGroup(const QString& groupKey);
    Q_INVOKABLE bool enrichIdentity(const QString& groupKey, const QString& synopsis,
                                    const QString& coverUrl);
    Q_INVOKABLE QVariantList identityCeremonies() const;
    Q_INVOKABLE bool decideIdentityCeremony(const QString& relationship, const QString& choice);
    Q_INVOKABLE void decideImportDuplicates(const QString& relationship, const QString& choice);
    Q_INVOKABLE void cancelDuplicateImport();
    bool checkingImportDuplicates() const { return m_checkingImportDuplicates; }
    void setImportCopyProgressGuard(std::function<bool(const QString&, const QString&)> guard)
    {
        m_importCopyProgressGuard = std::move(guard);
    }

    // Read-only { id -> admissionVerdict } projection for the Vault Continue gate. Re-read from QML
    // through the revision clock (a publish/upsert bumps it); exposes no VaultIndex mutation.
    Q_INVOKABLE QVariantMap admissionById() const;

    // ── commands (C++ owns the multi-step sequences) ──
    // Desktop opens the folder chooser. Android retains its existing census flow.
    Q_INVOKABLE void addFolder(const QString& pathOrUrl);
    Q_INVOKABLE void openFolderSelection(const QString& pathOrUrl);
    Q_INVOKABLE void browseFolderSelection(const QString& childPath);
    Q_INVOKABLE void folderSelectionUp();
    Q_INVOKABLE void nextFolderSelectionPage();
    Q_INVOKABLE void previousFolderSelectionPage();
    Q_INVOKABLE void showPersonalFolderChoices(bool show);
    Q_INVOKABLE void toggleFolderSelectionEntry(const QString& path, bool directory);
    Q_INVOKABLE bool confirmFolderSelection();
    Q_INVOKABLE void cancelFolderSelection();
    // Called when the Vault opens: if a root was added but never confirmed (a picked-then-
    // abandoned folder, or a crash mid-ceremony), resume its founding card — but only ONCE
    // per app run, so dismissing it and reopening the Vault the same session does not nag.
    // Slice 18: also ensures the synthetic downloads root is present if downloads exist
    // (pre-confirmed, no card) and publishes it alongside any confirmed user roots.
    Q_INVOKABLE void offerUnconfirmedRoots();
    // Slice 18 — the downloads chip's remove action: hides the synthetic root (config
    // flag) and re-publishes WITHOUT its rows. The files + transfer history on the
    // Downloads page are untouched; setRootHidden(false) restores it.
    Q_INVOKABLE void removeDownloadsRoot();
    // Confirm the candidate root: persist the card's chip reassignments (subtreePath → kind),
    // mark the root confirmed, then re-census + publish the UNION of ALL confirmed roots.
    Q_INVOKABLE void confirmRoot(const QString& root, const QVariantMap& kindOverrides);
    // Not now — drop the candidate card; the root stays added-but-unconfirmed.
    Q_INVOKABLE void dismissCard();
    // Cancel an in-flight census.
    Q_INVOKABLE void cancelScan();
    // Reveal a Vault folder (or file) in the OS file manager. A directory opens; Windows
    // selects a file in its parent, while Linux opens the containing folder via xdg-open.
    // Returns false if the path is gone or no supported file-manager launcher is available.
    Q_INVOKABLE bool revealInExplorer(const QString& path) const;
    // Watcher-failure fallback (Slice 15): silently rescan any confirmed root whose watcher
    // is degraded, the next time the Vault opens. Publishes the UNION (never one root alone).
    Q_INVOKABLE void rescanDegradedRoots();
    // Android "All files access" on/off (QML reports PlatformRuntime.allFilesAccessGranted()
    // when the Vault opens and on resume). Off: every user root keeps its rows and reads as
    // away — never as an empty folder. On again: the roots rescan and come back untouched.
    // Always true on desktop, so this is a no-op there.
    Q_INVOKABLE void setStorageAccessGranted(bool granted);
    // ── storage management (vault ux uplift S10) — the rail overflow menu's verbs ──
    // A user-facing rescan for ONE known root (before S10 only confirm/boot/watcher paths
    // ever re-censused). Silent by design — no card rises; the scan pill shows progress.
    // Like every publish path here it re-censuses and publishes the UNION of all confirmed
    // roots (VaultScanner's whole-index replace law), so a rescan of one root can never
    // wipe a sibling root's rows. A path that is not a known, non-hidden, confirmed-or-
    // synthetic root is a no-op (never a scan of an arbitrary folder).
    Q_INVOKABLE bool rescanRoot(const QString& path, bool showProgress = false);
    // Remove a USER root entirely: config row gone (VaultConfig::removeRootCompletely(),
    // documented at VaultConfig.h as awaiting exactly this affordance), rows dropped by
    // the union republish that follows. Files on disk are NEVER touched. Forgetting the
    // SYNTHETIC downloads root delegates to removeDownloadsRoot()'s reversible hide — its
    // files belong to the Downloads lane and the config row that remembers that ownership
    // must survive. Other roots' rows, identities, and hidden items are preserved by the
    // union-publish law.
    Q_INVOKABLE void forgetRoot(const QString& path);
    // scanIgnore needles (Groundworks contract) — a case-insensitive substring test every
    // walk already threads through (census, watcher, browse projections, detail). Thin
    // passthroughs so QML never sees VaultConfig itself; setScanIgnore re-publishes so an
    // edit takes effect on the shelves immediately, not on the next unrelated scan.
    Q_INVOKABLE QStringList scanIgnore() const;
    Q_INVOKABLE void setScanIgnore(const QStringList& needles);
    // ── watcher → door/card wiring (Slice 15) ──
    void onWatcherLanded(int count);
    void onWatcherNewKind(const QString& root, const QVariantList& slices);
    void onRootAvailabilityChanged(const QString& root, bool available);

signals:
    void theatreCatalogueRequested(const QString& imdb);
    void changed();
    void scanningChanged();
    void titleScanProgressChanged();
    void folderScanChanged();
    void folderImportStarted(const QString& path, const QString& displayPath, const QString& volume);
    void scanProgressChanged();
    void candidateChanged();
    void folderSelectionChanged();
    void firstFolderIndexingChanged();
    void indexingCancelled();
    void mangaReviewChanged();
    void personalPathsChanging();
    void shelfArtworkDemand(const QStringList& groupKeys);
    void personalPathsChanged();
    void indexingFailed();
    // A live-shelf landing (Slice 15) — the door's "arrival" pulse trigger. No payload
    // beyond arrivalTick (spec §3: no counts on the door).
    void liveArrival();
    void immersiveChanged();
    void identityCeremoniesChanged();
    // Browse-artwork execution plan, Slice 3 part 2 — the resolver's re-projection hook. Fires
    // when VaultArtworkResolver::artResolved(rowKey) lands a NEWLY-cached poster/frame-grab for a
    // row a prior browseAt()/items()/series() call resolved with only "" (the typographic
    // fallback). Deliberately NARROW: unlike changed() (revision-gated — every property that reads
    // VaultLibrary.revision recomputes, `browseGridRows`/`rootsDetail`/`hiddenSeries`/
    // `admissionById`/`browseDetail`/… alike), this does not bump m_revision or emit changed() — a
    // single frame-grab landing must not force every OTHER revision-gated projection to redo its
    // own SQL/filesystem work too (this subsystem's own §4.5 note above already names that exact
    // doubling hazard for a different call). VaultPage.qml connects this directly to
    // syncGridModel() (the same in-place ListModel diff identify-in-place already reuses), which is
    // the SAME re-projection path browseGridRows' own VaultLibrary.revision dependency drives.
    void browseArtResolved(const QString& rowKey);
    // Ready-to-bind artwork for an already projected row; no catalogue reread is needed.
    void browseArtworkReady(const QString& rowKey, const QString& coverUrl);

private:
    QVariantList projectItems(const QString& kind, const QString& seriesKey, bool shelf) const;
    std::function<QVariantMap(const QString&, const QString&)> m_bookIdentityDisplay;
    QVariantList projectSeries(const QString& kind, const QString& onlyKey) const;
    void setScanning(bool scanning);
    void beginFolderScan(const QString& root, bool rescan);

    bool mayCaptureFileTrace() const;
    void recordFileTrace(const char* stage, QVariantMap event);
    QString m_fileTracePath;
    QString m_fileTraceId;
    QString m_fileTraceGroup;
    QString m_fileTraceShow;
    QElapsedTimer m_fileTraceClock;
    QVariantList m_fileTraceEvents;
    bool m_fileTraceTruncated = false;
    void finishFolderScan();
    enum class ShowPhase { Identify, Poster, Catalogue, Files };
    struct ImportShow {
        QString key, identity, title, cover, sample;
        ShowPhase phase = ShowPhase::Identify;
        bool listed = false;
        bool lookupStarted = false;
        bool prepared = false;
        QStringList paths;
        QSet<QString> eligiblePaths;
        std::function<bool()> applyIdentity;
        int done = 0;
    };
    QList<ImportShow> m_importShows;
    QSet<QString> m_importShowKeys;
    QTimer* m_showTimer = nullptr;
    QDeadlineTimer m_showDeadline;
    void advanceImportShow();
    void finishImportShow();
    void finishFolderScanTitle(const QString& key);
    void settleFolderScanCatalogue(const QString& identity);
    QVariantList summarizeImportTitles(const QString& root, const QString& key = {}, bool withArtwork = false,
                                       const QString& samplePath = {}) const;
    void tryAutoIdentifyGroup(const QString& groupKey, bool standaloneVideoOnly);
    void scheduleProgressiveVideoMatch();
    void runProgressiveVideoMatch();
    void setFirstFolderIndexing(bool first);
    void setScanActivity(const QString& root, int done, int total, const QString& phase);
    void updatePersonalPaths();
    void readFolderSelection(const QString& directory);
    void fetchFolderSelectionPage();
    void loadPersonalFolderChoices();
    // Kick off an off-thread census of an already-added root and clear any stale candidate
    // (shared by addFolder and offerUnconfirmedRoots).
    void beginCensus(const QString& path);
    // Slice 18 — publish the UNION of all confirmed roots INCLUDING the synthetic
    // downloads root (when present + not hidden). Shared by confirmRoot,
    // offerUnconfirmedRoots, and removeDownloadsRoot so every publish path folds
    // the synthetic rows in consistently.
    void publishAllConfirmed(const QStringList& requestedRoots = {}, const QString& importRoot = {});
    void scanFolderProgress(int done, int total, const QString& folder);
    void matchImportManga();
    void identifyImportedManga(quint64 request, bool timedOut = false);
    void clearMangaImport();
    void applyImportDuplicateChoice();
    void finishDuplicateImportIfDone();
    // Slice 18 — add the synthetic downloads root to config (idempotent) when
    // downloads exist and it isn't already present.
    void ensureDownloadsRoot();
    void refreshDownloads();
    // A returned root stays away until a successful aggregate publish has replaced its rows with
    // a fresh census. This prevents stale paths becoming clickable during an active/failed scan.
    void maybePublishPendingRevives();
    void scheduleAutoIdentify();
    void runAutoIdentifySlice();
    void installTheatreCatalogue(const QString& identity, VaultKit::EpisodeCatalogue catalogue);
    QVariantMap catalogueEpisode(const QString& identity, const QString& path, const QString& showTitle,
                                 const QString& groupKey) const;
    QStringList episodeMatchPaths(const QString& group, const QString& identity, QString* title) const;
    void queueEpisodeMatch(const QString& group, const QString& identity);
    void runEpisodeMatch();
    struct EpisodeMatchBatch {
        QString identity;
        QByteArray fingerprint;
        QHash<QString, QVariantMap> extra;
    };
    QString m_runningEpisodeMatch;
    QMap<QString, QString> m_episodeMatchQueue;
    QHash<QString, EpisodeMatchBatch> m_episodeMatches;
    QHash<QString, QHash<QString, QVariantMap>> m_fileEpisodes;
    QString m_episodeCacheDir;
    QHash<QString, VaultKit::EpisodeCatalogue> m_episodeCatalogues;
    QSet<QString> m_requestedCatalogues;
    QSet<QString> m_failedCatalogues;
    QSet<QString> m_folderShowsPending;
    // Files inside Extras/Bonus/Featurettes folders under an identified title are filed as that
    // title's extras through VaultConfig (the same owner as the manual verb); runs after each pass.
    void fileFolderExtras();

    VaultIndex* m_index = nullptr;
    QPointer<ImdbCatalog> m_imdbCatalog;
    VaultScanner* m_scanner = nullptr;
    VaultConfig* m_config = nullptr;
    VaultIdentity* m_identity = nullptr; // shared local identity mechanism for launch + Vault
    VaultWatcher* m_watcher = nullptr; // owns the per-root QFileSystemWatcher + debounce
    VaultIdentifier* m_identifier = nullptr; // non-owning; constructed after catalogues in main
    VaultDownloadsRoot* m_downloadsRoot = nullptr;
    // Browse-artwork execution plan, Slice 3 part 2 — owned (parented to `this`), built from the
    // constructor's `cacheDir`. See VaultThumbnailer/VaultPosterFetcher/VaultArtworkResolver for
    // what each does; VaultLibrary's own job is only to build RowFacts per row and hand the ladder
    // resolve()'s answer to browseAt()/items()/series().
    VaultThumbnailer* m_thumbnailer = nullptr;
    VaultPosterFetcher* m_posterFetcher = nullptr;
    VaultArtworkResolver* m_artworkResolver = nullptr;
    QString m_downloadsRootPath;
    int m_revision = 0;
    int m_episodeOnlyChanges = 0;
    // Derived once from indexed video rows per library/config revision; never persisted.
    mutable int m_supplementalRevision = -1;
    mutable int m_supplementalConfigRevision = -1;
    mutable QHash<QString, int> m_supplementalCounts;
    int m_arrivalTick = 0; // bumped on every live-shelf landing (the door's pulse clock)
    bool m_scanning = false;
    bool m_watcherScanning = false;
    bool m_firstFolderIndexing = false;
    bool m_publishAfterPolicy = false;
    QString m_duplicateImportRoot;
    QSet<QString> m_importCopies;
    QSet<QString> m_checkedImportCopies;
    QString m_importDuplicateChoice;
    std::shared_ptr<std::atomic_bool> m_duplicateImportCancelled;
    std::function<bool(const QString&, const QString&)> m_importCopyProgressGuard;
    bool m_checkingImportDuplicates = false;
    QString m_scanningRoot;
    QString m_scanFolder;
    int m_scanFolderDone = 0;
    int m_scanFolderTotal = 0;
    QVariantMap m_titleScanProgress;
    QString m_folderScanRoot;
    bool m_folderScanRescan = false;
    quint64 m_folderScanSerial = 0;
    QVariantMap m_folderScanCurrent;
    QString m_folderScanRecent;
    QSet<QString> m_folderScanFinishedTitles;
    QMap<QString, QString> m_folderScanCatalogues;
    QString m_scanPhase;
    QString m_mangaImportRoot;
    QVariantList m_mangaReview;
    QVariantList m_mangaLookups;
    QHash<quint64, QVariantMap> m_mangaRequests;
    QPointer<MalCatalog> m_mangaIdentityCatalogue;
    bool m_publicationPending = false;
    int m_mangaLookupTotal = 0;
    int m_mangaLookupsDone = 0;
    quint64 m_mangaRequestSequence = 0;
    struct FolderCursor;
    std::shared_ptr<FolderCursor> m_folderCursor;
    QString m_selectionRoot;
    QString m_selectionDirectory;
    QVariantMap m_selectionLocation;
    QVariantMap m_selectionRootLocation;
    QString m_selectionError;
    QVariantList m_selectionEntries;
    QList<QVariantList> m_selectionPages;
    VaultLocation::PersonalPaths m_selectionDraft;
    bool m_selectionBusy = false;
    bool m_selectionRootReady = false;
    bool m_selectionMore = false;
    bool m_selectionPersonalView = false;
    int m_selectionOffset = 0;
    int m_selectionPage = 0;
    bool m_selectionCursorMore = false;
    QVariantMap m_scanCounts;
    int m_scanDone = 0;
    int m_scanTotal = 0;
    QVariantList m_candidate;
    QString m_candidateRoot;
    QSet<QString> m_offeredThisRun; // normalized roots whose card we already raised this launch
    QSet<QString> m_pendingReviveRoots;
    bool m_revivalRescanInFlight = false;
    bool m_bootRepublishDone = false;
    QStringList m_shelfArtworkPriority;
    QSet<QString> m_progressiveVideoQueued;
    QStringList m_progressiveVideoQueue;
    bool m_progressiveVideoScheduled = false;
    bool m_autoIdentifyScheduled = false;
    bool m_autoIdentifyDirty = false;
    bool m_autoIdentifyKeysReady = false;
    int m_autoIdentifyCursor = 0;
    QStringList m_autoIdentifyKeys;
};
