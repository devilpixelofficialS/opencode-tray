// opencode-tray-hook.mjs
// ---------------------------------------------------------------------------
// Injected into the OpenCode desktop app's main process (via an app.asar main
// entry rewrite) to add Windows "close to system tray" behaviour:
//
//   * Clicking the main window's X hides it instead of closing/quitting.
//   * A tray icon stays available while OpenCode runs:
//       left click / "Open OpenCode"  -> restore + focus the main window
//       "Hide OpenCode"               -> hide the main window
//       "Quit OpenCode"               -> real quit (graceful app.quit())
//   * Closing the separate Settings window keeps working normally.
//   * Real quits (tray, in-app Quit, relaunch, OS shutdown) are detected via
//     `before-quit` and are allowed to close windows normally.
//
// Window classification: OpenCode's preload exposes `window.electron.bootstrap`
// (parsed from the `--opencode-window=` renderer argument). Main windows have a
// plain bootstrap object; the Settings window has `kind: "settings"`. The hook
// reads that through `webContents.executeJavaScript`; until it is known a
// window is treated as a main window (the safe default: hide, never quit).
//
// Build: src/hook/build.mjs inlines the tray icon into dist/opencode-tray-hook.mjs.
// ---------------------------------------------------------------------------

import fs from 'node:fs';
import path from 'node:path';
import { app, BrowserWindow, Menu, Tray, dialog, nativeImage } from 'electron';

// Inlined by src/hook/build.mjs (base64 of assets/icons/opencode-tray-32.png).
const FALLBACK_ICON_PNG_BASE64 = '__TRAY_ICON_PNG_BASE64__';

const ENABLED = process.env.OPENCODE_TRAY_DISABLED !== '1';
const DEBUG = process.env.OPENCODE_TRAY_DEBUG === '1';
const LABEL_OPEN = 'Open OpenCode';
const LABEL_HIDE = 'Hide OpenCode';
const LABEL_QUIT = 'Quit OpenCode';
const TOOLTIP = 'OpenCode';
const BOOTSTRAP_PROBE = `(() => {
  try {
    const api = window.electron;
    if (!api || !api.bootstrap) return null;
    return { bootstrap: api.bootstrap, windowID: api.windowID ?? null };
  } catch (error) {
    return null;
  }
})()`;

const state = {
  installed: false,
  records: new Map(), // BrowserWindow -> { kind: 'unknown' | 'main' | 'auxiliary', metadata, source }
  mainWindows: new Set(),
  lastMainWindow: null,
  tray: null,
  trayImage: null,
  trayMenu: null,
  menuSignature: '',
  quitting: false,
  shutdown: false,
  dialogPatched: false,
  controlTimer: null,
};

// ---------------------------------------------------------------------------
// Logging
// ---------------------------------------------------------------------------
// OpenCode picks its userData folder while index.js is being imported, right
// after this hook, so nothing may touch app.getPath('userData') at module load.
// Early records are queued until the app is ready.

const pendingLogs = [];
let logReady = false;
let logPath = null;

function writeLog(event, details) {
  try {
    if (!logReady) {
      logReady = true;
      const dir = app.getPath('userData');
      logPath = path.join(dir, 'opencode-tray.log');
      try {
        fs.mkdirSync(dir, { recursive: true });
        if (fs.existsSync(logPath) && fs.statSync(logPath).size > 1024 * 1024) {
          fs.writeFileSync(logPath, '', 'utf8');
        }
      } catch {
        // ignore log setup problems
      }
    }
    if (!logPath) return;
    const record = { at: new Date().toISOString(), pid: process.pid, appVersion: app.getVersion(), event };
    if (details !== undefined) record.details = details;
    fs.appendFileSync(logPath, `${JSON.stringify(record)}\n`, 'utf8');
  } catch {
    // logging must never break the app
  }
}

function log(event, details) {
  if (!app.isReady()) {
    if (pendingLogs.length < 200) pendingLogs.push([event, details]);
    return;
  }
  if (pendingLogs.length > 0) {
    for (const [queuedEvent, queuedDetails] of pendingLogs.splice(0)) writeLog(queuedEvent, queuedDetails);
  }
  writeLog(event, details);
}

