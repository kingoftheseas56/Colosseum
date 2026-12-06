#include <QtTest>

#include "engine/VaultInterpretation.h"
#include "engine/VaultKit.h"

namespace {
VaultIndex::FileRow file(const QString& relative, const QString& kind)
{
    VaultIndex::FileRow row;
    row.id = QStringLiteral("id:") + relative;
    row.rootPath = QStringLiteral("/vault");
    row.path = row.rootPath + '/' + relative;
    row.realName = QFileInfo(row.path).fileName();
    row.displayTitle = QFileInfo(row.path).completeBaseName();
    row.kind = kind;
    return row;
}
}

class VaultInterpretationTest : public QObject
{
    Q_OBJECT
private slots:
    void readingUnitsAreIndependent();
    void storiesAndEditionsStaySeparate();
    void comicRunKeepsSpecialsAndDuplicates();
    void comicRunInfersBareIssuesFromLocalNames();
    void existingComicIndexKeepsFileFactsWhenGrouped();
    void videoSeasonsPreserveTitleAndConflicts();
    void mixedFilesRemainOpenableGroups();
    void audioChaptersGroupByRecordingInPlaybackOrder();
    void indexedAudioGroupsRefreshWithoutChangingFileFacts();
    void audioWorkEvidenceDistinguishesAReleaseFromItsBook();
    void audioTagsGroupWithinDiscNeighborhood();
    void audioTagsAbstainOnWeakOrConflictingEvidence();
    void musicAlbumsAcceptNumberedArtistTagsWithoutGenre();
    void legacyLooseAudioCanBeEnrichedAgainWithoutChangingFileFacts();
};

void VaultInterpretationTest::readingUnitsAreIndependent()
{
    using VaultInterpretation::readingUnits;
    const auto chapter = readingUnits("One Piece Chapter 102.50.cbz");
    QCOMPARE(chapter.title, "One Piece");
    QCOMPARE(chapter.chapter, "102.50");
    QVERIFY(chapter.volume.isEmpty());
    const auto both = readingUnits("One Piece v003 ch019-021.cbz");
    QCOMPARE(both.volume, "003");
    QCOMPARE(both.chapter, "019");
    QCOMPARE(both.chapterEnd, "021");
    QVERIFY(readingUnits("2024.cbz").chapter.isEmpty());
    QVERIFY(readingUnits("Part 1.cbz").title.isEmpty());
    QCOMPARE(readingUnits("Atlas #001-003.cbz").issueEnd, "003");
    const auto nested = readingUnits("/vault/One Piece/Volume 3/Chapter 20.cbz");
    QCOMPARE(nested.volume, "3");
    QCOMPARE(nested.chapter, "20");
}

void VaultInterpretationTest::storiesAndEditionsStaySeparate()
{
    QList rows{file("Avatar/Avatar - The Promise - Part 2.cbz", "comic"),
               file("Avatar/Avatar - The Search - Part 1.cbz", "comic"),
               file("Avatar/Avatar - The Promise - Part 1.cbz", "comic"),
               file("Avatar/Part 1.cbz", "comic"),
               file("Avatar/The Promise/Part 3.cbz", "comic"),
               file("One Piece Color/One Piece v001.cbz", "comic"),
               file("One Piece (Digital) (1r0n)/One Piece v001.cbz", "comic")};
    const auto original = rows;
    VaultInterpretation::applyGroups(rows);
    QCOMPARE(rows[0].groupKey, rows[2].groupKey);
    QVERIFY(rows[0].groupKey != rows[1].groupKey);
    QCOMPARE(rows[0].groupTitle, "Avatar - The Promise");
    QVERIFY(rows[3].groupKey != rows[0].groupKey);
    QCOMPARE(rows[4].groupTitle, "The Promise");
    QCOMPARE(rows[5].groupTitle, "One Piece Color");
    QCOMPARE(rows[6].groupTitle, "One Piece (Digital) (1r0n)");
    QVERIFY(rows[5].groupKey != rows[6].groupKey);
    for (qsizetype i = 0; i < rows.size(); ++i) {
        QCOMPARE(rows[i].id, original[i].id);
        QCOMPARE(rows[i].realName, original[i].realName);
        QCOMPARE(rows[i].path, original[i].path);
    }
}

