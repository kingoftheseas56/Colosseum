import QtQuick

Column {
    id: hall
    required property var entries
    required property bool presented
    property Loader layerLoader
    readonly property bool compact: width < 720
    readonly property bool opening: !!flight.origin && flight.expanding && flight.progress < 1
    signal enter(var entry, Item room)
    signal browse(var entry, Item room)
    signal reveal(Item room)
    signal leaveTop()
    signal leaveBottom()
    spacing: compact ? 32 : 44
    bottomPadding: 96

    Theme { id: theme }

    // Exhibition order and the stills belong to Home. Installation controls admission.
    readonly property var scenes: ({
        onepiece: qsTr("The East Blue chart: Luffy's route, island by island."),
        cosmere: qsTr("Begin here: three doors into Sanderson's connected epic."),
        dcau: qsTr("Gotham, Metropolis, the Watchtower and Future Gotham."),
        starwars: qsTr("The eras of a galaxy far, far away, in orbit."),
        dexter: qsTr("The case box: every season, novel and comic, slide by slide."),
        marvel: qsTr("The Infinity Gauntlet: one stone for each phase.")
    })
    readonly property var exhibits: {
        const keys = Object.keys(scenes)
        return entries.map(entry => {
            const key = entry.extensionId.replace(/^com\.colosseum\.universe\./, "")
            const rank = keys.indexOf(key)
            return { entry, rank: rank < 0 ? keys.length : rank,
                     still: rank < 0 ? entry.banner : Qt.resolvedUrl("assets/tributes/" + key + ".jpg"),
                     caption: rank < 0 ? entry.blurb : scenes[key] }
        }).sort((a, b) => a.rank - b.rank)
    }

    function focusRoom(index) {
        const room = rooms.itemAt(Math.min(index, rooms.count - 1))
        if (room) {
            room.forceActiveFocus(Qt.TabFocusReason)
            reveal(room.revealArea)
        }
    }

    Item {
        width: hall.width
        height: heading.height
        Text {
            id: heading
            text: qsTr("The Tributes")
            font.family: theme.display
            font.pixelSize: theme.fontSize(hall.compact ? 26 : 30)
            color: theme.ink
        }
        Text {
            anchors.right: parent.right
            anchors.baseline: heading.baseline
            visible: x > heading.width + 16
            text: (rooms.count === 6 ? qsTr("Six rooms") : (rooms.count === 1 ? qsTr("One room") : qsTr("%1 rooms").arg(rooms.count)))
                  + qsTr(" · Scroll to walk the hall")
            font.family: theme.ui
            font.capitalization: Font.AllUppercase
            font.letterSpacing: 2.4
            font.pixelSize: theme.fontSize(12)
            color: theme.inkDim
        }
    }

    Repeater {
        id: rooms
        model: hall.presented ? hall.exhibits : []
        delegate: Item {
            id: room
            required property int index
            required property var modelData
            readonly property int roomIndex: index
            readonly property var entry: modelData.entry
            readonly property bool flipped: !hall.compact && index % 2 === 1
            readonly property bool highlighted: activeFocus || hover.hovered
            readonly property alias artwork: art
            // The floating Home dock covers the left placards and compact actions.
            readonly property alias revealArea: clearance
            Item {
                id: clearance
                width: room.width
                height: room.height + (room.flipped || hall.compact ? 80 : 0)
            }
            objectName: "tributeRoom_" + index
            width: hall.width
            height: hall.compact ? art.height + 18 + plaque.height : Math.max(art.height, plaque.height + 6)
            activeFocusOnTab: true
            Accessible.role: Accessible.Button
            Accessible.name: qsTr("Enter tribute") + " " + entry.name
            Accessible.onPressAction: open()

            function open() {
                if (flight.visible) return
                if (hall.layerLoader && art.ready) flight.start(room)
                hall.enter(entry, room)
            }
            Keys.onReturnPressed: open()
            Keys.onEnterPressed: open()
            Keys.onSpacePressed: open()
            Keys.onSelectPressed: open()
            Keys.onUpPressed: {
                if (index > 0) hall.focusRoom(index - 1)
                else hall.leaveTop()
            }
            Keys.onDownPressed: {
                if (index + 1 < rooms.count) hall.focusRoom(index + 1)
                else hall.leaveBottom()
            }
            Keys.onRightPressed: event => {
                event.accepted = browseLink.visible
                if (event.accepted) browseLink.forceActiveFocus(Qt.TabFocusReason)
            }

            RoundedPosterImage {
                id: art
                objectName: "tributeGlimpse_" + room.index
                x: room.flipped ? room.width - width : 0
                y: (hall.compact ? 0 : room.height - height) - (room.highlighted ? 4 : 0)
                Behavior on y { NumberAnimation { duration: 350; easing.type: Easing.OutCubic } }
                width: hall.compact ? room.width : room.width - plaque.width - 28
                height: width * 7 / 16
                radius: 18
                hovered: room.highlighted
                sources: [room.modelData.still, room.entry.banner].filter(Boolean)
                placeholderTitle: room.entry.name
                decodeSize: Qt.size(1600, 700)
                HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: room.open() }
                Text {
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: 18
                    text: qsTr("Enter tribute")
                    font.family: theme.ui
                    font.capitalization: Font.AllUppercase
                    font.letterSpacing: 1.6
                    font.pixelSize: theme.fontSize(12)
                    color: theme.ink
                    style: Text.Raised
                    styleColor: "black"
                    opacity: room.highlighted ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 250 } }
                }
            }
            Column {
                id: plaque
                width: hall.compact ? room.width : 260
                x: hall.compact || room.flipped ? 0 : room.width - width
                y: hall.compact ? art.height + 18 : room.height - height - 6
                spacing: 10
                Text {
                    text: String(room.index + 1).padStart(2, "0")
                    font.family: theme.display
                    font.pixelSize: theme.fontSize(13)
                    font.letterSpacing: 1
                    color: theme.gold
                }
                Rectangle { width: 34; height: 1; color: theme.gold; opacity: 0.6 }
                Text {
                    width: parent.width
                    wrapMode: Text.Wrap
                    text: room.entry.name
                    font.family: theme.display
                    font.pixelSize: theme.fontSize(hall.compact ? 28 : 34)
                    color: theme.ink
                }
                Text {
                    width: parent.width
                    wrapMode: Text.Wrap
                    text: room.modelData.caption
                    color: theme.inkDim
                    font.family: theme.ui
                    font.pixelSize: theme.fontSize(13)
                    lineHeight: 1.3
                }
                Flow {
                    width: parent.width
                    spacing: 10
                    Text {
                        objectName: "tributeEnter_" + room.index
                        text: qsTr("Enter tribute")
                        rightPadding: 22
                        PlayerIcon {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            width: 16; height: 16
                            kind: "back"
                            rotation: 180
                            iconSize: 15
                            ink: theme.gold
                        }
                        height: Math.max(44, implicitHeight)
                        verticalAlignment: Text.AlignVCenter
                        color: theme.gold
                        font.family: theme.ui
                        font.pixelSize: theme.fontSize(12)
                        font.capitalization: Font.AllUppercase
                        font.letterSpacing: 1.6
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: room.open() }
                    }
                    Text {
                        id: browseLink
                        objectName: "tributeBrowse_" + room.index
                        visible: room.entry.standard
                        text: qsTr("Browse universe")
                        height: Math.max(44, implicitHeight)
                        verticalAlignment: Text.AlignVCenter
                        font.family: theme.ui
                        font.pixelSize: theme.fontSize(12)
                        font.underline: activeFocus || browseHover.hovered
                        color: activeFocus ? theme.gold : theme.inkDim
                        activeFocusOnTab: true
                        Accessible.role: Accessible.Link
                        Accessible.name: text
                        Accessible.onPressAction: hall.browse(room.entry, room)
                        HoverHandler { id: browseHover; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: hall.browse(room.entry, room) }
                        Keys.onLeftPressed: room.forceActiveFocus(Qt.BacktabFocusReason)
                        Keys.onReturnPressed: hall.browse(room.entry, room)
                        Keys.onEnterPressed: hall.browse(room.entry, room)
                        Keys.onSpacePressed: hall.browse(room.entry, room)
                        Keys.onSelectPressed: hall.browse(room.entry, room)
                    }
                }
            }
        }
    }

    // Reuse the still across the asynchronous load. The real page stays at its
    // final layout size, so the transition never resizes an active 3D scene.
    Item {
        id: flight
        objectName: "tributeFlight"
        parent: hall.layerLoader ? hall.layerLoader.parent : hall
        z: hall.layerLoader ? hall.layerLoader.z + 1 : 0
        property Item origin
        property rect frame
        property real progress: 0
        property bool expanding: false
        visible: !!origin && (motion.running || (expanding && still.opacity > 0))
        x: frame.x * (1 - progress)
        y: frame.y * (1 - progress)
        width: frame.width + (parent.width - frame.width) * progress
        height: frame.height + (parent.height - frame.height) * progress
        function start(room) {
            origin = room
            frame = room.artwork.mapToItem(parent, 0, 0, room.artwork.width, room.artwork.height)
            expanding = true
            progress = 0
            motion.to = 1
            motion.restart()
        }
        function close() {
            if (!origin) return
            frame = origin.artwork.mapToItem(parent, 0, 0, origin.artwork.width, origin.artwork.height)
            motion.to = 0
            motion.restart()
            expanding = false
        }
        NumberAnimation {
            id: motion
            target: flight
            property: "progress"
            duration: 620
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.65, 0, 0.2, 1, 1, 1]
            onFinished: if (!flight.expanding) flight.origin = null
        }
        RoundedPosterImage {
            anchors.fill: parent
            id: still
            sources: flight.origin ? [flight.origin.artwork.activeSource] : []
            decodeSize: Qt.size(1600, 700)
            revealDuration: 0
            radius: 18 * (1 - flight.progress)
            opacity: flight.expanding && flight.progress === 1 && hall.layerLoader?.status !== Loader.Loading ? 0 : 1
            Behavior on opacity { enabled: flight.expanding; NumberAnimation { duration: 140 } }
        }
        enabled: hall.opening || !expanding
        MouseArea { anchors.fill: parent }
        Connections {
            target: hall.layerLoader
            function onStatusChanged() {
                if (flight.origin && hall.layerLoader.status === Loader.Error)
                    hall.layerLoader.active = false
            }
            function onActiveChanged() {
                if (!hall.layerLoader.active) flight.close()
            }
        }
    }
}
