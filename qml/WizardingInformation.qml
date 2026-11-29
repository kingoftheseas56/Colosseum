pragma ComponentBehavior: Bound
import QtQuick

Rectangle {
    id: root

    required property string textFamily
    required property var facts
    readonly property string defaultSummary: qsTr("<span style='color:#622f34;font-size:1.4em'>T</span>he Wizarding World — Rowling’s seven novels, the eight films, and the Fantastic Beasts era beyond.")
    property string summary: defaultSummary
    property int summaryFormat: Text.RichText
    required property bool compact
    required property real viewportWidth
    required property url appleBooksMark
    required property url cinemetaMark

    readonly property real leafWidth: (width - 14) / (compact ? 1 : 2)
    readonly property real inset: Math.min(50, Math.max(20, Math.min(viewportWidth * 0.04, leafWidth * 0.14)))
    readonly property real leavesHeight: Math.max(373, Math.max(leftCopy.implicitHeight, rightCopy.implicitHeight) + 2 * inset)
    height: leaves.implicitHeight + 10
    radius: 12
    border.color: "#8a6e5e"
    color: "#5c4136"

    Repeater {
        model: 3
        delegate: Rectangle {
            required property int index
            x: 8 + index
            y: root.height - 8 + index * 2
            width: root.width - 2 * x
            height: 4
            radius: 2
            color: index % 2 === 0 ? "#dfcbaa" : "#c3ab8d"
        }
    }
    Grid {
        id: leaves
        columns: root.compact ? 1 : 2
        x: 7; y: 1

        Rectangle {
            width: root.leafWidth
            height: root.compact ? leftCopy.implicitHeight + 2 * root.inset : root.leavesHeight
            radius: 15
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "#d9cab3" }
                GradientStop { position: 0.09; color: "#f3e6ce" }
                GradientStop { position: 0.78; color: "#f3e6ce" }
                GradientStop { position: 1; color: root.compact ? "#ded0b8" : "#b4a088" }
            }
            Text {
                id: leftCopy
                x: root.inset; y: root.inset
                width: parent.width - 2 * x
                text: root.summary
                textFormat: root.summaryFormat
                color: "#2b2625"
                font.family: root.textFamily
                font.pixelSize: Math.min(30, Math.max(20, root.viewportWidth * 0.026))
                lineHeight: 1.18
                wrapMode: Text.WordWrap
            }
        }
        Rectangle {
            width: root.leafWidth
            height: root.compact ? rightCopy.implicitHeight + 2 * root.inset : root.leavesHeight
            radius: 15
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: root.compact ? "#d9cab3" : "#a89378" }
                GradientStop { position: 0.24; color: "#f5e9d1" }
                GradientStop { position: 0.9; color: "#f5e9d1" }
                GradientStop { position: 1; color: "#d3c1a7" }
            }
            Column {
                id: rightCopy
                x: root.inset; y: root.inset
                width: parent.width - 2 * x
                readonly property real labelWidth: width * 0.39

                Repeater {
                    model: root.facts
                    delegate: Item {
                        id: row
                        required property var modelData
                        width: rightCopy.width
                        height: Math.max(label.implicitHeight, value.implicitHeight) + 20
                        Text {
                            id: label
                            width: rightCopy.labelWidth - 7
                            anchors.verticalCenter: parent.verticalCenter
                            text: row.modelData.label
                            color: "#674839"
                            font.family: root.textFamily
                            font.pixelSize: 11
                            font.capitalization: Font.AllUppercase
                            font.letterSpacing: 1.35
                            wrapMode: Text.WordWrap
                        }
                        Text {
                            id: value
                            x: rightCopy.labelWidth
                            width: parent.width - x
                            anchors.verticalCenter: parent.verticalCenter
                            text: row.modelData.value
                            color: "#2f241e"
                            font.family: root.textFamily
                            font.pixelSize: root.compact ? 15 : 18
                            wrapMode: Text.WordWrap
                        }
                        Rectangle {
                            anchors.bottom: parent.bottom
                            width: parent.width; height: 1
                            color: "#2a6a4d3d"
                        }
                    }
                }
                Item {
                    width: parent.width
                    height: providers.implicitHeight + 14
                    Text {
                        width: rightCopy.labelWidth
                        anchors.verticalCenter: parent.verticalCenter
                        text: qsTr("Catalogue")
                        color: "#674839"
                        font.family: root.textFamily
                        font.pixelSize: 11
                        font.capitalization: Font.AllUppercase
                        font.letterSpacing: 1.35
                        wrapMode: Text.WordWrap
                    }
                    Column {
                        id: providers
                        x: rightCopy.labelWidth
                        width: parent.width - x
                        y: 12
                        spacing: 6
                        Repeater {
                            model: [
                                { name: "Apple Books", mark: root.appleBooksMark },
                                { name: "Cinemeta", mark: root.cinemetaMark }
                            ]
                            delegate: Item {
                                id: provider
                                required property var modelData
                                width: providers.width
                                height: Math.max(28, providerName.implicitHeight)
                                Image {
                                    width: 25; height: 25
                                    anchors.verticalCenter: parent.verticalCenter
                                    source: provider.modelData.mark
                                    fillMode: Image.PreserveAspectFit
                                    opacity: 0.86
                                }
                                Text {
                                    id: providerName
                                    x: 33
                                    width: Math.max(0, parent.width - x)
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: provider.modelData.name
                                    color: "#2f241e"
                                    font.family: root.textFamily
                                    font.pixelSize: root.compact ? 13 : 17
                                    wrapMode: Text.WordWrap
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
