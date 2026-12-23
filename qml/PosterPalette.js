.pragma library
// Shrinks a poster to a few cells, each the true average of its part of the
// picture. Stretched and blurred, that is the thumbnail itself, far out of focus.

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

var columns = 8
var rows = 12

// Hemanth can't stand orange: it softens to rose, and amber moves on to gold.
// Every other hue is left alone.
function soften(p) {
    if (p.h > 30 && p.h < 70) {
        const edge = Math.min(1, (p.h - 30) / 8)
        return { l: p.l - 0.05 * edge, c: p.c * (1 - 0.72 * edge), h: p.h + (14 - p.h) * edge }
    }
    if (p.h >= 70 && p.h < 92) return { l: p.l, c: p.c * (0.6 + 0.4 * (p.h - 70) / 22), h: 92 }
    return p
}
// Returns columns * rows colours in reading order, or nothing for an empty picture.
function pick(data, width) {
    const height = data.length / 4 / width
    const sums = Array.from({ length: columns * rows }, () => [0, 0, 0, 0, 0])
    const all = [0, 0, 0, 0, 0]
    for (let i = 0; i < data.length; i += 4) {
        if (data[i + 3] < 128) continue
        // Soften orange before the averaging, or the blur would spread it.
        const p = soften(toLch(data[i], data[i + 1], data[i + 2]))
        const rgb = channels(p.l, p.c, p.h)
        const cell = sums[Math.floor(Math.floor(i / 4 / width) / height * rows) * columns
                          + Math.floor(i / 4 % width / width * columns)]
        for (const sum of [cell, all]) {
            for (let k = 0; k < 3; ++k) sum[k] += Math.max(0, Math.min(1, rgb[k]))
            sum[3]++
            sum[4] += p.c
        }
    }
    if (!all[3]) return []
    return sums.map(sum => {
        const from = sum[3] ? sum : all
        const p = toLch(...from.slice(0, 3).map(v => encoded(v / from[3])))
        // Only bright areas are dimmed, so white text stays readable over them.
        const l = p.l <= 0.5 ? p.l : 0.5 + (p.l - 0.5) * 0.42
        // Averaging drains colour. Give each cell back the strength its pixels had, and
        // some more for the blur still to come. Greys have none to restore.
        const c = soften({ l: l, c: p.c < 0.004 ? p.c : Math.min(0.24, from[4] / from[3] * 1.7), h: p.h })
        return toHex(c.l, c.c, c.h)
    })
}
