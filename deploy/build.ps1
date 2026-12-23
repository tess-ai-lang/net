# Tess.Net L2 plugin package build script
#
# Usage (Windows PowerShell 5.1 / PowerShell 7+; other platforms may use pwsh):
#   powershell -ExecutionPolicy Bypass -File deploy/build.ps1
#   powershell -ExecutionPolicy Bypass -File deploy/build.ps1 -Version 0.2.0
#
# The script only organizes parameters, copies plugin source files and calls tessc:
#   1. select the backend (win / posix) for the host platform
#   2. copy lib/net/common.tess + lib/net/<backend>.tess into packages/
#   3. render packages/tess.net.tess from deploy/plugin_exports.tess (version / platform)
#   4. write root tess.toml and package tess.toml
#   5. call `tessc check` and `tessc build --lib`, refreshing ABI / library when produced
#   6. assemble deploy/output/tess.net-<version>-<platform>/
#
# Note: tessc 0.6.2 `build --lib` does not resolve imports from the root module yet
# (multi-file cdylib root reports E3001), so the ABI refresh waits for a tessc upgrade;
# until then deploy/tess.net.tessabi.json is used as the checked-in ABI contract seed.

param(
    [string]$Version = "",
    [string]$OutputDir = "",
    [string]$PackageDir = "",
    [switch]$SkipCheck
)

$ErrorActionPreference = "Stop"
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$LibDir = Join-Path (Join-Path $RepoRoot "lib") "net"
$Utf8 = New-Object System.Text.UTF8Encoding($false)

