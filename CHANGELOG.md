# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.1] - 2026-12-29

### Added

- README FAQ covering common questions about minimizing OpenCode to the system
  tray on Windows, background behaviour, updates, uninstall and requirements.
- Prominent download link and total-downloads badge on the README.
- Banner artwork kept as the README header and included in release packages.
- More descriptive release titles.

### Changed

- Repository slimmed down to the files required to install, run and package
  OpenCode Tray. Release packaging now ships only the runtime scripts, hook
  sources, prebuilt hook, fallback icon, README banner, README, LICENSE and
  CHANGELOG (18 files), with no agent guides, tests or scaffold files.

### Removed

- `AGENTS.md`, `.agents/`, `tests/`, `src/styles/`,
  `assets/readme/lifecycle.svg`, `assets/ASSETS.md`, `assets/credits.txt`,
  unused icon copies, `.env.example` and `.gitattributes`.

## [1.0.0] - 2026-12-29

First public release of OpenCode Tray.

### Added

- Close-to-tray behaviour for the OpenCode desktop app on Windows: clicking
  `X`, pressing `Alt+F4`, taskbar close, or OpenCode's own Close Window hides
  the main window instead of quitting, while the process and sessions keep
  running.
- System tray icon with **Open OpenCode**, **Hide OpenCode** and **Quit
  OpenCode**; left click on the tray icon restores and focuses the window.
- Graceful tray Quit: runs OpenCode's normal `app.quit()` path, auto-confirms
  the "keeps running in the background" notice, exits with code 0 and leaves
  no leftover processes.
- Main-window classification through OpenCode's preload bootstrap, so the
  separate Settings window still closes normally.
- Second-instance restore: launching OpenCode again while hidden surfaces the
  existing window instead of starting a duplicate.
- Zero-dependency Node.js (20+) ASAR patcher (`src\asar\`): offset-preserving
  header rewrite, atomic replace, write verification, and a SHA-256-verified
  backup (`resources\app.asar.opencode-tray\original.asar` + `manifest.json`).
- Electron main-process hook (`src\hook\opencode-tray-hook.mjs`, built to
  `dist\opencode-tray-hook.mjs`) with OpenCode's own tray icon and an embedded
  PNG fallback.
- PowerShell 5.1 installer and lifecycle scripts:
  - `scripts\install.ps1` - waits for OpenCode to exit, patches and verifies.
  - `scripts\uninstall.ps1` - restores the original `app.asar` byte-for-byte.
  - `scripts\launch.ps1` - re-applies the hook after OpenCode updates.
  - `scripts\install-shortcut.ps1` - optional self-repairing **OpenCode Tray**
    shortcut (Start Menu or Desktop) using `scripts\launch-hidden.vbs`.
- Release packaging (`scripts\package-release.ps1`) and GitHub workflows for
  CI and tag-triggered releases.

[1.0.1]: https://github.com/devilpixelofficialS/opencode-tray/releases/tag/v1.0.1
[1.0.0]: https://github.com/devilpixelofficialS/opencode-tray/releases/tag/v1.0.0
