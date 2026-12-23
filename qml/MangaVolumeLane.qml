pragma ComponentBehavior: Bound
import QtQuick

FocusScope {
    id: lane

    required property string volumeToken
    property string title: ""
    property string chapterStart: ""
    property string chapterEnd: ""
    property string publicationDate: ""
    property string summary: ""
    property string summaryCredit: ""
    property url summarySource
    property url cover
    property string readLabel: qsTr("Read")
    property string downloadLabel: qsTr("Download")
    property bool downloadEnabled: false
    property bool downloaded: false
    property bool cinematicAvailable: false
    property bool continuing: false
    property bool selecting: false
    property bool selected: false
    property bool expanded: false
    property real readFraction: -1
    property string statusText: ""
    property real sideGutter: 0
    readonly property alias keyboardPrimary: readButton

    signal primaryRequested()
    signal downloadRequested()
    signal cinematicRequested()
    signal summaryToggled()

    readonly property real laneWidth: Math.max(0, width - 2 * sideGutter)
    readonly property bool compact: laneWidth < 670
    readonly property real inset: compact ? 16 : 36
    readonly property real coverWidth: compact ? Math.min(100, Math.floor(laneWidth * 0.27)) : 137
    readonly property real coverHeight: Math.round(coverWidth * 1.5)
    readonly property string metadataText: {
        const fields = [qsTr("Volume %1").arg(lane.volumeToken)]
        if (lane.chapterStart.length && lane.chapterEnd.length) {
            const chapters = lane.chapterStart === lane.chapterEnd ? lane.chapterStart
                : lane.chapterStart + "–" + lane.chapterEnd
            fields.push(qsTr("Ch. %1").arg(chapters))
        }
        if (lane.publicationDate.length) fields.push(lane.publicationDate)
        return fields.join("  ·  ")
    }

    implicitHeight: compact ? 38 + Math.max(coverHeight, details.implicitHeight) + actions.height
                            : 48 + Math.max(coverHeight, details.implicitHeight, actions.height)

    Theme { id: theme }

    Item {
        anchors.fill: parent
        anchors.leftMargin: lane.sideGutter
        anchors.rightMargin: lane.sideGutter

    Rectangle { anchors.fill: parent; color: "#29292f" }

    MangaCoverWash {
        anchors.fill: parent
        cover: lane.cover
        coverSize: sharpCover.sourceSize
    }

    Rectangle {
        anchors.fill: parent
        color: "transparent"
        border.width: lane.selected ? 2 : 0
        border.color: theme.gold
    }
    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: theme.edge }

    Rectangle {
        id: coverFrame
        x: lane.inset; y: lane.compact ? 18 : 24
        width: lane.coverWidth; height: lane.coverHeight
        radius: 5; color: "#4b333239"
        Image {
            id: sharpCover
            anchors.fill: parent
            source: lane.cover
            sourceSize: Qt.size(Math.ceil(lane.coverWidth * 1.5), Math.ceil(lane.coverHeight * 1.5))
            asynchronous: true
            fillMode: Image.PreserveAspectFit
        }
        Text {
            anchors.centerIn: parent
            visible: sharpCover.status !== Image.Ready
            text: lane.volumeToken
            font.family: theme.display; font.pixelSize: 32; color: theme.inkDim
        }
        KeyboardAction {
            objectName: "tankobanVolumeCard_" + lane.volumeToken
            anchors.fill: parent
            focusEnabled: false
            focusOnPointer: false
            accessibleName: qsTr("Volume %1").arg(lane.volumeToken)
            onTriggered: lane.primaryRequested()
        }
    }

    Column {
        id: details
        x: coverFrame.x + coverFrame.width + (lane.compact ? 15 : 40)
        y: coverFrame.y
        width: lane.compact ? lane.laneWidth - x - lane.inset : Math.min(660, actions.x - x - 28)
        spacing: lane.compact ? 5 : 8

        Text {
            width: parent.width
            text: lane.metadataText
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            font.family: theme.ui; font.pixelSize: lane.compact ? 12 : 14; font.weight: Font.Bold
            color: "#ffe09b"
        }
        Text {
            visible: lane.title.length > 0
            width: parent.width
            text: lane.title
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            font.family: theme.display; font.pixelSize: lane.compact ? 22 : 32
            color: theme.ink
        }
        Text {
            id: summaryText
            visible: lane.summary.length > 0
            width: parent.width
            text: lane.summary
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            elide: lane.expanded ? Text.ElideNone : Text.ElideRight
            maximumLineCount: lane.expanded ? 2147483647 : lane.compact ? 4 : 3
            lineHeight: lane.compact ? 1.14 : 1.24
            font.family: theme.ui; font.pixelSize: lane.compact ? 14 : 15
            color: theme.ink
        }
        Text {
            visible: summaryText.visible && (summaryText.truncated || lane.expanded || lane.summaryCredit.length > 0)
            text: lane.expanded ? qsTr("Less") : qsTr("Full summary")
            color: "#ffe09b"
            font.family: theme.ui; font.pixelSize: 12; font.weight: Font.Bold
            KeyboardAction {
                anchors.fill: parent
                anchors.margins: -6
                accessibleName: parent.text
                onTriggered: lane.summaryToggled()
            }
        }
        Text {
            width: parent.width
            visible: lane.expanded && lane.summaryCredit.length > 0
            text: lane.summaryCredit
            textFormat: Text.PlainText; wrapMode: Text.Wrap
            color: sourceLink.enabled ? "#ffe09b" : theme.inkDim
            font.family: theme.ui; font.pixelSize: 11
            font.underline: sourceLink.enabled
            KeyboardAction {
                id: sourceLink
                anchors.fill: parent
                enabled: lane.summarySource.toString().length > 0
                accessibleName: lane.summaryCredit
                onTriggered: Qt.openUrlExternally(lane.summarySource)
            }
        }
        Row {
            visible: lane.readFraction >= 0
            spacing: 11
            topPadding: lane.compact ? 7 : 12
            Rectangle {
                width: lane.compact ? 68 : 124; height: 3; radius: 1.5
                anchors.verticalCenter: parent.verticalCenter
                color: "#55dddddd"
                Rectangle {
                    width: parent.width * Math.max(0, lane.readFraction); height: parent.height; radius: 1.5
                    color: theme.gold
                }
            }
            Text {
                text: qsTr("%1% read").arg(Math.round(lane.readFraction * 100))
                color: theme.ink; font.family: theme.ui; font.pixelSize: 12
            }
        }
        Text {
            visible: lane.statusText.length > 0
            width: parent.width
            text: lane.statusText
            color: "#ffe09b"; font.family: theme.ui; font.pixelSize: 12
            wrapMode: Text.Wrap
        }
    }

    Row {
        id: actions
        x: lane.laneWidth - width - lane.inset
        y: lane.compact ? lane.height - height - 20 : Math.round((lane.height - height) / 2)
        spacing: 8

        RoundIconButton {
            id: readButton
            objectName: "tankobanVolumePrimary_" + lane.volumeToken
            implicitHeight: 42; rest: "#8013141a"
            label: qsTr("%1, volume %2").arg(lane.selecting ? (lane.selected ? qsTr("Selected") : qsTr("Select")) : lane.readLabel).arg(lane.volumeToken)
            marked: lane.selecting ? lane.selected : lane.continuing
            symbol: lane.selecting ? "check" : ""
            iconSource: "../assets/icons/comic-book.svg"
            ink: lane.selecting ? Qt.rgba(1, 1, 1, .3) : theme.ink
            onTriggered: lane.primaryRequested()
        }
        RoundIconButton {
            objectName: "tankobanVolumeDownload_" + lane.volumeToken
            visible: !lane.selecting
            implicitHeight: 42; rest: "#8013141a"
            label: qsTr("%1, volume %2").arg(lane.downloadLabel).arg(lane.volumeToken)
            enabled: lane.downloadEnabled
            opacity: enabled || lane.downloaded ? 1 : 0.45
            symbol: lane.downloaded ? "check" : ""
            iconSource: "../assets/icons/lucide/download.svg"
            ink: lane.downloaded ? theme.gold : theme.ink
            onTriggered: lane.downloadRequested()
        }
        RoundIconButton {
            objectName: "tankobanVolumeCinematic_" + lane.volumeToken
            visible: !lane.selecting && lane.cinematicAvailable
            implicitHeight: 42; rest: "#8013141a"
            label: qsTr("Cinematic Reading, volume %1").arg(lane.volumeToken)
            iconSource: "../assets/icons/cinematic-reading.svg"
            onTriggered: lane.cinematicRequested()
        }
    }
    }
}
