param(
    [string]$KernelProject,
    [switch]$Release
)

$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($KernelProject)) {
    $KernelProject = Join-Path $root "native\citrusterm-kernel"
}

if (-not (Get-Command cargo -ErrorAction SilentlyContinue)) {
    throw "cargo was not found in PATH. Install Rust and try again."
}

$cargoArgs = @("run")
if ($Release) {
    $cargoArgs += "--release"
}
$cargoArgs += "--manifest-path"
$cargoArgs += (Join-Path $KernelProject "Cargo.toml")

Write-Host "Starting CitrusTerm Rust kernel..." -ForegroundColor Cyan
& cargo @cargoArgs
