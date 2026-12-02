# Universe page law

Use this law for all Colosseum Universe work, including Dots previews, Dots handoffs and production candidates. Each assignment names:

- the franchise and its approved format;
- the source revision;
- the catalogue audit;
- any intentional franchise-specific decisions.

Read this file and the repository [agent instructions](../AGENTS.md) before building. Hemanth's decisions are recorded with dates. A later dated decision from him overrides an earlier line here.

## 1. Absolutes

These hold for every Universe. Breaking one is a defect, whoever made the page.

1. **English editions only.** Books, manga volumes, novels, guidebooks and their covers are the English editions (Hemanth, 2026-11-30: "only english bro, always english").
   - Japanese editions stay out, even when an audit marks them ready.
   - Songs, OP/ED videos and Japanese-language screen works are not editions, so they are fine.
   - A spin-off with no English edition is left out.
2. **Verified identity or nothing.** Every work carries its exact provider ID (§3). A similar title, a search hit or a playable source does not establish identity.
3. **Every work has real art, stored in the app.**
   - Art lives under `assets/universes/<template>/<franchise>/`, at the sizes in §5.
   - An `art-sources.json` beside it records where each file came from.
   - Profiles carry no remote image URLs.
   - Art that cannot be verified falls back to the app's default poster treatment with the correct title, and the gap is reported. Text placeholders such as "artwork unavailable" are never used.
4. **No notices on the page.** No toasts, no "preview" route text, no explanatory captions about missing data. State shows outcomes.
5. **No web links out.** The page routes into Colosseum (Tankoban, Theatre, Biblio, Vinyl, Extensions), never to a browser.
6. **Hemanth's copy is his.** Quotes, captions and anything else he supplies go in verbatim. Never trim, paraphrase or excerpt them; ask first. Blurbs are sourced text (Cinemeta, the add-on, an official publisher), never self-written.
7. **One page, one scroller.** The page scrolls with the house wheel glide and keyboard controller (`ScrollGlide`, `KeyboardScrollController`). Inner rows scroll sideways only, and the vertical wheel always reaches the page.
8. **Never fork a house part.** Extend the shared component with an opt-in property, and keep every existing consumer unchanged (§6). A preview's private copy of a shared component never ships.

## 2. Templates

A Universe gets a **standard page** from a template. A **Tribute** is a separate hand-made art page, and its data is never edited for the standard page.

| Template | Route (`standardPage`) | For | Profile data |
| --- | --- | --- | --- |
| Literary saga | `wizarding` → [WizardingWorldPage](../qml/WizardingWorldPage.qml) | book-led and screen-led sagas (Harry Potter, Dexter, Dune, The Witcher…) | [LiteraryUniverseData.js](../qml/LiteraryUniverseData.js) |
| Manga / anime | `animeUniverse` → [AnimeUniversePage](../qml/AnimeUniversePage.qml) | manga-led franchises (Attack on Titan, One Piece, Naruto, Dragon Ball…) | [AnimeUniverseData.js](../qml/AnimeUniverseData.js) |

The roster entry in [Universes.js](../qml/Universes.js) sets `standardPage`, and Main routes by it. A franchise moves onto a template by adding its profile and its `standardPage`; nothing else in the shell changes.

### Manga / anime template: sections

Fixed order. A section without data does not render, and the index rail lists only the sections present.

1. **Manga.** The glass-table Cover Flow of English volumes.
   - Further editions (the One Piece Colour edition) sit as pills beside the heading.
   - A franchise with several manga series (Naruto / Boruto / Two Blue Vortex) gets series tabs.
   - A one-volume work is not a tab; it goes to Spin-off manga.
2. **Anime.** Seasonal anime (Attack on Titan) gets the textured season wall. Anime without seasonal structure (One Piece, Naruto, Dragon Ball) gets **the classic Colosseum carousel** (`FeaturedCarousel`), one slide per series in franchise order (Hemanth, 2026-11-30).
3. **Anime Films.** The cinema wall, grouped by era where the franchise has eras.
4. **Live Action.** Two films get the Double Feature bill; one series gets the billboard. An announced work with no art goes to Spin-offs, not here.
5. **Light Novels.** The house bookcase, English only.
6. **Openings & Endings.**
   - The theme reels: openings, then endings.
   - Front covers of the first and last volume bookend the openings, and back covers bookend the endings.
   - A franchise with several anime gets one tab per anime, each with its own volume bookends.
