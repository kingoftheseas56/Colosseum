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
        property string loudnessMode: "off"
        property string outputPreferencesJson: "{}"
        property var calls: []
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
        backend.outputPreferencesJson = "{}"
        backend.outputStatus = {}
        backend.loudnessMode = "off"
    }
    function test_menu() {
        const menu = createTemporaryObject(audioComponent, this)
        verify(menu)
        mouseClick(menu)
        tryCompare(menu, "panelOpen", true)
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
        mouseClick(toggle)
        tryCompare(menu, "showOutput", false)
    }
    function test_short_window() {
        backend.outputStatus = {audioOutput: "pcm", targetGamma: "bt.1886"}
        const menu = createTemporaryObject(audioComponent, this, {popupTop: 74, panelHeight: 274, compactPanel: true})
        verify(menu)
        menu.panelOpen = true
        mouseClick(findChild(menu.popup, "playerOutputToggle"))
        tryCompare(menu, "showOutput", true)
        compare(menu.popup.y, 74)
        verify(menu.popup.y + menu.popup.height <= 348)
        const status = findChild(menu.popup, "playerOutputStatus")
        tryVerify(() => status.mapToItem(menu.popup, 0, status.height).y <= menu.popup.height - 8)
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
        compare(panel.outputSummary(), "SDR mapping  ·  PCM")
        panel.select("sound", "night")
        compare(backend.calls[backend.calls.length - 1].codecs.length, 0)
        verify(!findChild(panel, "playerOutput__formats").enabled)
        panel.select("sound", "off")
        panel.select("formats", "enable")
        backend.outputStatus = Object.assign({}, backend.outputStatus, {deviceChanged:true})
        verify(!panel.armed)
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
