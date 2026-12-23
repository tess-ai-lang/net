# Tess.Net L2 plugin .tlb build script (tessc 0.6.7+)
#
# Usage (Windows PowerShell 5.1 / PowerShell 7+; other platforms may use pwsh):
#   powershell -File deploy/build.ps1 [-PackageDir packages]
#
# Calls `tessc build --plugin-mode=dynamic` to compile <PackageDir>/tess.net.tess
# into <PackageDir>/tess.net.tlb. Any failure aborts the build.

param(
    [string]$PackageDir = "packages"
)

$ErrorActionPreference = "Stop"
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
if (-not [System.IO.Path]::IsPathRooted($PackageDir)) {
    $PackageDir = Join-Path $RepoRoot $PackageDir
}
$Source = Join-Path $PackageDir "tess.net.tess"
$Tlb = Join-Path $PackageDir "tess.net.tlb"

# tessc matches --plugin-mode inputs against the manifest, so use repo-relative paths.
$RelDir = (Resolve-Path -Relative $PackageDir).Replace("\", "/").TrimStart(".", "/")
$SourceRel = "$RelDir/tess.net.tess"
$TlbRel = "$RelDir/tess.net.tlb"

if ($null -eq (Get-Command tessc -ErrorAction SilentlyContinue)) {
    throw "tessc not found in PATH"
}
if (-not (Test-Path $Source)) {
    throw "plugin source not found: $Source"
}

Push-Location $RepoRoot
try {
    if (Test-Path $Tlb) {
        Remove-Item -Force $Tlb
    }
    & tessc build --plugin-mode=dynamic -o $TlbRel $SourceRel
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path $Tlb)) {
        throw "tessc build --plugin-mode=dynamic failed"
    }
} finally {
    Pop-Location
}

Write-Host "Tess.Net L2 plugin .tlb built"
Write-Host "  tlb    : $Tlb"
Write-Host "  size   : $((Get-Item $Tlb).Length) bytes"
