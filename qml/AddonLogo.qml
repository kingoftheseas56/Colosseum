// AddonLogo — draws an add-on's real icon the way Harbor's extension page does.
// Default priority: (1) a bundled official logo (assets/addon-logos, matched by
// id/name in AddonLogos.js), (2) the manifest logo URL, (3) the honest coloured
// letter square. `preferManifestLogo` opts a caller into manifest-first art; the
// URL preview also waits for Ready/Error with a bounded fallback deadline.
// Other callers retain bundled-first behavior. Mirrors Harbor's addon-logo.tsx.
//
// The logo floats on a rounded plate (PreserveAspectFit) rather than an effect-
// masked full-bleed crop: no per-icon MultiEffect FBO (the Discover page shows
// 20+ icons at once), and it renders identically on-GPU and in offscreen grabs.
import QtQuick
import "AddonLogos.js" as AddonLogos

Item {
    id: root

    property string addonId: ""
    property string addonName: ""
    property string manifestLogo: ""       // remote URL (e.g. installed rows' manifest.logo)
    property bool preferManifestLogo: false
    property bool showPlate: true
    property bool waitForArtworkResolution: false
    property int artworkResolutionTimeoutMs: 3000
    property int size: 44
    property int radius: Math.max(4, Math.round(size * 0.24))
    // fallback letter-square gradient — keeps the store's original monogram look
    property color tone1: "#1a2028"
    property color tone2: "#0f141a"

    implicitWidth: size
    implicitHeight: size
    width: size
    height: size

    Theme { id: theme }

    readonly property string _bundled: AddonLogos.logoFor(addonId, addonName)
    readonly property bool _usingManifestLogo: manifestLogo !== ""
                                               && (preferManifestLogo || _bundled === "")
    readonly property string _src: _usingManifestLogo ? manifestLogo : _bundled
    // bundled logos are local (load synchronously → no flash); a manifest logo is
    // a remote URL on an un-pinned host, so load it async and keep the letter up
    // until it's actually Ready — never a blank square during a network stall.
    readonly property bool _isRemote: _usingManifestLogo && /^https?:\/\//i.test(_src)
    property string _resolvedArtworkSource: ""
    property bool _artworkTimedOut: false
    readonly property bool artworkResolved: !root.waitForArtworkResolution
        || String(logo.source) === ""
        || root._resolvedArtworkSource === String(logo.source)
        || root._artworkTimedOut
    readonly property bool _showImage: _src !== "" && logo.status === Image.Ready
        && !(root.waitForArtworkResolution && root._artworkTimedOut)
    readonly property bool _lightPlate: _showImage && _src === _bundled
        && root.addonId === "colosseum.catalogue.audiosilo"

    function waitForArtwork(source) {
        root._resolvedArtworkSource = ""
        root._artworkTimedOut = false
        artworkResolutionTimer.stop()
        var requested = String(source || "")
        if (!root.waitForArtworkResolution || !requested.length) return
        artworkResolutionTimer.start()
        Qt.callLater(function() { root.resolveArtwork(requested) })
    }
    function resolveArtwork(source) {
        var requested = String(source || "")
        if (!root.waitForArtworkResolution || !requested.length
                || requested !== String(logo.source) || root._artworkTimedOut) return
        if (logo.status === Image.Ready || logo.status === Image.Error) {
            root._resolvedArtworkSource = requested
            artworkResolutionTimer.stop()
        }
    }
    function finishArtworkTimeout() {
        if (!root.waitForArtworkResolution || String(logo.source) === ""
                || root._resolvedArtworkSource === String(logo.source)) return
        root._artworkTimedOut = true
    }

    onWaitForArtworkResolutionChanged: {
        if (root.waitForArtworkResolution)
            root.waitForArtwork(String(logo.source))
        else
            artworkResolutionTimer.stop()
    }

    // ---- the rounded plate: a soft glass tile under a real logo, or the tone
    //      gradient + letter when we have no logo ----
    Rectangle {
        anchors.fill: parent
        visible: root.showPlate || root._lightPlate || !root._showImage
        radius: root.radius
        border.width: 1
        border.color: root._showImage ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(1, 1, 1, 0.14)
        gradient: Gradient {
            GradientStop { position: 0.0; color: root._lightPlate ? "#f4f1e8"
                : root._showImage ? Qt.rgba(1, 1, 1, 0.06) : root.tone1 }
            GradientStop { position: 1.0; color: root._lightPlate ? "#dcd8cf"
                : root._showImage ? Qt.rgba(1, 1, 1, 0.02) : root.tone2 }
        }
        Text {
            anchors.centerIn: parent
            visible: !root._showImage
            text: (root.addonName || "?").charAt(0).toUpperCase()
            color: theme.ink
            font.family: theme.display
            font.pixelSize: Math.round(root.size * 0.46)
        }
    }

    // ---- the real logo, fit inside the plate ----
    Image {
        id: logo
        anchors.fill: parent
        anchors.margins: root.showPlate || root._lightPlate ? Math.max(1, Math.round(root.size * 0.06)) : 0
        source: root._src
        visible: root._showImage
        fillMode: Image.PreserveAspectFit
        horizontalAlignment: Image.AlignHCenter
        verticalAlignment: Image.AlignVCenter
        smooth: true
        mipmap: true
        asynchronous: root._isRemote
        cache: true
        sourceSize.width: Math.round(root.size * 2)
        sourceSize.height: Math.round(root.size * 2)
        onSourceChanged: root.waitForArtwork(String(source))
        onStatusChanged: root.resolveArtwork(String(source))
    }

    Timer {
        id: artworkResolutionTimer
        interval: Math.max(1, root.artworkResolutionTimeoutMs)
        repeat: false
        onTriggered: root.finishArtworkTimeout()
    }
}
