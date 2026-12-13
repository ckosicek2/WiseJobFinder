# Validates the screen-risk files that resume-screen-risk writes (reports/screen/*.screen.json).
#
#   powershell -NoProfile -File tools/check-screen-risk.ps1            # every file
#   powershell -NoProfile -File tools/check-screen-risk.ps1 -Slug <slug>
#
# Exit 1 when a file is missing a field or uses a value outside the allowed words. It never reads or changes a score.
# Keep this file ASCII-only (Windows PowerShell 5.1 reads scripts as ANSI).
param([string]$Slug, [string]$Root)
$ErrorActionPreference = 'Stop'
if (-not $Root) { $Root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath }
$dir = Join-Path $Root 'reports/screen'
if (-not (Test-Path -LiteralPath $dir)) { Write-Host 'No screen-risk files yet.'; return }
$files = @(Get-ChildItem -LiteralPath $dir -Filter '*.screen.json' | Where-Object { -not $Slug -or $_.Name -eq "$Slug.screen.json" })
$lvl = @('low', 'medium', 'high'); $mt = @('strong', 'partial', 'weak'); $mg = @('clear', 'narrow', 'fails')
$dir3 = @('step-up', 'lateral', 'step-down', 'manager-to-ic'); $gp = @('none', 'small', 'large')
$problems = @()
foreach ($f in $files) {
    $n = $f.Name
    try { $j = Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json } catch { $problems += "$n is not valid JSON"; continue }
    foreach ($k in @('slug', 'company', 'title', 'lane', 'score', 'overall', 'confidence', 'level', 'title_family', 'domain', 'referral_advised', 'reasons')) { if ($null -eq $j.$k) { $problems += "$n is missing '$k'" } }
    if ($j.overall -and $lvl -notcontains "$($j.overall)") { $problems += "$n overall '$($j.overall)' is not low, medium or high" }
    if ($j.confidence -and $lvl -notcontains "$($j.confidence)") { $problems += "$n confidence '$($j.confidence)' is not low, medium or high" }
    if ($j.lane -and @('leadership', 'ic') -notcontains "$($j.lane)") { $problems += "$n lane '$($j.lane)' is not leadership or ic" }
    if ($j.level) {
        if ($dir3 -notcontains "$($j.level.direction)") { $problems += "$n level.direction '$($j.level.direction)' is not allowed" }
        if ($gp -notcontains "$($j.level.gap)") { $problems += "$n level.gap '$($j.level.gap)' is not none, small or large" }
    }
    if ($j.title_family -and $mt -notcontains "$($j.title_family.match)") { $problems += "$n title_family.match '$($j.title_family.match)' is not strong, partial or weak" }
    if ($j.domain -and $mt -notcontains "$($j.domain.match)") { $problems += "$n domain.match '$($j.domain.match)' is not strong, partial or weak" }
    foreach ($np in @($j.narrow_passes)) { if ($np -and $mg -notcontains "$($np.margin)") { $problems += "$n narrow pass $($np.item) margin '$($np.margin)' is not clear, narrow or fails" } }
    if (@($j.reasons).Count -lt 1) { $problems += "$n has no reasons" }
    if ("$($j | ConvertTo-Json -Depth 8)" -match '[\w.+-]+@[\w-]+\.[\w.]+|\b\d{3}[-. ]\d{3}[-. ]\d{4}\b') { $problems += "$n looks like it contains an email address or phone number" }
}
foreach ($p in $problems) { Write-Host "PROBLEMS  $p" }
if ($problems.Count -gt 0) { exit 1 }
Write-Host "OK  $($files.Count) screen-risk file(s)"
