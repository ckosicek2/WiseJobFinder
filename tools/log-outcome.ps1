# Records what happened after an application (reply, screen, interview, rejection), so scores can be checked against outcomes.
#
#   powershell -NoProfile -File tools/log-outcome.ps1 -Company "acme" -Stage Rejected -ResponseOn 2026-12-13
#   powershell -NoProfile -File tools/log-outcome.ps1 -Company "globex" -Stage "Recruiter screen" -ResponseOn 2026-12-15 -Referral no -Note "Call booked"
#   powershell -NoProfile -File tools/log-outcome.ps1 -List
#
# Matches an entry in dashboard/outcomes.json by company (and -Title when several jobs share a company). Stage is one of
# No reply, Rejected, Recruiter screen, Interview, Final round, Offer. Keep this file ASCII-only (Windows PowerShell 5.1 reads scripts as ANSI).
param(
    [string]$Company,
    [string]$Title,
    [ValidateSet('No reply', 'Rejected', 'Recruiter screen', 'Interview', 'Final round', 'Offer')][string]$Stage,
    [string]$ResponseOn,
    [ValidateSet('yes', 'no', 'unknown')][string]$Referral,
    [string]$Note,
    [switch]$List,
    [string]$Root
)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
if (-not $Root) { $Root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath }
$path = Join-Path $Root 'dashboard/outcomes.json'
if (-not (Test-Path -LiteralPath $path)) { throw 'dashboard/outcomes.json does not exist.' }
$doc = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
$rows = @($doc.outcomes)
if ($List -or -not $Company) {
    foreach ($r in $rows) { Write-Host ("{0,-18} {1} | {2} (applied {3}, replied {4}, referral {5})" -f $r.stage, $r.company, $r.title, $r.applied_on, $r.response_on, $r.referral) }
    return
}
if (-not $Stage -and -not $ResponseOn -and -not $Referral -and -not $Note) { throw 'Give at least one of -Stage, -ResponseOn, -Referral, -Note.' }
$hits = @($rows | Where-Object { "$($_.company)".ToLower().Contains($Company.ToLower()) -and (-not $Title -or "$($_.title)".ToLower().Contains($Title.ToLower())) })
if ($hits.Count -eq 0) { throw "No outcome entry matches '$Company'. Applied jobs are added to dashboard/outcomes.json when their status becomes Applied; list them with -List." }
if ($hits.Count -gt 1) { throw "'$Company' matched $($hits.Count) jobs; add -Title to pick one." }
$h = $hits[0]
if ($Stage) { $h.stage = $Stage }
if ($ResponseOn) { if ($ResponseOn -notmatch '^\d{4}-\d{2}-\d{2}$') { throw '-ResponseOn must be YYYY-MM-DD.' }; $h.response_on = $ResponseOn }
if ($Referral) { $h.referral = $Referral }
if ($Note) { $h.note = $Note }
$utf8 = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($path, ($doc | ConvertTo-Json -Depth 6), $utf8)
Write-Host "Outcome for $($h.company) - $($h.title): $($h.stage), replied $($h.response_on), referral $($h.referral)."
