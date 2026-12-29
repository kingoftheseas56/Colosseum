#include "VaultLibrary.h"
#include "MalCatalog.h"
#include "ImdbCatalog.h"
#include "VaultIndex.h"
#include "VaultScanner.h"
#include "VaultConfig.h"
#include "VaultIdentity.h"
#include "VaultWatcher.h"
#include "VaultDownloadsRoot.h"
#include "VaultEpisodeMatcher.h"
#include "ComicCoverId.h"
#include "VaultIdentifier.h"
#include "VaultInterpretation.h"
#include "VaultKit.h"
#include "VaultStoreIo.h"
#include <QJsonArray>
#include "VaultBrowseAway.h"
#include "VaultBrowseDetail.h"
#include "VaultBrowseEmpty.h"
#include "VaultThumbnailer.h"
#include "VaultPosterFetcher.h"
#include "VaultArtworkResolver.h"
#include "VaultLocation.h"
#include "DownloadMediaPaths.h"

#include <QCollator>
#include <QCryptographicHash>
#include <QDataStream>
#include <QDebug>
#include <QDir>
#include <QDirIterator>
#include <QFuture>
#include <QFutureWatcher>
#include <QtConcurrent>
#include <QFile>
#include <QFileInfo>
#include <QJsonObject>
#include <QMap>
#include <QMetaMethod>
#include <QProcess>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QStorageInfo>
#include <QTimer>
#include <QUrl>
#include <algorithm>
#include <utility>
#include <vector>

// Mirror VaultConfig::norm so an offered-root key matches the normalized path in roots().
static QString normPath(const QString& p)
{
    return VaultLocation::normalize(p);
}

static QString videoBackdropUrl(const QString& imdbId)
{
    return QStringLiteral("https://live.metahub.space/background/medium/") + imdbId + QStringLiteral("/img");
}

static bool hasLocalEpisodeLayout(const VaultIndex::FileRow& row)
{
    if (row.kind != QLatin1String("video") || row.groupKey.isEmpty() || row.groupKey == row.path)
        return false;
    if (!VaultKit::episodeSeriesTitle(row.realName).isEmpty() || (!row.subfolder.isEmpty()
        && VaultKit::isSeasonLikeDirName(row.subfolder.section(QLatin1Char('/'), 0, 0))))
        return true;
    const auto root = VaultKit::seasonSeriesRoot(row.path);
    return !root.isEmpty() && normPath(root) == normPath(row.groupKey);
}

static bool hasConfirmedVideoSeries(const VaultIndex::FileRow& row)
{
    return !row.identityId.isEmpty() && !row.identitySuppressed
        && (row.identityType == QLatin1String("series") || row.identityType == QLatin1String("mini"));
}

// Browse-artwork execution plan, Slice 3 part 2: an Episode or Clip browse node's OWN `path` IS
// the video file (VaultKit::planBrowseLevel's loose-video leaf grammar) — never a group's
// logical group key used by a Film node, so a group lookup cannot answer what the index knows
// about this exact file.
// VaultIndex::rowsForPath (added for this) closes that gap with an exact-path query, bounded to
// 0-or-1 rows in practice. Returns the resolver's answer, or "" when there's nothing yet (a miss
// still kicks that producer's async fetch/grab inside resolve() itself).
//
// Identify-catalogue routing fix: the caller now performs the rowsForPath() lookup itself (it also
// needs the row's stored `kind` for the projection) and hands the rows in, so a level of 300+
// episode leaves still costs exactly ONE exact-path query per leaf, not two.
static QString resolveVideoLeafCoverRef(const QList<VaultIndex::FileRow>& rows,
                                        VaultArtworkResolver* resolver, const QString& rowKey)
{
    if (!resolver || rows.isEmpty())
        return QString(); // not indexed yet (e.g. mid-scan) — honest "no facts", never invented
    const VaultIndex::FileRow& row = rows.first();
    VaultArtworkResolver::RowFacts facts;
    facts.rowKey = rowKey;
    facts.kind = QStringLiteral("video");
    facts.path = row.path;
    // VaultEnricher-adopted "file://" local artwork, if any — the row's own coverRef for a video
    // kind is already a ready-to-bind local ref (never an in-archive entry name, that's comic/book
    // only), same convention the Film branch and items()/series() already rely on.
    facts.localRef = row.coverRef;
    if (!row.identityId.isEmpty() && !row.identitySuppressed) {
        facts.identityId = row.identityId;
        facts.posterUrl = row.identityCoverUrl;
    }
    facts.size = row.size;
    facts.mtimeMs = row.mtimeMs;
    facts.durationSec = row.durationSec;
    return resolver->resolve(facts);
}

// The stored `kind` (comic|book|video) that a browse node inherits from the index rows underneath
// it. kind is DATA — VaultScanner's own per-file classification, persisted on every VaultIndex
// row — and is deliberately NOT re-derived from the structural nodeType: the identify flow
// branches on kind to pick a catalogue (IMDb for video, Comics/MAL otherwise), so a guess here is
// how a film ends up searched against comic catalogues. A mixed folder answers with its most
// common kind; the first row to reach that count wins a tie, which keeps one level's answer
// stable across calls. "" when nothing underneath is indexed yet (mid-scan) — an honest "not
// known", never an invented default.
static QString dominantRowKind(const QList<VaultIndex::FileRow>& rows)
{
    QMap<QString, int> tally;
    QString best;
    int bestCount = 0;
    for (const VaultIndex::FileRow& row : rows) {
        if (row.kind.isEmpty())
            continue;
        const int seen = ++tally[row.kind];
        if (seen > bestCount) {
            bestCount = seen;
            best = row.kind;
        }
    }
    return best;
}

// Vault ux uplift S6: the node's durable vault id — the live Progress join key. The id is
// "vault:" + SHA-1 of normalizedPath::size::mtimeMs (VaultIdentity), so QML cannot derive it
// from the row's path alone; without it on the row, VaultApi.joinRow's progressFraction/
// progressed override (and ProgressStore.watchedMark for the watched tick) are structurally
// unreachable from the browse face. An Episode/Clip node's exact-path rows are the file itself;
// the first row carrying an id wins (a one-file leaf has exactly one).
static void insertLeafJoinId(QVariantMap& m, const QList<VaultIndex::FileRow>& rows)
{
    for (const VaultIndex::FileRow& row : rows) {
        if (!row.id.isEmpty()) {
            m.insert(QStringLiteral("id"), row.id);
            return;
        }
    }
}

// Vault ux uplift S13: does a finished browse row pass the active filter? Empty/absent values
// are no-ops — the unfiltered projection stays the default and every predicate is ANDed. The
// watched-state filter is deliberately absent here: its fact (ProgressStore.watchedMark) lives
// in the Progress store, not the index, so QML applies it over the joined rows
// (VaultApi.filterRowsByWatched) — the same store-boundary split "recently played" follows.
static bool rowPassesFilter(const QVariantMap& row, const QVariantMap& filter)
{
    const QString kind = filter.value(QStringLiteral("kind")).toString();
    if (!kind.isEmpty() && row.value(QStringLiteral("kind")).toString() != kind)
        return false;
    const QString identState = filter.value(QStringLiteral("identState")).toString();
    if (!identState.isEmpty() && row.value(QStringLiteral("state")).toString() != identState)
        return false;
    const QString presence = filter.value(QStringLiteral("presence")).toString();
    const bool away = row.value(QStringLiteral("away")).toBool();
    if (presence == QLatin1String("present") && away)
        return false;
    if (presence == QLatin1String("away") && !away)
        return false;
    return true;
}

static bool filterHasAnyPredicate(const QVariantMap& filter)
{
    return !filter.value(QStringLiteral("kind")).toString().isEmpty()
        || !filter.value(QStringLiteral("identState")).toString().isEmpty()
        || !filter.value(QStringLiteral("presence")).toString().isEmpty();
}

using EpisodeMatches = QHash<QString, QVariantMap>;

static EpisodeMatches matchAdditionalEpisodes(const QString& imdb, const QString& title,
                                              const QStringList& paths,
                                              const VaultKit::EpisodeCatalogue& catalogue)
{
    const auto decisions = VaultEpisodeMatcher::matchEpisodes(paths, imdb, title, catalogue.videos);
    if (decisions.size() != paths.size()) return {};

    EpisodeMatches extra;
    for (qsizetype i = 0; i < paths.size(); ++i) {
        const auto& episode = decisions.at(i);
        if (!episode.matched) continue;
        const auto slot = QString::number(episode.season) + QLatin1Char(':') + QString::number(episode.episode);
        if (catalogue.bySlot.value(slot).isEmpty()) continue;

        // Keep unambiguous matches already made by the catalogue's direct parser.
        const auto& path = paths.at(i);
        if (!catalogue.matchFile(path, title).isEmpty()) continue;
        extra.insert(path, {{QStringLiteral("season"), episode.season},
                            {QStringLiteral("episode"), episode.episode}});
    }
    return extra;
}

VaultLibrary::VaultLibrary(VaultIndex* index, VaultScanner* scanner, VaultConfig* config,
                           VaultIdentity* identity, QString cacheDir, QObject* parent)
    : QObject(parent), m_index(index), m_scanner(scanner), m_config(config), m_identity(identity)
{
    const auto tracePath = qEnvironmentVariable("COLOSSEUM_VAULT_TRACE_FILE");
    if (QDir::isAbsolutePath(tracePath) && VaultKit::kindForFile(tracePath) == VaultKit::MediaKind::Video) {
        m_fileTracePath = normPath(QDir::fromNativeSeparators(tracePath));
        m_fileTraceClock.start();
    }
    // Upgrade derived groups from the available index before the first shelf reads it.
    // The archive contents, catalogue matches and exact file IDs remain intact.
    if (m_index && m_config) {
        QSet<QString> syntheticRoots;
        for (const auto& value : m_config->roots()) {
            const auto root = value.toMap();
            if (root.value(QStringLiteral("synthetic")).toBool())
                syntheticRoots.insert(normPath(root.value(QStringLiteral("path")).toString()));
        }
        if ((!m_scanner || !m_scanner->defersComicArchives())
            && !VaultInterpretation::refreshIndexedComicGroups(*m_index, m_config->kindOverrides(), syntheticRoots))
            qWarning() << "Vault could not refresh indexed comic groups";
        if (!VaultInterpretation::refreshIndexedAudiobookGroups(*m_index, syntheticRoots))
            qWarning() << "Vault could not refresh indexed audiobook groups";
    }

    // Browse-artwork execution plan, Slice 3 part 2 — owned, parented to `this` (same lifetime
    // discipline as m_watcher below). artResolved(rowKey) re-fires as the narrow
    // browseArtResolved(rowKey) signal (see its own doc in VaultLibrary.h) rather than touching
    // m_revision/changed() — a resolved thumbnail must not force every OTHER revision-gated
    // projection to redo its own work.
    m_episodeCacheDir = QDir(cacheDir).filePath(QStringLiteral("theatre-episodes"));
    m_thumbnailer = new VaultThumbnailer(cacheDir, this);
    m_posterFetcher = new VaultPosterFetcher(cacheDir, this);
    connect(m_posterFetcher, &VaultPosterFetcher::posterReady, this, [this](const QString& identity, const QString& path) {
        if (m_importShows.isEmpty() || m_importShows.first().identity != identity) return;
        m_importShows.first().cover = QUrl::fromLocalFile(path).toString();
        emit folderScanChanged();
    });
    m_artworkResolver = new VaultArtworkResolver(m_thumbnailer, m_posterFetcher, this);
    connect(m_artworkResolver, &VaultArtworkResolver::artResolved, this,
            &VaultLibrary::browseArtResolved);
    connect(m_artworkResolver, &VaultArtworkResolver::artReady, this,
            &VaultLibrary::browseArtworkReady);

    // revision tracks committed index truth. VaultIndex::changed() fires after a successful
    // publish()/upsert() only, so a bump always means new published truth to repaint from.
    if (m_index) {
        connect(m_index, &VaultIndex::changed, this, [this]() {
            m_artworkResolver->clearPendingRows();
            ++m_revision;
            emit changed();
            if (m_identifier && !m_index->isPreparingPersonalPaths())
                scheduleAutoIdentify();
        });
    }
    if (m_index) {
        connect(m_index, &VaultIndex::personalPathsPrepared, this, [this](bool success) {
            if (success && m_identity) {
                m_identity->setPersonalPaths(m_index->personalPaths());
                emit identityCeremoniesChanged();
            }
            if (!m_publishAfterPolicy)
                return;
            m_publishAfterPolicy = false;
            if (success) {
                const auto importRoot = m_duplicateImportRoot;
                const auto root = importRoot.isEmpty() ? m_folderScanRoot : importRoot;
                publishAllConfirmed(root.isEmpty() ? QStringList{} : QStringList{root}, importRoot);
            } else {
                cancelDuplicateImport();
                setScanning(false);
                setFirstFolderIndexing(false);
                emit indexingFailed();
            }
        });
    }
    if (m_config) {
        updatePersonalPaths();
        connect(m_config, &VaultConfig::personalPathsChanged, this, &VaultLibrary::updatePersonalPaths);
    }
    if (m_identity) {
        connect(m_identity, &VaultIdentity::changed, this,
                &VaultLibrary::identityCeremoniesChanged);
    }
    connect(this, &VaultLibrary::indexingFailed, this, [this] {
        if (!m_scanning) finishFolderScan();
    });
    connect(this, &VaultLibrary::indexingCancelled, this, &VaultLibrary::finishFolderScan);
    m_showTimer = new QTimer(this);
    m_showTimer->setSingleShot(true);
    connect(m_showTimer, &QTimer::timeout, this, &VaultLibrary::advanceImportShow);
    if (m_scanner) {
        if (fileTraceEnabled()) {
            m_scanner->setFileTracePath(m_fileTracePath);
            connect(m_scanner, &VaultScanner::tracedFileReused, this, [this](const QString& id, const QString& groupKey) {
                if (!mayCaptureFileTrace() || !VaultLocation::containsPath(m_folderScanRoot, m_fileTracePath))
                    return;
                m_fileTraceId = id;
                m_fileTraceGroup = groupKey;
                recordFileTrace("rescan", {{"decision", "reused-unchanged-row"}});
            });
        }
        connect(m_scanner, &VaultScanner::titleProgressChanged, this, [this](const QVariantMap& changes) {
            if (!m_scanning) return;
            m_titleScanProgress.insert(changes);
            emit titleScanProgressChanged();
        });
        connect(m_scanner, &VaultScanner::fileCounts, this, [this](int processed, int discovered, bool complete) {
            if (m_folderScanRoot.isEmpty()) return;
            if (m_scanCounts.value("processed").toInt() == processed
                && m_scanCounts.value("discovered").toInt() == discovered
                && m_scanCounts.value("complete").toBool() == complete) return;
            m_scanCounts = {{"processed", processed}, {"discovered", discovered}, {"complete", complete}};
            emit scanProgressChanged();
        });
        connect(m_scanner, &VaultScanner::scanActivity, this, &VaultLibrary::setScanActivity);
        connect(m_scanner, &VaultScanner::activeTitleChanged, this, [this](const QVariantMap& title) {
            if (m_folderScanRoot != title.value(QStringLiteral("root")).toString()
                || m_folderScanCurrent == title) return;
            if (title.value("kind") == QLatin1String("video")
                && (!VaultKit::seasonSeriesRoot(title.value("samplePath").toString()).isEmpty()
                    || VaultKit::parseEpisodeNumber(title.value("file").toString()).matched
                    || title.value("key").toString().contains(QLatin1String("::show::")))) return;
            m_folderScanCurrent = title;
            emit folderScanChanged();
        });
        connect(m_scanner, &VaultScanner::progress, this,
                [this](const QString&, int done, int total, const QString& folder) {
            scanFolderProgress(done, total, folder);
        });
        const auto enqueueImportShow = [this](const VaultIndex::FileRow& row) {
            ImportShow show;
            show.key = row.groupKey;
            show.title = row.groupTitle;
            show.sample = row.path;
            m_importShowKeys.insert(show.key);
            m_importShows.append(show);
            if (m_importShows.size() == 1) {
                emit folderScanChanged();
                m_showTimer->start(0);
            }
        };
        connect(m_scanner, &VaultScanner::scanBatchPublished, this, [this, enqueueImportShow](const QList<VaultIndex::FileRow>& rows) {
            for (const auto& row : rows) {
                if (fileTraceEnabled() && row.rootPath == m_folderScanRoot && normPath(row.path) == m_fileTracePath
                    && mayCaptureFileTrace()) {
                    m_fileTraceId = row.id;
                    m_fileTraceGroup = row.groupKey;
                    recordFileTrace("rescan", {{"decision", "published-row"}});
                }
                if (row.kind != QLatin1String("video") || row.groupKey.isEmpty()) continue;
                const bool season = normPath(VaultKit::seasonSeriesRoot(row.path)) == normPath(row.groupKey);
                if (row.rootPath == m_folderScanRoot && !m_folderScanRoot.isEmpty()) {
                    if (m_importShowKeys.contains(row.groupKey)) continue;
                    if (!season && !VaultKit::parseEpisodeNumber(row.realName).matched
                        && !row.groupKey.contains(QLatin1String("::show::"))) continue;
                    enqueueImportShow(row);
                } else if (season) {
                    m_folderShowsPending.insert(row.groupKey);
                }
            }
        });
        connect(m_scanner, &VaultScanner::titlesIndexed, this, [this, enqueueImportShow](const QStringList& keys, const QString& root) {
            const bool presented = root == m_folderScanRoot && !root.isEmpty();
            for (const auto& key : keys) {
                m_titleScanProgress.remove(key);
                if (m_identifier && m_folderShowsPending.remove(key))
                    tryAutoIdentifyGroup(key, false);
                if (presented && m_folderScanRescan && !m_importShowKeys.contains(key) && m_index) {
                    // The watcher may have saved the file already. An unchanged scan
                    // still completes the title, but emits no scanBatchPublished for it.
                    const auto group = m_index->rowsForGroup(key);
                    const auto arrival = std::find_if(group.cbegin(), group.cend(), [this](const auto& row) {
                        return row.rootPath == m_folderScanRoot && !row.away && !row.identitySuppressed
                            && row.identityId.isEmpty() && hasLocalEpisodeLayout(row) && !m_config->isHidden(row.id);
                    });
                    if (arrival != group.cend() && std::any_of(group.cbegin(), group.cend(), [this](const auto& row) {
                            return row.rootPath == m_folderScanRoot && !row.away && hasConfirmedVideoSeries(row);
                        }))
                        enqueueImportShow(*arrival);
                }
                if (presented && m_importShowKeys.contains(key)) {
                    for (auto& show : m_importShows)
                        if (show.key == key) { show.listed = true; break; }
                    if (!m_importShows.isEmpty() && m_importShows.first().key == key
                        && !m_showTimer->isActive()) m_showTimer->start(0);
                } else if (presented) {
                    if (fileTraceEnabled() && key == m_fileTraceGroup)
                        recordFileTrace("matching", {{"ran", false}, {"decision", "title-not-queued"}});
                    finishFolderScanTitle(key);
                }
            }
            emit titleScanProgressChanged();
            if (presented) emit folderScanChanged();
        });
        connect(m_scanner, &VaultScanner::mangaCandidatesFound, this,
                [this](const QString& root, const QVariantList& groups) {
            if (root != m_mangaImportRoot) return;
            m_mangaLookups.append(groups);
            m_mangaLookupTotal += groups.size();
            for (const auto& entry : groups) {
                const auto key = entry.toMap().value(QStringLiteral("key")).toString();
                m_titleScanProgress.insert(key, QVariantMap{{QStringLiteral("matching"), true}});
            }
            emit titleScanProgressChanged();
            matchImportManga();
        });
        // A finished census: cancelled → clear; otherwise the candidate raises the card.
        connect(m_scanner, &VaultScanner::scanFinished, this,
                [this](const QString& root, const QVariantList& slices, bool cancelled) {
                    setScanning(false);
                    if (cancelled) {
                        m_candidate.clear();
                        m_candidateRoot.clear();
                    } else {
                        m_candidate = slices;
                        m_candidateRoot = root;
                    }
                    emit candidateChanged();
                    maybePublishPendingRevives();
                });
        connect(m_scanner, &VaultScanner::importCopiesFound, this,
                [this](const QString& root, const QStringList& relationships) {
            if (!m_duplicateImportCancelled || normPath(root) != m_duplicateImportRoot)
                return;
            for (const auto& relationship : relationships)
                m_importCopies.insert(relationship);
            applyImportDuplicateChoice();
            emit identityCeremoniesChanged();
        });
        connect(m_scanner, &VaultScanner::publicationFinished, this,
                [this](bool published, bool cancelled, bool scannedUserRoot) {
                    const bool first = m_firstFolderIndexing;
                    const bool completionSaved = !first || !published || !scannedUserRoot
                        || m_config->markFolderImportComplete();
                    m_publicationPending = false;
                    if (!published) clearMangaImport();
                    const bool matching = published && m_mangaLookupTotal > 0;
                    // Publication is the final membership boundary for deferred moves and flat groups.
                    if (published) {
                        for (auto& show : m_importShows) show.listed = true;
                        if (!m_importShows.isEmpty() && !m_showTimer->isActive()) m_showTimer->start(0);
                    } else finishFolderScan();
                    if (!matching) setScanning(false);
                    else {
                        m_titleScanProgress.removeIf([](QVariantMap::iterator entry) {
                            return !entry.value().toMap().value(QStringLiteral("matching")).toBool();
                        });
                        emit titleScanProgressChanged();
                    }
                    setFirstFolderIndexing(false);
                    if (published)
                        finishDuplicateImportIfDone();
                    else
                        cancelDuplicateImport();
                    m_revivalRescanInFlight = false;
                    if (published) {
                        m_pendingReviveRoots.clear();
                        scheduleAutoIdentify();
                    }
                    if (cancelled)
                        emit indexingCancelled();
                    else if (!published || !completionSaved || (first && !scannedUserRoot))
                        emit indexingFailed();
                    if (matching) {
                        matchImportManga();
                    } else if (!m_mangaReview.isEmpty()) {
                        emit mangaReviewChanged();
                    }
                });
    }

    // ── live shelves (Slice 15): the watcher owns the per-root QFileSystemWatcher + debounce; ──
    // VaultLibrary relays landings to the door (arrivalTick/liveArrival) and new-kind arrivals
    // to the one-slice confirmation card (S11 law). Watch the confirmed roots present at boot.
    m_watcher = new VaultWatcher(index, identity, config, this);
    if (fileTraceEnabled()) {
        m_watcher->setFileTracePath(m_fileTracePath);
        connect(m_watcher, &VaultWatcher::tracedFileIndexed, this, [this](const QString& id, const QString& admission) {
            if (!mayCaptureFileTrace()) return;
            m_fileTraceId = id;
            recordFileTrace("discovery", {{"decision", "watcher-indexed"}, {"admission", admission}});
        });
    }
    m_watcher->setDeferComicArchives(m_scanner && m_scanner->defersComicArchives());
    connect(m_watcher, &VaultWatcher::landed, this, &VaultLibrary::onWatcherLanded);
    connect(m_watcher, &VaultWatcher::newKindArrival, this, &VaultLibrary::onWatcherNewKind);
    connect(m_watcher, &VaultWatcher::rootAvailabilityChanged, this,
            &VaultLibrary::onRootAvailabilityChanged);
    connect(m_watcher, &VaultWatcher::scanActivity, this,
            [this](const QString& root, int done, int total, const QString& phase) {
                if (m_scanning)
                    return;
                setScanActivity(root, done, total, phase);
                if (!m_watcherScanning) {
                    m_watcherScanning = true;
                    emit scanningChanged();
                }
            });
    connect(m_watcher, &VaultWatcher::scanEnded, this, [this] {
        if (m_watcherScanning) {
            m_watcherScanning = false;
            emit scanningChanged();
        }
    });
    m_watcher->refresh();
}