void VaultInterpretationTest::comicRunKeepsSpecialsAndDuplicates()
{
    QList<VaultIndex::FileRow> rows;
    const QString prefix = "The Walking Dead Comics 1-134 Specials/";
    for (int i = 1; i <= 134; ++i)
        rows.append(file(prefix + QStringLiteral("Issues/The Walking Dead #%1.cbz").arg(i, 3, 10, QChar('0')), "comic"));
    rows.append(file(prefix + "Specials/The Walking Dead #001 (Color).cbz", "comic"));
    for (int i = 1; i <= 5; ++i)
        rows.append(file(prefix + QStringLiteral("Specials/The Walking Dead Special %1.cbz").arg(i), "comic"));
    VaultInterpretation::applyGroups(rows);
    QCOMPARE(rows.size(), 140);
    QSet<QString> ids;
    for (qsizetype i = 0; i < rows.size(); ++i) {
        ids.insert(rows[i].id);
        QCOMPARE(rows[i].groupKey, rows.first().groupKey);
        QCOMPARE(rows[i].subfolder, i < 134 ? "Issues" : "Specials");
    }
    QCOMPARE(ids.size(), 140);
    QVERIFY(rows[0].sortKey < rows[1].sortKey);
    QVERIFY(rows[133].sortKey < rows[134].sortKey);
}

void VaultInterpretationTest::comicRunInfersBareIssuesFromLocalNames()
{
    const QString folder = "Night Signal Comics 1-134 + Specials/";
    QList rows{file(folder + "Night Signal  047.cbr", "comic"),
               file(folder + "Night Signal 2.cbr", "comic"),
               file(folder + "Night Signal 133 (2014) (Digital).cbr", "comic"),
               file(folder + "Special/Night Signal - Guest Story Special.cbr", "comic"),
               file(folder + "Night Signal Guest Story Special.cbr", "comic"),
               file(folder + "Night Signal Beyond 001.cbr", "comic"),
               file(folder + "Another Story (2014).cbr", "comic"),
               file("Night Signal Deluxe/Night Signal 047.cbr", "comic"),
               file("Loose/Night Signal 10.cbr", "comic"),
               file("Loose/Night Signal 2.cbr", "comic"),
               file("Loose/Another Story 2024.cbr", "comic"),
               file("Loose/Night Signal 001 (1940).cbr", "comic"),
               file("Loose/Night Signal 002 (2016).cbr", "comic")};
    const auto originals = rows;
    VaultInterpretation::applyGroups(rows);
    QCOMPARE(rows[0].groupTitle, "Night Signal");
    for (int i = 1; i <= 4; ++i)
        QCOMPARE(rows[i].groupKey, rows[0].groupKey);
    for (qsizetype i = 5; i < rows.size(); ++i)
        QVERIFY(rows[i].groupKey != rows[0].groupKey);
    QCOMPARE(rows[8].groupKey, rows[9].groupKey);
    QVERIFY(rows[9].sortKey < rows[8].sortKey);
    QVERIFY(rows[10].groupKey != rows[9].groupKey);
    QVERIFY(rows[11].groupKey != rows[12].groupKey);
    QVERIFY(rows[11].groupKey != rows[9].groupKey);
    QVERIFY(rows[12].groupKey != rows[9].groupKey);
    QVERIFY(rows[1].sortKey < rows[0].sortKey);
    QVERIFY(rows[0].sortKey < rows[2].sortKey);
    QVERIFY(rows[2].sortKey < rows[3].sortKey);
    QVERIFY(rows[2].sortKey < rows[4].sortKey);
    for (qsizetype i = 0; i < rows.size(); ++i) {
        QCOMPARE(rows[i].id, originals[i].id);
        QCOMPARE(rows[i].path, originals[i].path);
    }

    // The progressive scanner classifies each directory separately.
    QList specialDirectory{originals[3]};
    VaultInterpretation::applyGroups(specialDirectory);
    QCOMPARE(specialDirectory[0].groupKey, rows[0].groupKey);
}

