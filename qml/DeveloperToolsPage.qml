import QtQuick
import QtQuick.Layouts
import "account" as Account

FocusScope {
    id: root
    objectName: "developerToolsPage"
    required property QtObject screenshot
    property QtObject videoRecorder: null
    required property Item backdrop
    property real bottomInset: 0
    readonly property real pageInset: Math.min(theme.margin, Math.max(22, width * 0.05))

    signal backRequested()
    signal minimizeRequested()
    signal fullscreenRequested()
    signal quitRequested()

    function takeKeyboardFocus() { backButton.focusControl() }

    Theme { id: theme }
    KeyboardSpatialNavigator { id: pageNavigation; root: root }
    Keys.onPressed: event => pageNavigation.handle(event)

    ShaderEffectSource {
        anchors.fill: parent
        sourceItem: root.backdrop
        visible: root.backdrop !== null
    }
    Rectangle {
        anchors.fill: parent
        color: theme.biblioWashBottom
        opacity: root.backdrop ? 0.82 : 1
    }
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onWheel: event => event.accepted = true
    }

    BackAction {
        id: backButton
        objectName: "developerToolsBack"
        x: root.pageInset
        y: 14
        label: qsTr("Back")
        onTriggered: root.backRequested()
    }
    HouseWindowControls {
        objectPrefix: "developerToolsWindow"
        anchors.right: parent.right
        anchors.rightMargin: root.pageInset
        y: 14
        onMinimizeRequested: root.minimizeRequested()
        onFullscreenRequested: root.fullscreenRequested()
        onQuitRequested: root.quitRequested()
    }

    Flickable {
        id: scroll
        anchors.fill: parent
        anchors.topMargin: 62
        anchors.bottomMargin: root.bottomInset
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        contentWidth: width
        contentHeight: column.y + column.implicitHeight + 24

        ColumnLayout {
            id: column
            x: root.pageInset
            y: 18
            width: Math.max(0, Math.min(620, root.width - root.pageInset * 2))
            spacing: 20

            Text {
                Layout.fillWidth: true
                text: qsTr("Developer Tools")
                font.family: theme.display
                font.pixelSize: 32
                color: theme.ink
                wrapMode: Text.WordWrap
            }

            component DockVisibilitySetting: Glass {
                id: setting
                required property string label
                required property string switchName
                required property QtObject tool

                implicitHeight: settingRow.implicitHeight + 32
                backdrop: root.backdrop
                scrim: 0.34

                RowLayout {
                    id: settingRow
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 12

                    Text {
                        Layout.fillWidth: true
                        text: setting.label
                        font.family: theme.ui
                        font.pixelSize: 15
                        color: theme.ink
                        wrapMode: Text.WordWrap
                    }
                    Account.AccountAuthoritativeSwitch {
                        objectName: setting.switchName
                        accessibleName: setting.label
                        authoritativeChecked: setting.tool !== null && setting.tool.showOnDock
                        enabled: setting.tool !== null
                        onChangeRequested: show => setting.tool.showOnDock = show
                    }
                }
            }

            DockVisibilitySetting {
                Layout.fillWidth: true
                label: qsTr("Show camera on dock")
                switchName: "showDockCameraSwitch"
                tool: root.screenshot
            }

            DockVisibilitySetting {
                Layout.fillWidth: true
                visible: root.videoRecorder !== null
                label: qsTr("Show video recorder on dock")
                switchName: "showDockRecorderSwitch"
                tool: root.videoRecorder
            }
        }
    }
}
