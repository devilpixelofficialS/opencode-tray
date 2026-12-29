#Requires -Version 5.1
<#
.SYNOPSIS
End-to-end test for opencode-tray against a disposable copy of the OpenCode install.

.DESCRIPTION
Copies the installed OpenCode desktop app to a temporary work folder, patches
that copy, launches it with an isolated userData root (OPENCODE_DESKTOP_TEST_ROOT)
and drives the hook through its opt-in test control channel. The live OpenCode
install and its data are never modified.

Verified behaviour:
  * app.asar patch apply / status / restore round-trip with checksum match
  * main window tracked, tray icon + menu created
  * WM_CLOSE (X) hides the window and keeps the process running
  * tray click / Open / Hide / app-initiated close all behave
  * launching OpenCode again while hidden restores the window
  * tray Quit exits gracefully (no modal notice, no leftover processes)

.PARAMETER SourceInstallDir
Installed OpenCode folder to copy. Default: %LOCALAPPDATA%\Programs\ai.opencode.desktop

.PARAMETER WorkDir
Scratch folder for the copy, test data and control files.
Default: %TEMP%\opencode-tray-e2e

.PARAMETER SkipCopy
Reuse an existing copy at <WorkDir>\install instead of copying again.

.PARAMETER KeepFiles
Keep the test copy and data after the run (useful for debugging).

.PARAMETER ReadyTimeoutSeconds
Seconds to wait for OpenCode to start and create the tray.

