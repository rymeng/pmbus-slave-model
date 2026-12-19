$ErrorActionPreference = 'Stop'
$buildTcl = Join-Path $PSScriptRoot 'build.tcl'
$projectRoot = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$vivadoCommand = Get-Command -Name 'vivado' -CommandType Application -ErrorAction Stop | Select-Object -First 1

if (-not (Test-Path -LiteralPath $buildTcl -PathType Leaf)) {
    throw "Build script not found: $buildTcl"
}

Push-Location $projectRoot
try {
    & $vivadoCommand.Source `
        -mode batch `
        -source $buildTcl `
        -log (Join-Path $PSScriptRoot 'vivado_build.log') `
        -journal (Join-Path $PSScriptRoot 'vivado_build.jou')

    if ($LASTEXITCODE -ne 0) {
        throw "Vivado build failed with exit code $LASTEXITCODE."
    }
} finally {
    Pop-Location
}
