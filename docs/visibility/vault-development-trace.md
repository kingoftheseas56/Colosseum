# Trace a Vault import

Enable the local trace before launching a development session to capture what happens before the first shelf appears. Colosseum writes one JSON object per line. Each launch has a session ID and process ID. Normal launches leave tracing disabled.

## Capture a fresh import

From the repository root, use a new directory and app data tag for each run. Supply the path to the built executable when prompted. Start from a shell with the usual Qt runtime environment for that build.

```powershell
$tag = "vault-trace-" + [guid]::NewGuid().ToString("N")
$dir = New-Item -ItemType Directory -Path (Join-Path $env:TEMP $tag)
$env:COLOSSEUM_APPDATA_TAG = $tag
$env:COLOSSEUM_VAULT_TRACE_FILE = Join-Path $dir.FullName "vault.jsonl"
$exe = Read-Host "Absolute path to the development executable"
& $exe (Resolve-Path "qml/Main.qml").Path
```

Open Vault, select the folder, and confirm the selection. Keep the window open through artwork arrival if that is the behavior under investigation. For a cold-versus-warm comparison, repeat with the same tag and a fresh trace filename. An isolated tag gives Vault a fresh personal index. Shared catalogue or operating system caches can still be warm.

## Read the capture

```powershell
python scripts/vault_trace_report.py $env:COLOSSEUM_VAULT_TRACE_FILE
python scripts/vault_trace_report.py $env:COLOSSEUM_VAULT_TRACE_FILE --match "A Clash of Kings"
python scripts/vault_trace_report.py $env:COLOSSEUM_VAULT_TRACE_FILE --timeline
```

The default report shows a count and the first and last observation time for each event type in each session. The filtered timeline matches text in event names and fields. A title can change during identification. To follow it across that change, search again using the group key, file ID or path shown in the first matching event. Use sequence numbers to order events across threads and elapsed milliseconds to measure intervals. The elapsed time starts with the trace session. Each event also includes a wall-clock timestamp in milliseconds since the Unix epoch.

| Question | Events to look for |
| --- | --- |
| Did Vault accept the selected folder? | `library.folder_selection_open`, `library.folder_selection_confirmed` or `library.folder_selection_blocked`, then `scan.root_started`. |
| Which folder or file took this path through the scanner? | `scan.directory_discovered`, `scan.folder_classified`, `scan.file_classified` and `scan.file_committed`. Use `scanId` for the scanner run and `batchId` for a publication batch. |
| Why did a catalogue match succeed or fail? | `match.outcome` gives the evidence available for the group, the candidate count and the outcome. `match.applied` records the subsequent attempt to save an adopted match. |
| Why did a book take so long to appear? | Confirm it received a verified Biblio identity, then follow its file or group through `artwork.resolve`, thumbnail or poster queue/start/finish, `ui.shelf.title_gate` and `ui.artwork.display_decode`. Compare elapsed times for that title. A decoder-ready event applies to an instantiated image. |
| Why did one medium dominate the carousel? | Compare shelf counts and individual gate outcomes at that time with `ui.carousel.curation` and `ui.carousel.selection`. |
| Did the copy prompt appear or did Vault send the user to another world? | `ui.identity.opened`, `ui.identity.choice` and `ui.identity.closed` cover the prompt. `ui.title.route` and Biblio/Theatre events describe the requested destination and local copy actions. A route request alone does not confirm playback. |
| Did the scan finish, skip work or stop early? | Check `scan.directory_incomplete`, `scan.root_skipped`, `scan.root_incomplete`, `scan.publish_finished` and `library.publication_finished` alongside `ui.status_strip`. Artwork and catalogue work can outlast file discovery. |

For a saved-state cross-check, query the running process with Lanista's `vault-forensics` command. It can return a root, node or identity as it exists at query time. The trace supplies the preceding decisions. [Lanista Vault forensics](../colosseum-lanista-verification.md#vault-forensics--f1-bridge-2026-08-13)

## Capture boundaries

Use a private local path with a writable parent directory. The file contains local titles, filenames, folder paths and identifiers. Review those fields before sharing a capture. The trace writer runs on a background thread. A full queue records `trace.dropped` with a lost-event count. At 56 MiB, `trace.detail_limit` marks the end of detailed capture. The remaining 8 MiB are reserved for root, census and publication milestones, including the first movie shelf and hero observations after census starts. Reaching the 64 MiB file cap records `trace.file_limit` and ends the capture. A crash can lose the last buffered events. An event's absence in an incomplete capture cannot establish that the action never happened.

To return the shell to normal launch settings after the session, run `Remove-Item Env:COLOSSEUM_VAULT_TRACE_FILE, Env:COLOSSEUM_APPDATA_TAG`.
