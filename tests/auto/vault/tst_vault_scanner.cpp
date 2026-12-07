// tst_vault_scanner — Slice 4 census + Slice 11 publication seam. Proves
// VaultScanner: the pure census (buildScan) over the fixture tree; the
// generation-guarded candidate DELIVERY (applyResult now emits the card model and
// does NOT publish); the confirm-triggered aggregate PUBLISH (applyPublish) that
// unions every confirmed root in one transactional replace — so adding a second
// root never wipes the first (Hazard-1) and a failed/aborted publish never signals
// "new truth landed" (Hazard-2); plus a light async smoke of the threaded
// scanRoot()/publishConfirmed() wrappers. Heavy correctness is synchronous
// (deterministic); only the thread wrappers are exercised async. GUILESS;
// QTemporaryDir index + identity per run.

#include "engine/VaultScanner.h"
#include "engine/VaultInterpretation.h"
#include "engine/VaultWatcher.h"
#include "engine/VaultConfig.h"

#include <QDir>
#include <QDateTime>
#include <QElapsedTimer>
#include <QScopeGuard>
#include <QFile>
#include <QFileSystemWatcher>
#include <QMap>
#include <QSignalSpy>
#include <QSemaphore>
#include <QTemporaryDir>
#include <QThreadPool>
#include <QVariantMap>
#include <QtTest>
#include <QtConcurrent>

#include <memory>
#include <algorithm>

namespace {
QString writeMediaFile(const QString& dir, const QString& name);
}

class tst_vault_scanner : public QObject
{
    Q_OBJECT

private:
    static QString mixedRoot()
    {
        return QStringLiteral(VAULT_FIXTURES_DIR) + QStringLiteral("/mixed-root");
    }
    // mixed-root shelves 10 dominant-kind files: Berserk (3 comic) + Dune (2
    // book) + The Sopranos (3 video across 2 seasons) + SAMPLE (1 video) +
    // loose (1 comic); 5 kind-pure slices, no leftovers.
    static constexpr int kExpectedItems = 10;
    static constexpr int kExpectedSlices = 5;
    // A SECOND root for the multi-root publish tests: real/ holds one loose book.
    static QString realRoot()
    {
        return QStringLiteral(VAULT_FIXTURES_DIR) + QStringLiteral("/real");
    }
    static constexpr int kRealItems = 1; // tiny-book.epub
    // A mixed LEAF (Akira: 2 comic + 1 book leftover) for the chip-reassignment tests.
    static QString mixedLeafRoot()
    {
        return QStringLiteral(VAULT_FIXTURES_DIR) + QStringLiteral("/mixed-leaf");
    }
    // Mirror VaultConfig::norm so a test override keys the same way buildScan looks it up.
    static QString normForTest(const QString& p)
    {
        QString n = QDir::cleanPath(p);
#ifdef Q_OS_WIN
        n = n.toLower();
#endif
        return n;
    }
    static QString subtreeEndingWith(const QVariantList& slices, const QString& suffix)
    {
        for (const QVariant& v : slices) {
            const QString s = v.toMap().value(QStringLiteral("subtreePath")).toString();
            if (s.endsWith(suffix))
                return s;
        }
        return QString();
    }

private slots:
    void real_release_names_keep_nested_shows_separate();
    void real_episode_numbering_is_recognized();
    void seasonFolderUsesTheatreCatalogueOrder();
    void groupsNamedEpisodeContainersAndArcFolders();
    void watcher_preserves_overlapping_download_identity();
    void build_scan_produces_expected_census();
    void shared_book_folder_keeps_individual_title_groups();
    void book_pdf_group_does_not_adopt_container_identity();
    void watcher_book_arrivals_match_scanner_groups();
    // ── Vault ux uplift S16: the census year the cleaner stripped is captured ──
    void build_scan_derives_parsed_year_from_raw_folder_name();
    void build_scan_enriches_slice_model();
    void override_reassigns_mixed_leaf_to_present_kind();
    void override_relabels_folder_to_absent_kind();
    void build_scan_precancelled_is_cancelled();
    void apply_result_delivers_candidate_without_publishing();
    void apply_result_cancelled_delivers_cancelled_flag();
    void immersive_defers_candidate_delivery_until_resume();
    void immersive_defers_publish_commit_until_resume();
    void publish_confirmed_publishes_aggregate();
    void publish_confirmed_multi_root_does_not_wipe_first();
    void publish_confirmed_cancelled_aborts_without_publishing();
    void generation_guard_drops_stale_publish();
    void scan_root_async_delivers_candidate_only();
    void publish_confirmed_async_populates_index();
    void progressiveImportReportsOnlyNewCopyRelationships();
    void releaseImportDefersArchivesAndPreservesIndexedRows();
    void numberedMangaReviewKeepsPhysicalSeriesSeparate();
    void completesSeriesBeforeScanningSibling();
    void numberedImageFoldersEnterMangaReviewAsChaptersAndRanges();
    void imageChapterImportPublishesTheFirstAndBatchesTheRest();
    void numberedMangaVolumesEnterReviewWithoutBundlingMultipleVolumes();
    void chapterArchivesWithVolumeContextStayInOneSeries();
    void activeImportCommitsOpenableRowsAndResumesAfterCancellation();
    void progressiveRescanKeepsOldRowsUntilHealthyCoverage();
    void progressiveRescanDoesNotAdoptAnotherVolume();
    void unboundLegacyRootKeepsOldRowsUntilARealAnchor();
    void progressiveRescanTransfersUniqueSameRootRename();
    void activeDirectoryCommitsInBoundedBatches();
    void targetedParentRescanLeavesNestedOwnerAlone();
    void incompleteBranchAllowsReadableSiblingPublication();

    void large_publish_keeps_owner_event_loop_active();
    void newer_personal_choices_supersede_a_ready_publication();
    void watcher_census_waits_off_thread_and_discards_old_choices();
    void buffered_rescan_runs_after();
    void publish_missing_root_preserves_rows_and_revives();
    void scanner_rename_reattaches_same_id_and_progress();
    // ── Slice 15: the live-shelf watcher (VaultWatcher) ──
    void watcher_touch_files_upserts_exact_arrival_set();
    void watcher_marks_missing_row_away_and_preserves_unchanged_facts();
    void watcher_same_path_material_replacement_keeps_one_physical_row();
    void watcher_nested_file_in_existing_subfolder_is_seen();
    void watcher_new_subfolder_is_watched_before_later_file_arrival();
    void watcher_create_then_fill_during_tree_walk_is_not_missed();
    void watcher_refresh_does_not_replay_active_tree_walk();
    void watcher_probe_does_not_rewalk_completed_tree();
    void watcher_directory_cap_marks_root_degraded();
    void watcher_new_kind_raises_card_and_lands();
    void watcher_override_law_raises_card_for_known_kind_arrival();
    void watcher_degraded_flag_on_failed_watch_and_recovers();
};

void tst_vault_scanner::numberedImageFoldersEnterMangaReviewAsChaptersAndRanges()
{
    QTemporaryDir temp;
    QVERIFY(temp.isValid());
    const auto series = temp.filePath(QStringLiteral("Naruto Manga"));
    const auto bundle = series + QStringLiteral("/001-007");
    const auto chapter = series + QStringLiteral("/Chapter 8");
    const auto labelled = series + QStringLiteral("/Volume TBD - Naruto 830");
    const auto unrelated = series + QStringLiteral("/Volume TBD - Bleach 830");
    QCOMPARE(VaultInterpretation::mangaChapterFolder(labelled).seriesTitle, QStringLiteral("Naruto"));
    QCOMPARE(VaultInterpretation::mangaChapterFolder(labelled).chapter, QStringLiteral("830"));
    QVERIFY(VaultInterpretation::mangaChapterFolder(unrelated).seriesTitle != QStringLiteral("Naruto"));
    const auto packaged = temp.filePath(QStringLiteral(
        "[AnimeRG] One Piece [Ch. 001-824] [Complete] [MangaStream] [JRR]/Volume TBD - One Piece 830"));
    const auto ordinary = QFileInfo(packaged).dir().filePath(QStringLiteral("One Piece Chapter 830"));
    const auto bundledChapter = VaultInterpretation::mangaChapterFolder(packaged);
    QCOMPARE(bundledChapter.seriesTitle, VaultInterpretation::mangaChapterFolder(ordinary).seriesTitle);
    QCOMPARE(bundledChapter.seriesTitle.toCaseFolded(), QStringLiteral("one piece"));
    QCOMPARE(bundledChapter.chapter, QStringLiteral("830"));
    QCOMPARE(bundledChapter.seriesPath, VaultInterpretation::mangaChapterFolder(ordinary).seriesPath);
    const auto photos = temp.filePath(QStringLiteral("Photos"));
    for (const auto& folder : {bundle, chapter, photos}) {
        QVERIFY(QDir().mkpath(folder));
        QVERIFY(!writeMediaFile(folder, QStringLiteral("01.png")).isEmpty());
        QVERIFY(!writeMediaFile(folder, QStringLiteral("02.png")).isEmpty());
    }

    QVariantList review;
    const auto result = VaultScanner::buildScan(temp.path(), {}, 1, {}, {}, {}, {}, {}, true, &review);
    QCOMPARE(review.size(), 1);
    const auto group = review.constFirst().toMap();
    QCOMPARE(group.value(QStringLiteral("title")).toString(), QStringLiteral("Naruto"));
    QCOMPARE(group.value(QStringLiteral("numbers")).toStringList(), QStringList({QStringLiteral("001"), QStringLiteral("8")}));

    const auto key = group.value(QStringLiteral("key")).toString();
    QCOMPARE(result.rows.size(), 2);
    QSet<QString> paths;
    for (const auto& row : result.rows) {
        paths.insert(row.path);
        QCOMPARE(row.kind, QStringLiteral("comic"));
        QCOMPARE(row.groupKey, key);
    }
    QCOMPARE(paths, QSet<QString>({bundle, chapter}));

    QTemporaryDir state;
    QVERIFY(state.isValid());
    VaultIndex index(state.filePath(QStringLiteral("index.sqlite")));
    VaultIdentity identity(state.path());
    VaultScanner scanner(&index, &identity);
    scanner.nextGeneration();
    scanner.applyPublish({result}, scanner.currentGeneration());
    QCOMPARE(index.itemCount(), 2);
    const auto before = index.rowsForPath(chapter);
    QCOMPARE(before.size(), 1);
    QVERIFY(index.markRootAway(temp.path(), true));
    VaultWatcher watcher(&index, &identity, nullptr);
    watcher.setDeferComicArchives(true);
    watcher.processRoot(temp.path(), {}, {});
    QCOMPARE(index.itemCount(), 2);
    const auto after = index.rowsForPath(chapter);
    QCOMPARE(after.size(), 1);
    QCOMPARE(after.constFirst().id, before.constFirst().id);
    QVERIFY(!after.constFirst().away);
}

void tst_vault_scanner::imageChapterImportPublishesTheFirstAndBatchesTheRest()
{
    QTemporaryDir temp;
    QVERIFY(temp.isValid());
    const auto root = temp.filePath(QStringLiteral("Bleach"));
    constexpr int chapterCount = 16;
    for (int chapter = 1; chapter <= chapterCount; ++chapter) {
        const auto path = root + QStringLiteral("/Chapter %1").arg(chapter);
        QVERIFY(QDir().mkpath(path));
        QVERIFY(!writeMediaFile(path, QStringLiteral("01.png")).isEmpty());
    }
    VaultIndex index(temp.filePath(QStringLiteral("index.sqlite")));
    VaultIdentity identity(temp.path());
    VaultScanner scanner(&index, &identity);
    scanner.setDeferComicArchives(true);
    QList<qsizetype> batches;
    connect(&scanner, &VaultScanner::scanBatchPublished, this, [&](const QList<VaultIndex::FileRow>& rows) {
        batches.append(rows.size());
    });
    QSignalSpy titleProgress(&scanner, &VaultScanner::titleProgressChanged);
    QSignalSpy progress(&scanner, &VaultScanner::progress);
    QSignalSpy published(&scanner, &VaultScanner::publicationFinished);
    scanner.publishConfirmed({root}, {}, {}, {}, {}, {root}, {}, root);
    QTRY_COMPARE(published.size(), 1);
    QVERIFY(published.first().at(0).toBool());
    QCOMPARE(index.itemCount(), chapterCount);
    QVERIFY(!batches.isEmpty());
    QCOMPARE(batches.first(), 1);
    QVERIFY(batches.size() < chapterCount);
    QVERIFY(!progress.isEmpty());
    QCOMPARE(progress.last().at(1).toInt(), chapterCount);
    QCOMPARE(progress.last().at(2).toInt(), chapterCount);
    const auto title = index.rowsForKind(QStringLiteral("comic")).first().groupKey;
    bool sawPartial = false;
    bool totalKnown = false;
    int lastDone = -1;
    for (const auto& signal : titleProgress) {
        const auto changes = signal.first().toMap();
        if (!changes.contains(title)) continue;
        const auto counts = changes.value(title).toMap();
        if (counts.contains(QStringLiteral("total"))) {
            QCOMPARE(counts.value(QStringLiteral("total")).toInt(), chapterCount);
            totalKnown = true;
        } else {
            QVERIFY(!totalKnown);
        }
        const int done = counts.value(QStringLiteral("done")).toInt();
        QVERIFY(done >= lastDone && done <= chapterCount);
        sawPartial |= done > 0 && done < chapterCount;
        lastDone = done;
    }
    QVERIFY(sawPartial && totalKnown);
    QCOMPARE(lastDone, chapterCount);
}

