// External renderers vary by shelf. Only project recognised music fields into Vinyl.
type Raw = Record<string, any>;
export type Kind = "songs" | "albums" | "artists";
export type Card = {
  id: string;
  kind: Kind;
  title: string;
  artist: string;
  cover: string;
  subtitle: string;
  source: string;
  sourceIds: { id: string };
  year: string;
  catalogueCard: true;
  hints: { artists: string[]; duration: number | null };
};
export async function hash(s: string) {
  const buf = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(s),
  );
  return Array.from(new Uint8Array(buf).slice(0, 12), (n) =>
    n.toString(16).padStart(2, "0"),
  ).join("");
}
function* nodes(obj: Raw, key: string, depth = 0): Generator<Raw> {
  if (!obj || typeof obj !== "object" || depth > 36) return;
  if (obj[key]) {
    yield obj[key];
    return;
  }
  for (const child of Object.values(obj))
    if (child && typeof child === "object") yield* nodes(child, key, depth + 1);
}
const text = (o: Raw) =>
  String(
    o?.runs?.map((r: Raw) => r.text).join("") || o?.simpleText || "",
  ).trim();
const endpoint = (row: Raw) => row.navigationEndpoint?.browseEndpoint;
const page = (row: Raw) =>
  endpoint(row)?.browseEndpointContextSupportedConfigs
    ?.browseEndpointContextMusicConfig?.pageType;
