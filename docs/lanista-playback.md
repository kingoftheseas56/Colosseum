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

Run from the repository root with the same build. Each context starts its own process. The client checks the configured CMake source directory before combining a build with source QML. Rebuild after native changes. Test data and cache remain under the unique test profile after exit.

```python
from native.tools.lanista_playback import LanistaPlayback

with LanistaPlayback(media_root="C:/test-media") as player:
    print(player.commands())
    session = player.open("C:/test-media/clip.mp4")["sessionId"]
    player.wait_for_state(session, lambda state: state["status"] == "playing")
    player.pause(session)
    print(player.wait_for_state(session, lambda state: state["status"] == "paused"))
```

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
