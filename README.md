# CitrusTerm IDE

CitrusTerm IDE is a VS Code OSS-based AI IDE shell. This repository contains the
open-source Electron/workbench shell, the branding pipeline, the Rust kernel, and
the Tauri prototype. The **CitrusTerm Assistant** is proprietary and is
distributed separately; it is not part of this repository.

> Status: early development. The layout, APIs, and build scripts may change.

## Highlights

- **VS Code-compatible workbench** — Electron host with the familiar editor,
  explorer, terminal, and extension model.
- **Optional proprietary assistant** — the CitrusTerm Assistant can be added
  locally as a prebuilt extension for authorized full-product builds.
- **Rust kernel** — optional local services for workspace indexing, file and
  text search, snapshots, and recursive file watching.
- **Tauri prototype** — a lightweight shell that talks directly to Rust and
  explores the next host architecture.
- **Branding pipeline** — product metadata, icons, and assets are generated
  from the `branding/` directory.

## Repository layout

| Path | Description |
| --- | --- |
| `upstream/vscode` | VS Code OSS source tree and Electron product shell |
| `upstream/vscode/src` | TypeScript workbench and Electron sources |
| `upstream/vscode/out` | Compiled workbench output loaded at runtime |
| `upstream/vscode/extensions` | Built-in open-source extensions |
| `native/citrusterm-kernel` | Rust kernel CLI and JSON-RPC boundary |
| `native/citrusterm-kernel-core` | Shared Rust kernel logic |
| `native/citrusterm-tauri-shell` | Tauri thin-shell prototype |
| `branding` | Product naming, identifiers, and generated icons |
| `scripts` | Bootstrap, build, run, packaging, and verification scripts |
| `docs` | Architecture, testing, and packaging notes |