QVariantList VaultLibrary::identityCeremonies() const
{
    if (!m_identity || (m_index && m_index->isPreparingPersonalPaths()))
        return {};
    auto ceremonies = m_identity->pendingCeremonies();
    // Ask only about files inside a current Vault folder. Questions left over from a
    // folder that was removed stay saved and come back if that folder is added again.
    QStringList rootPaths;
    if (m_config) {
        for (const auto& value : m_config->roots())
            rootPaths.append(VaultLocation::normalize(value.toMap().value(QStringLiteral("path")).toString()));
    }
    ceremonies.removeIf([&rootPaths](const QVariant& value) {
        const auto path = VaultLocation::normalize(value.toMap().value(QStringLiteral("newPath")).toString());
        if (VaultLocation::isContentUri(path)) return false; // Android document URIs don't nest by prefix
        return std::none_of(rootPaths.cbegin(), rootPaths.cend(),
                            [&path](const QString& root) { return VaultLocation::containsPath(root, path); });
    });
    if (m_scanner && m_scanner->defersComicArchives()) {
        const auto overrides = m_config ? m_config->kindOverrides() : QVariantMap{};
        ceremonies.removeIf([&overrides](const QVariant& value) {
            const auto row = value.toMap();
            for (const auto& field : {QStringLiteral("oldPath"), QStringLiteral("newPath")}) {
                const auto path = row.value(field).toString();
                if (VaultScanner::deferredComicArchive(path)
                    && !overrides.contains(VaultScanner::mangaImportArchiveKey(path)))
                    return true;
            }
            return false;
        });
    }
    for (auto& value : ceremonies) {
        auto row = value.toMap();
        const auto relationship = row.value(QStringLiteral("relationship")).toString();
        if (!m_importCopies.contains(relationship))
            continue;
        row.insert(QStringLiteral("canApplyToRemaining"), m_identity->pendingImportCopy(relationship).has_value());
        row.insert(QStringLiteral("bulkNeedsReview"), m_checkedImportCopies.contains(relationship));
        value = row;
    }
    return ceremonies;
}

bool VaultLibrary::decideIdentityCeremony(const QString& relationship, const QString& choice)
{
    if (!m_identity || (m_index && m_index->isPreparingPersonalPaths()))
        return false;
    const bool accepted = m_identity->decideCeremony(relationship, choice);
    if (accepted) {
        m_importCopies.remove(relationship);
        finishDuplicateImportIfDone();
        emit identityCeremoniesChanged();
    }
    return accepted;
}

void VaultLibrary::decideImportDuplicates(const QString& relationship, const QString& choice)
{
    if (!m_importCopies.contains(relationship) || !m_identity || m_checkingImportDuplicates
        || !m_identity->pendingImportCopy(relationship)
        || (choice != QLatin1String("separate-copy") && choice != QLatin1String("use-existing-state")))
        return;
    m_importDuplicateChoice = choice;
    m_checkedImportCopies.clear();
    applyImportDuplicateChoice();
}

void VaultLibrary::cancelDuplicateImport()
{
    if (!m_duplicateImportCancelled)
        return;
    m_duplicateImportCancelled->store(true);
    m_duplicateImportCancelled.reset();
    m_duplicateImportRoot.clear();
    m_importCopies.clear();
    m_checkedImportCopies.clear();
    m_importDuplicateChoice.clear();
    m_checkingImportDuplicates = false;
    emit identityCeremoniesChanged();
}

void VaultLibrary::finishDuplicateImportIfDone()
{
    if (!m_scanning && !m_checkingImportDuplicates && m_importCopies.isEmpty())
        cancelDuplicateImport();
}

void VaultLibrary::applyImportDuplicateChoice()
{
    if (!m_duplicateImportCancelled || m_importDuplicateChoice.isEmpty() || m_checkingImportDuplicates)
        return;

    QList<VaultIdentity::ImportCopy> pending;
    constexpr qsizetype batchSize = 16;
    const auto remaining = m_importCopies - m_checkedImportCopies;
    for (const auto& relationship : remaining) {
        m_checkedImportCopies.insert(relationship);
        if (const auto pair = m_identity->pendingImportCopy(relationship))
            pending.append(*pair);
        if (pending.size() == batchSize)
            break;
    }
    if (pending.isEmpty())
        return;

    const auto cancelled = m_duplicateImportCancelled;
    const auto choice = m_importDuplicateChoice;
    const bool sharing = choice == QLatin1String("use-existing-state");
    auto* check = new QFutureWatcher<QList<VaultIdentity::ImportCopy>>(this);
    connect(check, &QFutureWatcherBase::finished, this, [this, check, cancelled, choice] {
        const auto verified = check->result();
        check->deleteLater();
        if (cancelled->load())
            return;

        const auto canShare = [this](const VaultIdentity::ImportCopy& pair) {
            if (!m_importCopyProgressGuard || immersive() || !m_index)
                return false;
            const auto kind = VaultKit::kindForFile(pair.copy.path);
            if (kind == VaultKit::MediaKind::Unknown)
                return false;
            if (kind == VaultKit::MediaKind::Audio) {
                // One track cannot safely stand in for a whole recording with its own resume state.
                const auto source = m_index->rowsForPath(pair.original.path);
                const auto target = m_index->rowsForPath(pair.copy.path);
                if (source.size() != 1 || target.size() != 1
                    || VaultInterpretation::isAudiobook(source.first()) != VaultInterpretation::isAudiobook(target.first())
                    || m_index->rowsForGroup(source.first().groupKey).size() != 1
                    || m_index->rowsForGroup(target.first().groupKey).size() != 1)
                    return false;
            }
            return m_importCopyProgressGuard(pair.copyId, pair.copy.path);
        };
        const auto applied = m_identity->decideVerifiedImportCopies(verified, choice, canShare);
        for (const auto& relationship : applied)
            m_importCopies.remove(relationship);
        m_checkingImportDuplicates = false;
        applyImportDuplicateChoice();
        finishDuplicateImportIfDone();
        emit identityCeremoniesChanged();
    });
    m_checkingImportDuplicates = true;
    check->setFuture(QtConcurrent::run([pending = std::move(pending), cancelled, sharing] {
        QList<VaultIdentity::ImportCopy> verified;
        for (const auto& pair : pending) {
            if (cancelled->load())
                break;
            if (VaultIdentity::verifyImportCopy(pair, sharing, *cancelled))
                verified.append(pair);
        }
        return verified;
    }));
    emit identityCeremoniesChanged();
}

void VaultLibrary::setIdentifier(VaultIdentifier* identifier)
{
    m_identifier = identifier;
    scheduleAutoIdentify();
}

void VaultLibrary::prioritizeShelfArtwork(const QStringList& groupKeys)
{
    const auto keys = groupKeys.mid(0, 20);
    if (m_shelfArtworkPriority == keys || !m_index || m_index->isPreparingPersonalPaths())
        return;
    m_shelfArtworkPriority = keys;
    emit shelfArtworkDemand(keys);

    QStringList identities;
    for (const auto& key : keys) {
        for (const auto& row : m_index->rowsForGroup(key)) {
            if (row.kind == QLatin1String("video") && !row.identityId.isEmpty()
                && !identities.contains(row.identityId))
                identities.append(row.identityId);
        }
    }
    m_posterFetcher->prioritize(identities);
}

void VaultLibrary::enqueueProgressiveVideoMatch(const QStringList& groupKeys)
{
    for (const auto& key : groupKeys) {
        if (!m_progressiveVideoQueued.contains(key)) {
            m_progressiveVideoQueued.insert(key);
            m_progressiveVideoQueue.append(key);
        }
    }
    scheduleProgressiveVideoMatch();
}

void VaultLibrary::scheduleProgressiveVideoMatch()
{
    if (m_progressiveVideoScheduled || m_progressiveVideoQueue.isEmpty())
        return;
    m_progressiveVideoScheduled = true;
    QTimer::singleShot(60, this, &VaultLibrary::runProgressiveVideoMatch);
}

void VaultLibrary::runProgressiveVideoMatch()
{
    m_progressiveVideoScheduled = false;
    if (m_progressiveVideoQueue.isEmpty())
        return;
    if (!m_identifier || immersive() || m_index->isPreparingPersonalPaths()
        || (m_imdbCatalog && m_imdbCatalog->remotePendingCount() >= 4)) {
        m_progressiveVideoScheduled = true;
        QTimer::singleShot(200, this, &VaultLibrary::runProgressiveVideoMatch);
        return;
    }

    QString key;
    for (const auto& priority : m_shelfArtworkPriority) {
        if (m_progressiveVideoQueued.contains(priority)) {
            key = priority;
            break;
        }
    }
    if (key.isEmpty())
        key = m_progressiveVideoQueue.takeFirst();
    else
        m_progressiveVideoQueue.removeOne(key);
    m_progressiveVideoQueued.remove(key);
    tryAutoIdentifyGroup(key, true);
    scheduleProgressiveVideoMatch();
}

void VaultLibrary::scheduleAutoIdentify()
{
    // Once the active local pass settles, catalogue work sees the committed
    // membership without racing each provisional insert during a long import.
    if (!m_identifier || m_scanning)
        return;
    if (m_autoIdentifyScheduled) {
        m_autoIdentifyDirty = true;
        return;
    }
    m_autoIdentifyScheduled = true;
    m_autoIdentifyDirty = false;
    m_autoIdentifyKeysReady = false;
    m_autoIdentifyCursor = 0;
    m_autoIdentifyKeys.clear();
    QTimer::singleShot(0, this, &VaultLibrary::runAutoIdentifySlice);
}

void VaultLibrary::refreshBookCatalog()
{
    scheduleAutoIdentify();
    ++m_revision;
    emit changed();
}

void VaultLibrary::runAutoIdentifySlice()
{
    if (!m_identifier || m_scanning) {
        m_autoIdentifyScheduled = false;
        return;
    }
    // The watcher already exposes the immersive gate. Yield rather than competing with a
    // reader/player, and resume when the local-media surface is available again.
    if (immersive()) {
        QTimer::singleShot(250, this, &VaultLibrary::runAutoIdentifySlice);
        return;
    }
    if (!m_autoIdentifyKeysReady) {
        const QStringList kinds = {QStringLiteral("video"), QStringLiteral("book"), QStringLiteral("comic")};
        for (const QString& kind : kinds) {
            for (const QVariant& value : m_index->groupsForKind(kind)) {
                const QString key = value.toMap().value(QStringLiteral("groupKey")).toString();
                if (key.isEmpty() || m_autoIdentifyKeys.contains(key))
                    continue;
                if (kind == QLatin1String("comic") && m_scanner && m_scanner->defersComicArchives()) {
                    const auto files = m_index->rowsForGroup(key);
                    if (std::none_of(files.cbegin(), files.cend(), [](const auto& file) {
                            return VaultScanner::mangaArchive(file.path, file.groupKey);
                        }))
                        continue;
                }
                m_autoIdentifyKeys.append(key);
            }
        }
        m_autoIdentifyKeysReady = true;
    }
    if (m_autoIdentifyCursor >= m_autoIdentifyKeys.size()) {
        m_identifier->backfillVideoGenres();
        fileFolderExtras();
        const bool rerun = m_autoIdentifyDirty;
        m_autoIdentifyScheduled = false;
        m_autoIdentifyDirty = false;
        m_autoIdentifyKeysReady = false;
        m_autoIdentifyKeys.clear();
        if (rerun)
            scheduleAutoIdentify();
        return;
    }

    if (m_imdbCatalog && m_imdbCatalog->remotePendingCount() >= 4) {
        QTimer::singleShot(200, this, &VaultLibrary::runAutoIdentifySlice);
        return;
    }
    tryAutoIdentifyGroup(m_autoIdentifyKeys.at(m_autoIdentifyCursor++), false);
    // Give QML incubation and rendering a frame between groups.
    QTimer::singleShot(16, this, &VaultLibrary::runAutoIdentifySlice);
}

void VaultLibrary::tryAutoIdentifyGroup(const QString& groupKey, bool standaloneVideoOnly)
{
    if (m_importShowKeys.contains(groupKey)) return;
    if (groupKey.startsWith(QLatin1String("manga::")) && m_config
        && !m_config->isMangaSeriesApproved(groupKey))
        return;
    const auto rows = m_index->rowsForGroup(groupKey);
    if (standaloneVideoOnly) {
        if (rows.size() != 1)
            return;
        const auto& row = rows.first();
        if (row.kind != QLatin1String("video") || row.admissionVerdict != QLatin1String("Admitted")
            || !row.subfolder.isEmpty() || VaultKit::videoEpisodeContext(row.path, {row.path}).number.matched)
            return;
    }
    if (!rows.isEmpty() && (rows.first().identityType == QLatin1String("series")
        || rows.first().identityType == QLatin1String("mini"))) {
        requestTheatreCatalogue(rows.first().identityId);
        if (!m_scanning) queueEpisodeMatch(groupKey, rows.first().identityId);
    }
    if (!m_identifier->shouldAutoIdentify(rows))
        return;
    const auto match = m_identifier->matchGroup(groupKey);
    if (match.adopted && !(match.source == QLatin1String("EPUB") && rows.first().identityId == match.sourceId)) {
        if (m_identifier->applyGroup(groupKey, match)
            && (match.type == QLatin1String("series") || match.type == QLatin1String("mini"))) {
            requestTheatreCatalogue(match.sourceId);
            if (!m_scanning) queueEpisodeMatch(groupKey, match.sourceId);
        }
    } else if (match.candidateCount > 1)
        m_identifier->recordAmbiguous(groupKey, match.candidateCount);
}

void VaultLibrary::requestTheatreCatalogue(const QString& identity)
{
    static const QRegularExpression valid(QStringLiteral("^imdb:(tt[0-9]+)$"));
    const auto match = valid.match(identity);
    if (!match.hasMatch() || m_requestedCatalogues.contains(identity)
        || !isSignalConnected(QMetaMethod::fromSignal(&VaultLibrary::theatreCatalogueRequested))) return;
    m_requestedCatalogues.insert(identity);
    const QString imdb = match.captured(1);
    const auto saved = VaultStoreIo::load(m_episodeCacheDir, imdb + QStringLiteral(".json"));
    const auto cached = VaultKit::EpisodeCatalogue::fromVideos(imdb, saved.value(QStringLiteral("videos")).toArray().toVariantList());
    if (!cached.bySlot.isEmpty()) {
        installTheatreCatalogue(identity, cached);
        ++m_revision;
        emit changed();
    }
    emit theatreCatalogueRequested(imdb);
}

void VaultLibrary::installTheatreCatalogue(const QString& identity, VaultKit::EpisodeCatalogue catalogue)
{
    // A refreshed catalogue invalidates cached decisions. Explicit imports match in
    // bounded batches after the show is presented. Other callers resolve on demand.
    m_fileEpisodes.remove(identity);
    m_episodeMatches.removeIf([&identity](decltype(m_episodeMatches)::iterator match) {
        return match.value().identity == identity;
    });
    m_episodeCatalogues.insert(identity, std::move(catalogue));
}

QStringList VaultLibrary::episodeMatchPaths(const QString& group, const QString& identity, QString* title) const
{
    QStringList paths;
    if (!m_index || m_index->isPreparingPersonalPaths()) return paths;
    for (const auto& row : m_index->rowsForGroup(group)) {
        if (row.kind != QLatin1String("video") || row.identityId != identity || row.identitySuppressed
            || row.away || (m_config && m_config->isHidden(row.id)))
            continue;
        if (title && title->isEmpty()) *title = row.identityTitle;
        paths.append(row.path);
    }
    paths.sort();
    return paths;
}

void VaultLibrary::queueEpisodeMatch(const QString& group, const QString& identity)
{
    if (group.isEmpty() || !m_episodeCatalogues.contains(identity)) return;
    if (m_episodeMatchQueue.contains(group)) {
        m_episodeMatchQueue[group] = identity;
        return;
    }
    m_episodeMatchQueue.insert(group, identity);
    if (m_runningEpisodeMatch.isEmpty()) QTimer::singleShot(0, this, &VaultLibrary::runEpisodeMatch);
}

void VaultLibrary::runEpisodeMatch()
{
    if (!m_runningEpisodeMatch.isEmpty() || m_episodeMatchQueue.isEmpty()) return;
    auto next = m_importShows.isEmpty() ? m_episodeMatchQueue.end()
        : m_episodeMatchQueue.find(m_importShows.first().key);
    if (next == m_episodeMatchQueue.end()) next = m_episodeMatchQueue.begin();
    const auto group = next.key();
    const auto identity = next.value();
    m_episodeMatchQueue.erase(next);

    const auto catalogue = m_episodeCatalogues.value(identity);
    QString title;
    const auto paths = episodeMatchPaths(group, identity, &title);
    if (paths.isEmpty() || title.isEmpty() || catalogue.videos.isEmpty()) {
        if (m_episodeMatches.remove(group)) {
            ++m_episodeOnlyChanges;
            ++m_revision;
            emit changed();
        }
        QTimer::singleShot(0, this, &VaultLibrary::runEpisodeMatch);
        return;
    }

    QByteArray batchFacts;
    QDataStream stream(&batchFacts, QIODevice::WriteOnly);
    stream << identity << title << paths << catalogue.videos;
    const auto fingerprint = QCryptographicHash::hash(batchFacts, QCryptographicHash::Sha256);
    const auto previous = m_episodeMatches.constFind(group);
    if (previous != m_episodeMatches.cend() && previous->fingerprint == fingerprint) {
        QTimer::singleShot(0, this, &VaultLibrary::runEpisodeMatch);
        return;
    }

    m_runningEpisodeMatch = group;
    auto* watcher = new QFutureWatcher<EpisodeMatches>(this);
    connect(watcher, &QFutureWatcherBase::finished, this, [this, watcher, group, identity, paths, title,
                                                         videos = catalogue.videos, fingerprint] {
        const auto extra = watcher->result();
        watcher->deleteLater();
        m_runningEpisodeMatch.clear();
        QString currentTitle;
        const auto current = m_episodeCatalogues.constFind(identity);
        const auto currentPaths = episodeMatchPaths(group, identity, &currentTitle);
        if (current != m_episodeCatalogues.cend() && current->videos == videos
            && currentPaths == paths && currentTitle == title) {
            const auto previous = m_episodeMatches.constFind(group);
            const bool changedMatches = previous == m_episodeMatches.cend() ? !extra.isEmpty() : previous->extra != extra;
            m_episodeMatches.insert(group, {identity, fingerprint, extra});
            qInfo() << "Vault episode matcher:" << identity << paths.size() << "files," << extra.size() << "additional links";
            if (changedMatches) {
                ++m_episodeOnlyChanges;
                ++m_revision;
                emit changed();
            }
        } else if (!currentPaths.isEmpty() && !m_episodeMatchQueue.contains(group)) {
            // Keep a newer request if a group was corrected during this job.
            queueEpisodeMatch(group, identity);
        }
        QTimer::singleShot(0, this, &VaultLibrary::runEpisodeMatch);
    });
    watcher->setFuture(QtConcurrent::run(matchAdditionalEpisodes, identity.mid(5), title, paths, catalogue));
}

QVariantMap VaultLibrary::catalogueEpisode(const QString& identity, const QString& path, const QString& showTitle,
                                          const QString& groupKey) const
{
    const auto batch = m_episodeMatches.constFind(groupKey);
    if (batch != m_episodeMatches.cend() && batch->identity == identity) {
        const auto extra = batch->extra.constFind(path);
        if (extra != batch->extra.cend()) return *extra;
    }
    const auto files = m_fileEpisodes.constFind(identity);
    if (files != m_fileEpisodes.cend()) {
        const auto match = files->constFind(path);
        if (match != files->cend()) return *match;
    }
    // A later rescan can add another copy to an already identified show.
    const auto catalogue = m_episodeCatalogues.constFind(identity);
    return catalogue == m_episodeCatalogues.cend() ? QVariantMap{} : catalogue->matchFile(path, showTitle);
}

void VaultLibrary::receiveTheatreCatalogue(const QString& imdb, const QVariantList& videos)
{
    const QString identity = QStringLiteral("imdb:") + imdb;
    if (!m_requestedCatalogues.contains(identity)) return;
    auto catalogue = VaultKit::EpisodeCatalogue::fromVideos(imdb, videos);
    if (catalogue.bySlot.isEmpty()) {
        m_failedCatalogues.insert(identity);
        ++m_revision;
        emit changed();
        settleFolderScanCatalogue(identity);
        return;
    }
    m_failedCatalogues.remove(identity);
    const auto old = m_episodeCatalogues.constFind(identity);
    if (old != m_episodeCatalogues.cend() && old->videos == catalogue.videos) return;
    const auto compact = QJsonArray::fromVariantList(catalogue.videos);
    installTheatreCatalogue(identity, std::move(catalogue));
    VaultStoreIo::save(m_episodeCacheDir, imdb + QStringLiteral(".json"), {{QStringLiteral("videos"), compact}});
    if (m_index) {
        QSet<QString> groups;
        for (const auto& row : m_index->rowsForIdentity(identity)) {
            if (row.kind == QLatin1String("video") && !row.away
                && (!m_importShowKeys.contains(row.groupKey) || m_folderScanFinishedTitles.contains(row.groupKey)))
                groups.insert(row.groupKey);
        }
        for (const auto& group : groups) queueEpisodeMatch(group, identity);
    }
    ++m_revision;
    emit changed();
    settleFolderScanCatalogue(identity);
}

void VaultLibrary::fileFolderExtras()
{
    if (!m_index || !m_config) return;
    const auto videos = m_index->rowsForKind(QStringLiteral("video"));
    const QHash<QString, QString> parents = VaultIdentifier::physicalExtrasParents(videos);
    QHash<QString, QStringList> byParent;
    for (auto it = parents.cbegin(); it != parents.cend(); ++it)
        if (m_config->extrasParent(it.key()).isEmpty() && !m_config->extrasDeclined(it.key()) && !m_config->isHidden(it.key()))
            byParent[it.value()].append(it.key());
    bool filed = false;
    for (auto it = byParent.cbegin(); it != byParent.cend(); ++it)
        filed = m_config->setExtrasParent(it.value(), it.key()) || filed;
    for (const auto& row : videos)
        if (!VaultIdentifier::junkClipReason(row).isEmpty() && !parents.contains(row.id)
            && m_config->extrasParent(row.id).isEmpty() && !m_config->extrasDeclined(row.id)
            && !m_config->isHidden(row.id)) {
            m_config->setHidden(row.id, true);
            filed = true;
        }
    if (filed) {
        ++m_revision;
        emit changed();
    }
}

int VaultLibrary::itemCount() const
{
    return m_index ? m_index->itemCount() : 0;
}

int VaultLibrary::rootCount() const
{
    if (!m_config)
        return 0;
    int n = 0;
    const QVariantList roots = m_config->roots();
    for (const QVariant& r : roots) {
        const QVariantMap m = r.toMap();
        // A hidden root (the synthetic downloads root the user removed from the
        // strip) is suppressed — it must not count toward the chip count or
        // publish. isRootConfirmed already returns false for hidden roots.
        if (m.value(QStringLiteral("hidden")).toBool())
            continue;
        if (m.value(QStringLiteral("confirmed")).toBool() ||
            m.value(QStringLiteral("synthetic")).toBool())
            ++n;
    }
    return n;
}

void VaultLibrary::setImdbCatalog(ImdbCatalog* catalog)
{
    if (m_imdbCatalog == catalog) return;
    if (m_imdbCatalog) disconnect(m_imdbCatalog, nullptr, this, nullptr);
    m_imdbCatalog = catalog;
    if (catalog) {
        auto refresh = [this]() { ++m_revision; emit changed(); };
        connect(catalog, &ImdbCatalog::readyChanged, this, [this, catalog, refresh]() {
            refresh();
            // A first download can finish after the index/enrichment pass. Revisit
            // eligible groups through the same sliced pass used for index changes.
            if (catalog->available()) scheduleAutoIdentify();
        });
        connect(catalog, &ImdbCatalog::revisionChanged, this, refresh);
    }
    ++m_revision;
    emit changed();
}

