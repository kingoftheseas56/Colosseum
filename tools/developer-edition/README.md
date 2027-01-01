# Colosseum Developer Edition for Windows

This portable development build has a separate app name, local profile, download default, credentials and daily inspection pipe. It does not install consumer updates. Unpack to its own directory. Keep the folder layout intact.

Open **Open Colosseum Developer.cmd** for ordinary use. Open a terminal in this directory to use the developer tools. No checkout, system Python, remote Harness connection or account is needed for the local checks.

| Command | What it does |
| --- | --- |
| `.\ColosseumDev.cmd doctor` | Checks that the local developer files are present. |
| `.\ColosseumDev.cmd inspect` | Reads the running daily Developer window. It cannot drive that session. |
| `.\ColosseumDev.cmd verify` | Runs the packaged Windows Harness startup check in a private offscreen session. Checks app, CLI and QML hashes against the staged set, pipe identity, profile isolation, window creation and cleanup. |
| `.\ColosseumDev.cmd commands` | Launches an isolated session and prints its available app and playback commands. |
| `.\ColosseumDev.cmd smoke` | Opens a private session and reads the shell. Supply a local test video at least 15 seconds long to exercise playback. |
| `.\ColosseumDev.cmd agent` | Keeps a separate local test app open for newline-delimited JSON requests on standard input. Close input to stop it. |

For a first call in PowerShell, run `'{"action":"shell.state"}' | .\ColosseumDev.cmd agent`. Read the first stdout line for available command names. Use `agent --full` for the original schema list and unlimited inline results. Subsequent lines contain one result per request. Send arguments in an optional "args" object. Diagnostic logs go to stderr. Give agents only disposable media through `agent --media-root PATH`. A separate profile is not a filesystem sandbox. App actions can contact external services.

The installed Harness verifies this package only. Its hashes detect accidental mixing and do not authenticate the publisher. Source analysis and CTest still require the checkout and the matching build. The installed app does not host an HTTP or MCP listener for these tools.

## Building from source

Use the Windows toolchain and dependency setup in docs/build/windows.md. Configure a Windows Release build with `-DCOLOSSEUM_DEVELOPER_EDITION=ON -DCOLOSSEUM_FERIA_IN_APP=OFF`. Use the ordinary Windows release dependency options for full feature parity. Build the colosseum and lanista targets. Prepare the reviewed Vinyl runtime with scripts/vinyl/prepare-runtime.ps1 using an explicit -Destination under the build at scripts/vinyl/runtime. Stage from the repository root using Python 3.11 or newer.

```powershell
python tools/developer-edition/package_windows.py "D:\Colosseum Developer" --build native/build-msvc --ffmpeg "D:\verified-runtime\ffmpeg"
```

Optionally pass `--mpv-pins <file>` with a reviewed JSON object mapping `libmpv-2.dll` and `MpvQt.dll` to their SHA-256 hashes. The packager checks the SDK inputs and the staged DLLs. Use hashes from the intended reference runtime. Without the option the normal SDK packaging workflow is unchanged.

Use a verified Stremio payload as for the consumer release. The destination must be new and outside the checkout. This creates a private portable build, not a public installer. Run doctor and verify on the staged copy. Use a separate clean consumer build for publication.

If the Qt kit lacks WebP support, pass --webp-plugin with a matching qwebp.dll. For software rendering on machines without OpenGL drivers, pass --software-gl with the Qt opengl32sw.dll. Disable any stale Live++ SDK selection in a reused CMake cache.


### Compact agent replies

Send one JSON object per line. Discover commands on the current session without another launch.

```json
{"describe":"shell"}
{"describe":"shell.open"}
{"action":"shell.state","fields":["surface","world"]}
{"action":"shell.state","expect":{"world":"Home"}}
```

Checks compare exact top-level JSON values on the returned object. A missing field or failed expectation returns `ok:false` with `actionReturned:true`. A write may already have succeeded. Check the resulting state through a separate read before retrying. Use UI assertions for visible behaviour.

Replies over 4,096 serialized characters go to a unique JSON file in the local temporary directory. Read the returned `file` when `external:true` and delete it after use. Files may contain private application data and survive session exit. If saving fails, the complete reply is returned inline.
