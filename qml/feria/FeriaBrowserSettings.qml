pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs as Dialogs
import "FeriaLocalFile.js" as LocalFile
import "FeriaSiteOptions.js" as SiteOptions
import ".." as Colosseum
import "../account" as AccountUi

Flickable {
    id: settings
    required property var accountStore
    required property var preferences
    required property int savedTabCount
    required property string currentUrl
    property bool webSettings: false
    function reviewSearch(proposal) { if (visible && webSettings) shortcuts.review(proposal) }
    readonly property var startupGroups: webSettings && accountStore ? accountStore.savedBrowserGroups || [] : []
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

    // A keyboard jump can arrive while the settings page is still taking
    // its first layout. Recheck the focused control when the viewport settles.
    property Item focusControl: null
    onHeightChanged: if (height > 0 && focusControl) reveal(focusControl)
    onContentHeightChanged: if (height > 0 && focusControl) Qt.callLater(reveal, focusControl)
    function reveal(item) {
        if (!visible || !item?.activeFocus) return
        focusControl = item
        if (height <= 0) return
        const y = item.mapToItem(body, 0, 0).y
        const related = item === startup ? startupDetail : item === newTabSites && frequentDetail.visible ? frequentDetail : null
        const bottom = y + item.height + 4 + (related ? related.implicitHeight + 10 : 0)
        if (y < contentY) contentY = Math.max(0, y - 4)
        else if (bottom > contentY + height)
            contentY = Math.min(Math.max(0, contentHeight - height), bottom - height + 10)
    }
    onVisibleChanged: {
        if (visible) {
            contentY = 0
            homeField.text = preferences.homePage || ""
            languageField.text = preferences.siteLanguages || ""
            directoryField.text = preferences.downloadFolder || ""
            hostField.text = preferences.blockedHosts || ""
            generation = accountStore.browserGeneration
            dictionaries = typeof FeriaBrowserPolicy !== "undefined" ? FeriaBrowserPolicy.spellDictionaries() : []
        } else {
            focusControl = null
            folderGeneration = -1
            folderDialog.close()
        }
    }
    function saveLanguages() {
        if (!accountStore || !visible || generation !== accountStore.browserGeneration) return
        if (accountStore.setBrowserPreference("siteLanguages", languageField.text)) {
            languageField.text = accountStore.browserPreferences.siteLanguages || ""
            message(languageField.text ? "Reload to request your preferred languages." : "Using browser language defaults.")
        } else message("Use up to six language tags separated by commas.")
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
        const url = LocalFile.fromInput(directoryField.text)
        if (directoryField.text.trim() && !url) {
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
    component Input: TextField {
        id: input
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        implicitHeight: 36
        leftPadding: 10; rightPadding: 10
        color: theme.ink
        font.family: theme.ui
        font.pixelSize: 13
        selectByMouse: true
        placeholderTextColor: theme.inkDim
        background: Rectangle { radius: 8; color: theme.glassTint; border.color: input.activeFocus ? theme.gold : theme.edge }
        onActiveFocusChanged: settings.reveal(input)
    }
    component Toggle: FeriaBrowserCheckBox {
        required property string key
        checked: settings.preferences[key] === true
        onClicked: settings.preferenceRequested(key, checked)
        onActiveFocusChanged: settings.reveal(this)
    }
    component Picker: FeriaBrowserPicker {
        required property string key
        required property var values
        currentIndex: Math.max(0, values.indexOf(settings.preferences[key]))
        onActivated: settings.preferenceRequested(key, values[currentIndex])
        onActiveFocusChanged: settings.reveal(this)
    }
    property string search: ""
    property int category: 0
    readonly property var topics: [enginesTopic, memoryTopic, previousTopic, privacyTopic, defaultsTopic, addressTopic,
                                   pageTopic, layoutTopic, startTopic, filesTopic, languagesTopic, spellTopic]
    readonly property var categories: ["All settings"].concat(topics.map(topic => topic.title))
    readonly property var words: normalize(search).split(" ").filter(Boolean)
    readonly property var results: topics.filter((topic, i) => category ? i + 1 === category
        : words.every(word => topic.indexText.includes(word)))
    onResultsChanged: { cancelFlick(); contentY = 0 }
    function normalize(text) {
        return String(text).toLowerCase().replace(/[\s-]+/g, " ").trim()
    }
    function focusResult() {
        // Prefer a matching control label within the topic. Values entered
        // by the user (such as a folder or home page) are never indexed.
        let best = null
        let score = -1
        for (const group of results) {
            for (const item of group.targets) {
                if (!item.visible || !item.enabled) continue
                const label = group.caption(item)
                const weight = words.filter(word => label.includes(word)).length
                if (weight > score) { best = item; score = weight }
            }
        }
        if (best) {
            best.forceActiveFocus(Qt.TabFocusReason)
            Qt.callLater(reveal, best)
        }
    }
    component Topic: ColumnLayout {
        id: topic
        required property string title
        required property string keywords
        required property list<Item> targets
        readonly property string indexText: settings.normalize(title + " " + keywords + " "
            + targets.map(item => caption(item)).join(" "))
        function caption(item) {
            if (!item) return ""
            if (item instanceof TextInput) return settings.normalize(item.Accessible.name || item.placeholderText || "")
            return settings.normalize(item.label || item.text || "")
        }
        visible: settings.results.includes(topic)
        Layout.fillWidth: true
        spacing: 8
        Heading { text: topic.title }
    }
    ColumnLayout {
        id: body
        width: Math.max(0, settings.width - 16)
        spacing: 8
        Topic {
            id: enginesTopic
            title: "Search"
            keywords: "engine default search provider keyword shortcuts site search engines @google @duckduckgo custom"
            targets: [searchDefault]
            RowLayout {
                Layout.fillWidth: true
                LabelText { text: "Search engine"; Layout.preferredWidth: 160 }
                Picker {
                    id: searchDefault
                    objectName: "feriaBrowserSearchEngine"
                    label: "Search engine"
                    key: "searchEngine"
                    model: settings.engines.map(row => row.label)
                    values: settings.engines.map(row => row.key)
                }
            }
            FeriaSearchSettings {
                id: shortcuts
                Layout.fillWidth: true
                accountStore: settings.accountStore
                preferences: settings.preferences
                onRevealRequested: item => settings.reveal(item)
                onMessage: text => settings.message(text)
            }
        }
        Topic {
            id: memoryTopic
            title: "Performance"
            keywords: "memory saver sleeping background tabs frozen inactive suspend unload discard time delay seconds minutes timeout fast back forward navigation cache bfcache restore"
            targets: [freeze, freezeAfter, unloadAfter, fastBack]
            RowLayout {
                Layout.fillWidth: true
                Toggle {
                    id: freeze
                    objectName: "feriaBrowserFreezeBackgroundPreference"
                    text: "Freeze eligible inactive tabs after"
                    key: "freezeBackground"
                }
                Picker {
                    id: freezeAfter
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
                text: "Visible pages, audio and sites marked Keep active stay awake."
                wrapMode: Text.Wrap
                elide: Text.ElideNone
            }
            RowLayout {
                Layout.fillWidth: true
                LabelText {
                    Layout.fillWidth: true
                    text: "Unload frozen tabs after"
                }
                Picker {
                    id: unloadAfter
                    objectName: "feriaBrowserDiscardDelay"
                    key: "discardDelay"
                    label: "Unload frozen tabs"
                    enabled: freeze.checked
                    opacity: enabled ? 1 : 0.55
                    Layout.maximumWidth: 210
                    model: ["Never", "5 minutes", "15 minutes", "30 minutes", "1 hour"]
                    values: [0, 300, 900, 1800, 3600]
                }
            }
            LabelText {
                Layout.fillWidth: true
                text: "Unloading saves memory. Pages reload when selected and may lose unsaved work. Pin a tab or mark a site Keep active to protect it."
                color: theme.inkDim
                wrapMode: Text.Wrap
                elide: Text.ElideNone
            }
            Toggle {
                id: fastBack
                objectName: "feriaFastHistory"
                text: "Keep pages in memory for faster Back and Forward"
                key: "historyCache"
            }
            LabelText {
                Layout.fillWidth: true
                text: "Regular browser tabs can restore eligible pages where you left them. This uses more memory. Reload for the latest content."
                color: theme.inkDim
                wrapMode: Text.Wrap
                elide: Text.ElideNone
            }
        }
        Topic {
            id: previousTopic
            title: "Previous session"
            keywords: "reopen restore all tabs dismiss startup"
            targets: [restorePages, dismissPages]
            RowLayout {
                Layout.fillWidth: true
                ActionButton {
                    id: restorePages
                    objectName: "feriaBrowserRestorePrevious"
                    text: "Restore previous tabs (" + settings.savedTabCount + ")"
                    enabled: settings.savedTabCount > 0
                    onClicked: settings.restoreRequested()
                }
                ActionButton {
                    id: dismissPages
                    objectName: "feriaBrowserDismissPrevious"
                    text: "Dismiss previous tabs"
                    enabled: settings.savedTabCount > 0
                    variant: "link"
                    onClicked: settings.dismissRequested()
                }
            }
        }
        Topic {
            id: privacyTopic
            title: "Privacy and security"
            keywords: "block third party cookies cross site delete erase browsing data downloads cache history trackers ads advertising permissions hosts import filter list https only private secure connections geolocation location camera microphone javascript popup"
            targets: [manageSites, strictPages, trackerBlocking, hostField, thirdParty, clearData]
            ActionButton {
                id: manageSites
                objectName: "feriaManageSites"
                visible: settings.sitesAvailable
                text: "Site settings and permissions"
                onClicked: settings.sitesRequested()
            }
            Toggle {
                id: strictPages
                objectName: "feriaSecurePages"
                text: "Require HTTPS for new page visits"
                key: "securePages"
            }
            LabelText {
                visible: strictPages.checked
                Layout.fillWidth: true
                color: theme.inkDim
                wrapMode: Text.Wrap
                text: "Feria tries HTTPS for ordinary HTTP pages. Insecure forms and redirects are blocked. Localhost and loopback addresses are exempt. Open tabs keep their current connection until you navigate."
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
                text: "Includes a maintained offline domain list for advertising, trackers, metrics and some badware. Updated with Colosseum releases. Add more hostnames below or use site information to make an exception."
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
            ColumnLayout {
                id: lists
                objectName: "feriaHostList"
                readonly property var policy: typeof FeriaBrowserPolicy !== "undefined" ? FeriaBrowserPolicy : null
                visible: settings.webSettings && trackerBlocking.checked && !!policy?.reviewHostList
                Layout.fillWidth: true
                readonly property var info: visible ? policy.hostListInfo : ({count:0})
                property var preview: null
                property string removing: ""
                property int fileGeneration: -1
                readonly property bool confirming: !!preview || !!removing
                readonly property bool current: visible && settings.visible && !!settings.accountStore
                    && settings.generation === settings.accountStore.browserGeneration
                function cancel() {
                    if (preview?.token && policy) policy.discardHostListReview(preview.token)
                    preview = null
                    removing = ""
                    fileGeneration = -1
                    if (current) chooseList.forceActiveFocus()
                }
                function review(stamp, url) {
                    if (!current || stamp !== settings.generation) return
                    cancel()
                    const result = policy.reviewHostList(url)
                    if (!result.token) { settings.message(result.error); return }
                    preview = result
                    cancelList.forceActiveFocus()
                }
                function save() {
                    if (!current || !confirming) return
                    const deleting = !!removing
                    const ok = deleting ? policy.removeHostList(removing) : policy.applyHostList(preview.token)
                    cancel()
                    settings.message(ok ? (deleting ? "List removed. Reload open pages." : "List applied. Reload open pages.")
                        : "Could not update this list. Check the current settings and try again.")
                }
                onCurrentChanged: if (!current) { cancel(); listPicker?.close() }
                Dialogs.FileDialog {
                    id: listPicker
                    title: "Choose a local domain list or HOSTS file"
                    nameFilters: ["Domain lists (*.txt *.hosts hosts)", "All files (*)"]
                    onAccepted: lists.review(lists.fileGeneration, selectedFile)
                    onRejected: lists.fileGeneration = -1
                }
                LabelText {
                    objectName: "feriaHostListStatus"
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: lists.preview
                        ? (lists.info.count ? "Replace your list with " : "Use ") + lists.preview.count
                            + (lists.preview.count === 1 ? " domain?" : " domains?")
                            + "   ·   " + lists.preview.skipped + " skipped   ·   "
                            + lists.preview.duplicates + " repeated\n" + lists.preview.examples
                        : lists.removing ? "Remove this account’s imported domains? The original file stays on disk."
                        : lists.info.invalid ? "Could not read the saved list. Replace or remove it."
                        : lists.info.count ? "Imported domains  ·  " + lists.info.count
                        : "Import one domain per line or a local HOSTS file."
                }
                RowLayout {
                    Layout.fillWidth: true
                    ActionButton {
                        id: chooseList
                        objectName: "feriaImportHosts"
                        visible: !lists.confirming
                        text: lists.info.count ? "Replace list…" : "Import list…"
                        onClicked: {
                            lists.fileGeneration = settings.generation
                            listPicker.open()
                        }
                    }
                    ActionButton {
                        objectName: "feriaRemoveHosts"
                        visible: !lists.confirming && (lists.info.count > 0 || !!lists.info.invalid)
                        text: "Remove list"
                        onClicked: { lists.removing = lists.info.revision; cancelList.forceActiveFocus() }
                    }
                    ActionButton {
                        id: cancelList
                        objectName: "feriaCancelHosts"
                        visible: lists.confirming
                        text: "Cancel"
                        onClicked: lists.cancel()
                    }
                    ActionButton {
                        objectName: "feriaApplyHosts"
                        visible: lists.confirming
                        text: lists.removing ? "Remove" : "Use list"
                        onClicked: lists.save()
                    }
                }
            }
            Toggle {
                id: thirdParty
                objectName: "feriaThirdPartyCookies"
                text: "Block third-party cookies and cross-site storage"
                key: "blockThirdPartyCookies"
            }
            LabelText {
                Layout.fillWidth: true
                color: theme.inkDim
                text: "If embedded content or sign-in stops working, allow third-party cookies for that page in Site information."
            }
            ActionButton {
                id: clearData
                objectName: "feriaBrowserPrivacySettings"
                text: "Clear browsing data"
                onClicked: settings.privacyRequested()
            }
        }
        Topic {
            id: defaultsTopic
            title: "Website defaults"
            keywords: "content site permissions exceptions javascript images pdf autoplay popups webrtc privacy canvas dark appearance"
            targets: {
                const controls = []
                for (let i = 0; i < defaultChoices.count; ++i) {
                    const control = defaultChoices.itemAt(i)
                    if (control) controls.push(control)
                }
                return controls
            }
            LabelText {
                text: "Applies across sites. Use Site information for exceptions. Reload open pages after changing a default."
                color: theme.inkDim
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
            }
            Repeater {
                id: defaultChoices
                model: SiteOptions.defaults
                delegate: Toggle {
                    required property var modelData
                    objectName: "feriaDefault_" + key
                    key: modelData.key
                    text: modelData.label
                }
            }
            LabelText {
                text: "Some pages, including sign-in and streaming services, need scripts and popups."
                color: theme.inkDim
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
            }
        }
        Topic {
            id: addressTopic
            title: "Address suggestions"
            keywords: "omnibox bar search privacy autocomplete choices host completion"
            targets: [suggestOpen, suggestSaved, suggestVisits, suggestHost]
            Toggle { id: suggestOpen; objectName: "feriaSuggestTabs"; text: "Open tabs in this browsing mode"; key: "suggestTabs" }
            Toggle { id: suggestSaved; objectName: "feriaSuggestBookmarks"; text: "Bookmarks and reading list"; key: "suggestBookmarks" }
            Toggle { id: suggestVisits; objectName: "feriaSuggestHistory"; text: "Browsing history in regular tabs"; key: "suggestHistory" }
            Toggle { id: suggestHost; objectName: "feriaCompleteHost"; text: "Suggest a matching site address as I type"; key: "completeHost" }
            LabelText {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                elide: Text.ElideNone
                color: theme.inkDim
                text: "Suggestions stay on this device. Type @ to choose a list or a search engine. Press Tab to complete a site address."
            }
        }
        Topic {
            id: pageTopic
            title: "Page and sound"
            keywords: "default zoom scale audio playback mute scrolling spatial navigation accessibility keyboard animations motion images mouse gestures right drag"
            targets: [zoom, muteDefault, smooth, arrows, gestures, animated]
            RowLayout {
                Layout.fillWidth: true
                LabelText { text: "Default zoom"; Layout.preferredWidth: 160 }
                Picker {
                    id: zoom
                    objectName: "feriaDefaultZoom"
                    label: "Default zoom"
                    key: "defaultZoom"
                    model: ["50%", "67%", "75%", "80%", "90%", "100%", "110%", "125%", "150%", "175%", "200%", "250%", "300%"]
                    values: [0.5, 0.67, 0.75, 0.8, 0.9, 1, 1.1, 1.25, 1.5, 1.75, 2, 2.5, 3]
                    currentIndex: Math.max(0, values.indexOf(settings.preferences.defaultZoom || 1))
                }
            }
            Toggle { id: muteDefault; objectName: "feriaMuteSites"; text: "Mute sites by default"; key: "muteSites" }
            LabelText {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                elide: Text.ElideNone
                color: theme.inkDim
                text: "Change the sound setting for one site in Site information. Muting a site leaves playback running."
            }
            Toggle { id: smooth; objectName: "feriaSmoothScroll"; text: "Smooth scrolling"; key: "smoothScroll" }
            Toggle { id: arrows; objectName: "feriaArrowNavigation"; text: "Use arrow keys to move between page links and controls"; key: "arrowNavigation" }
            Toggle { id: gestures; objectName: "feriaMouseGestures"; text: "Use right-button mouse gestures on web pages"; key: "mouseGestures" }
            LabelText {
                Layout.fillWidth: true
                visible: gestures.checked
                wrapMode: Text.Wrap
                elide: Text.ElideNone
                color: theme.inkDim
                text: "Hold the right button and drag left to go back, right to go forward or down for a new tab. Drag up then down to reload."
            }
            Toggle { id: animated; objectName: "feriaStillImages"; text: "Stop animated images by default"; key: "stillImages" }
        }
        Topic {
            id: layoutTopic
            title: "Tabs and bookmarks"
            keywords: "appearance vertical tabs top horizontal pin compact toolbar preview cards thumbnails sidebar layout favorites recent switch cycle keyboard"
            targets: [always, compact, vertical, cycle, memory, images, bar]
            Toggle { id: always; objectName: "feriaAlwaysTabs"; text: "Show the tab strip with a single browser tab"; key: "alwaysShowTabs" }
            Toggle { id: compact; objectName: "feriaCompactPins"; text: "Use compact pins for ungrouped tabs along the top"; key: "compactPins" }
            Toggle { id: vertical; objectName: "feriaVerticalTabs"; text: "Show tabs on the left when space allows (Ctrl+Alt+V)"; key: "verticalTabs" }
            Toggle { id: cycle; objectName: "feriaRecentTabCycle"; text: "Cycle through tabs in order of recent use (Ctrl+Tab)"; key: "recentTabCycle" }
            Toggle { id: memory; objectName: "feriaTabMemory"; text: "Show renderer memory on tab hover when available"; key: "tabMemory" }
            Toggle { id: images; objectName: "feriaTabImages"; text: "Show page images when hovering over regular tabs"; key: "tabImages" }
            LabelText {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                elide: Text.ElideNone
                color: theme.inkDim
                text: "Page images can include personal information. Feria keeps up to 12 in memory and clears them when you enter private browsing."
            }
            Toggle { id: bar; objectName: "feriaAlwaysBookmarks"; text: "Show bookmarks bar"; key: "bookmarksBar" }
        }
        Topic {
            id: startTopic
            title: "Home and startup"
            keywords: "home page homepage address choose use current save new tab startup continue where i left off saved groups restore launch shortcuts most visited frequent sites hidden"
            targets: [homeField, startup, newTabSites, restoreSites]
            LabelText { text: "Browser home page  ·  Alt+Home" }
            RowLayout {
                Layout.fillWidth: true
                Input {
                    id: homeField
                    objectName: "feriaHomePageField"
                    maximumLength: 8192
                    placeholderText: "Leave empty for a new tab"
                    Accessible.name: "Browser home address"
                    inputMethodHints: Qt.ImhUrlCharactersOnly
                    onAccepted: settings.saveHome()
                }
                ActionButton {
                    enabled: /^https?:\/\//i.test(settings.currentUrl)
                    text: "Use current"
                    onClicked: homeField.text = settings.currentUrl
                }
                ActionButton { objectName: "feriaSaveHomePage"; text: "Save"; onClicked: settings.saveHome() }
            }
            RowLayout {
                visible: settings.webSettings
                Layout.fillWidth: true
                LabelText { text: "On startup"; Layout.preferredWidth: 160 }
                Picker {
                    id: startup
                    objectName: "feriaBrowserStartup"
                    label: "When I open Feria with no regular tabs"
                    key: "browserStartup"
                    model: ["New tab", "Home page", "Continue where I left off"]
                        .concat(settings.startupGroups.map(row => "Group · " + row.name))
                    values: ["blank", "home", "continue"].concat(settings.startupGroups.map(row => "group:" + row.id))
                }
            }
            LabelText {
                id: startupDetail
                visible: settings.webSettings
                onImplicitHeightChanged: if (startup && startup.activeFocus) Qt.callLater(settings.reveal, startup)
                Layout.fillWidth: true
                color: theme.inkDim
                wrapMode: Text.Wrap
                elide: Text.ElideNone
                text: {
                    const selected = settings.preferences.browserStartup || "blank"
                    let detail = ""
                    if (selected === "continue")
                        detail = "Return to an open tab or restore regular tabs and up to eight separate windows. Only selected pages load. Private tabs, provider apps, sign-ins and submitted forms are excluded."
                    else if (selected === "home")
                        detail = settings.preferences.homePage ? "Open your saved home page." : "Save an address above to open your home page."
                    else if (selected.startsWith("group:"))
                        detail = "Open the saved group and load its other pages when selected."
                    else detail = "Open a fresh tab. Save a tab group to add it to this list."
                    return detail + " Returning to Feria keeps your open regular tabs. Ctrl+T opens a new tab."
                }
            }
            RowLayout {
                visible: settings.webSettings
                Layout.fillWidth: true
                LabelText { text: "New tab shortcuts"; Layout.preferredWidth: 160 }
                Picker {
                    id: newTabSites
                    objectName: "feriaShortcutMode"
                    label: "New tab shortcuts and most visited sites"
                    key: "newTabShortcuts"
                    model: ["My shortcuts", "Most visited", "Hide shortcuts"]
                    values: ["saved", "frequent", "none"]
                }
            }
            LabelText {
                id: frequentDetail
                visible: newTabSites.visible && settings.preferences.newTabShortcuts === "frequent"
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                elide: Text.ElideNone
                color: theme.inkDim
                text: "Use regular browser history to show up to ten sites. Right-click one to hide it. Choosing another option clears repeat counts."
            }
            ActionButton {
                id: restoreSites
                objectName: "feriaRestoreShortcuts"
                visible: newTabSites.visible && settings.preferences.newTabShortcuts === "frequent"
                    && !!settings.accountStore?.browserMostVisited?.hidden
                text: "Restore hidden sites"
                onClicked: {
                    if (settings.accountStore.restoreFrequentSites(settings.generation)) newTabSites.forceActiveFocus()
                    else settings.message("Could not restore these sites.")
                }
            }
        }
        Topic {
            id: filesTopic
            title: "Downloads"
            keywords: "folder file destination path save location directory where ask each time browse"
            targets: [directoryField, askLocation]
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
                id: askLocation
                objectName: "feriaAskDownloadLocation"
                visible: Qt.platform.os === "windows"
                key: "askDownloadLocation"
                text: "Ask where to save each download"
            }
        }
        Topic {
            id: languagesTopic
            title: "Languages"
            keywords: "website preferences order languages locale accept language header translations tags"
            targets: [languageField]
            LabelText {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: "Request languages from websites in order of preference. Sites choose which language to show."
            }
            RowLayout {
                Layout.fillWidth: true
                Input {
                    id: languageField
                    objectName: "feriaSiteLanguages"
                    Accessible.name: "Preferred website languages"
                    maximumLength: 160
                    placeholderText: "Browser default, or enter tags like te-IN, hi, en-US"
                    onAccepted: settings.saveLanguages()
                }
                ActionButton { text: "Save"; objectName: "feriaSaveLanguages"; onClicked: settings.saveLanguages() }
                ActionButton {
                    text: "Reset"
                    objectName: "feriaResetLanguages"
                    onClicked: { languageField.clear(); settings.saveLanguages() }
                    variant: "link"
                }
            }
        }
        Topic {
            id: spellTopic
            title: "Spell checking"
            keywords: "spelling spellcheck dictionaries language English correction"
            targets: [dictionary]
            Picker {
                visible: settings.dictionaries.length > 0
                id: dictionary
                objectName: "feriaSpellLanguage"
                label: "Dictionary"
                key: "spellLanguage"
                values: [""].concat(Array.from(settings.dictionaries))
                model: values.map(name => !name ? "Off" : name === "en_US" ? "English (US)" : name)
            }
            LabelText {
                Layout.fillWidth: true
                visible: settings.dictionaries.length === 0
                color: theme.inkDim
                text: "No Qt WebEngine dictionaries installed."
            }
            LabelText {
                visible: dictionary.visible
                Layout.fillWidth: true
                color: theme.inkDim
                wrapMode: Text.Wrap
                elide: Text.ElideNone
                text: "Right-click an underlined word to choose a suggestion. Spelling is checked on this device."
            }
        }
        LabelText {
            objectName: "feriaNoSettings"
            visible: settings.results.length === 0
            text: "No matching settings. Try a different word or show all settings."
            color: theme.inkDim
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            elide: Text.ElideNone
        }
    }
}