void VaultInterpretationTest::existingComicIndexKeepsFileFactsWhenGrouped()
{
    QTemporaryDir dir;
    QVERIFY(dir.isValid());
    VaultIndex index(dir.filePath("index.sqlite"));
    QVERIFY(index.isOpen());
    QList rows{file("Night Signal/Night Signal 47.cbr", "comic"),
               file("Night Signal/Issues/Night Signal 2.cbr", "comic"),
               file("Night Signal/Special/Night Signal - Guest Story Special.cbr", "comic"),
               file("Night Signal/Night Signal 2014.cbr", "comic"),
               file("loose/Declared 1.cbr", "comic"), file("loose/Declared 2.cbr", "comic")};
    for (auto& row : rows) {
        row.groupKey = "comic::" + row.path;
        row.subtreePath = row.path;
        row.groupTitle = row.displayTitle;
    }
    rows[0].coverRef = "01.png";
    rows[0].pages = 22;
    rows[0].progressed = true;
    rows[0].identityId = "manual:issue-47";
    rows[0].identityState = "manual";
    rows[0].identitySource = "fixture";
    QVERIFY(index.publish(rows));
    const QVariantMap overrides{{"/vault/loose", "comic"}};
    QVERIFY(VaultInterpretation::refreshIndexedComicGroups(index, overrides, {}));
    QCOMPARE(index.itemCount(), 6);
    QCOMPARE(index.groupsForKind("comic").size(), 4);
    const auto group = index.filesForGroup("comic", "comic::/vault/Night Signal");
    QCOMPARE(group.size(), 3);
    QCOMPARE(group[0].toMap().value("path").toString(), rows[1].path);
    const auto issue47 = group[1].toMap();
    QCOMPARE(issue47.value("path").toString(), rows[0].path);
    QCOMPARE(issue47.value("id").toString(), rows[0].id);
    QCOMPARE(issue47.value("identityId").toString(), rows[0].identityId);
    QCOMPARE(issue47.value("coverRef").toString(), rows[0].coverRef);
    QCOMPARE(issue47.value("pages").toInt(), rows[0].pages);
    QVERIFY(issue47.value("progressed").toBool());
    QCOMPARE(group[2].toMap().value("path").toString(), rows[2].path);
    QCOMPARE(index.filesForGroup("comic", rows[4].groupKey).size(), 1);
    QCOMPARE(index.filesForGroup("comic", rows[5].groupKey).size(), 1);

    QSignalSpy changes(&index, &VaultIndex::changed);
    QVERIFY(VaultInterpretation::refreshIndexedComicGroups(index, overrides, {}));
    QCOMPARE(changes.size(), 0);
}

void VaultInterpretationTest::videoSeasonsPreserveTitleAndConflicts()
{
    const QString wire = "/vault/Movies/Drama/The Wire/";
    const auto first = VaultKit::videoEpisodeContext(wire + "Season 01/The Wire S01E01.mkv");
    const auto second = VaultKit::videoEpisodeContext(wire + "Season 01/S01E02.mkv");
    const auto third = VaultKit::videoEpisodeContext(wire + "Season 02/The Wire S02E01.mkv");
    QVERIFY(first.number.matched);
    QCOMPARE(first.title, "The Wire");
    QCOMPARE(first.root, second.root);
    QCOMPARE(first.root, third.root);
    QCOMPARE(second.number.episode, 2);
    QCOMPARE(third.number.season, 2);
    const auto conflict = VaultKit::videoEpisodeContext(wire + "Season 02/The Wire S01E01.mkv");
    QVERIFY(conflict.conflict);
    QVERIFY(!conflict.number.matched);
    QVERIFY(!VaultKit::videoEpisodeContext("/vault/Movies/Drama/Heat (1995).mkv").number.matched);
    // "Episode N - Title" runs in a TV show folder without a season folder (Jellyfin accepts these).
    const QString beats = QStringLiteral("/vault/TV Shows/Angel Beats/");
    const QStringList run{beats + "Episode 1 - Departure.mkv", beats + "Episode 2 - Guild.mkv", beats + "Episode 3 - My Song.mkv"};
    const auto beat = VaultKit::videoEpisodeContext(run.at(1), run);
    QVERIFY(beat.number.matched);
    QCOMPARE(beat.number.episode, 2);
    QCOMPARE(beat.title, QStringLiteral("Angel Beats"));
    // A lone "Episode 1" clip outside a run or season folder stays unmatched.
    const QString loose = QStringLiteral("/vault/TV Shows/Angel Beats Extras/Episode 1 - Recap.mkv");
    QVERIFY(!VaultKit::videoEpisodeContext(loose, {loose}).number.matched);
    QVERIFY(!VaultKit::videoEpisodeContext("/vault/Dump/S01E02.mkv").number.matched);
    QVERIFY(!VaultKit::videoEpisodeContext("/vault/Dump/1920x1080.mkv").number.matched);
}

