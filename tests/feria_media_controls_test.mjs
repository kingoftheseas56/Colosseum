// Exercise the exact isolated-world script sent to WebEngine, with synthetic
// media and a controllable live clock. No network, codecs or media files.
import assert from 'node:assert/strict'
import fs from 'node:fs'
import vm from 'node:vm'

const transport = vm.createContext({})
vm.runInContext(fs.readFileSync(new URL('../qml/feria/FeriaMediaControls.js', import.meta.url), 'utf8')
    .replace(/^\.pragma library/, ''), transport)
const ranges = (...pairs) => ({
    length: pairs.length, start: i => pairs[i][0], end: i => pairs[i][1]
})
let visits = 0
const root = host => ({
    host, nodes: [], elementFromPoint() { return this.hit }
})
const document = Object.assign(root(null), {
    visibilityState: 'visible', featurePolicy: {allowsFeature: () => true},
    querySelectorAll() { return this.nodes.filter(n => n.tagName === 'VIDEO') },
    createTreeWalker(node) {
        let index = 0
        return {nextNode() { ++visits; return node.nodes[index++] || null }}
    }
})
const page = vm.createContext({document, NodeFilter: {SHOW_ELEMENT: 1}, innerWidth: 800, innerHeight: 600})
page.self = page.top = page
function ask(action = 'read', key = 0, value = 0) {
    return vm.runInContext(transport.request(action, key, value), page)
}
function attach(parent, child) {
    child.getRootNode = () => parent
    parent.nodes.push(child)
    parent.hit = child
    return child
}
function shadow(parent) {
    const host = attach(parent, {tagName: 'DIV'})
    return host.shadowRoot = root(host)
}
function player(parent) {
    return attach(parent, {
        tagName: 'VIDEO', isConnected: true, readyState: 4, currentSrc: 'blob:synthetic',
        controls: true, paused: false, currentTime: 12, duration: 60, volume: 1,
        videoWidth: 320, videoHeight: 180, clientWidth: 320, clientHeight: 180,
        played: ranges([0,12]), seekable: ranges([0,60]), buffered: ranges([0,30]),
        textTracks: [], pause() { this.paused = true }, play() { this.paused = false },
        hasAttribute: () => false, addEventListener() {},
        getBoundingClientRect: () => ({left: 10, top: 10, width: 320, height: 180, right: 330, bottom: 190})
    })
}

const outer = shadow(document)
const inner = shadow(outer)
const video = player(inner)
const key = ask()?.key
assert.ok(key, 'nested open shadow player discovered')
assert.equal(ask('key-pause').playing, false)
assert.equal(ask('play', key).playing, true)
const beforeFrame = visits
assert.equal(ask('frame', key).width, 0.4)
assert.equal(visits, beforeFrame, 'a floating refresh does not scan the page')
for (const layer of [document, outer, inner]) {
    const hit = layer.hit
    layer.hit = {}
    assert.equal(ask('frame', key), null, 'overlay at any depth prevents framing')
    layer.hit = hit
}
for (const flag of ['mediaKeys', 'disablePictureInPicture']) {
    video[flag] = true
    assert.equal(ask('frame', key), null)
    video[flag] = false
}
document.featurePolicy.allowsFeature = () => false
assert.equal(ask('frame', key), null)
document.featurePolicy.allowsFeature = () => true
document.visibilityState = 'hidden'
assert.equal(ask('key-pause'), null)
assert.equal(ask('frame', key), null)
document.visibilityState = 'visible'
video.srcObject = {}
assert.equal(ask(), null, 'a camera stream cannot be selected')
assert.equal(ask('play', key), null)
video.srcObject = null
inner.host.shadowRoot = null
assert.equal(ask(), null)
assert.equal(ask('pause', key), null, 'old ticket cannot reach a closed tree')
inner.host.shadowRoot = inner
video.currentSrc = 'blob:replacement'
assert.equal(ask('pause', key), null)
assert.equal(video.paused, false)
video.isConnected = false
const iframe = attach(document, {tagName: 'IFRAME', contentDocument: root(null)})
player(iframe.contentDocument)
assert.equal(ask(), null)

const live = player(document)
live.duration = Infinity
live.seekable = ranges([100,125], [150,180])
live.currentTime = 120
live.buffered = ranges([110,122])
const sample = ask()
assert.equal(sample.live, true)
assert.equal(sample.windowStart, 100)
assert.equal(sample.duration, 80)
assert.equal(sample.position, 20)
assert.equal(sample.buffered, 22)
assert.equal(ask('frame', sample.key).seekable, true)
const id = sample.key
ask('skip', id, 10)
assert.equal(live.currentTime, 150, 'forward crosses gap')
ask('key-skip', 0, -10)
assert.equal(live.currentTime, 125, 'rewind crosses gap')
ask('seek', id, 142)
assert.equal(live.currentTime, 150, 'absolute seek snaps to nearest edge')
live.seekable = ranges([115,200])
ask('seek', id, sample.windowStart + 35)
assert.equal(live.currentTime, 135, 'preserve the intended instant during a drag')
ask('seek', id, sample.windowStart)
assert.equal(live.currentTime, 115, 'expired time clamps to the new start')
ask('live', id)
assert.equal(live.currentTime, 200, 'jump uses fresh live edge')
ask('key-stop')
assert.equal(live.currentTime, 115)
assert.equal(live.paused, true)
live.seekable = ranges()
assert.equal(ask().seekable, false)
assert.equal(ask().duration, 0)
assert.equal(ask('skip', id, 10).key, id, 'losing the range does not close the player')
assert.equal(live.currentTime, 115)
live.duration = 200
live.seekable = ranges([10,60], [80,195])
assert.equal(ask().live, false)
assert.equal(ask().duration, 200)
ask('seek', id, 0)
assert.equal(live.currentTime, 10)
ask('seek', id, 200)
assert.equal(live.currentTime, 195)
live.currentTime = 25
ask('live', id)
assert.equal(live.currentTime, 25, 'a live command cannot move an ended broadcast')

document.nodes = Array(100000).fill({tagName: 'DIV'})
visits = 0
assert.equal(ask(), null)
assert.ok(visits > 0 && visits <= 8192, 'discovery has a shared work limit')
const late = player(document)
assert.ok(ask()?.key, 'ordinary players remain discoverable beyond the open-tree walk budget')
assert.equal(ask('key-pause').playing, false)
assert.equal(late.paused, true)
console.log('Feria media controls passed shadow, framing, identity, DVR and recording checks')
