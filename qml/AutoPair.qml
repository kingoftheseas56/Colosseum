// Finds the audiobook for Read Along (Hemanth's rules, 2026-12-25): the name comes first, then several
// recordings are heard at once against the book's text, and the first to follow it is the pair.
import QtQuick

QtObject {
    id: race

    property var narration: typeof ReadAlong !== "undefined" ? ReadAlong : null
    property var streams: null
    property string book: ""             // the EPUB being paired; "" while there is no race
    property var recordings: []          // { key, files } on this device, then { key, request } to stream
    property bool searching: false       // more may still turn up
    property var isOther: name => false  // whether a file's name says that it isn't the whole book
    property var silent: ({})            // key → how often nobody answered for it
    property var out: ({})               // key → true: it is another text
    property bool heard: false           // some were listened to
    property var running: ({})           // key → its recording
    readonly property int count: Object.keys(running).length
    readonly property int atOnce: 3

    signal paired(var recording)
    // heard: some were listened to, and none follows this copy. other: some said by name that they are another text.
    signal failed(bool heard, bool other)

    // Starting again with another copy of the book reuses what was heard; stop() forgets it.
    // One that nobody answers for is asked once more, after the others; alone, it isn't worth the wait.
    function start(path) {
        clear()
        book = path
        next()
    }
    function stop() {
        clear()
        if (narration) narration.stopPairing()
    }
    function clear() {
        book = ""
        out = {}; running = {}; heard = false
        if (streams) streams.stopFinding()
    }
    function next() {
        if (!book) return
        const left = recordings.filter(row => !running[row.key] && !out[row.key])
        const tried = n => left.filter(row => (silent[row.key] || 0) === n)
        const waiting = tried(0).concat(recordings.length > 1 ? tried(1) : [])      // sort() shuffles equals
        const own = Object.values(running).concat(waiting).some(row => row.files)
        for (const row of waiting) {
            if (count >= atOnce) return
            if (own && !row.files) continue          // nothing is fetched while one on this device may fit
            running = Object.assign({}, running, { [row.key]: row })
            if (row.files) narration.pair(book, row.key, row.files)
            else streams.find(row.request)
        }
        if (!count && !searching) {
            const listened = heard, other = Object.keys(out).length > 0
            clear()
            failed(listened, other)
        }
    }
    function drop(key, other) {
        if (!running[key]) return
        const rest = Object.assign({}, running)
        delete rest[key]
        running = rest
        if (other) out[key] = true
        Qt.callLater(next)
    }
    function unavailable(key) {
        if (!running[key]) return
        silent[key] = (silent[key] || 0) + 1
        drop(key, false)
    }
    onRecordingsChanged: if (book) Qt.callLater(next)
    onSearchingChanged: if (book) Qt.callLater(next)

    property Connections finding: Connections {
        target: race.streams
        ignoreUnknownSignals: true
        function onFound(key, files, names) {
            if (!race.running[key]) return
            if (!files.length) race.unavailable(key)
            else if (names?.length && Array.from(names).every(name => race.isOther(name))) race.drop(key, true)
            else race.narration.pair(race.book, key, files)
        }
    }
    property Connections hearing: Connections {
        target: race.narration
        ignoreUnknownSignals: true
        function onPairingUnavailable(key) { race.unavailable(key) }
        function onUnpaired(key) {
            if (!race.running[key]) return
            race.heard = true
            race.drop(key, true)
        }
        function onPaired(key) {
            const won = race.running[key]
            if (!won) return
            race.book = ""                           // the winner's timing stays for the reader
            race.running = {}
            if (race.streams) race.streams.stopFinding(key)
            race.paired(won)
        }
    }
}
