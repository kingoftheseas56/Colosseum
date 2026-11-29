import QtQuick
import QtTest
import "../../qml" as Colosseum

Item {
    id: harness
    width: 1150
    height: 790

    Colosseum.WizardingWorldPage {
        id: world
        anchors.fill: parent
        universeName: "Harry Potter"
        reducedMotion: true
    }

    Loader {
        id: routedWorld
        active: false
        asynchronous: true
    }

    SignalSpy { id: books; target: world; signalName: "bookRequested" }
    SignalSpy { id: films; target: world; signalName: "watchRequested" }
    SignalSpy { id: comic; target: world; signalName: "comicsArchiveRequested" }
    SignalSpy { id: audio; target: world; signalName: "audioRequested" }
    SignalSpy { id: trailer; target: world; signalName: "trailerRequested" }

    TestCase {
        name: "WizardingWorld"
        when: windowShown

        function test_catalogueCoverageAndOrdering() {
            compare(world.books.length, 43)
            compare(world.novels.length, 7)
            compare(world.films.length + world.screens.length, 19)
            compare(world.recordings.length, 33)
            compare(world.albums.length, 11)
            compare(world.music.length, 12)
            const sectionNames = ["Novels", "Films", "Audiobooks", "Soundtracks", "Beyond"]
            const sections = sectionNames.map(name => findChild(world, "wizarding" + name + "Section"))
            for (let i = 1; i < sections.length; ++i)
                verify(sections[i - 1].y < sections[i].y)
            const works = world.books.concat(world.films, world.screens, world.recordings, world.albums, world.music)
            compare(new Set(works.map(work => work.id)).size, works.length)
            verify(works.every(work => String(work.cover).startsWith("file:")))
        }

        function test_percyFeaturedRoutesExactTrailer() {
            const previousWorld = world.universeName
            try {
                world.universeName = "Percy Jackson"
                const featured = findChild(world, "wizardingFeaturedSection")
                const action = findChild(featured, "wizardingLatestTeaser")
                verify(featured.available)
                verify(action.enabled)
                trailer.clear()
                action.triggered()
                compare(trailer.count, 1)
                compare(trailer.signalArguments[0][0].videoId, "UrJmNU1GeMg")
                compare(trailer.signalArguments[0][0].title, world.feature.title)
            } finally {
                world.universeName = previousWorld
            }
        }

        function test_loaderStartsWithSelectedFranchise() {
            try {
                routedWorld.setSource("../../qml/WizardingWorldPage.qml", { universeName: "Dune" })
                routedWorld.active = true
                tryCompare(routedWorld, "status", Loader.Ready)
                compare(routedWorld.item.universeName, "Dune")
                compare(routedWorld.item.heading, "Dune")
                routedWorld.active = false
                routedWorld.setSource("../../qml/WizardingWorldPage.qml", { universeName: "Slow Horses" })
                routedWorld.active = true
                tryCompare(routedWorld, "status", Loader.Ready)
                compare(routedWorld.item.universeName, "Slow Horses")
            } finally {
                routedWorld.active = false
            }
        }

        function test_galleryUsesAvailableWidth() {
            const previousWorld = world.universeName
            try {
                world.universeName = "Slow Horses"
                const gallery = findChild(world, "wizardingGallerySection")
                const photo = findChild(gallery, "wizardingGallery_0")
                verify(gallery.available)
                compare(photo.width, gallery.width)
                compare(photo.height, photo.width * 9 / 16)
            } finally {
                world.universeName = previousWorld
            }
        }

        function verifyInside(item, parent, margin) {
            const point = item.mapToItem(parent, 0, 0)
            verify(point.x >= margin - 1, item.objectName + " is clipped at its left edge")
            verify(point.y >= margin - 1, item.objectName + " is clipped at its top edge")
            verify(point.x + item.width <= parent.width - margin + 1,
                   item.objectName + " is clipped at its right edge")
            verify(point.y + item.height <= parent.height - margin + 1,
                   item.objectName + " is clipped at its bottom edge")
        }

        function descendantsByObjectName(item, objectName, matches) {
            const result = matches || []
            for (const child of item.children || []) {
                if (child.objectName === objectName)
                    result.push(child)
                if (child.children)
                    descendantsByObjectName(child, objectName, result)
            }
            return result
        }

        function test_informationFolioWorldDataAndCredits() {
            const previousWorld = world.universeName
            try {
                const common = ["Apple Books", "AudioSilo", "Cinemeta"]
                const music = ["YouTube Music"]
                const comics = ["Grand Comics Database (GCD)"]
                const expectedWorlds = [
                    { name: "Harry Potter", creator: "J. K. Rowling", catalogues: common.concat(music) },
                    { name: "Slow Horses", creator: "Mick Herron", catalogues: common.concat(music) },
                    { name: "Percy Jackson", creator: "Rick Riordan", catalogues: common.concat(comics) },
                    { name: "Dune", creator: "Frank Herbert", catalogues: common.concat(music, comics) },
                    { name: "Lord of the Rings", creator: "J. R. R. Tolkien", catalogues: common.concat(music, comics) },
                    { name: "A Song of Ice and Fire", creator: "George R. R. Martin", catalogues: common.concat(music, comics) }
                ]
                const folio = findChild(world, "wizardingInformationFolio")
                verify(folio !== null)
                for (const entry of expectedWorlds) {
                    world.universeName = entry.name
                    compare(world.informationData.creator, entry.creator)
                    compare(folio.folioMode, true)
                    compare(folio.summary, "Synopsis pending editorial review.")
                    compare(folio.summaryFormat, Text.PlainText)
                    compare(folio.facts.length, 0)
                    compare(folio.attributionText, "")
                    compare(world.informationCatalogues.map(catalogue => catalogue.name), entry.catalogues)
                    compare(descendantsByObjectName(folio, "wizardingCatalogueName").map(item => item.text), entry.catalogues)
                }

                compare(world.synopsisFor({ synopsis: "" }), "Synopsis pending editorial review.")
                compare(world.synopsisFor({ synopsis: "   " }), "Synopsis pending editorial review.")
                const resolvedMarks = world.informationCatalogues
                    .filter(entry => String(entry.mark).length > 0).map(entry => entry.name)
                compare(resolvedMarks, ["Apple Books", "AudioSilo"])
            } finally {
                world.universeName = previousWorld
            }
        }

        function test_informationFolioDesktopCompactBoundsAndFinalScroll() {
            const previousWorld = world.universeName
            const previousWidth = harness.width
            const previousHeight = harness.height
            try {
                harness.width = 1150
                harness.height = 790
                world.universeName = "Percy Jackson"
                const folio = findChild(world, "wizardingInformationFolio")
                const synopsisLeaf = findChild(folio, "wizardingSynopsisLeaf")
                const catalogueLeaf = findChild(folio, "wizardingCatalogueLeaf")
                const synopsis = findChild(folio, "wizardingSynopsisText")
                const creator = findChild(folio, "wizardingCreatorCredit")
                const catalogueHeading = findChild(folio, "wizardingCatalogueHeading")
                verify(synopsisLeaf.x < catalogueLeaf.x)
                compare(synopsisLeaf.width, (folio.width - 14) / 2)
                compare(synopsisLeaf.height, catalogueLeaf.height)
                compare(synopsis.font.family, "Switzer")
                compare(synopsis.font.pixelSize, 18)
                compare(synopsis.textFormat, Text.PlainText)
                compare(creator.text, "Created by Rick Riordan")
                compare(creator.font.family, "Switzer")
                compare(creator.font.pixelSize, 15)
                compare(creator.font.weight, Font.DemiBold)
                compare(catalogueHeading.font.family, world.textFamily)
                verifyInside(synopsis, synopsisLeaf, folio.inset)
                verifyInside(creator, synopsisLeaf, folio.inset)
                verifyInside(catalogueHeading, catalogueLeaf, folio.inset)
                for (const nameItem of descendantsByObjectName(folio, "wizardingCatalogueName")) {
                    const namePoint = nameItem.mapToItem(nameItem.parent, 0, 0)
                    verify(Math.abs(namePoint.y + nameItem.height / 2 - nameItem.parent.height / 2) < 1,
                           nameItem.text + " is not centered in its catalogue row")
                }

                const page = findChild(world, "wizardingScroll")
                const section = findChild(world, "wizardingInformationSection")
                world.revealSection(section, false)
                const desktopBottom = section.mapToItem(page.contentItem, 0, section.height).y
                const desktopMaxScroll = Math.max(0, page.contentHeight - page.height)
                verify(page.contentY <= desktopMaxScroll + 1)
                verify(page.contentY + page.height >= desktopBottom)
                verify(page.contentHeight - desktopBottom >= 95)
                page.contentY = desktopMaxScroll
                verify(page.contentY + page.height >= desktopBottom + 95)

                harness.width = 360
                tryCompare(world, "width", 360)
                tryCompare(folio, "width", 312)
                verify(catalogueLeaf.y > synopsisLeaf.y)
                compare(synopsisLeaf.width, 298)
                compare(catalogueLeaf.width, synopsisLeaf.width)
                compare(synopsis.font.pixelSize, 16)
                compare(creator.font.pixelSize, 14)
                verifyInside(synopsis, synopsisLeaf, folio.inset)
                verifyInside(creator, synopsisLeaf, folio.inset)
                verifyInside(catalogueHeading, catalogueLeaf, folio.inset)

                world.revealSection(section, false)
                const compactBottom = section.mapToItem(page.contentItem, 0, section.height).y
                const compactMaxScroll = Math.max(0, page.contentHeight - page.height)
                verify(page.contentY <= compactMaxScroll + 1)
                verify(page.contentY + page.height >= compactBottom)
                verify(page.contentHeight - compactBottom >= 95)
                page.contentY = compactMaxScroll
                verify(page.contentY + page.height >= compactBottom + 95)
            } finally {
                world.universeName = previousWorld
                harness.width = previousWidth
                harness.height = previousHeight
            }
        }

        function test_dexterInformationKeepsLegacySynopsisFactsAndCatalogues() {
            const previousWorld = world.universeName
            try {
                world.universeName = "Dexter"
                const folio = findChild(world, "wizardingInformationFolio")
                verify(world.profile !== null)
                compare(world.informationData, null)
                compare(folio.folioMode, false)
                compare(folio.summary, world.profile.summary)
                compare(folio.summaryFormat, Text.PlainText)
                compare(JSON.stringify(folio.facts), JSON.stringify(world.profile.facts))
                const summary = findChild(folio, "wizardingLegacySummary")
                compare(summary.text, world.profile.summary)
                compare(summary.textFormat, Text.PlainText)
                compare(summary.font.family, world.textFamily)
                const factValues = descendantsByObjectName(folio, "wizardingLegacyFactValue").map(item => item.text)
                compare(JSON.stringify(factValues), JSON.stringify(world.profile.facts.map(fact => fact.value)))
                const legacyCatalogues = descendantsByObjectName(folio, "wizardingLegacyCatalogueName").map(item => item.text)
                compare(JSON.stringify(legacyCatalogues), JSON.stringify(["Apple Books", "Cinemeta"]))
                verify(!findChild(folio, "wizardingCatalogueHeading").visible)
                verify(!findChild(folio, "wizardingSynopsisAttribution").visible)
            } finally {
                world.universeName = previousWorld
            }
        }

        function test_literaryProfiles_data() {
            return [
                { tag: "Dexter", universe: "Dexter", wallSize: 12, order: "films" },
                { tag: "Slow Horses", universe: "Slow Horses", wallSize: 6, order: "films" },
                { tag: "Percy Jackson", universe: "Percy Jackson", wallSize: 5, order: "novels" },
                { tag: "Dune", universe: "Dune", wallSize: 7, order: "novels" },
                { tag: "Middle-earth", universe: "Lord of the Rings", wallSize: 13, order: "novels" },
                { tag: "Ice and Fire", universe: "A Song of Ice and Fire", wallSize: 12, order: "novels" }
            ]
        }

        function test_literaryProfiles(data) {
            world.universeName = data.universe
            try {
                compare(world.profile.order[0], data.order)
                compare(world.films.length, data.wallSize)
                verify(world.films.every(entry => entry.cover))
                verify(world.narrated.length > 0)
                verify(world.books.every(entry => /^\d+$/.test(entry.id)))

                const details = world.films.find(entry => entry.requestedSeason === 2) || world.films[0]
                films.clear()
                world.activate(details)
                compare(films.signalArguments[0][0].id, details.seriesId)
                compare(films.signalArguments[0][0].requestedSeason, details.requestedSeason)
                if (details.requestedSeason)
                    compare(films.signalArguments[0][0].type, "series")

                audio.clear()
                world.activate(world.narrated[0])
                verify(audio.signalArguments[0][0].workId)
                verify(audio.signalArguments[0][0].recordingId)
                verify(String(audio.signalArguments[0][0].cover).startsWith("file:"))

                if (data.universe === "Dexter") {
                    const original = world.profile.screenGroups[0].items
                    compare(original[1].seriesId, "tt1595870")
                    compare(new Set(original.map(entry => entry.cover)).size, 9)
                    compare(world.profile.screenGroups[1].items[2].requestedSeason, 2)
                    const artwork = findChild(world, "wizardingFilm_tt0773262:1_art")
                    verify(artwork !== null)
                    tryCompare(artwork, "status", Image.Ready)
                    comic.clear()
                    world.activate(world.shelves.find(shelf => shelf.key === "comics").items[0])
                    compare(comic.signalArguments[0][0].gcdId, 75235)
                    compare(comic.signalArguments[0][0].issueIds[0].id, "1124955")
                }
                if (data.universe === "Slow Horses") {
                    compare(world.shelves.find(shelf => shelf.key === "oxford-audio").items.length, 8)
                    compare(world.shelves.find(shelf => shelf.key === "oxford-books").items.length, 5)
                    compare(world.shelves.find(shelf => shelf.key === "oxford-tv").items[0].seriesId, "tt32132630")
                    const earlier = world.narrated.find(entry => entry.workId === "slow-horses")
                    compare(earlier.recordingId, "gerard-doyle-2017")
                    world.stepNarrator(1)
                    const later = world.narrated.find(entry => entry.workId === "slow-horses")
                    compare(later.recordingId, "gerard-doyle-2026")
                    verify(world.narrated.length > 1)
                }
            } finally {
                world.universeName = "Harry Potter"
            }
        }

        function test_iceAndFireSectionsComicsAndRoutes() {
            world.universeName = "A Song of Ice and Fire"
            try {
                compare(world.heading, "A Song of Ice and Fire")
                const names = ["Novels", "Comics", "Films", "Soundtracks", "Audiobooks", "Beyond", "Featured", "Information"]
                const sections = names.map(name => findChild(world, "wizarding" + name + "Section"))
                for (let i = 0; i < sections.length; ++i) {
                    verify(sections[i] !== null && sections[i].visible, names[i])
                    if (i > 0) verify(sections[i - 1].y < sections[i].y, names[i])
                }
                verify(!findChild(world, "wizardingGallerySection").visible)
                compare(world.books.map(book => book.id),
                        ["419935229", "419935303", "419935315", "419935414", "424007351"])
                compare(world.screenGroups.map(group => group.items.length), [8, 3, 1])
                compare(world.screenGroups.map(group => group.items[0].seriesId),
                        ["tt0944947", "tt11198330", "tt27497448"])
                compare(world.albums.length, 12)
                compare(world.profile.albumHeading, "Game of Thrones")
                compare(world.recordings.map(item => item.recordingId),
                        ["roy-dotrice-2004", "roy-dotrice-2011-2", "roy-dotrice-2011", "roy-dotrice-2011-2"])
                compare(world.narrated.length, 4)
                compare(world.editions.length, 1)
                compare(world.recordings.filter(item => item.partLabel === "Part 2 only").length, 2)
                compare(world.feature.trailer, "xZUavocHU2g")
                compare(world.shelves.find(shelf => shelf.key === "companion-recordings").items.length, 9)
                compare(world.shelves.find(shelf => shelf.key === "screen-companions").items.length, 10)
                verify(world.shelves.find(shelf => shelf.key === "upcoming-film").items[0].seriesId === "tt31205904")
                const every = world.books.concat(world.films, world.recordings, world.albums, world.comicWorks,
                    world.shelves.reduce((all, shelf) => all.concat(shelf.items), []))
                compare(new Set(every.map(work => work.id)).size, every.length)

                const comicsSection = findChild(world, "wizardingComicsSection")
                world.revealSection(comicsSection)
                const fan = findChild(comicsSection, "wizardingComicFan")
                compare(fan.count, 4)
                comic.clear()
                fan.activated(2)
                compare(comic.count, 1)
                compare(comic.signalArguments[0][0].id, "gcd:1664716")
                compare(comic.signalArguments[0][0].issueIds[0].id, "1664716")
                compare(comic.signalArguments[0][0].catalogueUrl, "https://www.comics.org/issue/1664716/")
                const title = findChild(comicsSection, "wizardingComicSeries")
                title.triggered()
                compare(comic.signalArguments[1][0].id, "gcd:68750")
                compare(comic.signalArguments[1][0].issueIds.length, 4)
                const clash = findChild(comicsSection, "wizardingRow_clash-of-kings")
                verify(clash !== null)
                clash.itemRequested(clash.items[1])
                compare(comic.signalArguments[2][0].catalogueUrl, "https://www.comics.org/series/155323/")

                films.clear()
                world.activate(world.films.find(entry => entry.id === "tt11198330:2"))
                compare(films.signalArguments[0][0].id, "tt11198330")
                compare(films.signalArguments[0][0].requestedSeason, 2)
                trailer.clear()
                findChild(findChild(world, "wizardingFeaturedSection"), "wizardingLatestTeaser").triggered()
                compare(trailer.signalArguments[0][0].videoId, "xZUavocHU2g")
            } finally {
                world.universeName = "Harry Potter"
            }
        }

        function test_iceAndFireCompactBoundsAndEveryArtworkResolves() {
            const previousWidth = harness.width
            world.universeName = "A Song of Ice and Fire"
            try {
                harness.width = 420
                tryCompare(world, "compact", true)
                const comicsSection = findChild(world, "wizardingComicsSection")
                world.revealSection(comicsSection)
                const fan = findChild(comicsSection, "wizardingComicFan")
                verify(fan.width <= comicsSection.width)
                for (let i = 0; i < fan.count; ++i) {
                    const card = findChild(fan, "coverFanCard_" + i)
                    const point = card.mapToItem(comicsSection, 0, 0)
                    verify(point.x >= -12 && point.x + card.width <= comicsSection.width + 12, "fan card " + i)
                }
                const every = world.books.concat(world.films, world.recordings, world.albums, world.comicWorks,
                    world.shelves.reduce((all, shelf) => all.concat(shelf.items), []))
                const missing = every.filter(work => !work.cover).map(work => work.id)
                compare(missing.sort(), ["tt10178104", "tt2972984", "tt31205904", "tt3645842"])
                verify(every.filter(work => work.cover).every(work => String(work.cover).startsWith("file:")))
            } finally {
                harness.width = previousWidth
                world.universeName = "Harry Potter"
            }
        }

        function test_galleryEscapeAfterArrowNavigation() {
            world.showGallery(0)
            compare(world.picture, 0)
            keyClick(Qt.Key_Right)
            compare(world.picture, 1)
            keyClick(Qt.Key_Escape)
            compare(world.picture, -1)
        }

        function test_retractIndexFitsAllEightFilmFrames() {
            const sidebar = findChild(world, "wizardingIndexSidebar")
            const toggle = findChild(sidebar, "wizardingIndexCollapse")
            verify(toggle.visible)
            compare(toggle.x + toggle.width / 2, sidebar.width)
            verify(!findChild(world, "wizardingIndexToggle").visible)
            const stage = findChild(world, "wizardingCinemaStage")
            world.revealSection(findChild(world, "wizardingFilmsSection"))
            const harryPotter = findChild(world, "wizardingFilmSeries_0")
            mouseClick(harryPotter, harryPotter.width / 2, harryPotter.height / 2)
            const last = findChild(stage, "wizardingFilm_tt1201607")
            verify(last !== null)
            verify(last.mapToItem(stage, last.width, last.height).x > stage.width)
            mouseClick(toggle, toggle.width / 2, toggle.height / 2)
            tryVerify(() => last.mapToItem(stage, last.width, last.height).x <= stage.width)
            stage.forceActiveFocus()
            keyClick(Qt.Key_Right)
            films.clear()
            keyClick(Qt.Key_Return)
            compare(films.signalArguments[0][0].canonicalSourceId, "tt0295297")
            keyClick(Qt.Key_Left)
            mouseClick(toggle, toggle.width / 2, toggle.height / 2)
            tryVerify(() => last.mapToItem(stage, last.width, last.height).x > stage.width)
        }

        function test_coreAndSupplementalExactRequests() {
            books.clear()
            films.clear()
            audio.clear()

            let shelf = findChild(world, "wizardingNovelsSection")
            world.revealSection(shelf)
            const novel = findChild(world, "wizardingWork_1037193578")
            verify(novel !== null)
            tryCompare(findChild(novel, "wizardingWork_1037193578_art"), "status", Image.Ready)
            mouseClick(novel, novel.width / 2, novel.height / 2)
            compare(books.signalArguments[0][0].id, "1037193578")

            shelf = findChild(world, "wizardingFilmsSection")
            world.revealSection(shelf)
            const beasts = findChild(shelf, "wizardingFilmSeries_1")
            verify(beasts !== null)
            mouseClick(beasts, beasts.width / 2, beasts.height / 2)
            const film = findChild(shelf, "wizardingFilm_tt3183660")
            verify(film !== null)
            mouseClick(film, film.width / 2, film.height / 2)
            compare(films.signalArguments[0][0].id, "tt3183660")

            shelf = findChild(world, "wizardingAudiobooksSection")
            world.revealSection(shelf)
            const arrow = findChild(shelf, "wizardingNextNarrator")
            verify(arrow !== null)
            mouseClick(arrow, arrow.width / 2, arrow.height / 2)
            compare(world.narration.suffix, "stephen-fry-2015")
            compare(world.narrated.length, 7)
            const recording = findChild(shelf, "wizardingWork_audiosilo:harry-potter-and-the-philosophers-stone:stephen-fry-2015")
            verify(recording !== null)
            mouseClick(recording, recording.width / 2, recording.height / 2)
            compare(audio.signalArguments[0][0].workId, "harry-potter-and-the-philosophers-stone")
            compare(audio.signalArguments[0][0].recordingId, "stephen-fry-2015")

            const vault = findChild(world, "wizardingRow_filmVault")
            world.revealSection(vault)
            const scroll = findChild(world, "wizardingScroll")
            const before = scroll.contentY
            verify(vault.seeAllPin !== null)
            vault.seeAllRequested(vault.seeAllPin)
            const seeAll = findChild(world, "wizardingSeeAll")
            compare(seeAll.items.length, 12)
            seeAll.itemRequested(seeAll.items[0])
            compare(books.signalArguments[1][0].id, "1596867447")
            verify(world.requestEscape())
            compare(scroll.contentY, before)

            const extras = findChild(world, "wizardingRow_screens")
            extras.currentIndex = extras.items.findIndex(item => item.id === "tt1781796")
            extras.activateFocused()
            compare(films.signalArguments[1][0].id, "tt1781796")
            compare(films.signalArguments[1][0].type, "movie")

            const records = findChild(world, "wizardingSoundtracksSection")
            const album = findChild(records, "wizardingWork_MPREb_IiJAQ82NVju")
            verify(album !== null)
            world.revealSection(album)
            mouseClick(album, album.width / 2, album.height / 2)
            compare(audio.signalArguments[1][0].browseId, "MPREb_IiJAQ82NVju")
        }
    }
}
