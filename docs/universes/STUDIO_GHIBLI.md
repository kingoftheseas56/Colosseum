# Studio Ghibli — Universe spec

**Status:** decided by Hemanth on 2026-11-30. Not built yet.

**Law:** [UNIVERSE_PAGE_LAW.md](../UNIVERSE_PAGE_LAW.md). **Catalogue:** Preflight's consolidated audit `UCM-GHIBLI`, held outside the repo at `Universes-Catalogue-Audit-20261129/consolidated-132/UCM-GHIBLI/`.

The consolidated audit was **PROVISIONAL** because its SCREEN lane had no final handoff. Preflight's recovery run `recovery-132/UCR-GHIBLI-SCREEN` (2026-11-30) closes that gap: all 25 feature films are exact (the 23 already listed, plus The Red Turtle tt3666024 and Earwig and the Witch tt12441478). Film identities come from that recovery's `rows.jsonl`. The music, book and manga lanes are final, though partial.

This spec says what the page **is**. The audit says which identities **qualify**. Only an audit record that is exact and English goes on the page, and that holds here too.

## Template and order

Literary saga template (`standardPage: "wizarding"`). Remove `archived` from the roster entry in [Universes.js](../../qml/Universes.js).

| # | Section | Display |
| --- | --- | --- |
| 1 | **The films** | Cinema-wall showcases **by director** |
| 2 | **The music** | Record wall: one score per film, mirroring the walls (Hemanth: "studio ghibli will have music showcase") |
| 3 | **Manga** | *Nausicaä* as a Volume Flow of its seven English volumes (QA 2026-12-02); studio books sit in the library |
| 4 | **Featured** | The Boy and the Heron's official trailer |
| 5 | **Information** | The literary folio |

Ghibli is a studio collection, not one continuity, so there is no story order beyond release dates. The films lead because they are what people come for; the music follows (Claude's ordering, accepted 2026-11-30).

## 1 · Films: showcases by director

`WizardingCinema` film groups, in release order within each.

| Showcase | Films |
| --- | --- |
| **Hayao Miyazaki** | Nausicaä of the Valley of the Wind (1984) · Castle in the Sky · My Neighbor Totoro · Kiki's Delivery Service · Porco Rosso · Princess Mononoke · Spirited Away · Howl's Moving Castle · Ponyo · The Wind Rises · The Boy and the Heron |
| **Isao Takahata** | Grave of the Fireflies · Only Yesterday · Pom Poko · My Neighbors the Yamadas · The Tale of the Princess Kaguya |
| **The Studio's other directors** | Ocean Waves (Mochizuki) · Whisper of the Heart (Kondō) · The Cat Returns (Morita) · Tales from Earthsea (Gorō Miyazaki) · The Secret World of Arrietty (Yonebayashi) · From Up on Poppy Hill (Gorō Miyazaki) · When Marnie Was There (Yonebayashi) · Earwig and the Witch (Gorō Miyazaki) |

**Identities.** The roster still uses title queries for 17 of the 23 films. Replace every one with the exact Cinemeta ID from `UCR-GHIBLI-SCREEN`: no title search at runtime.

**Edge cases:**
- *Nausicaä* predates the studio's founding but is a Ghibli film in every catalogue, so it stays, first in Miyazaki's showcase.
- *Earwig and the Witch* (tt12441478) is a Gorō Miyazaki TV film with a 2021 theatrical release. It goes in the "other directors" showcase.
- *The Red Turtle* (tt3666024) is an international co-production directed by Michaël Dudok de Wit. It is left out unless Hemanth wants co-productions.
- Museum shorts, Studio Kajino, documentaries and compilations are left out.

## 2 · Music: the record wall

`WizardingShelves`, with square covers.

- **Grouping:** by director, in the same order as the walls, so each film's score sits where its poster does.
- **One release per film:** the original soundtrack album for that film, matched by the audit's `score_for` link. The audit has 39 exact YouTube Music browse IDs.
  - Image albums, symphonic suites, vocal albums and later performances are left out. The mixed *Spirited Away Suite* is repertoire, not the score.
  - The Boy and the Heron has Japanese and English OST editions. Show one: the original Japanese score album.
  - Scores still open in the audit (Grave of the Fireflies, My Neighbors the Yamadas, Earwig and the Witch) get no card until they are pinned. Leave a gap rather than a placeholder.
  - Porco Rosso and Pom Poko have only Japanese-titled albums in the audit. They are fine to show, since music is not an edition (law §1), but the card is labelled with the film's English title.
- **Route:** music opens in Vinyl by exact browse ID.

## 3 · Beyond the Saga

`PosterRail` rows, each with See all.

- **Manga:** *Nausicaä of the Valley of the Wind*, Miyazaki's original manga (MAL 651), English VIZ edition. It is a separate work from the film. Film comics and other source manga are left out unless an English edition is pinned exactly.
- **Books:** only exact English ebooks from the audit, for example *Starting Point: 1979–1996* (1556295962), *Turning Point: 1997–2008* (1556301378), *The Studio Ghibli Chronicles* (6759577533) and the English *Zen and Ghibli*.
  - The Japanese and Italian editions in the same list are left out.
  - The source novels behind the films (Kiki, Howl, Earthsea, the Borrowers, Marnie) are held: the audit puts their scope with Head.
- **Audiobooks:** none on the page.

## 4 · Featured

The Boy and the Heron's official trailer (GKIDS or Studio Ghibli channel; record the uploader). If no official upload can be pinned, there is no Featured section.

## 5 · Information

The literary open-book folio.

- **Synopsis:** a sourced, spoiler-light excerpt about the studio.
- **Created by:** Hayao Miyazaki, Isao Takahata and Toshio Suzuki (the founders).
- **Catalogue credits:** Cinemeta, YouTube Music, MyAnimeList, Apple Books.

## Art

- Posters at 300×450, albums at 360×360, manga and book covers at 400×600, stored locally under `assets/universes/literary/studio-ghibli/` with an `art-sources.json`.
- The mark is already in the repo: `assets/universes/marks/studio-ghibli.svg`.

## Acceptance (beyond the law's checklist)

- Three director showcases in the order above, every film pinned by exact Cinemeta ID, Nausicaä first.
- The music groups mirror the walls. Each card is that film's original score and opens its exact Vinyl release. There are no cards for scores still open.
- Beyond the Saga holds only English editions.
- Every film carries its exact ID from `UCR-GHIBLI-SCREEN`, and no title queries remain in the roster entry.
