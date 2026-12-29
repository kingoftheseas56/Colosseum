"""Results that were proven once and must not be reported as unknown again.

Check receipts expire when source changes. These are dated facts about one environment, so
they do not. They never count as a passing check or as release proof.
"""
from __future__ import annotations

from datetime import date
from fnmatch import fnmatchcase
import json
from pathlib import Path
from typing import Any, Iterable

RESULTS_FILE = Path("tools/colosseum-harness/proven-results.json")
TEXT_FIELDS = ("id", "date", "claim", "environment", "evidence", "notProven")


def load_proven(path: Path) -> list[dict[str, Any]]:
    entries = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(entries, list):
        raise ValueError("proven results must be a list")
    seen: set[str] = set()
    for entry in entries:
        if not isinstance(entry, dict) or set(entry) != {*TEXT_FIELDS, "domains"}:
            raise ValueError(f"each result needs exactly: domains, {', '.join(TEXT_FIELDS)}")
        if any(not isinstance(entry[key], str) or not entry[key].strip() for key in TEXT_FIELDS):
            raise ValueError(f"empty field in {entry['id']!r}")
        domains = entry["domains"]
        if not isinstance(domains, list) or not domains or not all(
                isinstance(item, str) and item for item in domains):
            raise ValueError(f"{entry['id']} needs at least one domain")
        date.fromisoformat(entry["date"])
        if entry["id"] in seen:
            raise ValueError(f"duplicate id {entry['id']}")
        seen.add(entry["id"])
    return entries


def proven_for(root: Path, domain_ids: Iterable[str]) -> tuple[list[dict[str, Any]], str | None]:
    """Matching results and, if the record cannot be read, why. Never blocks a consultation."""
    path = root / RESULTS_FILE
    if not path.is_file():
        return [], None
    try:
        entries = load_proven(path)
    except (OSError, ValueError) as exc:
        return [], f"{RESULTS_FILE.as_posix()} cannot be read: {exc}"
    ids = list(domain_ids)
    return [entry for entry in entries if any(
        fnmatchcase(domain, pattern) for domain in ids for pattern in entry["domains"])], None


def print_proven(entries: list[dict[str, Any]]) -> None:
    if not entries:
        return
    print("already proven (do not report these as unverified; say which build is still untested):")
    for entry in entries:
        print(f"  {entry['date']} {entry['claim']}")
        print(f"    on: {entry['environment']}")
        print(f"    not proven: {entry['notProven']}")
        print(f"    evidence: {entry['evidence']}")
