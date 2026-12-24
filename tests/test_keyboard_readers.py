from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

def text(rel):
    return (ROOT / rel).read_text(encoding="utf-8")

def require(rel, *needles):
    body = text(rel)
    missing = [needle for needle in needles if needle not in body]
    assert not missing, f"{rel}: missing {missing}"

for helper in ("qml/comicreader/ComicReaderKeyboardArea.qml", "qml/reader2/ReaderKeyboardArea.qml"):
    require(helper, "activeFocusOnTab", "Qt.Key_Return", "Qt.Key_Space",
            "Qt.Key_Menu", "Qt.Key_F10", "activeFocus", "border.width")

require("qml/comicreader/ComicReaderInput.qml",
        "Qt.Key_Menu", "Qt.Key_F10", "openContextMenu")
require("qml/comicreader/ComicReaderPagesOverlay.qml",
        "activeFocusOnTab", "KeyboardCollectionController", "keyboardTabStop: false")
require("qml/reader2/ReaderKeyboardArea.qml", "function focusKeyboard()")
require("qml/reader2/qmldir", "ReaderKeyboardArea ReaderKeyboardArea.qml")
print("keyboard reader contract: PASS")

# Late Lead-Arc41 parity/lifecycle requirements.
require("qml/comicreader/ComicReaderInput.qml", "openContextMenu(-1, -1)")
require("qml/comicreader/ComicReaderShell.qml",
        "contextChooserOpen", "keyboardContextLeftPage", "keyboardContextRightPage",
        "function openKeyboardContextChooser()", "Qt.Key_Left", "Qt.Key_Right")
print("late reader lifecycle contract: PASS")