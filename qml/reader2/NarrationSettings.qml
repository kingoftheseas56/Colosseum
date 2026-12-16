import QtQuick
import QtQuick.Controls
import ".." as App

Popup {
    id: sheet
    objectName: "readerNarrationSettings"
    required property Item host
    required property Item dock
    x: Math.max(8, dock.x + dock.width - width)
    y: Math.max(8, dock.y - height - 12)
    width: Math.min(474, host.width - 16)
    height: Math.min(body.implicitHeight + 36, Math.max(140, host.height - 16))
    padding: 18
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    background: App.Glass {
        backdrop: sheet.visible ? sheet.host.paperBackdrop : null
        track: sheet.x + sheet.y
        radius: 22
        tint: 0.16
        scrim: 0.63
        edge: "#70ffffff"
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
        running: sheet.visible && sheet.showStyles && sheet.words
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
        contentHeight: body.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { policy: scroll.contentHeight > scroll.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }
        Column {
            id: body
            width: scroll.width
            spacing: 13
            Item {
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
                width: parent.width; height: 78; radius: 12
                visible: sheet.showStyles
                color: "#70080a0e"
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
                                text: modelData; font.family: "Georgia"
                                height: 60
                                verticalAlignment: Text.AlignVCenter
                                color: effect === "highlight" ? "#18191e"
                                     : current || (sheet.words && host.readAlongEffect === "flow" && index < sheet.spoken)
                                       ? sheet.accent : "#faf5eb"
                                font.pixelSize: Math.round(Math.min(24, (body.width - 38) / 13)
                                                           * (effect === "enlarge" ? host.readAlongWordScale : 1))
                                Behavior on font.pixelSize { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                font.underline: effect === "underline"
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
                width: parent.width; spacing: 5; visible: sheet.showStyles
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
            Flow {
                width: parent.width; spacing: 5; visible: sheet.showStyles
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
                Caption { width: Math.max(0, body.width - 287); visible: width > 55; height: 35; text: qsTr("Colour") }
                Repeater {
                    model: sheet.paletteNames
                    delegate: Item {
                        required property int index
                        required property string modelData
                        width: Math.min(41, body.width / sheet.paletteNames.length); height: 35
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
            Row {
                width: parent.width; visible: sheet.showStyles && sheet.enlarge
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
            Rectangle { width: parent.width; height: 1; color: "#24ffffff" }
            Item {
                width: parent.width; height: Math.max(38, followLabel.implicitHeight + 23)
                Caption { text: qsTr("Follow my reading"); font.weight: Font.DemiBold }
                Caption {
                    id: followLabel
                    objectName: "readerFollowExplanation"
                    y: 20; width: parent.width - 65; wrapMode: Text.WordWrap; font.pixelSize: 11; color: "#adaeb9"
                    text: !host.audioFollowAllowed ? qsTr("This recording's chapters don't line up with the book.")
                          : host.readAlongAvailable ? qsTr("Turn pages with the narration") : qsTr("Audio keeps pace with your page turns")
                }
                Pick {
                    targetName: "readerFollowToggle"; anchors.right: parent.right
                    width: 54; enabled: host.audioFollowAllowed
                    selected: host.followOn; label: selected ? qsTr("On") : qsTr("Off")
                    onPicked: host.followToggled(!host.followOn)
                }
            }
            Row {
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
