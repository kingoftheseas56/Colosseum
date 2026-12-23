# Lanista local video playback

Use the existing desktop Lanista bridge to open a local test video and check how the Theatre player responds to pause, seek, and resume. The commands run in a separate Colosseum test launch with its own profile and local pipe. Use a test clip you can play in Colosseum.

## Run a playback smoke test

Build Colosseum and the `lanista` CLI from the same checkout. On Windows, after [setting up the development build](build/windows.md), run this once in a Visual Studio developer shell for the default build directory.

```powershell
cmake --build native/build-msvc --target colosseum lanista
```

From the repository root, run the [Python client](../native/tools/lanista_playback.py) with Python 3 and a clip at least 15 seconds long. Choose a test folder containing only media you want this process to open.

```powershell
python native/tools/lanista_playback.py C:/test-media/clip.mp4
```

The short form uses `native/build-msvc` or the build directory set by `COLOSSEUM_DEV_BUILD_DIR`. You can also pass explicit executable and QML paths.

```powershell
python native/tools/lanista_playback.py --lanista C:/build/lanista.exe smoke --exe C:/build/colosseum.exe --qml qml/Main.qml C:/test-media/clip.mp4
```

The client launches and stops its own test instance with Theatre Player 1 and a unique profile and pipe. The smoke test checks that playback advances, pause reports a paused state, seek lands near eight seconds, resume advances, and reopening rejects controls for the previous session. It uses the video's parent directory as the media root unless you pass `--media-root`. Omit `--qml` if the app can locate the matching QML on its own. Run the client with `--help` for the command-line options.

## Use the Python API

Run from the repository root with the same build. Each context starts its own process. The client checks the configured CMake source directory before combining a build with source QML. Rebuild after native changes. The client deletes its test profile when the app stops. Pass `keep_profile=True` to `LanistaPlayback` to inspect it afterwards.

```python
from native.tools.lanista_playback import LanistaPlayback

with LanistaPlayback(media_root="C:/test-media") as player:
    print(player.commands())
    session = player.open("C:/test-media/clip.mp4")["sessionId"]
    player.wait_for_state(session, lambda state: state["status"] == "playing")
    player.pause(session)
    print(player.wait_for_state(session, lambda state: state["status"] == "paused"))
```

## Control the app and its Worlds

The same isolated instance also supports app commands. You can use these without opening a video. Point `media_root` at an existing, dedicated test folder. It may be empty. The first recognized action can choose local-only onboarding in that fresh profile. Discovery alone leaves onboarding alone.

```python
from native.tools.lanista_playback import LanistaPlayback

with LanistaPlayback(media_root="C:/test-media") as app:
    for command in app.app_commands():
        print(command["name"], command["arguments"])
    print(app.call("shell.open", world="Theatre"))
    print(app.call("shell.state"))
    print(app.call("universes.list", query="Dexter"))
```

Use the returned names and argument descriptions for this build. Available groups include shell, account, settings, downloads, theatre, video, tankoban, biblio, audiobooks, vinyl, universes and vault. Some commands need a loaded World, available provider, local media, or active session. An isolated profile starts without your personal library. The app's ordinary catalogue and provider requests can still use the network. State and discovery are separate. A listed command may report that its target is unavailable.

Use IDs returned by that running instance. For example, pass the playback session from `app.open(path)["sessionId"]` to `app.call("video.state", sessionId=session)`. After navigation, poll the destination state with a deadline before acting on it. Avoid replaying an accepted action while waiting.

For direct Lanista clients, `app.commands` returns `commands` and `app.call` takes `action` plus an optional `args` object. Its reply wraps successful output in `result`. Both require the same tagged launch, Drive gate and process identity fields as playback controls.

### Personal data, video progress, transfer controls and installed extensions

Use `app.commands` for the current arguments. Commands marked `strict` reject unknown fields. Read the current revision before changing a store. On `STALE_TARGET`, refresh the selection and review the change before trying again. IDs belong to their originating store. An opaque Library ID is different from a collection member ID.

