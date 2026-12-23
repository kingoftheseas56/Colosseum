import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
const src = readFileSync(new URL("../qml/PosterPalette.js", import.meta.url), "utf8").replace(".pragma library", "")
const { pick, toLch, columns, rows } = new Function(src + "; return { pick, toLch, columns, rows }")()

// 32x48 poster; paint(x, y) gives [r, g, b].
function poster(paint) {
    const d = []
    for (let y = 0; y < 48; y++) for (let x = 0; x < 32; x++) d.push(...paint(x, y), 255)
    const map = pick(d, 32)
    assert.equal(map.length, columns * rows)
    return map.map(hex => { assert.match(hex, /^#[0-9a-f]{6}$/); return lch(hex) })
}
const lch = hex => toLch(...[1, 3, 5].map(i => parseInt(hex.slice(i, i + 2), 16)))
const near = (h, want, by = 20) => Math.min(Math.abs(h - want), 360 - Math.abs(h - want)) < by
const hue = (...rgb) => toLch(...rgb).h
const last = columns - 1, foot = columns * (rows - 1)

const sides = poster(x => x < 16 ? [30, 160, 60] : [20, 90, 220])
assert.ok(near(sides[0].h, hue(30, 160, 60)) && near(sides[last].h, hue(20, 90, 220)), "left stays left")
const tall = poster((x, y) => y < 24 ? [200, 30, 40] : [120, 40, 180])
assert.ok(near(tall[0].h, hue(200, 30, 40)) && near(tall[foot].h, hue(120, 40, 180)), "top stays top")
assert.ok([...sides, ...tall].every(c => c.c > 0.08), "opposite colours never average into mud")

// Two blue posters must not end up the same blue.
const navy = poster(() => [20, 30, 90])[0], sky = poster(() => [90, 180, 250])[0]
assert.ok(sky.l - navy.l > 0.15, "a pale poster glows paler than a deep one")
const faded = poster(() => [120, 110, 150])[0], loud = poster(() => [110, 30, 220])[0]
assert.ok(loud.c > faded.c * 2, "a faded poster stays faded")

assert.ok(poster((x, y) => [y * 5, y * 5, y * 5]).every(c => c.c < 0.03), "black and white stays neutral")
const white = poster(() => [250, 250, 250])
assert.ok(white.every(c => c.c < 0.03 && c.l > 0.55 && c.l < 0.75), "white stays white, dimmed enough to read over")
const night = poster(() => [18, 20, 30])[0]
assert.ok(night.l < 0.25, "dark posters stay dark")

// Hemanth: orange turns his stomach. No poster may put it in the glow.
for (let r = 0; r <= 255; r += 51) for (let g = 0; g <= 255; g += 51) for (let b = 0; b <= 255; b += 51)
    for (const c of poster(() => [r, g, b])) {
        assert.ok(!(c.c > 0.05 && c.h > 38 && c.h < 78), `[${r},${g},${b}] glows orange at ${c.h}`)
        assert.ok(c.l < 0.82, "dark enough to read over once the page veil is on")
    }
assert.deepEqual(pick([0, 0, 0, 0], 1), [], "nothing to read gives nothing")
console.log("poster palette: ok")
