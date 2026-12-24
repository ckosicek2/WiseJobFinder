# Builds the dashboard's data files (dashboard/export/*.json) from the tracker, every run's own score files, and the
# curated files in dashboard/.
#
#   powershell -NoProfile -File tools/export-dashboard-data.ps1
#
# Every scoring run (logged or draft) is listed in dashboard/runs.json and linked to a resume version (dashboard/resumes.json)
# and a lane (leadership or ic). For each run this reads the score JSON next to its report (score, band, category points,
# gaps) and, where it exists, the review JSON (per-requirement grades). Jobs and their status come from
# tracker/applications.csv. Curated files: runs, resumes, questions, learnings, stories. Keep this file ASCII-only.
param([string]$Root)

$ErrorActionPreference = 'Stop'
if (-not $Root) { $Root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath }
$utf8 = New-Object System.Text.UTF8Encoding($false)
$exportDir = Join-Path $Root 'dashboard/export'
New-Item -ItemType Directory -Force -Path $exportDir | Out-Null

function Read-RootJson([string]$rel) { return (Get-Content -LiteralPath (Join-Path $Root $rel) -Raw -Encoding UTF8 | ConvertFrom-Json) }
function Test-RootPath([string]$rel) { return (Test-Path -LiteralPath (Join-Path $Root $rel)) }
function Save-Rows([string]$name, $rows) {
    [System.IO.File]::WriteAllText((Join-Path $exportDir "$name.json"), (ConvertTo-Json -InputObject @($rows) -Depth 8 -Compress), $utf8)
    Write-Host ("{0,-12} {1} rows" -f $name, @($rows).Count)
}
function Get-JobKey($row) {
    $u = ("$($row.url)").Trim().ToLower() -replace '\?.*$', ''
    $u = $u.TrimEnd('/')
    if ($u -like 'http*') { return $u }
    return ("$($row.company)|$($row.title)").Trim().ToLower()
}
function Get-Nums([string]$s) {
    return @([regex]::Matches("$s", '\d[\d,\.]*') | ForEach-Object { $_.Value.TrimEnd('.', ',') } | Where-Object { $_ } | Sort-Object -Unique)
}

# ---------- rubric ----------
$rubric = Get-Content -LiteralPath (Join-Path $Root 'rubric.md') -Raw -Encoding UTF8
$weight = @{}
$catName = @{}
foreach ($m in [regex]::Matches($rubric, '(?m)^\|\s*([A-F])\s*\|\s*([^|]+?)\s*\|\s*(\d+)\s*\|')) {
    $catName[$m.Groups[1].Value] = $m.Groups[2].Value
    $weight[$m.Groups[1].Value] = [double]$m.Groups[3].Value
}
$cap = [double][regex]::Match($rubric, 'cap the total at \*\*(\d+)\*\*').Groups[1].Value
$thr = [double][regex]::Match($rubric, 'years of experience .{1,3} (\d+)% but').Groups[1].Value
$cats = @('A', 'B', 'C', 'D', 'E', 'F')

$apps = @(Import-Csv -LiteralPath (Join-Path $Root 'tracker/applications.csv') -Encoding UTF8 | Sort-Object { [int]$_.seq })
$runDef = Read-RootJson 'dashboard/runs.json'
$resDef = Read-RootJson 'dashboard/resumes.json'
$resName = @{}
$resWords = @{}
foreach ($rs in @($resDef.resumes)) { $resName["$($rs.id)"] = "$($rs.name)"; $resWords["$($rs.id)"] = $rs.words }

