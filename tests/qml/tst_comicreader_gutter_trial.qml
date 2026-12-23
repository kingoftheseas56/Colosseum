import QtQuick
import QtTest
import "../../qml/comicreader" as Reader
import "../../qml/comicreader/GutterPassage.js" as Passage

Item {
    width: 1000
    height: 600
    QtObject {
        id: pages
        property var requested: []
        signal pageReady(int page)
        function setVisible(indices) { requested = indices }
        function imageUrl(page, tier) { return Qt.resolvedUrl("../comicreader_fixtures/page-200x300.png") }
    }
    Reader.ComicReaderGutterTrial {
        id: trial
        anchors.fill: parent
        core: pages
        paused: true
    }
    TestCase {
        name: "ComicReaderGutterTrial"
        when: windowShown
        function test_liveComparison() {
            tryCompare(trial, "ready", true)
            compare(pages.requested.join(","), "55,56")
            trial.forceActiveFocus()
            trial.advance(1050)
            verify(trial.ink !== null)
            const paper = findChild(trial, "gutterTrialPaper")
            const guideScale = paper.scale
            const word = trial.ink.box
            keyClick(Qt.Key_2)
            compare(trial.preset, 1)
            verify(paper.scale < guideScale)
            compare(trial.ink.box, word)
            const fullX = paper.x
            const fullY = paper.y
            trial.advance(Passage.beats[0].duration)
            compare(trial.beatIndex, 1)
            compare(paper.x, fullX)
            compare(paper.y, fullY)

            keyClick(Qt.Key_3)
            const rowY = paper.y
            trial.advance(Passage.beats[1].duration)
            compare(paper.y, rowY)
            while (trial.beatIndex < 5)
                trial.advance(trial.beat.duration - trial.elapsed)
            compare(trial.beat.page, 1)
            trial.advance(600)
            verify(paper.y < rowY)
            const crossingY = paper.y
            keyPress(Qt.Key_Space)
            compare(trial.overview, true)
            compare(paper.x, fullX)
            compare(paper.y, fullY)
            trial.paused = false
            wait(100)
            compare(trial.elapsed, 600)
            trial.paused = true
            keyRelease(Qt.Key_Space)
            compare(paper.y, crossingY)
            keyClick(Qt.Key_1)
            compare(trial.elapsed, 600)
            trial.advance(600)
            verify(trial.ink !== null)
            trial.advance(60000)
            compare(trial.finished, true)
            compare(trial.beatIndex, Passage.beats.length - 1)
            compare(trial.ink, null)
            compare(trial.beat.bubble, null)
            keyClick(Qt.Key_2)
            compare(trial.finished, true)
            trial.replay()
            compare(trial.beatIndex, 0)
            compare(trial.elapsed, 0)
        }
    }
}
