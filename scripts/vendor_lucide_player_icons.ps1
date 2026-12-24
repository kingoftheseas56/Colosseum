# Vendors the Lucide SVG subset Colosseum renders, pinned to
# lucide-static@0.460.0 (Harbor's pinned lucide-react version).
# Assets are committed to the repo and NEVER fetched at app runtime.
#
#   pwsh -File scripts/vendor_lucide_player_icons.ps1
#
# Add a name below when a Colosseum control uses it.

$ErrorActionPreference = "Stop"

$root    = Split-Path -Parent $PSScriptRoot
$outDir  = Join-Path $root "assets/icons/lucide"
$pkg     = "lucide-static@0.460.0"
$version = "0.460.0"

$icons = @(
  # transport + window
  'arrow-left','rotate-ccw','rotate-cw','skip-back','skip-forward','play','pause',
  'maximize','minimize','minus','x','volume-2','volume-x',
  # toolbar actions (semantic audit 2026-07-19): switch-source, download states, picture,
  # episodes, audio(=languages), subtitles(=captions; Lucide has no 'subtitles'), speed
  'replace','download','circle-check','triangle-alert','sliders-horizontal',
  'list-video','languages','captions','gauge','search','folder-open','chevron-left','chevron-right',
  # library page menu (stage 2): details(=info), watched mark + Discover watched-eye
  'info','eye','eye-off',
  # manga series library action
  'bookmark-plus','bookmark-check',
  # account tabs
  'log-in','user-plus',
  # fallback for any unmapped kind
  'circle-alert',
  # developer dock
  'camera',
  # Read Along: paper toggle, font, spoken word and one glyph per motion
  'sun','moon','type','audio-lines',
  'highlighter','wind','waves','keyboard','underline','focus','magnet',
  # Cinematic Reading's effects: raised bubbles, drifting camera, turning page
  'message-circle','video','book-open','file','brush','vibrate', 'zap'
)

$tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("lucide_vendor_" + [System.Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Force -Path $tmp | Out-Null
try {
    Write-Host "npm pack $pkg ..."
    $packJson = & npm pack $pkg --json --pack-destination $tmp 2>$null
    if ($LASTEXITCODE -ne 0) { throw "npm pack $pkg failed." }
    $meta      = ($packJson | ConvertFrom-Json)[0]
    $tgz       = Join-Path $tmp $meta.filename
    $integrity = $meta.integrity
    $tarball   = "https://registry.npmjs.org/lucide-static/-/lucide-static-$version.tgz"
    if (-not (Test-Path $tgz)) { throw "tarball not produced: $tgz" }

    # Extract with cwd=$tmp and a RELATIVE archive name: GNU tar (Git's) otherwise reads the
    # "C:" in an absolute path as a remote host ("Cannot connect to C:"). Relative name is
    # colon-free and works for both GNU tar and Windows bsdtar.
    Push-Location $tmp
    try { & tar -xf $meta.filename } finally { Pop-Location }
    if ($LASTEXITCODE -ne 0) { throw "tar extract failed (exit $LASTEXITCODE)." }
    $srcIcons = Join-Path $tmp "package/icons"

    New-Item -ItemType Directory -Force -Path $outDir | Out-Null
    # Prune any previously-vendored SVGs so the set always matches $icons exactly (no stale glyphs).
    Get-ChildItem -Path $outDir -Filter *.svg -ErrorAction SilentlyContinue | Remove-Item -Force
    foreach ($name in $icons) {
        $src = Join-Path $srcIcons "$name.svg"
        if (-not (Test-Path $src)) { throw "icon '$name' is not in $pkg (package/icons)." }
        # Recolor stroke to explicit WHITE. Lucide ships black line art (stroke="currentColor",
        # which Qt renders black). Our QML tints via MultiEffect colorization, whose result is
        # modulated by SOURCE luminance -> a black source colorizes to black (invisible on the dark
        # player). A white source colorizes to the exact ink (white / gold / dark) at full brightness.
        (Get-Content $src -Raw).Replace('currentColor', '#ffffff') |
            Set-Content -Path (Join-Path $outDir "$name.svg") -Encoding ascii
    }
    Copy-Item (Join-Path $tmp "package/LICENSE") (Join-Path $outDir "LICENSE") -Force

    @"
package:   $pkg
version:   $version
tarball:   $tarball
integrity: $integrity
icons:     $($icons -join ', ')
note:      Vendored via scripts/vendor_lucide_player_icons.ps1 - do NOT hand-edit these SVGs.
transform: stroke currentColor -> #ffffff so MultiEffect colorization tints at full brightness.
"@ | Set-Content -Path (Join-Path $outDir "SOURCE.txt") -Encoding ascii

    Write-Host "Vendored $($icons.Count) Lucide icons + LICENSE into $outDir"
    Write-Host "integrity: $integrity"
}
finally {
    if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
}
