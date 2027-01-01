# Colosseum Harness

The Harness is the agent entry point for developing Colosseum. It identifies source owners,
selects existing checks, records what actually ran, and checks whether evidence still belongs
to the delivered source. Colosseum itself has no runtime dependency on it.

## Optional portable checks

With a local worker configuration, `test` and `verify` can run reviewed, read-only
Python scripts on a Windows SSH worker. Without that configuration they run locally.
Set `COLOSSEUM_LOCAL_ONLY=1` to disable routing. Inspect `routing` in JSON results
for the destination, worker load, queue wait and hashes. The worker uses an isolated
temporary snapshot and its own Python. Only use version-independent checks.

Keep `~/.config/colosseum/worker.json` outside the repository. Set `root` to the
absolute trusted checkout, `alias` to a pinned SSH host, `identity` to the lowercase
pair [computer name, user name], and `scripts` to a map of relative test paths.
Each entry needs the reviewed script's `sha256` and an `inputs` array of relative
source paths. Only list non-sensitive sources. Never include credentials, builds,
or scripts that discover additional files, require desktop state or have side effects.
Changed scripts stay local pending review. A worker decline falls back locally.
A test failure or lost result after launch is reported without replay.

## First minute

From the repository root, with Python 3.11 or newer:

```sh
python harness.py doctor
python harness.py context-for-task "Fix comic reader resume" --session "manual:reader-task"
```

Use the session identity supplied by your client hook. With no hook, choose a unique
`manual:<task-id>`. Add repeated `--path <repo-relative-file>` options when you know the files.
Read the returned entry points, owners, constraints and checks before editing.

`doctor` reports map freshness, the source checkout, the selected CMake tree, and local
prerequisites. The configured count is the number of registered test names. The runnable
count also requires CTest and an available test executable. Native build freshness,
runtime behavior, and client configuration loading still require separate evidence.

### Already proven

The answer also lists results already proven for that area, from
[proven-results.json](proven-results.json). Do not report one as unverified. Say what it was
proven on and which build is still untested. An entry never counts as a passing check or as
release proof.

Add an entry when a result took real effort to prove and a later agent could lose it. Give the
date, the environment, the evidence and what it does not prove. Change or remove one only when
new evidence contradicts it.

The CLI has no external Python dependencies. MCP installation and client project configuration
are in [CLIENTS.md](CLIENTS.md). ChatGPT's read-only connection is documented in
[agent_bridge/HTTP.md](agent_bridge/HTTP.md).

## Windows runtime proof for a change

Start your task with the Harness consultation above. For a committed Windows application
change, preview the diff-scoped plan, then run it from a clean checkout:

```sh
python harness.py verify-runtime --base origin/master --dry-run
python harness.py verify-runtime --base origin/master --build-dir native/build-msvc --run --json
```

Use the review base commit if the remote branch has moved. To configure a new local tree,
use the [Windows build guide](../../docs/build/windows.md). The runtime command builds the
selected Developer Edition and its Lanista CLI, checks the QML manifest, runs each selected
journey on its own isolated pipe and profile, and discovers the running app's API. A scenario
can add a `shellState` object to assert values returned by the live shell API. The
result records the commit, executable hashes, scenario hashes, and check logs. The default
run is offscreen. Use `--desktop` on Windows for a journey that needs a visible window.

Each changed application file needs an exact repo-relative `covers` entry in a
`tests/lanista_scenarios/*.json` scenario whose assertions exercise the changed behavior.
Extend a relevant scenario or add a focused one for a new path. A ping or successful return
code alone cannot cover a path. JSON plan output lists any uncovered files.

GitHub's **Windows runtime proof** check applies the same plan to the proposed merge commit
and runs its journeys on a fresh hosted Windows build. Source-only changes and changes limited
to Android platform directories skip the Windows build. The check establishes the listed
scenarios and supplements the task receipt below, including any needed desktop, device, or
provider checks.

## Task, edit, verify, prove

For a known file, create a scoped run at consultation time:

```sh
python harness.py context-for-task "Fix the reader" --session "manual:reader-task" --path qml/MangaReader.qml --record-run
```

For a source-only task whose acceptance does not require application behavior, explicitly add
`--evidence-level static`. The default evidence level is `runtime`.

Edit the consulted files. The initial receipt records the starting source; actual verification
freezes the edited source immediately before executing its checks.

```sh
python harness.py verify --run-id RUN_ID --dry-run
python harness.py verify --run-id RUN_ID --run
python harness.py completion --run-id RUN_ID --json
```

