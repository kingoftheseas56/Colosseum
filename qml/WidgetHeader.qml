// WidgetHeader — the header strip for a world-page widget: title (editorial serif)
// + optional hint + optional "more ›" affordance. Sits directly on the wallpaper (no panel).

import QtQuick

Item {
    id: head

    property string title
    property string textFamily: ""
    property string sub: ""
    property string moreLabel: ""        // optional verb before the chevron (e.g. "Explore")
    property real moreRightInset: 0
    property bool navigable: true        // show the right-aligned nav-in chevron
    property string automationId: ""
    signal moreClicked()

    implicitHeight: Math.max(30, row.implicitHeight, more.visible ? moreRow.implicitHeight : 0)
    width: parent ? parent.width : row.implicitWidth

    Theme { id: theme }
    readonly property bool narrowPortrait: !!(head.Window.window && head.Window.window.narrowPortrait === true)

    Row {
        id: row
        anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
        spacing: 10
        Text {
            // Large Android text: the title yields (elides) before it can run under "more".
            width: Math.min(implicitWidth, Math.max(0, head.width - (more.visible ? more.width + head.moreRightInset + 16 : 0)
                                                     - (subText.visible ? subText.implicitWidth + row.spacing : 0)))
            wrapMode: head.narrowPortrait ? Text.Wrap : Text.NoWrap
            elide: head.narrowPortrait ? Text.ElideNone : Text.ElideRight
            text: head.title; color: theme.ink
            font.family: head.textFamily || theme.display; font.pixelSize: theme.fontSize(22)
            anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            id: subText
            visible: head.sub !== ""
            text: head.sub; color: theme.inkDim
            font.family: theme.ui; font.pixelSize: theme.fontSize(12)
            anchors.verticalCenter: parent.verticalCenter
        }
    }
    // nav-in affordance — a right-aligned serif chevron (ink; gold only on HOVER, keeping gold
    // sparing), optionally led by a verb (moreLabel). The row's own title is the label; the chevron
    // is the consistent "go deeper" cue across every widget. Wrapped in an Item so the fill
    // MouseArea's anchors are legal inside the header.
    Item {
        id: more
        visible: head.navigable
        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
        anchors.rightMargin: head.moreRightInset
        implicitWidth: moreRow.implicitWidth; implicitHeight: Math.max(30, moreRow.implicitHeight)
        Row {
            id: moreRow
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            Text {
                visible: head.moreLabel !== ""
                text: head.moreLabel
                color: input.interactionActive ? theme.gold : theme.ink
                font.family: head.textFamily || theme.display; font.pixelSize: theme.fontSize(17)
                anchors.verticalCenter: parent.verticalCenter
                Behavior on color { ColorAnimation { duration: 120 } }
            }
            Text {
                text: "›"
                color: input.interactionActive ? theme.gold : theme.inkDim
                font.family: theme.display; font.pixelSize: theme.fontSize(22)
                anchors.verticalCenter: parent.verticalCenter
                Behavior on color { ColorAnimation { duration: 120 } }
            }
        }
        KeyboardAction {
            id: input
            objectName: head.automationId.length > 0 ? head.automationId : ""
            anchors.fill: parent
            anchors.margins: -8
            accessibleName: head.moreLabel !== "" ? head.moreLabel + " " + head.title : "Open " + head.title
            focusRadius: 7
            // A row's header link is reached by Up from its own row, never by Down (the mock's rule;
            // otherwise the right-aligned links formed a column the arrows ran along, skipping rows).
            readonly property bool keyboardHeaderLink: true
            readonly property Item keyboardHeaderRow: head.parent
            onTriggered: head.moreClicked()
        }
    }
}
