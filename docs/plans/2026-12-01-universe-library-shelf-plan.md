# Universe library shelf: build plan

- **Design (approved by Hemanth, 2026-12-01):** `docs/plans/2026-12-01-universe-library-shelf-design.md`.
- **Look reference:** `docs/mockups/universe-library-3d/`.
  - It holds the scene, the packer and every setting.
  - `renders/08` is the approved look: wood, light, paper labels and Domitian.
- **Builder:** Dots, on its own `dots/universe-library-*` branch.
- **Receiving review:** Claude, then Hemanth's eyes on Windows.

Ledgers this plan is held to:
- `docs/colosseum-test-verification.md` for tests.
- `docs/colosseum-lanista-verification.md` for runtime checks.

Every Lanista action below comes from that ledger's AVAILABLE list:

| Command | Used for |
|---|---|
| `ping` | readiness and capability probe |
| `ui-wait-for` | completion signals |
| `qml-get` | reading state |
| `ui-click` | clicking a book |
| `ui-scroll` | scrolling the page |
| `ui-keypress` | keyboard navigation |
| `dump-ui`, `ui-query` | finding items and their geometry |
| `lanista session run` | an isolated tagged session |
| `grab` | screenshots |

Universes boot directly with the existing dev route `COLOSSEUM_OPEN_UNIVERSE="<curated name>"` (`Main.qml`, `native/main.cpp`).

## What exists today

The Books section (`novelsSection`, objectName `wizardingNovelsSection`, in `qml/WizardingWorldPage.qml`) shows books three ways:

1. **One titled `WizardingBookcase` per category** (`BookcaseGroup`), from `bookGroups` and `companionBookGroups`.
2. **A flat painted continuous bookcase.** This applies only when the profile sets `continuousLibrary: true`, which today is only Star Trek (`qml/StarTrekUniverseData.js`). Its objectName is `wizardingContinuousLibrary`.
3. **Plain `CatalogueRow`s** for `bookShelves`. Further book rows live in other sections (Beyond the Saga, companions, continuations).

- **Activation:** every book goes through `root.activate(entry)`, which emits `bookRequested(entry)`.
- **Book item names:** each book is named `wizardingWork_<id>`. Seven existing Qt Quick tests rely on that name (`tst_WizardingWorld`, `tst_WizardingBond`, `tst_WizardingGhibli`, `tst_AnimeUniverseNaruto`, …).

## Slice order

1. Assets (font, wood, banner covers).
2. Packing rules as a tested pure module.
3. The 3D library component on its own.
4. Labels, clicks and names: the 2D layer pinned over the 3D view.
5. Page integration, replacing all three book presentations.
6. Scrolling, lamp culling and keyboard.
7. Roll-out across every book Universe, plus Android fallback.

---

### Slice 1: The library's assets are in the repo

**Purpose:** ship the font, the wood and fixed covers, so the library never needs a network download or shows a cover inside a white banner.

**Dependencies:** none.

**Implementation guidance:**
- **Font:** add `assets/fonts/domitian/Domitian-Bold.otf` and its OFL text, from CTAN `fonts/domitian/opentype/` (231 KB Roman, 189 KB Bold). Only Bold is needed.
- **Wood:** add `assets/universes/library/walnut_diff.jpg`, `walnut_rough.jpg` and `walnut_nor_gl.jpg`.
  - Source: Poly Haven `black_walnut_veneer_02` (CC0), from the API `https://api.polyhaven.com/files/black_walnut_veneer_02`.
  - Start at 1K. Use 2K only if the 1K render visibly loses grain at 1280×720.
- **Banner covers:** trim the white field off the banner-style Apple Books covers in `assets/universes/saga/`. These are the 900×473 images with a cover centred on white.
  - The rule is in `docs/mockups/universe-library-3d/pack.py`, `cover()`: crop to pixels with any channel ≤ 235.
  - Write the trimmed covers back under the same filenames, so no catalogue data changes.
  - Known members (5 in Lord of the Rings, 5 in Percy Jackson):
    - `b4a13a308a1d68fef291`
    - `874bf0edb559ffbdea9e`
    - `48ff7a207c5f1d3cb9be`
    - `42dfee9e8775fb737f3a`
    - `a063475185c0b42140bb`
    - `30c848ea42f708c5dd18`
    - `e9069a650a2e23d309a5`
    - `ed344b22bf9c7569de63`
    - `4e31adb377ac3bf36b17`
    - `4f782750a24912c420bd`
  - Scan every book cover in all profiles for the same 900×473 shape and fix all of them.

