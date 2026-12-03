import importlib.util
from pathlib import Path
import unittest
import io
from types import SimpleNamespace

MODULE = Path(__file__).resolve().parents[1] / "native" / "tools" / "generate_runtime_source_index.py"
spec = importlib.util.spec_from_file_location("runtime_index", MODULE)
index = importlib.util.module_from_spec(spec)
spec.loader.exec_module(index)


class SourceIndexTests(unittest.TestCase):
    def test_duplicate_basenames_remain_candidates(self):
        rows = index.index_entries([("Card", "qml/a/Card.qml"), ("Card", "qml/b/Card.qml")],
                                   lambda path: path.encode())
        self.assertEqual(["qml/a/Card.qml", "qml/b/Card.qml"], [row["path"] for row in rows])
        self.assertNotEqual(rows[0]["sha256"], rows[1]["sha256"])

    def test_qrc_alias_and_source_are_both_indexed(self):
        paths = index.qrc_paths("native/scene.qrc",
            b'<RCC><qresource prefix="/"><file alias="Alias.qml">../qml/Card.qml</file></qresource></RCC>')
        rows = index.index_entries(paths, lambda _: b"Item {}")
        self.assertEqual(["Alias", "Card"], [row["component"] for row in rows])
        self.assertTrue(all(row["path"] == "qml/Card.qml" for row in rows))

    def test_non_qml_resources_are_excluded(self):
        self.assertEqual([], index.qrc_paths("native/app.qrc",
            b'<RCC><qresource><file>../icons/app.png</file></qresource></RCC>'))

    def test_escape_and_absolute_paths_rejected(self):
        for path in ("../private.qml", "/tmp/Private.qml", "C:/Private.qml", "..\\Private.qml"):
            with self.subTest(path=path):
                with self.assertRaises(ValueError):
                    index.safe_relative(path)

    def test_duplicate_resource_entries_deduplicate(self):
        rows = index.index_entries([("Card", "qml/Card.qml"), ("Card", "qml/Card.qml")], lambda _: b"Item{}")
        self.assertEqual(1, len(rows))

    def test_git_batch_sends_line_and_consumes_blob_framing(self):
        batch = SimpleNamespace(stdin=io.BytesIO(), stdout=io.BytesIO(
            b"abc blob 7" + bytes([10]) + b"Item {}" + bytes([10])))
        self.assertEqual(b"Item {}", index.read_git_batch(batch, "abc", "qml/Card.qml"))
        self.assertEqual(b"abc:qml/Card.qml" + bytes([10]), batch.stdin.getvalue())
        self.assertEqual(b"", batch.stdout.read())

    def test_git_batch_rejects_missing_object(self):
        batch = SimpleNamespace(stdin=io.BytesIO(), stdout=io.BytesIO(b"abc:bad missing" + bytes([10])))
        with self.assertRaises(ValueError):
            index.read_git_batch(batch, "abc", "qml/Missing.qml")

    def test_empty_index_is_valid_cxx_array(self):
        text = index.render([], "test")
        self.assertIn('{"", "", ""}', text)


if __name__ == "__main__":
    unittest.main()
