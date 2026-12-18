import QtQuick
import QtTest
import Reader4 1.0

Item {
    width: 940
    height: 610
    Component { id: reader; NativeReader { anchors.fill: parent } }
    TestCase {
        name: "NativeEpub"
        when: windowShown
        function test_themeAndResume() {
            const path = Qt.resolvedUrl("../../../tests/lanista-seeds/biblio-long-epub-v1/books/long-book.epub").toString()
            let view = createTemporaryObject(reader, parent, {bookPath:path})
            verify(view.openBook())
            let state
            view.updated.connect(function(data) { state = data })
            view.step(1)
            verify(view.pageIndex > 0 || view.chapterIndex > 0)
            const anchor = view.anchor
            for (const theme of [2,4,3,2]) {
                const oldPaper = view.paper
                view.change({theme:theme})
                compare(view.paper, oldPaper)
                tryCompare(view, "currentTheme", theme)
                compare(view.paper, Qt.color(view.themes[theme][1]))
                compare(view.anchor, anchor)
            }
            verify(!!state)
            const restored = createTemporaryObject(reader, parent, {bookPath:path, initialState:state})
            verify(restored.openBook())
            compare(restored.currentTheme, 2)
            compare(restored.chapterIndex, view.chapterIndex)
            compare(restored.pageIndex, view.pageIndex)
            compare(restored.anchor, anchor)
        }
    }
}