void VaultInterpretationTest::mixedFilesRemainOpenableGroups()
{
    QList rows{file("Dump/Watchmen.cbz", "comic"), file("Dump/Batman #001.cbz", "comic"),
               file("Dump/001.cbz", "comic"), file("Dump/01.mp3", "audio"),
               file("Dump/Narration.m4b", "audio"), file("Dump/Project Hail Mary.epub", "book")};
    VaultInterpretation::applyGroups(rows);
    QSet<QString> groups;
    for (const auto& row : rows) {
        if (row.kind == "book") continue; // existing book grouper owns this
        QVERIFY(!row.groupKey.isEmpty());
        QVERIFY(row.groupTitle != "Dump");
        groups.insert(row.groupKey);
    }
    QCOMPARE(groups.size(), 5);
    QCOMPARE(VaultKit::kindName(VaultKit::kindForFile("/vault/Dump/01.MP3")), "audio");
    QVERIFY(VaultKit::allMediaFilters().contains("*.m4b"));
}

void VaultInterpretationTest::audioTagsGroupWithinDiscNeighborhood()
{
    QList rows{file("Record/CD2/01 First.flac", "audio"), file("Record/CD1/02 Second.flac", "audio"),
               file("Record/CD1/01 First.flac", "audio"), file("Other/CD1/01 First.flac", "audio")};
    QHash<QString, VaultInterpretation::AudioTags> tags;
    for (qsizetype i = 0; i < rows.size(); ++i) {
        auto& tag = tags[rows[i].path];
        tag.album = "Record";
        tag.albumArtist = "Various Artists";
        tag.artist = QString::number(i);
        tag.genre = "Rock";
        tag.track = i == 1 ? "2/2" : "1/2";
        tag.disc = i == 0 ? "2/2" : "1/2";
    }
    VaultInterpretation::applyAudioTags(rows, tags);
    QCOMPARE(rows[0].groupKey, rows[1].groupKey);
    QCOMPARE(rows[1].groupKey, rows[2].groupKey);
    QVERIFY(rows[2].groupKey != rows[3].groupKey);
    QVERIFY(rows[2].sortKey < rows[1].sortKey);
    QVERIFY(rows[1].sortKey < rows[0].sortKey);
    QVERIFY(!VaultInterpretation::isAudiobook(rows[0]));
}

void VaultInterpretationTest::audioChaptersGroupByRecordingInPlaybackOrder()
{
    QList rows{
        file("01 A Book/10 Interlude 1.mp3", "audio"),
        file("01 A Book/02 Chapter 1.mp3", "audio"),
        file("01 A Book/01 Prologue.mp3", "audio"),
        file("01 A Book/11 Chapter 2.mp3", "audio"),
        file("A Book (GraphicAudio)/01 A Book (GraphicAudio) - Chapter 1.mp3", "audio"),
        file("A Book (GraphicAudio)/02 A Book (GraphicAudio) - Chapter 2.mp3", "audio"),
        file("Audiobooks/Book 07 - Another Book/Epilogue.mp3", "audio"),
        file("Audiobooks/Book 07 - Another Book/Chapter 9.mp3", "audio"),
        file("Audiobooks/Book 07 - Another Book/Chapter 10.mp3", "audio"),
        file("Numbered Songs/01 First.mp3", "audio"),
        file("Numbered Songs/02 Second.mp3", "audio"),
        file("01 Another Album/01 Chapter 1.mp3", "audio"),
        file("01 Another Album/02 Chapter 2.mp3", "audio"),
        file("Audiobooks/Conflicting Copies/01 Chapter 1.mp3", "audio"),
        file("Audiobooks/Conflicting Copies/02 Chapter 2.mp3", "audio"),
        file("Audiobooks/Conflicting Copies/03 Chapter 1.mp3", "audio")
    };
    VaultInterpretation::applyGroups(rows);
    for (int i = 0; i < 4; ++i) {
        QCOMPARE(rows[i].groupKey, rows[0].groupKey);
        QCOMPARE(rows[i].groupTitle, QStringLiteral("A Book"));
        QVERIFY(VaultInterpretation::isAudiobook(rows[i]));
    }
    QVERIFY(rows[2].sortKey < rows[1].sortKey);
    QVERIFY(rows[1].sortKey < rows[0].sortKey);
    QVERIFY(rows[0].sortKey < rows[3].sortKey);
    QCOMPARE(rows[4].groupKey, rows[5].groupKey);
    QVERIFY(rows[4].groupKey != rows[0].groupKey);
    QCOMPARE(rows[6].groupKey, rows[7].groupKey);
    QCOMPARE(rows[6].groupKey, rows[8].groupKey);
    QCOMPARE(rows[6].groupTitle, QStringLiteral("Another Book"));
    QVERIFY(rows[7].sortKey < rows[8].sortKey);
    QVERIFY(rows[8].sortKey < rows[6].sortKey);
    for (int i = 9; i < rows.size(); ++i) {
        QCOMPARE(rows[i].groupKey, rows[i].path);
        QVERIFY(!VaultInterpretation::isAudiobook(rows[i]));
    }
}

