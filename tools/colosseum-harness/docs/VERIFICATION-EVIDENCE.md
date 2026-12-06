# Verification and completion evidence

The Harness separates a suggested plan, executed checks, static verification, and runtime qualification. A zero exit code alone does not establish completion.

## Change-scoped planning

`verify_plan(root, map_path, paths)` retains a row for every selected check. A missing selector or runner remains a blocked row; it is never dropped just because another check can run. A changed path with no check is also blocked. Shared mapped ownership unions its declared checks.

Core Harness and agent-front-door paths select `harness-unit-suite`; bridge paths select `bridge-unit-suite`, which runs the bridge pytest suite with its source on PYTHONPATH. The bridge uses `COLOSSEUM_BRIDGE_PYTHON`, its local `.venv`, or the current interpreter when MCP and pytest are installed. Missing dependencies remain an execution limitation. Electron changes require their own mapped checks; core tests do not count as Electron proof. An exact executable test script can select itself. Map-declared CTests are resolved against the configured generated registry. Static CMake discovery is a best-effort inventory and cannot expand every loop, helper or platform condition.

A generated CTest selector can resolve even when static parsing missed its spelling. This is configuration-specific evidence of registration, not evidence that a test has run.

## Portable configured builds

| Setting | Meaning |
| --- | --- |
| `COLOSSEUM_BUILD_DIR` | An absolute build path or one relative to the repository |
| `COLOSSEUM_BUILD_CONFIG` | Optional CTest configuration, such as Debug or Release |
| `CTEST_COMMAND` | Explicit CTest executable path or command |
| `COLOSSEUM_BRIDGE_PYTHON` | Explicit interpreter for the bridge's pinned MCP and pytest environment |

Without an override, the Harness considers `native/build-msvc`, `native/build`, and `build`. More than one configured candidate requires an explicit choice. No build is configured or compiled during planning. Python scripts use the running Python; PowerShell prefers `pwsh` when available; JavaScript uses Node. A missing interpreter is reported as unavailable.

