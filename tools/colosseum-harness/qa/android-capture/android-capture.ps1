<#
  Colosseum QA - Android capture.
  Pick a phone connected over USB debugging, then take a screenshot or record
  the screen (with phone playback audio on Android 11+) through scrcpy.

  Screenshots -> <Pictures>\Colosseum\Android_<device>_<timestamp>.png
  Videos      -> <Videos>\Colosseum\Android_<device>_<timestamp>.mp4

  This is a QA tool only. It never downloads or installs anything.
  Run it through "Android Capture.bat", or with -SelfTest for a scripted check.
#>
param(
    [switch]$ListDevices,
    [switch]$SelfTest,
    [string]$Serial,
    [ValidateRange(3, 60)][int]$SelfTestSeconds = 6
)

$ErrorActionPreference = 'Stop'

# ---------------------------------------------------------------- tools
function Find-Tool([string]$exe, [string[]]$extra) {
    $cmd = Get-Command $exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { return $cmd.Source }
    foreach ($p in $extra) {
        $hit = Get-ChildItem -Path $p -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($hit) { return $hit.FullName }
    }
    return $null
}

$wingetPkgs = Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages'
$wingetLinks = Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links'

$Adb = Find-Tool 'adb.exe' @(
    (Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'),
    (Join-Path $wingetLinks 'adb.exe'),
    (Join-Path $wingetPkgs 'Google.PlatformTools_*\platform-tools\adb.exe'),
    (Join-Path $wingetPkgs 'Genymobile.scrcpy_*\scrcpy-win64-*\adb.exe'),
    'C:\platform-tools\adb.exe'
)
$Scrcpy = Find-Tool 'scrcpy.exe' @(
    (Join-Path $wingetLinks 'scrcpy.exe'),
    (Join-Path $wingetPkgs 'Genymobile.scrcpy_*\scrcpy-win64-*\scrcpy.exe'),
    (Join-Path $env:USERPROFILE 'scoop\shims\scrcpy.exe'),
    'C:\ProgramData\chocolatey\bin\scrcpy.exe'
)

$InstallHelp = @"
To install what is missing, open PowerShell and run:
    winget install --id Genymobile.scrcpy -e
Then close and reopen this launcher.
"@

$PicturesDir = Join-Path ([Environment]::GetFolderPath('MyPictures')) 'Colosseum'
$VideosDir   = Join-Path ([Environment]::GetFolderPath('MyVideos'))   'Colosseum'

# ---------------------------------------------------------------- adb helpers
function Invoke-Adb([string[]]$adbArgs) {
    $proc = Start-Adb $adbArgs
    try {
        $outTask = $proc.StandardOutput.ReadToEndAsync()
        $errTask = $proc.StandardError.ReadToEndAsync()
        Wait-Adb $proc 5000
        if ($proc.ExitCode -ne 0) { throw "ADB reported: $($errTask.Result.Trim())" }
        return $outTask.Result
    } finally { $proc.Dispose() }
}

function Start-Adb([string[]]$adbArgs) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Adb
    $psi.Arguments = $adbArgs -join ' '
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    return [System.Diagnostics.Process]::Start($psi)
}

function Wait-Adb($proc, [int]$milliseconds) {
    if (-not $proc.WaitForExit($milliseconds)) {
        # Only stop this timed-out adb client. Leave the shared server and any recording running.
        if (-not $proc.HasExited) { $proc.Kill() }
        throw 'The device did not respond to ADB in time. Reconnect the phone and click Refresh.'
    }
}

