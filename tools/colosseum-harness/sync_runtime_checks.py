"""Regenerate only the runtime-check links in the canonical intelligence map."""
from __future__ import annotations

import json
from pathlib import Path
import sys
import uuid

from runtime_check import metadata


def sync(root: Path) -> None:
    path = root / "tools/colosseum-harness/intelligence/colosseum-map.json"
    old = path.read_bytes()
    doc = json.loads(old)
    domains = {d["id"]: d for d in doc["domains"]}
    for entry in domains.values():
        if "checks" in entry:
            entry["checks"] = [p for p in entry["checks"] if not p.startswith("tests/runtime/check_")]
    for check in sorted((root / "tests/runtime").glob("check_*.py")):
        for domain in metadata(check)["DOMAINS"]:
            if domain not in domains:
                raise ValueError(f"Unknown map domain {domain!r}: {check}")
            checks = domains[domain].setdefault("checks", [])
            checks.append(check.relative_to(root).as_posix())
    raw = (json.dumps(doc, indent=2, ensure_ascii=False) + "\n").encode()
    if raw == old:
        print("Runtime links already current")
        return
    # Refuse an observed concurrent edit; do not use this to refresh map provenance.
    if path.read_bytes() != old:
        raise RuntimeError("Map changed concurrently; retry after its owner finishes")
    tmp = path.with_name(f".{path.name}.{uuid.uuid4().hex}.tmp")
    try:
        tmp.write_bytes(raw)
        if path.read_bytes() != old:
            raise RuntimeError("Map changed concurrently; retry")
        tmp.replace(path)
    finally:
        tmp.unlink(missing_ok=True)
    print("Runtime links generated; map provenance unchanged")


if __name__ == "__main__":
    sync(Path(__file__).resolve().parents[2])