# ---------- reviews, gaps and grades: one pass over every run ----------
$reviews = @()
$gapRows = @()
$gradeRows = @()
foreach ($r in ($runDef.runs | Sort-Object order)) {
    $repRel = "$($r.report_file)"
    if (-not $repRel) { $repRel = "$($r.report)" }
    $jsonRel = $repRel -replace '\.md$', '.json'
    $revRel = $repRel -replace '\.md$', '.review.json'
    $tj = $null
    if (Test-RootPath $jsonRel) { $tj = Read-RootJson $jsonRel }
    $app = $null
    if ("$($r.kind)" -eq 'logged') { $app = $apps | Where-Object { $_.report_file -eq $repRel } | Select-Object -First 1 }
    $rid = "r$($r.order)"
    $row = [ordered]@{ id = $rid; order = [int]$r.order; short = "$($r.short)"; label = "$($r.label)"; kind = "$($r.kind)"; lane = "$($r.lane)"; resume_id = "$($r.resume_id)" }
    $row['resume_name'] = "$($resName["$($r.resume_id)"])"
    if ($tj) {
        $row['date'] = "$($tj.date)"; $row['job'] = "$($tj.company) - $($tj.title)"; $row['score'] = [int]$tj.score; $row['band'] = "$($tj.band)"
        foreach ($c in $cats) { $cs = $tj.category_scores.$c; if ($cs) { $row[$c] = [math]::Round([double]$cs.earned, 1, [MidpointRounding]::AwayFromZero) } else { $row[$c] = $null } }
    }
    else {
        $row['date'] = "$($r.date)"; $row['job'] = "$($r.job)"; $row['score'] = [int]$r.score; $row['band'] = "$($r.band)"
        foreach ($c in $cats) { $row[$c] = [double]$r.$c }
    }
    if ($app) { $row['status'] = "$($app.status)" } else { $row['status'] = 'Draft' }
    $row['raw'] = [double]$r.raw
    $row['e_score'] = [double]$r.e_score
    $row['f_score'] = [double]$r.f_score
    $row['scoring'] = "$($r.scoring)"
    $row['resume_words'] = $resWords["$($r.resume_id)"]
    $row['items'] = [int]$r.items
    $row['lens_optimist'] = $null; $row['lens_skeptic'] = $null; $row['lens_ambitious'] = $null; $row['lens_min'] = $null; $row['lens_max'] = $null
    $row['up_optimist'] = $null; $row['up_skeptic'] = $null; $row['up_ambitious'] = $null; $row['disputes'] = $null
    if ($r.lens) {
        $ls = @([int]$r.lens.optimist, [int]$r.lens.skeptic, [int]$r.lens.ambitious)
        $row['lens_optimist'] = $ls[0]; $row['lens_skeptic'] = $ls[1]; $row['lens_ambitious'] = $ls[2]
        $row['lens_min'] = ($ls | Measure-Object -Minimum).Minimum; $row['lens_max'] = ($ls | Measure-Object -Maximum).Maximum
        $row['up_optimist'] = [int]$r.upheld.optimist; $row['up_skeptic'] = [int]$r.upheld.skeptic; $row['up_ambitious'] = [int]$r.upheld.ambitious
        $row['disputes'] = [int]$r.disputes
    }
    $row['note'] = "$($r.note)"
    $row['report'] = $repRel
    $reviews += [pscustomobject]$row
    if ($tj) {
        foreach ($gp in @($tj.gaps)) {
            if (-not $gp) { continue }
            $gapRows += [pscustomobject][ordered]@{
                run_id = $rid; tag = "$($gp.tag)"; category = "$($gp.category)"; requirement = "$($gp.requirement)"; status = "$($gp.status)"
                points_lost = [math]::Round([double]$gp.points_lost, 2); fix_type = "$($gp.fix_type)"; how_to_close = "$($gp.how_to_close)"
            }
        }
    }
    if (Test-RootPath $revRel) {
        foreach ($gd in @((Read-RootJson $revRel).grades)) {
            if ($gd) { $gradeRows += [pscustomobject][ordered]@{ run_id = $rid; item = "$($gd.id)"; status = "$($gd.status)" } }
        }
    }
}
Save-Rows 'reviews' $reviews
Save-Rows 'gaps' $gapRows
Save-Rows 'grades' $gradeRows

