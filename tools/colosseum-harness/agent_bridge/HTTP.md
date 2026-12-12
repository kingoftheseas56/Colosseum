# Private ChatGPT connection

The semantic bridge supports stdio for local agents and Streamable HTTP for a
private ChatGPT connection. The HTTP listener is always read-only.

## Start the endpoint

From the repository root, using Python 3.11 or newer:

```sh
python tools/colosseum-harness/start_bridge.py --install
python tools/colosseum-harness/start_bridge.py --transport streamable-http --port 8765
```

The first command installs the bridge into its own virtual environment using the
committed, hashed requirements. It needs network access once. The dependency-free
Harness CLI remains usable without installing the MCP bridge.

The second command serves `http://127.0.0.1:8765/mcp`. It stays in the foreground
and exits with the process. The endpoint can be moved to another local port.
Only loopback bind addresses are accepted. Host and Origin checks, a 64 KiB
request-body limit, and stateless JSON responses are enabled.

No key, tunnel identifier, or account setting belongs in tracked configuration.

## Attach a dedicated Secure MCP Tunnel

The operator completes account setup outside the agent conversation:

1. Create a dedicated tunnel in [Platform tunnel settings](https://platform.openai.com/settings/organization/tunnels).
   Associate it with the ChatGPT workspace that will use the bridge.
2. Follow the official [Secure MCP Tunnel setup](https://developers.openai.com/api/docs/guides/secure-mcp-tunnels).
   Configure its HTTP target as `http://127.0.0.1:8765/mcp`. Use the installed
   client's `help quickstart` and `doctor --profile <profile> --explain` commands
   to validate its current configuration. Keep credentials local and untracked.
3. Keep both the bridge and the dedicated tunnel client running. Existing desktop
   automation tunnels are separate connections and should not be reused.
4. Add a custom MCP server in ChatGPT. Choose **Tunnel** under Connection, select
   the dedicated tunnel, and choose **No authentication** for this bridge. It
   does not implement server OAuth; the private tunnel supplies the connection
   boundary. Review the discovered tools before using the connection.

This package does not create a tunnel, load a credential file, configure account
permissions, open a public endpoint, or install a background service. Those are
operator actions. A local protocol test is not evidence of a live ChatGPT tunnel.

If Host validation rejects a request, check the tunnel's local HTTP target and
forwarded Host header. Do not disable the Host/Origin protection or bind publicly.
The supported target sends the local authority, including its port.

## Tool policy

| Tool | HTTP behavior |
| --- | --- |
| `colosseum_doctor` | Capability and setup report |
| `colosseum_status` | Repository/build/Harness summary |
| `colosseum_inspect` | Bounded domain or file context |
| `colosseum_context_for_task` | Read-only routing; cannot record a local edit session |
| `colosseum_journeys` | Enumerate registered journeys |
| `colosseum_test` | Always dry-run, including `dry_run: false` |
| `colosseum_journey` | Always dry-run, including `dry_run: false` |
| `colosseum_verify` | Always dry-run, including `dry_run: false` |
| `colosseum_completion` | Read a saved run verdict and optional proof report |

All HTTP tool results carry `_bridge.readOnly: true` and
`_bridge.executionAllowed: false`. A task-context query also reports that it did
not authorize edits. Planning a check is not a passed check.

Use `repo.root` and `repo.head` from status or doctor to confirm which checkout the endpoint
serves. `_bridge.transport` identifies the HTTP connection. A blocked dry-run can return
`ok: false` with a structured plan and recovery details. For a connector timeout, argument error,
or checkout mismatch, use the [local CLI](../CLIENTS.md#check-the-active-connection) in the
intended checkout.

The server and subprocess backend independently apply the operation allowlist.
Caller values that could become CLI flags are rejected. Structured/nested values
must pass the SDK's typed schema before reaching the backend. Commands are fixed
argv arrays, never shell strings. HTTP cannot submit an arbitrary command,
change a repository root, choose a map, supply an edit session, or run a test.

The local stdio connection retains explicit `dry_run: false` execution. Its
`colosseum_context_for_task` accepts an optional `session` so a client's hook and
the consultation receipt can share the same identity. Client approval remains
separate from these server-side policies.

## Acceptance

After connecting ChatGPT, ask it to list tools and call `colosseum_doctor`.
Then ask for a scoped task context and a verification plan. Confirm the read-only
marker in all results. A request with `dry_run: false` must return a dry-run
plan, and a session-bearing context request must fail.

The committed tests exercise real stdio and local HTTP MCP transports, including
all nine tools, forced dry-run requests, malformed nested arguments, CLI option
injection, and Host/Origin rejection. Run them with:

```sh
python -m pytest tools/colosseum-harness/agent_bridge/tests
```

Run the command using the bridge environment with development dependencies
installed. Tests do not establish a ChatGPT account connection or desktop runtime
correctness.

## References checked

- [MCP Python SDK: deployment and Host allowlists](https://py.sdk.modelcontextprotocol.io/run/deploy/)
- [MCP Python SDK: server transport API](https://py.sdk.modelcontextprotocol.io/api/mcp/server/mcpserver/server/)
- [MCP Python SDK: tool annotations and typed input](https://py.sdk.modelcontextprotocol.io/servers/tools/)
- [OpenAI Secure MCP Tunnel](https://developers.openai.com/api/docs/guides/secure-mcp-tunnels)
- [ChatGPT custom MCP connections](https://help.openai.com/en/articles/12584461-connecting-custom-mcp-servers-in-chatgpt)

The implementation targets the committed `mcp==2.2.0` lock, rather than assuming
an unpinned SDK's transport configuration.
