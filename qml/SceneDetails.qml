pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Controls.Basic
import QtQuick.Window
import Colosseum.Player
import "PlayerFocusContainment.js" as FocusContainment

// Loaded only while Scene details is open on a desktop mpv page.
FocusScope {
    id: panel
    objectName: "theatreSceneDetails"
    property bool glass: true
    property bool vinylAvailable: false
    property var playback: null
    property bool compact: false
    readonly property var faces: coordinator.visual.matches || []
    readonly property var cast: faces.length ? faces : coordinator.knowledge.cast || []
    readonly property var song: coordinator.music.track?.title ? coordinator.music.track
                                                             : coordinator.knowledge.track || ({})
    property string sourceDetails: ""
    readonly property var notes: {
        const facts = coordinator.knowledge.facts || []
        return sourceDetails ? [{text: qsTr("Now playing") + " · " + sourceDetails}].concat(facts) : facts
    }
    // Only timed credits and frame matches can claim a place in this scene.
    property string titleId
    property var catalogue: []
    readonly property var credits: coordinator.credits || []
    // The coordinator also emits changed for music and notes. Keep the current
    // page and its portrait delegates alive when the names haven't changed.
    readonly property var localCast: coordinator.knowledge.localCast || []
    readonly property string castKey: JSON.stringify(cast.length ? cast : credits.length ? credits
                                                      : localCast.length ? localCast : catalogue)
    readonly property var people: JSON.parse(castKey)
    readonly property bool portraits: faces.length > 0 || (!cast.length && credits.length > 0)
    readonly property var person: coordinator.person || ({})
    readonly property bool anime: !!coordinator.anime
    readonly property bool scanning: coordinator.visual.status === "loading" || !!person.loading
    readonly property bool canScan: !!coordinator.catalogueId && !String(coordinator.catalogueId).startsWith("tmdb:tv:")
    readonly property var segments: coordinator.knowledge.segments || []
    readonly property bool showTimeline: segments.length > 0 && (timelineSelected || (!hasCast && !notes.length))
    readonly property bool showPerson: !!person.name && !showTimeline && !showNotes
    property bool timelineSelected: false
    property var selectedPerson: ({})
    readonly property string profileScope: typeof ProfileRuntime === "undefined" ? "" : ProfileRuntime.activeProfileId || ""
    onProfileScopeChanged: if (titleId) panel.dismiss()
    readonly property bool hasCast: people.length > 0
    readonly property bool showNotes: !showTimeline && notes.length > 0 && (detailsSelected || !hasCast)
    property bool detailsSelected: false
    property int first: 0
    readonly property int pageSize: width < 340 ? 2 : 3
    readonly property string castSource: portraits ? coordinator.provider : cast[0]?.source || ""
    readonly property string musicSource: {
        const source = song.source
        if (!source || source === "local") return ""
        if (showNotes ? notes.some(n => n.source === source) : castSource === source) return ""
        return source
    }
    readonly property bool hasMusic: !!song.title
    onPeopleChanged: if (first >= people.length) first = 0
    onWidthChanged: first = 0
    onShowNotesChanged: scroll.contentY = 0
    onShowTimelineChanged: scroll.contentY = 0
    onShowPersonChanged: scroll.contentY = 0
    onNotesChanged: if (!notes.length) detailsSelected = false
    function setCatalogue(meta) {
        const episode = titleId.match(/^((?:mal|anilist|kitsu):\d+):\d+$/) || titleId.match(/^(.+):\d+:\d+$/)
        const valid = meta?.id && meta.id === (episode ? episode[1] : titleId)
                      && (!episode || meta.type === "series")
        catalogue = valid && Array.isArray(meta.cast) ? meta.cast
            .map(p => typeof p === "string" ? {name: p} : p).filter(p => !!p?.name) : []
    }
    function portrait(person) {
        // Never fetch artwork specified by a local cue sheet.
        const src = portraits ? person.portrait || "" : ""
        return /^https:\/\/(image\.tmdb\.org|static\d*\.tvmaze\.com|s4\.anilist\.co)\//i.test(src) ? src : ""
    }
    function selectView(view) {
        coordinator.showPerson("")
        timelineSelected = view === "timeline"
        detailsSelected = view === "facts"
    }
    function timeLabel(ms) {
        const s = Math.floor(ms / 1000)
        const minutes = Math.floor(s / 60)
        const seconds = String(s % 60).padStart(2, "0")
        return minutes < 60 ? minutes + ":" + seconds
                            : Math.floor(minutes / 60) + ":" + String(minutes % 60).padStart(2, "0") + ":" + seconds
    }
    signal seekRequested(real seconds)
    signal dismiss()
    signal openVinyl(var target)
    implicitHeight: scroll.y + rows.implicitHeight + 10

    function begin(mpv, mediaId, meta, stream) {
        panel.titleId = mediaId
        playback = mpv
        setCatalogue(meta)
        coordinator.begin(mpv, mediaId, meta || ({}), stream,
                          typeof VinylLocalSource === "undefined" ? null : VinylLocalSource, panel.profileScope)
        panel.forceActiveFocus(Qt.PopupFocusReason)
    }
    function updateMetadata(meta) {
        setCatalogue(meta)
        coordinator.updateMetadata(meta || ({}))
    }
    function goToVinyl() {
        // Own a plain record before dismissing the loader and its native coordinator.
        const target = JSON.parse(JSON.stringify(coordinator.vinylTarget()))
        if (!panel.vinylAvailable || !(target.record || target.query)) return
        panel.openVinyl(target)
    }

    Keys.onEscapePressed: panel.showPerson ? panel.selectView("cast") : panel.dismiss()
    Keys.onTabPressed: event => event.accepted = FocusContainment.move(panel.Window.window, panel, true)
    Keys.onBacktabPressed: event => event.accepted = FocusContainment.move(panel.Window.window, panel, false)
    Connections {
        target: panel.Window.window
        function onActiveFocusItemChanged() {
            const focused = panel.Window.window?.activeFocusItem
            if (!focused || !FocusContainment.isWithin(focused, rows)) return
            const y = focused.mapToItem(rows, 0, 0).y
            scroll.contentY = Math.max(0, Math.min(y, Math.max(scroll.contentY, y + focused.height - scroll.height)))
        }
    }

    Theme { id: theme }
    SceneCoordinator {
        id: coordinator
        objectName: "theatreSceneCoordinator"
        onEnded: panel.dismiss()
    }
    Rectangle {
        anchors.fill: parent
        radius: 18
        // The player already draws the same film-sampling pane as its HUD.
        color: panel.glass ? "transparent" : "#fa111923"
        border.width: panel.glass ? 0 : 1
        border.color: "#12ffffff"
        MouseArea { anchors.fill: parent; hoverEnabled: true }
    }


    component Copy: Text {
        textFormat: Text.PlainText
        font.family: theme.hud
        font.pixelSize: 13
        color: theme.ink
        elide: Text.ElideRight
    }
    component Action: KeyboardAction {
        id: control
        property string glyph: ""
        property string label: ""
        property bool selected: false
        signal activated()
        property string tabIcon: ""
        readonly property bool tab: !!tabIcon
        width: tab ? Math.min((panel.width - 64) / 3, caption.implicitWidth + 43) : 32
        focusOnPointer: false
        height: 32
        focusRadius: 10
        opacity: enabled ? 1 : 0.4
        onTriggered: activated()
        accessibleName: label
        Rectangle {
            anchors.fill: parent
            radius: control.focusRadius
            color: control.selected ? "#30f0c44a" : control.hovered ? "#18ffffff" : "transparent"
        }
        Row {
            anchors.centerIn: parent
            spacing: 6
            TabLineIcon {
                visible: control.tab
                width: 16; height: 16
                anchors.verticalCenter: parent.verticalCenter
                source: control.tab ? Qt.resolvedUrl("../assets/icons/" + control.tabIcon + ".svg") : ""
                ink: control.selected ? theme.gold : control.hovered ? theme.ink : theme.inkDim
            }
            PlayerIcon {
                width: 19; height: 19
                anchors.verticalCenter: parent.verticalCenter
                visible: !!control.glyph
                kind: control.glyph || "scene"
                iconSize: 17
                ink: control.hovered ? theme.gold : theme.inkDim
            }
            Copy {
                id: caption
                visible: control.tab && control.width >= implicitWidth + 31
                text: control.label
                font.pixelSize: 13
                font.weight: Font.DemiBold
                color: control.selected ? theme.gold : control.hovered ? theme.ink : theme.inkDim
            }
        }
    }

    Row {
        id: tabs
        x: 12; y: 11
        spacing: 3
        Action {
            objectName: "scenePeopleTab"
            visible: panel.hasCast || panel.scanning || (!panel.notes.length && !panel.segments.length)
            tabIcon: panel.showPerson ? "lucide/chevron-left" : "watch-party"
            label: panel.anime ? qsTr("Characters") : qsTr("Cast")
            selected: !panel.showNotes && !panel.showTimeline
            onActivated: panel.selectView("cast")
        }
        Action {
            objectName: "sceneFactsTab"
            visible: panel.notes.length > 0
            tabIcon: "lucide/info"
            label: panel.notes.some(note => note.scope === "scene") ? qsTr("Trivia") : qsTr("Details")
            selected: panel.showNotes
            onActivated: panel.selectView("facts")
        }
        Action {
            objectName: "sceneTimelineTab"
            visible: panel.segments.length > 0
            tabIcon: "lucide/list-video"
            label: qsTr("Chapters")
            selected: panel.showTimeline
            onActivated: panel.selectView("timeline")
        }
    }
    Action {
        id: closeButton
        objectName: "closeSceneDetails"
        x: panel.width - width - 9; y: 11
        z: 2
        glyph: "cancel"
        accessibleName: qsTr("Close scene details")
        onActivated: panel.dismiss()
    }
    Rectangle {
        x: 18; y: 47
        width: Math.max(0, panel.width - 36); height: 2
        visible: panel.scanning
        clip: true
        color: "#18ffffff"
        Rectangle {
            width: parent.width / 4; height: 2
            color: theme.gold
            NumberAnimation on x {
                running: panel.scanning
                from: -80; to: panel.width
                loops: Animation.Infinite; duration: 1150
            }
        }
    }

    Flickable {
        id: scroll
        y: 55
        width: panel.width
        height: Math.max(0, panel.height - y - 10)
        contentWidth: width
        contentHeight: rows.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        ScrollBar.vertical: HouseScrollBar { flick: scroll; glassStyle: true; showTrack: false }
        Column {
            id: rows
            x: 16
            width: Math.max(0, scroll.width - 32)
            spacing: 8

            Item {
                width: rows.width
                height: 30
                visible: !panel.showNotes && !panel.showTimeline && !panel.showPerson
                         && (panel.cast.length > 0 || tools.width > 0 || !panel.hasCast)
                Copy {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(0, tools.x - 4)
                    text: panel.faces.length ? qsTr("Likely on screen") : panel.cast.length ? qsTr("On screen")
                        : panel.people.length > panel.pageSize ? qsTr("%1 of %2")
                            .arg(Math.floor(panel.first / panel.pageSize) + 1).arg(Math.ceil(panel.people.length / panel.pageSize))
                        : panel.hasCast ? qsTr("Featured")
                                        : qsTr("Scene details")
                    font.family: panel.cast.length ? theme.display : theme.hud
                    font.pixelSize: panel.cast.length ? 20 : 13
                    font.weight: Font.DemiBold
                }
                Row {
                    id: tools
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    Action {
                        objectName: "sceneMatchCast"
                        visible: panel.canScan && !panel.cast.length && !panel.credits[0]?.displayOnly
                                 && !(panel.anime && panel.hasCast)
                        glyph: "Focus"
                        accessibleName: panel.anime ? qsTr("Characters") : qsTr("Identify cast")
                        enabled: !panel.scanning
                        onActivated: coordinator.identifyCast()
                    }
                    Action {
                        objectName: "scenePrevious"
                        visible: panel.people.length > panel.pageSize
                        enabled: panel.first > 0
                        glyph: "chevronLeft"
                        accessibleName: qsTr("Previous cast")
                        onActivated: panel.first = Math.max(0, panel.first - panel.pageSize)
                    }
                    Action {
                        objectName: "sceneNext"
                        visible: panel.people.length > panel.pageSize
                        enabled: panel.first + panel.pageSize < panel.people.length
                        glyph: "chevronRight"
                        accessibleName: qsTr("Next cast")
                        onActivated: panel.first += panel.pageSize
                    }
                }
            }
            Row {
                id: strip
                width: rows.width
                visible: panel.hasCast && !panel.showNotes && !panel.showTimeline && !panel.showPerson
                spacing: 7
                Repeater {
                    model: panel.people.slice(panel.first, panel.first + panel.pageSize)
                    delegate: Item {
                        id: credit
                        required property var modelData
                        readonly property bool single: listing.count === 1
                        readonly property string role: modelData.character || modelData.role || ""
                        width: single ? strip.width : (strip.width + strip.spacing) / Math.max(1, listing.count) - strip.spacing
                        height: single ? 82 : panel.compact ? 112 : 160
                        KeyboardAction {
                            id: profileAction
                            objectName: "sceneProfile_" + (credit.modelData.id || "")
                            anchors.fill: parent
                            z: 2
                            visible: panel.portraits && (!!credit.modelData.id || panel.anime)
                            accessibleName: credit.modelData.name || ""
                            onTriggered: {
                                panel.selectedPerson = credit.modelData
                                if (panel.anime) Qt.openUrlExternally(credit.modelData.sourceUrl)
                                else coordinator.showPerson(credit.modelData.id)
                            }
                            Rectangle {
                                anchors.fill: parent; radius: 10
                                color: "transparent"
                                border.color: profileAction.hovered ? theme.gold : "transparent"
                            }
                        }
                        Rectangle {
                            id: cutout
                            width: credit.single ? 65 : credit.width
                            height: parent.height
                            color: "#16ffffff"
                            radius: 10
                            layer.enabled: photo.status === Image.Ready
                            layer.effect: MultiEffect {
                                maskEnabled: true
                                maskSource: mask
                            }
                            Image {
                                id: photo
                                objectName: "scenePortrait_" + (credit.modelData.id || "")
                                anchors.fill: parent
                                source: panel.portrait(credit.modelData)
                                sourceSize: Qt.size(248, 320)
                                asynchronous: true
                                fillMode: Image.PreserveAspectCrop
                                verticalAlignment: Image.AlignTop
                            }
                            TabLineIcon {
                                visible: photo.status !== Image.Ready
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: ((credit.single ? parent.height : parent.height - 43) - height) / 2
                                width: 30; height: 30
                                source: Qt.resolvedUrl("../assets/icons/tabs/artists.svg")
                                ink: "#7795aec6"
                            }
                            Rectangle {
                                anchors.fill: parent
                                visible: !credit.single && photo.status === Image.Ready
                                gradient: Gradient {
                                    GradientStop { position: 0.23; color: "transparent" }
                                    GradientStop { position: 0.74; color: "#c103080f" }
                                    GradientStop { position: 1; color: "#f003080f" }
                                }
                            }
                        }
                        Rectangle {
                            id: mask
                            visible: false
                            width: cutout.width; height: cutout.height
                            radius: cutout.radius
                            layer.enabled: true
                        }
                        Column {
                            x: credit.single ? 80 : 9
                            width: credit.width - x - 6
                            y: credit.single ? (credit.height - height) / 2 : credit.height - height - 9
                            spacing: 1
                            Copy {
                                width: parent.width
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                font.pixelSize: credit.single ? 18 : 14
                                font.weight: Font.DemiBold
                                text: credit.modelData.name || ""
                            }
                            Copy {
                                visible: !!text
                                width: parent.width
                                font.pixelSize: credit.single ? 14 : 11
                                maximumLineCount: 2
                                wrapMode: Text.Wrap
                                color: "#f5d985"
                                text: credit.role
                            }
                        }
                    }
                    id: listing
                }
            }
            Row {
                visible: strip.visible && !!panel.castSource
                width: rows.width
                spacing: 8
                KeyboardAction {
                    id: byline
                    width: Math.min(sourceLabel.implicitWidth + 4, parent.width)
                    height: 20
                    enabled: panel.portraits
                    accessibleName: sourceLabel.text
                    onTriggered: Qt.openUrlExternally(coordinator.providerUrl)
                    Copy {
                        id: sourceLabel
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width
                        text: panel.castSource
                        font.pixelSize: 11
                        font.underline: byline.enabled && byline.hovered
                        color: theme.inkDim
                    }
                }
                Copy {
                    width: Math.max(0, rows.width - byline.width - 8)
                    visible: panel.portraits && coordinator.provider === "TMDB"
                    text: qsTr("This product uses the TMDB API but is not endorsed or certified by TMDB.")
                    font.pixelSize: 10
                    color: theme.inkDim
                    wrapMode: Text.Wrap
                }
            }

            Column {
                width: rows.width
                visible: panel.showPerson
                spacing: 8
                Row {
                    width: parent.width
                    spacing: 14
                    Image {
                        width: 68; height: 86
                        asynchronous: true
                        source: panel.showPerson ? panel.portrait(panel.selectedPerson) : ""
                        sourceSize: Qt.size(136, 172)
                        fillMode: Image.PreserveAspectCrop
                        verticalAlignment: Image.AlignTop
                        visible: status === Image.Ready
                    }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 3
                        width: Math.max(0, rows.width - 82)
                        Copy {
                            width: parent.width
                            font.pixelSize: 19
                            font.weight: Font.DemiBold
                            text: panel.person.name || ""
                        }
                        Copy {
                            width: parent.width
                            visible: !!text
                            text: panel.selectedPerson.character || ""
                            color: theme.inkDim
                        }
                        Copy {
                            width: parent.width
                            visible: panel.person.ageAtRelease !== undefined
                            text: visible ? qsTr("Age at release  ·  %1").arg(panel.person.ageAtRelease) : ""
                            color: theme.inkDim
                        }
                    }
                }
                Copy {
                    width: parent.width
                    visible: !!text
                    text: panel.person.biography || ""
                    maximumLineCount: panel.compact ? 3 : 5
                    wrapMode: Text.Wrap
                }
                Copy {
                    width: parent.width
                    visible: !!text
                    text: (panel.person.works || []).slice(0, 5).join("   ·   ")
                    color: theme.inkDim
                    wrapMode: Text.Wrap
                    maximumLineCount: 3
                }
                Action {
                    visible: !!panel.person.sourceUrl
                    tabIcon: "lucide/info"
                    label: panel.person.source || ""
                    onActivated: Qt.openUrlExternally(panel.person.sourceUrl)
                }
            }
            Column {
                width: rows.width
                visible: panel.showTimeline
                Repeater {
                    model: panel.showTimeline ? panel.segments : []
                    delegate: KeyboardAction {
                        id: marker
                        objectName: "sceneMarker_" + marker.modelData.startMs
                        required property var modelData
                        width: rows.width
                        readonly property real now: (panel.playback?.position || 0) * 1000
                        readonly property bool current: now >= modelData.startMs && now < modelData.endMs
                        height: 42
                        focusOnPointer: false
                        accessibleName: marker.modelData.title + " " + stamp.text
                        onTriggered: panel.seekRequested(marker.modelData.startMs / 1000)
                        Rectangle {
                            anchors.fill: parent
                            radius: 9
                            color: marker.current ? "#20f0c44a" : marker.hovered ? "#1cffffff" : "transparent"
                        }
                        PlayerIcon {
                            x: 7
                            anchors.verticalCenter: parent.verticalCenter
                            width: 22; height: 22
                            iconSize: 15
                            kind: marker.current ? "audioLines" : "play"
                            ink: marker.current ? theme.gold : theme.inkDim
                        }
                        Copy {
                            x: 38
                            anchors.verticalCenter: parent.verticalCenter
                            text: marker.modelData.title
                            color: marker.current ? theme.gold : theme.ink
                            width: Math.max(0, stamp.x - x - 8)
                            font.weight: Font.DemiBold
                        }
                        Copy {
                            id: stamp
                            anchors.right: parent.right
                            anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            color: marker.current || marker.interactionActive ? theme.gold : theme.inkDim
                            text: panel.timeLabel(marker.modelData.startMs)
                        }
                    }
                }
            }
            Column {
                width: rows.width
                visible: panel.showNotes
                spacing: 8
                Repeater {
                    model: panel.showNotes ? panel.notes : []
                    delegate: Column {
                        id: note
                        required property var modelData
                        required property int index
                        width: rows.width
                        spacing: 5
                        readonly property string raw: modelData.text || ""
                        readonly property bool scene: modelData.scope === "scene"
                        readonly property var prefix: scene ? null : raw.match(/^((?:Episode )?(?:Directed|Written|directed|written) by) /)
                        readonly property int split: scene ? -1 : raw.indexOf(" · ")
                        readonly property string heading: prefix ? prefix[1] : split > 0 ? raw.slice(0, split) : ""
                        readonly property string value: prefix ? raw.slice(prefix[0].length) : split > 0 ? raw.slice(split + 3) : raw
                        readonly property bool award: /awards/i.test(heading)
                        readonly property bool lead: scene || /direct/i.test(heading)
                        readonly property string icon: award ? "star" : /writ/i.test(heading) ? "lucide/book-open"
                            : /direct/i.test(heading) ? "lucide/camera" : /runtime|release|date|debut/i.test(heading) ? "tracker-history"
                            : /country|location/i.test(heading) ? "lucide/languages" : scene ? "lucide/message-circle" : "tabs/movies"
                        Rectangle {
                            visible: note.index > 0
                            width: parent.width; height: 1
                            color: "#16ffffff"
                        }
                        Item {
                            width: parent.width
                            height: copyBlock.height + 4
                            TabLineIcon {
                                x: 3; y: 3
                                width: 18; height: 18
                                source: Qt.resolvedUrl("../assets/icons/" + note.icon + ".svg")
                                ink: note.award || note.lead ? theme.gold : "#aec9de"
                            }
                            Column {
                                id: copyBlock
                                x: 34; y: 2
                                width: parent.width - x
                                spacing: 3
                                Copy {
                                    visible: !!text
                                    text: note.heading.replace(/^Catalogue runtime$/, qsTr("Runtime")).toUpperCase()
                                    color: note.award || note.lead ? theme.gold : "#aec9de"
                                    font.pixelSize: 10
                                    font.letterSpacing: 1.25
                                    font.weight: Font.DemiBold
                                }
                                Copy {
                                    width: parent.width
                                    wrapMode: Text.Wrap
                                    font.family: note.lead ? theme.display : theme.hud
                                    font.pixelSize: note.lead ? 20 : 14
                                    font.weight: note.lead ? Font.DemiBold : Font.Medium
                                    text: /release|date|debut/i.test(note.heading) && /^\d{4}-\d{2}-\d{2}$/.test(note.value)
                                        ? Qt.formatDate(Date.fromLocaleDateString(Qt.locale("en_US"), note.value, "yyyy-MM-dd"), "d MMM yyyy")
                                        : note.value
                                }
                            }
                        }
                        Copy {
                            x: 34
                            width: parent.width - x
                            visible: !!text && panel.notes[note.index + 1]?.source !== text
                            font.pixelSize: 11
                            text: note.modelData.source || ""
                            color: theme.inkDim
                        }
                    }
                }
            }
            KeyboardAction {
                id: music
                objectName: "sceneOpenVinyl"
                visible: panel.hasMusic && !panel.showTimeline && !panel.showPerson
                enabled: panel.vinylAvailable
                focusOnPointer: false
                width: rows.width
                height: 54
                accessibleName: panel.song.title || ""
                onTriggered: panel.goToVinyl()
                Rectangle {
                    anchors.fill: parent
                    radius: 12
                    color: music.hovered ? "#24ffffff" : "#12ffffff"
                }
                TabLineIcon {
                    x: 12
                    anchors.verticalCenter: parent.verticalCenter
                    width: 22; height: 22
                    source: Qt.resolvedUrl("../assets/icons/music.svg")
                    ink: theme.gold
                }
                Column {
                    x: 46; width: Math.max(0, parent.width - x - 36)
                    anchors.verticalCenter: parent.verticalCenter
                    Copy {
                        objectName: "sceneTrack"
                        width: parent.width
                        font.weight: Font.DemiBold
                        font.pixelSize: 15
                        text: panel.song.title || ""
                    }
                    Copy {
                        width: parent.width
                        visible: !!text
                        font.pixelSize: 12
                        color: theme.inkDim
                        text: [panel.song.artist, panel.musicSource].filter(Boolean).join("  ·  ")
                    }
                }
                PlayerIcon {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: 34; height: 34
                    visible: music.enabled
                    kind: "chevronRight"
                    ink: music.hovered ? theme.gold : theme.ink
                }
            }
        }
    }
}
