"""Runtime check selection and evidence contracts, without launching Colosseum."""
from pathlib import Path
import hashlib
import io
import os
import time
from contextlib import redirect_stderr, redirect_stdout
import json
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from harness import evidence, runtime, verification
from harness.build_tree import validate_app_executable
from harness.repo import HarnessError
from build_fixture import write_cache
from runtime_check import metadata, main


class RuntimeChecks(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.check = self.root / "tests/runtime/check_alpha.py"
        self.check.parent.mkdir(parents=True)
        self.check.write_text('MODE = "desktop"\nDOMAINS = ("page-home",)\n', encoding="utf-8")
        self.runner = self.root / "tools/colosseum-harness/runtime_check.py"
        self.runner.parent.mkdir(parents=True)
        self.runner.touch()
        write_cache(self.root, self.root / "build")
        sandbox_env = patch.dict(os.environ, {"COLOSSEUM_BUILD_DIR": str(self.root / "build"),
                                              "COLOSSEUM_BUILD_CONFIG": ""})
        sandbox_env.start()
        self.addCleanup(sandbox_env.stop)

    def test_metadata_does_not_execute_module(self):
        with self.check.open("a") as f:
            f.write('raise RuntimeError("must not import")\n')
        self.assertEqual(metadata(self.check)["MODE"], "desktop")

    def test_desktop_is_blocked_before_launch(self):
        item = verification.resolve_test(self.root, "alpha")
        self.assertEqual(item["kind"], "runtime")
        self.assertFalse(item["canRun"])
        self.assertIn("--desktop", item["error"]["message"])
        with patch("runtime_check.AppRunner") as runner:
            code = main(["--root", str(self.root), "--check", str(self.check)])
            self.assertEqual(code, 77)
            runner.assert_not_called()

    def test_skip_and_missing_markers_cannot_pass(self):
        item = verification.resolve_test(self.root, "alpha")
        item["canRun"] = True  # simulate a qualified environment
        for code, output, expected in [
            (77, "RUNTIME_CHECK_SKIPPED capability absent", "SKIPPED"),
            (0, "", "INCOMPLETE"),
            (0, "RUNTIME_CHECK_PASSED check_alpha", "INCOMPLETE"),
        ]:
            with self.subTest(expected=expected, output=output):
                fake = subprocess.CompletedProcess(item["argv"], code, output, "")
                with patch.object(verification, "run", return_value=fake):
                    result = verification.execute(self.root, item, False)
                self.assertEqual(result["status"], expected)
                self.assertTrue(result["evidenceFiles"])

    def test_pid_and_sequence_validation(self):
        app = runtime.AppRunner(self.root)
        app.proc = Mock(pid=123)
        app.proc.poll.return_value = None
        with self.assertRaisesRegex(RuntimeError, "before isolation"):
            app.click("anything")

        app._ready = True
        with patch.object(runtime, "_exchange", return_value={"type": "reply", "seq": 1}) as rpc:
            app.ask("ping", {"expectedPid": 999})
            request = json.loads(rpc.call_args.args[2])
            self.assertEqual(request["payload"]["expectedPid"], 123)
            self.assertEqual(rpc.call_args.args[1], 123)
            with self.assertRaisesRegex(RuntimeError, "mismatched"):
                app.ping()

    def test_environment_allowlist(self):
        with self.check.open("a", encoding="utf-8") as f:
            f.write('ENV = {"COLOSSEUM_AUTOMATION_FOCUS_SEAMS": "1"}\\n'.replace("\\n", "\n"))
        self.assertEqual(metadata(self.check)["ENV"], {"COLOSSEUM_AUTOMATION_FOCUS_SEAMS": "1"})
        for value in [
            {"COLOSSEUM_LANISTA_PIPE": "foreign"},
            {"QT_QPA_PLATFORM": "windows"},
            {"COLOSSEUM_AUTOMATION_FOCUS_SEAMS": "yes"},
            {"COLOSSEUM_AUTOMATION_FOCUS_SEAMS": ["1"]},
        ]:
            with self.subTest(value=value):
                self.check.write_text('MODE = "offscreen"\nDOMAINS = ("page-home",)\nENV = ' + repr(value), encoding="utf-8")
                with self.assertRaises(ValueError):
                    metadata(self.check)

    def test_startup_ping_retries_and_deadline(self):
        app = runtime.AppRunner(self.root)
        app.proc = Mock()
        app.proc.poll.return_value = None
        with patch.object(app, "ping", side_effect=[TimeoutError(), TimeoutError(), {"pid": 1}]) as ping, \
             patch.object(runtime.time, "monotonic", side_effect=[0, .1, .2, .3, .4]), \
             patch.object(runtime.time, "sleep"):
            self.assertEqual(app._await_ping(1), {"pid": 1})
            self.assertEqual(ping.call_count, 3)
        with patch.object(app, "ping", side_effect=TimeoutError()), \
             patch.object(runtime.time, "monotonic", side_effect=[0, .1, .5, .7, 1.1]), \
             patch.object(runtime.time, "sleep"):
            with self.assertRaisesRegex(TimeoutError, "did not become ready"):
                app._await_ping(1)
        with patch.object(app, "ping", side_effect=RuntimeError("foreign pipe owner")) as ping:
            with self.assertRaisesRegex(RuntimeError, "foreign"):
                app._await_ping(time.monotonic() + 1)
            self.assertEqual(ping.call_count, 1)

    def test_build_manifest_fingerprint(self):
        qml = self.root / "qml"
        qml.mkdir()
        (qml / "Main.qml").write_bytes(b"main\r\n")
        (qml / "A.qml").write_bytes(b"a\n")
        exe = self.root / "build" / "colosseum.exe"
        exe.write_bytes(b"fake executable")
        material = "".join(f"{name}\n{hashlib.sha256((qml / name).read_bytes()).hexdigest()}\n"
                           for name in ("A.qml", "Main.qml"))
        fingerprint = hashlib.sha256(material.encode()).hexdigest()
        manifest = exe.parent / "qml-build.manifest"
        manifest.write_bytes(f"schema=1\nqmlTreeSha256={fingerprint}\n".encode())
        self.assertEqual(runtime.build_binding(self.root, exe)["qmlTreeSha256"], fingerprint)
        (qml / "Main.qml").write_bytes(b"changed")
        with self.assertRaisesRegex(runtime.RuntimeUnavailable, "build/QML mismatch"):
            runtime.build_binding(self.root, exe)
        if os.name == "nt":
            with patch.object(runtime, "OwnedProcess") as launch:
                with self.assertRaisesRegex(runtime.RuntimeUnavailable, "build/QML mismatch"):
                    with runtime.AppRunner(self.root, build_dir=exe.parent):
                        self.fail("unexpected launch")
                launch.assert_not_called()

    def test_cleanup_retries_locked_profile(self):
        path = self.root / "profile"
        path.mkdir()
        app = runtime.AppRunner(self.root)
        app.profile_roots = [path]
        app.proc = Mock(pid=123)
        remove = runtime.shutil.rmtree
        attempts = []
        def locked_then_remove(target):
            attempts.append(target)
            if len(attempts) < 3:
                raise PermissionError("locked")
            remove(target)
        with patch.object(runtime.shutil, "rmtree", side_effect=locked_then_remove), \
             patch.object(runtime.time, "sleep"), redirect_stdout(io.StringIO()) as output:
            app.close()
        app.proc.stop.assert_called_once()
        self.assertEqual(attempts, [path] * 3)
        self.assertFalse(path.exists())
        self.assertIn("RUNTIME_TEARDOWN pid=123 exited=true profiles_removed=true", output.getvalue())

    def test_cleanup_error_preserves_primary_and_prevents_pass(self):
        path = self.root / "retained"
        path.mkdir()
        for primary in [TimeoutError("startup"), runtime.RuntimeUnavailable("missing feature"), None]:
            with self.subTest(primary=primary):
                app = runtime.AppRunner(self.root)
                app.profile_roots = [path]
                app.proc = Mock(pid=123)
                with patch.object(runtime, "_retry_cleanup", side_effect=PermissionError("locked")), \
                     redirect_stdout(io.StringIO()) as out, redirect_stderr(io.StringIO()) as err:
                    if primary is None or isinstance(primary, runtime.RuntimeUnavailable):
                        with self.assertRaisesRegex(RuntimeError, "Incomplete runtime teardown"):
                            app.close(primary)
                    else:
                        app.close(primary)
                        self.assertIn("retained", primary.__notes__[0])
                    self.assertNotIn("profiles_removed=true", out.getvalue())
                    self.assertIn("RUNTIME_TEARDOWN_INCOMPLETE", err.getvalue())
                    self.assertTrue(path.exists())

    def test_failed_process_stop_retains_profiles(self):
        path = self.root / "retained"
        path.mkdir()
        app = runtime.AppRunner(self.root)
        app.profile_roots = [path]
        app.proc = Mock(pid=123)
        app.proc.stop.side_effect = TimeoutError("job active")
        with redirect_stderr(io.StringIO()), self.assertRaisesRegex(RuntimeError, "process tree"):
            app.close()
        self.assertTrue(path.exists())

    @unittest.skipUnless(os.name == "nt", "Windows job fixture")
    def test_real_owned_process_tree_teardown(self):
        import _winapi
        from harness.runtime_process import OwnedProcess
        child_pid_file = self.root / "child.pid"
        body = ("import subprocess, sys, time; from pathlib import Path; "
                "child = subprocess.Popen([sys.executable, '-c', 'import time; time.sleep(60)']); "
                "Path(sys.argv[1]).write_text(str(child.pid)); time.sleep(60)")
        with tempfile.TemporaryFile() as log:
            proc = OwnedProcess([sys.executable, "-c", body, str(child_pid_file)],
                                cwd=self.root, env=os.environ.copy(), log=log)
            child_handle = None
            try:
                deadline = time.monotonic() + 10
                while not child_pid_file.exists() and time.monotonic() < deadline:
                    self.assertIsNone(proc.poll())
                    time.sleep(.05)
                child_handle = _winapi.OpenProcess(0x100000, False, int(child_pid_file.read_text()))
                self.assertGreaterEqual(proc.active(), 2)
                proc.stop()
                self.assertIsNotNone(proc.poll())
                self.assertEqual(_winapi.WaitForSingleObject(child_handle, 5000), 0)
            finally:
                if child_handle is not None:
                    _winapi.CloseHandle(child_handle)
                proc.stop()

    def test_runtime_evidence_requires_identity_and_exact_teardown(self):
        item = verification.resolve_test(self.root, "alpha")
        item["canRun"] = True
        exe = Path(item["registration"]["exe"])
        exe.write_bytes(b"exe")
        manifest = exe.parent / "qml-build.manifest"
        manifest.write_bytes(("schema=1\nqmlTreeSha256=" + "a"*64 + "\n").encode())
        tag = "harness-" + "a"*32
        cache = Path(item["registration"]["cmakeCache"])
        identity = {"pid": 321, "exe": str(exe), "exeSha256": hashlib.sha256(exe.read_bytes()).hexdigest(),
                    "cmakeCacheSha256": hashlib.sha256(cache.read_bytes()).hexdigest(),
                    "qmlManifestSha256": hashlib.sha256(manifest.read_bytes()).hexdigest(),
                    "qmlTreeSha256": "a"*64, "mode": "desktop", "focusSeams": "0", "tag": tag,
                    "pipe": "ColosseumLanista-" + tag, "appDataRoot": "profile", "cacheRoot": "cache"}
        for session, pid, expected in [(identity, 321, "PASSED"), (identity, 322, "INCOMPLETE"),
                                        ({**identity, "exeSha256": "b"*64}, 321, "INCOMPLETE")]:
            output = ("RUNTIME_SESSION " + json.dumps(session) + "\n"
                      + f"RUNTIME_TEARDOWN pid={pid} exited=true profiles_removed=true\n"
                      + "RUNTIME_CHECK_PASSED check_alpha\n")
            fake = subprocess.CompletedProcess(item["argv"], 0, output, "")
            with patch.object(verification, "run", return_value=fake):
                self.assertEqual(verification.execute(self.root, item, False)["status"], expected)

    def test_runtime_receipt_without_input_list_returns_a_blocker(self):
        selector = "check_alpha"
        root = str(self.root)
        binding = {"selector": selector, "kind": "runtime", "executionRoot": root, "inputSource": None}
        receipt = {"repo": {"root": root}, "verificationSnapshot": {"checkBindings": [binding]}}
        actual = {"selector": selector, "executionRoot": root, "inputSource": None}
        blockers = evidence._check_binding_blockers(actual, receipt)
        self.assertIn("RUN_CHECK_BUILD_MISMATCH", {blocker["code"] for blocker in blockers})

    def test_developer_build_rejects_stale_consumer_executable(self):
        build = self.root / "build"
        cache = build / "CMakeCache.txt"
        with cache.open("a", encoding="utf-8") as stream:
            stream.write("COLOSSEUM_DEVELOPER_EDITION:BOOL=ON\n")
        developer = build / "colosseum-developer.exe"
        consumer = build / "colosseum.exe"
        developer.touch()
        consumer.touch()

        item = verification.resolve_test(self.root, "alpha")
        self.assertEqual(Path(item["registration"]["exe"]), developer)
        self.assertEqual(runtime.executable(self.root), developer)
        self.assertEqual(validate_app_executable(self.root, developer).directory, build)
        with self.assertRaises(HarnessError):
            validate_app_executable(self.root, consumer)

    def test_build_override(self):
        item = verification.resolve_test(self.root, "alpha")
        write_cache(self.root, self.root / "other")
        item = verification.configure_runtime(self.root, item, build_dir="other", desktop=True)
        self.assertEqual(Path(item["registration"]["exe"]), self.root / "other/colosseum.exe")
        self.assertIn("--desktop", item["argv"])
        verification.configure_runtime(self.root, item)
        self.assertNotIn("--desktop", item["argv"])


if __name__ == "__main__":
    unittest.main()