# ---------- jobs ----------
$jobs = @()
foreach ($grp in ($apps | Group-Object { Get-JobKey $_ })) {
    $jrows = @($grp.Group | Sort-Object { [int]$_.seq })
    $last = $jrows[-1]
    $jscores = @($jrows | ForEach-Object { [int]$_.score })
    $jplan = ("$($last.job_file)" -replace '\.md$', '.resume-plan.json')
    $posture = ''
    if (Test-RootPath $jplan) { $posture = "$((Read-RootJson $jplan).posture)" }
    $lane = 'leadership'
    if ($posture -eq 'systems-building') { $lane = 'ic' }
    $jdrafts = @($reviews | Where-Object { $_.kind -eq 'draft' -and $_.job -eq "$($last.company) - $($last.title)" })
    $jobs += [pscustomobject][ordered]@{
        id = (("$($last.company)-$($last.title)").ToLower() -replace '[^a-z0-9]+', '-').Trim('-')
        company = "$($last.company)"; title = "$($last.title)"; location = "$($last.location)"; url = "$($last.url)"
        status = "$($last.status)"; lane = $lane; posture = $posture; versions = $jrows.Count; drafts = $jdrafts.Count
        first_date = "$($jrows[0].date)"; last_date = "$($last.date)"
        first_score = $jscores[0]; best_score = [int](($jscores | Measure-Object -Maximum).Maximum)
        knockout_missing = "$($last.knockout_missing)"
    }
}
Save-Rows 'jobs' $jobs

# ---------- category weights (rubric.md) ----------
$weights = @()
foreach ($c in $cats) { $weights += [pscustomobject][ordered]@{ cat = $c; name = "$($catName[$c])"; weight = $weight[$c] } }
Save-Rows 'categories' $weights

# ---------- coverage: each requirement and how many planned bullets evidence it ----------
$coverage = @()
$rules = @()
foreach ($grp in ($apps | Group-Object { Get-JobKey $_ })) {
    $last = @($grp.Group | Sort-Object { [int]$_.seq })[-1]
    $jobName = "$($last.company) - $($last.title)"
    $jobRow = $jobs | Where-Object { $_.company -eq "$($last.company)" -and $_.title -eq "$($last.title)" } | Select-Object -First 1
    $jobLane = 'leadership'
    if ($jobRow) { $jobLane = "$($jobRow.lane)" }
    $reqRel = ("$($last.job_file)" -replace '\.md$', '.requirements.json')
    $planRel = ("$($last.job_file)" -replace '\.md$', '.resume-plan.json')
    $years = $null
    if ((Test-RootPath $reqRel) -and (Test-RootPath $planRel)) {
        $reqObj = Read-RootJson $reqRel
        $planObj = Read-RootJson $planRel
        $kept = @{}; $cutN = @{}
        foreach ($pb in @($planObj.blocks)) {
            foreach ($b in @($pb.bullets)) {
                foreach ($sid in @($b.serves)) {
                    if (-not $sid) { continue }
                    if ("$($b.action)" -eq 'cut') { $cutN["$sid"] = 1 + [int]$cutN["$sid"] } else { $kept["$sid"] = 1 + [int]$kept["$sid"] }
                }
            }
        }
        foreach ($it in @($reqObj.items)) {
            $id = "$($it.id)"
            $k = [int]$kept[$id]; $ct = [int]$cutN[$id]
            $ev = 'none'
            if ($k -gt 0) { $ev = 'kept' } elseif ($ct -gt 0) { $ev = 'cut only' }
            $coverage += [pscustomobject][ordered]@{
                job = $jobName; lane = $jobLane; id = $id; text = "$($it.text)"; category = "$($it.category)"; importance = [int]$it.importance
                knockout = [bool]($it.knockout -eq $true); evidence = $ev; kept_bullets = $k; cut_bullets = $ct
            }
        }
    }
    $rules += [pscustomobject][ordered]@{ job = $jobName; lane = $jobLane; run_id = ''; rule = 'Knockout cap'; value = $cap; unit = 'points'; note = 'Total is capped here when a mandatory requirement is Missing (rubric.md)' }
    # Years figures belong to a run (the dates on the resume version it judged), so every run with a review file gets its own rows.
    foreach ($rvRow in @($reviews | Where-Object { $_.job -eq $jobName })) {
        $revRel2 = ("$($rvRow.report)" -replace '\.md$', '.review.json')
        if (-not (Test-RootPath $revRel2)) { continue }
        $years = (Read-RootJson $revRel2).years
        if (-not $years) { continue }
        $rid2 = "$($rvRow.id)"
        $rules += [pscustomobject][ordered]@{ job = $jobName; lane = $jobLane; run_id = $rid2; rule = 'Years: Partial line'; value = $thr; unit = '% of the minimum'; note = 'Related years at or above this share earn half credit' }
        $rules += [pscustomobject][ordered]@{ job = $jobName; lane = $jobLane; run_id = $rid2; rule = 'Ceiling while the years item is Missing'; value = (100 - $weight['A']); unit = 'points'; note = 'Category A is worth ' + $weight['A'] + ' points and the years item is its only item' }
        $rules += [pscustomobject][ordered]@{ job = $jobName; lane = $jobLane; run_id = $rid2; rule = 'Years required'; value = [double]$years.required; unit = 'years'; note = 'Low end of the posting range' }
        $rules += [pscustomobject][ordered]@{ job = $jobName; lane = $jobLane; run_id = $rid2; rule = 'Related years counted (strict)'; value = [double]$years.relevant; unit = 'years'; note = 'Only roles whose own lines show the posting disciplines' }
    }
}
Save-Rows 'coverage' $coverage
Save-Rows 'rules' $rules

