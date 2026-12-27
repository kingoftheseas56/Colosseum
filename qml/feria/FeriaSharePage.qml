pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs as Dialogs
import QtQuick.Layouts
import ".." as Colosseum
import "../account" as AccountUi

Dialog {
    id: panel
    objectName: "feriaSharePage"
    required property var deck
    required property bool presented
    signal message(string text)
    property var page: deck ? deck.activeBrowser : null
    readonly property bool available: !!(presented && page && page.visible && page.documentReady
        && page.siteOrigin && !page.secondaryPane && !page.loading && !page.closingSession
        && !page.rendererLost && !page.replacementLoadPending && !deck.quiescing && !page.browserRequests?.current
        && !page.browserRequests?.printPromptPending)
    property var owner: null
    property var job: null
    property int generation: -1
    property int documentId: -1
    property string sourceUrl: ""
    property bool quote: false
    property bool translating: false
    readonly property var languages: ({
        "English":"en", "Hindi":"hi", "Kannada":"kn", "Malayalam":"ml", "Tamil":"ta", "Telugu":"te",
        "Bengali":"bn", "Gujarati":"gu", "Marathi":"mr", "Punjabi":"pa", "Urdu":"ur", "Arabic":"ar",
        "Chinese (Simplified)":"zh-CN", "Chinese (Traditional)":"zh-TW", "Dutch":"nl", "French":"fr",
        "German":"de", "Indonesian":"id", "Italian":"it", "Japanese":"ja", "Korean":"ko", "Polish":"pl",
        "Portuguese":"pt", "Russian":"ru", "Spanish":"es", "Thai":"th", "Turkish":"tr", "Vietnamese":"vi"
    })
    property bool showCode: false
    property var code: ({})
    property string problem: ""
    readonly property bool current: !!(available && owner === page && deck.accountStore
        && generation === deck.accountStore.browserGeneration
        && documentId === page.navigationGeneration && sourceUrl === String(page.url))
    readonly property bool strip: !!(job && job.removed && clean.checked)
    readonly property string destination: current && job ? (strip ? job.clean : job.original) : ""
    readonly property bool hasCode: !!(current && job && showCode && code.cells)
    function begin(target, selection, translate) {
        if (!available || visible || job || translating) return false
        if (translate && (page.providerId !== "browser" || !selection || selection.length > 800)) return false
        owner = page
        generation = deck.accountStore.browserGeneration
        documentId = page.navigationGeneration
        sourceUrl = String(page.url)
        quote = !!selection && !translate
        if (!current) { release(); return false }
        if (translate) {
            translating = true
            language.currentIndex = 0
            passage.text = selection
        } else {
            job = deck.policy.sharePage(page, target || "", selection || "")
            if (!job) { release(); return false }
        }
        clean.checked = false
        open()
        return true
    }
    // This is an ordinary website navigation after confirmation. Do not
    // include the source address or contact a provider for previews.
    readonly property string translationAddress: {
        if (!current || !translating) return ""
        const code = languages[language.currentText]
        const text = passage.text
        if (!code || !text.trim() || text.length > 800 || /[\u0000-\u0008\u000B\u000C\u000E-\u001F]/.test(text)) return ""
        try {
            return "https://translate.google.com/?sl=auto&tl=" + code
                + "&text=" + encodeURIComponent(text) + "&op=translate"
        } catch (error) { return "" }
    }
    function translatePassage() {
        if (!opened || !current || !translationAddress) return
        const source = deck.entries[owner.accountSessionId]
        if (!source || source.browser !== owner || !deck.currentCommandSource(source)) { close(); return }
        const id = deck.openWebTab(true, true, translationAddress, "", source.hostWindow)
        if (id) close()
        else problem = "Could not open a private tab."
    }
    function discardLink() {
        if (picker.visible) picker.close()
        if (language.popup.visible) language.popup.close()
        translating = false
        passage.text = ""
        const previous = job
        job = null
        if (previous) previous.discard()
        code = {}
        showCode = false
        problem = ""
    }
    function release() {
        discardLink()
        owner = null
        sourceUrl = ""
        generation = documentId = -1
    }
    function refresh() {
        problem = ""
        code = current && job && showCode ? job.makeCode(strip) : {}
    }
    function copy(image) {
        if (!current || !job) return
        if (image ? !hasCode || !job.copyCode(strip) : !job.copyLink(strip)) {
            problem = "Couldn’t copy to the clipboard."
            return
        }
        close()
        message(image ? "QR code copied." : "Link copied.")
    }
    function save(url) {
        if (!hasCode || !visible || !job.saveCode(url, strip)) {
            problem = "Choose a writable local PNG file."
            return false
        }
        close()
        message("QR code saved.")
        return true
    }
    onStripChanged: if (job) refresh()
    onShowCodeChanged: refresh()
    // Remove the link and image immediately. Reset the properties tracked
    // by current when the panel closes, outside this binding evaluation.
    onCurrentChanged: if (!current && (visible || job)) {
        discardLink()
        Qt.callLater(function() { if (panel.visible && !panel.job) panel.close() })
    }
    onOpened: {
        if (translating) language.forceActiveFocus()
        else copyButton.forceActiveFocus()
    }
    onClosed: {
        const restore = current
        release()
        if (restore && available) page.forceActiveFocus()
    }
    Binding {
        target: panel.owner ? panel.owner.pageTools : null
        property: "suspended"
        value: true
        when: panel.visible && !!panel.owner
    }
    Dialogs.FileDialog {
        id: picker
        title: "Save QR code"
        nameFilters: ["PNG image (*.png)"]
        defaultSuffix: "png"
        fileMode: Dialogs.FileDialog.SaveFile
        onAccepted: if (panel.visible && panel.hasCode) panel.save(selectedFile)
    }
    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    width: Math.min(510, Math.max(0, parent ? parent.width - 26 : 510))
    height: Math.min(body.implicitHeight + 40, Math.max(0, parent ? parent.height - 28 : 620))
    x: parent ? Math.round((parent.width - width) / 2) : 0
    y: parent ? Math.round((parent.height - height) / 2) : 0
    padding: 20
    Colosseum.Theme { id: theme }
    background: Rectangle { color: theme.biblioWashTop; radius: 18; border.color: theme.edge }
    Overlay.modal: Rectangle { color: Qt.rgba(0, 0, 0, 0.48) }
    component Action: AccountUi.AccountButton {
        variant: "secondary"
        implicitWidth: Math.max(64, contentItem.implicitWidth + 24)
        implicitHeight: 36
    }
    component Label: Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        font.family: theme.ui
        font.pixelSize: 13
        color: theme.inkDim
    }
    contentItem: ColumnLayout {
        id: body
        spacing: 12
        Label {
            text: panel.translating ? "Translate selection" : panel.quote ? "Link to highlighted text" : "Share link"
            font.family: theme.display
            font.pixelSize: 26
            color: theme.ink
        }
        TextField {
            id: linkField
            objectName: "feriaShareUrl"
            visible: !panel.translating
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            implicitHeight: 38
            readOnly: true
            selectByMouse: true
            leftPadding: 10; rightPadding: 10
            Accessible.name: "Destination"
            text: panel.destination
            onTextChanged: cursorPosition = 0
            color: theme.ink
            font.family: theme.ui
            font.pixelSize: 13
            background: Rectangle { radius: 8; color: theme.glassTint; border.color: linkField.activeFocus ? theme.gold : theme.edge }
        }
        RowLayout {
            Layout.fillWidth: true
            visible: panel.translating
            Label { text: "Translate into"; Layout.fillWidth: false }
            FeriaBrowserPicker {
                id: language
                objectName: "feriaTranslateLanguage"
                label: "Translate into"
                model: Object.keys(panel.languages)
            }
            Label {
                Layout.fillWidth: false
                text: passage.text.length + " / 800"
                color: passage.text.length > 800 ? theme.gold : theme.inkDim
            }
        }
        FeriaPassageEdit {
            id: passage
            visible: panel.translating
            fieldName: "feriaTranslateText"
            label: "Text to send to Google Translate"
            placeholderText: "Enter up to 800 characters"
        }
        FeriaBrowserCheckBox {
            id: clean
            objectName: "feriaCleanLink"
            visible: !!(panel.job && panel.job.removed)
            text: "Remove known tracking parameters (" + (panel.job ? panel.job.removed : 0) + ")"
        }
        Label {
            visible: panel.quote
            text: "The link includes the selected words. Highlights depend on the page and browser."
        }
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 238
            Layout.minimumHeight: Math.max(112, panel.code.modules || 0)
            visible: panel.hasCode
            Canvas {
                id: qr
                objectName: "feriaShareCodeImage"
                anchors.centerIn: parent
                readonly property int modules: panel.code.modules || 1
                readonly property string cells: panel.hasCode ? panel.code.cells : ""
                width: Math.floor(Math.min(parent.width, parent.height) / modules) * modules
                height: width
                smooth: false
                antialiasing: false
                Accessible.role: Accessible.Graphic
                Accessible.name: "QR code for the displayed address"

                property bool prepared: false
                property bool rendered: false
                function refreshGrid() {
                    prepared = rendered = false
                    if (visible && available && width > 0) requestPaint()
                }
                onVisibleChanged: refreshGrid()
                onAvailableChanged: refreshGrid()
                onCellsChanged: refreshGrid()
                onWidthChanged: refreshGrid()
                onPaint: {
                    if (!visible || width < modules || cells.length !== modules * modules) return
                    const ctx = getContext("2d")
                    const unit = width / modules
                    ctx.fillStyle = "white"
                    ctx.fillRect(0, 0, width, height)
                    ctx.fillStyle = "black"
                    for (let i = 0; i < cells.length; ++i) {
                        if (cells.charCodeAt(i) === 49)
                            ctx.fillRect((i % modules) * unit, Math.floor(i / modules) * unit, unit, unit)
                    }
                    prepared = true
                }
                onPainted: rendered = prepared
            }
            // Keep the previous address hidden while a new grid is painted.
            Rectangle { anchors.fill: qr; visible: !qr.rendered; color: "white" }
        }
        RowLayout {
            visible: panel.hasCode
            Layout.alignment: Qt.AlignHCenter
            spacing: 10
            Action { objectName: "feriaCopyShareCode"; text: "Copy image"; onClicked: panel.copy(true) }
            Action { objectName: "feriaSaveShareCode"; text: "Save PNG"; onClicked: picker.open() }
        }
        Label {
            visible: panel.showCode && !panel.hasCode
            text: "This link can’t fit in a readable QR code. Copy the link instead."
        }
        Label {
            color: panel.problem ? theme.gold : theme.inkDim
            text: panel.problem || (panel.translating
                ? "Google Translate will receive the text above. It will appear in the address of a new private tab."
                : panel.page && panel.page.temporarySettings
                ? "Private tab. Saved images and clipboard copies can outlast this session."
                : "Check the address before sharing. QR codes are generated on this device.")
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Action {
                objectName: "feriaShowShareCode"
                visible: !panel.translating
                text: panel.showCode ? "Hide QR code" : "Show QR code"
                onClicked: panel.showCode = !panel.showCode
            }
            Item { Layout.fillWidth: true }
            Action { objectName: "feriaShareClose"; text: panel.translating ? "Cancel" : "Close"; variant: "link"; onClicked: panel.close() }
            Action {
                objectName: "feriaTranslateSend"
                visible: panel.translating
                text: "Send to Google"
                variant: "primary"
                enabled: !!panel.translationAddress
                onClicked: panel.translatePassage()
            }
            Action {
                id: copyButton
                visible: !panel.translating
                objectName: "feriaCopyShareLink"
                text: "Copy link"
                variant: "primary"
                enabled: !!panel.destination
                onClicked: panel.copy(false)
            }
        }
    }
}
