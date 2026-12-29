"""Proven results reach the agent, stay scoped, and never block a consultation."""
from contextlib import redirect_stdout
from io import StringIO
import json
from pathlib import Path
import sys
import tempfile
import unittest

HARNESS = Path(__file__).resolve().parents[1]
ROOT = HARNESS.parents[1]
sys.path.insert(0, str(HARNESS))
from harness.context import context_for_task
from harness.intelligence import load_map, map_entries
from harness.proven import RESULTS_FILE, load_proven, print_proven, proven_for
from harness.task_view import compact_task_context
from fnmatch import fnmatchcase

MAP = str(HARNESS / "intelligence/colosseum-map.json")


class ProvenTests(unittest.TestCase):
    def consult(self, path):
        return context_for_task(ROOT, MAP, "Change this area", [path])

    def test_shipped_record_is_valid_and_every_domain_exists(self):
        known = [entry["id"] for _source, entry in map_entries(load_map(MAP)[1])]
        for entry in load_proven(ROOT / RESULTS_FILE):
            for pattern in entry["domains"]:
                self.assertTrue(any(fnmatchcase(name, pattern) for name in known), pattern)

    def test_feria_task_is_told_prime_already_played(self):
        found = {item["id"] for item in self.consult("qml/feria/FeriaWorld.qml")["provenResults"]}
        self.assertLessEqual({"feria-prime-netflix-playback", "feria-h264-aac-private-qt"}, found)

    def test_unrelated_task_is_not_told(self):
        found = self.consult("qml/MangaReader.qml")["provenResults"]
        self.assertFalse([item for item in found if item["id"].startswith("feria-")])

    def test_compact_view_and_text_keep_claim_and_limits(self):
        data = self.consult("qml/feria/FeriaWorld.qml")
        payload = {"ok": True, "command": "context-for-task", "repo": {"root": str(ROOT)}, "data": data}
        compact = compact_task_context(payload, source_evidence={}, check_evidence={})
        self.assertEqual(compact["data"]["provenResults"], data["provenResults"])
        output = StringIO()
        with redirect_stdout(output):
            print_proven(data["provenResults"])
        self.assertIn("Prime Video and Netflix", output.getvalue())
        self.assertIn("not proven: Any packaged release", output.getvalue())

    def test_bad_record_warns_without_raising(self):
        good = load_proven(ROOT / RESULTS_FILE)[0]
        cases = ["{", "{}", json.dumps([{**good, "notProven": ""}]), json.dumps([good, good]),
                 json.dumps([{**good, "date": "yesterday"}]), json.dumps(["text"])]
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            self.assertEqual(proven_for(root, ["feria-world"]), ([], None))
            path = root / RESULTS_FILE
            path.parent.mkdir(parents=True)
            for text in cases:
                path.write_text(text, encoding="utf-8")
                entries, problem = proven_for(root, ["feria-world"])
                self.assertEqual(entries, [])
                self.assertIn("cannot be read", problem, text)


if __name__ == "__main__":
    unittest.main()
