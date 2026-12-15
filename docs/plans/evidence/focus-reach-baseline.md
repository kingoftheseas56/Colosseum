# TV focus reach baseline — Slice 1

Measured at `230f8943f` plus Slice 1 with `tst_focus_reach_audit.qml`, using the prebuilt Windows Qt 6.11.1 Quick Test runner (offscreen, software, Basic controls). This map is from the restored run: **8 passed, 0 failed, 0 skipped, 0 blacklisted** (44,282 ms).

- Scope: the production `WorldPage` shells at 1280×720 in TV mode. Tankoban, Biblio and Theatre use their default Discover tabs with 12 offline fixture cards; Theatre also has one Continue item. Universes is the standalone Hall/Tribute fixture, not Main's Home embedding. Vinyl is the production `VinylHouseShell` Home tab with fixture album data, not the native playback host. **Main's Home and its dock are not mounted**: existing TV tests only extract Home's boundary handler, not the assembled Home surface.
- Entry is `WorldPage.focusEntry()`. `focusable` is the navigator's **visible entry snapshot**, not all controls in the model or all items later realized by scrolling. `reached` counts snapshot members that became the actual focus or the navigator's projected selection. The walk also visits newly exposed stops and indexed selections; those aren't added to the snapshot denominator. A reachable collection does not imply its nested action faces receive independent focus (or that its primary action cannot be activated through the collection).
- Each reached focus item/index is expanded once from its first-arrival viewport. This is not an exhaustive search over scroll-only or navigation-history states. `no-move` tracks presses that leave the focused item/index unchanged, including valid outer boundaries, text input, dock requests with no dock mounted, and scroll-only presses. `tab-exit` marks a route out of the default tab, not a failure. Vinyl records the route request without replacing the Home content. A few Discover `Down` results varied between runs as the view settled; snapshot reach and unreachable findings were stable in the unmodified final-fixture runs.

**Slice 2 read:** FeaturedCarousel and VinylHero contain 12 of the 13 unreachable snapshot faces (ContinueRow has the other); TopBar contributes most no-moves (38 of 73, mostly Up at the top), so prioritize collection/card focus without treating those chrome edges as broken routes.

## Tankoban

`FOCUS_AUDIT_SUMMARY Tankoban focusable=11 reached=9 unreachable=2 noMove=15`

### TopBar
```text
FOCUS_AUDIT Tankoban no-move TopBar | modePillFocus_Tankoban Up
FOCUS_AUDIT Tankoban no-move TopBar | topBarLeftChrome/KeyboardAction Up
FOCUS_AUDIT Tankoban no-move TopBar | topBarLeftChrome/KeyboardAction Left
FOCUS_AUDIT Tankoban no-move TopBar | modePillFocus_Biblio Up
FOCUS_AUDIT Tankoban no-move TopBar | modePillFocus_Theatre Up
FOCUS_AUDIT Tankoban no-move TopBar | topBarSearch_Tankoban/KeyboardAction Up
FOCUS_AUDIT Tankoban no-move TopBar | colosseumTopbarUpdateButton/KeyboardAction Up
FOCUS_AUDIT Tankoban no-move TopBar | colosseumTopbarUpdateButton/KeyboardAction Right
```

### FeaturedCarousel
```text
FOCUS_AUDIT Tankoban no-move FeaturedCarousel | featuredSlide_0[0] Left
FOCUS_AUDIT Tankoban no-move FeaturedCarousel | featuredSlide_3[3] Right
FOCUS_AUDIT Tankoban unreachable FeaturedCarousel | featuredPrimaryAction_0
FOCUS_AUDIT Tankoban unreachable FeaturedCarousel | featuredSecondaryAction_0
```

### WorldTabBar
```text
FOCUS_AUDIT Tankoban tab-exit WorldTabBar | tankobanTabBar[0] Right -> manga
```

### DiscoverBrowser
```text
FOCUS_AUDIT Tankoban no-move DiscoverBrowser | mangaDiscoverCard_manga-8[7] Down
FOCUS_AUDIT Tankoban no-move DiscoverBrowser | mangaDiscoverCard_manga-9[8] Down
FOCUS_AUDIT Tankoban no-move DiscoverBrowser | mangaDiscoverCard_manga-10[9] Down
FOCUS_AUDIT Tankoban no-move DiscoverBrowser | mangaDiscoverCard_manga-11[10] Down
FOCUS_AUDIT Tankoban no-move DiscoverBrowser | mangaDiscoverCard_manga-12[11] Down
```

## Biblio

