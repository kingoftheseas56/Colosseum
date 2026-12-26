import contextlib
import io
import json
import importlib.util
from pathlib import Path
import sys
import types
import unittest
from unittest.mock import Mock, patch

PROVIDER = Path(__file__).resolve().parents[1] / "scripts/vinyl/provider.py"
SPEC = importlib.util.spec_from_file_location("vinyl_provider", PROVIDER)
provider = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(provider)

VIDEO = "dQw4w9WgXcQ"
RESOURCE = {"id": VIDEO, "url": "https://fixture.googlevideo.com/audio",
            "acodec": "opus", "vcodec": "none"}


class DownloadError(Exception):
    pass


class DirectReadingTests(unittest.TestCase):
    def setUp(self):
        spec = importlib.util.spec_from_file_location("reading", PROVIDER.with_name("reading.py"))
        self.reader = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(self.reader)

    def test_search_normalizes_quotes_and_checks_the_author(self):
        path = "/j-k-rowling/1301-harry_potter_and_the_philosophers_stone.html"
        results = Mock(heading="Global Search", links=[path.replace("j-k-rowling", "other"), path])
        with patch.object(self.reader, "fetch", return_value=results) as fetch:
            for quote in ("'", "\u2019"):
                title = "Harry Potter and the Philosopher" + quote + "s Stone"
                self.assertEqual(self.reader.discover(title, "J.K. Rowling"), ("readfrom.net", path))
                self.assertTrue(fetch.call_args.args[1].endswith("philosophers+stone"))

    def test_short_title_adds_author_and_falls_back(self):
        path = "/stephen-king/31695-it.html"
        results = Mock(heading="Global Search", links=[path])
        with patch.object(self.reader, "fetch", side_effect=[OSError(), results]) as fetch:
            self.assertEqual(self.reader.discover("It", "Stephen King"), ("www.bookfrom.net", path))
            self.assertIn("it+Stephen+King", fetch.call_args.args[1])

    def test_unreachable_is_distinct_from_no_match(self):
        with patch.object(self.reader, "fetch", side_effect=OSError()):
            with self.assertRaisesRegex(ValueError, "Could not load"):
                self.reader.discover("It", "Stephen King")
        with patch.object(self.reader, "fetch", return_value=Mock(heading="Global Search", links=[])):
            with self.assertRaisesRegex(ValueError, "no matching"):
                self.reader.discover("It", "Stephen King")


class ResolverAudioTests(unittest.TestCase):
    def test_read_along_uses_spoken_credits_and_skips_samples(self):
        search, audio = Mock(), Mock()
        search.extract_info.return_value = {"entries": [{"id": VIDEO, "duration": 180},
                                                       {"id": VIDEO, "duration": 23000}]}
        audio.extract_info.return_value = dict(RESOURCE, description="", automatic_captions={
            "en-orig": [{"ext": "json3", "url": "https://example.org/captions"}]})
        credits = "This is Audible. The Fault in Our Stars by John Green, performed by Kate Rudd."
        audio.urlopen.return_value = io.BytesIO(json.dumps({
            "events": [{"tStartMs": 1000, "segs": [{"utf8": credits}]}]}).encode())
        stream = io.BytesIO(b"audio")
        stream.status = 206
        with patch.object(provider, "_youtube_dl", side_effect=[
                contextlib.nullcontext(search), contextlib.nullcontext(audio)]), patch.object(
                provider.urllib.request, "urlopen", return_value=stream):
            result = provider.handle({"operation": "youtubeAudiobook", "value": "The Fault in Our Stars"})
        self.assertEqual(result["videoId"], VIDEO)
        audio.extract_info.assert_called_once()
        self.assertFalse(provider._book_credits("Dune", credits))
        self.assertFalse(provider._book_credits("The Fault in Our Stars", credits + " Preview"))
        self.assertFalse(provider._book_credits("Dune", "This is Audible. Dune."))

    def test_read_along_refreshes_rejected_address_for_same_video(self):
        fresh = dict(RESOURCE, url="https://fixture.googlevideo.com/fresh")
        denied = provider.urllib.error.HTTPError(RESOURCE["url"], 403, "Forbidden", {}, None)
        stream = io.BytesIO(b"audio")
        stream.status = 206
        with patch.object(provider, "resolve", side_effect=[RESOURCE, fresh]) as resolve, patch.object(
                provider.urllib.request, "urlopen", side_effect=[denied, stream]) as probe:
            result = provider.handle({"operation": "resolve", "value": VIDEO, "readAlong": True})
        self.assertEqual(result["url"], fresh["url"])
        self.assertEqual([c.args[0] for c in resolve.call_args_list], [VIDEO, VIDEO])
        self.assertEqual([c.args[0].full_url for c in probe.call_args_list], [RESOURCE["url"], fresh["url"]])

    def test_valid_audio_uses_one_request(self):
        client = Mock()
        client.extract_info.return_value = RESOURCE
        with patch.object(provider, "_youtube_dl", return_value=contextlib.nullcontext(client)) as factory:
            self.assertEqual(provider.resolve(VIDEO)["qualityLabel"], "OPUS")
        factory.assert_called_once_with("audio")
        client.extract_info.assert_called_once()

    def test_failed_extraction_retries_same_recording_with_javascript(self):
        fast = Mock()
        fast.extract_info.side_effect = DownloadError("No usable formats")
        fallback = Mock()
        fallback.extract_info.return_value = RESOURCE
        errors = types.ModuleType("yt_dlp.utils")
        errors.DownloadError = DownloadError
        with patch.dict(sys.modules, {"yt_dlp.utils": errors}):
            with patch.object(provider, "_youtube_dl", side_effect=[
                contextlib.nullcontext(fast), contextlib.nullcontext(fallback)
            ]) as factory:
                self.assertEqual(provider.resolve(VIDEO)["videoId"], VIDEO)
        self.assertEqual(factory.call_count, 2)
        self.assertEqual(factory.call_args.kwargs, {"javascript_fallback": True})
        self.assertEqual(fast.extract_info.call_args, fallback.extract_info.call_args)

    def test_wrong_identity_does_not_retry(self):
        client = Mock()
        client.extract_info.return_value = dict(RESOURCE, id="aaaaaaaaaaa")
        with patch.object(provider, "_youtube_dl", return_value=contextlib.nullcontext(client)) as factory:
            with self.assertRaisesRegex(ValueError, "different track"):
                provider.resolve(VIDEO)
        factory.assert_called_once_with("audio")


