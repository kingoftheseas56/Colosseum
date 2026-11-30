# James Bond — Universe spec

**Status:** decided by Hemanth on 2026-11-30. Not built yet.

**Law:** [UNIVERSE_PAGE_LAW.md](../UNIVERSE_PAGE_LAW.md). **Catalogue:** Preflight's consolidated audit `UCM-BOND`, held outside the repo at `Universes-Catalogue-Audit-20261129/consolidated-132/UCM-BOND/` (REPORT.md, catalogue.json, records.jsonl).

This spec says what the page **is**. The audit says which identities **qualify**. Only an audit record that is exact and English goes on the page, and that holds here too.

## Template and order

Literary saga template (`standardPage: "wizarding"`). Remove `archived` from the roster entry in [Universes.js](../../qml/Universes.js).

| # | Section | Display |
| --- | --- | --- |
| 1 | **The films** | One cinema-wall showcase **per Bond actor** |
| 2 | **The music** | Record wall, grouped by actor to mirror the walls |
| 3 | **The novels** | Bookcase: Ian Fleming's originals |
| 4 | **Featured** | Only once an official Bond 26 trailer exists |
| 5 | **Information** | The literary folio |

There is no audiobook section, no comics and no manga. Hemanth's brief is "showcases per Bond actor… that's all", plus the music ("Bond music too iconic"). The novels are Claude's proposal, which Hemanth accepted on 2026-11-30.

## 1 · Films: one showcase per actor

Each showcase is a `WizardingCinema` film group, in release order within the actor. The 25 Eon films are already pinned in the roster and the audit (25/25 exact).

| Showcase | Films |
| --- | --- |
| **Sean Connery** | Dr. No · From Russia with Love · Goldfinger · Thunderball · You Only Live Twice · Diamonds Are Forever · *then* **Never Say Never Again** (tt0086006) as the unofficial closer |
| **George Lazenby** | On Her Majesty's Secret Service. This is deliberately a single-poster showcase, shown as the odd one out and not folded into Connery's. |
| **Roger Moore** | Live and Let Die · The Man with the Golden Gun · The Spy Who Loved Me · Moonraker · For Your Eyes Only · Octopussy · A View to a Kill |
| **Timothy Dalton** | The Living Daylights · Licence to Kill |
| **Pierce Brosnan** | GoldenEye · Tomorrow Never Dies · The World Is Not Enough · Die Another Day |
| **Daniel Craig** | Casino Royale (2006) · Quantum of Solace · Skyfall · Spectre · No Time to Die |

- *Never Say Never Again* carries a quiet "unofficial" mark on its card and nothing louder.
- **The 1967 *Casino Royale* (tt0061452) is left out.** It is a spoof, not a Bond film.
- Bond 26 is unannounced. It stays off the walls until it has a verified ID and official art.
- Documentaries, featurettes and the 1954 *Climax!* episode are left out (the audit holds them unresolved).

## 2 · Music: the record wall

`WizardingShelves`, with square album covers.

- **Grouping:** the same six actor groups, in the same order as the walls, so each film's album sits where its poster does.
- **One release per film:** the original motion-picture soundtrack album, matched to its film by the audit's `score_for` / `theme_for` link.
  - The audit has 23 of the 25 Eon score albums as exact YouTube Music browse IDs.
  - **The Man with the Golden Gun** and **A View to a Kill** album identities are open. Their films get no album card until the identities are pinned. Leave a gap in the group rather than a placeholder.
- **Never Say Never Again's** album sits at the end of the Connery group, as on the wall.
- **Theme singles:** a theme-song single ("Skyfall", "Goldfinger"…) does **not** get its own card when its film's album already carries the song. Expanded editions, orchestral re-recordings and concerts are left out.
- **Route:** music opens in Vinyl by exact browse ID.

## 3 · Novels: Fleming's originals

`WizardingBookcase`, eight books per case.

- **Contents:** Ian Fleming's twelve novels and two short-story collections, in publication order. All 14 English ebook IDs are exact in the roster and the audit. They open in Biblio.
- **Continuation novels are not on the page for now.** That covers Amis, Gardner, Benson, Faulks, Deaver, Boyd, Horowitz, Higson, Young Bond, Moneypenny and Double O. The audit lists 55 ready English additions, so they can come later as a second bookcase if Hemanth wants them.
- **Audiobooks are not on the page.** The audit's exact recordings (Simon Vance, Dan Stevens, Richard Armitage…) are held, not shown.

## 4 · Featured

Use the latest official trailer from an official Bond / Eon / MGM / Amazon channel.

No Bond 26 trailer exists yet, so the page has **no Featured section** (law §2: a section without data does not render). Do not reuse an old film's trailer.

## 5 · Information

The literary open-book folio (`WizardingInformation`).

- **Synopsis:** a sourced, spoiler-light excerpt. The current roster blurb is stale on the latest literary release (audit open item), so it is not reused as-is.
- **Created by:** Ian Fleming.
- **Catalogue credits:** Cinemeta, YouTube Music, Apple Books.

## Art

- Posters at 300×450, albums at 360×360 and book covers at 400×600, stored locally under `assets/universes/literary/james-bond/` with an `art-sources.json`.
- The mark is already in the repo: `assets/universes/marks/james-bond.png`.

## Acceptance (beyond the law's checklist)

- Six actor showcases in the order above.
  - Lazenby's has exactly one poster.
  - Never Say Never Again closes Connery's, marked unofficial.
  - The 1967 Casino Royale appears nowhere.
- The music groups mirror the walls one-to-one. Every album opens its exact Vinyl release. There are no cards for the two open albums.
- The bookcase holds the 14 Fleming books in publication order, all English, each opening its exact Biblio entry.
- No Featured section until an official Bond 26 trailer exists.