function Get-Devices([switch]$UsbOnly) {
    $list = @()
    $raw = Invoke-Adb @('devices')
    foreach ($line in ($raw -split "`n")) {
        if ($line -match '^(\S+)\s+(device|unauthorized|offline)\s*$') {
            $serial = $Matches[1]; $state = $Matches[2]
            if ($UsbOnly -and $serial -match '^(emulator-|.*:)') { continue }
            $model = ''; $maker = ''; $sdk = 0
            if ($state -eq 'device') {
                try {
                    $props = @{}
                    foreach ($prop in ((Invoke-Adb @('-s', $serial, 'shell', 'getprop')) -split "`r?`n")) {
                        if ($prop -match '^\[([^\]]+)\]: \[(.*)\]$') { $props[$Matches[1]] = $Matches[2] }
                    }
                    $model = $props['ro.product.model']
                    $maker = $props['ro.product.manufacturer']
                    if ($maker -eq 'OnePlus' -and $props['ro.vendor.oplus.market.name']) {
                        $model = $props['ro.vendor.oplus.market.name']
                    }
                    [int]::TryParse($props['ro.build.version.sdk'], [ref]$sdk) | Out-Null
                } catch { $state = 'unresponsive' }
            }
            $name = $model
            if ($maker -and $model -notmatch [regex]::Escape($maker) -and $model -notmatch '^Nokia\b') { $name = "$maker $model" }
            if (-not $name) { $name = $serial }
            $label = switch ($state) {
                'unauthorized' { "$serial  (tap 'Allow USB debugging' on the phone)" }
                'offline'      { "$serial  (offline - replug the cable)" }
                'unresponsive' { "$serial  (ADB timed out or the phone disconnected)" }
                default        { "$name  ($serial)" }
            }
            $list += [pscustomobject]@{
                Serial = $serial; State = $state; Name = $name; Sdk = $sdk; Label = $label
                FileTag = ($name -replace '[^A-Za-z0-9]+', '-').Trim('-')
            }
        }
    }
    return $list
}

function Get-Stamp { (Get-Date).ToString('yyyy-MM-dd_HH-mm-ss-fff') }

# Binary-safe screenshot: PowerShell pipes would corrupt PNG bytes, so copy the raw stream.
function Save-Screenshot($dev) {
    New-Item -ItemType Directory -Force -Path $PicturesDir | Out-Null
    $path = Join-Path $PicturesDir ("Android_{0}_{1}.png" -f $dev.FileTag, (Get-Stamp))
    $partial = "$path.partial"
    $proc = Start-Adb @('-s', $dev.Serial, 'exec-out', 'screencap', '-p')
    try {
        $errTask = $proc.StandardError.ReadToEndAsync()
        $fs = [System.IO.File]::Open($partial, [IO.FileMode]::CreateNew, [IO.FileAccess]::ReadWrite)
        try {
            $copyTask = $proc.StandardOutput.BaseStream.CopyToAsync($fs)
            Wait-Adb $proc 15000
            [void]$copyTask.GetAwaiter().GetResult()
            $fs.Position = 0
            $header = New-Object byte[] 8
            [void]$fs.Read($header, 0, $header.Length)
        } finally { $fs.Dispose() }
        if ($proc.ExitCode -ne 0 -or [BitConverter]::ToString($header) -ne '89-50-4E-47-0D-0A-1A-0A') {
            throw "The phone did not return a PNG screenshot. $($errTask.Result.Trim())"
        }
        Move-Item -LiteralPath $partial -Destination $path
    } finally {
        $proc.Dispose()
        if (Test-Path -LiteralPath $partial) { Remove-Item -LiteralPath $partial }
    }
    return $path
}

# ---------------------------------------------------------------- recording
$script:Rec = $null

