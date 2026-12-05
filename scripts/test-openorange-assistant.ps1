param(
    [switch]$RequireAssistant
)

$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $PSScriptRoot
$assistantRoot = Join-Path $root "upstream\vscode\extensions\open-orange"
$bootstrapRoot = Join-Path $root "upstream\vscode\extensions\openorange-assistant-bootstrap"
$kernelBridgeRoot = Join-Path $root "upstream\vscode\extensions\openorange-kernel-bridge"

$assistantPresent = (Test-Path $assistantRoot) -and (Test-Path $bootstrapRoot) -and (Test-Path $kernelBridgeRoot)
$assistantPartial = (Test-Path $assistantRoot) -or (Test-Path $bootstrapRoot) -or (Test-Path $kernelBridgeRoot)

if (-not $assistantPresent) {
    if ($assistantPartial) {
        throw "The proprietary assistant extensions are only partially installed. Expected all of: $assistantRoot, $bootstrapRoot, $kernelBridgeRoot"
    }

    if ($RequireAssistant) {
        throw "The proprietary assistant extensions are not installed. Place them under upstream\vscode\extensions or omit -RequireAssistant."
    }

    Write-Host "Proprietary assistant extensions are not present; skipping assistant integration checks." -ForegroundColor Yellow
    exit 0
}
$productPath = Join-Path $root "upstream\vscode\product.json"
$electronWorkbenchSource = Join-Path $root "upstream\vscode\src\vs\code\electron-browser\workbench\workbench.ts"
$electronWorkbenchRuntime = Join-Path $root "upstream\vscode\out\vs\code\electron-browser\workbench\workbench.js"
$productElectronWorkbenchRuntime = Join-Path $root "upstream\VSCode-win32-x64\resources\app\out\vs\code\electron-browser\workbench\workbench.js"

function Read-JsonFileUtf8 {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    try {
        return Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json
    } catch {
        throw "Invalid JSON in $Path. $($_.Exception.Message)"
    }
}

function Assert-ContainsValue {
    param(
        [object[]]$Values,
        [string]$Expected,
        [string]$Context
    )

    if (-not ($Values -contains $Expected)) {
        throw "$Context is missing '$Expected'."
    }
}

function Assert-CommandExists {
    param(
        [object]$Manifest,
        [string]$CommandId
    )

    $command = @($Manifest.contributes.commands) | Where-Object { $_.command -eq $CommandId } | Select-Object -First 1
    if (-not $command) {
        throw "$($Manifest.name) is missing command '$CommandId'."
    }
}

function Assert-CommandActivationEvents {
    param(
        [object]$Manifest
    )

    foreach ($command in @($Manifest.contributes.commands)) {
        Assert-ContainsValue -Values @($Manifest.activationEvents) -Expected "onCommand:$($command.command)" -Context "$($Manifest.name) activationEvents"
    }
}

if (-not (Test-Path (Join-Path $assistantRoot "package.json"))) {
    throw "Missing built-in assistant manifest: $assistantRoot"
}

if (-not (Test-Path (Join-Path $assistantRoot "dist\extension.js"))) {
    throw "Missing built-in assistant bundle: $assistantRoot\\dist\\extension.js"
}

if (-not (Test-Path (Join-Path $bootstrapRoot "package.json"))) {
    throw "Missing assistant bootstrap manifest: $bootstrapRoot"
}

if (-not (Test-Path (Join-Path $bootstrapRoot "dist\extension.js"))) {
    throw "Missing assistant bootstrap bundle: $bootstrapRoot\\dist\\extension.js"
}

if (-not (Test-Path (Join-Path $kernelBridgeRoot "package.json"))) {
    throw "Missing kernel bridge manifest: $kernelBridgeRoot"
}

if (-not (Test-Path (Join-Path $kernelBridgeRoot "dist\extension.js"))) {
    throw "Missing kernel bridge bundle: $kernelBridgeRoot\\dist\\extension.js"
}

$assistantManifest = Read-JsonFileUtf8 -Path (Join-Path $assistantRoot "package.json")
$bootstrapManifest = Read-JsonFileUtf8 -Path (Join-Path $bootstrapRoot "package.json")
$kernelBridgeManifest = Read-JsonFileUtf8 -Path (Join-Path $kernelBridgeRoot "package.json")
$product = Read-JsonFileUtf8 -Path $productPath

if ($assistantManifest.name -ne "openorange") {
    throw "Unexpected assistant extension id: $($assistantManifest.name)"
}

if ($assistantManifest.publisher -ne "OpenOrangeLab") {
    throw "Unexpected assistant extension publisher: $($assistantManifest.publisher)"
}

if ($assistantManifest.version -ne "3.53.3") {
    throw "Unexpected assistant extension version: $($assistantManifest.version)"
}

if ($bootstrapManifest.name -ne "openorange-assistant-bootstrap") {
    throw "Unexpected bootstrap extension id: $($bootstrapManifest.name)"
}

if ($kernelBridgeManifest.name -ne "openorange-kernel-bridge") {
    throw "Unexpected kernel bridge extension id: $($kernelBridgeManifest.name)"
}