An ordinary `verify --path FILE` previews or runs selected checks, but does not establish task
completion without a run receipt. An empty, unresolved, unavailable, skipped or dry-run check
is never executed proof. Runtime work also needs the bound Lanista session, matching build,
journey and capture evidence described in [VERIFICATION-EVIDENCE.md](docs/VERIFICATION-EVIDENCE.md).

`completion` reevaluates the saved evidence without running checks or modifying the receipt.
Changed source, map, check definition, CTest registry, logs or capture bindings can invalidate
previously successful proof. Static completion is not an application build/runtime claim.

## Plan and prepare on a fresh checkout

```sh
python harness.py verify --path qml/PlayerPage.qml --dry-run
python harness.py prepare --path qml/PlayerPage.qml --dry-run
python harness.py prepare --path qml/PlayerPage.qml --run
python harness.py verify --path qml/PlayerPage.qml --run
```

Repeat `--path` to prepare the native targets selected for the whole verification scope.
A partially runnable verification plan returns exit code 2 and lists available checks and
grouped blockers. Add `--json` for every selector, command, reason and status. Run an
individual available check with `test SELECTOR --run`.

On Windows, preparing a cold checkout previews configuration with `BUILD_TESTING=ON`
in an empty or new build directory inside the checkout. With `--run`, the Windows dev
launcher configures the tree, then Harness resolves the focused CMake targets and builds
them. Configuration and build output go to their own logs. For an existing configuration
with CTest disabled, enable `BUILD_TESTING` using the [platform build instructions](../../docs/README.md).

You can prepare an exact CTest selector with `--test SELECTOR` or a known target with
`--target TARGET`. Repeat the chosen option to prepare several targets. Dry-run prints
the command and tells you which targets still depend on configuration. Use the subsequent
`verify` or `test` run to establish test evidence. For a Windows desktop app build,
`python harness.py build --run` uses `dev.bat --build-only`.

## Edit consultation guard

Supported client pre-tool hooks ask `edit-check` before mutation. A healthy fresh Harness
denies an unconsulted session and prints the exact recovery command. Consultation is bound to:

- the client-prefixed session identity;
- repository identity and map digest;
- the requested file scope (or mapped source roots when no paths were supplied);
- a twelve-hour expiry.

Expanding scope requires another consultation. A legitimate source edit does not cancel an
existing scoped consultation. Read-only context cannot create or renew consultation receipts.

If the Harness or map is unavailable, the hook warns and allows progress, as the approved
fail-open policy requires. This is a cooperative agent guardrail, not an operating-system
write sandbox. Client trust, tool interception coverage and documented shell/continuation
limits still matter. Native client approvals remain in force.

Local state lives under ignored `artifacts/harness-consultations/` and
`artifacts/harness-runs/`. Credentials and personal agent instructions do not belong there.

## Saved captures

Developer Tools saves a bug capture as `labeled.png`, `screenshot.png`, `diary.txt`, a small
`capture.json` and the complete `evidence.json`. Look at `labeled.png`, then ask for the rest:

```sh
python harness.py capture latest
python harness.py capture 379623f8 --at 640,410
python harness.py capture 379623f8 --find Card --source qml/Home.qml
```

The ID can be partial, and a path to any file in the capture works too. `--at` takes pixels in
the screenshot. Answers come from the saved evidence, not the running app, and captures made
before the split work the same way. Parts under a solid page are saved last and
marked hidden; older captures cannot tell. Do not read `evidence.json`, or an older `capture.json`, whole.

## Tool surface

The MCP bridge preserves the original operations and adds capability discovery:

| Tool | Purpose |
| --- | --- |
| `colosseum_doctor` | Current static, test, client and runtime prerequisites |
| `colosseum_status` | Source identity and map status |
| `colosseum_inspect` | Resolve a domain or path |
| `colosseum_context_for_task` | Scoped source owners and checks; local session consultation |
| `colosseum_test` | Resolve or explicitly execute a selected check locally |
| `colosseum_journeys` | Enumerate available Lanista scenarios |
| `colosseum_journey` | Plan or explicitly execute a journey locally |
| `colosseum_verify` | Select checks for explicit paths or local changes |

Stdio supports explicitly requested local execution. Streamable HTTP binds only to loopback,
forces read-only context and dry-run tests/journeys/verification, and rejects remote session
consultation. Only the dedicated OpenAI Secure MCP Tunnel should expose that local HTTP
endpoint to ChatGPT. No API key is accepted by the Harness tools.

