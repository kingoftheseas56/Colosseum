import QtQuick
import ".."
import "VinylStories.js" as Stories

Column {
    id: root
    required property string kind
    required property var query
    property bool active: visible
    property var provider: typeof VinylProvider !== "undefined" ? VinylProvider : null
    readonly property string lane: "liner-" + kind
    readonly property string key: query ? JSON.stringify(query) : ""
    property int ticket: -1
    property var result: ({})
    readonly property var groups: result.groups || ({})
    readonly property var headings: ({
        origin: qsTr("Origin"), formerly: qsTr("Formerly"), members: qsTr("Members past and present"),
        bands: qsTr("Groups"), samples: qsTr("Samples"), sampledBy: qsTr("Sampled by"),
        remix: qsTr("Remix of"), place: qsTr("Recorded at"), instrument: qsTr("Instruments"),
        producer: qsTr("Production"), composer: qsTr("Composition"), lyricist: qsTr("Lyrics"),
        writer: qsTr("Writing"), vocal: qsTr("Vocals"), performer: qsTr("Performance"),
        mix: qsTr("Mixing"), recording: qsTr("Recording engineers"), arranger: qsTr("Arrangement")
    })
    readonly property var roles: Object.keys(headings).filter(k => groups[k]?.length
        && !(kind === "artist" && k === "formerly") && !(kind === "song" && k === "samples"))
    readonly property var bundled: Stories.lookup(kind, query)
    readonly property var editorial: {
        if (bundled) return bundled;
        const a = result.article;
        if (kind !== "song" || !a?.text || !/^[1-9][0-9]*$/.test(String(a.revision))) return null;
        if (a.fandom !== undefined) {
            if (!/^[a-z0-9-]+$/.test(a.fandom) || !a.title || !a.wiki) return null;
            return {source: qsTr("%1 on Fandom").arg(a.wiki), text: a.text,
                    url: "https://" + a.fandom + ".fandom.com/wiki/"
                         + encodeURIComponent(a.title.replace(/ /g, "_")) + "?oldid=" + a.revision,
                    license: {source: "CC BY-SA", url: "https://www.fandom.com/licensing"}};
        }
        return {source: qsTr("Wikipedia contributors"), text: a.text,
                url: "https://en.wikipedia.org/w/index.php?oldid=" + a.revision,
                license: {source: "CC BY-SA 4.0", url: "https://creativecommons.org/licenses/by-sa/4.0/"}};
    }
    readonly property bool populated: !!editorial || roles.length > 0 || fact.text.length > 0
    property bool expanded: false
    spacing: 12
    height: populated ? implicitHeight : 0
    Theme { id: theme }

    function reset() {
        delay.stop();
        if (ticket >= 0 && provider) provider.cancel(lane);
        ticket = -1;
        result = {};
        expanded = false;
        if (active && key && provider && typeof provider.requestPayload === "function") delay.restart();
    }
    onKeyChanged: reset()
    onActiveChanged: reset()
    Component.onCompleted: reset()
    Component.onDestruction: if (ticket >= 0 && provider) provider.cancel(lane)
    Timer {
        id: delay
        interval: 650
        onTriggered: {
            const payload = root.kind === "song" && !root.bundled
                ? Object.assign({}, root.query, {includeStory: true}) : root.query;
            root.ticket = root.provider.requestPayload(root.lane, "linerNotes", root.kind, payload);
        }
    }
    Connections {
        target: root.provider
        ignoreUnknownSignals: true
        function onCompleted(lane, requestId, data, error) {
            if (lane !== root.lane || requestId !== root.ticket || root.ticket < 0) return;
            root.ticket = -1;
            if (!error && data) root.result = data;
        }
    }

    function creditLine(role) {
        const values = groups[role] || [];
        return values.map(v => kind !== "album" ? v :
            (v.count === 1 ? qsTr("%1 (1 track)").arg(v.name)
                           : qsTr("%1 (%2 tracks)").arg(v.name).arg(v.count))).join("  ·  ");
    }
    Column {
        visible: !!root.editorial
        width: root.width
        Text {
            objectName: "vinylStory"
            width: parent.width
            text: root.editorial?.text || ""
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            font.family: theme.display
            font.pixelSize: width < 360 ? 17 : 21
            lineHeight: 1.14
            color: theme.ink
        }
        Flow {
            width: parent.width
            spacing: 6
            Repeater {
                model: !root.editorial ? [] : root.editorial.license
                       ? [root.editorial, root.editorial.license] : [root.editorial]
                delegate: KeyboardAction {
                    required property var modelData
                    implicitWidth: Math.min(root.width, publisher.implicitWidth + 8)
                    implicitHeight: 36
                    accessibleName: modelData.source
                    onTriggered: Qt.openUrlExternally(modelData.url)
                    Text {
                        id: publisher
                        width: parent.width
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        anchors.verticalCenter: parent.verticalCenter
                        text: parent.modelData.source
                        font.underline: true
                        font.family: theme.ui
                        font.pixelSize: 13
                        color: parent.interactionActive ? theme.gold : theme.inkDim
                    }
                }
            }
        }
    }
    Text {
        id: fact
        visible: text.length > 0 && (!root.editorial || root.expanded)
        width: root.width
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        color: theme.ink
        font.family: theme.display
        font.pixelSize: width < 360 ? 17 : 21
        text: {
            const g = root.groups;
            const s = root.result.story;
            if (s?.type === "instruments") {
                const list = s.instruments.slice();
                const last = list.pop();
                const parts = list.length ? qsTr("%1 and %2").arg(list.join(", ")).arg(last) : last;
                return s.producer ? qsTr("%1 helped produce this track and played %2.").arg(s.name).arg(parts)
                                  : qsTr("%1 played %2 on this recording.").arg(s.name).arg(parts);
            }
            if (s?.type === "producerMix")
                return qsTr("%1 worked on both the production and the final mix.").arg(s.name);
            if (s?.type === "sample")
                return s.artist ? qsTr("On “%1”, %2 sampled “%3”.").arg(s.sampler).arg(s.artist).arg(s.original)
                                : qsTr("“%1” samples “%2”.").arg(s.sampler).arg(s.original);
            if (s?.type === "membership")
                return qsTr("%1 was a member of %2 from %3 to %4.").arg(s.member).arg(s.band).arg(s.start).arg(s.end);
            if (s?.type === "session")
                return qsTr("“%1” was recorded at %2 in %3.").arg(s.title).arg(s.place).arg(s.year);
            if (root.editorial && root.kind === "artist") return "";
            if (root.kind === "artist" && g.formerly?.length)
                return qsTr("Previously known as %1.").arg(g.formerly.join(", "));
            if (root.kind === "album") {
                const credit = g.instrument?.find(v => v.count > 1) || g.producer?.find(v => v.count > 1);
                if (credit && root.query?.tracks?.length) {
                    if (credit.count === root.query.tracks.length)
                        return qsTr("%1 is credited on every track.").arg(credit.name);
                    return qsTr("%1 is credited on %2 of the %3 tracks.")
                        .arg(credit.name).arg(credit.count).arg(root.query.tracks.length);
                }
            }
            if (root.kind === "song" && g.samples?.length)
                return qsTr("This recording samples %1.").arg(g.samples.join(", "));
            return "";
        }
    }
    Repeater {
        model: root.expanded ? root.roles : root.roles.slice(0, 3)
        delegate: Column {
            required property string modelData
            width: root.width
            spacing: 4
            Text {
                text: root.headings[parent.modelData].toUpperCase()
                color: theme.gold
                font.family: theme.ui
                font.pixelSize: 11
                font.letterSpacing: 1.3
            }
            Text {
                width: parent.width
                text: root.creditLine(parent.modelData)
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: theme.ink
                font.family: theme.display
                font.pixelSize: 18
            }
        }
    }
    Row {
        visible: !!root.result.mbid
        spacing: 20
        KeyboardAction {
            visible: root.roles.length > 3 || (!!root.editorial && fact.text.length > 0)
            implicitWidth: more.implicitWidth
            implicitHeight: 36
            accessibleName: more.text
            onTriggered: root.expanded = !root.expanded
            Text {
                id: more
                anchors.verticalCenter: parent.verticalCenter
                text: root.expanded ? qsTr("Show less") : qsTr("Show more")
                font.family: theme.ui
                font.pixelSize: 13
                color: parent.interactionActive ? theme.gold : theme.ink
            }
        }
        KeyboardAction {
            implicitWidth: source.implicitWidth
            implicitHeight: 36
            accessibleName: qsTr("Open source on MusicBrainz")
            onTriggered: {
                const entity = root.kind === "song" ? "recording" : root.kind === "album" ? "release" : "artist";
                if (/^[0-9a-f-]{36}$/i.test(root.result.mbid))
                    Qt.openUrlExternally("https://musicbrainz.org/" + entity + "/" + root.result.mbid);
            }
            Text {
                id: source
                anchors.verticalCenter: parent.verticalCenter
                text: "MusicBrainz"
                font.family: theme.ui
                font.pixelSize: 13
                color: parent.interactionActive ? theme.gold : theme.inkDim
            }
        }
    }
}
