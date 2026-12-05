"""Bounded, read-only source starting points for already resolved task domains.

This is a lexical QML/JavaScript locator, not a call graph or runtime verifier.
Other source languages get labelled line matches. No map, Git state, or source
is rewritten; freshness belongs to the supplied context, not this scan.
"""
from __future__ import annotations

from collections import Counter, defaultdict
from copy import deepcopy
import hashlib
import math
from pathlib import Path
import re
from typing import Any

from .intelligence import entry_path_records
from .repo import HarnessError, normalize_repo_paths

MAX_FILES = 32
MAX_FILE_BYTES = 512 * 1024
_TOKEN = re.compile(r"[A-Z]+(?=[A-Z][a-z]|\b)|[A-Z]?[a-z]+|[0-9]+")
_STOP = set("a an and are as at be by can code differ different do does for from how "
            "in into is it its locate of on or return source task than that the their "
            "this to versus vs what when where which with action".split())
_WORDS = {"activation": "activate", "activated": "activate", "activating": "activate",
          "inspection": "inspect", "inspecting": "inspect"}
_LEXEME = re.compile(
    r"""//[^\n]*|/\*[\s\S]*?\*/|'(?:\\[\s\S]|[^'\\])*'|"(?:\\[\s\S]|[^"\\])*"|`(?:\\[\s\S]|[^`\\])*`|"""
    r"(?P<prefix>\b(?:return|throw|case|yield)\b\s*|[=(:,!&|?;\[{\n]\s*)"
    r"(?P<regexp>/(?![/*])(?:\\[^\n]|\[(?:\\[^\n]|[^\]\\\n])*\]|[^/\\[\n])+/[a-z]*)"
)
_SLASH_PAIR = re.compile(r"/(?![/*=])(?:\\[^\n]|[^/\n])+/")
_DECL = re.compile(
    r"\bfunction\s+(?P<function>[A-Za-z_$][\w$]*)\s*\([^)]*\)"
    r"\s*(?::\s*[\w.<>]+)?\s*\{|"
    r"(?<![\w$.])(?P<handler>(?:[A-Za-z_$][\w$]*\.)?on[A-Z][\w$]*)\s*:"
)
_COMPONENT = re.compile(r"\b([A-Z][A-Za-z0-9_]*)\s*\{")
_IDENTIFIER = re.compile(r"[A-Za-z_$][\w$]*(?:\.[A-Za-z_$][\w$]*)*")


def _tokens(text: str) -> set[str]:
    words = {word.casefold() for word in _TOKEN.findall(text)}
    words = {_WORDS.get(word, word) for word in words}
    return {word[:-1] if len(word) > 3 and word.endswith("s") and not word.endswith("ss")
            else word for word in words if word not in _STOP and len(word) > 2}


def _blank(text: str) -> str:
    return re.sub(r"[^\n]", " ", text)


def _views(text: str) -> tuple[str, str]:
    # Keep quoted action values for matching, but never parse declarations inside them.
    def replace(match: re.Match, structural: bool) -> str:
        if match["regexp"] is not None:
            return match["prefix"] + _blank(match["regexp"])
        return _blank(match[0]) if structural or match[0].startswith(("//", "/*")) else match[0]
    return (_LEXEME.sub(lambda match: replace(match, False), text),
            _LEXEME.sub(lambda match: replace(match, True), text))


def _declarations(structure: str) -> list[dict[str, Any]]:
    spans = []
    for match in _DECL.finditer(structure):
        start = match.start()
        line_end = structure.find("\n", match.end())
        if line_end < 0:
            line_end = len(structure)
        if match["function"]:
            opening = match.end() - 1
        else:
            block = re.match(
                r"\s*(?:(?:function\s*\([^)]*\)|(?:\([^)]*\)|[\w$]+)\s*=>)\s*)?\{",
                structure[match.end():])
            opening = (match.end() + block.end() - 1 if block
                       else structure.find("{", match.end(), line_end))
        end = line_end
        if opening >= 0:
            depth = 1
            for index in range(opening + 1, len(structure)):
                depth += (structure[index] == "{") - (structure[index] == "}")
                if depth == 0:
                    end = index + 1
                    break
        spans.append({"symbol": match["function"] or match["handler"],
                      "start": start, "end": end,
                      "line": structure.count("\n", 0, start) + 1,
                      "column": start - structure.rfind("\n", 0, start),
                      "endLine": structure.count("\n", 0, end) + 1})
    return spans


