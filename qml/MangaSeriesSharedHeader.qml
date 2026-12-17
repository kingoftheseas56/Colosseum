import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Window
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
    readonly property bool phoneNarrow: adaptive.androidHost && adaptive.viewportWidth < 840
    readonly property bool narrowPortrait: !!(root.Window.window && root.Window.window.narrowPortrait === true)
    readonly property real contentMargin: root.narrowPortrait ? adaptive.headerMargin : theme.margin
    readonly property bool actionsInline: root.narrowPortrait
        && titleText.implicitWidth + titleRow.spacing + headerActions.implicitWidth <= titleBlock.width
    height: root.phoneNarrow ? chrome.height + hero.height : 263

    property bool tankobanMode: true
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
    readonly property real modeSwitchY: modeSwitch.y
    readonly property real modeSwitchWidth: modeSwitch.width
    readonly property bool libraryAvailable: root.collectionEntry !== null && typeof Collection !== "undefined" && root.collectionEntry.id !== undefined && String(root.collectionEntry.id).length > 0
    readonly property bool librarySaved: root.libraryAvailable ? (Collection.revision, Collection.has("tankoban", String(root.collectionEntry.id))) : false
    readonly property real libraryX: titleBlock.x + libraryIconButton.x
        + (root.narrowPortrait ? headerActions.x : titleRow.x)
    readonly property real libraryY: hero.y + titleBlock.y + libraryIconButton.y
        + (root.narrowPortrait ? headerActions.y + (root.actionsInline ? titleRow.y : 0) : titleRow.y)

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

    Rectangle { anchors.fill: parent; color: "#050608" }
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
            x: theme.margin
            anchors.verticalCenter: parent.verticalCenter
            activeFocusOnTab: true
            onTriggered: root.backRequested()
        }
        Text {
            anchors.centerIn: parent
            text: "Tankoban"
            color: "#deddd8"
            font.family: theme.ui; font.pixelSize: 15; font.weight: Font.DemiBold
        }
        Row {
            visible: !adaptive.androidHost
            anchors.right: parent.right; anchors.rightMargin: theme.margin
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
    Item {
        id: hero
        anchors.top: chrome.bottom; anchors.left: parent.left; anchors.right: parent.right
        height: root.phoneNarrow
            ? Math.max(205, synopsisText.y + (synopsisText.visible ? synopsisText.height : 0) + 24)
            : 205
        clip: true
        Image {
            anchors.fill: parent
            source: root.banner.length ? root.banner : root.cover
            fillMode: Image.PreserveAspectCrop
            asynchronous: true; cache: true
            opacity: status === Image.Ready ? .28 : 0
        }
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(.02,.025,.04,.20) }
                GradientStop { position: .62; color: Qt.rgba(.02,.025,.04,.58) }
                GradientStop { position: 1.0; color: Qt.rgba(.02,.025,.04,.94) }
            }
        }
        Rectangle {
            id: phoneCover
            visible: root.phoneNarrow
            anchors.top: parent.top
            anchors.topMargin: 12
            anchors.horizontalCenter: parent.horizontalCenter
            height: adaptive.mangaHeaderCoverHeight
            width: adaptive.shortAndroid ? height * 112 / 164 : 112
            radius: 9
            color: "#15171f"
            border.width: 1; border.color: theme.edge
            clip: true
            Image {
                id: phoneCoverImage
                anchors.fill: parent
                anchors.margins: 1
                source: root.cover
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
            }
            Text {
                anchors.fill: parent
                anchors.margins: 8
                visible: phoneCoverImage.status !== Image.Ready
                objectName: "mangaHeaderCoverFallback"
                text: root.seriesTitle
                color: theme.inkDim
                font.family: theme.display; font.pixelSize: 17
                fontSizeMode: adaptive.shortAndroid ? Text.Fit : Text.FixedSize
                minimumPixelSize: adaptive.mangaHeaderCoverTitleMinimum
                wrapMode: Text.Wrap
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
        }
        Column {
            id: titleBlock
            anchors.left: parent.left; anchors.leftMargin: root.contentMargin
            anchors.right: root.phoneNarrow ? parent.right : undefined
            anchors.rightMargin: root.phoneNarrow ? root.contentMargin : 0
            anchors.top: root.phoneNarrow ? phoneCover.bottom : parent.top
            anchors.topMargin: root.phoneNarrow ? 14 : 22
            spacing: 5
            Text { text: root.publicationLabel.toUpperCase(); color: theme.gold; font.family: theme.ui; font.pixelSize: 10; font.letterSpacing: 2.4 }
            Row {
                id: titleRow
                spacing: 10
                width: root.phoneNarrow ? titleBlock.width : implicitWidth
                Text {
                    id: titleText
                    text: root.seriesTitle; color: theme.ink; font.family: theme.display
                    font.pixelSize: root.phoneNarrow ? 30 : 34; font.weight: Font.DemiBold
                    wrapMode: root.narrowPortrait ? Text.Wrap : root.phoneNarrow ? Text.WordWrap : Text.NoWrap
                    elide: root.phoneNarrow ? Text.ElideNone : Text.ElideRight
                    width: root.phoneNarrow
                        ? Math.max(0, titleRow.width - (root.narrowPortrait
                            ? (root.actionsInline ? headerActions.implicitWidth + titleRow.spacing : 0)
                            : (libraryIconButton.visible ? libraryIconButton.width + titleRow.spacing : 0)))
                        : Math.min(implicitWidth, 650, Math.max(120, hero.width * .55 - 46))
                    y: Math.round((titleRow.height - height) / 2)
                }
                Item {
                    id: libraryIconButton
                    parent: root.narrowPortrait ? headerActions : titleRow
                    objectName: "mangaSeriesLibraryButton"
                    width: 36; height: 36
                    visible: root.libraryAvailable
                    activeFocusOnTab: visible
                    Accessible.role: Accessible.Button
                    Accessible.name: root.librarySaved ? "Remove from Library" : "Add to Library"
                    y: Math.round((parent.height - height) / 2)
                    Rectangle {
                        anchors.fill: parent; radius: 9
                        color: libraryMa.containsMouse ? Qt.rgba(1,1,1,.10) : (root.librarySaved ? Qt.rgba(0.78,.62,.22,.10) : "transparent")
                        border.width: root.librarySaved ? 1 : 0
                        border.color: Qt.rgba(0.78,.62,.22,.28)
                    }
                    Image {
                        id: libraryGlyph
                        anchors.centerIn: parent; width: 20; height: 20
                        source: root.librarySaved ? "../assets/icons/lucide/bookmark-check.svg" : "../assets/icons/lucide/bookmark-plus.svg"
                        sourceSize.width: 40; sourceSize.height: 40
                        fillMode: Image.PreserveAspectFit; smooth: true; cache: true; visible: false
                    }
                    MultiEffect { anchors.fill: libraryGlyph; source: libraryGlyph; colorization: 1.0; colorizationColor: root.librarySaved ? theme.gold : theme.ink }
                    MouseArea { id: libraryMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.toggleLibrary() }
                    KeyboardAction {
                        anchors.fill: parent; pointerEnabled: false
                        focusEnabled: televisionMode && visible && enabled
                        accessibleName: qsTr("Library")
                        onTriggered: root.toggleLibrary()
                    }
                    Keys.onPressed: function(event) {
                        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) { root.toggleLibrary(); event.accepted = true }
                    }
                }
            }
            Row {
                id: headerActions
                objectName: "mangaSeriesHeaderActions"
                parent: root.actionsInline ? titleRow : titleBlock
                visible: root.narrowPortrait
                spacing: 8
                y: root.actionsInline ? Math.round((titleRow.height - height) / 2) : 0
            }
            Row {
                visible: !root.phoneNarrow
                spacing: 7
                Text { visible: root.author.length > 0; text: root.author; color: theme.inkDim; font.family: theme.ui; font.pixelSize: 13 }
                Text { visible: root.author.length > 0 && root.status.length > 0; text: "·"; color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 13 }
                Text { visible: root.status.length > 0; text: root.status; color: theme.inkDim; font.family: theme.ui; font.pixelSize: 13 }
                Text { visible: root.year > 0; text: "· " + root.year; color: theme.inkDim; font.family: theme.ui; font.pixelSize: 13 }
                Text { visible: root.score > 0; text: "★ " + root.score.toFixed(2); color: theme.inkDim; font.family: theme.ui; font.pixelSize: 13 }
            }
            CollectionsUi.AddToCollectionsButton {
                parent: root.narrowPortrait ? headerActions : titleBlock
                objectName: "mangaAddToCollections"
                Binding on horizontalInset { when: root.narrowPortrait; value: 6 }
                reference: CollectionsReferences.manga(root.collectionEntry, root.author, root.year)
            }
        }

        Flow {
            id: phoneFacts
            visible: root.phoneNarrow
            anchors.left: parent.left; anchors.leftMargin: root.contentMargin
            anchors.right: parent.right; anchors.rightMargin: root.contentMargin
            anchors.top: seeDownloadedButton.visible ? seeDownloadedButton.bottom
                : languageSettingsShortcut.visible ? languageSettingsShortcut.bottom : languageSelector.bottom
            anchors.topMargin: 14
            spacing: 9
            Text { visible: root.author.length > 0; text: root.author; color: theme.inkDim; font.family: theme.ui; font.pixelSize: 13 }
            Text { visible: root.status.length > 0; text: root.status; color: theme.inkDim; font.family: theme.ui; font.pixelSize: 13 }
            Text { visible: root.year > 0; text: String(root.year); color: theme.inkDim; font.family: theme.ui; font.pixelSize: 13 }
            Text { visible: root.score > 0; text: "★ " + root.score.toFixed(2); color: theme.inkDim; font.family: theme.ui; font.pixelSize: 13 }
        }

        Text {
            id: synopsisText
            anchors.left: parent.left; anchors.leftMargin: root.contentMargin
            anchors.right: parent.right
            anchors.rightMargin: root.phoneNarrow ? root.contentMargin : 300
            anchors.top: root.phoneNarrow ? phoneFacts.bottom : titleBlock.bottom
            anchors.topMargin: root.phoneNarrow ? 14 : 10
            text: root.synopsis
            color: theme.inkDim; font.family: theme.ui; font.pixelSize: 13; lineHeight: 1.45
            wrapMode: Text.WordWrap
            maximumLineCount: root.phoneNarrow ? 1000 : 2
            elide: root.phoneNarrow ? Text.ElideNone : Text.ElideRight
            visible: root.synopsis.length > 0
        }



        Rectangle {
            id: languageSelector
            objectName: "mangaLanguageSelector"
            anchors.left: root.phoneNarrow ? parent.left : undefined
            anchors.leftMargin: root.contentMargin
            anchors.right: root.phoneNarrow ? undefined : parent.right
            anchors.rightMargin: theme.margin
            anchors.top: root.phoneNarrow ? modeSwitch.bottom : parent.top
            anchors.topMargin: root.phoneNarrow ? 10 : 76
            width: root.narrowPortrait ? languageLabel.implicitWidth + languageCombo.width + 24
                : root.phoneNarrow ? hero.width - 2 * root.contentMargin : 258
            height: root.phoneNarrow && !root.narrowPortrait ? 40 : 36
            radius: 10; z: 11
            color: Qt.rgba(.06,.065,.075,.92)
            border.width: 1; border.color: theme.edge
            Text {
                anchors.left: parent.left; anchors.leftMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                id: languageLabel
                text: "Language"; color: root.tankobanMode ? theme.inkDimmer : theme.inkDim
                font.family: theme.ui; font.pixelSize: 11
            }
            ComboBox {
                id: languageCombo
                objectName: "mangaLanguageCombo"
                anchors.right: parent.right; anchors.rightMargin: 4
                anchors.verticalCenter: parent.verticalCenter
                width: root.narrowPortrait ? Math.max(0, Math.min(166,
                    hero.width - 2 * root.contentMargin - languageLabel.implicitWidth - 24,
                    Math.max(92, languageCombo.contentItem.implicitWidth))) : 166
                height: 28
                model: [{ "code": "", "label": "Use preferred language" }].concat(root.chapterLanguages)
                textRole: "label"
                enabled: !root.tankobanMode
                currentIndex: root.hasSeriesLanguageOverride
                    ? root.languageIndex(root.selectedChapterLanguage) + 1 : 0
                displayText: {
                    if (root.tankobanMode) return "English"
                    var languageIndex = root.languageIndex(root.selectedChapterLanguage)
                    var name = languageIndex >= 0 && root.chapterLanguages[languageIndex]
                        ? String(root.chapterLanguages[languageIndex].label || "English") : "Unavailable"
                    return root.hasSeriesLanguageOverride ? name : "Default · " + name
                }
                Keys.onPressed: event => {
                    if (root.titleNavigator?.handleTitleChoice(event, languageCombo)) event.accepted = true
                }
                onActivated: function(index) {
                    if (root.tankobanMode) return
                    if (index === 0) root.chapterDefaultLanguageRequested()
                    else if (index > 0 && root.chapterLanguages[index - 1])
                        root.chapterLanguageRequested(String(root.chapterLanguages[index - 1].code || ""))
                }
                contentItem: Text {
                    leftPadding: 10; rightPadding: 24; verticalAlignment: Text.AlignVCenter
                    text: languageCombo.displayText
                    color: languageCombo.enabled ? theme.ink : theme.inkDimmer
                    font.family: theme.ui; font.pixelSize: 12; elide: Text.ElideRight
                }
                indicator: Text {
                    x: languageCombo.width - width - 9; anchors.verticalCenter: parent.verticalCenter
                    text: "▾"; visible: languageCombo.enabled; color: theme.inkDim
                    font.family: theme.ui; font.pixelSize: 12
                }
                background: Rectangle {
                    radius: 7; color: Qt.rgba(1,1,1, languageCombo.enabled ? .045 : .018)
                    border.width: 1; border.color: languageCombo.activeFocus ? theme.gold : Qt.rgba(1,1,1,.07)
                }
            }
            MouseArea {
                id: lockedLanguageMa; anchors.fill: parent; z: 4
                enabled: root.tankobanMode; hoverEnabled: true
                cursorShape: Qt.ForbiddenCursor
            }
        }

        Button {
            id: languageSettingsShortcut
            objectName: "mangaLanguageSettingsShortcut"
            visible: !root.tankobanMode
            enabled: visible
            anchors.top: languageSelector.bottom
            anchors.right: languageSelector.right
            width: languageSelector.width; height: 32
            hoverEnabled: true
            text: qsTr("Language settings")
            font.family: theme.ui; font.pixelSize: 11
            palette.buttonText: theme.gold
            icon.source: "../assets/icons/settings.svg"
            icon.width: 14; icon.height: 14; icon.color: theme.gold
            background: Rectangle {
                radius: 7
                color: languageSettingsShortcut.down ? Qt.rgba(1,1,1,.12)
                     : languageSettingsShortcut.hovered ? Qt.rgba(1,1,1,.08) : Qt.rgba(1,1,1,.045)
                border.width: 1
                border.color: languageSettingsShortcut.visualFocus ? theme.gold : Qt.rgba(1,1,1,.2)
            }
            onClicked: root.languageSettingsRequested()
        }

        Button {
            id: seeDownloadedButton
            objectName: "mangaSeeDownloaded"
            visible: root.downloadedAvailable
            enabled: visible
            checkable: true
            checked: root.seeDownloaded
            anchors.top: languageSettingsShortcut.visible ? languageSettingsShortcut.bottom : languageSelector.bottom
            anchors.topMargin: 8
            anchors.right: languageSelector.right
            width: languageSelector.width; height: 32
            hoverEnabled: true
            text: root.seeDownloaded ? qsTr("Showing downloaded") : qsTr("See downloaded")
            font.family: theme.ui; font.pixelSize: 11
            font.weight: root.seeDownloaded ? Font.DemiBold : Font.Normal
            palette.buttonText: root.seeDownloaded ? "#191407" : theme.gold
            Accessible.name: qsTr("See downloaded")
            background: Rectangle {
                radius: 7
                color: root.seeDownloaded ? theme.gold
                     : seeDownloadedButton.down ? Qt.rgba(1,1,1,.12)
                     : seeDownloadedButton.hovered ? Qt.rgba(1,1,1,.08) : Qt.rgba(1,1,1,.045)
                border.width: 1
                border.color: seeDownloadedButton.visualFocus ? "#ffffff"
                    : root.seeDownloaded ? theme.gold : Qt.rgba(1,1,1,.2)
            }
            onClicked: root.seeDownloadedToggled()
        }

        Rectangle {
            id: modeSwitch
            objectName: "mangaSeriesModeSwitch"
            anchors.left: root.phoneNarrow ? parent.left : undefined
            anchors.leftMargin: root.contentMargin
            anchors.right: root.phoneNarrow ? undefined : parent.right
            anchors.rightMargin: theme.margin
            anchors.top: root.phoneNarrow ? titleBlock.bottom : parent.top
            anchors.topMargin: root.phoneNarrow ? 12 : 31
            width: root.narrowPortrait ? modePills.implicitWidth + 8
                : root.phoneNarrow ? hero.width - 2 * root.contentMargin : (root.allowTankobanMode ? 258 : 133)
            height: root.phoneNarrow && !root.narrowPortrait ? 44 : 36
            radius: 10; z: 10
            color: Qt.rgba(.06,.065,.075,.92)
            border.width: 1; border.color: theme.edge
            Row {
                id: modePills
                anchors.centerIn: parent
                Rectangle {
                    objectName: "mangaModeTankoban"
                    visible: root.allowTankobanMode
                    enabled: root.allowTankobanMode
                    width: 125; height: 28; radius: 7
                    color: root.tankobanMode ? theme.gold : "transparent"
                    Text { anchors.centerIn: parent; text: "Tankoban Mode"; color: root.tankobanMode ? "#191407" : theme.inkDim; font.family: theme.ui; font.pixelSize: 12; font.weight: root.tankobanMode ? Font.DemiBold : Font.Normal }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.tankobanRequested() }
                    KeyboardAction {
                        anchors.fill: parent; pointerEnabled: false
                        focusEnabled: televisionMode && !root.tankobanMode && visible && enabled
                        accessibleName: qsTr("Tankoban Mode")
                        onTriggered: root.tankobanRequested()
                    }
                }
                Rectangle {
                    objectName: "mangaModeChapter"
                    width: 125; height: 28; radius: 7
                    color: !root.tankobanMode ? theme.gold : "transparent"
                    Text { anchors.centerIn: parent; text: "Chapter Mode"; color: !root.tankobanMode ? "#191407" : theme.inkDim; font.family: theme.ui; font.pixelSize: 12; font.weight: !root.tankobanMode ? Font.DemiBold : Font.Normal }
                    MouseArea { anchors.fill: parent; enabled: root.allowTankobanMode; cursorShape: Qt.PointingHandCursor; onClicked: root.chapterRequested() }
                    KeyboardAction {
                        anchors.fill: parent; pointerEnabled: false
                        focusEnabled: televisionMode && root.tankobanMode && root.allowTankobanMode && visible && enabled
                        accessibleName: qsTr("Chapter Mode")
                        onTriggered: root.chapterRequested()
                    }
                }
            }
        }
    }
}
