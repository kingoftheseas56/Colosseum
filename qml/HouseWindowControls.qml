// The house window verbs for full-page overlays that cover the shared TopBar.
import QtQuick
import QtQuick.Window

Row {
    id: controls
    property bool androidHost: Qt.platform.os === "android"
        || !!(controls.Window.window && controls.Window.window.phonePreviewActive === true)
    property bool controlsAllowed: true
    property bool sessionControls: false
    property string objectPrefix: "houseWindow"
    property string quitLabel: qsTr("Quit Colosseum")
    property url quitIcon: Qt.resolvedUrl("../assets/icons/power.svg")
    readonly property bool shellWindowed: typeof WindowMode !== "undefined" && WindowMode.shellWindowed
    signal minimizeRequested()
    signal fullscreenRequested()
    signal quitRequested()
    visible: controls.controlsAllowed && (controls.sessionControls ||
        (!controls.androidHost && controls.Window.window?.androidHost !== true))
    enabled: visible
    width: visible ? implicitWidth : 0
    spacing: androidHost ? 0 : 20
    height: visible ? (androidHost ? 42 : 22) : 0

    component WindowIcon: Item {
        id: icon
        property url source
        property string accessibleName: ""
        signal triggered()
        width: controls.height; height: width
        Image {
            anchors.centerIn: parent
            width: 22; height: 22
            source: icon.source
            sourceSize.width: 22; sourceSize.height: 22
            fillMode: Image.PreserveAspectFit
            opacity: action.interactionActive ? 1.0 : 0.72
        }
        KeyboardAction {
            id: action
            anchors.fill: parent
            accessibleName: icon.accessibleName
            focusRadius: 6
            onTriggered: icon.triggered()
        }
    }

    WindowIcon {
        objectName: controls.objectPrefix + "Minimize"
        source: Qt.resolvedUrl("../assets/icons/minimize.svg")
        accessibleName: qsTr("Minimize")
        onTriggered: controls.minimizeRequested()
    }
    WindowIcon {
        visible: !controls.androidHost
        objectName: controls.objectPrefix + "Fullscreen"
        source: controls.shellWindowed ? Qt.resolvedUrl("../assets/icons/fullscreen.svg")
                                       : Qt.resolvedUrl("../assets/icons/fullscreen-exit.svg")
        accessibleName: controls.shellWindowed ? qsTr("Enter fullscreen") : qsTr("Exit fullscreen")
        onTriggered: controls.fullscreenRequested()
    }
    WindowIcon {
        objectName: controls.objectPrefix + "Quit"
        source: controls.quitIcon
        accessibleName: controls.quitLabel
        onTriggered: controls.quitRequested()
    }
}
