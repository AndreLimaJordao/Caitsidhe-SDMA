param([Parameter(ValueFromRemainingArguments=$true)][string[]]$SbtArgs)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$launcher = Join-Path $repo '.tools/sbt-launch.jar'
if (!(Test-Path -LiteralPath $launcher)) {
    New-Item -ItemType Directory -Force (Join-Path $repo '.tools') | Out-Null
    Invoke-WebRequest 'https://repo.maven.apache.org/maven2/org/scala-sbt/sbt-launch/1.10.7/sbt-launch-1.10.7.jar' -OutFile $launcher
}
Push-Location $repo
$previousCache = $env:COURSIER_CACHE
$env:COURSIER_CACHE = Join-Path $repo '.tools/coursier'
try {
    & java "-Dsbt.override.build.repos=true" "-Dsbt.repository.config=$repo/project/repositories" "-Dsbt.boot.directory=$repo/.tools/boot" "-Dsbt.global.base=$repo/.tools/global" "-Dsbt.ivy.home=$repo/.tools/ivy" "-Dsbt.supershell=false" -jar $launcher @SbtArgs
    if ($LASTEXITCODE -ne 0) { throw "sbt failed: $LASTEXITCODE" }
} finally { $env:COURSIER_CACHE = $previousCache; Pop-Location }