function Read-Utf8([string]$Path) {
    return [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
}

function Write-Utf8([string]$Path, [string]$Text) {
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    [System.IO.File]::WriteAllText($Path, $Text, $Utf8)
}

# ---- Parameters: version / platform / paths ----

if ([string]::IsNullOrWhiteSpace($Version)) {
    $versionFile = Join-Path $RepoRoot "VERSION"
    if (Test-Path $versionFile) {
        $Version = (Read-Utf8 $versionFile).Trim()
    }
    if ([string]::IsNullOrWhiteSpace($Version)) {
        $Version = "0.1.0"
    }
} else {
    $Version = $Version.Trim()
}
if ($Version -notmatch '^\d+\.\d+\.\d+([-+][0-9A-Za-z.\-]+)?$') {
    throw "invalid version '$Version': expected semver like 1.2.3 or 1.2.3-beta.1"
}

$IsWin = if (Test-Path variable:IsWindows) { [bool]$IsWindows } else { $env:OS -eq "Windows_NT" }
if ($IsWin) {
    $Backend = "win"
    $Platform = "win-x64"
    $LibName = "tess.net.dll"
    $TesscLibName = "tess_net.dll"
} else {
    $Backend = "posix"
    $Platform = "posix-x64"
    $LibName = "tess.net.so"
    $TesscLibName = "tess_net.so"
}

if ([string]::IsNullOrWhiteSpace($OutputDir)) {
    $OutputDir = Join-Path (Join-Path $RepoRoot "deploy") "output"
}
if ([string]::IsNullOrWhiteSpace($PackageDir)) {
    $PackageDir = Join-Path $RepoRoot "packages"
}
$ArtifactDir = Join-Path $OutputDir "tess.net-$Version-$Platform"
$PackageSource = Join-Path $PackageDir "tess.net.tess"
$PackageCommon = Join-Path $PackageDir "common.tess"
$PackageBackend = Join-Path $PackageDir "backend.tess"
$PackageAbi = Join-Path $PackageDir "tess.net.tessabi.json"
$PackageLib = Join-Path $PackageDir $LibName
$RootManifest = Join-Path $RepoRoot "tess.toml"

# ---- Assemble plugin sources (multi-file modules) ----

Copy-Item -Force (Join-Path $LibDir "common.tess") $PackageCommon
Copy-Item -Force (Join-Path $LibDir "$Backend.tess") $PackageBackend
$Source = (Read-Utf8 (Join-Path $PSScriptRoot "plugin_exports.tess")).Replace("__VERSION__", $Version).Replace("__PLATFORM__", $Platform)
Write-Utf8 $PackageSource $Source

$ExportNames = [regex]::Matches($Source, '(?m)^pub\s+fn\s+([A-Za-z_][A-Za-z0-9_]*)\s*\(') |
    ForEach-Object { $_.Groups[1].Value } |
    Select-Object -Unique
$ExportLines = ($ExportNames | ForEach-Object { "$_ = { symbol = `"tess_net_$_`" }" }) -join "`n"

function Get-Manifest([string]$RootPath, [string]$AbiPath, [string]$SourcePath) {
    return @"
[package]
name = "tess_net"
version = "$Version"

[lib]
kind = "cdylib"
root = "$RootPath"
abi = "c"
abi-version = 1

[lib.exports]
$ExportLines

[build]
plugin-mode = "static"

[plugins.tess_net]
abi = "$AbiPath"
source = "$SourcePath"
"@
}

$PackageManifestText = Get-Manifest "tess.net.tess" "tess.net.tessabi.json" "tess.net.tess"
Write-Utf8 $RootManifest (Get-Manifest "packages/tess.net.tess" "packages/tess.net.tessabi.json" "packages/tess.net.tess")

# ---- ABI contract seed (auto-refreshed once tessc supports multi-file --lib) ----

$SeedAbi = Join-Path $PSScriptRoot "tess.net.tessabi.json"
if (Test-Path $SeedAbi) {
    Copy-Item -Force $SeedAbi $PackageAbi
}

# ---- Call tessc ----

$Tessc = Get-Command tessc -ErrorAction SilentlyContinue
if ($null -eq $Tessc) {
    if (-not $SkipCheck) {
        throw "tessc not found in PATH"
    }
    Write-Warning "tessc not found in PATH; skipped check and library build."
} else {
    if (-not $SkipCheck) {
        & tessc check lib tests examples $PackageSource
        if ($LASTEXITCODE -ne 0) {
            throw "tessc check failed"
        }
    }
    $libBuildDir = Join-Path $OutputDir ".libbuild"
    if (Test-Path $libBuildDir) {
        Remove-Item -Recurse -Force $libBuildDir
    }
    New-Item -ItemType Directory -Path $libBuildDir -Force | Out-Null
    $built = $false
    try {
        & tessc build --lib --manifest $RootManifest -o $libBuildDir
        $generatedDir = Join-Path $libBuildDir "tess_net"
        $generatedAbi = Join-Path $generatedDir "tess_net.tessabi.json"
        $generatedLib = Join-Path $generatedDir $TesscLibName
        if (Test-Path $generatedAbi) {
            Copy-Item -Force $generatedAbi $PackageAbi
            $built = $true
            if (Test-Path $generatedLib) {
                Copy-Item -Force $generatedLib $PackageLib
            }
        }
    } finally {
        Remove-Item -Recurse -Force $libBuildDir -ErrorAction SilentlyContinue
    }
    if (-not $built) {
        if (Test-Path $PackageAbi) {
            Write-Warning "tessc build --lib produced no tessabi.json (multi-file roots unsupported in tessc 0.6.2, waiting for upgrade); using existing ABI contract."
        } else {
            throw "tessc build --lib produced no tessabi.json and no ABI seed exists at $SeedAbi"
        }
    }
}

# ---- Write versioned package directory ----

if (Test-Path $ArtifactDir) {
    Remove-Item -Recurse -Force $ArtifactDir
}
New-Item -ItemType Directory -Path $ArtifactDir -Force | Out-Null
Copy-Item -Force $PackageSource (Join-Path $ArtifactDir "tess.net.tess")
Copy-Item -Force $PackageCommon (Join-Path $ArtifactDir "common.tess")
Copy-Item -Force $PackageBackend (Join-Path $ArtifactDir "backend.tess")
Copy-Item -Force $PackageAbi (Join-Path $ArtifactDir "tess.net.tessabi.json")
if (Test-Path $PackageLib) {
    Copy-Item -Force $PackageLib (Join-Path $ArtifactDir $LibName)
}
Write-Utf8 (Join-Path $ArtifactDir "tess.toml") $PackageManifestText

Write-Host "Tess.Net L2 plugin package built"
Write-Host "  version  : $Version"
Write-Host "  platform : $Platform ($Backend backend)"
Write-Host "  package  : $ArtifactDir"
Write-Host "  source   : $PackageSource (+ common.tess, backend.tess)"
Write-Host "  abi      : $PackageAbi"
Write-Host "  manifest : $RootManifest"
Write-Host "  exports  : $($ExportNames.Count) functions"
