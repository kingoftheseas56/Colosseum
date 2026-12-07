// tst_vault_kit — Slice 1 of the Vault execution plan. Proves the Vault's
// pure-logic kit (VaultKit): the census classifier's kind inference + mixed-leaf
// flag + loose capture + scanIgnore needle exclusion, the ported title cleaner,
// the season/episode grammar and season-climb guard, and the walker's depth cap
// + cooperative cancellation. Pure QtCore, GUILESS — VaultKit has no app deps.
//
// The committed fixture tree lives at VAULT_FIXTURES_DIR (baked at configure
// time, house pattern: TANKOBAN_FIXTURES_DIR). Depth-cap, cancellation, and the
// season-climb cases build their own trees in a QTemporaryDir.

#include "engine/VaultKit.h"

#include <QDir>
#include <QFileInfo>
#include <QTemporaryDir>
#include <QtTest>

using namespace VaultKit;

class tst_vault_kit : public QObject
{
    Q_OBJECT

private:
    static QString fixtures() { return QStringLiteral(VAULT_FIXTURES_DIR); }

    // Find the one census slice whose subtree path ends with `suffix`, or a
    // default-constructed slice (kind Unknown) if none — the caller asserts.
    static CensusSlice endingWith(const QList<CensusSlice>& slices, const QString& suffix)
    {
        for (const CensusSlice& s : slices)
            if (s.subtreePath.endsWith(suffix))
                return s;
        return CensusSlice{};
    }
    static CensusSlice looseSlice(const QList<CensusSlice>& slices)
    {
        for (const CensusSlice& s : slices)
            if (s.loose)
                return s;
        return CensusSlice{};
    }

    // Find the one browse node of a given type, or a default-constructed node (nodeType Folder,
    // empty key) if none — the caller asserts on the type it expects.
    static BrowseNode onlyNode(const QList<BrowseNode>& nodes)
    {
        return nodes.size() == 1 ? nodes.first() : BrowseNode{};
    }
    static BrowseNode nodeOfType(const QList<BrowseNode>& nodes, BrowseNodeType type)
    {
        for (const BrowseNode& n : nodes)
            if (n.nodeType == type)
                return n;
        return BrowseNode{};
    }

private slots:
    void flat_downloads_form_shows_with_one_episode();
    void kind_for_file_data();
    void kind_for_file();
    void classify_mixed_leaf_flags_and_leftovers();
    void census_mixed_root_yields_kind_pure_slices();
    void census_scan_ignore_needle_excludes_subtree();
    void census_mixed_leaf_flagged_with_leftover();
    void census_survives_accent_filename();
    void title_cleaner_data();
    void title_cleaner();
    // ── Qualified release year, preserving leading numeric title words ──
    void parsed_year_data();
    void parsed_year();
    void catalogueRejectsAmbiguousEpisode();
    void season_episode_data();
    void season_episode();
    void season_like_climb_collapses_seasons_but_not_embedded();
    void walk_depth_cap_stops_deep_recursion();
    void walk_cancellation_returns_early();
    // ── Absolute-numbering episode grammar (browse-face execution plan, Slice 1) ──
    void absolute_episode_grammar_data();
    void absolute_episode_grammar();
    void episode_number_prefers_sxxexx_over_absolute();
    void browse_leaf_episode_grammar_boundaries_data();
    void browse_leaf_episode_grammar_boundaries();
    // ── Browse-collapse planner: the five real library shapes ──
    void browse_collapse_one_film_folder_folds_companions_and_extras();
    void browse_collapse_sibling_season_folders_fold_to_one_show();
    void browse_collapse_nested_season_folder_reports_honest_presence();
    void browse_collapse_nested_show_keeps_media_bearing_bonus_folder();
    void browse_collapse_flat_absolute_numbered_folder_is_a_show();
    void browse_collapse_season_episode_wall_fact_line_has_season_colon_and_quality();
    void browse_collapse_loose_clips_folder_stays_a_folder();
    void browse_collapse_embedded_season_token_is_not_swallowed();
};

void tst_vault_kit::kind_for_file_data()
{
    QTest::addColumn<QString>("path");
    QTest::addColumn<QString>("kind");
    QTest::newRow("cbz_is_comic")   << "X/Berserk v01.cbz"        << "comic";
    QTest::newRow("cbr_is_comic")   << "X/Akira.cbr"              << "comic";
    QTest::newRow("epub_is_book")   << "X/Dune.epub"              << "book";
    // Regression guard: a loose .txt is release junk, NOT a book — counting it as one shelved
    // movie folders (video + junk .txt) under Books via the tie-break. (2026-08-09)
    QTest::newRow("txt_is_not_book") << "X/YIFYStatus.com.txt"    << "unknown";
    QTest::newRow("mkv_is_video")   << "X/S01E01.mkv"             << "video";
    QTest::newRow("mp4_is_video")   << "X/clip.mp4"               << "video";
    QTest::newRow("jpg_is_unknown") << "X/cover.jpg"              << "unknown";
    QTest::newRow("noext_unknown")  << "X/README"                 << "unknown";
}

void tst_vault_kit::kind_for_file()
{
    QFETCH(QString, path);
    QFETCH(QString, kind);
    QCOMPARE(kindName(kindForFile(path)), kind);
}