void tst_vault_scanner::chapterArchivesWithVolumeContextStayInOneSeries()
{
    QTemporaryDir temp;
    QVERIFY(temp.isValid());
    const auto series = temp.filePath(QStringLiteral("Boku Dake ga Inai Machi"));
    const auto unrelated = temp.filePath(QStringLiteral("Another Series"));
    QVERIFY(QDir().mkpath(series) && QDir().mkpath(unrelated));
    const auto folder = QStringLiteral("Boku dake ga Inai Machi_");
    const auto simple = writeMediaFile(series, folder + QStringLiteral("c01.cbz"));
    const auto volume = writeMediaFile(series, folder + QStringLiteral("c16_v03.cbz"));
    const auto revised = writeMediaFile(series, folder + QStringLiteral("c34v2_v06.cbz"));
    const auto misplaced = writeMediaFile(unrelated, folder + QStringLiteral("c20_v04.cbz"));
    for (const auto& file : {simple, volume, revised, misplaced}) QVERIFY(!file.isEmpty());
    const auto key = VaultScanner::numberedMangaKey(simple);
    QVERIFY(key.startsWith(QLatin1String("manga::")));
    QCOMPARE(VaultScanner::mangaImportArchiveKey(volume), key);
    QCOMPARE(VaultScanner::mangaImportArchiveKey(revised), key);
    QVERIFY(VaultScanner::numberedMangaKey(misplaced).isEmpty());
    QCOMPARE(VaultInterpretation::readingUnits(volume).chapter, QStringLiteral("16"));
    const auto repaired = VaultInterpretation::readingUnits(revised);
    QCOMPARE(repaired.chapter, QStringLiteral("34"));
    QCOMPARE(repaired.volume, QStringLiteral("06"));
    QVERIFY(VaultInterpretation::mangaVolumeArchive(revised).number.isEmpty());

    QVariantList review;
    const auto result = VaultScanner::buildScan(series, {}, 1, {}, {}, {}, {}, {}, true, &review);
    QCOMPARE(review.size(), 1);
    const auto candidate = review.constFirst().toMap();
    QCOMPARE(candidate.value(QStringLiteral("title")).toString().toCaseFolded(),
             QStringLiteral("boku dake ga inai machi"));
    QCOMPARE(candidate.value(QStringLiteral("numbers")).toStringList().size(), 3);
    QCOMPARE(result.rows.size(), 3);
    for (const auto& row : result.rows) QCOMPARE(row.groupKey, key);
}

void tst_vault_scanner::numberedMangaVolumesEnterReviewWithoutBundlingMultipleVolumes()
{
    QTemporaryDir temp;
    QVERIFY(temp.isValid());
    const auto series = temp.filePath(QStringLiteral("One Piece"));
    QVERIFY(QDir().mkpath(series));
    const auto first = writeMediaFile(series, QStringLiteral("One Piece v01.cbz"));
    const auto fourth = writeMediaFile(series, QStringLiteral("v04.cbz"));
    QVERIFY(!first.isEmpty() && !fourth.isEmpty());
    QVERIFY(!writeMediaFile(series, QStringLiteral("One Piece v01-v03.cbz")).isEmpty());
    QVERIFY(!writeMediaFile(series, QStringLiteral("One Piece Issue 4.cbz")).isEmpty());

    QVariantList review;
    const auto result = VaultScanner::buildScan(temp.path(), {}, 1, {}, {}, {}, {}, {}, true, &review);
    QCOMPARE(review.size(), 1);
    const auto group = review.constFirst().toMap();
    const auto key = group.value(QStringLiteral("key")).toString();
    QCOMPARE(group.value(QStringLiteral("title")).toString(), QStringLiteral("One Piece"));
    auto numbers = group.value(QStringLiteral("numbers")).toStringList();
    numbers.sort();
    QCOMPARE(numbers, QStringList({QStringLiteral("01"), QStringLiteral("04")}));

    QSet<QString> paths;
    for (const auto& row : result.rows) {
        QCOMPARE(row.groupKey, key);
        paths.insert(row.path);
    }
    QCOMPARE(paths, QSet<QString>({first, fourth}));
}

void tst_vault_scanner::shared_book_folder_keeps_individual_title_groups()
{
    QTemporaryDir temp;
    QVERIFY(temp.isValid());
    const QString root = temp.path() + QStringLiteral("/library");
    const QString shared = root + QStringLiteral("/Books/Fantasy (2020)");
    QVERIFY(QDir().mkpath(shared));
    const QString first = writeMediaFile(shared, QStringLiteral("Dune (1965).epub"));
    const QString second = writeMediaFile(shared, QStringLiteral("The Hobbit (1937).epub"));
    QVERIFY(!first.isEmpty());
    QVERIFY(!second.isEmpty());

    const auto scan = VaultScanner::buildScan(root, {}, 1, {});
    QCOMPARE(scan.rows.size(), 2);
    QSet<QString> groups;
    VaultIndex index(temp.path() + QStringLiteral("/index.sqlite"));
    VaultIdentity identity(temp.path());
    VaultScanner scanner(&index, &identity);
    const quint64 generation = scanner.nextGeneration();
    scanner.applyPublish({scan}, generation);
    for (const auto& row : index.rowsForKind(QStringLiteral("book"))) {
        groups.insert(row.groupKey);
        QCOMPARE(row.groupKey, row.path);
        QCOMPARE(row.subtreePath, row.path);
        QCOMPARE(row.rootPath, root);
        QCOMPARE(row.groupTitle, row.displayTitle);
        QCOMPARE(row.groupTitle, row.path == first ? QStringLiteral("Dune")
                                                   : QStringLiteral("The Hobbit"));
        QCOMPARE(row.parsedYear, row.path == first ? 1965 : 1937);
        QCOMPARE(row.id, identity.idForFile(row.path, row.size, row.mtimeMs));
        const auto files = index.filesInSubtree(row.subtreePath);
        QCOMPARE(files.size(), 1);
        QCOMPARE(files.first().toMap().value(QStringLiteral("path")).toString(), row.path);
    }
    QCOMPARE(groups.size(), 2);
    // Admission still describes the physical folder, independently of title groups.
    QCOMPARE(scan.sliceModel.size(), 1);
    QCOMPARE(scan.sliceModel.first().toMap().value(QStringLiteral("count")).toInt(), 2);
}

void tst_vault_scanner::book_pdf_group_does_not_adopt_container_identity()
{
    QTemporaryDir temp;
    QVERIFY(temp.isValid());
    const QString shared = temp.path() + QStringLiteral("/Books/Fantasy (2020)");
    QVERIFY(QDir().mkpath(shared));
    const QString path = writeMediaFile(shared, QStringLiteral("document.pdf"));
    QVERIFY(!path.isEmpty());
    const auto scan = VaultScanner::buildScan(temp.path(), {}, 1, {});
    QCOMPARE(scan.rows.size(), 1);
    const auto& row = scan.rows.first();
    QCOMPARE(row.kind, QStringLiteral("book"));
    QCOMPARE(row.groupKey, path);
    QCOMPARE(row.subtreePath, path);
    QCOMPARE(row.groupTitle, QStringLiteral("document"));
    QCOMPARE(row.parsedYear, 0);
    QVERIFY(row.embeddedTitle.isEmpty());
    QVERIFY(row.identityId.isEmpty());
    QVERIFY(row.identityTitle.isEmpty());
}

void tst_vault_scanner::watcher_book_arrivals_match_scanner_groups()
{
    QTemporaryDir temp;
    QVERIFY(temp.isValid());
    const QString root = temp.path() + QStringLiteral("/library");
    const QString shared = root + QStringLiteral("/Books/Fantasy (2020)");
    QVERIFY(QDir().mkpath(shared));
    const QString first = writeMediaFile(shared, QStringLiteral("Dune (1965).epub"));
    QVERIFY(!first.isEmpty());
    VaultIndex index(temp.path() + QStringLiteral("/index.sqlite"));
    VaultIdentity identity(temp.path());
    VaultScanner scanner(&index, &identity);
    const quint64 generation = scanner.nextGeneration();
    scanner.applyPublish({VaultScanner::buildScan(root, {}, generation, {})}, generation);
    const auto previous = index.rowsForPath(first);
    QCOMPARE(previous.size(), 1);
    const QString second = writeMediaFile(shared, QStringLiteral("The Hobbit (1937).epub"));
    QVERIFY(!second.isEmpty());
    VaultWatcher watcher(&index, &identity, nullptr);
    QCOMPARE(watcher.processRoot(root, {}, {}).landedCount, 1);
    const auto scan = VaultScanner::buildScan(root, {}, generation, {});
    QCOMPARE(scan.rows.size(), 2);
    for (const auto& expected : scan.rows) {
        const auto rows = index.rowsForPath(expected.path);
        QCOMPARE(rows.size(), 1);
        const auto& actual = rows.first();
        QCOMPARE(actual.groupKey, expected.groupKey);
        QCOMPARE(actual.subtreePath, expected.subtreePath);
        QCOMPARE(actual.groupTitle, expected.groupTitle);
        QCOMPARE(actual.parsedYear, expected.parsedYear);
        QCOMPARE(actual.rootPath, expected.rootPath);
        QCOMPARE(actual.displayTitle, expected.displayTitle);
        QCOMPARE(actual.subfolder, expected.subfolder);
        QCOMPARE(actual.id, identity.idForFile(expected.path, expected.size, expected.mtimeMs));
    }
    QCOMPARE(index.rowsForPath(first).first().id, previous.first().id);
    QCOMPARE(index.rowsForPath(first).first().groupKey, previous.first().groupKey);
    QVERIFY(index.rowsForPath(first).first().groupKey != index.rowsForPath(second).first().groupKey);
    QCOMPARE(watcher.processRoot(root, {}, {}).landedCount, 0);
}

void tst_vault_scanner::seasonFolderUsesTheatreCatalogueOrder()
{
    QTemporaryDir tmp;
    const auto root = tmp.filePath(QStringLiteral("(1992 - 1995) Batman - The Animated Series"));
    const auto season = root + QStringLiteral("/Episodes/Season 1");
    QVERIFY(QDir().mkpath(season));
    const auto file = writeMediaFile(season, QStringLiteral("02. Christmas with the Joker.avi"));
    const auto scan = VaultScanner::buildScan(root, {}, 1, nullptr);
    QCOMPARE(scan.rows.size(), 1);
    QCOMPARE(scan.rows.first().groupKey, root);
    QCOMPARE(scan.rows.first().parsedYear, 1992);
    const QString id = QStringLiteral("tt0103359");
    auto video = [&](int episode, QString title) {
        return QVariantMap{{"id", id + QStringLiteral(":1:") + QString::number(episode)},
                           {"season", 1}, {"episode", episode}, {"name", title}};
    };
    const auto catalogue = VaultKit::EpisodeCatalogue::fromVideos(id, {
        video(2, "On Leather Wings"), video(38, "Christmas with the Joker"),
        video(1, "Pilot"), video(3, "Pilot"),
        QVariantMap{{"id", "tt999:1:4"}, {"season", 1}, {"episode", 4}, {"name", "Other work"}}
    });
    const auto show = QStringLiteral("Batman: The Animated Series");
    QCOMPARE(catalogue.matchFile(file, show).value("episode").toInt(), 38);
    QCOMPARE(catalogue.matchFile("01. On Leather Wings.avi", show).value("episode").toInt(), 2);
    QVERIFY(catalogue.matchFile("01. Pilot.avi", show).isEmpty());
    QVERIFY(catalogue.matchFile("02. Other work.avi", show).isEmpty());
    QVERIFY(catalogue.matchFile("S01E02 - Christmas with the Joker.avi", show).isEmpty());
    QVERIFY(catalogue.matchFile("Other Show S01E02.avi", show).isEmpty());
}

void tst_vault_scanner::groupsNamedEpisodeContainersAndArcFolders()
{
    QTemporaryDir temp;
    QVERIFY(temp.isValid());
    const auto angel = temp.filePath(QStringLiteral("Angel Beats (Dual Audio)"));
    const auto episodes = angel + QStringLiteral("/Episodes");
    const auto hunter = temp.filePath(QStringLiteral("Hunter X Hunter (2011)"));
    const auto arc1 = hunter + QStringLiteral("/S1-Hunter Exam arc");
    const auto arc2 = hunter + QStringLiteral("/S2-Zoldyck family arc");
    QVERIFY(QDir().mkpath(episodes));
    QVERIFY(QDir().mkpath(arc1));
    QVERIFY(QDir().mkpath(arc2));

    const auto first = writeMediaFile(episodes, QStringLiteral("Episode 1 - Departure.mkv"));
    const auto special = writeMediaFile(episodes, QStringLiteral("Episode 4.5 - Stairway to Heaven (OVA).mp4"));
    const auto numbered = writeMediaFile(episodes, QStringLiteral("2. Next Chapter.avi"));
    const auto hunterFirst = writeMediaFile(arc1, QStringLiteral("Hunter x Hunter 1.mkv"));
    const auto hunterNext = writeMediaFile(arc2, QStringLiteral("Hunter x Hunter 22.mkv"));
    const auto unrelated = writeMediaFile(arc2, QStringLiteral("Other Show 1.mkv"));
    QVERIFY(!first.isEmpty() && !special.isEmpty() && !numbered.isEmpty()
            && !hunterFirst.isEmpty() && !hunterNext.isEmpty() && !unrelated.isEmpty());

    const auto scan = VaultScanner::buildScan(temp.path(), {}, 1, nullptr);
    QCOMPARE(scan.rows.size(), 6);
    for (const auto& row : scan.rows) {
        if (row.path == first || row.path == special || row.path == numbered) {
            QCOMPARE(row.groupKey, angel);
            QCOMPARE(row.groupTitle, QStringLiteral("Angel Beats"));
        } else if (row.path == hunterFirst || row.path == hunterNext) {
            QCOMPARE(row.groupKey, hunter);
            QCOMPARE(row.groupTitle, QStringLiteral("Hunter X Hunter"));
            QCOMPARE(row.parsedYear, 2011);
        } else {
            QCOMPARE(row.path, unrelated);
            QVERIFY(row.groupKey != hunter);
        }
    }
}

