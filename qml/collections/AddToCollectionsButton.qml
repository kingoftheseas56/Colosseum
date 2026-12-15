import QtQuick
import QtQuick.Window
import QtQuick.Controls.Basic
import ".."

Rectangle {
    id: root
    AdaptiveLayout {
        id: touchMetrics
        androidHost: Qt.platform.os === "android" || !!(root.Window.window && root.Window.window.androidHost === true)
    }
    objectName: "addToCollectionsButton"
    property var reference: ({})
    property string labelText: qsTr("Add to Collections")
    property bool quiet: false
    property bool iconOnly: false
    property int horizontalInset: 17
    property Item pointerFocusReturnItem: null
    readonly property var resolution: typeof CollectionsIdentity !== "undefined"
        ? CollectionsIdentity.collectionReference(root.reference)
        : ({ok:false, error:qsTr("Collections are not available in this window.")})
    readonly property bool available: !!resolution.ok
    readonly property int membershipCount: {
        if (typeof NamedCollections === "undefined" || !NamedCollections || !root.available) return 0
        NamedCollections.revision
        return NamedCollections.memberships(root.resolution.reference.key).length
    }
    readonly property real labeledWidth: label.implicitWidth + 2 * root.horizontalInset + 28
    implicitWidth: root.iconOnly ? 34 : root.labeledWidth
    implicitHeight: root.iconOnly ? 34 : 42
    radius: 11
    color: action.interactionActive ? Qt.rgba(1, 1, 1, 0.10) : quiet ? "transparent" : Qt.rgba(1, 1, 1, 0.05)
    border.width: quiet ? 0 : 1
    border.color: theme.edge
    Theme { id: theme }

    CollectionIcon {
        x: root.iconOnly ? (root.width - width) / 2 : root.horizontalInset
        anchors.verticalCenter: parent.verticalCenter
        width: 18; height: 18
        name: root.membershipCount > 0 ? "check" : "collections"
        strokeColor: root.membershipCount > 0 ? theme.gold : root.available ? theme.ink : theme.inkDimmer
    }
    Text {
        id: label
        objectName: root.objectName + "Caption"
        x: root.horizontalInset + 26
        anchors.verticalCenter: parent.verticalCenter
        visible: !root.iconOnly
        text: root.labelText
        color: root.available ? theme.ink : theme.inkDimmer
        font.family: theme.ui
        font.pixelSize: 15
        font.weight: Font.DemiBold
        textFormat: Text.PlainText
    }
    HoverHandler { cursorShape: root.available ? Qt.PointingHandCursor : Qt.ArrowCursor }
    KeyboardAction {
        id: action
        objectName: root.objectName + "Action"
        anchors.fill: parent
        anchors.leftMargin: -touchMetrics.targetInset(parent.width)
        anchors.rightMargin: -touchMetrics.targetInset(parent.width)
        anchors.topMargin: -touchMetrics.targetInset(parent.height)
        anchors.bottomMargin: -touchMetrics.targetInset(parent.height)
        enabled: root.available
        pointerFocusTarget: root.pointerFocusReturnItem
        focusEnabled: root.visible && root.enabled && root.available
        accessibleName: root.labelText
        accessibleDescription: !root.available ? root.resolution.error
            : root.membershipCount ? qsTr("In %1 collections").arg(root.membershipCount) : ""
        focusRadius: root.radius
        onTriggered: {
            const window = root.Window.window
            if (window && typeof window.openNamedCollectionsPicker === "function") {
                const returnItem = activationFocusReason === Qt.MouseFocusReason && root.pointerFocusReturnItem
                    ? root.pointerFocusReturnItem : action;
                window.openNamedCollectionsPicker(root.resolution.reference, returnItem);
            }
        }
    }
}
