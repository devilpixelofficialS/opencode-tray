#Requires -Version 5.1
<#
.SYNOPSIS
Installs the OpenCode Tray hook into the installed OpenCode desktop app.

.DESCRIPTION
Adds "close to system tray" behaviour to OpenCode on Windows:
  * Closing the main window hides it to the tray instead of quitting.
  * Tray left-click / "Open OpenCode" brings the window back.
  * Tray "Quit OpenCode" really quits (gracefully).

The original app.asar is backed up next to itself (app.asar.opencode-tray)
before anything changes. OpenCode must not be running while app.asar is
patched, so this script waits for OpenCode to exit (quit it from the tray or
its menu) before it continues.

Re-run this script after an OpenCode update, because updates replace app.asar.

.PARAMETER InstallDir
OpenCode install folder. Default: %LOCALAPPDATA%\Programs\ai.opencode.desktop

.PARAMETER WaitSeconds
How long to wait for a running OpenCode to exit. Default: 300 (5 minutes).

.PARAMETER Launch
Start OpenCode after the patch has been applied and verified.

.PARAMETER AllowRunning
Skip the running-process check (only for unusual/test setups; patching a
running app is not recommended and may fail on file locks).
#>
[CmdletBinding()]
param(
  [string]$InstallDir = '',
  [int]$WaitSeconds = 300,
  [switch]$Launch,
  [switch]$AllowRunning
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
if (-not $InstallDir) { $InstallDir = Get-DefaultInstallDir }

$projectRoot = Split-Path -Parent $PSScriptRoot
$installRoot = Get-OpenCodeInstallRoot -InstallDir $InstallDir
$exePath = Join-Path $installRoot 'OpenCode.exe'
$asarPath = Join-Path $installRoot 'resources\app.asar'

if (-not (Test-Path -LiteralPath $exePath)) {
  throw "OpenCode.exe was not found in '$installRoot'. Pass -InstallDir if OpenCode is installed elsewhere."
}
if (-not (Test-Path -LiteralPath $asarPath)) {
  throw "resources\app.asar was not found in '$installRoot'. Is this an OpenCode desktop install?"
}

$node = Get-NodeExePath
$buildScript = Join-Path $projectRoot 'src\hook\build.mjs'
$patchScript = Join-Path $projectRoot 'src\asar\patch.mjs'

if (-not $AllowRunning) {
  $stopped = Wait-OpenCodeStopped -InstallDir $installRoot -WaitSeconds $WaitSeconds -Reason 'patch app.asar'
  if (-not $stopped) {
    $left = @(Get-OpenCodeInstallProcesses -InstallDir $installRoot) | ForEach-Object { $_.Id }
    throw "OpenCode is still running (PID: $($left -join ', ')). Quit OpenCode completely and run install.ps1 again."
  }
}

Write-Host '[opencode-tray] Building tray hook...'
& $node $buildScript
if ($LASTEXITCODE -ne 0) { throw "Hook build failed (exit code $LASTEXITCODE)." }

Write-Host "[opencode-tray] Patching $asarPath ..."
$applyArgs = @($patchScript, 'apply', '--install-dir', $installRoot)
if ($AllowRunning) { $applyArgs += '--allow-running' }
& $node @applyArgs
if ($LASTEXITCODE -ne 0) { throw "Patch failed (exit code $LASTEXITCODE)." }

$status = Get-OpenCodeTrayStatus -NodePath $node -PatchScript $patchScript -InstallDir $installRoot
if (-not $status.patched -or -not $status.hookPresent -or -not $status.backupValid) {
  throw ("Verification failed: patched=$($status.patched) hookPresent=$($status.hookPresent) " +
         "backupValid=$($status.backupValid). Run 'node src\asar\patch.mjs status' for details.")
}

Write-Host ''
Write-Host "OpenCode Tray installed for OpenCode $($status.version)."
Write-Host "  Install: $installRoot"
Write-Host "  Backup:  $($status.backupDir)\original.asar"
Write-Host ''
Write-Host 'Start OpenCode normally. Closing its window now hides it to the system tray.'
Write-Host "Use the tray icon to reopen OpenCode or choose 'Quit OpenCode' to exit for real."
Write-Host 'After an OpenCode update, run install.ps1 again (updates replace app.asar).'

if ($Launch) {
  Start-Process -FilePath $exePath
  Write-Host "[opencode-tray] Started $exePath"
}
