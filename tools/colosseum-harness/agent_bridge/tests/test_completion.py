"""Completion transport contracts require the installed MCP SDK."""
from __future__ import annotations

import asyncio
import json
import sys
import unittest


class ProofBridgeTests(unittest.TestCase):
    def setUp(self):
        self.run_id = "run_" + "a" * 32

    def verdict(self, args):
        data = {"runId": self.run_id, "completionReady": False,
                "completionBlockers": [{"code": "RUN_VERIFICATION_INCOMPLETE"}],
                "completionLevel": None}
        if "--proof" in args:
            data["proofReport"] = {"runId": self.run_id, "checks": [], "summary": "Not proven."}
        return {"ok": False, "command": "completion", "data": data}

    def test_backend_preserves_blocked_verdict_and_rejects_options(self):
        from colosseum_agent_bridge.backend import BackendError, JsonCliBackend, read_only_arguments
        args = ("--run-id", self.run_id, "--proof")
        self.assertEqual(read_only_arguments("completion", args), args)
        for bad in (("--run-id", "--proof"), (*args, "--root", "x"), ("--run-id", "bad")):
            with self.assertRaises(BackendError):
                read_only_arguments("completion", bad)
        payload = self.verdict(args)
        source = "import json; print(" + repr(json.dumps(payload)) + "); raise SystemExit(2)"
        backend = JsonCliBackend((sys.executable, "-B", "-c", source), read_only=True)
        self.assertEqual(asyncio.run(backend.call("completion", args)), payload)
        with self.assertRaises(BackendError):
            asyncio.run(backend.call("completion", args[:2]))

    def test_mcp_proof_is_opt_in_and_false_gate_is_returned(self):
        from mcp import Client
        from colosseum_agent_bridge.server import build_server
        outer = self
        class Backend:
            def __init__(self):
                self.calls = []
            async def call(self, operation, arguments=()):
                self.calls.append((operation, tuple(arguments)))
                return outer.verdict(arguments)
        backend = Backend()
        async def exercise():
            async with Client(build_server(backend, read_only=True)) as client:
                tools = {t.name: t for t in (await client.list_tools()).tools}
                schema = tools["colosseum_completion"].input_schema
                self.assertEqual(schema["required"], ["run_id"])
                self.assertIs(schema["properties"]["proof"]["default"], False)
                default = await client.call_tool("colosseum_completion", {"run_id": self.run_id})
                proof = await client.call_tool("colosseum_completion",
                                               {"run_id": self.run_id, "proof": True})
                invalid = await client.call_tool("colosseum_completion", {"run_id": "--proof"})
                self.assertFalse(default.is_error)
                self.assertFalse(proof.is_error)
                self.assertTrue(invalid.is_error)
                self.assertFalse(default.structured_content["ok"])
                self.assertNotIn("proofReport", default.structured_content["data"])
                self.assertIn("proofReport", proof.structured_content["data"])
        asyncio.run(exercise())
        self.assertEqual(backend.calls, [
            ("completion", ("--run-id", self.run_id)),
            ("completion", ("--run-id", self.run_id, "--proof")),
        ])
