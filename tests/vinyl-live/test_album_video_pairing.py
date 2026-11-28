"""Offline replay of the 2026-11-28 music-video probes.

The fixture keeps both full ordered lists for four releases, the exact watch
rows, player identity/status, and a subset of the recorded search results
(including all documented alternate OMVs). No resolver/stream data is used.
"""
import importlib.util
import json
from pathlib import Path
import unittest
from unittest.mock import Mock, call

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("vinyl_provider", HERE.parents[1] / "scripts/vinyl/provider.py")
provider = importlib.util.module_from_spec(spec)
spec.loader.exec_module(provider)
FIXTURE = HERE / "fixtures/album_video_pairing.json"


class AlbumVideoPairingTests(unittest.TestCase):
    def setUp(self):
        provider._ALBUM_VIDEO_PAIRS.clear()
        self.data = json.loads(FIXTURE.read_text(encoding="utf-8"))
        self.client = Mock(spec=["get_album", "get_playlist", "get_watch_playlist", "get_song", "search"])
        self.client.get_album.side_effect = lambda key: self.data["albums"][key]["catalogue"]
        playlists = {a["catalogue"]["audioPlaylistId"]: a["audio"] for a in self.data["albums"].values()}
        self.client.get_playlist.side_effect = lambda key, **_: playlists[key]
        self.client.get_watch_playlist.side_effect = lambda videoId, **_: {
            "tracks": next(s["watch"] for s in self.data["songs"].values() if s["audio"]["videoId"] == videoId)}
        players = {v: p for s in self.data["songs"].values() for v, p in s["players"].items()}
        self.client.get_song.side_effect = players.__getitem__
        queries = {q: rows for s in self.data["songs"].values() for q, rows in s["search"].items()}
        self.client.search.side_effect = lambda query, **_: queries.get(query, [])

    def match(self, name, **options):
        row = self.data["songs"][name]["audio"]
        req = dict(operation="relatedVideo", value=row["videoId"], title=row["title"],
                   artistIds=["ytm:artist:" + a["id"] for a in row["artists"]],
                   browseId=row["album"]["id"])
        return provider.handle(dict(req, **options), client=self.client)

    def assert_pair(self, name, video_id, status="ready", player_status="OK"):
        result = self.match(name)
        self.assertEqual((result.get("videoId"), result["status"]), (video_id, status))
        self.assertEqual(result["playabilityStatus"], player_status)
        self.assertEqual(result["relationship"], "album-pair")
        self.assertFalse(result["sameMediaClock"])
        self.assertNotIn("mediaTimeOffsetMs", result)
        self.client.search.assert_not_called()
        self.client.get_watch_playlist.assert_not_called()

    def test_stan(self):
        self.assert_pair("Stan", "gOMhN-hfMtY")
        # A legacy catalogue hint must not override the release's selected edit.
        self.assertEqual(self.match("Stan", musicVideoId="aSLZFdqwh7E")["videoId"], "gOMhN-hfMtY")

    def test_the_way_i_am_is_identified_but_not_ready(self):
        self.assert_pair("The Way I Am", "mQvteoFiMlg", "unavailable", "CONTENT_CHECK_REQUIRED")

    def test_other_album_positives(self):
        for name, video in [("Many Men", "5D3crqpClPY"), ("In Da Club", "5qm8PH4xAss"),
                            ("Fortnight", "q3zqJs7JUCQ"), ("All I Want for Christmas Is You", "aAkMkVFwAoo")]:
            with self.subTest(name=name):
                self.assert_pair(name, video)

    def test_recorded_negatives(self):
        for name in ("Kill You", "Remember Me?", "Drug Ballad", "Amityville"):
            with self.subTest(name=name):
                result = self.match(name)
                self.assertEqual(result["status"], "unavailable")
                self.assertNotIn("videoId", result)

    def test_album_rows_pass_endpoints_without_changing_catalogue_identity(self):
        key = self.data["songs"]["Stan"]["audio"]["album"]["id"]
        album = provider.handle({"operation": "album", "value": key}, client=self.client)
        stan, way, kill = (album["tracks"][i] for i in (2, 6, 1))
        self.assertEqual((stan["id"], stan["videoId"], stan["audioVideoId"], stan["musicVideoId"], stan["seconds"]),
                         (provider.identity("recording", "gOMhN-hfMtY"), "gOMhN-hfMtY", "HIqQ0PfuPo8", "gOMhN-hfMtY", 405))
        self.assertEqual(way["musicVideoId"], "mQvteoFiMlg")
        self.assertNotIn("musicVideoId", kill)
        self.client.get_song.assert_not_called()
        self.client.reset_mock()
        result = provider.handle({"operation": "relatedVideo", "value": stan["videoId"],
                                  "browseId": key, "title": stan["title"], "musicVideoId": stan["musicVideoId"]},
                                 client=self.client)
        self.assertEqual((result["videoId"], result["status"], result["sameMediaClock"]), ("gOMhN-hfMtY", "ready", False))
        self.assertEqual(self.client.mock_calls, [call.get_song("gOMhN-hfMtY")])

    def test_album_cache_skips_repeat_album_and_playlist_calls_but_rechecks_readiness(self):
        self.assert_pair("Stan", "gOMhN-hfMtY")
        self.client.reset_mock()
        self.assert_pair("The Way I Am", "mQvteoFiMlg", "unavailable", "CONTENT_CHECK_REQUIRED")
        self.assert_pair("Stan", "gOMhN-hfMtY")
        self.assertEqual(self.client.mock_calls, [call.get_song("mQvteoFiMlg"), call.get_song("gOMhN-hfMtY")])
        self.assertEqual(self.match("Stan", region="GB")["videoId"], "gOMhN-hfMtY")
        self.client.get_album.assert_called_once()
        self.client.get_playlist.assert_called_once()

    def test_album_refresh_checks_normalized_titles_and_invalidates_changed_rows(self):
        key = self.data["songs"]["Stan"]["audio"]["album"]["id"]
        data = self.data["albums"][key]
        data["audio"]["tracks"][2]["title"] = "Ｓｔａｎ [feat. Dido]"
        self.assert_pair("Stan", "gOMhN-hfMtY")
        self.client.reset_mock()
        data["catalogue"]["tracks"][2]["title"] = "Stan (Remix)"
        album = provider.handle({"operation": "album", "value": key}, client=self.client)
        self.assertNotIn("musicVideoId", album["tracks"][2])
        self.client.get_playlist.assert_called_once()
        self.assertEqual(self.match("Stan")["status"], "ambiguous")

    def test_transient_playlist_failure_does_not_poison_album_cache(self):
        lookup = self.client.get_playlist.side_effect
        self.client.get_playlist.side_effect = TimeoutError
        self.assertEqual(self.match("Stan")["status"], "ambiguous")
        self.client.get_playlist.side_effect = lookup
        self.assertEqual(self.match("Stan")["videoId"], "gOMhN-hfMtY")
        self.assertEqual(self.client.get_playlist.call_count, 2)

    def test_playlist_must_align_as_a_complete_release(self):
        key = self.data["songs"]["Stan"]["audio"]["album"]["id"]
        playlist = self.data["albums"][key]["audio"]
        rows = playlist["tracks"]
        cases = {
            "partial": rows[:-1], "reordered": rows[:1] + rows[2:3] + rows[1:2] + rows[3:],
            "duplicate": rows[:3] + rows[2:3] + rows[4:],
            "explicit-conflict": rows[:2] + [dict(rows[2], isExplicit=False)] + rows[3:],
            "artist-conflict": rows[:2] + [dict(rows[2], artists=rows[3]["artists"])] + rows[3:],
            "unavailable": rows[:2] + [dict(rows[2], isAvailable=False)] + rows[3:],
            "other-edition": rows[:2] + [dict(rows[2], album={"id": "MPRE_other"})] + rows[3:],
        }
        for name, tracks in cases.items():
            with self.subTest(name=name):
                playlist["tracks"] = tracks
                self.assertEqual(self.match("Stan")["status"], "ambiguous")

    def test_cold_standalone_song_recovers_album_from_exact_watch_row(self):
        result = self.match("Stan", browseId="ytm:track:HIqQ0PfuPo8")
        self.assertEqual((result["videoId"], result["relationship"]), ("gOMhN-hfMtY", "album-pair"))
        self.client.get_watch_playlist.assert_called_once_with(videoId="HIqQ0PfuPo8", limit=1)
        self.client.search.assert_not_called()

    def test_counterpart_must_belong_to_the_requested_watch_row(self):
        stan = self.data["songs"]["Stan"]["watch"][0]
        other = {"videoId": "gOMhN-hfMtY", "title": "Stan (Long Version)"}
        row = dict(stan, counterpart=other)
        self.client.get_watch_playlist.side_effect = None
        self.client.get_watch_playlist.return_value = {"tracks": [dict(row, videoId="82lB-gI-uuQ")]}
        self.assertEqual(self.match("Stan", browseId="MPRE_other")["status"], "ambiguous")
        self.client.get_watch_playlist.return_value["tracks"].append(row)
        self.assertEqual(self.match("Stan", browseId="MPRE_other")["relationship"], "watch-counterpart")

    def test_search_abstains_on_recorded_alternates(self):
        for name in ("Stan", "Many Men", "In Da Club", "Fortnight", "All I Want for Christmas Is You"):
            with self.subTest(name=name):
                result = self.match(name, browseId="MPRE_other")
                self.assertEqual(result["status"], "ambiguous")
                self.assertNotIn("videoId", result)

    def test_search_accepts_a_unique_verified_edit_but_rejects_wrong_format_or_edit(self):
        target = self.data["songs"]["The Way I Am"]["players"]["mQvteoFiMlg"]
        target["playabilityStatus"]["status"] = "OK"
        result = self.match("The Way I Am", browseId="MPRE_other")
        self.assertEqual((result["videoId"], result["relationship"]), ("mQvteoFiMlg", "catalogue-artist-and-version"))
        for title in ("The Way I Am (Official Lyric Video)", "The Way I Am (Dirty Version)"):
            with self.subTest(title=title):
                target["videoDetails"]["title"] = title
                self.assertNotIn("videoId", self.match("The Way I Am", browseId="MPRE_other"))

    def test_player_cannot_override_title_type_or_liveness_gates(self):
        record = self.data["songs"]["Stan"]["players"]["gOMhN-hfMtY"]["videoDetails"]
        for change in ({"title": "Stan (feat. Someone Else)"}, {"musicVideoType": "MUSIC_VIDEO_TYPE_ATV"},
                       {"isLiveContent": True}, {"videoId": "82lB-gI-uuQ"}):
            with self.subTest(change=change):
                saved = record.copy()
                record.update(change)
                self.assertNotIn("videoId", self.match("Stan"))
                record.update(saved)


if __name__ == "__main__":
    unittest.main()
