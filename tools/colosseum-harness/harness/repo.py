from __future__ import annotations

import argparse
import difflib
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import uuid
from pathlib import Path
from typing import Any

class HarnessError(RuntimeError):
    def __init__(self, code: str, message: str, details: Any = None):
        super().__init__(message)
        self.code = code
        self.message = message
        self.details = details

def norm(value: str | Path) -> str:
    return str(value).replace("\\", "/").strip("/").lower()

def looks_like_colosseum(path: Path) -> bool:
    return all((path / part).exists() for part in ("native", "qml", "tests"))

def resolve_root(explicit: str | None) -> Path:
    candidates: list[Path] = []
    if explicit:
        explicit_root = Path(explicit).expanduser().resolve()
        if not looks_like_colosseum(explicit_root):
            raise HarnessError("COLOSSEUM_ROOT_NOT_FOUND", "Explicit --root is not a Colosseum source root.", str(explicit_root))
        return explicit_root
    env_root = os.environ.get("COLOSSEUM_ROOT")
    if env_root:
        candidates.append(Path(env_root))
    repo_from_harness = Path(__file__).resolve().parents[3]
    candidates.extend([
        Path.cwd(),
        repo_from_harness,
    ])
    for candidate in candidates:
        try:
            resolved = candidate.expanduser().resolve()
        except OSError:
            continue
        if looks_like_colosseum(resolved):
            return resolved
    raise HarnessError(
        "COLOSSEUM_ROOT_NOT_FOUND",
        "Pass --root or set COLOSSEUM_ROOT.",
        [str(p) for p in candidates],
    )

def run(argv: list[str], cwd: Path, timeout: int = 120, env: dict[str, str] | None = None) -> subprocess.CompletedProcess[str]:
    try:
        return subprocess.run(
            argv, cwd=str(cwd), capture_output=True,
            text=True, encoding="utf-8", errors="replace", timeout=timeout, check=False, env=env,
        )
    except FileNotFoundError as exc:
        raise HarnessError("RUNNER_MISSING", f"Runner not found: {argv[0]}", argv) from exc
    except subprocess.TimeoutExpired as exc:
        raise HarnessError("COMMAND_TIMEOUT", f"Timed out after {timeout}s", argv) from exc

def git(root: Path, *args: str) -> str:
    proc = run(["git", "-C", str(root), *args], root, 30)
    if proc.returncode:
        raise HarnessError(
            "GIT_ERROR", f"git {' '.join(args)} failed",
            {"exitCode": proc.returncode, "stderr": proc.stderr.strip()},
        )
    return proc.stdout.rstrip("\r\n")

def repo_snapshot(root: Path) -> dict[str, Any]:
    if not (root / ".git").exists():
        manifest = root / SOURCE_MANIFEST
        head = None
        if manifest.is_file():
            data = json.loads(manifest.read_text(encoding="utf-8"))
            head = data.get("commit")
            if data.get("schema") != "colosseum.source-archive.v1" or not isinstance(head, str) or not re.fullmatch(r"[0-9a-f]{40,64}", head):
                raise HarnessError("SOURCE_PROVENANCE_INVALID", "Invalid source archive provenance.")
        return {"root": str(root.resolve()), "head": head, "branch": "(source archive)",
                "dirty": [], "dirtyKnown": False, "kind": "source-archive",
                "provenance": str(manifest) if manifest.is_file() else "unrecorded"}
    return {
        "root": str(Path(git(root, "rev-parse", "--show-toplevel")).resolve()),
        "head": git(root, "rev-parse", "HEAD"),
        "branch": git(root, "branch", "--show-current") or "(detached)",
        "dirty": [x for x in git(root, "status", "--porcelain=v1", "-z").split("\0") if x],
    }

def envelope(
    command: str, root: Path, *, ok: bool = True,
    data: Any = None, evidence: list[Any] | None = None,
    warnings: list[str] | None = None, error: dict[str, Any] | None = None,
    snapshot: dict[str, Any] | None = None,
) -> dict[str, Any]:
    out = {
        "ok": ok,
        "command": command,
        "repo": snapshot if snapshot is not None else repo_snapshot(root),
        "data": {} if data is None else data,
        "evidence": evidence or [],
        "warnings": warnings or [],
    }
    if error is not None:
        out["error"] = error
    return out

def dirty_paths(snapshot: dict[str, Any]) -> list[str]:
    out = []
    for record in snapshot.get("dirty", []):
        text = record[3:] if len(record) >= 4 else record
        if " -> " in text:
            text = text.split(" -> ", 1)[1]
        out.append(text.replace("\\", "/"))
    return out

def normalize_repo_paths(values: list[str], label: str = "path") -> list[str]:
    out: list[str] = []
    for value in values:
        if not isinstance(value, str) or not value.strip():
            raise HarnessError("INVALID_REPO_PATH", f"{label} must be a non-empty repo-relative path.")
        clean = value.replace("\\", "/")
        candidate = PurePosixPath(clean)
        if (candidate.is_absolute() or PureWindowsPath(value).is_absolute()
                or PureWindowsPath(value).drive or ".." in candidate.parts
                or "\x00" in clean or ":" in clean or clean in {".", ""}):
            raise HarnessError("INVALID_REPO_PATH", f"{label} must stay inside the repository: {value}")
        normalized = value.replace("\\", "/").strip("/")
        if normalized and normalized not in out:
            out.append(normalized)
    return out

