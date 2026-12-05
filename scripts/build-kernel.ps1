param(
    [switch]$Release
)

$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $PSScriptRoot
$manifest = Join-Path $root "native\citrusterm-kernel\Cargo.toml"

if (-not (Get-Command cargo -ErrorAction SilentlyContinue)) {
    throw "cargo was not found in PATH. Install Rust and try again."
}

$cargoArgs = @("build", "--manifest-path", $manifest)
if ($Release) {
    $cargoArgs += "--release"
}

Write-Host "Building CitrusTerm Rust kernel..." -ForegroundColor Cyan
& cargo @cargoArgs
