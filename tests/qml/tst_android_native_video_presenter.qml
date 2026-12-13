import QtQuick
import QtTest

TestCase {
    id: suite
    name: "AndroidNativeVideoPresenter"
    when: windowShown
    property string mainSource
    property string playerSource
    property var host: null

    // Stock QuickTest can't load the native application modules. Compile the actual
    // window/visibility/fill bindings with a controllable stand-in for the JNI property.
    function readSource(file) {
        const request = new XMLHttpRequest()
        request.open("GET", Qt.resolvedUrl("../../qml/" + file), false)
        request.send()
        verify(request.responseText.length > 0, "Set QML_XHR_ALLOW_FILE_READ=1")
        return request.responseText.replace(/\r\n/g, "\n")
    }

    function extract(source, pattern) {
        const match = source.match(pattern)
        verify(match !== null, "Production seam not found: " + pattern)
        return match[0]
    }

    function initTestCase() {
        mainSource = readSource("Main.qml")
        playerSource = readSource("PlayerPage.qml")
    }

    function cleanup() {
        if (host) host.destroy()
        host = null
    }

    function build(android) {
        const windowState = extract(mainSource, /^    color: Qt.platform.os.*\n    readonly property bool nativeVideoPresenting:[\s\S]*?^    \}(?=\n    title:)/m)
        const scene = extract(mainSource, /^    Item \{\n        id: dockScene\b[\s\S]*?^    \}/m)
        const slot = extract(mainSource, /^    Item \{\n        id: nativePlayerSlot\b[\s\S]*?^    \}/m)
        const loader = extract(mainSource, /^    Loader \{\n        id: playerLayer\b[\s\S]*?^        visible: win.playerOpen/m)
        const page = extract(playerSource, /^    readonly property bool nativeVideoPresenting:[\s\S]*?^    \}/m)
        const backend = extract(playerSource, /^    PlayerItem \{\n        id: mpv\b[\s\S]*?^        z: 0/m)
        const modes = extract(playerSource, /^    readonly property var fillModes: \[[\s\S]*?^    \]/m)
        const picture = extract(playerSource, /^    readonly property real pictureAspect:[\s\S]*?(?=^    \/\/ mpv's plain text)/m)
        const apply = extract(playerSource, /^    function applyFill\(index\) \{[\s\S]*?^    \}/m)
        const testQml = [
            'import QtQuick',
            'Window { id: win; width: 400; height: 240; visible: true',
            'property bool fakeAndroid: ' + android,
            'property bool playerOpen: true',
            'property string presenter: "texture"',
            'property bool desktopTransform: false',
            'property int unexpectedPlayerHides: 0',
            'readonly property int layoutWidth: width; readonly property int layoutHeight: height',
            'property alias scene: dockScene; property alias playerLoader: playerLayer',
            'QtObject { id: platformRuntime; property bool android: win.fakeAndroid }',
            windowState.replace(/Qt\.platform\.os === "android"/g, 'win.fakeAndroid'),
            scene, slot,
            'Loader { id: retainedPage; parent: dockScene; anchors.fill: parent',
            'sourceComponent: Flickable { objectName: "retainedPage"; contentHeight: height * 3 } }',
            loader.replace('active: false', 'active: true'),
            'sourceComponent: Item { id: root',
            'property alias backend: mpv',
            'onVisibleChanged: if (!visible && win.playerOpen) ++win.unexpectedPlayerHides',
            'Item { objectName: "playerHud"; z: 5 }',
            'property int fillModeIndex: 0',
            'function clamp(value, min, max) { return Math.max(min, Math.min(value, max)) }',
            'function supportsPlayerCapability(name) { return name === "videoTransform" && win.desktopTransform }',
            'function wakeChrome() {}',
            'QtObject { id: fillMenu; property bool panelOpen: false }',
            page.replace('PlatformRuntime', 'platformRuntime'), modes, picture, apply,
            backend.replace('PlayerItem', 'Item'),
            'property string videoPresenter: win.presenter',
            'property string chosenMode: ""',
            'property real nativeVideoAspect: 4 / 3',
            'property int decodedWidth: 800; property int decodedHeight: 600',
            'property real panscan; property real videoZoom; property string videoAspect',
            'function setNativeVideoFillMode(mode) { chosenMode = mode }',
            '} } } }'
        ].join("\n")
        host = Qt.createQmlObject(testQml, suite, "NativePresenterProductionExtract.qml")
        verify(host && host.playerLoader.item)
    }

    function player() { return host.playerLoader.item }
    function backdrop() { return findChild(player(), "playerBlackBackdrop") }
    function shellClear() { return findChild(host.contentItem, "androidShellClearColor") }

    function test_nativeHoleAndBackRestoreSamePageAndScroll() {
        build(true)
        const retained = findChild(host.scene, "retainedPage")
        const livePlayer = player()
        retained.contentY = 73
        verify(retained.visible && backdrop().visible && livePlayer.backend.visible)
        verify(shellClear().visible)
        host.presenter = "surface"
        verify(host.nativeVideoPresenting)
        compare(host.color.a, 0)
        verify(!shellClear().visible && !retained.visible && !host.scene.visible)
        verify(!backdrop().visible && !livePlayer.backend.visible)
        verify(livePlayer.visible && findChild(livePlayer, "playerHud").visible)
        compare(host.unexpectedPlayerHides, 0)

        // Back only closes the player. The last JNI selection can still be "surface".
        host.playerOpen = false
        verify(!host.nativeVideoPresenting && !livePlayer.visible)
        verify(retained.visible && host.scene.visible && shellClear().visible)
        compare(findChild(host.scene, "retainedPage"), retained)
        compare(retained.contentY, 73)
        compare(player(), livePlayer)
    }

    function test_textureFallbackKeepsExistingStack() {
        build(true)
        const livePlayer = player()
        host.presenter = "surface"
        verify(host.nativeVideoPresenting)
        host.presenter = "texture"
        verify(!host.nativeVideoPresenting && host.playerOpen)
        compare(host.playerLoader.parent, host.scene)
        verify(shellClear().visible && host.scene.visible && backdrop().visible && livePlayer.backend.visible)
        compare(host.unexpectedPlayerHides, 0)
        verify(!livePlayer.videoTransformAvailable)
        livePlayer.applyFill(3)
        compare(livePlayer.fillModeIndex, 0)
        compare(livePlayer.backend.chosenMode, "")
    }

    function test_desktopIgnoresNativePresenterAndKeepsDesktopFill() {
        build(false)
        host.presenter = "surface"
        host.desktopTransform = true
        verify(!host.nativeVideoPresenting && host.scene.visible && backdrop().visible)
        verify(player().backend.visible && !shellClear().visible)
        compare(host.color, "#05060a")
        player().applyFill(3)
        compare(player().backend.videoAspect, "16:9")
        compare(player().backend.chosenMode, "")
    }

    // Android Media3 offers no aspect/fill menu today; the native presenter keeps that (Fit only).
    function test_nativeKeepsFitOnly() {
        build(true)
        host.width = 240; host.height = 400
        tryCompare(player(), "width", 240)
        host.presenter = "surface"
        verify(!player().videoTransformAvailable)
        player().applyFill(1)
        compare(player().fillModeIndex, 0)
        compare(player().fittedPictureWidth, 240)
        fuzzyCompare(player().fittedPictureHeight, 180, 0.02) // the fixture picture is 4:3
    }
}
