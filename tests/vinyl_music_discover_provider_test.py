"""Offline coverage for the public Vinyl Discover metadata and tap operations."""
import copy
import importlib.util
import json
import os
import pathlib
import tempfile
import threading
import unittest
from unittest.mock import Mock, patch

ROOT = pathlib.Path(__file__).resolve().parents[1]
FIXTURES = ROOT / "tests" / "vinyl-catalogue" / "fixtures"
spec = importlib.util.spec_from_file_location("music_discover_provider", ROOT / "scripts/vinyl/provider.py")
p = importlib.util.module_from_spec(spec)
spec.loader.exec_module(p)
VIDEO = "KCMCPsUpD3w"
CHANNEL = "UCbRSywya_rl8YS15Lo9ttsA"


def fixture(name):
    return json.loads((FIXTURES / (name + ".json")).read_text(encoding="utf-8"))


def response(data, cache_control=""):
    return data, cache_control, "0", None, None


def browse(source, kind, key, **options):
    return p.handle(dict(operation="browseCatalogue", catalogueSource=source,
                         value=kind, list=key, **options))


def hit(**overrides):
    return dict({"title": "Song", "artists": [{"name": "Artist, Jr.", "id": CHANNEL}],
                 "videoId": VIDEO, "videoType": "MUSIC_VIDEO_TYPE_ATV",
                 "duration_seconds": 190}, **overrides)


class PublicCatalogueTest(unittest.TestCase):
    def setUp(self):
        cache = self.enterContext(tempfile.TemporaryDirectory())
        self.enterContext(patch.dict(os.environ, {"COLOSSEUM_VINYL_DISCOVER_CACHE_DIR": cache}))
        self.enterContext(patch.object(p, "_lastfm_key", return_value=""))
        self.first = "ee65192d-31f3-437a-b170-9158d2172dbc"
        self.second = "19e4f6cc-ca0c-4897-8dfc-a36914b7f998"

    def test_genre_pages_share_one_response_and_resolve_exact_ids(self):
        yt = Mock()
        yt.get_mood_categories.return_value = {"Genres": [{"title": "Hip-hop", "params": "hip"}]}
        art = [{"url": "https://lh3.googleusercontent.com/art", "width": 500}]
        def shelf(client, params, kind, token, *, raw):
            self.assertEqual(params, "hip")
            if kind == "songs":
                return [hit(thumbnails=art), hit(thumbnails=art, videoId="abcdefghijk")], []
            return [hit(thumbnails=art, browseId="MPREfixture")], []
        request = dict(operation="browseCatalogue", catalogueSource="vinyl", list="popular",
                       genre="hip-hop", preferYoutube=True, pageSize=1, value="songs")
        with patch.object(p, "browse_category_rows", side_effect=shelf):
            page = p.handle(request, yt)
            second = p.handle(dict(request, cursor=page["nextCursor"]), yt)
            album = p.handle(dict(request, value="albums"), yt)
        yt._send_request.assert_called_once()
        self.assertNotEqual(page["items"][0]["id"], second["items"][0]["id"])
        for result in (page, second, album):
            card = result["items"][0]
            self.assertEqual(card["cover"], art[0]["url"])
            self.assertTrue(p.resolve_catalogue_item(dict(value=card["id"], item=card), yt)["matched"])
        yt.search.assert_not_called()

    def test_decade_selects_matching_playlist_only(self):
        yt = Mock()
        yt.get_mood_categories.return_value = {"Genres": [{"title": "Decades", "params": "years"}]}
        yt._send_request.return_value = {"rows": [{"musicTwoRowItemRenderer": {
            "title": {"runs": [{"text": "The Hits: '" + decade}]},
            "navigationEndpoint": {"browseEndpoint": {"browseId": "VLPL" + decade}}}}
            for decade in ("00s", "90s")]}
        yt.get_playlist.return_value = {"tracks": [hit(thumbnails=[{"url": "https://lh3.googleusercontent.com/art"}])]}
        page = p.handle(dict(operation="browseCatalogue", catalogueSource="lastfm", list="90s",
                             preferYoutube=True, value="songs"), yt)
        self.assertEqual(page["source"], "youtube-music")
        yt.get_playlist.assert_called_once_with("PL90s", limit=100)

    def test_genre_membership_preserves_chart_rank_without_lastfm(self):
        song = p._chart_card("kworb", "songs", "Song", ["Artist"], 8)
        other = p._chart_card("kworb", "songs", "Other", ["Artist"], 1)
        image = "https://lh3.googleusercontent.com/song"
        with patch.object(p, "_youtube_selection", return_value=([dict(song, cover=image)], 1, False)), (
                patch.object(p, "fetch_chart_week", return_value={"items": [other, song]})):
            page = browse("vinyl", "songs", "chartWeek", genre="hip-hop", preferYoutube=True)
        self.assertEqual([(v["id"], v["rank"], v["cover"]) for v in page["items"]], [(song["id"], 8, image)])

    def test_popular_pages_without_a_key(self):
        tracks = [{"recording_mbid": key, "track_name": name, "artist_name": "Artist",
                   "caa_release_mbid": key, "caa_id": 123} for key, name in
                  [(self.first, "First"), (self.second, "Second")]]
        with patch.object(p, "_discover_http", return_value=response({"payload": {"recordings": tracks}})) as http:
            first = browse("vinyl", "songs", "popular", pageSize=1)
            second = browse("vinyl", "songs", "popular", pageSize=1, cursor=first["nextCursor"])
            with self.assertRaises(p.InvalidArgumentError):
                browse("vinyl", "songs", "popular", pageSize=2, cursor=first["nextCursor"])
        self.assertEqual(first["source"], "vinyl")
        self.assertEqual(first["items"][0]["source"], "listenbrainz")
        self.assertTrue(first["items"][0]["cover"].startswith("https://coverartarchive.org/"))
        self.assertEqual(second["items"][0]["title"], "Second")
        self.assertTrue(second["complete"])
        http.assert_called_once_with("listenbrainz", "stats/sitewide/recordings", {"range": "all_time", "count": 500})

    def test_mood_join_uses_recording_metadata_and_keeps_rank_order(self):
        lookup = {self.second: {"recording": {"name": "Second"}, "artist": {"name": "Artist"}},
                  self.first: {"recording": {"name": "First", "length": 180000}, "artist": {"name": "Singer"},
                               "release": {"name": "Album", "caa_id": 123, "caa_release_mbid": self.second}}}
        rows = [{"recording_mbid": key} for key in (self.first, self.first, self.second)]
        with patch.object(p, "_discover_http", side_effect=[response(rows), response(lookup)]) as http:
            shelf = browse("lastfm", "songs", "chill")
        self.assertEqual((shelf["source"], shelf["list"]), ("listenbrainz", "chill"))
        self.assertEqual([item["title"] for item in shelf["items"]], ["First", "Second"])
        self.assertEqual(shelf["items"][0]["hints"]["duration"], 180)
        self.assertEqual(http.call_args.args[2]["recording_mbids"], [self.first, self.second])

    def test_decades_preserve_real_chart_source_and_year(self):
        raw = ('{| class="wikitable"\n! Single !! Artist(s)\n|-\n'
               '! colspan="2"| [[1970 in music|1970]]\n|-\n| [[Song]] || [[Artist]]\n|}\n')
        title = "List of Billboard Hot 100 number-one singles of the 1970s"
        listed = response({"query": {"allpages": [{"pageid": 111, "ns": 0, "title": title}]}})
        parsed = response({"parse": {"pageid": 111, "title": title, "wikitext": raw}})
        with patch.object(p, "_discover_http", side_effect=[listed, parsed]):
            shelf = browse("lastfm", "songs", "70s")
        self.assertEqual((shelf["source"], shelf["list"]), ("wikipedia", "70s"))
        self.assertEqual(shelf["items"][0]["year"], "1970")


