import QtQuick
import QtTest
import "../../qml" as UI

TestCase {
    name: "PosterAtmosphere"
    when: windowShown
    Window {
        id: shell
        width: 640; height: 400
        visible: true
        function seedPoster(cover) { ambient.seed(cover) }
        function followPoster(cover) { ambient.follow(cover) }
        UI.PosterAtmosphere { id: ambient; anchors.fill: parent }
        UI.CoverFan { id: fan; anchors.centerIn: parent; width: 600 }
    }
    function test_first_cover_without_downloads() {
        const first = Qt.resolvedUrl("../../assets/wallpaper/colosseum-folds-thumb.jpg")
        const second = Qt.resolvedUrl("../../assets/wallpaper/colosseum-silk-thumb.jpg")
        ambient.allowed = false
        ambient.seed(second)
        compare(ambient.requested, "")
        ambient.allowed = true
        fan.books = [{cover:first, c1:"#532f49", c2:"#1d121b"}]
        tryCompare(ambient, "front", 0)
        compare(ambient.requested, String(first))
        ambient.follow(second)
        ambient.seed(first)
        tryCompare(ambient, "front", 1)
        compare(ambient.requested, String(second))
    }
}
