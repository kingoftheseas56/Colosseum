"""Exercise the installed Windows executable, QML, decoder and model in a fresh profile."""
import hashlib
import html
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import uuid
import zipfile

REFERENCE = ("https://huggingface.co/cava-reader/cavaalign-v1/resolve/"
             "8f8b0fafe5800d4d259feaf4af16eb7efd2a3d66/reference/en_en.testclean1089_134686.00")


def prepare(directory, source):
    for suffix, digest in {
        ".wav": "66b405bf1c8c8ee2b4231174cf7b319421661338698441a6d54ff54a62fe9534",
        ".txt": "23f4d6cadeb602d94162abdbb5dfbe474f1f9b4c666673cebf88a29e349f8983",
    }.items():
        target = directory / ("speech" + suffix)
        subprocess.run(["curl.exe", "-fsSL", "--retry", "3", REFERENCE + suffix, "-o", target], check=True)
        if hashlib.sha256(target.read_bytes()).hexdigest() != digest:
            raise ValueError(f"Incorrect speech fixture {target.name}")
    text = html.escape((directory / "speech.txt").read_text(encoding="utf-8"))
    shutil.copyfile(source, directory / "passages.epub")
    with zipfile.ZipFile(source) as book, zipfile.ZipFile(directory / "speech.epub", "w") as out:
        for name in book.namelist():
            data = book.read(name)
            if name == "first.xhtml":
                data = data.split(b"<body>")[0] + f"<body><p>{text}</p></body></html>".encode()
            out.writestr(name, data)


def check(root, directory):
    runtime = root / "native/build-msvc"
    for asset in ("Qt6Xml.dll", "Reader4/ReaderPlugin.dll", "readalong/cavaalign.onnx",
                  "readalong/onnxruntime.dll", "stream_server/ffmpeg.exe"):
        if not (runtime / asset).is_file():
            raise FileNotFoundError(asset)
    here = Path(__file__).resolve().parent
    prepare(directory, here.parents[1] / "native/reader4/tests/passages.epub")
    template = (here / "installed-reader.qml").read_text(encoding="utf-8")
    probe = directory / "probe.qml"
    probe.write_text(template.replace("__APP__", root.as_posix()).replace(
        "__FIXTURES__", directory.as_posix()), encoding="utf-8")
    tag = "windows-reader-" + uuid.uuid4().hex
    env = dict(os.environ, COLOSSEUM_APPDATA_TAG=tag, COLOSSEUM_LANISTA_PIPE=tag,
               QT_FORCE_STDERR_LOGGING="1", QT_QUICK_BACKEND="software",
               QTWEBENGINE_CHROMIUM_FLAGS="--disable-gpu",
               PATH=os.pathsep.join([str(runtime), os.environ["SystemRoot"] + r"\System32"]))
    for key in ("QML_IMPORT_PATH", "QML2_IMPORT_PATH", "QT_PLUGIN_PATH", "QTWEBENGINEPROCESS_PATH"):
        env.pop(key, None)
    log = Path(os.environ["RUNNER_TEMP"]) / "installed-reader.log"
    with log.open("wb") as output:
        result = subprocess.run([runtime / "colosseum.exe", probe], env=env, cwd=root,
                                stdout=output, stderr=subprocess.STDOUT, timeout=150)
    messages = log.read_text(encoding="utf-8", errors="replace")
    if result.returncode or not all(marker in messages for marker in
                                    ("INSTALLED_READER4_OK", "INSTALLED_READALONG_OK")):
        sys.stdout.reconfigure(errors="backslashreplace")
        print(messages[-5000:])
        raise RuntimeError(f"Installed reader verification failed ({result.returncode})")
    for line in messages.splitlines():
        if "INSTALLED_" in line:
            print(line)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        check(Path(sys.argv[1]).resolve(), Path(tmp))