**Behavior to preserve:** every other cover is byte-identical. No profile JSON changes.

**Baseline:** list every book cover whose width/height ratio is ≥ 0.85. Expect at least the ten above.

**Focused tests:**
- Qt Test: not applicable (no C++).
- Qt Quick Test: add `tests/qml/tst_UniverseLibraryAssets.qml`.
  - It loads the font with `FontLoader` and expects status `Ready`.
  - It loads each texture with `Image` and expects status `Ready`.
  - For every book in `LiteraryUniverseData.js` profiles, the cover `Image.sourceSize` has width/height below 0.85.
- Existing harnesses: none.
- Negative control: temporarily restore one banner cover. The ratio check must name exactly that cover.

**Test seam status:** available (`qmltestrunner`, the same way every `tests/qml/tst_*.qml` Universe test runs).

**Lanista actions:** not applicable, because there is no assembled-app behaviour yet. The covers are re-checked in Slice 5's runtime.

**Completion signal:** not applicable.

**State / events / probes:** not applicable.

**Visual evidence:** one contact sheet of the trimmed covers, before and after.

**Regression paths:** the current Lord of the Rings and Percy Jackson pages still open their books (re-checked in Slice 5).

**Evidence artifacts:** Dots-Colosseum delivery record, plus the contact sheet.

**Bridge status:** not applicable.

**Completion criterion:**
- The test is green.
- The negative control was seen red.
- No cover ratio is ≥ 0.85.

---

### Slice 2: The packing rules exist as one tested module

**Purpose:** the shelf arranges any Universe's categories into compartments, the same way every time.

**Dependencies:** none.

**Implementation guidance:** add `qml/UniverseLibraryLayout.js` (`.pragma library`), a pure port of `pack.py`'s `pack()` and `row_w()` plus the scene's `layout` computation in `shelf2.template.qml`.
- **Input:**
  - `categories`: `[{ title, books: [{ id, aspect }] }]`;
  - `innerWidth` in centimetres;
  - constants: book height 23, gap 3, padding 3.5, upright 3, headroom 12, inner shelf 1.8, rail 5.2.
- **Output:** bands of compartments, each with its rows, book x positions and widths, the title, and floor heights.
- **Rules:** keep the design doc's "The layout (packing rules)" exactly:
  - categories keep their order;
  - a category never splits across compartments;
  - a category too wide for the wall becomes a tall compartment of the fewest rows that fit, split evenly with the first row fullest;
  - later categories join a band only if they have the same row count and fit;
  - leftover width is shared equally;
  - book size never changes.

**Behavior to preserve:** not applicable (new module).

**Baseline:** run `python -I docs/mockups/universe-library-3d/pack.py` on Percy Jackson at 103 cm. It gives the band shape recorded in `bands_percy_jackson_true_size.json`.

**Focused tests:**
- Qt Test: not applicable (pure JS).
- Qt Quick Test: add `tests/qml/tst_UniverseLibraryLayout.qml`.
  - Percy Jackson at 103 cm matches the spike's 11-band shape, including Companions (14) as one 3-row compartment.
  - Middle-earth at 190 cm gives 5|4, then 4|1|1, then History (12) in a 2-row compartment beside the Illustrated editions.
  - A single category of 8 (Dexter) works.
  - Order is never changed.
  - Leftover width is spread across the band, and book widths are unchanged.
  - Re-packing at 140 cm gives fewer bands.
- Existing harnesses: none.
- Negative control: break the "same row count to join a band" rule. The Middle-earth case must go red.

**Test seam status:** available.

**Lanista actions:** not applicable (internal module).

**Completion signal:** not applicable.

**State / events / probes:** not applicable.

**Visual evidence:** not applicable.

**Regression paths:** not applicable.

