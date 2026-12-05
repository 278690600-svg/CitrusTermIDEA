# CitrusTerm Thin Shell Architecture

## Target

CitrusTerm is moving toward a `Tauri or ultra-thin host shell + Rust unified kernel` model.

During the current transition, Electron still exists because VS Code OSS is Electron-native.

The end-state shell should keep only:

- window lifecycle
- menus and commands
- renderer UX
- webviews and editor surface
- extension UI integration

Rust should own:

- workspace graph snapshots
- large-project search orchestration
- durable local state and caches
- file watching aggregation
- background task scheduling
- AI orchestration session state
- process execution and sandbox coordination

## Why this split helps

This architecture improves the pain points that usually show up first in large Electron IDE forks:

- lower Electron main-process CPU spikes
- less duplicated in-memory state across renderer and extension host
- fewer GC pauses from long-lived TypeScript object graphs
- better throughput for large repo scans and project indexing
- more predictable background work under load

## Migration boundaries

Do not try to move everything at once.

The first kernel API surface should stay small:

- `kernel/ping`
- `workspace/snapshot`
- `search/text`
- `state/get`
- `state/put`

The current Electron bridge extension now exercises these paths from inside CitrusTerm:

- `workspace/index`
- `workspace/snapshot`
- `search/text`

The new Tauri shell prototype in `native/citrusterm-tauri-shell` now calls the shared Rust kernel core directly for:

- `workspace/indexCached`
- `search/files`
- `search/text`
- `workspace/context`
- `workspace/watch/status`

After that, add:

- index builds
- symbol graph queries
- git status batching
- AI workflow state

## IPC shape

The CLI kernel in `native/citrusterm-kernel` uses line-delimited JSON over stdio.

The shared logic now lives in `native/citrusterm-kernel-core`, so both the CLI kernel and the Tauri shell use the same Rust implementation.

Each request is:

```json
{"id":"1","method":"kernel/ping","params":{"message":"hello"}}
```

Each response is:

```json
{"id":"1","ok":true,"result":{"message":"hello","kernelVersion":"0.1.0"}}
```

That boundary is intentionally simple so the kernel can later be hosted as:

- a child process from Electron
- a local socket service
- a sandbox broker

without rewriting the service contracts.

## Compatibility note

The prebuilt kernel bridge extension still reads the compatibility settings and
environment variables prefixed with `openorange`. The launch scripts set the
compatibility aliases to the CitrusTerm kernel path until the bridge extension
is rebuilt as part of the assistant rename phase.

## Immediate next migrations

1. Replace more TypeScript-side workspace scans with `citrusterm-kernel-core`.
2. Route assistant context preparation through `workspace/context`.
3. Move AI workflow state and long polling into Rust so the UI becomes mostly event-driven.
4. Keep measuring large-workspace latency as more host logic leaves Electron.