# ---------- curated files ----------
Save-Rows 'questions' @((Read-RootJson 'dashboard/questions.json').questions)
Save-Rows 'learnings' @((Read-RootJson 'dashboard/learnings.json').learnings)
Save-Rows 'lanes' @((Read-RootJson 'dashboard/lanes.json').lanes)
Save-Rows 'leads' @((Read-RootJson 'dashboard/leads.json').leads)
if (Test-RootPath 'dashboard/applied.json') { Save-Rows 'applied' @((Read-RootJson 'dashboard/applied.json').applied) } else { Save-Rows 'applied' @() }
# Screen risk (extra data, never part of a score) and what happened after each application.
$screenRows = @()
if (Test-RootPath 'reports/screen') {
    foreach ($sf in @(Get-ChildItem -LiteralPath (Join-Path $Root 'reports/screen') -Filter '*.screen.json')) {
        $sj = Get-Content -LiteralPath $sf.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
        $narrowN = @(@($sj.narrow_passes) | Where-Object { $_ -and "$($_.margin)" -ne 'clear' }).Count
        $screenRows += [pscustomobject][ordered]@{
            id = "$($sj.slug)"; company = "$($sj.company)"; title = "$($sj.title)"; lane = "$($sj.lane)"; score = $sj.score
            overall = "$($sj.overall)"; confidence = "$($sj.confidence)"
            level_posting = "$($sj.level.posting)"; level_direction = "$($sj.level.direction)"; level_gap = "$($sj.level.gap)"
            title_match = "$($sj.title_family.match)"; domain_match = "$($sj.domain.match)"
            narrow = $narrowN; referral = [bool]$sj.referral_advised
            reasons = ((@($sj.reasons) | ForEach-Object { "$_" }) -join ' | ')
        }
    }
}
Save-Rows 'screen' $screenRows
if (Test-RootPath 'dashboard/outcomes.json') { Save-Rows 'outcomes' @((Read-RootJson 'dashboard/outcomes.json').outcomes) } else { Save-Rows 'outcomes' @() }
# Saved custom resumes (tailored/best/index.json): file name and full path, so the Job leads board can point at each file.
# Only names and paths go out; the resume text never does.
$rfRows = @()
if (Test-RootPath 'tailored/best/index.json') {
    $bestIdx = Read-RootJson 'tailored/best/index.json'
    $bestDirFull = (Join-Path $Root 'tailored/best').Replace('/', '\')
    # dashboard/resume-uploads.json: file name -> /_blob url of the .docx uploaded to the dashboard (every file a lead links to, plus the job-type masters).
    $upMap = $null
    if (Test-RootPath 'dashboard/resume-uploads.json') { $upMap = (Read-RootJson 'dashboard/resume-uploads.json').uploads }
    # master_for: the job types (config/job-families.json) whose master resume this file is, so a lead can offer its type's generic resume.
    $masterFor = @{}
    $defaultFamily = ''
    if (Test-RootPath 'config/job-families.json') {
        $famCfg = Read-RootJson 'config/job-families.json'
        $defaultFamily = "$($famCfg.default_family)"
        foreach ($fp in @($famCfg.families.PSObject.Properties)) {
            $mf = "$($fp.Value.master_file)"
            if (-not $mf) { continue }
            $leaf = Split-Path -Leaf $mf
            if (-not $masterFor.ContainsKey($leaf)) { $masterFor[$leaf] = @() }
            $masterFor[$leaf] += $fp.Name
        }
    }
    foreach ($bf in @($bestIdx.files)) {
        if (-not $bf.file) { continue }
        $upUrl = ''
        if ($upMap) { $upProp = $upMap.PSObject.Properties["$($bf.file)"]; if ($upProp) { $upUrl = "$($upProp.Value)" } }
        $mfor = ''
        if ($masterFor.ContainsKey("$($bf.file)")) {
            $fams = @($masterFor["$($bf.file)"])
            if ($defaultFamily -and ($fams -contains $defaultFamily)) { $fams += 'default' }
            $mfor = ($fams -join ',')
        }
        $rfRows += [pscustomobject][ordered]@{
            id = "$($bf.file)"; file = "$($bf.file)"; company = "$($bf.company)"; title = "$($bf.title)"; version = "$($bf.version)"
            lane = "$($bf.lane)"; score = $bf.score; built = "$($bf.built)"; status = "$($bf.status)"
            path = (Join-Path $bestDirFull "$($bf.file)"); url = $upUrl; master_for = $mfor
        }
    }
}
Save-Rows 'resumefiles' $rfRows
# Interviews (dashboard/interviews.json, written by tools/log-interview.ps1): role-only interviewer info; prep_ready says whether the prep plan file exists.
$ivRows = @()
if (Test-RootPath 'dashboard/interviews.json') {
    foreach ($iv in @((Read-RootJson 'dashboard/interviews.json').interviews)) {
        if (-not $iv.id) { continue }
        $ivRows += [pscustomobject][ordered]@{
            id = "$($iv.id)"; company = "$($iv.company)"; title = "$($iv.title)"; date = "$($iv.date)"; time = "$($iv.time)"; round = "$($iv.round)"
            format = "$($iv.format)"; with_role = "$($iv.with_role)"; status = "$($iv.status)"; note = "$($iv.note)"
            prep_ready = [bool]($iv.prep_file -and (Test-RootPath "$($iv.prep_file)")); debrief_done = [bool]($iv.debrief_file -and (Test-RootPath "$($iv.debrief_file)"))
            prep_file = "$($iv.prep_file)"
        }
    }
}
if (-not $ivRows.Count) { $ivRows = @([pscustomobject][ordered]@{ id = '_none'; company = ''; title = ''; date = ''; time = ''; round = ''; format = ''; with_role = ''; status = ''; note = 'placeholder so the dataset keeps its columns; no interview is recorded'; prep_ready = $false; debrief_done = $false; prep_file = '' }) }
Save-Rows 'interviews' $ivRows
# Offers (dashboard/offers.json, written by tools/log-offer.ps1): money figures and dates only; equity is kept as the offer's own words.
$ofRows = @()
if (Test-RootPath 'dashboard/offers.json') {
    foreach ($of in @((Read-RootJson 'dashboard/offers.json').offers)) {
        if (-not $of.id) { continue }
        $ofRows += [pscustomobject][ordered]@{
            id = "$($of.id)"; company = "$($of.company)"; title = "$($of.title)"; status = "$($of.status)"; received_on = "$($of.received_on)"; deadline = "$($of.deadline)"
            base = $of.base; bonus_pct = $of.bonus_pct; sign_on = $of.sign_on; first_year_cash = $of.first_year_cash; range_position_pct = $of.range_position_pct
            posted_low = $of.posted_low; posted_high = $of.posted_high; equity_note = "$($of.equity_note)"; note = "$($of.note)"
        }
    }
}
if (-not $ofRows.Count) { $ofRows = @([pscustomobject][ordered]@{ id = '_none'; company = ''; title = ''; status = ''; received_on = ''; deadline = ''; base = $null; bonus_pct = $null; sign_on = $null; first_year_cash = $null; range_position_pct = $null; posted_low = $null; posted_high = $null; equity_note = ''; note = 'placeholder so the dataset keeps its columns; no offer is recorded' }) }
Save-Rows 'offers' $ofRows
$scoreOf = @{}
foreach ($rv in $reviews) { $scoreOf[$rv.id] = $rv.score }
$resRows = @()
foreach ($rs in @($resDef.resumes)) {
    $sc = $null
    if ($rs.run -and $scoreOf.ContainsKey("$($rs.run)")) { $sc = $scoreOf["$($rs.run)"] }
    $bp = $null
    if ($null -ne $rs.builder_share) { $bp = [math]::Round([double]$rs.builder_share * 100, 0) }
    $resRows += [pscustomobject][ordered]@{
        id = "$($rs.id)"; order = [int]$rs.order; name = "$($rs.name)"; kind = "$($rs.kind)"; lane = "$($rs.lane)"; posture = "$($rs.posture)"
        run = $rs.run; bullets = $rs.bullets; words = $rs.words; builder_pct = $bp; score = $sc
        current = [bool]$rs.current; adopted = [bool]$rs.adopted; note = "$($rs.note)"
    }
}
Save-Rows 'resumes' $resRows

# ---------- stories, with a check that every number comes from the bullet bank ----------
$bankBlocks = @()
if (Test-RootPath 'resume-bank/bank.json') { $bankBlocks = @((Read-RootJson 'resume-bank/bank.json').blocks) }
else { Write-Host 'NOTE: resume-bank/bank.json not found (run tools/bootstrap-bank.ps1 once the resume exists); story number checks skipped.' }
$bankText = @{}
foreach ($blk in $bankBlocks) {
    foreach ($b in $blk.bullets) {
        $t = "$($b.label) $($b.body)"
        if ($b.variants) { foreach ($vp in @($b.variants.PSObject.Properties)) { $t += " $($vp.Value.label) $($vp.Value.body)" } }
        $bankText["$($b.id)"] = $t
    }
}
$stories = @((Read-RootJson 'dashboard/stories.json').stories)
foreach ($s in $stories) {
    $allowed = @{}
    foreach ($bid in ("$($s.bullets)" -split ',')) {
        $bk = $bid.Trim()
        if ($bankText.ContainsKey($bk)) { foreach ($n in (Get-Nums $bankText[$bk])) { $allowed[$n] = $true } }
    }
    foreach ($n in (Get-Nums "$($s.headline) $($s.numbers)")) {
        if (-not $allowed.ContainsKey($n)) { Write-Host "WARNING: story $($s.id) cites the number '$n', which is not in its bullets" }
    }
}
Save-Rows 'stories' $stories

# ---------- elevator speech per lane (dashboard/pitch.json, written by /elevator-pitch after the user approves it) ----------
$bankNums = @{}
foreach ($bt in $bankText.Values) { foreach ($n in (Get-Nums $bt)) { $bankNums[($n -replace ',', '')] = $true } }
$piRows = @()
if (Test-RootPath 'dashboard/pitch.json') {
    foreach ($pi in @((Read-RootJson 'dashboard/pitch.json').pitches)) {
        $speech = "$($pi.speech)".Trim()
        if (-not $speech) { continue }
        $piAll = "$($pi.audience) $speech $($pi.terms) $($pi.avoid)"
        if ($piAll -match '[\w.+-]+@[\w-]+\.\w+' -or $piAll -match '\(?\d{3}\)?[\s.-]\d{3}[\s.-]\d{4}' -or $piAll -match 'linkedin\.com/in/') {
            Write-Host "WARNING: pitch $($pi.lane) looks like it contains contact details, so it was not exported"
            continue
        }
        foreach ($n in (Get-Nums $speech)) {
            if (-not $bankNums.ContainsKey(($n -replace ',', ''))) { Write-Host "WARNING: pitch $($pi.lane) cites the number '$n', which is not in the bullet bank" }
        }
        $piWords = @($speech -split '\s+').Count
        if ($piWords -gt 90) { Write-Host "WARNING: pitch $($pi.lane) is $piWords words; keep it under 90 (about 35 seconds spoken)" }
        $piRows += [pscustomobject][ordered]@{
            id = "$($pi.lane)"; lane = "$($pi.lane)"; audience = "$($pi.audience)"; speech = $speech; terms = "$($pi.terms)"; avoid = "$($pi.avoid)"
            words = $piWords; updated = "$($pi.updated)"
        }
    }
}
if (-not $piRows.Count) { $piRows = @([pscustomobject][ordered]@{ id = '_none'; lane = ''; audience = ''; speech = ''; terms = ''; avoid = ''; words = 0; updated = '' }) }
Save-Rows 'pitch' $piRows
Write-Host "Exported to $exportDir"
