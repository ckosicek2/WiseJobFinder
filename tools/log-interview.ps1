# Records interviews (scheduled, done or cancelled) so the dashboard can show what is coming up and whether prep exists.
# Data lives in dashboard/interviews.json. Names of interviewers are never stored: give the role only (recruiter, hiring manager,
# panel, peer, executive). Optionally writes a calendar file (.ics) the user can open in any calendar app: nothing is sent anywhere.
# Keep this file ASCII-only (Windows PowerShell 5.1 reads scripts as ANSI).
#
#   powershell -NoProfile -File tools/log-interview.ps1 -Company "Example Co" -Title "Program Director" -Date 2026-12-22 -Time 14:00 -Round "Recruiter screen" -Format video -With recruiter -Ics
#   powershell -NoProfile -File tools/log-interview.ps1 -Company "Example Co" -Date 2026-12-22 -Status done -Note "Went well; asked about portfolio governance"      # update the one on that date
#   powershell -NoProfile -File tools/log-interview.ps1 -List
#
# Round is free text; a round containing "screen" sets the outcome stage to Recruiter screen, "final" or "onsite" sets Final round,
# anything else sets Interview, and the stage is only ever raised, never lowered (Offer and Rejected are left alone).
param(
    [string]$Company,
    [string]$Title,
    [string]$Date,
    [string]$Time,
    [string]$Round,
    [ValidateSet('phone', 'video', 'onsite', 'other')][string]$Format,
    [string]$With,
    [ValidateSet('scheduled', 'done', 'cancelled')][string]$Status,
    [string]$Note,
    [string]$Prep,
    [int]$Minutes = 60,
    [switch]$Ics,
    [switch]$List,
    [string]$Root
)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
if (-not $Root) { $Root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath }
$path = Join-Path $Root 'dashboard/interviews.json'
$utf8 = New-Object System.Text.UTF8Encoding($false)
if (Test-Path -LiteralPath $path) { $doc = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json } else {
    $doc = [pscustomobject]@{ note = 'Interviews. Interviewer names are never stored, only roles. Maintained by tools/log-interview.ps1.'; interviews = @() }
}
$rows = @($doc.interviews)
function Save-Doc { [System.IO.File]::WriteAllText($path, ($doc | ConvertTo-Json -Depth 6), $utf8) }
function Norm([string]$s) { return (($s.ToLower() -replace '[^a-z0-9]+', ' ').Trim()) }

if ($List -or -not $Company) {
    if (-not $rows.Count) { Write-Host 'No interviews recorded yet.'; return }
    foreach ($r in ($rows | Sort-Object date, time)) { Write-Host ("{0} {1,-5} {2,-9} {3} | {4} ({5}, {6}, with {7})" -f $r.date, $r.time, $r.status, $r.company, $r.title, $r.round, $r.format, $r.with_role) }
    return
}
if ($Date -and $Date -notmatch '^\d{4}-\d{2}-\d{2}$') { throw '-Date must be YYYY-MM-DD.' }
if ($Time -and $Time -notmatch '^\d{1,2}:\d{2}$') { throw '-Time must be HH:MM (24 hour).' }

# find the job in the outcomes list (applied jobs) to get its exact company and title
$outPath = Join-Path $Root 'dashboard/outcomes.json'
$job = $null
if (Test-Path -LiteralPath $outPath) {
    $outs = @((Get-Content -LiteralPath $outPath -Raw -Encoding UTF8 | ConvertFrom-Json).outcomes)
    $hits = @($outs | Where-Object { (Norm "$($_.company)").Contains((Norm $Company)) -and (-not $Title -or (Norm "$($_.title)").Contains((Norm $Title))) })
    if ($hits.Count -eq 1) { $job = $hits[0] } elseif ($hits.Count -gt 1) { throw "'$Company' matched $($hits.Count) applied jobs; add -Title to pick one." }
}
$co = if ($job) { "$($job.company)" } else { $Company }
$ti = if ($job) { "$($job.title)" } else { $Title }
if (-not $ti) { throw "No applied job matches '$Company'. Give -Title so the interview can still be recorded." }

# update an existing entry for the same company, title and date, otherwise add one
$entry = $null
if ($Date) { $entry = $rows | Where-Object { (Norm $_.company) -eq (Norm $co) -and (Norm $_.title) -eq (Norm $ti) -and $_.date -eq $Date } | Select-Object -First 1 }
if (-not $entry) {
    if (-not $Date) { throw 'Give -Date for a new interview.' }
    $entry = [pscustomobject]@{ id = ('iv-' + (Get-Date -Format 'yyyyMMddHHmmss') + '-' + $rows.Count); company = $co; title = $ti; date = $Date; time = ''; round = ''; format = ''; with_role = ''; status = 'scheduled'; prep_file = ''; debrief_file = ''; ics_file = ''; note = '' }
    $rows += $entry
}
if ($Time) { $entry.time = $Time }
if ($Round) { $entry.round = $Round }
if ($Format) { $entry.format = $Format }
if ($With) { $entry.with_role = $With }
if ($Status) { $entry.status = $Status }
if ($Note) { $entry.note = $Note }

