from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
READER = ROOT / "qml" / "reader2"


def test_reader_uses_native_surfaces():
    shell = (READER / "ReaderShell.qml").read_text(encoding="utf-8")
    assert 'sourceComponent: PlutoSurface {' in shell
    assert 'Qt.createComponent("Reader4", "NativeReader"' in shell
    assert "PlutoSurface PlutoSurface.qml" in (READER / "qmldir").read_text(encoding="utf-8")
    assert not any((READER / name).exists() for name in ("Paper.qml", "AndroidPaper.qml", "ReaderPaper.qml"))


def test_reader_has_no_webengine_dependency():
    for directory in (READER, ROOT / "qml" / "comicreader"):
        for path in directory.rglob("*.qml"):
            text = path.read_text(encoding="utf-8")
            assert "import QtWebEngine" not in text, path
            assert "WebEngineView {" not in text, path


if __name__ == "__main__":
    test_reader_uses_native_surfaces()
    test_reader_has_no_webengine_dependency()
    print("VERDICT: PASS")