function debug(event, details) {
  if (DEBUG) log(event, details);
}

// ---------------------------------------------------------------------------
// Tray
// ---------------------------------------------------------------------------

function createTrayImage() {
  // Prefer the multi-resolution .ico shipped inside app.asar (crisp on HiDPI).
  const candidates = [];
  try {
    candidates.push(path.join(app.getAppPath(), 'resources', 'icons', 'icon.ico'));
  } catch {
    // ignore
  }
  try {
    candidates.push(path.join(process.resourcesPath, 'icons', 'icon.ico'));
  } catch {
    // ignore
  }
  for (const candidate of candidates) {
    try {
      const image = nativeImage.createFromPath(candidate);
      if (image && !image.isEmpty()) {
        debug('tray icon loaded', { source: candidate, size: image.getSize() });
        return image;
      }
    } catch {
      // try next
    }
  }
  try {
    const image = nativeImage.createFromBuffer(Buffer.from(FALLBACK_ICON_PNG_BASE64, 'base64'));
    if (image && !image.isEmpty()) {
      debug('tray icon loaded', { source: 'embedded-png', size: image.getSize() });
      return image;
    }
  } catch {
    // fall through
  }
  log('tray icon could not be loaded');
  return null;
}

function liveMainWindows() {
  const result = [];
  for (const win of state.mainWindows) {
    if (win && !win.isDestroyed()) result.push(win);
  }
  return result;
}

function hasVisibleMainWindow() {
  return liveMainWindows().some((win) => {
    try {
      return win.isVisible();
    } catch {
      return false;
    }
  });
}

function buildTrayMenu() {
  return Menu.buildFromTemplate([
    { label: LABEL_OPEN, click: () => showMainWindow() },
    { label: LABEL_HIDE, enabled: hasVisibleMainWindow(), click: () => hideAllMainWindows() },
    { type: 'separator' },
    { label: LABEL_QUIT, click: () => quitFromTray() },
  ]);
}

function updateTrayMenu() {
  if (!state.tray) return;
  const signature = `${hasVisibleMainWindow() ? 'visible' : 'hidden'}|${liveMainWindows().length}`;
  if (signature === state.menuSignature && state.trayMenu) return;
  state.menuSignature = signature;
  try {
    state.trayMenu = buildTrayMenu();
    state.tray.setContextMenu(state.trayMenu);
  } catch (error) {
    log('failed to update tray menu', { error: String(error?.message || error) });
  }
}

function ensureTray() {
  if (state.tray || state.shutdown) return;
  if (!app.isReady()) {
    app.whenReady().then(() => ensureTray());
    return;
  }
  try {
    const image = createTrayImage();
    if (!image) return;
    state.trayImage = image;
    const tray = new Tray(image);
    state.tray = tray;
    tray.setToolTip(TOOLTIP);
    // Left click (and double click) brings the window back. Right click is
    // handled by Windows with the context menu set below.
    tray.on('click', () => showMainWindow());
    tray.on('double-click', () => showMainWindow());
    state.menuSignature = '';
    updateTrayMenu();
    log('tray created');
  } catch (error) {
    log('failed to create tray', { error: String(error?.stack || error) });
    state.tray = null;
  }
}

function destroyTray() {
  state.trayMenu = null;
  if (!state.tray) return;
  try {
    state.tray.destroy();
  } catch {
    // ignore
  }
  state.tray = null;
}

// ---------------------------------------------------------------------------
// Show / hide / quit
// ---------------------------------------------------------------------------

function pickMainWindow() {
  if (state.lastMainWindow && !state.lastMainWindow.isDestroyed()) return state.lastMainWindow;
  const tracked = liveMainWindows();
  if (tracked.length > 0) return tracked[0];
  return null;
}

function showMainWindow() {
  const win = pickMainWindow();
  if (!win) {
    log('show requested but no main window exists');
    return;
  }
  try {
    if (win.isMinimized()) win.restore();
    if (!win.isVisible()) win.show();
    win.focus();
    debug('window shown', { windowId: win.id });
  } catch (error) {
    log('failed to show window', { error: String(error?.message || error) });
  }
  updateTrayMenu();
}

