#!/usr/bin/env python3
"""Generate build provenance without coupling application startup to the harness.

--git-ref reads ONLY Git objects (used for review/fixtures).
Normal builds hash the source snapshot immediately before compilation. CMake
verifies the manifest again after linking, so concurrent edits fail that build.
No absolute source paths, file contents, environment variables, or credentials
are embedded. Missing Git metadata remains explicitly unknown.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys

PREFIXES = ("native", "qml", "scripts", "server", "extensions", "tools/colosseum-harness")
SUFFIXES = {".c", ".cc", ".cpp", ".cxx", ".h", ".hpp", ".hh", ".mm", ".m",
            ".qml", ".js", ".mjs", ".cjs", ".py", ".cmake", ".qrc", ".frag",
            ".vert", ".comp", ".glsl", ".json"}
EXCLUDED = {"node_modules", ".git", "__pycache__", "build", "dist", "target", ".venv"}
SCOPE = "colosseum-source-code-v1"


def included(path: str) -> bool:
    p = Path(path)
    return (any(path == root or path.startswith(root + "/") for root in PREFIXES)
            and not EXCLUDED.intersection(p.parts)
            and (p.name == "CMakeLists.txt" or p.suffix.lower() in SUFFIXES))


def git(repo: Path, *arguments: str) -> bytes:
    return subprocess.run(["git", "-C", str(repo), *arguments], check=True,
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE).stdout


def object_hashes(repo: Path, revision: str, paths: list[str]) -> dict[str, str]:
    request = b"".join((revision + ":" + p).encode("utf-8") + b"\n" for p in paths)
    result = subprocess.run(["git", "-C", str(repo), "cat-file", "--batch"],
                            input=request, check=True, stdout=subprocess.PIPE,
                            stderr=subprocess.PIPE).stdout
    offset = 0
    hashes = {}
    for path in paths:
        newline = result.index(b"\n", offset)
        header = result[offset:newline].split()
        if len(header) != 3 or header[1] != b"blob":
            raise ValueError("Git object is not a source blob: " + path)
        size = int(header[2])
        first = newline + 1
        data = result[first:first + size]
        if len(data) != size or result[first + size:first + size + 1] != b"\n":
            raise ValueError("Incomplete Git batch output")
        hashes[path] = hashlib.sha256(data).hexdigest()
        offset = first + size + 1
    return hashes


def collect(repo: Path, ref: str | None = None) -> dict:
    repo = repo.resolve()
    revision = "unknown"
    dirty = "unknown"
    try:
        revision = git(repo, "rev-parse", "--verify", (ref or "HEAD") + "^{commit}").decode().strip()
        if ref:
            paths = git(repo, "ls-tree", "-r", "--name-only", "-z", revision,
                        "--", *PREFIXES).decode("utf-8").split("\0")
        else:
            paths = git(repo, "ls-files", "--cached", "--others", "--exclude-standard",
                        "-z", "--", *PREFIXES).decode("utf-8").split("\0")
        paths = sorted({p for p in paths if included(p)})
        if ref:
            hashes = object_hashes(repo, revision, paths)
            dirty = "clean"
        else:
            hashes = {}
            for name in paths:
                source = repo / name
                resolved = source.resolve()
                if not resolved.is_relative_to(repo):
                    raise ValueError("Source path escapes repository: " + name)
                hashes[name] = hashlib.sha256(source.read_bytes()).hexdigest() if source.is_file() else "missing"
            changed = git(repo, "diff", "--no-ext-diff", "--name-only", "-z",
                          "HEAD", "--", *PREFIXES).decode("utf-8").split("\0")
            untracked = git(repo, "ls-files", "--others", "--exclude-standard", "-z",
                            "--", *PREFIXES).decode("utf-8").split("\0")
            dirty = "dirty" if any(included(p) for p in changed + untracked) else "clean"
    except (OSError, subprocess.SubprocessError):
        if ref:
            raise
        paths = sorted({p.relative_to(repo).as_posix()
                        for root in PREFIXES if (repo / root).is_dir()
                        for p in (repo / root).rglob("*")
                        if p.is_file() and p.resolve().is_relative_to(repo)
                        and included(p.relative_to(repo).as_posix())})
        hashes = {p: hashlib.sha256((repo / p).read_bytes()).hexdigest() for p in paths}
    material = "".join(p + "\n" + hashes[p] + "\n" for p in sorted(hashes))
    fingerprint = hashlib.sha256(material.encode("utf-8")).hexdigest()
    complete = (len(revision) == 40 and dirty in {"clean", "dirty"} and bool(hashes)
                and all(len(h) == 64 for h in hashes.values()))
    return {"schema": "colosseum.build-source.v1", "revision": revision,
            "sourceFingerprint": fingerprint, "sourceDirty": dirty,
            "fingerprintScope": SCOPE, "metadataComplete": complete,
            "sourceMode": "git-object" if ref else "working-source",
            "sourceFiles": hashes}


def cpp_header(manifest: dict) -> str:
    q = lambda value: json.dumps(value, ensure_ascii=True)
    lines = ["#pragma once", "// Generated; do not edit.",
             "#define COLOSSEUM_RUNTIME_REVISION " + q(manifest["revision"]),
             "#define COLOSSEUM_RUNTIME_SOURCE_FINGERPRINT " + q(manifest["sourceFingerprint"]),
             "#define COLOSSEUM_RUNTIME_DIRTY_STATE " + q(manifest["sourceDirty"]),
             "#define COLOSSEUM_RUNTIME_FINGERPRINT_SCOPE " + q(manifest["fingerprintScope"]),
             "#define COLOSSEUM_RUNTIME_METADATA_COMPLETE " + ("1" if manifest["metadataComplete"] else "0"),
             "namespace ColosseumRuntimeBuildData {",
             "struct SourceFile { const char* path; const char* sha256; };",
             "inline constexpr SourceFile files[] = {"]
    lines += ["    {" + q(path) + ", " + q(sha) + "},"
              for path, sha in sorted(manifest["sourceFiles"].items())]
    if not manifest["sourceFiles"]:
        lines.append('    {"", ""},')
    lines += ["};", "}", ""]
    return "\n".join(lines)


def write_if_changed(path: Path, value: str) -> None:
    encoded = value.encode("utf-8")
    if path.exists() and path.read_bytes() == encoded:
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_name(path.name + ".tmp")
    temporary.write_bytes(encoded)
    temporary.replace(path)


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", required=True, type=Path)
    parser.add_argument("--git-ref")
    parser.add_argument("--output", type=Path)
    parser.add_argument("--manifest", required=True, type=Path)
    parser.add_argument("--verify", action="store_true")
    args = parser.parse_args(argv)
    result = collect(args.repo, args.git_ref)
    if args.verify:
        prior = json.loads(args.manifest.read_text(encoding="utf-8"))
        if result != prior:
            print("SOURCE_CHANGED_DURING_BUILD: regenerate and rebuild this source snapshot.", file=sys.stderr)
            return 1
        print("Runtime source snapshot unchanged through link.")
        return 0
    if not args.output:
        parser.error("--output is required when generating")
    write_if_changed(args.output, cpp_header(result))
    write_if_changed(args.manifest, json.dumps(result, indent=2, sort_keys=True) + "\n")
    print(json.dumps({key: value for key, value in result.items() if key != "sourceFiles"},
                     sort_keys=True))
    print("sourceFiles=" + str(len(result["sourceFiles"])))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
