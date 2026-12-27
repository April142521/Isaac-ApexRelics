<#
.SYNOPSIS
    Stages Apex Relics runtime files and builds a verified release zip archive.
#>
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$ModRoot = $PSScriptRoot
$DistRoot = Join-Path $ModRoot 'dist'
$StageDir = Join-Path $DistRoot 'ApexRelics'
$ArchivesDir = Join-Path (Split-Path -Parent $ModRoot) 'archives'
$ZipPath = Join-Path $ArchivesDir 'ApexRelics-v0.1.0-vertical-slice.zip'

$RuntimeItems = @(
    'metadata.xml',
    'main.lua',
    'content',
    'resources',
    'scripts'
)

Write-Host "[build] Mod root: $ModRoot"
Write-Host "[build] Staging directory: $StageDir"
Write-Host "[build] Archive output: $ZipPath"

if (Test-Path -LiteralPath $DistRoot) {
    Remove-Item -LiteralPath $DistRoot -Recurse -Force
}
New-Item -ItemType Directory -Path $StageDir -Force | Out-Null

foreach ($item in $RuntimeItems) {
    $src = Join-Path $ModRoot $item
    if (-not (Test-Path -LiteralPath $src)) {
        throw "Missing required runtime item: $src"
    }
    $dst = Join-Path $StageDir $item
    Copy-Item -LiteralPath $src -Destination $dst -Recurse -Force
}

if (-not (Test-Path -LiteralPath $ArchivesDir)) {
    New-Item -ItemType Directory -Path $ArchivesDir -Force | Out-Null
}
if (Test-Path -LiteralPath $ZipPath) {
    Remove-Item -LiteralPath $ZipPath -Force
}

Compress-Archive -Path $StageDir -DestinationPath $ZipPath -Force

if (-not (Test-Path -LiteralPath $ZipPath)) {
    throw "Archive was not created: $ZipPath"
}

Add-Type -AssemblyName System.IO.Compression.FileSystem

$ForbiddenPatterns = @(
    '(^|/)DEVLOG\.md$',
    '(^|/)docs(/|$)',
    '(^|/)tests(/|$)',
    '(^|/)tools(/|$)',
    '(^|/)\.git(/|$)',
    '(^|/)\.gitignore$',
    '(^|/)build\.ps1$',
    '(^|/)\.superpowers(/|$)'
)

$RequiredEntries = New-Object 'System.Collections.Generic.List[string]'
@(
    'ApexRelics/metadata.xml',
    'ApexRelics/main.lua',
    'ApexRelics/content/items.xml',
    'ApexRelics/scripts/items/normal/01_isaac.lua',
    'ApexRelics/scripts/items/normal/02_magdalene.lua',
    'ApexRelics/scripts/items/normal/11_lost.lua',
    'ApexRelics/scripts/items/tainted/18_t_isaac.lua',
    'ApexRelics/scripts/items/tainted/20_t_cain.lua',
    'ApexRelics/scripts/items/tainted/28_t_lost.lua'
) | ForEach-Object { $RequiredEntries.Add($_) }

[xml]$ItemsXml = Get-Content -LiteralPath (Join-Path $ModRoot 'content\items.xml') -Encoding UTF8
$GfxEntries = @($ItemsXml.items.passive | ForEach-Object { $_.gfx })
if ($GfxEntries.Count -ne 34) {
    throw "Expected 34 <passive> entries in content/items.xml, found $($GfxEntries.Count)"
}
foreach ($gfx in $GfxEntries) {
    $RequiredEntries.Add("ApexRelics/resources/gfx/items/collectibles/$gfx")
}

$EntrySet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
$Violations = New-Object 'System.Collections.Generic.List[string]'
$TotalEntries = 0

$Zip = [System.IO.Compression.ZipFile]::OpenRead($ZipPath)
try {
    foreach ($entry in $Zip.Entries) {
        $norm = $entry.FullName -replace '\\', '/'
        $TotalEntries++
        [void]$EntrySet.Add($norm)

        foreach ($pattern in $ForbiddenPatterns) {
            if ($norm -match $pattern) {
                $Violations.Add("Forbidden entry in archive: $norm (matched $pattern)")
                break
            }
        }
    }
}
finally {
    $Zip.Dispose()
}

foreach ($req in $RequiredEntries) {
    if (-not $EntrySet.Contains($req)) {
        $Violations.Add("Missing required entry in archive: $req")
    }
}

if ($Violations.Count -gt 0) {
    Write-Error ("[build] ARCHIVE VERIFICATION FAILED ($($Violations.Count) violation(s)):`n  - " + ($Violations -join "`n  - "))
    exit 1
}

$ZipInfo = Get-Item -LiteralPath $ZipPath
Write-Host "[build] PASS: $ZipPath ($($ZipInfo.Length) bytes, $TotalEntries entries, $($RequiredEntries.Count) required entries verified, 0 forbidden entries)."
exit 0