function hideToTray(win) {
  if (!win || win.isDestroyed()) return;
  try {
    win.hide();
    debug('window hidden', { windowId: win.id });
  } catch (error) {
    log('failed to hide window', { error: String(error?.message || error) });
  }
  ensureTray();
  updateTrayMenu();
}

function hideAllMainWindows() {
  for (const win of liveMainWindows()) hideToTray(win);
}

function quitFromTray() {
  if (state.shutdown) return;
  log('quit requested from tray');
  state.quitting = true;
  try {
    app.quit();
  } catch (error) {
    log('app.quit failed; forcing exit', { error: String(error?.message || error) });
    state.shutdown = true;
    app.exit(0);
  }
}

// ---------------------------------------------------------------------------
// Window registration and classification
// ---------------------------------------------------------------------------

function promoteWindow(win, record, source) {
  if (!record || record.kind === 'auxiliary') return;
  if (record.kind !== 'main') {
    record.kind = 'main';
    record.source = source;
    log('main window tracked', { windowId: win.id, source, metadata: record.metadata });
  }
  state.mainWindows.add(win);
  state.lastMainWindow = win;
  ensureTray();
  updateTrayMenu();
}

function markAuxiliary(win, record, source) {
  if (!record || record.kind === 'main') return;
  record.kind = 'auxiliary';
  record.source = source;
  state.mainWindows.delete(win);
  if (state.lastMainWindow === win) state.lastMainWindow = liveMainWindows()[0] ?? null;
  log('auxiliary window ignored', { windowId: win.id, source, metadata: record.metadata });
  updateTrayMenu();
}

function applyBootstrap(win, record, value, source) {
  if (!value || typeof value !== 'object' || !value.bootstrap || typeof value.bootstrap !== 'object') return false;
  if (record.kind !== 'unknown') return true;
  record.metadata = value.bootstrap;
  if (value.bootstrap.kind === 'settings') markAuxiliary(win, record, source);
  else promoteWindow(win, record, source);
  return true;
}

function probeWindow(win, record) {
  if (win.isDestroyed() || record.kind !== 'unknown') return;
  let pending;
  try {
    pending = win.webContents.executeJavaScript(BOOTSTRAP_PROBE, true);
  } catch {
    return;
  }
  Promise.resolve(pending)
    .then((value) => {
      if (win.isDestroyed() || record.kind !== 'unknown') return;
      if (!applyBootstrap(win, record, value, 'preload-bootstrap')) {
        debug('bootstrap probe returned no value yet', { windowId: win.id });
      }
    })
    .catch(() => {
      // Page not ready or navigating; retried on dom-ready / did-finish-load.
    });
}

function fallbackClassify(win, record) {
  // Last resort if the preload bootstrap could not be read: OpenCode creates
  // its Settings window with an explicit minimum size and main windows without.
  if (win.isDestroyed() || record.kind !== 'unknown') return;
  try {
    const [minWidth, minHeight] = win.getMinimumSize();
    if (minWidth >= 300 && minHeight >= 300) markAuxiliary(win, record, 'minimum-size-fallback');
    else promoteWindow(win, record, 'default-fallback');
  } catch {
    promoteWindow(win, record, 'default-fallback');
  }
}

function onWindowClose(win, record, event) {
  if (state.shutdown) return;
  if (state.quitting) {
    debug('allowing window close during quit', { windowId: win.id });
    return;
  }
  if (record.kind === 'auxiliary') return; // Settings and other helper windows close normally.
  if (record.kind === 'unknown') {
    // Closed before its preload answered: safest is to treat it as a main window.
    promoteWindow(win, record, 'close-before-classification');
  }
  // User closed the main window (X button, Alt+F4, taskbar close, menu action):
  // cancel the close and keep the app + renderer alive in the tray.
  event.preventDefault();
  log('close intercepted; hiding to tray', { windowId: win.id });
  hideToTray(win);
}

