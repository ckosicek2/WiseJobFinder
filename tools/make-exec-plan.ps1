# Turns the executive editor's pillars file into a builder-ready executive plan.
#
#   powershell -NoProfile -File tools/make-exec-plan.ps1 -Job jobs/<company>-<title>-<date> -SummaryFile drafts/<opener>.txt
#
# Reads  <Job>.resume-plan.json  (the tailor's plan: posture and level note),
#        <Job>.pillars.json      (the executive editor's pillars, dropped bullets and confirm list) and the bullet bank,
# and writes <Job>.resume-plan.exec.json, which tools/build-resume.ps1 builds and score-review.ps1 can render.
#   - every bullet an editor pillar cites becomes "fold"; every bullet it drops becomes "cut" (this version only);
#   - employer lines of older roles (earlier-02, earlier-03 by default) are always "keep": a role is never removed;
#   - the opener is the text in -SummaryFile (the editor does not write one): every number in it must come from a pillar.
# A block the editor wrote as "legacy" (one paragraph) is turned into one unlabeled pillar. Keep this file ASCII-only.
param(
    [Parameter(Mandatory = $true)][string]$Job,
    [Parameter(Mandatory = $true)][string]$SummaryFile,
    [string[]]$KeepBullets = @('earlier-02', 'earlier-03'),
    [string]$Root
)

$ErrorActionPreference = 'Stop'
$utf8 = New-Object System.Text.UTF8Encoding($false)
if (-not $Root) { $Root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath }
function Get-Rooted([string]$p) { if ([System.IO.Path]::IsPathRooted($p)) { return $p }; return (Join-Path $Root $p) }

$tailPath = Get-Rooted "$Job.resume-plan.json"
$pilPath = Get-Rooted "$Job.pillars.json"
$sumPath = Get-Rooted $SummaryFile
foreach ($pp in @($tailPath, $pilPath, $sumPath)) { if (-not (Test-Path -LiteralPath $pp)) { throw "Not found: $pp" } }
$tailObj = Get-Content -LiteralPath $tailPath -Raw -Encoding UTF8 | ConvertFrom-Json
$pilObj = Get-Content -LiteralPath $pilPath -Raw -Encoding UTF8 | ConvertFrom-Json
$bankObj = Get-Content -LiteralPath (Get-Rooted 'resume-bank/bank.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$openerText = ([System.IO.File]::ReadAllText($sumPath, $utf8)).Trim()
if ($tailObj.posture -eq 'systems-building') { Write-Host 'NOTE: the tailor chose the systems-building posture. The executive rewrite rules are for leadership roles; the IC lane keeps its named tools and numbers.' }

$servesMap = @{}
foreach ($tb in $tailObj.blocks) { foreach ($tx in $tb.bullets) { $servesMap["$($tx.id)"] = @($tx.serves) } }
# The first block (your current role) may carry up to 8 pillars, every other block up to 4, unless the bank block sets its own max_pillars.
$maxPillars = @{}
$mpIndex = 0
foreach ($mpb in $bankObj.blocks) { if ($mpb.max_pillars) { $maxPillars["$($mpb.id)"] = [int]$mpb.max_pillars } elseif ($mpIndex -eq 0) { $maxPillars["$($mpb.id)"] = 8 } else { $maxPillars["$($mpb.id)"] = 4 }; $mpIndex++ }

$planBlocks = @()
foreach ($bk in $bankObj.blocks) {
    $pb = $pilObj.blocks | Where-Object { $_.block -eq "$($bk.id)" }
    if (-not $pb) { throw "The pillars file has no block $($bk.id)" }
    $pillars = @()
    if ($pb.legacy) { $pillars += [pscustomobject][ordered]@{ label = ''; body = "$($pb.legacy)"; sources = @($pb.sources); serves = @() } }
    foreach ($pl in @($pb.pillars | Where-Object { $_ })) { $pillars += [pscustomobject][ordered]@{ label = "$($pl.label)"; body = "$($pl.body)"; sources = @($pl.sources); serves = @($pl.serves) } }
    $cited = @{}
    foreach ($pl in $pillars) { foreach ($s in $pl.sources) { $cited["$s"] = $true } }
    $dropped = @{}
    foreach ($dr in @($pb.dropped | Where-Object { $_ })) { $dropped["$($dr.id)"] = "$($dr.reason)" }
    $entries = @()
    foreach ($bb in $bk.bullets) {
        $bid = "$($bb.id)"
        if ($KeepBullets -contains $bid) { $entries += [pscustomobject][ordered]@{ id = $bid; action = 'keep'; serves = @($servesMap[$bid]); reason = 'Employment history retained.' } }
        elseif ($cited.ContainsKey($bid)) { $entries += [pscustomobject][ordered]@{ id = $bid; action = 'fold'; serves = @($servesMap[$bid]); reason = 'Folded into a pillar.' } }
        elseif ($dropped.ContainsKey($bid)) { $entries += [pscustomobject][ordered]@{ id = $bid; action = 'cut'; serves = @($servesMap[$bid]); reason = "Cut this version only: $($dropped[$bid])" } }
        else { throw "Bullet $bid is neither cited by a pillar nor dropped (and is not in -KeepBullets)." }
    }
    $planBlocks += [pscustomobject][ordered]@{ block = "$($bk.id)"; max_pillars = $maxPillars["$($bk.id)"]; pillars = $pillars; bullets = $entries }
}

$planObj = [ordered]@{
    job_file = "$($tailObj.job_file)"; posture = "$($tailObj.posture)"; posture_why = "$($tailObj.posture_why)"; level_note = "$($tailObj.level_note)"
    summary = $openerText; blocks = $planBlocks
}
$outPath = Get-Rooted "$Job.resume-plan.exec.json"
[System.IO.File]::WriteAllText($outPath, ([pscustomobject]$planObj | ConvertTo-Json -Depth 20), $utf8)
Write-Host "Executive plan: $outPath"
