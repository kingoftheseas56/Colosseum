import QtQuick
import QtTest
import "../../../qml" as House

TestCase {
    name: "TheatreOutput"
    when: windowShown
    width: 420
    height: 520
    visible: true

    QtObject {
        id: backend
        property var outputStatus: ({})
        property var sourceVideo
        property var playbackDiagnostics
        property string loudnessMode: "off"
        property string outputPreferencesJson: "{}"
        property var calls: []
        property int displayRefreshes: 0
        property bool matchRate: false
        function setMatchRefreshRate(enabled) { matchRate = enabled }
        function refreshDisplay() { displayRefreshes++ }
        function configureOutput(video, device, codecs) {
            calls.push({video, device, codecs})
            return true
        }
    }
    Component {
        id: component
        House.PlayerOutputPanel {
            player: backend
            settings: backend
            width: 340
            height: 300
        }
    }
    Component {
        id: audioComponent
        House.AudioMenu {
            y: 460
            x: 300
            overlayParent: parent
            outputPlayer: backend
            outputSettings: backend
            tracks: [{id:"1"}]
            onToggleRequested: function(wasOpen) { panelOpen = !wasOpen }
        }
    }
    function init() {
        backend.calls = []
        backend.displayRefreshes = 0
        backend.outputPreferencesJson = "{}"
        backend.outputStatus = {}
        backend.sourceVideo = undefined
        backend.playbackDiagnostics = undefined
        backend.loudnessMode = "off"
    }
    function test_diagnostics() {
        const panel = createTemporaryObject(component, this, {width: 220})
        verify(panel)
        const source = findChild(panel, "playerOutputSource")
        const output = findChild(panel, "playerOutputStatus")
        const playback = findChild(panel, "playerOutputPlayback")
        verify(!source.visible && !playback.visible)
        backend.sourceVideo = {width: 3840, height: 2160, codec: "hevc", fps: 24}
        backend.playbackDiagnostics = {sourceHdr: "Dolby Vision P8", sourceAudio: "eac3",
                                       droppedFrames: 0, cacheSeconds: 1.26, hwdec: "d3d11va"}
        backend.outputStatus = {targetGamma: "bt.1886", audioOutput: "pcm"}
        compare(source.text, "Source  3840×2160 · HEVC · Dolby Vision P8 · eac3")
        compare(output.text, "Output  SDR target · PCM")
        backend.outputStatus = {refreshRestorePending: true}
        verify(output.text.includes("restore refresh rate"))
        backend.outputStatus = {targetGamma: "bt.1886", audioOutput: "pcm"}
        compare(playback.text, "Dropped frames 0 · Cache 1.3 s · HW d3d11va")
        tryVerify(() => source.lineCount > 1 && playback.visible && playback.y >= source.y + source.height)
        panel.page = "formats"
        verify(!source.visible && !playback.visible)
        compare(output.text, "Choose only formats your receiver supports.")
        panel.page = ""
        backend.playbackDiagnostics = {droppedFrames: 3, cacheSeconds: 0, hwdec: "no"}
        compare(playback.text, "Dropped frames 3 · Cache 0.0 s · Software decoding")
        compare(source.text, "Source  3840×2160 · HEVC")
        backend.sourceVideo = {}
        backend.playbackDiagnostics = {droppedFrames: -1, cacheSeconds: null, hwdec: "unknown"}
        verify(!source.visible && !playback.visible)
        compare(output.text, "SDR target · PCM")
    }
    function test_refreshPreference() {
        const panel = createTemporaryObject(component, this)
        verify(panel)
        compare(panel.canMatch, Qt.platform.os === "windows")
        if (!panel.canMatch) {
            verify(!panel.sections.rate)
            return
        }
        verify(!backend.matchRate)
        mouseClick(findChild(panel, "playerOutput__video"))
        tryCompare(panel, "page", "video")
        waitForRendering(panel)
        mouseClick(findChild(panel, "playerOutputRefresh"))
        tryCompare(panel, "page", "rate")
        waitForRendering(panel)
        mouseClick(findChild(panel, "playerOutput_rate_fullscreen"))
        verify(backend.matchRate)
        verify(JSON.parse(backend.outputPreferencesJson).matchRefreshRate)
        const restored = createTemporaryObject(component, this)
        compare(restored.rate, "fullscreen")
        restored.select("rate", "off")
        verify(!backend.matchRate)
    }
    function test_menu() {
        const menu = createTemporaryObject(audioComponent, this)
        verify(menu)
        mouseClick(menu)
        tryCompare(menu, "panelOpen", true)
        compare(backend.displayRefreshes, 0)
        const toggle = findChild(this, "playerOutputToggle")
        verify(toggle)
        mouseClick(toggle)
        tryCompare(menu, "showOutput", true)
        const video = findChild(this, "playerOutput__video")
        verify(video)
        mouseClick(video)
        const hdr = findChild(this, "playerOutput_video_hdr")
        verify(hdr)
        hdr.forceActiveFocus()
        keyClick(Qt.Key_Return)
        compare(backend.calls[backend.calls.length - 1].video, "hdr")
        const chosen = findChild(menu.popup, "playerOutput__video")
        tryCompare(chosen, "activeFocus", true)
        compare(chosen.value, "Automatic HDR")
        backend.outputStatus = {targetGamma: "gamma2.2", videoDecision: "auto-target", audioOutput: "pcm"}
        compare(findChild(menu.popup, "playerOutputStatus").text, "SDR target · PCM")
        verify(chosen.activeFocus)
        keyClick(Qt.Key_Return)
        tryCompare(findChild(menu.popup, "playerOutput_video_default"), "activeFocus", true)
        keyClick(Qt.Key_Escape)
        tryCompare(findChild(menu.popup, "playerOutput__video"), "activeFocus", true)
        verify(menu.panelOpen)
        mouseClick(toggle)
        tryCompare(menu, "showOutput", false)
        menu.panelOpen = false
        const callCount = backend.calls.length
        mouseClick(menu)
        tryCompare(menu, "panelOpen", true)
        compare(backend.displayRefreshes, 1)
        compare(backend.calls.length, callCount)
    }
    function test_observed_output() {
        const panel = createTemporaryObject(component, this)
        verify(panel)
        panel.select("video", "hdr")
        const video = findChild(panel, "playerOutput__video")
        const status = findChild(panel, "playerOutputStatus")
        backend.outputStatus = {sourceGamma: "pq", videoDecision: "auto-target", displayHdr: "unknown",
                                displayHdrCapable: true, displayBits: 10, displayHz: 60, audioOutput: "unknown"}
        compare(video.value, "Automatic HDR")
        compare(status.text, "Target unknown · Audio unknown")
        backend.outputStatus = Object.assign({}, backend.outputStatus, {
            targetGamma: "gamma2.2", displayHdr: "sdr", audioOutput: "pcm"})
        compare(status.text, "SDR target · Display in SDR · PCM")
        backend.outputStatus = Object.assign({}, backend.outputStatus, {displayHdr: "hdr"})
        compare(status.text, "SDR target · Display in HDR · PCM")
        backend.outputStatus = {targetGamma: "pq", displayHdr: "hdr", audioOutput: "encoded"}
        compare(status.text, "PQ target · Display in HDR · Bitstream")
        backend.outputStatus = {targetGamma: "hlg", displayHdr: "unknown", audioOutput: "pcm"}
        compare(status.text, "HLG target · PCM")
        panel.select("video", "sdr")
        backend.outputStatus = {videoDecision: "tone-map", targetGamma: "unrecognized"}
        compare(video.value, "Map HDR to SDR")
        compare(status.text, "Target unknown · Audio unknown")
        backend.outputStatus = {videoDecision: "rejected:target-trc", targetGamma: "pq"}
        compare(video.value, "Mapping unavailable")
        compare(status.text, "PQ target · Audio unknown")
        backend.outputStatus = {}
        compare(status.text, "Target unknown · Audio unknown")
        compare(video.value, "Map HDR to SDR")
    }
    function test_short_window() {
        backend.outputStatus = {audioOutput: "pcm", targetGamma: "bt.1886", displayHdr: "hdr"}
        const menu = createTemporaryObject(audioComponent, this, {popupTop: 74, panelHeight: 274, compactPanel: true})
        verify(menu)
        menu.panelOpen = true
        mouseClick(findChild(menu.popup, "playerOutputToggle"))
        tryCompare(menu, "showOutput", true)
        compare(menu.popup.y, 74)
        verify(menu.popup.y + menu.popup.height <= 348)
        const status = findChild(menu.popup, "playerOutputStatus")
        compare(status.text, "SDR target · Display in HDR · PCM")
        tryVerify(() => status.mapToItem(menu.popup, 0, status.height).y <= menu.popup.height - 8)
        width = 320
        tryCompare(menu.popup, "width", 300)
        backend.outputStatus = {displayHdr: "sdr", audioOutput: "unknown"}
        compare(status.text, "Target unknown · Display in SDR · Audio unknown")
        tryVerify(() => status.mapToItem(menu.popup, 0, status.height).y <= menu.popup.height - 8)
        width = 420
        mouseClick(findChild(menu.popup, "playerOutput__sound"))
        verify(menu.popup.y + menu.popup.height <= 348)
    }
    function test_receiver() {
        const panel = createTemporaryObject(component, this)
        verify(panel)
        compare(backend.calls.length, 0)
        panel.ensureStarted()
        compare(backend.calls[0].video, "default")
        compare(backend.calls[0].codecs.length, 0)
        verify(!findChild(panel, "playerOutput__formats").enabled)
        panel.select("device", "wasapi/receiver")
        backend.outputStatus = {devices: {"wasapi/receiver": "Receiver"}, deviceRequested: "wasapi/receiver",
                                deviceSelected: true, receiverAvailable: true, audioOutput: "pcm", videoDecision: "tone-map"}
        verify(findChild(panel, "playerOutput__formats").enabled)
        panel.select("formats", "ac3")
        compare(backend.calls[backend.calls.length - 1].codecs.length, 0)
        panel.select("formats", "enable")
        compare(backend.calls[backend.calls.length - 1].codecs.join(","), "ac3")
        const passthrough = findChild(panel, "playerOutput__formats")
        backend.outputStatus = Object.assign({}, backend.outputStatus, {
            audioDecision: "allow-listed", audioAccepted: true, audioFormat: "float", deviceChanged: false})
        compare(passthrough.value, "Requested")
        compare(panel.outputSummary(), "Target unknown · PCM")
        backend.outputStatus = Object.assign({}, backend.outputStatus, {
            audioDecision: "pcm-fallback", audioAccepted: false})
        compare(passthrough.value, "PCM fallback")
        compare(panel.outputSummary(), "Target unknown · PCM")
        const beforeRepeat = backend.calls.length
        panel.page = "video"
        panel.select("video", panel.video)
        compare(panel.page, "")
        panel.page = "device"
        panel.select("device", panel.device)
        compare(panel.page, "")
        compare(backend.calls.length, beforeRepeat)
        compare(passthrough.value, "PCM fallback")
        backend.outputStatus = Object.assign({}, backend.outputStatus, {
            audioDecision: "allow-listed", audioAccepted: true, audioOutput: "encoded", audioFormat: "spdif-ac3"})
        compare(passthrough.value, "AC-3")
        compare(panel.outputSummary(), "Target unknown · Bitstream")
        backend.outputStatus = Object.assign({}, backend.outputStatus, {audioFormat: "spdif-dtshd"})
        compare(passthrough.value, "DTS-HD")
        const callCount = backend.calls.length
        backend.outputStatus = Object.assign({}, backend.outputStatus, {deviceChanged: false, displayHdr: "sdr"})
        verify(panel.armed)
        compare(backend.calls.length, callCount)
        panel.select("sound", "night")
        compare(backend.calls[backend.calls.length - 1].codecs.length, 0)
        verify(!findChild(panel, "playerOutput__formats").enabled)
        panel.select("sound", "off")
        panel.select("formats", "enable")
        backend.outputStatus = Object.assign({}, backend.outputStatus, {deviceChanged:true})
        verify(!panel.armed)
        compare(passthrough.value, "Enable…")
        panel.select("video", "hdr")
        compare(backend.calls[backend.calls.length - 1].codecs.length, 0)
        const restored = createTemporaryObject(component, this)
        compare(restored.video, "hdr")
        compare(restored.codecs.join(","), "ac3")
        verify(!restored.armed)
        restored.select("device", "")
        compare(restored.codecs.length, 0)
    }
}
