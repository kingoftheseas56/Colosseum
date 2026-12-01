// THROWAWAY: one paper label on the real rail, in several typefaces, for Hemanth to pick.
import QtQuick
import QtQuick.Window

Window {
    id: win
    width: 1300; height: rows.length * 96 + 16; visible: true; x: 0; y: 0; opacity: 0
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus | Qt.WindowTransparentForInput
    color: "#0d0b09"

    readonly property string fonts: "file:///D:/Colosseum-Universes-Master/assets/fonts/"
    FontLoader { id: cinzel; source: win.fonts + "cinzel/Cinzel-Variable.ttf" }
    FontLoader { id: fraunces; source: win.fonts + "Fraunces-Regular.ttf" }
    FontLoader { id: frauncesItalic; source: win.fonts + "Fraunces-Italic.ttf" }
    FontLoader { id: alegreya; source: win.fonts + "alegreya/Alegreya[wght].ttf" }
    FontLoader { id: literata; source: win.fonts + "Literata-Regular.ttf" }
    FontLoader { id: literataItalic; source: win.fonts + "Literata-Italic.ttf" }
    FontLoader { id: palatino; source: "file:///C:/Windows/Fonts/pala.ttf" }
    FontLoader { id: gabriola; source: "file:///C:/Windows/Fonts/Gabriola.ttf" }

    // letter, family, weight, italic, capitalization, size factor, letter spacing factor
    readonly property var rows: [
        ["A", cinzel.name, Font.Black, false, Font.MixedCase, 0.46, 0.05],
        ["B", fraunces.name, Font.DemiBold, false, Font.MixedCase, 0.56, 0.0],
        ["C", frauncesItalic.name, Font.Normal, true, Font.MixedCase, 0.60, 0.0],
        ["D", alegreya.name, Font.Bold, false, Font.MixedCase, 0.60, 0.01],
        ["E", alegreya.name, Font.Medium, false, Font.SmallCaps, 0.60, 0.06],
        ["F", literataItalic.name, Font.Normal, true, Font.MixedCase, 0.54, 0.0],
        ["G", palatino.name, Font.Bold, false, Font.SmallCaps, 0.58, 0.05],
        ["H", gabriola.name, Font.Normal, false, Font.MixedCase, 0.82, 0.0]
    ]
    readonly property string sample: "Percy Jackson and the Olympians"

    Column {
        y: 8
        spacing: 8
        Repeater {
            model: win.rows
            delegate: Item {
                id: row
                required property var modelData
                width: win.width; height: 88
                Image { anchors.fill: parent; source: "rail-bare.png"; fillMode: Image.Stretch }
                Text { x: 18; anchors.verticalCenter: parent.verticalCenter; text: row.modelData[0]; color: "#e8d8b0"; font.pixelSize: 30; font.bold: true; style: Text.Outline; styleColor: "#000" }
                TextMetrics { id: tm; font: ink.font; text: win.sample }
                Item {
                    id: label
                    readonly property real plateH: row.height
                    height: plateH * 0.78
                    width: tm.advanceWidth + plateH * 1.1
                    anchors.centerIn: parent
                    Rectangle { x: label.plateH * 0.06; y: label.plateH * 0.08; width: parent.width; height: parent.height; radius: 1; color: "#7a000000" }
                    Canvas {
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
                            const edge = Math.min(H * 0.45, W * 0.2)
                            const sides = [[0, 0, edge, 0], [W, 0, W - edge, 0], [0, 0, 0, edge * 0.8], [0, H, 0, H - edge * 0.8]]
                            for (const sd of sides) {
                                const g = ctx.createLinearGradient(sd[0], sd[1], sd[2], sd[3])
                                g.addColorStop(0, "#9a6b3a26"); g.addColorStop(0.25, "#5a8a5a2e"); g.addColorStop(1, "transparent")
                                ctx.fillStyle = g; ctx.fillRect(0, 0, W, H)
                            }
                            ctx.strokeStyle = "#8a5a2a3a"; ctx.lineWidth = 1; ctx.strokeRect(0.5, 0.5, W - 1, H - 1)
                        }
                    }
                    Text {
                        id: ink
                        anchors.centerIn: parent
                        text: win.sample
                        font.family: row.modelData[1]
                        font.weight: row.modelData[2]
                        font.italic: row.modelData[3]
                        font.capitalization: row.modelData[4]
                        font.pixelSize: label.plateH * row.modelData[5]
                        font.letterSpacing: label.plateH * row.modelData[6]
                        color: "#2a1709"
                    }
                }
            }
        }
    }

    Timer {
        interval: 2500; running: true
        onTriggered: win.contentItem.grabToImage(r => { r.saveToFile(Qt.resolvedUrl("lineup.png").toString().replace("file:///", "")); Qt.quit() })
    }
}
