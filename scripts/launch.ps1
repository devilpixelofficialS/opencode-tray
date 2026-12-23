#Requires -Version 5.1
<#
.SYNOPSIS
Launches OpenCode and re-applies the OpenCode Tray hook if an update removed it.

.DESCRIPTION
Checks whether app.asar is patched. If it is not (for example after an
OpenCode auto-update replaced app.asar) and OpenCode is not running, the
hook is re-applied first. Then OpenCode.exe is started.

Use this script (or a shortcut created by install-shortcut.ps1) as your
everyday OpenCode launcher to survive updates automatically.

.PARAMETER InstallDir
OpenCode install folder. Default: %LOCALAPPDATA%\Programs\ai.opencode.desktop

.PARAMETER NoRepair
Never patch app.asar from this launcher; only start OpenCode.
#>
[CmdletBinding()]
param(
  [string]$InstallDir = '',
  [switch]$NoRepair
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

if (-not $NoRepair -and (Test-Path -LiteralPath $asarPath)) {
  try {
    $node = Get-NodeExePath
    $buildScript = Join-Path $projectRoot 'src\hook\build.mjs'
    $patchScript = Join-Path $projectRoot 'src\asar\patch.mjs'
    $status = Get-OpenCodeTrayStatus -NodePath $node -PatchScript $patchScript -InstallDir $installRoot

    if (-not $status.patched -or $status.corrupted) {
      $running = @(Get-OpenCodeInstallProcesses -InstallDir $installRoot)
      if ($running.Count -eq 0) {
        Write-Host '[opencode-tray] app.asar is not patched (new OpenCode update?); re-applying tray hook...'
        & $node $buildScript
        if ($LASTEXITCODE -ne 0) { throw "Hook build failed (exit code $LASTEXITCODE)." }
        & $node $patchScript apply --install-dir $installRoot --quiet
        if ($LASTEXITCODE -ne 0) { throw "Patch failed (exit code $LASTEXITCODE)." }
        $after = Get-OpenCodeTrayStatus -NodePath $node -PatchScript $patchScript -InstallDir $installRoot
        if (-not $after.patched) { throw 'Patch verification failed.' }
        Write-Host '[opencode-tray] Tray hook re-applied.'
      }
    }
  } catch {
    # Launching OpenCode matters more than the tray patch; report and continue.
    Write-Warning "[opencode-tray] Could not check/repair the tray hook: $($_.Exception.Message)"
  }
}

Start-Process -FilePath $exePath