void VaultInterpretationTest::indexedAudioGroupsRefreshWithoutChangingFileFacts()
{
    QTemporaryDir temporary;
    QVERIFY(temporary.isValid());
    VaultIndex index(temporary.filePath("index.sqlite"));
    QVERIFY(index.isOpen());
    QList rows{file("Book 01 - A Book/Chapter 10.mp3", "audio"),
               file("Book 01 - A Book/Chapter 2.mp3", "audio")};
    for (auto& row : rows) {
        row.groupKey = row.path;
        row.subtreePath = row.path;
        row.groupTitle = row.displayTitle;
        row.metadataSource = QStringLiteral("Audio tags");
        row.identityId = QStringLiteral("biblio:test");
        row.identityWorld = QStringLiteral("Biblio");
        row.away = true;
    }
    QVERIFY(index.upsertMany(rows));
    QVERIFY(VaultInterpretation::refreshIndexedAudiobookGroups(index, {}));
    const auto refreshed = index.rowForId(rows[0].id);
    const auto ordered = index.rowsForGroup(refreshed.groupKey);
    QCOMPARE(ordered.size(), 2);
    QCOMPARE(ordered.first().id, rows[1].id);
    QCOMPARE(ordered.last().id, rows[0].id);
    QCOMPARE(refreshed.identityId, rows[0].identityId);
    QCOMPARE(refreshed.metadataSource, rows[0].metadataSource);
    QVERIFY(refreshed.away);
    QVERIFY(VaultInterpretation::refreshIndexedAudiobookGroups(index, {}));
    QCOMPARE(index.rowForId(rows[0].id).groupKey, refreshed.groupKey);
}

void VaultInterpretationTest::audioWorkEvidenceDistinguishesAReleaseFromItsBook()
{
    QList rows {
        file("Stories Audio Books 1-7; Read by A Reader [MP3]/Book 02 - A Story/Chapter 01.mp3", "audio"),
        file("Stories Audio Books 1-7; Read by A Reader [MP3]/Book 02 - A Story/Chapter 02.mp3", "audio"),
        file("The Stories 2 - A Story (1 of 5)/01 A Story (GraphicAudio) - Chapter 1.mp3", "audio"),
        file("The Stories 2 - A Story (1 of 5)/02 A Story (GraphicAudio) - Chapter 2.mp3", "audio")
    };
    VaultInterpretation::applyGroups(rows);
    const auto narrated = VaultInterpretation::audiobookWorkEvidence(rows[0]);
    const auto dramatized = VaultInterpretation::audiobookWorkEvidence(rows[2]);
    QCOMPARE(narrated.value("title").toString(), QStringLiteral("A Story"));
    QCOMPARE(narrated.value("series").toString(), QStringLiteral("Stories"));
    QCOMPARE(narrated.value("number").toInt(), 2);
    QCOMPARE(narrated.value("narrator").toString(), QStringLiteral("A Reader"));
    QCOMPARE(dramatized.value("title"), narrated.value("title"));
    QCOMPARE(dramatized.value("series").toString(), QStringLiteral("The Stories"));
    QCOMPARE(dramatized.value("number"), narrated.value("number"));
    QCOMPARE(dramatized.value("edition").toString(), QStringLiteral("GraphicAudio"));
    QCOMPARE(dramatized.value("part").toInt(), 1);
    QCOMPARE(dramatized.value("partCount").toInt(), 5);
    QVERIFY(rows[0].groupKey != rows[2].groupKey);
}

