// Small house control shared by the new Vault surfaces.
import QtQuick
import QtQuick.Controls
Button {
    id: control
    property bool primary: false
    property bool matte: false
    property bool coolPalette: false
    property bool quiet: false
    property bool selected: false
    property bool centerContent: false
    property string iconPath: ""
    property int iconSize: 18
    property string accessibleName: text
    readonly property bool touchLayout: (Qt.platform.os === "android" || control.Window.window?.androidHost === true)
        && control.Window.window?.televisionMode !== true
    Theme { id: skin }
    implicitWidth: Math.max(control.touchLayout ? 44 : 36, content.implicitWidth + 28)
    implicitHeight: control.touchLayout ? 44 : 38
    hoverEnabled: true
    activeFocusOnTab: true
    Accessible.name: accessibleName
    opacity: enabled ? 1 : 0.45
    contentItem: Item {
        implicitWidth: content.implicitWidth
        implicitHeight: content.implicitHeight
        Row {
            id: content
            anchors.verticalCenter: parent.verticalCenter
            anchors.horizontalCenter: control.centerContent ? parent.horizontalCenter : undefined
            spacing: 8
            Image {
                visible: control.iconPath.length > 0
                source: control.iconPath
                width: visible ? control.iconSize : 0
                height: control.iconSize
                sourceSize.width: control.iconSize
                sourceSize.height: control.iconSize
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                visible: control.text.length > 0
                text: control.text
                anchors.verticalCenter: parent.verticalCenter
                color: control.primary
                    ? (control.coolPalette ? skin.vaultBackdrop : control.matte ? skin.vaultImportInk : skin.vaultGoldInk)
                    : skin.ink
                font.family: skin.ui
                font.pixelSize: skin.vaultBody
                elide: Text.ElideRight
            }
        }
    }
    background: Rectangle {
        readonly property color restTint: control.coolPalette ? skin.vaultSurface : skin.glassTint
        readonly property color activeTint: control.coolPalette ? skin.vaultSurfaceHi : skin.glassHi
        radius: skin.vaultControlRadius
        color: control.primary ? (control.coolPalette ? skin.inkDim : control.matte ? skin.vaultImportIvory : skin.gold)
            : control.matte && !control.coolPalette
                ? (control.selected || control.hovered || !control.quiet ? skin.vaultImportInset : "transparent")
                : control.down || control.selected || control.hovered ? activeTint : control.quiet ? "transparent" : restTint
        border.width: control.visualFocus || !control.quiet ? 1 : 0
        border.color: control.visualFocus || control.selected
            ? (control.coolPalette ? skin.inkDim : control.matte ? skin.vaultImportBrass : skin.gold)
            : control.matte && !control.coolPalette ? skin.vaultImportEdge : skin.edge
        scale: control.down ? 0.97 : 1
        Behavior on color { ColorAnimation { duration: skin.vaultMotionDuration } }
        Behavior on scale { NumberAnimation { duration: skin.vaultMotionDuration; easing.type: Easing.OutCubic } }
    }
}