QVariantList VaultLibrary::shelfKeys() const
{
    if (!m_index || m_index->isPreparingPersonalPaths()) return {};
    return m_index->shelfKeys();
}

QVariantMap VaultLibrary::shelfGroup(const QString& kind, const QString& key) const
{
    if (key.isEmpty() || !m_index || m_index->isPreparingPersonalPaths()) return {};
    return projectSeries(kind == QLatin1String("comic") ? QStringLiteral("manga") : kind, key).value(0).toMap();
}

QVariantList VaultLibrary::series(const QString& kind) const
{
    return projectSeries(kind, {});
}

QVariantList VaultLibrary::projectSeries(const QString& kind, const QString& onlyKey) const
{
    const bool deferComicArchives = m_scanner && m_scanner->defersComicArchives();
    const bool mangaView = kind == QLatin1String("manga");
    if (!m_index || (deferComicArchives && kind == QLatin1String("comic")))
        return {};
    const auto indexKind = mangaView ? QStringLiteral("comic") : kind;
    // groupsForKind → [{groupKey, subtreePath, groupTitle, kind, count}]. Normalize to the
    // shelf's series shape { key, title, kind, count, subtreePath } (key == groupKey).
    const QVariantList groups = m_index->groupsForShelf(indexKind, onlyKey);
    const auto kindRows = onlyKey.isEmpty() ? m_index->rowsForKind(indexKind) : m_index->rowsForGroup(onlyKey);
    const int configRevision = m_config ? m_config->revision() : -1;
    const bool countSupplemental = kind == QLatin1String("video")
        && (m_supplementalRevision != shelfRevision() || m_supplementalConfigRevision != configRevision);
    if (countSupplemental) {
        m_supplementalCounts.clear();
        // Extras can belong to groups other than the one currently being painted.
        if (m_config && !onlyKey.isEmpty()) {
            for (const auto& id : m_index->videoIds()) {
                const auto parent = m_config->extrasParent(id);
                if (!parent.isEmpty() && !m_config->isHidden(id)) ++m_supplementalCounts[parent];
            }
        }
    }
    QHash<QString, QList<VaultIndex::FileRow>> rowsByGroup;
    for (const auto& row : kindRows) {
        if (row.kind != indexKind) continue;
        if ((mangaView && !VaultScanner::mangaArchive(row.path, row.groupKey))
            || (deferComicArchives && VaultScanner::deferredComicArchive(row.path, row.kind, row.groupKey)))
            continue;
        rowsByGroup[row.groupKey].append(row);
        if (countSupplemental && onlyKey.isEmpty() && m_config && !m_config->isHidden(row.id)) {
            const auto parent = m_config->extrasParent(row.id);
            if (!parent.isEmpty()) ++m_supplementalCounts[parent];
        }
    }
    if (countSupplemental) {
        m_supplementalRevision = shelfRevision();
        m_supplementalConfigRevision = configRevision;
    }
    QVariantList out;
    out.reserve(groups.size());
    for (const QVariant& g : groups) {
        const QVariantMap m = g.toMap();
        const QString groupKey = m.value(QStringLiteral("groupKey")).toString();
        const QList<VaultIndex::FileRow> groupRows = rowsByGroup.value(groupKey);
        if ((mangaView || deferComicArchives) && groupRows.isEmpty()) continue;
        bool allHidden = !groupRows.isEmpty();
        if (m_config) {
            for (const VaultIndex::FileRow& row : groupRows) {
                if (!m_config->isHidden(row.id)) {
                    allHidden = false;
                    break;
                }
            }
        } else {
            allHidden = false;
        }
        if (allHidden && onlyKey.isEmpty())
            continue;
        // An explicitly filed extra stops being an unmatched title while its
        // parent still exists. Removing the parent makes orphaned files visible.
        if (m_config && !groupRows.isEmpty()
            && std::all_of(groupRows.cbegin(), groupRows.cend(), [this](const auto& row) {
                const auto parent = m_config->extrasParent(row.id);
                return !parent.isEmpty() && !m_index->rowsForIdentity(parent).isEmpty();
            }))
            continue;
        QVariantMap s;
        if (allHidden) s.insert(QStringLiteral("hidden"), true);
        s.insert(QStringLiteral("key"), groupKey);
        s.insert(QStringLiteral("localTitle"), m.value(QStringLiteral("groupTitle")));
        const QString identityTitle = m.value(QStringLiteral("identityTitle")).toString();
        s.insert(QStringLiteral("title"), identityTitle.isEmpty()
                 ? m.value(QStringLiteral("groupTitle")) : identityTitle);
        s.insert(QStringLiteral("kind"), m.value(QStringLiteral("kind")));
        if (mangaView)
            s.insert(QStringLiteral("mangaChapters"), true);
        s.insert(QStringLiteral("count"), groupRows.size());
        s.insert(QStringLiteral("awayCount"), std::count_if(groupRows.cbegin(), groupRows.cend(),
            [](const auto& row) { return row.away; }));
        s.insert(QStringLiteral("errorCount"), std::count_if(groupRows.cbegin(), groupRows.cend(),
            [](const auto& row) {
                return !row.errorState.isEmpty() || (row.kind == QLatin1String("video")
                    && !row.admissionVerdict.isEmpty() && row.admissionVerdict != QLatin1String("Admitted"));
            }));
        s.insert(QStringLiteral("subtreePath"), m.value(QStringLiteral("subtreePath")));
        if (kind == QLatin1String("audio"))
            s.insert(QStringLiteral("audiobook"),
                     std::any_of(groupRows.cbegin(), groupRows.cend(), VaultInterpretation::isAudiobook));
        if (kind == QLatin1String("video")) {
            const bool localSeries = std::any_of(groupRows.cbegin(), groupRows.cend(), hasLocalEpisodeLayout);
            const bool folderShow = !groupRows.isEmpty() && !groupKey.isEmpty()
                && normPath(VaultKit::seasonSeriesRoot(groupRows.first().path)) == normPath(groupKey);
            s.insert(QStringLiteral("localVideoSeries"), localSeries);
            s.insert(QStringLiteral("awaitingTheatreCatalogue"), folderShow
                && !m_episodeCatalogues.contains(groupRows.first().identityId));
        }
        // Cover projection through the resolver ladder (browse-artwork execution plan, Slice 3
        // part 2) — mirrors browseAt()'s Film-branch decoration exactly: walk the group's OWN
        // rows (already fetched above for the allHidden check, so no extra query) for a local ref
        // (video's adopted "file://" art or a comic/book archive cover) plus the winning row's
        // identity id/poster URL, same "first covered row wins" rule, then hand it to
        // VaultArtworkResolver instead of ever setting a remote identityCoverUrl straight onto the
        // tile (that STOPS here — see resolve()'s own rung order for why local now wins over a
        // remote poster, a deliberate change from this method's old identity-wins override).
        QString localRef, coverIdentityId, posterUrl, factKind, factPath;
        qint64 factSize = 0, factMtimeMs = 0;
        double factDurationSec = -1.0;
        for (const VaultIndex::FileRow& row : groupRows) {
            if (coverIdentityId.isEmpty() && !row.identityId.isEmpty() && !row.identitySuppressed) {
                coverIdentityId = row.identityId;
                posterUrl = row.identityCoverUrl;
            }
            // Manga shelf tiles represent the series. Chapter artwork is supplied by items().
            if (!mangaView && localRef.isEmpty()) {
                if (row.kind == QLatin1String("video") && !row.coverRef.isEmpty()) {
                    localRef = row.coverRef;
                } else if ((row.kind == QLatin1String("comic") || row.kind == QLatin1String("book"))
                           && !row.coverRef.isEmpty()) {
                    const QString coverProvider = row.kind == QLatin1String("book")
                        ? QStringLiteral("vaultbookcover") : QStringLiteral("comiccover");
                    localRef = QStringLiteral("image://") + coverProvider + QLatin1Char('/')
                             + Colosseum::buildComicCoverId(row.path, row.coverRef);
                }
            }
            if (factPath.isEmpty() && row.kind == QLatin1String("video")) {
                factKind = row.kind;
                factPath = row.path;
                factSize = row.size;
                factMtimeMs = row.mtimeMs;
                factDurationSec = row.durationSec;
            }
        }
        if (factKind.isEmpty() && !groupRows.isEmpty())
            factKind = groupRows.first().kind; // comic/book — the frame-grab rung no-ops for these
        QString coverUrl = localRef;
        if (m_artworkResolver && !allHidden) {
            VaultArtworkResolver::RowFacts facts;
            facts.rowKey = groupKey;
            facts.kind = factKind;
            facts.path = factPath;
            facts.localRef = localRef;
            facts.identityId = coverIdentityId;
            facts.posterUrl = posterUrl;
            facts.size = factSize;
            facts.mtimeMs = factMtimeMs;
            facts.durationSec = factDurationSec;
            facts.priority = m_shelfArtworkPriority.contains(groupKey);
            coverUrl = m_artworkResolver->resolve(facts);
        }
        s.insert(QStringLiteral("coverUrl"), coverUrl);
        s.insert(QStringLiteral("identityId"), m.value(QStringLiteral("identityId")));
        s.insert(QStringLiteral("identSource"), m.value(QStringLiteral("identitySource")));
        const QString identitySynopsis = m.value(QStringLiteral("identitySynopsis")).toString();
        const QString identitySource = m.value(QStringLiteral("identitySource")).toString();
        s.insert(QStringLiteral("synopsis"), identitySynopsis);
        s.insert(QStringLiteral("synopsisSource"),
                 identitySource == QLatin1String("IMDB") && !identitySynopsis.isEmpty()
                     ? QStringLiteral("Cinemeta") : identitySource);
        s.insert(QStringLiteral("identityWorld"), m.value(QStringLiteral("identityWorld")));
        s.insert(QStringLiteral("identityYear"), m.value(QStringLiteral("identityYear")));
        s.insert(QStringLiteral("identityTitle"), identityTitle);
        const QString identityId = m.value(QStringLiteral("identityId")).toString();
        QString identityType;
        for (const auto& row : groupRows) {
            if (row.identitySuppressed || row.identityId != identityId || row.identityTitle.isEmpty()) continue;
            if (row.identityType == QLatin1String("movie") || row.identityType == QLatin1String("series")
                || row.identityType == QLatin1String("mini")) { identityType = row.identityType; break; }
        }
        s.insert(QStringLiteral("identityType"), identityType);
        s.insert(QStringLiteral("supplementalCount"),
                 kind == QLatin1String("video") && !groupRows.isEmpty() && !groupRows.first().identitySuppressed
                     ? m_supplementalCounts.value(groupRows.first().identityId) : 0);
        static const QRegularExpression imdbId(QStringLiteral("^(?:imdb:)?(tt[0-9]+)$"));
        const auto imdbMatch = imdbId.match(identityId);
        if (kind == QLatin1String("video") && imdbMatch.hasMatch()) {
            const QString tt = imdbMatch.captured(1);
            if (identityType.isEmpty()) {
                const auto presentation = m_imdbCatalog ? m_imdbCatalog->titlePresentation(tt) : QVariantMap{};
                s.insert(QStringLiteral("identityType"), presentation.value(QStringLiteral("type")));
            }
            // Same public, ID-only artwork endpoints Theatre already uses.
            s.insert(QStringLiteral("backdropUrl"), videoBackdropUrl(tt));
            s.insert(QStringLiteral("logoUrl"), QStringLiteral("https://live.metahub.space/logo/medium/") + tt + QStringLiteral("/img"));
        }
        out.append(s);
    }
    return out;
}

bool VaultLibrary::attachExtrasToShow(const QString& groupKey, const QString& showGroupKey)
{
    if (!m_index || !m_config || groupKey.isEmpty() || groupKey == showGroupKey) return false;
    const auto source = m_index->rowsForGroup(groupKey);
    const auto target = m_index->rowsForGroup(showGroupKey);
    if (source.isEmpty() || target.isEmpty()) return false;
    const auto& parent = target.first();
    if (parent.kind != QLatin1String("video") || parent.identityId.isEmpty()
        || parent.identitySuppressed || parent.identityTitle.isEmpty()) return false;
    bool show = parent.identityType == QLatin1String("series") || parent.identityType == QLatin1String("mini");
    for (const auto& value : seasonFactsForShow(showGroupKey).value(QStringLiteral("seasons")).toList()) {
        const auto season = value.toMap();
        if (!season.value(QStringLiteral("key")).toString().isEmpty()
            && !season.value(QStringLiteral("supplemental")).toBool()) show = true;
    }
    if (!show && m_imdbCatalog) {
        QString tt = parent.identityId;
        if (tt.startsWith(QStringLiteral("imdb:"))) tt.remove(0, 5);
        const auto type = m_imdbCatalog->titlePresentation(tt).value(QStringLiteral("type")).toString();
        show = type == QLatin1String("series") || type == QLatin1String("mini");
    }
    if (!show) return false;
    QStringList ids;
    for (const auto& row : source) {
        if (row.kind != QLatin1String("video") || !row.identityId.isEmpty()
            || row.id.isEmpty() || row.identitySuppressed) return false;
        ids.append(row.id);
    }
    if (!m_config->setExtrasParent(ids, parent.identityId)) return false;
    ++m_revision; emit changed();
    return true;
}

QVariantList VaultLibrary::extrasForShow(const QString& showGroupKey) const
{
    QVariantList out;
    if (!m_index || !m_config) return out;
    const auto parents = m_index->rowsForGroup(showGroupKey);
    if (parents.isEmpty() || parents.first().identityId.isEmpty() || parents.first().identitySuppressed) return out;
    const auto identity = parents.first().identityId;
    for (const auto& row : m_index->rowsForKind(QStringLiteral("video"))) {
        if (m_config->extrasParent(row.id) != identity || m_config->isHidden(row.id)) continue;
        out.append(QVariantMap{{QStringLiteral("id"), row.id}, {QStringLiteral("path"), row.path},
            {QStringLiteral("title"), row.displayTitle}, {QStringLiteral("away"), row.away},
            {QStringLiteral("supplemental"), true}, {QStringLiteral("kind"), row.kind}});
    }
    return out;
}

bool VaultLibrary::detachExtras(const QString& fileId)
{
    if (!m_config || fileId.isEmpty() || m_config->extrasParent(fileId).isEmpty()) return false;
    // Detaching is a decision: record it so the automatic folder filing never re-files this file.
    if (!m_config->declineExtras({fileId})) return false;
    ++m_revision; emit changed();
    return true;
}

QVariantMap VaultLibrary::admissionById() const
{
    return m_index ? m_index->admissionById() : QVariantMap{};
}

QVariantList VaultLibrary::items(const QString& kind, const QString& seriesKey) const
{
    return projectItems(kind, seriesKey, false);
}

QVariantList VaultLibrary::shelfItems(const QString& kind, const QString& seriesKey) const
{
    return projectItems(kind, seriesKey, true);
}

QVariantList VaultLibrary::matchedMangaFiles(const QString& groupKey, const QString& identityId) const
{
    if (!m_index || !groupKey.startsWith(QLatin1String("manga::")) || !identityId.startsWith(QLatin1String("mal:")))
        return {};
    const bool volumes = groupKey.startsWith(VaultInterpretation::mangaVolumePrefix);
    QSet<QString> groups;
    for (const auto& row : m_index->rowsForIdentity(identityId)) {
        if (row.kind == QLatin1String("comic") && !row.identitySuppressed
            && row.groupKey.startsWith(QLatin1String("manga::"))
            && row.groupKey.startsWith(VaultInterpretation::mangaVolumePrefix) == volumes
            && (!m_config || !m_config->isHidden(row.id)))
            groups.insert(row.groupKey);
    }
    if (!groups.contains(groupKey)) return {};
    auto keys = groups.values();
    keys.sort();
    QVariantList files;
    for (const auto& key : keys) {
        const auto rows = shelfItems(QStringLiteral("comic"), key);
        const bool consistent = std::none_of(rows.cbegin(), rows.cend(), [&identityId](const auto& value) {
            const auto file = value.toMap();
            const auto identity = file.value(QStringLiteral("identityId")).toString();
            return !identity.isEmpty() && identity != identityId
                && !file.value(QStringLiteral("identitySuppressed")).toBool();
        });
        for (const auto& row : rows) {
            const auto file = row.toMap();
            if (file.value(QStringLiteral("identitySuppressed")).toBool()
                || (m_config && m_config->isHidden(file.value(QStringLiteral("id")).toString())))
                continue;
            const auto identity = file.value(QStringLiteral("identityId")).toString();
            // A rescan can add a chapter to a group that already has a settled
            // catalogue identity. File-level overrides still take precedence.
            if (identity == identityId || (consistent && identity.isEmpty() && !volumes
                && file.value(QStringLiteral("format")).toString() == VaultInterpretation::chapterFolderFormat))
                files.append(row);
        }
    }
    return files;
}

static bool biblioFileAvailable(const VaultIndex::FileRow& row)
{
    if (row.away || row.errorState == QLatin1String("rejected"))
        return false;
    const QFileInfo file(row.path);
    return file.isFile() && file.isReadable() && file.size() == row.size;
}

static bool currentVaultMusicFile(const VaultIndex::FileRow& row, const QString& groupKey)
{
    if (row.id.isEmpty() || row.groupKey != groupKey || row.kind != QLatin1String("audio")
        || row.away || !row.errorState.isEmpty() || row.identitySuppressed
        || VaultInterpretation::isAudiobook(row))
        return false;
    const QFileInfo file(row.path);
    return file.isFile() && file.isReadable() && file.size() == row.size
        && file.lastModified().toMSecsSinceEpoch() == row.mtimeMs;
}

QString VaultLibrary::availableMusicPath(const QString& groupKey, const QString& fileId) const
{
    if (!m_index || m_index->isPreparingPersonalPaths() || !groupKey.startsWith(QLatin1String("audio::"))
        || fileId.isEmpty() || (m_config && m_config->isHidden(fileId)))
        return {};
    const auto row = m_index->rowForId(fileId);
    return currentVaultMusicFile(row, groupKey) ? row.path : QString();
}

QVariantList VaultLibrary::musicAlbumEvidence(const QString& groupKey) const
{
    if (!m_index || m_index->isPreparingPersonalPaths() || !groupKey.startsWith(QLatin1String("audio::")))
        return {};
    // Vault's numbered audio sort key is produced only when the position is usable.
    static const QRegularExpression numberedTrack(QStringLiteral(R"(^0/(\d{9})\.0{9}/(\d{9})\.0{9}/)"));
    QVariantList tracks;
    for (const auto& row : m_index->rowsForGroup(groupKey)) {
        const auto slot = numberedTrack.match(row.sortKey);
        if (!slot.hasMatch() || row.embeddedTitle.isEmpty() || row.durationSec <= 0.0
            || (m_config && m_config->isHidden(row.id)) || !currentVaultMusicFile(row, groupKey))
            continue;
        tracks.append(QVariantMap{{QStringLiteral("id"), row.id}, {QStringLiteral("title"), row.embeddedTitle},
            {QStringLiteral("seconds"), row.durationSec}, {QStringLiteral("disc"), slot.captured(1).toInt()},
            {QStringLiteral("number"), slot.captured(2).toInt()}});
    }
    return tracks;
}

QVariantList VaultLibrary::ebookCopies(const QString& identityId, const QString& selectedFileId) const
{
    if (!m_index || m_index->isPreparingPersonalPaths() || (identityId.isEmpty() && selectedFileId.isEmpty()))
        return {};
    QString canonical = identityId;
    if (!canonical.isEmpty() && !canonical.startsWith(QLatin1String("biblio:"))
        && !canonical.startsWith(QLatin1String("epub:")))
        canonical.prepend(QLatin1String("biblio:"));
    QList<VaultIndex::FileRow> rows;
    if (!selectedFileId.isEmpty()) {
        const auto selected = m_index->rowForId(selectedFileId);
        if (selected.id.isEmpty() || selected.kind != QLatin1String("book")
            || (!canonical.isEmpty() && (selected.identitySuppressed || selected.identityId != canonical)))
            return {};
        if (canonical.isEmpty())
            rows.append(selected);
    }
    if (!canonical.isEmpty())
        rows = m_index->rowsForIdentity(canonical);

    QVariantList copies;
    for (const auto& row : rows) {
        if (row.kind != QLatin1String("book") || (m_config && m_config->isHidden(row.id)))
            continue;
        const QFileInfo file(row.path);
        const auto format = file.suffix().toLower();
#ifdef Q_OS_ANDROID
        const bool supported = format == QLatin1String("epub");
#else
        const bool supported = format != QLatin1String("djvu");
#endif
        const QVariantMap entry{
            {QStringLiteral("id"), row.id}, {QStringLiteral("path"), row.path},
            {QStringLiteral("folder"), file.absolutePath()}, {QStringLiteral("name"), file.fileName()},
            {QStringLiteral("supported"), supported},
            {QStringLiteral("available"), supported && biblioFileAvailable(row)}
        };
        if (row.id == selectedFileId)
            copies.prepend(entry);
        else
            copies.append(entry);
    }
    return copies;
}

QVariantMap VaultLibrary::audiobookCopy(const QString& fileId) const
{
    if (fileId.isEmpty() || !m_index || m_index->isPreparingPersonalPaths())
        return {};
    const auto selected = m_index->rowForId(fileId);
    if (!VaultInterpretation::isAudiobook(selected) || (m_config && m_config->isHidden(fileId)))
        return {};

    const QFileInfo file(selected.path);
    // Shelf, local copy and the native player consume the same indexed membership and order.
    const auto tracks = m_index->rowsForGroup(selected.groupKey);
    if (tracks.isEmpty())
        return {};
    QStringList files;
    bool available = true;
    for (const auto& track : tracks) {
        if (track.kind != QLatin1String("audio") || (m_config && m_config->isHidden(track.id))
            || !biblioFileAvailable(track))
            available = false;
        files.append(track.path);
    }
    return {
        {QStringLiteral("fileId"), selected.id},
        {QStringLiteral("recordingKey"), QStringLiteral("vault-audiobook:") + tracks.first().id},
        {QStringLiteral("title"), !selected.identitySuppressed && !selected.identityTitle.isEmpty()
             ? selected.identityTitle : selected.groupTitle},
        {QStringLiteral("author"), selected.author},
        {QStringLiteral("folder"), selected.subtreePath == selected.path ? file.absolutePath() : selected.subtreePath},
        {QStringLiteral("name"), tracks.size() == 1 ? file.fileName() : QString()},
        {QStringLiteral("fileCount"), tracks.size()}, {QStringLiteral("files"), files},
        {QStringLiteral("workEvidence"), VaultInterpretation::audiobookWorkEvidence(tracks.first())},
        {QStringLiteral("available"), available}
    };
}

QVariantList VaultLibrary::audiobookCopiesForTitle(const QString& title) const
{
    QVariantList copies;
    if (!m_index || m_index->isPreparingPersonalPaths() || title.trimmed().isEmpty()) return copies;
    const QString titleKey = VaultKit::normalizedTitle(title);
    if (titleKey.isEmpty()) return copies;
    QSet<QString> seen;
    const auto rows = m_index->rowsForKind(QStringLiteral("audio"));
    for (const auto& row : rows) {
        if (seen.contains(row.groupKey) || !VaultInterpretation::isAudiobook(row)
            || (m_config && m_config->isHidden(row.id)))
            continue;
        seen.insert(row.groupKey);
        const auto evidence = VaultInterpretation::audiobookWorkEvidence(row);
        if (evidence.value(QStringLiteral("suppressed")).toBool()) continue;
        const auto localTitle = evidence.value(QStringLiteral("title")).toString();
        if (VaultKit::normalizedTitle(localTitle) != titleKey) continue;
        const auto copy = audiobookCopy(row.id);
        if (!copy.isEmpty()) copies.append(copy);
    }
    return copies;
}

