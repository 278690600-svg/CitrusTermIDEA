param()

$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $PSScriptRoot
$manifest = Join-Path $root "native\citrusterm-tauri-shell\Cargo.toml"

Write-Host "Launching CitrusTerm Tauri shell..." -ForegroundColor Cyan
& cargo run --manifest-path $manifest
