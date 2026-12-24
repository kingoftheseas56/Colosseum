import QtQuick
import QtTest
import "../../qml" as App

TestCase {
    id: testCase
    name: "AudiobookWiringW2"
    when: windowShown

    readonly property string exactHash: "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
    readonly property string probableHash: "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
    readonly property string unknownHash: "cccccccccccccccccccccccccccccccccccccccc"
    readonly property string bundleHash: "dddddddddddddddddddddddddddddddddddddddd"
    readonly property string recordingKey: "the way of kings|brandon sanderson#as:kramer"

    Window { id: surface; width: 1280; height: 720; visible: true }
    Component { id: flowType; App.AudiobookFlow { width: 1280; height: 720 } }
    Component {
        id: worldType
        QtObject {
            signal audiobookRequested(var item)
            signal audiobookGenreRequested(string genre)
            signal audiobookShelfRequested(string key)
        }
    }
    Component {
        id: catalogueType
        QtObject {
            function work(id) {
                if (id !== "the-way-of-kings") return {}
                return { id: id, title: "The Way of Kings", authors: [{ id: "brandon", name: "Brandon Sanderson" }],
                         series: [{ id: "stormlight", name: "The Stormlight Archive", numberText: "1" }],
                         recordings: [
                             { id: "kramer", language: "en", abridgement: 0, narrators: [{ name: "Michael Kramer" }] },
                             { id: "cast", language: "en", abridgement: 0, narrators: [{ name: "Full Cast" }] }
                         ] }
            }
            function series(id) { return { works: [] } }
        }
    }
    Component {
        id: extensionsType
        QtObject {
            property bool enabled: true
            property int revision: 0
            function installed() { return [{ id: "colosseum.well.indexers", enabled: enabled }] }
        }
    }
    Component {
        id: abbType
        QtObject {
            property var rows: []
            property var onSearchDone: null
            property bool delaySearch: false
            property int requests: 0
            property int cancellations: 0
            function searchTerm(title, author) { return title + " " + author }
            function relevantRows(items, title, author) { return items }
            function search(term, page, done) {
                ++requests
                if (delaySearch) onSearchDone = done
                else done({ rows: rows, page: 1, hasMore: false })
                return { cancel: () => { ++cancellations; onSearchDone = null } }
            }
            function detail(slug, done) {
                const item = rows.find(row => row.slug === slug)
                done({ infoHash: item.hash, narrator: item.narrators, language: "English",
                       format: item.fileCount === 1 ? "M4B" : "MP3", fileCount: item.fileCount,
                       abridgement: "unabridged", bundle: item.bundle, bundleCount: item.bundleCount })
                return { cancel: () => {} }
            }
        }
    }
    Component {
        id: matcherType
        QtObject {
            function matchSource(source, recordings) {
                if (source.infoHash === testCase.exactHash)
                    return { verdict: "exact", recordingKey: testCase.recordingKey }
                if (source.infoHash === testCase.probableHash)
                    return { verdict: "probable", recordingKey: testCase.recordingKey }
                return { verdict: "none", reason: "conflict" }
            }
        }
    }
    Component {
        id: downloadsType
        QtObject {
            property var jobs: ({})
            property var requests: []
            property var owned: []
            property var failureRows: []
            property int activeCount: 0
            signal resolving(string key)
            signal progress(string key, real received, real total)
            signal finished(string key, string path)
            signal failed(string key, string reason)
            signal removed(string key)
            signal failuresChanged()

            function statusOf(key) { return jobs[key] || { state: "none" } }
            function isDownloaded(key) { return statusOf(key).state === "done" }
            function downloadedAudiobooks() { return owned }
            function recordingsForWork(pairKey) { return owned.filter(record => record.pairKey === pairKey) }
            function activeDownloads() {
                return requests.filter(row => statusOf(row.recordingKey).state !== "done").map(row =>
                    Object.assign({}, row, statusOf(row.recordingKey))).concat(failureRows)
            }
            function downloadRecording(row) {
                requests = requests.concat([row])
                jobs[row.recordingKey] = { state: "resolving" }
                ++activeCount
                resolving(row.recordingKey)
            }
            function move(key, received, total) {
                jobs[key] = { state: "downloading", received: received, total: total }
                progress(key, received, total)
            }
            function complete(key, row) {
                jobs[key] = { state: "done" }
                owned = owned.concat([Object.assign({ recordingKey: key }, row || {})])
                activeCount = Math.max(0, activeCount - 1)
                finished(key, "/test/audio")
            }
            function fail(key) {
                jobs[key] = { state: "none" }
                activeCount = Math.max(0, activeCount - 1)
                failed(key, "Delivery failed")
            }
        }
    }
    Component {
        id: sessionType
        QtObject {
            property bool ready: false
            property string activePairKey: ""
            property var book: ({})
            property var opens: []
            property var chapterModel: []
            property int chapterIndex: -1
            property int currentIndex: 0
            property bool completed: false
            property real position: 0
            property real duration: 300
            property real chapterPosition: 0
            property real chapterDuration: 300
            property real bookFraction: 0
            property bool canGoBack: false
            property real volume: 60
            property bool mute: false
            property int sleepMinutesLeft: 0
            property int sleepMinutes: 0
            property bool paused: false
            property real speed: 1
            function openFor(key, metadata) {
                opens = opens.concat([key])
                activePairKey = key
                book = metadata
                ready = true
            }
        }
    }

    SignalSpy { id: extensionsSpy; signalName: "openExtensionsRequested" }

    function make(component, properties) {
        const object = createTemporaryObject(component, surface.contentItem, properties || {})
        verify(object !== null)
        return object
    }

    function upload(hash, overrides) {
        return Object.assign({ slug: "upload-" + hash[0], hash: hash, title: "The Way of Kings",
            author: "Brandon Sanderson", narrators: ["Michael Kramer"], format: "M4B", size: "1.5 GB",
            fileCount: 1, seeders: 10, bundle: false }, overrides || {})
    }

    function setup(rows, enabled) {
        const flow = make(flowType)
        verify("abb" in flow && "matcher" in flow && "downloads" in flow && "session" in flow,
               "W2 needs the real flow wired to source, matcher, downloads and playback")
        const abb = make(abbType, { rows: rows || [] })
        const downloads = make(downloadsType)
        const session = make(sessionType)
        const world = make(worldType)
        flow.catalog = make(catalogueType)
        flow.extensions = make(extensionsType, { enabled: enabled !== false })
        flow.abb = abb
        flow.matcher = make(matcherType)
        flow.downloads = downloads
        flow.session = session
        flow.world = world
        extensionsSpy.target = flow
        extensionsSpy.clear()
        return { flow: flow, abb: abb, downloads: downloads, session: session, world: world }
    }

    function book(view) {
        view.world.audiobookRequested({ workId: "the-way-of-kings", recordingId: "kramer" })
        const page = view.flow.currentPage
        compare(page.objectName, "biblioBookDetail")
        return page
    }

    function test_download_completion_and_listen_route() {
        const view = setup([])
        const detail = book(view)
        view.downloads.complete(recordingKey, { workId: "the-way-of-kings", recordingId: "kramer",
            pairKey: "the way of kings|brandon sanderson", local: true })
        tryVerify(() => detail.localRecordings.length === 1)
        findChild(detail, "biblioPrimaryListen").clicked()
        compare(view.session.opens, [recordingKey])
        const player = view.flow.currentPage
        compare(player.objectName, "audiobookListenPage")
        compare(player.book.title, "The Way of Kings")
        compare(player.book.narrators, ["Michael Kramer"])
        view.flow.back()
        compare(view.flow.currentPage, detail)
    }

    function test_back_leaves_sources_before_the_book() {
        const view = setup([])
        const detail = book(view)
        detail.showSources("audio")
        view.flow.back()
        compare(view.flow.currentPage, detail)
        compare(detail.sourceMode, "")
        view.flow.back()
        verify(!view.flow.active)
    }

    function test_library_routes_downloads_and_bundles_to_player() {
        const view = setup([])
        const local = { workId: "the-way-of-kings", recordingId: "kramer", recordingKey: recordingKey,
                        title: "Local title", downloaded: true }
        view.downloads.complete(recordingKey, local)
        view.world.audiobookRequested(local)
        compare(view.flow.currentPage.objectName, "audiobookListenPage")
        compare(view.flow.currentPage.book.title, "The Way of Kings")
        compare(view.session.opens, [recordingKey])
        view.flow.back()
        compare(view.flow.active, false)
        view.world.audiobookRequested({ workId: local.workId, recordingId: "cast", downloaded: false })
        compare(view.flow.currentPage.objectName, "biblioBookDetail")
        view.flow.back()
        const key = "bundle#src:" + bundleHash
        const bundle = { recordingKey: key, title: "The Fantasy Bundle", bundle: true, downloaded: true }
        view.downloads.complete(key, bundle)
        view.world.audiobookRequested(bundle)
        compare(view.flow.currentPage.objectName, "audiobookListenPage")
        compare(view.flow.currentPage.book.title, bundle.title)
        compare(view.flow.currentPage.ebookAvailable, false)
        compare(view.session.opens, [recordingKey, key])
    }
}