QVariantList VaultLibrary::projectItems(const QString& kind, const QString& seriesKey, bool shelf) const
{
    if (!m_index)
        return {};
    // Decorate each row with a ready-to-bind per-file cover URL, now through the SAME resolver
    // ladder browseAt()/series() use (browse-artwork execution plan, Slice 3 part 2): the row's
    // own local ref (a comic/book archive cover, or a video group's adopted "file://" art) wins;
    // failing that, the resolver's canonical-poster/frame-grab rungs. A remote identityCoverUrl is
    // only ever the resolver's `posterUrl` INPUT now — it never lands in coverUrl directly (that
    // override is what this method STOPS doing here, mirroring the browseAt() fix).
    QVariantList rows = m_index->filesForGroup(kind, seriesKey);
    if (rows.isEmpty() && m_index->rowsForGroup(seriesKey).isEmpty()) {
        // Legacy physical browse keys are distinct from logical group keys. Never fall
        // through just because an existing group belongs to a different medium.
        for (const auto& value : m_index->filesInSubtree(seriesKey))
            if (value.toMap().value(QStringLiteral("kind")).toString() == kind)
                rows.append(value);
    }
    if (m_scanner && m_scanner->defersComicArchives()) {
        rows.removeIf([&seriesKey](const QVariant& value) {
            const auto file = value.toMap();
            return VaultScanner::deferredComicArchive(file.value(QStringLiteral("path")).toString(),
                                              file.value(QStringLiteral("kind")).toString(), seriesKey);
        });
    }
    for (QVariant& v : rows) {
        QVariantMap m = v.toMap();
        const QString coverRef = m.value(QStringLiteral("coverRef")).toString();
        const QString path = m.value(QStringLiteral("path")).toString();
        const QString rowKind = m.value(QStringLiteral("kind")).toString();
        const QString provider = rowKind == QLatin1String("book")
            ? QStringLiteral("vaultbookcover") : QStringLiteral("comiccover");
        QString localRef =
            (!coverRef.isEmpty() && !path.isEmpty()
             && (rowKind == QLatin1String("comic") || rowKind == QLatin1String("book")))
                ? QStringLiteral("image://") + provider + QLatin1Char('/')
                      + Colosseum::buildComicCoverId(path, coverRef)
                : QString();
        // A video row's coverRef (when VaultEnricher local-artwork adoption has populated it) is
        // ALREADY a namespaced "file://" ref, ready to use as-is — never re-derived here.
        if (localRef.isEmpty() && rowKind == QLatin1String("video") && !coverRef.isEmpty())
            localRef = coverRef;
        const QString identityCover = m.value(QStringLiteral("identityCoverUrl")).toString();
        const QString identityId = m.value(QStringLiteral("identityId")).toString();
        QString resolvedCover = localRef;
        if (m_artworkResolver && !shelf) {
            VaultArtworkResolver::RowFacts facts;
            facts.rowKey = m.value(QStringLiteral("id")).toString();
            facts.kind = rowKind;
            facts.path = path;
            facts.localRef = localRef;
            facts.identityId = identityId;
            facts.posterUrl = identityCover;
            facts.size = m.value(QStringLiteral("size")).toLongLong();
            facts.mtimeMs = m.value(QStringLiteral("mtimeMs")).toLongLong();
            facts.durationSec = m.value(QStringLiteral("durationSec")).toDouble();
            resolvedCover = m_artworkResolver->resolve(facts);
        }
        m.insert(QStringLiteral("coverUrl"), resolvedCover);
        if (shelf && rowKind == QLatin1String("video")) {
            const QString topFolder = m.value(QStringLiteral("subfolder")).toString().section(QLatin1Char('/'), 0, 0);
            m.insert(QStringLiteral("extra"), VaultKit::isExtrasDirName(topFolder));
            m.insert(QStringLiteral("seriesKey"), seriesKey);
        }
        if (rowKind == QLatin1String("comic")) {
            if (seriesKey.startsWith(VaultInterpretation::mangaVolumePrefix)) {
                m.insert(QStringLiteral("volumeNumber"), VaultInterpretation::mangaVolumeArchive(path).number);
            } else if (m.value(QStringLiteral("format")).toString() == VaultInterpretation::chapterFolderFormat) {
                const auto chapter = VaultInterpretation::mangaChapterFolder(path);
                m.insert(QStringLiteral("chapterNumber"), chapter.chapter);
                m.insert(QStringLiteral("chapterEnd"), chapter.chapterEnd);
            } else {
                const auto units = VaultInterpretation::readingUnits(path);
                m.insert(QStringLiteral("comicIssue"), !units.issue.isEmpty());
                m.insert(QStringLiteral("comicSpecial"), units.special);
                m.insert(QStringLiteral("chapterNumber"),
                         units.inferredIssue && seriesKey.startsWith(QLatin1String("manga::")) ? units.issue : units.chapter);
                m.insert(QStringLiteral("chapterEnd"), units.chapterEnd);
            }
        }
        const QString identityTitle = m.value(QStringLiteral("identityTitle")).toString();
        if (kind == QLatin1String("book") && m_bookIdentityDisplay && !identityId.isEmpty()) {
            const auto display = m_bookIdentityDisplay(identityId, identityTitle);
            if (!display.isEmpty()) m.insert(QStringLiteral("author"), display.value(QStringLiteral("author")));
        }
        m.insert(QStringLiteral("title"), identityTitle.isEmpty()
                 ? m.value(QStringLiteral("displayTitle")) : identityTitle);
        m.insert(QStringLiteral("identSource"), m.value(QStringLiteral("identitySource")));
        const QString identitySynopsis = m.value(QStringLiteral("identitySynopsis")).toString();
        const QString embeddedSynopsis = m.value(QStringLiteral("synopsis")).toString();
        m.insert(QStringLiteral("synopsis"), identitySynopsis.isEmpty() ? embeddedSynopsis : identitySynopsis);
        const QString identitySource = m.value(QStringLiteral("identitySource")).toString();
        m.insert(QStringLiteral("synopsisSource"), identitySynopsis.isEmpty()
                 ? m.value(QStringLiteral("metadataSource"))
                 : (identitySource == QLatin1String("IMDB")
                        ? QStringLiteral("Cinemeta") : identitySource));
        m.insert(QStringLiteral("identityId"), m.value(QStringLiteral("identityId")));
        m.insert(QStringLiteral("identityWorld"), m.value(QStringLiteral("identityWorld")));
        v = m;
    }
    return rows;
}

QVariantList VaultLibrary::hiddenSeries() const
{
    QVariantList out;
    if (!m_index || !m_config)
        return out;
    const bool deferComicArchives = m_scanner && m_scanner->defersComicArchives();
    for (const QString& kind : {QStringLiteral("comic"), QStringLiteral("book"), QStringLiteral("video"), QStringLiteral("audio")}) {
        const QVariantList groups = m_index->groupsForKind(kind);
        QHash<QString, QList<VaultIndex::FileRow>> rowsByGroup;
        for (const auto& row : m_index->rowsForKind(kind)) {
            if (deferComicArchives && VaultScanner::deferredComicArchive(row.path, row.kind, row.groupKey))
                continue;
            rowsByGroup[row.groupKey].append(row);
        }
        for (const QVariant& value : groups) {
            const QVariantMap group = value.toMap();
            const QString key = group.value(QStringLiteral("groupKey")).toString();
            const QList<VaultIndex::FileRow> rows = rowsByGroup.value(key);
            if (rows.isEmpty())
                continue;
            bool allHidden = true;
            for (const VaultIndex::FileRow& row : rows) {
                if (!m_config->isHidden(row.id)) {
                    allHidden = false;
                    break;
                }
            }
            if (!allHidden)
                continue;
            QVariantMap s;
            s.insert(QStringLiteral("key"), key);
            const QString identityTitle = group.value(QStringLiteral("identityTitle")).toString();
            s.insert(QStringLiteral("title"), identityTitle.isEmpty()
                     ? group.value(QStringLiteral("groupTitle")) : identityTitle);
            s.insert(QStringLiteral("kind"), kind);
            if (kind == QLatin1String("comic") && deferComicArchives)
                s.insert(QStringLiteral("mangaChapters"), true);
            s.insert(QStringLiteral("count"), rows.size());
            s.insert(QStringLiteral("awayCount"), group.value(QStringLiteral("awayCount")));
            s.insert(QStringLiteral("errorCount"), group.value(QStringLiteral("errorCount")));
            s.insert(QStringLiteral("subtreePath"), group.value(QStringLiteral("subtreePath")));
            s.insert(QStringLiteral("identityId"), group.value(QStringLiteral("identityId")));
            s.insert(QStringLiteral("identSource"), group.value(QStringLiteral("identitySource")));
            const QString identitySynopsis = group.value(QStringLiteral("identitySynopsis")).toString();
            const QString identitySource = group.value(QStringLiteral("identitySource")).toString();
            s.insert(QStringLiteral("synopsis"), identitySynopsis);
            s.insert(QStringLiteral("synopsisSource"),
                     identitySource == QLatin1String("IMDB") && !identitySynopsis.isEmpty()
                         ? QStringLiteral("Cinemeta") : identitySource);
            s.insert(QStringLiteral("identityWorld"), group.value(QStringLiteral("identityWorld")));
            const QString coverPath = group.value(QStringLiteral("coverPath")).toString();
            const QString coverEntry = group.value(QStringLiteral("coverEntry")).toString();
            const QString provider = kind == QLatin1String("book")
                ? QStringLiteral("vaultbookcover") : QStringLiteral("comiccover");
            s.insert(QStringLiteral("coverUrl"),
                     (!coverPath.isEmpty() && !coverEntry.isEmpty())
                         ? QStringLiteral("image://") + provider + QLatin1Char('/')
                               + Colosseum::buildComicCoverId(coverPath, coverEntry)
                         : group.value(QStringLiteral("identityCoverUrl")));
            s.insert(QStringLiteral("hidden"), true);
            out.append(s);
        }
    }
    return out;
}

QVariantList VaultLibrary::browseAt(const QString& rootOrPath, const QString& sort,
                                    const QVariantMap& filter) const
{
    QVariantList out;
    if (m_index && m_index->isPreparingPersonalPaths())
        return out;
    const QVariantList roots = m_config ? m_config->roots() : QVariantList();
    if (VaultLocation::isContentUri(rootOrPath))
        return VaultBrowseAway::indexedBrowseAt(m_index, roots, rootOrPath, sort, filter);

    const QStringList scanIgnore = m_config ? m_config->scanIgnore() : QStringList();
    QList<VaultKit::BrowseNode> nodes;
    if (m_index && m_config && m_config->isSyntheticRoot(rootOrPath)) {
        QMap<QString, VaultKit::BrowseNode> groups;
        for (const auto& row : m_index->rowsForRoot(rootOrPath)) {
            if (!QFileInfo::exists(row.path) || m_config->isHidden(row.id)) continue;
            auto& node = groups[row.groupKey];
            node.key = row.groupKey;
            node.path = row.subtreePath;
            node.displayTitle = row.groupTitle;
            node.nodeType = row.kind == QLatin1String("video")
                    && row.groupKey.contains(QLatin1String("::show::"))
                ? VaultKit::BrowseNodeType::Show : VaultKit::BrowseNodeType::Film;
            ++node.mediaCount;
        }
        nodes = groups.values();
    } else {
        nodes = VaultKit::planBrowseLevel(rootOrPath, scanIgnore, nullptr,
                                           m_index ? m_index->personalPaths() : VaultLocation::PersonalPaths{});
    }
    // Logical keys come from the index; filesystem browsing continues to use physical paths.
    QHash<QString, QString> comicGroupsByPath;
    if (m_index) {
        for (const auto& value : m_index->groupsForKind(QStringLiteral("comic"))) {
            const auto group = value.toMap();
            comicGroupsByPath.insert(normPath(group.value(QStringLiteral("subtreePath")).toString()),
                                     group.value(QStringLiteral("groupKey")).toString());
        }
    }
    auto groupRowsForNode = [this, &comicGroupsByPath](const VaultKit::BrowseNode& node, QString& key) {
        QList<VaultIndex::FileRow> rows;
        if (!m_index) return rows;
        rows = m_index->rowsForGroup(node.key);
        if (rows.isEmpty() && node.key == node.path && normPath(node.path) != node.path) {
            rows = m_index->rowsForGroup(normPath(node.path));
            if (!rows.isEmpty()) key = rows.first().groupKey;
        }
        if (rows.isEmpty() && node.path != node.key)
            rows = m_index->rowsForGroup(node.path);
        if (rows.isEmpty()) {
            const auto logicalKey = comicGroupsByPath.value(normPath(node.path));
            if (!logicalKey.isEmpty()) {
                rows = m_index->rowsForGroup(logicalKey);
                if (!rows.isEmpty()) key = logicalKey;
            }
        }
        return rows;
    };
    const bool levelRootAway = VaultBrowseAway::ownerRootAway(m_index, roots, rootOrPath);
    if (nodes.isEmpty() && levelRootAway) {
        // The drive that holds this level is gone: VaultKit::planBrowseLevel cannot walk a
        // vanished directory (it bails at `QDir::exists()`), so there is nothing here for the
        // loop below to decorate. Without this fallback the design's own contract ("tiles hold
        // position, marked away — nothing disappears", §4.7) would be false the moment a level's
        // OWN root goes away: the grid would read as empty instead of away. Serve the durable
        // index's memory of this level instead.
        return VaultBrowseAway::offlineBrowseAt(m_index, roots, rootOrPath);
    }
    // Vault ux uplift S12 — the per-node numeric sort keys, gathered only when a non-natural
    // ordering asked for them (the default path pays nothing). Index i parallels out[i]. The
    // title key is computed post-loop from the finished rows so it always sorts by the title
    // the tile actually displays.
    const bool wantTitle = sort == QLatin1String("title");
    const bool wantNewest = sort == QLatin1String("newest");
    const bool wantSize = sort == QLatin1String("size");
    const bool wantFacts = wantTitle || wantNewest || wantSize;
    struct NodeFacts { qint64 newestMs = 0; qint64 sizeBytes = 0; };
    std::vector<NodeFacts> facts;
    if (wantFacts)
        facts.resize(nodes.size());
    // newest/size over a row list the branch already fetched (Film group rows, an Episode/
    // Clip's own exact-path row, a group container's own rows).
    auto accumulate = [&facts](qsizetype idx, const QList<VaultIndex::FileRow>& rows) {
        if (idx < 0 || idx >= static_cast<qsizetype>(facts.size()))
            return;
        for (const VaultIndex::FileRow& row : rows) {
            facts[size_t(idx)].newestMs = qMax(facts[size_t(idx)].newestMs, row.mtimeMs);
            facts[size_t(idx)].sizeBytes += row.size;
        }
    };
    auto subtreeFallback = [this, &facts](qsizetype idx, const QString& path) {
        if (idx < 0 || idx >= static_cast<qsizetype>(facts.size()) || !m_index)
            return;
        qint64 newestMs = 0, sizeBytes = 0;
        if (m_index->subtreeFacts(path, &newestMs, &sizeBytes)) {
            facts[size_t(idx)].newestMs = qMax(facts[size_t(idx)].newestMs, newestMs);
            facts[size_t(idx)].sizeBytes += sizeBytes;
        }
    };
    out.reserve(nodes.size());
    for (qsizetype nodeIdx = 0; nodeIdx < nodes.size(); ++nodeIdx) {
        const VaultKit::BrowseNode& n = nodes.at(nodeIdx);
        QVariantMap m;
        m.insert(QStringLiteral("key"), n.key);
        m.insert(QStringLiteral("nodeType"), VaultKit::browseNodeTypeName(n.nodeType));
        m.insert(QStringLiteral("displayTitle"), n.displayTitle);
        m.insert(QStringLiteral("physicalFact"), n.physicalFact);
        m.insert(QStringLiteral("path"), n.path);
        // A row's coverRef is a ready-to-bind cover URL for the tile — VaultPosterCard/
        // VaultWideCard bind it as `source: coverRef` directly. Every branch below (Film AND
        // Folder/Show/Season containers) walks VaultArtworkResolver::resolve() to fill this in
        // (browse-artwork execution plan, Slice 3 part 2) — default empty here is only the
        // starting point a resolver miss (or an Episode/Clip node, untouched by this slice) keeps.
        m.insert(QStringLiteral("coverRef"), QString());
        QVariantMap counts;
        counts.insert(QStringLiteral("items"), n.mediaCount);
        m.insert(QStringLiteral("counts"), counts);

        // Decoration uses the indexed logical group, which may differ from the physical path.
        // Deeper per-episode state and durable ambiguity are Slices 2/6's business; this slice
        // gives every other node an honest "resolving" default rather than inventing one.
        QString state = QStringLiteral("resolving");
        // The group's stored kind, carried through to QML so the identify gesture can pick the
        // right catalogue (see dominantRowKind above). Filled per node type from the index rows
        // each branch already fetches; a node with nothing indexed under it keeps "".
        QString kind;
        // Slice 6: away is a ROOT-WIDE fact (markRootAway() flips every row under one root in one
        // statement), so every node this call returns starts from the SAME verdict — whichever
        // confirmed root owns `rootOrPath`. Only a Film node overrides this with its own group's
        // precise per-row check below (kept — it is more exact when it has rows to check).
        bool away = levelRootAway;
        if (n.nodeType == VaultKit::BrowseNodeType::Clip) {
            // The kind classifier's own verdict, not an identity lookup (locked design: local-
            // only is certain-and-yours, never "not identified yet").
            state = QStringLiteral("localOnly");
            // Browse-artwork execution plan, Slice 3 part 2: a Clip is real footage (locked
            // design gives it a genuine frame from the file, e.g. Hemanth's own Cricket clips —
            // never a typographic-only face just because it isn't catalogue-identifiable). n.key
            // == n.path == the file itself for a Clip node (VaultKit's loose-video leaf grammar),
            // so the leaf's own exact-path row is what carries its stored kind.
            const QList<VaultIndex::FileRow> leafRows = (m_index && !n.path.isEmpty())
                ? m_index->rowsForPath(n.path) : QList<VaultIndex::FileRow>();
            kind = dominantRowKind(leafRows);
            insertLeafJoinId(m, leafRows);
            accumulate(nodeIdx, leafRows);
            const QString resolved = resolveVideoLeafCoverRef(leafRows, m_artworkResolver, n.key);
            if (!resolved.isEmpty())
                m.insert(QStringLiteral("coverRef"), resolved);
        } else if (n.nodeType == VaultKit::BrowseNodeType::Episode) {
            // Slice 5 fix: title is structurally known from the filesystem walk + grammar parse
            // itself — see the Folder/Show/Season comment below for why "identified" is correct.
            state = QStringLiteral("identified");
            // Browse-artwork execution plan, Slice 3 part 2: an Episode gets the same real
            // frame-grab/poster treatment as a Clip (locked design's 16:9 still) — same lookup,
            // same reasoning, n.key == n.path == the file for an Episode node too, and the same
            // exact-path row answers its stored kind.
            const QList<VaultIndex::FileRow> leafRows = (m_index && !n.path.isEmpty())
                ? m_index->rowsForPath(n.path) : QList<VaultIndex::FileRow>();
            kind = dominantRowKind(leafRows);
            insertLeafJoinId(m, leafRows);
            accumulate(nodeIdx, leafRows);
            const QString resolved = resolveVideoLeafCoverRef(leafRows, m_artworkResolver, n.key);
            if (!resolved.isEmpty())
                m.insert(QStringLiteral("coverRef"), resolved);
        } else if (n.nodeType == VaultKit::BrowseNodeType::Folder
                   || n.nodeType == VaultKit::BrowseNodeType::Show
                   || n.nodeType == VaultKit::BrowseNodeType::Season) {
            // Slice 5 fix: a folder/show/season's title is always structurally known from the
            // filesystem walk + grammar parse itself — there is no per-catalogue identification
            // pending the way a Film's canonical match is. Slice 1 deliberately left these at the
            // "resolving" default ("an honest default rather than inventing one" — its own
            // comment); Slice 5 found this blocks the browse grid's core interaction:
            // VaultPosterCard/VaultWideCard only mount their open MouseArea in the "settled" face
            // (faceState flips off "resolving"), so a container node could never be drilled into
            // or played by a real click. Away nuance is Slice 6's explicit business, not invented
            // here.
            state = QStringLiteral("identified");
            // A container that resolves to an indexed group
            // answers its own kind from the rows it holds. A pure ancestor folder — one whose
            // children are groups, not files — has no rows of its own here and honestly keeps ""
            // rather than inventing one from a child; identify is unreachable on a container tile
            // anyway (both cards only emit identifyRequested from the "uncertain" mark, and only a
            // Film node ever reaches that state), so "" costs the identify flow nothing. Fetched
            // once, above the resolver guard, because the artwork lookup below reads the SAME rows.
            QString groupKey = n.key;
            const auto containerRows = groupRowsForNode(n, groupKey);
            m.insert(QStringLiteral("key"), groupKey);
            kind = dominantRowKind(containerRows);
            // S12: a group container's own rows carry its newest/size; a pure ancestor
            // folder (no rows of its own) takes the subtree-prefix aggregate instead —
            // filesInSubtree is exact-match, hence VaultIndex::subtreeFacts.
            accumulate(nodeIdx, containerRows);
            subtreeFallback(nodeIdx, n.path);
            // Browse-artwork execution plan (2026-08-14 fix): a container that IS a group — a
            // top-level show folder whose node path equals the group key — carries the show's
            // canonical identity on its own file rows (The Wire's episodes all carry
            // imdb:tt0306414 + its poster URL). Look that up and hand it to resolve()'s
            // canonical-poster rung, so an identified SHOW shows its Cinemeta poster, not only a
            // movie Film node did. A container that is not a single identified show — an
            // unidentified show, or a mixed folder — finds no winning identity and stays
            // typographic, which is correct. (A Season node inheriting its parent show's poster
            // when the season is not itself a group is a later refinement, tracked separately.)
            if (m_artworkResolver) {
                VaultArtworkResolver::RowFacts rowFacts;
                rowFacts.rowKey = groupKey;
                rowFacts.kind = VaultKit::browseNodeTypeName(n.nodeType);
                rowFacts.path = n.path;
                for (const VaultIndex::FileRow& row : containerRows) {
                    if (!row.identityId.isEmpty() && !row.identitySuppressed
                        && !row.identityCoverUrl.isEmpty()) {
                        rowFacts.identityId = row.identityId;
                        rowFacts.posterUrl = row.identityCoverUrl;
                        break;
                    }
                }
                const QString resolved = m_artworkResolver->resolve(rowFacts);
                if (!resolved.isEmpty())
                    m.insert(QStringLiteral("coverRef"), resolved);
            }
        } else if (n.nodeType == VaultKit::BrowseNodeType::Film && m_index) {
            QString groupKey = n.key;
            const auto rows = groupRowsForNode(n, groupKey);
            m.insert(QStringLiteral("key"), groupKey);
            accumulate(nodeIdx, rows); // S12: the group's own rows carry its newest/size
            if (!rows.isEmpty()) {
                // The one branch that matters most for identify routing: a Film node is the ONLY
                // node type that ever reaches state "uncertain"/"resolving", i.e. the only tile
                // whose Identify affordance is reachable at all. Its group's rows carry the kind
                // the identify dialog needs to choose IMDb over the comic/manga catalogues.
                kind = dominantRowKind(rows);
                bool anyAway = false;
                bool identified = false;
                bool ambiguous = false;
                // Browse-artwork execution plan, Slice 3 part 2: `localRef` replaces the old
                // `coverRef` local — it NEVER carries a remote identityCoverUrl now (that STOPS;
                // a remote poster is only ever resolve()'s `posterUrl` INPUT below, never handed
                // straight to the tile). `coverIdentityId`/`posterUrl` capture the group's winning
                // identity the same "first covered row wins" pass already walks; `factPath`/
                // `factSize`/`factMtimeMs`/`factDurationSec` are the representative VIDEO file's
                // own facts for the resolver's frame-grab rung (VaultScanner's "one video file,
                // one group" convention means this is typically the group's only row).
                QString localRef, coverIdentityId, posterUrl, factKind, factPath;
                qint64 factSize = 0, factMtimeMs = 0;
                double factDurationSec = -1.0;
                for (const VaultIndex::FileRow& row : rows) {
                    if (row.away)
                        anyAway = true;
                    if (!row.identityId.isEmpty() && !row.identitySuppressed) {
                        identified = true;
                        if (coverIdentityId.isEmpty()) {
                            coverIdentityId = row.identityId;
                            posterUrl = row.identityCoverUrl;
                        }
                    }
                    if (row.identityState == QLatin1String("ambiguous"))
                        ambiguous = true;
                    // First covered row wins the group tile's LOCAL ref. Mirrors items()/series()
                    // so the browse grid and the folder view agree on a group's cover.
                    if (localRef.isEmpty()) {
                        if (row.kind == QLatin1String("video") && !row.coverRef.isEmpty()) {
                            localRef = row.coverRef;
                        } else if ((row.kind == QLatin1String("comic")
                                    || row.kind == QLatin1String("book"))
                                   && !row.coverRef.isEmpty()) {
                            const QString provider = row.kind == QLatin1String("book")
                                ? QStringLiteral("vaultbookcover")
                                : QStringLiteral("comiccover");
                            localRef = QStringLiteral("image://") + provider + QLatin1Char('/')
                                     + Colosseum::buildComicCoverId(row.path, row.coverRef);
                        }
                    }
                    if (factPath.isEmpty() && row.kind == QLatin1String("video")) {
                        factKind = row.kind;
                        factPath = row.path;
                        factSize = row.size;
                        factMtimeMs = row.mtimeMs;
                        factDurationSec = row.durationSec;
                    }
                }
                if (factKind.isEmpty())
                    factKind = rows.first().kind; // comic/book — frame-grab rung no-ops for these
                away = anyAway;
                // identified always wins (identify-in-place settles a previously-ambiguous
                // group through the same durable fact); suppressed reads as resolving
                // (filename-honest, not "unsure" — the user already made a call).
                state = identified ? QStringLiteral("identified")
                      : ambiguous  ? QStringLiteral("uncertain")
                                   : QStringLiteral("resolving");
                if (m_artworkResolver) {
                    VaultArtworkResolver::RowFacts rowFacts;
                    rowFacts.rowKey = groupKey;
                    rowFacts.kind = factKind;
                    rowFacts.path = factPath;
                    rowFacts.localRef = localRef;
                    rowFacts.identityId = coverIdentityId;
                    rowFacts.posterUrl = posterUrl;
                    rowFacts.size = factSize;
                    rowFacts.mtimeMs = factMtimeMs;
                    rowFacts.durationSec = factDurationSec;
                    const QString resolved = m_artworkResolver->resolve(rowFacts);
                    if (!resolved.isEmpty())
                        m.insert(QStringLiteral("coverRef"), resolved);
                } else if (!localRef.isEmpty()) {
                    m.insert(QStringLiteral("coverRef"), localRef);
                }
                // Slice 5 fix: a Film node's `path` was left as n.path — the CONTAINING FOLDER
                // (BrowseNode::path for a film is set from the child directory, never
                // overridden) — which broke Play (openMediaRequested expects a FILE).
                // VaultScanner's "one video file, one group" convention means the group's own
                // row IS that file, so the browse row must carry the file's real path here.
                m.insert(QStringLiteral("path"), rows.first().path);
                // Vault ux uplift S6: the group's durable vault id (the Progress join key —
                // see insertLeafJoinId's comment). The PRIMARY row is the join target: the
                // first video row (the film itself under the one-video-one-group convention,
                // never an Extras sibling), falling back to the first row for a comic/book
                // group whose progress is keyed under its own kind.
                QString joinId;
                for (const VaultIndex::FileRow& row : rows) {
                    if (row.kind == QLatin1String("video") && !row.id.isEmpty()) {
                        joinId = row.id;
                        break;
                    }
                }
                if (joinId.isEmpty())
                    joinId = rows.first().id;
                if (!joinId.isEmpty())
                    m.insert(QStringLiteral("id"), joinId);
            }
        }
        m.insert(QStringLiteral("kind"), kind);
        m.insert(QStringLiteral("state"), state);
        m.insert(QStringLiteral("away"), away);
        out.append(m);
    }
    // Vault ux uplift S12 — the non-natural orderings reorder the FINISHED rows (titles are
    // final there, including the Film branch's stored-identity preference). A permutation is
    // sorted instead of the rows themselves so the natural-key tiebreak can address facts[i]
    // and out[i] in lockstep. Stable by construction: equal keys keep planBrowseLevel's §4.2
    // order (folders < shows < films), and the explicit natural-key tiebreak makes the result
    // deterministic even across SQL/walk orderings.
    if (wantFacts) {
        // naturalSortKey once per row: "title" IS this order, and newest/size tie-break by it.
        std::vector<QString> naturalKeys;
        naturalKeys.reserve(out.size());
        for (const QVariant& rv : out)
            naturalKeys.push_back(VaultIndex::naturalSortKey(
                rv.toMap().value(QStringLiteral("displayTitle")).toString()));
        std::vector<int> order(int(out.size()));
        for (int i = 0; i < int(out.size()); ++i)
            order[size_t(i)] = i;
        std::stable_sort(order.begin(), order.end(), [&](int a, int b) {
            if (wantNewest) {
                if (facts[size_t(a)].newestMs != facts[size_t(b)].newestMs)
                    return facts[size_t(a)].newestMs > facts[size_t(b)].newestMs;
            } else if (wantSize) {
                if (facts[size_t(a)].sizeBytes != facts[size_t(b)].sizeBytes)
                    return facts[size_t(a)].sizeBytes > facts[size_t(b)].sizeBytes;
            }
            return naturalKeys[size_t(a)].compare(naturalKeys[size_t(b)]) < 0;
        });
        QVariantList sorted;
        sorted.reserve(out.size());
        for (int i : order)
            sorted.append(out.at(i));
        out = sorted;
    }
    // Vault ux uplift S13 — the filter pass, applied LAST (over finished, ordered rows: the
    // sort already ran, so a filter toggle cannot reshuffle the survivors). Absent
    // predicates (or no filter at all) keep the projection byte-for-byte unfiltered.
    if (filterHasAnyPredicate(filter)) {
        QVariantList kept;
        kept.reserve(out.size());
        for (const QVariant& rv : out) {
            if (rowPassesFilter(rv.toMap(), filter))
                kept.append(rv);
        }
        out = kept;
    }
    return out;
}

