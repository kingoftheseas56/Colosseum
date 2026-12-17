// See downloaded contract: the manga page filters volumes and chapters separately (a
// downloaded volume never stands in for its chapters), the comic page filters issues, both
// keep working offline from download records alone, and both follow LocalDownloads changes.
import QtQuick
import QtQuick.Window

Window {
    id: win
    width: 1280; height: 720; visible: true
    property bool androidHost: false
    property bool televisionMode: false
    property var failures: []
    function check(ok, what) { if (!ok) failures.push(what) }

    QtObject {
        id: fakeDownloads
        property int revision: 0
        property var rows: [
            { id: "v1", itemKind: "volume", label: "Vol. 1", seriesKey: "manga:mal:11", missing: false },
            { id: "v3", itemKind: "volume", label: "Vol. 3", seriesKey: "manga:mal:11", missing: false },
            { id: "c5", itemKind: "chapter", label: "Chapter 5", seriesKey: "manga:mal:11", missing: false },
            { id: "c9", itemKind: "chapter", label: "Chapter 9", seriesKey: "manga:mal:11", missing: true },
            { id: "i2", itemKind: "issue", label: "Saga #2", seriesKey: "comic:gc:saga", missing: false }
        ]
        function items(world, key) { return rows.filter(function(r) { return r.seriesKey === key }) }
    }

    Timer {
        interval: 50; running: true
        onTriggered: {
            var mc = Qt.createComponent("../qml/MangaSeries.qml")
            if (mc.status !== Component.Ready) { console.log("SEE_DOWNLOADED_FAIL manga load " + mc.errorString()); Qt.exit(1); return }
            var m = mc.createObject(win, { width: 1280, height: 720 })
            m.localDownloadsRef = fakeDownloads
            m.seriesId = "mal:11"
            m.chaptersModel = [ { id: "c4", name: "Chapter 4" }, { id: "c5", name: "Chapter 5" } ]
            check(m.hasDownloaded, "manga: control available")
            check(!m.seeDownloaded, "manga: filter starts off")
            check(m.downloadedVolumeRows.length === 2, "manga: two volumes")
            check(m.downloadedChapterRows.length === 1, "manga: missing chapter excluded")
            check(m.shownChapterRows.length === 2, "manga: full chapters when off")
            m.seeDownloaded = true
            check(m.shownChapterRows.length === 1 && m.shownChapterRows[0].id === "c5", "manga: chapter filter")
            check(m.downloadedChaptersEmptyText === "" && m.downloadedVolumesEmptyText === "", "manga: no empty notices")
            // offline: catalogue never listed the downloaded chapter
            m.chaptersModel = []
            check(m.shownChapterRows.length === 1 && m.shownChapterRows[0].id === "c5", "manga: offline chapter row")
            // volumes are not chapters: remove the chapter, chapter mode is empty, volumes remain
            fakeDownloads.rows = fakeDownloads.rows.filter(function(r) { return r.id !== "c5" }); fakeDownloads.revision++
            check(m.shownChapterRows.length === 0, "manga: volumes never become chapters")
            check(m.downloadedChaptersEmptyText.length > 0 && m.downloadedChaptersSwitchText.indexOf("2 downloaded volumes") >= 0, "manga: chapter empty notice offers volumes")
            check(m.seeDownloaded, "manga: filter survives while volumes remain")
            fakeDownloads.rows = fakeDownloads.rows.filter(function(r) { return r.itemKind !== "volume" }); fakeDownloads.revision++
            check(!m.hasDownloaded && !m.seeDownloaded, "manga: filter clears when nothing is left")

            var cc = Qt.createComponent("../qml/ComicSeries.qml")
            if (cc.status !== Component.Ready) { console.log("SEE_DOWNLOADED_FAIL comic load " + cc.errorString()); Qt.exit(1); return }
            var c = cc.createObject(win, { width: 1280, height: 720 })
            c.localDownloadsRef = fakeDownloads
            c.tagSlug = "saga"
            c.releases = [ { id: "i1", url: "u1", name: "Saga #1", year: 2012 }, { id: "i2", url: "u2", name: "Saga #2", year: 2012 } ]
            check(c.hasDownloaded, "comic: control available")
            check(c.shown.length === 2, "comic: full list when off")
            c.seeDownloaded = true
            check(c.shown.length === 1 && c.shown[0].id === "i2", "comic: issue filter")
            c.releases = []
            check(c.shown.length === 1 && c.shown[0].id === "i2", "comic: offline issue row")
            c.seeDownloaded = false
            check(c.shown.length === 0, "comic: off restores the catalogue")

            if (failures.length) { console.log("SEE_DOWNLOADED_FAIL " + failures.join(" | ")); Qt.exit(1) }
            else { console.log("SEE_DOWNLOADED_OK"); Qt.exit(0) }
        }
    }
}
