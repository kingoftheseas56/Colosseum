import QtQuick
import "../../qml" as App
import "../../qml/account" as Account
import "../../qml/ShellBackPolicy.js" as BackPolicy

// Stock runner seam: native stores and the WebView transport are replaced, not
// the shell Back policy, focus owner or screen key handlers.
Item {
    id: fixture
    required property Window window
    anchors.fill: parent
    property var routes
    property var focusOwner: routes?.focusOwner ?? null
    property Item bookReader: null
    property bool openBookFromChapter: false
    property bool comicVisible: false
    property Item opened: worldSearchLayer.active ? worldSearchLayer.item
        : searchLayer.active ? searchLayer.item : settings.visible ? settings
        : bookReader?.visible ? bookReader : comicVisible ? comic : null
    property string medium: "Theatre"
    property bool signedIn: false
    property string selectedResult: ""
    property alias topBar: topBar
    property alias settings: settings
    property alias flyout: flyout
    property alias chapter: chapter
    property alias comic: comic
    property alias worldSearchLayer: worldSearchLayer
    property alias searchLayer: searchLayer
    property alias title: title
    property alias readerBridge: bridge
    property alias accountState: accountController
    QtObject {
        id: accountController
        readonly property string mode: fixture.signedIn ? "signedIn" : "localOnly"
        property bool accountFeaturesAvailable: true
        property string username: "Remote"
        property string avatarId: "initial"
        function refreshProfile() {}
        function refreshApprovals() {}
        signal builtinAvatarChangeSucceeded()
        function setBuiltinAvatar(value) { avatarId = value; builtinAvatarChangeSucceeded() }
        property string syncState: "inactive"
        property bool syncRetryAvailable: false
        property int pendingOutboxCount: 0
        property var approvalRequests: []
        property bool newDeviceProtection: false
        property bool signOutSyncWarningPending: false
        property string signOutSyncWarningMessage: ""
        signal passwordChangeSucceeded()
        signal accountError(string message)
        signal signedOut()
        signal currentDeviceLocked()
    }
    QtObject {
        id: bridge
        property bool personalStateSealed: false
        property int personalStateGeneration: 0
        signal personalStateAboutToChange()
        signal personalStateChanged()
        signal dictResult(var result)
        function bookKey(path) { return path }
        function progressGet() { return ({}) }
        function settingsGet() { return ({}) }
    }
    App.TopBar {
        id: topBar
        backdrop: null
        width: parent.width
        activeMedium: fixture.medium
        accountController: fixture.accountState
        onSearchClicked: fixture.routes.openSearch()
        onAccountClicked: flyout.openAt(width - 10, height)
    }
    Account.AccountFlyout {
        id: flyout
        controller: accountController
        accountSettings: settings
        layerFocusOwner: fixture.focusOwner
    }
    QtObject { id: testHistory; property bool rememberEnabled: true }
    QtObject {
        id: testPreferences
        property bool keepActivityHistory: true
        property bool syncActivityHistory: false
        function setRememberSearchHistory(value) { testHistory.rememberEnabled = value; return true }
        function setKeepActivityHistory(value) { keepActivityHistory = value; return true }
    }
    Account.AccountCenter {
        id: settings
        anchors.fill: parent
        controller: accountController
        layerFocusOwner: fixture.focusOwner
        searchHistoryStore: testHistory
        preferencesStore: testPreferences
    }
    function worldRows() {
        return Array.from({ length: 8 }, (_, i) => ({ title: "Needle " + i,
            data: { id: "needle" + i, kind: "movie", title: "Needle " + i }, group: "Movies" }))
    }
    Loader {
        id: worldSearchLayer
        anchors.fill: parent
        visible: active
        active: false
        property string searchMode: "Theatre"
        property string placeholder: ""
        sourceComponent: App.SearchSurface {
            searchMode: worldSearchLayer.searchMode
            placeholder: worldSearchLayer.placeholder
            unifiedLayout: true
            historyStore: null
            searchDispatcher: (mode, query, done) => { done(fixture.worldRows(), ""); return null }
            onItemRequested: data => fixture.selectedResult = data.id
            onBackRequested: fixture.routes.closeWorldSearch()
        }
        onLoaded: fixture.focusOwner.enter(item)
    }
    Loader {
        id: searchLayer
        anchors.fill: parent
        visible: active
        active: false
        sourceComponent: App.BiblioSearch {
            historyStore: null
            searchDispatcher: (query, done) => done([
                {id: "book", title: "Dune", author: "Frank Herbert"},
                {id: "book2", title: "Dune Messiah", author: "Frank Herbert"}
            ], "")
            audioSearchDispatcher: (query, done) => done([], "")
            onBookRequested: data => fixture.selectedResult = data.id
            onBackRequested: fixture.routes.closeSearch()
        }
        onLoaded: fixture.focusOwner.enter(item)
    }
    Item {
        id: title
        anchors.fill: parent
        visible: false
        property string openChapterId: ""
        readonly property alias lanistaReader: comic
        function focusTvTitleEntry() { titleEntry.forceActiveFocus(); return titleEntry.activeFocus }
        App.KeyboardAction {
            id: titleEntry
            objectName: "titleEntry"
            width: 130; height: 40; y: 60
        }
        App.KeyboardAction {
            id: chapter
            objectName: "chapterTwo"
            width: 130; height: 40; y: 100
            onTriggered: {
                if (fixture.openBookFromChapter) fixture.openBook()
                else title.openChapterId = "two"
            }
        }
        App.MangaReader {
            id: comic
            anchors.fill: parent
            visible: title.openChapterId.length > 0
            chapterId: title.openChapterId
            layout: "single_page"
            order: "ltr"
            onBackRequested: fixture.routes.backFromMangaReader()
        }
        onOpenChapterIdChanged: fixture.comicVisible = openChapterId.length > 0
    }
    Item {
        id: bookLayer
        property bool active: false
        property string bookPath: ""
        property var bookMeta: ({})
        readonly property Item item: fixture.bookReader
        function reuses() { return !!item }
        onActiveChanged: {
            if (active) {
                fixture.mountBook()
                item.bookMeta = bookMeta
                item.openBook(bookPath)
            }
            else if (item) item.visible = false
        }
    }
    property alias bookReaderLayer: bookLayer
    function openBook() { routes.openBookReader("fixture.epub", {title: "Fixture"}) }
    Shortcut { sequence: "Back"; onActivated: fixture.back() }
    function back() {
        const action = BackPolicy.actionFor({worldSearchActive: worldSearchLayer.active,
            searchActive: searchLayer.active, accountCenterVisible: settings.visible,
            accountFlyoutVisible: flyout.visible, comicReaderActive: comicVisible,
            bookReaderActive: bookReader?.visible === true})
        switch (action) {
        case "worldSearch": routes.closeWorldSearch(); break
        case "search": routes.closeSearch(); break
        case "accountCenter": settings.close(); break
        case "accountFlyout": flyout.close(); break
        case "comicReader": comic.closeTop(); break
        case "bookReader": routes.requestBookReaderEscape(); break
        }
    }
    function source(path) {
        const request = new XMLHttpRequest()
        request.open("GET", Qt.resolvedUrl(path), false)
        request.send()
        return request.responseText.replace(/\r/g, "")
    }
    function init() {
        const main = source("../../qml/Main.qml")
        function block(name) {
            const re = new RegExp("^    function " + name + "\\([^\\n]*\\n[\\s\\S]*?^    }", "m")
            const match = main.match(re)
            if (!match) throw new Error("No Main route: " + name)
            return match[0].replace(/\bSessions\b/g, "sessions")
        }
        const owner = main.match(/^    QtObject \{\n        id: shellLayerFocus\b[\s\S]*?^    \}/m)[0]
        routes = Qt.createQmlObject([
            'import QtQuick', 'import "../../qml/SystemFocusContainment.js" as FocusContainment',
            'Item { id: win; readonly property alias focusOwner: shellLayerFocus',
            'readonly property var activeFocusItem: fixture.window.activeFocusItem',
            'readonly property var contentItem: fixture.window.contentItem',
            'readonly property bool televisionMode: fixture.window.televisionMode',
            'property Item shellActivationItem: null; property bool namedCollectionsRouteBypass: false',
            'readonly property var worldSearchLayer: fixture.worldSearchLayer',
            'readonly property var searchLayer: fixture.searchLayer',
            'function isReaderWindow() { return false }',
            'readonly property var bookReaderLayer: fixture.bookReaderLayer',
            'property var dockPickAudiobookReturn: null',
            'readonly property var seriesLayer: ({active: fixture.title.visible, item: fixture.title})',
            'readonly property var sessions: ({activeId: "", get: () => ({})})',
            'readonly property var worldStack: ({current: fixture.medium})',
            'property var vinylWorld: null; property string currentSurface: "Home"',
            'property int bookRouteGeneration: 0; property var developerToolsLayer: ({active: false})',
            'function cancelPendingVinylContinueOpen() {} function guardNamedCollectionsNavigation(fn) { return false }',
            'function cancelCatalogueRoute() {} function setGuiStallContext(a, b) {}',
            'function focusReopenedSurface(reason) {} function returnDockComicDetail(layer) { return false }',
            owner, ...["openSearch", "closeSearch", "closeWorldSearch", "returnFromTvEmbeddedReader",
                "backFromMangaReader", "openBookReader", "requestBookReaderEscape", "closeBookReader",
                "closeBookReaderSession"].map(block), '}'
        ].join('\n'), fixture, Qt.resolvedUrl("TvScreenRoutes.qml"))
        window.tvReaderLayerFocus = focusOwner
    }
    // Reader 4 is a built add-in, so this stands in for it.
    Component {
        id: nativeReader
        Item {
            property var bookDefaults
            property var initialState
            property string bookPath
            property string bookTitle: "Fixture"
            property Component rulerComponent
            property url audioIcon
            property real resumeFraction
            property bool paired
            signal leave()
            signal listen()
            signal minimize()
            signal fullScreen()
            signal saveDefaults(var values)
            signal updated(var data, real fraction, string chapter)
            function openBook() { forceActiveFocus(); return true }
            function handleEscape() { leave() }
        }
    }
    readonly property Component nativeReaderComponent: nativeReader
    function mountBook() {
        const readerSource = source("../../qml/reader2/ReaderShell.qml")
            .replace(/\bReader2Bridge\b/g, "fixture.readerBridge")
            .replace('Qt.createComponent("Reader4", "NativeReader", Component.PreferSynchronous, shell)', "fixture.nativeReaderComponent")
            .replace("ReaderPaper {", `Item {
                objectName: "reader2Paper"
                signal paperEvent(string name, var payload)
                property bool running; property bool glueUp: false; property bool readerDebug; property bool covered
                readonly property bool automationFocused: activeFocus
                function focusPaper() { forceActiveFocus() }
            `)
        bookReader = Qt.createQmlObject(readerSource, fixture, Qt.resolvedUrl("../../qml/reader2/TvBookReaderFixture.qml"))
        bookReader.anchors.fill = fixture
        bookReader.closed.connect(routes.closeBookReaderSession)
        focusOwner.enter(bookReader)
    }
}
