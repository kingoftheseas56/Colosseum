// Qt exposes the grant but no public live indicator for a capture. Keep the
// exit visible until the owning document is replaced or its tab closes.
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import ".." as Colosseum
import "../account" as Account

Rectangle {
    id: banner
    required property var strip
    readonly property var source: {
        const owner = strip.ownerEntry
        const deck = strip.deck
        if (!owner || !deck?.sessions || strip.privateMode) return null
        if (owner.browser?.screenAccessOrigin || owner.browser?.screenRequestOpen) return owner
        deck.sessions.revision
        for (const entry of Object.values(deck.entries || {})) {
            if (entry?.hostWindow === strip.windowHost && !entry.retiring
                    && entry.browser?.screenAccessOrigin) return entry
        }
        return null
    }
    readonly property bool shown: !!source
    readonly property bool here: shown && source === strip.ownerEntry
    readonly property bool awaiting: !!(here && source.browser?.screenRequestOpen && !source.browser.screenAccessOrigin)
    visible: shown
    implicitHeight: 38
    color: awaiting ? "#223146" : "#402329"
    Colosseum.Theme { id: theme }
    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 8
        spacing: 8
        Text {
            objectName: "feriaScreenAccessNotice"
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            text: banner.awaiting
                ? qsTr("Ready for one screen request · Start sharing in the page within two minutes.")
                : qsTr("Screen access allowed · %1").arg(banner.source?.browser?.screenAccessOrigin || "")
            textFormat: Text.PlainText
            color: theme.ink
            elide: Text.ElideMiddle
            font.family: theme.ui
            font.pixelSize: 13
        }
        Account.AccountButton {
            objectName: "feriaScreenAccessAction"
            text: banner.awaiting ? qsTr("Cancel") : banner.here ? qsTr("Close tab") : qsTr("Show tab")
            implicitHeight: 32
            implicitWidth: contentItem.implicitWidth + 24
            enabled: !!banner.source && !banner.source.closePending && !banner.source.closeConsent
            property string pressedId: ""
            property string pressedAction: ""
            onPressed: {
                pressedId = banner.source?.sessionId || ""
                pressedAction = text
            }
            onClicked: {
                if (!pressedId || pressedId !== banner.source?.sessionId || pressedAction !== text) return
                if (banner.awaiting) banner.source.browser.browserRequests.screenAccess.withdraw()
                else if (banner.here) banner.strip.deck.closePage(pressedId)
                else banner.strip.selectTab(pressedId)
            }
        }
    }
}
