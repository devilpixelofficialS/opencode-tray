<div align="center">
  <img src="assets/readme/banner.svg" alt="opencode / tray - Close to the system tray. Not to the void." width="100%">
</div>

<div align="center">
  <a href="#quickstart">Quickstart</a> &nbsp;·&nbsp;
  <a href="#what-is-this">What is this?</a> &nbsp;·&nbsp;
  <a href="#how-it-works">How it works</a> &nbsp;·&nbsp;
  <a href="#scripts">Scripts</a> &nbsp;·&nbsp;
  <a href="#releases">Releases</a> &nbsp;·&nbsp;
  <a href="#faq">FAQ</a> &nbsp;·&nbsp;
  <a href="#uninstall">Uninstall</a>
</div>

<br>

<div align="center">
  <img alt="OpenCode Desktop 2.5.1" src="https://img.shields.io/badge/OpenCode%20Desktop-2.5.1-ff5c5c?style=flat-square">
  <img alt="Electron 44.9.1" src="https://img.shields.io/badge/Electron-44.9.1-47848F?style=flat-square">
  <img alt="Windows 10 / 11" src="https://img.shields.io/badge/Windows-10%20%2F%2011-0078D6?style=flat-square">
  <img alt="Zero npm dependencies" src="https://img.shields.io/badge/Dependencies-0-brightgreen?style=flat-square">
  <img alt="License: Public (no resale)" src="https://img.shields.io/badge/License-Public%20%28no%20resale%29-ffb84d?style=flat-square">
  <a href="https://github.com/devilpixelofficialS/opencode-tray/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/devilpixelofficialS/opencode-tray?style=flat-square"></a>
  <img alt="Total downloads" src="https://img.shields.io/github/downloads/devilpixelofficialS/opencode-tray/total?style=flat-square&color=ff5c5c">
  <img alt="GitHub stars" src="https://img.shields.io/github/stars/devilpixelofficialS/opencode-tray?style=flat-square&color=ffb84d">
</div>

<br>