`FOCUS_AUDIT_SUMMARY Biblio focusable=11 reached=9 unreachable=2 noMove=15`

### TopBar
```text
FOCUS_AUDIT Biblio no-move TopBar | modePillFocus_Biblio Up
FOCUS_AUDIT Biblio no-move TopBar | modePillFocus_Tankoban Up
FOCUS_AUDIT Biblio no-move TopBar | modePillFocus_Theatre Up
FOCUS_AUDIT Biblio no-move TopBar | topBarLeftChrome/KeyboardAction Up
FOCUS_AUDIT Biblio no-move TopBar | topBarLeftChrome/KeyboardAction Left
FOCUS_AUDIT Biblio no-move TopBar | topBarSearch_Biblio/KeyboardAction Up
FOCUS_AUDIT Biblio no-move TopBar | colosseumTopbarUpdateButton/KeyboardAction Up
FOCUS_AUDIT Biblio no-move TopBar | colosseumTopbarUpdateButton/KeyboardAction Right
```

### FeaturedCarousel
```text
FOCUS_AUDIT Biblio no-move FeaturedCarousel | featuredSlide_0[0] Left
FOCUS_AUDIT Biblio no-move FeaturedCarousel | featuredSlide_3[3] Right
FOCUS_AUDIT Biblio unreachable FeaturedCarousel | featuredPrimaryAction_0
FOCUS_AUDIT Biblio unreachable FeaturedCarousel | featuredSecondaryAction_0
```

### WorldTabBar
```text
FOCUS_AUDIT Biblio tab-exit WorldTabBar | biblioTabBar[0] Right -> explore
```

### DiscoverBrowser
```text
FOCUS_AUDIT Biblio no-move DiscoverBrowser | discoverCard_book-8[7] Down
FOCUS_AUDIT Biblio no-move DiscoverBrowser | discoverCard_book-9[8] Down
FOCUS_AUDIT Biblio no-move DiscoverBrowser | discoverCard_book-10[9] Down
FOCUS_AUDIT Biblio no-move DiscoverBrowser | discoverCard_book-11[10] Down
FOCUS_AUDIT Biblio no-move DiscoverBrowser | discoverCard_book-12[11] Down
```

## Theatre

`FOCUS_AUDIT_SUMMARY Theatre focusable=10 reached=7 unreachable=3 noMove=15`

### TopBar
```text
FOCUS_AUDIT Theatre no-move TopBar | modePillFocus_Theatre Up
FOCUS_AUDIT Theatre no-move TopBar | modePillFocus_Biblio Up
FOCUS_AUDIT Theatre no-move TopBar | topBarSearch/KeyboardAction Up
FOCUS_AUDIT Theatre no-move TopBar | modePillFocus_Tankoban Up
FOCUS_AUDIT Theatre no-move TopBar | colosseumTopbarUpdateButton/KeyboardAction Up
FOCUS_AUDIT Theatre no-move TopBar | colosseumTopbarUpdateButton/KeyboardAction Right
FOCUS_AUDIT Theatre no-move TopBar | topBarLeftChrome/KeyboardAction Up
FOCUS_AUDIT Theatre no-move TopBar | topBarLeftChrome/KeyboardAction Left
```

### FeaturedCarousel
```text
FOCUS_AUDIT Theatre no-move FeaturedCarousel | featuredSlide_0[0] Left
FOCUS_AUDIT Theatre no-move FeaturedCarousel | featuredSlide_3[3] Right
FOCUS_AUDIT Theatre unreachable FeaturedCarousel | featuredPrimaryAction_0
FOCUS_AUDIT Theatre unreachable FeaturedCarousel | featuredSecondaryAction_0
```

### TheatreTabBar
```text
FOCUS_AUDIT Theatre tab-exit TheatreTabBar | theatreTabBar[0] Right -> movies
```

### DiscoverBrowser
```text
FOCUS_AUDIT Theatre no-move DiscoverBrowser | discoverCard_movie-8[7] Down
FOCUS_AUDIT Theatre no-move DiscoverBrowser | discoverCard_movie-9[8] Down
FOCUS_AUDIT Theatre no-move DiscoverBrowser | discoverCard_movie-10[9] Down
FOCUS_AUDIT Theatre no-move DiscoverBrowser | discoverCard_movie-11[10] Down
FOCUS_AUDIT Theatre no-move DiscoverBrowser | discoverCard_movie-12[11] Down
```

### ContinueRow
```text
FOCUS_AUDIT Theatre unreachable ContinueRow | continueResume_tt2000
```

## Universes

