"""Check Windows Developer Edition mpv modules without modifying the build."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess

DLLS = {"libmpv-2.dll": "LIBMPV_PREFIX", "MpvQt.dll": "MPVQT_PREFIX"}


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def check(path, expected):
    actual = digest(path)
    print(f"{actual}  {path}", flush=True)
    if actual != expected:
        raise ValueError(f"mpv runtime mismatch at {path}, expected SHA-256 {expected}")


def package_inputs(cache, pins, *, build=None, process=None):
    approved = json.loads(pins.read_text(encoding="utf-8-sig"))
    if not isinstance(approved, dict):
        raise ValueError("Expected an approved DLL name to SHA-256 map")
    sources = loaded_sources(build, process) if process is not None else {}
    for name, key in DLLS.items():
        value = approved.get(name)
        if not isinstance(value, str) or not re.fullmatch("[0-9a-fA-F]{64}", value):
            raise ValueError(f"Missing or invalid approved SHA-256 for {name}")
        if process is None:
            prefix = next((v for k, v in cache.items() if k.startswith(key + ":")), None)
            if not prefix:
                raise ValueError(f"Missing {key}")
            sources[name] = Path(prefix) / "bin" / name
        else:
            check_shadow(build, name, sources[name], value.lower())
        check(sources[name], value.lower())
    return sources, {name: approved[name].lower() for name in DLLS}


def loaded_paths(pid):
    # Inspect the specified process, never a same-named process from another build.
    command = f"""
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$p = Get-Process -Id {pid}
@{{exe=$p.Path; modules=@($p.Modules | Where-Object {{
    $_.ModuleName -in 'libmpv-2.dll','MpvQt.dll'
}} | ForEach-Object {{ $_.FileName }})}} | ConvertTo-Json -Compress
"""
    return json.loads(subprocess.check_output(
        ["powershell.exe", "-NoProfile", "-NonInteractive", "-Command", command],
        encoding="utf-8-sig"))


def loaded_sources(build, process):
    if not (build / "colosseum-developer.exe").samefile(process["exe"]):
        raise ValueError("PID does not belong to the selected Developer Edition build")
    sources = {}
    for name in DLLS:
        paths = [Path(p) for p in process["modules"] if Path(p).name.lower() == name.lower()]
        if len(paths) != 1:
            raise ValueError(f"Expected one loaded {name}, found {paths}")
        sources[name] = paths[0]
    return sources


def check_shadow(build, name, loaded, expected):
    local = build / name
    if local.exists() and not local.samefile(loaded):
        check(local, expected)


def parity(build, reference, process):
    for name, loaded in loaded_sources(build, process).items():
        expected = digest(reference / name)
        check_shadow(build, name, loaded, expected)
        check(loaded, expected)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("build", type=Path)
    parser.add_argument("reference", type=Path)
    parser.add_argument("pid", type=int)
    args = parser.parse_args()
    try:
        parity(args.build, args.reference, loaded_paths(args.pid))
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.error(str(error))
