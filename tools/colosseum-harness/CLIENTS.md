# Harness clients

The standard-library CLI works immediately with Python 3.11+. MCP is optional: it needs the
pinned bridge dependencies, installed once into this checkout with:

```sh
python tools/colosseum-harness/start_bridge.py --install
python tools/colosseum-harness/start_bridge.py --check
```

This creates `agent_bridge/.venv`, never a global Python installation. No `uv` is required.
The default launcher does not install packages. Package installation is an explicit networked
setup step. Use `python3` instead of `python` if that is your interpreter's name; update the
`command` values in your client's project configuration to match. A portable Python program
cannot supply a missing operating-system command alias.

## Discovery and actual client formats

| Client | Shared project files | Load and trust boundary |
| --- | --- | --- |
| Claude Code | `.mcp.json`, `.claude/settings.json`, `CLAUDE.md` | Project MCP discovery and hook loading; follow workspace/server approval prompts. |
| Codex local | `.codex/config.toml`, `.codex/hooks.json`, `AGENTS.md` | Project config must be trusted; inspect and trust exact hook definitions in `/hooks`. |
| Cursor Agent | `.cursor/mcp.json`, `.cursor/hooks.json`, `.cursor/rules/harness.mdc` | Workspace MCP/hook discovery; tool approval remains the client's normal policy. |
| Gemini CLI | `.gemini/settings.json`, `GEMINI.md` | Project settings and fingerprinted project hooks; review trust prompts. |
| ChatGPT | Optional loopback Streamable HTTP through Secure MCP Tunnel | A connector is user-created; repository files cannot auto-install a ChatGPT connector. |

The root MCP configuration preserves Lanista. Only the Harness is added in the new client
configs. MCP setup does not enable broad tool approval, bypass permissions, store credentials,
change user/global config, or start Colosseum.

The JSON clients use `mcpServers`; Codex uses `[mcp_servers.colosseum-harness]` in TOML.
Cursor expands `${workspaceFolder}` in the server path. The other registrations resolve the
launcher from the client project directory or an ancestor of the client's working directory.
Hooks do the same, so starting in a nested source folder does not depend on a hardcoded checkout path.
The Python launcher resolves root and map paths explicitly and runs with that root as its cwd.

For Codex, `codex mcp get colosseum-harness` confirms effective registration;
it does not prove a tool call. A fresh read-only `codex exec` may discover all nine
tools but reject invocation with `MCP tool call requires approval, but approval policy is never`.
Project trust and the 30-second startup timeout do not grant tool approval. Ask the
owner to approve the specific `colosseum_context_for_task` tool if necessary, or use
the local CLI. The context tool can record consultations when a session is supplied;
do not broadly auto-approve the server or mark the tool unconditionally read-only.
The repository does not change the user's Codex approval configuration.

## Check the active connection

Call `colosseum_status` or `colosseum_doctor` first. Match `repo.root`, `repo.head` and
the reported working-tree state to the checkout you intend to inspect. `_bridge.transport`
identifies local stdio or read-only Streamable HTTP. A healthy bridge can still be serving a
different checkout or an older revision.

When MCP times out, gives an argument error, or serves a different checkout, run the local
CLI from the intended checkout. The CLI needs Python 3.11+ and works independently of MCP.

```sh
python harness.py status --json
python harness.py doctor
python harness.py verify --path qml/PlayerPage.qml --dry-run
```

