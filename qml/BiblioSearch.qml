import QtQuick
import "BiblioApi.js" as BiblioApi
import "AudiobookShelfApi.js" as AudiobookShelfApi

SearchSurface {
    id: biblio

    property bool audioFirst: false
    property var bookCatalogue: typeof BiblioCatalog !== "undefined" ? BiblioCatalog : null
    property var catalogueRows: []
    property var audiobookCatalog: null
    property var audioSearchDispatcher: function (query, done) {
        return AudiobookShelfApi.search(biblio.audiobookCatalog, query, done);
    }
    readonly property int bookResultCount: bookLane.rows.length
    readonly property int audioResultCount: audioLane.rows.length
    readonly property bool audioSearching: audioLane.loading
    readonly property var audioResults: audioLane.rows

    signal bookRequested(var book)
    property Item returnFocusItem: null

    searchMode: "Biblio"
    chromeObjectNamePrefix: "biblioSearch"
    searchInputObjectName: "biblioSearchInput"
    placeholder: audioFirst ? qsTr("Search audiobooks and books…") : qsTr("Search books and audiobooks…")
    searchDispatcher: BiblioApi.search
    searchProvider: provider
    activateTopOnEnter: true
    showSearchErrorSummary: false
    unifiedLayout: true
    keepOpenOnActivation: true
    resultFilters: [qsTr("All formats"), qsTr("Ebooks"), qsTr("Audiobooks"), qsTr("On device"), qsTr("Series")]
    resultAction: qsTr("Open book")
    resultStatus: searching || resolving ? qsTr("Searching…") : searchError || (bookResultCount && !audioResultCount ? qsTr("No audiobook matches") : audioResultCount && !bookResultCount ? qsTr("No ebook matches") : "")
    topResult: results[0] || null
    property var workMatcher: typeof AudiobookRecordingMatcher !== "undefined" ? AudiobookRecordingMatcher : null
    property int inventoryRevision: 0
    readonly property var audioInventory: {
        inventoryRevision;
        const local = {};
        const downloads = typeof Audiobooks !== "undefined" ? Audiobooks : null;
        if (downloads?.downloadedAudiobooks) {
            for (const row of downloads.downloadedAudiobooks() || []) {
                if (row.pairKey && !row.missing && !row.bundle && downloads.isDownloaded(row.recordingKey || row.pairKey))
                    local[row.pairKey] = true;
            }
        }
        return local;
    }
    readonly property var inventory: {
        inventoryRevision;
        const local = {};
        for (const service of [typeof Books !== "undefined" ? Books : null, typeof BookTorrents !== "undefined" ? BookTorrents : null]) {
            if (!service?.downloadedBooks)
                continue;
            for (const row of service.downloadedBooks()) {
                if (row.author && !row.missing && BiblioApi.readableDownloadedPath(row.path))
                    local[BiblioApi.pairKey(row.title, row.author)] = true;
            }
        }
        return local;
    }

    // Remote search has only work IDs and titles. Resolve at most two
    // concurrently, leaving this provider's cached data and requests in its owner.
    property var unresolved: []
    property var pending: []
    property bool resolving: pending.length > 0 || unresolved.length > 0
    function stopDetails() {
        deferred.stop();
        unresolved = [];
        pending = [];
    }
    function resolveDetails() {
        const catalog = audiobookCatalog;
        if (!catalog || provider.currentQuery !== query.trim() || !enabled)
            return;
        const todo = unresolved.slice();
        const active = pending.slice();
        const rows = audioLane.rows.slice();
        let changed = false;
        while (active.length < 2 && todo.length)
            active.push(todo.shift());
        const waiting = [];
        for (const index of active) {
            const row = rows[index];
            if (!row)
                continue;
            const work = catalog.work(row.workId) || {};
            if (!work.id && !work.authors) {
                const state = catalog.remoteQueryState("work", [row.workId]);
                if (state?.pending)
                    waiting.push(index);
                continue;
            }
            rows[index] = AudiobookShelfApi.workCard(row, work);
            changed = true;
        }
        if (changed)
            audioLane.rows = rows;
        pending = waiting;
        unresolved = todo;
        if (waiting.length < 2 && todo.length)
            deferred.restart();
    }
    Timer {
        id: deferred
        interval: 60
        onTriggered: biblio.resolveDetails()
    }
    Connections {
        target: biblio.audiobookCatalog
        ignoreUnknownSignals: true
        function onRevisionChanged() {
            if (biblio.resolving)
                deferred.restart();
        }
        function onRequestFailed() {
            if (biblio.resolving)
                deferred.restart();
        }
    }

    function authorKey(name) {
        return String(name || "").toLowerCase().replace(/[.\s]+/g, "")
    }

    // When the author's leading result is a publisher set, use its title to
    // retrieve the corresponding volumes once, retaining the author's other hits.
    function expandSet() {
        const set = bookLane.rows[0]
        const term = provider.currentQuery
        if (!set?.seriesContents || authorKey(set.author) !== authorKey(term)) return
        const name = set.seriesContents.name
        setBooks.run(term, (_, done) => searchDispatcher(name, (rows, error) => {
            done((rows || []).filter(b => authorKey(b.author) === authorKey(set.author)
                && set.seriesContents.titles.includes(b.title.toLowerCase())), error)
        }))
        setAudio.run(term, (_, done) => audioSearchDispatcher(name, done))
    }

    function queueDetails() {
        stopDetails()
        if (!audiobookCatalog?.work || !audiobookCatalog?.remoteQueryState || audiobookCatalog.ready?.()) return
        unresolved = audioLane.rows.map((r, i) => !r.author ? i : -1).filter(i => i >= 0)
        if (resolving) deferred.restart()
    }

    // Keep the first arriving lane in place as its counterpart fills in.
    property bool firstWasAudio: false
    // Bound the wait from the first audio response, even on a slow connection.
    Timer { id: creditWindow; interval: 1000 }
    function unify(books, audio) {
        const rows = [];
        const grouped = new Map();
        function add(row, sound, index, catalogue) {
            if (!row?.title || (sound && !row.workId))
                return;
            const key = BiblioApi.pairKey(row.title, row.author);
            const known = /^[^|]+\|[^|]+$/.test(key) && !/[^\x00-\x7F]/.test(row.title + row.author);
            let item = row.author && rows.find(r => {
                if (known && r.known && r.key === key)
                    return true;
                if (r.title === row.title && r.author === row.author)
                    return true;
                return !!workMatcher && !!r.author && (sound ? !r.audio : !r.ebook) && workMatcher.matchesWork(r.title, r.author, row.title, row.author);
            });
            if (!item) {
                item = {
                    key,
                    known,
                    title: row.title,
                    author: row.author || "",
                    ebooks: [],
                    recordings: []
                };
                rows.push(item);
            }
            if (catalogue) {
                if (!item.catalogue)
                    item.catalogue = row;
            } else if (sound) {
                if (!item.audio)
                    item.audio = row;
                if (!item.recordings.some(a => a.workId === row.workId))
                    item.recordings.push(row);
            } else {
                if (!item.ebook) {
                    item.ebook = row;
                    item.bookIndex = index;
                }
                if (!item.ebooks.some(e => e.id === row.id)) item.ebooks.push(row);
            }
        }
        // A work is discovery metadata. Only an edition, recording or local
        // file can establish format availability. Preserve the local order
        // while online results fill in those details.
        catalogueRows.forEach(r => add(r, false, -1, true));
        if (firstWasAudio)
            audio.forEach(r => add(r, true));
        books.forEach((r, i) => add(r, false, i));
        if (!firstWasAudio)
            audio.forEach(r => add(r, true));
        const items = rows.map((r, position) => {
            const a = r.audio, e = r.ebook, c = r.catalogue;
            const book = Object.assign({}, e || c || {
                id: "audio:" + a.workId,
                title: a.title,
                author: a.author,
                year: a.year,
                cover: a.cover
            });
            if (c) {
                book.inventaireUri = c.inventaireUri;
                book.cover = book.cover || c.cover;
                book.year = book.year || c.year;
            }
            if (a) {
                book.audiobookWorkId = a.workId;
                book.audioCover = a.cover;
                if (r.recordings.length > 1)
                    book.searchRecordings = r.recordings;
            }
            const key = BiblioApi.pairKey(book.title, book.author);
            const localBook = !!inventory[key];
            const localAudio = !!audioInventory[key];
            const ebook = !!e || localBook;
            const audiobook = !!a || localAudio;
            const description = [localBook ? qsTr("Ebook on device") : ebook ? qsTr("Ebook") : "", localAudio ? qsTr("Audiobook on device") : audiobook ? qsTr("Audiobook") : ""].filter(Boolean).join("   ·   ");
            const entry = {
                position,
                bookIndex: r.bookIndex,
                title: book.title,
                subtitle: [book.author, book.year].filter(Boolean).join("   ·   "),
                description,
                ebook,
                audiobook,
                aspect: e || c ? 0.662 : 1,
                local: localBook || localAudio,
                cover: book.cover || a?.cover || "",
                secondaryCover: (e || c) && book.cover && a?.cover && book.cover !== a.cover ? a.cover : "",
                data: {
                    kind: "book",
                    id: e || c ? book.id || book.title : a.workId,
                    book
                }
            };
            if (r.ebooks.length > 1)
                book.searchEditions = r.ebooks;
            // Only group numbered main volumes. A prequel remains searchable
            // without becoming the default book opened by a series match.
            const numbered = (c?.bookSeries || []).filter(s => Number(s.numberText) >= 1);
            for (const membership of (numbered.length ? numbered : a?.series || [])) {
                if (!membership.name || !membership.id)
                    continue;
                if (!grouped.has(membership.id))
                    grouped.set(membership.id, {
                        membership,
                        catalogue: numbered.length > 0,
                        members: []
                    });
                grouped.get(membership.id).members.push({
                    entry,
                    number: membership.numberText || membership.number || ""
                });
            }
            return entry;
        });
        const term = query.trim().toLowerCase();
        const series = [];
        grouped.forEach(group => {
            const members = group.members.sort((a, b) => Number(a.number) - Number(b.number));
            const m = group.membership;
            // Fill only internal gaps when the named set agrees with at least
            // two catalogue anchors and all its known numbered titles.
            const set = books.find(b => b.seriesContents?.name.toLowerCase() === m.name.toLowerCase()
                && authorKey(b.author) === authorKey(members[0].entry.data.book.author))
            const titles = set?.seriesContents?.titles
            if (titles && members.length >= 2 && members.every(v =>
                    titles[Number(v.number) - 1] === v.entry.title.toLowerCase())) {
                const last = Number(members[members.length - 1].number)
                for (let n = Number(members[0].number) + 1; n < last; ++n) {
                    if (members.some(v => Number(v.number) === n)) continue
                    const candidates = items.filter(r => r.ebook && r.title.toLowerCase() === titles[n-1]
                        && authorKey(r.data.book.author) === authorKey(set.author))
                    if (candidates.length === 1) members.push({entry:candidates[0], number:String(n)})
                }
                members.sort((a,b) => Number(a.number) - Number(b.number))
            }
            const volumes = members.map(v => Object.assign({}, v.entry.data.book, {
                    volumeNumber: v.number
                }));
            const first = volumes[0];
            series.push({
                title: m.name,
                subtitle: first.author || "",
                series: true,
                covers: members.map(v => v.entry.cover).filter(Boolean),
                cover: first.cover || "",
                description: qsTr("Series"),
                actionLabel: qsTr("Open series"),
                eyebrow: qsTr("TOP MATCH    /    SERIES"),
                data: {
                    kind: "book",
                    id: "series:" + m.id,
                    book: Object.assign({}, first, {
                        seriesContext: {
                            // BiblioBook uses id to request AudioSilo volumes.
                            id: group.catalogue ? "" : m.id,
                            inventaireUri: group.catalogue ? m.id : "",
                            name: m.name,
                            volumes
                        }
                    })
                }
            });
        });
        // For namesakes use the ebook catalogue's relevance order. Adding an
        // audio credit later must not promote another author over that match.
        const exact = items.filter(r => r.title.trim().toLowerCase() === term)
        if (!resultFilter && !catalogueRows.length && bookLane.loading && !books.length && creditWindow.running
                && !exact.some(r => r.local)
                && (exact.length > 1 || (exact.length && !exact[0].data.book.author)))
            return []

        function rank(r) {
            if (r.title.trim().toLowerCase() !== term) return 0
            return r.local ? 3 : r.ebook ? 2 : 1
        }
        items.sort((a,b) => {
            const diff = rank(b) - rank(a)
            if (diff) return diff
            // Qt's JS sort can reorder equal elements on a longer result page.
            if (rank(a) === 2 && a.bookIndex !== undefined && b.bookIndex !== undefined)
                return a.bookIndex - b.bookIndex
            return a.position - b.position
        })
        if (resultFilter === 4)
            return series;
        if (resultFilter)
            return items.filter(r => resultFilter === 1 ? r.ebook : resultFilter === 2 ? r.audiobook : r.local);
        const lead = series.find(s => s.title.toLowerCase() === term)
            || series.find(s => authorKey(s.subtitle) === authorKey(term)
                && s.title.toLowerCase() === books[0]?.seriesContents?.name.toLowerCase());
        if (lead) {
            const order = lead.data.book.seriesContext.volumes.map(v => v.id);
            const ordered = order.map(id => items.find(r => r.data.book.id === id));
            const rest = items.filter(r => !ordered.includes(r)).concat(series.filter(s => s !== lead));
            if (!rest.length)
                lead.sectionLabel = qsTr("IN READING ORDER");
            return [lead].concat(ordered, rest);
        }
        return items.concat(series);
    }

    readonly property var genreTerms: [
        {
            label: qsTr("Fiction"),
            query: "fiction"
        },
        {
            label: qsTr("Mystery & Thriller"),
            query: "thriller"
        },
        {
            label: qsTr("Romance"),
            query: "romance"
        },
        {
            label: qsTr("Sci-Fi & Fantasy"),
            query: "science fiction"
        },
        {
            label: qsTr("Biography"),
            query: "biography"
        },
        {
            label: qsTr("History"),
            query: "history"
        },
        {
            label: qsTr("Nonfiction"),
            query: "nonfiction"
        },
        {
            label: qsTr("Young Adult"),
            query: "young adult"
        }
    ]
    genres: genreTerms.map(function (genre) {
        return genre.label;
    })
    genreSearchQuery: function (label) {
        return biblio.genreTerms.find(function (genre) {
            return genre.label === label;
        }).query;
    }

    onQueryChanged: {
        if (query.trim() !== provider.currentQuery) {
            catalogueRows = [];
            biblio.stopDetails();
            setBooks.reset();
            setAudio.reset();
            bookLane.reset();
            audioLane.reset();
        }
    }
    onEnabledChanged: {
        if (!enabled || !visible)
            return;
        if (resolving)
            deferred.restart();
        if (returnFocusItem && returnFocusItem.visible && returnFocusItem.enabled)
            returnFocusItem.forceActiveFocus();
        else
            focusQuery();
    }
    onItemRequested: function (data) {
        returnFocusItem = biblio.Window.activeFocusItem;
        biblio.bookRequested(data.book);
    }

    component ProviderLane: QtObject {
        id: lane
        property var rows: []
        property bool loading: false
        property string error: ""
        property var cancelRequest: null
        property int generation: 0

        function cancel() {
            ++generation;
            const request = cancelRequest;
            cancelRequest = null;
            loading = false;
            biblio.cancelHandle(request);
        }

        function reset() {
            rows = [];
            error = "";
        }

        function run(query, dispatch) {
            cancel();
            error = "";
            loading = true;
            const token = generation;
            const request = dispatch(query, function (rows, error) {
                if (token !== lane.generation || query !== biblio.query.trim())
                    return;
                if (!bookLane.rows.length && !audioLane.rows.length && rows?.length)
                    biblio.firstWasAudio = lane === audioLane;
                if (lane === audioLane && bookLane.loading && rows?.length)
                    creditWindow.restart();
                lane.rows = rows || [];
                if (lane === bookLane) biblio.expandSet()
                if (lane === audioLane || lane === setAudio) {
                    const combined = setAudio.rows.concat(audioLane.rows)
                    const seen = new Set()
                    audioLane.rows = combined.filter(r => {
                        if (seen.has(r.workId)) return false
                        seen.add(r.workId)
                        return true
                    })
                    biblio.queueDetails()
                }
                lane.error = error || "";
                lane.cancelRequest = null;
                lane.loading = false;
            });
            if (token === generation && loading)
                cancelRequest = request;
        }
    }

    ProviderLane { id: setBooks }
    ProviderLane { id: setAudio }
    ProviderLane {
        id: bookLane
    }
    ProviderLane {
        id: audioLane
    }

    QtObject {
        id: provider
        property string currentQuery: ""
        readonly property bool showSuggestions: false
        readonly property bool loading: bookLane.loading || audioLane.loading || setBooks.loading || setAudio.loading
        readonly property string error: biblio.catalogueRows.length ? "" : bookLane.error || audioLane.error
        readonly property var groups: []
        readonly property var results: biblio.unify(bookLane.rows.concat(setBooks.rows), audioLane.rows)

        function cancel() {
            creditWindow.stop();
            biblio.stopDetails();
            setBooks.cancel();
            setAudio.cancel();
            bookLane.cancel();
            audioLane.cancel();
        }

        function search(query) {
            currentQuery = query;
            biblio.catalogueRows = query.length >= 2 ? biblio.bookCatalogue?.catalogueSearch?.(query) || [] : [];
            biblio.stopDetails();
            setBooks.reset();
            setAudio.reset();
            bookLane.reset();
            audioLane.reset();
            if (query.length < 2)
                return;
            bookLane.run(query, biblio.searchDispatcher);
            audioLane.run(query, biblio.audioSearchDispatcher);
        }

        function loadMore(key) {
            if (currentQuery.length < 2 || currentQuery !== biblio.query.trim())
                return;
            if (key === "books")
                bookLane.run(currentQuery, biblio.searchDispatcher);
            else if (key === "audiobooks")
                audioLane.run(currentQuery, biblio.audioSearchDispatcher);
        }
    }
}
