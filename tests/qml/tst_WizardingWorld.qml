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
        anchors.fill: parent
        visible: false // This fixture tests initial routing, not rendering.
    }

    SignalSpy { id: books; target: world; signalName: "bookRequested" }
    SignalSpy { id: films; target: world; signalName: "watchRequested" }
    SignalSpy { id: comic; target: world; signalName: "comicsArchiveRequested" }
    SignalSpy { id: audio; target: world; signalName: "audioRequested" }
    SignalSpy { id: trailer; target: world; signalName: "trailerRequested" }

    TestCase {
        name: "WizardingWorld"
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

        function verifyAdjacentBooks(baseId, alternateIds) {
            const group = world.libraryCategories.find(category => category.books.some(book => book.id === baseId))
            verify(group, "Missing book " + baseId)
            const first = group.books.findIndex(book => book.id === baseId)
            compare(group.books.slice(first + 1, first + 1 + alternateIds.length).map(book => book.id), alternateIds)
            for (let i = 0; i < alternateIds.length; ++i) {
                books.clear()
                world.activate(group.books[first + 1 + i].entry)
                compare(books.count, 1)
                compare(books.signalArguments[0][0].id, alternateIds[i])
            }
        }

        function test_catalogueCoverageAndOrdering() {
            world.universeName = "Harry Potter"
            compare(world.books.length, 43)
            compare(findChild(world, "wizardingBooksHeading").text, "Books")
            compare(world.libraryBookCount, 43)
            compare(world.libraryCategories.map(group => group.title),
                ["The novels", "The Stage Play & Screenplays", "Hogwarts Library & Lore",
                 "Reference & Companion Books", "Harry Potter Film Vault", "Pocket Potters"])
            compare(world.libraryCategories.map(group => group.books.length), [7, 4, 4, 7, 12, 9])
            compare(world.novels.length, 7)
            compare(world.films.length + world.screens.length, 19)
            compare(world.recordings.length, 33)
            compare(world.albums.length, 11)
            compare(world.music.length, 12)
            const sectionNames = ["Novels", "Films", "Audiobooks", "Soundtracks", "SeriesReels"]
            const sections = sectionNames.map(name => findChild(world, "wizarding" + name + "Section"))
            for (let i = 1; i < sections.length; ++i)
                verify(sections[i - 1].y < sections[i].y)
            const works = world.books.concat(world.films, world.screens, world.recordings, world.albums, world.music)
            compare(new Set(works.map(work => work.id)).size, works.length)
            verify(works.every(work => String(work.cover).startsWith("file:")))
        }

        function test_harryPotterEditorialLayout() {
            // Start from a fresh Harry Potter selection regardless of preceding tests.
            world.universeName = "Dune"
            world.universeName = "Harry Potter"
            const index = findChild(world, "wizardingIndexSidebar")
            verify(!index.rows.some(row => row.title === "Beyond the Saga"))
            compare(index.rows.find(row => row.key === "seriesReels").title, "Specials")
            compare(world.seriesReelLabel, "Specials & Documentaries")
            visitSection("SeriesReels")
            const reel = findChild(world, "wizardingSeriesReel_specials")
            compare(reel.stills.map(entry => entry.id), world.screens
                .filter(entry => entry.id !== world.feature.seriesId).map(entry => entry.id))
            verify(!world.films.some(entry => entry.id === world.feature.seriesId))
            visitSection("Audiobooks")
            const tab = findChild(world, "wizardingAudioTab_4")
            compare(tab.accessibleName, "Companion")
            compare(world.audioGroupIndex, 0)
            compare(findChild(world, "wizardingAudioTab_0").accessibleName, "Stephen Fry (2024 edition)")
            compare(findChild(world, "wizardingNextNarrator"), null)
            tab.triggered()
            const rack = findChild(world, "wizardingAudiobookRack")
            compare(rack.entries.length, 5)
            audio.clear()
            rack.itemRequested(rack.entries[0])
            compare(audio.signalArguments[0][0].recordingId, "eddie-redmayne-2017")
            findChild(world, "wizardingAudioTab_0").triggered()
            compare(rack.entries.length, 7)
            visitSection("Soundtracks")
            const soundtrack = findChild(world, "wizardingSoundtrackRack")
            compare(soundtrack.entries.length, 11)
            findChild(world, "wizardingAlbumSeries_1").triggered()
            compare(soundtrack.entries.length, 5)
            verify(soundtrack.entries.some(item => item.browseId === "MPREb_w47pQAuBclY"))
            findChild(world, "wizardingAlbumSeries_0").triggered()
            verify(index.rows.find(row => row.key === "featured"))
            visitSection("Information")
            const folio = findChild(world, "wizardingInformationFolio")
            compare(world.informationTitle, "Platform 9¾")
            compare(folio.summary, "You\u2019re a wizard, Harry")
            const leaf = findChild(folio, "wizardingSynopsisLeaf")
            const quote = findChild(leaf, "wizardingFolioQuote")
            verify(quote && quote.visible, "The quote should be visible on the left leaf")
            compare(quote.text, folio.summary)
            compare(quote.horizontalAlignment, Text.AlignHCenter)
            verify(Math.abs(quote.y + quote.height / 2 - leaf.height / 2) <= 1)
            verify(quote.font.italic && quote.font.family.indexOf("Literata") >= 0)
            verify(findChild(leaf, "wizardingCreatorCredit").mapToItem(leaf, 0, 0).y > quote.y + quote.height)
            compare(world.informationCatalogues.length, 4)
            verify(world.informationCatalogues.every(catalogue => String(catalogue.mark).endsWith("-black.svg")))
        }

        function test_narratorPickerAdaptsWithoutResettingEdition() {
            const oldWidth = harness.width
            const oldWorld = world.universeName
            try {
                world.universeName = "Harry Potter"
                harness.width = 1450
                visitSection("Audiobooks")
                const picker = findChild(world, "wizardingAudioPicker")
                verify(picker && !picker.visible)
                findChild(world, "wizardingAudioTab_2").triggered()
                harness.width = 420
                tryCompare(picker, "visible", true)
                compare(picker.current.text, "Jim Dale (2015 edition)")
                compare(picker.options[picker.options.length - 1].text, "Companion")
                harness.width = 1450
                tryCompare(picker, "visible", false)
                compare(world.narration.name, "Jim Dale")
            } finally {
                harness.width = oldWidth
                world.universeName = oldWorld
                const first = findChild(world, "wizardingAudioTab_0")
                if (first) first.triggered()
            }
        }
        function test_westerosCarriesReviewDefaults() {
            const previousWorld = world.universeName
            try {
                world.universeName = "A Song of Ice and Fire"
                const index = findChild(world, "wizardingIndexSidebar")
                compare(index.rows[0].key, "films")
                verify(!index.rows.some(row => row.title === "Beyond the Saga"))
                compare(findChild(world, "wizardingScreenTabs").titles,
                    ["Game of Thrones", "House of the Dragon", "A Knight of the Seven Kingdoms"])
                const cinema = findChild(world, "wizardingScreenCinema")
                findChild(world, "wizardingScreenSeries_2").triggered()
                compare(cinema.filmGroups[0].items[0].seriesId, "tt27497448")
                visitSection("Audiobooks")
                const rack = findChild(world, "wizardingAudiobookRack")
                compare(rack.firstTile, null)
                findChild(world, "wizardingAudioTab_1").triggered()
                compare(rack.entries.length, 9)
                compare(rack.entries[0].recordingId, "harry-lloyd-2015")
                compare(world.seriesReels.reduce((count, group) => count + group.items.length, 0), 11)
                compare(world.soundtrackGroups.map(group => group.items.length), [8, 3, 1])
                compare(world.comics.volumes.length, 4)
                compare(world.informationTitle, "The Shadow Lands")
                compare(world.informationSummary, "The night is dark and full of terrors.")
                verify(world.informationCatalogues.every(catalogue => !!catalogue.mark))
                verify(!index.rows.some(row => row.key === "beyond"))
            } finally { world.universeName = previousWorld }
        }
        function test_dexterComicsDoubleFeatureAndBrand() {
            const previousWorld = world.universeName
            try {
                world.universeName = "Dexter"
                const index = findChild(world, "wizardingIndexSidebar")
                verify(String(index.worldWordmark).endsWith("/dexter.svg"))
                compare(index.rows.filter(row => row.key === "comics").length, 1)
                visitSection("Comics")
                const bill = findChild(world, "wizardingComicDoubleFeature")
                verify(bill !== null)
                compare(bill.billTitle, "Comics")
                compare(bill.films.map(item => item.id), ["gcd:75235", "gcd:79114"])
                comic.clear()
                bill.filmRequested(bill.films[1])
                compare(comic.signalArguments[0][0].gcdId, 79114)
            } finally { world.universeName = previousWorld }
        }
        function test_percyFlowKeepsAdaptationsSeparate() {
            const previous = world.universeName
            try {
                world.universeName = "Percy Jackson"
                visitSection("Comics")
                const flow = findChild(world, "wizardingChronologicalComics")
                verify(flow !== null)
                compare(world.comicChronologyGroups.map(group => group.items.length), [5, 4, 3])
                compare(world.comicPosterRows.length, 0)
                compare(flow.volumes[0].id, "gcd:1253869")
                findChild(world, "wizardingComicSeriesTab_1").triggered()
                compare(flow.volumes[0].id, "gcd:1559054")
                findChild(world, "wizardingComicSeriesTab_2").triggered()
                compare(flow.volumes[0].id, "gcd:1449139")
                comic.clear()
                flow.opened(2)
                compare(comic.signalArguments[0][0].id, "gcd:1745899")
            } finally { world.universeName = previous }
        }

        function test_largeNarratorListsUseOneDropdown() {
            const previous = world.universeName
            try {
                for (const [name, count] of [["Star Wars", 32], ["Star Trek", 23]]) {
                    world.universeName = name
                    visitSection("Audiobooks")
                    const picker = findChild(world, "wizardingAudioPicker")
                    verify(picker && picker.visible, name)
                    compare(picker.options.length, count, name)
                    const first = world.editions[0]
                    compare(picker.current.text, first.label ? first.name + " (" + first.label + ")" : first.name)
                    picker.picked("1")
                    compare(world.audioGroupIndex, 1)
                    compare(world.narration.key, world.editions[1].key)
                    const rack = findChild(world, "wizardingAudiobookRack")
                    compare(rack.firstTile, null)
                    verify(rack.entries.length > 0)
                    verify(rack.entries.every(item => item.editionKeys.includes(world.narration.key)))
                }
            } finally { world.universeName = previous }
        }

        function test_westerosChronologicalComicFlow() {
            const previousWorld = world.universeName
            try {
                world.universeName = "A Song of Ice and Fire"
                visitSection("Comics")
                const flow = findChild(world, "wizardingChronologicalComics")
                verify(flow !== null)
                compare(flow.volumes.length, 6)
                verify(flow.volumes[0].title.endsWith("Volume 1"))
                verify(flow.volumes[5].title.includes("Part II"))
                verify(!findChild(world, "wizardingComicFan").visible)
                compare(world.comicPosterRows.length, 0)
                comic.clear()
                flow.volumeRequested(flow.volumes[5])
                compare(comic.signalArguments[0][0].id, flow.volumes[5].id)
            } finally { world.universeName = previousWorld }
        }
        function test_reviewDefaultsAcrossLiteraryProfiles() {
            const previousWorld = world.universeName
            try {
                for (const name of ["Dexter", "Slow Horses", "Percy Jackson", "Dune",
                    "Jurassic Park", "Studio Ghibli", "Sherlock Holmes", "Avatar: The Last Airbender",
                    "DC Animated Universe", "Star Wars", "Star Trek", "James Bond"]) {
                    world.universeName = name
                    const index = findChild(world, "wizardingIndexSidebar")
                    verify(!index.rows.some(row => row.title === "Beyond the Saga"), name)
                    if (world.recordings.length) {
                        visitSection("Audiobooks")
                        compare(findChild(world, "wizardingAudiobookRack").firstTile, null, name)
                    }
                    const sideAlbums = world.scoreShelves.reduce((entries, group) => entries.concat(group.items), [])
                    verify(sideAlbums.every(item => !(item.browseId && !item.videoId)), name)
                }
            } finally { world.universeName = previousWorld }
        }
        function test_middleEarthEditorialLayout() {
            const previousWorld = world.universeName
            try {
                world.universeName = "Lord of the Rings"
                const index = findChild(world, "wizardingIndexSidebar")
                verify(!index.rows.some(row => row.title === "Beyond the Saga"))
                compare(index.rows.find(row => row.key === "doubleBill").title, "Two Roads")
                visitSection("Audiobooks")
                const rack = findChild(world, "wizardingAudiobookRack")
                compare(rack.firstTile, null)
                const picker = findChild(world, "wizardingAudioPicker")
                verify(picker && picker.visible)
                compare(picker.current.text, "Andy Serkis")
                compare(picker.options.length, world.editions.length)
                verify(picker.options.some(option => option.text.includes("Bernard Cribbins") && option.text.includes("Maurice Denham")))
                world.revealSection(findChild(world, "wizardingAudiobooksSection"))
                const trigger = findChild(picker, "wizardingAudioPickerAction")
                wait(100)
                trigger.forceActiveFocus()
                tryCompare(trigger, "activeFocus", true)
                keyClick(Qt.Key_Return)
                tryCompare(picker, "open", true)
                const inglis = world.editions.findIndex(edition => edition.name === "Rob Inglis")
                const list = findChild(picker, "wizardingAudioPickerList")
                verify(list !== null)
                tryCompare(list, "activeFocus", true)
                compare(list.currentIndex, 0)
                for (let i = 0; i < inglis; ++i) keyClick(Qt.Key_Down)
                keyClick(Qt.Key_Return)
                tryCompare(picker, "open", false)
                compare(picker.current.text, "Rob Inglis")
                verify(rack.entries.length > 0)
                verify(rack.entries.every(item => item.editionKeys.includes("Rob Inglis")))
                compare(world.libraryBookCount, 32)
                verify(!world.libraryCategories.some(group => group.title === "Illustrated editions"))
                verifyAdjacentBooks("1602694961", ["1602733630", "6446484137", "6782001013"])
                verifyAdjacentBooks("1602695461", ["1602728897"])
                verifyAdjacentBooks("1602671153", ["1617787445"])
                visitSection("Soundtracks")
                const soundtrack = findChild(world, "wizardingSoundtrackRack")
                compare(world.soundtrackGroups.map(group => group.title),
                    ["The Lord of the Rings", "The Hobbit", "The Rings of Power", "Animated films"])
                compare(world.soundtrackGroups.map(group => group.items.length), [6, 3, 19, 2])
                compare(world.albums.length, 30)
                compare(new Set(world.albums.map(item => item.id)).size, 30)
                compare(world.additionalScores.length, 0)
                for (let i = 0; i < 4; ++i) {
                    findChild(world, "wizardingAlbumSeries_" + i).triggered()
                    compare(soundtrack.entries.map(item => item.id),
                        world.soundtrackGroups[i].items.map(item => item.id))
                    verify(soundtrack.entries.every(item => item.browseId.startsWith("MPREb_") && !item.videoId))
                    audio.clear()
                    soundtrack.itemRequested(soundtrack.entries[0])
                    compare(audio.signalArguments[0][0].browseId, soundtrack.entries[0].browseId)
                }
                verify(world.soundtrackGroups[2].items.some(item => item.browseId === "MPREb_GVhPwKRN0j2"))
                visitSection("TwoTitle")
                const bill = findChild(world, "wizardingTwoTitleBill")
                compare(bill.billTitle, "Two Roads Through Middle-earth")
                compare(bill.films.map(item => item.sign), ["Graphic Novel", "Upcoming Film"])
                verify(bill.films.every(item => String(item.cover).startsWith("file:")))
                comic.clear()
                films.clear()
                findChild(bill, "universeLiveFilm_gcd:28897").triggered()
                findChild(bill, "universeLiveFilm_tt32328070").triggered()
                compare(comic.signalArguments[0][0].gcdId, 28897)
                compare(films.signalArguments[0][0].canonicalSourceId, "tt32328070")
                visitSection("Information")
                const folio = findChild(world, "wizardingInformationFolio")
                const quote = findChild(folio, "wizardingFolioQuote")
                verify(quote.visible)
                compare(quote.text, "One Ring to rule them all")
                compare(quote.font.pixelSize, 35)
                compare(world.informationTitle, "The Red Book")
                compare(world.informationCatalogues.length, 5)
                verify(world.informationCatalogues.every(source => String(source.mark).length > 0))
            } finally {
                world.universeName = previousWorld
            }
        }

        function test_percyFeaturedRoutesExactTrailer() {
            const previousWorld = world.universeName
            try {
                world.universeName = "Percy Jackson"
                const featured = findChild(world, "wizardingFeaturedSection")
                visitSection("Featured")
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
                // Async incubation may exceed QtTest's default 5 s on a loaded machine.
                tryCompare(routedWorld, "status", Loader.Ready, 30000)
                compare(routedWorld.item.universeName, "Dune")
                compare(routedWorld.item.heading, "Dune")
                routedWorld.active = false
                routedWorld.setSource("../../qml/WizardingWorldPage.qml", { universeName: "Slow Horses" })
                routedWorld.active = true
                // Async incubation may exceed QtTest's default 5 s on a loaded machine.
                tryCompare(routedWorld, "status", Loader.Ready, 30000)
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
                visitSection("Gallery")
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
                for (const entry of expectedWorlds) {
                    world.universeName = entry.name
                    compare(world.informationData.creator, entry.creator)
                    const expectedCopy = {
                        "Harry Potter": "You\u2019re a wizard, Harry",
                        // Review log L21, L29, L52; Claude handoff L22-27, L35.
                        "Lord of the Rings": "One Ring to rule them all",
                        "Slow Horses": "If Moscow rules meant watch your back, London rules meant cover your arse.",
                        "A Song of Ice and Fire": "The night is dark and full of terrors.",
                        "Percy Jackson": "",
                        "Dune": ""
                    }
                    const copy = expectedCopy[entry.name]
                    compare(world.informationSummary, copy)
                    compare(findChild(world, "wizardingInformationSection").available, !!copy)
                    compare(findChild(world, "wizardingIndexSidebar").rows.some(row => row.key === "information"), !!copy)
                    verify(world.informationCatalogues.every(catalogue => !!catalogue.mark), entry.name)
                    compare(world.informationCatalogues.map(catalogue => catalogue.name), entry.catalogues)
                    if (!copy) {
                        const section = findChild(world, "wizardingInformationSection")
                        tryCompare(section, "ready", false)
                        tryVerify(() => !findChild(section, "wizardingInformationFolio"))
                        continue
                    }
                    visitSection("Information")
                    const folio = findChild(world, "wizardingInformationFolio")
                    verify(folio)
                    compare(folio.folioMode, true)
                    compare(folio.summary, copy)
                    compare(folio.summaryFormat, Text.PlainText)
                    compare(folio.facts.length, 0)
                    compare(folio.attributionText, "")
                    compare(descendantsByObjectName(folio, "wizardingCatalogueName").map(item => item.text), entry.catalogues)
                }

                // Review log L52: no editorial placeholders; all present catalogues have marks.
                compare(world.synopsisFor({ synopsis: "" }), "")
                compare(world.synopsisFor({ synopsis: "   " }), "")
                const resolvedMarks = world.informationCatalogues
                    .filter(entry => String(entry.mark).length > 0).map(entry => entry.name)
                compare(resolvedMarks, common.concat(music, comics))
            } finally {
                world.universeName = previousWorld
            }
        }

        function test_slowHorsesClosingQuote() {
            const previousWorld = world.universeName
            const previousWidth = harness.width
            const previousHeight = harness.height
            try {
                world.universeName = "Slow Horses"
                for (const size of [[1280, 672], [920, 700], [390, 844]]) {
                    harness.width = size[0]
                    harness.height = size[1]
                    visitSection("Information")
                    const folio = findChild(world, "wizardingInformationFolio")
                    const leaf = findChild(folio, "wizardingSynopsisLeaf")
                    const quote = findChild(leaf, "wizardingFolioQuote")
                    const credit = findChild(leaf, "wizardingCreatorCredit")
                    compare(credit.text, "Created by Mick Herron")
                    verify(quote.visible && credit.visible)
                    tryVerify(() => credit.mapToItem(leaf, 0, 0).y >= quote.y + quote.height + 12,
                              1000, "Quote overlaps credit at width " + size[0])
                    verifyInside(quote, leaf, folio.inset)
                    verifyInside(credit, leaf, folio.inset)
                }
            } finally {
                harness.width = previousWidth
                harness.height = previousHeight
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
                world.universeName = "Sherlock Holmes"
                visitSection("Information")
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
                compare(creator.text, "Created by Arthur Conan Doyle")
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

        function test_dexterRollsEndCreditsAsWrittenInBlood() {
            // Dexter is a TV-show Universe: the End Credits roll, named "Written in Blood" (Hemanth 2026-11-30)
            const previousWorld = world.universeName
            try {
                // Review log L52; Claude handoff L24, L27, L35; Dune's authored
                // title is Arrakis (UniverseInformationData.js). Check both directions.
                world.universeName = "Dune"
                compare(world.informationTitle, "Arrakis")
                verify(!world.filmCredits)
                world.universeName = "Dexter"
                verify(world.filmCredits)
                compare(world.informationTitle, "Written in Blood")
                compare(findChild(world, "wizardingIndexSidebar").rows.find(row => row.key === "information").title,
                        "Written in Blood")
                compare(world.informationData.synopsis, "Tonight’s the night.")
                compare(JSON.stringify(world.informationData.filmPeople.map(person => person.name)),
                        JSON.stringify(["Jeff Lindsay", "Clyde Phillips", "Michael C. Hall"]))
                visitSection("Information")
                verify(!findChild(world, "wizardingInformationFolio").visible)
                world.universeName = "Dune"
                compare(world.informationTitle, "Arrakis")
                verify(!world.filmCredits)
                verify(!findChild(world, "wizardingInformationSection").ready)
            } finally {
                world.universeName = previousWorld
            }
        }

        function test_literaryProfiles_data() {
            return [
                { tag: "Dexter", universe: "Dexter", wallSize: 12, order: "films" },
                { tag: "Slow Horses", universe: "Slow Horses", wallSize: 6, order: "films" },
                { tag: "Percy Jackson", universe: "Percy Jackson", wallSize: 5, order: "novels" },
                { tag: "Dune", universe: "Dune", wallSize: 5, order: "novels" }, // miniseries moved to the Carousel 2026-12-02
                { tag: "Middle-earth", universe: "Lord of the Rings", wallSize: 13, order: "novels" },
                { tag: "Ice and Fire", universe: "A Song of Ice and Fire", wallSize: 12, order: "films" } // Review log L15
            ]
        }

        function test_literaryProfiles(data) {
            // Every data row selects its own franchise. Avoid remounting Harry Potter
            // between rows: those full 3D library rebuilds dominated baseline time.
            world.universeName = data.universe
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
                // Latest manifesto: real shows on the wall; web companions in a reel.
                compare(world.profile.order.slice(0, 2), ["films", "novels"])
                const original = world.profile.screenGroups[0].items
                compare(original.length, 8)
                compare(new Set(original.map(entry => entry.cover)).size, 8)
                compare(world.screenGroups.map(group => group.title),
                    ["Dexter", "Dexter: New Blood", "Dexter: Resurrection", "Dexter: Original Sin"])
                compare(world.profile.screenGroups[2].items[1].requestedSeason, 2)
                compare(world.seriesReels.length, 1)
                compare(world.seriesReels[0].items.map(item => item.id),
                    ["tt1595870", "tt2820528", "tt35429558", "tt35513085"])
                visitSection("SeriesReels")
                const webReel = findChild(world, "wizardingSeriesReel_web-companions")
                verify(!!webReel)
                films.clear()
                webReel.frameRequested(webReel.stills[0])
                compare(films.signalArguments[0][0].id, "tt1595870")
                compare(world.soundtrackGroups.map(group => group.title),
                    ["Dexter", "Dexter: New Blood", "Dexter: Resurrection"])
                compare(world.soundtrackGroups.map(group => group.items.length), [2, 1, 1])
                visitSection("Films")
                const artwork = findChild(world, "wizardingFilm_tt0773262:1_art")
                verify(artwork !== null)
                tryCompare(artwork, "status", Image.Ready)
                comic.clear()
                world.activate(world.shelves.find(shelf => shelf.key === "comics").items[0])
                compare(comic.signalArguments[0][0].gcdId, 75235)
                compare(comic.signalArguments[0][0].issueIds[0].id, "1124955")
            }
            if (data.universe === "Slow Horses") {
                verify(!world.shelves.some(shelf => shelf.key.startsWith("oxford-")))
                verify(!world.libraryCategories.some(category => category.books.some(book => book.entry.id === "486493512")))
                verify(!world.additionalScores.some(album => album.id === "MPREb_cfCCbsWl0A6"))
                compare(world.informationTitle, "Slough House")
                const index = findChild(world, "wizardingIndexSidebar")
                compare(index.rows.slice(0, 3).map(row => row.key), ["films", "novels", "soundtracks"])
                compare(world.libraryBookCount, 20)
                verify(!world.libraryCategories.some(group => group.title === "Other editions"))
                verifyAdjacentBooks("6443129009", ["6758462894"])
                visitSection("Soundtracks")
                const soundtrack = findChild(world, "wizardingSoundtrackRack")
                compare(soundtrack.entries.map(item => item.browseId),
                    ["MPREb_jPJ7Zg8S6t5", "MPREb_ivNnFCaBotr", "MPREb_Qw0BgKnWBld"])
                verify(soundtrack.entries.every(item => !item.videoId))
                audio.clear()
                soundtrack.itemRequested(soundtrack.entries[0])
                compare(audio.signalArguments[0][0].browseId, "MPREb_jPJ7Zg8S6t5")
                verify(!world.seriesReels.some(reel => reel.items.some(item => item.seriesId === "tt32132630")))
                const earlier = world.narrated.find(entry => entry.workId === "slow-horses")
                compare(earlier.recordingId, "gerard-doyle-2017")
                world.stepNarrator(1)
                const later = world.narrated.find(entry => entry.workId === "slow-horses")
                compare(later.recordingId, "gerard-doyle-2026")
                verify(world.narrated.length > 1)
            }
        }

        function test_manifestoLane5PercyAndDune() {
            const previous = world.universeName
            try {
                world.universeName = "Percy Jackson"
                compare(world.screenGroups.map(g => g.title),
                    ["Percy Jackson films", "Percy Jackson and the Olympians"])
                compare(world.libraryBookCount, 57)
                verify(!world.libraryCategories.some(g => g.title === "Other editions"))
                const adjacent = [["365824737","1291416802"], ["365824737","6471891156"],
                    ["1501451144","1478978155"], ["930952815","6747759037"], ["692992934","6828185529"]]
                for (const pair of adjacent) {
                    const group = world.libraryCategories.find(g => g.books.some(b => b.id === pair[0]))
                    verify(!!group)
                    const ids = group.books.map(b => b.id)
                    verify(ids.indexOf(pair[1]) > ids.indexOf(pair[0]))
                    verify(ids.indexOf(pair[1]) - ids.indexOf(pair[0]) <= 2)
                }
                compare(world.soundtrackGroups.length, 0) // No catalogue album entries yet.
                world.universeName = "Dune"
                // Villeneuve's work and Lynch's film keep the wall; the Sci Fi miniseries ride the Carousel.
                compare(world.screenGroups.map(g => g.title), ["Villeneuve films", "David Lynch film", "Dune: Prophecy"])
                compare(world.seriesSlides.map(s => s.id), ["tt0142032", "tt0287839"])
                compare(world.carouselLabel, "Television Miniseries")
                compare(world.soundtrackGroups.map(g => g.title),
                    ["Dune (Villeneuve)", "Dune (1984)", "Frank Herbert's Dune", "Children of Dune", "Dune: Prophecy", "Additional Scores"])
                compare(world.soundtrackGroups.map(g => g.items.length), [3, 1, 1, 1, 1, 1])
                compare(world.comicWorks.length, 36)
                compare(world.comicChronologyGroups.reduce((n,g) => n + g.items.length, 0), 18)
                compare(world.comicFanGroups.length, 2)
                compare(world.comicFanGroups[0].items.length, 6)
                verify(world.comicFanGroups[0].items.every(x => x.issueIds.length > 1))
                const standalones = world.comicFanGroups.find(g => g.key === "comic-standalones")
                verify(!!standalones)
                compare(standalones.items.length, 12)
                verify(standalones.items.every(x => x.issueIds.length === 1))
                verify(!world.comicPosterRows.some(row => row.key === standalones.key))
                visitSection("Comics")
                const fan = findChild(world,"wizardingComicGroup_comics")
                verify(!!fan)
                compare(findChild(fan,"wizardingComicGroupArt").count, 3)
                fan.triggered()
                compare(world.openShelf.items.length, 6)
                world.closeOverlay()
            } finally { world.universeName = previous }
        }
        function test_duneCategoryPickersAndStandaloneFan() {
            const previousWorld = world.universeName
            const previousWidth = harness.width
            try {
                harness.width = 1920
                world.universeName = "Dune"
                visitSection("Comics")
                const comicPicker = findChild(world, "wizardingComicSeriesTab_Picker")
                visitSection("Soundtracks")
                const scorePicker = findChild(world, "wizardingAlbumSeries_Picker")
                const scoreTab = findChild(world, "wizardingAlbumSeries_1")
                const comicTab = findChild(world, "wizardingComicSeriesTab_2")
                verify(comicPicker && scorePicker && scoreTab && comicTab)
                verify(!scorePicker.visible && !comicPicker.visible)
                compare(scoreTab.y, findChild(world, "wizardingAlbumSeries_0").y)
                compare(comicTab.y, findChild(world, "wizardingComicSeriesTab_0").y)
                scoreTab.triggered()
                comicTab.triggered()
                compare(world.albumGroupIndex, 1)
                compare(world.comicGroupIndex, 2)

                harness.width = 580
                tryVerify(() => scorePicker.visible && comicPicker.visible)
                verify(!scoreTab.visible && !comicTab.visible)
                compare(scorePicker.current.text, world.soundtrackGroups[1].title)
                compare(comicPicker.current.text, world.comicChronologyGroups[2].title)
                const trigger = findChild(scorePicker, "wizardingAlbumSeries_PickerAction")
                world.revealSection(findChild(world, "wizardingSoundtracksSection"), false)
                wait(100)
                trigger.forceActiveFocus()
                tryCompare(trigger, "activeFocus", true)
                keyClick(Qt.Key_Return)
                tryCompare(scorePicker, "open", true)
                const list = findChild(scorePicker, "wizardingAlbumSeries_PickerList")
                tryCompare(list, "activeFocus", true)
                compare(list.currentIndex, 1)
                keyClick(Qt.Key_Down)
                keyClick(Qt.Key_Return)
                tryCompare(world, "albumGroupIndex", 2)
                tryCompare(trigger, "activeFocus", true)

                harness.width = 1920
                tryVerify(() => !scorePicker.visible && !comicPicker.visible)
                compare(world.albumGroupIndex, 2)
                compare(world.comicGroupIndex, 2)

                const group = world.comicFanGroups.find(row => row.key === "comic-standalones")
                visitSection("Comics")
                const fan = findChild(world, "wizardingComicGroup_comic-standalones")
                const preview = findChild(fan, "wizardingComicGroupArt")
                verify(preview.count > 1 && preview.count < group.items.length)
                world.revealSection(fan, false)
                fan.forceActiveFocus()
                tryCompare(fan, "activeFocus", true)
                keyClick(Qt.Key_Return)
                const seeAll = findChild(world, "wizardingSeeAll")
                verify(seeAll && seeAll.visible)
                compare(seeAll.items.map(item => item.id), group.items.map(item => item.id))
                compare(findChild(seeAll, "universeSeeAllPosterWall").count, group.items.length)
                comic.clear()
                for (const [index, item] of seeAll.items.entries()) {
                    seeAll.itemRequested(item)
                    compare(comic.count, index + 1)
                    const route = comic.signalArguments[index][0]
                    compare(route.gcdId, item.gcdId)
                    compare(route.issueIds[0].id, item.id.slice(4))
                }
                world.closeOverlay()
                tryCompare(fan, "activeFocus", true)
            } finally {
                world.closeOverlay()
                world.universeName = previousWorld
                harness.width = previousWidth
                comic.clear()
            }
        }

        function test_manifestoLane5SherlockAndJurassicPark() {
            const previous = world.universeName
            try {
                world.universeName = "Sherlock Holmes"
                compare(world.screenGroups.length, 1)
                compare(world.films.map(x => x.requestedSeason), [1,2,3,4])
                visitSection("SeriesCarousel")
                const carousel = findChild(world, "wizardingSeriesCarousel")
                verify(!!carousel)
                compare(world.seriesSlides.map(x => x.id), ["tt0086661", "tt2191671"])
                films.clear()
                carousel.primaryClicked(0)
                compare(films.signalArguments[0][0].id, "tt0086661")
                verify(world.seriesReels.every(g => g.items.length >= 2))
                visitSection("SeriesReels")
                const reel = findChild(world,"wizardingSeriesReel_ritchie")
                verify(!!reel)
                reel.frameRequested(reel.stills[0])
                compare(films.signalArguments[1][0].id, "tt0988045")
                const screenIds = world.films.concat(world.seriesSlides,
                    world.seriesReels.reduce((all,g) => all.concat(g.items), [])).map(x => x.id)
                compare(new Set(screenIds).size, 34)
                compare(world.rackDramaRecordings.length, 10)
                world.pickAudioGroup(world.dramaAudioIndex)
                visitSection("Audiobooks")
                const rack = findChild(world, "wizardingAudiobookRack")
                compare(rack.entries.length, 10)
                audio.clear()
                rack.itemRequested(rack.entries[0])
                compare(audio.signalArguments[0][0].recordingId, rack.entries[0].recordingId)
                verify(!findChild(world,"wizardingAudioDramasSection").available)
                compare(world.scoreShelves.length, 0)
                verify(world.soundtrackGroups.some(g => g.items.some(x => x.id === "MPREb_yufGDZV4N5O")))
                world.universeName = "Jurassic Park"
                compare(world.seriesReelLabel, "LEGO Series & Documentaries")
                compare(world.seriesReels.length, 1)
                compare(world.seriesReels[0].items.length, 7)
                const index = findChild(world,"wizardingIndexSidebar")
                compare(index.rows.find(row => row.key === "seriesReels").title, world.seriesReelLabel)
            } finally { world.universeName = previous }
        }

        function test_iceAndFireSectionsComicsAndRoutes() {
            world.universeName = "A Song of Ice and Fire"
            try {
                compare(world.heading, "A Song of Ice and Fire")
                // Review log L15, L17-21, L49: TV showcase first, extras in a reel,
                // no separate announcement shelf or residual book buckets.
                const names = ["Films", "Novels", "Comics", "Soundtracks", "Audiobooks", "SeriesReels", "Featured", "Information"]
                const sections = names.map(name => findChild(world, "wizarding" + name + "Section"))
                for (let i = 0; i < sections.length; ++i) {
                    verify(sections[i] !== null && sections[i].visible, names[i])
                    if (i > 0) verify(sections[i - 1].y < sections[i].y, names[i])
                }
                verify(!findChild(world, "wizardingGallerySection").visible)
                verify(!findChild(world, "wizardingBeyondSection").visible)
                compare(world.screenLabel, "TV Shows")
                compare(world.seriesReelLabel, "Specials & Documentaries")
                compare(world.books.map(book => book.id),
                    ["419935229", "1155737033", "1121003099",
                     "419935303", "1155737515", "1453312287",
                     "419935315", "1155737622", "1498368639",
                     "419935414", "1155737938", "6741528784",
                     "424007351", "1155737979"])
                compare(world.libraryBookCount, 29)
                verify(!world.libraryCategories.some(group => group.title === "Other editions"))
                verifyAdjacentBooks("419935229", ["1155737033", "1121003099"])
                verifyAdjacentBooks("419935303", ["1155737515", "1453312287"])
                verifyAdjacentBooks("419935315", ["1155737622", "1498368639"])
                verifyAdjacentBooks("419935414", ["1155737938", "6741528784"])
                verifyAdjacentBooks("424007351", ["1155737979"])
                compare(world.screenGroups.map(group => group.items.length), [8, 3, 1])
                compare(world.screenGroups.map(group => group.items[0].seriesId),
                        ["tt0944947", "tt11198330", "tt27497448"])
                compare(world.albums.length, 12)
                // Review log L18: scores are grouped by the three actual shows.
                compare(world.soundtrackGroups.map(group => group.title),
                        ["Game of Thrones", "House of the Dragon", "A Knight of the Seven Kingdoms"])
                compare(world.soundtrackGroups.map(group => group.items.length), [8, 3, 1])
                compare(world.recordings.map(item => item.recordingId),
                        ["roy-dotrice-2004", "roy-dotrice-2011-2", "roy-dotrice-2011", "roy-dotrice-2011-2"])
                compare(world.narrated.length, 4)
                compare(world.editions.length, 1)
                compare(world.recordings.filter(item => item.partLabel === "Part 2 only").length, 2)
                compare(world.feature.trailer, "xZUavocHU2g")
                compare(world.shelves.find(shelf => shelf.key === "companion-recordings").items.length, 9)
                compare(world.shelves.find(shelf => shelf.key === "screen-companions").items.length, 10)
                // Review log L19-20: keep source record, omit its standalone shelf.
                verify(world.shelves.find(shelf => shelf.key === "upcoming-film").items[0].seriesId === "tt31205904")
                verify(!world.beyondRows.some(row => row.key === "upcoming-film"))
                compare(world.seriesReels.reduce((all, reel) => all.concat(reel.items), []).length, 11)
                const every = world.books.concat(world.films, world.recordings, world.albums, world.comicWorks,
                    world.shelves.reduce((all, shelf) => all.concat(shelf.items), []))
                compare(new Set(every.map(work => work.id)).size, every.length)

                const comicsSection = findChild(world, "wizardingComicsSection")
                world.revealSection(comicsSection)
                visitSection("Comics")
                const flow = findChild(comicsSection, "wizardingChronologicalComics")
                compare(flow.volumes.length, 6)
                comic.clear()
                flow.opened(2)
                compare(comic.count, 1)
                compare(comic.signalArguments[0][0].id, "gcd:1664716")
                compare(comic.signalArguments[0][0].issueIds[0].id, "1664716")
                compare(comic.signalArguments[0][0].catalogueUrl, "https://www.comics.org/issue/1664716/")
                flow.opened(5)
                compare(comic.signalArguments[1][0].catalogueUrl, "https://www.comics.org/series/155323/")

                films.clear()
                world.activate(world.films.find(entry => entry.id === "tt11198330:2"))
                compare(films.signalArguments[0][0].id, "tt11198330")
                compare(films.signalArguments[0][0].requestedSeason, 2)
                trailer.clear()
                visitSection("Featured")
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
                // Review log L17: the six entries now use one chronological Flow.
                visitSection("Comics")
                verify(!findChild(comicsSection, "wizardingComicFan").visible)
                const flow = findChild(comicsSection, "wizardingChronologicalComics")
                verify(flow && flow.visible)
                compare(flow.count, 6)
                verify(flow.width <= comicsSection.width)
                for (let i = 0; i < flow.count; ++i) {
                    flow.selectIndex(i, true)
                    compare(flow.currentIndex, i)
                    // PathView incubates delegates on the event loop after a profile change.
                    tryVerify(() => {
                        const card = findChild(flow, "tankobanVolumeCard_" + (i + 1))
                        if (!card || !card.visible || card.width <= 0) return false
                        const left = card.mapToItem(comicsSection, 0, 0).x
                        const right = card.mapToItem(comicsSection, card.width, 0).x
                        const center = flow.mapToItem(comicsSection, flow.width / 2, 0).x
                        return card.label === String(i + 1)
                            && String(card.cover) === String(flow.volumes[i].cover)
                            && left >= -12 && right <= comicsSection.width + 12
                            && Math.abs((left + right) / 2 - center) <= 1
                    }, 15000, "centered flow card " + i)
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
            world.universeName = "Harry Potter"
            world.showGallery(0)
            compare(world.picture, 0)
            keyClick(Qt.Key_Right)
            compare(world.picture, 1)
            keyClick(Qt.Key_Escape)
            compare(world.picture, -1)
        }

        function test_retractIndexFitsAllEightFilmFrames() {
            world.universeName = "Harry Potter"
            const sidebar = findChild(world, "wizardingIndexSidebar")
            const toggle = findChild(sidebar, "wizardingIndexCollapse")
            verify(toggle.visible)
            compare(toggle.x + toggle.width / 2, sidebar.width)
            verify(!findChild(world, "wizardingIndexToggle").visible)
            visitSection("Films")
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
            world.universeName = "Harry Potter"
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
            visitSection("Films")
            const beasts = findChild(shelf, "wizardingFilmSeries_1")
            verify(beasts !== null)
            mouseClick(beasts, beasts.width / 2, beasts.height / 2)
            const film = findChild(shelf, "wizardingFilm_tt3183660")
            verify(film !== null)
            mouseClick(film, film.width / 2, film.height / 2)
            compare(films.signalArguments[0][0].id, "tt3183660")

            shelf = findChild(world, "wizardingAudiobooksSection")
            world.revealSection(shelf)
            visitSection("Audiobooks")
            const editionTab = findChild(shelf, "wizardingAudioTab_1")
            verify(editionTab !== null)
            const picker = findChild(shelf, "wizardingAudioPicker")
            if (picker.visible)
                picker.choose(1)
            else
                editionTab.triggered()
            compare(world.narration.suffix, "stephen-fry-2015")
            compare(world.narrated.length, 7)
            const recording = findChild(shelf, "wizardingWork_audiosilo:harry-potter-and-the-philosophers-stone:stephen-fry-2015")
            verify(recording !== null)
            tryCompare(shelf, "presented", true, 15000)
            mouseClick(recording, recording.width / 2, recording.height / 2)
            compare(audio.signalArguments[0][0].workId, "harry-potter-and-the-philosophers-stone")
            compare(audio.signalArguments[0][0].recordingId, "stephen-fry-2015")

            // The desktop library displays Film Vault books directly, not behind See all.
            const vaultBook = findChild(world, "wizardingWork_1596867447")
            verify(vaultBook !== null)
            findChild(world, "universeLibrary").focusBook(vaultBook.index)
            tryCompare(findChild(vaultBook, "wizardingWork_1596867447_art"), "status", Image.Ready)
            mouseClick(vaultBook, vaultBook.width / 2, vaultBook.height / 2)
            compare(books.signalArguments[1][0].id, "1596867447")
            compare(findChild(world, "wizardingRow_filmVault"), null)

            visitSection("SeriesReels")
            const extras = findChild(world, "wizardingSeriesReel_specials")
            extras.frameRequested(extras.stills.find(item => item.id === "tt1781796"))
            compare(films.signalArguments[1][0].id, "tt1781796")
            compare(films.signalArguments[1][0].type, "movie")

            visitSection("Soundtracks")
            const records = findChild(world, "wizardingSoundtracksSection")
            const album = findChild(records, "wizardingWork_MPREb_IiJAQ82NVju")
            verify(album !== null)
            tryCompare(records, "presented", true, 15000)
            mouseClick(album, album.width / 2, album.height / 2)
            compare(audio.signalArguments[1][0].browseId, "MPREb_IiJAQ82NVju")
        }
    }
}