## Portability and honest capability boundaries

Routing freshness follows watched source content, not a branch named `master`.
Feature branches, forks, renamed default branches and detached CI checkouts use the same
semantic freshness rule. A semantic match does not prove the map's editorial assertions.

Set `--build-dir DIR` or `COLOSSEUM_BUILD_DIR` to choose a configured tree explicitly.
Harness checks that the CMake cache names both this checkout's `native` source directory
and the build directory it was generated in. Set `COLOSSEUM_BUILD_CONFIG` for a
multi-configuration build and `CTEST_COMMAND` to override CTest discovery.
A successful check identifies the configured tree, test command, and recorded inputs.
Native source freshness remains unverified without build provenance.

Source archives can be inspected without inventing a Git repository. An optional
`.colosseum-harness-source.json` records archive provenance. Archive dirty state is unknown
unless separately compared; pass explicit paths for verification. No Git operation is used
to manufacture a branch or commit for an archive.

The portable layer is Python routing, consultation, verification and evidence. Lanista and
desktop capture capabilities remain separately qualified per platform. The Electron shell is
still optional and is not the agent entry point.

## Freshness CI

`python tools/colosseum-harness/check_freshness.py` checks map structure, source freshness
and private-context leakage without rewriting the map. The proposed GitHub workflow runs it
as **Harness map freshness** and exercises agent contracts on Windows, Linux and macOS.
Repository maintainers must make the freshness job a required check in their branch rules.
A checked-in workflow does not itself change GitHub branch protection.

Integrate the refreshed map before enabling the edit gate for normal development. The
generator and mechanical-map update belong to the map authority; this layer consumes that
map and refuses to label stale routing authoritative.

## Implementation layout

`colosseum_cli.py` retains the compatibility facade. Under `harness/`, `context.py` and
`intelligence.py` own routing; `consultations.py` owns the scoped edit receipt;
`verification.py`, `receipts.py` and `evidence.py` own execution and proof.
`doctor.py` reports prerequisites, and `repo.py` supports Git checkouts and source archives.

For a fresh but unmapped explicit file, local consultation records `CONSULTED_WITH_GAPS` and
permits only that requested scope. It returns no invented owner or check. Verification gaps
still block completion; read-only remote queries cannot issue this authorization.

## Runtime checks (Windows)

From the repo root with a built `native/build-msvc/colosseum.exe`:

```powershell
python harness.py check home_boot
python harness.py check home_scroll --build-dir native/build-msvc
python harness.py check recorder_fullscreen --desktop
python harness.py verify --path qml/HomeWidgetCarousel.qml --dry-run
python harness.py verify --path qml/HomeWidgetCarousel.qml --run
```

Use `COLOSSEUM_BUILD_DIR` for the build override and `COLOSSEUM_RUNTIME_PATH`
for semicolon-separated DLL directories. Set Qt plugin/QML import paths if
needed by the build. Before launch the runner validates the CMake tree, checks its qml-build.manifest
against the current QML, and records the bound inputs. Native source provenance needs
separate evidence. It uses a private pipe, fresh tagged profile, and
a Windows kill-on-close job that owns the complete process tree.
Offscreen checks use Qt offscreen/software. Automation focus seams default
to off; only a check that needs them may opt in with literal ENV metadata.
Only desktop-declared checks with `--desktop` may open a real desktop window.

### Write a check

Create `tests/runtime/check_my_feature.py`:

```python
MODE = "offscreen"  # or "desktop"
DOMAINS = ("page-home",)  # existing map section IDs
# Optional, for keyboard navigation tests only:
# ENV = {"COLOSSEUM_AUTOMATION_FOCUS_SEAMS": "1"}

def check(app):
    app.wait_for("homePageFlickable", "visible", True)
```

Use `home_common.home_ready(app)` for fresh-profile Home onboarding. The
wrapper owns launch and teardown. Use `ask`, `ping`, `wait_for`, `click`,
`scroll`, `snapshot`, and `wait_until`. Assert observed changes after input;
never use fixed sleeps as completion signals. Raise
`harness.runtime.RuntimeUnavailable` for missing capabilities, such as
a recorder command absent from ping. A skip is not a pass.

Run `python tools/colosseum-harness/sync_runtime_checks.py` after adding
checks. It regenerates map links from DOMAINS without changing provenance.
Run by stem without `check_`, three times against the intended build, and
run the harness unittest suite. Checks use ordinary verification receipts
and hashed logs, without bypassing build provenance, journey or desktop
evidence requirements.