function Start-Recording($dev) {
    if (-not $Scrcpy) { throw "scrcpy is not installed, so recording is unavailable.`n`n$InstallHelp" }
    New-Item -ItemType Directory -Force -Path $VideosDir | Out-Null
    $path = Join-Path $VideosDir ("Android_{0}_{1}.mp4" -f $dev.FileTag, (Get-Stamp))
    $audio = $dev.Sdk -ge 30
    # A mirror window is kept on purpose: closing it is how scrcpy is stopped cleanly
    # (it then finishes writing the MP4). Audio is recorded but not played on the laptop.
    $scrArgs = @('-s', $dev.Serial, '--no-control', "--record=`"$path`"", '--window-title="Colosseum QA - recording"')
    if ($audio) {
        $scrArgs += @('--no-audio-playback', '--audio-codec=aac')
        if ($dev.Sdk -ge 33) { $scrArgs += '--audio-dup' }
    } else { $scrArgs += '--no-audio' }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Scrcpy
    $psi.Arguments = $scrArgs -join ' '
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true            # hides scrcpy's console only, not its mirror window
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.EnvironmentVariables['ADB'] = $Adb  # same adb server as this launcher (mixed adb versions fight)
    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi
    [void]$proc.Start()
    $script:Rec = [pscustomobject]@{
        Proc = $proc; Path = $path; Audio = $audio
        StopDeadline = $null; CloseSent = $false
        Out = $proc.StandardOutput.ReadToEndAsync(); Err = $proc.StandardError.ReadToEndAsync()
    }
    return $script:Rec
}

function Get-RecLog($r) {
    $t = ''
    foreach ($task in @($r.Err, $r.Out)) { if ($task.Wait(2000)) { $t += $task.Result } }
    return $t
}

# Send the mirror window a normal close request so scrcpy can finalize the MP4.
function Send-RecordingClose($r) {
    if ($r.CloseSent -or $r.Proc.HasExited) { return }
    $r.Proc.Refresh()
    if ($r.Proc.MainWindowHandle -ne [IntPtr]::Zero) { $r.CloseSent = $r.Proc.CloseMainWindow() }
}

function Get-RecordingResult($r) {
    $r.Proc.WaitForExit()
    $log = Get-RecLog $r
    $ok = ($r.Proc.ExitCode -eq 0) -and ($log -match '(?im)Recording complete') -and
        (Test-Path -LiteralPath $r.Path) -and ((Get-Item -LiteralPath $r.Path).Length -gt 0)
    $r.Proc.Dispose()
    $script:Rec = $null
    $audioNote = if (-not $r.Audio) {
        'Video only. Phone playback capture requires Android 11 or later.'
    } elseif ($log -match '(?im)(audio.*(?:disabled|not supported|fail)|(?:disabled|could not|failed).*audio)') {
        'Video only. scrcpy reported that phone audio capture was unavailable.'
    } else { 'Phone playback capture was enabled. Check the saved video for sound.' }
    return [pscustomobject]@{ Path = $r.Path; Ok = $ok; AudioNote = $audioNote; Log = $log }
}

# ---------------------------------------------------------------- command-line checks
if ($ListDevices) {
    if (-not $Adb) { Write-Host "adb not found.`n$InstallHelp"; exit 2 }
    Write-Output "adb=$Adb`nscrcpy=$Scrcpy"
    Get-Devices | Select-Object Name, Serial, State, Sdk | Format-Table -AutoSize
    exit 0
}

if ($SelfTest) {
    if (-not $Adb) { Write-Host "adb not found.`n$InstallHelp"; exit 2 }
    if (-not $Serial) { throw 'Pass -Serial with the device to use for the capture test.' }
    $d = Get-Devices | Where-Object { $_.Serial -eq $Serial -and $_.State -eq 'device' }
    if (-not $d) { Write-Host "Device $Serial is unavailable. adb devices says:`n$(Invoke-Adb @('devices'))"; exit 3 }
    $testDir = Join-Path ([IO.Path]::GetTempPath()) ('Colosseum-Android-Capture-' + [guid]::NewGuid())
    $PicturesDir = $testDir
    $VideosDir = $testDir
    Write-Host "adb=$Adb`nscrcpy=$Scrcpy"
    Write-Host "Device: $($d.Label)  sdk=$($d.Sdk)"
    Write-Host "Screenshot: $(Save-Screenshot $d)"
    $r = Start-Recording $d
    Write-Host "Recording to $($r.Path) for $SelfTestSeconds s ..."
    Start-Sleep -Seconds $SelfTestSeconds
    $deadline = (Get-Date).AddSeconds(20)
    while (-not $r.Proc.HasExited -and (Get-Date) -lt $deadline) {
        Send-RecordingClose $r
        Start-Sleep -Milliseconds 250
    }
    if (-not $r.Proc.HasExited) { throw 'scrcpy is still running. Close its mirror window to finalize the video.' }
    $res = Get-RecordingResult $r
    Write-Host "Stopped. ok=$($res.Ok)  $($res.AudioNote)"
    Write-Host "--- scrcpy log ---`n$($res.Log)"
    if ($res.Ok) { exit 0 } else { exit 1 }
}

# ---------------------------------------------------------------- window
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$form = New-Object System.Windows.Forms.Form
$form.Text = 'Colosseum QA - Android Capture'
$form.ClientSize = New-Object System.Drawing.Size(546, 366)
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox = $false
$form.Font = New-Object System.Drawing.Font('Segoe UI', 10)

$lbl = New-Object System.Windows.Forms.Label
$lbl.Text = 'Phone:'; $lbl.Location = '16,20'; $lbl.AutoSize = $true
$combo = New-Object System.Windows.Forms.ComboBox
$combo.DropDownStyle = 'DropDownList'; $combo.Location = '80,16'; $combo.Width = 340
$btnRefresh = New-Object System.Windows.Forms.Button
$btnRefresh.Text = 'Refresh'; $btnRefresh.Location = '430,14'; $btnRefresh.Width = 100

$btnShot = New-Object System.Windows.Forms.Button
$btnShot.Text = 'Screenshot'; $btnShot.Location = '16,60'; $btnShot.Size = '160,44'
$btnStart = New-Object System.Windows.Forms.Button
$btnStart.Text = 'Start recording'; $btnStart.Location = '190,60'; $btnStart.Size = '160,44'
$btnStop = New-Object System.Windows.Forms.Button
$btnStop.Text = 'Stop recording'; $btnStop.Location = '364,60'; $btnStop.Size = '166,44'; $btnStop.Enabled = $false

$status = New-Object System.Windows.Forms.TextBox
$status.Multiline = $true; $status.ReadOnly = $true; $status.ScrollBars = 'Vertical'
$status.Location = '16,118'; $status.Size = '514,190'

$btnPics = New-Object System.Windows.Forms.Button
$btnPics.Text = 'Open screenshots folder'; $btnPics.Location = '16,318'; $btnPics.Size = '250,32'
$btnVids = New-Object System.Windows.Forms.Button
$btnVids.Text = 'Open videos folder'; $btnVids.Location = '280,318'; $btnVids.Size = '250,32'

$form.Controls.AddRange(@($lbl, $combo, $btnRefresh, $btnShot, $btnStart, $btnStop, $status, $btnPics, $btnVids))

function Say([string]$msg) {
    $status.AppendText(("[{0}] {1}`r`n" -f (Get-Date).ToString('HH:mm:ss'), ($msg -replace "`r?`n", "`r`n")))
}

$script:Devices = @()
function Get-SelectedDevice { if ($combo.SelectedIndex -ge 0) { $script:Devices[$combo.SelectedIndex] } }

function Update-Buttons {
    $d = Get-SelectedDevice
    $ready = [bool]($d -and $d.State -eq 'device')
    $recording = [bool]$script:Rec
    $btnShot.Enabled = $ready
    $btnStart.Enabled = $ready -and -not $recording -and [bool]$Scrcpy
    $btnStop.Enabled = $recording -and -not $script:Rec.StopDeadline
    $combo.Enabled = -not $recording
    $btnRefresh.Enabled = -not $recording
}

function Update-Devices {
    $combo.Items.Clear()
    try { $script:Devices = @(Get-Devices -UsbOnly) }
    catch { $script:Devices = @(); Say $_.Exception.Message }
    foreach ($d in $script:Devices) { [void]$combo.Items.Add($d.Label) }
    if ($script:Devices.Count -gt 0) {
        $combo.SelectedIndex = 0
        Say ("Found {0} phone(s)." -f $script:Devices.Count)
        foreach ($d in $script:Devices | Where-Object State -eq 'device') {
            $a = if ($d.Sdk -ge 30) { 'phone playback capture available' } else { 'video only (Android older than 11)' }
            Say ("  {0}: {1}" -f $d.Name, $a)
        }
    } else {
        Say 'No phone found. Plug it in with USB debugging on, unlock it, accept the prompt, then press Refresh.'
    }
    Update-Buttons
}

$combo.add_SelectedIndexChanged({ Update-Buttons })
$btnRefresh.add_Click({ Update-Devices })
$btnPics.add_Click({ New-Item -ItemType Directory -Force -Path $PicturesDir | Out-Null; Start-Process explorer.exe "`"$PicturesDir`"" })
$btnVids.add_Click({ New-Item -ItemType Directory -Force -Path $VideosDir | Out-Null; Start-Process explorer.exe "`"$VideosDir`"" })

$btnShot.add_Click({
    try { $form.UseWaitCursor = $true; $p = Save-Screenshot (Get-SelectedDevice); Say "Screenshot saved: $p" }
    catch { Say $_.Exception.Message }
    finally { $form.UseWaitCursor = $false }
})

$btnStart.add_Click({
    try {
        $r = Start-Recording (Get-SelectedDevice)
        $what = if ($r.Audio) { 'requesting phone playback audio' } else { 'video only' }
        Say "Starting recording ($what). Leave the mirror window open and press Stop recording when done."
    } catch { Say $_.Exception.Message }
    Update-Buttons
})

function Complete-Recording {
    $res = Get-RecordingResult $script:Rec
    if ($res.Ok) {
        Say "Video saved: $($res.Path)"
        Say $res.AudioNote
    } else {
        Say "scrcpy did not confirm a finalized recording.`n$($res.Log.Trim())"
    }
    Update-Buttons
}

function Request-RecordingStop {
    if (-not $script:Rec.StopDeadline) {
        $script:Rec.StopDeadline = (Get-Date).AddSeconds(20)
        $script:Rec.CloseSent = $false
        Say 'Stopping and finishing the video file...'
        Update-Buttons
    }
    Send-RecordingClose $script:Rec
}

$btnStop.add_Click({ Request-RecordingStop })

# If the mirror window is closed by hand, or the cable is pulled, notice it.
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 250
$timer.add_Tick({
    if (-not $script:Rec) { return }
    if ($script:Rec.Proc.HasExited) {
        Complete-Recording
    } elseif ($script:Rec.StopDeadline) {
        if ((Get-Date) -ge $script:Rec.StopDeadline) {
            $script:Rec.StopDeadline = $null
            Say 'scrcpy is still running. Close its mirror window to finish the file, or try Stop recording again.'
            Update-Buttons
        } else { Send-RecordingClose $script:Rec }
    }
})

$form.add_FormClosing({
    param($sender, $eventArgs)
    if ($script:Rec -and -not $script:Rec.Proc.HasExited) {
        $eventArgs.Cancel = $true
        Request-RecordingStop
        Say 'Wait for the recording to finish, then close the launcher.'
    } elseif ($script:Rec) { Complete-Recording }
})

$form.add_Shown({
    Say "Screenshots go to $PicturesDir"
    Say "Videos go to $VideosDir"
    if (-not $Adb) {
        Say "adb was not found, so no phone can be reached.`n$InstallHelp"
    } else {
        if (-not $Scrcpy) { Say "scrcpy was not found: screenshots work, recording is off.`n$InstallHelp" }
        Update-Devices
    }
    Update-Buttons
})

$timer.Start()
try { [void]$form.ShowDialog() } finally { $timer.Dispose(); $form.Dispose() }