function registerWindow(win) {
  if (!win || win.isDestroyed() || state.records.has(win)) return;
  const record = { kind: 'unknown', metadata: null, source: null };
  state.records.set(win, record);

  win.on('close', (event) => onWindowClose(win, record, event));

  win.on('closed', () => {
    state.records.delete(win);
    state.mainWindows.delete(win);
    if (state.lastMainWindow === win) state.lastMainWindow = liveMainWindows()[0] ?? null;
    updateTrayMenu();
  });

  win.on('show', () => updateTrayMenu());
  win.on('hide', () => updateTrayMenu());
  win.on('focus', () => {
    if (state.mainWindows.has(win)) state.lastMainWindow = win;
    updateTrayMenu();
  });

  // Probe immediately, then again as the document becomes available.
  probeWindow(win, record);
  try {
    win.webContents.once('dom-ready', () => probeWindow(win, record));
    win.webContents.once('did-finish-load', () => {
      probeWindow(win, record);
      setTimeout(() => fallbackClassify(win, record), 750);
    });
  } catch {
    fallbackClassify(win, record);
  }
}

function onBrowserWindowCreated(_event, win) {
  if (!win) return;
  registerWindow(win);
}

// ---------------------------------------------------------------------------
// Quit-notice interception
// ---------------------------------------------------------------------------
// OpenCode's own `before-quit` handler can hold the quit and show a modal
// "OpenCode keeps running in the background" notice (Quit / Open Settings).
// When a quit has already been announced through `before-quit` (tray Quit, but
// also in-app Quit / relaunch), silently answer that notice with "Quit": the
// quit is immediate and never leaves a modal box attached to a hidden window.

function patchMessageBox() {
  try {
    const original = dialog.showMessageBox;
    if (typeof original !== 'function') {
      log('dialog.showMessageBox is unavailable; quit notice will not be intercepted');
      return;
    }
    const wrapped = function opencodeTrayShowMessageBox(...args) {
      if (state.quitting && !state.shutdown) {
        log('quit held for OpenCode notice; auto-confirming Quit');
        return Promise.resolve({ response: 0, checkboxChecked: false });
      }
      return original.apply(this, args);
    };
    dialog.showMessageBox = wrapped;
    state.dialogPatched = dialog.showMessageBox === wrapped;
    if (!state.dialogPatched) log('could not replace dialog.showMessageBox (read-only)');
  } catch (error) {
    state.dialogPatched = false;
    log('could not patch dialog.showMessageBox', { error: String(error?.message || error) });
  }
}

// ---------------------------------------------------------------------------
// Test / automation control channel (opt-in via env var, inert otherwise)
// ---------------------------------------------------------------------------
// When OPENCODE_TRAY_TEST_CONTROL_DIR is set, the hook polls command.json in
// that folder and writes result.json. It drives the same functions the tray
// click and tray menu items call, so end-to-end tests need no mouse input.

function snapshot() {
  const windows = [];
  try {
    for (const win of BrowserWindow.getAllWindows()) {
      if (win.isDestroyed()) continue;
      const record = state.records.get(win);
      let bounds = null;
      try {
        bounds = win.getBounds();
      } catch {
        // ignore
      }
      windows.push({
        id: win.id,
        title: win.getTitle(),
        kind: record?.kind ?? 'unregistered',
        source: record?.source ?? null,
        main: state.mainWindows.has(win),
        visible: win.isVisible(),
        minimized: win.isMinimized(),
        focused: win.isFocused(),
        bounds,
      });
    }
  } catch {
    // ignore
  }
  let trayTooltip = null;
  if (state.tray) {
    try {
      trayTooltip = typeof state.tray.getToolTip === 'function' ? state.tray.getToolTip() : TOOLTIP;
    } catch {
      trayTooltip = null;
    }
  }
  return {
    pid: process.pid,
    tray: !!state.tray,
    trayTooltip,
    menuLabels: state.trayMenu ? state.trayMenu.items.map((item) => item.label || item.type) : [],
    menuEnabled: state.trayMenu
      ? Object.fromEntries(state.trayMenu.items.filter((item) => item.label).map((item) => [item.label, item.enabled]))
      : {},
    quitting: state.quitting,
    shutdown: state.shutdown,
    dialogPatched: state.dialogPatched,
    logPath,
    windows,
  };
}

