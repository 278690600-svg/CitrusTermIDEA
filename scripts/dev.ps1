param(
    [switch]$Bootstrap,
    [switch]$InstallDependencies,
    [string]$NpmRegistry,
    [string]$NpmCache,
    [string]$TempDir,
    [string]$NodeHome,
    [string]$DevDataDir,
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$CodeArgs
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

function Ensure-ElectronBinary {
    param(
        [string]$VscodeRoot
    )

    $product = Get-Content (Join-Path $VscodeRoot "product.json") -Raw -Encoding UTF8 | ConvertFrom-Json
    $electronBuildDir = Join-Path $VscodeRoot ".build\electron"
    $targetExe = Join-Path $electronBuildDir ("{0}.exe" -f $product.nameShort)

    $distDir = Join-Path $VscodeRoot "node_modules\electron\dist"
    $distExe = Join-Path $distDir "electron.exe"

    if (-not (Test-Path $distExe)) {
        throw "Missing Electron binary in node_modules\electron\dist."
    }

    New-Item -ItemType Directory -Force -Path $electronBuildDir | Out-Null
    Get-ChildItem -LiteralPath $distDir -Force | ForEach-Object {
        if ($_.Name -eq "electron.exe") {
            return
        }

        $destinationPath = Join-Path $electronBuildDir $_.Name
        if (-not (Test-Path $destinationPath)) {
            Copy-Item -LiteralPath $_.FullName -Destination $destinationPath -Recurse -Force
        }
    }

    if (-not (Test-Path $targetExe)) {
        Copy-Item -LiteralPath $distExe -Destination $targetExe -Force
    }

    Write-Host "Prepared Electron runtime: $targetExe" -ForegroundColor Cyan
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

function Get-ConfiguredLocale {
    param(
        [string]$ArgvConfigPath
    )

    if (-not (Test-Path $ArgvConfigPath)) {
        return $null
    }

    try {
        $argvConfig = Get-Content $ArgvConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($argvConfig.locale -is [string] -and -not [string]::IsNullOrWhiteSpace($argvConfig.locale)) {
            return $argvConfig.locale.ToLowerInvariant()
        }
    } catch {
    }

    return $null
}

function Get-JsoncObject {
    param(
        [string]$Path
    )

    $raw = Get-Content $Path -Raw -Encoding UTF8
    $normalized = [System.Text.RegularExpressions.Regex]::Replace($raw, "(?m)^\s*//.*$", "")
    $normalized = [System.Text.RegularExpressions.Regex]::Replace($normalized, "(?m)([^:])//.*$", '$1')
    $normalized = [System.Text.RegularExpressions.Regex]::Replace($normalized, ",\s*([}\]])", '$1')
    return $normalized | ConvertFrom-Json
}

function Set-JsonFileValue {
    param(
        [string]$Path,
        [string]$SettingName,
        [object]$SettingValue
    )

    $settingsDir = Split-Path -Parent $Path
    [System.IO.Directory]::CreateDirectory($settingsDir) | Out-Null

    $settings = [ordered]@{}
    if (Test-Path $Path) {
        try {
            $existing = Get-JsoncObject -Path $Path
            if ($existing) {
                foreach ($property in $existing.PSObject.Properties) {
                    $settings[$property.Name] = $property.Value
                }
            }
        } catch {
        }
    }

    $settings[$SettingName] = $SettingValue
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, ($settings | ConvertTo-Json -Depth 20), $utf8NoBom)
}

function Initialize-CitrusTermDevDefaults {
    param(
        [string]$DevRoot
    )

    $devRoot = $DevRoot
    $settingsPath = Join-Path $devRoot "User\settings.json"
    Set-JsonFileValue -Path $settingsPath -SettingName "chat.disableAIFeatures" -SettingValue $true
    Set-JsonFileValue -Path $settingsPath -SettingName "chat.extensionUnification.enabled" -SettingValue $false
    Set-JsonFileValue -Path $settingsPath -SettingName "chat.growthNotification.enabled" -SettingValue $false
    Set-JsonFileValue -Path $settingsPath -SettingName "window.menuBarVisibility" -SettingValue "visible"
}

$root = Split-Path -Parent $PSScriptRoot
$rootDrive = [System.IO.Path]::GetPathRoot($root)
$bootstrapScript = Join-Path $root "scripts\bootstrap.ps1"
$doctorScript = Join-Path $root "scripts\doctor.ps1"
$vscodeRoot = Join-Path $root "upstream\vscode"
$nodeModulesPath = Join-Path $vscodeRoot "node_modules"
$defaultDevDataDir = Join-Path $root ".citrusterm-dev"

if ([string]::IsNullOrWhiteSpace($DevDataDir)) {
    $DevDataDir = $env:CITRUSTERM_DEV_DATA_DIR
}

if ([string]::IsNullOrWhiteSpace($DevDataDir)) {
    $DevDataDir = $env:OPENORANGE_DEV_DATA_DIR
}

if ([string]::IsNullOrWhiteSpace($DevDataDir)) {
    $DevDataDir = $defaultDevDataDir
}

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

if ($Bootstrap -or -not (Test-Path $vscodeRoot)) {
    & $bootstrapScript -InstallDependencies:$InstallDependencies -NpmRegistry $NpmRegistry -NpmCache $NpmCache -TempDir $TempDir -NodeHome $NodeHome
}

if (-not (Test-Path $vscodeRoot)) {
    throw "Missing upstream/vscode. Run .\scripts\bootstrap.ps1 first."
}

if ($InstallDependencies -or -not (Test-Path $nodeModulesPath)) {
    Initialize-InstallStorage -CacheDir $NpmCache -TempPath $TempDir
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

Write-Host "Launching CitrusTerm IDE dev build..." -ForegroundColor Cyan
Push-Location $vscodeRoot
try {
    [System.IO.Directory]::CreateDirectory($DevDataDir) | Out-Null
    [System.IO.Directory]::CreateDirectory((Join-Path $DevDataDir "User")) | Out-Null
    [System.IO.Directory]::CreateDirectory((Join-Path $DevDataDir "extensions")) | Out-Null
    Initialize-CitrusTermDevDefaults -DevRoot $DevDataDir

    $argvLocale = Get-ConfiguredLocale -ArgvConfigPath (Join-Path $DevDataDir "argv.json")
    if (-not [string]::IsNullOrWhiteSpace($argvLocale) -and -not $argvLocale.StartsWith("en")) {
        Write-Host "Source-mode dev builds do not fully localize the core UI. Use .\\scripts\\run-product.ps1 -Locale $argvLocale to verify translated menus and welcome screens." -ForegroundColor Yellow
    }

    $product = Get-Content .\product.json -Raw -Encoding UTF8 | ConvertFrom-Json
    $exePath = Join-Path $vscodeRoot (".build\electron\{0}.exe" -f $product.nameShort)

    if (Test-Path $exePath) {
        Write-Host "Skipping prelaunch; Electron runtime already exists: $exePath" -ForegroundColor Yellow
    } else {
        Write-Host "Running prelaunch..." -ForegroundColor Cyan
        & node .\build\lib\preLaunch.ts
    }

    Ensure-ElectronBinary -VscodeRoot $vscodeRoot

    $appRoot = (Resolve-Path $vscodeRoot).Path
    $userDataDir = $DevDataDir
    $extensionsDir = Join-Path $userDataDir "extensions"

    $launchArgs = @(
        $appRoot,
        "--user-data-dir=$userDataDir",
        "--extensions-dir=$extensionsDir",
        "--disable-gpu",
        "--disable-gpu-compositing",
        "--disable-gpu-rasterization",
        "--disable-gpu-sandbox",
        "--in-process-gpu",
        "--disable-chromium-sandbox"
    )

    if (-not ($CodeArgs -contains "--extensionTestsPath")) {
        $launchArgs += "--disable-extension=vscode.vscode-api-tests"
    }

    if ($CodeArgs) {
        $launchArgs += $CodeArgs
    }

    $kernelBinaryPath = Join-Path $root "native\target\debug\citrusterm-kernel.exe"
    if (-not (Test-Path $kernelBinaryPath)) {
        $kernelBinaryPath = Join-Path $root "native\target\release\citrusterm-kernel.exe"
    }

    $env:NODE_ENV = "development"
    $env:VSCODE_DEV = "1"
    $env:VSCODE_CLI = "1"
    $env:ELECTRON_ENABLE_LOGGING = "1"
    $env:ELECTRON_ENABLE_STACK_DUMPING = "1"
    $env:CITRUSTERM_WORKSPACE_ROOT = $root
    $env:OPENORANGE_WORKSPACE_ROOT = $root
    if (Test-Path $kernelBinaryPath) {
        $env:CITRUSTERM_KERNEL_BINARY_PATH = $kernelBinaryPath
        # Compatibility alias for the prebuilt kernel bridge until it is renamed.
        $env:OPENORANGE_KERNEL_BINARY_PATH = $kernelBinaryPath
    }

    & $exePath @launchArgs
} finally {
    Pop-Location
}
