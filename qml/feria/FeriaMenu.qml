pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import ".." as Colosseum

// Qt owns popup positioning, keyboard navigation and scrolling. Each invocation
// has its own set of available commands, so never inherit the last scroll offset.
Menu {
    id: popup
    readonly property alias menuColors: theme
    Colosseum.Theme { id: theme }
    padding: 6
    margins: 8
    width: 250
    font.family: theme.ui
    palette.mid: theme.edge
    palette.window: theme.biblioWashTop
    palette.windowText: theme.ink
    palette.text: theme.ink
    palette.highlight: theme.glassHi
    palette.highlightedText: theme.ink
    background: Rectangle { radius: 10; color: theme.biblioWashTop; border.color: theme.edge }
    onOpened: {
        if (currentIndex <= 0 && contentItem && contentItem.positionViewAtBeginning)
            contentItem.positionViewAtBeginning()
    }
}
