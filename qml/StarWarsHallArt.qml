import QtQuick

HallPrintLayout {
    id: sleeve
    objectName: "starWarsHallArt"
    franchise: "star-wars"
    marks: [
        { piece: "fox", center: .076, span: .066, narrowCenter: .113, narrowSpan: .107, height: .66 },
        { piece: sleeve.compact ? "lettering-compact" : "lettering", center: .448, span: .655,
          narrowCenter: .494, narrowSpan: .613, height: .8 },
        { piece: "formats", center: .885, span: .168, narrowCenter: .884, narrowSpan: .153, height: .40 }
    ]
}
