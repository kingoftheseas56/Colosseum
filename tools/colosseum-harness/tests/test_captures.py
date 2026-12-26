"""Saved-capture lookup over synthetic bundles; the application is not launched."""
from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from harness.captures import inspect_capture
from harness.repo import HarnessError

ID = "aaaaaaaa-1111-4aaa-8aaa-aaaaaaaaaaaa"


def element(component, x, y, width, height):
    return {"component": component, "objectName": "", "sourceFile": f"qml/{component}.qml", "enabled": True,
            "source": {"declarationLine": 7, "status": "resolved"},
            "rect": {"x": x, "y": y, "width": width, "height": height}}


class CaptureTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name) / "repo"
        self.folder = Path(directory.name) / "shots"
        (self.root / "qml").mkdir(parents=True)
        (self.root / "qml/Card.qml").write_bytes(b"Item {\r\n}\r\n")
        (self.root / "qml/Page.qml").write_bytes(b"new")
        environment = patch.dict(os.environ, {"COLOSSEUM_CAPTURE_DIR": str(self.folder)})
        environment.start()
        self.addCleanup(environment.stop)
        self.evidence = {
            "captureId": ID, "kind": "screenshot", "artifacts": [{"path": "labeled.png", "role": "labeled"}],
            "build": {"revision": "b" * 40, "sourceFiles": {
                "qml/Card.qml": hashlib.sha256(b"Item {\n}\n").hexdigest(),
                "qml/Page.qml": hashlib.sha256(b"old").hexdigest()}},
            "context": {"world": "Biblio", "surface": "Biblio", "shellEscape": {"bookActive": True, "playerOpen": False}},
            "image": {"width": 1920, "height": 1008},
            "scene": {"window": {"width": 1280, "height": 672}, "elements": [
                element("Page", 0, 0, 1280, 672), element("Card", 100, 100, 50, 50)]}}

    def save(self, name, split):
        folder = self.folder / name
        folder.mkdir(parents=True)
        raw = json.dumps(self.evidence).encode()
        if split:
            (folder / "evidence.json").write_bytes(raw)
            raw = json.dumps({"captureId": ID, "evidence": {
                "path": "evidence.json", "sha256": hashlib.sha256(raw).hexdigest()}}).encode()
        (folder / "capture.json").write_bytes(raw)
        return folder

    def test_old_and_new_layouts_answer_the_same(self):
        self.save(f"2026-{ID}", split=False)
        old = inspect_capture(self.root, ID[:8], at="180,180", source="qml/")
        self.save("2027-bbbb", split=True)
        new = inspect_capture(self.root, "bbbb", at="180,180", source="qml/")
        for row in (old, new):
            row.pop("folder"), row.pop("look")
        self.assertEqual(old, new)

    def test_point_uses_screenshot_pixels_and_lists_the_smallest_first(self):
        self.save("x", split=True)
        found = inspect_capture(self.root, "latest", at="180,180")["matches"]["elements"]
        self.assertEqual([item["component"] for item in found], ["Card", "Page"])
        self.assertEqual(found[0]["source"], "qml/Card.qml:7")
        found = inspect_capture(self.root, "latest", at="100,100")["matches"]["elements"]
        self.assertEqual([item["component"] for item in found], ["Page"])

    def test_hidden_parts_come_last_and_say_so(self):
        self.evidence["scene"]["occlusion"] = "opaque-rectangles"
        self.evidence["scene"]["elements"][1]["occlusion"] = "covered"
        self.save("x", split=True)
        found = inspect_capture(self.root, "x", at="180,180")["matches"]["elements"]
        self.assertEqual([(item["component"], item["covered"]) for item in found], [("Page", False), ("Card", True)])

    def test_source_reports_changes_and_ignores_line_endings(self):
        self.save("x", split=True)
        rows = inspect_capture(self.root, "x", source="qml/")["source"]["files"]
        self.assertEqual([row["now"] for row in rows], ["same as in the capture", "changed since the capture"])

    def test_context_keeps_only_active_state(self):
        self.save("x", split=True)
        self.assertEqual(inspect_capture(self.root, "x")["active"], {"bookActive": True})

    def test_changed_evidence_and_unclear_ids_are_refused(self):
        folder = self.save("one-a", split=True)
        (folder / "evidence.json").write_text("{}", encoding="utf-8")
        with self.assertRaisesRegex(HarnessError, "no longer matches"):
            inspect_capture(self.root, "one-a")
        self.save("one-b", split=True)
        with self.assertRaisesRegex(HarnessError, "2 captures match"):
            inspect_capture(self.root, "one")
        with self.assertRaisesRegex(HarnessError, "No capture matches"):
            inspect_capture(self.root, "absent")

    def test_any_file_of_a_video_capture_finds_it(self):
        self.folder.mkdir()
        self.evidence["kind"] = "video"
        for name in ("clip.mp4", "clip.mp4.diary.txt"):
            (self.folder / name).write_text("x", encoding="utf-8")
        (self.folder / "clip.mp4.capture.json").write_text(json.dumps(self.evidence), encoding="utf-8")
        for name in ("clip.mp4", "clip.mp4.diary.txt"):
            self.assertEqual(inspect_capture(self.root, str(self.folder / name))["captureId"], ID)


if __name__ == "__main__":
    unittest.main()
