# Contract: the book reader can MINIMIZE to a taskbar tile, like the comic readers
# (Hemanth 2026-07-18: "books should minimize too"). The chain, link by link:
#   Reader 4 onMinimize, or the Read Along bar -> ReaderChrome.minimizeRequested ->
#   ReaderShell.goMinimize() (flush BEFORE emit, same discipline as goBack) -> minimized() ->
#   Main.qml minimizeBookReader -> Sessions.switchTo("") parks the session.
$ErrorActionPreference = 'Stop'
$root   = Split-Path -Parent $PSScriptRoot
$main   = Get-Content (Join-Path $root 'qml/Main.qml') -Raw
$shell  = Get-Content (Join-Path $root 'qml/reader2/ReaderShell.qml') -Raw
$chrome = Get-Content (Join-Path $root 'qml/reader2/ReaderChrome.qml') -Raw
$hud    = Get-Content (Join-Path $root 'qml/reader2/ReadAlongHud.qml') -Raw

if ($chrome -notmatch 'signal minimizeRequested\(\)') { throw 'ReaderChrome lost signal minimizeRequested()' }
if ($hud -notmatch 'minimizeRequested\(\)') { throw 'The Read Along bar no longer minimizes' }
if ($shell -notmatch 'function onMinimize\(\)\s*\{\s*shell\.goMinimize\(\)') { throw 'Reader 4 no longer minimizes through the shell' }

# ReaderShell: flush-first verb + the minimized() signal the embedder listens on.
if ($shell -notmatch 'signal minimized\(\)') { throw 'ReaderShell lost signal minimized()' }
if ($shell -notmatch 'function goMinimize\(\)\s*\{\s*shell\.flushProgressSave\(\);\s*shell\.minimized\(\)') {
    throw 'goMinimize must flush the pending position save BEFORE emitting minimized() (a turn inside the debounce window would be lost)'
}
if ($shell -notmatch 'onMinimizeRequested:\s*shell\.goMinimize\(\)') {
    throw 'ReaderShell no longer routes the chrome minimize to goMinimize'
}

# Main.qml: the embedder connects it and the verb parks the session.
if ($main -notmatch 'item\.minimized\.connect\(win\.minimizeBookReader\)') {
    throw 'bookReaderLayer no longer connects minimized() -> minimizeBookReader'
}
$verb = [regex]::Match($main, 'function minimizeBookReader\(\)[\s\S]*?\n    \}').Value
if (-not $verb) { throw 'minimizeBookReader is gone from Main.qml' }
if ($verb -notmatch 'Sessions\.switchTo\(""\)') {
    throw 'minimizeBookReader must park via Sessions.switchTo("") — that is what keeps the taskbar tile'
}

Write-Host 'test_book_reader_minimize_p0: PASS (icon -> chrome -> shell flush-first -> session park, all wired)'
