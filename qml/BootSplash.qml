pragma ComponentBehavior: Bound

import QtQuick

Rectangle {
    id: splash
    signal finished()
    color: "#08080d"

    property bool destinationReady: false
    property bool completed: false
    // The native QML reload path deliberately bypasses cold launch.
    property bool skipWarmup: false
    property bool includeVinyl: false
    property bool reducedMotion: false

    function complete() {
        if (splash.completed)
            return
        splash.completed = true
        splash.finished()
    }

    function completeIfReady() {
        if (splash.destinationReady || splash.skipWarmup)
            splash.complete()
    }

    // Coalesce changes during route selection and recheck the current destination.
    onDestinationReadyChanged: Qt.callLater(splash.completeIfReady)
    onSkipWarmupChanged: Qt.callLater(splash.completeIfReady)
    Component.onCompleted: Qt.callLater(splash.completeIfReady)

    Loader {
        anchors.fill: parent
        active: splash.visible
        asynchronous: true
        sourceComponent: BootSplashPresentation {
            booting: !splash.completed
            includeVinyl: splash.includeVinyl
            reducedMotion: splash.reducedMotion
        }
    }
}
