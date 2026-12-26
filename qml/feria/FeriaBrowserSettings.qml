pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs as Dialogs
import ".." as Colosseum
import "../account" as AccountUi

Flickable {
    id: settings
    required property var accountStore
    required property var preferences
    required property int savedTabCount
    required property string currentUrl
    property int folderGeneration: -1
    property int generation: -1
    property var dictionaries: []
    readonly property var engines: accountStore ? accountStore.browserSearchEngines || [] : []
    signal preferenceRequested(string key, var value)
    signal privacyRequested()
    signal sitesRequested()
    property bool sitesAvailable: false
    signal restoreRequested()
    signal dismissRequested()
    signal message(string text)
    contentWidth: width
    contentHeight: body.implicitHeight + 6
    boundsBehavior: Flickable.StopAtBounds
    clip: true
    ScrollBar.vertical: Colosseum.HouseScrollBar { flick: settings }
    Colosseum.Theme { id: theme }

    function reveal(item) {
        if (!visible || !item.activeFocus) return
        const y = item.mapToItem(body, 0, 0).y
        if (y < contentY) contentY = Math.max(0, y - 4)
        else if (y + item.height + 4 > contentY + height)
            contentY = Math.min(Math.max(0, contentHeight - height), y + item.height + 4 - height)
    }
    onVisibleChanged: {
        if (visible) {
            contentY = 0
            homeField.text = preferences.homePage || ""
            directoryField.text = preferences.downloadFolder || ""
            hostField.text = preferences.blockedHosts || ""
            generation = accountStore.browserGeneration
            dictionaries = typeof FeriaBrowserPolicy !== "undefined" ? FeriaBrowserPolicy.spellDictionaries() : []
        } else {
            folderGeneration = -1
            folderDialog.close()
        }
    }
    function saveHome() {
        const address = homeField.text.trim()
        if (accountStore.setBrowserPreference("homePage", address)) {
            homeField.text = accountStore.browserPreferences.homePage || ""
            message(address ? "Home page saved" : "Home opens a new tab")
        } else message("Enter a valid web address.")
    }
    function saveDirectory(stamp, path) {
        if (!accountStore || !visible || stamp !== accountStore.browserGeneration) return
        const saved = accountStore.setBrowserDownloadFolder(stamp, path)
        if (saved) directoryField.text = accountStore.browserPreferences.downloadFolder || ""
        message(saved ? "Download folder updated." : "Choose a writable local folder.")
    }
    function saveTypedDirectory() {
        const text = directoryField.text.trim().replace(/\\/g, "/")
        let url = text
        if (/^[A-Za-z]:\//.test(text) || /^\/[^/]/.test(text)) {
            const escaped = text.split("/").map(encodeURIComponent).join("/").replace(/^([a-z])%3A\//i, "$1:/")
            url = (text.startsWith("/") ? "file://" : "file:///") + escaped
        } else if (text && !/^file:\/\/\//i.test(text)) {
            message("Enter an absolute local folder path.")
            return
        }
        saveDirectory(generation, url)
    }
    Dialogs.FolderDialog {
        id: folderDialog
        title: "Choose a download folder"
        onAccepted: settings.saveDirectory(settings.folderGeneration, selectedFolder)
        onRejected: settings.folderGeneration = -1
    }
    component LabelText: Text {
        textFormat: Text.PlainText
        font.family: theme.ui
        font.pixelSize: 13
        color: theme.ink
        elide: Text.ElideRight
        Layout.minimumWidth: 0
    }
    component Heading: LabelText {
        Layout.topMargin: 10
        color: theme.gold
        font.weight: Font.DemiBold
    }
    component ActionButton: AccountUi.AccountButton {
        implicitWidth: Math.max(72, contentItem.implicitWidth + 24)
        implicitHeight: 34
        Accessible.name: text
        onActiveFocusChanged: settings.reveal(this)
    }
    component Toggle: FeriaBrowserCheckBox {
        required property string key
        checked: settings.preferences[key] === true
        onClicked: settings.preferenceRequested(key, checked)
        onActiveFocusChanged: settings.reveal(this)
    }
    component Picker: ComboBox {
        id: picker
        required property string label
        required property string key
        required property var values
        Layout.fillWidth: true
        Layout.minimumWidth: 72
        implicitHeight: 36
        currentIndex: Math.max(0, values.indexOf(settings.preferences[key]))
        onActivated: settings.preferenceRequested(key, values[currentIndex])
        onActiveFocusChanged: settings.reveal(picker)
        Accessible.name: label
        contentItem: LabelText {
            text: picker.displayText
            leftPadding: 10
            rightPadding: 32
            verticalAlignment: Text.AlignVCenter
        }
        indicator: Text {
            x: picker.width - width - 12; y: (picker.height - height) / 2
            text: "⌄"
            color: theme.inkDim
            font.pixelSize: 18
        }
        background: Rectangle { radius: 8; color: theme.glassTint; border.color: picker.activeFocus ? theme.gold : theme.edge }
        delegate: ItemDelegate {
            id: option
            required property var modelData
            required property int index
            width: picker.width
            text: modelData
            highlighted: picker.highlightedIndex === index
            contentItem: LabelText { text: option.text }
            background: Rectangle { color: option.highlighted ? theme.glassHi : theme.biblioWashTop }
        }
        popup.background: Rectangle { color: theme.biblioWashTop; radius: 8; border.color: theme.edge }
    }
    ColumnLayout {
        id: body
        width: Math.max(0, settings.width - 16)
        spacing: 8
        RowLayout {
            Layout.fillWidth: true
            LabelText { text: "Search engine"; Layout.preferredWidth: 160 }
            Picker {
                objectName: "feriaBrowserSearchEngine"
                label: "Search engine"
                key: "searchEngine"
                model: settings.engines.map(row => row.label)
                values: settings.engines.map(row => row.key)
            }
        }
        FeriaSearchSettings {
            Layout.fillWidth: true
            accountStore: settings.accountStore
            preferences: settings.preferences
            onRevealRequested: item => settings.reveal(item)
            onMessage: text => settings.message(text)
        }
        RowLayout {
            Layout.fillWidth: true
            Toggle {
                id: freeze
                objectName: "feriaBrowserFreezeBackgroundPreference"
                text: "Freeze eligible inactive tabs after"
                key: "freezeBackground"
            }
            Picker {
                objectName: "feriaBrowserFreezeDelay"
                key: "freezeDelay"
                label: "Inactive tab timeout"
                enabled: freeze.checked
                opacity: enabled ? 1 : 0.55
                Layout.maximumWidth: 210
                model: ["30 seconds", "1 minute", "3 minutes", "5 minutes", "15 minutes", "30 minutes"]
                values: [30, 60, 180, 300, 900, 1800]
            }
        }
        LabelText {
            Layout.fillWidth: true
            color: theme.inkDim
            text: "Playing audio, visible pages and sites marked Keep active stay awake."
        }
        RowLayout {
            Layout.fillWidth: true
            ActionButton {
                objectName: "feriaBrowserRestorePrevious"
                text: "Restore previous tabs (" + settings.savedTabCount + ")"
                enabled: settings.savedTabCount > 0
                onClicked: settings.restoreRequested()
            }
            ActionButton {
                objectName: "feriaBrowserDismissPrevious"
                text: "Dismiss previous tabs"
                enabled: settings.savedTabCount > 0
                variant: "link"
                onClicked: settings.dismissRequested()
            }
        }
        Heading { text: "Privacy" }
        ActionButton {
            objectName: "feriaManageSites"
            visible: settings.sitesAvailable
            text: "Site settings and permissions"
            onClicked: settings.sitesRequested()
        }
        Toggle {
            id: trackerBlocking
            objectName: "feriaBlockTrackers"
            text: "Block selected advertising and analytics hosts on other sites"
            key: "blockTrackers"
        }
        LabelText {
            visible: trackerBlocking.checked
            Layout.fillWidth: true
            color: theme.inkDim
            wrapMode: Text.Wrap
            text: "Covers selected Google ads, tag and analytics domains and Microsoft Clarity. Add more hostnames below. Use site information to make an exception."
        }
        RowLayout {
            visible: trackerBlocking.checked
            Layout.fillWidth: true
            TextField {
                id: hostField
                objectName: "feriaBlockedHosts"
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                implicitHeight: 36
                maximumLength: 4096
                leftPadding: 10; rightPadding: 10
                color: theme.ink
                font.family: theme.ui; font.pixelSize: 13
                selectByMouse: true
                placeholderTextColor: theme.inkDimmer
                placeholderText: "Extra domains, separated by spaces"
                Accessible.name: "Additional blocked resource domains"
                background: Rectangle { radius: 8; color: theme.glassTint; border.color: hostField.activeFocus ? theme.gold : theme.edge }
                onActiveFocusChanged: settings.reveal(hostField)
                onAccepted: saveHosts()
                function saveHosts() {
                    if (!settings.visible || settings.generation !== settings.accountStore.browserGeneration) return
                    if (settings.accountStore.setBrowserPreference("blockedHosts", text)) {
                        text = settings.accountStore.browserPreferences.blockedHosts || ""
                        settings.message("Resource filter updated. Reload open pages to apply it.")
                    } else settings.message("Use up to 128 hostnames without paths, wildcards or URL schemes.")
                }
            }
            ActionButton {
                objectName: "feriaSaveBlockedHosts"
                text: "Save"
                onClicked: hostField.saveHosts()
            }
        }
        Toggle {
            objectName: "feriaThirdPartyCookies"
            text: "Block third-party cookies and cross-site storage"
            key: "blockThirdPartyCookies"
        }
        LabelText {
            Layout.fillWidth: true
            color: theme.inkDim
            text: "Some embedded content and cross-site sign-ins may stop working."
        }
        ActionButton {
            objectName: "feriaBrowserPrivacySettings"
            text: "Clear browsing data"
            onClicked: settings.privacyRequested()
        }
        Heading { text: "Browser and appearance" }
        RowLayout {
            Layout.fillWidth: true
            LabelText { text: "Default zoom"; Layout.preferredWidth: 160 }
            Picker {
                objectName: "feriaDefaultZoom"
                label: "Default zoom"
                key: "defaultZoom"
                model: ["50%", "67%", "75%", "80%", "90%", "100%", "110%", "125%", "150%", "175%", "200%", "250%", "300%"]
                values: [0.5, 0.67, 0.75, 0.8, 0.9, 1, 1.1, 1.25, 1.5, 1.75, 2, 2.5, 3]
                currentIndex: Math.max(0, values.indexOf(settings.preferences.defaultZoom || 1))
            }
        }
        Toggle { objectName: "feriaSmoothScroll"; text: "Smooth scrolling"; key: "smoothScroll" }
        Toggle { objectName: "feriaAlwaysTabs"; text: "Show the tab strip with a single browser tab"; key: "alwaysShowTabs" }
        Toggle { objectName: "feriaAlwaysBookmarks"; text: "Show bookmarks bar"; key: "bookmarksBar" }
        LabelText { text: "Browser home page  ·  Alt+Home" }
        RowLayout {
            Layout.fillWidth: true
            TextField {
                id: homeField
                objectName: "feriaHomePageField"
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                implicitHeight: 36
                maximumLength: 8192
                leftPadding: 10; rightPadding: 10
                color: theme.ink
                font.family: theme.ui
                font.pixelSize: 13
                selectByMouse: true
                placeholderTextColor: theme.inkDim
                placeholderText: "Leave empty for a new tab"
                Accessible.name: "Browser home address"
                inputMethodHints: Qt.ImhUrlCharactersOnly
                background: Rectangle { radius: 8; color: theme.glassTint; border.color: homeField.activeFocus ? theme.gold : theme.edge }
                onAccepted: settings.saveHome()
                onActiveFocusChanged: settings.reveal(homeField)
            }
            ActionButton {
                enabled: /^https?:\/\//i.test(settings.currentUrl)
                text: "Use current"
                onClicked: homeField.text = settings.currentUrl
            }
            ActionButton { objectName: "feriaSaveHomePage"; text: "Save"; onClicked: settings.saveHome() }
        }
        Heading { text: "Downloads" }
        RowLayout {
            Layout.fillWidth: true
            TextField {
                id: directoryField
                objectName: "feriaDownloadDirectory"
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                implicitHeight: 36
                maximumLength: 4096
                leftPadding: 10; rightPadding: 10
                color: theme.ink
                font.family: theme.ui; font.pixelSize: 13
                selectByMouse: true
                placeholderTextColor: theme.inkDim
                placeholderText: "System downloads folder"
                Accessible.name: "Local download folder"
                background: Rectangle { radius: 8; color: theme.glassTint; border.color: directoryField.activeFocus ? theme.gold : theme.edge }
                onAccepted: settings.saveTypedDirectory()
                onActiveFocusChanged: settings.reveal(directoryField)
            }
            ActionButton {
                objectName: "feriaSaveDownloadFolder"
                text: "Save"
                enabled: directoryField.text !== (settings.preferences.downloadFolder || "")
                onClicked: settings.saveTypedDirectory()
            }
            ActionButton {
                text: "Browse"
                objectName: "feriaChangeDownloadFolder"
                onClicked: {
                    settings.folderGeneration = settings.accountStore.browserGeneration
                    folderDialog.open()
                }
            }
            ActionButton {
                text: "Reset"
                enabled: !!settings.preferences.downloadFolder
                onClicked: settings.saveDirectory(settings.accountStore.browserGeneration, "")
            }
        }
        Toggle {
            objectName: "feriaAskDownloadLocation"
            visible: Qt.platform.os === "windows"
            key: "askDownloadLocation"
            text: "Ask where to save each download"
        }
        Heading { text: "Spell checking" }
        Picker {
            visible: settings.dictionaries.length > 0
            objectName: "feriaSpellLanguage"
            label: "Dictionary"
            key: "spellLanguage"
            model: ["Off"].concat(settings.dictionaries)
            values: [""].concat(settings.dictionaries)
        }
        LabelText {
            Layout.fillWidth: true
            visible: settings.dictionaries.length === 0
            color: theme.inkDim
            text: "No Qt WebEngine dictionaries installed."
        }
    }
}
