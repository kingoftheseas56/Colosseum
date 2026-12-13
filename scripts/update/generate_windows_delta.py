#!/usr/bin/env python3
"""Build the Windows install inventory and a signed changed-file release asset."""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import stat
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile

from generate_update_manifest import canonical_version, sha256_file, sign_raw

INVENTORY = "windows-install-inventory.json"
DESCRIPTOR = "colosseum-windows-delta-v1.json"
IGNORED = {INVENTORY, "uninstall.exe"}
REQUIRED = {"native/build-msvc/colosseum.exe", "qml/main.qml"}
DEVICE = re.compile(r"(?:con|prn|aux|nul|conin\$|conout\$|(?:com|lpt)[0-9¹²³])$", re.I)


def safe_path(path: str) -> bool:
    return 0 < len(path) <= 1024 and all(
        0 < len(part) <= 255 and part not in {".", ".."}
        and not part.startswith(" ") and not part.endswith((" ", "."))
        and not any(ord(c) < 32 or c in '\\:"<>|?*' for c in part)
        and DEVICE.fullmatch(part.split(".")[0].strip()) is None
        for part in path.split("/")
    )


def digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def json_bytes(value: dict) -> bytes:
    return (json.dumps(value, ensure_ascii=False, sort_keys=True,
                       separators=(",", ":")) + "\n").encode("utf-8")


def regular_tree(root: Path, directory: Path, seen: set[str]) -> list[dict]:
    files = []
    for node in sorted(directory.iterdir()):
        path = node.relative_to(root).as_posix()
        folded = path.casefold()
        info = node.lstat()
        if not safe_path(path) or folded in seen:
            raise ValueError(f"unsafe or duplicate Windows path: {path}")
        if stat.S_ISLNK(info.st_mode) or getattr(info, "st_file_attributes", 0) & 0x400:
            raise ValueError(f"reparse point in package: {path}")
        seen.add(folded)
        if stat.S_ISDIR(info.st_mode):
            if folded in IGNORED:
                raise ValueError(f"reserved file is a directory: {path}")
            files.extend(regular_tree(root, node, seen))
        elif stat.S_ISREG(info.st_mode):
            if folded not in IGNORED:
                size, sha256 = sha256_file(node)
                if size > 2 * 1024**3:
                    raise ValueError(f"package file is too large: {path}")
                files.append({"path": path, "size": size, "sha256": sha256})
        else:
            raise ValueError(f"unsupported package entry: {path}")
    return files


def inventory(stage: Path, version: str) -> bytes:
    files = sorted(regular_tree(stage, stage, set()), key=lambda item: item["path"].casefold())
    paths = {entry["path"].casefold() for entry in files}
    if not REQUIRED.issubset(paths) or len(paths) > 40000:
        raise ValueError("not a complete Windows stage")
    data = json_bytes({"schemaVersion": 1, "version": canonical_version(version), "files": files})
    if len(data) > 8 * 1024**2:
        raise ValueError("Windows inventory exceeds the compatible limit")
    return data


def build_delta(base_inventory: Path, target_stage: Path, manifest_path: Path,
                key: Path, output: Path) -> None:
    manifest_bytes = manifest_path.read_bytes()
    manifest = json.loads(manifest_bytes)
    base_bytes = base_inventory.read_bytes()
    base = json.loads(base_bytes)
    base_version = canonical_version(base["version"])
    target_version = canonical_version(manifest["version"])
    base_tuple = tuple(map(int, base_version.split(".")))
    target_tuple = tuple(map(int, target_version.split(".")))
    if base_tuple < (1, 7, 0) or target_tuple <= base_tuple or manifest["schemaVersion"] != 1:
        raise ValueError("delta requires an eligible bootstrap and a later Windows release")
    if base["schemaVersion"] != 1 or len(base_bytes) > 8 * 1024**2:
        raise ValueError("incompatible baseline inventory")
    target_bytes = (target_stage / INVENTORY).read_bytes()
    if target_bytes != inventory(target_stage, target_version):
        raise ValueError("target inventory differs from the actual packaged stage")
    names = {entry["path"].casefold(): entry for entry in base["files"]}
    output.mkdir(parents=True, exist_ok=True)
    asset_name = f"Colosseum-{base_version}-to-{target_version}-win-x64-delta.zip"
    asset_path = output / asset_name
    desc_path = output / DESCRIPTOR
    sig_path = output / (DESCRIPTOR + ".sig")
    if any(path.exists() for path in (asset_path, desc_path, sig_path)):
        raise ValueError("delta release output already exists")
    try:
        with ZipFile(asset_path, "x", ZIP_DEFLATED, allowZip64=False) as out:
            out.writestr(INVENTORY, target_bytes)
            for entry in json.loads(target_bytes)["files"]:
                if names.get(entry["path"].casefold()) != entry:
                    out.write(target_stage / entry["path"], entry["path"])
        size, sha256 = sha256_file(asset_path)
        if size >= manifest["installer"]["size"] or size > 1024**3:
            raise ValueError("the changed-file asset must be smaller than the signed full installer")
        data = json_bytes({
            "schemaVersion": 1,
            "baseVersion": base_version,
            "baseInventorySha256": digest(base_bytes),
            "targetVersion": target_version,
            "targetInventorySha256": digest(target_bytes),
            "releaseManifestSha256": digest(manifest_bytes),
            "asset": {"name": asset_name, "size": size, "sha256": sha256},
        })
        signature = sign_raw(data, key)
        with desc_path.open("xb") as file:
            file.write(data)
        with sig_path.open("xb") as file:
            file.write(signature)
    except Exception:
        for path in (asset_path, desc_path, sig_path):
            path.unlink(missing_ok=True)
        raise


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="mode", required=True)
    generate = commands.add_parser("inventory")
    generate.add_argument("--stage", type=Path, required=True)
    generate.add_argument("--version", required=True)
    delta = commands.add_parser("delta")
    delta.add_argument("--base-inventory", type=Path, required=True)
    delta.add_argument("--target-stage", type=Path, required=True)
    delta.add_argument("--manifest", type=Path, required=True)
    delta.add_argument("--key", type=Path, required=True)
    delta.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    if args.mode == "inventory":
        data = inventory(args.stage, args.version)
        with (args.stage / INVENTORY).open("xb") as file:
            file.write(data)
    else:
        build_delta(args.base_inventory, args.target_stage, args.manifest, args.key, args.output)


if __name__ == "__main__":
    main()
