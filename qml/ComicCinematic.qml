// Cinematic Reading for a comic page: which issue it was asked for, and the player over the page.
// The page's openChapterId names what is open in either reader; `shown` says it is this one.
import QtQuick
import "comicreader"

Loader {
    id: host
    required property var owner
    property var store: null
    property var progress: null
    property string seriesId: ""
    property string cover: ""
    property var chapters: []
    property bool shown: false
    property string target: ""                  // the issue asked for, while it downloads
    readonly property bool available: typeof CinematicReader !== "undefined" && CinematicReader.available
    signal nextRequested(string id)

    // Called just before the page opens `id`: it plays here only if it was asked for here.
    function claim(id) {
        shown = target.length > 0 && target === String(id)
        target = ""
    }
    // The hidden reader may still hold an older issue; it must not save over this one.
    onShownChanged: if (shown) owner.lanistaReader._suspendRecord = true
    Connections {
        target: host.owner
        function onOpenChapterIdChanged() { if (!host.owner.openChapterId.length) host.shown = false }
    }

    active: shown && owner.openChapterId.length > 0
    visible: active
    focus: active
    sourceComponent: CinematicPlayer {
        readonly property var entry: chapters.find(row => String(row.id) === chapterId) || ({})
        readonly property var saved: host.progress?.get("comic", progressId) || ({})
        readonly property var number: /#\s*(\S+)\s*$/.exec(chapterLabel)
        focus: true
        entryKind: "comic"
        store: host.store
        progress: host.progress
        seriesTitle: host.owner.seriesTitle
        seriesId: host.seriesId
        seriesCover: host.cover
        volumeCover: store?.localPages(chapterId)?.[0]?.url || host.cover     // an issue opens on its own cover
        chapters: host.chapters || []
        chapterId: host.owner.openChapterId
        // Continue opens an issue before its list has arrived; the saved place still knows its name.
        chapterLabel: host.owner.openChapterLabel || entry.name
            || (saved.resume?.chapterId === chapterId ? saved.sub : "") || ""
        chapterHeading: number ? qsTr("Issue #%1").arg(number[1]) : chapterLabel
        onBackRequested: host.owner.readerBackRequested()
        onMinimizeRequested: host.owner.readerMinimizeRequested()
        onFullscreenRequested: host.owner.readerFullscreenRequested()
        onNextRequested: id => {
            if (!nextIsHere) host.owner.openChapterId = ""      // back to the list while it downloads
            host.nextRequested(id)
        }
    }
}
