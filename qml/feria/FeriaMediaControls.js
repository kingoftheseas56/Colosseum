.pragma library

// The application world keeps the selected element and its source in the
// document. Return only a ticket and playback properties. A recycled element
// with new media needs a fresh ticket, even on a single-page site.
var transport = `(function(action, key, value, framed) {
    // A window media key chooses and controls a player in one operation.
    // No scan of other tabs and no native round trip to a changed element.
    const keyboard = action.startsWith("key-")
    if (keyboard && (self !== top || document.visibilityState !== 'visible')) return null
    const ledger = globalThis.__feriaControls || (globalThis.__feriaControls = {
        serial: 0, items: new WeakMap(), targets: new Map()
    })
    function remember(m) {
        let record = ledger.items.get(m)
        if (!record || record.source !== m.currentSrc || record.stream !== m.srcObject) {
            record = {key: ++ledger.serial, source: m.currentSrc, stream: m.srcObject, denied: false,
                trackKeys: new WeakMap()}
            ledger.items.set(m, record)
            m.addEventListener('emptied', function() { ledger.items.delete(m) }, {once:true})
        }
        return record
    }
    function available(media) {
        return media?.isConnected && !media.error && media.readyState && media.currentSrc && !media.srcObject
    }
    // Both discovery and subsequent commands stay inside the top document's
    // open trees. Check the whole hit path: an overlay can cover a shadow host.
    function reachable(node, point) {
        for (let depth = 0; depth <= 5; ++depth) {
            const root = node.getRootNode()
            if (point && root.elementFromPoint?.(point.x, point.y) !== node) return false
            if (root === document) return true
            if (root.host?.shadowRoot !== root) return false
            node = root.host
        }
        return false
    }
    let m = null
    let highest = -1
    function consider(media) {
        if (!available(media)) return
        let score = (media.paused ? 0 : 8) + (media.currentTime > 0 && !media.ended ? 4 : 0)
            + (media.controls ? 2 : 0) + (media.clientWidth && media.clientHeight ? 1 : 0)
        if (keyboard) {
            if (media.paused && !media.controls && !media.played.length) return
            if (!media.paused) score += media.muted || !media.volume ? 16 : 32
            if (ledger.lastKey && ledger.items.get(media)?.key === ledger.lastKey) score += 8
        }
        if (score > 0 && score > highest) { m = media; highest = score }
    }
    // One budget across all open roots, without enumerating every DOM node.
    // A keyed action (including the floating view's timer) never walks the DOM.
    let remaining = 4096
    function visit(root, depth) {
        const walker = document.createTreeWalker(root, NodeFilter.SHOW_ELEMENT)
        let node
        while (remaining > 0 && (node = walker.nextNode())) {
            --remaining
            if (node.tagName === 'VIDEO' || node.tagName === 'AUDIO') consider(node)
            else if (depth < 5 && node.shadowRoot) visit(node.shadowRoot, depth + 1)
        }
    }
    if (action === 'pick') {
        // Only the actual hit video in the top document is eligible. A frame,
        // overlay or closed shadow host must never fall back to another player.
        const [x, y] = value
        m = document.elementFromPoint(x, y)
        for (let depth = 0; m?.shadowRoot && depth < 5; ++depth)
            m = m.shadowRoot.elementFromPoint(x, y)
        if (m?.tagName !== 'VIDEO' || !available(m)) return null
        action = 'frame'
    } else if (key) {
        m = ledger.targets.get(key)?.deref()
        if (!available(m) || !reachable(m) || remember(m).key !== key) return null
    } else {
        if (!keyboard && action !== 'read') return null
        visit(document, 0)
        // Preserve the document's native media lookup on long pages even
        // when the bounded shadow-root search stopped before the player.
        if (!remaining) {
            for (const media of document.querySelectorAll('video,audio')) consider(media)
        }
        if (!m) return null
    }
    const record = remember(m)
    if (!ledger.targets.has(record.key)) {
        if (ledger.targets.size >= 16) ledger.targets.delete(ledger.targets.keys().next().value)
        ledger.targets.set(record.key, new WeakRef(m))
    }
    // The slider is relative to the live window. Commands carry absolute media
    // times and always consult a fresh snapshot, even while that window slides.
    const live = m.duration === Infinity
    const ranges = m.seekable
    const first = ranges.length ? ranges.start(0) : 0
    const last = ranges.length ? ranges.end(ranges.length - 1) : 0
    const seekable = (live || m.duration > 0) && Number.isFinite(first) && Number.isFinite(last) && last > first
    const windowStart = live && seekable ? first : 0
    const duration = live ? (seekable ? last - first : 0) : Number.isFinite(m.duration) ? m.duration : 0
    function offset(time) {
        return Number.isFinite(time) ? Math.max(0, Math.min(duration, time - windowStart)) : 0
    }
    // TimeRanges is sorted and disjoint. Skips cross gaps in the requested
    // direction; dragging to a gap chooses its nearer boundary.
    function destination(time, direction) {
        if (time <= first) return first
        if (time >= last) return last
        let lo = 0, hi = ranges.length - 1
        while (lo < hi) {
            const mid = Math.floor((lo + hi) / 2)
            if (ranges.end(mid) < time) lo = mid + 1
            else hi = mid
        }
        const next = ranges.start(lo)
        if (time >= next) return time
        const previous = ranges.end(lo - 1)
        return direction > 0 || (!direction && next - time < time - previous) ? next : previous
    }
    if (keyboard) {
        action = action.substring(4)
        if (!key) key = record.key
        ledger.lastKey = record.key
        if (action === 'toggle') action = m.paused ? 'play' : 'pause'
    }
    // Frame the existing page item only. The host gets a rectangle, never
    // pixels, a media URL or a separate player. Ignore protected media and
    // honor element and document opt-outs from picture-in-picture.
    const video = m.tagName === 'VIDEO' && m.videoWidth > 0 && m.videoHeight > 0
        && !m.mediaKeys && !m.disablePictureInPicture && !m.hasAttribute('disablepictureinpicture')
        && document.featurePolicy?.allowsFeature('picture-in-picture') !== false
    function playback() {
        let buffered = -1
        const cache = m.buffered
        for (let i = 0; i < Math.min(128, cache.length); ++i) {
            if (cache.start(i) <= m.currentTime && m.currentTime <= cache.end(i)) {
                buffered = offset(cache.end(i))
                break
            }
        }
        return {key:record.key, playing:!m.paused, volume:m.volume, denied:record.denied,
            position:offset(m.currentTime), duration, live, windowStart, seekable, buffered}
    }
    // A page may replace or cover the player between a refresh and a click.
    // Re-check framing eligibility before issuing any floating-window command.
    let rectangle
    if (action === 'frame' || framed) {
        if (!video || document.fullscreenElement || document.visibilityState !== 'visible') return null
        const b = m.getBoundingClientRect()
        if (b.width < 96 || b.height < 54 || b.left < -0.5 || b.top < -0.5 ||
            b.right > innerWidth + 0.5 || b.bottom > innerHeight + 0.5) return null
        if (!reachable(m, {x:b.left + b.width / 2, y:b.top + b.height / 2})) return null
        rectangle = {x:b.left / innerWidth, y:b.top / innerHeight,
            width:b.width / innerWidth, height:b.height / innerHeight}
        if (action === 'frame') return {...rectangle, ...playback()}
    }
    // Only expose labels and short-lived IDs. A playlist can replace or
    // reorder tracks at the same address while a menu is open.
    const options = []
    const tracks = []
    const clean = (s, n) => String(s || '').slice(0, n)
        .replace(/[\\x00-\\x1f\\x7f\\u202a-\\u202e\\u2066-\\u2069]/g, ' ').trim()
    for (let i = 0; !framed && i < Math.min(m.textTracks.length, 128) && tracks.length < 64; ++i) {
        const track = m.textTracks[i]
        if (track.kind !== 'captions' && track.kind !== 'subtitles') continue
        let id = record.trackKeys.get(track)
        if (!id) {
            id = ++ledger.serial
            record.trackKeys.set(track, id)
        }
        const language = clean(track.language, 22)
        const label = clean(track.label, 80)
        tracks.push(track)
        options.push({id: id, label: label && language && label !== language ? label + ' · ' + language
            : label || language || ('Track ' + tracks.length)})
    }
    if (action !== 'read') {
        if (record.key !== key) return null
        record.denied = false
        try {
            if (action === 'pause') m.pause()
            else if (action === 'stop') {
                m.pause()
                if (seekable) m.currentTime = first
            }
            else if (action === 'play') {
                const promise = m.play()
                if (promise) promise.catch(() => {record.denied = true})
            } else if (action === 'mute') m.muted = !!value
            else if (action === 'loop') m.loop = !!value
            else if (action === 'speed' && [0.5,0.75,1,1.25,1.5,1.75,2].includes(value)) m.playbackRate = value
            else if (action === 'volumeStep' && (value === 1 || value === -1)) {
                m.volume = Math.min(1, Math.max(0, Math.round(m.volume * 10 + value) / 10))
            }
            else if (action === 'caption') {
                const choice = options.findIndex(item => item.id === value)
                if (value !== 0 && choice < 0) return null
                for (let i = 0; i < tracks.length; ++i) {
                    if (i === choice) tracks[i].mode = 'showing'
                    else if (tracks[i].mode === 'showing') tracks[i].mode = 'disabled'
                }
            }
            // A lost seek window does not invalidate the player. Return the
            // latest state so the controls disable seeking without closing.
            else if (action === 'live') {
                if (live && seekable) m.currentTime = last
            } else if (action === 'seek' && Number.isFinite(value)) {
                if (seekable) m.currentTime = destination(value, 0)
            } else if (action === 'skip' && Number.isFinite(value)) {
                if (seekable) m.currentTime = destination(m.currentTime + value, value)
            } else return null
        } catch (_) {record.denied = true}
    }
    if (!m.paused) record.denied = false
    if (framed) return {...rectangle, ...playback()}
    const quality = m.getVideoPlaybackQuality?.()
    return {...playback(), kind:m.tagName === 'VIDEO' ? 'Video' : 'Audio', video:video,
        captions:JSON.stringify(options), activeTrack:1 + tracks.findIndex(t => t.mode === 'showing'),
        width:m.videoWidth || 0, height:m.videoHeight || 0,
        frames:quality?.totalVideoFrames || 0, dropped:quality?.droppedVideoFrames || 0,
        muted:m.muted, loop:m.loop, speed:m.playbackRate}
})`

function request(action, key, value, framed) {
    return transport + "(" + JSON.stringify(String(action)) + "," +
        JSON.stringify(Number(key)) + "," + JSON.stringify(Number(value)) + "," + !!framed + ")"
}

function videoAt(x, y) {
    return transport + '("pick",0,' + JSON.stringify([Number(x), Number(y)]) + ',false)'
}
