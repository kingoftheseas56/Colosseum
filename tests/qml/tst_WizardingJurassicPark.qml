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
        universeName: "Jurassic Park"
        reducedMotion: true
    }

    SignalSpy { id: theatre; target: world; signalName: "watchRequested" }
    SignalSpy { id: biblio; target: world; signalName: "bookRequested" }
    SignalSpy { id: audio; target: world; signalName: "audioRequested" }
    SignalSpy { id: featured; target: world; signalName: "trailerRequested" }
    Component { id: artworkProbe; Image { asynchronous: false } }

    TestCase {
        name: "WizardingJurassicPark"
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

        function test_movieFirstAndExactCatalogues() {
            verify(world.profile !== null)
            compare(world.profile.order[0], "films")
            compare(world.profile.order[world.profile.order.length - 1], "information")
            compare(world.screenGroups.map(g => g.items.length), [3, 4])
            compare(world.films.map(f => f.id), ["tt0107290", "tt0119567", "tt0163025", "tt0369610", "tt4881806", "tt8041270", "tt31036941"])
            compare(world.episodeGroups.map(g => g.items.length), [5, 4])
            compare(world.albums.length, 7)
            compare(world.books.map(b => b.id), ["522236288", "419956429"])
            compare(world.narration.name, "Scott Brick")
            const season = world.episodeGroups[1].items[3]
            theatre.clear()
            world.activate(season)
            compare(theatre.signalArguments[0][0].id, "tt29899148")
            compare(theatre.signalArguments[0][0].requestedSeason, 4)
            biblio.clear()
            world.activate(world.books[1])
            compare(biblio.signalArguments[0][0].id, "419956429")
            audio.clear()
            world.activate(world.albums[0])
            compare(audio.signalArguments[0][0].browseId, "MPREb_TTd1AymO2ca")
        }

        function test_localArtworkAndFeatured() {
            verify(world.profile !== null)
            const entries = world.films.concat(world.episodes, world.albums, world.books, world.recordings,
                ...world.shelves.map(g => g.items))
            for (const entry of entries) {
                const probe = createTemporaryObject(artworkProbe, world, { source: entry.cover })
                verify(String(probe.source).startsWith("file:") || String(probe.source).startsWith("qrc:"), entry.title)
                compare(probe.status, Image.Ready, entry.title)
                probe.destroy()
            }
            compare(new Set(world.episodes.map(s => s.cover)).size, 9)
            visitSection("Featured")
            const trailer = findChild(world, "wizardingLatestTeaser")
            verify(trailer !== null)
            trailer.triggered()
            compare(featured.signalArguments[0][0].videoId, "smavD1fopZ8")
        }

        function test_creditBanksStaySideBySideInLandscape() {
            visitSection("Information")
            const credits = findChild(world, "universeFilmCredits")
            const people = findChild(credits, "filmCreditPeople")
            const metadata = findChild(credits, "filmCreditMetadata")
            verify(!!people && !!metadata)
            compare(credits.people.map(person => person.name),
                    ["Michael Crichton", "Steven Spielberg", "John Williams", "Stan Winston"])
            compare(credits.catalogues.length, 4)
            verify(people.x < metadata.x)
            compare(people.y, metadata.y)
            try {
                harness.width = 640
                harness.height = 360
                tryVerify(() => metadata.width < 310)
                verify(people.x + people.width < metadata.x)
                compare(people.y, metadata.y)
                verify(metadata.x + metadata.width <= credits.width)
            } finally {
                harness.width = 1280
                harness.height = 720
            }
        }

        function test_sharedFilmCredits_data() {
            return [
                { tag: "Bond", title: "James Bond", people: ["Sean Connery", "George Lazenby",
                    "Roger Moore", "Timothy Dalton", "Pierce Brosnan", "Daniel Craig"],
                    catalogues: ["Apple Books", "Cinemeta", "YouTube Music"] },
                { tag: "Ghibli", title: "Studio Ghibli", people: ["Hayao Miyazaki", "Isao Takahata",
                    "Tomomi Mochizuki", "Yoshifumi Kondō", "Hiroyuki Morita", "Gorō Miyazaki", "Hiromasa Yonebayashi"],
                    catalogues: ["Apple Books", "Cinemeta", "YouTube Music", "MyAnimeList (MAL)"] }
            ]
        }

        function creditText(item, value) {
            if (item.text === value && item.font !== undefined)
                return item
            for (const child of item.children || []) {
                const match = creditText(child, value)
                if (match) return match
            }
            return null
        }

        function test_sharedFilmCreditsTypography_data() {
            return [
                { tag: "Bond", title: "James Bond" },
                { tag: "Ghibli", title: "Studio Ghibli" },
                { tag: "Jurassic", title: "Jurassic Park" }
            ]
        }

        function test_sharedFilmCreditsTypography(data) {
            try {
                world.universeName = data.title
                visitSection("Information")
                const credits = findChild(world, "universeFilmCredits")
                verify(!!credits)
                const heading = creditText(credits, "End Credits")
                const people = findChild(credits, "filmCreditPeople")
                const metadata = findChild(credits, "filmCreditMetadata")
                const person = creditText(people, credits.people[0].name)
                const catalogue = creditText(metadata, credits.catalogues[0].name)
                const role = creditText(people, credits.people[0].role)
                verify(!!heading && !!person && !!catalogue && !!role)
                compare(heading.font.family, "Cinzel")
                compare(heading.font.capitalization, Font.AllUppercase)
                verify(heading.font.letterSpacing > 0)
                compare(person.font.family, "Fraunces")
                compare(role.font.family, catalogue.font.family)
                verify(catalogue.font.family !== "Fraunces")
            } finally {
                world.universeName = "Jurassic Park"
            }
        }

        function test_sharedFilmCredits(data) {
            try {
                world.universeName = data.title
                compare(world.filmCredits, true)
                visitSection("Information")
                const credits = findChild(world, "universeFilmCredits")
                verify(!!credits)
                compare(credits.people.map(person => person.name), data.people)
                compare(credits.catalogues.map(catalogue => catalogue.name), data.catalogues)
                for (const catalogue of credits.catalogues) {
                    const probe = createTemporaryObject(artworkProbe, world, { source: catalogue.mark })
                    compare(probe.status, Image.Ready, catalogue.name)
                    probe.destroy()
                }
                const people = findChild(credits, "filmCreditPeople")
                const metadata = findChild(credits, "filmCreditMetadata")
                verify(!!people && !!metadata)
                verify(people.x + people.width < metadata.x)
                compare(people.y, metadata.y)
            } finally {
                world.universeName = "Jurassic Park"
            }
        }

        function test_creditsAreOptInAndUsePageScroll() {
            verify(world.profile !== null)
            const section = findChild(world, "wizardingInformationSection")
            const viewport = findChild(world, "wizardingScroll")
            visitSection("Information")
            const credits = findChild(world, "universeFilmCredits")
            compare(credits.visible, true)
            compare(credits.color, "#000000")
            verify(credits.implicitHeight > 390)
            world.revealSection(section, false)
            verify(viewport.contentY > 0)
            const top = viewport.contentY
            world.forceActiveFocus()
            keyClick(Qt.Key_PageDown)
            tryVerify(() => viewport.contentY > top)
            wait(500)
            world.revealSection(section, false)
            const beforeWheel = viewport.contentY
            mouseWheel(viewport, viewport.width / 2, 255, 0, -120)
            tryVerify(() => viewport.contentY > beforeWheel)
            const ground = findChild(world, "universeFilmCreditsGround")
            compare(ground.width, harness.width)
            world.universeName = "Dune"
            tryVerify(() => !findChild(world, "universeFilmCredits"))
            world.universeName = "Jurassic Park"
            harness.width = 1280
        }
    }
}
