"""Stage the opt-in Windows build into a fresh, portable Developer Edition."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys

from mpv_runtime import check, loaded_paths, package_inputs

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
HARNESS = ROOT / "tools/colosseum-harness"
sys.path.insert(0, str(HARNESS))
from harness.runtime import qml_fingerprint


def stage_mpv(cache, native, sources, pins):
    if sources:
        for name, source in sources.items():
            shutil.copy2(source, native / name)
            check(native / name, pins[name])
        return
    for lib in ("LIBMPV_PREFIX", "MPVQT_PREFIX"):
        prefix = next(value for key, value in cache.items() if key.startswith(lib + ":"))
        for dll in (Path(prefix) / "bin").glob("*.dll"):
            shutil.copy2(dll, native)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path)
    parser.add_argument("--build", type=Path, default=ROOT / "native/build-msvc")
    parser.add_argument("--mpv-pins", type=Path,
                        help="Independently approved JSON SHA-256 map for libmpv-2.dll and MpvQt.dll")
    parser.add_argument("--mpv-from-pid", type=int,
                        help="Stage only the two pinned mpv DLLs loaded by this Developer Edition "
                             "PID in place of SDK bin contents. Requires --mpv-pins.")
    parser.add_argument("--ffmpeg", type=Path, required=True, help="folder with FFmpeg and its DLLs")
    parser.add_argument("--webp-plugin", type=Path, help="qwebp.dll built for the same Qt kit")
    parser.add_argument("--software-gl", type=Path, help="optional Qt opengl32sw.dll fallback")
    args = parser.parse_args()
    if args.mpv_from_pid is not None and (args.mpv_from_pid <= 0 or not args.mpv_pins):
        parser.error("--mpv-from-pid requires a positive PID and --mpv-pins")
    stage = args.destination.resolve()
    build = args.build.resolve()
    cache = dict(line.split("=", 1) for line in
                 (build / "CMakeCache.txt").read_text().splitlines()
                 if "=" in line and not line.startswith(("#", "//")))
    if (cache.get("COLOSSEUM_DEVELOPER_EDITION:BOOL") != "ON"
            or Path(cache["CMAKE_HOME_DIRECTORY:INTERNAL"]).resolve() != ROOT / "native"):
        parser.error("Use a Developer Edition build from this checkout")
    if stage.exists() or stage.is_relative_to(ROOT):
        parser.error("Choose a new destination outside the source tree")
    try:
        sources, pins = {}, {}
        if args.mpv_from_pid is not None:
            sources, pins = package_inputs(cache, args.mpv_pins, build=build,
                                           process=loaded_paths(args.mpv_from_pid))
        elif args.mpv_pins:
            _, pins = package_inputs(cache, args.mpv_pins)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.error(str(error))
    qt = Path(cache["Qt6_DIR:PATH"]).parents[2]
    webp = args.webp_plugin or qt / "plugins/imageformats/qwebp.dll"
    if not webp.is_file() or webp.name.lower() != "qwebp.dll":
        parser.error("Install Qt Image Formats or pass --webp-plugin")
    manifest = build / "qml-build.manifest"
    fingerprint = qml_fingerprint(ROOT / "qml")
    if manifest.read_text().splitlines() != ["schema=1", f"qmlTreeSha256={fingerprint}"]:
        parser.error("QML changed since the build. Rebuild before packaging.")
    native = stage / "native/build-msvc"
    dev = stage / "developer"
    native.mkdir(parents=True)
    (dev / "harness").mkdir(parents=True)
    files = subprocess.check_output(
        ["git", "ls-files", "-z", "--", "qml", "data", "assets", "worlds",
         "resources", "extensions", "web", "licenses", "LICENSE*"], cwd=ROOT)
    for name in files.decode().strip("\0").split("\0"):
        dest = stage / name
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(ROOT / name, dest)
    if qml_fingerprint(stage / "qml") != fingerprint:
        raise RuntimeError("Staged QML differs from the application build")
    for name in ("colosseum-developer.exe", "lanista.exe", "colosseum-nuvio-host.exe",
                 "colosseum-stream.exe", "qml-build.manifest"):
        shutil.copy2(build / name, native)
    stage_mpv(cache, native, sources, pins)
    for pattern in ("libcrypto-*.dll", "libssl-*.dll", "torrent-rasterbar.dll",
                    "boost_*.dll", "iconv-*.dll", "charset-*.dll"):
        for dll in build.glob(pattern):
            shutil.copy2(dll, native)
    subprocess.run([qt / "bin/windeployqt.exe", "--release", "--qmldir", stage / "qml",
                    native / "colosseum-developer.exe"], check=True)
    shutil.copy2(webp, native / "imageformats/qwebp.dll")
    shutil.copy2(qt / "plugins/platforms/qoffscreen.dll", native / "platforms")
    if args.software_gl:
        shutil.copy2(args.software_gl, native / "opengl32sw.dll")
    tools = native / "tools"
    tools.mkdir(exist_ok=True)
    for name in ("ffmpeg.exe", "ffprobe.exe",
                 "avcodec-58.dll", "avdevice-58.dll", "avfilter-7.dll", "avformat-58.dll",
                 "avutil-56.dll", "postproc-55.dll", "swresample-3.dll", "swscale-5.dll"):
        shutil.copy2(args.ffmpeg / name, tools)
    shutil.copy2(args.ffmpeg / "LICENSE.md", tools / "FFMPEG-LICENSE.md")
    vinyl = native / "scripts/vinyl"
    shutil.copytree(build / "scripts/vinyl/runtime", vinyl / "runtime",
                    ignore=shutil.ignore_patterns("__pycache__", "*.pyc"))
    shutil.copy2(build / "scripts/vinyl/provider.py", vinyl)
    shutil.copy2(HERE / "ColosseumDev.cmd", stage)
    shutil.copy2(HERE / "README.md", stage)
    (stage / "Open Colosseum Developer.cmd").write_text(
        '@echo off\nstart "" "%~dp0native\\build-msvc\\colosseum-developer.exe"\n')
    shutil.copy2(HERE / "colosseum_dev.py", dev)
    shutil.copy2(ROOT / "native/tools/lanista_playback.py", dev)
    for module in ("__init__", "runtime", "runtime_process", "build_tree", "repo", "installed"):
        shutil.copy2(HARNESS / "harness" / (module + ".py"), dev / "harness")
    for name, expected in pins.items():
        check(native / name, expected)
    hashes = {"qml": fingerprint, **pins}
    for name in ("colosseum-developer.exe", "lanista.exe"):
        with (native / name).open("rb") as f:
            hashes[name] = hashlib.file_digest(f, "sha256").hexdigest()
    (dev / "build.json").write_text(json.dumps(hashes, indent=2) + "\n")
    print("Developer Edition staged at", stage)


if __name__ == "__main__":
    main()
