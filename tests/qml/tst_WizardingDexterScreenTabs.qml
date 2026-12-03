import QtQuick
import QtTest
import "../../qml" as House

Item {
    width: 1280
    height: 800

    House.WizardingWorldPage {
        id: world
        width: 1280
        height: 720
        universeName: "Dexter"
        reducedMotion: true
    }
    SignalSpy { id: theatre; target: world; signalName: "watchRequested" }

    TestCase {
        name: "WizardingDexterScreenTabs"
        when: windowShown

        readonly property var titles: ["The Original Series", "The Continuation",
            "The Prequel", "Early Cuts & Companions"]
        readonly property var ids: [
            ["tt0773262:1", "tt0773262:2", "tt0773262:3", "tt0773262:4",
             "tt0773262:5", "tt0773262:6", "tt0773262:7", "tt0773262:8"],
            ["tt14164730:1", "tt33043892:1", "tt33043892:2"],
            ["tt32252772:1"],
            ["tt1595870", "tt2820528", "tt35429558", "tt35513085"]
        ]
        function section() { return findChild(world, "wizardingFilmsSection") }
        function cinema() { return findChild(world, "wizardingScreenCinema") }
        function tab(index) { return findChild(world, "wizardingScreenSeries_" + index) }

        function init() {
            world.universeName = "Dexter"
            world.width = 1280
            world.height = 720
            world.screenGroupIndex = 0
            theatre.clear()
            wait(30)
        }

        function test_catalogue() {
            verify(world.screenTabsEnabled)
            compare(world.screenGroups.map(g => g.title), titles)
            compare(world.screenGroups.map(g => g.items.length), [8, 3, 1, 4])
            compare(world.screenGroups.map(g => g.items.map(item => item.id)), ids)
            verify(!world.shelves.some(g => g.key === "screen-prequel" || g.key === "screen-companions"))
            verify(!world.shelves.some(g => g.items.some(item => item.medium === "screen")))
            compare(world.films.length, 16)
            for (let i = 0; i < titles.length; ++i) {
                verify(!!tab(i))
                compare(tab(i).accessibleName, titles[i])
            }
            verify(!tab(4))
        }

        function test_interaction_data() {
            return [{ tag: "desktop", w: 1280, h: 720 },
                    { tag: "compact", w: 420, h: 800 }]
        }

        function test_interaction(data) {
            world.width = data.w
            world.height = data.h
            wait(100)
            world.revealSection(section(), false)
            tryCompare(section(), "ready", true, 15000)
            wait(100)
            const tabs = findChild(world, "wizardingScreenTabs")
            const wall = cinema()
            const stage = findChild(wall, "wizardingCinemaStage")
            verify(tabs.visible)
            verify(stage.visible)
            for (let i = 0; i < titles.length; ++i) {
                verify(tab(i).x >= 0 && tab(i).x + tab(i).width <= tabs.width + 0.1)
                verify(tab(i).y >= 0 && tab(i).y + tab(i).height <= tabs.height + 0.1)
            }

            mouseClick(tab(0))
            tryCompare(world, "screenGroupIndex", 0)
            tab(0).forceActiveFocus()
            keyClick(Qt.Key_Right)
            tryVerify(() => tab(1).activeFocus)
            compare(world.screenGroupIndex, 0)
            keyClick(Qt.Key_Left)
            tryVerify(() => tab(0).activeFocus)

            // Capture the actual page at the start of each group, only for
            // explicit evidence runs (-o .../L1-Dexter-renders.txt,txt).
            const output = Qt.application.arguments.find(arg =>
                arg.endsWith("L1-Dexter-renders.txt,txt"))
            for (let i = 0; i < titles.length; ++i) {
                if (i > 0) {
                    tab(i - 1).forceActiveFocus()
                    keyClick(Qt.Key_Right)
                    tryVerify(() => tab(i).activeFocus)
                    compare(world.screenGroupIndex, i - 1)
                    keyClick(Qt.Key_Return)
                } else {
                    keyClick(Qt.Key_Return)
                }
                tryCompare(world, "screenGroupIndex", i)
                verify(tab(i).activeFocus)
                compare(wall.filmGroups.length, 1)
                compare(wall.posters.map(item => item.id), ids[i])
                tryCompare(wall, "position", 0)
                verify(!findChild(wall, "wizardingFilmSeries_1"))
                if (output) {
                    wait(350)
                    const shot = grabImage(world)
                    compare(shot.width, data.w)
                    compare(shot.height, data.h)
                    shot.save(output.replace(/L1-Dexter-renders\.txt,txt$/, "")
                        + "dexter-" + data.w + "x" + data.h + "-tab-" + (i + 1) + ".png")
                }

                keyClick(Qt.Key_Down)
                tryVerify(() => stage.activeFocus)
                for (let j = 0; j < ids[i].length; ++j) {
                    if (j) keyClick(Qt.Key_Right)
                    tryCompare(wall, "position", j)
                    const entry = wall.posters[j]
                    const card = findChild(wall, "wizardingFilm_" + ids[i][j])
                    verify(!!card, entry.title)
                    verify(card.selected, entry.title)
                    theatre.clear()
                    keyClick(Qt.Key_Return)
                    compare(theatre.count, 1, entry.title)
                    const payload = theatre.signalArguments[0][0]
                    const parts = ids[i][j].split(":")
                    compare(payload.id, parts[0], entry.title)
                    compare(payload.canonicalSourceId, parts[0], entry.title)
                    compare(payload.type, "series", entry.title)
                    compare(payload.requestedSeason, parts.length > 1 ? Number(parts[1]) : undefined, entry.title)
                    compare(payload.cover, entry.cover, entry.title)
                }
            }
            // Pointer selection works independently of the keyboard path.
            world.revealSection(section(), false)
            tryCompare(section(), "ready", true, 15000)
            mouseClick(tab(0))
            tryCompare(world, "screenGroupIndex", 0)
            mouseClick(tab(3))
            tryCompare(world, "screenGroupIndex", 3)
        }

        function test_legacyProfiles() {
            for (const name of ["James Bond", "Studio Ghibli", "Jurassic Park"]) {
                world.universeName = name
                tryVerify(() => world.profile !== null, 1000)
                verify(!world.screenTabsEnabled, name)
                compare(world.screenGroupIndex, 0)
                verify(!findChild(world, "wizardingScreenTabs").visible, name)
                verify(!tab(0), name)
                compare(cinema().filmGroups.map(g => g.items.length),
                        world.screenGroups.map(g => g.items.length), name)
            }
        }
    }
}
