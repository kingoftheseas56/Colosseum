import QtQuick
import QtTest
import "../../qml" as UI

Item {
    id: scene
    width: 1280
    height: 720

    Component {
        id: worldComponent
        UI.WizardingWorldPage {
            anchors.fill: parent
            universeName: "The Witcher"
        }
    }

    TestCase {
        name: "UniverseCoverRackLoading"
        when: windowShown

        function test_audiobookCueWaitsForVisibleArtworkAndOnlyShowsOnce() {
            const world = createTemporaryObject(worldComponent, scene)
            const section = findChild(world, "wizardingAudiobooksSection")
            const scroll = findChild(world, "wizardingScroll")
            const cue = findChild(section, "wizardingAudiobooksSectionLoading")
            // Mount before scrolling to the rack, as prefetch would. Hold one
            // configured cover at Image.Null until the delayed cue is visible.
            section.mountedVisit = section.parent.visit
            tryCompare(section, "ready", true, 15000)
            const rack = findChild(section, "wizardingAudiobookRack")
            const firstWork = findChild(rack, "wizardingWork_" + rack.entries[0].id)
            const firstCover = findChild(firstWork, firstWork.objectName + "_art")
            const laterWork = findChild(rack, "wizardingWork_" + rack.entries[rack.columns].id)
            const laterCover = findChild(laterWork, laterWork.objectName + "_art")
            verify(!section.rackInView)
            firstCover.source = ""
            laterCover.source = ""

            world.revealSection(section, false)
            verify(section.rackInView)
            compare(rack.opacity, 0)
            compare(rack.enabled, false)
            compare(cue.visible, false, "A short wait should not flash a cue")
            tryCompare(cue, "visible", true, 3000)
            verify(!firstWork.artworkSettled)

            firstCover.source = Qt.resolvedUrl("missing-universe-audiobook-cover.webp")
            tryCompare(firstCover, "status", Image.Error)
            tryCompare(section, "presented", true, 10000)
            compare(cue.visible, false)
            compare(rack.opacity, 1)
            compare(rack.enabled, true)

            scroll.contentY = rack.mapToItem(scroll.contentItem, 0, 0).y
                + rack.rowTop(1) - world.sectionOffset
            verify(!rack.presentationRowReady)
            wait(350)
            compare(cue.visible, false)
            compare(rack.enabled, true)
        }

        function test_soundtrackRackCanPresentImmediatelyAndStaysVisible() {
            const world = createTemporaryObject(worldComponent, scene)
            const section = findChild(world, "wizardingSoundtracksSection")
            const cue = findChild(section, "wizardingSoundtracksSectionLoading")
            section.mountedVisit = section.parent.visit
            tryCompare(section, "ready", true, 15000)
            const rack = findChild(section, "wizardingSoundtrackRack")
            // Source-less entries are settled immediately and render their titles.
            rack.entries = [{ id: "soundtrack-without-cover", title: "Unillustrated score" }]
            compare(cue.visible, false)
            world.revealSection(section, false)
            tryCompare(section, "presented", true)
            compare(cue.visible, false)
            compare(rack.opacity, 1)
        }
    }
}