void tst_vault_scanner::real_episode_numbering_is_recognized()
{
    const auto hyphenated = VaultKit::parseEpisodeNumber(QStringLiteral("Mushishi-Episode-10.mp4"));
    QVERIFY(hyphenated.matched);
    QVERIFY(hyphenated.absolute);
    QCOMPARE(hyphenated.episode, 10);
    QCOMPARE(VaultKit::episodeSeriesTitle(QStringLiteral("Mushishi-Episode-10.mp4")), QStringLiteral("Mushishi"));

    const auto withinRange = VaultKit::videoEpisodeContext(
        QStringLiteral("/Shows/Xiaolin Showdown Season 1-3/Xiaolin Showdown S2E01 Days Past.avi"));
    QVERIFY(withinRange.number.matched);
    QCOMPARE(withinRange.number.season, 2);
    const auto outsideRange = VaultKit::videoEpisodeContext(
        QStringLiteral("/Shows/Xiaolin Showdown Season 1-3/Xiaolin Showdown S4E01 Days Past.avi"));
    QVERIFY(!outsideRange.number.matched);
    QVERIFY(outsideRange.conflict);
    const auto absoluteInRange = VaultKit::videoEpisodeContext(
        QStringLiteral("/Shows/Xiaolin Showdown Season 1-3/Xiaolin Showdown Episode-13.avi"));
    QVERIFY(absoluteInRange.number.matched);
    QVERIFY(absoluteInRange.number.absolute);
    const auto worded = VaultKit::parseEpisodeNumber(
        QStringLiteral("The Sopranos Season 1 Episode 01 - Pilot.avi"));
    QVERIFY(worded.matched);
    QCOMPARE(worded.season, 1);
    QCOMPARE(worded.episode, 1);
    QCOMPARE(VaultKit::episodeSeriesTitle(
                 QStringLiteral("The Sopranos Season 1 Episode 01 - Pilot.avi")),
             QStringLiteral("The Sopranos"));
    const QString band = QStringLiteral("Band.Of.Brothers.E01.1080p.5.1Ch.BluRay.ReEnc-DeeJayAhmed.mkv");
    const auto episodeOnly = VaultKit::parseEpisodeNumber(band);
    QVERIFY(episodeOnly.matched);
    QVERIFY(episodeOnly.absolute); // the filename does not claim a season
    QCOMPARE(episodeOnly.episode, 1);
    QCOMPARE(VaultKit::episodeSeriesTitle(band), QStringLiteral("Band Of Brothers"));
    QVERIFY(!VaultKit::parseEpisodeNumber(QStringLiteral("Apollo 13 (1995).mkv")).matched);
    QVERIFY(!VaultKit::parseEpisodeNumber(QStringLiteral("2001 A Space Odyssey.mkv")).matched);
}

void tst_vault_scanner::real_release_names_keep_nested_shows_separate()
{
    QTemporaryDir temp;
    QVERIFY(temp.isValid());
    const QString root = temp.path() + QStringLiteral("/Drama");
    const QString nested = root + QStringLiteral("/The Wire/The Sopranos - The Complete Series (Season 1, 2, 3, 4, 5 & 6) + Extras");
    const QString wireSeason = root + QStringLiteral("/The Wire/The.Wire.Season.01.S01.Complete.REMASTERED.720p.WEB-DL.2CH.x265.HEVC-PSA");
    QVERIFY(QDir().mkpath(nested + QStringLiteral("/Season 1")));
    QVERIFY(QDir().mkpath(nested + QStringLiteral("/Extras")));
    QVERIFY(QDir().mkpath(wireSeason));
    const QString sopranos = writeMediaFile(nested + QStringLiteral("/Season 1"),
        QStringLiteral("The Sopranos Season 1 Episode 01 - Pilot.avi"));
    const QString wire = writeMediaFile(wireSeason,
        QStringLiteral("The.Wire.S01E01.The.Target.REMASTERED.720p.WEB-DL.2CH.x265.HEVC-PSA.mkv"));
    const QString extras = writeMediaFile(nested + QStringLiteral("/Extras"), QStringLiteral("Interview.mkv"));
    QVERIFY(!sopranos.isEmpty());
    QVERIFY(!wire.isEmpty());
    QVERIFY(!extras.isEmpty());
    const auto scan = VaultScanner::buildScan(root, {}, 1, nullptr);
    QCOMPARE(scan.rows.size(), 3);
    QString sopranosKey, wireKey;
    for (const auto& row : scan.rows) {
        if (row.path == sopranos) {
            QCOMPARE(row.groupTitle, QStringLiteral("The Sopranos"));
            QCOMPARE(row.subtreePath, nested);
            sopranosKey = row.groupKey;
        } else if (row.path == wire) {
            QCOMPARE(row.groupTitle, QStringLiteral("The Wire"));
            wireKey = row.groupKey;
        } else if (row.path == extras) {
            // An unlabelled bonus in a mixed container cannot silently become The Wire.
            QVERIFY(row.groupTitle != QStringLiteral("The Wire"));
        }
    }
    QVERIFY(!sopranosKey.isEmpty());
    QVERIFY(!wireKey.isEmpty());
    QVERIFY(sopranosKey != wireKey);

    VaultIndex index(temp.path() + QStringLiteral("/index.sqlite"));
    VaultIdentity identity(temp.path());
    VaultWatcher watcher(&index, &identity, nullptr);
    watcher.processRoot(root, {}, {});
    const auto landed = index.rowsForKind(QStringLiteral("video"));
    QCOMPARE(landed.size(), scan.rows.size());
    for (const auto& row : landed) {
        const auto source = std::find_if(scan.rows.cbegin(), scan.rows.cend(),
            [&row](const auto& other) { return other.path == row.path; });
        QVERIFY(source != scan.rows.cend());
        QCOMPARE(row.groupKey, source->groupKey);
        QCOMPARE(row.groupTitle, source->groupTitle);
    }
}

void tst_vault_scanner::build_scan_produces_expected_census()
{
    const auto r = VaultScanner::buildScan(mixedRoot(), {}, 1, {});
    QVERIFY(!r.cancelled);
    QCOMPARE(r.sliceModel.size(), kExpectedSlices);
    QCOMPARE(r.rows.size(), kExpectedItems);
    QCOMPARE(r.facts.size(), kExpectedItems);

    // A comic row and a season-nested video row are present and shaped right.
    bool sawBerserk = false, sawSeasonedVideo = false;
    for (const VaultIndex::FileRow& row : r.rows) {
        if (row.realName == QStringLiteral("Berserk v01.cbz")) {
            sawBerserk = true;
            QCOMPARE(row.kind, QStringLiteral("comic"));
            QVERIFY(row.subtreePath.endsWith(QStringLiteral("Berserk")));
            QVERIFY(row.subfolder.isEmpty());
        }
        if (row.kind == QStringLiteral("video") && row.subfolder == QStringLiteral("Season 1"))
            sawSeasonedVideo = true;
    }
    QVERIFY(sawBerserk);
    QVERIFY(sawSeasonedVideo);
}

// Vault ux uplift S16: the raw folder name's year rides the row even though the cleaner
// strips it from the title (parsedYear = the cleaner's own find, delivered so the
// identifier can match a remake against the catalogue's year filter).
void tst_vault_scanner::build_scan_derives_parsed_year_from_raw_folder_name()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const QString root = QDir::cleanPath(QDir(tmp.path()).filePath(QStringLiteral("root")));
    const QString dune = QDir(root).filePath(QStringLiteral("Dune (2021)"));
    QDir().mkpath(dune);
    QVERIFY(!writeMediaFile(dune, QStringLiteral("part2.mp4")).isEmpty());
    const QString plain = QDir(root).filePath(QStringLiteral("Blade Runner"));
    QDir().mkpath(plain);
    QVERIFY(!writeMediaFile(plain, QStringLiteral("movie.mp4")).isEmpty());

    const auto r = VaultScanner::buildScan(root, {}, 1, {});
    QVERIFY(!r.cancelled);
    bool sawDune = false;
    for (const VaultIndex::FileRow& row : r.rows) {
        if (row.realName == QStringLiteral("part2.mp4")) {
            sawDune = true;
            QCOMPARE(row.groupTitle, QStringLiteral("Dune")); // the cleaner DID strip it
            QCOMPARE(row.parsedYear, 2021);                   // but the find was captured
        }
    }
    QVERIFY(sawDune);
}

void tst_vault_scanner::build_scan_enriches_slice_model()
{
    // Thread B: every card slice carries the enrichment fields, and a season-nested
    // show reports its distinct 2nd-level subgroups as the "· N series" count.
    const auto r = VaultScanner::buildScan(mixedRoot(), {}, 1, {});
    QCOMPARE(r.sliceModel.size(), kExpectedSlices);
    for (const QVariant& v : r.sliceModel) {
        const QVariantMap m = v.toMap();
        QVERIFY(m.contains(QStringLiteral("seriesCount")));
        QVERIFY(m.contains(QStringLiteral("sample")));
        QVERIFY(m.contains(QStringLiteral("sizeBytes")));
    }
    bool sawSopranos = false;
    for (const QVariant& v : r.sliceModel) {
        const QVariantMap m = v.toMap();
        if (m.value(QStringLiteral("subtreePath")).toString().endsWith(QStringLiteral("The Sopranos"))) {
            sawSopranos = true;
            QCOMPARE(m.value(QStringLiteral("seriesCount")).toInt(), 2); // Season 1 + Season 2
            QVERIFY(!m.value(QStringLiteral("sample")).toString().isEmpty());
        }
    }
    QVERIFY(sawSopranos);
}

void tst_vault_scanner::override_reassigns_mixed_leaf_to_present_kind()
{
    // Thread A, primary case: the mixed leaf Akira (2 comic + 1 book) reassigned to books
    // → the book shelves, the two comics fall to the leftover line.
    const auto plain = VaultScanner::buildScan(mixedLeafRoot(), {}, 1, {});
    QCOMPARE(plain.sliceModel.size(), 1);
    QCOMPARE(plain.sliceModel.first().toMap().value(QStringLiteral("kind")).toString(),
             QStringLiteral("comic"));
    const QString subtree = subtreeEndingWith(plain.sliceModel, QStringLiteral("Akira"));
    QVERIFY(!subtree.isEmpty());

    QMap<QString, QString> ov;
    ov.insert(normForTest(subtree), QStringLiteral("book"));
    const auto r = VaultScanner::buildScan(mixedLeafRoot(), {}, 1, {}, ov);

    QCOMPARE(r.sliceModel.size(), 1);
    const QVariantMap sm = r.sliceModel.first().toMap();
    QCOMPARE(sm.value(QStringLiteral("kind")).toString(), QStringLiteral("book"));
    QCOMPARE(sm.value(QStringLiteral("count")).toInt(), 1);          // the one book shelves
    QCOMPARE(sm.value(QStringLiteral("leftoverCount")).toInt(), 2);  // the two comics leftover
    QCOMPARE(r.rows.size(), 3);
    int books = 0, comics = 0;
    for (const auto& row : r.rows) { books += row.kind == "book"; comics += row.kind == "comic"; }
    QCOMPARE(books, 1); QCOMPARE(comics, 2);
}

void tst_vault_scanner::override_relabels_folder_to_absent_kind()
{
    // Thread A, relabel case: Berserk (3 comics, no books) declared "book" → all three
    // shelve re-labelled as book. Proven end-to-end through the aggregate publish: the
    // item total is unchanged, only the shelf moves.
    const auto plain = VaultScanner::buildScan(mixedRoot(), {}, 1, {});
    const QString berserk = subtreeEndingWith(plain.sliceModel, QStringLiteral("Berserk"));
    QVERIFY(!berserk.isEmpty());

    QMap<QString, QString> ov;
    ov.insert(normForTest(berserk), QStringLiteral("book"));

    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    VaultIndex idx(tmp.filePath(QStringLiteral("i.sqlite")));
    VaultIdentity ident(tmp.path());
    VaultScanner sc(&idx, &ident);

    const quint64 g = sc.nextGeneration();
    sc.applyPublish({VaultScanner::buildScan(mixedRoot(), {}, g, {}, ov)}, g);

    QCOMPARE(idx.itemCount(), kExpectedItems);                    // nothing lost — reshelved
    QCOMPARE(idx.itemCountForKind(QStringLiteral("book")), 2 + 3); // Dune 2 + Berserk 3
    QCOMPARE(idx.itemCountForKind(QStringLiteral("comic")), 1);   // only the loose comic left
}

void tst_vault_scanner::build_scan_precancelled_is_cancelled()
{
    auto tok = std::make_shared<VaultKit::CancellationToken>();
    tok->cancel();
    const auto r = VaultScanner::buildScan(mixedRoot(), {}, 1, tok);
    QVERIFY(r.cancelled);
    QVERIFY(r.rows.isEmpty());
}

void tst_vault_scanner::apply_result_delivers_candidate_without_publishing()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    VaultIndex idx(tmp.filePath(QStringLiteral("i.sqlite")));
    VaultIdentity ident(tmp.path());
    VaultScanner sc(&idx, &ident);

    QSignalSpy finished(&sc, &VaultScanner::scanFinished);
    const quint64 g = sc.nextGeneration();
    const auto r = VaultScanner::buildScan(mixedRoot(), {}, g, {});
    sc.applyResult(r);

    // Delivery emits the candidate card model but does NOT publish (publication is
    // the confirm-triggered aggregate step).
    QCOMPARE(idx.itemCount(), 0);
    QCOMPARE(finished.count(), 1);
    const auto args = finished.takeFirst();
    QCOMPARE(args.at(0).toString(), mixedRoot());
    QCOMPARE(args.at(1).toList().size(), kExpectedSlices); // sliceModel
    QCOMPARE(args.at(2).toBool(), false);                  // not cancelled
}

void tst_vault_scanner::apply_result_cancelled_delivers_cancelled_flag()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    VaultIndex idx(tmp.filePath(QStringLiteral("i.sqlite")));
    VaultIdentity ident(tmp.path());
    VaultScanner sc(&idx, &ident);

    QSignalSpy finished(&sc, &VaultScanner::scanFinished);
    const quint64 g = sc.nextGeneration();
    VaultScanner::RawResult r;
    r.root = mixedRoot();
    r.generation = g;
    r.cancelled = true;
    sc.applyResult(r);

    QCOMPARE(idx.itemCount(), 0); // a cancelled census never publishes
    QCOMPARE(finished.count(), 1);
    QCOMPARE(finished.takeFirst().at(2).toBool(), true); // cancelled flag delivered
}

