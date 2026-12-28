# Private Windows Developer runtime. Supply a trusted, unpacked Feria Preview
# native/build-msvc directory and the matching Qt 6.12.1 MSVC x64 SDK files.
# Point ConcurrentDll at the SDK bin folder's copy alongside PrintSupport and Widgets.
# Run in a dedicated PowerShell process. No system Qt or release files are changed.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$PreviewBin,
    [Parameter(Mandatory)][string]$PdfDll,
    [Parameter(Mandatory)][string]$ConcurrentDll,
    [Parameter(Mandatory)][string]$StageRoot,
    [string]$Build,
    [switch]$StageOnly
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath "$PSScriptRoot/..").Path
if (!$Build) { $Build = Join-Path $root 'native/build-msvc' }
$bin = [IO.Path]::GetFullPath((Join-Path $StageRoot 'native/build-msvc'))
$exe = Join-Path $bin 'colosseum-developer.exe'
if (Test-Path -LiteralPath $bin) {
    if (!(Test-Path -LiteralPath "$bin/.feria-calibre") -and
        (Get-ChildItem -LiteralPath $bin -Force | Select-Object -First 1)) {
        throw "Use an empty private stage, not an existing build: $bin"
    }
}
if (Get-Process -Name colosseum-developer -ErrorAction SilentlyContinue | Where-Object Path -eq $exe) {
    throw "Close the staged Developer app before refreshing it."
}
if (!(Select-String -LiteralPath "$Build/CMakeCache.txt" -Pattern '^COLOSSEUM_FERIA_IN_APP:BOOL=ON$' -Quiet)) {
    throw 'Build Developer with COLOSSEUM_FERIA_IN_APP=ON first.'
}
$pins = @{
    'resources/icudtl.dat' = '5070DE99FBD8A48378543511FB7A072F85BF36F94B4F4E1D420D54BE1435D6F1'
    'resources/qtwebengine_devtools_resources.pak' = '493B0708D8BC3DC1A3D759D42D49AAE2C17395D0FD68202EF738127EBEAF7B17'
    'resources/qtwebengine_resources_100p.pak' = '8A89537D666831BA6AADB68C9854373D7F161AEFA1FC74E00FEAEFC03994BB6C'
    'resources/qtwebengine_resources_200p.pak' = 'BE3CE54208FA7BB1E34E3F2793498F1EFFD18B1D29FF39B8F35C3AEDDCDB4CD4'
    'resources/qtwebengine_resources.pak' = '0737E87C948B19C184E3F80ADC45454E07C55B14F1BCD5C8D279686609E1A256'
    'resources/v8_context_snapshot.bin' = 'A24009CFC5EE85BDE183FF591382F1BD123AACB88D90F240E94BEA489B1C50F8'
    'Qt6Pdf.dll' = '870C94B1F261FD5B1C4F6B6CF39C14A9B95CABA36B9E79A6B5E3AD325BF49D41'
    'Qt6Concurrent.dll' = '8913E0294A274CE2AD92F50F20B6E03283F060AA4A5C684F3B8658A86B5B5602'
    'Qt6PrintSupport.dll' = '89D76863C01CF5CEFF46FDA9D4F13BE648D29537D5BF5C95769926562AFDBB19'
    'Qt6Widgets.dll' = '6BAD5CB160B00467E2E41F30312509BC148DAE259CBF4D7050ED62464F899AA9'
    'Qt6Core.dll' = '3B803976495EFA3F9E53B95D1DBDEEC78504D6A6C9136665F119F8C6F37602A2'
    'Qt6WebEngineCore.dll' = 'DE499B80A25F382FF658D9796F543DC32C293890151B984C67CEAF92DDF060CA'
    'Qt6WebEngineQuick.dll' = '1DA10A9ABE153B64634EFC3CC48AB4E9ED3C58F040F8533BE0974468D1D6A48D'
    'QtWebEngineProcess.exe' = 'ADBA3E747488768347E635FFCDABEF49F9E1C4BC003940AD25A42C6CB6AAB50F'
    'Qt6WebChannelQuick.dll' = '5DB7F544993FEA5F03BD40BD354F41A2CD4749A0C19C3228A66EA654923FCE05'
    'qml/QtWebEngine/qtwebenginequickplugin.dll' = '204C5CE84D1621331C066892DA37877ABA4A287F1D1F7D72D367F0C90CDCE6FA'
}
function Copy-FeriaTree([string]$From, [string]$To) {
    & robocopy.exe $From $To /E /MT:6 /R:1 /W:1 /NFL /NDL /NJH /NJS /NP /XJ | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "Failed to stage $From" }
}
New-Item -ItemType Directory -Path $bin -Force | Out-Null
Set-Content -LiteralPath "$bin/.feria-calibre" -Value 'Calibre 9.20.0 / Qt 6.12.1'
foreach ($folder in 'generic','iconengines','imageformats','networkinformation','platforms','position','qml','resources','sqldrivers','tls','translations') {
    Copy-FeriaTree "$PreviewBin/$folder" "$bin/$folder"
}
& robocopy.exe $PreviewBin $bin '*.dll' qt.conf QtWebEngineProcess.exe /R:1 /W:1 /NFL /NDL /NJH /NJS /NP | Out-Null
if ($LASTEXITCODE -ge 8) { throw 'Cannot stage Preview binaries' }

