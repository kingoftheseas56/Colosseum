pragma ComponentBehavior: Bound
import QtQuick
import ".." as Colosseum

// Keep file drops with the shell and uploads with the web page. A drag
// grants a copy or a link only, never permission to remove the source.
DropArea {
    id: area
    required property var deck
    property var entry: deck?.activeEntry || null
    property bool newTab: false
    signal draft(string text)
    anchors.fill: parent
    z: 3
    keys: ["text/uri-list", "text/plain"]
    property string sourceId: ""

    function value(event) {
        if (!deck?.currentCommandSource || !entry || entry.descriptor.providerId !== "browser"
                || !deck.currentCommandSource(entry)
                || (entry.hostWindow ? entry.hostWindow.closingTabs : deck.embeddedConsent || deck.closeQueue.busy)
                || !(event.supportedActions & (Qt.CopyAction | Qt.LinkAction))) return ""
        if (event.hasUrls && event.urls.length !== 1) return ""
        const raw = event.hasUrls ? String(event.urls[0]) : event.hasText ? event.text : ""
        if (!raw || raw.length > 8192 || /[\x00-\x1f\x7f-\x9f\u2028-\u202e\u2066-\u2069]/.test(raw)) return ""
        const text = raw.trim()
        if (/^https?:\/\//i.test(text)) return String(deck.policy.navigationUrl(text))
        if (newTab || event.hasUrls || /^(?:[a-z][\w+.-]*:|[\\/>=])/i.test(text)) return ""
        return text
    }
    onEntered: drag => {
        drag.accepted = !!value(drag)
        sourceId = drag.accepted ? entry.sessionId : ""
    }
    onExited: sourceId = ""
    onDropped: drop => {
        drop.accepted = false
        const text = value(drop)
        const sameTab = entry && sourceId === entry.sessionId
        sourceId = ""
        if (!text || !sameTab) return
        if (newTab) {
            if (!deck.openWebTab(!!entry.descriptor.privateBrowsing, true, text, entry.workspace, entry.hostWindow)) return
        } else draft(text)
        drop.accept(drop.supportedActions & Qt.CopyAction ? Qt.CopyAction : Qt.LinkAction)
    }

    Rectangle {
        anchors.fill: parent
        color: "transparent"
        border.width: 2
        border.color: theme.gold
        radius: 7
        visible: area.containsDrag
        Colosseum.Theme { id: theme }
    }
}
