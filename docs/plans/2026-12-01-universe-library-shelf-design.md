# Universe library shelf: design

Date: 2026-12-01. Status: look approved by Hemanth; this document is for his approval before any build. Reference spike: `docs/mockups/universe-library-3d/` (scene, settings and approved renders).

## Why

A book-heavy Universe (Middle-earth, Percy Jackson, Dune, Star Trek, Star Wars) currently shows its books as a stack of separately titled bookcases, plus loose rows in "Beyond the Saga". The franchise reads as many small stops, not one collection, and the bookcase is a flat painted image stretched to fit. Hemanth called it "disgusting".

The aim: **one library you walk down**. It is a single piece of real-looking furniture where the covers are the art and the shelving itself shows where one series ends and the next begins. "Realism in our widgets at all costs."

## Goals

1. One continuous library per Universe that holds every book category: today's `bookGroups` plus every book shelf now in Beyond the Saga, in profile order.
2. The furniture marks the categories: each category gets its own compartment, and its name is lettered in gilt on the rail above it.
3. Photographic realism: real wood grain, warm under-shelf lamps, shadows, books with thickness. Built in Qt Quick 3D, the engine the Dexter Tribute already uses.
4. Books face out at the catalogue's thumbnail size (about 125 px wide at 1280×720). The library grows taller as needed, and you scroll down it.
5. Clicking a book does exactly what it does today, opening the exact Biblio entry.

## Non-goals (this build)

- Ivy or any greenery. It is part of the vibe, but it ships only after its own realism test passes ("if the grass looks like that I won't sleep"). The design leaves room for it at the cornice and outer sides, never over a cover.
- A zoom control.
- Tabs on books.
- Labels other than the category lettering: no cards, plaques or tooltips.
- Re-sorting categories or moving editions beside their works. Category order and content stay as the profile has them.
- Comics and manga. The fan and Flow widgets keep those.

## Anti-goals (a failure even if it works)

- Wood that reads as a gradient or a painted picture, or lamps that read as spotlight circles.
- Anything covering a book cover: lettering, effects, glow halos.
- The furniture drawing attention to the fact that one category has 3 books and another has 12.

## Approaches considered

| Approach | Verdict |
|---|---|
| HTML/CSS mock-up (GPT 6 Pro), later a 2D QML recreation | Rejected by Hemanth ("nah bro this ain't it"). Flat tiled wood with painted-on light can't reach a photographic look. |
| A pre-rendered photograph per Universe | Rejected (my call). Frozen: no hover, no reflow, a re-render for every catalogue change. |
| **Real-time Qt Quick 3D (chosen)** | Real light, shadows and wood material. Built from numbers, so it fits any count. Already proven in the Dexter Tribute. Hemanth approved the spike ("that is a masterpiece"). |

Layout options shown to Hemanth:
- A: one plank cut to each set's length.
- B: shelves and book sizes that change per row.
- **C: a built-in library wall with compartments.** Hemanth chose C: "we can have empty spots, that's a compromise".

## Decided by Hemanth

- One library per Universe; the shelving divides the categories ("the rows itself has to do that").
- Layout C, compartments, empty spots accepted.
- Real 3D realism, not HTML.
- Category text **is** used: "yes, we still use text to describe a category". Not cards: "just text, but with an exotic font", on textured paper "wherever the font is" (the World Map parchment). Cinzel was tried and rejected ("cinzel ain't right"). He picked the Palatino small-caps look from a lineup ("G"), which ships as Domitian.
- Books at thumbnail size with the wall growing tall, from his choice of "a zoom or auto-adjust to thumbnail size".
- The wood's colour is the colour of his reference photo, a polished rosewood door: "the color I hoped the bookshelf would have". It must not be darkened by dimming the light. He accepted the matched result as "good enough".

## The layout (packing rules)

Inputs: the ordered categories `[{ title, books }]`, and the available width, which is the page's content column. Lengths are in scene centimetres. One book is 23 cm tall; its width comes from its cover's aspect ratio.

