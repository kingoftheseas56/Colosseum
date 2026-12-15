pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import QtQuick.Controls
import "update" as UpdateUi

Item {
    id: root
    objectName: "colosseumUpdatePage"
    property Item backdrop: null
    property var updates: null
    property bool reducedMotion: false
    property bool shellHandlesBack: false
    signal backRequested()
    signal minimizeRequested()
    signal fullscreenRequested()
    signal closeRequested()

    function takeKeyboardFocus() {
        if (primaryAction.visible && primaryAction.enabled)
            primaryAction.forceActiveFocus(Qt.TabFocusReason)
        else
            minimizeAction.forceActiveFocus(Qt.TabFocusReason)
    }

    // Keep transport details in native code and show only actionable copy here.
    readonly property var manualDownloadLabels: updates ? (updates.manualDownloadLabels || []) : []
    readonly property string automationState: stateName(updates ? updates.state : 0)
    readonly property string automationVersion: updates ? String(updates.latestVersion || "") : ""
    readonly property string primaryLabel: primaryCopy(updates ? updates.state : 0)
    readonly property bool primaryVisible: actionEnabled(updates ? updates.state : 0)
    readonly property bool progressVisible: isProgressState(updates ? updates.state : 0)
    readonly property bool progressIndeterminate: progressVisible && Number(updates ? updates.totalBytes : 0) <= 0
    readonly property real progressValue: updates ? Number(updates.progress || 0) : 0
    readonly property string progressText: formatProgress(updates ? updates.receivedBytes : 0,
                                                          updates ? updates.totalBytes : 0,
                                                          progressValue)
    readonly property string taskbarMetadata: metadataCopy(updates ? updates.state : 0)
    readonly property var taskbarPresentation: ({
        statusText: statusCopy(updates ? updates.state : 0),
        metadataText: taskbarMetadata,
        progressText: progressText,
        progress: progressValue,
        progressVisible: progressVisible,
        progressIndeterminate: progressIndeterminate,
        primaryLabel: primaryLabel,
        primaryVisible: primaryVisible,
        primaryEnabled: primaryVisible,
        reducedMotion: reducedMotion
    })
    readonly property var releaseModel: updates && updates.release ? updates.release : ({})
    readonly property var highlightModel: {
        var source = updates && updates.highlights ? updates.highlights : []
        var result = []
        for (var i = 0; i < source.length; i++) {
            var kind = String(source[i].kind || "")
            if (kind === "feature" || kind === "statistic"
                    || kind === "beforeAfter" || kind === "milestone")
                result.push(source[i])
        }
        return result
    }
    // Bumped on each offered-release identity flip (installed chronicle <->
    // newer release). The gallery watches this token to reset its chapter
    // cursor and re-arm the stage crossfade on the same-chapter-count swap
    // (5<->5) that a chapter-count change cannot signal.
    property int offeredReleaseToken: 0
    Connections {
        target: root.updates
        function onOfferedReleaseChanged() { root.offeredReleaseToken++ }
    }

    function stateName(value) {
        switch (Number(value)) {
        case 1: return "Checking"
        case 2: return "UpToDate"
        case 3: return "Available"
        case 4: return "Downloading"
        case 5: return "Paused"
        case 6: return "Verifying"
        case 7: return "Ready"
        case 8: return "Installing"
        case 9: return "RecoverableError"
        case 10: return "VerificationFailure"
        case 11: return "ManualUpdateRequired"
        default: return "Idle"
        }
    }
    function primaryCopy(value) {
        switch (Number(value)) {
        case 1: return ""
        case 2: return "Check again"
        case 3: return "Download update"
        case 4: return "Pause download"
        case 5: return "Resume download"
        case 6: return ""
        case 7: return "Restart and update"
        case 8: return ""
        case 9: return "Retry download"
        case 10: return "Check again"
        case 11: return manualDownloadLabels.length ? manualDownloadLabels[0] : "Check again"
        default: return "Check again"
        }
    }
    function statusCopy(value) {
        if (updates && updates.updateError)
            return updates.updateError
        switch (Number(value)) {
        case 1: return "Checking for updates"
        case 2: return "Everything is up to date"
        case 3: return "Colosseum " + targetVersion() + " is ready"
        case 4: return "Updating to " + targetVersion()
        case 5: return "Update paused"
        case 6: return "Verifying the update"
        case 7: return "Ready to enter " + targetVersion()
        case 8: return "Colosseum is updating"
        case 9: return "The update could not finish"
        case 10: return "This update could not be verified"
        case 11: return manualDownloadLabels.length
                ? "Colosseum " + targetVersion() + " is available" : "No compatible update download"
        default: return "No update check yet"
        }
    }
    function actionEnabled(value) {
        return Number(value) !== 1 && Number(value) !== 6 && Number(value) !== 8
    }
    function isProgressState(value) {
        return Number(value) === 4 || Number(value) === 5
    }
    function targetVersion() {
        return String(updates ? (updates.latestVersion || updates.installedVersion || "") : "")
    }
    function formatBytes(bytes) {
        return Math.round(Math.max(0, Number(bytes) || 0) / 1048576) + " MB"
    }
    function formatProgress(received, total, progress) {
        if (Number(total) <= 0)
            return Number(received) > 0 ? formatBytes(received) + " downloaded \u00b7 size unknown"
                                        : "Download size unknown"
        return formatBytes(received) + " of " + formatBytes(total) + " \u00b7 "
                + Math.round(Math.max(0, Math.min(1, Number(progress) || 0)) * 100) + "%"
    }
    function metadataCopy(value) {
        var installed = String(updates ? (updates.installedVersion || "") : "")
        var latest = targetVersion()
        if (Number(value) === 2)
            return "Installed " + installed + " \u00b7 Latest " + (latest || installed)
        if (Number(value) === 4)
            return ""
        if (latest.length > 0)
            return "Target " + latest
        return installed.length > 0 ? "Installed " + installed : ""
    }
    function invokePrimaryAction() {
        if (!updates || !actionEnabled(updates.state)) return
        if (Number(updates.state) === 4) { updates.cancelDownload(); return }
        if (Number(updates.state) === 3) { updates.download(); return }
        if (Number(updates.state) === 5) { updates.download(); return }
        if (Number(updates.state) === 7) { updates.restartAndUpdate(); return }
        if (Number(updates.state) === 9) { updates.download(); return }
        if (Number(updates.state) === 11 && manualDownloadLabels.length) {
            updates.openManualDownload(0)
            return
        }
        updates.checkNow()
    }
    function cancelDownload() {
        if (updates && Number(updates.state) === 4)
            updates.cancelDownload()
    }

    Theme { id: theme }

    // The living gallery owns the full stage; window chrome stays above it and keeps the existing
    // Back/Escape/minimize/fullscreen/close contracts. The bottom lane now clears the on-page
    // status strip (no taskbar squatting on the bottom any more).
    UpdateUi.UpdateLivingGallery {
        id: livingGallery
        anchors.fill: parent
        release: root.releaseModel
        chapters: root.highlightModel
        reducedMotion: root.reducedMotion
        taskbarSafeBottomLane: 152
        offeredReleaseToken: root.offeredReleaseToken
    }

    // ── On-page status strip (absorbed from the taskbar). The chronicle page is
    //    full-bleed; the status text, metadata, progress bar, and primary action
    //    live here now — one row resting on the bottom edge, above the gallery's
    //    own chapter nav. objectNames match the old taskbar block so tests and
    //    automation keep their anchors. ──
    Item {
        id: statusStrip
        objectName: "colosseumUpdateStatusStrip"
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.leftMargin: Math.min(54, parent.width * 0.05)
        anchors.rightMargin: anchors.leftMargin
        anchors.bottomMargin: 90
        height: 52
        // Quiet unless there is something to say. The status text always shows
        // a human sentence; the metadata and progress appear only when relevant.
        Column {
            id: statusColumn
            width: Math.min(Math.max(statusText.implicitWidth, statusMetadata.implicitWidth),
                            Math.max(0, (alternateDownload.visible ? alternateDownload.x
                                        : primaryAction.visible ? primaryAction.x : statusStrip.width)
                                     - 12 - (root.progressVisible ? progressColumn.width + 28 : 0)))
            spacing: 4
            Text {
                id: statusText
                objectName: "colosseumUpdateStatusText"
                text: root.statusCopy(root.updates ? root.updates.state : 0)
                width: statusColumn.width
                wrapMode: Text.WordWrap
                color: theme.ink
                font.family: theme.ui; font.pixelSize: 14; font.weight: Font.Medium
            }
            Text {
                id: statusMetadata
                objectName: "colosseumUpdateStatusMetadata"
                width: statusColumn.width
                elide: Text.ElideRight
                text: root.taskbarMetadata
                visible: text.length > 0
                color: theme.inkDim
                font.family: theme.ui; font.pixelSize: 12
            }
        }
        // Progress column — shown only during Downloading / Paused.
        Item {
            id: progressColumn
            objectName: "colosseumUpdateProgress"
            visible: root.progressVisible
            anchors.left: statusColumn.right
            anchors.leftMargin: 28
            anchors.verticalCenter: statusColumn.verticalCenter
            width: 260; height: 34
            Column {
                spacing: 6
                Text {
                    objectName: "colosseumUpdateProgressText"
                    text: root.progressText
                    color: theme.inkDim
                    font.family: theme.ui; font.pixelSize: 12
                }
                Rectangle {
                    objectName: "colosseumUpdateProgressTrack"
                    width: progressColumn.width; height: 2; radius: 1
                    color: Qt.rgba(1, 1, 1, 0.14)
                    Rectangle {
                        height: parent.height; radius: parent.radius
                        width: parent.width * (root.progressIndeterminate ? 0
                                                                          : Math.max(0, Math.min(1, root.progressValue)))
                        color: theme.ink
                        Behavior on width {
                            enabled: root.progressVisible && !root.progressIndeterminate && !root.reducedMotion
                            NumberAnimation { duration: 240; easing.type: Easing.InOutQuad }
                        }
                    }
                }
            }
        }
        Button {
            id: alternateDownload
            objectName: "colosseumUpdateAlternateDownload"
            visible: root.manualDownloadLabels.length > 1
            anchors.right: primaryAction.left
            anchors.rightMargin: 8
            anchors.verticalCenter: primaryAction.verticalCenter
            implicitHeight: 44
            leftPadding: 14
            rightPadding: 14
            text: visible ? root.manualDownloadLabels[1] : ""
            contentItem: Text {
                text: alternateDownload.text
                color: theme.ink
                font.family: theme.ui
                font.pixelSize: 12
                font.weight: Font.DemiBold
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
            background: Rectangle {
                radius: 22
                color: Qt.rgba(1, 1, 1, alternateDownload.hovered ? 0.14 : 0.07)
                border.width: alternateDownload.activeFocus ? 2 : 1
                border.color: alternateDownload.activeFocus ? theme.gold : Qt.rgba(1, 1, 1, 0.24)
            }
            onClicked: root.updates.openManualDownload(1)
        }

        // Primary action button — right-aligned in the strip.
        Rectangle {
            id: primaryAction
            objectName: "colosseumUpdatePrimaryAction"
            visible: root.primaryVisible
            enabled: root.primaryVisible
            activeFocusOnTab: visible && enabled
            anchors.right: parent.right
            anchors.verticalCenter: statusColumn.verticalCenter
            width: actionRow.implicitWidth + 36; height: 44; radius: 22
            color: primaryAction.activeFocus
                ? Qt.rgba(1, 1, 1, 0.16)
                : (primaryActionMa.containsMouse ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.07))
            border.width: primaryAction.activeFocus ? 2 : 1
            border.color: primaryAction.activeFocus
                ? theme.gold
                : Qt.rgba(1, 1, 1, primaryActionMa.containsMouse ? 0.38 : 0.24)
            Row {
                id: actionRow
                anchors.centerIn: parent
                spacing: 8
                Text {
                    text: root.primaryLabel
                    color: theme.ink
                    font.family: theme.ui; font.pixelSize: 12; font.weight: Font.DemiBold
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
            MouseArea {
                id: primaryActionMa; anchors.fill: parent; hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.invokePrimaryAction()
            }
            Keys.onReturnPressed: root.invokePrimaryAction()
            Keys.onSpacePressed: root.invokePrimaryAction()
            Accessible.role: Accessible.Button
            Accessible.name: root.primaryLabel
        }
    }

    BackAction {
        objectName: "colosseumUpdateBackAction"
        variant: "capsule"
        tip: "Back"
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.topMargin: 21
        anchors.leftMargin: theme.margin - 10
        onTriggered: root.backRequested()
    }
    Item {
        visible: Qt.platform.os !== "android" && Window.window?.androidHost !== true
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: 24
        anchors.rightMargin: theme.margin
        width: visible ? chromeRow.implicitWidth : 0
        height: visible ? 30 : 0
        Row {
            id: chromeRow
            spacing: 22

            Text {
                id: minimizeAction
                objectName: "colosseumUpdateMinimize"
                text: "\u2014"
                color: activeFocus ? theme.gold : (minMa.containsMouse ? theme.ink : theme.inkDim)
                font.pixelSize: 17
                font.underline: activeFocus
                activeFocusOnTab: true
                Accessible.role: Accessible.Button
                Accessible.name: "Minimize Colosseum"
                Keys.onReturnPressed: root.minimizeRequested()
                Keys.onEnterPressed: root.minimizeRequested()
                Keys.onSpacePressed: root.minimizeRequested()
                MouseArea {
                    id: minMa
                    anchors.fill: parent
                    anchors.margins: -6
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.minimizeRequested()
                }
            }

            Text {
                id: fullscreenAction
                objectName: "colosseumUpdateFullscreen"
                text: "\u26F6"
                color: activeFocus ? theme.gold : (fullMa.containsMouse ? theme.ink : theme.inkDim)
                font.pixelSize: 17
                font.underline: activeFocus
                activeFocusOnTab: true
                Accessible.role: Accessible.Button
                Accessible.name: "Toggle Colosseum fullscreen"
                Keys.onReturnPressed: root.fullscreenRequested()
                Keys.onEnterPressed: root.fullscreenRequested()
                Keys.onSpacePressed: root.fullscreenRequested()
                MouseArea {
                    id: fullMa
                    anchors.fill: parent
                    anchors.margins: -6
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.fullscreenRequested()
                }
            }

            Text {
                id: closeAction
                objectName: "colosseumUpdateClose"
                text: "\u23FB"
                color: activeFocus ? theme.gold : (powerMa.containsMouse ? theme.ink : theme.inkDim)
                font.pixelSize: 17
                font.underline: activeFocus
                activeFocusOnTab: true
                Accessible.role: Accessible.Button
                Accessible.name: "Close Colosseum"
                Keys.onReturnPressed: root.closeRequested()
                Keys.onEnterPressed: root.closeRequested()
                Keys.onSpacePressed: root.closeRequested()
                MouseArea {
                    id: powerMa
                    anchors.fill: parent
                    anchors.margins: -6
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.closeRequested()
                }
            }
        }
    }

    focus: true
    Shortcut {
        objectName: "colosseumUpdateEscape"
        sequence: "Escape"
        enabled: !root.shellHandlesBack
        onActivated: root.backRequested()
    }
    Keys.onEscapePressed: event => {
        event.accepted = !root.shellHandlesBack
        if (event.accepted) root.backRequested()
    }
}
