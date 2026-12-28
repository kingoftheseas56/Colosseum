#pragma once
#include <QByteArray>

namespace FeriaFixtures {
// The red page and green video distinguish a framed player from a scaled
// browser tab. Decode a fixed silent clip so a busy machine or background
// renderer never has to finish a canvas recording before the first play.
// Recreate the embedded WebM with ffmpeg and base64-encode its bytes:
// ffmpeg -f lavfi -i "color=c=0x189951:size=320x180:rate=12:duration=2"
//   -vf "drawbox=x=16:y=12:w=28:h=16:color=white:t=fill" -an -c:v libvpx
//   -b:v 45k -threads 1 -flags +bitexact -fflags +bitexact -map_metadata -1 clip.webm
inline QByteArray silentVideo()
{
    return QByteArrayLiteral(R"HTML(<!doctype html><title>Preparing video</title>
<body style="margin:0;background:#ae1021">
<video width="416" height="234" id="movie" muted loop
 style="display:block;position:absolute;left:98px;top:88px"></video>
<script>
const movie = document.querySelector("video")
// Lanista sends pointer events to the center of the web view.
if (location.hash === "#center") {
    movie.style.left = "calc(50% - 208px)"
    movie.style.top = "calc(50% - 117px)"
}
if (location.pathname === "/focus-video-shadow") {
    const outer = document.body.appendChild(document.createElement("div")).attachShadow({mode:"open"})
    const inner = outer.appendChild(document.createElement("section")).attachShadow({mode:"open"})
    inner.appendChild(movie)
}
const caption = movie.addTextTrack("captions","English","en")
caption.addCue(new VTTCue(0, 2, "A white rectangle on green"))
caption.mode = "disabled"
const namePlayer = () => {
    const title = caption.mode === "showing" ? "Captions visible" :
        movie.paused ? "Silent video paused" : "Silent video playing"
    if (movie.readyState && document.title !== title) document.title = title
}
movie.onplaying = namePlayer
movie.onpause = namePlayer
movie.textTracks.onchange = namePlayer
const bytes = Uint8Array.from(atob(`
GkXfo59ChoEBQveBAULygQRC84EIQoKEd2VibUKHgQJChYECGFOAZwEAAAAAAAV6EU2bdLpNu4tTq4QVSalmU6yBoU27
i1OrhBZUrmtTrIHGTbuMU6uEElTDZ1OsggEjTbuMU6uEHFO7a1OsggVk7AEAAAAAAABZAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAVSalmoCrXsYMPQkBNgIRMYXZmV0GETGF2ZkSJiECfQAAAAAAAFlSua9iuAQAAAAAAAE/XgQFzxYgAAAAAAAAAAZyB
ACK1nIN1bmSIgQCGhVZfVlA4g4EBI+ODhAT3kNXgkbCCAUC6gbSagQJVsIRVuYEBVe6BAOwBAAAAAAAAAgAAElTDZ9Bz
c81jwItjxYgAAAAAAAAAAWfImEWjh0VOQ09ERVJEh4tMYXZjIGxpYnZweGfIoUWjiERVUkFUSU9ORIeTMDA6MDA6MDIu
MDAwMDAwMDAwAB9DtnVD5ueBAKNBGYEAAIBQFACdASpAAbQAAEcIhYWIhYSIAgIC7OUL+q/gDqivAfxN/GaYA/wH8gLv
/6P/SM/7h/kgzfRBDqcvlK2id0QVHPXoy8tTKWdxAt8lNlSghrqznIIa6s5yCGurOcghrqznIIa6s5yCGurOcghrqznI
Ia6s5yCGurOcghrqznIIa6s5yCGurOcghrqznIIa6s5yCGurOcghrqznIIa6s5yCGurOcghrqznIIXwA/vVXBF/g3fzv
rsATsAT/r40v//oLW+loYfS0LQO0FqFpkJkjFLT/9PjD9roGi2LnRW/+Jj/iNhhvGmb8ItA8LbIO85GNftEnn76TNsMi
F3vHFCD6AtvbEZEMI/+MX/i6fwvBpp8cWsgAo52BAFMAsQIAARAQABgAGFgv9AAIgAQzX61yT5WAAKOdgQCnALECAAEQ
EAAYABhYL/QACIAEM1+tck+VgACjnYEA+gCxAgABEBAAGAAYWC/0AAiABDNfrXJPlYAAo52BAU0AsQIAARAQABgAGFgv
9AAIgAQzX61yT5WAAKOdgQGhALECAAEQEAAYABhYL/QACIAEM1+tck+VgACjnYEB9ACxAgABEBAAGAAYWC/0AAiABDNf
rXJPlYAAo5yBAkcAkQIAARAQFGAAYWC/0AAiABDNfrXJPlYAo52BApsAsQIAARAQABgAGFgv9AAIgAQzX61yT5WAAKOd
gQLuALECAAEQEAAYABhYL/QACIAEM1+tck+VgACjnYEDQQCxAgABEBAAGAAYWC/0AAiABDNfrXJPlYAAo52BA5UAsQIA
ARAQABgAGFgv9AAIgAQzX61yT5WAAKOdgQPoALECAAEQEAAYABhYL/QACIAEM1+tck+VgACjnYEEOwCxAgABEBAAGAAY
WC/0AAiABDNfrXJPlYAAo52BBI8AsQIAARAQABgAGFgv9AAIgAQzX61yT5WAAKOdgQTiALECAAEQEAAYABhYL/QACIAE
M1+tck+VgACjnYEFNQCxAgABEBAAGAAYWC/0AAiABDNfrXJPlYAAo52BBYkAsQIAARAQABgAGFgv9AAIgAQzX61yT5WA
AKOcgQXcAJECAAEQEBRgAGFgv9AAIgAQzX61yT5WAKOdgQYvALECAAEQEAAYABhYL/QACIAEM1+tck+VgACjnYEGgwCx
AgABEBAAGAAYWC/0AAiABDNfrXJPlYAAo52BBtYAsQIAARAQABgAGFgv9AAIgAQzX61yT5WAAKOdgQcpALECAAEQEAAY
ABhYL/QACIAEM1+tck+VgACjnYEHfQCxAgABEBAAGAAYWC/0AAiABDNfrXJPlYAAHFO7a5G7j7OBALeK94EB8YIBePCB
Aw==
`), c => c.charCodeAt(0))
const source = URL.createObjectURL(new Blob([bytes], {type:"video/webm"}))
movie.src = source
movie.play().catch(error => document.title = "failed " + error.name)
</script></body>)HTML");
}
} // namespace FeriaFixtures
