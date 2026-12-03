pragma ComponentBehavior: Bound
import QtQuick
import QtQuick3D
import QtQuick3D.Helpers
import "UniverseLibraryLayout.js" as Layout
import "UniverseContentApi.js" as UniverseContent
import "DockWorldMapParchment.js" as Parchment

// One viewport-sized 3D surface represents the page's tall, scrollable wall.
FocusScope {
    id: library
    objectName: "universeLibrary"
    property var categories: []
    property Flickable viewport: null
    property bool reducedMotion: false
    property string visitKey: ""
    // A positive override is useful for the reference fixture and property tests.
    property real innerWidthOverride: 0
    property real standaloneOffset: 0
    signal bookRequested(var entry)

    readonly property real bookH: Layout.measurements.bookHeight
    readonly property real bookT: 3.4
    readonly property real upright: Layout.measurements.upright
    readonly property real board: Layout.measurements.rail
    readonly property real shelfT: Layout.measurements.innerShelf
    readonly property real levelH: bookH + Layout.measurements.headroom
    readonly property real plinth: Layout.measurements.plinth
    readonly property real depth: 30
    readonly property real cheek: 5
    readonly property real backFront: -depth / 2 + 1.6
    readonly property real lean: 8
    readonly property real bookPivotZ: backFront + bookH * Math.sin(lean * Math.PI / 180) + 0.25
    // Match the warm rosewood reference without changing scene exposure.
    readonly property color woodTint: "#7b8ca7"
    readonly property color uprightTint: "#8aa1bf"
    readonly property color backTint: "#9bb0d1"
    readonly property color lampColor: "#ffdcb8"
    readonly property real lampBrightness: 6.5
    readonly property real lampFade: 0.6
    readonly property real fillBrightness: 0.14
    readonly property url woodDiff: diffuseArtwork.usableSource
    readonly property url woodRough: roughnessArtwork.usableSource
    readonly property url woodNorm: normalArtwork.usableSource
    readonly property string mat: Qt.resolvedUrl("dexter/materials/").toString()

    readonly property real thumbnailScale: 146 / (bookH * 0.675)
    readonly property real requestedInnerWidth: innerWidthOverride > 0 ? innerWidthOverride
        : Math.max(28, width / thumbnailScale - 2 * cheek - 15)
    readonly property var plan: Layout.layout(categories, requestedInnerWidth)
    readonly property var layout: plan.bands
    readonly property real innerW: plan.innerW
    readonly property real topY: plan.topY
    readonly property int bandCount: layout.length
    readonly property int compartmentCount: plan.compartmentCount
    readonly property int bookCount: plan.bookCount
    readonly property real scalePx: Math.min(thumbnailScale, width / (innerW + 2 * cheek + 15))
    implicitHeight: bookCount > 0 ? Math.ceil((topY + 23) * scalePx) : 0

    readonly property real startInContent: {
        if (!viewport) return 0
        // Geometry changes and reordering sections both invalidate this mapping.
        const geometry = viewport.contentHeight + viewport.height + library.y + library.height + width
        return library.mapToItem(viewport.contentItem, 0, 0).y
    }
    readonly property real scrollOffset: viewport
        ? Math.min(height, Math.max(0, viewport.contentY - startInContent))
        : Math.min(height, Math.max(0, standaloneOffset))
    readonly property real visibleHeight: Math.max(0, Math.min(height - scrollOffset,
        viewport ? viewport.height - Math.max(0, startInContent - viewport.contentY) : 720))
    // Keep the offscreen render target stable as the shelf crosses a viewport edge.
    // The page clips the remaining slice once the camera reaches the last shelf.
    readonly property real renderHeight: Math.min(height, viewport ? viewport.height : 720)
    readonly property real renderOffset: Math.min(scrollOffset, height - renderHeight)
    readonly property real cameraTop: topY + 13 - renderOffset / Math.max(0.001, scalePx)
    readonly property real cameraBottom: cameraTop - renderHeight / Math.max(0.001, scalePx)
    readonly property var visibleBands: {
        const bands = []
        let first = -1, last = -1
        for (let i = 0; i < layout.length; ++i) {
            const b = layout[i]
            if (b.floorY - board <= cameraTop && b.floorY + b.bandH + board >= cameraBottom) {
                if (first < 0) first = i
                last = i
            }
        }
        for (let i = Math.max(0, first - 1); first >= 0 && i <= Math.min(layout.length - 1, last + 1); ++i)
            bands.push(i)
        return bands
    }
    readonly property int cameraBand: {
        if (layout.length && scrollOffset > 0 && height - scrollOffset <= visibleHeight + 1)
            return layout.length - 1
        for (let i = 0; i < layout.length; ++i) {
            const band = layout[i]
            if (cameraTop >= band.floorY - board && cameraBottom <= band.floorY + band.bandH + board)
                return i
        }
        return -1
    }
    // Lamps are a FIXED pool that moves to the nearest shelves. Switching lights on and off
    // while scrolling changes the scene's light set, and Qt Quick 3D compiles a new shader for
    // every new set: that stalled scrolling for seconds. The pool never changes size, so the
    // shaders are built once. An unused pool lamp is parked at brightness 0.
    property int lampPool: 8
    property bool lampShadows: true
    // Only the lamps nearest the middle of the view cast shadows. Each shadow-casting lamp
    // re-renders the wall every frame; the pool order (nearest first) keeps this set fixed.
    property int shadowLamps: 3
    // The key light's shadow needs six extra renders of the wall per frame (a point light
    // shadows every direction); the lamps already give the wall its shade.
    property bool keyShadow: false
    readonly property var lampSlots: {
        const slots = []
        for (let bi = 0; bi < layout.length; ++bi) {
            const b = layout[bi]
            for (let ci = 0; ci < b.comps.length; ++ci) {
                const c = b.comps[ci]
                const n = Math.max(1, Math.round(c.w / 60))
                for (let ri = 0; ri < c.rows.length; ++ri) {
                    const row = c.rows[ri]
                    for (let li = 0; li < n; ++li)
                        slots.push({ band: bi, x: c.x0 + c.w * (li + 0.5) / n,
                                     y: row.floorY + levelH - 0.6, z: depth / 2 - 2.2,
                                     centre: li === Math.floor(n / 2) })
                }
            }
        }
        return slots
    }
    readonly property var lamps: {
        const middle = (cameraTop + cameraBottom) / 2
        const near = []
        for (const slot of lampSlots) {
            if (visibleBands.indexOf(slot.band) < 0) continue
            // centre lamps first, then by distance from the middle of the view
            near.push({ slot: slot, rank: Math.abs(slot.y - levelH / 2 - middle) + (slot.centre ? 0 : 40) })
        }
        near.sort((a, b) => a.rank - b.rank)
        return near.slice(0, lampPool).map(n => n.slot)
    }
    readonly property int visibleLampCount: lamps.length

    property int hoveredBookIndex: -1
    property int focusedBookIndex: 0
    property bool keyboardActive: false
    property bool pointerActivating: false
    readonly property int activeBookIndex: hoveredBookIndex >= 0 ? hoveredBookIndex : activeFocus && keyboardActive ? focusedBookIndex : -1
    property var coverFiles: ({})
    property var failedCovers: ({})
    property var fallbackCovers: ({})
    property int settledFrames: 0
    readonly property var pendingCovers: {
        const pending = []
        if (!scene.visible) return pending
        for (const bandIndex of visibleBands) {
            for (const compartment of layout[bandIndex].comps) {
                for (const row of compartment.rows) {
                    if (!rowInViewport(row.floorY)) continue
                    for (const book of row.books) {
                        const key = String(book.src || "")
                        if (key && !coverFiles[coverKey(key)] && !fallbackCovers[key] && !failedCovers[key])
                            pending.push(key)
                    }
                }
            }
        }
        return pending
    }
    readonly property bool materialsPending: diffuseArtwork.pending || roughnessArtwork.pending || normalArtwork.pending
    readonly property bool artworkPending: scene.visible && (materialsPending || pendingCovers.length > 0)
    // Only entrance has a readiness barrier. Later rows keep the physical
    // books and their hit targets while adjacent cover requests resolve.
    readonly property bool presentationReady: settledFrames >= 2

    onArtworkPendingChanged: {
        if (presentationReady) return
        if (artworkPending)
            settledFrames = 0
        else
            requestPresentationFrame()
    }
    onVisitKeyChanged: {
        failedCovers = ({})
        fallbackCovers = ({})
        diffuseArtwork.useFallback = false
        roughnessArtwork.useFallback = false
        normalArtwork.useFallback = false
        settledFrames = 0
        requestPresentationFrame()
    }
    onPlanChanged: {
        hoveredBookIndex = -1
        focusedBookIndex = Math.max(0, Math.min(bookCount - 1, focusedBookIndex))
    }
    function artwork(source) {
        return UniverseContent.visual(source, typeof Content !== "undefined" ? Content : null)
    }

    function textureFile(source) {
        const url = String(source || "")
        // Qt Quick 3D textures need the file produced by the 2D artwork cache.
        return url.startsWith("image://universe-art/") ? Content.artworkLocalFile(url) : url
    }

    function coverKey(source) {
        return source ? String(Qt.resolvedUrl(source)) : ""
    }

    function coverFailed(source, failed) {
        const key = String(source || "")
        if (!key || !!failedCovers[key] === failed) return
        const updated = Object.assign({}, failedCovers)
        if (failed) updated[key] = true
        else delete updated[key]
        failedCovers = updated
    }

    function rowInViewport(floorY) {
        const front = bookPivotZ + bookT
        const top = project(0, floorY + bookH * 0.99, front - bookH * Math.sin(lean * Math.PI / 180)).y + scene.y
        const bottom = project(0, floorY, front).y + scene.y
        return bottom > scrollOffset && top < scrollOffset + visibleHeight
    }

    function requestPresentationFrame() {
        if (scene.visible && settledFrames < 2 && !artworkPending)
            library.Window.window?.update()
    }

    function setCoverFile(source, file) {
        const key = coverKey(source)
        const url = String(file || "")
        if (!key || (coverFiles[key] || "") === url) return
        const snapshot = Object.assign({}, coverFiles)
        if (url) snapshot[key] = url
        else delete snapshot[key]
        coverFiles = snapshot
    }

    Connections {
        target: library.Window.window
        enabled: scene.visible && !library.artworkPending && library.settledFrames < 2
        function onFrameSwapped() {
            // Allow the resolved files and the finished scene to reach the
            // offscreen render target before removing the opaque cover.
            library.settledFrames++
            library.requestPresentationFrame()
        }
    }
    Timer {
        interval: 4000
        running: library.artworkPending && !library.presentationReady
        onTriggered: {
            const fallback = Object.assign({}, library.fallbackCovers)
            for (const key of library.pendingCovers) fallback[key] = true
            library.fallbackCovers = fallback
            if (diffuseArtwork.pending) diffuseArtwork.useFallback = true
            if (roughnessArtwork.pending) roughnessArtwork.useFallback = true
            if (normalArtwork.pending) normalArtwork.useFallback = true
        }
    }

    component MaterialArtwork: Image {
        required property string path
        property bool useFallback: false
        readonly property bool pending: !useFallback && status !== Image.Ready && status !== Image.Error
        readonly property url usableSource: !useFallback && status === Image.Ready ? library.textureFile(source) : ""
        source: library.bookCount > 0 && library.visible && !useFallback ? library.artwork(path) : ""
        asynchronous: true
        sourceSize.width: 2
        visible: false
    }

    MaterialArtwork {
        id: diffuseArtwork
        objectName: "universeLibraryWoodDiffuse"
        path: "../assets/universes/library/walnut_diff.jpg"
    }
    MaterialArtwork { id: roughnessArtwork; path: "../assets/universes/library/walnut_rough.jpg" }
    MaterialArtwork { id: normalArtwork; path: "../assets/universes/library/walnut_nor_gl.jpg" }

    function smallCapsHtml(label, smallSize) {
        const escape = value => value.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
        return String(label).split(/([a-z]+)/g).map((run, i) => i % 2
            ? "<span style=\"font-size:" + smallSize + "px\">" + escape(run.toUpperCase()) + "</span>"
            : escape(run)).join("")
    }
    function activate(index) {
        const book = plan.flatBooks[index]
        if (book) bookRequested(book.entry)
    }
    function focusBook(index) {
        const book = plan.flatBooks[index]
        if (!book) return
        focusedBookIndex = index
        keyboardActive = true
        if (!viewport) return
        const y = startInContent + (topY + 13 - book.floorY - bookH / 2) * scalePx
        if (y < viewport.contentY + 85 || y > viewport.contentY + viewport.height - 85)
            viewport.contentY = Math.max(0, Math.min(Math.max(0, viewport.contentHeight - viewport.height),
                                                    y - viewport.height / 2))
    }
    function direction(key) {
        const book = plan.flatBooks[focusedBookIndex]
        if (!book) return -1
        const row = plan.displayRows[book.row]
        const i = row.indexOf(book)
        if (key === Qt.Key_Left || key === Qt.Key_Right) {
            const d = key === Qt.Key_Left ? -1 : 1
            return row[i + d] ? row[i + d].index : -1
        }
        const adjacent = plan.displayRows[book.row + (key === Qt.Key_Up ? -1 : 1)] || []
        let best = -1, distance = Infinity
        for (const other of adjacent) {
            const gap = Math.abs(book.x - other.x)
            if (gap < distance) { distance = gap; best = other.index }
        }
        return best
    }
    activeFocusOnTab: bookCount > 0 && presentationReady
    Keys.onPressed: event => {
        if (!presentationReady) return
        if ([Qt.Key_Left, Qt.Key_Right, Qt.Key_Up, Qt.Key_Down].indexOf(event.key) >= 0) {
            const next = direction(event.key)
            if (next >= 0) { focusBook(next); event.accepted = true }
        } else if ([Qt.Key_Return, Qt.Key_Enter, Qt.Key_Space].indexOf(event.key) >= 0) {
            activate(focusedBookIndex)
            event.accepted = true
        }
    }
    onActiveFocusChanged: {
        if (activeFocus && !pointerActivating)
            focusBook(focusedBookIndex)
        if (!activeFocus) keyboardActive = false
    }

    FontLoader { id: letters; source: "../assets/fonts/domitian/Domitian-Bold.otf" }
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: "#16120f" }
            GradientStop { position: 0.55; color: "#0d0b09" }
            GradientStop { position: 1; color: "#050404" }
        }
    }
    component WoodBox: Model {
        id: wb
        property vector3d size: Qt.vector3d(10, 10, 10)
        property color tint: library.woodTint
        property real tile: 90
        property real rough: 0.55
        property real uOffset: 0
        source: "#Cube"
        scale: Qt.vector3d(size.x / 100, size.y / 100, size.z / 100)
        materials: PrincipledMaterial {
            baseColor: library.woodDiff.toString().length ? wb.tint : "#815738"
            baseColorMap: Texture { source: library.woodDiff; tilingModeHorizontal: Texture.Repeat; tilingModeVertical: Texture.Repeat; generateMipmaps: true; mipFilter: Texture.Linear; scaleU: wb.size.x / wb.tile; scaleV: Math.max(0.03, wb.size.y / wb.tile); positionU: wb.uOffset }
            roughnessMap: Texture { source: library.woodRough; tilingModeHorizontal: Texture.Repeat; tilingModeVertical: Texture.Repeat; generateMipmaps: true; mipFilter: Texture.Linear; scaleU: wb.size.x / wb.tile; scaleV: Math.max(0.03, wb.size.y / wb.tile); positionU: wb.uOffset }
            roughnessChannel: Material.R
            normalMap: Texture { source: library.woodNorm; tilingModeHorizontal: Texture.Repeat; tilingModeVertical: Texture.Repeat; generateMipmaps: true; mipFilter: Texture.Linear; scaleU: wb.size.x / wb.tile; scaleV: Math.max(0.03, wb.size.y / wb.tile); positionU: wb.uOffset }
            normalStrength: 0.5
            roughness: wb.rough
            metalness: 0
            specularAmount: 0.6
            clearcoatAmount: 0.6
            clearcoatRoughnessAmount: 0.16
        }
    }
    component Upright: WoodBox {
        tint: library.uprightTint
        property real w: 3
        property real h: 30
        property real d: 30
        size: Qt.vector3d(h, w, d)
        eulerRotation.z: 90
    }
    component LampStrip: Model {
        property real len: 10
        source: "#Cube"
        castsShadows: false
        receivesShadows: false
        scale: Qt.vector3d(len / 100, 0.007, 0.014)
        materials: PrincipledMaterial { baseColor: "black"; roughness: 1; specularAmount: 0; emissiveFactor: Qt.vector3d(1.5, 0.78, 0.26) }
    }
    component Book: Node {
        id: bk
        property real w: 15
        property url src
        readonly property bool coverReady: String(src).length > 0
        property bool opening: false
        eulerRotation.x: -library.lean
        Texture { id: coverTexture; source: bk.coverReady ? bk.src : ""; generateMipmaps: true; mipFilter: Texture.Linear }
        // Keep the typography on the front cover legible under the shelf spots.
        // The wood, page block and spine still use the scene's real lighting.
        PrincipledMaterial { id: coverMat; baseColor: bk.coverReady ? "white" : "#231c18"
            lighting: bk.coverReady ? PrincipledMaterial.NoLighting : PrincipledMaterial.FragmentLighting
            baseColorMap: bk.coverReady ? coverTexture : null
            roughness: 0.9; specularAmount: 0 }
        PrincipledMaterial { id: spineMat; baseColor: bk.coverReady ? "white" : "#231c18"
            baseColorMap: bk.coverReady ? coverTexture : null
            roughness: 0.9; specularAmount: 0 }
        Model { source: "#Cube"; position: Qt.vector3d(0.12, library.bookH / 2, library.bookT / 2); scale: Qt.vector3d((bk.w - 0.4) / 100, (library.bookH - 0.5) / 100, (library.bookT - 0.42) / 100)
            materials: PrincipledMaterial { baseColor: "#e6dbc4"; baseColorMap: Texture { source: library.mat + "lining-ivory.jpg" }
            roughness: 0.9 } }
        // As in WizardingArtwork, open the front cover around the spine.
        Node {
            position: Qt.vector3d(-bk.w / 2 + 0.16, 0, library.bookT - 0.11)
            property real coverAngle: bk.opening ? -53 : 0
            eulerRotation.y: coverAngle
            Behavior on coverAngle {
                enabled: !library.reducedMotion
                NumberAnimation { duration: 320; easing.type: Easing.OutCubic }
            }
            Model {
                source: "#Cube"
                position: Qt.vector3d(bk.w / 2 - 0.16, library.bookH / 2, 0)
                scale: Qt.vector3d(bk.w / 100, library.bookH / 100, 0.0022)
                materials: coverMat
            }
        }
        Model { source: "#Cube"; position: Qt.vector3d(0, library.bookH / 2, 0.11); scale: Qt.vector3d(bk.w / 100, library.bookH / 100, 0.0022); materials: PrincipledMaterial { baseColor: "#231c18"; roughness: 0.6 } }
        Model { source: "#Cube"; position: Qt.vector3d(-bk.w / 2 + 0.16, library.bookH / 2, library.bookT / 2); scale: Qt.vector3d(0.0032, library.bookH / 100, library.bookT / 100); materials: spineMat }
    }

    View3D {
        id: scene
        objectName: "universeLibraryScene"
        x: 0; y: library.renderOffset
        width: library.width; height: library.renderHeight
        visible: library.visibleHeight > 0 && library.bookCount > 0
        onVisibleChanged: library.requestPresentationFrame()
        camera: camera
        environment: ExtendedSceneEnvironment {
            backgroundMode: SceneEnvironment.Transparent
            antialiasingMode: SceneEnvironment.MSAA
            antialiasingQuality: SceneEnvironment.High
            specularAAEnabled: true
            tonemapMode: SceneEnvironment.TonemapModeAces
            exposure: 0.92
            aoEnabled: true
            aoStrength: 100
            aoDistance: 10
            aoSoftness: 50
            aoSampleRate: 2
            lightProbe: Texture { source: library.mat + "studio.png" }
            probeExposure: 0.45
            colorAdjustmentsEnabled: true
            adjustmentSaturation: 1.05
            adjustmentContrast: 1.06
            // A viewport vignette makes covers darken as they approach the edges
            // during scrolling. Let the shelf geometry and lamps supply depth.
            vignetteEnabled: false
        }
        PerspectiveCamera {
            id: camera
            // Adjacent bands stay loaded for transitions and shadows. Cull meshes
            // outside the camera from the visible scene and its depth prepass.
            frustumCullingEnabled: true
            fieldOfView: 26
            y: (library.cameraTop + library.cameraBottom) / 2
            z: Math.max(5, scene.height / (2 * Math.tan(13 * Math.PI / 180) * Math.max(0.001, library.scalePx))) + 14
            clipNear: 1
            clipFar: 4000
        }
        DirectionalLight { eulerRotation: Qt.vector3d(-24, -18, 0); brightness: library.fillBrightness; color: "#fff4ea"; ambientColor: "#0a0705" }
        PointLight { position: Qt.vector3d(-230, camera.y + 140, 260); color: "#fff0e0"; brightness: 2.6; constantFade: 1; linearFade: 0; quadraticFade: 0.09; castsShadow: library.keyShadow; shadowMapQuality: Light.ShadowMapQualityHigh; softShadowQuality: Light.PCF16; shadowFactor: 40 }
        Repeater3D {
            model: library.lampPool
            delegate: SpotLight {
                required property int index
                readonly property var slot: library.lamps[index] || null
                position: slot ? Qt.vector3d(slot.x, slot.y, slot.z) : Qt.vector3d(0, -10000, 0)
                eulerRotation.x: -58
                color: library.lampColor
                brightness: slot ? library.lampBrightness : 0
                constantFade: 1
                linearFade: 0
                quadraticFade: library.lampFade
                coneAngle: 95
                innerConeAngle: 25
                castsShadow: library.lampShadows && index < library.shadowLamps
                shadowMapQuality: Light.ShadowMapQualityMedium
                softShadowQuality: Light.PCF8
                shadowFactor: 70
                shadowBias: 2
            }
        }

        // carcass: stepped plinth, four-part cornice, cheeks with proud pilaster faces
        WoodBox { size: Qt.vector3d(library.innerW + 2 * library.cheek + 4, library.plinth - 2, library.depth + 4); position: Qt.vector3d(0, (library.plinth - 2) / 2, 2) }
        WoodBox { size: Qt.vector3d(library.innerW + 2 * library.cheek + 2, 2, library.depth + 2.5); position: Qt.vector3d(0, library.plinth - 1, 1.25); uOffset: 0.3 }
        WoodBox { size: Qt.vector3d(library.innerW + 2 * library.cheek + 1, 4.5, library.depth + 1.5); position: Qt.vector3d(0, library.topY + 2.25, 0.75); uOffset: 0.4 }
        WoodBox { size: Qt.vector3d(library.innerW + 2 * library.cheek + 4, 1.4, library.depth + 3.5); position: Qt.vector3d(0, library.topY + 5.2, 1.75); uOffset: 0.1 }
        WoodBox { size: Qt.vector3d(library.innerW + 2 * library.cheek + 8, 2.6, library.depth + 7); position: Qt.vector3d(0, library.topY + 7.2, 3.5); uOffset: 0.6 }
        WoodBox { size: Qt.vector3d(library.innerW + 2 * library.cheek + 10, 1.0, library.depth + 8.5); position: Qt.vector3d(0, library.topY + 9.0, 4.25); uOffset: 0.8 }
        Upright { w: library.cheek; h: library.topY - library.plinth; d: library.depth + 1; position: Qt.vector3d(-(library.innerW + library.cheek) / 2, (library.topY + library.plinth) / 2, 0.5) }
        Upright { w: library.cheek; h: library.topY - library.plinth; d: library.depth + 1; position: Qt.vector3d((library.innerW + library.cheek) / 2, (library.topY + library.plinth) / 2, 0.5); uOffset: 0.55 }
        Upright { w: library.cheek + 1.6; h: library.topY - library.plinth; d: 1.4; position: Qt.vector3d(-(library.innerW + library.cheek) / 2, (library.topY + library.plinth) / 2, library.depth / 2 + 1.2); uOffset: 0.2 }
        Upright { w: library.cheek + 1.6; h: library.topY - library.plinth; d: 1.4; position: Qt.vector3d((library.innerW + library.cheek) / 2, (library.topY + library.plinth) / 2, library.depth / 2 + 1.2); uOffset: 0.7 }
        // the top board over the highest band
        WoodBox { size: Qt.vector3d(library.innerW, library.board, library.depth); position: Qt.vector3d(0, library.topY - library.board / 2, 0); uOffset: 0.66 }

        Repeater3D {
            model: library.layout
            delegate: Node {
                id: band
                required property var modelData
                required property int index
                readonly property real floorY: modelData.floorY
                readonly property real bandH: modelData.bandH
                visible: library.visibleBands.indexOf(index) >= 0
                // structural rail under the band, with a display lip
                WoodBox { size: Qt.vector3d(library.innerW, library.board, library.depth); position: Qt.vector3d(0, band.floorY - library.board / 2, 0); uOffset: band.index * 0.31 }
                WoodBox { size: Qt.vector3d(library.innerW, library.board + 0.5, 1.3); position: Qt.vector3d(0, band.floorY - library.board / 2 + 0.25, library.depth / 2 + 0.65); uOffset: band.index * 0.19 + 0.5 }
                // back wall: dark backing + vertical planks with hairline gaps
                Model { source: "#Cube"; scale: Qt.vector3d(library.innerW / 100, band.bandH / 100, 0.006); position: Qt.vector3d(0, band.floorY + band.bandH / 2, -library.depth / 2 - 0.3); materials: PrincipledMaterial { baseColor: "#0c0806"; roughness: 1 } }
                Repeater3D {
                    model: Math.ceil(library.innerW / 11.25)
                    delegate: Upright {
                        required property int index
                        w: 11; h: band.bandH; d: 1.6; tint: library.backTint
                        uOffset: (index * 0.377 + band.index * 0.21) % 1
                        position: Qt.vector3d(-library.innerW / 2 + 5.5 + index * 11.25, band.floorY + band.bandH / 2, -library.depth / 2 + 0.8)
                    }
                }
                Repeater3D {
                    model: band.modelData.comps
                    delegate: Node {
                        id: comp
                        required property var modelData
                        required property int index
                        Upright { visible: !comp.modelData.last; w: library.upright; h: band.bandH; d: library.depth; position: Qt.vector3d(comp.modelData.x0 + comp.modelData.w + library.upright / 2, band.floorY + band.bandH / 2, 0); uOffset: comp.index * 0.29 }
                        Upright { visible: !comp.modelData.last; w: library.upright + 1.0; h: band.bandH; d: 1.0; position: Qt.vector3d(comp.modelData.x0 + comp.modelData.w + library.upright / 2, band.floorY + band.bandH / 2, library.depth / 2 + 0.5); uOffset: comp.index * 0.41 + 0.3 }
                        Repeater3D {
                            model: comp.modelData.rows
                            delegate: Node {
                                id: shelfRow
                                required property var modelData
                                required property int index
                                readonly property real floorY: modelData.floorY
                                // an inner shelf inside a tall compartment: thinner and set back, no lip
                                WoodBox { visible: !shelfRow.modelData.bottom; size: Qt.vector3d(comp.modelData.w, library.shelfT, library.depth - 3); position: Qt.vector3d(comp.modelData.x0 + comp.modelData.w / 2, shelfRow.floorY - library.shelfT / 2, -1.5); uOffset: comp.index * 0.23 + shelfRow.index * 0.37 }
                                LampStrip { len: comp.modelData.w - 3; position: Qt.vector3d(comp.modelData.x0 + comp.modelData.w / 2, shelfRow.floorY + library.levelH - 0.4, shelfRow.index === 0 ? library.depth / 2 - 1.2 : library.depth / 2 - 4.2) }
                                Repeater3D {
                                    model: shelfRow.modelData.books
                                    delegate: Node {
                                        id: slot
                                        required property var modelData
                                        readonly property real pivotZ: library.backFront + library.bookH * Math.sin(library.lean * Math.PI / 180) + 0.25
                                        Model {
                                            source: "#Rectangle"; eulerRotation.x: -90
                                            position: Qt.vector3d(slot.modelData.x + 0.6, shelfRow.floorY + 0.06, slot.pivotZ + 1.4)
                                            scale: Qt.vector3d((slot.modelData.w + 6) / 100, 0.1, 1)
                                            castsShadows: false; receivesShadows: false
                                            materials: PrincipledMaterial { lighting: PrincipledMaterial.NoLighting; baseColor: "black"; baseColorMap: Texture { source: library.mat + "shadow.png" }
                                                opacity: 0.65; alphaMode: PrincipledMaterial.Blend; depthDrawMode: Material.NeverDepthDraw }
                                        }
                                        Book {
                                            w: slot.modelData.w
                                            src: library.fallbackCovers[String(slot.modelData.src || "")] ? ""
                                                : library.coverFiles[library.coverKey(slot.modelData.src)] || ""
                                            opening: slot.modelData.index === library.activeBookIndex
                                            position: Qt.vector3d(slot.modelData.x, shelfRow.floorY, slot.pivotZ)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    // Projection is invalidated by the camera and viewport, not by a timer.
    function project(x, y, z) {
        const sampled = camera.y + camera.z + scene.y + scene.width + scene.height
        return scene.mapFrom3DScene(Qt.vector3d(x, y, z))
    }

    readonly property var plates: layout.reduce((acc, band, bi) => acc.concat(
        band.comps.map(c => ({ title: c.title, x: c.x0 + c.w / 2, w: c.w - 6,
            y: band.floorY + band.bandH + (bi === 0 ? board / 2 : board / 2 + 0.25),
            z: depth / 2 + (bi === 0 ? 0.03 : 1.33), band: bi }))), [])

    Repeater {
        model: library.plates
        delegate: Item {
            id: plate
            required property var modelData
            required property int index
            objectName: "universeLibraryLabel_" + index
            readonly property string labelText: modelData.title
            // Size comes from the camera's scale, not from projecting two corners: it stays fixed
            // while scrolling, so the label's paper and text are not rebuilt every frame. Only the
            // centre is projected, which moves the label with the wall.
            readonly property real ppu: scene.height / (2 * Math.tan(13 * Math.PI / 180) * Math.max(1, camera.z - modelData.z))
            readonly property vector3d centre: library.project(modelData.x, modelData.y, modelData.z)
            width: Math.round(Math.max(0, modelData.w * ppu)); height: Math.round(Math.max(0, library.board * ppu))
            x: centre.x - width / 2; y: centre.y - height / 2 + scene.y
            visible: library.visibleBands.indexOf(modelData.band) >= 0 && width > 0 && height > 0
            // Off-screen labels hold nothing: their paper and text are built only when in view.
            Loader {
                anchors.centerIn: parent
                active: plate.visible
                sourceComponent: Item {
                    id: paper
                    readonly property real fullSize: Math.max(1, plate.height * 0.58)
                    TextMetrics {
                        id: textMetrics
                        text: plate.labelText.toUpperCase()
                        font.family: letters.name
                        font.bold: true
                        font.pixelSize: Math.max(1, paper.fullSize * 0.88)
                        font.letterSpacing: plate.height * .05
                    }
                    width: Math.min(plate.width, textMetrics.advanceWidth + plate.height * 1.1)
                    height: plate.height * 0.78
                    Rectangle { x: paper.height * 0.06; y: paper.height * 0.08; width: paper.width; height: paper.height; radius: 1; color: "#7a000000" }
                    Canvas {
                        anchors.fill: parent
                        onWidthChanged: requestPaint()
                        onHeightChanged: requestPaint()
                        onPaint: Parchment.label(getContext("2d"), width, height)
                    }
                    Text {
                        id: ink
                        anchors.fill: parent
                        anchors.leftMargin: paper.height * 0.29
                        anchors.rightMargin: paper.height * 0.29
                        readonly property real typeScale: Math.min(1, Math.max(.2,
                            (paper.width - paper.height * .58) / Math.max(1, textMetrics.advanceWidth)))
                        textFormat: Text.RichText
                        text: library.smallCapsHtml(plate.labelText, Math.max(1, Math.round(font.pixelSize * .80)))
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        font.family: letters.name
                        font.bold: true
                        font.pixelSize: Math.max(1, paper.fullSize * typeScale)
                        font.letterSpacing: plate.height * 0.05
                        color: "#2a1709"
                    }
                }
            }
        }
    }

    Repeater {
        model: library.plan.flatBooks
        delegate: Item {
            id: target
            required property var modelData
            required property int index
            readonly property var book: modelData
            objectName: "wizardingWork_" + book.id
            readonly property bool coverReady: cover.status === Image.Ready
            readonly property bool inViewport: inView && library.visibleHeight > 0
                && br.y + scene.y > library.scrollOffset
                && tl.y + scene.y < library.scrollOffset + library.visibleHeight
            // Only books on shelves in view are projected each frame; the rest sit still at zero size.
            readonly property bool inView: library.visibleBands.indexOf(book.band) >= 0
            readonly property vector3d tl: inView ? library.project(book.x-book.w/2, book.floorY+library.bookH*0.99,
                library.bookPivotZ+library.bookT-library.bookH*Math.sin(library.lean*Math.PI/180)) : Qt.vector3d(0, 0, 0)
            readonly property vector3d br: inView ? library.project(book.x+book.w/2, book.floorY,
                library.bookPivotZ+library.bookT) : Qt.vector3d(0, 0, 0)
            x: tl.x; y: tl.y+scene.y
            width: Math.round(Math.max(0, br.x-tl.x)); height: Math.round(Math.max(0, br.y-tl.y))
            visible: library.visibleHeight > 0 && height > 0 && tl.y < scene.height && br.y > 0
            Accessible.role: Accessible.Button
            Accessible.ignored: !library.presentationReady
            Accessible.name: book.entry.title || ""
            Accessible.onPressAction: library.activate(index)
            Image {
                id: cover
                objectName: target.objectName + "_art"
                visible: false
                width: 0; height: 0
                source: target.inView && !library.fallbackCovers[String(target.book.src || "")]
                    ? library.artwork(target.book.src) : ""
                sourceSize.width: 2
                asynchronous: true
                function updateCoverFile() {
                    if (status === Image.Ready) {
                        const file = library.textureFile(source)
                        library.setCoverFile(target.book.src, file)
                        library.coverFailed(target.book.src, !file)
                    } else if (status === Image.Error) {
                        library.setCoverFile(target.book.src, "")
                        library.coverFailed(target.book.src, true)
                    } else if (target.inView) {
                        library.coverFailed(target.book.src, false)
                    }
                }
                onStatusChanged: updateCoverFile()
                Component.onCompleted: updateCoverFile()
            }
            HoverHandler {
                enabled: library.presentationReady
                cursorShape: Qt.PointingHandCursor
                onHoveredChanged: {
                    if (hovered) library.hoveredBookIndex = target.index
                    else if (library.hoveredBookIndex === target.index) library.hoveredBookIndex = -1
                }
            }
            TapHandler {
                enabled: library.presentationReady
                onTapped: {
                    library.focusedBookIndex = target.index
                    library.keyboardActive = false
                    library.pointerActivating = true
                    library.forceActiveFocus(Qt.MouseFocusReason)
                    library.pointerActivating = false
                    library.activate(target.index)
                }
            }
            FocusRing {
                anchors.fill: parent
                radius: 2
                shown: library.activeFocus && library.keyboardActive && target.index === library.focusedBookIndex
            }
        }
    }
}
