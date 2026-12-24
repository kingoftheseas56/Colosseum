pragma ComponentBehavior: Bound

import QtQuick

Loader {
    id: rail
    objectName: "homeContinueRailLoader"

    required property Component contents
    property QtObject progressOwner: null
    property bool foreground: false
    property bool revealed: false

    readonly property bool hasProjection: supportsProjection(progressOwner)
    readonly property bool snapshotPending: hasProjection
        && appliedSnapshotRevision !== progressOwner.revision
    readonly property bool layoutReady: !snapshotPending || reserveForVisit
    property var rows: []

    property int appliedSnapshotRevision: -1
    property bool rowsDirty: true
    property bool reserveForVisit: false
    property bool requested: false
    property bool retained: false

    // Reserve while the first snapshot is pending; an empty result collapses the rail.
    height: rows.length > 0 || (reserveForVisit && snapshotPending) ? 192 : 0
    visible: height > 0
    asynchronous: true
    active: rows.length > 0 && (retained || (foreground && requested))
    sourceComponent: contents

    onLoaded: retained = true
    onForegroundChanged: {
        if (foreground) {
            // Reserve space before applying a newer snapshot, even if it finished offscreen.
            reserveIfAlreadyRevealed()
            applySnapshot()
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
        rows = []
        rowsDirty = true
        appliedSnapshotRevision = -1
        applySnapshot()
        reserveIfAlreadyRevealed()
        requestSnapshot()
    }
    onRevealedChanged: reserveIfAlreadyRevealed()
    Component.onCompleted: {
        applySnapshot()
        reserveIfAlreadyRevealed()
        requestSnapshot()
    }

    function reserveIfAlreadyRevealed() {
        if (foreground && revealed && snapshotPending)
            reserveForVisit = true
    }

    function requestSnapshot() {
        if (foreground && supportsProjection(progressOwner))
            progressOwner.requestHomeContinue()
    }

    function supportsProjection(owner) {
        return !!owner && typeof owner.requestHomeContinue === "function"
    }

    function applySnapshot() {
        if (!foreground || !supportsProjection(progressOwner))
            return
        if (rowsDirty) {
            rowsDirty = false
            rows = progressOwner.homeContinueRows
        }
        appliedSnapshotRevision = progressOwner.homeContinueSnapshotRevision
    }

    Connections {
        target: rail.hasProjection ? rail.progressOwner : null
        function onChanged() { rail.requestSnapshot() }
        function onHomeContinueChanged() {
            rail.rowsDirty = true
            rail.applySnapshot()
        }
        function onHomeContinueSnapshotRevisionChanged() { rail.applySnapshot() }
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
