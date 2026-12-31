pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: card
    required property var repository
    required property bool busy
    required property bool expanded
    signal disclosureRequested()
    signal refreshRequested()
    signal removeRequested()
    signal enableRequested(string pluginId, bool enabled)
    implicitHeight: body.implicitHeight + 20
    radius: 10
    color: "#66141820"
    border.color: theme.edge
    readonly property bool touchTargets: (Qt.platform.os === "android" || card.Window.window?.androidHost === true)
        && card.Window.window?.televisionMode !== true

    Theme { id: theme }

    ColumnLayout {
        id: body
        anchors.fill: parent
        anchors.margins: 10
        spacing: 6

        GridLayout {
            id: head
            readonly property real actionsWidth: pluginsAction.implicitWidth + refreshAction.implicitWidth
                                                 + removeAction.implicitWidth + 16
            // On a phone the three buttons move under the name when they would squeeze it out.
            readonly property bool crowded: card.touchTargets && card.width - 20 < actionsWidth + 128
            Layout.fillWidth: true
            columns: crowded ? 1 : 2
            columnSpacing: 8
            rowSpacing: 6
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                Text {
                    Layout.fillWidth: true
                    text: card.repository.name
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: theme.ink
                    font.family: theme.ui
                    font.pixelSize: 15
                    font.weight: Font.DemiBold
                }
                Text {
                    Layout.fillWidth: true
                    text: qsTr("%n plugin(s)", "", card.repository.plugins.length)
                    color: theme.inkDim
                    font.family: theme.ui
                    font.pixelSize: 12
                }
            }

            Flow {
                Layout.fillWidth: head.crowded
                Layout.preferredWidth: head.actionsWidth
                Layout.minimumWidth: head.crowded ? 0 : head.actionsWidth
                spacing: 8

                ExtensionsActionButton {
                    id: pluginsAction
                    objectName: "nuvioRepoPlugins_" + card.repository.id
                    text: card.expanded ? qsTr("Hide") : qsTr("Plugins")
                    onClicked: card.disclosureRequested()
                }
                ExtensionsActionButton {
                    id: refreshAction
                    text: qsTr("Refresh")
                    enabled: !card.busy
                    onClicked: card.refreshRequested()
                }
                ExtensionsActionButton {
                    id: removeAction
                    text: qsTr("Remove")
                    destructive: true
                    enabled: !card.busy
                    onClicked: card.removeRequested()
                }
            }
        }

        Repeater {
            model: card.expanded ? card.repository.plugins : []
            delegate: RowLayout {
                id: plugin
                required property var modelData
                Layout.fillWidth: true
                spacing: 10

                Text {
                    Layout.fillWidth: true
                    text: plugin.modelData.name
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: theme.ink
                    font.family: theme.ui
                    font.pixelSize: 13
                }
                NuvioSourceChip { objectName: "nuvioPluginDirectChip" }
                Switch {
                    id: pluginSwitch
                    enabled: !card.busy
                    implicitHeight: Math.max(card.touchTargets ? 44 : 0, implicitIndicatorHeight + topPadding + bottomPadding,
                                             implicitContentHeight + topPadding + bottomPadding)
                    checked: plugin.modelData.enabled
                    objectName: "nuvioPluginToggle_" + card.repository.id + "_" + plugin.modelData.id
                    Accessible.name: qsTr("Enable %1").arg(plugin.modelData.name)
                    onToggled: {
                        const requested = checked
                        pluginSwitch.checked = Qt.binding(() => plugin.modelData.enabled)
                        card.enableRequested(plugin.modelData.id, requested)
                    }
                }
            }
        }
    }
}
