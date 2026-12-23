#Requires -Version 5.1
<#
.SYNOPSIS
Removes the OpenCode Tray hook from the installed OpenCode desktop app.

.DESCRIPTION
Restores the original app.asar from the backup made by install.ps1 (or removes
the tray entry in place when no usable backup exists) and deletes the backup
folder. OpenCode must not be running while app.asar is restored.

.PARAMETER InstallDir
OpenCode install folder. Default: %LOCALAPPDATA%\Programs\ai.opencode.desktop

.PARAMETER WaitSeconds
How long to wait for a running OpenCode to exit. Default: 300 (5 minutes).
#>
[CmdletBinding()]
param(
  [string]$InstallDir = '',
  [int]$WaitSeconds = 300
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
  throw "resources\app.asar was not found in '$installRoot'."
}

$node = Get-NodeExePath
$patchScript = Join-Path $projectRoot 'src\asar\patch.mjs'

$stopped = Wait-OpenCodeStopped -InstallDir $installRoot -WaitSeconds $WaitSeconds -Reason 'restore app.asar'
if (-not $stopped) {
  $left = @(Get-OpenCodeInstallProcesses -InstallDir $installRoot) | ForEach-Object { $_.Id }
  throw "OpenCode is still running (PID: $($left -join ', ')). Quit OpenCode completely and run uninstall.ps1 again."
}

Write-Host "[opencode-tray] Restoring $asarPath ..."
& $node $patchScript restore --install-dir $installRoot
if ($LASTEXITCODE -ne 0) { throw "Restore failed (exit code $LASTEXITCODE)." }

$status = Get-OpenCodeTrayStatus -NodePath $node -PatchScript $patchScript -InstallDir $installRoot
if ($status.patched) {
  throw 'Verification failed: app.asar still looks patched. Run ''node src\asar\patch.mjs status'' for details.'
}

Write-Host ''
Write-Host "OpenCode Tray removed for OpenCode $($status.version)."
Write-Host 'OpenCode now runs unmodified again.'
