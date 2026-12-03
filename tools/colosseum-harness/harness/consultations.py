"""Session-scoped consultation receipts; a cooperative client guardrail, not a sandbox."""
from __future__ import annotations

import hashlib
import json
import os
import time
from pathlib import Path
from typing import Any

from .intelligence import load_map, map_freshness
from .repo import HarnessError, normalize_repo_paths, repo_identity

SCHEMA = "colosseum.consultation.v1"
MAX_AGE_SECONDS = 12 * 60 * 60


def _session_key(session: str) -> str:
    if not isinstance(session, str) or not session.strip() or len(session) > 256:
        raise HarnessError("SESSION_REQUIRED", "Pass the client-prefixed --session from your hook.")
    if any(ord(char) < 32 for char in session):
        raise HarnessError("SESSION_INVALID", "Session identity must not contain control characters.")
    return hashlib.sha256(session.encode("utf-8")).hexdigest()


def _receipt_path(root: Path, session: str) -> Path:
    target = root / "artifacts" / "harness-consultations" / (_session_key(session) + ".json")
    if not target.resolve().is_relative_to(root.resolve()):
        raise HarnessError("CONSULTATION_PATH_ESCAPE", "Consultation storage must stay inside the repository.")
    return target


def _confined_paths(root: Path, values: list[str]) -> list[str]:
    normalized = normalize_repo_paths(values, "consultation path")
    for value in normalized:
        if not (root / value).resolve().is_relative_to(root.resolve()):
            raise HarnessError("INVALID_REPO_PATH", "Consultation path escapes through a symlink: " + value)
    return normalized


def record_consultation(root: Path, context: dict[str, Any], session: str,
                        paths: list[str] | None = None) -> dict[str, Any]:
    if context.get("freshness", {}).get("state") not in ("FRESH", "SECTION_DRIFT"):
        raise HarnessError("MAP_STALE", "A stale map cannot issue an edit consultation.")
    scope = list(paths or [])
    if not scope:
        for domain in context.get("domains", []):
            scope.extend(domain.get("sourceRoots", []))
            scope.extend(domain.get("entryPoints", []))
            scope.extend(owner["path"] for owner in domain.get("owners", [])
                         if isinstance(owner, dict) and isinstance(owner.get("path"), str))
    scope = _confined_paths(root, scope)
    if not scope:
        raise HarnessError("CONSULTATION_SCOPE_REQUIRED", "Pass at least one --path for this task.")
    map_path = Path(context["map"]).resolve()
    now = time.time()
    payload = {
        "schema": SCHEMA,
        "session": session,
        "task": context["task"],
        "root": str(root.resolve()),
        "head": repo_identity(root)["head"],
        "issuedAt": now,
        "expiresAt": now + MAX_AGE_SECONDS,
        "mapPath": str(map_path),
        "mapSha256": hashlib.sha256(map_path.read_bytes()).hexdigest(),
        "paths": scope,
        "directories": [value for value in scope if (root / value).is_dir()],
        "domains": [domain["id"] for domain in context.get("domains", [])],
        "routingResolved": context.get("routingResolved", True),
    }
    path = _receipt_path(root, session)
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_suffix("." + str(os.getpid()) + ".tmp")
    try:
        temporary.write_text(json.dumps(payload, ensure_ascii=True, indent=2) + "\n", encoding="utf-8")
        os.replace(temporary, path)
    finally:
        temporary.unlink(missing_ok=True)
    return {"session": session, "paths": scope, "expiresAt": payload["expiresAt"],
            "receiptPath": str(path), "status": "CONSULTED" if context.get("routingResolved", True) else "CONSULTED_WITH_GAPS", "guardrail": "client-hook"}


def edit_check(root: Path, map_path: str | None, session: str,
               files: list[str] | None = None) -> dict[str, Any]:
    def result(allowed: bool, status: str, reason: str, fail_open: bool = False,
               **extra: Any) -> dict[str, Any]:
        return {"allowed": allowed, "status": status, "reason": reason,
                "failOpen": fail_open, "diagnostics": [], **extra}
    try:
        requested = _confined_paths(root, files or [])
        path = _receipt_path(root, session)
        selected_map, doc = load_map(map_path)
        map_hash = hashlib.sha256(selected_map.read_bytes()).hexdigest()
        snapshot = repo_identity(root)
        token = None
        rejection = "CONSULTATION_REQUIRED"
        if path.is_file():
            token = json.loads(path.read_text(encoding="utf-8"))
            if not isinstance(token, dict):
                raise ValueError("consultation receipt is not an object")
            valid = (
                token.get("schema") == SCHEMA
                and token.get("session") == session
                and token.get("root") == str(root.resolve())
                and token.get("head") == snapshot.get("head")
                and token.get("mapPath") == str(selected_map.resolve())
                and token.get("mapSha256") == map_hash
                and isinstance(token.get("expiresAt"), (int, float))
                and token["expiresAt"] > time.time()
                and isinstance(token.get("issuedAt"), (int, float))
                and 0 <= time.time() - token["issuedAt"] <= MAX_AGE_SECONDS
            )
            if valid:
                scope = _confined_paths(root, token.get("paths", []))
                directories = set(token.get("directories", []))
                outside = [value for value in requested if not any(
                    value == allowed or (allowed in directories and value.startswith(allowed + "/"))
                    for allowed in scope)]
                if not outside:
                    return result(True, "CONSULTED", "This session consulted this source and scope.",
                                  paths=scope, session=session)
                return result(False, "SCOPE_NOT_CONSULTED",
                              "Ask context-for-task about the additional file paths before editing.",
                              paths=outside, session=session)
            rejection = "CONSULTATION_EXPIRED"
        freshness = map_freshness(root, doc)
        if freshness.get("state") not in ("FRESH", "SECTION_DRIFT"):
            return result(True, "HARNESS_DEGRADED",
                          "Edit allowed because map freshness is unavailable; inspect source directly.",
                          True, freshness=freshness, session=session)
        return result(False, rejection,
                      "Ask context-for-task with this --session before editing.",
                      session=session, paths=requested)
    except HarnessError as exc:
        if exc.code == "INVALID_REPO_PATH":
            return result(False, exc.code, exc.message)
        return result(True, "HARNESS_UNAVAILABLE",
                      "Edit allowed because the harness failed: " + exc.code, True)
    except Exception as exc:
        return result(True, "HARNESS_UNAVAILABLE",
                      "Edit allowed because the harness failed: " + type(exc).__name__, True)
