// Publication events and commands shared by desktop and Android.
let Overlayer
// ---------------------------------------------------------------------------
// event emit (UP)
// ---------------------------------------------------------------------------
const emit = (name, payload) => {
  const json = JSON.stringify(payload ?? {})
  if (window.bridge && typeof window.bridge.paperEvent === 'function') {
    window.bridge.paperEvent(name, json)
  } else {
    // Browser fallback when no bridge is injected (production paper.html before QML).
    console.log('[paper-event]', name, json)
  }
}

// ---------------------------------------------------------------------------
// base64 -> File  (book bytes cross the Qt bridge as base64; QWebChannel corrupts raw binary)
// ---------------------------------------------------------------------------
const base64ToFile = (b64, name) => {
  const clean = String(b64 || '').replace(/^data:[^,]*,/, '') // tolerate a data: prefix
  const bin = atob(clean)
  const len = bin.length
  const bytes = new Uint8Array(len)
  for (let i = 0; i < len; i++) bytes[i] = bin.charCodeAt(i)
  return new File([bytes], name)
}

// ---------------------------------------------------------------------------
// format dispatch — lifted from book.js getView() (magic bytes, not extension)
// ---------------------------------------------------------------------------
const isZip = async file => {
  const a = new Uint8Array(await file.slice(0, 4).arrayBuffer())
  return a[0] === 0x50 && a[1] === 0x4b && a[2] === 0x03 && a[3] === 0x04
}
const isPDF = async file => {
  const a = new Uint8Array(await file.slice(0, 5).arrayBuffer())
  return a[0] === 0x25 && a[1] === 0x50 && a[2] === 0x44 && a[3] === 0x46 && a[4] === 0x2d
}
// Extension checks are CASE-INSENSITIVE: a `.CBZ` / `.FB2` / `.FBZ` (uppercase off some
// exporters/OSes) must match too. Lowercase the name before every .endsWith (the isTXT
// regex already uses /i). The magic-byte branches (isZip/isPDF) are case-agnostic already.
const isCBZ = ({ name, type }) =>
  type === 'application/vnd.comicbook+zip' || String(name || '').toLowerCase().endsWith('.cbz')
const isFB2 = ({ name, type }) =>
  type === 'application/x-fictionbook+xml' || String(name || '').toLowerCase().endsWith('.fb2')
const isFBZ = ({ name, type }) => {
  const n = String(name || '').toLowerCase()
  return type === 'application/x-zip-compressed-fb2'
    || n.endsWith('.fb2.zip') || n.endsWith('.fbz')
}
// TXT is the one format the parser lacks — plain text has no magic bytes, so it can
// only be identified by extension (checked last, after every magic-byte branch misses).
const isTXT = ({ name }) => /\.txt$/i.test(name || '')

const makeZipLoader = async file => {
  const { configure, ZipReader, BlobReader, TextWriter, BlobWriter } =
    await import('./vendor/zip.js')
  configure({ useWebWorkers: false })
  const reader = new ZipReader(new BlobReader(file))
  const entries = await reader.getEntries()
  const map = new Map(entries.map(entry => [entry.filename, entry]))
  const load = f => (name, ...args) =>
    map.has(name) ? f(map.get(name), ...args) : null
  const loadText = load(entry => entry.getData(new TextWriter()))
  const loadBlob = load((entry, type) => entry.getData(new BlobWriter(type)))
  const getSize = name => map.get(name)?.uncompressedSize ?? 0
  return { entries, loadText, loadBlob, getSize, close:()=>reader.close() }
}
// Open the appropriate decoder only after identifying the file.
const makeBook = async file => {
  let book
  if (window.bridge?.epubOnly && !(await isZip(file)))
    throw new Error('Only EPUB books are supported on Android')
  if (!file.size) throw new Error('File not found')
  else if (await isZip(file)) {
    const loader = await makeZipLoader(file)
    if (window.bridge?.epubOnly && !loader.getSize("META-INF/container.xml")) { loader.close(); throw Error("Invalid EPUB") }
    if (isCBZ(file)) {

      const {comic}=await import('./formats.js')
      book=comic(loader,file)
    } else if (isFBZ(file)) {

      const {fiction}=await import('./formats.js')
      const { entries } = loader
      // Case-insensitive inner lookup: an FBZ packed with `BOOK.FB2` (uppercase off some
      // exporters) must still find its FictionBook entry — same rule as the outer
      // extension checks above (ratified constraint: extension matching is case-blind).
      const entry = entries.find(e => e.filename.toLowerCase().endsWith('.fb2'))
      const blob = await loader.loadBlob((entry ?? entries[0]).filename)

      book=await fiction(blob)
      loader.close()
    } else {
      const {EPUB}=await import('./epub.js')
      book=await new EPUB(loader).init()
    }
  } else if (await isPDF(file)) {
    const {makePDF}=await import('./pdf.js')
    book=await makePDF(file)
  } else {
    if(await file.slice(60,68).text()==='BOOKMOBI') {
      const {kindle}=await import('./formats.js')
      book=await kindle(file)
    } else if(isFB2(file)) {
      const {fiction}=await import('./formats.js')
      book=await fiction(file)
    } else if (isTXT(file)) {
      // OUR addition (not in the parser): synthesize a reflowable XHTML book from plain
      // text so it reads with full appearance/pagination/selection. See paper_text.js.
      const { makeTextBook } = await import('./paper_text.js')
      book = await makeTextBook(file)
    }
  }
  if (!book) throw new Error('File type not supported')
  return book
}

// ---------------------------------------------------------------------------
// reader state
// ---------------------------------------------------------------------------
let currentView = null
let flatToc = []                       // [{index,label,href}] flattened, DFS order
const annotations = new Map()          // id -> { id, value:cfi, type, color }
let readyEmitted = false               // gate: suppress 'relocated' until 'ready' has fired for THIS book
// Per-open generation (cross-book stale-event guard). QML-ISSUED: ReaderShell passes the gen
// it will wait for into every paperOpen and we echo it on every book-scoped emit ('ready'/
// 'relocated'/'error'/'searchResults'/'footnote'/'selection'/'highlightTapped'); the bench
// (no QML) falls back to self-incrementing. An event from book A already in flight over
// QWebChannel when we switched to book B then carries A's gen and is dropped shell-side.
// (See ReaderShell + L.acceptReady / L.acceptBookEvent.)
let openGen = 0
let sectionHasText = true              // is the CURRENT section real prose (vs a cover/full-image page)?
                                       // reported as relocated.textPage so the reading ruler only dims
                                       // TEXT pages — a focus band over a cover image is a bug, not an aid.

// read-along (Task 4) — the paper's presentation seam for audiobook↔EPUB alignment.
// The pure paint/resolve state machine lives in alignment_text.js; these hold its wiring.
let AT = null                          // the alignment_text.js module (dynamic-imported in boot)
let readAlong = null                   // the single createReadAlongPainter instance
// Programmatic-navigation tag: set (depth-counted) around view moves WE initiate (init,
// navigateReadAlong, ensureReadAlongVisible) so the relocate handler can tell a reader-
// initiated move (wheel/drag/page-turn/TOC/search — emits manualNavigation) from a
// programmatic one (emits nothing). Cleared on the NEXT tick so a relocate dispatched just
// after the move still counts programmatic. (Depth-counted for overlapping moves.)
// The renderer can relocate again after the navigation promise resolves (font
// load, pagination, resize). Only detach follow after a real reader gesture.
let readerGestureUntil = 0
const markReaderGesture = event => {
  // A click, a modifier or a playback shortcut can be followed by a layout
  // change. Only a navigation gesture should detach the narrator.
  if (appearance.cinema && event) {
    if (event.type === 'pointerdown') return
    if (event.type === 'keydown' && !/^(Arrow|Page|Home|End)/.test(event.key)) return
  }
  readerGestureUntil = Date.now() + 1200
}
let programmaticNav = false
let programmaticDepth = 0