void VaultInterpretationTest::audioTagsAbstainOnWeakOrConflictingEvidence()
{
    QList rows{file("Mixed/01.mp3", "audio"), file("Mixed/02.mp3", "audio"),
               file("Mixed/03.m4b", "audio"), file("Mixed/04.mp3", "audio")};
    QHash<QString, VaultInterpretation::AudioTags> tags;
    for (qsizetype i = 0; i < rows.size(); ++i) {
        auto& tag = tags[rows[i].path];
        tag.album = "Novel";
        tag.artist = "Writer";
        tag.narrator = i == 1 ? "Reader B" : "Reader A";
        tag.genre = i == 2 ? "" : "Audiobook";
        tag.track = QString::number(i + 1);
    }
    VaultInterpretation::applyGroups(rows);
    const QString standalone = rows[2].groupKey;
    VaultInterpretation::applyAudioTags(rows, tags);
    QCOMPARE(rows[0].groupKey, rows[3].groupKey);
    QVERIFY(rows[0].groupKey != rows[1].groupKey);
    QCOMPARE(rows[2].groupKey, standalone);
    QVERIFY(VaultInterpretation::isAudiobook(rows[0]));
    QVERIFY(VaultInterpretation::isAudiobook(rows[2]));
}

void VaultInterpretationTest::musicAlbumsAcceptNumberedArtistTagsWithoutGenre()
{
    QList rows{file("Release/02 Second.flac", "audio"), file("Release/01 First.flac", "audio"),
               file("Alternate Copy/01 First.flac", "audio"), file("Release/03 Spoken.mp3", "audio"),
               file("Release/04 Uncertain.mp3", "audio"),
               file("Audiobooks/Recording/01 Narration.mp3", "audio")};
    QHash<QString, VaultInterpretation::AudioTags> tags;
    for (const auto& row : rows) {
        auto& tag = tags[row.path];
        tag.album = "Example Release";
        tag.artist = "Example Artist";
        tag.track = row.realName.left(2);
    }
    tags[rows[3].path].genre = "Spoken-Word";
    tags[rows[4].path].track.clear();
    VaultInterpretation::applyGroups(rows);
    VaultInterpretation::applyAudioTags(rows, tags);

    QCOMPARE(rows[0].groupTitle, QStringLiteral("Example Release"));
    QCOMPARE(rows[0].author, QStringLiteral("Example Artist"));
    QCOMPARE(rows[0].groupKey, rows[1].groupKey);
    QVERIFY(rows[1].sortKey < rows[0].sortKey);
    QCOMPARE(rows[2].groupTitle, rows[0].groupTitle);
    QVERIFY(rows[2].groupKey != rows[0].groupKey);
    QCOMPARE(rows[3].groupKey, rows[3].path);
    QCOMPARE(rows[4].groupKey, rows[4].path);
    QCOMPARE(rows[5].groupKey, rows[5].path);
}

void VaultInterpretationTest::legacyLooseAudioCanBeEnrichedAgainWithoutChangingFileFacts()
{
    QTemporaryDir directory;
    QVERIFY(directory.isValid());
    VaultIndex index(directory.filePath("index.sqlite"));
    QList rows{file("Release/01 First.flac", "audio"), file("Book/A Book.m4b", "audio"),
               file("downloads/02 Second.flac", "audio")};
    for (auto& row : rows)
        row.metadataSource = QStringLiteral("Audio tags");
    rows[0].displayTitle = "Tagged title";
    rows[0].progressed = true;
    rows[2].rootPath = "/vault/downloads";
    VaultInterpretation::applyGroups(rows);
    QVERIFY(index.upsertMany(rows));

    QVERIFY(VaultInterpretation::refreshIndexedAudiobookGroups(index, {QStringLiteral("/vault/downloads")}));
    const auto refreshed = index.rowForId(rows[0].id);
    QCOMPARE(refreshed.id, rows[0].id);
    QCOMPARE(refreshed.displayTitle, QStringLiteral("Tagged title"));
    QVERIFY(refreshed.progressed);
    QVERIFY(refreshed.metadataSource.isEmpty());
    QCOMPARE(index.rowForId(rows[1].id).metadataSource, QStringLiteral("Audio tags"));
    QCOMPARE(index.rowForId(rows[2].id).metadataSource, QStringLiteral("Audio tags"));
}

QTEST_GUILESS_MAIN(VaultInterpretationTest)
#include "tst_vault_interpretation.moc"
