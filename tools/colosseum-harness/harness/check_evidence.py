"""Bounded source explanations for existing checks; never a runner or a gate.

The caller supplies context_for_task()['verification'] or selected check records.
Only QML test functions are inspected in this pilot. Other checks remain named
candidates. Registration is freshly resolved by the existing verification owner;
caller-supplied execution results are deliberately not evaluated or propagated.
"""
from __future__ import annotations

import hashlib
from pathlib import Path
import re
from typing import Any

from . import verification
from .repo import HarnessError
from .source_anchors import _tokens

_MAX_SOURCE_BYTES = 128 * 1024
_RANK_MAX_FILES = 64
_RANK_MAX_BYTES = 2 * 1024 * 1024
_RANK_SUFFIXES = {".qml", ".js", ".mjs", ".cpp", ".cc", ".cxx", ".py", ".ps1", ".json", ".sh"}
_VINYL_PATH = "tests/qml/tst_vinyl_live_artist.qml"
_VINYL_CASE = "test_onlinePlayUsesOnlyAdmittedExactSongsAndPreservesAlbumFallback"
_NON_CODE = re.compile(
    r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'|`(?:\\.|[^`\\])*`'
    r'|/(?:\\.|\[(?:\\.|[^\]\\\n])*\]|[^/\\\n])+/[a-z]*',
    re.S,
)
_FUNCTION = re.compile(r"\bfunction\s+(test_[A-Za-z0-9_]+)\s*\([^()]*\)\s*\{")
_ASSERTION = re.compile(r"(?<![\w.])(compare|verify|tryCompare|tryVerify)\s*\(")


def _mask(text: str) -> str:
    # Slash-delimited spans are masked conservatively, including regex literals.
    # Ambiguous division may be hidden too; false negatives stay candidates.
    return _NON_CODE.sub(lambda m: re.sub(r"[^\n]", " ", m.group()), text)


def _close(mask: str, start: int, opening: str, closing: str) -> int | None:
    depth = 0
    for index in range(start, len(mask)):
        if mask[index] == opening:
            depth += 1
        elif mask[index] == closing:
            depth -= 1
            if depth == 0:
                return index + 1
    return None


def _anchor(path: str, text: str, start: int, end: int) -> dict[str, Any]:
    expression = text[start:end].strip()
    return {"path": path, "line": text.count("\n", 0, start) + 1,
            "endLine": text.count("\n", 0, end) + 1,
            "expression": expression[:320], "truncated": len(expression) > 320}


def _words(text: str) -> set[str]:
    spaced = re.sub(r"([a-z])([A-Z])", r"\1 \2", text)
    return set(re.findall(r"[a-z][a-z0-9]+", spaced.casefold())) - {
        "the", "test", "tests", "and", "for", "from", "with", "this", "that", "check",
    }


def _qml_cases(path: str, text: str) -> list[dict[str, Any]]:
    mask = _mask(text)
    result = []
    for match in _FUNCTION.finditer(mask):
        end = _close(mask, match.end() - 1, "{", "}")
        if end is None:
            continue
        assertions = []
        for assertion in _ASSERTION.finditer(mask, match.end(), end):
            stop = _close(mask[:end], assertion.end() - 1, "(", ")")
            if stop is not None:
                assertions.append(_anchor(path, text, assertion.start(), stop))
        result.append({"name": match.group(1), "start": match.start(), "end": end,
                       "assertions": assertions})
    return result


def _within(root: Path, raw: str) -> Path | None:
    path = Path(raw)
    path = (path if path.is_absolute() else root / path).resolve()
    return path if root in path.parents else None


