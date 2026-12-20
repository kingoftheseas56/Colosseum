import QtQuick
import QtTest
import "../../qml/feria"

Item {
    id: scene
    width: 1280
    height: 720
    visible: true

    FeriaBrowserToolbar {
        id: toolbar
        x: 100
        y: 8
        width: implicitWidth
        height: implicitHeight
        currentUrl: "http://127.0.0.1:18765/"
        canGoBack: true
        canGoForward: false
        loading: false
        browserReady: true
    }

    TestCase {
        name: "FeriaBrowserToolbarOverlay"
        when: windowShown

        function test_address_open_tracks_popup_and_escape() {
            compare(toolbar.addressOpen, false)
            toolbar.focusAddress()
            tryCompare(toolbar, "addressOpen", true, 1000)
            keyClick(Qt.Key_Escape)
            tryCompare(toolbar, "addressOpen", false, 1000)
            toolbar.focusAddress()
            tryCompare(toolbar, "addressOpen", true, 1000)
            verify(toolbar.cancelAddressEditing())
            tryCompare(toolbar, "addressOpen", false, 1000)
        }
    }
}
