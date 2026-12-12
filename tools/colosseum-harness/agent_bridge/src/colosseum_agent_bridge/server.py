from __future__ import annotations

import asyncio
import json
from typing import Any, Sequence

from mcp.server import MCPServer
from mcp.server.mcpserver.exceptions import ToolError
from mcp.types import ToolAnnotations

from .backend import (
    BackendError, HarnessBackend, ReadOnlyBackend, is_blocked_plan, is_completion_verdict,
    read_only_arguments, require_run_id, require_session, require_value,
)

JsonObject = dict[str, Any]
SERVER_NAME = "colosseum-agent-bridge"
SERVER_INSTRUCTIONS = (
    "This server provides bounded Colosseum semantic context, not generic execution. "
    "Start with colosseum_doctor, then colosseum_context_for_task for every engineering task. "
    "Treat stale or invalid intelligence as non-authoritative. "
    "Use the host's native filesystem, shell, Git, build, and test tools for execution. "
    "Use task-scoped colosseum_verify before completion. "
    "Lanista remains the runtime-journey authority."
)


def build_server(backend: HarnessBackend, *, read_only: bool = False) -> MCPServer:
    """Build the semantic server, enforcing HTTP policy below every tool."""
    if read_only:
        backend = ReadOnlyBackend(backend)
    instructions = SERVER_INSTRUCTIONS + (
        " This connection is read-only: execution is forced to dry-run and context does not unlock edits."
        if read_only else ""
    )
    mcp = MCPServer(SERVER_NAME, instructions=instructions)
    gate = asyncio.Semaphore(4)

    def annotation(always_read_only: bool = False) -> ToolAnnotations:
        return ToolAnnotations(read_only_hint=read_only or always_read_only, open_world_hint=False)

    async def invoke(operation: str, arguments: Sequence[str] = ()) -> JsonObject:
        try:
            async with gate:
                result = await backend.call(operation, arguments)
        except BackendError as exc:
            raise ToolError(str(exc)) from exc
        if not isinstance(result, dict):
            raise ToolError("Colosseum harness backend returned a non-object result")
        completion_verdict = is_completion_verdict(result, operation, arguments)
        if operation == "completion" and not completion_verdict:
            raise ToolError("Colosseum completion returned an invalid verdict")
        plan_arguments = read_only_arguments(operation, arguments) if read_only else arguments
        if result.get("ok") is False and not (completion_verdict or is_blocked_plan(result, operation, plan_arguments)):
            raise ToolError("Colosseum harness backend reported failure: "
                            + json.dumps(result, ensure_ascii=False, sort_keys=True))
        identity = {"server": SERVER_NAME, "transport": "streamable-http" if read_only else "stdio",
                    "readOnly": read_only, "executionAllowed": not read_only}
        if read_only:
            identity.update(forcedDryRun=operation in ("test", "journey", "verify"),
                            editAuthorizationGranted=False)
        return {**result, "_bridge": identity}

    def require_text(value: str, label: str) -> str:
        try:
            return require_session(value) if label == "session" else require_value(value, label)
        except BackendError as exc:
            raise ToolError(str(exc)) from exc

    @mcp.tool(annotations=annotation(True))
    async def colosseum_status() -> JsonObject:
        """Return current Colosseum repository/build/harness status."""
        return await invoke("status")

    @mcp.tool(annotations=annotation(True))
    async def colosseum_doctor() -> JsonObject:
        """Report portable capability tiers and actionable setup or freshness gaps."""
        return await invoke("doctor")

    @mcp.tool(annotations=annotation(True))
    async def colosseum_completion(run_id: str, proof: bool = False) -> JsonObject:
        """Read a frozen run's completion verdict; proof adds a check evidence report."""
        try:
            arguments = ["--run-id", require_run_id(run_id)]
        except BackendError as exc:
            raise ToolError(str(exc)) from exc
        if proof:
            arguments.append("--proof")
        return await invoke("completion", arguments)

    @mcp.tool(annotations=annotation(True))
    async def colosseum_inspect(target: str) -> JsonObject:
        """Inspect a Colosseum domain or path through the underlying harness."""
        return await invoke("inspect", (require_text(target, "target"),))

    @mcp.tool(annotations=annotation())
    async def colosseum_context_for_task(
        task: str,
        paths: list[str] | None = None,
        domain: str | None = None,
        session: str | None = None,
        compact: bool = False,
    ) -> JsonObject:
        """Return task context; compact adds source/check evidence. A local session records consultation."""
        arguments = [require_text(task, "task")]
        for path in paths or []:
            arguments.extend(("--path", require_text(path, "path")))
        if domain is not None:
            arguments.extend(("--domain", require_text(domain, "domain")))
        if session is not None:
            if read_only:
                raise ToolError("Read-only context cannot authorize a local edit session")
            arguments.extend(("--session", require_text(session, "session")))
        if compact:
            arguments.append("--compact")
        return await invoke("context-for-task", arguments)

    @mcp.tool(annotations=annotation())
    async def colosseum_test(selector: str, dry_run: bool = True) -> JsonObject:
        """Resolve or run a test surface. HTTP always forces dry-run."""
        return await invoke("test", (require_text(selector, "selector"),
                                    "--dry-run" if dry_run else "--run"))

    @mcp.tool(annotations=annotation(True))
    async def colosseum_journeys() -> JsonObject:
        """Enumerate existing Colosseum Lanista/runtime journeys."""
        return await invoke("journeys")

    @mcp.tool(annotations=annotation())
    async def colosseum_journey(name: str, dry_run: bool = True) -> JsonObject:
        """Resolve or run a journey. HTTP always forces dry-run."""
        return await invoke("journey", (require_text(name, "name"),
                                       "--dry-run" if dry_run else "--run"))

    @mcp.tool(annotations=annotation())
    async def colosseum_verify(
        dry_run: bool = True,
        paths: list[str] | None = None,
    ) -> JsonObject:
        """Plan or run scoped verification. HTTP always forces dry-run."""
        arguments: list[str] = []
        for path in paths or []:
            arguments.extend(("--path", require_text(path, "path")))
        arguments.append("--dry-run" if dry_run else "--run")
        return await invoke("verify", arguments)

    return mcp