$assistantExtensionId = "$($assistantManifest.publisher).$($assistantManifest.name)"
$bootstrapBundle = Get-Content -LiteralPath (Join-Path $bootstrapRoot "dist\extension.js") -Raw -Encoding UTF8
if (-not $bootstrapBundle.Contains("const ASSISTANT_EXTENSION_ID = `"$assistantExtensionId`";")) {
    throw "Bootstrap bundle points at the wrong assistant extension id. Expected $assistantExtensionId."
}

if ($bootstrapBundle.Contains("jack-brand.open-orange") -or $bootstrapBundle.Contains("openorange.open-orange")) {
    throw "Bootstrap bundle still references the old assistant extension id."
}

foreach ($electronWorkbenchEntry in @($electronWorkbenchSource, $electronWorkbenchRuntime)) {
    if (-not (Test-Path $electronWorkbenchEntry)) {
        throw "Missing Electron workbench startup file: $electronWorkbenchEntry"
    }

    $electronWorkbenchEntryContent = Get-Content -LiteralPath $electronWorkbenchEntry -Raw -Encoding UTF8
    if (-not $electronWorkbenchEntryContent.Contains("showCitrusTermStartupOverlay")) {
        throw "Electron workbench does not show the CitrusTerm startup overlay early: $electronWorkbenchEntry"
    }

    if (-not $electronWorkbenchEntryContent.Contains("CITRUSTERM_STARTUP_OVERLAY_TIMEOUT")) {
        throw "Electron workbench startup overlay is missing its fallback timeout: $electronWorkbenchEntry"
    }
}

if (Test-Path $productElectronWorkbenchRuntime) {
    $productWorkbenchContent = Get-Content -LiteralPath $productElectronWorkbenchRuntime -Raw -Encoding UTF8
    if (-not ($productWorkbenchContent.Contains("showCitrusTermStartupOverlay") -or $productWorkbenchContent.Contains("citrusterm-startup-overlay"))) {
        Write-Host "Product payload still has the old startup overlay; rebuild it with run-product.ps1 before packaging." -ForegroundColor Yellow
    }
}

Assert-ContainsValue -Values @($assistantManifest.activationEvents) -Expected "onStartupFinished" -Context "assistant activationEvents"
Assert-CommandActivationEvents -Manifest $bootstrapManifest
Assert-CommandActivationEvents -Manifest $kernelBridgeManifest

$startupModeSetting = $bootstrapManifest.contributes.configuration.properties."openorange.assistant.startupMode"
if (-not $startupModeSetting -or $startupModeSetting.default -ne "simple") {
    throw "Bootstrap startup mode should default to simple OpenOrange mode."
}

foreach ($commandId in @(
    "openorange.openInNewTab",
    "openorange.newTask",
    "openorange.focusInput",
    "openorange.acceptInput",
    "openorange.toggleAutoApprove"
)) {
    Assert-CommandExists -Manifest $assistantManifest -CommandId $commandId
}

Assert-CommandExists -Manifest $bootstrapManifest -CommandId "openorange.openFolder"

$activityBarContainer = @($assistantManifest.contributes.viewsContainers.activitybar) | Where-Object { $_.id -eq "openorange-ActivityBar" } | Select-Object -First 1
if (-not $activityBarContainer) {
    throw "Assistant manifest is missing the OpenOrange activity bar container."
}

$assistantViews = $assistantManifest.contributes.views.PSObject.Properties["openorange-ActivityBar"].Value
$sidebarView = @($assistantViews) | Where-Object { $_.id -eq "openorange.SidebarProvider" } | Select-Object -First 1
if (-not $sidebarView) {
    throw "Assistant manifest is missing the OpenOrange sidebar webview."
}

Get-ChildItem -LiteralPath $assistantRoot -Filter "package.nls*.json" -File | ForEach-Object {
    $nls = Read-JsonFileUtf8 -Path $_.FullName
    if ($nls.PSObject.Properties.Name -contains "configuration.title" -and $nls."configuration.title" -ne "OpenOrange") {
        throw "$($_.Name) has unexpected configuration.title: $($nls."configuration.title")"
    }
}

if (-not ($product.PSObject.Properties.Name -contains "defaultChatAgent")) {
    throw "product.json is missing defaultChatAgent."
}

$expectedProductValues = @{
    nameShort = "CitrusTerm"
    nameLong = "CitrusTerm IDE"
    applicationName = "citrusterm"
    dataFolderName = ".citrusterm"
    urlProtocol = "citrusterm"
}

foreach ($entry in $expectedProductValues.GetEnumerator()) {
    if ($product.($entry.Key) -ne $entry.Value) {
        throw "product.json $($entry.Key) should be '$($entry.Value)' but is '$($product.($entry.Key))'."
    }
}

if ($product.PSObject.Properties.Name -contains "trustedExtensionAuthAccess") {
    throw "product.json still contains trustedExtensionAuthAccess."
}

if (-not ($product.defaultChatAgent.chatExtensionId -is [string])) {
    throw "defaultChatAgent.chatExtensionId should be a string."
}

if (-not [string]::IsNullOrWhiteSpace($product.defaultChatAgent.chatExtensionId)) {
    throw "defaultChatAgent.chatExtensionId should stay empty for CitrusTerm."
}

Write-Host "CitrusTerm shell and OpenOrange assistant integration look good." -ForegroundColor Green
Write-Host "Assistant extension: $assistantRoot" -ForegroundColor Green
Write-Host "Assistant extension id: $assistantExtensionId" -ForegroundColor Green
Write-Host "Bootstrap extension: $bootstrapRoot" -ForegroundColor Green
Write-Host "Kernel bridge extension: $kernelBridgeRoot" -ForegroundColor Green
