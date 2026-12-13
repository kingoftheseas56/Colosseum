#!/usr/bin/env python3
"""Run the real Windows delta helper against an isolated fixture layout.

Compile windows_delta_health_fixture.cpp with COLOSSEUM_DELTA_FIXTURE_VERSION
set to a quoted 1.7.0 or 1.7.1, then pass both binaries to prepare. The fixture
public key must match the test-only helper used for run. This script does not
invoke the full installer or exercise update feed selection.
"""

import argparse
import ctypes
import hashlib
import json
import os
from pathlib import Path
import shutil
import stat
import subprocess
import tempfile
import time
from zipfile import ZIP_DEFLATED, ZipFile

BASE_VERSION = "1.7.0"
TARGET_VERSION = "1.7.1"
INVENTORY = "windows-install-inventory.json"
EXECUTABLE = "native/build-msvc/colosseum.exe"
DELTA_ASSET = f"Colosseum-{BASE_VERSION}-to-{TARGET_VERSION}-win-x64-delta.zip"
DESCRIPTOR = "colosseum-windows-delta-v1.json"
MANIFEST = "colosseum-update-v1.json"
FULL_ASSET = f"Colosseum-{TARGET_VERSION}-setup.exe"


def check(condition, message):
    if not condition:
        raise RuntimeError(message)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def json_bytes(value):
    return (json.dumps(value, separators=(",", ":"), ensure_ascii=False) + "\n").encode("utf8")


def inventory(version, files):
    return json_bytes({
        "schemaVersion": 1,
        "version": version,
        "files": [{"path": path, "size": len(data), "sha256": digest(data)}
                  for path, data in sorted(files.items())],
    })


def write_files(root, files):
    for name, data in files.items():
        path = root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)


def generate_key(openssl, path):
    subprocess.run([openssl, "genpkey", "-algorithm", "Ed25519", "-out", path],
                   check=True, capture_output=True)
    public = subprocess.check_output(
        [openssl, "pkey", "-in", path, "-pubout", "-outform", "DER"]
    )
    prefix = bytes.fromhex("302a300506032b6570032100")
    check(public.startswith(prefix) and len(public) == len(prefix) + 32, "unexpected Ed25519 public key")
    return public[len(prefix):]


def sign(openssl, key, data, output):
    subprocess.run([openssl, "pkeyutl", "-sign", "-rawin", "-inkey", key,
                    "-in", data, "-out", output], check=True, capture_output=True)
    check(output.stat().st_size == 64, "unexpected detached signature")


def prepare(args):
    destination = args.output.resolve()
    destination.mkdir()
    full_bytes = b"Colosseum verification-only fixture. This file is not executable.\n" * 16384
    base = {
        EXECUTABLE: args.old_fixture.read_bytes(),
        "qml/Main.qml": b"// Rehearsal UI version 1.7.0\n",
        "native/build-msvc/example-runtime.dat": b"unchanged runtime payload\n",
    }
    target = {
        **base,
        EXECUTABLE: args.new_fixture.read_bytes(),
        "qml/Main.qml": b"// Rehearsal UI version 1.7.1\n",
        "assets/rehearsal-note.txt": b"new managed asset\n",
    }
    check(base[EXECUTABLE] != target[EXECUTABLE], "helper fixtures need distinct compiled versions")
    base_inventory = inventory(BASE_VERSION, base)
    target_inventory = inventory(TARGET_VERSION, target)
    write_files(destination / "base", {**base, INVENTORY: base_inventory})
    write_files(destination / "target", {**target, INVENTORY: target_inventory})
    (destination / FULL_ASSET).write_bytes(full_bytes)

    release = {
        "schemaVersion": 1,
        "version": TARGET_VERSION,
        "tag": f"v{TARGET_VERSION}",
        "eyebrow": "WINDOWS DELTA REHEARSAL",
        "title": f"Colosseum {TARGET_VERSION}",
        "summary": "Private update fixture.",
        "installer": {"asset": FULL_ASSET, "size": len(full_bytes), "sha256": digest(full_bytes)},
        "minimumUpdaterVersion": BASE_VERSION,
        "notesUrl": f"https://getcolosseum.world/releases/v{TARGET_VERSION}",
        "highlights": [{"kind": "feature", "section": "UPDATE", "title": "Rehearsal", "body": "Fixture only."}],
        "artwork": [],
    }
    manifest = json_bytes(release)
    (destination / MANIFEST).write_bytes(manifest)

    delta = destination / DELTA_ASSET
    with ZipFile(delta, "x", compression=ZIP_DEFLATED) as archive:
        archive.writestr(INVENTORY, target_inventory)
        for name, data in sorted(target.items()):
            if base.get(name) != data:
                archive.writestr(name, data)
    delta_bytes = delta.read_bytes()
    descriptor = {
        "schemaVersion": 1,
        "baseVersion": BASE_VERSION,
        "baseInventorySha256": digest(base_inventory),
        "targetVersion": TARGET_VERSION,
        "releaseManifestSha256": digest(manifest),
        "targetInventorySha256": digest(target_inventory),
        "asset": {"name": delta.name, "size": len(delta_bytes), "sha256": digest(delta_bytes)},
    }
    (destination / DESCRIPTOR).write_bytes(json_bytes(descriptor))
    with tempfile.TemporaryDirectory(prefix="colosseum-delta-signing-") as temp:
        keys = Path(temp)
        trust_key = keys / "trusted-fixture.pem"
        other_key = keys / "other-fixture.pem"
        public = generate_key(args.openssl, trust_key)
        check(public != generate_key(args.openssl, other_key), "fixture signing keys must differ")
        sign(args.openssl, trust_key, destination / MANIFEST, destination / (MANIFEST + ".sig"))
        sign(args.openssl, trust_key, destination / DESCRIPTOR, destination / (DESCRIPTOR + ".sig"))
        sign(args.openssl, other_key, destination / DESCRIPTOR, destination / "untrusted.sig")
    (destination / "fixture-key.hex").write_text(public.hex() + "\n", encoding="ascii")
    print(json.dumps({
        "baseInventorySha256": descriptor["baseInventorySha256"],
        "targetInventorySha256": descriptor["targetInventorySha256"],
        "deltaSha256": descriptor["asset"]["sha256"],
        "fullFixtureSha256": release["installer"]["sha256"],
        "signerPublicKeyHex": public.hex(),
    }, indent=2))


