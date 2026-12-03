# Runtime evidence and capture

This layer lets the development harness inspect an explicitly bound Colosseum process, resolve visible components to source candidates, collect capture evidence, promote reviewed bug checks, and compare their results. It reuses Lanista, the dock capture controls and the existing run-receipt gate.

The native runtime has no Python or harness startup dependency. The Python commands use the standard library. A compatible native build and an existing isolated Lanista session are required for live observations. These commands do not launch the app.

## Ownership and coordinates

The runtime exports `colosseum.runtime.v1`. Every runtime reply carries the process PID, per-launch native session UUID and compiled build identity. The launcher manifest's session identifier and the native UUID are different identities.

`RuntimeIntrospection` owns the shared visible-tree walker used by Lanista and captures. It returns visible component/control rectangles, object names, current snapshot handles, selector uniqueness, source candidates and explicit truncation. Bounds use logical window coordinates and account for clipping and transparent/hidden ancestors. Capture labels scale those bounds once to image pixels.

A source result identifies a **component definition or an ancestor component**. It does not identify the exact declaration of a particular instance, a source line, or the topmost painted pixel. Duplicate component names remain ambiguous; built-in objects without a known component remain unknown. Point inspection returns geometric candidates rather than claiming a complete QML hit-test.

The inspected desktop build deploys loose QML. Its source index therefore inventories QML paths, including case-colliding and duplicate names, instead of pretending the app's resource file contains every QML component. The generator also supports QRC inputs for builds that use them. Runtime output records the index mode.

Named controls are the durable selectors in reviewed checks. A drive operation re-observes the scene, proves the name is unique and sends the current snapshot handle. Saved checks never persist those short-lived handles. A truncated scene cannot establish uniqueness.

## Build identity

The optional CMake metadata target runs:

- `native/tools/generate_runtime_build_identity.py`
- `native/tools/generate_runtime_source_index.py`

Build identity includes revision, application version, dirty state, source fingerprint, fingerprint scope and completeness. The full source hash table is returned only by an explicit source-build request or a bug capture; ordinary scene and Director replies stay small.

The fingerprint scope `colosseum-source-code-v1` covers recognized code/configuration extensions under `native`, `qml`, `scripts`, `server`, `extensions` and `tools/colosseum-harness`, excluding dependency/cache/build directories. It is not a manifest of every asset, toolchain input, test file or runtime fixture. The generated table binds included file bytes to the compilation. The post-link check compares the source inventory before and after linking and rejects a mismatch. It does not lock the source tree or detect a transient edit that was reverted before the second sample. Missing Python or incomplete metadata produces an explicit unknown/incomplete identity; it never invents a clean revision.

A loose QML file can still change after the build and before/during app execution. The runtime identity proves the build-time inventory, not that every loaded QML instance executed precisely those bytes. Qualify a release or a controlled isolated session with its deployed files unchanged.

## Diary

`LanistaEventLog::diary()` is a thread-safe in-memory ring: at most 2,048 events and five minutes. It works without starting Lanista. Navigation, named input attempts, playback transitions and warning/critical fingerprints feed the ring.

The always-on diary has no idle timer, scroll/paint/frame poll or diary disk writer. It records allowlisted fields, not typed text, song titles, raw URLs or raw warning messages. Pointer release means an input attempt; it does not assert that the control handled a successful click. Existing application logging and explicitly enabled legacy Lanista event output retain their previous behavior.

During an active bug video, a one-second sampler collects the clip interval, capped at 16,384 events. Sequence gaps, expiry and saturation are reported as truncation. Stop time and the final sequence boundary exclude later events. Human-readable clip times are host-clock estimates from the encoder start request, not frame-exact audiovisual timestamps.

The design bounds idle work. Discover scrolling still needs a measured before/after performance check; no source inspection can establish "zero measurable cost."

## Capture formats

Bug screenshots publish a unique folder under `Pictures/Colosseum`:

| File | Meaning |
| --- | --- |
| `screenshot.png` | Original captured image |
| `labeled.png` | Separate image with component bounds and readable labels |
| `capture.json` | Completed capture manifest |
| `diary.txt` | Recent bounded diary, normally the preceding 60 seconds |

Bug videos publish the MP4 under `Videos/Colosseum`, with adjacent `<clip>.capture.json` and `<clip>.diary.txt`.

The manifest schema is `colosseum.capture.v1`. It includes capture and native-launch IDs, timestamps, compiled build identity, source hashes, window/DPR, the actual shell context when available, the visible scene, diary bounds and hashes/sizes of each artifact. Context identifies world, current surface and the allowlisted keys of the existing shell escape state. Provenance distinguishes actual shell observation from caller fallback.

