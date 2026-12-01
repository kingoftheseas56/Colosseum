import QtQuick
import QtTest
import "../../qml/UniverseLibraryCoverAspects.js" as Covers
TestCase {
    name: "UniverseLibraryAssets"
    FontLoader { id: face; source: "../../assets/fonts/domitian/Domitian-Bold.otf" }
    Image { id: art; cache: false; asynchronous: false }
    function test_bundledAssets() {
        tryCompare(face, "status", FontLoader.Ready)
        for (const name of ["walnut_diff.jpg", "walnut_rough.jpg", "walnut_nor_gl.jpg"]) {
            art.source = "../../assets/universes/library/" + name
            tryCompare(art, "status", Image.Ready)
            compare(art.sourceSize.width, 1024, name)
            compare(art.sourceSize.height, 1024, name)
        }
    }
    function test_bundledCoverGeometry() {
        // These are genuine non-portrait covers or box-set art after the
        // white Apple preview field was removed. Retain their actual shape.
        const genuineWide = new Set([
            "saga/f232383d8e94acbda5ce.jpg", "saga/d0ee64c7658e78cc4ab8.jpg",
            "saga/ade72b3c36ead2edc3a3.jpg", "saga/394afd0827cb36fc07a9.jpg",
            "saga/a00c007cbed0e37a467a.jpg", "saga/2a83c742cadf842bbc7a.jpg",
            "wizarding-world/book-6547868343.jpg"
        ])
        const errors = []
        for (const name of Object.keys(Covers.aspects)) {
            art.source = "../../assets/universes/" + name
            if (art.status !== Image.Ready || art.sourceSize.height <= 0) {
                errors.push(name + " cannot be loaded")
                continue
            }
            const measured = art.sourceSize.width / art.sourceSize.height
            if ((measured >= .85 && !genuineWide.has(name)) || Math.abs(measured - Covers.aspects[name]) > .0001)
                errors.push(name + " " + art.sourceSize.width + "x" + art.sourceSize.height)
        }
        compare(errors.join("; "), "")
    }
}
