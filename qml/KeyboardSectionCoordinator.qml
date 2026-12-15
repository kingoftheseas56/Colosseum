// KeyboardSectionCoordinator — owner-local return state for adjacent keyboard rails.
// A WorldPage owns one coordinator and its child rails opt in through their existing
// keyboardSectionCoordinator property. It remembers only the immediately preceding
// owner identity; it is not a global navigation history service.
import QtQml

QtObject {
    property var sourceOwner: null
    property string sourceIdentity: ""
    property int sourceIndex: -1
    property real sourceOffset: 0

    function remember(owner, index, identity, offset) {
        sourceOwner = owner
        sourceIndex = Number(index)
        sourceIdentity = String(identity || "")
        sourceOffset = Number(offset || 0)
    }

    function returnRecord(owner) {
        if (!sourceOwner || sourceOwner === owner)
            return null
        return { owner: sourceOwner, index: sourceIndex,
                 identity: sourceIdentity, offset: sourceOffset }
    }

    // Separate from the one-step rail return: lateral moves clear that record,
    // not the tab entry that was last left by the user.
    property var tabEntries: Object.create(null)

    function rememberTab(tab, item) {
        if (!tab || !item)
            return
        const index = item.currentIndex === undefined ? -1 : item.currentIndex
        tabEntries[tab] = { item: item, name: item.objectName, index: index,
            identity: index >= 0 && item.keyboardIdentityForIndex ? item.keyboardIdentityForIndex(index) : "" }
    }

    function clear() {
        sourceOwner = null
        sourceIdentity = ""
        sourceIndex = -1
        sourceOffset = 0
    }
}
