# Windows builds only. Puts Cinematic Reading's page models beside the app. Run before configuring CMake.
# -Models is a folder holding panels.onnx, bubbles.onnx, words.onnx, words.txt and sounds.onnx (origins and how
# the converted ones were made: THIRD_PARTY_NOTICES.md). -Runtime is the ONNX Runtime x64 CPU DLL that
# Read Along uses; it is only needed when the build has no readalong pack (see
# native/alignment/prepare_readalong.ps1).
param([Parameter(Mandatory)][string]$BuildDir,
      [Parameter(Mandatory)][string]$Models,
      [string]$Runtime)
$ErrorActionPreference = 'Stop'
$pack = Join-Path $BuildDir 'cinematic'
New-Item -ItemType Directory -Force -Path $pack | Out-Null
$expected = @{
    'panels.onnx'  = '4C823DDB7BFCBD1D0722CBCF51742F0B641CFD8994BCF8A614BFB006B877C429'
    'bubbles.onnx' = '5FE9E4F576E49D4E7E8B0E029D6D3CDC252ABD4694113E1CAE120E62C931EA79'
    'words.onnx'   = '42059429803C8F809218AA9D3A1E73F1D0E51E29E7D923FEC57CE2D1FA1446E9'
    'sounds.onnx'  = 'D23989669DF6F3691940629C21DF00D7C84E2BC53F21884C0F2E3AD7414D0939'
    'words.txt'    = 'E025A66D31F327BA0C232E03F407AE8D105E1E709E7CCB3F408AA778C24E70D6'
}
foreach ($name in $expected.Keys) {
    $file = Join-Path $Models $name
    if ((Get-FileHash -LiteralPath $file).Hash -ne $expected[$name]) { throw "Unexpected $name." }
    Copy-Item -LiteralPath $file -Destination (Join-Path $pack $name) -Force
}
# The panel model may only be passed on together with its notice.
Copy-Item -LiteralPath (Join-Path $PSScriptRoot '../native/comicreader/cinematic-NOTICE.txt') -Destination (Join-Path $pack 'NOTICE.txt') -Force
Copy-Item -LiteralPath (Join-Path $PSScriptRoot '../native/reader4/third_party/spindle/LICENSE') -Destination (Join-Path $pack 'Apache-2.0.txt') -Force
$header = 'onnxruntime_c_api.h'
if (Test-Path -LiteralPath (Join-Path $BuildDir "readalong/$header")) { return }
if (!$Runtime) { throw 'This build has no readalong pack, so -Runtime is needed.' }
$temp = New-TemporaryFile
try {
    Invoke-WebRequest -UseBasicParsing -Uri "https://raw.githubusercontent.com/microsoft/onnxruntime/v1.20.1/include/onnxruntime/core/session/$header" -OutFile $temp.FullName
    if ((Get-FileHash -LiteralPath $temp.FullName).Hash -ne '573A117AE6B83EAD7F53DA6CEDAA0D7B7D9CDB45C0BA4726BAC9081E67696A82') { throw 'Unexpected ONNX header.' }
    Copy-Item -LiteralPath $temp.FullName -Destination (Join-Path $pack $header) -Force
} finally { Remove-Item -LiteralPath $temp.FullName }
Copy-Item -LiteralPath $Runtime -Destination (Join-Path $pack 'onnxruntime.dll') -Force
