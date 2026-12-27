pragma ComponentBehavior: Bound
import QtQuick
import ".." as Colosseum

// The renderer supplies the link. Never evaluate a script or fetch a
// destination on hover. The strip stays inside this pane in a split view.
Rectangle {
    id: strip
    objectName: "feriaLinkStatus"
    required property var page
    property string destination: ""
    property string gesture: ""
    readonly property string statusText: gesture || destination
    readonly property bool active: !!page && page.providerId === "browser" && page.visible
        && page.documentReady && !page.fullScreenActive && !page.rendererLost
        && !page.closingSession && !page.clearingSession && !page.replacementLoadPending
    onActiveChanged: if (!active) destination = ""
    visible: active && !!statusText && width > 40 && page.height > height * 2
    width: Math.max(0, Math.min(label.implicitWidth + 22, page.width - 8, 850))
    height: 27
    x: 4
    y: pointer.hovered && pointer.point.position.y >= page.height - height - 8
        && pointer.point.position.x < width + 8 ? 4 : page.height - height - 4
    z: 90
    color: "#f01a1c23"
    border.color: "#44ffffff"
    radius: 6
    Accessible.role: Accessible.StatusBar
    Accessible.name: statusText

    Colosseum.Theme { id: theme }
    Text {
        id: label
        anchors.centerIn: parent
        width: Math.max(0, parent.width - 20)
        text: strip.statusText
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: strip.gesture ? theme.gold : theme.ink
        font.family: theme.ui
        font.pixelSize: 13
    }
    HoverHandler {
        id: pointer
        parent: strip.page
        enabled: strip.active
        blocking: false
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
    }
    Connections {
        target: strip.active ? strip.page : null
        function onLinkHovered(hoveredUrl) {
            strip.destination = hoveredUrl ? FeriaBrowserPolicy.linkPreview(hoveredUrl) : ""
        }
        function onUrlChanged() { strip.destination = "" }
    }
}