**Evidence artifacts:** delivery record.

**Bridge status:** not applicable.

**Completion criterion:** all cases green and the negative control seen red.

---

### Slice 3: The 3D library renders on its own and matches the approved look

**Purpose:** the walnut compartment wall exists as one reusable component that looks like `renders/08`.

**Dependencies:** Slices 1 and 2.

**Implementation guidance:** add `qml/UniverseLibrary.qml`, a `View3D` built from `shelf2.template.qml` with every `__PLACEHOLDER__` fixed to the values in the spike README's "Final settings" table and in `render.py` / `letters.sh` / `match.sh` as last used. Notably:
- **Wood:** `WOODTINT #f7f2ff`, `BACKTINT #dcd8e2`, `CLEAR 0.6`, `CLEARROUGH 0.16`, `PROBE 0.45`.
- **Room light:** `FILLB 0.14`, `KEYB 2.6`, `KEYCOLOR #fff0e0`, `FILLCOLOR #fff4ea`.
- **Lamps:** `LAMP #ffdcb8`.
- **Tone:** `EXPOSURE 0.92`, `SAT 1.05`, ACES, no glow.
- **Rail:** `BOARD 5.2`.

Also:
- The light probe `studio.png` and `shadow.png` come from `qml/dexter/materials/`. Reference them there; do not copy them.
- **Inputs:** `categories` (Slice 2 shape plus `cover` and `entry`) and the column width.
- The scene uses `UniverseLibraryLayout.js`. No layout maths stays inside the QML.
- **Lamps are culled in this slice already:** only compartments whose band lies within the camera's view (plus one band of margin) have their `SpotLight`s visible. Qt Quick 3D lights a model with at most about 15 lights.
- **A cover that fails to load** renders as a plain dark board (`#231c18`), never a hole.

**Behavior to preserve:** the Dexter Tribute's 3D scene and its materials are untouched.

**Baseline:** the spike renders `renders/08`, reproducible through `docs/mockups/universe-library-3d/render.py`.

**Focused tests:**
- Qt Test: not applicable.
- Qt Quick Test: add `tests/qml/tst_UniverseLibrary.qml`, run headless the way the Dexter Tribute's 3D tests run.
  - With Percy Jackson input, the component reports `bandCount` 11, `compartmentCount` 12 and `bookCount` 57 as readable properties.
  - At most 15 `SpotLight`s are visible for any camera position the test sets.
  - A missing cover's book reports `coverReady === false` and still has its dark board.
- Existing harnesses: none.
- Negative control: switch culling off. The light-count case must go red.

