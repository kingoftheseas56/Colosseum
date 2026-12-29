"""Opt-in task context presentation; detailed routing remains the CLI's owner."""
from __future__ import annotations

from contextlib import redirect_stdout
from copy import deepcopy
from io import StringIO
import json
from pathlib import Path
import sys
from typing import Any, Callable

from .cli import build_parser

JsonObject = dict[str, Any]


def _freshness_summary(value: JsonObject) -> JsonObject:
    keys = ("state", "authoritative", "algorithm", "basisHead", "currentHead",
            "headMoved", "expectedFingerprint", "actualFingerprint")
    result = {key: deepcopy(value[key]) for key in keys if key in value}
    changed = value.get("changedSinceBasis")
    if isinstance(changed, list):
        result["changedPathCount"] = len(changed)
    return result


def compact_task_context(
    payload: JsonObject, *, source_evidence: Any, check_evidence: Any,
) -> JsonObject:
    """Compose producer evidence without interpreting it as an executed check.

    Producer gaps and ambiguities are retained. Only an identical copy of the
    context's freshness inventory is summarized. This function neither finds
    source nor resolves/runs tests; its caller supplies the producer records.
    """
    if payload.get("ok") is not True:
        return deepcopy(payload)
    if payload.get("command") != "context-for-task":
        raise ValueError("Compact presentation is only available for context-for-task.")
    data = payload.get("data")
    repo = payload.get("repo")
    if not isinstance(data, dict) or not isinstance(repo, dict) or not repo.get("root"):
        raise ValueError("Task context is missing its data or checkout identity.")
    json.dumps([source_evidence, check_evidence])
    result = deepcopy(payload)
    result["repo"] = {key: deepcopy(value) for key, value in repo.items() if key != "dirty"}
    if isinstance(repo.get("dirty"), list):
        result["repo"]["dirtyPathCount"] = len(repo["dirty"])
    fresh = data.get("freshness", {})
    if not isinstance(fresh, dict):
        raise ValueError("Task context freshness must be an object.")
    view = {
        "view": "compact",
        "task": data.get("task"),
        "freshness": _freshness_summary(fresh),
        "domains": [],
        "sourceEvidence": deepcopy(source_evidence),
        "checkEvidence": deepcopy(check_evidence),
        "proofBoundary": (
            "Source and assertion inspection only. This response does not execute "
            "checks, establish a fresh build, or prove runtime completion."
        ),
    }
    source = view["sourceEvidence"]
    if isinstance(source, dict) and source.get("freshness") == fresh:
        source["freshness"] = _freshness_summary(fresh)
    for domain in data.get("domains", []):
        if not isinstance(domain, dict):
            raise ValueError("Task context contains an invalid domain.")
        view["domains"].append({
            key: deepcopy(domain[key]) for key in (
                "id", "displayName", "matchReasons", "host", "featureStatus",
                "changedSinceMap",
            ) if key in domain
        })
    retained = (
        "provenResults", "ambiguous", "routingResolved", "authoritative", "knownConstraints",
        "verification", "degradations", "unresolvedPaths", "readOnly",
        "consultation", "runId", "receiptPath", "frozenJourneys",
        "completionReady", "completionLevel", "completionBlockers",
    )
    for key in retained:
        if key in data:
            view[key] = deepcopy(data[key])
    view["fullDiagnostics"] = {
        "cli": "Repeat the query without --compact.",
        "mcp": "Repeat colosseum_context_for_task with compact=false.",
        "note": "Use a sessionless query to retrieve detail without recording consultation again.",
        "omittedDataKeys": sorted(set(data) - set(view)),
    }
    result["data"] = view
    for item in result.get("evidence", []):
        if isinstance(item, dict) and item.get("kind") == "map-context":
            if isinstance(item.get("freshness"), dict):
                item["freshness"] = _freshness_summary(item["freshness"])
    warnings = result.setdefault("warnings", [])
    state = fresh.get("state")
    if state != "FRESH":
        warning = (
            f"Map freshness is {state or 'unreported'}; inspect current source for "
            "the listed changed sections before relying on mapped behavior. "
            "Full diagnostics retain the complete change inventory."
        )
        if warning not in warnings:
            warnings.append(warning)
    return result


def project_task_context(payload: JsonObject) -> JsonObject:
    """Read bounded evidence for the context's existing routes and check choices."""
    if payload.get("ok") is not True:
        return deepcopy(payload)
    data, repo = payload.get("data"), payload.get("repo")
    if (payload.get("command") != "context-for-task" or not isinstance(data, dict)
            or not isinstance(repo, dict) or not repo.get("root")):
        raise ValueError("Compact evidence requires task context and checkout identity.")
    # Keep default CLI operation independent of the optional presentation helpers.
    from .check_evidence import explain_checks
    from .source_anchors import locate_source_anchors

    root = Path(repo["root"])
    task = data.get("task")
    source = locate_source_anchors(root, task, payload)
    return compact_task_context(
        payload,
        source_evidence=source,
        check_evidence=explain_checks(root, task, data.get("verification", []),
                                      source_anchors=source["anchors"]),
    )


def compact_cli(
    delegate: Callable[[list[str]], int],
    projector: Callable[[JsonObject], JsonObject],
    argv: list[str] | None = None,
) -> int:
    """Add --compact at a clean launcher seam without copying CLI dispatch.

    All routing, consultation, receipt side effects and errors still come from
    the original delegate, exactly once. The projector only handles successful
    context responses after that operation has finished.
    """
    arguments = list(sys.argv[1:] if argv is None else argv)
    if "--compact" not in arguments:
        return delegate(arguments)
    detailed = [value for value in arguments if value != "--compact"]
    parsed = build_parser().parse_args(detailed)
    if parsed.command != "context-for-task":
        print("--compact is only available for context-for-task.", file=sys.stderr)
        return 2
    if "--json" not in detailed:
        detailed.append("--json")
    output = StringIO()
    with redirect_stdout(output):
        code = delegate(detailed)
    raw = output.getvalue()
    if code:
        print(raw, end="")
        return code
    try:
        payload = json.loads(raw)
    except (TypeError, ValueError):
        print(raw, end="")
        print("Compact view requires a valid CLI JSON response.", file=sys.stderr)
        return 2
    if not isinstance(payload, dict) or payload.get("ok") is not True:
        print(raw, end="")
        return 2
    try:
        result = projector(payload)
        if not isinstance(result, dict) or result.get("ok") is not True:
            raise ValueError("Compact projector did not return successful context.")
        encoded = json.dumps(result, indent=2, ensure_ascii=True)
    except Exception as exc:
        # Include original diagnostics and any completed consultation in a
        # failed envelope; do not turn missing producer evidence into success.
        payload["ok"] = False
        payload["error"] = {
            "code": "COMPACT_VIEW_UNAVAILABLE",
            "message": str(exc),
            "details": {"nextAction": "Retry without --compact for full diagnostics."},
        }
        print(json.dumps(payload, indent=2, ensure_ascii=True))
        return 2
    print(encoded)
    return 0
