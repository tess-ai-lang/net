# Tess.Net L2 plugin package build script (tessc 0.6.7)
#
# Usage (Windows PowerShell 5.1 / PowerShell 7+; other platforms may use pwsh):
#   powershell -ExecutionPolicy Bypass -File deploy/build.ps1
#   powershell -ExecutionPolicy Bypass -File deploy/build.ps1 -Version 0.2.0
#
# The script only organizes parameters, copies plugin source files and calls tessc:
#   1. select the backend (win / posix) for the host platform
#   2. copy lib/net/common.tess + lib/net/<backend>.tess into packages/
#   3. render packages/tess.net.tess from deploy/plugin_exports.tess (version / platform)
#   4. write root tess.toml and package tess.toml ([plugins.tess_net] uses tlb, v0.6.7)
#   5. call `tessc build --plugin-mode=dynamic` to build the standalone tess.net.tlb and
#      refresh tess.net.tessabi.json / tess_net.h from the archive
#   6. call `tessc check`; best-effort `tessc build --lib` for the cdylib
#   7. assemble deploy/output/tess.net-<version>-<platform>/
#
# Note: tessc 0.6.7 `build --lib` still rejects multi-file cdylib roots (root module
# `import` reports E3001), so the cdylib build is best-effort and deploy/tess.net.tessabi.json
# remains the checked-in ABI seed fallback; the `.tlb` dedicated library is built via
# `build --plugin-mode=dynamic <source.tess>` (v0.6.7 independent plugin library build).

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

function Read-TlbEntry([string]$TlbPath, [string]$EntryName) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
    $zip = [System.IO.Compression.ZipFile]::OpenRead($TlbPath)
    try {
        $entry = $zip.Entries | Where-Object { $_.FullName -eq $EntryName } | Select-Object -First 1
        if ($null -eq $entry) {
            return $null
        }
        $stream = $entry.Open()
        try {
            $reader = New-Object System.IO.StreamReader($stream, [System.Text.Encoding]::UTF8)
            try {
                return $reader.ReadToEnd()
            } finally {
                $reader.Dispose()
            }
        } finally {
            $stream.Dispose()
        }
    } finally {
        $zip.Dispose()
    }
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
$PackageHeader = Join-Path $PackageDir "tess_net.h"
$PackageTlb = Join-Path $PackageDir "tess.net.tlb"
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

function Get-Manifest([string]$RootPath, [string]$TlbPath) {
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
tlb = "$TlbPath"
"@
}

$PackageManifestText = Get-Manifest "tess.net.tess" "tess.net.tlb"
Write-Utf8 $RootManifest (Get-Manifest "packages/tess.net.tess" "packages/tess.net.tlb")

# ---- ABI seed fallback (used until the .tlb build refreshes the contract) ----

$SeedAbi = Join-Path $PSScriptRoot "tess.net.tessabi.json"
if (Test-Path $SeedAbi) {
    Copy-Item -Force $SeedAbi $PackageAbi
}

# ---- Call tessc ----

