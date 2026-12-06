from __future__ import annotations

import asyncio
import json
import os
import socket
import subprocess
import sys
import time
import urllib.error
import urllib.request
from contextlib import contextmanager
from pathlib import Path

import pytest
from mcp import Client

from colosseum_agent_bridge.__main__ import http_options, parse_args
from colosseum_agent_bridge.backend import (
    BackendError, JsonCliBackend, read_only_arguments, timeout_from_env,
)
from colosseum_agent_bridge.server import build_server

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "src"
FAKE_CLI = ROOT / "tests" / "fake_cli.py"


class RecordingBackend:
    def __init__(self):
        self.calls = []

    async def call(self, operation, arguments=()):
        self.calls.append((operation, tuple(arguments)))
        return {"ok": True, "command": operation, "data": {"arguments": list(arguments)}}


@pytest.mark.parametrize("operation,args,expected", [
    ("status", (), ()),
    ("doctor", (), ()),
    ("journeys", (), ()),
    ("completion", ("--run-id", "run_" + "a" * 32), ("--run-id", "run_" + "a" * 32)),
    ("completion", ("--run-id", "run_" + "a" * 32, "--proof"),
     ("--run-id", "run_" + "a" * 32, "--proof")),
    ("inspect", ("qml/Main.qml",), ("qml/Main.qml",)),
    ("context-for-task", ("Fix playback", "--path", "qml/Main.qml"),
     ("Fix playback", "--path", "qml/Main.qml", "--read-only")),
    ("test", ("reader2", "--run"), ("reader2", "--dry-run")),
    ("journey", ("smoke-home", "--run"), ("smoke-home", "--dry-run")),
    ("verify", ("--path", "qml/Main.qml", "--run"),
     ("--path", "qml/Main.qml", "--dry-run")),
])
def test_backend_read_only_allowlist(operation, args, expected):
    assert read_only_arguments(operation, args) == expected


@pytest.mark.parametrize("operation,args", [
    ("run-start", ("task",)),
    ("status", ("--run",)),
    ("completion", ("--run-id", "--proof")),
    ("completion", ("--run-id", "run_" + "a" * 32, "--root", "other")),
    ("completion", ("--run-id", "run_" + "a" * 32, "--run")),
    ("completion", ("--run-id", "../outside")),
    ("inspect", ("--run",)),
    ("test", ("--help",)),
    ("test", ("safe", "--run=1")),
    ("context-for-task", ("safe", "--session", "forged")),
    ("context-for-task", ("safe", "--path", "--run")),
    ("verify", ("--path", "--run")),
    ("verify", ("--root", "other")),
    ("verify", (["--run"],)),
])
def test_backend_read_only_rejects_injection(operation, args):
    with pytest.raises(BackendError):
        read_only_arguments(operation, args)


def test_read_only_mcp_enforces_policy_with_nested_values_and_local_session():
    backend = RecordingBackend()

    async def scenario():
        async with Client(build_server(backend, read_only=True)) as client:
            listed = await client.list_tools()
            assert len(listed.tools) == 9
            assert all(tool.annotations.read_only_hint for tool in listed.tools)
            for tool, payload in (
                ("colosseum_test", {"selector": "reader2", "dry_run": False}),
                ("colosseum_journey", {"name": "smoke-home", "dry_run": False}),
                ("colosseum_verify", {"paths": ["qml/Main.qml"], "dry_run": False}),
                ("colosseum_context_for_task", {"task": "Fix playback"}),
            ):
                result = await client.call_tool(tool, payload)
                assert not result.is_error
                assert result.structured_content["_bridge"]["executionAllowed"] is False
            before = len(backend.calls)
            for tool, payload in (
                ("colosseum_context_for_task", {"task": "Fix playback", "session": "forged"}),
                ("colosseum_inspect", {"target": "--help"}),
                ("colosseum_verify", {"paths": [{"path": "qml/Main.qml", "run": True}]}),
                ("colosseum_verify", {"paths": ["--run"]}),
                ("colosseum_test", {"selector": {"command": "execute"}}),
            ):
                result = await client.call_tool(tool, payload)
                assert result.is_error
            assert len(backend.calls) == before
    asyncio.run(scenario())
    assert backend.calls == [
        ("test", ("reader2", "--dry-run")),
        ("journey", ("smoke-home", "--dry-run")),
        ("verify", ("--path", "qml/Main.qml", "--dry-run")),
        ("context-for-task", ("Fix playback", "--read-only")),
    ]


def test_stdio_context_can_record_session():
    backend = RecordingBackend()

    async def scenario():
        async with Client(build_server(backend)) as client:
            result = await client.call_tool("colosseum_context_for_task",
                                             {"task": "Fix playback", "session": "claude:123"})
            for invalid in ("x" * 257, "claude:\nforged", "claude:\x7f", "--run", ""):
                failure = await client.call_tool("colosseum_context_for_task",
                                                {"task": "Fix playback", "session": invalid})
                assert failure.is_error
            return result
    result = asyncio.run(scenario())
    assert not result.is_error
    assert backend.calls == [("context-for-task", ("Fix playback", "--session", "claude:123"))]