class MusicDiscoverTest(unittest.TestCase):
    def setUp(self):
        self.cache = tempfile.TemporaryDirectory()
        self.addCleanup(self.cache.cleanup)
        env = patch.dict(os.environ, {"COLOSSEUM_VINYL_DISCOVER_CACHE_DIR": self.cache.name})
        env.start()
        self.addCleanup(env.stop)
        youtube = patch.object(p, "_ytmusic_client", side_effect=AssertionError("Unexpected YouTube client"))
        self.youtube = youtube.start()
        self.addCleanup(youtube.stop)
        transport = patch.object(p, "_discover_http")
        self.http = transport.start()
        self.addCleanup(transport.stop)
        self.jio = fixture("jiosaavn-sample")

    def tearDown(self):
        self.youtube.assert_not_called()

    def use_jio(self):
        first = self.jio["charts"][0]["perma_url"].split("/")[-1]
        row = copy.deepcopy(self.jio["playlist"][0])
        row.update(id="otherlang", language="hindi")
        later = copy.deepcopy(self.jio["playlist"][0])
        later["id"] = "editorialSong"
        self.jio["playlist"].append(row)

        def dispatch(source, method, params, language):
            self.assertEqual((source, language), ("jiosaavn", "tamil"))
            if method == "content.getCharts":
                data = self.jio["charts"]
            elif method == "content.getFeaturedPlaylists":
                data = {"data": self.jio["editorial"]}
            elif method == "content.getAlbums":
                data = {"data": self.jio["new"]}
            elif method == "webapi.get":
                data = {"list": self.jio["playlist"] if params["token"] == first
                        else [self.jio["playlist"][0], later]}
            else:
                raise AssertionError(method)
            return response(data, "max-age=0, no-cache, no-store")

        self.http.side_effect = dispatch

    def test_lastfm_catalogue_and_art_are_independent_of_youtube(self):
        image = fixture("lastfm-album")["albums"]["album"][0]["image"]
        mapping = {
            "tag.gettoptracks": fixture("lastfm-track"),
            "chart.gettopartists": fixture("lastfm-artist"),
            "tag.gettopalbums": fixture("lastfm-album"),
            "track.getInfo": {"track": {"album": {"image": image}}},
            "artist.getTopAlbums": {"topalbums": {"album": [{"image": image}]}},
        }
        self.http.side_effect = lambda source, method, params: response(mapping[method])
        song = browse("lastfm", "songs", "pop")["items"][0]
        artist = browse("lastfm", "artists", "chart")["items"][0]
        album = browse("lastfm", "albums", "pop")["items"][0]
        self.assertEqual(song["cover"], "")
        self.assertEqual(artist["cover"], "")
        self.assertTrue(album["cover"].startswith("https://lastfm-img.freetls.fastly.net/"))
        art = p.handle(dict(operation="resolveCatalogueArt", value="lastfm", items=[song, artist, album]))
        self.assertEqual(set(art["covers"]), {song["id"], artist["id"]})
        with self.assertRaises(p.InvalidArgumentError):
            browse("lastfm", "albums", "chart")

    @patch.object(p, "_lastfm_key", return_value="a" * 32)
    def test_popular_artists_exclude_compilation_credits_but_continue_paging(self, _key):
        self.http.return_value = response({"artists": {"artist": [
            {"name": "Multi-interprètes"}, {"name": "Grand Theft Auto VI"}]}})
        page = browse("vinyl", "artists", "popular", pageSize=2)
        self.assertEqual(page["items"], [])
        self.assertEqual(page["nextCursor"]["page"], 2)

    def test_weekly_charts_filter_junk_in_already_cached_kworb_rows(self):
        for kind, path in (("albums", "/aww/"), ("songs", "/spotify/country/global_weekly.html"),
                           ("artists", "/itunes/")):
            with self.subTest(kind=kind):
                rows = [p._chart_card("kworb", kind, "Grand Theft Auto VI", ["Various Artists"], 1),
                        p._chart_card("kworb", kind, "Real music", ["Artist Ensemble"], 2)]
                p._discover_write(["chart-week", "kworb", path],
                                  dict(time=p.time.time(), ttl=p._CHART_TTL, staleAllowed=True, value=rows))
                result = p.fetch_chart_week(dict(value=kind))
                self.assertEqual([(row["title"], row["rank"]) for row in result["items"]], [("Real music", 2)])
        self.http.assert_not_called()

    def test_youtube_new_skips_compilations_before_loading_tracks_or_minting_artist_cards(self):
        youtube = Mock()
        youtube.get_explore.return_value = {"new_releases": [
            {"title": "Grand Theft Auto VI", "browseId": "MPRE_junk",
             "artists": [{"name": "Multi-interprètes", "id": CHANNEL}]},
            {"title": "Real release", "browseId": "MPRE_real",
             "artists": [{"name": "Actual Artist", "id": CHANNEL}]},
        ]}
        youtube.get_album.return_value = {"tracks": [{"title": "Real song", "videoId": VIDEO}]}
        for kind, title in (("artists", "Actual Artist"), ("albums", "Real release"), ("songs", "Real song")):
            result = p.handle(dict(operation="browseCatalogue", catalogueSource="vinyl", value=kind, list="new"),
                              client=youtube)
            self.assertEqual([row["title"] for row in result["items"]], [title])
        youtube.get_album.assert_called_once_with("MPRE_real")

    def test_lastfm_fresh_and_original_stale_copy(self):
        feed = fixture("lastfm-track")
        feed["unneeded"] = "upstream-only field"
        self.http.return_value = response(feed)
        first = browse("lastfm", "songs", "pop", pageSize=2)
        self.assertEqual(first["nextCursor"]["page"], 2)
        self.assertEqual(browse("lastfm", "songs", "pop", pageSize=2), first)
        self.http.assert_called_once()
        snapshot, = pathlib.Path(self.cache.name).glob("*.json")
        saved = json.loads(snapshot.read_text())
        self.assertEqual(saved["value"], {"count": 2, "items": first["items"]})
        self.http.side_effect = p.ProviderTimeoutError()
        stale = browse("lastfm", "songs", "pop", pageSize=2, refresh=True)
        self.assertTrue(stale["stale"])
        self.assertEqual(stale["items"], first["items"])
        self.assertEqual(stale["fetchedAt"], first["fetchedAt"])
        with self.assertRaises(p.InvalidArgumentError):
            browse("lastfm", "songs", "rock", pageSize=2, cursor=first["nextCursor"])

    def test_unexpected_list_and_art_errors_name_catalogue_and_hide_details(self):
        operations = [
            ("fetch_music_catalogue", {"operation": "browseCatalogue", "catalogueSource": source})
            for source in ("lastfm", "jiosaavn")
        ]
        operations.append(("resolve_catalogue_art", {"operation": "resolveCatalogueArt"}))
        for function, request in operations:
            with self.subTest(request=request), patch.object(
                p, function, side_effect=ValueError("internal URL and details")
            ):
                result = p._answer(json.dumps(request).encode())
                self.assertEqual(result["errorCode"], "unavailable")
                self.assertIn("Music catalogue metadata", result["error"])
                self.assertNotIn("YouTube", result["error"])
                self.assertNotIn("internal", result["error"])

    def test_lastfm_no_store_and_bad_shape(self):
        self.http.return_value = response(fixture("lastfm-track"), "no-store")
        browse("lastfm", "songs", "pop")
        self.assertEqual(list(pathlib.Path(self.cache.name).iterdir()), [])
        self.http.return_value = response({"tracks": {"track": "changed"}})
        with self.assertRaises(p.ProviderUnavailableError):
            browse("lastfm", "songs", "pop")

    def test_jio_lists_paging_dedupe_and_language(self):
        self.use_jio()
        seen = {}
        cursor = {}
        for _ in range(5):
            page = browse("jiosaavn", "songs", "tamil:default", pageSize=2, cursor=cursor)
            for card in page["items"]:
                key = card["sourceIds"]["id"]
                self.assertNotIn(key, seen)
                seen[key] = card
            cursor = page["nextCursor"]
            if page["complete"]:
                break
        self.assertTrue(page["complete"])
        self.assertEqual(set(seen), {"jlBMldVu", "bWAryKJA", "ofkIhrUs", "editorialSong"})
        first = seen["jlBMldVu"]
        self.assertIn('From "OM Chapter', first["title"])
        self.assertIn("500x500", first["cover"])
        self.assertEqual(first["hints"]["artists"], ["Sai Abhyankkar", "Tippu", "Arun Srinivasan"])
        self.assertIn({"key": "1134651042", "label": "Tamil: India Superhits Top 50"}, page["listOptions"])
        newest = browse("jiosaavn", "albums", "tamil:new")
        self.assertEqual([a["sourceIds"]["id"] for a in newest["items"]], ["81308476"])
        self.assertEqual(newest["listOptions"][0]["key"], "new")
        artists = browse("jiosaavn", "artists", "tamil:1134651042")
        self.assertIn("Sai Abhyankkar", [a["title"] for a in artists["items"]])

    def test_jio_persists_only_projections_and_falls_back(self):
        self.use_jio()
        first = browse("jiosaavn", "songs", "tamil:default")
        self.http.reset_mock()
        self.assertEqual(browse("jiosaavn", "songs", "tamil:default"), first)
        self.http.assert_not_called()
        snapshot = "".join(path.read_text() for path in pathlib.Path(self.cache.name).glob("*.json"))
        self.assertIn("catalogueCard", snapshot)
        self.assertNotIn("perma_url", snapshot)
        self.assertNotIn("more_info", snapshot)
        self.assertNotIn("no-store", snapshot)
        self.http.side_effect = p.ProviderTimeoutError()
        stale = browse("jiosaavn", "songs", "tamil:default", refresh=True)
        self.assertTrue(stale["stale"])
        self.assertEqual(stale["items"], first["items"])
        self.assertEqual(stale["fetchedAt"], first["fetchedAt"])

    def test_jio_cursor_rejects_changed_partial_playlist(self):
        self.use_jio()
        with patch.dict(os.environ, {"COLOSSEUM_VINYL_DISCOVER_CACHE_DIR": ""}):
            first = browse("jiosaavn", "songs", "tamil:default", pageSize=2)
            self.jio["playlist"].reverse()
            with self.assertRaises(p.ProviderUnavailableError):
                browse("jiosaavn", "songs", "tamil:default", pageSize=2, cursor=first["nextCursor"])

    def tap(self, key, client, title='Song (From "Movie") [Tamil]', **hints):
        card = p._discover_card("jiosaavn", "songs", key, title, ["Artist, Jr."], "", **hints)
        return p.handle(dict(operation="resolveCatalogueItem", value=card["id"], item=card), client=client)

    def test_tap_positive_cache_and_preservation_of_full_credit(self):
        client = Mock()
        client.search.return_value = [hit()]
        result = self.tap("song", client, duration=191)
        self.assertTrue(result["matched"])
        self.assertEqual(result["record"]["providerIds"]["youtube-music"], VIDEO)
        self.assertEqual(self.tap("song", client, duration=191), result)
        client.search.assert_called_once_with("Artist, Jr. Song", filter="songs", limit=6)

    def test_wikipedia_card_uses_exact_tap_resolver(self):
        card = p._discover_card("wikipedia", "songs", "wiki-song", "Song", ["Artist, Jr."], "", "2025")
        client = Mock()
        client.search.return_value = [hit()]
        result = p.handle(dict(operation="resolveCatalogueItem", value=card["id"], item=card), client=client)
        self.assertTrue(result["matched"])
        self.assertEqual(result["record"]["providerIds"]["youtube-music"], VIDEO)
        client.search.assert_called_once_with("Artist, Jr. Song", filter="songs", limit=6)

    def test_tap_olimpo_accepts_combined_credit_and_duplicate_results(self):
        client = Mock()
        client.search.return_value = [
            hit(title="Olimpo", artists=[{"name": "Neton Vega & Fuerza Regida"}], duration_seconds=150),
            hit(title="Olimpo", videoId="9cMCPsUpD3w", artists=[{"name": "Neton Vega"}], duration_seconds=151),
        ]
        card = p._discover_card("jiosaavn", "songs", "olimpo", "Olimpo", ["Netón Vega"], "", duration=150)
        result = p.resolve_catalogue_item({"value": card["id"], "item": card}, client)
        self.assertTrue(result["matched"])
        self.assertEqual(result["record"]["providerIds"]["youtube-music"], VIDEO)
        client.search.assert_called_once_with("Netón Vega Olimpo", filter="songs", limit=6)

    def test_tap_tries_video_after_rejecting_wrong_recordings(self):
        client = Mock()
        client.search.side_effect = [[hit(title="Song (Live)"), hit(title="Song (Remastered)"),
            hit(artists=[{"name": "Unrelated Artist"}]), hit(duration_seconds=220)],
            [hit(title="Song (Official Music Video)", videoType="MUSIC_VIDEO_TYPE_OMV")]]
        with patch.object(p, "_catalogue_youtube_search") as youtube:
            self.assertTrue(self.tap("versions", client, duration=190)["matched"])
        youtube.assert_not_called()
        self.assertEqual([call.kwargs["filter"] for call in client.search.call_args_list], ["songs", "videos"])
        self.assertEqual(p._catalogue_match_title("Song (Live) [Tamil]"), "Song (Live)")

    def test_tap_plain_youtube_search_and_total_miss(self):
        client = Mock()
        client.search.return_value = []
        with patch.object(p, "_youtube_dl") as resolver:
            extract = resolver.return_value.__enter__.return_value.extract_info
            extract.return_value = {"entries": [
                {"id": "9cMCPsUpD3w", "title": "Unrelated - Song", "duration": 190, "channel": "Unrelated"},
                {"id": VIDEO, "title": "Artist, Jr. - Song (Official Video)", "duration": 190, "channel": "Artist, Jr. - Topic"}]}
            match = self.tap("fallback", client, duration=190)
            extract.assert_called_once_with("ytsearch6:Artist, Jr. Song", download=False)
            self.assertEqual(match["record"]["providerIds"]["youtube-music"], VIDEO)
            extract.return_value = {"entries": []}
            miss = self.tap("miss", client)
            self.assertFalse(miss["matched"])
            self.assertEqual(self.tap("miss", client), miss)
            self.assertEqual(extract.call_count, 2)

    def test_tap_uses_album_hint_to_disambiguate_and_does_not_cache_transient_error(self):
        client = Mock()
        client.search.side_effect = [p.ProviderUnavailableError(), [],
            [hit(videoId="9cMCPsUpD3w", album={"name": "Compilation"}), hit(album={"name": "Film"})]]
        with patch.object(p, "_catalogue_youtube_search", return_value=[]):
            with self.assertRaises(p.ProviderUnavailableError):
                self.tap("albumhint", client, album="Film")
            match = self.tap("albumhint", client, album="Film")
        self.assertEqual(match["record"]["providerIds"]["youtube-music"], VIDEO)
        self.assertEqual(client.search.call_count, 3)


