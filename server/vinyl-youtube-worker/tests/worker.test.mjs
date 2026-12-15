import { test } from "node:test";
import assert from "node:assert/strict";
import worker from "../src/index.ts";
import { hash, searchResult, detail, cards } from "../src/music.ts";

const url = "https://example.org";
const env = { REQUESTS: { limit: async () => ({ success: true }) } };
const ctx = { waitUntil: (p) => p };
const call = (path, body, custom = env) =>
  worker.fetch(
    new Request(
      url + path,
      body === undefined
        ? {}
        : {
            method: "POST",
            headers: { "content-type": "application/json" },
            body: JSON.stringify(body),
          },
    ),
    custom,
    ctx,
  );
const catalog = "/v1/youtube-music/catalog";
const title = (text) => ({ runs: [{ text }] });
const thumbnail = {
  musicThumbnailRenderer: {
    thumbnail: {
      thumbnails: [
        { width: 10, url: "https://lh3.googleusercontent.com/ok" },
        { width: 20, url: "https://evil.example.com/ignore" },
      ],
    },
  },
};
function song(id, artist = "artist") {
  const watchEndpoint = {
    watchEndpointMusicSupportedConfigs: {
      watchEndpointMusicConfig: { musicVideoType: "MUSIC_VIDEO_TYPE_ATV" },
    },
  };
  const flexColumns = [
    title("test"),
    { runs: [{ text: artist }, { text: " • " }, { text: "4:23" }] },
  ].map((text) => ({ musicResponsiveListItemFlexColumnRenderer: { text } }));
  return {
    musicResponsiveListItemRenderer: {
      flexColumns,
      playlistItemData: { videoId: id },
      thumbnail,
      overlay: {
        musicItemThumbnailOverlayRenderer: {
          content: {
            musicPlayButtonRenderer: {
              playNavigationEndpoint: { watchEndpoint },
            },
          },
        },
      },
    },
  };
}
test("metadata only and independent manifest", async () => {
  const m = await (await call("/manifest.json")).json();
  assert.equal(m.contractVersion, 1);
  assert.equal(m.behaviorHints.configurable, true);
  assert.equal(m.version, (await (await call("/healthz")).json()).revision);
  assert.equal((await call("/v1/youtube-music/resolve", {})).status, 404);
});
test("body, route, source and rate limits before upstream", async () => {
  for (const b of [
    { kind: "__proto__" },
    { kind: "songs", url: "https://example.com" },
    { kind: "albums", pageSize: 51 },
    { kind: "artists", genre: "pop" },
    { kind: "playlists" },
  ])
    assert.equal((await call(catalog, b)).status, 400);
  assert.equal(
    (
      await call("/v1/youtube-music/detail", {
        kind: "albums",
        key: "https://example.com",
      })
    ).status,
    400,
  );
  assert.equal(
    (
      await call("/v1/youtube-music/search", {
        kind: "songs",
        query: "x".repeat(9000),
      })
    ).status,
    413,
  );
  assert.equal(
    (
      await call(
        catalog,
        {},
        { REQUESTS: { limit: async () => ({ success: false }) } },
      )
    ).status,
    429,
  );
});
test("music identity, cover validation and eligibility", async () => {
  const items = await cards(
    {
      musicShelfRenderer: {
        contents: [
          song("GJvGf_ifiKw"),
          song("GJvGf_ifiKw"),
          song("Bcdefghijkl", "Various Artists"),
          song("tiny"),
        ],
      },
    },
    "songs",
  );
  assert.equal(items.length, 1);
  assert.equal(
    items[0].id,
    "youtube-music:songs:" + (await hash("GJvGf_ifiKw")),
  );
  assert.equal(items[0].cover, "https://lh3.googleusercontent.com/ok");
});
test("search preserves master recording and release IDs", async () => {
  const r = await searchResult(
    { musicShelfRenderer: { contents: [song("GJvGf_ifiKw")] } },
    "songs",
    "example",
  );
  assert.equal(r.items[0].trackId, "f0e7230b-33a9-541a-b793-bce383015eb4");
  assert.equal(r.items[0].albumId, "804ae9b2-ba77-5bf4-9d38-b2399c7996a4");
  assert.equal(r.records[0].tracks[0].seconds, 263);
  assert.equal(r.records[0].tracks[0].audioVideoId, "GJvGf_ifiKw");
});
test("album detail keeps unavailable positions", async () => {
  const r = await detail(
    {
      musicResponsiveHeaderRenderer: { title: title("Album"), thumbnail },
      musicShelfRenderer: {
        contents: [song("GJvGf_ifiKw"), song("")],
        continuations: [{}],
      },
    },
    "albums",
    "MPRE1234",
  );
  assert.deepEqual(
    r.tracks.map((t) => t.available),
    [true, false],
  );
  assert.equal(r.complete, false);
});
test("validates cached pages and does not substitute for explicit genres", async (t) => {
  const storage = new Map();
  globalThis.caches = {
    default: {
      match: async (r) => storage.get(r.url)?.clone(),
      put: async (r, v) => storage.set(r.url, v),
    },
  };
  t.after(() => {
    delete globalThis.caches;
  });
  const button = (name) => ({
    musicNavigationButtonRenderer: {
      buttonText: title(name),
      clickCommand: { browseEndpoint: { params: name } },
    },
  });
  t.mock.method(globalThis, "fetch", async (url, init) => {
    assert.equal(new URL(url).host, "music.youtube.com");
    assert.equal(init.redirect, "manual");
    const b = JSON.parse(init.body);
    return Response.json(
      b.params
        ? {
            musicShelfRenderer: {
              contents: [song("abcdefghijk"), song("12345678901")],
            },
          }
        : [button("Pop"), button("Hip-hop"), button("Rock")],
    );
  });
  const body = { kind: "songs", pageSize: 1 };
  const r = await call(catalog, body);
  assert.equal(r.status, 200);
  assert.equal(r.headers.get("x-vinyl-cache"), "MISS");
  const { result } = await r.json();
  assert.equal(result.complete, false);
  const second = await call(catalog, { ...body, cursor: result.nextCursor });
  assert.equal(second.headers.get("x-vinyl-cache"), "HIT");
  assert.equal(
    (await second.json()).result.items[0].sourceIds.id,
    "12345678901",
  );
  assert.equal(
    (
      await call(catalog, {
        ...body,
        cursor: { youtube: { offset: 1, binding: "x" } },
      })
    ).status,
    400,
  );
  assert.equal((await call(catalog, { ...body, genre: "jazz" })).status, 404);
});

test("search removes overlapping records and rejects a mismatched query cursor", async (t) => {
  const urlPath = "/v1/youtube-music/search";
  const body = { kind: "songs", query: "test" };
  let count = 0;
  t.mock.method(globalThis, "fetch", async (url) => {
    count++;
    if (count === 2) assert.match(url, /ctoken=next%3D&continuation=next%3D$/);
    const shelf = {
      contents: [
        song("abcdefghijk"),
        song(count === 1 ? "12345678901" : "12345678902"),
      ],
    };
    if (count === 1)
      shelf.continuations = [
        { nextContinuationData: { continuation: "next%3D" } },
      ];
    return Response.json(
      count === 1
        ? { musicShelfRenderer: shelf }
        : { continuationContents: { musicShelfContinuation: shelf } },
    );
  });
  const first = await (await call(urlPath, body)).json();
  const cursor = first.result.nextCursor;
  assert.equal(
    (await call(urlPath, { ...body, query: "different", cursor })).status,
    400,
  );
  const second = await (await call(urlPath, { ...body, cursor })).json();
  assert.equal(count, 2);
  assert.equal(second.result.items.length, 1);
  assert.equal(second.result.records.length, 1);
  assert.equal(second.result.records[0].tracks[0].videoId, "12345678902");
});
