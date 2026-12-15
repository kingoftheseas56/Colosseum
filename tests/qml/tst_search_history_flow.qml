import QtQuick 2.15
import QtQuick.Window 2.15
import QtTest 1.3
import "../../qml" as Colosseum
import "../../qml/BiblioApi.js" as BooksApi

TestCase {
    name: "SearchHistoryFlow"

    Window {
        id: testWindow
        width: 1280
        height: 720
        visible: true
    }

    QtObject {
        id: history
        property var entries: ({})
        signal changed(string scope)

        function scopeKey(scope) { return String(scope).trim().toLowerCase() }
        function list(scope) { return (entries[scopeKey(scope)] || []).slice(0) }
        function record(scope, query) {
            var key = scopeKey(scope)
            var q = String(query).trim()
            if (q.length < 2)
                return list(key)
            var folded = q.toLowerCase()
            var next = list(key).filter(function(item) { return item.toLowerCase() !== folded })
            next.unshift(q)
            entries[key] = next.slice(0, 6)
            changed(key)
            return list(key)
        }
        function remove(scope, query) {
            var key = scopeKey(scope)
            var folded = String(query).trim().toLowerCase()
            entries[key] = list(key).filter(function(item) { return item.toLowerCase() !== folded })
            changed(key)
            return list(key)
        }
        function clear(scope) {
            delete entries[scopeKey(scope)]
            changed(scopeKey(scope))
        }
    }

    Component {
        id: otherHistoryComponent
        QtObject {
            property var entries: ({ "tankoban": ["Fresh"] })
            signal changed(string scope)
            function list(scope) { return (entries[String(scope).trim().toLowerCase()] || []).slice(0) }
            function record(scope, query) { return list(scope) }
            function remove(scope, query) { return list(scope) }
        }
    }

    Component { id: genericSearch; Colosseum.SearchSurface {} }
    Component { id: biblioSearch; Colosseum.BiblioSearch {} }

    Component {
        id: audiobookCatalog
        QtObject {
            property bool local: true
            property int revision: 0
            property string completedQuery: ""
            property var queries: []
            signal requestFailed(string method, string reason)

            function ready() { return local }
            function search(query, limit) {
                queries = queries.concat([query])
                if (!local && query !== completedQuery) return []
                return [{ id: "dune-english", title: query }, { id: "dune-italian", title: query + " in italiano" }]
            }
            function work(id) {
                return { authors: [{ name: "Frank Herbert" }], recordings: [] }
            }
            function remoteQueryState(method, args) {
                return { pending: args[0] !== completedQuery }
            }
        }
    }

    function createGeneric(dispatcher) {
        return genericSearch.createObject(testWindow.contentItem, {
            historyStore: history,
            searchDispatcher: dispatcher,
            searchMode: "Tankoban",
            width: testWindow.width,
            height: testWindow.height
        })
    }

    function findItem(root, objectName) {
        if (root.objectName === objectName)
            return root
        for (var i = 0; i < root.children.length; ++i) {
            var found = findItem(root.children[i], objectName)
            if (found)
                return found
        }
        return null
    }

    function test_history_owner_rebind_refreshes_recent_immediately() {
        history.clear("tankoban")
        history.record("tankoban", "Old")
        var surface = createGeneric(function(mode, query, callback) { callback([]) })
        compare(surface.recent, ["Old"])
        var other = otherHistoryComponent.createObject(testWindow)
        verify(other !== null)
        surface.historyStore = other
        wait(0)
        compare(surface.recent, ["Fresh"])
        surface.destroy()
        other.destroy()
    }

    function test_provider_failure_is_not_reported_as_zero_results() {
        var surface = createGeneric(function(mode, query, callback) { callback([], "provider unavailable") })
        surface.fillAndSearch("Batman")
        wait(0)
        compare(surface.searchError, "provider unavailable")
        surface.destroy()
    }

    function test_neverReturningProviderRecordsAndReopens() {
        history.clear("tankoban")
        var neverReturns = function(mode, query, callback) { }
        var first = createGeneric(neverReturns)
        first.fillAndSearch("Offline Batman")
        compare(history.list("tankoban"), ["Offline Batman"])
        first.destroy()

        var recreated = createGeneric(neverReturns)
        compare(recreated.recent, ["Offline Batman"])
        recreated.destroy()
    }

    function test_zeroResultBiblioSearchRecordsAndRemovalSurvivesRecreation() {
        history.clear("biblio")
        var zeroResults = function(query, callback) { callback([]) }
        var first = biblioSearch.createObject(testWindow.contentItem, {
            historyStore: history,
            searchDispatcher: zeroResults,
            audioSearchDispatcher: zeroResults,
            width: testWindow.width,
            height: testWindow.height
        })
        first.fillAndSearch("Dune")
        compare(history.list("biblio"), ["Dune"])
        first.removeRecent("DUNE")
        compare(history.list("biblio"), [])
        first.destroy()

        var recreated = biblioSearch.createObject(testWindow.contentItem, {
            historyStore: history,
            searchDispatcher: zeroResults,
            audioSearchDispatcher: zeroResults,
            width: testWindow.width,
            height: testWindow.height
        })
        compare(recreated.recent, [])
        recreated.destroy()
    }

    function test_biblioRecentChipBodyAndRemoveHaveIndependentClickTargets() {
        history.clear("biblio")
        history.record("biblio", "Dune")
        var dispatches = 0
        var surface = biblioSearch.createObject(testWindow.contentItem, {
            historyStore: history,
            searchDispatcher: function(query, callback) { dispatches += 1; callback([]) },
            audioSearchDispatcher: function(query, callback) { callback([]) },
            width: testWindow.width,
            height: testWindow.height
        })
        wait(0)
        waitForRendering(surface)
        var removeTarget = findItem(surface, "searchRecentRemove")
        verify(removeTarget !== null)
        mouseClick(removeTarget, removeTarget.width / 2, removeTarget.height / 2)
        compare(history.list("biblio"), [])
        compare(dispatches, 0)
        surface.destroy()

        history.record("biblio", "Dune")
        surface = biblioSearch.createObject(testWindow.contentItem, {
            historyStore: history,
            searchDispatcher: function(query, callback) { dispatches += 1; callback([]) },
            audioSearchDispatcher: function(query, callback) { callback([]) },
            width: testWindow.width,
            height: testWindow.height
        })
        wait(0)
        waitForRendering(surface)
        var bodyTarget = findItem(surface, "searchRecentBody")
        verify(bodyTarget !== null)
        mouseClick(bodyTarget, bodyTarget.width / 2, bodyTarget.height / 2)
        compare(dispatches, 1)
        compare(history.list("biblio"), ["Dune"])
        surface.destroy()
    }

    function test_genericSearchCancelsSupersededRequestAndRejectsLateResult() {
        var callbacks = [], cancellations = 0
        var dispatcher = function(mode, query, callback) {
            callbacks.push(callback)
            return function() { cancellations += 1 }
        }
        var surface = createGeneric(dispatcher)
        surface.fillAndSearch("Batman")
        compare(callbacks.length, 1)
        surface.fillAndSearch("Dune")
        compare(cancellations, 1)
        callbacks[0]([{ title: "stale", data: { title: "stale" } }])
        compare(surface.results.length, 0)
        callbacks[1]([{ title: "fresh", data: { title: "fresh" } }])
        compare(surface.results.length, 1)
        compare(surface.results[0].title, "fresh")
        surface.destroy()
    }

    function test_searchDestructionCancelsBookAndAudioRequests() {
        var bookCallback, audioCallback, bookCancellations = 0, audioCancellations = 0
        var surface = biblioSearch.createObject(testWindow.contentItem, {
            historyStore: history,
            searchDispatcher: function(query, callback) {
                bookCallback = callback
                return function() { bookCancellations += 1 }
            },
            audioSearchDispatcher: function(query, callback) {
                audioCallback = callback
                return function() { audioCancellations += 1 }
            },
            width: testWindow.width,
            height: testWindow.height
        })
        surface.fillAndSearch("Dune")
        verify(bookCallback !== undefined)
        verify(audioCallback !== undefined)
        surface.destroy()
        wait(0)
        compare(bookCancellations, 1)
        compare(audioCancellations, 1)
    }

    function test_runtime_observability_names_and_counts_match_state() {
        history.clear("tankoban")
        history.record("tankoban", "Recent")
        var surface = createGeneric(function(mode, query, callback) {
            callback([{ title: "Batman", data: { id: "batman" } }], "")
        })
        compare(surface.objectName, "tankobanSearchSurface")
        compare(surface.recentCount, 1)
        surface.fillAndSearch("Batman")
        compare(surface.resultCount, 1)
        compare(surface.showingProviderError, false)
        compare(surface.showingNoResults, false)
        surface.destroy()

        var biblio = biblioSearch.createObject(testWindow.contentItem, {
            historyStore: history,
            searchDispatcher: function(query, callback) { callback([{ title: "Dune" }], "") },
            audioSearchDispatcher: function(query, callback) { callback([{ title: "Dune Audio" }], "") },
            width: testWindow.width,
            height: testWindow.height
        })
        compare(biblio.objectName, "biblioSearchSurface")
        verify(findItem(biblio, "biblioSearchInput") !== null)
        biblio.fillAndSearch("Dune")
        compare(biblio.bookResultCount, 1)
        compare(biblio.audioResultCount, 1)
        compare(biblio.showingProviderError, false)
        compare(biblio.showingNoResults, false)
        biblio.destroy()
    }

    function test_provider_failure_and_legitimate_empty_are_distinct() {
        var failed = createGeneric(function(mode, query, callback) {
            callback([], "provider unavailable")
        })
        failed.fillAndSearch("Batman")
        compare(failed.searchError, "provider unavailable")
        compare(failed.showingProviderError, true)
        compare(failed.showingNoResults, false)
        failed.destroy()

        var empty = createGeneric(function(mode, query, callback) { callback([], "") })
        empty.fillAndSearch("Batman")
        compare(empty.searchError, "")
        compare(empty.showingProviderError, false)
        compare(empty.showingNoResults, true)
        empty.destroy()
    }

    function test_biblio_partial_failure_keeps_healthy_lane_and_error_truth() {
        var biblio = biblioSearch.createObject(testWindow.contentItem, {
            historyStore: history,
            searchDispatcher: function(query, callback) { callback([{ title: "Dune" }], "") },
            audioSearchDispatcher: function(query, callback) { callback([], "provider unavailable") },
            width: testWindow.width,
            height: testWindow.height
        })
        biblio.fillAndSearch("Dune")
        compare(biblio.bookResultCount, 1)
        compare(biblio.audioResultCount, 0)
        compare(biblio.searchError, "provider unavailable")
        compare(biblio.showingProviderError, true)
        compare(biblio.showingNoResults, false)
        biblio.destroy()
    }

    function test_biblio_empty_audio_status_with_book_matches() {
        var surface = createTemporaryObject(biblioSearch, testWindow.contentItem, {
            historyStore: history, audioFirst: true,
            width: testWindow.width, height: testWindow.height,
            searchDispatcher: function(query, done) {
                done([{ id: 1, title: "Book One" }, { id: 2, title: "Book Two" }])
            },
            audioSearchDispatcher: function(query, done) { done([]) }
        })
        verify(surface !== null)
        surface.fillAndSearch("Dune")
        compare(surface.resultStatus, "No audiobook matches")
        compare(surface.results.length, 2)
        compare(surface.bookResultCount, 2)
    }

    function test_partial_title_loses_to_exact_title_when_audio_wins_race() {
        const surface = createTemporaryObject(biblioSearch, testWindow.contentItem, {historyStore: history})
        surface.restoreQuery("North")
        surface.firstWasAudio = true
        const rows = surface.unify([{title:"North",author:"A",id:7}],
            [{title:"The North Part One",author:"B",workId:"p"},{title:"North",author:"A",workId:"n"}])
        compare(rows[0].data.book.id, 7)
        compare(rows[0].data.book.audiobookWorkId, "n")
    }

    function test_author_series_gap_requires_consistent_publisher_order() {
        const bundle = BooksApi.fullBook({trackId:10,trackName:"The A Journey Series", artistName:"J.R. Example",
            description:"<b>RED</b><br /> <b>BLUE</b><br /> <b>GREEN</b>"})
        const surface = createTemporaryObject(biblioSearch, testWindow.contentItem, {
            historyStore:history,
            searchDispatcher:(q, done) => done(q === "A Journey"
                ? ["Red","Blue","Green"].map((title,i)=>({title,author:"J.R. Example",id:i+1})) : [bundle]),
            audioSearchDispatcher:(q, done) => done(q === "A Journey"
                ? [1,3].map(n=>({title:n===1?"Red":"Green",author:"J.R. Example",workId:"id"+n,
                    series:[{id:"journey",name:"A Journey",numberText:String(n)}]})) : [])
        })
        surface.fillAndSearch("J. R. Example")
        compare(surface.topResult.title, "A Journey")
        const volumes = surface.topResult.data.book.seriesContext.volumes
        compare(volumes.map(v=>v.title), ["Red","Blue","Green"])
        verify(!volumes[1].audiobookWorkId)
        bundle.seriesContents.titles = ["green","blue","red"]
        surface.fillAndSearch("J. R. Example")
        compare(surface.topResult.data.book.seriesContext.volumes.length, 2)
    }

    function test_biblio_namesakes_keep_book_relevance_in_either_order_data() {
        return [{tag:"books first", audio:false}, {tag:"audio first", audio:true}]
    }
    function test_biblio_namesakes_keep_book_relevance_in_either_order(data) {
        var ebooks, sound
        const surface = createTemporaryObject(biblioSearch, testWindow.contentItem, {
            historyStore: history, width: testWindow.width, height: testWindow.height,
            searchDispatcher: (query, done) => { ebooks = done },
            audioSearchDispatcher: (query, done) => { sound = done }
        })
        surface.fillAndSearch("Verity")
        const books = [{id:1,title:"Verity",author:"Colleen Hoover"}, {id:2,title:"Verity",author:"Drew Avera"}]
        const audio = [{workId:"d",title:"Verity",author:"Drew Avera"}, {workId:"c",title:"Verity"}]
        if (data.audio) {
            sound(audio)
            compare(surface.topResult, null)
            verify(surface.searching)
            ebooks(books)
        } else {
            ebooks(books)
            compare(surface.topResult.data.book.author, "Colleen Hoover")
            sound(audio)
        }
        compare(surface.topResult.data.book.author, "Colleen Hoover")
        compare(surface.results[1].data.book.audiobookWorkId, "d")
    }
    function test_biblio_ambiguous_audio_remains_available_on_slow_book_search() {
        const surface = createTemporaryObject(biblioSearch, testWindow.contentItem, {
            historyStore: history, searchDispatcher: () => {},
            audioSearchDispatcher: (q,done) => done([{workId:"x",title:q,author:"A"}, {workId:"y",title:q,author:"B"}])
        })
        surface.fillAndSearch("Verity")
        compare(surface.resultCount, 0)
        surface.resultFilter = 2
        compare(surface.resultCount, 2)
        surface.resultFilter = 0
        tryCompare(surface, "resultCount", 2, 2000)
        verify(surface.searching)
    }

    function test_biblio_unified_arrival_data() {
        return [{tag:"ebook first", audio:false}, {tag:"audio first", audio:true}]
    }
    function test_biblio_unified_arrival(data) {
        var ebooks, sound
        const surface = createTemporaryObject(biblioSearch, testWindow.contentItem, {
            historyStore: history, width: testWindow.width, height: testWindow.height,
            searchDispatcher: (query, done) => { ebooks = done },
            audioSearchDispatcher: (query, done) => { sound = done }
        })
        surface.fillAndSearch("Dune")
        const e = [{id:7,title:"Dune",author:"Frank Herbert"},{id:9,title:"Dune",author:"Someone Else"}]
        const a = [{workId:"d1",title:"Dune",author:"Frank Herbert",series:[{name:"Dune Chronicles",id:"dc",numberText:"1"}]}]
        if (data.audio) sound(a)
        else ebooks(e)
        compare(surface.results[0].title, "Dune")
        if (data.audio) ebooks(e)
        else sound(a)
        compare(surface.results.length, 3)
        compare(surface.results[0].data.book.id, 7)
        compare(surface.results[0].data.book.audiobookWorkId, "d1")
        verify(!surface.results[1].audiobook)
        surface.resultFilter = 2
        compare(surface.results.length, 1)
        surface.resultFilter = 4
        compare(surface.results[0].data.book.seriesContext.volumes[0].id, 7)
    }

    function test_biblio_enter_opens_current_match_and_restores_search_state() {
        testWindow.requestActivate()
        var bookQueries = []
        var audioQueries = []
        var surface = createTemporaryObject(biblioSearch, testWindow.contentItem, {
            historyStore: history, width: testWindow.width, height: testWindow.height,
            searchDispatcher: function(query, done) {
                bookQueries.push(query)
                done([{ id: 99, title: "Dune", author: "Frank Herbert" }])
            },
            audioSearchDispatcher: function(query, done) {
                audioQueries.push(query)
                done([{ workId: "dune", title: "Dune", author: "Frank Herbert" }])
            }
        })
        var opened = null
        surface.bookRequested.connect(function(book) { opened = book; surface.enabled = false })
        var query = findItem(surface, "biblioSearchInput")
        surface.fillAndSearch("Dune")
        query.forceActiveFocus()
        tryCompare(query, "activeFocus", true)
        keyClick(Qt.Key_Return)
        compare(opened.id, 99)
        compare(opened.author, "Frank Herbert")
        compare(surface.enabled, false)

        surface.enabled = true
        compare(surface.query, "Dune")
        compare(surface.bookResultCount, 1)
        compare(surface.audioResultCount, 1)
        tryCompare(query, "activeFocus", true)
        surface.audioFirst = true
        keyClick(Qt.Key_Return)
        compare(opened.audiobookWorkId, "dune")
        compare(opened.id, 99)
        compare(bookQueries, ["Dune"])
        compare(audioQueries, ["Dune"])
    }

    function test_biblio_cancels_stale_lanes_and_keeps_first_arrival() {
        var requests = []
        function dispatch(lane) {
            return function(query, done) {
                var request = { lane: lane, query: query, done: done, cancelled: false }
                requests.push(request)
                return function() { request.cancelled = true }
            }
        }
        var surface = createTemporaryObject(biblioSearch, testWindow.contentItem, {
            historyStore: history, audioFirst: true, width: testWindow.width, height: testWindow.height,
            searchDispatcher: dispatch("book"), audioSearchDispatcher: dispatch("audio")
        })
        surface.fillAndSearch("Du")
        surface.fillAndSearch("Dune")
        compare(requests.length, 4)
        verify(requests[0].cancelled)
        verify(requests[1].cancelled)
        requests[0].done([{ id: 1, title: "Old book" }])
        requests[1].done([{ workId: "old", title: "Old audio" }])
        compare(surface.resultCount, 0)
        requests[2].done([{ id: 2, title: "Current book" }])
        compare(surface.topResult.title, "Current book")
        compare(surface.results[0].data.book.title, "Current book")
        requests[3].done([{ workId: "current", title: "Current audio" }])
        compare(surface.topResult.title, "Current book")
        compare(surface.resultCount, 2)
    }

    function test_biblio_catalogue_result_opens_selected_audiobook_data() {
        return [
            { tag: "desktop click", width: 1280, phone: false, keyboard: false },
            { tag: "desktop Enter", width: 1280, phone: false, keyboard: true },
            { tag: "phone tap", width: 420, phone: true, keyboard: false }
        ]
    }

    function test_biblio_catalogue_result_opens_selected_audiobook(data) {
        testWindow.requestActivate()
        var catalog = createTemporaryObject(audiobookCatalog, testWindow)
        var surface = createTemporaryObject(biblioSearch, testWindow.contentItem, {
            historyStore: history, audiobookCatalog: catalog,
            searchDispatcher: function(query, callback) { callback([]) },
            androidHost: data.phone, width: data.width, height: testWindow.height
        })
        verify(surface !== null)
        var bookOpened = false
        surface.bookRequested.connect(function(book) { bookOpened = book })
        surface.fillAndSearch("Dune")
        compare(catalog.queries, ["Dune"])
        compare(surface.audioResultCount, 2)
        compare(surface.audioResults[0].author, "Frank Herbert")
        const row = findItem(surface, "searchResult_dune-italian")
        verify(row !== null)
        if (data.keyboard) {
            tryCompare(testWindow, "active", true)
            row.forceActiveFocus()
            tryCompare(row, "activeFocus", true)
            keyClick(Qt.Key_Return)
        } else {
            row.forceActiveFocus()
            waitForRendering(surface)
            if (data.phone) {
                var touch = touchEvent(row)
                touch.press(0, row, row.width / 2, row.height / 2).commit()
                touch.release(0, row, row.width / 2, row.height / 2).commit()
            } else {
                mouseClick(row, row.width / 2, row.height / 2)
            }
        }
        compare(bookOpened.audiobookWorkId, "dune-italian")
        compare(bookOpened.author, "Frank Herbert")
    }

    function test_biblio_remote_details_join_and_preserve_editions() {
        const catalog = createTemporaryObject(audiobookCatalog, testWindow, {local:false,completedQuery:"Dune"})
        const surface = createTemporaryObject(biblioSearch, testWindow.contentItem, {
            audiobookCatalog:catalog, historyStore:history,
            searchDispatcher:(q, done) => done([{id:7,title:q,author:"Frank Herbert"}]),
            audioSearchDispatcher:(q, done) => done([{workId:"a",title:q},{workId:"b",title:q}])
        })
        surface.fillAndSearch("Dune")
        tryCompare(surface, "resolving", false)
        compare(surface.resultCount, 1)
        compare(surface.results[0].data.book.id, 7)
        compare(surface.results[0].data.book.searchRecordings[1].workId, "b")
    }

    function test_biblio_catalogue_waits_for_the_current_remote_query() {
        var catalog = createTemporaryObject(audiobookCatalog, testWindow, { local: false })
        var surface = createTemporaryObject(biblioSearch, testWindow.contentItem, {
            historyStore: history, audiobookCatalog: catalog,
            searchDispatcher: function(query, callback) { callback([]) },
            width: testWindow.width, height: testWindow.height
        })
        verify(surface !== null)
        surface.fillAndSearch("Dun")
        surface.fillAndSearch("Dune")
        compare(surface.audioSearching, true)
        compare(surface.showingNoResults, false)
        catalog.completedQuery = "Dun"
        ++catalog.revision
        compare(surface.audioResultCount, 0)
        catalog.completedQuery = "Dune"
        ++catalog.revision
        compare(surface.audioSearching, false)
        compare(surface.audioResults[0].title, "Dune")
    }

    function test_null_history_owner_is_safe_and_recovers() {
        history.clear("tankoban")
        history.record("tankoban", "Back Again")
        var surface = createGeneric(function(mode, query, callback) { callback([]) })
        surface.historyStore = null
        surface.loadRecent()
        compare(surface.recent, [])
        surface.fillAndSearch("Batman")
        surface.removeRecent("Batman")
        surface.historyStore = history
        wait(0)
        compare(surface.recent, ["Back Again"])
        surface.destroy()
    }
}