Still bundles are staged in a unique sibling directory and renamed after publication is complete. Video manifests are published last as the completion marker. Artifact hashing and disk writes run away from the GUI thread. Failed attempts do not report a successful capture path.

The capture APIs and Windows recorder preserve window-only capture, app-process audio and pointer exclusion. Other platforms do not gain an implied working recorder through this patch.

## Inspecting a session or a capture

Use the repository harness launcher. Paths below are placeholders for an already authorized isolated session and its native Lanista client.

```powershell
python tools/colosseum-harness/run.py runtime scene --session SESSION.json --lanista LANISTA.exe --json
python tools/colosseum-harness/run.py runtime owner --session SESSION.json --lanista LANISTA.exe --target CONTROL_NAME --json
python tools/colosseum-harness/run.py runtime owner --session SESSION.json --lanista LANISTA.exe --point 420 260 --json
python tools/colosseum-harness/run.py runtime diary --session SESSION.json --lanista LANISTA.exe --since-ms 0 --limit 512 --json
python tools/colosseum-harness/run.py runtime build --session SESSION.json --lanista LANISTA.exe --path qml/Main.qml --json
python tools/colosseum-harness/run.py runtime last-capture --json
python tools/colosseum-harness/run.py runtime capture-check CAPTURE.json --json
```

`last-capture` searches completed manifests under the standard Pictures and Videos roots. Use repeated `--capture-root` arguments when Windows libraries are redirected. An agent can resolve the newest manifest and then read its referenced artifacts without asking the tester to drag files.

Live scene/owner output joins source paths to harness sections, mapped checks and journeys. Capture inspection provides a separate `mappedScene` annotation against the available map while retaining the original capture object and its hash. Map fingerprint/freshness and runtime-basis mismatch remain explicit. Missing or stale map knowledge must not become a confident ownership claim or invalidate otherwise readable diagnostic artifacts. Runtime observations do not automatically rewrite the committed map.

The client binds the manifest PID, local pipe, native session UUID, build identity and actual process app-data root. Driving additionally requires both the session's drive gate and the caller's explicit drive request. There is no process discovery, global pipe fallback or automatic relaunch.

## Admitting evidence to an existing run

Capture admission uses the existing run receipt and `desktopEvidence` field.

```powershell
python tools/colosseum-harness/run.py runtime capture-admit --capture CAPTURE.json --receipt RUN.json --session SESSION.json --lanista LANISTA.exe --reviewer REVIEWER --review-note "Observed the expected result in this capture." --json
```

Admission checks manifest/artifact integrity, path containment, PID and native launch, timestamps, and source binding. A capture must begin after the run's `createdAt`. An earlier capture remains useful for diagnosis, but does not count as completion evidence for a later run.

A dirty build can qualify when its compiled per-file hashes match both the frozen run scope and the current delivered files. A missing or uncovered source path does not quietly pass. Deletion evidence requires a declared complete nonempty source inventory and a recognized scope. Unknown metadata blocks source-qualified completion.

Omitting reviewer/note retains a pending review. Providing them records an explicit pass review; it does not infer visual quality. Admission invalidates the previous completion result and reapplies the existing checks and production-journey gate. Captures cannot substitute for frozen checks.

Legacy receipts without creation time or observed native launch identity need a new scoped run or a verified binding; identity/timestamps are never backfilled by guessing. Competing writers of one receipt need serialization by the calling engine.

## Turning a bug into a permanent check

Start from a complete bug capture and author a small `steps.json` containing explicit Lanista commands, scalar payloads and outcome assertions. The diary explains what led to the bug; it is not an executable instruction stream.

Allowed commands cover scene/owner observations, waits, named clicks, scroll, limited text entry and navigation keys. At least one read command must assert an observable outcome beyond the reply envelope. Each step receives the mandatory native `type == reply` assertion. Array-position selectors and saved snapshot handles are rejected.

```powershell
python tools/colosseum-harness/run.py runtime promote --capture CAPTURE.json --steps steps.json --name reviewed_bug_name --review-note "Reviewed reproduction and expected fixed outcome." --profile demo-profile.json --json
python tools/colosseum-harness/run.py runtime replay --scenario tests/lanista_scenarios/reviewed_bug_name.json --dry-run --json
python tools/colosseum-harness/run.py runtime replay --scenario tests/lanista_scenarios/reviewed_bug_name.json --session SESSION.json --lanista LANISTA.exe --run --drive --output RESULT.json --json
```

