#!/usr/bin/env python3
"""Generate a public-Qt component/source index; never claim declaration locations.

Desktop Colosseum uses loose QML; Android may use a generated qrc. Feed the
actual deployment QML list or qrc when available. --git-ref performs only
git-object reads, for staging audits without touching the working tree.
"""
from __future__ import annotations
import argparse
import hashlib
import json
from pathlib import Path, PurePosixPath
import posixpath
import subprocess
import xml.etree.ElementTree as ET


def safe_relative(path: str) -> str:
    path = path.replace("\\", "/")
    normalized = posixpath.normpath(path)
    if normalized == ".." or normalized.startswith("../") or normalized.startswith("/") or ":" in normalized:
        raise ValueError("source path must remain repository relative")
    return normalized


def qrc_paths(qrc_path: str, data: bytes) -> list[tuple[str, str]]:
    rows = []
    root = ET.fromstring(data)
    for node in root.findall(".//file"):
        text = (node.text or "").strip()
        if not text.lower().endswith(".qml"):
            continue
        source = safe_relative(posixpath.join(posixpath.dirname(qrc_path), text))
        alias = node.attrib.get("alias", text)
        rows.append((PurePosixPath(alias).stem, source))
    return rows


def index_entries(paths: list[tuple[str, str]], read) -> list[dict[str, str]]:
    by_key = {}
    for alias, raw_path in paths:
        path = safe_relative(raw_path)
        if not path.lower().endswith(".qml"):
            continue
        digest = hashlib.sha256(read(path)).hexdigest()
        # Both the declared resource alias and physical component basename can
        # occur in QML metaobject names. Keep all collisions rather than picking.
        for component in {alias, PurePosixPath(path).stem}:
            if not component or not component[0].isupper():
                continue
            by_key[(component, path)] = {
                "component": component, "path": path, "sha256": digest}
    return [by_key[key] for key in sorted(by_key)]


def render(entries: list[dict[str, str]], basis: str) -> str:
    lines = ["#pragma once", "// Generated; duplicate component names are intentional.",
             "namespace RuntimeSourceIndexData {",
             "struct Entry { const char* component; const char* path; const char* sha256; };",
             "inline constexpr Entry entries[] = {"]
    for entry in entries:
        lines.append("    {" + ", ".join(json.dumps(entry[key], ensure_ascii=True)
                                          for key in ("component", "path", "sha256")) + "},")
    # A sentinel makes the empty-index case valid standard C++, and is ignored.
    lines.append('    {"", "", ""}')
    lines.extend(["};", "inline constexpr const char* basis = " + json.dumps(basis) + ";", "}"])
    return "\n".join(lines) + "\n"


def read_git_batch(batch, revision: str, path: str) -> bytes:
    batch.stdin.write((revision + ":" + safe_relative(path)).encode() + bytes([10]))
    batch.stdin.flush()
    header = batch.stdout.readline().decode().strip().split()
    if len(header) != 3 or header[1] != "blob":
        raise ValueError("source object unavailable: " + path)
    size = int(header[2])
    data = batch.stdout.read(size)
    if len(data) != size or batch.stdout.read(1) != bytes([10]):
        raise ValueError("truncated git-object stream")
    return data


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--repo", required=True, type=Path)
    ap.add_argument("--output", required=True, type=Path)
    ap.add_argument("--git-ref")
    ap.add_argument("--qrc", action="append", default=[])
    ap.add_argument("--qml-list", type=Path,
                    help="UTF-8 lines of repo-relative QML paths from deployment/build list")
    ap.add_argument("--qml-root", default="qml",
                    help="loose-QML deployment root; ignored when qrc/list supplied")
    ap.add_argument("--manifest", type=Path)
    args = ap.parse_args()
    repo = args.repo.resolve()
    def git(*parts: str) -> bytes:
        return subprocess.check_output(["git", "-C", str(repo), *parts])
    if args.git_ref:
        revision = git("rev-parse", "--verify", args.git_ref + "^{commit}").decode().strip()
        def read(path: str) -> bytes:
            return git("show", revision + ":" + safe_relative(path))
    else:
        revision = "working-files"
        def read(path: str) -> bytes:
            resolved = (repo / safe_relative(path)).resolve()
            if not resolved.is_relative_to(repo):
                raise ValueError("source symlink escapes repository")
            return resolved.read_bytes()
    paths = []
    if args.qrc:
        for qrc in args.qrc:
            paths.extend(qrc_paths(safe_relative(qrc), read(qrc)))
        basis = "qrc-index"
    elif args.qml_list:
        for path in args.qml_list.read_text(encoding="utf-8").splitlines():
            if path.strip():
                path = safe_relative(path.strip())
                paths.append((PurePosixPath(path).stem, path))
        basis = "deployment-list"
    else:
        root = safe_relative(args.qml_root)
        if args.git_ref:
            names = git("ls-tree", "-r", "--name-only", revision, "--", root).decode().splitlines()
        else:
            names = [p.relative_to(repo).as_posix() for p in (repo / root).rglob("*.qml")
                     if not any(part.startswith(".") for part in p.relative_to(repo).parts)]
        paths = [(PurePosixPath(name).stem, name) for name in names if name.endswith(".qml")]
        basis = "loose-qml-inventory"
    if args.git_ref:
        # One git-object stream avoids a process startup per QML component.
        with subprocess.Popen(["git", "-C", str(repo), "cat-file", "--batch"],
                              stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                              stderr=subprocess.PIPE) as batch:
            entries = index_entries(paths, lambda path: read_git_batch(batch, revision, path))
    else:
        entries = index_entries(paths, read)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(render(entries, basis), encoding="utf-8", newline="\n")
    if args.manifest:
        args.manifest.parent.mkdir(parents=True, exist_ok=True)
        args.manifest.write_text(json.dumps({"schema": "colosseum.runtime.sources.v1",
            "revision": revision, "basis": basis, "entries": entries}, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"entries": len(entries), "files": len({e["path"] for e in entries}),
                      "basis": basis, "revision": revision}))


if __name__ == "__main__":
    main()
