import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import ".."
import "VinylCardPresentation.js" as Presentation

// The caller supplies complete chart/pool groups and owns all actions and replacement.
Item {
    id: hero
    objectName: "vinylHero"
    property var slides: []
    property alias slideIndex: carousel.index
    readonly property int slideCount: carousel.slides.length
    readonly property var currentSlide: carouselData[slideIndex] || ({})
    readonly property string slideKind: String(currentSlide.kind || "")
    readonly property string itemId: String(currentSlide.item && currentSlide.item.id || "")
    readonly property bool hovered: hover.hovered
    property var carouselSlides: []
    property string selectedKind: ""
    property bool replacingSlides: false
    property int modelRevision: 0
    readonly property bool narrowPortrait: Window.window?.narrowPortrait === true
    readonly property bool narrow: narrowPortrait || width < 760
    // The same four ranked rows as the desktop Home hero (which is 260px high).
    readonly property real portraitRowHeight: (260 - 48 - 32) / 4
    // Two title lines, the artist, the primary control, and the two 5px gaps.
    readonly property real portraitLeadHeight: Math.max(2 * Math.ceil(portraitTitleMetrics.lineSpacing) + 61,
        Math.min(132, width * 0.27))
    readonly property int portraitSideCount: Math.min(4, (currentSlide.sideItems || []).length)
    readonly property bool compact: !narrow && height<160
    property bool componentReady: false
    implicitHeight: narrowPortrait ? 16 + portraitLeadHeight
        + (portraitSideCount ? 14 + 16 + portraitSideCount * portraitRowHeight + (portraitSideCount - 1) * 2 : 0)
        + (slideCount > 1 ? 36 : 16)
        : narrow ? (width < 480 ? 440 : 390) : 300
    signal playRequested(var item)
    signal radioRequested(var item)
    signal openRequested(var item)
    signal saveRequested(var item)
    signal hideRequested(var item)

    // Charts carry catalogue identities; personalized picks can carry only a
    // YouTube Music recommendation identity. Resolve both on the existing art
    // lane without modifying the ranked cards or their action destinations.
    property var session: null
    readonly property var artSource: session ? session.source || null : null
    readonly property int artGeneration: session ? session.profileGeneration || 0 : 0
    readonly property bool artActive: visible && !!artSource && session.profileActive !== false && !session.shuttingDown
    property var resolvedArt: ({})
    property var artRequest: null
    property double artDeadline: 0
    property var crateItems: []
    readonly property var missingArt: {
        var cards = new Map();
        for (var slide of slides) {
            for (var item of [slide.item].concat(slide.sideItems || [])) {
                if (!item || existingArt(item)) continue;
                var card = artIdentity(item);
                if (card && resolvedArt[card.id] === undefined) cards.set(card.id, card);
            }
        }
        for (var entry of crateItems) {
            if (!entry || existingArt(entry)) continue;
            var identity = artIdentity(entry);
            if (identity && resolvedArt[identity.id] === undefined) cards.set(identity.id, identity);
        }
        return Array.from(cards.values()).slice(0, 12);
    }
    readonly property string missingArtKey: missingArt.map(card => card.id).join("|")
    function selectCard(item) {
        if (Presentation.kind(item) === "songs") playRequested(item);
        else openRequested(item);
    }

    function existingArt(item) {
        var card = item.catalogueItem || {};
        var record = item.record || (item.song || {}).album || {};
        return item.cover || item.image || card.cover || card.image || record.cover || record.image || "";
    }
    function artIdentity(item) {
        var card = item.catalogueItem;
        if (card && ["lastfm", "apple-music", "listenbrainz", "youtube-music"].includes(card.source))
            return card;
        if (item.provider !== "youtube-music") return null;
        var kind = Presentation.kind(item), providerId = String(item.providerId || "");
        var pattern = kind === "albums" ? /^[A-Za-z0-9_-]{1,160}$/ : kind === "songs" ? /^[A-Za-z0-9_-]{11}$/
            : kind === "artists" ? /^UC[A-Za-z0-9_-]{22}$/ : null;
        if (!pattern || !pattern.test(providerId) || !item.title) return null;
        var prefix = kind === "songs" ? "track" : kind.slice(0, -1);
        var credit = item.artist || ((item.artistRefs || [])[0] || {}).name
            || (item.relation === "own-release" ? (item.seedArtistRef || {}).name : "")
            || Presentation.artist(item);
        return {id:"ytm:" + prefix + ":" + providerId, source:item.provider, providerId:providerId,
            kind:kind, title:String(item.title).slice(0, 600), artist:String(credit || "").slice(0, 600),
            album:String(item.albumTitle || "").slice(0, 600)};
    }
    onMissingArtKeyChanged: artDeadline = Date.now() + 180000
    onArtActiveChanged: if (artActive) artDeadline = Date.now() + 180000; else cancelArt()
    onArtSourceChanged: resetArt()
    onArtGenerationChanged: resetArt()
    Component.onDestruction: cancelArt()

    function cancelArt() {
        var request = artRequest;
        artRequest = null;
        if (request) request.source.cancel("home-hero-art");
    }
    function resetArt() {
        cancelArt();
        resolvedArt = ({});
        artDeadline = Date.now() + 180000;
    }
    Timer {
        interval: 1200
        repeat: true
        triggeredOnStart: true
        running: hero.artActive && hero.artDeadline > 0 && hero.missingArtKey !== ""
        onTriggered: {
            if (hero.artRequest) return;
            if (Date.now() >= hero.artDeadline) { hero.artDeadline = 0; return; }
            var cards = hero.missingArt;
            var id = hero.artSource.request("home-hero-art", "resolveCatalogueArt", "hero", {items:cards});
            if (id >= 0) hero.artRequest = {id:id, source:hero.artSource, cards:cards};
        }
    }
    Connections {
        target: hero.artSource
        ignoreUnknownSignals: true
        function onCompleted(lane, id, data, error) {
            var request = hero.artRequest;
            if (lane !== "home-hero-art" || !request || request.id !== id) return;
            hero.artRequest = null;
            if (error || !data || data.version !== 1 || !data.covers || !data.settled || !data.settled.length) return;
            var settled = new Set(Array.from(data.settled));
            var next = Object.assign({}, hero.resolvedArt);
            for (var card of request.cards) {
                if (!settled.has(card.id)) continue;
                var cover = data.covers[card.id];
                next[card.id] = typeof cover === "string" ? cover : "";
            }
            hero.resolvedArt = next;
        }
    }
    function artwork(item) {
        if (!item) return "";
        var cover = existingArt(item);
        if (cover) return String(cover);
        var card = artIdentity(item);
        return card ? resolvedArt[card.id] || "" : "";
    }
    // Title's byline: the artist, for songs and albums only. An artist slide's own
    // name is the title, so it has no byline.
    function artistLine(slide) {
        var item = slide.item || {};
        return Presentation.kind(item) === "artists" ? "" : String(Presentation.artist(item) || "");
    }
    function sideSubtitle(item) {
        return Presentation.kind(item) === "artists" ? "" : String(Presentation.artist(item) || "");
    }
    function play(item) {
        if (Presentation.kind(item) === "artists") radioRequested(item);
        else playRequested(item);
    }
    // Icon-only controls. The first is the round gold primary; "Open" lives on the
    // artwork and title instead of a button.
    function actions(slide) {
        if (slide.kind === "topAlbum") return [
            {key:"Play", label:qsTr("Play album"), symbol:"play"}, {key:"Save", label:qsTr("Save"), symbol:"save"}];
        if (slide.kind === "topSong") return [
            {key:"Play", label:qsTr("Play song"), symbol:"play"}, {key:"Radio", label:qsTr("Start radio"), symbol:"shuffle"}];
        if (slide.kind === "topArtist") return [
            {key:"Radio", label:qsTr("Artist radio"), symbol:"play"}];
        return [{key:"Play", label:qsTr("Play"), symbol:"play"}, {key:"NotForMe", label:qsTr("Not for me"), symbol:"cancel"}];
    }
    function act(key, item) {
        if (key === "Play") play(item);
        else if (key === "Radio") radioRequested(item);
        else if (key === "Open") openRequested(item);
        else if (key === "Save") saveRequested(item);
        else if (key === "NotForMe") hideRequested(item);
    }
    property string slidesSignature: ""
    // Full slide content. Delegates read it by index, so a republish with the
    // same number of slides updates them in place: swapping the SwipeView's
    // Repeater model can leave slides stacked over each other after a hide or
    // resize (blank or half-shifted hero).
    property var carouselData: []
    function pickIndex(list, id, kind, fallback) {
        var i;
        for (i = 0; id && i < list.length; ++i) if (list[i].id === id) return i;
        for (i = 0; kind && i < list.length; ++i) if (list[i].kind === kind) return i;
        return Math.max(0, Math.min(fallback, list.length - 1));
    }
    function syncSlides() {
        var incoming = slides.map(function(slide) {
            return Object.assign({id:String(slide.item && slide.item.id || "")}, slide);
        });
        // Live Home republishes on every pool rebuild; most carry identical slides.
        var signature = JSON.stringify(incoming);
        if (!replacingSlides && signature === slidesSignature) return;
        slidesSignature = signature;
        var keepId = replacingSlides ? "" : itemId;
        var keepKind = replacingSlides ? selectedKind : slideKind;
        var keepIndex = Math.max(0, slideIndex);
        if (componentReady && !replacingSlides && incoming.length > 0
                && incoming.length === carouselSlides.length) {
            carouselData = incoming;
            // Keep the same item on screen, else the same group, else the same position.
            var same = pickIndex(incoming, keepId, keepKind, keepIndex);
            if (same !== slideIndex) carousel.index = same;
            selectedKind = slideKind;
            return;
        }
        selectedKind = keepKind;
        replacingSlides = true;
        var revision = ++modelRevision;
        carouselData = incoming;
        carouselSlides = incoming.map(function(slide) { return {id:slide.id, kind:slide.kind}; });
        Qt.callLater(function() {
            if (!hero || revision !== hero.modelRevision) return;
            carousel.index = hero.slideCount ? hero.pickIndex(incoming, keepId, hero.selectedKind, keepIndex) : -1;
            hero.replacingSlides = false;
            hero.selectedKind = hero.slideKind;
        });
    }
    onSlidesChanged: syncSlides()
    onSlideIndexChanged: {
        if (!componentReady || replacingSlides) return;
        selectedKind = slideKind;
        if (advance.running) advance.restart();
    }
    Component.onCompleted: { componentReady = true; syncSlides(); }
    Theme { id: theme }
    FontMetrics { id: portraitTitleMetrics; font.family: theme.display; font.pixelSize: 25 }
    HoverHandler { id: hover }
    Timer {
        id: advance
        objectName: "vinylHeroTimer"
        interval: 7000
        repeat: true
        running: hero.visible && hero.slideCount > 1 && !hero.hovered && !carousel.keyboardActionNavigation
        onTriggered: carousel.index = (carousel.index + 1) % hero.slideCount
    }
    FeaturedCarousel {
        id: carousel
        anchors.fill: parent
        slides: hero.carouselSlides
        ambientArtwork: hero.artwork(hero.currentSlide.item)
        slideDelegate: vinylSlide
        automationId: "vinylHeroCarousel"
        dotAutomationPrefix: "vinylHeroDot"
        dotsBottomMargin: hero.narrow ? 4 : 6.5
        dotsRightMargin: 16
        dotsLeftMargin: hero.narrowPortrait ? 16 : hero.narrow ? -1 : 19
        kicker: qsTr("Vinyl highlights")
        onPrimaryClicked: index => {
            const item = hero.carouselData[index]?.item
            if (item) hero.play(item)
        }
    }
    Component {
        id: vinylSlide
        Item {
            id: face
            required property var modelData
            required property int index
            readonly property bool current: index === hero.slideIndex
            readonly property var slideData: hero.carouselData[index] || modelData
            readonly property var item: slideData.item || ({})
            readonly property real edgeMargin: 30
            readonly property real mainHeight: hero.narrowPortrait ? 16 + hero.portraitLeadHeight
                : hero.narrow ? (hero.width < 480 ? 210 : 180) : height
            readonly property real artSize: hero.narrow ? Math.min(132, width * 0.27) : Math.min(236, height - 64)
            readonly property real sideWidth: hero.narrow ? width - 32 : Math.min(300, width * 0.28)
            readonly property bool desktopSideRows: hero.narrowPortrait || !hero.narrow
            readonly property real sideRowHeight: hero.narrowPortrait ? hero.portraitRowHeight
                : hero.narrow ? 30 : Math.max(30, Math.min(48, (height - 48 - 32) / 4))
            readonly property bool hasArt: hero.artwork(face.item).length > 0
            objectName: current ? "vinylHeroSlide" : "vinylHeroHiddenSlide_" + index
            function keyboardPrimaryAction() { return actionButtons.itemAt(0) }
            // Start at Play/Radio on Down. Left reaches the title and cover;
            // Right reaches the second button (if present), then the ranked picks.
            function keyboardActions() {
                const order = [coverOpen, titleOpen]
                for (let i = 0; i < actionButtons.count; ++i) {
                    const action = actionButtons.itemAt(i)
                    if (action) order.push(action)
                }
                for (let i = 0; i < sideRows.count; ++i) {
                    const action = sideRows.itemAt(i)
                    if (action) order.push(action)
                }
                return order
            }
            Rectangle {
                anchors.fill: parent; radius: hero.narrow ? 18 : 22
                border.color: theme.edge
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: "#1c2536" }
                    GradientStop { position: 0.5; color: "#2a2320" }
                    GradientStop { position: 1.0; color: "#0d151d" }
                }
            }
            Image {
                id: ownArt
                anchors.fill: parent
                source: hero.artwork(face.item)
                sourceSize.width: Math.min(1200, Math.ceil(width * 2))
                sourceSize.height: Math.min(800, Math.ceil(height * 2))
                asynchronous: true; cache: true; fillMode: Image.PreserveAspectCrop
                visible: false
            }
            Item {
                id: mask
                anchors.fill: parent; visible: false; layer.enabled: true
                Rectangle { anchors.fill: parent; radius: hero.narrow ? 18 : 22; color: "white" }
            }
            MultiEffect {
                anchors.fill: parent
                source: ownArt
                visible: ownArt.status === Image.Ready
                blurEnabled: true; blurMax: 38; blur: 1
                brightness: -0.45; saturation: 0.3
                autoPaddingEnabled: false
                maskEnabled: true; maskSource: mask
            }
            Rectangle {
                anchors.fill: parent; radius: hero.narrow ? 18 : 22
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: ownArt.status === Image.Ready ? "#4005060a" : "#00050609" }
                    GradientStop { position: 0.6; color: ownArt.status === Image.Ready ? "#8c05060a" : "#2005060a" }
                    GradientStop { position: 1.0; color: ownArt.status === Image.Ready ? "#bf05060a" : "#4005060a" }
                }
            }
            Rectangle {
                id: coverPlaceholder
                x: cover.x; y: cover.y; width: cover.width; height: cover.height
                radius: cover.radius
                visible: !face.hasArt
                border.width: 1; border.color: "#30ffffff"
                gradient: Gradient {
                    GradientStop { position: 0.0; color: "#2e3446" }
                    GradientStop { position: 1.0; color: "#14171f" }
                }
                Text {
                    anchors.centerIn: parent
                    text: String(face.item.title || "").charAt(0).toUpperCase() || "♪"
                    textFormat: Text.PlainText; color: "#55ffffff"
                    font.family: theme.display; font.pixelSize: Math.round(parent.width * 0.38)
                }
            }
            RectangularShadow {
                x: cover.x; y: cover.y; width: cover.width; height: cover.height
                radius: cover.radius; blur: 50; offset: Qt.vector2d(0,24); color: "#8c000000"
            }
            RoundedPosterImage {
                id: cover
                x: hero.narrow ? 16 : face.edgeMargin
                y: hero.narrowPortrait ? 16 + (hero.portraitLeadHeight - height) / 2
                    : hero.narrow ? 16 : (face.height-height)/2
                width: face.artSize; height: width
                sources: face.hasArt ? [hero.artwork(face.item)] : []
                radius: Presentation.kind(face.item) === "artists" ? width / 2 : (hero.narrow ? 8 : 14)
            }
            KeyboardAction {
                id: coverOpen
                objectName: face.current ? "vinylHeroOpenCover" : "vinylHeroHiddenOpenCover_" + face.index
                x: cover.x; y: cover.y; width: cover.width; height: cover.height
                pointerEnabled: true; focusOnPointer: false
                accessibleName: String(face.item.title || "")
                focusRadius: cover.radius
                onTriggered: hero.selectCard(face.item)
                Rectangle {
                    anchors.fill: parent; radius: cover.radius
                    color: "#18ffffff"; opacity: parent.hovered ? 1 : 0
                    border.width: 1; border.color: theme.gold
                    Behavior on opacity { NumberAnimation { duration: 120 } }
                }
            }
            Column {
                id: copy
                x: cover.x + cover.width + (hero.narrow ? 16 : face.edgeMargin)
                y: hero.narrowPortrait ? 16 + (hero.portraitLeadHeight - height) / 2
                    : hero.narrow ? 16 : Math.max(12, (face.height - height) / 2)
                width: Math.max(0,hero.narrow ? face.width - x - 16 : sidePanel.x - x - face.edgeMargin)
                spacing: hero.narrow ? 5 : 0
                KeyboardAction {
                    id: titleOpen
                    objectName: face.current ? "vinylHeroOpenTitle" : "vinylHeroHiddenOpenTitle_" + face.index
                    width: parent.width
                    height: hero.narrowPortrait ? leadTitle.implicitHeight
                        : hero.narrow ? (hero.width < 480 ? 56 : 38) : 46
                    pointerEnabled: true; focusOnPointer: false
                    accessibleName: String(face.item.title || "")
                    focusRadius: 6
                    onTriggered: hero.selectCard(face.item)
                    Text {
                        id: leadTitle
                        width: parent.width
                        height: hero.narrowPortrait ? implicitHeight : parent.height
                        text: String(face.item.title || "")
                        textFormat: Text.PlainText; color: titleOpen.hovered ? theme.gold : theme.ink
                        font.family: theme.display; font.pixelSize: hero.narrow ? 25 : 46; font.weight: Font.Normal; lineHeight:1
                        wrapMode: Text.WordWrap; maximumLineCount: hero.narrowPortrait || (hero.narrow && hero.width < 480) ? 2 : 1; elide: Text.ElideRight
                        verticalAlignment: Text.AlignVCenter
                    }
                }
                Item { width:1; height:6; visible:!hero.narrow && artistLine.visible }
                Text {
                    id: artistLine
                    objectName: face.current ? "vinylHeroArtist" : "vinylHeroHiddenArtist_" + face.index
                    width: parent.width; height: hero.narrow ? 17 : 18
                    text: hero.artistLine(face.slideData)
                    visible: text.length>0
                    textFormat: Text.PlainText; color: theme.inkDim
                    font.family: theme.ui; font.pixelSize: hero.narrow ? 12 : 13; elide: Text.ElideRight
                }
                Item { width: 1; height: 18; visible: !hero.narrow }
                Flow {
                    width: parent.width; spacing: hero.narrow ? 8 : 12
                    Repeater {
                        id: actionButtons
                        model: hero.actions(face.slideData)
                        delegate: KeyboardAction {
                            id: action
                            required property var modelData
                            required property int index
                            readonly property bool primary: index === 0
                            readonly property string tipText: modelData.label
                            readonly property bool saved: modelData.key === "Save" && (face.item.saved === true || face.item.inLibrary === true)
                            objectName: face.current ? "vinylHero" + modelData.key : "vinylHeroHiddenAction_" + face.index + "_" + modelData.key
                            width: primary ? (hero.narrow ? 34 : 44) : (modelData.key === "NotForMe" ? (hero.narrow ? 28 : 32) : (hero.narrow ? 30 : 40))
                            height: width
                            pointerEnabled: true; focusPrimary: primary
                            accessibleName: modelData.label
                            focusRadius: width / 2
                            ToolTip.text: tipText
                            ToolTip.visible: hovered
                            ToolTip.delay: 500
                            onTriggered: hero.act(modelData.key, face.item)
                            Rectangle {
                                anchors.fill: parent; radius: width / 2
                                color: action.primary ? (action.hovered ? Qt.lighter(theme.gold, 1.1) : theme.gold)
                                    : action.modelData.key === "NotForMe" ? (action.hovered ? "#14ffffff" : "transparent")
                                    : (action.hovered ? "#24ffffff" : "#14ffffff")
                                border.width: action.primary || action.modelData.key === "NotForMe" ? 0 : 1; border.color: theme.edge
                            }
                            VinylControlIcon {
                                anchors.centerIn: parent
                                width: action.primary ? 22 : action.modelData.key === "NotForMe" ? 16 : 20; height: width
                                symbol: action.saved ? "saved" : action.modelData.symbol
                                color: action.primary ? "#17120a" : action.saved ? theme.gold
                                    : action.modelData.key === "NotForMe" ? theme.inkDim : theme.ink
                            }
                        }
                    }
                }
            }
            Rectangle {
                id: sidePanel
                visible: face.desktopSideRows && (!hero.narrowPortrait || side.height > 0)
                x: hero.narrowPortrait ? 16 : face.width - face.edgeMargin - face.sideWidth
                y: hero.narrowPortrait ? face.mainHeight + 14 : 24
                width: face.sideWidth
                height: hero.narrowPortrait ? side.height + 16 : face.height - 48
                radius: 16; color: "#47000000"; border.width: 1; border.color: "#1affffff"
            }
            Column {
                id: side
                x: hero.narrowPortrait ? sidePanel.x + 10 : hero.narrow ? 16 : sidePanel.x + 16
                y: hero.narrowPortrait ? sidePanel.y + 8
                    : hero.narrow ? face.mainHeight + 12 : sidePanel.y + Math.max(16, (sidePanel.height - height) / 2)
                width: hero.narrowPortrait ? face.sideWidth - 20 : hero.narrow ? face.sideWidth : face.sideWidth - 32
                spacing: face.desktopSideRows ? 2 : 4
                Repeater {
                    id: sideRows
                    model: (face.slideData.sideItems || []).slice(0, 4)
                    delegate: KeyboardAction {
                        id: sideRow
                        required property var modelData
                        required property int index
                        readonly property var item: modelData
                        readonly property string subtitle: hero.sideSubtitle(item)
                        readonly property real coverSize: face.desktopSideRows ? Math.min(34, face.sideRowHeight - 8) : 28
                        readonly property real artX: !face.desktopSideRows ? 0 : face.slideData.kind === "forYou" ? 6 : 39
                        readonly property real textX: face.desktopSideRows ? artX + coverSize + 11 : 38
                        objectName: face.current ? "vinylHeroSideRow_" + index : "vinylHeroHiddenSideRow_" + face.index + "_" + index
                        width: side.width; height: face.sideRowHeight
                        pointerEnabled: true; focusRadius: face.desktopSideRows ? 9 : 5
                        accessibleName: String(item.title || "")
                        onTriggered: hero.selectCard(item)
                        Text {
                            visible: face.desktopSideRows && face.slideData.kind!=="forYou"
                            x: 6; width: 22; anchors.verticalCenter: parent.verticalCenter
                            text: sideRow.item.rank ? String(sideRow.item.rank) : ""
                            textFormat: Text.PlainText; color: theme.inkDimmer
                            font.family: theme.display; font.pixelSize: 17
                        }
                        RoundedPosterImage {
                            x: sideRow.artX; y: face.desktopSideRows ? (parent.height - height) / 2 : 1
                            width: sideRow.coverSize; height: width
                            sources: hero.artwork(sideRow.item) ? [hero.artwork(sideRow.item)] : []
                            radius: Presentation.kind(sideRow.item) === "artists" ? width / 2 : (face.desktopSideRows ? 6 : 3)
                        }
                        Text {
                            x: sideRow.textX; width: parent.width - x
                            y: sideRow.subtitle ? (face.desktopSideRows ? parent.height / 2 - 16 : 0) : (parent.height - height) / 2; height: 15
                            text: (!face.desktopSideRows && sideRow.item.rank ? "#" + sideRow.item.rank + " · " : "") + String(sideRow.item.title || "")
                            textFormat: Text.PlainText; color: theme.ink
                            font.family: theme.ui; font.pixelSize: 12; font.weight: Font.DemiBold; elide: Text.ElideRight
                        }
                        Text {
                            objectName: face.current ? "vinylHeroSideSubtitle_" + sideRow.index : "vinylHeroHiddenSideSubtitle_" + face.index + "_" + sideRow.index
                            x: sideRow.textX; y: face.desktopSideRows ? parent.height / 2 + 1 : 16; width: parent.width - x; height: 14
                            visible: text.length > 0
                            text: sideRow.subtitle
                            textFormat: Text.PlainText; color: face.desktopSideRows ? theme.inkDimmer : theme.inkDim
                            font.family: theme.ui; font.pixelSize: 10; elide: Text.ElideRight
                        }
                    }
                }
            }
        }
    }
}