void tst_vault_kit::classify_mixed_leaf_flags_and_leftovers()
{
    // A real book (.epub) as the non-dominant leftover — .txt is no longer a book format.
    const QStringList files = {
        "leaf/Akira 01.cbz", "leaf/Akira 02.cbz", "leaf/notes.epub"
    };
    const LeafClassification c = classifyLeaf(files);
    QCOMPARE(kindName(c.dominant), QStringLiteral("comic"));
    QVERIFY(c.mixed);
    QCOMPARE(c.counts.value(MediaKind::Comic), 2);
    QCOMPARE(c.counts.value(MediaKind::Book), 1);
    QCOMPARE(c.leftovers.size(), 1);
    QVERIFY(c.leftovers.first().endsWith(QStringLiteral("notes.epub")));
}

void tst_vault_kit::census_mixed_root_yields_kind_pure_slices()
{
    const QList<CensusSlice> slices = census(fixtures() + "/mixed-root");
    QCOMPARE(slices.size(), 5);

    const CensusSlice berserk = endingWith(slices, "Berserk");
    QCOMPARE(kindName(berserk.kind), QStringLiteral("comic"));
    QCOMPARE(berserk.count, 3);
    QVERIFY(!berserk.mixed);
    QVERIFY(!berserk.loose);
    QVERIFY(berserk.sampleTitles.contains(QStringLiteral("Berserk")));

    const CensusSlice dune = endingWith(slices, "Dune");
    QCOMPARE(kindName(dune.kind), QStringLiteral("book"));
    QCOMPARE(dune.count, 2);

    const CensusSlice sopranos = endingWith(slices, "The Sopranos");
    QCOMPARE(kindName(sopranos.kind), QStringLiteral("video"));
    QCOMPARE(sopranos.count, 3); // S01E01, S01E02, S02E01 — flattened across seasons

    const CensusSlice sample = endingWith(slices, "SAMPLE");
    QCOMPARE(kindName(sample.kind), QStringLiteral("video"));

    const CensusSlice loose = looseSlice(slices);
    QCOMPARE(kindName(loose.kind), QStringLiteral("comic"));
    QCOMPARE(loose.count, 1);
    QVERIFY(loose.loose);
}

void tst_vault_kit::census_scan_ignore_needle_excludes_subtree()
{
    const QList<CensusSlice> plain = census(fixtures() + "/mixed-root");
    QVERIFY(kindName(endingWith(plain, "SAMPLE").kind) == QStringLiteral("video"));

    const QList<CensusSlice> filtered =
        census(fixtures() + "/mixed-root", QStringList{QStringLiteral("sample")});
    QCOMPARE(filtered.size(), 4);
    QCOMPARE(kindName(endingWith(filtered, "SAMPLE").kind), QStringLiteral("unknown"));
}

void tst_vault_kit::census_mixed_leaf_flagged_with_leftover()
{
    const QList<CensusSlice> slices = census(fixtures() + "/mixed-leaf");
    QCOMPARE(slices.size(), 1);
    const CensusSlice akira = slices.first();
    QVERIFY(akira.subtreePath.endsWith(QStringLiteral("Akira")));
    QCOMPARE(kindName(akira.kind), QStringLiteral("comic"));
    QCOMPARE(akira.count, 2);
    QVERIFY(akira.mixed);
    QCOMPARE(akira.leftovers.size(), 1);
    QVERIFY(akira.leftovers.first().endsWith(QStringLiteral("notes.epub")));
}

void tst_vault_kit::census_survives_accent_filename()
{
    // The comic file carries U+00B4 (ACUTE ACCENT) in its name — the walker
    // must find it, not choke on the non-ASCII path.
    const QList<CensusSlice> slices = census(fixtures() + "/accent-root");
    QCOMPARE(slices.size(), 1);
    QCOMPARE(kindName(slices.first().kind), QStringLiteral("comic"));
    QCOMPARE(slices.first().count, 1);
}

