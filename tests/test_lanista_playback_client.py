"""Focused client checks with a fake process and an actual Lanista-shaped reply."""

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "native" / "tools"))
import lanista_playback as playback


class LanistaPlaybackClientTest(unittest.TestCase):
    def setUp(self):
        self.root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.exe = self.root / "colosseum"
        self.exe.touch()
        self.lanista = self.root / "lanista"
        self.lanista.touch()
        self.media_root = self.root / "media"
        self.media_root.mkdir()
        self.video = self.media_root / "test video.mp4"
        self.video.touch()
        self.player = playback.LanistaPlayback(exe=self.exe, lanista=self.lanista,
                                              media_root=self.media_root)
        self.process = Mock(pid=42)
        self.process.poll.return_value = None
        self.launch = self.enterContext(patch.object(playback.subprocess, "Popen", return_value=self.process))
        self.wire = self.enterContext(patch.object(playback.subprocess, "run"))

    @staticmethod
    def reply(args, **body):
        return subprocess.CompletedProcess(args, 0, json.dumps({"type": "reply", "seq": 1, **body}), "")

    def test_context_binds_commands_to_the_isolated_process_and_tears_it_down(self):
        open_attempts = 0

        def run(args, **_kwargs):
            nonlocal open_attempts
            pipe = args[2]
            self.assertEqual(pipe, self.player.pipe)
            command = args[5]
            if command == "ping":
                return self.reply(args, pid=42, sessionId="process-1", pipe=pipe)
            self.assertEqual(args[6:8], ["expectedPid=42", "expectedSessionId=process-1"])
            tag = self.launch.call_args.kwargs["env"]["COLOSSEUM_APPDATA_TAG"]
            if command == "get-state":
                marker = self.root / f"Colosseum-dltest-{tag}"
                return self.reply(args, appDataRoot=str(marker), cacheRoot=str(marker / "cache"))
            if command == "playback.commands":
                return self.reply(args, enabled=True)
            if command == "playback.open":
                self.assertEqual(args[8:], [f"path={self.video.resolve()}"])
                open_attempts += 1
                if open_attempts == 1:
                    return subprocess.CompletedProcess(args, 1, json.dumps({
                        "type": "error", "seq": 1, "code": "APP_NOT_READY",
                    }), "")
                return self.reply(args, accepted=True, sessionId="video-1")
            self.assertEqual(command, "playback.seek")
            self.assertEqual(args[8:], ["sessionId=video-1", "seconds=8.0"])
            return self.reply(args, accepted=True)

        self.wire.side_effect = run
        with self.player as player:
            env = self.launch.call_args.kwargs["env"]
            self.assertRegex(env["COLOSSEUM_APPDATA_TAG"], r"^playback-[a-f0-9]{32}$")
            self.assertEqual(env["COLOSSEUM_LANISTA_PIPE"], f"ColosseumLanista-{env['COLOSSEUM_APPDATA_TAG']}")
            self.assertEqual(env["COLOSSEUM_LANISTA_DRIVE"], "1")
            self.assertEqual(env["COLOSSEUM_PLAYBACK_MEDIA_ROOT"], str(self.media_root.resolve()))
            opened = player.open(self.video)
            self.assertEqual(opened, {"accepted": True, "sessionId": "video-1"})
            self.assertEqual(player.seek(opened["sessionId"], 8), {"accepted": True})
            with self.assertRaises(ValueError):
                player.open(self.exe)
        self.assertEqual(open_attempts, 2)
        self.process.terminate.assert_called_once_with()
        self.process.wait.assert_called_once_with(timeout=5)

    def test_slow_boot_retries_ping_on_the_same_process(self):
        self.player._process = self.process
        self.player.pipe = "isolated-test"
        timeout = playback.LanistaError("TIMEOUT", "cold boot")
        ping = {"pid": 42, "pipe": self.player.pipe}
        with patch.object(playback, "_request", side_effect=[timeout, timeout, ping]) as request, \
                patch.object(playback.time, "monotonic", side_effect=[0, 15, 31]), \
                patch.object(playback.time, "sleep"):
            self.assertEqual(self.player._wait_for_ping(), ping)
        self.assertEqual([call.args[1:] for call in request.call_args_list],
                         [("isolated-test", "ping")] * 3)
        self.launch.assert_not_called()

    def test_context_refuses_a_pipe_owned_by_another_process(self):
        self.wire.side_effect = lambda args, **_: self.reply(args, pid=99, sessionId="foreign", pipe=args[2])
        with self.assertRaisesRegex(playback.LanistaError, "IDENTITY_MISMATCH"):
            with self.player:
                self.fail("a foreign process must not become usable")
        self.assertEqual(self.wire.call_count, 1)
        self.process.terminate.assert_called_once_with()

    def test_source_qml_requires_a_build_cache(self):
        with self.assertRaisesRegex(ValueError, "Cannot verify source checkout"):
            playback._runtime_env(self.exe, self.root / "qml" / "Main.qml")

    def test_source_qml_refuses_a_build_configured_for_another_checkout(self):
        qml = self.root / "qml" / "Main.qml"
        (self.root / "CMakeCache.txt").write_text(
            f"CMAKE_HOME_DIRECTORY:INTERNAL={self.root / 'other' / 'native'}\n", encoding="utf-8",
        )
        with self.assertRaisesRegex(ValueError, "configured for a different checkout"):
            playback._runtime_env(self.exe, qml)


@unittest.skipUnless(os.name == "nt", "test profiles use the Windows AppData layout")
class ProfileCleanupTest(unittest.TestCase):
    def setUp(self):
        self.root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.enterContext(patch.dict(os.environ, APPDATA=str(self.root / "Roaming"),
                                     LOCALAPPDATA=str(self.root / "Local")))

    def make_profile(self, tag):
        roots = playback.profile_roots(tag)
        for root in roots:
            (root / "cache").mkdir(parents=True)
            (root / "cache" / "file").touch()
        return roots

    def test_removes_only_the_named_profile_and_never_follows_a_junction(self):
        ours, saved = self.make_profile("run"), self.make_profile("run-saved")
        outside = self.root / "outside"
        outside.mkdir()
        (outside / "library.json").touch()
        subprocess.run(["cmd", "/c", "mklink", "/J", str(ours[0] / "link"), str(outside)],
                       check=True, capture_output=True)
        playback.remove_profile("run")
        self.assertFalse(any(root.exists() for root in ours))
        self.assertTrue(all((root / "cache" / "file").exists() for root in saved))
        self.assertTrue((outside / "library.json").exists())

    def test_refuses_a_tag_that_is_a_path(self):
        for tag in ("x/../../Colosseum", "x\\..\\Colosseum"):
            with self.assertRaises(ValueError):
                playback.remove_profile(tag)

    def test_leaving_the_context_removes_the_profile_unless_kept(self):
        for keep in (False, True):
            exe = self.root / "colosseum"
            exe.touch()
            (self.root / "lanista").touch()
            player = playback.LanistaPlayback(exe=exe, lanista=self.root / "lanista",
                                              media_root=self.root, keep_profile=keep)
            player._process = Mock(poll=Mock(return_value=0))
            player._tag = f"playback-{keep}"
            roots = self.make_profile(player._tag)
            player.__exit__(None, None, None)
            self.assertEqual([root.exists() for root in roots], [keep, keep])


if __name__ == "__main__":
    unittest.main()
