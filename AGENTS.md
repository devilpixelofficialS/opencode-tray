# opencode-tray - Agent Guide

> Workspace rules also apply: read the root `AGENTS.md` before starting.

## What this is

Windows "close to system tray" patch for the installed OpenCode desktop app:
closing the main window hides it to the tray; the tray menu reopens or quits
(graceful real quit) the app. The installed Electron app's `app.asar` is patched
in place (with a verified backup) by a zero-dependency Node.js tool, and the
injected Electron main-process hook adds the behaviour.

- **Type:** desktop utility / installer tooling (no web UI)
- **Stack:** Node.js 20+ built-ins only (`src\asar`, `src\hook`), Windows
  PowerShell 5.1+ scripts (`scripts`, `tests`), Electron main-process ESM hook
- **Tested against:** OpenCode Desktop 2.5.1 (Electron 44.9.1) on Windows 11
- **Status:** implemented and verified on a disposable copy of the install

## Non-negotiables

- Keep every file inside this project folder (the patched app lives outside by
  design; all tooling, tests and assets stay here).
- Every asset goes in `assets/` and is recorded in `assets/ASSETS.md`.
- Only licence-safe assets; OpenCode icons here are MIT (see `assets/ASSETS.md`).
- Never commit `.env`, keys, tokens, `node_modules`, or virtual environments.
- Verify before claiming done (see Tests).
- Do not delete or move user work. Do not modify the live OpenCode install from
  inside a running OpenCode session; the install script waits for OpenCode to
  exit and you must run it from a separate PowerShell window.
- Never run the patched app against the real user data in tests; use
  `OPENCODE_DESKTOP_TEST_ROOT` with a disposable copy.

## How it works (and gotchas)

- `NODE_OPTIONS=--require` is ignored by packaged Electron apps, and Electron
  loads `app.asar` before `resources/app`, so the fix patches the asar header:
  add `out/main/opencode-tray-entry.mjs` + `out/main/opencode-tray-hook.mjs`,
  change `package.json` `"main"` to the entry. The entry imports the hook then
  the original `out/main/index.js` (resolved from existing `package.json`).
  The original main file is never modified.
- Electron fuses on `OpenCode.exe` have embedded asar integrity validation
  disabled, so the patched archive loads. If a future fuse enables it, patching
  will stop working.
- Asar offsets are decimal strings relative to the data section (`8 + headerBufSize`).
  `patch-engine.mjs` copies the existing data section verbatim, appends new
  files, and keeps existing offsets valid; it never shifts existing offsets.
  Windows are parsed/serialized in `asar-format.mjs` (asar v4 pickle layout).
- Backup lives at `<app.asar>.opencode-tray\original.asar` + `manifest.json`
  (schema 1: original SHA-256, size, main, version, patched SHA-256, hook SHA-256).
- The hook runs before OpenCode's main module. It classifies windows by reading
  `window.electron.bootstrap` via `webContents.executeJavaScript` (main windows
  have no `kind`; Settings has `kind: "settings"`). `getLastWebPreferences().additionalArguments`
  is empty on `browser-window-created` for these Electron builds, so do not rely
  on it.
- `before-quit` marks `state.quitting = true`; the `close` handler lets windows
  close only then, otherwise hides them. While quitting,
  `dialog.showMessageBox` is monkey-patched to resolve `{response: 0}` (Quit)
  so OpenCode's background notice never shows and quit proceeds gracefully.
  The patch is re-applied/verified on every hook load; it is not persistent
  outside the running process.
- Tray icon: `nativeImage.createFromPath(<app.asar>\resources\icons\icon.ico)`
  works for paths inside asar; the fallback base64 PNG (32px) is inlined into
  `dist\opencode-tray-hook.mjs` by `src\hook\build.mjs`.
- Hook logging: `<userData>\opencode-tray.log` (JSON lines, trimmed over 1 MB).
  Early module-load logs are queued until `app.isReady()` because userData is
  chosen by OpenCode's `index.js` after the hook is imported.
