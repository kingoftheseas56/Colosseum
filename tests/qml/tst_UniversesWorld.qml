import QtQuick
import QtTest
import "../../qml" as App

// The Universes world keeps its Tribute carousel and opens standard pages from the Hall.
Item {
    id: host
    width: 1280; height: 720
    App.UniversesWorld {
        id: world
        anchors.fill: parent
        installed: [
            { extensionId: "com.colosseum.universe.onepiece", name: "One Piece", banner: "", logo: "" },
            { extensionId: "com.colosseum.universe.cosmere", name: "Cosmere", banner: "", logo: "" },
            { extensionId: "com.colosseum.universe.dcau", name: "DC Animated Universe", banner: "", logo: "" },
            { extensionId: "com.colosseum.universe.starwars", name: "Star Wars", banner: "", logo: "" } ]
    }
    SignalSpy { id: opened; target: world; signalName: "universeRequested" }
    SignalSpy { id: tribute; target: world; signalName: "tributeRequested" }

    TestCase {
        name: "UniversesWorld"
        when: windowShown
        function init() {
            host.width = 1280
            findChild(world, "universesSearch").clear(); opened.clear(); tribute.clear()
            findChild(world, "universesLedger").currentIndex = 0
            world.forceActiveFocus()
            world.pageFlickable.contentY = 0
            mouseMove(host, 4, 4)
            wait(20) // Finish WorldPage's deferred initial focus before exercising arrows.
        }

        function test_listIsStandardPagesOnly() {
            compare(world.shown.length, 20)
            verify(!world.shown.some(function(e) { return e.name === "Cosmere" }), "Cosmere is a Tribute only")
            verify(!world.shown.some(function(e) { return e.name === "Marvel Cinematic Universe" }),
                   "Marvel is a Tribute only (Hemanth 2026-12-01)")
            compare(world.tributes.length, 4)
        }
        function revealRow(row, gap = 86) {
            const flick = world.pageFlickable
            const top = row.mapToItem(flick.contentItem, 0, 0).y
            flick.contentY = Math.max(0, Math.min(flick.contentHeight - flick.height, top - gap))
            tryVerify(() => !world.walking)
        }
        function test_hoverKeepsTilesFixedAndClickOpensUniverse() {
            const ledger = findChild(world, "universesLedger")
            const first = ledger.children[0], next = ledger.children[1]
            const heading = findChild(world, "universesHeadingLabel")
            compare(first.entry.name, "Attack on Titan")
            compare(first.height, 64)
            verifyLedgerGeometry(ledger, first, next, 24)
            compare(heading.text, "Hall of Universes")

            revealRow(first)
            const title = findChild(first, "universeLedgerName")
            const art = findChild(first, "universeLedgerArt")
            compare(title.text, first.entry.name)
            compare(title.rotation, 0)
            const printed = findChild(first, "attackOnTitanHallArt")
            verify(printed !== null)
            printed.artworkUrls = ({})
            const artUrl = first.entry.banner.indexOf("://") >= 0 ? first.entry.banner
                : String(Qt.resolvedUrl("../../qml/" + first.entry.banner))
            tryVerify(() => String(art.source) === artUrl)
            const nextTop = next.y
            mouseMove(first, first.width / 2, 32)
            tryCompare(first, "highlighted", true)
            compare(first.height, 64)
            compare(next.y, nextTop)
            compare(opened.count, 0)
            mouseClick(first, first.width - 12, 32)
            compare(opened.count, 1)
            compare(opened.signalArguments[0][0].name, first.entry.name)
        }
        function verifyLedgerGeometry(ledger, first, next, inset) {
            const surface = findChild(world, "universesLedgerSurface")
            compare(ledger.parent, surface)
            compare(ledger.x, inset)
            compare(ledger.y, inset)
            compare(surface.width - ledger.x - ledger.width, inset)
            compare(surface.height - ledger.y - ledger.height, inset)
            compare(next.y - first.y - first.height, 24)
            compare(first.width, ledger.width)
            compare(first.height, 64)
            compare(next.height, 64)
        }
        function test_compactHallTapAndFlick() {
            host.width = 420
            const ledger = findChild(world, "universesLedger")
            const row = ledger.children[1]
            verify(waitForRendering(world))
            verifyLedgerGeometry(ledger, ledger.children[0], row, 16)
            revealRow(row, 208)
            const flick = world.pageFlickable
            const pos = row.mapToItem(flick, row.width * 0.5, row.height * 0.5)
            const before = flick.contentY
            const swipe = touchEvent(flick)
            swipe.press(0, flick, pos.x, pos.y).commit()
            wait(16)
            swipe.move(0, flick, pos.x, pos.y - 28).commit()
            wait(16)
            swipe.move(0, flick, pos.x, pos.y - 105).commit()
            wait(16)
            swipe.release(0, flick, pos.x, pos.y - 145).commit()
            tryVerify(() => flick.contentY > before + 20)
            compare(opened.count, 0)
            flick.cancelFlick()
            revealRow(row)
            const touch = touchEvent(row)
            touch.press(0, row, row.width * 0.5, 32).commit()
            touch.release(0, row, row.width * 0.5, 32).commit()
            tryCompare(opened, "count", 1)
            compare(opened.signalArguments[0][0].name, "Avatar: The Last Airbender")
            compare(opened.signalArguments[0][0].page, "wizarding")
        }
        function test_spineArtworkResizesWithinTheTile_data() {
            return [
                { tag: "Attack on Titan", name: "Attack on Titan", artName: "attackOnTitanHallArt", count: 5, page: "animeUniverse" },
                { tag: "Avatar", name: "Avatar: The Last Airbender", artName: "avatarHallArt", count: 5, page: "wizarding" },
                { tag: "Dexter", name: "Dexter", artName: "dexterHallArt", fullSpan: true, count: 6, page: "wizarding" },
                { tag: "DCAU", name: "DC Animated Universe", artName: "dcauHallArt", fullSpan: true, count: 6, page: "wizarding" },
                { tag: "Studio Ghibli", name: "Studio Ghibli", artName: "studioGhibliHallArt", fullSpan: true, count: 7, page: "wizarding" },
                { tag: "The Witcher", name: "The Witcher", artName: "witcherHallArt", count: 4, page: "wizarding" },
                { tag: "Wizarding World", name: "Harry Potter", artName: "wizardingWorldHallArt", fullSpan: true, count: 5, page: "saga" },
                { tag: "Dune", name: "Dune", artName: "duneHallArt", fullSpan: true, count: 8, page: "wizarding" },
                { tag: "Dragon Ball", name: "Dragon Ball", artName: "dragonBallHallArt", fullSpan: true, count: 7, page: "animeUniverse" },
                { tag: "Jurassic Park", name: "Jurassic Park", artName: "jurassicParkHallArt", count: 3, page: "wizarding" },
                { tag: "Westeros", name: "A Song of Ice and Fire", artName: "westerosHallArt", count: 5, page: "wizarding" },
                { tag: "Middle-earth", name: "Lord of the Rings", artName: "middleEarthHallArt", count: 3, page: "wizarding" },
                { tag: "One Piece", name: "One Piece", artName: "onePieceHallArt", count: 7, page: "animeUniverse" },
                { tag: "Naruto", name: "Naruto", artName: "narutoHallArt", count: 7, page: "animeUniverse" },
                { tag: "Percy Jackson", name: "Percy Jackson", artName: "percyJacksonHallArt", count: 6, page: "wizarding" },
                { tag: "James Bond", name: "James Bond", artName: "jamesBondHallArt", fullSpan: true, count: 5, page: "wizarding" },
                { tag: "Star Wars", name: "Star Wars", artName: "starWarsHallArt", fullSpan: true, count: 6, page: "wizarding" },
                { tag: "Star Trek", name: "Star Trek", artName: "starTrekHallArt", fullSpan: true, count: 5, page: "wizarding" },
                { tag: "Slough House", name: "Slow Horses", artName: "sloughHouseHallArt", count: 4, page: "wizarding" },
                { tag: "Sherlock Holmes", name: "Sherlock Holmes", artName: "sherlockHolmesHallArt", count: 4, page: "wizarding" }
            ]
        }
        function test_spineArtworkResizesWithinTheTile(data) {
            const search = findChild(world, "universesSearch")
            search.text = data.name
            compare(world.shown.length, 1)
            search.text = data.tag
            compare(world.shown.length, 1)
            compare(world.shown[0].name, data.name)

            const row = findChild(world, "universesLedger").children[0]
            revealRow(row)
            tryVerify(() => findChild(row, data.artName) !== null)
            const art = findChild(row, data.artName)
            const title = findChild(row, "universeLedgerName")
            verify(!art.compact)
            const field = data.fullSpan ? findChild(art, "hallSpineField") : null
            if (data.fullSpan) {
                verify(field !== null)
                compare(field.width, row.width - 2)
                compare(field.height, row.height - 2)
                compare(field.fillMode, Image.Stretch)
            }
            const urls = Object.values(art.artworkUrls)
            compare(urls.length, data.count)
            verify(urls.every(url => /^file:\/\/.*\/assets\/universes\/hall\//.test(url)),
                   "Hall artwork must come from the installed files")
            tryCompare(row, "spineArtReady", true)
            art.artworkUrls = ({})
            tryVerify(() => !row.spineArtReady && title.visible)
            compare(row.Accessible.name, data.name)

            host.width = 420
            tryCompare(art, "compact", true)
            if (data.fullSpan)
                compare(field.width, row.width - 2)
            compare(row.height, 64)
            mouseClick(row, row.width / 2, row.height / 2)
            compare(opened.count, 1)
            compare(opened.signalArguments[0][0].name, data.name)
            compare(opened.signalArguments[0][0].page, data.page)
        }
        function test_searchFiltersAndOpensMatchingUniverse() {
            const search = findChild(world, "universesSearch")
            search.forceActiveFocus()
            search.text = "  sTaR  "
            compare(world.shown.map(entry => entry.name).join("|"), "Star Trek|Star Wars")
            search.text = "holmes"
            keyClick(Qt.Key_Return)
            compare(opened.count, 1)
            compare(opened.signalArguments[0][0].name, "Sherlock Holmes")
            compare(opened.signalArguments[0][0].page, "wizarding")
            search.text = "no such franchise"
            compare(world.shown.length, 0)
            keyClick(Qt.Key_Return)
            compare(opened.count, 1)
            search.clear()
            compare(world.shown.length, 20)
        }
        function test_bannerOpensItsStandardPage() {
            const ledger = findChild(world, "universesLedger")
            ledger.forceActiveFocus()
            keyClick(Qt.Key_Down)
            tryCompare(ledger, "currentIndex", 1)
            verify(ledger.children[1].keyboardSelected)
            compare(ledger.children[1].height, 64)
            // Enter straight after the arrow, with no pause: a fast hand must not lose it
            keyClick(Qt.Key_Return)
            tryCompare(opened, "count", 1)
            compare(opened.signalArguments[0][0].name, "Avatar: The Last Airbender")
            compare(opened.signalArguments[0][0].page, "wizarding")
        }
        function test_carouselButtonsRouteTributeAndUniverse() {
            const carousel = findChild(world, "universesTributeCarousel")
            compare(carousel.primaryLabel, "Enter tribute")
            compare(carousel.secondaryLabel, "Browse universe")
            carousel.primaryClicked(1)
            compare(tribute.count, 1)
            compare(tribute.signalArguments[0][0].name, "Cosmere")
            // One Piece has a standard page: the roster entry, with its page
            carousel.secondaryClicked(0)
            compare(opened.signalArguments[0][0].name, "One Piece")
            compare(opened.signalArguments[0][0].page, "animeUniverse")
            // Cosmere has none: its slide offers the Tribute alone
            compare(carousel.slides[1].secondaryLabel, "")
            verify(carousel.slides[0].secondaryLabel === undefined)

            const installed = world.installed
            try {
                const marvel = { extensionId: "com.colosseum.universe.marvel", name: "Marvel Cinematic Universe" }
                world.installed = installed.concat(marvel)
                const index = world.tributes.findIndex(entry => entry.extensionId === marvel.extensionId)
                verify(index >= 0)
                compare(carousel.slides[index].secondaryLabel, "")
                verify(!world.shown.some(entry => entry.name === marvel.name))
                carousel.primaryClicked(index)
                compare(tribute.signalArguments[1][0].extensionId, marvel.extensionId)
            } finally {
                world.installed = installed
            }
        }
        function test_nativeBannerDoesNotWarmRemoteShelves() {
            const ledger = findChild(world, "universesLedger")
            const warmer = findChild(world, "universesWarmer")
            world.warming = ""
            ledger.forceActiveFocus()
            keyClick(Qt.Key_Down)
            tryVerify(() => world.pointedAt?.name === "Avatar: The Last Airbender")
            // Avatar bundles its artwork, so it does not warm the old remote shelves.
            wait(400)
            compare(warmer.count, 0)

        }
        function test_weeklyShonenJumpIsHiddenFromDiscovery() {
            const installed = world.installed
            world.installed = installed.concat([{ extensionId: "test.jump", name: "Weekly Shōnen Jump" }])
            try {
                const search = findChild(world, "universesSearch")
                verify(!world.roster.some(e => e.name === "Weekly Shonen Jump" || e.extensionId === "test.jump"))
                verify(!world.tributes.some(e => e.extensionId === "test.jump"))
                search.text = "shonen jump"
                compare(world.shown.length, 0)
                search.text = "shōnen jump"
                compare(world.shown.length, 0)
                search.text = ""
                verify(world.shown.some(e => e.name === "Studio Ghibli"))
                verify(world.shown.some(e => e.name === "The Witcher"))
            } finally {
                world.installed = installed
            }
        }
        function test_arrowsWalkFromTheCarouselIntoTheListAndBack() {
            // found in the running app 2026-10-05: with Tributes installed the list starts
            // below the fold and the arrows never reached it
            const ledger = findChild(world, "universesLedger")
            ledger.currentIndex = 0
            findChild(world, "universesTributeCarouselView").forceActiveFocus()
            keyClick(Qt.Key_Down)
            compare(world.automationFocusedObject, "universesSearch")
            keyClick(Qt.Key_Down)
            verify(ledger.activeFocus, "Down from the filter strip enters the list")
            compare(ledger.currentIndex, 0)
            keyClick(Qt.Key_Down)
            compare(ledger.currentIndex, 1)
            keyClick(Qt.Key_Up); keyClick(Qt.Key_Up)
            compare(world.automationFocusedObject, "universesSearch")
            keyClick(Qt.Key_Up)
            const carouselView = findChild(world, "universesTributeCarouselView")
            const firstSlide = findChild(carouselView, "featuredSlide_0")
            verify(firstSlide && firstSlide.activeFocus, "Up from the filter restores focus to a real Tribute slide")
            ledger.currentIndex = 0
        }
        function test_tributeOrderIsFixed() {
            const handed = world.installed
            world.installed = handed.slice().reverse()
            compare(world.tributes.map(function(t) { return t.name }).join("|"),
                    "One Piece|Cosmere|DC Animated Universe|Star Wars")
            world.installed = handed
        }
    }
}
