pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

FocusScope {
    id: root
    objectName: "vaultStorageSheet"
    required property var adapter
    property real bottomInset: 0
    property bool open: false
    property bool editingIgnore: false
    property Item returnFocus: null
    property Item confirmationInvoker: null
    property var pendingSource: null
    readonly property bool touchLayout: (Qt.platform.os === "android" || root.Window.window?.androidHost === true)
        && root.Window.window?.televisionMode !== true
    signal dismissed()
    signal addFolderRequested()
    signal allowAccessRequested()
    signal connectServerRequested()
    signal editFolderRequested(string path)
    signal viewFolderRequested(string path)

    VaultTheme { id: theme }
    component SourceButton: VaultLibraryButton { coolPalette: true }

    visible: open || slide.running
    onOpenChanged: if (!open) {
        pendingSource = null
        confirmationInvoker = null
        editingIgnore = false
    }

    function restoreFocus(target) {
        Qt.callLater(function() {
            if (target && target.visible && target.enabled)
                target.forceActiveFocus(Qt.PopupFocusReason)
        })
    }

    function show(invoker) {
        returnFocus = invoker || null
        editingIgnore = false
        pendingSource = null
        open = true
        restoreFocus(closeButton)
    }

    function cancelForget() {
        pendingSource = null
        restoreFocus(confirmationInvoker || closeButton)
        confirmationInvoker = null
    }

    function finishEditing() {
        editingIgnore = false
        restoreFocus(patternsButton)
    }

    function close() {
        if (pendingSource) {
            cancelForget()
        } else if (editingIgnore) {
            finishEditing()
        } else if (open) {
            open = false
            dismissed()
            restoreFocus(returnFocus)
        }
    }

    Keys.onEscapePressed: event => { root.close(); event.accepted = true }

    Rectangle {
        anchors.fill: parent
        color: theme.vaultScrim
        opacity: root.open ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: theme.vaultMotionDuration } }
        MouseArea { anchors.fill: parent; onClicked: root.close() }
    }

    Rectangle {
        id: panel
        objectName: "vaultSourcesPanel"
        x: root.open ? root.width - width - 24 : root.width + 24
        y: theme.vaultSidebarTop
        width: Math.min(theme.vaultSheetWidth, root.width - 48)
        height: Math.min(Math.max(0, root.height - y - Math.max(24, root.bottomInset + 8)),
                         root.pendingSource ? panelContent.implicitHeight + 40 : root.height)
        radius: theme.vaultRadius
        color: theme.background
        border.color: theme.edge
        Behavior on x { NumberAnimation { id: slide; duration: theme.vaultMotionDuration; easing.type: Easing.OutCubic } }
        MouseArea { anchors.fill: parent }

        Rectangle {
            objectName: "vaultSourcesReadabilitySurface"
            anchors.fill: parent
            anchors.margins: 1
            radius: panel.radius - 1
            color: panel.color
        }

        ColumnLayout {
            id: panelContent
            anchors.fill: parent
            anchors.margins: 20
            spacing: 12
            enabled: root.open

            RowLayout {
                Layout.fillWidth: true
                Text {
                    objectName: "vaultSourcesTitle"
                    Layout.fillWidth: true
                    text: root.pendingSource ? qsTr("Forget this source?")
                          : root.editingIgnore ? qsTr("Ignore patterns") : qsTr("Sources")
                    color: theme.ink
                    font.family: theme.display
                    font.pixelSize: theme.vaultSectionTitle
                    wrapMode: Text.Wrap
                }
                SourceButton {
                    id: closeButton
                    objectName: "vaultSourcesClose"
                    implicitHeight: root.touchLayout || Qt.platform.os === "android" ? 44 : 32
                    implicitWidth: implicitHeight
                    Layout.minimumWidth: implicitWidth
                    Layout.minimumHeight: implicitHeight
                    centerContent: true
                    quiet: true
                    iconPath: root.pendingSource || root.editingIgnore
                              ? "../assets/icons/lucide/arrow-left.svg" : "../assets/icons/lucide/x.svg"
                    accessibleName: root.pendingSource || root.editingIgnore ? qsTr("Back to sources") : qsTr("Close sources")
                    onClicked: root.close()
                }
            }

            Text {
                objectName: "vaultSourcesSubtitle"
                Layout.fillWidth: true
                visible: root.editingIgnore
                text: qsTr("One pattern per line. Matching files stay outside your library.")
                wrapMode: Text.Wrap
                color: theme.inkDimmer
                font.family: theme.ui
                font.pixelSize: theme.vaultBody
            }

            Flow {
                visible: !root.editingIgnore && !root.pendingSource
                Layout.fillWidth: true
                spacing: 8
                SourceButton {
                    objectName: "vaultSourcesAddFolder"
                    text: qsTr("Add folder")
                    iconPath: "../assets/icons/lucide/folder-open.svg"
                    primary: true
                    onClicked: root.addFolderRequested()
                }
                SourceButton {
                    objectName: "vaultSourcesConnectServer"
                    text: qsTr("Connect a server")
                    onClicked: root.connectServerRequested()
                }
            }

            Rectangle {
                visible: !root.editingIgnore && !root.pendingSource
                Layout.fillWidth: true
                implicitHeight: 1
                color: theme.edge
            }

            Text {
                visible: !root.editingIgnore && !root.pendingSource
                text: qsTr("Local folders")
                color: theme.ink
                font.family: theme.ui
                font.pixelSize: theme.vaultBody
                font.weight: Font.DemiBold
            }

            ListView {
                id: folders
                objectName: "vaultSourcesFolderList"
                visible: !root.editingIgnore && !root.pendingSource
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 8
                boundsBehavior: Flickable.StopAtBounds
                model: root.adapter.roots
                ScrollBar.vertical: HouseScrollBar { id: folderBar; flick: folders; glassStyle: true }
                delegate: Rectangle {
                    id: folder
                    required property var modelData
                    width: folders.width - (folderBar.policy === ScrollBar.AlwaysOn ? folderBar.width : 0)
                    height: details.implicitHeight + 24
                    color: "transparent"

                    ColumnLayout {
                        id: details
                        x: 12; y: 12
                        width: parent.width - 24
                        spacing: 8
                        RowLayout {
                            Layout.fillWidth: true
                            SourceIdentity { Layout.fillWidth: true; sourceData: folder.modelData }
                            SourceButton {
                                id: actionsButton
                                objectName: "vaultSourcesFolderActions"
                                readonly property Menu actionMenu: actions
                                text: qsTr("Actions")
                                accessibleName: qsTr("Actions for %1").arg(folder.modelData.name)
                                quiet: true
                                centerContent: true
                                selected: actionMenu.opened
                                onClicked: actionMenu.open()
                            }
                        }
                        Text {
                            objectName: "vaultSourcesStatusText"
                            Layout.fillWidth: true
                            text: [folder.modelData.subtitle, folder.modelData.state].filter(Boolean).join(" · ")
                            elide: Text.ElideRight
                            color: folder.modelData.offline ? theme.ink : theme.inkDim
                            font.family: theme.ui
                            font.pixelSize: theme.vaultCaption
                        }
                        Flow {
                            Layout.fillWidth: true
                            spacing: 6
                            SourceButton {
                                objectName: "vaultSourcesViewFolder"
                                text: qsTr("View in library")
                                width: Math.min(implicitWidth, parent.width)
                                implicitHeight: root.touchLayout ? 44 : 34
                                visible: !folder.modelData.synthetic && !!root.adapter.library
                                    && typeof root.adapter.library.folderImportTitles === "function"
                                onClicked: root.viewFolderRequested(folder.modelData.path)
                            }
                            SourceButton {
                                objectName: "vaultSourcesAllowAccess"
                                text: qsTr("Allow access again")
                                width: Math.min(implicitWidth, parent.width)
                                primary: true
                                implicitHeight: root.touchLayout ? 44 : 34
                                visible: !!folder.modelData.accessOff
                                onClicked: root.allowAccessRequested()
                            }
                        }
                    }
                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: 1
                        color: theme.edge
                    }
                    Menu {
                        id: actions
                        objectName: "vaultSourcesActionsMenu"
                        parent: actionsButton
                        x: actionsButton.width - width
                        y: actionsButton.height
                        width: 206
                        padding: 5
                        popupType: Popup.Item
                        background: Rectangle {
                            radius: theme.vaultControlRadius
                            color: theme.vaultSurface
                            border.color: theme.edge
                        }
                        FolderAction {
                            objectName: "vaultSourcesRescan"
                            text: qsTr("Rescan folder")
                            enabled: !root.adapter.busy && !folder.modelData.accessOff
                            onTriggered: root.adapter.rescan(folder.modelData.path)
                        }
                        FolderAction {
                            objectName: "vaultSourcesEditFolder"
                            text: qsTr("Edit included files")
                            visible: !folder.modelData.synthetic
                                && typeof root.adapter.library?.openFolderSelection === "function"
                            enabled: !root.adapter.busy && !folder.modelData.offline
                            onTriggered: root.editFolderRequested(folder.modelData.path)
                        }
                        FolderAction {
                            objectName: "vaultSourcesForget"
                            text: qsTr("Remove from Vault")
                            onTriggered: {
                                root.confirmationInvoker = actionsButton
                                root.pendingSource = { name: folder.modelData.name, path: folder.modelData.path }
                                root.restoreFocus(cancelButton)
                            }
                        }
                        Connections {
                            target: root
                            function onOpenChanged() { if (!root.open) actions.close() }
                        }
                    }
                }
                Text {
                    visible: folders.count === 0
                    width: parent.width
                    text: qsTr("No folders added yet.")
                    color: theme.inkDim
                    font.family: theme.ui
                    font.pixelSize: theme.vaultBody
                }
            }

            SourceButton {
                id: patternsButton
                objectName: "vaultEditIgnorePatterns"
                // A button wider than a small panel must not widen the column and push Close off it.
                Layout.maximumWidth: panel.width - 40
                visible: !root.editingIgnore && !root.pendingSource
                text: qsTr("Ignore patterns")
                iconPath: "../assets/icons/lucide/sliders-horizontal.svg"
                onClicked: {
                    ignoreInput.text = root.adapter.scanIgnore().join("\n")
                    root.editingIgnore = true
                    root.restoreFocus(ignoreInput)
                }
            }

            ScrollView {
                visible: root.editingIgnore
                Layout.fillWidth: true
                Layout.fillHeight: true
                TextArea {
                    id: ignoreInput
                    objectName: "vaultIgnorePatterns"
                    color: theme.ink
                    font.family: theme.ui
                    font.pixelSize: theme.vaultBody
                    wrapMode: TextEdit.Wrap
                    background: Rectangle {
                        radius: theme.vaultControlRadius
                        color: theme.vaultSurface
                        border.color: ignoreInput.activeFocus ? theme.inkDim : theme.edge
                    }
                }
            }

            RowLayout {
                visible: root.editingIgnore
                Layout.alignment: Qt.AlignRight
                SourceButton {
                    objectName: "vaultCancelIgnorePatterns"
                    text: qsTr("Cancel")
                    onClicked: root.finishEditing()
                }
                SourceButton {
                    objectName: "vaultSaveIgnorePatterns"
                    text: qsTr("Save patterns")
                    primary: true
                    onClicked: {
                        root.adapter.setScanIgnore(ignoreInput.text.split(/\r?\n/).map(s => s.trim()).filter(s => s.length))
                        root.finishEditing()
                    }
                }
            }

            ColumnLayout {
                objectName: "vaultForgetSourceConfirmation"
                visible: !!root.pendingSource
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 14
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: selectedFolder.implicitHeight + 24
                    radius: theme.vaultControlRadius
                    color: theme.vaultSurface
                    border.color: theme.edge
                    SourceIdentity {
                        id: selectedFolder
                        anchors.fill: parent
                        anchors.margins: 12
                        sourceData: root.pendingSource
                        pathObjectName: "vaultForgetSourcePath"
                    }
                }
                Text {
                    Layout.fillWidth: true
                    text: qsTr("Vault will stop watching this folder and remove its entries from your library. Your files stay on your drive.")
                    wrapMode: Text.Wrap
                    color: theme.inkDim
                    font.family: theme.ui
                    font.pixelSize: theme.vaultBody
                }
                RowLayout {
                    Layout.alignment: Qt.AlignRight
                    SourceButton {
                        id: cancelButton
                        objectName: "vaultCancelForgetSource"
                        text: qsTr("Cancel")
                        onClicked: root.cancelForget()
                    }
                    SourceButton {
                        objectName: "vaultConfirmForgetSource"
                        text: qsTr("Forget source")
                        onClicked: {
                            const path = root.pendingSource.path
                            root.cancelForget()
                            root.adapter.forgetRoot(path)
                        }
                    }
                }
                Item { Layout.fillHeight: true }
            }
        }
    }

    component FolderAction: MenuItem {
        id: action
        implicitHeight: root.touchLayout ? 44 : 36
        leftPadding: 10
        rightPadding: 10
        contentItem: Text {
            text: action.text
            textFormat: Text.PlainText
            font.family: theme.ui
            font.pixelSize: theme.vaultBody
            color: action.enabled ? theme.ink : theme.inkDimmer
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }
        background: Rectangle {
            radius: theme.vaultControlRadius
            color: action.highlighted || action.activeFocus ? theme.vaultSurfaceHi : "transparent"
            border.color: action.visualFocus ? theme.inkDim : "transparent"
        }
    }

    component SourceIdentity: RowLayout {
        id: identity
        required property var sourceData
        property string pathObjectName: "vaultSourcesPathText"
        spacing: 10
        Rectangle {
            Layout.preferredWidth: 34
            Layout.preferredHeight: 34
            radius: theme.vaultControlRadius
            color: theme.vaultSurface
            border.color: theme.edge
            Image {
                anchors.centerIn: parent
                source: "../assets/icons/lucide/folder-open.svg"
                width: 17; height: 17
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2
            Text {
                Layout.fillWidth: true
                text: identity.sourceData?.name || qsTr("Folder")
                color: theme.ink
                font.family: theme.ui
                font.pixelSize: theme.vaultBody
                font.weight: Font.DemiBold
                elide: Text.ElideMiddle
            }
            Text {
                objectName: identity.pathObjectName
                Layout.fillWidth: true
                text: identity.sourceData?.displayPath || identity.sourceData?.path || ""
                textFormat: Text.PlainText
                color: theme.inkDim
                font.family: theme.ui
                font.pixelSize: theme.vaultSmall
                elide: Text.ElideMiddle
            }
        }
    }
}
