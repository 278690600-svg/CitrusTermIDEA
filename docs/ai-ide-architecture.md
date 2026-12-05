# CitrusTerm AI IDE Architecture

## Goal

Build CitrusTerm as a VS Code OSS based AI IDE with four layers:

1. Electron + VS Code OSS as the renderer shell.
2. A Rust kernel process for heavy local services and durable runtime state.
3. An optional, proprietary CitrusTerm Assistant surface based on the packaged OpenOrange VSIX, plus a small startup bridge. It is distributed separately and is not part of this repository.
4. External AI backends:
   - LangGraph for orchestration and workflow routing
   - OpenHands for sandboxed execution and code changes

## Full private product flow

When the proprietary assistant is installed, the product-facing flow is:

1. User works inside the CitrusTerm Assistant UI.
2. The assistant handles the primary task loop and code actions.
3. Rust services progressively take over heavier local execution paths underneath that UI.
4. LangGraph and OpenHands remain optional backend orchestration layers where needed.

The open-source shell omits the assistant and can still run the workbench, the
Rust kernel, and the Tauri prototype independently.

## Thin-shell migration path

The migration path is incremental rather than a one-shot rewrite:

1. Move high-CPU background work behind a Rust JSON-RPC boundary.
2. Keep Monaco, workbench layout, commands, and extension UX in TypeScript.
3. Shift long-lived state and caches out of Electron into the Rust kernel.
4. Replace the noisiest Node hotspots first: search batching, workspace graphing, indexing, and AI task state.

This gives us a much faster path to better responsiveness on large projects without trying to replace the whole VS Code renderer.

## Proprietary assistant posture

The CitrusTerm Assistant is closed source and is not included in this
repository. The supplied VSIX is not a native VS Code `chatParticipant`
extension; it contributes its own sidebar and tab panel.

When the assistant is installed locally, the shell:

- removes `defaultChatAgent` from product branding
- removes `trustedExtensionAuthAccess` from product branding
- lets the bootstrap extension open `openorange.openInNewTab` into the editor
  after startup

The shell's chat actions check for the `openorange.openInNewTab` command before
executing it. If the assistant is absent, the actions are no-ops and the
open-source workbench continues to run.

The assistant keeps its existing ID, command IDs, and settings with the
`openorange.*` prefix until the assistant rename phase.

## Packaging

Windows packaging continues to use the native VS Code OSS path:

- source compile via `gulp core-ci`
- win32 app payload via `gulp vscode-win32-<arch>-min`
- installer via `gulp vscode-win32-<arch>-<target>-setup`

The wrapper script `scripts/package-win.ps1` keeps all caches and outputs on `D:` by default.
