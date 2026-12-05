param(
    [string]$RepoUrl = "https://github.com/microsoft/vscode.git",
    [string]$Ref = "main",
    [switch]$InstallDependencies,
    [string]$NpmRegistry,
    [string]$NpmCache,
    [string]$TempDir,
    [string]$NodeHome
)

$ErrorActionPreference = "Stop"

function Initialize-NodeToolchain {
    param(
        [string]$PreferredNodeHome
    )

    if (-not [string]::IsNullOrWhiteSpace($PreferredNodeHome) -and (Test-Path (Join-Path $PreferredNodeHome "node.exe"))) {
        $env:Path = "$PreferredNodeHome;$PreferredNodeHome\node_modules\npm\bin;$env:Path"
        Write-Host "Using Node.js from: $PreferredNodeHome" -ForegroundColor Cyan
    }
}

function Initialize-VisualStudioEnvironment {
    $vswhere = Join-Path ${env:ProgramFiles(x86)} "Microsoft Visual Studio\Installer\vswhere.exe"
    if (Test-Path $vswhere) {
        $detectedPath = (& $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath 2>$null | Select-Object -First 1)
        if (-not [string]::IsNullOrWhiteSpace($detectedPath)) {
            $env:vs2022_install = $detectedPath
            Write-Host "Using Visual Studio from: $detectedPath" -ForegroundColor Cyan
        }
    }
}

function Initialize-InstallStorage {
    param(
        [string]$CacheDir,
        [string]$TempPath
    )

    if (-not [string]::IsNullOrWhiteSpace($CacheDir)) {
        New-Item -ItemType Directory -Force -Path $CacheDir | Out-Null
        $env:npm_config_cache = $CacheDir
        Write-Host "Using npm cache: $CacheDir" -ForegroundColor Cyan
    }

    if (-not [string]::IsNullOrWhiteSpace($TempPath)) {
        New-Item -ItemType Directory -Force -Path $TempPath | Out-Null
        $env:TEMP = $TempPath
        $env:TMP = $TempPath
        Write-Host "Using TEMP/TMP: $TempPath" -ForegroundColor Cyan
    }
}

$root = Split-Path -Parent $PSScriptRoot
$rootDrive = [System.IO.Path]::GetPathRoot($root)
$upstreamRoot = Join-Path $root "upstream"
$vscodeRoot = Join-Path $upstreamRoot "vscode"
$brandingScript = Join-Path $root "scripts\apply-branding.mjs"
$doctorScript = Join-Path $root "scripts\doctor.ps1"

if ([string]::IsNullOrWhiteSpace($NodeHome)) {
    $defaultNodeHome = Join-Path $rootDrive "DevTools\node-v22.22.1-win-x64"
    if (Test-Path (Join-Path $defaultNodeHome "node.exe")) {
        $NodeHome = $defaultNodeHome
    }
}

Initialize-NodeToolchain -PreferredNodeHome $NodeHome
Initialize-VisualStudioEnvironment

if ([string]::IsNullOrWhiteSpace($NpmCache)) {
    $NpmCache = Join-Path $rootDrive "CitrusTerm-cache\npm"
}

if ([string]::IsNullOrWhiteSpace($TempDir)) {
    $TempDir = Join-Path $rootDrive "CitrusTerm-cache\tmp"
}

if (-not (Test-Path $upstreamRoot)) {
    New-Item -ItemType Directory -Path $upstreamRoot | Out-Null
}

if (-not (Test-Path $vscodeRoot)) {
    Write-Host "Cloning VS Code OSS from $RepoUrl ($Ref)..." -ForegroundColor Cyan
    git clone --depth 1 --branch $Ref $RepoUrl $vscodeRoot
} else {
    Write-Host "Using existing upstream source: $vscodeRoot" -ForegroundColor Yellow
}

Write-Host "Applying CitrusTerm branding..." -ForegroundColor Cyan
node $brandingScript --root $root --vscode-root $vscodeRoot

if ($InstallDependencies) {
    Initialize-InstallStorage -CacheDir $NpmCache -TempPath $TempDir
    & $doctorScript -RequireNativeBuildTools -NpmCache $NpmCache -TempDir $TempDir -NodeHome $NodeHome
    Write-Host "Installing npm dependencies in upstream/vscode..." -ForegroundColor Cyan
    Push-Location $vscodeRoot
    try {
        $installArgs = @("install")
        if (-not [string]::IsNullOrWhiteSpace($NpmRegistry)) {
            $installArgs += "--registry=$NpmRegistry"
        }
        if (-not [string]::IsNullOrWhiteSpace($NpmCache)) {
            $installArgs += "--cache=$NpmCache"
        }
        & npm $installArgs
    } finally {
        Pop-Location
    }
}

node (Join-Path $root "scripts\patch-gulp-electron.mjs") --root $root --vscode-root $vscodeRoot

Write-Host "Bootstrap complete." -ForegroundColor Green
Write-Host "Next: powershell -ExecutionPolicy Bypass -File .\scripts\dev.ps1" -ForegroundColor Green
