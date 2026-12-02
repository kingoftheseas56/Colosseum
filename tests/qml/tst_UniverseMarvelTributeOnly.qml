import QtQuick
import QtTest
import "../../qml/Universes.js" as Canon

// Hemanth 2026-12-01: "delete marvel's universe. the tribute does the job just fine".
// Marvel keeps its Tribute (the carousel) but has no standard Universe page or list entry.
TestCase {
    name: "UniverseMarvelTributeOnly"

    readonly property var installed: [
        { extensionId: "com.colosseum.universe.marvel", name: "Marvel Cinematic Universe" },
        { extensionId: "com.colosseum.universe.starwars", name: "Star Wars" }
    ]

    function test_marvelIsNotInTheUniversesList() {
        const names = Canon.worldRoster(installed).map(e => e.name)
        verify(names.indexOf("Marvel Cinematic Universe") < 0, "Marvel must not be a standard Universe")
        verify(names.indexOf("Star Wars") >= 0, "other Universes stay in the list")
    }

    // The live roster replaces the bundled entries and carries no app-side flag.
    function test_publishedRosterCannotBringMarvelBack() {
        const entry = Canon.configFor("Marvel Cinematic Universe")
        const saved = entry.tributeOnly
        delete entry.tributeOnly
        try {
            verify(Canon.worldRoster(installed).every(e => e.name !== "Marvel Cinematic Universe"))
            compare(Canon.tributes(installed).find(t => t.name === "Marvel Cinematic Universe").standard, false)
        } finally { entry.tributeOnly = saved }
    }

    function test_marvelStaysATributeWithoutAStandardPage() {
        const marvel = Canon.tributes(installed).filter(t => t.name === "Marvel Cinematic Universe")
        compare(marvel.length, 1)
        compare(marvel[0].standard, false)
    }
}
