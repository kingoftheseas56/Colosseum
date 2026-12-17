// CoverFan — a spread hand of up to five covers (the "comic-strip / shelf" form), shared by the
// Tankoban Home intro widget (Bookshelf.qml) and the Universe comics section.
// Covers are { cover, c1, c2, title? }; c1→c2 tints stand in until the artwork loads.

import QtQuick
import QtQuick.Effects
import "CatalogueVisualMetrics.js" as Metrics

Item {
    id: f
    property var books: []
    property var automationNameFor: null
    property Component decoration: null
    property int coverW: Metrics.gallery.posterWidth
    property int coverH: Math.round(Metrics.gallery.posterWidth * Metrics.gallery.posterRatio)
    property real coverRadius: Metrics.gallery.posterRadius
    property bool compactLayout: false
    property bool reducedMotion: false
    // A parent can use the fan as artwork for one group-level action.
    property bool decorative: false
    property bool keyboardOwnedByParent: false
    property bool keyboardSelectionActive: f.activeFocus
    property bool boundSpread: false
    readonly property bool maskCovers: GraphicsInfo.api !== GraphicsInfo.Software
    readonly property int count: Math.min(5, books.length)
    property int currentIndex: count > 0 ? 0 : -1
    readonly property string keyboardArtwork: books[currentIndex]?.cover || ""
    signal activated(int index)

    width: 560
    height: f.coverH + (f.compactLayout ? 48 : 72)
    focusPolicy: !decorative && !keyboardOwnedByParent && count > 0 ? Qt.TabFocus : Qt.NoFocus
    onCountChanged: if (!keyboardOwnedByParent)
        currentIndex = count > 0 ? Math.min(Math.max(0, currentIndex), count - 1) : -1
    Keys.onPressed: (event) => { if (!f.decorative && !f.keyboardOwnedByParent) fanKeys.handle(event) }

    KeyboardCollectionController {
        id: fanKeys; view: f; orientation: "horizontal"; count: f.count
        onActivated: (index) => f.activated(index)
    }

    // the fan opens a little wider on hover (a spread hand). On a phone it stays
    // inside its own viewport instead of retaining the 560 px desktop canvas.
    HoverHandler { id: fh }
    property real spread: {
        if (!f.compactLayout && !f.boundSpread) return fh.hovered ? 98 : 72
        if (f.count <= 1) return 0
        if (f.boundSpread) {
            const tilt = (f.count - 1) * 4 * Math.PI / 180
            const tiltedWidth = f.coverW * Math.cos(tilt) + f.coverH * Math.sin(tilt)
            const room = Math.max(0, (f.width - tiltedWidth - 8) / (f.count - 1))
            const desired = f.compactLayout ? (fh.hovered ? 59 : 49) : (fh.hovered ? 98 : 72)
            return Math.min(desired, room)
        }
        var room = Math.max(24, (f.width - f.coverW) / (f.count - 1))
        return Math.min(fh.hovered ? 42 : 36, room)
    }
    Behavior on spread {
        enabled: !f.reducedMotion
        NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
    }

    Repeater {
        model: f.count
        delegate: Item {
            id: card
            readonly property string ambientArtwork: artwork.status === Image.Ready ? String(artwork.source) : ""
            required property int index
            function offerArtwork(interactive) {
                const shell = card.Window.window
                if (!card.visible || artwork.status !== Image.Ready || !shell) return
                if (interactive && shell.followPoster) shell.followPoster(artwork.source)
                else if (shell.seedPoster) shell.seedPoster(artwork.source)
            }
            onVisibleChanged: if (visible) offerArtwork(false)
            readonly property real off: index - (f.count - 1) / 2.0

            width: f.coverW; height: f.coverH
            x: f.width / 2 - width / 2 + off * f.spread
            y: f.height / 2 - height / 2 + Math.abs(off) * 11
            rotation: off * 8
            z: 10 - Math.round(Math.abs(off))      // center cover sits on top
            objectName: f.automationNameFor ? f.automationNameFor(card.index) : "coverFanCard_" + card.index
            Accessible.ignored: f.decorative
            Accessible.role: Accessible.Button
            Accessible.name: f.books[card.index]?.title || ""
            Accessible.onPressAction: { if (!f.decorative) f.activated(card.index) }

            // two cheap offset depth plates behind the cover (flat rounded rects; no blur, no FBO),
            // matching the gallery posters + ContinueTile world variant. Deepen slightly on hover.
            Rectangle {
                x: 0; y: 3; width: card.width; height: card.height; radius: f.coverRadius + 1
                color: Qt.rgba(0, 0, 0, cma.containsMouse ? 0.42 : 0.28)
                Behavior on color { ColorAnimation { duration: 220 } }
            }
            Rectangle {
                x: -2; y: cma.containsMouse ? 11 : 7; width: card.width + 4; height: card.height
                radius: f.coverRadius + 3
                color: Qt.rgba(0, 0, 0, cma.containsMouse ? 0.20 : 0.10)
                Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                Behavior on color { ColorAnimation { duration: 220 } }
            }

            // the cover — solid art rendered ONLY through the single rounded MultiEffect mask, so
            // the corners are a GENUINE crop (the old rectangular clip let art paint over the
            // border). The c1→c2 tint stands in until the remote cover loads (and stays on failure).
            Item {
                id: coverContent
                anchors.fill: parent
                layer.enabled: f.maskCovers
                layer.effect: MultiEffect {
                    maskEnabled: true
                    maskSource: coverMask
                    maskThresholdMin: 0.5      // crisp 50% cutoff on the AA'd rounded-rect mask texture
                }
                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        GradientStop { position: 0; color: f.books[card.index] ? f.books[card.index].c1 : "#532f49" }
                        GradientStop { position: 1; color: f.books[card.index] ? f.books[card.index].c2 : "#1d121b" }
                    }
                }
                Image {
                    id: artwork
                    onStatusChanged: if (status === Image.Ready) card.offerArtwork(cma.containsMouse)
                    anchors.fill: parent
                    source: f.books[card.index] ? f.books[card.index].cover : ""
                    asynchronous: true; cache: true
                    fillMode: Image.PreserveAspectCrop
                    smooth: true; mipmap: true  // mipmap only on the bounded decoded image
                    sourceSize.width: Math.ceil(card.width * 2)
                    sourceSize.height: Math.ceil(card.height * 2)
                    opacity: status === Image.Ready ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 220 } }
                }
            }
            // stable rounded mask source (no animation) — a texture provider, not drawn directly.
            Item {
                id: coverMask
                anchors.fill: parent
                visible: false
                layer.enabled: f.maskCovers
                Rectangle { anchors.fill: parent; radius: f.coverRadius; color: "black" }
            }
            // resting inset edge: 1px white 8%; becomes 2px soft gold on hover (the shared gallery edge).
            Rectangle {
                anchors.fill: parent; radius: f.coverRadius; color: "transparent"
                readonly property bool keyboardSelected: f.keyboardSelectionActive && f.currentIndex === card.index
                onKeyboardSelectedChanged: if (keyboardSelected) card.offerArtwork(true)
                border.width: cma.containsMouse || keyboardSelected ? 2 : 1
                border.color: cma.containsMouse || keyboardSelected
                              ? Qt.rgba(240 / 255, 196 / 255, 74 / 255, 0.72)
                              : Qt.rgba(1, 1, 1, 0.08)
                Behavior on border.color { ColorAnimation { duration: 220 } }
            }

            Loader {
                anchors.fill: parent
                active: f.decoration !== null
                sourceComponent: f.decoration
                onLoaded: item.index = card.index
            }

            MouseArea {
                id: cma; anchors.fill: parent; enabled: !f.decorative; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onEntered: card.offerArtwork(true)
                onClicked: f.activated(card.index)
            }
        }
    }
}
