import importlib.util
import os
import pathlib
import tempfile
import unittest
from unittest.mock import Mock, patch


spec = importlib.util.spec_from_file_location(
    "vinyl_liner_provider", pathlib.Path(__file__).resolve().parents[1] / "scripts/vinyl/provider.py")
provider = importlib.util.module_from_spec(spec)
spec.loader.exec_module(provider)


class LinerNotes(unittest.TestCase):
    def setUp(self):
        self.mb = Mock()
        self.row = {"id": "12345678-abcd-4321-a123-000000000001", "title": "Song", "length": 180000,
                    "artist-credit": [{"name": "Artist"}], "releases": [{"title": "Album"}],
                    "relations": [{"type": "samples material", "direction": "forward",
                                   "recording": {"title": "Original"}},
                                  {"type": "samples material", "direction": "backward",
                                   "recording": {"title": "Later"}},
                                  {"type": "recorded at", "place": {"name": "Studio"}, "attributes": ["strings"]},
                                  {"type": "performance", "work": {"relations": [
                                      {"type": "composer", "artist": {"name": "Composer"}}]}}]}
        self.song = dict(operation="linerNotes", value="song", title="Song",
                         artist="Artist", seconds=180, album="Album")

    def test_version_and_direction(self):
        hits = {"recordings": [dict(self.row, disambiguation="clean"),
                               dict(self.row, disambiguation="explicit")]}
        self.mb.get_json.side_effect = [hits, hits, self.row]
        self.assertEqual(provider.handle(self.song, mb_client=self.mb), {})
        result = provider.handle(dict(self.song, explicit=True), mb_client=self.mb)
        self.assertEqual(result["story"], dict(type="sample", sampler="Song", original="Original", artist="Artist"))
        self.assertEqual(result["groups"], dict(samples=["Original"], sampledBy=["Later"],
                                                 composer=["Composer"], place=["Studio (strings)"]))

    def test_reject_weak_matches(self):
        for change in (dict(length=200000), dict(title="Song (Live)"), dict(video=True),
                       {"artist-credit": [{"name": "Another Artist"}]}, dict(releases=[])):
            self.mb.get_json.return_value = {"recordings": [dict(self.row, **change)]}
            self.assertEqual(provider.handle(self.song, mb_client=self.mb), {})

    def test_sequence_and_scope(self):
        tracks = [{"title": "Song", "seconds": 180}]
        release = dict(self.row, title="Album", status="Official", **{"track-count": 1})
        detail = dict(release, media=[{"tracks": [dict(title="Song", length=180000, recording=self.row)]}],
                      relations=[{"type": "instrument", "artist": {"name": "Album only"}}])
        self.mb.get_json.side_effect = [{"releases": [release]}, detail] * 2
        request = dict(operation="linerNotes", value="album", title="Album", artist="Artist", tracks=tracks)
        groups = provider.handle(request, mb_client=self.mb)["groups"]
        self.assertEqual(groups["composer"], [{"name": "Composer", "count": 1}])
        self.assertNotIn("instrument", groups)
        tracks[0]["title"] = "Other"
        mismatch = provider.handle(request, mb_client=self.mb)
        self.assertFalse(mismatch["groups"])
        self.assertNotIn("story", mismatch)

    def test_story_uses_track_and_direction(self):
        self.row["relations"].pop(0)
        album = {"media": [{"tracks": [{"recording": self.row}]}]}
        self.assertEqual(provider._liner_story("album", album),
                         dict(type="sample", sampler="Later", original="Song", artist=""))
        self.row["relations"].pop(0)
        self.assertEqual(provider._liner_story("song", self.row), {})
        self.row["relations"][0]["begin"] = "1998-05"
        self.assertEqual(provider._liner_story("song", self.row),
                         dict(type="session", title="Song", place="Studio", year="1998"))

    def test_membership_requires_both_dates(self):
        rel = {"type": "member of band", "direction": "backward", "artist": {"name": "A"},
               "begin": "1985"}
        band = {"name": "Band", "relations": [rel]}
        self.assertFalse(provider._liner_story("artist", band))
        rel["end"] = "1992-02-12"
        self.assertEqual(provider._liner_story("artist", band),
                         dict(type="membership", member="A", band="Band", start="1985", end="1992"))

    def test_article_requires_one_song_and_primary_credit(self):
        sentence = "The song was inspired by a trip to the lighthouse."
        page = dict(ns=0, title="Song (Artist song)", lastrevid=123,
                    extract='"Song" is a song by British singer Artist. ' + sentence)
        def story(*pages):
            return provider._song_excerpt(pages, "Song", "Artist")
        self.assertEqual(story(page), {"text": sentence, "revision": 123})
        self.assertFalse(story(page, page))
        self.assertFalse(story(dict(page, title="Song (Live)")))
        self.assertFalse(story(dict(page, extract="Song is a song by Another featuring Artist. " + sentence)))
        self.assertFalse(story(dict(page, extract="Song is a song by Another Artist. " + sentence)))
        self.assertFalse(story(dict(page, extract=page["extract"] + "..")))
        self.assertFalse(story(dict(page, extract=page["extract"].replace("song was", "chorus was"))))

    def test_article_cooldown_across_tracks(self):
        with tempfile.TemporaryDirectory() as cache, patch.dict(os.environ, {
                "COLOSSEUM_VINYL_DISCOVER_CACHE_DIR": cache}), patch.object(
                provider, "_discover_http", side_effect=provider.RateLimitError()) as http:
            with self.assertRaises(provider.RateLimitError):
                provider._wikipedia_song(self.song)
            with self.assertRaises(provider.RateLimitError):
                provider._wikipedia_song(dict(self.song, title="Next song"))
            self.assertEqual(http.call_count, 1)

    def test_independent_sources(self):
        request = dict(self.song, includeStory=True)
        with patch.object(provider, "_wikipedia_song", return_value={"revision": 3, "text": "A fact."}):
            self.mb.get_json.side_effect = provider.RateLimitError()
            self.assertEqual(provider.handle(request, mb_client=self.mb)["article"]["revision"], 3)
        with patch.object(provider, "_wikipedia_song", side_effect=provider.ProviderTimeoutError()):
            self.mb.get_json.side_effect = [{"recordings": [self.row]}, self.row]
            self.assertIn("composer", provider.handle(request, mb_client=self.mb)["groups"])

    def test_multi_instrumentalist(self):
        musician = {"name": "A", "id": "a"}
        self.row["relations"] = [dict(type="instrument", artist=musician, attributes=[part])
                                 for part in ("piano", "bass", "bass")]
        self.assertEqual(provider._liner_story("song", self.row)["instruments"], ["bass", "piano"])
        self.row["relations"][0]["artist"] = {"name": "A", "id": "b"}
        self.assertFalse(provider._liner_story("song", self.row))

    def test_artist_identity_and_repeated_roles(self):
        member = {"type": "member of band", "direction": "backward", "artist": {"name": "A", "id": "a"}}
        self.mb.get_json.return_value = dict(id=self.row["id"], name="Band", relations=[member, member])
        request = dict(operation="linerNotes", value="artist", artist="Band", mbid=self.row["id"])
        self.assertEqual(provider.handle(request, mb_client=self.mb)["groups"], {"members": ["A"]})
        self.assertEqual(provider.handle(dict(request, artist="Other"), mb_client=self.mb), {})


if __name__ == "__main__":
    unittest.main()