.PARAMETER QuitTimeoutSeconds
Seconds to wait for Quit to finish.
#>
[CmdletBinding()]
param(
  [string]$SourceInstallDir = (Join-Path $env:LOCALAPPDATA 'Programs\ai.opencode.desktop'),
  [string]$WorkDir = (Join-Path $env:TEMP 'opencode-tray-e2e'),
  [switch]$SkipCopy,
  [switch]$KeepFiles,
  [int]$ReadyTimeoutSeconds = 45,
  [int]$QuitTimeoutSeconds = 25
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts\common.ps1')

$projectRoot = Split-Path -Parent $PSScriptRoot
$node = Get-NodeExePath
$buildScript = Join-Path $projectRoot 'src\hook\build.mjs'
$patchScript = Join-Path $projectRoot 'src\asar\patch.mjs'

$workRoot = [IO.Path]::GetFullPath($WorkDir)
$installRoot = Join-Path $workRoot 'install'
$exePath = Join-Path $installRoot 'OpenCode.exe'
$dataRoot = Join-Path $workRoot 'data'
$controlDir = Join-Path $workRoot 'control'
$controlSecondDir = Join-Path $workRoot 'control-second'
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$script:step = 0
$script:controlSeq = 0
$script:mainProc = $null
$script:passed = $false
$script:failure = $null

function Step {
  param([string]$Message)
  $script:step++
  Write-Host ''
  Write-Host "[e2e $($script:step)] $Message"
}

function Assert-True {
  param($Condition, [string]$Message)
  if (-not $Condition) { throw "ASSERTION FAILED: $Message" }
  Write-Host "  ok - $Message"
}

function Assert-Equal {
  param($Actual, $Expected, [string]$Message)
  if ($Actual -ne $Expected) {
    throw "ASSERTION FAILED: $Message (expected '$Expected', got '$Actual')"
  }
  Write-Host "  ok - $Message"
}

function Reset-Directory {
  param([string]$Path)
  if (Test-Path -LiteralPath $Path) { Remove-Item -LiteralPath $Path -Recurse -Force }
  New-Item -ItemType Directory -Force -Path $Path | Out-Null
}

function Send-Control {
  param(
    [Parameter(Mandatory = $true)][string]$Action,
    [string]$Dir = $controlDir,
    [int]$TimeoutMs = 5000
  )
  $script:controlSeq++
  $id = "e2e-$($script:controlSeq)"
  $command = @{ id = $id; action = $Action } | ConvertTo-Json -Compress
  [IO.File]::WriteAllText((Join-Path $Dir 'command.json'), $command, $utf8NoBom)
  $resultPath = Join-Path $Dir 'result.json'
  $watch = [Diagnostics.Stopwatch]::StartNew()
  while ($watch.ElapsedMilliseconds -lt $TimeoutMs) {
    Start-Sleep -Milliseconds 100
    if (-not (Test-Path -LiteralPath $resultPath)) { continue }
    $result = $null
    try { $result = Get-Content -LiteralPath $resultPath -Raw | ConvertFrom-Json } catch { $result = $null }
    if ($null -ne $result -and $result.id -eq $id) {
      if (-not $result.ok) { throw "Control action '$Action' failed: $($result.error)" }
      return $result
    }
  }
  throw "Control action '$Action' timed out after $TimeoutMs ms."
}

function Get-MainWindow {
  param($ControlResult)
  $wins = @($ControlResult.state.windows | Where-Object { $_.main })
  if ($wins.Count -eq 0) { return $null }
  return $wins[0]
}

function Start-TestOpenCode {
  param([Parameter(Mandatory = $true)][string]$ControlDir)
  Reset-Directory -Path $ControlDir
  $env:OPENCODE_DESKTOP_TEST_ROOT = $dataRoot
  $env:OPENCODE_TRAY_TEST_CONTROL_DIR = $ControlDir
  $env:OPENCODE_TRAY_DEBUG = '1'
  Remove-Item Env:OPENCODE_TRAY_DISABLED -ErrorAction SilentlyContinue
  return Start-Process -FilePath $exePath -PassThru
}

try {
  Step "Preparing an isolated copy of OpenCode in $installRoot"
  if (-not $SkipCopy) {
    $sourceRoot = Get-OpenCodeInstallRoot -InstallDir $SourceInstallDir
    $sourceExe = Join-Path $sourceRoot 'OpenCode.exe'
    if (-not (Test-Path -LiteralPath $sourceExe)) {
      throw "OpenCode.exe not found in '$sourceRoot'. Pass -SourceInstallDir."
    }
    if (Test-Path -LiteralPath $installRoot) {
      $old = @(Get-OpenCodeInstallProcesses -InstallDir $installRoot)
      if ($old.Count -gt 0) { $old | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep -Milliseconds 800 }
      Remove-Item -LiteralPath $installRoot -Recurse -Force
    }
    New-Item -ItemType Directory -Force -Path $workRoot | Out-Null
    & robocopy $sourceRoot $installRoot /MIR /NFL /NDL /NJH /NJS /NP /MT:8 | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "robocopy failed with exit code $LASTEXITCODE" }
    $global:LASTEXITCODE = 0
  }
  Assert-True (Test-Path -LiteralPath $exePath) "test copy has OpenCode.exe"
  Assert-True (Test-Path -LiteralPath (Join-Path $installRoot 'resources\app.asar')) "test copy has resources\app.asar"

  Step 'Building the hook and patching the test copy'
  & $node $buildScript
  Assert-Equal $LASTEXITCODE 0 'hook build exit code'
  $before = Get-OpenCodeTrayStatus -NodePath $node -PatchScript $patchScript -InstallDir $installRoot
  if ($before.patched) {
    # The source install may already be patched (normal for end users). Restore
    # only the disposable copy so the test always starts from a clean archive.
    Write-Host '  note: source install is patched; restoring the test copy first'
    & $node $patchScript restore --install-dir $installRoot --quiet
    Assert-Equal $LASTEXITCODE 0 'restore of test copy exit code'
    $before = Get-OpenCodeTrayStatus -NodePath $node -PatchScript $patchScript -InstallDir $installRoot
  }
  Assert-True (-not $before.patched) 'fresh test copy starts unpatched'
  $expectedOriginalSha = $before.sha256
  & $node $patchScript apply --install-dir $installRoot --quiet
  Assert-Equal $LASTEXITCODE 0 'patch apply exit code'
  $patched = Get-OpenCodeTrayStatus -NodePath $node -PatchScript $patchScript -InstallDir $installRoot
  Assert-True $patched.patched 'app.asar reports patched'
  Assert-True $patched.hookPresent 'tray hook file present in app.asar'
  Assert-True $patched.backupValid 'original app.asar backup is valid'
  Assert-Equal $patched.originalMain './out/main/index.js' 'original main entry recorded'

  Step 'Launching the test copy with isolated data root and control channel'
  Reset-Directory -Path $dataRoot
  Reset-Directory -Path $controlDir
  Reset-Directory -Path $controlSecondDir
  $script:mainProc = Start-TestOpenCode -ControlDir $controlDir
  $mainPid = $script:mainProc.Id
  $deadline = (Get-Date).AddSeconds($ReadyTimeoutSeconds)
  $status = $null
  while ((Get-Date) -lt $deadline) {
    Start-Sleep -Milliseconds 500
    if ($script:mainProc.HasExited) { throw "OpenCode exited during startup (exit code $($script:mainProc.ExitCode))." }
    try { $status = Send-Control -Action 'status' -TimeoutMs 400 } catch { $status = $null }
    if ($null -ne $status -and $status.state.tray) { break }
    $status = $null
  }
  if ($null -eq $status) { throw "Tray/control channel did not become ready within $ReadyTimeoutSeconds s." }

  $mainPid = $status.state.pid
  $logPath = $status.state.logPath
  Assert-Equal $mainPid $script:mainProc.Id 'control channel served by the launched process'
  Assert-True $status.state.tray 'tray icon created'
  Assert-Equal $status.state.trayTooltip 'OpenCode' 'tray tooltip'
  foreach ($label in @('Open OpenCode', 'Hide OpenCode', 'Quit OpenCode')) {
    Assert-True ($status.state.menuLabels -contains $label) "tray menu contains '$label'"
  }
  Assert-True $status.state.dialogPatched 'quit-notice dialog interception installed'
  Assert-True ($logPath -like "$dataRoot*") "log written inside isolated test root ($logPath)"
  Assert-True (Test-Path -LiteralPath $logPath) 'tray log exists'
  $win = Get-MainWindow $status
  Assert-True ($null -ne $win) 'main window registered'
  Assert-Equal $win.kind 'main' 'main window classified as main'
  Assert-True $win.visible 'main window visible at startup'

  Step 'Closing the window (WM_CLOSE as the X button does) hides to tray'
  $proc = Get-Process -Id $mainPid
  Assert-True $proc.CloseMainWindow() 'WM_CLOSE sent to main window'
  Start-Sleep -Milliseconds 1500
  $status = Send-Control -Action 'status'
  $win = Get-MainWindow $status
  Assert-True (-not $script:mainProc.HasExited) 'process is still running after close'
  Assert-True (-not $win.visible) 'main window is hidden'
  Assert-True $status.state.tray 'tray icon still present'
  Assert-True (-not $status.state.quitting) 'app is not quitting'

  Step 'Tray icon click brings the window back'
  $status = Send-Control -Action 'tray-click'
  $win = Get-MainWindow $status
  Assert-True $win.visible 'window visible after tray click'

  Step 'Tray menu Open / Hide items work'
  $status = Send-Control -Action 'tray-hide'
  $win = Get-MainWindow $status
  Assert-True (-not $win.visible) 'window hidden by Hide OpenCode'
  Assert-Equal $status.state.menuEnabled.'Hide OpenCode' $false 'Hide item disabled while hidden'
  $status = Send-Control -Action 'tray-show'
  $win = Get-MainWindow $status
  Assert-True $win.visible 'window visible after Open OpenCode'
  Assert-Equal $status.state.menuEnabled.'Hide OpenCode' $true 'Hide item enabled while visible'

  Step 'App-initiated main window close (window.close) also hides to tray'
  $status = Send-Control -Action 'window-close'
  Start-Sleep -Milliseconds 300
  $status = Send-Control -Action 'status'
  $win = Get-MainWindow $status
  Assert-True (-not $script:mainProc.HasExited) 'process alive after window.close()'
  Assert-True (-not $win.visible) 'window hidden after window.close()'
  $status = Send-Control -Action 'show'
  Assert-True (Get-MainWindow $status).visible 'show action restores the window'

  Step 'Launching OpenCode again while hidden surfaces the existing window'
  $status = Send-Control -Action 'hide'
  Assert-True (-not (Get-MainWindow $status).visible) 'window hidden before second launch'
  $secondProc = Start-TestOpenCode -ControlDir $controlSecondDir
  $secondExited = $secondProc.WaitForExit(15000)
  Assert-True $secondExited 'second instance exited'
  Assert-Equal $secondProc.ExitCode 0 'second instance exit code'
  $deadline = (Get-Date).AddSeconds(8)
  $status = $null
  while ((Get-Date) -lt $deadline) {
    Start-Sleep -Milliseconds 400
    try {
      $status = Send-Control -Action 'status' -TimeoutMs 1000
      if ((Get-MainWindow $status).visible) { break }
    } catch {
      $status = $null
    }
  }
  if ($null -eq $status) { throw 'Existing instance did not answer after the second launch.' }
  Assert-True (-not $script:mainProc.HasExited) 'original process still running'
  Assert-Equal $status.state.pid $mainPid 'same process still owns the app'
  Assert-True (Get-MainWindow $status).visible 'hidden window became visible after second launch'

  Step 'Tray Quit exits the app gracefully'
  $status = Send-Control -Action 'hide'
  Assert-True (-not (Get-MainWindow $status).visible) 'window hidden before tray Quit'
  $quitCommand = @{ id = 'e2e-quit'; action = 'tray-quit' } | ConvertTo-Json -Compress
  [IO.File]::WriteAllText((Join-Path $controlDir 'command.json'), $quitCommand, $utf8NoBom)
  $watch = [Diagnostics.Stopwatch]::StartNew()
  while ($watch.Elapsed.TotalSeconds -lt $QuitTimeoutSeconds) {
    Start-Sleep -Milliseconds 300
    if ($script:mainProc.HasExited) { break }
  }
  Assert-True $script:mainProc.HasExited "main process exited within $QuitTimeoutSeconds s"
  Assert-Equal $script:mainProc.ExitCode 0 'main process exit code is 0'
  $deadline = (Get-Date).AddSeconds(8)
  do {
    Start-Sleep -Milliseconds 300
    $leftOver = @(Get-OpenCodeInstallProcesses -InstallDir $installRoot)
  } while ($leftOver.Count -gt 0 -and (Get-Date) -lt $deadline)
  Assert-Equal $leftOver.Count 0 'no test-copy OpenCode processes remain'

  Step 'Checking the tray hook log'
  $logText = Get-Content -LiteralPath $logPath -Raw
  foreach ($needle in @(
      '"event":"tray created"',
      '"event":"main window tracked"',
      '"source":"preload-bootstrap"',
      '"event":"close intercepted; hiding to tray"',
      '"event":"tray icon loaded"',
      '"event":"quit requested from tray"',
      '"event":"quit held for OpenCode notice; auto-confirming Quit"',
      '"event":"allowing window close during quit"',
      '"event":"will-quit; app is exiting"'
    )) {
    Assert-True ($logText.Contains($needle)) "log contains $needle"
  }
  Assert-True (-not $logText.Contains('"event":"failed')) 'log has no failure events'
  Assert-True (-not $logText.Contains('could not')) 'log has no "could not" fallbacks'

  Step 'Restore returns app.asar to its original checksum'
  & $node $patchScript restore --install-dir $installRoot --quiet
  Assert-Equal $LASTEXITCODE 0 'restore exit code'
  $restored = Get-OpenCodeTrayStatus -NodePath $node -PatchScript $patchScript -InstallDir $installRoot
  Assert-True (-not $restored.patched) 'app.asar is unpatched after restore'
  Assert-True (-not $restored.corrupted) 'app.asar is not corrupted'
  Assert-True (-not (Test-Path -LiteralPath $restored.backupDir)) 'backup folder removed'
  Assert-Equal $restored.sha256 $expectedOriginalSha 'restored app.asar matches pre-patch checksum'

  $script:passed = $true
  Write-Host ''
  Write-Host "All $($script:step) e2e steps passed."
} catch {
  $script:failure = $_
  Write-Host ''
  Write-Host "E2E FAILED: $($_.Exception.Message)" -ForegroundColor Red
} finally {
  if ($null -ne $script:mainProc -and -not $script:mainProc.HasExited) {
    try { $script:mainProc.Kill() } catch { }
  }
  $stray = @(Get-OpenCodeInstallProcesses -InstallDir $installRoot)
  if ($stray.Count -gt 0) {
    $stray | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 500
  }
  if (-not $KeepFiles) {
    Start-Sleep -Milliseconds 300
    foreach ($path in @($dataRoot, $controlDir, $controlSecondDir, $installRoot)) {
      try { if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Recurse -Force } } catch { }
    }
    try {
      if ((Test-Path -LiteralPath $workRoot) -and -not (Get-ChildItem -LiteralPath $workRoot -Force)) {
        Remove-Item -LiteralPath $workRoot -Force
      }
    } catch { }
  }
}
if ($null -ne $script:failure) { throw $script:failure }
