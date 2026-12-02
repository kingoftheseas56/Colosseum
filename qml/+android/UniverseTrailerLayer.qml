import QtQuick

// Android: Universe trailers play through Vinyl's video surface on desktop, and Vinyl is
// not part of the Android app yet (openUniverseTrailer never activates this layer there).
// Same public shape as the desktop layer so Main.qml compiles without the vinyl import.
FocusScope {
    id: root
    objectName: "universeTrailerLayer"
    property var session: null
    property string title: ""
    readonly property alias surface: surface
    readonly property bool showing: false
    property bool controlsRevealed: false
    signal dismissed()

    function takeKeyboardFocus() { root.forceActiveFocus(Qt.TabFocusReason) }

    Keys.onBackPressed: root.dismissed()
    Keys.onEscapePressed: root.dismissed()

    Item { id: surface; anchors.fill: parent }
}
