# Scores a resume review deterministically, renders the report, and logs it to the tracker.
#
#   powershell -NoProfile -File tools/score-review.ps1 -Review reports/<slug>.review.json
#   -NoLog skips the tracker log.  -Root overrides the repo root (used for testing).
#
# The reviewer agent grades each requirement (Met / Partial / Missing, with evidence) and writes the review JSON.
# This script does all the arithmetic, so the score never depends on the model's math. Category weights, credit values,
# the knockout cap, the score bands and the years threshold are read from rubric.md. It writes the report (.md) and the
# tracker JSON next to it, then calls tools/log-review.ps1. Keep this file ASCII-only (Windows PowerShell 5.1 reads
# scripts as ANSI).
param(
    [Parameter(Mandatory = $true)][string]$Review,
    [string]$Root,
    [switch]$NoLog,
    [switch]$ScoreOnly
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
if (-not $Root) { $Root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath }
$inv = [System.Globalization.CultureInfo]::InvariantCulture
$utf8 = New-Object System.Text.UTF8Encoding($false)

function Read-Json([string]$path) { return (Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json) }
function N1($x) { return ([double]$x).ToString('0.0', $inv) }
function N2($x) { return ([double]$x).ToString('0.##', $inv) }
function Esc($text) { return ("$text" -replace '\|', '/' -replace '\r?\n', ' ').Trim() }
function Rel([string]$p) { return ($p -replace '\\', '/') }
function Fail([string[]]$problems) {
    Write-Host 'PROBLEMS (nothing was written; fix the review JSON and run again):'
    foreach ($p in $problems) { Write-Host "  - $p" }
    exit 1
}

# ---------- rubric.md: weights, credits, cap, threshold, bands ----------
$rubricPath = Join-Path $Root 'rubric.md'
if (-not (Test-Path -LiteralPath $rubricPath)) { throw "rubric.md not found in $Root" }
$rubric = Get-Content -LiteralPath $rubricPath -Raw -Encoding UTF8

$weight = @{}
$catName = @{}
foreach ($m in [regex]::Matches($rubric, '(?m)^\|\s*([A-F])\s*\|\s*([^|]+?)\s*\|\s*(\d+)\s*\|')) {
    $catName[$m.Groups[1].Value] = $m.Groups[2].Value
    $weight[$m.Groups[1].Value] = [double]$m.Groups[3].Value
}
if ($weight.Count -ne 6) { throw "rubric.md: expected category rows A-F with numeric weights, found $($weight.Count)." }

$credit = @{}
foreach ($m in [regex]::Matches($rubric, '(?m)^\|\s*(Met|Partial|Missing)\s*\|\s*([0-9.]+)\s*\|')) {
    $credit[$m.Groups[1].Value] = [double]::Parse($m.Groups[2].Value, $inv)
}
if ($credit.Count -ne 3) { throw 'rubric.md: expected credit rows for Met, Partial and Missing.' }

$capMatch = [regex]::Match($rubric, 'cap the total at \*\*(\d+)\*\*')
if (-not $capMatch.Success) { throw 'rubric.md: knockout cap ("cap the total at **NN**") not found.' }
$cap = [double]$capMatch.Groups[1].Value

$threshold = 75.0   # fallback; normally parsed from the "years of experience >= NN% but" rule
$thrMatch = [regex]::Match($rubric, 'years of experience .{1,3} (\d+)% but')
if ($thrMatch.Success) { $threshold = [double]$thrMatch.Groups[1].Value }

$bands = @()
foreach ($m in [regex]::Matches($rubric, '(?m)^\|\s*(\d+)\D{1,4}(\d+)\s*\|\s*([^|]+?)\s*\|')) {
    $bands += [pscustomobject]@{ Low = [int]$m.Groups[1].Value; Label = (($m.Groups[3].Value -split '\.')[0]).Trim() }
}
$m = [regex]::Match($rubric, '(?m)^\|\s*<\s*(\d+)\s*\|\s*([^|]+?)\s*\|')
if ($m.Success) { $bands += [pscustomobject]@{ Low = 0; Label = (($m.Groups[2].Value -split '\.')[0]).Trim() } }
if ($bands.Count -eq 0) { throw 'rubric.md: score bands not found.' }
$bands = @($bands | Sort-Object Low -Descending)

# ---------- load the review and the frozen requirement list ----------
if (-not (Test-Path -LiteralPath $Review)) { $Review = Join-Path $Root $Review }
$rv = Read-Json $Review
$problems = @()
$topFields = @('requirements_file')
if (-not $ScoreOnly) { $topFields = @('company', 'title', 'report_file', 'requirements_file', 'verdict') }
foreach ($f in $topFields) {
    if (-not "$($rv.$f)".Trim()) { $problems += "missing top-level field '$f'" }
}
if ($problems.Count -gt 0) { Fail $problems }
$reqPath = Join-Path $Root $rv.requirements_file
if (-not (Test-Path -LiteralPath $reqPath)) { Fail @("requirements file not found: $($rv.requirements_file)") }
$req = Read-Json $reqPath
# The years item and minimum are frozen with the requirement list; a review may omit them.
if ($rv.years -and $req.years) {
    if (-not "$($rv.years.item)") { $rv.years | Add-Member -NotePropertyName item -NotePropertyValue $req.years.item -Force }
    if ($null -eq $rv.years.required) { $rv.years | Add-Member -NotePropertyName required -NotePropertyValue $req.years.required -Force }
}
$items = @($req.items)
$reviewDate = "$($rv.date)"
if (-not $reviewDate) { $reviewDate = (Get-Date).ToString('yyyy-MM-dd') }

$validStatus = @('Met', 'Partial', 'Missing')
$validFix = @('REWORD', 'ADD-IF-TRUE', 'EARN')
$kebab = '^[a-z0-9]+(-[a-z0-9]+)*$'
$warnings = @()

# ---------- validate the grades ----------
$grade = @{}
foreach ($g in @($rv.grades)) {
    if (-not $g) { continue }
    $id = "$($g.id)"
    if ($grade.ContainsKey($id)) { $problems += "duplicate grade for $id" }
    $grade[$id] = $g
}
$itemIds = @{}
foreach ($it in $items) { $itemIds["$($it.id)"] = $it }
foreach ($id in $grade.Keys) { if (-not $itemIds.ContainsKey($id)) { $problems += "grade for unknown item '$id' (not in the requirements file)" } }
foreach ($it in $items) {
    $id = "$($it.id)"
    if (-not $grade.ContainsKey($id)) { $problems += "no grade for item $id"; continue }
    $g = $grade[$id]
    if ($validStatus -notcontains $g.status) { $problems += "$id status '$($g.status)' must be Met, Partial or Missing"; continue }
    if ($g.status -ne 'Missing' -and -not "$($g.evidence)".Trim()) { $problems += "$id is $($g.status) but has no evidence (cite the resume line)" }
    if ($g.status -ne 'Met' -and -not $ScoreOnly) {
        if ("$($g.tag)" -notmatch $kebab) { $problems += "$id needs a kebab-case gap tag" }
        if ($validFix -notcontains $g.fix_type) { $problems += "$id needs fix_type REWORD, ADD-IF-TRUE or EARN" }
        if (-not "$($g.how_to_close)".Trim()) { $problems += "$id needs how_to_close" }
    }
    $words = @("$($g.evidence)" -split '\s+' | Where-Object { $_ }).Count
    if ($words -gt 45) { $warnings += "$id evidence is $words words; the budget is 30" }
}
foreach ($k in 'e', 'f') {
    $o = $rv.$k
    $label = $k.ToUpper()
    if ($null -eq $o -or $null -eq $o.score) { $problems += "missing '$k' (category $label score 0-1 with 'why')"; continue }
    if ([double]$o.score -lt 0 -or [double]$o.score -gt 1) { $problems += "$k.score must be between 0 and 1" }
    if (-not "$($o.why)".Trim()) { $problems += "$k.why is required" }
    if ([double]$o.score -lt 1 -and -not $ScoreOnly) {
        if ("$($o.tag)" -notmatch $kebab) { $problems += "$k needs a kebab-case gap tag (score is below 1)" }
        if ($validFix -notcontains $o.fix_type) { $problems += "$k needs fix_type" }
        if (-not "$($o.how_to_close)".Trim()) { $problems += "$k needs how_to_close" }
    }
}
if ($rv.years) {
    if (-not $itemIds.ContainsKey("$($rv.years.item)")) { $problems += "years.item '$($rv.years.item)' is not a requirement id" }
    if ($null -eq $rv.years.required -or $null -eq $rv.years.relevant) { $problems += 'years needs numeric required and relevant' }
}
foreach ($fx in @($rv.fixes)) {
    if (-not $fx) { continue }
    if ($validFix -notcontains $fx.tag) { $problems += "a fix has tag '$($fx.tag)'; use REWORD, ADD-IF-TRUE or EARN" }
    if (-not "$($fx.text)".Trim()) { $problems += 'a fix has no text' }
    foreach ($t in @($fx.items)) {
        if (-not $t) { continue }
        $tid = "$($t.id)"
        if ($tid -ne 'E' -and $tid -ne 'F' -and -not $itemIds.ContainsKey($tid)) { $problems += "fix refers to unknown item '$tid'" }
    }
}
if ($problems.Count -gt 0) { Fail $problems }

# ---------- panel (optional): the merge file and the chair's rulings ----------
$panel = $null
$panelSummary = ''
$rulingReason = @{}
if ($rv.panel -and -not $ScoreOnly) {
    $mergePath = Join-Path $Root "$($rv.panel.merge_file)"
    if (-not (Test-Path -LiteralPath $mergePath)) { Fail @("panel merge file not found: $($rv.panel.merge_file)") }
    $panel = Read-Json $mergePath
    foreach ($r in @($rv.panel.rulings)) { if ($r) { $rulingReason["$($r.id)"] = "$($r.reason)" } }
    $pp = @()
    foreach ($d in @($panel.disputed)) {
        if (-not "$($rulingReason["$($d.id)"])".Trim()) { $pp += "disputed item $($d.id) needs a ruling reason in panel.rulings" }
    }
    if ($pp.Count -gt 0) { Fail $pp }
}

# ---------- years rule: derive the status of the years item from the numbers ----------
$notes = @()
if ($rv.years) {
    $need = [double]$rv.years.required
    $have = [double]$rv.years.relevant
    $derived = 'Missing'
    if ($have -ge $need) { $derived = 'Met' }
    elseif ($have -ge ($threshold / 100.0) * $need) { $derived = 'Partial' }
    $yg = $grade["$($rv.years.item)"]
    if ($yg.status -ne $derived) {
        $notes += "Status of $($rv.years.item) set to $derived by the years rule ($(N2 $have) of $(N2 $need) years; the reviewer had graded it $($yg.status))."
        $yg.status = $derived
        if ($derived -ne 'Met' -and -not $ScoreOnly -and (-not "$($yg.tag)".Trim() -or -not "$($yg.how_to_close)".Trim())) {
            Fail @("$($rv.years.item) is $derived by the years rule, so it needs a gap tag, fix_type and how_to_close")
        }
    }
}

# ---------- compute ----------
$earned = @{}
$sumImp = @{}
$applies = @{}
$terms = @{}
foreach ($c in 'A', 'B', 'C', 'D') {
    $list = @($items | Where-Object { $_.category -eq $c })
    if ($list.Count -eq 0) { $applies[$c] = $false; continue }
    $applies[$c] = $true
    $si = 0.0
    $sc = 0.0
    $tl = @()
    foreach ($it in $list) {
        $imp = [double]$it.importance
        $cr = $credit[$grade["$($it.id)"].status]
        $si += $imp
        $sc += $imp * $cr
        $tl += ('{0}x{1}' -f (N2 $imp), (N2 $cr))
    }
    $sumImp[$c] = $si
    $earned[$c] = $weight[$c] * $sc / $si
    $terms[$c] = ($tl -join ' + ')
}
foreach ($k in 'E', 'F') {
    $applies[$k] = $true
    $earned[$k] = $weight[$k] * [double]$rv.($k.ToLower()).score
}
$denom = 0.0
$sumEarned = 0.0
foreach ($c in 'A', 'B', 'C', 'D', 'E', 'F') { if ($applies[$c]) { $denom += $weight[$c]; $sumEarned += $earned[$c] } }
$raw = 100.0 * $sumEarned / $denom

$knock = @($items | Where-Object { $_.knockout -eq $true })
$knockMissing = @($knock | Where-Object { $grade["$($_.id)"].status -eq 'Missing' })
$final = $raw
$capBinding = $false
if ($knockMissing.Count -gt 0 -and $raw -gt $cap) { $final = $cap; $capBinding = $true }
$score = [int][math]::Round($final, 0, [MidpointRounding]::AwayFromZero)
$band = ($bands | Where-Object { $score -ge $_.Low } | Select-Object -First 1).Label
if ($ScoreOnly) { Write-Output ('{0}|{1}|{2}' -f $score, (N1 $raw), $band); exit 0 }

# ---------- gaps and points lost ----------
$gapObjs = @()
foreach ($it in $items) {
    $g = $grade["$($it.id)"]
    if ($g.status -eq 'Met') { continue }
    $c = $it.category
    $lost = $weight[$c] * [double]$it.importance / $sumImp[$c] * (1.0 - $credit[$g.status])
    $gapObjs += [ordered]@{
        tag = "$($g.tag)"; requirement = "$($it.text)"; category = $c; importance = [int]$it.importance; status = $g.status
        points_lost = [math]::Round($lost, 3); fix_type = "$($g.fix_type)"; how_to_close = "$($g.how_to_close)"
    }
}
foreach ($k in 'E', 'F') {
    $o = $rv.($k.ToLower())
    if ([double]$o.score -ge 1) { continue }
    $lost = $weight[$k] * (1.0 - [double]$o.score)
    $gapObjs += [ordered]@{
        tag = "$($o.tag)"; requirement = "$($catName[$k]): $($o.why)"; category = $k; importance = 1; status = 'Partial'
        points_lost = [math]::Round($lost, 3); fix_type = "$($o.fix_type)"; how_to_close = "$($o.how_to_close)"
    }
}

# ---------- fixes: estimated gain from the grades they would change ----------
$fixes = @()
$idx = 0
foreach ($fx in @($rv.fixes)) {
    if (-not $fx) { continue }
    $idx++
    $est = $null
    if (@($fx.items | Where-Object { $_ }).Count -gt 0) {
        $delta = 0.0
        foreach ($t in @($fx.items)) {
            if (-not $t) { continue }
            $tid = "$($t.id)"
            if ($tid -eq 'E' -or $tid -eq 'F') {
                $cur = [double]$rv.($tid.ToLower()).score
                $new = [double]$t.to
                $delta += $weight[$tid] * ($new - $cur)
            }
            else {
                $it = $itemIds[$tid]
                $c = $it.category
                $cur = $credit[$grade[$tid].status]
                $new = $credit["$($t.to)"]
                if ($null -eq $new) { Fail @("fix item $tid has invalid 'to' value '$($t.to)'; use Met, Partial or Missing") }
                $delta += $weight[$c] * [double]$it.importance / $sumImp[$c] * ($new - $cur)
            }
        }
        $est = [math]::Max(0.0, 100.0 * $delta / $denom)
    }
    $fixes += [pscustomobject]@{ Idx = $idx; Tag = $fx.tag; Text = $fx.text; Est = $est }
}
$fixes = @($fixes | Sort-Object @{ Expression = { if ($null -eq $_.Est) { -1.0 } else { $_.Est } }; Descending = $true }, Idx)

# ---------- render the report ----------
$sb = New-Object System.Text.StringBuilder
function L([string]$s = '') { [void]$sb.AppendLine($s) }

L "# Resume Review: $($rv.title) at $($rv.company)"
L "**Match score: $score/100: $band**"
L ''
if ($capBinding) { L "Raw score $(N1 $raw); capped at $(N2 $cap) because a knockout requirement is Missing ($(($knockMissing | ForEach-Object { $_.id }) -join ', '))." ; L '' }
L "$($rv.verdict)"
if ("$($rv.confidence_note)".Trim()) { L ''; L "$($rv.confidence_note)" }
foreach ($n in $notes) { L ''; L "_$n_" }
L ''
L '## Score breakdown'
L ''
L '| Category | Weight | Earned | Why |'
L '|---|---|---|---|'
foreach ($c in 'A', 'B', 'C', 'D', 'E', 'F') {
    if (-not $applies[$c]) { continue }
    $why = ''
    if ($c -eq 'E') { $why = "Score $(N2 $rv.e.score). $($rv.e.why)" }
    elseif ($c -eq 'F') { $why = "Score $(N2 $rv.f.score). $($rv.f.why)" }
    elseif ($rv.category_notes) { $why = "$($rv.category_notes.$c)" }
    L "| $($catName[$c]) | $(N2 $weight[$c]) | $(N1 $earned[$c]) | $(Esc $why) |"
}
L "| **Total** | **$(N2 $denom)** | **$(N1 $sumEarned)** | **Raw $(N1 $raw); final $score** |"
if ($knock.Count -eq 0) { $ko = 'No knockout items in the requirement list.' }
elseif ($knockMissing.Count -eq 0) { $ko = "Knockouts ($(($knock | ForEach-Object { "$($_.id) $($grade["$($_.id)"].status)" }) -join ', ')): none Missing, so no cap." }
elseif ($capBinding) { $ko = "$(($knockMissing | ForEach-Object { $_.id }) -join ', ') Missing, so the cap of $(N2 $cap) applies and lowers the score. This resume is likely to be filtered at the stated minimum." }
else { $ko = "$(($knockMissing | ForEach-Object { $_.id }) -join ', ') Missing, so the cap of $(N2 $cap) applies. The raw score is already below it, so the cap does not change the score. This resume is likely to be filtered at the stated minimum." }
L "| Knockout check | | | $ko |"
L ''
L 'Arithmetic (earned = weight x sum(importance x credit) / sum(importance)); computed by tools/score-review.ps1 from rubric.md:'
L ''
foreach ($c in 'A', 'B', 'C', 'D') {
    if ($applies[$c]) { L "- ${c}: $(N2 $weight[$c]) x ($($terms[$c])) / $(N2 $sumImp[$c]) = $(N2 ([math]::Round($earned[$c], 2)))" }
}
L "- E: $(N2 $weight['E']) x $(N2 $rv.e.score) = $(N2 ([math]::Round($earned['E'], 2))). F: $(N2 $weight['F']) x $(N2 $rv.f.score) = $(N2 ([math]::Round($earned['F'], 2)))."
$sumTxt = (@('A', 'B', 'C', 'D', 'E', 'F' | Where-Object { $applies[$_] } | ForEach-Object { N2 ([math]::Round($earned[$_], 2)) }) -join ' + ')
L "- Total = ($sumTxt) / $(N2 $denom) x 100 = $(N2 ([math]::Round($raw, 2)))$(if ($capBinding) { ", capped at $(N2 $cap)" }), rounded to $score."
L ''

if ($panel) {
    $lensNames = @('optimist', 'skeptic', 'ambitious')
    $dispCount = @($panel.disputed).Count
    $scoreVals = @($lensNames | ForEach-Object { [int]$panel.lens_scores.$_.score })
    $lo = ($scoreVals | Measure-Object -Minimum).Minimum
    $hi = ($scoreVals | Measure-Object -Maximum).Maximum
    L '## Panel review'
    L ''
    L "Three lenses (optimist, skeptic, ambitious) graded the same $($panel.counts.items) items independently. They agreed on $($panel.counts.agreed); the chair ruled on $dispCount disputed items and set E, F and the years item itself. Panel range $lo to $hi; final $score."
    L ''
    L '| Lens | Standalone score | Disputes upheld |'
    L '|---|---|---|'
    $upTxt = @()
    foreach ($ln in $lensNames) {
        $up = 0
        foreach ($d in @($panel.disputed)) { if ($d.$ln.status -eq $grade["$($d.id)"].status) { $up++ } }
        $title = $ln.Substring(0, 1).ToUpper() + $ln.Substring(1)
        L "| $title | $($panel.lens_scores.$ln.score) | $up of $dispCount |"
        $upTxt += "$ln $up/$dispCount"
    }
    $panelSummary = "PANEL: range $lo to $hi; upheld " + ($upTxt -join ', ')
    L ''
    L 'Each lens''s strongest argument:'
    L ''
    foreach ($ln in $lensNames) {
        $title = $ln.Substring(0, 1).ToUpper() + $ln.Substring(1)
        if ("$($panel.cases.$ln)".Trim()) { L "- **${title}:** $($panel.cases.$ln)" }
    }
    if ($dispCount -gt 0) {
        L ''
        L '### Disputed items'
        L ''
        L '| ID | Requirement | Optimist | Skeptic | Ambitious | Final | Why |'
        L '|---|---|---|---|---|---|---|'
        foreach ($d in @($panel.disputed)) {
            L "| $($d.id) | $(Esc $d.text) | $($d.optimist.status) | $($d.skeptic.status) | $($d.ambitious.status) | $($grade["$($d.id)"].status) | $(Esc $rulingReason["$($d.id)"]) |"
        }
    }
    L ''
}

if ($rv.credentials) {
    L '## Credential validation'
    L ''
    L 'Validation here means checking the resume against the posting and against itself. It cannot confirm that an issuer granted a certification or that a school conferred a degree. A background check would ask for certificate IDs or verification links, issue and expiry dates, degree conferral dates, and employer-confirmed titles and dates.'
    if ("$($rv.credentials.note)".Trim()) { L ''; L "$($rv.credentials.note)" }
    if (@($rv.credentials.required).Count -gt 0) {
        L ''
        L '### What the job requires'
        L ''
        L '| Requirement | Required/Preferred | Status | Evidence on resume |'
        L '|---|---|---|---|'
        foreach ($r in @($rv.credentials.required)) { L "| $(Esc $r.requirement) | $(Esc $r.level) | $(Esc $r.status) | $(Esc $r.evidence) |" }
    }
    if (@($rv.credentials.listed).Count -gt 0) {
        L ''
        L '### What the resume lists'
        L ''
        L '| Credential | Counts for this job? | Notes (complete, expired, naming) |'
        L '|---|---|---|'
        foreach ($r in @($rv.credentials.listed)) { L "| $(Esc $r.credential) | $(Esc $r.counts) | $(Esc $r.notes) |" }
    }
    L ''
}

L '## Requirements matrix'
L ''
L '| ID | Requirement | Cat | Importance | Status | Evidence / gap |'
L '|---|---|---|---|---|---|'
foreach ($it in $items) {
    $g = $grade["$($it.id)"]
    $imp = "$($it.importance)"
    if ($it.knockout -eq $true) { $imp += ', KNOCKOUT' }
    L "| $($it.id) | $(Esc $it.text) | $($it.category) | $imp | $($g.status) | $(Esc $g.evidence) |"
}
L ''

if ($rv.years) {
    $y = $rv.years
    $need = [double]$y.required
    L '## Experience check'
    L ''
    $line = "Minimum tested: $(N2 $need) years. Relevant years counted: $(N2 $y.relevant)"
    if ($null -ne $y.best_case) { $line += " (most generous case $(N2 $y.best_case))" }
    $line += ". Rule: Met at $(N2 $need) or more, Partial at $(N2 ($threshold / 100.0 * $need)) or more ($(N2 $threshold)%), Missing below. Result for $($y.item): $($grade["$($y.item)"].status)."
    L $line
    if ("$($y.calculation)".Trim()) { L ''; L "$($y.calculation)" }
    if (@($y.roles).Count -gt 0) {
        L ''
        L '| Role | Dates on page | Counted? | Note |'
        L '|---|---|---|---|'
        foreach ($r in @($y.roles)) { L "| $(Esc $r.role) | $(Esc $r.dates) | $(Esc $r.counted) | $(Esc $r.note) |" }
    }
    L ''
}

L '## Integrity flags'
L ''
$flags = @($rv.integrity_flags | Where-Object { $_ })
if ($flags.Count -eq 0) { L 'None found.' } else { foreach ($f in $flags) { L "- $f" } }
L ''

if ($rv.changes_since_last) {
    $ch = $rv.changes_since_last
    L '## Changes since the last review'
    L ''
    if ($null -ne $ch.previous_score) {
        $d = $score - [int]$ch.previous_score
        $sign = ''
        if ($d -gt 0) { $sign = '+' }
        L "Score: $($ch.previous_score) to $score ($sign$d)."
        L ''
    }
    foreach ($b in @($ch.bullets | Where-Object { $_ })) { L "- $b" }
    L ''
}

L '## Fixes, ranked by estimated score impact'
L ''
if ($knockMissing.Count -gt 0) { L "Estimates ignore the knockout cap and assume each listed requirement reaches the stated grade. Fixes without an estimate are not tied to a graded item." }
else { L 'Estimates assume each listed requirement reaches the stated grade. Fixes without an estimate are not tied to a graded item.' }
L ''
$n = 0
foreach ($fx in $fixes) {
    $n++
    $estTxt = ''
    if ($null -ne $fx.Est) { $estTxt = " (est. +$(N1 $fx.Est) points)" }
    L "$n. **[$($fx.Tag)]** $($fx.Text)$estTxt"
}
L ''

if ($rv.plan_file) {
    $planPath = Join-Path $Root "$($rv.plan_file)"
    $bankPath = Join-Path $Root 'resume-bank/bank.json'
    if (-not (Test-Path -LiteralPath $planPath)) { Fail @("plan file not found: $($rv.plan_file)") }
    if (-not (Test-Path -LiteralPath $bankPath)) { Fail @('resume-bank/bank.json not found') }
    $pl = Read-Json $planPath
    $bk = Read-Json $bankPath
    $bById = @{}
    foreach ($blk in $bk.blocks) { foreach ($bb in $blk.bullets) { $bById["$($bb.id)"] = $bb } }
    $pp = @()
    foreach ($pbk in @($pl.blocks)) { foreach ($pbul in @($pbk.bullets)) { if ($pbul -and -not $bById.ContainsKey("$($pbul.id)")) { $pp += "plan bullet '$($pbul.id)' is not in the bank" } } }
    if ($pp.Count -gt 0) { Fail $pp }
    $sig = @{ leader = 0; mixed = 0; builder = 0 }
    $keptN = 0
    $cutN = 0
    $foldN = 0
    $pillarN = 0
    $servedIds = @{}
    $cutServes = @{}
    foreach ($pbk in @($pl.blocks)) {
        foreach ($pbul in @($pbk.bullets)) {
            if (-not $pbul) { continue }
            if ("$($pbul.action)" -eq 'cut') { $cutN++; foreach ($sid in @($pbul.serves)) { if ($sid) { $cutServes["$sid"] = $true } }; continue }
            if ("$($pbul.action)" -eq 'fold') { $foldN++; foreach ($sid in @($pbul.serves)) { if ($sid) { $servedIds["$sid"] = $true } }; continue }
            $keptN++
            $sg = "$($bById["$($pbul.id)"].signal)"
            if ($pbul.variant) { $vsig = $bById["$($pbul.id)"].variants.("$($pbul.variant)"); if ($vsig -and $vsig.signal) { $sg = "$($vsig.signal)" } }
            if ($sig.ContainsKey($sg)) { $sig[$sg] = $sig[$sg] + 1 }
            foreach ($sid in @($pbul.serves)) { if ($sid) { $servedIds["$sid"] = $true } }
        }
    }
    foreach ($pbk in @($pl.blocks)) { foreach ($pil in @($pbk.pillars | Where-Object { $_ })) { $pillarN++; foreach ($sid in @($pil.serves)) { if ($sid) { $servedIds["$sid"] = $true } } } }
    L '## Resume edit plan'
    L ''
    L "Posture: **$($pl.posture)**. $($pl.posture_why)"
    if ("$($pl.level_note)".Trim()) { L ''; L "Level calibration: $($pl.level_note)" }
    L ''
    $pillarTxt = ''
    if ($pillarN -gt 0) { $pillarTxt = " Consolidated into $pillarN pillars: $foldN bullets folded in." }
    L "Kept $keptN bullets, cut $cutN (cuts are emphasis choices for this posting; the bank keeps everything).$pillarTxt Kept by signal: leader $($sig.leader), mixed $($sig.mixed), builder $($sig.builder)."
    L ''
    L '| Block | Action | Bullet | Serves | Why |'
    L '|---|---|---|---|---|'
    foreach ($pbk in @($pl.blocks)) {
        foreach ($pbul in @($pbk.bullets)) {
            if (-not $pbul) { continue }
            $bb = $bById["$($pbul.id)"]
            $bt = "$($bb.label)"
            if (-not $bt) { $bt = "$($bb.body)" }
            if ($bt.Length -gt 58) { $bt = $bt.Substring(0, 55) + '...' }
            $vtxt = ''
            if ($pbul.variant) { $vtxt = " (wording: $($pbul.variant))" }
            L "| $($pbk.block) | $($pbul.action) | $(Esc $bt)$vtxt | $((@($pbul.serves) | Where-Object { $_ }) -join ', ') | $(Esc $pbul.reason) |"
        }
        foreach ($pil in @($pbk.pillars | Where-Object { $_ })) {
            $pt = "$($pil.label)"; if (-not $pt) { $pt = "$($pil.body)" }
            if ($pt.Length -gt 58) { $pt = $pt.Substring(0, 55) + '...' }
            L "| $($pbk.block) | pillar | $(Esc $pt) | $((@($pil.serves) | Where-Object { $_ }) -join ', ') | folds $((@($pil.sources) | Where-Object { $_ }) -join ', ') |"
        }
    }
    $unserved = @($items | Where-Object { -not $servedIds.ContainsKey("$($_.id)") } | ForEach-Object { "$($_.id)" })
    L ''
    $lostToCuts = @($unserved | Where-Object { $cutServes.ContainsKey($_) })
    $noneAtAll = @($unserved | Where-Object { -not $cutServes.ContainsKey($_) })
    if ($lostToCuts.Count -gt 0) { L "Evidence only in cut bullets (restore one if you want it evidenced): $($lostToCuts -join ', ')."; L '' }
    if ($noneAtAll.Count -gt 0) { L "No bullet in the bank serves: $($noneAtAll -join ', '). Add a true fact to the bank for each one you can honestly evidence."; L '' }
    if ($unserved.Count -eq 0) { L 'Every requirement item is served by at least one kept bullet.' }
    L ''
}

$confirm = @($rv.confirm | Where-Object { $_ })
if ($confirm.Count -eq 0) { $confirm = @($req.attestation | Where-Object { $_ }) }
L '## Confirm on the application'
L ''
L 'Not scored, not knockouts, not gaps. Only you can attest to these.'
L ''
if ($confirm.Count -eq 0) { L 'Nothing in this posting.' } else { foreach ($c in $confirm) { L "- $c" } }
L ''

L '## Questions for the candidate'
L ''
$qs = @($rv.questions | Where-Object { $_ })
if ($qs.Count -eq 0) { L 'None.' } else { $q = 0; foreach ($t in $qs) { $q++; L "$q. $t" } }
L ''

# ---------- write the report and the tracker JSON ----------
$reportRel = Rel $rv.report_file
$reportFull = Join-Path $Root $reportRel
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $reportFull) | Out-Null
[System.IO.File]::WriteAllText($reportFull, $sb.ToString(), $utf8)

