import QtQuick
import "../../qml" as App
import "../../qml/vinyl" as Vinyl

Item {
    id: fixture
    anchors.fill: parent
    readonly property alias worldComponent: world
    readonly property alias vaultComponent: vault
    signal albumRequested(var item)
    Component {
        id: world
        Vinyl.VinylHouseShell {
            // Keep the deterministic offline board while the audit walks the tab strip.
            property string requestedTab: ""
            function setTab(tab) { requestedTab = tab }
            worldData: QtObject {
                property var session: null
                property var personalLibrary: null
                property var recommendationService: null
                property bool canEnterVinyl: true
                property bool pickerAnswered: true
                property bool tastePickerOpen: false
                property bool usesRecommendationService: false
                property int savedArtistCount: 0
                property string homeStatus: "ready"
                property string activeTab: "home"
                property string pickerQuery: ""
                property var pickerDraft: []
                property bool artistSearchHasMore: false
                property var lens: ({ kind: "albums" })
                property var albums: [0, 1, 2].map(i => ({ id: "album-" + i,
                    kind: "albums", title: "Fixture album " + i, artist: "Fixture artist", cover: "" }))
                property var heroSlides: [{ kind: "topAlbum", item: albums[0], sideItems: [] }]
                property var v1HomeRows: [{ key: "albums-for-you", title: "Albums for you", items: albums }]
                function selectTab(tab) { activeTab = tab }
                function artwork(cover) { return "" }
                function artistOptions(query) { return [] }
                function row(key, home) { return { key: key, title: "", items: [] } }
                function listItems(key) { return [] }
                function filterOptions(key) { return [] }
                function activate(item) { fixture.albumRequested(item) }
                function openHomeItem(item) { fixture.albumRequested(item) }
                signal listRequested(string key, bool home)
            }
        }
    }
    readonly property alias albumComponent: album
    readonly property alias songComponent: song
    readonly property alias playerComponent: player
    readonly property alias searchComponent: search
    readonly property alias artistComponent: artist
    readonly property alias musicData: music
    readonly property var vaultRows: [
        {seriesKey: "matched", title: "Matched film", nativeKind: "video", kind: "movie", items: [],
            identity: {world: "Theatre", identityId: "tt1234567", type: "movie"}},
        {seriesKey: "unmatched", title: "Local film", nativeKind: "video", kind: "movie", items: [],
            path: "C:/offline/local.mkv"}
    ]
    Vinyl.VinylPageData { id: music; frozen: true }
    Component {
        id: vault
        App.VaultLibraryPage {
            anchors.fill: parent
            sidebarSettings: ({railExpanded: true})
            adapter: App.VaultLibraryAdapter { library: null; progressStore: null; homeServers: null }
            Component.onCompleted: {
                adapter.allItems = fixture.vaultRows
                adapter.movies = fixture.vaultRows
            }
        }
    }
    Component {
        id: album
        Vinyl.VinylAlbumPage {
            anchors.fill: parent
            pageData: music
            backdrop: null
        }
    }
    Component {
        id: song
        Vinyl.VinylSongPage {
            anchors.fill: parent
            pageData: music
            browseMode: true
            artistNavigationEnabled: true
        }
    }
    Component {
        id: player
        Vinyl.VinylPlayerBar {
            width: parent.width - 120; x: 60; y: parent.height - height
            page: "song"
            pageData: music
            backdrop: null
        }
    }
    Component {
        id: search
        Vinyl.VinylSearchPage {
            anchors.fill: parent
            worldData: ({usesRecommendationService: false, pickerDraft: [], searchHistoryStore: null})
            session: QtObject {
                property var source: ({catalogueSearchVersion: 1})
                property string catalogueQuery: ""
                property var catalogueRequests: ({})
                property var catalogueKinds: ["albums"]
                property var cataloguePages: ({albums: {items: [
                    {id: "fixture-release", title: "Needle"}, {id: "fixture-other", title: "Needle 2"}
                ]}})
                function cancelCatalogueRequests() {}
                function searchCatalogue(query, kind, mobile) { catalogueQuery = query }
            }
        }
    }
    Component {
        id: artist
        Vinyl.VinylArtistPage {
            anchors.fill: parent
            standalone: false
            backdrop: null
            worldData: null
            artistData: Vinyl.VinylArtistData {
                property bool loading: false
                name: "Fixture artist"
                overrideHeroPhotos: []
                catalogue: ({albums: [{id: "artist-album", title: "Fixture release", artists: [name],
                    tracks: ["First track", "Second track"].map(title => ({title: title, seconds: 180}))}]})
                mediaCatalogue: ({[name]: {name: name, provider: "Fixture", sourceUrl: "https://example.invalid/artist",
                    popularSongs: ["First track", "Second track"].map((title, i) => ({title: title,
                        id: String(i), sourceUrl: "https://example.invalid/track/" + i}))}})
            }
        }
    }
}
