.pragma library
function randomFrom(seed) {
    return () => {
        seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0
        return seed / 4294967296
    }
}

function mottling(ctx, random, count, light, dark, radius, chartWidth, chartHeight) {
    for (let i = 0; i < count; ++i) {
        const x = random() * chartWidth
        const y = random() * chartHeight
        const size = radius * (0.25 + random())
        const shade = ctx.createRadialGradient(x, y, 0, x, y, size)
        const color = i % 3 === 0 ? dark : light
        shade.addColorStop(0, color)
        shade.addColorStop(1, "transparent")
        ctx.fillStyle = shade
        ctx.fillRect(x - size, y - size, size * 2, size * 2)
    }
}

function veins(ctx, random, count, edgeColor, centerColor, chartWidth, chartHeight) {
    for (let i = 0; i < count; ++i) {
        let x = random() * chartWidth - 85
        let y = random() * chartHeight - 45
        const angle = (random() - 0.4) * Math.PI * 0.9
        const step = 3 + random() * 7
        const length = 14 + Math.floor(random() * 34)
        const startWidth = i % 5 === 0 ? 2.5 : 1.1
        ctx.beginPath()
        ctx.moveTo(x, y)
        for (let j = 0; j < length; ++j) {
            const direction = angle + Math.sin(j * 0.21) * 0.47 + (random() - 0.5) * 1.6
            x += Math.cos(direction) * step
            y += Math.sin(direction) * step
            ctx.lineTo(x, y)
        }
        ctx.lineJoin = "round"
        ctx.strokeStyle = edgeColor
        ctx.lineWidth = startWidth
        ctx.stroke()
        ctx.strokeStyle = centerColor
        ctx.lineWidth = startWidth * 0.28
        ctx.stroke()
    }
}

function foil(ctx, locked, chartWidth, chartHeight) {
    const random = randomFrom(locked ? 38 : 1445)
    const pigment = ctx.createLinearGradient(120, 10, 760, 570)
    pigment.addColorStop(0, locked ? "#b99259" : "#f8d994")
    pigment.addColorStop(0.35, locked ? "#bd9559" : "#eed095")
    pigment.addColorStop(0.62, locked ? "#ab814a" : "#e3b965")
    pigment.addColorStop(0.8, locked ? "#d3a974" : "#f5d894")
    pigment.addColorStop(1, locked ? "#997043" : "#dcb261")
    ctx.fillStyle = pigment
    ctx.fillRect(0, 0, chartWidth, chartHeight)
    mottling(ctx, random, 65, "#20fff2c9", "#157a451a", 69, chartWidth, chartHeight)
    for (let i = 0; i < 260; ++i) {
        const x = random() * chartWidth
        const y = random() * chartHeight
        const length = 6 + random() * 31
        const width = 1 + random() * 9
        const angle = random() * 2 * Math.PI
        ctx.save()
        ctx.translate(x, y)
        ctx.rotate(angle)
        const sheen = ctx.createLinearGradient(0, -width, 0, width)
        sheen.addColorStop(0, "transparent")
        sheen.addColorStop(0.46, "#25fff9d3")
        sheen.addColorStop(0.53, "#1a7c471c")
        sheen.addColorStop(1, "transparent")
        ctx.fillStyle = sheen
        ctx.beginPath()
        ctx.moveTo(-length, 0)
        ctx.lineTo(-length / 4, -width)
        ctx.lineTo(length * 0.68, -width * 0.4)
        ctx.lineTo(length, 0)
        ctx.lineTo(length / 3, width)
        ctx.closePath()
        ctx.fill()
        ctx.restore()
    }
    veins(ctx, random, 66, "#11fff7db", "#1c8d5a28", chartWidth, chartHeight)
}


// The same pigments and textures are set at the scale of an aged spine label.
function label(ctx, w, h) {
    ctx.reset()
    if (w <= 0 || h <= 0) return
    const random = randomFrom(Math.round(w * 7 + h))
    const base = ctx.createLinearGradient(0, 0, w, h)
    base.addColorStop(0, "#f4dfae")
    base.addColorStop(0.35, "#ecd39d")
    base.addColorStop(0.62, "#e2c084")
    base.addColorStop(1, "#d8b276")
    ctx.fillStyle = base
    ctx.fillRect(0, 0, w, h)
    mottling(ctx, random, 40, "#30fff4d6", "#227a4a1a", h, w, h)
    ctx.save()
    ctx.scale(w / 932, h / 544)
    veins(ctx, random, 66, "#287a4a22", "#24fff7db", 932, 544)
    ctx.restore()
    const edge = Math.min(h * 0.45, w * 0.11)
    const a = ctx.createLinearGradient(0, 0, 0, h)
    a.addColorStop(0, "#48714824")
    a.addColorStop(edge / h, "#00714824")
    a.addColorStop(1 - edge / h, "#00714824")
    a.addColorStop(1, "#60714824")
    ctx.fillStyle = a
    ctx.fillRect(0, 0, w, h)
    const b = ctx.createLinearGradient(0, 0, w, 0)
    b.addColorStop(0, "#60714824")
    b.addColorStop(edge / w, "#00714824")
    b.addColorStop(1 - edge / w, "#00714824")
    b.addColorStop(1, "#60714824")
    ctx.fillStyle = b
    ctx.fillRect(0, 0, w, h)
}
