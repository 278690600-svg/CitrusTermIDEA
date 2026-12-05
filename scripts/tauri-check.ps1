param()

$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $PSScriptRoot
$manifest = Join-Path $root "native\citrusterm-tauri-shell\Cargo.toml"

Write-Host "Checking CitrusTerm Tauri shell..." -ForegroundColor Cyan
& cargo check --manifest-path $manifest
