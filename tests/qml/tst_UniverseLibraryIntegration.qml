import QtQuick
import QtTest
import "../../qml" as UI
import "../../qml/LiteraryUniverseData.js" as Literary
import "../../qml/WizardingWorldData.js" as Wizarding

Item {
    width: 1280; height: 720
    UI.WizardingWorldPage {
        id: world
        anchors.fill: parent
        universeName: "Harry Potter"
        reducedMotion: true
    }

    TestCase {
        name: "UniverseLibraryIntegration"
        when: windowShown

        function expected(name) {
            const p = Literary.profiles[name]
            if (!p) return new Set(Wizarding.books.filter(x => x.medium === "book").map(x => x.id))
            const ids = new Set()
            for (const key of ["bookGroups","companionBookGroups","bookShelves","shelves",
                               "behindTheScenesShelves","continuationGroups"])
                for (const group of p[key] || [])
                    for (const entry of group.items)
                        if (entry.medium === "book" && entry.id) ids.add(entry.id)
            return ids
        }
        function test_inventory_data() {
            const names = ["Harry Potter"].concat(Object.keys(Literary.profiles))
            return names.map(name => ({ name, tag: name }))
        }
        function test_inventory(data) {
            world.universeName = data.name
            const ids = expected(data.name)
            tryCompare(world, "libraryBookCount", ids.size)
            if (!ids.size) {
                verify(!findChild(world, "wizardingNovelsSection").available)
                tryVerify(() => !findChild(world, "universeLibrary"))
                return
            }
            const region = findChild(world, "wizardingNovelsSection")
            verify(region && region.available)
            world.revealSection(region)
            tryCompare(region, "ready", true, 15000)
            const library = findChild(world, "universeLibrary")
            verify(library)
            compare(library.bookCount, ids.size)
            const rendered = library.plan.flatBooks.map(book => book.id)
            compare(new Set(rendered).size, ids.size)
            for (const id of rendered) verify(ids.has(id), "Unexpected or incorrect identity " + id)
            for (const shelf of world.beyondRows.concat(world.behindRows, world.continuationRows))
                verify(shelf.items.every(item => item.medium !== "book"))
            const scroll = findChild(world, "wizardingScroll")
            scroll.contentY = 0
            world.revealSection(region)
            tryVerify(() => library.visibleHeight > 0, 5000)
            verify(library.visibleHeight <= scroll.height)
        }
    }
}
