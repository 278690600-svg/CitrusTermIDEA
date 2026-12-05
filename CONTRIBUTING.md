# Contributing to CitrusTerm IDE

Thanks for your interest in CitrusTerm IDE. This guide covers the development
setup, the review process, and the expectations for contributions.

## Before you start

- Read the [README](README.md) and the architecture notes in [`docs/`](docs/).
- Search existing issues and pull requests before opening a new one.
- For security issues, follow [SECURITY.md](SECURITY.md) instead of opening a
  public issue.

## Development setup

Requirements:

- Windows 10/11 (the current scripts are PowerShell-first)
- Git
- Node.js 22.x and npm 10+
- PowerShell 5.1+
- Optional: Rust toolchain, Visual Studio 2022 Build Tools with C++, Python 3.11+

Clone and start:

```powershell
git clone https://github.com/278690600-svg/CitrusTermIDEA.git
cd CitrusTermIDEA
powershell -ExecutionPolicy Bypass -File .\scripts\dev.ps1
```

> **Windows path length:** clone into a short path such as
> `C:\src\CitrusTermIDEA`. Some VS Code test snapshots have long file names, and
> deep clone paths can exceed the 260-character Windows limit. If needed, enable
> long paths first with `git config --global core.longpaths true`.

The dev script installs dependencies when needed, prepares the Electron runtime,
and starts the app with `.citrusterm-dev` as the user data directory.

## Source and build outputs

- Workbench source: `upstream/vscode/src`
- Compiled workbench: `upstream/vscode/out`
- Built-in extensions: `upstream/vscode/extensions`
- Rust sources: `native/`

After changing TypeScript under `upstream/vscode/src`, rebuild the workbench:

```powershell
cd upstream\vscode
npm run transpile-client
```

Do not edit files in `upstream/vscode/out` by hand. They are generated.

## Useful commands

| Command | Purpose |
| --- | --- |
| `scripts\dev.ps1` | Launch the dev desktop |
| `scripts\run-product.ps1` | Build and launch the Windows product payload |
| `scripts\package-win.ps1` | Create a Windows package |
| `scripts\kernel-dev.ps1` | Run the Rust kernel |
| `scripts\tauri-dev.ps1` | Run the Tauri shell prototype |
| `scripts\tauri-check.ps1` | Type-check the Tauri shell |
| `scripts\test-openorange-assistant.ps1` | Verify the optional assistant integration; skips when absent |
| `scripts\doctor.ps1` | Check the local toolchain |

## Pull requests

1. Keep changes focused. Split unrelated fixes into separate pull requests.
2. Include a clear description of the problem and the approach.
3. Add or update documentation when behavior changes.
4. Run the relevant build or test command before opening the pull request.
5. Make sure the diff does not include generated files, user data, or local
   caches.

The repository uses tabs for indentation in TypeScript and follows the existing
VS Code coding style. Run `npm run compile-check-ts-native` in
`upstream/vscode` for type checking. Note that the current tree has some known
unused-symbol errors in chat/account files; do not introduce new ones.

## Commit messages

Use short, imperative subject lines, for example:

```text
Fix blank workbench startup under Trusted Types
Add kernel-backed workspace search command
Update Windows packaging notes
```

## Licensing of contributions

By submitting a contribution, you agree that your contribution is licensed
under the MIT License, the same license as this project, unless a file or
directory states otherwise. Do not submit code you cannot license under these
terms.

Third-party components keep their own licenses. See
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Community expectations

Be respectful and constructive. Harassment, personal attacks, and
discriminatory behavior are not acceptable in issues, pull requests, or other
project spaces. Maintainers may remove content or block participants who do not
follow these expectations.

## Questions

Open a discussion or an issue for questions about the codebase. For security
reports, use the private channel described in [SECURITY.md](SECURITY.md).