```python
snapshot = app.call("personal.collections", limit=10)
created = app.call("personal.create-collection", revision=snapshot["revision"], name="Test list")
detail = app.call("personal.collection", id=created["collection"]["id"])
app.call("personal.edit-collection", id=detail["collection"]["id"],
         revision=detail["revision"], description="Local fixture")
```

Collection edits apply metadata, notes, removals and ordering together. Supply every retained member exactly once when using `order`. Membership operations use an existing member from a collection. Library and History queries expose separate paginated views. Removing a History record leaves Continue intact.

Use `progress.list` for grouped video progress. Pass `includeDismissed=True` to include hidden groups. Each row identifies the episode currently representing the group, using the same opaque ID as `shell.continueList`. Read `progress.video` for the group size and watched override. Changing the override retains resume data. Dismissing a group hides its tile. Clearing a resume removes one record, so a different episode can become the representative. Resetting a group requires its current revision, exact count and explicit confirmation. Read back the group after changes. Native progress writes can persist asynchronously.

Use `downloads.list` to check `canRetry`, `canCancel` and `canDismiss`. Retry and cancellation target Theatre jobs. Dismissal targets retained Tankoban failure notices. Poll `downloads.status` for transfer progress after retry. Use `settings.extensions` to select an editable installation by `instance` and revision, since a manifest ID can occur more than once. Moving an installation changes registry order. Removal, cancellation, dismissal and membership replacement require `confirm=True`.

Run `node tests/test_lanista_app_contract.mjs` for command discovery and dispatch checks. On Windows with Developer Edition and Lanista built, run `python -B tests/lanista_positive_personal.py` and `python -B tests/lanista_positive_registry.py` for disposable profile checks.

## Drive an isolated launch directly

Set these variables for a fresh Colosseum launch. Use a different tag each time.

```powershell
$env:COLOSSEUM_APPDATA_TAG = "playback-$([guid]::NewGuid().ToString('N'))"
$env:COLOSSEUM_LANISTA_PIPE = "ColosseumLanista-$env:COLOSSEUM_APPDATA_TAG"
$env:COLOSSEUM_LANISTA_DRIVE = '1'
$env:COLOSSEUM_PLAYER1 = '1'
$env:COLOSSEUM_PLAYBACK_MEDIA_ROOT = 'C:/test-media'
```

Start the app with this environment. From a shell with the same pipe name, discover the commands and read the launch identity. Check the PID from `ping` against your test process before sending a playback request. The first `playback.open` can choose the local profile if the isolated launch shows onboarding.

```powershell
$lanista = 'C:/build/lanista.exe'
$pipe = $env:COLOSSEUM_LANISTA_PIPE

python native/tools/lanista_playback.py --lanista $lanista --pipe $pipe commands
$launch = & $lanista --pipe $pipe ping | ConvertFrom-Json
$client = @('native/tools/lanista_playback.py', '--lanista', $lanista, '--pipe', $pipe,
            '--pid', $launch.pid, '--process-session', $launch.sessionId)
$opened = python @client open 'C:/test-media/clip.mp4' | ConvertFrom-Json
python @client state $opened.sessionId
```

Once state reports `playing`, try these commands individually and check state after each one. Poll for `paused` after pause, a position near eight seconds after seek, and `playing` with an advancing position after resume.

```powershell
python @client pause $opened.sessionId
python @client seek $opened.sessionId 8
python @client resume $opened.sessionId
```

## Lanista requests and replies

Lanista accepts one newline-terminated JSON request per local connection and replies on that connection. The read command `playback.commands` returns the five descriptions, an `enabled` flag, and the requirements. When unavailable it also returns a `reason` code and a `message`. Discovery works without the playback launch identity and reveals no configured media path.

Each of the five playback commands takes `expectedPid` and `expectedSessionId` in its payload. Use the `pid` and `sessionId` from `ping` after confirming those identify the launch you intended to control. The `sessionId` from `playback.open` is a separate ID for that video session. A new open replaces the previous playback session, and controls carrying a stale playback ID are rejected.

