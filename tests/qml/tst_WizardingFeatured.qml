import QtQuick
import QtTest
import "../../qml" as House

Item {
    width: 1000
    height: 650
    House.WizardingFeatured {
        id: featured
        width: parent.width
        viewportWidth: parent.width
        textFamily: "Sans Serif"
        title: "Legacy trailer"
        artwork: ""
    }
    SignalSpy { id: legacy; target: featured; signalName: "trailerRequested" }
    SignalSpy { id: selected; target: featured; signalName: "featuredTrailerRequested" }
    TestCase {
        name: "WizardingFeatured"
        when: windowShown
        function init() {
            featured.trailers = []
            featured.playbackAvailable = true
            legacy.clear()
            selected.clear()
        }
        function test_legacySingleBanner() {
            compare(featured.height, featured.bannerHeight)
            compare(featured.currentTitle, "Legacy trailer")
            verify(!findChild(featured, "wizardingFeaturedTab_0"))
            findChild(featured, "wizardingLatestTeaser").triggered()
            compare(legacy.count, 1)
            compare(selected.count, 0)
        }
        function test_optInSeveralTrailers() {
            featured.trailers = [
                { title: "Fixture one", videoId: "fixture-1", cover: "", credit: "Studio 1" },
                { title: "Fixture two", videoId: "fixture-2", cover: "", credit: "Studio 2" }
            ]
            const action = findChild(featured, "wizardingLatestTeaser")
            const second = findChild(featured, "wizardingFeaturedTab_1")
            tryVerify(() => !!second && second.visible)
            verify(featured.height > featured.bannerHeight)
            compare(featured.currentTitle, "Fixture one")
            action.triggered()
            second.triggered()
            compare(featured.currentTitle, "Fixture two")
            compare(featured.currentCredit, "Studio 2")
            action.triggered()
            compare(selected.count, 2)
            compare(selected.signalArguments[0][0].videoId, "fixture-1")
            compare(selected.signalArguments[1][0].videoId, "fixture-2")
            compare(legacy.count, 0)
            featured.trailers = [featured.trailers[0]]
            compare(featured.trailerIndex, 0)
            compare(featured.height, featured.bannerHeight)
        }
    }
}
