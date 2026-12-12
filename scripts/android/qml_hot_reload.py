"""Sync source QML to the debuggable Colosseum QA app over ADB."""

import argparse
import base64
import hashlib
import io
import re
import shlex
import shutil
import subprocess
import tarfile
import time
import uuid
from pathlib import Path, PurePosixPath


PACKAGE = "world.getcolosseum.app.v160qa"
ACTIVITY = f"{PACKAGE}/org.colosseum.platform.ColosseumActivity"
REPOSITORY = Path(__file__).resolve().parents[2]
RUNTIME_PATH = re.compile(
    rf"/data/(?:user/0|data)/{re.escape(PACKAGE)}/files/runtime/[a-f0-9]{{64}}"
)
SELECTOR_PLACEHOLDER = hashlib.sha256(
    b"// Android selector discovery placeholder; implementation is in +android.\n"
    b"import QtQuick\nItem {}\n"
).hexdigest()


def find_adb():
    candidates = (
        Path.home() / "Android/Sdk/platform-tools/adb.exe",
        Path.home() / "AppData/Local/Android/Sdk/platform-tools/adb.exe",
        shutil.which("adb"),
    )
    for candidate in candidates:
        if candidate and Path(candidate).is_file():
            return str(candidate)
    raise RuntimeError("ADB was not found. Install Android SDK Platform-Tools.")


def adb_call(adb, *arguments, payload=b"", timeout=10):
    result = subprocess.run(
        [*adb, *arguments], input=payload, capture_output=True, timeout=timeout, check=False
    )
    if result.returncode:
        message = (result.stderr or result.stdout).decode(errors="replace").strip()
        raise RuntimeError(message or f"ADB exited with code {result.returncode}.")
    return result.stdout


def choose_phone(adb):
    lines = adb_call(adb, "devices").decode().splitlines()[1:]
    phones = [line.split()[0] for line in lines if line.split()[1:] == ["device"]]
    if len(phones) != 1:
        raise RuntimeError("Connect exactly one phone and allow USB debugging on it.")
    return [*adb, "-s", phones[0]]


def run_in_qa(adb, command, **kwargs):
    # adb joins remote arguments into a shell command, so quote for Android here.
    remote = shlex.join(("run-as", PACKAGE, "sh", "-c", command))
    return adb_call(adb, "shell", "-T", remote, **kwargs)


def open_qa(adb):
    installed = adb_call(adb, "shell", f"pm path {PACKAGE} || true")
    if not installed.startswith(b"package:"):
        raise RuntimeError("Install the QML hot-reload build of Colosseum QA first.")
    adb_call(adb, "shell", "am", "start", "-n", ACTIVITY)
    deadline = time.monotonic() + 35
    while time.monotonic() < deadline:
        try:
            info = run_in_qa(
                adb, f"cat files/qml-hot-reload.runtime && pidof {PACKAGE}"
            ).decode().splitlines()
        except RuntimeError:
            time.sleep(0.5)
            continue
        if len(info) == 4 and info[0] == "1" and RUNTIME_PATH.fullmatch(info[1]):
            if info[2] in info[3].split():
                return info[1]
        time.sleep(0.5)
    raise RuntimeError("Colosseum QA did not start its QML sync service. Check the QA build.")


def android_qml_files(manifest):
    files = []
    for line in manifest.decode().splitlines():
        if not line.startswith("file=qml/"):
            continue
        relative, fingerprint = line.removeprefix("file=qml/").split("\t", 1)
        path = PurePosixPath(relative)
        if (
            path.is_absolute()
            or ".." in path.parts
            or not re.fullmatch(r"[a-zA-Z0-9_+./-]+", relative)
        ):
            raise RuntimeError(f"Unexpected path in the Android QML bundle: {relative}")
        if fingerprint == SELECTOR_PLACEHOLDER:
            continue
        if path.suffix in (".qml", ".js", ".mjs") or path.name == "qmldir":
            files.append(relative)
    if "Main.qml" not in files:
        raise RuntimeError("The Android bundle did not list Main.qml.")
    return files


