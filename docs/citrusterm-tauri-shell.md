# CitrusTerm Tauri Shell

## What it is

`native/citrusterm-tauri-shell` is the first real Tauri host for CitrusTerm.

It is intentionally thin:

- Tauri owns the native window
- the frontend is a light static UI shell
- all workspace-heavy calls go straight into the shared Rust kernel core

## Why this matters

This gives us a migration path away from a large Electron host without pretending the full VS Code workbench is already ported.

The Tauri shell already talks directly to:

- `workspace/snapshot`
- `workspace/indexCached`
- `workspace/listDirectory`
- `search/files`
- `search/text`
- `workspace/context`
- `workspace/watch/status`
- `file/readText`
- `file/writeText`
- `git/status`
- `project/overview`

through `citrusterm-kernel-core`.

## Current workbench features

The shell is no longer only a demo button page.

It now includes:

- a left explorer pane backed by Rust directory listing
- a center editor pane that can open and save text files
- a right project pane for overview, search results, watch state, and raw inspector output

## Current scope

Today this shell is a performance and architecture prototype, not a full VS Code replacement.

It proves three things:

1. The Rust kernel is reusable outside the Electron extension host.
2. A Tauri-native shell can render and call the kernel directly.
3. Future CitrusTerm desktop work can move toward `Tauri shell + Rust kernel` instead of `Electron shell + TypeScript-heavy host`.

## Commands

Check the Tauri shell:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\tauri-check.ps1
```

Run the Tauri shell:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\tauri-dev.ps1
```

## Next migrations

- Move more workspace and git summarization into `citrusterm-kernel-core`
- Reuse `workspace/context` from the assistant integration path
- Replace more Electron-only host responsibilities with Rust or Tauri-native services
- Decide whether to embed a web workbench in Tauri or keep VS Code OSS as a compatibility layer during transition
