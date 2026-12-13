# Logs one resume review to the tracker and rebuilds tracker/weaknesses.md.
#
#   Log a review (JSON written by the resume-reviewer agent):
#     powershell -NoProfile -File tools/log-review.ps1 -Json reports/<slug>.json
#   Change a job's status (Reviewed, Planned, Applied, Interviewing, Rejected, Offer, Passed, Withdrawn):
#     powershell -NoProfile -File tools/log-review.ps1 -SetStatus "acme" -Status Applied
#   Rebuild the summary only:
#     powershell -NoProfile -File tools/log-review.ps1 -Rebuild
#   -Root overrides the repo root (used for testing).
#
# Reviews of the same posting (same URL, else same company+title) are versions of ONE job. Status belongs to the job,
# and gap counts use only the latest version of each job so a re-review never double-counts.
param(
    [string]$Json,
    [switch]$Rebuild,
    [string]$SetStatus,
    [string]$Status,
    [string]$AppliedOn,
    [string]$Root
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
if (-not $Root) { $Root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath }
$trackerDir = Join-Path $Root 'tracker'
New-Item -ItemType Directory -Force -Path $trackerDir | Out-Null
$appsPath = Join-Path $trackerDir 'applications.csv'
$gapsPath = Join-Path $trackerDir 'gaps.csv'
$summaryPath = Join-Path $trackerDir 'weaknesses.md'
$inv = [System.Globalization.CultureInfo]::InvariantCulture

# One writer at a time: parallel reviews each read the whole CSV, add a row and rewrite it, so without a lock the last writer
# silently drops the rows the others just added. The mutex is named, so it works across separate PowerShell processes.
$lockName = ('Local\jobsearch-tracker-' + (($Root.ToLower() -replace '[^a-z0-9]', '')))
if ($lockName.Length -gt 200) { $lockName = $lockName.Substring(0, 200) }
$trackerLock = New-Object System.Threading.Mutex($false, $lockName)
try { $null = $trackerLock.WaitOne(180000) } catch [System.Threading.AbandonedMutexException] { }

$validStatuses = @('Reviewed', 'Planned', 'Applied', 'Interviewing', 'Rejected', 'Offer', 'Passed', 'Withdrawn')
$appHeaders = @('report_file', 'date', 'company', 'title', 'location', 'url', 'score', 'band', 'knockout_missing',
    'A_pct', 'B_pct', 'C_pct', 'D_pct', 'E_pct', 'F_pct', 'status', 'resume_last_edited', 'job_file', 'seq')
$gapHeaders = @('report_file', 'date', 'company', 'title', 'score', 'tag', 'requirement', 'category', 'importance',
    'status', 'points_lost', 'fix_type', 'how_to_close')
# Display labels only. Weights and rules live in rubric.md; the reviewer passes each category's weight in the JSON.
$catNames = @{
    A = 'A. Must-have credentials & requirements'; B = 'B. Core skills & tools'; C = 'C. Experience relevance'
    D = 'D. Preferred qualifications'; E = 'E. Evidence strength'; F = 'F. Terminology alignment'
}

function Read-Rows([string]$path) {
    if (Test-Path -LiteralPath $path) { return @(Import-Csv -LiteralPath $path -Encoding UTF8) }
    return @()
}

# Reads applications.csv and gives every row a log-order number (seq). Rows from before seq existed get numbers in file order.
function Read-Apps {
    $rows = @(Read-Rows $appsPath)
    $max = 0
    foreach ($r in $rows) { if ($r.seq -and [int]$r.seq -gt $max) { $max = [int]$r.seq } }
    foreach ($r in $rows) {
        if (-not $r.seq) { $max++; $r | Add-Member -NotePropertyName seq -NotePropertyValue "$max" -Force }
    }
    return $rows
}

function Write-Rows($rows, [string]$path, [string[]]$headers) {
    $rows = @($rows)
    if ($rows.Count -eq 0) {
        Set-Content -LiteralPath $path -Value ('"' + ($headers -join '","') + '"') -Encoding UTF8
    }
    else {
        $rows | Export-Csv -LiteralPath $path -NoTypeInformation -Encoding UTF8
    }
}

function ConvertTo-Num($value) {
    $s = "$value".Trim()
    if ($s -eq '') { return 0.0 }
    return [double]::Parse($s, $inv)
}

function Get-Credit([string]$status) {
    if ($status -eq 'Partial') { return 0.5 }
    if ($status -eq 'Closed') { return 1.0 }
    return 0.0
}

function Esc($text) { return ("$text" -replace '\|', '/' -replace '\r?\n', ' ').Trim() }

function Get-JobKey($row) {
    $u = ("$($row.url)").Trim().ToLower() -replace '\?.*$', ''
    $u = $u.TrimEnd('/')
    if ($u -like 'http*') { return $u }
    return ("$($row.company)|$($row.title)").Trim().ToLower()
}

# ---------- log a review ----------
if ($Json) {
    $r = Get-Content -LiteralPath $Json -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($f in 'date', 'company', 'title', 'report_file', 'score') {
        if ($null -eq $r.$f -or "$($r.$f)" -eq '') { throw "JSON is missing required field '$f'" }
    }
    $reportFile = ($r.report_file -replace '\\', '/')

    $allApps = @(Read-Apps)
    $existing = $allApps | Where-Object { $_.report_file -eq $reportFile } | Select-Object -First 1
    $key = Get-JobKey ([pscustomobject]@{ url = $r.url; company = $r.company; title = $r.title })

    # A re-logged review keeps its status and position. A new version of a known job inherits the job's status.
    $statusVal = 'Reviewed'
    if ($existing -and $existing.status) { $statusVal = $existing.status }
    elseif (-not $existing) {
        $prior = $allApps | Where-Object { (Get-JobKey $_) -eq $key } | Sort-Object { [int]$_.seq } | Select-Object -Last 1
        if ($prior -and $prior.status) { $statusVal = $prior.status }
    }
    if ($existing) { $seqVal = "$($existing.seq)" }
    else {
        $max = 0
        foreach ($x in $allApps) { if ([int]$x.seq -gt $max) { $max = [int]$x.seq } }
        $seqVal = "$($max + 1)"
    }

    $apps = @($allApps | Where-Object { $_.report_file -ne $reportFile })
    $gaps = @(Read-Rows $gapsPath | Where-Object { $_.report_file -ne $reportFile })

    $resumeFile = $null
    if ($r.resume_file) {
        $p = Join-Path $Root $r.resume_file
        if (Test-Path -LiteralPath $p) { $resumeFile = Get-Item -LiteralPath $p }
    }
    if (-not $resumeFile) {
        $resumeFile = Get-ChildItem -LiteralPath $Root -File |
            Where-Object { $_.Name -match 'resume' -and @('.docx', '.pdf') -contains $_.Extension } |
            Sort-Object LastWriteTime -Descending | Select-Object -First 1
    }
    $resumeDate = ''
    if ($resumeFile) { $resumeDate = $resumeFile.LastWriteTime.ToString('yyyy-MM-dd') }

    $pct = @{}
    foreach ($c in 'A', 'B', 'C', 'D', 'E', 'F') {
        $cs = $null
        if ($r.category_scores) { $cs = $r.category_scores.$c }
        if ($cs -and $cs.weight -and [double]$cs.weight -gt 0) {
            $pct[$c] = ([math]::Round(100 * [double]$cs.earned / [double]$cs.weight, 1)).ToString($inv)
        }
        else { $pct[$c] = '' }
    }

    $newApp = [pscustomobject][ordered]@{
        report_file = $reportFile; date = $r.date; company = $r.company; title = $r.title
        location = $r.location; url = $r.url; score = [int]$r.score; band = $r.band
        knockout_missing = [string]([bool]$r.knockout_missing)
        A_pct = $pct['A']; B_pct = $pct['B']; C_pct = $pct['C']; D_pct = $pct['D']; E_pct = $pct['E']; F_pct = $pct['F']
        status = $statusVal; resume_last_edited = $resumeDate; job_file = $r.job_file; seq = $seqVal
    }

    $newGaps = @()
    foreach ($g in @($r.gaps)) {
        if (-not $g) { continue }
        $tag = ("$($g.tag)").Trim().ToLower()
        if ($tag -notmatch '^[a-z0-9]+(-[a-z0-9]+)*$') { throw "Gap tag '$tag' must be kebab-case (letters, digits, hyphens)." }
        if (@('Missing', 'Partial') -notcontains $g.status) { throw "Gap '$tag' has status '$($g.status)'; use Missing or Partial." }
        $newGaps += [pscustomobject][ordered]@{
            report_file = $reportFile; date = $r.date; company = $r.company; title = $r.title; score = [int]$r.score
            tag = $tag; requirement = $g.requirement; category = $g.category; importance = $g.importance
            status = $g.status; points_lost = ([math]::Round((ConvertTo-Num $g.points_lost), 2)).ToString($inv)
            fix_type = $g.fix_type; how_to_close = $g.how_to_close
        }
    }

    Write-Rows ((@($apps) + $newApp) | Sort-Object { [int]$_.seq }) $appsPath $appHeaders
    Write-Rows (@($gaps) + $newGaps) $gapsPath $gapHeaders
    Write-Host "Logged: $($r.company) - $($r.title) | score $($r.score) | $($newGaps.Count) gaps | status $statusVal"
}

# ---------- change a job's status ----------
if ($SetStatus) {
    if ($validStatuses -notcontains $Status) { throw "-Status must be one of: $($validStatuses -join ', ')" }
    $rows = @(Read-Apps)
    $hits = @($rows | Where-Object { "$($_.company) $($_.title) $($_.report_file) $($_.url)" -like "*$SetStatus*" })
    $keys = @($hits | ForEach-Object { Get-JobKey $_ } | Sort-Object -Unique)
    if ($keys.Count -ne 1) {
        throw "'$SetStatus' matched $($keys.Count) different jobs; use a more specific company, title or report file."
    }
    foreach ($row in $rows) { if ((Get-JobKey $row) -eq $keys[0]) { $row.status = $Status } }
    Write-Rows $rows $appsPath $appHeaders
    Write-Host "Status for $($hits[0].company) - $($hits[0].title) set to $Status (all versions)"
    # Remember the day a job was applied for, so the dashboard can count applications this week.
    if ($Status -eq 'Applied') {
        $apPath = Join-Path $Root 'dashboard/applied.json'
        $apList = @()
        if (Test-Path -LiteralPath $apPath) {
            $apObj = Get-Content -LiteralPath $apPath -Raw -Encoding UTF8 | ConvertFrom-Json
            $apList = @($apObj.applied)
        }
        $apDay = $AppliedOn
        if (-not $apDay) { $apDay = (Get-Date).ToString('yyyy-MM-dd') }
        $apHit = $apList | Where-Object { ([string]$_.company).ToLower() -eq ([string]$hits[0].company).ToLower() -and ([string]$_.title).ToLower() -eq ([string]$hits[0].title).ToLower() }
        if (-not $apHit) {
            $apList += [pscustomobject]@{ company = [string]$hits[0].company; title = [string]$hits[0].title; applied_on = $apDay }
            $apOut = [ordered]@{ note = 'Day each job was applied for. applied_on is blank when the day is unknown. Written by tools/log-review.ps1 when a status becomes Applied.'; applied = @($apList) }
            [System.IO.File]::WriteAllText($apPath, (ConvertTo-Json -InputObject $apOut -Depth 4), (New-Object System.Text.UTF8Encoding($false)))
            Write-Host "Recorded applied day $apDay"
            # Start an outcome row so what happens next (reply, screen, interview, rejection) can be logged with tools/log-outcome.ps1.
            $ocPath = Join-Path $Root 'dashboard/outcomes.json'
            if (Test-Path -LiteralPath $ocPath) {
                $ocObj = Get-Content -LiteralPath $ocPath -Raw -Encoding UTF8 | ConvertFrom-Json
                $ocList = @($ocObj.outcomes)
                $ocList += [pscustomobject]@{ company = [string]$hits[0].company; title = [string]$hits[0].title; applied_on = $apDay; stage = 'No reply'; response_on = ''; referral = 'unknown'; note = '' }
                $ocObj.outcomes = $ocList
                [System.IO.File]::WriteAllText($ocPath, (ConvertTo-Json -InputObject $ocObj -Depth 6), (New-Object System.Text.UTF8Encoding($false)))
            }
        }
    }
}
elseif ($Rebuild -and (Test-Path -LiteralPath $appsPath)) {
    # Rewrite once so rows gain the seq column.
    Write-Rows @(Read-Apps) $appsPath $appHeaders
}

# ---------- rebuild the summary ----------
$apps = @(Read-Apps | Sort-Object { [int]$_.seq })
$gaps = @(Read-Rows $gapsPath)

# Lane of each review: the posting's plan posture decides it (systems-building = IC, anything else = leadership). The two lanes
# are reported separately so a requirement that only one kind of role asks for never counts against the other.
function Get-AppLane($a) {
    $jf = ("$($a.job_file)" -replace '/', '\') -replace '\.md$', '.resume-plan.json'
    if ($jf) {
        $pp = Join-Path $Root $jf
        if (Test-Path -LiteralPath $pp) {
            $pl = Get-Content -LiteralPath $pp -Raw -Encoding UTF8 | ConvertFrom-Json
            if ("$($pl.posture)" -eq 'systems-building') { return 'ic' }
        }
    }
    return 'leadership'
}
$laneOfApp = @{}
foreach ($a in $apps) { $laneOfApp[$a.report_file] = Get-AppLane $a }
$laneTitle = @{ leadership = 'Leadership roles'; ic = 'Hands-on and delivery roles (IC)' }

$jobOf = @{}; $seqOf = @{}; $verOf = @{}; $verCount = @{}
foreach ($a in $apps) {
    $k = Get-JobKey $a
    $jobOf[$a.report_file] = $k
    $seqOf[$a.report_file] = [int]$a.seq
    if (-not $verCount.ContainsKey($k)) { $verCount[$k] = 0 }
    $verCount[$k] = $verCount[$k] + 1
    $verOf[$a.report_file] = $verCount[$k]
}
$latest = @{}
foreach ($a in $apps) { $latest[$jobOf[$a.report_file]] = $a }       # apps are in log order, so the last one wins
$latestApps = @($latest.Values | Sort-Object { [int]$_.seq })
$latestSet = @{}
foreach ($a in $latestApps) { $latestSet[$a.report_file] = $true }
$jobCount = $latestApps.Count
$allApps = $apps; $allGaps = $gaps; $latestAll = $latestApps
$laneOfJob = @{}
foreach ($a in $apps) { $laneOfJob[$jobOf[$a.report_file]] = $laneOfApp[$a.report_file] }

$sb = New-Object System.Text.StringBuilder
function Add-Line([string]$s = '') { [void]$sb.AppendLine($s) }

$appliedCount = @($latestApps | Where-Object { @('Reviewed', 'Planned', 'Passed') -notcontains $_.status }).Count
$plannedCount = @($latestApps | Where-Object { $_.status -eq 'Planned' }).Count
Add-Line '# Resume weakness tracker'
Add-Line ''
Add-Line "Generated $(Get-Date -Format 'yyyy-MM-dd') from $($apps.Count) reviews of $jobCount jobs ($appliedCount applied or beyond, $plannedCount planned). Rebuilt automatically; do not edit by hand."
Add-Line "Source data: ``tracker/applications.csv`` and ``tracker/gaps.csv``. Change a job's status with ``tools/log-review.ps1 -SetStatus <company> -Status Applied``."
Add-Line 'Reviews of the same posting are versions of one job: counts below use the latest version of each job, so re-reviewing never double-counts.'
Add-Line 'The two lanes are reported separately below, each with its own averages, gaps and next steps. A requirement that only an executive posting asks for never counts against the IC lane, and the reverse.'
Add-Line ''

if ($apps.Count -eq 0) {
    Add-Line 'No reviews logged yet.'
}
else {
    foreach ($laneKey in @('leadership', 'ic')) {
    $apps = @($allApps | Where-Object { $laneOfApp[$_.report_file] -eq $laneKey })
    if ($apps.Count -eq 0) { continue }
    $gaps = @($allGaps | Where-Object { $laneOfApp.ContainsKey($_.report_file) -and $laneOfApp[$_.report_file] -eq $laneKey })
    $latestApps = @($latestAll | Where-Object { $laneOfApp[$_.report_file] -eq $laneKey })
    $latestSet = @{}
    foreach ($a in $latestApps) { $latestSet[$a.report_file] = $true }
    $jobCount = $latestApps.Count
    Add-Line "## $($laneTitle[$laneKey])"
    Add-Line ''
    Add-Line "Only postings in this lane count here: $jobCount job(s), $($apps.Count) review(s)."
    Add-Line ''
    Add-Line '### Score history'
    Add-Line ''
    Add-Line '| Date | Company | Role | Version | Score | Band | Status | Resume last edited |'
    Add-Line '|---|---|---|---|---|---|---|---|'
    foreach ($a in $apps) {
        Add-Line "| $($a.date) | $(Esc $a.company) | $(Esc $a.title) | v$($verOf[$a.report_file]) | $($a.score) | $(Esc $a.band) | $($a.status) | $($a.resume_last_edited) |"
    }
    Add-Line ''
    $scores = @($latestApps | ForEach-Object { [double]$_.score })
    Add-Line ('Average score across jobs (latest version of each): {0:N0}.' -f (($scores | Measure-Object -Average).Average))
    $progress = @()
    foreach ($k in ($verCount.Keys | Sort-Object)) {
        if ($verCount[$k] -lt 2) { continue }
        if ($laneOfJob[$k] -ne $laneKey) { continue }
        $vers = @($apps | Where-Object { $jobOf[$_.report_file] -eq $k })
        $delta = [int]$vers[-1].score - [int]$vers[0].score
        $sign = ''
        if ($delta -gt 0) { $sign = '+' }
        $progress += ('- {0}, {1}: {2} ({3}{4})' -f $vers[0].company, $vers[0].title, (($vers | ForEach-Object { $_.score }) -join ' -> '), $sign, $delta)
    }
    if ($progress.Count -gt 0) {
        Add-Line ''
        Add-Line '**Progress on re-reviewed postings** (scores are only strictly comparable when the requirement list was frozen between versions):'
        Add-Line ''
        foreach ($line in $progress) { Add-Line $line }
    }
    Add-Line ''

    Add-Line '### Category strength (average % of each category''s points earned, latest version of each job)'
    Add-Line ''
    Add-Line '| Category | Avg % earned | Jobs |'
    Add-Line '|---|---|---|'
    foreach ($c in 'A', 'B', 'C', 'D', 'E', 'F') {
        $vals = @($latestApps | ForEach-Object { $_."${c}_pct" } | Where-Object { "$_" -ne '' } | ForEach-Object { ConvertTo-Num $_ })
        if ($vals.Count -gt 0) {
            Add-Line ("| {0} | {1:N0}% | {2} |" -f $catNames[$c], (($vals | Measure-Object -Average).Average), $vals.Count)
        }
    }
    Add-Line ''

    # ----- gap analysis -----
    $openRows = @()
    $closedRows = @()
    foreach ($grp in ($gaps | Group-Object tag)) {
        $obs = @()
        foreach ($rep in ($grp.Group | Group-Object report_file)) {
            if (-not $seqOf.ContainsKey($rep.Name)) { continue }
            $worst = 'Partial'
            if (@($rep.Group | Where-Object { $_.status -eq 'Missing' }).Count -gt 0) { $worst = 'Missing' }
            $lost = 0.0
            foreach ($x in $rep.Group) { $lost += (ConvertTo-Num $x.points_lost) }
            $obs += [pscustomobject]@{ report = $rep.Name; seq = $seqOf[$rep.Name]; job = $jobOf[$rep.Name]; status = $worst; credit = (Get-Credit $worst); lost = $lost; date = $rep.Group[0].date }
        }
        if ($obs.Count -eq 0) { continue }
        # A gap that an earlier version of the same job had, but a later version lacks, counts as closed.
        foreach ($a in $apps) {
            if (@($obs | Where-Object { $_.report -eq $a.report_file }).Count -gt 0) { continue }
            $earlier = @($obs | Where-Object { $_.job -eq $jobOf[$a.report_file] -and $_.seq -lt $seqOf[$a.report_file] -and $_.credit -lt 1 })
            if ($earlier.Count -gt 0) {
                $obs += [pscustomobject]@{ report = $a.report_file; seq = $seqOf[$a.report_file]; job = $jobOf[$a.report_file]; status = 'Closed'; credit = 1.0; lost = 0.0; date = $a.date }
            }
        }
        $obs = @($obs | Sort-Object seq)
        $cur = @($obs | Where-Object { $latestSet.ContainsKey($_.report) -and $_.status -ne 'Closed' })

        if ($cur.Count -eq 0) {
            if ($obs[-1].status -eq 'Closed') { $closedRows += [pscustomobject]@{ Tag = $grp.Name; FirstSeen = $obs[0].date; ClosedOn = $obs[-1].date } }
            continue
        }
        $total = ($cur | Measure-Object -Property lost -Sum).Sum
        if ($obs.Count -lt 2) { $trend = 'Seen once' }
        elseif ($obs[-1].credit -gt $obs[0].credit) { $trend = 'Improving' }
        elseif ($obs[-1].credit -eq $obs[0].credit) { $trend = 'NOT IMPROVING' }
        else { $trend = 'Getting worse' }
        $worstNow = 'Partial'
        if (@($cur | Where-Object { $_.status -eq 'Missing' }).Count -gt 0) { $worstNow = 'Missing' }
        $latestHow = $grp.Group | Where-Object { $latestSet.ContainsKey($_.report_file) -and $_.how_to_close } |
            Sort-Object { $seqOf[$_.report_file] } | Select-Object -Last 1
        $openRows += [pscustomobject]@{
            Tag = $grp.Name; Jobs = $cur.Count; Total = $total; Avg = $total / $cur.Count; Worst = $worstNow
            FirstSeen = $obs[0].date; LastSeen = $cur[-1].date; Trend = $trend; Reviews = $obs.Count
            Fix = $(if ($latestHow) { $latestHow.fix_type } else { '' })
            How = $(if ($latestHow) { $latestHow.how_to_close } else { '' })
        }
    }
    $openRows = @($openRows | Sort-Object -Property @{ Expression = 'Total'; Descending = $true }, @{ Expression = 'Tag'; Descending = $false })

    Add-Line '### Stuck gaps (logged in 2+ reviews, no improvement)'
    Add-Line ''
    $stuck = @($openRows | Where-Object { $_.Reviews -ge 2 -and @('NOT IMPROVING', 'Getting worse') -contains $_.Trend })
    if ($apps.Count -lt 2) { Add-Line 'Needs at least two reviews to tell.' }
    elseif ($stuck.Count -eq 0) { Add-Line 'None. Every repeated gap is improving or closed.' }
    else {
        foreach ($s in $stuck) {
            Add-Line ("- **{0}**: open in {1} of {2} jobs ({3:N1} points lost), {4} since first logged {5}." -f $s.Tag, $s.Jobs, $jobCount, $s.Total, $s.Trend.ToLower(), $s.FirstSeen)
        }
    }
    Add-Line ''

    if ($closedRows.Count -gt 0) {
        Add-Line '### Closed gaps (present in an earlier version of a posting, gone in a later one)'
        Add-Line ''
        foreach ($c in ($closedRows | Sort-Object Tag)) { Add-Line "- **$($c.Tag)**: first logged $($c.FirstSeen), closed by the review of $($c.ClosedOn)." }
        Add-Line ''
    }

    Add-Line '### Open gaps, ranked by points lost (latest version of each job)'
    Add-Line ''
    if ($openRows.Count -eq 0) { Add-Line 'No open gaps logged.' }
    else {
        Add-Line '| # | Gap | Jobs | Total pts lost | Avg pts lost | Worst | First seen | Last seen | Trend |'
        Add-Line '|---|---|---|---|---|---|---|---|---|'
        $i = 0
        foreach ($g in $openRows) {
            $i++
            Add-Line ("| {0} | {1} | {2} of {3} | {4:N1} | {5:N1} | {6} | {7} | {8} | {9} |" -f $i, $g.Tag, $g.Jobs, $jobCount, $g.Total, $g.Avg, $g.Worst, $g.FirstSeen, $g.LastSeen, $g.Trend)
        }
        Add-Line ''
        Add-Line 'A gap that is missing from a different posting can simply mean that posting did not ask for it. Only a later version of the same posting counts as closing a gap.'
        Add-Line ''
        Add-Line '### How to close the biggest gaps (latest suggestion per gap)'
        Add-Line ''
        foreach ($g in ($openRows | Select-Object -First 8)) {
            $fixTag = ''
            if ($g.Fix) { $fixTag = " [$($g.Fix)]" }
            Add-Line "- **$($g.Tag)**$fixTag $(Esc $g.How)"
        }
    }
    Add-Line ''
    }
}

[System.IO.File]::WriteAllText($summaryPath, $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))
Write-Host "Summary: $summaryPath"

try { $trackerLock.ReleaseMutex() } catch { }