1. **Capacity.** The scene scale is chosen so a book renders at the target thumbnail width (about 125 px). The column width then sets the wall's inner width; at 1280×720 that's about 103 cm, or five books.
2. A row's natural width is the sum of the book widths, plus a 3 cm gap between books, plus 3.5 cm padding at each end.
3. **Bands.** Walk the categories in order and fill a band (a horizontal strip of shelves) from left to right:
   - A category whose row fits in what is left of the current band joins it as a new compartment, separated by a 3 cm upright.
   - If it doesn't fit, close the band and start a new one.
   - A category too wide for the whole wall becomes a **tall compartment**: the fewest rows that fit, with the books split evenly, first row fullest. Its band is that many shelves tall. Later categories may join that band only if they need the same number of rows and fit beside it.
4. **Leftover width** in a band is shared equally among its compartments, so books get more air. Book size never changes.
5. Order is never changed. A small category can sit alone on a wide shelf; that's the accepted compromise.
6. Re-pack whenever the column width changes.

In tests, the rules give Middle-earth (32 books) 4 shelves at a wide wall, and Percy Jackson (57 books) 14 shelves at true size, with Companions & short fiction as one compartment three shelves tall. The reference implementation is `pack.py` in the spike folder.

## The furniture

- **Carcass:** stepped plinth; a four-part cornice; cheeks (sides) with raised pilaster faces.
- **Rails and shelves:**
  - Structural rails between bands are 5.2 cm deep, with a small display lip.
  - Inside a tall compartment, the shelves are thinner (1.8 cm), set back, and have no lip, so the rows read as one set.
- **Back wall:** vertical boards with hairline gaps over a near-black backing.
- **Uprights:** full band height, with raised faces.
- **Wood:** the Poly Haven `black_walnut_veneer_02` 2K scan (CC0) with a clear-coat polish, finished to the colour of Hemanth's reference photo: a polished rosewood door, glare-free around RGB (60–95, 45–69, 34–51). The brightness comes from the wood's own colour, not from extra light, so the covers keep their true colours. Exact values are in the spike README.

## Light

- **Lamps:** under the front of every shelf there is a warm (~2600 K) lamp line, visible as a gold strip, plus spot lamps about every 60 cm. They make the scalloped glow on the back boards, with light pooling on the shelf and darkness in the bottom corners.
- **Room:** a faint warm room light from the upper left lets the frame's grain and edges read.
- **Colour:** ACES tone curve, chosen because it keeps pale covers from washing out. No glow effect.
- **Engine limit:** a model can be lit by only about 15 lamps at once. Only lamps on shelves within or near the viewport are switched on, and they change as you scroll.

## Books

- Face-out, leaning back 8° against the back boards, 3.4 cm thick: cover boards, cream page block and spine, plus a soft contact shadow.
- Covers are matte-ish (roughness 0.62), so no glare.
- On hover or focus a book comes forward slightly (UNIVERSE_PAGE_LAW: "a cover can open slightly"). No tooltip.
- Activation calls the page's existing `activate(entry)`, which emits `bookRequested(entry)`. That route is unchanged.

## Category lettering

- The category title as it is in the catalogue, in **Domitian Bold set in small capitals**, on **a small aged-paper label**.
  - Palatino itself is a Windows font Colosseum can't ship. Domitian is a free Palatino-based family under the SIL Open Font License, from CTAN (`fonts/domitian/opentype`).
  - Ship `Domitian-Bold.otf` and its OFL text under `assets/fonts/domitian/`.
  - Domitian's true small capitals exist only in Roman, so the bold uses Qt's synthesized small capitals. That matches the approved look. Hemanth asked for textured paper "wherever the font is", using the same parchment as the dock's Colosseum World Map slide and the One Piece tribute.
  - The label is just wider than its name and about three-quarters of the rail's height, with a soft drop shadow so it sits proud of the wood.
  - The paper is painted with the World Map's recipe (`DockWorldMapMaterial.qml`, `foil` and `veins`): the warm parchment gradient (`#f4dfae` to `#d8b276`), mottling, fine fibre veins, and aged, darker edges like the East Blue atlas.
  - The builder should share that recipe rather than copy it.
