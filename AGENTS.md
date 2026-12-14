# Colosseum Agent Instructions

This file guides contributors and coding agents working in Colosseum. The instructions are self-contained and do not require access to private tools, accounts, or project memory.

> **UI work on every platform:** **The first rule is to reuse, repurpose, or extend existing Colosseum QML wherever it fits.** Every agent and contributor must read the [Colosseum UI Manifesto](docs/ui-manifesto.md) in full before working on UI.

## Start with the Harness
For engineering tasks, ask the Colosseum Harness for task context before broad exploration or the first edit. It names the owning source, relevant checks, and known gaps.

```sh
python harness.py context-for-task "describe the change" --path qml/Main.qml --session "<client session ID>"
```

- Repeat `--path` for each known file; omit it when none is known. Without a hooked client, use a unique `manual:<task-id>` session. MCP clients call `colosseum_context_for_task` with the same task, paths and session.
- Read the returned source: routing is a guide, not proof. Sections flagged `changedSinceMap` changed after the map was made; trust the source there.
- Supported agent clients block the first edit until the task has been consulted. A broken or unavailable Harness warns and lets work continue; Colosseum itself never depends on it.
- `python harness.py doctor` diagnoses setup. Client setup and trust: `tools/colosseum-harness/CLIENTS.md`.

## Cloud and native work

