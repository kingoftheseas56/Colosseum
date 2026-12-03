#!/usr/bin/env python3
"""Fail CI on stale or nonportable public routing; never rewrite the map."""
from __future__ import annotations
import argparse
import importlib.util
import json
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
from harness.intelligence import load_map, map_entries, map_freshness
from harness.repo import HarnessError, resolve_root


def check(root: Path, map_path: str) -> dict:
    _path, document = load_map(map_path)
    spec = importlib.util.spec_from_file_location("harness_map_validator",
          Path(__file__).parent / "intelligence" / "validate_map.py")
    if spec is None or spec.loader is None:
        raise RuntimeError("Map validator is unavailable.")
    validator = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(validator)
    validation = validator.validate_map(document, root, check_head=False)
    freshness = map_freshness(root, document, strict=True)
    private = [{"domain": domain.get("id"), "path": item.get("path")}
               for _source, domain in map_entries(document)
               for item in domain.get("context", [])
               if isinstance(item, dict) and item.get("scope") == "preflight"]
    errors = list(validation["errors"])
    warnings = list(validation["warnings"])
    if freshness.get("state") == "SECTION_DRIFT":
        warnings.append("MAP_SECTION_DRIFT: %d watched files changed since the map basis; "
                        "refresh at a stable point." % len(freshness.get("changedSinceBasis") or []))
    elif freshness.get("state") != "FRESH":
        errors.append("MAP_STALE: " + str(freshness.get("state")))
    if private:
        errors.append("PUBLIC_MAP_PRIVATE_CONTEXT: remove machine/private authority pointers.")
    return {"ok": not errors, "freshness": freshness, "errors": errors,
            "warnings": warnings, "stats": validation["stats"],
            "privateContexts": private}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", default=str(Path(__file__).resolve().parents[2]))
    parser.add_argument("--map")
    args = parser.parse_args()
    try:
        root = resolve_root(args.root)
        result = check(root, args.map or str(root / "tools/colosseum-harness/intelligence/colosseum-map.json"))
    except (HarnessError, OSError, ValueError) as exc:
        result = {"ok": False, "errors": [str(exc)], "code": getattr(exc, "code", "CHECK_FAILED")}
    print(json.dumps(result, ensure_ascii=True, indent=2))
    return 0 if result["ok"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