Copy-Item -LiteralPath $PdfDll -Destination "$bin/Qt6Pdf.dll" -Force
Copy-Item -LiteralPath $ConcurrentDll -Destination "$bin/Qt6Concurrent.dll" -Force
# Developer links the print dialog even when no printer is installed.
foreach ($file in 'Qt6PrintSupport.dll','Qt6Widgets.dll') {
    Copy-Item -LiteralPath (Join-Path (Split-Path -LiteralPath $ConcurrentDll) $file) -Destination $bin -Force
}
foreach ($folder in 'Reader4','readalong','scripts','qtwebengine_dictionaries') {
    if (Test-Path -LiteralPath "$Build/$folder") { Copy-FeriaTree "$Build/$folder" "$bin/$folder" }
}
foreach ($file in 'colosseum-developer.exe','colosseum-nuvio-host.exe','qml-build.manifest') {
    Copy-Item -LiteralPath "$Build/$file" -Destination $bin -Force
}
foreach ($file in $pins.Keys) {
    $stream = [IO.File]::OpenRead("$bin/$file")
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $digest = [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '') }
    finally { $sha.Dispose(); $stream.Dispose() }
    if ($digest -ne $pins[$file]) { throw "Unexpected runtime: $file" }
}
if ($StageOnly) { return }
$env:COLOSSEUM_DEV = '1'
foreach ($key in 'QTWEBENGINE_DISABLE_SANDBOX','QTWEBENGINE_CHROMIUM_FLAGS','QTWEBENGINE_REMOTE_DEBUGGING',
    'QTWEBENGINEPROCESS_PATH','QTWEBENGINE_RESOURCES_PATH','QTWEBENGINE_LOCALES_PATH','QT_PLUGIN_PATH',
    'QML_IMPORT_PATH','QML2_IMPORT_PATH','QT_QPA_PLATFORM_PLUGIN_PATH') {
    # An empty QTWEBENGINE_DISABLE_SANDBOX still counts as set in Qt.
    if (Test-Path -LiteralPath "Env:$key") { Remove-Item -LiteralPath "Env:$key" }
}
$env:PATH = "$bin;$env:SystemRoot\System32;$env:SystemRoot"
$app = Start-Process -FilePath $exe -ArgumentList ('"' + $root + '/qml/Main.qml"') -WorkingDirectory $root -PassThru -RedirectStandardError "$StageRoot/feria-$PID.log"
Write-Output "Feria Developer PID $($app.Id) - $exe"