// ACTIVITY PROVENANCE (Slice D8, Your Colosseum reading activity — CPP-PORT-CONTRACT.md §9
// Lane D) — the SMALLEST cause tag riding every 'relocated' emit, letting ReaderShell tell a
// genuine forward-reading page turn apart from a jump/programmatic/layout relocation BEFORE
// any activity fact is recorded. The renderer's own internal relocate `reason` ('page'|'snap'|
// 'scroll'|'anchor') is discarded by view.js's #onRelocate before it ever reaches `lastLocation`
// (and even if it weren't: 'anchor' alone conflates a TOC/search/bookmark/scrub jump, the
// initial resume open, AND a post-appearance-edit re-anchor — see paginator.js scrollToAnchor(),
// used by both a real navigation goTo() and render()/expand()'s reflow re-anchor). So the only
// true positives available without touching vendor code are the ones WE generate: we already
// know exactly when WE call paper.goTo() (every TOC/search/bookmark/scrub-rail jump funnels
// through the ONE paperGoTo()) and exactly when WE call paper.setAppearance() (every font/
// margin/theme/flow/column edit funnels through the ONE paperSetAppearance()). Anything that is
// neither of those nor the existing `programmaticNav` (init/read-along) defaults to
// 'sequential' — the ONLY cause that may ever credit reading progress or complete the book.
let jumpNav = false
let jumpNavDepth = 0
const beginJumpNav = () => { jumpNavDepth++; jumpNav = true }
const endJumpNav = () => setTimeout(() => {
  jumpNavDepth = Math.max(0, jumpNavDepth - 1)
  if (jumpNavDepth === 0) jumpNav = false
}, 0)
// Best-effort + BOUNDED (not depth-counted like the two flags above): an appearance edit's
// resulting reflow re-anchor can fire asynchronously after `document.fonts.ready` resolves,
// which is not reliably one microtask away. A generous fixed window covers the realistic case
// (our fonts are bundled local TTFs, so `fonts.ready` resolves near-instantly) without leaking
// indefinitely and mislabeling a later genuine page turn as 'layout'. A re-anchor that races
// past this window falls back to 'sequential' — SAFE, not a real overcount risk: a reflow
// re-anchor lands back at approximately the SAME whole-book fraction it started from (it
// recomputes the same anchor after reflowing around it; it does not advance you), so a missed
// tag computes a ~zero or negative forward delta and is caught by the ordinary backward/no-
// progress path in Reader2ActivityHelpers.js anyway.
let layoutNavUntilMs = 0
const tagLayoutRelocate = () => { layoutNavUntilMs = Date.now() + 300 }

// appearance state + defaults (dark paper)
let appearance = {
  theme: { bg: '#000000', fg: '#e6e1d5' },
  font: 'book',      // 'book' = publisher font, 'system', or a family name
  sizePx: 18,
  fontWeight: 400,
  lineHeight: 1.5,
  marginPx: 48,
  justify: false,
  flow: 'paginated', // 'paginated' | 'scrolled' (2026-07-20 — vertical-scroll reading)
  // PARITY (2026-07-24) — neutral values == pre-parity behavior:
  wordSpacing: 0, letterSpacing: 0, paraSpacing: 0, paraIndent: 'book',
  maxLineWidthPx: 960, hyphens: false, columns: 'single',
  customCss: '', invertImages: true, isDark: true,
}

// ---------------------------------------------------------------------------
// toc helpers
// ---------------------------------------------------------------------------
const flattenToc = (items, out = []) => {
  for (const it of (items || [])) {
    out.push({ index: out.length, label: it.label ?? '', href: it.href ?? '' })
    if (it.subitems && it.subitems.length) flattenToc(it.subitems, out)
  }
  return out
}
const stripFrag = href => String(href || '').split('#')[0]
const tocIndexByHref = href => {
  const h = stripFrag(href)
  if (!h) return -1
  const hit = flatToc.find(t => stripFrag(t.href) === h)
  return hit ? hit.index : -1
}

// ---------------------------------------------------------------------------
// geometry — range client rect including the book iframe offset
// ---------------------------------------------------------------------------
const clientRectOf = (range, doc) => {
  const r = range.getBoundingClientRect()
  let offL = 0, offT = 0
  const frame = doc?.defaultView?.frameElement
  if (frame) {
    const fr = frame.getBoundingClientRect()
    offL = fr.left
    offT = fr.top
  }
  return {
    x: Math.round(r.left + offL),
    y: Math.round(r.top + offT),
    w: Math.round(r.width),
    h: Math.round(r.height),
  }
}

// ---------------------------------------------------------------------------
// appearance -> renderer
// ---------------------------------------------------------------------------
// THE CLASSIC GOTCHA (Task 10): the QML FontLoader that registers our shipped fonts for
// the native chrome does NOT make them available to the WebEngine BOOK page — that page is
// a separate document (the book renders in an iframe whose styles come from setStyles). So
// asking for `* { font-family: Literata }` alone would silently fall back to a system serif.
// The fix is to declare the fonts with @font-face INSIDE the book's own stylesheet, pointing
// at the bundled TTFs by absolute file:// URL. The old reader proves this resolves in
// QtWebEngine (localContentCanAccessFileUrls) — it injects ReadiumCSS @font-face the same way.
// Built once from paper.html's location (../../assets/fonts/), reused on every setStyles.
// A host whose fonts live elsewhere (Android: the runtime bundle) sets window.colosseumFontBase.
const fontUrl = rel => {
  const base = window.colosseumFontBase
  if (base && rel.startsWith('../../assets/fonts/')) rel = base + rel.slice('../../assets/fonts/'.length)
  try { return new URL(rel, window.location.href).toString() }
  catch (e) { return rel }
}
const FONT_FACE_CSS = `
    @font-face { font-family: 'Literata'; font-style: normal; font-weight: 400;
      src: url('${fontUrl('../../assets/fonts/Literata-Regular.ttf')}') format('truetype'); }
    @font-face { font-family: 'Literata'; font-style: italic; font-weight: 400;
      src: url('${fontUrl('../../assets/fonts/Literata-Italic.ttf')}') format('truetype'); }
    @font-face { font-family: 'Fraunces'; font-style: normal; font-weight: 400;
      src: url('${fontUrl('../../assets/fonts/Fraunces-Regular.ttf')}') format('truetype'); }
    @font-face { font-family: 'Fraunces'; font-style: italic; font-weight: 400;
      src: url('${fontUrl('../../assets/fonts/Fraunces-Italic.ttf')}') format('truetype'); }
    @font-face { font-family: 'Inter'; font-style: normal; font-weight: 400;
      src: url('${fontUrl('../../assets/fonts/Inter-Regular.otf')}') format('opentype'); }
`

const buildCss = (bg, fg) => {
  const font = appearance.font
  const fontCss = (!font || font === 'book') ? ''
    : font === 'system' ? '* { font-family: system-ui !important; }'
    : `* { font-family: ${font} !important; }`
  const lh = appearance.lineHeight ?? 1.5
  const size = appearance.sizePx ?? 18
  const align = appearance.justify ? 'justify' : 'start'
  // PARITY (2026-07-24): body-text selectors for the typography dials. Headings and
  // b/strong are deliberately NOT forced — publisher emphasis survives the dials.
  const textSel = 'p, li, blockquote, dd'
  const w = appearance.fontWeight ?? 400
  const weightCss = w === 400 ? '' : `${textSel} { font-weight: ${w} !important; }`
  const ws = appearance.wordSpacing ?? 0
  const wordCss = ws > 0 ? `${textSel} { word-spacing: ${ws}rem !important; }` : ''
  const ls = appearance.letterSpacing ?? 0
  const letterCss = ls > 0 ? `${textSel} { letter-spacing: ${ls}rem !important; }` : ''
  const ps = appearance.paraSpacing ?? 0
  const paraCss = ps > 0 ? `p { margin-bottom: ${ps}rem !important; }` : ''
  const indentCss = appearance.paraIndent === 'none' ? 'p { text-indent: 0 !important; }'
    : appearance.paraIndent === 'indent' ? 'p { text-indent: 1.5em !important; }' : ''
  const hyphCss = appearance.hyphens
    ? `${textSel} { hyphens: auto !important; -webkit-hyphens: auto !important; }` : ''
  const invertCss = (appearance.isDark && appearance.invertImages)
    ? 'img, svg, image { filter: invert(1) hue-rotate(180deg) !important; }' : ''
  return `
    @namespace epub "http://www.idpf.org/2007/ops";
    ${FONT_FACE_CSS}
    html { color: ${fg} !important; background-color: transparent !important; font-size: ${size}px !important; }
    body { background: none !important; padding: 0; }
    p, li, blockquote, dd, div, font { color: ${fg} !important; line-height: ${lh} !important; text-align: ${align}; }
    a, a:link { color: #a76034 !important; }
    ${fontCss}
    ${weightCss}
    ${wordCss}
    ${letterCss}
    ${paraCss}
    ${indentCss}
    ${hyphCss}
    ${invertCss}
    /* user custom CSS — LAST so it wins over every dial (Reader 1's contract) */
    ${appearance.cinema ? `
      :root { --ink: ${fg}; --paper: ${bg}; --dim: ${appearance.isDark ? '#858585' : '#777'};
              --wash: ${appearance.isDark ? '#fff2' : '#0002'}; --glow: ${appearance.isDark ? '#fff8' : '#0004'}; }
      body { color: ${fg} !important; word-spacing: .24rem !important; }
      p, li, blockquote, dd { font-size: 1rem !important; text-align: start !important; }
      p { margin-block: 0 !important; margin-inline: 0 !important; }
      html { -webkit-text-size-adjust: 100%; text-size-adjust: 100%; }
      h1, h2 { font-weight: normal !important; text-align: center !important;
               line-height: 1.25 !important; word-spacing: normal !important; }
    ` : appearance.customCss || ''}
  `
}

