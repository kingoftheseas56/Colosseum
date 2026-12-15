import QtQuick
import ".."
import "../CatalogueVisualMetrics.js" as CatalogueMetrics
import "VinylCardPresentation.js" as Presentation

KeyboardAction {
    id: root
    focusOnPointer: false
    required property var worldData
    required property var item
    property var recommendationRow: null
    property Flickable pageFlick: null
    property Item exposureRail: null
    property Item backdrop: null
    property bool homePageVisible: false
    property int exposureRevision: 0
    // Explicit opt-in: Discover/Explore/Library and Spin retain the classic card.
    property bool bareHomeCard: false
    readonly property bool homeSquare: bareHomeCard && !wide && !songLine
    property bool compactCaption: false
    property bool showArtistKindLabel: false
    property var portraitCache: null
    readonly property url rememberedPortrait: portraitCache && presentationKind === "artists" && item.id
        ? portraitCache.lastGood(item.id) : ""
    property bool wide: false
    property bool songLine: false
    readonly property bool continueCard: item.kind === "resume"
    property real progress: {
        if (!continueCard) return -1;
        var session = worldData && worldData.session;
        // Only the active tile observes the clock; Home's row model stays stable.
        if (item.resumeCurrent && session) {
            var position = session.position, duration = session.duration;
            if (typeof position !== "number" || !Number.isFinite(position) || position < 0
                    || typeof duration !== "number" || !Number.isFinite(duration) || duration <= 0) return -1;
            var fraction = Math.min(1, position / duration);
            return item.resumeTrack > 0 && item.totalTracks >= item.resumeTrack
                ? (item.resumeTrack - 1 + fraction) / item.totalTracks : fraction;
        }
        return typeof item.progress === "number" && Number.isFinite(item.progress)
            && item.progress >= 0 ? Math.min(1, item.progress) : -1;
    }
    readonly property bool progressVisible: !songLine && !wide && progress >= 0
    property bool showPressFeedback: false
    property var artistRadioAction: null
    property var albumPlayAction: null
    property bool keyboardFocused: activeFocus
    property bool reducedMotion: !!(Window.window && Window.window["reducedMotion"] === true)
    readonly property bool albumPlayAvailable: !continueCard && presentationKind === "albums" && albumPlayAction !== null
    readonly property bool artistRadioAvailable: presentationKind === "artists" && artistRadioAction !== null
    readonly property bool pinAvailable: worldData && typeof worldData.pinCrateItem==="function"
        && typeof worldData.isCratePinned==="function" && !!item.id
        && ["songs","albums","artists","mixes","radio"].indexOf(presentationKind)>=0
    readonly property bool pinned: pinAvailable ? worldData.isCratePinned(item) : item.pinned === true
    readonly property bool feedbackAvailable: !!recommendationRow
        && (recommendationRow.recommendation === true
            || ((recommendationRow.key === "taste-artists" || recommendationRow.key === "saved-artists")
                && recommendationRow.kind === "artists"))
        && !!item && !!item.ref
        && worldData && typeof worldData.setRecommendationFeedback === "function"
        && typeof worldData.recommendationProfileGeneration === "function"
        && typeof worldData.recommendationArtistRef === "function"
    readonly property bool quickFeedbackAvailable: feedbackAvailable && recommendationRow.recommendation === true
    property var feedbackAction: quickFeedbackAvailable ? submitFeedback : null
    readonly property bool hasPlayControl: albumPlayAvailable || artistRadioAvailable
    readonly property bool engaged: hovered || keyboardFocused
    property bool catalogueOpenFailed: !!item && !!worldData && !!worldData.session
        && !!worldData.session.failedCatalogueOpenIds
        && worldData.session.failedCatalogueOpenIds[String((item.catalogueItem || item).id || "")] === true
    // A definitive no-match disables the pick. A failed request leaves it available for retry.
    readonly property bool markedUnavailable: !!item && !!worldData && !!worldData.session
        && !!worldData.session.unavailableCatalogueIds
        && worldData.session.unavailableCatalogueIds[String((item.catalogueItem || item).id || "")] === true
    readonly property bool itemUnavailable: !!item && (item.unavailable === true || markedUnavailable)
    readonly property bool primaryAvailable: item.available !== false && !itemUnavailable
    property bool hintDismissed: false
    onEngagedChanged: if (!engaged) hintDismissed = false
    Keys.onEscapePressed: event => {
        if (!hint.active) { event.accepted = false; return; }
        hintDismissed = true;
        event.accepted = true;
    }

    // A missing pinned item can still be unpinned, but never opened or played.
    enabled: primaryAvailable || (pinAvailable && pinned)
    contextEnabled: cardMenu.hasActions
    onContextRequested: cardMenu.popup(!hovered)
    showFocusFrame: false
    spaceActivates: albumPlayAvailable || artistRadioAvailable
    readonly property string reason: Presentation.reason(item)
    readonly property string presentationKind: continueCard ? (item.resumeKind || "songs") : Presentation.kind(item)
    readonly property bool centerArtistCaption: presentationKind === "artists" && !wide && !songLine && (homeSquare || !compactCaption)
    readonly property string artistText: Presentation.artist(item)
    readonly property string secondaryText: Presentation.secondary(item, artistText)
    readonly property string albumText: {
        var record = item.song && item.song.album || item.record || {};
        var name = String(item.albumTitle || record.title || "");
        return name === String(item.title || "") ? "" : name;
    }
    readonly property string songCredit: !albumText ? artistText
        : artistText ? qsTr("%1 · from %2").arg(artistText).arg(albumText)
        : qsTr("From %1").arg(albumText)
    readonly property bool opensPage: !continueCard && (presentationKind === "albums" || presentationKind === "artists")
    readonly property bool playing: presentationKind === "songs" && worldData
        && Presentation.isCurrentSong(item, worldData.session)
    readonly property string captionTitle: String(item.title || "")
    readonly property string captionDetail: itemUnavailable ? qsTr("Unavailable")
        : continueCard ? artistText
        : presentationKind === "artists" ? (compactCaption && reason ? reason : showArtistKindLabel ? qsTr("Artist") : "")
        : presentationKind === "mixes" ? String(item.subtitle || qsTr("Made for you"))
        : presentationKind === "radio" ? (item.subtitle && item.subtitle !== "Radio" ? String(item.subtitle) : "")
        : presentationKind === "albums" ? Presentation.albumDetail(item, artistText)
        : compactCaption ? songCredit : artistText || (presentationKind === "songs" ? "" : String(item.subtitle || ""))
    readonly property real captionTop: copy.y
    readonly property url artworkSource: worldData ? worldData.artwork(item.cover) : ""
    readonly property bool artworkSettled: !artworkSource.toString() || (!!art.item && art.item.artworkSettled === true)
    readonly property var mixArtworkSources: presentationKind === "mixes" && worldData
        ? (item.artworkCovers || []).slice(0, wide ? 3 : 4).map(cover => worldData.artwork(cover)) : []
    implicitWidth: wide ? 270 : 196
    implicitHeight: songLine ? 56 : wide ? 124 : (homeSquare
        ? width + 10 + CatalogueMetrics.gallery.titleMinHeight + 1 + 16
        : width + (compactCaption ? 50 : 55)) + (progressVisible ? 5 : 0)
    accessibleName: catalogueOpenFailed && primaryAvailable ? qsTr("Retry %1").arg(captionTitle)
        : captionTitle + (captionDetail ? ". " + captionDetail : "")
    accessibleDescription: secondaryText === captionDetail ? "" : secondaryText
    onTriggered: if(primaryAvailable && worldData) worldData.activate(item)

    VinylCardContextMenu {
        id: cardMenu
        feedbackAction: root.primaryAvailable ? root.feedbackAction : null
        pinAction: root.pinAvailable && (root.primaryAvailable || root.pinned)
            ? function(pinned) { root.worldData.pinCrateItem(root.item, pinned); } : null
        pinned: root.pinned
    }

    function scheduleExposureCheck() {
        if (exposure.item) exposure.item.restart();
    }
    function clipTo(bounds, clipItem) {
        var corner=clipItem.mapToItem(null,0,0);
        bounds.left=Math.max(bounds.left,corner.x);
        bounds.top=Math.max(bounds.top,corner.y);
        bounds.right=Math.min(bounds.right,corner.x+clipItem.width);
        bounds.bottom=Math.min(bounds.bottom,corner.y+clipItem.height);
    }
    function actuallyVisible() {
        if(!root.Window.window || !root.Window.window.visible
            || root.Window.window.visibility===Window.Minimized)return false;
        if(!homePageVisible || !root.visible || !pageFlick || !exposureRail
            || !pageFlick.visible || !exposureRail.visible || !recommendationRow
            || recommendationRow.recommendation !== true || !item || !item.ref)
            return false;
        var origin=root.mapToItem(null,0,0);
        var bounds={left:origin.x,top:origin.y,right:origin.x+root.width,bottom:origin.y+root.height};
        clipTo(bounds,pageFlick);
        clipTo(bounds,exposureRail);

        var ancestor=root.parent;
        while(ancestor) {
            if(ancestor.visible===false || Number(ancestor.opacity)<=0) return false;
            if(ancestor.clip) clipTo(bounds,ancestor);
            if(ancestor===pageFlick) break;
            ancestor=ancestor.parent;
        }
        return bounds.right>bounds.left && bounds.bottom>bounds.top;
    }
    function recordExposureIfVisible() {
        if(!feedbackAvailable || typeof worldData.recordVisibleRecommendation!=="function") return false;
        return worldData.recordVisibleRecommendation(recommendationRow,item,
            recommendationRow.profileGeneration,actuallyVisible());
    }
    function openRecommendationActions() {
        return feedbackAvailable && typeof worldData.requestRecommendationActions==="function"
            && worldData.requestRecommendationActions(item,recommendationRow);
    }
    function submitFeedback(action) {
        if(!quickFeedbackAvailable || ["like","hide"].indexOf(action)<0
            || Number(recommendationRow.profileGeneration)!==worldData.recommendationProfileGeneration()) return false;
        // A refused save leaves the card exactly as it was; no sentence reports it.
        return !!worldData.setRecommendationFeedback(item.ref,action,Number(recommendationRow.profileGeneration));
    }

    Theme { id: theme }
    Item {
        id: tile
        objectName: root.objectName + "_tile"
        anchors.fill: parent
        opacity: root.showPressFeedback && root.pressed ? 0.72 : 1
        transform: Translate {
            y: root.homeSquare && root.engaged ? -CatalogueMetrics.gallery.hoverLift : 0
            Behavior on y {
                enabled: root.homeSquare && !root.reducedMotion
                NumberAnimation { duration: CatalogueMetrics.gallery.hoverDuration; easing.type: Easing.OutCubic }
            }
        }

        Loader {
            active: root.songLine && root.engaged
            anchors.fill: parent
            sourceComponent: Rectangle {
                objectName: root.objectName + "_lineHighlight"
                radius: 10
                color: Qt.rgba(1, 1, 1, 0.06)
                border.width: root.keyboardFocused ? 1 : 0
                border.color: theme.gold
            }
        }
        Loader {
            id: art
            x: root.songLine ? 7 : 0
            y: root.songLine ? (tile.height - height) / 2 : 0
            width: root.songLine ? 44 : root.wide ? 124 : tile.width
            height: width
            // Mixes and stations: the original cassette/radio faces fill the square card (Hemanth 2026-11-28: self-contained).
            sourceComponent: root.wide ? listeningFace
                : !root.songLine && (root.presentationKind === "mixes" || root.presentationKind === "radio") ? listeningFace : squareArt
        }
        Component {
            id: squareArt
            VinylTileArt {
                objectName: root.objectName + "_cover"
                title: root.captionTitle
                artworkSource: root.rememberedPortrait.toString() ? root.rememberedPortrait : root.artworkSource
                artworkSources: root.mixArtworkSources
                circular: root.presentationKind === "artists" || root.item.round === true
                artworkPreviouslyReady: root.rememberedPortrait.toString().length > 0
                onArtworkReady: (source, decodeSize) => {
                    if (root.portraitCache && root.presentationKind === "artists" && root.item.id
                            && String(source) === String(artworkSource))
                        root.portraitCache.remember(root.item.id, source, decodeSize);
                }
                cornerRadius: root.songLine ? 6 : root.homeSquare ? CatalogueMetrics.gallery.posterRadius : 10
                surfaceColor: root.songLine ? theme.vaultSurfaceHi : circular ? theme.vaultSurface : "transparent"
            }
        }
        Component {
            id: listeningFace
            VinylListeningFace {
                objectName: root.objectName + "_cover"
                cassette: root.presentationKind === "mixes"
                title: root.captionTitle
                portrait: root.artworkSource
                covers: root.mixArtworkSources
                displayFont: theme.display
            }
        }
        Loader {
            active: !root.songLine && root.engaged
            anchors.fill: art
            sourceComponent: Rectangle {
                objectName: root.objectName + "_artRing"
                radius: root.wide || !art.item ? 10 : art.item.artRadius
                color: "transparent"
                border.width: 2
                border.color: root.keyboardFocused ? theme.gold : Qt.rgba(1, 1, 1, 0.5)
            }
        }
        Loader {
            active: root.catalogueOpenFailed && root.primaryAvailable
            x: art.x + Math.max(0, art.width - width - 5)
            y: art.y + 5
            width: 25
            height: width
            sourceComponent: VinylFeedbackBadge {
                revealed: true
                symbol: "retry"
                focusEnabled: false
                pointerEnabled: false
                Accessible.ignored: true
            }
        }
        Rectangle {
            objectName: root.objectName + "_progress"
            visible: root.progressVisible
            x: art.x; y: art.y + art.height + 2
            width: art.width; height: 3
            radius: 2
            color: Qt.rgba(1, 1, 1, 0.14)
            Rectangle {
                objectName: root.objectName + "_progressFill"
                width: parent.width * Math.max(0, Math.min(1, root.progress))
                height: parent.height; radius: 2; color: theme.gold
            }
        }
        Item {
            id: copy
            objectName: root.objectName + "_caption"
            x: root.songLine ? art.x + art.width + 12 : root.wide ? art.width + 16 : root.centerArtistCaption || root.homeSquare ? art.x : 2
            y: root.songLine ? 9 : root.wide ? 6 : art.height + (root.homeSquare ? 10 : root.compactCaption ? 6 : 7) + (root.progressVisible ? 5 : 0) // Crate: room under the tile (Hemanth 2026-11-28)
            width: root.centerArtistCaption || root.homeSquare ? art.width : Math.max(0, tile.width - x - (root.songLine ? 10 : root.wide ? 0 : 2))
            height: root.songLine ? 38 : root.wide ? tile.height - y - 12 : root.homeSquare ? CatalogueMetrics.gallery.titleMinHeight + 1 + 16 : root.compactCaption ? 42 : 48
            readonly property real hintInset: !root.wide && !root.songLine && hint.active ? hint.width + 6 : 0

            Loader {
                active: root.wide
                width: parent.width
                height: 12
                sourceComponent: Text {
                    text: root.presentationKind === "mixes" ? qsTr("MIX") : qsTr("((•)) STATION")
                    textFormat: Text.PlainText
                    color: theme.inkDim
                    font.family: theme.ui
                    font.pixelSize: 10
                    font.letterSpacing: 1.8
                    elide: Text.ElideRight
                    verticalAlignment: Text.AlignVCenter
                }
            }
            Text {
                objectName: root.objectName + "_captionTitle"
                y: root.wide ? 20 : 0
                width: parent.width
                height: root.songLine ? 20 : root.homeSquare ? CatalogueMetrics.gallery.titleMinHeight : 22
                text: root.captionTitle
                textFormat: Text.PlainText
                color: root.playing ? theme.gold : theme.ink
                font.family: root.homeSquare || root.songLine || root.compactCaption ? theme.ui : theme.display
                font.pixelSize: root.songLine ? 14 : root.homeSquare ? CatalogueMetrics.gallery.titlePixels : root.compactCaption ? 16 : 17
                font.weight: root.homeSquare ? Font.DemiBold : root.compactCaption ? Font.Bold : Font.Normal
                horizontalAlignment: root.centerArtistCaption ? Text.AlignHCenter : undefined
                wrapMode: root.homeSquare ? Text.WordWrap : Text.NoWrap
                maximumLineCount: root.homeSquare ? CatalogueMetrics.gallery.titleLines : 1
                elide: Text.ElideRight
                verticalAlignment: root.homeSquare ? Text.AlignTop : Text.AlignVCenter
            }
            Text {
                objectName: root.objectName + "_captionDetail"
                y: root.songLine ? 20 : root.wide ? 46 : root.homeSquare ? CatalogueMetrics.gallery.titleMinHeight + 1 : 24
                // Reserve the hint's space on both sides of a centred caption.
                x: root.centerArtistCaption ? (copy.width - width) / 2 : 0
                width: Math.max(0, copy.width - copy.hintInset * (root.centerArtistCaption ? 2 : 1))
                horizontalAlignment: root.centerArtistCaption ? Text.AlignHCenter : undefined
                height: root.songLine ? 16 : root.wide ? 14 : root.homeSquare ? 16 : root.compactCaption ? 18 : 24
                text: root.captionDetail
                visible: text.length > 0
                textFormat: Text.PlainText
                color: root.homeSquare ? theme.inkDim : theme.ink
                style: root.homeSquare ? Text.Normal : Text.Raised
                styleColor: Qt.alpha(theme.vinylBackground, 0.55)
                font.family: theme.ui
                font.pixelSize: root.homeSquare ? 11 : root.compactCaption ? 13 : 12
                maximumLineCount: 1
                elide: Text.ElideRight
                verticalAlignment: Text.AlignVCenter
            }
            Loader {
                id: hint
                objectName: "vinylTileHint"
                x: root.songLine ? art.x + (art.width - width) / 2 - copy.x : parent.width - width - (root.wide ? 12 : 0)
                y: root.songLine ? art.y + (art.height - height) / 2 - copy.y
                    : root.wide ? tile.height - copy.y - height - 12 : parent.height - height
                width: root.compactCaption ? 20 : 24
                height: width
                // The centre play control replaces, rather than supplements, the footer hint.
                active: !root.homeSquare && root.primaryAvailable && !root.hasPlayControl && root.engaged && !root.playing && !root.hintDismissed
                sourceComponent: Rectangle {
                    radius: width / 2
                    color: "#3b404a"
                    Text {
                        anchors.centerIn: parent
                        visible: !root.wide
                        text: root.opensPage ? "→" : "▶"
                        color: theme.ink
                        font.family: theme.ui
                        font.pixelSize: root.opensPage ? 15 : 12
                    }
                    Image {
                        anchors.centerIn: parent
                        width: 15; height: 15
                        visible: root.wide
                        source: root.wide ? "../../assets/icons/play.svg" : ""
                    }
                    NumberAnimation on opacity {
                        from: 0; to: 1
                        duration: 180
                        easing.type: Easing.OutCubic
                        running: !root.reducedMotion
                    }
                }
            }
        }
        Loader {
            objectName: "vinylPlayingRail"
            x: copy.x
            y: root.songLine ? copy.y + copy.height : art.height + 2
            width: copy.width
            height: 2
            active: root.playing && !root.continueCard
            sourceComponent: Rectangle {
                radius: 1
                color: "#52555e"
                Rectangle {
                    width: parent.width * 0.37
                    height: parent.height
                    radius: 1
                    color: theme.gold
                }
            }
        }

        Loader {
            x: art.x + (art.width - width) / 2
            y: art.y + (art.height - height) / 2
            z: 2
            active: root.primaryAvailable && root.hasPlayControl
            sourceComponent: VinylFeedbackBadge {
                objectName: root.objectName + (root.albumPlayAvailable ? "_albumPlay" : "_artistRadio")
                enabled: root.enabled
                revealed: root.engaged || hovered || activeFocus
                symbol: "play"
                accessibleName: !root.albumPlayAvailable ? qsTr("Artist radio")
                    : qsTr("Play album")
                spaceActivates: true
                onTriggered: {
                    if (root.albumPlayAvailable) root.albumPlayAction(root.item);
                    else root.artistRadioAction(root.item);
                }
            }
        }
    }

    Loader {
        id: exposure
        active: root.quickFeedbackAvailable
        onLoaded: root.scheduleExposureCheck()
        sourceComponent: Timer {
            interval: 120
            onTriggered: root.recordExposureIfVisible()
            property Connections sessionChanges: Connections {
                target: root.worldData ? root.worldData.session || null : null
                ignoreUnknownSignals: true
                function onProfileGenerationChanged() {
                    root.scheduleExposureCheck();
                }
            }
        }
    }
    onVisibleChanged: scheduleExposureCheck()
    onXChanged: scheduleExposureCheck()
    onYChanged: scheduleExposureCheck()
    onWidthChanged: scheduleExposureCheck()
    onHeightChanged: scheduleExposureCheck()
    onItemChanged: {cardMenu.dismiss();scheduleExposureCheck();}
    onRecommendationRowChanged: scheduleExposureCheck()
    onHomePageVisibleChanged: scheduleExposureCheck()
    onExposureRevisionChanged: scheduleExposureCheck()
    Component.onCompleted: scheduleExposureCheck()
}
