#!/usr/bin/env python3
"""Android APK artifact qualification for the Beta lane (WT-12).

Adapted from Alpha scripts/android/release_apk.py. This tool never builds, signs, installs,
publishes or dispatches CI. It records honest provenance for an APK that was already built by
scripts/android/build_apk.sh (or a local lane):

  inspect     structural ZIP/ELF checks: unique EOCD, no duplicate members, arm64-v8a-only
              native libraries that are AArch64 ELF64 with >=16 KiB PT_LOAD alignment, optional
              Nuvio engine member hash against the verified prefix, optional stripped-section
              checks for the two Colosseum app libraries, and the signing state (APK Signing
              Block / v1 JAR members) reported - or rejected with --require-unsigned.
  identity    parse `aapt dump badging` output and compare package/versionCode/versionName with
              the expected identity; the package must be inside the Colosseum lanes (default:
              the authorized Beta world.getcolosseum.app.beta, see native/cmake/AndroidPackageIdentity.cmake).
  upgrade     compare verified production ARM64 APKs for package, signing and version
              continuity, then report final signed candidate size.
  snapshot    source provenance: commit, tree, index digest, and - instead of pretending the
              tracked tree alone describes the artifact - the list and digest of dirty tracked
              files plus an optional overlay manifest ({"files":[{"path","sha256"}]}) whose
              hashes must match the composed working tree.
  provenance  combine an inspect receipt, identity, before/after snapshots and the APK hash.

A cloud/debug-signed APK is NOT update-compatible with the installed phone's signer; the
receipt states the signer status it observed and never claims update compatibility.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import struct
import subprocess
import sys
import zipfile
from pathlib import Path

BETA_PACKAGE = "world.getcolosseum.app.beta"
PRODUCTION_PACKAGE = "world.getcolosseum.app"
APK_SIG_MAGIC = b"APK Sig Block 42"
ENGINE_MEMBER = "lib/arm64-v8a/libnuvio_engine.so"
APP_NATIVE_LIBRARY_MEMBERS = frozenset((
    "lib/arm64-v8a/libcolosseum_arm64-v8a.so",
    "lib/arm64-v8a/libcolosseum_nuvio_host_arm64-v8a.so",
))
PACKAGE_LANES = (
    re.compile(r"world[.]getcolosseum[.]app([.][a-z][a-z0-9_]*)?"),
    re.compile(r"org[.]qtproject[.]example([.]colosseum([.][a-z][a-z0-9_]*)?)?"),
)
MAX_VERSION_CODE = 2_100_000_000


# ---- identity -------------------------------------------------------------------------

def validate_package(package: str) -> None:
    if not re.fullmatch(r"[a-z][a-z0-9_]*([.][a-z][a-z0-9_]*)+", package or ""):
        raise ValueError(f"invalid Android package id: {package!r}")
    if not any(lane.fullmatch(package) for lane in PACKAGE_LANES):
        raise ValueError(f"package {package!r} is outside the Colosseum lanes")


def validate_version_code(raw) -> int:
    if not re.fullmatch(r"[1-9][0-9]*", str(raw)):
        raise ValueError("version code must be a positive decimal integer")
    value = int(raw)
    if value > MAX_VERSION_CODE:
        raise ValueError(f"version code must be <= {MAX_VERSION_CODE}")
    return value


def parse_aapt_identity(output: str) -> dict:
    match = re.search(r"^package: name='([^']+)' versionCode='([0-9]+)' versionName='([^']*)'",
                      output, re.MULTILINE)
    if not match:
        raise ValueError("aapt did not report a parseable package identity")
    return {"package": match.group(1), "versionCode": int(match.group(2)),
            "versionName": match.group(3)}


def check_identity(identity: dict, package: str, version_code=None, version_name=None) -> dict:
    validate_package(package)
    if identity["package"] != package:
        raise ValueError(f"APK package {identity['package']!r} != expected {package!r}")
    validate_version_code(identity["versionCode"])
    if version_code is not None and identity["versionCode"] != validate_version_code(version_code):
        raise ValueError(f"APK versionCode {identity['versionCode']} != expected {version_code}")
    if version_name is not None and identity["versionName"] != version_name:
        raise ValueError(f"APK versionName {identity['versionName']!r} != expected {version_name!r}")
    return identity


def upgrade_identity(badging: str, signing: str) -> dict:
    identity = parse_aapt_identity(badging)
    check_identity(identity, PRODUCTION_PACKAGE)
    if re.search(r"^application-debuggable\s*$", badging, re.MULTILINE):
        raise ValueError("production upgrade cannot be debuggable")
    minimum = re.search(r"^sdkVersion:'([0-9]+)'", badging, re.MULTILINE)
    native = re.search(r"^native-code: (.+)$", badging, re.MULTILINE)
    signer = re.findall(r"^Signer #\d+ certificate SHA-256 digest: ([a-fA-F0-9]{64})$",
                        signing, re.MULTILINE)
    if minimum is None or native is None or "'arm64-v8a'" not in native[1]:
        raise ValueError("production APK must report minSdk and support arm64-v8a")
    if len(signer) != 1:
        raise ValueError("production APK must have exactly one verified signing certificate")
    return {**identity, "minSdk": int(minimum[1]), "signerSha256": signer[0].lower()}


def compare_upgrade(previous: dict, candidate: dict, version: str) -> None:
    if candidate["versionName"] != version:
        raise ValueError(f"APK versionName {candidate['versionName']!r} != release version {version!r}")
    if candidate["versionCode"] <= previous["versionCode"]:
        raise ValueError("production upgrade requires an increasing versionCode")
    if candidate["signerSha256"] != previous["signerSha256"]:
        raise ValueError("candidate signer differs from the previous public APK")
    if candidate["minSdk"] > previous["minSdk"]:
        raise ValueError("candidate excludes Android versions supported by the previous APK")


def verify_upgrade(previous: Path, candidate: Path, version: str, tools: Path, java: str) -> dict:
    aapt = tools / ("aapt.exe" if sys.platform == "win32" else "aapt")
    apksigner = tools / "lib/apksigner.jar"

    def read(apk: Path) -> tuple[dict, bool]:
        badging = subprocess.check_output([str(aapt), "dump", "badging", str(apk)], encoding="utf-8")
        signing = subprocess.check_output([java, "-jar", str(apksigner), "verify", "--print-certs", str(apk)],
                                          encoding="utf-8")
        identity = upgrade_identity(badging, signing)
        with apk.open("rb") as stream:
            identity["sha256"] = hashlib.file_digest(stream, "sha256").hexdigest()
        arm64_only = re.search(r"^native-code: 'arm64-v8a'[ \t]*$", badging, re.MULTILINE) is not None
        return identity, arm64_only

    baseline, baseline_arm64_only = read(previous)
    target, target_arm64_only = read(candidate)
    compare_upgrade(baseline, target, version)
    if baseline_arm64_only and target_arm64_only:
        reporter = Path(__file__).resolve().parents[2] / "tools/package_size.py"
        subprocess.run([sys.executable, str(reporter), "android", str(candidate)], stdout=sys.stderr, check=True)
    else:
        print("ANDROID_SIZE_SKIPPED size comparison requires single-ABI ARM64 APKs", file=sys.stderr)
    return {"previous": baseline, "candidate": target}


# ---- ZIP / ELF inspection (from Alpha release_apk.py) -----------------------------------

def find_eocd(data: bytes) -> tuple[int, int, int]:
    start = max(0, len(data) - (65535 + 22))
    found = []
    pos = data.rfind(b"PK\x05\x06", start)
    while pos >= start:
        if pos + 22 <= len(data):
            comment = struct.unpack_from("<H", data, pos + 20)[0]
            if pos + 22 + comment == len(data):
                found.append(pos)
        pos = data.rfind(b"PK\x05\x06", start, pos)
    if len(found) != 1:
        raise ValueError("APK has no unique valid ZIP EOCD")
    pos = found[0]
    disk, cd_disk, disk_entries, entries, size, offset = struct.unpack_from("<HHHHII", data, pos + 4)
    if disk or cd_disk or disk_entries != entries:
        raise ValueError("multi-disk ZIP is unsupported")
    if entries == 0xFFFF or size == 0xFFFFFFFF or offset == 0xFFFFFFFF:
        raise ValueError("ZIP64 APK is unsupported by this verifier")
    if offset + size != pos:
        raise ValueError("ZIP central directory bounds are inconsistent")
    return pos, offset, size


def has_apk_signing_block(data: bytes, central_offset: int) -> bool:
    if central_offset < 24:
        return False
    footer = data[central_offset - 24:central_offset]
    if footer[8:] != APK_SIG_MAGIC:
        return False
    size = struct.unpack_from("<Q", footer, 0)[0]
    start = central_offset - size - 8
    if size < 24 or start < 0 or start + 8 > central_offset - 24:
        raise ValueError("malformed APK Signing Block size")
    if struct.unpack_from("<Q", data, start)[0] != size:
        raise ValueError("APK Signing Block size fields disagree")
    return True


def has_jar_signatures(names: list[str]) -> bool:
    for name in names:
        upper = name.upper()
        if upper.startswith("META-INF/"):
            leaf = upper.rsplit("/", 1)[-1]
            if leaf.endswith((".SF", ".RSA", ".DSA", ".EC")) or leaf.startswith("SIG-"):
                return True
    return False


def _elf_receipt(name: str, blob: bytes, abi: str = "arm64-v8a") -> dict:
    if abi == "armeabi-v7a":
        if len(blob) < 52 or blob[:6] != b"\x7fELF\x01\x01":
            raise ValueError(f"{name} is not little-endian ELF32")
        e_type, machine = struct.unpack_from("<HH", blob, 16)
        flags = struct.unpack_from("<I", blob, 36)[0]
        if e_type != 3 or machine != 40:
            raise ValueError(f"{name} is not an ARM shared object")
        if flags & 0xff000000 != 0x05000000 or flags & 0x400:
            raise ValueError(f"{name} is not Android ARM EABI5 soft-float ABI")
        phoff = struct.unpack_from("<I", blob, 28)[0]
        phentsize, phnum = struct.unpack_from("<HH", blob, 42)
        if phentsize < 32 or not phnum or phoff < 52 or phoff + phentsize * phnum > len(blob):
            raise ValueError(f"{name} has invalid ELF32 program headers")
        aligns = []
        for i in range(phnum):
            t, offset, vaddr, _, filesz, memsz, _, align = struct.unpack_from(
                "<8I", blob, phoff + i * phentsize)
            if t != 1:
                continue
            # 16 KiB Android page-size compatibility is a 64-bit requirement.
            # The TCL is 32-bit; still require congruent, power-of-two >=4 KiB loads.
            if align < 4096 or align & (align - 1) or offset % align != vaddr % align:
                raise ValueError(f"{name} has invalid ARM32 PT_LOAD alignment")
            if filesz > memsz or (filesz and offset + filesz > len(blob)):
                raise ValueError(f"{name} has invalid ARM32 PT_LOAD file range")
            aligns.append(align)
        if not aligns:
            raise ValueError(f"{name} lacks PT_LOAD segments")
        return {"path": name, "bytes": len(blob), "sha256": hashlib.sha256(blob).hexdigest(),
                "ptLoadAlignments": aligns}
    if abi != "arm64-v8a":
        raise ValueError(f"unsupported APK qualification ABI: {abi}")
    if len(blob) < 64 or blob[:4] != b"\x7fELF" or blob[4] != 2 or blob[5] != 1:
        raise ValueError(f"{name} is not little-endian ELF64")
    if struct.unpack_from("<H", blob, 18)[0] != 183:
        raise ValueError(f"{name} is not AArch64")
    phoff = struct.unpack_from("<Q", blob, 32)[0]
    phentsize, phnum = struct.unpack_from("<HH", blob, 54)
    if phentsize < 56 or phnum == 0 or phoff + phentsize * phnum > len(blob):
        raise ValueError(f"{name} has invalid ELF program headers")
    aligns = []
    for i in range(phnum):
        off = phoff + i * phentsize
        if struct.unpack_from("<I", blob, off)[0] == 1:
            offset, vaddr, _, filesz, memsz, align = struct.unpack_from("<6Q", blob, off + 8)
            if align < 16384:
                raise ValueError(f"{name} has PT_LOAD alignment below 16 KiB")
            if align & (align - 1):
                raise ValueError(f"{name} has PT_LOAD alignment that is not a power of two")
            if offset % align != vaddr % align:
                raise ValueError(f"{name} has incongruent PT_LOAD file offset and virtual address")
            if filesz > memsz:
                raise ValueError(f"{name} PT_LOAD file size exceeds memory size")
            # Memory-only segments have no file range to validate.
            if filesz and offset + filesz > len(blob):
                raise ValueError(f"{name} has PT_LOAD file range outside the ELF")
            aligns.append(align)
    if not aligns:
        raise ValueError(f"{name} has PT_LOAD alignment below 16 KiB")
    return {"path": name, "bytes": len(blob), "sha256": hashlib.sha256(blob).hexdigest(),
            "ptLoadAlignments": aligns}


def _elf_section_names(name: str, blob: bytes) -> list[bytes]:
    """Read ELF64 section names after validating the section and string-table bounds."""
    if len(blob) < 64:
        raise ValueError(f"{name} is too short for an ELF64 header")
    section_offset = struct.unpack_from("<Q", blob, 40)[0]
    entry_size, section_count, name_table_index = struct.unpack_from("<HHH", blob, 58)
    if section_offset == 0:
        if section_count == 0 and name_table_index == 0:
            return []
        raise ValueError(f"{name} has inconsistent ELF section header metadata")
    if entry_size < 64 or section_offset > len(blob) - 64:
        raise ValueError(f"{name} has invalid ELF section header table bounds")

    first = struct.unpack_from("<IIQQQQIIQQ", blob, section_offset)
    if section_count == 0:
        section_count = first[5]  # Extended section count is in section zero's sh_size.
        if section_count == 0:
            raise ValueError(f"{name} has invalid ELF section header table bounds")
    if name_table_index == 0xFFFF:
        name_table_index = first[6]  # Extended string-table index is in section zero's sh_link.
    if section_count > (len(blob) - section_offset) // entry_size:
        raise ValueError(f"{name} has invalid ELF section header table bounds")
    if name_table_index == 0 or name_table_index >= section_count:
        raise ValueError(f"{name} has invalid ELF section name string table index")

    def section_header(index: int) -> tuple[int, ...]:
        offset = section_offset + index * entry_size
        return struct.unpack_from("<IIQQQQIIQQ", blob, offset)

    string_header = section_header(name_table_index)
    if string_header[1] != 3:  # SHT_STRTAB
        raise ValueError(f"{name} ELF section name table is not a string table")
    string_offset, string_size = string_header[4], string_header[5]
    if string_offset > len(blob) or string_size > len(blob) - string_offset:
        raise ValueError(f"{name} has invalid ELF section name string table bounds")
    string_table = blob[string_offset:string_offset + string_size]
    if not string_table or string_table[0] != 0:
        raise ValueError(f"{name} has malformed ELF section name string table")

    names = []
    for index in range(section_count):
        name_offset = section_header(index)[0]
        if name_offset >= len(string_table):
            raise ValueError(f"{name} has invalid ELF section name offset")
        name_end = string_table.find(b"\0", name_offset)
        if name_end < 0:
            raise ValueError(f"{name} has unterminated ELF section name")
        names.append(string_table[name_offset:name_end])
    return names


def inspect_apk(apk_path: str, engine_library: str | None = None,
                require_unsigned: bool = False, require_stripped_app_libs: bool = False,
                abi: str = "arm64-v8a", stream_engine: str | None = None) -> dict:
    if abi not in ("arm64-v8a", "armeabi-v7a"):
        raise ValueError(f"unsupported APK qualification ABI: {abi}")
    if abi == "armeabi-v7a" and require_stripped_app_libs:
        raise ValueError("ARM32 experiment does not qualify stripped release libraries")
    engine_member = f"lib/{abi}/libnuvio_engine.so"
    if stream_engine:
        if engine_library or abi != "arm64-v8a":
            raise ValueError("expected exactly one Android ARM64 playback engine")
        engine_member = f"lib/{abi}/libcolosseum_stream.so"
    app_members = frozenset((f"lib/{abi}/libcolosseum_{abi}.so",
                             f"lib/{abi}/libcolosseum_nuvio_host_{abi}.so"))
    path = Path(apk_path)
    data = path.read_bytes()
    _, cd_offset, _ = find_eocd(data)
    signing_block = has_apk_signing_block(data, cd_offset)
    external_v4 = Path(str(path) + ".idsig").exists() or path.with_suffix(".idsig").exists()
    try:
        with zipfile.ZipFile(path, "r") as zf:
            bad = zf.testzip()
            if bad:
                raise ValueError(f"corrupt ZIP member: {bad}")
            infos = zf.infolist()
            names = [item.filename for item in infos]
            if len(names) != len(set(names)):
                raise ValueError("duplicate ZIP member names are not accepted")
            if "AndroidManifest.xml" not in names:
                raise ValueError("APK lacks AndroidManifest.xml")
            if stream_engine:
                if f"lib/{abi}/libnuvio_engine.so" in names:
                    raise ValueError("unexpected legacy playback engine in Colosseum APK")
                for asset in ("panels.onnx", "bubbles.onnx", "words.onnx", "sounds.onnx",
                              "words.txt", "NOTICE.txt", "Apache-2.0.txt"):
                    member = "assets/cinematic/" + asset
                    if member not in names or not zf.getinfo(member).file_size:
                        raise ValueError(f"missing Cinematic Reading asset: {asset}")
            jar_signatures = has_jar_signatures(names)
            abis, libs, app_library_blobs = set(), [], {}
            for info in infos:
                if not info.filename.startswith("lib/"):
                    if abi == "armeabi-v7a" and info.filename.endswith(".so"):
                        raise ValueError(f"unexpected native library outside lib/: {info.filename}")
                    continue
                parts = info.filename.split("/")
                if len(parts) < 3 or not parts[1]:
                    raise ValueError(f"invalid native-library path: {info.filename}")
                abis.add(parts[1])
                if parts[1] != abi:
                    raise ValueError(f"unexpected native ABI in APK: {parts[1]}")
                if re.fullmatch(r"lib/[^/]+/[^/]+[.]so", info.filename):
                    blob = zf.read(info)
                    libs.append(_elf_receipt(info.filename, blob, abi))
                    if info.filename in app_members:
                        app_library_blobs[info.filename] = blob
                    if abi == "armeabi-v7a":
                        markers = (b"NUVIO_ANDROID_PROOF=", b"proofWorkerStarted",
                                   b"proofWorkerFinished", b"__proofNativeCrash")
                        if any(marker in blob for marker in markers):
                            raise ValueError(f"proof hooks in normal ARM32 APK: {info.filename}")
                elif abi == "armeabi-v7a" and not info.is_dir():
                    raise ValueError(f"unexpected native member path: {info.filename}")
    except zipfile.BadZipFile as exc:
        raise ValueError(f"malformed APK ZIP: {exc}") from exc
    if abis != {abi} or not libs:
        raise ValueError(f"APK must contain {abi} native libraries only")
    if abi == "armeabi-v7a":
        missing = sorted(app_members - app_library_blobs.keys())
        if missing:
            raise ValueError("APK lacks required app native library members: " + ", ".join(missing))
        if not engine_library and any(item["path"] == engine_member for item in libs):
            raise ValueError("unqualified hardened Nuvio engine in reduced-scope ARM32 APK")
    if require_stripped_app_libs:
        missing = sorted(APP_NATIVE_LIBRARY_MEMBERS - app_library_blobs.keys())
        if missing:
            raise ValueError("APK lacks required app native library members: " + ", ".join(missing))
        for member in sorted(APP_NATIVE_LIBRARY_MEMBERS):
            for section_name in _elf_section_names(member, app_library_blobs[member]):
                if (section_name.startswith(b".debug") or section_name.startswith(b".zdebug")
                        or section_name == b".symtab"):
                    decoded = section_name.decode("ascii", "replace")
                    raise ValueError(f"{member} contains unstripped section {decoded}")
    signed = signing_block or jar_signatures or external_v4
    if require_unsigned and signed:
        raise ValueError("APK is signed but --require-unsigned was requested")
    engine = None
    if stream_engine:
        packaged = next((item for item in libs if item["path"] == engine_member), None)
        engine_bytes = Path(stream_engine).read_bytes()
        if not packaged or packaged["sha256"] != hashlib.sha256(engine_bytes).hexdigest():
            raise ValueError("APK streaming engine differs from the Colosseum build")
        if not struct.unpack_from("<Q", engine_bytes, 24)[0] or b"/system/bin/linker64\0" not in engine_bytes:
            raise ValueError("expected an executable Android stream helper")
        engine = packaged
    if engine_library:
        engine_path = Path(engine_library)
        if not engine_path.is_file():
            raise ValueError("hardened Nuvio engine library is missing")
        engine_bytes = engine_path.read_bytes()
        if abi == "armeabi-v7a":
            # Require the same strict ELF/export gate as engine preparation.
            # The workflow separately proves the full pinned provenance stamp.
            from verify_nuvio_hardened_artifact import (
                elf_matches_abi, elf_dynamic_exports_and_alignment, REQUIRED_API_EXPORTS)
            exports, aligned = elf_dynamic_exports_and_alignment(engine_bytes)
            if not elf_matches_abi(engine_bytes, abi) or not aligned or not REQUIRED_API_EXPORTS.issubset(exports):
                raise ValueError("ARM32 Nuvio engine failed hardened ELF/export validation")
        engine_hash = hashlib.sha256(engine_bytes).hexdigest()
        packaged = next((item for item in libs if item["path"] == engine_member), None)
        if not packaged or packaged["sha256"] != engine_hash:
            raise ValueError("APK Nuvio engine member does not match the verified prefix")
        engine = {"path": engine_member, "sha256": engine_hash}
    return {
        "zipValid": True, "abis": sorted(abis), "nativeLibraries": libs,
        "engineNativeLibrary": engine,
        "engineMemberPresent": any(item["path"] == engine_member for item in libs),
        "signingBlockPresent": signing_block, "jarSignatureMembersPresent": jar_signatures,
        "externalV4SignaturePresent": external_v4,
        # Observed signing state only; update compatibility requires the installed signer.
        "signedState": "signed" if signed else "unsigned",
        "updateCompatibleWithInstalledSigner": "UNVERIFIED",
        "apkSha256": hashlib.sha256(data).hexdigest(), "apkBytes": len(data),
    }


# ---- source + overlay provenance -------------------------------------------------------

def _git(repo: Path, *args: str, binary: bool = False):
    result = subprocess.run(["git", "-C", str(repo), *args], check=True, capture_output=True,
                            text=not binary)
    return result.stdout if binary else result.stdout.strip()


def source_snapshot(repo: str, overlay_manifest: str | None = None) -> dict:
    root = Path(repo).resolve()
    listing = _git(root, "ls-files", "--stage", "-z", binary=True)
    status = _git(root, "status", "--porcelain=v1", "-z", "--untracked-files=no", binary=True)
    dirty = [entry[3:].decode("utf-8", "replace") for entry in status.split(b"\0") if len(entry) > 3]
    diff = _git(root, "diff", "--binary", "HEAD", "--", binary=True)
    snapshot = {
        "sourceCommit": _git(root, "rev-parse", "HEAD"),
        "sourceTreeOid": _git(root, "rev-parse", "HEAD^{tree}"),
        "sourceIndexMetadataSha256": hashlib.sha256(listing).hexdigest(),
        "trackedIndexRecordCount": len([r for r in listing.split(b"\0") if r]),
        "trackedSourceClean": not dirty,
        "dirtyTrackedFiles": sorted(dirty),
        "trackedDiffSha256": hashlib.sha256(diff).hexdigest(),
        "overlay": None,
    }
    if overlay_manifest:
        manifest = json.loads(Path(overlay_manifest).read_text(encoding="utf-8"))
        files = manifest.get("files", [])
        if not files:
            raise ValueError("overlay manifest lists no files")
        checked = []
        for entry in files:
            rel = str(entry.get("path", ""))
            if not rel or rel.startswith("/") or ".." in Path(rel).parts:
                raise ValueError(f"invalid overlay path: {rel!r}")
            actual = hashlib.sha256((root / rel).read_bytes()).hexdigest()
            if actual != entry.get("sha256"):
                raise ValueError(f"overlay file {rel} does not match its manifest hash")
            checked.append({"path": rel, "sha256": actual})
        snapshot["overlay"] = {"manifestSha256": hashlib.sha256(Path(overlay_manifest).read_bytes()).hexdigest(),
                               "files": checked}
    return snapshot


def compare_snapshots(before: dict, after: dict) -> None:
    keys = ("sourceCommit", "sourceTreeOid", "sourceIndexMetadataSha256", "trackedIndexRecordCount",
            "dirtyTrackedFiles", "trackedDiffSha256", "overlay")
    differences = {k: {"before": before.get(k), "after": after.get(k)} for k in keys if before.get(k) != after.get(k)}
    if differences:
        raise ValueError(f"source changed during the build: {differences}")


def provenance(apk: str, receipt: dict, identity: dict, before: dict, after: dict) -> dict:
    compare_snapshots(before, after)
    apk_hash = hashlib.sha256(Path(apk).read_bytes()).hexdigest()
    if receipt.get("apkSha256") != apk_hash:
        raise ValueError("inspection receipt does not match the APK")
    return {
        "schema": 1, "apk": Path(apk).name, "apkSha256": apk_hash, "apkBytes": receipt["apkBytes"],
        "identity": identity, "inspection": receipt,
        "source": after, "sourceComposition": "overlay" if after.get("overlay")
        else ("dirty-tracked" if not after.get("trackedSourceClean") else "clean-commit"),
        "deviceAcceptance": "LOCAL_PENDING",
    }


# ---- CLI -------------------------------------------------------------------------------

def main(argv: list[str] | None = None) -> int:
    p = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    sub = p.add_subparsers(dest="cmd", required=True)
    i = sub.add_parser("inspect")
    i.add_argument("--apk", required=True)
    i.add_argument("--engine-library")
    i.add_argument("--stream-engine", help="expected native Colosseum streaming executable")
    i.add_argument("--abi", choices=("arm64-v8a", "armeabi-v7a"), default="arm64-v8a")
    i.add_argument("--require-unsigned", action="store_true")
    i.add_argument("--require-stripped-app-libs", action="store_true",
                   help="require both Colosseum app libraries and reject debug/static symbol sections")
    i.add_argument("--output", required=True)
    d = sub.add_parser("identity")
    d.add_argument("--aapt-output", required=True, help="file with `aapt dump badging` output")
    d.add_argument("--package", default=BETA_PACKAGE)
    d.add_argument("--version-code")
    d.add_argument("--version-name")
    d.add_argument("--output", required=True)
    u = sub.add_parser("upgrade")
    u.add_argument("--previous-apk", type=Path, required=True)
    u.add_argument("--apk", type=Path, required=True)
    u.add_argument("--version-name", required=True)
    u.add_argument("--build-tools", type=Path, required=True)
    u.add_argument("--java", default="java")
    u.add_argument("--output", required=True)
    s = sub.add_parser("snapshot")
    s.add_argument("--repo", default=str(Path(__file__).resolve().parents[2]))
    s.add_argument("--overlay-manifest")
    s.add_argument("--output", required=True)
    v = sub.add_parser("provenance")
    for name in ("apk", "inspection", "identity", "before", "after", "output"):
        v.add_argument("--" + name, required=True)
    args = p.parse_args(argv)
    try:
        if args.cmd == "inspect":
            result = inspect_apk(args.apk, args.engine_library, args.require_unsigned,
                                 args.require_stripped_app_libs, args.abi, args.stream_engine)
        elif args.cmd == "identity":
            result = check_identity(parse_aapt_identity(Path(args.aapt_output).read_text(encoding="utf-8")),
                                    args.package, args.version_code, args.version_name)
        elif args.cmd == "upgrade":
            result = verify_upgrade(args.previous_apk, args.apk, args.version_name, args.build_tools, args.java)
        elif args.cmd == "snapshot":
            result = source_snapshot(args.repo, args.overlay_manifest)
        else:
            load = lambda f: json.loads(Path(f).read_text(encoding="utf-8"))
            result = provenance(args.apk, load(args.inspection), load(args.identity), load(args.before), load(args.after))
    except (ValueError, OSError, subprocess.CalledProcessError) as exc:
        print(f"APK_QUALIFICATION_FAIL {exc}", file=sys.stderr)
        return 2
    Path(args.output).write_text(json.dumps(result, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(f"APK_QUALIFICATION_OK {args.cmd}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
