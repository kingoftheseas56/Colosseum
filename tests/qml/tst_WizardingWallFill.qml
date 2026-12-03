import QtQuick
import QtTest
import "../../qml" as House

Item {
    id: harness
    width: 1280
    height: 720
    House.WizardingWorldPage {
        id: world
        anchors.fill: parent
        universeName: "James Bond"
        reducedMotion: true
    }

    TestCase {
        name: "WizardingWallFill"
        when: windowShown

        function visitSection(name) {
            const section = findChild(world, "wizarding" + name + "Section")
            verify(section && section.available, name)
            world.revealSection(section, false)
            tryCompare(section, "ready", true, 15000)
            const scroll = findChild(world, "wizardingScroll")
            tryVerify(() => Math.abs(scroll.contentY - Math.max(0, Math.min(scroll.contentHeight - scroll.height,
                section.mapToItem(scroll.contentItem, 0, 0).y - world.sectionOffset))) < 2)
        }

        function section(name) {
            return findChild(world, "wizarding" + name + "Section")
        }

        function test_alignedWalls_data() {
            return [
                { tag: "Bond", title: "James Bond" },
                { tag: "Ghibli", title: "Studio Ghibli" },
                { tag: "Jurassic", title: "Jurassic Park" }
            ]
        }

        function test_alignedWalls(data) {
            world.universeName = data.title
            const rail = findChild(world, "wizardingIndexSidebar")
            const films = section("Films")
            visitSection("Films")
            visitSection("Soundtracks")
            const stage = findChild(films, "wizardingCinemaStage")
            const rack = findChild(section("Soundtracks"), "wizardingSoundtrackRack")
            verify(!!stage && !!rack)
            try {
                for (const size of [[1280, 720], [1920, 1080]]) {
                    harness.width = size[0]
                    harness.height = size[1]
                    for (const collapsed of [false, true]) {
                        rail.collapsed = collapsed
                        wait(300)
                        const width = films.width
                        compare(stage.width, width)
                        compare(rack.width, width)
                        compare(rack.mapToItem(films, 0, 0).x, 0)
                        if (section("Novels").available) {
                            compare(section("Novels").width, width)
                            compare(section("Novels").x, films.x)
                            if (data.title === "Jurassic Park")
                                compare(findChild(section("Novels"), "wizardingBookcase_0").shelfRows, 1)
                        }
                        if (section("Beyond").available)
                            compare(section("Beyond").width, width)
                    }
                }
            } finally {
                rail.collapsed = false
                harness.width = 1280
                harness.height = 720
            }
        }

        function test_bondAddsSpotsNotCoverSize() {
            world.universeName = "James Bond"
            const novels = section("Novels")
            const rail = findChild(world, "wizardingIndexSidebar")
            rail.collapsed = false
            harness.width = 1280
            visitSection("Novels")
            const smallCase = () => findChild(novels, "wizardingBookcase_0")
            const first = smallCase()
            verify(!!first)
            const original = first.bookWidth
            const originalColumns = first.columns
            try {
                harness.width = 1920
                tryVerify(() => smallCase().columns > originalColumns)
                verify(smallCase().bookWidth <= 158)  // the design cover size; more spots, never bigger covers
                const firstCase = smallCase()
                const secondCase = findChild(novels, "wizardingBookcase_1")
                const ordered = firstCase.books.concat(secondCase ? secondCase.books : [])
                compare(ordered.map(book => book.id), world.books.map(book => book.id))
            } finally {
                harness.width = 1280
            }
        }

        // Hemanth 2026-11-30: the full-width walls apply to every literary Universe
        function test_olderPagesFillTheWallToo() {
            world.universeName = "Harry Potter"
            try {
                harness.width = 1920
                wait(300)
                const films = section("Films")
                compare(section("Novels").width, films.width)
                compare(findChild(section("Novels"), "wizardingBookcase_0").shelfRows, 2)
                compare(findChild(section("Soundtracks"), "wizardingSoundtrackRack").width, films.width)
            } finally {
                harness.width = 1280
                world.universeName = "James Bond"
            }
        }
    }
}
