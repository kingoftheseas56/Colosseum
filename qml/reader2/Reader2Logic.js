// Reader2Logic.js — pure logic for the resume seam (TASK 6). No QML types, no
// network, no Date: just data-in / data-out, so a headless harness can prove it
// (tests/reader2_logic_harness.qml). ReaderShell.qml imports this as `L` and does
// the store I/O + timestamp stamping; this file only shapes the record.
//
// `.pragma library` = one shared, stateless singleton across every importer (no
// per-instance copy). A library JS cannot touch the QML engine's context or `Date`,
// so `updatedAt` is stamped by the CALLER and passed in via `relocated.updatedAt`.
//
// [Agent 2 (Claude), biblio]
.pragma library

// A provider URI is an access location, not the durable identity of an Android
// Vault book. Preserve desktop and non-Vault keys exactly as before.
function durableBookKey(pathKey, metadata, platform) {
    var id = metadata ? String(metadata.id || "") : ""
    return platform === "android" && id.indexOf("vault:") === 0 ? id : pathKey
}

// Derive a book format ("epub"/"mobi"/"pdf"/...) from a path or file:// URL.
function formatFromPath(p) {
    var s = String(p || "")
    var q = s.indexOf("?")          // tolerate a query on file:// URLs
    if (q >= 0) s = s.slice(0, q)
    var dot = s.lastIndexOf(".")
    var slash = Math.max(s.lastIndexOf("/"), s.lastIndexOf("\\"))
    if (dot < 0 || dot < slash) return ""
    return s.slice(dot + 1).toLowerCase()
}

// progressSaveContext(bookId, bookPath, bookMeta) → immutable ownership for one
// debounced relocation. Copy metadata NOW so a hot A → B switch cannot make A's
// pending position inherit B's identity/title before flushProgressSave() runs.
function progressSaveContext(bookId, bookPath, bookMeta) {
    var src = bookMeta || ({})
    var meta = ({})
    for (var k in src) meta[k] = src[k]
    return {
        bookId: String(bookId || ""),
        bookPath: String(bookPath || ""),
        bookMeta: meta
    }
}

// saveContextMatches(ctx, generation, routeGeneration) → true only while a
// debounced relocation still belongs to the active profile and bridge route.
// Missing/invalid tokens fail closed so a callback created before profile
// isolation cannot write after the switch.
function saveContextMatches(ctx, generation, routeGeneration) {
    if (!ctx || !Number.isFinite(Number(ctx.personalStateGeneration))) return false
    if (Number(ctx.personalStateGeneration) !== Number(generation)) return false
    if (routeGeneration !== undefined) {
        if (!Number.isFinite(Number(ctx.bridgeStateGeneration))) return false
        if (Number(ctx.bridgeStateGeneration) !== Number(routeGeneration)) return false
    }
    return true
}

// progressRecord(prev, relocated, bookPath) → the store value to SAVE.
//
// READ-MODIFY-WRITE: start from `prev` (the existing progress.json entry, or {}),
// overlay the new position from a paper `relocated` event, and PRESERVE every field
// we don't understand (bookMeta, chapter, chapterCount, bookmarks, pageHint,
// scrollFraction, ...). That keeps the entry fully readable by BOTH readers and
// loses no data — the zero-migration promise. Only locator/percent/finished (and the
// identity fields path/format/mediaType when absent) are touched.
function progressRecord(prev, relocated, bookPath) {
    var out = {}
    if (prev && typeof prev === "object")
        for (var k in prev) out[k] = prev[k]

    var r = relocated || {}

    // locator: merge the existing locator with the new position. cfi is the resume
    // anchor; href/fraction/updatedAt update only when the event carries them.
    var loc = {}
    if (out.locator && typeof out.locator === "object")
        for (var lk in out.locator) loc[lk] = out.locator[lk]
    if (r.cfi !== undefined && r.cfi !== null) loc.cfi = r.cfi
    else if (loc.cfi === undefined || loc.cfi === null) loc.cfi = ""
    if (r.href !== undefined && r.href !== null) loc.href = r.href
    if (r.fraction !== undefined && r.fraction !== null) loc.fraction = r.fraction
    if (r.updatedAt !== undefined && r.updatedAt !== null) loc.updatedAt = r.updatedAt
    if (r.chapterTitle !== undefined && r.chapterTitle !== null) loc.chapterTitle = String(r.chapterTitle)
    if (Number.isFinite(r.tocIndex)) loc.tocIndex = r.tocIndex
    out.locator = loc

    // percent (0..100 scale, same as the old reader's store) + finished flag.
    if (r.percent !== undefined && r.percent !== null) {
        out.percent = r.percent
        out.finished = r.percent >= 100
    }
    // else: keep prev.percent / prev.finished (already copied above).

    // identity fields — present so the entry is self-describing if prev lacked them.
    if (out.path === undefined || out.path === null) out.path = bookPath
    if (out.mediaType === undefined || out.mediaType === null) out.mediaType = "book"
    if (out.format === undefined || out.format === null) out.format = formatFromPath(out.path)

    return out
}

// Chapter text is supplied by the reader's relocation event, never inferred
// from the CFI or TOC ordinal. The reader store remains the exact-resume owner.
// Keep both modes in the existing book shelf. The catalogue identity stays
// inside resume.book while each mode owns its own Continue and dismissal key.
function continueBookId(ctx) {
    var m = ctx.bookMeta || {}
    var id = String(m.editionId || m.id || ctx.bookPath)
    if (!ctx.readAlongKey) return id
    return (id.indexOf("vault:") === 0 ? "vault:" : "") + "read-along:" + id
}

function progressResume(context, relocated) {
    var r = relocated || {}, ctx = context || {}
    var meta = Object.assign({}, ctx.bookMeta || {})
    // bookForRoute merges the previous Continue row into the catalogue book.
    // Do not nest that row recursively on each reopen.
    delete meta.resume
    var resume = { path: ctx.bookPath || "", book: meta }
    if (ctx.readAlongKey) {
        resume.readAlongKey = ctx.readAlongKey
        if (!meta.id) meta.id = meta.editionId || ctx.bookPath
    } else if (ctx.readAlongKey === "") {
        resume.readOnly = true
        if (r.cfi) resume.readingCfi = r.cfi
    }
    if (r.chapterTitle !== undefined && r.chapterTitle !== null)
        resume.chapterTitle = String(r.chapterTitle)
    return resume
}

// The downloader identifies this copy and the local move registry verifies the
// old path. A saved path alone is insufficient, including on another device.
function movedEditionResumePath(book, record, currentPath, downloadedPath, resolvePath) {
    var resume = record && record.resume;
    var saved = resume && resume.book;
    if (!currentPath || currentPath !== downloadedPath || !book || !book.editionId || !saved
            || saved.editionId !== book.editionId || saved.editionTransport !== book.editionTransport)
        return "";
    var oldPath = String(resume.path || "");
    return oldPath && oldPath !== currentPath && resolvePath(oldPath) === currentPath ? oldPath : "";
}

// resumeCfiOf(entry) → the CFI to open the book at ("" = open at the start).
function resumeCfiOf(entry) {
    return (entry && entry.locator && entry.locator.cfi) ? entry.locator.cfi : ""
}

// staleRelocate(eventGen, currentGen) → true when a book-scoped event belongs to a SUPERSEDED
// book open and must be ignored — the cross-book race guard. The glue stamps every book-scoped
// emit with a per-open `gen`: 'relocated', and (as of the hardening pass) 'ready', 'error',
// 'searchResults', 'footnote'. ReaderShell ADOPTS currentGen from a fresh 'ready' and drops any
// event whose gen is OLDER than the current open, so an event from book A still in flight over
// QWebChannel can't land after we've switched to book B (mis-save into B, show A's error /
// footnote / results over B).
//
// STRICTLY-OLDER (`<`), not merely different (`!==`): a 'ready' for a NEWER open (higher gen)
// must be ADOPTED, not dropped — that IS the book switch. A 'relocated' never carries a higher
// gen than currentGen (its own 'ready' set currentGen first, before init's first relocate), so
// `<` and `!==` agree for it; using `<` is what lets the SAME gate also accept a newer 'ready'.
// An event carrying no gen (undefined / non-finite — e.g. a pre-gen glue) is NEVER stale
// (defensive: never suppress a real event just because the stamp is missing).
function staleRelocate(eventGen, currentGen) {
    if (!Number.isFinite(eventGen)) return false
    return eventGen < currentGen
}

