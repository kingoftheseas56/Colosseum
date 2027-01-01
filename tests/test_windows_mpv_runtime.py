import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools/developer-edition"))
import mpv_runtime as mpv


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
