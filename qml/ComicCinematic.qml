// Cinematic Reading for a comic page: which issue it was asked for, and the player over the page.
// The page's openChapterId names what is open in either reader; `shown` says it is this one.
import QtQuick
import "comicreader"

Loader {
    id: host
    required property var owner
    property var store: null
    property var stream: null                   // the store, when the issue is read from the web
    property bool nextStreams: false
    property var progress: null
    property string seriesId: ""
    property string seriesPage: ""
    property string cover: ""
    property var chapters: []
    property bool shown: false
    property var from: null                     // where the reader was, when it handed the issue over
    property string target: ""                  // the issue asked for, until it opens
    readonly property bool available: typeof CinematicReader !== "undefined" && CinematicReader.available
    signal nextRequested(string id)
    signal streamFailed(string reason)

    // Called just before the page opens `id`: it plays here only if it was asked for here.
    function claim(id) {
        shown = target.length > 0 && target === String(id)
        target = ""
    }
    function takeOver(id, label, page) {
        from = {id: id, page: page}
        if (owner.openChapterId !== id) owner.openChapterLabel = label
        owner.openChapterId = id
        shown = true
    }
    // The hidden reader may still hold an older issue; it must not save over this one.
    onShownChanged: if (shown) owner.lanistaReader._suspendRecord = true; else from = null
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
        stream: host.stream
        nextStreams: host.nextStreams
        progress: host.progress
        seriesTitle: host.owner.seriesTitle
        seriesId: host.seriesId
        seriesPage: host.seriesPage
        seriesCover: host.cover
        volumeCover: store?.localPages(chapterId)?.[0]?.url || entry.cover || host.cover     // an issue opens on its own cover
        chapters: host.chapters || []
        chapterId: host.owner.openChapterId
        from: host.from
        // Continue opens an issue before its list has arrived; the saved place still knows its name.
        chapterLabel: host.owner.openChapterLabel || entry.name
            || (saved.resume?.chapterId === chapterId ? saved.sub : "") || ""
        chapterHeading: number ? qsTr("Issue #%1").arg(number[1]) : chapterLabel
        onBackRequested: host.owner.readerBackRequested()
        onMinimizeRequested: host.owner.readerMinimizeRequested()
        onFullscreenRequested: host.owner.readerFullscreenRequested()
        onNextRequested: id => {
            host.owner.openChapterId = ""           // the list, if the next one has to download
            host.nextRequested(id)
        }
        onStreamFailed: reason => host.streamFailed(reason)
    }
}