7. **Soundtracks.** The record shelves. One Piece, Naruto and Dragon Ball have none. Music on a Universe page means soundtrack albums only: no rows of single songs, themes or performances (Hemanth 2026-11-30, "songs go"). An anime page's OPs & EDs are the one song section.
8. **Extras, each its own section, in its medium's widget (section 6).** Specials and lesser screen works go in a Theatre Reel; novels go on a shelf; comics use a Flow or Home Fan. A Poster Rail with See all is only for a named collection that no specific widget fits (e.g. **Guidebooks**). Each section is named for what it holds. There is no "Beyond the Saga" catch-all (Hemanth 2026-11-30).
9. **Featured.** Official trailers from official channels. **There may be more than one** (Hemanth 2026-12-01). Announced, unreleased works (e.g. Avatar's Kuruk) appear here as trailers, never on a cinema wall or in the Carousel. An announced work with no official trailer yet does not appear. Once released, it takes its normal tier: Avatar's Seven Havens is out, so it goes in the Carousel (Hemanth 2026-12-01).
10. **Author's Note** (Hemanth 2026-11-30; film-led Universes call theirs **End Credits**). The author's-note page: emblem, the author's portrait, one quote supplied by Hemanth, and the catalogue marks.

### Literary saga template

Follows the approved franchise order (§7).

## 3. Catalogue inclusion

**A franchise-appropriate work with a verified identity in the relevant Colosseum catalogue belongs in the Universe.** Streaming, reading, playback and download availability are separate facts. Record the provider, exact ID and evidence. Keep unresolved and scope-disputed leads apart from admitted entries.

| Medium | Required identity and destination |
| --- | --- |
| Ebook / novel | Exact Apple Books product ID for the English edition → Biblio. |
| Film or television | Cinemeta ID and type. A season uses the parent series ID plus an explicit requested season → Theatre. |
| Audiobook | AudioSilo work ID and recording ID → Biblio's audiobook bridge. |
| Music | Official YouTube Music album browse ID or track/video ID → Vinyl. |
| Manga | MAL ID (`seriesEntryRequested`, provider `anilist`, plus `requestedVolumeNumber` for a volume) → Tankoban. An edition with its own series identity (`mal:13:color`) uses provider `tankoban` and keeps its own progress. |
| Opening / ending | Exact YouTube video ID → Vinyl as a playing song, with the existing music-video view available. Back restores the Universe while playback continues (Hemanth 2026-12-01). |
| Trailer | YouTube video ID → Vinyl's yt-dlp video player, full screen over the Universe page (`UniverseTrailerLayer`). The app never switches to Vinyl; Back or Esc returns to the page, and the clip leaves nothing queued in Vinyl (Hemanth 2026-11-30). |
| Fan edit via add-on | The add-on's extension ID and meta ID (One Pace: `com.onepace.fedew`, `pp_onepace`). It opens the add-on's series when the add-on is enabled, otherwise Extensions. |
| Western comic | Exact GCD series or issue identity → the native comic catalogue route. |

**What counts as a work.**
- Whole works only. Episode-level cataloguing belongs to Tributes.
- OVAs, recaps, shorts and events are left out (Attack on Titan, 2026-11-30).
- **Exceptions:** One Piece keeps its TV specials as a Specials shelf ("One Piece specials are different"); Dragon Ball keeps its TV specials and OVAs the same way (Hemanth 2026-11-30: "specials are in").

**Volume covers.**
- English volume covers come from the app's own Tankoban catalogue (`tankoban_catalog.db`, BookWalker English art).
- Volumes the catalogue lacks come from Apple Books US by exact ID.
- The last bookend is the latest English volume.

**Openings and endings.**
- Use the TV opening and ending, creditless where it exists. The video matters more than the song, so full songs and lyric videos are not substitutes.
- Prefer official channels (the franchise's own, Crunchyroll, the studio or broadcaster).
- One clip per song, without version variants.
- Titles are the original romanised titles, and every clip carries its artist.

## 4. Inputs from Hemanth

These come from Hemanth and are never invented or substituted:

- the author quote and its attribution;
- the author's portrait (from an author's-note page);
- the back covers of the first and last volumes (one pair per bookended tab).

Until they arrive, the page renders without them: no quote line, no portrait frame, no back-cover bookend. It never shows a placeholder.

## 5. Conventions and aesthetics

**Art sizes.**

| Art | Size |
| --- | --- |
| Volume covers, books, spin-off manga | 400×600 |
| Film and series posters | 300×450 |
| Bookend covers | ~500×750 |
| Clip thumbnails | 640×360 (4:3 frames cropped of their bars) |
| Carousel art and Featured | 1280×720 |
| Page backdrop | 900×506 |
| Albums | 360×360 |

**Type.**
- Cinzel (bundled) for the franchise heading, section headings, index rail and display lettering.
- Switzer for UI text, metadata and the author's-note body.
- Variable fonts state their weight axis explicitly (`font.variableAxes`).

**Page.**
- The franchise backdrop is held well back behind a horizontal and a vertical scrim.
- The page runs to the window edge behind the dock, with the dock's height returned as end padding.
- Chrome is the house one: Back, the window controls and the retractable section index (`RowIndexSidebar`).
- The standard page never draws its own top bar.

**Artwork first.** Omit redundant captions, years, counts and tooltips where the art already says it. Every action keeps an exact accessible name, a visible focus state and keyboard activation.

**Pills and tabs** (editions, series, anime tabs) use the house pill: rounded, hairline border, gold when active or focused.

## 6. Widgets

**The widget manifesto is Hemanth's, ratified 2026-12-01, and it is law.** Each widget says what the content *is*. Use the widget whose job matches the content. Extend a widget with opt-in properties; never copy it or fork it per franchise.

### Getting in
- **Hall of Worlds**: the directory of Universes and Tributes. Hovering a row expands it to show one tagline, never a synopsis. (Deferred until every Universe page is done.)

### Screen
- **Theatre Showcase / Hallway** ([WizardingCinema](../qml/WizardingCinema.qml)): top-tier films or TV seasons on the cinema wall. Tabs switch between real trilogies, eras or shows, using their real names, never "Screen 1".
- **Carousel** ([FeaturedCarousel](../qml/FeaturedCarousel.qml) / [CarouselSlide](../qml/CarouselSlide.qml)): important series that don't need a whole cinema wall, one slide per series. Locally verified art sets `qualifiedArt: true`.
- **Theatre Reel** ([TheatreStrip](../qml/TheatreStrip.qml)): groups of lower-priority shows, specials or documentaries. Never a one-title reel.
- **Double Feature** ([AnimeDoubleFeature](../qml/AnimeDoubleFeature.qml)): a straight-on Grindhouse-style bill for two deliberately paired titles. Each half opens its own entry (examples: Attack on Titan's live action, Dexter's two comics).
- **Single Live-Action Showcase** ([AnimeLiveShowcase](../qml/AnimeLiveShowcase.qml)): one adaptation that warrants its own billboard.
- **Featured trailer** ([WizardingFeatured](../qml/WizardingFeatured.qml) + [UniverseTrailerLayer](../qml/UniverseTrailerLayer.qml)): official trailers (one or more) that play over the page. Unreleased works live here only.

### Books, manga and comics
- **Library wall** ([UniverseLibrary](../qml/UniverseLibrary.qml); [WizardingBookcase](../qml/WizardingBookcase.qml) for the compact shelf treatment): one physical bookcase. Its shelves and compartments divide eras or series, and books open on hover.
- **Tankoban Flow** ([MangaUniverseCoverFlow](../qml/MangaUniverseCoverFlow.qml) / [MangaCoverFlow](../qml/MangaCoverFlow.qml)): individual volumes or parts in reading order, each clickable. Separate sequences can get tabs.
- **Tankoban Home Fan** ([CoverFan](../qml/CoverFan.qml)): one stack stands for a group of comic series (for example, Gotham). Clicking the stack opens the group's See All, not an individual cover.
- **Poster Rail + See All** ([PosterRail](../qml/PosterRail.qml) + [TheatreSeeAllPage](../qml/TheatreSeeAllPage.qml)): a named collection when no more specific widget fits. Not the default for sequential comics.

### Audio and extras
- **Audiobook rack** ([WizardingShelves](../qml/WizardingShelves.qml), [WizardingNarrator](../qml/WizardingNarrator.qml)): narrator or edition tabs above the covers, or a dropdown when they won't fit. Companion is a tab only if there are companion recordings.
- **Soundtrack wall** ([WizardingShelves](../qml/WizardingShelves.qml)): album covers, grouped with tabs where useful. Extra albums go here, not in a separate poster row.
- **Openings & Endings** ([UniverseThemeReel](../qml/UniverseThemeReel.qml)): video-thumbnail reels with manga-cover bookends.
- **Gallery** ([WizardingGallery](../qml/WizardingGallery.qml)): stills and artwork.

### Closing page
- **Open-book folio** ([WizardingInformation](../qml/WizardingInformation.qml)): a franchise-specific name, the approved quote and the creator on the left page; monochrome catalogue marks on the right.
- **Author's Note** ([AnimeAuthorNote](../qml/AnimeAuthorNote.qml)): manga's closing page, with the author, quote, emblem and catalogue marks.
- **End Credits** ([UniverseFilmCredits](../qml/UniverseFilmCredits.qml)): the screen-led closer, with credits and catalogue marks, styled for the world.

The section index ([RowIndexSidebar](../qml/RowIndexSidebar.qml), with [ScrollGlide](../qml/ScrollGlide.qml), [KeyboardScrollController](../qml/KeyboardScrollController.qml) and [HouseScrollBar](../qml/HouseScrollBar.qml)) is shared navigation, not a content widget.

### Rules from Hemanth's own messages (also law)
The source is [universe-widget-manifesto-verbatim.md](universe-widget-manifesto-verbatim.md), Hemanth's messages quoted word for word. Where a line below and that file disagree, the file wins.
- **Dexter and Slow Horses order:** TV first, books second (Hemanth 2026-11-29, reaffirmed 2026-12-01).
- **Sherlock Holmes:** only the Cumberbatch *Sherlock* gets the cinema wall (Hemanth 2026-12-01); other adaptations follow the Carousel/Reel tiers.
- **DCAU tiers** (Hemanth 2026-12-01): there are no lesser DCAU shows. Every DCAU series gets cinema posters on the wall.
- **Dune** (Hemanth 2026-12-02): the cinema wall is for Denis Villeneuve's recent work (his films and Dune: Prophecy) plus Lynch's film. The Sci Fi Channel miniseries *Frank Herbert's Dune* and *Children of Dune* go in the Carousel.
- **QA review 2026-12-02 (Hemanth; source: Colosseum_Universe_QA_Complaints_2026-12-02.pdf):**
  - **Two-title categories:** a small category of exactly two titles (including two documentaries) uses the
    **Double Feature** (Dexter's Grindhouse bill), each half opening its own title. This takes precedence over the
    documentary Theatre Reel. Avatar's two documentaries and DCAU's two documentaries use it.
  - **Dragon Ball:** *Dragon Ball Z Kai* and *Super Dragon Ball Heroes* sit in the main Anime Carousel with the other
    series, never under Specials. Genuine specials and OVAs stay in Specials.
  - **Selector overflow, every selector:** category tabs (soundtracks, comic series/editions, narrators, authors and any
    analogous selector) stay on one row; when the full set cannot fit, the whole selector becomes a dropdown. Never wrap
    to a second line. Keep the active selection.
  - **Fan vs Flow:** a Tankoban Home Fan for any non-chronological group, **including collections of standalone comics
    and one-shots**; activating it opens See All with every item. A Volume Flow for any ordered multivolume manga,
    whatever the template (Ghibli's *Nausicaä*: seven English volumes, each its own destination). A Poster Rail never
    substitutes for either.
  - **Openings and endings start as video:** a Universe OP/ED starts its exact video immediately in Vinyl; soundtrack
    albums start as audio. Trailers keep their separate over-the-page behaviour.
  - **Back says where it goes:** when Back returns to the originating Universe, its label reads "Universe", not "Vinyl".
  - **Music session:** the taskbar's music-session icon restores the active music session, like the reader and player
    sessions (shell behaviour, outside the widget law).
- **Screen tiers:** the most important shows and films go on the cinema wall, important shows in the Carousel, and everything lesser in a Theatre Reel (Star Wars: Andor, The Mandalorian and The Clone Wars on the wall; the other Disney+ shows plus Rebels in the Carousel, led by Rebels through Ahsoka; everything else in reels). A TV show that deserves it gets the hallway too, with posters per season.
- **Tab names:** real part names. Never "Screen", "Screen 1" or similar ("remove 'screen'").
- **Anime:** seasonal anime gets cinema posters per season; long-running anime without seasons and multi-anime franchises use the Carousel; live action gets the Double Feature. Manga volumes use the Tankoban Flow: volumes visible, no rotating carousel, sideways drag with no scroll, no bottom bar, and a visible glass table under the volumes.
- **Comics:** the Home Fan is only for comic series that are not a chronology. Fans can sit side by side and stack into more rows (four groups: two fans per row, two rows). A fan doesn't send each comic to its own page; a click opens See All.
- **Library:** the books must be recognisable by their covers alone, because they carry no titles. Books are bigger in every Universe. Keep the book-opening animation.
- **Audiobooks:** narrators sit above the rack as tabs, never as a cover in the collection. The narrator with the most recordings comes first. Use a dropdown when the tabs are too long. Companion audiobooks go in the audiobook rack under their own tab.
- **Soundtracks:** use tabs. Additional scores (e.g. a game soundtrack) go in the soundtrack wall, never a separate row. **Albums only** (Hemanth 2026-12-01): there is no widget for a single song, so a theme song appears only as part of its soundtrack album. Find the album's ID; if no album holds it, leave it out. This applies to Moriarty the Patriot too.
- **Specials and documentaries:** a Theatre Reel.
- **What belongs:** a work belongs if it is part of the franchise and has a verified ID in the right Colosseum catalogue (Apple Books, AudioSilo work/recording IDs, Cinemeta, YouTube Music, MAL or GCD). The ID decides inclusion; the editorial hierarchy decides placement. Core works lead, and alternate editions sit with their work. A shared author is not enough (Slow Horses excludes Zoë Boehm). No games.
- **Headings:** no "Beyond the Saga", ever. Add headers where appropriate, saying what the section holds ("Just specials").
- **Section index:** it must never fall behind the page.
- **Closing page:** made for each world. Book-led Universes get the open-book folio ("the book style metadata is reserved for book based universes"); screen-led ones get End Credits (a black credit scroll, two columns: significant people on the left, our catalogues on the right; Star Wars gets the galaxy crawl); manga gets Author's Notes. The description is about the Universe, taken from Wikipedia or an official blurb, never AI-written. Every catalogue appears as a black-and-white icon. "Created by" goes on the left page. The name is creative, never "Information". Quotes are centred.

**Preview-only parts never ship:** `UniverseTheatreStrip`, `UniverseBookcase`, `CachedArt.js`, private icon sets, toasts.

## 7. Literary saga displays

| Medium | Display and interaction |
| --- | --- |
| Books and light novels | Desktop literary Universes use one face-out [library wall](plans/2026-12-01-universe-library-shelf-design.md). Compartments keep catalogue order; a long category keeps its rows together. The Android and anime-bookcase treatments remain unchanged. In all cases, activation opens the exact Biblio entry. |
| Films and seasons | A textured cinema wall of framed, perspective-mounted posters. Meaningful series, continuities or eras get separate showcases, and season cards use season art. Activation opens the exact title or season. Outer scrolling stays usable over the wall. |
| Music | A straight, face-on record wall of square covers, grouped by franchise branch where relevant. |
| Audiobooks | The same wall. Narrator or edition tabs sit above the covers (a dropdown when they don't fit), the narrator with the most recordings first; every tile is an exact recording. |

**Approved orders:**
- The Wizarding World: the seven novels, the film showcases (Harry Potter and Fantastic Beasts separately), audiobooks, soundtracks.
- Dexter: TV first (seasons 1–8 with Early Cuts between 1 and 2, then New Blood and Resurrection), then soundtracks, books, audiobooks.

**Literary Information** uses the open-book folio:
- Synopsis and **Created by** on the left page; catalogue credits on the right.
- Cinzel labels, Switzer body (18 px desktop / 16 px compact).
- A short, sourced, spoiler-light excerpt.
- Verified monochrome provider marks, or the name alone when a mark is unverified.

## 8. Franchise decisions

Each franchise with decided structure has a spec in [docs/universes/](universes/). The spec says what the page is; Preflight's consolidated audit (`UCM-<CODE>`) says which identities qualify.

- **James Bond** (2026-11-30): literary template; [spec](universes/JAMES_BOND.md).
  - One cinema showcase **per Bond actor**. Lazenby's is a single poster. *Never Say Never Again* closes Connery's as unofficial. The 1967 spoof is left out.
  - A record wall that mirrors the actors ("Bond music too iconic").
  - Fleming's 14 books in a bookcase.
  - No audiobooks, comics or manga.
- **Studio Ghibli** (2026-11-30): literary template; [spec](universes/STUDIO_GHIBLI.md).
  - Film showcases **by director**: Miyazaki, Takahata, then the studio's others.
  - A **music showcase**: one score per film, mirroring the walls.
  - Nausicaä's manga keeps its own named section; English studio books sit in the library.
- **One Piece** (2026-11-30): anime template.
  - Classic carousel of One Piece, One Pace and the Fish-Man Island special edition.
  - Specials kept.
  - No soundtracks.
- **Naruto** (2026-11-30): anime template, handed to Dots.
  - Manga series tabs; carousel; Light Novels section; OP/ED tabs per anime.
  - No soundtracks.

## 9. Building a new Universe

1. **Review first, against this law.** List what breaks §1, which template and section variants apply, and which inputs §4 needs from Hemanth.
2. **Data:**
   - Pin every identity (§3).
   - Store art locally with sources (§5).
   - Write the profile in the template's data file.
   - Set `standardPage` in the roster.
3. **Template changes** only through opt-in profile fields. Every existing profile renders and tests unchanged.
4. **Tests:**
   - A `tst_<Template><Franchise>.qml` modelled on `tst_AnimeUniverseOnePiece.qml`: section order, coverage counts, "every work has real art", exact routes for each medium.
   - The existing template tests pass unchanged.
5. **Evidence:**
   - Screenshots at 1280×720 and 420 wide: every section, and every tab.
   - **PASS / FAIL / BLOCKED / NOT RUN** per item, tied to the candidate commit and labelled by the environment that ran it.

Deliver through the working Git branch, plus a concise Dots-Colosseum delivery record linking commits and evidence. Use a packet only for local-only inputs (the Tankoban catalogue cover list, for example). Adoption to master follows Hemanth's approval.

### Assignment to give Dots

> Build the **[Universe]** standard page on the **[template]** template under docs/UNIVERSE_PAGE_LAW.md. Start from **[branch or exact commit]** and record the full SHA. Use the worked example **[profile]**, the attached **[catalogue list / audit]**, and these franchise decisions: **[decisions]**. Inputs from Hemanth still pending: **[quote / portrait / back covers]**. Return your branch and exact commit, the completed checklist, screenshots, the identities pinned or dropped, and known gaps.