const invalid = new Set(
  "variousartists various multiinterpretes artistesdivers artistesvaries variosartistas artistivari verschiedeneinterpreten diverseartiesten разныеисполнители 群星 合輯藝人 ヴァリアス・アーティスト 여러아티스트 grandtheftautovi grandtheftauto6"
    .split(" ")
    .map((k) => k.normalize("NFKD").replace(/\p{M}/gu, "")),
);
function image(row: Raw) {
  const images = row?.musicThumbnailRenderer?.thumbnail?.thumbnails || [];
  return (
    images
      .filter((t: Raw) =>
        /^https:\/\/(?:[a-z0-9-]+\.)*(?:ytimg\.com|ggpht\.com|googleusercontent\.com)\//i.test(
          t.url,
        ),
      )
      .sort((a: Raw, b: Raw) => b.width - a.width)[0]?.url || ""
  );
}
export function categories(data: Raw) {
  const out: Record<string, string> = {};
  for (const v of nodes(data, "musicNavigationButtonRenderer")) {
    const param = v.clickCommand?.browseEndpoint?.params;
    if (typeof param === "string" && param.length < 1024)
      out[text(v.buttonText).toLowerCase()] = param;
  }
  return out;
}
export async function cards(
  data: Raw,
  kind: Kind,
  search = false,
  artistName = "",
): Promise<Card[]> {
  const rows = new Map<string, Promise<Card>>();
  function add(row: Raw, two: boolean) {
    const col = (i: number) =>
      row.flexColumns?.[i]?.musicResponsiveListItemFlexColumnRenderer?.text;
    const title = text(two ? row.title : col(0));
    const nav = two
      ? row
      : row.navigationEndpoint
        ? row
        : col(0)?.runs?.[0] || {};
    const song = kind === "songs",
      artist = kind === "artists";
    const watch =
      row.overlay?.musicItemThumbnailOverlayRenderer?.content
        ?.musicPlayButtonRenderer?.playNavigationEndpoint?.watchEndpoint;
    const key = song
      ? row.playlistItemData?.videoId || watch?.videoId
      : endpoint(nav)?.browseId;
    if (
      !key ||
      !/^[-\w]{1,160}$/.test(key) ||
      !title ||
      title.length > 600 ||
      rows.has(key) ||
      row.musicItemRendererDisplayPolicy ===
        "MUSIC_ITEM_RENDERER_DISPLAY_POLICY_GREY_OUT"
    )
      return;
    if (song) {
      const type =
        watch?.watchEndpointMusicSupportedConfigs?.watchEndpointMusicConfig
          ?.musicVideoType;
      if (
        key.length !== 11 ||
        ![
          "MUSIC_VIDEO_TYPE_ATV",
          "MUSIC_VIDEO_TYPE_OMV",
          "MUSIC_VIDEO_TYPE_UGC",
        ].includes(type)
      )
        return;
    } else if (
      page(nav) !==
      (artist ? "MUSIC_PAGE_TYPE_ARTIST" : "MUSIC_PAGE_TYPE_ALBUM")
    )
      return;
    const runs: Raw[] = (two ? row.subtitle : col(1))?.runs || [];
    let credits: string[] = artist
      ? [title]
      : runs
          .filter((r) => page(r) === "MUSIC_PAGE_TYPE_ARTIST")
          .map((r) => String(r.text).trim())
          .filter(Boolean);
    if (!credits.length && !artist) {
      const raw = runs
        .map((r) => r.text)
        .join("")
        .split(" • ");
      const name = raw[two || kind === "albums" ? 1 : 0]?.trim();
      if (name && !/^\d{4}$/.test(name)) credits = [name];
    }
    if (!credits.length && artistName && two) credits = [artistName];
    if (
      !credits.length ||
      credits.length > 100 ||
      credits.some((n) =>
        invalid.has(
          n
            .normalize("NFKD")
            .toLowerCase()
            .replace(/[\p{M}\s\-‐‑–—]/gu, ""),
        ),
      )
    )
      return;
    const cover = image(row.thumbnail || row.thumbnailRenderer);
    if (!cover || cover.length > 1500 || /[\s\\]/.test(cover)) return;
    const label = credits.join(", ");
    const time = runs.find((r) =>
      /^\d{1,3}:\d{2}(:\d{2})?$/.test(r.text),
    )?.text;
    const duration =
      song && time
        ? time
            .split(":")
            .reduce((n: number, s: string) => 60 * n + Number(s), 0)
        : null;
    rows.set(
      key,
      hash(key).then((id) => ({
        id: "youtube-music:" + kind + ":" + id,
        source: "youtube-music",
        kind,
        artist: label,
        title,
        cover,
        subtitle: artist ? "" : label,
        year: "",
        catalogueCard: true as const,
        sourceIds: { id: key },
        hints: { artists: credits, duration },
      })),
    );
  }
  if (kind === "artists" || search) {
    for (const row of nodes(data, "musicResponsiveListItemRenderer")) {
      add(row, false);
      if (rows.size >= 100) break;
    }
  } else {
    // Preserve desktop shelf priority, excluding unrelated video and playlist shelves.
    for (const k of [
      "musicCarouselShelfRenderer",
      "musicImmersiveCarouselShelfRenderer",
      "musicShelfRenderer",
      "gridRenderer",
    ]) {
      for (const shelf of nodes(data, k))
        for (const item of shelf.contents || shelf.items || []) {
          const row =
            kind === "albums"
              ? item.musicTwoRowItemRenderer
              : item.musicResponsiveListItemRenderer;
          if (row) add(row, kind === "albums");
          if (rows.size >= 500) return Promise.all(rows.values());
        }
    }
  }
  return Promise.all(rows.values());
}
export function merge(groups: Card[][]) {
  const seen = new Map<string, Card>();
  for (let i = 0; i < Math.max(...groups.map((g) => g.length)); i++)
    for (const g of groups)
      if (g[i] && !seen.has(g[i].id)) seen.set(g[i].id, g[i]);
  return [...seen.values()];
}

