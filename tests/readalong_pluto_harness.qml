// Run with Developer Edition as the QML entry point using isolated AppData.
import QtQuick
import "../qml/reader2" as Reader
import "../qml/reader2/Reader2Logic.js" as Logic

Window {
    id: probe
    width: 1000
    height: 720
    visible: true
    title: "Read Along PlutoBook proof"
    property var chapters: []
    property int phase: 0
    property int motion: 0
    property bool seekChecked: false

    function fail(reason) {
        console.error("PLUTO_READALONG_FAIL " + reason)
        Qt.exit(1)
    }

    Reader.PlutoSurface {
        id: surface
        anchors.fill: parent
        prefs: { "paper": "parchment", "typeface": "Georgia", "motion": Logic.motionEffects[probe.motion] }
        pixels: 24
        paused: true
        onLayoutFailed: probe.fail("layout failed")
        onSeek: location => {
            if (location.spineHref !== surface.href || location.canonicalStart >= location.canonicalEnd)
                probe.fail("seek did not return a canonical word range")
            else
                probe.seekChecked = true
        }
        onRelocated: (offset, page, count, cause) => {
            if (probe.phase === 0) {
                if (surface.pages.length === 0 || surface.cue || offset !== 0)
                    probe.fail("opening prose needs a narration cue")
                else {
                    probe.phase = 1
                    // Resize and move to a passage in a different spine entry.
                    surface.pixels = 27
                    surface.openChapter(probe.chapters[1].href, 10, "programmatic")
                }
            } else if (probe.phase === 1 && surface.href === probe.chapters[1].href) {
                if (offset !== 10 || surface.pages.length === 0)
                    probe.fail("chapter and anchor restore")
                else {
                    probe.phase = 2
                    Qt.callLater(probe.startEffects)
                }
            }
        }
    }

    function startEffects() {
        const first = surface.pages[0][0]
        surface.jump(first)
        if (!seekChecked) { fail("click-to-seek"); return }
        surface.paint({spineHref: surface.href, word: {start:first.start, end:first.end},
            sentence:{start:first.start, end:first.end}, durationMs:600}, true)
        surface.elapsed = 300
        if (surface.active !== first.id) { fail("cue word differs from the page"); return }
        nextEffect.start()
    }

    Timer {
        id: nextEffect
        interval: 300
        onTriggered: {
            if (surface.effect !== ["Underline","Ink","Focus","Breathe","Magnetic","Ripple","Typewriter"].indexOf(
                        Logic.motionEffects[probe.motion])) {
                probe.fail("motion lookup")
                return
            }
            surface.grabToImage(result => {
                if (!result.url.toString()) { probe.fail("could not render " + Logic.motionEffects[probe.motion]); return }
                console.info("PLUTO_EFFECT_RENDERED " + Logic.motionEffects[probe.motion])
                if (++probe.motion === Logic.motionEffects.length) {
                    probe.phase = 3
                    PlutoReadAlong.open(Qt.resolvedUrl("missing-readalong-proof.epub").toString())
                } else {
                    nextEffect.start()
                }
            })
        }
    }
    Timer { interval: 15000; running: true; onTriggered: probe.fail("timed out") }
    Connections {
        target: PlutoReadAlong
        function onOpened(chapters, title, author, error) {
            if (probe.phase === 3) {
                if (chapters.length || !error) probe.fail("missing EPUB did not report an error")
                else {
                    console.info("PLUTO_READALONG_PASS")
                    Qt.exit(0)
                }
                return
            }
            if (error || chapters.length < 2) probe.fail(error || "missing spine entries")
            else {
                probe.chapters = chapters
                surface.openChapter(chapters[0].href, 0, "programmatic")
            }
        }
    }
    Component.onCompleted: PlutoReadAlong.open(Qt.resolvedUrl("../native/reader4/tests/passages.epub").toString())
}