function menuItemByLabel(label) {
  if (!state.trayMenu) return null;
  return state.trayMenu.items.find((item) => item.label === label) ?? null;
}

function startTestControl() {
  const dir = process.env.OPENCODE_TRAY_TEST_CONTROL_DIR;
  if (!dir) return;
  const commandFile = path.join(dir, 'command.json');
  const resultFile = path.join(dir, 'result.json');
  let lastId = null;

  const writeResult = (payload) => {
    try {
      fs.writeFileSync(resultFile, JSON.stringify(payload, null, 2), 'utf8');
    } catch {
      // ignore
    }
  };

  const handle = (command) => {
    const result = { id: command.id, ok: true, at: new Date().toISOString() };
    switch (command.action) {
      case 'status':
        break;
      case 'show':
        showMainWindow();
        break;
      case 'hide':
        hideAllMainWindows();
        break;
      case 'quit':
        quitFromTray();
        break;
      case 'tray-click':
        if (!state.tray) throw new Error('tray does not exist');
        state.tray.emit('click', {}, { x: 0, y: 0, width: 0, height: 0 });
        break;
      case 'tray-show': {
        const item = menuItemByLabel(LABEL_OPEN);
        if (!item) throw new Error(`menu item not found: ${LABEL_OPEN}`);
        item.click();
        break;
      }
      case 'tray-hide': {
        const item = menuItemByLabel(LABEL_HIDE);
        if (!item) throw new Error(`menu item not found: ${LABEL_HIDE}`);
        if (item.enabled) item.click();
        break;
      }
      case 'tray-quit': {
        const item = menuItemByLabel(LABEL_QUIT);
        if (!item) throw new Error(`menu item not found: ${LABEL_QUIT}`);
        item.click();
        break;
      }
      case 'window-close': {
        const win = pickMainWindow();
        if (!win) throw new Error('no main window');
        win.close();
        break;
      }
      default:
        throw new Error(`unknown action: ${command.action}`);
    }
    result.state = snapshot();
    return result;
  };

  state.controlTimer = setInterval(() => {
    let raw;
    try {
      raw = fs.readFileSync(commandFile, 'utf8');
    } catch {
      return;
    }
    let command;
    try {
      command = JSON.parse(raw.replace(/^\uFEFF/, ''));
    } catch {
      return;
    }
    if (!command || typeof command !== 'object' || command.id == null || command.id === lastId) return;
    lastId = command.id;
    try {
      writeResult(handle(command));
    } catch (error) {
      writeResult({ id: command.id, ok: false, error: String(error?.message || error), state: snapshot() });
    }
  }, 100);
  if (typeof state.controlTimer.unref === 'function') state.controlTimer.unref();
  log('test control channel enabled', { dir });
}

// ---------------------------------------------------------------------------
// Install
// ---------------------------------------------------------------------------

function installTrayHook() {
  if (state.installed) return;
  state.installed = true;

  patchMessageBox();

  app.on('browser-window-created', onBrowserWindowCreated);

  // Our listener is registered before OpenCode's own listener (the hook is
  // evaluated before the app's main module), so `quitting` is already true
  // when OpenCode's before-quit logic runs. A real quit later closes windows;
  // onWindowClose sees `quitting` and lets them close.
  app.on('before-quit', () => {
    state.quitting = true;
    debug('before-quit');
  });

  app.on('will-quit', () => {
    state.shutdown = true;
    log('will-quit; app is exiting');
    if (state.controlTimer) clearInterval(state.controlTimer);
    destroyTray();
  });

  app.on('quit', () => {
    state.shutdown = true;
    destroyTray();
  });

  app.whenReady().then(() => {
    log('hook installed', {
      electron: process.versions.electron,
      appVersion: app.getVersion(),
      debug: DEBUG,
      dialogPatched: state.dialogPatched,
    });
    startTestControl();
  });

  // Catch any window that somehow existed before the hook was evaluated.
  try {
    for (const win of BrowserWindow.getAllWindows()) {
      if (!win.isDestroyed()) registerWindow(win);
    }
  } catch {
    // ignore
  }
}

if (process.type === 'browser' && ENABLED) {
  installTrayHook();
}
