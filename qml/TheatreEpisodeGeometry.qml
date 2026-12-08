import QtQuick

Item {
    id: geometry
    objectName: "theatreEpisodeGeometry"
    visible: false

    property bool active: false
    property var entries: []
    property int nextUpIndex: -1
    property int revision: 0
    property real copyWidth: 0
    property string fontFamily
    property real copyTop: 108
    property real descriptionLineHeight: 1.35
    property int nextUpTitleSize: 17
    property int titleInsetForSpecial: 0
    property int specialHeight: 18
    property int normalSpacing: 5
    property int nextUpSpacing: 8
    property var titleFor
    property var statusFor
    property var isSpecial
    property var offsets: []

    onActiveChanged: Qt.callLater(rebuild)
    onEntriesChanged: Qt.callLater(rebuild)
    onNextUpIndexChanged: Qt.callLater(rebuild)
    onRevisionChanged: Qt.callLater(rebuild)
    onCopyWidthChanged: Qt.callLater(rebuild)
    onFontFamilyChanged: Qt.callLater(rebuild)
    onTitleInsetForSpecialChanged: Qt.callLater(rebuild)
    Component.onCompleted: Qt.callLater(rebuild)

    // Position the window of delegates using the same wrapped text metrics as
    // the painted rows. Only these three measuring items exist offscreen.
    Text {
        id: titleSample
        font.family: geometry.fontFamily
        font.weight: Font.DemiBold
        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
        maximumLineCount: 4
    }
    Text {
        id: statusSample
        width: geometry.copyWidth
        font.family: geometry.fontFamily
        font.weight: Font.DemiBold
        font.pixelSize: 12
        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
    }
    Text {
        id: descriptionSample
        width: geometry.copyWidth
        font.family: geometry.fontFamily
        font.pixelSize: 13
        lineHeight: geometry.descriptionLineHeight
        wrapMode: Text.WordWrap
        maximumLineCount: 3
    }

    function rebuild() {
        if (!active || copyWidth <= 0 || !entries.length || !titleFor || !statusFor || !isSpecial) {
            offsets = []
            return
        }
        const positions = [0]
        for (let index = 0; index < entries.length; ++index) {
            const entry = entries[index]
            const nextUp = index === nextUpIndex
            const special = isSpecial(entry)
            const spacing = nextUp ? nextUpSpacing : normalSpacing
            titleSample.width = copyWidth - (special ? titleInsetForSpecial : 0)
            titleSample.font.pixelSize = nextUp ? nextUpTitleSize : 15
            titleSample.text = titleFor(entry)
            titleSample.forceLayout()
            let contentHeight = titleSample.contentHeight
            if (special)
                contentHeight = titleInsetForSpecial ? Math.max(contentHeight, specialHeight)
                                                    : contentHeight + spacing + specialHeight
            statusSample.text = statusFor(entry, nextUp)
            if (statusSample.text.length) {
                statusSample.forceLayout()
                contentHeight += spacing + statusSample.contentHeight
            }
            descriptionSample.text = entry.overview || entry.description || ""
            if (descriptionSample.text.length) {
                descriptionSample.forceLayout()
                contentHeight += spacing + descriptionSample.contentHeight
            }
            positions.push(positions[index] + Math.ceil(copyTop + contentHeight + 12))
        }
        offsets = positions
    }

    function indexAtOffset(offset) {
        let first = 0
        let last = offsets.length - 2
        while (first < last) {
            const middle = Math.ceil((first + last) / 2)
            if (offsets[middle] <= offset)
                first = middle
            else
                last = middle - 1
        }
        return first
    }
}