Promotion writes the existing native Lanista scenario shape plus a `_harness` review/provenance block. It publishes a new file, never silently replaces a reviewed check. Changing steps invalidates their review hash. Dry-run is the default and performs no app interaction. A replay result is independent evidence; it does not mark an existing run completed.

A profile declares `id` and a `files` mapping of app-data-relative paths to SHA-256. Verification hashes those selected fixture files under the **actual bound process root**. This is selected-file equality, not proof that every aspect of application state is identical.

## Comparing two builds

Run the same reviewed check separately against two isolated sessions and retain their results:

```powershell
python tools/colosseum-harness/run.py runtime compare BASELINE.json CANDIDATE.json --output COMPARISON.json --json
```

Comparison requires the same replay hash, verified fixture identity, compatible viewport and qualified build metadata. It compares assertions and normalized scene semantics, excluding native handles, PID, launch UUID and timing noise. Infrastructure failures and unqualified inputs remain incomparable. A semantic difference is not automatically a product regression or a visual-quality judgment.

There is no app launcher, split-screen UI, pixel comparator or automatic baseline acceptance in this command.

## Director and clean marketing capture

The Director adapts the reviewed Arc 63 hold, glide and image-readiness contracts to the same bound native runtime.

- `director-hold`: asynchronous bounded hold, 0 to 20,000 ms.
- `director-glide`: real Flickable `contentY` animation, 100 to 20,000 ms, explicit target or offset, bounded destination and one of four easing curves.
- `director-ready`: an explicit image cohort selected by unique object name or source-URL SHA-256; each image must be ready with positive source size, retain its assignment, and survive two presented frames. Hidden/destroyed items, source changes, image errors and ambiguous source matches fail the take.

The shot-list schema is `colosseum.director.v1`. A plan declares a safe id, exact logical viewport, verified demo profile, and 1 to 32 shots. Each shot has an id, kind (`still` or `video`), surface, nonempty `requiredImages`, optional `prepare` actions and video-only `steps`. Actions are hold, glide, named click and ordinary navigation key. Still shots reject video-only steps. This patch provides the runner and validation; a production Vinyl tour must use real observed controls and fixture hashes.

From `tools/colosseum-harness`:

```powershell
python -B -m harness.director PLAN.json
python -B -m harness.director PLAN.json --session SESSION.json --lanista LANISTA.exe --run --receipt TAKE.json
```

Dry-run validates only. Execution first verifies the existing native synthetic-profile gate, selected fixture hashes and the exact viewport. It refuses an occupied recorder, enables clean mode before readiness, records an owned capture ID, and restores mode after completion or failure. Cleanup never stops another recording ID. Receipt publication is reserved before interaction and never overwrites a prior take.

Marketing requests 1920x1080 at 60 fps with the higher-quality encoder preset; bug clips request 1280x720 at 15 fps. Aspect ratio is preserved by fit-and-letterbox, so encoded dimensions are distinct from viewport geometry. Still dimensions follow the declared exact viewport and its DPR.

Clean mode hides capture controls and capture toasts. Marketing output omits the debug scene, context, diary, labels and full source hash map. Run engineering receipts are separate from clean media.

The renderer remains a **live window recorder with app-process audio**. The existing scene-frame encoder is silent and does not supply a deterministic animation clock; this patch does not disguise it as a jitter-free audiovisual export. Requested dimensions/fps and passing Director commands do not establish smooth footage. Director results deliberately retain `visualAcceptance: unreviewed` and `smoothness: unmeasured` until footage is inspected.

## Tests and qualification

Offline Python tests cover the runtime transport/binding, source mapping, integrity/admission, replay/comparison and Director failure paths. Generator tests cover source inventory and source-manifest verification. Qt tests cover the diary and capture publication/privacy contracts.

A full native build is still required to qualify CMake integration, generated headers, all target links, moc, QML loading and the actual Lanista envelope. On an approved disposable build/session, verify:

1. Source candidates, selectors and high-DPI labeled screenshots on representative real pages, including duplicated component names.
2. Navigation/playback/error diary semantics and overflow/truncation; the Discover scroll workload with and without the observer.
3. Screenshot publication, capture failures, app quit during save/recording, and recording ID cleanup.
4. Actual encoded dimensions, app-only audio, cursor absence, clean marketing frames, readiness cancellation and live smoothness.
5. Capture admission into a real scoped run, an actual bug reproduction promoted to a reviewed check, and two qualified builds compared with the same fixture inputs.

A product MCP for end users is separate work. It can reuse the typed runtime schema, source resolver, bounded diary, artifact manifest and explicit mutation boundary, with product-specific user consent, attachment preview/redaction, private upload storage and a much smaller exposed command surface. This patch does not add that product or a network listener.
