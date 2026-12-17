import QtQuick
import QtQuick.Window
import QtTest
import "../../qml" as App

Item {
    width: 1280
    height: 1000

    Component {
        id: downloadsPage
        App.DownloadsPage {
            managing: true // Storage and recovery controls
            anchors.fill: parent
            downloadsApi: null
            audiobooksApi: null
        }
    }

    Component {
        id: portraitHost
        Window {
            id: host
            property bool androidHost: true
            readonly property bool narrowPortrait: metrics.narrowPortrait
            property alias downloads: portraitDownloads

            App.AdaptiveLayout {
                id: metrics
                androidHost: host.androidHost
                viewportWidth: host.width
                viewportHeight: host.height
            }

            App.DownloadsPage {
                managing: true // Storage and recovery controls
                id: portraitDownloads
                anchors.fill: parent
                downloadsApi: null
                audiobooksApi: null
                vinylApi: null
                vinylMusicApi: null
            }
        }
    }

    TestCase {
        name: "DownloadsAudiobookActions"
        when: windowShown

        function visibleText(item, fragment) {
            if (item.visible && typeof item.text === "string" && item.text.includes(fragment))
                return item
            for (const child of item.children || []) {
                const text = visibleText(child, fragment)
                if (text)
                    return text
            }
            return null
        }

        function test_portrait_text_fits_data() {
            return [{ tag: "390", width: 390, height: 844 }, { tag: "413", width: 413, height: 924 }]
        }

        function test_portrait_text_fits(data) {
            const host = createTemporaryObject(portraitHost, parent, { width: data.width, height: data.height })
            verify(host)
            host.show()
            const page = host.downloads
            verify(page.narrowPortrait)
            const title = "Chapter 1: A long chapter title from the East Blue collection"
            const details = "57 pages · chapter one from the illustrated collector’s edition"
            const row = { id: "fixture", title: title, subtitle: details, world: "tankoban", bytes: 19922944, missing: false }
            page.totalsMap = { items: 3, bytes: 20971520, tankoban: 1, biblio: 2, theatre: 0, audiobook: 0, vinyl: 0 }
            page.laneSeries = { tankoban: [{ key: "east-blue", title: "One Piece", itemCount: 1, bytes: row.bytes }] }
            page.openLedgerWorld = "tankoban"
            page.openLedgerKey = "east-blue"
            page.ledgerItems = [row]

            const summary = visibleText(page, "Audiobooks <font")
            const heading = visibleText(page, "chapters, volumes & issues")
            const chapter = visibleText(page, title)
            const metadata = visibleText(page, details)
            verify(summary && heading && chapter && metadata)
            verify(summary.text.includes("Vinyl <font"))
            tryVerify(() => summary.lineCount > 1)
            for (const text of [summary, heading, chapter, metadata]) {
                tryVerify(() => text.width > 0 && text.contentWidth <= text.width + 1 && !text.truncated)
                const rect = text.mapToItem(page, Qt.rect(0, 0, text.width, text.height))
                verify(rect.x >= 18 && rect.x + rect.width <= data.width - 18 + 1)
            }
            verify(heading.mapToItem(summary, 0, 0).y >= summary.height)

            const read = findChild(page, "downloadsReadAction_fixture")
            verify(read && read.visible)
            verify(read.mapToItem(metadata, 0, 0).y >= metadata.height)
            let opened = null
            page.openRequested.connect(item => opened = item)
            mouseClick(read)
            tryVerify(() => opened !== null)
            compare(opened.id, row.id)
        }

        function test_stalled_rows_data() {
            return [
                { tag: "waiting for file list", phase: "file-list", received: 0, total: 0, width: 1280,
                  text: "Stalled while waiting for the release’s file list." },
                { tag: "audio stalled on narrow screen", phase: "audio-data", received: 2097152, total: 4194304,
                  width: 390, text: "Stopped receiving audio data at 2 MB of 4 MB." },
                { tag: "unrelated failure", phase: "", received: 0, total: 0, width: 1280,
                  text: "Audiobook · failed — Drive unavailable" }
            ]
        }

        function test_stalled_rows(data) {
            const page = createTemporaryObject(downloadsPage, parent)
            verify(page)
            page.anchors.fill = null
            page.width = data.width
            const key = "work|author#src:failed"
            page.abActive = { [key]: { state: "failed", title: "Test audiobook", author: "Test Author",
                pairKey: "work|author", attempt: data.phase ? "4" : "", stallPhase: data.phase,
                received: data.received, total: data.total, error: "Drive unavailable" } }
            let requested = null
            page.replaceAudiobookRequested.connect((id, attempt) => requested = [id, attempt])
            const status = findChild(page, "downloadsAudiobookStatus_" + key)
            const action = findChild(page, "downloadsReplaceAudiobook_" + key)
            verify(status)
            verify(action)
            compare(status.text, data.text)
            compare(action.activate(), !!data.phase)
            compare(requested, data.phase ? [key, "4"] : null)
            if (data.width < 480) {
                tryVerify(() => action.mapToItem(status, 0, 0).y >= status.height, 2000,
                    "The narrow layout keeps the action below the stall message")
            }
        }

        function test_completed_art_uses_stored_cover_and_keeps_legacy_fallback() {
            const page = createTemporaryObject(downloadsPage, parent)
            verify(page)
            page.abDone = [{id:"with-cover", title:"With cover", recordingKey:"with-cover",
                            coverUrl:Qt.resolvedUrl("../../qml/vinyl/assets/record-ring.svg")},
                           {id:"legacy-cover", title:"Legacy", recordingKey:"legacy-cover"}]
            const cover = findChild(page, "downloadsAudiobookCover_with-cover")
            verify(cover)
            tryCompare(cover,"status",Image.Ready)
            verify(cover.visible)
            const legacy = findChild(page, "downloadsAudiobookCover_legacy-cover")
            verify(legacy)
            compare(legacy.status,Image.Null)
            verify(!legacy.visible)
        }

        function test_completed_actions_data() {
            return [
                { tag: "standalone", key: "work|author#as:edition", bookPath: "", missing: false },
                { tag: "paired", key: "work|author#src:release", bookPath: "paired.epub", missing: false },
                { tag: "bundle", key: "bundle#src:release", bookPath: "", missing: false },
                { tag: "legacy", key: "legacy|author", bookPath: "legacy.epub", missing: false },
                { tag: "missing", key: "missing|author#src:release", bookPath: "missing.epub", missing: true }
            ]
        }

        function test_completed_actions(data) {
            const row = {
                id: data.key, title: "Test audiobook", recordingKey: data.key, bundle: data.tag === "bundle",
                bookPath: data.bookPath, missing: data.missing
            }
            const page = createTemporaryObject(downloadsPage, parent)
            verify(page)
            page.abDone = [row]
            let listened = []
            let opened = []
            page.listenAudiobookRequested.connect(item => listened.push(item))
            page.openAudiobookRequested.connect(item => opened.push(item))
            const listen = findChild(page, "downloadsListenAction_" + data.key)
            const read = findChild(page, "downloadsOpenAudiobookBookAction_" + data.key)
            verify(listen)
            verify(read)
            compare(listen.activate(), !data.missing)
            compare(read.activate(), !data.missing && !!data.bookPath)
            compare(listened.length, data.missing ? 0 : 1)
            compare(opened.length, !data.missing && data.bookPath ? 1 : 0)
            if (listened.length) compare(listened[0].recordingKey, data.key)
            if (opened.length) {
                compare(opened[0].bookPath, data.bookPath)
                compare(opened[0].id, data.key)
            }
        }
    }
}
