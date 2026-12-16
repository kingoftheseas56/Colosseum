# Search → Downloads contract (v1, draft for Agent 4's review)

**What it is:** the exact shape Tankorent search hands to Downloads, and what
Downloads may rely on. **What it's for:** Agent 0 (search) and Agent 4
(Downloads, Porla) build in parallel against one agreed seam.

Status: draft, Agent 0, 2026-12-16. Nobody builds against it until Agent 4
has reviewed it in chat.md. Built on today's `TorrentResult`
(`native/torrent/TorrentResult.h`), extended, never broken.

## 1. A search result

| Field | Type | Rule |
|---|---|---|
| `title` | text | As the site wrote it. Never cleaned by search. |
| `siteId` | text | Stable forever (the site file's `id`). Replaces today's `sourceKey`; same values for the five current sources (`piratebay`, `knaben`, `exttorrents`, `torrentscsv`, `blackholebay`). |
| `siteName` | text | Display only; may change. Never used as a key. (Agent 4 requirement 2.) |
| `magnet` | text | **Exactly as the site gave it**, trackers and every `xt` kept, v1 and v2. Empty if the site gave none. |
| `infoHashV1` | 40 hex, lowercase | From the site or parsed from `magnet` (`urn:btih:`, hex or base32). Empty if unknown. |
| `infoHashV2` | 64 hex, lowercase | From `urn:btmh:1220…` in the magnet. Empty if v1-only. |
| `torrentUrl` | URL | A `.torrent` link when the site has one (Nyaa). |
| `downloadUrl` | URL | Direct-download sites only: the file itself, for Downloads' HTTP side. Fetched with the site's host fence. |
| `fileName`, `format` | text | Direct sites only, when given (`epub`, `cbz`, `m4b`). |
| `links` | `torrent` \| `direct` | Which half of Downloads takes this row. |
| `detailsUrl` | URL | The site's page for this result. |
| `needsResolve` | bool | True when no magnet, hash or torrentUrl yet; call `resolve` before downloading. |
| `size` | bytes | 0 = unknown. |
| `seeders`, `leechers` | int | −1 = unknown (today 0 is ambiguous). |
| `published` | date | Invalid = unknown. |
| `world`, `kind` | text | From the site file's category map (`tankoban` / `manga`). May be empty. |
| `siteCategory` | text | The site's own category text, for display. |
| `trusted` | bool | Site-level trust evidence (Nyaa trusted flag). |

**Identity of a result** is `infoHashV1`, else `infoHashV2`, else
`siteId + detailsUrl` (always the case for direct rows). Duplicates across sites merge on the hash; the merged
row keeps every site's name and the magnet with the most trackers.

**Magnet rule (Agent 4 requirement 1).** Downloads uses `magnet` as given
when present. It only builds a magnet from a hash when `magnet` is empty, and
then it includes the v2 `xt` too when `infoHashV2` is set. Biblio's current
"40-char hash required, rebuild the magnet" path changes to this rule.

## 2. Resolve (lazy second stage)

`resolve(result) → result` (async). Fills `magnet` / hashes / `torrentUrl`
for one result whose `needsResolve` is true. Called by Downloads (or the
detail sheet) only when the user picks that result. Same error kinds as
search. Results that never need it return unchanged at no cost.

## 3. Errors

Per site, never global: `rate_limited`, `blocked`, `unreachable`,
`page_changed`, `no_results`. A search returns the rows it got plus one
status per site, so the UI can say "Pirate Bay is rate-limiting, 3 other
sites answered" rather than "could not be reached".

## 4. Transfers already in Downloads (Agent 4 requirement 3)

- A transfer's identity is its info hash, never its site. Changing where
  search results come from does not touch any queued, paused or partial
  transfer.
- Retiring the Cloudflare worker happens only after the on-device engine
  covers every source the worker had; no transfer depends on the worker
  after it was added (the worker only searches, it never moves data).
- `siteId` values carry over, so a transfer's "found on" label stays valid.

## 5. What Downloads never sees

Site files, mirrors, selectors, politeness. Search owns all of it; the seam
is the result row, `resolve`, and the per-site status.

## Direct downloads (added 2026-12-16)

LibGen, GetComics, AudioBookBay and similar move out of the app's native code
(`BookDownloader`, `ComicDownloader`, `AudiobookDownloader`, `ComicDlsParse`)
into Tankorent site files with `"links": "direct"`. Search hands Downloads a
`downloadUrl` (after `resolve` when the site hides it behind mirror pages);
Downloads' HTTP side owns fetching, resume and verification.

## Open for Agent 4

1. Does Porla want `torrentUrl` passed through, or should search always turn
   it into a magnet/hash first?
2. Is −1 for unknown seeders/leechers fine for the Downloads UI?
3. Anything else Phase I already persists that keys on today's `sourceKey`?
4. For direct links: does your HTTP side want the site's headers/referer
   passed with `downloadUrl`, or only the URL?
