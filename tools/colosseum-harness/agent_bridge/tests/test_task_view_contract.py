"""Compact presentation contracts through MCP; no application runtime claims."""
from __future__ import annotations

import asyncio

import pytest
from mcp import Client

from colosseum_agent_bridge.backend import BackendError, read_only_arguments
from colosseum_agent_bridge.server import build_server
from test_contract import FakeBackend, result_text


def test_compact_is_optional_and_forwards_existing_local_scope():
    backend = FakeBackend()

    async def scenario():
        async with Client(build_server(backend)) as client:
            listed = await client.list_tools()
            tool = next(t for t in listed.tools if t.name == "colosseum_context_for_task")
            compact = tool.input_schema["properties"]["compact"]
            assert compact["default"] is False
            assert compact["type"] == "boolean"
            assert tool.input_schema["required"] == ["task"]
            await client.call_tool("colosseum_context_for_task", {"task": "Open panel"})
            await client.call_tool("colosseum_context_for_task", {
                "task": "Open panel", "compact": True, "paths": ["qml/Panel.qml"],
                "domain": "panel", "session": "manual:pilot"})
    asyncio.run(scenario())
    assert backend.calls == [
        ("context-for-task", ("Open panel",)),
        ("context-for-task", ("Open panel", "--path", "qml/Panel.qml",
                              "--domain", "panel", "--session", "manual:pilot", "--compact")),
    ]


def test_compact_http_context_retains_read_only_policy():
    backend = FakeBackend()

    async def scenario():
        async with Client(build_server(backend, read_only=True)) as client:
            result = await client.call_tool("colosseum_context_for_task",
                                           {"task": "Open panel", "compact": True})
            assert not result.is_error
            assert result.structured_content["_bridge"]["editAuthorizationGranted"] is False
            failure = await client.call_tool("colosseum_context_for_task", {
                "task": "Open panel", "compact": True, "session": "manual:pilot"})
            assert failure.is_error
            assert "cannot authorize a local edit session" in result_text(failure)
            await client.call_tool("colosseum_test", {"selector": "panel", "dry_run": False})
            await client.call_tool("colosseum_verify", {"dry_run": False})
    asyncio.run(scenario())
    assert backend.calls == [
        ("context-for-task", ("Open panel", "--compact", "--read-only")),
        ("test", ("panel", "--dry-run")), ("verify", ("--dry-run",)),
    ]


@pytest.mark.parametrize("operation,args", [
    ("context-for-task", ("Open panel", "--compact", "--record-run")),
    ("context-for-task", ("Open panel", "--compact", "--session", "manual:pilot")),
    ("context-for-task", ("Open panel", "--compact", "--path", "--run")),
    ("verify", ("--compact",)),
    ("test", ("panel", "--compact", "--run")),
])
def test_compact_does_not_expand_read_only_argument_authority(operation, args):
    with pytest.raises(BackendError):
        read_only_arguments(operation, args)


def test_compact_failure_retains_complete_backend_diagnostics():
    backend = FakeBackend()
    details = "missing-evidence-" * 900
    backend.overrides["context-for-task"] = {
        "ok": False, "command": "context-for-task",
        "error": {"code": "COMPACT_VIEW_UNAVAILABLE", "details": details},
        "data": {"consultation": {"session": "manual:pilot"}, "completionReady": False},
    }

    async def scenario():
        async with Client(build_server(backend)) as client:
            return await client.call_tool("colosseum_context_for_task",
                                          {"task": "Open panel", "compact": True})
    result = asyncio.run(scenario())
    assert result.is_error
    assert details in result_text(result)
    assert "manual:pilot" in result_text(result)
    assert "completionReady" in result_text(result)
