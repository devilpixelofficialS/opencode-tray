# Shared helpers for the opencode-tray PowerShell scripts.
# Windows PowerShell 5.1+ / PowerShell 7+. Keep this file ASCII-only.

Set-StrictMode -Version Latest

function Get-DefaultInstallDir {
  if ($env:OPENCODE_TRAY_INSTALL_DIR) { return $env:OPENCODE_TRAY_INSTALL_DIR }
  return (Join-Path $env:LOCALAPPDATA 'Programs\ai.opencode.desktop')
}

function Get-OpenCodeInstallRoot {
  param([Parameter(Mandatory = $true)][string]$InstallDir)
  return ([IO.Path]::GetFullPath($InstallDir)).TrimEnd('\', '/')
}

function Get-OpenCodeInstallProcesses {
  param([Parameter(Mandatory = $true)][string]$InstallDir)
  $root = Get-OpenCodeInstallRoot -InstallDir $InstallDir
  $prefix = $root + '\'
  $found = New-Object System.Collections.ArrayList
  foreach ($name in @('OpenCode', 'opencode-cli', 'opencode-pty')) {
    foreach ($proc in @(Get-Process -Name $name -ErrorAction SilentlyContinue)) {
      $path = $null
      try { $path = $proc.Path } catch { }
      if (-not $path) { continue }
      if ($path.Equals($root, [StringComparison]::OrdinalIgnoreCase) -or
          $path.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
        [void]$found.Add($proc)
      }
    }
  }
  return @($found.ToArray())
}

function Wait-OpenCodeStopped {
  param(
    [Parameter(Mandatory = $true)][string]$InstallDir,
    [int]$WaitSeconds = 180,
    [string]$Reason = 'continue'
  )
  $running = @(Get-OpenCodeInstallProcesses -InstallDir $InstallDir)
  if ($running.Count -eq 0) { return $true }

  $ids = ($running | ForEach-Object { $_.Id }) -join ', '
  Write-Host "[opencode-tray] OpenCode is running (PID: $ids) from $InstallDir."
  Write-Host "[opencode-tray] Quit OpenCode completely, then this script will $Reason."
  Write-Host "[opencode-tray] Waiting up to $WaitSeconds seconds..."
  $deadline = (Get-Date).AddSeconds($WaitSeconds)
  while ((Get-Date) -lt $deadline) {
    Start-Sleep -Milliseconds 700
    $running = @(Get-OpenCodeInstallProcesses -InstallDir $InstallDir)
    if ($running.Count -eq 0) {
      Start-Sleep -Milliseconds 600
      Write-Host '[opencode-tray] OpenCode exited; continuing.'
      return $true
    }
  }
  return $false
}

function Get-NodeExePath {
  $command = Get-Command node -ErrorAction SilentlyContinue
  if (-not $command) {
    throw 'Node.js was not found on PATH. Install Node.js 20 or newer from https://nodejs.org and run this script again.'
  }
  if ($command.Path) { return $command.Path }
  return $command.Source
}

function Get-OpenCodeTrayStatus {
  param(
    [Parameter(Mandatory = $true)][string]$NodePath,
    [Parameter(Mandatory = $true)][string]$PatchScript,
    [Parameter(Mandatory = $true)][string]$InstallDir
  )
  $raw = (& $NodePath $PatchScript status --install-dir $InstallDir --json) -join "`n"
  if ($LASTEXITCODE -ne 0) { throw "Could not read patch status (exit code $LASTEXITCODE)." }
  return ($raw | ConvertFrom-Json)
}
