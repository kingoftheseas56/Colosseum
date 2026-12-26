"""Look up a saved Developer Tools capture without printing its whole evidence file.

A capture is a frozen moment, so everything here reads the saved bundle, never the running app.
Reads both layouts: v2 (small capture.json + evidence file) and v1 (everything in capture.json).
"""
from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
from typing import Any

from harness.repo import HarnessError

LIMIT = 12


def capture_folder() -> Path:
    return Path(os.environ.get("COLOSSEUM_CAPTURE_DIR") or Path.home() / "Pictures" / "Colosseum")


def _read(path: Path) -> dict[str, Any]:
    try:
        value = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as error:
        raise HarnessError("CAPTURE_UNREADABLE", f"Could not read {path}: {error}") from error
    if not isinstance(value, dict):
        raise HarnessError("CAPTURE_UNREADABLE", f"{path} is not a capture.")
    return value


def find_capture(key: str) -> Path:
    """The manifest for a capture ID (or part of one), a path to any file in a bundle, or 'latest'."""
    given = Path(key)
    if given.exists():
        if given.is_dir():
            options = [given / "capture.json"]
        elif given.name.endswith("capture.json"):
            options = [given]
        else:
            base = given.name.removesuffix(".evidence.json").removesuffix(".diary.txt")
            options = [given.with_name(base + ".capture.json"), given.parent / "capture.json"]
        for option in options:
            if option.is_file():
                return option
        raise HarnessError("CAPTURE_NOT_FOUND", f"No capture.json belongs to {key}.")
    folder = capture_folder()
    manifests = [*folder.glob("*/capture.json"), *folder.glob("*.capture.json")]
    if key != "latest":
        named = lambda path: path.parent.name if path.name == "capture.json" else path.name
        manifests = [path for path in manifests if key.lower() in named(path).lower()]
        if len(manifests) > 1:
            raise HarnessError("CAPTURE_AMBIGUOUS", f"{len(manifests)} captures match {key}; give more of the ID.")
    if not manifests:
        raise HarnessError("CAPTURE_NOT_FOUND", f"No capture matches {key} in {folder}.")
    return max(manifests, key=lambda path: path.stat().st_mtime)


def load_evidence(manifest: Path) -> dict[str, Any]:
    index = _read(manifest)
    entry = index.get("evidence")
    if not isinstance(entry, dict):
        return index
    path = manifest.with_name(Path(str(entry.get("path"))).name)
    if not path.is_file():
        raise HarnessError("CAPTURE_EVIDENCE_MISSING", f"The evidence file {path} is missing.")
    if hashlib.sha256(path.read_bytes()).hexdigest() != entry.get("sha256"):
        raise HarnessError("CAPTURE_EVIDENCE_CHANGED", f"{path} no longer matches its recorded hash.")
    return _read(path)


def _rect(element: dict[str, Any]) -> tuple[float, float, float, float]:
    rect = element.get("rect") or {}
    return tuple(float(rect.get(key) or 0) for key in ("x", "y", "width", "height"))  # type: ignore[return-value]


def _element(element: dict[str, Any]) -> dict[str, Any]:
    source = element.get("source") or {}
    line = source.get("declarationLine")
    file = element.get("sourceFile")
    return {
        "component": element.get("component"), "objectName": element.get("objectName") or None,
        "stableId": element.get("stableId"), "class": element.get("class"),
        "source": f"{file}:{line}" if file and line else file, "sourceStatus": source.get("status"),
        "rect": [round(value, 1) for value in _rect(element)], "z": element.get("z"),
        "enabled": element.get("enabled"), "interactive": element.get("interactive"),
        "covered": element.get("occlusion") == "covered",
    }


def _source(evidence: dict[str, Any], root: Path, wanted: str) -> dict[str, Any]:
    hashes = (evidence.get("build") or {}).get("sourceFiles") or {}
    key = wanted.replace("\\", "/").lower()
    matches = [path for path in hashes if path.lower() == key] or [path for path in hashes if key in path.lower()]
    rows = []
    for path in sorted(matches)[:LIMIT]:
        file = root / path
        state = "missing now"
        if file.is_file():
            data = file.read_bytes()
            same = {hashlib.sha256(value).hexdigest() for value in (data, data.replace(b"\r\n", b"\n"))}
            state = "same as in the capture" if hashes[path] in same else "changed since the capture"
        rows.append({"path": path, "sha256": hashes[path], "now": state})
    return {"matches": len(matches), "files": rows}