void tst_vault_kit::title_cleaner_data()
{
    QTest::addColumn<QString>("raw");
    QTest::addColumn<QString>("expected");
    QTest::newRow("plain_unchanged")     << "Berserk"                          << "Berserk";
    QTest::newRow("unbracketed_release_suffix") << "Lolita 1962 720p BRrip_scOrp_sujaidr" << "Lolita";
    QTest::newRow("hdrip_release_suffix") << "What.We.Do.In.The.Shadows.2014.HDRip.x264-COX" << "What We Do In The Shadows";
    QTest::newRow("bracketed_release_credit") << "The Killing (1956 - Stanley Kubrick).DVDRip.XviD" << "The Killing";
    QTest::newRow("other_release_credit") << "Another Film (1996 - A Director).DVDRip.XviD" << "Another Film";
    QTest::newRow("numeric_title_1917_technical_release") << "1917.2019.1080p.BluRay.x264" << "1917";
    QTest::newRow("ordinary_words_before_technical_facts") << "A Film 1984 Aftermath 1080p" << "A Film 1984 Aftermath";
    QTest::newRow("quality_stripped")    << "One.Piece.1080p"                  << "One Piece";
    QTest::newRow("season_preserved")    << "Attack on Titan Season 3"         << "Attack on Titan Season 3";
    QTest::newRow("stray_num_scrubbed")  << "The Sopranos -6 Season 1 1080p"   << "The Sopranos Season 1";
    // A multi-season folder is a show root spanning seasons — collapse to the bare show
    // name, never the doubled "Season 1 Season 5" artifact (Slice 11 Thread C).
    QTest::newRow("multi_season_short")  << "The Wire S01 S05"                 << "The Wire";
    QTest::newRow("multi_season_worded") << "The Wire Season 1 Season 5"       << "The Wire";
    QTest::newRow("too_short_keeps_raw") << "A"                                << "A";
    // Real folder from Hemanth's library (bracket-noise ordering bug, browse-face plan Slice 2
    // addendum): stripNoiseBracketChunks used to run AFTER the blanket '.'->' ' replace, so
    // "[5.1]" had already become "[5 1]" by the time the noise test ran — a two-token fragment
    // that fails "pure numeric" and slips through as stray "5 1" / "YTS MX" title noise.
    // Pre-fix baseline (confirmed live before this fix): "Spider-Man No Way Home 5 1 YTS MX".
    QTest::newRow("audio_channel_and_site_tag_stripped")
        << "Spider-Man No Way Home (2021) [1080p] [WEBRip] [5.1] [YTS.MX]"
        << "Spider-Man No Way Home";
    // A DDP-prefixed channel tag (no space before the digits) and a different release-site
    // domain tag — proves the fix is a general pattern, not a one-off string match.
    QTest::newRow("ddp_audio_tag_and_domain_tag_stripped")
        << "Movie Name (2019) [2160p] [DDP5.1] [RARBG.to]"
        << "Movie Name";
    QTest::newRow("real_sopranos_compact_audio")
        << "The.Sopranos.Complete.1080p.Bluray.10bit.x265.AAC.51-HazMatt"
        << "The Sopranos";
    QTest::newRow("art_movie_release_tail")
        << "Barry Lyndon (1975) 1080p BluRay 5.1Ch x265 HEVC SUJAIDR"
        << "Barry Lyndon";
    QTest::newRow("subtitle_after_year_is_not_release_tail")
        << "A Film (1984) Aftermath"
        << "A Film Aftermath";
    QTest::newRow("real_band_of_brothers_channel_suffix")
        << "Band.Of.Brothers.HBO.Mini-Series.1080p.5.1Ch.BluRay.ReEnc-DeeJayAhmed"
        << "Band Of Brothers";
    QTest::newRow("real_wire_season_release_tags")
        << "The.Wire.Season.01.S01.Complete.REMASTERED.720p.WEB-DL.2CH.x265.HEVC-PSA"
        << "The Wire Season 1";
    QTest::newRow("numeric_title_51") << "51" << "51";
    QTest::newRow("numeric_title_24") << "24" << "24";
    QTest::newRow("numeric_title_apollo") << "Apollo.13.1080p.AAC.5.1" << "Apollo 13";
    QTest::newRow("numeric_title_district") << "District.9.1080p.2CH" << "District 9";
    QTest::newRow("numeric_title_room") << "Room.237" << "Room 237";
    QTest::newRow("numeric_title_2001") << "2001.A.Space.Odyssey" << "2001 A Space Odyssey";
    QTest::newRow("numeric_title_2001_release") << "2001 A Space Odyssey (1968)" << "2001 A Space Odyssey";
    QTest::newRow("numeric_title_1917_release") << "1917 (2019)" << "1917";
    QTest::newRow("numeric_title_1984_release") << "1984 (1984)" << "1984";
    QTest::newRow("numeric_title_1984_compact_release") << "1984(1984)" << "1984";
    QTest::newRow("bare_four_digit_title") << "1984" << "1984";
    QTest::newRow("bare_numeric_1917") << "1917" << "1917";
    QTest::newRow("bare_numeric_2001") << "2001" << "2001";
    QTest::newRow("leading_year_title_words") << "2001 Tales After Midnight" << "2001 Tales After Midnight";
}

void tst_vault_kit::title_cleaner()
{
    QFETCH(QString, raw);
    QFETCH(QString, expected);
    QCOMPARE(cleanMediaFolderTitle(raw), expected);
}

void tst_vault_kit::parsed_year_data()
{
    QTest::addColumn<QString>("raw");
    QTest::addColumn<int>("year");
    QTest::newRow("hdrip_release_year") << QStringLiteral("What.We.Do.In.The.Shadows.2014.HDRip.x264-COX") << 2014;
    QTest::newRow("release_credit_year") << QStringLiteral("The Killing (1956 - Stanley Kubrick).DVDRip.XviD") << 1956;
    QTest::newRow("unqualified_year_credit") << QStringLiteral("A Film (1984 - Aftermath)") << 0;

    // Vault ux uplift S16 — the cleaner's own find, captured for the identifier.
    QTest::newRow("trailing_bracket_year")  << QStringLiteral("Dune (2021)")     << 2021;
    QTest::newRow("numeric_title_suffix_is_not_release_year") << QStringLiteral("Blade Runner 2049") << 0;
    QTest::newRow("leading_numeric_title")  << QStringLiteral("2021 Dune")      << 0;
    QTest::newRow("embedded_title_year")    << QStringLiteral("The Wire S01E05 2002 1080p") << 2002;
    QTest::newRow("no_year")                << QStringLiteral("Dune")           << 0;
    QTest::newRow("two_digit_season_is_not_a_year") << QStringLiteral("Vol 2")  << 0;
    QTest::newRow("three_digit_is_not_a_year") << QStringLiteral("episode 033") << 0;
    QTest::newRow("future_numeric_title_is_not_release_year") << QStringLiteral("Horizon 2077") << 0;
    QTest::newRow("numeric_title_release") << QStringLiteral("2001 A Space Odyssey (1968)") << 1968;
    QTest::newRow("numeric_title_square_release") << QStringLiteral("2001 A Space Odyssey [1968]") << 1968;
    QTest::newRow("numeric_title_1917_release") << QStringLiteral("1917 (2019)") << 2019;
    QTest::newRow("numeric_title_1984_release") << QStringLiteral("1984 (1984)") << 1984;
    QTest::newRow("numeric_title_without_release") << QStringLiteral("2001 A Space Odyssey") << 0;
    QTest::newRow("bare_1984") << QStringLiteral("1984") << 0;
    QTest::newRow("bare_1917") << QStringLiteral("1917") << 0;
    QTest::newRow("bare_2001") << QStringLiteral("2001") << 0;
    QTest::newRow("year_inside_ordinary_words") << QStringLiteral("A Film 1984 Aftermath") << 0;
    QTest::newRow("last_qualified_year") << QStringLiteral("2001 A Space Odyssey 1968 1080p") << 1968;
    QTest::newRow("real_odyssey_held_filename") << QStringLiteral("2001.A.Space.Odyssey.1968.720p.BrRip.x264.YIFY.mp4") << 1968;
    QTest::newRow("release_before_season") << QStringLiteral("Show 2002 S01E05") << 2002;
}

