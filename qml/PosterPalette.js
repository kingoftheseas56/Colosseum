.pragma library
// Turns a poster into a small map of its own colours, laid out as on the poster.
// Averaging a region turns orange beside blue into brown, so each part of the
// map takes its strongest hue and leaves the others out.

function linear(v) { v /= 255; return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4) }
function encoded(v) {
    v = Math.max(0, Math.min(1, v))
    return Math.round(255 * (v <= 0.0031308 ? v * 12.92 : 1.055 * Math.pow(v, 1 / 2.4) - 0.055))
}
// OKLCH: equal steps look equally different, whatever the hue.
function toLch(r, g, b) {
    r = linear(r); g = linear(g); b = linear(b)
    const l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
    const m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
    const s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
    const a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
    const c = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
    return { l: 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
             c: Math.hypot(a, c), h: (Math.atan2(c, a) * 180 / Math.PI + 360) % 360 }
}
function channels(L, C, H) {
    const a = C * Math.cos(H * Math.PI / 180), b = C * Math.sin(H * Math.PI / 180)
    const l = Math.pow(L + 0.3963377774 * a + 0.2158037573 * b, 3)
    const m = Math.pow(L - 0.1055613458 * a - 0.0638541728 * b, 3)
    const s = Math.pow(L - 0.0894841775 * a - 1.2914855480 * b, 3)
    return [4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
            -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
            -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s]
}
function toHex(L, C, H) {
    let rgb = channels(L, C, H)
    // Ease the strength down until the screen can show it. Clipping would shift the hue.
    while (C > 0.005 && rgb.some(v => v < -0.002 || v > 1.002)) { C *= 0.94; rgb = channels(L, C, H) }
    return "#" + rgb.map(v => encoded(v).toString(16).padStart(2, "0")).join("")
}

var columns = 5
var rows = 4

// Hemanth can't stand orange: it softens to rose, and amber moves on to gold.
// Every other hue is left alone.
function soften(p) {
    if (p.h > 30 && p.h < 70) {
        const edge = Math.min(1, (p.h - 30) / 8)
        return { l: p.l - 0.05 * edge, c: p.c * (1 - 0.5 * edge), h: p.h + (14 - p.h) * edge }
    }
    if (p.h >= 70 && p.h < 92) return { l: p.l, c: p.c * (0.6 + 0.4 * (p.h - 70) / 22), h: 92 }
    return p
}
// The strongest hue among some pixels, averaged only over the pixels that share it.
function strongest(pixels) {
    const bins = new Array(24).fill(0)
    let light = 0, total = 0
    for (const p of pixels) {
        light += p.l * p.w; total += p.w
        bins[Math.floor(p.h / 15) % 24] += p.w * p.v
    }
    if (!total) return null
    let top = 0, best = 0
    for (let i = 0; i < 24; ++i) {
        const sum = bins[(i + 23) % 24] + bins[i] + bins[(i + 1) % 24]
        if (sum > best) { best = sum; top = i }
    }
    let w = 0, l = 0, c = 0, x = 0, y = 0, share = 0
    for (const p of pixels) {
        const gap = Math.abs(Math.floor(p.h / 15) % 24 - top)
        if (!p.v || (gap > 1 && gap < 23)) continue
        const v = p.w * p.v
        w += v; l += p.l * v; c += p.c * v; share += p.w
        x += Math.cos(p.h * Math.PI / 180) * v; y += Math.sin(p.h * Math.PI / 180) * v
    }
    if (!w) return { grey: light / total, colour: 0 }
    return { grey: light / total, colour: Math.min(1, share / total / 0.22), l: l / w, c: c / w,
             h: (Math.atan2(y, x) * 180 / Math.PI + 360) % 360 }
}
// Returns columns * rows colours in reading order, or nothing for an empty picture.
function pick(data, width) {
    const height = data.length / 4 / width
    const all = []
    for (let i = 0; i < data.length; i += 4) {
        if (data[i + 3] < 128) continue
        const p = toLch(data[i], data[i + 1], data[i + 2])
        p.x = (i / 4 % width + 0.5) / width * columns
        p.y = (Math.floor(i / 4 / width) + 0.5) / height * rows
        p.v = p.c < 0.03 || p.l < 0.12 ? 0 : Math.pow(p.c, 1.5)
        p.w = 1
        all.push(p)
    }
    if (!all.length) return []
    const poster = strongest(all)
    const map = []
    for (let r = 0; r < rows; ++r) for (let q = 0; q < columns; ++q) {
        const near = []
        for (const p of all) {
            const d = Math.max(Math.abs(p.x - q - 0.5), Math.abs(p.y - r - 0.5))
            if (d < 0.8) near.push({ l: p.l, c: p.c, h: p.h, v: p.v, w: d < 0.5 ? 1 : 0.35 })
        }
        const cell = strongest(near) || { grey: poster.grey, colour: 0 }
        // Black, white and grey areas borrow a hint of the poster's main colour,
        // so a white background does not wash the glow out.
        const own = cell.colour, hint = poster.colour * (1 - own)
        const from = own > 0 ? cell : poster
        const c = own > 0 ? cell.c * own + (hint ? poster.c * hint * 0.45 : 0) : (poster.c || 0) * hint * 0.45
        const l = own > 0 ? cell.l * own + cell.grey * 0.62 * (1 - own) : cell.grey * 0.62
        const tone = soften({ l: 0.22 + 0.58 * l, c: Math.min(0.26, c * 1.25), h: from.h || 0 })
        map.push(toHex(tone.l, tone.c, tone.h))
    }
    return map
}
