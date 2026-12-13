import QtQuick 2.15
import QtQuick.Window 2.15
import QtTest 1.3
import "../../qml" as Colosseum

TestCase {
    id: testCase
    name: "TheatreRemovalDialog"
    when: windowShown

    property var movie: ({id: "tt1", type: "movie", title: "Film"})
    QtObject { id: state; property bool linkedAccount: false; property string stremioUserId: "123" }
    QtObject {
        id: nuvioFixture
        property string primaryProvider: ""
        property int removalRevision: 0
        function removalProfileName(id, progress, singleEpisode) {
            return primaryProvider === "nuvio" && (id === "tt1" || (singleEpisode && id === "tt1:1:2")) ? "Jamie" : ""
        }
    }
    QtObject {
        id: progressFixture
        property int revision: 0
        property int calls: 0
        property bool allow: true
        function videoResetScope(id) { return { count: 3, watched: 1, type: "series" } }
        property string clearedEpisode: ""
        function get(kind, id) { return { id: id } }
        function clearVideoResume(id) { clearedEpisode = id; return allow }
        function resetVideoProgress(id) { calls++; return allow }
    }
    QtObject {
        id: removalActions
        property int calls: 0
        property bool lastAlsoStremio: false
        function removeTheatreItem(id, type, alsoStremio) {
            calls++
            lastAlsoStremio = alsoStremio
            return true
        }
    }
    Window {
        id: window
        width: 800; height: 600; visible: true
        Colosseum.TheatreRemovalDialog {
            id: dialog
            anchors.fill: parent
            progressStore: progressFixture
            syncState: state
            nuvioAccount: nuvioFixture
            actions: removalActions
            property string result: ""
            onAccepted: (message) => result = message
        }
    }
    function findChild(root, name) {
        if (!root) return null
        if (root.objectName === name) return root
        var children = root.children || []
        for (var i = 0; i < children.length; ++i) {
            var found = findChild(children[i], name)
            if (found) return found
        }
        return null
    }
    function init() {
        removalActions.calls = 0
        state.linkedAccount = false
        nuvioFixture.primaryProvider = ""
        dialog.shown = false
        dialog.result = ""
        dialog.profileId = "profile-a"
        progressFixture.calls = 0
        progressFixture.allow = true
    }
    function test_unconnected_keeps_local_removal_available() {
        dialog.openFor(movie, false)
        var local = findChild(dialog, "removeFromColosseumAction")
        var dual = findChild(dialog, "removeFromColosseumAndStremioAction")
        verify(local !== null)
        verify(dual !== null)
        compare(local.visible, true)
        compare(dual.visible, false)
        local.triggered()
        compare(removalActions.calls, 1)
        compare(removalActions.lastAlsoStremio, false)
    }
    function test_nuvio_primary_hides_and_blocks_stremio_removal() {
        state.linkedAccount = true
        nuvioFixture.primaryProvider = "nuvio"
        dialog.openFor(movie, false)
        const dual = findChild(dialog, "removeFromColosseumAndStremioAction")
        compare(dual.visible, false)
        dialog.remove(true)
        compare(removalActions.calls, 0)
    }
    function test_linked_account_offers_explicit_dual_removal() {
        state.linkedAccount = true
        dialog.openFor(movie, false)
        wait(0)
        var dual = findChild(dialog, "removeFromColosseumAndStremioAction")
        compare(dual.visible, true)
        dual.triggered()
        compare(removalActions.calls, 1)
        compare(removalActions.lastAlsoStremio, true)
    }
    function test_portable_nuvio_names_profile_and_queues_only_on_confirmation() {
        nuvioFixture.primaryProvider = "nuvio"
        dialog.openFor(movie, false)
        verify(findChild(dialog, "theatreRemovalScope").text.includes("Jamie"))
        verify(findChild(dialog, "removeFromColosseumAction").label.includes("Nuvio"))
        findChild(dialog, "cancelTheatreRemovalAction").triggered()
        compare(removalActions.calls, 0)
        dialog.openFor(movie, false)
        dialog.remove(false)
        compare(removalActions.calls, 1)
        compare(dialog.result, "Nuvio sync queued")
        dialog.openFor({id: "vault:private", title: "Private"}, false)
        compare(dialog.scope.nuvio, "")
    }
    function test_profile_and_account_changes_block_commit() {
        nuvioFixture.primaryProvider = "nuvio"
        dialog.openFor(movie, false)
        nuvioFixture.removalRevision++
        dialog.remove(false)
        compare(removalActions.calls, 0)
        verify(dialog.failure.length > 0)
        dialog.closeRequested()
        dialog.openFor(movie, true)
        dialog.profileId = "profile-b"
        dialog.remove(false)
        compare(progressFixture.calls, 0)
        dialog.closeRequested()
        nuvioFixture.primaryProvider = ""
        state.linkedAccount = true
        dialog.openFor(movie, false)
        state.stremioUserId = "456"
        dialog.remove(true)
        compare(removalActions.calls, 0)
    }
    function test_episode_does_not_clear_siblings_or_watch_mark() {
        nuvioFixture.primaryProvider = "nuvio"
        dialog.openFor({ id: "tt1:1:2", type: "episode", title: "Series S1E2" }, true)
        const details = findChild(dialog, "theatreRemovalScope").text
        verify(details.includes("1") && !details.includes("watched") && details.includes("Jamie"))
        dialog.remove(false)
        compare(progressFixture.clearedEpisode, "tt1:1:2")
        compare(progressFixture.calls, 0)
        compare(removalActions.calls, 0)
    }
    function test_series_scope_cancel_reject_and_accept() {
        nuvioFixture.primaryProvider = "nuvio"
        dialog.openFor(movie, true)
        const details = findChild(dialog, "theatreRemovalScope").text
        verify(details.includes("3") && details.includes("watched") && details.includes("Jamie"))
        dialog.closeRequested()
        compare(progressFixture.calls, 0)
        dialog.openFor(movie, true)
        progressFixture.revision++
        dialog.remove(false)
        compare(progressFixture.calls, 0)
        dialog.closeRequested()
        dialog.openFor(movie, true)
        progressFixture.allow = false
        dialog.remove(false)
        verify(dialog.shown && dialog.failure.length > 0)
        progressFixture.allow = true
        dialog.remove(false)
        compare(progressFixture.calls, 2)
        compare(removalActions.calls, 0)
        compare(dialog.shown, false)
        compare(dialog.result, "Nuvio sync queued")
    }
}