# prep file: explicit slug, else the first file in interview/ whose name contains the first word of the company
if ($Prep) { $entry.prep_file = "interview/$Prep.md" }
elseif (-not $entry.prep_file) {
    $first = (Norm $co).Split(' ')[0]
    $dir = Join-Path $Root 'interview'
    if ($first -and (Test-Path -LiteralPath $dir)) {
        $m = Get-ChildItem -LiteralPath $dir -Filter '*.md' | Where-Object { $_.Name -notlike '*debrief*' -and ($_.BaseName.ToLower() -replace '[^a-z0-9]+', ' ').Contains($first) } | Select-Object -First 1
        if ($m) { $entry.prep_file = "interview/$($m.Name)" }
    }
}
$deb = Join-Path $Root ("interview/" + ($entry.prep_file -replace '^interview/', '' -replace '\.md$', '') + '.debrief.md')
if ($entry.prep_file -and (Test-Path -LiteralPath $deb)) { $entry.debrief_file = "interview/" + (Split-Path $deb -Leaf) }

if ($Ics) {
    $dir = Join-Path $Root 'interview'
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
    $safe = (Norm $co) -replace ' ', '-'
    $icsName = "interview/$safe-$($entry.date).ics"
    $d0 = [datetime]::ParseExact($entry.date, 'yyyy-MM-dd', $null)
    $nl = "`r`n"
    $summary = "Interview: $co - $ti" + $(if ($entry.round) { " ($($entry.round))" } else { '' })
    $desc = 'Prep notes: ' + $(if ($entry.prep_file) { $entry.prep_file } else { 'run /interview-prep' }) + '. Read your top stories and the questions to ask.'
    $lines = @('BEGIN:VCALENDAR', 'VERSION:2.0', 'PRODID:-//job-search//interview//EN', 'BEGIN:VEVENT', "UID:$($entry.id)@job-search.local", ("DTSTAMP:" + (Get-Date).ToUniversalTime().ToString('yyyyMMddTHHmmssZ')))
    if ($entry.time) {
        $t = [datetime]::ParseExact($entry.time, 'H:mm', $null)
        $s = $d0.Date.AddHours($t.Hour).AddMinutes($t.Minute)
        $lines += "DTSTART:" + $s.ToString('yyyyMMddTHHmmss')
        $lines += "DTEND:" + $s.AddMinutes($Minutes).ToString('yyyyMMddTHHmmss')
    } else {
        $lines += "DTSTART;VALUE=DATE:" + $d0.ToString('yyyyMMdd')
        $lines += "DTEND;VALUE=DATE:" + $d0.AddDays(1).ToString('yyyyMMdd')
    }
    $lines += "SUMMARY:$summary", "DESCRIPTION:$desc", 'BEGIN:VALARM', 'TRIGGER:-PT30M', 'ACTION:DISPLAY', 'DESCRIPTION:Interview in 30 minutes', 'END:VALARM', 'END:VEVENT', 'END:VCALENDAR'
    [System.IO.File]::WriteAllText((Join-Path $Root $icsName), (($lines -join $nl) + $nl), $utf8)
    $entry.ics_file = $icsName
}
$doc.interviews = @($rows)
Save-Doc

# raise the outcome stage when the interview is scheduled or done (never lower it)
if ($job -and $entry.status -ne 'cancelled') {
    $order = @('No reply', 'Recruiter screen', 'Interview', 'Final round', 'Offer')
    $rd = "$($entry.round)".ToLower()
    $want = if ($rd -match 'final|onsite|on-site|panel') { 'Final round' } elseif ($rd -match 'screen|recruiter|intro') { 'Recruiter screen' } else { 'Interview' }
    $cur = "$($job.stage)"
    if ($cur -in @('Rejected', 'Offer')) { $want = $null }
    elseif ($order.IndexOf($want) -le $order.IndexOf($cur)) { $want = $null }
    if ($want) { & (Join-Path $PSScriptRoot 'log-outcome.ps1') -Root $Root -Company $job.company -Title $job.title -Stage $want -ResponseOn $(if ($entry.date -le (Get-Date -Format 'yyyy-MM-dd')) { $entry.date } else { (Get-Date -Format 'yyyy-MM-dd') }) | Out-Null }
}
Write-Host ("Interview recorded: {0} | {1} on {2} {3} ({4}, {5}); prep: {6}{7}" -f $co, $ti, $entry.date, $entry.time, $(if ($entry.round) { $entry.round } else { 'round not set' }), $entry.status, $(if ($entry.prep_file) { $entry.prep_file } else { 'none yet (run /interview-prep)' }), $(if ($entry.ics_file) { "; calendar file: $($entry.ics_file)" } else { '' }))
