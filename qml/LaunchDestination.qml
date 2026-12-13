pragma ComponentBehavior: Bound

import QtQuick

Item {
    id: gate

    property bool windowReady: false
    property bool routesResolved: false
    property bool awaitingReveal: false
    property Item accountSurface: null
    property bool homeReady: false
    property var directRoute: ""
    property Loader routeLoader: null
    property Item routeSurface: null
    signal homeRequested()

    readonly property bool accountVisible: accountSurface?.visible === true
    readonly property bool directReady: {
        if (!directRoute)
            return false
        if (!routeLoader)
            return usable(routeSurface)
        if (routeLoader.status !== Loader.Ready || !usable(routeLoader) || !usable(routeLoader.item))
            return false
        const controls = routeLoader.item["shellTopBar"]
        return controls === undefined || usable(controls)
    }
    readonly property bool ready: windowReady && (accountVisible
        ? usable(accountSurface)
        : routesResolved && (directRoute ? directReady || usable(fallback) : homeReady))

    property bool offeredFallback: false
    readonly property bool directFailed: awaitingReveal && routesResolved && windowReady
        && !accountVisible && !!directRoute && routeLoader?.status === Loader.Error
    onDirectRouteChanged: {
        offeredFallback = directFailed
        if (deadline.running)
            deadline.restart()
    }
    onDirectFailedChanged: if (directFailed) offeredFallback = true
    onDirectReadyChanged: if (directReady) offeredFallback = false
    onAccountVisibleChanged: if (accountVisible) offeredFallback = false

    function usable(item) {
        return !!item && item.visible && item.enabled && item.width > 0 && item.height > 0
    }

    function focusFallback() {
        if (!fallback.visible)
            return false
        fallback.forceActiveFocus(Qt.TabFocusReason)
        return true
    }

    Timer {
        id: deadline
        interval: 900
        running: gate.awaitingReveal && gate.routesResolved && gate.windowReady && !gate.accountVisible
            && !!gate.directRoute && !gate.directReady && !gate.offeredFallback
        onTriggered: gate.offeredFallback = true
    }

    Theme { id: theme }

    KeyboardAction {
        id: fallback
        objectName: "startupOpenHome"
        anchors.centerIn: parent
        width: label.implicitWidth + 32
        height: 44
        visible: gate.offeredFallback && !!gate.directRoute && !gate.directReady && !gate.accountVisible
        accessibleName: qsTr("Open Home")
        onTriggered: gate.homeRequested()

        Text {
            id: label
            anchors.centerIn: parent
            text: fallback.accessibleName
            color: fallback.interactionActive ? theme.gold : theme.ink
            font.family: theme.ui
            font.pixelSize: 18
        }
    }
}
