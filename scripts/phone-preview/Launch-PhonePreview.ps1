[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('portrait', 'landscape')]
    [string] $Orientation,
    [string] $Size,
    [ValidatePattern('\A[a-zA-Z]+\z')]
    [string] $StartPage,
    [ValidateRange(0.001, 1.0)]
    [decimal] $Scale = 1.0
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..')).Path
# The app dev.bat builds and runs in this same checkout (Developer edition, live QML reload).
$build = Join-Path $root 'native\build-msvc'
$app = Join-Path $build 'colosseum-developer.exe'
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

    if (-not ('Colosseum.PhonePreviewDisplay' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;

namespace Colosseum {
    public static class PhonePreviewDisplay {
        [StructLayout(LayoutKind.Sequential)]
        private struct Point { public int X, Y; }

        [StructLayout(LayoutKind.Sequential)]
        private struct Rect {
            public int Left, Top, Right, Bottom;
            public int Width { get { return Right - Left; } }
            public int Height { get { return Bottom - Top; } }
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct MonitorInfo { public int Size; public Rect Monitor, Work; public uint Flags; }

        [DllImport("user32.dll", SetLastError = true)]
        private static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
        [DllImport("user32.dll")]
        private static extern IntPtr MonitorFromPoint(Point point, uint flags);
        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool GetMonitorInfoW(IntPtr monitor, ref MonitorInfo info);
        [DllImport("user32.dll")]
        private static extern uint GetDpiForSystem();
        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool AdjustWindowRectExForDpi(ref Rect rect, uint style, bool menu, uint exStyle, uint dpi);

        public static int[] MeasurePrimary() {
            // Per-monitor v2 makes GetMonitorInfo use physical pixels without changing the host process.
            IntPtr previous = SetThreadDpiAwarenessContext(new IntPtr(-4));
            if (previous == IntPtr.Zero) throw new Win32Exception(Marshal.GetLastWin32Error());
            try {
                // A new Qt window with no explicit screen targets the primary screen, at (0, 0).
                IntPtr monitor = MonitorFromPoint(new Point(), 1); // MONITOR_DEFAULTTOPRIMARY
                var info = new MonitorInfo { Size = Marshal.SizeOf(typeof(MonitorInfo)) };
                if (!GetMonitorInfoW(monitor, ref info)) throw new Win32Exception(Marshal.GetLastWin32Error());
                // Reserve the full standard resizable frame (including title bar), at primary DPI.
                var frame = new Rect();
                if (!AdjustWindowRectExForDpi(ref frame, 0x00CF0000, false, 0, GetDpiForSystem()))
                    throw new Win32Exception(Marshal.GetLastWin32Error());
                return new[] { info.Monitor.Width, info.Monitor.Height, info.Work.Width, info.Work.Height,
                    frame.Width, frame.Height };
            } finally {
                if (SetThreadDpiAwarenessContext(previous) == IntPtr.Zero)
                    throw new Win32Exception(Marshal.GetLastWin32Error());
            }
        }
    }
}
'@
    }
    $screenWidth, $screenHeight, $workWidth, $workHeight, $frameWidth, $frameHeight = [Colosseum.PhonePreviewDisplay]::MeasurePrimary()
    $fitTicks = [Math]::Min(1000 * ($workWidth - $frameWidth) / $width, 1000 * ($workHeight - $frameHeight) / $height)
    $maxTick = [Math]::Min([int][Math]::Floor(1000 * $Scale), [int][Math]::Floor($fitTicks))
    $rounding = [MidpointRounding]::AwayFromZero
    # On fractional DPI Qt maps the window through integer native pixels. Pick a scale
    # that round-trips both dimensions so startup still uses the requested logical size.
    for ($tick = $maxTick; $tick -gt 0; --$tick) {
        $chosenScale = $tick / 1000
        if (([Math]::Round([Math]::Round($width * $chosenScale, $rounding) / $chosenScale, $rounding) -eq $width) -and
            ([Math]::Round([Math]::Round($height * $chosenScale, $rounding) / $chosenScale, $rounding) -eq $height)) { break }
    }
    if ($tick -le 0) { throw 'This size cannot be represented exactly within the screen budget and requested scale limit.' }
    $env:QT_ENABLE_HIGHDPI_SCALING = '0'
    $env:QT_SCREEN_SCALE_FACTORS = $null
    $env:QT_SCALE_FACTOR = $chosenScale.ToString([Globalization.CultureInfo]::InvariantCulture)
    Write-Verbose "Physical pixels: screen ${screenWidth}x${screenHeight}, work area ${workWidth}x${workHeight}, frame ${frameWidth}x${frameHeight}; phone ${width}x${height}, scale $env:QT_SCALE_FACTOR."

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
    # The build folder can hold a partial Qt copy (test deploys); name Qt's own plugins and QML
    # modules so the window plugin is always found, as the other desktop launchers do.
    $env:QT_PLUGIN_PATH = 'C:\Qt\6.11.1\msvc2022_64\plugins'
    $env:QML2_IMPORT_PATH = 'C:\Qt\6.11.1\msvc2022_64\qml'
    $env:QML_IMPORT_PATH = $env:QML2_IMPORT_PATH
    # The source override must be argv[1]; StartupLayout skips the manifest for this path.
    $appArgs = @('"{0}"' -f $qml; "--phone-preview=$Orientation"; "--phone-size=${width}x${height}")
    if ($StartPage) { $appArgs += "--start-page=$StartPage" }
    Start-Process -FilePath $app -WorkingDirectory $root -ArgumentList $appArgs
} catch {
    Write-Error $_ -ErrorAction Continue
    exit 1
}
