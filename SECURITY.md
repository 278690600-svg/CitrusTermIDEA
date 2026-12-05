# Security Policy

## Supported versions

Security fixes are applied to the `main` branch and to the latest published
release, when a release exists. Older development snapshots are not supported.

## Reporting a vulnerability

Please do not open a public issue for a security vulnerability.

Preferred channel: use GitHub's private vulnerability reporting for this
repository:

1. Open the repository's **Security** tab.
2. Choose **Report a vulnerability**.
3. Include the details listed below.

If private reporting is not available, contact the maintainers through their
GitHub profile and ask for a private channel. Do not include exploit details in
a public issue.

## What to include

- A description of the issue and its impact
- Affected component (Electron shell, optional CitrusTerm Assistant integration,
  Rust kernel, Tauri shell, build scripts, or packaging)
- Steps to reproduce
- Affected version or commit
- Relevant logs, screenshots, or a minimal proof of concept
- Any suggested fix or mitigation

## Scope

In scope:

- The CitrusTerm desktop shell and its build/run scripts
- The optional CitrusTerm Assistant integration points (the assistant itself is
  distributed separately)
- The Rust kernel and its IPC boundary
- The Tauri shell prototype

Out of scope for this repository:

- Vulnerabilities in upstream VS Code, Electron, Chromium, or third-party npm
  and Rust dependencies. Report those to the upstream project; we will update
  dependencies when fixes are available.
- Issues that require physical access to an unlocked machine or that depend on
  an already-compromised environment.

## Disclosure

We aim to acknowledge reports promptly, investigate, and coordinate a fix and
disclosure timeline with the reporter. Please give us reasonable time to release
a fix before publishing details.

## Safe harbor

We will not pursue legal action against researchers who act in good faith,
avoid privacy violations and data destruction, and give us a reasonable chance
to fix the issue before disclosure.