| Command | Additional payload | Success fields |
| --- | --- | --- |
| `playback.open` | `path`, an absolute local file path within the configured media root | `accepted: true`, `sessionId` |
| `playback.state` | Optional playback `sessionId` to check | `sessionId`, `status`, `positionSeconds`, `durationSeconds` |
| `playback.pause` | Playback `sessionId` | `accepted: true` |
| `playback.resume` | Playback `sessionId` | `accepted: true` |
| `playback.seek` | Playback `sessionId` and finite, non-negative numeric `seconds` below the video duration | `accepted: true` |

Use a media directory below the filesystem root. An open path must resolve to a readable MP4, MKV, WebM, or MOV file inside that directory. URLs and paths that resolve outside the directory are rejected.

State can report `idle`, `loading`, `playing`, `paused`, `ended`, or `error`. Before the first open, a profile awaiting onboarding can return `APP_NOT_READY`. Once the local profile is ready and no API playback is active, state reports `idle` and an empty playback session ID. Position and duration can be `null` until the player is ready. An accepted reply means the app took the request. Poll state for readiness before sending pause, resume, or seek.

```json
{"cmd":"playback.seek","seq":17,"payload":{"expectedPid":4200,"expectedSessionId":"launch-id","sessionId":"playback-id","seconds":8}}
```

```json
{"type":"reply","seq":17,"accepted":true}
```

A rejected request returns `type: "error"`, the matching `seq`, a `code`, and a `message`. Inspect the reply before continuing. A decoder failure after an accepted open appears in playback state.

## Check the running Windows app

Run the suites separately from the checkout root. Each launches a fresh tagged profile and stops its own process. The reading suite seeds only its new Windows profile. The video suite needs a 40-second clip with two audio tracks and a subtitle track. To make that fixture with FFmpeg and use it across all four suites, run this in PowerShell.

```powershell
$media = New-Item -ItemType Directory -Path (Join-Path $env:TEMP ("lanista-" + [guid]::NewGuid().ToString('N')))
$clip = Join-Path $media 'control.mkv'
$sub = Join-Path $media 'captions.srt'
@('1','00:00:00,000 --> 00:00:39,000','Lanista test','') | Set-Content -Encoding ascii $sub
ffmpeg -nostdin -n -f lavfi -i testsrc2=size=640x360:rate=30 -f lavfi -i anullsrc=r=44100:cl=mono -i $sub -map 0:v -map 1:a -map 1:a -map 2:s -t 40 -c:v libx264 -preset ultrafast -c:a aac -c:s srt $clip
if ($LASTEXITCODE) { throw 'Fixture generation failed' }
foreach ($suite in 'core','catalogues','video','reading') {
    python -B tests/lanista_live.py $suite --video $clip
    if ($LASTEXITCODE) { throw "$suite failed" }
}
```

These checks exercise local flows, including rejection of bad targets. Passing an unavailable-state check does not prove provider playback, populated libraries, real downloads or every action's success path. The API reports application state. Check rendering and accessibility separately.

## Exercise positive command paths

These Windows checks extend the four suites above. Use the same generated clip for Continue. Run sequentially in a developer checkout with Python 3.11 and FFmpeg available. Keep assertions enabled. Each test launches a separate tagged local profile and deletes it afterwards.

```powershell
python -B tests/lanista_positive_shell.py --video $clip
if ($LASTEXITCODE) { throw 'Continue failed' }
foreach ($area in 'audiobooks','downloads','vault','vinyl','theatre','tankoban') {
    python -B "tests/lanista_positive_$area.py"
    if ($LASTEXITCODE) { throw "$area failed" }
}
```

Theatre and Tankoban use live, read-only public catalogue queries. Theatre inspects a controlled local source in the native picker. Downloads verifies direct HTTP range resumption against a loopback server. Vinyl uses a local album and seeded provider cache for paging and queue insertion. Vault and Audiobooks use synthetic media. These checks require neither personal accounts nor live torrent transfers. They do not establish live remote streaming or torrent behavior.
