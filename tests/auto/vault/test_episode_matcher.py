import json
import subprocess
import sys
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[3] / "scripts" / "vault" / "match_episodes.py"
sys.path.insert(0, str(SCRIPT.parent))
from match_episodes import match_episodes


def show(name, entries):
    return {"name": name, "id": "tt1", "videos": [
        {"id": f"tt1:{s}:{n}", "season": s, "episode": n, "name": title,
         "released": f"2020-01-{day:02}T00:00:00.000Z"}
        for s, n, title, day in entries
    ]}


def match(filenames, catalogue):
    paths = [Path(name) for name in filenames]
    decisions = match_episodes(paths, catalogue)
    return [decisions[path][0] for path in paths]


class EpisodeMatchingTests(unittest.TestCase):
    def setUp(self):
        self.catalogue = show("Example Show", [
            (0, 1, "The Special", 10), (1, 1, "Departure", 1), (1, 2, "Test of Tests", 2),
            (2, 1, "Dawn", 3), (2, 2, "Rain", 4), (2, 3, "River", 5), (2, 4, "Reunion", 6),
        ])

    def test_reads_show_name_after_slot(self):
        local = ["Example Show/Season 1/S01E01 Example Show - Departure.avi"]
        self.assertEqual(match(local, self.catalogue), ["tt1:1:1"])

    def test_preserves_title_with_number_and_release_tag(self):
        local = ["Example Show/Season 1/1x02 - Test of Tests[ripper].avi"]
        self.assertEqual(match(local, self.catalogue), ["tt1:1:2"])

    def test_corroborated_series_wide_numbers_use_title_in_that_season(self):
        folder = "Example Show/Season 2/"
        self.assertEqual(match([
            folder + "S2E3 Example Show - Reunion.avi",
            folder + "S2E5 Example Show - Rain.avi",
            folder + "S2E6 Example Show - Dawn.avi",
            folder + "S2E4 Example Show - The Wrong Title.avi",
        ], self.catalogue), ["tt1:2:4", "tt1:2:2", "tt1:2:1", None])

    def test_one_conflict_cannot_override_a_valid_slot(self):
        self.assertEqual(match(["Example Show/Season 2/S2E3 - Reunion.avi"], self.catalogue), [None])

    def test_mixed_numbering_cannot_override_a_valid_slot(self):
        folder = "Example Show/Season 2/"
        self.assertEqual(match([
            folder + "S2E1 - Dawn.avi", folder + "S2E3 - Reunion.avi",
            folder + "S2E5 - Rain.avi", folder + "S2E6 - River.avi",
        ], self.catalogue), ["tt1:2:1", None, None, None])

    def test_full_series_numbering_crosses_catalogue_boundary_and_ignores_specials(self):
        paths = [f"Example Show/Arc {(n + 2) // 3}/Example Show {n}.mkv" for n in range(1, 7)]
        self.assertEqual(match(paths, self.catalogue), [
            "tt1:1:1", "tt1:1:2", "tt1:2:1", "tt1:2:2", "tt1:2:3", "tt1:2:4",
        ])

    def test_partial_or_duplicate_numbers_do_not_prove_a_continuous_sequence(self):
        paths = [f"Example Show/Arc 1/Example Show {n}.mkv" for n in range(1, 7)]
        self.assertEqual(match(paths[:-1], self.catalogue), [None] * 5)
        self.assertEqual(match(paths + ["Example Show/Arc 2/Example Show 3.mkv"], self.catalogue), [None] * 7)

    def test_catalogue_with_out_of_order_release_dates_cannot_prove_absolute_numbering(self):
        self.catalogue["videos"][3]["released"] = "2020-01-09T00:00:00.000Z"
        paths = [f"Example Show/Example Show {n}.mkv" for n in range(1, 7)]
        self.assertEqual(match(paths, self.catalogue), [None] * 6)

    def test_matching_slot_with_wrong_show_or_multi_episode_stays_local(self):
        self.assertEqual(match([
            "Example Show/Season 1/Other Show S01E01 - Departure.avi",
            "Example Show/Season 1/S01E01E02.avi",
            "Example Show/Season 1/S01E01-S01E02 Departure.avi",
        ], self.catalogue), [None, None, None])

    def test_title_only_matching_and_specials_still_work(self):
        self.assertEqual(match([
            "Example Show/Season 1/02. Departure.avi",
            "Example Show/Episodes/Episode 4.5 - The Special (OVA).mp4",
        ], self.catalogue), ["tt1:1:1", "tt1:0:1"])


    def test_worker_preserves_path_order_and_reports_uncertain_files(self):
        payload = {"paths": [
            "Example Show/Season 1/S01E02 - Test of Tests.avi",
            "Example Show/Season 1/S01E01 - Unrelated Title.avi",
            "Example Show/Season 2/S02E01 - Dawn.avi",
        ], "series": self.catalogue}
        result = subprocess.run([sys.executable, "-I", "-B", "-X", "utf8", str(SCRIPT)],
                                input=json.dumps(payload).encode(), capture_output=True, check=True)
        self.assertEqual(json.loads(result.stdout), ["tt1:1:2", None, "tt1:2:1"])


if __name__ == "__main__":
    unittest.main()
