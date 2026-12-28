import datetime as dt
from pathlib import Path
import tempfile
import os
import subprocess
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
        validator = os.environ.get("FERIA_TRACKER_VALIDATOR")
        if not validator:
            self.skipTest("Set FERIA_TRACKER_VALIDATOR to the built native validator")
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "list.inc"
            with patch.object(r, "fetch", return_value=fixture()):
                r.refresh(path, "a" * 40, validator=validator)
            good = path.read_bytes()
            self.assertIn(b"// Count: 50000", good)
            for invalid in (fixture(b"@@||allow.example^\n", 50001),
                            fixture(count=50001), fixture()[:-1], fixture(b"tracker0.example\n", 50001),
                            *(fixture().replace(b"tracker49999.example\n", ip + b"\n")
                              for ip in (b"127.1", b"10.0.1", b"192.168.1", b"0x7f.1", b"0177.0.0.1")),
                            fixture().replace(b"# Version: test", b"# Version: test" + bytes([92])),
                            b"<html>failure</html>\n"):
                with patch.object(r, "fetch", return_value=invalid):
                    with self.assertRaises(ValueError):
                        r.refresh(path, "b" * 40, validator=validator)
                self.assertEqual(path.read_bytes(), good)
            with patch.object(r, "fetch", side_effect=OSError("network unavailable")):
                with self.assertRaises(OSError):
                    r.refresh(path, "c" * 40, validator=validator)
            self.assertEqual(path.read_bytes(), good)
            # Two independently valid snapshots, identical count but distinct domains.
            changed = fixture().replace(b"tracker49999.example\n", b"new.example\n")
            with patch.object(r, "fetch", return_value=changed):
                r.refresh(path, "d" * 40, validator=validator)
            self.assertNotEqual(path.read_bytes(), good)
            r.check_snapshot(path, validator)
            with self.assertRaises(ValueError):
                r.check_snapshot(path, validator, now=dt.datetime.now(dt.timezone.utc) + dt.timedelta(days=8))
            # Even a valid Python refresh cannot replace the last good version if native validation fails.
            good2 = path.read_bytes()
            with patch.object(r, "fetch", return_value=fixture()), patch.object(r.subprocess, "run", side_effect=subprocess.CalledProcessError(2, ["validator"])):
                with self.assertRaises(subprocess.CalledProcessError):
                    r.refresh(path, "e" * 40, validator=validator)
            self.assertEqual(path.read_bytes(), good2)
            broken = path.with_name("corrupted.inc")
            broken.write_bytes(good2.replace(b"#define FERIA_TRACKER_BASELINE_COUNT 50000", b"#define FERIA_TRACKER_BASELINE_COUNT 50001"))
            with self.assertRaises(subprocess.CalledProcessError):
                r.check_snapshot(broken, validator)

if __name__ == "__main__":
    unittest.main()