The proprietary assistant extensions are intentionally absent. See
[Proprietary assistant](#proprietary-assistant).

## Requirements

- Windows 10/11. The current build and launch scripts are PowerShell-first.
- Git.
- Node.js 22.x (tested with 22.22.1) and npm 10+.
- PowerShell 5.1+.
- Optional: Rust toolchain for the kernel and Tauri shell.
- Optional: Visual Studio 2022 Build Tools with the C++ workload for native npm
  dependencies.
- Optional: Python 3.11+ for branding asset generation.
- About 10 GB of free disk space for dependencies, Electron, and build outputs.

## Quick start

```powershell
git clone https://github.com/278690600-svg/CitrusTermIDEA.git
cd CitrusTermIDEA
powershell -ExecutionPolicy Bypass -File .\scripts\dev.ps1
```

> **Windows path length:** clone into a short path such as
> `C:\src\CitrusTermIDEA`. Some VS Code test snapshots have long file names, and
> deep clone paths can exceed the 260-character Windows limit. If needed,
> enable long paths before cloning:
>
> ```powershell
> git config --global core.longpaths true
> ```

`scripts\dev.ps1` will:

- use `D:\DevTools\node-v22.22.1-win-x64` when it exists, otherwise `node` from
  `PATH`;
- install npm dependencies in `upstream/vscode` when `node_modules` is missing;
- prepare the Electron runtime under `upstream/vscode\.build\electron`;
- launch the dev desktop with `.citrusterm-dev` as the user data directory.

The shell runs without the proprietary assistant. The assistant-specific chat
actions become no-ops when the assistant command is not registered.

## Proprietary assistant

The CitrusTerm Assistant is closed source and is not distributed through this
repository. Authorized builds can place the prebuilt extension folders under:

```text
upstream/vscode/extensions/open-orange
upstream/vscode/extensions/openorange-assistant-bootstrap
upstream/vscode/extensions/openorange-kernel-bridge
```

These paths are ignored by Git. Do not commit them.

For a full private build that requires the assistant:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\run-product.ps1 -RequireAssistant
```

The open-source shell build omits `-RequireAssistant`; missing assistant
extensions are skipped with a warning.

The assistant still uses its existing `openorange.*` extension ID, command IDs,
and settings in this phase. A full assistant rename is a separate project.

## Development workflow

The dev desktop loads compiled files, not TypeScript sources directly:

```text
upstream\vscode\src  ->  npm run transpile-client  ->  upstream\vscode\out
```

After changing TypeScript under `upstream/vscode/src`, rebuild the workbench:

```powershell
cd upstream\vscode
npm run transpile-client
```

Key runtime locations:

- Electron runtime: `upstream/vscode/.build/electron`
- Workbench entry: `upstream/vscode/out/main.js`
- Workbench UI: `upstream/vscode/out/vs/code/electron-browser/workbench/workbench.js`
- User data: `.citrusterm-dev`
- Dev extensions: `.citrusterm-dev/extensions`

## Commands

| Command | Purpose |
| --- | --- |
| `powershell -ExecutionPolicy Bypass -File .\scripts\dev.ps1` | Launch the dev desktop |
| `powershell -ExecutionPolicy Bypass -File .\scripts\run-product.ps1` | Build and launch the Windows product payload |
| `powershell -ExecutionPolicy Bypass -File .\scripts\package-win.ps1` | Create a Windows package |
| `powershell -ExecutionPolicy Bypass -File .\scripts\bootstrap.ps1 -InstallDependencies` | Clone a fresh VS Code OSS tree and install dependencies |
| `powershell -ExecutionPolicy Bypass -File .\scripts\doctor.ps1` | Check the local toolchain |
| `powershell -ExecutionPolicy Bypass -File .\scripts\kernel-dev.ps1` | Run the Rust kernel |
| `powershell -ExecutionPolicy Bypass -File .\scripts\tauri-check.ps1` | Type-check the Tauri shell |
| `powershell -ExecutionPolicy Bypass -File .\scripts\tauri-dev.ps1` | Run the Tauri shell prototype |
| `powershell -ExecutionPolicy Bypass -File .\scripts\test-openorange-assistant.ps1` | Verify the optional assistant integration; skips when absent. Add `-RequireAssistant` to fail instead. |
| `python .\scripts\generate-citrusterm-assets.py` | Regenerate branding icons |
| `node .\scripts\apply-branding.mjs --config .\branding\citrusterm.json` | Apply product branding |
| `cd upstream\vscode; npm run transpile-client` | Rebuild the workbench output |
| `cd upstream\vscode; npm run compile-check-ts-native` | Type-check the workbench sources |

## Packaging

Windows packaging uses the native VS Code OSS path:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\package-win.ps1
```

See [`docs/windows-packaging.md`](docs/windows-packaging.md) for details and
[`docs/testing.md`](docs/testing.md) for verification steps.

If the proprietary assistant folders are present, the packaging step includes
them. If they are absent, the result is a shell-only installer. The proprietary
assistant is not redistributed by this repository.

## Architecture

The current architecture has four layers:

1. Electron and the VS Code OSS workbench as the compatibility host.
2. An optional proprietary assistant as the full-product AI surface.
3. A Rust kernel for heavy local services behind a narrow JSON-RPC boundary.
4. A Tauri thin-shell prototype for the next host architecture.

More detail:

- [`docs/ai-ide-architecture.md`](docs/ai-ide-architecture.md)
- [`docs/assistant-integration.md`](docs/assistant-integration.md)
- [`docs/citrusterm-shell-architecture.md`](docs/citrusterm-shell-architecture.md)
- [`docs/citrusterm-tauri-shell.md`](docs/citrusterm-tauri-shell.md)

## Troubleshooting

### The window opens but stays blank

The workbench document enables Trusted Types. Custom workbench DOM code must
not assign `innerHTML`; build nodes with `document.createElement` and
`textContent` instead. Also make sure `out` is up to date:

```powershell
cd upstream\vscode
npm run transpile-client
```

### Electron fails to start

- Make sure `upstream\vscode\node_modules\electron\dist\electron.exe` exists.
- Rerun `scripts\dev.ps1`; it copies missing runtime files from the Electron
  package into `.build\electron`.
- The GPU fallback flags in `scripts\dev.ps1` are required on some Windows
  machines. Keep them unless you have verified a different configuration.

### The Rust kernel is not found

The optional kernel bridge reads the compatibility setting
`openorange.kernel.binaryPath` and the compatibility environment variables
`OPENORANGE_KERNEL_BINARY_PATH` / `OPENORANGE_WORKSPACE_ROOT`. The launch
scripts set these to the CitrusTerm binary automatically when the bridge is
installed.

If you start the app manually and have the bridge installed, set
`openorange.kernel.binaryPath` in settings, or set
`OPENORANGE_KERNEL_BINARY_PATH` to
`native\target\debug\citrusterm-kernel.exe`. The kernel is optional; the IDE
runs without it.

### Type checking reports errors

Run the workbench type check directly:

```powershell
cd upstream\vscode
npm run compile-check-ts-native
```

Fix new errors instead of suppressing them; the public build is expected to
pass this check.

## Contributing

See [`CONTRIBUTING.md`](CONTRIBUTING.md). Security reports should follow
[`SECURITY.md`](SECURITY.md).

## License

Original code in this repository is licensed under the MIT License. See
[`LICENSE`](LICENSE).

This project includes third-party components under their own licenses:

- VS Code OSS — MIT, Copyright (c) 2015 - present Microsoft Corporation.

The proprietary CitrusTerm Assistant is not included in this repository. If you
add it locally, its own license terms apply; the packaged OpenOrange assistant
uses the Apache License 2.0.

See [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md) for the full summary and
the locations of the complete license texts.

CitrusTerm IDE is an independent project and is not affiliated with or endorsed
by Microsoft. "Visual Studio Code" and related marks are trademarks of Microsoft
Corporation.
