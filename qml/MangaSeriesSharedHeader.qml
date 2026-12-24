import QtQuick
import QtQuick.Controls
import QtQuick.Controls.impl
import QtQuick.Effects
import QtQuick.Window
import "vinyl" as Vinyl
import "collections" as CollectionsUi
import "CollectionsReferences.js" as CollectionsReferences

Item {
    id: root
    objectName: "mangaSeriesSharedHeader"
    AdaptiveLayout {
        id: adaptive
        androidHost: Qt.platform.os === "android" || !!(root.Window.window && root.Window.window.androidHost === true)
        viewportWidth: root.Window.window ? root.Window.window.width : root.width
        viewportHeight: root.Window.window ? root.Window.window.height : root.height
    }
    readonly property bool phoneNarrow: width < 760
    readonly property bool narrowPortrait: phoneNarrow
    readonly property real contentMargin: phoneNarrow ? 16 : theme.margin
    property string primaryLabel: ""
    property int volumeCount: 0
    property int chapterCount: 0
    signal primaryRequested()
    property bool cinematicAvailable: false
    signal cinematicRequested()
    readonly property alias keyboardPrimary: primary
    height: chrome.height + hero.height + switchArea.height
    property bool tankobanMode: true
    property bool comic: false                 // Issues come first, then Collected Editions
    property var collectionReference: null
    property var titleNavigator: null
    property bool allowTankobanMode: true
    property string publicationLabel: "Manga"
    property string seriesTitle: ""
    property string banner: ""
    property string cover: ""
    property string author: ""
    property string status: ""
    property int year: 0
    property real score: 0
    property string synopsis: ""
    property var collectionEntry: null
    property var chapterLanguages: []
    property string selectedChapterLanguage: "en"
    property bool hasSeriesLanguageOverride: false
    // See downloaded: shown only when this series has downloads; the page owns the filter.
    property bool downloadedAvailable: false
    property bool seeDownloaded: false
    readonly property real modeSwitchX: modeSwitch.x
    readonly property real modeSwitchY: switchArea.y + modeSwitch.y
    readonly property real modeSwitchWidth: modeSwitch.width
    readonly property bool libraryAvailable: root.collectionEntry !== null && typeof Collection !== "undefined" && root.collectionEntry.id !== undefined && String(root.collectionEntry.id).length > 0
    readonly property bool librarySaved: root.libraryAvailable ? (Collection.revision, Collection.has("tankoban", String(root.collectionEntry.id))) : false
    readonly property real libraryX: identity.x + actions.x + libraryButton.x
    readonly property real libraryY: hero.y + identity.y + actions.y + libraryButton.y
    signal backRequested()
    signal minimizeRequested()
    signal fullscreenRequested()
    signal closeRequested()
    signal tankobanRequested()
    signal chapterRequested()
    signal chapterLanguageRequested(string code)
    signal chapterDefaultLanguageRequested()
    signal languageSettingsRequested()
    signal seeDownloadedToggled()

    function languageIndex(code) {
        var wanted = String(code || "en")
        for (var i = 0; i < root.chapterLanguages.length; ++i)
            if (String(root.chapterLanguages[i].code || "") === wanted) return i
        return -1
    }

    function toggleLibrary() {
        if (!root.libraryAvailable) return
        var id = String(root.collectionEntry.id)
        if (root.librarySaved) Collection.remove("tankoban", id)
        else Collection.add("tankoban", root.collectionEntry)
    }

    Theme { id: theme }


    Item {
        id: chrome
        anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
        height: 58; z: 20
        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(.02, .025, .035, .90)
            border.width: 1; border.color: Qt.rgba(1,1,1,.06)
        }
        BackAction {
            id: sharedHeaderBack
            objectName: root.tankobanMode ? "tankobanReadingRoomBack" : "mangaChapterSeriesBack"
            x: root.contentMargin
            anchors.verticalCenter: parent.verticalCenter
            activeFocusOnTab: true
            onTriggered: root.backRequested()
        }
        Text {
            anchors.centerIn: parent
            visible: adaptive.androidHost || root.width >= 520
            text: "Tankoban"
            color: "#deddd8"
            font.family: theme.ui; font.pixelSize: 15; font.weight: Font.DemiBold
        }
        Row {
            visible: !adaptive.androidHost
            anchors.right: parent.right; anchors.rightMargin: root.contentMargin
            anchors.verticalCenter: parent.verticalCenter; spacing: 8
            Item {
                width: 36; height: 36; activeFocusOnTab: true
                Accessible.role: Accessible.Button; Accessible.name: "Minimize window"
                Image { anchors.centerIn: parent; width: 20; height: 20; source: "../assets/icons/minimize.svg"; opacity: minMa.containsMouse ? 1 : .72 }
                MouseArea { id: minMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.minimizeRequested() }
                Keys.onReturnPressed: root.minimizeRequested(); Keys.onEnterPressed: root.minimizeRequested()
            }
            Item {
                width: 36; height: 36; activeFocusOnTab: true
                Accessible.role: Accessible.Button; Accessible.name: "Toggle full screen"
                Image {
                    anchors.centerIn: parent; width: 20; height: 20
                    source: (typeof WindowMode !== "undefined" && WindowMode.shellWindowed)
                        ? "../assets/icons/fullscreen.svg" : "../assets/icons/fullscreen-exit.svg"
                    opacity: fullMa.containsMouse ? 1 : .72
                }
                MouseArea { id: fullMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.fullscreenRequested() }
                Keys.onReturnPressed: root.fullscreenRequested(); Keys.onEnterPressed: root.fullscreenRequested()
            }
            Item {
                width: 36; height: 36; activeFocusOnTab: true
                Accessible.role: Accessible.Button; Accessible.name: "Close series view"
                Image { anchors.centerIn: parent; width: 20; height: 20; source: "../assets/icons/power.svg"; opacity: closeMa.containsMouse ? 1 : .72 }
                MouseArea { id: closeMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.closeRequested() }
                Keys.onReturnPressed: root.closeRequested(); Keys.onEnterPressed: root.closeRequested()
            }
        }
    }

    component Action: KeyboardAction {
        id: action
        property string label
        property url picture                    // a symbol instead of the words, which then show on hover
        readonly property bool pictured: String(picture).length > 0
        property bool highlighted: false
        accessibleName: label
        height: 42
        width: pictured ? 42 : Math.min(root.width - root.contentMargin * 2, caption.implicitWidth + 26)
        Rectangle {
            anchors.fill: parent
            radius: 10
            color: parent.highlighted ? theme.gold : parent.interactionActive ? theme.glassHi : "#a013141a"
            border.color: parent.highlighted ? "transparent" : theme.edge
        }
        Text {
            id: caption
            visible: !action.pictured
            anchors.centerIn: parent
            width: Math.min(implicitWidth, parent.width - 16)
            text: parent.label
            color: parent.highlighted ? "#191407" : theme.ink
            font.family: theme.ui; font.pixelSize: 13; font.weight: Font.DemiBold
            elide: Text.ElideRight
        }
        IconImage {
            visible: action.pictured
            anchors.centerIn: parent
            width: 19; height: 19; sourceSize: Qt.size(38, 38)
            source: action.picture
            color: action.highlighted ? "#191407" : theme.ink
        }
        ToolTip.visible: action.pictured && hovered
        ToolTip.delay: 600
        ToolTip.text: accessibleName
    }
    Item {
        id: hero
        y: chrome.height
        width: parent.width
        height: identity.height + (root.phoneNarrow ? 68 : 84)
        clip: true
        Rectangle { anchors.fill: parent; color: "#0b0c10" }
        Vinyl.VinylHeroImage {
            id: heroArt
            property bool failed: false
            // No wide art worth showing: the cover fills the back as colour and stands sharp in front.
            readonly property bool artless: failed || !root.banner || root.banner === root.cover
            source: artless ? root.cover : root.banner
            onStatusChanged: if (status === Image.Error) failed = true
            Connections { target: root; function onBannerChanged() { heroArt.failed = false } }
            sourceSize.width: 1920
            asynchronous: true
            focalX: root.phoneNarrow ? 0.43 : 0.22
            layer.enabled: artless && GraphicsInfo.api !== GraphicsInfo.Software
            layer.effect: MultiEffect { blurEnabled: true; blur: 1; blurMax: 64; autoPaddingEnabled: false }
        }
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "#f208090c" }
                GradientStop { position: 0.32; color: "#c708090c" }
                GradientStop { position: 0.78; color: root.phoneNarrow ? "#8008090c" : "#1a08090c" }
            }
        }
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.42; color: "transparent" }
                GradientStop { position: 1; color: "#9e090a0f" }
            }
        }
        Image {
            id: sharpCover
            objectName: "mangaHeroCover"
            visible: heroArt.artless && !root.phoneNarrow && status === Image.Ready
            anchors.right: parent.right; anchors.rightMargin: root.contentMargin
            anchors.verticalCenter: parent.verticalCenter
            height: parent.height - 56; width: height * 2 / 3
            source: heroArt.artless ? root.cover : ""
            sourceSize.height: 640
            asynchronous: true; fillMode: Image.PreserveAspectFit
        }
        Column {
            id: identity
            x: root.contentMargin
            width: parent.width - 2*x
            anchors.verticalCenter: parent.verticalCenter
            spacing: root.phoneNarrow ? 10 : 14
            Text {
                width: parent.width
                text: [root.publicationLabel,root.year || "",root.status].filter(Boolean).join("    /    ").toUpperCase()
                font.family: theme.ui; font.letterSpacing: 1.6; font.pixelSize: 11; font.bold: true
                color: theme.gold; elide: Text.ElideRight
            }
            Text {
                id: titleText
                width: root.phoneNarrow ? parent.width : Math.min(parent.width * .8,
                    sharpCover.visible ? parent.width - sharpCover.width - 32 : parent.width)
                text: root.seriesTitle; textFormat: Text.PlainText
                font.family: theme.display; font.pixelSize: Math.min(124, Math.max(48,root.width*.08))
                minimumPixelSize: root.phoneNarrow ? 26 : 38
                fontSizeMode: Text.HorizontalFit; wrapMode: Text.Wrap; maximumLineCount: 2
                elide: Text.ElideRight; color: theme.ink
            }
            Flow {
                id: credits
                width: parent.width
                visible: !!root.author || root.score > 0 || root.volumeCount > 0
                spacing: root.phoneNarrow ? 12 : 20
                Text {
                    visible: !!text
                    width: Math.min(implicitWidth, credits.width)
                    height: Math.max(26, implicitHeight)
                    verticalAlignment: Text.AlignVCenter
                    text: root.author; textFormat: Text.PlainText; wrapMode: Text.Wrap
                    font.family: theme.ui; font.pixelSize: 14; color: theme.ink
                }
                Row {
                    visible: root.score > 0
                    spacing: 6
                    Image {
                        objectName: "mangaMyAnimeListMark"
                        source: "../assets/icons/trackers/myanimelist.svg"
                        sourceSize: Qt.size(64, 64)
                        width: 26; height: 26
                        Accessible.name: qsTr("MyAnimeList rating")
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.score.toFixed(2)
                        font.family: theme.ui; font.pixelSize: 14; color: theme.ink
                    }
                }
                Row {
                    visible: root.volumeCount > 0 && !root.comic
                    spacing: 6; height: 26
                    Image {
                        anchors.verticalCenter: parent.verticalCenter
                        source: "../assets/icons/books.svg"
                        sourceSize: Qt.size(40, 40)
                        width: 16; height: 16
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: qsTr("%1 volumes").arg(root.volumeCount)
                        font.family: theme.ui; font.pixelSize: 14; color: theme.ink
                    }
                }
            }
            Flow {
                id: actions
                objectName: "mangaSeriesHeaderActions"
                width: parent.width; spacing: 8
                Action {
                    id: primary
                    objectName: root.tankobanMode ? "mangaVolumePrimary" : "mangaChapterContinueKeyboardAction"
                    visible: !!root.primaryLabel
                    label: root.primaryLabel; highlighted: true
                    onTriggered: root.primaryRequested()
                }
                Action {
                    objectName: "mangaCinematicReading"
                    visible: root.cinematicAvailable && primary.visible
                    label: qsTr("Cinematic Reading")
                    picture: "../assets/icons/cinematic-reading.svg"
                    onTriggered: root.cinematicRequested()
                }
                Action {
                    id: libraryButton
                    objectName: "mangaSeriesLibraryButton"
                    visible: root.libraryAvailable
                    label: root.librarySaved ? qsTr("In Library") : qsTr("+ Library")
                    picture: root.librarySaved ? "../assets/icons/lucide/bookmark-check.svg" : "../assets/icons/lucide/bookmark-plus.svg"
                    onTriggered: root.toggleLibrary()
                }
                CollectionsUi.AddToCollectionsButton {
                    objectName: "mangaAddToCollections"
                    iconOnly: true; width: 42; height: 42
                    reference: root.collectionReference || CollectionsReferences.manga(root.collectionEntry,root.author,root.year)
                }
                Action {
                    visible: !!root.synopsis
                    label: qsTr("About")
                    picture: "../assets/icons/lucide/info.svg"
                    onTriggered: about.open()
                }
                Action {
                    objectName: "mangaSeeDownloaded"
                    visible: root.downloadedAvailable
                    highlighted: root.seeDownloaded
                    label: root.seeDownloaded ? qsTr("Showing downloaded") : qsTr("See downloaded")
                    picture: "../assets/icons/lucide/folder-open.svg"
                    onTriggered: root.seeDownloadedToggled()
                }
            }
        }
    }
    Popup {
        id: about
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(580, root.width - 32)
        height: Math.min((root.Window.window?.height || 720) * .7, aboutText.implicitHeight + 48)
        modal: true; padding: 20
        background: Rectangle { radius: 14; color: "#15161c"; border.color: theme.edge }
        contentItem: Flickable {
            clip: true; contentWidth: width; contentHeight: aboutText.implicitHeight
            Text {
                id: aboutText
                width: parent.width; text: root.synopsis; textFormat: Text.PlainText
                color: theme.ink; wrapMode: Text.Wrap; font.family: theme.ui; font.pixelSize: 15
            }
        }
    }
    Item {
        id: switchArea
        y: hero.y + hero.height
        width: parent.width
        height: modeSwitch.visible ? 78 : 8
        Rectangle {
            id: modeSwitch
            objectName: "mangaSeriesModeSwitch"
            anchors.centerIn: parent
            visible: root.allowTankobanMode
            width: Math.min(root.comic ? 420 : 350,parent.width - 32); height: 50; radius: 15
            color: "#3affffff"; border.color: theme.edge
            Row {
                anchors.centerIn: parent; spacing: 4
                layoutDirection: root.comic ? Qt.RightToLeft : Qt.LeftToRight
                Action {
                    objectName: "mangaModeTankoban"; width: (modeSwitch.width - 14)/2
                    label: (root.comic ? qsTr("Collected Editions") : qsTr("Volumes")) + (root.volumeCount ? "   "+root.volumeCount : "")
                    highlighted: root.tankobanMode
                    onTriggered: if (!highlighted) root.tankobanRequested()
                }
                Action {
                    objectName: "mangaModeChapter"; width: (modeSwitch.width - 14)/2
                    label: (root.comic ? qsTr("Issues") : qsTr("Chapters")) + (root.chapterCount ? "   "+root.chapterCount : "")
                    highlighted: !root.tankobanMode
                    onTriggered: if (!highlighted) root.chapterRequested()
                }
            }
        }
    }
}
