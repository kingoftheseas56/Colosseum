.pragma library
// Picks the colours a poster is remembered by. Averaging a whole poster turns
// orange beside blue into brown, so colours are chosen here and never mixed.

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
function toHex(L, C, H) {
    const a = C * Math.cos(H * Math.PI / 180), b = C * Math.sin(H * Math.PI / 180)
    const l = Math.pow(L + 0.3963377774 * a + 0.2158037573 * b, 3)
    const m = Math.pow(L - 0.1055613458 * a - 0.0638541728 * b, 3)
    const s = Math.pow(L - 0.0894841775 * a - 1.2914855480 * b, 3)
    return "#" + [4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
                  -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
                  -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s]
        .map(v => encoded(v).toString(16).padStart(2, "0")).join("")
}
function apart(a, b) { const d = Math.abs(a - b) % 360; return d > 180 ? 360 - d : d }

// Hemanth can't stand orange, so it softens to a dusty rose. Every other hue
// keeps its strength. Dark yellow and lime read as olive mud: lean them to gold or green.
function orange(h) { return h >= 36 && h < 80 }
function flattering(h) {
    if (orange(h)) return 12
    if (h >= 80 && h < 112) return 94
    if (h >= 112 && h < 140) return 140
    return h
}
function glow(h, c, lift) {
    if (orange(h)) return toHex(0.41 + lift, 0.055, flattering(h))
    h = flattering(h)
    const gold = h === 94
    return toHex((gold ? 0.62 : 0.45) + lift, Math.min(gold ? 0.125 : 0.16, Math.max(0.08, c)), h)
}

// Returns three colours, left to right as they sit on the poster.
function pick(data, width) {
    const bins = []
    for (let i = 0; i < 24; ++i) bins.push({ w: 0, c: 0, x: 0, sx: 0, sy: 0 })
    let vivid = 0, light = 0, seen = 0
    for (let i = 0; i < data.length; i += 4) {
        if (data[i + 3] < 128) continue
        const p = toLch(data[i], data[i + 1], data[i + 2])
        seen++
        light += p.l
        if (p.c < 0.04 || p.l < 0.16 || p.l > 0.96) continue
        // Strong colour counts for more than a large pale area.
        // Skin, wood and old paper are on most posters and say little about them.
        const plain = p.h > 25 && p.h < 100 && p.c < 0.11 ? 0.25 : 1
        const w = Math.pow(p.c, 1.6) * Math.min(1, p.l / 0.4) * plain
        const bin = bins[Math.floor(p.h / 15) % 24]
        if (p.c >= (plain < 1 ? 0.09 : 0.03)) vivid += p.c
        bin.w += w; bin.c += p.c * w; bin.x += (i / 4 % width) / width * w
        bin.sx += Math.cos(p.h * Math.PI / 180) * w; bin.sy += Math.sin(p.h * Math.PI / 180) * w
    }
    if (!seen) return []
    // Black and white art keeps a quiet slate. No invented colour.
    if (vivid / seen < 0.006) {
        const l = 0.27 + 0.10 * Math.min(1, light / seen)
        return [toHex(l + 0.05, 0.012, 265), toHex(l - 0.04, 0.012, 265), toHex(l, 0.012, 265)]
    }
    // Merge neighbours so a hue sitting on a boundary is not split in two.
    const groups = bins.map((b, i) => {
        const near = [bins[(i + 23) % 24], b, bins[(i + 1) % 24]]
        const sum = k => near.reduce((t, n) => t + n[k], 0)
        const w = sum("w")
        return w ? { w: w, c: sum("c") / w, x: sum("x") / w,
                     h: (Math.atan2(sum("sy"), sum("sx")) * 180 / Math.PI + 360) % 360 } : null
    }).filter(g => g).sort((a, b) => b.w - a.w)
    const chosen = []
    for (const g of groups) {
        if (chosen.length === 3) break
        if (g.w < groups[0].w * 0.10) break
        if (chosen.every(c => apart(flattering(c.h), flattering(g.h)) >= 38)) chosen.push(g)
    }
    const lead = chosen[0]
    // One-colour posters get depth from light and dark, not from a borrowed hue.
    const out = chosen.map((g, i) => ({ x: g.x, color: glow(g.h, g.c, i ? -0.02 : 0.02) }))
    if (out.length < 2) out.push({ x: 1, color: glow(lead.h, lead.c * 0.8, -0.15) })
    out.sort((a, b) => a.x - b.x)
    if (out.length < 3) out.splice(1, 0, { x: 0.5, color: glow(lead.h, lead.c * 0.7, -0.19) })
    return out.map(o => o.color)
}
