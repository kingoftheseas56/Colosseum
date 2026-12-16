# Remote control and keyboard focus — execution plan

[Agent 0 (Claude), architecture] · 2026-12-15 · status: **approved direction, ready to execute**

## What this is

Colosseum must be fully usable with the mouse unplugged. That covers the Android TV remote (arrows, OK, Back) and the
desktop keyboard. They are the same problem: a remote sends the same arrow keys the keyboard does. This plan fixes
focus movement screen by screen. Kodi is the reference: every screen says where focus starts, where each arrow goes
and where Back returns.

## Hemanth's bar (decided)

- "Kodi, in its default skin Estuary and all its billion skins, can be used with just keyboard. No mouse needed."
  (2026-12-01)
- Everything on Colosseum TV 0.0.2 works except the remote (2026-12-15).
- Hemanth decides how navigation **feels**. Agents work out where focus goes on each screen and test it. Feel
  questions go to him with a recommendation (slice 6 has the only open one).

## Diagnosis (Architecture suspect, see the evidence)

- Only one route was wired by hand for TV: Home → Continue → resume. It worked on the TCL G10 on 2026-12-01.
- Almost every other screen relies on `KeyboardSpatialNavigator.qml`, which picks the nearest eligible thing on screen
  at runtime. Out of 668 QML files, 16 use the navigator and 18 declare `KeyNavigation`.
- Only 4 collections remember the selected item and hand focus back cleanly (`keyboardReturnOwner`: `ContinueRow`,
  `FeaturedCarousel`, `ExtensionsStoreRail`, `BiblioLibraryPage`). The other shelf pieces (`PosterRail`,
  `LazyPosterShelf`, `MoreLikeThisRow`, `CastRow`, `BiblioBookRail`, `CataloguePosterGrid`, `Bookshelf`,
  `VinylArtistShelf`, `WideWorldRail`, `VaultBrowseRail`, `StarWarsMediaShelf`) each handle arrows their own way or
  not at all. `CataloguePosterCard`, used in 9 places, has no focus handling.
- Reuse is our lever. `KeyboardAction` (the shared focusable control) is used in 190 places. `WorldPage` carries
  Tankoban, Biblio, Theatre, Universes, Vinyl and the Extensions store. Fixing the shared pieces fixes most screens.
- Slice 1 confirms the diagnosis by measurement before anything is changed.

## Ground rules for the executor

- Work on `master` (Rule 28). Commit your own files by path. Run `git pull --no-rebase`. Never stash or reset.
- Reuse house QML. Extract the existing `ContinueRow`/`ExtensionsStoreRail` return-owner pattern. Don't invent a
  second navigation system next to `KeyboardSpatialNavigator` + `KeyboardSectionCoordinator`.
- Ledgers: `docs/colosseum-test-verification.md` (Qt Quick Test aggregate `colosseum.qml`, runner
  `colosseum_qml_tests`, auto-collects `tests/qml/tst_*.qml`) and `docs/colosseum-lanista-verification.md`.
  `ui-keypress` sends **one key per call**, so multi-key journeys are proven at the Qt Quick Test layer. Lanista
  replays steps one key at a time. Each step reads `WorldPage.automationFocusedObject` with `qml-get` /
  `ui-wait-for`.
- Lanista runs only in an isolated session (unique `COLOSSEUM_LANISTA_PIPE`, tagged `COLOSSEUM_APPDATA_TAG`). Never
  the daily app.
- No sleeps. Wait on `ui-wait-for` property equality or a Quick Test `tryCompare`.
- Every new regression test carries a negative control that was actually run. Break the route, see the named case go
  red, then restore it.
- Gate before each commit: `ctest --test-dir native/build-msvc -L unit --output-on-failure` plus the focused
  `colosseum.qml` cases. Windows behaviour changes pass the PR 50 Developer Edition runtime gate before merging.
- Executor: Codex. Reviewer: Agent 0 (Claude), who reviews every slice before the next one starts.

---

### Slice 0: The TV build joins master

