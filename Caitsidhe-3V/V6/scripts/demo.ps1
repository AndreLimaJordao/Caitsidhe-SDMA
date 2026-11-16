param(
    [string]$Source = 'software/examples/live_demo.c',
    [switch]$PassoAPasso,
    [string]$Python = '.venv/Scripts/python.exe',
    [string]$LlvmBin = 'C:/Program Files/LLVM/bin',
    [string]$IcarusBin = '.tools/ucrt64/bin',
    [string]$RuntimeDllBin = 'C:/msys64/ucrt64/bin'
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$previousPath = $env:PATH
Push-Location $repo
try {
    $resolvedIcarus = (Resolve-Path -LiteralPath $IcarusBin).Path
    $resolvedSource = (Resolve-Path -LiteralPath $Source).Path
    $env:PATH = "$LlvmBin;$resolvedIcarus;$RuntimeDllBin;$env:PATH"
    foreach ($rtl in @('generated/SdmaTop.v', 'generated/CoreFirewall.v')) {
        if (!(Test-Path -LiteralPath $rtl)) {
            throw 'Generate RTL first: ./scripts/sbt.ps1 "runMain sdma.Generate"'
        }
    }
    Write-Host 'CAITSIDHE - demonstracao no Core PicoRV32' -ForegroundColor Cyan
    Write-Host 'Core -> AXI-Lite -> Caitsidhe -> stream -> AXI4 -> RAM'
    Write-Host 'Core -> firewall -> RAM publica; RAM privada bloqueada'
    Write-Host 'O dump privado e do observador externo (testbench), nunca do Core.'
    $demoArgs = @('sim/soc/run.py', '--llvm-bin', $LlvmBin, '--iverilog-bin', $resolvedIcarus,
                  '--source', $resolvedSource, '--dump', '--live')
    if ($PassoAPasso) { $demoArgs += '--step' }
    & $Python @demoArgs
    if ($LASTEXITCODE -ne 0) { throw 'Demonstration failed; see sim/build/soc/custom/run.log' }
    Write-Host 'Dumps e programa compilado: sim/build/soc/custom/' -ForegroundColor Green
} finally { $env:PATH = $previousPath; Pop-Location }