// GENERATION OWNERSHIP (re-review #2 rework): QML ISSUES the per-open gen — openAtResume bumps
// currentGen and passes it into paper.open; the glue echoes it on every book-scoped emit. QML
// therefore always knows which gen is "the open I asked for", and the old adopt-a-newer-'ready'
// rule is DEAD (a queued intermediate 'ready' from a superseded slow open could be adopted and
// re-arm bookReady mid-switch — the exact hole Codex found). The gates below all reduce to
// "does this event carry the gen I issued":

// acceptBookEvent(eventGen, currentGen, bookReady) → may a book-scoped DISPLAY/SAVE event
// ('relocated'/'footnote'/'searchResults'/'selection'/'highlightTapped') touch state?
// Accept only when the current open has reached 'ready' AND the event's gen is not from a
// superseded open. Unstamped events (no finite gen) reduce to the bookReady check alone —
// defensive (never gen-dropped), but nothing may paint before the book on screen is the one
// it's for.
function acceptBookEvent(eventGen, currentGen, bookReady) {
    return !!bookReady && !staleRelocate(eventGen, currentGen)
}

// acceptReady(eventGen, currentGen) → is this 'ready' the one the CURRENT open is waiting for?
// EXACT-MATCH, not newest-wins: currentGen is the gen QML issued for the open it asked for, so
// the only acceptable stamped 'ready' is that exact gen — an older one is a superseded open's
// queued 'ready' (drop; adopting it would re-arm bookReady mid-switch), and a newer one was
// never issued (defect — never adopt). An unstamped 'ready' (pre-gen glue / bench) is accepted
// defensively: never suppress the only signal that a book opened.
function acceptReady(eventGen, currentGen) {
    if (!Number.isFinite(eventGen)) return true
    return eventGen === currentGen
}

// errorDisposition(eventGen, currentGen, bookReady) → 'open-fail' | 'operational' | 'drop'.
//
// 'error' cannot use acceptBookEvent: a failed OPEN never reaches 'ready', so its error must
// surface precisely while bookReady is FALSE — but only the error of the open we ISSUED.
// currentGen is set at issue time (openAtResume), so:
//   • gen !== currentGen → 'drop': a superseded open's error (or a gen QML never issued) —
//     never show book A's failure over book B, in any window.
//   • gen === currentGen → this open: 'open-fail' before its 'ready' (show the failed-open
//     surface), 'operational' after (failed search/highlight — trace, don't surface).
//   • no finite gen → pre-gen/boot failure ('boot failed' carries no gen): surface pre-ready,
//     trace when a book is up.
function errorDisposition(eventGen, currentGen, bookReady) {
    if (!Number.isFinite(eventGen)) return bookReady ? "operational" : "open-fail"
    if (eventGen !== currentGen) return "drop"
    return bookReady ? "operational" : "open-fail"
}

// railState(relocated, tocLength) → the progress-rail view model for Task 7's chrome.
// Pure derivation from a relocated event; kept simple and side-effect-free.
function railState(relocated, tocLength) {
    var r = relocated || {}
    var pct = Number.isFinite(r.percent) ? r.percent : 0
    var label = ""
    var cur = r.pageInChapter, tot = r.pagesInChapter
    if (Number.isFinite(cur) && Number.isFinite(tot) && tot > 0)
        label = "Page " + cur + " of " + tot + " in chapter"
    return { fillPct: pct, label: label }
}

// ---------------------------------------------------------------------------
// TASK 7 — reveal state machine + rail ticks (pure; proven headless).
// ---------------------------------------------------------------------------

// Chrome idle timeout (ms). MANUALLY kept in lock-step with Theme.idleMs (they are two
// separate literals on purpose — a `.pragma library` can't import a QML singleton, so this
// file can't read Theme; change one, change the other). Matched to the comic reader
// (MangaReader.qml) so both readers retreat on the same 3s beat. There is
// deliberately NO pointer-move event into this reducer: the chrome wakes ONLY when you
// reach for it (cursor enters the top/bottom edge band → "enterBar"), on the book-open
// orientation beat / an explicit double-click ("wake"/"toggle"), or a panel. Body
// movement, scroll, and keys can NEVER wake it — the whole point of the naked surface.
var REVEAL_IDLE_MS = 3000

// revealReducer(state, event, nowMs) → a NEW reveal state (pure, no side effects).
//   state : { shown:bool, lastActive:ms, pinned:bool, frozen:bool }
//   events:
//     "wake"       book opened / toggle-from-hidden → show + restart the idle beat
//     "enterBar"   cursor entered the top/bottom edge band → show AND freeze (idle
//                  can't hide it while the cursor stays inside the band)
//     "exitBar"    cursor left the band → drop the freeze + restart the idle countdown
//     "tick"       time advanced → hide IFF shown, not pinned, not frozen, and idle
//                  past the timeout
//     "toggle"     double-click → hide if shown (and not pinned), else show
//     "panelOpen"  a panel opened → pin shown (idle can't hide it)
//     "panelClose" panel closed → unpin + restart the idle countdown from nowMs
//   anything else — a stray "move", a key the chrome deliberately does NOT route here,
//   or any unknown event — returns the state UNCHANGED. That is the guarantee: body
//   movement can never wake the chrome.
function revealReducer(state, event, nowMs) {
    var s = state || {}
    var shown = !!s.shown
    var lastActive = Number.isFinite(s.lastActive) ? s.lastActive : 0
    var pinned = !!s.pinned
    var frozen = !!s.frozen
    var now = Number.isFinite(nowMs) ? nowMs : 0

    switch (event) {
    case "wake":
        return { shown: true, lastActive: now, pinned: pinned, frozen: false }
    case "enterBar":
        return { shown: true, lastActive: now, pinned: pinned, frozen: true }
    case "exitBar":
        return { shown: shown, lastActive: now, pinned: pinned, frozen: false }
    case "tick":
        if (shown && !pinned && !frozen && (now - lastActive) > REVEAL_IDLE_MS)
            return { shown: false, lastActive: lastActive, pinned: pinned, frozen: frozen }
        return { shown: shown, lastActive: lastActive, pinned: pinned, frozen: frozen }
    case "toggle":
        if (shown && !pinned)
            return { shown: false, lastActive: now, pinned: pinned, frozen: false }
        return { shown: true, lastActive: now, pinned: pinned, frozen: false }
    case "panelOpen":
        return { shown: true, lastActive: now, pinned: true, frozen: frozen }
    case "panelClose":
        return { shown: shown, lastActive: now, pinned: false, frozen: frozen }
    default:
        return { shown: shown, lastActive: lastActive, pinned: pinned, frozen: frozen }
    }
}

// railTicks(toc, sections) → chapter-mark positions as fractions in (0,1), ascending.
// Prefer explicit per-entry fractions when the toc carries them; otherwise fall back to
// evenly-spaced interior marks (one between each pair of consecutive sections). Pure: no
// engine, no Date, no side effects.
//
// ALL-OR-NOTHING (the fix): the glue (paper_glue.js `ready`) attaches a start `fraction`
// per toc entry best-effort — but SOME entries can fail to resolve (an href the book
// can't map, a book that exposes no section fractions). Taking only the RESOLVED subset
// would draw a sparse/skewed rail (e.g. ticks only for the 3 of 12 chapters that mapped).
// So the real-fraction fast-path fires ONLY when EVERY entry carries a finite fraction in
// (0,1); if even one is missing/out-of-range we fall back to even spacing for the WHOLE
// set. (The glue keeps its own per-entry guard; this is the whole-set gate.)
function railTicks(toc, sections) {
    var out = []
    if (toc && toc.length) {
        var n = toc.length
        var all = []
        var everyHasFraction = true
        for (var i = 0; i < n; i++) {
            var t = toc[i]
            var f = (t && typeof t === "object") ? t.fraction : undefined
            if (Number.isFinite(f) && f > 0 && f < 1) all.push(f)
            else { everyHasFraction = false; break }   // one gap → whole set falls back
        }
        if (everyHasFraction && all.length === n) {
            all.sort(function (a, b) { return a - b })
            return all
        }
        for (var j = 1; j < n; j++) out.push(j / n)   // even interior marks by toc count
        return out
    }
    var s = (Number.isFinite(sections) && sections > 1) ? Math.floor(sections) : 0
    for (var k = 1; k < s; k++) out.push(k / s)
    return out
}