Purpose: every future release has a TV build, instead of a two-week-old side branch.
Dependencies: none.
Implementation guidance: bring the 6 commits from `origin/experimental/arm32-tcl-20261130` (base `0f6c3c9c2`, tip
`57538d880`) onto master. Cherry-pick in order. Master is 645 commits ahead. Expect conflicts in `qml/Main.qml`,
`qml/WorldPage.qml`, `qml/ContinueRow.qml`, `qml/TopBar.qml` and `qml/Taskbar.qml`. When you resolve them, keep
master's current behaviour and add the TV-only branches (`win.televisionMode` guards, `focusTvDock` /
`returnFromTvDock`, `dockFocusRequested`). The ARM32 work (`native/cmake/android.cmake` LEANBACK launcher + banner,
`ColosseumActivity` TV detection, `DesktopPresentationScale` 100% on TV, `scripts/android/*` ARMv7 + Nuvio, the
`android-arm32-tcl-experimental.yml` workflow) lands unchanged unless a conflict forces otherwise. Keep package id
`world.getcolosseum.app.arm32`.
Behavior to preserve: desktop and phone keyboard and pointer behaviour; the ARM64 Android build; Windows runtime gate
green.
Baseline: on master, `televisionMode` exists in QML, but there's no LEANBACK launcher, TV banner or dock route.
Record `git grep LEANBACK_LAUNCHER origin/master` (empty) and the branch tip SHA.
Focused tests:
  - Qt Test: `DesktopPresentationScaleTest.java` TV case (Java unit, from the branch).
  - Qt Quick Test: `tst_tv_dpad_navigation.qml` and the added cases in `tst_topbar_spatial_navigation.qml`, both from
    the branch, green under `colosseum.qml`. `tst_android_tv_navigation.qml` and `tst_world_keyboard_journey.qml`
    still green.
  - Existing harnesses: `tests/test_android_arm32_nuvio_engine.py`, `tests/test_android_arm32_qualification.py`,
    `tests/verify_android_apk_runtime_bundle.py`.
  - Negative control: delete the `focusTvDock()` call in `homePageSpatialNav.onBoundaryRequested`. The dock-entry case
    in `tst_tv_dpad_navigation.qml` must go red. Then restore it.
Test seam status: available.
Lanista actions: not applicable. TV mode is false on Windows until slice 1.
Completion signal: ARM32 workflow run green on master and uploads the APK artifact.
State / events / probes: the APK manifest has `LEANBACK_LAUNCHER` and the banner (`aapt dump badging`).
Visual evidence: human-witnessed. Hemanth installs the master ARM32 APK on the TCL G10, finds Colosseum in the TV app
row with its banner, opens it, and resumes something from Continue with the remote.
Regression paths: desktop Home → world → back; phone-shell Home; Windows runtime gate.
Evidence artifacts: CI run URL; APK sha256; Hemanth's verdict recorded in the slice report.
Bridge status: not applicable.
Completion criterion: on master, all focused tests green with the negative control run, ARM32 APK built from master,
and Hemanth confirms the TV install.

### Slice 1: A TV switch on the desktop, and the dead-end map

Purpose: we can drive TV mode on the laptop and measure exactly where the remote gets stuck, screen by screen.
Dependencies: slice 0.
Implementation guidance: (a) add a developer switch `--tv-shell`, the same pattern as `--phone-shell` in
`qml/PhoneShellHost.qml`, that makes `televisionMode` true on desktop. Layout only. (b) Add
`tests/qml/tst_focus_reach_audit.qml`. For Home and each `WorldPage` world (Tankoban, Biblio, Theatre, Universes) on
its default tab, take the navigator's `focusableItems()` set. Then walk from the entry focus with arrow keys
(breadth-first over Up/Down/Left/Right from each reached item, capped) and report every focusable item that can't be
reached, plus every arrow that leaves focus where it was (a dead end). The test prints the map. It asserts the
current numbers as a **baseline** (expected red later becomes the target zero) so the map is saved and repeatable.
Behavior to preserve: without the switch, nothing changes.
Baseline: this slice *is* the baseline. Save the printed dead-end map to `docs/plans/evidence/focus-reach-baseline.md`.
Focused tests:
  - Qt Test: not applicable, no C++ contract.
  - Qt Quick Test: `tst_focus_reach_audit.qml` (new, under `colosseum.qml`).
  - Existing harnesses: `tst_keyboard_spatial_navigator.qml` stays green.
  - Negative control: make one `KeyboardAction` on Home unreachable by setting `activeFocusOnTab: false` on its row.
    The audit must list it. Then restore it.