class WeeklyArtworkTest(unittest.TestCase):
    def setUp(self):
        cache = self.enterContext(tempfile.TemporaryDirectory())
        self.enterContext(patch.dict(os.environ, {"COLOSSEUM_VINYL_DISCOVER_CACHE_DIR": cache}))
        self.key = self.enterContext(patch.object(p, "_lastfm_key", return_value="0" * 32))
        self.http = self.enterContext(patch.object(p, "_discover_http"))
        self.youtube = Mock()
        self.youtube.search.return_value = []
        self.make_youtube = self.enterContext(patch.object(p, "_ytmusic_client", return_value=self.youtube))
        self.enterContext(patch.object(p, "_ENRICHMENT_RATE_LIMITS", {}))
        self.enterContext(patch.object(p, "_GENRE_RETRY_AT", 0))
        self.addCleanup(self.drain)

    def drain(self):
        with p._GENRE_LOCK:
            worker = p._GENRE_WORKER
        if worker is not None:
            worker.join(5)
            self.assertFalse(worker.is_alive())

    def card(self, kind="songs", **hints):
        title = {"songs": "Song", "albums": "Release", "artists": "Artist"}[kind]
        card = p._chart_card("kworb", kind, title, ["Artist"], 1)
        card["hints"].update(hints)
        return card

    def art(self, card):
        request = dict(operation="resolveCatalogueArt", value="kworb", items=[card])
        answer = p._wire_answer(json.dumps(request).encode())
        self.assertTrue(answer["ok"], answer)
        return answer["data"]

    def test_art_poll_starts_worker_and_next_poll_returns_cover(self):
        card = self.card()
        image = "https://is1-ssl.mzstatic.com/song/100x100bb.jpg"
        started = threading.Event()
        release = threading.Event()

        def lookup(*args, **kwargs):
            started.set()
            if not release.wait(5):
                raise p.ProviderTimeoutError()
            return response({"results": [{"artistName": "Artist", "trackName": "Song",
                                          "collectionName": "Release", "artworkUrl100": image}]})

        self.http.side_effect = lookup
        try:
            cold = self.art(card)
            self.assertEqual(cold["covers"], {})
            self.assertEqual(cold["settled"], [])
            self.assertTrue(started.wait(2), "A cold art poll never enqueued work")
            self.assertEqual(self.art(card)["settled"], [])  # In-flight polls must not duplicate work.
        finally:
            release.set()
        self.drain()
        warm = self.art(card)
        self.assertEqual(warm["covers"], {card["id"]: image.replace("100x100bb", "600x600bb")})
        self.assertEqual(warm["albums"], {card["id"]: "Release"})
        self.assertEqual(warm["settled"], [card["id"]])
        self.http.assert_called_once()
        self.youtube.search.assert_called()


    def test_home_lastfm_artist_uses_deezer_and_shares_discover_cache(self):
        artist = self.card("artists")
        home = p._discover_card("lastfm", "artists", "https://www.last.fm/music/Artist", "Artist", ["Artist"], "")
        image = "https://cdn-images.dzcdn.net/images/artist/fixture/1000x1000.jpg"
        self.http.return_value = response({"data": [{"name": "Artist", "picture_xl": image}]})
        request = dict(operation="resolveCatalogueArt", value="hero", items=[home])
        p.handle(request)
        self.drain()
        self.assertEqual(p.handle(request)["covers"], {home["id"]: image})
        self.assertEqual(self.art(artist)["covers"], {artist["id"]: image})
        self.http.assert_called_once_with("deezer", "search/artist", {"q": "Artist", "limit": 5}, timeout=4)
        self.make_youtube.assert_not_called()
        with self.assertRaises(p.InvalidArgumentError):
            p.handle(dict(request, items=[artist]))

    def test_home_art_accepts_blank_recommendation_and_chart_items(self):
        recommendation = dict(id="ytm:album:MPREfixture", source="youtube-music", providerId="MPREfixture",
                              kind="albums", title="Release", artist="Artist", album="")
        similar = p._discover_card("listenbrainz", "artists", "f013ab21-daa5-4aa5-98bc-efd6208e06b6",
                                   "Artist", ["Artist"], "")
        chart = p._discover_card("lastfm", "songs", "https://www.last.fm/music/Artist/_/Song",
                                 "Song", ["Artist"], "")
        image = "https://is1-ssl.mzstatic.com/song/100x100bb.jpg"
        portrait = "https://cdn-images.dzcdn.net/images/artist/fixture/1000x1000.jpg"

        def lookup(source, method, params, **kwargs):
            if source == "deezer":
                return response({"data": [{"name": "Artist", "picture_xl": portrait}]})
            return response({"results": [{"artistName": "Artist", "collectionName": "Release",
                                          "trackName": "Song", "artworkUrl100": image}]})

        self.http.side_effect = lookup
        items = [recommendation, similar, chart]
        request = dict(operation="resolveCatalogueArt", value="hero", items=items)
        p.handle(request)
        self.drain()
        result = p.handle(request)
        self.assertEqual(result["settled"], [item["id"] for item in items])
        resized = image.replace("100x100bb", "600x600bb")
        self.assertEqual(result["covers"], {recommendation["id"]: resized,
                                            similar["id"]: portrait, chart["id"]: resized})
        self.assertEqual(self.http.call_count, 3)
        self.youtube.search.assert_called()
        with self.assertRaises(p.InvalidArgumentError):
            p.handle(dict(request, items=[dict(recommendation, id="ytm:album:unrelated")]))
        with self.assertRaises(p.InvalidArgumentError):
            p.handle(dict(request, value="kworb", items=[recommendation]))

    def test_cached_browse_replies_while_itunes_enrichment_is_blocked(self):
        now = p.time.time()
        cards = [p._chart_card("kworb", "albums", f"Release {i}", ["Artist"], i + 1) for i in range(100)]
        p._discover_write(["chart-week", "kworb", "/aww/"],
                          dict(time=now, ttl=p._CHART_TTL, staleAllowed=True, value=cards))
        started, release = threading.Event(), threading.Event()

        def blocked_itunes(source, method, params, **kwargs):
            self.assertEqual(source, "itunes")
            started.set()
            if not release.wait(5):
                raise AssertionError("Cached browse waited for enrichment")
            return response({"results": [{"artistName": "Artist", "collectionName": "Background",
                                          "artworkUrl100": "https://is1-ssl.mzstatic.com/100x100bb.jpg"}]})

        self.http.side_effect = blocked_itunes
        title, kind = "Background", "albums"
        params = p._vinyl_genre_lookup(kind, title, ["Artist"])
        p._vinyl_queue_enrichment({p._kworb_art_key(kind, params): (kind, params, "")})
        try:
            self.assertTrue(started.wait(5))
            # Only the background request may use HTTP. The cached browse
            # still projects the complete page and reports cold art as pending.
            with patch.object(p, "_lastfm_key", return_value=""):
                result = browse("vinyl", kind, "chartWeek", pageSize=50)
            self.assertEqual([row["id"] for row in result["items"]], [row["id"] for row in cards[:50]])
            self.assertTrue(result["artPending"])
            self.http.assert_called_once()
        finally:
            # No fake transport is needed for the pending artwork after the assertion.
            with p._GENRE_LOCK:
                p._GENRE_QUEUE.clear()
            release.set()

    def test_chart_switch_promotes_visible_work_without_duplicating_inflight_keys(self):
        old = {str(i): ("songs", {"track": str(i)}, "") for i in range(5)}
        new = {"album": ("albums", {"album": "Release"}, ""), "2": old["2"]}
        with patch.object(p, "_GENRE_QUEUE", dict(old)), patch.object(p, "_GENRE_WORKER", object()):
            p._vinyl_queue_enrichment(new, foreground=True)
            self.assertEqual(list(p._GENRE_QUEUE), ["album", "2", "0", "1", "3", "4"])

    def test_chart_first_pass_overlaps_and_defers_fallback(self):
        barrier = threading.Barrier(3, timeout=3)
        calls = []

        def lookup(kind, params, youtube, hint, *, stage):
            calls.append(stage)
            if stage == "first":
                barrier.wait()
            return {"cover": "", "album": "", "source": ""}

        jobs = {p._discover_hash(str(i)): ("songs", {"track": str(i)}, "") for i in range(3)}
        with patch.object(p, "_kworb_art", side_effect=lookup):
            p._vinyl_queue_enrichment(jobs, foreground=True)
            self.drain()
        self.assertEqual(calls, ["first"] * 3 + ["fallback"] * 3)

    def test_kworb_art_can_poll_a_full_discover_page(self):
        items = [p._discover_card("kworb", "songs", str(index), f"Song {index}", ["Artist"], "")
                 for index in range(51)]
        cover = "https://is1-ssl.mzstatic.com/song/600x600bb.jpg"
        with patch.object(p, "_kworb_cached_art", return_value={"cover": cover, "album": ""}):
            result = p.resolve_catalogue_art({"value": "kworb", "items": items[:50]})
        self.assertEqual(result["settled"], [item["id"] for item in items[:50]])
        self.assertEqual(len(result["covers"]), 50)
        with self.assertRaises(p.InvalidArgumentError):
            p.resolve_catalogue_art({"value": "kworb", "items": items})
        with self.assertRaises(p.InvalidArgumentError):
            p.resolve_catalogue_art({"value": "editorial", "items": items[:13]})

    def test_editorial_art_uses_discover_cache_across_kworb_and_wikipedia(self):
        week = self.card()
        wiki = p._discover_card("wikipedia", "songs", "wiki-song", "Song", ["Artist"], "", "2025")
        self.http.return_value = response({"results": [{"artistName": "Artist", "trackName": "Song",
            "artworkUrl100": "https://is1-ssl.mzstatic.com/song/100x100bb.jpg"}]})
        request = dict(operation="resolveCatalogueArt", value="editorial", items=[wiki, week])
        p.handle(request)
        self.drain()
        cover = "https://is1-ssl.mzstatic.com/song/600x600bb.jpg"
        self.assertEqual(p.handle(request)["covers"], {wiki["id"]: cover, week["id"]: cover})
        self.assertEqual(self.art(week)["covers"], {week["id"]: cover})
        self.http.assert_called_once()
        with self.assertRaises(p.InvalidArgumentError):
            p.handle(dict(request, value="kworb"))

    def test_youtube_song_and_album_choose_largest_exact_thumbnail_before_itunes(self):
        best = "https://lh3.googleusercontent.com/large"
        for kind, title, entity in (("songs", "Song", "song"), ("albums", "Release", "album")):
            with self.subTest(kind=kind):
                self.http.reset_mock()
                self.http.side_effect = p.ProviderTimeoutError()
                image_options = [{"url": best, "width": 600},
                                 {"url": "https://lh3.googleusercontent.com/small", "width": 120},
                                 {"url": "https://unrelated.invalid/image", "width": 800}]
                self.youtube.search.return_value = [
                    {"title": title, "artists": [{"name": "Different Artist"}], "thumbnails": image_options[1:]},
                    {"title": title, "artists": [{"name": "Artist"}], "thumbnails": image_options,
                     "album": {"name": "Release"}}]
                card = self.card(kind)
                self.art(card)
                self.drain()
                self.assertEqual(self.art(card)["covers"], {card["id"]: best})
                self.http.assert_not_called()
                self.youtube.search.assert_called_with("Artist " + title, filter=kind, limit=6)
                self.make_youtube.assert_called_with("", bounded=True, user_agent=p._CHART_USER_AGENT, reuse=False)

    def test_itunes_chart_hits_match_title_and_artist_and_rewrite_size(self):
        samples = {
            "songs": [("Tate McRae", "Housewife", "housewife"), ("KAROL G", "BbY WOW", "bby-wow"),
                      ("sombr", "back to friends", "back-to-friends"), ("Olivia Rodrigo", "the cure", "the-cure"),
                      ("ADÉLA", "Nicole Kidman", "nicole-kidman")],
            "albums": [("Stray Kids", "SUIATSU", "suiatsu"), ("Duran Duran", "Greatest", "greatest")],
        }
        for kind, cases in samples.items():
            responses = fixture("itunes-" + kind)
            for artist, title, slug in cases:
                with self.subTest(title=title):
                    self.http.reset_mock()
                    self.http.return_value = response(responses[artist + " " + title])
                    params = p._vinyl_genre_lookup(kind, title, [artist])
                    art = p._kworb_art(kind, params, self.make_youtube)
                    self.assertEqual(art["source"], "itunes")
                    self.assertEqual(art["cover"], f"https://is1-ssl.mzstatic.com/{slug}/600x600bb.jpg")
                    self.http.assert_called_once_with("itunes", "search", {"term": artist + " " + title,
                                                      "media": "music", "entity": kind[:-1], "limit": 5}, timeout=4)
        self.youtube.search.assert_called()
        self.key.assert_not_called()

    def test_itunes_rejects_carnaval_de_luz_wrong_album(self):
        self.http.return_value = response(fixture("itunes-wrong-album"))
        params = p._vinyl_genre_lookup("albums", "Carnaval De Luz", ["U2"])
        self.assertEqual(p._kworb_itunes_art("albums", params), ("", ""))
        image = "https://lh3.googleusercontent.com/carnaval.jpg"
        self.youtube.search.return_value = [{"title": "Carnaval De Luz", "artists": [{"name": "U2"}],
                                              "thumbnails": [{"url": image, "width": 600}]}]
        art = p._kworb_art("albums", params, self.make_youtube)
        self.assertEqual(art, {"source": "youtube-music", "cover": image, "album": ""})

    def test_deezer_exact_artist_prefers_xl_then_big(self):
        responses = fixture("deezer-artists")
        for name, slug in [("Bad Bunny", "bad-bunny"), ("Olivia Rodrigo", "olivia-rodrigo"), ("Drake", "drake"),
                           ("The Weeknd", "the-weeknd"), ("KAROL G", "karol-g"), ("Taylor Swift", "taylor-swift")]:
            with self.subTest(name=name):
                self.http.reset_mock()
                self.http.return_value = response(responses[name])
                art = p._kworb_art("artists", {"artist": name.upper()}, self.make_youtube)
                size = 500 if name == "Drake" else 1000
                self.assertEqual(art, {"source": "deezer", "album": "",
                                       "cover": f"https://cdn-images.dzcdn.net/{slug}/{size}x{size}.jpg"})
                self.http.assert_called_once_with("deezer", "search/artist", {"q": name.upper(), "limit": 5}, timeout=4)
        self.make_youtube.assert_not_called()
        self.key.assert_not_called()

    def test_deezer_miss_uses_youtube_artist_thumbnail(self):
        calls = Mock()
        calls.attach_mock(self.http, "http")
        calls.attach_mock(self.youtube.search, "search")
        tribute = fixture("deezer-artists")["Bad Bunny"]["data"][0]
        self.http.return_value = response({"data": [tribute]})
        image = "https://lh3.googleusercontent.com/artist.jpg"
        self.youtube.search.return_value = [{"artist": "Bad Bunny", "browseId": CHANNEL,
                                              "thumbnails": [{"url": image, "width": 600}]}]
        art = p._kworb_art("artists", {"artist": "Bad Bunny"}, self.make_youtube)
        self.assertEqual(art, {"source": "youtube-music", "cover": image, "album": ""})
        self.assertEqual([call[0] for call in calls.mock_calls], ["http", "search"])

    def test_leading_the_portrait_retries_after_old_negative_cache(self):
        name = "The Lizard Wizard"
        card = p._chart_card("kworb", "artists", name, [name], 1)
        params = p._vinyl_genre_lookup("artists", name, [name])
        old_key = p._discover_hash(["kworb-art-v3", p._vinyl_genre_cache_key("artists", params)])
        p._discover_write(old_key, dict(time=p.time.time(), ttl=p._LASTFM_TTL, staleAllowed=False,
                                       value=dict(cover="", album="", source="")), bucket=p._art_bucket(old_key))
        portrait = "https://cdn-images.dzcdn.net/lizard/1000x1000.jpg"
        wrong = {"name": "King Gizzard & the Lizard Wizard", "picture_xl": portrait.replace("lizard/", "wrong/")}
        self.http.side_effect = [response({"data": [wrong]}),
                                 response({"data": [wrong, {"name": "Lizard Wizard", "picture_xl": portrait}]})]
        self.assertEqual(self.art(card)["settled"], [])
        self.drain()
        self.assertEqual(self.art(card)["covers"], {card["id"]: portrait})
        self.assertEqual([call.args[2]["q"] for call in self.http.call_args_list], [name, "Lizard Wizard"])
        self.make_youtube.assert_not_called()

    def test_timeout_in_genre_does_not_suppress_art_without_a_lastfm_key(self):
        entered, release = threading.Event(), threading.Event()
        image = "https://lh3.googleusercontent.com/new-cover"
        self.youtube.search.return_value = [{"title": "Release", "artists": [{"name": "Artist"}],
                                              "thumbnails": [{"url": image, "width": 600}]}]

        def timeout(*args, **kwargs):
            entered.set()
            release.wait(5)
            raise p.ProviderTimeoutError()

        self.http.side_effect = timeout
        card = self.card("albums")
        params = {"artist": "Artist", "album": "Release", "autocorrect": 1}
        p._vinyl_queue_enrichment({p._vinyl_genre_cache_key("albums", params): ("albums", params, None)})
        try:
            self.assertTrue(entered.wait(2))
            self.key.return_value = ""
            self.assertEqual(self.art(card)["settled"], [])
        finally:
            release.set()
        self.drain()
        self.assertEqual(self.art(card)["covers"], {card["id"]: image})
        self.assertEqual([call.args[:2] for call in self.http.call_args_list],
                         [("lastfm", "album.getTopTags")])

    def test_miss_is_settled_for_one_day_then_retried(self):
        card = p._chart_card("kworb", "albums", "Live in Mexico City", ["Rammstein"], 1)
        self.http.return_value = response(fixture("itunes-albums")["Rammstein Live in Mexico City"])
        self.youtube.search.return_value = []
        clock = Mock(return_value=2000000000)
        with patch.object(p.time, "time", clock):
            self.art(card)
            self.drain()
            self.assertEqual(self.art(card)["settled"], [card["id"]])
            self.assertEqual(self.art(card)["covers"], {})
            clock.return_value += 86399
            self.assertEqual(self.art(card)["settled"], [card["id"]])
            self.assertEqual(self.http.call_count, 1)
            clock.return_value += 1
            self.assertEqual(self.art(card)["settled"], [])
            self.drain()
            self.assertEqual(self.http.call_count, 2)
        self.assertEqual(self.youtube.search.call_count, 2)


if __name__ == "__main__":
    unittest.main()
