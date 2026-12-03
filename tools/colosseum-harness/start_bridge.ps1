$ErrorActionPreference = "Stop"
& python (Join-Path $PSScriptRoot "start_bridge.py") @args
exit $LASTEXITCODE
