import QtQuick
import "../qml/MangaChapterGrouping.js" as Grouping

Item {
    id: root

    function fail(message) {
        console.error("MANGA_CHAPTER_GROUPING_FAIL: " + message)
        Qt.exit(1)
    }

    function check(condition, message) {
        if (!condition) fail(message)
    }

    function chapter(n, suffix) {
        return {
            id: "ch-" + String(n) + (suffix || ""),
            seriesId: "wc-series",
            canonicalSeriesId: "mal:1",
            number: n,
            label: "Chapter " + String(n),
            rawOrder: n
        }
    }

    function rangeRecord(volumes, looseStatus, looseNumbers) {
        return {
            source: "arc1",
            canonicalSeriesId: "mal:1",
            canonicalVolumeCountKnown: true,
            matchesCanonicalVolumeCount: true,
            looseStatus: looseStatus || "verified_none",
            looseChapterNumbers: looseNumbers || [],
            volumes: volumes
        }
    }

    Component.onCompleted: {
        var chapters = []
        for (var i = 1; i <= 25; ++i) chapters.push(chapter(i))
        var generic = Grouping.group(chapters, ({}), "mal:1")
        check(generic.mode === "generic", "no range record must use generic mode")
        check(generic.groups.length === 3, "25 chapters must make 3 generic groups")
        check(generic.groups[0].windows[0].chapters.length === 10, "generic group 1 must contain 10")
        check(generic.groups[1].windows[0].chapters.length === 10, "generic group 2 must contain 10")
        check(generic.groups[2].windows[0].chapters.length === 5, "generic group 3 must contain 5")
        check(generic.groups[0].windows[0].chapters[0].id === "ch-1", "grouping must preserve source order")
        check(generic.groups[2].windows[0].chapters[4].id === "ch-25", "grouping must preserve final item")

        var exactRanges = rangeRecord([
            { number: "1", rangeState: "known", chapterStart: "1", chapterEnd: "12", rangeStatus: "verified" },
            { number: "2", rangeState: "known", chapterStart: "13", chapterEnd: "25", rangeStatus: "verified" }
        ])
        var exact = Grouping.group(chapters, exactRanges, "mal:1")
        check(exact.mode === "exact-volume", "eligible ranges must prefer exact volumes")
        check(exact.groups.length === 2, "exact ranges must make two volume groups")
        check(exact.groups[0].label === "Volume 1", "first exact group label")
        check(exact.groups[0].windows.length === 2, "12-chapter volume must have two windows")
        check(exact.groups[0].windows[0].chapters.length === 10, "large exact volume first window budget")
        check(exact.groups[0].windows[1].chapters.length === 2, "large exact volume remainder")

        var conflicted = rangeRecord([
            { number: "1", rangeState: "conflict", chapterStart: "1", chapterEnd: "12", rangeStatus: "conflict" }
        ])
        var fallback = Grouping.group(chapters, conflicted, "mal:1")
        check(fallback.mode === "generic", "conflicting ranges must fall back")
        check(fallback.reason === "range-conflict", "conflict fallback reason must be observable")

        var looseChapters = []
        for (var j = 1; j <= 22; ++j) looseChapters.push(chapter(j))
        var withLoose = Grouping.group(looseChapters, rangeRecord([
            { number: "1", rangeState: "known", chapterStart: "1", chapterEnd: "10", rangeStatus: "verified" },
            { number: "2", rangeState: "known", chapterStart: "11", chapterEnd: "20", rangeStatus: "verified" }
        ], "verified_cross_checked", ["21", "22"]), "mal:1")
        check(withLoose.mode === "exact-volume", "verified loose tail can coexist with exact volumes")
        check(withLoose.groups.length === 3, "verified loose tail must become an honest generic group")
        check(withLoose.groups[2].kind === "loose", "loose group must be marked")
        check(withLoose.groups[2].windows[0].chapters.length === 2, "loose tail count")

        var mismatch = Grouping.group(chapters, exactRanges, "mal:999")
        check(mismatch.mode === "generic", "identity mismatch must fall back")
        check(mismatch.reason === "identity-mismatch", "identity mismatch reason")

        var partial = Grouping.withVaultChapterSources(chapters, [
            { path: "/vault/chapter1.cbz", chapterNumber: "1" },
            { path: "/vault/another/chapter1.cbz", chapterNumber: "1" },
            { path: "/vault/chapter1.cbz", chapterNumber: "1" },
            { path: "/vault/chapter2.cbz", chapterNumber: "2", away: true },
            { path: "/vault/chapters3-4.cbz", chapterNumber: "3", chapterEnd: "4" }
        ])
        check(partial.length === chapters.length, "Vault holdings must leave the full catalogue visible")
        check(partial[0].vaultSource.path === "/vault/chapter1.cbz", "only the owned chapter gets My Source")
        check(partial[0].vaultSources.length === 2, "both local copies are offered once")
        check(partial[0].vaultSources[1].path === "/vault/another/chapter1.cbz", "retain the second path")
        check(!partial[1].vaultSource && !partial[2].vaultSource, "away files and bundles must not be attached")

        var split = [
            { id: "old-1", number: 1, name: "Series 1", cataloguePosition: 4 },
            { id: "new-1", number: 1, name: "Series Next 1", cataloguePosition: 2 },
            { id: "old-2", number: 2, name: "Series 2", cataloguePosition: 3 },
            { id: "new-1.5", number: 1.5, name: "Series Next 1.5", cataloguePosition: 1 },
            { id: "new-2", number: 2, name: "Series Next 2", cataloguePosition: 0 }
        ]
        var joined = Grouping.withVaultChapterSources(split, [
            { path: "/vault/3.cbz", chapterNumber: "3" },
            { path: "/vault/3.5.cbz", chapterNumber: "3.5" }
        ])
        check(joined[2].id === "new-1" && joined[2].vaultSource.path === "/vault/3.cbz", "complete restart uses continuous numbering")
        check(joined[3].id === "new-1.5" && joined[3].vaultSource.path === "/vault/3.5.cbz", "decimal survives the arc offset")
        check(!joined[0].vaultSource && !joined[4].vaultSource, "missing chapters keep no false local sources")
        split[3].cataloguePosition = -1
        var uncertain = Grouping.withVaultChapterSources(split, [{path: "/vault/1.cbz", chapterNumber: "1"}])
        check(!uncertain.some(row => row.vaultSource), "an unverified reset must leave file associations empty")

        const prologueAndMain = Grouping.withVaultChapterSources([
            {id:"ch1", number:1, name:"Chapter 1"},
            {id:"pr1", number:1, name:"Prologue 1"},
            {id:"ch2", number:2, name:"Chapter 2"},
            {id:"ch2-repeated", number:2, name:"Chapter 2"}
        ], [
            {path:"/vault/Berserk Chapter 1", chapterNumber:"1", realName:"Berserk Chapter 1"},
            {path:"/vault/Berserk Chapter 2", chapterNumber:"2", realName:"Berserk Chapter 2"},
            {path:"/vault/1", chapterNumber:"1", realName:"1"}
        ])
        check(prologueAndMain[0].vaultSources.length === 1, "match the explicit main chapter once")
        check(!prologueAndMain[1].vaultSource, "chapter 1 is independent of prologue 1")
        check(!prologueAndMain[2].vaultSource && !prologueAndMain[3].vaultSource,
              "duplicate equal catalogue labels still need evidence")

        check(typeof Grouping.vaultVolumeSources === "function", "Tankoban Mode needs the same exact local source matching")
        var volumeSources = Grouping.vaultVolumeSources([
            {path: "/vault/vol1.cbz", volumeNumber: "01"},
            {path: "/vault/vol2.cbz", volumeNumber: "2", away: true},
            {path: "/vault/vol3-first.cbz", volumeNumber: "3"},
            {path: "/vault/vol3-second.cbz", volumeNumber: "3"}
        ])
        check(volumeSources[1] === "/vault/vol1.cbz", "a single numbered volume opens its original archive")
        check(!volumeSources[2] && !volumeSources[3] && !volumeSources[4], "away, ambiguous and absent volumes have no local source")

        console.log("MANGA_CHAPTER_GROUPING_OK")
        Qt.exit(0)
    }
}
