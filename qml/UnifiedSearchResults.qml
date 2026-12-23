import QtQuick
import QtQuick.Controls
import QtQuick.Effects

// World adapters supply presentation fields and opaque activation data.
// No provider queries, catalogue identities or navigation live in this component.
Item {
    id: win
    property var results: []
    property var formats: []
    property int filter: 0
    property int cursor: 0
    property string status: ""
    property string actionLabel: qsTr("Open")
    property string emptyLabel: qsTr("No matches")
    property color accent: "#592b30"
    property real bottomInset: 0
    property real tvDockBottomInset: 0
    property bool tvSearch: false
    property var tvNavigator: null
    readonly property Item formatAction: filterButton.keyboardAction
    readonly property alias resultViewport: page
    // Biblio's audio-only jackets are square in the hero but had narrow list slots.
    property bool useEntryRowAspect: true
    signal activated(var entry)
    signal filterSelected(int index)
    readonly property var best: results[0] || null
    readonly property bool mobile: width < 880
    readonly property real inset: mobile ? 16 : Math.max(40, (width - 1220) / 2)
    readonly property string icons: "../assets/icons/"
    readonly property color gold: "#f0c44a"
    readonly property color ink: "#f7f5f0"
    readonly property color muted: "#bcb9be"
    Theme {
        id: theme
    }
    function open(entry) {
        if (entry)
            activated(entry);
    }
    function reset() {
        cursor = 0;
        page.contentY = 0;
    }
    onResultsChanged: cursor = Math.min(cursor, Math.max(0, results.length - 1))
    function move(step) {
        cursor = Math.max(0, Math.min(results.length - 1, cursor + step));
        const item = cursor ? others.itemAt(cursor - 1) : spot;
        if (!item)
            return;
        const y = item.mapToItem(body, 0, 0).y;
        page.contentY = cursor === 0 ? 0 : Math.max(0, Math.min(y, Math.max(page.contentY, y + item.height - page.height + 8)));
    }
    component Label: Text {
        font.family: theme.ui
        font.pixelSize: 15
        color: win.ink
        textFormat: Text.PlainText
    }
    component Caps: Label {
        font.weight: Font.DemiBold
        font.pixelSize: 11
        font.letterSpacing: 1.7
        color: win.gold
    }
    component Icon: Image {
        property string glyph
        source: win.icons + glyph + ".svg"
        sourceSize: Qt.size(20, 20)
        width: 20
        height: 20
    }
    component ButtonFace: Rectangle {
        id: btn
        property string caption
        property string symbol: ""
        property bool main: false
        signal hit
        readonly property alias keyboardAction: tap
        height: 46
        implicitWidth: labelGroup.width + 30
        radius: 11
        border.color: main ? "transparent" : "#38ffffff"
        color: main ? (tap.hovered ? "#ffda78" : win.gold) : tap.hovered ? "#20ffffff" : "#0affffff"
        Row {
            id: labelGroup
            anchors.centerIn: parent
            spacing: 9
            Icon {
                visible: !!btn.symbol
                glyph: btn.symbol || "lucide/search"
                anchors.verticalCenter: parent.verticalCenter
            }
            Label {
                text: btn.caption
                color: btn.main ? "#231806" : win.ink
                font.pixelSize: btn.main ? 16 : 14
                font.weight: Font.DemiBold
                anchors.verticalCenter: parent.verticalCenter
            }
        }
        KeyboardAction {
            id: tap
            objectName: win.tvSearch ? btn.objectName : ""
            anchors.fill: parent
            accessibleName: btn.caption
            onTriggered: btn.hit()
            focusPrimary: btn.main
        }
    }
    component Jacket: Item {
        id: jacket
        property bool round: false
        property alias source: image.source
        // GPU backends (desktop, web) mask with one MultiEffect pass; the
        // software backend cannot run shader effects and keeps the Canvas path.
        readonly property bool maskOnGpu: round && jacket.GraphicsInfo.api !== GraphicsInfo.Software
        Image {
            id: image
            anchors.fill: parent
            visible: !jacket.round || jacket.maskOnGpu
            fillMode: jacket.round ? Image.PreserveAspectCrop : Image.PreserveAspectFit
            mipmap: true
            asynchronous: true
            sourceSize.width: Math.ceil(width * 2)
            layer.enabled: jacket.maskOnGpu
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: roundMask
                autoPaddingEnabled: false
            }
        }
        Rectangle {
            id: roundMask
            anchors.fill: parent
            radius: width / 2
            visible: false
            layer.enabled: jacket.maskOnGpu
        }
        Loader {
            anchors.fill: parent
            active: jacket.round && !jacket.maskOnGpu
            sourceComponent: Canvas {
                property bool ready: image.status === Image.Ready
                property url artwork: image.source
                onReadyChanged: requestPaint()
                onArtworkChanged: requestPaint()
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()
                // A cached cover can be Ready before this Canvas exists.
                Component.onCompleted: requestPaint()
                onPaint: {
                    const c = getContext("2d");
                    c.clearRect(0, 0, width, height);
                    if (!ready || !image.implicitWidth || !image.implicitHeight)
                        return;
                    const scale = Math.max(width / image.implicitWidth, height / image.implicitHeight);
                    const w = image.implicitWidth * scale, h = image.implicitHeight * scale;
                    c.save();
                    c.beginPath();
                    c.arc(width / 2, height / 2, width / 2, 0, 2 * Math.PI);
                    c.clip();
                    c.drawImage(image, (width - w) / 2, (height - h) / 2, w, h);
                    c.restore();
                }
            }
        }
        Rectangle {
            anchors.fill: parent
            border.color: "#21ffffff"
            color: "transparent"
            radius: jacket.round ? width / 2 : 2
        }
    }
    Item {
        id: stage
        anchors.fill: parent
        Rectangle {
            anchors.fill: parent
            color: "#101116"
        }
        Canvas {
            width: parent.width
            height: parent.height
            property string tint: win.accent.toString()
            onTintChanged: requestPaint()
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onPaint: {
                let c = getContext("2d");
                c.clearRect(0, 0, width, height);
                let x = width * (mobile ? .26 : .21), y = mobile ? 245 : 365, g = c.createRadialGradient(x, y, 0, x, y, mobile ? 455 : Math.max(540, width * .49));
                g.addColorStop(0, tint);
                g.addColorStop(1, "#101116");
                c.fillStyle = g;
                c.fillRect(0, 0, width, height);
            }
        }

        Row {
            id: header
            x: inset
            width: parent.width - 2 * x
            height: 44
            Label {
                objectName: "unifiedSearchStatus"
                width: parent.width - filterButton.width - 4
                anchors.verticalCenter: parent.verticalCenter
                text: win.status
                font.pixelSize: 13
                color: win.muted
                elide: Text.ElideRight
            }
            ButtonFace {
                id: filterButton
                objectName: win.tvSearch ? "unifiedFormatAction" : ""
                visible: win.formats.length > 0
                height: 40
                symbol: "lucide/sliders-horizontal"
                caption: win.formats[win.filter] || ""
                onHit: options.open()
                Menu {
                    id: options
                    y: parent.height
                    Instantiator {
                        model: win.formats
                        MenuItem {
                            required property int index
                            required property string modelData
                            text: modelData
                            checkable: true
                            checked: win.filter === index
                            onTriggered: win.filterSelected(index)
                        }
                        onObjectAdded: (i, obj) => options.insertItem(i, obj)
                        onObjectRemoved: (i, obj) => options.removeItem(obj)
                    }
                }
            }
        }
        Flickable {
            id: page
            function keyboardFocusEntry(reason) {
                return win.tvSearch && reason !== Qt.BacktabFocusReason
                    && win.tvNavigator.focusInSection(action.keyboardAction, Qt.Key_Down, reason)
            }
            ScrollBar.vertical: HouseScrollBar {
                flick: page
            }
            x: inset
            y: header.y + header.height + 12
            width: parent.width - 2 * x
            height: Math.max(0, parent.height - y)
            clip: true
            contentWidth: width
            contentHeight: body.height + 32 + Math.max(win.bottomInset, win.tvDockBottomInset)
            boundsBehavior: Flickable.StopAtBounds
            Item {
                id: body
                width: page.width
                height: !best ? start.height : mobile ? more.y + more.height : Math.max(spot.height, more.height)

                Label {
                    id: start
                    visible: !best
                    text: win.emptyLabel
                    font.family: theme.display
                    font.pixelSize: mobile ? 24 : 36
                }
                Item {
                    id: spot
                    visible: !!best
                    x: results.length === 1 ? (parent.width - width) / 2 : 0
                    width: mobile ? parent.width : Math.floor(parent.width * .45)
                    height: action.y + action.height + 12
                    property bool isSeries: !!best?.series && !!best.covers?.length
                    property bool dual: !!best?.secondaryCover
                    Caps {
                        anchors.horizontalCenter: !mobile && results.length === 1 ? parent.horizontalCenter : undefined
                        text: best?.eyebrow || qsTr("TOP MATCH")
                    }
                    Item {
                        id: artwork
                        y: 32
                        width: mobile ? 132 : parent.width
                        height: mobile ? (win.useEntryRowAspect && (best?.round || best?.aspect === 1) ? width : 174)
                            : Math.max(96, Math.min(337, parent.width * .58, page.height - win.bottomInset - meta.height - y - action.height - 48))
                        Repeater {
                            model: spot.isSeries ? Math.min(3, best.covers.length) : 1
                            Jacket {
                                required property int index
                                height: artwork.height * (spot.isSeries && index !== 1 ? .83 : 1)
                                objectName: "unifiedTopCover"
                                round: !spot.isSeries && !!best?.round
                                width: height * (spot.isSeries ? .687 : round ? 1 : best?.aspect || .662)
                                x: spot.isSeries ? (artwork.width - width) / 2 + (index - (Math.min(3, best.covers.length) - 1) / 2) * width * (mobile ? .38 : .62) : mobile ? 0 : (artwork.width - width) / 2 - (spot.dual ? 32 : 0)
                                anchors.bottom: parent.bottom
                                z: index === 1 ? 2 : 1
                                source: spot.isSeries ? best.covers[index] : win.best?.cover || ""
                            }
                        }
                        Rectangle {
                            visible: spot.dual
                            z: 4
                            width: parent.height * .44
                            height: width
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: -5
                            anchors.right: parent.right
                            anchors.rightMargin: mobile ? 0 : (parent.width - parent.height * .662) / 2 - 40
                            color: "#171317"
                            radius: 5
                            Jacket {
                                anchors.fill: parent
                                anchors.margins: 3
                                source: best?.secondaryCover || ""
                            }
                        }
                        KeyboardAction {
                            anchors.fill: parent
                            z: 5
                            focusEnabled: !win.tvSearch // same action as Open; keep the pointer target
                            accessibleName: best?.title || ""
                            onTriggered: win.open(best)
                        }
                    }
                    Column {
                        id: meta
                        x: mobile ? 150 : 0
                        y: mobile ? artwork.y + Math.max(0, (artwork.height - height) / 2) : artwork.y + artwork.height + 16
                        width: parent.width - x
                        spacing: mobile ? 7 : 9
                        Label {
                            width: parent.width
                            text: best?.title || ""
                            horizontalAlignment: mobile ? Text.AlignLeft : Text.AlignHCenter
                            font.family: theme.display
                            font.pixelSize: mobile ? 31 : Math.min(spot.isSeries ? 43 : 55, page.height * .08)
                            fontSizeMode: Text.HorizontalFit
                            minimumPixelSize: mobile ? 21 : 26
                            wrapMode: mobile ? Text.WordWrap : Text.NoWrap
                            maximumLineCount: mobile ? 2 : 1
                            elide: Text.ElideRight
                        }
                        Label {
                            width: parent.width
                            text: best?.subtitle || ""
                            visible: text.length > 0
                            color: "#e6dfe0"
                            font.pixelSize: mobile ? 14 : 18
                            wrapMode: Text.WordWrap
                            horizontalAlignment: mobile ? Text.AlignLeft : Text.AlignHCenter
                        }
                        Label {
                            width: parent.width
                            wrapMode: Text.WordWrap
                            text: best?.description || ""
                            visible: text.length > 0
                            horizontalAlignment: mobile ? Text.AlignLeft : Text.AlignHCenter
                            color: win.muted
                            font.pixelSize: mobile ? 13 : 15
                        }
                    }
                    ButtonFace {
                        id: action
                        objectName: "unifiedTopAction"
                        y: mobile ? Math.max(meta.y + meta.height, artwork.y + artwork.height) + 23 : meta.y + meta.height + 18
                        width: mobile ? parent.width : Math.min(310, parent.width)
                        anchors.horizontalCenter: parent.horizontalCenter
                        caption: best?.actionLabel || win.actionLabel
                        main: true
                        height: mobile ? 48 : 54
                        onHit: win.open(best)
                        Keys.onRightPressed: event => {
                            event.accepted = win.tvSearch && !win.mobile
                                && win.tvNavigator.focusInSection(more, Qt.Key_Down, Qt.TabFocusReason)
                        }
                    }
                }
                Rectangle {
                    visible: !mobile && !!best && results.length > 1
                    x: spot.width + 21
                    width: 1
                    height: Math.min(body.height, page.height - 32)
                    color: "#26ffffff"
                }
                Column {
                    id: more
                    x: mobile ? 0 : spot.width + 70
                    y: mobile ? spot.height + 20 : 0
                    width: parent.width - x
                    visible: !!best && results.length > 1
                    Keys.onLeftPressed: event => {
                        event.accepted = win.tvSearch && !win.mobile
                            && win.tvNavigator.focusInSection(action.keyboardAction, Qt.Key_Up, Qt.BacktabFocusReason)
                    }
                    Item {
                        width: parent.width
                        height: mobile ? 32 : 39
                        Caps {
                            text: best?.sectionLabel || qsTr("MORE RESULTS")
                            color: win.muted
                        }
                        Label {
                            anchors.right: parent.right
                            anchors.rightMargin: mobile ? 0 : 20   // clear of the scroll bar
                            text: String(results.length - 1)
                            font.pixelSize: 13
                            color: win.muted
                        }
                    }
                    Repeater {
                        id: others
                        model: results.slice(1)
                        Item {
                            id: entry
                            required property var modelData
                            required property int index
                            width: more.width
                            height: mobile ? 106 : Math.max(101, Math.min(116, (page.height - 55) / 7))
                            Rectangle {
                                anchors.fill: parent
                                radius: 11
                                color: choose.hovered || win.cursor === entry.index + 1 ? "#14ffffff" : "transparent"
                            }
                            Jacket {
                                id: mini
                                anchors.verticalCenter: parent.verticalCenter
                                x: mobile ? 0 : 4
                                height: mobile ? 82 : Math.min(92, entry.height - 18)
                                objectName: "unifiedRowCover_" + entry.index
                                round: !!entry.modelData.round
                                width: height * (round ? 1 : win.useEntryRowAspect ? entry.modelData.aspect || .66 : .66)
                                source: entry.modelData.cover
                            }
                            Column {
                                x: mini.x + mini.width + (mobile ? 14 : 22)
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - x - (mobile ? 29 : 42)
                                spacing: mobile ? 5 : 6
                                Label {
                                    text: entry.modelData.title
                                    font.family: theme.display
                                    font.pixelSize: mobile ? 20 : 24
                                    width: parent.width
                                    elide: Text.ElideRight
                                }
                                Label {
                                    text: entry.modelData.subtitle
                                    visible: text.length > 0
                                    font.pixelSize: mobile ? 12 : 14
                                    color: win.muted
                                    width: parent.width
                                    elide: Text.ElideRight
                                }
                                Label {
                                    text: entry.modelData.description || ""
                                    visible: text.length > 0
                                    font.pixelSize: mobile ? 12 : 13
                                    color: entry.modelData.local ? "#a5d8c0" : "#aba9af"
                                    width: parent.width
                                    elide: Text.ElideRight
                                }
                            }
                            Icon {
                                anchors.right: parent.right
                                anchors.rightMargin: mobile ? 0 : 8
                                anchors.verticalCenter: parent.verticalCenter
                                glyph: "lucide/chevron-right"
                                opacity: .65
                            }
                            Rectangle {
                                anchors.bottom: parent.bottom
                                width: parent.width
                                height: 1
                                color: "#1affffff"
                            }
                            KeyboardAction {
                                id: choose
                                objectName: "searchResult_" + (entry.modelData.data?.id || entry.index)
                                onActiveFocusChanged: if (activeFocus) {
                                    win.cursor = entry.index + 1;
                                    if (!win.tvSearch) win.move(0);
                                }
                                anchors.fill: parent
                                accessibleName: entry.modelData.title
                                onTriggered: win.open(entry.modelData)
                            }
                        }
                    }
                }
            }
        }

        ScrollGlide {
            id: glide
            flick: page
        }
        KeyboardScrollController {
            flick: page
            glide: glide
            arrowScrolling: win.tvSearch
        }
    }
}