def inspect_capture(root: Path, key: str, *, at: str | None = None, find: str | None = None,
                    source: str | None = None) -> dict[str, Any]:
    manifest = find_capture(key)
    evidence = load_evidence(manifest)
    build = evidence.get("build") or {}
    context = evidence.get("context") or {}
    scene = evidence.get("scene") or {}
    elements = [item for item in scene.get("elements") or [] if isinstance(item, dict)]
    video = evidence.get("kind") == "video"
    data: dict[str, Any] = {
        "captureId": evidence.get("captureId"), "kind": evidence.get("kind"), "capturedAt": evidence.get("capturedAt"),
        "folder": str(manifest.parent), "world": context.get("world"), "surface": context.get("surface"),
        "active": {name: value for name, value in (context.get("shellEscape") or {}).items() if value},
        "build": {name: build.get(name) for name in ("appVersion", "revision", "dirtyState")},
        "look": next((str(manifest.with_name(Path(item["path"]).name)) for role in ("labeled", "screenshot", "video")
                      for item in evidence.get("artifacts") or [] if item.get("role") == role), None),
        "elements": len(elements), "elementsTruncated": bool(scene.get("truncated")),
    }
    if source:
        data["source"] = _source(evidence, root, source)
    if at or find:
        chosen = elements
        if at:
            try:
                x, y = (float(value) for value in at.split(","))
            except ValueError as error:
                raise HarnessError("CAPTURE_POINT_INVALID", "--at needs X,Y in screenshot pixels.") from error
            window, image = scene.get("window") or {}, evidence.get("image") or {}
            if not video and image.get("width") and window.get("width"):
                x *= float(window["width"]) / float(image["width"])
                y *= float(window["height"]) / float(image["height"])
            def contains(item: dict[str, Any]) -> bool:
                left, top, width, height = _rect(item)
                return left <= x < left + width and top <= y < top + height
            chosen = [item for item in chosen if contains(item)]
        if find:
            text = find.lower()
            chosen = [item for item in chosen if any(text in str(item.get(name) or "").lower() for name in
                      ("component", "objectName", "stableId", "class", "sourceFile"))]
        chosen = sorted(chosen, key=lambda item: (item.get("occlusion") == "covered", _rect(item)[2] * _rect(item)[3]))
        data["coverKnown"] = scene.get("occlusion") == "opaque-rectangles"
        data["matches"] = {"count": len(chosen), "elements": [_element(item) for item in chosen[:LIMIT]]}
    return data


def print_capture(data: dict[str, Any]) -> None:
    build = data["build"]
    print(f"{data['kind']} {data['captureId']} at {data['capturedAt']}")
    print(f"look at: {data['look']}")
    print(f"screen: {data['world']} / {data['surface']}; active: "
          + (", ".join(name if value is True else f"{name}={value}" for name, value in data["active"].items()) or "none"))
    print(f"build: {build['appVersion']} {str(build['revision'])[:9]} ({build['dirtyState']})")
    if "source" in data:
        print(f"source: {data['source']['matches']} match(es)")
        for row in data["source"]["files"]:
            print(f"  {row['path']}: {row['now']}")
    if "matches" in data:
        found = data["matches"]
        print(f"elements: {found['count']} match(es), smallest first"
              + ("" if data["coverKnown"] else "; this older capture does not say which are hidden") + (f", first {LIMIT} shown" if found["count"] > LIMIT else ""))
        for item in found["elements"]:
            name = f"#{item['objectName']}" if item["objectName"] else ""
            print(f"  {item['component']}{name} | {item['source'] or 'source unknown'} | {item['rect']}"
                  + ("" if item["enabled"] else " | disabled") + (" | hidden behind another page" if item["covered"] else ""))
    elif "source" not in data:
        print(f"elements saved: {data['elements']}" + (" (list was cut short)" if data["elementsTruncated"] else "")
              + "; narrow with --at X,Y (screenshot pixels), --find TEXT or --source PATH")
