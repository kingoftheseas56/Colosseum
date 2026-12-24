// Smart Pick on real search results (2026-12-24), kept for the ways each one can fool a picker.
import assert from "node:assert/strict"
import fs from "node:fs"

const read = path => fs.readFileSync(new URL(path, import.meta.url), "utf8")
const { pick, colour } = new Function(read("../qml/MangaSmartPick.js").replace(".pragma library", "") + "; return { pick, colour }")()
const cases = JSON.parse(read("fixtures/tankoban/smart_pick_cases.json"))
for (const c of cases) for (const row of c.rows) row.infoHash = row.releaseTitle
const find = name => cases.find(c => c.volume === name)
const picks = (c, more) => pick(c.rows, { seriesVolumes: c.seriesVolumes, streaming: true, colour: false, ...more })

for (const c of cases) {
    const first = picks(c)[0]
    if (c.expect === null) assert.equal(first, undefined, `${c.volume}: ${c.why}`)
    else assert.ok(first?.row.releaseTitle.includes(c.expect), `${c.volume}: ${c.why}, got ${first?.row.releaseTitle}`)
    for (const p of picks(c)) assert.ok(p.row.seeders > 0, `${c.volume}: a dead release`)
}
const vinland = find("Vinland Saga 3")
assert.equal(picks(vinland)[0].thick, true)
assert.equal(picks(vinland, { streaming: false }).length, 0, "a page count is only known while streaming")
assert.match(picks(vinland, { seriesVolumes: 14 })[0].row.releaseTitle, /2013-2025|Omnibus Edition/, "right when the series is counted in omnibuses")
assert.equal(picks(find("Vagabond 10"))[0].thick, false, "37 volumes cannot be the 12 volume edition")
assert.match(picks(find("Bleach 20"), { colour: true })[0].row.releaseTitle, /Digital Colored Comics v01-74/)
assert.match(picks(find("Blue Lock 12"), { colour: true })[0].row.releaseTitle, /v01-40/, "no colour: black and white")
assert.equal(colour({ releaseTitle: "Slam Dunk v01-31 (ColoredManga)" }), "fan")
const row = (releaseTitle, more) => ({ infoHash: releaseTitle, releaseTitle, seeders: 50, sizeBytes: 2e8, coverageLo: "2", coverageHi: "2", ...more })
for (const title of ["X v02 [Audiobook]", "X v02 (epub)", "X v02 [Yen Press] [Stick]", "X v02 (Light Novel)"])
    assert.equal(pick([row(title)], { streaming: true }).length, 0, title)
assert.equal(pick([row("X v02 (CBR)")], { streaming: true }).length, 0)
assert.equal(pick([row("X v02 (CBR)")], { streaming: false }).length, 1, "it can still be downloaded")
console.log(`Smart Pick: ${cases.length} real searches OK`)
