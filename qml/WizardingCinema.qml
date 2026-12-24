pragma ComponentBehavior: Bound
import QtQuick

Column {
    id: root

    required property string textFamily
    required property var films
    property var filmGroups: [
        { title: qsTr("Harry Potter"), items: films.slice(0, 8) },
        { title: qsTr("Fantastic Beasts"), items: films.slice(8) }
    ]
    required property url wall
    required property url compactWall
    required property real viewportHeight
    property bool expandedWall: false
    property bool reducedMotion: false
    property bool numberedScreens: false
    property bool reelWear: false          // worn steel frame edges, for TV season reels
    property int series: 0
    property var positions: []
    property var selections: []
    readonly property int position: positions[series] || 0
    readonly property int selected: selections[series] || 0
    readonly property var posters: filmGroups[series]?.items || []
    readonly property var selectedFilm: posters[selected]
    signal filmRequested(var film)

    onFilmGroupsChanged: {
        series = 0
        positions = []
        selections = []
    }

    spacing: 16

    function select(index) {
        const next = selections.slice()
        next[series] = index
        selections = next
    }

    function turn(direction) { show(position + direction) }

    function show(target) {
        const index = Math.max(0, Math.min(posters.length - 1, target))
        if (index === position) return
        const next = positions.slice()
        next[series] = index
        positions = next
        select(index)
    }

    Theme { id: theme }

    WizardingGroupTabs {
        width: root.width
        titles: root.filmGroups.map((group, index) => root.numberedScreens
            ? qsTr("Screen %1 · %2").arg(index + 1).arg(group.title) : group.title)
        textFamily: root.textFamily
        currentIndex: root.series
        automationPrefix: "wizardingFilmSeries_"
        onGroupRequested: index => root.series = index
    }

    KeyboardAction {
        id: stage
        readonly property string keyboardArtwork: root.selectedFilm?.cover || ""
        objectName: "wizardingCinemaStage"
        width: root.width
        height: compact ? Math.min(560, Math.max(280, width * 1.08))
                        : Math.min(680, Math.max(310, Math.min(width * 0.68, root.viewportHeight * 0.66)))
        clip: true
        pointerEnabled: false
        showFocusFrame: false
        accessibleName: qsTr("%1 poster wall").arg(root.filmGroups[root.series]?.title || "")
        accessibleDescription: root.selectedFilm
            ? qsTr("%1, %2. Use Left and Right to browse, then Enter to open in Theatre.")
                .arg(root.selectedFilm.title).arg(root.selectedFilm.releaseInfo || "")
            : ""
        onTriggered: if (root.selectedFilm) root.filmRequested(root.selectedFilm)
        Keys.onLeftPressed: root.turn(-1)
        Keys.onRightPressed: root.turn(1)

        readonly property bool compact: width <= 600
        readonly property bool wide: root.expandedWall && width >= 720
        readonly property real posterWidth: Math.min(width * (compact ? 0.62 : wide ? 0.26 : 0.40),
                                                      height * (compact ? 0.60 : 0.595))
        readonly property real angle: (compact ? 43 : wide ? 50 : 57) * Math.PI / 180
        readonly property real cosine: Math.cos(angle)
        readonly property real sine: Math.sin(angle)
        readonly property real front: width * (compact ? 0.10 : wide ? 0.055 : 0.08)
        readonly property real perspective: posterWidth * (wide ? 3.9 : 2.53)
        readonly property real originX: Math.min(width * 1.05, front + posterWidth * (wide ? 2.32 : 2.75))
        readonly property real depth: Math.min(15, Math.max(5, width * 0.012))
        // How far the hand travels per poster: from the second poster's place on the wall to the first's.
        readonly property real stride: Math.max(60, wallX(posterWidth * (wide ? 1.12 : 1.16)) - wallX(0))
        function wallX(along) {
            const distance = 1 + (along * sine - depth * cosine) / perspective
            return originX + (front + along * cosine + depth * sine - originX) / distance
        }
        property bool held: false
        property bool glides: true
        property real heldTrack: 0
        property real track: held ? heldTrack : root.position
        Behavior on track {
            enabled: stage.glides && !root.reducedMotion
            NumberAnimation { duration: 560; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 0.75, 0.24, 1, 1, 1] }
        }

        Image {
            anchors.fill: parent
            readonly property bool ambientDecoration: true
            source: stage.compact ? root.compactWall : root.wall
            mipmap: true
        }

        Repeater {
            model: root.posters
            delegate: Item {
                id: slot
                required property int index
                required property var modelData
                width: stage.posterWidth
                height: width * 1.49
                z: root.posters.length - index
                readonly property real along: (index - stage.track) * width * (stage.wide ? 1.12 : 1.16)
                readonly property real distance: 1 + (along * stage.sine - stage.depth * stage.cosine) / stage.perspective
                readonly property real slope: stage.sine / stage.perspective
                visible: distance > 0.2 && along > -width * 1.2

                transform: Matrix4x4 {
                    matrix: Qt.matrix4x4(
                        stage.cosine + stage.originX * slot.slope, 0, 0,
                        stage.originX * (slot.distance - 1) + stage.front + slot.along * stage.cosine + stage.depth * stage.sine,
                        stage.height / 2 * slot.slope, 1, 0, stage.height / 2 * slot.distance - slot.height / 2,
                        0, 0, 1, 0,
                        slot.slope, 0, 0, slot.distance)
                }

                Rectangle {
                    x: -5; y: 7; width: parent.width + 7; height: parent.height + 5
                    color: "#82100e0b"; radius: 4
                }
                WizardingArtwork {
                    anchors.fill: parent
                    objectName: "wizardingFilm_" + slot.modelData.id
                    title: slot.modelData.title
                    artwork: slot.modelData.cover
                    treatment: "frame"
                    frameWidth: Math.min(10, Math.max(4, stage.width * 0.007))
                    selected: hovered || (stage.activeFocus && root.selected === slot.index)
                    tabStop: false
                    onHoveredChanged: if (hovered) root.select(slot.index)
                    onTriggered: {
                        root.select(slot.index)
                        stage.forceActiveFocus(Qt.MouseFocusReason)
                        root.filmRequested(slot.modelData)
                    }
                }
                Loader {
                    active: !!slot.modelData.mark
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: 9
                    sourceComponent: Rectangle {
                        implicitWidth: markText.implicitWidth + 12
                        implicitHeight: markText.implicitHeight + 6
                        radius: 3
                        color: "#db1a1514"
                        Text {
                            id: markText
                            anchors.centerIn: parent
                            color: "#ede2d3"
                            font.family: root.textFamily
                            font.pixelSize: 11
                            text: slot.modelData.mark || ""
                        }
                    }
                }
                Loader {
                    anchors.fill: parent
                    anchors.margins: 1
                    active: root.reelWear
                    sourceComponent: ReelWear { objectName: "wizardingReelWear_" + slot.index }
                }
            }
        }

        WheelHandler {
            orientation: Qt.Horizontal
            property real accumulated: 0
            property bool stepped: false
            onActiveChanged: if (!active) { accumulated = 0; stepped = false }
            onWheel: event => {
                const movement = event.pixelDelta.x || event.angleDelta.x
                if (!movement) return
                if (accumulated * movement < 0) { accumulated = 0; stepped = false }
                accumulated += movement
                if (!stepped && Math.abs(accumulated) >= 24) {
                    root.turn(accumulated > 0 ? -1 : 1)
                    stepped = true
                }
                event.accepted = true
            }
        }
        DragHandler {
            id: wallDrag
            objectName: "wizardingCinemaDrag"
            target: null
            yAxis.enabled: false
            property real from: 0
            property real travel: 0
            property real speed: 0
            property double movedAt: 0
            onActiveTranslationChanged: if (active) {
                travel = activeTranslation.x
                speed = centroid.velocity.x
                movedAt = Date.now()
                stage.heldTrack = Math.max(-0.25, Math.min(root.posters.length - 0.75, from - travel / stage.stride))
            }
            onActiveChanged: {
                if (active) {
                    from = stage.track
                    travel = 0
                    speed = 0
                    stage.glides = false
                    stage.heldTrack = from
                    stage.held = true
                    return
                }
                // A quick throw carries on past the finger; a short pull still turns one poster.
                const thrown = Date.now() - movedAt < 80 ? Math.max(-3, Math.min(3, speed * 0.18 / stage.stride)) : 0
                let target = Math.round(stage.heldTrack - thrown)
                if (target === root.position && Math.abs(travel) > 35)
                    target += travel < 0 ? 1 : -1
                root.show(target)
                stage.glides = true
                stage.held = false
            }
        }
        Repeater {
            model: [-1, 1]
            delegate: KeyboardAction {
                id: arrow
                required property int modelData
                z: 30
                width: 44
                height: 48
                x: modelData < 0 ? 12 : stage.width - width - 12
                y: stage.wide ? stage.height - height - 12 : (stage.height - height) / 2
                visible: modelData < 0 ? root.position > 0 : root.position < root.posters.length - 1
                objectName: modelData < 0 ? "wizardingFilmPrevious" : "wizardingFilmNext"
                accessibleName: modelData < 0 ? qsTr("Previous film") : qsTr("Next film")
                onTriggered: root.turn(modelData)
                Rectangle {
                    anchors.fill: parent
                    radius: 22
                    border.color: "#24ffffff"
                    color: arrow.interactionActive ? "#38362f" : "#c4171714"
                }
                Image {
                    anchors.centerIn: parent
                    width: 21; height: 21
                    source: arrow.modelData < 0 ? "../assets/icons/lucide/chevron-left.svg"
                                                : "../assets/icons/lucide/chevron-right.svg"
                }
            }
        }
    }


    // Static chrome on the frame's edge band only; it never tints the poster.
    component ReelWear: Canvas {
        opacity: 0.40
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            for (let d = 0; d < 4; d++) {
                const len = d < 2 ? width : height
                for (let n = 0; n < len * .36; n++) {
                    const u = (n * 23.59 + d * 33.09) % len
                    const j = (n * 13.71 + d * 7.92) % 2.2
                    const size = .45 + (n * 11.03) % 3.9
                    const a = (n * 3.37 + d) % 1
                    if (a > .69) continue
                    ctx.globalAlpha = .18 + a * .70
                    ctx.fillStyle = n % 4 === 0 ? "#e0b88b" : n % 3 === 0 ? "#a06040" : "#6b3224"
                    if (d === 0) ctx.fillRect(u, 1 + j, size, .8)
                    if (d === 1) ctx.fillRect(u, height - 3 - j, size, .8)
                    if (d === 2) ctx.fillRect(1 + j, u, .8, size)
                    if (d === 3) ctx.fillRect(width - 3 - j, u, .8, size)
                }
            }
        }
    }
}
