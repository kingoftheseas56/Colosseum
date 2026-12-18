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

    SignalSpy { id: back; target: world; signalName: "backRequested" }

    TestCase {
        id: testCase
        property int lateMaskShows: 0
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
        function test_booksWaitForVisibleArtAndKeepWarmRevisits() {
            world.universeName = "Avatar: The Last Airbender"
            const books = findChild(world, "wizardingNovelsSection")
            const scroll = findChild(world, "wizardingScroll")
            const placeholder = findChild(books, "wizardingBooksLoading")
            const progress = findChild(placeholder, "universeWidgetLoadingBar")
            verify(!books.ready)
            world.revealSection(books, false)
            verify(placeholder.visible && progress.visible && progress.indeterminate)
            tryCompare(books, "ready", true, 15000)
            const library = findChild(books, "universeLibrary")
            const wood = findChild(library, "universeLibraryWoodDiffuse")
            tryVerify(() => library.visibleHeight > 0)
            const book = library.plan.flatBooks.find(entry =>
                findChild(library, "wizardingWork_" + entry.id)?.inViewport && entry.src)
            verify(book)
            const artwork = findChild(library, "wizardingWork_" + book.id + "_art")
            const coverSource = artwork.source
            const woodSource = wood.source
            artwork.source = ""
            library.setCoverFile(book.src, "")
            wood.source = ""
            library.visitKey = "held opening"
            tryCompare(library, "artworkPending", true)
            verify(placeholder.visible && progress.visible)

            const before = books.mapToItem(world, 0, 0).y
            wood.source = woodSource
            tryCompare(wood, "status", Image.Ready)
            verify(placeholder.visible, "The ready wood alone must not reveal the library")
            artwork.source = coverSource
            tryCompare(library, "presentationReady", true, 10000)
            verify(!placeholder.visible)
            fuzzyCompare(books.mapToItem(world, 0, 0).y, before, 2)

            const television = findChild(world, "wizardingTelevisionSection")
            world.revealSection(television, false)
            verify(!placeholder.visible)
            world.revealSection(books, false)
            verify(!placeholder.visible)
            compare(progress.visible, false)

            // Error is terminal for a cover. A stalled cover gets the same dark
            // binding after the deadline, and cannot pop in above the warm shelf.
            artwork.source = Qt.resolvedUrl("missing-universe-cover.jpg")
            library.setCoverFile(book.src, "")
            tryCompare(artwork, "status", Image.Error)
            tryCompare(library, "presentationReady", true, 10000)
            artwork.source = ""
            library.visitKey = "stalled opening"
            tryVerify(() => placeholder.visible)
            const viewBeforeWheel = scroll.contentY
            mouseWheel(scroll, scroll.width - 30, scroll.height / 2, 0, -120)
            mouseWheel(scroll, scroll.width - 30, scroll.height / 2, 0, -120)
            tryVerify(() => scroll.contentY > viewBeforeWheel)
            back.clear()
            const backButton = findChild(world, "wizardingBack")
            mouseClick(backButton, backButton.width / 2, backButton.height / 2)
            compare(back.count, 1)
            world.revealSection(books, false)
            tryCompare(library, "presentationReady", true, 10000)
            verify(library.fallbackCovers[String(book.src)])
            artwork.source = coverSource
            tryCompare(artwork, "status", Image.Ready)
            verify(!placeholder.visible)
            verify(library.fallbackCovers[String(book.src)])
        }

        function test_duneLaterRowsKeepTheShelfAndItsInput() {
            world.universeName = "Dune"
            const section = findChild(world, "wizardingNovelsSection")
            const scroll = findChild(world, "wizardingScroll")
            world.revealSection(section, false)
            tryCompare(section, "ready", true, 15000)
            const library = findChild(section, "universeLibrary")
            const mask = findChild(section, "wizardingBooksLoading")
            tryCompare(library, "presentationReady", true, 15000)
            verify(library.height > scroll.height * 3)
            compare(mask.visible, false)

            const later = library.plan.flatBooks.find(book =>
                book.src && book.band >= library.bandCount - 2)
            verify(later)
            const artwork = findChild(library, "wizardingWork_" + later.id + "_art")
            const returnY = scroll.contentY
            const targetY = library.startInContent
                + (library.topY + 13 - later.floorY - library.bookH) * library.scalePx - scroll.height / 3
            const original = Qt.resolvedUrl(later.src)
            artwork.source = ""
            library.setCoverFile(later.src, "")
            const watchMask = () => { if (mask.visible) testCase.lateMaskShows++ }
            testCase.lateMaskShows = 0
            mask.visibleChanged.connect(watchMask)
            try {
                scroll.contentY = targetY
                tryVerify(() => library.pendingCovers.includes(String(later.src)))
                const initialY = scroll.contentY
                mouseWheel(scroll, scroll.width - 34, scroll.height / 2, 0, -120)
                mouseWheel(scroll, scroll.width - 34, scroll.height / 2, 0, 120)
                library.forceActiveFocus()
                library.focusBook(later.index)
                tryCompare(library, "activeFocus", true)
                compare(library.focusedBookIndex, later.index)
                compare(library.presentationReady, true)
                const anchor = scroll.contentY
                artwork.source = original
                tryCompare(artwork, "status", Image.Ready)
                fuzzyCompare(scroll.contentY, anchor, 2)
                verify(Math.abs(initialY - returnY) > scroll.height)
                scroll.contentY = returnY
                compare(testCase.lateMaskShows, 0)
                compare(mask.visible, false)
            } finally {
                mask.visibleChanged.disconnect(watchMask)
            }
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

        // Phones draw the lighter bookcase, but it must hold every book the desktop library does.
        function test_phone_inventory_data() { return test_inventory_data() }
        function test_phone_inventory(data) {
            world.desktopLibrary = false
            world.universeName = data.name
            const ids = expected(data.name)
            tryCompare(world, "libraryBookCount", ids.size)
            const phoneIds = world.phoneLibraryGroups.reduce((all, group) =>
                all.concat(group.items.map(item => item.id)), [])
            compare(new Set(phoneIds).size, ids.size)
            for (const id of phoneIds) verify(ids.has(id), "Unexpected or incorrect identity " + id)
            for (const shelf of world.beyondRows.concat(world.behindRows, world.continuationRows))
                verify(shelf.items.every(item => item.medium !== "book"))
            compare(findChild(world, "wizardingNovelsSection").available, ids.size > 0)
            tryVerify(() => !findChild(world, "universeLibrary"))
        }
        function cleanup() { world.desktopLibrary = true }
    }
}
