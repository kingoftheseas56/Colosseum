import QtQuick
import "LanguageFlags.js" as LanguageFlags

Item {
    id: root

    property string countryCode: ""
    readonly property string flagCode: LanguageFlags.countryForLanguage(countryCode)
    readonly property bool drawn: ["GB", "UK", "ES", "BR", "FR", "IT", "PT", "DE", "CN", "JP",
                                   "KR", "RU", "NL", "PL", "TR", "SA", "IN"].includes(flagCode)
    implicitWidth: 42
    implicitHeight: 42

    Accessible.role: Accessible.Graphic
    Accessible.name: root.flagCode.length ? root.flagCode + " flag" : "Country flag"

    Rectangle {
        anchors.fill: parent
        radius: Math.min(width, height) * 0.22
        color: "#151821"
        clip: true

        Canvas {
            id: flagCanvas
            anchors.fill: parent
            anchors.margins: 1
            antialiasing: true

            onPaint: {
                var ctx = getContext("2d")
                var w = width
                var h = height
                var code = root.flagCode

                ctx.clearRect(0, 0, w, h)
                ctx.fillStyle = "#151821"
                ctx.fillRect(0, 0, w, h)

                function fillRect(x, y, width, height, color) {
                    ctx.fillStyle = color
                    ctx.fillRect(x, y, width, height)
                }
                function polygon(points, color) {
                    ctx.beginPath()
                    ctx.moveTo(points[0][0], points[0][1])
                    for (var i = 1; i < points.length; ++i)
                        ctx.lineTo(points[i][0], points[i][1])
                    ctx.closePath()
                    ctx.fillStyle = color
                    ctx.fill()
                }
                function stripes(colors, vertical) {
                    for (var i = 0; i < colors.length; ++i) {
                        if (vertical) fillRect(i * w / colors.length, 0, w / colors.length, h, colors[i])
                        else fillRect(0, i * h / colors.length, w, h / colors.length, colors[i])
                    }
                }
                function disk(x, y, radius, color) {
                    ctx.beginPath()
                    ctx.arc(x, y, radius, 0, Math.PI * 2)
                    ctx.fillStyle = color
                    ctx.fill()
                }
                function star(x, y, radius, color) {
                    var points = []
                    for (var i = 0; i < 10; ++i) {
                        var angle = i * Math.PI / 5 - Math.PI / 2
                        var r = i % 2 ? radius * 0.4 : radius
                        points.push([x + r * Math.cos(angle), y + r * Math.sin(angle)])
                    }
                    polygon(points, color)
                }
                function diagonal(stroke, lineWidth) {
                    ctx.strokeStyle = stroke
                    ctx.lineWidth = lineWidth
                    ctx.beginPath()
                    ctx.moveTo(0, 0)
                    ctx.lineTo(w, h)
                    ctx.moveTo(w, 0)
                    ctx.lineTo(0, h)
                    ctx.stroke()
                }
                function cross(stroke, lineWidth) {
                    ctx.strokeStyle = stroke
                    ctx.lineWidth = lineWidth
                    ctx.beginPath()
                    ctx.moveTo(w / 2, 0)
                    ctx.lineTo(w / 2, h)
                    ctx.moveTo(0, h / 2)
                    ctx.lineTo(w, h / 2)
                    ctx.stroke()
                }

                if (code === "GB" || code === "UK") {
                    fillRect(0, 0, w, h, "#1f4ba5")
                    diagonal("#ffffff", h * 0.30)
                    diagonal("#d72229", h * 0.13)
                    cross("#ffffff", h * 0.38)
                    cross("#d72229", h * 0.16)
                } else if (code === "ES") {
                    fillRect(0, 0, w, h / 4, "#aa151b")
                    fillRect(0, h / 4, w, h / 2, "#f1bf00")
                    fillRect(0, h * 0.75, w, h / 4, "#aa151b")
                } else if (code === "BR") {
                    fillRect(0, 0, w, h, "#009739")
                    polygon([[w / 2, h * 0.12], [w * 0.90, h / 2],
                             [w / 2, h * 0.88], [w * 0.10, h / 2]], "#f7d117")
                    ctx.beginPath()
                    ctx.arc(w / 2, h / 2, Math.min(w, h) * 0.22, 0, Math.PI * 2)
                    ctx.fillStyle = "#22408c"
                    ctx.fill()
                } else if (code === "FR") {
                    stripes(["#0055a4", "#ffffff", "#ef4135"], true)
                } else if (code === "IT") {
                    stripes(["#009246", "#ffffff", "#ce2b37"], true)
                } else if (code === "PT") {
                    fillRect(0, 0, w, h, "#da291c")
                    fillRect(0, 0, w * 0.4, h, "#046a38")
                    disk(w * 0.4, h / 2, h * 0.22, "#ffe900")
                } else if (code === "DE") {
                    stripes(["#181818", "#dd0000", "#ffce00"], false)
                } else if (code === "CN") {
                    fillRect(0, 0, w, h, "#de2910")
                    star(w * 0.18, h * 0.28, h * 0.21, "#ffde00")
                    for (var j = 0; j < 4; ++j)
                        star(w * (j === 0 || j === 3 ? 0.33 : 0.4), h * (0.12 + j * 0.11), h * 0.07, "#ffde00")
                } else if (code === "JP") {
                    fillRect(0, 0, w, h, "#ffffff")
                    disk(w / 2, h / 2, h * 0.28, "#bc002d")
                } else if (code === "KR") {
                    fillRect(0, 0, w, h, "#ffffff")
                    disk(w / 2, h / 2, h * 0.26, "#0047a0")
                    ctx.save()
                    ctx.beginPath()
                    ctx.arc(w / 2, h / 2, h * 0.26, Math.PI, Math.PI * 2)
                    ctx.closePath()
                    ctx.fillStyle = "#cd2e3a"
                    ctx.fill()
                    ctx.restore()
                    disk(w / 2 - h * 0.13, h / 2, h * 0.13, "#cd2e3a")
                    disk(w / 2 + h * 0.13, h / 2, h * 0.13, "#0047a0")
                    for (var corner = 0; corner < 4; ++corner) {
                        ctx.save()
                        ctx.translate(w * (corner % 2 ? 0.79 : 0.21), h * (corner < 2 ? 0.23 : 0.77))
                        ctx.rotate((corner === 0 || corner === 3 ? -1 : 1) * Math.PI / 3)
                        for (var bar = -1; bar <= 1; ++bar)
                            fillRect(-h * 0.12, bar * h * 0.07, h * 0.24, h * 0.04, "#181818")
                        ctx.restore()
                    }
                } else if (code === "RU") {
                    stripes(["#ffffff", "#0039a6", "#d52b1e"], false)
                } else if (code === "NL") {
                    stripes(["#ae1c28", "#ffffff", "#21468b"], false)
                } else if (code === "PL") {
                    stripes(["#ffffff", "#dc143c"], false)
                } else if (code === "TR") {
                    fillRect(0, 0, w, h, "#e30a17")
                    disk(w * 0.40, h / 2, h * 0.27, "#ffffff")
                    disk(w * 0.46, h / 2, h * 0.22, "#e30a17")
                    star(w * 0.64, h / 2, h * 0.15, "#ffffff")
                } else if (code === "SA") {
                    fillRect(0, 0, w, h, "#006c35")
                    ctx.fillStyle = "#ffffff"
                    ctx.font = Math.round(h * 0.32) + "px sans-serif"
                    ctx.textAlign = "center"
                    ctx.fillText("لا إله إلا الله", w / 2, h * 0.55, w * 0.88)
                    fillRect(w * 0.24, h * 0.69, w * 0.52, Math.max(1, h * 0.05), "#ffffff")
                } else if (code === "IN") {
                    stripes(["#ff9933", "#ffffff", "#138808"], false)
                    disk(w / 2, h / 2, h * 0.13, "#000080")
                    disk(w / 2, h / 2, h * 0.07, "#ffffff")
                    disk(w / 2, h / 2, h * 0.035, "#000080")
                }
            }
        }

        Text {
            anchors.centerIn: parent
            visible: !root.drawn
            text: root.flagCode
            color: theme.inkDim
            font.family: theme.ui
            font.pixelSize: Math.max(7, Math.round(Math.min(root.width, root.height) * 0.52))
            font.weight: Font.DemiBold
        }
    }

    Rectangle {
        anchors.fill: parent
        radius: Math.min(width, height) * 0.22
        color: "transparent"
        border.width: 1
        border.color: theme.edge
    }

    Theme { id: theme }

    onFlagCodeChanged: flagCanvas.requestPaint()
}
