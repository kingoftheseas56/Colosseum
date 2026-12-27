import QtQuick
import "PorticoData.js" as Data

Item {
    id: root
    property string glyphKey: "plus"
    property color tone: "#c9c8d0"
    Image {
        id: glyphImage
        anchors.fill: parent
        source: root.glyphKey ? Qt.resolvedUrl(Data.glyphSource(root.glyphKey)) : ""
        fillMode: Image.PreserveAspectFit
        sourceSize.width: Math.max(1, width * 2)
        sourceSize.height: Math.max(1, height * 2)
        visible: true
        smooth: true
        mipmap: true
    }
}