void tst_vault_scanner::immersive_defers_candidate_delivery_until_resume()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    VaultIndex idx(tmp.filePath(QStringLiteral("i.sqlite")));
    VaultIdentity ident(tmp.path());
    VaultScanner sc(&idx, &ident);
    QSignalSpy finished(&sc, &VaultScanner::scanFinished);
    const quint64 g = sc.nextGeneration();
    const auto r = VaultScanner::buildScan(mixedRoot(), {}, g, {});
    sc.setApplySuspended(true);
    sc.applyResult(r);
    QCOMPARE(finished.count(), 0);
    sc.setApplySuspended(false);
    QCOMPARE(finished.count(), 1);
}

void tst_vault_scanner::immersive_defers_publish_commit_until_resume()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    VaultIndex idx(tmp.filePath(QStringLiteral("i.sqlite")));
    VaultIdentity ident(tmp.path());
    VaultScanner sc(&idx, &ident);
    QSignalSpy published(&sc, &VaultScanner::indexPublished);
    const quint64 g = sc.nextGeneration();
    const auto r = VaultScanner::buildScan(mixedRoot(), {}, g, {});
    sc.setApplySuspended(true);
    sc.applyPublish({r}, g);
    QCOMPARE(idx.itemCount(), 0);
    QCOMPARE(published.count(), 0);
    sc.setApplySuspended(false);
    QCOMPARE(idx.itemCount(), kExpectedItems);
    QCOMPARE(published.count(), 1);
}

void tst_vault_scanner::publish_confirmed_publishes_aggregate()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    VaultIndex idx(tmp.filePath(QStringLiteral("i.sqlite")));
    VaultIdentity ident(tmp.path());
    VaultScanner sc(&idx, &ident);

    QSignalSpy published(&sc, &VaultScanner::indexPublished);
    const quint64 g = sc.nextGeneration();
    const auto r = VaultScanner::buildScan(mixedRoot(), {}, g, {});
    sc.applyPublish({r}, g);

    QCOMPARE(idx.itemCount(), kExpectedItems);
    QCOMPARE(idx.itemCountForKind(QStringLiteral("comic")), 4); // Berserk 3 + loose 1
    QCOMPARE(idx.itemCountForKind(QStringLiteral("book")), 2);
    QCOMPARE(idx.itemCountForKind(QStringLiteral("video")), 4); // Sopranos 3 + SAMPLE 1
    QCOMPARE(published.count(), 1);
}

void tst_vault_scanner::publish_confirmed_multi_root_does_not_wipe_first()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    VaultIndex idx(tmp.filePath(QStringLiteral("i.sqlite")));
    VaultIdentity ident(tmp.path());
    VaultScanner sc(&idx, &ident);

    // Confirm root A alone.
    const quint64 g1 = sc.nextGeneration();
    sc.applyPublish({VaultScanner::buildScan(mixedRoot(), {}, g1, {})}, g1);
    QCOMPARE(idx.itemCount(), kExpectedItems);

    // Now confirm a SECOND root: the aggregate re-censuses ALL confirmed roots and
    // publishes their union, so A must be preserved and B ADDED — never A wiped.
    const quint64 g2 = sc.nextGeneration();
    const auto a = VaultScanner::buildScan(mixedRoot(), {}, g2, {});
    const auto b = VaultScanner::buildScan(realRoot(), {}, g2, {});
    sc.applyPublish({a, b}, g2);

    QCOMPARE(idx.itemCount(), kExpectedItems + kRealItems);      // 11 — A kept, B added
    QCOMPARE(idx.itemCountForKind(QStringLiteral("comic")), 4);  // A's comics still present
    QCOMPARE(idx.itemCountForKind(QStringLiteral("book")), 2 + kRealItems); // mixed 2 + real 1
}

void tst_vault_scanner::publish_confirmed_cancelled_aborts_without_publishing()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    VaultIndex idx(tmp.filePath(QStringLiteral("i.sqlite")));
    VaultIdentity ident(tmp.path());
    VaultScanner sc(&idx, &ident);

    // Establish a published truth.
    const quint64 g1 = sc.nextGeneration();
    sc.applyPublish({VaultScanner::buildScan(mixedRoot(), {}, g1, {})}, g1);
    QCOMPARE(idx.itemCount(), kExpectedItems);

    // A later aggregate that contains a cancelled census aborts — no partial publish,
    // no indexPublished; the previous truth stands.
    QSignalSpy published(&sc, &VaultScanner::indexPublished);
    const quint64 g2 = sc.nextGeneration();
    VaultScanner::RawResult cancelled;
    cancelled.root = realRoot();
    cancelled.generation = g2;
    cancelled.cancelled = true;
    sc.applyPublish({cancelled}, g2);

    QCOMPARE(idx.itemCount(), kExpectedItems); // previous truth intact
    QCOMPARE(published.count(), 0);            // aborted publish emits nothing
}

void tst_vault_scanner::generation_guard_drops_stale_publish()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    VaultIndex idx(tmp.filePath(QStringLiteral("i.sqlite")));
    VaultIdentity ident(tmp.path());
    VaultScanner sc(&idx, &ident);

    const quint64 g1 = sc.nextGeneration();
    const auto stale = VaultScanner::buildScan(mixedRoot(), {}, g1, {});
    const quint64 g2 = sc.nextGeneration(); // a newer scan/publish supersedes g1

    sc.applyPublish({stale}, g1); // stale generation — dropped
    QCOMPARE(idx.itemCount(), 0);

    const auto fresh = VaultScanner::buildScan(mixedRoot(), {}, g2, {});
    sc.applyPublish({fresh}, g2); // current generation — publishes
    QCOMPARE(idx.itemCount(), kExpectedItems);
}

void tst_vault_scanner::scan_root_async_delivers_candidate_only()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    VaultIndex idx(tmp.filePath(QStringLiteral("i.sqlite")));
    VaultIdentity ident(tmp.path());
    VaultScanner sc(&idx, &ident);

    QSignalSpy finished(&sc, &VaultScanner::scanFinished);
    sc.scanRoot(mixedRoot());
    QVERIFY(finished.wait(10000));
    QCOMPARE(finished.count(), 1);
    QCOMPARE(idx.itemCount(), 0); // an async scan delivers a candidate; it does NOT publish
}

void tst_vault_scanner::publish_confirmed_async_populates_index()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    VaultIndex idx(tmp.filePath(QStringLiteral("i.sqlite")));
    VaultIdentity ident(tmp.path());
    VaultScanner sc(&idx, &ident);

    QSignalSpy published(&sc, &VaultScanner::indexPublished);
    // Slice 18 signature: (confirmedRoots, scanIgnore, kindOverrides, extraRows).
    sc.publishConfirmed({mixedRoot()}, {}, {}, {});
    QVERIFY(published.wait(10000));
    QCOMPARE(idx.itemCount(), kExpectedItems);
}


void tst_vault_scanner::progressiveImportReportsOnlyNewCopyRelationships()
{
    QTemporaryDir temp;
    QVERIFY(temp.isValid());
    const auto root = temp.filePath(QStringLiteral("import"));
    QVERIFY(QDir().mkpath(root));
    const auto stamp = QDateTime::fromMSecsSinceEpoch(1700000000000LL);
    const auto seed = [&](const QString& path, const QByteArray& contents) {
        QFile file(path);
        return file.open(QIODevice::WriteOnly) && file.write(contents) == contents.size()
            && file.flush() && file.setFileTime(stamp, QFileDevice::FileModificationTime);
    };
    const auto priorOriginal = temp.filePath(QStringLiteral("old.epub"));
    const auto currentOriginal = temp.filePath(QStringLiteral("original.epub"));
    const auto priorCopy = QDir(root).filePath(QStringLiteral("old copy.epub"));
    const auto currentCopy = QDir(root).filePath(QStringLiteral("new copy.epub"));
    QVERIFY(seed(priorOriginal, QByteArray("older")));
    QVERIFY(seed(priorCopy, QByteArray("older")));
    QVERIFY(seed(currentOriginal, QByteArray("book")));
    QVERIFY(seed(currentCopy, QByteArray("book")));

    VaultIndex index(temp.filePath(QStringLiteral("import.sqlite")));
    VaultIdentity identity(temp.path());
    const auto mtime = stamp.toMSecsSinceEpoch();
    identity.idForFile(priorOriginal, 5, mtime);
    identity.idForFile(currentOriginal, 4, mtime);
    const auto prior = identity.observeFile(priorCopy, 5, mtime);
    QVERIFY(prior.value(QStringLiteral("prompt")).toBool());
    VaultScanner scanner(&index, &identity);
    QSignalSpy published(&scanner, &VaultScanner::publicationFinished);
    QSignalSpy copies(&scanner, &VaultScanner::importCopiesFound);
    scanner.publishConfirmed({root}, {}, {}, {});
    QTRY_COMPARE(published.size(), 1);
    QVERIFY(published.at(0).at(0).toBool());
    QCOMPARE(copies.size(), 1);
    QCOMPARE(VaultLocation::normalize(copies.at(0).at(0).toString()), VaultLocation::normalize(root));
    const auto relationships = copies.at(0).at(1).toStringList();
    QCOMPARE(relationships.size(), 1);
    QVERIFY(relationships.first() != prior.value(QStringLiteral("relationship")).toString());
    const auto pending = identity.pendingImportCopy(relationships.first());
    QVERIFY(pending.has_value());
    QCOMPARE(VaultLocation::normalize(pending->copy.path), VaultLocation::normalize(currentCopy));

    scanner.publishConfirmed({root}, {}, {}, {});
    QTRY_COMPARE(published.size(), 2);
    QCOMPARE(copies.size(), 1);
}

void tst_vault_scanner::completesSeriesBeforeScanningSibling()
{
    QTemporaryDir tmp;
    const auto root = tmp.filePath(QStringLiteral("library"));
    const auto first = root + QStringLiteral("/Bleach");
    const auto second = root + QStringLiteral("/Naruto");
    QVERIFY(QDir().mkpath(first));
    QVERIFY(QDir().mkpath(second));
    const auto a = writeMediaFile(first, QStringLiteral("Bleach 1.cbz"));
    const auto b = writeMediaFile(second, QStringLiteral("Naruto 1.cbz"));
    VaultIndex index(tmp.filePath(QStringLiteral("index.sqlite")));
    VaultIdentity identity(tmp.path());
    VaultScanner scanner(&index, &identity);
    scanner.setDeferComicArchives(true);
    QSignalSpy finished(&scanner, &VaultScanner::publicationFinished);
    QStringList delivered;
    connect(&scanner, &VaultScanner::mangaCandidatesFound, this,
            [&](const QString&, const QVariantList& groups) {
        QCOMPARE(groups.size(), 1);
        QVERIFY(finished.isEmpty());
        QCOMPARE(index.rowsForPath(a).size(), 1);
        QCOMPARE(index.rowsForPath(b).size(), delivered.isEmpty() ? 0 : 1);
        delivered.append(groups.first().toMap().value(QStringLiteral("key")).toString());
    });
    scanner.publishConfirmed({root}, {}, {}, {}, {}, {root}, {}, root);
    QTRY_COMPARE(finished.size(), 1);
    QCOMPARE(delivered, QStringList({VaultScanner::numberedMangaKey(a), VaultScanner::numberedMangaKey(b)}));
}

void tst_vault_scanner::numberedMangaReviewKeepsPhysicalSeriesSeparate()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const auto root = tmp.filePath(QStringLiteral("Mixed library"));
    QVERIFY(QDir().mkpath(root));
    const QString chapter = writeMediaFile(root, QStringLiteral("Dragon Ball 1.cbz"));
    const QString fractional = writeMediaFile(root, QStringLiteral("Dragon Ball 104.5.cbz"));
    const QString other = writeMediaFile(root, QStringLiteral("Other Series 1.cbz"));
    const QString issue = writeMediaFile(root, QStringLiteral("Dragon Ball Issue 2.cbz"));
    QVERIFY(!chapter.isEmpty() && !fractional.isEmpty() && !other.isEmpty() && !issue.isEmpty());

    QVariantList candidates;
    const auto initial = VaultScanner::buildScan(root, {}, 1, {}, {}, {}, {}, {}, true, &candidates);
    QVERIFY(initial.complete);
    QCOMPARE(initial.rows.size(), 3);
    QCOMPARE(candidates.size(), 2);
    const QString key = VaultScanner::numberedMangaKey(chapter);
    QVERIFY(!key.isEmpty());
    QCOMPARE(VaultScanner::numberedMangaKey(fractional), key);
    QVERIFY(VaultScanner::numberedMangaKey(other) != key);
    QVERIFY(VaultScanner::numberedMangaKey(issue).isEmpty());
    for (const auto& candidate : candidates) {
        const auto group = candidate.toMap();
        if (group.value(QStringLiteral("key")).toString() == key)
            QVERIFY(group.value(QStringLiteral("numbers")).toStringList().contains(QStringLiteral("104.5")));
    }

    VaultConfig config(tmp.filePath(QStringLiteral("profile")));
    QVERIFY(config.approveMangaSeries({key}));
    VaultConfig reopened(tmp.filePath(QStringLiteral("profile")));
    QCOMPARE(reopened.kindOverrides().value(key).toString(), QStringLiteral("manga"));
    candidates.clear();
    const auto rescanned = VaultScanner::buildScan(root, {}, 2, {},
        {{key, QStringLiteral("manga")}}, {}, {}, {}, true, &candidates);
    QCOMPARE(rescanned.rows.size(), 3);
    QCOMPARE(candidates.size(), 1);
    for (const auto& row : rescanned.rows) {
        QCOMPARE(row.groupKey, VaultScanner::numberedMangaKey(row.path));
        QVERIFY(VaultScanner::mangaChapterArchive(row.path, row.groupKey));
    }

    VaultIndex index(tmp.filePath(QStringLiteral("index.sqlite")));
    VaultIdentity identity(tmp.path());
    VaultScanner scanner(&index, &identity);
    scanner.setDeferComicArchives(true);
    QSignalSpy review(&scanner, &VaultScanner::mangaCandidatesFound);
    QSignalSpy published(&scanner, &VaultScanner::publicationFinished);
    connect(&scanner, &VaultScanner::mangaCandidatesFound, &scanner, [&] {
        QCOMPARE(index.rowsForPath(chapter).size(), 1);
        QCOMPARE(index.rowsForPath(issue).size(), 0);
    });
    scanner.publishConfirmed({root}, {}, {}, {}, {}, {root}, {}, root);
    QTRY_COMPARE(published.size(), 1);
    QVERIFY(published.at(0).at(0).toBool());
    QCOMPARE(review.size(), 1);
    QCOMPARE(review.at(0).at(1).toList().size(), 2);
    QCOMPARE(index.rowsForPath(chapter).size(), 1);
    const auto id = index.rowsForPath(chapter).first().id;

    scanner.publishConfirmed({root}, {}, {}, {}, {}, {root});
    QTRY_COMPARE(published.size(), 2);
    QVERIFY(published.at(1).at(0).toBool());
    QCOMPARE(index.rowsForPath(chapter).size(), 1);
    QCOMPARE(index.rowsForPath(chapter).first().id, id);
    QVERIFY(index.rowsForPath(issue).isEmpty());
    QCOMPARE(review.size(), 1);
}

