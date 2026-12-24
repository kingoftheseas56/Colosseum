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
//     surface), 'operational' after (trace, don't surface).
//   • no finite gen → pre-gen/boot failure ('boot failed' carries no gen): surface pre-ready,
//     trace when a book is up.
function errorDisposition(eventGen, currentGen, bookReady) {
    if (!Number.isFinite(eventGen)) return bookReady ? "operational" : "open-fail"
    if (eventGen !== currentGen) return "drop"
    return bookReady ? "operational" : "open-fail"
}

// ---------------------------------------------------------------------------
// TASK 7 — reveal state machine (pure; proven headless).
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
// The look of the Read Along page as data-in/data-out, so ReaderShell can persist it
// (settings.json → `reader2` sub-object) and hand the glue a payload.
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

// ---------------------------------------------------------------------------
// TASK 11 — reading-ruler geometry (pure; proven headless).
// ---------------------------------------------------------------------------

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
// Read Along papers: Reader 4's two stocks, then the photographed Paper Collection.
var readAlongPapers = ["parchment", "glossy", "papyrus", "vellum", "washi", "laid", "wove",
                       "cream-book", "bible", "newsprint", "pulp", "midnight", "obsidian"]
var readAlongPaperNames = ["Parchment", "Glossy", "Papyrus", "Vellum", "Washi", "Laid", "Wove",
                           "Cream", "Bible", "Newsprint", "Pulp", "Midnight", "Obsidian"]
var motionEffects = ["Ink", "Breathe", "Ripple", "Typewriter", "Underline", "Focus", "Magnetic"]
function narrationStock(name) {
    switch (name) {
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
    const paper = p.paper === "black" ? "obsidian" : p.paper === "white" ? "glossy" : p.paper
    if (readAlongPapers.includes(paper)) v.paper = paper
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
// Keep inherited stock distinct from an intentional choice, including a legacy Night selection.
function withBookPaper(appearance, reader4, defaults) {
    var saved = (appearance || {}).readAlong || {}
    if (saved.paperChosen === true || (saved.paperChosen === undefined &&
            saved.paper && saved.paper !== "black" && saved.paper !== "parchment"))
        return mergeReadAlong(appearance, {})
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
