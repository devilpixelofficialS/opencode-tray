#Requires -Version 5.1
<#
.SYNOPSIS
Builds the OpenCode Tray release package (zip) and its SHA-256 checksum file.

.DESCRIPTION
Builds the tray hook, stages a clean copy of everything needed to install and
run OpenCode Tray, zips it as opencode-tray-v<Version>.zip (with a top-level
opencode-tray-<Version>/ folder), and writes SHA256SUMS.txt next to the zip.

The package contains the installer scripts, the prebuilt tray hook, the asar
tooling, assets, tests, README, LICENSE, CHANGELOG and .env.example. It does
not contain .git, AGENTS.md, .agents, assets/exports or other dev-only files.

.PARAMETER Version
Release version (semver, without a leading "v"), e.g. 1.0.0.

.PARAMETER OutputDir
Folder where the zip and SHA256SUMS.txt are written.
Default: <project>\assets\exports

.EXAMPLE
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\package-release.ps1 -Version 1.0.0
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)]
  [ValidatePattern('^\d+\.\d+\.\d+$')]
  [string]$Version,
  [string]$OutputDir = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')

$projectRoot = Split-Path -Parent $PSScriptRoot
if (-not $OutputDir) { $OutputDir = Join-Path $projectRoot 'assets\exports' }
$outputRoot = [IO.Path]::GetFullPath($OutputDir)
if (-not (Test-Path -LiteralPath $outputRoot)) {
  New-Item -ItemType Directory -Path $outputRoot -Force | Out-Null
}

$node = Get-NodeExePath
$buildScript = Join-Path $projectRoot 'src\hook\build.mjs'

Write-Host '[opencode-tray] Building tray hook...'
& $node $buildScript
if ($LASTEXITCODE -ne 0) { throw "Hook build failed (exit code $LASTEXITCODE)." }

$packageName = "opencode-tray-$Version"
$stageDir = Join-Path $outputRoot $packageName
$zipPath = Join-Path $outputRoot "opencode-tray-v$Version.zip"
$checksumPath = Join-Path $outputRoot 'SHA256SUMS.txt'

function Copy-ReleaseItem {
  param([string]$RelativePath)
  $source = Join-Path $projectRoot $RelativePath
  if (-not (Test-Path -LiteralPath $source)) { throw "Missing release input: $RelativePath" }
  $destination = Join-Path $stageDir $RelativePath
  $parent = Split-Path -Parent $destination
  if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
  Copy-Item -LiteralPath $source -Destination $destination -Recurse -Force
}

function Copy-ReleaseTree {
  param([string]$RelativeDir, [string[]]$Include)
  $sourceDir = Join-Path $projectRoot $RelativeDir
  foreach ($pattern in $Include) {
    Get-ChildItem -LiteralPath $sourceDir -Filter $pattern -File | ForEach-Object {
      Copy-ReleaseItem -RelativePath (Join-Path $RelativeDir $_.Name)
    }
  }
}

try {
  if (Test-Path -LiteralPath $stageDir) { Remove-Item -LiteralPath $stageDir -Recurse -Force }
  New-Item -ItemType Directory -Path $stageDir -Force | Out-Null

  # Top-level documentation and configuration
  foreach ($file in @('README.md', 'LICENSE', 'CHANGELOG.md', '.env.example')) {
    Copy-ReleaseItem -RelativePath $file
  }

  # Scripts
  Copy-ReleaseTree -RelativeDir 'scripts' -Include @('*.ps1', '*.vbs')

  # Node sources (asar tooling + hook source; src\styles is an unused scaffold)
  Copy-ReleaseTree -RelativeDir 'src\asar' -Include @('*.mjs')
  Copy-ReleaseTree -RelativeDir 'src\hook' -Include @('*.mjs')

  # Prebuilt hook bundle (built above)
  Copy-ReleaseItem -RelativePath 'dist\opencode-tray-hook.mjs'

  # Assets: icons, README artwork, manifests
  Copy-ReleaseTree -RelativeDir 'assets\icons' -Include @('*.ico', '*.png')
  Copy-ReleaseTree -RelativeDir 'assets\readme' -Include @('*.svg')
  foreach ($file in @('assets\ASSETS.md', 'assets\credits.txt')) {
    Copy-ReleaseItem -RelativePath $file
  }

  # Tests
  Copy-ReleaseTree -RelativeDir 'tests' -Include @('*.ps1')

  # GitHub workflows (referenced from the README)
  Copy-ReleaseTree -RelativeDir '.github\workflows' -Include @('*.yml')

  if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force }
  Add-Type -AssemblyName System.IO.Compression
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  # Build the archive manually so entry names always use forward slashes
  # (ZipFile.CreateFromDirectory writes backslashes on Windows .NET Framework).
  $archive = [IO.Compression.ZipFile]::Open($zipPath, [IO.Compression.ZipArchiveMode]::Create)
  try {
    $stageFull = [IO.Path]::GetFullPath($stageDir).TrimEnd('\')
    Get-ChildItem -LiteralPath $stageDir -Recurse -File | Sort-Object FullName | ForEach-Object {
      $relative = $_.FullName.Substring($stageFull.Length + 1).Replace('\', '/')
      $entryName = "$packageName/$relative"
      [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
        $archive, $_.FullName, $entryName, [IO.Compression.CompressionLevel]::Optimal)
    }
  } finally {
    $archive.Dispose()
  }

  $hash = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash.ToLowerInvariant()
  $lines = @("$hash  opencode-tray-v$Version.zip")
  [IO.File]::WriteAllLines($checksumPath, $lines, (New-Object System.Text.UTF8Encoding($false)))

  $zipItem = Get-Item -LiteralPath $zipPath
  $fileCount = @(Get-ChildItem -LiteralPath $stageDir -Recurse -File).Count

  Write-Host ''
  Write-Host "Release package ready for OpenCode Tray v$Version ($fileCount files)."
  Write-Host "  Package:  $zipPath ($([Math]::Round($zipItem.Length / 1KB, 1)) KB)"
  Write-Host "  Checksum: $checksumPath"
  Write-Host "  SHA-256:  $hash"
} finally {
  if (Test-Path -LiteralPath $stageDir) {
    Remove-Item -LiteralPath $stageDir -Recurse -Force -ErrorAction SilentlyContinue
  }
}
