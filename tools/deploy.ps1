# Copies the addon from this repo into a local WoW installation for testing.
# Generates the per-flavor TOC files (_Vanilla, _TBC, _Camelot) from the
# "## Interface-<Flavor>:" lines, the same way the BigWigs packager does.
#
# Usage: deploy.ps1 [forever|anniversary|both] [-WowRoot "F:\Juegos\World of Warcraft"]

param(
    [ValidateSet('', 'forever', 'anniversary', 'both')]
    [string]$Target = '',
    [string]$WowRoot = 'F:\Juegos\World of Warcraft'
)

$ErrorActionPreference = 'Stop'

$addonName = 'GearScoreTBCClassic'
$repoRoot = Split-Path -Parent $PSScriptRoot
$source = Join-Path $repoRoot $addonName
$baseToc = Join-Path $source "$addonName.toc"

$installs = [ordered]@{
    forever     = '_forever_'
    anniversary = '_anniversary_'
}

# "## Interface-<Key>:" line -> generated TOC suffix
$tocFlavors = [ordered]@{
    Classic = '_Vanilla'
    BCC     = '_TBC'
    Forever = '_Camelot'
}

if (-not (Test-Path $baseToc)) {
    throw "Addon TOC not found: $baseToc"
}

if (-not $Target) {
    Write-Host 'Where do you want to copy GearScoreTBCClassic?'
    Write-Host '  1) Forever'
    Write-Host '  2) Anniversary'
    Write-Host '  3) Both'
    switch (Read-Host 'Choose 1, 2 or 3') {
        '1' { $Target = 'forever' }
        '2' { $Target = 'anniversary' }
        '3' { $Target = 'both' }
        default { throw 'Invalid choice.' }
    }
}

$targets = if ($Target -eq 'both') { @($installs.Keys) } else { @($Target) }

$tocLines = Get-Content $baseToc
$cleanToc = $tocLines | Where-Object { $_ -notmatch '^## Interface-' }

foreach ($name in $targets) {
    $addonsDir = Join-Path $WowRoot "$($installs[$name])\Interface\AddOns"
    if (-not (Test-Path $addonsDir)) {
        Write-Warning "Skipping ${name}: folder not found ($addonsDir)"
        continue
    }

    $dest = Join-Path $addonsDir $addonName
    if (Test-Path $dest) {
        Remove-Item $dest -Recurse -Force
    }
    Copy-Item $source $dest -Recurse
    Copy-Item (Join-Path $repoRoot 'LICENSE') $dest -ErrorAction SilentlyContinue

    # Base TOC without the packager-only Interface-<Flavor> lines
    Set-Content -Path (Join-Path $dest "$addonName.toc") -Value $cleanToc -Encoding ASCII

    $created = @()
    foreach ($flavor in $tocFlavors.Keys) {
        $line = $tocLines | Where-Object { $_ -match "^## Interface-${flavor}:\s*(.+)$" } | Select-Object -First 1
        if ($line -and $line -match "^## Interface-${flavor}:\s*(.+)$") {
            $interface = $Matches[1].Trim()
            $flavorToc = $cleanToc -replace '^## Interface:.*$', "## Interface: $interface"
            $file = "$addonName$($tocFlavors[$flavor]).toc"
            Set-Content -Path (Join-Path $dest $file) -Value $flavorToc -Encoding ASCII
            $created += "$file ($interface)"
        }
    }

    Write-Host ""
    Write-Host "Copied to $dest" -ForegroundColor Green
    foreach ($c in $created) { Write-Host "  $c" }
}

Write-Host ""
Write-Host 'Done. Restart the game (or /reload if the addon was already installed).'