QVariantList VaultLibrary::rootsDetail() const
{
    QVariantList out;
    if (!m_config)
        return out;
    const QVariantList roots = m_config->roots();
    for (const QVariant& r : roots) {
        const QVariantMap m = r.toMap();
        if (m.value(QStringLiteral("hidden")).toBool())
            continue;
        const bool confirmedOrSynthetic = m.value(QStringLiteral("confirmed")).toBool()
            || m.value(QStringLiteral("synthetic")).toBool();
        if (!confirmedOrSynthetic)
            continue; // an unconfirmed root has no founding card resolved yet — not railed
        const QString path = m.value(QStringLiteral("path")).toString();
        QVariantMap row;
        row.insert(QStringLiteral("path"), path);
        const QString displayPath = m.value(QStringLiteral("displayPath")).toString();
        row.insert(QStringLiteral("displayPath"), displayPath);
        row.insert(QStringLiteral("volume"), m.value(QStringLiteral("volume")));
        row.insert(QStringLiteral("synthetic"), m.value(QStringLiteral("synthetic")));
        const QString name = VaultLocation::isContentUri(path)
            ? QString() : QFileInfo(displayPath.isEmpty() ? path : QDir::fromNativeSeparators(displayPath)).fileName();
        row.insert(QStringLiteral("name"), name.isEmpty() ? path : name);
        auto rootRows
            = m_index ? m_index->rootStatusRows(path) : QList<VaultIndex::FileRow>();
        if (m_scanner && m_scanner->defersComicArchives()) {
            rootRows.removeIf([](const VaultIndex::FileRow& file) {
                return VaultScanner::deferredComicArchive(file.path, file.kind, file.groupKey);
            });
        }
        const bool accessOff = VaultScanner::storageAccessDenied()
            && !m.value(QStringLiteral("synthetic")).toBool() && !VaultLocation::isContentUri(path);
        const bool available = m.value(QStringLiteral("synthetic")).toBool() || (VaultLocation::isContentUri(path)
            ? (rootRows.isEmpty() || !rootRows.first().away)
            : (QDir(path).exists() && !accessOff));
        row.insert(QStringLiteral("available"), available);
        row.insert(QStringLiteral("accessOff"), accessOff);
        row.insert(QStringLiteral("fileCount"), rootRows.size());
        QSet<QString> groupKeys;
        for (const auto& file : rootRows)
            if (!m_config->isHidden(file.id)) groupKeys.insert(file.groupKey);
        row.insert(QStringLiteral("itemCount"), groupKeys.size());
        // Vault ux uplift S11 — per-root error facts, the "needs attention" affordance's data.
        // One walk supplies both counts: `errorCount` is the total rows carrying any recorded
        // error state (corrupt/rejected — the store's admissionDetail/errorDetail rows); the
        // capped `errorItems` list is the plain "path · reason" list the rail's attention panel
        // shows (capped so one bad root with thousands of rows cannot build a million-triangle
        // list; the count stays total). Reasons are never fabricated: a row whose ErrorDetail
        // is empty but whose admission verdict is a rejection still lists the verdict's state
        // name as its reason (the store's own human text preference falls back the same way).
        // `watcherDegraded` folds BOTH watcher failure classes a root can carry — root-watch
        // registration failure (QFSW limits / network drives) and the recursive-registration
        // over-budget class (the 512-dir cap, m_treeDegraded); the rail states the
        // rescan-on-open consequence for whichever is true.
        int errorCount = 0;
        QVariantList errorItems;
        const int kItemCap = 8;
        const bool watcherDegraded = m_watcher && (m_watcher->isRootDegraded(path)
                                                   || m_watcher->isTreeWatchDegraded(path));
        for (const VaultIndex::FileRow& r : rootRows) {
            if (r.errorState.isEmpty())
                continue;
            ++errorCount;
            if (errorItems.size() < kItemCap) {
                QVariantMap item;
                item.insert(QStringLiteral("path"), r.path);
                const QString reason = !r.errorDetail.isEmpty() ? r.errorDetail : r.errorState;
                item.insert(QStringLiteral("reason"), reason);
                errorItems.append(item);
            }
        }
        row.insert(QStringLiteral("errorCount"), errorCount);
        row.insert(QStringLiteral("errorItems"), errorItems);
        row.insert(QStringLiteral("watcherDegraded"), watcherDegraded);
        out.append(row);
    }
    return out;
}

QVariantList VaultLibrary::recentArrivals(int limit) const
{
    QVariantList out;
    if (!m_index || limit <= 0)
        return out;
    const QVariantList groups = m_index->recentGroups(limit * 2); // headroom for all-hidden skips
    for (const QVariant& gv : groups) {
        if (out.size() >= limit)
            break;
        const QVariantMap g = gv.toMap();
        const QString groupKey = g.value(QStringLiteral("groupKey")).toString();
        const QList<VaultIndex::FileRow> rows = m_index->rowsForGroup(groupKey);
        if (rows.isEmpty())
            continue;
        bool allHidden = true;
        bool anyAway = false;
        bool ambiguous = false;
        QString identityTitle;
        for (const VaultIndex::FileRow& row : rows) {
            if (!m_config || !m_config->isHidden(row.id))
                allHidden = false;
            if (row.away)
                anyAway = true;
            if (identityTitle.isEmpty() && !row.identityId.isEmpty() && !row.identitySuppressed)
                identityTitle = row.identityTitle;
            if (row.identityState == QLatin1String("ambiguous"))
                ambiguous = true;
        }
        if (allHidden)
            continue;

        QVariantMap m;
        m.insert(QStringLiteral("key"), groupKey);
        m.insert(QStringLiteral("nodeType"),
                 rows.size() == 1 ? QStringLiteral("film") : QStringLiteral("show"));
        m.insert(QStringLiteral("displayTitle"), identityTitle.isEmpty()
                 ? g.value(QStringLiteral("groupTitle")) : identityTitle);
        // The carousel's fact line is the physical fact ONLY (locked design §4.10) — a count is
        // the one fact this slice can supply honestly for a multi-file group; quality is later.
        m.insert(QStringLiteral("physicalFact"), rows.size() == 1
                 ? QString() : QStringLiteral("%1 items").arg(rows.size()));
        // Slice 5 fix (mirrors the browseAt() Film fix above): a one-file group's carousel
        // row must carry the file's own path, not its containing folder, so the carousel's
        // Play affordance opens the right thing via openMediaRequested.
        m.insert(QStringLiteral("path"), rows.size() == 1
                 ? rows.first().path : g.value(QStringLiteral("subtreePath")));
        m.insert(QStringLiteral("coverRef"), QString());
        // Same stored kind browseAt() now carries: a carousel slide's "Details" opens the SAME
        // detail sheet a grid Film tile does, and the sheet's Identify hands its row on to the
        // identify dialog — so a carousel-opened film has to know it is a film too.
        m.insert(QStringLiteral("kind"), dominantRowKind(rows));
        m.insert(QStringLiteral("state"), !identityTitle.isEmpty() ? QStringLiteral("identified")
                 : ambiguous ? QStringLiteral("uncertain") : QStringLiteral("resolving"));
        m.insert(QStringLiteral("away"), anyAway);
        out.append(m);
    }
    return out;
}

QVariantList VaultLibrary::searchLibrary(const QString& query, int limit) const
{
    QVariantList out;
    if (!m_index)
        return out;
    const int groupCap = limit > 0 ? limit : 60;
    // Headroom: many matching FILES can share one group (a season of episodes); the fold
    // below collapses them, so fetch several files per group slot before capping groups.
    const QList<VaultIndex::FileRow> rows = m_index->rowsMatching(query, groupCap * 6);
    struct GroupFold {
        int rowCount = 0;
        bool anyAway = false;
        bool ambiguous = false;
        QString identityTitle;   // first non-suppressed adopted title wins
        QString firstVideoId;    // the S6 join key
        QString firstId;
        QString firstPath;       // a single-file group's own path (the Play/Details target)
        QString subtreePath;
        QString crumbFact;       // "root / subfolder" — where the hit lives
        QList<VaultIndex::FileRow> rowsForKind;
    };
    QMap<QString, GroupFold> groups; // first-seen order = mtime-desc (rowsMatching's ORDER BY)
    for (const VaultIndex::FileRow& row : rows) {
        if (m_config && m_config->isHidden(row.id))
            continue; // the Hidden shelf's own population — search never resurrects it
        GroupFold& g = groups[row.groupKey];
        if (++g.rowCount == 1) {
            g.firstPath = row.path;
            g.firstId = row.id;
            g.subtreePath = row.subtreePath;
            const QString rootName = QFileInfo(row.rootPath).fileName();
            g.crumbFact = row.subfolder.isEmpty()
                ? rootName : (rootName + QStringLiteral(" / ") + row.subfolder);
            if (groups.size() > groupCap)
                break; // the cap is on GROUPS, not files
        }
        if (row.away)
            g.anyAway = true;
        if (row.identityState == QLatin1String("ambiguous"))
            g.ambiguous = true;
        if (g.identityTitle.isEmpty() && !row.identityId.isEmpty()
            && !row.identitySuppressed && !row.identityTitle.isEmpty()) {
            g.identityTitle = row.identityTitle;
        }
        if (g.firstVideoId.isEmpty() && row.kind == QLatin1String("video")
            && !row.id.isEmpty()) {
            g.firstVideoId = row.id;
        }
        g.rowsForKind.append(row);
    }
    for (auto it = groups.constBegin(); it != groups.constEnd(); ++it) {
        const GroupFold& g = it.value();
        if (g.rowCount == 0)
            continue; // a fully-hidden group never entered the fold; belt and braces
        QVariantMap m;
        m.insert(QStringLiteral("key"), it.key());
        m.insert(QStringLiteral("nodeType"),
                 g.rowCount == 1 ? QStringLiteral("film") : QStringLiteral("show"));
        // The title the tile displays: the adopted identity's title when there is one, else
        // the census group title — the same preference recentArrivals holds.
        QString title = g.identityTitle;
        if (title.isEmpty()) {
            for (const VaultIndex::FileRow& row : g.rowsForKind) {
                if (!row.groupTitle.isEmpty()) {
                    title = row.groupTitle;
                    break;
                }
            }
        }
        m.insert(QStringLiteral("displayTitle"), title);
        m.insert(QStringLiteral("physicalFact"), g.crumbFact);
        m.insert(QStringLiteral("path"), g.rowCount == 1 ? g.firstPath : g.subtreePath);
        m.insert(QStringLiteral("coverRef"), QString());
        m.insert(QStringLiteral("kind"), dominantRowKind(g.rowsForKind));
        const QString joinId = !g.firstVideoId.isEmpty() ? g.firstVideoId : g.firstId;
        if (!joinId.isEmpty())
            m.insert(QStringLiteral("id"), joinId);
        m.insert(QStringLiteral("state"), !g.identityTitle.isEmpty()
                 ? QStringLiteral("identified")
                 : g.ambiguous ? QStringLiteral("uncertain") : QStringLiteral("resolving"));
        m.insert(QStringLiteral("away"), g.anyAway);
        QVariantMap counts;
        counts.insert(QStringLiteral("items"), g.rowCount);
        m.insert(QStringLiteral("counts"), counts);
        out.append(m);
        if (out.size() >= groupCap)
            break;
    }
    return out;
}

// Vault ux uplift S17 — the derived show structure a show page needs WITHOUT knowing what the
// user watched: one entry per season (ordinal via VaultKit::seasonOrdinalFromDirName — the
// planBrowseLevel rule; an unrecognized subfolder counts as season 0 "extras-ish", honestly
// unparsed), each with its total + the ordered episode list the page joins watched state
// against ({path, id, season, episode, title}). Derivation ONLY: no watcher, no identity
// state, no persistence (the encyclopedia's no-grouping trap — this is per-call, rebuildable
// from the index rows, which are themselves a rebuildable product). A key that holds no rows
// (a sibling-collapsed virtual show sentinel, an unscanned folder) returns empty — honest.
QVariantList VaultLibrary::folderImportTitles(const QString& path) const
{
    return summarizeImportTitles(normPath(path));
}

QVariantMap VaultLibrary::folderScanTitle(const QString& key, bool withArtwork) const
{
    if (m_folderScanRoot.isEmpty() || key.isEmpty()) return {};
    // The live card only needs one published file for art and the canonical name.
    // Count catalogue matches across the group only when that title has finished.
    const auto samplePath = withArtwork && m_folderScanCurrent.value(QStringLiteral("key")).toString() == key
        && !m_folderScanFinishedTitles.contains(key) && !m_folderScanCatalogues.contains(key)
        ? m_folderScanCurrent.value(QStringLiteral("samplePath")).toString() : QString();
    return summarizeImportTitles(m_folderScanRoot, key, withArtwork, samplePath).value(0).toMap();
}

QVariantList VaultLibrary::summarizeImportTitles(const QString& path, const QString& key, bool withArtwork,
                                                  const QString& samplePath) const
{
    if (!m_index || !m_config || path.isEmpty() || !m_config->isRootConfirmed(path))
        return {};
    struct Title {
        QString name;
        QString kind;
        QString identity;
        QSet<QString> episodes;
        int count = 0;
        int local = 0;
        bool show = false;
        bool audiobook = false;
        bool away = true;
    };
    QMap<QString, Title> titles;
    const auto rows = !samplePath.isEmpty() ? m_index->rowsForPath(samplePath)
        : key.isEmpty() ? m_index->rowsForRoot(path) : m_index->rowsForGroup(key);
    const VaultIndex::FileRow* artwork = nullptr;
    for (const auto& row : rows) {
        if (row.rootPath != path || (!key.isEmpty() && row.groupKey != key)
            || m_config->isHidden(row.id) || (m_scanner && m_scanner->defersComicArchives()
            && VaultScanner::deferredComicArchive(row.path, row.kind, row.groupKey)))
            continue;
        if (withArtwork && !row.away && (!artwork || (!row.identitySuppressed && !row.identityCoverUrl.isEmpty()
                && (artwork->identitySuppressed || artwork->identityCoverUrl.isEmpty()))))
            artwork = &row;
        auto& title = titles[row.groupKey];
        ++title.count;
        title.away &= row.away;
        if (title.kind.isEmpty()) {
            title.kind = row.kind;
            title.name = row.groupTitle.isEmpty() ? row.realName : row.groupTitle;
            title.audiobook = VaultInterpretation::isAudiobook(row);
        }
        if (!title.show && title.identity.isEmpty()) title.show = hasLocalEpisodeLayout(row);
        if (!row.identitySuppressed && !row.identityId.isEmpty()) {
            title.identity = row.identityId;
            if (!row.identityTitle.isEmpty())
                title.name = row.identityTitle;
            if (row.identityType == QLatin1String("movie")) title.show = false;
            else title.show |= hasConfirmedVideoSeries(row);
        }
        const auto episode = !row.identitySuppressed && row.kind == QLatin1String("video")
            ? catalogueEpisode(row.identityId, row.path, row.identityTitle, row.groupKey) : QVariantMap{};
        if (!episode.isEmpty())
            title.episodes.insert(row.identityId + QLatin1Char(':')
                + QString::number(episode.value(QStringLiteral("season")).toInt()) + QLatin1Char(':')
                + QString::number(episode.value(QStringLiteral("episode")).toInt()));
        else
            ++title.local;
    }
    QVariantList result;
    for (auto it = titles.cbegin(); it != titles.cend(); ++it) {
        const auto& title = it.value();
        QVariantMap entry{{QStringLiteral("key"), it.key()}, {QStringLiteral("title"), title.name},
            {QStringLiteral("kind"), title.kind}, {QStringLiteral("identityId"), title.identity},
            {QStringLiteral("show"), title.show}, {QStringLiteral("audiobook"), title.audiobook},
            {QStringLiteral("count"), title.count}, {QStringLiteral("away"), title.away},
            {QStringLiteral("linked"), title.episodes.size()}, {QStringLiteral("local"), title.local},
            {QStringLiteral("waitingForCatalogue"), title.show && title.identity.startsWith(QLatin1String("imdb:tt"))
                && !m_episodeCatalogues.contains(title.identity) && !m_failedCatalogues.contains(title.identity)},
            {QStringLiteral("theatreReady"), title.show ? m_episodeCatalogues.contains(title.identity)
                : title.kind == QLatin1String("video") && !title.identity.isEmpty()}};
        if (artwork && m_artworkResolver) {
            QString cover;
            if (artwork->kind == QLatin1String("video")) {
                // The scan presents the title's poster, never a random video
                // frame. Leave path empty to skip the thumbnail fallback.
                VaultArtworkResolver::RowFacts facts;
                facts.kind = artwork->kind;
                facts.rowKey = key;
                facts.localRef = artwork->coverRef;
                facts.priority = true;
                if (!artwork->identitySuppressed) {
                    facts.identityId = artwork->identityId;
                    facts.posterUrl = artwork->identityCoverUrl;
                }
                cover = m_artworkResolver->resolve(facts);
            } else {
                VaultArtworkResolver::RowFacts facts;
                facts.rowKey = key;
                facts.kind = artwork->kind;
                if (!artwork->identitySuppressed) {
                    facts.identityId = artwork->identityId;
                    facts.posterUrl = artwork->identityCoverUrl;
                }
                if (!artwork->coverRef.isEmpty() && facts.posterUrl.isEmpty()) {
                    const auto provider = artwork->kind == QLatin1String("book")
                        ? QStringLiteral("vaultbookcover") : QStringLiteral("comiccover");
                    if (artwork->kind == QLatin1String("book") || artwork->kind == QLatin1String("comic"))
                        facts.localRef = QStringLiteral("image://") + provider + QLatin1Char('/')
                            + Colosseum::buildComicCoverId(artwork->path, artwork->coverRef);
                }
                cover = m_artworkResolver->resolve(facts);
            }
            entry.insert(QStringLiteral("cover"), cover);
        }
        result.append(entry);
    }
    return result;
}

