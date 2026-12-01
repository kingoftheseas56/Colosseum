// THROWAWAY realism spike, round 3: the full Middle-earth wall with a tall compartment. Not product code.
import QtQuick
import QtQuick.Window
import QtQuick3D
import QtQuick3D.Helpers

Window {
    id: win
    width: __WINW__; height: __WINH__; visible: true; x: 0; y: 0; opacity: 0
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus | Qt.WindowTransparentForInput
    color: "black"

    // a band is one or more shelf rows sharing compartments; a compartment lists its rows of books
    readonly property var bands: __BANDS__
    readonly property string mat: "file:///D:/Colosseum-Universes-Master/qml/dexter/materials/"
    readonly property string outDir: "__OUT__"
    readonly property string woodDiff: "__WOODDIFF__"
    readonly property string woodRough: "__WOODROUGH__"
    readonly property string woodNorm: "__WOODNORM__"

    property color woodTint: "__WOODTINT__"
    property color backTint: "__BACKTINT__"
    property color lampColor: "__LAMP__"
    property real lampBrightness: __LAMPB__
    property real lampFade: __LAMPFADE__
    property real fillBrightness: __FILLB__
    property real exposureValue: __EXPOSURE__
    property real probeExp: __PROBE__

    readonly property real bookH: 23
    readonly property real bookT: 3.4
    readonly property real gap: __GAP__
    readonly property real pad: __PAD__
    readonly property real upright: 3
    readonly property real cheek: 5
    readonly property real board: __BOARD__
    readonly property real shelfT: 1.8
    readonly property real headroom: 12
    readonly property real depth: 30
    readonly property real plinth: 9
    readonly property real levelH: bookH + headroom
    readonly property real backFront: -depth / 2 + 1.6
    readonly property real lean: 8

    function bookW(b) { return bookH * b.aspect }
    function rowNatural(r) {
        var w = 0
        for (var i = 0; i < r.length; i++) w += bookW(r[i])
        return w + gap * Math.max(0, r.length - 1) + 2 * pad
    }
    function compNatural(c) { return Math.max.apply(null, c.map(rowNatural)) }
    function bandNatural(b) {
        var w = 0
        for (var i = 0; i < b.comps.length; i++) w += compNatural(b.comps[i])
        return w + upright * (b.comps.length - 1)
    }
    function bandHeight(b) { return b.rows * levelH + (b.rows - 1) * shelfT }
    readonly property real innerW: Math.max.apply(null, bands.map(bandNatural))
    readonly property real topY: {
        var y = plinth + board
        for (var i = 0; i < bands.length; i++) y += bandHeight(bands[i]) + board
        return y
    }
    readonly property var layout: {
        var out = []
        var floor = plinth + board
        for (var bi = bands.length - 1; bi >= 0; bi--) {
            var b = bands[bi]
            var h = bandHeight(b)
            var extra = (innerW - bandNatural(b)) / b.comps.length
            var x = -innerW / 2
            var comps = []
            for (var ci = 0; ci < b.comps.length; ci++) {
                var c = b.comps[ci]
                var w = compNatural(c) + extra
                var rows = []
                for (var ri = 0; ri < c.length; ri++) {
                    var row = c[ri]
                    var booksW = rowNatural(row) - 2 * pad
                    var bx = x + (w - booksW) / 2
                    var books = []
                    for (var k = 0; k < row.length; k++) {
                        var bw = bookW(row[k])
                        books.push({ x: bx + bw / 2, w: bw, src: row[k].src || "", sign: row[k].sign || "" })
                        bx += bw + gap
                    }
                    // row 0 is the top row of the band
                    rows.push({ floorY: floor + (b.rows - 1 - ri) * (levelH + shelfT), books: books, bottom: ri === c.length - 1 })
                }
                comps.push({ x0: x, w: w, rows: rows, last: ci === b.comps.length - 1, title: b.titles ? b.titles[ci] : "" })
                x += w + upright
            }
            out.unshift({ floorY: floor, bandH: h, comps: comps })
            floor += h + board
        }
        return out
    }

    component WoodBox: Model {
        id: wb
        property vector3d size: Qt.vector3d(10, 10, 10)
        property color tint: win.woodTint
        property real tile: __TILE__
        property real rough: __ROUGH__
        property real uOffset: 0
        source: "#Cube"
        scale: Qt.vector3d(size.x / 100, size.y / 100, size.z / 100)
        materials: PrincipledMaterial {
            baseColor: wb.tint
            baseColorMap: Texture { source: win.woodDiff; tilingModeHorizontal: Texture.Repeat; tilingModeVertical: Texture.Repeat; generateMipmaps: true; mipFilter: Texture.Linear; scaleU: wb.size.x / wb.tile; scaleV: Math.max(0.03, wb.size.y / wb.tile); positionU: wb.uOffset }
            roughnessMap: Texture { source: win.woodRough; tilingModeHorizontal: Texture.Repeat; tilingModeVertical: Texture.Repeat; generateMipmaps: true; mipFilter: Texture.Linear; scaleU: wb.size.x / wb.tile; scaleV: Math.max(0.03, wb.size.y / wb.tile); positionU: wb.uOffset }
            roughnessChannel: Material.R
            normalMap: Texture { source: win.woodNorm; tilingModeHorizontal: Texture.Repeat; tilingModeVertical: Texture.Repeat; generateMipmaps: true; mipFilter: Texture.Linear; scaleU: wb.size.x / wb.tile; scaleV: Math.max(0.03, wb.size.y / wb.tile); positionU: wb.uOffset }
            normalStrength: 0.5
            roughness: wb.rough
            metalness: 0
            specularAmount: 0.6
            clearcoatAmount: __CLEAR__
            clearcoatRoughnessAmount: __CLEARROUGH__
        }
    }
    component Upright: WoodBox {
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
        materials: PrincipledMaterial { baseColor: "black"; roughness: 1; specularAmount: 0; emissiveFactor: Qt.vector3d(__STRIP__) }
    }
    component Book: Node {
        id: bk
        property real w: 15
        property url src
        eulerRotation.x: -win.lean
        PrincipledMaterial { id: coverMat; baseColorMap: Texture { source: bk.src; generateMipmaps: true; mipFilter: Texture.Linear }
            roughness: __COVERROUGH__; specularAmount: __COVERSPEC__ }
        Model { source: "#Cube"; position: Qt.vector3d(0.12, win.bookH / 2, win.bookT / 2); scale: Qt.vector3d((bk.w - 0.4) / 100, (win.bookH - 0.5) / 100, (win.bookT - 0.42) / 100)
            materials: PrincipledMaterial { baseColor: "#e6dbc4"; baseColorMap: Texture { source: win.mat + "lining-ivory.jpg" }
            roughness: 0.9 } }
        Model { source: "#Cube"; position: Qt.vector3d(0, win.bookH / 2, win.bookT - 0.11); scale: Qt.vector3d(bk.w / 100, win.bookH / 100, 0.0022); materials: coverMat }
        Model { source: "#Cube"; position: Qt.vector3d(0, win.bookH / 2, 0.11); scale: Qt.vector3d(bk.w / 100, win.bookH / 100, 0.0022); materials: PrincipledMaterial { baseColor: "#231c18"; roughness: 0.6 } }
        Model { source: "#Cube"; position: Qt.vector3d(-bk.w / 2 + 0.16, win.bookH / 2, win.bookT / 2); scale: Qt.vector3d(0.0032, win.bookH / 100, win.bookT / 100); materials: coverMat }
    }

    FontLoader { id: letterFont; source: "__LETTERFONT__" }
    FontLoader { id: fraunces; source: "file:///D:/Colosseum-Universes-Master/assets/fonts/Fraunces-Regular.ttf" }

    // a category's title card: a framed placard standing in its own slot, so it never covers a book
    component Sign: Node {
        id: sg
        property real w: 16
        property string title
        eulerRotation.x: -win.lean
        WoodBox { size: Qt.vector3d(sg.w, win.bookH, 1.5); position: Qt.vector3d(0, win.bookH / 2, 0.75); tile: 40; uOffset: 0.37 }
        Model {
            source: "#Rectangle"
            position: Qt.vector3d(0, win.bookH / 2, 1.53)
            scale: Qt.vector3d((sg.w - 2.6) / 100, (win.bookH - 2.6) / 100, 1)
            materials: PrincipledMaterial {
                roughness: 0.88
                specularAmount: 0.15
                baseColorMap: Texture {
                    sourceItem: Rectangle {
                        width: 600
                        height: Math.round(600 * (win.bookH - 2.6) / (sg.w - 2.6))
                        color: "#c9b083"
                        Image { anchors.fill: parent; source: win.mat + "lining-ivory.jpg"; fillMode: Image.Tile; opacity: 0.28 }
                        // aged edges
                        Rectangle { anchors.fill: parent; color: "transparent"; border.color: "#5a4426"; border.width: 10; opacity: 0.35 }
                        Rectangle { anchors.fill: parent; anchors.margins: 10; color: "transparent"; border.color: "#5a4426"; border.width: 14; opacity: 0.18 }
                        // double rule
                        Rectangle { anchors.fill: parent; anchors.margins: 34; color: "transparent"; border.color: "#3e2c16"; border.width: 4 }
                        Rectangle { anchors.fill: parent; anchors.margins: 46; color: "transparent"; border.color: "#3e2c16"; border.width: 2 }
                        Text {
                            anchors.fill: parent
                            anchors.margins: 70
                            text: sg.title
                            wrapMode: Text.WordWrap
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            fontSizeMode: Text.Fit
                            minimumPixelSize: 34
                            font.pixelSize: 118
                            font.family: fraunces.name
                            font.weight: Font.DemiBold
                            font.capitalization: Font.AllUppercase
                            font.letterSpacing: 3
                            lineHeight: 1.02
                            color: "#24170a"
                        }
                    }
                }
            }
        }
    }

    Rectangle { anchors.fill: parent; gradient: Gradient { GradientStop { position: 0; color: "#16120f" } GradientStop { position: 0.55; color: "#0d0b09" } GradientStop { position: 1; color: "#050404" } } }

    View3D {
        id: view
        anchors.fill: parent
        camera: wide
        environment: ExtendedSceneEnvironment {
            backgroundMode: SceneEnvironment.Transparent
            antialiasingMode: SceneEnvironment.MSAA
            antialiasingQuality: SceneEnvironment.VeryHigh
            specularAAEnabled: true
            tonemapMode: SceneEnvironment.__TONEMAP__
            exposure: win.exposureValue
            aoEnabled: true
            aoStrength: __AO__
            aoDistance: 10
            aoSoftness: 50
            aoSampleRate: 4
            lightProbe: Texture { source: win.mat + "studio.png" }
            probeExposure: win.probeExp
            colorAdjustmentsEnabled: true
            adjustmentSaturation: __SAT__
            adjustmentContrast: __CONTRAST__
            vignetteEnabled: true
            vignetteStrength: 2.5
            vignetteRadius: 0.4
        }

        readonly property real fitDist: Math.max((win.topY + 16) / (2 * Math.tan(13 * Math.PI / 180)),
                                                 (win.innerW + 2 * win.cheek + 24) / (2 * Math.tan(13 * Math.PI / 180) * win.width / win.height)) / 0.94
        readonly property real trueDist: (win.innerW + 2 * win.cheek + 6) * 1280 / 938 / (2 * Math.tan(13 * Math.PI / 180) * 16 / 9)
        readonly property real visibleH: 2 * view.trueDist * Math.tan(13 * Math.PI / 180)
        PerspectiveCamera { id: wide; fieldOfView: 26; position: Qt.vector3d(0, __TRUESCALE__ ? win.topY + 12 - view.visibleH / 2 + 4 : (win.topY + 10) / 2, __TRUESCALE__ ? view.trueDist : view.fitDist); clipNear: 5; clipFar: 4000 }
        readonly property var closeBand: { for (var i = 0; i < win.layout.length; i++) if (win.layout[i].bandH > win.levelH + 1) return win.layout[i]; return win.layout[win.layout.length - 1] }
        readonly property var closeComp: closeBand.comps[0]
        PerspectiveCamera { id: close; fieldOfView: __TRUESCALE__ ? 26 : 20
            position: __TRUESCALE__ ? Qt.vector3d(0, view.closeBand.floorY + view.closeBand.bandH / 2 + 3, view.trueDist)
                : Qt.vector3d(view.closeComp.x0 + view.closeComp.w / 2, view.closeBand.floorY + view.closeBand.bandH / 2 + 4, (view.closeBand.bandH + 14) / (2 * Math.tan(10 * Math.PI / 180)) + 15)
            eulerRotation.x: __TRUESCALE__ ? 0 : -1.5; clipNear: 5; clipFar: 4000 }

        DirectionalLight { eulerRotation: Qt.vector3d(-24, -18, 0); brightness: win.fillBrightness; color: "__FILLCOLOR__"; ambientColor: "#0a0705" }
        PointLight { position: Qt.vector3d(-230, win.topY + 140, 260); color: "__KEYCOLOR__"; brightness: __KEYB__; constantFade: 1; linearFade: 0; quadraticFade: 0.09; castsShadow: true; shadowMapQuality: Light.ShadowMapQualityHigh; softShadowQuality: Light.PCF16; shadowFactor: 40 }

        // carcass: stepped plinth, four-part cornice, cheeks with proud pilaster faces
        WoodBox { size: Qt.vector3d(win.innerW + 2 * win.cheek + 4, win.plinth - 2, win.depth + 4); position: Qt.vector3d(0, (win.plinth - 2) / 2, 2) }
        WoodBox { size: Qt.vector3d(win.innerW + 2 * win.cheek + 2, 2, win.depth + 2.5); position: Qt.vector3d(0, win.plinth - 1, 1.25); uOffset: 0.3 }
        WoodBox { size: Qt.vector3d(win.innerW + 2 * win.cheek + 1, 4.5, win.depth + 1.5); position: Qt.vector3d(0, win.topY + 2.25, 0.75); uOffset: 0.4 }
        WoodBox { size: Qt.vector3d(win.innerW + 2 * win.cheek + 4, 1.4, win.depth + 3.5); position: Qt.vector3d(0, win.topY + 5.2, 1.75); uOffset: 0.1 }
        WoodBox { size: Qt.vector3d(win.innerW + 2 * win.cheek + 8, 2.6, win.depth + 7); position: Qt.vector3d(0, win.topY + 7.2, 3.5); uOffset: 0.6 }
        WoodBox { size: Qt.vector3d(win.innerW + 2 * win.cheek + 10, 1.0, win.depth + 8.5); position: Qt.vector3d(0, win.topY + 9.0, 4.25); uOffset: 0.8 }
        Upright { w: win.cheek; h: win.topY - win.plinth; d: win.depth + 1; position: Qt.vector3d(-(win.innerW + win.cheek) / 2, (win.topY + win.plinth) / 2, 0.5) }
        Upright { w: win.cheek; h: win.topY - win.plinth; d: win.depth + 1; position: Qt.vector3d((win.innerW + win.cheek) / 2, (win.topY + win.plinth) / 2, 0.5); uOffset: 0.55 }
        Upright { w: win.cheek + 1.6; h: win.topY - win.plinth; d: 1.4; position: Qt.vector3d(-(win.innerW + win.cheek) / 2, (win.topY + win.plinth) / 2, win.depth / 2 + 1.2); uOffset: 0.2 }
        Upright { w: win.cheek + 1.6; h: win.topY - win.plinth; d: 1.4; position: Qt.vector3d((win.innerW + win.cheek) / 2, (win.topY + win.plinth) / 2, win.depth / 2 + 1.2); uOffset: 0.7 }
        // the top board over the highest band
        WoodBox { size: Qt.vector3d(win.innerW, win.board, win.depth); position: Qt.vector3d(0, win.topY - win.board / 2, 0); uOffset: 0.66 }

        Repeater3D {
            model: win.layout
            delegate: Node {
                id: band
                required property var modelData
                required property int index
                readonly property real floorY: modelData.floorY
                readonly property real bandH: modelData.bandH
                // structural rail under the band, with a display lip
                WoodBox { size: Qt.vector3d(win.innerW, win.board, win.depth); position: Qt.vector3d(0, band.floorY - win.board / 2, 0); uOffset: band.index * 0.31 }
                WoodBox { size: Qt.vector3d(win.innerW, win.board + 0.5, 1.3); position: Qt.vector3d(0, band.floorY - win.board / 2 + 0.25, win.depth / 2 + 0.65); uOffset: band.index * 0.19 + 0.5 }
                // back wall: dark backing + vertical planks with hairline gaps
                Model { source: "#Cube"; scale: Qt.vector3d(win.innerW / 100, band.bandH / 100, 0.006); position: Qt.vector3d(0, band.floorY + band.bandH / 2, -win.depth / 2 - 0.3); materials: PrincipledMaterial { baseColor: "#0c0806"; roughness: 1 } }
                Repeater3D {
                    model: Math.ceil(win.innerW / 11.25)
                    delegate: Upright {
                        required property int index
                        w: 11; h: band.bandH; d: 1.6; tint: win.backTint
                        uOffset: (index * 0.377 + band.index * 0.21) % 1
                        position: Qt.vector3d(-win.innerW / 2 + 5.5 + index * 11.25, band.floorY + band.bandH / 2, -win.depth / 2 + 0.8)
                    }
                }
                Repeater3D {
                    model: band.modelData.comps
                    delegate: Node {
                        id: comp
                        required property var modelData
                        required property int index
                        Model {
                            visible: comp.modelData.title !== "" && __LETTERING__
                            source: "#Rectangle"
                            readonly property real plateW: comp.modelData.w - 6
                            readonly property real plateH: win.board + 0.2
                            position: Qt.vector3d(comp.modelData.x0 + comp.modelData.w / 2, band.floorY + band.bandH + (band.index === 0 ? win.board / 2 : win.board / 2 + 0.25), band.index === 0 ? win.depth / 2 + 0.03 : win.depth / 2 + 1.33)
                            scale: Qt.vector3d(plateW / 100, plateH / 100, 1)
                            castsShadows: false
                            materials: PrincipledMaterial {
                                alphaMode: PrincipledMaterial.Blend
                                metalness: __GILTMETAL__
                                roughness: 0.38
                                specularAmount: 0.8
                                opacityMap: baseColorMap
                                opacityChannel: Material.A
                                emissiveMap: baseColorMap
                                emissiveFactor: Qt.vector3d(__GILTGLOW__)
                                baseColorMap: Texture {
                                    sourceItem: Item {
                                        width: 2048
                                        height: Math.round(2048 * (win.board + 0.2) / Math.max(10, comp.modelData.w - 6))
                                        Text {
                                            anchors.fill: parent
                                            anchors.leftMargin: parent.height * __SHX__
                                            anchors.rightMargin: -parent.height * __SHX__
                                            anchors.topMargin: parent.height * (0.08 + __SHY__)
                                            anchors.bottomMargin: parent.height * (0.08 - __SHY__)
                                            text: comp.modelData.title
                                            horizontalAlignment: Text.AlignHCenter
                                            verticalAlignment: Text.AlignVCenter
                                            fontSizeMode: Text.Fit
                                            minimumPixelSize: 10
                                            font.pixelSize: parent.height * __LETTERSIZE__
                                            font.family: letterFont.name
                                            font.weight: __LETTERWEIGHT__
                                            font.capitalization: __LETTERCAPS__
                                            font.letterSpacing: parent.height * 0.06
                                            color: "__LETTERSHADOW__"
                                            style: Text.Outline
                                            styleColor: "__LETTERSHADOW__"
                                        }
                                        Text {
                                            anchors.fill: parent
                                            anchors.topMargin: parent.height * 0.08
                                            anchors.bottomMargin: parent.height * 0.08
                                            text: comp.modelData.title
                                            horizontalAlignment: Text.AlignHCenter
                                            verticalAlignment: Text.AlignVCenter
                                            fontSizeMode: Text.Fit
                                            minimumPixelSize: 10
                                            font.pixelSize: parent.height * __LETTERSIZE__
                                            font.family: letterFont.name
                                            font.weight: __LETTERWEIGHT__
                                            font.capitalization: __LETTERCAPS__
                                            font.letterSpacing: parent.height * 0.06
                                            color: "__GILT__"
                                        }
                                    }
                                }
                            }
                        }
                        Upright { visible: !comp.modelData.last; w: win.upright; h: band.bandH; d: win.depth; position: Qt.vector3d(comp.modelData.x0 + comp.modelData.w + win.upright / 2, band.floorY + band.bandH / 2, 0); uOffset: comp.index * 0.29 }
                        Upright { visible: !comp.modelData.last; w: win.upright + 1.0; h: band.bandH; d: 1.0; position: Qt.vector3d(comp.modelData.x0 + comp.modelData.w + win.upright / 2, band.floorY + band.bandH / 2, win.depth / 2 + 0.5); uOffset: comp.index * 0.41 + 0.3 }
                        Repeater3D {
                            model: comp.modelData.rows
                            delegate: Node {
                                id: shelfRow
                                required property var modelData
                                required property int index
                                readonly property real floorY: modelData.floorY
                                // an inner shelf inside a tall compartment: thinner and set back, no lip
                                WoodBox { visible: !shelfRow.modelData.bottom; size: Qt.vector3d(comp.modelData.w, win.shelfT, win.depth - 3); position: Qt.vector3d(comp.modelData.x0 + comp.modelData.w / 2, shelfRow.floorY - win.shelfT / 2, -1.5); uOffset: comp.index * 0.23 + shelfRow.index * 0.37 }
                                LampStrip { len: comp.modelData.w - 3; position: Qt.vector3d(comp.modelData.x0 + comp.modelData.w / 2, shelfRow.floorY + win.levelH - 0.4, shelfRow.index === 0 ? win.depth / 2 - 1.2 : win.depth / 2 - 4.2) }
                                Repeater3D {
                                    model: Math.max(1, Math.round(comp.modelData.w / __SPACING__))
                                    delegate: SpotLight {
                                        required property int index
                                        visible: band.index >= __LIGHTLO__ && band.index <= __LIGHTHI__
                                        readonly property int n: Math.max(1, Math.round(comp.modelData.w / __SPACING__))
                                        position: Qt.vector3d(comp.modelData.x0 + comp.modelData.w * (index + 0.5) / n, shelfRow.floorY + win.levelH - 0.6, win.depth / 2 - 2.2)
                                        eulerRotation.x: -__LAMPTILT__
                                        color: win.lampColor
                                        brightness: win.lampBrightness
                                        constantFade: 1
                                        linearFade: 0
                                        quadraticFade: win.lampFade
                                        coneAngle: __CONE__
                                        innerConeAngle: __INNER__
                                        castsShadow: true
                                        shadowMapQuality: Light.ShadowMapQualityHigh
                                        softShadowQuality: Light.PCF16
                                        shadowFactor: 70
                                        shadowBias: 2
                                    }
                                }
                                Repeater3D {
                                    model: shelfRow.modelData.books
                                    delegate: Node {
                                        id: slot
                                        required property var modelData
                                        readonly property real pivotZ: win.backFront + win.bookH * Math.sin(win.lean * Math.PI / 180) + 0.25
                                        Model {
                                            source: "#Rectangle"; eulerRotation.x: -90
                                            position: Qt.vector3d(slot.modelData.x + 0.6, shelfRow.floorY + 0.06, slot.pivotZ + 1.4)
                                            scale: Qt.vector3d((slot.modelData.w + 6) / 100, 0.1, 1)
                                            castsShadows: false; receivesShadows: false
                                            materials: PrincipledMaterial { lighting: PrincipledMaterial.NoLighting; baseColor: "black"; baseColorMap: Texture { source: win.mat + "shadow.png" }
                                                opacity: __CONTACT__; alphaMode: PrincipledMaterial.Blend; depthDrawMode: Material.NeverDepthDraw }
                                        }
                                        Book { visible: !slot.modelData.sign; w: slot.modelData.w; src: slot.modelData.src; position: Qt.vector3d(slot.modelData.x, shelfRow.floorY, slot.pivotZ) }
                                        Sign { visible: !!slot.modelData.sign; w: slot.modelData.w; title: slot.modelData.sign; position: Qt.vector3d(slot.modelData.x, shelfRow.floorY, slot.pivotZ) }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    property var letterItems: []
    function computeLetters() {
        if (!__OVERLAY__) return
        var items = []
        for (var bi = 0; bi < win.layout.length; bi++) {
            var b = win.layout[bi]
            for (var ci = 0; ci < b.comps.length; ci++) {
                var c = b.comps[ci]
                if (!c.title) continue
                var yC = b.floorY + b.bandH + (bi === 0 ? win.board / 2 : win.board / 2 + 0.25)
                var zC = bi === 0 ? win.depth / 2 + 0.03 : win.depth / 2 + 1.33
                var pw = c.w - 6, ph = win.board + 0.2
                var p1 = view.mapFrom3DScene(Qt.vector3d(c.x0 + c.w / 2 - pw / 2, yC + ph / 2, zC))
                var p2 = view.mapFrom3DScene(Qt.vector3d(c.x0 + c.w / 2 + pw / 2, yC - ph / 2, zC))
                items.push({ x: p1.x, y: p1.y, w: p2.x - p1.x, h: p2.y - p1.y, title: c.title })
            }
        }
        win.letterItems = items
    }
    Repeater {
        model: win.letterItems
        delegate: Item {
            id: plate
            required property var modelData
            x: modelData.x; y: modelData.y; width: modelData.w; height: modelData.h
            visible: __PAPER__ || true
            TextMetrics { id: tm; font: ink.font; text: plate.modelData.title }
            // a small aged-paper label, painted with the dock world map's parchment recipe
            Item {
                id: label
                readonly property real padX: plate.height * 0.55
                height: plate.height * __PAPERH__
                width: Math.min(plate.width, tm.advanceWidth + 2 * padX)
                anchors.centerIn: parent
                Rectangle { x: plate.height * 0.06; y: plate.height * 0.08; width: parent.width; height: parent.height; radius: 1; color: "#7a000000" }
                Canvas {
                    id: paper
                    anchors.fill: parent
                    function randomFrom(seed) { return () => { seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0; return seed / 4294967296 } }
                    onPaint: {
                        const ctx = getContext("2d"); ctx.reset()
                        const W = width, H = height
                        const random = randomFrom(Math.round(W * 7 + H))
                        const base = ctx.createLinearGradient(0, 0, W, H)
                        base.addColorStop(0, "#f4dfae"); base.addColorStop(0.35, "#ecd39d")
                        base.addColorStop(0.62, "#e2c084"); base.addColorStop(1, "#d8b276")
                        ctx.fillStyle = base; ctx.fillRect(0, 0, W, H)
                        for (let i = 0; i < 40; ++i) {
                            const x = random() * W, y = random() * H, r = H * (0.3 + random() * 1.2)
                            const g = ctx.createRadialGradient(x, y, 0, x, y, r)
                            g.addColorStop(0, i % 3 === 0 ? "#227a4a1a" : "#30fff4d6"); g.addColorStop(1, "transparent")
                            ctx.fillStyle = g; ctx.fillRect(x - r, y - r, r * 2, r * 2)
                        }
                        for (let i = 0; i < Math.round(W / 6); ++i) {
                            let x = random() * W, y = random() * H
                            const a = (random() - 0.5) * 0.7
                            ctx.beginPath(); ctx.moveTo(x, y)
                            for (let j = 0; j < 6; ++j) { x += Math.cos(a + (random() - 0.5) * 1.2) * 3; y += Math.sin(a + (random() - 0.5) * 1.2) * 3; ctx.lineTo(x, y) }
                            ctx.strokeStyle = "#1a7a4a22"; ctx.lineWidth = 0.6; ctx.stroke()
                        }
                        // aged, slightly burnt edges like the East Blue atlas
                        const edge = Math.min(H * 0.45, W * 0.2)
                        const sides = [[0, 0, edge, 0], [W, 0, W - edge, 0], [0, 0, 0, edge * 0.8], [0, H, 0, H - edge * 0.8]]
                        for (const sd of sides) {
                            const g = ctx.createLinearGradient(sd[0], sd[1], sd[2], sd[3])
                            g.addColorStop(0, "#9a6b3a26"); g.addColorStop(0.25, "#5a8a5a2e"); g.addColorStop(1, "transparent")
                            ctx.fillStyle = g; ctx.fillRect(0, 0, W, H)
                        }
                        ctx.strokeStyle = "#8a5a2a3a"; ctx.lineWidth = 1; ctx.strokeRect(0.5, 0.5, W - 1, H - 1)
                    }
                    onWidthChanged: requestPaint(); onHeightChanged: requestPaint()
                }
                Text {
                    id: ink
                    anchors.centerIn: parent
                    text: plate.modelData.title
                    font.family: letterFont.name
                    font.weight: __LETTERWEIGHT__
                    font.pixelSize: plate.height * __INKSIZE__
                    font.capitalization: __LETTERCAPS__
                    font.letterSpacing: plate.height * 0.05
                    color: "__INK__"
                }
            }
        }
    }

    property int step: 0
    Timer {
        id: shoot
        interval: 4500
        running: true
        onTriggered: {
            if (win.step === 0) {
                win.contentItem.grabToImage(function (r) {
                    r.saveToFile(win.outDir + "/wide.png")
                    view.camera = close
                    win.letterItems = []
                    Qt.callLater(win.computeLetters)
                    win.step = 1
                    shoot.interval = 2500
                    shoot.start()
                })
            } else {
                win.contentItem.grabToImage(function (r) { r.saveToFile(win.outDir + "/close.png"); Qt.quit() })
            }
        }
    }
    Component.onCompleted: console.log("innerW", innerW.toFixed(1), "topY", topY.toFixed(1))
    Timer { interval: 1500; running: true; onTriggered: {
        win.computeLetters()
        var s = __SPLIT__
        if (s > 0 && s < win.layout.length) {
            var p = view.mapFrom3DScene(Qt.vector3d(0, win.layout[s - 1].floorY - win.board / 2, win.depth / 2))
            console.log("SPLITY", p.y.toFixed(2), "H", win.height)
        }
    } }
}