Use [focused preparation](README.md#plan-and-prepare-on-a-fresh-checkout) when a local plan
finds missing executables. Verify the checkout and build on the host that will run the checks.

## Cloud-to-native handoff

1. **Delegate from the IDE.** For a suitable real task, select the Cloud environment beneath the current Codex IDE composer and send the next prompt with the outcome, scope and acceptance criteria. Native delegation carries the existing conversation, plan and local source changes. Check what is in scope for transfer, particularly in a shared dirty checkout. Record the base revision. [OpenAI delegation guide](https://learn.chatgpt.com/docs/prompting#cloud-delegation-ide--cloud)
2. **Do compatible work in Cloud.** Implement, investigate or review there and run the relevant checks its environment supports. Report the findings or diff, commands, results and any checks requiring a native host.
3. **Review locally.** Inspect the Cloud diff, account for changes since the base, and apply the intended edits to the authorized checkout. Use Colosseum Commander where available to identify the target and run required native checks. Contributors can run the same checks directly on that host.
4. **Verify the candidate.** Use the [Harness procedure](README.md#task-edit-verify-prove) in the checkout that owns the check. Record which candidate and host produced each result. A Windows build, graphical playback or Android device check belongs on a host with the required toolchain, runtime or device.

## Opt-in compact task context

This pilot is experimental; the detailed response remains the default. For bounded
source anchors and explanations of the existing check choices, request the compact view:

```sh
python harness.py context-for-task "Explain the affected route and its check" --compact --json
```

For MCP, call `colosseum_context_for_task` with `compact: true`. Paths, domain and
an optional local session retain their existing meaning. This mode uses the resolved
context's routes and verification choices; it does not add test choices or run checks.
Use the same launcher and project MCP registration.

Source declarations and quoted assertions are candidates, not executed proof. Check
registration, missing source, unresolved routes, lexical ambiguities, and freshness
warnings remain explicit. If mapped declarations have no strong task-name match or
an explicitly requested identifier is missing, compact lookup searches live QML,
C++ and JavaScript beyond the map. It excludes build/vendor/third-party trees and
limits the fallback to 192 files, 16 MiB and 256 directories (512 KiB per file).
Fallback definitions are labeled `outside-map`; the scope and any exhausted budget
are reported. This is a lexical search, not an exhaustive call graph. Candidate
checks are ranked before the presentation limit using task terms, current source
anchors and bounded source inspection (64 files, 2 MiB); literal fixture references
may help ranking but do not establish execution or registration. The underlying
verification plan is unchanged. Use native search when the returned scope or ranking
misses a relevant implementation or test.

Repeat without `--compact`, or with `compact: false`, for the full routing and
freshness inventories. Prefer a sessionless query when retrieving extra detail so
consultation is not recorded again. A compact formatting failure returns the original
diagnostics and any completed consultation in an error envelope.

HTTP remains read-only in both views: sessions are rejected, context cannot authorize
edits, and test/journey/verify operations remain forced to dry-run. Compact presentation
does not change receipt scope or completion readiness.

## Opt-in completion proof

Read an existing scoped run without executing checks or changing its receipt:

```sh
python harness.py completion --run-id <run_id> --proof --json
```

Omit `--json` for text; omit `--proof` for the existing completion response.
For MCP, call `colosseum_completion` with `run_id` and optional `proof: true`.
A blocked run returns its structured completion verdict, including its blockers
and optional proof report; invalid or unavailable receipts remain errors. The
CLI preserves exit 2 for a blocked completion. This ninth tool is read-only in
both transports and does not authorize edits or execute checks.

The proof report distinguishes validated frozen checks from the broader claims
they do not establish. Completion readiness remains the gate's own verdict.

## Consultation gate

A startup hook explains the first command and supplies a session such as `codex:<session-id>`.
Before edits, `agent-hook.py` calls local `edit-check` with that identity and any file paths it
can extract. Claude/Codex use `PreToolUse`, Cursor `preToolUse`, Gemini `BeforeTool`.
Each response uses the client's documented decision schema. An allow does not skip the
client's ordinary approval system.

Known read/search tools remain available for discovery. Edit, patch, notebook, shell, and
unknown tools require consultation. Shell handling is deliberately conservative: before a
consultation, it permits a single direct Harness query, with no shell operators, substitutions,
redirections, or global path overrides. It does not attempt to prove arbitrary shell code safe.
The denied call includes an exact recovery command, including the current session and known files.

Errors, malformed payloads, missing session identity, invalid gate output, and gate timeouts
warn and fail open. The application is unaffected. Healthy routing plus a missing/out-of-scope
consultation denies the supported tool call. Session-start advice is not itself consultation.

### Enforcement limits

This is a cooperative client guardrail, not filesystem access control. A user can disable a
project hook, an old client can ignore it, and external programs can write files. Codex explicitly
documents that continued input to an already-open `write_stdin` session is not re-hooked and some
hosted/specialized paths bypass local hooks. Cursor Tab edits have no pre-edit hook; this
configuration targets Agent operations. Unknown or legacy clients must follow `AGENTS.md`
and use the CLI. ChatGPT's read-only connector cannot unlock a local editor session.

## Verification boundary

`tests/test_clients.py` exercises the adapters, denial, read access, shell escape rejection,
patch paths, fail-open behavior, config parsing, and launcher environment without making network
calls. These are process/format contracts, not a claim that every client was launched or that
a remote connector was installed. Check native clients after their workspace trust is granted.

## Primary references

Formats checked 2026-12-03. Client versions can change the available hook surface.

- Claude hooks: https://code.claude.com/docs/en/hooks
- Claude MCP: https://code.claude.com/docs/en/mcp
- Codex configuration: https://developers.openai.com/codex/config-reference/
- Codex hooks and documented coverage limits: https://developers.openai.com/codex/hooks/
- Cursor project hooks: https://cursor.com/docs/agent/hooks
- Cursor MCP interpolation: https://cursor.com/docs/context/mcp
- Gemini hooks: https://geminicli.com/docs/hooks/reference/
- Gemini MCP: https://geminicli.com/docs/tools/mcp-server/

At verification time the Cursor URLs redirected to the vendor's `docs.grok.com` Agents Window
documentation, which still specifies the `.cursor/` files. The OpenAI URLs redirected to
`learn.chatgpt.com`. The links above preserve the client-specific entry points.

For the dedicated read-only ChatGPT connection, follow [agent_bridge/HTTP.md](agent_bridge/HTTP.md).
