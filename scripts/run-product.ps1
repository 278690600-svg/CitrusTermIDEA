param(
    [ValidateSet("x64", "arm64")]
    [string]$Arch = "x64",
    [switch]$Rebuild,
    [switch]$RequireAssistant,
    [switch]$InstallDependencies,
    [string]$NpmRegistry,
    [string]$NpmCache,
    [string]$TempDir,
    [string]$NodeHome,
    [string]$Locale,
    [string]$PortableRoot,
    [string]$ExtensionsDir,
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$CodeArgs
)

$ErrorActionPreference = "Stop"

function Initialize-BuildSourceVersion {
    param(
        [string]$RepositoryRoot
    )

    if (-not [string]::IsNullOrWhiteSpace($env:BUILD_SOURCEVERSION) -and $env:BUILD_SOURCEVERSION -match '^[0-9a-fA-F]{40}$') {
        return
    }

    $commit = $null
    if (Test-Path (Join-Path $RepositoryRoot ".git")) {
        try {
            $commit = (& git -C $RepositoryRoot rev-parse HEAD 2>$null | Select-Object -First 1).Trim()
        } catch {
            $commit = $null
        }
    }

    if ($commit -notmatch '^[0-9a-fA-F]{40}$') {
        # VS Code's build tasks require a 40-character commit value even when
        # the source tree is a snapshot without Git metadata.
        $commit = '0000000000000000000000000000000000000000'
    }

    $env:BUILD_SOURCEVERSION = $commit
    Write-Host "Using build commit: $commit" -ForegroundColor DarkGray
}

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

function Get-Win32ProductDir {
    param(
        [string]$RootPath,
        [string]$PackageArch
    )

    return Join-Path $RootPath ("upstream\VSCode-win32-{0}" -f $PackageArch)
}

function Ensure-Win32Executable {
    param(
        [string]$VscodeRootPath,
        [string]$ProductDirPath
    )

    $productPath = Join-Path $ProductDirPath "resources\app\product.json"
    if (-not (Test-Path $productPath)) {
        return
    }

    $product = Get-Content $productPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $exePath = Join-Path $ProductDirPath ("{0}.exe" -f $product.nameShort)
    if (Test-Path $exePath) {
        return
    }

    $electronExe = Join-Path $VscodeRootPath "node_modules\electron\dist\electron.exe"
    if (-not (Test-Path $electronExe)) {
        throw "Missing Electron runtime executable: $electronExe"
    }

    Copy-Item $electronExe -Destination $exePath -Force
    Write-Host "Patched missing product executable: $exePath" -ForegroundColor Yellow
}

