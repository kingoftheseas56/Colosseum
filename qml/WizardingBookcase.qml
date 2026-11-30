pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: root

    required property var books
    required property url desktopCase
    required property url compactCase
    property bool reducedMotion: false
    property bool preserveCovers: false
    property bool fillWall: false
    property int columns: 4
    property url singleTierCase: ""
    readonly property int shelfRows: fillWall && singleTierCase.toString() && books.length <= columns ? 1 : 2
    readonly property bool extendCase: fillWall && width > 788
    readonly property url caseArt: shelfRows === 1 ? singleTierCase : (compact ? compactCase : desktopCase)
    signal bookRequested(var book)

    readonly property bool compact: width < 500
    readonly property real cheek: Math.min(35, Math.max(14, width * 0.0455))
    readonly property real board: Math.min(21, Math.max(10, width * 0.0275))
    readonly property real topInset: Math.min(34, Math.max(17, width * 0.043))
    readonly property real rowGap: Math.min(27, Math.max(14, width * 0.035))
    readonly property real seat: Math.min(5, Math.max(2, width * 0.007))
    readonly property real plinth: Math.min(36, Math.max(15, width * 0.0465))
    readonly property real cell: (width - 2 * cheek) / columns
    readonly property real bookWidth: fillWall ? Math.min(158, cell * 0.88) : cell * 0.88
    readonly property real bookHeight: bookWidth / 0.81
    readonly property real shelfPitch: bookHeight + seat + board + rowGap
    height: topInset + shelfRows * (bookHeight + seat + board) + (shelfRows - 1) * rowGap + plinth

    Image {
        anchors.fill: parent
        visible: !root.extendCase
        source: root.extendCase ? "" : root.caseArt
        mipmap: true
    }

    // Keep the bookcase sides at their original proportions; extend only the wood between them.
    BorderImage {
        anchors.fill: parent
        visible: root.extendCase
        source: root.extendCase ? root.caseArt : ""
        border.left: 42
        border.right: 42
    }

    Repeater {
        model: root.books
        delegate: WizardingArtwork {
            id: book
            required property int index
            required property var modelData
            objectName: "wizardingWork_" + book.modelData.id
            width: root.bookWidth
            height: root.bookHeight
            readonly property int row: Math.floor(index / root.columns)
            readonly property int rowCount: Math.min(root.columns, root.books.length - row * root.columns)
            x: root.cheek + (index % root.columns + (root.columns - rowCount) / 2)
                * root.cell + (root.cell - width) / 2
            y: root.topInset + row * root.shelfPitch
            title: book.modelData.title
            artwork: book.modelData.shelfCover || book.modelData.cover
            treatment: "book"
            fitArtwork: root.preserveCovers
            pageDepth: Math.min(14, Math.max(6, (root.fillWall ? Math.min(root.width, 788) : root.width) * 0.013))
            restingAngle: [-5, -5.3, -4.7, -5, -4.5, -5.1, -4.8][index % 7]
            bindingColor: ["#80343d", "#a3602e", "#43407d", "#24464f", "#485f52", "#272b66", "#292d3f"][index % 7]
            reducedMotion: root.reducedMotion
            onTriggered: root.bookRequested(book.modelData)
        }
    }
}
