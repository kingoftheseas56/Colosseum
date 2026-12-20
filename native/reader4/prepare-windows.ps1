# Build the Windows EPUB module and enable the native narration engine before CMake runs.
param([Parameter(Mandatory)][string]$WorkDir, [Parameter(Mandatory)][string]$Qt)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$build = Join-Path $PSScriptRoot '../build-msvc'
$pack = Join-Path $build readalong
$pb = Join-Path $WorkDir pb
$fonts = Join-Path $WorkDir fontconfig
$notices = Join-Path $build licenses
New-Item -ItemType Directory -Force -Path $pack,$pb,$fonts,$notices | Out-Null

function Get-CheckedFile($Url, $Path, $Hash) {
    curl.exe -fsSL --retry 3 $Url -o $Path
    if ((Get-FileHash -LiteralPath $Path).Hash -ne $Hash) { throw "Unexpected digest for $Url" }
}
$model = 'https://huggingface.co/cava-reader/cavaalign-v1/resolve/8f8b0fafe5800d4d259feaf4af16eb7efd2a3d66'
Get-CheckedFile "$model/cavaalign.onnx" "$pack/cavaalign.onnx" '79b0aeafd305ba663a399251e61b3f98be608f16edefa40b73b6e67eddc548be'
Get-CheckedFile "$model/LICENSE" "$notices/CavaAlign-LICENSE.txt" 'd8a6cc31abc16b6748c7a21f21611f5a1ec33f67d22ca23d7da1c19b95496bee'
$ort = 'onnxruntime-win-x64-1.23.2'
Get-CheckedFile "https://github.com/microsoft/onnxruntime/releases/download/v1.23.2/$ort.zip" "$WorkDir/ort.zip" '0b38df9af21834e41e73d602d90db5cb06dbd1ca618948b8f1d66d607ac9f3cd'
Expand-Archive "$WorkDir/ort.zip" $WorkDir
Copy-Item "$WorkDir/$ort/lib/onnxruntime.dll" $pack
Get-CheckedFile 'https://raw.githubusercontent.com/microsoft/onnxruntime/v1.20.1/include/onnxruntime/core/session/onnxruntime_c_api.h' "$pack/onnxruntime_c_api.h" '573a117ae6b83ead7f53da6cedaa0d7b7d9cdb45c0ba4726bac9081e67696a82'
New-Item -ItemType Directory -Force "$notices/ONNX","$notices/PlutoBook" | Out-Null
Copy-Item "$WorkDir/$ort/LICENSE","$WorkDir/$ort/ThirdPartyNotices.txt" "$notices/ONNX"

python -m pip install meson==1.12.1 numpy pillow
$revision = 'a84dba6b92466a5aaae00ab375753333e8503d4d'
git -C $pb init -q
git -C $pb config core.autocrlf false
git -C $pb fetch --depth 1 https://github.com/plutoprint/plutobook.git $revision
git -C $pb checkout --detach $revision
git -C $pb apply "$PSScriptRoot/plutobook-0.21.patch"
# MSVC uses the external icudt78l.dat copied by build.cmd. The ICU wrap
# only defines a linkable icu-data library on other toolchains.
$meson = Get-Content "$pb/meson.build" -Raw
$dep = "plutobook_deps += dependency('icu-data').as_link_whole()"
if (!$meson.Contains($dep)) { throw 'Unexpected PlutoBook ICU configuration' }
$meson.Replace($dep, 'message(''External ICU data'')') | Set-Content "$pb/meson.build" -NoNewline -Encoding utf8NoBOM
& "$PSScriptRoot/build-plutobook.cmd" $pb
Copy-Item "$pb/LICENSE","$pb/CREDITS","$pb/licenses" "$notices/PlutoBook" -Recurse
$fc = 'subprojects/fontconfig-2.18.3'
Copy-Item "$pb/build/$fc/fonts.conf" $fonts
New-Item -ItemType Directory "$fonts/conf.d" | Out-Null
Copy-Item "$pb/$fc/conf.d/10-hinting-slight.conf","$pb/$fc/conf.d/10-scale-bitmap-fonts.conf","$pb/build/$fc/conf.d/35-lang-normalize.conf" "$fonts/conf.d"
& "$PSScriptRoot/build.cmd" $pb $Qt $fonts
Remove-Item -LiteralPath "$build/Reader4/wordnet.zip"
