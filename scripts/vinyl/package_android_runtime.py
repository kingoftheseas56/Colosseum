"""Extract only Python/QuickJS and record Python's Unix links for AssetManager."""
from io import BytesIO
import json
from pathlib import Path
import sys
from zipfile import ZipFile


def package(aar, output, abis):
    with ZipFile(aar) as source:
        for abi in abis:
            libraries = output / "libs" / abi
            assets = output / "assets" / "vinyl"
            libraries.mkdir(parents=True, exist_ok=True)
            assets.mkdir(parents=True, exist_ok=True)
            for name in ("libpython.so", "libqjs.so"):
                data = source.read(f"jni/{abi}/{name}")
                if not data.startswith(b"\x7fELF"):
                    raise ValueError(f"Invalid native runtime {abi}/{name}")
                (libraries / name).write_bytes(data)
            data = source.read(f"jni/{abi}/libpython.zip.so")
            with ZipFile(BytesIO(data)) as python:
                links = {entry.filename: python.read(entry).decode("utf-8")
                         for entry in python.infolist()
                         if (entry.external_attr >> 16) & 0o170000 == 0o120000}
            (assets / f"python-{abi}.zip").write_bytes(data)
            (assets / f"python-{abi}.links.json").write_text(
                json.dumps(links, sort_keys=True), encoding="utf-8")


if __name__ == "__main__":
    package(Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3].split(","))