from pathlib import PurePosixPath, PureWindowsPath
import fnmatch

SOURCE_MANIFEST = ".colosseum-harness-source.json"
IGNORED_SOURCE_PARTS = {".git", ".venv", "__pycache__", ".pytest_cache", "node_modules"}
_SOURCE_HASH_CACHE: dict[str, tuple[int, int, str]] = {}


def source_files(root: Path, scopes: list[str] | None = None) -> list[str]:
    """Enumerate a source archive without pretending it is a Git checkout."""
    if scopes and all(not any(char in scope for char in "*?[") for scope in scopes):
        selected: set[str] = set()
        for scope in scopes:
            candidate = root / scope
            if not candidate.resolve().is_relative_to(root.resolve()):
                raise HarnessError("SOURCE_PATH_ESCAPE", "Source scope escapes the repository: " + scope)
            if candidate.is_file():
                selected.add(scope)
            elif candidate.is_dir():
                selected.update(scope.rstrip("/") + "/" + child for child in source_files(candidate))
        return sorted(selected, key=str.casefold)
    found: list[str] = []
    for directory, dirs, files in os.walk(root):
        relative = Path(directory).relative_to(root)
        dirs[:] = [name for name in dirs if name not in IGNORED_SOURCE_PARTS
                   and not (relative == Path(".") and name == "artifacts")]
        for name in files:
            path = (relative / name).as_posix()
            if path == SOURCE_MANIFEST or path.endswith((".pyc", ".pyo")):
                continue
            if scopes and not any(path == scope or path.startswith(scope.rstrip("/") + "/")
                                  or fnmatch.fnmatchcase(path, scope) for scope in scopes):
                continue
            candidate = root / path
            if not candidate.resolve().is_relative_to(root.resolve()):
                raise HarnessError("SOURCE_PATH_ESCAPE", "Source path escapes the repository: " + path)
            found.append(path)
    return sorted(found, key=str.casefold)


def source_hash(path: Path) -> str:
    stat = path.stat()
    key = str(path.resolve())
    cached = _SOURCE_HASH_CACHE.get(key)
    if cached is not None and cached[:2] == (stat.st_mtime_ns, stat.st_size):
        return cached[2]
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    _SOURCE_HASH_CACHE[key] = (stat.st_mtime_ns, stat.st_size, digest)
    return digest


def archive_snapshot(root: Path) -> dict[str, Any]:
    manifest_path = root / SOURCE_MANIFEST
    if not manifest_path.is_file():
        return {"root": str(root.resolve()), "head": None, "branch": "(source archive)",
                "dirty": [], "kind": "source-archive", "provenance": "unrecorded",
                "dirtyKnown": False}
    try:
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        if manifest.get("schema") != "colosseum.source-archive.v1":
            raise ValueError("unsupported source provenance schema")
        head = manifest.get("commit")
        files = manifest.get("files")
        if not isinstance(head, str) or not re.fullmatch(r"[0-9a-f]{40,64}", head):
            raise ValueError("invalid pinned commit")
        if not isinstance(files, dict):
            raise ValueError("missing archive file digests")
        normalize_repo_paths(list(files), "archive file")
        dirty: list[str] = []
        current = set(source_files(root))
        for relative, expected in files.items():
            if relative not in current:
                dirty.append(" D " + relative)
            elif source_hash(root / relative) != expected:
                dirty.append(" M " + relative)
        dirty.extend("?? " + path for path in sorted(current - set(files)))
        return {"root": str(root.resolve()), "head": head, "branch": "(source archive)",
                "dirty": dirty, "kind": "source-archive", "provenance": str(manifest_path),
                "dirtyKnown": True}
    except (OSError, ValueError, TypeError, AttributeError) as exc:
        raise HarnessError("SOURCE_PROVENANCE_INVALID", "Invalid source archive provenance.", str(exc)) from exc


def repo_identity(root: Path) -> dict[str, Any]:
    """Read identity without a full dirty-tree scan on the pre-edit critical path."""
    if (root / ".git").exists():
        return {"root": str(root.resolve()), "head": git(root, "rev-parse", "HEAD"),
                "branch": git(root, "branch", "--show-current") or "(detached)",
                "kind": "git-checkout", "dirtyKnown": False}
    path = root / SOURCE_MANIFEST
    head = None
    if path.is_file():
        value = json.loads(path.read_text(encoding="utf-8"))
        if value.get("schema") != "colosseum.source-archive.v1":
            raise HarnessError("SOURCE_PROVENANCE_INVALID", "Unknown source archive schema.")
        head = value.get("commit")
        if not isinstance(head, str) or not re.fullmatch(r"[0-9a-f]{40,64}", head):
            raise HarnessError("SOURCE_PROVENANCE_INVALID", "Invalid pinned source commit.")
    return {"root": str(root.resolve()), "head": head, "branch": "(source archive)",
            "kind": "source-archive", "dirtyKnown": False}
