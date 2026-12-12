from __future__ import annotations

import asyncio
import json
import math
import os
import re
from dataclasses import dataclass
from typing import Any, Mapping, Protocol, Sequence

JsonObject = dict[str, Any]

ALLOWED_OPERATIONS = frozenset(
    {"status", "doctor", "inspect", "context-for-task", "test", "journeys", "journey", "verify", "completion"}
)


class BackendError(RuntimeError):
    """Expected harness-backend failure that is safe to surface to an MCP caller."""


class HarnessBackend(Protocol):
    async def call(
        self, operation: str, arguments: Sequence[str] = ()
    ) -> JsonObject:
        """Invoke one Colosseum semantic operation and return its JSON object."""


@dataclass(frozen=True, slots=True)
class JsonCliBackend:
    """Invoke a fixed Colosseum harness CLI prefix without a shell."""

    command_prefix: tuple[str, ...]
    timeout_seconds: float = 120.0
    read_only: bool = False

    async def call(
        self, operation: str, arguments: Sequence[str] = ()
    ) -> JsonObject:
        if operation not in ALLOWED_OPERATIONS:
            raise BackendError(f"unsupported Colosseum operation: {operation}")
        if not self.command_prefix:
            raise BackendError("Colosseum harness command is not configured")
        if not math.isfinite(self.timeout_seconds) or self.timeout_seconds <= 0:
            raise BackendError("backend timeout must be greater than zero")

        if self.read_only or operation == "completion":
            arguments = read_only_arguments(operation, arguments)
        argv = (*self.command_prefix, operation, *arguments, "--json")
        child_env = os.environ.copy()
        if self.read_only:
            child_env["PYTHONDONTWRITEBYTECODE"] = "1"
            child_env["COLOSSEUM_HARNESS_READ_ONLY"] = "1"
            child_env["GIT_OPTIONAL_LOCKS"] = "0"
        process = await asyncio.create_subprocess_exec(
            *argv,
            env=child_env,
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.PIPE,
        )

        try:
            stdout, stderr = await asyncio.wait_for(
                process.communicate(), timeout=self.timeout_seconds
            )
        except TimeoutError as exc:
            process.kill()
            await process.wait()
            raise BackendError(
                f"Colosseum harness timed out after {self.timeout_seconds:g}s"
            ) from exc

        except asyncio.CancelledError:
            if process.returncode is None:
                process.kill()
            await process.wait()
            raise

        stdout_text = stdout.decode("utf-8", errors="replace").strip()
        stderr_text = stderr.decode("utf-8", errors="replace").strip()
        payload = _decode_json_object(stdout_text)

        completion_verdict = is_completion_verdict(payload, operation, arguments)
        blocked_plan = is_blocked_plan(payload, operation, arguments)
        if process.returncode != 0 and not (
                process.returncode == 2 and (blocked_plan or completion_verdict and payload["ok"] is False)):
            detail = _failure_detail(payload, stderr_text, stdout_text)
            raise BackendError(
                f"Colosseum harness exited {process.returncode}: {detail}"
            )
        if payload is None:
            detail = stderr_text or stdout_text or "<no output>"
            raise BackendError(
                f"Colosseum harness did not return a JSON object: {detail}"
            )

        if operation == "completion" and (
                not completion_verdict or process.returncode != (0 if payload["ok"] else 2)):
            raise BackendError("Colosseum completion returned an invalid verdict")
        if payload.get("ok") is False and not (completion_verdict or blocked_plan and process.returncode == 2):
            raise BackendError(
                "Colosseum harness reported failure: "
                + json.dumps(payload, ensure_ascii=False, sort_keys=True)
            )
        return payload


def command_prefix_from_env(
    env: Mapping[str, str] | None = None,
) -> tuple[str, ...]:
    source = os.environ if env is None else env
    raw = source.get("COLOSSEUM_HARNESS_COMMAND_JSON", "").strip()
    if not raw:
        raise BackendError(
            "COLOSSEUM_HARNESS_COMMAND_JSON must be a JSON array of argv strings"
        )
    try:
        value = json.loads(raw)
    except json.JSONDecodeError as exc:
        raise BackendError(
            "COLOSSEUM_HARNESS_COMMAND_JSON is not valid JSON"
        ) from exc

    if (
        not isinstance(value, list)
        or not value
        or not all(isinstance(item, str) and item for item in value)
    ):
        raise BackendError(
            "COLOSSEUM_HARNESS_COMMAND_JSON must be a non-empty string array"
        )
    return tuple(value)


def timeout_from_env(
    env: Mapping[str, str] | None = None,
) -> float:
    source = os.environ if env is None else env
    raw = source.get("COLOSSEUM_HARNESS_TIMEOUT_SECONDS", "120").strip()
    try:
        timeout = float(raw)
    except ValueError as exc:
        raise BackendError(
            "COLOSSEUM_HARNESS_TIMEOUT_SECONDS must be numeric"
        ) from exc
    if not math.isfinite(timeout) or timeout <= 0:
        raise BackendError(
            "COLOSSEUM_HARNESS_TIMEOUT_SECONDS must be greater than zero"
        )
    return timeout


def _decode_json_object(text: str) -> JsonObject | None:
    if not text:
        return None
    try:
        value = json.loads(text)
    except json.JSONDecodeError:
        return None
    return value if isinstance(value, dict) else None


def _failure_detail(
    payload: JsonObject | None,
    stderr_text: str,
    stdout_text: str,
) -> str:
    if payload is not None:
        return json.dumps(payload, ensure_ascii=False, sort_keys=True)
    return stderr_text or stdout_text or "<no output>"