def gv(expire=9999999999):
    return f"https://rr1---sn-x.googlevideo.com/videoplayback?expire={expire}&source=youtube"


def video_data():
    fmt = {"protocol": "https", "url": gv()}
    return {"id": VIDEO, "_type": "video", "is_live": False, "duration": 200, "url": gv(),
            "requested_formats": [dict(fmt, format_id="399", vcodec="av01", acodec="none", height=1080, ext="mp4"),
                                  dict(fmt, format_id="251", vcodec="none", acodec="opus", abr=130, ext="webm")]}


class FastVideoTests(unittest.TestCase):
    def setUp(self):
        self.errors = types.ModuleType("yt_dlp.utils")
        self.errors.DownloadError = DownloadError
        patcher = patch.dict(sys.modules, {"yt_dlp.utils": self.errors})
        patcher.start()
        self.addCleanup(patcher.stop)

    def test_first_attempt_has_no_javascript_and_success_stops_there(self):
        client = Mock()
        client.extract_info.return_value = video_data()
        with patch.object(provider, "_youtube_dl", return_value=contextlib.nullcontext(client)) as factory:
            self.assertEqual(provider.resolve_video(VIDEO)["videoId"], VIDEO)
        factory.assert_called_once_with("video")
        client.extract_info.assert_called_once()

    def test_extraction_failure_retries_once_with_javascript(self):
        fast, slow = Mock(), Mock()
        fast.extract_info.side_effect = DownloadError("n challenge")
        slow.extract_info.return_value = video_data()
        with patch.object(provider, "_youtube_dl", side_effect=[
                contextlib.nullcontext(fast), contextlib.nullcontext(slow)]) as factory:
            self.assertEqual(provider.resolve_video(VIDEO)["videoId"], VIDEO)
        self.assertEqual([c.args for c in factory.call_args_list], [("video",), ("video",)])
        self.assertEqual(factory.call_args_list[0].kwargs, {})
        self.assertEqual(factory.call_args_list[1].kwargs, {"javascript_fallback": True})
        slow.extract_info.assert_called_once()

    def test_no_qualifying_formats_retries_once_with_javascript(self):
        fast, slow = Mock(), Mock()
        fast.extract_info.return_value = dict(video_data(), requested_formats=None, url="", vcodec="none")
        slow.extract_info.return_value = video_data()
        with patch.object(provider, "_youtube_dl", side_effect=[
                contextlib.nullcontext(fast), contextlib.nullcontext(slow)]) as factory:
            provider.resolve_video(VIDEO)
        self.assertEqual(factory.call_count, 2)
        self.assertEqual(factory.call_args.kwargs, {"javascript_fallback": True})

    def test_failure_after_fallback_surfaces_and_does_not_loop(self):
        client = Mock()
        client.extract_info.side_effect = DownloadError("gone")
        with patch.object(provider, "_youtube_dl", return_value=contextlib.nullcontext(client)) as factory:
            with self.assertRaises(DownloadError):
                provider.resolve_video(VIDEO)
        self.assertEqual(factory.call_count, 2)

    def test_resolver_options_javascript_only_on_fallback(self):
        built = []
        module = types.ModuleType("yt_dlp")
        module.YoutubeDL = lambda options: built.append(options) or Mock()
        with patch.dict(sys.modules, {"yt_dlp": module}),                 patch.dict(provider.os.environ, {"COLOSSEUM_VINYL_RESOLVER_ARCHIVE": "C:/none.zip"}),                 patch.object(provider, "_resolver_runtime", return_value="qjs.exe") as runtime,                 patch.object(provider, "_SERVER_MODE", False):
            provider._youtube_dl("video")
            self.assertEqual(built[-1]["js_runtimes"], {})
            runtime.assert_not_called()
            provider._youtube_dl("video", javascript_fallback=True)
            self.assertEqual(built[-1]["js_runtimes"], {"quickjs": {"path": "qjs.exe"}})


if __name__ == "__main__":
    unittest.main()
