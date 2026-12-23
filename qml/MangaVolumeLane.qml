pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects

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

    // A small texture per live delegate, scaled after blur so a wide lane does
    // not allocate a full-size effect target. The sharp cover is independent.
    Item {
        id: artworkWash
        anchors.fill: parent
        clip: true
        readonly property bool softwareRendering: lane.GraphicsInfo.api === GraphicsInfo.Software
        Image {
            id: washImage
            source: lane.cover
            sourceSize: artworkWash.softwareRendering ? Qt.size(12, 16) : sharpCover.sourceSize
            asynchronous: true
            width: 128
            height: 48
            fillMode: Image.Stretch
            visible: artworkWash.softwareRendering
            transform: Scale { xScale: lane.laneWidth / washImage.width; yScale: lane.height / washImage.height }
        }
        MultiEffect {
            id: wash
            source: washImage
            width: 128
            height: 48
            visible: !artworkWash.softwareRendering && washImage.status === Image.Ready
            blurEnabled: true
            blur: 1
            blurMax: 24
            saturation: -0.10
            autoPaddingEnabled: false
            transform: Scale { xScale: lane.laneWidth / wash.width; yScale: lane.height / wash.height }
        }
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "#700b090c" }
                GradientStop { position: 0.32; color: "#d10d0b0e" }
                GradientStop { position: 1; color: "#aa100d10" }
            }
        }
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

    Item {
        id: actions
        width: lane.compact ? lane.laneWidth - 2 * lane.inset : 152
        height: lane.compact || lane.selecting ? readButton.height : readButton.height + 9 + downloadButton.height
        x: lane.laneWidth - width - lane.inset
        y: lane.compact ? lane.height - height - 20 : Math.round((lane.height - height) / 2)

        VaultLibraryButton {
            id: readButton
            objectName: "tankobanVolumePrimary_" + lane.volumeToken
            width: lane.compact && !lane.selecting ? (parent.width - 8) / 2 : parent.width
            height: 40
            text: lane.selecting ? (lane.selected ? qsTr("Selected") : qsTr("Select")) : lane.readLabel
            accessibleName: qsTr("%1, volume %2").arg(text).arg(lane.volumeToken)
            primary: lane.selecting ? lane.selected : lane.continuing
            centerContent: true
            iconPath: lane.selecting || primary ? "" : "../assets/icons/comic-book.svg"
            iconSize: 17
            onClicked: lane.primaryRequested()
            Keys.onReturnPressed: click()
            Keys.onEnterPressed: click()
        }
        VaultLibraryButton {
            id: downloadButton
            objectName: "tankobanVolumeDownload_" + lane.volumeToken
            visible: !lane.selecting
            width: readButton.width
            height: readButton.height
            x: lane.compact ? readButton.width + 8 : 0
            y: lane.compact ? 0 : readButton.height + 9
            text: lane.downloadLabel
            accessibleName: qsTr("%1, volume %2").arg(text).arg(lane.volumeToken)
            centerContent: true
            enabled: lane.downloadEnabled
            opacity: enabled ? 1.0 : 0.8
            iconPath: lane.downloadEnabled ? "../assets/icons/download.svg" : ""
            iconSize: 15
            onClicked: lane.downloadRequested()
            Keys.onReturnPressed: if (enabled) click()
            Keys.onEnterPressed: if (enabled) click()
        }
    }
    }
}