def snapshot(source, files):
    stamps = {}
    for relative in files:
        try:
            file = (source / relative).stat()
        except FileNotFoundError:
            continue
        stamps[relative] = (file.st_mtime_ns, file.st_ctime_ns, file.st_size)
    return stamps


def make_batch(source, changed, current):
    payload = io.BytesIO()
    with tarfile.open(fileobj=payload, mode="w") as archive:
        def add(name, contents):
            entry = tarfile.TarInfo(name)
            entry.mode = 0o600
            entry.size = len(contents)
            archive.addfile(entry, io.BytesIO(contents))

        deleted = []
        for relative in changed:
            if relative in current:
                contents = (source / relative).read_bytes()
                if relative == "reader2/qmldir":
                    # The Android bundle excludes the desktop-only Paper component.
                    contents = contents.replace(b"Paper Paper.qml\r\n", b"")
                    contents = contents.replace(b"Paper Paper.qml\n", b"")
                add(f"files/{relative}", contents)
            else:
                deleted.append(relative + "\n")
        add("deleted", "".join(deleted).encode())
    return payload.getvalue()


def sync(adb, root, payload, *, initial):
    revision = uuid.uuid4().hex
    seconds, millis = divmod(time.time_ns() // 1_000_000, 1000)
    modified = f"@{seconds}.{millis:03d}"
    initialize = 'cp -R "$root/qml/." "$live/"' if initial else ""
    command = f"""
set -eu
root={shlex.quote(root)}
live="$root/qml-hot-reload"
stage="$root/.qml-hot-reload-{revision}"
mkdir "$stage"
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/files"
base64 -d > "$stage/batch.tar"
tar -xf "$stage/batch.tar" -C "$stage"
# Android tar rounds file times to whole seconds. Set millisecond precision so
# Qt can distinguish two saves of the same file within one second.
find "$stage/files" -type f -exec touch -m -d {modified} {{}} +
mkdir -p "$live"
{initialize}
cd "$stage/files"
find . -type f -exec sh -ec '
    live="$1"
    shift
    for file; do
        mkdir -p "$live/${{file%/*}}"
        mv -f "$file" "$live/$file"
    done
' sh "$live" {{}} +
while IFS= read -r file; do
    rm -f "$live/$file"
done < "$stage/deleted"
printf "%s\\n" {revision} > "$stage/stamp"
mv -f "$stage/stamp" "$root/qml-hot-reload.stamp"
"""
    # Windows adb shell uses text-mode stdin, which can change or truncate binary data.
    run_in_qa(adb, command, payload=base64.b64encode(payload), timeout=45 if initial else 8)
    return revision


def watch(source, once):
    source = source.resolve() / "qml"
    if not (source / "Main.qml").is_file():
        raise RuntimeError(f"Could not find Main.qml in {source}")
    adb = choose_phone([find_adb()])
    root = open_qa(adb)
    manifest = run_in_qa(adb, f"cat {shlex.quote(root + '/.runtime-files.manifest')}")
    files = android_qml_files(manifest)
    previous = snapshot(source, files)
    revision = sync(adb, root, make_batch(source, files, previous), initial=True)
    print(f"Initial sync sent to Colosseum QA [{revision}].", flush=True)
    if once:
        return

    print(f"Watching {source}", flush=True)
    print("Save a QML or JavaScript file included in Colosseum QA. Close this window to stop.", flush=True)
    while True:
        time.sleep(0.2)
        try:
            current = snapshot(source, files)
            changed = [name for name in files if current.get(name) != previous.get(name)]
            if changed:
                revision = sync(adb, root, make_batch(source, changed, current), initial=False)
                previous = current
                print(f"Sent {', '.join(changed)} [{revision}].", flush=True)
        except (OSError, RuntimeError, subprocess.TimeoutExpired) as error:
            print(f"Sync paused, retrying: {error}", flush=True)
            time.sleep(1)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=REPOSITORY, help="Colosseum checkout")
    parser.add_argument("--once", action="store_true", help="sync once and exit")
    args = parser.parse_args()
    try:
        watch(args.source, args.once)
    except KeyboardInterrupt:
        return 0
    except (OSError, RuntimeError, ValueError, subprocess.TimeoutExpired) as error:
        print(f"QML hot reload could not start: {error}", flush=True)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
