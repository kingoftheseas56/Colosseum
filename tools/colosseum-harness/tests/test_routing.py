import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from harness import routing, verification


class RoutingTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.path = self.root / "test_probe.py"
        self.path.write_text("print('local')\n")
        self.item = dict(kind="script", path=self.path.name, selectedTests=[self.path.name],
                         argv=[sys.executable, str(self.path)])
        self.config = self.root / "worker.json"
        self.config.write_text(json.dumps(dict(root=str(self.root), alias="fixture",
            identity=["worker", "tester"], scripts={self.path.name: {
                "inputs": [], "sha256": hashlib.sha256(self.path.read_bytes()).hexdigest()}})))
        self.enterContext(patch.object(routing, "CONFIG", self.config))
        self.enterContext(patch.dict(os.environ, COLOSSEUM_LOCAL_ONLY="0"))
        self.enterContext(patch.object(routing, "capacity", return_value={"availableMiB": 2000, "cpuPercent": 15}))

    def test_dry_run_and_changed_script_stay_local(self):
        with patch.object(routing, "dispatch") as dispatch:
            self.assertFalse(verification.execute(self.root, self.item, True)["executed"])
            self.path.write_text("print('changed')\n")
            result = verification.execute(self.root, self.item, False)
            self.assertEqual(result["stdout"].strip(), "changed")
            dispatch.assert_not_called()

    def test_unavailable_worker_runs_locally(self):
        original = subprocess.run

        def offline(argv, **kwargs):
            if argv[0] == "ssh":
                return subprocess.CompletedProcess(argv, 255, b"", b"ssh: connect to host fixture: timed out")
            return original(argv, **kwargs)

        with patch.object(subprocess, "run", side_effect=offline):
            result = verification.execute(self.root, self.item, False)
        self.assertEqual(result["routing"]["destination"], "local")
        self.assertEqual(result["stdout"].strip(), "local")

    def test_remote_failure_preserved(self):
        receipt = dict(host="worker", exitCode=7, stdout="remote", stderr="failure")
        with patch.object(subprocess, "run", return_value=subprocess.CompletedProcess(
                [], 0, b"START\n" + json.dumps(receipt).encode(), b"")):
            result = verification.execute(self.root, self.item, False)
        self.assertEqual(result["status"], "FAILED")
        self.assertEqual(result["exitCode"], 7)
        self.assertEqual(result["routing"]["destination"], "fixture")

    def test_ambiguous_disconnect_never_replays(self):
        with patch.object(subprocess, "run", return_value=subprocess.CompletedProcess(
                [], 255, b"START\n", b"connection lost")) as runner:
            result = verification.execute(self.root, self.item, False)
        self.assertEqual(result["status"], "ERROR")
        self.assertEqual(runner.call_count, 1)

    def test_reject_outside_snapshot(self):
        with self.assertRaises(ValueError):
            routing.snapshot(self.root, self.path.name, {"inputs": ["../outside"]})


if __name__ == "__main__":
    unittest.main()