Test seam status: available.
Lanista actions: isolated session launched with `--tv-shell`. Run `ui-keypress` Down once, then `ui-wait-for`
`WorldPage.automationFocusedObject` against the value the audit predicts for the first step. This proves the Quick
Test walk matches the real app.
Completion signal: `ui-wait-for` equality on `automationFocusedObject`.
State / events / probes: `get-state` shows the isolated `appDataRoot`; `qml-get` reads `televisionMode == true`.
Visual evidence: one grab of Home in `--tv-shell` with the focus ring visible.
Regression paths: launching without the switch; phone shell.
Evidence artifacts: `docs/plans/evidence/focus-reach-baseline.md`; Lanista run dir.
Bridge status: available.
Completion criterion: the map exists for Home + four worlds, and Agent 0 has reviewed it. If the map contradicts the
diagnosis (say the shelves are fine and the trouble is elsewhere), stop and re-plan with Agent 0 before slice 2.

### Slice 2: One shelf behaviour for every shelf

Purpose: Left/Right moves along any shelf, Up/Down leaves it, and coming back lands on the same card. Most couch time
is spent here.
Dependencies: slice 1.
Implementation guidance: extract the return-owner contract that `ContinueRow.qml` and `ExtensionsStoreRail.qml`
already implement (`keyboardReturnOwner`, `keyboardIdentityForIndex`, `keyboardIndexForIdentity`,
`keyboardSectionCoordinator`) into one shared QML piece (e.g. `qml/KeyboardShelf.qml` or an attached helper; the
executor's call, but one piece). Apply it to `PosterRail`, `LazyPosterShelf`, `MoreLikeThisRow`, `CastRow`,
`BiblioBookRail`, `CataloguePosterGrid`, `Bookshelf`, `VinylArtistShelf`, `WideWorldRail`, `VaultBrowseRail`,
`StarWarsMediaShelf`. Then move `ContinueRow` and `ExtensionsStoreRail` onto it so there's one implementation.
`CataloguePosterCard` becomes a proper focus stop (focus ring, OK opens). Grids: Left/Right within a row, Up/Down
between rows, then out at the edges.
Behavior to preserve: mouse and touch on every shelf; the Home Continue route from 0.0.2; lazy loading and
virtualisation (`cacheBuffer`) untouched.
Baseline: the slice-1 map for shelf dead ends.
Focused tests:
  - Qt Test: not applicable.
  - Qt Quick Test: new `tst_keyboard_shelf.qml`, one parametrised journey per shelf piece: enter, Right ×3, Down out,
    Up back, and assert the same card has focus. Plus a grid case. Run `tst_focus_reach_audit.qml` again: the shelf
    dead ends reach zero.
  - Existing harnesses: `tst_vault_browse_page.qml`, `tst_vinyl_world_navigation.qml`,
    `tst_keyboard_directional_continuity.qml` stay green.
  - Negative control: make the shared piece forget the remembered index. The "same card on return" case must go red
    for every shelf. Then restore it.
Test seam status: available.
Lanista actions: isolated `--tv-shell` session. On Theatre's default tab, step `ui-keypress` Down until focus enters
the first poster shelf (wait on `automationFocusedObject` each step), then Right, Right, Down, Up. Assert the identity
after Up equals the identity after the second Right.
Completion signal: `ui-wait-for` on `automationFocusedObject` per step.
State / events / probes: `automationFocusedObjectFullyVisible == true` after every landing, so the focused card
scrolls into view.
Visual evidence: grab of a shelf with the focus ring mid-row.
Regression paths: mouse scroll of a shelf, then keyboard; switch tab and back; leave the world and return.
Evidence artifacts: Lanista run dir; updated reach map.
Bridge status: available.
Completion criterion: zero shelf dead ends in the audit, all shelf journeys green with the negative control run, and
the Lanista replay green.

### Slice 3: The world page route

Purpose: in every world, the remote moves top bar → world tabs → page sections in order → dock, and Back always goes
up one level.
Dependencies: slice 2.
Implementation guidance: in `qml/WorldPage.qml` + `KeyboardSectionCoordinator`, declare the section order explicitly
(the Kodi lesson): entry focus per tab, Up from the first section goes to the tab bar, Up from the tabs goes to the
top bar, Down past the last section goes to the dock (`dockFocusRequested`, slice 0). Remember the focused card per
tab. Back: from a section → the tab bar; from the tab bar → Home. Desktop Escape behaves the same.
Behavior to preserve: `tst_world_keyboard_journey.qml`; mouse navigation; each world's own content.
Baseline: the slice-1 map for the four worlds.
Focused tests:
  - Qt Test: not applicable.
  - Qt Quick Test: extend `tst_world_keyboard_journey.qml` with the full route for Tankoban, Biblio, Theatre and
    Universes, plus "switch tab, come back, same card". The audit reaches zero for those four worlds.
  - Existing harnesses: `tst_NavigationContinuity.qml`, `tst_system_focus_containment.qml` stay green.
  - Negative control: drop the explicit Up-from-first-section rule. The tab-bar case must go red. Then restore it.
Test seam status: available.
Lanista actions: isolated `--tv-shell` session. Open Biblio. Step Up/Down/Back with `ui-keypress`, each step waited on
`automationFocusedObject`, until Back lands on Home (wait on the Home page's visible property).
Completion signal: `ui-wait-for` per step.
State / events / probes: `automationFocusedObjectFullyVisible == true` per landing.
Visual evidence: one grab per world with focus on the tab bar.
Regression paths: the world opened from a Home carousel versus from the top tabs; restart and reopen.
Evidence artifacts: Lanista run dir; updated reach map.
Bridge status: available.
Completion criterion: Home + the main three worlds + Universes at zero dead ends; journeys and the Lanista replay
green.

### Slice 4: Back and dialogs everywhere

Purpose: Back (Escape on desktop) always closes the topmost thing and returns focus to what opened it. Nothing ever
leaves focus nowhere.
Dependencies: slice 3.
Implementation guidance: a single rule in the escape stack (`escapeCommand` in `PhoneShellHost`/Main): close the
topmost layer, then restore the opener's focus. Overlays: downloads, extensions, history/stats, sync centre, update,
wallpaper, account flyout and centre, watch-party sheet, open-recent, detail sheets. A layer opening with no opener
recorded focuses its first control.
Behavior to preserve: the existing Back policy (`tests/shell_back_policy_test.mjs`).
Baseline: the audit extended to each overlay: open it, press Back, and record where focus lands.
Focused tests:
  - Qt Test: not applicable.
  - Qt Quick Test: extend `tst_system_focus_containment.qml`: for each overlay, open from a known control → Back →
    same control has focus.
  - Existing harnesses: `tests/shell_back_policy_test.mjs`.
  - Negative control: skip the opener restore. Every overlay case must go red. Then restore it.
Test seam status: available.
Lanista actions: isolated session. Open the account flyout via `ui-click`, then `ui-keypress` Escape, then
`ui-wait-for` `automationFocusedObject` equals the account button identity.
Completion signal: `ui-wait-for`.
State / events / probes: the overlay's `visible == false`.
Visual evidence: not needed beyond the probe.
Regression paths: mouse close of each overlay.
Evidence artifacts: Lanista run dir.
Bridge status: available.
Completion criterion: every listed overlay passes open → Back → focus restored.

### Slice 5: Readers and the remaining one-off screens

Purpose: the rest of the app reaches the bar: Vinyl, Vault, readers, Settings, Search, title/detail pages, Universe
pages.
Dependencies: slices 2–4.
Implementation guidance: one screen per commit, smallest first. Each screen gets its entry focus, its section order
and its Back target, reusing the slice 2 shelf piece wherever a row exists. Feria is out of the Android build
([android-scope-no-feria-vault]) but must still pass on desktop.
Behavior to preserve: `tst_k01_reader_keyboard.qml`, `tst_reader_keyboard_*`, `tst_vinyl_world_navigation.qml`,
`tst_biblio_library_focus.qml`, `tst_starwars_galaxy_focus.qml`.
Baseline: extend the audit to each screen before touching it.
Focused tests:
  - Qt Quick Test: the audit at zero per screen, plus one journey per screen.
  - Negative control: per screen, break its entry focus. Its audit case must go red.
Test seam status: available.
Lanista actions: per screen, one stepped replay as in slice 3.
Completion signal: `ui-wait-for` on the screen's focused-identity property. Where a screen exposes none, add an
`automationFocusedObject` the way `WorldPage` does (same slice, read-only).
Bridge status: available (or a read-only property added in the same commit).
Completion criterion: the audit is at zero across every screen listed in `tst_focus_reach_audit.qml`.

### Slice 6: The player with a remote (one feel call for Hemanth)

Purpose: watching on the TV works entirely with the remote.
Dependencies: slice 4.
**Hemanth's call (recommended default, change it if it feels wrong):** with the controls hidden, Left/Right skip
10 seconds, OK pauses, and Up/Down shows the controls. With the controls showing, the arrows move between buttons and
OK presses them. Back hides the controls first, then leaves the player and lands on the card you came from. This
matches Android TV and Kodi habits.
Implementation guidance: `PlayerPage`/HUD key handling (`tst_player_hud_keyboard.qml` is the seam).
Behavior to preserve: desktop player shortcuts (Space, F, arrows with Shift, etc.).
Focused tests:
  - Qt Quick Test: extend `tst_player_hud_keyboard.qml` with the hidden/visible arrow split and Back order.
  - Negative control: make Back exit directly. The "Back hides controls first" case must go red.
Test seam status: available (HUD level; `PlayerPage` itself stays a Lanista/human layer per the ledger's
`Colosseum.Player` registration limit).
Lanista actions: human-witnessed on the TCL G10: play an episode, skip with Left/Right, open the subtitle menu with
the remote, Back out to the same Continue card.
Bridge status: available for the HUD; the device run is human-witnessed.
Completion criterion: HUD tests green and Hemanth confirms on the TV.

### Slice 7: The couch pass

Purpose: Hemanth confirms on his TV that the bar is met.
Dependencies: slices 0–6.
Lanista actions: human-witnessed checklist on the TCL G10 with the master ARM32 APK, mouse never touched:
1. Launch from the TV app row. Focus is visible on Home.
2. Home → Continue → resume, then Back to the same card.
3. Each of Tankoban, Biblio, Theatre, Vinyl, Universes: top bar → tabs → a shelf → 3 cards right → into a title →
   Back → the same card.
4. Search: type with the on-screen keyboard and open a result.
5. Settings: change one setting and Back out.
6. Player: per slice 6.
7. Every overlay from the top bar: open and Back.
Completion criterion: Hemanth's yes. Every "stuck" he reports goes back to the matching slice as a new audit case
before it's fixed.

---

## Order and risk calls

- Slice 0 first. Without it every fix lands on a branch the TV never gets.
- Slice 1 can't be skipped. It measures the problem, so slices 2–5 have a number to drive to zero instead of a feel.
- The biggest risk is slice 0's merge: 645 commits of drift in the busiest file (`Main.qml`). The resolver keeps
  master's code and re-adds only the TV branches.
- Desktop keyboard gets better in the same stroke. Every slice applies with or without `televisionMode`, except the
  dock route and the 100% zoom.

## Found on the TCL, 2026-12-15 (first real-TV run of steps 0-2, build c252f310b)

- **Sign-in / first-run screens have no remote route.** On a fresh install the app opens on sign-in; focus sits in the password field and Up/Down never leave it. Not in any slice above: add it as an early slice (every new TV user meets it first).
- **First launch shows a grey screen** for several seconds while the runtime unpacks (~100 MB); pressing Back there exits. Needs a loading state.
- **No TV launcher banner** (`banner=''` in badging); 0.0.2 had one.
- **Bottom taskbar overlaps "Search universes"** on Home at 1920x1080 TV.
- **Vinyl fetches nothing on the TV**: every catalogue/search request returns `ok:false` (Home rows and search all empty). Not investigated, at Hemanth's call.
- Worked: Home opens with focus on the world pills; Right x3 + OK opened Vinyl by remote keys.

## Slice 3 on the TCL, 2026-12-16 (APK from 1f4eed2eb, CI run 49646687570)

Sign-in fixes landed first (d5a04945d text fields, e62491de7 buttons on OK). Slice 3 (1f4eed2eb, built by Pi) verified
by remote keys on the TCL in Biblio: top pill → featured slide → Read → Details (featured actions now reachable) →
first card; Back from a row → tab bar; Back from the tab bar → Home with the Biblio pill focused; Right on the tab
bar switches to Series with focus kept on the bar; Left back to Books, Down → the same card (Kingdom of Ash).
Open: each CI build signs with a fresh debug key, so a new APK only installs after an uninstall (wipes app data).

## Slice 4 on the TCL, 2026-12-16

Fixed-key APK (c825a3959, signer CN=Colosseum TV test). Sign-in by remote, Continue without an
account, Right to the Update button, OK opens Update, ONE Back closes it and the focus ring is back
on the Update button. Earlier builds needed two Backs: Android's keyboard Back callback outranked
ours after sign-in; c825a3959 hides it via InputMethodManager when focus leaves a text field.
TV builds now sign with one fixed test key, so later APKs install over this one (`adb install -r`).

## Slice 5 part 1 on the TCL, 2026-12-16

98dfefd8e installed with `adb install -r` over the fixed-key build: data kept, straight to Home.
Remote keys: Up from the Tankoban pill → dock; Back → Tankoban pill; Menu → dock; Menu → Tankoban pill.
Tankoban → featured Invincible → OK opens the comic series page with focus on Back (no Read action
without GetComics); Down → + Library; Back → the hero's Read button. Known, not this slice: the dock
overlaps the bottom of title pages (Compendium #1 row).

## Batch test for Hemanth (slices 5–6, TCL G10, remote only)

Build: master after f90d67d4d, fixed test key (installs over the current app; data kept).
Agent installs it with `adb install -r` once Wireless debugging is on.

1. **Play something.** Theatre → a movie or episode → Watch → a source. Does video play at all on the TV?
   (Never tried on the TCL before; the most important line on this list.)
2. **Player, controls hidden:** Left/Right skip by your seek step; OK pauses/plays; Up or Down shows controls.
3. **Player, controls showing:** arrows move between buttons; open subtitles with OK; Back closes the
   subtitle menu; Back again hides the controls; Back again leaves and you land on the card you started from.
   Feel call: does Left/Right = skip and OK = pause feel right? Change it here if not.
4. **Dock:** from any page, Up from the top pills (or Menu) → dock. Downloads/Vault open with OK; Back returns.
5. **Nothing hidden under the dock:** scroll to the bottom of a title page — the last row is visible.
6. **Search:** search icon → OK types with the TV keyboard; Down goes into results; Back → search icon.
7. **A reader:** open a manga chapter or a book; Left/Right turn pages; OK shows controls; Back → the chapter.
8. **Vinyl:** move through Vinyl's rows; open an album; Down to tracks; Back to the card.
9. **Vault:** dock → Vault; move around; OK opens an item; Back → Vault, Back → dock.
10. **Settings:** account icon → settings; switches flip with OK; Back out.
