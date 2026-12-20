.pragma library

// This runs only on demand inside the browser's isolated JavaScript world.
// Return numbers only. Keep the previous counter sample in that world.
const probe = `
(function(run) {
    if (document.visibilityState !== "visible") return null;
    let best = null;
    function visit(root, x, y, clip, depth) {
        if (!root || depth > 5) return;
        const nodes = root.querySelectorAll("video,iframe,frame");
        for (const node of root.matches?.("video") ? [root, ...nodes] : nodes) {
            if (!node.checkVisibility({checkOpacity: true, checkVisibilityCSS: true, contentVisibilityAuto: true})) continue;
            const box = node.getBoundingClientRect();
            const left = Math.max(clip.left, x + box.left);
            const top = Math.max(clip.top, y + box.top);
            const right = Math.min(clip.right, x + box.right);
            const bottom = Math.min(clip.bottom, y + box.bottom);
            if (right <= left || bottom <= top) continue;
            if (node.localName !== "video") {
                // An inaccessible frame has a null contentDocument.
                visit(node.contentDocument, x + box.left + node.clientLeft,
                    y + box.top + node.clientTop, {left, top, right, bottom}, depth + 1);
                continue;
            }
            if (node.paused || node.ended || node.seeking || node.readyState < 2
                || !node.videoWidth || !node.videoHeight) continue;
            const area = (right - left) * (bottom - top);
            if (!best || area > best.area)
                best = {video: node, box, area, left, top, right, bottom};
        }
        // Most players expose a light-DOM video. Search bounded open shadow
        // trees only when no visible candidate was found.
        if (!best) {
            for (const host of Array.from(root.querySelectorAll("*")).slice(0, 1500))
                if (host.shadowRoot) visit(host.shadowRoot, x, y, clip, depth + 1);
        }
    }
    visit(document.fullscreenElement || document, 0, 0, {
        left: 0, top: 0, right: innerWidth, bottom: innerHeight
    }, 0);
    const prev = globalThis.__feriaPreviewVideoStats;
    if (!best) {
        delete globalThis.__feriaPreviewVideoStats;
        return null;
    }
    const video = best.video;
    const quality = video.getVideoPlaybackQuality?.();
    const total = quality?.totalVideoFrames ?? null;
    const dropped = quality?.droppedVideoFrames ?? null;
    const shown = total === null || dropped === null ? null : total - dropped;
    const decodedBytes = Number.isFinite(video.webkitVideoDecodedByteCount)
        ? video.webkitVideoDecodedByteCount : null;
    const now = performance.now();
    const position = video.currentTime;
    const intrinsicWidth = video.videoWidth;
    const intrinsicHeight = video.videoHeight;
    globalThis.__feriaPreviewVideoStats = {run, ref: new WeakRef(video), src: video.currentSrc,
        now, position, shown, decodedBytes, intrinsicWidth, intrinsicHeight, rate: video.playbackRate};
    let fps = null;
    let bitrate = null;
    if (prev && prev.run === run && prev.ref.deref() === video && prev.src === video.currentSrc
        && prev.intrinsicWidth === intrinsicWidth && prev.intrinsicHeight === intrinsicHeight
        && prev.rate === video.playbackRate) {
        const elapsed = (now - prev.now) / 1000;
        const mediaSeconds = position - prev.position;
        // Reject stalls, seek jumps, counter resets and interrupted sampling.
        if (mediaSeconds === 0) return null;
        if (elapsed >= 0.25 && elapsed <= 2.5 && mediaSeconds > 0
            && Math.abs(mediaSeconds - elapsed * video.playbackRate) <= 0.45) {
            if (shown !== null && prev.shown !== null && shown >= prev.shown)
                fps = (shown - prev.shown) / elapsed;
            // Chromium's count covers source video bytes processed by the
            // decoder. Its rate is an estimate, with decoder buffering.
            if (decodedBytes !== null && prev.decodedBytes !== null && decodedBytes > prev.decodedBytes)
                bitrate = (decodedBytes - prev.decodedBytes) * 8 / mediaSeconds;
        }
    }
    return {intrinsicWidth, intrinsicHeight, displayWidth: Math.round(best.box.width),
        displayHeight: Math.round(best.box.height), left: best.left, top: best.top,
        right: best.right, bottom: best.bottom, fps, dropped, total, bitrate};
})
`

function read(run) {
    return probe + "(" + JSON.stringify(run) + ")"
}