def _resolve(root: Path, selector: str, inventory) -> tuple[dict[str, Any], dict[str, Any]]:
    try:
        item = verification.resolve_test(root, selector, inventory=inventory)
    except (HarnessError, OSError) as exc:
        code = getattr(exc, "code", "REGISTRY_READ_ERROR")
        state = "not-registered" if code == "TEST_NOT_REGISTERED_IN_BUILD" else "unknown"
        (_, files), _ = inventory.configured_tests
        registry_files = [verification._display(root, path) for path in files]
        if not registry_files:
            state = "unavailable"
        return {}, {"state": state, "kind": "unknown", "registryFiles": registry_files,
                    "error": {"code": code, "message": str(exc)}, "executionProven": False}
    registration = dict(item.get("registration", {}))
    registration.update({"state": "registered", "executionProven": False,
                         "runnerAvailable": item.get("runnerAvailable"),
                         "canRun": item.get("canRun")})
    if registration.get("kind") == "ctest":
        registration["sourceInventoryNote"] = (
            "sourceCMake is a best-effort literal inventory; false does not rule out foreach registration."
        )
    return item, registration


def _configured_input(root: Path, item: dict[str, Any]) -> tuple[Path | None, dict[str, Any] | None, str | None]:
    """Read literal generated -input bindings, without expanding source CMake."""
    found: dict[Path, dict[str, Any]] = {}
    for raw in item.get("registration", {}).get("registryFiles", []):
        registry = Path(raw)
        if not registry.is_absolute():
            registry = root / registry
        try:
            data = registry.read_bytes()
        except OSError:
            return None, None, "A configured registry file could not be read."
        for number, line in enumerate(data.decode("utf-8", errors="replace").splitlines(), 1):
            match = re.fullmatch(r"\s*add_test\s*\((.*)\)\s*", line, re.I)
            if not match:
                continue
            tokens = [a or b for a, b in re.findall(r'"((?:\\.|[^"\\])*)"|([^\s()]+)', match.group(1))]
            if tokens and tokens[0] == "NAME":
                tokens = tokens[1:]
            if not tokens or tokens[0].casefold() != str(item.get("name", "")).casefold():
                continue
            if "-input" not in tokens or tokens.index("-input") + 1 >= len(tokens):
                continue
            raw_input = tokens[tokens.index("-input") + 1].replace("\\\\", "\\")
            # Relative generated inputs need the test's working directory, which
            # this pilot does not infer. Do not bind them to a guessed directory.
            if not Path(raw_input).is_absolute():
                return None, None, "Relative configured QML input has an unverified working directory."
            source = _within(root, raw_input)
            if source is None:
                return None, None, "Configured QML input escapes the repository; source was not read."
            if source.suffix.lower() != ".qml" or not source.is_file():
                return None, None, "Configured input is not an individual available QML file; it was not expanded."
            found[source] = {"path": str(raw), "line": number, "expression": line.strip(),
                             "sha256": hashlib.sha256(data).hexdigest()}
    if len(found) == 1:
        source, anchor = next(iter(found.items()))
        return source, anchor, None
    if len(found) > 1:
        return None, None, "Several configured QML inputs match this selector; source binding is ambiguous."
    return None, None, None


def _source(root: Path, selector: str, selected: dict[str, Any], item: dict[str, Any]) -> tuple[Path | None, str, dict[str, Any] | None, str | None]:
    if item.get("kind") == "ctest":
        path, anchor, error = _configured_input(root, item)
        if path is not None or error:
            return path, "configured-ctest-input" if path else "unavailable", anchor, error
    for raw in (selected.get("testPath"), selected.get("path"), selector):
        if isinstance(raw, str) and raw.lower().endswith(".qml"):
            path = _within(root, raw)
            if path is None:
                return None, "unavailable", None, "Selected source escapes the repository; it was not read."
            return path, "selected-source", None, None
    match = re.fullmatch(r"colosseum\.qml\.([A-Za-z0-9_]+)", selector)
    if match:
        path = _within(root, f"tests/qml/tst_{match.group(1)}.qml")
        return path, "filename-candidate", None, (
            "Source filename matches the selector convention; the configured input binding is unverified."
        )
    return None, "unavailable", None, "No individual QML assertion source is bound to this check."


