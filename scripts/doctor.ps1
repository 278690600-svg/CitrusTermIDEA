param(
    [switch]$RequireNativeBuildTools,
    [string]$NpmCache,
    [string]$TempDir,
    [string]$NodeHome
)

$ErrorActionPreference = "Stop"

if (-not [string]::IsNullOrWhiteSpace($NodeHome) -and (Test-Path (Join-Path $NodeHome "node.exe"))) {
    $env:Path = "$NodeHome;$NodeHome\node_modules\npm\bin;$env:Path"
}

$vswhereInit = Join-Path ${env:ProgramFiles(x86)} "Microsoft Visual Studio\Installer\vswhere.exe"
if (Test-Path $vswhereInit) {
    $detectedVsPath = (& $vswhereInit -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath 2>$null | Select-Object -First 1)
    if (-not [string]::IsNullOrWhiteSpace($detectedVsPath)) {
        $env:vs2022_install = $detectedVsPath
    }
}

function Get-CommandVersion {
    param(
        [string]$Command,
        [string]$Arguments = "--version"
    )

    try {
        $output = & $Command $Arguments 2>$null
        if ($LASTEXITCODE -eq 0 -and $output) {
            return ($output | Select-Object -First 1)
        }
    } catch {
    }

    return $null
}

function Write-CheckLine {
    param(
        [string]$Label,
        [bool]$Passed,
        [string]$Detail
    )

    $status = if ($Passed) { "[OK]" } else { "[MISSING]" }
    $color = if ($Passed) { "Green" } else { "Yellow" }
    Write-Host ("{0} {1}: {2}" -f $status, $Label, $Detail) -ForegroundColor $color
}

function Format-Detail {
    param(
        [object]$Value,
        [string]$Fallback
    )

    if ($null -eq $Value -or [string]::IsNullOrWhiteSpace([string]$Value)) {
        return $Fallback
    }

    return [string]$Value
}

$gitVersion = Get-CommandVersion -Command "git"
$nodeVersion = Get-CommandVersion -Command "node"
$npmVersion = Get-CommandVersion -Command "npm"
$pythonVersion = Get-CommandVersion -Command "python"

$registry = ""
try {
    $registry = (npm config get registry 2>$null | Select-Object -First 1)
} catch {
    $registry = ""
}

$effectiveNpmCache = if (-not [string]::IsNullOrWhiteSpace($NpmCache)) { $NpmCache } else { $env:npm_config_cache }
$effectiveTemp = if (-not [string]::IsNullOrWhiteSpace($TempDir)) { $TempDir } else { $env:TEMP }

$vswhere = Join-Path ${env:ProgramFiles(x86)} "Microsoft Visual Studio\Installer\vswhere.exe"
$vsInstallPath = $null
if (Test-Path $vswhere) {
    try {
        $vsInstallPath = (& $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath 2>$null | Select-Object -First 1)
    } catch {
        $vsInstallPath = $null
    }
}

$clCommand = Get-Command cl.exe -ErrorAction SilentlyContinue
$hasNativeBuildTools = $null -ne $clCommand -or -not [string]::IsNullOrWhiteSpace($vsInstallPath)

Write-CheckLine -Label "git" -Passed ($null -ne $gitVersion) -Detail (Format-Detail -Value $gitVersion -Fallback "not found")
Write-CheckLine -Label "node" -Passed ($null -ne $nodeVersion) -Detail (Format-Detail -Value $nodeVersion -Fallback "not found")
Write-CheckLine -Label "npm" -Passed ($null -ne $npmVersion) -Detail (Format-Detail -Value $npmVersion -Fallback "not found")
Write-CheckLine -Label "python" -Passed ($null -ne $pythonVersion) -Detail (Format-Detail -Value $pythonVersion -Fallback "not found")
Write-CheckLine -Label "npm registry" -Passed (-not [string]::IsNullOrWhiteSpace($registry)) -Detail (Format-Detail -Value $registry -Fallback "unknown")
Write-CheckLine -Label "npm cache path" -Passed (-not [string]::IsNullOrWhiteSpace($effectiveNpmCache)) -Detail (Format-Detail -Value $effectiveNpmCache -Fallback "not set")
Write-CheckLine -Label "TEMP path" -Passed (-not [string]::IsNullOrWhiteSpace($effectiveTemp)) -Detail (Format-Detail -Value $effectiveTemp -Fallback "not set")

if ($hasNativeBuildTools) {
    $nativeDetail = if ($vsInstallPath) { $vsInstallPath } else { $clCommand.Source }
    Write-CheckLine -Label "Visual Studio C++ tools" -Passed $true -Detail $nativeDetail
} else {
    Write-CheckLine -Label "Visual Studio C++ tools" -Passed $false -Detail "Install Visual Studio 2022 Build Tools with Desktop development with C++"
}

if ($RequireNativeBuildTools -and -not $hasNativeBuildTools) {
    throw "Missing Visual Studio C++ build tools. Install Visual Studio 2022 Build Tools with the Desktop development with C++ workload, then rerun the command."
}
