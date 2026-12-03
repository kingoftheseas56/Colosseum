"""Offline provenance tests; no Git commits and no Colosseum process."""
import contextlib
import hashlib
import importlib.util
import io
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

SPEC = importlib.util.spec_from_file_location("runtime_identity_generator",
    Path(__file__).resolve().parents[1] / "native/tools/generate_runtime_build_identity.py")
g = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(g)


class BuildIdentityTests(unittest.TestCase):
    def temporary(self):
        return tempfile.TemporaryDirectory(dir=os.environ.get("COLOSSEUM_TEST_TMP"))

    def test_scope_is_explicit(self):
        self.assertTrue(g.included("native/main.cpp"))
        self.assertTrue(g.included("qml/Main.qml"))
        self.assertTrue(g.included("tools/colosseum-harness/harness/runtime.py"))
        self.assertFalse(g.included("qml/node_modules/vendor.js"))
        self.assertFalse(g.included(".env"))
        self.assertFalse(g.included("assets/private.jpg"))

    def test_batch_blob_framing_handles_newlines_and_nuls(self):
        content = b"line1\nline2\0last"
        wire = b"a" * 40 + b" blob " + str(len(content)).encode() + b"\n" + content + b"\n"
        with patch.object(g.subprocess, "run", return_value=subprocess.CompletedProcess([], 0, wire, b"")) as call:
            result = g.object_hashes(Path("."), "b" * 40, ["qml/A.qml"])
        self.assertEqual(result, {"qml/A.qml": hashlib.sha256(content).hexdigest()})
        self.assertEqual(call.call_args.kwargs["input"], ("b" * 40 + ":qml/A.qml\n").encode())

    def test_batch_missing_and_truncated_are_not_hashes(self):
        for wire in (b"missing missing\n", b"a" * 40 + b" blob 100\nshort\n"):
            with patch.object(g.subprocess, "run", return_value=subprocess.CompletedProcess([], 0, wire, b"")):
                with self.assertRaises(ValueError):
                    g.object_hashes(Path("."), "b" * 40, ["qml/A.qml"])

    def test_tarball_stays_unknown(self):
        with self.temporary() as tmp:
            root = Path(tmp); (root/"qml").mkdir()
            (root/"qml/A.qml").write_text("Item {}",encoding="utf-8")
            with patch.object(g, "git", side_effect=FileNotFoundError):
                result = g.collect(root)
            self.assertFalse(result["metadataComplete"])
            self.assertEqual(result["revision"], "unknown")
            self.assertEqual(result["sourceDirty"], "unknown")
            self.assertEqual(set(result["sourceFiles"]), {"qml/A.qml"})

    def test_dirty_source_has_exact_scoped_hashes(self):
        with self.temporary() as tmp:
            root = Path(tmp); (root/"qml").mkdir()
            source = root/"qml/A.qml";source.write_text("Item { visible: false }",encoding="utf-8")
            def fake_git(repo,*args):
                if args[0]=="rev-parse": return b"b"*40+b"\n"
                if args[0]=="diff": return b"qml/A.qml\0"
                if "--cached" in args: return b"qml/A.qml\0"
                return b""
            with patch.object(g,"git",side_effect=fake_git):
                result = g.collect(root)
            self.assertEqual(result["sourceDirty"],"dirty")
            self.assertTrue(result["metadataComplete"])
            self.assertEqual(result["sourceFiles"]["qml/A.qml"],
                             hashlib.sha256(source.read_bytes()).hexdigest())

    def test_deleted_source_cannot_be_complete(self):
        with self.temporary() as tmp:
            def fake_git(repo,*args):
                if args[0]=="rev-parse": return b"b"*40+b"\n"
                return b"qml/Deleted.qml\0"
            with patch.object(g,"git",side_effect=fake_git):
                result=g.collect(Path(tmp))
            self.assertFalse(result["metadataComplete"])
            self.assertIn("COLOSSEUM_RUNTIME_METADATA_COMPLETE 0",g.cpp_header(result))

    def test_header_is_deterministic_and_contains_no_local_root(self):
        data={"revision":"b"*40,"sourceFingerprint":"c"*64,"sourceDirty":"dirty",
              "fingerprintScope":g.SCOPE,"metadataComplete":True,
              "sourceFiles":{"qml/Z.qml":"d"*64,"native/A.cpp":"e"*64}}
        text=g.cpp_header(data)
        self.assertLess(text.index("native/A.cpp"),text.index("qml/Z.qml"))
        self.assertNotIn(str(Path.cwd()),text)
        self.assertIn("COLOSSEUM_RUNTIME_METADATA_COMPLETE 1",text)

    def test_verify_detects_edits_after_snapshot(self):
        with self.temporary() as tmp:
            root=Path(tmp);manifest=root/"build-source.json"
            before={"revision":"b"*40,"sourceFiles":{"qml/A.qml":"a"*64}}
            manifest.write_text(json.dumps(before),encoding="utf-8")
            argv=["--repo",tmp,"--manifest",str(manifest),"--verify"]
            with patch.object(g,"collect",return_value=before),contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(g.main(argv),0)
            after={"revision":"b"*40,"sourceFiles":{"qml/A.qml":"c"*64}}
            with patch.object(g,"collect",return_value=after),contextlib.redirect_stderr(io.StringIO()):
                self.assertEqual(g.main(argv),1)

    def test_unchanged_header_does_not_touch_mtime(self):
        with self.temporary() as tmp:
            p=Path(tmp)/"generated.h";g.write_if_changed(p,"same\n")
            original=p.stat().st_mtime_ns
            g.write_if_changed(p,"same\n")
            self.assertEqual(p.stat().st_mtime_ns,original)


if __name__=="__main__":
    unittest.main()
