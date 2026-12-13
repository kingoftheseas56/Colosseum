import contextlib
import io
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from tools import package_size


class PackageSizeTest(unittest.TestCase):
    @patch.dict(package_size.BASELINES, {"appimage": (".appimage", 100)})
    def test_reports_signed_delta_and_only_warns_for_growth(self):
        with tempfile.TemporaryDirectory() as tmp:
            summary = Path(tmp, "summary")
            package = Path(tmp, "Colosseum.AppImage")
            package.touch()
            with patch.dict(os.environ, {"GITHUB_ACTIONS": "true", "GITHUB_STEP_SUMMARY": str(summary)}):
                for delta in (-1, 0, 1):
                    with self.subTest(delta=delta):
                        with package.open("wb") as stream:
                            stream.truncate(100 + delta)
                        output = io.StringIO()
                        with contextlib.redirect_stdout(output):
                            package_size.main(["appimage", str(package)])
                        self.assertEqual("::warning" in output.getvalue(), delta > 0)
                        self.assertIn(f"{delta:+} bytes", summary.read_text(encoding="utf-8"))

    def test_rejects_missing_empty_and_wrong_format(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp, "setup.exe")
            with contextlib.redirect_stderr(io.StringIO()):
                with self.assertRaises(SystemExit):
                    package_size.main(["windows", str(path)])
                path.touch()
                with self.assertRaises(SystemExit):
                    package_size.main(["windows", str(path)])
                path.write_bytes(b"installer")
                with self.assertRaises(SystemExit):
                    package_size.main(["deb", str(path)])
