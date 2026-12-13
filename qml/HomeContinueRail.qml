pragma ComponentBehavior: Bound

import QtQuick

Loader {
    id: rail
    objectName: "homeContinueRailLoader"

    required property Component contents
    property QtObject progressOwner: null
    property bool foreground: false
    property bool revealed: false

    readonly property bool hasProjection: !!progressOwner
        && typeof progressOwner.requestHomeContinue === "function"
    readonly property bool snapshotPending: hasProjection
        && progressOwner.homeContinueSnapshotRevision !== progressOwner.revision
    readonly property bool layoutReady: !snapshotPending || reserveForVisit
    readonly property var rows: hasProjection ? progressOwner.homeContinueRows : []

    property bool reserveForVisit: false
    property bool requested: false
    property bool retained: false

    height: reserveForVisit || rows.length > 0 ? 192 : 0
    visible: height > 0
    asynchronous: true
    active: rows.length > 0 && (retained || (foreground && requested))
    sourceComponent: contents

    onLoaded: retained = true
    onForegroundChanged: {
        if (foreground) {
            reserveIfAlreadyRevealed()
            requestSnapshot()
        } else {
            reserveForVisit = false
            requested = false
        }
    }
    onProgressOwnerChanged: {
        retained = false
        requested = false
        reserveForVisit = false
        reserveIfAlreadyRevealed()
        requestSnapshot()
    }
    onRevealedChanged: reserveIfAlreadyRevealed()
    Component.onCompleted: {
        reserveIfAlreadyRevealed()
        requestSnapshot()
    }

    function reserveIfAlreadyRevealed() {
        if (foreground && revealed && snapshotPending)
            reserveForVisit = true
    }

    function requestSnapshot() {
        if (foreground && hasProjection)
            progressOwner.requestHomeContinue()
    }

    Connections {
        target: rail.hasProjection ? rail.progressOwner : null
        function onChanged() { rail.requestSnapshot() }
    }

    Timer {
        interval: 350
        running: rail.foreground && !rail.revealed && rail.snapshotPending && !rail.reserveForVisit
        // Keep this space for the visit so a late result cannot move the Hall.
        onTriggered: rail.reserveForVisit = true
    }

    Timer {
        interval: 500
        running: rail.foreground && rail.revealed && rail.rows.length > 0 && !rail.retained && !rail.requested
        onTriggered: rail.requested = true
    }
}
