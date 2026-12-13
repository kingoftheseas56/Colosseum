import QtQuick
import QtQuick.Window
import QtTest
import "../../qml"

Item {
    width: 800
    height: 450

    PlayerLoadingScreen {
        id: screen
        anchors.fill: parent
        title: "Fixture title"
        logoUrl: Qt.resolvedUrl("../../assets/addon-logos/tmdb.png")
        backdropUrl: Qt.resolvedUrl("../../assets/addon-logos/comet.png")
    }

    FontLoader {
        id: phoneHud
        source: "../../assets/fonts/selawik/Selawik-Semibold.ttf"
    }

    Window {
        id: layoutWindow
        property bool narrowPortrait: false
        property bool phone: false

        PlayerLoadingScreen {
            id: layoutScreen
            anchors.fill: parent
            active: layoutWindow.visible
            hudFamily: layoutWindow.phone ? phoneHud.name : "Segoe UI"
            title: "One Piece"
            episodeLine: "Luffy! The Man Who's Gonna Be King of the Pirates!"
            statusText: "Buffering 1% · 1.1 MB/s · 25 peers"
            errorText: "Playback failed · Try another source"
        }
    }

    SignalSpy { id: manualSpy; target: screen; signalName: "manualRequested" }
    SignalSpy { id: cancelSpy; target: screen; signalName: "cancelRequested" }

    TestCase {
        name: "PlayerLoadingScreen"
        when: windowShown

        function init() {
            screen.statusText = ""
            screen.allowManual = false
            manualSpy.clear()
            cancelSpy.clear()
        }
        function cleanup() {
            screen.allowManual = false
            screen.active = false
            layoutWindow.hide()
        }
        function test_smartPickWaitUsesSameLoaderUntilConnecting() {
            screen.title = "Fixture title"
            screen.statusText = "Finding the best stream"
            screen.allowManual = true
            screen.active = true
            tryCompare(screen, "opacity", 1)
            var status = findChild(screen, "playerLoadingStatus")
            var manual = findChild(screen, "playerChooseSourceAction")
            verify(status !== null && manual !== null)
            compare(status.text, "FINDING THE BEST STREAM")
            compare(manual.visible, true)
            var position = manual.mapToItem(screen, 0, 0)
            verify(position.y >= 0 && position.y + manual.height <= screen.height)
            waitForRendering(screen)
            mouseClick(manual, 60, 18)
            compare(manualSpy.count, 1)
            compare(cancelSpy.count, 0)
            screen.allowManual = false
            screen.statusText = "Connecting to peers..."
            compare(screen.active, true)
            compare(screen.opacity, 1)
            compare(status.text, "CONNECTING TO PEERS...")
            compare(manual.visible, false)
        }
        function test_smartPickBackCancels() {
            screen.allowManual = true
            screen.active = true
            tryCompare(screen, "opacity", 1)
            mouseClick(screen, 48, 44)
            compare(cancelSpy.count, 1)
            compare(manualSpy.count, 0)
        }

        function itemForProperty(item, key, value) {
            if (item[key] !== undefined && String(item[key]) === String(value))
                return item
            for (const child of item.children) {
                const match = itemForProperty(child, key, value)
                if (match)
                    return match
            }
            return null
        }

        function test_loadingLayout_data() {
            return [
                { tag: "narrowPortrait", w: 412, h: 915, portrait: true, error: false },
                { tag: "phoneLandscape", w: 915, h: 412, portrait: false, error: false },
                { tag: "desktop", w: 1280, h: 720, portrait: false, error: false },
                { tag: "portraitError", w: 412, h: 915, portrait: true, error: true }
            ]
        }

        function test_loadingLayout(data) {
            layoutWindow.width = data.w
            layoutWindow.height = data.h
            layoutWindow.narrowPortrait = data.portrait
            layoutWindow.phone = data.tag !== "desktop"
            if (layoutWindow.phone)
                tryCompare(phoneHud, "status", FontLoader.Ready)
            layoutScreen.errored = data.error
            layoutWindow.show()
            tryCompare(layoutScreen, "width", data.w)
            tryCompare(layoutScreen, "height", data.h)
            tryCompare(layoutScreen, "opacity", 1)

            const episode = itemForProperty(layoutScreen, "text", layoutScreen.episodeLine.toUpperCase())
            const showName = itemForProperty(layoutScreen, "text", layoutScreen.title)
            const status = findChild(layoutScreen, "playerLoadingStatus")
            verify(episode && showName && status)
            compare(episode.horizontalAlignment, Text.AlignHCenter)
            if (data.portrait && !data.error) {
                verify(episode.lineCount > 1 && episode.lineCount <= 3,
                       "One Piece E1 must wrap to two or three lines; got " + episode.lineCount)
                const contentWidth = data.w * 0.72
                verify(episode.width <= contentWidth + 0.01)
                const left = episode.mapToItem(layoutScreen, 0, 0).x
                fuzzyCompare(left + episode.width / 2, data.w / 2, 0.5)
                verify(!episode.truncated, "The whole One Piece title must be visible")
                verify(episode.font.letterSpacing < 4)
                compare(showName.visible, true)
                verify(showName.contentWidth <= contentWidth + 0.01)
                layoutScreen.title = "AnUnusuallyLongUnbrokenShowNameForTheFallback"
                verify(showName.contentWidth <= contentWidth + 0.01)
                layoutScreen.title = "One Piece"

                // Only the regular spaces after separators may break; spaces inside each
                // buffering phrase must be non-breaking. Check the laid-out text also fits.
                compare(status.text.split(" ").map(part => part.replace(/\u00a0/g, " ")),
                        ["BUFFERING 1% ·", "1.1 MB/S ·", "25 PEERS"])
                verify(status.lineCount > 1, "The fixture must exercise a status wrap")
                verify(status.contentWidth <= status.width + 0.01)

                const originalEpisode = layoutScreen.episodeLine
                layoutScreen.episodeLine = originalEpisode.repeat(5)
                tryCompare(episode, "lineCount", 3)
                verify(episode.truncated, "Longer titles must elide on the third line")
                layoutScreen.episodeLine = originalEpisode
            } else {
                compare(episode.lineCount, 1)
                compare(episode.wrapMode, Text.NoWrap)
                compare(episode.font.letterSpacing, 4)
                fuzzyCompare(episode.width, episode.implicitWidth, 0.01)
                fuzzyCompare(status.width, Math.min(data.w * 0.40, 440), 0.01)
                compare(status.wrapMode, Text.WordWrap)
                compare(status.text, data.error ? layoutScreen.errorText : layoutScreen.statusText.toUpperCase())
            }
        }

        function test_retryKeepsArtworkThroughFade() {
            screen.active = true
            tryCompare(screen, "opacity", 1)
            const logo = itemForProperty(screen, "source", screen.logoUrl)
            const backdrop = itemForProperty(screen, "source", screen.backdropUrl)
            verify(logo && backdrop)
            tryCompare(logo, "status", Image.Ready)
            tryCompare(backdrop, "status", Image.Ready)

            screen.active = false
            verify(screen.visible)
            compare(String(logo.source), String(screen.logoUrl))
            verify(logo.visible)
            verify(backdrop.visible)

            screen.active = true
            compare(logo.status, Image.Ready)
            compare(backdrop.status, Image.Ready)

            screen.active = false
            tryCompare(screen, "visible", false)
            tryCompare(logo, "status", Image.Null)
            tryCompare(backdrop, "status", Image.Null)
        }
    }
}
