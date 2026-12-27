#pragma once
#include <QByteArray>

namespace FeriaFixtures {
// Create a short, silent VP8 clip in the disposable renderer. The red page
// and green video distinguish a framed player from a scaled browser tab.
// No camera, microphone, external asset, or preinstalled decoder pack.
inline QByteArray silentVideo()
{
    return QByteArrayLiteral(R"HTML(<!doctype html><title>Preparing video</title>
<body style="margin:0;background:#ae1021">
<video width="416" height="234" id="movie" muted loop
 style="display:block;position:absolute;left:98px;top:88px"></video>
<script>
const movie = document.querySelector("video")
const caption = movie.addTextTrack("captions","English","en")
caption.addCue(new VTTCue(0, 18, "A white square on green"))
caption.mode = "disabled"
const namePlayer = () => {
    const title = caption.mode === "showing" ? "Captions visible" :
        movie.paused ? "Silent video paused" : "Silent video playing"
    if (movie.readyState && document.title !== title) document.title = title
}
movie.onplaying = namePlayer
movie.onpause = namePlayer
movie.textTracks.onchange = namePlayer
const canvas = document.createElement("canvas")
canvas.width = 320; canvas.height = 180
const ctx = canvas.getContext("2d")
const feed = canvas.captureStream(20)
const rec = new MediaRecorder(feed, {mimeType:"video/webm;codecs=vp8"})
const chunks = []
rec.ondataavailable = e => {if (e.data.size) chunks.push(e.data)}
rec.onstop = () => {
    for (const track of feed.getTracks()) track.stop()
    const video = document.querySelector("video")
    video.src = URL.createObjectURL(new Blob(chunks, {type:"video/webm"}))
    video.play().catch(error => document.title = "failed " + error.name)
}
rec.start()
let time = 0
const paint = setInterval(() => {
    ctx.fillStyle = "#189951"; ctx.fillRect(0,0,320,180)
    ctx.fillStyle = "#ffffff"; ctx.fillRect(time * 8, 20, 8, 12)
    if (++time === 25) {clearInterval(paint);rec.stop()}
}, 48)
</script></body>)HTML");
}
} // namespace FeriaFixtures
