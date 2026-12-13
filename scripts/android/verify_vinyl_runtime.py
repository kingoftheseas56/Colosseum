"""Verify the catalogue/runtime boundary in an assembled Vinyl-enabled APK."""
import argparse
import json
from io import BytesIO
from pathlib import Path
from zipfile import ZipFile


def verify(apk):
    with ZipFile(apk) as package:
        names = package.namelist()
        assert not any("ytdlp" in name.lower() or "yt_dlp" in name.lower() for name in names), \
            "An extractor was bundled in the APK"
        with ZipFile(BytesIO(package.read("assets/vinyl/catalogue.zip"))) as catalogue:
            entries = catalogue.namelist()
            for required in ("provider.py", "ytmusicapi/__init__.py", "requests/__init__.py"):
                assert required in entries, f"Missing catalogue dependency {required}"
            assert not any(name.startswith(("yt_dlp/", "yt_dlp-")) for name in entries), \
                "The catalogue contains yt-dlp"
            compile(catalogue.read("provider.py"), "provider.py", "exec")
        runtimes = [name for name in names if name.startswith("assets/vinyl/python-") and name.endswith(".zip")]
        assert runtimes, "Python was omitted"
        for runtime in runtimes:
            abi = Path(runtime).name.removeprefix("python-").removesuffix(".zip")
            for library in ("libpython.so", "libqjs.so"):
                assert package.read(f"lib/{abi}/{library}").startswith(b"\x7fELF"), \
                    f"Missing native runtime {abi}/{library}"
            with ZipFile(BytesIO(package.read(runtime))) as python:
                assert "usr/lib/quickjs/libquickjs.a" not in python.namelist(), \
                    "The QuickJS development archive was bundled with the runtime"
                links = json.loads(package.read(runtime.removesuffix(".zip") + ".links.json"))
                expected = {entry.filename: python.read(entry).decode("utf-8")
                            for entry in python.infolist()
                            if (entry.external_attr >> 16) & 0o170000 == 0o120000}
                assert links == expected, "Python symbolic links were lost"
                assert "usr/etc/tls/cert.pem" in python.namelist(), "Python TLS certificates missing"
                assert not any("yt_dlp" in name for name in python.namelist()), \
                    "The Python runtime contains yt-dlp"
        dex = b"".join(package.read(name) for name in names if name.endswith(".dex"))
        assert b"Lorg/colosseum/vinyl/CatalogueWorker;" in dex, "In-app catalogue worker missing"
        assert b"world.getcolosseum.vinyl.resolver" not in dex, "External resolver dependency remains"
    print("ANDROID_VINYL_RUNTIME_OK catalogue=built-in extractor=optional runtime=app-owned")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("apk", type=Path)
    verify(parser.parse_args().apk)