def require_value(value: str, label: str) -> str:
    """Prevent caller-provided values from becoming CLI options."""
    if not isinstance(value, str) or not value.strip():
        raise BackendError(f"{label} must not be empty")
    if len(value) > 16384 or "\x00" in value:
        raise BackendError(f"{label} is too long or contains a NUL character")
    if value.lstrip().startswith("-"):
        raise BackendError(f"{label} must be a value, not a CLI option")
    return value


def require_run_id(value: str) -> str:
    if not isinstance(value, str) or not re.fullmatch(r"run_[0-9a-f]{32}", value):
        raise BackendError("run_id must be an exact Harness run identifier")
    return value


def is_completion_verdict(payload: Any, operation: str, arguments: Sequence[str]) -> bool:
    """A blocked completion is a valid read-only verdict, not a transport error."""
    if operation != "completion" or not isinstance(payload, dict):
        return False
    data = payload.get("data")
    return (payload.get("command") == "completion" and "error" not in payload
            and type(payload.get("ok")) is bool and isinstance(data, dict)
            and len(arguments) >= 2 and arguments[0] == "--run-id"
            and data.get("runId") == arguments[1]
            and data.get("completionReady") is payload["ok"]
            and isinstance(data.get("completionBlockers"), list)
            and bool(data["completionBlockers"]) is not payload["ok"]
            and (data.get("completionLevel") in ("static", "runtime") if payload["ok"]
                 else data.get("completionLevel") is None)
            and (isinstance(data.get("proofReport"), dict)
                 and data["proofReport"].get("runId") == arguments[1]
                 if "--proof" in arguments else "proofReport" not in data))


def is_blocked_plan(payload: Any, operation: str, arguments: Sequence[str]) -> bool:
    """Keep valid dry-run diagnostics as structured tool results."""
    if operation not in ("test", "verify") or "--dry-run" not in arguments or "--run" in arguments:
        return False
    if not isinstance(payload, dict) or payload.get("command") != operation or payload.get("ok") is not False:
        return False
    data = payload.get("data")
    if not isinstance(data, dict) or data.get("dryRun") is not True:
        return False
    if operation == "test":
        return ("error" not in payload and data.get("status") == "BLOCKED"
                and data.get("executed") is False and data.get("canRun") is False
                and isinstance(data.get("selectedTests"), list) and isinstance(data.get("error"), dict))
    scope = data.get("scope")
    checks = data.get("checks")
    if (not isinstance(scope, dict) or scope.get("kind") not in ("explicit-paths", "dirty-tree")
            or not isinstance(scope.get("paths"), list) or data.get("completionReady") is not False
            or not isinstance(data.get("selectedChecks"), list) or not isinstance(checks, list)
            or len(data["selectedChecks"]) != len(checks)):
        return False
    if not checks:
        return isinstance(payload.get("error"), dict) and payload["error"].get("code") == "NO_VERIFICATION_SURFACE"
    return ("error" not in payload and all(isinstance(check, dict) and check.get("executed") is False
                and check.get("status") in ("PLANNED", "BLOCKED") for check in checks)
            and any(check["status"] == "BLOCKED" for check in checks))


def read_only_arguments(operation: str, arguments: Sequence[str]) -> tuple[str, ...]:
    """Enforce an allowlist independently of MCP annotations."""
    args = list(arguments)
    if len(args) > 130 or not all(isinstance(item, str) for item in args):
        raise BackendError("invalid read-only argument list")
    if operation in ("status", "doctor", "journeys"):
        if args:
            raise BackendError(f"{operation} takes no arguments")
        return ()
    if operation == "completion":
        if (len(args) not in (2, 3) or args[0] != "--run-id"
                or (len(args) == 3 and args[2] != "--proof")):
            raise BackendError("completion accepts only --run-id and optional --proof")
        require_run_id(args[1])
        return tuple(args)
    if operation == "inspect":
        if len(args) != 1:
            raise BackendError("inspect requires exactly one target")
        return (require_value(args[0], "target"),)
    if operation in ("test", "journey"):
        if not args or any(flag not in ("--dry-run", "--run") for flag in args[1:]):
            raise BackendError(f"invalid read-only {operation} arguments")
        return (require_value(args[0], "selector"), "--dry-run")
    if operation not in ("context-for-task", "verify"):
        raise BackendError(f"operation is unavailable in read-only mode: {operation}")
    output: list[str] = []
    if operation == "context-for-task":
        if not args:
            raise BackendError("context-for-task requires a task")
        output.append(require_value(args.pop(0), "task"))
    index = 0
    allowed_pairs = {"--path", "--domain"} if operation == "context-for-task" else {"--path"}
    while index < len(args):
        flag = args[index]
        if flag in allowed_pairs and index + 1 < len(args):
            output.extend((flag, require_value(args[index + 1], flag)))
            index += 2
        elif operation == "verify" and flag in ("--run", "--dry-run"):
            index += 1
        elif operation == "context-for-task" and flag == "--compact":
            output.append(flag)
            index += 1
        elif operation == "context-for-task" and flag == "--read-only":
            index += 1
        else:
            raise BackendError(f"argument unavailable in read-only mode: {flag}")
    output.append("--read-only" if operation == "context-for-task" else "--dry-run")
    return tuple(output)


@dataclass(frozen=True, slots=True)
class ReadOnlyBackend:
    backend: HarnessBackend

    async def call(self, operation: str, arguments: Sequence[str] = ()) -> JsonObject:
        return await self.backend.call(operation, read_only_arguments(operation, arguments))


def require_session(value: str) -> str:
    """A short opaque client session identifier, safe in hooks and receipts."""
    require_value(value, "session")
    if len(value) > 256 or any(ord(character) < 32 or ord(character) == 127 for character in value):
        raise BackendError("session must be at most 256 characters and contain no control characters")
    return value