void tst_vault_scanner::releaseImportDefersArchivesAndPreservesIndexedRows()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const auto root = tmp.filePath(QStringLiteral("library"));
    QVERIFY(QDir().mkpath(root));
    const auto legacy = writeMediaFile(root, QStringLiteral("Previously collected.cbz"));
    const auto book = writeMediaFile(root, QStringLiteral("An ebook.epub"));
    QVERIFY(!legacy.isEmpty() && !book.isEmpty());

    VaultIndex index(tmp.filePath(QStringLiteral("index.sqlite")));
    VaultIdentity identity(tmp.path());
    VaultScanner scanner(&index, &identity);
    QSignalSpy published(&scanner, &VaultScanner::publicationFinished);
    scanner.publishConfirmed({root}, {}, {}, {});
    QTRY_COMPARE_WITH_TIMEOUT(published.size(), 1, 10000);
    const auto original = index.rowsForPath(legacy);
    QCOMPARE(original.size(), 1);
    QVERIFY(QFile::remove(legacy));
    const auto deferred = writeMediaFile(root, QStringLiteral("Comics Issue 7.cbr"));
    const auto mangaDir = QDir(root).filePath(QStringLiteral("A Manga"));
    QVERIFY(QDir().mkpath(mangaDir));
    const auto mangaChapter = writeMediaFile(mangaDir, QStringLiteral("Chapter 7.5.cbz"));
    QVERIFY(!deferred.isEmpty());
    QVERIFY(!mangaChapter.isEmpty());

    scanner.setDeferComicArchives(true);
    QSignalSpy census(&scanner, &VaultScanner::scanFinished);
    scanner.scanRoot(root);
    QTRY_COMPARE_WITH_TIMEOUT(census.size(), 1, 10000);
    const auto slices = census.first().at(1).toList();
    QCOMPARE(slices.size(), 2);
    scanner.publishConfirmed({root}, {}, {}, {});
    QTRY_COMPARE_WITH_TIMEOUT(published.size(), 2, 10000);
    QVERIFY(published.last().first().toBool());
    QVERIFY(index.rowsForPath(deferred).isEmpty());
    QCOMPARE(index.rowsForPath(book).size(), 1);
    QCOMPARE(index.rowsForPath(mangaChapter).size(), 1);
    QCOMPARE(index.rowsForPath(mangaChapter).first().kind, QStringLiteral("comic"));
    const auto preservedAfterScan = index.rowsForPath(legacy);
    QCOMPARE(preservedAfterScan.size(), 1);
    QCOMPARE(preservedAfterScan.first().id, original.first().id);
    QCOMPARE(preservedAfterScan.first().away, original.first().away);

    const auto film = writeMediaFile(root, QStringLiteral("A film (2020).mkv"));
    const auto nextChapter = writeMediaFile(mangaDir, QStringLiteral("Chapter 8.cbr"));
    QVERIFY(!film.isEmpty());
    QVERIFY(!nextChapter.isEmpty());
    VaultWatcher watcher(&index, &identity, nullptr);
    watcher.setDeferComicArchives(true);
    const auto landing = watcher.processRoot(root, {}, {});
    QCOMPARE(landing.landedCount, 2);
    QVERIFY(index.rowsForPath(deferred).isEmpty());
    QCOMPARE(index.rowsForPath(film).size(), 1);
    QCOMPARE(index.rowsForPath(nextChapter).size(), 1);
    const auto preservedAfterWatcher = index.rowsForPath(legacy);
    QCOMPARE(preservedAfterWatcher.size(), 1);
    QCOMPARE(preservedAfterWatcher.first().id, original.first().id);
    QCOMPARE(preservedAfterWatcher.first().away, original.first().away);
}

void tst_vault_scanner::activeImportCommitsOpenableRowsAndResumesAfterCancellation()
{
    QTemporaryDir tmp;
    const QString root = tmp.filePath(QStringLiteral("Library"));
    const QString earlyDir = root + QStringLiteral("/01 early");
    QVERIFY(QDir().mkpath(earlyDir));
    const QString early = writeMediaFile(earlyDir, QStringLiteral("Early 01.cbz"));
    const QString otherDir = root + QStringLiteral("/02 later");
    QVERIFY(QDir().mkpath(otherDir));
    const QString later = writeMediaFile(otherDir, QStringLiteral("Later 01.cbz"));
    QVERIFY(!early.isEmpty() && !later.isEmpty());

    VaultIndex index(tmp.filePath(QStringLiteral("index.sqlite")));
    VaultIdentity identity(tmp.path());
    VaultScanner scanner(&index, &identity);
    QSignalSpy completed(&scanner, &VaultScanner::publicationFinished);
    QString firstId;
    bool stillScanning = false;
    bool otherAlreadyVisible = false;
    const auto connection = connect(&index, &VaultIndex::changed, this, [&] {
        const auto rows = index.rowsForPath(early);
        if (rows.isEmpty() || !firstId.isEmpty())
            return;
        firstId = rows.first().id;
        stillScanning = scanner.isScanning();
        otherAlreadyVisible = !index.rowsForPath(later).isEmpty();
        QFile reader(rows.first().path);
        if (!reader.open(QIODevice::ReadOnly))
            firstId.clear();
        scanner.cancel();
    });
    scanner.publishConfirmed({root}, {}, {}, {});
    QTRY_COMPARE_WITH_TIMEOUT(completed.count(), 1, 15000);
    disconnect(connection);
    QVERIFY(stillScanning);
    QVERIFY(!otherAlreadyVisible);
    QVERIFY(!firstId.isEmpty());
    QCOMPARE(index.itemCount(), 1);
    QVERIFY(completed.first().at(1).toBool());

    // Exercise the same durable index through a new SQLite owner before retry.
    VaultIndex reopened(tmp.filePath(QStringLiteral("index.sqlite")));
    QCOMPARE(reopened.rowsForPath(early).constFirst().id, firstId);
    VaultIdentity restartedIdentity(tmp.path());
    VaultScanner restarted(&reopened, &restartedIdentity);
    QSignalSpy resumed(&restarted, &VaultScanner::publicationFinished);
    restarted.publishConfirmed({root}, {}, {}, {});
    QTRY_COMPARE_WITH_TIMEOUT(resumed.count(), 1, 15000);
    QVERIFY(resumed.first().at(0).toBool());
    QCOMPARE(reopened.itemCount(), 2);
    QCOMPARE(reopened.rowsForPath(early).size(), 1);
    QCOMPARE(reopened.rowsForPath(early).constFirst().id, firstId);
    QCOMPARE(reopened.rowsForPath(later).size(), 1);
}

void tst_vault_scanner::progressiveRescanKeepsOldRowsUntilHealthyCoverage()
{
    QTemporaryDir tmp;
    const QString root = tmp.filePath(QStringLiteral("Shelf"));
    QVERIFY(QDir().mkpath(root));
    const auto missing = writeMediaFile(root, QStringLiteral("Missing.cbz"));
    QVERIFY(!missing.isEmpty());

    VaultIndex index(tmp.filePath(QStringLiteral("index.sqlite")));
    VaultIdentity identity(tmp.path());
    VaultScanner scanner(&index, &identity);
    QSignalSpy completed(&scanner, &VaultScanner::publicationFinished);
    scanner.publishConfirmed({root}, {}, {}, {});
    QTRY_COMPARE_WITH_TIMEOUT(completed.count(), 1, 10000);
    const auto priorRows = index.rowsForPath(missing);
    QCOMPARE(priorRows.size(), 1);
    const auto prior = priorRows.constFirst();
    QVERIFY(QFile::remove(missing));

    const auto interruption = connect(&scanner, &VaultScanner::scanActivity, this,
        [&](const QString&, int, int, const QString&) { scanner.cancel(); });
    scanner.publishConfirmed({root}, {}, {}, {});
    QTRY_COMPARE_WITH_TIMEOUT(completed.count(), 2, 10000);
    disconnect(interruption);
    QVERIFY(completed.at(1).at(1).toBool());
    const auto afterCancellation = index.rowsForPath(missing);
    QCOMPARE(afterCancellation.size(), 1);
    QVERIFY(!afterCancellation.constFirst().away);

    scanner.publishConfirmed({root}, {}, {}, {});
    QTRY_COMPARE_WITH_TIMEOUT(completed.count(), 3, 10000);
    const auto confirmedMissing = index.rowsForPath(missing);
    QCOMPARE(confirmedMissing.size(), 1);
    QCOMPARE(confirmedMissing.constFirst().id, prior.id);
    QVERIFY(confirmedMissing.constFirst().away);
}

void tst_vault_scanner::progressiveRescanDoesNotAdoptAnotherVolume()
{
    QTemporaryDir tmp;
    const QString root = tmp.filePath(QStringLiteral("Shelf"));
    QVERIFY(QDir().mkpath(root));
    const auto unexpected = writeMediaFile(root, QStringLiteral("Different disk.cbz"));
    QVERIFY(!unexpected.isEmpty());
    QVERIFY(!VaultScanner::volumeIdentity(root).isEmpty());

    VaultIndex index(tmp.filePath(QStringLiteral("index.sqlite")));
    QVERIFY(index.bindScanVolume(normForTest(root), QStringLiteral("prior-disconnected-volume")));
    VaultIdentity identity(tmp.path());
    VaultScanner scanner(&index, &identity);
    QSignalSpy completed(&scanner, &VaultScanner::publicationFinished);
    scanner.publishConfirmed({root}, {}, {}, {});
    QTRY_COMPARE_WITH_TIMEOUT(completed.count(), 1, 10000);
    QVERIFY(!completed.first().at(0).toBool());
    QVERIFY(index.rowsForPath(unexpected).isEmpty());
}

void tst_vault_scanner::unboundLegacyRootKeepsOldRowsUntilARealAnchor()
{
    QTemporaryDir tmp;
    const QString root = tmp.filePath(QStringLiteral("Shelf"));
    QVERIFY(QDir().mkpath(root));
    const auto anchor = writeMediaFile(root, QStringLiteral("Anchor.cbz"));
    const auto lost = writeMediaFile(root, QStringLiteral("Lost.cbz"));
    QVERIFY(!anchor.isEmpty() && !lost.isEmpty());

    VaultIndex index(tmp.filePath(QStringLiteral("index.sqlite")));
    VaultIdentity identity(tmp.path());
    VaultScanner scanner(&index, &identity);
    const auto legacyGeneration = scanner.nextGeneration();
    scanner.applyPublish({VaultScanner::buildScan(root, {}, legacyGeneration, {})}, legacyGeneration);
    QCOMPARE(index.itemCount(), 2);
    const QString hiddenAnchor = tmp.filePath(QStringLiteral("Detached.cbz"));
    QVERIFY(QFile::rename(anchor, hiddenAnchor));
    QVERIFY(QFile::remove(lost));
    const auto newcomer = writeMediaFile(root, QStringLiteral("Different.cbz"));
    QVERIFY(!newcomer.isEmpty());

    QSignalSpy completed(&scanner, &VaultScanner::publicationFinished);
    for (int i = 1; i <= 2; ++i) {
        scanner.publishConfirmed({root}, {}, {}, {});
        QTRY_COMPARE_WITH_TIMEOUT(completed.count(), i, 10000);
        QCOMPARE(index.itemCount(), 3);
        QCOMPARE(index.rowsForPath(newcomer).size(), 1);
        const auto old = index.rowsForPath(lost);
        QCOMPARE(old.size(), 1);
        QVERIFY(!old.constFirst().away);
    }

    QVERIFY(QFile::rename(hiddenAnchor, anchor));
    scanner.publishConfirmed({root}, {}, {}, {});
    QTRY_COMPARE_WITH_TIMEOUT(completed.count(), 3, 10000);
    QVERIFY(completed.last().at(0).toBool());
    const auto old = index.rowsForPath(lost);
    QCOMPARE(old.size(), 1);
    QVERIFY(old.constFirst().away);
}

void tst_vault_scanner::progressiveRescanTransfersUniqueSameRootRename()
{
    QTemporaryDir tmp;
    const QString root = tmp.filePath(QStringLiteral("Shelf"));
    QVERIFY(QDir().mkpath(root));
    const auto original = writeMediaFile(root, QStringLiteral("Original.cbz"));
    const auto renamed = root + QStringLiteral("/Renamed.cbz");
    QVERIFY(!original.isEmpty());

    VaultIndex index(tmp.filePath(QStringLiteral("index.sqlite")));
    VaultIdentity identity(tmp.path());
    VaultScanner scanner(&index, &identity);
    QSignalSpy completed(&scanner, &VaultScanner::publicationFinished);
    scanner.publishConfirmed({root}, {}, {}, {});
    QTRY_COMPARE_WITH_TIMEOUT(completed.count(), 1, 10000);
    auto originalRows = index.rowsForPath(original);
    QCOMPARE(originalRows.size(), 1);
    originalRows[0].progressed = true;
    originalRows[0].identityState = QStringLiteral("manual");
    originalRows[0].identityId = QStringLiteral("comics:7");
    originalRows[0].identitySource = QStringLiteral("COMICS");
    QVERIFY(index.upsert(originalRows.constFirst()));
    QVERIFY(QFile::rename(original, renamed));

    scanner.publishConfirmed({root}, {}, {}, {});
    QTRY_COMPARE_WITH_TIMEOUT(completed.count(), 2, 10000);
    QVERIFY(completed.last().at(0).toBool());
    QCOMPARE(index.itemCount(), 1);
    const auto rows = index.rowsForPath(renamed);
    QCOMPARE(rows.size(), 1);
    QCOMPARE(rows.constFirst().id, originalRows.constFirst().id);
    QVERIFY(rows.constFirst().progressed);
    QCOMPARE(rows.constFirst().identityId, QStringLiteral("comics:7"));
}