void tst_vault_kit::parsed_year()
{
    QFETCH(QString, raw);
    QFETCH(int, year);
    QCOMPARE(parsedTitleYear(raw), year);
}

void tst_vault_kit::catalogueRejectsAmbiguousEpisode()
{
    const auto first = QVariantMap{{"id", "tt1:1:1"}, {"season", 1}, {"episode", 1}, {"name", "Departure"}};
    const auto second = QVariantMap{{"id", "tt1:1:2"}, {"season", 1}, {"episode", 2}, {"name", "Arrival"}};
    const auto special = QVariantMap{{"id", "tt1:0:1"}, {"season", 0}, {"episode", 1}, {"name", "Special"}};
    const auto show = QStringLiteral("Example Show");
    const auto catalogue = EpisodeCatalogue::fromVideos(QStringLiteral("tt1"), {first, second, special});
    QVERIFY(catalogue.matchFile("Example Show S9999999999E01.mkv", show).isEmpty());
    QCOMPARE(catalogue.matchFile("Example Show S00E01.mkv", show).value("episode").toInt(), 1);

    QVERIFY(catalogue.matchFile("Example Show S01E01 1080p S01E02.mkv", show).isEmpty());
    QVERIFY(catalogue.matchFile("Example Show S01E01E02.mkv", show).isEmpty());
    QCOMPARE(catalogue.matchFile("Example.Show.S01E01.x264.mkv", show).value("episode").toInt(), 1);
    QCOMPARE(catalogue.matchFile("Example Show S01E01 1920x1080.mkv", show).value("episode").toInt(), 1);

    const auto duplicate = EpisodeCatalogue::fromVideos(QStringLiteral("tt1"), {first, first, second});
    QVERIFY(duplicate.matchFile("Example Show S01E01.mkv", show).isEmpty());
    QVERIFY(duplicate.matchFile("Departure.mkv", show).isEmpty());
    QCOMPARE(duplicate.matchFile("Example Show S01E02.mkv", show).value("episode").toInt(), 2);
}

void tst_vault_kit::season_episode_data()
{
    QTest::addColumn<QString>("name");
    QTest::addColumn<bool>("matched");
    QTest::addColumn<int>("season");
    QTest::addColumn<int>("episode");
    QTest::newRow("dotted_s01e02")  << "The.Sopranos.S01E02.mkv" << true  << 1  << 2;
    QTest::newRow("lower_s2e10")    << "show.s2e10.mkv"          << true  << 2  << 10;
    QTest::newRow("bare_s01e01")    << "S01E01"                  << true  << 1  << 1;
    QTest::newRow("no_episode")     << "random-movie.mkv"        << false << 0  << 0;
    // Jellyfin's NxNN grammar, from Hemanth's library; resolutions and ratios stay out.
    QTest::newRow("x_1x01")         << "Battlestar Galactica 1x01 33.mkv" << true << 1 << 1;
    QTest::newRow("x_14x01")        << "Batman 14x01 Heart of Ice.mkv" << true << 14 << 1;
    QTest::newRow("x_bracketed")    << "Show [2x06] Title.avi"  << true  << 2  << 6;
    QTest::newRow("x_resolution")   << "Clip.1920x1080.mkv"      << false << 0  << 0;
    QTest::newRow("x_resolution_p") << "Clip 1280x720p.mkv"      << false << 0  << 0;
    QTest::newRow("x_aspect")       << "Trailer 16x9.mp4"        << false << 0  << 0;
}

void tst_vault_kit::season_episode()
{
    QFETCH(QString, name);
    QFETCH(bool, matched);
    QFETCH(int, season);
    QFETCH(int, episode);
    const SeasonEpisode se = parseSeasonEpisode(name);
    QCOMPARE(se.matched, matched);
    if (matched) {
        QCOMPARE(se.season, season);
        QCOMPARE(se.episode, episode);
    }
}

