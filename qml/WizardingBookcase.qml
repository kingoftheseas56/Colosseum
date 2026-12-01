pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: root

    required property var books
    required property url desktopCase
    required property url compactCase
    property bool reducedMotion: false
    property bool useWorkAuthor: false
    property bool preserveCovers: false
    // books per shelf: the page widens the case to its content area and fits more books
    // rather than bigger ones (Hemanth 2026-11-30: "shouldn't the shelf spread from edge to edge")
    property int columns: 4
    // A large library is one case. Its rows carry the editorial divisions instead
    // of making each series a separate section of the page.
    property var groups: []
    property string textFamily: ""
    readonly property bool grouped: groups.length > 0
    readonly property int groupLabelSpace: compact ? 30 : 40
    readonly property var groupedRows: {
        const rows = []
        let offset = 0
        for (const group of groups) {
            for (let start = 0; start < group.items.length; start += columns) {
                const title = start === 0 ? group.title : ""
                const items = group.items.slice(start, start + columns)
                const extent = shelfPitch + (title ? groupLabelSpace : 0)
                rows.push({ title, items, offset, extent })
                offset += extent
            }
        }
        return rows
    }
    readonly property var slots: {
        if (!grouped) return books.map((entry, index) => ({
            entry, index: index >= topCount ? index - topCount : index,
            count: index >= topCount ? books.length - topCount : topCount,
            y: topInset + (index >= topCount ? shelfPitch : 0)
        }))
        return groupedRows.reduce((all, row) => all.concat(row.items.map((entry, index) => ({
            entry, index, count: row.items.length,
            y: row.offset + topInset + (row.title ? groupLabelSpace : 0)
        }))), [])
    }
    // a short series (half a shelf or less) sits in the single-tier case instead
    property url singleTierCase: ""
    readonly property int shelfRows: singleTierCase.toString() && !compact
        && books.length <= Math.floor(columns / 2) ? 1 : 2
    signal bookRequested(var book)

    readonly property bool compact: width < 500
    readonly property real cheek: Math.min(35, Math.max(14, width * 0.0455))
    readonly property real board: Math.min(21, Math.max(10, width * 0.0275))
    readonly property real topInset: Math.min(34, Math.max(17, width * 0.043))
    readonly property real rowGap: Math.min(27, Math.max(14, width * 0.035))
    readonly property real seat: Math.min(5, Math.max(2, width * 0.007))
    readonly property real plinth: Math.min(36, Math.max(15, width * 0.0465))
    readonly property real cell: (width - 2 * cheek) / columns
    // books split across both shelves (top gets the odd one), so a short series never leaves
    // the lower shelf bare on a wide case
    readonly property int topCount: shelfRows === 1 ? books.length : Math.min(columns, Math.ceil(books.length / 2))
    readonly property real bookWidth: Math.min(174, cell * 0.95)
    readonly property real bookHeight: bookWidth / 0.81
    readonly property real shelfPitch: bookHeight + seat + board + rowGap
    height: grouped ? groupedRows.reduce((sum, row) => sum + row.extent, 0) + Math.max(0, plinth - rowGap)
                    : topInset + shelfRows * (bookHeight + seat + board) + (shelfRows - 1) * rowGap + plinth

    // the case's side cheeks keep their width; only the back panel and shelves stretch
    BorderImage {
        visible: !root.grouped
        anchors.fill: parent
        source: root.shelfRows === 1 ? root.singleTierCase : root.compact ? root.compactCase : root.desktopCase
        border.left: root.compact ? 17 : 36
        border.right: root.compact ? 17 : 36
        smooth: true
    }

    Repeater {
        model: root.groupedRows
        delegate: Item {
            id: bay
            required property var modelData
            required property int index
            y: modelData.offset
            width: root.width
            height: index === root.groupedRows.length - 1 ? root.height - y : modelData.extent
            clip: true

            BorderImage {
                width: parent.width
                height: root.topInset + root.bookHeight + root.seat + root.board + root.plinth
                    + (bay.modelData.title ? root.groupLabelSpace : 0)
                source: root.singleTierCase
                border.left: root.compact ? 17 : 36
                border.right: root.compact ? 17 : 36
                smooth: true
            }
            Text {
                visible: text.length > 0
                x: root.cheek + 8
                y: root.topInset * 0.68
                width: parent.width - 2 * x
                text: bay.modelData.title
                elide: Text.ElideRight
                font.family: root.textFamily
                font.pixelSize: root.compact ? 15 : 21
                font.weight: Font.DemiBold
                color: "#f5e7cc"
                Accessible.role: Accessible.Heading
                Accessible.name: text
            }
        }
    }

    Repeater {
        model: root.slots
        delegate: WizardingArtwork {
            id: book
            required property int index
            required property var modelData
            readonly property var entry: book.modelData.entry
            objectName: "wizardingWork_" + book.entry.id
            width: root.bookWidth
            height: root.bookHeight
            x: root.cheek + (book.modelData.index + (root.columns - book.modelData.count) / 2)
                * root.cell + (root.cell - width) / 2
            y: book.modelData.y
            title: book.entry.title
            artwork: book.entry.shelfCover || book.entry.cover
            treatment: "book"
            bookAuthor: root.useWorkAuthor ? (book.entry.author || "") : "J.K. Rowling"
            fitArtwork: root.preserveCovers
            pageDepth: Math.min(14, Math.max(6, root.width * 0.013))
            restingAngle: [-5, -5.3, -4.7, -5, -4.5, -5.1, -4.8][index % 7]
            bindingColor: ["#80343d", "#a3602e", "#43407d", "#24464f", "#485f52", "#272b66", "#292d3f"][index % 7]
            reducedMotion: root.reducedMotion
            onTriggered: root.bookRequested(book.entry)

            Loader {
                active: book.entry.upcoming === true
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 4
                sourceComponent: Rectangle {
                    implicitWidth: statusText.implicitWidth + 10
                    implicitHeight: statusText.implicitHeight + 6
                    color: "#e81a1514"
                    radius: 3
                    Text {
                        id: statusText
                        anchors.centerIn: parent
                        text: qsTr("Upcoming")
                        color: "#ede2d3"
                        font.pixelSize: 11
                    }
                }
            }
        }
    }
}