QVariantList VaultLibrary::folderImportLocalFiles(const QString& path, const QString& groupKey) const
{
    QVariantList result;
    if (!m_index || !m_config || !m_config->isRootConfirmed(path))
        return result;
    for (const auto& row : m_index->rowsForGroup(groupKey)) {
        if (row.rootPath != normPath(path) || m_config->isHidden(row.id) || (m_scanner && m_scanner->defersComicArchives()
            && VaultScanner::deferredComicArchive(row.path, row.kind, row.groupKey)))
            continue;
        if (!row.identitySuppressed && row.kind == QLatin1String("video")
            && !catalogueEpisode(row.identityId, row.path, row.identityTitle, row.groupKey).isEmpty())
            continue;
        result.append(QVariantMap{{QStringLiteral("name"), row.realName},
            {QStringLiteral("path"), row.path}, {QStringLiteral("away"), row.away},
            {QStringLiteral("error"), row.errorDetail}});
    }
    return result;
}

QVariantMap VaultLibrary::seasonFactsForShow(const QString& showFolderPath) const
{
    QVariantMap out;
    if (!m_index || showFolderPath.isEmpty())
        return out;
    const QList<VaultIndex::FileRow> rows = m_index->rowsForGroup(showFolderPath);
    if (rows.isEmpty())
        return out;
    struct SeasonEntry {
        int ordinal = 0;
        QString key;
        QString label;
        bool supplemental = false;
        QList<VaultIndex::FileRow> episodes; // natural order set at the end
    };
    QMap<QString, SeasonEntry> seasons;
    QHash<QString, QVariantMap> resolved;
    QStringList siblingPaths;
    for (const auto& row : rows) siblingPaths.append(row.path);
    for (const VaultIndex::FileRow& row : rows) {
        int ord = 0;
        QString entryKey;
        QString entryLabel;
        bool supplemental = false;
        const QStringList relParts = row.subfolder.split(QLatin1Char('/'), Qt::SkipEmptyParts);
        const auto catalogue = m_episodeCatalogues.constFind(row.identityId);
        if (!row.identityId.isEmpty() && (catalogue != m_episodeCatalogues.cend()
            || row.identityType == QLatin1String("series") || row.identityType == QLatin1String("mini")
            || !VaultKit::seasonSeriesRoot(row.path).isEmpty())) {
            const auto match = !row.identitySuppressed && catalogue != m_episodeCatalogues.cend()
                ? catalogueEpisode(row.identityId, row.path, row.identityTitle, row.groupKey) : QVariantMap{};
            resolved.insert(row.id, match);
            ord = match.value(QStringLiteral("season"), -1).toInt();
            entryKey = showFolderPath + QStringLiteral("::season::") + QString::number(ord);
            entryLabel = ord < 0 ? tr("Unmatched local files") : ord == 0 ? tr("Specials") : tr("Season %1").arg(ord);
        }
        for (int i = 0; entryKey.isEmpty() && i < relParts.size(); ++i) {
            const QString& part = relParts.at(i);
            if (!VaultKit::isSeasonLikeDirName(part))
                continue;
            ord = VaultKit::seasonOrdinalFromDirName(part);
            entryKey = QDir(showFolderPath).filePath(relParts.mid(0, i + 1).join(QLatin1Char('/')));
            entryLabel = QStringLiteral("Season %1").arg(ord);
            break;
        }
        if (entryKey.isEmpty()) {
            const auto episode = VaultKit::videoEpisodeContext(row.path, siblingPaths).number;
            const bool extra = std::any_of(relParts.cbegin(), relParts.cend(),
                [](const QString& part) { return VaultKit::isExtrasDirName(part); });
            // Release-named season folders need not be bare "Season N". Use
            // the held file's numbering, never a season span claimed by its folder.
            if (episode.matched && !extra) {
                ord = episode.absolute ? 1 : episode.season;
                entryKey = showFolderPath + QStringLiteral("::season::") + QString::number(ord);
                entryLabel = ord == 0 ? QStringLiteral("Specials") : QStringLiteral("Season %1").arg(ord);
            }
        }
        if (entryKey.isEmpty() && !relParts.isEmpty()) {
            const QString top = relParts.first();
            entryKey = QDir(showFolderPath).filePath(top);
            entryLabel = VaultKit::cleanMediaFolderTitle(top);
            if (entryLabel.isEmpty())
                entryLabel = top;
            supplemental = true;
        }
        const QString mapKey = entryKey.isEmpty()
            ? QStringLiteral("__flat__")
            : QStringLiteral("path:") + normPath(entryKey);
        SeasonEntry& s = seasons[mapKey];
        s.ordinal = ord;
        s.key = entryKey;
        s.label = entryLabel;
        s.supplemental = supplemental;
        s.episodes.append(row);
    }
    QList<SeasonEntry> orderedSeasons = seasons.values();
    QCollator seasonCollator;
    seasonCollator.setNumericMode(true);
    seasonCollator.setCaseSensitivity(Qt::CaseInsensitive);
    std::sort(orderedSeasons.begin(), orderedSeasons.end(),
              [&seasonCollator](const SeasonEntry& a, const SeasonEntry& b) {
                  if (a.supplemental != b.supplemental)
                      return !a.supplemental;
                  if (!a.supplemental && a.ordinal != b.ordinal)
                      return a.ordinal < b.ordinal;
                  return seasonCollator.compare(a.label, b.label) < 0;
              });
    QVariantList seasonList;
    for (SeasonEntry& s : orderedSeasons) {
        std::sort(s.episodes.begin(), s.episodes.end(),
                  [](const VaultIndex::FileRow& a, const VaultIndex::FileRow& b) {
                      if (a.sortKey != b.sortKey)
                          return a.sortKey < b.sortKey;
                      return a.realName < b.realName;
                  });
        QVariantList season;
        for (const VaultIndex::FileRow& row : s.episodes) {
            QVariantMap ep;
            ep.insert(QStringLiteral("path"), row.path);
            ep.insert(QStringLiteral("id"), row.id);
            const VaultKit::SeasonEpisode parsed = VaultKit::videoEpisodeContext(row.path, siblingPaths).number;
            ep.insert(QStringLiteral("season"), parsed.season ? parsed.season : s.ordinal);
            ep.insert(QStringLiteral("episode"), parsed.episode);
            ep.insert(QStringLiteral("title"),
                      row.displayTitle.isEmpty() ? row.realName : row.displayTitle);
            if (resolved.contains(row.id)) {
                const auto match = resolved.value(row.id);
                ep.insert(QStringLiteral("season"), match.value(QStringLiteral("season")));
                ep.insert(QStringLiteral("episode"), match.value(QStringLiteral("episode")));
            }
            season.append(ep);
        }
        QVariantMap sm;
        sm.insert(QStringLiteral("season"), s.ordinal);
        sm.insert(QStringLiteral("key"), s.key);
        sm.insert(QStringLiteral("label"), s.label);
        sm.insert(QStringLiteral("supplemental"), s.supplemental);
        sm.insert(QStringLiteral("total"), s.episodes.size());
        sm.insert(QStringLiteral("episodes"), season);
        seasonList.append(sm);
    }
    out.insert(QStringLiteral("seasons"), seasonList);
    out.insert(QStringLiteral("total"), rows.size());
    return out;
}

QVariantMap VaultLibrary::browseDetail(const QString& key) const
{
    const QStringList scanIgnore = m_config ? m_config->scanIgnore() : QStringList();
    return VaultBrowseDetail::detailFor(m_index, key, scanIgnore);
}

QVariantMap VaultLibrary::shelfEpisode(const QString& seriesKey, const QString& id) const
{
    if (!m_index)
        return {};
    const auto rows = m_index->rowsForGroup(seriesKey);
    QStringList siblings;
    const VaultIndex::FileRow* selected = nullptr;
    for (const auto& row : rows) {
        siblings.append(row.path);
        if (row.id == id)
            selected = &row;
    }
    if (!selected)
        return {};
    const auto catalogue = m_episodeCatalogues.constFind(selected->identityId);
    if (catalogue != m_episodeCatalogues.cend())
        return selected->identitySuppressed ? QVariantMap{} : catalogueEpisode(selected->identityId, selected->path, selected->identityTitle, selected->groupKey);
    if (!selected->identityId.isEmpty() && (selected->identityType == QLatin1String("series")
        || selected->identityType == QLatin1String("mini") || !VaultKit::seasonSeriesRoot(selected->path).isEmpty())) return {};
    const auto episode = VaultKit::videoEpisodeContext(selected->path, siblings).number;
    if (!episode.matched || episode.episode <= 0)
        return {};
    const auto parts = selected->subfolder.split(QLatin1Char('/'), Qt::SkipEmptyParts);
    const auto seasonFolder = std::find_if(parts.cbegin(), parts.cend(), VaultKit::isSeasonLikeDirName);
    if (seasonFolder == parts.cend() && std::any_of(parts.cbegin(), parts.cend(), VaultKit::isExtrasDirName))
        return {};
    const int season = episode.season ? episode.season
        : seasonFolder == parts.cend() ? (episode.absolute ? 1 : 0)
                                       : VaultKit::seasonOrdinalFromDirName(*seasonFolder);
    return {{QStringLiteral("season"), season}, {QStringLiteral("episode"), episode.episode}};
}

QVariantMap VaultLibrary::presentationDetail(const QString& key) const
{
    return VaultBrowseDetail::presentationFor(m_index, key);
}

QString VaultLibrary::browseEmptyCause(const QString& rootOrPath,
                                       const QVariantMap& filter) const
{
    const QVariantList roots = m_config ? m_config->roots() : QVariantList();
    const bool hasAnyRoots = !rootsDetail().isEmpty();
    const bool filterActive = filterHasAnyPredicate(filter);
    const bool levelHasRows = !browseAt(rootOrPath, QStringLiteral("natural"), filter).isEmpty();
    // Vault ux uplift S13 — the fourth cause's production trigger: the filtered projection is
    // empty but the level HAS rows unfiltered. The extra walk is paid only on the
    // filtered-empty path (a filtered level that still shows rows classifies from ONE walk,
    // exactly as before).
    bool filteredOut = false;
    if (!levelHasRows && filterActive)
        filteredOut = !browseAt(rootOrPath).isEmpty();
    // See VaultBrowseEmpty::isLevelAway's own comment for why the index's row-based away flag
    // alone is not enough. Scoped to THIS method only — VaultBrowseAway::ownerRootAway itself is
    // untouched so Slice 6's own pinned tests/behavior stay exactly as they are.
    const QString ownerRoot = VaultBrowseAway::ownerRootPath(roots, rootOrPath);
    const bool ownerDirExists = ownerRoot.isEmpty() || (m_config && m_config->isSyntheticRoot(ownerRoot))
        || QDir(ownerRoot).exists();
    const bool levelAway = VaultBrowseEmpty::isLevelAway(
        VaultBrowseAway::ownerRootAway(m_index, roots, rootOrPath),
        !ownerRoot.isEmpty(), ownerDirExists);
    return VaultBrowseEmpty::causeName(
        VaultBrowseEmpty::classify(hasAnyRoots, levelHasRows, levelAway, filteredOut));
}

int VaultLibrary::browseEmptyAwayCount(const QString& rootOrPath) const
{
    if (!m_index)
        return 0;
    const QVariantList roots = m_config ? m_config->roots() : QVariantList();
    const QString ownerRoot = VaultBrowseAway::ownerRootPath(roots, rootOrPath);
    if (ownerRoot.isEmpty())
        return 0;
    return m_index->rowsForRoot(ownerRoot).size();
}

bool VaultLibrary::identifyGroup(const QString& groupKey)
{
    if (!m_identifier)
        return false;
    const VaultIdentifier::Match match = m_identifier->matchGroup(groupKey, true);
    if (match.adopted)
        return m_identifier->applyGroup(groupKey, match);
    if (match.candidateCount > 1)
        m_identifier->recordAmbiguous(groupKey, match.candidateCount);
    return false;
}

QVariantMap VaultLibrary::videoIdentifyEvidence(const QString& groupKey) const
{
    if (!m_index || groupKey.isEmpty())
        return {{QStringLiteral("conflict"), true}};
    const auto rows = m_index->rowsForGroup(groupKey, 2);
    if (rows.isEmpty() || rows.first().kind != QLatin1String("video"))
        return {{QStringLiteral("conflict"), true}};
    if (rows.size() == 2 && rows.last().kind != QLatin1String("video"))
        return {{QStringLiteral("conflict"), true}};
    const auto& row = rows.first();
    const QString fileTitle = QFileInfo(row.realName).completeBaseName();
    const QString folder = QFileInfo(groupKey).fileName();
    QStringList samplePaths;
    for (const auto& member : rows)
        samplePaths.append(member.path);
    const bool series = hasLocalEpisodeLayout(row) || hasConfirmedVideoSeries(row)
        || VaultKit::videoEpisodeContext(row.path, samplePaths).number.matched;
    const QString evidenceType = series ? QStringLiteral("series")
        : rows.size() == 1 ? QStringLiteral("movie") : QString();
    const int folderYear = groupKey != row.path ? VaultKit::parsedTitleYear(folder) : 0;
    int year = 0;
    if (series) {
        const QString seriesTitle = VaultKit::normalizedTitle(row.groupTitle);
        const QString normalizedGroup = normPath(groupKey);
        const auto folderYearFor = [&](const VaultIndex::FileRow& member) {
            QDir location = QFileInfo(member.path).dir();
            QString parent = location.dirName();
            if (VaultKit::isSeasonLikeDirName(parent))
                parent = QFileInfo(location.path()).dir().dirName();
            const int parentYear = VaultKit::parsedTitleYear(parent);
            if (parentYear > 0 && !seriesTitle.isEmpty() && VaultKit::normalizedTitle(parent) == seriesTitle)
                return parentYear;
            return folderYear > 0 && VaultLocation::containsPath(normalizedGroup, normPath(member.path))
                ? folderYear : 0;
        };
        // The display group can span physically distinct releases. Use a
        // qualified year only when the complete bounded group corroborates it.
        if (const int expectedYear = folderYearFor(row); expectedYear > 0) {
            constexpr int groupReadLimit = 65;
            const auto members = m_index->rowsForGroup(groupKey, groupReadLimit);
            if (!members.isEmpty() && members.size() < groupReadLimit
                && std::all_of(members.cbegin(), members.cend(), [&](const VaultIndex::FileRow& member) {
                       return member.kind == QLatin1String("video") && folderYearFor(member) == expectedYear;
                   }))
                year = expectedYear;
        }
    } else if (rows.size() == 1) {
        if (folderYear > 0 && row.parsedYear > 0 && folderYear != row.parsedYear)
            return {{QStringLiteral("conflict"), true}};
        year = folderYear > 0 ? folderYear : row.parsedYear;
    }
    return {
        {QStringLiteral("type"), evidenceType},
        {QStringLiteral("year"), year},
        {QStringLiteral("folderTitle"), series || (groupKey != row.path && folderYear > 0)
             ? folder : QString()},
        {QStringLiteral("fileTitle"), rows.size() == 1 && !series ? fileTitle : QString()}
    };
}

bool VaultLibrary::identifyGroupWith(const QString& groupKey,
                                     const QVariantMap& chosenIdentity)
{
    if (!m_identifier)
        return false;
    VaultIdentifier::Match match;
    match.adopted = true;
    match.source = chosenIdentity.value(QStringLiteral("source")).toString();
    match.sourceId = chosenIdentity.value(QStringLiteral("sourceId")).toString();
    match.title = chosenIdentity.value(QStringLiteral("title")).toString();
    match.type = chosenIdentity.value(QStringLiteral("type")).toString();
    match.synopsis = chosenIdentity.value(QStringLiteral("synopsis")).toString();
    match.coverUrl = chosenIdentity.value(QStringLiteral("coverUrl")).toString();
    match.world = chosenIdentity.value(QStringLiteral("world")).toString();
    match.year = chosenIdentity.value(QStringLiteral("year")).toInt();
    match.genres = VaultIdentifier::videoGenres(chosenIdentity.value(QStringLiteral("genres")));
    return m_identifier->identifyGroupWith(groupKey, match);
}

bool VaultLibrary::unidentifyGroup(const QString& groupKey)
{
    return m_identifier && m_identifier->unidentifyGroup(groupKey);
}

bool VaultLibrary::reshelveGroup(const QString& groupKey, const QString& kind)
{
    if (!m_identifier || !m_index)
        return false;
    const auto rows = m_index->rowsForGroup(groupKey);
    QString selector = groupKey;
    if (!rows.isEmpty() && rows.first().kind == QLatin1String("comic")
        && rows.first().subtreePath != groupKey
        && std::any_of(rows.cbegin(), rows.cend(), [](const auto& row) {
            return VaultKit::kindForFile(row.path) != VaultKit::MediaKind::Comic;
        }))
        selector = rows.first().subtreePath;
    if (!m_identifier->reshelveGroup(groupKey, kind))
        return false;
    if (m_config)
        m_config->setKind(selector, kind);
    return true;
}

bool VaultLibrary::hideGroup(const QString& groupKey)
{
    if (!m_index || !m_config)
        return false;
    const QList<VaultIndex::FileRow> rows = m_index->rowsForGroup(groupKey);
    if (rows.isEmpty())
        return false;
    for (const VaultIndex::FileRow& row : rows)
        m_config->setHidden(row.id, true);
    ++m_revision;
    emit changed();
    return true;
}

bool VaultLibrary::restoreGroup(const QString& groupKey)
{
    if (!m_index || !m_config)
        return false;
    const QList<VaultIndex::FileRow> rows = m_index->rowsForGroup(groupKey);
    if (rows.isEmpty())
        return false;
    for (const VaultIndex::FileRow& row : rows)
        m_config->setHidden(row.id, false);
    ++m_revision;
    emit changed();
    return true;
}

bool VaultLibrary::enrichIdentity(const QString& groupKey, const QString& synopsis,
                                  const QString& coverUrl)
{
    if (!m_index || groupKey.isEmpty())
        return false;
    QList<VaultIndex::FileRow> rows = m_index->rowsForGroup(groupKey);
    if (rows.isEmpty())
        return false;
    bool changedFacts = false;
    for (VaultIndex::FileRow& row : rows) {
        if (row.identitySource != QLatin1String("IMDB") || row.identitySuppressed)
            continue;
        if (!synopsis.isEmpty() && row.identitySynopsis != synopsis) {
            row.identitySynopsis = synopsis;
            changedFacts = true;
        }
        if (!coverUrl.isEmpty() && row.identityCoverUrl != coverUrl) {
            row.identityCoverUrl = coverUrl;
            changedFacts = true;
        }
    }
    return changedFacts && m_index->upsertMany(rows);
}

bool VaultLibrary::revealInExplorer(const QString& path) const
{
#ifdef Q_OS_WIN
    const QFileInfo fi(path);
    if (path.trimmed().isEmpty() || !fi.exists())
        return false;
    const QString native = QDir::toNativeSeparators(fi.absoluteFilePath());
    // A folder opens to its contents; a file is revealed selected in its parent. Args go as a
    // QStringList — QProcess quotes for CommandLineToArgvW, so spaces/parens/unicode are safe with
    // NO manual quoting or shell.
    if (fi.isDir())
        return QProcess::startDetached(QStringLiteral("explorer.exe"), QStringList{native});
    return QProcess::startDetached(QStringLiteral("explorer.exe"),
                                   QStringList{QStringLiteral("/select,"), native});
#elif defined(Q_OS_LINUX) && !defined(Q_OS_ANDROID)
    const QFileInfo fi(path);
    if (path.trimmed().isEmpty() || !fi.exists())
        return false;
    const QString xdgOpen = QStandardPaths::findExecutable(QStringLiteral("xdg-open"));
    if (xdgOpen.isEmpty())
        return false;
    // Freedesktop file managers do not share Explorer's /select contract. Open the
    // containing directory for a file, or the directory itself for a folder.
    const QString folder = fi.isDir() ? fi.absoluteFilePath() : fi.absolutePath();
    return QProcess::startDetached(xdgOpen, QStringList{folder});
#else
    Q_UNUSED(path);
    return false;
#endif
}

bool VaultLibrary::mayCaptureFileTrace() const
{
    return fileTraceEnabled() && m_index && !m_index->isPreparingPersonalPaths()
        && !m_index->personalPaths().excludesPhysical(m_fileTracePath)
        && (!m_config || !m_config->personalPaths().excludesPhysical(m_fileTracePath));
}

QVariantMap VaultLibrary::fileTrace() const
{
    if (!mayCaptureFileTrace()) return {{"enabled", false}};
    return {{"enabled", true}, {"file", QFileInfo(m_fileTracePath).fileName()},
            {"fileId", m_fileTraceId}, {"events", m_fileTraceEvents}, {"truncated", m_fileTraceTruncated}};
}

void VaultLibrary::recordFileTrace(const char* stage, QVariantMap event)
{
    if (!mayCaptureFileTrace()) return;
    event.insert("stage", QString::fromLatin1(stage));
    event.insert("scan", QVariant::fromValue(m_folderScanSerial));
    event.insert("fileId", m_fileTraceId);
    if (!m_fileTraceEvents.isEmpty()) {
        auto previous = m_fileTraceEvents.constLast().toMap();
        previous.remove("elapsedMs");
        if (previous == event) return;
    }
    if (m_fileTraceEvents.size() >= 32) {
        m_fileTraceTruncated = true;
        return;
    }
    event.insert("elapsedMs", m_fileTraceClock.elapsed());
    m_fileTraceEvents.append(event);
}

void VaultLibrary::recordFileTraceSources(const QString& id, const QVariantMap& context,
                                         const QStringList& offeredFileIds)
{
    if (!mayCaptureFileTrace() || m_fileTraceId.isEmpty() || m_fileTraceShow.isEmpty()) return;
    QString episodeId = id.startsWith(QLatin1String("imdb:")) ? id : QStringLiteral("imdb:") + id;
    if (episodeId == m_fileTraceShow) {
        bool seasonOk = false, episodeOk = false;
        const int season = context.value("season").toInt(&seasonOk);
        const int episode = context.value("episode").toInt(&episodeOk);
        if (!seasonOk || !episodeOk || season < 0 || episode < 1) return;
        episodeId += QStringLiteral(":%1:%2").arg(season).arg(episode);
    }
    if (!episodeId.startsWith(m_fileTraceShow + QLatin1Char(':'))) return;
    recordFileTrace("sources", {{"episodeId", episodeId}, {"offered", offeredFileIds.contains(m_fileTraceId)}});
}