// ---------------------------------------------------------------------------
// spacer-paragraph collapse (2026-07-20 — the Wool Omnibus finding). Sloppy Calibre
// conversions separate EVERY real paragraph with a whitespace-only shim (<p>&nbsp;</p>,
// styled height:1em by book CSS we deliberately discard) — rendered, each shim costs a
// full line box and the page turns skeletal. Rule: if a meaningful share of a section's
// paragraphs are whitespace-only, they're conversion shims — hide them (display:none
// keeps the DOM intact, so CFIs/annotations/search stay valid). A normal book's rare
// blank paragraph (scene break) stays: it never crosses the share threshold.
// ---------------------------------------------------------------------------
const collapseSpacerParagraphs = doc => {
  try {
    const ps = doc.body ? Array.from(doc.body.querySelectorAll('p')) : []
    if (ps.length < 8) return                        // tiny sections: not enough signal
    const isShim = el => !el.querySelector('img, svg, image') &&
                         String(el.textContent || '').replace(/[\s   ]/g, '') === ''
    const shims = ps.filter(isShim)
    if (shims.length < ps.length * 0.25) return      // scene-break territory — leave the book alone
    for (const s of shims) s.style.setProperty('display', 'none', 'important')
  } catch (e) { console.warn('[paper] spacer collapse skipped', e) }
}

// The photographed Paper Collection; files live in ./papers/<name>.jpg.
const photoPapers = ['papyrus', 'vellum', 'washi', 'laid', 'wove', 'cream-book', 'bible', 'newsprint', 'pulp',
  'midnight', 'obsidian']

const applyAppearance = () => {
  const bg = appearance.theme?.bg ?? '#000000'
  const fg = appearance.theme?.fg ?? '#e6e1d5'
  document.documentElement.style.backgroundColor = bg
  if (document.body) {
    const sheet = document.body.style
    sheet.backgroundColor = bg
    const stock = appearance.cinema && appearance.stock
    const edges = 'linear-gradient(90deg, #65391642, transparent 1.6%, transparent 98.4%, #65391642)'
    sheet.backgroundImage = stock === 'parchment'
      ? edges + ', url("./parchment.jpg")'
      : photoPapers.includes(stock)
        ? edges + ', url("./papers/' + stock + '.jpg")'
      : stock === 'glossy'
        ? 'linear-gradient(113deg, #8392ae24, transparent 13%, #ffffffb0 31%, transparent 46%, #8092b31a 89%, #fff9)'
        : 'none'
  }
  const r = currentView?.renderer
  if (!r) return
  // The renderer lays out paginated columns across its viewport. Constrain the
  // viewport itself so publisher body widths cannot stretch a spoken line.
  if (appearance.cinema && !currentView.isFixedLayout) {
    currentView.style.display = 'block'
    currentView.style.maxWidth = Math.round(appearance.maxLineWidthPx * 1.09) + 'px'
    currentView.style.marginInline = 'auto'
    r.style.maskImage = 'linear-gradient(transparent, black 12%, black 91%, transparent)'
  } else {
    r.style.removeProperty('mask-image')
    currentView.style.removeProperty('display')
    currentView.style.removeProperty('max-width')
    currentView.style.removeProperty('margin-inline')
  }
  // Fixed pages keep their physical size.
  if (currentView?.isFixedLayout) {
    r.setAttribute('background-color', bg)
    return
  }
  r.setAttribute('flow', appearance.flow === 'scrolled' ? 'scrolled' : 'paginated')
  r.setAttribute('background-color', bg)
  const verticalMargin = appearance.cinema ? 0 : appearance.marginPx ?? 48
  r.setAttribute('top-margin', `${verticalMargin}px`)
  r.setAttribute('bottom-margin', `${verticalMargin}px`)
  const gapPct = appearance.cinema ? 5 : Math.max(2, Math.min(18,
    Math.round(((appearance.marginPx ?? 48) / (window.innerWidth || 1000)) * 100)))
  r.setAttribute('gap', `${gapPct}%`)
  r.setAttribute('max-column-count',
    (appearance.columns === 'spread' && appearance.flow !== 'scrolled') ? '2' : '1')
  r.setAttribute('max-inline-size', `${appearance.maxLineWidthPx ?? 960}px`)
  r.removeAttribute('animated')                 // no-animation page turns
  r.setStyles?.(buildCss(bg, fg))
}

// ---------------------------------------------------------------------------
// view wiring — element events UP to our bridge
// ---------------------------------------------------------------------------
const reAddAnnotations = () => {
  for (const a of annotations.values()) currentView?.addAnnotation(a)
}
// ---------------------------------------------------------------------------
// in-page keyboard (OLD-READER MODEL) — the web view owns keys; we handle the
// nav/Esc set here and emit semantic events UP. publication renders each section in an
// IFRAME, so a keydown handler on the TOP document alone misses keys while the iframe
// has focus — we attach to BOTH the top document (once) and each section's iframe doc
// (in the view 'load' handler, mirroring the frame bindDocEvents). Reading stays
// immersive: keys NEVER emit a reveal/chrome-wake event (matches the reveal doctrine —
// the naked surface only wakes on a deliberate edge-reach / double-click).
// ---------------------------------------------------------------------------
const handleKeydown = e => {
  // Never hijack modified chords (Ctrl/Alt/Meta) or typing — the book has no text inputs,
  // but stay defensive: only the bare nav/Esc keys below are ours; everything else falls through.
  if (e.ctrlKey || e.metaKey || e.altKey) return
  const t = e.target
  const tag = (t && t.tagName) ? String(t.tagName).toLowerCase() : ''
  if (tag === 'input' || tag === 'textarea' || tag === 'select' || (t && t.isContentEditable)) return

  if (appearance.cinema && (e.key === ' ' || e.key === 'h' || e.key === 'H')) {
    if (!e.repeat) emit(e.key === ' ' ? 'toggleNarration' : 'toggleChrome', { gen: openGen })
    e.preventDefault()
    return
  }
  switch (e.key) {
    case 'ArrowLeft':
    case 'PageUp':
      currentView?.renderer?.prev()
      e.preventDefault()
      break
    case 'ArrowRight':
    case 'ArrowDown':
    case 'PageDown':
    case ' ':                     // Space
      currentView?.renderer?.next()
      e.preventDefault()
      break
    case 'Escape':
      emit('escape', {})
      e.preventDefault()
      break
    case 'ArrowUp':
      currentView?.renderer?.prev()
      e.preventDefault()
      break
    default:
      // not one of ours — leave native behavior alone.
  }
}

let topKeysAttached = false
const ensureTopKeys = () => {
  if (topKeysAttached) return          // the top-document listener is attached exactly once
  topKeysAttached = true
  document.addEventListener('keydown', handleKeydown)
  document.addEventListener('keydown', markReaderGesture, true)
}

