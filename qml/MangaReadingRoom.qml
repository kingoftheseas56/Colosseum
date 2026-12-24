// The series masthead and volume catalogue share one scrollable surface.
pragma ComponentBehavior: Bound
import QtQuick
import "vinyl" as Vinyl

Item {
    id: root
    objectName: "mangaReadingRoom"

    property Item backdrop
    property string seriesId: ""
    property string seriesTitle: ""
    property string malId: ""
    property string primaryAction: "open"
    property string banner: ""
    property string cover: ""
    property string author: ""
    property string status: ""
    property int year: 0
    property string synopsis: ""
    property string errorText: ""
    property var genres: []
    property real score: 0
    property var collectionEntry: null
    property var chapterLanguages: []
    property int chapterCount: 0
    property var service: null
    property var progress: null
    property var downloader: null
    property var volumeMetadata: ({})
    property var vaultVolumeSources: ({})
    property bool vaultFilesAvailable: false
    property string pendingReadVolumeId: ""
    property bool synopsisExpanded: false
    property bool downloadedAvailable: false
    property bool seeDownloaded: false
    property var downloadedVolumeRows: []
    property string downloadedEmptyText: ""
    property string downloadedSwitchText: ""

    property alias library: tankLib
    readonly property Item keyboardHeader: tankLib.catalogueHeaderItem
    readonly property real contentHeight: tankLib.catalogueContentHeight
    readonly property bool scrollsContent: contentHeight > height
    readonly property string continueText: {
        if (tankLib.continueVolumeId.length && tankLib.currentNumber > 0)
            return qsTr("Continue Vol. %1").arg(tankLib.currentNumber)
        if (root.primaryAction === "search") return qsTr("Search Nyaa")
        return qsTr("Read")
    }

    signal seeDownloadedToggled()
    signal backRequested()
    signal minimizeRequested()
    signal fullscreenRequested()
    signal closeRequested()
    property bool cinematicAvailable: false
    signal cinematicRequested()
    signal cinematicVolumeRequested(string volumeId)
    property var sourcePicker: null
    signal primaryRequested()
    signal readVolumeRequested(string volumeId)
    signal sourcesRequested(var context)
    signal batchRequested(var numbers, string label)
    signal chapterModeRequested()
    signal vaultFilesRequested()

    Theme { id: theme }

    Vinyl.VinylBackdrop {
        anchors.fill: parent
        source: root.banner || root.cover
    }

    MangaTankobanLibrary {
        id: tankLib
        anchors.fill: parent
        objectName: "readingRoomLibrary"
        volumeLaneMode: true
        volumeMetadata: root.volumeMetadata
        vaultVolumeSources: root.vaultVolumeSources
        vaultFilesAvailable: root.vaultFilesAvailable
        seriesId: root.seriesId
        seriesTitle: root.seriesTitle
        service: root.service
        progress: root.progress
        downloader: root.downloader
        pendingReadVolumeId: root.pendingReadVolumeId
        downloadedOnly: root.seeDownloaded
        downloadedVolumeRows: root.downloadedVolumeRows
        onVaultFilesRequested: root.vaultFilesRequested()
        onReadVolumeRequested: volumeId => root.readVolumeRequested(volumeId)
        sourcePicker: root.sourcePicker
        cinematicAvailable: root.cinematicAvailable
        onCinematicVolumeRequested: volumeId => root.cinematicVolumeRequested(volumeId)
        onSourcesRequested: context => root.sourcesRequested(context)
        onBatchRequested: (numbers, label) => root.batchRequested(numbers, label)

        catalogueHeader: Component {
            MangaSeriesSharedHeader {
                tankobanMode: true
                seriesTitle: root.seriesTitle
                banner: root.banner
                cover: root.cover
                author: root.author
                status: root.status
                year: root.year
                score: root.score
                synopsis: root.synopsis
                collectionEntry: root.collectionEntry
                chapterLanguages: root.chapterLanguages
                chapterCount: root.chapterCount
                selectedChapterLanguage: "en"
                volumeCount: tankLib.catalogueRows.length
                primaryLabel: root.continueText
                downloadedAvailable: root.downloadedAvailable
                seeDownloaded: root.seeDownloaded
                onBackRequested: root.backRequested()
                onMinimizeRequested: root.minimizeRequested()
                onFullscreenRequested: root.fullscreenRequested()
                onCloseRequested: root.closeRequested()
                onPrimaryRequested: root.primaryRequested()
                cinematicAvailable: root.cinematicAvailable
                onCinematicRequested: root.cinematicRequested()
                onChapterRequested: root.chapterModeRequested()
                onSeeDownloadedToggled: root.seeDownloadedToggled()
            }
        }
        catalogueEmpty: Component {
            Item {
                objectName: "mangaDownloadedVolumesEmpty"
                implicitHeight: root.downloadedEmptyText.length ? emptyMessage.implicitHeight + 40 : 0
                height: implicitHeight
                Column {
                    id: emptyMessage
                    visible: root.downloadedEmptyText.length > 0
                    width: Math.max(0, Math.min(parent.width - 32, 420))
                    anchors.centerIn: parent
                    spacing: 12
                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        text: root.downloadedEmptyText
                        color: theme.inkDim; font.family: theme.ui; font.pixelSize: 14
                    }
                    VaultLibraryButton {
                        visible: root.downloadedSwitchText.length > 0
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: root.downloadedSwitchText
                        onClicked: root.chapterModeRequested()
                    }
                }
            }
        }
    }

    Rectangle {
        visible: root.errorText.length > 0
        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
        height: 34
        color: Qt.rgba(0.08, 0.04, 0.05, 0.92)
        Text {
            anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12
            verticalAlignment: Text.AlignVCenter
            text: root.errorText; color: "#e6a3a3"; font.family: theme.ui; font.pixelSize: 12
            elide: Text.ElideRight; maximumLineCount: 1
        }
    }
}
