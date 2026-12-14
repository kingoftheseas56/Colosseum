import json
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from harness.repo import HarnessError
from harness.runtime import AppRunner
from harness.runtime_review import _observe_shell, review_plan, runtime_review


class RuntimeReviewTests(unittest.TestCase):
    def setUp(self):
        for key in ("GIT_CONFIG_COUNT", "GIT_CONFIG_PARAMETERS", "GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE"):
            if key in os.environ:
                self.addCleanup(os.environ.__setitem__, key, os.environ.pop(key))
        self.temp = TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name).resolve()
        self.git("init", "--quiet")
        self.git("config", "user.name", "Harness test")
        self.git("config", "user.email", "harness-test@example.invalid")
        self.write("qml/Page.qml", "initial")
        self.git("add", ".")
        self.git("commit", "--quiet", "-m", "base")
        self.base = self.git("rev-parse", "HEAD").strip()

    def git(self, *args):
        return subprocess.check_output(["git", *args], cwd=self.root, text=True)

    def write(self, path, text):
        file = self.root / path
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(text, encoding="utf-8")

    def commit(self):
        self.git("add", "-A")
        self.git("commit", "--quiet", "-m", "review")

    def scenario(self, path, expectation="props.visible"):
        self.write("tests/lanista_scenarios/review.json", json.dumps({
            "covers": [path],
            "steps": [{"cmd": "qml-get", "expect": [{"path": expectation, "op": "==", "value": "true"}]}],
        }))

    def test_docs_change_does_not_require_windows(self):
        self.write("native/README.md", "Docs only")
        self.commit()
        with patch("harness.runtime_review.verify_review") as verify:
            status = runtime_review(self.root, self.base, dry_run=False)["status"]
        self.assertEqual(status, "NO_WINDOWS_RUNTIME_CHANGES")
        verify.assert_not_called()

    def test_android_only_paths_skip_windows_but_shared_qml_still_requires_proof(self):
        self.write("qml/+android/Page.qml", "phone-only override")
        self.write("native/platform/android/example.java", "Android-only service")
        self.commit()
        status = runtime_review(self.root, self.base, dry_run=True)["status"]
        self.assertEqual(status, "NO_WINDOWS_RUNTIME_CHANGES")

        self.write("qml/Page.qml", "shared change")
        self.scenario("qml/Page.qml")
        self.commit()
        self.assertEqual(review_plan(self.root, self.base)["paths"], ["qml/Page.qml"])

    def test_coverage_is_exact_and_must_assert_app_state(self):
        self.write("qml/Page.qml", "changed")
        self.scenario("qml/Other.qml")
        self.commit()
        with self.assertRaises(HarnessError) as raised:
            runtime_review(self.root, self.base, dry_run=True)
        self.assertEqual(raised.exception.details["uncoveredPaths"], ["qml/Page.qml"])

        self.scenario("qml/Page.qml", expectation="type")
        self.commit()
        with self.assertRaisesRegex(HarnessError, "assert an observed application state"):
            review_plan(self.root, self.base)

    def test_plan_binds_commit_and_scenario_without_executing(self):
        self.write("qml/Page.qml", "changed")
        self.scenario("qml/Page.qml")
        self.commit()
        with patch("harness.runtime_review.verify_review") as verify:
            plan = runtime_review(self.root, self.base, dry_run=True)
        verify.assert_not_called()
        self.assertEqual(plan["status"], "PLANNED")
        self.assertEqual(plan["head"], self.git("rev-parse", "HEAD").strip())
        self.assertEqual(plan["journeys"][0]["covers"], ["qml/Page.qml"])
        self.assertEqual(len(plan["journeys"][0]["sha256"]), 64)

    def test_rename_out_of_runtime_keeps_old_path_in_scope(self):
        self.git("mv", "qml/Page.qml", "Page-example.txt")
        self.commit()
        self.assertEqual(review_plan(self.root, self.base)["uncoveredPaths"], ["qml/Page.qml"])

    def test_application_api_uses_accepted_profile_tag_and_bound_session(self):
        self.assertRegex(AppRunner(self.root).tag, r"^harness-[0-9a-f]{32}$")
        app = AppRunner(self.root, media_root=self.root / "local-media")
        self.assertRegex(app.tag, r"^playback-[0-9a-f]{32}$")
        app.identity["sessionId"] = "owned-launch"
        with patch.object(app, "ask", return_value={"result": {"world": "Home"}}) as request:
            self.assertEqual(_observe_shell(app, {"world": "Home"}), {"world": "Home"})
        request.assert_called_once_with("app.call", {
            "action": "shell.state", "args": {}, "expectedSessionId": "owned-launch",
        })


if __name__ == "__main__":
    unittest.main()
