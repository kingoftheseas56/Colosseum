import QtQuick
import "file:///__APP__/qml" as App
import "file:///__APP__/qml/reader2" as Books

Window {
    id: test
    width: 1024; height: 720; visible: true
    readonly property string key: "recorded-speech"
    readonly property string folder: "__FIXTURES__/"
    property int stage: -1
    property int words: 0
    property int lastWord: -1
    property bool readyForPlayback: false

    function child(item, name) {
        if (item.objectName === name) return item
        for (const c of item.children) {
            const match = child(c, name)
            if (match) return match
        }
        return null
    }

    App.AudiobookSession { id: player }
    Books.ReaderShell {
        id: shell
        anchors.fill: parent
        audioSession: player
        audiobookCatalogue: null
        audioPairingStore: null
        audioPairing: ({pairKey:"speech|test", recordingKey:test.key})
        audiobookDownloads: ({
            isDownloaded: k => k === test.key,
            localFiles: k => [test.folder + "speech.wav"],
            downloadedAudiobooks: () => []
        })
    }
    Connections {
        target: ReadAlong
        function onReadyAt(ms) { test.readyForPlayback = true }
        function onPaintRequested(cue) {
            if (cue.spineHref === "first.xhtml" && cue.word.start > test.lastWord) {
                test.lastWord = cue.word.start
                test.words++
            }
        }
    }

    Component.onCompleted: {
        if (!ReadAlong.available || !shell.nativeModule
                || shell.nativeModule.status === Component.Error) {
            console.error("Missing Windows reader runtime", shell.nativeModule?.errorString())
            Qt.exit(2)
            return
        }
        AccountController.continueWithoutAccount()
    }
    Timer {
        interval: 100; running: true; repeat: true
        onTriggered: {
            if (test.stage < 0 && !shell.personalStateSealed) {
                test.stage = 0
                shell.openBook(test.folder + "passages.epub", "")
            } else if (test.stage === 0) {
                const reader = test.child(shell, "nativeEpubReader")
                if (!shell.nativeReaderActive || !reader || !reader.loaded || !reader.indexed) return
                const hits = reader.engine.findText("scarlet lantern")
                if (hits.length !== 2 || reader.engine.pageCount < 1) { Qt.exit(3); return }
                reader.jumpTo(hits[1])
                if (reader.chapterIndex !== 1 || reader.pageIndex < 1) { Qt.exit(4); return }
                console.warn("INSTALLED_READER4_OK", reader.chapterIndex, reader.pageIndex)
                // Hosted Windows runners can lack an audio endpoint. Keep mpv's timed playback.
                const audio = test.child(player, "vinylHandoffAudiobookPlayer")
                if (!audio || audio.setPropertyBlocking("options/ao", "null") < 0) {
                    console.error("Could not configure timed test audio output")
                    Qt.exit(6)
                    return
                }
                test.stage = 1
                player.mute = true
                player.openFor(test.key, {title:"Recorded speech"}, false, [test.folder + "speech.wav"])
            } else if (test.stage === 1 && player.position > 0.3 && !player.paused) {
                player.suspendForAudioHandoff()
                shell.bookMeta = {title:"Recorded speech", resume:{readAlongKey:test.key}}
                shell.openBook(test.folder + "speech.epub", test.key)
                test.stage = 2
            } else if (test.stage === 2 && test.readyForPlayback && !player.paused
                       && player.position > 3 && test.words >= 8 && shell.canStartSync
                       && !ReadAlong.buffering && !ReadAlong.error && test.child(shell, "readAlongHud")) {
                console.warn("INSTALLED_READALONG_OK", test.words, player.position)
                stop()
                Qt.exit(0)
            }
        }
    }
    Timer {
        interval: 90000; running: true
        onTriggered: {
            console.error("Reader test timeout", test.stage, shell.personalStateSealed, shell.bookReady,
                shell.nativeModule?.errorString(), shell.canStartSync, player.position, player.paused,
                player.loadError, ReadAlong.error, test.words, test.readyForPlayback)
            Qt.exit(5)
        }
    }
}
