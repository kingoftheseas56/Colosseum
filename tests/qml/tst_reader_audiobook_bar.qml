import QtQuick
import QtQuick.Window
import QtCore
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
    property var progress: ({get: function(kind, key) { return {resume: {fileIndex: 0}} }})
    property alias controller: controller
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
        function hasSavedTiming(path, file) { return path === "legacy.epub" && file === "speech.m4b" }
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
        function progressGet(id) { return {reader4: {preferences: JSON.stringify({theme:"glossy"})}} }
        function settingsSaveForGeneration(all, generation) {}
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
            function openFor() { log("open") }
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
            .replace("ReaderPaper {", 'Item { signal paperEvent(string name, var p); property bool running; property bool glueUp: false; property bool readerDebug; property bool covered; property bool automationFocused: false; function setAppearance(a) {} function setReadAlongStyle(s) {} function focusPaper() {} function clearReadAlong() {} function clearSearch() {} function scrub() {} Rectangle { anchors.fill: parent; color: "#eee5d4" } Text { anchors.centerIn: parent; width: 620; text: "12  Unity\\n\\nThe storm had passed in the night, leaving the stone washed clean and the air cold enough to sting. From the terrace, the distant hills almost looked blue beneath the thinning clouds.\\n\\nHe stood for a time without speaking. Below him, the city stirred awake: the muted clang of metal, hurried footsteps, the first voices rising from the market. The world moved forward whether he understood it or not."; wrapMode: Text.WordWrap; font.family: "Georgia"; font.pixelSize: 22; lineHeight: 1.5; color: "#29231c" }')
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
    function panel() { chrome.openPanelTo("audio", "contents"); wait(350) }
    function test_highlightPresets() {
        shell.width = 390
        shell.openBook("ordinary.epub")
        // Exercise the legacy settings independently of the desktop dock.
        chrome.ordinaryEpub = false
        wait(1)
        chrome.wake()
        var button = named("abReaderSettings")
        tryVerify(function() { return button.visible && button.enabled })
        mouseClick(button, button.width / 2, button.height / 2)
        var settings = named("readerNarrationSettings")
        tryCompare(settings, "opened", true)
        for (var effect of ["spotlight", "underline", "flow", "highlight", "enlarge"]) {
            var option = findChild(settings.contentItem, "readAlong_" + effect)
            verify(option.visible && option.enabled)
            mouseClick(option, option.width / 2, option.height / 2)
            compare(chrome.readAlongEffect, effect)
            compare(chrome.readAlongMode, ["underline", "enlarge"].includes(effect) ? "word" : "sentenceWord")
        }
        settings.close()
    }
    function test_legacyContinueAndStyleBeforeSync() {
        shell.openBook("ordinary.epub")
        verify(!shell.readAlongAvailable)
        chrome.wake()
        tryVerify(function() { return !named("abReaderSettings") })
        shell.primaryAudiobookAction()
        tryVerify(function() { return chrome.panelOpen })
        chrome.closePanel()
        shell.openBook("legacy.epub")
        compare(shell.syncRecording, "test-recording")
        shell.audioPairing = Object.assign({}, shell.audioPairing, {resumeNarration: ""})
        shell.openBook("legacy.epub")
        verify(!shell.readAlongAvailable)
    }
    function test_narrationResumeAndReturn() {
        var saved = { "one.epub": shell.audioPairing }
        var reader = shell
        shell.audioPairingStore = {
            revision: 0,
            getPairing: function(id) { return saved[id] || {} },
            savePairing: function(id, record) { saved[id] = record; ++reader.audioPairingRev }
        }
        shell.audioPairing = Qt.binding(function() {
            return reader.lookupPairing(reader.bookId, reader.audioPairingRev)
        })
        shell.openBook("one.epub")
        verify(!shell.readAlongAvailable)
        panel()
        var action = named("readerReadAndListen")
        verify(action.visible)
        action.picked()
        verify(shell.readAlongAvailable)
        verify(!chrome.panelOpen)
        shell.rememberNarration(true)
        compare(saved["one.epub"].resumeNarration, "test-recording")
        shell.bookMeta = {resume: {path: "one.epub", readOnly: true}}
        shell.openBook("one.epub")
        verify(!shell.readAlongAvailable)
        shell.bookMeta = ({})
        shell.openBook("two.epub")
        verify(!shell.readAlongAvailable)
        shell.openBook("one.epub")
        compare(shell.syncRecording, "test-recording")
        shell.readAlongFollowState = "detached"
        verify(stub.paused)
        var before = controller.returns
        shell.returnToNarration()
        compare(controller.returns, before + 1)
        verify(!stub.paused)
        verify(shell.pendingReadAlongJump)
        verify(!shell.readAlongFollowDetached)
        shell.toggleReadAndListen()
        verify(stub.paused)
        shell.openBook("one.epub")
        verify(!shell.readAlongAvailable)
    }
    function pairedReader(path) {
        const reader = shell
        const saved = { [path]: { pairKey: "test-work", recordingKey: "test-recording" } }
        audiobooks.localAudiobook = () => ""
        reader.audioPairingStore = {
            revision: 0, getPairing: id => saved[id] || {},
            savePairing: (id, record) => { saved[id] = record; ++reader.audioPairingRev }
        }
        reader.audioPairing = Qt.binding(() => reader.lookupPairing(reader.bookId, reader.audioPairingRev))
        reader.openBook(path, "test-recording")
        compare(reader.syncRecording, "test-recording")
        reader.syncFile = "speech.m4b"
        const refused = []
        reader.anotherRecording = key => refused.push(key)
        return refused
    }
    function test_wrongRecordingGivesWay() {
        const refused = pairedReader("new.epub")
        controller.error = "Couldn’t read this EPUB."
        wait(1)
        compare(refused, [])                       // that is not the recording's fault
        controller.scanned = 180
        wait(1)
        compare(refused, ["test-recording"])
        controller.error = ""; controller.scanned = 0
    }
    function test_provenPairStays() {
        const refused = pairedReader("legacy.epub")      // its timing was kept
        controller.scanned = 180; controller.error = "No reliable match here."
        wait(1)
        compare(refused, [])
        controller.error = ""; controller.scanned = 0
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
        shell.openBook("legacy.epub")
        shell.followOn = true
        stub.calls = []
        shell.audioSkip(-25)
        compare(stub.names().join(","), "mark,word")
        compare(stub.calls[1][1], 903)
        stub.calls = []
        shell.seekWord({canonicalStart: 15})
        compare(stub.names().join(","), "mark,word")
        compare(stub.calls[1][1], 12.34)
        stub.calls = []
        shell.dispatchScrub("commit", .5)
        compare(stub.names().join(","), "mark,seek")
    }
    SignalSpy { id: fullscreenSpy; signalName: "fullscreenRequested" }
    function test_readAlongWindowButtons() {
        shell.openBook("legacy.epub")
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
        shell.openBook("legacy.epub")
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
    // An open pop-up keeps the bar it belongs to on screen past the idle timeout.
    function test_readAlongPopupPinsBar() {
        shell.openBook("legacy.epub")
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
        shell.openBook("legacy.epub")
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
        shell.openBook("legacy.epub")
        shell.syncFile = "speech.m4b"
        tryVerify(function() { return !named("narrationBuffer").visible })
        chrome.wake()
        const hud = named("readAlongHud")
        hud.singleRow = true
        const dock = named("readerNarrationSettings").dock
        function checkRow() {
            compare(dock.height, 54)
            compare(dock.y + dock.height, chrome.height)
            verify(!chrome.touchStyleOpen)
        }
        for (const width of [320, 390, 720]) {
            shell.width = width
            shell.height = 960
            checkRow()
            mouseClick(named("readAlongTools"))
            verify(!named("readAlongPlay").visible)
            const close = named("readAlongClose")
            verify(close.visible && named("readAlongMinimize").visible)
            tryVerify(()=>close.mapToItem(hud,close.width,0).x <= named("readAlongTools").mapToItem(hud,0,0).x)
            checkRow()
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
        shell.openBook("legacy.epub")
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
        shell.openBook("legacy.epub")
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
        shell.openBook("legacy.epub")
        chrome.wake()
        verify(chrome.cinema)
        var rail = named("readAlongSeek")
        verify(!!rail)
        compare(rail.dur, stub.chapterDuration)
        verify(!named("readerBottomRail").shown)
        var settings = named("readerNarrationSettings")
        settings.open()
        tryCompare(settings, "opened", true)
        verify(!findChild(settings.contentItem, "readerFollowToggle").visible)
        verify(!findChild(settings.contentItem, "readerSaveManualSyncPoint").visible)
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
        shell.setFollow(false)
        verify(shell.followOn)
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
        shell.openBook("legacy.epub")
        stub.activePairKey = "other"
        shell.goBack()
        verify(!stub.names().includes("stop"))
    }
    function test_readerTransport() {
        tryVerify(function() { return named("abBarPlay").visible })
        verify(named("abBarSpeed").visible)
        verify(named("abReaderSettings").visible)
        compare(named("audioChapterRail"), null)
        var button = named("abReaderSettings")
        mouseClick(button, button.width/2, button.height/2)
        var settings = named("readerNarrationSettings")
        tryCompare(settings, "opened", true)
        verify(!chrome.panelOpen)
        chrome.tick()
        verify(chrome.awake)
        keyClick(Qt.Key_Escape)
        tryCompare(settings, "visible", false)
    }
    function test_narrowReader() {
        shell.width = 360
        var bar = named("readerAudiobookBar")
        tryCompare(bar, "height", 150)
        verify(bar.width <= shell.width)
        verify(named("abReaderSettings").visible)
        var prev = named("abBarPrevChapter")
        var settings = named("abReaderSettings")
        verify(settings.mapToItem(bar,0,settings.height).y <= prev.mapToItem(bar,0,0).y)
    }
    function test_attachmentGating() {
        verify(named("abBarPlay") !== null)
        chrome.audioAttached = false
        wait(200)
        compare(named("abBarPlay"), null)
    }
    function test_geometry_data() { return [{tag:"single", mode:"single"}, {tag:"two", mode:"double"}, {tag:"scroll", mode:"scroll"}] }
    function test_geometry(data) {
        shell.appearance = Logic.appearanceDefaults()
        var appearance = Object.assign({}, shell.appearance)
        appearance.flow = data.mode === "scroll" ? "scroll" : "paginated"
        appearance.columns = data.mode === "double" ? "double" : "single"
        shell.appearance = appearance
        var bar = named("readerAudiobookBar"), rail = named("readerBottomRail")
        verify(bar !== null && rail !== null)
        compare(bar.height, 104)
        compare(bar.width, 1060)
        verify(bar.mapToItem(chrome, 0, bar.height).y <= rail.y)
    }
    function test_fadesWithAwake() {
        var bar = named("readerAudiobookBar")
        verify(bar !== null)
        chrome.toggle()
        tryCompare(bar, "opacity", 0)
        chrome.wake()
        tryCompare(bar, "opacity", 1)
    }
    function test_scrubPreviewsThenCommits() {
        var rail = named("abBarChapterLine")
        verify(rail !== null)
        var previews = 0, commits = 0
        chrome.audioScrubPreviewed.connect(function(f) { previews++ })
        chrome.audioScrubCommitted.connect(function(f) { commits++ })
        mousePress(rail, rail.width * .2, rail.height / 2)
        mouseMove(rail, rail.width * .7, rail.height / 2, 30)
        verify(previews >= 1); compare(stub.calls.length, 0)
        mouseRelease(rail, rail.width * .7, rail.height / 2)
        compare(commits, 1); compare(stub.names().join(","), "mark,seek")
        fuzzyCompare(stub.calls[1][1], .7, .02)
    }
    function test_escapeCancelsScrub() {
        var rail = named("abBarChapterLine"); verify(rail !== null)
        mousePress(rail, rail.width * .3, rail.height / 2)
        keyClick(Qt.Key_Escape)
        mouseRelease(rail, rail.width * .8, rail.height / 2)
        compare(stub.calls.length, 0)
    }
    function test_chapterChangeCancelsScrub() {
        var rail = named("abBarChapterLine"); verify(rail !== null)
        mousePress(rail, rail.width * .3, rail.height / 2)
        stub.currentIndex = 2
        mouseRelease(rail, rail.width * .8, rail.height / 2)
        compare(stub.calls.length, 0)
    }
    function test_followNeverMarks() {
        shell.followOn = true
        shell.bookToc = [{label:"One"}, {label:"Unity"}, {label:"Three"}]
        shell.currentTocIndex = 2
        shell.syncAudioToPage(true)
        compare(stub.jumpHistory.length, 0)
        compare(stub.names().join(","), "follow")
    }
    function test_playlistMarksOnce() {
        panel()
        var row = named("audioPlaylistChapter_2"); verify(row !== null)
        mouseClick(row, row.width / 2, row.height / 2)
        compare(stub.names().join(","), "mark,chapter")
    }
    function test_speedUsesSession() {
        var speed = named("abBarSpeed"); verify(speed !== null)
        mouseClick(speed, speed.width / 2, speed.height / 2)
        compare(stub.speed, 1.25)
        compare(speed.label, stub.speed + "×")
        compare(shell.audioChosenSpeed, stub.speed)
    }
    function test_chaptersVolumeMute() {
        var prev = named("abBarPrevChapter"), next = named("abBarNextChapter")
        var volume = named("abBarVolumeSlider"), mute = named("abBarMute")
        verify(prev && next && volume && mute)
        mouseClick(prev, prev.width/2, prev.height/2)
        mouseClick(next, next.width/2, next.height/2)
        compare(stub.names().join(","), "mark,chapter,mark,chapter")
        mute.forceActiveFocus()
        keyClick(Qt.Key_Up)
        tryCompare(named("abBarVolumePopup"), "opened", true)
        volume.forceActiveFocus()
        keyClick(Qt.Key_Home)
        compare(stub.volume, 0)
        named("abBarVolumePopup").close()
        mouseClick(mute, mute.width/2, mute.height/2)
        compare(stub.mute, true)
    }
    function test_renderEvidence() {
        var bar = named("readerAudiobookBar"); verify(bar !== null)
        const captureUrl = Qt.resolvedUrl(StandardPaths.writableLocation(StandardPaths.TempLocation)
                                          + "/colosseum-reader-audiobook-bar-" + Date.now() + ".png")
        var saved = false
        verify(win.contentItem.grabToImage(function(result) {
            saved = result.saveToFile(captureUrl)
        }))
        tryVerify(function() { return saved }, 5000, "Could not save reader bar capture to " + captureUrl)
    }
}
