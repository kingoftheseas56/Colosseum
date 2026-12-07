import QtQuick
import QtTest
import "../../../qml" as App

TestCase {
    id: test
    name: "VaultFolderImport"
    width: 800
    height: 620
    visible: true
    when: windowShown
    property string opened: ""

    QtObject {
        id: library
        signal changed()
        property bool scanning: true
        property string scanningRoot: "d:/batman"
        property string scanPhase: "processing"
        property int scanDone: 37
    }
    QtObject {
        id: adapter
        property var library: library
        property var roots: [{path: "d:/batman", fileCount: 88}]
        property var titles: []
        function call(method, args, fallback) {
            if (method === "folderImportTitles") return titles
            if (method === "folderImportLocalFiles")
                return [{path: "d:/batman/Commentary.avi", name: "Commentary.avi"}]
            return fallback
        }
    }
    App.VaultFolderImport {
        id: receipt
        anchors.fill: parent
        adapter: adapter
        folder: "d:/batman"
        displayPath: "D:/Batman"
        onTitleRequested: title => test.opened = title.title
    }
    function test_readyShowUnlocksWhileOtherFilesAreStillIndexing() {
        const key = "d:/batman"
        const show = {key: key, title: "Batman", kind: "video", show: true, count: 86,
                      linked: 74, local: 12, waitingForCatalogue: false, theatreReady: true}
        const film = {key: key + "/Movies/Film.avi", title: "Film", kind: "video", count: 1,
                      linked: 0, local: 1, waitingForCatalogue: false, theatreReady: true}
        adapter.titles = [Object.assign({}, show, {waitingForCatalogue: true, theatreReady: false}), film]
        receipt.titleScans = ({[film.key]: {done: 1, total: 2}, [key]: {done: 37, total: 86}})
        library.changed()
        tryCompare(receipt, "cataloguePending", true)
        const open = () => findChild(receipt, "vaultOpenImportedTitle_0")
        tryVerify(() => !!open() && !open().visible)
        adapter.titles = [show, film]
        receipt.titleScans = ({[film.key]: {done: 1, total: 2}})
        library.changed()
        tryVerify(() => !!open() && open().visible)
        compare(receipt.heading, "Indexing")
        compare(findChild(receipt, "vaultImportTitleStatus_0").text, "74 episodes linked · 12 files kept local")
        verify(!findChild(receipt, "vaultOpenImportedTitle_1").visible)
        mouseClick(open())
        compare(test.opened, "Batman")
        mouseClick(findChild(receipt, "vaultReviewImportLocal_0"))
        compare(receipt.heading, "Files kept local")
        compare(receipt.localFiles[0].path, "d:/batman/Commentary.avi")
        verify(receipt.handleBack())
        compare(receipt.heading, "Indexing")
    }
}
