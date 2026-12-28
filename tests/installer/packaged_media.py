"""Qualify a packaged reader and its stream executable with one spoken passage."""
import argparse
import hashlib
import html
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import time
import urllib.request
import zipfile

TESTS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(TESTS))
from streamengine_next_files import PIECE, Seeder, benc

# Same public speech and transcript as reader-unix.yml. Pin both before use.
REFERENCE = ("https://huggingface.co/cava-reader/cavaalign-v1/resolve/"
             "8f8b0fafe5800d4d259feaf4af16eb7efd2a3d66/reference/en_en.testclean1089_134686.00")
DIGESTS = {
    "wav": "66b405bf1c8c8ee2b4231174cf7b319421661338698441a6d54ff54a62fe9534",
    "txt": "23f4d6cadeb602d94162abdbb5dfbe474f1f9b4c666673cebf88a29e349f8983",
}


def prepare(folder):
    folder.mkdir(parents=True, exist_ok=True)
    for ext, expected in DIGESTS.items():
        dest = folder / ("speech." + ext)
        if not dest.exists():
            for attempt in range(3):
                try:
                    with urllib.request.urlopen(REFERENCE + "." + ext, timeout=45) as response:
                        dest.write_bytes(response.read(1_000_000))
                    break
                except OSError:
                    if attempt == 2:
                        raise
                    time.sleep(2 ** attempt)
        if hashlib.sha256(dest.read_bytes()).hexdigest() != expected:
            raise ValueError(f"Changed Read Along reference {ext}")
    text = html.escape((folder / "speech.txt").read_text(encoding="utf-8"))
    with zipfile.ZipFile(TESTS.parent / "native/reader4/tests/passages.epub") as source, \
            zipfile.ZipFile(folder / "speech.epub", "w") as book:
        for item in source.infolist():
            data = source.read(item)
            if item.filename == "first.xhtml":
                data = data.split(b"<body>")[0] + f"<body><p>{text}</p></body></html>".encode()
            book.writestr(item, data)


def seed(audio):
    pieces = b"".join(hashlib.sha1(audio[i:i+PIECE]).digest() for i in range(0, len(audio), PIECE))
    return Seeder(benc({b"name": b"speech.wav", b"length": len(audio),
                        b"piece length": PIECE, b"pieces": pieces}), audio)


def open_stream(url, peer, tracker_host="127.0.0.1"):
    key = peer.hash.hex()
    magnet = f"magnet:?xt=urn:btih:{key}&tr=udp://{tracker_host}:{peer.udp.getsockname()[1]}/announce"
    with urllib.request.urlopen(f"{url}/{key}/create", data=json.dumps(magnet).encode(), timeout=60) as response:
        response.read()
    return f"{url}/{key}/0?audiobook=1"


def exercise(app, engine, folder):
    env = os.environ.copy()
    if sys.platform.startswith("linux"):
        env["LD_LIBRARY_PATH"] = str(engine.parent.parent / "lib")
    with subprocess.Popen([str(engine), "--port", "0", "--trackers", os.devnull, "--cache", str(folder / "cache")],
                          cwd=folder, env=env, stdout=subprocess.PIPE, text=True) as server:
        try:
            line = server.stdout.readline().strip()
            if not re.search(r"http://127\.0\.0\.1:\d+$", line):
                raise RuntimeError("Installed stream server failed to start: " + line)
            peer = seed((folder / "speech.wav").read_bytes())
            url = open_stream(line.split()[-1], peer)
            # Use a fresh EPUB identity so a previous alignment cannot pass this test.
            os.utime(folder / "speech.epub")
            result = subprocess.run([str(app), "--check-read-along", str(folder / "speech.epub"), url],
                                    cwd=folder, capture_output=True, text=True, timeout=150)
            print(result.stdout, flush=True)
            cues = re.search(r"Read Along: (\d+) cues", result.stdout)
            if result.returncode or not cues or int(cues[1]) <= 12 or not peer.sent:
                raise RuntimeError(f"Installed narration failed ({result.returncode}, {peer.sent} bytes): {result.stderr[-1200:]}")
            print(f"PASS installed reader received audio from the packaged server ({peer.sent} peer bytes)")
        finally:
            server.terminate()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", type=Path)
    parser.add_argument("--engine", type=Path)
    parser.add_argument("--prepare", type=Path, help="Prepare only the pinned EPUB and speech fixtures")
    args = parser.parse_args()
    if args.prepare:
        prepare(args.prepare)
    elif args.app and args.engine:
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp).resolve()
            prepare(folder)
            exercise(args.app.absolute(), args.engine.absolute(), folder)
    else:
        parser.error("pass --app and --engine, or --prepare")
