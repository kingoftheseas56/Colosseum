import datetime as dt
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import refresh_feria_tracker_baseline as r

def fixture(extra=b"", count=50000):
    stamp = dt.datetime.now(dt.timezone.utc).strftime("%d %b %Y %H:%M UTC")
    return (f"# Title: HaGeZi's Multi LIGHT - basic protection\n"
            f"# License: https://github.com/hagezi/dns-blocklists/blob/main/LICENSE\n"
            f"# Syntax: Domains (without subdomains)\n# Version: test\n"
            f"# Last modified: {stamp}\n# Number of entries: {count}\n").encode() + b"".join(
                f"tracker{i}.example\n".encode() for i in range(50000)) + extra

class RefreshTests(unittest.TestCase):
    def test_refresh_and_retain(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "list.inc"
            with patch.object(r, "fetch", return_value=fixture()):
                r.refresh(path, "a" * 40)
            good = path.read_bytes()
            self.assertIn(b"// Count: 50000", good)
            for invalid in (fixture(b"@@||allow.example^\n", 50001),
                            fixture(count=50001), fixture()[:-1], fixture(b"tracker0.example\n", 50001),
                            b"<html>failure</html>\n"):
                with patch.object(r, "fetch", return_value=invalid):
                    with self.assertRaises(ValueError):
                        r.refresh(path, "b" * 40)
                self.assertEqual(path.read_bytes(), good)
            with patch.object(r, "fetch", side_effect=OSError("network unavailable")):
                with self.assertRaises(OSError):
                    r.refresh(path, "c" * 40)
            self.assertEqual(path.read_bytes(), good)

if __name__ == "__main__":
    unittest.main()
