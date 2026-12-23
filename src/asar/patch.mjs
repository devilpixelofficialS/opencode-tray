#!/usr/bin/env node
// opencode-tray patch controller (Node.js built-ins only).
//
//   node src/asar/patch.mjs apply   [options]   add/refresh the tray hook in app.asar
//   node src/asar/patch.mjs restore [options]   restore the original app.asar
//   node src/asar/patch.mjs status  [options]   report patch/backup state (read-only)
//
// Options:
//   --install-dir <dir>   OpenCode install folder (default: %LOCALAPPDATA%\Programs\ai.opencode.desktop)
//   --asar <file>         explicit app.asar path (overrides --install-dir)
//   --hook <file>         built hook module (default: <project>\dist\opencode-tray-hook.mjs)
//   --allow-running       skip the "OpenCode.exe is running" safety check
//   --json                machine-readable output
//   --quiet               only print errors

import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { applyPatch, patchStatus, restorePatch } from './patch-engine.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const projectRoot = path.resolve(here, '..', '..');
const defaultHook = path.join(projectRoot, 'dist', 'opencode-tray-hook.mjs');
const defaultInstallDir = path.join(process.env.LOCALAPPDATA || '', 'Programs', 'ai.opencode.desktop');

function parseArgs(argv) {
  const options = { command: null, installDir: null, asar: null, hook: defaultHook, allowRunning: false, json: false, quiet: false };
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === 'apply' || arg === 'restore' || arg === 'status') options.command = arg;
    else if (arg === '--install-dir') options.installDir = argv[++i];
    else if (arg.startsWith('--install-dir=')) options.installDir = arg.slice('--install-dir='.length);
    else if (arg === '--asar') options.asar = argv[++i];
    else if (arg.startsWith('--asar=')) options.asar = arg.slice('--asar='.length);
    else if (arg === '--hook') options.hook = argv[++i];
    else if (arg.startsWith('--hook=')) options.hook = arg.slice('--hook='.length);
    else if (arg === '--allow-running') options.allowRunning = true;
    else if (arg === '--json') options.json = true;
    else if (arg === '--quiet') options.quiet = true;
    else if (arg === '--help' || arg === '-h') options.help = true;
    else throw new Error(`Unknown argument: ${arg}`);
  }
  return options;
}

function resolveAsar(options) {
  if (options.asar) return path.resolve(options.asar);
  const dir = options.installDir || process.env.OPENCODE_TRAY_INSTALL_DIR || defaultInstallDir;
  return path.join(path.resolve(dir), 'resources', 'app.asar');
}

function installDirForAsar(asarPath) {
  const resourcesDir = path.dirname(asarPath);
  if (path.basename(resourcesDir).toLowerCase() !== 'resources') return null;
  return path.dirname(resourcesDir);
}

/** Paths of running OpenCode processes that were started from this install. */
function runningFromInstall(asarPath) {
  if (process.platform !== 'win32') return [];
  const root = installDirForAsar(asarPath);
  if (!root) return [];
  const script =
    "$ErrorActionPreference='SilentlyContinue'; " +
    'Get-Process -Name OpenCode,opencode-cli,opencode-pty | ForEach-Object { $_.Path }';
  try {
    const out = execFileSync('powershell.exe', ['-NoProfile', '-NonInteractive', '-Command', script], {
      encoding: 'utf8',
      windowsHide: true,
      timeout: 20000,
    });
    const normalizedRoot = root.replace(/[\\/]+$/, '').toLowerCase();
    const prefix = `${normalizedRoot}${path.sep}`;
    return out
      .split(/\r?\n/)
      .map((line) => line.trim())
      .filter((value) => {
        if (!value) return false;
        const lower = value.toLowerCase();
        return lower === normalizedRoot || lower.startsWith(prefix);
      });
  } catch {
    return [];
  }
}

function printHuman(result, options) {
  if (options.quiet && result.ok) return;
  if (options.command === 'status') {
    const lines = [
      `asar:         ${result.asarPath}`,
      `patched:      ${result.patched ? 'yes' : 'no'}${result.corrupted ? ' (half-patched!)' : ''}`,
      `app version:  ${result.version ?? 'unknown'}`,
      `main:         ${result.patched ? `tray entry (${result.entryPath}) -> ${result.originalMain}` : result.originalMain ?? 'unknown'}`,
      `backup:       ${result.backupExists ? `${result.backupDir} (${result.backupValid ? 'valid' : 'invalid'})` : 'none'}`,
    ];
    console.log(lines.join('\n'));
    return;
  }
  if (result.action === 'apply') {
    console.log(`Patched ${result.asarPath}`);
    console.log(`  version:  ${result.version ?? 'unknown'}`);
    console.log(`  main:     ${result.originalMain} -> ./${result.entryPath}`);
    console.log(`  backup:   ${result.backupPath}`);
    console.log(`  size:     ${result.archiveSize} bytes (+${result.archiveSize - (result.previousSize ?? result.archiveSize)} header bytes)`);
  } else if (result.action === 'restore') {
    if (result.method === 'none') console.log('app.asar was not patched; nothing to restore.');
    else console.log(`Restored ${result.asarPath} (${result.method})`);
  }
}

function main() {
  let options;
  try {
    options = parseArgs(process.argv.slice(2));
  } catch (error) {
    console.error(String(error.message || error));
    process.exit(2);
  }
  if (options.help || !options.command) {
    console.log('Usage: node src/asar/patch.mjs <apply|restore|status> [--install-dir <dir>] [--asar <file>] [--hook <file>] [--allow-running] [--json] [--quiet]');
    process.exit(options.help ? 0 : 2);
  }

  const asarPath = resolveAsar(options);
  const log = options.quiet ? () => {} : (line) => console.log(`[opencode-tray] ${line}`);
  let result;
  try {
    if (options.command === 'status') {
      result = patchStatus({ asarPath });
      if (!result.ok) throw new Error(result.error);
    } else if (options.command === 'apply') {
      if (!options.allowRunning) {
        const running = runningFromInstall(asarPath);
        if (running.length > 0) {
          throw new Error(
            `OpenCode is running from ${installDirForAsar(asarPath) ?? '(unknown)'} ` +
              `(running: ${running.join(', ')}). ` +
              'Quit OpenCode completely (tray/menu Quit) and run this again.',
          );
        }
      }
      if (!fs.existsSync(options.hook)) {
        throw new Error(`Built hook not found: ${options.hook}. Run "node src/hook/build.mjs" first.`);
      }
      const hookSource = fs.readFileSync(options.hook);
      const applyLog = options.quiet || options.json ? () => {} : log;
      result = applyPatch({ asarPath, hookSource, log: applyLog });
    } else if (options.command === 'restore') {
      if (!options.allowRunning) {
        const running = runningFromInstall(asarPath);
        if (running.length > 0) {
          throw new Error(
            `OpenCode is running from ${installDirForAsar(asarPath) ?? '(unknown)'}. ` +
              'Quit OpenCode completely before restoring app.asar.',
          );
        }
      }
      const restoreLog = options.quiet || options.json ? () => {} : log;
      result = restorePatch({ asarPath, log: restoreLog });
    }
    if (options.json) console.log(JSON.stringify(result, null, 2));
    else printHuman(result, options);
    process.exit(0);
  } catch (error) {
    if (options.json) {
      console.log(JSON.stringify({ ok: false, error: String(error.message || error) }, null, 2));
    } else {
      console.error(`[opencode-tray] ERROR: ${error.message || error}`);
    }
    process.exit(1);
  }
}

main();
