import QtQuick
import QtQuick.Controls
import ".."
import "AudiobookListenPageData.js" as Data
import "AudiobookChapterLabels.js" as ChapterLabels

// One presentation surface for AudiobookSession. No playback, history or timer ownership here.
Rectangle {
    id: root
    required property var session
    property bool compact: false
    readonly property bool interacting: scrubbing || moreMenu.visible || sleepMenu.visible || volumePopup.visible
    property bool wide: false
    property bool touchControls: false
    property bool playbackAvailable: true
    property string bookTitle: ""
    property url coverSource
    readonly property bool wideLayout: wide && !compact
    readonly property int touchTargetSize: 44
    // Keep touch hit areas after rotation. Only a narrow player needs two rows.
    readonly property bool touchTargets: wideLayout && touchControls
    readonly property bool touchLayout: touchTargets && width < 510
    readonly property bool landscapeTouch: touchTargets && !touchLayout
    readonly property bool inlineTitle: wideLayout && !touchLayout && (!landscapeTouch || width >= 780)
    // Leave room between the centered chapter controls and the tools when Return appears.
    readonly property bool stackedWide: wideLayout && !touchTargets && width < 656
    readonly property int timelineY: touchLayout ? 32 : landscapeTouch ? 58 : wideLayout ? (stackedWide ? 116 : 70) : 39
    readonly property int wideButtonSize: width < 340 ? 28 : 34
    property bool awake: true
    property bool showBookLine: !compact
    property bool showRemaining: true
    property real nowMs: Date.now()
    signal scrubPreviewed(real chapterFraction)
    signal scrubCommitted(real chapterFraction)
    signal chaptersRequested()

    implicitWidth: compact ? 380 : wideLayout ? 1172 : 780
    implicitHeight: compact ? 50 : touchLayout ? transport.y + transport.height + 8
        : wideLayout ? (stackedWide ? 150 : 104) : 126
    radius: compact ? 25 : wideLayout ? 21 : 20
    color: wideLayout ? "#19ffffff" : "#d911151e"
    border.width: 1
    border.color: wideLayout ? "#30ffffff" : "#38ffffff"
    opacity: !compact || awake ? 1 : 0
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: 160 } }
    Theme { id: theme }

    readonly property real chapterDuration: Math.max(0, Number(session.chapterDuration) || 0)
    readonly property real chapterPosition: Math.max(0, Math.min(chapterDuration, Number(session.chapterPosition) || 0))
    readonly property real chapterFraction: chapterDuration > 0 ? chapterPosition / chapterDuration : 0
    readonly property real shownPosition: scrubbing ? previewFraction * chapterDuration : chapterPosition
    readonly property real remaining: Math.max(0, chapterDuration - chapterPosition)
    readonly property string chapterLabel: ChapterLabels.display(session.chapterModel[session.chapterIndex],
                                                                  session.chapterIndex, qsTr("Chapter %1"))
                                           || qsTr("Audiobook")
    function fmt(seconds) {
        if (wideLayout)
            return Data.formatTime(seconds)
        var s = Math.max(0, Math.floor(Number(seconds) || 0))
        return Math.floor(s / 60) + ":" + (s % 60 < 10 ? "0" : "") + s % 60
    }
    function clamp(f) { return Math.max(0, Math.min(1, Number(f) || 0)) }
    function skip(seconds) {
        if (Math.abs(seconds) === 60) session.markJumpOrigin()
        session.skipBook(seconds)
    }
    function chapter(delta) { session.markJumpOrigin(); session.goToChapter(session.chapterIndex + delta) }
    function openMenu() { if (!compact) moreMenu.popup() }

    // Vinyl's preview/commit transaction, keyed by chapter rather than track. Even a change away
    // and back during a drag cancels immediately; release cannot seek into a different chapter.
    property bool scrubbing: false
    property real previewFraction: 0
    property int scrubChapter: -1
    readonly property int currentChapter: session.chapterIndex
    onCurrentChapterChanged: cancelScrub()
    onSessionChanged: cancelScrub()
    onCompactChanged: cancelScrub()
    onWideChanged: cancelScrub()
    onTouchLayoutChanged: cancelScrub()
    onPlaybackAvailableChanged: if (!playbackAvailable) cancelScrub()
    onChapterDurationChanged: if (chapterDuration <= 0) cancelScrub()
    onVisibleChanged: if (!visible) cancelScrub()
    function beginScrub(x) {
        if (compact || !playbackAvailable || chapterDuration <= 0) return
        scrubChapter = currentChapter
        scrubbing = true
        moveScrub(x)
    }
    function moveScrub(x) {
        if (!scrubbing) return
        if (scrubChapter !== currentChapter || chapterDuration <= 0) { cancelScrub(); return }
        previewFraction = clamp(x / Math.max(1, chapterLine.width))
        scrubPreviewed(previewFraction)
    }
    function cancelScrub() { scrubbing = false; scrubChapter = -1 }
    function commitFraction(f) {
        f = clamp(f)
        scrubCommitted(f)
        session.markJumpOrigin()
        session.seekInChapter(f)
    }
    function commitScrub(x) {
        if (!scrubbing) return
        moveScrub(x)
        if (!scrubbing) return
        var fraction = previewFraction
        cancelScrub()
        commitFraction(fraction)
    }
    Shortcut { sequence: "Escape"; enabled: root.scrubbing; onActivated: root.cancelScrub() }
    Timer { interval: 15000; repeat: true; running: root.visible && !root.compact; onTriggered: root.nowMs = Date.now() }
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.RightButton
        enabled: !root.compact
        onClicked: function(mouse) { moreMenu.popup(root, mouse.x, mouse.y) }
    }

    // TransportBar's bare-button + KeyboardAction pattern. Player2Icon's shader tint does not
    // render on the software backend, and its vocabulary lacks moon/return/list. These small SVG
    // paths follow the approved mock directly, using a tinted Image (also works offscreen).
    component BarButton: KeyboardAction {
        id: button
        property string icon: ""
        property string seconds: ""
        property string label: ""
        property string badge: ""
        property bool hero: false
        property bool returnDot: false
        property real size: root.compact ? 36 : root.wideLayout ? root.wideButtonSize : 40
        property color ink: hero ? "#201a0d" : returnDot || badge !== "" ? "#f3d47b" : "#e3e2e8"
        width: root.touchTargets ? root.touchTargetSize : size
        height: width
        anchors.verticalCenter: parent.verticalCenter
        focusOnPointer: !root.touchTargets
        spaceActivates: true
        focusRadius: hero ? size / 2 : 11
        enabled: root.playbackAvailable
        contextEnabled: !root.compact
        onContextRequested: root.openMenu()
        readonly property var paths: ({
            play: 'm8 5 11 7-11 7Z', pause: 'M8 5v14M16 5v14',
            prev: 'M5 4v16M19 5l-11 7 11 7Z', next: 'M19 4v16M5 5l11 7-11 7Z',
            back: 'M4.5 12a7.5 7.5 0 1 0 2.2-5.3M4 4v4h4',
            forward: 'M19.5 12a7.5 7.5 0 1 1-2.2-5.3M20 4v4h-4',
            undo: 'M9 7 5 11l4 4M6 11h9a5 5 0 0 1 0 10h-2',
            narration: 'M4 5h16M4 10h11M4 15h6M14 14v4M17 11v10M20 13v6',
            moon: 'M20 15.1A8.5 8.5 0 0 1 8.9 4 8.5 8.5 0 1 0 20 15.1Z',
            list: 'M9 6h11M9 12h11M9 18h11M4 6h.2M4 12h.2M4 18h.2',
            volume: 'M4 10v4h4l5 4V6l-5 4ZM17 9a5 5 0 0 1 0 6M19 6a9 9 0 0 1 0 12',
            mute: 'M4 10v4h4l5 4V6l-5 4ZM17 9l5 6M22 9l-5 6'
        })
        Rectangle { anchors.centerIn: parent; width: button.size; height: width; radius: button.hero ? width/2 : 11; color: button.hero ? theme.gold : button.interactionActive ? "#1affffff" : "transparent" }
        Image {
            anchors.centerIn: parent
            width: button.hero ? (root.compact ? 16 : 20) : button.seconds !== "" ? (root.compact ? 23 : 26) : 21
            height: width
            sourceSize.width: width * 2; sourceSize.height: height * 2
            visible: button.icon !== ""
            source: button.icon === "" ? "" : "data:image/svg+xml," + encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="' + button.ink + '" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"><path d="' + button.paths[button.icon] + '"/></svg>')
        }
        Text { anchors.centerIn: parent; anchors.verticalCenterOffset: button.seconds !== "" ? 1 : 0; text: button.seconds || button.label; color: button.ink; font.family: theme.ui; font.pixelSize: button.seconds !== "" ? (root.compact ? 8 : 8.5) : 11.5; font.weight: Font.DemiBold }
        Text { anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.rightMargin: (button.width - button.size) / 2 + 1; anchors.bottomMargin: (button.height - button.size) / 2 + 2; text: button.badge; color: "#f0d486"; font.family: theme.ui; font.pixelSize: 9; font.weight: Font.Bold }
        Rectangle { visible: button.returnDot; x: (button.width + button.size) / 2 - (root.compact ? 11 : 13); y: (button.height - button.size) / 2 + (root.compact ? 6 : 8); width: 5; height: 5; radius: 2.5; color: theme.gold }
        opacity: enabled ? 1 : 0.35
    }
    component TimeLabel: Text {
        color: theme.inkDim
        font.family: theme.ui
        font.pixelSize: 12
        font.features: ({"tnum": 1})
    }
    Item {
        id: status
        visible: !root.compact && !(root.touchTargets && root.scrubbing)
        x: 18; y: root.landscapeTouch && !root.inlineTitle ? -28 : 8; width: parent.width - 36; height: 24
        Text {
            objectName: root.inlineTitle ? "" : "abBarChapterLabel"
            visible: !root.inlineTitle
            anchors.left: parent.left; anchors.right: endsAt.left; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
            text: root.chapterLabel
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: "#f2d27e"; font.family: theme.ui; font.pixelSize: 10; font.weight: Font.DemiBold; font.letterSpacing: .8
        }
        TimeLabel {
            id: endsAt
            objectName: "abBarEndsAt"
            anchors.right: parent.right
            anchors.rightMargin: root.inlineTitle ? -15 : 0
            y: root.inlineTitle ? -implicitHeight - 13 : (parent.height - height) / 2
            visible: root.playbackAvailable && root.chapterDuration > 0
            font.pixelSize: 11; font.letterSpacing: root.wideLayout ? 0 : .6; color: theme.inkDimmer
            text: "chapter ends " + Qt.formatTime(new Date(root.nowMs + root.remaining / Math.max(.01, root.session.speed) * 1000), "h:mm AP")
        }
    }
    TimeLabel {
        visible: !root.compact
        anchors.left: parent.left
        anchors.leftMargin: 18
        anchors.right: root.wideLayout && !root.touchLayout ? chapterLine.left : undefined
        anchors.rightMargin: 10
        y: root.touchLayout ? chapterLine.y + chapterLine.height : root.wideLayout ? root.timelineY + chapterLine.trackY - 4 : 41
        horizontalAlignment: root.wideLayout && !root.touchLayout ? Text.AlignRight : Text.AlignLeft
        font.pixelSize: root.wideLayout ? 10 : 12
        text: root.fmt(root.shownPosition)
    }
    TimeLabel {
        id: time
        objectName: "abBarTime"
        visible: !root.compact
        anchors.right: parent.right; anchors.rightMargin: root.wideLayout && !root.touchLayout ? 24 : 18
        y: root.touchLayout ? chapterLine.y + chapterLine.height : root.wideLayout ? root.timelineY + chapterLine.trackY - 4 : 41
        font.pixelSize: root.wideLayout ? 10 : 12
        text: root.showRemaining ? "−" + root.fmt(root.chapterDuration - root.shownPosition) : root.fmt(root.chapterDuration)
        KeyboardAction {
            objectName: "abBarTimeAction"
            anchors.fill: parent
            accessibleName: root.wideLayout ? qsTr("Time display options")
                : root.showRemaining ? "Show total duration" : "Show remaining time"
            contextEnabled: root.wideLayout
            onContextRequested: moreMenu.popup(time, time.width - moreMenu.width, -moreMenu.height)
            onTriggered: {
                if (root.wideLayout)
                    moreMenu.popup(time, time.width - moreMenu.width, -moreMenu.height)
                else
                    root.showRemaining = !root.showRemaining
            }
        }
    }
    // In compact mode this same rail is strictly display-only and cannot take pointer/Tab input.
    Item {
        id: chapterLine
        objectName: "abBarChapterLine"
        readonly property real trackY: root.compact ? 0 : root.touchTargets ? 20 : root.wideLayout ? 7 : 10
        x: root.compact ? 22 : root.touchLayout ? 18 : root.wideLayout ? 66 : 70
        y: root.compact ? 0 : root.timelineY
        width: parent.width - (root.compact ? 44 : root.touchLayout ? 36 : 140)
        height: root.compact ? 2 : root.touchTargets ? root.touchTargetSize : 20
        enabled: root.playbackAvailable && root.chapterDuration > 0
        opacity: root.playbackAvailable ? 1 : 0.42
        focusPolicy: !root.compact && enabled ? Qt.TabFocus : Qt.NoFocus
        Accessible.role: root.compact ? Accessible.ProgressBar : Accessible.Slider
        Accessible.name: "Chapter progress"
        Rectangle {
            x: 0; y: chapterLine.trackY; width: parent.width; height: root.compact ? 2 : 3; radius: 2; color: "#35ffffff"
            Rectangle { width: parent.width * (root.scrubbing ? root.previewFraction : root.chapterFraction); height: parent.height; radius: 2; color: theme.gold }
        }
        Rectangle {
            visible: !root.compact
            x: chapterLine.width * (root.scrubbing ? root.previewFraction : root.chapterFraction) - width / 2
            y: chapterLine.trackY + (3 - height) / 2
            width: root.wideLayout ? 8 : 11
            height: width
            radius: width / 2
            color: theme.gold
            border.width: root.wideLayout ? 0 : 1
            border.color: "#090a0f"
        }
        MouseArea {
            anchors.fill: parent; enabled: !root.compact; cursorShape: Qt.PointingHandCursor
            onPressed: function(mouse) {
                if (!root.touchTargets) chapterLine.forceActiveFocus(Qt.MouseFocusReason)
                root.beginScrub(mouse.x)
            }
            onPositionChanged: function(mouse) { if (pressed) root.moveScrub(mouse.x) }
            onReleased: function(mouse) { root.commitScrub(mouse.x) }
            onCanceled: root.cancelScrub()
        }
        Keys.onPressed: function(event) {
            if (root.compact || root.chapterDuration <= 0) return
            var target = root.chapterPosition
            if (event.key === Qt.Key_Left) target -= 5
            else if (event.key === Qt.Key_Right) target += 5
            else if (event.key === Qt.Key_Home) target = 0
            else if (event.key === Qt.Key_End) target = root.chapterDuration
            else return
            root.commitFraction(target / root.chapterDuration)
            event.accepted = true
        }
        FocusRing { anchors.fill: parent; radius: 4; shown: chapterLine.activeFocus && !root.compact }
    }
    Rectangle {
        objectName: "abBarTouchSeekPreview"
        visible: root.touchTargets && root.scrubbing
        width: seekPreviewTime.implicitWidth + 20
        height: 30
        x: chapterLine.x + Math.max(0, Math.min(chapterLine.width - width,
                                               chapterLine.width * root.previewFraction - width / 2))
        y: -height - 6
        radius: 10
        color: "#f011151e"
        TimeLabel {
            id: seekPreviewTime
            anchors.centerIn: parent
            text: root.fmt(root.shownPosition)
            font.pixelSize: 16
            font.weight: Font.DemiBold
            color: theme.ink
        }
    }
    Rectangle {
        objectName: "abBarBookLine"
        visible: root.showBookLine && !root.compact
        opacity: root.playbackAvailable ? 1 : 0.42
        x: chapterLine.x; y: root.wideLayout ? chapterLine.y + chapterLine.trackY + 7 : 59; width: chapterLine.width; height: 2; radius: 2; color: "#1cffffff"
        Rectangle { width: parent.width * root.clamp(root.session.bookFraction); height: 2; radius: 2; color: "#66f0c44a" }
    }
    TimeLabel { objectName: "abBarCompactTime"; visible: root.compact; x: 18; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: 11; text: "−" + root.fmt(root.remaining) }

    Item {
        id: transport
        x: root.compact ? 10 : root.touchLayout ? 0 : root.landscapeTouch && !root.inlineTitle ? 6 : 18
        // Seven playback actions and four tools, including the optional Return.
        readonly property int touchGap: Math.min(6, Math.floor((width - 11 * root.touchTargetSize) / 10))
        y: root.compact ? 0 : root.touchLayout ? chapterLine.y + chapterLine.height + 17 : root.wideLayout ? 12 : 66
        width: parent.width - 2 * x
        height: root.compact ? 50 : root.touchLayout ? 2 * root.touchTargetSize + 4
            : root.wideLayout ? (root.stackedWide ? 96 : 44) : 52

        Item {
            visible: root.inlineTitle
            clip: true
            width: Math.max(0, root.stackedWide ? tools.x - 10 : controls.x - 10)
            height: 44
            RoundedPosterImage {
                id: thumbnail
                objectName: "abBarCover"
                width: 44; height: 44; radius: 7
                sources: parent.visible && root.coverSource.toString() ? [root.coverSource] : []
            }
            Column {
                anchors.left: thumbnail.right
                anchors.leftMargin: 12
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                TimeLabel {
                    objectName: root.inlineTitle ? "abBarChapterLabel" : ""
                    width: parent.width
                    text: root.chapterLabel
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: theme.ink
                    font.weight: Font.DemiBold
                }
                TimeLabel {
                    objectName: "abBarBookTitle"
                    width: parent.width
                    text: root.bookTitle
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font.pixelSize: 10
                }
            }
        }

        Row {
            id: speedTools
            parent: root.wideLayout ? speedSlot : transport
            visible: !root.compact
            x: 0
            height: root.touchTargets ? root.touchTargetSize : root.wideLayout ? root.wideButtonSize : 40
            anchors.verticalCenter: parent.verticalCenter
            spacing: tools.spacing
            BarButton { objectName: "abBarSpeed"; label: root.session.speed + "×"; accessibleName: "Playback speed"; onTriggered: root.session.cycleSpeed() }
            BarButton { id: sleepButton; objectName: "abBarSleep"; icon: "moon"; badge: root.session.sleepMinutesLeft > 0 ? root.session.sleepMinutesLeft + "m" : ""; accessibleName: "Sleep timer"; onTriggered: sleepMenu.popup(sleepButton, 0, -sleepMenu.height) }
        }
        Row {
            id: controls
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.horizontalCenterOffset: root.landscapeTouch
                ? Math.min(0, (parent.width - width) / 2 - 4 * (root.touchTargetSize + spacing)) : 0
            anchors.alignWhenCentered: !root.wideLayout
            y: root.touchLayout ? 0 : (parent.height - height) / 2 + (root.stackedWide ? 26 : 0)
            spacing: root.landscapeTouch ? transport.touchGap : root.touchLayout ? 6 : root.compact || (root.wideLayout && root.width < 340) ? 2 : 6
            height: root.compact ? 36 : root.wideLayout ? 44 : 46
            Item {
                id: previousSlot
                visible: !root.touchLayout && !root.compact
                width: previousButton.width; height: width
                anchors.verticalCenter: parent.verticalCenter
                BarButton { id: previousButton; objectName: "abBarPrevChapter"; parent: root.touchLayout ? touchPreviousSlot : previousSlot; icon: "prev"; accessibleName: "Previous chapter"; enabled: root.playbackAvailable && root.session.chapterIndex > 0; onTriggered: root.chapter(-1) }
            }
            BarButton { objectName: "abBarBack60"; icon: "back"; seconds: "60"; accessibleName: "Back 1 minute"; onTriggered: root.skip(-60) }
            BarButton { objectName: "abBarBack10"; icon: "back"; seconds: "10"; accessibleName: "Back 10 seconds"; onTriggered: root.skip(-10) }
            Item {
                width: root.touchTargets ? root.touchTargetSize : root.compact ? 44 : root.wideLayout ? 51 : 58; height: parent.height
                BarButton { objectName: "abBarPlay"; x: root.touchTargets ? 0 : root.compact ? 4 : 6; size: root.compact ? 36 : root.wideLayout ? 39 : 46; hero: true; icon: root.session.paused ? "play" : "pause"; accessibleName: root.session.paused ? "Play audiobook" : "Pause audiobook"; onTriggered: root.session.togglePlay() }
            }
            BarButton { objectName: "abBarFwd10"; icon: "forward"; seconds: "10"; accessibleName: "Forward 10 seconds"; onTriggered: root.skip(10) }
            BarButton { objectName: "abBarFwd60"; icon: "forward"; seconds: "60"; accessibleName: "Forward 1 minute"; onTriggered: root.skip(60) }
            Item {
                id: nextSlot
                visible: !root.touchLayout && !root.compact
                width: nextButton.width; height: width
                anchors.verticalCenter: parent.verticalCenter
                BarButton { id: nextButton; objectName: "abBarNextChapter"; parent: root.touchLayout ? touchNextSlot : nextSlot; icon: "next"; accessibleName: "Next chapter"; enabled: root.playbackAvailable && root.session.chapterIndex + 1 < root.session.chapterModel.length; onTriggered: root.chapter(1) }
            }
        }
        Row {
            id: tools
            // Switching between paired anchors during rotation can leave a stretched row.
            x: root.touchLayout ? (parent.width - width) / 2 : parent.width - width
            y: root.touchLayout ? parent.height - height : (parent.height - height) / 2 - (root.stackedWide ? 26 : 0)
            spacing: root.touchLayout ? Math.max(0, Math.min(6, (transport.width - 6 * root.touchTargetSize) / 5))
                : root.landscapeTouch ? transport.touchGap : root.wideLayout && root.width < 340 ? 2 : 6
            Item { id: touchPreviousSlot; visible: root.touchLayout; width: root.touchTargetSize; height: width }
            Item {
                id: speedSlot
                visible: root.wideLayout
                width: speedTools.implicitWidth
                height: speedTools.height
            }
            Item { id: touchReturnSlot; visible: root.touchLayout; width: root.touchTargetSize; height: width }
            Item {
                id: returnSlot
                visible: !root.touchLayout && root.playbackAvailable && root.session.canGoBack
                width: undoButton.width; height: width
                anchors.verticalCenter: parent.verticalCenter
                BarButton { id: undoButton; objectName: "abBarUndo"; parent: root.touchLayout ? touchReturnSlot : returnSlot; visible: root.playbackAvailable && root.session.canGoBack; icon: "undo"; returnDot: true; accessibleName: "Back to where I was"; onTriggered: root.session.backToPrevious() }
            }
            BarButton { objectName: "abBarChapters"; visible: !root.compact && !root.wideLayout; icon: "list"; accessibleName: "Chapters"; onTriggered: root.chaptersRequested() }
            Item {
                id: volume
                objectName: "abBarVolume"
                visible: !root.compact; width: mute.width; height: mute.height; anchors.verticalCenter: parent.verticalCenter
                enabled: root.playbackAvailable
                onEnabledChanged: if (!enabled) volumePopup.close()
                HoverHandler { id: volumeHover; onHoveredChanged: { if (hovered) { volumeClose.stop(); volumePopup.open() } else volumeClose.restart() } }
                BarButton {
                    id: mute
                    objectName: "abBarMute"; icon: root.session.mute || root.session.volume <= 0 ? "mute" : "volume"
                    accessibleName: root.session.mute ? "Unmute" : "Mute"
                    focusOnPointer: !root.wideLayout
                    onTriggered: root.session.mute = !root.session.mute
                    onActiveFocusChanged: {
                        if (!root.wideLayout)
                            return
                        if (activeFocus && enabled) {
                            volumeClose.stop()
                            volumePopup.open()
                        } else {
                            volumeClose.restart()
                        }
                    }
                    Keys.onUpPressed: { volumePopup.open(); volumeSlider.forceActiveFocus(Qt.TabFocusReason) }
                }
                Popup {
                    id: volumePopup
                    objectName: "abBarVolumePopup"
                    x: root.wideLayout ? volume.width - width + 4 : 3
                    y: -height - 4
                    width: root.wideLayout ? 117 : 34
                    height: root.wideLayout ? 34 : 104
                    padding: 8
                    background: Rectangle { radius: 12; color: "#f011151e"; border.width: 1; border.color: "#33ffffff" }
                    HoverHandler { id: popupHover; onHoveredChanged: { if (hovered) volumeClose.stop(); else volumeClose.restart() } }
                    Slider {
                        id: volumeSlider
                        objectName: "abBarVolumeSlider"
                        Accessible.name: "Volume"
                        anchors.fill: parent; orientation: root.wideLayout ? Qt.Horizontal : Qt.Vertical; from: 0; to: 100; stepSize: 5
                        value: root.session.volume
                        onMoved: { root.session.volume = value; root.session.mute = false }
                        Keys.onPressed: function(event) {
                            if (event.key === Qt.Key_Home || event.key === Qt.Key_End) {
                                root.session.volume = event.key === Qt.Key_Home ? 0 : 100
                                root.session.mute = false
                                event.accepted = true
                            }
                        }
                        background: Rectangle {
                            x: root.wideLayout ? 4 : (volumeSlider.width - width) / 2
                            y: root.wideLayout ? (volumeSlider.height - height) / 2 : 4
                            width: root.wideLayout ? volumeSlider.width - 8 : 3
                            height: root.wideLayout ? 3 : volumeSlider.height - 8
                            radius: 2
                            color: "#30ffffff"
                            Rectangle {
                                anchors.bottom: parent.bottom
                                width: root.wideLayout ? parent.width * volumeSlider.position : 3
                                height: root.wideLayout ? 3 : parent.height * volumeSlider.position
                                color: root.wideLayout ? theme.gold : "#d9d8de"
                            }
                        }
                        handle: Rectangle {
                            x: root.wideLayout ? volumeSlider.visualPosition * (volumeSlider.width - width)
                                               : (volumeSlider.width - width) / 2
                            y: root.wideLayout ? (volumeSlider.height - height) / 2
                                               : volumeSlider.visualPosition * (volumeSlider.height - height)
                            width: 9; height: 9; radius: 4.5
                            color: root.wideLayout ? theme.gold : "#dfdfe3"
                            border.width: volumeSlider.activeFocus ? 2 : 0
                            border.color: theme.gold
                        }
                    }
                }
                Timer {
                    id: volumeClose
                    interval: 180
                    onTriggered: {
                        if (!volumeHover.hovered && !popupHover.hovered && !volumeSlider.activeFocus
                                && !(root.wideLayout && mute.activeFocus))
                            volumePopup.close()
                    }
                }
            }
            Item { id: touchNextSlot; visible: root.touchLayout; width: root.touchTargetSize; height: width }
        }
    }
    component BarMenu: Menu {
        width: 262
        padding: 6
        background: Rectangle { radius: 12; color: "#f50f121b"; border.width: 1; border.color: "#33ffffff" }
    }
    component BarMenuItem: MenuItem {
        id: entry
        implicitWidth: 250
        implicitHeight: 34
        contentItem: Text {
            text: entry.text
            leftPadding: 10; rightPadding: 10
            verticalAlignment: Text.AlignVCenter
            font.family: theme.ui; font.pixelSize: 12
            color: entry.checked ? theme.gold : "#e3e2e8"
        }
        indicator: null
        background: Rectangle { radius: 8; color: entry.highlighted ? "#12ffffff" : "transparent" }
    }
    BarMenu {
        id: moreMenu
        objectName: "abBarMenu"
        BarMenuItem {
            text: !root.showRemaining ? qsTr("Show remaining time")
                : root.wideLayout ? qsTr("Show total time") : qsTr("Show total duration")
            onTriggered: root.showRemaining = !root.showRemaining
        }
    }
    BarMenu {
        id: sleepMenu
        objectName: "abBarSleepMenu"
        Repeater {
            model: [0, 15, 30, 45, 60]
            BarMenuItem {
                required property int modelData
                text: modelData === 0 ? "Off" : modelData + " minutes"
                checkable: true; checked: root.session.sleepMinutes === modelData
                onTriggered: root.session.sleepMinutes = modelData
            }
        }
    }
}
