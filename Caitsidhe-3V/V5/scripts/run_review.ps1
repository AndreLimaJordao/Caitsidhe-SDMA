param(
    [Parameter(Mandatory=$true)][string]$VivadoBat,
    [ValidateSet('axi_lite','axi_export','tagged_export','rv32_export','aead')][string]$Test='axi_lite'
)
$ErrorActionPreference='Stop'
if (!(Test-Path -LiteralPath $VivadoBat -PathType Leaf)) {
    throw "Vivado launcher not found: $VivadoBat"
}
$root=Split-Path -Parent $PSScriptRoot
Push-Location $root
try {
    & $VivadoBat -mode batch -source scripts/vivado_review_xsim.tcl -tclargs $Test
    if ($LASTEXITCODE -ne 0) {throw "Vivado returned $LASTEXITCODE. Inspect logs."}
} finally {Pop-Location}
