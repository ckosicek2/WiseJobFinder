# Lists the leads that qualify for a custom resume but do not have one yet, best score first. Deterministic and read-only.
# A lead qualifies when its score is at or above the minimum (the dashboard's "Nightly tailored resumes" setting, 70 by default),
# it is not set aside (developer exclusion), not closed, not applied for or passed on, and no file in tailored/best/index.json
# matches its company and title. The nightly scan and the catch-up routine use this so a shortened or failed run never silently
# skips the custom-resume step. Keep this file ASCII-only (Windows PowerShell 5.1 reads scripts as ANSI).
#
#   powershell -NoProfile -File tools/list-missing-resumes.ps1 [-Min 70] [-Max 5] [-Json] [-Root <repo>]
param(
    [int]$Min = 70,
    [int]$Max = 0,
    [switch]$Json,
    [string]$Root
)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
if (-not $Root) { $Root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath }
function Norm([string]$s) { return (($s.ToLower().Replace('&', ' and ') -replace '[^a-z0-9]+', ' ').Trim()) }
function StartsW([string]$a, [string]$b) { return ($a -and $b -and ($a -eq $b -or $a.StartsWith($b + ' ') -or $b.StartsWith($a + ' '))) }

$leads = @((Get-Content -LiteralPath (Join-Path $Root 'dashboard/leads.json') -Raw -Encoding UTF8 | ConvertFrom-Json).leads)
$idx = @((Get-Content -LiteralPath (Join-Path $Root 'tailored/best/index.json') -Raw -Encoding UTF8 | ConvertFrom-Json).files)
$closedSet = @('Applied', 'Interviewing', 'Offer', 'Rejected', 'Withdrawn', 'Passed', 'Closed')

# the tracker's status wins over the lead row
$trk = @{}
$csv = Join-Path $Root 'tracker/applications.csv'
if (Test-Path -LiteralPath $csv) { foreach ($r in (Import-Csv -LiteralPath $csv -Encoding UTF8)) { $trk[(Norm $r.company) + '|' + (Norm $r.title)] = $r.status } }

$out = @()
foreach ($l in $leads) {
    if ($l.exclusion) { continue }
    if ($null -eq $l.score -or "$($l.score)" -eq '' -or [double]$l.score -lt $Min) { continue }
    if ($l.closed_on) { continue }
    $st = "$($l.status)"
    $k = (Norm $l.company) + '|' + (Norm $l.title)
    if ($trk.ContainsKey($k)) { $st = $trk[$k] }
    if ($closedSet -contains $st) { continue }
    $has = $false
    foreach ($f in $idx) {
        if ((StartsW (Norm $f.company) (Norm $l.company)) -and ((Norm $f.title) -eq (Norm $l.title) -or (StartsW (Norm $f.title) (Norm $l.title)))) { $has = $true; break }
    }
    if ($has) { continue }
    $out += [pscustomobject]@{ id = $l.id; score = [double]$l.score; lane = $l.lane; company = $l.company; title = $l.title; found = $l.found; status = $st }
}
$out = @($out | Sort-Object -Property @{ Expression = 'score'; Descending = $true }, @{ Expression = 'found'; Descending = $true })
if ($Max -gt 0) { $out = @($out | Select-Object -First $Max) }
if ($Json) { ConvertTo-Json -InputObject @($out) -Depth 4; return }
if (-not $out.Count) { Write-Host "No lead scored $Min or more is missing a custom resume."; return }
Write-Host ("{0} lead(s) scored {1} or more with no custom resume yet (best first):" -f $out.Count, $Min)
foreach ($o in $out) { Write-Host ("  {0,-6} {1,3} {2,-10} {3} | {4}  (found {5}, {6})" -f $o.id, $o.score, $o.lane, $o.company, $o.title, $o.found, $o.status) }