void tst_vault_kit::season_like_climb_collapses_seasons_but_not_embedded()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    QDir base(tmp.path());

    QVERIFY(base.mkpath(QStringLiteral("The Sopranos/Season 5")));
    QVERIFY(base.mkpath(QStringLiteral("Community Season 1 [1080p]")));
    const QString ep1 = base.filePath(QStringLiteral("The Sopranos/Season 5/ep.mkv"));
    const QString ep2 = base.filePath(QStringLiteral("Community Season 1 [1080p]/ep.mkv"));
    { QFile f(ep1); QVERIFY(f.open(QIODevice::WriteOnly)); f.write("x"); }
    { QFile f(ep2); QVERIFY(f.open(QIODevice::WriteOnly)); f.write("x"); }

    // Bare "Season 5" is climbed past → collapses to the show root.
    QVERIFY(showRootForEpisodePath(ep1).endsWith(QStringLiteral("The Sopranos")));
    // "Community Season 1 [1080p]" merely embeds the token → that folder IS the root.
    QVERIFY(showRootForEpisodePath(ep2).endsWith(QStringLiteral("[1080p]")));
}

void tst_vault_kit::walk_depth_cap_stops_deep_recursion()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    QDir base(tmp.path());

    // A shallow file (depth 1) is found; a file buried 40 levels deep is past
    // kMaxWalkDepth (32) and must NOT be returned.
    QVERIFY(base.mkpath(QStringLiteral("shallow")));
    { QFile f(base.filePath(QStringLiteral("shallow/near.cbz")));
      QVERIFY(f.open(QIODevice::WriteOnly)); f.write("x"); }

    QString deep = QStringLiteral("deep");
    for (int i = 0; i < 40; ++i)
        deep += QStringLiteral("/d");
    QVERIFY(base.mkpath(deep));
    { QFile f(base.filePath(deep + QStringLiteral("/buried.cbz")));
      QVERIFY(f.open(QIODevice::WriteOnly)); f.write("x"); }

    const QStringList found = walkFiles(tmp.path(), comicFilters());
    bool sawNear = false, sawBuried = false;
    for (const QString& p : found) {
        if (p.endsWith(QStringLiteral("near.cbz")))   sawNear = true;
        if (p.endsWith(QStringLiteral("buried.cbz"))) sawBuried = true;
    }
    QVERIFY(sawNear);
    QVERIFY(!sawBuried);
}

void tst_vault_kit::walk_cancellation_returns_early()
{
    CancellationToken token;
    token.cancel(); // pre-cancelled
    const QStringList found =
        walkFiles(fixtures() + "/mixed-root", allMediaFilters(), &token);
    QVERIFY(found.isEmpty());
}

void tst_vault_kit::absolute_episode_grammar_data()
{
    QTest::addColumn<QString>("name");
    QTest::addColumn<bool>("matched");
    QTest::addColumn<bool>("absolute");
    QTest::addColumn<int>("episode");
    // The real Gintama filename from Hemanth's library — SxxExx-less, fansub "- NNN" convention.
    QTest::newRow("gintama_003")
        << QStringLiteral("[Judas] Gintama - 003 [BD 1080p][HEVC x265 10bit][Eng-Subs].mkv")
        << true << true << 3;
    QTest::newRow("gintama_001") << QStringLiteral("[Judas] Gintama - 001 [BD 1080p].mkv")
                                  << true << true << 1;
    // A 4-digit year after " - " must NOT be read as an absolute episode number.
    QTest::newRow("year_not_episode") << QStringLiteral("Movie - 2021 [1080p].mkv")
                                       << false << false << 0;
    // No spaced hyphen at all: a plain resolution/codec tag never matches.
    QTest::newRow("no_hyphen_token") << QStringLiteral("Random.Clip.1080p.mp4")
                                      << false << false << 0;
    // A bare release-range token ("1-5") carries no surrounding whitespace around '-' — must
    // not be mistaken for an absolute episode number either.
    QTest::newRow("range_token_not_episode")
        << QStringLiteral("The Wire Season 1-5 S01-S05.mkv") << false << false << 0;
    QTest::newRow("ep_prefix") << QStringLiteral("Show EP05 [720p].mkv") << true << true << 5;
    QTest::newRow("episode_word") << QStringLiteral("Show Episode 12.mkv") << true << true << 12;
}

void tst_vault_kit::absolute_episode_grammar()
{
    QFETCH(QString, name);
    QFETCH(bool, matched);
    QFETCH(bool, absolute);
    QFETCH(int, episode);
    const SeasonEpisode se = parseAbsoluteEpisode(name);
    QCOMPARE(se.matched, matched);
    QCOMPARE(se.absolute, absolute);
    if (matched)
        QCOMPARE(se.episode, episode);
}

void tst_vault_kit::episode_number_prefers_sxxexx_over_absolute()
{
    // An explicit SxxExx marking always wins over the absolute grammar, even when a filename
    // could plausibly read either way.
    const SeasonEpisode se = parseEpisodeNumber(QStringLiteral("The.Sopranos.S01E02.mkv"));
    QVERIFY(se.matched);
    QVERIFY(!se.absolute);
    QCOMPARE(se.season, 1);
    QCOMPARE(se.episode, 2);

    // No SxxExx present: falls through to absolute numbering.
    const SeasonEpisode abs = parseEpisodeNumber(
        QStringLiteral("[Judas] Gintama - 003 [BD 1080p][HEVC x265 10bit][Eng-Subs].mkv"));
    QVERIFY(abs.matched);
    QVERIFY(abs.absolute);
    QCOMPARE(abs.episode, 3);

    // Neither grammar fires: honest no-match, not a wrong guess.
    const SeasonEpisode none = parseEpisodeNumber(QStringLiteral("random-movie.mkv"));
    QVERIFY(!none.matched);
}

