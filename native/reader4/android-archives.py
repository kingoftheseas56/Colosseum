"""Build just the target archives from the patched 0.21 Meson tree."""
import pathlib
import subprocess
import argparse
import os


def configure(source, build, ndk):
    # Run from an MSVC developer prompt with the same Meson, Ninja and
    # GNU patch used by build-plutobook.cmd. Only the host tools use MSVC.
    patch = pathlib.Path(__file__).with_name("plutobook-0.21.patch").resolve()
    subprocess.run(["git", "apply", "--reverse", "--check", patch], cwd=source, check=True)
    tools = (ndk / "toolchains/llvm/prebuilt/windows-x86_64/bin").resolve().as_posix()
    build.mkdir(parents=True, exist_ok=True)
    cross = build / "arm64.ini"
    cross.write_text(f"""[binaries]
c = ['{tools}/clang.exe','--target=aarch64-linux-android28']
cpp = ['{tools}/clang++.exe','--target=aarch64-linux-android28']
ar = '{tools}/llvm-ar.exe'
strip = '{tools}/llvm-strip.exe'
[host_machine]
system = 'android'
cpu_family = 'aarch64'
cpu = 'armv8-a'
endian = 'little'
[properties]
needs_exe_wrapper = true
[built-in options]
c_args = ['-fPIC','-O2']
cpp_args = ['-fPIC','-O2']
""", encoding="utf8")
    subprocess.run([
        "meson", "setup", build, "--cross-file", cross, "--buildtype=release",
        "-Ddefault_library=static", "-Dcurl=disabled", "-Dturbojpeg=disabled",
        "-Dwebp=disabled", "-Dexamples=disabled", "-Dtests=disabled", "-Dtools=disabled",
        "-Dfreetype2:brotli=disabled", "-Dfreetype2:bzip2=disabled", "--wrap-mode=forcefallback"
    ], cwd=source, check=True)


parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("build", type=pathlib.Path, help="COLOSSEUM_PLUTOBOOK_BUILD")
parser.add_argument("--source", type=pathlib.Path, help="Patched COLOSSEUM_PLUTOBOOK_SOURCE for first configure")
args = parser.parse_args()
build = args.build.resolve()
if not (build / "build.ninja").exists():
    if not args.source:
        parser.error("--source is required for a new build")
    configure(args.source.resolve(), build, pathlib.Path(os.environ["ANDROID_NDK_ROOT"]))


ninja = (build / "build.ninja").read_text(encoding="utf8")
# Ship the original ICU data as an APK asset. Avoid a second copy inside
# libplutobook and the host ICU tools normally used to generate it.
data = "subprojects/icu/source/data/libsicudata.a.p/meson-generated_.._icudt78.S.o"
lines = ninja.splitlines()
archives = ["libplutobook.a"]
for i, line in enumerate(lines):
    if line.startswith("build libplutobook.a:"):
        if data not in line:
            raise SystemExit("Unexpected PlutoBook data dependency")
        lines[i] = line.replace(data, "")
    if line.startswith("build subprojects/") and ".a: STATIC_LINKER" in line:
        path = line.split(":")[0][6:]
        if pathlib.Path(path).name in {
            "libcairo.a", "libpixman-1.a", "libpixman-arm-neon.a", "libfontconfig.a",
            "libfreetype.a", "libharfbuzz.a", "libsicui18n.a", "libsicuuc.a",
            "libsicudata.a", "libexpat.a", "libpng16.a", "libz.a"
        } and "/source/data/" not in path:
            archives.append(path)
(build / "android.ninja").write_text("\n".join(lines) + "\n", encoding="utf8")
subprocess.run(["ninja", "-f", "android.ninja", "-j6", "-k8", *archives], cwd=build, check=True)
