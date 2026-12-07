param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('portrait', 'landscape')]
    [string] $Orientation,
    [string] $Size,
    [ValidatePattern('\A[a-zA-Z]+\z')]
    [string] $StartPage
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..')).Path
$build = 'D:\Colosseum-master-build\native\build-msvc'
$app = Join-Path $build 'colosseum.exe'
$qml = Join-Path $root 'qml\Main.qml'

try {
    $Orientation = $Orientation.ToLowerInvariant()
    if (!$Size) { $Size = if ($Orientation -eq 'portrait') { '390x844' } else { '844x390' } }
    if ($Size -notmatch '^([1-9][0-9]{0,4})x([1-9][0-9]{0,4})\z') { throw 'Use WxH (for example 413x924).' }
    $width = [int] $Matches[1]
    $height = [int] $Matches[2]
    if ($width -gt 16384 -or $height -gt 16384) { throw 'Each dimension must be at most 16384.' }
    if (!(Test-Path -LiteralPath $app -PathType Leaf)) { throw "Missing desktop build: $app" }
    if (!(Test-Path -LiteralPath $qml -PathType Leaf)) { throw "Missing source QML: $qml" }

    # Budget in physical pixels on Laptop 1 (1280x720), leaving room for the taskbar
    # and native title bar/borders. Qt's explicit scale still applies with automatic DPI off.
    $cap = [Math]::Min(1.0, [Math]::Min(1200.0 / $width, 620.0 / $height))
    $rounding = [MidpointRounding]::AwayFromZero
    # On fractional DPI Qt maps the window through integer native pixels. Pick a scale
    # that round-trips both dimensions so startup still uses the requested logical size.
    for ($tick = [int][Math]::Floor(1000 * $cap); $tick -gt 0; --$tick) {
        $scale = $tick / 1000
        if (([Math]::Round([Math]::Round($width * $scale, $rounding) / $scale, $rounding) -eq $width) -and
            ([Math]::Round([Math]::Round($height * $scale, $rounding) / $scale, $rounding) -eq $height)) { break }
    }
    if ($tick -eq 0) { throw 'This size cannot be represented exactly within the Laptop 1 pixel budget.' }
    $env:QT_ENABLE_HIGHDPI_SCALING = '0'
    $env:QT_SCREEN_SCALE_FACTORS = $null
    $env:QT_SCALE_FACTOR = $scale.ToString([Globalization.CultureInfo]::InvariantCulture)

    # Same instance and QSettings isolation as Lanista. Use one profile for both orientations.
    $env:COLOSSEUM_APPDATA_TAG = 'phone-preview'
    $env:COLOSSEUM_LANISTA_PIPE = 'ColosseumPhonePreview'
    $env:COLOSSEUM_LANISTA_DRIVE = '0'
    $env:COLOSSEUM_LANISTA_WRITE = '0'
    $profileRoot = Join-Path ([Environment]::GetFolderPath('ApplicationData')) 'Brotherhood\Colosseum-dltest-phone-preview'
    $seed = Join-Path $root 'wallpapers.ini'
    if (!(Test-Path -LiteralPath $profileRoot) -and (Test-Path -LiteralPath $seed -PathType Leaf)) {
        New-Item -ItemType Directory -Path $profileRoot | Out-Null
        Copy-Item -LiteralPath $seed -Destination (Join-Path $profileRoot 'wallpapers.ini')
    }

    $env:COLOSSEUM_DEV = '1'
    $env:QML_DISABLE_DISK_CACHE = '1'
    $env:QT_FORCE_STDERR_LOGGING = '1'

    # Match the desktop launcher for dependencies not copied into the build folder.
    $binDirs = @($build, 'C:\Qt\6.11.1\msvc2022_64\bin',
        'C:\tools\mpvqt-feasibility\mpvqt-msvc-install\bin', 'C:\tools\mpvqt-feasibility\libmpv-prefix\bin',
        'C:\tools\ffmpeg-master-latest-win64-gpl-shared\bin')
    $env:PATH = ($binDirs -join ';') + ';' + $env:PATH
    # The source override must be argv[1]; StartupLayout skips the manifest for this path.
    $appArgs = @('"{0}"' -f $qml; "--phone-preview=$Orientation"; "--phone-size=${width}x${height}")
    if ($StartPage) { $appArgs += "--start-page=$StartPage" }
    Start-Process -FilePath $app -WorkingDirectory $root -ArgumentList $appArgs
} catch {
    Write-Error $_ -ErrorAction Continue
    exit 1
}
