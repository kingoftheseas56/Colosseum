pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import ".." as Colosseum
import "../account" as AccountUi

ColumnLayout {
    id: pane
    required property var accountStore
    required property var preferences
    readonly property var shortcuts: preferences.siteSearches || ({})
    readonly property var keys: Object.keys(shortcuts).sort()
    property bool expanded: false
    property bool editing: false
    property bool fromPage: false
    property string original: ""
    property int generation: -1
    property string problem: ""
    signal revealRequested(Item item)
    signal message(string text)
    spacing: 6
    Colosseum.Theme { id: theme }

    function edit(key) {
        fromPage = false
        const row = shortcuts[key]
        original = key
        generation = accountStore.browserGeneration
        keyword.text = key
        label.text = row ? row.label : ""
        templateField.text = row ? row.pattern : ""
        problem = ""
        editing = true
        if (key) templateField.forceActiveFocus()
        else keyword.forceActiveFocus()
    }
    function review(proposal) {
        expanded = true
        if (keys.length >= 24) {
            message("Remove a shortcut to make room for another.")
            return
        }
        edit("")
        fromPage = true
        label.text = proposal.host
        templateField.text = proposal.pattern
        templateField.cursorPosition = 0
    }
    function reset() {
        fromPage = false
        editing = false
        generation = -1
        original = ""
        label.clear()
        keyword.clear()
        templateField.clear()
        problem = ""
    }
    function save() {
        if (generation !== accountStore.browserGeneration) { reset(); return }
        const key = keyword.text.trim().toLowerCase().replace(/^@/, "")
        if (!original && keys.includes(key)) {
            problem = "This shortcut already exists. Use Edit to change it."
            return
        }
        if (!key || !label.text.trim() || !templateField.text.trim()
            || !accountStore.setBrowserShortcut(generation, key, label.text, templateField.text)) {
            problem = "Use a unique keyword, a name and an HTTPS address with one %s after the host. Leave out sign-in links and tokens."
            return
        }
        reset()
        message("Saved @" + key + ". Type @" + key + " followed by your search.")
    }
    onVisibleChanged: if (!visible) { expanded = false; reset() }
    component Caption: Text {
        textFormat: Text.PlainText
        font.family: theme.ui
        font.pixelSize: 13
        color: theme.inkDim
        Layout.fillWidth: true; Layout.minimumWidth: 0
        wrapMode: Text.Wrap
    }
    component Action: AccountUi.AccountButton {
        implicitHeight: 34
        implicitWidth: Math.max(76, contentItem.implicitWidth + 20)
        Accessible.name: text
        onActiveFocusChanged: if (activeFocus) pane.revealRequested(this)
    }
    component Field: TextField {
        Layout.fillWidth: true; Layout.minimumWidth: 0
        implicitHeight: 36
        leftPadding: 10; rightPadding: 10
        color: theme.ink
        font.family: theme.ui; font.pixelSize: 13
        selectByMouse: true
        placeholderTextColor: theme.inkDimmer
        Accessible.name: placeholderText
        background: Rectangle { radius: 8; color: theme.glassTint; border.color: parent.activeFocus ? theme.gold : theme.edge }
        onActiveFocusChanged: if (activeFocus) pane.revealRequested(this)
    }
    RowLayout {
        Layout.fillWidth: true
        Caption { text: "Search one site with @wikipedia, @google, @brave or your own shortcut." }
        Action {
            objectName: "feriaManageSiteSearch"
            text: pane.expanded ? "Hide shortcuts" : "Site search"
            onClicked: { pane.expanded = !pane.expanded; pane.reset() }
        }
    }
    ColumnLayout {
        Layout.fillWidth: true
        visible: pane.expanded && !pane.editing
        Repeater {
            model: pane.expanded ? pane.keys : []
            delegate: RowLayout {
                required property string modelData
                Layout.fillWidth: true
                Caption {
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    text: "@" + modelData + "  ·  " + (pane.shortcuts[modelData]?.label || "")
                        + "\n" + (pane.shortcuts[modelData]?.pattern || "")
                }
                Action {
                    objectName: "feriaEditSearch_" + modelData
                    text: "Edit"
                    onClicked: pane.edit(modelData)
                }
                Action {
                    objectName: "feriaDeleteSearch_" + modelData
                    text: "Remove"
                    variant: "link"
                    onClicked: {
                        const reset = pane.preferences.searchEngine === modelData
                        if (!pane.accountStore.setBrowserShortcut(pane.accountStore.browserGeneration, modelData, "", ""))
                            pane.message("Could not remove the search shortcut.")
                        else pane.message(reset ? "Removed. Searches now use DuckDuckGo." : "Search shortcut removed.")
                    }
                }
            }
        }
        Action {
            objectName: "feriaAddSiteSearch"
            text: "Add a search shortcut"
            enabled: pane.keys.length < 24
            onClicked: pane.edit("")
        }
    }
    ColumnLayout {
        Layout.fillWidth: true
        visible: pane.expanded && pane.editing
        RowLayout {
            Layout.fillWidth: true
            Field {
                id: keyword
                objectName: "feriaSearchKeyword"
                maximumLength: 25
                placeholderText: "Keyword, e.g. @books"
                readOnly: !!pane.original
                onAccepted: label.forceActiveFocus()
            }
            Field {
                id: label
                objectName: "feriaSearchName"
                maximumLength: 60
                placeholderText: "Site name"
                onAccepted: templateField.forceActiveFocus()
            }
        }
        Field {
            id: templateField
            objectName: "feriaSearchUrl"
            maximumLength: 2048
            placeholderText: "https://example.org/search?q=%s"
            onAccepted: pane.save()
        }
        Caption {
            text: pane.problem || (pane.fromPage
                ? "Check the address and choose a keyword. Only the search field is included. %s becomes your search."
                : "Replace the search terms with %s. When you press Enter, the address receives your search.")
            color: pane.problem ? theme.gold : theme.inkDim
        }
        RowLayout {
            Layout.fillWidth: true
            Item { Layout.fillWidth: true }
            Action { objectName: "feriaCancelSiteSearch"; text: "Cancel"; variant: "link"; onClicked: pane.reset() }
            Action { objectName: "feriaSaveSiteSearch"; text: "Save shortcut"; variant: "primary"; onClicked: pane.save() }
        }
    }
}
