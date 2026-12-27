.pragma library

// The application world keeps the selected element and its source in the
// document. Return only a ticket and playback properties. A recycled element
// with new media needs a fresh ticket, even on a single-page site.
var transport = `(function(action, key, value) {
    // A window media key chooses and controls a player in one operation.
    // No scan of other tabs and no native round trip to a changed element.
    const keyboard = action.startsWith("key-")
    if (keyboard && (self !== top || document.visibilityState !== 'visible')) return null
    const ledger = globalThis.__feriaControls || (globalThis.__feriaControls = {
        serial: 0, items: new WeakMap()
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
    let selected = null
    let highest = -1
    // Address the main document only. Never cross frames or expose a URL,
    // a media stream, cue text or the contents of a player to the host.
    for (const media of document.querySelectorAll('video, audio')) {
        if (!media.isConnected || media.error || !media.readyState || !media.currentSrc || media.srcObject) continue
        if (action !== 'read' && (!keyboard || key)) {
            if (remember(media).key === key) { selected = media; break }
            continue
        }
        let score = (media.paused ? 0 : 8) + (media.currentTime > 0 && !media.ended ? 4 : 0)
            + (media.controls ? 2 : 0) + (media.clientWidth && media.clientHeight ? 1 : 0)
        if (keyboard) {
            if (media.paused && !media.controls && !media.played.length) continue
            if (!media.paused) score += media.muted || !media.volume ? 16 : 32
            if (ledger.lastKey && ledger.items.get(media)?.key === ledger.lastKey) score += 8
        }
        if (score > 0 && score > highest) { selected = media; highest = score }
    }
    if (!selected) return null
    const m = selected
    const record = remember(m)
    const duration = Number.isFinite(m.duration) ? m.duration : 0
    const seekable = duration > 0 && m.seekable.length > 0
    if (keyboard) {
        action = action.substring(4)
        if (!key) key = record.key
        ledger.lastKey = record.key
        if (action === 'toggle') action = m.paused ? 'play' : 'pause'
        if (action === 'skip') {
            if (!seekable) return null
            value = m.currentTime + value
            action = 'seek'
        }
    }
    // Frame the existing page item only. The host gets a rectangle, never
    // pixels, a media URL or a separate player. Ignore protected media and
    // honor element and document opt-outs from picture-in-picture.
    const video = m.tagName === 'VIDEO' && m.videoWidth > 0 && m.videoHeight > 0
        && !m.mediaKeys && !m.disablePictureInPicture && !m.hasAttribute('disablepictureinpicture')
        && document.featurePolicy?.allowsFeature('picture-in-picture') !== false
    if (action === 'frame') {
        if (!video || document.fullscreenElement || document.visibilityState !== 'visible') return null
        const b = m.getBoundingClientRect()
        if (b.width < 96 || b.height < 54 || b.left < -0.5 || b.top < -0.5 ||
            b.right > innerWidth + 0.5 || b.bottom > innerHeight + 0.5) return null
        if (document.elementFromPoint(b.left + b.width / 2, b.top + b.height / 2) !== m) return null
        return {key:record.key, x:b.left / innerWidth, y:b.top / innerHeight,
            width:b.width / innerWidth, height:b.height / innerHeight, playing:!m.paused,
            denied:record.denied, position:m.currentTime, seekable:seekable}
    }
    // Only expose labels and short-lived IDs. A playlist can replace or
    // reorder tracks at the same address while a menu is open.
    const options = []
    const tracks = []
    const clean = (s, n) => String(s || '').slice(0, n)
        .replace(/[\\x00-\\x1f\\x7f\\u202a-\\u202e\\u2066-\\u2069]/g, ' ').trim()
    for (let i = 0; i < Math.min(m.textTracks.length, 128) && tracks.length < 64; ++i) {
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
                if (seekable) m.currentTime = m.seekable.start(0)
            }
            else if (action === 'play') {
                const promise = m.play()
                if (promise) promise.catch(() => {record.denied = true})
            } else if (action === 'mute') m.muted = !!value
            else if (action === 'loop') m.loop = !!value
            else if (action === 'speed' && [0.5,0.75,1,1.25,1.5,1.75,2].includes(value)) m.playbackRate = value
            else if (action === 'volume' && value >= 0 && value <= 1) m.volume = value
            else if (action === 'caption') {
                const choice = options.findIndex(item => item.id === value)
                if (value !== 0 && choice < 0) return null
                for (let i = 0; i < tracks.length; ++i) {
                    if (i === choice) tracks[i].mode = 'showing'
                    else if (tracks[i].mode === 'showing') tracks[i].mode = 'disabled'
                }
            }
            else if (action === 'seek' && seekable && Number.isFinite(value)) {
                m.currentTime = Math.max(0, Math.min(duration, value))
            } else return null
        } catch (_) {record.denied = true}
    }
    if (!m.paused) record.denied = false
    const quality = m.getVideoPlaybackQuality?.()
    let buffered = -1
    const ranges = m.buffered
    for (let i = 0; i < Math.min(128, ranges.length); ++i) {
        if (ranges.start(i) <= m.currentTime && m.currentTime <= ranges.end(i)) {
            buffered = ranges.end(i)
            break
        }
    }
    return {key:record.key, kind:m.tagName === 'VIDEO' ? 'Video' : 'Audio', video:video,
        captions:JSON.stringify(options), activeTrack:1 + tracks.findIndex(t => t.mode === 'showing'),
        buffered:buffered, width:m.videoWidth || 0, height:m.videoHeight || 0,
        frames:quality?.totalVideoFrames || 0, dropped:quality?.droppedVideoFrames || 0,
        playing:!m.paused, muted:m.muted, loop:m.loop, volume:m.volume, speed:m.playbackRate,
        position:Number.isFinite(m.currentTime) ? m.currentTime : 0, duration:duration,
        seekable:seekable, denied:record.denied}
})`

function request(action, key, value) {
    return transport + "(" + JSON.stringify(String(action)) + "," +
        JSON.stringify(Number(key)) + "," + JSON.stringify(Number(value)) + ")"
}
