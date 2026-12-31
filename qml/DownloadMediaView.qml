pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import "EpisodeBrowser.js" as Episodes
import "DownloadMedia.js" as Media
import "CatalogueVisualMetrics.js" as Metrics

Item {
    id: surface
    objectName: "mediaSurface"
    required property var owner
    required property Item wallpaper
    Theme { id: theme }
    readonly property bool phone: width < 700
    readonly property bool compactTransferRows: width < 432
    readonly property int touchTarget: 44
    readonly property int touchActionSpacing: 14
    readonly property int margin: phone ? 16 : theme.margin
    readonly property int gap: phone ? 14 : 22
    property string mode: "home"
    property string filter: ""
    property string key: ""
    property var selected: []
    property real savedY: 0
    property string returnMode: "home"
    property string landingMode: "home"
    property var library: []
    readonly property var transfers: Media.transfers(owner)
    readonly property var running: transfers.filter(g => !g.queued)
    readonly property var waiting: transfers.filter(g => g.queued)
    readonly property var current: (mode === "remove" ? library : transfers).find(g => g.key === key)
    readonly property var completed: detail ? Media.savedGroup(library,current) : null
    // Interleave individual saved and pending songs in the edition's original order.
    readonly property var albumRows: {
        if (!detail || current?.world !== "vinyl") return []
        const saved = (completed?.rows || []).map(row=>({row,settled:true}))
        const pending = mode === "transfer" ? current.rows.map(row=>({row,settled:false})) : []
        const rows = saved.concat(pending)
        return rows.some(item=>item.row.kind === "music") ? rows.sort((a,b)=>Media.compare(a.row,b.row)) : []
    }
    readonly property bool detail: mode === "transfer" || mode === "remove"
    readonly property bool wall: mode === "wall"
    readonly property var shown: library.filter(g => !filter || g.world === filter)
    readonly property int cols: Math.max(1,Math.floor((width - 2*margin + gap) / (Metrics.gallery.posterWidth + gap)))
    property var shell: Window.window
    function stripHeight(settled) {
        return compactTransferRows && !settled ? 112 : phone ? 88 : 102
    }
    function snapshot() {
        return Media.inventory(owner, typeof Reader2Bridge !== "undefined" ? Reader2Bridge : null,
                               typeof Progress !== "undefined" ? Progress : null,
                               typeof ImdbCatalog !== "undefined" ? ImdbCatalog : null)
    }
    property string inventoryStamp: ""
    function reload(onlyIfChanged = false) {
        const stamp = JSON.stringify([owner.laneSeries,owner.abDone,owner.vnDone])
        if (onlyIfChanged && stamp === inventoryStamp) return
        inventoryStamp = stamp
        const fresh = snapshot()
        if (JSON.stringify(fresh) !== JSON.stringify(library)) {
            library = fresh
            focusArt.restart()
        }
    }
    // Coalesce library notifications during continuous transfer progress.
    Timer { id: refresh; interval: 450; onTriggered: surface.reload(true) }
    Connections {
        target: surface.owner
        function onLaneSeriesChanged() { refresh.start() }
        function onAbDoneChanged() { refresh.start() }
        function onVnDoneChanged() { refresh.start() }
    }
    function initialize() {
        reload()
        if (mode === "home" && !transfers.length && library.length) {
            landingMode = "wall"
            mode = "wall"
            focusArt.restart()
        }
    }
    Component.onCompleted: Qt.callLater(initialize)
    function navigate(to, group) {
        if (to === "wall") reload()
        if (group) {
            returnMode = mode
            savedY = scroll.contentY
        }
        selected = []
        key = group?.key || ""
        // Create only the destination viewport, even when leaving a long scrolled list.
        scroll.contentY = 0
        mode = to
        owner.mutationMessage = ""
        focusArt.restart()
    }
    function back() {
        if (detail) {
            navigate(returnMode)
            Qt.callLater(function() { scroll.contentY = Math.min(savedY,Math.max(0,scroll.contentHeight-scroll.height)) })
        } else if (mode === "list" && transfers.length) navigate("home")
        else if (mode !== landingMode) navigate(landingMode)
        else return false
        return true
    }
    function follow(source) {
        if (visible && shell?.followPoster && source) shell.followPoster(source)
    }
    function launch(r) {
        if (!r || r.missing) return
        if (r.recordingKey || r.itemKind === "audiobook") owner.listenAudiobookRequested(r)
        else if (r.world === "vinyl") {
            if (r.kind === "music") owner.openVinylTrackRequested(r)
            else owner.openVinylAlbumRequested(r)
        } else if (r.world === "theatre" && r.itemKind === "episode") {
            const group = library.find(g => g.key === Media.titleKey(r))
            const context = group && Episodes.queueContextFromMeta(group.rows, r.id, group.title, group.cover, "")
            owner.openRequested(context ? Object.assign({}, r, { playbackContext: context }) : r)
        } else owner.openRequested(r)
    }
    function details(g) {
        if (g.world === "vinyl" && g.rows[0].kind === "music")
            owner.openVinylTrackRequested(Object.assign({},g.rows[0],{showAlbum:true}))
        else if (g.world === "vinyl") launch(g.rows[0])
        else owner.detailRequested(g,g.rows[0])
    }
    function resume(g) {
        if (g.world === "vinyl" || g.rows.length === 1) { launch(g.rows[0]); return }
        if (g.world === "biblio") {
            const saved = g.rows.filter(r => r.preferred)
            if (saved.length === 1) launch(saved[0])
            else details(g)
            return
        }
        const progress = typeof Progress !== "undefined" ? Progress : null
        const last = progress ? progress.get(g.kind,g.id) : null
        const ref = last?.resume || {}
        const match = g.rows.find(r => r.id === ref.chapterId || r.id === ref.volumeId)
        if (match) { launch(match); return }
        if (g.world === "theatre" && progress) {
            const history = g.rows.map(r=>({row:r, p:progress.get("video",r.id)}))
            const partial = history.filter(x=>x.p && !x.p.watched && x.p.resume?.position > 0)
            partial.sort((a,b)=>(b.p.updatedAt||0)-(a.p.updatedAt||0))
            launch(partial[0]?.row || history.find(x=>!x.p?.watched)?.row || g.rows[0])
        } else launch(g.rows[0])
    }
    function changeSelection(r) {
        const k = Media.identity(r)
        selected = selected.includes(k) ? selected.filter(s => s !== k) : selected.concat([k])
    }
    function removeCopies(all) {
        const group = current
        if (!group) return
        const targets = group.rows.filter(r => all || selected.includes(Media.identity(r)))
        if (!targets.length) return
        const scope = owner.musicProfileScope
        const bytes = targets.reduce((total,r)=>total+Number(r.bytes||0),0)
        owner.confirmAction(qsTr("Delete from device?"), group.title + " · " + targets.length
                            + (bytes ? " · " + owner.fmtBytes(bytes) : ""), qsTr("Delete"), function() {
            owner.refresh()
            const fresh = surface.snapshot().find(g => g.key === group.key)
            let failed = 0
            let reason = ""
            for (const target of targets) {
                const r = fresh?.rows.find(row => Media.identity(row) === Media.identity(target))
                if (!r || scope !== owner.musicProfileScope) {
                    failed++
                    reason = qsTr("Downloads changed. Review your selection and try again.")
                    continue
                }
                let result
                if (r.recordingKey || r.itemKind === "audiobook") result = owner.audiobooksApi.deleteAudiobook(r.id,r.dir,r.addedAt)
                else if (r.world === "vinyl") result = r.kind === "music"
                    ? owner.vinylMusicApi.removeMusic(r.id,scope)
                    : owner.vinylApi.deleteAlbum(r.id,r.profileScope,r.path,r.addedAt)
                else result = owner.downloadsApi.remove(r.world,r.id)
                if (!result || result.success !== true) {
                    failed++
                    reason = result?.message || qsTr("This copy couldn’t be removed. Check storage.")
                }
            }
            owner.refresh()
            surface.reload()
            surface.selected = []
            if (!surface.current) surface.back()
            owner.mutationMessage = failed > 1 ? qsTr("%1 copies couldn’t be removed.").arg(failed) : reason
        })
    }
    function promote(rows) {
        const keys = Array.from(new Set(rows.filter(r=>r.state === "queued" && r.transferKey).map(r=>r.transferKey)))
        let failed = false
        // Each operation moves a ticket to the front. Reverse to retain episode order.
        for (const k of keys.reverse()) if (!owner.downloadsApi.prioritizeTransfer(k)) failed = true
        owner.refresh()
        owner.mutationMessage = failed ? qsTr("Queue changed. Check the remaining downloads.") : ""
    }
    function cancel(rows,title) {
        const targets = rows.filter(r => r.canCancel === true)
        if (!targets.length) return
        const world = targets[0].world
        if (world !== "vinyl" && world !== "audio") {
            owner.requestCancellation(world,targets,title)
            return
        }
        const scope = owner.musicProfileScope
        const identity = r => JSON.stringify([r.id, r.kind, r.profileScope, r.jobToken, Media.titleKey(r)])
        const expected = new Set(targets.map(identity))
        owner.confirmAction(expected.size === 1 ? qsTr("Cancel download?") : qsTr("Cancel %1 downloads?").arg(expected.size),
                            title,qsTr("Cancel download"),function() {
            if (world === "audio") owner.abRefresh()
            else owner.refreshVinylJobs()
            const fresh = surface.transfers.filter(g=>g.world===world)
            for (const group of fresh) {
                for (const r of group.rows) {
                    if (!r.canCancel || scope !== owner.musicProfileScope ||
                            (world === "vinyl" && r.profileScope && r.profileScope !== scope) ||
                            !expected.delete(identity(r))) continue
                    if (world === "audio") owner.audiobooksApi.cancelDownload(r.id)
                    else owner.controlVinylJob(r,"cancel")
                }
            }
            if (expected.size) owner.mutationMessage = qsTr("The download list changed. Review the remaining downloads.")
        })
    }
    function control(rows,action) {
        for (const r of rows) {
            if (r.world === "vinyl") owner.controlVinylJob(r,action)
            else if (r.world === "audio") {
                if (action === "dismiss") owner.audiobooksApi.dismissFailure(r.id)
                else if (action === "retry") owner.replaceAudiobookRequested(r.id,r.attempt)
            } else if (action === "dismiss") owner.downloadsApi.dismissFailure(r.world,r.id)
            else owner.downloadsApi[action](r.world,r.id)
        }
    }

    component LabelText: Text {
        font.family: theme.ui
        font.pixelSize: 14
        color: theme.ink
        elide: Text.ElideRight
    }
    component Action: Rectangle {
        id: action
        property alias actionName: hit.objectName
        property string label
        property string accessibleLabel: label
        property bool on: false
        signal trigger()
        implicitWidth: surface.phone ? Math.max(surface.touchTarget, textItem.implicitWidth + 20)
                                     : textItem.implicitWidth + 32
        implicitHeight: surface.phone ? surface.touchTarget : 42
        radius: height/2
        color: on ? theme.gold : Qt.rgba(1,1,1,hit.interactionActive ? 0.2 : 0.08)
        border.color: on ? "transparent" : theme.edge
        LabelText {
            id: textItem
            anchors.centerIn: parent
            text: action.label
            font.pixelSize: surface.phone ? 12 : 14
            font.weight: Font.DemiBold
            color: action.on ? "#14151a" : theme.ink
        }
        KeyboardAction {
            id: hit
            anchors.fill: parent
            accessibleName: action.accessibleLabel
            focusRadius: action.radius
            onTriggered: action.trigger()
        }
    }
    component Heading: Item {
        id: head
        property string label
        property string more
        signal clicked()
        width: parent.width
        height: 48
        LabelText {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - (link.visible ? link.width + 8 : 0)
            text: head.label
            font.family: theme.display
            font.pixelSize: surface.phone ? 22 : 27
        }
        Action {
            id: link
            anchors.right: parent.right
            visible: head.more.length > 0
            label: head.more
            onTrigger: head.clicked()
        }
    }
    component Meter: Rectangle {
        id: meter
        required property real fraction
        height: 4; radius: 2
        color: "#38ffffff"
        Rectangle { height: parent.height; radius: 2; width: parent.width * meter.fraction; color: theme.gold }
    }
    component Banner: Rectangle {
        id: banner
        required property var group
        property bool featured: false
        property bool removal: false
        readonly property var first: group?.rows[0]
        readonly property bool album: group?.world === "vinyl" && group.rows.some(r=>r.kind==="music")
        readonly property var saved: Media.savedGroup(surface.library,group)
        readonly property string primary: group?.cover || saved?.cover || ""
        property string failedImage: ""
        onPrimaryChanged: failedImage = ""
        readonly property string image: primary && failedImage === primary
            ? (group?.localArt || saved?.localArt || primary) : primary
        width: parent.width
        height: Math.max(surface.phone ? 210 : 250, copy.implicitHeight + 58)
        radius: 18
        color: "#151d2a"
        clip: true
        TheatreTitleArt {
            objectName: "downloadTitleArt"
            anchors.fill: parent
            artSource: banner.image
            onLoadFailed: source => { if (source === banner.primary) banner.failedImage = source }
            alignment: Image.AlignVCenter
            layer.enabled: true
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: titleMask
            }
        }
        Rectangle { id: titleShape; anchors.fill: parent; radius: banner.radius }
        ShaderEffectSource {
            id: titleMask
            anchors.fill: parent
            visible: false; hideSource: true; sourceItem: titleShape
        }
        Image {
            id: art
            objectName: "downloadTitlePoster"
            visible: !banner.featured && !surface.phone && status === Image.Ready
            x: 32; anchors.verticalCenter: parent.verticalCenter
            width: 136; height: 200
            fillMode: Image.PreserveAspectFit
            onStatusChanged: if (status === Image.Error) banner.failedImage = banner.primary
            source: !banner.featured && !surface.phone ? banner.image : ""
            sourceSize.width: 280; asynchronous: true
        }
        Column {
            id: copy
            x: art.visible ? 196 : surface.phone ? 18 : 36
            width: Math.min(630,parent.width-x-16)
            anchors.verticalCenter: parent.verticalCenter
            spacing: 12
            LabelText {
                color: theme.gold; font.letterSpacing: 1.8; font.pixelSize: 11
                text: banner.removal ? qsTr("REMOVE DOWNLOADS") : banner.group?.queued ? qsTr("QUEUED")
                    : banner.album ? qsTr("ALBUM") : String(banner.first?.state || "Downloads").toUpperCase()
            }
            LabelText {
                width: parent.width; font.family: theme.display; font.pixelSize: surface.phone ? 29 : 44
                text: banner.group?.title || ""
                wrapMode: Text.WordWrap; maximumLineCount: 2
            }
            LabelText {
                width: parent.width; text: banner.group?.sub || ""
                color: theme.inkDim
            }
            Meter {
                width: Math.min(parent.width,420)
                visible: !banner.removal && !banner.group?.queued && fraction > 0
                fraction: banner.group?.ratio || 0
            }
            Flow {
                width: parent.width
                spacing: surface.phone ? surface.touchActionSpacing : 9
                Action {
                    visible: banner.featured
                    label: qsTr("Details")
                    on: true
                    onTrigger: surface.navigate("transfer",banner.group)
                }
                Action {
                    actionName: "featuredRetry"
                    readonly property var rows: (banner.group?.rows || []).filter(r => r.state === "failed" && r.canRetry && r.world !== "audio")
                    visible: banner.featured && rows.length > 0
                    label: qsTr("Retry")
                    onTrigger: surface.control(rows,"retry")
                }
                Action {
                    actionName: "featuredDismiss"
                    readonly property var rows: (banner.group?.rows || []).filter(r => r.state === "failed" && r.canDismiss)
                    visible: banner.featured && rows.length > 0
                    label: qsTr("Dismiss")
                    onTrigger: surface.control(rows,"dismiss")
                }
                Action {
                    visible: !banner.removal && !!banner.first?.canPlay
                    label: qsTr("Play now")
                    onTrigger: surface.owner.playArrivingRequested(banner.first)
                }
                Action {
                    actionName: "bannerPauseResume"
                    visible: !banner.removal && !!banner.group?.rows.some(r => r.canPause || r.canResume)
                    readonly property bool pause: !!banner.group?.rows.some(r=>r.canPause)
                    label: pause ? qsTr("Pause") : qsTr("Resume")
                    onTrigger: surface.control(banner.group.rows.filter(r => pause ? r.canPause : r.canResume),pause?"pause":"resume")
                }
                Action {
                    visible: !!banner.group?.queued && !!banner.group?.rows.some(r => r.transferKey)
                    label: qsTr("Download next"); on: true
                    onTrigger: surface.promote(banner.group.rows)
                }
                Action {
                    actionName: "bannerCancel"
                    visible: !banner.featured && !banner.removal && !!banner.group?.rows.some(r=>r.canCancel)
                    label: banner.group?.rows.length > 1 ? qsTr("Cancel all") : qsTr("Cancel")
                    onTrigger: surface.cancel(banner.group.rows,banner.group.title)
                }
                Action {
                    visible: banner.removal
                    label: qsTr("Delete all")
                    onTrigger: surface.removeCopies(true)
                }
                Action {
                    visible: banner.removal && surface.selected.length > 0
                    label: qsTr("Delete selected (%1)").arg(surface.selected.length)
                    on: true
                    onTrigger: surface.removeCopies(false)
                }
            }
        }
    }
    component Strip: Item {
        id: strip
        required property var group
        property var row: null
        property bool settled: false
        readonly property var rows: row ? [row] : group?.rows || []
        readonly property var first: rows[0] || ({})
        readonly property bool queued: !settled && (row ? row.state === "queued" : !!group?.queued)
        readonly property bool deleting: settled && surface.mode === "remove"
        readonly property bool checked: deleting && !!row && surface.selected.includes(Media.identity(row))
        readonly property var saved: Media.savedGroup(surface.library,group)
        readonly property string primary: (row && Media.artwork(row)) || group?.cover || saved?.cover || ""
        property string failedImage: ""
        onPrimaryChanged: failedImage = ""
        readonly property string image: primary && failedImage === primary
            ? (row?.localArt || group?.localArt || saved?.localArt || primary) : primary
        readonly property string title: !row ? group?.title || "" : (row.itemKind === "episode"
            ? "S"+row.season+" E"+row.episode+" · " : "")+(row.label || row.title || group?.title || "")
        readonly property var retryable: settled ? [] : rows.filter(r => r.state === "failed"
            && (r.world === "audio" ? !!r.attempt : !!r.canRetry))
        readonly property var dismissable: settled ? [] : rows.filter(r => r.state === "failed" && r.canDismiss)
        readonly property bool pause: !settled && rows.some(r=>r.canPause)
        readonly property bool resume: !settled && rows.some(r=>r.canResume)
        readonly property real fraction: settled ? 0 : row ? Media.fraction(row) : group?.ratio || 0
        readonly property bool touchActionLane: surface.compactTransferRows && !settled && buttons.width > 0
        width: parent.width
        height: surface.stripHeight(settled)
        Glass {
            anchors.fill: parent
            backdrop: surface.wallpaper
            track: scroll.contentY
            radius: 14
            tint: strip.checked ? 0.24 : 0.10
            edge: strip.checked || entry.interactionActive ? theme.gold : theme.edge
        }
        Image {
            id: scene
            visible: false
            width: strip.width * 0.6; height: strip.height
            onStatusChanged: if (status === Image.Error) strip.failedImage = strip.primary
            source: strip.image; asynchronous: true
            sourceSize.width: 650
            fillMode: Image.PreserveAspectCrop
        }
        Rectangle {
            id: mask
            width: scene.width; height: scene.height
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "transparent" }
                GradientStop { position: 0.50; color: "white" }
                GradientStop { position: 1; color: "transparent" }
            }
        }
        ShaderEffectSource {
            id: gradientTexture
            visible: false
            hideSource: true
            sourceItem: mask
            textureSize: Qt.size(128, 4)
        }
        MultiEffect {
            visible: scene.status === Image.Ready
            anchors.right: parent.right
            width: scene.width; height: scene.height
            source: scene; maskEnabled: true; maskSource: gradientTexture; maskThresholdMin: 0.5; maskSpreadAtMin: 1
            opacity: surface.phone ? 0.24 : 0.62
        }
        Image {
            id: thumb
            x: 4; y: 4; height: parent.height - 8
            width: surface.phone ? 52 : 68
            onStatusChanged: if (status === Image.Error) strip.failedImage = strip.primary
            source: strip.image; asynchronous: true; sourceSize.width: 160
            fillMode: Image.PreserveAspectCrop
        }
        Column {
            anchors.left: parent.left; anchors.leftMargin: thumb.status === Image.Ready ? thumb.width+18 : 16
            anchors.right: strip.touchActionLane ? parent.right : buttons.left
            anchors.rightMargin: 9
            anchors.top: strip.touchActionLane ? parent.top : undefined
            anchors.topMargin: 8
            anchors.verticalCenter: strip.touchActionLane ? undefined : parent.verticalCenter
            spacing: 5
            LabelText {
                width: parent.width
                text: strip.title
                font.pixelSize: surface.phone ? 15 : 19; font.weight: Font.DemiBold
            }
            LabelText {
                width: parent.width; color: theme.inkDim
                text: strip.settled ? (strip.row?.itemKind === "audiobook" ? qsTr("Audiobook") : strip.row?.itemKind || "")
                    + (strip.row?.bytes ? " · " + surface.owner.fmtBytes(strip.row.bytes) : "")
                    : strip.row ? Media.status(strip.row,surface.owner) : strip.group?.sub || ""
                font.pixelSize: surface.phone ? 12 : 14
            }
            Meter {
                visible: !strip.settled && !strip.queued && strip.fraction > 0
                fraction: strip.fraction
                width: Math.min(440, parent.width)
            }
        }
        KeyboardAction {
            id: entry
            objectName: strip.row ? "transferItem_" + strip.row.id : ""
            anchors.left: parent.left
            anchors.right: strip.touchActionLane ? parent.right : buttons.left
            height: strip.touchActionLane ? buttons.y : parent.height
            accessibleName: strip.title
            onInteractionActiveChanged: if (interactionActive) surface.follow(strip.image)
            onTriggered: {
                if (strip.deleting) surface.changeSelection(strip.row)
                else if (strip.settled) surface.launch(strip.row)
                else if (!strip.row) surface.navigate("transfer",strip.group)
                else if (strip.row.canPlay) surface.owner.playArrivingRequested(strip.row)
            }
        }
        Row {
            id: buttons
            anchors.right: parent.right; anchors.rightMargin: 10
            anchors.bottom: strip.touchActionLane ? parent.bottom : undefined
            anchors.bottomMargin: 8
            anchors.verticalCenter: strip.touchActionLane ? undefined : parent.verticalCenter
            spacing: surface.phone ? surface.touchActionSpacing : 6
            Action {
                visible: strip.settled
                label: strip.deleting ? (strip.checked ? "✓" : "○") : qsTr("Open")
                on: strip.checked
                onTrigger: strip.deleting ? surface.changeSelection(strip.row) : surface.launch(strip.row)
            }
            Action {
                visible: strip.queued && strip.rows.some(r=>r.transferKey)
                    && !(strip.row && strip.group?.rows.filter(r=>r.transferKey===strip.row.transferKey).length>1)
                label: qsTr("Download next")
                onTrigger: surface.promote(strip.rows)
            }
            LabelText {
                visible: !surface.phone && strip.fraction > 0
                height: 42; verticalAlignment: Text.AlignVCenter
                text: Math.floor(strip.fraction*100)+"%"
            }
            Action {
                actionName: "pauseResume_" + (strip.row?.id || strip.group?.key || "")
                visible: !strip.queued && (strip.pause || strip.resume)
                label: strip.pause ? qsTr("Pause") : qsTr("Resume")
                onTrigger: surface.control(strip.rows.filter(r=>strip.pause ? r.canPause : r.canResume),strip.pause?"pause":"resume")
            }
            Action {
                actionName: "retry_" + (strip.row?.id || strip.group?.key || "")
                visible: strip.retryable.length > 0
                label: strip.first.world === "audio" ? qsTr("Replace") : qsTr("Retry")
                onTrigger: {
                    // Each replacement opens a picker for a specific recording.
                    if (strip.first.world === "audio" && strip.retryable.length > 1)
                        surface.navigate("transfer",strip.group)
                    else surface.control(strip.retryable,"retry")
                }
            }
            Action {
                actionName: "dismiss_" + (strip.row?.id || strip.group?.key || "")
                visible: strip.dismissable.length > 0
                    || (!strip.settled && !!strip.row && !!strip.first.canCancel && strip.group?.rows.length > 1)
                label: strip.dismissable.length ? qsTr("Dismiss") : "×"
                accessibleLabel: surface.phone && !strip.dismissable.length ? qsTr("Cancel download") : label
                onTrigger: strip.dismissable.length ? surface.control(strip.dismissable,"dismiss") : surface.cancel(strip.rows,strip.title)
            }
        }
    }

    // A recording keeps its own transfer controls even when the whole album is queued.
    component SongRow: Item {
        id: song
        required property var row
        required property bool settled
        readonly property bool removing: settled && surface.mode === "remove"
        readonly property bool checked: removing && !!row && surface.selected.includes(Media.identity(row))
        VinylTrackRow {
            anchors.left: parent.left
            anchors.right: controls.left
            anchors.verticalCenter: parent.verticalCenter
            pageData: null
            trackIndex: song.row?.trackIndex ?? 0
            downloadEntry: song.row
            downloadStatus: song.settled ? qsTr("Downloaded")
                : song.row ? Media.status(song.row,surface.owner) : ""
            onDownloadActivated: {
                if (song.removing) surface.changeSelection(song.row)
                else if (song.settled) surface.launch(song.row)
            }
        }
        Meter {
            visible: !song.settled && fraction > 0
            fraction: song.row ? Media.fraction(song.row) : 0
            anchors.bottom: parent.bottom
            width: controls.x
        }
        Row {
            id: controls
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: surface.phone ? surface.touchActionSpacing : 6
            Action {
                visible: song.removing
                label: song.checked ? "✓" : "○"
                on: song.checked
                onTrigger: surface.changeSelection(song.row)
            }
            Action {
                visible: !song.settled && !!(song.row?.canRetry || song.row?.canPause || song.row?.canResume)
                actionName: "songAction_" + (song.row?.id || "")
                label: song.row?.canRetry ? qsTr("Retry") : song.row?.canResume ? qsTr("Resume") : qsTr("Pause")
                onTrigger: surface.control([song.row],song.row.canRetry ? "retry" : song.row.canResume ? "resume" : "pause")
            }
            Action {
                actionName: "songCancel_" + (song.row?.id || "")
                visible: !song.settled && !!(song.row?.canDismiss || song.row?.canCancel)
                label: song.row?.canDismiss ? qsTr("Dismiss") : "×"
                accessibleLabel: surface.phone && !song.row?.canDismiss ? qsTr("Cancel download") : label
                onTrigger: song.row.canDismiss ? surface.control([song.row],"dismiss") : surface.cancel([song.row],song.row.title)
            }
        }
    }

    // Keep a focused delegate alive through progress ticks and scrolling.
    component DetailRow: Loader {
        id: slot
        required property int index
        property bool savedList: false
        readonly property var albumItem: surface.albumRows[index]
        readonly property bool settled: albumItem?.settled ?? savedList
        readonly property var group: settled ? surface.completed : surface.current
        readonly property var entry: albumItem?.row || group?.rows[index] || null
        readonly property bool song: entry?.world === "vinyl" && entry?.kind === "music"
        width: content.width
        height: song ? 64 : surface.stripHeight(settled)
        readonly property real viewportY: (y || index * (height + content.spacing)) - scroll.contentY
        active: activeFocus || (viewportY > -3 * height && viewportY < scroll.height + 2 * height)
        sourceComponent: song ? trackComponent : stripComponent
        Component { id: trackComponent; SongRow { row: slot.entry; settled: slot.settled } }
        Component { id: stripComponent; Strip { group: slot.group; row: slot.entry; settled: slot.settled } }
    }

    component Posters: Grid {
        id: grid
        required property var entries
        required property int columnsWanted
        property bool buffered: false
        width: parent.width
        spacing: surface.gap
        columns: columnsWanted
        Repeater {
            model: grid.entries
            delegate: Loader {
                id: cell
                required property int index
                required property var modelData
                width: (grid.width - grid.spacing*(grid.columns-1))/grid.columns
                height: Math.round(width * (surface.filter === "vinyl" && surface.wall ? 1 : Metrics.gallery.posterRatio))
                // Keep layout slots, plus one warm row either side of the viewport.
                readonly property real viewportY: grid.parent.y + grid.y
                    + Math.floor(index / grid.columns) * (height + grid.spacing) - scroll.contentY
                active: !grid.buffered || activeFocus || (viewportY > -2 * (height + grid.spacing)
                    && viewportY < scroll.height + height + grid.spacing)
                sourceComponent: ContinueTile {
                    downloadTile: true
                    entry: cell.modelData
                    onResumeRequested: surface.resume(cell.modelData)
                    onDetailRequested: surface.details(cell.modelData)
                    onRemoveRequested: surface.navigate("remove",cell.modelData)
                }
            }
        }
    }
    Timer {
        id: focusArt
        interval: 140
        onTriggered: {
            if (!surface.wall || !surface.visible) return
            let closest = Infinity, source = ""
            for (let i=0;i<groups.count;i++) {
                const section = groups.itemAt(i)
                if (!section) continue
                const grid = section.gridItem
                for (const cell of grid.children) {
                    if (!(cell instanceof Loader) || !cell.item?.displayedCover) continue
                    const tile = cell.item
                    // The poster under the pointer outranks the one nearest the middle.
                    if (tile.pointerInside) { surface.follow(tile.displayedCover); return }
                    const p = tile.mapToItem(scroll,tile.width/2,tile.height/2)
                    const distance = Math.abs(p.y-scroll.height*0.43)+Math.abs(p.x-scroll.width/2)*0.12
                    if (distance<closest) { closest=distance;source=tile.displayedCover }
                }
            }
            surface.follow(source)
        }
    }
    Row {
        id: tabs
        anchors.horizontalCenter: parent.horizontalCenter
        y: 54; spacing: 8
        Action {
            actionName: "downloadsTransfers"
            label: qsTr("Downloading") + (surface.transfers.length ? "  "+surface.transfers.length : "")
            on: !surface.wall && surface.mode !== "remove"
            onTrigger: surface.navigate(surface.transfers.length ? "home" : "list")
        }
        Action {
            actionName: "downloadsWall"
            label: qsTr("Downloaded") + (surface.library.length ? "  "+surface.library.length : "")
            on: surface.wall || surface.mode === "remove"
            onTrigger: surface.navigate("wall")
        }
    }
    Flickable {
        id: scroll
        anchors.fill: parent
        anchors.topMargin: tabs.y + tabs.height + 14
        anchors.bottomMargin: surface.owner.contentBottomInset
        clip: true
        contentWidth: width
        contentHeight: content.implicitHeight + 90
        boundsBehavior: Flickable.StopAtBounds
        onContentYChanged: if (surface.wall) focusArt.restart()
        ScrollBar.vertical: HouseScrollBar { flick: scroll }
        Column {
            id: content
            x: surface.margin
            width: Math.max(1,scroll.width-2*x)
            spacing: 13
            LabelText {
                visible: text.length > 0
                text: surface.owner.mutationMessage || surface.owner.backgroundDownloadMessage
                width: parent.width; wrapMode: Text.Wrap
            }
            Loader {
                width: parent.width
                active: surface.mode === "home" && surface.running.length > 0
                visible: active
                sourceComponent: Banner { group: surface.running[0]; featured: true }
            }
            Heading {
                visible: activeRows.count > 0
                label: qsTr("In progress")
                more: surface.mode === "home" ? qsTr("View all") : ""
                onClicked: surface.navigate("list")
            }
            Repeater {
                id: activeRows
                model: surface.mode === "home" ? Math.min(2,Math.max(0,surface.running.length-1))
                    : surface.mode === "list" ? surface.running.length : 0
                delegate: Strip {
                    required property int index
                    group: surface.running[index+(surface.mode==="home"?1:0)]
                }
            }
            Heading {
                visible: queuedRows.count > 0
                label: qsTr("Queued")
                more: surface.mode === "home" && surface.waiting.length>2 ? qsTr("View all") : ""
                onClicked: surface.navigate("list")
            }
            Repeater {
                id: queuedRows
                model: surface.mode === "home" ? Math.min(2,surface.waiting.length)
                    : surface.mode === "list" ? surface.waiting.length : 0
                delegate: Strip {
                    required property int index
                    group: surface.waiting[index]
                }
            }
            Heading {
                visible: surface.mode === "home" && surface.library.length>0
                label: qsTr("Recently downloaded")
                more: qsTr("See all")
                onClicked: surface.navigate("wall")
            }
            Loader {
                width: parent.width
                active: surface.mode === "home"
                visible: active
                sourceComponent: Posters {
                    entries: surface.library.slice(0,5)
                    columnsWanted: Math.min(5,surface.cols)
                }
            }
            Flow {
                visible: surface.wall
                width: parent.width; spacing: 6
                Repeater {
                    model: ["All","Tankoban","Biblio","Theatre","Vinyl"]
                    delegate: Action {
                        required property string modelData
                        readonly property string world: modelData==="All"?"":modelData.toLowerCase()
                        actionName: "downloadFilter_" + modelData
                        label: modelData
                        on: surface.filter===world
                        onTrigger: {surface.filter=world;scroll.contentY=0;focusArt.restart()}
                    }
                }
                Action {
                    visible: surface.shell?.ambientPosters !== undefined
                    label: qsTr("Ambient")
                    on: surface.shell?.ambientPosters === true
                    onTrigger: {
                        surface.shell.ambientPosters = !surface.shell.ambientPosters
                        focusArt.restart()
                    }
                }
            }
            Repeater {
                id: groups
                model: surface.wall ? Media.days(surface.shown,Date.now()) : []
                delegate: Column {
                    required property var modelData
                    property alias gridItem: posters
                    width: content.width; spacing: 12
                    Heading { label: parent.modelData.title }
                    Posters { id: posters; buffered: true; entries: parent.modelData.items; columnsWanted: surface.cols }
                }
            }
            Loader {
                width: parent.width
                active: surface.detail && !!surface.current
                visible: active
                sourceComponent: Banner { group: surface.current; removal: surface.mode === "remove" }
            }
            Repeater {
                model: surface.albumRows.length || surface.completed?.rows.length || 0
                delegate: DetailRow { savedList: true }
            }
            Repeater {
                model: surface.mode==="transfer" && surface.current && !surface.albumRows.length
                    && (surface.current.rows.length > 1 || surface.current.rows[0].state === "failed"
                        || surface.current.rows[0].itemKind === "episode") ? surface.current.rows.length : 0
                delegate: DetailRow {}
            }
            Heading {
                visible: surface.detail ? !surface.current : surface.wall ? !surface.shown.length
                    : !surface.transfers.length && (surface.mode==="list" || !surface.library.length)
                label: surface.detail ? qsTr("No remaining downloads") : surface.wall ? qsTr("Nothing downloaded here") : qsTr("No active downloads")
                more: surface.wall ? "" : qsTr("Downloaded")
                onClicked: surface.navigate("wall")
            }
        }
    }
    ScrollGlide { id: glide; flick: scroll }
    KeyboardScrollController { id: keys; flick: scroll; glide: glide }
    Keys.onPressed: event => { if (!surface.owner.tvMode) keys.handle(event) }
    Keys.onReleased: event => keys.handleRelease(event)
}
