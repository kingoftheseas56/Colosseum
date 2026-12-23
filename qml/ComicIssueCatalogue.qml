import QtQuick
import "LocgApi.js" as League

Column {
    id: catalogue
    objectName: "comicIssueCatalogue"
    required property string seriesKey
    required property string seriesTitle
    property string leagueId: ""
    property bool showSeriesTitle: true
    property var lookupRun: null
    property bool chapterMode: false
    property string stateText: ""
    property bool retryable: false
    property var issues: []
    readonly property bool hasIssues: issues.length > 0
    property int pageIndex: 0
    readonly property int pageSize: 20
    readonly property int pageCount: Math.ceil(issues.length / pageSize)
    property int generation: 0
    spacing: 12
    Theme { id: theme }

    onSeriesKeyChanged: {
        ++generation
        chapterMode = false
        issues = []
        stateText = ""
        retryable = false
        pageIndex = 0
    }
    function failed() {
        stateText = hasIssues ? qsTr("%1 issues loaded. The rest are unavailable.").arg(issues.length)
                              : qsTr("League of Comic Geeks is unavailable.")
        retryable = true
    }
    function loadSeries(id, request) {
        League.issueCatalogue(id, function(detail, meta) {
            if (request !== catalogue.generation) return
            if (!meta.ok || !detail) { catalogue.failed(); return }
            catalogue.issues = detail.issues.slice().reverse()
            catalogue.pageIndex = Math.min(catalogue.pageIndex, Math.max(0, catalogue.pageCount - 1))
            if (meta.partial) { catalogue.failed(); return }
            catalogue.stateText = catalogue.issues.length ? "" : qsTr("No issues listed.")
        })
    }
    function load() {
        const request = ++generation
        retryable = false
        stateText = qsTr("Loading issues…")
        if (/^(?:locg:)?\d+$/.test(leagueId)) { loadSeries(leagueId, request); return }
        const run = lookupRun ? lookupRun() : null
        const title = String(run?.title || seriesTitle).trim()
        if (!title) { stateText = qsTr("No matching League series."); return }
        const year = Number(run?.year || run?.startYear || 0)
        function publisherKey(value) { return String(value || "").trim().toLowerCase().replace(/ comics$/, "") }
        League.searchSeries(title, function(rows, meta) {
            if (request !== catalogue.generation) return
            if (!meta.ok) { catalogue.failed(); return }
            const matches = rows.filter(function(row) {
                return row.title.trim().toLowerCase() === title.toLowerCase()
                    && (!year || row.startYear === year)
                    && (!run?.publisher || publisherKey(row.publisher) === publisherKey(run.publisher))
            })
            if (matches.length === 1) catalogue.loadSeries(matches[0].id, request)
            else catalogue.stateText = qsTr("No unambiguous League series match.")
        })
    }
    function selectMode(chapters) {
        chapterMode = chapters
        if (chapters && !issues.length && (!stateText.length || retryable)) load()
    }

    Row {
        spacing: 4
        component ModePill: NavigationPill {
            required property bool chapters
            active: catalogue.chapterMode === chapters
            shellStyle: false
            height: 42
            faceRadius: height / 2
            width: Math.min(132, (catalogue.width - 4) / 2)
            onTriggered: catalogue.selectMode(chapters)
        }
        ModePill { chapters: false; label: qsTr("Tankoban Mode"); inputObjectName: "comicModeTankoban" }
        ModePill { chapters: true; label: qsTr("Chapter Mode"); inputObjectName: "comicModeChapter" }
    }
    Text {
        visible: catalogue.chapterMode && catalogue.showSeriesTitle
        width: parent.width
        text: catalogue.seriesTitle
        wrapMode: Text.Wrap
        color: theme.ink
        font.family: theme.display
        font.pixelSize: 32
    }
    Text {
        visible: catalogue.chapterMode
        text: catalogue.stateText || qsTr("Issues · %1").arg(catalogue.issues.length)
        color: theme.inkDim
        font.family: theme.ui
        font.pixelSize: 16
    }
    NavigationPill {
        visible: catalogue.chapterMode && catalogue.retryable
        label: qsTr("Retry")
        shellStyle: false
        width: 84; height: 40
        onTriggered: catalogue.load()
    }
    Row {
        spacing: 10
        visible: catalogue.chapterMode && catalogue.pageCount > 1
        NavigationPill {
            label: qsTr("Previous")
            inputObjectName: "comicIssuesPreviousPage"
            enabled: catalogue.pageIndex > 0
            opacity: enabled ? 1 : 0.45
            shellStyle: false
            width: 88; height: 38
            onTriggered: --catalogue.pageIndex
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: qsTr("%1 / %2").arg(catalogue.pageIndex + 1).arg(catalogue.pageCount)
            color: theme.inkDim
            font.family: theme.ui
        }
        NavigationPill {
            label: qsTr("Next")
            inputObjectName: "comicIssuesNextPage"
            enabled: catalogue.pageIndex + 1 < catalogue.pageCount
            opacity: enabled ? 1 : 0.45
            shellStyle: false
            width: 72; height: 38
            onTriggered: ++catalogue.pageIndex
        }
    }
    Repeater {
        model: catalogue.chapterMode ? catalogue.issues.slice(catalogue.pageIndex * catalogue.pageSize,
                (catalogue.pageIndex + 1) * catalogue.pageSize) : []
        delegate: Row {
            id: issueRow
            required property var modelData
            width: catalogue.width
            spacing: 14
            RoundedPosterImage {
                width: 48; height: 72
                radius: 4
                fitArtwork: true
                sources: issueRow.modelData.cover ? [issueRow.modelData.cover] : []
                placeholderTitle: String(issueRow.modelData.title).match(/#[^ ]+/)?.[0] || ""
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 62
                spacing: 4
                Text {
                    width: parent.width
                    text: issueRow.modelData.title
                    elide: Text.ElideRight
                    color: theme.ink
                    font.family: theme.ui
                    font.pixelSize: 16
                }
                Text {
                    text: issueRow.modelData.date
                    color: theme.inkDim
                    font.family: theme.ui
                    font.pixelSize: 13
                }
            }
        }
    }
}
