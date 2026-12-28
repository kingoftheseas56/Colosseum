from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CMAKE = (ROOT / "native/CMakeLists.txt").read_text(encoding="utf-8")
ANDROID = (ROOT / "native/cmake/android.cmake").read_text(encoding="utf-8")
STREAM = ROOT / "native/player/streamserver.cpp"
LIVE = ROOT / "native/player/livestore_android.cpp"


def require(text: str, token: str, why: str) -> None:
    if token not in text:
        raise AssertionError(f"{why}: missing {token!r}")


def test_android_player_services_have_platform_implementations() -> None:
    require(CMAKE, "player/streamserver.cpp", "Android must use the shared supervisor")
    require(CMAKE, "OUTPUT_NAME libcolosseum_stream", "Android must package the native stream helper")
    require(ANDROID, "player/livestore_android.cpp", "Android needs a QML-compatible LiveStore")
    require(ANDROID, "player/powerstore.cpp", "Android must retain real power inhibition")
    if not STREAM.exists() or not LIVE.exists():
        raise AssertionError("Android player service implementations must exist")
    stream = STREAM.read_text(encoding="utf-8")
    live = LIVE.read_text(encoding="utf-8")
    require(stream, "nativeLibraryDir", "Android must use the installed executable")
    require(stream, "libcolosseum_stream.so", "Android helper and packaging must agree")
    for forbidden in ("server.js", "stremio-runtime", "libnuvio_engine.so"):
        if forbidden in stream:
            raise AssertionError(f"Android StreamServer must not supervise desktop runtime: {forbidden}")
    if "QProcess" in live:
        raise AssertionError("Android LiveStore must not launch a desktop DVR process")


if __name__ == "__main__":
    test_android_player_services_have_platform_implementations()
    print("android player services composition: PASS")
