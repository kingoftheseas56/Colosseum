import QtQuick

Column {
    id: matchChoice
    required property string seriesTitle
    required property var matches
    signal picked(string malId)

    spacing: 14

    Theme { id: theme }

    Text {
        width: parent.width
        text: qsTr("Multiple matches for “%1”").arg(matchChoice.seriesTitle)
        color: theme.ink
        font.family: theme.display
        font.pixelSize: 26
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
    }

    DiscoverPicker {
        objectName: "tankobanSeriesMatchPicker"
        automationName: objectName
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width, 420)
        label: qsTr("Choose a title")
        clearable: false
        openOnDown: true
        options: {
            const choices = []
            for (let i = 0; i < matchChoice.matches.length; ++i) {
                const match = matchChoice.matches[i]
                const title = match.title_english || match.title || matchChoice.seriesTitle
                const details = [match.type, match.year].filter(Boolean).join(" · ")
                choices.push({ key: String(match.mal_id), text: details ? title + " · " + details : title })
            }
            return choices.map(choice => choices.some(other => other.key !== choice.key && other.text === choice.text)
                               ? { key: choice.key, text: choice.text, sub: "MAL " + choice.key } : choice)
        }
        onPicked: (malId) => matchChoice.picked(malId)
    }
}
