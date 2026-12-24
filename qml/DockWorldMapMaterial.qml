import QtQuick
import "DockWorldMapParchment.js" as Parchment

Canvas {
    id: surface

    // The chart keeps its own logical coordinates across dock resizes.
    required property var lands
    property int chartWidth: 932
    property int chartHeight: 544

    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()

    function chartOutline(ctx, path) {
        const commands = path.match(/[MLZ][^MLZ]*/g)
        for (const command of commands) {
            if (command[0] === "Z") {
                ctx.closePath()
            } else {
                const point = command.substring(1).split(",")
                if (command[0] === "M")
                    ctx.moveTo(Number(point[0]), Number(point[1]))
                else
                    ctx.lineTo(Number(point[0]), Number(point[1]))
            }
        }
    }

    function land(ctx, locked) {
        ctx.beginPath()
        for (const island of lands) {
            if (island.locked === locked) {
                ctx.save()
                ctx.translate(island.x, island.y)
                chartOutline(ctx, island.path)
                ctx.restore()
            }
        }
        ctx.strokeStyle = "#801b1009"
        ctx.lineWidth = 2.4
        ctx.lineJoin = "round"
        ctx.stroke()
        ctx.save()
        ctx.clip()
        Parchment.foil(ctx, locked, chartWidth, chartHeight)
        ctx.restore()
    }

    onPaint: {
        const ctx = getContext("2d")
        ctx.reset()
        ctx.clearRect(0, 0, width, height)
        ctx.scale(width / chartWidth, height / chartHeight)
        land(ctx, false)
        land(ctx, true)
    }
}
