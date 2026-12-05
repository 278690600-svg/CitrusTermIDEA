# Windows Packaging

## Default locations

The packaging wrapper keeps build artifacts on `D:` by default:

- npm cache: `D:\CitrusTerm-cache\npm`
- temp directory: `D:\CitrusTerm-cache\tmp`
- build output: `D:\CitrusTerm-dist`
- source tree: `upstream\vscode` (relative to the repository root)

## Build a user installer

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\package-win.ps1 `
  -Arch x64 `
  -InstallTarget user `
  -NodeHome D:\DevTools\node-v22.22.1-win-x64 `
  -NpmRegistry https://registry.npmjs.org/
```

## Build a system installer

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\package-win.ps1 `
  -Arch x64 `
  -InstallTarget system `
  -NodeHome D:\DevTools\node-v22.22.1-win-x64 `
  -NpmRegistry https://registry.npmjs.org/
```

## Optional proprietary assistant

The open-source repository does not include the CitrusTerm Assistant. If the
prebuilt folders under `upstream\vscode\extensions\open-orange` and the two
bridge folders are present, the packaging step includes them in the payload. If
they are absent, the installer is a shell-only build.

For a private full build, verify the folders before packaging:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\test-openorange-assistant.ps1 -RequireAssistant
```

## Output

Installers are copied to:

- `D:\CitrusTerm-dist\win32-x64\user`
- `D:\CitrusTerm-dist\win32-x64\system`

The installer filename follows the product brand:

- `CitrusTermSetup-x64-user.exe`
- `CitrusTermSetup-x64-system.exe`

## Installer identity

The CitrusTerm branding config uses a fresh set of Windows installer GUIDs.
A machine with an older OpenOrange development build should uninstall that build
before installing CitrusTerm, so the two products do not share an upgrade path.

## Unsigned local builds

Official builds should install the Windows 10/11 SDK and sign the produced
binaries. On a machine without the SDK, the `@vscode/gulp-electron` packaging
step fails while trying to remove the Electron code signature with `signtool`.

For local unsigned builds, `scripts/patch-gulp-electron.mjs` makes that step
optional. The patch is applied automatically by `bootstrap.ps1`,
`package-win.ps1`, and `run-product.ps1`. Re-run it after `npm install` or
`npm ci`, or run it directly:

```powershell
node .\scripts\patch-gulp-electron.mjs --vscode-root .\upstream\vscode
```

The resulting executable and installer are unsigned, so Windows SmartScreen may
show a warning when they are first launched or installed.
