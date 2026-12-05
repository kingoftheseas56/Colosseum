# Feria Plan

The one place for Feria's product decisions. Every agent working on Feria reads this first.
Rebuilt 2026-12-06 by Agent 0 (Claude) from Hemanth's own messages: Codex chat archive (Sep–Dec 2026, including the compressed August–October chats), ChatGPT Preflight exports, Preflight Arc 6 and Arc 61, and a 22-site check.
Hemanth's words are quoted. A later decision replaces an earlier one; replaced decisions are struck through or marked **REPLACED**.
To change anything here, Hemanth says so and the new decision is added with its date.

## 1. What Feria is

There are two things called Feria (Hemanth, 2026-12-05):

- **Feria mode** is the near-term product: "my browser-based TV OS, which takes a set of websites and turns them into apps through browser customization ... what Fire Stick, Android TV, and all these things are, we do that through the web approach."
- **Feria browser** is a long-term ambition, "much like Colosseum OS": a browser people would choose over Chrome (2026-10-09; 2026-12-01: "a browser that is actually better than Chrome").

Lasting principles:

- "We are not creating a browser. but apps with a browser." (2026-08-19)
- "Feria is our take on TV OS and a legal safe haven alternative to everything we provide in the other worlds." (2026-10-20) Feria is the legal twin of Theatre, Tankoban and Biblio: legal watching, reading and listening.
- "In Feria especially, we are treating each site as its own app ... We lock." (2026-10-07)
- "If a provider cannot open inside Feria, it's no longer a provider." (2026-09-25)
- "Colosseum itself is a TV OS emulator meant to be used with keyboard and mouse ... suited for remotes/joysticks but still primarily a keyboard/mouse experience. Very few layers. Instant clicks." Learn from PlayStation 5 and Xbox, not the "slop" of Fire TV or Google TV; Plasma Bigscreen "is our religion". (2026-09-23)
- "We are building a chrome-grade browser for Feria. Let's never resort to opening external sites." (2026-10-30) Links that open Windows' default browser today get moved into Feria once the browser is complete.
- Core Feria first; Chrome parity can follow. (2026-10-20) No Chrome extensions: Colosseum writes its own built-in features. (2026-12-01)
- Desktop only. "Feria (and vault) aren't even part of Android's scope and will never be added to android." (2026-10-18) An Android TV or Fire Stick version of Colosseum is a long-term idea (2026-11-01), separate from this plan.

## 2. Engine

- **Qt WebEngine only. "webview2 goes, qtwebengine only."** (2026-12-06) The WebView2 host (`qml/feria/FeriaWebView2*.qml`, `native/feria/provider-host/`, and the engine choice in `PorticoDiscoveryHostView.qml`) is to be removed.
- History: in August Hemanth decided "We won't be using webview2 tho. Qwebengine is what we'd be using". On 2026-09-23 stock Qt WebEngine had no Widevine key system and no H.264 (Shaka error 6001), so WebView2 came in as a workaround; Netflix played in WebView2 on about 2026-09-24 ("we watched breaking bad, 30 mins of it"). A Qt WebEngine 6.11.1 build with the proprietary codecs completed on Laptop 2 on 2026-10-16 (135/135 build steps). **Prime and Netflix played in Qt WebEngine on 2026-12-01.**
- Releases still ship the stock engine without the codecs. Shipping the codec-enabled engine is a release blocker (section 7).
- Widevine: Colosseum ships no CDM (Content Decryption Module, the Widevine library). Qt uses the first installed one it finds; on Windows it checks Edge before Chrome. Feria must never bundle or download a CDM itself. A certified signed path for full quality goes through castLabs or Google later. Research: `Brotherhood/agents/feria-widevine-research/REPORT.md`.
- Repeated engine compiles on GitHub Actions most likely got the GitHub account flagged as "spammy" (Hemanth, 2026-10-14). Do not compile the engine on GitHub CI.

## 3. Where Feria lives in Colosseum

- Opened from the **Colosseum taskbar**, not one of the top worlds. Its icon sits "right between Colosseum icon and the vault, always visible even without extending the taskbar" (2026-09-25). The icon must read as a TV (2026-09-25).
- ~~Feria as the 4th world~~ (2026-09-24, then reversed): "not a fan of feria ... as the 4th world, very asymmetrical. Let's make a taskbar icon." On 2026-10-02 it was confirmed again: "it's still supposed to be different from the rest of the app and needs to be launched through the task bar."
- Name: Portico, then Siaran, then **Feria** ("Spanish for fair or festival", 2026-09-24).
- It matches the main app's look: "study the QML of ... the three worlds. Feria strays away from the main app's aesthetics. The font, font size, tile size" (2026-10-02). It has Colosseum's own back, minimise, maximise and close controls (2026-10-03).
- Real service logos only: "we are gonna use real netflix, youtube, prime etc logo no cheap shit" (2026-09-24).
- While unreleased, Feria shows on Home and Universes as a locked "Coming soon" continent, "the land of the internet" (2026-11-17). Manhwa keeps its place until Feria ships (2026-11-18).