$TlbBuilt = $false
$Tessc = Get-Command tessc -ErrorAction SilentlyContinue
if ($null -eq $Tessc) {
    if (-not $SkipCheck) {
        throw "tessc not found in PATH"
    }
    Write-Warning "tessc not found in PATH; skipped library build and checks."
} else {
    # tessc matches --plugin-mode input against manifest paths relative to the manifest
    # directory, so run from the repo root with the manifest's relative source path.
    Push-Location $RepoRoot
    try {
        # ---- Standalone .tlb dedicated library (v0.6.7) ----
        if (Test-Path $PackageTlb) {
            Remove-Item -Force $PackageTlb
        }
        if (Test-Path $PackageHeader) {
            Remove-Item -Force $PackageHeader
        }
        & tessc build --plugin-mode=dynamic -o $PackageTlb "packages/tess.net.tess"
        if ($LASTEXITCODE -eq 0 -and (Test-Path $PackageTlb)) {
            $tlbAbi = Read-TlbEntry $PackageTlb "tess_net.tessabi.json"
            if ($null -ne $tlbAbi -and $tlbAbi.Length -gt 0) {
                Write-Utf8 $PackageAbi $tlbAbi
                $TlbBuilt = $true
                $tlbHeader = Read-TlbEntry $PackageTlb "tess_net.h"
                if ($null -ne $tlbHeader -and $tlbHeader.Length -gt 0) {
                    Write-Utf8 $PackageHeader $tlbHeader
                }
            }
        }
        if ($TlbBuilt) {
            & tessc abi verify $PackageAbi
            if ($LASTEXITCODE -ne 0) {
                throw "tessc abi verify failed for $PackageAbi"
            }
        } else {
            if (Test-Path $PackageAbi) {
                Write-Warning "tessc build --plugin-mode=dynamic produced no usable tess.net.tlb (tessc 0.6.7); using existing/seed ABI contract at $PackageAbi."
            } else {
                throw "tessc build --plugin-mode=dynamic failed and no ABI seed exists at $SeedAbi"
            }
        }

        if (-not $SkipCheck) {
            & tessc check lib tests examples "packages/tess.net.tess"
            if ($LASTEXITCODE -ne 0) {
                throw "tessc check failed"
            }
        }

        # ---- Best-effort cdylib build (multi-file root still unsupported by --lib) ----
        if (Test-Path $PackageLib) {
            Remove-Item -Force $PackageLib
        }
        $libBuildDir = Join-Path $OutputDir ".libbuild"
        if (Test-Path $libBuildDir) {
            Remove-Item -Recurse -Force $libBuildDir
        }
        New-Item -ItemType Directory -Path $libBuildDir -Force | Out-Null
        try {
            & tessc build --lib --manifest "tess.toml" -o $libBuildDir
            $generatedDir = Join-Path $libBuildDir "tess_net"
            $generatedAbi = Join-Path $generatedDir "tess_net.tessabi.json"
            $generatedLib = Join-Path $generatedDir $TesscLibName
            if (Test-Path $generatedLib) {
                Copy-Item -Force $generatedLib $PackageLib
            }
            if (-not $TlbBuilt -and (Test-Path $generatedAbi)) {
                Copy-Item -Force $generatedAbi $PackageAbi
            }
        } finally {
            Remove-Item -Recurse -Force $libBuildDir -ErrorAction SilentlyContinue
        }
        if (-not (Test-Path $PackageLib)) {
            Write-Warning "tessc build --lib produced no $LibName (multi-file cdylib roots are unsupported in tessc 0.6.7, E3001); tess.net.tlb is the plugin library artifact."
        }
    } finally {
        Pop-Location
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
if (Test-Path $PackageTlb) {
    Copy-Item -Force $PackageTlb (Join-Path $ArtifactDir "tess.net.tlb")
}
if (Test-Path $PackageHeader) {
    Copy-Item -Force $PackageHeader (Join-Path $ArtifactDir "tess_net.h")
}
if (Test-Path $PackageLib) {
    Copy-Item -Force $PackageLib (Join-Path $ArtifactDir $LibName)
}
Write-Utf8 (Join-Path $ArtifactDir "tess.toml") $PackageManifestText

Write-Host "Tess.Net L2 plugin package built"
Write-Host "  version  : $Version"
Write-Host "  platform : $Platform ($Backend backend)"
Write-Host "  package  : $ArtifactDir"
Write-Host "  source   : $PackageSource (+ common.tess, backend.tess)"
Write-Host "  tlb      : $PackageTlb"
Write-Host "  header   : $PackageHeader"
Write-Host "  abi      : $PackageAbi"
Write-Host "  manifest : $RootManifest"
Write-Host "  exports  : $($ExportNames.Count) functions"
