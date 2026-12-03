// Bookshelf — the Tankoban HOME mode-intro widget: one glass "bar" split into halves — a MANGA fan
// (left) and a COMICS fan (right), sitting back to back under the centered "Tankoban" title. Each fan
// is the "comic-strip / shelf" form: a spread hand of that medium's real covers. The corner labels
// ("Manga" left, "Comics" right) name each half. Covers are remote (AniList manga / iTunes comics) —
// async + disk-cached via the native launcher, exactly like PortraitTile.
//
// Glass = the panel chrome (doctrine: chrome is glass); the covers are SOLID content fanned on it.

pragma ComponentBehavior: Bound

import QtQuick
import "CatalogueVisualMetrics.js" as Metrics

Glass {
    id: shelf

    property var mangaBooks: []
    property var comicsBooks: []
    property string heading: "Tankoban"
    // gallery geometry — read from the frozen tokens so the fan reads as one family with the
    // shelves below it (PortraitTile / ContinueTile world variant). 148x222 portrait.
    property bool compactPresentation: false
    property bool reducedMotion: false
    property int coverW: compactPresentation ? Math.round(Math.min(width * 0.19, compactLayout ? 84 : 126))
                                            : Metrics.gallery.posterWidth
    property int coverH: Math.round((compactPresentation ? coverW : Metrics.gallery.posterWidth)
                                   * Metrics.gallery.posterRatio)
    readonly property real _coverRadius: Metrics.gallery.posterRadius
    readonly property bool compactLayout: width < 600
    readonly property real fanOffset: width * (compactPresentation ? 0.25 : compactLayout ? 0 : 0.21)

    signal clicked()                                  // title → open the world
    signal bookClicked(string medium, int index)      // a single cover → open that title

    radius: 18
    height: shelf.compactPresentation ? (shelf.compactLayout ? 235 : 318)
                                      : (shelf.compactLayout ? 690 : 400)

    Theme { id: theme }

    // ---- a fanned spread of one medium's covers, shared as CoverFan ----
    component Fan: CoverFan {
        property bool second: false
        width: shelf.compactPresentation ? Math.max(0, shelf.width / 2 - 12)
               : shelf.compactLayout ? Math.max(260, shelf.width - 24) : 560
        x: Math.round((shelf.width - width) / 2 + (second ? shelf.fanOffset : -shelf.fanOffset))
        y: shelf.compactPresentation
            ? Math.round((shelf.height - height) / 2 + (shelf.compactLayout ? 15 : 20))
            : shelf.compactLayout ? (second ? 386 : 82)
            : Math.round((shelf.height - height) / 2 + 30)
        coverW: shelf.coverW
        coverH: shelf.coverH
        coverRadius: shelf._coverRadius
        compactLayout: shelf.compactLayout
        boundSpread: shelf.compactPresentation
        reducedMotion: shelf.reducedMotion
    }

    // ---- main title (centered) ----
    Text {
        anchors.top: parent.top; anchors.topMargin: 28
        anchors.horizontalCenter: parent.horizontalCenter
        text: shelf.heading; color: theme.ink
        font.family: theme.display; font.pixelSize: 33
        MouseArea {
            anchors.fill: parent; anchors.margins: -12
            cursorShape: Qt.PointingHandCursor; onClicked: shelf.clicked()
        }
        KeyboardAction {
            anchors.fill: parent; anchors.margins: -12
            pointerEnabled: false
            accessibleName: "Open " + shelf.heading
            focusRadius: 8
            onTriggered: shelf.clicked()
        }
    }
    // ---- half labels in the outer corners ----
    Text {
        anchors.left: parent.left; anchors.leftMargin: 46
        anchors.top: parent.top; anchors.topMargin: 36
        visible: !shelf.compactLayout
        text: "Manga"; color: theme.inkDim
        font.family: theme.display; font.italic: true; font.pixelSize: 22
    }
    Text {
        anchors.right: parent.right; anchors.rightMargin: 46
        anchors.top: parent.top; anchors.topMargin: 36
        visible: !shelf.compactLayout
        text: "Comics"; color: theme.inkDim
        font.family: theme.display; font.italic: true; font.pixelSize: 22
    }

    // ---- the two fans, back to back under the title ----
    Fan {
        books: shelf.mangaBooks
        onActivated: (i) => shelf.bookClicked("manga", i)
    }
    Fan {
        second: true
        books: shelf.comicsBooks
        onActivated: (i) => shelf.bookClicked("comics", i)
    }
}
