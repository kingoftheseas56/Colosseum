# Only Windows native video needs to claim its child window synchronously.
# The Loader may incubate only on first activation; once loaded it stays alive for warm resume.
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$main = Get-Content (Join-Path $root "qml/Main.qml") -Raw
$page = Get-Content (Join-Path $root "qml/PlayerPage.qml") -Raw

function Assert-Contains($text, $needle, $message) {
    if ($text -notlike "*$needle*") { throw $message }
}
function Isolate($text, $signature, $what) {
    $m = [regex]::Match($text, [regex]::Escape($signature) + '[\s\S]*?\n    \}')
    if (-not $m.Success) { throw "Could not isolate $what." }
    return $m.Value
}

$loader = [regex]::Match($main, 'Loader \{\s*id: playerLayer[\s\S]*?\n    \}').Value
if (-not $loader) { throw "Could not isolate playerLayer Loader." }
Assert-Contains $loader 'asynchronous: Qt.platform.os !== "windows" || !win.nativePlayerControlsAvailable' "Only native Windows video should bypass async first-open. X11 may still need the embedded renderer."
Assert-Contains $loader 'item.waitingForVideoOutput !== true' "An embedded player must have a render context before opening media."
Assert-Contains $loader 'onCanOpenChanged: if (canOpen) Qt.callLater(win.flushPendingPlayerOpen)' "Flush queued playback after the output is ready."
Assert-Contains $page 'waitingForVideoOutput: !PlatformRuntime.android && !nativeVideoHost' "Native windows and Android must not wait for an embedded framebuffer."
Assert-Contains $page 'function onReady() { root.embeddedRendererReady = true }' "Wait for MpvQt readiness, not an arbitrary delay."
Assert-Contains $page 'GraphicsInfo.api !== GraphicsInfo.Software' "The software scene graph cannot create a libmpv framebuffer."
$swap = Isolate $page 'function onFrameSwapped()' 'embedded frame swap'
if ($swap -notmatch 'enabled = false\s+mpv\.requestUpdateFromRenderer\(\)') {
    throw 'The first frame must not trigger an unbounded redraw loop.'
}
$show = Isolate $main 'function showPlayer()' 'showPlayer'
Assert-Contains $show 'win.pendingPlayerOpen = null' "A new open must supersede pending work even if the output has just become ready."

Assert-Contains $main 'property var pendingPlayerOpen: null' "Shell must own one pending first-open request."
Assert-Contains $main 'function queuePlayerSessionOpen(sessionId)' "Session opens must be queueable while PlayerPage incubates."
Assert-Contains $main 'function flushPendingPlayerOpen()' "Queued first-open work must flush only after Loader readiness."
$flush = Isolate $main 'function flushPendingPlayerOpen()' 'flushPendingPlayerOpen'
Assert-Contains $flush 'if (!playerLayer.canOpen || !win.pendingPlayerOpen)' "A cancelled or superseded request must not be opened."

$activate = Isolate $main 'function activateSession(rec) {' 'activateSession'
Assert-Contains $activate 'queuePlayerSessionOpen(rec.id)' "Movie session activation must queue instead of dereferencing a null Loader item."
Assert-Contains $activate 'if (!playerLayer.canOpen)' "A session requested while the framebuffer is warming must stay queued."

$legacy = Isolate $main 'function openPlayer(' 'openPlayer'
Assert-Contains $legacy 'queueDirectPlayerOpen' "Legacy direct player opens must also tolerate async Loader readiness."
Write-Host "Player async first-open contract checks passed."