def snapshot(root):
    files = {}
    for path in sorted(root.rglob("*")):
        attributes = getattr(path.lstat(), "st_file_attributes", 0)
        check(not attributes & stat.FILE_ATTRIBUTE_REPARSE_POINT, "fixture contains a reparse point")
        if path.is_file():
            files[path.relative_to(root).as_posix()] = digest(path.read_bytes())
    return files


def await_condition(predicate, message, seconds=12):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        if predicate():
            return
        time.sleep(0.05)
    raise RuntimeError(message)


def launch_log(path):
    if path.is_file():
        return path.read_text(encoding="ascii").splitlines()
    return []


def wait_for_process_exit(pid):
    from ctypes import wintypes

    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel.OpenProcess.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.DWORD]
    kernel.OpenProcess.restype = wintypes.HANDLE
    kernel.WaitForSingleObject.argtypes = [wintypes.HANDLE, wintypes.DWORD]
    kernel.WaitForSingleObject.restype = wintypes.DWORD
    kernel.CloseHandle.argtypes = [wintypes.HANDLE]
    handle = kernel.OpenProcess(0x00100000, False, pid)
    if not handle:
        check(ctypes.get_last_error() == 87, "could not inspect held fixture process")
        return
    try:
        check(kernel.WaitForSingleObject(handle, 5000) == 0, "held fixture did not exit")
    finally:
        kernel.CloseHandle(handle)