def _vinyl_profile(path: str, text: str, case: dict[str, Any]) -> dict[str, Any] | None:
    if path != _VINYL_PATH or case["name"] != _VINYL_CASE:
        return None
    normalize = lambda value: re.sub(r"\s+", "", value)
    by_expression = {normalize(a["expression"]): a for a in case["assertions"] if not a["truncated"]}
    required = ["compare(popularPlay.count,1)",
                "compare(popularPlay.signalArguments[0][0].track.videoId,track.videoId)"]
    if not all(value in by_expression for value in required):
        return None
    mask = _mask(text)
    setup = []
    patterns = [
        (r'SignalSpy\s*\{\s*id:\s*popularPlay;\s*target:\s*page;\s*signalName:\s*"playSongRequested"\s*\}', 0, len(text)),
        (r'var\s+track\s*=\s*\{id:"exact-track",videoId:"abcdefghijk"[^\n]*', case["start"], case["end"]),
        (r"row\.activate\(Qt\.OtherFocusReason\);", case["start"], case["end"]),
    ]
    for pattern, start, end in patterns:
        matches = [m for m in re.compile(pattern).finditer(text, start, end) if mask[m.start()].strip()]
        if len(matches) != 1:
            return None
        match = matches[0]
        setup.append(_anchor(path, text, match.start(), match.end()))
    action_line = setup[-1]["line"]
    if not action_line <= by_expression[required[0]]["line"] <= by_expression[required[1]]["line"]:
        return None
    return {"assertions": [by_expression[value] for value in required], "setup": setup,
            "explanation": (
                "The source contains row.activate(...), a signal-count assertion of 1, "
                "and an equality assertion comparing emitted track.videoId with local "
                "track.videoId. The spy is configured for playSongRequested and the shown "
                "fixture initially declares abcdefghijk. Whether these statements were "
                "reached and passed remains unproved."
            ),
            "strongerClaimsOpen": [
                "This check has not been executed by the explainer; prior run results are not evaluated.",
                "Whether the quoted statements were reached and their assertions passed.",
                "Real catalogue/provider retrieval and coverage of other artist rows or the whole catalogue.",
                "Media resolution to a playable resource, decoding, audio-device output and audible playback.",
                "A current application build and the full production playback journey.",
            ]}


def _explain(root: Path, task: str, selected: dict[str, Any], selector: str, inventory) -> dict[str, Any]:
    item, registration = _resolve(root, selector, inventory)
    source, binding, registration_anchor, source_note = _source(root, selector, selected, item)
    row: dict[str, Any] = {
        "selector": selector, "testPath": None, "testCase": None, "status": "CANDIDATE",
        "evidenceType": "source-unavailable", "executed": False, "assertions": [],
        "sourceBinding": binding, "registration": registration,
        "explanation": source_note or "No supported assertion source was found.",
        "strongerClaimsOpen": ["Actual check execution and passing remain unevaluated.",
                              "Production behavior beyond the quoted source requires other evidence."],
    }
    if source_note:
        row["sourceNote"] = source_note
    if registration_anchor:
        row["registrationAnchor"] = registration_anchor
    if source is None:
        return row
    row["testPath"] = source.relative_to(root).as_posix()
    try:
        if source.stat().st_size > _MAX_SOURCE_BYTES:
            row["explanation"] = "QML source exceeds the pilot's bounded read limit; no assertions inspected."
            return row
        data = source.read_bytes()
        text = data.decode("utf-8-sig")
    except (OSError, UnicodeError) as exc:
        row["explanation"] = f"QML assertion source is unavailable: {exc}"
        return row
    row["sourceSha256"] = hashlib.sha256(data).hexdigest()
    cases = _qml_cases(row["testPath"], text)
    requested = selected.get("testCase")
    if isinstance(requested, str):
        cases = [case for case in cases if case["name"] == requested.split("::")[-1]]
    terms = _words(task)
    def score(case: dict[str, Any]) -> int:
        words = _words(case["name"] + " " + text[case["start"]:case["end"]])
        return len(terms & words)
    cases.sort(key=lambda case: (-score(case), case["start"]))
    row["evidenceType"] = "no-assertion-found"
    row["explanation"] = "No explicit supported assertion was found in a matching QML test function."
    if not cases:
        row["testCase"] = requested if isinstance(requested, str) else None
        return row
    case = cases[0]
    row["testCase"] = case["name"]
    row["caseAnchor"] = _anchor(row["testPath"], text, case["start"], text.find("{", case["start"]) + 1)
    if not case["assertions"]:
        return row
    row["evidenceType"] = "qml-assertion-candidate"
    row["assertions"] = case["assertions"][:3]
    row["explanation"] = (
        f"{case['name']} contains the quoted QML assertions. Selection uses textual overlap "
        "with the task; semantic relevance and actual execution remain unproved."
    )
    profile = _vinyl_profile(row["testPath"], text, case)
    if profile is not None:
        row.update(profile)
        row["evidenceType"] = "qml-signal-assertions"
    return row


