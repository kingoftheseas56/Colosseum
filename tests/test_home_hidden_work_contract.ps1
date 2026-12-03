$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$main = Get-Content (Join-Path $root 'qml/Main.qml') -Raw

function Need([bool]$condition, [string]$message) {
    if (-not $condition) { throw $message }
}

$carousel = Get-Content (Join-Path $root 'qml/HomeWidgetCarousel.qml') -Raw

# Live-widget motion follows the visible viewport, including overlays and world switches.
Need ($main.Contains('inViewport: page.visible && page.enabled && win.active')) `
    'The Home carousel must know when its page is actually presented.'
Need ($main.Contains('&& !feriaLayer.open && worldStack.current === ""')) `
    'World navigation must hide the retained Home page.'
Need ($carousel.Contains('driftEnabled: carousel.inViewport && !carousel.reducedMotion')) `
    'The Theatre widget must stop its drift outside the presented carousel.'
Need ($carousel.Contains('inViewport: carousel.inViewport')) `
    'The active Vinyl widget must see the carousel viewport state.'

Write-Host 'Home hidden-work contract: PASS'
