#!/usr/bin/env python3
"""Prepare and check the portable Vinyl catalogue runtime for desktop packages."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tarfile
import tempfile
import time
from urllib.request import urlopen


PYTHON_VERSION = "3.14.10"
PYTHON_BUILD = "20261201"
# Immutable release assets from astral-sh/python-build-standalone.
PYTHON_TARGETS = {
    ("darwin", "arm64"): (
        "aarch64-apple-darwin",
        "3106ec6408d5b9ebbb759ca09a1206e5191223d571af57de5fb34fe8c30fa703",
    ),
    ("linux", "x86_64"): (
        "x86_64-unknown-linux-gnu",
        "5fb0ad8fb10728de5e0edc7d70b816263cbeed6760cea9d0bcd9846fd2039589",
    ),
}
REQUIREMENTS = Path(__file__).with_name("runtime-requirements-unix.lock")


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def runtime_pin():
    target, checksum = PYTHON_TARGETS[sys.platform, platform.machine()]
    archive = f"cpython-{PYTHON_VERSION}%2B{PYTHON_BUILD}-{target}-install_only_stripped.tar.gz"
    url = f"https://github.com/astral-sh/python-build-standalone/releases/download/{PYTHON_BUILD}/{archive}"
    return dict(version=PYTHON_VERSION, target=target, url=url, sha256=checksum,
                requirements_sha256=digest(REQUIREMENTS))


def runtime_env():
    return {key: value for key, value in os.environ.items()
            if not key.startswith(("PYTHON", "PIP_", "LD_", "DYLD_", "COLOSSEUM_VINYL_", "COLOSSEUM_YTDLP"))}


def verify_runtime(runtime):
    if json.loads((runtime / "vinyl-python.json").read_text()) != runtime_pin():
        raise ValueError("Vinyl catalogue runtime does not match the approved Python and wheel pins")
    python = runtime / "bin/python3"
    if not python.is_file() or not os.access(python, os.X_OK):
        raise ValueError("Packaged Vinyl runtime is missing its executable bin/python3")
    if not python.resolve().is_relative_to(runtime.resolve()):
        raise ValueError("Packaged Vinyl Python resolves outside its runtime")
    probe = """
import importlib
import importlib.metadata
import importlib.util
from pathlib import Path
import ssl
import sys

root = Path(sys.argv[1]).resolve()
assert Path(sys.prefix).resolve() == root, "Python is using a system installation"
assert '.'.join(map(str, sys.version_info[:3])) == sys.argv[2], "Unexpected Python version"
for package in ('certifi', 'charset_normalizer', 'idna', 'requests', 'urllib3', 'ytmusicapi'):
    module = importlib.import_module(package)
    assert Path(module.__file__).resolve().is_relative_to(root), package
