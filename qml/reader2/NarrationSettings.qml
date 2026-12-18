import QtQuick
import QtQuick.Controls
import ".." as App

Popup {
    id: sheet
    objectName: "readerNarrationSettings"
    required property Item host
    required property Item dock
    // Read Along opens one small section at a time, below the button
    // that asked for it. anchorRight is that button's right edge in the host's coordinates.
    property string section: "all"
    property real anchorRight: -1
    // Pressing the bar's button closes the sheet (press outside) before its click lands here;
    // that same button's click must read as "close", not "reopen".
    property double closedAt: 0
    // Closing hands focus back to the bar button that opened the sheet. If a mouse opened it,
    // say so again, or the bar reads the returned focus as keyboard use and never idles away.
    property Item opener: null
    property bool openerByPointer: false
    property bool restorePointer: false
    onClosed: {
        closedAt = Date.now()
        restorePointer = openerByPointer && !!opener
        if (restorePointer && opener.activeFocus) { opener.pointerFocused = true; restorePointer = false }
    }
    onAboutToShow: restorePointer = false
    Connections {
        target: sheet.restorePointer ? sheet.opener : null
        function onActiveFocusChanged() {
            if (!sheet.opener.activeFocus) return
            sheet.opener.pointerFocused = true
            sheet.restorePointer = false
        }
    }
    function openSection(name, button) {
        if (visible && section === name) { close(); return }
        if (!visible && section === name && Date.now() - closedAt < 400) return
        var w = host.Window.window
        opener = w ? w.activeFocusItem : null
        openerByPointer = !!opener && opener.pointerFocused === true
        section = name
        anchorRight = button ? button.mapToItem(host, button.width, 0).x : -1
        open()
    }
    x: anchorRight >= 0 ? Math.max(8, Math.min(host.width - width - 8, anchorRight - width))
                        : Math.max(8, dock.x + dock.width - width - (host.cinema ? 32 : 0))
    y: host.cinema ? dock.y + dock.height : Math.max(8, dock.y - height - 12)
    readonly property bool along: host.readAlongAvailable
    readonly property bool light: host.cinema && !host.stock.dark
    readonly property color previewInk: light ? ["#8c5107", "#565665", "#174c9b", "#755900", "#176533", "#9a2050", "#96430a"][Math.max(0, paletteNames.indexOf(host.readAlongColour))] : accent
    width: Math.min(!host.cinema ? (along ? 390 : 474) : section === "motion" ? 216 : section === "font" ? 352 : 448,
                    host.width - 24)
    height: Math.min(scroll.contentHeight + 2 * padding, Math.max(100, host.height - (host.cinema ? dock.height : 0) - 16))
    padding: host.cinema && section !== "all" ? 10 : 18
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    background: Rectangle {
        color: sheet.host.cinema ? sheet.host.stock.bg : "transparent"
        radius: sheet.host.cinema && sheet.section !== "all" ? 4 : 18
        border.color: sheet.host.cinema ? (sheet.light ? "#40000000" : "#45ffffff") : "transparent"
        App.Glass {
            anchors.fill: parent
            visible: !sheet.host.cinema
            backdrop: visible && sheet.visible ? sheet.host.paperBackdrop : null
            track: sheet.x + sheet.y
            radius: 22
            tint: 0.16
            scrim: 0.63
            edge: "#70ffffff"
        }
    }
    enter: Transition {
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 145 }
    }

    readonly property var paletteNames: ["gold", "grey", "blue", "yellow", "green", "pink", "orange"]
    readonly property var inks: ["#f5cb78", "#9a9aa8", "#7ab0ff", "#fff090", "#7ad890", "#ff9abe", "#ffc878"]
    readonly property color accent: inks[Math.max(0, paletteNames.indexOf(host.readAlongColour))]
    readonly property bool showStyles: host.canReadAndListen || host.readAlongAvailable
    readonly property bool words: host.readAlongMode !== "sentence"
    readonly property bool enlarge: words && host.readAlongEffect === "enlarge"
    property int spoken: 0
    Timer {
        interval: 740
        repeat: true
        running: sheet.visible && !host.cinema && sheet.showStyles && sheet.words
        onTriggered: sheet.spoken = (sheet.spoken + 1) % 4
    }
    onOpened: { spoken = 0; scroll.contentY = 0 }
    component Caption: Text {
        font.family: Theme.ui
        font.pixelSize: 13
        color: "#d5d5dc"
        verticalAlignment: Text.AlignVCenter
    }
    component Pick: Rectangle {
        id: choice
        property string label
        property bool selected: false
        property string effect: ""
        property string targetName
        signal picked()
        height: 34
        radius: 9
        color: selected ? "#29efc663" : hit.containsMouse ? "#18ffffff" : "#09ffffff"
        opacity: enabled ? 1 : 0.44
        border.color: hit.activeFocus ? Theme.gold : selected ? "#77efc663" : "transparent"
        Caption {
            id: caption
            anchors.centerIn: parent
            width: Math.min(implicitWidth, parent.width - 6); horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
            text: choice.label
            color: choice.selected ? Theme.gold : "#d5d5dc"
            font.family: choice.effect ? "Georgia" : Theme.ui
            font.pixelSize: choice.effect === "enlarge" ? 15 : 12
            font.underline: choice.effect === "underline"
            font.strikeout: choice.effect === "strikethrough"
            font.weight: choice.selected ? Font.DemiBold : Font.Normal
            Rectangle {
                anchors.fill: parent; anchors.margins: -2; radius: 3; z: -1
                color: Qt.alpha(sheet.accent, 0.26)
                visible: choice.effect === "highlight"
            }
            Wave { visible: choice.effect === "squiggly" }
        }
        ReaderKeyboardArea {
            id: hit
            enabled: choice.enabled
            anchors.fill: parent
            objectName: choice.targetName
            keyboardLabel: choice.effect || choice.label
            cursorShape: Qt.PointingHandCursor
            hoverEnabled: true
            onClicked: choice.picked()
        }
    }
    component Option: Item {
        id: option
        required property string label
        property string face: Theme.ui
        property string name: label
        property bool selected: false
        property color swatch: "transparent"
        signal picked()
        height: 36
        Text {
            anchors.centerIn: parent
            text: option.label
            visible: option.swatch.a === 0
            font.family: option.face
            font.pixelSize: option.face === Theme.ui ? 12 : 15
            color: option.selected ? Theme.gold : touch.containsMouse ? "white" : "#cdccd0"
        }
        Rectangle {
            visible: option.swatch.a !== 0
            anchors.centerIn: parent
            width: 26; height: 26; radius: 13
            color: "transparent"
            border.color: option.selected ? Theme.gold : "#4affffff"
            Rectangle { anchors.centerIn: parent; width: 20; height: 20; radius: 10; color: option.swatch }
        }
        Rectangle {
            anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter
            width: 20; height: 2; radius: 1; color: Theme.gold
            visible: option.selected && option.swatch.a === 0
        }
        ReaderKeyboardArea {
            id: touch
            anchors.fill: parent; objectName: option.name
            cursorShape: Qt.PointingHandCursor; hoverEnabled: true
            keyboardLabel: option.label
            showPointerFocus: false
            Accessible.checkable: option.name.startsWith("readAlongStyle_") || option.swatch.a !== 0 || option.face !== Theme.ui
            Accessible.checked: option.selected
            // Focus and selection are distinct. Mouse press selects a desktop style
            // immediately. Touch keeps release-to-select so the sheet can scroll.
            readonly property bool pickOnPress: host.cinema && option.name.startsWith("readAlongStyle_")
            onPressed: mouse => {
                if (pickOnPress && mouse.source === Qt.MouseEventNotSynthesized) option.picked()
            }
            onClicked: mouse => {
                if (!pickOnPress || !mouse || mouse.source !== Qt.MouseEventNotSynthesized) option.picked()
            }
        }
    }
    component Wave: Canvas {
        width: parent.width; height: 5; y: parent.height
        property color ink: sheet.accent
        onInkChanged: requestPaint()
        onVisibleChanged: requestPaint()
        onPaint: {
            let ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            ctx.strokeStyle = ink; ctx.lineWidth = 1.4
            ctx.beginPath()
            for (let i = 0; i < width; ++i) ctx.lineTo(i, 2 + Math.sin(i * 0.94) * 1.3)
            ctx.stroke()
        }
    }

    contentItem: Flickable {
        id: scroll
        clip: true
        contentWidth: width
        contentHeight: sheet.host.cinema ? unified.implicitHeight : body.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { policy: scroll.contentHeight > scroll.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }
        ReadAlongPanel {
            id: unified
            width: scroll.width
            visible: sheet.host.cinema
            host: sheet.host
            section: sheet.section
        }
        Column {
            id: body
            visible: !sheet.host.cinema
            width: scroll.width
            spacing: sheet.along ? 9 : 13
            Item {
                visible: !sheet.along
                width: parent.width; height: 30
                Caption {
                    anchors.verticalCenter: parent.verticalCenter
                    text: host.readAlongAvailable ? qsTr("Read & Listen") : qsTr("Audiobook")
                    font.pixelSize: 20; font.weight: Font.DemiBold; color: "#f5f1e9"
                }
                Pick {
                    anchors.right: parent.right
                    width: 30; height: 30; label: "✕"; targetName: "narrationClose"
                    onPicked: sheet.close()
                }
            }
            Pick {
                targetName: "readerStartNarration"
                width: parent.width
                visible: host.canReadAndListen && !host.readAlongAvailable
                label: qsTr("Read & Listen")
                onPicked: { sheet.close(); host.readAndListenToggled() }
            }
            Rectangle {
                // Trade the slider row for preview space without moving the style targets.
                width: parent.width
                height: 78 + (sheet.along && !sheet.enlarge ? scaleRow.height + body.spacing : 0)
                radius: 12
                clip: true
                visible: sheet.showStyles
                color: sheet.light ? "white" : "black"
                Repeater {
                    model: sheet.words && host.readAlongEffect === "spotlight"
                        ? [qsTr("The wind had fallen."), qsTr("A door opened softly.")] : []
                    Text {
                        required property int index
                        required property string modelData
                        objectName: "spotlightContext" + index
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: (parent.height - height) / 2 + (index ? 1 : -1) * parent.height * .30
                        text: modelData
                        font.family: host.cinema ? host.narrationPage.typeface : "Georgia"
                        font.pixelSize: Math.min(17, body.width / 14)
                        color: sheet.light ? "black" : "white"
                        opacity: .55
                    }
                }
                Rectangle {
                    anchors.centerIn: parent
                    width: sample.width + 12; height: 34; radius: 4
                    color: host.readAlongMode === "sentence" || (host.readAlongMode === "sentenceWord"
                           && !["spotlight", "flow"].includes(host.readAlongEffect))
                           ? Qt.alpha(sheet.accent, 0.18) : "transparent"
                    Row {
                        id: sample
                        anchors.centerIn: parent
                        spacing: 12
                        Repeater {
                            model: ["The", "night", "was", "still."]
                            delegate: Text {
                                required property int index
                                required property string modelData
                                readonly property bool current: sheet.words && sheet.spoken === index
                                readonly property string effect: current ? host.readAlongEffect : ""
                                z: current ? 1 : 0
                                text: modelData; font.family: host.cinema ? host.narrationPage.typeface : "Georgia"
                                height: 60
                                verticalAlignment: Text.AlignVCenter
                                color: effect === "highlight" ? "#18191e"
                                     : current || (sheet.words && host.readAlongEffect === "flow" && index < sheet.spoken)
                                       ? sheet.previewInk : sheet.light ? "black" : "white"
                                font.pixelSize: Math.round(Math.min(host.cinema ? host.narrationPage.size : 24, (body.width - 48) / 13))
                                scale: effect === "enlarge" ? Math.min(host.readAlongWordScale, 1 + sample.spacing * 2 / width) : 1
                                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                Rectangle {
                                    visible: parent.effect === "underline"
                                    width: parent.width; height: 2; radius: 1
                                    y: (parent.height + parent.implicitHeight) / 2
                                    color: sheet.previewInk
                                }
                                font.strikeout: effect === "strikethrough"
                                Rectangle {
                                    anchors.centerIn: parent; width: parent.width; height: parent.implicitHeight; radius: 3; z: -1
                                    visible: parent.effect === "highlight"
                                    color: sheet.accent
                                }
                                Wave { y: (parent.height + parent.implicitHeight) / 2; visible: parent.effect === "squiggly" }
                            }
                        }
                    }
                }
            }
            Row {
                width: parent.width; spacing: 5; visible: sheet.showStyles && !sheet.along
                Repeater {
                    model: ["Sentence", "Word", "Both"]
                    delegate: Pick {
                        required property int index
                        required property string modelData
                        readonly property string mode: ["sentence", "word", "sentenceWord"][index]
                        label: modelData; width: (body.width - 10) / 3
                        targetName: "readAlong_" + mode
                        selected: host.readAlongMode === mode
                        onPicked: host.readAlongModePicked(mode)
                    }
                }
            }
            Row {
                id: scaleRow
                width: parent.width; height: 30; visible: sheet.showStyles && sheet.enlarge
                Caption { width: 85; height: 30; text: qsTr("Word size") }
                Slider {
                    id: sizeControl
                    objectName: "readAlongScale"
                    width: body.width - 143; height: 30
                    from: 1.1; to: 2; stepSize: 0.05
                    value: host.readAlongWordScale
                    onMoved: host.readAlongScaleChanged(value)
                    background: Rectangle {
                        x: 9; y: 14; width: sizeControl.width - 18; height: 3; radius: 2; color: "#36ffffff"
                        Rectangle { width: parent.width * sizeControl.position; height: 3; radius: 2; color: Theme.gold }
                    }
                    handle: Rectangle {
                        x: sizeControl.position * (sizeControl.width - width); y: 7
                        width: 16; height: 16; radius: 8; color: Theme.gold
                        border.width: sizeControl.activeFocus ? 2 : 0; border.color: "white"
                    }
                }
                Caption { width: 58; height: 30; horizontalAlignment: Text.AlignRight; text: host.readAlongWordScale.toFixed(2) + "×" }
            }
            Row {
                visible: sheet.along
                width: parent.width
                Repeater {
                    model: ["Enlarge", "Highlight", "Underline", "Spotlight", "Flow"]
                    Option {
                        required property string modelData
                        width: body.width / 5
                        label: modelData
                        name: "readAlongStyle_" + modelData.toLowerCase()
                        selected: host.readAlongEffect === modelData.toLowerCase() && sheet.words
                        onPicked: host.readAlongOptionPicked("effect", modelData.toLowerCase())
                    }
                }
            }
            Flow {
                width: parent.width; spacing: 5; visible: sheet.showStyles && !sheet.along
                Repeater {
                    model: ["Enlarge", "Highlight", "Underline", "Spotlight", "Flow", "Squiggly", "Strikethrough"]
                    delegate: Pick {
                        required property string modelData
                        required property int index
                        label: index === 6 ? "Strike" : index === 1 ? "Sentence + word" : modelData
                        effect: modelData.toLowerCase()
                        width: Math.floor((body.width + 5) / (body.width >= 360
                               ? (index < 3 ? 3 : 4) : (index < 4 ? 2 : 3))) - 5
                        targetName: "readAlong_" + effect
                        selected: sheet.words && host.readAlongEffect === effect
                        onPicked: host.readAlongOptionPicked("effect", effect)
                    }
                }
            }
            Row {
                width: parent.width; visible: sheet.showStyles
                Caption { width: Math.max(0, body.width - 287); visible: !sheet.along && width > 55; height: 35; text: qsTr("Colour") }
                Repeater {
                    model: sheet.paletteNames
                    delegate: Item {
                        required property int index
                        required property string modelData
                        width: sheet.along ? body.width / sheet.paletteNames.length : Math.min(41, body.width / sheet.paletteNames.length); height: 35
                        Rectangle {
                            anchors.centerIn: parent
                            width: 31; height: width; radius: 16
                            color: "transparent"
                            border.width: host.readAlongColour === modelData || swatch.activeFocus ? 2 : 0
                            border.color: swatch.activeFocus ? Theme.gold : "#faf5eb"
                            Rectangle {
                                anchors.centerIn: parent
                                width: 21; height: width; radius: 11; color: sheet.inks[index]
                            }
                        }
                        ReaderKeyboardArea {
                            id: swatch
                            objectName: "readAlongColour_" + modelData
                            anchors.fill: parent; keyboardLabel: modelData
                            cursorShape: Qt.PointingHandCursor
                            onClicked: host.readAlongOptionPicked("colour", modelData)
                        }
                    }
                }
            }
            Rectangle { visible: !sheet.along; width: parent.width; height: 1; color: "#24ffffff" }
            Item {
                visible: !sheet.along
                width: parent.width; height: Math.max(38, followLabel.implicitHeight + 23)
                Caption { text: qsTr("Follow my reading"); font.weight: Font.DemiBold }
                Caption {
                    id: followLabel
                    objectName: "readerFollowExplanation"
                    y: 20; width: parent.width - 65; wrapMode: Text.WordWrap; font.pixelSize: 11; color: "#adaeb9"
                    text: !host.audioFollowAllowed ? qsTr("This recording's chapters don't line up with the book.")
                          : qsTr("Audio keeps pace with your page turns")
                }
                Pick {
                    targetName: "readerFollowToggle"; anchors.right: parent.right
                    width: 54; enabled: host.audioFollowAllowed
                    selected: host.followOn; label: selected ? qsTr("On") : qsTr("Off")
                    onPicked: host.followToggled(!host.followOn)
                }
            }
            Row {
                visible: !sheet.along
                spacing: 6
                Pick {
                    objectName: "readerSaveManualSyncPoint"; width: jump.visible ? (body.width - 6) * 0.44 : body.width
                    label: host.manualSyncPointLabel ? qsTr("Update sync point") : qsTr("Save sync point")
                    enabled: host.canSaveManualSyncPoint
                    onPicked: host.saveManualSyncPointRequested()
                }
                Pick {
                    id: jump
                    objectName: "readerJumpToManualSyncPoint"; width: (body.width - 6) * 0.56
                    visible: host.manualSyncPointLabel !== ""; label: host.manualSyncPointLabel
                    enabled: host.canJumpToManualSyncPoint
                    onPicked: { host.jumpToManualSyncPointRequested(); sheet.close() }
                }
            }
        }
    }
}
