import QtQuick

// Keep the focal point stable when a wide banner is cropped on narrow screens.
Image {
    property real focalX: 0.5
    property real focalY: 0.4
    readonly property real imageRatio: implicitHeight > 0 ? implicitWidth / implicitHeight : 16 / 9
    width: Math.max(parent.width, parent.height * imageRatio)
    height: Math.max(parent.height, parent.width / imageRatio)
    x: (parent.width - width) * focalX
    y: (parent.height - height) * focalY
}
