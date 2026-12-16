import QtQuick

// Keep the existing QML chrome, but give each interactive region its own native
// child window above Android's foreign WebView. The middle of the book stays
// uncovered so selection and scrolling still reach the WebView.
// Every other platform gets a plain pass-through Item: the Window/WindowContainer
// pair (and the JNI graphics workarounds it installs) is created only on Android,
// behind a Loader that stays inactive elsewhere.
Item {
    id: host
    default property alias surfaceData: surfaceItem.data
    property bool overlayActive: true
    // false keeps this overlay an ordinary item in the main scene on Android too. Full-screen
    // sheets use that: the shell hides the WebView while one is open (ReaderPaper.covered),
    // so they need no native window of their own.
    property bool nativeWindow: true
    readonly property bool readerTelevisionMode: host.Window.window?.televisionMode === true
    property var remoteKeyHandler: null
    readonly property bool nativeOverlay: Qt.platform.os === "android" && nativeWindow

    property Item surface: Item {
        id: surfaceItem
        parent: host.nativeOverlay && nativeOverlayLoader.item
                ? nativeOverlayLoader.item.overlay.contentItem : host
        anchors.fill: parent
        opacity: host.nativeOverlay ? host.opacity : 1
        enabled: host.enabled
        // Native overlays move this surface to another window. Keep the existing host's
        // unhandled Escape/Tab handlers reachable across that visual-parent boundary.
        readonly property bool readerTelevisionMode: host.readerTelevisionMode
        Keys.forwardTo: surfaceItem.parent !== host ? [host] : []
        Keys.onPressed: event => {
            if (host.readerTelevisionMode && host.remoteKeyHandler)
                event.accepted = host.remoteKeyHandler(event)
        }
    }

    Loader {
        id: nativeOverlayLoader
        anchors.fill: parent
        active: host.nativeOverlay
        // The WindowContainer is the Loader's own item, so it is a real child in the
        // scene. Held only as a property value it has no visual parent, the native
        // window is never attached, and the chrome reparented into it is never shown.
        sourceComponent: Component {
            WindowContainer {
                id: nativeChrome
                property Window overlay: Window {
                    color: "transparent"
                    Component.onCompleted: {
                        if (typeof AndroidEbookRenderer !== "undefined")
                            AndroidEbookRenderer.configureOverlay(this)
                    }
                }
                visible: host.overlayActive && host.opacity > 0.01
                window: nativeChrome.overlay
            }
        }
    }
}
