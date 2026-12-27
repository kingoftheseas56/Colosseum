pragma ComponentBehavior: Bound
import QtQuick
import ".." as Colosseum

// The button and editor still carry the complete URL. Only shorten the
// resting label. Never right-elide a host or drop part of a domain label.
Text {
    id: label
    required property string caption
    required property string origin
    property string prefix: ""
    property bool privateMode: false
    readonly property string safeCaption: {
        if (!origin) return caption
        if (typeof FeriaBrowserPolicy === "undefined" || !FeriaBrowserPolicy?.linkPreview) return prefix + origin
        // Reuse link-hover rules for user information, sign-in URLs,
        // direction controls and the encoded form of international names.
        const url = FeriaBrowserPolicy.linkPreview(caption.slice(prefix.length))
        const next = url.charAt(origin.length)
        return prefix + (url.startsWith(origin) && (!next || "/?#".includes(next)) ? url : origin)
    }
    readonly property string hint: safeCaption.replace(/&/g, "&amp;").replace(/</g, "&lt;")
    Colosseum.Theme { id: theme }
    FontMetrics { id: metrics; font: label.font }
    function fits(value) {
        return Math.ceil(metrics.advanceWidth(value)) + leftPadding + rightPadding + 1 <= width
    }
    function display() {
        if (!origin) return safeCaption
        const first = prefix + origin
        if (fits(first + "…"))
            return safeCaption
        if (fits(first)) return first
        if (fits(origin)) return origin
        // Keep the port. The adjacent site control flags unencrypted HTTP.
        const host = origin.replace(/^https?:\/\//, "")
        if (fits(host)) return host
        if (height >= 32 && host[0] !== "[") {
            for (let at = host.lastIndexOf("."); at > 0; at = host.lastIndexOf(".", at - 1)) {
                const lead = host.slice(0, at + 1)
                const tail = host.slice(at + 1)
                if (fits(lead) && fits(tail)) return lead + "\n" + tail
            }
        }
        return "Show URL"
    }
    text: display()
    textFormat: Text.PlainText
    color: privateMode ? theme.gold : theme.ink
    font.family: theme.ui
    font.pixelSize: 13
    leftPadding: width < 160 ? 6 : 12
    rightPadding: leftPadding
    verticalAlignment: Text.AlignVCenter
    lineHeightMode: Text.FixedHeight
    lineHeight: 15
    maximumLineCount: 2
    elide: Text.ElideRight
    clip: true
}