$catScores = [ordered]@{}
foreach ($c in 'A', 'B', 'C', 'D', 'E', 'F') {
    if ($applies[$c]) { $catScores[$c] = [ordered]@{ weight = $weight[$c]; earned = [math]::Round($earned[$c], 3) } }
}
$trackerObj = [ordered]@{
    date = $reviewDate; company = "$($rv.company)"; title = "$($rv.title)"; location = "$($rv.location)"; url = "$($rv.url)"
    job_file = "$($rv.job_file)"; report_file = $reportRel; resume_file = "$($rv.resume_file)"
    score = $score; band = $band; knockout_missing = ($knockMissing.Count -gt 0)
    category_scores = $catScores; gaps = @($gapObjs)
}
$trackerRel = $reportRel -replace '\.md$', '.json'
$trackerFull = Join-Path $Root $trackerRel
[System.IO.File]::WriteAllText($trackerFull, (ConvertTo-Json -InputObject $trackerObj -Depth 6), $utf8)

# ---------- log to the tracker ----------
if (-not $NoLog) {
    & (Join-Path $PSScriptRoot 'log-review.ps1') -Json $trackerFull -Root $Root
}

# ---------- compact summary for the caller ----------
Write-Host ''
Write-Host "REPORT: $reportRel"
$capTxt = 'no cap'
if ($capBinding) { $capTxt = "capped at $(N2 $cap)" }
elseif ($knockMissing.Count -gt 0) { $capTxt = "knockout Missing, cap $(N2 $cap) not binding" }
Write-Host "SCORE: $score/100 ($band); raw $(N1 $raw); $capTxt"
if ($panel) { Write-Host $panelSummary }
Write-Host ('CATEGORIES: ' + ((@('A', 'B', 'C', 'D', 'E', 'F') | Where-Object { $applies[$_] } | ForEach-Object { "$_ $(N1 $earned[$_])/$(N2 $weight[$_])" }) -join ' | '))
foreach ($w in $warnings) { Write-Host "WARNING: $w" }
foreach ($nn in $notes) { Write-Host "NOTE: $nn" }
$top = 0
foreach ($fx in ($fixes | Select-Object -First 5)) {
    $top++
    $estTxt = ''
    if ($null -ne $fx.Est) { $estTxt = " (+$(N1 $fx.Est))" }
    $short = "$($fx.Text)"
    if ($short.Length -gt 140) { $short = $short.Substring(0, 137) + '...' }
    Write-Host "FIX $top [$($fx.Tag)]$estTxt $short"
}
Write-Host "OPEN GAPS: $($gapObjs.Count)"
