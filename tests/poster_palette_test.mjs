import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
const src = readFileSync(new URL("../qml/PosterPalette.js", import.meta.url), "utf8").replace(".pragma library", "")
const { pick, toLch } = new Function(src + "; return { pick, toLch }")()

// 32x48 poster; paint(x, y) gives [r, g, b].
function poster(paint) {
    const d = []
    for (let y = 0; y < 48; y++) for (let x = 0; x < 32; x++) d.push(...paint(x, y), 255)
    return pick(d, 32)
}
const lch = hex => toLch(...[1, 3, 5].map(i => parseInt(hex.slice(i, i + 2), 16)))
const near = (h, want) => Math.min(Math.abs(h - want), 360 - Math.abs(h - want)) < 30

const split = poster(x => x < 16 ? [240, 120, 20] : [20, 90, 220]).map(lch)
assert.ok(near(split[0].h, 12) && split[0].c < 0.08, "orange softens to a dusty rose")
assert.ok(near(split[2].h, 262) && split[2].c > 0.08, "blue beside it keeps its strength")

// Hemanth: orange turns his stomach. No poster may put it in the glow.
for (let r = 0; r <= 255; r += 51) for (let g = 0; g <= 255; g += 51) for (let b = 0; b <= 255; b += 51)
    for (const hex of poster(() => [r, g, b])) {
        const c = lch(hex)
        assert.ok(!(c.c > 0.04 && c.h > 38 && c.h < 78), `[${r},${g},${b}] glows orange ${hex}`)
    }

const mono = poster((x, y) => [y * 5, y * 5, y * 5]).map(lch)
assert.ok(mono.every(c => c.c < 0.03), "black and white stays neutral")

const accent = poster((x, y) => x > 10 && x < 20 && y < 14 ? [210, 25, 25] : [6, 6, 8]).map(lch)
assert.ok(near(accent[0].h, 28), "one red mark on black wins")

for (const c of poster(() => [190, 180, 20]).map(lch)) assert.ok(c.h < 95 || c.h > 135, "yellow does not go olive")
for (const p of [[255, 255, 0], [0, 255, 255], [255, 0, 255], [255, 255, 255], [0, 0, 0]])
    for (const hex of poster(() => p)) {
        assert.match(hex, /^#[0-9a-f]{6}$/)
        assert.ok(lch(hex).l < 0.68, "dark enough to read over")
    }
assert.deepEqual(pick([0, 0, 0, 0], 1), [], "nothing to read gives nothing")
console.log("poster palette: ok")
