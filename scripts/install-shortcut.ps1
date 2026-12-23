#Requires -Version 5.1
<#
.SYNOPSIS
Creates a desktop or Start Menu shortcut that launches OpenCode via launch.ps1.

.DESCRIPTION
The shortcut runs scripts\launch-hidden.vbs, which starts scripts\launch.ps1
without a console window. launch.ps1 re-applies the tray hook automatically
when an OpenCode update has replaced app.asar, so the "OpenCode Tray"
shortcut keeps working across updates.

This is optional: existing OpenCode shortcuts use the patched install too.
Remove the shortcut at any time by deleting it.

.PARAMETER Location
Desktop or StartMenu (default: StartMenu).

.PARAMETER Name
Shortcut file name without .lnk. Default: OpenCode Tray.

.PARAMETER InstallDir
OpenCode install folder (used for the shortcut icon and as launch target).

.PARAMETER OutputFolder
Optional explicit folder for the .lnk file (overrides -Location; for tests).
#>
[CmdletBinding()]
param(
  [ValidateSet('Desktop', 'StartMenu')]
  [string]$Location = 'StartMenu',
  [string]$Name = 'OpenCode Tray',
  [string]$InstallDir = '',
  [string]$OutputFolder
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
if (-not $InstallDir) { $InstallDir = Get-DefaultInstallDir }

$projectRoot = Split-Path -Parent $PSScriptRoot
$installRoot = Get-OpenCodeInstallRoot -InstallDir $InstallDir
$exePath = Join-Path $installRoot 'OpenCode.exe'
$vbsPath = Join-Path $PSScriptRoot 'launch-hidden.vbs'
$wscript = Join-Path $env:SystemRoot 'System32\wscript.exe'

if (-not (Test-Path -LiteralPath $exePath)) {
  throw "OpenCode.exe was not found in '$installRoot'. Pass -InstallDir if OpenCode is installed elsewhere."
}
if (-not (Test-Path -LiteralPath $vbsPath)) { throw "Missing launcher: $vbsPath" }

if ($OutputFolder) {
  $folder = [IO.Path]::GetFullPath($OutputFolder)
  if (-not (Test-Path -LiteralPath $folder)) {
    New-Item -ItemType Directory -Path $folder -Force | Out-Null
  }
} elseif ($Location -eq 'Desktop') {
  $folder = [Environment]::GetFolderPath('Desktop')
} else {
  $folder = Join-Path ([Environment]::GetFolderPath('Programs')) 'OpenCode Tray'
  if (-not (Test-Path -LiteralPath $folder)) {
    New-Item -ItemType Directory -Path $folder | Out-Null
  }
}

$shortcutPath = Join-Path $folder ($Name + '.lnk')
$shell = New-Object -ComObject WScript.Shell
$shortcut = $shell.CreateShortcut($shortcutPath)
$shortcut.TargetPath = $wscript
$shortcut.Arguments = '"' + $vbsPath + '"'
$shortcut.WorkingDirectory = $projectRoot
$shortcut.Description = 'Launch OpenCode with close-to-tray behaviour'
$shortcut.IconLocation = $exePath + ',0'
$shortcut.Save()

Write-Host "[opencode-tray] Shortcut created: $shortcutPath"
Write-Host 'The shortcut launches OpenCode through scripts\launch.ps1 (auto-repairs the tray hook after updates).'
