import QtQuick
import "DockWorldMapParchment.js" as Parchment

Canvas {
    id: surface

    // The chart keeps its own logical coordinates across dock resizes.
    property var lands: null
    readonly property int chartWidth: 932
    readonly property int chartHeight: 544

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

    function stone(ctx) {
        const random = Parchment.randomFrom(1833)
        const base = ctx.createLinearGradient(0, 0, chartWidth, chartHeight)
        base.addColorStop(0, "#202126")
        base.addColorStop(0.46, "#111317")
        base.addColorStop(1, "#191a1e")
        ctx.fillStyle = base
        ctx.fillRect(0, 0, chartWidth, chartHeight)
        Parchment.mottling(ctx, random, 135, "#12657883", "#5d050609", 89, chartWidth, chartHeight)
        Parchment.mottling(ctx, random, 380, "#155c6777", "#45020407", 22, chartWidth, chartHeight)
        Parchment.veins(ctx, random, 80, "#1211151e", "#2067727a", chartWidth, chartHeight)
        Parchment.veins(ctx, random, 23, "#3d5a3c1e", "#859f7644", chartWidth, chartHeight)
        Parchment.veins(ctx, random, 4, "#514d3420", "#c9ce9561", chartWidth, chartHeight)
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
        if (lands) {
            land(ctx, false)
            land(ctx, true)
        } else {
            // The sea fills the rectangular pane with the two exposed corners
            // rounded to match the picker shell.
            ctx.beginPath()
            ctx.moveTo(0, 0)
            ctx.lineTo(chartWidth - 18, 0)
            ctx.quadraticCurveTo(chartWidth, 0, chartWidth, 18)
            ctx.lineTo(chartWidth, chartHeight - 18)
            ctx.quadraticCurveTo(chartWidth, chartHeight, chartWidth - 18, chartHeight)
            ctx.lineTo(0, chartHeight)
            ctx.closePath()
            ctx.clip()
            stone(ctx)
        }
    }
}