def test_cli_backend_repeats_policy_before_starting_subprocess():
    backend = JsonCliBackend((sys.executable, str(FAKE_CLI)), read_only=True)
    result = asyncio.run(backend.call("verify", ("--run",)))
    assert result["data"]["arguments"] == ["--dry-run", "--json"]
    with pytest.raises(BackendError):
        asyncio.run(backend.call("run-start", ()))


@pytest.mark.parametrize("value", ["nan", "inf", "-inf", "0"])
def test_timeout_must_be_finite_and_positive(value):
    with pytest.raises(BackendError):
        timeout_from_env({"COLOSSEUM_HARNESS_TIMEOUT_SECONDS": value})


def test_http_configuration_cannot_bind_publicly():
    with pytest.raises(SystemExit):
        parse_args(["--transport", "streamable-http", "--host", "0.0.0.0"])
    with pytest.raises(ValueError):
        http_options("0.0.0.0", 8765)
    options = http_options("127.0.0.1", 8765)
    assert options["stateless_http"] is True
    assert options["json_response"] is True
    assert options["max_request_body_size"] == 65536
    assert options["transport_security"].enable_dns_rebinding_protection is True


@contextmanager
def live_http_server(tmp_path):
    with socket.socket() as free_socket:
        free_socket.bind(("127.0.0.1", 0))
        port = free_socket.getsockname()[1]
    env = os.environ.copy()
    env.update(PYTHONPATH=str(SRC), PYTHONDONTWRITEBYTECODE="1",
               COLOSSEUM_HARNESS_COMMAND_JSON=json.dumps([sys.executable, str(FAKE_CLI)]),
               COLOSSEUM_HARNESS_TIMEOUT_SECONDS="10")
    log_path = tmp_path / "http-server.log"
    with log_path.open("w", encoding="utf-8") as log:
        process = subprocess.Popen(
            [sys.executable, "-B", "-m", "colosseum_agent_bridge",
             "--transport", "streamable-http", "--port", str(port)],
            cwd=ROOT, env=env, stdout=log, stderr=subprocess.STDOUT,
        )
        try:
            deadline = time.monotonic() + 20
            while time.monotonic() < deadline:
                if process.poll() is not None:
                    raise AssertionError(log_path.read_text(encoding="utf-8"))
                try:
                    with socket.create_connection(("127.0.0.1", port), timeout=0.2):
                        break
                except OSError:
                    time.sleep(0.05)
            else:
                raise AssertionError("HTTP bridge did not start within 20 seconds")
            yield f"http://127.0.0.1:{port}/mcp"
        finally:
            process.terminate()
            try:
                process.wait(timeout=10)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait(timeout=5)


def test_real_http_roundtrip_never_runs_remote_execution(tmp_path):
    with live_http_server(tmp_path) as url:
        async def scenario():
            async with Client(url) as client:
                listed = await client.list_tools()
                assert len(listed.tools) == 9
                cases = [
                    ("colosseum_status", {}, "status", ["--json"]),
                    ("colosseum_doctor", {}, "doctor", ["--json"]),
                    ("colosseum_inspect", {"target": "shell"}, "inspect", ["shell", "--json"]),
                    ("colosseum_journeys", {}, "journeys", ["--json"]),
                    ("colosseum_context_for_task", {"task": "Fix playback"},
                     "context-for-task", ["Fix playback", "--read-only", "--json"]),
                    ("colosseum_test", {"selector": "reader2", "dry_run": False},
                     "test", ["reader2", "--dry-run", "--json"]),
                    ("colosseum_journey", {"name": "smoke-home", "dry_run": False},
                     "journey", ["smoke-home", "--dry-run", "--json"]),
                    ("colosseum_verify", {"dry_run": False},
                     "verify", ["--dry-run", "--json"]),
                ]
                for name, payload, command, expected in cases:
                    result = await client.call_tool(name, payload)
                    assert not result.is_error
                    value = result.structured_content
                    assert value["command"] == command
                    assert value["data"]["arguments"] == expected
                    assert value["_bridge"]["readOnly"] is True
                    assert "--run" not in value["data"]["arguments"]
        asyncio.run(scenario())


def test_real_http_rejects_untrusted_host_and_origin(tmp_path):
    with live_http_server(tmp_path) as url:
        for headers, code in (({"Host": "evil.example"}, 421),
                              ({"Origin": "https://evil.example"}, 403)):
            request = urllib.request.Request(url, data=b"{}", headers={
                "Content-Type": "application/json",
                "Accept": "application/json, text/event-stream",
                **headers,
            })
            with pytest.raises(urllib.error.HTTPError) as failure:
                urllib.request.urlopen(request, timeout=5)
            assert failure.value.code == code
