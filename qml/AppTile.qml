// AppTile — the world-tab app tile (NavigationPill worldTile) as a standalone face, so the dock's
// permanent apps (Vault, Downloads, the Collections deck cards) wear the same material as the
// world switcher: 150° two-stop gradient, a 1 px inset top edge, a soft drop shadow and a dark
// ink glyph. Purely visual; the caller owns input, focus and state marks.

import QtQuick
import QtQuick.Effects
import QtQuick.Shapes

Item {
    id: tile

    property color face: "transparent"
    property color deep: "transparent"
    property url iconSource
    property real iconScale: 0.62
    property bool lit: false                    // hovered / active: full strength, else muted
    property real radius: Math.round(Math.min(width, height) * 0.28)

    Theme { id: theme }

    Item {
        objectName: "appTileFace"
        anchors.fill: parent
        opacity: tile.lit ? 1 : 0.72
        Behavior on opacity { NumberAnimation { duration: 140 } }
        layer.enabled: true // Fade the face, dark glyph and shadow together.
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: Qt.rgba(0, 0, 0, 0.45)
            shadowVerticalOffset: 2
            blurMax: 6
            shadowBlur: 1
        }

        Shape {
            id: tileShape
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            // CSS 150° points down and right; the deep stop sits at 170% of the projected length.
            readonly property real alongX: width * (1 + Math.sqrt(3)) / 4
            readonly property real alongY: alongX * Math.sqrt(3) * (height / Math.max(1, width))
            ShapePath {
                strokeWidth: -1
                fillGradient: LinearGradient {
                    x1: tile.width / 2 - tileShape.alongX / 2
                    y1: tile.height / 2 - tileShape.alongY / 2
                    x2: x1 + tileShape.alongX * 1.7
                    y2: y1 + tileShape.alongY * 1.7
                    GradientStop { position: 0; color: tile.face }
                    GradientStop { position: 0.30 / 1.70; color: tile.face }
                    GradientStop { position: 1; color: tile.deep }
                }
                PathRectangle { width: tile.width; height: tile.height; radius: tile.radius }
            }
            ShapePath {
                strokeWidth: -1
                fillRule: ShapePath.OddEvenFill
                fillGradient: LinearGradient {
                    y2: tile.height
                    GradientStop { position: 0; color: Qt.rgba(1, 1, 1, 0.22) }
                    GradientStop { position: 0.3; color: Qt.rgba(1, 1, 1, 0.22) }
                    GradientStop { position: 0.5; color: "transparent" }
                }
                // Subtract a copy shifted down 1 px to leave the inset top edge.
                PathRectangle { width: tile.width; height: tile.height; radius: tile.radius }
                PathRectangle { y: 1; width: tile.width; height: tile.height; radius: tile.radius }
            }
        }

        TabLineIcon {
            visible: tile.iconSource.toString().length > 0
            anchors.centerIn: parent
            width: Math.round(Math.min(tile.width, tile.height) * tile.iconScale)
            height: width
            source: tile.iconSource
            ink: theme.worldTileInk
        }
    }
}
