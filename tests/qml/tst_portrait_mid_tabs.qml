import QtQuick
import QtQuick.Window
import QtTest
import "../../qml" as App

TestCase {
    id: suite
    name: "PortraitMidTabs"

    Component {
        id: portraitWindow
        Window {
            id: host
            height: 800
            visible: true
            property bool androidHost: true
            property bool narrowPortrait: true
            property alias universes: universes
            property alias biblio: biblio
            property alias theatre: theatre
            property alias vinyl: vinyl

            Column {
                id: page
                // Exercise the trays at the width left by the portrait world gutters.
                x: 14
                width: host.width - 2 * x

                App.WorldTabBar {
                    id: universes
                    objectName: "homeUniversesTabs"
                    tabPrefix: "homeUniversesTab"
                    portraitLabels: true
                    backdrop: null
                    height: implicitHeight
                    tabModel: [{ key: "universes", label: "Universes" },
                               { key: "tributes", label: "Tributes" }]
                    currentTab: "universes"
                }
                App.WorldTabBar {
                    id: biblio
                    tabPrefix: "biblioTab"
                    backdrop: null
                    height: implicitHeight
                    tabModel: [{ key: "books", label: "Books" },
                               { key: "series", label: "Series" },
                               { key: "explore", label: "Explore" },
                               { key: "discover", label: "Discover" },
                               { key: "library", label: "Library" }]
                    currentTab: "discover"
                }
                App.TheatreTabBar {
                    id: theatre
                    backdrop: null
                    height: implicitHeight
                }
                App.WorldTabBar {
                    id: vinyl
                    tabPrefix: "vinylTab"
                    backdrop: null
                    height: implicitHeight
                    tabModel: [{ key: "home", label: "Home" },
                               { key: "discover", label: "Discover" },
                               { key: "songs", label: "Songs" },
                               { key: "albums", label: "Albums" },
                               { key: "artists", label: "Artists" },
                               { key: "library", label: "Library" }]
                    currentTab: "home"
                }
            }
        }
    }

    function test_tiles_fit_data() {
        return [{ tag: "360", width: 360 }, { tag: "412", width: 412 }]
    }

    function verifyTiles(bar, tray, pills, trayRadius, faceRadius) {
        verify(bar.narrowPortrait)
        compare(pills.length, bar.tabModel.length)
        verify(tray && tray.height >= 48)
        compare(tray.radius, trayRadius)
        compare(tray.width, Math.min(bar.width, pills.length * 66 + 2 * bar.pillInset))
        fuzzyCompare(tray.x + tray.width / 2, bar.width / 2, 0.5)
        verify(pills[0] && waitForPolish(pills[0].parent))
        for (const [i, pill] of pills.entries()) {
            verify(pill)
            compare(pill.shellStyle, false, pill.label)
            verify(Math.abs(pill.width - pills[0].width) <= 1, pill.label + " tile width")
            compare(pill.y, pills[0].y, pill.label + " stays on the same row")
            compare(pill.faceRadius, faceRadius)
            compare(pill.faceHeight, tray.height - 2 * bar.pillInset)
            verify(pill.x + pill.width <= tray.width - 2 * bar.pillInset + 0.01, pill.label + " fits")
            const label = findChild(pill, "navigationPillLabel")
            const icon = findChild(pill, "navigationPillIcon")
            verify(label && !label.visible)
            compare(label.text, "")
            verify(icon)
            tryCompare(icon, "status", Image.Ready)
            compare(icon.width, 22)
            verify(icon.source.toString().endsWith("/tabs/" + bar.tabModel[i].key + ".svg"))
            const hit = pill.children.find(child => child.accessibleName === pill.label)
            verify(hit && hit.width >= 48 && hit.height >= 48, pill.label + " hit area")
        }
    }

    function test_tiles_fit(data) {
        const host = createTemporaryObject(portraitWindow, suite, { width: data.width })
        verify(host)
        tryCompare(host.contentItem, "width", data.width)

        const home = host.universes
        const homeTray = findChild(home, "worldTabGlass")
        verify(homeTray && homeTray.width < home.width)
        for (const tab of home.tabModel) {
            const pill = findChild(home, "homeUniversesTab_" + tab.key)
            const label = findChild(pill, "navigationPillLabel")
            verify(label && label.visible && label.text === tab.label)
            tryCompare(findChild(pill, "navigationPillIcon"), "status", Image.Ready)
        }

        const biblio = host.biblio
        const biblioTray = findChild(biblio, "worldTabGlass")
        const biblioPills = biblio.tabModel.map(tab => findChild(biblio, "biblioTab_" + tab.key))
        verifyTiles(biblio, biblioTray, biblioPills, 18, 14)
        biblio.compact = true
        verifyTiles(biblio, biblioTray, biblioPills, 15, 11)

        const theatre = host.theatre
        // Theatre's named targets proxy clicks; follow them to check the actual rendered tiles.
        const targets = theatre.tabModel.map(tab => findChild(theatre, "theatreTab_" + tab.key))
        const pills = targets.map(target => target.pill)
        const tray = theatre.children.find(child => child.radius !== undefined && child.track !== undefined)
        verifyTiles(theatre, tray, pills, 18, 14)
        const vinyl = host.vinyl
        const vinylTray = findChild(vinyl, "worldTabGlass")
        verifyTiles(vinyl, vinylTray, vinyl.tabModel.map(tab => findChild(vinyl, "vinylTab_" + tab.key)), 18, 14)
    }

    function test_desktop_labels_fit() {
        const host = createTemporaryObject(portraitWindow, suite, {width: 1280, narrowPortrait: false, androidHost: false})
        verify(host)
        tryCompare(host.contentItem, "width", 1280)
        for (const bar of [host.universes, host.biblio, host.theatre, host.vinyl]) {
            for (const entry of bar.tabModel) {
                const target = findChild(bar, bar.tabPrefix + "_" + entry.key)
                const pill = target.pill || target
                const label = findChild(pill, "navigationPillLabel")
                const icon = findChild(pill, "navigationPillIcon")
                compare(label.text, entry.label)
                verify(label.visible && !label.truncated,
                       `${entry.label}: window=${host.width}, contentItem=${host.contentItem.width}, `
                       + `pill=${pill.width}/${pill.implicitWidth}, label=${label.width}/${label.implicitWidth}, `
                       + `visible=${label.visible}, truncated=${label.truncated}`)
                tryCompare(icon, "status", Image.Ready)
                compare(icon.width, 18)
                compare(icon.parent.ink, label.color)
                compare(label.color, Qt.color(pill.active ? "#17120a" : "#f7f7f5"))
                verify(pill.width >= pill.implicitWidth, entry.label)
            }
        }
    }

    function test_desktop_tray_grows_for_longer_label() {
        const host = createTemporaryObject(portraitWindow, suite, {width: 1280, narrowPortrait: false, androidHost: false})
        verify(host)
        tryCompare(host.contentItem, "width", 1280)
        const tabs = host.universes
        const tray = findChild(tabs, "worldTabGlass")
        const initialWidth = tray.width
        tabs.tabModel = [{key: "universes", label: "Universes and their related works"},
                         {key: "tributes", label: "Tributes"}]
        tryVerify(() => tray.width > initialWidth)
        const pill = findChild(tabs, "homeUniversesTab_universes")
        const label = findChild(pill, "navigationPillLabel")
        compare(label.font.pixelSize, 14)
        verify(label.visible && !label.truncated)
        verify(pill.width >= pill.implicitWidth)
    }
}
