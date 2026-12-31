import QtQuick
import QtTest
import "../../qml" as App
import "../../qml/WorldSearch.js" as WorldSearch

TestCase {
    id: suite
    name: "UnifiedWorldSearch"
    when: windowShown
    visible: true
    width: 1200; height: 760
    property var opened: null

    Component {
        id: worldSearch
        App.SearchSurface {
            width: suite.width; height: suite.height
            unifiedLayout: true
            historyStore: null
            onItemRequested: data => suite.opened = data
        }
    }
    Component {
        id: biblioSearch
        App.BiblioSearch {
            width: suite.width; height: suite.height
            historyStore: null
            onBookRequested: book => suite.opened = book
            searchDispatcher: (query, done) => done([
                {id: "book", title: "Dune", author: "Frank Herbert", year: 1965},
                {id: "book2", title: "Dune Messiah", author: "Frank Herbert"}
            ], "")
            audioSearchDispatcher: (query, done) => done([{workId: "audio", title: "Children of Dune"}], "")
        }
    }

    Component {
        id: catalogueHome
        App.BiblioWorld {
            width: suite.width; height: suite.height
            onBookRequested: book => suite.opened = book
        }
    }

    function work(i) {
        return {id: "inventaire:wd:" + i, inventaireUri: "wd:" + i,
                title: i ? "Novel " + i : "Dune", author: i ? "Writer " + i : "Frank Herbert",
                year: i % 2 ? "2018" : "1937", cover: "",
                bookSeries: i < 4 ? [{id: "s" + i, name: "Saga " + i, numberText: "1"}] : []};
    }

    function test_catalogueHomeBeforeRefresh() {
        const titles = [];
        for (let i = 0; i < 70; ++i) titles.push(work(i));
        const page = createTemporaryObject(catalogueHome, suite, {
            homeCatalogue: {ready: false, catalogueHome: () => titles}
        });
        verify(page);
        compare(page.featuredRows.length, 4);
        compare(page.bookRows.map(s => s.key), ["popular", "modern", "classics"]);
        const ids = page.featuredRows.map(s => s.raw.id);
        for (const shelf of page.bookRows) {
            compare(shelf.items.length, 20);
            for (const card of shelf.items) {
                verify(!ids.includes(card.id));
                ids.push(card.id);
            }
        }
        suite.opened = null;
        page._openFeaturedSlide(0);
        compare(suite.opened.id, titles[0].id);
    }

    function test_catalogueKeepsNativeRelevanceOrder() {
        const hits = [];
        for (let i = 0; i < 24; ++i) hits.push(work(i));
        const page = createTemporaryObject(biblioSearch, suite, {
            bookCatalogue: {catalogueSearch: q => hits},
            searchDispatcher: (q, done) => done([], ""),
            audioSearchDispatcher: (q, done) => done([], "")
        });
        page.fillAndSearch("Dun");
        compare(page.results.filter(r => !r.series).map(r => r.data.id), hits.map(r => r.id));
    }

    function test_numberedSeriesOpensVolumeOneWithoutAudioLookup() {
        const hits = [work(0), work(1), work(2)];
        for (let i = 0; i < hits.length; ++i)
            hits[i].bookSeries = [{id: "wd:series", name: "Saga", numberText: ["0.5", "2", "1"][i]}];
        const page = createTemporaryObject(biblioSearch, suite, {
            bookCatalogue: {catalogueSearch: q => hits},
            searchDispatcher: (q, done) => done([], ""),
            audioSearchDispatcher: (q, done) => done([], "")
        });
        page.fillAndSearch("Saga");
        page.openTop();
        compare(suite.opened.id, hits[2].id);
        compare(suite.opened.seriesContext.id, "");
        compare(suite.opened.seriesContext.inventaireUri, "wd:series");
        compare(suite.opened.seriesContext.volumes.length, 2);
    }

    function test_catalogueSearchWhileProvidersLoad() {
        let books, audio;
        const page = createTemporaryObject(biblioSearch, suite, {
            bookCatalogue: {catalogueSearch: q => q === "Dune" ? [work(0)] : []},
            searchDispatcher: (q, done) => { books = done; },
            audioSearchDispatcher: (q, done) => { audio = done; }
        });
        page.fillAndSearch("Dune");
        compare(page.topResult.data.book.id, "inventaire:wd:0");
        verify(!page.topResult.ebook && !page.topResult.audiobook);
        page.resultFilter = 1;
        compare(page.resultCount, 0);
        page.resultFilter = 0;
        audio([{workId: "audio-id", title: "Dune", author: "Frank Herbert"}], "");
        books([{id: "7", title: "Dune", author: "Frank Herbert"}], "");
        compare(page.results.filter(r => !r.series).length, 1);
        verify(page.topResult.ebook && page.topResult.audiobook);
        suite.opened = null;
        page.openTop();
        compare(suite.opened.id, "7");
        compare(suite.opened.audiobookWorkId, "audio-id");
        compare(suite.opened.inventaireUri, "wd:0");
        verify(!suite.opened.searchEditions);
        page.fillAndSearch("Other");
        compare(page.resultCount, 0);
        page.fillAndSearch("Dune");
        books([], "offline");
        audio([], "offline");
        compare(page.topResult.data.book.id, "inventaire:wd:0");
        compare(page.searchError, "");
    }

    function catalogue(rows) {
        return {available: () => true, search: () => rows,
                searchState: () => ({source: "local", status: "success"})};
    }
    function search(mode, query, owners, comics) {
        const page = createTemporaryObject(worldSearch, suite, {
            searchMode: mode, searchDispatcher: (_, text, done) => WorldSearch.searchFor(mode, text, done, comics, owners)
        });
        page.fillAndSearch(query);
        verify(page.showingUnified);
        return page;
    }
    function selectFilter(page, index) {
        // Find the shared results control by its filter signal, not its layout hierarchy.
        const shared = page.findVisualItem(page, item => typeof item.filterSelected === "function");
        verify(shared);
        compare(shared.formats, page.resultFilters);
        shared.filterSelected(index);
        compare(page.resultFilter, index);
    }
    function checkEntry(entry, subtitle, description, action) {
        compare(entry.subtitle, subtitle);
        compare(entry.description, description);
        compare(entry.actionLabel, action);
        compare(entry.aspect, 0.66);
        compare(entry.round, false);
    }
    function test_tankobanEntriesAndFilters() {
        const page = search("Tankoban", "Needle", {malCatalog: catalogue([
            {title: "Needle", mal_id: 20, year: 2007, credits: [{name: "A. Writer"}]},
            {title: "Needle: Again", mal_id: 21, year: 2009}
        ])}, catalogue([{title: "Needle", gcdId: 31, year: 1999, publisher: "A. Press"}]));
        compare(page.resultFilters, ["All formats", "Manga", "Comics"]);
        compare(page.unifiedResults.length, 3);
        checkEntry(page.topResult, "A. Writer   ·   2007", "Manga", "Open manga");
        selectFilter(page, 1);
        compare(page.unifiedResults.length, 2);
        checkEntry(page.unifiedResults[1], "2009", "Manga", "Open manga");
        selectFilter(page, 2);
        compare(page.unifiedResults.length, 1);
        checkEntry(page.topResult, "A. Press   ·   1999", "Comic", "Open comic");
        mouseClick(findChild(page, "unifiedTopAction"));
        compare(opened.gcdId, 31);
        compare(opened.title, "Needle");
        selectFilter(page, 0);
        compare(page.unifiedResults.length, 3);
    }
    function test_theatreEntriesAndStablePromotion() {
        const page = search("Theatre", "dUnE", {imdbCatalog: catalogue([
            {tt: "mini", title: "Dune", type: "mini", year: 2000, rating: 8.5, votes: 5000},
            {tt: "unrelated", title: "The Dunes", type: "movie", year: 2018, votes: 999999},
            {tt: "film", title: "Dune: Part One", type: "movie", year: 2021, rating: 8, votes: 900000, runtimeMin: 155},
            {tt: "tie", title: "Dune: Other", type: "movie", year: 2022, votes: 900000},
            {tt: "series", title: "Dune: Prophecy", type: "tvSeries", year: 2024, votes: 30000, runtimeMin: 50}
        ].map(row => Object.assign({cover: Qt.resolvedUrl("../../assets/icons/lucide/search.svg").toString()}, row)))});
        compare(page.resultFilters, ["All formats", "Movies", "Series"]);
        compare(page.unifiedResults.map(row => row.data.id), ["film", "mini", "unrelated", "tie", "series"]);
        checkEntry(page.topResult, "Movie   ·   2021   ·   2h 35m", "IMDb 8.0", "Open movie");
        page.openTop();
        compare(opened.id, "film");
        selectFilter(page, 1);
        compare(page.unifiedResults.map(row => row.data.id), ["film", "unrelated", "tie"]);
        selectFilter(page, 2);
        compare(page.unifiedResults.map(row => row.data.id), ["series", "mini"]);
        checkEntry(page.topResult, "Series   ·   2024", "", "Open series");
    }
    function test_theatreWithoutVotesKeepsExistingOrder() {
        const rows = [WorldSearch.mapTheatre({name: "Not a prefix", id: "first", type: "movie"}),
                      WorldSearch.mapTheatre({name: "Dune: Part One", id: "second", type: "movie", imdbRating: "8.0", runtime: "155 min"})];
        const entries = WorldSearch.unifiedEntries("Theatre", "Dune", rows, 0);
        compare(entries.map(row => row.data.id), ["first", "second"]);
        checkEntry(entries[1], "Movie   ·   2h 35m", "IMDb 8.0", "Open movie");
    }
    function test_biblioRowsRetainNarrowSlots() {
        const page = createTemporaryObject(biblioSearch, suite);
        page.fillAndSearch("Dune");
        tryCompare(page, "resultCount", 3);
        compare(page.results[1].aspect, 0.662);
        compare(page.results[2].aspect, 1);
        for (let i = 0; i < 2; ++i) {
            const cover = findChild(page, "unifiedRowCover_" + i);
            verify(cover && cover.visible && cover.height > 0);
            compare(cover.width, cover.height * 0.66);
        }
    }
}
