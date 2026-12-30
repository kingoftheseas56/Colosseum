pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Controls.Basic
import QtQuick.Dialogs as Dialogs
import QtQuick.Window
import Colosseum.Player
import "PlayerFocusContainment.js" as FocusContainment

// Loaded only while Scene details is open on a desktop mpv page.
FocusScope {
    id: panel
    objectName: "theatreSceneDetails"
    property bool glass: true
    property bool vinylAvailable: false
    property string albumQuery: ""
    property bool compact: false
    readonly property var faces: coordinator.visual.matches || []
    readonly property var cast: faces.length ? faces : coordinator.knowledge.cast || []
    readonly property var song: coordinator.music.track?.title ? coordinator.music.track
                                                             : coordinator.knowledge.track || ({})
    readonly property bool comparing: coordinator.music.status === "loading"
    readonly property bool retryMatch: ["empty", "unavailable", "error"].includes(coordinator.music.status)
    readonly property var notes: coordinator.knowledge.facts || []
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
    readonly property var album: coordinator.album || ({})
    readonly property bool confirmedAlbum: !!(album.title && album.artist && album.query)
    property bool albumRequested: false
    readonly property bool anime: !!coordinator.anime
    readonly property bool scanning: coordinator.visual.status === "loading" || !!person.loading || !!album.loading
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
    readonly property bool library: vinylAvailable && !!albumQuery
    readonly property bool header: hasCast || notes.length > 0 || canScan || segments.length > 0
    onPeopleChanged: first = 0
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
    signal matchLibrary(string query)
    implicitHeight: scroll.y + rows.implicitHeight + 10

    function begin(mpv, mediaId, meta, stream, title) {
        panel.titleId = mediaId
        albumRequested = false
        setCatalogue(meta)
        panel.albumQuery = title || meta?.name || ""
        coordinator.begin(mpv, mediaId, meta || ({}), stream,
                          typeof VinylLocalSource === "undefined" ? null : VinylLocalSource, panel.profileScope)
        closeButton.forceActiveFocus(Qt.PopupFocusReason)
    }
    function updateMetadata(meta) {
        setCatalogue(meta)
        coordinator.updateMetadata(meta || ({}))
    }
    function compareAlbum(query) { coordinator.identifyMusic(query) }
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
    Dialogs.FileDialog {
        id: chooseFiles
        title: qsTr("Choose music")
        fileMode: Dialogs.FileDialog.OpenFiles
        nameFilters: [qsTr("Audio files (*.mp3 *.flac *.m4a *.wav *.ogg *.opus *.aac *.aiff *.aif *.wma *.ape *.alac *.m4b)")]
        onAccepted: coordinator.compareFiles(selectedFiles)
    }
    Rectangle {
        anchors.fill: parent
        radius: 18
        color: panel.glass ? "#97081019" : "#f0191d24"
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
        width: label ? caption.implicitWidth + (glyph ? 32 : 8) : 34
        height: 36
        focusRadius: 10
        opacity: enabled ? 1 : 0.4
        onTriggered: activated()
        accessibleName: label
        Rectangle {
            anchors.fill: parent
            radius: control.focusRadius
            color: control.hovered ? "#18ffffff" : "transparent"
        }
        Row {
            anchors.centerIn: parent
            spacing: 5
            PlayerIcon {
                width: 18; height: 18
                anchors.verticalCenter: parent.verticalCenter
                visible: !!control.glyph
                kind: control.glyph || "scene"
                iconSize: 17
                ink: control.selected ? theme.gold : theme.ink
            }
            Copy {
                id: caption
                visible: !!text
                text: control.label
                font.pixelSize: control.glyph ? 13 : 15
                font.weight: Font.DemiBold
                color: control.selected || control.hovered ? theme.ink : theme.inkDim
            }
        }
        Rectangle {
            visible: control.selected && !control.glyph
            width: 22; height: 2; radius: 1
            x: 4; y: parent.height - 2
            color: theme.gold
        }
    }

    Row {
        id: tabs
        x: 14; y: 8
        spacing: panel.width < 355 ? 4 : 10
        visible: panel.header
        Action {
            objectName: "scenePeopleTab"
            visible: panel.hasCast
            label: panel.showPerson ? qsTr("Cast") : panel.anime ? qsTr("Characters")
                 : panel.faces.length ? qsTr("Likely on screen") : panel.cast.length ? qsTr("On screen") : qsTr("Cast")
            glyph: panel.showPerson ? "chevronLeft" : ""
            selected: !panel.showNotes && !panel.showTimeline
            onActivated: panel.selectView("cast")
        }
        Action {
            objectName: "sceneFactsTab"
            visible: panel.notes.length > 0
            label: panel.notes.some(note => note.scope === "scene") ? qsTr("Trivia") : qsTr("Details")
            selected: panel.showNotes
            onActivated: panel.selectView("facts")
        }
        Action {
            objectName: "sceneTimelineTab"
            visible: panel.segments.length > 0
            glyph: panel.hasCast || panel.notes.length ? "episodes" : ""
            label: glyph ? "" : qsTr("Chapters")
            accessibleName: qsTr("Chapters")
            selected: panel.showTimeline
            onActivated: panel.selectView("timeline")
        }
    }
    Row {
        id: tools
        anchors.right: closeButton.left
        y: 8
        Action {
            objectName: "sceneMatchCast"
            visible: panel.canScan && !panel.cast.length && !panel.credits.length
            glyph: "search"
            label: !panel.hasCast && panel.width > 320 ? accessibleName : ""
            accessibleName: panel.anime ? qsTr("Characters") : qsTr("Identify cast")
            enabled: !panel.scanning
            onActivated: {
                panel.selectView("cast")
                coordinator.identifyCast()
            }
        }
        Action {
            objectName: "scenePrevious"
            visible: strip.visible && panel.people.length > panel.pageSize
            enabled: panel.first > 0
            glyph: "chevronLeft"
            accessibleName: qsTr("Previous cast")
            onActivated: panel.first = Math.max(0, panel.first - panel.pageSize)
        }
        Action {
            objectName: "sceneNext"
            visible: strip.visible && panel.people.length > panel.pageSize
            enabled: panel.first + panel.pageSize < panel.people.length
            glyph: "chevronRight"
            accessibleName: qsTr("Next cast")
            onActivated: panel.first += panel.pageSize
        }
    }
    Action {
        id: closeButton
        objectName: "closeSceneDetails"
        x: panel.width - width - 9; y: 8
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
        y: panel.header ? 54 : 8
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
                        height: single ? 76 : panel.compact ? 108 : 142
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
                                anchors.fill: parent
                                source: panel.portrait(credit.modelData)
                                sourceSize: Qt.size(248, 320)
                                asynchronous: true
                                fillMode: Image.PreserveAspectCrop
                                verticalAlignment: Image.AlignTop
                            }
                            Copy {
                                visible: photo.status !== Image.Ready
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: ((credit.single ? parent.height : parent.height - 43) - height) / 2
                                font.family: theme.display
                                font.pixelSize: credit.single ? 26 : 30
                                color: "#c5ffffff"
                                text: String(credit.modelData.name || "").trim().split(/\s+/)
                                    .filter((s,i,a) => !i || i === a.length - 1).map(s => s.charAt(0)).join("")
                            }
                            Rectangle {
                                anchors.fill: parent
                                visible: !credit.single && photo.status === Image.Ready
                                gradient: Gradient {
                                    GradientStop { position: 0.23; color: "transparent" }
                                    GradientStop { position: 0.74; color: "#a603080f" }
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
                                font.pixelSize: credit.single ? 18 : 13
                                font.weight: Font.DemiBold
                                text: credit.modelData.name || ""
                            }
                            Copy {
                                visible: !!text
                                width: parent.width
                                font.pixelSize: credit.single ? 14 : 11
                                maximumLineCount: 2
                                wrapMode: Text.Wrap
                                color: theme.inkDim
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
                    glyph: "scene"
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
                        height: 38
                        accessibleName: marker.modelData.title + " " + stamp.text
                        onTriggered: panel.seekRequested(marker.modelData.startMs / 1000)
                        Rectangle {
                            anchors.fill: parent
                            radius: 9
                            color: marker.hovered ? "#1cffffff" : "transparent"
                        }
                        Copy {
                            x: 6
                            anchors.verticalCenter: parent.verticalCenter
                            text: marker.modelData.title
                            width: Math.max(0, stamp.x - 16)
                            font.weight: Font.DemiBold
                        }
                        Copy {
                            id: stamp
                            anchors.right: parent.right
                            anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            color: marker.interactionActive ? theme.gold : theme.inkDim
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
                        spacing: 3
                        readonly property bool scene: modelData.scope === "scene"
                        readonly property var parts: scene ? [modelData.text] : modelData.text.split(" · ")
                        Item {
                            width: parent.width
                            height: Math.max(key.height, value.height)
                            Copy {
                                id: key
                                visible: note.parts.length > 1
                                width: visible ? parent.width * 0.43 : 0
                                text: visible ? note.parts[0] : ""
                                color: theme.inkDim
                                wrapMode: Text.Wrap
                            }
                            Copy {
                                id: value
                                x: key.visible ? key.width + 8 : 0
                                width: parent.width - x
                                wrapMode: Text.Wrap
                                font.family: note.scene ? theme.display : theme.hud
                                font.pixelSize: note.scene ? 17 : 13
                                horizontalAlignment: key.visible ? Text.AlignRight : Text.AlignLeft
                                text: key.visible ? note.parts.slice(1).join(" · ") : note.modelData.text
                            }
                        }
                        Copy {
                            width: parent.width
                            visible: !!text && panel.notes[note.index + 1]?.source !== text
                            font.pixelSize: 11
                            text: note.modelData.source || ""
                            color: theme.inkDim
                        }
                    }
                }
            }

            Rectangle {
                width: rows.width
                visible: strip.visible || panel.showNotes || panel.showPerson || panel.showTimeline
                height: 1
                color: "#25ffffff"
            }
            Item {
                id: music
                width: rows.width - (panel.header ? 0 : 36)
                height: 46
                readonly property bool launch: panel.hasMusic && panel.vinylAvailable
                Action {
                    id: openTrack
                    objectName: "sceneOpenVinyl"
                    width: files.x - 4
                    height: parent.height
                    visible: music.launch
                    accessibleName: coordinator.music.track?.vinylId ? qsTr("Open in Vinyl") : qsTr("Find in Vinyl")
                    onActivated: panel.goToVinyl()
                }
                Action {
                    id: matchTrack
                    objectName: "sceneMatchMusic"
                    width: files.x - 4
                    height: parent.height
                    visible: !panel.hasMusic && panel.library
                    enabled: !panel.comparing
                    accessibleName: panel.retryMatch ? qsTr("Retry music identification in local library")
                                                     : qsTr("Identify music in local library")
                    onActivated: panel.matchLibrary(panel.albumQuery)
                }
                // A record turns during comparison and settles into the matched song.
                Rectangle {
                    id: record
                    x: 2
                    anchors.verticalCenter: parent.verticalCenter
                    width: 40; height: 40; radius: 20
                    border.color: "#30ffffff"
                    gradient: Gradient {
                        GradientStop { position: 0; color: "#11131a" }
                        GradientStop { position: 0.32; color: "#434954" }
                        GradientStop { position: 0.55; color: "#090c12" }
                        GradientStop { position: 1; color: "#222730" }
                    }
                    Repeater {
                        model: 4
                        Rectangle {
                            required property int index
                            anchors.centerIn: parent
                            width: 21 + index * 5; height: width; radius: width / 2
                            color: "transparent"; border.color: "#21ffffff"
                        }
                    }
                    Rectangle {
                        anchors.centerIn: parent
                        width: 16; height: 16; radius: 8
                        color: panel.hasMusic || panel.comparing ? theme.gold : theme.inkDim
                        Rectangle { anchors.centerIn: parent; width: 4; height: 4; radius: 2; color: "#12151a" }
                    }
                    RotationAnimation on rotation {
                        running: panel.comparing
                        loops: Animation.Infinite
                        from: 0; to: 360; duration: 850
                    }
                }
                Column {
                    x: 54; width: Math.max(0, files.x - x - 32)
                    anchors.verticalCenter: parent.verticalCenter
                    Copy {
                        objectName: "sceneTrack"
                        width: parent.width
                        font.weight: Font.DemiBold
                        font.pixelSize: 15
                        text: panel.song.title || (panel.library ? qsTr("Identify music") : qsTr("Music"))
                    }
                    Copy {
                        width: parent.width
                        visible: !!text
                        font.pixelSize: 12
                        color: theme.inkDim
                        text: matchTrack.visible ? qsTr("Local library")
                                                 : [panel.song.artist, panel.musicSource].filter(Boolean).join("  ·  ")
                    }
                }
                PlayerIcon {
                    anchors.right: files.left
                    anchors.verticalCenter: parent.verticalCenter
                    width: 34; height: 34
                    visible: music.launch || matchTrack.visible
                    kind: music.launch ? "chevronRight" : panel.retryMatch ? "retry" : "audioLines"
                    ink: openTrack.hovered || matchTrack.hovered ? theme.gold : theme.ink
                }
                Action {
                    id: files
                    objectName: "sceneChooseMusic"
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    enabled: !panel.comparing
                    glyph: "folder"
                    accessibleName: qsTr("Choose music")
                    onActivated: chooseFiles.open()
                }
            }
            Action {
                id: soundtrack
                objectName: "sceneSoundtrack"
                width: rows.width
                height: panel.album.title ? 50 : 34
                visible: panel.vinylAvailable && String(coordinator.catalogueId).startsWith("tt")
                enabled: !panel.album.loading
                accessibleName: panel.confirmedAlbum ? qsTr("Find soundtrack album in Vinyl") : qsTr("Find soundtrack album")
                onActivated: {
                    if (panel.confirmedAlbum) {
                        panel.openVinyl({query: panel.album.query})
                    } else {
                        panel.albumRequested = true
                        coordinator.discoverAlbum()
                    }
                }
                PlayerIcon {
                    width: 36; height: 34
                    anchors.verticalCenter: parent.verticalCenter
                    x: 4
                    kind: "audioLines"
                    ink: soundtrack.hovered ? theme.gold : theme.inkDim
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    x: 54
                    width: Math.max(0, parent.width - x - 34)
                    Copy {
                        width: parent.width
                        color: panel.album.title ? theme.ink : theme.inkDim
                        text: panel.album.title || qsTr("Soundtrack album")
                        font.weight: Font.DemiBold
                    }
                    Copy {
                        visible: !!panel.album.title
                        width: parent.width
                        font.pixelSize: 11
                        color: theme.inkDim
                        text: [qsTr("Soundtrack"), panel.album.artist, panel.album.source].filter(Boolean).join("  ·  ")
                    }
                }
                PlayerIcon {
                    width: 34; height: 34
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.right: parent.right
                    kind: panel.confirmedAlbum ? "chevronRight" : panel.albumRequested && !panel.album.loading ? "retry" : "search"
                    ink: theme.inkDim
                }
            }
        }
    }
}
