// reader2_logic_harness — headless proof of Reader2Logic.js (TASK 6): the pure
// resume-seam logic, no paper/bridge/network needed. Run:
//   qml.exe -platform offscreen tests/reader2_logic_harness.qml
// Verdict via console ("VERDICT: PASS/FAIL") + Qt.exit(0/1). Body is wrapped in
// try/catch because a thrown error HANGS offscreen instead of failing.
//
// [Agent 2 (Claude), biblio]
import QtQuick
import "../qml/reader2/Reader2Logic.js" as L

QtObject {
    Component.onCompleted: {
        var fails = 0
        function check(ok, what) {
            if (!ok) { console.log("FAIL " + what); fails++ }
            else       console.log("ok   " + what)
        }
        try {
            // 1. fresh record from empty prev — position + derived identity fields.
            var r1 = L.progressRecord({}, { cfi: "epubcfi(/6/2)", percent: 41, fraction: 0.41 }, "C:/x/y.epub")
            check(r1.locator.cfi === "epubcfi(/6/2)", "fresh: locator.cfi")
            check(r1.locator.fraction === 0.41, "fresh: locator.fraction")
            check(r1.percent === 41, "fresh: percent")
            check(r1.path === "C:/x/y.epub", "fresh: path derived from bookPath")
            check(r1.format === "epub", "fresh: format derived from extension")
            check(r1.mediaType === "book", "fresh: mediaType book")
            check(r1.finished === false, "fresh: not finished at 41%")
            var chapterRecord = L.progressRecord({}, { cfi:"epubcfi(/6/4)", chapterTitle:"The Departure", tocIndex:3 }, "C:/x/y.epub")
            check(chapterRecord.locator.chapterTitle === "The Departure", "chapter: actual relocation label persisted")
            check(chapterRecord.locator.tocIndex === 3, "chapter: TOC ordinal retained without a fabricated chapter number")
            var chapterResume = L.progressResume({bookPath:"C:/x/y.epub",bookMeta:{id:"vault:book"}}, {chapterTitle:"The Departure"})
            check(chapterResume.path === "C:/x/y.epub" && chapterResume.book.id === "vault:book", "chapter: exact saved copy ownership")
            check(chapterResume.chapterTitle === "The Departure", "chapter: unified Continue label")
            var unknownChapter = L.progressResume({bookPath:"C:/x/y.epub"}, {cfi:"epubcfi(/6/98)",tocIndex:98})
            check(unknownChapter.chapterTitle === undefined && unknownChapter.chapterNumber === undefined, "chapter: no label invented from CFI or TOC")

            // 2. read-modify-write PRESERVES unknown prev fields (bookMeta, chapter).
            var r2 = L.progressRecord({ bookMeta: { title: "T" }, chapter: 7 },
                                      { cfi: "epubcfi(/6/8)", percent: 50, fraction: 0.5 }, "C:/x/y.epub")
            check(r2.bookMeta.title === "T", "rmw: bookMeta.title preserved")
            check(r2.chapter === 7, "rmw: chapter preserved")
            check(r2.locator.cfi === "epubcfi(/6/8)", "rmw: locator.cfi updated")

            // 2b. existing locator sub-fields survive when relocated lacks them (no href in relocated).
            var r3 = L.progressRecord({ locator: { cfi: "old", href: "OEBPS/ch1.html", updatedAt: 111 } },
                                      { cfi: "epubcfi(/6/8)", percent: 10, fraction: 0.1 }, "C:/x/y.epub")
            check(r3.locator.href === "OEBPS/ch1.html", "rmw: locator.href preserved (relocated had none)")
            check(r3.locator.cfi === "epubcfi(/6/8)", "rmw: locator.cfi overwritten")

            // 2c. finished flips true at/over 100%.
            var r4 = L.progressRecord({}, { cfi: "epubcfi(/6/99)", percent: 100, fraction: 1 }, "C:/x/y.epub")
            check(r4.finished === true, "finished true at 100%")

            // 2d. caller-stamped updatedAt threads through into the locator.
            var r5 = L.progressRecord({}, { cfi: "c", percent: 5, fraction: 0.05, updatedAt: 1780000000000 }, "C:/x/y.epub")
            check(r5.locator.updatedAt === 1780000000000, "updatedAt: caller stamp preserved")

            // 2e. progressSaveContext — the ownership snapshot cannot drift when Main
            // replaces live metadata for the next book before the pending save flushes.
            var metaA = { id: "book-a", title: "Book A", author: "Author A" }
            var ctxA = L.progressSaveContext("key-a", "C:/books/a.epub", metaA)
            metaA.id = "book-b"
            metaA.title = "Book B"
            metaA.author = "Author B"
            check(ctxA.bookId === "key-a", "save context: captures original bookId")
            check(ctxA.bookPath === "C:/books/a.epub", "save context: captures original path")
            check(ctxA.bookMeta.id === "book-a", "save context: metadata id cannot drift to next book")
            check(ctxA.bookMeta.title === "Book A", "save context: metadata title cannot drift to next book")
            check(ctxA.bookMeta.author === "Author A", "save context: metadata author cannot drift to next book")
            ctxA.personalStateGeneration = 7
            check(L.saveContextMatches(ctxA, 7), "save context: active profile generation accepts callback")
            check(!L.saveContextMatches(ctxA, 8), "save context: late callback from old profile is rejected")
            check(!L.saveContextMatches({}, 7), "save context: missing generation fails closed")

            // 3. resumeCfiOf — the position to open at.
            check(L.resumeCfiOf({ locator: { cfi: "epubcfi(/6/12)" } }) === "epubcfi(/6/12)", "resumeCfiOf: reads cfi")
            check(L.resumeCfiOf({}) === "", "resumeCfiOf: empty entry -> ''")
            check(L.resumeCfiOf({ locator: {} }) === "", "resumeCfiOf: no cfi -> ''")

            // 3b. staleRelocate — cross-book generation guard (Part B1, hardened to gate
            // ready/error/searchResults/footnote too, not just relocated). STRICTLY-OLDER = stale:
            // a NEWER gen is a book switch to be ADOPTED (a fresh 'ready'), never dropped; a
            // missing / non-finite gen is NEVER stale (defensive: never suppress a real event).
            check(L.staleRelocate(5, 5) === false, "staleRelocate: same gen -> not stale")
            check(L.staleRelocate(4, 5) === true, "staleRelocate: older gen -> stale (drop)")
            check(L.staleRelocate(6, 5) === false, "staleRelocate: NEWER gen -> not stale (a 'ready' book switch is adopted)")
            check(L.staleRelocate(undefined, 5) === false, "staleRelocate: missing gen -> never stale (defensive)")
            check(L.staleRelocate(NaN, 5) === false, "staleRelocate: non-finite gen -> never stale")
            check(L.staleRelocate(0, -1) === false, "staleRelocate: first open vs initial -1 -> adopt (not stale)")
            check(L.staleRelocate(1, -1) === false, "staleRelocate: first ready (gen 1) vs initial -1 -> adopt")
            // Stale-event drops (Fix 1): a late event from a SUPERSEDED open (older gen) is dropped
            // — this is the ONE pure gate ReaderShell now applies to relocated AND ready/error/
            // searchResults/footnote. Book A's in-flight event (gen 1) after switching to B (gen 2)
            // is stale; B's own event (gen 2) is kept.
            check(L.staleRelocate(1, 2) === true, "staleRelocate: book A event (gen 1) after switch to B (gen 2) -> drop")
            check(L.staleRelocate(2, 2) === false, "staleRelocate: current book B's own event (gen 2) -> keep")

            // 3c. acceptBookEvent — the PRE-READY window gate (Codex re-review fix). Between
            // openBook(B) and B's 'ready', currentGen holds B's ISSUED gen (QML issues gens now),
            // so an old-book event gen-drops; unstamped events drop on bookReady alone:
            // NO book-scoped display/save event is acceptable until the current open's 'ready'.
            check(L.acceptBookEvent(1, 1, true) === true,  "acceptBookEvent: current book, ready -> accept")
            check(L.acceptBookEvent(1, 1, false) === false, "acceptBookEvent: same-gen event pre-ready -> drop (out of order)")
            check(L.acceptBookEvent(1, 2, true) === false, "acceptBookEvent: superseded gen after B's ready -> drop (gen guard)")
            check(L.acceptBookEvent(1, 2, false) === false, "acceptBookEvent: A's event after openBook(B) issued gen 2, pre-ready -> drop")
            check(L.acceptBookEvent(undefined, 5, true) === true, "acceptBookEvent: unstamped event while ready -> accept (defensive)")
            check(L.acceptBookEvent(undefined, 5, false) === false, "acceptBookEvent: unstamped event pre-ready -> drop (no book on screen)")

            // 3d. acceptReady — 'ready' adoption is DEAD (re-review #2: a queued intermediate
            // A 'ready' with a gen newer than anything adopted was itself adopted, restoring
            // bookReady mid-switch). QML now ISSUES the gen per open (openAtResume) and the glue
            // echoes it, so the only acceptable 'ready' is EXACTLY the open we asked for.
            check(L.acceptReady(2, 2) === true,  "acceptReady: the ready we asked for (issued gen) -> accept")
            check(L.acceptReady(1, 2) === false, "acceptReady: THE RACE — queued A ready (gen 1) after openBook(B) issued gen 2 -> drop")
            check(L.acceptReady(3, 2) === false, "acceptReady: unexpected future gen -> drop (never adopt)")
            check(L.acceptReady(undefined, 2) === true, "acceptReady: unstamped ready -> accept (defensive, pre-gen glue)")

            // 3e. errorDisposition (v2, QML-issued gens) — a failed OPEN never reaches 'ready',
            // so its error must SURFACE while bookReady is false; but only for the open we
            // actually asked for. currentGen is set at ISSUE time, so:
            //   gen !== currentGen  -> 'drop'        (superseded book's error, any window)
            //   gen === currentGen  -> pre-ready 'open-fail', post-ready 'operational'
            //   no finite gen       -> pre-ready 'open-fail' (boot failure), ready 'operational'
            check(L.errorDisposition(2, 2, false) === "open-fail", "errorDisposition: B's own failed open (issued gen) -> surface")
            check(L.errorDisposition(1, 1, false) === "open-fail", "errorDisposition: first-ever open fails -> surface")
            check(L.errorDisposition(1, 1, true) === "operational", "errorDisposition: current book op error (ready) -> trace")
            check(L.errorDisposition(1, 2, false) === "drop", "errorDisposition: THE RACE — A's error after openBook(B) issued gen 2 -> drop")
            check(L.errorDisposition(1, 2, true) === "drop", "errorDisposition: superseded error post-ready -> drop")
            check(L.errorDisposition(3, 2, false) === "drop", "errorDisposition: unexpected future gen -> drop (QML never issued it)")
            check(L.errorDisposition(undefined, 1, false) === "open-fail", "errorDisposition: unstamped pre-ready (boot failure) -> surface")
            check(L.errorDisposition(undefined, 1, true) === "operational", "errorDisposition: unstamped while ready -> trace")

            // 5. revealReducer — comic-reader doctrine. The chrome wakes ONLY on a
            // deliberate reach (edge band → enterBar), the book-open beat / a toggle, or a
            // panel; there is NO "move" event, so body movement can never wake it.
            var s0 = { shown: false, lastActive: 0, pinned: false, frozen: false }

            // wake (book-open beat): shows; +1000ms tick still shown; +3500ms idle-hides.
            var sWake = L.revealReducer(s0, "wake", 0)
            check(sWake.shown === true, "reveal: wake shows the chrome")
            var sWakeT1 = L.revealReducer(sWake, "tick", 1000)     // +1000ms (< 3000)
            check(sWakeT1.shown === true, "reveal: tick +1000ms stays shown")
            var sWakeT2 = L.revealReducer(sWake, "tick", 3500)     // +3500ms (> 3000)
            check(sWakeT2.shown === false, "reveal: tick +3500ms past idle hides")

            // enterBar: shows + freezes; a tick far past idle can't hide while frozen;
            // exitBar keeps it shown but drops the freeze so the next idle tick hides.
            var sEnter = L.revealReducer(s0, "enterBar", 0)
            check(sEnter.shown === true && sEnter.frozen === true, "reveal: enterBar shows + freezes")
            var sEnterT = L.revealReducer(sEnter, "tick", 5000)    // +5000ms but frozen
            check(sEnterT.shown === true, "reveal: frozen survives a tick past idle")
            var sExit = L.revealReducer(sEnter, "exitBar", 0)
            check(sExit.shown === true && sExit.frozen === false, "reveal: exitBar keeps shown, drops freeze")
            var sExitT = L.revealReducer(sExit, "tick", 3500)      // +3500ms after leaving the band
            check(sExitT.shown === false, "reveal: after exitBar idle hides")

            // toggle: from shown → hides; from hidden → shows.
            var sTogOff = L.revealReducer(sWake, "toggle", 100)
            check(sTogOff.shown === false, "reveal: toggle from shown hides")
            var sTogOn = L.revealReducer(s0, "toggle", 100)
            check(sTogOn.shown === true, "reveal: toggle from hidden shows")

            // panelOpen pins shown (idle can't hide); panelClose unpins → idle hides.
            var sPin = L.revealReducer(s0, "panelOpen", 0)
            check(sPin.pinned === true && sPin.shown === true, "reveal: panelOpen pins shown")
            var sPinTick = L.revealReducer(sPin, "tick", 5000)     // +5000ms but pinned
            check(sPinTick.shown === true, "reveal: pinned stays shown past idle")
            var sClose = L.revealReducer(sPin, "panelClose", 5000)
            check(sClose.pinned === false, "reveal: panelClose unpins")
            var sCloseTick = L.revealReducer(sClose, "tick", 8500) // +3500ms after close
            check(sCloseTick.shown === false, "reveal: after panelClose idle hides")

            // THE REGRESSION (Hemanth's bug): a stray "move" — or any unknown event — on a
            // HIDDEN state leaves it unchanged. Body movement can NEVER wake the chrome.
            var sMove = L.revealReducer(s0, "move", 9999)
            check(sMove.shown === false && sMove.lastActive === s0.lastActive
                  && sMove.pinned === s0.pinned && sMove.frozen === s0.frozen,
                  "reveal: 'move' on a hidden state cannot wake (unchanged)")
            var sKey = L.revealReducer(sWake, "key", 9999)         // unknown event on a shown state
            check(sKey.shown === sWake.shown && sKey.lastActive === sWake.lastActive
                  && sKey.pinned === sWake.pinned && sKey.frozen === sWake.frozen,
                  "reveal: unknown/key event leaves state unchanged")

            // 7. authorText — normalize foliate metadata.author shapes.
            check(L.authorText({ author: "Herman Melville" }) === "Herman Melville", "authorText: string")
            check(L.authorText({ author: [{ name: "A" }, { name: "B" }] }) === "A, B", "authorText: array of {name}")
            check(L.authorText({ author: ["X", "Y"] }) === "X, Y", "authorText: array of strings")
            check(L.authorText({}) === "", "authorText: missing -> ''")

            // 14. appearance model (Task 10) — pure knobs over the paper.
            // defaults: the ratified starting point (Literata is the default typeface now).
            var ad = L.appearanceDefaults()
            check(ad.theme === "night", "appearanceDefaults: theme night")
            check(ad.font === "literata", "appearanceDefaults: font literata")
            check(ad.sizePct === 100 && ad.marginPx === 72, "appearanceDefaults: size + margins")
            check(ad.lineHeight === 1.6 && ad.justify === true, "appearanceDefaults: lineHeight + justify")
            check(ad.rulerOn === false && ad.rulerHeightPx === 92 && ad.rulerDimPct === 42,
                  "appearanceDefaults: ruler controls")

            // themeColors: each of the four names → the mock's bg/fg.
            check(L.themeColors("paper").bg === "#e9e4d8" && L.themeColors("paper").fg === "#3a362c", "themeColors: paper")
            check(L.themeColors("sepia").bg === "#e5d5b8" && L.themeColors("sepia").fg === "#4a3f2c", "themeColors: sepia")
            check(L.themeColors("slate").bg === "#232830" && L.themeColors("slate").fg === "#c6cdd8", "themeColors: slate")
            check(L.themeColors("night").bg === "#111013" && L.themeColors("night").fg === "#eee9de", "themeColors: night")
            check(L.themeColors("nonsense").bg === "#111013", "themeColors: unknown -> night")

            // fontFamilyFor: name → the CSS family the glue applies.
            check(L.fontFamilyFor("literata") === "Literata", "fontFamilyFor: literata -> Literata")
            check(L.fontFamilyFor("fraunces") === "Fraunces", "fontFamilyFor: fraunces -> Fraunces")
            check(L.fontFamilyFor("inter") === "Inter", "fontFamilyFor: inter -> Inter")
            check(L.fontFamilyFor("book") === "book", "fontFamilyFor: book stays 'book'")
            check(L.fontFamilyFor("weird") === "book", "fontFamilyFor: unknown -> book")

            // appearanceToPaper: shapes the glue payload + CLAMPS the numeric fields.
            var pPay = L.appearanceToPaper(L.mergeAppearance(L.appearanceDefaults(),
                { theme: "sepia", sizePct: 110, lineHeight: 1.8, marginPx: 100, justify: false }))
            check(pPay.theme.bg === "#e5d5b8" && pPay.theme.fg === "#4a3f2c", "appearanceToPaper: theme -> colors")
            check(pPay.font === "Literata", "appearanceToPaper: font -> family")
            check(pPay.sizePx === 20 && pPay.lineHeight === 1.8 && pPay.marginPx === 100, "appearanceToPaper: 110% -> 20px (round 19.8)")
            check(pPay.justify === false, "appearanceToPaper: justify bool")
            var pLo = L.appearanceToPaper({ theme: "night", font: "book", sizePct: 10, lineHeight: 0.5, marginPx: 5 })
            check(pLo.sizePx === 9 && pLo.lineHeight === 1.0 && pLo.marginPx === 24, "appearanceToPaper: clamps floors (50% -> 9px, lh 1.0)")
            var pHi = L.appearanceToPaper({ theme: "night", font: "book", sizePct: 900, lineHeight: 9, marginPx: 999 })
            check(pHi.sizePx === 54 && pHi.lineHeight === 2.2 && pHi.marginPx === 160, "appearanceToPaper: clamps ceilings (300% -> 54px)")

            // flow (2026-07-20): 'scrolled' passes through; anything else — including the
            // legacy stored appearance with NO flow key — normalizes to 'paginated'.
            check(L.appearanceDefaults().flow === "paginated", "flow: default is paginated")
            check(L.appearanceToPaper({ theme: "night", flow: "scrolled" }).flow === "scrolled", "flow: scrolled passes through")
            check(L.appearanceToPaper({ theme: "night" }).flow === "paginated", "flow: missing key -> paginated")
            check(L.appearanceToPaper({ theme: "night", flow: "banana" }).flow === "paginated", "flow: junk -> paginated")

            // 15. appearance PARITY (2026-07-24) — store shape, migration, per-book merge.
            var d2 = L.appearanceDefaults()
            check(d2.sizePct === 100 && d2.sizePx === undefined, "defaults: sizePct 100, sizePx gone")
            check(d2.fontWeight === 400 && d2.wordSpacing === 0 && d2.letterSpacing === 0, "defaults: weight + spacings")
            check(d2.paraSpacing === 0 && d2.paraIndent === "book", "defaults: para spacing + indent")
            check(d2.maxLineWidthPx === 960 && d2.hyphens === false && d2.columns === "single", "defaults: measure + hyphens + columns")
            check(d2.customPage === "#111214" && d2.customInk === "#c9c5bc" && d2.customCss === "", "defaults: custom theme fields")
            check(d2.invertImages === true, "defaults: invertImages on")

            // migrateAppearance: legacy sizePx converts to sizePct (18px -> 100%), 5%-quantized.
            check(L.migrateAppearance({ sizePx: 18 }).sizePct === 100, "migrate: 18px -> 100%")
            check(L.migrateAppearance({ sizePx: 22 }).sizePct === 120, "migrate: 22px -> 120% (quantized)")
            check(L.migrateAppearance({ sizePx: 12 }).sizePct === 65, "migrate: 12px -> 65%")
            check(L.migrateAppearance({ sizePct: 150, sizePx: 18 }).sizePct === 150, "migrate: existing sizePct wins")
            check(L.migrateAppearance({ theme: "sepia" }).maxLineWidthPx === 960, "migrate: new keys filled from defaults")
            check(L.migrateAppearance({ theme: "sepia" }).theme === "sepia", "migrate: old keys preserved")

            // appearanceStore: the three store births.
            var stFresh = L.appearanceStore({})
            check(stFresh.defaults.theme === "night" && JSON.stringify(stFresh.books) === "{}", "store: fresh -> defaults + empty books")
            var stLegacy = L.appearanceStore({ reader2: { theme: "sepia", sizePx: 22, marginPx: 100 } })
            check(stLegacy.defaults.theme === "sepia" && stLegacy.defaults.sizePct === 120, "store: legacy flat migrates into defaults")
            check(stLegacy.defaults.marginPx === 100 && stLegacy.defaults.fontWeight === 400, "store: legacy keeps old, gains new")
            var stNew = L.appearanceStore({ reader2: { defaults: { theme: "paper", sizePct: 110 }, books: { b1: { justify: false } } } })
            check(stNew.defaults.theme === "paper" && stNew.defaults.sizePct === 110, "store: new shape passes through")
            check(stNew.books.b1.justify === false, "store: books preserved")

            // effectiveAppearance: defaults overlaid by the book's sparse patch.
            var stE = { defaults: L.appearanceDefaults(), books: { b1: { theme: "paper", sizePct: 150 } } }
            var eff = L.effectiveAppearance(stE, "b1")
            check(eff.theme === "paper" && eff.sizePct === 150, "effective: book patch wins")
            check(eff.fontWeight === 400, "effective: untouched keys fall back to defaults")
            check(L.effectiveAppearance(stE, "b2").theme === "night", "effective: unpatched book == defaults")
            check(L.effectiveAppearance(stE, "").theme === "night", "effective: empty bookId == defaults")

            // applyStorePatch: book key -> books[bookId]; GLOBAL key -> defaults.
            var stP = L.applyStorePatch({ defaults: L.appearanceDefaults(), books: {} }, "b1", "sizePct", 130)
            check(stP.books.b1.sizePct === 130, "patch: book key lands in books[b1]")
            check(stP.defaults.sizePct === 100, "patch: defaults untouched by a book edit")
            var stG = L.applyStorePatch(stP, "b1", "rulerOn", true)
            check(stG.defaults.rulerOn === true && stG.books.b1.rulerOn === undefined, "patch: GLOBAL key lands in defaults")
            var stG2 = L.applyStorePatch(stG, "b1", "invertImages", false)
            check(stG2.defaults.invertImages === false, "patch: invertImages is GLOBAL")
            check(L.isGlobalAppearanceKey("readAlong") === true && L.isGlobalAppearanceKey("theme") === false, "isGlobalAppearanceKey")
            var stNoBook = L.applyStorePatch({ defaults: L.appearanceDefaults(), books: {} }, "", "sizePct", 130)
            check(stNoBook.defaults.sizePct === 130 && JSON.stringify(stNoBook.books) === "{}", "patch: empty bookId -> defaults, no book patch")

            // 15b. themes: contrast + custom; darkness; contrast ratio; HSL helpers.
            check(L.themeColors("contrast").bg === "#000000" && L.themeColors("contrast").fg === "#ffffff", "themeColors: contrast")
            var aCust = L.mergeAppearance(L.appearanceDefaults(), { theme: "custom", customPage: "#f0ead6", customInk: "#222222" })
            check(L.appearanceThemeColors(aCust).bg === "#f0ead6" && L.appearanceThemeColors(aCust).fg === "#222222", "appearanceThemeColors: custom uses page/ink")
            check(L.appearanceThemeColors(L.appearanceDefaults()).bg === "#111013", "appearanceThemeColors: named theme via themeColors")

            check(L.isDarkHex("#111013") === true && L.isDarkHex("#e9e4d8") === false, "isDarkHex")
            check(L.isDarkAppearance(L.appearanceDefaults()) === true, "isDarkAppearance: night is dark")
            check(L.isDarkAppearance(L.mergeAppearance(L.appearanceDefaults(), { theme: "paper" })) === false, "isDarkAppearance: paper is light")
            check(L.isDarkAppearance(L.mergeAppearance(L.appearanceDefaults(), { theme: "contrast" })) === true, "isDarkAppearance: contrast is dark")
            check(L.isDarkAppearance(aCust) === false, "isDarkAppearance: custom judged by page luminance (light page)")
            check(L.isDarkAppearance(L.mergeAppearance(aCust, { customPage: "#101014" })) === true, "isDarkAppearance: dark custom page")

            // 15c. appearanceToPaper: the parity payload.
            var pFull = L.appearanceToPaper(L.mergeAppearance(L.appearanceDefaults(), {
                fontWeight: 700, wordSpacing: 0.5, letterSpacing: 0.1, paraSpacing: 1.2,
                paraIndent: "none", maxLineWidthPx: 1200, hyphens: true, columns: "spread",
                customCss: "p { color: red }" }))
            check(pFull.fontWeight === 700, "toPaper: fontWeight")
            check(pFull.wordSpacing === 0.5 && pFull.letterSpacing === 0.1 && pFull.paraSpacing === 1.2, "toPaper: spacings")
            check(pFull.paraIndent === "none" && pFull.maxLineWidthPx === 1200, "toPaper: indent + measure")
            check(pFull.hyphens === true && pFull.columns === "spread", "toPaper: hyphens + columns")
            check(pFull.customCss === "p { color: red }", "toPaper: customCss carried")
            check(pFull.invertImages === true && pFull.isDark === true, "toPaper: invert + isDark (night)")
            var pDef = L.appearanceToPaper(L.appearanceDefaults())
            check(pDef.sizePx === 18, "toPaper: 100% == 18px (migration-invisible)")
            check(pDef.fontWeight === 400 && pDef.wordSpacing === 0 && pDef.paraIndent === "book", "toPaper: defaults neutral")
            check(pDef.columns === "single" && pDef.maxLineWidthPx === 960, "toPaper: default measure == today's clamp")
            var pJunk = L.appearanceToPaper({ theme: "night", fontWeight: 350, wordSpacing: 9, paraIndent: "wat", columns: "wat", maxLineWidthPx: 50 })
            check(pJunk.fontWeight === 400, "toPaper: weight snaps to 100-step (350 -> 400)")
            check(pJunk.wordSpacing === 1, "toPaper: wordSpacing clamped")
            check(pJunk.paraIndent === "book" && pJunk.columns === "single", "toPaper: junk enums -> defaults")
            check(pJunk.maxLineWidthPx === 400, "toPaper: measure floor")
            check(L.appearanceToPaper({ theme: "night", sizePx: 22 }).sizePx === 22, "toPaper: legacy sizePx honoured when no sizePct")
            var pCust = L.appearanceToPaper(L.mergeAppearance(L.appearanceDefaults(), { theme: "custom", customPage: "#f0ead6", customInk: "#222222" }))
            check(pCust.theme.bg === "#f0ead6" && pCust.isDark === false, "toPaper: custom colours + luminance darkness")
            check(L.appearanceToPaper({ theme: "night", fontWeight: 349 }).fontWeight === 300, "toPaper: weight snaps DOWN (349 -> 300)")
            check(L.appearanceToPaper({ theme: "night", letterSpacing: 9 }).letterSpacing === 0.5, "toPaper: letterSpacing ceiling")
            check(L.appearanceToPaper({ theme: "night", paraSpacing: 9 }).paraSpacing === 2, "toPaper: paraSpacing ceiling")
            check(L.appearanceToPaper({ theme: "night" }).justify === true, "toPaper: absent justify -> true (default)")

            // mergeAppearance: patches ONE key, keeps the rest (pure new object).
            var mBase = L.appearanceDefaults()
            var mNext = L.mergeAppearance(mBase, { theme: "paper" })
            check(mNext.theme === "paper", "mergeAppearance: patched key applied")
            check(mNext.font === "literata" && mNext.sizePct === 100 && mNext.marginPx === 72, "mergeAppearance: other keys intact")
            check(mBase.theme === "night", "mergeAppearance: original not mutated (pure)")
            check(L.mergeAppearance(null, { sizePx: 22 }).sizePx === 22, "mergeAppearance: null prev -> patch only")

            // appearanceDefaults now carries the ruler band POSITION (Task 11).
            check(ad.rulerYPct === 40, "appearanceDefaults: rulerYPct default 40")

            // 16. rulerGeometry (Task 11) — band + scrim layout, clamped on-screen.
            var g1 = L.rulerGeometry(40, 92, 720)
            check(Math.abs(g1.bandTop - 288) < 1e-9, "rulerGeometry: bandTop = yPct% of height (40% of 720)")
            check(g1.bandHeight === 92, "rulerGeometry: bandHeight = heightPx")
            check(Math.abs(g1.topScrimH - 288) < 1e-9, "rulerGeometry: topScrimH = bandTop")
            check(Math.abs(g1.botScrimH - (720 - 288 - 92)) < 1e-9, "rulerGeometry: botScrimH fills below the band")
            // top scrim + band + bottom scrim == full height (no gaps/overlap).
            check(Math.abs(g1.topScrimH + g1.bandHeight + g1.botScrimH - 720) < 1e-9, "rulerGeometry: pieces tile the whole height")
            // yPct near the bottom clamps the band fully on-screen (bandTop = H - heightPx).
            var g2 = L.rulerGeometry(100, 92, 720)
            check(g2.bandTop === 720 - 92 && g2.botScrimH === 0, "rulerGeometry: yPct=100 clamps band to the bottom")
            // yPct at the top → no top scrim.
            var g3 = L.rulerGeometry(0, 92, 720)
            check(g3.bandTop === 0 && g3.topScrimH === 0, "rulerGeometry: yPct=0 -> band at top, no top scrim")
            // a band taller than the overlay is clamped to the overlay height.
            var g4 = L.rulerGeometry(40, 5000, 720)
            check(g4.bandHeight === 720 && g4.bandTop === 0, "rulerGeometry: band taller than overlay clamps to full height")
            // zero / non-finite height is null-safe (no NaN).
            var g5 = L.rulerGeometry(40, 92, 0)
            check(Number.isFinite(g5.bandTop) && Number.isFinite(g5.botScrimH), "rulerGeometry: zero height is finite-safe")

            check(typeof L.durableBookKey === "function", "durable book identity helper exists")
            if (typeof L.durableBookKey === "function") {
                check(L.durableBookKey("pathA", {id: "vault:stable"}, "android") === "vault:stable",
                      "Android Vault book uses stable identity")
                check(L.durableBookKey("pathB", {id: "vault:stable"}, "android") === "vault:stable",
                      "provider reauthorization does not change the book key")
                check(L.durableBookKey("desktop-key", {id: "vault:stable"}, "windows") === "desktop-key",
                      "desktop keeps its existing path key")
                check(L.durableBookKey("path-key", {id: "catalog-title"}, "android") === "path-key",
                      "non-Vault sources keep existing identity")
            }
            const edition = { editionId: "edition-a", editionTransport: "books" }
            const movedPath = "E:/books/a.epub"
            const oldPath = "D:/books/a.epub"
            const movedProgress = { resume: { book: edition, path: oldPath } }
            const resolveMove = function(path) { return path === oldPath ? movedPath : path }
            check(L.movedEditionResumePath(edition, movedProgress, movedPath, movedPath, resolveMove) === oldPath,
                  "resume may use the old key for an exact edition with a verified local move")
            check(L.movedEditionResumePath({ editionId: "edition-b", editionTransport: "books" },
                      movedProgress, movedPath, movedPath, resolveMove) === "",
                  "a different edition cannot reuse the old reader key")
            check(L.movedEditionResumePath({ editionId: "edition-a", editionTransport: "torrent" },
                      movedProgress, movedPath, movedPath, resolveMove) === "",
                  "edition transport participates in the move check")
            check(L.movedEditionResumePath(edition, movedProgress, movedPath, "E:/books/b.epub", resolveMove) === "",
                  "the opened file must match the downloader's exact edition")
            check(L.movedEditionResumePath(edition, { resume: { book: edition, path: "Z:/other.epub" } },
                      movedPath, movedPath, resolveMove) === "",
                  "a foreign path without a matching local alias cannot supply a CFI")
            check(L.movedEditionResumePath(edition, movedProgress, movedPath, movedPath,
                      function(path) { return path }) === "",
                  "a persisted old path requires verification by Download Location")
            console.log(fails ? "VERDICT: FAIL" : "VERDICT: PASS")
            Qt.exit(fails ? 1 : 0)
        } catch (e) {
            console.log("VERDICT: FAIL (threw) " + e)
            Qt.exit(1)
        }
    }
}
