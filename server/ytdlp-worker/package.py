"""Assemble reviewed upstream wheels and QuickJS binaries into a zipimport package."""
import hashlib
import io
import json
from pathlib import Path, PurePosixPath
import sys
from urllib.request import Request, urlopen
from zipfile import ZipFile, ZIP_DEFLATED

ROOT = Path(__file__).resolve().parent


def download(url, expected=None):
    with urlopen(Request(url, headers={"User-Agent": "Colosseum yt-dlp packaging"}), timeout=60) as response:
        data = response.read(25 * 1024 * 1024 + 1)
    if len(data) > 25 * 1024 * 1024 or (expected and hashlib.sha256(data).hexdigest() != expected):
        raise ValueError(f"Unexpected input: {url}")
    return data


def entries(inputs):
    for wheel in inputs["wheels"]:
        release = json.loads(download(f"https://pypi.org/pypi/{wheel['name']}/{wheel['version']}/json"))
        artifact, = (item for item in release["urls"] if item["filename"].endswith("-py3-none-any.whl"))
        with ZipFile(io.BytesIO(download(artifact["url"], wheel["sha256"]))) as archive:
            for name in archive.namelist():
                path = PurePosixPath(name)
                if path.is_absolute() or ".." in path.parts or "\\" in name:
                    raise ValueError(f"Invalid wheel path: {name}")
                if not name.endswith("/") and not path.parts[0].endswith(".data"):
                    yield name, archive.read(name)
    quickjs = inputs["quickjs"]
    release = f"https://github.com/quickjs-ng/quickjs/releases/download/{quickjs['tag']}"
    for name, digest in quickjs["assets"].items():
        yield f"runtime/{name}", download(f"{release}/{name}", digest)
    yield "runtime/LICENSE.quickjs-ng", download(
        f"https://raw.githubusercontent.com/quickjs-ng/quickjs/{quickjs['tag']}/LICENSE"
    )


def main():
    output = Path(sys.argv[1])
    inputs = json.loads((ROOT / "release-inputs.json").read_text(encoding="utf-8"))
    with ZipFile(output, "w") as archive:
        for name, data in sorted(entries(inputs)):
            archive.writestr(name, data, compress_type=ZIP_DEFLATED, compresslevel=9)


if __name__ == "__main__":
    main()