`FOCUS_AUDIT_SUMMARY Universes focusable=9 reached=7 unreachable=2 noMove=15`

### TopBar
```text
FOCUS_AUDIT Universes no-move TopBar | modePillFocus_Tankoban Up
FOCUS_AUDIT Universes no-move TopBar | topBarLeftChrome/KeyboardAction Up
FOCUS_AUDIT Universes no-move TopBar | topBarLeftChrome/KeyboardAction Left
FOCUS_AUDIT Universes no-move TopBar | modePillFocus_Biblio Up
FOCUS_AUDIT Universes no-move TopBar | modePillFocus_Theatre Up
FOCUS_AUDIT Universes no-move TopBar | colosseumTopbarUpdateButton/KeyboardAction Up
FOCUS_AUDIT Universes no-move TopBar | colosseumTopbarUpdateButton/KeyboardAction Right
```

### FeaturedCarousel
```text
FOCUS_AUDIT Universes no-move FeaturedCarousel | featuredSlide_0[0] Left
FOCUS_AUDIT Universes no-move FeaturedCarousel | universesTributeCarousel Left
FOCUS_AUDIT Universes no-move FeaturedCarousel | universesTributeCarousel Right
FOCUS_AUDIT Universes no-move FeaturedCarousel | featuredSlide_3[3] Right
FOCUS_AUDIT Universes unreachable FeaturedCarousel | featuredPrimaryAction_0
FOCUS_AUDIT Universes unreachable FeaturedCarousel | featuredSecondaryAction_0
```

### UniversesSection
```text
FOCUS_AUDIT Universes no-move UniversesSection | universesSearch Left
FOCUS_AUDIT Universes no-move UniversesSection | universesSearch Right
```

### WorldPage
```text
FOCUS_AUDIT Universes no-move WorldPage | universesWorldScroll Down
```

### UniversesLedger
```text
FOCUS_AUDIT Universes no-move UniversesLedger | universesLedger[19] Down
```

## Vinyl

`FOCUS_AUDIT_SUMMARY Vinyl focusable=17 reached=13 unreachable=4 noMove=13`

### TopBar
```text
FOCUS_AUDIT Vinyl no-move TopBar | modePillFocus_Tankoban Up
FOCUS_AUDIT Vinyl no-move TopBar | topBarLeftChrome/KeyboardAction Up
FOCUS_AUDIT Vinyl no-move TopBar | modePillFocus_Biblio Up
FOCUS_AUDIT Vinyl no-move TopBar | modePillFocus_Theatre Up
FOCUS_AUDIT Vinyl no-move TopBar | topBarSearch_Vinyl/KeyboardAction Up
FOCUS_AUDIT Vinyl no-move TopBar | colosseumTopbarUpdateButton/KeyboardAction Up
FOCUS_AUDIT Vinyl no-move TopBar | colosseumTopbarUpdateButton/KeyboardAction Right
```

### VinylHero
```text
FOCUS_AUDIT Vinyl no-move VinylHero | vinylHeroSlide[0] Left
FOCUS_AUDIT Vinyl no-move VinylHero | vinylHeroSlide[0] Right
FOCUS_AUDIT Vinyl unreachable VinylHero | vinylHeroOpenCover
FOCUS_AUDIT Vinyl unreachable VinylHero | vinylHeroOpenTitle
FOCUS_AUDIT Vinyl unreachable VinylHero | vinylHeroPlay
FOCUS_AUDIT Vinyl unreachable VinylHero | vinylHeroSave
```

### WorldTabBar
```text
FOCUS_AUDIT Vinyl tab-exit WorldTabBar | vinylFlowTabs[0] Right -> discover
```

### WorldPage (shelf index)
```text
FOCUS_AUDIT Vinyl no-move WorldPage | vinylHomeRowIndexRow_albums_for_youAction[0] Left
```

### VinylShelf
```text
FOCUS_AUDIT Vinyl no-move VinylShelf | vinylCard_albums-for-you_0[0] Down
FOCUS_AUDIT Vinyl no-move VinylShelf | vinylCard_albums-for-you_1[1] Down
FOCUS_AUDIT Vinyl no-move VinylShelf | vinylCard_albums-for-you_2[2] Down
```

## Negative control — Biblio TopBar

Temporarily disabled `modePillFocus_Tankoban` just after the fixture took its entry snapshot. This preserved the denominator and tested whether the walk would detect the lost stop. The audit listed that pill as unreachable only in the mutated run. The mutation was removed and the audit rerun.