Use native Codex IDE-to-Cloud delegation for suitable real implementation, investigation, review and Linux-compatible checks. Review the returned diff and use Colosseum Commander, when available, to run required local checks on the target host. Follow the [cloud-to-native handoff](tools/colosseum-harness/CLIENTS.md#cloud-to-native-handoff).

## Authority
- Follow the current task and repository contribution requirements first.
- Use repository files, current source, and documented decisions as shared evidence. Consult relevant documentation, issues, pull requests, or Git history when earlier decisions materially affect the task; do not require private memory integrations.
- Use live source, tests, build files, and runtime evidence for implementation facts.
- Treat plans, handoffs, recaps, and Git history as optional context; read them only when the task requires them.
- Do not preload documentation, skills, or historical context "just in case."

## Product invariants
- Colosseum is one product with five worlds: Tankoban, Biblio, Theatre, Universes, and Vault.
- Universes is the fourth world. Vault is the fifth world even though it is not part of the normal world picker.
- Tributes are separate stylized franchise experiences, not a sixth world and not a replacement for the structured Universe surface.
- Core local use must not depend on third-party accounts or services. External providers, trackers, and accounts are optional enhancements.
- Colosseum owns canonical state for identity, library, history, progress, and preferences; external services may enrich or synchronize it but do not silently become authority.
- **Vault catalogue and My Source.** Open a matched title or release from Vault in its existing media detail page. Show the complete catalogue for the matched title or edition, including episodes, chapters, or tracks missing from the local collection. Vault adds **My Source** only where an available file matches the exact catalogue entry. Keep other entries visible with their normal source options where available. Keep local files browsable and playable when the match is uncertain or the catalogue is unavailable, and preserve existing file identity and user progress when linking sources.
- Prefer local-first behavior and graceful cached/offline operation where practical.
- Keep providers replaceable and medium-aware rather than allowing one provider to define the product architecture.
- Deploy only actual configurable, independently updatable addon systems, such as Tankoyomi and Tankorent, through Workers. A source enable/disable toggle alone does not make a built-in integration a deployable addon.
- Keep individual built-in sources native, including Nyaa, AudioBookBay, LibGen and GetComics. Downloads, libtorrent, hash verification, file indexing and canonical local state remain native even when an addon runs through Workers.
- Before creating a new store, cache, resolver, history system, identity system, player, database, or extension mechanism, check whether Colosseum already owns that truth and extend the existing owner when practical.
- Do not lower the intended product end state merely because a shortcut is easier to implement.

## Task discipline
- Treat the current conversation as one bounded task.
- Inspect only enough of the repository to understand the surface being changed.
- Use the fewest tool calls that materially improve correctness.
- Do not turn a small task into a repository audit.
- Make the smallest complete change that satisfies the request.
- Do not add cleanup, refactors, migrations, documentation, or tests outside the requested scope unless correctness requires them.
- Continue through reversible in-scope work without asking for permission.
- Stop when the requested outcome is complete.

## Windows development builds
- Use `python harness.py build --run` by default when compiling the Windows desktop app. It calls `dev.bat --build-only`. Use `dev.bat` when you also need to open the app. The launcher uses Ninja, picks up `sccache` from PATH, and prepares Live++ when the SDK is available.
- For committed Windows runtime changes, run `python harness.py verify-runtime --base <review-base> --run` from a clean checkout. It builds Developer Edition and exercises the changed behavior through the matching Lanista session. Add exact `covers` paths to the journey that asserts the behavior. Report the resulting evidence and any outstanding desktop, device, or live-provider checks.
- Keep the app open for QML edits and use Live++ for supported C++ function edits. For a change that needs a restart, close the dev instance and run `dev.bat --rebuild`. Use the platform's documented build for CI, releases, non-Windows targets, and focused test targets.
- Reuse the configured build directory for the checkout. See [Windows development setup](docs/build/windows.md#run-from-the-source-tree) for the SDK and build-directory settings.

## Repository map
- `qml/`: Qt Quick/QML application UI and remaining QML/JavaScript glue.
- `native/`: C++ application entry, services, state, playback, readers, networking, and native integrations.
- `tests/`: native, QML, JavaScript, integration, and regression tests.
- `scripts/`: repository automation and quality utilities.
- `tools/`: development, diagnostics, previews, and Colosseum Harness tooling.
- `server/`: Colosseum server-side services.

## Reality anchors
- Application entry and native wiring: `native/main.cpp`.
- QML application root: `qml/Main.qml`.
- Native build graph: `native/CMakeLists.txt`.
- Test build graph: `tests/CMakeLists.txt`.
- Preserve the current QML application UI direction; do not introduce a parallel web UI unless the task explicitly requires it.
- Prefer C++ for durable backend/business machinery and QML for presentation and interaction, while respecting current ownership where migration has not occurred.
- Reuse house QML for every new or reworked page (Hemanth, 2026-11-17: "always reuse, repurpose and rework established and existing QML"). Use the existing page shell, grid (`CataloguePosterGrid`), tile (`CataloguePosterCard`), filter/dropdown (`DiscoverPicker`) and scroll bar (`HouseScrollBar`) instead of hand-rolled equivalents. When one lacks something, add a small generic opt-in property whose default leaves every other world unchanged; never fork a parallel component.

## UI design
- Reuse established Colosseum QML controls for visible actions. When a stock Qt Quick Control supplies the interaction, give its visible surface Colosseum styling for typography, shape, spacing, and interaction states.
- Match the surrounding world's action hierarchy. Give the primary action the strongest emphasis and use quieter house controls for secondary actions such as switching sources. Keep keyboard focus and touch targets clear.
- Check the rendered control on its actual page, at the supported widths the change affects. For a toggle, check both labels and verify that focus and activation work in both states.

## Read only when relevant
- Native Universes and Dots QML assignments: `docs/UNIVERSE_PAGE_LAW.md`.
- Windows build/setup: `docs/build/windows.md`.
- Repository terminology: `docs/terminology.md`.
- Verification references: `docs/README.md`.
- Security-sensitive work: `SECURITY.md`.
- Harness-backed runtime work: `tools/colosseum-harness/README.md`.

## Working-tree safety
- Preserve unrelated modified, staged, and untracked work.
- Commit only changes belonging to the current task, using a branch or fork authorized for the work.
- Always push task commits to `origin` on the authorized working branch unless Hemanth explicitly asks to keep them local or not push. This is standing authorization. When GitHub requires checks for `master`, push a task branch and use a pull request into `master`. Never force-push.
- Do not reset, clean, stash, rewrite history, or discard unrelated changes to simplify a task.
- Do not commit credentials, tokens, machine-specific paths, local databases, caches, logs, screenshots, or build output unless they are intentional repository artifacts.

## Sharing master with other agents
Several agents (Codex and Claude) often work in this same checkout on `master` at once. That is normal and safe when
each touches different files; do not stop, warn, or ask for a worktree because another agent is editing elsewhere
(Hemanth, 2026-12-02). Another agent's uncommitted files are simply "unrelated work": leave them alone.
- Commit by path, only your files: `git commit -m "..." -- path/a.qml path/b.js`. Never `git add -A`, `git add .`,
  `git commit -a`, or a bare `git commit` after staging: the index is shared and would sweep up another agent's work.
- Get others' commits without stashing with `git pull --no-rebase --no-edit origin master`. Direct pushes to `master` apply only while the branch permits them.
  (A merge works with other agents' uncommitted files in place; rebase and `--autostash` would move them.)
- Never `stash`, `reset`, `checkout -- <file>`, `restore`, `clean`, or switch branches in this checkout; each of those
  rewrites files another agent may be editing.
- If your own file shows edits you did not make, another agent owns that file right now: pick a different file or wait,
  and tell Hemanth if you are blocked.
- Builds and test runs read the whole tree, so a failure in a file you did not touch is someone else's work in progress,
  not yours to fix. Rerun once their commit lands.
- New worktrees, branches or build folders still need Hemanth's explicit yes.

## Verification
- Do not require manual acceptance testing when automated or agent-runtime checks adequately verify the requested outcome. Offer a short, relevant human-test checklist when useful.
- For recent implementations, record outstanding human/live-provider checks and their actual results. Skipped or unrecorded checks remain unverified; automated, agent-runtime, and human-tested evidence stay distinct.
- Start with the smallest meaningful check for the changed surface.
- Broaden testing only when affected dependencies, failures, risk, or the task itself justify it.
- Do not run full builds, full suites, runtime harnesses, or broad searches by default.
- Inspect the final diff for the files changed.
- Keep authored, inspected, built, tested, runtime-verified, committed, pushed, and released states distinct.
- State exactly what was verified and any material gap.

## Proof before "done"
Before telling Hemanth a code change is done, show him the Harness proof report (Hemanth, 2026-12-06).
- Consult with `--record-run` (see Start with the Harness), edit, then `python harness.py verify --run-id RUN_ID --run`.
- Then run `python harness.py completion --run-id RUN_ID --proof`. MCP clients call `colosseum_completion` with `run_id` and `proof: true`.
- Put its **Proven** and **Not proven** lines in your report as returned, in plain words. Never describe more as working than the report proves. A `PARTIAL`, `NOT RUN`, `STALE` or `FAILED` check stays exactly that.
- If no run was recorded, or the Harness is unavailable, say "No Harness proof for this change" and give the reason.