// Characterize the existing filename grammar at the browse boundary. A bare hyphen
// fixture is a clip; it must not be used as evidence that anime episodes are unreachable.
void tst_vault_kit::browse_leaf_episode_grammar_boundaries_data()
{
    QTest::addColumn<QString>("fileName");
    QTest::addColumn<QString>("nodeType");
    QTest::addColumn<int>("episodeNumber");
    QTest::newRow("spaced-anime-episode") << QStringLiteral("anime - 001.mkv")
        << QStringLiteral("episode") << 1;
    QTest::newRow("bare-hyphen-clip") << QStringLiteral("anime-001.mkv")
        << QStringLiteral("clip") << 0;
    QTest::newRow("year-is-not-episode") << QStringLiteral("anime - 2021.mkv")
        << QStringLiteral("clip") << 0;
    QTest::newRow("normal-season-episode") << QStringLiteral("Show.S01E01.mkv")
        << QStringLiteral("episode") << 1;
}

void tst_vault_kit::browse_leaf_episode_grammar_boundaries()
{
    QFETCH(QString, fileName);
    QFETCH(QString, nodeType);
    QFETCH(int, episodeNumber);
    QTemporaryDir dir;
    QVERIFY(dir.isValid());
    const QString path = dir.filePath(fileName);
    { QFile file(path); QVERIFY(file.open(QIODevice::WriteOnly)); }

    QList<BrowseNode> nodes = planBrowseLevel(dir.path());
    if (nodes.size() == 1 && nodes.first().nodeType == BrowseNodeType::Show) {
        const auto seasons = planBrowseLevel(nodes.first().key);
        QCOMPARE(seasons.size(), 1);
        nodes = planBrowseLevel(seasons.first().key);
    }
    QCOMPARE(nodes.size(), 1);
    const BrowseNode& node = nodes.first();
    QCOMPARE(browseNodeTypeName(node.nodeType), nodeType);
    QCOMPARE(node.path.toCaseFolded(), path.toCaseFolded());
    QCOMPARE(node.key.toCaseFolded(), path.toCaseFolded());
    QCOMPARE(node.episodeNumber, episodeNumber);
}

void tst_vault_kit::browse_collapse_one_film_folder_folds_companions_and_extras()
{
    // Real shape: Spider-Man No Way Home — one film, a subtitle + a Subs/ folder (companions),
    // an Extras/ and a Featurettes/ folder (folded, never counted, never their own tile), and
    // two junk files (a status .txt and a stray .jpg) that were never media to begin with.
    const QString root = fixtures() + "/browse-film";
    const QList<BrowseNode> nodes = planBrowseLevel(root);
    QCOMPARE(nodes.size(), 1); // companions/extras/junk contribute NO extra tiles

    const BrowseNode film = onlyNode(nodes);
    QCOMPARE(film.nodeType, BrowseNodeType::Film);
    QCOMPARE(film.mediaCount, 1); // the two Extras/Featurettes trailers never counted
    const QString rawName = QStringLiteral(
        "Spider-Man No Way Home (2021) [1080p] [WEBRip] [5.1] [YTS.MX]");
    QCOMPARE(film.displayTitle, cleanMediaFolderTitle(rawName));
    QVERIFY(film.path.endsWith(rawName));
}

void tst_vault_kit::browse_collapse_sibling_season_folders_fold_to_one_show()
{
    // Real shape: Loki Season 1 and Season 2 as SEPARATE sibling folders — must collapse to
    // ONE show tile (locked design #8), not two.
    const QString root = fixtures() + "/browse-show-siblings";
    const QList<BrowseNode> nodes = planBrowseLevel(root);
    QCOMPARE(nodes.size(), 1);

    const BrowseNode show = onlyNode(nodes);
    QCOMPARE(show.nodeType, BrowseNodeType::Show);
    QCOMPARE(show.displayTitle, QStringLiteral("Loki"));
    QCOMPARE(show.heldSeasons, (QList<int>{1, 2}));
    QCOMPARE(show.physicalFact, QStringLiteral("2 seasons"));
    QVERIFY(show.key.contains(QStringLiteral("::show::loki")));

    // Drilling into the collapsed show hands back its two seasons, in order, each pointing at
    // its REAL sibling folder — the collapse never destroys the underlying structure.
    const QList<BrowseNode> seasons = planBrowseLevel(show.key);
    QCOMPARE(seasons.size(), 2);
    QCOMPARE(seasons.at(0).nodeType, BrowseNodeType::Season);
    QCOMPARE(seasons.at(0).seasonNumber, 1);
    QCOMPARE(seasons.at(0).mediaCount, 2);
    QVERIFY(seasons.at(0).path.contains(QStringLiteral("Season 1")));
    QCOMPARE(seasons.at(1).seasonNumber, 2);
    QCOMPARE(seasons.at(1).mediaCount, 2);
    QVERIFY(seasons.at(1).path.contains(QStringLiteral("Season 2")));
}

