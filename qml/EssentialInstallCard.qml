pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

Item {
    id: card
    objectName: "essentialInstallCard"

    property Item backdrop: null
    property bool showSurface: true
    property string addonId: ""
    property string addonName: ""
    property string titleText: addonName
    property string description: ""
    property string errorText: ""
    property string primaryText: ""
    property string secondaryText: qsTr("Cancel")
    property string primaryObjectName: "essentialInstallAccept"
    property string primaryLabelObjectName: ""
    property string secondaryObjectName: "essentialInstallCancel"
    property bool primaryEnabled: true
    readonly property alias primaryButton: accept
    readonly property bool tvMode: card.Window.window?.televisionMode === true
    KeyboardSpatialNavigator {
        id: confirmNav
        root: card.tvMode ? parent : null
        titleReady: card.visible
        titlePrimary: accept
    }
    function focusTvTitleEntry() { return confirmNav.focusTitleEntry() }
    Keys.onPressed: event => { if (card.tvMode) event.accepted = confirmNav.handleTitleArrow(event) }
    readonly property bool compact: width < 360
    readonly property int inset: compact ? 18 : 24
    readonly property bool frosted: showSurface && backdrop !== null && GraphicsInfo.api !== GraphicsInfo.Software
    signal accepted()
    signal dismissed()

    implicitWidth: 452
    implicitHeight: contents.implicitHeight + 2 * inset
    Theme { id: theme }
    FontLoader {
        id: cinzel
        objectName: "essentialInstallCinzel"
        source: "../assets/fonts/cinzel/Cinzel-Variable.ttf"
    }

    component PromptText: Text {
        readonly property bool shortHint: text.trim().split(/\s+/).length <= 5
        textFormat: Text.PlainText
        font.family: shortHint && cinzel.status === FontLoader.Ready ? cinzel.name : theme.ui
        font.weight: shortHint ? Font.Medium : Font.Normal
        font.letterSpacing: shortHint ? 0.8 : 0
    }

    Loader {
        anchors.fill: parent
        active: card.visible && card.frosted
        sourceComponent: Glass {
            backdrop: card.backdrop
            radius: 22
            tint: 0.14
            scrim: 0.46
            blurMax: 40
            edge: Qt.rgba(0.86, 0.90, 1.0, 0.32)
        }
    }
    Rectangle {
        anchors.fill: parent
        visible: card.showSurface
        radius: 22
        border.color: Qt.rgba(0.86, 0.90, 1, card.frosted ? 0.18 : 0.29)
        gradient: Gradient {
            GradientStop { position: 0; color: card.frosted ? "#461f253c" : "#ee272d42" }
            GradientStop { position: 1; color: card.frosted ? "#9b111521" : "#fa10151f" }
        }
    }

    component InstallAction: Button {
        id: button
        property bool primary: false
        property string labelObjectName: ""
        implicitWidth: label.implicitWidth + (primary ? 40 : 28)
        implicitHeight: 44
        leftPadding: 12
        rightPadding: 12
        hoverEnabled: true

        function activate() {
            if (!enabled || !visible) return false
            clicked()
            return true
        }

        contentItem: PromptText {
            id: label
            objectName: button.labelObjectName
            text: button.text
            color: button.enabled && button.primary ? "#251d0b" : theme.ink
            font.pixelSize: 14
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }
        background: Rectangle {
            radius: 12
            color: button.primary && button.enabled
                ? button.down ? Qt.darker(theme.gold, 1.10) : button.hovered ? Qt.lighter(theme.gold, 1.08) : theme.gold
                : button.down ? theme.glassHi : button.hovered || button.primary ? theme.glassTint : "transparent"
            border.width: button.visualFocus ? 2 : 0
            border.color: "#fff3ce"
        }
        HoverHandler {
            cursorShape: button.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        }
    }

    ColumnLayout {
        id: contents
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: card.inset
        spacing: 18

        RowLayout {
            Layout.fillWidth: true
            spacing: card.compact ? 12 : 16
            AddonLogo {
                objectName: "essentialInstallLogo"
                addonId: card.addonId
                addonName: card.addonName
                size: card.compact ? 52 : 64
                showPlate: true
                showFallback: false
                Accessible.ignored: true
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 5
                PromptText {
                    objectName: "essentialInstallTitle"
                    Layout.fillWidth: true
                    text: card.titleText
                    color: theme.ink
                    font.pixelSize: card.compact ? 24 : 29
                    wrapMode: Text.Wrap
                }
                PromptText {
                    objectName: "essentialInstallDescription"
                    Layout.fillWidth: true
                    visible: text.length > 0
                    text: card.description
                    color: "#e3e4eb"
                    font.pixelSize: 14
                    wrapMode: Text.WordWrap
                }
            }
        }
        PromptText {
            objectName: "essentialInstallError"
            Layout.fillWidth: true
            visible: text.length > 0
            text: card.errorText
            color: "#ffc1b8"
            font.pixelSize: 14
            wrapMode: Text.Wrap
            maximumLineCount: 6
            elide: Text.ElideRight
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Item { Layout.fillWidth: true; visible: !card.compact }
            InstallAction {
                id: cancel
                objectName: card.secondaryObjectName
                text: card.secondaryText
                Layout.fillWidth: card.compact
                onClicked: card.dismissed()
            }
            InstallAction {
                id: accept
                onEnabledChanged: if (card.tvMode && card.visible && !enabled && activeFocus)
                                      cancel.forceActiveFocus(Qt.BacktabFocusReason)
                objectName: card.primaryObjectName
                labelObjectName: card.primaryLabelObjectName
                primary: true
                enabled: card.primaryEnabled
                text: card.primaryText
                Layout.fillWidth: card.compact
                onClicked: card.accepted()
            }
        }
    }
}