def _rank_checks(root: Path, task: str, checks: list[tuple[dict[str, Any], str]],
                 anchors: list[dict[str, Any]]) -> list[tuple[dict[str, Any], str, dict[str, Any]]]:
    """Cheap name ranking plus bounded lexical inspection; never resolve or run every check."""
    terms = _tokens(task)
    symbols = {a["symbol"] for a in anchors if a.get("role") == "declaration"
               and isinstance(a.get("symbol"), str) and _tokens(a["symbol"]) & terms}
    files = {Path(a["path"]).name for a in anchors if a.get("role") == "declaration"
             and isinstance(a.get("path"), str)}
    cache: dict[Path, str] = {}
    files_read = bytes_read = 0

    def read(path: Path | None) -> str:
        nonlocal files_read, bytes_read
        if path is None or path.suffix.lower() not in _RANK_SUFFIXES or not path.is_file():
            return ""
        if path in cache:
            return cache[path]
        if files_read >= _RANK_MAX_FILES or bytes_read >= _RANK_MAX_BYTES:
            return ""
        try:
            remaining = min(_MAX_SOURCE_BYTES, _RANK_MAX_BYTES - bytes_read)
            if path.stat().st_size > remaining:
                return ""
            files_read += 1
            with path.open("rb") as handle:
                raw = handle.read(remaining)
            bytes_read += len(raw)
            cache[path] = raw.decode("utf-8-sig")
        except (OSError, UnicodeError):
            cache[path] = ""
        return cache[path]

    initial = []
    for index, (selected, selector) in enumerate(checks):
        label = " ".join(str(x) for x in (selector, selected.get("testPath", ""),
                                          selected.get("path", ""), selected.get("testCase", "")))
        name_hits = _tokens(label) & terms
        initial.append((index, selected, selector, label, name_hits))
    initial.sort(key=lambda item: (-len(item[4]), item[0]))
    ranked = []
    for index, selected, selector, label, name_hits in initial:
        candidates = []
        for raw in (selected.get("testPath"), selected.get("path"), selector):
            if isinstance(raw, str) and Path(raw).suffix.lower() in _RANK_SUFFIXES:
                path = _within(root, raw)
                if path is not None and path not in candidates:
                    candidates.append(path)
        match = re.fullmatch(r"colosseum\.qml\.([A-Za-z0-9_]+)", selector)
        if match:
            path = _within(root, f"tests/qml/tst_{match.group(1)}.qml")
            if path is not None and path not in candidates:
                candidates.append(path)
        evidence_paths = []
        texts = [label]
        for path in candidates:
            source = read(path)
            if not source:
                continue
            evidence_paths.append(path.relative_to(root).as_posix())
            texts.append(source)
            # A script can name a sibling fixture. Read literal QML references
            # for relevance only; do not infer execution or a configured binding.
            if path.suffix.lower() in {".ps1", ".py", ".sh"}:
                for raw in sorted(set(re.findall(r"""["']([^"'\n]+\.qml)["']""", source))):
                    for possible in (path.parent / raw, root / raw):
                        ref = _within(root, str(possible))
                        if ref is None or (root / "tests") not in ref.parents:
                            continue
                        fixture = read(ref)
                        if fixture:
                            evidence_paths.append(ref.relative_to(root).as_posix())
                            texts.append(fixture)
                            break
        combined = "\n".join(texts)
        symbol_hits = sorted(symbol for symbol in symbols
                             if re.search(r"(?<![\w$])" + re.escape(symbol) + r"(?![\w$])", combined))
        file_hits = sorted(name for name in files if name.casefold() in combined.casefold())
        source_hits = sorted(_tokens(combined) & terms)
        relevance = {"matchedSymbols": symbol_hits, "matchedAnchorFiles": file_hits,
                     "matchedNameTerms": sorted(name_hits), "matchedTaskTerms": source_hits,
                     "inspectedPaths": sorted(set(evidence_paths))}
        score = (len(symbol_hits), len(file_hits), len(name_hits), len(source_hits))
        ranked.append((score, index, selected, selector, relevance))
    ranked.sort(key=lambda item: (tuple(-v for v in item[0]), item[1]))
    return [(selected, selector, relevance) for _, _, selected, selector, relevance in ranked]