- Tests use opt-in env flags: `OPENCODE_DESKTOP_TEST_ROOT` (official OpenCode
  test mode: isolated userData/sessionData/documents under the root) plus the
  hook's `OPENCODE_TRAY_TEST_CONTROL_DIR` command/result JSON channel. Both are
  inert unless set.
- `OPENCODE_TRAY_DISABLED=1` bypasses the hook; `OPENCODE_TRAY_DEBUG=1` logs
  verbose events.

## Structure

```
opencode-tray/
├─ AGENTS.md
├─ README.md
├─ CHANGELOG.md
├─ LICENSE                Public, no resale (own code + artwork); icons MIT
├─ .env.example
├─ .gitattributes
├─ .gitignore
├─ .github/workflows/     ci.yml + release.yml (tag-triggered packages)
├─ assets/
│  ├─ ASSETS.md
│  ├─ credits.txt
│  ├─ icons/          OpenCode tray icons (MIT, see ASSETS.md)
│  ├─ readme/         banner.svg + lifecycle.svg (generated README artwork)
│  └─ exports/        local release packages (git-ignored)
├─ src/
│  ├─ asar/           asar-format.mjs, patch-engine.mjs, patch.mjs
│  ├─ hook/           opencode-tray-hook.mjs, build.mjs
│  └─ styles/         scaffold tokens.css (unused, no UI)
├─ dist/              generated hook bundle (ignored by git)
├─ scripts/           install.ps1, uninstall.ps1, launch.ps1,
│                     install-shortcut.ps1, package-release.ps1,
│                     launch-hidden.vbs, common.ps1
└─ tests/             e2e.ps1
```

## Commands

Run from the project root (paths with spaces are fine when quoted):

```powershell
# Build the hook bundle (inlines the fallback tray icon)
node .\src\hook\build.mjs

# Patch status (read-only)
node .\src\asar\patch.mjs status

# Apply / restore directly (blocks if OpenCode runs from that install)
node .\src\asar\patch.mjs apply
node .\src\asar\patch.mjs restore

# Install for real (waits for OpenCode to exit; run in a separate PowerShell)
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\install.ps1 -Launch

# Uninstall / optional self-repairing launcher / optional shortcut
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\uninstall.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\launch.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\install-shortcut.ps1

# Build a release package (zip + SHA256SUMS.txt in assets\exports\)
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\package-release.ps1 -Version 1.0.0

# End-to-end test on a disposable copy (~2 minutes, needs ~900 MB free on C:)
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\e2e.ps1
# Faster rerun reusing an existing copy, keeping files for inspection:
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\e2e.ps1 -SkipCopy -KeepFiles
```

PowerShell scripts are ASCII-only on purpose: Windows PowerShell 5.1 reads
UTF-8 files without a BOM as ANSI, so avoid non-ASCII characters in `.ps1` /
`.vbs`.

## Current task

- [x] Confirm scope and stack
- [x] Add required assets and record them
- [x] Implement asar patch engine + CLI
- [x] Implement Electron tray hook + build script
- [x] Implement install / uninstall / launch / shortcut scripts
- [x] Add end-to-end test and verify on a disposable copy
- [x] Update README, AGENTS.md, ASSETS.md, credits.txt, .env.example

Note: the live install has not been patched from this session because OpenCode
is hosting the session. The user runs `scripts\install.ps1` from a separate
PowerShell after quitting OpenCode.

## Skills

Project-local skills live in `.agents/skills/<name>/SKILL.md`.
The reusable workspace library is in `Assets for projects/skills/`.
Copy a skill into this project only when the task needs it.

Useful defaults:

| Need | Skill |
|---|---|
| Create/fill this project | `project-bootstrap` |
| Find, download, optimise assets | `asset-scout` |
| Backend safety | `security`, `scalability` |
| Create a new reusable workflow | `create-skill` |

## Definition of done

- [x] Tooling builds and runs with no npm dependencies.
- [x] Every asset is listed in `assets/ASSETS.md` with a licence.
- [x] `.env.example` lists optional variables with no real values.
- [x] README explains setup, scripts, update behaviour, and asset credits.
- [x] `tests/e2e.ps1` passes end-to-end on a disposable copy.
- [x] No secrets, live-install changes, or stray test processes left behind.
