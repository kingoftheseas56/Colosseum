"""Fixtures for the Android Vinyl runtime packaging boundary."""
from io import BytesIO
from pathlib import Path
import sys
import unittest
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

CERTIFICATE = "usr/etc/tls/cert.pem"
OTHER_STATIC_ARCHIVE = "usr/lib/other/libquickjs.a"
SYMLINK = "usr/lib/libpython.so"
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts" / "vinyl"))
from package_android_runtime import QUICKJS_STATIC_ARCHIVE, prepare_python_runtime


def python_zip(static_archive=b"!<arch>\narchive data", link_target=b"libpython3.12.so"):
    buffer = BytesIO()
    with ZipFile(buffer, "w", ZIP_DEFLATED) as archive:
        archive.comment = b"upstream metadata"
        if static_archive is not None:
            archive.writestr(QUICKJS_STATIC_ARCHIVE, static_archive)
        archive.writestr(OTHER_STATIC_ARCHIVE, b"retain same basename elsewhere")
        archive.writestr(CERTIFICATE, b"retain runtime certificate")
        symlink = ZipInfo(SYMLINK)
        symlink.create_system = 3
        symlink.external_attr = 0o120777 << 16
        archive.writestr(symlink, link_target)
    return buffer.getvalue()


class AndroidVinylPackagingTests(unittest.TestCase):
    def test_drop_only_static_build_archive_and_preserve_runtime_entries(self):
        payload = python_zip()
        rewritten, links = prepare_python_runtime(payload)
        with ZipFile(BytesIO(payload)) as source, ZipFile(BytesIO(rewritten)) as result:
            expected = [name for name in source.namelist() if name != QUICKJS_STATIC_ARCHIVE]
            self.assertEqual(expected, result.namelist())
            self.assertEqual(source.comment, result.comment)
            for name in expected:
                self.assertEqual(source.read(name), result.read(name))
                self.assertEqual(source.getinfo(name).external_attr, result.getinfo(name).external_attr)
                self.assertEqual(source.getinfo(name).compress_type, result.getinfo(name).compress_type)
            self.assertEqual({SYMLINK: "libpython3.12.so"}, links)
            self.assertIsNone(result.testzip())

    def test_reject_unexpected_member_at_archive_path(self):
        with self.assertRaisesRegex(ValueError, "Unexpected data"):
            prepare_python_runtime(python_zip(static_archive=b"runtime payload"))

    def test_reject_broken_link_to_pruned_archive(self):
        with self.assertRaisesRegex(ValueError, "runtime links"):
            prepare_python_runtime(python_zip(link_target=b"quickjs/libquickjs.a"))


if __name__ == "__main__":
    unittest.main()
