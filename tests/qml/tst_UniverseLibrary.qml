import QtQuick
import QtTest
import "../../qml" as UI
import "UniverseLibraryFixture.js" as Fixture

Item {
    width: 1280; height: 720
    UI.UniverseLibrary {
        id: library
        width: 1050
        height: implicitHeight
        innerWidthOverride: 103
        categories: Fixture.categories(Fixture.percy)
        reducedMotion: true
    }
    UI.WizardingBookcase {
        id: fallbackShelf
        width: 420
        books: []
        desktopCase: ""
        compactCase: ""
    }
    SignalSpy { id: route; target: library; signalName: "bookRequested" }
    TestCase {
        name: "UniverseLibrary"
        when: windowShown
        function init() {
            library.standaloneOffset = 0
            library.focusedBookIndex = 0
            route.clear()
            tryCompare(library, "presentationReady", true, 10000)
        }
        function test_largerCoversOnBothShelfStyles() {
            const previousOverride = library.innerWidthOverride
            try {
                library.innerWidthOverride = 0
                fuzzyCompare(library.scalePx * library.bookH * 0.675, 146, 0.01)
                compare(library.bookCount, 57)
                verify(library.plan.flatBooks.every(book => book.w * library.scalePx < library.width))
                fuzzyCompare(fallbackShelf.bookWidth, fallbackShelf.cell * 0.95, 0.01)
                verify(fallbackShelf.bookWidth < fallbackShelf.cell)
            } finally {
                library.innerWidthOverride = previousOverride
            }
        }
        function test_countsAndBookTargets() {
            compare(library.bandCount, 11)
            compare(library.bookCount, 57)
            compare(library.compartmentCount, 12)
            let i = 0
            for (const category of library.categories) {
                const label = findChild(library, "universeLibraryLabel_" + i++)
                verify(label)
                compare(label.labelText, category.title)
                for (const book of category.books) verify(findChild(library, "wizardingWork_" + book.id))
            }
            const hit = findChild(library, "wizardingWork_book1")
            compare(hit.coverReady, false)
            tryVerify(() => hit.width > 0 && hit.height > 0)
            verify(hit.width > 90 && hit.width < 145)
            for (let n = 0; n < library.compartmentCount; ++n) {
                const l = findChild(library, "universeLibraryLabel_" + n)
                const actual = l.children.find(child => child.height > 0 && child.width > 0)
                if (!l.visible || !actual) continue
                for (const book of library.plan.flatBooks) {
                    const b = findChild(library, "wizardingWork_" + book.id)
                    if (!b.visible) continue
                    verify(l.x + actual.x + actual.width <= b.x || b.x + b.width <= l.x + actual.x
                           || l.y + actual.y + actual.height <= b.y || b.y + b.height <= l.y + actual.y,
                           l.labelText + " overlaps " + book.id)
                }
            }
            mouseClick(hit, hit.width / 2, hit.height / 2)
            compare(route.count, 1)
            compare(route.signalArguments[0][0].id, "book1")
        }
        function test_lightBudgetAndBottomBand() {
            for (let i = 0; i < library.bandCount; ++i) {
                const band = library.layout[i]
                library.standaloneOffset = (library.topY + 13 - (band.floorY + band.bandH)) * library.scalePx
                verify(library.visibleLampCount <= 13)
                verify(library.lamps.some(slot => slot.band === i), "dark band: " + i)
            }
        }
        // Scrolling must only move labels. A size change rebuilds a label's parchment and text,
        // which made scrolling run at about one frame per second (2026-12-01).
        function test_scrollingKeepsLabelSizesAndTheLampPoolFixed() {
            library.standaloneOffset = 0
            const label = findChild(library, "universeLibraryLabel_0")
            tryVerify(() => label.width > 0 && label.height > 0)
            const w = label.width, h = label.height
            let changes = 0
            const onW = () => ++changes
            label.widthChanged.connect(onW); label.heightChanged.connect(onW)
            for (let y = 0; y <= 600; y += 7) {
                library.standaloneOffset = y
                compare(library.lamps.length <= library.lampPool, true)
            }
            label.widthChanged.disconnect(onW); label.heightChanged.disconnect(onW)
            compare(changes, 0, "label size changed while scrolling")
            compare(label.width, w); compare(label.height, h)
            library.standaloneOffset = 0
        }
        function test_leavingShelfKeepsRenderTargetAndCameraFixed() {
            const scene = findChild(library, "universeLibraryScene")
            const expected = Math.min(library.height, 720)
            library.standaloneOffset = library.height - expected
            const cameraY = scene.camera.y
            for (const remaining of [120, 60, 1, 0]) {
                library.standaloneOffset = library.height - remaining
                compare(scene.height, expected)
                compare(scene.y + scene.height, library.height)
                compare(scene.camera.y, cameraY)
                compare(scene.visible, remaining > 0)
            }
        }
        function test_keyboard() {
            library.forceActiveFocus()
            library.focusBook(0)
            keyClick(Qt.Key_Right)
            compare(library.focusedBookIndex, 1)
            keyClick(Qt.Key_Down)
            verify(library.focusedBookIndex > 4)
            const selected = library.plan.flatBooks[library.focusedBookIndex].id
            keyClick(Qt.Key_Return)
            compare(route.count, 1)
            compare(route.signalArguments[0][0].id, selected)
        }
    }
}
