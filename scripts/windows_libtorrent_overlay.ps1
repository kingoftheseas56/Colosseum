# Keep the rest of vcpkg at the desktop kit baseline. This port is from
# Microsoft's 2.1.3 update, used by both Windows workflows. The one change links it
# statically: colosseum-stream borrows its uTP classes, which the DLL does not export.
param([Parameter(Mandatory)][string]$Destination)
$ErrorActionPreference = 'Stop'
$commit = '0b63cec55daf4655e4881399c48bb644ee6c39ff'
$files = @{
    'vcpkg.json' = 'C875A85C7D9E3F9FD36EB59514E98F6B0BC414E2C306FD8878C33C325B4BACAA'
    'portfile.cmake' = '0CE281589493CCC3C7AF460B4562D5A25BA3F10BE5AD8B5FD194D0DB418BB220'
    'fix-shared-extra-exports.patch' = '06E5C524391681FE6CA67BE8CD78F52B7509E8754BD26F8A718E6B83CF492821'
    'use-system-libdatachannel.patch' = '324021034CC024E2622F73A606E6B5320037CDB644E3C5A739AA93C86E6A16E6'
}
New-Item -ItemType Directory -Path $Destination -Force | Out-Null
foreach ($name in $files.Keys) {
    $path = Join-Path $Destination $name
    Invoke-WebRequest "https://raw.githubusercontent.com/microsoft/vcpkg/$commit/ports/libtorrent/$name" -OutFile $path -MaximumRetryCount 3
    if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $files[$name]) {
        throw "libtorrent overlay checksum mismatch for $name"
    }
}
$portfile = Join-Path $Destination 'portfile.cmake'
Set-Content $portfile ("vcpkg_check_linkage(ONLY_STATIC_LIBRARY)`n" + (Get-Content $portfile -Raw)) -NoNewline
