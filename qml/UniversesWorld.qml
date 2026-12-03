// Standalone preview host for the Hall and Tribute gallery now presented by Home.
import QtQuick

WorldPage {
    id: world
    objectName: "universesWorld"
    medium: "Universes"
    initialFocusName: tributes.length > 0 ? "universesTributeCarouselView" : "universesLedger"

    property alias installed: section.installed
    readonly property alias tributes: section.tributes
    readonly property alias roster: section.roster
    readonly property alias shown: section.shown
    readonly property alias walking: section.walking
    readonly property alias pointedAt: section.pointedAt
    property alias warming: section.warming
    signal universeRequested(var entry)
    signal universeRequestFormRequested(Item invoker)
    signal tributeRequested(var entry)

    UniversesSection {
        id: section
        width: parent.width
        spacing: world.boardSectionSpacing
        pageFlickable: world.pageFlickable
        backdrop: world.backdrop
        tabsVisible: false
        androidHost: world.androidHost
        spineHeight: 64
        onRevealRequested: item => world.parkRow(item)
        onUniverseRequested: (entry, origin) => world.universeRequested(entry)
        onUniverseRequestFormRequested: invoker => world.universeRequestFormRequested(invoker)
        onTributeRequested: (entry, origin) => world.tributeRequested(entry)
    }
}