QVariantMap VaultLibrary::folderScan() const
{
    if (m_folderScanRoot.isEmpty()) return {};
    if (!m_importShows.isEmpty()) {
        const auto& show = m_importShows.first();
        const QStringList phases{QStringLiteral("identify"), QStringLiteral("poster"),
                                 QStringLiteral("catalogue"), QStringLiteral("files")};
        return {{"root", m_folderScanRoot}, {"rescan", m_folderScanRescan}, {"recentKey", m_folderScanRecent},
                {"title", QVariantMap{{"key", show.key}, {"title", show.title}, {"kind", "video"}}},
                {"showPhase", phases.at(static_cast<int>(show.phase))}, {"showCover", show.cover},
                {"showBackdrop", show.identity.startsWith(QLatin1String("imdb:tt"))
                    ? videoBackdropUrl(show.identity.mid(5)) : QString()},
                {"fileDone", show.done}, {"fileTotal", show.paths.size()}};
    }
    QVariantMap title = m_folderScanCurrent;
    if (!m_scanning && !m_folderScanCatalogues.isEmpty()) {
        const auto key = m_folderScanCatalogues.firstKey();
        if (title.value(QStringLiteral("key")).toString() != key)
            title = {{QStringLiteral("key"), key}};
    } else if (m_scanning && !m_publicationPending && !m_mangaRequests.isEmpty()) {
        const auto request = std::min_element(m_mangaRequests.keyBegin(), m_mangaRequests.keyEnd());
        title = m_mangaRequests.value(*request);
    }
    const auto key = title.value(QStringLiteral("key")).toString();
    return {{QStringLiteral("root"), m_folderScanRoot}, {QStringLiteral("title"), title},
            {QStringLiteral("rescan"), m_folderScanRescan},
            {QStringLiteral("recentKey"), m_folderScanRecent},
            {QStringLiteral("catalogue"), m_folderScanCatalogues.contains(key)},
            {QStringLiteral("finished"), m_folderScanFinishedTitles.contains(key)}};
}

void VaultLibrary::beginFolderScan(const QString& root, bool rescan)
{
    ++m_folderScanSerial;
    m_scanCounts.clear();
    m_folderScanRoot = root;
    m_folderScanRescan = rescan;
    m_fileTraceGroup.clear();
    if (fileTraceEnabled() && VaultLocation::containsPath(root, m_fileTracePath))
        recordFileTrace("scan", {{"decision", rescan ? "rescan-started" : "import-started"}});
    m_showTimer->stop();
    m_importShows.clear();
    m_importShowKeys.clear();
    m_folderScanCurrent.clear();
    m_folderScanRecent.clear();
    m_folderScanFinishedTitles.clear();
    m_folderScanCatalogues.clear();
    scanFolderProgress(0, 0, {});
    setScanActivity(root, 0, 0, QStringLiteral("discovering"));
    emit folderScanChanged();
}

void VaultLibrary::finishFolderScan()
{
    if (m_folderScanRoot.isEmpty()) return;
    m_folderScanRoot.clear();
    m_showTimer->stop();
    m_importShows.clear();
    m_importShowKeys.clear();
    m_folderScanCurrent.clear();
    m_folderScanRecent.clear();
    m_folderScanFinishedTitles.clear();
    m_folderScanCatalogues.clear();
    emit folderScanChanged();
}

void VaultLibrary::advanceImportShow()
{
    if (m_importShows.isEmpty()) return;
    auto& show = m_importShows.first();
    if (show.phase == ShowPhase::Identify) {
        if (!show.lookupStarted) {
            m_showDeadline = QDeadlineTimer(12000);
            show.lookupStarted = true;
        }
        const auto rows = m_index->rowsForGroup(show.key);
        if (rows.isEmpty()) { finishImportShow(); return; }
        const auto confirmed = std::find_if(rows.cbegin(), rows.cend(), hasConfirmedVideoSeries);
        auto sample = confirmed == rows.cend() ? rows.first() : *confirmed;
        if (sample.identityId.isEmpty() && m_identifier) {
            const auto match = m_identifier->matchGroup(show.key, false, false);
            if (match.queryOutcome == VaultIdentifier::QueryOutcome::Pending && !m_showDeadline.hasExpired()) {
                m_showTimer->start(250);
                return;
            }
            if (match.adopted && (match.type == QLatin1String("series") || match.type == QLatin1String("mini"))) {
                sample.identityId = match.sourceId;
                sample.identityType = match.type;
                sample.identityTitle = match.title;
                sample.identityCoverUrl = match.coverUrl;
                show.applyIdentity = [this, key = show.key, match] {
                    if (m_identifier->applyGroup(key, match)) return true;
                    // More seasons may have arrived during artwork/catalogue retrieval.
                    const auto full = m_identifier->matchGroup(key, false, false);
                    return full.adopted && full.sourceId == match.sourceId && m_identifier->applyGroup(key, full);
                };
            }
        }
        if (hasConfirmedVideoSeries(sample)) {
            show.identity = sample.identityId;
            show.title = sample.identityTitle;
            const auto cached = m_posterFetcher->requestPoster(show.identity, sample.identityCoverUrl, true);
            show.cover = cached.isEmpty() ? QString() : QUrl::fromLocalFile(cached).toString();
        }
        show.phase = show.identity.isEmpty() ? ShowPhase::Files : ShowPhase::Poster;
        // Poster decoding and the cinematic hold are independent of catalogue work.
        m_showTimer->start(0);
        emit folderScanChanged();
        return;
    }
    if (show.phase == ShowPhase::Poster) {
        show.phase = ShowPhase::Catalogue;
        m_showDeadline = QDeadlineTimer(12000);
        emit folderScanChanged();
        requestTheatreCatalogue(show.identity);
        m_showTimer->start(32);
        return;
    }
    if (show.phase == ShowPhase::Catalogue) {
        if (!m_episodeCatalogues.contains(show.identity) && !m_failedCatalogues.contains(show.identity)
            && m_requestedCatalogues.contains(show.identity) && !m_showDeadline.hasExpired()) {
            m_showTimer->start(100);
            return;
        }
        if (!m_episodeCatalogues.contains(show.identity)) m_failedCatalogues.insert(show.identity);
        show.phase = ShowPhase::Files;
    }
    if (!show.listed) { emit folderScanChanged(); return; }
    if (!show.prepared) {
        if (show.applyIdentity && !show.applyIdentity()) show.identity.clear();
        auto rows = m_index->rowsForGroup(show.key);
        if (!show.applyIdentity && m_identifier && m_episodeCatalogues.contains(show.identity)
            && std::any_of(rows.cbegin(), rows.cend(), [this](const auto& row) {
                return row.rootPath == m_folderScanRoot && !row.away && !m_config->isHidden(row.id)
                    && row.identityId.isEmpty() && !row.identitySuppressed;
            })) {
            // Rescans can add episodes to the known local series. Reuse its
            // confirmed title only if the complete group still agrees.
            if (m_identifier->extendConfirmedSeries(show.key, show.identity))
                rows = m_index->rowsForGroup(show.key);
        }
        for (const auto& row : rows) {
            if (row.rootPath != m_folderScanRoot || row.away || m_config->isHidden(row.id)) continue;
            show.paths.append(row.path);
            if (!show.identity.isEmpty() && row.identityId == show.identity && !row.identitySuppressed)
                show.eligiblePaths.insert(row.path);
        }
        show.prepared = true;
        queueEpisodeMatch(show.key, show.identity);
        emit folderScanChanged();
        m_showTimer->start(16);
        return;
    }
    if (m_runningEpisodeMatch == show.key || m_episodeMatchQueue.contains(show.key)) {
        m_showTimer->start(50);
        return;
    }
    const auto catalogue = m_episodeCatalogues.constFind(show.identity);
    const int end = std::min<int>(show.done + 32, show.paths.size());
    for (; show.done < end; ++show.done) {
        const auto& path = show.paths.at(show.done);
        const bool evaluated = catalogue != m_episodeCatalogues.cend() && show.eligiblePaths.contains(path);
        if (evaluated)
            m_fileEpisodes[show.identity].insert(path, catalogue->matchFile(path, show.title));
        if (fileTraceEnabled() && normPath(path) == m_fileTracePath && mayCaptureFileTrace()) {
            m_fileTraceShow = show.identity;
            const auto match = evaluated ? catalogueEpisode(show.identity, path, show.title, show.key) : QVariantMap{};
            QVariantMap event{{"ran", evaluated}, {"showId", show.identity},
                              {"decision", !evaluated ? "file-or-catalogue-ineligible"
                                            : match.isEmpty() ? "no-exact-episode" : "linked"}};
            if (!match.isEmpty())
                event.insert("episodeId", QStringLiteral("%1:%2:%3").arg(show.identity)
                    .arg(match.value("season").toInt()).arg(match.value("episode").toInt()));
            recordFileTrace("matching", std::move(event));
        }
    }
    if (show.done == show.paths.size()) finishImportShow();
    else {
        emit folderScanChanged();
        m_showTimer->start(16);
    }
}

void VaultLibrary::finishImportShow()
{
    m_folderScanRecent = m_importShows.takeFirst().key;
    m_folderScanFinishedTitles.insert(m_folderScanRecent);
    if (!m_importShows.isEmpty()) m_showTimer->start(0);
    emit folderScanChanged();
    if (m_importShows.isEmpty() && !m_scanning && m_folderScanCatalogues.isEmpty()) finishFolderScan();
}

void VaultLibrary::finishFolderScanTitle(const QString& key)
{
    const auto rows = m_index->rowsForGroup(key);
    for (const auto& row : rows) {
        const auto& identity = row.identityId;
        if (row.rootPath != m_folderScanRoot || row.away || row.identitySuppressed
            || (row.identityType != QLatin1String("series") && row.identityType != QLatin1String("mini"))
            || !m_requestedCatalogues.contains(identity) || m_episodeCatalogues.contains(identity)
            || m_failedCatalogues.contains(identity))
            continue;
        if (m_folderScanCatalogues.contains(key)) return;
        m_folderScanCatalogues.insert(key, identity);
        // A stalled provider must not keep Vault behind the loading screen.
        QTimer::singleShot(12'000, this, [this, identity, serial = m_folderScanSerial] {
            if (serial != m_folderScanSerial || !m_folderScanCatalogues.values().contains(identity)) return;
            m_failedCatalogues.insert(identity);
            ++m_revision;
            emit changed();
            settleFolderScanCatalogue(identity);
        });
        return;
    }
    m_folderScanFinishedTitles.insert(key);
    m_folderScanRecent = key;
}

void VaultLibrary::settleFolderScanCatalogue(const QString& identity)
{
    const auto keys = m_folderScanCatalogues.keys(identity);
    if (keys.isEmpty()) return;
    for (const auto& key : keys) {
        m_folderScanCatalogues.remove(key);
        m_folderScanFinishedTitles.insert(key);
        m_folderScanRecent = key;
    }
    if (!m_scanning && m_folderScanCatalogues.isEmpty() && m_importShows.isEmpty()) finishFolderScan();
    else emit folderScanChanged();
}

void VaultLibrary::setScanning(bool scanning)
{
    if (m_scanning == scanning)
        return;
    m_scanning = scanning;
    if (!scanning && !m_titleScanProgress.isEmpty()) {
        m_titleScanProgress.clear();
        emit titleScanProgressChanged();
    }
    if (m_watcher) m_watcher->setPublishing(scanning);
    emit scanningChanged();
    emit scanProgressChanged();
    if (!scanning && !m_folderScanRoot.isEmpty()) {
        if (m_folderScanCatalogues.isEmpty() && m_importShows.isEmpty()) finishFolderScan();
        else emit folderScanChanged();
    }
}

void VaultLibrary::setScanActivity(const QString& root, int done, int total, const QString& phase)
{
    if (m_scanningRoot == root && m_scanDone == done && m_scanTotal == total && m_scanPhase == phase)
        return;
    m_scanningRoot = root;
    m_scanDone = done;
    m_scanTotal = total;
    m_scanPhase = phase;
    emit scanProgressChanged();
}

void VaultLibrary::scanFolderProgress(int done, int total, const QString& folder)
{
    if (m_scanFolder == folder && m_scanFolderDone == done && m_scanFolderTotal == total)
        return;
    m_scanFolder = folder;
    m_scanFolderDone = done;
    m_scanFolderTotal = total;
    emit scanProgressChanged();
}

void VaultLibrary::clearMangaImport()
{
    m_mangaImportRoot.clear();
    m_mangaLookups.clear();
    m_mangaRequests.clear();
    m_mangaLookupTotal = m_mangaLookupsDone = 0;
    m_publicationPending = false;
    if (!m_mangaReview.isEmpty()) {
        m_mangaReview.clear();
        emit mangaReviewChanged();
    }
}

void VaultLibrary::setImportMangaIdentityCatalogue(MalCatalog* catalogue)
{
    if (m_mangaIdentityCatalogue) disconnect(m_mangaIdentityCatalogue, nullptr, this, nullptr);
    m_mangaIdentityCatalogue = catalogue;
    if (catalogue) connect(catalogue, &MalCatalog::remoteQueryChanged, this, [this] {
        for (const auto request : m_mangaRequests.keys())
            identifyImportedManga(request);
    }, Qt::QueuedConnection);
}

