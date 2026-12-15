"""Exercise API and UI control over a single private MCP session."""
import json
import os
from pathlib import Path
import sys
import tempfile
import time

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "native/tools/lanista-mcp"))
import server


def call(name, **args):
    result = server.handle("tools/call", {"name": name, "arguments": args}, 1)
    reply = json.loads(result["content"][0]["text"])
    if result.get("isError"):
        raise AssertionError(reply)
    return reply


def run():
    with tempfile.TemporaryDirectory(prefix="colosseum-mcp-check-") as path:
        server.SESSIONS_DIR = path
        server.ACTIVE_POINTER = os.path.join(path, "_mcp-active.json")
        session = call("session_start", drive=True)
        try:
            assert session["api"]
            deadline = time.monotonic() + 60
            while True:
                try:
                    actions = call("app")["commands"]
                    state = call("app", action="shell.state")["result"]
                    break
                except AssertionError as error:
                    if "APP_NOT_READY" not in str(error) or time.monotonic() > deadline:
                        raise
                    time.sleep(.3)
            assert "progress.entry" in actions and state["homeVisible"], state
            assert call("app", describe="shell.state")["commands"][0]["name"] == "shell.state"
            controls = call("snapshot", query="account")
            assert "total" in controls
            assert call("get", target="bootSplash", props=["visible"])["props"]["visible"] is False
            print("PASS same-session API, discovery and UI checks", len(actions))
        finally:
            call("session_stop")


if __name__ == "__main__":
    run()