function Get-DirectoryManifest {
    param(
        [string]$Path,
        [switch]$ExcludeSourceMaps
    )

    if (-not (Test-Path $Path)) {
        return @()
    }

    $normalizedRoot = (Resolve-Path $Path).Path.TrimEnd('\', '/')
    $rootPrefixLength = $normalizedRoot.Length + 1

    return Get-ChildItem -LiteralPath $normalizedRoot -Recurse -File -Force |
        Where-Object { -not $ExcludeSourceMaps -or $_.Extension -ne '.map' } |
        ForEach-Object {
            $relativePath = $_.FullName.Substring($rootPrefixLength).Replace('\', '/')
            "{0}|{1}|{2}" -f $relativePath, $_.Length, $_.LastWriteTimeUtc.Ticks
        } | Sort-Object
}

function Test-DirectoryContentMatches {
    param(
        [string]$SourcePath,
        [string]$DestinationPath,
        [switch]$ExcludeSourceMaps
    )

    if (-not (Test-Path $SourcePath) -or -not (Test-Path $DestinationPath)) {
        return $false
    }

    $sourceManifest = @(Get-DirectoryManifest -Path $SourcePath -ExcludeSourceMaps:$ExcludeSourceMaps)
    $destinationManifest = @(Get-DirectoryManifest -Path $DestinationPath -ExcludeSourceMaps:$ExcludeSourceMaps)

    if ($sourceManifest.Count -ne $destinationManifest.Count) {
        return $false
    }

    for ($index = 0; $index -lt $sourceManifest.Count; $index++) {
        if ($sourceManifest[$index] -ne $destinationManifest[$index]) {
            return $false
        }
    }

    return $true
}

function Remove-ExtensionSourceMaps {
    param(
        [string]$ExtensionPath
    )

    if (-not (Test-Path $ExtensionPath)) {
        return
    }

    $maps = @(Get-ChildItem -LiteralPath $ExtensionPath -Recurse -File -Filter *.map -Force -ErrorAction SilentlyContinue)
    foreach ($map in $maps) {
        Remove-Item -LiteralPath $map.FullName -Force
    }

    if ($maps.Count -gt 0) {
        Write-Host ("Removed {0} source map file(s) from {1}." -f $maps.Count, (Split-Path -Leaf $ExtensionPath)) -ForegroundColor DarkGray
    }
}

function Sync-CustomBuiltInExtensions {
    param(
        [string]$VscodeRootPath,
        [string]$ProductDirPath,
        [switch]$RequireAssistant
    )

    $productExtensionsRoot = Join-Path $ProductDirPath "resources\app\extensions"
    # These folder names map to the optional proprietary assistant, bootstrap,
    # and kernel bridge. Their extension IDs stay unchanged for compatibility.
    $customExtensions = @(
        "open-orange",
        "openorange-assistant-bootstrap",
        "openorange-kernel-bridge"
    )

    New-Item -ItemType Directory -Force -Path $productExtensionsRoot | Out-Null

    foreach ($extensionName in $customExtensions) {
        $sourcePath = Join-Path $VscodeRootPath "extensions\$extensionName"
        $destinationPath = Join-Path $productExtensionsRoot $extensionName

        if (-not (Test-Path $sourcePath)) {
            if ($RequireAssistant) {
                throw "Missing custom built-in extension source: $sourcePath"
            }

            Write-Host "Skipping optional proprietary extension: $extensionName" -ForegroundColor Yellow
            continue
        }

        if (Test-Path $destinationPath) {
            # Keep source maps out of the product payload even when the
            # destination was synced before this stripping step existed.
            Remove-ExtensionSourceMaps -ExtensionPath $destinationPath
        }

        if (Test-DirectoryContentMatches -SourcePath $sourcePath -DestinationPath $destinationPath -ExcludeSourceMaps) {
            Write-Host "Built-in extension already up to date: $extensionName" -ForegroundColor DarkGray
            continue
        }

        if (Test-Path $destinationPath) {
            Remove-Item -LiteralPath $destinationPath -Recurse -Force
        }

        Copy-Item -LiteralPath $sourcePath -Destination $destinationPath -Recurse -Force
        Remove-ExtensionSourceMaps -ExtensionPath $destinationPath
        Write-Host "Synced built-in extension: $extensionName" -ForegroundColor Cyan
    }
}

function Test-HasCliOption {
    param(
        [string[]]$Arguments,
        [string]$OptionName
    )

    foreach ($argument in $Arguments) {
        if ($argument -eq $OptionName -or $argument.StartsWith("$OptionName=")) {
            return $true
        }
    }

    return $false
}

function Test-ProductBuildNeedsRefresh {
    param(
        [string]$VscodeRootPath,
        [string]$ProductDirPath
    )

    $productAppRoot = Join-Path $ProductDirPath "resources\app"

    if (-not (Test-Path $productAppRoot)) {
        Write-Host "Product payload is missing app resources and will be rebuilt." -ForegroundColor Yellow
        return $true
    }

    $filePairs = @(
        @{ Source = (Join-Path $VscodeRootPath "product.json"); Target = (Join-Path $productAppRoot "product.json") }
    )

    foreach ($pair in $filePairs) {
        if (-not (Test-Path $pair.Source)) {
            continue
        }

        if (-not (Test-Path $pair.Target)) {
            Write-Host "Product payload is missing '$($pair.Target)' and will be rebuilt." -ForegroundColor Yellow
            return $true
        }

        $sourceStamp = (Get-Item $pair.Source).LastWriteTimeUtc
        $targetStamp = (Get-Item $pair.Target).LastWriteTimeUtc
        if ($sourceStamp -gt $targetStamp) {
            Write-Host "Product payload is older than '$($pair.Source)' and will be rebuilt." -ForegroundColor Yellow
            return $true
        }
    }

    return $false
}

function Get-LatestDirectoryMatch {
    param(
        [string[]]$SearchRoots,
        [string]$Filter
    )

    $matches = @()
    foreach ($searchRoot in $SearchRoots) {
        if (-not [string]::IsNullOrWhiteSpace($searchRoot) -and (Test-Path $searchRoot)) {
            $matches += Get-ChildItem -Path $searchRoot -Directory -Filter $Filter -ErrorAction SilentlyContinue
        }
    }

    return $matches | Sort-Object LastWriteTime -Descending | Select-Object -First 1
}

function Ensure-ChineseLanguagePack {
    param(
        [string]$TargetExtensionsDir
    )

    New-Item -ItemType Directory -Force -Path $TargetExtensionsDir | Out-Null

    $existing = Get-LatestDirectoryMatch -SearchRoots @($TargetExtensionsDir) -Filter "ms-ceintl.vscode-language-pack-zh-hans*"
    if ($existing) {
        Write-Host "Using Chinese language pack from: $($existing.FullName)" -ForegroundColor Cyan
        return
    }

    $candidateRoots = @(
        (Join-Path $HOME ".citrusterm-dev\extensions"),
        (Join-Path $HOME ".openorange-dev\extensions"),
        (Join-Path $HOME ".vscode\extensions"),
        (Join-Path $HOME ".cursor\extensions"),
        (Join-Path $HOME ".antigravity\extensions")
    )

    $candidate = Get-LatestDirectoryMatch -SearchRoots $candidateRoots -Filter "ms-ceintl.vscode-language-pack-zh-hans*"
    if (-not $candidate) {
        Write-Host "No local Simplified Chinese language pack was found. Product mode will still launch, but the menu may remain English until the pack is installed." -ForegroundColor Yellow
        return
    }

    $destination = Join-Path $TargetExtensionsDir $candidate.Name
    Copy-Item -Path $candidate.FullName -Destination $destination -Recurse -Force
    Write-Host "Copied Chinese language pack to: $destination" -ForegroundColor Cyan
}

function Get-PortableArgvLocale {
    param(
        [string]$PortablePath
    )

    $argvPath = Join-Path $PortablePath "argv.json"
    if (-not (Test-Path $argvPath)) {
        return $null
    }

    try {
        $argvConfig = Get-JsoncObject -Path $argvPath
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

function Set-PortableArgvLocale {
    param(
        [string]$PortablePath,
        [string]$TargetLocale
    )

    $argvPath = Join-Path $PortablePath "argv.json"
    $argvConfig = [ordered]@{}

    if (Test-Path $argvPath) {
        try {
            $existing = Get-JsoncObject -Path $argvPath
            if ($existing) {
                foreach ($property in $existing.PSObject.Properties) {
                    $argvConfig[$property.Name] = $property.Value
                }
            }
        } catch {
        }
    }

    $argvConfig["locale"] = $TargetLocale
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($argvPath, ($argvConfig | ConvertTo-Json -Depth 10), $utf8NoBom)
}

function Get-PortableSettingsPath {
    param(
        [string]$PortablePath
    )

    return Join-Path $PortablePath "user-data\User\settings.json"
}

function Set-PortableUserSetting {
    param(
        [string]$PortablePath,
        [string]$SettingName,
        [object]$SettingValue
    )

    $settingsPath = Get-PortableSettingsPath -PortablePath $PortablePath
    $settingsDir = Split-Path -Parent $settingsPath
    New-Item -ItemType Directory -Force -Path $settingsDir | Out-Null

    $settings = [ordered]@{}
    if (Test-Path $settingsPath) {
        try {
            $existing = Get-JsoncObject -Path $settingsPath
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
    [System.IO.File]::WriteAllText($settingsPath, ($settings | ConvertTo-Json -Depth 20), $utf8NoBom)
}

function Initialize-CitrusTermDefaults {
    param(
        [string]$PortablePath
    )

    Set-PortableUserSetting -PortablePath $PortablePath -SettingName "chat.disableAIFeatures" -SettingValue $true
    Set-PortableUserSetting -PortablePath $PortablePath -SettingName "chat.extensionUnification.enabled" -SettingValue $false
    Set-PortableUserSetting -PortablePath $PortablePath -SettingName "chat.growthNotification.enabled" -SettingValue $false
    Set-PortableUserSetting -PortablePath $PortablePath -SettingName "window.menuBarVisibility" -SettingValue "visible"
}

$root = Split-Path -Parent $PSScriptRoot
$rootDrive = [System.IO.Path]::GetPathRoot($root)
$bootstrapScript = Join-Path $root "scripts\bootstrap.ps1"
$doctorScript = Join-Path $root "scripts\doctor.ps1"
$vscodeRoot = Join-Path $root "upstream\vscode"
$nodeModulesPath = Join-Path $vscodeRoot "node_modules"
$productDir = Get-Win32ProductDir -RootPath $root -PackageArch $Arch

Initialize-BuildSourceVersion -RepositoryRoot $root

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

if ([string]::IsNullOrWhiteSpace($PortableRoot)) {
    $PortableRoot = Join-Path $rootDrive "CitrusTerm-cache\product-test"
}

if ([string]::IsNullOrWhiteSpace($ExtensionsDir)) {
    $ExtensionsDir = Join-Path $PortableRoot "extensions"
}

Initialize-NodeToolchain -PreferredNodeHome $NodeHome
Initialize-VisualStudioEnvironment
Initialize-InstallStorage -CacheDir $NpmCache -TempPath $TempDir

if (-not (Test-Path $vscodeRoot)) {
    & $bootstrapScript -InstallDependencies:$InstallDependencies -NpmRegistry $NpmRegistry -NpmCache $NpmCache -TempDir $TempDir -NodeHome $NodeHome
}

if (-not (Test-Path $vscodeRoot)) {
    throw "Missing upstream/vscode. Run .\scripts\bootstrap.ps1 first."
}

if ($InstallDependencies -or -not (Test-Path $nodeModulesPath)) {
    & $doctorScript -RequireNativeBuildTools -NpmCache $NpmCache -TempDir $TempDir -NodeHome $NodeHome
    Push-Location $vscodeRoot
    try {
        $installArgs = @("install")
        if (-not [string]::IsNullOrWhiteSpace($NpmRegistry)) {
            $installArgs += "--registry=$NpmRegistry"
        }
        if (-not [string]::IsNullOrWhiteSpace($NpmCache)) {
            $installArgs += "--cache=$NpmCache"
        }
        Write-Host "Installing npm dependencies..." -ForegroundColor Cyan
        & npm $installArgs
    } finally {
        Pop-Location
    }
}

node (Join-Path $root "scripts\patch-gulp-electron.mjs") --root $root --vscode-root $vscodeRoot

Push-Location $vscodeRoot
try {
    $needsRebuild = $Rebuild -or -not (Test-Path (Join-Path $productDir "resources\app\product.json")) -or (Test-ProductBuildNeedsRefresh -VscodeRootPath $vscodeRoot -ProductDirPath $productDir)
    if ($needsRebuild) {
        Write-Host "Building local CitrusTerm product payload..." -ForegroundColor Cyan
        Invoke-CheckedCommand -Script { npm run gulp ("vscode-win32-{0}-min" -f $Arch) } -FailureMessage "win32 product payload build failed."
    }

    Ensure-Win32Executable -VscodeRootPath $vscodeRoot -ProductDirPath $productDir
    Sync-CustomBuiltInExtensions -VscodeRootPath $vscodeRoot -ProductDirPath $productDir -RequireAssistant:$RequireAssistant
} finally {
    Pop-Location
}

$productJsonPath = Join-Path $productDir "resources\app\product.json"
if (-not (Test-Path $productJsonPath)) {
    throw "Product payload not found: $productJsonPath"
}

$product = Get-Content $productJsonPath -Raw -Encoding UTF8 | ConvertFrom-Json
$exePath = Join-Path $productDir ("{0}.exe" -f $product.nameShort)
if (-not (Test-Path $exePath)) {
    throw "Product executable not found: $exePath"
}

$kernelBinaryPath = Join-Path $root "native\target\debug\citrusterm-kernel.exe"
if (-not (Test-Path $kernelBinaryPath)) {
    $kernelBinaryPath = Join-Path $root "native\target\release\citrusterm-kernel.exe"
}

$resolvedLocale = $Locale
if ([string]::IsNullOrWhiteSpace($resolvedLocale)) {
    $resolvedLocale = Get-PortableArgvLocale -PortablePath $PortableRoot
}

New-Item -ItemType Directory -Force -Path $PortableRoot | Out-Null
New-Item -ItemType Directory -Force -Path $ExtensionsDir | Out-Null

if (-not [string]::IsNullOrWhiteSpace($Locale)) {
    Set-PortableArgvLocale -PortablePath $PortableRoot -TargetLocale $Locale
}

Initialize-CitrusTermDefaults -PortablePath $PortableRoot

if (-not [string]::IsNullOrWhiteSpace($resolvedLocale) -and $resolvedLocale.ToLowerInvariant().StartsWith("zh")) {
    Ensure-ChineseLanguagePack -TargetExtensionsDir $ExtensionsDir
}

$launchArgs = @()
if (-not (Test-HasCliOption -Arguments $CodeArgs -OptionName "--extensions-dir")) {
    $launchArgs += @("--extensions-dir", $ExtensionsDir)
}
if (-not [string]::IsNullOrWhiteSpace($resolvedLocale) -and -not (Test-HasCliOption -Arguments $CodeArgs -OptionName "--locale")) {
    $launchArgs += "--locale=$resolvedLocale"
}
if ($CodeArgs) {
    $launchArgs += $CodeArgs
}

$previousPortableRoot = $env:VSCODE_PORTABLE
$previousWorkspaceRoot = $env:CITRUSTERM_WORKSPACE_ROOT
$previousLegacyWorkspaceRoot = $env:OPENORANGE_WORKSPACE_ROOT
$previousKernelBinaryPath = $env:CITRUSTERM_KERNEL_BINARY_PATH
$previousLegacyKernelBinaryPath = $env:OPENORANGE_KERNEL_BINARY_PATH
$env:VSCODE_PORTABLE = $PortableRoot
$env:CITRUSTERM_WORKSPACE_ROOT = $root
$env:OPENORANGE_WORKSPACE_ROOT = $root
if (Test-Path $kernelBinaryPath) {
    $env:CITRUSTERM_KERNEL_BINARY_PATH = $kernelBinaryPath
    # Compatibility alias for the prebuilt kernel bridge until it is renamed.
    $env:OPENORANGE_KERNEL_BINARY_PATH = $kernelBinaryPath
}

Write-Host "Launching CitrusTerm product build..." -ForegroundColor Cyan
Write-Host "Portable root: $PortableRoot" -ForegroundColor Cyan
Write-Host "Extensions dir: $ExtensionsDir" -ForegroundColor Cyan
Write-Host "Workspace root: $root" -ForegroundColor Cyan
if (Test-Path $kernelBinaryPath) {
    Write-Host "Rust kernel: $kernelBinaryPath" -ForegroundColor Cyan
}
if (-not [string]::IsNullOrWhiteSpace($resolvedLocale)) {
    Write-Host "Locale: $resolvedLocale" -ForegroundColor Cyan
}

try {
    & $exePath @launchArgs
} finally {
    if ([string]::IsNullOrWhiteSpace($previousPortableRoot)) {
        Remove-Item Env:VSCODE_PORTABLE -ErrorAction SilentlyContinue
    } else {
        $env:VSCODE_PORTABLE = $previousPortableRoot
    }

    if ([string]::IsNullOrWhiteSpace($previousWorkspaceRoot)) {
        Remove-Item Env:CITRUSTERM_WORKSPACE_ROOT -ErrorAction SilentlyContinue
    } else {
        $env:CITRUSTERM_WORKSPACE_ROOT = $previousWorkspaceRoot
    }

    if ([string]::IsNullOrWhiteSpace($previousLegacyWorkspaceRoot)) {
        Remove-Item Env:OPENORANGE_WORKSPACE_ROOT -ErrorAction SilentlyContinue
    } else {
        $env:OPENORANGE_WORKSPACE_ROOT = $previousLegacyWorkspaceRoot
    }

    if ([string]::IsNullOrWhiteSpace($previousKernelBinaryPath)) {
        Remove-Item Env:CITRUSTERM_KERNEL_BINARY_PATH -ErrorAction SilentlyContinue
    } else {
        $env:CITRUSTERM_KERNEL_BINARY_PATH = $previousKernelBinaryPath
    }

    if ([string]::IsNullOrWhiteSpace($previousLegacyKernelBinaryPath)) {
        Remove-Item Env:OPENORANGE_KERNEL_BINARY_PATH -ErrorAction SilentlyContinue
    } else {
        $env:OPENORANGE_KERNEL_BINARY_PATH = $previousLegacyKernelBinaryPath
    }
}
