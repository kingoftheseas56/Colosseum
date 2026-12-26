import QtQuick

Item {
    id: host
    default property alias surfaceData: surfaceItem.data
    readonly property bool readerTelevisionMode: host.Window.window?.televisionMode === true
    property var remoteKeyHandler: null

    property Item surface: Item {
        id: surfaceItem
        parent: host
        anchors.fill: parent
        readonly property bool readerTelevisionMode: host.readerTelevisionMode
        Keys.onPressed: event => {
            if (host.readerTelevisionMode && host.remoteKeyHandler)
                event.accepted = host.remoteKeyHandler(event)
        }
    }
}