- On the paper the ink is dark brown `#2a1709` (gold on light paper would vanish). Without paper, the fallback is gold `#f0c35a` with a dark engraved edge.
- **Drawn as 2D text over the 3D view, not inside it.** Each label is positioned by projecting its rail's corners with `View3D.mapFrom3DScene`. Inside the 3D scene, the tone curve turned the gold olive and barely brighter than the wood; Hemanth judged that version "really bad". As 2D text it is exactly the gold specified, crisp at any size, and "bold and visible against a brown background", as he asked.
- Centred on the rail front above the category's first row; scaled down to fit long names.
- No lettering on a tall compartment's later rows.

## Page integration

- **Placement:** the library replaces the Books section (`novelsSection`) and the book shelves in Beyond the Saga. The index-sidebar row stays "Books" and targets the library.
- **Scrolling:** the library is a page section exactly as tall as the wall. A View3D the size of the visible part stays pinned within it, and its straight-on camera moves with the page scroll. This avoids rendering a 5,000 px-tall offscreen texture.
- **Keyboard:** arrow keys move focus between books in reading order (left/right within a row, up/down between rows), keeping the focused book in view. Enter activates it.
- **When not to show it:** a Universe with no books shows no library section.
- **Automation and tests:** the current bookcase names each book `wizardingWork_<id>`. The library keeps that name on an invisible 2D hit item per book, laid over its projected position, so existing Lanista journeys and Qt Quick tests can still find and click books. The 3D pick is only for the mouse.
- **Narrow windows and Android:** the same rules apply at any width. A phone column gives two or three books per shelf. Check Android GPU cost on the T20 tablet before enabling it there; until then Android keeps today's bookcase.

## Edge cases

- **Banner-style covers:** some Apple Books images are 900×473 banners with the real cover centred on a white field, among them the editions in Lord of the Rings, Percy Jackson and A Song of Ice and Fire. Fix them in the catalogue assets by trimming the white once, rather than at runtime. `pack.py` has the trim rule (crop to non-white pixels, threshold 235).
- **A single book category:** a compartment one book wide, with its name scaled down to fit.
- **A very long category** (e.g. Star Trek's Enterprise & the Rise of the Federation, 16 books): a tall compartment of four rows.
- **A cover that fails to load:** a plain dark cover board in the book's place, never a gap.

## Performance

The scene redraws only while the camera or a hovered book moves; at rest it costs nothing. Scrolling must stay smooth at 1280×720 on Laptop 1. If it doesn't, reduce in this order:
1. Shadows only on lamps in view.
2. MSAA from very high to high.
3. Half-resolution shadow maps.

## Acceptance

- Middle-earth, Percy Jackson, Dexter (a single category of 8) and Star Wars (72 novels in 7 eras) each show one library: correct compartments, lettering on every category, nothing covering a cover.
- Resizing the window re-packs the wall without changing book size.
- Clicking or pressing Enter on any book opens the same Biblio entry as today.
- The "Books" index row scrolls to the library.
- Hemanth looks at it in the app and it matches the approved render `renders/08` (wood, paper labels, Domitian) and the layout of `renders/02`.
- Packing has deterministic tests, ported from `pack.py`: same input, same bands.

## Left to the builder

- Component names and file split. Suggested: `UniverseLibrary.qml`, plus a pure-JS `UniverseLibraryLayout.js` for packing so it can be tested.
- Exact hover motion.
- Lamp culling margins.
- Where the walnut texture ships: `assets/universes/library/`, 2K or 1K after a look check.

## Calls I made (Hemanth can veto any)

- The black-walnut scan finished to the photo's measured colour, with clear-coat polish; ACES; no glow; lamps every ~60 cm in a slightly less orange warm white (`#ffdcb8`).
- Lettering drawn in 2D over the scene.
- Dark-brown ink on the paper labels rather than gold; each label sized to its name, not to the rail.
- Signs as lettering on the rail above the category rather than below it.
- Continuation rows unlettered.
- Lone small categories centred on their shelf.
- Book thumbnail target of about 125 px; 3 cm gaps.
- Banner covers fixed in the catalogue, not at runtime.
