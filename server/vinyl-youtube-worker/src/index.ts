import {
  cards,
  categories,
  hash,
  merge,
  detail,
  searchResult,
  type Kind,
  type Card,
} from "./music.ts";
const version = "0.2.2";
const sourceId = "youtube-music";
const base = "/v1/" + sourceId;
const filters = {
  playlists: "Eg-KAQwIABAAGAAgACgBMABqChAEEAMQCRAFEAo%3D",
  songs: "EgWKAQIIAWoMEA4QChADEAQQCRAF",
  albums: "EgWKAQIYAWoMEA4QChADEAQQCRAF",
  artists: "EgWKAQIgAWoMEA4QChADEAQQCRAF",
};
const genres =
  "all pop rock hip-hop rnb indie electronic dance metal jazz classical soul folk punk alternative k-pop j-pop latin reggae blues country soundtrack lo-fi ambient tamil telugu malayalam kannada hindi punjabi bengali marathi".split(
    " ",
  );
const aliases: Record<string, string> = {
  rnb: "r&b & soul",
  soul: "r&b & soul",
  indie: "indie & alternative",
  alternative: "indie & alternative",
  folk: "folk & acoustic",
  dance: "dance & electronic",
  electronic: "dance & electronic",
  country: "country & americana",
  reggae: "reggae & caribbean",
};
const rotation = [
  "hip-hop",
  "rock",
  "telugu",
  "tamil",
  "k-pop",
  "hindi",
  "latin",
];
const manifest = {
  id: "colosseum.well.vinyl.youtube",
  name: "Vinyl · YouTube Music",
  version,
  contractVersion: 1,
  resources: ["catalog", "search", "detail"],
  types: Object.keys(filters),
  catalogs: [
    {
      id: "popular",
      name: "Popular",
      genres,
      types: ["songs", "albums", "artists"],
    },
  ],
  idPrefixes: ["youtube-music:"],
  behaviorHints: { configurable: true },
  sources: [{ id: sourceId, name: "YouTube Music", market: "IN" }],
};
class Failure extends Error {
  status: number;
  constructor(status: number, message: string) {
    super(message);
    this.status = status;
  }
}
function requireInput(ok: unknown): asserts ok {
  if (!ok) throw new Failure(400, "invalid_request");
}
async function read(r: Request | Response, max: number) {
  const reader = r.body?.getReader();
  if (!reader) throw new Error();
  let n = 0,
    s = "";
  const decoder = new TextDecoder();
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    n += value.length;
    if (n > max) {
      await reader.cancel();
      throw new Failure(r instanceof Request ? 413 : 502, "body_limit");
    }
    s += decoder.decode(value, { stream: true });
  }
  return JSON.parse(s + decoder.decode());
}
async function upstream(
  body: object,
  signal: AbortSignal,
  op = "browse",
  token = "",
) {
  const clientVersion =
    "1." + new Date().toISOString().slice(0, 10).replaceAll("-", "") + ".01.00";
  const r = await fetch(
    "https://music.youtube.com/youtubei/v1/" +
      op +
      "?prettyPrint=false" +
      (token ? "&ctoken=" + token + "&continuation=" + token : ""),
    {
      method: "POST",
      redirect: "manual",
      signal,
      headers: {
        "content-type": "application/json",
        "accept-language": "en",
        "user-agent": "Colosseum-Vinyl/1.0 (open-source music app)",
      },
      body: JSON.stringify({
        context: {
          user: {},
          client: {
            clientName: "WEB_REMIX",
            clientVersion,
            hl: "en",
            gl: "IN",
          },
        },
        ...body,
      }),
    },
  );
  if (!r.ok) {
    await r.body?.cancel();
    throw new Failure(502, "upstream_" + r.status);
  }
  if (!r.headers.get("content-type")?.includes("json"))
    throw new Failure(502, "upstream_format");
  return read(r, 6 * 1024 * 1024);
}
type Group = {
  songs?: Card[];
  albums?: Card[];
  artists?: Card[];
  stamp: number;
};
type Env = { REQUESTS: RateLimit };
export default {
  async fetch(req: Request, env: Env, ctx: ExecutionContext) {
    const url = new URL(req.url);
    const start = performance.now();
    const headers = new Headers({
      "cache-control": "no-store",
      "x-vinyl-revision": version,
      "x-content-type-options": "nosniff",
      "access-control-allow-origin": "*",
      "access-control-allow-headers": "content-type",
      "access-control-allow-methods": "GET,POST,OPTIONS",
      "access-control-expose-headers":
        "X-Vinyl-Cache,Server-Timing,X-Vinyl-Revision",
    });
    const json = (o: unknown, status = 200) => {
      headers.set(
        "server-timing",
        "worker;dur=" + Math.round(performance.now() - start),
      );
      return Response.json(o, { status, headers });
    };
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 9000);
    try {
      const path = url.pathname;
      if (req.method === "OPTIONS")
        return new Response(null, { status: 204, headers });
      if (req.method === "GET" && path === "/healthz")
        return json({ ok: true, contractVersion: 1, revision: version });
      if (req.method === "GET" && path === "/manifest.json")
        return json(manifest);
      if (
        ![base + "/catalog", base + "/search", base + "/detail"].includes(path)
      )
        throw new Failure(404, "unknown_route");
      if (req.method !== "POST") throw new Failure(405, "method");
      if (
        !/^application\/json\s*(;|$)/i.test(
          req.headers.get("content-type") || "",
        )
      )
        throw new Failure(415, "json_required");
      if (
        !(
          await env.REQUESTS.limit({
            key: req.headers.get("cf-connecting-ip") || "local",
          })
        ).success
      )
        throw new Failure(429, "rate_limit");
      let b;
      try {
        b = await read(req, 8192);
      } catch (e) {
        throw e instanceof Failure ? e : new Failure(400, "json");
      }
      requireInput(
        b &&
          typeof b === "object" &&
          typeof b.kind === "string" &&
          Object.hasOwn(filters, b.kind),
      );
      const kind = b.kind as Kind | "playlists";
      const success = (result: object) =>
        json({ ok: true, contractVersion: 1, sourceId, result });
      const signal = controller.signal;
      if (path === base + "/detail") {
        requireInput(
          kind !== "songs" &&
            typeof b.key === "string" &&
            Object.keys(b).every((k) => ["key", "kind"].includes(k)),
        );
        const re = {
          artists: /^UC[-\w]{22}$/,
          albums: /^MPRE[-\w]{4,150}$/,
          playlists: /^(?:PL|OLAK|RD|UU)[-\w]{4,148}$/,
        };
        requireInput(re[kind].test(b.key));
        const data = await upstream(
          { browseId: kind === "playlists" ? "VL" + b.key : b.key },
          signal,
        );
        const result = await detail(data, kind, b.key);
        if (!result) throw new Failure(502, "detail_unavailable");
        headers.set("x-vinyl-cache", "BYPASS");
        return success(result);
      }
      if (path === base + "/search") {
        requireInput(
          typeof b.query === "string" &&
            b.query.trim() &&
            b.query.length <= 300 &&
            Object.keys(b).every((k) =>
              ["query", "kind", "cursor"].includes(k),
            ),
        );
        const query = b.query.trim();
        // YouTube continuations can overlap the previous page. Carry bounded
        // identities in the cursor, never shared per-user search state.
        const token = b.cursor?.token ?? "";
        const previous = b.cursor?.previous ?? [];
        requireInput(
          Array.isArray(previous) &&
            previous.length <= 40 &&
            previous.every((id) => typeof id === "string" && id.length <= 40),
        );
        requireInput(
          !b.cursor ||
            Object.keys(b.cursor).length === 0 ||
            (typeof token === "string" &&
              /^[A-Za-z0-9_+%./=,-]{1,4096}$/.test(token) &&
              b.cursor.binding ===
                (await hash(JSON.stringify([kind, query, token, previous])))),
        );
        const raw = await upstream(
          { query, params: filters[kind] },
          signal,
          "search",
          token,
        );
        const result = await searchResult(raw, kind, query);
        if (!result) {
          if (
            raw.contents &&
            JSON.stringify(raw.contents).includes("messageRenderer")
          )
            return success({
              kind,
              query,
              source: sourceId,
              items: [],
              records: [],
              complete: true,
              nextCursor: {},
            });
          throw new Failure(502, "search_unavailable");
        }
        headers.set("x-vinyl-cache", "BYPASS");
        const next = result.nextCursor.token;
        const seen = new Set(previous);
        result.items = result.items.filter((item) => !seen.has(item.id));
        const keep = new Set(result.items.map((i) => i.albumId));
        result.records = result.records.filter((record) => keep.has(record.id));
        const recent = [...previous, ...result.items.map((i) => i.id)].slice(
          -40,
        );
        return success({
          ...result,
          nextCursor: next
            ? {
                token: next,
                previous: recent,
                binding: await hash(
                  JSON.stringify([kind, query, next, recent]),
                ),
              }
            : {},
        });
      }
      requireInput(kind !== "playlists");
      const { genre = "all", pageSize = 50, cursor = {} } = b;
      requireInput(
        Object.keys(b).every((k) =>
          ["kind", "genre", "cursor", "pageSize"].includes(k),
        ) &&
          genres.includes(genre) &&
          (kind !== "artists" || genre === "all") &&
          Number.isInteger(pageSize) &&
          pageSize >= 1 &&
          pageSize <= 50 &&
          cursor &&
          typeof cursor === "object" &&
          !Array.isArray(cursor),
      );
      if (Object.keys(cursor).length)
        requireInput(
          Object.keys(cursor).length === 1 &&
            cursor.youtube &&
            typeof cursor.youtube.binding === "string" &&
            Number.isInteger(cursor.youtube.offset),
        );
      const cache = caches.default;
      const cacheKey = (key: string) =>
        new Request(url.origin + "/_internal/" + version + "/IN/" + key);
      let categoryPromise: Promise<Record<string, string>> | undefined;
      async function cached<T>(
        key: string,
        ttl: number,
        fn: () => Promise<T>,
      ): Promise<[T, boolean]> {
        const request = cacheKey(key);
        const hit = await cache.match(request);
        if (hit) return [await hit.json<T>(), true];
        const v = await fn();
        ctx.waitUntil(
          cache
            .put(
              request,
              Response.json(v, {
                headers: { "cache-control": "public,max-age=" + ttl },
              }),
            )
            .catch(() => {}),
        );
        return [v, false];
      }
      const labels =
        kind === "artists"
          ? ["global"]
          : genre !== "all"
            ? [genre]
            : [
                "pop",
                rotation[
                  (Math.floor((Date.now() + 330 * 60000) / 86400000) + 719163) %
                    7
                ],
              ];
      const loadShelf = (label: string) =>
        cached<Group>("shelf/" + label, 3600, async () => {
          let g: Group = { stamp: Date.now() };
          if (kind === "artists") {
            g.artists = await cards(
              await upstream(
                {
                  browseId: "FEmusic_charts",
                  formData: { selectedValues: ["ZZ"] },
                },
                signal,
              ),
              "artists",
            );
          } else {
            categoryPromise ??= cached("categories", 21600, async () => {
              const c = categories(
                await upstream(
                  { browseId: "FEmusic_moods_and_genres" },
                  signal,
                ),
              );
              if (!c.pop) throw new Failure(502, "categories_unavailable");
              return c;
            }).then(([v]) => v);
            const param = (await categoryPromise)[aliases[label] || label];
            if (!param) throw new Failure(404, "no_category");
            const data = await upstream(
              { browseId: "FEmusic_moods_and_genres_category", params: param },
              signal,
            );
            [g.songs, g.albums] = await Promise.all([
              cards(data, "songs"),
              cards(data, "albums"),
            ]);
          }
          if (!g[kind]?.length) throw new Failure(502, "no_shelf");
          return g;
        });
      const results = await Promise.allSettled(labels.map(loadShelf));
      let replacement = false;
      // Preserve a second music shelf on markets without today's rotating category.
      // Explicit genre requests never substitute a different genre.
      if (
        labels.length === 2 &&
        results[1].status === "rejected" &&
        results[1].reason instanceof Failure &&
        results[1].reason.status === 404
      ) {
        const backup = labels[1] === "hip-hop" ? "rock" : "hip-hop";
        results[1] = (await Promise.allSettled([loadShelf(backup)]))[0];
        replacement = results[1].status === "fulfilled";
      }
      const valid = results.flatMap((r) =>
        r.status === "fulfilled" && r.value[0][kind]?.length ? [r.value] : [],
      );
      if (!valid.length)
        throw results[0].status === "rejected"
          ? results[0].reason
          : new Failure(502, "no_shelf");
      const items = merge(valid.map(([g]) => g[kind]!));
      const binding = await hash(
        JSON.stringify([
          "vinyl",
          kind,
          "popular",
          pageSize,
          items.map((i) => i.id),
        ]),
      );
      const offset = cursor.youtube?.offset ?? 0;
      if (cursor.youtube)
        requireInput(
          cursor.youtube.binding === binding &&
            offset > 0 &&
            offset < items.length &&
            offset % pageSize === 0,
        );
      const end = offset + pageSize;
      const complete = end >= items.length;
      headers.set(
        "x-vinyl-cache",
        valid.every(([, hit]) => hit)
          ? "HIT"
          : valid.some(([, hit]) => hit)
            ? "PARTIAL"
            : "MISS",
      );
      return success({
        version: 1,
        source: "vinyl",
        items: items.slice(offset, end),
        complete,
        nextCursor: complete ? {} : { youtube: { binding, offset: end } },
        fetchedAt: new Date(
          Math.min(...valid.map(([g]) => g.stamp)),
        ).toISOString(),
        stale: false,
        attribution: "YouTube Music",
        warning:
          valid.length < labels.length
            ? "Partial selection"
            : replacement
              ? "Alternate rotating category"
              : "",
        kind,
        list: "popular",
        genre,
      });
    } catch (e) {
      const err =
        e instanceof Failure
          ? e
          : new Failure(
              controller.signal.aborted ? 504 : 502,
              controller.signal.aborted
                ? "timeout"
                : e instanceof TypeError
                  ? "transport"
                  : e instanceof SyntaxError
                    ? "invalid_upstream_json"
                    : "unavailable",
            );
      return json(
        { ok: false, contractVersion: 1, sourceId, error: err.message },
        err.status,
      );
    } finally {
      clearTimeout(timer);
    }
  },
};
