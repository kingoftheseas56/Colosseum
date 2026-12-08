import QtQuick 2.15
import QtQuick.Window 2.15
import QtTest 1.3
import "../../qml" as Colosseum

TestCase {
    name: "HistoryHighlightsStatsPage"
    when: windowShown

    FontLoader { id: displayFont; source: "../../assets/fonts/Fraunces-Regular.ttf" }
    FontLoader { id: uiFont; source: "../../assets/fonts/selawik/Selawik-Regular.ttf" }

    Window {
        id: testWindow
        width: 1280
        height: 720
        visible: true
        readonly property bool narrowPortrait: width < 600 && height > width
        readonly property bool androidHost: narrowPortrait
    }

    Component { id: pageComponent; Colosseum.HistoryHighlightsStatsPage {} }
    Component {
        id: activityComponent
        QtObject {
            property int revision: 1
            function earliestActivityMonth() { return "2026-08" }
            function projectMonth(monthKey) {
                if (monthKey === "2026-08") {
                    return { month: monthKey, watchSeconds: 3600, listenSeconds: 0,
                        pagesRead: 20, completedCount: 1, activeDays: 2,
                        highlights: [{ role: "theatre", title: "Dune", watchSeconds: 3600 }],
                        recentActivity: [{ localDate: "2026-08-12", lastAtMs: 12,
                            sessionId: "s1", world: "theatre", kind: "movie",
                            titleKey: "theatre:dune", itemKey: "dune", title: "Dune",
                            watchSeconds: 3600, completed: true }] }
                }
                return { month: monthKey, watchSeconds: 0, listenSeconds: 0,
                    pagesRead: 0, completedCount: 0, activeDays: 0,
                    highlights: [], recentActivity: [] }
            }
        }
    }
    Component {
        id: nativeSequenceActivityComponent
        QtObject {
            property int revision: 1
            function earliestActivityMonth() { return "2026-08" }
            function sequence(value) { return ({ "0": value, length: 1 }) }
            function projectMonth(monthKey) {
                if (monthKey === "2026-08") {
                    return { month: monthKey, watchSeconds: 3600, listenSeconds: 0,
                        pagesRead: 20, completedCount: 1, activeDays: 2,
                        highlights: sequence({ role: "theatre", title: "Dune",
                            watchSeconds: 3600 }),
                        recentActivity: sequence({ localDate: "2026-08-12", lastAtMs: 12,
                            sessionId: "s1", world: "theatre", kind: "movie",
                            titleKey: "theatre:dune", itemKey: "dune", title: "Dune",
                            watchSeconds: 3600, completed: true }) }
                }
                return { month: monthKey, watchSeconds: 0, listenSeconds: 0,
                    pagesRead: 0, completedCount: 0, activeDays: 0,
                    highlights: ({ length: 0 }), recentActivity: ({ length: 0 }) }
            }
        }
    }
    property var page: null

    function findChild(root, objectName) {
        if (!root)
            return null
        if (root.objectName === objectName)
            return root
        var kids = root.children || []
        for (var i = 0; i < kids.length; ++i) {
            var found = findChild(kids[i], objectName)
            if (found)
                return found
        }
        return null
    }

    function init() {
        testWindow.width = 1280
        testWindow.height = 720
        page = pageComponent.createObject(testWindow, {
            "width": testWindow.width,
            "height": testWindow.height,
            "activityStore": null,
            "historyStore": null,
            "trackerModel": null
        })
        verify(page !== null)
        wait(50)
    }

    function cleanup() {
        if (page)
            page.destroy()
        page = null
    }

    function test_three_sections_switch_without_fixture_data() {
        var history = findChild(page, "historySectionTab")
        var highlights = findChild(page, "highlightsSectionTab")
        var stats = findChild(page, "statsSectionTab")
        verify(history !== null)
        verify(highlights !== null)
        verify(stats !== null)
        compare(page.activeSection, "history")

        mouseClick(highlights)
        compare(page.activeSection, "highlights")
        mouseClick(stats)
        compare(page.activeSection, "stats")
        mouseClick(history)
        compare(page.activeSection, "history")
    }

    function test_empty_profile_is_honest() {
        compare(page.projections.length, 0)
        compare(page.historyModel.length, 0)
        compare(page.highlightModel.length, 0)
        compare(page.statsModel.rows.length, 0)
        compare(page.statsModel.summary[0].value, "0m")
    }

    function test_existing_activity_store_populates_history_highlights_and_stats() {
        var activity = activityComponent.createObject(page)
        page.activityStore = activity
        page.selectedMonthKey = "2026-08"
        wait(0)
        compare(page.earliestMonthKey, "2026-08")
        verify(page.projections.length >= 2)
        compare(page.historyModel.length, 1)
        compare(page.highlightModel.length, 1)
        compare(page.statsModel.summary[0].value, "1h 0m")
        compare(page.statsModel.summary[1].value, "20")
    }

    function test_native_sequence_rows_populate_all_sections() {
        var activity = nativeSequenceActivityComponent.createObject(page)
        page.activityStore = activity
        page.selectedMonthKey = "2026-08"
        wait(0)
        compare(page.historyModel.length, 1)
        compare(page.highlightModel.length, 1)
        compare(page.statsModel.rows.length, 1)
    }

    function test_portrait_descriptions_and_month_selector_data() {
        return [
            { tag: "390", width: 390, height: 844 },
            { tag: "413", width: 413, height: 924 }
        ]
    }

    function verifyReadingWidth(copy) {
        const right = copy.mapToItem(page, copy.width, 0).x
        verify(right <= page.width - page.pageInset + 1)
        verify(copy.contentWidth <= copy.width + 1 && !copy.truncated)
    }

    function test_portrait_descriptions_and_month_selector(data) {
        tryCompare(displayFont, "status", FontLoader.Ready)
        tryCompare(uiFont, "status", FontLoader.Ready)
        testWindow.width = data.width
        testWindow.height = data.height
        page.width = data.width
        page.height = data.height
        testWindow.requestActivate()
        page.activityStore = activityComponent.createObject(page)
        const description = findChild(page, "historyStatsPageDescription")
        tryVerify(() => description.lineCount > 1)
        verifyReadingWidth(description)
        const historyDescription = findChild(page, "historySectionDescription")
        verifyReadingWidth(historyDescription)
        const highlightsTab = findChild(page, "highlightsSectionTab")
        verify(highlightsTab.mapToItem(page, 0, 0).y >= description.mapToItem(page, 0, description.height).y)
        mouseClick(highlightsTab)
        tryCompare(page, "activeSection", "highlights")

        const copy = findChild(page, "highlightsSectionDescription")
        const picker = findChild(page, "highlightsMonthFilter")
        const summary = findChild(page, "highlightsMonthSummary")
        tryVerify(() => copy.lineCount > 1)
        verifyReadingWidth(copy)
        tryVerify(() => picker.mapToItem(page, 0, 0).y > copy.mapToItem(page, 0, copy.height).y)
        tryVerify(() => summary.mapToItem(page, 0, 0).y > picker.mapToItem(page, 0, picker.height).y)
        compare(picker.mapToItem(page, 0, 0).x, copy.mapToItem(page, 0, 0).x)
        verify(summary.height < 390)
        mouseClick(picker)
        tryCompare(picker.popup, "visible", true)
        keyClick(Qt.Key_Down)
        keyClick(Qt.Key_Return)
        tryCompare(page, "selectedMonthKey", picker.model[1].value)

        mouseClick(findChild(page, "statsSectionTab"))
        tryCompare(page, "activeSection", "stats")
        verifyReadingWidth(findChild(page, "statsSectionDescription"))
    }

    function test_desktop_month_selector_stays_beside_title() {
        page.activeSection = "highlights"
        const copy = findChild(page, "highlightsSectionDescription")
        const picker = findChild(page, "highlightsMonthFilter")
        tryVerify(() => picker.mapToItem(page, 0, 0).x > copy.mapToItem(page, 0, 0).x)
        verify(picker.mapToItem(page, 0, 0).y < copy.mapToItem(page, 0, copy.height).y)
        compare(copy.lineCount, 1)
        compare(picker.width, 178)
    }
}
