# Positioning check: which job type a resume READS AS today, and where the same true experience would SCREEN best.
# Built for the common case of strong work framed in one discipline's vocabulary (an agile leader whose titles say
# "Release Train Engineer" or "Agile Operations") while the market screens for another (PMO, program, change).
#
#   powershell -NoProfile -File tools/positioning-check.ps1 [-Resume "<resume.docx or .md>"] [-Sample 8] [-Out reports/positioning/<name>.md] [-Json]
#   & tools/positioning-check.ps1 -Resume @('a.docx','b.docx') -Out reports/positioning/compare.md     # compare versions (in-process: -File cannot pass an array)
#   Without -Resume it checks the resume of record named in config/kit.config.json (resume_file).
#
# For each resume it reports:
#  1. Reads as: the job-type signal in the resume's own headline and titles (title rules) and text (term density), using
#     the job types in config/job-families.json.
#  2. Screens as: the mini screener (tools/screen-sim.ps1) against a sample of postings of every job type: the user's
#     own saved postings labelled by tools/classify-family.ps1 (jobs/*.family.json, newest first, up to -Sample per type)
#     plus the generic reference postings for each type (reference/positioning-profiles/<type>-*.md, written for the kit,
#     not real postings; your own extra profiles can go in config/positioning-profiles/), so it works on day one.
#  4. Demand: how many of your saved postings fall in each type, and expected passes (demand x pass rate). With no saved
#     postings, demand is unknown and the report lists search phrases per type instead of a verdict.
#  5. Outcomes, once logged with tools/log-outcome.ps1: replies by job type and by resume used, so the advice can be
#     checked against what actually happened.
#  3. Per type: average screen score, title match, required-term coverage, pass rate, and the posting words most often
#     missing from the resume. Missing words are vocabulary gaps to check against true experience, never facts to add.
# The resume-positioning-coach agent turns this into advice (descriptors beside official titles, which master to
# build first, true facts to surface). This script never edits a resume and never changes a match score.
param(
    [string[]]$Resume,
    [int]$Sample = 8,
    [string[]]$Family,
    [string]$Out,
    [switch]$Json,
    [string]$Root
)
$ErrorActionPreference = 'Stop'
if (-not $Root) { $Root = Split-Path -Parent $PSScriptRoot }
function Get-FullPath([string]$p) { if ([System.IO.Path]::IsPathRooted($p)) { return $p } return (Join-Path $Root $p) }
function Read-JsonFile([string]$p) { return (Get-Content -LiteralPath $p -Raw -Encoding UTF8 | ConvertFrom-Json) }
$cfgFile = Join-Path $Root 'config\job-families.json'
if (-not (Test-Path -LiteralPath $cfgFile)) { $cfgFile = Join-Path $Root 'templates\config\job-families.json' }
$cfg = Read-JsonFile $cfgFile
if (-not $Resume) {
    $kcPath = Join-Path $Root 'config\kit.config.json'
    if (Test-Path -LiteralPath $kcPath) { $rf = "$((Read-JsonFile $kcPath).resume_file)"; if ($rf) { $Resume = @($rf) } }
    if (-not $Resume) { throw 'Give -Resume <file>, or run /setup-job-search so config/kit.config.json names your resume.' }
}
$fams = @($cfg.families.PSObject.Properties.Name)
if ($Family) { $fams = @($fams | Where-Object { $Family -contains $_ }) }

