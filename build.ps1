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
$ZipPath = Join-Path $ArchivesDir 'ApexRelics-v1.0.0.zip'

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

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$DistPrefixLen = $DistRoot.TrimEnd('\', '/').Length + 1
$StageFiles = @(Get-ChildItem -LiteralPath $StageDir -File -Recurse | Sort-Object FullName)
$ZipWriter = [System.IO.Compression.ZipFile]::Open($ZipPath, [System.IO.Compression.ZipArchiveMode]::Create)
try {
    foreach ($file in $StageFiles) {
        $relPath = $file.FullName.Substring($DistPrefixLen).Replace('\', '/')
        [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
            $ZipWriter,
            $file.FullName,
            $relPath,
            [System.IO.Compression.CompressionLevel]::Optimal
        )
    }
}
finally {
    $ZipWriter.Dispose()
}

if (-not (Test-Path -LiteralPath $ZipPath)) {
    throw "Archive was not created: $ZipPath"
}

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
    'ApexRelics/content/itempools.xml',
    'ApexRelics/content/giantbook.xml',
    'ApexRelics/content/sounds.xml',
    'ApexRelics/content/gfx/death_items.anm2',
    'ApexRelics/content/gfx/apex_death_items.png',
    'ApexRelics/scripts/core/altar_manager.lua',
    'ApexRelics/scripts/core/base_stats.lua',
    'ApexRelics/scripts/core/compat.lua',
    'ApexRelics/scripts/core/eid_integration.lua',
    'ApexRelics/scripts/core/mcm_config.lua',
    'ApexRelics/scripts/core/pool_manager.lua',
    'ApexRelics/scripts/core/q5_vfx.lua',
    'ApexRelics/scripts/core/registry.lua',
    'ApexRelics/scripts/core/save_manager.lua',
    'ApexRelics/scripts/core/utils.lua',
    'ApexRelics/scripts/items/normal/01_isaac.lua',
    'ApexRelics/scripts/items/normal/02_magdalene.lua',
    'ApexRelics/scripts/items/normal/03_cain.lua',
    'ApexRelics/scripts/items/normal/04_judas.lua',
    'ApexRelics/scripts/items/normal/05_bluebaby.lua',
    'ApexRelics/scripts/items/normal/06_eve.lua',
    'ApexRelics/scripts/items/normal/07_samson.lua',
    'ApexRelics/scripts/items/normal/08_azazel.lua',
    'ApexRelics/scripts/items/normal/09_lazarus.lua',
    'ApexRelics/scripts/items/normal/10_eden.lua',
    'ApexRelics/scripts/items/normal/11_lost.lua',
    'ApexRelics/scripts/items/normal/12_lilith.lua',
    'ApexRelics/scripts/items/normal/13_keeper.lua',
    'ApexRelics/scripts/items/normal/14_apollyon.lua',
    'ApexRelics/scripts/items/normal/15_forgotten.lua',
    'ApexRelics/scripts/items/normal/16_bethany.lua',
    'ApexRelics/scripts/items/normal/17_jacob_esau.lua',
    'ApexRelics/scripts/items/tainted/18_t_isaac.lua',
    'ApexRelics/scripts/items/tainted/19_t_magdalene.lua',
    'ApexRelics/scripts/items/tainted/20_t_cain.lua',
    'ApexRelics/scripts/items/tainted/21_t_judas.lua',
    'ApexRelics/scripts/items/tainted/22_t_bluebaby.lua',
    'ApexRelics/scripts/items/tainted/23_t_eve.lua',
    'ApexRelics/scripts/items/tainted/24_t_samson.lua',
    'ApexRelics/scripts/items/tainted/25_t_azazel.lua',
    'ApexRelics/scripts/items/tainted/26_t_lazarus.lua',
    'ApexRelics/scripts/items/tainted/27_t_eden.lua',
    'ApexRelics/scripts/items/tainted/28_t_lost.lua',
    'ApexRelics/scripts/items/tainted/29_t_lilith.lua',
    'ApexRelics/scripts/items/tainted/30_t_keeper.lua',
    'ApexRelics/scripts/items/tainted/31_t_apollyon.lua',
    'ApexRelics/scripts/items/tainted/32_t_forgotten.lua',
    'ApexRelics/scripts/items/tainted/33_t_bethany.lua',
    'ApexRelics/scripts/items/tainted/34_t_jacob.lua',
    'ApexRelics/resources/gfx/effects/apex_altar_base.anm2',
    'ApexRelics/resources/gfx/effects/apex_altar_base.png',
    'ApexRelics/resources/gfx/effects/apex_q5_aura.anm2',
    'ApexRelics/resources/gfx/effects/apex_q5_aura.png',
    'ApexRelics/resources/gfx/ui/apex_q5_badge.anm2',
    'ApexRelics/resources/gfx/ui/apex_q5_badge.png',
    'ApexRelics/resources/gfx/ui/giantbook/apex_awaken.anm2',
    'ApexRelics/resources/gfx/ui/giantbook/apex_awaken.png',
    'ApexRelics/resources/sfx/apex_altar_pay.wav',
    'ApexRelics/resources/sfx/apex_awaken.wav'
) | ForEach-Object { $RequiredEntries.Add($_) }

[xml]$ItemsXml = Get-Content -LiteralPath (Join-Path $ModRoot 'content\items.xml') -Encoding UTF8
$GfxEntries = @($ItemsXml.items.passive | ForEach-Object { $_.gfx })
if ($GfxEntries.Count -ne 34) {
    throw "Expected 34 <passive> entries in content/items.xml, found $($GfxEntries.Count)"
}
foreach ($gfx in $GfxEntries) {
    $RequiredEntries.Add("ApexRelics/resources/gfx/items/collectibles/$gfx")
}

$EntrySet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
$Violations = New-Object 'System.Collections.Generic.List[string]'
$TotalEntries = 0

$Zip = [System.IO.Compression.ZipFile]::OpenRead($ZipPath)
try {
    foreach ($entry in $Zip.Entries) {
        $rawName = $entry.FullName
        $TotalEntries++
        if ($rawName.Contains('\')) {
            $Violations.Add("Backslash in ZIP entry name (non-POSIX path): $rawName")
        }
        [void]$EntrySet.Add($rawName)

        $norm = $rawName -replace '\\', '/'
        foreach ($pattern in $ForbiddenPatterns) {
            if ($norm -match $pattern) {
                $Violations.Add("Forbidden entry in archive: $rawName (matched $pattern)")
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
    if (Test-Path -LiteralPath $ZipPath) {
        Remove-Item -LiteralPath $ZipPath -Force
    }
    throw ("[build] ARCHIVE VERIFICATION FAILED ($($Violations.Count) violation(s)):`n  - " + ($Violations -join "`n  - "))
}

$ZipInfo = Get-Item -LiteralPath $ZipPath
Write-Host "[build] PASS: $ZipPath ($($ZipInfo.Length) bytes, $TotalEntries entries, $($RequiredEntries.Count) required entries verified, 0 forbidden entries, POSIX '/' paths verified)."
exit 0
