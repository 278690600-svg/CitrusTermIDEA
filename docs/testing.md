# CitrusTerm Testing

## Quick Check

Run the assistant integration check from the project root:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\test-openorange-assistant.ps1
```

The script skips the assistant-specific checks when the proprietary extension
folders are absent. Use `-RequireAssistant` for a full private build:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\test-openorange-assistant.ps1 -RequireAssistant
```

When the assistant is installed, the check verifies:

1. The packaged assistant exists in the VS Code extensions tree.
2. The bootstrap bridge exists and can reveal the assistant on startup.
3. The Rust kernel bridge extension exists and is wired into the product.
4. The CitrusTerm startup overlay is present in the workbench source and compiled output.
5. Product branding no longer points at the old built-in chat defaults.

## Type Check

The open-source shell should pass the native type check:

```powershell
cd upstream\vscode
npm run compile-check-ts-native
```

## Distribution Check

For a private build that includes the assistant, confirm the product payload has
no source maps before shipping:

```powershell
Get-ChildItem .\upstream\VSCode-win32-x64\resources\app\extensions\open-orange `
  -Recurse -File -Filter *.map
```

The command should return no files. Repeat it for
`openorange-assistant-bootstrap` and `openorange-kernel-bridge`. The packaging
script performs this stripping automatically; the check is a final safety net.

## Manual Smoke Test

After the checks pass, launch the dev build:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\dev.ps1
```

Then verify:

1. The window and startup overlay show **CitrusTerm IDE**.
2. The workbench opens and the editor, explorer, and terminal are usable.
3. If the proprietary assistant is installed, the `OpenOrange` activity bar
   entry appears and the right-side assistant tab opens shortly after startup.
4. If the assistant is installed, `Open OpenOrange Assistant` can reopen the
   tab after it is closed.
5. If the assistant is installed, the assistant sidebar and editor tab both load
   correctly.
6. If the kernel bridge is installed, the kernel commands appear as
   `OpenOrange: ...` until the assistant rename phase.