## 4. Feria home (Portico) and accounts

From Arc 6 (approved 2026-08-19; `Preflight-Architect/arcs/06-streaming/specifications/PRODUCT-CONTRACT.md`) and the Feria corrections that followed:

- **App showcase** (the service tiles) is Feria's main attraction, the counterpart of the worlds' carousel. **All / Watch / Listen / Read** sit below it, where Discover / Movies / Shows sit in Theatre (2026-09-24).
- **Continue Watching** sits below the app showcase, the way it does in the worlds (2026-10-04). It only lists what Feria has seen you start ("prospective-only"). Show only what can honestly be shown, and say nothing about what can't: "Why do we even need to acknowledge that we can't show subscription details. We say nothing" (2026-09-25).
- **No trackers for now**: "if the users demand anything we will see them but for now no trackers. just continue watching" (2026-09-25).
- Title availability comes from JustWatch or the Stremio streaming-catalogue add-ons (2026-10-03). ~~Stremio streaming catalogues as the home catalogue~~ (2026-09-23) is **REPLACED** for the Vault by 2026-12-01 ("remove streaming catalogues from catalogues"). Check before reusing them in Feria.
- From Arc 6: a slim left rail of service icons in your own order; a right-hand details drawer; one search across all services, each title shown once; sign-in only on the service's own page; no browser bars, with a strip that slides down from the top edge or on Escape.
- **Accounts** (2026-10-04): in the other worlds, the profile shows normal settings plus a Feria section. Inside Feria it shows only Feria's settings. **Your Feria** is a taskbar item in Your Colosseum's usual position. Feria activity stays separate from Your Colosseum ("better if we separate the OTT streaming from the torrent streaming"), and its activity controls are independent.

## 5. Inside an app: sidebar, look, Spaces

Mostly decided 2026-10-07 (ChatGPT chat "Refine Browser UI Direction"; Codex 2026-10-07 and 2026-10-14):

- **Core tenets: invisible, bleeding into the skin of the app.** Glass, almost no browser chrome, Colosseum's background showing through, no widget-like floating panels. The web address sits inside the browser chrome, not in a floating card.
- **Each app gets its own retractable sidebar, modelled on Zen Browser's Compact Mode** (and Arc: "a side bar makes any website feel more app-ish"). Each app's sidebar and pop-ups are skinned in Colosseum glass plus that service's own icons: "Netflix should feel like Netflix. Manga Plus should feel like Manga Plus. Same engine underneath, completely different skin on top."
- **The sidebar may resize the page; nothing may pop over it.** "That's where I think should compromise. The sidebar must be able to resize the page. But no pop-ups or settings or the website page itself is a hard rule." (2026-10-07, 15:59; confirmed 2026-10-08.) ~~"No resizing the bar when the sidebar appears"~~ (2026-10-07, 15:56) was **REPLACED** minutes later.
- The sidebar can also hold the site's own navigation (for YouTube: Home, Subscriptions, Shorts), so sites are easier to move around (2026-10-07).
- **Tabs live in the sidebar**: the site icon and page title only. No border, no capsule, at most a faint glass shade on the active one.
- **Spaces, not tabs**: "New tab" becomes **Watch Spaces / Read Spaces / Sound Spaces**, with Play Spaces for games as a possible fourth.
- **Taskbar**: one icon per open app. "Not app icons holding all the multiple sessions."
- **Max** takes the app to full size and back to exactly where it was; it never stretches the browser inside Feria. Hemanth also asked why "Open in separate window" exists at all (a question, not a ruling).
- It is still a real browser: web address, back and forward, security state, Spaces and downloads stay, just styled to blend in.
- Hemanth called a sidebar screenshot from 2026-10-14 "our dream sidebar, something even better than this". HTML prototypes: `feria-sidebar-prototype-r2.html` (2026-10-14), per-app side-panel customisation for Netflix and Prime (2026-10-08).
- ~~Tabs as Colosseum taskbar items with no web address~~ (2026-10-06) is **REPLACED** by the sidebar on 2026-10-07. ~~"No vertical sidebars, use the top 10 lists"~~ (2026-10-02) was about Feria's home rows, and is replaced for the in-app browser by the sidebar decision.

