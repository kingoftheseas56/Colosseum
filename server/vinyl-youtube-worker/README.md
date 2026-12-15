# Vinyl YouTube Music catalogue Worker

An independently versioned metadata add-on, separate from the provider selected in the app. The Worker has no playback, account, download, or arbitrary URL endpoint. It uses YouTube Music's unofficial web interface, which can vary by edge location or change without notice.

## Run and verify

Use Node 24 and npm. Run `npm ci`, `npm run check`, `npm test` and `npm run build` for a Wrangler dry run. Deployment uses the dedicated script and rate limit binding in wrangler.jsonc. Bump the revision in src/index.ts and package.json together before publishing a new version. Check the account, run `npx wrangler deploy`, and confirm `X-Vinyl-Revision` on live responses before comparing versions.

## Contract v1

GET `/healthz` or `/manifest.json`. POST JSON to these routes. A successful response has `ok`, `contractVersion`, `sourceId` and `result`. For the next page pass the returned nonempty `nextCursor` as `cursor` with the original request. Restart pagination if the selection has changed.

| Route under /v1/youtube-music | Example body | Response |
| --- | --- | --- |
| /catalog | `{"kind":"songs","genre":"all","pageSize":50}` | Popular songs or albums, or global artists. Categories depend on the upstream market. |
| /search | `{"kind":"songs","query":"Last Christmas"}` | Songs, albums, artists or playlists, with Vinyl identities and records. |
| /detail | `{"kind":"artists","key":"UCpVKXA1YEpLtD_keJogkCwg"}` | Artist overview or the first album or playlist track listing. Check `complete` before treating a track listing as exhaustive. |

Catalogue keys are in `sourceIds.id`. Use the album browse ID, bare playlist ID or artist channel ID for detail. The client still owns enablement, personal recommendations, durable state and playback. No switch is performed by publishing this Worker.

The Worker requests English metadata with India as the preferred market. It shares public song and album shelves for an hour at each edge and the category directory for six hours. Search and detail bypass caching. The general feed combines Pop and a rotating category. If the rotating category is missing, it tries Hip-hop or Rock and marks the substitution in `warning`. A single surviving shelf is also marked. Explicit genre requests never substitute a different genre. Covers remain external HTTPS URLs.

Compare the sum of three sequential catalogue requests (songs, albums, artists) with the master helper's `browseCatalogue` operation using `catalogueSource=vinyl`, `preferYoutube=true`, `list=popular`, `genre=all`, and `pageSize=50`. Compare search separately with `cataloguePage`. Record edge hits, response revision, results and ID overlap. Separate cold clients from repeat clients and cold edges from warm edges. These timings exclude UI rendering and cover downloads.