void tst_vault_scanner::activeDirectoryCommitsInBoundedBatches()
{
    QTemporaryDir tmp;
    const QString root = tmp.filePath(QStringLiteral("Shelf"));
    QVERIFY(QDir().mkpath(root));
    constexpr int members = 130;
    for (int i = 0; i < members; ++i)
        QVERIFY(!writeMediaFile(root, QStringLiteral("Series %1.cbz").arg(i)).isEmpty());
    VaultIndex index(tmp.filePath(QStringLiteral("index.sqlite")));
    VaultIdentity identity(tmp.path());
    VaultScanner scanner(&index, &identity);
    QSignalSpy completed(&scanner, &VaultScanner::publicationFinished);
    int firstCommit = 0;
    int largestCommit = 0;
    int previousCount = 0;
    bool firstWasActive = false;
    connect(&index, &VaultIndex::changed, this, [&] {
        const int currentCount = index.itemCount();
        if (firstCommit == 0) {
            firstCommit = currentCount;
            firstWasActive = scanner.isScanning();
        }
        largestCommit = qMax(largestCommit, currentCount - previousCount);
        previousCount = currentCount;
    });
    scanner.publishConfirmed({root}, {}, {}, {});
    QTRY_COMPARE_WITH_TIMEOUT(completed.count(), 1, 15000);
    QVERIFY(completed.first().at(0).toBool());
    QVERIFY(firstWasActive);
    QVERIFY(firstCommit > 0 && firstCommit < members);
    QVERIFY(largestCommit <= 64);
    QCOMPARE(index.itemCount(), members);
}

void tst_vault_scanner::targetedParentRescanLeavesNestedOwnerAlone()
{
    QTemporaryDir tmp;
    const QString root = tmp.filePath(QStringLiteral("Parent"));
    const QString nested = root + QStringLiteral("/Separate root");
    QVERIFY(QDir().mkpath(nested));
    const QString parentFile = writeMediaFile(root, QStringLiteral("Parent.cbz"));
    const QString nestedFile = writeMediaFile(nested, QStringLiteral("Nested.cbz"));
    QVERIFY(!parentFile.isEmpty());
    QVERIFY(!nestedFile.isEmpty());

    VaultIndex index(tmp.filePath(QStringLiteral("index.sqlite")));
    VaultIdentity identity(tmp.path());
    VaultScanner scanner(&index, &identity);
    QSignalSpy completed(&scanner, &VaultScanner::publicationFinished);
    scanner.publishConfirmed({root, nested}, {}, {}, {});
    QTRY_COMPARE_WITH_TIMEOUT(completed.count(), 1, 10000);
    const auto initial = index.rowsForPath(nestedFile);
    QCOMPARE(initial.size(), 1);
    QCOMPARE(initial.constFirst().rootPath, nested);
    QVERIFY(QFile::remove(nestedFile));

    scanner.publishConfirmed({root, nested}, {}, {}, {}, {}, {root});
    QTRY_COMPARE_WITH_TIMEOUT(completed.count(), 2, 10000);
    const auto afterParent = index.rowsForPath(nestedFile);
    QCOMPARE(afterParent.size(), 1);
    QCOMPARE(afterParent.constFirst().rootPath, nested);
    QCOMPARE(afterParent.constFirst().id, initial.constFirst().id);
    QVERIFY(!afterParent.constFirst().away);

    scanner.publishConfirmed({root, nested}, {}, {}, {}, {}, {nested});
    QTRY_COMPARE_WITH_TIMEOUT(completed.count(), 3, 10000);
    const auto afterNested = index.rowsForPath(nestedFile);
    QCOMPARE(afterNested.size(), 1);
    QCOMPARE(afterNested.constFirst().id, initial.constFirst().id);
    QVERIFY(afterNested.constFirst().away);
}

void tst_vault_scanner::incompleteBranchAllowsReadableSiblingPublication()
{
    QTemporaryDir tmp;
    const QString root = tmp.filePath(QStringLiteral("Shelf"));
    QString deep = root + QStringLiteral("/01 incomplete");
    for (int i = 0; i < VaultKit::kMaxWalkDepth; ++i)
        deep += QStringLiteral("/n");
    QVERIFY(QDir().mkpath(deep));
    const QString readable = root + QStringLiteral("/02 readable");
    QVERIFY(QDir().mkpath(readable));
    const auto siblingFile = writeMediaFile(readable, QStringLiteral("Sibling.cbz"));
    QVERIFY(!siblingFile.isEmpty());

    VaultIndex index(tmp.filePath(QStringLiteral("index.sqlite")));
    VaultIdentity identity(tmp.path());
    VaultScanner scanner(&index, &identity);
    QSignalSpy completed(&scanner, &VaultScanner::publicationFinished);
    scanner.publishConfirmed({root}, {}, {}, {});
    QTRY_COMPARE_WITH_TIMEOUT(completed.count(), 1, 10000);
    QVERIFY(!completed.first().at(0).toBool());
    QCOMPARE(index.rowsForPath(siblingFile).size(), 1);
}

void tst_vault_scanner::large_publish_keeps_owner_event_loop_active()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const QString root = tmp.filePath(QStringLiteral("Library"));
    constexpr int kDirectories = 72;
    constexpr int kFiles = 40;
    for (int i = 0; i < kDirectories; ++i) {
        const QString path = root + QStringLiteral("/Collection-%1").arg(i);
        QVERIFY(QDir().mkpath(path));
        for (int j = 0; j < kFiles; ++j) {
            QVERIFY(!writeMediaFile(path, QStringLiteral("Volume %1.cbz").arg(j)).isEmpty());
            QVERIFY(!writeMediaFile(path, QStringLiteral("Notes %1.txt").arg(j)).isEmpty());
        }
    }
    VaultIndex index(tmp.filePath(QStringLiteral("index.sqlite")));
    QVERIFY(index.isOpen());
    VaultIdentity identity(tmp.path());
    // The old root has been forgotten, while its progress identities remain.
    QList<VaultIdentity::FileFacts> previous;
    for (int i = 0; i < 3111; ++i)
        previous.append({tmp.filePath(QStringLiteral("Old library/Volume %1.cbz").arg(i)), i + 1, 1});
    QCOMPARE(identity.reconcile(previous).fresh.size(), previous.size());
    const auto first = previous.constFirst();
    const QString oldId = VaultIdentity::computeId(first.path, first.size, first.mtimeMs);
    VaultLocation::PersonalPaths personal;
    personal.files.insert(VaultLocation::normalize(root + QStringLiteral("/.DS_Store")));
    identity.setPersonalPaths(personal);
    VaultScanner scanner(&index, &identity);
    QSignalSpy activity(&scanner, &VaultScanner::scanActivity);
    QSignalSpy finished(&scanner, &VaultScanner::publicationFinished);

    QElapsedTimer clock;
    clock.start();
    qint64 lastBeat = 0, maxScanGap = 0, maxFullGap = 0;
    int scanBeats = 0;
    bool publishing = false;
    connect(&scanner, &VaultScanner::scanActivity, this,
            [&](const QString&, int, int, const QString& phase) {
        if (phase == QLatin1String("publishing")) publishing = true;
    });
    QTimer heartbeat;
    heartbeat.setTimerType(Qt::PreciseTimer);
    heartbeat.setInterval(8);
    connect(&heartbeat, &QTimer::timeout, this, [&] {
        const qint64 now = clock.elapsed();
        maxFullGap = qMax(maxFullGap, now - lastBeat);
        if (!publishing) {
            maxScanGap = qMax(maxScanGap, now - lastBeat);
            ++scanBeats;
        }
        lastBeat = now;
    });
    heartbeat.start();
    scanner.publishConfirmed({root}, {}, {}, {});
    QTRY_COMPARE_WITH_TIMEOUT(finished.count(), 1, 20000);
    // Capture the callback-to-callback gap across indexing, including the final atomic commit.
    QTest::qWait(20);
    heartbeat.stop();
    QCOMPARE(finished.first().at(0).toBool(), true);
    QVERIFY(publishing);
    QCOMPARE(index.itemCount(), kDirectories * kFiles);
    QVERIFY(identity.knows(oldId));
    QVERIFY(activity.size() > 2);
    QCOMPARE(activity.last().at(1).toInt(), kDirectories * kFiles);
    qInfo() << "Vault scan heartbeat for" << kDirectories * kFiles << "media files:"
            << scanBeats << "during discovery/preparation ticks,"
            << "max discover/prepare gap" << maxScanGap << "ms;"
            << "max whole operation gap" << maxFullGap << "ms";
    QVERIFY2(scanBeats >= 3 && maxScanGap < 350, "Discovery/preparation starved the owner event loop");
    QVERIFY2(maxFullGap < 1500, "The atomic publication stalled the owner event loop");
}

void tst_vault_scanner::newer_personal_choices_supersede_a_ready_publication()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const QString root = tmp.filePath(QStringLiteral("Library"));
    const QString personal = root + QStringLiteral("/Personal");
    const QString nested = personal + QStringLiteral("/Nested");
    const QString sibling = root + QStringLiteral("/Personalized");
    QVERIFY(QDir().mkpath(nested));
    QVERIFY(QDir().mkpath(sibling));
    const QString privateFile = writeMediaFile(nested, QStringLiteral("Private.cbz"));
    const QString publicFile = writeMediaFile(sibling, QStringLiteral("Public.cbz"));
    QVERIFY(!privateFile.isEmpty() && !publicFile.isEmpty());

    VaultIndex index(tmp.filePath(QStringLiteral("index.sqlite")));
    VaultIdentity identity(tmp.path());
    VaultScanner scanner(&index, &identity);
    QSignalSpy published(&scanner, &VaultScanner::indexPublished);
    bool superseded = false;
    connect(&scanner, &VaultScanner::scanActivity, this,
            [&](const QString&, int, int, const QString& phase) {
        if (phase != QLatin1String("publishing") || superseded)
            return;
        superseded = true;
        VaultLocation::PersonalPaths paths;
        paths.directories.insert(normForTest(personal));
        scanner.publishConfirmed({root, nested}, {}, {}, {}, paths);
    });
    scanner.publishConfirmed({root, nested}, {}, {}, {});
    QTRY_COMPARE_WITH_TIMEOUT(published.count(), 1, 5000);
    QVERIFY(superseded);
    QCOMPARE(index.itemCount(), 1);
    QCOMPARE(index.rowsForPath(publicFile).size(), 1);
    QVERIFY(index.rowsForPath(privateFile).isEmpty());
    QVERIFY(QFileInfo::exists(privateFile));
}

void tst_vault_scanner::watcher_census_waits_off_thread_and_discards_old_choices()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    const QString root = normForTest(tmp.filePath(QStringLiteral("Library")));
    const QString blocked = root + QStringLiteral("/Private");
    QVERIFY(QDir().mkpath(blocked));
    // Seed the files before installing OS watches so only the explicit directory-change
    // invocation below triggers a census.
    const QString privateFile = writeMediaFile(blocked, QStringLiteral("Hidden.cbz"));
    const QString publicFile = writeMediaFile(root, QStringLiteral("Public.cbz"));
    QVERIFY(!privateFile.isEmpty() && !publicFile.isEmpty());
    VaultIndex index(tmp.filePath(QStringLiteral("index.sqlite")));
    VaultIdentity identity(tmp.path());
    VaultConfig config(tmp.path());
    config.addRoot(root);
    config.confirmRoot(root);
    VaultWatcher watcher(&index, &identity, &config);
    QSignalSpy treeReady(&watcher, &VaultWatcher::watchTreeReconciled);
    QSignalSpy activity(&watcher, &VaultWatcher::scanActivity);
    watcher.refresh();
    QTRY_VERIFY_WITH_TIMEOUT(treeReady.count() >= 1, 5000);

    const int previous = treeReady.count();
    QVERIFY(QMetaObject::invokeMethod(&watcher, "onDirectoryChanged", Qt::DirectConnection, Q_ARG(QString, root)));
    QTRY_VERIFY_WITH_TIMEOUT(treeReady.count() > previous, 5000);

    QSemaphore workerStarted;
    QSemaphore releaseWorker;
    QThreadPool* pool = QThreadPool::globalInstance();
    const int oldMaximum = pool->maxThreadCount();
    pool->setMaxThreadCount(1);
    QFuture<void> blocker = QtConcurrent::run([&] {
        workerStarted.release();
        releaseWorker.acquire();
    });
    auto release = qScopeGuard([&] {
        releaseWorker.release();
        blocker.waitForFinished();
        pool->setMaxThreadCount(oldMaximum);
    });
    QVERIFY(workerStarted.tryAcquire(1, 5000));
    QVERIFY(QMetaObject::invokeMethod(&watcher, "flushPending", Qt::DirectConnection));
    QCOMPARE(index.itemCount(), 0); // a sync census would already have published both files
    QCOMPARE(activity.count(), 1);
    VaultLocation::PersonalPaths paths;
    paths.directories.insert(normForTest(blocked));
    QVERIFY(config.applyFolderSelection(root, paths));
    QCOMPARE(index.itemCount(), 0); // older worker result is still queued
    releaseWorker.release();
    blocker.waitForFinished();
    pool->setMaxThreadCount(oldMaximum);
    release.dismiss();

    QTRY_COMPARE_WITH_TIMEOUT(index.itemCount(), 1, 5000);
    const auto landed = index.rowsForKind(QStringLiteral("comic"));
    QCOMPARE(landed.size(), 1);
    // Qt's directory iterator can uppercase the drive letter of a normalized Windows root.
    QCOMPARE(VaultLocation::normalize(landed.first().path), VaultLocation::normalize(publicFile));
    QVERIFY(QFileInfo::exists(privateFile));
}

