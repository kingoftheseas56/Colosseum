pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import ".." as Colosseum
import "../account" as AccountUi
import "PorticoData.js" as Data

// These are direct destinations. The provider still supplies the complete
// page, sign-in checks, navigation and availability for the viewer's region.
ColumnLayout {
    id: nav
    required property string provider
    required property string home
    required property string current
    property var sourceEntry: null
    property bool searching: false
    readonly property var service: Data.P[provider] || ({})
    readonly property var links: destinations()
    signal requested(string url)
    signal dismissed()
    spacing: 4
    Colosseum.Theme { id: theme }
    function destinations() {
        if (!home) return []
        const links = [{name: provider === "mangaplus" ? "Updates" : "Home", url: home}]
        if (provider === "netflix") {
            links.push({name: "Series", url: "https://www.netflix.com/browse/genre/83"},
                       {name: "Films", url: "https://www.netflix.com/browse/genre/34399"},
                       {name: "My List", url: "https://www.netflix.com/browse/my-list"})
        } else if (provider === "youtube") {
            links.push({name: "Subscriptions", url: "https://www.youtube.com/feed/subscriptions"},
                       {name: "Watch later", url: "https://www.youtube.com/playlist?list=WL"})
        } else if (provider === "ytmusic") {
            links.push({name: "Explore", url: "https://music.youtube.com/explore"},
                       {name: "Library", url: "https://music.youtube.com/library"})
        } else if (provider === "mangaplus") {
            links.push({name: "Titles", url: "https://mangaplus.shueisha.co.jp/manga_list"},
                       {name: "Ranking", url: "https://mangaplus.shueisha.co.jp/ranking"})
        } else if (provider === "spotify") {
            links.push({name: "Liked Songs", url: "https://open.spotify.com/collection/tracks"})
        }
        return links
    }
    function atDestination(url) {
        const address = current.split("#")[0]
        // A playlist or custom home may depend on its query. Never mark a
        // different list as current just because the paths match.
        if (url.includes("?")) return address === url || address.startsWith(url + "&")
        const path = address.split("?")[0].replace(/\/$/, "")
        const target = url.replace(/\/$/, "")
        if (path === target) return true
        if (provider === "youtube" && target === "https://youtube.com")
            return path === "https://www.youtube.com"
        // MANGA Plus replaces these section URLs with tabs such as
        // /ranking/hottest and /manga_list/ongoing after the first paint.
        return provider === "mangaplus"
            && (target === "https://mangaplus.shueisha.co.jp/ranking"
                || target === "https://mangaplus.shueisha.co.jp/manga_list")
            && path.startsWith(target + "/")
    }
    function beginSearch() {
        if (!visible || !service.sp) return
        searching = true
        field.forceActiveFocus()
    }
    function reset() {
        searching = false
        if (field) field.clear()
    }
    function search() {
        if (!visible || !searching) return
        const destination = Data.searchUrl(provider, field.text)
        if (destination) {
            reset()
            requested(destination)
        }
    }
    onProviderChanged: reset()
    onVisibleChanged: if (!visible) reset()
    Flow {
        visible: !nav.searching
        Layout.fillWidth: true
        Layout.preferredHeight: implicitHeight
        spacing: 1
        Repeater {
            model: nav.links
            delegate: AccountUi.AccountButton {
                id: link
                required property var modelData
                required property int index
                objectName: "feriaServiceDestination_" + index
                implicitHeight: 28
                implicitWidth: label.implicitWidth + 12
                leftPadding: 6; rightPadding: 6
                text: modelData.name
                Accessible.name: text + " · " + nav.service.n
                variant: "tab"
                selected: nav.atDestination(modelData.url)
                contentItem: Text {
                    id: label
                    text: link.text
                    textFormat: Text.PlainText
                    color: link.selected || link.hovered || link.visualFocus ? theme.ink : theme.inkDim
                    font.family: theme.ui
                    font.pixelSize: 12
                    verticalAlignment: Text.AlignVCenter
                }
                onClicked: nav.requested(modelData.url)
                FeriaLinkClick {
                    sourceEntry: nav.sourceEntry
                    linkUrl: link.modelData.url
                }
            }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        visible: nav.searching
        spacing: 2
        TextField {
            id: field
            objectName: "feriaServiceSearch"
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            implicitHeight: 32
            placeholderText: "Search " + (nav.service.n || "")
            Accessible.name: placeholderText
            placeholderTextColor: theme.inkDimmer
            leftPadding: 8; rightPadding: 8
            maximumLength: 512
            selectByMouse: true
            color: theme.ink
            font.family: theme.ui
            font.pixelSize: 13
            background: Rectangle {
                color: theme.glassTint
                radius: 7
                border.color: field.activeFocus ? theme.gold : theme.edge
            }
            onAccepted: nav.search()
            Keys.onEscapePressed: { nav.reset(); nav.dismissed() }
        }
        FeriaPageToolButton {
            objectName: "feriaServiceSearchGo"
            enabled: !!field.text.trim()
            iconSource: "../../assets/icons/lucide/arrow-left.svg"
            iconRotation: 180
            helpText: field.placeholderText
            onClicked: nav.search()
        }
    }
}
