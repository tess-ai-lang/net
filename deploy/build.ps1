# Tess.Net L2 plugin .tlb build script (tessc 0.6.7+)
#
# Usage (Windows PowerShell 5.1 / PowerShell 7+; other platforms may use pwsh):
#   powershell -File deploy/build.ps1 [-SourceDir src/net] [-OutputDir dist] [-Platform win|posix]
#
# Reads the version from `[package].version` in tess.toml and compiles
# <SourceDir>/tess.net.tess into <OutputDir>/tess.net.<version>.tlb.
# Any failure aborts the build.
#
# Platform backends:
#   - win   : build directly from <SourceDir>/tess.net.tess (imports win.tess).
#   - posix : stage sources in a temp directory, replace win.tess with posix.tess,
#             swap the package_platform literal to posix-x64, and build there.

param(
    [string]$SourceDir = "src/net",
    [string]$OutputDir = "dist",
    [ValidateSet("win", "posix")]
    [string]$Platform = $(if ($env:OS -eq "Windows_NT") { "win" } else { "posix" })
)

$ErrorActionPreference = "Stop"
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
if (-not [System.IO.Path]::IsPathRooted($SourceDir)) {
    $SourceDir = Join-Path $RepoRoot $SourceDir
}
if (-not [System.IO.Path]::IsPathRooted($OutputDir)) {
    $OutputDir = Join-Path $RepoRoot $OutputDir
}

if ($null -eq (Get-Command tessc -ErrorAction SilentlyContinue)) {
    throw "tessc not found in PATH"
}

$Manifest = Join-Path $RepoRoot "tess.toml"
if (-not (Test-Path $Manifest)) {
    throw "manifest not found: $Manifest"
}
$ManifestText = Get-Content -Raw -Encoding UTF8 $Manifest
if ($ManifestText -notmatch '(?m)^\s*version\s*=\s*"([^"]+)"\s*$') {
    throw "version not found in [package] section of $Manifest"
}
$Version = $Matches[1]

$Source = Join-Path $SourceDir "tess.net.tess"
if (-not (Test-Path $Source)) {
    throw "plugin source not found: $Source"
}
$Tlb = Join-Path $OutputDir "tess.net.$Version.tlb"
New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null

$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Get-RelativePathOrFull([string]$Root, [string]$Path) {
    $rootFull = (Resolve-Path $Root).Path.TrimEnd("\") + "\"
    $pathFull = [System.IO.Path]::GetFullPath($Path)
    if ($pathFull.StartsWith($rootFull, [System.StringComparison]::OrdinalIgnoreCase)) {
        return $pathFull.Substring($rootFull.Length).Replace("\", "/")
    }
    return $pathFull
}

if ($Platform -eq "win") {
    # tessc matches --plugin-mode inputs against the manifest, so use repo-relative paths.
    $SourceRel = Get-RelativePathOrFull $RepoRoot $Source
    $TlbRel = Get-RelativePathOrFull $RepoRoot $Tlb
    if (Test-Path $Tlb) {
        Remove-Item -Force $Tlb
    }
    Push-Location $RepoRoot
    try {
        & tessc build --plugin-mode=dynamic -o $TlbRel $SourceRel
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path $Tlb)) {
            throw "tessc build --plugin-mode=dynamic failed"
        }
    } finally {
        Pop-Location
    }
} else {
    $Stage = Join-Path ([System.IO.Path]::GetTempPath()) ("tess-net-plugin-" + [System.Guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path (Join-Path $Stage "src/net") -Force | Out-Null
    try {
        Copy-Item (Join-Path $SourceDir "*.tess") (Join-Path $Stage "src/net")
        Copy-Item (Join-Path $SourceDir "posix.tess") (Join-Path $Stage "src/net/win.tess") -Force

        $StagedRoot = Join-Path $Stage "src/net/tess.net.tess"
        $StagedText = [System.IO.File]::ReadAllText($StagedRoot)
        $StagedText = $StagedText.Replace('return "win-x64";', 'return "posix-x64";')
        [System.IO.File]::WriteAllText($StagedRoot, $StagedText, $Utf8NoBom)

        $StagedManifest = $ManifestText -replace '(?m)^(\s*root\s*=\s*)"[^"]*"', '$1"src/net/tess.net.tess"' `
            -replace '(?m)^(\s*tlb\s*=\s*)"[^"]*"', '$1"tess.net.tlb"'
        [System.IO.File]::WriteAllText((Join-Path $Stage "tess.toml"), $StagedManifest, $Utf8NoBom)

        $StagedTlb = Join-Path $Stage "tess.net.tlb"
        Push-Location $Stage
        try {
            & tessc build --plugin-mode=dynamic -o "tess.net.tlb" "src/net/tess.net.tess"
            if ($LASTEXITCODE -ne 0 -or -not (Test-Path $StagedTlb)) {
                throw "tessc build --plugin-mode=dynamic failed (posix staging)"
            }
        } finally {
            Pop-Location
        }
        Move-Item -Force $StagedTlb $Tlb
    } finally {
        if (Test-Path $Stage) {
            Remove-Item -Recurse -Force $Stage
        }
    }
}

Write-Host "Tess.Net L2 plugin .tlb built"
Write-Host "  platform : $Platform"
Write-Host "  version  : $Version"
Write-Host "  tlb      : $Tlb"
Write-Host "  size     : $((Get-Item $Tlb).Length) bytes"
