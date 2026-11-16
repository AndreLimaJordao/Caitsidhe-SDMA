param([string]$Python = 'python', [string]$IcarusBin = '')
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$previousPath = $env:PATH
Push-Location $repo
try {
    if ($IcarusBin) { $env:PATH = "$IcarusBin;$env:PATH" }
    & "$PSScriptRoot/sbt.ps1" compile 'Test / runMain sdma.ConfigChecks' 'runMain sdma.Generate'
    & $Python integration/check_wrapper.py
    if ($LASTEXITCODE -ne 0) { throw 'LiteX wrapper check failed' }
    & $Python sim/run.py
    if ($LASTEXITCODE -ne 0) { throw 'RTL simulation failed' }
} finally { $env:PATH = $previousPath; Pop-Location }
