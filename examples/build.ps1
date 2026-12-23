# Tess.Net examples executable build script (tessc 0.6.7+)
#
# Usage (Windows PowerShell 5.1 / PowerShell 7+; other platforms may use pwsh):
#   powershell -File examples/build.ps1 [-OutputDir dist]
#
# Run from anywhere; the script switches to the examples directory so that
# tessc picks up the project-local tess.toml manifest.
# Validates that the plugin .tlb referenced by tess.toml exists, then compiles
# src/main.tess in static plugin mode into <OutputDir>/<package.name>[.exe].
# Any failure aborts the build.

param(
    [string]$OutputDir = "dist"
)

$ErrorActionPreference = "Stop"
$ExamplesRoot = $PSScriptRoot
if (-not [System.IO.Path]::IsPathRooted($OutputDir)) {
    $OutputDir = Join-Path $ExamplesRoot $OutputDir
}

if ($null -eq (Get-Command tessc -ErrorAction SilentlyContinue)) {
    throw "tessc not found in PATH"
}

$Manifest = Join-Path $ExamplesRoot "tess.toml"
if (-not (Test-Path $Manifest)) {
    throw "manifest not found: $Manifest"
}
$ManifestText = Get-Content -Raw -Encoding UTF8 $Manifest
if ($ManifestText -notmatch '(?m)^\s*name\s*=\s*"([^"]+)"\s*$') {
    throw "package name not found in [package] section of $Manifest"
}
$PackageName = $Matches[1]
if ($ManifestText -notmatch '(?m)^\s*tlb\s*=\s*"([^"]+)"\s*$') {
    throw "plugin tlb not found in [plugins.*] section of $Manifest"
}
$TlbName = $Matches[1]
$Tlb = Join-Path $ExamplesRoot $TlbName
if (-not (Test-Path $Tlb)) {
    throw "plugin tlb not found: $Tlb (run 'deploy/build.ps1 -OutputDir examples' first)"
}

$Source = Join-Path $ExamplesRoot "src/main.tess"
if (-not (Test-Path $Source)) {
    throw "example source not found: $Source"
}

$ExeName = if ($env:OS -eq "Windows_NT") { "$PackageName.exe" } else { $PackageName }
$Exe = Join-Path $OutputDir $ExeName
New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
if (Test-Path $Exe) {
    Remove-Item -Force $Exe
}

Push-Location $ExamplesRoot
try {
    & tessc build --plugin-mode=static -o $Exe "src/main.tess"
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path $Exe)) {
        throw "tessc build failed"
    }
} finally {
    Pop-Location
}

Write-Host "Tess.Net examples executable built"
Write-Host "  package  : $PackageName"
Write-Host "  tlb      : $Tlb"
Write-Host "  exe      : $Exe"
Write-Host "  size     : $((Get-Item $Exe).Length) bytes"
