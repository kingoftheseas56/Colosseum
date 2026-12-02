// The Hall of Universes bar, restored from the Hall's original Ledger Stack.
import QtQuick

Item {
    id: bar

    property var entry: ({})
    property int numeral: 0
    property bool open: false
    property bool keyboardSelected: false
    property color baseColor: "#14161d"
    property bool artActive: true
    property bool artRequested: false
    onArtActiveChanged: if (artActive) artRequested = true
    Component.onCompleted: if (artActive) artRequested = true

    readonly property int restHeight: 64
    readonly property int openHeight: 176
    readonly property bool compact: width < 550
    readonly property bool reducedMotion: !!(Window.window && Window.window["reducedMotion"] === true)
    readonly property string plateNumber: (numeral < 9 ? "0" : "") + (numeral + 1)

    function ledgerMarkup(chips) {
        return (chips || []).map(chip => {
            const text = String(chip.t || "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
            const firstSpace = text.indexOf(" ")
            const first = firstSpace < 0 ? text : text.substring(0, firstSpace)
            if (!text.length) return ""
            if (!/^\d/.test(first)) return "<font color='#c9c8d0'>" + text + "</font>"
            return "<b><font color='#f7f7f5'>" + first + "</font></b> <font color='#c9c8d0'>"
                + text.substring(first.length).trim() + "</font>"
        }).filter(Boolean)
          .join("<font color='#8b8a94'>   ·   </font>")
    }
    Accessible.role: Accessible.Button
    Accessible.name: String(entry.name || "")
    Accessible.onPressAction: if (bar.enabled && bar.visible) bar.activated()
    signal hoverEntered()
    signal hoverExited()
    signal activated()

    width: parent ? parent.width : 0
    height: bar.open ? bar.openHeight : bar.restHeight
    Behavior on height {
        enabled: !bar.reducedMotion
        NumberAnimation { duration: 340; easing.type: Easing.OutCubic }
    }

    Theme { id: theme }

    Rectangle {
        anchors.fill: parent
        radius: 14; clip: true
        color: bar.baseColor
        border.width: 1
        border.color: bar.open ? Qt.rgba(0.94, 0.77, 0.29, 0.65)
                               : Qt.rgba(0.97, 0.97, 0.96, 0.10)
        Behavior on border.color {
            enabled: !bar.reducedMotion
            ColorAnimation { duration: 240 }
        }

        // the world's art, washed dark so the type carries the bar
        Image {
            objectName: "universeLedgerArt"
            anchors.fill: parent
            property string readySource: ""
            onStatusChanged: if (status === Image.Ready) readySource = String(source)
            source: bar.artRequested && (bar.visible || readySource === String(bar.entry.banner || ""))
                ? (bar.entry.banner || "") : ""
            asynchronous: true
            cache: true
            sourceSize.width: 1600
            fillMode: Image.PreserveAspectCrop
            opacity: status === Image.Ready ? (bar.open ? 0.55 : 0.30) : 0
            Behavior on opacity {
                enabled: !bar.reducedMotion
                NumberAnimation { duration: 300 }
            }
        }
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.74) }
                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, bar.open ? 0.45 : 0.28) }
            }
        }

        // ---- title row (always level, always present) ----
        Item {
            anchors.left: parent.left; anchors.right: parent.right
            anchors.top: parent.top
            height: bar.restHeight
            Text {   // the index numeral — library plate
                id: plate
                anchors.left: parent.left; anchors.leftMargin: 22
                anchors.verticalCenter: parent.verticalCenter
                text: bar.plateNumber
                color: Qt.rgba(0.94, 0.77, 0.29, 0.8)
                font.family: theme.display; font.pixelSize: 14; font.italic: true
            }
            Text {
                objectName: "universeLedgerName"
                anchors.left: plate.right
                anchors.leftMargin: 18
                anchors.right: parent.right
                anchors.rightMargin: bar.open && !bar.compact ? enterRow.width + 40 : 22
                anchors.verticalCenter: parent.verticalCenter
                text: bar.entry.name || ""
                color: theme.ink
                font.family: theme.display; font.pixelSize: bar.compact ? 19 : 21
                elide: Text.ElideRight
            }
        }

        Row {
            id: enterRow
            objectName: "universeLedgerEnter"
            anchors.right: parent.right
            anchors.rightMargin: 22
            y: bar.compact ? bar.openHeight - height - 8 : (bar.restHeight - height) / 2
            spacing: 8
            opacity: bar.open ? 1 : 0
            Behavior on opacity {
                enabled: !bar.reducedMotion
                NumberAnimation { duration: 250 }
            }
            Text {
                text: qsTr("Enter the universe")
                color: theme.ink
                font.family: theme.ui
                font.pixelSize: 13
                font.weight: Font.DemiBold
            }
            Text { text: "→"; color: theme.gold; font.pixelSize: 14 }
        }

        Column {
            anchors.left: parent.left
            anchors.leftMargin: 68
            anchors.right: parent.right
            anchors.rightMargin: 24
            y: bar.restHeight
            spacing: bar.compact ? 5 : 8
            opacity: bar.open ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity {
                enabled: !bar.reducedMotion
                NumberAnimation { duration: 260 }
            }
            Text {
                text: qsTr("UNIVERSE  ·  %1").arg(bar.plateNumber)
                color: theme.gold
                font.family: theme.ui
                font.pixelSize: 10
                font.letterSpacing: 3
            }
            Text {
                objectName: "universeLedgerBlurb"
                width: parent.width
                text: bar.entry.blurb || ""
                textFormat: Text.PlainText
                visible: text.length > 0
                color: theme.inkDim
                font.family: theme.ui
                font.pixelSize: 13
                lineHeight: bar.compact ? 1.25 : 1.4
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }
            Text {
                objectName: "universeLedgerMedia"
                width: parent.width
                text: bar.ledgerMarkup(bar.entry.chips)
                textFormat: Text.StyledText
                visible: text.length > 0
                font.family: theme.ui
                font.pixelSize: 13
                elide: Text.ElideRight
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onEntered: bar.hoverEntered()
        onExited: bar.hoverExited()
        onClicked: bar.activated()
    }

    FocusRing {
        anchors.fill: parent
        radius: 14
        shown: bar.keyboardSelected
    }
}