void tst_vault_scanner::buffered_rescan_runs_after()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    VaultIndex idx(tmp.filePath(QStringLiteral("i.sqlite")));
    VaultIdentity ident(tmp.path());
    VaultScanner sc(&idx, &ident);

    QSignalSpy finished(&sc, &VaultScanner::scanFinished);
    sc.scanRoot(mixedRoot());
    sc.scanRoot(mixedRoot()); // requested during the first — buffers, never dropped
    QTRY_COMPARE_WITH_TIMEOUT(finished.count(), 2, 10000);
}

void tst_vault_scanner::publish_missing_root_preserves_rows_and_revives()
{
    QTemporaryDir root;
    QVERIFY(root.isValid());
    QVERIFY(QDir(root.path()).mkpath(QStringLiteral("Series")));
    writeMediaFile(root.path() + QStringLiteral("/Series"), QStringLiteral("Vol 1.cbz"));

    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    VaultIndex idx(tmp.filePath(QStringLiteral("i.sqlite")));
    VaultIdentity ident(tmp.path());
    VaultScanner sc(&idx, &ident);

    quint64 g = sc.nextGeneration();
    sc.applyPublish({VaultScanner::buildScan(root.path(), {}, g, {})}, g);
    QCOMPARE(idx.itemCount(), 1);
    auto rows = idx.rowsForRoot(root.path());
    QCOMPARE(rows.size(), 1);
    rows[0].progressed = true;
    QVERIFY(idx.upsertMany(rows));

    const QString awayPath = root.path() + QStringLiteral("-away");
    QVERIFY(QDir().rename(root.path(), awayPath));
    g = sc.nextGeneration();
    sc.applyPublish({VaultScanner::buildScan(root.path(), {}, g, {})}, g);
    QCOMPARE(idx.itemCount(), 1); // missing root is preserved, not published as empty
    auto away = idx.rowsForRoot(root.path());
    QCOMPARE(away.size(), 1);
    QVERIFY(away.first().away);
    QVERIFY(away.first().progressed);

    QVERIFY(QDir().rename(awayPath, root.path()));
    g = sc.nextGeneration();
    sc.applyPublish({VaultScanner::buildScan(root.path(), {}, g, {})}, g);
    const auto revived = idx.rowsForRoot(root.path());
    QCOMPARE(revived.size(), 1);
    QVERIFY(!revived.first().away);
    QVERIFY(revived.first().progressed);
}

void tst_vault_scanner::scanner_rename_reattaches_same_id_and_progress()
{
    QTemporaryDir root;
    QVERIFY(root.isValid());
    QVERIFY(QDir(root.path()).mkpath(QStringLiteral("Series")));
    const QString oldPath = writeMediaFile(root.path() + QStringLiteral("/Series"),
                                           QStringLiteral("old.cbz"));

    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    VaultIndex idx(tmp.filePath(QStringLiteral("i.sqlite")));
    VaultIdentity ident(tmp.path());
    VaultScanner sc(&idx, &ident);
    quint64 g = sc.nextGeneration();
    sc.applyPublish({VaultScanner::buildScan(root.path(), {}, g, {})}, g);
    auto before = idx.rowsForRoot(root.path());
    QCOMPARE(before.size(), 1);
    const QString oldId = before.first().id;
    before[0].progressed = true;
    QVERIFY(idx.upsertMany(before));

    const QString newPath = root.path() + QStringLiteral("/Series/new.cbz");
    const QDateTime oldMtime = QFileInfo(oldPath).lastModified();
    QVERIFY(QFile::rename(oldPath, newPath));
    // QFile::rename preserves the file timestamp on the target filesystem. Avoid rewriting it
    // here: some Windows filesystem providers reject setFileTime even though rename is lossless.
    QCOMPARE(QFileInfo(newPath).lastModified().toMSecsSinceEpoch(), oldMtime.toMSecsSinceEpoch());

    g = sc.nextGeneration();
    sc.applyPublish({VaultScanner::buildScan(root.path(), {}, g, {})}, g);
    const auto after = idx.rowsForRoot(root.path());
    QCOMPARE(after.size(), 1);
    QCOMPARE(after.first().id, oldId);
    QCOMPARE(after.first().path, newPath);
    QVERIFY(after.first().progressed);
}

// ── Slice 15: the live-shelf watcher (VaultWatcher) ───────────────────────────────
// The watcher's debounced handler (processRoot) is driven SYNCHRONOUSLY against a
// QTemporaryDir root: the plan's "touch files → exact upsert set" rows.

namespace {
// Write a real file under `dir`; returns its absolute path.
QString writeMediaFile(const QString& dir, const QString& name)
{
    QFile f(dir + QLatin1Char('/') + name);
    if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return {};
    if (f.write("stub") != 4) // no archive bytes needed — VaultKit classifies by extension
        return {};
    f.close();
    return f.fileName();
}
} // namespace

void tst_vault_scanner::watcher_touch_files_upserts_exact_arrival_set()
{
    QTemporaryDir root;
    QVERIFY(root.isValid());
    QVERIFY(QDir(root.path()).mkpath(QStringLiteral("Series A")));
    const QString subtree = root.path() + QStringLiteral("/Series A");
    writeMediaFile(subtree, QStringLiteral("Vol 1.cbz")); // the pre-existing shelved truth

    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    VaultIndex idx(tmp.filePath(QStringLiteral("i.sqlite")));
    VaultIdentity ident(tmp.path());
    VaultConfig cfg(tmp.path());
    VaultScanner sc(&idx, &ident);
    VaultWatcher w(&idx, &ident, &cfg);

    // Publish the pre-state through the census path (identity reconcile → the same ids
    // the watcher will compute).
    const quint64 g = sc.nextGeneration();
    sc.applyPublish({VaultScanner::buildScan(root.path(), {}, g, {})}, g);
    QCOMPARE(idx.itemCount(), 1);

    // A BURST of three arrivals (the debounce coalesces the trigger, never the rows):
    // one upsert per file — the exact arrival set, nothing re-upserted.
    writeMediaFile(subtree, QStringLiteral("Vol 2.cbz"));
    writeMediaFile(subtree, QStringLiteral("Vol 3.cbz"));
    writeMediaFile(subtree, QStringLiteral("Vol 4.cbz"));

    const auto landing = w.processRoot(root.path(), {}, {});
    QCOMPARE(landing.landedCount, 3);            // one upsert per file in the burst
    QCOMPARE(idx.itemCount(), 4);                // pre 1 + burst 3
    QCOMPARE(landing.newKindSlices.size(), 0);   // same-kind arrivals never raise a card
    const QSet<QString> ids = idx.fileIdsInRoot(root.path());
    QCOMPARE(ids.size(), 4);                     // the exact set: pre + the three arrivals

    // A second pass sees nothing new — the diff is idempotent.
    QCOMPARE(w.processRoot(root.path(), {}, {}).landedCount, 0);
}

void tst_vault_scanner::watcher_marks_missing_row_away_and_preserves_unchanged_facts()
{
    QTemporaryDir root;
    QVERIFY(root.isValid());
    const QString subtree = root.path() + QStringLiteral("/Series");
    QVERIFY(QDir().mkpath(subtree));
    const QString keepPath = writeMediaFile(subtree, QStringLiteral("Keep.cbz"));
    const QString deletePath = writeMediaFile(subtree, QStringLiteral("Delete.cbz"));

    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    VaultIndex idx(tmp.filePath(QStringLiteral("i.sqlite")));
    VaultIdentity ident(tmp.path());
    VaultConfig cfg(tmp.path());
    VaultScanner sc(&idx, &ident);
    VaultWatcher w(&idx, &ident, &cfg);

    const quint64 g = sc.nextGeneration();
    sc.applyPublish({VaultScanner::buildScan(root.path(), {}, g, {})}, g);
    QCOMPARE(idx.itemCount(), 2);
    auto keepRows = idx.rowsForPath(keepPath);
    QCOMPARE(keepRows.size(), 1);
    keepRows[0].progressed = true;
    keepRows[0].coverRef = QStringLiteral("001.jpg");
    QVERIFY(idx.upsertMany(keepRows));

    QVERIFY(QFile::remove(deletePath));
    const auto landing = w.processRoot(root.path(), {}, {});
    QCOMPARE(landing.landedCount, 0);
    QCOMPARE(landing.removedCount, 1);
    QCOMPARE(idx.itemCount(), 2);
    const auto unavailable = idx.rowsForPath(deletePath);
    QCOMPARE(unavailable.size(), 1);
    QVERIFY(unavailable.first().away);
    keepRows = idx.rowsForPath(keepPath);
    QCOMPARE(keepRows.size(), 1);
    QVERIFY(keepRows.first().progressed);
    QCOMPARE(keepRows.first().coverRef, QStringLiteral("001.jpg"));
}

void tst_vault_scanner::watcher_same_path_material_replacement_keeps_one_physical_row()
{
    QTemporaryDir root;
    QVERIFY(root.isValid());
    const QString subtree = root.path() + QStringLiteral("/Series");
    QVERIFY(QDir().mkpath(subtree));
    const QString path = writeMediaFile(subtree, QStringLiteral("Volume.cbz"));

    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    VaultIndex idx(tmp.filePath(QStringLiteral("i.sqlite")));
    VaultIdentity ident(tmp.path());
    VaultConfig cfg(tmp.path());
    VaultScanner sc(&idx, &ident);
    VaultWatcher w(&idx, &ident, &cfg);

    const quint64 g = sc.nextGeneration();
    sc.applyPublish({VaultScanner::buildScan(root.path(), {}, g, {})}, g);
    QVERIFY(idx.bindScanVolume(normForTest(root.path()), VaultScanner::volumeIdentity(root.path())));
    const auto before = idx.rowsForPath(path);
    QCOMPARE(before.size(), 1);
    const QString oldId = before.first().id;

    QFile replacement(path);
    QVERIFY(replacement.open(QIODevice::WriteOnly | QIODevice::Truncate));
    QCOMPARE(replacement.write("materially-different-replacement-bytes"), qint64(38));
    replacement.close();

    const auto landing = w.processRoot(root.path(), {}, {});
    QCOMPARE(landing.landedCount, 1);
    QCOMPARE(landing.removedCount, 1);
    const auto after = idx.rowsForPath(path);
    QCOMPARE(after.size(), 1);
    QVERIFY(after.first().id != oldId);
    QCOMPARE(idx.itemCount(), 1);
}

void tst_vault_scanner::watcher_nested_file_in_existing_subfolder_is_seen()
{
    QTemporaryDir root;
    QVERIFY(root.isValid());
    const QString subtree = root.path() + QStringLiteral("/Series");
    QVERIFY(QDir().mkpath(subtree));
    writeMediaFile(subtree, QStringLiteral("Episode 01.mp4"));

    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    VaultIndex idx(tmp.filePath(QStringLiteral("i.sqlite")));
    VaultIdentity ident(tmp.path());
    VaultConfig cfg(tmp.path());
    cfg.addRoot(root.path());
    cfg.confirmRoot(root.path());
    VaultScanner sc(&idx, &ident);
    const quint64 g = sc.nextGeneration();
    sc.applyPublish({VaultScanner::buildScan(root.path(), {}, g, {})}, g);
    QCOMPARE(idx.itemCount(), 1);

    VaultWatcher w(&idx, &ident, &cfg);
    QSignalSpy treeReady(&w, &VaultWatcher::watchTreeReconciled);
    QSignalSpy landed(&w, &VaultWatcher::landed);
    w.refresh();
    QTRY_VERIFY_WITH_TIMEOUT(treeReady.count() >= 1, 5000);

    writeMediaFile(subtree, QStringLiteral("Episode 02.mp4"));
    QTRY_VERIFY_WITH_TIMEOUT(landed.count() >= 1, 5000);
    QCOMPARE(idx.itemCount(), 2);
}

void tst_vault_scanner::watcher_new_subfolder_is_watched_before_later_file_arrival()
{
    QTemporaryDir root;
    QVERIFY(root.isValid());

    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    VaultIndex idx(tmp.filePath(QStringLiteral("i.sqlite")));
    VaultIdentity ident(tmp.path());
    VaultConfig cfg(tmp.path());
    cfg.addRoot(root.path());
    cfg.confirmRoot(root.path());
    VaultWatcher w(&idx, &ident, &cfg);
    QSignalSpy treeReady(&w, &VaultWatcher::watchTreeReconciled);
    QSignalSpy landed(&w, &VaultWatcher::landed);
    w.refresh();
    QTRY_VERIFY_WITH_TIMEOUT(treeReady.count() >= 1, 5000);

    const int initialReconciles = treeReady.count();
    const QString subtree = root.path() + QStringLiteral("/NewShow");
    QVERIFY(QDir().mkpath(subtree));
    QTRY_VERIFY_WITH_TIMEOUT(treeReady.count() > initialReconciles, 5000);

    writeMediaFile(subtree, QStringLiteral("Episode 01.mp4"));
    QTRY_VERIFY_WITH_TIMEOUT(landed.count() >= 1, 5000);
    QCOMPARE(idx.itemCount(), 1);
}

