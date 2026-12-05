param(
    [ValidateSet("x64", "arm64")]
    [string]$Arch = "x64",
    [ValidateSet("user", "system")]
    [string]$InstallTarget = "user",
    [switch]$Bootstrap,
    [switch]$InstallDependencies,
    [string]$NpmRegistry,
    [string]$NpmCache,
    [string]$TempDir,
    [string]$NodeHome,
    [string]$OutputDir,
    [switch]$SkipCompile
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

function Invoke-CheckedCommand {
    param(
        [scriptblock]$Script,
        [string]$FailureMessage
    )

    & $Script
    if ($LASTEXITCODE -ne 0) {
        throw $FailureMessage
    }
}

function Get-Win32PackageOutputDir {
    param(
        [string]$VscodeRootPath,
        [string]$PackageArch
    )

    return Join-Path (Split-Path -Parent $VscodeRootPath) ("VSCode-win32-{0}" -f $PackageArch)
}

function Ensure-Win32Executable {
    param(
        [string]$VscodeRootPath,
        [string]$PackageArch
    )

    $outputDir = Get-Win32PackageOutputDir -VscodeRootPath $VscodeRootPath -PackageArch $PackageArch
    $productPath = Join-Path $outputDir "resources\app\product.json"
    if (-not (Test-Path $productPath)) {
        return
    }

    $product = Get-Content $productPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $exePath = Join-Path $outputDir ("{0}.exe" -f $product.nameShort)
    if (Test-Path $exePath) {
        return
    }

    $electronExe = Join-Path $VscodeRootPath "node_modules\electron\dist\electron.exe"
    if (-not (Test-Path $electronExe)) {
        throw "Missing Electron runtime executable: $electronExe"
    }

    Copy-Item $electronExe -Destination $exePath -Force
    Write-Host "Patched missing win32 executable: $exePath" -ForegroundColor Yellow
}

function Ensure-Win32Tools {
    param(
        [string]$VscodeRootPath,
        [string]$PackageArch
    )

    $outputDir = Get-Win32PackageOutputDir -VscodeRootPath $VscodeRootPath -PackageArch $PackageArch
    $toolsDir = Join-Path $outputDir "tools"
    $updaterExe = Join-Path $toolsDir "inno_updater.exe"
    if (Test-Path $updaterExe) {
        return
    }

    Write-Host "Preparing win32 installer tools..." -ForegroundColor Cyan
    Invoke-CheckedCommand -Script { npm run gulp ("vscode-win32-{0}-inno-updater" -f $PackageArch) } -FailureMessage "win32 inno updater build failed."
}

$root = Split-Path -Parent $PSScriptRoot
$rootDrive = [System.IO.Path]::GetPathRoot($root)
$bootstrapScript = Join-Path $root "scripts\bootstrap.ps1"
$doctorScript = Join-Path $root "scripts\doctor.ps1"
$vscodeRoot = Join-Path $root "upstream\vscode"
$nodeModulesPath = Join-Path $vscodeRoot "node_modules"

if ([string]::IsNullOrWhiteSpace($NodeHome)) {
    $defaultNodeHome = Join-Path $rootDrive "DevTools\node-v22.22.1-win-x64"
    if (Test-Path (Join-Path $defaultNodeHome "node.exe")) {
        $NodeHome = $defaultNodeHome
    }
}

if ([string]::IsNullOrWhiteSpace($NpmCache)) {
    $NpmCache = Join-Path $rootDrive "CitrusTerm-cache\npm"
}

if ([string]::IsNullOrWhiteSpace($TempDir)) {
    $TempDir = Join-Path $rootDrive "CitrusTerm-cache\tmp"
}

if ([string]::IsNullOrWhiteSpace($OutputDir)) {
    $OutputDir = Join-Path $rootDrive ("CitrusTerm-dist\win32-{0}\{1}" -f $Arch, $InstallTarget)
}

Initialize-NodeToolchain -PreferredNodeHome $NodeHome
Initialize-VisualStudioEnvironment
Initialize-InstallStorage -CacheDir $NpmCache -TempPath $TempDir

if ($Bootstrap -or -not (Test-Path $vscodeRoot)) {
    & $bootstrapScript -InstallDependencies:$InstallDependencies -NpmRegistry $NpmRegistry -NpmCache $NpmCache -TempDir $TempDir -NodeHome $NodeHome
}

if (-not (Test-Path $vscodeRoot)) {
    throw "Missing upstream/vscode. Run .\scripts\bootstrap.ps1 first."
}

if ($InstallDependencies -or -not (Test-Path $nodeModulesPath)) {
    & $doctorScript -RequireNativeBuildTools -NpmCache $NpmCache -TempDir $TempDir -NodeHome $NodeHome
    Write-Host "Installing npm dependencies..." -ForegroundColor Cyan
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

New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null

Push-Location $vscodeRoot
try {
    if (-not $SkipCompile) {
        Write-Host "Compiling CitrusTerm sources..." -ForegroundColor Cyan
        Invoke-CheckedCommand -Script { npm run gulp core-ci } -FailureMessage "core-ci failed."

        Write-Host "Building win32 application payload..." -ForegroundColor Cyan
        & npm run gulp ("vscode-win32-{0}-min" -f $Arch)
        if ($LASTEXITCODE -ne 0) {
            $existingProductPath = Join-Path (Get-Win32PackageOutputDir -VscodeRootPath $vscodeRoot -PackageArch $Arch) "resources\app\product.json"
            if (-not (Test-Path $existingProductPath)) {
                throw "win32 payload build failed."
            }

            Write-Host "win32 payload build returned a non-zero exit code, but package output exists. Continuing with repaired output." -ForegroundColor Yellow
        }

        Ensure-Win32Executable -VscodeRootPath $vscodeRoot -PackageArch $Arch
        Ensure-Win32Tools -VscodeRootPath $vscodeRoot -PackageArch $Arch
    }

    Ensure-Win32Executable -VscodeRootPath $vscodeRoot -PackageArch $Arch
    Ensure-Win32Tools -VscodeRootPath $vscodeRoot -PackageArch $Arch

    Write-Host "Building win32 installer..." -ForegroundColor Cyan
    Invoke-CheckedCommand -Script { npm run gulp ("vscode-win32-{0}-{1}-setup" -f $Arch, $InstallTarget) } -FailureMessage "win32 setup build failed."

    $setupRoot = Join-Path $vscodeRoot (".build\win32-{0}\{1}-setup" -f $Arch, $InstallTarget)
    if (-not (Test-Path $setupRoot)) {
        throw "Installer output directory not found: $setupRoot"
    }

    $installerFiles = Get-ChildItem -Path $setupRoot -File
    if (-not $installerFiles) {
        throw "No installer files were produced in $setupRoot"
    }

    foreach ($file in $installerFiles) {
        Copy-Item -Path $file.FullName -Destination (Join-Path $OutputDir $file.Name) -Force
    }
} finally {
    Pop-Location
}

Write-Host "Windows installer is ready." -ForegroundColor Green
Write-Host "Output: $OutputDir" -ForegroundColor Green