```text
Before:   FOCUS_AUDIT_SUMMARY Biblio focusable=11 reached=9 unreachable=2 noMove=17
Disabled: FOCUS_AUDIT_SUMMARY Biblio focusable=11 reached=8 unreachable=3 noMove=16
          FOCUS_AUDIT Biblio unreachable TopBar | modePillFocus_Tankoban
Restored: FOCUS_AUDIT_SUMMARY Biblio focusable=11 reached=9 unreachable=2 noMove=15
```

## After Slice 2

Measured with the same offscreen runner at 1280×720 in TV mode. Every covered surface now asserts `unreachable == 0` in its visible entry snapshot; `noMove` remains diagnostic. The walk still logs exits from default tabs and does not count controls first exposed after scrolling in the snapshot denominator. A collection-managed Continue tile is one stop: TV OK invokes exactly the same resume action as the pointer button.

```text
FOCUS_AUDIT_SUMMARY Home focusable=7 reached=7 unreachable=0 noMove=48
FOCUS_AUDIT_SUMMARY Tankoban focusable=11 reached=11 unreachable=0 noMove=20
FOCUS_AUDIT_SUMMARY Biblio focusable=11 reached=11 unreachable=0 noMove=19
FOCUS_AUDIT_SUMMARY Theatre focusable=10 reached=10 unreachable=0 noMove=19
FOCUS_AUDIT_SUMMARY Universes focusable=9 reached=9 unreachable=0 noMove=17
FOCUS_AUDIT_SUMMARY Vinyl focusable=17 reached=17 unreachable=0 noMove=13
```

Home mounts Main's actual TopBar, Home Flickable, Continue component and focus handlers by extracting their inline QML, like the existing Home boundary test. The walk starts at Main's `focusHomePrimary()` and enters the default Tankoban widget, a two-entry offline Continue rail, the Universes Hall and the feedback row. The entry snapshot has seven stops; the walk visits further stops below the fold. Widget and Hall tab changes are recorded as exits. This does not mount the native Main window (including its native player/session dependencies), live profile/providers, the taskbar or overlays, and does not test activation destinations. The existing TV suite separately exercises the closed-dock boundary with Main's exact handler.

Negative control: temporarily bypassed the shared Down-to-primary branch. All four Featured/Vinyl TV and desktop journey rows failed at the first Down. The four Featured worlds each reported two unreachable buttons, and Vinyl reported four unreachable faces; the zero assertions failed in all five. Restored results: **9 passed, 0 failed** for the audit and **13 passed, 0 failed** for TV navigation (no skips or blacklists).

## After Slice 3 — world tabs and Back

Stock Qt 6.11.1 Quick Test, same 1280×720 TV snapshot and offscreen/software/Basic settings. The Biblio fixture now explicitly selects Discover: the app opens Books by default at `ec6f386f2`, so without that selection the old audit waits for a hidden Discover browser to load. To compare like for like, the **before** pass used the corrected fixture with the new ordered route disabled in the three tabbed `WorldPage` worlds. The **after** pass restored it and included the new embedded Universes journey.

| World | Focusable / reached / unreachable, before → after | No-move presses, before → after |
|---|---:|---:|
| Home | 7 / 7 / 0 → 7 / 7 / 0 | 48 → 48 |
| Tankoban | 11 / 11 / 0 → 11 / 11 / 0 | 20 → 18 |
| Biblio | 11 / 11 / 0 → 11 / 11 / 0 | 20 → 17 |
| Theatre | 10 / 10 / 0 → 10 / 10 / 0 | 21 → 19 |
| Universes (standalone snapshot) | 9 / 9 / 0 → 9 / 9 / 0 | 17 → 17 |
| Vinyl (out-of-scope control) | 17 / 17 / 0 → 17 / 17 / 0 | 13 → 13 |

The unreachable assertions were already zero and are unchanged. No-move counts are diagnostic, not a target of zero: they include valid outer edges and requests to the unmounted dock. `tab-exit` still records changing the selected tab, not losing focus. The separate journeys explicitly check that the highlight stays on the bar after the content changes, that Down restores the same card, and that Back first returns to the tabs and then requests Home. The Universes journey mounts Main's actual Home-embedded Hall and its Universes/Tributes tabs; the standalone audit retains its tabless preview layout. Home has no dedicated Universes pill, so the Hall returns to Home's existing top-bar entry.

**9 passed, 0 failed** for the comparable before audit; **10 passed, 0 failed** after (no skips or blacklists). Negative control: removing only `WorldPage`'s explicit Up exit made Tankoban, Biblio and Theatre each fail `Up from the first section must focus the current tab pill`. All three passed after restoration.