// Vinyl uses UUIDv5 for durable library/search identities, and a separate
// source-key hash for the public cards. Preserve both conventions.
export async function identity(kind: string, key: string) {
  const namespace = Uint8Array.from(
    "9b7255c49aec51d68905e55de3fa8209".match(/../g)!,
    (h) => parseInt(h, 16),
  );
  const seed = new TextEncoder().encode("youtube-music:" + kind + ":" + key);
  const input = new Uint8Array(namespace.length + seed.length);
  input.set(namespace);
  input.set(seed, 16);
  const bytes = new Uint8Array(await crypto.subtle.digest("SHA-1", input));
  bytes[6] = (bytes[6] & 15) | 80;
  bytes[8] = (bytes[8] & 63) | 128;
  const id = Array.from(bytes.slice(0, 16), (b) =>
    b.toString(16).padStart(2, "0"),
  ).join("");
  return [
    id.slice(0, 8),
    id.slice(8, 12),
    id.slice(12, 16),
    id.slice(16, 20),
    id.slice(20),
  ].join("-");
}
type SearchKind = Kind | "playlists";
function rowInfo(row: Raw) {
  const cols =
    row.flexColumns?.map(
      (c: Raw) => c.musicResponsiveListItemFlexColumnRenderer?.text,
    ) || [];
  const runs: Raw[] = cols.slice(1).flatMap((c: Raw) => c?.runs || []);
  const artists = runs.filter((r) => page(r) === "MUSIC_PAGE_TYPE_ARTIST");
  const album = runs.find((r) => page(r) === "MUSIC_PAGE_TYPE_ALBUM");
  const artistIds = artists.map((r) => "ytm:artist:" + endpoint(r).browseId);
  const videoType =
    row.overlay?.musicItemThumbnailOverlayRenderer?.content
      ?.musicPlayButtonRenderer?.playNavigationEndpoint?.watchEndpoint
      ?.watchEndpointMusicSupportedConfigs?.watchEndpointMusicConfig
      ?.musicVideoType;
  return {
    runs,
    album,
    artistIds,
    videoType,
    explicit: !!row.badges?.some(
      (b: Raw) =>
        b.musicInlineBadgeRenderer?.icon?.iconType === "MUSIC_EXPLICIT_BADGE",
    ),
  };
}
export async function searchResult(data: Raw, kind: SearchKind, query: string) {
  const shelf =
    Array.from(nodes(data, "musicShelfRenderer")).find((s) =>
      s.contents?.some((r: Raw) => r.musicResponsiveListItemRenderer),
    ) || data.continuationContents?.musicShelfContinuation;
  if (!shelf) return null;
  const byKey = new Map<string, Raw>();
  for (const r of nodes(shelf, "musicResponsiveListItemRenderer")) {
    const key =
      kind === "songs" ? r.playlistItemData?.videoId : endpoint(r)?.browseId;
    if (key && !byKey.has(key)) byKey.set(key, r);
  }
  const records: Raw[] = [],
    items: Raw[] = [];
  if (kind === "playlists") {
    for (const [id, row] of byKey) {
      if (!/^VL[-\w]{1,160}$/.test(id) || items.length >= 100) continue;
      const key = id.slice(2),
        title = text(
          row.flexColumns[0].musicResponsiveListItemFlexColumnRenderer.text,
        );
      const record = {
        id: await identity("playlist", key),
        playlistId: key,
        browseId: "ytm:playlist:" + key,
        origin: "youtube-music",
        type: "Playlist",
        title,
        artists: [],
        artistIds: [],
        cover: image(row.thumbnail),
        providerIds: { "youtube-music": key },
        tracks: [],
      };
      if (!title || !record.cover) continue;
      items.push({
        ...record,
        kind: "catalogue-playlists",
        albumId: record.id,
        subtitle: "YouTube Music",
      });
      records.push(record);
    }
  } else
    for (const c of await cards(shelf, kind, true)) {
      const key = c.sourceIds.id;
      const { runs, artistIds, album, videoType, explicit } = rowInfo(
        byKey.get(key) || {},
      );
      const { title, cover } = c;
      if (kind === "artists") {
        if (!/^UC[-\w]{22}$/.test(key)) continue;
        const id = "ytm:artist:" + key;
        items.push({
          kind,
          id,
          artistId: id,
          title,
          cover,
          artist: title,
          round: true,
        });
        continue;
      }
      const artists = c.hints.artists;
      const song = kind === "songs";
      const id = await identity("release", song ? "track:" + key : key);
      const record: Raw = {
        id,
        browseId: song ? "ytm:track:" + key : key,
        origin: "youtube-music",
        title,
        artists,
        year: song ? "" : runs.find((r) => /^\d{4}$/.test(r.text))?.text || "",
        cover,
        explicit,
        type: song ? "Song" : runs[0]?.text || "Album",
        artistIds: artists.map((_, i) => artistIds[i] || ""),
        providerIds: { "youtube-music": key },
      };
      const subtitle = artists.join(" · ");
      if (song) {
        const trackId = await identity("recording", key);
        record.tracks = [
          {
            id: trackId,
            videoId: key,
            title,
            artists,
            artistIds: record.artistIds,
            seconds: c.hints.duration || 0,
            available: true,
            explicit,
            albumName: album?.text,
            albumBrowseId: album && endpoint(album)?.browseId,
            videoType,
            audioVideoId:
              videoType === "MUSIC_VIDEO_TYPE_ATV" ? key : undefined,
          },
        ];
        items.push({
          id: trackId,
          kind,
          albumId: id,
          trackId,
          trackIndex: 0,
          title,
          cover,
          subtitle,
        });
      } else items.push({ ...record, kind, albumId: id, subtitle });
      records.push(record);
    }
  const continuation =
    shelf.continuations?.[0]?.nextContinuationData?.continuation;
  return {
    version: 1,
    source: "youtube-music",
    kind,
    query,
    items,
    records,
    region: "IN",
    fetchedAt: new Date().toISOString(),
    complete: !continuation,
    nextCursor: continuation ? { token: continuation } : {},
  };
}
export async function detail(
  data: Raw,
  kind: "albums" | "artists" | "playlists",
  key: string,
) {
  const h =
    nodes(data, "musicResponsiveHeaderRenderer").next().value ||
    nodes(data, "musicImmersiveHeaderRenderer").next().value ||
    nodes(data, "musicVisualHeaderRenderer").next().value;
  if (!h || !text(h.title)) return null;
  const head = {
    kind,
    key,
    title: text(h.title),
    cover: image(h.thumbnail),
    credits: text(h.straplineTextOne),
  };
  if (kind === "artists")
    return {
      ...head,
      songs: await cards(data, "songs", true),
      albums: await cards(data, "albums", false, head.title),
    };
  const shelf =
    nodes(
      data,
      kind === "albums" ? "musicShelfRenderer" : "musicPlaylistShelfRenderer",
    ).next().value || data.continuationContents?.musicPlaylistShelfContinuation;
  if (!shelf) return null;
  const tracks = [];
  for (const item of (shelf.contents || []).slice(0, 500)) {
    const row = item.musicResponsiveListItemRenderer;
    if (!row) continue;
    const videoId = row.playlistItemData?.videoId;
    const title = text(
      row.flexColumns?.[0]?.musicResponsiveListItemFlexColumnRenderer?.text,
    );
    const artist =
      text(
        row.flexColumns?.[1]?.musicResponsiveListItemFlexColumnRenderer?.text,
      ) || head.credits;
    const { videoType, explicit } = rowInfo(row);
    const available =
      /^[-\w]{11}$/.test(videoId || "") &&
      [
        "MUSIC_VIDEO_TYPE_ATV",
        "MUSIC_VIDEO_TYPE_OMV",
        "MUSIC_VIDEO_TYPE_UGC",
      ].includes(videoType) &&
      row.musicItemRendererDisplayPolicy !==
        "MUSIC_ITEM_RENDERER_DISPLAY_POLICY_GREY_OUT";
    tracks.push({
      title,
      artist,
      cover: image(row.thumbnail) || head.cover,
      duration: text(
        row.fixedColumns?.[0]?.musicResponsiveListItemFixedColumnRenderer?.text,
      ),
      explicit,
      available,
      videoId: available ? videoId : undefined,
    });
  }
  return {
    ...head,
    tracks,
    complete: !shelf.continuations?.length && shelf.contents?.length <= 500,
  };
}
