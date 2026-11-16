param(
    [string]$Python = '.venv/Scripts/python.exe',
    [string]$LlvmBin = 'C:/Program Files/LLVM/bin',
    [string]$IcarusBin = '.tools/ucrt64/bin',
    [string]$RuntimeDllBin = 'C:/msys64/ucrt64/bin',
    [string]$HostCc = '',
    [string]$Example = ''
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$previousPath = $env:PATH
Push-Location $repo
try {
    $resolvedIcarus = (Resolve-Path -LiteralPath $IcarusBin).Path
    $env:PATH = "$LlvmBin;$resolvedIcarus;$RuntimeDllBin;$env:PATH"
    foreach ($rtl in @('generated/SdmaTop.v', 'generated/CoreFirewall.v')) {
        if (!(Test-Path -LiteralPath $rtl)) {
            throw 'Generate the RTL first: ./scripts/sbt.ps1 "runMain sdma.Generate"'
        }
    }
    $simulationArgs = @('sim/soc/run.py', '--llvm-bin', $LlvmBin, '--iverilog-bin', $resolvedIcarus)
    if ($HostCc) { $simulationArgs += @('--host-cc', $HostCc) }
    if ($Example) { $simulationArgs += @('--example', $Example) }
    & $Python @simulationArgs
    if ($LASTEXITCODE -ne 0) { throw 'CPU/firmware simulation failed' }
} finally { $env:PATH = $previousPath; Pop-Location }