def explain_checks(root: Path, task: str, selected_checks: list[dict[str, Any] | str], *,
                   max_candidates: int = 3, source_anchors: list[dict[str, Any]] | None = None) -> dict[str, Any]:
    """Explain at most five existing selections, without altering or executing them.

    Pass the routed context's task and verification list, or explicit resolved
    check records. A dict may include testCase to narrow source inspection only;
    this never changes the selector or the runner's test selection. Missing
    registry/source/assertions remain candidates with explicit limitations.
    """
    if not isinstance(task, str):
        raise TypeError("task must be text")
    if type(max_candidates) is not int or not 1 <= max_candidates <= 5:
        raise ValueError("max_candidates must be between one and five")
    root = Path(root).resolve()
    checks = []
    for raw in selected_checks:
        selected = {"selector": raw} if isinstance(raw, str) else raw
        if not isinstance(selected, dict):
            raise TypeError("selected checks must be selectors or check objects")
        selector = selected.get("selector") or selected.get("name") or selected.get("path")
        if not isinstance(selector, str) or not selector.strip():
            raise ValueError("each selected check needs a selector, name or path")
        checks.append((selected, selector.strip()))
    ranked = _rank_checks(root, task, checks, source_anchors or [])
    candidates = []
    inventory = verification.Discovery(root)
    for selected, selector, relevance in ranked[:max_candidates]:
        row = _explain(root, task, selected, selector, inventory)
        row["relevance"] = relevance
        if row["testPath"] is None and selector in relevance["inspectedPaths"]:
            row["testPath"] = selector
            row["evidenceType"] = "source-candidate"
            row["explanation"] = ("Selected source is relevant by lexical inspection; "
                                  "this helper does not explain its assertion semantics or execute it.")
        candidates.append(row)
    return {"schemaVersion": 1, "stage": "source-inspection", "executed": False,
            "candidates": candidates,
            "omittedChecks": max(0, len(checks) - max_candidates),
            "limitations": [
                "Candidate order uses task terms, source anchors and bounded lexical source inspection; relevance is not semantic proof.",
                "QML test-function assertions only; no full JavaScript/CMake interpretation or catalogue scan.",
                "Candidates describe source and registration, not execution results or completion readiness.",
                "The caller owns the existing check selection; this helper never adds a gate or runs a check.",
            ]}
