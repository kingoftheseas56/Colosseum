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

            Column {
                id: page
                // Exercise the trays at the width left by the portrait world gutters.
                x: 14
                width: host.width - 2 * x

                App.WorldTabBar {
                    id: universes
                    objectName: "homeUniversesTabs"
                    tabPrefix: "homeUniversesTab"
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
                    tabModel: [{ key: "discover", label: "Discover" },
                               { key: "explore", label: "Explore" },
                               { key: "audiobooks", label: "Audiobooks" },
                               { key: "library", label: "Library" }]
                    currentTab: "discover"
                }
                App.TheatreTabBar {
                    id: theatre
                    backdrop: null
                    height: implicitHeight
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
        verify(pills[0] && waitForPolish(pills[0].parent))
        for (const pill of pills) {
            verify(pill)
            compare(pill.shellStyle, false, pill.label)
            verify(Math.abs(pill.width - pills[0].width) <= 1, pill.label + " tile width")
            compare(pill.y, pills[0].y, pill.label + " stays on the same row")
            compare(pill.faceRadius, faceRadius)
            compare(pill.faceHeight, tray.height - 2 * bar.pillInset)
            const paddedWidth = pill.labelWidth + pill.horizontalPadding
            verify(pill.labelWidth > 0 && paddedWidth <= pill.width,
                   pill.label + ": needs " + paddedWidth + " px with padding, has " + pill.width + " px")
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
        compare(homeTray.width, 320)
        fuzzyCompare(homeTray.x + homeTray.width / 2, home.width / 2, 0.5)
        verifyTiles(home, homeTray, home.tabModel.map(tab => findChild(home, "homeUniversesTab_" + tab.key)), 18, 14)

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
        for (const target of targets) {
            const hit = target.children[0]
            verify(hit && hit.width >= 48 && hit.height >= 48, target.objectName + " proxy hit area")
        }
    }
}