**Test seam status:** available. If headless Qt Quick 3D can't render on Dots' runner, the property cases still run (they don't need pixels) and the look check moves to Slice 3's visual evidence.

**Lanista actions:** not applicable (the component isn't in the app until Slice 5).

**Completion signal:** not applicable.

**State / events / probes:** not applicable.

**Visual evidence:** a `qml.exe` / `qml` grab of the component with Percy Jackson's top two bands at 1280×720, placed side by side with `renders/08`. **Hemanth's eyes are the closing gate for the look**, on Windows, via the side-by-side image. Linux pixels prove only Linux.

**Regression paths:** the Dexter Tribute still opens and renders (its existing tests stay green).

**Evidence artifacts:** delivery record, the side-by-side PNG, and test output.

**Bridge status:** not applicable.

**Completion criterion:**
- Tests are green and the negative control was seen red.
- The side-by-side is delivered.
- Hemanth's verdict on the look is recorded (gate held open until he sees it).

---

### Slice 4: Paper labels and book targets sit on the 3D wall

**Purpose:** each category shows its name on aged paper, and each book is a real, named click target.

**Dependencies:** Slice 3.

**Implementation guidance:** add a 2D layer as a sibling over the `View3D`, positioned every frame the camera moves, using `View3D.mapFrom3DScene` (the spike's `computeLetters()`).

**Labels:**
- Each label is a paper item sized to its name plus about one rail-height of padding, and 0.78 of the rail's height.
- **Paper:** painted with the World Map recipe. Extract the parchment painting from `qml/DockWorldMapMaterial.qml` (`foil` palette, `mottling`, `veins`) into one shared painter both can use, instead of copying it. The aged edges and soft drop shadow are as in the spike.
- **Ink:** `#2a1709`, Domitian Bold, `Font.SmallCaps`, pixel size 0.58 and letter spacing 0.05 of the rail height. Long names scale down to fit the compartment.
- **Placement:** one label on the rail above each category's first row. None on a tall compartment's later rows.

**Book targets:**
- One invisible `Item` per book over its projected rectangle, with `objectName: "wizardingWork_" + entry.id`.
- It has a `TapHandler` and `HoverHandler`. Clicking calls the page's `activate(entry)`.
- Hover and focus bring the 3D book forward slightly. No tooltip.

**Behavior to preserve:**
- The `wizardingWork_<id>` name and the `activate()` route.
- The World Map's look must not change: its own renders stay identical after the painter extraction.

**Baseline:**
- The existing tests that click `wizardingWork_<id>` pass on master.
- A grab of the dock World Map before extraction.

**Focused tests:**
- Qt Test: not applicable.
- Qt Quick Test, extending `tst_UniverseLibrary.qml`:
  - Every category has exactly one label, and its text is the category title.
  - Every book has a `wizardingWork_<id>` item whose centre lies inside its projected cover rectangle.
  - `mouseClick` on one emits the component's `bookRequested` with that entry.
  - No label rectangle overlaps any book rectangle.
- Existing harnesses: none.
- Negative control: offset the label layer by one rail height. The no-overlap case must go red.

**Test seam status:** available.

**Lanista actions:** not applicable until Slice 5.

**Completion signal:** not applicable.

**State / events / probes:** not applicable.

**Visual evidence:**
- A grab matching `renders/08`'s labels.
- A World Map before/after grab showing it unchanged.

**Regression paths:** the dock World Map.

**Evidence artifacts:** delivery record and grabs.

**Bridge status:** not applicable.

**Completion criterion:** tests are green, the negative control was seen red, and the World Map is unchanged.

---

### Slice 5: Universe pages show one library instead of separate bookcases

**Purpose:** opening a book-heavy Universe shows one walnut library holding every book category, and clicking a book opens it exactly as before.

**Dependencies:** Slices 1–4.

**Implementation guidance:**
- In `WizardingWorldPage.qml`'s `novelsSection`, replace the `continuousLibrary` Loader, the per-category `BookcaseGroup` Repeater and the `bookShelves` `CatalogueRow`s with one `UniverseLibrary`. It is fed, in profile order:
  1. `bookGroups`;
  2. `companionBookGroups`;
  3. every book-medium shelf now in `bookShelves` and in Beyond the Saga (`shelves` whose items are `medium === "book"`).
- Remove those book rows from the sections that showed them, so no book appears twice.
- Keep the SectionHeading "Books" and the index row `novels` pointing at `novelsSection`.
- Remove `continuousLibrary` from `StarTrekUniverseData.js`, since every book Universe now gets the library.
- Keep `WizardingBookcase.qml`; Slice 7 still uses it on Android.

**Behavior to preserve:**
- `bookRequested(entry)` for every book, with the same entry as today.
- The index sidebar tracking (`tst_IndexTracking` and `tst_row_index_sidebar` stay green).
- Universes without books show no Books section.
- Comics fans and manga Flow are untouched.

**Baseline:** on master, record for Lord of the Rings, Percy Jackson, Dexter, Star Wars and Star Trek:
- the count of `wizardingWork_*` items, via `dump-ui` in a Lanista session;
- `bookRequested` behaviour for one book each.

**Focused tests:**
- Qt Test: not applicable.
- Qt Quick Test:
  - Update the seven tests that click `wizardingWork_<id>` so they still pass unchanged in intent.
  - Add to `tst_WizardingWorld.qml`: for each of the five Universes, the library's `bookCount` equals the number of book items across all the groups and shelves that feed it, and no book id appears twice on the page.
  - `tst_WizardingStarTrek` no longer finds `wizardingContinuousLibrary`.
- Existing harnesses: `tst_IndexTracking`, `tst_row_index_sidebar`.
- Negative control: drop `companionBookGroups` from the feed. The count test must go red for a Universe that has companions (Percy Jackson).

**Test seam status:** available.

**Lanista actions:** a new scenario, `tests/lanista_scenarios/universe_library_books.json`, run with `lanista session run ... --drive --tag universe-library`, with `COLOSSEUM_OPEN_UNIVERSE="Percy Jackson"`. Steps:
1. `ping` (drive gate true).
2. `ui-wait-for bootSplash visible false`.
3. `ui-wait-for wizardingNovelsSection visible true`.
4. `ui-scroll` on `wizardingScroll` until `qml-get` on the library reports the first band in view.
5. `ui-click wizardingWork_<id of The Lightning Thief>`.
6. `ui-wait-for` on the Biblio entry page's visible property, `true`. Before scripting this, find that page's objectName with `dump-ui` after a manual open on master. If it has none, adding an `objectName` is part of this slice.

Repeat for Lord of the Rings ("Lord of the Rings") on The Hobbit.

**Completion signal:** the `ui-wait-for` on the Biblio entry page returns `matched: true`.

**State / events / probes:**
- `qml-get` on `wizardingNovelsSection`: `visible true`.
- On the library: `bookCount` 57 for Percy Jackson.
- On the Biblio page, the opened entry id equals the clicked book id.

**Visual evidence:** `grab target:"window"` at:
- the top of the library;
- mid-library (Companions);
- the opened Biblio page.

These are human-facing only; the pass conditions are the probes above.

**Regression paths:**
- Scroll away from Books and back.
- Open a book, press Back, and land back on the library.
- The index sidebar's "Books" row scrolls to the library.
- A Universe with no books (Studio Ghibli has books; use an anime Universe) shows no library.

**Evidence artifacts:** `artifacts/lanista-sessions/<id>/` (manifest, grabs, logs), linked in the delivery record.

**Bridge status:** available. It turns bridge blocked only if the Biblio page has no readable visible property after this slice adds an objectName; the fallback is to name it.

**Completion criterion:**
- Focused tests are green and the negative control was seen red.
- The Lanista scenario passes for both Universes in an isolated session.
- Grabs are delivered.
- Hemanth's eyes confirm on Windows.

---

### Slice 6: The library scrolls smoothly, lights what you look at, and works from the keyboard

**Purpose:** a 14-shelf library scrolls like a page, stays lit where you're looking, and can be walked with the arrow keys.

**Dependencies:** Slice 5.

**Implementation guidance:**
- **Scrolling:**
  - The library section's height equals the full wall height at the current scale.
  - A `View3D` the size of the visible part is pinned inside it.
  - Its straight-on camera follows the page's `contentY`.
  - No offscreen texture taller than the window.
  - Lamp culling from Slice 3 follows the camera.
- **Keyboard:**
  - Arrow keys move focus between books in reading order: left/right within a row, up/down to the nearest book in the adjacent row.
  - The page scrolls the focused book into view.
  - Enter activates the book.
  - Focus shows as the hover lift plus the app's standard gold focus edge, used sparingly as the house rule requires.
- **Rest cost:** the view only redraws while the camera moves or a book animates.

**Behavior to preserve:** page scrolling elsewhere, index tracking, and the keyboard model of the rest of the page (Tab order into and out of the library).

**Baseline:** on the Slice 5 build, record scroll smoothness and lamp count at the top, middle and bottom of Percy Jackson.

**Focused tests:**
- Qt Test: not applicable.
- Qt Quick Test, in `tst_UniverseLibrary.qml`:
  - Moving the camera to each band keeps visible lights at 15 or fewer, and every in-view compartment has at least one lamp.
  - Arrow-key sequences visit books in reading order.
  - Enter emits `bookRequested` for the focused book.
- Existing harnesses: `tst_IndexTracking`.
- Negative control: freeze culling to the top band. The "in-view compartment has a lamp" case must go red at the bottom band.

**Test seam status:** available.

**Lanista actions:** extend `universe_library_books.json`.
- `ui-scroll` `dy -120` repeated to the library's bottom, then `qml-get` on the library's `visibleLampCount` (≤ 15) and `cameraBand` (the last band).
- Focus the first book (`ui-click` it, then `ui-keypress Escape` to return if it opened), then `ui-keypress Right`, `Down`, `Enter`, and `ui-wait-for` the Biblio entry page `visible true`.

**Completion signal:** `ui-wait-for` the Biblio page `visible true`. `qml-get` reads the camera and lamp properties.

**State / events / probes:** `visibleLampCount` ≤ 15 at every checked scroll position; the opened entry matches the book reached by the key path.

**Visual evidence:** window grabs at the bottom band (lit) and of keyboard focus on a book.

**Regression paths:** scroll down and back up; switch Universe while scrolled into the library; resize the window mid-library (the wall re-packs and stays lit).

**Evidence artifacts:** session artifacts plus the delivery record.

**Bridge status:** available.

**Completion criterion:**
- Tests and scenario are green and the negative control was seen red.
- Hemanth confirms smooth scrolling on Laptop 1 (1280×720) on Windows. That is a human-witnessed check: open Percy Jackson, scroll from the top of Books to the bottom and back, and his verdict is recorded.

---

### Slice 7: Every book Universe gets the library, and Android keeps today's bookcase

**Purpose:** the library is the Books section on every book Universe on desktop, with nothing left in the old style. Android is unchanged until the tablet check.

**Dependencies:** Slice 6.

**Implementation guidance:**
- Confirm every profile in `LiteraryUniverseData.js`, `StarWarsStandardData.js`, `StarTrekUniverseData.js`, `AvatarUniverseData.js` and `DCAUStandardData.js` that has book items now feeds the library: Dexter, Slow Horses, Percy Jackson, Dune, Lord of the Rings, A Song of Ice and Fire, Jurassic Park, James Bond, Studio Ghibli, Sherlock Holmes, Avatar, Star Wars, Star Trek.
- On Android (`qml/+android` selector or `Qt.platform.os === "android"`), `novelsSection` keeps the Slice-5-era `WizardingBookcase` path. That path is unchanged, so this is not a regression.
- **Docs:** update `docs/UNIVERSE_PAGE_LAW.md` "Books and light novels" to point at the library and this design.

**Behavior to preserve:** the Android Universe pages are byte-identical in behaviour.

**Baseline:** a list of every profile with book items and today's book count per profile.

**Focused tests:**
- Qt Test: not applicable.
- Qt Quick Test: a data-driven case in `tst_WizardingWorld.qml` over every profile above. Each one with books creates a `UniverseLibrary` whose `bookCount` equals its book items, with no duplicates and no book left in any other section.
- Existing harnesses: every `tests/qml/tst_Wizarding*.qml` and `tst_AnimeUniverse*.qml` stays green.
- Negative control: leave one profile's `bookShelves` out of the feed. Its row must go red.

**Test seam status:** available.

**Lanista actions:** run `universe_library_books.json` again for Star Wars and Star Trek (the two largest). Open one book each and probe `bookCount`.

**Completion signal:** `ui-wait-for` the Biblio entry page `visible true`.

**State / events / probes:** `bookCount` equals the baseline per profile.

**Visual evidence:** one window grab per Universe at the top of its library. This is a contact sheet for Hemanth.

**Regression paths:** the Android build compiles (CI `android` job) and its Universe page still uses `WizardingBookcase`.

**Evidence artifacts:** session artifacts, the contact sheet and the delivery record.

**Bridge status:** available.

**Completion criterion:**
- Every profile row is green.
- Both scenarios pass.
- Android CI is green.
- The contact sheet is delivered.
- Hemanth's final look on Windows is recorded.

---

## Risk calls

1. **Qt Quick 3D on Dots' Linux runner.** Software rendering may be slow or missing.
   - The property-based tests don't need pixels.
   - Final look and performance verdicts are Windows-only, by Hemanth.
2. **The Biblio entry page's readable state** is the one bridge seam not yet confirmed (Slice 5 resolves it with `dump-ui` or adds an objectName).
3. **Extracting the World Map paper painter** touches a shipped surface. Slice 4 holds its before/after grabs as a regression gate.
4. **Banner-cover trimming rewrites catalogue images in place.** The ratio test prevents regressions, and Git history keeps the originals.
