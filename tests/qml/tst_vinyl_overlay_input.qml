import QtQuick
import QtTest
import "../../qml" as App
import "../../qml/vinyl" as Vinyl

TestCase {
    name: "VinylOverlayInput"
    when: windowShown

    Component {
        id: fixture
        Window {
            id: host
            width: 412
            height: 600
            visible: true
            property bool narrowPortrait: true
            property string page: "album"
            property int presses: 0
            property int clicks: 0
            property int wheels: 0
            property int searches: 0
            property alias paused: playback.paused
            property alias bar: playerBar

            Vinyl.VinylPageData {
                id: playback
                frozen: true
                function artwork(file) { return "" }
            }
            Rectangle {
                id: trackList
                anchors.fill: parent
                color: "#202020"
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.AllButtons
                    onPressed: host.presses++
                    onClicked: host.clicks++
                    onWheel: wheel => { host.wheels++; wheel.accepted = true }
                }
            }
            Vinyl.VinylPlayerBar {
                id: playerBar
                x: 20
                y: 280
                width: host.width - 2 * x
                page: host.page
                portraitLayout: host.narrowPortrait && !slim
                backdrop: trackList
                pageData: playback
            }
            App.Taskbar {
                z: 100
                pickerScene: trackList
                searchAvailable: true
                onSearchClicked: host.searches++
            }
        }
    }

    function openOverlay(properties) {
        const host = createTemporaryObject(fixture, null, properties || {});
        verify(host);
        host.requestActivate();
        verify(waitForRendering(host.contentItem));
        return host;
    }

    function touchTap(item, x, y) {
        const sequence = touchEvent(item);
        sequence.press(0, item, x, y).commit();
        sequence.release(0, item, x, y).commit();
    }

    function test_playerBar_data() {
        return [{ tag: "portrait-mini", width: 412, narrowPortrait: true, page: "album" },
                { tag: "portrait-full", width: 412, narrowPortrait: true, page: "song" },
                { tag: "desktop-full", width: 980, narrowPortrait: false, page: "song" }];
    }

    function test_playerBar(data) {
        const host = openOverlay({ width: data.width, narrowPortrait: data.narrowPortrait, page: data.page });
        const bar = host.bar;
        // Confirm the track row receives genuine input just outside the card.
        mouseClick(bar, -4, bar.height / 2);
        compare(host.clicks, 1);
        compare(host.presses, 1);
        mouseWheel(bar, -4, bar.height / 2, 0, -120);
        compare(host.wheels, 1);

        mouseClick(bar, bar.width / 2, bar.height - 4);
        compare(host.clicks, 1, "Click in an empty part of the card must not select a track");
        mouseClick(bar, 2, bar.height / 2, Qt.RightButton);
        mouseDrag(bar, 2, bar.height - 22, 35, -35);
        touchTap(bar, 2, bar.height / 2);
        mouseWheel(bar, 2, bar.height / 2, 0, -120);
        compare(host.presses, 1, "Card margins also block secondary presses, drags and touch");
        compare(host.clicks, 1);
        compare(host.wheels, 1);

        const play = findChild(bar, "vinylBarPlay");
        verify(play.visible && play.enabled);
        const paused = host.paused;
        mouseClick(play);
        compare(host.paused, !paused);
        touchTap(play, play.width / 2, play.height / 2);
        compare(host.paused, paused);
        compare(host.presses, 1, "Playback controls must not press the track row either");
    }

    function test_portraitDock() {
        const host = openOverlay();
        const dock = findChild(host, "taskbarDock");
        const collections = findChild(dock, "taskbarCollections");
        verify(collections.visible);
        verify(dock.parent.closedWidth > 0);
        tryCompare(dock, "width", dock.parent.closedWidth);
        mouseClick(dock, dock.width / 2, 3);
        compare(host.clicks, 0, "The empty top margin of the dock must not select a track");
        touchTap(dock, dock.width / 2, 3);
        mouseWheel(dock, dock.width / 2, 3, 0, -120);
        compare(host.presses, 0);
        compare(host.wheels, 0);
        mouseClick(collections);
        compare(host.presses, 0, "A dock button must not press the track row behind it");
    }
}