void VaultLibrary::matchImportManga()
{
    if (!m_publicationPending) {
        setScanActivity(m_mangaImportRoot, m_mangaLookupsDone, m_mangaLookupTotal, QStringLiteral("catalogue"));
        scanFolderProgress(m_mangaLookupsDone, m_mangaLookupTotal, m_mangaImportRoot);
    }
    constexpr qsizetype parallelLookups = 4;
    while (m_mangaRequests.size() < parallelLookups && !m_mangaLookups.isEmpty()) {
        const auto request = ++m_mangaRequestSequence;
        const auto group = m_mangaLookups.takeFirst().toMap();
        m_mangaRequests.insert(request, group);
        QTimer::singleShot(0, this, [this, request] { identifyImportedManga(request); });
        QTimer::singleShot(12'000, this, [this, request] { identifyImportedManga(request, true); });
    }
    if (!m_mangaRequests.isEmpty()) {
        if (!m_publicationPending && !m_folderScanRoot.isEmpty()) emit folderScanChanged();
        return;
    }

    if (m_publicationPending) return;
    setScanning(false);
    finishDuplicateImportIfDone();
    scheduleAutoIdentify();
    emit mangaReviewChanged();
}

void VaultLibrary::identifyImportedManga(quint64 request, bool timedOut)
{
    auto group = m_mangaRequests.value(request);
    if (group.isEmpty()) return;
    const auto key = group.value(QStringLiteral("key")).toString();
    const auto rows = m_index->rowsForGroup(key);
    const bool canMatch = !rows.isEmpty() && std::none_of(rows.cbegin(), rows.cend(), [](const auto& row) {
        return row.identitySuppressed || row.identityState == QLatin1String("manual") || !row.identityId.isEmpty();
    });
    if (canMatch) {
        const auto match = m_identifier ? m_identifier->matchGroup(key, false, false) : VaultIdentifier::Match{};
        if (match.queryOutcome == VaultIdentifier::QueryOutcome::Pending && !timedOut)
            return;
        // Identify the work by title and medium. Tankoban loads its own catalogue
        // and attaches only files that match individual chapter or volume entries.
        if (match.adopted && m_identifier->applyGroup(key, match)) {
            if (!m_config->approveMangaSeries({key})) emit indexingFailed();
        } else {
            const auto localNumbers = group.take(QStringLiteral("numbers")).toStringList();
            group.insert(QStringLiteral("count"), localNumbers.size());
            m_mangaReview.append(group);
        }
    }
    m_titleScanProgress.remove(key);
    emit titleScanProgressChanged();
    if (!m_folderScanRoot.isEmpty() && m_mangaImportRoot == m_folderScanRoot)
        finishFolderScanTitle(key);
    m_mangaRequests.remove(request);
    ++m_mangaLookupsDone;
    matchImportManga();
}

void VaultLibrary::confirmMangaReview(const QStringList& selected)
{
    if (m_scanning || m_mangaImportRoot.isEmpty() || m_mangaReview.isEmpty()) return;
    QStringList approved;
    for (const auto& value : std::as_const(m_mangaReview)) {
        const auto key = value.toMap().value(QStringLiteral("key")).toString();
        if (selected.contains(key)) approved.append(key);
    }
    if (!approved.isEmpty() && !m_config->approveMangaSeries(approved)) {
        emit indexingFailed();
        return;
    }
    m_mangaReview.clear();
    emit mangaReviewChanged();
    if (!approved.isEmpty())
        scheduleAutoIdentify();
}

void VaultLibrary::setFirstFolderIndexing(bool first)
{
    if (first == m_firstFolderIndexing)
        return;
    m_firstFolderIndexing = first;
    emit firstFolderIndexingChanged();
}

namespace {
constexpr int kFolderSelectionPageSize = 96;

QVariantMap folderSelectionLocation(const QFileInfo& info)
{
    const QString absolute = info.absoluteFilePath();
    const QString canonical = info.canonicalFilePath();
    const QString path = !canonical.isEmpty() && normPath(canonical) == normPath(absolute)
        ? canonical : absolute;
    const QStorageInfo storage(path);
    QString mount = QDir::fromNativeSeparators(storage.rootPath());
    QString volume = storage.name().trimmed();
#ifdef Q_OS_WIN
    if (path.size() >= 3 && path.at(1) == QLatin1Char(':')) {
        mount = path.left(3);
        const QString drive = path.left(2).toUpper();
        volume = volume.isEmpty() ? drive : VaultLibrary::tr("%1 (%2)").arg(volume, drive);
    }
#endif
    if (mount.isEmpty())
        mount = QStringLiteral("/");
    if (volume.isEmpty())
        volume = QDir::toNativeSeparators(mount);
    const auto segments = QDir(mount).relativeFilePath(path).split(QLatin1Char('/'), Qt::SkipEmptyParts);
    return {{QStringLiteral("volume"), volume},
            {QStringLiteral("segments"), segments == QStringList{QStringLiteral(".")} ? QStringList{} : segments},
            {QStringLiteral("nativePath"), QDir::toNativeSeparators(path)}};
}

struct FolderSelectionPage {
    QVariantList entries;
    QVariantMap location;
    bool more = false;
    QString error;
};
}

struct VaultLibrary::FolderCursor {
    explicit FolderCursor(QString path) : directory(std::move(path)) {}
    QString directory;
    std::unique_ptr<QDirIterator> entries;
    std::atomic<bool> cancelled{false};
};

QVariantMap VaultLibrary::folderSelection() const
{
    if (m_selectionRoot.isEmpty())
        return {};
    QVariantList entries = m_selectionEntries;
    qsizetype includedCount = 0;
    for (QVariant& value : entries) {
        auto entry = value.toMap();
        const QString path = entry.value(QStringLiteral("path")).toString();
        const bool dir = entry.value(QStringLiteral("directory")).toBool();
        const QString normalized = normPath(path);
        const auto& explicitPaths = dir ? m_selectionDraft.directories : m_selectionDraft.files;
        const bool excluded = m_selectionDraft.excludes(path, dir);
        entry.insert(QStringLiteral("included"), !excluded);
        entry.insert(QStringLiteral("inherited"), excluded && !explicitPaths.contains(normalized));
        if (!excluded)
            ++includedCount;
        value = entry;
    }
    auto belongsToRoot = [this](const QString& path) {
        return path != m_selectionRoot && VaultLocation::containsPath(m_selectionRoot, path);
    };
    const auto excludedCount = std::count_if(m_selectionDraft.directories.cbegin(), m_selectionDraft.directories.cend(), belongsToRoot)
        + std::count_if(m_selectionDraft.files.cbegin(), m_selectionDraft.files.cend(), belongsToRoot);
    const bool noneIncluded = !m_selectionPersonalView && !m_selectionBusy && m_selectionRootReady
        && normPath(m_selectionDirectory) == m_selectionRoot && m_selectionPage == 0 && !m_selectionMore
        && !entries.isEmpty() && includedCount == 0;
    return {{QStringLiteral("root"), m_selectionRoot},
            {QStringLiteral("directory"), m_selectionDirectory},
            {QStringLiteral("location"), m_selectionPersonalView ? m_selectionRootLocation : m_selectionLocation},
            {QStringLiteral("rootLocation"), m_selectionRootLocation},
            {QStringLiteral("entries"), entries},
            {QStringLiteral("includedCount"), includedCount},
            {QStringLiteral("excludedCount"), excludedCount},
            {QStringLiteral("canGoUp"), normPath(m_selectionDirectory) != m_selectionRoot},
            {QStringLiteral("busy"), m_selectionBusy},
            {QStringLiteral("more"), m_selectionMore},
            {QStringLiteral("previous"), m_selectionPersonalView ? m_selectionOffset > 0 : m_selectionPage > 0},
            {QStringLiteral("page"), 1 + (m_selectionPersonalView ? m_selectionOffset / kFolderSelectionPageSize : m_selectionPage)},
            {QStringLiteral("canSave"), !noneIncluded && !m_selectionDraft.excludes(m_selectionRoot, true)
                && (m_selectionRootReady || m_config->isRootConfirmed(m_selectionRoot))},
            {QStringLiteral("noneIncluded"), noneIncluded},
            {QStringLiteral("personalView"), m_selectionPersonalView},
            {QStringLiteral("editing"), m_config->isRootConfirmed(m_selectionRoot)},
            {QStringLiteral("error"), m_selectionError}};
}

void VaultLibrary::openFolderSelection(const QString& pathOrUrl)
{
    if (!m_config || !m_scanner)
        return;
    const QUrl url(pathOrUrl);
    const QString path = url.isLocalFile() ? url.toLocalFile() : pathOrUrl;
    if (!QDir::isAbsolutePath(path) || VaultLocation::isContentUri(path) || m_config->isSyntheticRoot(path))
        return;
    cancelFolderSelection();
    if (cardVisible())
        dismissCard();
    m_selectionRoot = normPath(path);
    m_selectionDraft = m_config->personalPaths();
    readFolderSelection(QDir::cleanPath(path));
}

void VaultLibrary::readFolderSelection(const QString& path)
{
    if (m_folderCursor) m_folderCursor->cancelled.store(true);
    m_folderCursor = std::make_shared<FolderCursor>(path);
    m_selectionDirectory = path;
    m_selectionLocation = normPath(path) == m_selectionRoot ? m_selectionRootLocation : QVariantMap{};
    m_selectionError.clear();
    m_selectionEntries.clear();
    m_selectionPages.clear();
    m_selectionPage = 0;
    m_selectionBusy = false;
    m_selectionMore = false;
    m_selectionCursorMore = false;
    if (m_selectionDraft.excludes(path, true)) {
        m_selectionError = tr("An enclosing folder excludes this location. Open that source to include it again.");
        emit folderSelectionChanged();
        return;
    }
    fetchFolderSelectionPage();
}

void VaultLibrary::fetchFolderSelectionPage()
{
    if (!m_folderCursor || m_selectionBusy)
        return;
    const auto cursor = m_folderCursor;
    m_selectionBusy = true;
    emit folderSelectionChanged();
    auto work = QtConcurrent::run([cursor]() {
        FolderSelectionPage page;
        if (!cursor->entries) {
            const QFileInfo info(cursor->directory);
            if (!info.isDir() || !info.isReadable() || !VaultKit::isDirectDirectory(info)) {
                page.error = VaultLibrary::tr("This folder is unavailable or cannot be read.");
                return page;
            }
            page.location = folderSelectionLocation(info);
            cursor->entries = std::make_unique<QDirIterator>(cursor->directory,
                QDir::Dirs | QDir::Files | QDir::NoDotAndDotDot | QDir::NoSymLinks);
        }
        // Limit examined entries as well as results, even in drives with lots of system/junction entries.
        for (int i = 0; i < kFolderSelectionPageSize && !cursor->cancelled.load()
             && cursor->entries->hasNext(); ++i) {
            cursor->entries->next();
            const QFileInfo entry = cursor->entries->fileInfo();
            const bool directory = entry.isDir();
            if (entry.isJunction() || (directory && VaultKit::isIgnoredDir(entry.fileName())))
                continue;
            page.entries.append(QVariantMap{{QStringLiteral("path"), entry.absoluteFilePath()},
                                            {QStringLiteral("name"), entry.fileName()},
                                            {QStringLiteral("directory"), directory}});
        }
        page.more = !cursor->cancelled.load() && cursor->entries->hasNext();
        return page;
    });
    work.then(this, [this, cursor](FolderSelectionPage page) {
        if (m_folderCursor != cursor || m_selectionPersonalView)
            return;
        m_selectionBusy = false;
        if (!page.location.isEmpty())
            m_selectionLocation = std::move(page.location);
        if (normPath(cursor->directory) == m_selectionRoot) {
            m_selectionRootLocation = m_selectionLocation;
            m_selectionRootReady = page.error.isEmpty();
        }
        m_selectionEntries = std::move(page.entries);
        m_selectionPage = m_selectionPages.size();
        m_selectionPages.append(m_selectionEntries);
        m_selectionCursorMore = m_selectionMore = page.more;
        m_selectionError = std::move(page.error);
        emit folderSelectionChanged();
    });
}

void VaultLibrary::browseFolderSelection(const QString& childPath)
{
    if (m_selectionBusy || m_selectionPersonalView || m_selectionRoot.isEmpty()
        || m_selectionDraft.excludes(childPath, true))
        return;
    for (const QVariant& value : m_selectionEntries) {
        const auto entry = value.toMap();
        if (entry.value(QStringLiteral("directory")).toBool()
            && entry.value(QStringLiteral("path")).toString() == childPath) {
            readFolderSelection(childPath);
            return;
        }
    }
}

void VaultLibrary::folderSelectionUp()
{
    if (m_selectionPersonalView || m_selectionRoot.isEmpty()
        || normPath(m_selectionDirectory) == m_selectionRoot)
        return;
    const QString parent = QFileInfo(m_selectionDirectory).path();
    if (VaultLocation::containsPath(m_selectionRoot, normPath(parent)))
        readFolderSelection(parent);
}

void VaultLibrary::nextFolderSelectionPage()
{
    if (!m_selectionMore || m_selectionBusy)
        return;
    if (m_selectionPersonalView) {
        m_selectionOffset += kFolderSelectionPageSize;
        loadPersonalFolderChoices();
    } else if (m_selectionPage + 1 < m_selectionPages.size()) {
        m_selectionEntries = m_selectionPages.at(++m_selectionPage);
        m_selectionMore = m_selectionPage + 1 < m_selectionPages.size() || m_selectionCursorMore;
        emit folderSelectionChanged();
    } else {
        fetchFolderSelectionPage();
    }
}

void VaultLibrary::previousFolderSelectionPage()
{
    if (m_selectionBusy)
        return;
    if (m_selectionPersonalView && m_selectionOffset > 0) {
        m_selectionOffset -= kFolderSelectionPageSize;
        loadPersonalFolderChoices();
    } else if (!m_selectionPersonalView && m_selectionPage > 0) {
        m_selectionEntries = m_selectionPages.at(--m_selectionPage);
        m_selectionMore = true;
        emit folderSelectionChanged();
    }
}

void VaultLibrary::showPersonalFolderChoices(bool show)
{
    if (m_selectionRoot.isEmpty() || show == m_selectionPersonalView)
        return;
    m_selectionPersonalView = show;
    if (!show) {
        readFolderSelection(m_selectionRoot);
        return;
    }
    if (m_folderCursor) m_folderCursor->cancelled.store(true);
    m_folderCursor.reset();
    m_selectionBusy = false;
    m_selectionOffset = 0;
    loadPersonalFolderChoices();
}

void VaultLibrary::loadPersonalFolderChoices()
{
    m_selectionEntries.clear();
    m_selectionError.clear();
    m_selectionMore = false;
    int index = 0;
    auto append = [&](const QSet<QString>& paths, bool directory) {
        QStringList sorted = paths.values();
        sorted.sort(Qt::CaseInsensitive);
        for (const QString& path : sorted) {
            if (path == m_selectionRoot || !VaultLocation::containsPath(m_selectionRoot, path))
                continue;
            if (index++ < m_selectionOffset)
                continue;
            if (m_selectionEntries.size() >= kFolderSelectionPageSize) {
                m_selectionMore = true;
                break;
            }
            const QString name = QDir(m_selectionRoot).relativeFilePath(path);
            m_selectionEntries.append(QVariantMap{{QStringLiteral("path"), path},
                                                   {QStringLiteral("name"), name},
                                                   {QStringLiteral("directory"), directory}});
        }
    };
    append(m_selectionDraft.directories, true);
    if (!m_selectionMore) append(m_selectionDraft.files, false);
    emit folderSelectionChanged();
}

void VaultLibrary::toggleFolderSelectionEntry(const QString& path, bool directory)
{
    if (m_selectionRoot.isEmpty() || m_selectionBusy)
        return;
    for (const QVariant& value : m_selectionEntries) {
        const auto entry = value.toMap();
        if (entry.value(QStringLiteral("path")).toString() != path
            || entry.value(QStringLiteral("directory")).toBool() != directory)
            continue;
        const QString normalized = normPath(path);
        auto& paths = directory ? m_selectionDraft.directories : m_selectionDraft.files;
        if (!paths.remove(normalized) && !m_selectionDraft.excludes(path, directory))
            paths.insert(normalized);
        if (m_selectionPersonalView) {
            // Keep the current page populated when restoring its last choice.
            if (m_selectionEntries.size() == 1 && m_selectionOffset > 0)
                m_selectionOffset -= kFolderSelectionPageSize;
            loadPersonalFolderChoices();
        } else {
            emit folderSelectionChanged();
        }
        return;
    }
}

bool VaultLibrary::confirmFolderSelection()
{
    if (m_selectionRoot.isEmpty() || m_selectionBusy
        || !folderSelection().value(QStringLiteral("canSave")).toBool())
        return false;
    if (DownloadMediaPaths::moving() && m_selectionDraft != m_config->personalPaths()) {
        m_selectionError = tr("Finish moving downloads before saving exclusions.");
        emit folderSelectionChanged();
        return false;
    }
    const bool rescan = m_config->isRootConfirmed(m_selectionRoot);
    if (!m_config->applyFolderSelection(m_selectionRoot, m_selectionDraft, m_selectionRootLocation)) {
        m_selectionError = tr("Vault could not save these choices. Try again.");
        emit folderSelectionChanged();
        return false;
    }
    const QString confirmed = m_selectionRoot;
    const QVariantMap location = m_selectionRootLocation;
    m_offeredThisRun.insert(confirmed);
    cancelFolderSelection();
    cancelDuplicateImport();
    beginFolderScan(confirmed, rescan);
    emit folderImportStarted(confirmed, location.value(QStringLiteral("nativePath")).toString(),
                             location.value(QStringLiteral("volume")).toString());
    publishAllConfirmed({confirmed}, confirmed);
    return true;
}

void VaultLibrary::cancelFolderSelection()
{
    if (m_selectionRoot.isEmpty())
        return;
    if (m_folderCursor) m_folderCursor->cancelled.store(true);
    m_folderCursor.reset();
    m_selectionRoot.clear();
    m_selectionDirectory.clear();
    m_selectionLocation.clear();
    m_selectionRootLocation.clear();
    m_selectionEntries.clear();
    m_selectionPages.clear();
    m_selectionDraft = {};
    m_selectionError.clear();
    m_selectionBusy = false;
    m_selectionRootReady = false;
    m_selectionMore = false;
    m_selectionPersonalView = false;
    m_selectionOffset = 0;
    m_selectionPage = 0;
    m_selectionCursorMore = false;
    emit folderSelectionChanged();
}

void VaultLibrary::updatePersonalPaths()
{
    cancelDuplicateImport();
    clearMangaImport();
    if (m_scanning && m_scanPhase == QLatin1String("catalogue"))
        setScanning(false);
    emit personalPathsChanging();
    const auto choices = m_config->personalPaths();
    if (m_scanner && m_scanning)
        m_scanner->invalidate();
    if (m_identity)
        m_identity->setPersonalPaths(choices);
    if (m_index) {
        if (!m_index->setPersonalPaths(choices))
            emit indexingFailed();
        else if (m_identity && !m_index->isPreparingPersonalPaths())
            m_identity->setPersonalPaths(m_index->personalPaths());
    }
    m_candidate.clear();
    m_candidateRoot.clear();
    emit candidateChanged();
    emit personalPathsChanged();
    emit identityCeremoniesChanged();
}

void VaultLibrary::addFolder(const QString& pathOrUrl)
{
    openFolderSelection(pathOrUrl);
}

void VaultLibrary::beginCensus(const QString& path)
{
    cancelDuplicateImport();
    // Clear any stale candidate, reset the pill, and kick the off-thread census.
    m_candidate.clear();
    m_candidateRoot.clear();
    emit candidateChanged();

    setScanActivity(path, 0, 0, QStringLiteral("discovering"));
    setScanning(true);
    m_scanner->scanRoot(path, m_config->scanIgnore());
}

void VaultLibrary::offerUnconfirmedRoots()
{
    if (!m_scanner || !m_config)
        return;
    // Slice 18: the synthetic downloads root is pre-confirmed — if downloads exist
    // and it isn't in config yet, add it now and publish it alongside any confirmed
    // user roots. This is the "already present on first Vault open" contract.
    ensureDownloadsRoot();

    // Never interrupt an in-flight scan or a card already up.
    if (m_scanning || cardVisible() || !m_selectionRoot.isEmpty())
        return;
    const QVariantList roots = m_config->roots();
    for (const QVariant& r : roots) {
        const QVariantMap m = r.toMap();
        // Skip synthetic roots (pre-confirmed, no card) and hidden roots.
        if (m.value(QStringLiteral("synthetic")).toBool())
            continue;
        if (m.value(QStringLiteral("hidden")).toBool())
            continue;
        if (m.value(QStringLiteral("confirmed")).toBool())
            continue;
        const QString path = m.value(QStringLiteral("path")).toString(); // already normalized
        if (path.isEmpty() || m_offeredThisRun.contains(path))
            continue;
        m_offeredThisRun.insert(path);
        openFolderSelection(path);
        return; // one founding choice at a time
    }
}

void VaultLibrary::confirmRoot(const QString& root, const QVariantMap& kindOverrides)
{
    if (!m_scanner || !m_config || !m_selectionRoot.isEmpty())
        return;

    // Persist the card's chip reassignments (subtreePath → kind), then mark the root confirmed.
    for (auto it = kindOverrides.constBegin(); it != kindOverrides.constEnd(); ++it)
        m_config->setKind(it.key(), it.value().toString());
    m_config->confirmRoot(root);

    m_candidate.clear();
    m_candidateRoot.clear();
    emit candidateChanged();

    publishAllConfirmed({root});
}

void VaultLibrary::republishAtBoot()
{
    if (m_bootRepublishDone)
        return;
    m_bootRepublishDone = true;
    if (!m_scanner || !m_config)
        return;

    bool hasPublishableRoot = false;
    for (const QVariant& r : m_config->roots()) {
        const QVariantMap m = r.toMap();
        if (m.value(QStringLiteral("hidden")).toBool())
            continue;
        if (m.value(QStringLiteral("confirmed")).toBool()
            || m.value(QStringLiteral("synthetic")).toBool()) {
            hasPublishableRoot = true;
            break;
        }
    }
    if (hasPublishableRoot)
        publishAllConfirmed();
}

void VaultLibrary::publishAllConfirmed(const QStringList& requestedRoots, const QString& importRoot)
{
    if (!m_scanner || !m_config)
        return;
    clearMangaImport();
    m_folderShowsPending.clear();
    m_requestedCatalogues.subtract(m_failedCatalogues);
    m_failedCatalogues.clear();
    if (!m_titleScanProgress.isEmpty()) {
        m_titleScanProgress.clear();
        emit titleScanProgressChanged();
    }
    m_mangaImportRoot = importRoot;
    m_publicationPending = true;

    if (importRoot.isEmpty() || importRoot != m_duplicateImportRoot)
        cancelDuplicateImport();
    if (!importRoot.isEmpty() && !m_duplicateImportCancelled) {
        m_duplicateImportRoot = importRoot;
        m_duplicateImportCancelled = std::make_shared<std::atomic_bool>(false);
    }

    // Plan against all confirmed owners, even for a targeted scan. A parent
    // cannot claim a descendant root just because the latter is not on this run.
    QStringList confirmed;
    const QVariantList roots = m_config->roots();
    for (const QVariant& r : roots) {
        const QVariantMap m = r.toMap();
        if (m.value(QStringLiteral("hidden")).toBool())
            continue;
        // Synthetic rows come from their owner below. Scanning a logical root
        // as an absent drive would resurrect deleted downloads as away entries.
        if (m.value(QStringLiteral("synthetic")).toBool())
            continue;
        if (m.value(QStringLiteral("confirmed")).toBool())
            confirmed.append(m.value(QStringLiteral("path")).toString());
    }

    setFirstFolderIndexing(!confirmed.isEmpty() && !m_config->hasCompletedFolderImport());
    if (m_index && m_index->isPreparingPersonalPaths()) {
        m_publishAfterPolicy = true;
        setScanActivity(confirmed.value(0), 0, 0, QStringLiteral("privacy"));
        setScanning(true);
        // Starts another attempt after a failed check, or joins the active one.
        if (!m_index->setPersonalPaths(m_config->personalPaths())) {
            cancelDuplicateImport();
            m_publishAfterPolicy = false;
            setScanning(false);
            setFirstFolderIndexing(false);
            emit indexingFailed();
        }
        return;
    }
    m_publishAfterPolicy = false;

    // Snapshot every chip override on the GUI thread and hand it to the off-thread census
    // so the re-shelve honors the user's choices (Thread A). Keys are already normalized.
    QMap<QString, QString> overrides;
    const QVariantMap ov = m_config->kindOverrides();
    for (auto it = ov.constBegin(); it != ov.constEnd(); ++it)
        overrides.insert(it.key(), it.value().toString());

    // Slice 18: derive the synthetic downloads root's rows when it is present + not
    // hidden. Folded into the UNION publish so downloads shelf alongside user roots.
    QList<VaultIndex::FileRow> extraRows;
    if (m_downloadsRoot && !m_downloadsRootPath.isEmpty() &&
        m_config->hasRoot(m_downloadsRootPath) &&
        !m_config->isRootHidden(m_downloadsRootPath)) {
        extraRows = m_downloadsRoot->rowsForDownloads(m_downloadsRootPath);
    }

    // Clear the pill's scan counts so the brief shelving pass shows "Scanning …", not the
    // last census's stale "N of M".
    setScanActivity(requestedRoots.value(0, confirmed.value(0)), 0, 0, QStringLiteral("discovering"));
    scanFolderProgress(0, 0, {});
    setScanning(true); // shelving
    if (m_watcher)
        m_watcher->refresh();
    const auto personal = m_index ? m_index->personalPaths() : m_config->personalPaths();
    m_scanner->publishConfirmed(confirmed, m_config->scanIgnore(), overrides, extraRows, personal,
                                requestedRoots, m_downloadsRootPath, importRoot, m_folderScanRoot);
}

void VaultLibrary::ensureDownloadsRoot()
{
    if (!m_config || !m_downloadsRoot || m_downloadsRootPath.isEmpty())
        return;
    // Only add the synthetic root if downloads actually exist — a fresh profile
    // with no downloads shows an empty Vault, not a phantom trusted root.
    if (!m_downloadsRoot->hasContainerDownloads())
        return;
    if (m_config->hasRoot(m_downloadsRootPath))
        return; // already known (confirmed, or hidden from a prior remove)
    m_config->addSyntheticRoot(m_downloadsRootPath);
    // Publish immediately so the downloads root is "already present on first Vault
    // open if downloads exist" — no card, no confirm step.
    publishAllConfirmed();
}

void VaultLibrary::removeDownloadsRoot()
{
    if (!m_config || m_downloadsRootPath.isEmpty() || !m_config->hasRoot(m_downloadsRootPath))
        return;
    // The chip's remove HIDES the synthetic root — never deletes. The files +
    // transfer history on the Downloads lane are untouched. A re-publish without
    // the synthetic rows drops them from the index.
    m_config->setRootHidden(m_downloadsRootPath, true);
    publishAllConfirmed();
}

void VaultLibrary::setDownloadsRoot(VaultDownloadsRoot* root, const QString& path)
{
    if (m_downloadsRoot)
        disconnect(m_downloadsRoot, &VaultDownloadsRoot::changed, this, &VaultLibrary::refreshDownloads);
    m_downloadsRoot = root;
    m_downloadsRootPath = normPath(path);
    if (root)
        connect(root, &VaultDownloadsRoot::changed, this, &VaultLibrary::refreshDownloads);
}

void VaultLibrary::refreshDownloads()
{
    if (!m_config || !m_downloadsRoot || m_downloadsRootPath.isEmpty()) return;
    if (!m_config->hasRoot(m_downloadsRootPath)) {
        if (!m_downloadsRoot->hasContainerDownloads()) return;
        m_config->addSyntheticRoot(m_downloadsRootPath);
    }
    publishAllConfirmed();
}

bool VaultLibrary::immersive() const
{
    if (m_watcher)
        return m_watcher->immersive();
    return m_scanner ? m_scanner->applySuspended() : false;
}

void VaultLibrary::setImmersive(bool on)
{
    const bool changed = immersive() != on;
    if (m_watcher)
        m_watcher->setImmersive(on);
    if (m_scanner)
        m_scanner->setApplySuspended(on);
    if (changed)
        emit immersiveChanged();
}

void VaultLibrary::onWatcherLanded(int count)
{
    if (count <= 0)
        return;
    ++m_arrivalTick; // the door's pulse clock — monotone, no counts (spec §3)
    emit liveArrival();
}

void VaultLibrary::onWatcherNewKind(const QString& root, const QVariantList& slices)
{
    // A landing too — the door pulses for any live-shelf arrival, card or not.
    ++m_arrivalTick;
    emit liveArrival();

    // One card at a time (S11 law): a scan in flight or a card already up defers this
    // arrival's card to the next rescan — never a second card on top.
    if (m_scanning || cardVisible() || !m_selectionRoot.isEmpty() || slices.isEmpty())
        return;
    m_candidate = slices;
    m_candidateRoot = root;
    emit candidateChanged();
}

void VaultLibrary::onRootAvailabilityChanged(const QString& root, bool available)
{
    if (!m_index)
        return;

    if (!available) {
        // The root is gone: preserve every row and every progress identity in place.
        m_index->markRootAway(root, true);
        return;
    }

    // A root returned. Keep the old rows away until a successful silent rescan replaces them;
    // a rename that happened while the drive was absent must flow through VaultIdentity first.
    m_pendingReviveRoots.insert(normPath(root));
    maybePublishPendingRevives();
}

void VaultLibrary::maybePublishPendingRevives()
{
    if (m_pendingReviveRoots.isEmpty() || m_scanning || cardVisible()
        || m_revivalRescanInFlight)
        return;
    m_revivalRescanInFlight = true;
    publishAllConfirmed();
}

void VaultLibrary::setStorageAccessGranted(bool granted)
{
    const bool wasDenied = VaultScanner::storageAccessDenied();
    VaultScanner::setStorageAccessDenied(!granted);
    if (!m_index || !m_config || wasDenied == !granted)
        return;
    if (!granted) {
        cancelDuplicateImport();
        // Permission off is not "files deleted": keep every row, mark the roots away.
        for (const QVariant& r : m_config->roots()) {
            const QVariantMap m = r.toMap();
            if (m.value(QStringLiteral("synthetic")).toBool() || !m.value(QStringLiteral("confirmed")).toBool())
                continue;
            const QString path = m.value(QStringLiteral("path")).toString();
            if (!VaultLocation::isContentUri(path))
                m_index->markRootAway(path, true);
        }
        return;
    }
    rescanDegradedRoots(); // returned roots are still marked away, so this rescans them
}

void VaultLibrary::rescanDegradedRoots()
{
    if (!m_scanner || !m_config || !m_watcher)
        return;
    if (VaultScanner::storageAccessDenied())
        return; // access is off: roots stay away until it is granted again
    if (m_scanning || !m_folderScanRoot.isEmpty() || cardVisible())
        return; // never interrupt a live scan or a card already up

    // Re-arm the watches first (a transient failure may already be gone — QFSW limits
    // lift, a network share reconnects).
    m_watcher->refresh();

    // Probe every confirmed root. A genuinely away drive is marked in place; a returned drive is
    // rescanned while its rows remain away so aliases/progress are reconciled. Watcher-only
    // degradation still gets the existing silent rescan fallback, but only when the root exists.
    bool anyRescan = false;
    const QVariantList roots = m_config->roots();
    for (const QVariant& r : roots) {
        const QVariantMap m = r.toMap();
        if (!m.value(QStringLiteral("confirmed")).toBool())
            continue;
        const QString path = m.value(QStringLiteral("path")).toString();
        const bool exists = QDir(path).exists();
        if (!exists) {
            m_index->markRootAway(path, true);
            continue;
        }
        const QList<VaultIndex::FileRow> rows = m_index->rowsForRoot(path);
        const bool revived = !rows.isEmpty() && rows.first().away;
        if (revived || m_watcher->isRootDegraded(path))
            anyRescan = true;
    }
    if (!anyRescan)
        return;

    // Silent rescan of the UNION (publishAllConfirmed folds every confirmed user root +
    // the synthetic downloads root's derived rows, Slice 18). No card rises — a confirmed
    // root's rescan is silent by design; the door shows the quiet gold dot while it runs.
    publishAllConfirmed();
}

bool VaultLibrary::rescanRoot(const QString& path, bool showProgress)
{
    if (!m_scanner || !m_config || (showProgress && (scanning() || !m_folderScanRoot.isEmpty())))
        return false;
    // Only a KNOWN, publishable root: confirmed or synthetic, not hidden. A stray path is
    // a no-op — this is a rail verb, not an add-folder side channel.
    const QString n = normPath(path);
    if (!m_config->hasRoot(n) || m_config->isRootHidden(n)
        || !(m_config->isRootConfirmed(n) || m_config->isSyntheticRoot(n))) {
        return false;
    }
    if (showProgress) {
        beginFolderScan(n, true);
        emit folderImportStarted(n, {}, {});
    }
    // A rail rescan visits only the requested owner; its siblings stay published.
    publishAllConfirmed({n});
    return true;
}

void VaultLibrary::forgetRoot(const QString& path)
{
    if (!m_scanner || !m_config)
        return;
    const QString n = normPath(path);
    if (!m_config->hasRoot(n) || m_config->isRootHidden(n))
        return;
    // The synthetic downloads root's files belong to the Downloads lane — forgetting it
    // takes the reversible hide (the S9 chip remove), never the true delete that would
    // drop the config row remembering that ownership.
    if (m_config->isSyntheticRoot(n)) {
        removeDownloadsRoot();
        return;
    }
    // A user root: true delete of the CONFIG row (VaultConfig::removeRootCompletely,
    // exposed by VaultConfig.h for exactly this affordance), then the union republish —
    // the forgotten root's census is no longer in the confirmed list, so its rows drop,
    // while every surviving root's rows + identity state come through untouched. Files
    // on disk are never touched by either half.
    m_config->removeRootCompletely(n);
    if (m_config->hasRoot(n)) return;
    if (m_index) m_index->forgetScanVolume(n);
    m_offeredThisRun.remove(n);
    m_pendingReviveRoots.remove(n);
    publishAllConfirmed();
}

QStringList VaultLibrary::scanIgnore() const
{
    return m_config ? m_config->scanIgnore() : QStringList();
}

void VaultLibrary::setScanIgnore(const QStringList& needles)
{
    if (!m_config || !m_scanner)
        return;
    m_config->setScanIgnore(needles);
    // The needle layer threads through every walk; republish so the shelves reflect the
    // edit now (durable rows drop for excluded folders) instead of waiting for the next
    // unrelated confirm/watcher scan.
    publishAllConfirmed();
}

void VaultLibrary::dismissCard()
{
    m_candidate.clear();
    m_candidateRoot.clear();
    emit candidateChanged();
    maybePublishPendingRevives();
}

void VaultLibrary::cancelScan()
{
    cancelDuplicateImport();
    if (m_scanPhase == QLatin1String("catalogue") && m_scanning) {
        clearMangaImport();
        setScanning(false);
        emit indexingCancelled();
        return;
    }
    clearMangaImport();
    if (m_publishAfterPolicy) {
        m_publishAfterPolicy = false;
        setScanning(false);
        setFirstFolderIndexing(false);
        emit indexingCancelled();
        return;
    }
    if (m_scanner)
        m_scanner->cancel();
}