void tst_vault_kit::browse_collapse_nested_season_folder_reports_honest_presence()
{
    // Real shape: "The Wire ... Season 1-5 S01-S05 ..." claims five seasons in its own name but
    // the disk holds only a "Season 4" subfolder — the tile must say so honestly, not claim 5.
    const QString root = fixtures() + "/browse-show-nested";
    const QList<BrowseNode> nodes = planBrowseLevel(root);
    QCOMPARE(nodes.size(), 1);

    const BrowseNode show = onlyNode(nodes);
    QCOMPARE(show.nodeType, BrowseNodeType::Show);
    const QString rawName = QStringLiteral(
        "The Wire (2002) Season 1-5 S01-S05 [1080p] [BluRay] [5.1]");
    QCOMPARE(show.displayTitle, cleanMediaFolderTitle(rawName));
    QCOMPARE(show.claimedSeasons, (QList<int>{1, 2, 3, 4, 5}));
    QCOMPARE(show.heldSeasons, (QList<int>{4}));
    QCOMPARE(show.physicalFact, QStringLiteral("Season 4 only"));
    QVERIFY(show.path.endsWith(rawName)); // a REAL folder, not a sentinel — one folder, nested

    // Drilling in hands back exactly the one held season.
    const QList<BrowseNode> seasons = planBrowseLevel(show.key);
    QCOMPARE(seasons.size(), 1);
    QCOMPARE(seasons.first().nodeType, BrowseNodeType::Season);
    QCOMPARE(seasons.first().seasonNumber, 4);
    QCOMPARE(seasons.first().mediaCount, 2);
}

void tst_vault_kit::browse_collapse_nested_show_keeps_media_bearing_bonus_folder()
{
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    QDir base(tmp.path());
    QVERIFY(base.mkpath(QStringLiteral("Show/Season 1")));
    QVERIFY(base.mkpath(QStringLiteral("Show/Bonus")));
    { QFile f(base.filePath(QStringLiteral("Show/Season 1/Show.S01E01.mkv")));
      QVERIFY(f.open(QIODevice::WriteOnly)); f.write("x"); }
    { QFile f(base.filePath(QStringLiteral("Show/Bonus/Behind the Scenes.mkv")));
      QVERIFY(f.open(QIODevice::WriteOnly)); f.write("x"); }
    QVERIFY(base.mkpath(QStringLiteral("Show/Subs")));
    { QFile f(base.filePath(QStringLiteral("Show/Subs/english.srt")));
      QVERIFY(f.open(QIODevice::WriteOnly)); f.write("x"); }

    const QList<BrowseNode> shows = planBrowseLevel(tmp.path());
    QCOMPARE(shows.size(), 1);
    QCOMPARE(shows.first().nodeType, BrowseNodeType::Show);

    const QList<BrowseNode> children = planBrowseLevel(shows.first().path);
    QCOMPARE(children.size(), 2); // Season 1 + Bonus; subtitle-only Subs stays folded.
    QCOMPARE(children.at(0).nodeType, BrowseNodeType::Season);
    QCOMPARE(children.at(0).seasonNumber, 1);
    QCOMPARE(children.at(1).nodeType, BrowseNodeType::Folder);
    QCOMPARE(children.at(1).displayTitle, QStringLiteral("Bonus"));
    QCOMPARE(children.at(1).mediaCount, 1);

    const QList<BrowseNode> bonusRows = planBrowseLevel(children.at(1).path);
    QCOMPARE(bonusRows.size(), 1);
    QCOMPARE(bonusRows.first().nodeType, BrowseNodeType::Clip);
}

void tst_vault_kit::browse_collapse_flat_absolute_numbered_folder_is_a_show()
{
    // Real shape: Gintama — absolute-numbered episodes directly in one folder, no season
    // subfolders at all. Today's SxxExx-only grammar could not resolve "- 003"; Slice 1's
    // combined grammar must.
    const QString root = fixtures() + "/browse-show-absolute";
    const QList<BrowseNode> nodes = planBrowseLevel(root);
    QCOMPARE(nodes.size(), 1);

    const BrowseNode show = onlyNode(nodes);
    QCOMPARE(show.nodeType, BrowseNodeType::Show);
    const QString rawName = QStringLiteral(
        "[Judas] Gintama 001-367 (Seasons 1-10) [BD 1080p][HEVC x265 10bit][Eng-Subs]");
    QCOMPARE(show.displayTitle, cleanMediaFolderTitle(rawName));
    QCOMPARE(show.mediaCount, 3); // the fixture's 3 stub episodes
    QCOMPARE(show.physicalFact, QStringLiteral("3 episodes"));
    QVERIFY(show.path.endsWith(rawName));

    // Drilling in resolves the absolute-numbered episodes directly (no season band — there is
    // no season subfolder to hold one).
    const QList<BrowseNode> episodes = planBrowseLevel(show.path);
    QCOMPARE(episodes.size(), 3);
    for (const BrowseNode& ep : episodes) {
        QCOMPARE(ep.nodeType, BrowseNodeType::Episode);
        QVERIFY(ep.episodeNumber >= 1 && ep.episodeNumber <= 3);
    }
    // "- 003" resolves to episode 3 — the exact case the plan names. Slice 8: the fact line
    // gains a " · <quality>" suffix parsed from the same filename (the real fixture name
    // carries "BD 1080p" — no season is known for absolute numbering, so "Episode 3" stays
    // un-prefixed rather than inventing a season it does not have).
    const BrowseNode e3 = [&]() {
        for (const BrowseNode& ep : episodes)
            if (ep.episodeNumber == 3)
                return ep;
        return BrowseNode{};
    }();
    QCOMPARE(e3.physicalFact, QStringLiteral("Episode 3 · 1080p"));
}