const attachSelection = (view, doc, index, gen) => {
  // In-page keyboard for THIS section's iframe (keys while the book text has focus) plus
  // the one-time top-document listener (keys before any click / when the page body has focus).
  ensureTopKeys()
  doc.addEventListener('keydown', handleKeydown)
  for (const event of ['wheel', 'touchmove', 'pointerdown', 'keydown'])
    doc.addEventListener(event, markReaderGesture, { passive: true, capture: true })

  let lastWake = -Infinity
  doc.addEventListener('pointermove', () => {
    if (!appearance.cinema || performance.now() - lastWake < 250) return
    lastWake = performance.now()
    emit('wakeNarration', { gen })
  }, { passive: true })
  let hadSelection = false             // track the non-empty -> empty transition for selectionCleared
  const tryEmit = () => {
    const sel = doc.getSelection && doc.getSelection()
    const range = (sel && sel.rangeCount) ? sel.getRangeAt(0) : null
    // range.toString() is the reliable source: sel.toString() can be empty for
    // programmatic / unfocused selections (book.js guards the same way).
    const text = (range && !range.collapsed) ? (range.toString() || sel.toString()).trim() : ''
    if (!text) {
      // Selection went away (clicked elsewhere, a key turned the page, etc.). Emit ONCE on
      // the non-empty -> empty edge so QML can dismiss the SelectionMenu popover.
      if (hadSelection) { hadSelection = false; emit('selectionCleared', { gen }) }
      return
    }
    hadSelection = true
    let cfi = ''
    try { cfi = view.getCFI(index, range) } catch (e) { /* boundary ranges */ }
    // gen-stamped (re-review #2): the selection timers (setTimeout/debounce) can outlive a book
    // switch — the shell gen-drops a stale selection instead of opening a popover over book B.
    emit('selection', { gen, text, cfi, rect: clientRectOf(range, doc) })
  }
  doc.addEventListener('pointerup', () => setTimeout(tryEmit, 0))
  let debounce
  doc.addEventListener('selectionchange', () => {
    clearTimeout(debounce)
    debounce = setTimeout(tryEmit, 250)
  })

  // Double-click reveal (the POINTER REWORK): QML no longer covers the paper with a
  // full-fill toggle MouseArea (it ate every press → text selection was impossible), so
  // the "double-click toggles the chrome" affordance moves HERE, on the book iframe doc.
  //   • double-click on TEXT → the browser selects a word → the selection path above
  //     already emits 'selection' (which opens the menu); we do NOT toggle the chrome.
  //   • double-click on EMPTY space (a margin / whitespace, no word selected) → emit
  //     'toggleChrome'; ReaderShell routes that to chrome.toggle() — the same reveal
  //     Hemanth ratified, minus the selection-blocking overlay.
  let tapTimer
  doc.addEventListener('dblclick', e => {
    clearTimeout(tapTimer)
    let hasText = false, selRange = null
    try {
      const sel = doc.getSelection && doc.getSelection()
      if (sel && sel.rangeCount) {
        const range = sel.getRangeAt(0)
        hasText = !!range && !range.collapsed && !!(range.toString() || sel.toString() || '').trim()
        if (hasText) selRange = range
      }
    } catch (e) { /* treat as empty → toggle */ }
    // WebView can report a double tap without selecting any text. Resolve
    // the word under the finger, rejecting taps in the gap between lines.
    if (!selRange && appearance.cinema && window.bridge?.touchTaps) {
      const caret = doc.caretRangeFromPoint?.(e.clientX, e.clientY)
      const node = caret?.startContainer
      if (node?.nodeType === 3) {
        const offset = caret.startOffset
        const left = node.data.slice(0, offset).match(/[\p{L}\p{M}\p{N}’'-]+$/u)?.[0] || ''
        const right = node.data.slice(offset).match(/^[\p{L}\p{M}\p{N}’'-]+/u)?.[0] || ''
        caret.setStart(node, offset - left.length)
        caret.setEnd(node, offset + right.length)
        const box = caret.getBoundingClientRect()
        if (!caret.collapsed && e.clientX >= box.left && e.clientX <= box.right &&
            e.clientY >= box.top && e.clientY <= box.bottom) {
          selRange = caret
          hasText = true
        }
      }
    }
    if (selRange && readAlong && gen === openGen) {
      const handled = readAlong.handleDoubleClick({
        startNode: selRange.startContainer, startOffset: selRange.startOffset,
        endNode: selRange.endContainer, endOffset: selRange.endOffset,
      }, appearance.cinema ? doc : null)
      if (handled && appearance.cinema) doc.getSelection()?.removeAllRanges()
    }
    if (!hasText) emit('toggleChrome', {})
  })

  // Touch hosts (Android) opt in through the bridge: a single tap is the reader gesture.
  // Outer quarters turn the page, the middle toggles the chrome. Desktop keeps its QML edge
  // zones and the double-click above; a tap on a link or with a live selection is left alone.
  if (window.bridge?.touchTaps) {
    doc.addEventListener('click', e => {
      if (e.defaultPrevented) return
      const t = e.target
      if (t && t.closest && t.closest('a[href]')) return
      const sel = doc.getSelection && doc.getSelection()
      if (sel && !sel.isCollapsed) return
      if (appearance.cinema) {
        clearTimeout(tapTimer)
        tapTimer = setTimeout(() => {
          if (gen === openGen && appearance.cinema && doc.defaultView) emit('toggleChrome', { gen })
        }, 300)
        return
      }
      const frame = doc.defaultView && doc.defaultView.frameElement
      const left = frame ? frame.getBoundingClientRect().left : 0
      const x = e.clientX + left
      const width = window.innerWidth || 1
      if (x < width * 0.25) currentView?.renderer?.prev()
      else if (x > width * 0.75) currentView?.renderer?.next()
      else emit('toggleChrome', {})
    })
  }
}

const wireView = (view, gen) => {
  // Is the CURRENT section real prose (vs a cover / full-image page)? RECOMPUTE from the live
  // rendered doc at relocate time rather than trusting only the cached `sectionHasText` flag:
  // the flag is set in the 'load' handler, and a relocate can, on some timing, fire for a
  // section whose 'load' hasn't updated it yet (the flag would then describe the PREVIOUS
  // section → the ruler could dim a cover or skip a chapter). getContents() reflects what's
  // actually on screen now; fall back to the cached flag only if contents aren't readable.
  const currentSectionHasText = () => {
    try {
      const contents = view.renderer?.getContents?.() || []
      if (contents.length) {
        const txt = contents
          .map(c => (c?.doc?.body ? (c.doc.body.textContent || '') : ''))
          .join(' ').replace(/\s+/g, ' ').trim()
        return txt.length >= 200
      }
    } catch (e) { /* fall through to the cached flag */ }
    return sectionHasText
  }

  view.addEventListener('relocate', e => {
    // Suppress any relocate that fires BEFORE we've emitted 'ready' for this book
    // (the chrome doesn't know the book identity/toc yet — a pre-ready relocated is
    // out of order and the resume seam would mis-save on it). init()'s first relocate
    // lands AFTER ready (see paperOpen ordering), so real positions still flow.
    if (!readyEmitted) return
    const d = e.detail || {}
    // The engine's live per-page fraction is (page-1)/(pages-2); it degenerates to NaN
    // when a section is a single page (pages===2). Prefer it when finite, else fall back
    // to the section's start fraction so progress stays monotonic and well-formed.
    let fraction = d.fraction
    if (!Number.isFinite(fraction)) {
      const secFractions = view.getSectionFractions?.() || []
      const secIndex = d.section?.current
      const f = secFractions?.[secIndex]?.fraction
      fraction = Number.isFinite(f) ? f : 0
    }
    const finite = (n, fb = 0) => (Number.isFinite(n) ? n : fb)
    // Activity provenance (see the flags declared above): programmatic (init/read-along) wins
    // over an explicit jump (paper.goTo), which wins over the bounded post-appearance-edit
    // window, which falls back to 'sequential' — the only cause that may credit reading
    // progress. Computed fresh per relocate so a flag cleared between two relocates never
    // bleeds from one into the next.
    const activityCause = programmaticNav ? 'programmatic'
      : jumpNav ? 'jump'
      : (Date.now() < layoutNavUntilMs) ? 'layout'
      : 'sequential'
    emit('relocated', {
      gen,                                       // THIS view's captured open-gen (closed over, not live)
      cfi: d.cfi ?? '',
      fraction,
      tocIndex: tocIndexByHref(d.tocItem?.href),
      chapterTitle: d.tocItem?.label ?? '',
      pageInChapter: finite(d.chapterLocation?.current),
      pagesInChapter: finite(d.chapterLocation?.total),
      percent: Math.round(fraction * 100),
      // A "text page" for the reading ruler = reflowable prose. FALSE for a whole
      // fixed-layout book (PDF/CBZ — every page is a fixed image/page) AND for a
      // reflowable book's cover/full-image section (little text). The ruler only dims
      // real text pages; a focus band over a PDF page or a cover reads as a bug. Recompute
      // from the live section (robust vs a relocate that races ahead of this section's 'load').
      textPage: !(currentView && currentView.isFixedLayout) && currentSectionHasText(),
      // Your Colosseum activity (Slice D8): true only for a proven fixed-layout book (CBZ/
      // PDF — see Reader2ActivityHelpers.js's header note for why that alone is trustworthy
      // physical-page evidence). ReaderShell reads this + pageInChapter for readingForm/pageKeys.
      isFixedLayout: !!(currentView && currentView.isFixedLayout),
      cause: activityCause,
    })

    // Read-along (Task 4): a READER-initiated relocate (wheel, drag, page turn, TOC/search/
    // bookmark/annotation jump) emits 'manualNavigation' so the controller detaches audio
    // follow. A move WE initiated (init / navigateReadAlong / ensureReadAlongVisible) is tagged
    // programmatic and stays silent — the return-to-narration path must not detach itself.
    if (jumpNav || (!programmaticNav && Date.now() < readerGestureUntil)) {
      readerGestureUntil = 0
      emit('manualNavigation', { gen })
    }
  })

  view.addEventListener('load', e => {
    const { doc, index } = e.detail || {}
    if (doc) attachSelection(view, doc, index, gen)   // gen: this view's captured open-gen
    if (doc) collapseSpacerParagraphs(doc)            // Calibre &nbsp;-shim cleanup (2026-07-20)
    // Is this section real prose or a cover/full-image page? Cheap heuristic: how much
    // visible text the body carries. Covers/title-image pages have ~none; chapters have lots.
    // Reported on the next relocate so the reading ruler skips non-text pages.
    const txt = (doc && doc.body ? (doc.body.textContent || '') : '').replace(/\s+/g, ' ').trim()
    sectionHasText = txt.length >= 200
  })

  view.addEventListener('create-overlay', () => reAddAnnotations())

  view.addEventListener('show-annotation', e => {
    const { value, range } = e.detail || {}
    // GUARD (Task 2 carry-forward b): a click that BOTH ends a text selection AND lands on
    // an existing highlight would otherwise fire 'selection' AND 'highlightTapped' — dueling
    // popovers (the delete menu opening over a fresh selection). If there's a live selection,
    // bail: the selection path owns this click. Check the note's own document first (the
    // selection lives in the section iframe), then the top window (book.js mirrors this).
    const selDoc = (range && range.startContainer) ? range.startContainer.ownerDocument : null
    const selText = (selDoc && selDoc.getSelection && selDoc.getSelection().toString())
                 || (window.getSelection && window.getSelection().toString()) || ''
    if (selText) return
    const found = [...annotations.values()].find(a => a.value === value)
    const rect = range ? clientRectOf(range, range.startContainer?.ownerDocument) : null
    emit('highlightTapped', { gen, id: found?.id ?? null, rect })   // gen-stamped (re-review #2)
  })


  view.addEventListener('footnote', ({detail:{text,range}}) => {
    if (gen===openGen && text) emit('footnote',{gen,html:text,rect:clientRectOf(range,range.startContainer.ownerDocument)})
  })
}

// ---------------------------------------------------------------------------
// read-along (Task 4) — non-destructive alignment painting + canonical navigation.
// The pure paint/resolve logic lives in alignment_text.js (createReadAlongPainter); these
// supply it the LIVE platform: on-screen publication sections, a publication Overlayer wash/emphasis
// layer per section, and word-clone geometry. No model, SQLite, matching, job, or playback
// authority ever enters here (design §"Reader2 paper bridge": QML paints, C++ decides).
// ---------------------------------------------------------------------------
const beginProgrammatic = () => { programmaticDepth++; programmaticNav = true }
const endProgrammatic = () => setTimeout(() => {
  programmaticDepth = Math.max(0, programmaticDepth - 1)
  if (programmaticDepth === 0) programmaticNav = false
}, 0)
const runProgrammatic = async fn => {
  beginProgrammatic()
  try { return await fn() } catch (e) { /* navigation is best-effort */ } finally { endProgrammatic() }
}

// Use the document's own highlights for ink changes, without wrapping EPUB text.
const narrationColours = {
  gold: ['#f5cb78', '#f5cb78'],
  grey: ['#8c8c9b', '#9a9aa8'], blue: ['#64a0ff', '#7ab0ff'],
  yellow: ['#ffe664', '#fff090'], green: ['#64c878', '#7ad890'],
  pink: ['#ff82aa', '#ff9abe'], orange: ['#ffb450', '#ffc878'],
}

const narrationInk = colour => {
  const palette = narrationColours[colour] || narrationColours.gold
  if (appearance.isDark !== false) return palette[1]
  return ({gold:'#8c5107',grey:'#565665',blue:'#174c9b',yellow:'#755900',
    green:'#176533',pink:'#9a2050',orange:'#96430a'})[colour] || '#8c5107'
}

// One dedicated Overlayer per section doc, SEPARATE from publication's annotation overlay so
// clear() never disturbs a reader's highlights. Built lazily; the empty SVG lingering in the
// body after clear is inert (publication leaves its own annotation SVG the same way).
const makeReadAlongOverlay = doc => {
  const layer = new Overlayer(doc)
  try { (doc.body || doc.documentElement).appendChild(layer.element) } catch (e) {}
  const toRange = rd => { const r = doc.createRange(); r.setStart(rd.startNode, rd.startOffset); r.setEnd(rd.endNode, rd.endOffset); return r }
  const win = doc.defaultView
  const registry = win?.CSS?.highlights
  const css = registry && win.Highlight && doc.head
    ? doc.createElementNS('http://www.w3.org/1999/xhtml', 'style') : null
  if (css) doc.head.appendChild(css)
  let timer, lastRules
  const mark = (name, ...ranges) => registry.set('colosseum-' + name, new win.Highlight(...ranges))
  const styleInk = ink => {
    const bg = appearance.theme?.bg || '#101114'
    const fg = appearance.theme?.fg || '#efe9df'
    const rules = [
      '::highlight(colosseum-dim){color:color-mix(in srgb,' + fg + ' 55%,' + bg + ')}',
      '::highlight(colosseum-ink){color:' + ink + '}',
      '::highlight(colosseum-block){background-color:' + ink + ';color:' + bg + '}',
    ].join('\n')
    if (lastRules !== rules) { css.textContent = rules; lastRules = rules }
  }
  // Advance the leading edge within the spoken word. Each new audio cue
  // cancels the old timer and supplies the authoritative range again.
  const flow = (range, sentence, ms) => {
    const prefix = sentence ? toRange(sentence) : range.cloneRange()
    const node = range.startContainer, start = range.startOffset
    const text = range.toString()
    const moving = node === range.endContainer && ms > 60 &&
      !win.matchMedia('(prefers-reduced-motion: reduce)').matches
    const offsets = [0]
    if (moving) for (const ch of text) offsets.push(offsets.at(-1) + ch.length)
    const count = offsets.length - 1
    const began = win.performance.now()
    const step = () => {
      const n = count ? Math.min(count, 1 + Math.floor((win.performance.now() - began) * count / ms)) : 0
      if (n < count) prefix.setEnd(node, start + offsets[n])
      else prefix.setEnd(range.endContainer, range.endOffset)
      mark('ink', prefix)
      if (n < count) timer = win.setTimeout(step, Math.max(16, ms / count))
    }
    step()
  }
  return {
    draw(kind, rd, { colour, effect, sentence, durationMs }) {
      try {
        const range = toRange(rd)
        const ink = narrationInk(colour)
        const wash = (narrationColours[colour] || narrationColours.gold)[0]
        if (css) {
          styleInk(ink)
          if (kind === 'sentence' && effect === 'spotlight') {
            const before = doc.createRange(), after = doc.createRange()
            before.selectNodeContents(doc.body); after.selectNodeContents(doc.body)
            before.setEnd(range.startContainer, range.startOffset)
            after.setStart(range.endContainer, range.endOffset)
            mark('dim', before, after)
            return
          }
          if (effect === 'flow') {
            if (kind === 'word') flow(range, sentence, durationMs)
            return
          }
          if (kind === 'word') {
            mark(effect === 'highlight' ? 'block' : 'ink', range)
            if (effect === 'underline') layer.add('readalong-line', range, Overlayer.underline, { color: ink })
            if (!['squiggly', 'strikethrough'].includes(effect)) return
          }
        }
        const line = kind === 'word' && ['underline', 'squiggly', 'strikethrough'].includes(effect)
        if (!line) layer.add('readalong-' + kind, range, Overlayer.highlight,
          { color: wash + (kind === 'sentence' ? '30' : '61') })
        if (line) layer.add('readalong-line', range, Overlayer[effect], { color: ink })
      } catch (e) { /* stale section during navigation */ }
    },
    clear() {
      if (timer != null) { win.clearTimeout(timer); timer = null }
      if (css) for (const k of ['ink', 'dim', 'block']) registry.delete('colosseum-' + k)
      for (const k of ['sentence', 'word', 'line']) {
        try { layer.remove('readalong-' + k) } catch (e) {}
      }
    },
  }
}

// The word's page-space rect (doc-relative, scroll-corrected) so the enlarged clone sits over
// the word without touching the text flow. Bench-tuned geometry; null on failure.
// Borrow a little of each neighbouring space on the same line. Only move
// paint copies of plain text. Never split text nodes or shift EPUB positions.
const narrationRoom = (doc, rd, box, css, scale) => {
  const size = parseFloat(css.fontSize)
  const gap = Math.max(0, (parseFloat(css.wordSpacing) || 0) - 0.05 * size)
  const node = rd.startNode
  const neighbours = []
  const side = dir => {
    const right = dir > 0
    const bound = right ? rd.endOffset : rd.startOffset
    const text = node.nodeValue
    const edge = text[bound - (right ? 0 : 1)]
    const limit = Math.min(size * 0.85, box.width * (scale - 1) / 2)
    if (rd.endNode !== node || css.direction !== 'ltr' || !edge || !/\s/.test(edge)) return 0
    if (limit <= gap) return limit
    const items = []
    const probe = doc.createRange()
    let cursor = bound, previous = box, room = 0
    for (let i = 0; i < 8 && room < limit; ++i) {
      const chunk = right ? text.slice(cursor, cursor + 160) : text.slice(Math.max(0, cursor - 160), cursor)
      const match = right ? /^\s+(\S+)/.exec(chunk) : /(\S+)\s+$/.exec(chunk)
      if (!match || match[0].length >= 160) break
      cursor += dir * match[0].length
      probe.setStart(node, right ? cursor - match[1].length : cursor)
      probe.setEnd(node, right ? cursor : cursor + match[1].length)
      const rects = probe.getClientRects()
      if (!rects.length) break
      const r = rects[0]
      if (Math.abs(r.top - box.top) > 2) {
        // Paragraph margins can be outside the visible column.
        room += Math.min(size * 0.45, gap + 3)
        break
      }
      const space = right ? r.left - previous.right : previous.left - r.right
      if (space < 0) break
      room += Math.max(0, space - size * 0.3)
      if (room >= limit || rects.length !== 1) break
      items.push({ text: match[1], left: r.left, width: r.width, used: room })
      previous = r
    }
    const amount = Math.min(limit, room)
    for (const item of items)
      if (item.used < amount) neighbours.push({ ...item, shift: dir * (amount - item.used) })
    return amount
  }
  return { leftRoom: side(-1), rightRoom: side(1), neighbours }
}
const measureReadAlong = (doc, rd, colour, scale) => {
  try {
    const range = doc.createRange()
    range.setStart(rd.startNode, rd.startOffset); range.setEnd(rd.endNode, rd.endOffset)
    const r = range.getBoundingClientRect()
    const win = doc.defaultView || {}
    const css = win.getComputedStyle(rd.startNode.parentElement)
    if (!r.width || !r.height || range.getClientRects().length !== 1) return { split: true }
    const size = parseFloat(css.fontSize)
    const room = narrationRoom(doc, rd, r, css, scale)
    const maxHeightScale = Math.max(1, (parseFloat(css.lineHeight) || size * 1.5) / size)
    return { left: r.left + (win.scrollX || 0), top: r.top + (win.scrollY || 0), width: r.width, height: r.height,
      font: css.font || [css.fontStyle, css.fontWeight, css.fontSize, css.fontFamily].join(' '),
      ...room, maxHeightScale, neighbourInk: css.color, scrollX: win.scrollX || 0,
      spacing: css.letterSpacing, ink: narrationInk(colour), bg: appearance.theme?.bg ?? '#000000' }
  } catch (e) { return { split: true } }
}

// The on-screen rendered sections, each tagged with its spine href (publication's section id =
// the manifest-relative href). The painter matches a cue's spineHref against these.
const spineHrefForIndex = index => {
  try { const sec = currentView?.book?.sections?.[index]; return sec ? (sec.id || '') : '' }
  catch (e) { return '' }
}
const readAlongSections = () => {
  try {
    return (currentView?.renderer?.getContents?.() || [])
      .map(c => ({ doc: c.doc, spineHref: spineHrefForIndex(c.index) }))
      .filter(s => s.doc)
  } catch (e) { return [] }
}

const toDomRange = (doc, rd) => {
  const range = doc.createRange()
  range.setStart(rd.startNode, rd.startOffset); range.setEnd(rd.endNode, rd.endOffset)
  return range
}
const parseArg = json => { try { return JSON.parse(json) } catch (e) { return null } }

let motionLayer, motionCue, motionStyle = {}, motionRetry
const dropMotion = () => {
  clearTimeout(motionRetry)
  motionLayer?.dispose()
  motionLayer = motionCue = null
}
const renderMotion = (cue, retries = 8) => {
  clearTimeout(motionRetry)
  if (!appearance.cinema || !window.anime?.animate || !cue.word || !motionStyle.motion) {
    dropMotion()
    readAlong?.paint(cue)
    return
  }
  motionCue = cue
  const resolve = span => span && readAlong?.resolveLocation({
    spineHref: cue.spineHref, canonicalStart: span.start, canonicalEnd: span.end
  })
  const hit = resolve(cue.word)
  if (!hit) {
    if (retries) motionRetry = setTimeout(() => renderMotion(cue, retries - 1), 60)
    else dropMotion()
    return
  }
  const {doc} = hit
  const word = toDomRange(doc, hit.range)
  if (!doc.defaultView?.CSS?.highlights || !doc.defaultView.Highlight ||
      word.getClientRects().length !== 1) {
    dropMotion()
    readAlong.paint(cue)
    return
  }
  if (motionLayer?.doc !== doc) {
    motionLayer?.dispose()
    readAlong.clear()
    motionLayer = createNarrationLayer(doc, window.anime)
  }
  const sentence = resolve(cue.sentence)
  const effect = motionStyle.motion
  motionLayer.show({
    id: [effect, cue.word.start, cue.word.end].join('/'), effect, word,
    sentence: sentence ? toDomRange(doc, sentence.range) : word, body: doc.body,
    paused: motionStyle.paused, duration: Math.max(60, cue.durationMs || 250)
  })
}
const paperSetReadAlongStyle = json => {
  motionStyle = parseArg(json) || {}
  readAlong?.setStyle(appearance.cinema ? {mode:'word',effect:'underline',colour:'grey',word:true} : motionStyle)
  if (motionCue && motionLayer) renderMotion(motionCue)
}
const paperPaintReadAlong = json => { const cue = parseArg(json); if (cue) renderMotion(cue) }
const paperClearReadAlong = () => { dropMotion(); readAlong?.clear() }

const reflowMotion = () => {
  const cue = motionCue
  dropMotion()
  if (cue && appearance.cinema) {
    motionCue = cue
    motionRetry = setTimeout(() => {
      renderMotion(cue)
      const hit = readAlong?.resolveLocation({spineHref: cue.spineHref,
        canonicalStart: cue.word.start, canonicalEnd: cue.word.end})
      if (hit) followRange(hit, true)
    }, 80)
  }
}
window.addEventListener('resize', reflowMotion)

const followRange = (hit, jump) => {
  const renderer = currentView.renderer
  const range = toDomRange(hit.doc, hit.range)
  const container = hit.doc.scrollingElement
  const frame = hit.doc.defaultView?.frameElement
  if (!appearance.cinema || !renderer?.scrolled || renderer.vertical || !container || !frame)
    return runProgrammatic(() => renderer?.scrollToAnchor?.(range))
  const y = range.getBoundingClientRect().top
  const h = container.clientHeight
  if (!jump && y > h * .3 && y < h * .55) return
  const top = Math.max(0, container.scrollTop + y - h * .41)
  if (Math.abs(top - container.scrollTop) < 2) return
  if (!jump && Date.now() < readerGestureUntil) return
  readerGestureUntil = 0
  container.scrollTo({top, behavior: jump || matchMedia('(prefers-reduced-motion: reduce)').matches ? 'instant' : 'smooth'})
}


// ensureReadAlongVisible(location): bring a resolved canonical location into the comfort zone
// with a MINIMAL publication scroll — programmatic, so no manualNavigation. No text mutation.
const paperEnsureReadAlongVisible = json => {
  const loc = parseArg(json)
  if (!loc || !readAlong || !currentView) return
  const hit = readAlong.resolveLocation(loc)
  if (!hit) return                                 // off-screen/unresolvable — the controller decides
  followRange(hit, false)
}

// navigateReadAlong(location): programmatically move the view to a canonical location (the
// double-click-to-seek RETURN path). PROGRAMMATIC → must NOT emit manualNavigation. If the
// section is on screen we comfort-scroll to the range; otherwise we goTo the spine section and
// resolve the range in the freshly-rendered doc (publication calls the anchor fn with the new doc).
const paperNavigateReadAlong = json => {
  const loc = parseArg(json)
  if (!loc || !currentView) return
  const hit = readAlong && readAlong.resolveLocation(loc)
  if (hit) {
    followRange(hit, true)
    return
  }
  runProgrammatic(async () => {
    const resolved = currentView.book?.resolveHref?.(String(loc.spineHref || '').split('#')[0])
    if (resolved && Number.isFinite(resolved.index)) {
      await currentView.renderer?.goTo?.({
        index: resolved.index,
        anchor: docNew => {
          try {
            const rd = AT && AT.resolveCanonicalSpan(AT.canonicalWalk(docNew.body || docNew), loc.canonicalStart, loc.canonicalEnd)
            return rd ? toDomRange(docNew, rd) : 0
          } catch (e) { return 0 }
        },
      })
    } else {
      await currentView.goTo?.(String(loc.spineHref || '').split('#')[0])
    }
  })
}

// ---------------------------------------------------------------------------
// commands DOWN — window.paper.*
// ---------------------------------------------------------------------------
// Drop a <publication-view> WE appended once a newer open superseded us: close+remove it, and
// null currentView ONLY if it still points at ours (a newer open may already own currentView,
// and we must never yank the newest book's view out from under it). Used at the two abort
// points that come after the view is mounted (post view.open, post view.init).
const removeSupersededView = view => {
  try { view.close?.() } catch (e) { /* vendor teardown best-effort */ }
  try { view.remove() } catch (e) { /* already detached */ }
  if (currentView === view) currentView = null
}

const paperOpen = async (path, cfi, gen) => {
  // annotations/flatToc/readyEmitted belong to the previous book — reset them (below, in try).
  readyEmitted = false
  // The open's generation is QML-ISSUED (re-review #2): ReaderShell hands us the gen it will
  // wait for and we ECHO it on every book-scoped emit — QML can then match 'ready' exactly to
  // the open it asked for (no adoption). QML's counter is monotonic, so superseded() below
  // keeps working. The +1 fallback covers the browser bench, which opens without a gen.
  openGen = Number.isFinite(gen) ? gen : openGen + 1
  // Capture THIS open's gen in a local. The relocate listener + the ready emit below close
  // over `myGen`, NOT the live module `openGen` — so a stale relocate from a PREVIOUS book
  // (fired after a later open already bumped openGen) carries the OLD book's gen and is
  // correctly dropped by ReaderShell. Reading openGen live would stamp it with the NEW gen
  // and defeat the guard (the exact race it exists to close). Declared OUTSIDE the try so the
  // catch's 'error' emit can gen-tag with `myGen` and superseded() can close over it.
  const myGen = openGen
  // CANCEL-STALE-OPEN (the biggest fix): a newer paperOpen (book B) bumps openGen. After EVERY
  // await below we re-check superseded() — a slow open of book A (a big PDF) whose awaits
  // resolve AFTER B opened must NOT mount its view over B, emit a stale 'ready', or emit a
  // stale 'error'. When true we abort cleanly: tear down any view we appended and RETURN,
  // leaving currentView / state owned by the newest open only.
  const superseded = () => myGen !== openGen
  try {
    // Teardown the PREVIOUS book first (open A -> Esc -> open B): without this the
    // old <publication-view> stays in the DOM and its relocate/selection listeners keep
    // firing stale events into our seam. close() destroys+removes the renderer and
    // its book iframes (whose docs carry the pointerup/selectionchange listeners) and
    // clears view internal state; remove() drops the <publication-view> element itself.
    if (currentView) {
      try { currentView.close?.() } catch (e) { /* vendor teardown best-effort */ }
      try { currentView.remove() } catch (e) { /* already detached */ }
      currentView = null
    }
    annotations.clear()
    flatToc = []
    dropMotion()
    try { readAlong?.invalidate() } catch (e) {}   // a previous book's paint/caches can't cross over

    let file
    if (typeof window.bridge?.filesReadBlob === 'function') {
      file = await window.bridge.filesReadBlob(path)
      if (superseded()) return
    } else {
    if (!window.bridge || typeof window.bridge.filesRead !== 'function')
      throw new Error('bridge.filesRead is not available')
    // Timeout guard: the native callback normally fires within a few ms, but if the
    // C++ seam never answers (bridge torn down mid-open, wedged NAM, etc.) the await
    // would hang paperOpen silently. Reject after 8s so the catch below emits an
    // 'error' event the chrome can surface, instead of a dead reader.
    const b64 = await new Promise((resolve, reject) => {
      let settled = false
      const timer = setTimeout(() => {
        if (settled) return
        settled = true
        reject(new Error('filesRead timed out (8s) for ' + path))
      }, 8000)
      try {
        window.bridge.filesRead(path, (data) => {
          if (settled) return
          settled = true
          clearTimeout(timer)
          resolve(data)
        })
      } catch (e) {
        if (settled) return
        settled = true
        clearTimeout(timer)
        reject(e)
      }
    })
    if (superseded()) return                      // a newer open replaced us during filesRead
    if (!b64) throw new Error('no book bytes for ' + path)

    const name = String(path).split(/[\\/]/).pop() || String(path)
    file = base64ToFile(b64, name)
    }
    const book = await makeBook(file)
    if (superseded()) { book.destroy?.(); return }

    const view = document.createElement('publication-view')
    document.body.append(view)
    currentView = view
    wireView(view, myGen)

    await view.open(book)
    if (superseded()) { removeSupersededView(view); return }  // switched during view.open — never mount over B
    flatToc = flattenToc(view.book?.toc)
    applyAppearance()                             // set flow/margins/bg/styles before first paint

    // Attach a REAL start `fraction` to each toc entry from the publication’s per-section
    // fractions (getSectionFractions() is available right after open() — SectionProgress
    // is built there, before init()). We resolve each toc href to its spine-section index
    // and read that section's start fraction. This makes railTicks emit TRUE chapter
    // marks (it already prefers t.fraction) instead of even spacing, and keeps the
    // Contents current-row logic index-based. Best-effort + guarded: if a book can't map
    // a href (or exposes no section fractions), we simply omit `fraction` for that entry
    // and railTicks falls back to even spacing — never throw out of 'ready'.
    let secFractions = []
    try { secFractions = view.getSectionFractions?.() || [] } catch (e) { secFractions = [] }
    const tocForReady = flatToc.map(t => {
      const entry = { index: t.index, label: t.label, href: t.href }
      try {
        const resolved = view.book?.resolveHref?.(t.href)
        const si = (resolved && Number.isFinite(resolved.index)) ? resolved.index : -1
        const f = si >= 0 ? secFractions[si]?.fraction : undefined
        if (Number.isFinite(f)) entry.fraction = f
      } catch (e) { /* leave fraction off → even-spacing fallback in railTicks */ }
      return entry
    })

    // Emit 'ready' BEFORE init(). init() fires the book's FIRST relocate; the resume
    // seam saves progress on 'relocated', so the chrome must already know the book
    // identity/toc (which 'ready' carries) when that first relocated lands. ready's
    // payload is fully available here — right after open() + flattenToc. Setting
    // readyEmitted lets the relocate handler (gated above) start emitting from init on.
    emit('ready', {
      gen: myGen,                                 // this open's captured gen; ReaderShell sets currentGen from it
      toc: tocForReady,
      metadata: view.book?.metadata ?? {},
      sections: view.book?.sections?.length ?? 0,
    })
    readyEmitted = true

    // Wrap the initial position in a programmatic tag so its first relocate does NOT emit
    // 'manualNavigation' — the book opening isn't a reader-initiated navigation.
    beginProgrammatic()
    try {
      if (cfi) await view.init({ lastLocation: cfi })
      else await view.init({})                      // pushState(0) + first page (single advance)
    } finally { endProgrammatic() }
    if (superseded()) { removeSupersededView(view); return }  // switched during view.init
  } catch (e) {
    if (superseded()) return                       // a newer open owns the surface now — its errors, not ours
    console.error('[paper] open failed', e)
    emit('error', { gen: myGen, message: String(e?.message || e) })
  }
}

// Page turns: fire-and-forget on the renderer, animation disabled -> cannot hang the paint loop.
const paperNext = () => { markReaderGesture(); currentView?.renderer?.next() }
const paperPrev = () => { markReaderGesture(); currentView?.renderer?.prev() }

const paperGoTo = target => {
  if (!currentView) return
  let t = target
  try { t = JSON.parse(target) } catch (e) { /* plain cfi/href string */ }
  // Tag the resulting relocate 'jump' (activity provenance) — this is the ONE function every
  // TOC/search/bookmark/scrub-rail jump funnels through. Fire-and-forget stays fire-and-forget
  // (the caller never awaits this); we just internally await the navigation promise so the tag
  // outlives it, then clear on the next tick (mirrors runProgrammatic's own pattern above).
  beginJumpNav()
  const nav = (typeof t === 'number') ? currentView.goToFraction(t) : currentView.goTo(t)
  Promise.resolve(nav).catch(() => { /* navigation is best-effort */ }).finally(() => endJumpNav())
}

const paperSetAppearance = json => {
  try {
    const a = JSON.parse(json)
    appearance = {
      ...appearance, ...a,
      theme: { ...appearance.theme, ...(a?.theme || {}) },
    }
  } catch (e) { console.warn('[paper] bad appearance json', e) }
  // Arm the bounded 'layout' activity-provenance window BEFORE reflowing — see its
  // declaration above for why this is best-effort/bounded rather than depth-counted.
  tagLayoutRelocate()
  applyAppearance()
  reflowMotion()
}

// Cap the number of hits we collect + ship to the UI thread. A common word ("the")
// matches THOUSANDS of times; collecting them all builds a giant JSON that is parsed on
// the GUI thread (a stall) and floods a list nobody scrolls to the end of. So we stop at
// SEARCH_RESULT_CAP and set `capped` — and, crucially, BREAK out of the async generator so
// the parser stops scanning the rest of the book (the generator's return() tears it down).
const SEARCH_RESULT_CAP = 300

const paperSearch = async query => {
  if (!currentView) return
  const q = String(query || '').trim()
  if (!q) return
  const searchGen = openGen        // the open this search belongs to (cross-book drop, mirrors relocate)
  const results = []
  let capped = false
  try {
    for await (const r of currentView.search({ query: q, index: null })) {
      if (r === 'done') break
      if (!r || typeof r !== 'object') continue
      if ('progress' in r) continue
      if (r.subitems) {
        for (const s of r.subitems) {
          if (results.length >= SEARCH_RESULT_CAP) { capped = true; break }
          results.push({ cfi: s.cfi, excerpt: s.excerpt ?? '', chapterTitle: r.label ?? '' })
        }
      } else if (r.cfi) {
        results.push({ cfi: r.cfi, excerpt: r.excerpt ?? '', chapterTitle: '' })
      }
      // At/over the cap → stop iterating the generator (don't scan the whole book).
      if (results.length >= SEARCH_RESULT_CAP) { capped = true; break }
    }
    if (searchGen !== openGen) return   // book switched mid-search → drop these (now stale) results
    emit('searchResults', { gen: searchGen, query: q, results, count: results.length, capped, done: true })
  } catch (e) {
    if (searchGen !== openGen) return   // superseded → don't surface a stale search error either
    emit('error', { gen: searchGen, message: 'search failed: ' + String(e?.message || e) })
  }
}

const paperClearSearch = () => { currentView?.clearSearch?.() }

const paperAddHighlight = json => {
  try {
    const { id, cfi, color } = JSON.parse(json)
    const ann = { id, value: cfi, type: 'highlight', color: color || '#ffd70066' }
    annotations.set(id, ann)
    currentView?.addAnnotation(ann)
  } catch (e) {
    // gen-stamped (re-review #3): an UNSTAMPED error delivered during a later book's pre-ready
    // window would classify as that book's failed open shell-side. This is a book-scoped
    // operational error of the CURRENT open — stamp it so errorDisposition routes it right.
    emit('error', { gen: openGen, message: 'addHighlight failed: ' + String(e?.message || e) })
  }
}

const paperRemoveHighlight = id => {
  const ann = annotations.get(id)
  if (!ann) return
  currentView?.deleteAnnotation(ann)
  annotations.delete(id)
}

const paperClearSelection = () => { currentView?.deselect?.() }

// Profile transitions can leave the reader mounted while the account-owned stores
// are being replaced. Scrub the web surface before a new profile is exposed: bump
// openGen so every pending paperOpen/search/relocate continuation becomes stale,
// close and remove the live publication view, and clear all per-book JS caches. This is
// intentionally silent; ReaderShell has already invalidated its own QML generation.
const paperScrub = () => {
  openGen += 1
  readyEmitted = false
  flatToc = []
  annotations.clear()
  dropMotion()
  try { readAlong?.invalidate() } catch (e) { /* best-effort cache teardown */ }
  if (currentView) {
    try { currentView.close?.() } catch (e) { /* best-effort teardown */ }
    try { currentView.remove() } catch (e) { /* already detached */ }
    currentView = null
  }
  // A superseded view should already have been removed above. Remove any detached
  // publication nodes left by a vendor failure so old book DOM cannot remain visible.
  for (const view of Array.from(document.querySelectorAll('publication-view'))) {
    try { view.close?.() } catch (e) {}
    try { view.remove() } catch (e) {}
  }
}

// ---------------------------------------------------------------------------
// bridge readiness — QWebChannel's handshake is async, so window.bridge may not
// exist the instant the glue finishes loading. Wait for it (bounded) before we
// announce glueLoaded, so the C++ seam actually receives the event (and every
// later emit has a live bridge). In the browser bench window.bridge is defined
// synchronously by mock_bridge.js, so this resolves immediately.
// ---------------------------------------------------------------------------
const bridgeReady = () =>
  !!(window.bridge && typeof window.bridge.paperEvent === 'function')

const waitForBridge = (timeoutMs = 5000) => new Promise((resolve) => {
  if (bridgeReady()) return resolve(true)
  const start = Date.now()
  const iv = setInterval(() => {
    if (bridgeReady()) { clearInterval(iv); resolve(true) }
    else if (Date.now() - start > timeoutMs) { clearInterval(iv); resolve(false) }
  }, 25)
})

// ---------------------------------------------------------------------------
// boot — load the vendor entry modules by DYNAMIC import (file:// safe), then
// publish window.paper and announce glueLoaded. Ordering matters: view.js must
// register <publication-view> and Overlayer must be assigned BEFORE any book opens,
// and window.paper must exist BEFORE glueLoaded so the shell's open-on-glue works.
// ---------------------------------------------------------------------------
const boot = async () => {
  const mod = rel => new URL(rel, window.location.href).toString()

  Overlayer = (await import(mod('./view.js'))).Overlayer
  // read-along (Task 4): the shared canonical module + the single paint state machine, wired
  // to the LIVE view (on-screen sections, a publication Overlayer layer, and clone geometry).
  try {
    AT = await import(mod('./alignment_text.js'))
    readAlong = AT.createReadAlongPainter({
      sections: readAlongSections,
      makeOverlay: makeReadAlongOverlay,
      measure: measureReadAlong,
      emit,
      getGen: () => openGen,
    })
  } catch (e) { console.warn('[paper] read-along module load failed (alignment disabled)', e) }

  window.paper = {
    open: (path, cfi, gen) => paperOpen(path, cfi ?? '', gen),
    next: paperNext,
    prev: paperPrev,
    goTo: paperGoTo,
    setAppearance: paperSetAppearance,
    search: paperSearch,
    clearSearch: paperClearSearch,
    addHighlight: paperAddHighlight,
    removeHighlight: paperRemoveHighlight,
    clearSelection: paperClearSelection,
    scrub: paperScrub,
    // read-along (Task 4) — alignment presentation. Consume canonical locations only.
    setReadAlongStyle: paperSetReadAlongStyle,
    paintReadAlong: paperPaintReadAlong,
    clearReadAlong: paperClearReadAlong,
    ensureReadAlongVisible: paperEnsureReadAlongVisible,
    navigateReadAlong: paperNavigateReadAlong,
  }

  await waitForBridge()
  emit('glueLoaded', {})
}

boot().catch(e => {
  console.error('[paper] boot failed', e)
  emit('error', { message: 'boot failed: ' + String(e?.message || e) })
})
