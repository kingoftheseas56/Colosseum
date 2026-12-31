import QtQuick
import QtQuick.Window
import QtTest
import "../../qml/reader2/Reader2Logic.js" as Logic

TestCase {
    id: tc
    name: "ReaderAudiobookBar"
    when: windowShown
    Window { id: win; width: 1280; height: 720; visible: true }
    property var shell
    property var chrome
    property var stub
    property alias bridge: fakeBridge
    property var progress: ({get: function(kind, key) { return {resume: {fileIndex: 0}} }, record: function(entry) {} })
    property alias controller: controller
    property alias plutoBackend: plutoBackend
    QtObject {
        id: plutoBackend
        signal opened(var chapters, string title, string author, string error)
        function open(path) {
            opened([{href:"chapter.xhtml", length:200, label:"Unity"}], "The Way of Kings", "", "")
        }
    }
    QtObject {
        id: controller
        property bool available: true
        property bool buffering: false
        property string error: ""
        property int scanned: 0
        property int buffered: 0
        property int returns: 0
        property string followState: "following"
        property var preview: ({})
        signal holdForSeek()
        signal readyAt(int ms)
        signal clearRequested()
        signal paintRequested(var cue)
        signal navigationRequested(var location)
        signal audioSeekRequested(int chapter, int timeMs, bool play)
        function returnToNarration() { ++returns }
        function stop() {}
        function commitLocation(book, location) {
            if (location.canonicalStart === 15) audioSeekRequested(1, 12340, true)
        }
        // The real controller echoes a time commit synchronously. This must
        // never make the shell issue a second commit for the same seek.
        function commitTime(book, file, time) { audioSeekRequested(file, time, false) }

    }
    QtObject {
        id: fakeBridge
        function bookmarksGet(id) { return [] }
        function annotationsGet(id) { return [] }
        function settingsGet() { return {} }
        property var places: null
        function progressGet(id) { return places ? places(id) : {reader4: {preferences: JSON.stringify({theme:"glossy"})}} }
        function settingsSaveForGeneration(all, generation) {}
        function progressSaveForGeneration(id, entry, generation) {}
        function bookKey(path) { return path }
        property bool personalStateSealed: false
        property int personalStateGeneration: 0
        signal personalStateAboutToChange()
        signal personalStateChanged()
        signal dictResult(var result)
    }
    property var audiobooks: ({ isDownloaded: function(k) { return true }, localFiles: function(k) { return ["speech.m4b"] }, downloadedAudiobooks: function() { return [] } })
    Component {
        id: sessionComponent
        QtObject {
            property bool ready: true
            property bool fileReady: true
            property bool waiting: false
            property string loadError: ""
            property string activePairKey: "test-recording"
            property var book: ({ title: "The Way of Kings" })
            property var chapterModel: [{label:"One"}, {label:"Unity"}, {label:"Three"}]
            property int currentIndex: 1
            property int chapterIndex: currentIndex
            property real position: 928
            property real duration: 3000
            property real chapterPosition: 328
            property real chapterDuration: 1200
            property bool paused: true
            property real speed: 1
            property real volume: 60
            property bool mute: false
            property bool canGoBack: true
            property int sleepMinutesLeft: 0
            property int sleepMinutes: 0
            property real bookFraction: 0.3
            property var jumpHistory: []
            property var calls: []
            function log(n, a) { calls = calls.concat([[n,a]]) }
            function markJumpOrigin() { log("mark"); jumpHistory = jumpHistory.concat([{fileIndex:currentIndex, position:position}]) }
            function seekInChapter(f) { log("seek", f) }
            function goToChapter(i) { log("chapter", i); currentIndex = i }
            function goToChapterKeepState(i) { log("follow", i); currentIndex = i }
            function cycleSpeed() { log("speed"); speed = speed === 1 ? 1.25 : 1 }
            property bool syncPositionReady: false
            function play() { paused = false }
            function stop() { log("stop"); paused = true }
            function seekTo(seconds) { log("word", seconds) }
            function togglePlay() { paused = !paused }
            function skipBook(s) { log("skip", s) }
            function backToPrevious() {}
            function openFor(key) { log("open"); activePairKey = key; ready = true }
            function names() { return calls.map(function(c) { return c[0] }) }
        }
    }
    // The generic QuickTest runner has no native Reader2Bridge or WebEngine startup.
    // Load the production shell unchanged except dependency injection at those boundaries;
    // all chrome, panel, and shell audio handlers below are the real production code.
    function init() {
        win.requestActivate()
        stub = sessionComponent.createObject(tc)
        var xhr = new XMLHttpRequest()
        xhr.open("GET", Qt.resolvedUrl("../../qml/reader2/ReaderShell.qml"), false)
        xhr.send()
        var source = xhr.responseText.replace(/Reader2Bridge/g, "tc.bridge")
            .replace(/\bProgress\b/g, "tc.progress")
            .replace(/\bReadAlong\b/g, "tc.controller")
            .replace(/\bAudiobooks\b/g, "tc.audiobooks")
            .replace(/\bPlutoReadAlong\b/g, "tc.plutoBackend")
            .replace("sourceComponent: PlutoSurface {", `sourceComponent: Item {
                property var prefs; property int pixels; property bool paused; property bool detached
                property var pages: []
                property string href: ""
                property bool resting: false
                signal relocated(int offset, int page, int count, string cause)
                signal layoutFailed()
                signal chapterStep(int direction)
                signal seek(var location)
                signal wake()
                signal toggle()
                signal detach()
                function reset() { pages = [] }
                function openChapter(path, offset, cause) {
                    href = path
                    pages = [[]]
                    relocated(offset, 0, 1, cause)
                }
                function paint() {}
                function step() {}
            `)
        shell = Qt.createQmlObject(source, win.contentItem, Qt.resolvedUrl("../../qml/reader2/TestReaderShell.qml"))
        verify(shell !== null)
        shell.width = 1280; shell.height = 720
        shell.audioSession = stub
        shell.audioPairing = { pairKey: "test-work", recordingKey: "test-recording" }
        shell.audioEntry = { title: "The Way of Kings", fileCount: 3 }
        shell.bookTitle = "The Way of Kings"; shell.bookAuthor = "Brandon Sanderson"
        chrome = findChild(shell, "readerChrome")
        // Before Task 3 there is no named chrome seam; identify it by its public API.
        if (!chrome) for (var i = 0; i < shell.children.length; i++)
            if (shell.children[i].audioAttached !== undefined) { chrome = shell.children[i]; break }
        verify(chrome !== null && chrome !== undefined)
        chrome.wake()
        wait(200)
    }
    function cleanup() { if (shell) shell.destroy(); if (stub) stub.destroy(); shell = null; chrome = null; stub = null; wait(0) }
    function named(n) { return findChild(shell, n) }
    function tap(item, x, y) {
        const points = touchEvent(item)
        points.press(0, item, x, y).commit()
        points.release(0, item, x, y).commit()
    }
    function test_rememberedStreamWaitsForReadAlong() {
        stub.ready = false
        stub.activePairKey = ""
        shell.audiobookDownloads = Object.assign({}, tc.audiobooks, {isDownloaded: () => false})
        shell.audiobookStreams = savedStreams
        shell.bookPath = "one.epub"
        wait(80)
        verify(shell.audioAttached && shell.canReadAndListen, "the paired recording remains selectable")
        compare(stub.names(), [], "ordinary reading must not reopen the torrent")
        shell.openBook("one.epub", "test-recording")
        tryCompare(stub, "ready", true)
        compare(stub.names(), ["open"])
        verify(shell.audioSessionLive)
    }
    QtObject {
        id: savedStreams
        signal changed()
        function has(key) { return key === "test-recording" }
        function recordingsForWork() { return [] }
        function entry() { return {} }
    }
    // Reading and Read Along are two windows of one book, and each asks for the other.
    function test_switchesWindow() {
        const asked = []
        shell.switchReaderWindow = key => asked.push(key)
        shell.openBook("one.epub")
        shell.toggleReadAndListen()
        shell.openBook("one.epub", "test-recording")
        shell.toggleReadAndListen()
        compare(asked, ["test-recording", ""])
    }
    function test_returnToNarration_data() {
        return [
            { tag: "desktop", touchInput: false, height: 34 },
            { tag: "touch", touchInput: true, height: 44 }
        ]
    }
    function test_returnToNarration(data) {
        chrome.touchInput = data.touchInput
        shell.openBook("legacy.epub", "test-recording")
        shell.readAlongFollowState = "detached"
        verify(stub.paused)
        const before = controller.returns
        const chip = named("readAlongReturnToNarration")
        tryCompare(chip, "visible", true)
        compare(chip.height, data.height)
        if (data.touchInput)
            tap(chip, chip.width / 2, 4)
        else
            mouseClick(chip)
        tryCompare(controller, "returns", before + 1)
        verify(!stub.paused)
        verify(shell.pendingReadAlongJump)
        verify(!shell.readAlongFollowDetached)
    }
    // Ordinary reading is Reader 4 and nothing else. When it is not installed, or cannot open the
    // file, the book says so; it does not open in some other reader.
    function test_readAlongRestoresDetachedPage() {
        fakeBridge.places = () => ({ readAlongPosition: {href:"chapter.xhtml", offset:27, detached:true} })
        try {
            shell.openBook("legacy.epub", "test-recording")
            verify(shell.readAlongFollowDetached)
            compare(shell.pendingSave.readAlongPosition.offset, 27)
        } finally {
            fakeBridge.places = null
        }
    }
    function test_lostNarrationStaysInPlayer() {
        shell.openBook("legacy.epub", "test-recording")
        shell.syncFile = "speech.m4b"
        stub.paused = false
        shell.audioPairing = { detached: true }
        verify(shell.readAlongAvailable)
        verify(shell.openErrorShown)
        verify(!shell.nativeReaderActive)
        verify(stub.paused)
    }
    function test_ordinaryReadingNeedsReader4() {
        shell.openBook("one.epub")
        verify(!shell.nativeReaderActive)
        verify(shell.openErrorShown)
        verify(/missing its reader|file looks damaged/.test(shell.openErrorText), shell.openErrorText)
        shell.openBook("one.epub", "test-recording")
        verify(!shell.openErrorShown)
    }
    // The place is found under the book's own key, or the raw path older records used.
    function test_placeCarriesOver() {
        fakeBridge.places = id => id === "old.epub" ? { locator: { fraction: 0.4 } } : {}
        shell.bookPath = "elsewhere.epub"
        compare(shell.savedProgress("old.epub").locator.fraction, 0.4)
        compare(Object.keys(shell.savedProgress("new.epub")).length, 0)
        fakeBridge.places = null
    }
    function test_placeFollowsTheEdition() {
        const last = (path, title) => ({ resume: { path: path, book: { editionId: "hash", title: title } }, updatedAt: 5 })
        const read = {}
        const old = tc.progress
        tc.progress = { get: (kind, id) => read[id] || {} }
        shell.bookStreams = { owns: (id, path) => path.startsWith("cache/" + id) }
        shell.bookMeta = { editionId: "hash", editionTransport: "torrent", title: "Dune" }
        const found = path => Object.keys(shell.otherCopyProgress(path)).length > 0
        verify(!found("cache/hash-dune.epub"))
        read["read-along:hash"] = last("downloads/dune.epub", "Dune")
        verify(found("cache/hash-dune.epub"))
        verify(!found("cache/hash-dune.pdf"))
        verify(!found("downloads/dune.epub"))      // it is that copy
        read["hash"] = Object.assign(last("cache/hash-messiah.epub", "Dune Messiah"), { updatedAt: 9 })
        verify(!found("cache/hash-dune.epub"))     // another title of the same torrent
        tc.progress = old
    }
    function test_separateContinueModes() {
        var ctx = Logic.progressSaveContext("legacy", "legacy.epub", {editionId:"edition", title:"Book"})
        ctx.readAlongKey = ""
        var ordinary = Logic.progressResume(ctx, {cfi:"saved-page"})
        compare(Logic.continueBookId(ctx), "edition")
        compare(ordinary.readingCfi, "saved-page")
        ctx.readAlongKey = "test-recording"
        var spoken = Logic.progressResume(ctx, {})
        compare(Logic.continueBookId(ctx), "read-along:edition")
        compare(spoken.book.editionId, "edition")
        shell.bookMeta = {resume:ordinary}
        shell.openBook("legacy.epub")
        verify(!shell.readAlongAvailable)
        shell.bookMeta = {resume:spoken}
        shell.openBook("legacy.epub")
        compare(shell.syncRecording, "test-recording")
        shell.bookMeta = {resume:{readAlongKey:"missing"}}
        shell.openBook("legacy.epub")
        verify(!shell.readAlongAvailable)
    }
    function test_narrationSeekCommitsOnce() {
        shell.openBook("legacy.epub", "test-recording")
        shell.followOn = true
        stub.calls = []
        shell.seekWord({canonicalStart: 15})
        compare(stub.names().join(","), "mark,word")
        compare(stub.calls[1][1], 12.34)
        stub.calls = []
        shell.commitScrub(.5)
        compare(stub.names().join(","), "mark,seek")
    }
    SignalSpy { id: fullscreenSpy; signalName: "fullscreenRequested" }
    function test_readAlongWindowButtons() {
        shell.openBook("legacy.epub", "test-recording")
        shell.syncFile = "speech.m4b"
        tryVerify(function() { return !named("narrationBuffer").visible })
        chrome.wake()
        let parked = 0, closed = 0
        shell.minimized.connect(function() { ++parked })
        shell.closed.connect(function() { ++closed })
        mouseClick(named("readAlongMinimize"))
        compare(parked,1)
        compare(closed,0)
        mouseClick(named("readAlongClose"))
        compare(closed,1)
    }
    function test_readAlongFullscreenButton() {
        shell.openBook("legacy.epub", "test-recording")
        shell.syncFile = "speech.m4b"   // synced: the loading cover is down, as in the live reader
        tryVerify(function() { return !named("narrationBuffer").visible })
        chrome.wake()
        verify(chrome.cinema)
        fullscreenSpy.target = shell
        fullscreenSpy.clear()
        var button = named("readAlongFullscreenButton")
        tryVerify(function() { return button.visible && button.enabled })
        mouseClick(button, button.width / 2, button.height / 2)
        compare(fullscreenSpy.count, 1)
    }
    function test_readAlongShowsStreamStatusOverTheOpenBook() {
        shell.openBook("legacy.epub", "test-recording")
        shell.syncFile = "speech.m4b"
        const buffer = named("narrationBuffer")
        tryVerify(() => !buffer.visible)
        stub.waiting = true
        compare(chrome.narrationStatus, "Buffering audio…")
        verify(chrome.awake && chrome.revealState.pinned)
        verify(!buffer.visible, "prose remains visible while audio buffers")
        stub.waiting = false
        compare(chrome.narrationStatus, "")
        stub.loadError = "Lost the stream"
        verify(buffer.visible)
        compare(buffer.error, "Lost the stream")
        compare(named("skipNarrationBuffer").text, "Go back")
    }
    // An open pop-up keeps the bar it belongs to on screen past the idle timeout.
    function test_readAlongPopupPinsBar() {
        shell.openBook("legacy.epub", "test-recording")
        shell.syncFile = "speech.m4b"
        tryVerify(function() { return !named("narrationBuffer").visible })
        chrome.wake()
        var motion = named("readAlongMotionButton")
        tryVerify(function() { return motion.visible && motion.enabled })
        mouseClick(motion, motion.width / 2, motion.height / 2)
        var settings = named("readerNarrationSettings")
        tryCompare(settings, "opened", true)
        var s = chrome.revealState
        chrome.revealState = { shown: true, lastActive: 0, pinned: s.pinned, frozen: false }
        chrome.tick()
        verify(chrome.awake, "the bar must stay while its pop-up is open")
        settings.close()
        tryCompare(settings, "visible", false)
        s = chrome.revealState
        chrome.revealState = { shown: true, lastActive: 0, pinned: s.pinned, frozen: false }
        chrome.tick()
        verify(!chrome.awake, "the bar idles away once the pop-up is closed")
    }

    function test_readAlongInheritsPaper() {
        shell.openBook("legacy.epub", "test-recording")
        const legacy = {readAlong: {paper:"black", typeface:"Literata", size:26}}
        const store = Logic.appearanceStore({reader2:{defaults:legacy, books:{}}})
        shell.appearanceStore = store
        shell.appearance = shell.bookAppearance(store, {})
        const paper = Logic.appearanceToPaper(shell.appearance, true, true, 390)
        compare(paper.stock, "glossy")
        verify(!paper.isDark)
        compare(chrome.narrationPage.typeface, "Literata")
        compare(chrome.narrationPage.size, 26)
        compare(Logic.withBookPaper(legacy, {}, {}).readAlong.paper, "parchment")
        compare(Logic.withBookPaper(legacy, {preferences:"bad"}, {theme:"washi"}).readAlong.paper, "washi")
        shell.applyReadAlongPatch("paper", "black")
        const reopened = shell.bookAppearance(shell.appearanceStore, {})
        compare(reopened.readAlong.paper, "obsidian")
        compare(Logic.withBookPaper({readAlong:{paper:"white"}}, {}, {}).readAlong.paper, "glossy")
        compare(Logic.withBookPaper({readAlong:{paper:"black",paperChosen:true}}, {}, {}).readAlong.paper, "obsidian")
        verify(Logic.appearanceToPaper(reopened, true, true, 390).isDark)
    }
    function test_portraitSingleRow() {
        shell.width = 360
        shell.openBook("legacy.epub", "test-recording")
        shell.syncFile = "speech.m4b"
        tryVerify(function() { return !named("narrationBuffer").visible })
        chrome.wake()
        const hud = named("readAlongHud")
        hud.singleRow = true
        const dock = named("readerNarrationSettings").dock
        function checkRow(expectedHeight = 54) {
            tryCompare(dock, "height", expectedHeight)
            compare(dock.y + dock.height, chrome.height)
            verify(!chrome.touchStyleOpen)
        }
        for (const width of [320, 360, 390, 720]) {
            shell.width = width
            shell.height = 960
            checkRow()
            const tools = named("readAlongTools")
            tap(tools, tools.width / 2, tools.height / 2)
            verify(!named("readAlongPlay").visible)
            checkRow(width === 320 ? 98 : 54)
            const settings = ["Speed", "FontButton", "PaperToggle", "MotionButton", "Minimize", "Close"]
                .map(control => named("readAlong" + control))
            tryVerify(() => {
                const regions = settings.map(control => {
                    const point = control.mapToItem(hud, 0, 0)
                    return Qt.rect(point.x, point.y, control.width, control.height)
                })
                const back = named("readAlongBack")
                const left = back.mapToItem(hud, back.width, 0).x
                const right = tools.mapToItem(hud, 0, 0).x
                return new Set(regions.map(region => region.y)).size === (width === 320 ? 2 : 1)
                    && regions.every((region, i) => settings[i].visible
                        && region.width >= 44 && region.height >= 44 && region.x >= left
                        && region.x + region.width <= right && region.y >= 0 && region.y + region.height <= hud.height
                        && regions.slice(i + 1).every(other => region.x + region.width <= other.x
                            || other.x + other.width <= region.x || region.y + region.height <= other.y
                            || other.y + other.height <= region.y))
            })
            for (const control of ["FontButton", "PaperToggle", "MotionButton"]) {
                mouseClick(named("readAlong" + control))
                verify(named("readAlongNextOption").visible)
                const key = control === "FontButton" ? "typeface" : control === "PaperToggle" ? "paper" : "motion"
                const before = chrome.narrationPage[key]
                mouseClick(named("readAlongNextOption"))
                verify(chrome.narrationPage[key] !== before)
                checkRow()
                mouseClick(named("readAlongBack"))
            }
            mouseClick(named("readAlongTools"))
            verify(named("readAlongPlay").visible)
            mouseClick(named("readAlongTime"))
            verify(named("readAlongSeek").visible && !named("readAlongPlay").visible)
            checkRow()
            chrome.closeAnyPanel()
            verify(named("readAlongPlay").visible)
        }
        chrome.showSeekNotice("No timing for this word yet")
        checkRow()
        hud.singleRow = false
        verify(!hud.inlineActive)
    }
    function test_readAlongCompactLeather() {
        shell.width = 360
        shell.openBook("legacy.epub", "test-recording")
        shell.syncFile = "speech.m4b"
        tryVerify(function() { return !named("narrationBuffer").visible })
        chrome.wake()
        const hud = named("readAlongHud")
        const tools = named("readAlongTools")
        const font = named("readAlongFontButton")
        const time = named("readAlongTime")
        const minus = named("readAlongBack15")
        const plus = named("readAlongForward15")
        tryCompare(named("readAlongLeather"), "status", Image.Ready)
        verify(tools.visible && !font.visible)
        verify(time.mapToItem(hud, time.width, 0).x <= tools.mapToItem(hud, 0, 0).x)
        compare(minus.caption, "−15s")
        compare(plus.caption, "+15s")
        stub.calls = []
        mouseClick(minus)
        mouseClick(plus)
        compare(stub.calls[0][1], -15)
        compare(stub.calls[1][1], 15)
        mouseClick(tools)
        verify(font.visible && named("readAlongPlay").visible)
        mouseClick(time)
        verify(!font.visible && named("readAlongSeek").visible)
        compare(hud.mapToItem(chrome, 0, hud.height).y, chrome.height)
    }
    function test_readAlongLeatherControls() {
        shell.openBook("legacy.epub", "test-recording")
        shell.syncFile = "speech.m4b"
        tryVerify(function() { return !named("narrationBuffer").visible })
        chrome.wake()
        verify(chrome.cinema)
        var settings = named("readerNarrationSettings")
        compare(settings.dock.y + settings.dock.height, chrome.height)
        tryCompare(named("readAlongLeather"), "status", Image.Ready)
        var timeButton = named("readAlongTime")
        var seek = named("readAlongSeek")
        verify(!seek.visible)
        mouseClick(timeButton, timeButton.width/2, timeButton.height/2)
        tryCompare(seek, "visible", true)
        mouseClick(timeButton, timeButton.width/2, timeButton.height/2)
        tryCompare(seek, "visible", false)
        var paper = named("readAlongPaperToggle")
        tryVerify(function() { return paper.visible && paper.enabled })
        mouseClick(paper, paper.width / 2, paper.height / 2)
        tryCompare(settings, "opened", true)
        verify(settings.y + settings.height <= settings.dock.y)
        compare(settings.section, "paper")
        compare(Logic.readAlongPapers.length, 13)
        compare(Logic.readAlongPaperNames.length, 13)
        verify(!findChild(settings.contentItem, "readAlongPaper_black"))
        verify(!findChild(settings.contentItem, "readAlongPaper_white"))
        for (var name of Logic.readAlongPapers) {
            var stock = findChild(settings.contentItem, "readAlongPaper_" + name)
            verify(stock.visible)
            mouseClick(stock, stock.width / 2, stock.height / 2)
            compare(chrome.narrationPage.paper, name)
        }
        settings.close()
        tryCompare(settings, "opened", false)
        // Font: its own small pop-up with typefaces and size only.
        var font = named("readAlongFontButton")
        mouseClick(font, font.width / 2, font.height / 2)
        tryCompare(settings, "opened", true)
        compare(settings.section, "font")
        verify(settings.width <= 352)
        verify(findChild(settings.contentItem, "readAlongFont_Literata").visible)
        verify(!findChild(settings.contentItem, "readAlongStyle_Ink").visible)
        verify(!findChild(settings.contentItem, "readAlongPaper_glossy").visible)
        // Spoken word: switches the same small pop-up to the seven animations.
        var motion = named("readAlongMotionButton")
        mouseClick(motion, motion.width / 2, motion.height / 2)
        tryCompare(settings, "section", "motion")
        tryCompare(settings, "opened", true)
        verify(settings.width <= 220)
        verify(!findChild(settings.contentItem, "readAlongFont_Literata").visible)
        var fontRight = font.mapToItem(chrome, font.width, 0).x
        var motionRight = motion.mapToItem(chrome, motion.width, 0).x
        compare(Math.round(settings.x + settings.width), Math.round(Math.min(chrome.width - 8, motionRight)))
        verify(fontRight < motionRight)
        for (var effect of ["Ink", "Breathe", "Ripple", "Typewriter", "Underline", "Focus", "Magnetic"]) {
            var option = findChild(settings.contentItem, "readAlongStyle_" + effect)
            verify(option.visible && option.y + option.height <= settings.contentItem.height + 1, effect)
            compare(option.glyph, effect)
            mouseClick(option, option.width / 2, option.height / 2)
            compare(chrome.narrationPage.motion, effect)
        }
        // The same button again closes it.
        mouseClick(motion, motion.width / 2, motion.height / 2)
        tryCompare(settings, "visible", false)
    }
    function test_desktopReadAlong() {
        shell.openBook("legacy.epub", "test-recording")
        chrome.wake()
        verify(chrome.cinema)
        var rail = named("readAlongSeek")
        verify(!!rail)
        compare(rail.dur, stub.chapterDuration)
        var settings = named("readerNarrationSettings")
        settings.open()
        tryCompare(settings, "opened", true)
        for (var effect of ["Breathe", "Ripple", "Typewriter", "Underline", "Focus", "Magnetic", "Ink"]) {
            var option = findChild(settings.contentItem, "readAlongStyle_" + effect)
            verify(option.visible && option.enabled)
            mouseClick(option, option.width / 2, option.height / 2)
            compare(chrome.narrationPage.motion, effect)
            tryCompare(option.Accessible, "checked", true)
        }
        var glossy = findChild(settings.contentItem, "readAlongPaper_glossy")
        mouseClick(glossy, glossy.width/2, glossy.height/2)
        compare(chrome.narrationPage.paper, "glossy")
        var plus = findChild(settings.contentItem, "A+")
        mouseClick(plus, plus.width/2, plus.height/2)
        compare(chrome.narrationPage.size, 26)
        settings.close()
        shell.followOn = true
        shell.readAlongFollowState = "detached"
        shell.seekWord({canonicalStart: 3})
        verify(chrome.seekNotice.length > 0)
        verify(shell.readAlongFollowDetached)
        verify(!stub.names().includes("word"))
        var before = controller.returns
        shell.seekWord({canonicalStart: 15})
        compare(controller.returns, before + 1)
        compare(stub.calls[stub.calls.length - 1][1], 12.34)
        compare(chrome.seekNotice, "")
        verify(!stub.paused)
        shell.goBack()
        verify(stub.paused)
        compare(stub.names().filter(n => n === "stop").length, 1)
    }
    function test_exitPreservesOtherRecording() {
        shell.openBook("legacy.epub", "test-recording")
        stub.activePairKey = "other"
        shell.goBack()
        verify(!stub.names().includes("stop"))
    }
}
