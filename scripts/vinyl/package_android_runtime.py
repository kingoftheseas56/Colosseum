"""Extract only Python/QuickJS and record Python's Unix links for AssetManager."""
from copy import copy
from io import BytesIO
import json
from pathlib import Path
from posixpath import dirname, join, normpath
import sys
from zipfile import ZipFile

QUICKJS_STATIC_ARCHIVE = "usr/lib/quickjs/libquickjs.a"


def prepare_python_runtime(payload):
    runtime = BytesIO()
    links = {}
    with ZipFile(BytesIO(payload)) as source, ZipFile(runtime, "w") as output:
        output.comment = source.comment
        for entry in source.infolist():
            data = source.read(entry)
            if entry.filename == QUICKJS_STATIC_ARCHIVE:
                # Vinyl runs the separately packaged libqjs.so executable.
                if not data.startswith(b"!<arch>\n"):
                    raise ValueError("Unexpected data at the QuickJS static archive path")
                continue
            if (entry.external_attr >> 16) & 0o170000 == 0o120000:
                target = data.decode("utf-8")
                if normpath(join(dirname(entry.filename), target)).lstrip("/") == QUICKJS_STATIC_ARCHIVE:
                    raise ValueError("Python runtime links to the QuickJS static archive")
                links[entry.filename] = target
            output.writestr(copy(entry), data)
    return runtime.getvalue(), links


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
            data, links = prepare_python_runtime(source.read(f"jni/{abi}/libpython.zip.so"))
            (assets / f"python-{abi}.zip").write_bytes(data)
            (assets / f"python-{abi}.links.json").write_text(
                json.dumps(links, sort_keys=True), encoding="utf-8")


if __name__ == "__main__":
    package(Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3].split(","))