void tst_vault_kit::browse_collapse_season_episode_wall_fact_line_has_season_colon_and_quality()
{
    // Real shape: The Wire's held Season 4 — explicit SxxExx files carry BOTH a known season
    // AND a resolution/source tag (execution plan Slice 8's episode fact line: "S<season>:E
    // <episode> · <quality>", the wide-card grid's one physical fact).
    const QString root = fixtures() + "/browse-show-nested";
    const QList<BrowseNode> shows = planBrowseLevel(root);
    QCOMPARE(shows.size(), 1);
    const QList<BrowseNode> seasons = planBrowseLevel(shows.first().key);
    QCOMPARE(seasons.size(), 1);
    const QList<BrowseNode> episodes = planBrowseLevel(seasons.first().path);
    QCOMPARE(episodes.size(), 2);

    const BrowseNode e1 = [&]() {
        for (const BrowseNode& ep : episodes)
            if (ep.episodeNumber == 1)
                return ep;
        return BrowseNode{};
    }();
    QCOMPARE(e1.nodeType, BrowseNodeType::Episode);
    QCOMPARE(e1.seasonNumber, 4);
    // "The.Wire.S04E01.1080p.BluRay.x264.mkv" — resolution AND source token both present.
    QCOMPARE(e1.physicalFact, QStringLiteral("S4:E1 · 1080p BluRay"));
}

void tst_vault_kit::browse_collapse_loose_clips_folder_stays_a_folder()
{
    // Real shape: a Cricket folder of loose, unrelated highlight clips — no episode grammar
    // applies to any of them, so this must NOT collapse to a show (or a film).
    const QString root = fixtures() + "/browse-clips";
    const QList<BrowseNode> nodes = planBrowseLevel(root);
    QCOMPARE(nodes.size(), 1);

    const BrowseNode folder = onlyNode(nodes);
    QCOMPARE(folder.nodeType, BrowseNodeType::Folder);
    QCOMPARE(folder.mediaCount, 4);
    QCOMPARE(folder.displayTitle, QStringLiteral("Cricket"));

    // Drilling in shows the clips directly, local-only (never episode-shaped, never a
    // catalogue's business — locked design: local-only is certain-and-yours).
    const QList<BrowseNode> clips = planBrowseLevel(folder.path);
    QCOMPARE(clips.size(), 4);
    for (const BrowseNode& c : clips)
        QCOMPARE(c.nodeType, BrowseNodeType::Clip);
}

void tst_vault_kit::browse_collapse_embedded_season_token_is_not_swallowed()
{
    // The existing anchored season-climb guard, proven again at the planner layer: a folder
    // whose name merely EMBEDS a season token ("Community Season 1 [1080p]") is not a bare
    // season directory — it must classify on its own content (here, one episode), never get
    // silently absorbed as if it were some other show's season.
    QTemporaryDir tmp;
    QVERIFY(tmp.isValid());
    QDir base(tmp.path());
    QVERIFY(base.mkpath(QStringLiteral("Community Season 1 [1080p]")));
    { QFile f(base.filePath(QStringLiteral("Community Season 1 [1080p]/Community.S01E01.mkv")));
      QVERIFY(f.open(QIODevice::WriteOnly)); f.write("x"); }

    const QList<BrowseNode> nodes = planBrowseLevel(tmp.path());
    QCOMPARE(nodes.size(), 1);
    QCOMPARE(nodes.first().nodeType, BrowseNodeType::Show);
    QCOMPARE(nodes.first().displayTitle, QStringLiteral("Community"));
}

void tst_vault_kit::flat_downloads_form_shows_with_one_episode()
{
    QTemporaryDir temp;
    const QString file = temp.path() + "/Slow Horses - S6E1 - Circle of Life - 20261030_200040.mp4";
    { QFile f(file); QVERIFY(f.open(QIODevice::WriteOnly)); f.write("video"); }
    auto shows = planBrowseLevel(temp.path());
    QCOMPARE(shows.size(), 1);
    QCOMPARE(shows.first().nodeType, BrowseNodeType::Show);
    QCOMPARE(shows.first().displayTitle, QStringLiteral("Slow Horses"));
    auto seasons = planBrowseLevel(shows.first().key);
    QCOMPARE(seasons.size(), 1);
    QCOMPARE(seasons.first().nodeType, BrowseNodeType::Season);
    QCOMPARE(seasons.first().seasonNumber, 6);
    auto episodes = planBrowseLevel(seasons.first().key);
    QCOMPARE(episodes.size(), 1);
    QCOMPARE(episodes.first().nodeType, BrowseNodeType::Episode);
    QCOMPARE(episodes.first().episodeNumber, 1);
    QCOMPARE(episodes.first().path.toCaseFolded(), file.toCaseFolded());
    const QString anime = temp.path() + "/[SubsPlease] One Piece - 1179 (1080p) [A02F35FE].mkv";
    { QFile f(anime); QVERIFY(f.open(QIODevice::WriteOnly)); f.write("video"); }
    shows = planBrowseLevel(temp.path());
    QCOMPARE(shows.size(), 2);
    const auto parsed = parseEpisodeNumber(QFileInfo(anime).fileName());
    QVERIFY(parsed.matched);
    QCOMPARE(parsed.episode, 1179);
}

QTEST_GUILESS_MAIN(tst_vault_kit)
#include "tst_vault_kit.moc"
