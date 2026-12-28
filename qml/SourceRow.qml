import QtQuick
import "AddonClient.js" as AddonClient
import "LanguageFlags.js" as LanguageFlags

// Shared wide source-list columns. The host owns sorting, selection and all side effects.
Item {
    id: row

    property var source: ({})
    property int rowIndex: 0
    property bool headings: false
    property bool episodeSource: false
    property int season: 0
    property bool keyboardSelected: false
    property bool choosingDownload: false
    property bool copyAvailable: true
    property bool copyAlwaysShown: false   // touch has no hover to reveal it
    property bool downloadAvailable: false
    property bool copied: false
    property bool queued: false
    property string note: ""
    property string compatibilityWarning: ""
    property string locationText: ""
    property bool bookSource: false
    property string formatLabel: ""
    property bool stackedMetadata: false
    property bool singleAction: false
    property var metaDetails: []
    property bool metaDetailsBelow: false  // narrow lists: the details get a line of their own
    property bool activationEnabled: true
    // Some lists reserve a separate action (such as Download) for the icon.
    property var rowAction: null
    property string primaryObjectName: "sourcePlay" + suffix
    property string primaryIcon: choosingDownload ? "arrowDown" : "play"
    property string primaryLabel: choosingDownload ? qsTr("Choose source") : qsTr("Play")
    property Component primaryReplacement: null
    // A running download can be cancelled and a finished one deleted right
    // from its source row. Delete asks once: the first tap arms it.
    property bool cancelAvailable: false
    property bool deleteAvailable: false
    property bool deleteArmed: false
    onDeleteAvailableChanged: deleteArmed = false

    // A torrent that can be read without downloading it: play beside the download arrow. Gold is on
    // the one to press first.
    property bool liveAvailable: false
    property bool liveFirst: false
    property bool liveColumn: false      // a singleAction list, headings too, keeps room for the live button
    property string liveLabel: ""
    property string liveIcon: "play"
    signal liveRequested()

    signal activated()
    signal copyRequested()
    signal downloadRequested()
    signal cancelRequested()
    signal deleteRequested()

    readonly property bool revealActions: hover.hovered || keyboardSelected
    readonly property string suffix: "_" + rowIndex
    readonly property string kind: source.vaultLocal ? qsTr("Vault local")
        : source.homeServer ? qsTr("Home server") : String(source.streamKind || "Torrent")
    readonly property bool torrent: kind === "Torrent"
    readonly property string release: bookSource ? String(source.release ?? "")
        : String(source.release || source.title || source.label || source.filename || "-")
    // Stremio's mapper keeps title line one as release and behaviorHints.filename
    // as the selected member. A differing hint alone isn't proof of a series pack.
    readonly property string filename: String(source.filename || "")
    readonly property var explicitEpisodeRange: release.match(/(?:\bEP\.?\s*|E(?=\d))([0-9]{1,4})\s*[-–—~]\s*(?:EP?\.?\s*)?([0-9]{1,4})\b/i)
    readonly property var bookVolumeRange: bookSource ? bookRange(/vol(?:ume)?s?\.?\s*|v\.?\s*/, source.coverageLo, source.coverageHi) : null
    readonly property var bookChapterRange: bookSource && !bookVolumeRange ? bookRange(/ch(?:apter)?s?\.?\s*|c\.?\s*/) : null
    readonly property bool pack: bookSource ? !!(bookVolumeRange || bookChapterRange)
        : episodeSource && torrent && (!!explicitEpisodeRange || AddonClient.isSeasonPack(source, season)
        || (filename.length > 0 && filename !== release && /\b(?:season\s*\d+|s\d{1,2}|all\s+seasons|collection|pack)\b/i.test(release)
            && !/\b(?:s\d{1,2}[ ._-]?e\d+|ep\.?\s*\d+)\b/i.test(release)))
    readonly property var episodeRange: explicitEpisodeRange
        || (pack ? release.match(/(?:^|[\s([])(\d{1,4})\s*[-–—~]\s*(\d{1,4})(?=$|[\s)\]])/) : null)
    readonly property string packText: !pack ? "" : bookSource
        ? (bookVolumeRange ? qsTr("PACK · VOL %1–%2").arg(bookVolumeRange[0]).arg(bookVolumeRange[1])
           : qsTr("PACK · CH %1–%2").arg(bookChapterRange[0]).arg(bookChapterRange[1]))
        : episodeRange && Number(episodeRange[1]) < Number(episodeRange[2])
        ? qsTr("PACK · EP%1–%2").arg(episodeRange[1]).arg(episodeRange[2]) : qsTr("PACK")
    readonly property string provider: String(source.addonName || (torrent ? "" : source.sourceName) || "")
    readonly property string site: {
        let name = String(source.site || source.sourceName || "").replace(/^\s*⚙\uFE0F?\s*/, "").trim()
        if (row.bookSource) return name.toLowerCase() === row.provider.toLowerCase() ? "" : name
        if (!name || /^(?:p2p|torrentio(?:\s+.*)?|\d+p|4k|sd)$/i.test(name)
                || /\.(?:mkv|mp4|avi|m4v|webm|ts)$/i.test(name) || name === provider)
            return torrent && provider ? "EXT" : ""
        return name
    }
    readonly property bool multiSubs: !bookSource && (!!source.multiSubs
        || /\b(?:multi(?:ple)?[ ._-]*sub(?:s|titles?)|msubs)\b/i.test(release + " " + filename + " " + (source.sourceName || "")))
    readonly property var flags: {
        const languages = row.bookSource
            ? LanguageFlags.bookLanguages(source.languages, source.language, release, source.languageFallback)
            : (source.languages || [])
        return [...new Set(languages.map(LanguageFlags.countryForLanguage).filter(Boolean))]
    }
    readonly property string quality: /^(?:2160p|4k|uhd)$/i.test(source.quality) ? "4K"
        : /^(?:1080p|720p)$/i.test(source.quality) ? String(source.quality).toLowerCase() : "SD"
    readonly property string tileText: bookSource ? (formatLabel || bookFormat()) : quality
    readonly property real seeders: torrent && source.seeders !== null && source.seeders !== ""
        && Number.isFinite(Number(source.seeders)) && Number(source.seeders) >= 0 ? Number(source.seeders) : -1
    readonly property string sizeText: {
        if (source.sizeText || source.size) return String(source.sizeText || source.size)
        let bytes = Number(source.sizeBytes)
        if (!Number.isFinite(bytes) || bytes <= 0) return "-"
        const units = ["B", "KB", "MB", "GB", "TB"]
        let unit = 0
        while (bytes >= 1024 && unit < units.length - 1) {
            bytes /= 1024
            ++unit
        }
        return bytes.toLocaleString(Qt.locale(), "f", unit > 0 ? 2 : 0) + " " + units[unit]
    }

    function bookRange(prefix, coverageLo, coverageHi) {
        const pattern = new RegExp("(?:^|[^a-z0-9])(?:" + prefix.source + ")(\\d{1,4})\\s*[-–—~]\\s*(?:"
                                   + prefix.source + ")?(\\d{1,4})(?![a-z0-9])", "i")
        const match = release.match(pattern)
        const lo = Number(match ? match[1] : coverageLo)
        const hi = Number(match ? match[2] : coverageHi)
        return lo > 0 && hi > lo ? [lo, hi] : null
    }
    function bookFormat() {
        const explicit = String(source.format || "").trim().match(/^\.?(CBZ|CBR|EPUB|PDF|MOBI)$/i)
        const file = String(source.filePath || "").match(/\.(CBZ|CBR|EPUB|PDF|MOBI)$/i)
        const named = release.match(/(?:^|[^a-z0-9])(CBZ|CBR|EPUB|PDF|MOBI)(?![a-z0-9])/i)
        const match = explicit || file || named
        return match ? match[1].toUpperCase() : ""
    }

    // Match the mock's 72 | flex | 92 | 96 | 150 grid. At very narrow landscape
    // widths reclaim spare column space without shrinking the action targets.
    readonly property bool narrow: width < 540
    readonly property int padding: narrow ? 10 : 20
    readonly property int qualityWidth: !headings && !tileText && !singleAction ? 0 : narrow ? 60 : 72
    readonly property int sizeWidth: stackedMetadata ? 0 : narrow ? 48 : 92
    readonly property int seedWidth: stackedMetadata ? 0 : narrow ? 60 : 96
    readonly property int rowExtras: (cancelAvailable ? 1 : 0) + (deleteAvailable ? 1 : 0)
        + (liveColumn ? 1 : 0)
    readonly property int actionWidth: (singleAction ? 54 : narrow ? 116 : 150) + rowExtras * (narrow ? 38 : 44)

    implicitHeight: headings ? 30 : Math.max(40, content.implicitHeight) + 22
    height: implicitHeight

    Theme { id: theme }

    component Heading: Text {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        visible: row.headings
        color: theme.inkDimmer
        font.family: theme.ui
        font.pixelSize: 11
        font.weight: Font.DemiBold
        font.letterSpacing: 1.2
    }
    component NumberLabel: Text {
        color: theme.ink
        font.family: theme.ui
        font.pixelSize: 14
        font.features: ({ "tnum": 1 })
        horizontalAlignment: Text.AlignRight
    }
    component MetaLabel: Text {
        height: Math.max(14, implicitHeight)
        color: theme.inkDimmer
        font.family: theme.ui
        font.pixelSize: 12
        textFormat: Text.PlainText
        elide: Text.ElideRight
        verticalAlignment: Text.AlignVCenter
    }

    Rectangle {
        anchors.fill: parent
        color: row.keyboardSelected ? Qt.rgba(0.94, 0.77, 0.29, 0.08)
            : hover.hovered ? Qt.rgba(1, 1, 1, 0.05) : "transparent"
    }
    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: theme.glassSubtle }
    HoverHandler {
        id: hover
        enabled: !row.headings
        cursorShape: row.activationEnabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    }
    MouseArea {
        anchors.fill: parent
        enabled: !row.headings && row.activationEnabled
        onClicked: row.rowAction ? row.rowAction() : row.activated()
    }

    Row {
        anchors.fill: parent
        anchors.leftMargin: row.padding
        anchors.rightMargin: row.padding

        Item {
            width: row.qualityWidth; height: row.height
            Heading { objectName: "sourceQualityHeading"; text: row.bookSource ? qsTr("FORMAT") : qsTr("QUALITY") }
            Rectangle {
                objectName: "sourceQualityTile" + row.suffix
                visible: !row.headings && row.tileText.length > 0
                anchors.verticalCenter: parent.verticalCenter
                width: 56; height: 34; radius: 8
                color: "transparent"; border.width: 1
                border.color: row.quality === "4K" ? theme.gold : theme.edge
                Text {
                    anchors.centerIn: parent
                    text: row.tileText
                    color: row.quality === "4K" ? theme.gold : theme.ink
                    font.family: theme.ui; font.pixelSize: 13
                    font.bold: true; font.letterSpacing: 0.5
                }
            }
        }

        Item {
            width: Math.max(0, parent.width - row.qualityWidth - row.sizeWidth - row.seedWidth - row.actionWidth)
            height: row.height
            Heading { objectName: "sourceReleaseHeading"; text: qsTr("RELEASE") }
            Column {
                id: content
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                visible: !row.headings

                Item {
                    width: parent.width
                    height: Math.max(releaseLabel.implicitHeight, packTag.visible && inlineTag ? packTag.height : 0)
                        + (packTag.visible && !inlineTag ? packTag.height + 3 : 0)
                    readonly property bool inlineTag: releaseLabel.implicitWidth + 8 + packTag.width <= width
                    Text {
                        id: releaseLabel
                        objectName: "sourceReleaseWide" + row.suffix
                        width: parent.inlineTag && packTag.visible ? implicitWidth : parent.width
                        text: row.release
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        color: theme.ink; font.family: theme.ui; font.pixelSize: 14
                    }
                    Rectangle {
                        id: packTag
                        visible: row.pack
                        x: parent.inlineTag ? releaseLabel.width + 8 : 0
                        y: parent.inlineTag ? Math.max(0, (releaseLabel.height - height) / 2) : releaseLabel.height + 3
                        width: packLabel.implicitWidth + 12; height: 18; radius: 4
                        color: Qt.rgba(theme.gold.r, theme.gold.g, theme.gold.b, 0.14)
                        Text {
                            id: packLabel
                            objectName: "sourcePackTag" + row.suffix
                            anchors.centerIn: parent
                            text: row.packText
                            color: theme.gold; font.family: theme.ui; font.pixelSize: 10
                            font.weight: Font.DemiBold; font.letterSpacing: 0.6
                        }
                    }
                }
                Text {
                    objectName: "sourceEpisodeFile" + row.suffix
                    visible: !row.bookSource && row.pack && row.filename.length > 0 && row.filename !== row.release
                    width: parent.width; topPadding: 3
                    text: "↳ " + row.filename
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 13
                }
                Item { height: 6; width: 1 }
                Flow {
                    id: meta
                    objectName: "sourceMeta" + row.suffix
                    width: parent.width
                    spacing: 6
                    MetaLabel {
                        objectName: "sourceProviderWide" + row.suffix
                        width: Math.min(implicitWidth, parent.width)
                        text: [row.provider, row.site, row.torrent ? "" : row.kind].filter(Boolean).join(" · ")
                            + ((row.multiSubs || row.flags.length || row.metaDetails.length && !row.metaDetailsBelow) && (row.provider || row.site || !row.torrent) ? " ·" : "")
                        wrapMode: row.bookSource ? Text.Wrap : Text.NoWrap
                        elide: row.bookSource ? Text.ElideNone : Text.ElideRight
                        visible: text.length > 0
                    }
                    MetaLabel {
                        objectName: "sourceMultiSubs" + row.suffix
                        visible: row.multiSubs
                        text: qsTr("Multi Subs")
                    }
                    Repeater {
                        model: row.flags.slice(0, 4)
                        delegate: TankoyomiFlag {
                            required property string modelData
                            required property int index
                            objectName: "sourceFlag" + row.suffix + "_" + index
                            width: 20; height: 14
                            countryCode: modelData
                        }
                    }
                    MetaLabel {
                        objectName: "sourceMoreLanguages" + row.suffix
                        visible: row.flags.length > 4
                        text: "+" + (row.flags.length - 4)
                        color: theme.inkDim; font.pixelSize: 11; font.weight: Font.DemiBold
                    }
                    Repeater {
                        model: row.metaDetails
                        delegate: MetaLabel {
                            required property string modelData
                            required property int index
                            objectName: "sourceMetaDetail" + row.suffix + "_" + index
                            width: row.metaDetailsBelow ? meta.width : Math.min(implicitWidth, meta.width)
                            text: (row.metaDetailsBelow ? "" : index > 0 || row.flags.length || row.multiSubs ? "· " : "") + modelData
                            wrapMode: Text.Wrap
                            elide: Text.ElideNone
                        }
                    }
                }
                Text {
                    objectName: "sourceBestMatch" + row.suffix
                    visible: row.note.length > 0
                    width: row.bookSource ? parent.width : implicitWidth
                    wrapMode: row.bookSource ? Text.Wrap : Text.NoWrap
                    text: row.note; color: theme.gold; font.family: theme.ui; font.pixelSize: 11
                }
                Text {
                    objectName: "sourceCompatibilityWide" + row.suffix
                    visible: row.compatibilityWarning.length > 0
                    width: parent.width
                    text: row.compatibilityWarning; textFormat: Text.PlainText; wrapMode: Text.Wrap
                    color: "#e6a3a3"; font.family: theme.ui; font.pixelSize: 12
                }
                Text {
                    objectName: "theatreVaultCopyPath" + row.suffix
                    visible: row.locationText.length > 0
                    width: parent.width
                    text: row.locationText; textFormat: Text.PlainText; wrapMode: Text.WrapAnywhere
                    color: theme.inkDim; font.family: theme.ui; font.pixelSize: 12
                }
            }
        }

        Item {
            visible: !row.stackedMetadata
            width: row.sizeWidth; height: row.height
            Heading { objectName: "sourceSizeHeading"; text: qsTr("SIZE"); horizontalAlignment: Text.AlignRight }
            NumberLabel {
                objectName: "sourceSize" + row.suffix
                visible: !row.headings
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                text: row.sizeText
            }
        }
        Item {
            visible: !row.stackedMetadata
            width: row.seedWidth; height: row.height
            Heading { objectName: "sourceSeedersHeading"; text: qsTr("SEEDERS"); horizontalAlignment: Text.AlignRight }
            Row {
                visible: !row.headings
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                spacing: 7
                NumberLabel {
                    objectName: "sourceSeeders" + row.suffix
                    text: row.seeders >= 0 ? row.seeders.toLocaleString(Qt.locale(), "f", 0) : "-"
                }
                Rectangle {
                    objectName: "sourceSeedHealth" + row.suffix
                    visible: row.seeders >= 0
                    anchors.verticalCenter: parent.verticalCenter
                    width: 7; height: 7; radius: 3.5
                    color: row.seeders >= 100 ? theme.vaultHealthy : row.seeders >= 10 ? theme.gold : theme.inkDimmer
                }
            }
        }

        Item {
            width: row.actionWidth; height: row.height
            Item {
                anchors.fill: parent
                visible: !row.headings
                readonly property int gap: row.narrow ? 4 : 10
                GhostAction {
                    objectName: "sourceDownloadWide" + row.suffix
                    anchors.right: copyButton.left; anchors.rightMargin: parent.gap
                    shown: row.downloadAvailable && row.revealActions
                    label: row.queued ? qsTr("Queued") : qsTr("Download")
                    symbol: row.queued ? "check" : "arrowDown"
                    confirmed: row.queued
                    waiting: row.queued
                    onClicked: row.downloadRequested()
                }
                GhostAction {
                    id: cancelButton
                    objectName: "sourceCancel" + row.suffix
                    anchors.right: deleteButton.visible ? deleteButton.left : playButton.left
                    anchors.rightMargin: parent.gap
                    shown: row.cancelAvailable
                    label: qsTr("Cancel download")
                    symbol: "cancel"
                    onClicked: row.cancelRequested()
                }
                GhostAction {
                    id: deleteButton
                    objectName: "sourceDelete" + row.suffix
                    anchors.right: playButton.left; anchors.rightMargin: parent.gap
                    shown: row.deleteAvailable
                    label: row.deleteArmed ? qsTr("Tap again to delete") : qsTr("Delete download")
                    symbol: "trash"
                    confirmed: row.deleteArmed
                    onClicked: {
                        if (!row.deleteArmed) { row.deleteArmed = true; disarm.restart(); return }
                        row.deleteArmed = false
                        row.deleteRequested()
                    }
                    Timer { id: disarm; interval: 3000; onTriggered: row.deleteArmed = false }
                }
                GhostAction {
                    id: copyButton
                    objectName: "sourceCopyWide" + row.suffix
                    anchors.right: playButton.left; anchors.rightMargin: parent.gap
                    shown: row.copyAvailable && (row.copyAlwaysShown || row.revealActions)
                    label: qsTr("Copy link")
                    copyIcon: !row.copied
                    symbol: "check"
                    confirmed: row.copied
                    onClicked: row.copyRequested()
                }
                RoundIconButton {
                    id: liveButton
                    objectName: "sourceLive" + row.suffix
                    visible: row.liveAvailable && playButton.visible
                    focusEnabled: visible && (row.keyboardSelected || playButton.activeFocus || activeFocus)
                    anchors.right: playButton.left; anchors.rightMargin: parent.gap
                    anchors.verticalCenter: parent.verticalCenter
                    implicitHeight: 40
                    marked: row.liveFirst
                    label: row.liveLabel
                    symbol: row.liveIcon
                    onTriggered: row.liveRequested()
                }
                Rectangle {
                    id: playButton
                    objectName: row.primaryObjectName
                    visible: !row.primaryReplacement
                    enabled: row.activationEnabled
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    readonly property bool quiet: liveButton.visible && row.liveFirst
                    width: 40; height: 40; radius: 20
                    color: quiet ? Qt.rgba(1, 1, 1, 0.10) : theme.gold
                    border.width: activeFocus ? 2 : quiet ? 1 : 0
                    border.color: activeFocus ? theme.gold : theme.edge
                    activeFocusOnTab: liveButton.visible && (row.keyboardSelected || liveButton.activeFocus || activeFocus)
                    Keys.onReturnPressed: row.activated()
                    Keys.onEnterPressed: row.activated()
                    MediaControlIcon {
                        anchors.centerIn: parent
                        width: 18; height: 18
                        symbol: row.primaryIcon
                        color: playButton.quiet ? theme.ink : theme.worldTileInk
                    }
                    MouseArea { anchors.fill: parent; onClicked: row.activated() }
                    Accessible.role: Accessible.Button
                    Accessible.name: row.primaryLabel
                    Accessible.onPressAction: if (row.activationEnabled) row.activated()
                }
                Loader {
                    anchors.centerIn: playButton
                    sourceComponent: row.primaryReplacement
                }
            }
        }
    }

    component GhostAction: Rectangle {
        id: action
        property bool shown: false
        property bool confirmed: false
        property bool waiting: false
        property bool copyIcon: false
        property string label: ""
        property string symbol: ""
        signal clicked()

        visible: shown
        anchors.verticalCenter: parent.verticalCenter
        width: 34; height: 34; radius: 17
        color: pointer.containsMouse && !waiting ? theme.glassTint : "transparent"
        border.width: 1; border.color: theme.edge
        MediaControlIcon {
            visible: !action.copyIcon
            anchors.centerIn: parent
            width: 15; height: 15
            symbol: action.symbol
            color: action.confirmed ? theme.gold : pointer.containsMouse ? theme.ink : theme.inkDim
        }
        Text {
            visible: action.copyIcon
            anchors.centerIn: parent
            text: "⧉"
            color: pointer.containsMouse ? theme.ink : theme.inkDim
            font.family: theme.ui; font.pixelSize: 14
        }
        MouseArea {
            id: pointer
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: action.waiting ? Qt.ArrowCursor : Qt.PointingHandCursor
            onClicked: action.clicked()
        }
        Accessible.role: Accessible.Button
        Accessible.name: label
        Accessible.onPressAction: action.clicked()
    }
}
