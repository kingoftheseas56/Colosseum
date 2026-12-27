pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtWebEngine
import ".." as Colosseum
import "../account" as AccountUi
import "FeriaReaderText.js" as ReaderText

Dialog {
    id: pane
    objectName: "feriaReader"
    required property var deck
    required property var accountStore
    required property bool presented
    property var page: deck ? deck.activeBrowser : null
    readonly property bool available: !!(presented && page && page.visible && page.documentReady
        && page.siteOrigin && page.settings?.javascriptEnabled !== false && !page.rendererLost
        && !page.closingSession && !page.fullScreenActive && !deck.quiescing)
    property var sourcePage: null
    property int generation: -1
    property int documentId: -1
    property string address: ""
    property int ticket: 0
    property bool loading: false
    property bool selectionOnly: false
    property bool truncated: false
    property string article: ""
    property string titleText: ""
    property string problem: ""
    property string paletteName: "paper"
    property int textSize: 21
    property int measure: 680
    property bool serif: true
    property bool finding: false
    property int occurrence: -1
    property var matches: []
    readonly property bool current: !!(available && sourcePage && sourcePage === page && accountStore
        && generation === accountStore.browserGeneration && documentId === page.navigationGeneration
        && address === String(page.url))
    readonly property color paper: paletteName === "night" ? "#181c23" : paletteName === "sepia" ? "#f3e6c9" : "#fbfaf7"
    readonly property color ink: paletteName === "night" ? "#e5e3de" : paletteName === "sepia" ? "#3b2b1e" : "#25272b"
    readonly property real progress: scroll.contentHeight <= scroll.height ? 1
        : Math.max(0, Math.min(1, scroll.contentY / (scroll.contentHeight - scroll.height)))
    modal: true
    focus: true
    closePolicy: Popup.NoAutoClose
    x: 0; y: 0
    width: parent ? parent.width : 0
    height: parent ? parent.height : 0
    padding: 0
    background: Rectangle { color: pane.paper }
    Colosseum.Theme { id: theme }

    function read() {
        if (!available || visible) return false
        sourcePage = page
        documentId = page.navigationGeneration
        generation = accountStore.browserGeneration
        address = String(page.url)
        if (!current) { release(); return false }
        const prefs = accountStore.browserPreferences
        paletteName = prefs.readerTheme || "paper"
        measure = prefs.readerWidth || 680
        textSize = prefs.readerSize || 21
        serif = prefs.readerSerif !== false
        const request = ++ticket
        titleText = String(page.title || page.siteOrigin).slice(0, 400)
        page.pageTools.closeFind(false, true)
        loading = true
        open()
        timeout.restart()
        // Isolated world plus the engine's generation-bound work ticket.
        // Only rendered plain text leaves the frame.
        const sent = page.evaluateJavaScript(ReaderText.script, function(result) {
            if (!pane.visible || request !== pane.ticket || !pane.current) return
            timeout.stop()
            pane.loading = false
            if (!result || !result.text) {
                pane.problem = "No readable text found. Try selecting a passage first."
                return
            }
            pane.selectionOnly = !!result.selected
            pane.truncated = !!result.truncated
            pane.article = String(result.text)
            // End or Page Down can arrive as soon as the text takes focus.
            // Measure the article before handing the keyboard to the reader.
            column.forceLayout()
            scroll.contentY = 0
            prose.forceActiveFocus()
        }, WebEngineScript.ApplicationWorld)
        if (!sent) close()
        return sent
    }
    function release() {
        narration.release()
        ++ticket
        timeout.stop()
        loading = false
        article = ""
        titleText = ""
        address = ""
        problem = ""
        sourcePage = null
        generation = -1
        documentId = -1
        truncated = false
        selectionOnly = false
        dismissSearch()
    }
    onCurrentChanged: {
        if (!current && visible) {
            narration.release()
            // Invalidate now. Closing synchronously would clear the inputs to
            // the current binding before its change notification has returned.
            const invalid = ++ticket
            article = ""
            titleText = ""
            Qt.callLater(function() { if (pane.visible && invalid === pane.ticket) pane.close() })
        }
    }
    onAboutToHide: narration.release()
    onClosed: {
        const restore = current
        release()
        if (restore && available) page.forceActiveFocus()
    }
    Binding {
        target: pane.sourcePage ? pane.sourcePage.pageTools : null
        property: "suspended"
        value: true
        when: pane.visible && !!pane.sourcePage
    }
    Timer {
        id: timeout
        interval: 15000
        onTriggered: {
            ++pane.ticket
            pane.loading = false
            pane.problem = "Couldn’t read this page in time."
        }
    }
    function setStyle(key, value) {
        if (!current) return
        const before = progress
        if (key === "readerSize") textSize = Math.max(14, Math.min(value, 40))
        else if (key === "readerTheme") paletteName = value
        else if (key === "readerWidth") measure = value
        else if (key === "readerSerif") serif = value
        if (!page.temporarySettings)
            accountStore.setBrowserPreference(key, key === "readerSize" ? textSize : value)
        Qt.callLater(function() {
            if (pane.visible && pane.current)
                scroll.contentY = before * Math.max(0, scroll.contentHeight - scroll.height)
        })
    }
    function find() {
        if (!article) return
        narration.release()
        finding = true
        query.forceActiveFocus()
        query.selectAll()
    }
    function dismissSearch() {
        finding = false
        matches = []
        occurrence = -1
        query.clear()
        prose.deselect()
        if (visible) prose.forceActiveFocus()
    }
    function scan() {
        const offsets = []
        if (query.text.length) {
            // Keep UTF-16 positions in the original string even when a
            // character's lower-case mapping expands to more than one unit.
            const literal = query.text.replace(/[.*+?^$(){}|[\]\\]/g, "\\$&")
            const pattern = new RegExp(literal, "gi")
            let found
            while ((found = pattern.exec(article)) !== null) offsets.push(found.index)
        }
        matches = offsets
        occurrence = -1
        if (matches.length) step(1)
        else prose.deselect()
    }
    function step(direction) {
        if (!matches.length) return
        occurrence = (occurrence + direction + matches.length) % matches.length
        const start = matches[occurrence]
        prose.select(start, start + query.text.length)
        const y = prose.y + prose.positionToRectangle(start).y - scroll.height / 3
        scroll.contentY = Math.max(0, Math.min(y, scroll.contentHeight - scroll.height))
    }
    Shortcut { sequence: "Escape"; enabled: pane.visible; onActivated: pane.finding ? pane.dismissSearch() : pane.close() }
    Shortcut { sequence: "F9"; enabled: pane.visible; onActivated: pane.close() }
    function toggleNarration() {
        if (narration.showing) {
            narration.release()
            prose.forceActiveFocus()
        } else {
            if (finding) dismissSearch()
            narration.show()
        }
    }
    Shortcut {
        sequence: "Ctrl+Shift+U"
        enabled: pane.visible && !!pane.article && listen.visible
        onActivated: {
            if (!narration.showing) pane.toggleNarration()
            narration.toggle()
        }
    }
    Shortcut { sequence: "Ctrl+F"; enabled: pane.visible; onActivated: pane.find() }
    Shortcut { sequences: ["F3", "Ctrl+G"]; enabled: pane.visible; onActivated: pane.finding ? pane.step(1) : pane.find() }
    Shortcut { sequences: ["Shift+F3", "Ctrl+Shift+G"]; enabled: pane.visible; onActivated: pane.step(-1) }
    Shortcut { sequences: ["Ctrl++", "Ctrl+="]; enabled: pane.visible; onActivated: pane.setStyle("readerSize", pane.textSize + 1) }
    Shortcut { sequence: "Ctrl+-"; enabled: pane.visible; onActivated: pane.setStyle("readerSize", pane.textSize - 1) }
    Shortcut { sequence: "Ctrl+0"; enabled: pane.visible; onActivated: pane.setStyle("readerSize", 21) }

    component Action: AccountUi.AccountButton {
        implicitWidth: Math.max(36, contentItem.implicitWidth + 20)
        implicitHeight: 36
        variant: "tab"
    }
    component Caption: Text {
        textFormat: Text.PlainText
        font.family: theme.ui
        font.pixelSize: 13
        color: theme.ink
        elide: Text.ElideRight
        verticalAlignment: Text.AlignVCenter
    }
    contentItem: ColumnLayout {
        spacing: 0
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: controls.implicitHeight + 16
            color: theme.biblioWashTop
            ColumnLayout {
                id: controls
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 16 }
                spacing: 6
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    Caption {
                        text: pane.selectionOnly ? "Selection" : "Reading mode"
                        font.pixelSize: 16
                        font.weight: Font.DemiBold
                        color: theme.gold
                        visible: pane.width >= 840
                    }
                    Caption {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: pane.sourcePage ? pane.sourcePage.siteOrigin : ""
                        color: theme.inkDim
                        visible: pane.width >= 650
                    }
                    Action {
                        text: "A−"
                        Accessible.name: "Smaller type"
                        enabled: pane.textSize > 14
                        onClicked: pane.setStyle("readerSize", pane.textSize - 1)
                    }
                    Caption { text: pane.textSize; Accessible.name: pane.textSize + " pixels" }
                    Action {
                        objectName: "feriaReaderLarger"
                        text: "A+"
                        Accessible.name: "Larger type"
                        enabled: pane.textSize < 40
                        onClicked: pane.setStyle("readerSize", pane.textSize + 1)
                    }
                    Action {
                        text: pane.serif ? "Serif" : "Sans"
                        Accessible.name: "Typeface, " + text
                        onClicked: pane.setStyle("readerSerif", !pane.serif)
                    }
                    Action {
                        visible: pane.width >= 600
                        text: ["Narrow", "Medium", "Wide", "Widest"][[540, 680, 800, 960].indexOf(pane.measure)]
                        Accessible.name: "Column width, " + text
                        onClicked: {
                            const widths = [540, 680, 800, 960]
                            pane.setStyle("readerWidth", widths[(widths.indexOf(pane.measure) + 1) % widths.length])
                        }
                    }
                    Action {
                        objectName: "feriaReaderTheme"
                        text: pane.paletteName === "night" ? "Night" : pane.paletteName === "paper" ? "Paper" : "Sepia"
                        Accessible.name: "Change theme, " + text
                        onClicked: pane.setStyle("readerTheme",
                            pane.paletteName === "night" ? "paper" : pane.paletteName === "paper" ? "sepia" : "night")
                    }
                    Item { visible: pane.width < 650; Layout.fillWidth: true }
                    Action {
                        id: listen
                        objectName: "feriaReaderListen"
                        text: "Read aloud"
                        Accessible.name: narration.showing ? "Stop and hide Read aloud" : "Read aloud, Ctrl+Shift+U"
                        visible: Qt.platform.os === "windows"
                        enabled: !!pane.article
                        selected: narration.showing
                        onClicked: pane.toggleNarration()
                    }
                    Action {
                        text: "Find"
                        enabled: !!pane.article
                        selected: pane.finding
                        onClicked: pane.finding ? pane.dismissSearch() : pane.find()
                    }
                    Action {
                        objectName: "feriaReaderClose"
                        variant: "secondary"
                        text: "Done"
                        onClicked: pane.close()
                    }
                }
                FeriaReadAloud {
                    id: narration
                    Layout.fillWidth: true
                    page: pane.sourcePage
                    articleItem: prose
                    live: pane.current && pane.visible && !!pane.article
                    onReveal: offset => {
                        const line = column.y + prose.y + prose.positionToRectangle(offset).y
                        if (line < scroll.contentY || line + pane.textSize * 3 > scroll.contentY + scroll.height)
                            scroll.moveTo(line - scroll.height / 3)
                    }
                }
                Caption {
                    Layout.fillWidth: true
                    visible: !!narration.problem
                    text: narration.problem
                    wrapMode: Text.Wrap
                    Accessible.role: Accessible.StatusBar
                }
                RowLayout {
                    visible: pane.finding
                    Layout.fillWidth: true
                    TextField {
                        id: query
                        objectName: "feriaReaderFind"
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        implicitHeight: 36
                        maximumLength: 256
                        color: theme.ink
                        placeholderText: "Find in text"
                        placeholderTextColor: theme.inkDimmer
                        Accessible.name: placeholderText
                        font.family: theme.ui
                        font.pixelSize: 14
                        selectByMouse: true
                        leftPadding: 12; rightPadding: 12
                        background: Rectangle {
                            color: Qt.rgba(1,1,1,0.08)
                            radius: 8
                            border.color: query.activeFocus ? theme.gold : theme.edge
                        }
                        onTextChanged: pane.scan()
                        onAccepted: pane.step(1)
                    }
                    Caption { text: (pane.occurrence + 1) + " / " + pane.matches.length }
                    Action { text: "Previous"; enabled: pane.matches.length > 0; onClicked: pane.step(-1) }
                    Action { text: "Next"; enabled: pane.matches.length > 0; onClicked: pane.step(1) }
                }
            }
        }
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 3
            color: theme.edge
            Rectangle {
                height: parent.height
                width: parent.width * (pane.article ? pane.progress : 0)
                color: theme.gold
            }
        }
        Flickable {
            id: scroll
            objectName: "feriaReaderScroll"
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.VerticalFlick
            contentWidth: width
            contentHeight: column.height + column.y * 2
            ScrollBar.vertical: Colosseum.HouseScrollBar { flick: scroll }
            function moveTo(offset) {
                contentY = Math.max(0, Math.min(offset, contentHeight - height))
            }
            Column {
                id: column
                anchors.horizontalCenter: parent.horizontalCenter
                y: 44
                width: Math.max(0, Math.min(pane.measure, scroll.width - 56))
                spacing: 24
                Text {
                    width: parent.width
                    text: pane.titleText
                    textFormat: Text.PlainText
                    color: pane.ink
                    wrapMode: Text.Wrap
                    font.family: theme.display
                    font.weight: Font.DemiBold
                    font.pixelSize: Math.min(50, pane.textSize + 16)
                }
                Caption {
                    width: parent.width
                    visible: pane.truncated || pane.loading || !!pane.problem
                    text: pane.loading ? "Preparing text…" : pane.problem || "This page is long. Only the first part is shown."
                    color: pane.ink
                    wrapMode: Text.Wrap
                    elide: Text.ElideNone
                    Accessible.role: Accessible.StatusBar
                }
                TextEdit {
                    id: prose
                    objectName: "feriaReaderText"
                    width: parent.width
                    text: pane.article
                    textFormat: TextEdit.PlainText
                    color: pane.ink
                    readOnly: true
                    selectByMouse: true
                    persistentSelection: true
                    selectedTextColor: "#171411"
                    selectionColor: theme.gold
                    font.family: pane.serif ? theme.display : theme.ui
                    font.pixelSize: pane.textSize
                    wrapMode: TextEdit.Wrap
                    Accessible.name: "Reading text"
                    Keys.onPressed: function(event) {
                        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier)) return
                        const delta = scroll.height * 0.87
                        if (event.key === Qt.Key_Space || event.key === Qt.Key_PageDown)
                            scroll.moveTo(scroll.contentY + (event.modifiers & Qt.ShiftModifier ? -delta : delta))
                        else if (event.key === Qt.Key_PageUp) scroll.moveTo(scroll.contentY - delta)
                        else if (event.key === Qt.Key_Down) scroll.moveTo(scroll.contentY + 48)
                        else if (event.key === Qt.Key_Up) scroll.moveTo(scroll.contentY - 48)
                        else if (event.key === Qt.Key_Home) scroll.moveTo(0)
                        else if (event.key === Qt.Key_End) scroll.moveTo(scroll.contentHeight)
                        else return
                        event.accepted = true
                    }
                }
            }
        }
    }
}