## 6. Built-in extensions ("packs")

- "Should we legit create an app-store of all the extension sites like netflix, prime have? Not tampermonkey scripts or transferring zips but our custom recreations of the extensions" (2026-10-05). These are Feria-owned features in an in-app catalogue, with toggles and settings. They are not Chrome extensions.
- Ads: "there are gonna be no advert pop-ups. we are gonna adblock the shit outta these websites" (2026-10-05).
- Research (ChatGPT "Research Feria Packs", 2026-10-06):
  - **Reader Pack v1**: WEBTOON first, then MANGA Plus, then VIZ (extras only). Focus mode, fit to width or height, background theme around the pages, arrow-key navigation with progress.
  - **Music Pack v1**: YouTube Music. Compact now-playing, play controls, shortcuts, progress feeding Feria's Continue row. No queue editing or lyrics yet.
  - **Book Mode**: built from Open Book Reader and Mozilla Readability, for ordinary web pages. Kindle and Play Books keep their own readers.
  - Every pack must switch on and off cleanly and survive in-page navigation (single-page apps). It runs in Qt's isolated script world, with settings stored per profile, service and pack.
- Arc 61 donors: OpenSkip (skip intros), Web Scrobbler, Universal Trakt Scrobbler (reference only), MAL-Sync (research only, GPL licence).
- Decisions still open from 2026-10-06: one pack switch or a switch per site; progress marker always shown or only with the toolbar; shortcuts inside Colosseum only or across the whole PC; leave VIZ's own reader controls alone (recommended: yes).

## 7. Status (2026-12-06)

| Area | State |
|---|---|
| Portico home, service tiles, Continue row, See All | Built (`qml/feria/Portico*`, `FeriaWorld.qml`) |
| Per-site app mode (style tweaks, arrow keys, hides footers) | Built, early (`qml/feria/FeriaAppMode.js`) |
| Browser sets 1–4 (foundation, history/bookmarks, site interaction, daily features) | Built (`docs/feria-browser-*-set-*.md`) |
| Per-app sidebar, Spaces, per-app skins | **Not built** (section 5) |
| Transient top strip (Arc 6) | Not built; a permanent 44 px Restore strip exists (`FeriaFullSizeHost.qml`) |
| Packs (section 6) | Not built; YouTube Music identity connector exists (D1–D6) |
| Codec-enabled engine in releases | **Not shipped**: releases use the stock engine and `-DCOLOSSEUM_FERIA_IN_APP=OFF` |
| WebView2 removal | To do (section 2) |
| DRM playback | Prime and Netflix played in Qt WebEngine 2026-12-01 (Hemanth) |
| Feria state across updates | Not covered by the upgrade smoke test |

22-site check (2026-12-06, `Brotherhood/agents/feria-mode-site-check/SUMMARY.md`):

- Closest to ready: MANGA Plus, WEBTOON, Kindle, VIZ (use the Shonen Jump route for India).
- Remove for India: Disney+ (JioHotstar replaces it), HBO Max, Hulu, DC Universe Infinite, Marvel Unlimited (shut down 2026-12-07), Apple Books (no web reader).
- Common gaps:
  - the arrow-key script fights site keys (Prime and YouTube use arrows for seek and volume);
  - the permanent Restore strip;
  - the two engines keep separate logins (this goes away with WebView2).

## 8. Open questions for Hemanth

1. Netflix and Prime in the first release: label them experimental, and fall back to the service's own page when playback fails? (Widevine research, 2026-12-05)
2. The four pack questions in section 6.
3. "Open in separate window": keep it or remove it?
4. Is the Arc 6 slim left rail of service icons still wanted on the Portico home, given the newer per-app sidebar?
5. Which Portico home variant is the real one? `qml/feria` holds Combined, Parity, Discovery and Focus versions side by side.

## Sources

- Codex archive extraction of Hemanth's Feria messages, 2026-08 to 2026-12 (Brotherhood scratch; method: `node` zstd reader over `~/.codex/sessions`).
- ChatGPT exports in `C:\Users\Suprabha\Downloads`: `Browser Brainstorm Begun.md` (August), `gpt-Research Feria Packs-20261206-0019.md` (2026-10-06), `gpt-Refine Browser UI Direction-20261206-0017.md` (2026-10-07).
- Preflight arcs: `Preflight-Architect/arcs/06-streaming/`, `arcs/13-streaming-local-agents/` (Portico mocks, Feria Slice 0 decision packet), `arcs/61-feria-first-class-world-ux/`.
