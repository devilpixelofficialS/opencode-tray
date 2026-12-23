#!/usr/bin/env node
// Builds dist/opencode-tray-hook.mjs by inlining the tray icon into the hook.
// Node.js built-ins only.

import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const projectRoot = path.resolve(here, '..', '..');
const sourcePath = path.join(here, 'opencode-tray-hook.mjs');
const iconPath = path.join(projectRoot, 'assets', 'icons', 'opencode-tray-32.png');
const outDir = path.join(projectRoot, 'dist');
const outPath = path.join(outDir, 'opencode-tray-hook.mjs');
const PLACEHOLDER = '__TRAY_ICON_PNG_BASE64__';

function fail(message) {
  console.error(`[build-hook] ${message}`);
  process.exit(1);
}

if (!fs.existsSync(sourcePath)) fail(`missing hook source: ${sourcePath}`);
if (!fs.existsSync(iconPath)) fail(`missing icon: ${iconPath}`);

const source = fs.readFileSync(sourcePath, 'utf8');
if (!source.includes(PLACEHOLDER)) fail('hook source does not contain the icon placeholder');
const icon = fs.readFileSync(iconPath);
if (icon.length < 200 || icon.readUInt32BE(0) !== 0x89504e47) fail('tray icon is not a PNG');

const base64 = icon.toString('base64');
const built = source.replace(PLACEHOLDER, base64);
if (built.includes(PLACEHOLDER)) fail('icon placeholder was not replaced');

fs.mkdirSync(outDir, { recursive: true });
fs.writeFileSync(outPath, built, 'utf8');

try {
  execFileSync(process.execPath, ['--check', outPath], { stdio: 'pipe' });
} catch (error) {
  fail(`syntax check failed:\n${error.stderr?.toString() || error.message}`);
}

const sha256 = crypto.createHash('sha256').update(built, 'utf8').digest('hex');
console.log(`built ${path.relative(projectRoot, outPath)} (${Buffer.byteLength(built)} bytes, sha256 ${sha256.slice(0, 16)}...)`);