// selectionMenuPos(sel, frameW, frameH, cardW, cardH, gap, margin) → { x, y } for the
// selection menu CARD: horizontally centered on the selection and clamped inside the
// frame; placed ABOVE the selection when there's room, else BELOW (also clamped). `sel`
// is the paper's selection rect { x, y, w, h } in frame coordinates. Pure — no engine,
// no Date; the SelectionMenu binds card.x/card.y to this so the popover never spills off
// screen. (The actual on-screen feel is Hemanth's eyes-on; this just keeps it in-bounds.)
function selectionMenuPos(sel, frameW, frameH, cardW, cardH, gap, margin) {
    var s = sel || {}
    var sx = Number.isFinite(s.x) ? s.x : 0
    var sy = Number.isFinite(s.y) ? s.y : 0
    var sw = Number.isFinite(s.w) ? s.w : 0
    var sh = Number.isFinite(s.h) ? s.h : 0
    var fw = Number.isFinite(frameW) ? frameW : 0
    var fh = Number.isFinite(frameH) ? frameH : 0
    var cw = Number.isFinite(cardW) ? cardW : 0
    var ch = Number.isFinite(cardH) ? cardH : 0
    var g = Number.isFinite(gap) ? gap : 10
    var m = Number.isFinite(margin) ? margin : 8

    // horizontal: center on the selection, clamp within [m, fw - cw - m].
    var x = sx + sw / 2 - cw / 2
    var maxX = fw - cw - m
    if (maxX < m) maxX = m
    if (x < m) x = m
    else if (x > maxX) x = maxX

    // vertical: prefer above the selection; if it won't fit, drop below. Clamp either way.
    var above = sy - ch - g
    var below = sy + sh + g
    var y = (above >= m) ? above : below
    var maxY = fh - ch - m
    if (maxY < m) maxY = m
    if (y < m) y = m
    else if (y > maxY) y = maxY

    return { x: x, y: y }
}

// ---------------------------------------------------------------------------
// TASK 8 — left panel row shaping (pure; proven headless).
// ---------------------------------------------------------------------------

// tocRowState(index, currentIndex) → "read" | "current" | "unread" for a Contents
// row. Index-based (relocated carries a flat tocIndex): rows BEFORE the current one
// are dimmed as read, the current row gets the gold wash, the rest are normal. When
// the current index is unknown (< 0, e.g. before the first relocate or an href the
// engine couldn't map), every row is "unread" — no false "read" dimming.
function tocRowState(index, currentIndex) {
    var i = Number(index)
    var c = Number(currentIndex)
    if (!Number.isFinite(c) || c < 0) return "unread"
    if (i === c) return "current"
    if (i < c) return "read"
    return "unread"
}

// bookmarkRow(bm) → { id, cfi, where, snippet } display row, tolerant of BOTH the
// reader2 write shape AND the old reader's records (zero migration). The old reader
// stores { locator:{cfi,...}, label, snippet } and stamps id; ours adds a `page`.
//   cfi     : the jump target (locator.cfi, or a bare cfi field).
//   where   : the uppercase "where" line — the chapter/label.
//   snippet : the serif detail line — a real text quote if we ever capture one, else
//             the stored snippet (only when it differs from `where`, so old records
//             whose label==snippet don't render the same string twice), else a
//             "Page N" hint. May be "" → the row shows the where line alone.
function bookmarkRow(bm) {
    var b = bm || {}
    var loc = (b.locator && typeof b.locator === "object") ? b.locator : {}
    var cfi = (loc.cfi !== undefined && loc.cfi !== null) ? String(loc.cfi)
            : (b.cfi !== undefined && b.cfi !== null) ? String(b.cfi) : ""
    var where = b.label ? String(b.label)
              : b.chapterLabel ? String(b.chapterLabel)
              : b.snippet ? String(b.snippet) : ""
    var snippet = ""
    if (b.text) snippet = String(b.text)
    else if (b.snippet && String(b.snippet) !== where) snippet = String(b.snippet)
    else if (b.page) snippet = "Page " + b.page
    return { id: b.id !== undefined && b.id !== null ? String(b.id) : "",
             cfi: cfi, where: where, snippet: snippet }
}

// highlightRow(h) → { id, cfi, where, text, note, color } display row. Tolerant of
// the old annotations.json shape { id, cfi, text, color, note, chapterLabel } AND a
// `value:cfi`/`locator.cfi` variant. Highlights are CREATED in Task 9; this only
// renders + jumps to existing ones.
//   cfi   : jump target (value, else cfi, else locator.cfi).
//   where : uppercase "where" line — chapterLabel/label if present.
//   text  : the serif quote (the highlighted text).
//   note  : optional indented note.
//   color : the left edge-rule color (the highlight's own color).
function highlightRow(h) {
    var a = h || {}
    var loc = (a.locator && typeof a.locator === "object") ? a.locator : {}
    var cfi = (a.value !== undefined && a.value !== null) ? String(a.value)
            : (a.cfi !== undefined && a.cfi !== null) ? String(a.cfi)
            : (loc.cfi !== undefined && loc.cfi !== null) ? String(loc.cfi) : ""
    var where = a.chapterLabel ? String(a.chapterLabel)
              : a.label ? String(a.label) : ""
    return { id: a.id !== undefined && a.id !== null ? String(a.id) : "",
             cfi: cfi, where: where,
             text: a.text ? String(a.text) : "",
             note: a.note ? String(a.note) : "",
             color: a.color ? String(a.color) : "" }
}

// ---------------------------------------------------------------------------
// TASK 9 (the pen — Round 2) — dictionary + footnote text shaping (pure; headless).
// ---------------------------------------------------------------------------

// stripTags(html) → plain text: drop tags, decode the handful of entities that show up
// in Wiktionary definitions / footnote fragments, collapse whitespace. Pure — no DOM
// (this runs in a .pragma library, where there is no `document`), so the DictCard and
// FootnoteCard get clean strings without parsing HTML in QML.
function stripTags(html) {
    var s = String(html === undefined || html === null ? "" : html)
    // Drop <style>/<script> blocks ENTIRELY (tag AND content) first — Wiktionary
    // definitions embed a <style>.mw-parser-output .defdate{font-size:smaller}</style>,
    // and a bare tag-strip removes the tags but leaves the CSS rules as visible text.
    s = s.replace(/<style\b[^>]*>[\s\S]*?<\/style>/gi, " ")
    s = s.replace(/<script\b[^>]*>[\s\S]*?<\/script>/gi, " ")
    s = s.replace(/<[^>]*>/g, " ")           // drop every remaining tag
    s = s.replace(/&nbsp;/g, " ")
         .replace(/&lt;/g, "<")
         .replace(/&gt;/g, ">")
         .replace(/&quot;/g, '"')
         .replace(/&#39;/g, "'")
         .replace(/&apos;/g, "'")
    s = s.replace(/&#(\d+);/g, function (_, n) { return String.fromCharCode(parseInt(n, 10)) })
    s = s.replace(/&amp;/g, "&")              // last: so "&amp;lt;" → "&lt;" not "<"
    s = s.replace(/\s+/g, " ").trim()
    // A tag became a space, so text like "word</a>." collapses to "word ." — drop the space
    // that now sits before closing punctuation so definitions/footnotes read clean.
    s = s.replace(/\s+([.,;:!?)\]}])/g, "$1")
    return s
}

