# Proprietary Assistant Integration

## Status

The CitrusTerm Assistant is closed source and is **not** part of this
repository. The open-source shell builds and runs without it.

Authorized full-product builds can place the prebuilt extension folders under:

- `upstream/vscode/extensions/open-orange`
- `upstream/vscode/extensions/openorange-assistant-bootstrap`
- `upstream/vscode/extensions/openorange-kernel-bridge`

These paths are ignored by Git. They must not be committed to the public
repository.

## What the assistant provides

The assistant is a prebuilt VS Code extension with its own sidebar and editor
tab webview. It is not a native VS Code `chatParticipant` extension, so it does
not replace the built-in Chat contribution point one-for-one.

The bootstrap extension reveals the assistant on startup by calling the current
`openorange.*` commands. The kernel bridge connects the assistant to the Rust
kernel in `native/`.

## Shell integration

The workbench's chat actions look for the `openorange.openInNewTab` command. If
the proprietary assistant is installed, the command is executed. If it is not
installed, the actions are no-ops, so the open-source shell does not fail when
the assistant is absent.

The shell does not import assistant code. All integration goes through VS Code
commands and extension IDs.

## Product posture

To avoid the old built-in chat defaults conflicting with the assistant:

- `defaultChatAgent` is removed from product branding
- `trustedExtensionAuthAccess` is removed from product branding

The assistant keeps its existing ID, publisher, commands, settings, and webview
during the CitrusTerm shell rebrand. A full assistant rename is a separate
phase.

## Building with the assistant

Place the prebuilt folders listed above, then run:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\run-product.ps1 -RequireAssistant
```

To verify the integration:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\test-openorange-assistant.ps1 -RequireAssistant
```

Without `-RequireAssistant`, both scripts skip the assistant-specific work when
the folders are absent.

## Distribution hygiene

The assistant's JavaScript bundles ship with source maps that embed the original
TypeScript sources. `package-win.ps1` strips every `*.map` file from the
assistant and bridge folders in the product payload before building the
installer, and `run-product.ps1` does the same when syncing the extensions.
Never distribute an installer, payload, or archive that still contains maps
under these folders.

The open-source repository never contains the assistant folders or their source
maps. Keep them out of public commits and public build artifacts.
