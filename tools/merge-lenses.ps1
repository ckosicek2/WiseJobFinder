# Merges the three review-panel lens files into one compact file for the chair, and scores each lens on its own.
#
#   powershell -NoProfile -File tools/merge-lenses.ps1 -Slug <slug> -Requirements jobs/<job>.requirements.json
#
# Reads reports/panel/<slug>.optimist.json, .skeptic.json and .ambitious.json (each lens grades every requirement item),
# splits the items into consensus (all three statuses equal) and disputed, scores each lens with
# tools/score-review.ps1 -ScoreOnly, and writes reports/panel/<slug>.merge.json. Keep this file ASCII-only.
param(
    [Parameter(Mandatory = $true)][string]$Slug,
    [Parameter(Mandatory = $true)][string]$Requirements,
    [string]$Root
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
if (-not $Root) { $Root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath }
$inv = [System.Globalization.CultureInfo]::InvariantCulture
$utf8 = New-Object System.Text.UTF8Encoding($false)
function Read-Json([string]$path) { return (Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json) }

$lenses = @('optimist', 'skeptic', 'ambitious')
$dir = Join-Path $Root 'reports/panel'
$req = Read-Json (Join-Path $Root $Requirements)
$items = @($req.items)
$valid = @('Met', 'Partial', 'Missing')

# ---------- load and validate the three lens files ----------
$problems = @()
$data = @{}
foreach ($ln in $lenses) {
    $p = Join-Path $dir "$Slug.$ln.json"
    if (-not (Test-Path -LiteralPath $p)) { $problems += "missing file reports/panel/$Slug.$ln.json"; continue }
    $d = Read-Json $p
    $gm = @{}
    foreach ($g in @($d.grades)) { if ($g) { $gm["$($g.id)"] = $g } }
    foreach ($it in $items) {
        $id = "$($it.id)"
        if (-not $gm.ContainsKey($id)) { $problems += "$ln did not grade $id"; continue }
        if ($valid -notcontains $gm[$id].status) { $problems += "$ln gave $id the status '$($gm[$id].status)'" }
        elseif ($gm[$id].status -ne 'Missing' -and -not "$($gm[$id].ev)".Trim()) { $problems += "$ln gave $id $($gm[$id].status) with no evidence" }
    }
    foreach ($k in 'e', 'f') {
        if ($null -eq $d.$k -or $null -eq $d.$k.score) { $problems += "$ln has no $k.score" }
    }
    $data[$ln] = [pscustomobject]@{ d = $d; gm = $gm }
}
if ($problems.Count -gt 0) {
    Write-Host 'PROBLEMS (fix the lens file or re-run that lens):'
    foreach ($pr in $problems) { Write-Host "  - $pr" }
    exit 1
}

# ---------- score each lens on its own ----------
$scorer = Join-Path $PSScriptRoot 'score-review.ps1'
$lensScores = [ordered]@{}
foreach ($ln in $lenses) {
    $d = $data[$ln].d
    $gl = @()
    foreach ($it in $items) {
        $g = $data[$ln].gm["$($it.id)"]
        $gl += [ordered]@{ id = "$($it.id)"; status = $g.status; evidence = "$($g.ev)" }
    }
    $eWhy = "$($d.e.why)"; if (-not $eWhy.Trim()) { $eWhy = '-' }
    $fWhy = "$($d.f.why)"; if (-not $fWhy.Trim()) { $fWhy = '-' }
    $tmpObj = [ordered]@{
        requirements_file = $Requirements
        grades = $gl
        e = [ordered]@{ score = [double]$d.e.score; why = $eWhy }
        f = [ordered]@{ score = [double]$d.f.score; why = $fWhy }
    }
    if ($req.years -and $d.years -and $null -ne $d.years.relevant) {
        $tmpObj['years'] = [ordered]@{ relevant = [double]$d.years.relevant }
    }
    $tmp = Join-Path ([System.IO.Path]::GetTempPath()) "lens-$Slug-$ln.json"
    [System.IO.File]::WriteAllText($tmp, (ConvertTo-Json -InputObject $tmpObj -Depth 6), $utf8)
    $out = @(& $scorer -Review $tmp -ScoreOnly -Root $Root 6>&1 | ForEach-Object { "$_" })
    Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
    $line = $out | Where-Object { $_ -match '^\d+\|' } | Select-Object -First 1
    if (-not $line) {
        Write-Host "Could not score the $ln lens:"
        foreach ($o in $out) { Write-Host "  $o" }
        exit 1
    }
    $parts = $line -split '\|'
    $lensScores[$ln] = [ordered]@{ score = [int]$parts[0]; raw = [double]::Parse($parts[1], $inv); band = $parts[2] }
}

# ---------- consensus vs disputed ----------
$consensus = @()
$disputed = @()
foreach ($it in $items) {
    $id = "$($it.id)"
    $sts = @($lenses | ForEach-Object { $data[$_].gm[$id].status })
    $uniq = @($sts | Select-Object -Unique)
    if ($uniq.Count -eq 1) {
        $ev = ''
        foreach ($ln in @('skeptic', 'optimist', 'ambitious')) { if (-not $ev) { $ev = "$($data[$ln].gm[$id].ev)" } }
        $consensus += [ordered]@{ id = $id; status = $uniq[0]; evidence = $ev }
    }
    else {
        $row = [ordered]@{
            id = $id; text = "$($it.text)"; category = "$($it.category)"; importance = [int]$it.importance
            knockout = ($it.knockout -eq $true)
        }
        foreach ($ln in $lenses) { $g = $data[$ln].gm[$id]; $row[$ln] = [ordered]@{ status = $g.status; ev = "$($g.ev)" } }
        $disputed += $row
    }
}

$years = [ordered]@{}
$eAll = [ordered]@{}
$fAll = [ordered]@{}
$cases = [ordered]@{}
$notes = [ordered]@{}
foreach ($ln in $lenses) {
    $d = $data[$ln].d
    if ($d.years) { $years[$ln] = [ordered]@{ relevant = $d.years.relevant; why = "$($d.years.why)" } }
    $eAll[$ln] = [ordered]@{ score = $d.e.score; why = "$($d.e.why)" }
    $fAll[$ln] = [ordered]@{ score = $d.f.score; why = "$($d.f.why)" }
    $cases[$ln] = "$($d.case)"
    $notes[$ln] = @($d.notes | Where-Object { $_ })
}

$merged = [ordered]@{
    slug = $Slug
    requirements_file = $Requirements
    counts = [ordered]@{ items = $items.Count; agreed = $consensus.Count; disputed = $disputed.Count }
    lens_scores = $lensScores
    consensus = @($consensus)
    disputed = @($disputed)
    years = $years
    e = $eAll
    f = $fAll
    cases = $cases
    notes = $notes
}
$outPath = Join-Path $dir "$Slug.merge.json"
[System.IO.File]::WriteAllText($outPath, (ConvertTo-Json -InputObject $merged -Depth 8 -Compress), $utf8)

Write-Host "MERGED: reports/panel/$Slug.merge.json"
Write-Host "ITEMS: $($items.Count) | AGREED: $($consensus.Count) | DISPUTED: $($disputed.Count) ($((@($disputed | ForEach-Object { $_.id })) -join ', '))"
Write-Host ('LENS SCORES: ' + ((@($lenses | ForEach-Object { "$_ $($lensScores[$_].score)" })) -join ' | '))