CTest execution includes an exact-name regex, `--no-tests=error`, and a fresh `--output-junit` file. A CTest zero exit with a skipped, missing or unrecorded selected test is incomplete. CTest 3.21 or newer supplies JUnit output. Official reference: [CTest command documentation](https://cmake.org/cmake/help/latest/manual/ctest.1.html).

A configured native test binary can be older than edited C++ source. Running it proves that binary ran. It does not prove a current app build; that needs the build-to-source evidence described below.

## Execution records

A real run records status, execution flag, dry-run flag, command, start time, elapsed time, source hashes before execution, and whether those inputs stayed stable. Full stdout/stderr and CTest JUnit output are preserved under `artifacts/harness-checks/` with byte lengths and SHA-256 hashes.

Statuses include `PLANNED`, `BLOCKED`, `PASSED`, `FAILED`, `ERROR`, `INCOMPLETE`, and `INVALIDATED`. Only a real, stable `PASSED` execution contributes to completion. A dry run creates no execution artifacts. A unittest or pytest suite with no reported executed cases or any skipped selected case cannot count as a complete suite pass. Pytest preserves fresh JUnit output as well.

## Consultation and verification are different snapshots

The initial run receipt records the source seen when the agent consulted the Harness. Intended edits can occur afterward.

It also independently resolves each selected check and freezes its runner and arguments, and, for CTest, the absolute configured build directory, configuration and SHA-256 of every generated registry file. A change to the intended registry or a different build requires a fresh consultation. Runtime wrapper options explicitly selected at verification time are reconstructed from the original resolved wrapper. They do not permit arbitrary substitute commands.

Immediately before real verification, `prepare_run_verification(root, receipt, plan)` freezes the edited scope, selected check files, and runtime journey scenario files. It creates a new `verificationSnapshot.snapshotId`, captures source and map hashes, and clears previous results. Each execution must carry the receipt `runId`, this `snapshotId`, and the scoped paths.

Completion rechecks current source, test files, configured registry inputs, map bytes, frozen selection, and preserved logs. The gate additionally compares the actual execution root, command (including its fresh JUnit output path), explicit environment overrides and complete recorded input hashes with the frozen binding. It independently rereads selected-case JUnit or unittest logs, so a persisted PASS status or fabricated summary counts cannot turn a skip into proof. Specific blockers are RUN_CHECK_OUTCOME_UNPROVEN, RUN_CHECK_COMMAND_MISMATCH, RUN_CHECK_ROOT_MISMATCH, RUN_CHECK_INPUT_MISMATCH, RUN_CHECK_BUILD_MISMATCH and RUN_CHECK_PLAN_UNBOUND. Receipts predating policy version 3 lack this identity and must be consulted and verified again. Editing any of them after a successful check invalidates the result. Changing the map after consultation requires a fresh consultation because the old check selection may no longer be appropriate.

The CLI integration calls the helper once per real receipt verification and stores the same snapshot ID on `result.verification`. Run-bound journey execution uses that same snapshot ID. Planning never refreshes or writes a receipt.

## Claim levels

`--evidence-level static` permits completion after all selected checks actually pass against the frozen edited scope and their evidence remains valid. It means **static verification of the selected scope and checks**. It says nothing about app startup, pixels, playback or device behavior.

`--evidence-level runtime` is the default. It requires static check evidence plus a bound Lanista session, build identity, production journey, and bound desktop evidence. Existing legacy PNG-only receipts cannot satisfy the stronger gate.

These checks guard against accidental reuse, stale inputs, skipped execution and missing evidence. Locally writable JSON is not a cryptographic attestation against a deliberately dishonest actor.

## Mission 3 runtime integration contract

A verified source snapshot exposes `snapshotId` and `sourceSha256`. The build producer must establish that the executable came from that exact source, then attach a build record containing at least:

```json
{
  "snapshotId": "snapshot_...",
  "exeSha256": "the actual executable SHA-256"
}
```

The executable hash must equal the bound Lanista runtime's `exeSha256`. This structural gate does not manufacture build provenance; the build producer owns the evidence establishing that association.

A PNG evidence path requires a same-stem JSON sidecar. Action JSON needs the same `binding` object:

```json
{
  "binding": {
    "runId": "run_...",
    "snapshotId": "snapshot_...",
    "sessionId": "the bound Lanista session",
    "pid": 12345,
    "exeSha256": "the bound executable SHA-256"
  },
  "screenshotPath": "absolute path to the PNG",
  "screenshotSha256": "the actual PNG SHA-256",
  "screenshotBytes": 123456
}
```

Action JSON retains its existing `verificationState`, `visualVerdict`, `toolError`, `before`, and `after` capture records. Its binding must match the run, snapshot, session, PID and executable. Pending, uncertain, rejected or failed actions remain blockers. A new verification snapshot requires new matching runtime evidence.

Run-bound journey results must be genuine `execute` results persisted with their `runId`, `snapshotId`, execution flags, stable input hashes, and evidence files.

## Test inventory boundary

The slice-25 audit contains 584 source-declared CTest assignments and 764 unregistered candidate entrypoints. These are inventories across configurations, not a claim that 584 tests can run in one checkout or that the 764 candidates are dead code. The planner never converts that inventory into fabricated runnable coverage.

### Disposable application checks

Mapped runtime checks are ordinary selected checks with kind `runtime`.
Execution inputs include check source, runner, process-tree owner, helpers,
executable and QML build manifest. The runner compares the actual QML tree
with the manifest before launch and after teardown; the session records the
fingerprint and hashes. This is QML binding, not native build provenance.
Hashed stdout/stderr record the private session identity and owned-job teardown;
a pass requires a matching PID/session and successful cleanup.
Exit 77 is SKIPPED; unavailable prerequisites are BLOCKED; neither can
establish a pass. Zero exit without pass and teardown markers is
INCOMPLETE. No runtime check bypasses the existing completion gate,
including build provenance, production journey and desktop evidence.