def run_transaction(args, root, case):
    fixtures = args.fixtures.resolve()
    programs = root / "Programs"
    app = programs / "Colosseum"
    helper = programs / "Colosseum.__updater" / "colosseum-update.exe"
    profile = root / "Profile"
    log = root / "fixture-launch.log"
    control = root / "release-held-child"
    payload = root / DELTA_ASSET
    shutil.copytree(fixtures / "base", app)
    import winreg

    registry_key = r"Software\Microsoft\Windows\CurrentVersion\Uninstall\Colosseum"
    try:
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, registry_key) as entry:
            registered, _ = winreg.QueryValueEx(entry, "InstallLocation")
    except FileNotFoundError:
        registered = None
    check(not registered or Path(registered).resolve() != app.resolve(),
          "refusing to modify a registered Windows installation")
    helper.parent.mkdir()
    shutil.copy2(args.helper, helper)
    shutil.copy2(fixtures / DELTA_ASSET, payload)
    unmanaged = {"uninstall.exe": b"retained installer-owned bytes\n",
                 "userdata/legacy-progress.dat": b"retained unmanaged reading progress\n"}
    write_files(app, unmanaged)
    write_files(profile, {"settings.ini": b"[fixture]\nkey=preserve-me\n",
                          "library/reading-progress.dat": b"chapter=12\n"})
    if case == "wrong-base":
        (app / "qml/Main.qml").write_bytes(b"// Rehearsal differing base\n")
    if case in {"unsupported", "full-stage-unknown-base"}:
        (app / INVENTORY).unlink()
    if case == "corrupt-payload":
        with payload.open("ab") as stream:
            stream.write(b"damage after signing")
    before = snapshot(app)
    initial_profile = snapshot(profile)
    env = {key: value for key, value in os.environ.items() if not key.startswith("COLOSSEUM_")}
    env.update(QT_FORCE_STDERR_LOGGING="1", COLOSSEUM_DELTA_FIXTURE_LOG=str(log),
               COLOSSEUM_DELTA_FIXTURE_MODE={"failed-health": "fail", "interruption": "hold"}.get(case, "ack"),
               COLOSSEUM_DELTA_FIXTURE_RELEASE=str(control))
    if args.runtime_dll_dir:
        env["PATH"] = str(args.runtime_dll_dir.resolve()) + os.pathsep + env.get("PATH", "")
    if case in {"full-stage-retention", "full-stage-corrupt", "full-stage-unknown-base"}:
        full_stage = programs / "Colosseum.__update-new"
        shutil.copytree(fixtures / "target", full_stage)
        if case == "full-stage-corrupt":
            (full_stage / "qml/Main.qml").write_bytes(b"damaged full stage")
        initial_stage = snapshot(full_stage)
        with (root / "helper.log").open("wb") as output:
            result = subprocess.run([helper, "--preserve-full"], env=env, cwd=helper.parent,
                                    stdout=output, stderr=output, timeout=20).returncode
        if case == "full-stage-retention":
            check(result == 0, "full staging did not preserve unmanaged files")
            expected = {**initial_stage, **{name: before[name] for name in unmanaged}}
        else:
            expected_status = 3 if case == "full-stage-unknown-base" else 1
            check(result == expected_status, f"{case}: unexpected full staging result {result}")
            expected = initial_stage
        check(snapshot(full_stage) == expected, f"{case}: unexpected full staging tree")
        check(snapshot(app) == before and snapshot(profile) == initial_profile,
              f"{case}: active installation or isolated profile changed")
        return {"case": case, "helperExit": result, "stagedHashes": snapshot(full_stage),
                "installHashes": before, "profileHashes": initial_profile}
    old_exe = app / EXECUTABLE
    with subprocess.Popen([old_exe, "--fixture-version"], stdout=subprocess.PIPE, env=env) as parent:
        stdout, _ = parent.communicate(timeout=8)
        check(parent.returncode == 0 and stdout.strip() == BASE_VERSION.encode(), "wrong baseline fixture")
        exited_pid = parent.pid
    signature = fixtures / ("untrusted.sig" if case == "untrusted" else DESCRIPTOR + ".sig")
    manifest_signature = fixtures / (MANIFEST + ".sig")
    if case == "corrupt-release":
        signature_bytes = bytearray(manifest_signature.read_bytes())
        signature_bytes[0] ^= 1
        manifest_signature = root / "corrupt-release.sig"
        manifest_signature.write_bytes(signature_bytes)
    command = [
        helper, "--apply", payload, fixtures / DESCRIPTOR, signature,
        fixtures / MANIFEST, manifest_signature, str(exited_pid),
    ]
    journal = helper.parent / "delta-journal"
    fallback = helper.parent / "delta-fallback"
    backup = programs / "Colosseum.__delta-old"
    checkpoint = None
    with (root / "helper.log").open("wb") as output:
        if case == "interruption":
            with subprocess.Popen(command, env=env, cwd=helper.parent, stdout=output, stderr=output) as interrupted:
                try:
                    await_condition(lambda: any(r.startswith(TARGET_VERSION + " health ")
                                                for r in launch_log(log)),
                                    "candidate never reached the pending-health checkpoint")
                    health = next(r for r in launch_log(log) if r.startswith(TARGET_VERSION + " health "))
                    child_pid = int(health.split()[-1])
                    checkpoint = {
                        "journal": journal.read_text(encoding="ascii").splitlines(),
                        "backupHashes": snapshot(backup),
                        "liveHashes": snapshot(app),
                    }
                    check(checkpoint["journal"] == ["trial", TARGET_VERSION], "interruption is outside trial")
                    check(checkpoint["backupHashes"] == before, "interrupted trial backup differs from original")
                    check(checkpoint["liveHashes"].get(EXECUTABLE) ==
                          digest((fixtures / "target" / EXECUTABLE).read_bytes()),
                          "interrupted trial did not activate target")
                    check(interrupted.poll() is None, "helper exited before interruption")
                    interrupted.kill()
                    interrupted.wait(timeout=8)
                finally:
                    control.touch()
                    if interrupted.poll() is None:
                        interrupted.kill()
                        interrupted.wait(timeout=8)
            wait_for_process_exit(child_pid)
            recovered = subprocess.run([helper], env=env, cwd=helper.parent, stdout=output,
                                       stderr=output, timeout=45)
            result = recovered.returncode
        else:
            result = subprocess.run(command, env=env, cwd=helper.parent, stdout=output,
                                    stderr=output, timeout=45).returncode

    expected_exit = {"success": 0, "corrupt-release": 1, "interruption": 0}.get(case, 2)
    check(result == expected_exit, f"{case}: unexpected helper exit {result}")
    diagnostics = (root / "helper.log").read_text(encoding="utf8", errors="replace")
    if case == "corrupt-release":
        check("DELTA REJECTED signature" in diagnostics, "invalid release signature did not fail authentication")
    if case in {"corrupt-payload", "untrusted", "wrong-base", "unsupported", "failed-health"}:
        reason = {"corrupt-payload": "payload", "untrusted": "signature", "wrong-base": "base_files",
                  "unsupported": "base", "failed-health": "boot"}[case]
        check(f"DELTA FALLBACK {reason} state=1 recovered=1" in diagnostics,
              f"{case}: fallback handoff failed")
    if case in {"success", "corrupt-release"}:
        check(not fallback.exists(), f"{case}: unexpected full fallback flag")
    else:
        check(fallback.read_text(encoding="ascii") == TARGET_VERSION, f"{case}: wrong fallback target")
    check(not journal.exists() and not any(programs.glob("Colosseum.__delta-*")),
          f"{case}: staged or rollback files stranded")
    expected = before
    wanted = BASE_VERSION
    if case == "success":
        expected = {**snapshot(fixtures / "target"), **{name: before[name] for name in unmanaged}}
        wanted = TARGET_VERSION
    check(snapshot(app) == expected, f"{case}: installed tree differs from expected")
    check(snapshot(profile) == initial_profile, f"{case}: isolated profile changed")
    output = subprocess.check_output([app / EXECUTABLE, "--fixture-version"], env=env, timeout=8)
    check(output.strip() == wanted.encode(), f"{case}: version does not boot")
    if case in {"success", "failed-health", "interruption"}:
        check(any(row.startswith(TARGET_VERSION + " health ") for row in launch_log(log)),
              f"{case}: test child never observed health challenge")
    if case in {"corrupt-payload", "untrusted", "corrupt-release", "wrong-base",
                "unsupported", "failed-health", "interruption"}:
        await_condition(lambda: any(row.startswith(BASE_VERSION + " normal ") for row in launch_log(log)),
                        f"{case}: restored version was not relaunched")
    return {"case": case, "helperExit": result, "version": wanted,
            "installHashes": snapshot(app), "profileHashes": initial_profile,
            "launches": launch_log(log), "interruptedAt": checkpoint}


