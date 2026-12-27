pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs as Dialogs
import QtQuick.Layouts
import QtWebEngine
import ".." as Colosseum
import "../account" as AccountUi
import "FeriaLocalFile.js" as LocalFile

// Opening a chosen document never adds a file URL to a browser tab, a
// session restore offer, the history list or the site's request handler.
Dialog {
    id: panel
    objectName: "feriaLocalDocument"
    required property var deck
    required property bool presented
    required property Item backdrop
    property var owner: null
    property int generation: -1
    property var holder: null
    property var view: null
    property string notice: ""
    property var pageOwner: deck ? deck.activeBrowser : null
    readonly property bool available: !!(deck && deck.ready && presented && pageOwner
        && pageOwner.visible && !pageOwner.closingSession
        && !pageOwner.browserRequests?.current && !pageOwner.browserRequests?.printPromptPending)
    readonly property bool current: available && pageOwner === owner
        && generation === deck.accountStore.browserGeneration
    property string pending: ""
    function begin(file) {
        if (visible || !available) return
        generation = deck.accountStore.browserGeneration
        owner = pageOwner
        notice = ""
        pending = file ? String(file) : ""
        open()
    }
    function readFile(url) {
        if (!visible || !current || view) return false
        if (!url) { notice = "Enter a local file path or choose Browse."; return false }
        const wrapper = surface.createObject(area)
        if (!wrapper) { notice = "Couldn’t open a document here."; return false }
        const source = deck.policy.openLocalDocument(wrapper, url)
        if ((!source.profile && !source.pdf) || !current) {
            wrapper.destroy()
            notice = source.error || "This page is no longer active."
            return false
        }
        holder = wrapper
        view = (source.pdf ? pdfViewer : viewer).createObject(wrapper, {record: source})
        if (!view) {
            releaseFile()
            notice = "Couldn’t create a document view."
            return false
        }
        notice = ""
        path.clear()
        view.forceActiveFocus()
        return true
    }
    function releaseFile() {
        if (view) {
            view.closingSession = true
            view.visible = false
            if (!view.record.pdf) view.stop()
            view = null
        }
        if (holder) holder.destroy()
        holder = null
        notice = ""
    }
    function chooseAnother() {
        releaseFile()
        path.forceActiveFocus()
    }
    onCurrentChanged: if (!current && visible) close()
    onOpened: {
        path.forceActiveFocus()
        if (pending) readFile(pending)
        pending = ""
    }
    onAboutToHide: picker.active = false
    onClosed: {
        const restore = current
        pending = ""
        releaseFile()
        path.clear()
        owner = null
        generation = -1
        if (restore && available) pageOwner.forceActiveFocus()
    }
    Binding {
        target: panel.owner ? panel.owner.pageTools : null
        property: "suspended"
        value: true
        when: panel.visible && !!panel.owner
    }
    modal: true
    focus: true
    closePolicy: view?.tools.findOpen || view?.record.pdf ? Popup.NoAutoClose : Popup.CloseOnEscape
    x: parent ? Math.round((parent.width - width) / 2) : 0
    y: parent ? Math.round((parent.height - height) / 2) : 0
    width: Math.max(0, Math.min(view ? 1550 : 620, (parent?.width || 640) - 24))
    height: Math.max(0, Math.min(view ? 1100 : chooser.implicitHeight + 44, (parent?.height || 600) - 24))
    padding: view ? 12 : 20
    Colosseum.Theme { id: theme }
    background: Rectangle { color: theme.biblioWashTop; radius: 16; border.color: theme.edge }
    Overlay.modal: Rectangle { color: Qt.rgba(0, 0, 0, 0.6) }

    component Action: AccountUi.AccountButton {
        implicitWidth: Math.max(64, contentItem.implicitWidth + 26)
        implicitHeight: 36
        variant: "secondary"
        Accessible.name: text
    }
    component Caption: Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        font.family: theme.ui
        font.pixelSize: 14
        color: theme.inkDim
    }
    Loader {
        id: picker
        active: false
        sourceComponent: Dialogs.FileDialog {
            title: "Open a local document in Feria"
            fileMode: Dialogs.FileDialog.OpenFile
            nameFilters: ["Documents and images (*.mhtml *.mht *.html *.htm *.txt *.pdf *.jpg *.jpeg *.png *.webp *.avif *.gif *.bmp)",
                          "Saved pages (*.mhtml *.mht *.html *.htm)", "PDF and text (*.pdf *.txt)",
                          "Images (*.jpg *.jpeg *.png *.webp *.avif *.gif *.bmp)"]
            onAccepted: { panel.readFile(selectedFile); picker.active = false }
            onRejected: picker.active = false
        }
        onLoaded: item.open()
    }
    contentItem: Item {
        // Handle Escape on the focused document before the shell or a popup
        // can turn the same key into a second Back after clearing a selection.
        Keys.onShortcutOverride: event => {
            if (event.key === Qt.Key_Escape && panel.view?.record.pdf) event.accepted = true
        }
        Keys.onEscapePressed: event => {
            const pdf = panel.view
            if (!pdf?.record.pdf) { event.accepted = false; return }
            event.accepted = true
            if (event.isAutoRepeat) return
            if (pdf.tools.findOpen) pdf.tools.closeFind(true)
            else if (pdf.hasEscapeAction) pdf.backStep()
            else panel.close()
        }
        ColumnLayout {
            id: chooser
            width: parent.width
            visible: !panel.view
            spacing: 14
            Caption {
                text: "Open a file"
                font.family: theme.display
                font.pixelSize: 26
                color: theme.ink
            }
            Caption {
                text: "Read a saved page, PDF, text file or image up to 64 MB. Offline view blocks scripts and external files. Use a single web archive for pages with pictures."
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                TextField {
                    id: path
                    objectName: "feriaLocalPath"
                    Layout.fillWidth: true; Layout.minimumWidth: 0
                    implicitHeight: 38
                    leftPadding: 12; rightPadding: 12
                    placeholderText: "Local file path"
                    Accessible.name: placeholderText
                    color: theme.ink; placeholderTextColor: theme.inkDimmer
                    font.family: theme.ui; font.pixelSize: 14
                    verticalAlignment: TextInput.AlignVCenter
                    selectByMouse: true
                    background: Rectangle {
                        radius: 8; color: theme.glassHi
                        border.color: path.activeFocus ? theme.gold : theme.edge
                    }
                    onAccepted: panel.readFile(LocalFile.fromInput(text))
                    onTextChanged: if (text) panel.notice = ""
                }
                Action {
                    objectName: "feriaLocalBrowse"
                    text: "Browse…"
                    onClicked: picker.active = true
                }
            }
            Caption { visible: !!panel.notice; text: panel.notice; color: theme.gold }
            RowLayout {
                Layout.fillWidth: true
                Item { Layout.fillWidth: true }
                Action { text: "Cancel"; onClicked: panel.close() }
                Action {
                    objectName: "feriaLocalOpen"
                    text: "Open offline"
                    variant: "primary"
                    enabled: !!path.text.trim()
                    onClicked: panel.readFile(LocalFile.fromInput(path.text))
                }
            }
        }
        ColumnLayout {
            anchors.fill: parent
            spacing: 8
            RowLayout {
                visible: !!panel.view
                Layout.fillWidth: true
                spacing: 6
                Caption {
                    objectName: "feriaLocalTitle"
                    Layout.minimumWidth: 0
                    text: panel.view ? "Offline  ·  " + panel.view.record.name : ""
                    wrapMode: Text.NoWrap
                    elide: Text.ElideMiddle
                    color: theme.ink
                }
                Loader {
                    active: !!panel.view && panel.width >= 710
                    visible: active
                    sourceComponent: FeriaZoomControls { tools: panel.view?.tools || null }
                }
                FeriaPageToolButton {
                    objectName: "feriaLocalFind"
                    iconSource: "../../assets/icons/lucide/search.svg"
                    helpText: "Find in document (Ctrl+F)"
                    enabled: !!panel.view && panel.view.documentReady
                    onClicked: panel.view.tools.openFind()
                }
                Action {
                    objectName: "feriaLocalAnother"
                    text: "Open another"
                    onClicked: panel.chooseAnother()
                }
                Action {
                    objectName: "feriaLocalClose"
                    text: "Done"
                    onClicked: panel.close()
                }
            }
            Caption {
                objectName: "feriaLocalNotice"
                visible: !!panel.view && !!panel.notice
                text: panel.notice
                color: theme.gold
            }
            Item {
                id: area
                Layout.fillWidth: true; Layout.fillHeight: true
                clip: true
            }
        }
        Shortcut { sequence: "Ctrl+W"; enabled: panel.visible; onActivated: panel.close() }
        Shortcut { sequence: "Ctrl+O"; enabled: panel.visible; onActivated: panel.chooseAnother() }
    }
    Component {
        id: surface
        Item {
            anchors.fill: parent
            FeriaFindBar {
                objectName: "feriaLocalFindPanel"
                z: 20
                tools: panel.view?.tools || null
                backdrop: panel.backdrop
                width: Math.min(382, Math.max(0, area.width - 16))
                x: area.width - width - 8
                y: 8
            }
        }
    }
    Component { id: pdfViewer; FeriaLocalPdf { anchors.fill: parent; viewerPanel: panel } }
    Component {
        id: viewer
        WebEngineView {
            id: page
            objectName: "feriaOfflineView"
            required property var record
            anchors.fill: parent
            profile: record.profile
            property bool closingSession: false
            property bool documentReady: false
            property int navigationGeneration: 0
            readonly property bool secondaryPane: false
            readonly property alias tools: pageTools
            FeriaPageTools { id: pageTools; browser: page; allowFocusProbe: false }
            settings.localContentCanAccessFileUrls: false
            settings.localContentCanAccessRemoteUrls: false
            settings.dnsPrefetchEnabled: false
            settings.localStorageEnabled: false
            settings.javascriptEnabled: false
            settings.javascriptCanOpenWindows: false
            settings.javascriptCanAccessClipboard: false
            settings.navigateOnDropEnabled: false
            settings.fullScreenSupportEnabled: false
            settings.screenCaptureEnabled: false
            settings.playbackRequiresUserGesture: true
            settings.unknownUrlSchemePolicy: WebEngineSettings.DisallowUnknownUrlSchemes
            settings.pdfViewerEnabled: false
            settings.pluginsEnabled: false
            backgroundColor: "white"
            onNavigationRequested: request => {
                if (closingSession || !request.isMainFrame || request.hasFormData
                        || String(request.url).split("#")[0] !== String(record.url)) {
                    request.reject()
                    if (request.isMainFrame && !closingSession)
                        panel.notice = "Links to other pages are blocked in offline view."
                }
            }
            onLoadingChanged: info => {
                if (closingSession) return
                if (info.status === WebEngineView.LoadStartedStatus) {
                    ++navigationGeneration
                    documentReady = false
                } else if (info.status === WebEngineView.LoadSucceededStatus) {
                    documentReady = true
                } else if (info.status === WebEngineView.LoadFailedStatus && !documentReady) {
                    panel.notice = "Couldn’t read this file. Choose another document."
                }
            }
            onRenderProcessTerminated: {
                documentReady = false
                if (!closingSession) panel.notice = "The document stopped responding. Open it again to retry."
            }
            onContextMenuRequested: request => request.accepted = true
            onPermissionRequested: permission => { if (permission.isValid) permission.deny() }
            onCertificateError: error => error.rejectCertificate()
            onDesktopMediaRequested: request => request.cancel()
            onSelectClientCertificate: selection => selection.selectNone()
            onWebAuthUxRequested: request => request.cancel()
            onFileSystemAccessRequested: request => request.reject()
            onFileDialogRequested: request => { request.accepted = true; request.dialogReject() }
            onAuthenticationDialogRequested: request => { request.accepted = true; request.dialogReject() }
            onJavaScriptDialogRequested: request => { request.accepted = true; request.dialogReject() }
            onFullScreenRequested: request => request.reject()
            Connections {
                target: page.profile
                function onDownloadRequested(download) { download.cancel() }
            }
            Component.onCompleted: {
                panel.deck.policy.registerRuntimeView(page)
                url = record.url
            }
        }
    }
}