assert importlib.util.find_spec('yt_dlp') is None, "yt-dlp belongs in Essentials"
assert ssl.OPENSSL_VERSION
print("VINYL_RUNTIME_OK Python", sys.argv[2], "ytmusicapi", importlib.metadata.version("ytmusicapi"))
"""
    subprocess.run([python, "-I", "-B", "-c", probe, runtime, PYTHON_VERSION],
                   cwd=tempfile.gettempdir(), env=runtime_env(), check=True, timeout=30)


def prepare(destination):
    if destination.exists():
        verify_runtime(destination)
        return
    pin = runtime_pin()
    destination.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".vinyl-runtime-", dir=destination.parent) as temp:
        stage = Path(temp)
        archive = stage / "python.tar.gz"
        with urlopen(pin["url"], timeout=90) as response, archive.open("wb") as file:
            shutil.copyfileobj(response, file)
        if digest(archive) != pin["sha256"]:
            raise ValueError("Downloaded Vinyl Python does not match the pinned release asset")
        with tarfile.open(archive, mode="r:gz") as distribution:
            distribution.extractall(stage, filter="data")

        runtime = stage / "python"
        python = runtime / "bin/python3"
        wheelhouse = stage / "wheels"
        pip = [python, "-I", "-B", "-m", "pip", "--isolated", "--disable-pip-version-check"]
        locked = ["--require-hashes", "--no-deps", "--only-binary=:all:", "-r", REQUIREMENTS]
        env = runtime_env()
        subprocess.run([*pip, "download", "--index-url", "https://pypi.org/simple",
                        "--platform", "any", "--dest", wheelhouse, *locked],
                       env=env, check=True, timeout=120)
        subprocess.run([*pip, "install", "--no-index", "--no-compile",
                        "--find-links", wheelhouse, *locked],
                       env=env, check=True, timeout=120)

        # Drop development entry points (including pip's staging-path shebangs).
        # Keep one interpreter at the path used by VinylProvider.
        binary = python.resolve(strict=True)
        if binary != python:
            python.unlink()
            binary.rename(python)
        for path in python.parent.iterdir():
            if path != python:
                path.unlink()
        # The catalogue helper has no GUI. The portable build's Tcl libraries
        # also contain absolute build-time library paths on Linux.
        library = runtime / "lib"
        for path in (*library.glob("libtcl*"), *library.glob("python*/lib-dynload/_tkinter.*")):
            path.unlink()
        for pattern in ("tcl[0-9]*", "tk[0-9]*", "itcl[0-9]*", "thread[0-9]*", "python*/tkinter", "python*/idlelib"):
            for path in library.glob(pattern):
                shutil.rmtree(path)
        (runtime / "vinyl-python.json").write_text(json.dumps(pin, indent=2) + "\n")
        verify_runtime(runtime)
        runtime.rename(destination)


def verify_package(vinyl, catalogue):
    helper = vinyl / "provider.py"
    if not helper.is_file():
        raise ValueError("Packaged Vinyl catalogue helper is missing")
    runtime = vinyl / "runtime"
    verify_runtime(runtime)
    if not catalogue:
        return
    queries = [
        {"operation": "catalogueSearch", "value": "The Beatles"},
        {"operation": "browseCatalogue", "value": "songs", "catalogueSource": "vinyl", "list": "chartWeek"},
        {"operation": "browseCatalogue", "value": "songs", "catalogueSource": "vinyl", "list": "popular"},
        {"operation": "browseCatalogue", "value": "songs", "catalogueSource": "lastfm", "list": "chill"},
    ]

    def request(batch):
        result = subprocess.run([runtime / "bin/python3", "-I", "-B", helper, "--serve"],
                                input="".join(json.dumps(query) + "\n" for query in batch),
                                text=True, capture_output=True, cwd=tempfile.gettempdir(),
                                env=runtime_env(), check=True, timeout=75)
        replies = [json.loads(line) for line in result.stdout.splitlines()]
        if len(replies) != len(batch):
            raise ValueError("Packaged Vinyl helper did not answer all catalogue requests")
        return replies

    expected = [("youtube-music", ("artists", "albums")), ("vinyl", ("items",)),
                ("vinyl", ("items",)), ("listenbrainz", ("items",))]
    for query, reply, (source, fields) in zip(queries, request(queries), expected):
        name = query.get("list", query["operation"])
        for delay in (3, 8):
            if reply.get("ok") is not False or reply.get("errorCode") not in ("timeout", "unavailable"):
                break
            print(f"Vinyl {name} reported {reply['errorCode']}. Retrying in {delay}s.", flush=True)
            time.sleep(delay)
            reply, = request([query])
        data = reply.get("data") or {}
        if not reply.get("ok") or data.get("source") != source or not all(data.get(field) for field in fields):
            raise ValueError(f"Packaged Vinyl {name} did not return live catalogue cards: {reply.get('error')}")
    print("VINYL_CATALOGUE_OK live search, weekly chart, Popular and an Explore mood")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    subcommands = parser.add_subparsers(dest="command", required=True)
    subcommands.add_parser("prepare").add_argument("destination", type=Path)
    verify = subcommands.add_parser("verify")
    verify.add_argument("vinyl", type=Path)
    verify.add_argument("--catalogue", action="store_true", help="also query the real online catalogue")
    args = parser.parse_args()
    try:
        if args.command == "prepare":
            prepare(args.destination.resolve())
        else:
            verify_package(args.vinyl.resolve(), args.catalogue)
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as error:
        parser.exit(1, f"Vinyl runtime: {error}\n")


if __name__ == "__main__":
    main()