// firstWord(text) → the word to define. Wiktionary's REST definition endpoint is
// single-word, so a multi-word selection defines its FIRST token. Trims, takes the first
// whitespace-delimited token, and strips surrounding punctuation/quotes while keeping
// internal apostrophes/hyphens (don't, well-being). Pure; ASCII-punctuation only (V4's
// regex has no reliable \p{L} unicode classes).
function firstWord(text) {
    var s = String(text === undefined || text === null ? "" : text).trim()
    if (!s) return ""
    var tok = s.split(/\s+/)[0]
    tok = tok.replace(/^[\"'“”‘’(\[{.,;:!?¿¡…—–\-]+/, "")
             .replace(/[\"'“”‘’)\]}.,;:!?…—–\-]+$/, "")
    return tok
}

// dictParse(json) → normalized definition entries from Wiktionary REST JSON. The endpoint
// returns { "en": [ { partOfSpeech, definitions:[{definition, ...}, ...] }, ... ], ... };
// we read the English ("en") entries only, strip HTML from each definition string, and
// drop empties. Tolerant of a JSON STRING (dictResult hands the raw body across the seam)
// or an already-parsed object. Returns [] on bad/empty input → the DictCard shows its
// "no definition" state. Pure.
function dictParse(json) {
    var data = json
    if (typeof json === "string") {
        try { data = JSON.parse(json) } catch (e) { return [] }
    }
    if (!data || typeof data !== "object") return []
    var en = data.en
    if (!Array.isArray(en)) return []
    var out = []
    for (var i = 0; i < en.length; i++) {
        var entry = en[i] || {}
        var defs = Array.isArray(entry.definitions) ? entry.definitions : []
        var cleaned = []
        for (var j = 0; j < defs.length; j++) {
            var d = defs[j] || {}
            var txt = stripTags(d.definition)
            if (txt) cleaned.push(txt)
        }
        if (cleaned.length)
            out.push({ partOfSpeech: entry.partOfSpeech ? String(entry.partOfSpeech) : "",
                       definitions: cleaned })
    }
    return out
}

// authorText(metadata) → a display author string from publication metadata, whose
// `author` field may be a plain string, an array of strings, or an array/one of
// { name } objects. Pure normalizer so the chrome shows one clean line.
function authorText(metadata) {
    var a = metadata && metadata.author
    if (!a) return ""
    function nameOf(x) {
        if (!x) return ""
        if (typeof x === "string") return x
        if (typeof x === "object" && x.name) return String(x.name)
        return String(x)
    }
    if (Array.isArray(a)) {
        var parts = []
        for (var i = 0; i < a.length; i++) { var nm = nameOf(a[i]); if (nm) parts.push(nm) }
        return parts.join(", ")
    }
    return nameOf(a)
}

// ---------------------------------------------------------------------------
// TASK 10 — appearance model (pure; proven headless).
//
// The APPEARANCE panel (right glass column) is a set of pure knobs over the paper:
// theme swatch / typeface / size / line-spacing / margins / justify, plus the reading
// ruler's CONTROLS (the overlay itself is Task 11). This block holds ALL of it as
// data-in/data-out so ReaderShell can persist it (settings.json → `reader2` sub-object)
// and hand the glue a payload without any QML/Date in the way.
// ---------------------------------------------------------------------------

function clamp_(v, lo, hi) {
    var n = Number(v)
    if (!Number.isFinite(n)) return lo
    return n < lo ? lo : (n > hi ? hi : n)
}

// appearanceDefaults() → the ratified default reader2 appearance (PARITY 2026-07-24:
// full Reader-1 control set; sizePct replaces sizePx — 100% == the old 18px look).
function appearanceDefaults() {
    return {
        theme: "night", font: "literata", sizePct: 100, fontWeight: 400,
        lineHeight: 1.6, marginPx: 72, justify: true, flow: "paginated",
        wordSpacing: 0, letterSpacing: 0, paraSpacing: 0, paraIndent: "book",
        maxLineWidthPx: 960, hyphens: false, columns: "single",
        customPage: "#111214", customInk: "#c9c5bc", customCss: "",
        // GLOBAL keys (reading habits, never per-book): images-in-dark + ruler + read-along.
        invertImages: true,
        rulerOn: false, rulerHeightPx: 92, rulerDimPct: 42, rulerYPct: 40,
        readAlong: readAlongDefaults()
    }
}

// themeColors(name) → { bg, fg } for a theme swatch (the four from the mock). Unknown
// names fall back to Night so the paper never renders on a broken/absent theme.
function themeColors(name) {
    switch (String(name || "").toLowerCase()) {
    case "paper": return { bg: "#e9e4d8", fg: "#3a362c" }
    case "sepia": return { bg: "#e5d5b8", fg: "#4a3f2c" }
    case "slate": return { bg: "#232830", fg: "#c6cdd8" }
    case "night": return { bg: "#111013", fg: "#eee9de" }
    case "contrast": return { bg: "#000000", fg: "#ffffff" }
    default: return { bg: "#111013", fg: "#eee9de" }
    }
}

// appearanceThemeColors(a) → the { bg, fg } this appearance renders with — custom-aware
// (the Custom theme's colours live in the appearance, not the name table).
function appearanceThemeColors(a) {
    var s = a || {}
    if (String(s.theme).toLowerCase() === "custom")
        return { bg: s.customPage || "#111214", fg: s.customInk || "#c9c5bc" }
    return themeColors(s.theme)
}

// isDarkHex(hex) → perceived-dark judgment (Reader 1's formula: weighted luminance < 128).
function isDarkHex(hex) {
    var h = String(hex || "").replace("#", "")
    if (h.length === 3) h = h[0] + h[0] + h[1] + h[1] + h[2] + h[2]
    if (h.length !== 6) return true
    var r = parseInt(h.slice(0, 2), 16), g = parseInt(h.slice(2, 4), 16), b = parseInt(h.slice(4, 6), 16)
    return (0.299 * r + 0.587 * g + 0.114 * b) < 128
}

// isDarkAppearance(a) → drives image inversion + the invert toggle's visibility. Named
// dark themes are dark; Custom is judged by its page colour.
function isDarkAppearance(a) {
    var t = String((a || {}).theme || "").toLowerCase()
    if (t === "custom") return isDarkHex((a || {}).customPage || "#111214")
    return t === "slate" || t === "night" || t === "contrast"
}

// contrastRatio(hex1, hex2) → WCAG ratio (1..21) for the custom-colour low-contrast hint.
function contrastRatio(hex1, hex2) {
    function lum(hex) {
        var h = String(hex || "").replace("#", "")
        if (h.length === 3) h = h[0] + h[0] + h[1] + h[1] + h[2] + h[2]
        if (h.length !== 6) return 0
        function ch(i) {
            var c = parseInt(h.slice(i, i + 2), 16) / 255
            return c <= 0.03928 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * ch(0) + 0.7152 * ch(2) + 0.0722 * ch(4)
    }
    var a = lum(hex1), b = lum(hex2)
    var hi = Math.max(a, b), lo = Math.min(a, b)
    return (hi + 0.05) / (lo + 0.05)
}

// hslToHex(h, s, l) / hexToHsl(hex) → the custom-colour sliders' unit conversions
// (h 0..360, s/l 0..100).
function hslToHex(h, s, l) {
    h = ((Number(h) % 360) + 360) % 360; s = clamp_(s, 0, 100) / 100; l = clamp_(l, 0, 100) / 100
    var c = (1 - Math.abs(2 * l - 1)) * s
    var x = c * (1 - Math.abs(((h / 60) % 2) - 1))
    var m = l - c / 2
    var r = 0, g = 0, b = 0
    if (h < 60) { r = c; g = x } else if (h < 120) { r = x; g = c }
    else if (h < 180) { g = c; b = x } else if (h < 240) { g = x; b = c }
    else if (h < 300) { r = x; b = c } else { r = c; b = x }
    function hex2(v) { var n = Math.round((v + m) * 255); return (n < 16 ? "0" : "") + n.toString(16) }
    return "#" + hex2(r) + hex2(g) + hex2(b)
}
function hexToHsl(hex) {
    var h6 = String(hex || "").replace("#", "")
    if (h6.length === 3) h6 = h6[0] + h6[0] + h6[1] + h6[1] + h6[2] + h6[2]
    if (h6.length !== 6) return { h: 0, s: 0, l: 50 }
    var r = parseInt(h6.slice(0, 2), 16) / 255, g = parseInt(h6.slice(2, 4), 16) / 255, b = parseInt(h6.slice(4, 6), 16) / 255
    var max = Math.max(r, g, b), min = Math.min(r, g, b), d = max - min
    var l = (max + min) / 2
    var s = d === 0 ? 0 : d / (1 - Math.abs(2 * l - 1))
    var h = 0
    if (d !== 0) {
        if (max === r) h = 60 * (((g - b) / d) % 6)
        else if (max === g) h = 60 * ((b - r) / d + 2)
        else h = 60 * ((r - g) / d + 4)
    }
    if (h < 0) h += 360
    return { h: Math.round(h), s: Math.round(s * 100), l: Math.round(l * 100) }
}

// fontFamilyFor(name) → the CSS family the glue applies. 'book' = publisher default,
// 'system' = system-ui; a real family name (Literata/Fraunces/Inter) is applied by the
// glue as `* { font-family: NAME !important }` (the paper resolves it via an @font-face).
function fontFamilyFor(name) {
    switch (String(name || "").toLowerCase()) {
    case "literata": return "Literata"
    case "fraunces": return "Fraunces"
    case "inter": return "Inter"
    case "system": return "system"
    case "book": return "book"
    default: return "book"
    }
}

// appearanceToPaper(settings) → the glue payload the paper's setAppearance() takes.
// Every field is normalized/CLAMPED here so a bad stored value can never break the paper:
// sizePct 50..300 (→ px 9..54, 100% == 18px), weight snapped to the 100 step, spacings to
// their rem ranges, enums to their known values. The ruler + readAlong fields are
// intentionally NOT part of this payload — they drive native overlays, not the paper.
// The saved size is the reader's preference at full width. Recompute from
// that baseline on rotation so the same book never accumulates size changes.
function readAlongSize(size, width) {
    var base = width > 0 ? clamp_(Math.round(18 + (width - 360) / 72), 17, 24) : 24
    return Math.round((size || 24) * base / 24)
}

function appearanceToPaper(settings, readAndListen, cinema, viewportWidth) {
    if (readAndListen && cinema) {
        var prefs = readAlongFrom(settings)
        var stock = narrationStock(prefs.paper)
        var page = appearanceToPaper({justify:false, paraIndent:"indent", lineHeight:1.73,
            wordSpacing:0.24, marginPx:72, maxLineWidthPx:33 * prefs.size, invertImages:false})
        page.cinema = true
        page.flow = "scrolled"
        page.isDark = stock.dark
        page.stock = prefs.paper
        page.theme = {bg:stock.bg, fg:stock.fg}
        page.font = prefs.typeface === "Literata" ? "Literata, Georgia, serif" : "Georgia, Literata, serif"
        page.sizePx = readAlongSize(prefs.size, viewportWidth)
        return page
    }
    var s = settings || {}
    var pct = Number.isFinite(s.sizePct) ? clamp_(s.sizePct, 50, 300)
            : Number.isFinite(s.sizePx) ? clamp_((s.sizePx / 18) * 100, 50, 300) : 100
    var indent = (s.paraIndent === "none" || s.paraIndent === "indent") ? s.paraIndent : "book"
    var cols = s.columns === "spread" ? "spread" : "single"
    // The outer clamp_ on sizePx/fontWeight is defensive insurance: the inner clamp already
    // bounds the range, so it's a no-op today — kept so a future range-constant edit can't leak.
    return {
        cinema: false,
        theme: appearanceThemeColors(s),
        font: fontFamilyFor(s.font),
        sizePx: clamp_(Math.round(18 * pct / 100), 9, 54),
        fontWeight: clamp_(Math.round(clamp_(s.fontWeight === undefined ? 400 : s.fontWeight, 100, 900) / 100) * 100, 100, 900),
        lineHeight: clamp_(s.lineHeight === undefined ? 1.6 : s.lineHeight, 1.0, 2.2),
        marginPx: clamp_(s.marginPx === undefined ? 72 : s.marginPx, 24, 160),
        justify: s.justify === undefined ? true : !!s.justify,
        flow: s.flow === "scrolled" ? "scrolled" : "paginated",
        // Wide is a temporary floor. Never write it into the book's appearance.
        wordSpacing: clamp_(s.wordSpacing === undefined ? 0 : s.wordSpacing, readAndListen ? 0.24 : 0, 1),
        letterSpacing: clamp_(s.letterSpacing === undefined ? 0 : s.letterSpacing, 0, 0.5),
        paraSpacing: clamp_(s.paraSpacing === undefined ? 0 : s.paraSpacing, 0, 2),
        paraIndent: indent,
        maxLineWidthPx: clamp_(s.maxLineWidthPx === undefined ? 960 : s.maxLineWidthPx, 400, 1600),
        hyphens: !!s.hyphens,
        columns: cols,
        customCss: String(s.customCss || ""),
        invertImages: s.invertImages === undefined ? true : !!s.invertImages,
        isDark: isDarkAppearance(s)
    }
}

// mergeAppearance(prev, patch) → a NEW settings object (prev overlaid by patch), so a
// single control change is a pure update that keeps every other field intact.
function mergeAppearance(prev, patch) {
    var out = {}
    if (prev && typeof prev === "object") for (var k in prev) out[k] = prev[k]
    if (patch && typeof patch === "object") for (var p in patch) out[p] = patch[p]
    return out
}

// migrateAppearance(a) → a full appearance from a possibly-legacy object: new keys are
// filled from defaults, a legacy sizePx (no sizePct) converts losslessly (18px == 100%,
// quantized to the 5% step), and sizePx is dropped from the result.
function migrateAppearance(a) {
    var out = mergeAppearance(appearanceDefaults(), a || {})
    if (a && Number.isFinite(a.sizePx) && !(a && Number.isFinite(a.sizePct)))
        out.sizePct = clamp_(Math.round((a.sizePx / 18) * 100 / 5) * 5, 50, 300)
    delete out.sizePx
    return out
}

// appearanceStore(settingsAll) → the normalized { defaults, books } store from the WHOLE
// settings.json object. Three births: fresh (no reader2), legacy flat (reader2 IS an
// appearance — migrate it into defaults), and the new shape (normalize defaults, keep books).
// The legacy old-old-reader flat `theme` courtesy-seed is preserved from initialAppearance.
function appearanceStore(settingsAll) {
    var s = settingsAll || {}
    var r2 = s.reader2
    if (r2 && typeof r2 === "object" && r2.defaults && typeof r2.defaults === "object") {
        var books = {}
        if (r2.books && typeof r2.books === "object")
            for (var b in r2.books) books[b] = r2.books[b]
        return { defaults: migrateAppearance(r2.defaults), books: books }
    }
    if (r2 && typeof r2 === "object")
        return { defaults: migrateAppearance(r2), books: {} }
    var known = { paper: 1, sepia: 1, slate: 1, night: 1 }
    if (s.theme && known[String(s.theme).toLowerCase()])
        return { defaults: migrateAppearance({ theme: String(s.theme).toLowerCase() }), books: {} }
    return { defaults: appearanceDefaults(), books: {} }
}

// effectiveAppearance(store, bookId) → what this book actually renders with: the defaults
// overlaid by the book's sparse patch (absent/empty patch == the defaults).
function effectiveAppearance(store, bookId) {
    var st = store || { defaults: appearanceDefaults(), books: {} }
    var patch = (bookId && st.books && st.books[bookId]) ? st.books[bookId] : {}
    return mergeAppearance(st.defaults, patch)
}

// GLOBAL appearance keys — reading habits, not book traits: edits write to defaults, never
// into a per-book patch.
var GLOBAL_APPEARANCE_KEYS_ = {
    invertImages: 1, rulerOn: 1, rulerHeightPx: 1, rulerDimPct: 1, rulerYPct: 1, readAlong: 1
}
function isGlobalAppearanceKey(key) { return !!GLOBAL_APPEARANCE_KEYS_[String(key)] }

// applyStorePatch(store, bookId, key, value) → a NEW store with one edit applied to the
// right tier (pure — no mutation of the input).
function applyStorePatch(store, bookId, key, value) {
    var st = store || { defaults: appearanceDefaults(), books: {} }
    var out = { defaults: mergeAppearance(st.defaults, {}), books: {} }
    for (var b in (st.books || {})) out.books[b] = mergeAppearance(st.books[b], {})
    if (isGlobalAppearanceKey(key) || !bookId) {
        out.defaults[key] = value
    } else {
        if (!out.books[bookId]) out.books[bookId] = {}
        out.books[bookId][key] = value
    }
    return out
}

// useAsDefaultStore(store, bookId) → this book's effective appearance becomes the global
// default; its own patch clears (it now IS the default). Other books keep their tuning.
function useAsDefaultStore(store, bookId) {
    var st = store || { defaults: appearanceDefaults(), books: {} }
    var out = { defaults: effectiveAppearance(st, bookId), books: {} }
    for (var b in (st.books || {})) if (b !== bookId) out.books[b] = mergeAppearance(st.books[b], {})
    return out
}

// resetBookStore(store, bookId) → drop this book's patch; it falls back to the defaults.
function resetBookStore(store, bookId) {
    var st = store || { defaults: appearanceDefaults(), books: {} }
    var out = { defaults: mergeAppearance(st.defaults, {}), books: {} }
    for (var b in (st.books || {})) if (b !== bookId) out.books[b] = mergeAppearance(st.books[b], {})
    return out
}

// initialAppearance(settings) → KEPT for existing callers/tests: the defaults-tier
// appearance the store yields for this settings object (legacy flat reader2 included).
function initialAppearance(settings) {
    return effectiveAppearance(appearanceStore(settings), "")
}

// ---------------------------------------------------------------------------
// TASK 11 — search-row shaping + reading-ruler geometry (pure; proven headless).
// ---------------------------------------------------------------------------

// escapeHtml_(s) → HTML-safe text so an excerpt piece can be dropped into a StyledText
// string without a stray '<' or '&' breaking the markup. Order matters: '&' first.
function escapeHtml_(s) {
    return String(s === undefined || s === null ? "" : s)
        .replace(/&/g, "&amp;")
        .replace(/</g, "&lt;")
        .replace(/>/g, "&gt;")
        .replace(/"/g, "&quot;")
}

// searchExcerpt(excerpt) → normalized { pre, match, post } strings. The glue passes the
// publication excerpt shape { pre, match, post }; tolerate a missing/partial object or a bare
// string (older shape) by putting the whole string in `match` so it still renders.
function searchExcerpt(excerpt) {
    var e = excerpt
    if (e && typeof e === "object")
        return { pre: String(e.pre || ""), match: String(e.match || ""), post: String(e.post || "") }
    return { pre: "", match: String(e === undefined || e === null ? "" : e), post: "" }
}

// searchRowStyled(excerpt, goldHex) → a StyledText string: pre + the matched substring in
// GOLD + post, every piece HTML-escaped. The accent color is PASSED IN from QML (Theme.gold)
// so the gold token stays in QML, not hard-coded here. Pure — no engine, no DOM.
function searchRowStyled(excerpt, goldHex) {
    var e = searchExcerpt(excerpt)
    var g = String(goldHex === undefined || goldHex === null ? "#F0C24A" : goldHex)
    return escapeHtml_(e.pre)
         + '<font color="' + g + '">' + escapeHtml_(e.match) + '</font>'
         + escapeHtml_(e.post)
}

// searchCountText(count, capped) → the sheet's result-count label. Capped searches show
// "300+ results" (we stopped collecting at the cap), else "N result(s)". Pure.
function searchCountText(count, capped) {
    var n = Number.isFinite(count) ? count : 0
    if (capped) return n + "+ results"
    return n + (n === 1 ? " result" : " results")
}

// rulerGeometry(yPct, heightPx, overlayH) → the reading-ruler band + scrim layout, in px.
// The band is a horizontal focus stripe of height `heightPx` whose TOP sits at yPct% down
// the overlay (matching the mock's `.ruler{top:41%}`); the dimmed scrims fill everything
// above and below it. The band is CLAMPED to stay fully on-screen (so a yPct near 100 or a
// tall band never runs off the bottom). Pure — the RulerOverlay binds Rectangles to this.
//   returns { bandTop, bandHeight, topScrimH, botScrimH }
function rulerGeometry(yPct, heightPx, overlayH) {
    var H = Number.isFinite(overlayH) && overlayH > 0 ? overlayH : 0
    var bh = clamp_(heightPx, 0, H)
    var y = clamp_(yPct, 0, 100)
    var top = (y / 100) * H
    if (top + bh > H) top = H - bh    // keep the band fully on-screen
    if (top < 0) top = 0
    var botTop = top + bh
    return { bandTop: top, bandHeight: bh, topScrimH: top, botScrimH: H - botTop }
}

// ---------------------------------------------------------------------------
// TASK 13 — read-along chapter matching (pure; proven headless).
//
// The reader's Audio tab keeps a paired audiobook in step with the page. When
// "Follow my reading" is on, every page turn asks: which AUDIOBOOK chapter matches
// the BOOK chapter I'm now in? chapterFor answers it with ORIGINAL 3-tier matching
// (title / roman / proportional) written for reader2 — inspired by the pairing concept,
// NOT ported: TB-Max had only a manual chapter dropdown + a naive ordinal, no title or
// roman-numeral matching and no proportional fallback. The three tiers:
//   (1) title match  — normalize both titles and pair by text, else by a shared
//        leading chapter NUMBER (so book "Chapter 3" ↔ audio "3. The Spouter-Inn");
//   (2) ordinal      — book chapter N → audio chapter N, when that index exists;
//   (3) proportional — bookTocIndex/bookToc.length scaled onto audioChapters.length,
//        the safety net when the counts differ (a book with more chapters than the
//        audiobook has files/chapters).
// Returns -1 when there is nothing to sync to (no audio chapters) or the book
// chapter is unknown (index < 0). PURE — no Date, no QML, no DOM.
// ---------------------------------------------------------------------------

var ROMAN_ = { i: 1, v: 5, x: 10, l: 50, c: 100, d: 500, m: 1000 }

// romanToArabic_("iv") → 4, or NaN for a non-roman token. Lowercase, subtractive.
function romanToArabic_(s) {
    var t = String(s || "").toLowerCase()
    if (!t || !/^[ivxlcdm]+$/.test(t)) return NaN
    var total = 0, prev = 0
    for (var k = t.length - 1; k >= 0; k--) {
        var v = ROMAN_[t[k]]
        if (!v) return NaN
        if (v < prev) total -= v
        else { total += v; prev = v }
    }
    return total
}

// chapterLabelOf_(entry) → the display title of a toc/chapter entry, tolerating a
// bare string OR an object with .label / .title (book toc uses label; the audiobook
// session's chapterModel uses label too).
function chapterLabelOf_(x) {
    if (x === undefined || x === null) return ""
    if (typeof x === "string") return x
    if (typeof x === "object") return String(x.label || x.title || "")
    return String(x)
}

// chapterKey_(title) → { text, num }. text = the fully normalized comparable string
// (lowercase, a leading section word dropped, punctuation → spaces, whitespace
// collapsed); num = the chapter's leading number as an integer (arabic digits, or a
// leading roman numeral), or NaN when the title carries no leading number.
function chapterKey_(title) {
    var s = String(title === undefined || title === null ? "" : title).toLowerCase().trim()
    // drop a single leading section word ("chapter"/"ch."/"part"/"book"/"section").
    s = s.replace(/^(chapters?|chapitre|ch\.?|parts?|books?|sections?)\s+/, "")
    var text = s.replace(/[^a-z0-9]+/g, " ").replace(/\s+/g, " ").trim()
    var num = NaN
    var mNum = text.match(/^(\d+)\b/)
    if (mNum) num = parseInt(mNum[1], 10)
    else {
        var mRom = text.match(/^([ivxlcdm]+)\b/)
        if (mRom) num = romanToArabic_(mRom[1])
    }
    return { text: text, num: num }
}

// chapterFor(bookTocIndex, bookToc, audioChapters) → the best-matching audiobook
// chapter index (see the block header for the three tiers). Pure.
function chapterFor(bookTocIndex, bookToc, audioChapters) {
    var audio = (audioChapters && audioChapters.length) ? audioChapters : []
    var toc = (bookToc && bookToc.length) ? bookToc : []
    var n = audio.length
    if (n === 0) return -1                                  // nothing to sync to
    var i = Number(bookTocIndex)
    if (!Number.isFinite(i) || i < 0) return -1            // unknown book chapter

    // precompute the audio chapter keys once.
    var akeys = []
    for (var a = 0; a < n; a++) akeys.push(chapterKey_(chapterLabelOf_(audio[a])))

    // (1) title match — by normalized text first, then by a shared leading number.
    if (i < toc.length) {
        var bk = chapterKey_(chapterLabelOf_(toc[i]))
        if (bk.text) {
            for (var t1 = 0; t1 < n; t1++)
                if (akeys[t1].text && akeys[t1].text === bk.text) return t1
        }
        if (Number.isFinite(bk.num)) {
            for (var t2 = 0; t2 < n; t2++)
                if (akeys[t2].num === bk.num) return t2
        }
    }

    // (2) ordinal — same position, when the audiobook has a chapter there.
    if (i < n) return i

    // (3) proportional — the book ran past the audiobook's chapter count.
    var len = toc.length > 0 ? toc.length : (i + 1)
    var idx = Math.floor(i / len * n)
    if (idx < 0) idx = 0
    if (idx >= n) idx = n - 1
    return idx
}

// audiobookMetaLine(chapterCount, totalSeconds) → the card's subtitle. Always names
// the chapter count; prepends an "N h MM m" (or "MM min") duration ONLY when a real
// total is known (a single-file m4b exposes it; a multi-file set does not until every
// file is probed, so we honestly omit it). Pure — the seconds come from the session.
function audiobookMetaLine(chapterCount, totalSeconds) {
    var c = Number(chapterCount)
    if (!Number.isFinite(c) || c < 0) c = 0
    var chapters = c + (c === 1 ? " chapter" : " chapters")
    var t = Number(totalSeconds)
    if (!Number.isFinite(t) || t <= 0) return chapters
    var mins = Math.floor(t / 60)
    var h = Math.floor(mins / 60)
    var m = mins % 60
    var dur = h > 0 ? (h + " h " + (m < 10 ? "0" : "") + m + " m") : (m + " min")
    return dur + " · " + chapters
}

// audiobookTimeLine(chapterLabel, positionSec, durationSec) → the transport's info
// line: "<chapter> · MM:SS / MM:SS". Omits the times until a duration is known, and
// the chapter label when empty. Pure (its own hh:mm:ss formatter; no Date).
function fmtClock_(sec) {
    var t = Math.max(0, Math.floor(Number(sec) || 0))
    var h = Math.floor(t / 3600), m = Math.floor((t % 3600) / 60), s = t % 60
    function pad(x) { return (x < 10 ? "0" : "") + x }
    return (h > 0 ? (h + ":" + pad(m)) : m) + ":" + pad(s)
}
function audiobookTimeLine(chapterLabel, positionSec, durationSec) {
    var label = String(chapterLabel === undefined || chapterLabel === null ? "" : chapterLabel).trim()
    var d = Number(durationSec)
    var times = (Number.isFinite(d) && d > 0)
        ? (fmtClock_(positionSec) + " / " + fmtClock_(durationSec)) : ""
    if (label && times) return label + " · " + times
    return label || times
}

// speedLabel(rate) → the speed pill text, e.g. 1 → "1.0×", 1.25 → "1.25×". Trims a
// trailing zero on the hundredths so 1.50 reads "1.5×" but 1.0 keeps one decimal. Pure.
function speedLabel(rate) {
    var r = Number(rate)
    if (!Number.isFinite(r) || r <= 0) r = 1
    var s = r.toFixed(2)
    s = s.replace(/(\.\d)0$/, "$1")   // 1.50 -> 1.5, but 1.00 -> 1.0
    return s + "×"
}

// ---------------------------------------------------------------------------
// TASK 6 — audiobook↔EPUB read-along WIRING decisions (pure; proven headless).
//
// ReaderShell can't be instantiated offscreen (it needs the WebEngine paper + a dozen
// context singletons), so EVERY read-along decision lives here as data-in / data-out and
// ReaderShell's handlers are thin callers. The surviving pure decisions live under the
// consolidated tests/reader2_logic_harness.qml gate; the old dedicated read-along fixture
// was intentionally removed with the guided-reading revert. When the native
// `ReadAlong`/`AudioTextAlignment` context props are ABSENT the reader is DORMANT — every
// function here has a dormant answer (a plain audio seek), so nothing read-along fires.
// ---------------------------------------------------------------------------

// The three read-along modes (Tankoban-Max parity). Sentence + Word is the ratified default.
function readAlongModeValid_(mode) {
    return mode === "sentence" || mode === "word" || mode === "sentenceWord"
}
// Read Along papers: the plain pair, Reader 4's two stocks, then the photographed Paper Collection.
var readAlongPapers = ["parchment", "glossy", "black", "white", "papyrus", "vellum", "washi", "laid", "wove",
                       "cream-book", "bible", "newsprint", "pulp", "midnight", "obsidian"]
var readAlongPaperNames = ["Parchment", "Glossy", "Night", "Day", "Papyrus", "Vellum", "Washi", "Laid", "Wove",
                           "Cream", "Bible", "Newsprint", "Pulp", "Midnight", "Obsidian"]
var motionEffects = ["Ink", "Breathe", "Ripple", "Typewriter", "Underline", "Focus", "Magnetic"]
function narrationStock(name) {
    switch (name) {
    case "black": return {bg:"#000000",fg:"#ffffff",accent:"#ffc957",dark:true}
    case "white": return {bg:"#ffffff",fg:"#000000",accent:"#884213",dark:false}
    case "glossy": return {bg:"#f5f6fa",fg:"#233049",accent:"#255da3",dark:false}
    case "papyrus": return {bg:"#b2875b",fg:"#2a1608",accent:"#6b2a10",dark:false}
    case "vellum": return {bg:"#ebe4d3",fg:"#2e2418",accent:"#7a3b1c",dark:false}
    case "washi": return {bg:"#d1c7bb",fg:"#2b2622",accent:"#8b2f2a",dark:false}
    case "laid": return {bg:"#dcd1c0",fg:"#33281e",accent:"#7c3a1e",dark:false}
    case "wove": return {bg:"#d7d6d4",fg:"#22252a",accent:"#2f4f7a",dark:false}
    case "cream-book": return {bg:"#d6cdb8",fg:"#2d261c",accent:"#7a4a1e",dark:false}
    case "bible": return {bg:"#f4f3f1",fg:"#1b1b1d",accent:"#8c1c1c",dark:false}
    case "newsprint": return {bg:"#b1a7a2",fg:"#1a1817",accent:"#5a2020",dark:false}
    case "pulp": return {bg:"#d9caba",fg:"#3a2a1a",accent:"#8a4a14",dark:false}
    case "midnight": return {bg:"#353537",fg:"#e9e2d0",accent:"#e0b45c",dark:true}
    case "obsidian": return {bg:"#161417",fg:"#d4d6dc",accent:"#b8c2d4",dark:true}
    default: return {bg:"#f4e6ca",fg:"#4b301d",accent:"#903820",dark:false}
    }
}
function readAlongDefaults() {
    return { motion: "Ink", mode: "word", effect: "enlarge", colour: "gold", wordScale: 1.35, paper: "parchment", typeface: "Georgia", size: 24 }
}
function applyReadAlongOptions_(v, patch) {
    var p = patch || {}
    if (motionEffects.indexOf(p.motion) >= 0) v.motion = p.motion
    if (readAlongPapers.includes(p.paper)) v.paper = p.paper
    if (typeof p.paperChosen === "boolean") v.paperChosen = p.paperChosen
    if (p.typeface === "Georgia" || p.typeface === "Literata") v.typeface = p.typeface
    if (Number.isFinite(p.size)) v.size = clamp_(Math.round(p.size), 16, 42)
    if (readAlongModeValid_(p.mode)) v.mode = p.mode
    if (["enlarge", "highlight", "underline", "spotlight", "flow", "squiggly", "strikethrough"].indexOf(p.effect) >= 0)
        v.effect = p.effect
    if (["gold", "grey", "blue", "yellow", "green", "pink", "orange"].indexOf(p.colour) >= 0)
        v.colour = p.colour
    // Older profiles used 1.0 to mean no enlargement.
    if (Number.isFinite(p.wordScale) && p.wordScale > 1)
        v.wordScale = clamp_(p.wordScale, 1.1, 2.0)
    return v
}
// Old builds saved their black default alongside any motion or font edit.
// Keep inherited stock distinct from an intentional choice, including Night.
function withBookPaper(appearance, reader4, defaults) {
    var saved = (appearance || {}).readAlong || {}
    if (saved.paperChosen === true || (saved.paperChosen === undefined &&
            saved.paper && saved.paper !== "black" && saved.paper !== "parchment"))
        return appearance
    var prefs = reader4 && reader4.preferences
    if (typeof prefs === "string") {
        try { prefs = JSON.parse(prefs) } catch (e) { prefs = null }
    }
    var stock = prefs && prefs.theme
    if (!readAlongPapers.includes(stock)) stock = defaults && defaults.theme
    return mergeReadAlong(appearance, {
        paper: readAlongPapers.includes(stock) ? stock : "parchment", paperChosen: false
    })
}
function readAlongFrom(appearance) {
    return applyReadAlongOptions_(readAlongDefaults(), (appearance || {}).readAlong)
}
function mergeReadAlong(appearance, patch) {
    var out = Object.assign({}, appearance || {})
    out.readAlong = applyReadAlongOptions_(readAlongFrom(appearance), patch)
    return out
}
function readAlongStyle(appearance) {
    var v = readAlongFrom(appearance)
    v.sentence = v.mode !== "word"
    v.word = v.mode !== "sentence"
    return v
}

// scrubFractionToTimeMs(fraction, durationSec) → an absolute time IN THE CURRENT STREAM, in
// ms, for previewTime/commitTime. The gold scrub rail's fraction is over the session's
// current-stream duration (position/duration), so this stays in the same "per-current-stream
// ms" convention as sessionToAbsMs below. Clamped; a zero/absent duration yields 0. Pure.
function scrubFractionToTimeMs(fraction, durationSec) {
    var f = clamp_(fraction, 0, 1)
    var d = (Number.isFinite(durationSec) && durationSec > 0) ? durationSec : 0
    return Math.round(f * d * 1000)
}

// sessionToAbsMs(index, positionSec, chapterBoundsMs) → the audiobook time to feed the
// controller. When REAL chapter start offsets are known (Task 12 supplies chapterBoundsMs),
// absolute = boundsMs[index] + position*1000. Absent them we pass position*1000 — exactly
// correct for a single-file m4b (the primary read-along case, where the whole book is one
// stream and `index` is an mpv-chapter marker, not a stream offset), and a consistent
// per-file value for a multi-file set (the controller is fed the SAME convention on both the
// feed and the commit, so the round-trip is coherent until Task 12 lands real durations). Pure.
function sessionToAbsMs(index, positionSec, chapterBoundsMs) {
    var i = Number(index)
    var base = (chapterBoundsMs && Number.isFinite(chapterBoundsMs[i])) ? chapterBoundsMs[i] : 0
    var pos = Number.isFinite(positionSec) ? positionSec : 0
    return Math.round(base + pos * 1000)
}

// audioSeekTargetSec(chapter, timeMs, chapterBoundsMs) → the inverse of sessionToAbsMs: the
// SECONDS to seek within the target chapter's stream when the controller's audioSeekRequested
// asks for absolute `timeMs`. Never negative. Pure.
function audioSeekTargetSec(chapter, timeMs, chapterBoundsMs) {
    var c = Number(chapter)
    var base = (chapterBoundsMs && Number.isFinite(chapterBoundsMs[c])) ? chapterBoundsMs[c] : 0
    var t = Number.isFinite(timeMs) ? timeMs : 0
    return Math.max(0, (t - base) / 1000)
}

// shouldEmitSetPlayhead(prev, next) → did the playhead-relevant identity change? prev/next
// are { chapter, absMs }. Emit on the first playhead (prev null) or whenever the chapter or
// the time moved — this suppresses ONLY true no-ops (a re-notify with an identical position,
// e.g. a paused stream re-emitting). The controller itself further no-ops when the resolved
// sentence/word is unchanged, so feeding every real tick is cheap and correct. Pure.
function shouldEmitSetPlayhead(prev, next) {
    if (!prev || typeof prev !== "object") return true
    var n = next || {}
    return prev.chapter !== n.chapter || prev.absMs !== n.absMs
}

// previewLabelFrom(previewMap) → the scrub-preview view model (timestamp + chapter + the
// synced/located flags), shown while dragging the rail WITHOUT seeking. previewMap is the
// controller's `preview`: { timeMs, chapter, synced, spineHref?, canonicalStart?, ... }.
// Returns { line, time, chapter, synced, located }; `line` is the ready-to-render string.
// Pure — no engine, its own clock formatter (fmtClock_).
function previewLabelFrom(previewMap) {
    var p = previewMap || {}
    var time = Number.isFinite(p.timeMs) ? fmtClock_(p.timeMs / 1000) : ""
    var chapter = Number.isFinite(p.chapter) ? ("Ch " + (Number(p.chapter) + 1)) : ""
    var synced = !!p.synced
    var located = (p.spineHref !== undefined && p.spineHref !== null && String(p.spineHref) !== "")
    var parts = []
    if (time) parts.push(time)
    if (chapter) parts.push(chapter)
    return { line: parts.join(" · "), time: time, chapter: chapter, synced: synced, located: located }
}

// readAlongScrubAction(phase, fraction, durationSec, available) → what the gold scrub rail
// should DO for a hover/drag ("preview") or a release ("commit"). When read-along is
// AVAILABLE: preview → { kind:"preview", timeMs } (NO seek), commit → { kind:"commit",
// timeMs } (exactly one controller commit). When DORMANT: always { kind:"seek", fraction }
// — the reader's existing direct-seek behavior, byte-for-byte. Pure — the ONE branch that
// makes the rail an aligned timeline when available and an ordinary scrub when not.
function readAlongScrubAction(phase, fraction, durationSec, available) {
    if (!available) return { kind: "seek", fraction: clamp_(fraction, 0, 1) }
    var timeMs = scrubFractionToTimeMs(fraction, durationSec)
    if (phase === "commit") return { kind: "commit", timeMs: timeMs }
    return { kind: "preview", timeMs: timeMs }
}

// navModeFor(pendingCommittedJump) → how to honor the controller's navigationRequested: a
// jump we just committed (double-click / scrub release) is a hard "navigate"; a passive
// follow move is a gentle "ensureVisible" (comfort zone). ReaderShell sets the pending flag
// on a commit and clears it when the next navigationRequested consumes it. Pure.
function navModeFor(pendingCommittedJump) { return pendingCommittedJump ? "navigate" : "ensureVisible" }

// ---------------------------------------------------------------------------
// TASK 7 — Text Sync status COPY (pure; proven headless).
//
// Honest presentation of the native AudioTextAlignmentService's OWN status. The LeftPanel
// Text Sync block is a THIN renderer of these: it never re-derives stage or progress, it
// only formats the numbers/codes the service already decided (statusFor -> {stage, ready,
// total, paused}; chaptersFor -> [{index, stage, failureCode, ...}]). The stage and failure
// WIRE CODES are the service's stable contract (design Task 3); QML maps them here to the
// approved plain-language copy and never invents alternate meanings. Everything is data-in /
// data-out so tests/alignment_activity_harness.qml proves the copy directly.
// ---------------------------------------------------------------------------

// stageLabel(stage) → the plain display label for a stage wire code. An unknown/absent code
// falls back to a safe generic so a future or garbage stage never renders blank.
function stageLabel(stage) {
    switch (String(stage === undefined || stage === null ? "" : stage)) {
    case "waiting":      return "Waiting"
    case "preparing":    return "Preparing"
    case "transcribing": return "Transcribing"
    case "matching":     return "Matching"
    case "aligning":     return "Aligning words"
    case "ready":        return "Ready"
    case "couldnt_sync": return "Couldn't sync"
    default:             return "Syncing"
    }
}

// chapterFailureCopy(code) → the approved plain-language line for a terminal failure wire
// code (design Task 3's failure map). QML renders this verbatim on a failed chapter; an
// empty/unknown code is the generic "Couldn't sync". Pure.
function chapterFailureCopy(code) {
    switch (String(code === undefined || code === null ? "" : code)) {
    case "edition_mismatch":       return "Couldn't sync — edition may differ"
    case "chapter_match_missing":  return "Couldn't sync — no matching passage found"
    case "audio_decode_failed":    return "Couldn't sync — audio couldn't be read"
    case "model_missing":          return "Couldn't sync — speech model missing"
    case "model_checksum_failed":  return "Couldn't sync — speech model is damaged"
    case "epub_index_failed":      return "Couldn't sync — book text couldn't be read"
    case "alignment_failed":       return "Couldn't sync — words couldn't be timed"
    default:                       return "Couldn't sync"
    }
}

// textSyncAllReady(status) → is every chapter aligned? True when the overall stage is
// 'ready' OR the ready count reached the total (and a total is known). Pure.
function textSyncAllReady(status) {
    var s = status || {}
    var ready = Number.isFinite(s.ready) ? s.ready : 0
    var total = Number.isFinite(s.total) ? s.total : 0
    return s.stage === "ready" || (total > 0 && ready >= total)
}

// textSyncSummary(status) → the one-line honest summary. Every chapter aligned → "All N
// chapters ready". Otherwise "Syncing chapter K of N · <stage>", where K = the chapter now
// in flight (chapters completed + 1, clamped to N) and <stage> is its stage label; a PAUSED
// job says "Paused" in place of "Syncing" (never claim work is happening while it isn't).
// An unknown total (nothing discovered yet) → "Preparing text sync". Pure — reads only the
// service's own {stage, ready, total, paused}.
function textSyncSummary(status) {
    var s = status || {}
    var ready = Number.isFinite(s.ready) ? s.ready : 0
    var total = Number.isFinite(s.total) ? s.total : 0
    if (total <= 0) return "Preparing text sync"
    if (textSyncAllReady(s)) return "All " + total + " chapters ready"
    var current = ready + 1
    if (current > total) current = total
    var head = (s.paused ? "Paused" : "Syncing") + " chapter " + current + " of " + total
    var label = stageLabel(s.stage)
    return label ? (head + " · " + label) : head
}

// readyCountText(status) → "K chapters ready" (singular "1 chapter ready"). Pure.
function readyCountText(status) {
    var s = status || {}
    var ready = Number.isFinite(s.ready) ? s.ready : 0
    return ready + (ready === 1 ? " chapter ready" : " chapters ready")
}

// chapterFailed(chapter) → did this chapter's alignment fail terminally? True when its stage
// is 'couldnt_sync' or it carries a non-empty failure code. A failed chapter stays playable
// as ordinary audio — this only gates the failure copy + the Retry affordance. Pure.
function chapterFailed(chapter) {
    var c = chapter || {}
    if (c.stage === "couldnt_sync") return true
    return c.failureCode !== undefined && c.failureCode !== null && String(c.failureCode) !== ""
}

// chapterStateText(chapter) → the per-chapter row label: the plain failure line when it
// failed, "Ready" when aligned, else its stage label. Pure. Renders any of the seven states.
function chapterStateText(chapter) {
    var c = chapter || {}
    if (chapterFailed(c)) return chapterFailureCopy(c.failureCode)
    if (c.stage === "ready") return "Ready"
    return stageLabel(c.stage)
}