def locate_source_anchors(
    root: Path | str,
    task: str,
    resolved_context: dict[str, Any],
    *,
    max_anchors: int = 5,
) -> dict[str, Any]:
    """Accept context_for_task's data (or its CLI envelope); return JSON-safe evidence.

    Read at most MAX_FILES mapped files and one hop of same-directory QML
    component references in total. Exact requested symbols and all alternatives
    to selected ambiguous symbols can exceed max_anchors. Lines are 1-based.
    """
    root = Path(root).resolve()
    if not root.is_dir():
        raise HarnessError("SOURCE_ROOT_NOT_FOUND", "Source checkout root does not exist.")
    if not isinstance(task, str) or not task.strip():
        raise HarnessError("INVALID_TASK", "task must not be empty.")
    if not isinstance(max_anchors, int) or isinstance(max_anchors, bool) or not 1 <= max_anchors <= 20:
        raise HarnessError("INVALID_ANCHOR_LIMIT", "max_anchors must be between 1 and 20.")
    if not isinstance(resolved_context, dict):
        raise HarnessError("INVALID_CONTEXT", "Use the existing resolved task context.")
    context = resolved_context.get("data", resolved_context)
    if not isinstance(context, dict) or not isinstance(context.get("domains"), list):
        raise HarnessError("INVALID_CONTEXT", "Resolved context must contain a domains list.")
    domains = [domain for domain in context["domains"] if isinstance(domain, dict)]
    result: dict[str, Any] = {
        "schema": "colosseum.source-anchors.v1", "root": str(root), "task": task,
        "evidenceKind": "source-declaration", "runtimeVerified": False,
        "freshness": deepcopy(context.get("freshness")),
        "degradations": deepcopy(context.get("degradations", [])),
        "knownConstraints": deepcopy(context.get("knownConstraints", [])),
        "routingAmbiguous": bool(context.get("ambiguous", len(domains) > 1)),
        "warnings": deepcopy(resolved_context.get("warnings", [])),
        "domains": [{"id": domain.get("id"),
                     "changedSinceMap": deepcopy(domain.get("changedSinceMap", []))}
                    for domain in domains],
        "anchors": [], "ambiguities": [], "gaps": [],
        "limitations": [
            "Lexical starting locations only; no demonstrated runtime route or complete call graph.",
            "Action, surface and platform branches require reading the returned source spans.",
            "Freshness is caller-supplied; current file hashes identify this separate source read.",
        ],
    }
    if context is not resolved_context:
        result["warnings"].extend(deepcopy(context.get("warnings", [])))
    gaps = result["gaps"]
    requests: dict[str, dict[str, Any]] = {}
    proofs: list[tuple[str, str, str, str]] = []
    query = _tokens(task)
    exact = {value[:-2] if value.endswith("()") else value
             for value in re.findall(r"`([^`]+)`", task)}
    exact = {value for value in exact if _IDENTIFIER.fullmatch(value)}
    exact.update(re.findall(r"\b([a-z_$][\w$]*[A-Z_][\w$]*)\s*\(", task))

    def add_path(raw: Any, domain_id: str, reason: str) -> str | None:
        if not isinstance(raw, str) or not raw.strip():
            return None
        try:
            relative = normalize_repo_paths([raw], "source anchor")[0]
            candidate = (root / relative).resolve()
            candidate.relative_to(root)
        except (HarnessError, OSError, ValueError, IndexError):
            gaps.append({"code": "SOURCE_PATH_REJECTED", "path": raw, "domain": domain_id})
            return None
        entry = requests.setdefault(relative, {"domains": set(), "reasons": set()})
        entry["domains"].add(domain_id)
        entry["reasons"].add(reason)
        return relative

    for domain in domains:
        domain_id = str(domain.get("id", ""))
        host = domain.get("host") or {}
        if isinstance(host, dict):
            path = add_path(host.get("path"), domain_id, "mapped host")
            if path:
                if isinstance(host.get("anchor"), str) and host["anchor"]:
                    proofs.append((path, host["anchor"], domain_id, "host"))
                else:
                    gaps.append({"code": "HOST_ANCHOR_UNSPECIFIED", "path": path, "domain": domain_id})
        mapped = {"entry_points": domain.get("entryPoints", []),
                  "owners": domain.get("owners", []), "source_roots": domain.get("sourceRoots", [])}
        for kind, path, _weight in entry_path_records(mapped):
            add_path(path, domain_id, "mapped " + kind)
        for path in domain.get("qmlFiles", []):
            add_path(path, domain_id, "mapped qml file")
        for owner in domain.get("owners", []):
            if not isinstance(owner, dict):
                continue
            for proof in owner.get("provenance", []):
                if not isinstance(proof, dict):
                    continue
                path = add_path(proof.get("path"), domain_id, "mapped provenance")
                needle = proof.get("contains")
                if path and isinstance(needle, str) and needle:
                    proofs.append((path, needle, domain_id, "owner"))

    sources: dict[str, dict[str, Any]] = {}
    attempted: set[str] = set()
    read_attempts = 0
    files_read = 0

    def read_source(path: str) -> None:
        nonlocal read_attempts, files_read
        if path in attempted:
            return
        attempted.add(path)
        if read_attempts >= MAX_FILES:
            gaps.append({"code": "FILE_LIMIT", "path": path})
            return
        candidate = (root / path).resolve()
        try:
            candidate.relative_to(root)
            if candidate.is_dir():
                gaps.append({"code": "DIRECTORY_NOT_EXPANDED", "path": path})
                return
            read_attempts += 1
            with candidate.open("rb") as handle:
                raw = handle.read(MAX_FILE_BYTES + 1)
            files_read += 1
            if len(raw) > MAX_FILE_BYTES:
                gaps.append({"code": "FILE_TOO_LARGE", "path": path})
                return
            text = raw.decode("utf-8-sig")
        except (OSError, UnicodeError, ValueError) as exc:
            gaps.append({"code": "SOURCE_UNAVAILABLE", "path": path, "error": type(exc).__name__})
            return
        if "\0" in text:
            gaps.append({"code": "NON_TEXT_SOURCE", "path": path})
            return
        code, structure = _views(text)
        uncertain = any(re.search(r"[{}]|\bfunction\b|\bon[A-Z]\w*\s*:", match[0])
                        for match in _SLASH_PAIR.finditer(structure))
        if uncertain:
            gaps.append({"code": "LEXICAL_SCOPE_UNCERTAIN", "path": path,
                         "reason": "Unclassified slash expression can affect declaration boundaries; inspect source directly."})
        sources[path] = {
            "text": text, "code": code, "structure": structure, "lines": text.splitlines(),
            "sha256": hashlib.sha256(raw).hexdigest(),
            "uncertain": uncertain,
            "spans": _declarations(structure) if not uncertain and candidate.suffix.lower() in {".qml", ".js", ".mjs"} else [],
        }

    for path in list(requests):
        read_source(path)
    # Only literal component instantiations in mapped QML files, not a directory walk.
    for path, source in list(sources.items()):
        if Path(path).suffix != ".qml" or requests[path]["reasons"] == {"mapped host"}:
            continue
        names = set(_COMPONENT.findall(source["structure"]))
        for name in sorted(names, key=lambda value: (-len(_tokens(value) & query), value)):
            relative = (Path(path).parent / (name + ".qml")).as_posix()
            if not (root / relative).is_file():
                continue  # Qt/imported types need not have a sibling file.
            for domain_id in requests[path]["domains"]:
                add_path(relative, domain_id, "component referenced by " + path)
            read_source(relative)

    def anchor(path: str, span: dict[str, Any], role: str, reason: str,
               evidence_line: int | None = None) -> dict[str, Any]:
        source = sources[path]
        focus = evidence_line or span["line"]
        lo = max(span["line"], focus - 2)
        hi = min(span["endLine"], focus + 4)
        lines = sorted({span["line"], *range(lo, hi + 1)})
        return {
            "path": path, "symbol": span.get("symbol"), "line": span["line"],
            "column": span.get("column", 1), "endLine": span["endLine"], "role": role, "reason": reason,
            "domainIds": sorted(requests[path]["domains"]),
            "evidenceKind": "source-declaration" if span.get("symbol") or role == "host" else "source-match",
            "sha256": source["sha256"],
            "excerpt": [{"line": line, "text": source["lines"][line - 1][:260]}
                        for line in lines if 0 < line <= len(source["lines"])],
        }

    anchors = result["anchors"]
    for path, needle, domain_id, role in proofs:
        if path not in sources:
            continue  # The read failure/limit already explains why this is unresolved.
        source = sources[path]
        if source["uncertain"]:
            continue
        matches = [match for match in re.finditer(re.escape(needle), source["code"])
                   if source["structure"][match.start():match.end()].strip()]
        if not matches:
            gaps.append({"code": "MAPPED_ANCHOR_MISSING", "path": path,
                         "domain": domain_id, "expected": needle, "role": role})
        locations = []
        for match in matches:
            line = source["code"].count("\n", 0, match.start()) + 1
            column = match.start() - source["code"].rfind("\n", 0, match.start())
            locations.append({"path": path, "line": line, "column": column})
            if role == "host":
                enclosing = [span for span in source["spans"]
                             if span["start"] <= match.start() < span["end"]]
                symbol = min(enclosing, key=lambda span: span["end"] - span["start"])["symbol"] if enclosing else None
                anchors.append(anchor(path, {"line": line, "column": column, "endLine": line, "symbol": symbol},
                                      "host", "Mapped host literal exists in current source; runtime route is unproved."))
        if len(locations) > 1:
            result["ambiguities"].append({"code": "MAPPED_ANCHOR_AMBIGUOUS", "expected": needle,
                                          "domain": domain_id, "role": role, "locations": locations})

    candidates = []
    for path, source in sources.items():
        if requests[path]["reasons"] == {"mapped host"}:
            continue
        for span in source["spans"]:
            body = source["code"][span["start"]:span["end"]]
            hits = _tokens(body) & query
            if hits or span["symbol"] in exact:
                candidates.append({"path": path, **span, "hits": hits,
                                   "nameHits": _tokens(span["symbol"]) & query})
        if not source["spans"] and Path(path).suffix.lower() not in {".qml", ".js", ".mjs"}:
            for number, line in enumerate(source["code"].splitlines(), 1):
                hits = _tokens(line) & query
                if hits:
                    candidates.append({"path": path, "symbol": None, "line": number,
                                       "column": 1, "endLine": number, "hits": hits, "nameHits": set()})
    frequency = Counter(word for item in candidates for word in item["hits"])
    weights = {word: 1 + math.log((len(candidates) + 1) / (count + 1))
               for word, count in frequency.items()}
    for item in candidates:
        item["score"] = sum(weights[word] for word in item["hits"]) + 2 * sum(weights[word] for word in item["nameHits"])
    candidates.sort(key=lambda item: (item["symbol"] not in exact, -len(item["hits"]), -item["score"],
                                      item["path"], item["line"]))
    by_symbol: dict[str, list[dict[str, Any]]] = defaultdict(list)
    for path, source in sources.items():
        for span in source["spans"]:
            by_symbol[span["symbol"]].append({"path": path, **span})
    for symbol in sorted(exact):
        if not by_symbol[symbol]:
            gaps.append({"code": "SYMBOL_NOT_LOCATED", "symbol": symbol,
                         "reason": "No QML/JavaScript declaration in the inspected scope; not a checkout-wide absence claim."})
    selected = candidates[:max(0, max_anchors - len(anchors))]
    selected.extend(item for item in candidates if item["symbol"] in exact and item not in selected)
    selected_symbols = {item["symbol"] for item in selected if item["symbol"]}
    for symbol in sorted(selected_symbols):
        alternatives = by_symbol[symbol]
        if len(alternatives) > 1:
            result["ambiguities"].append({
                "code": "SYMBOL_SCOPE_AMBIGUOUS", "symbol": symbol,
                "reason": "Multiple declarations; action, surface or platform scope is not resolved.",
                "locations": [{"path": item["path"], "line": item["line"], "column": item["column"]}
                              for item in alternatives],
            })
            keys = {(item["path"], item["line"], item["column"]) for item in selected}
            selected.extend(item for item in alternatives
                            if (item["path"], item["line"], item["column"]) not in keys)
    for item in selected:
        path = item["path"]
        source = sources[path]
        lines = source["code"].splitlines()
        body_lines = range(item["line"] + 1, min(item["endLine"], len(lines)) + 1)
        focus = max(body_lines or [item["line"]],
                    key=lambda number: sum(weights.get(word, 1) for word in _tokens(lines[number - 1]) & query))
        hits = sorted(item.get("hits", _tokens(source["code"][item.get("start", 0):item.get("end", 0)]) & query))
        reason = ("Exact requested declaration." if item["symbol"] in exact
                  else "Lexical match: " + ", ".join(hits) + ". Read the span for conditional routes.")
        anchors.append(anchor(path, item, "declaration" if item["symbol"] else "match", reason, focus))
    unique = {(item["path"], item["line"], item["column"], item["role"]): item for item in anchors}
    result["anchors"] = list(unique.values())
    omitted = len({(item["path"], item["line"], item["column"]) for item in candidates} -
                  {(item["path"], item["line"], item["column"]) for item in selected})
    if omitted:
        gaps.append({"code": "RANKED_SELECTION", "omittedCandidates": omitted,
                     "reason": "Other lexical matches remain; action/surface/platform coverage is not exhaustive."})
    if not candidates:
        gaps.append({"code": "NO_RELEVANT_DECLARATION", "reason": "No task-matching declaration in the inspected scope."})
    result["scope"] = {"filesRead": files_read, "filesParsed": len(sources),
                       "readAttempts": read_attempts, "paths": list(sources),
                       "maxFiles": MAX_FILES, "maxFileBytes": MAX_FILE_BYTES, "componentHops": 1}
    result["selection"] = {"requestedBudget": max_anchors, "anchorCount": len(result["anchors"]),
                           "matchingCandidates": len(candidates), "omittedCandidates": omitted}
    return result
