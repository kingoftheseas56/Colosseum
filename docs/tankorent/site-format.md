# Tankorent site file format (v1, draft)

**What it is:** one small JSON file per torrent site that tells Colosseum's
on-device search engine how to search that site and read its results.
It covers both torrent sites and direct-download sites (LibGen, GetComics,
AudioBookBay and the like): Hemanth, 2026-12-16, "keep it under tankorent".
**What it's for:** adding or fixing a site is editing a file, not shipping a new
Colosseum. The files ship as the Tankorent add-on; the engine inside Colosseum
contains no site.

Status: design draft, Agent 0, 2026-12-16. Owner of the arc: Agent 0.
Companion: `search-download-contract.md` (what search hands to Downloads).

## Ground rules

- **Our own format, written against the live site.** Jackett (GPL-2.0) and
  Prowlarr (GPL-3.0) may be read for reference: which sites exist, where a
  site keeps its magnet, its paging and quirks. Never paste their selectors,
  regexes or filter chains. This specification and the original site definitions use the [MIT terms](../../THIRD_PARTY_NOTICES.md#mit-terms-and-earlier-code).
- **No template language.** Jackett's Go templates and filter pipelines are
  where its files become unreadable (1337x.yml has 18 regex steps to tidy
  titles for Sonarr). Title cleanup is not the file's job: Colosseum's own
  matchers (`MangaNyaaSource`, `MusicTorrentMatcher`) already do it better.
- **Facts only, small fixed vocabulary.** A file says where things are and
  what kind of value they are. Every transformation is a named parser built
  into the engine (`size`, `count`, `date`), never free code.
- **Hosts are a fence.** The engine only fetches from hosts named in `mirrors`
  (and `resolve.hosts`). A tampered add-on cannot point Colosseum anywhere else.

## Why JSON, not YAML

Qt reads JSON natively on desktop, Android and TV (`QJsonDocument`); YAML
would add a parser library to every build. Extension manifests are already
JSON. The cost is no comments, so every file has a `notes` field for site
quirks, and the vocabulary avoids regex so escaping rarely matters.

## The file

```json
{
  "format": 1,
  "id": "nyaa",
  "name": "Nyaa",
  "version": "2026.12.16",
  "notes": "Free text: quirks, why a choice was made.",

  "worlds": ["tankoban", "theatre", "vinyl", "biblio"],
  "access": "public",

  "mirrors": {
    "strategy": "race",
    "urls": ["https://nyaa.si", "https://nyaa.land"]
  },
  "politeness": { "minIntervalMs": 2000, "maxConcurrent": 1 },

  "search": { ... },
  "resolve": { ... },
  "categories": { ... },
  "signals": { ... },
  "canary": { ... }
}
```

### Identity

| Key | Meaning |
|---|---|
| `id` | Stable forever. Downloads and settings key on it. Never reuse or rename. |
| `name` | What the user sees. May change. |
| `version` | Date-stamped file version; the add-on updates by it. |
| `worlds` | Which Colosseum worlds this site serves. |
| `access` | `public` for v1. `account` (login) is reserved, not built. |
| `links` | `torrent` (results carry a magnet, hash or .torrent) or `direct` (results carry a file link for Downloads' HTTP side). |

### Mirrors and politeness

- `strategy: "race"` asks every mirror at once the first time, keeps the
  fastest live one for the session, and races again only after it fails.
  `"ordered"` tries them in order (for sites that dislike parallel hits).
- `politeness` is per site: minimum gap between requests and how many may be
  in flight. The engine enforces it; a file cannot opt out.
- `transport` (optional): `"direct"` (default) or `"onion-ok"` when the site
  has a `.onion` mirror listed in `urls`. Ties in with Tankorent's existing
  onion discovery.
- **Encrypted DNS is always on.** The engine resolves every mirror host over
  DNS-over-HTTPS, because ISPs block well-known sites by DNS: on 2026-12-16
  1337x, rutor, FileMood and MixtapeTorrent did not even connect from
  Hemanth's Jio line. A file cannot turn this off. Cloudflare challenge pages
  (403 walls) are not solved; such sites stay out until they open up.

### `search`: the first stage, fast

Runs on every query. Must return enough to show a result row.

```json
"search": {
  "request": {
    "method": "GET",
    "path": "/?page=rss&q={query}&c={category}&f=0",
    "body": null
  },
  "response": "rss",
  "rows": "item",
  "fields": {
    "title":     { "from": "title" },
    "infoHash":  { "from": "nyaa:infoHash" },
    "torrentUrl":{ "from": "link" },
    "detailsUrl":{ "from": "guid" },
    "size":      { "from": "nyaa:size", "parse": "size" },
    "seeders":   { "from": "nyaa:seeders", "parse": "count" },
    "leechers":  { "from": "nyaa:leechers", "parse": "count" },
    "published": { "from": "pubDate", "parse": "date" },
    "category":  { "from": "nyaa:categoryId" },
    "trusted":   { "from": "nyaa:trusted", "parse": "flag" },
    "remake":    { "from": "nyaa:remake", "parse": "flag" }
  }
}
```

**Placeholders** in `path` and `body`: `{query}`, `{category}`, `{page}`,
`{limit}`, plus one per declared switch (below). Always URL-encoded (path) or JSON-encoded (body) by the engine.
No other substitution exists. In a JSON `body`, a value that is exactly one
placeholder takes its natural type (`"{limit}"` becomes the number 30), so
APIs that want numbers get numbers.

The shipped site files live with the add-on in `server/tankorent-worker/sites/`
(Nyaa RSS; Pirate Bay, Torrents-CSV and ExtraTorrents JSON), each checked live
with `server/tankorent-worker/checker/check_site.py`.

**`response`** picks how `rows` and `from` are read:

| `response` | `rows` is | `from` is |
|---|---|---|
| `rss` | element name of each item | element name in the item (namespaced names allowed) |
| `json` | dot path to the array (`hits`, `data.results`) | dot path inside one row |
| `html` | CSS selector for each row | CSS selector inside the row; add `"attr": "href"` to read an attribute instead of text |

**Parsers** (`parse`), the whole vocabulary:

| Parser | Reads | Example input |
|---|---|---|
| (none) | trimmed text | `One Piece 1201` |
| `size` | bytes from a human size, any unit | `9.4 MiB`, `1.5 GB`, `732 kB` |
| `count` | first whole number in the text | `Seeds 50` → 50 |
| `date` | RFC 822, ISO 8601, or relative | `Fri, 04 Dec 2026 13:43:20 -0000`, `10 hours ago` |
| `flag` | true for yes/true/1 | `Yes` |
| `magnet` | a magnet link, kept exactly as given | `magnet:?xt=urn:btih:...` |
| `url` | absolute URL resolved against the mirror, then fenced to its host | `/post-detail/9137a8/...` |
| `credits` | names in the title's last `( … )` group, split on `,` and `+` | `(Digital) (danke-Empire + nao, Rillant)` → danke-Empire, nao, Rillant |

**Identity fields.** A torrent row needs `title` plus at least one of `magnet`,
`infoHash`, `torrentUrl`, or `detailsUrl` with a `resolve` stage. A direct row
needs `title` plus `downloadUrl`, or `detailsUrl` with a `resolve` stage
(LibGen-style sites: results page, then mirror page, then the file).
Direct rows may also give `fileName`, `format` (`epub`, `cbz`, `m4b`...), `author`,
`year` and `language`; Colosseum shows them as the edition's facts. A magnet the
site gives is **kept whole** (trackers, `xt` v1 and v2); the engine only builds a
magnet from a bare hash when the site gives nothing else.

### `resolve`: the second stage, lazy

Only for sites whose search page lacks the magnet (1337x, some ExtraTorrents
rows). Runs when the user opens or downloads a result, never for the whole list.

```json
"resolve": {
  "when": "missing-magnet",
  "request": { "method": "GET", "path": "{detailsUrl}" },
  "response": "html",
  "fields": {
    "magnet":     { "from": "a[href^='magnet:']", "attr": "href", "parse": "magnet" },
    "torrentUrl": { "from": "a[href$='.torrent']", "attr": "href", "parse": "url" }
  }
}
```

Today's worker fetches up to 30 detail pages per search, eagerly; this stage
replaces that with one fetch for the one result the user picks.

A direct site may add `"idPath": "/ads.php?md5={id}"`: the same page built from
the site's own file id, on each of its `mirrors` in order. Downloads uses it to
fetch a fresh link for a file it already knows (a retry, a queued book) without
searching again; LibGen's links expire within minutes. (Added 2026-12-18.)

### `categories`: site categories → Colosseum worlds

```json
"categories": {
  "search": { "tankoban": "3_1", "theatre": "1_2", "vinyl": "2_0", "biblio": "3_1" },
  "map": {
    "1_2": { "world": "theatre",  "kind": "anime" },
    "2_1": { "world": "vinyl",    "kind": "lossless" },
    "3_1": { "world": "tankoban", "kind": "manga" }
  }
}
```

- `search` says which site category to ask for when the user searches from a
  given world (fills `{category}`). Missing means "no filter".
- `map` labels each result. Unmapped categories still show, labelled by the
  site's own text.

### `signals`: trust and junk

```json
"signals": {
  "boost": ["trusted"],
  "bury":  ["remake"],
  "preferUploaders": ["1r0n", "LuCaZ", "danke-Empire"],
  "rejectExtensions": [".exe", ".scr", ".lnk"],
  "rejectWords": ["password protected", "CAMRip"]
},
"switches": {
  "trustedOnly": { "default": "0", "on": "2" }
}
```

- **Preference never filters (Hemanth, 2026-12-16).** `boost`, `bury` and
  `preferUploaders` only move rows up or down. A row from an unknown uploader
  is always shown, below the preferred ones. Hiding by uploader happens only
  when the user turns on a switch.
- `preferUploaders` matches the `uploader` field (from the site, or from the
  `credits` parser when the site only puts names in the title, as on Nyaa).
  Case-insensitive.
- `switches` are user-facing toggles the site can apply itself. `trustedOnly`
  on Nyaa fills `{trustedOnly}` in the path (`f=0` by default, `f=2` when on).
  Default is always the unfiltered value: on 2026-12-16 "One Piece volume"
  in English manga gave 7 results unfiltered and 0 with trusted-only.
- `reject*` drop a row before the user sees it: fake programs and plain junk
  words only, case-insensitive, no regex.

### `canary`: self-test

```json
"canary": { "query": "one piece", "world": "tankoban", "minResults": 5,
            "requireFields": ["title", "infoHash", "seeders"] }
```

The engine (and an agent sweep) runs it to tell "site down" from "site
changed its page". A file whose canary fails is shown to the user as
needing an update, not as "no results".

## Engine errors (shared with Downloads)

`rate_limited` (429), `blocked` (403/challenge), `unreachable` (network,
timeout, 5xx), `page_changed` (canary or required fields fail), `no_results`.
Each is reported per site; one failing site never hides the others.

## New dependency this needs

HTML sites need an HTML parser with CSS selectors in C++, which Qt lacks.
Proposed: **lexbor** (Apache-2.0, plain C, builds for Windows, Android and
TV). RSS uses Qt's `QXmlStreamReader`, JSON uses `QJsonDocument`, so RSS/JSON
sites need nothing new.

## Not in v1 (on purpose)

Logins and private trackers, captchas, cookies, paging past page 1, custom
code of any kind. Each comes back only when a site Hemanth wants needs it.


## Category defaults (added 2026-12-16)

`categories.search` may key Colosseum media types (`books`, `audiobooks`,
`comics`, `music`, `videos`) as well as worlds, and may give `any`: the value
sent when a search has no category (ExtraTorrents returns nothing for an empty
category, so its `any` is `ALL`).


## Web pages and the resolve stage (added 2026-12-17)

The engine now reads `html` responses (lexbor, fetched by the build, pinned by
hash: `native/cmake/ColosseumLexbor.cmake`) and runs the `resolve` stage for
the one result picked (`TankorentSiteResolver`). HTML fields take:

- `from`: CSS selector inside the row (empty: the row itself), `attr` to read an attribute;
- `label`: the value is the element after the one whose text is this label
  (`<td>Info Hash:</td><td>…</td>`; case and a trailing colon do not matter);
- `all`: every match, joined with `", "` (several narrators).

`search.request.lowercaseQuery` sends the query in lowercase (AudioBookBay
redirects capitals). A row with no hash is kept when the site has a `resolve`
stage and the row has a `detailsUrl`; such rows are deduped by that link.
Resolve fields may also carry edition facts: `author`, `narrator`, `bitrate`,
`edition`, `language`.


## Telling a book from a guide to it (added 2026-12-25)

A direct site's rows may carry `series` and `publisher` beside `author`, `year`,
`language` and `format`; LibGen names study guides there, not in the title. A
`resolve` stage may give a `description`. A row that has its hash may still have
a `detailsUrl`: nothing fetches it unless asked. When the site's page takes a
number, `detailsUrl` can be that number and `resolve.request.path` the whole
address around it (`https://apibay.org/t.php?id={detailsUrl}`). Older engines ignore fields they don't know.
