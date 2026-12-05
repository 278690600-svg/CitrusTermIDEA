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

### Source map stripping

The assistant's JavaScript bundles ship with source maps that embed the original
TypeScript sources. `package-win.ps1` removes every `*.map` file from the
assistant and bridge folders in the product payload before the installer is
built. The step also runs with `-SkipCompile`, so reusing an existing payload
cannot leak maps into a new installer. `run-product.ps1` applies the same rule
when it syncs the optional extensions into the product directory.

Do not distribute an installer or product payload that still contains maps under
`resources\app\extensions\open-orange` or the two bridge extension folders.

The packaging script also sets `BUILD_SOURCEVERSION` from the current Git commit.
If the source tree is a snapshot without Git metadata, it falls back to a zero
hash so the Inno Setup task can still run.

The packaged app keeps the upstream `LICENSE.txt` and `ThirdPartyNotices.txt`
and adds `LICENSE-CITRUSTERM.txt` plus `THIRD_PARTY_NOTICES.md` at
`resources\app`.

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
