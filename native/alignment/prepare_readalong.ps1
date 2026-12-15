# Windows developer build only. Run before configuring CMake, with FFmpeg on PATH.
# Provide the original model from https://huggingface.co/cava-reader/cavaalign-v1
# and a trusted Microsoft ONNX Runtime x64 CPU DLL implementing API 20 or newer.
param([Parameter(Mandatory)][string]$BuildDir,
      [Parameter(Mandatory)][string]$Model,
      [Parameter(Mandatory)][string]$Runtime)
$ErrorActionPreference = 'Stop'
Get-Command ffmpeg.exe -ErrorAction Stop | Out-Null
if ((Get-FileHash -LiteralPath $Model).Hash -ne '79B0AEAFD305BA663A399251E61B3F98BE608F16EDEFA40B73B6E67EDDC548BE') {
    throw 'Expected CavaAlign v1.'
}
$pack = Join-Path $BuildDir 'readalong'
New-Item -ItemType Directory -Force -Path $pack | Out-Null
$header = Join-Path $pack 'onnxruntime_c_api.h'
$sha = '573A117AE6B83EAD7F53DA6CEDAA0D7B7D9CDB45C0BA4726BAC9081E67696A82'
if (!(Test-Path -LiteralPath $header) -or (Get-FileHash -LiteralPath $header).Hash -ne $sha) {
    $temp = New-TemporaryFile
    try {
        Invoke-WebRequest -Uri 'https://raw.githubusercontent.com/microsoft/onnxruntime/v1.20.1/include/onnxruntime/core/session/onnxruntime_c_api.h' -OutFile $temp.FullName
        if ((Get-FileHash -LiteralPath $temp.FullName).Hash -ne $sha) { throw 'Unexpected ONNX header.' }
        Copy-Item -LiteralPath $temp.FullName -Destination $header -Force
    } finally { Remove-Item -LiteralPath $temp.FullName }
}
Copy-Item -LiteralPath $Model -Destination (Join-Path $pack 'cavaalign.onnx') -Force
Copy-Item -LiteralPath $Runtime -Destination (Join-Path $pack 'onnxruntime.dll') -Force
