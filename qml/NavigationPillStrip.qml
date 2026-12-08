import QtQuick

Flow {
    id: strip

    property int pillCount: 0
    property real availableWidth: width
    readonly property real sparePerPill: {
        if (pillCount === 0) return 0
        let spare = availableWidth - spacing * (pillCount - 1)
        for (const child of children)
            spare -= child.implicitWidth
        return Math.max(0, Math.floor(spare / pillCount))
    }
}