function Get-ResumeText([string]$path) {
    $full = Get-FullPath $path
    if ($full -match '\.md$|\.txt$') { return (Get-Content -LiteralPath $full -Raw -Encoding UTF8) }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("pos-" + [guid]::NewGuid().ToString('N') + '.docx')
    Copy-Item -LiteralPath $full -Destination $tmp
    try {
        $zip = [System.IO.Compression.ZipFile]::OpenRead($tmp)
        try {
            $e = $zip.GetEntry('word/document.xml'); $sr = New-Object System.IO.StreamReader($e.Open()); $xml = $sr.ReadToEnd(); $sr.Close()
        } finally { $zip.Dispose() }
    } finally { Remove-Item -LiteralPath $tmp -ErrorAction SilentlyContinue }
    $xml = [regex]::Replace($xml, '<w:delText[^>]*>.*?</w:delText>', '')
    $xml = $xml -replace '</w:p>', "`n" -replace '<w:tab/>', ' '
    $t = [regex]::Replace($xml, '<[^>]+>', '')
    return [System.Net.WebUtility]::HtmlDecode($t)
}

function Get-TermCount([string]$text, [string]$term) {
    $esc = [regex]::Escape($term)
    $opt = [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
    if ($term -cmatch '^[A-Z]{2,5}s?$') { $opt = [System.Text.RegularExpressions.RegexOptions]::None }
    return [regex]::Matches($text, "(?<![A-Za-z])$esc(?![A-Za-z])", $opt).Count
}

# Lines that carry the resume's own positioning: the headline area and role header lines (lines with a year range).
# Lines with an email address or a phone number are skipped so contact details are never read into the report.
function Get-TitleLines([string]$text) {
    $lines = @($text -split "`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -notmatch '@' -and $_ -notmatch '\(?\d{3}\)?[\s.\-]\d{3}[\s.\-]\d{4}' })
    $head = @($lines | Select-Object -First 4)
    $roles = @($lines | Where-Object { $_.Length -lt 160 -and $_ -match '(19|20)\d{2}\s*(\p{Pd}|to)\s*((19|20)\d{2}|present|current)' })
    return @($head + $roles)
}

# Sample postings per job type: the user's own labelled postings (newest first), then the reference profile.
$samples = @{}
foreach ($f in $fams) { $samples[$f] = New-Object System.Collections.ArrayList }
$famFiles = @(Get-ChildItem -LiteralPath (Join-Path $Root 'jobs') -Filter '*.family.json' -ErrorAction SilentlyContinue | Sort-Object Name -Descending)
foreach ($ff in $famFiles) {
    try { $fj = Read-JsonFile $ff.FullName } catch { continue }
    $f = "$($fj.family)"
    if (-not $samples.ContainsKey($f) -or $samples[$f].Count -ge $Sample) { continue }
    if ("$($fj.confidence)" -eq 'low') { continue }
    $md = Get-FullPath "$($fj.job_file)"
    if (Test-Path -LiteralPath $md) { [void]$samples[$f].Add($md) }
}
$profDirs = @((Join-Path $Root 'config\positioning-profiles'), (Join-Path $Root 'reference\positioning-profiles'))
foreach ($f in $fams) {
    # Generic reference postings per type: <type>.md or <type>-<anything>.md (for example pmo-director.md), yours first.
    foreach ($pd in $profDirs) {
        foreach ($prof in @(Get-ChildItem -LiteralPath $pd -Filter '*.md' -ErrorAction SilentlyContinue | Where-Object { $_.BaseName -eq $f -or $_.BaseName -like "$f-*" })) { [void]$samples[$f].Add($prof.FullName) }
    }
}
# Demand: how many of the user's own saved postings fall in each job type (the market they are actually seeing).
$demand = @{}; foreach ($ff in $famFiles) { try { $x = "$((Read-JsonFile $ff.FullName).family)"; $demand[$x] = 1 + [int]$demand[$x] } catch {} }
$allJobs = @(); foreach ($f in $fams) { $allJobs += @($samples[$f]) }
if (-not $allJobs.Count) { throw 'No sample postings: add config/positioning-profiles/<type>.md or label saved postings with tools/classify-family.ps1.' }
$jobFam = @{}; foreach ($f in $fams) { foreach ($j in $samples[$f]) { $jobFam[[System.IO.Path]::GetFullPath($j)] = $f } }

$results = @()
foreach ($r in $Resume) {
    $text = Get-ResumeText $r
    $words = [Math]::Max(1, ([regex]::Matches($text, '\S+')).Count)
    $titleText = (Get-TitleLines $text) -join "`n"
    $readsTitle = [ordered]@{}; $readsText = [ordered]@{}
    # Each headline or role-header line counts once, for the first job type whose title rule matches it (the same
    # priority order tools/classify-family.ps1 uses), so "Agile Transformation Leader" counts as agile, not also change.
    foreach ($f in $fams) { $readsTitle[$f] = 0 }
    foreach ($ln in @($titleText -split "`n")) {
        foreach ($pf in @($cfg.title_priority)) { if ($readsTitle.Contains($pf) -and $ln -match "(?i)$($cfg.families.$pf.title_rx)") { $readsTitle[$pf] += 1; break } }
    }
    foreach ($f in $fams) {
        $n = 0; foreach ($t in @($cfg.families.$f.terms)) { $n += Get-TermCount $text $t }
        $readsText[$f] = [Math]::Round(1000.0 * $n / $words, 1)
    }
    $topTitle = @($readsTitle.GetEnumerator() | Sort-Object Value -Descending)[0]
    $topText = @($readsText.GetEnumerator() | Sort-Object Value -Descending)[0]
    $readsAs = if ($topTitle.Value -gt 0) { $topTitle.Key } else { $topText.Key }

    $rows = @((& (Join-Path $PSScriptRoot 'screen-sim.ps1') -Job $allJobs -Resume @((Get-FullPath $r)) -Json -Root $Root | Out-String | ConvertFrom-Json) | ForEach-Object { $_ })
    $per = @()
    foreach ($f in $fams) {
        $mine = @($rows | Where-Object { $jobFam[[System.IO.Path]::GetFullPath((Get-FullPath "$($_.Job)"))] -eq $f })
        if (-not $mine.Count) { continue }
        $miss = @{}
        foreach ($m in $mine) { foreach ($t in @($m.MissingReq)) { if ($t) { $miss["$t"] = 1 + [int]$miss["$t"] } } }
        $topMiss = @($miss.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 8 | ForEach-Object { "$($_.Key) ($($_.Value)/$($mine.Count))" })
        $per += [pscustomobject]@{
            family = $f; label = "$($cfg.families.$f.label)"; postings = $mine.Count
            own_postings = @($mine | Where-Object { "$($_.Job)" -notmatch 'positioning-profiles' }).Count
            avg_screen = [Math]::Round((($mine | Measure-Object Score -Average).Average), 1)
            avg_title = [Math]::Round((($mine | Measure-Object TitleScore -Average).Average), 1)
            avg_req_coverage = [Math]::Round((($mine | Measure-Object CovReq -Average).Average), 1)
            pass_rate = [Math]::Round(100.0 * @($mine | Where-Object { "$($_.Verdict)" -like 'likely passes*' }).Count / $mine.Count)
            knockout_rate = [Math]::Round(100.0 * @($mine | Where-Object { @($_.Knockouts).Count }).Count / $mine.Count)
            demand = [int]$demand[$f]
            # Opportunity: how many of the user's saved postings of this type this resume would be expected to pass.
            expected_passes = [Math]::Round([int]$demand[$f] * (@($mine | Where-Object { "$($_.Verdict)" -like 'likely passes*' }).Count / $mine.Count), 1)
            reads_title_hits = $readsTitle[$f]; reads_text_density = $readsText[$f]
            top_missing = $topMiss
        }
    }
    # A type tested on only one or two postings (for example a generic reference profile alone) is not compared with
    # types tested on many: it cannot be the best fit unless every type is that thin.
    $maxN = ($per | Measure-Object postings -Maximum).Maximum
    $minN = [Math]::Min(3, $maxN)
    foreach ($p in $per) { $p | Add-Member -NotePropertyName comparable -NotePropertyValue ($p.postings -ge $minN) }
    $best = @($per | Where-Object { $_.comparable } | Sort-Object avg_screen -Descending)[0]
    $cur = @($per | Where-Object { $_.family -eq $readsAs })[0]
    $results += [pscustomobject]@{
        resume = [System.IO.Path]::GetFileName($r); words = $words
        reads_as = $readsAs; reads_as_label = "$($cfg.families.$readsAs.label)"
        reads_title = $readsTitle; reads_text = $readsText
        best_screen_family = $best.family; best_screen_label = $best.label; best_screen = $best.avg_screen
        reads_as_screen = $(if ($cur) { $cur.avg_screen } else { $null })
        mismatch = ($best.family -ne $readsAs)
        families = $per
        checked = (Get-Date -Format 'yyyy-MM-dd')
    }
}

# Outcomes: what happened after each application, by job type and by the resume that was (assumed to be) sent.
function Get-OutcomeSummary {
    $ocPath = Join-Path $Root 'dashboard\outcomes.json'; $appPath = Join-Path $Root 'tracker\applications.csv'
    if (-not (Test-Path -LiteralPath $ocPath) -or -not (Test-Path -LiteralPath $appPath)) { return @() }
    $ocRows = @((Read-JsonFile $ocPath).outcomes); if (-not $ocRows.Count) { return @() }
    $apps = @(Import-Csv -LiteralPath $appPath)
    $idx = @(); $ip = Join-Path $Root 'tailored\best\index.json'
    if (Test-Path -LiteralPath $ip) { $idx = @((Read-JsonFile $ip).files) }
    $out = @()
    foreach ($o in $ocRows) {
        $row = @($apps | Where-Object { $_.company -eq $o.company -and $_.title -eq $o.title -and $_.job_file } | Select-Object -Last 1)
        $fam = 'unlabelled'
        if ($row.Count) {
            $jb = (Join-Path $Root ("$($row[0].job_file)" -replace '/', '\')) -replace '\.md$', ''
            if (Test-Path -LiteralPath "$jb.lane.json") { $lj = Read-JsonFile "$jb.lane.json"; if ($lj.family) { $fam = "$($lj.family)" } }
            if ($fam -eq 'unlabelled' -and (Test-Path -LiteralPath "$jb.family.json")) { $fam = "$((Read-JsonFile "$jb.family.json").family)" }
        }
        $used = 'resume of record'
        if (@($idx | Where-Object { "$($_.company)" -eq "$($o.company)" -and "$($_.title)" -eq "$($o.title)" }).Count) { $used = 'tailored resume' }
        $st = "$($o.stage)"
        $out += [pscustomobject]@{ family = $fam; used = $used; replied = ($st -and $st -ne 'No reply'); positive = (@('Recruiter screen', 'Interview', 'Final round', 'Offer') -contains $st) }
    }
    return $out
}
$outcomeRows = @(Get-OutcomeSummary)

if ($Json) { $results | ConvertTo-Json -Depth 8; return }

$md = @('# Positioning check', '', "Checked $(Get-Date -Format 'yyyy-MM-dd'). Screen scores come from the mini screener (tools/screen-sim.ps1), an imitation of a literal first-pass screen: title words, years dated to matching titles, and required terms. They are not match scores and never change one. Missing words are vocabulary to check against true experience, never facts to add.", '')
if ($demand.Count) { $md += '**Your saved postings by job type (demand you are seeing):** ' + (($demand.GetEnumerator() | Sort-Object Value -Descending | ForEach-Object { "$($cfg.families.($_.Key).label) $($_.Value)" }) -join '; ') + '.'; $md += '' }
else {
    $md += '**Demand is unknown:** you have no saved postings yet, so these results compare your resume with generic reference postings only and are not a verdict. Save 2 or 3 real postings for each type you are considering (or search with the phrases below), label them with tools/classify-family.ps1 -All -Write, and run this check again.'
    $md += ''
    foreach ($f in $fams) { $q = @($cfg.families.$f.search_queries); if ($q.Count) { $md += "- $($cfg.families.$f.label): " + (($q | ForEach-Object { '"' + $_ + '"' }) -join ', ') } }
    $md += ''
}
if ($outcomeRows.Count) {
    $md += '## What happened after you applied'
    $md += ''
    $md += 'Replies are any answer other than No reply; positive means a recruiter screen or further. Groups under 5 applications are too few to read a pattern from.'
    $md += ''
    $md += '| Group | Applications | Any reply | Positive |'
    $md += '|---|---|---|---|'
    foreach ($g in @($outcomeRows | Group-Object family) + @($outcomeRows | Group-Object used)) {
        $n = $g.Count; $rp = @($g.Group | Where-Object { $_.replied }).Count; $pp = @($g.Group | Where-Object { $_.positive }).Count
        $lbl = "$($g.Name)"; if ($cfg.families.$lbl) { $lbl = "$($cfg.families.$lbl.label)" }
        $thinO = ''; if ($n -lt 5) { $thinO = ' (too few)' }
        $md += "| $lbl$thinO | $n | $rp ($([Math]::Round(100.0 * $rp / $n))%) | $pp ($([Math]::Round(100.0 * $pp / $n))%) |"
    }
    $md += ''
} else {
    $md += '_No outcomes logged yet. Log each reply or rejection with tools/log-outcome.ps1 so this check can show which job types and resume versions actually get replies; until then the screener is an uncalibrated imitation._'
    $md += ''
}
foreach ($res in $results) {
    $md += "## $($res.resume)"
    $md += ''
    $md += "- **Reads as:** $($res.reads_as_label) (title and headline signals: " + (($res.reads_title.GetEnumerator() | Where-Object { $_.Value -gt 0 } | Sort-Object Value -Descending | ForEach-Object { "$($_.Key) $($_.Value)" }) -join ', ') + ")."
    $md += "- **Screens best as:** $($res.best_screen_label), average $($res.best_screen)" + $(if ($res.mismatch) { " against $($res.reads_as_screen) for the type it reads as. **Positioning gap.**" } else { '. It already reads as the type it screens best for.' })
    $md += ''
    $opp = @($res.families | Where-Object { $_.demand -gt 0 } | Sort-Object expected_passes -Descending)
    if ($opp.Count) { $md += "- **Most opportunity (your saved postings x pass rate):** $($opp[0].label), about $($opp[0].expected_passes) of $($opp[0].demand) postings expected to pass. A type can screen well and still have few openings; weigh both." }
    $md += ''
    $md += '| Job type | Postings tested (yours) | Avg screen | Title match | Required terms | Pass rate | Knockouts | Your postings of this type | Expected passes | Words most often missing |'
    $md += '|---|---|---|---|---|---|---|---|---|---|'
    foreach ($p in @($res.families | Sort-Object @{ Expression = { [int]$_.comparable }; Descending = $true }, @{ Expression = 'avg_screen'; Descending = $true })) {
        $thin = ''; if (-not $p.comparable) { $thin = ' (too few postings to compare)' }
        $md += "| $($p.label)$thin | $($p.postings) ($($p.own_postings)) | $($p.avg_screen) | $($p.avg_title) | $($p.avg_req_coverage)% | $($p.pass_rate)% | $($p.knockout_rate)% | $($p.demand) | $($p.expected_passes) | $(($p.top_missing -join ', ')) |"
    }
    $md += ''
}
$text = $md -join "`n"
if ($Out) {
    $o = Get-FullPath $Out; $dir = Split-Path -Parent $o; if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
    [System.IO.File]::WriteAllText($o, $text, (New-Object System.Text.UTF8Encoding($false)))
    $jo = $o -replace '\.md$', '.json'; [System.IO.File]::WriteAllText($jo, ($results | ConvertTo-Json -Depth 8), (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "Wrote $Out and $(Split-Path -Leaf $jo)"
}
$text
