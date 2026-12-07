// Select a storage location before the Vault reviews the import scope.
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Qt.labs.folderlistmodel

FocusScope {
    id: chooser
    objectName: "vaultFolderChooser"
    property Item backdrop: null
    // Storage places: [{label, path, removable}]. The page fills it from PlatformRuntime.
    property var volumes: []
    property string currentPath: ""
    property bool desktop: false
    property string pathError: ""
    readonly property bool compact: width < 540
    // A landscape phone leaves little height: tighter type and spacing so the folder list gets the room.
    readonly property bool shortHeight: height > 0 && height < 380
    readonly property bool atPlaces: currentPath === ""
    readonly property var volume: volumeFor(currentPath)
    readonly property string volumeLabel: atPlaces ? qsTr("Storage")
        : volume ? volume.label : "/"
    readonly property string pathSeparator: "  ›  "
    readonly property string relativeLocation: {
        if (atPlaces || !volume) return ""
        return currentPath.slice(volume.path.length).split("/").filter(s => s.length > 0).join(pathSeparator)
    }
    readonly property int rowHeight: Math.max(theme.vaultRowHeight, 44)
    signal addRequested(string path)
    signal cancelRequested()

    function volumeFor(path) {
        let best = null
        const windows = Qt.platform.os === "windows"
        const target = windows ? path.toLowerCase() : path
        for (const v of volumes) {
            const mount = windows ? v.path.toLowerCase() : v.path
            if (target === mount || target.startsWith(mount.endsWith("/") ? mount : mount + "/"))
                if (!best || v.path.length > best.path.length) best = v
        }
        return best
    }
    function hiddenFolder(path) { return !desktop && /\/Android\/(data|obb)$/.test(path) }
    function urlFor(path) {
        const encoded = path.split("/").map((part, i) => i === 0 && /^[a-z]:$/i.test(part)
                                                        ? part : encodeURIComponent(part)).join("/")
        return Qt.url(path.startsWith("//") ? "file:" + encoded
                     : path.startsWith("/") ? "file://" + encoded : "file:///" + encoded)
    }
    function enteredPath(value) {
        let path = value.trim().replace(/\\/g, "/")
        if (/^[a-z]:$/i.test(path)) path += "/"
        if (!(path.startsWith("/") || /^[a-z]:\//i.test(path))) {
            pathError = qsTr("Enter the full folder path.")
            return ""
        }
        return path
    }
    function open(path) {
        pathError = ""
        currentPath = path
        pathField.text = path
    }
    function reviewPath() {
        const path = desktop && pathField.text !== currentPath ? enteredPath(pathField.text) : currentPath
        if (path) addRequested(path)
    }
    function goToPath() {
        const path = enteredPath(pathField.text)
        if (path) open(path)
    }
    function up() {
        if (atPlaces) return
        if (volume && currentPath === volume.path) { open(""); return }
        const cut = currentPath.lastIndexOf("/")
        open(cut === 2 && /^[a-z]:/i.test(currentPath) ? currentPath.slice(0, 3)
             : cut > 0 ? currentPath.slice(0, cut) : cut === 0 && currentPath !== "/" ? "/" : "")
    }
    // Back steps up a level first; only the places level closes the chooser.
    function handleBack() {
        if (atPlaces) return false
        up()
        return true
    }
    Component.onCompleted: {
        // A single storage place has nothing to choose between: open straight into it.
        if (currentPath) pathField.text = currentPath
        else if (!desktop && volumes.length === 1) open(volumes[0].path)
    }

    focus: true
    Keys.onEscapePressed: event => { event.accepted = true; chooser.cancelRequested() }

    component NavigationButton: VaultLibraryButton {
        matte: true
        centerContent: true
        Layout.preferredWidth: 38
        ToolTip.text: accessibleName
        ToolTip.visible: hovered
        ToolTip.delay: 450
    }

    // One tappable folder row, in the same style as the Vault folder screen's rows.
    component ChooserRow: Rectangle {
        id: row
        property string entryName: ""
        signal activated()
        Theme { id: skin }
        radius: skin.vaultControlRadius
        color: tap.pressed || tap.containsMouse || row.activeFocus ? skin.vaultImportInset : "transparent"
        activeFocusOnTab: true
        Keys.onReturnPressed: row.activated()
        Keys.onSpacePressed: row.activated()
        Rectangle {
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            height: 1
            color: skin.vaultImportEdge
            opacity: 0.45
        }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 8
            anchors.rightMargin: 8
            spacing: 10
            Image {
                Layout.preferredWidth: 16; Layout.preferredHeight: 16
                source: "../assets/icons/lucide/folder-open.svg"
                opacity: 0.75
            }
            Text {
                Layout.fillWidth: true
                text: row.entryName
                textFormat: Text.PlainText
                color: skin.ink
                font.family: skin.ui
                font.pixelSize: skin.vaultBody
                elide: Text.ElideRight
            }
            Image {
                Layout.preferredWidth: 16; Layout.preferredHeight: 16
                source: "../assets/icons/lucide/chevron-right.svg"
                opacity: 0.75
            }
        }
        MouseArea {
            id: tap
            objectName: "vaultFolderChooserRow"
            anchors.fill: parent
            hoverEnabled: true
            onClicked: row.activated()
        }
        Accessible.role: Accessible.Button
        Accessible.name: qsTr("Open %1").arg(row.entryName)
        Accessible.onPressAction: row.activated()
    }

    Theme { id: theme }
    FolderListModel {
        id: folders
        folder: chooser.atPlaces ? "" : chooser.urlFor(chooser.currentPath)
        showFiles: false
        showDirs: true
        showDotAndDotDot: false
        showHidden: false
        sortField: FolderListModel.Name
    }

    Rectangle {
        anchors.fill: parent
        radius: theme.vaultRadius
        color: theme.vaultImportBase
        border.color: theme.vaultImportEdge
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: chooser.compact || chooser.shortHeight ? 12 : 22
        spacing: chooser.shortHeight ? 6 : 12
        RowLayout {
            Layout.fillWidth: true
            ColumnLayout {
                Layout.fillWidth: true
                spacing: chooser.shortHeight ? 2 : 6
                Text {
                    objectName: "vaultFolderChooserTitle"
                    Layout.fillWidth: true
                    text: qsTr("Choose a folder")
                    color: theme.ink
                    font.family: theme.display
                    font.pixelSize: chooser.compact || chooser.shortHeight ? theme.vaultSectionTitle : theme.vaultPageTitle
                    wrapMode: Text.Wrap
                }
                Text {
                    Layout.fillWidth: true
                    text: chooser.desktop ? qsTr("Browse a drive or paste a folder path.")
                                           : chooser.atPlaces ? qsTr("Choose where your files are.")
                                           : qsTr("Open folders until you reach the one to add.")
                    color: theme.inkDim
                    font.family: theme.ui
                    font.pixelSize: theme.vaultBody
                    wrapMode: Text.Wrap
                }
            }
            VaultLibraryButton {
                objectName: "vaultCloseFolderChooser"
                matte: true
                Layout.preferredWidth: 38
                Layout.alignment: Qt.AlignVCenter
                centerContent: true
                padding: 0
                iconPath: "../assets/icons/lucide/x.svg"
                iconSize: 24
                accessibleName: qsTr("Close folder chooser")
                onClicked: chooser.cancelRequested()
            }
        }
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: visible ? 40 : 0
            visible: !chooser.desktop
            color: theme.vaultImportPanel
            border.color: theme.vaultImportEdge
            radius: theme.vaultControlRadius
            objectName: "vaultFolderChooserBreadcrumb"
            Accessible.role: Accessible.StaticText
            Accessible.name: chooser.relativeLocation
                ? qsTr("%1, %2").arg(chooser.volumeLabel).arg(chooser.relativeLocation) : chooser.volumeLabel
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                spacing: 9
                VaultAction {
                    objectName: "vaultFolderChooserUp"
                    visible: !chooser.atPlaces
                    Layout.preferredWidth: 34
                    Layout.preferredHeight: 34
                    quiet: true
                    accessibleName: qsTr("Up one folder")
                    Image {
                        anchors.centerIn: parent
                        width: 16; height: 16
                        source: "../assets/icons/lucide/arrow-left.svg"
                    }
                    onTriggered: chooser.up()
                }
                Image {
                    Layout.preferredWidth: 18
                    Layout.preferredHeight: 18
                    source: "../assets/icons/lucide/folder-open.svg"
                    opacity: 0.75
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Text {
                        objectName: "vaultFolderChooserVolumeLabel"
                        Layout.maximumWidth: chooser.relativeLocation ? Math.max(64, chooser.width * 0.39) : chooser.width - 70
                        text: chooser.volumeLabel
                        textFormat: Text.PlainText
                        color: theme.inkDim
                        font.family: theme.ui
                        font.pixelSize: theme.vaultCaption
                        elide: Text.ElideRight
                    }
                    Text {
                        visible: chooser.relativeLocation.length > 0
                        text: chooser.pathSeparator
                        textFormat: Text.PlainText
                        color: theme.inkDim
                        font.family: theme.ui
                        font.pixelSize: theme.vaultCaption
                        font.weight: Font.DemiBold
                    }
                    Text {
                        objectName: "vaultFolderChooserLocationLabel"
                        Layout.fillWidth: true
                        text: chooser.relativeLocation
                        textFormat: Text.PlainText
                        color: theme.ink
                        font.family: theme.ui
                        font.pixelSize: theme.vaultCaption
                        font.weight: Font.DemiBold
                        elide: Text.ElideLeft
                    }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            visible: chooser.desktop
            NavigationButton {
                objectName: "vaultFolderChooserDesktopUp"
                iconPath: "../assets/icons/lucide/arrow-left.svg"
                accessibleName: qsTr("Up one folder")
                enabled: !chooser.atPlaces
                onClicked: chooser.up()
            }
            TextField {
                id: pathField
                objectName: "vaultFolderChooserPath"
                Layout.fillWidth: true
                placeholderText: qsTr("Folder path")
                Accessible.name: placeholderText
                color: theme.ink
                placeholderTextColor: theme.vaultImportMuted
                selectByMouse: true
                font.family: theme.ui
                font.pixelSize: theme.vaultBody
                onAccepted: chooser.goToPath()
                background: Rectangle {
                    color: theme.vaultImportPanel
                    border.color: pathField.activeFocus ? theme.vaultImportBrass : theme.vaultImportEdge
                    radius: theme.vaultControlRadius
                }
            }
            NavigationButton {
                objectName: "vaultFolderChooserGo"
                iconPath: "../assets/icons/lucide/chevron-right.svg"
                accessibleName: qsTr("Open folder path")
                enabled: pathField.text.trim().length > 0
                onClicked: chooser.goToPath()
            }
            NavigationButton {
                objectName: "vaultFolderChooserDrives"
                iconPath: "../assets/icons/lucide/folder-open.svg"
                accessibleName: qsTr("Choose a drive")
                onClicked: chooser.open("")
            }
        }
        Text {
            visible: chooser.pathError.length > 0
            text: chooser.pathError
            color: theme.vaultImportBrass
            Layout.fillWidth: true
            wrapMode: Text.Wrap
        }
        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: theme.vaultImportEdge }
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: chooser.rowHeight

            ListView {
                id: places
                objectName: "vaultFolderChooserPlaces"
                anchors.fill: parent
                visible: chooser.atPlaces
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: chooser.volumes
                ScrollBar.vertical: HouseScrollBar { flick: places; glassStyle: true }
                delegate: ChooserRow {
                    required property var modelData
                    width: places.width - 12
                    height: chooser.rowHeight
                    entryName: modelData.label
                    onActivated: chooser.open(modelData.path)
                }
            }
            ListView {
                id: list
                objectName: "vaultFolderChooserEntries"
                anchors.fill: parent
                visible: !chooser.atPlaces
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: folders
                ScrollBar.vertical: HouseScrollBar { flick: list; glassStyle: true }
                delegate: ChooserRow {
                    required property string filePath
                    required property string fileName
                    // Android/data and Android/obb are never offered.
                    readonly property bool allowed: !chooser.hiddenFolder(filePath)
                    visible: allowed
                    enabled: allowed
                    width: list.width - 12
                    height: allowed ? chooser.rowHeight : 0
                    entryName: fileName
                    onActivated: chooser.open(filePath)
                }
            }
            Text {
                anchors.centerIn: parent
                width: Math.max(1, parent.width - 18)
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                visible: chooser.atPlaces ? places.count === 0 : list.count === 0
                text: chooser.atPlaces ? qsTr("No storage places were found.")
                                       : qsTr("This folder has no folders inside it.")
                color: theme.inkDim
                font.family: theme.ui
                font.pixelSize: theme.vaultBody
            }
        }
        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: theme.vaultImportEdge }
        RowLayout {
            Layout.fillWidth: true
            Text {
                Layout.fillWidth: true
                // Footer note: sized to its text so the folder list above gets the free height.
                visible: !chooser.compact
                text: qsTr("Colosseum only reads the folders you add.")
                verticalAlignment: Text.AlignVCenter
                color: theme.inkDim
                font.family: theme.ui
                font.pixelSize: theme.vaultCaption
                wrapMode: Text.Wrap
            }
            Item { Layout.fillWidth: true; visible: chooser.compact }
            VaultLibraryButton {
                objectName: "vaultCancelFolderChooser"
                matte: true
                text: qsTr("Cancel")
                centerContent: true
                onClicked: chooser.cancelRequested()
            }
            VaultLibraryButton {
                objectName: "vaultAddThisFolder"
                text: qsTr("Review folder")
                matte: true
                primary: true
                centerContent: true
                enabled: !chooser.atPlaces || (chooser.desktop && pathField.text.trim().length > 0)
                onClicked: chooser.reviewPath()
            }
        }
    }
}
