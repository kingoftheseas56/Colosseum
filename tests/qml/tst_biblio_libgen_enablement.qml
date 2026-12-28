import QtQuick
import QtCore
import QtQuick.Window
import QtTest
import "../../qml" as App
import "../../qml/BiblioApi.js" as BiblioApi
import "../../qml/AudiobookReleases.js" as Releases

TestCase {
    id: suite
    name: "BiblioLibgenEnablement"
    Window {
        id: promptHost
        width: 960
        height: 640
        visible: true
        property bool directInstall: false
        function requestEssentialInstall(id, owner, resume) {
            return directInstall && prompt.ask(id, owner, resume)
        }
        App.EssentialInstallDialog { id: prompt; registry: extensions }
    }
    property int searches: 0
    property var lastLibgenQuery: []
    property var routedBook: null
    property var callbacks: []
    property var originalSearch
    property var audioCallbacks: []
    property int audioSearches: 0
    property var originalAudio
    property var originalHash
    property var hashCallbacks: []
    SignalSpy { id: bridgeRoutes; signalName: "audiobookBridgeRequested" }
    Component { id: pageComponent; App.BiblioBook { preferenceLocation: suite.testPrefs; width: 960; height: 640 } }
    QtObject {
        id: extensions
        property int revision: 0
        property var rows: []
        property string installUrl: ""
        property bool tankorentLibgenSelected: true
        function setTankorentLibgenSelected(value) { tankorentLibgenSelected = value; revision++; return true }
        signal installFinished(string id, string name)
        signal installFailed(string url, string reason)
        function installed() { return rows }
        function setRows(value) { rows = value; revision++ }
        function normalizeUrl(url) { return url }
        function install(url) { installUrl = url }
        function complete(id) {
            setRows(rows.concat([{ id: id, transportUrl: installUrl, enabled: true }]))
            installFinished(id, id)
        }
    }
    QtObject {
        id: books
        property int downloads: 0
        property int deletions: 0
        property string state: "none"
        signal resolving(string md5)
        signal failed(string md5, string reason)
        signal finished(string md5, string path)
        function statusOf(id) { return { state: state, received: 0, total: 0 } }
        function localBook(id) { return state === "done" ? "/fixture/book.epub" : "" }
        function isDownloaded(id) { return state === "done" }
        function downloadedBooks() { return state === "done" ? [{ id: "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", title: "Offline fixture", author: "Author", path: "/fixture/book.epub" }] : [] }
        function deleteBook(id) { deletions++; state = "none"; return { success: true } }
        property int cancels: 0
        function cancelDownload(id) { cancels++ }
        function downloadBook(id, name, title, size, author) { downloads++ }
    }
    QtObject {
        id: torrents
        property int searches: 0
        property var lastQuery: []
        property int downloads: 0
        property string state: "none"
        signal resultsReady(var rows)
        signal searchFinished()
        signal finished(string infoHash, string path)
        function search(title, author) {
            lastQuery = [title, author]
            searches++
        }
        function download(id, title, author) { downloads++ }
        function statusOf(id) { return { state: state } }
        property var inventory: []
        function downloadedBooks() { return inventory }
        function removeCompletedBook(id) {
            inventory = inventory.filter(row => row.id !== id); state = "none"
            return { success: true }
        }
        function downloadedFiles() { return [] }
        function isDownloaded(id) { return state === "done" }
        function localFile(id) { return state === "done" ? "/fixture/torrent.epub" : "" }
    }
    SignalSpy { id: reads; signalName: "readRequested" }
    QtObject {
        id: vault
        property int revision: 0
        property bool epubAvailable: true
        property bool mobiAvailable: true
        function ebookCopies(identity, selected) {
            if (!identity && selected === "vault:mobi")
                return [{id: selected, name: "Book.mobi", path: "/vault/Book.mobi", available: mobiAvailable}]
            if (identity !== "biblio:work" || (selected && selected !== "vault:epub")) return []
            return [
                { id: "vault:epub", name: "Book.epub", folder: "/vault",
                  path: "/vault/Book.epub", available: epubAvailable },
                { id: "vault:pdf", name: "Book.pdf", folder: "/vault",
                  path: "/vault/Book.pdf", available: true }
            ]
        }
    }
    QtObject {
        id: catalogue
        property int revision: 0
        property string appleEdition: "376229549"
        function ebookPageWork(title, author, identity, edition) {
            if (title !== "The Way of Kings" || author !== "Brandon Sanderson"
                    || (identity && identity !== "biblio:work")) return {}
            return { identityId: "biblio:work", appleEdition }
        }
    }
    QtObject {
        id: audiobooks
        property int downloads: 0
        property string downloadedKey: ""
        signal resolving(string key)
        signal progress(string key, double received, double total)
        signal finished(string key, string path)
        signal failed(string key, string reason)
        signal removed(string key)
        property var recordings: []
        function activeDownloads() { return [] }
        function downloadedAudiobooks() { return recordings }
        property string deleteError: ""
        function deleteAudiobook(key) {
            if (deleteError) return { success: false, message: deleteError }
            recordings = recordings.filter(r => r.recordingKey !== key)
            return { success: true }
        }
        function recordingsForWork(key) { return recordings.filter(r => r.pairKey === key) }
        function localFiles(key) { return recordings.find(r => r.recordingKey === key)?.files || [] }
        function setDefaultRecording(pair, key) {
            recordings = recordings.map(r => Object.assign({}, r, { preferred: r.recordingKey === key }))
            return true
        }
        function isDownloaded(key) { return key !== "" && (key === downloadedKey || recordings.some(r => r.recordingKey === key)) }
        function statusOf(key) { return {state: isDownloaded(key) ? "done" : "none"} }
        property var lastRequest
        function downloadRecording(recording) { lastRequest = recording; downloads++; return true }
    }
    QtObject {
        id: audioSession
        property var book: ({})
        property var chapterModel: [{label:"Chapter One", kind:"file", index:0, time:0}]
        property int chapterIndex: 0
        property real volume: 60
        property bool canGoBack: false
        property string activePairKey: ""
        property bool ready: false
        property bool paused: true
        property bool completed: false
        function openFor(key, book, startPaused) {
            activePairKey = key
            paused = !!startPaused
            ready = true
        }
        function togglePlay() { paused = !paused }
    }
    SignalSpy { id: extensionRoutes; signalName: "openExtensionsRequested" }
    property url testPrefs: StandardPaths.writableLocation(StandardPaths.TempLocation) + "/biblio-choice-" + Date.now() + ".ini"
    function page(owner, host) {
        const item = createTemporaryObject(pageComponent, host || suite, {
            extensionsRef: owner, booksRef: books, bookTorrentsRef: torrents,
            audiobooksRef: audiobooks, audioSessionRef: audioSession,
            collectionRef: null, progressRef: null
        })
        verify(item !== null)
        reads.target = item
        reads.clear()
        item.book = { title: "Offline fixture", author: "Author" }
        return item
    }
    function edition() { return { md5: "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", format: "epub", best: true } }
    function test_publisher_copy_keeps_the_full_story() {
        const hook = "On a cold morning the last train left the station."
        const story = "The winner of the race had no idea where to go. ".repeat(22).trim()
        const finalLine = "Nobody knew who had bought the ticket."
        const row = {trackName:"North", description:
            "<b>A <i>New York Times</i> bestselling series<br /><br />THE BOOK BEHIND THE FIRST SEASON OF NORTH.</b>"
            + "<br />" + hook + " " + story + "<br/><br/>" + finalLine}
        for (const book of [BiblioApi.fullBook(row), BiblioApi.fullAudiobook(row)]) {
            compare(book.tagline, hook)
            compare(book.synopsis, story + "\n\n" + finalLine)
        }
        const item = page(extensions, promptHost.contentItem)
        item.book = BiblioApi.fullBook(row)
        const tagline = findChild(item, "biblioBookTagline")
        const synopsis = findChild(item, "biblioBookSynopsis")
        const toggle = findChild(item, "biblioSynopsisToggle")
        compare(tagline.text, hook)
        tryCompare(toggle, "visible", true)
        compare(synopsis.maximumLineCount, 4)
        toggle.clicked()
        tryCompare(synopsis, "truncated", false)
        verify(synopsis.text.endsWith(finalLine))
        verify(!synopsis.text.includes(hook))
        toggle.clicked()
        tryCompare(synopsis, "truncated", true)
        toggle.clicked()
        item.book = {title:"Short",synopsis:"A short description."}
        compare(synopsis.expanded, false)
        verify(!tagline.visible)
        tryCompare(toggle, "visible", false)
    }
    function test_badges_do_not_swallow_plot_or_require_a_tagline() {
        const story = "She was the winner of the race and soon to be a detective."
        const lead = "#1 NEW YORK TIMES AND USA TODAY BESTSELLER • GOODREADS CHOICE AWARD NOMINEE • "
        const result = BiblioApi.splitTagline(lead + story)
        compare(result.tagline, "")
        compare(result.body, story)
        const resultWithTitle = BiblioApi.splitTagline("Dr. Smith arrives in the morning. Everyone waits.")
        compare(resultWithTitle.tagline, "Dr. Smith arrives in the morning.")
        compare(resultWithTitle.body, "Everyone waits.")
    }
    function test_series_volume_switch_retains_series_and_clears_previous_pair() {
        const item = page(extensions, promptHost.contentItem)
        const volumes = [{id:"one", title:"One", audiobookWorkId:"a",volumeNumber:"1"},
                         {id:"two", title:"Two", audiobookWorkId:"b",volumeNumber:"2"}]
        item.book = Object.assign({}, volumes[0], {seriesContext:{id:"series",name:"Saga",volumes}})
        item.volumeRequested.connect(v => item.book = v)
        item.localPath = "/old.epub"
        item.audioRecordingKey = "old"
        item.audioLocal = true
        tryVerify(() => !!findChild(item, "seriesVolume_1"))
        findChild(item, "seriesVolume_1").triggered()
        compare(item.book.title, "Two")
        compare(item.book.audiobookWorkId, "b")
        compare(item.volumes.length, 2)
        compare(item.localPath, "")
        compare(item.selectedRecording, "")
    }
    function test_vault_source_keeps_selected_edition_and_checks_availability() {
        const item = page(extensions)
        vault.epubAvailable = true
        item.vaultLibrary = vault
        item.book = { id: "biblio:work", vaultIdentityId: "biblio:work", vaultFileId: "vault:epub",
                      title: "Offline fixture", author: "Author" }
        compare(item.vaultCopies.length, 2)
        item.readBook()
        compare(reads.count, 1)
        compare(reads.signalArguments[0][0], "/vault/Book.epub")
        compare(reads.signalArguments[0][1].id, "vault:epub")
        verify(reads.signalArguments[0][1].resume.readOnly)
        const selected = item.preferredVaultCopy
        vault.epubAvailable = false
        item.readVaultCopy(selected)
        compare(reads.count, 1)
        ++vault.revision
        item.readBook()
        compare(reads.count, 1)
        item.readVaultCopy(item.vaultCopies[1])
        compare(reads.count, 2)
        compare(reads.signalArguments[1][0], "/vault/Book.pdf")
        compare(reads.signalArguments[1][1].id, "vault:pdf")
    }
    function test_vault_detail_retains_all_indexed_formats_from_the_shelf() {
        const item = page(null)
        vault.mobiAvailable = true
        item.vaultLibrary = vault
        item.book = {id: "biblio:work", vaultIdentityId: "biblio:work", vaultFileId: "vault:epub",
            vaultFileIds: ["vault:epub", "vault:mobi", "vault:pdf"], title: "Book"}
        compare(item.vaultCopies.map(copy => copy.id), ["vault:epub", "vault:pdf", "vault:mobi"])
        reads.target = item
        reads.clear()
        const mobi = item.vaultCopies[2]
        item.readVaultCopy(mobi)
        compare(reads.count, 1)
        compare(reads.signalArguments[0][0], "/vault/Book.mobi")
        vault.mobiAvailable = false
        item.readVaultCopy(mobi)
        compare(reads.count, 1)
        verify(item.readError.length > 0)
    }
    function test_apple_and_vault_entry_share_the_owned_work() {
        const lookup = BiblioApi.lookupEbookEdition
        let replies = []
        BiblioApi.lookupEbookEdition = function(edition, callback) {
            replies.push({ edition, callback })
            return () => {}
        }
        try {
            const item = page(extensions)
            item.vaultLibrary = vault
            item.biblioCatalog = catalogue
            vault.epubAvailable = true
            const summary = "Roshar is a world of stone and storms."
            const metadata = { id: 376229549, title: "The Way of Kings", author: "Brandon Sanderson",
                genreLine: "Epic Fantasy  ·  Brandon Sanderson  ·  2010", cover: "/fixture/catalogue.jpg",
                synopsis: summary }
            item.book = metadata
            compare(item.vaultCopies.length, 2)
            item.readBook()
            compare(reads.signalArguments[0][0], "/vault/Book.epub")
            compare(reads.signalArguments[0][1].id, "vault:epub")
            verify(reads.signalArguments[0][1].resume.readOnly)
            compare(replies.length, 0)

            item.book = { id: "biblio:work", vaultIdentityId: "biblio:work",
                vaultFileId: "vault:epub", title: metadata.title, author: metadata.author,
                synopsis: '<div><p style="font-size:99pt">Embedded EPUB summary</p></div>' }
            compare(item.bookSynopsis, "Embedded EPUB summary")
            verify(item.plainLocalSynopsis)
            tryVerify(() => replies.length === 1)
            compare(replies[0].edition, "376229549")
            replies[0].callback(metadata)
            compare(item.bookSynopsis, summary)
            compare(item.bookCover, metadata.cover)
            compare(item.bookGenreLine, metadata.genreLine)
            verify(!item.plainLocalSynopsis)
            item.readBook()
            compare(reads.signalArguments[1][0], "/vault/Book.epub")
            compare(reads.signalArguments[1][1].id, "vault:epub")

            item.book = { id: "epub:private", vaultIdentityId: "epub:private", vaultFileId: "vault:private",
                title: "Lord of the Rings - 03 - The Return of the King", author: "J. R. R. Tolkien",
                synopsis: '<p class="description">The Companions.</p><div>Aragorn continues.<img src="bad.png">' }
            replies[0].callback(metadata)
            compare(item.bookTitle, "The Return of the King")
            compare(item.bookSynopsis, "The Companions. Aragorn continues.")
            const text = findChild(item, "biblioBookSynopsis")
            compare(text.textFormat, Text.PlainText)
            compare(text.font.pixelSize, 17)
            verify(item.plainLocalSynopsis)
            item.book = Object.assign({}, item.book, {
                title: "Harry Potter 6 - Harry Potter and the Half-Blood Prince", author: "J. K. Rowling",
                synopsis: '<div><h3>Amazon Review</h3><p>The long-awaited sequel.'
            })
            compare(item.bookTitle, "Harry Potter and the Half-Blood Prince")
            compare(item.bookSynopsis, "Amazon Review The long-awaited sequel.")
        } finally {
            BiblioApi.lookupEbookEdition = lookup
        }
    }
    function test_catalogue_search_rejects_a_different_work_for_a_vault_route() {
        const search = BiblioApi.search
        let reply
        catalogue.appleEdition = ""
        BiblioApi.search = function(query, callback) {
            reply = callback
            return () => {}
        }
        try {
            const item = page(extensions)
            item.vaultLibrary = vault
            item.biblioCatalog = catalogue
            const title = "The Way of Kings"
            const author = "Brandon Sanderson"
            item.book = { id: "biblio:work", vaultIdentityId: "biblio:work",
                vaultFileId: "vault:epub", title, author, synopsis: "Local copy." }
            tryVerify(() => !!reply)
            reply([{ id: 456, title: title + ": Summary", author, synopsis: "Different." },
                   { id: 376229549, title, author, synopsis: "Verified title and full author." }])
            compare(item.bookSynopsis, "Verified title and full author.")
            reply([{ id: 376229549, title, author, synopsis: "One edition." },
                   { id: 456, title, author, synopsis: "Another edition." }])
            compare(item.bookSynopsis, "Local copy.")
        } finally {
            catalogue.appleEdition = "376229549"
            BiblioApi.search = search
        }
    }
    // LibGen is a Tankorent site with its own switch (sites/libgen.json).
    function enable(value) {
        extensions.tankorentLibgenSelected = value
        extensions.setRows([{ id: "colosseum.well.indexers", enabled: true }])
    }
    function initTestCase() {
        originalSearch = BiblioApi.searchLibgen
        originalAudio = Releases.bookCatalogue
        BiblioApi.searchLibgen = function(title, author, done) {
            suite.lastLibgenQuery = [title, author]
            suite.searches++
            suite.callbacks = suite.callbacks.concat([done])
        }
        Releases.bookCatalogue = function(title, author, matcher, done) {
            suite.audioSearches++
            suite.audioCallbacks = suite.audioCallbacks.concat([function(result, error) { done(result?.rows || [], !!error, true) }])
        }
    }
    function cleanupTestCase() {
        BiblioApi.searchLibgen = originalSearch
        Releases.bookCatalogue = originalAudio
    }
    function init() {
        testPrefs = StandardPaths.writableLocation(StandardPaths.TempLocation) + "/biblio-choice-" + Date.now() + ".ini"
        torrents.inventory = []
        audiobooks.recordings = []
        promptHost.directInstall = false
        extensions.installUrl = ""
        extensions.tankorentLibgenSelected = true
        extensions.setRows([])
        searches = 0; callbacks = []; audioCallbacks = []; audioSearches = 0; hashCallbacks = []
        lastLibgenQuery = []; routedBook = null; torrents.lastQuery = []
        books.downloads = 0; books.deletions = 0; books.state = "none"
        torrents.searches = 0; torrents.downloads = 0; torrents.state = "none"
        audiobooks.downloads = 0; audiobooks.downloadedKey = ""
        audioSession.activePairKey = ""; audioSession.ready = false; audioSession.paused = true
    }
    function cleanup() {
        prompt.close()
    }
    function test_read_installs_tankorent_and_continues_the_book() {
        promptHost.directInstall = true
        const item = page(extensions)
        item.parent = promptHost.contentItem
        item.readBook()
        tryCompare(prompt, "opened", true)
        compare(prompt.request.addon.name, "Tankorent")
        compare(searches, 0)
        verify(!item.pendingReadActive)
        prompt.confirm()
        extensions.complete("colosseum.well.indexers")
        tryCompare(item, "pendingReadActive", true)
        compare(searches, 1)
        callbacks[0]([edition()])
        // Tankorent also brings book torrents; Read waits for that search first.
        torrents.resultsReady([])
        torrents.searchFinished()
        tryCompare(books, "downloads", 1)
    }

    QtObject {
        id: audioTorrent
        signal searchProgress(string token, var rows)
        signal searchFinished(string token, var rows, string error)
        function searchBook(token, title, author, key, context) {}
        function cancel(token) {}
    }
    function test_tankorent_audiobook_status() {
        extensions.setRows([{id:"colosseum.well.indexers", enabled:true}])
        const item = page(extensions)
        item.audioTorrentsRef = audioTorrent
        const status = findChild(item, "biblioTankorentStatus")
        verify(!!status)
        for (const error of ["Some Tankorent audiobook sources could not be reached.",
                             "Tankorent search is unavailable.",
                             "No Tankorent audiobook indexers are enabled.", ""]) {
            item.audioTorKey = ""
            item.loadAudiobookSources()
            verify(!!item.audioTorToken)
            compare(status.text, "Searching Tankorent…")
            audioTorrent.searchFinished(item.audioTorToken, [], error)
            compare(status.text, error || "No matching Tankorent editions")
        }
    }
    SignalSpy { id: listenLive; signalName: "audiobookListenRequested" }
    function test_audiobook_sources_play_without_downloading() {
        extensions.setRows([{id:"colosseum.well.indexers",enabled:true}])
        const item = page(extensions, promptHost.contentItem)
        item.audioTorrentsRef = audioTorrent
        item.audioStreamsRef = suite
        listenLive.target = item
        listenLive.clear()
        item.showSources("audio")
        const hash = "a".repeat(40), pack = "b".repeat(40), abb = "c".repeat(40)
        audioTorrent.searchProgress(item.audioTorToken, [
            {title:"Single", seeders:5, request:{sourceKind:"tankorent",infoHash:hash,pairKey:item.pairKey,
                                                 recordingKey:item.pairKey + "#src:" + hash}},
            {title:"Pack", seeders:5, request:{sourceKind:"tankorent",infoHash:pack,selectFromPack:true}}])
        item.abRows = [{slug:"abb",infoHash:abb,narrators:[]}]
        const live = [hash, pack, abb].map(wanted => {
            const at = item.filteredAudio.findIndex(row => row.infoHash === wanted)
            const provider = wanted === abb ? "AudioBookBay" : "Tankorent"      // ebook rows share the index
            return findChild(findChild(item, "biblioSourceDownload_" + provider + "_" + at).parent, "sourceLive_" + at)
        })
        tryVerify(() => live[0].visible)
        const seeds = findChild(live[0].parent.parent.parent, "sourceSeeders_0")
        verify(!!seeds)
        tryVerify(() => seeds.mapToItem(item, seeds.width, 0).x < live[0].mapToItem(item, 0, 0).x)
        verify(!live[1].visible)        // has to be searched for the book first
        verify(live[2].visible)
        const before = audiobooks.downloads
        live[0].triggered()
        compare(listenLive.signalArguments[0][0].infoHash, hash)
        live[2].triggered()
        compare(listenLive.signalArguments[1][0].sourceKind, "abb")
        compare(listenLive.signalArguments[1][0].recordingKey, item.pairKey + "#src:" + abb)
        const list = findChild(item, "biblioAudioResults")
        item.ensureBookItemVisible(seeds)
        wait(50)
        mouseClick(seeds, seeds.width / 2, seeds.height / 2)
        compare(listenLive.count, 3)
        compare(listenLive.signalArguments[2][0].infoHash, hash)
        list.currentIndex = item.filteredAudio.findIndex(row => row.infoHash === abb)
        promptHost.requestActivate()
        list.forceActiveFocus()
        tryCompare(list, "activeFocus", true)
        keyClick(Qt.Key_Return)
        compare(listenLive.count, 4)
        compare(listenLive.signalArguments[3][0].infoHash, abb)
        list.currentIndex = item.filteredAudio.findIndex(row => row.infoHash === pack)
        keyClick(Qt.Key_Return)
        verify(item.readError.includes("collection"))
        compare(listenLive.count, 4)
        compare(audiobooks.downloads, before)
        const index = item.filteredAudio.findIndex(row => row.infoHash === hash)
        const download = findChild(item, "biblioSourceDownload_Tankorent_" + index)
        item.ensureBookItemVisible(download)
        wait(50)
        mouseClick(download, download.width / 2, download.height / 2)
        compare(audiobooks.downloads, before + 1)
    }
    function test_tankorent_during_abb_outage() {
        extensions.setRows([{id:"colosseum.well.indexers",enabled:true}])
        const item = page(extensions)
        item.audioTorrentsRef = audioTorrent
        item.loadAudiobookSources()
        const token = item.audioTorToken
        verify(!!token)
        const hash = "a".repeat(40)
        const rows = [{title:"Fixture", seeders:5, request:{sourceKind:"tankorent",infoHash:hash,pairKey:item.pairKey}}]
        audioTorrent.searchProgress(token, rows)
        compare(item.audioResults.length, 1)
        audioCallbacks[0](null, "timeout")
        verify(item.abLookupUnavailable)
        item.activateAudiobookRow(item.audioResults[0])
        compare(audiobooks.lastRequest.sourceKind, "tankorent")
        item.abRows = [{slug:"copy",infoHash:hash}]
        compare(item.audioResults.length, 1)
        extensions.setRows([])
        item.loadAudiobookSources()
        audioTorrent.searchFinished(token, rows, "")
        compare(item.audioResults.length, 0)
    }
    function test_audiobook_setup_resumes_explicit_lookup() {
        promptHost.directInstall = true
        const item = page(extensions)
        item.parent = promptHost.contentItem
        item.startAudiobookLookup()
        tryCompare(prompt, "opened", true)
        compare(prompt.request.addon.name, "Tankorent")
        compare(audioSearches, 0)
        prompt.confirm()
        extensions.complete("colosseum.well.indexers")
        tryCompare(suite, "audioSearches", 1)
    }

    function test_sources_are_separate_and_back_restores_book() {
        enable(true)
        const item = page(extensions, promptHost.contentItem)
        const audio = findChild(item, "biblioAudioResults")
        const ebook = findChild(item, "biblioEbookResults")
        const torrents = findChild(item, "biblioTorrentResults")
        const button = findChild(item, "biblioSources")
        for (const w of [960, 392]) {
            item.width = w
            wait(40)
            verify(button.visible && !ebook.visible && !audio.visible && !torrents.visible)
            item.ensureBookItemVisible(button)
            wait(50)
            mouseClick(button, button.width / 2, button.height / 2)
            verify(ebook.visible && torrents.visible && !audio.visible && !button.visible)
            compare(ebook.width, torrents.width)
            compare(item.providerOptions.join(","), "all,LibGen,Tankorent")
            tryVerify(() => ebook.height > 0 && ebook.y + ebook.height <= torrents.y)
            findChild(item, "biblioSources_audio").clicked()
            compare(item.sourceMode, "audio")
            verify(!ebook.visible && !torrents.visible)
            findChild(item, "biblioSources_book").clicked()
            verify(ebook.visible)
            const back = findChild(item, "biblioBookBack")
            mouseClick(back, back.width / 2, back.height / 2)
            verify(button.visible)
            verify(!item.closeSources())
        }
    }
    Component {
        id: playerFlow
        App.AudiobookFlow { anchors.fill: parent; downloads: audiobooks; session: audioSession }
    }
    function test_listen_opens_player_for_selected_download() {
        const key = BiblioApi.pairKey("Offline fixture", "Author")
        const selected = key + "#src:chosen"
        audiobooks.recordings = [{pairKey:key, recordingKey:selected, local:true, preferred:true,
                                  title:"Offline fixture", recordingId:"chosen"}]
        const item = page(extensions, promptHost.contentItem)
        item.audiobookBridge = {workId:"work", recordingKey:key + "#src:other", recordingId:"other"}
        item.loadAudiobookSources()
        const flow = createTemporaryObject(playerFlow, promptHost.contentItem)
        verify(!!flow)
        item.audiobookBridgeRequested.connect(function(bridge) {
            flow.openListen(bridge.recordingKey, bridge)
        })
        const action = findChild(item, "biblioPrimaryListen")
        item.ensureBookItemVisible(action)
        verify(waitForRendering(action))
        mouseClick(action)
        tryCompare(flow, "active", true)
        compare(flow.currentPage.objectName, "audiobookListenPage")
        compare(flow.currentPage.route.recordingId, "chosen")
        compare(audioSession.activePairKey, selected)
    }
    SignalSpy { id: pairs; signalName: "readAlongRequested" }
    function test_preferred_copies_survive_reopen_and_pair_independently() {
        books.state = "done"
        const key = BiblioApi.pairKey("Offline fixture", "Author")
        const first = {pairKey:key, recordingKey:key + "#src:a", local:true, narrators:["First"]}
        audiobooks.recordings = [first]
        const item = page(extensions, promptHost.contentItem)
        const heading = findChild(item, "biblioYourCopies")
        tryVerify(() => heading.visible)
        torrents.state = "done"
        torrents.inventory = [{id:"b".repeat(40),title:"Offline fixture",author:"Author",path:"/fixture/torrent.epub"}]
        item.refreshLocal()
        tryVerify(() => heading.visible)
        function pick(name) {
            wait(50)
            const row = findChild(item, name)
            item.ensureBookItemVisible(row)
            wait(50)
            mouseClick(row, row.width / 2, row.height / 2)
        }
        pick("biblioEdition_1")
        compare(item.localPath, "/fixture/torrent.epub")
        const second = Object.assign({}, first, {recordingKey:key + "#src:b", narrators:["Second"]})
        audiobooks.recordings = [first, second]
        item.loadAudiobookSources()
        tryVerify(() => !!findChild(item, "biblioRecording_1"))
        pick("biblioRecording_1")
        compare(item.selectedRecording, second.recordingKey)
        bridgeRoutes.target = item
        bridgeRoutes.clear()
        findChild(item, "biblioPrimaryListen").clicked()
        compare(bridgeRoutes.count, 1)
        compare(bridgeRoutes.signalArguments[0][0].recordingKey, second.recordingKey)
        verify(!audioSession.ready)
        const again = page(extensions, promptHost.contentItem)
        compare(again.localPath, "/fixture/torrent.epub")
        compare(again.selectedRecording, second.recordingKey)
        pairs.target = again
        pairs.clear()
        findChild(again, "biblioReadAlong").clicked()
        compare(pairs.count, 1)
        compare(pairs.signalArguments[0][0].path, "/fixture/torrent.epub")
        compare(pairs.signalArguments[0][1], second.recordingKey)
        again.progressRef = {get: function() { return {resume: {
            path: "/fixture/torrent.epub", readOnly: true, readingCfi: "saved-cfi"
        }} }}
        findChild(again, "biblioPrimaryRead").clicked()
        const resume = reads.signalArguments[0][1].resume
        verify(resume.readOnly)
        verify(!resume.readAlongKey)
        compare(resume.readingCfi, "saved-cfi")
        compare(reads.signalArguments[0][0], "/fixture/torrent.epub")
        extensions.setRows([{id:"colosseum.well.indexers", enabled:true}])
        again.showSources("audio")
        verify(audioSearches > 0)
        again.abRows = [{slug:"new", infoHash:"c".repeat(40)}]
        again.activateAudiobookRow(again.abRows[0])
        compare(audiobooks.downloads, 1)
    }

    function test_your_copies_delete_asks_once_and_removes_only_that_copy() {
        const key = BiblioApi.pairKey("Offline fixture", "Author")
        books.state = "done"
        torrents.state = "done"
        torrents.inventory = [{id:"b".repeat(40),title:"Offline fixture",author:"Author",path:"/fixture/torrent.epub"}]
        audiobooks.deleteError = ""
        audiobooks.recordings = ["a", "b", "c"].map(id => ({pairKey:key, recordingKey:key + "#src:" + id, local:true, narrators:[id]}))
        const item = page(extensions, promptHost.contentItem)
        item.width = 392
        item.refreshLocal()
        item.loadAudiobookSources()
        tryVerify(() => !!findChild(item, "biblioDeleteRecording_2") && !!findChild(item, "biblioDeleteEdition_1"))
        function tap(name) {
            wait(50)
            const button = findChild(item, name)
            tryVerify(() => {                          // the page may still be growing
                item.ensureBookItemVisible(button)
                const y = button.mapToItem(item, 0, 0).y
                return y >= 0 && y + button.height <= item.height
            })
            mouseClick(button, button.width / 2, button.height / 2)
        }
        const chosen = item.selectedRecording
        tap("biblioDeleteRecording_1")
        compare(audiobooks.recordings.length, 3)      // first tap only asks
        compare(item.selectedRecording, chosen)       // and never picks the row
        compare(findChild(item, "biblioRecording_1").info, "Tap again to delete")
        tap("biblioDeleteRecording_1")
        compare(audiobooks.recordings.map(r => r.narrators[0]), ["a", "c"])
        tryCompare(item.localRecordings, "length", 2)

        audiobooks.deleteError = "The download location is unavailable."
        tap("biblioDeleteRecording_0"); tap("biblioDeleteRecording_0")
        compare(audiobooks.recordings.length, 2)
        compare(item.readError, audiobooks.deleteError)
        audiobooks.deleteError = ""

        tap("biblioDeleteEdition_1"); tap("biblioDeleteEdition_1")
        compare(torrents.inventory.length, 0)
        compare(books.state, "done")
        tryVerify(() => item.localReadCopies.length === 1 && item.localPath === "/fixture/book.epub")
        tryVerify(() => findChild(item, "biblioEdition_0")?.visible === true)
    }

    function test_ebook_torrent_action_installs_tankorent_then_searches() {
        promptHost.directInstall = true
        const item = page(extensions)
        item.showSources("book")
        item.parent = promptHost.contentItem
        const action = findChild(item, "biblioSetUpTankorent")
        verify(action && action.visible)
        action.clicked()
        tryCompare(prompt, "opened", true)
        compare(prompt.request.addon.name, "Tankorent")
        compare(torrents.searches, 0)
        prompt.confirm()
        extensions.complete("colosseum.well.indexers")
        tryCompare(torrents, "searches", 1)
    }
    function test_audiobook_local_works_with_source_disabled_and_without_ebook() {
        audiobooks.downloadedKey = BiblioApi.pairKey("Offline fixture", "Author")
        const item = page(extensions)
        item.showSources("audio")
        item.parent = promptHost.contentItem
        const status = findChild(item, "biblioAudiobookStatus")
        const action = findChild(item, "biblioAudiobookStatusAction")
        verify(status.visible)
        compare(status.text, "Downloaded")
        verify(action.visible)
        compare(action.text, "Listen")
        bridgeRoutes.target = item
        bridgeRoutes.clear()
        action.clicked()
        compare(bridgeRoutes.count, 1)
        compare(bridgeRoutes.signalArguments[0][0].recordingKey, audiobooks.downloadedKey)
        verify(!audioSession.ready)
        compare(action.text, "Listen")
        compare(item.localPath, "")
        item.closeSources()
        compare(audioSearches, 0)

        extensions.setRows([{ id: "colosseum.well.indexers", enabled: true }])
        compare(audioSearches, 0)
        audiobooks.downloadedKey = ""
        audiobooks.removed(item.pairKey)
        compare(item.audioLocal, false)
        compare(audioSearches, 1)
    }
    function test_audiobook_autosearch_tracks_current_book_only() {
        enable(true)
        const item = page(extensions)
        compare(audioSearches, 1)
        item.listen()
        item.loadAudiobookSources()
        compare(audioSearches, 1)
        item.book = { title: "Second", author: "Author" }
        compare(audioSearches, 2)
        audioCallbacks[0]({rows: [{slug: "late"}]})
        compare(item.abRows.length, 0)
        verify(item.abLoading)
        audioCallbacks[1]({rows: [{slug: "current"}]})
        compare(item.abRows[0].slug, "current")
        item.listen()
        compare(audioSearches, 2)
        compare(audiobooks.downloads, 0)
    }
    function test_audiobook_lookup_failure_retries_then_shows_true_empty() {
        extensions.setRows([{ id: "colosseum.well.indexers", enabled: true }])
        const item = page(extensions)
        item.showSources("audio")
        item.parent = promptHost.contentItem
        const status = findChild(item, "biblioAudiobookStatus")
        const action = findChild(item, "biblioAudiobookStatusAction")
        compare(audioSearches, 1)
        verify(!action.visible)
        compare(status.text, "Searching AudioBookBay…")
        audioCallbacks[0](null, "timeout")
        compare(status.text, "AudioBookBay unavailable")
        verify(action.visible)
        compare(action.text, "Retry")
        action.clicked()
        compare(audioSearches, 2)
        audioCallbacks[1]({rows: []})
        compare(status.text, "No matching AudioBookBay editions")
        verify(!action.visible)
    }
    function test_audiobook_download_completion_retires_pending_lookup() {
        extensions.setRows([{ id: "colosseum.well.indexers", enabled: true }])
        const item = page(extensions)
        item.startAudiobookLookup()
        audiobooks.downloadedKey = item.pairKey
        audiobooks.finished(item.pairKey, "/fixture/audio")
        audioCallbacks[0](null, "timeout")
        compare(item.audioLocal, true)
        compare(item.abLoading, false)
        compare(item.abLookupUnavailable, false)
        compare(audioSearches, 1)
    }
    function test_audiobookbay_missing_and_disabled_never_searches() {
        const item = page(extensions)
        compare(audioSearches, 0)
        extensions.setRows([{ id: "colosseum.well.indexers", enabled: false }])
        item.loadEditions()
        compare(audioSearches, 0)
        compare(item.abLoading, false)
    }
    function test_audiobookbay_uses_shared_extensions_prompt() {
        const item = page(extensions)
        item.showSources("audio")
        item.parent = promptHost.contentItem
        extensionRoutes.target = item
        extensionRoutes.clear()
        const action = findChild(item, "audiobookSourceExtensionsAction")
        verify(action !== null)
        verify(action.visible)
        action.triggered()
        compare(extensionRoutes.count, 1)
        extensions.setRows([{ id: "colosseum.well.indexers", enabled: true }])
        verify(!action.visible)
    }
    function test_audiobookbay_removal_discards_verified_and_late_releases() {
        const row = { slug: "fixture", narrators: [], infoHash: "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" }
        extensions.setRows([{ id: "colosseum.well.indexers", enabled: true }])
        const item = page(extensions)
        item.startAudiobookLookup()
        compare(audioSearches, 1)
        audioCallbacks[0]({ rows: [row] })
        compare(item.abRows.length, 1)
        compare(audiobooks.downloads, 0)
        extensions.setRows([])
        item.activateAudiobookRow(row)
        compare(audiobooks.downloads, 0)
        compare(item.abRows.length, 0)
        extensions.setRows([{ id: "colosseum.well.indexers", enabled: true }])
        compare(audioSearches, 2)
        extensions.setRows([])
        audioCallbacks[1]({rows:[row]})
        compare(item.abRows.length, 0)
    }
    function test_audiobookbay_requires_verified_row_and_allows_later_retry() {
        const row = { slug: "fixture", narrators: [], infoHash: "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" }
        extensions.setRows([{ id: "colosseum.well.indexers", enabled: true }])
        const item = page(extensions)
        item.startAudiobookLookup()
        audioCallbacks[0]({ rows: [row] })
        item.activateAudiobookRow({slug:"fixture"})
        compare(audiobooks.downloads, 0)
        extensions.setRows([])
        extensions.setRows([{ id: "colosseum.well.indexers", enabled: true }])
        audioCallbacks[1]({ rows: [row] })
        item.activateAudiobookRow(row)
        compare(hashCallbacks.length, 0)
        compare(audiobooks.downloads, 1)
    }
    function test_listen_and_read_along_use_the_known_recording() {
        const item = page(extensions, promptHost.contentItem)
        bridgeRoutes.target = item
        bridgeRoutes.clear()
        item.audiobookBridge = { workId: "work", recordingKey: "downloaded", narrators: [{ name: "Kate Reading" }, "Michael Kramer"] }
        compare(findChild(item, "biblioNarrator").text, "Narrated by Kate Reading & Michael Kramer")
        findChild(item, "biblioPrimaryListen").clicked()
        compare(bridgeRoutes.count, 1)
        compare(bridgeRoutes.signalArguments[0][0].recordingKey, "downloaded")
    }
    Component {
        id: streamStore
        QtObject {
            property int revision: 0
            property var rows: []
            function recordingsForWork(key) { return rows }
            function remember(request) { rows = [request]; ++revision; return true }
        }
    }
    SignalSpy { id: listens; signalName: "audiobookListenRequested" }
    function test_listen_returns_to_the_last_stream_and_skips_a_failed_one() {
        const item = page(extensions, promptHost.contentItem)
        listens.target = item
        listens.clear()
        item.audioStreamsRef = createTemporaryObject(streamStore, suite, { rows: [{ recordingKey: "live" }] })
        findChild(item, "biblioPrimaryListen").clicked()
        compare(listens.count, 1)
        compare(listens.signalArguments[0][0].recordingKey, "live")
        compare(audiobooks.downloads, 0)
        item.failedStreams = { live: true }
        compare(item.streamRecording, null)
    }
    Component {
        id: bookStore
        QtObject {
            property var asked: []
            property var raced: []
            property bool awaiting: false
            property var joined: []
            property var cancelled: []
            property bool epubOnly: false
            property var kept: ({})
            signal progress(string edition, real received, real total)
            signal finished(string edition, string path, string title, string language)
            signal failed(string edition, string reason)
            function open(edition, format, title, author, trackers, requireEpub) {
                epubOnly = !!requireEpub
                asked = asked.concat([{ edition, format, title, author }])
            }
            function race(copies, title, author, requireEpub, stillLooking) {
                awaiting = !!stillLooking
                raced = raced.concat([copies.map(copy => copy.id)])
                open(copies[0].id, copies[0].format, title, author, copies[0].trackers, requireEpub)
            }
            function finishLookup(id, copies) { joined = joined.concat([{ id, copies }]) }
            function cancel(edition) { cancelled = cancelled.concat([edition]) }
            function localBook(edition, title) { return kept[edition] || "" }
            function owns(edition, path) { return path.includes(edition) }
        }
    }
    readonly property string md5: "a".repeat(32)
    function streamingPage(rows, progressRef) {
        enable(true)
        const item = page(extensions, promptHost.contentItem)
        item.bookStreamsRef = createTemporaryObject(bookStore, suite)
        if (progressRef) item.progressRef = progressRef
        callbacks[callbacks.length - 1](rows || [edition()])
        torrents.searchFinished()
        tryVerify(() => !item.edLoading && !item.torLoading)
        return item
    }
    function test_the_best_copy_races_two_small_ones_and_the_best_shared_torrent() {
        const id = letter => letter.repeat(32), hash = letter => letter.repeat(40), KB = 1024
        const row = (letter, size, more) => Object.assign({ md5: id(letter), format: "epub", language: "English", exact: true,
                                                            best: letter === "1", sizeBytes: size * KB }, more)
        const rows = [row("1", 3800), row("2", 982), row("3", 426), row("4", 226), row("5", 20), row("6", 200, { exact: false }),
                      row("7", 200, { language: "German" }), row("8", 200, { format: "pdf" })]
        const tor = (letter, seeders, more) => Object.assign({ infoHash: hash(letter).toUpperCase(), title: "Offline fixture by Author", format: "EPUB",
                                                               seeders: seeders, pack: false }, more)
        const shared = [tor("a", 7), tor("b", 42), tor("c", 90, { pack: true }), tor("d", 90, { format: "PDF" }),
                        tor("e", 90, { title: "Another book by Author" }), tor("f", 90, { title: "Offline fixture (Abridged) by Author" })]
        for (const [press, winner, transport] of [["read", id("4"), "books"], ["read", hash("b"), "torrent"], ["along", id("3"), "books"]]) {
            reads.clear()
            const item = streamingPage(rows), store = item.bookStreamsRef
            reads.target = item
            item.torrents = shared
            if (press === "along") item.readBook("sources")
            else item.readBook()
            compare(store.raced, [[id("1"), id("4"), id("3"), hash("b")]])
            store.finished(id("9"), "/cache/9.epub", "", "")           // not one of them
            compare(reads.count, 0)
            store.progress(id("1"), 1, 4)
            compare(item.pendingReadReceived, 1)
            store.finished(winner, "/cache/won.epub", "", "")
            if (press === "along") continue
            compare(reads.count, 1)
            compare(reads.signalArguments[0][1].editionId, winner)
            compare(reads.signalArguments[0][1].editionTransport, transport)
        }
        // One picked by hand comes alone.
        const item = streamingPage(rows)
        item.readSource("books", id("2"), rows[1])
        compare(item.bookStreamsRef.raced, [])
        compare(item.bookStreamsRef.asked.length, 1)
    }
    function test_read_opens_the_book_without_downloading_it() {
        const item = streamingPage()
        const store = item.bookStreamsRef
        let added = 0
        item.collectionRef = { has: () => false, add: () => ++added }
        compare(item.primaryReadStatus(), "")                  // sources are named on their own page
        item.readBook()
        compare(store.asked, [{ edition: md5, format: "epub", title: "Offline fixture", author: "Author" }])
        verify(!store.epubOnly)
        compare(item.primaryReadStatus(), "Opening your book…")
        store.progress(md5, 25, 100)
        compare(item.primaryReadStatus(), "Opening your book… 25%")
        item.readBook()                                        // a second press waits for the first
        compare(store.asked.length, 1)
        compare(store.cancelled.length, 0)
        store.finished(md5, "/cache/books/" + md5 + ".epub", "", "")
        compare(reads.count, 1)
        compare(reads.signalArguments[0][0], "/cache/books/" + md5 + ".epub")
        compare(reads.signalArguments[0][1].editionId, md5)
        compare(reads.signalArguments[0][1].editionTransport, "books")
        verify(!item.pendingReadActive)
        compare(books.downloads, 0)
        compare(added, 0)
        verify(!item.localPath && !item.primaryReadStatus().includes("LibGen"))
    }
    function test_a_book_that_does_not_open_leads_to_sources() {
        const item = streamingPage()
        item.readBook()
        item.bookStreamsRef.failed(md5, "LibGen is not answering.")
        compare(item.sourceMode, "book")
        compare(item.readError, "LibGen is not answering.")
        verify(!item.pendingReadActive)
        compare(reads.count, 0)
    }
    function test_leaving_the_title_stops_the_opening_book() {
        const item = streamingPage()
        const store = item.bookStreamsRef
        item.readBook()
        item.book = { title: "Another", author: "Author" }
        compare(store.cancelled, [md5])
        store.finished(md5, "/cache/books/late.epub", "", "")
        compare(reads.count, 0)
    }
    function test_source_rows_read_or_download() {
        const item = streamingPage()
        const store = item.bookStreamsRef
        item.showSources("book")
        const row = findChild(item, "biblioEdition_" + md5)
        const read = findChild(row, "sourceLive_0")
        const arrow = findChild(row, "biblioSourceDownload_LibGen_0")
        tryVerify(() => read.visible && arrow.visible)
        compare(read.symbol, "read")
        verify(read.marked && arrow.quiet)
        mouseClick(arrow)
        compare(books.downloads, 1)
        verify(!item.pendingReadActive)                        // it is only kept, not opened
        read.triggered()
        compare(store.asked.length, 1)
        tryVerify(() => !read.visible)                         // the row shows how far it is
        store.progress(md5, 40, 100)
        const result = row.children[row.children.length - 1]
        compare(result.note, "40%")
        verify(result.cancelAvailable)
        result.cancelRequested()
        compare(store.cancelled, [md5])
        verify(!item.pendingReadActive)
        compare(books.cancels, 0)
        compare(books.downloads, 1)
    }
    function test_downloaded_book_never_streams() {
        books.state = "done"
        const item = streamingPage()
        item.readBook()
        compare(reads.signalArguments[0][0], "/fixture/book.epub")
        compare(item.bookStreamsRef.asked.length, 0)
        verify(item.primaryReadStatus().startsWith("Book on this device."))
    }
    function test_the_edition_read_last_is_streamed_again() {
        const last = "b".repeat(32)
        const saved = { id: last, title: "Offline fixture", author: "Author", progress: 0.4,
                        resume: { path: "/cache/books/" + last + ".epub",
                                  book: { title: "Offline fixture", author: "Author", editionId: last, editionTransport: "books" } } }
        const progress = { get: (kind, id) => kind === "book" && id === last ? saved : {}, recent: () => [saved] }
        const item = streamingPage([edition()], progress)
        compare(item.primaryReadLabel(), "Continue")
        verify(item.primaryReadStatus().startsWith("40% read."))
        item.readBook()
        compare(item.bookStreamsRef.asked[0].edition, last)
        compare(item.bookStreamsRef.asked[0].format, "epub")
        // Opened before, it needs no source at all.
        item._invalidateReadIntent()
        enable(false)
        item.bookStreamsRef.kept = { [last]: saved.resume.path }
        item.readBook()
        compare(item.bookStreamsRef.asked.length, 2)
        compare(item.readError, "")
    }
    function test_read_along_takes_an_epub() {
        const item = streamingPage([{ md5: md5, format: "epub", best: true }])
        item.readBook("narration")
        compare(item.bookStreamsRef.asked[0].edition, md5)
        alongs.target = item
        alongs.clear()
        item.bookStreamsRef.finished(md5, "/cache/books/" + md5 + ".epub", "", "")
        compare(alongs.count, 1)
        compare(alongs.signalArguments[0][1], "narration")
        compare(reads.count, 0)

        const other = streamingPage([{ md5: "c".repeat(32), format: "pdf", best: true }])
        other.readBook("narration")
        compare(other.sourceMode, "book")
        compare(other.readError, "Read Along needs an EPUB, and none was found.")
        compare(other.bookStreamsRef.asked.length, 0)
    }
    SignalSpy { id: alongs; signalName: "readAlongRequested" }
    Component {
        id: listener
        QtObject {
            property var heard: []
            property int stops: 0
            signal paired(string key)
            signal unpaired(string key)
            signal pairingUnavailable(string key)
            function pair(book, key, files) { heard.push([book, key, files]) }
            function stopPairing() { ++stops }
        }
    }
    Component {
        id: racingStore
        QtObject {
            property int revision: 0
            property var asked: []
            property var remembered: []
            property string winner: ""
            property bool accept: true
            signal found(string key, var files, var names)
            function recordingsForWork(key) { return remembered }
            function remember(request) { if (!accept) return false; remembered = [request]; ++revision; return true }
            function find(request) { asked.push(request.recordingKey) }
            function stopFinding(key) { winner = key || "" }
        }
    }
    // A page whose EPUB is ready and that has these audiobooks: letters, each one a torrent.
    function racingPage(letters, editions) {
        const item = streamingPage(editions || [{ md5: md5, format: "epub", best: true }])
        item.narrationRef = createTemporaryObject(listener, suite)
        item.audioStreamsRef = createTemporaryObject(racingStore, suite)
        item.abRows = letters.map(letter => audioRow(item, letter))
        item.abLoading = false
        tryVerify(() => item.audioResults.length === letters.length && !item.audioSearching)
        alongs.target = item
        alongs.clear()
        return item
    }
    function audioRow(item, letter) {
        return { slug: letter, infoHash: letter.repeat(40), title: letter, narrators: [],
                 request: { sourceKind: "tankorent", infoHash: letter.repeat(40), recordingKey: letter, pairKey: item.pairKey } }
    }
    function test_reopening_keeps_the_recording_and_uses_its_current_trackers() {
        const item = racingPage(["b", "a"])
        const saved = audioRow(item, "a").request
        saved.trackers = ["udp://old", "udp://shared"]
        saved.names = ["chapter.mp3"]
        item.audioStreamsRef.remember(saved)
        const current = audioRow(item, "a"), other = audioRow(item, "b")
        current.request.trackers = ["udp://new", "udp://shared"]
        other.request.trackers = ["udp://different"]
        item.abRows = [other, current]
        const rows = item.pairCandidates()
        compare(rows.map(row => row.key), ["a", "b"])
        compare(rows[0].request.names, ["chapter.mp3"])
        compare(rows[0].request.trackers, ["udp://new", "udp://shared", "udp://old"])
        listens.target = item
        listens.clear()
        item.listen()
        compare(listens.signalArguments[0][0].trackers, rows[0].request.trackers)
    }
    function test_read_along_starts_the_first_epub_and_accepts_a_late_catalogue() {
        const tor = { title: "Offline fixture by Author", format: "EPUB", seeders: 12,
                      infoHash: "b".repeat(40), trackers: ["udp://current"] }
        for (const torrentFirst of [true, false]) {
            const item = racingPage(["a"]), store = item.bookStreamsRef
            if (torrentFirst) item.editions = []
            else item.torLoading = true
            if (torrentFirst) { item.edLoading = true; item.torrents = [tor] }
            item.readAlong()
            const first = torrentFirst ? tor.infoHash : md5
            const other = torrentFirst ? md5 : tor.infoHash
            compare(store.raced, [[first]])
            verify(store.awaiting && store.epubOnly)
            compare(item.audioStreamsRef.asked, [])
            if (torrentFirst) { item.editions = [edition()]; item.edLoading = false }
            else { item.torrents = [tor]; item.torLoading = false }
            item._resolvePendingLookup(item.pendingReadGeneration)
            item._resolvePendingLookup(item.pendingReadGeneration)
            compare(store.asked.length, 1)
            compare(store.joined.length, 1)
            compare(store.joined[0].id, first)
            compare(store.joined[0].copies.map(copy => copy.id), [other])
            if (!torrentFirst) compare(store.joined[0].copies[0].trackers, tor.trackers)
            compare(item.audioStreamsRef.asked, [])
            store.finished(other, "/cache/winner.epub", "", "")
            compare(item.audioStreamsRef.asked, ["a"])
            store.finished(first, "/cache/loser.epub", "", "")
            compare(item.audioStreamsRef.asked, ["a"])
            item._invalidateReadIntent()
        }
    }
    function test_read_along_recognises_a_named_epub_and_limits_the_race_to_one_torrent() {
        const item = racingPage(["a"]), store = item.bookStreamsRef
        const release = (id, format, note, seeders) => ({
            title: "Offline fixture by Author " + note, format, seeders, infoHash: id.repeat(40)
        })
        item.editions = []
        item.edLoading = true
        item.torrents = [release("a", "EBOOK", "(mobi, PDF)", 100),
                         release("b", "EBOOK", "(epub,mobi)", 52),
                         release("c", "EPUB", "", 13)]
        item.readAlong()
        compare(store.raced, [["b".repeat(40)]])
        verify(store.epubOnly)
        item.editions = [edition()]
        item.edLoading = false
        item._resolvePendingLookup(item.pendingReadGeneration)
        compare(store.joined[0].copies.map(copy => copy.id), [md5])
        compare(item.audioStreamsRef.asked, [])
        item._invalidateReadIntent()
    }
    function test_late_search_after_cancel_and_ordinary_read() {
        const item = racingPage(["a"]), store = item.bookStreamsRef
        item.torLoading = true
        item.readBook()
        compare(store.asked.length, 0)
        item.readAlong()
        compare(store.raced, [[md5]])
        findChild(item, "biblioReadAlong").clicked()
        compare(store.cancelled, [md5])
        item.torLoading = false
        item._resolvePendingLookup(item.pendingReadGeneration)
        store.finished(md5, "/cache/stale.epub", "", "")
        compare(store.joined, [])
        compare(item.audioStreamsRef.asked, [])
    }
    function test_read_along_races_the_recordings() {
        const item = racingPage(["a", "b", "c", "d"])
        const streams = item.audioStreamsRef, narration = item.narrationRef
        item.readAlong()
        compare(streams.asked, [])                             // the book comes first
        item.bookStreamsRef.finished(md5, "/cache/book.epub", "", "")
        compare(streams.asked, ["a", "b", "c"])                // three at once
        verify(item.primaryReadStatus().startsWith("Trying 3 audiobooks"))
        item.readAlong()                                       // pressing again does not start over
        compare(streams.asked.length, 3)
        streams.found("a", ["a1", "a2"], [])
        streams.found("b", ["b1"], [])
        compare(narration.heard, [["/cache/book.epub", "a", ["a1", "a2"]], ["/cache/book.epub", "b", ["b1"]]])
        narration.unpaired("a")                                // another text: the next one takes its place
        tryCompare(streams, "asked", ["a", "b", "c", "d"])
        compare(alongs.count, 0)
        streams.found("d", ["d1"], [])
        narration.paired("d")                                  // the first to follow the book
        compare(alongs.count, 1)
        compare(alongs.signalArguments[0][0].path, "/cache/book.epub")
        compare(alongs.signalArguments[0][1], "d")
        compare(streams.remembered[0].recordingKey, "d")
        compare(streams.winner, "d")
        narration.paired("b")
        compare(alongs.count, 1)
        compare(item.autoPair.count, 0)
    }
    function test_read_along_action_cancels_at_either_stage() {
        const item = racingPage(["a"])
        const store = item.bookStreamsRef, streams = item.audioStreamsRef
        const action = findChild(item, "biblioReadAlong")
        action.clicked()
        compare(action.text, "Cancel")
        verify(store.epubOnly)
        compare(item.primaryReadLabel(), "Read")
        store.progress(md5, 1, 4)
        compare(findChild(item, "biblioBookProgress").fraction, 0.25)
        verify(item.primaryReadStatus().includes("25%"))
        action.clicked()
        compare(store.cancelled, [md5])
        store.finished(md5, "/cache/book.epub", "", "")
        compare(streams.asked, [])
        compare(action.text, "Read Along")
        action.clicked()
        store.finished(md5, "/cache/book.epub", "", "")
        streams.found("a", ["a1"], [])
        compare(action.text, "Cancel")
        action.clicked()
        item.narrationRef.paired("a")
        compare(alongs.count, 0)
        compare(streams.remembered, [])
        compare(action.text, "Read Along")
    }
    function test_stalled_audio_does_not_reacquire_the_book() {
        const item = racingPage(["a"], [{md5, format: "epub", best: true, exact: true},
                                            {md5: "b".repeat(32), format: "epub", exact: true}])
        item.readAlong()
        item.bookStreamsRef.finished(md5, "/cache/book.epub", "", "")
        item.audioStreamsRef.found("a", ["a1"], [])
        item.narrationRef.pairingUnavailable("a")
        tryCompare(item, "sourceMode", "audio")
        compare(item.bookStreamsRef.asked.length, 1)
        verify(item.readError.includes("sharing"))
        compare(alongs.count, 0)
    }
    function test_unremembered_stream_cannot_open_a_silent_reader() {
        const item = racingPage(["a"])
        item.audioStreamsRef.accept = false
        item.readAlong()
        item.bookStreamsRef.finished(md5, "/cache/book.epub", "", "")
        item.audioStreamsRef.found("a", ["a1"], [])
        item.narrationRef.paired("a")
        compare(item.sourceMode, "audio")
        verify(item.readError.length > 0)
        compare(alongs.count, 0)
    }
    function test_only_a_complete_epub_can_enter_pairing() {
        const item = racingPage(["a"], [{md5: "b".repeat(32), format: "pdf", best: true},
                                            {md5, format: "epub", exact: true}])
        item.readAlong()
        compare(item.bookStreamsRef.asked[0].edition, md5)
        item.bookStreamsRef.finished(md5, "/cache/book.pdf", "", "")
        compare(item.sourceMode, "book")
        compare(item.audioStreamsRef.asked, [])
        compare(alongs.count, 0)
    }
    function test_a_silent_torrent_waits_its_turn_and_nothing_fitting_opens_the_sources() {
        const item = racingPage(["a", "b", "c", "d"])
        const streams = item.audioStreamsRef, narration = item.narrationRef
        item.readAlong()
        item.bookStreamsRef.finished(md5, "/cache/book.epub", "", "")
        streams.found("a", [], [])                                 // nobody shares it right now
        tryCompare(streams, "asked", ["a", "b", "c", "d"])
        for (const key of ["b", "c", "d"]) { streams.found(key, [key], []); narration.unpaired(key) }
        tryCompare(streams, "asked", ["a", "b", "c", "d", "a"])
        streams.found("a", [], [])
        tryCompare(item, "sourceMode", "audio")
        compare(streams.asked.length, 5)                       // a second chance, and none for a wrong text
        compare(item.readError, "None of these audiobooks follows this book. Pick the one you want.")
        compare(alongs.count, 0)
    }
    function test_audiobooks_that_nobody_shares_cost_no_second_book() {
        const copy = letter => ({ md5: letter.repeat(32), format: "epub", best: letter === "1", exact: true })
        const item = racingPage(["a"], [copy("1"), copy("2")])
        item.readAlong()
        item.bookStreamsRef.finished("1".repeat(32), "/cache/1.epub", "", "")
        item.audioStreamsRef.found("a", [], [])
        tryCompare(item, "sourceMode", "audio")
        compare(item.audioStreamsRef.asked, ["a"])             // alone, it is asked once
        compare(item.bookStreamsRef.asked.length, 1)
        verify(item.readError.startsWith("Nobody is sharing"))
    }
    function test_when_no_recording_fits_another_copy_of_the_book_is_tried() {
        const copy = (letter, exact) => ({ md5: letter.repeat(32), format: "epub", best: letter === "1", exact: exact })
        const item = racingPage(["a"], [copy("1", true), copy("2", false), copy("3", true)])
        const streams = item.audioStreamsRef, narration = item.narrationRef, store = item.bookStreamsRef
        const opened = () => store.asked.map(row => row.edition[0])
        item.readAlong()
        store.finished("1".repeat(32), "/cache/1.epub", "", "")
        streams.found("a", ["a1"], [])
        narration.unpaired("a")
        tryVerify(() => store.asked.length === 2)
        compare(opened(), ["1", "3"])                          // never one that may be another book
        compare(narration.stops, 0)                            // what was heard is kept
        verify(item.primaryReadStatus().endsWith("Trying another copy…"))
        store.finished("3".repeat(32), "/cache/3.epub", "", "")
        streams.found("a", ["a1"], [])
        compare(narration.heard[1], ["/cache/3.epub", "a", ["a1"]])
        narration.paired("a")
        compare(alongs.signalArguments[0][0].path, "/cache/3.epub")
        compare(alongs.signalArguments[0][0].editionId, "3".repeat(32))
    }
    function test_a_recording_that_names_itself_shortened_never_races() {
        const item = racingPage(["a", "b", "c", "d"])
        const streams = item.audioStreamsRef, narration = item.narrationRef
        item.readAlong()
        item.bookStreamsRef.finished(md5, "/cache/book.epub", "", "")
        streams.found("a", ["a1", "a2"], ["Book [Abridged]/01.mp3", "Book [Abridged]/02.mp3"])
        streams.found("b", ["b1", "b2"], ["Book (Unabridged)/Disc 1/01.mp3", "Book (Unabridged)/Disc 2/01.mp3"])
        streams.found("c", ["c1", "c2"], ["Book/00 Summary.mp3", "Book/01.mp3"])      // one odd file proves nothing
        compare(narration.heard.map(row => row[1]), ["b", "c"])
        tryCompare(streams, "asked", ["a", "b", "c", "d"])                             // the next one takes its place
    }
    function test_only_shortened_recordings_cost_no_second_book() {
        const copy = letter => ({ md5: letter.repeat(32), format: "epub", best: letter === "1", exact: true })
        const item = racingPage(["a"], [copy("1"), copy("2")])
        item.readAlong()
        item.bookStreamsRef.finished("1".repeat(32), "/cache/1.epub", "", "")
        item.audioStreamsRef.found("a", ["a1"], ["BBC Radio 4 - Book.mp3"])
        tryCompare(item, "sourceMode", "audio")
        compare(item.bookStreamsRef.asked.length, 1)
        compare(item.narrationRef.heard, [])
        compare(item.readError, "These audiobooks are shortened or dramatised. Pick the one you want.")
    }
    function test_what_uploaders_wrote_puts_a_shortened_recording_last() {
        const described = item => {
            const sites = { asked: [], done: [], resolve: (site, url, done) => { sites.asked.push(site + " " + url); sites.done.push(done) } }
            item.sitesRef = sites
            item.abRows = item.abRows.map(row => Object.assign({}, row, { detailsUrl: row.slug === "b" ? "" : "7" + row.slug,
                request: Object.assign({}, row.request, { sourceRef: "piratebay:" + row.infoHash }) }))
            return sites
        }
        const few = racingPage(["a", "b", "c"]), quiet = described(few)
        few.readAlong()
        wait(20)
        compare(quiet.asked, [])                               // all of them are heard anyway
        const item = racingPage(["a", "b", "c", "d"]), sites = described(item)
        wait(20)
        compare(sites.asked, [])                               // and nobody asked for Read Along yet
        item.readAlong()
        tryVerify(() => sites.asked.length === 3)
        compare(sites.asked, ["piratebay 7a", "piratebay 7c", "piratebay 7d"])
        sites.done[0]({ description: "An abridged reading." }, "")
        sites.done[1]({ description: "Publisher's Summary: the unabridged novel." }, "")
        sites.done[2]({}, "unavailable")
        item.bookStreamsRef.finished(md5, "/cache/book.epub", "", "")
        compare(item.audioStreamsRef.asked, ["b", "c", "d"])
        compare(sites.asked.length, 3)
    }
    function test_a_book_that_calls_itself_a_guide_waits_behind_the_others() {
        const copy = letter => ({ md5: letter.repeat(32), format: "epub", best: letter === "1", exact: letter !== "2" })
        const editions = [copy("1"), copy("2"), copy("3"), copy("4"), copy("5")]
        const guide = "Offline fixture SparkNotes Literature Guide"
        const opened = store => store.asked.map(row => row.edition[0]).join("")
        let item = streamingPage(editions), store = item.bookStreamsRef
        item.readBook()
        store.finished("1".repeat(32), "/cache/1.epub", guide, "")
        compare(opened(store), "13")                           // never one that may be another book
        compare(reads.count, 0)
        compare(item.primaryReadStatus(), "Opening your book…")
        store.finished("3".repeat(32), "/cache/3.epub", "Offline Fixture: The Graphic Novel 1", "")
        compare(reads.count, 1)
        compare(reads.signalArguments[0][0], "/cache/3.epub")
        compare(reads.signalArguments[0][1].editionId, "3".repeat(32))

        // It is not thrown away: when the others are no better, or do not arrive, it opens after all.
        for (const end of ["guide", "failed"]) {
            reads.clear()
            item = streamingPage(editions); store = item.bookStreamsRef
            reads.target = item
            item.readBook()
            store.finished("1".repeat(32), "/cache/1.epub", guide, "")
            if (end === "failed") store.failed("3".repeat(32), "LibGen is not answering.")
            else {
                store.finished("3".repeat(32), "/cache/3.epub", guide, "")
                store.finished("4".repeat(32), "/cache/4.epub", guide, "")
            }
            compare(reads.count, 1, end)
            compare(reads.signalArguments[0][0], "/cache/1.epub")
            compare(item.sourceMode, "")
        }
        // One picked by hand opens as it is, and so does the only one.
        reads.clear()
        item = streamingPage(editions); reads.target = item
        item.readSource("books", "3".repeat(32), copy("3"))
        item.bookStreamsRef.finished("3".repeat(32), "/cache/3.epub", guide, "")
        compare(reads.count, 1)
        reads.clear()
        item = streamingPage([copy("1")]); reads.target = item
        item.readBook()
        item.bookStreamsRef.finished("1".repeat(32), "/cache/1.epub", guide, "")
        compare(reads.count, 1)
    }
    function test_a_translation_never_opens_by_itself() {
        const copy = (letter, language) => ({ md5: letter.repeat(32), format: "epub", best: letter === "1", exact: true, language: language })
        const opened = store => store.asked.map(row => row.edition[0]).join("")
        for (const press of ["readBook", "readAlong"]) {
            const item = racingPage(["a"], [copy("1", "English"), copy("2", "Portuguese"), copy("3", "English")])
            const store = item.bookStreamsRef
            reads.target = item
            reads.clear()
            item[press]()
            store.finished("1".repeat(32), "/cache/1.epub", "Offline fixture", "pt")      // LibGen said English
            compare(opened(store), "13")                                                  // and never the one it says is not
            store.finished("3".repeat(32), "/cache/3.epub", "Offline fixture (trad. Someone)", "en")
            compare(reads.count + alongs.count, 0)
            compare(item.audioStreamsRef.asked, [])
            compare(item.sourceMode, "book")
            verify(item.readError.startsWith("Only translations"))
        }
        // One picked by hand opens as it is.
        const item = racingPage(["a"], [copy("1", "English"), copy("2", "Portuguese")])
        reads.target = item
        reads.clear()
        item.readSource("books", "2".repeat(32), item.editions[1])
        item.bookStreamsRef.finished("2".repeat(32), "/cache/2.epub", "Offline fixture", "pt")
        compare(reads.count, 1)

        for (const label of ["Lolita (trad. Francesc Roca)", "Mi Lolita [Libros][Castellano]", "Dune (Audiobook Spanish)", "Lolita [ita]",
                             "De Hobbit luisterboek", "Harry_Potter_Deutsch.mp3", "Lolita.FRENCH.epub"])
            verify(BiblioApi.isTranslation(label, "Lolita", "Vladimir Nabokov"), label)
        for (const label of ["Lolita by Vladimir Nabokov epub RtR", "Crime and Punishment translated by Constance Garnett",
                             "Spanish-English edition", "Lolita, polished", ""])
            verify(!BiblioApi.isTranslation(label, "Lolita", "Vladimir Nabokov"), label)
        verify(!BiblioApi.isTranslation("In the Woods - Tana French.epub", "In the Woods", "Tana French"))
        verify(!BiblioApi.isTranslation("The Spanish Love Deception", "The Spanish Love Deception", "Elena Armas"))
        for (const language of ["en", "EN-US", "eng", "", undefined, "und"]) verify(!BiblioApi.isForeign(language), String(language))
        for (const language of ["pt", "pt-BR", "es", "ita"]) verify(BiblioApi.isForeign(language), language)
    }
    function test_only_read_along_starts_a_recording_whose_name_proves_little() {
        const item = racingPage(["a"])
        item.abRows[0].request.unsure = true
        compare(item.bestAudio(), null)
        item.readAlong()
        item.bookStreamsRef.finished(md5, "/cache/book.epub", "", "")
        compare(item.audioStreamsRef.asked, ["a"])
    }
    function test_read_along_skips_a_guide_before_any_listening() {
        const copy = letter => ({ md5: letter.repeat(32), format: "epub", best: letter === "1", exact: true })
        const item = racingPage(["a"], [copy("1"), copy("2")])
        const store = item.bookStreamsRef, streams = item.audioStreamsRef
        item.readAlong()
        store.finished("1".repeat(32), "/cache/1.epub", "Offline fixture (Abridged)", "")
        compare(streams.asked, [])
        store.finished("2".repeat(32), "/cache/2.epub", "Offline fixture", "")
        compare(streams.asked, ["a"])
        streams.found("a", ["a1"], ["a.m4b"])
        item.narrationRef.paired("a")
        compare(alongs.signalArguments[0][0].path, "/cache/2.epub")
    }
    function test_recordings_on_this_device_race_before_any_stream() {
        const item = racingPage(["a"])
        audiobooks.recordings = ["one", "two"].map(key => ({
            recordingKey: key, pairKey: item.pairKey, files: [key + ".m4b"]
        }))
        item.localRecordings = audiobooks.recordingsForWork(item.pairKey)
        const streams = item.audioStreamsRef, narration = item.narrationRef
        item.readAlong()
        item.bookStreamsRef.finished(md5, "/cache/book.epub", "", "")
        compare(narration.heard.map(row => row[1]), ["one", "two"])
        narration.unpaired("one")
        wait(20)
        compare(streams.asked, [])
        narration.unpaired("two")
        tryCompare(streams, "asked", ["a"])
    }
    function test_a_late_search_joins_the_race_and_reading_ends_it() {
        const item = racingPage(["a"])
        const streams = item.audioStreamsRef, narration = item.narrationRef
        item.abLoading = true
        item.readAlong()
        item.bookStreamsRef.finished(md5, "/cache/book.epub", "", "")
        compare(streams.asked, ["a"])
        streams.found("a", ["a1"], [])
        narration.unpaired("a")
        wait(20)
        compare(item.sourceMode, "")                           // the search is still running
        compare(item.primaryReadStatus(), "Finding an audiobook…")
        item.abRows = item.abRows.concat(audioRow(item, "b"))
        tryCompare(streams, "asked", ["a", "b"])
        item.readBook()                                        // plain Read instead
        streams.found("b", ["b1"], [])
        narration.paired("b")
        compare(alongs.count, 0)
        compare(item.autoPair.book, "")
    }
    function test_read_along_keeps_a_narrator_picked_by_hand() {
        const item = racingPage(["a"])
        item.localRecordings = [{ recordingKey: "one" }, { recordingKey: "two" }]
        item.audioRecordingKey = "two"
        item.readAlong()
        item.bookStreamsRef.finished(md5, "/cache/book.epub", "", "")
        compare(item.narrationRef.heard.length, 0)
        compare(alongs.signalArguments[0][1], "two")
    }
    function test_missing_audiobook_opens_the_audiobook_sources() {
        enable(true)
        const item = page(extensions, promptHost.contentItem)
        item.audioResults
        item.abLoading = false
        tryVerify(() => !item.audioSearching)
        verify(item.audioMissing)
        const listen = findChild(item, "biblioPrimaryListen")
        verify(listen.missing && listen.enabled && findChild(item, "biblioReadAlong").missing)
        listen.clicked()
        compare(item.sourceMode, "audio")
    }
    function test_library_treats_both_halves_as_one_title() {
        const item = page(extensions)
        item.book = { id: "audio:work", audiobookWorkId: "work", title: "Offline fixture", author: "Author", cover: "square.jpg" }
        compare(item.libraryEntry().id, "audiobook:work")
        compare(item.libraryEntry().type, "audiobook")
        const saved = [item.pairKey]
        let added = 0
        item.collectionRef = { has: (world, id) => saved.includes(id), add: () => ++added }
        item.collectBook()
        compare(added, 0)
        saved.pop()
        item.collectBook()
        compare(added, 1)
    }
    function test_tankorent_missing_or_disabled_does_not_search() {
        const item = page(extensions)
        compare(torrents.searches, 0)
        extensions.setRows([{ id: "colosseum.well.indexers", enabled: false }])
        item.loadTorrents()
        compare(torrents.searches, 0)
        compare(item.torLoading, false)
    }
    function test_tankorent_toggle_discards_late_results_and_reenable_searches() {
        extensions.setRows([{ id: "colosseum.well.indexers", enabled: true }])
        const item = page(extensions)
        compare(torrents.searches, 1)
        extensions.setRows([])
        torrents.resultsReady([{ infoHash: "late", title: "Late result" }])
        compare(item.torrents.length, 0)
        compare(item.torLoading, false)
        extensions.setRows([{ id: "colosseum.well.indexers", enabled: true }])
        compare(torrents.searches, 2)
        torrents.resultsReady([{ infoHash: "current", title: "Current result" }])
        compare(item.torrents.length, 1)
    }
    function test_tankorent_missing_blocks_stale_new_downloads() {
        const item = page(extensions)
        const row = { infoHash: "fixture", title: "Fixture" }
        item.downloadTorrent(row)
        compare(torrents.downloads, 0)
        const gen = item._beginReadIntent()
        item._targetReadCandidate(item._candidate("torrent", row.infoHash, "EPUB", "", row), gen)
        compare(torrents.downloads, 0)
        verify(!item.pendingReadActive)
        compare(books.deletions, 0)
    }
    function test_tankorent_enabled_starts_acquisition() {
        extensions.setRows([{ id: "colosseum.well.indexers", enabled: true }])
        const item = page(extensions)
        item.downloadTorrent({ infoHash: "fixture", title: "Fixture" })
        compare(torrents.downloads, 1)
    }
    function test_tankorent_disable_keeps_existing_foreground_download() {
        extensions.setRows([{ id: "colosseum.well.indexers", enabled: true }])
        const item = page(extensions)
        const row = { infoHash: "fixture", title: "Fixture" }
        torrents.state = "downloading"
        const gen = item._beginReadIntent()
        verify(item._targetReadCandidate(item._candidate("torrent", row.infoHash, "EPUB", "", row), gen))
        extensions.setRows([])
        compare(item.pendingReadTransport, "torrent")
        torrents.state = "done"
        torrents.finished("fixture", "/fixture/torrent.epub")
        compare(reads.count, 1)
        compare(reads.signalArguments[0][0], "/fixture/torrent.epub")
        compare(torrents.downloads, 0)
    }
    function test_search_reads_libgen_site_file_rows() {
        const md5 = "92651ea7d95073ba4c8d345285b6bf74"
        const fake = {
            args: [], cancelled: -1,
            search: function(id, query, world, done) {
                fake.args = [id, query, world]
                done([{ title: "Dune", detailsUrl: "https://libgen.la/ads.php?md5=" + md5.toUpperCase(),
                        sizeBytes: 1048576, facts: { format: "EPUB", year: "1965", language: "English", author: "Frank Herbert" } },
                      { title: "No file id", detailsUrl: "https://libgen.la/edition.php?id=1" }], "")
                return 7
            },
            cancel: function(request) { fake.cancelled = request }
        }
        let shown = null
        const request = originalSearch("Dune", "Frank Herbert", function(eds) { shown = eds }, fake)
        compare(fake.args, ["libgen", "Dune Frank Herbert", "books"])
        compare(shown.length, 1)
        compare(shown[0].md5, md5)
        compare(shown[0].format, "epub")
        compare(shown[0].size, "1.0 MB")
        compare(shown[0].year, "1965")
        compare(shown[0].language, "English")
        verify(shown[0].best)
        request.cancel()
        compare(fake.cancelled, 7)
        let none = null
        originalSearch("Dune", "", function(eds) { none = eds }, null)
        compare(none, [])
    }
    // What LibGen really answered on 2026-12-25.
    function test_only_this_book_is_recommended() {
        const austen = ["Pride and Prejudice", "Jane Austen"], potter = ["Harry Potter and the Chamber of Secrets", "J. K. Rowling"]
        for (const [name, by, book] of [
                ["Pride and Prejudice: Jane Austen", "Jane Austen", austen],
                ["Pride & Prejudice", "Austen, Jane", austen],
                ["Jane Austen - Pride and Prejudice (Penguin Classics) [EPUB]", "", austen],
                ["Harry Potter and the Chamber of Secrets by J.K. Rowling", "Rowling, J. K.", potter],
                ["Harry Potter and the Chamber of Secrets (UK)", "Rowling, Joanne Kathleen(Author)", potter],
                ["Hobbit", "J. R. R. Tolkien [Tolkien, J. R. R.]", ["The Hobbit", "J.R.R. Tolkien"]],
                ["Slow Horses", "Herron, Mick(Author)", ["Slow Horses: Slough House 1", "Mick Herron"]]])
            verify(BiblioApi.isThisBook(name, by, book[0], book[1]), name)
        for (const [name, by, book] of [
                ["Pride, Prejudice and Wicked Pleasure", "Austen, Jane & Brown, Em", austen],
                ["Pride and Prejudice and kitties a cat-lover's romp", "Jane Austen, Pamela Jane", austen],
                ["Pride and Prejudice", "Alice McVeigh", austen],
                ["해리 포터와 비밀의 방 (harry potter and the chamber of secrets)", "Rowling, J. K", potter],
                ["Sisterhood of Dune Brian Herbert & Kevin J Anderson", "Frank Herbert; Brian Herbert", ["Dune", "Frank Herbert"]],
                ["Dune Messiah", "Frank Herbert", ["Dune", "Frank Herbert"]],
                ["A Court of Silver Flames (A Court of Thorns and Roses)", "Maas, Sarah J.", ["A Court of Thorns and Roses", "Sarah J. Maas"]]])
            verify(!BiblioApi.isThisBook(name, by, book[0], book[1]), name)

        const row = (title, author, language, id) => ({ title: title, detailsUrl: "https://libgen.la/ads.php?md5=" + id.repeat(32),
            sizeBytes: 1024, facts: { format: "epub", author: author, language: language } })
        const search = rows => {
            let shown = null
            originalSearch("Slow Horses", "Mick Herron", eds => shown = eds, { search: (id, query, world, done) => done(rows, ""), cancel() {} })
            return shown
        }
        const deluxe = row("Slow Horses Deluxe Edition", "Mick Herron", "English", "a"), german = row("Slow Horses", "Herron, Mick", "German", "b")
        let shown = search([deluxe, german, row("Slow Horses", "Herron, Mick", "English", "c")])
        compare(shown.map(ed => ed.md5[0]).join(""), "cba")
        compare(shown.map(ed => ed.best), [true, false, false])
        compare(shown[2].title, "Slow Horses Deluxe Edition")
        shown = search([deluxe, german])
        verify(!shown.some(ed => ed.best))
    }
    // LibGen's labels on 2026-12-25: the guide has the novel's title and author, and says what it is beside them.
    function test_a_guide_or_a_shortened_edition_is_not_the_book() {
        for (const label of ["SparkNotes Literature Guide", "Spark Publishing", "CliffsNotes", "Cliff\u2019s Notes", "York Notes Advanced",
                             "Study Guide", "Summary & Analysis", "1984 (Abridged)", "1984_abridged_01.mp3", "Penguin Readers",
                             "Reader's Digest Condensed Books", "1984 [GraphicAudio]", "1984 (Dramatised)", "BBC Radio 4 - 1984.mp3"])
            verify(BiblioApi.isOtherText(label, "1984"), label)
        for (const label of ["", undefined, "1984", "Penguin Classics", "AmazonClassics Edition", "Penguin Books Ltd", "Signet",
                             "1984 (Unabridged)", "1984 [Un-Abridged]", "1984 Unabridged/Disc 1/01.mp3", "A Game of Thrones: The Graphic Novel 1", "A Song of Ice and Fire"])
            verify(!BiblioApi.isOtherText(label, "1984"), String(label))
        verify(!BiblioApi.isOtherText("A Study Guide to Hamlet", "A Study Guide to Hamlet"))

        const row = (id, title, series, publisher) => ({ title: title, detailsUrl: "https://libgen.la/ads.php?md5=" + id.repeat(32),
            sizeBytes: 1024, facts: { format: "epub", author: "Orwell, George", language: "English", series: series, publisher: publisher } })
        let shown = null
        originalSearch("1984", "George Orwell", eds => shown = eds, { cancel() {}, search: (id, query, world, done) => done([
            row("a", "1984, George Orwell", "SparkNotes Literature Guide", "Spark Publishing"),
            row("b", "1984 (Abridged)", "", ""), row("c", "1984", "", "Signet")], "") })
        compare(shown.map(ed => ed.md5[0]).join(""), "cab")    // still there to pick by hand
        compare(shown.map(ed => ed.best), [true, false, false])
        compare(shown.map(ed => ed.exact), [true, false, false])
    }
    // What AudioBookBay really answered on 2026-12-25.
    function test_only_all_of_this_book_starts_by_itself() {
        const wings = ["A Court of Wings and Ruin", "Sarah J. Maas"]
        for (const [name, by, book] of [
                ["A Court of Wings and Ruin (A Court of Thorns and Roses #3)", "Sarah J. Maas", wings],
                ["Icebreaker [UCMH Series, Book 1]", "Hannah Grace", ["Icebreaker: A Novel", "Hannah Grace"]],
                ["Fourth Wing (Updated Version)", "Rebecca Yarros", ["Fourth Wing", "Rebecca Yarros"]],
                ["Henry IV, Part 1 (Unabridged)", "William Shakespeare", ["Henry IV, Part 1", "William Shakespeare"]]])
            verify(BiblioApi.isThisRecording({ title: name, author: by }, book[0], book[1]), name)
        for (const name of ["A Court of Wings and Ruin (Part 1 of 3) (Dramatized Adaptation)", "A Court of Wings and Ruin [GraphicAudio]",
                            "A Court of Wings and Ruin (Abridged)", "A Court of Mist and Fury (A Court of Thorns and Roses #2)"])
            verify(!BiblioApi.isThisRecording({ title: name, author: "Sarah J. Maas" }, wings[0], wings[1]), name)
    }
    function test_house_rating_is_a_number() {
        compare(BiblioApi.bookForRoute({ title: "Dune", rating: { average: 4.27, count: 9 } }).rating, "4.3")
        compare(BiblioApi.bookForRoute({ title: "Dune", rating: { average: 0, count: 0 } }).rating, "")
        compare(BiblioApi.bookForRoute({ title: "Dune", rating: "4.1" }).rating, "4.1")
    }
    function test_read_asks_when_nothing_is_clearly_this_book() {
        const item = streamingPage([{ md5: md5, format: "epub", exact: false, title: "Another book" }])
        item.readBook()
        compare(item.bookStreamsRef.asked.length, 0)
        compare(item.sourceMode, "book")
        compare(item.readError, "None of these is clearly this book. Pick the one you want.")
        item.torrents = [{ infoHash: "a".repeat(40), title: item.book.title + " and Zombies", format: "EPUB" },
                         { infoHash: "b".repeat(40), title: item.book.author + " - " + item.book.title + " (retail) EPUB", format: "EPUB" }]
        item.readBook()
        compare(item.bookStreamsRef.asked[0].edition, "b".repeat(40))
    }
    function test_find_editions_turns_libgen_back_on_in_tankorent() {
        enable(false)
        const item = page(extensions)
        compare(searches, 0)
        verify(item.enableLibgen())
        compare(extensions.tankorentLibgenSelected, true)
        compare(searches, 1)
    }
    function test_missing_extension_does_not_search() {
        const item = page(null)
        compare(searches, 0)
    }
    function test_disabled_or_missing_entry_blocks_stale_acquisition() {
        const item = page(extensions)
        compare(searches, 0)
        item.editions = [edition()]
        item.downloadEdition(edition())
        compare(books.downloads, 0)
        compare(books.deletions, 0)
        compare(item.readError, "LibGen is needed to download this edition.")
        const gen = item._beginReadIntent()
        item._targetReadCandidate(item._candidate("books", edition().md5, "EPUB", "", edition()), gen)
        compare(books.downloads, 0)
        compare(books.deletions, 0)
        verify(!item.pendingReadActive)
        enable(false)
        item.loadEditions()
        compare(searches, 0)
        compare(item.edLoading, false)
    }
    function test_toggle_retires_only_libgen_and_reenable_queries_once() {
        enable(true)
        const item = page(extensions)
        compare(searches, 1)
        compare(audioSearches, 1)
        item.startAudiobookLookup()
        compare(audioSearches, 1)
        compare(torrents.searches, 1)
        compare(item.edLoading, true)
        enable(false)
        compare(item.edLoading, false)
        compare(item.editions.length, 0)
        callbacks[0]([edition()])
        compare(item.editions.length, 0)
        audioCallbacks[0]({ rows: [{ slug: "fixture" }] })
        compare(item.abRows.length, 1)
        compare(item.abLoading, false)
        torrents.resultsReady([{ infoHash: "fixture-torrent", title: "Fixture", format: "EPUB" }])
        compare(item.torrents.length, 1)
        enable(true)
        compare(searches, 2)
        compare(audioSearches, 1)
        compare(torrents.searches, 1)
        extensions.setRows([{ id: "colosseum.well.indexers", enabled: true },
                            { id: "other", enabled: true }])
        compare(searches, 2)
        callbacks[1]([edition()])
        compare(item.editions.length, 1)
        compare(item.edLoading, false)
        extensions.setRows([])
        compare(item.editions.length, 0)
        compare(searches, 2)
        compare(books.deletions, 0)
    }
    function test_enabled_acquisition_and_disabled_local_read() {
        enable(true)
        const item = page(extensions)
        callbacks[0]([edition()])
        item.downloadEdition(edition())
        compare(books.downloads, 1)
        books.state = "done"
        item.refreshLocal()
        enable(false)
        compare(item.localPath, "/fixture/book.epub")
        item.readBook()
        compare(reads.count, 1)
        compare(reads.signalArguments[0][0], "/fixture/book.epub")
        compare(books.downloads, 1)
        compare(books.deletions, 0)
    }
    function test_sources_row_cancels_opens_and_deletes() {
        enable(true)
        books.state = "downloading"
        const item = page(extensions)
        item.showSources("book")
        callbacks[0]([edition()])
        const row = findChild(item, "biblioEdition_" + edition().md5)
        verify(row)
        const cancel = findChild(row, "sourceCancel_0")
        verify(cancel && cancel.shown, "cancel shown while downloading: " + row.dlState)
        verify(!findChild(row, "sourceDelete_0").shown)
        cancel.clicked()
        compare(books.cancels, 1)
        tryVerify(() => !cancel.shown)

        books.state = "done"
        books.finished(edition().md5, "/fixture/book.epub")
        const remove = findChild(row, "sourceDelete_0")
        tryVerify(() => remove.shown && !cancel.shown)
        item.activateEditionRow(edition())
        compare(reads.count, 1)
        compare(reads.signalArguments[0][0], "/fixture/book.epub")

        remove.clicked()
        compare(books.deletions, 0)                 // first tap only asks
        remove.clicked()
        compare(books.deletions, 1)
        tryVerify(() => !remove.shown)
        compare(item.localPath, "")
    }
    function test_disabling_keeps_existing_foreground_job() {
        enable(true)
        const item = page(extensions)
        callbacks[0]([edition()])
        books.state = "downloading"
        item.readBook()
        compare(item.pendingReadTransport, "books")
        enable(false)
        compare(item.pendingReadTransport, "books")
        books.state = "done"
        books.finished(edition().md5, "/fixture/book.epub")
        compare(reads.count, 1)
        compare(books.downloads, 0)
        compare(books.deletions, 0)
    }
    function test_disable_settles_pending_lookup_without_retiring_other_searches() {
        enable(true)
        const item = page(extensions)
        torrents.searchFinished()
        item.readBook()
        compare(item.pendingReadTransport, "lookup")
        enable(false)
        verify(!item.pendingReadActive)
        compare(item.abLoading, true)
        compare(audioSearches, 1)
        compare(torrents.searches, 1)
    }
    function test_disabled_cold_open_finds_local_copy_before_other_callbacks() {
        enable(false)
        books.state = "done"
        const item = page(extensions)
        compare(item.abLoading, true)
        compare(item.torLoading, true)
        compare(item.localPath, "/fixture/book.epub")
        item.readBook()
        compare(reads.count, 1)
        compare(reads.signalArguments[0][0], "/fixture/book.epub")
        compare(books.downloads, 0)
        compare(searches, 0)
    }
    function test_enabled_initial_book_property_queries_once() {
        enable(true)
        const item = createTemporaryObject(pageComponent, suite, {
            extensionsRef: extensions, booksRef: books, bookTorrentsRef: torrents,
            collectionRef: null, progressRef: null,
            book: { title: "Offline fixture", author: "Author" }
        })
        verify(item !== null)
        compare(searches, 1)
    }
    function test_bound_route_searches_for_the_current_book() {
        enable(true)
        const item = createTemporaryObject(pageComponent, suite, {
            extensionsRef: extensions, booksRef: books, bookTorrentsRef: torrents,
            collectionRef: null, progressRef: null
        })
        verify(item !== null)

        routedBook = {title: "A Court of Thorns and Roses", author: "Sarah J. Maas"}
        item.book = Qt.binding(() => suite.routedBook)
        compare(lastLibgenQuery, ["A Court of Thorns and Roses", "Sarah J. Maas"])
        compare(torrents.lastQuery, ["A Court of Thorns and Roses", "Sarah J. Maas"])

        routedBook = {title: "Harry Potter and the Chamber of Secrets", author: "J.K. Rowling"}
        compare(lastLibgenQuery, ["Harry Potter and the Chamber of Secrets", "J.K. Rowling"])
        compare(torrents.lastQuery, ["Harry Potter and the Chamber of Secrets", "J.K. Rowling"])
        compare(searches, 2)
        compare(torrents.searches, 2)
    }
    function test_explicit_failure_surfaces_reason_for_current_title() {
        enable(true)
        const item = page(extensions)
        callbacks[0]([edition()])
        item.downloadEdition(edition())
        books.failed(edition().md5, "HTTP status 503")
        verify(item.readError.indexOf("HTTP status 503") >= 0)
    }
    function test_queued_notification_uses_canonical_status() {
        enable(true)
        const item = page(extensions)
        callbacks[0]([edition()])
        books.state = "queued"
        item.readBook()
        books.resolving(edition().md5)
        compare(item.pendingReadState, "queued")
        const row = findChild(item, "biblioEdition_" + edition().md5)
        verify(row !== null)
        compare(row.dlState, "queued")
        books.state = "none"
        books.resolving(edition().md5)
        compare(row.dlState, "resolving")
        compare(item.pendingReadState, "resolving")
    }
    function test_unrelated_and_previous_title_failure_do_not_contaminate_error() {
        enable(true)
        const item = page(extensions)
        callbacks[0]([edition()])
        item.downloadEdition(edition())
        item.readError = "Keep current message"
        books.failed("bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb", "Unrelated failure")
        compare(item.readError, "Keep current message")
        item.book = { title: "New title", author: "Author" }
        item.editions = [edition()]
        item.readError = "New title message"
        books.failed(edition().md5, "Previous title failure")
        compare(item.readError, "New title message")
    }
    function test_explicit_failure_does_not_disturb_another_pending_read() {
        enable(true)
        const item = page(extensions)
        callbacks[0]([edition()])
        item.downloadEdition(edition())
        const other = { md5: "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb", format: "epub" }
        const gen = item._beginReadIntent()
        item._targetReadCandidate(item._candidate("books", other.md5, "EPUB", "", other), gen)
        item.readError = "Foreground message"
        const state = item.pendingReadState
        books.failed(edition().md5, "Explicit job failure")
        compare(item.readError, "Foreground message")
        compare(item.pendingReadAcquisitionId, other.md5)
        compare(item.pendingReadState, state)
        verify(item.pendingReadActive)
    }
    function test_removed_row_failure_is_not_presented() {
        enable(true)
        const item = page(extensions)
        callbacks[0]([edition()])
        item.downloadEdition(edition())
        item.editions = []
        books.failed(edition().md5, "Retired row failure")
        compare(item.readError, "")
    }
    function test_newer_action_retires_explicit_failure_intent_data() {
        return [ { tag: "done edition", action: "done" },
                 { tag: "active edition", action: "active" },
                 { tag: "disabled edition", action: "disabled" },
                 { tag: "external row without link", action: "external" },
                 { tag: "torrent", action: "torrent" },
                 { tag: "local Read", action: "read" } ]
    }
    function test_newer_action_retires_explicit_failure_intent(data) {
        enable(true)
        const item = page(extensions)
        const newer = { md5: "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb", format: "epub" }
        callbacks[0]([edition(), newer])
        item.downloadEdition(edition())
        item.readError = "Previous message"
        if (data.action === "done" || data.action === "active") {
            books.state = data.action === "done" ? "done" : "downloading"
            item.downloadEdition(newer)
        } else if (data.action === "disabled") {
            enable(false)
            item.editions = [edition(), newer]
            item.downloadEdition(newer)
        } else if (data.action === "external") {
            item.downloadEdition({ source: "external" })
        } else if (data.action === "torrent") {
            item.downloadTorrent({ infoHash: "fixture-torrent" })
        } else {
            books.state = "done"
            item.readBook()
            compare(reads.count, 1)
        }
        const currentError = item.readError
        books.failed(edition().md5, "Obsolete A failure")
        compare(item.readError, currentError)
    }
    function test_old_book_callback_cannot_replace_new_book() {
        enable(true)
        const item = page(extensions)
        item.book = { title: "Second fixture", author: "Author" }
        compare(searches, 2)
        callbacks[0]([edition()])
        compare(item.editions.length, 0)
        callbacks[1]([edition()])
        compare(item.editions.length, 1)
    }
}