def rehearse(args):
    check(os.name == "nt", "the direct update helper rehearsal requires Windows")
    check(digest(args.helper.read_bytes()) == args.helper_sha256, "staged helper hash differs")
    root = args.output.resolve()
    root.mkdir()
    cases = args.case or ["success", "corrupt-payload", "untrusted", "corrupt-release", "wrong-base",
                          "unsupported", "failed-health", "interruption", "full-stage-retention", "full-stage-corrupt",
                          "full-stage-unknown-base"]
    results = []
    for case in cases:
        results.append(run_transaction(args, root / case, case))
        (root / "receipt.json").write_bytes(json_bytes(results))
        print(case, "pass", flush=True)


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    sub = cli.add_subparsers(required=True)
    fixture = sub.add_parser("prepare")
    fixture.add_argument("--openssl", type=Path, required=True)
    fixture.add_argument("--old-fixture", type=Path, required=True)
    fixture.add_argument("--new-fixture", type=Path, required=True)
    fixture.add_argument("--output", type=Path, required=True)
    fixture.set_defaults(run=prepare)
    check_run = sub.add_parser("run")
    check_run.add_argument("--helper", type=Path, required=True)
    check_run.add_argument("--helper-sha256", required=True)
    check_run.add_argument("--runtime-dll-dir", type=Path)
    check_run.add_argument("--fixtures", type=Path, required=True)
    check_run.add_argument("--output", type=Path, required=True)
    check_run.add_argument("--case", action="append",
                           choices=["success", "corrupt-payload", "untrusted", "corrupt-release", "wrong-base",
                                    "unsupported", "failed-health", "interruption", "full-stage-retention", "full-stage-corrupt",
                          "full-stage-unknown-base"])
    check_run.set_defaults(run=rehearse)
    args = cli.parse_args()
    args.run(args)


if __name__ == "__main__":
    main()