void tst_vault_scanner::watcher_create_then_fill_during_tree_walk_is_not_missed()
{
    QTemporaryDir root;
    QVERIFY(root.isValid());

    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    VaultIndex idx(tmp.filePath(QStringLiteral("i.sqlite")));
    VaultIdentity ident(tmp.path());
    VaultConfig cfg(tmp.path());
    cfg.addRoot(root.path());
    cfg.confirmRoot(root.path());
    VaultWatcher w(&idx, &ident, &cfg);

    // Hold the only pool worker so refresh()'s recursive walk is definitely in flight while
    // the directory is created. The file is added only after the original 300ms debounce has
    // elapsed; a roots-only watcher loses it unless publication waits for tree registration.
    QSemaphore workerStarted;
    QSemaphore releaseWorker;
    QThreadPool* pool = QThreadPool::globalInstance();
    const int oldMaxThreadCount = pool->maxThreadCount();
    pool->setMaxThreadCount(1);
    QFuture<void> blocker = QtConcurrent::run([&]() {
        workerStarted.release();
        releaseWorker.acquire();
    });
    QVERIFY(workerStarted.tryAcquire(1, 5000));

    QSignalSpy landed(&w, &VaultWatcher::landed);
    w.refresh();
    const QString subtree = root.path() + QStringLiteral("/NewShow");
    QVERIFY(QDir().mkpath(subtree));
    // Drive the same directory-change slot the QFileSystemWatcher signal uses, but without
    // depending on the platform's delivery timing for the root notification.
    QVERIFY(QMetaObject::invokeMethod(&w, "onDirectoryChanged", Qt::DirectConnection,
                                      Q_ARG(QString, root.path())));
    QTest::qWait(350); // let the original debounce expire while the walk remains blocked
    writeMediaFile(subtree, QStringLiteral("Episode 01.mp4"));

    releaseWorker.release();
    QTRY_COMPARE_WITH_TIMEOUT(idx.itemCount(), 1, 5000);
    QVERIFY(landed.count() >= 1);

    blocker.waitForFinished();
    pool->setMaxThreadCount(oldMaxThreadCount);
}

void tst_vault_scanner::watcher_refresh_does_not_replay_active_tree_walk()
{
    QTemporaryDir root;
    QVERIFY(root.isValid());

    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    VaultIndex idx(tmp.filePath(QStringLiteral("i.sqlite")));
    VaultIdentity ident(tmp.path());
    VaultConfig cfg(tmp.path());
    cfg.addRoot(root.path());
    cfg.confirmRoot(root.path());
    VaultWatcher w(&idx, &ident, &cfg);
    QSignalSpy reconciled(&w, &VaultWatcher::watchTreeReconciled);

    QSemaphore workerStarted;
    QSemaphore releaseWorker;
    QThreadPool* pool = QThreadPool::globalInstance();
    const int oldMaxThreadCount = pool->maxThreadCount();
    pool->setMaxThreadCount(1);
    QFuture<void> blocker = QtConcurrent::run([&]() {
        workerStarted.release();
        releaseWorker.acquire();
    });
    QVERIFY(workerStarted.tryAcquire(1, 5000));

    w.refresh();
    w.refresh(); // probe-style reconciliation while the original walk is still active
    releaseWorker.release();
    QTRY_COMPARE_WITH_TIMEOUT(reconciled.count(), 1, 5000);

    blocker.waitForFinished();
    pool->setMaxThreadCount(oldMaxThreadCount);
}

void tst_vault_scanner::watcher_probe_does_not_rewalk_completed_tree()
{
    QTemporaryDir root;
    QVERIFY(root.isValid());
    QVERIFY(QDir().mkpath(root.path() + QStringLiteral("/Season 01")));

    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    VaultIndex idx(tmp.filePath(QStringLiteral("i.sqlite")));
    VaultIdentity ident(tmp.path());
    VaultConfig cfg(tmp.path());
    cfg.addRoot(root.path());
    cfg.confirmRoot(root.path());
    VaultWatcher w(&idx, &ident, &cfg);
    QSignalSpy reconciled(&w, &VaultWatcher::watchTreeReconciled);

    w.refresh();
    QTRY_COMPARE_WITH_TIMEOUT(reconciled.count(), 1, 5000);
    // Cross at least TWO 1-second probe ticks (m_probe->setInterval(1000)) — a single 1250ms
    // wait is not a reliable proof the probe fired at all on a loaded machine (the tick could
    // simply not have run yet, passing vacuously). 2500ms guarantees at least two ticks landed
    // while keeping the case well under the 6s budget. A healthy, already-registered tree must
    // not recursively walk again just because availability was probed.
    QTest::qWait(2500);
    QCOMPARE(reconciled.count(), 1);
    w.refresh();
    QTest::qWait(250);
    QCOMPARE(reconciled.count(), 1);
}

void tst_vault_scanner::watcher_directory_cap_marks_root_degraded()
{
    QTemporaryDir root;
    QVERIFY(root.isValid());
    for (int i = 0; i < 513; ++i)
        QVERIFY(QDir().mkpath(root.path() + QStringLiteral("/Dir%1").arg(i)));

    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    VaultIndex idx(tmp.filePath(QStringLiteral("i.sqlite")));
    VaultIdentity ident(tmp.path());
    VaultConfig cfg(tmp.path());
    cfg.addRoot(root.path());
    cfg.confirmRoot(root.path());
    VaultWatcher w(&idx, &ident, &cfg);
    QSignalSpy treeReady(&w, &VaultWatcher::watchTreeReconciled);

    w.refresh();
    QTRY_VERIFY_WITH_TIMEOUT(treeReady.count() >= 1, 5000);
    QVERIFY(w.isRootDegraded(root.path()));

    // The 1-second availability probe must stay availability-only even for a capped tree.
    // Retrying the 512-directory recursive walk every probe tick starves the GUI thread during
    // playback on large Vault roots. Explicit refresh/directory-change paths still retry below.
    const int afterFirstWalk = treeReady.count();
    QTest::qWait(2500);
    QCOMPARE(treeReady.count(), afterFirstWalk);

    // A later explicit refresh must not clear the cap state just because the root itself is watchable;
    // VaultLibrary needs to observe the preserved degraded flag and run its silent fallback.
    w.refresh();
    QVERIFY(w.isRootDegraded(root.path()));

    // A capped root must stay RE-WALKABLE — self-healing (a later relief of the watch budget,
    // directories removed, etc.) can only be discovered by another attempt. A healthy completed
    // walk sets m_treeInitialized and refresh()'s gate skips it forever; a capped/degraded walk
    // must NOT set that bit, so a later refresh() re-triggers scheduleTreeWatch and fires another
    // watchTreeReconciled — proving the root gets more than the "one walk attempt per session"
    // regression this test guards against.
    const int beforeRewalk = treeReady.count();
    w.refresh();
    QTRY_VERIFY_WITH_TIMEOUT(treeReady.count() > beforeRewalk, 5000);
    QVERIFY(w.isRootDegraded(root.path()));
}

void tst_vault_scanner::watcher_new_kind_raises_card_and_lands()
{
    QTemporaryDir root;
    QVERIFY(root.isValid());
    QVERIFY(QDir(root.path()).mkpath(QStringLiteral("Manga")));
    const QString subtree = root.path() + QStringLiteral("/Manga");
    writeMediaFile(subtree, QStringLiteral("Berserk v01.cbz"));
    writeMediaFile(subtree, QStringLiteral("Berserk v02.cbz")); // the root's law: comic

    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    VaultIndex idx(tmp.filePath(QStringLiteral("i.sqlite")));
    VaultIdentity ident(tmp.path());
    VaultConfig cfg(tmp.path());
    VaultScanner sc(&idx, &ident);
    VaultWatcher w(&idx, &ident, &cfg);

    const quint64 g = sc.nextGeneration();
    sc.applyPublish({VaultScanner::buildScan(root.path(), {}, g, {})}, g);
    QCOMPARE(idx.itemCount(), 2);

    // A NEW-KIND arrival (epub in a comic-law subtree): it lands on the BOOK shelf AND
    // raises the one-slice card (S11 law).
    writeMediaFile(subtree, QStringLiteral("Berserk v03.epub"));
    const auto landing = w.processRoot(root.path(), {}, {});
    QCOMPARE(landing.landedCount, 1);
    QCOMPARE(idx.itemCountForKind(QStringLiteral("book")), 1); // landed on the right shelf
    QCOMPARE(landing.newKindSlices.size(), 1);
    const QVariantMap slice = landing.newKindSlices.first().toMap();
    QCOMPARE(slice.value(QStringLiteral("kind")).toString(), QStringLiteral("book"));
    QCOMPARE(slice.value(QStringLiteral("count")).toInt(), 1);
    QVERIFY(slice.value(QStringLiteral("subtreePath")).toString().endsWith(QStringLiteral("Manga")));
    QVERIFY(slice.value(QStringLiteral("sample")).toString().contains(QStringLiteral("Berserk v03")));

    // A same-kind arrival after the card is gone raises NO card.
    writeMediaFile(subtree, QStringLiteral("Berserk v04.cbz"));
    const auto again = w.processRoot(root.path(), {}, {});
    QCOMPARE(again.landedCount, 1);
    QCOMPARE(again.newKindSlices.size(), 0);
}

void tst_vault_scanner::watcher_override_law_raises_card_for_known_kind_arrival()
{
    QTemporaryDir root;
    QVERIFY(root.isValid());
    QVERIFY(QDir(root.path()).mkpath(QStringLiteral("Library")));
    const QString subtree = root.path() + QStringLiteral("/Library");
    writeMediaFile(subtree, QStringLiteral("Art 01.cbz"));

    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    VaultIndex idx(tmp.filePath(QStringLiteral("i.sqlite")));
    VaultIdentity ident(tmp.path());
    VaultConfig cfg(tmp.path());
    VaultScanner sc(&idx, &ident);
    VaultWatcher w(&idx, &ident, &cfg);

    const quint64 g = sc.nextGeneration();
    sc.applyPublish({VaultScanner::buildScan(root.path(), {}, g, {})}, g);
    QCOMPARE(idx.itemCount(), 1);

    // The user's chip override re-declares the subtree a BOOK folder — the law is now
    // book, so a comic arrival is a NEW-KIND arrival even though comics dominated it.
    QVariantMap ov;
    ov.insert(normForTest(subtree), QStringLiteral("book"));
    writeMediaFile(subtree, QStringLiteral("Art 02.cbz"));

    const auto landing = w.processRoot(root.path(), {}, ov);
    // The shared census also brings the old comic into the explicit book declaration.
    QCOMPARE(landing.landedCount, 2);
    QCOMPARE(idx.itemCountForKind(QStringLiteral("book")), 2);
    QCOMPARE(landing.newKindSlices.size(), 1);
    QCOMPARE(landing.newKindSlices.first().toMap().value(QStringLiteral("kind")).toString(),
             QStringLiteral("comic"));
}

void tst_vault_scanner::watcher_degraded_flag_on_failed_watch_and_recovers()
{
    QTemporaryDir cfgDir;
    QVERIFY(cfgDir.isValid());
    VaultConfig cfg(cfgDir.path());

    // A confirmed root that does not exist: QFileSystemWatcher::addPath fails → degraded.
    const QString missing = cfgDir.path() + QStringLiteral("/gone");
    cfg.addRoot(missing);
    cfg.confirmRoot(missing);

    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    VaultIndex idx(tmp.filePath(QStringLiteral("i.sqlite")));
    VaultIdentity ident(tmp.path());
    VaultWatcher w(&idx, &ident, &cfg);
    QSignalSpy availability(&w, &VaultWatcher::rootAvailabilityChanged);

    w.refresh();
    QVERIFY(w.isRootDegraded(missing)); // the simulated failure flag is per-root
    QVERIFY(availability.count() >= 1);
    QCOMPARE(availability.last().at(0).toString(), normForTest(missing));
    QCOMPARE(availability.last().at(1).toBool(), false);

    // The root appears (drive reconnects): a re-arm clears the flag.
    QVERIFY(QDir().mkpath(missing));
    w.refresh();
    QVERIFY(!w.isRootDegraded(missing));
    QVERIFY(availability.count() >= 2);
    QCOMPARE(availability.last().at(1).toBool(), true);

    // A healthy confirmed root watches cleanly from the start.
    cfg.addRoot(mixedRoot());
    cfg.confirmRoot(mixedRoot());
    w.refresh();
    QVERIFY(!w.isRootDegraded(mixedRoot()));
}

void tst_vault_scanner::watcher_preserves_overlapping_download_identity()
{
    QTemporaryDir temp;
    const QString physical = normForTest(temp.path() + "/media");
    const QString logical = normForTest(temp.path() + "/logical-downloads");
    QVERIFY(QDir().mkpath(physical));
    const QString file = writeMediaFile(physical, "Slow Horses.S06E01.mkv");
    const auto scanned = VaultScanner::buildScan(physical, {}, 1, {});
    QCOMPARE(scanned.rows.size(), 1);
    QCOMPARE(scanned.rows.first().groupTitle, QStringLiteral("Slow Horses"));
    QCOMPARE(scanned.rows.first().groupKey, VaultKit::episodeShowKey(physical, "Slow Horses"));
    VaultConfig config(temp.path() + "/vault");
    config.addRoot(physical);
    config.confirmRoot(physical);
    config.addSyntheticRoot(logical);
    VaultIndex index(temp.path() + "/index.sqlite");
    VaultIdentity identity(temp.path() + "/identity");
    VaultIndex::FileRow row;
    const QFileInfo info(file);
    row.id = identity.idForFile(file, info.size(), info.lastModified().toMSecsSinceEpoch());
    row.path = file;
    row.size = info.size();
    row.mtimeMs = info.lastModified().toMSecsSinceEpoch();
    row.kind = "video";
    row.rootPath = logical;
    row.groupKey = row.subtreePath = VaultKit::episodeShowKey(physical, "Slow Horses");
    row.groupTitle = "Slow Horses";
    row.admissionVerdict = "Admitted";
    QVERIFY(index.publish({row}));
    VaultWatcher watcher(&index, &identity, &config);
    watcher.processRoot(physical, {}, {});
    const auto rows = index.rowsForPath(file);
    QCOMPARE(rows.size(), 1);
    QCOMPARE(rows.first().rootPath, logical);
    QCOMPARE(rows.first().groupKey, row.groupKey);
    QCOMPARE(rows.first().admissionVerdict, QStringLiteral("Admitted"));
    QVERIFY(index.publish({}));
    watcher.processRoot(physical, {}, {});
    const auto arrivals = index.rowsForRoot(physical);
    QCOMPARE(arrivals.size(), 1);
    QCOMPARE(arrivals.first().groupTitle, QStringLiteral("Slow Horses"));
    QCOMPARE(arrivals.first().groupKey, row.groupKey);
}

QTEST_GUILESS_MAIN(tst_vault_scanner)
#include "tst_vault_scanner.moc"
