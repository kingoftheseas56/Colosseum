import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools/developer-edition"))
import mpv_runtime as mpv
import package_windows as package


class WindowsMpvRuntime(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.build = self.root / "build"
        self.build.mkdir()
        exe = self.build / "colosseum-developer.exe"
        exe.touch()
        self.process = {"exe": str(exe), "modules": []}
        self.cache = {}
        self.pins = self.root / "pins.json"
        self.hashes = {}
        for name, key in mpv.DLLS.items():
            prefix = self.root / key
            self.cache[key + ":PATH"] = str(prefix)
            dll = prefix / "bin" / name
            dll.parent.mkdir(parents=True)
            dll.write_bytes(name.encode())
            self.process["modules"].append(str(dll))
            (self.root / name).write_bytes(dll.read_bytes())
            self.hashes[name] = mpv.digest(dll)
        self.pins.write_text(json.dumps(self.hashes))

    def test_matching_modules_and_package(self):
        mpv.parity(self.build, self.root, self.process)
        sources, pins = mpv.package_inputs(self.cache, self.pins)
        self.assertEqual(list(map(str, sources.values())), self.process["modules"])
        self.assertEqual(pins, self.hashes)

    def test_live_package_uses_only_pinned_loaded_pair(self):
        name = "libmpv-2.dll"
        sdk = Path(self.process["modules"][0])
        local = self.build / name
        local.write_bytes(b"custom")
        self.process["modules"][0] = str(local)
        with self.assertRaisesRegex(ValueError, "mismatch"):
            mpv.package_inputs(self.cache, self.pins, build=self.build, process=self.process)
        self.pins.write_text(json.dumps(self.hashes | {name: mpv.digest(local)}))
        sources, pins = mpv.package_inputs(self.cache, self.pins, build=self.build, process=self.process)
        sdk.with_name("extra.dll").touch()
        stage = self.root / "live"
        stage.mkdir()
        package.stage_mpv(self.cache, stage, sources, pins)
        self.assertEqual({p.name: mpv.digest(p) for p in stage.iterdir()}, pins)
        mpv.parity(self.build, stage, self.process)
        default = self.root / "default"
        default.mkdir()
        package.stage_mpv(self.cache, default, {}, {})
        self.assertTrue((default / "extra.dll").exists())
        self.assertEqual(mpv.digest(default / name), self.hashes[name])
        local.write_bytes(b"changed after check")
        with self.assertRaisesRegex(ValueError, "mismatch"):
            package.stage_mpv(self.cache, stage, sources, pins)

    def test_live_package_requires_pins_before_inspection(self):
        with patch.object(sys, "argv", ["package_windows.py", "out", "--ffmpeg", "tools",
                                        "--mpv-from-pid", "123"]), patch.object(package, "loaded_paths") as inspect:
            with self.assertRaises(SystemExit) as error:
                package.main()
            self.assertEqual(error.exception.code, 2)
            inspect.assert_not_called()

    def test_live_package_rejects_shadow(self):
        (self.build / "MpvQt.dll").write_bytes(b"other")
        with self.assertRaisesRegex(ValueError, "mismatch"):
            mpv.package_inputs(self.cache, self.pins, build=self.build, process=self.process)

    def test_shadowing_next_launch(self):
        (self.build / "libmpv-2.dll").write_bytes(b"custom")
        with self.assertRaisesRegex(ValueError, "mismatch"):
            mpv.parity(self.build, self.root, self.process)

    def test_loaded_module_wins_over_path(self):
        Path(self.process["modules"][1]).write_bytes(b"stock")
        with self.assertRaisesRegex(ValueError, "MpvQt"):
            mpv.parity(self.build, self.root, self.process)
        with self.assertRaisesRegex(ValueError, "MpvQt"):
            mpv.package_inputs(self.cache, self.pins)

    def test_wrong_process_or_ambiguous_modules(self):
        modules = self.process["modules"]
        for change in ({"exe": modules[0]}, {"modules": modules[:1]},
                       {"modules": modules + modules}):
            with self.assertRaises(ValueError):
                mpv.parity(self.build, self.root, self.process | change)

    def test_missing_reference(self):
        (self.root / "MpvQt.dll").unlink()
        with self.assertRaises(FileNotFoundError):
            mpv.parity(self.build, self.root, self.process)

    def test_incomplete_or_unapproved_pins(self):
        for value in ([], {}, {"libmpv-2.dll": "invalid"}, self.hashes | {"libmpv-2.dll": "0" * 64}):
            self.pins.write_text(json.dumps(value))
            with self.assertRaises(ValueError):
                mpv.package_inputs(self.cache, self.pins)


if __name__ == "__main__":
    unittest.main()
