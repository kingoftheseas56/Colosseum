import contextlib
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


class ResolverAudioTests(unittest.TestCase):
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


if __name__ == "__main__":
    unittest.main()
