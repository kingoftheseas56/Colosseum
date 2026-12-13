function commands() {
    const sessionId = "required string playback session ID from playback.open"
    const accepted = "accepted and sessionId; poll video.state to observe the change"
    return [
        { name: "video.state", description: "Read the active Lanista video and its loaded tracks",
          arguments: { sessionId: sessionId }, returns: "Playback status, timeline and active controls" },
        { name: "video.set-speed", description: "Set playback speed",
          arguments: { sessionId: sessionId, speed: "required number, 0.25 to 3 times normal speed" }, returns: accepted },
        { name: "video.select-audio-track", description: "Select a loaded audio track for this playback",
          arguments: { sessionId: sessionId, trackId: "required string audio track ID from video.state" }, returns: accepted },
        { name: "video.select-subtitle-track", description: "Select a loaded subtitle track or turn subtitles off",
          arguments: { sessionId: sessionId, trackId: "required string subtitle track ID from video.state, or off" }, returns: accepted },
        { name: "video.set-volume", description: "Set the player volume",
          arguments: { sessionId: sessionId, volume: "required integer percent, 0 to 100" }, returns: accepted },
        { name: "video.set-muted", description: "Mute or unmute the video player",
          arguments: { sessionId: sessionId, muted: "required boolean" }, returns: accepted },
        { name: "video.step-frame", description: "Step one decoded frame while paused",
          arguments: { sessionId: sessionId, direction: "required string, forward or backward" }, returns: accepted }
    ]
}

function trackSummary(tracks, selectedId) {
    const items = []
    for (let i = 0; i < Math.min(tracks.length, 32); ++i) {
        const track = tracks[i]
        const lang = String(track.lang || "")
        items.push({
            id: String(track.id),
            language: /^[a-z]{2,3}(-[a-z0-9]{2,8}){0,2}$/i.test(lang) ? lang : null,
            selected: String(track.id) === selectedId
        })
    }
    return { items: items, count: tracks.length }
}

function trackExists(tracks, trackId) {
    for (let i = 0; i < tracks.length; ++i) {
        if (String(tracks[i].id) === trackId)
            return true
    }
    return false
}

function run(win, command, args) {
    if (!args || typeof args.sessionId !== "string" || !args.sessionId.trim())
        return { error: "BAD_ARGUMENT", message: "A playback sessionId is required." }

    const state = win.lanistaPlayback({ isolated: true, command: "state", sessionId: args.sessionId })
    if (state.error)
        return state

    if (state.status !== "playing" && state.status !== "paused") {
        if (command === "video.state") {
            state.controls = null
            return state
        }
        return { error: "PLAYER_NOT_READY", message: "The requested video is not ready for video controls." }
    }

    const player = win.playerLayerRef.item
    const backend = player && player.lanistaVideoBackend
    if (!backend)
        return { error: "VIDEO_UNAVAILABLE", message: "The active player has no video control adapter." }

    if (command === "video.state") {
        const audioTrackId = trackExists(backend.audioTracks, backend.audioTrack) ? backend.audioTrack : null
        const subtitleTrackId = trackExists(backend.subtitleTracks, backend.subtitleTrack) ? backend.subtitleTrack : null
        state.controls = {
            speed: backend.speed,
            volume: backend.volume,
            muted: backend.mute,
            frameStepping: player.supportsPlayerCapability("frameStepping"),
            audioTrackId: audioTrackId || null,
            subtitleTrackId: subtitleTrackId || null,
            audioTracks: trackSummary(backend.audioTracks, audioTrackId),
            subtitleTracks: trackSummary(backend.subtitleTracks, subtitleTrackId)
        }
        return state
    }

    if (player.watchPartySyncActive)
        return { error: "WATCH_PARTY_ACTIVE", message: "Leave Watch Party before driving local playback." }

    switch (command) {
    case "video.set-speed":
        if (!Number.isFinite(args.speed) || args.speed < 0.25 || args.speed > 3)
            return { error: "BAD_ARGUMENT", message: "Speed must be between 0.25 and 3." }
        backend.speed = args.speed
        break
    case "video.select-audio-track":
        if (typeof args.trackId !== "string" || !trackExists(backend.audioTracks, args.trackId))
            return { error: "BAD_ARGUMENT", message: "Supply an audio track ID from the loaded video." }
        player.pickAudioTrack(args.trackId, false)
        break
    case "video.select-subtitle-track":
        if (args.trackId === "off") {
            player.turnSubtitlesOff(false)
            break
        }
        if (typeof args.trackId !== "string" || args.trackId.indexOf("ext:") === 0 ||
                !trackExists(backend.subtitleTracks, args.trackId))
            return { error: "BAD_ARGUMENT", message: "Supply a loaded subtitle track ID or off." }
        player.pickSubtitleTrack(args.trackId, false)
        break
    case "video.set-volume":
        if (!Number.isInteger(args.volume) || args.volume < 0 || args.volume > 100)
            return { error: "BAD_ARGUMENT", message: "Volume must be a whole number from 0 to 100." }
        backend.volume = args.volume
        break
    case "video.set-muted":
        if (typeof args.muted !== "boolean")
            return { error: "BAD_ARGUMENT", message: "Muted must be true or false." }
        backend.mute = args.muted
        break
    case "video.step-frame":
        if (args.direction !== "forward" && args.direction !== "backward")
            return { error: "BAD_ARGUMENT", message: "Direction must be forward or backward." }
        if (!player.supportsPlayerCapability("frameStepping"))
            return { error: "UNSUPPORTED", message: "This player does not support frame stepping." }
        if (state.status !== "paused")
            return { error: "PLAYER_NOT_PAUSED", message: "Pause the video before stepping a frame." }
        if (args.direction === "forward")
            backend.frameStep()
        else
            backend.frameBackStep()
        break
    default:
        return { error: "UNKNOWN_COMMAND", message: "Unknown Lanista video command." }
    }

    return { accepted: true, sessionId: state.sessionId }
}