A close-to-tray patch for the **[OpenCode desktop app](https://opencode.ai)** on Windows. Clicking the window's **X** hides OpenCode in the system tray instead of quitting — the process, sessions and background services keep running. The tray icon brings the window back, and **Quit OpenCode** is the real, graceful exit.

Built for **Windows 11** · tested against **OpenCode Desktop 2.5.1** (Electron 44.9.1) · **zero runtime dependencies**

<div align="center">
  <a href="https://github.com/devilpixelofficialS/opencode-tray/releases/latest"><b>Download the latest release</b></a> &nbsp;·&nbsp;
  <a href="#quickstart">Quickstart</a> &nbsp;·&nbsp;
  <a href="#faq">FAQ</a>
</div>

<div align="center">
  <sub>Maintained by <a href="https://github.com/devilpixelofficialS">devilpixelofficialS</a> · Unofficial companion to OpenCode</sub>
</div>

---

## What is this?

`opencode-tray` is a small, self-contained Windows installer that gives the installed OpenCode desktop app a proper system-tray lifecycle. There is nothing to keep running in the background: it patches OpenCode's own `app.asar` (with a verified backup) and injects a small Electron main-process hook that loads before OpenCode's code.

**Six behaviours, no external services:**

- **Close to tray** — clicking **X**, pressing `Alt+F4`, closing from the taskbar, or OpenCode's own *Close Window* action hides the main window instead of quitting. The process, sessions and background services stay alive.
- **Tray controls** — the tray icon reopens and focuses the window on left click or via **Open OpenCode**; the menu also offers **Hide OpenCode** and **Quit OpenCode**.
- **Graceful quit** — **Quit OpenCode** calls OpenCode's normal quit path (`app.quit()`), auto-confirms the "keeps running in the background" notice, exits with code 0 and leaves no stray processes.
- **Settings untouched** — the separate Settings window is recognised through OpenCode's preload bootstrap (`kind: "settings"`) and closes normally.
- **Relaunch restores** — starting OpenCode again while it is hidden surfaces the existing window instead of spawning a duplicate.
- **Reversible by design** — the original `app.asar` is backed up next to itself and SHA-256-checked; restoring puts the app back byte-for-byte.

---

## Quickstart

**Requirements**

- Windows 10 / 11
- OpenCode desktop installed in the default location (`%LOCALAPPDATA%\Programs\ai.opencode.desktop`) or passed with `-InstallDir`
- [Node.js](https://nodejs.org) 20+ on `PATH` (builds the hook during install; the patched app has no runtime dependency)
- Windows PowerShell 5.1+ (built into Windows)

No npm packages, API keys, or `.env` values are required.

> **Run the installer from a separate PowerShell window**, not from a terminal inside OpenCode. Patching needs `resources\app.asar` unlocked, and quitting OpenCode also closes any in-app terminal.

### Option A — Download the release (no git needed)

Grab the latest package from **[Releases](https://github.com/devilpixelofficialS/opencode-tray/releases/latest)**: `opencode-tray-v1.0.0.zip` (complete tool) and `SHA256SUMS.txt` (checksum). Then:

```powershell
# Optional: verify the download against SHA256SUMS.txt first
$expected = (Get-Content .\SHA256SUMS.txt) -split '\s+' | Select-Object -First 1
(Get-FileHash .\opencode-tray-v1.0.0.zip -Algorithm SHA256).Hash.ToLowerInvariant() -eq $expected
# True

Expand-Archive .\opencode-tray-v1.0.0.zip -DestinationPath .
cd .\opencode-tray-1.0.0
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\install.ps1 -Launch
```

### Option B — Clone and install

```powershell
git clone https://github.com/devilpixelofficialS/opencode-tray.git
cd opencode-tray
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\install.ps1 -Launch
```

### Option C — OpenCode is still open

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\install.ps1
```

Works from either the release folder or a clone. The script waits up to 5 minutes while you quit OpenCode completely (tray → **Quit OpenCode**, or the app's normal exit), then builds the hook, backs up `app.asar`, patches, verifies and exits. Add `-Launch` to start OpenCode again as soon as the patch is verified.

### Option D — Self-repairing shortcut (optional)

```powershell
# Start Menu shortcut named "OpenCode Tray"
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\install-shortcut.ps1

# or put it on the Desktop
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\install-shortcut.ps1 -Location Desktop
```

The shortcut launches OpenCode through `scripts\launch.ps1` without a console window and automatically re-applies the tray hook if an OpenCode update replaced `app.asar`.

### After install

Start OpenCode normally — existing Start Menu, taskbar and desktop shortcuts all use the patched install. Then:

| You do this | OpenCode does this |
|---|---|
| Click **X** / `Alt+F4` / taskbar close | Main window hides; tray icon stays; process keeps running |
| Click the tray icon (or **Open OpenCode**) | Window restores, un-minimises and focuses |
| Choose **Hide OpenCode** | Main window hides; the item disables itself while hidden |
| Choose **Quit OpenCode** | Graceful `app.quit()`; exit code 0; no leftover processes |
| Close the Settings window | Closes normally — it is not intercepted |
| Launch OpenCode again while hidden | Existing process restores its hidden window |

---

## How it works

Packaged Electron apps ignore `NODE_OPTIONS=--require`, and Electron loads `resources\app.asar` before any `resources\app` directory. The reliable route is therefore to rewrite `app.asar` itself. OpenCode's Electron fuses have embedded ASAR integrity validation disabled, so a modified archive still loads.

```
OpenCode.exe
└─ resources\app.asar
   ├─ package.json                        "main": "./out/main/opencode-tray-entry.mjs"
   ├─ out\main\opencode-tray-entry.mjs    added - imports the hook, then the original main
   ├─ out\main\opencode-tray-hook.mjs     added - tray, close and quit hook
   └─ out\main\index.js                   original OpenCode main, untouched
```

The entry module:

1. Imports `opencode-tray-hook.mjs`, which installs the tray, window tracking and quit handling **before** OpenCode's code runs.
2. Imports the original `out\main\index.js` (path read from the existing `package.json`), so the entry stays valid across 2.5.x builds and the original main file is never edited.

### What the patcher changes

| Path | Change |
|---|---|
| `package.json` | `"main"` points to `./out/main/opencode-tray-entry.mjs` |
| `out\main\opencode-tray-entry.mjs` | added — statically imports the hook, then the original main |
| `out\main\opencode-tray-hook.mjs` | added — window tracking, tray, close/quit hook |
| `out\main\index.js` and every other file | untouched; existing data is copied verbatim, so all relative offsets stay valid |

### Safety and verification

1. **Backup first** — `resources\app.asar.opencode-tray\original.asar` plus `manifest.json` (original SHA-256, size, version, main entry, patched SHA-256, hook SHA-256).
2. **Offset-preserving rewrite** — the existing data section is copied verbatim and new files are appended at the end; nothing is shifted or recompressed.
3. **Atomic replace** — written to a temp file and renamed into place only after writing completes, then re-read and verified (main entry, marker, hook checksum).
4. **Running-process guard** — `apply`, `restore`, `install.ps1` and `uninstall.ps1` refuse to touch an install while OpenCode is running from it.
5. **Byte-exact restore** — `uninstall.ps1` / `patch.mjs restore` returns `app.asar` to its original SHA-256 and removes the backup folder.

### The hook at runtime

- **Window tracking** — classifies each window by reading OpenCode's `window.electron.bootstrap` in the renderer; main windows have no `kind`, the Settings window reports `kind: "settings"`.
- **Close interception** — a `close` event on a tracked main window is cancelled and the window is hidden while the tray exists; closes are allowed while the app is genuinely quitting.
- **Tray** — uses OpenCode's own `resources\icons\icon.ico` from inside `app.asar` (with an embedded 32 px PNG fallback).
- **Quit handling** — its own `before-quit` listener runs before OpenCode's and marks a real quit; during a real quit, OpenCode's "keeps running in the background" message box is answered automatically with **Quit** so exiting from a hidden window never gets stuck behind a modal.
- **Logging** — JSON-lines log at `%APPDATA%\ai.opencode.desktop\opencode-tray.log` (trimmed at 1 MB). Set `OPENCODE_TRAY_DEBUG=1` for verbose events or `OPENCODE_TRAY_DISABLED=1` to bypass the hook.

---

## Scripts

| Script | What it does | Parameters |
|---|---|---|
| `scripts\install.ps1` | Waits for OpenCode to exit, builds the hook, patches `app.asar` with backup, verifies the result. | `-InstallDir <dir>` `-WaitSeconds 300` `-Launch` `-AllowRunning` |
| `scripts\uninstall.ps1` | Waits for OpenCode to exit, restores the original `app.asar` (checksum-verified), removes the backup. | `-InstallDir <dir>` `-WaitSeconds 300` |
| `scripts\launch.ps1` | Launches OpenCode; if `app.asar` is unpatched and OpenCode is not running, re-applies the hook first. | `-InstallDir <dir>` `-NoRepair` |
| `scripts\install-shortcut.ps1` | Creates an **OpenCode Tray** shortcut that launches via `launch-hidden.vbs`. | `-Location Desktop\|StartMenu` `-Name` `-InstallDir <dir>` `-OutputFolder <dir>` |
| `scripts\launch-hidden.vbs` | Console-less launcher used by the shortcut. | — |
| `scripts\package-release.ps1` | Builds the hook, creates `opencode-tray-v<version>.zip` + `SHA256SUMS.txt`. | `-Version <x.y.z>` `-OutputDir <dir>` |
| `src\asar\patch.mjs` | Low-level CLI: `apply`, `restore`, `status`. Blocks while OpenCode runs from that install. | `--install-dir <dir>` `--asar <file>` `--hook <file>` `--allow-running` `--json` `--quiet` |

Check the current state (read-only):

```powershell
node .\src\asar\patch.mjs status
```

```text
asar:         C:\Users\<you>\AppData\Local\Programs\ai.opencode.desktop\resources\app.asar
patched:      yes
app version:  2.5.1
main:         tray entry (out/main/opencode-tray-entry.mjs) -> ./out/main/index.js
backup:       C:\Users\<you>\AppData\Local\Programs\ai.opencode.desktop\resources\app.asar.opencode-tray (valid)
```

### Staying patched after OpenCode updates

OpenCode's auto-updater replaces `resources\app.asar`, which removes the tray hook. Pick either:

- **Re-run install** — `powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\install.ps1` after the update.
- **Launch through the repair-aware launcher** — `scripts\launch.ps1`, or the **OpenCode Tray** shortcut from `scripts\install-shortcut.ps1`, detects the unpatched archive and re-applies the hook before starting OpenCode.

Existing shortcuts are never modified.

---

## Releases

Tagged versions are published on the **[Releases](https://github.com/devilpixelofficialS/opencode-tray/releases)** page:

| Asset | What it is |
|---|---|
| `opencode-tray-v<version>.zip` | Complete package: installer, repair, uninstall and shortcut scripts, prebuilt tray hook, asar tooling, sources, fallback icon and docs |
| `SHA256SUMS.txt` | SHA-256 checksum for verifying the downloaded package |

```powershell
# Verify a download on Windows PowerShell
$expected = (Get-Content .\SHA256SUMS.txt) -split '\s+' | Select-Object -First 1
(Get-FileHash .\opencode-tray-v1.0.0.zip -Algorithm SHA256).Hash.ToLowerInvariant() -eq $expected
```

Release notes and per-version changes live in [`CHANGELOG.md`](CHANGELOG.md). To build the same package locally:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\package-release.ps1 -Version 1.0.0
```

The package is written to `assets\exports\`. Pushing a `v*` tag (for example `v1.0.1`) also builds and attaches these assets automatically through [`.github/workflows/release.yml`](https://github.com/devilpixelofficialS/opencode-tray/blob/main/.github/workflows/release.yml); [`.github/workflows/ci.yml`](https://github.com/devilpixelofficialS/opencode-tray/blob/main/.github/workflows/ci.yml) checks syntax, hook build and packaging on every push.

---

## FAQ

### How do I minimize OpenCode to the system tray on Windows?

Install OpenCode Tray, then click the window's **X** (or press `Alt+F4`, close it from the taskbar, or use OpenCode's **Close Window** action). Instead of quitting, OpenCode hides to the system tray. Left-click the tray icon or choose **Open OpenCode** to bring the window back.

### Why does OpenCode close when I click X?

The stock OpenCode desktop app quits when its main window closes. OpenCode Tray adds a small hook to the installed app that intercepts the main window's close event and hides it instead, while the process, sessions and background services keep running.

### Does OpenCode keep running in the background when the window is hidden?

Yes. Hiding to the tray does not stop the app — your sessions and background work continue. Only **Quit OpenCode** (or the normal exit during a real quit) calls OpenCode's `app.quit()` path and exits cleanly.

### Does OpenCode Tray work with OpenCode Desktop 2.5.1?

Yes. It is tested against **OpenCode Desktop 2.5.1** (Electron 44.9.1) on **Windows 11**, and requires Windows 10 or 11. It is Windows-only and does not support macOS or Linux.

### Will OpenCode Tray survive OpenCode updates?

OpenCode's auto-updater replaces `resources\app.asar`, which removes the tray hook. After an update, re-run `scripts\install.ps1`, or start OpenCode through `scripts\launch.ps1` / the **OpenCode Tray** shortcut, which re-applies the hook automatically.

### Does OpenCode Tray modify my sessions or user data?

No. It only patches `resources\app.asar` (the main window entry) and keeps a SHA-256-verified backup at `resources\app.asar.opencode-tray\`. Your sessions, settings and user data are untouched. Uninstalling restores the original `app.asar` byte-for-byte.

### Does the Settings window also hide to the tray?

No. Only the main window is intercepted. The separate Settings window is recognised through OpenCode's preload bootstrap (`kind: "settings"`) and closes normally.

### Do I need administrator rights or Node.js?

A standard per-user OpenCode install in `%LOCALAPPDATA%\Programs\ai.opencode.desktop` does not need administrator rights. [Node.js](https://nodejs.org) 20+ must be on `PATH` during installation to build the hook; the patched app has no runtime dependency, and no npm packages or API keys are needed.

### How do I uninstall OpenCode Tray and restore OpenCode?

Quit OpenCode, then run `scripts\uninstall.ps1`. It restores the original `app.asar` from the verified backup and removes the backup folder. Delete the **OpenCode Tray** shortcut if you created one.

### Is OpenCode Tray an official OpenCode feature?

No. It is an unofficial companion utility and is not affiliated with or endorsed by the OpenCode project. OpenCode is a separate project by its respective authors.

---

## Uninstall

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\uninstall.ps1
```

Quit OpenCode first (or when prompted). The original `app.asar` is restored from the verified backup and the backup folder is removed. If no usable backup exists, the restore falls back to removing the hook in place. Delete the **OpenCode Tray** shortcut if you created one.

---

## Limitations & notes

- **Tested with OpenCode Desktop 2.5.1** (Electron 44.9.1) on Windows 11. The patch is tied to the installed app files, not to your user data.
- **Two assumptions about OpenCode** — Electron fuses keep embedded ASAR integrity validation disabled, and `app.asar` keeps its ASAR layout with main `./out/main/index.js`. If a future version changes either, `patch.mjs apply` fails verification safely; the original backup is kept and restore still works.
- **Unsigned patch** — `OpenCode.exe` itself is never modified or re-signed; only `resources\app.asar` (plus its backup folder) changes.
- **Quit notice** — during a real quit, OpenCode's "keeps running in the background" notice is auto-confirmed. Under this setup closing the window never quits, so the notice is not needed.
- **Settings window** — its exclusion is verified by code path (`kind: "settings"`); it was not automated in the original test harness.
- **No system footprint** — no global packages, scheduled tasks, registry changes or system settings; the project folder holds everything.

---

## Project structure

```text
opencode-tray/
├─ .github/workflows/    ci.yml, release.yml
├─ assets/
│  └─ icons/             opencode-tray-32.png (fallback tray icon inlined at build)
├─ scripts/
│  ├─ common.ps1
│  ├─ install.ps1
│  ├─ install-shortcut.ps1
│  ├─ launch.ps1
│  ├─ launch-hidden.vbs
│  ├─ package-release.ps1
│  └─ uninstall.ps1
├─ src/
│  ├─ asar/              asar-format.mjs, patch-engine.mjs, patch.mjs
│  └─ hook/              opencode-tray-hook.mjs, build.mjs
├─ dist/                 generated hook bundle (git-ignored)
├─ CHANGELOG.md
├─ LICENSE
└─ README.md
```

---

## Assets & credits

The fallback tray icon `assets\icons\opencode-tray-32.png` is extracted from the installed OpenCode desktop package (`@opencode/desktop` 2.5.1, `package.json` `"license": "MIT"`), author OpenCode — [opencode.ai](https://opencode.ai).

## License

[OpenCode Tray Public License (no resale)](LICENSE) © [devilpixelofficialS](https://github.com/devilpixelofficialS) — free to use, modify and share, but not to sell. Bundled OpenCode icon artwork remains MIT-licensed by its authors. OpenCode is a separate project; this is an unofficial companion utility.

<div align="center">
  <sub>Close the window, not the session.</sub>
</div>
