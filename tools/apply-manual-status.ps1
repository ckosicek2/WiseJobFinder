# Copies lead statuses the user set by hand on the dashboard page into the project files, and keeps a ledger
# of what was set manually so no scan or review overwrites it.
#
# The page saves each change as a row under data/users/<id>/jobhunt/leadstatus/<lead id> (fields: status, company,
# title, updated). Claude reads those rows with db_list and writes them to a JSON file (an array of
# {id, status, company, title, updated}), then runs:
#   powershell -NoProfile -File tools/apply-manual-status.ps1 -Rows <rows.json>          (apply)
#   powershell -NoProfile -File tools/apply-manual-status.ps1 -Report                    (list what is protected)
#
# What it does for each row: sets the lead's status in dashboard/leads.json and marks it status_source "manual",
# sets the same status on the matching reviewed job in tracker/applications.csv (through log-review.ps1, only
# for the tracker's own statuses), and records the change in dashboard/manual-status.json. A lead listed in the
# ledger must never have its status changed by a scan or review: only a newer manual row may change it.
param(
    [string]$Rows,
    [switch]$Report,
    [string]$Root = (Split-Path $PSScriptRoot -Parent)
)
$ErrorActionPreference = 'Stop'
$leadsPath = Join-Path $Root 'dashboard\leads.json'
$ledgerPath = Join-Path $Root 'dashboard\manual-status.json'
$trackerPath = Join-Path $Root 'tracker\applications.csv'
$logScript = Join-Path $PSScriptRoot 'log-review.ps1'
$trackerStatuses = @('Reviewed', 'Planned', 'Applied', 'Interviewing', 'Rejected', 'Offer', 'Passed', 'Withdrawn')

function Read-Json([string]$p) { [System.IO.File]::ReadAllText($p, [System.Text.Encoding]::UTF8) | ConvertFrom-Json }
function Write-Json($obj, [string]$p, [int]$depth) {
    $text = $obj | ConvertTo-Json -Depth $depth
    [System.IO.File]::WriteAllText($p, $text, (New-Object System.Text.UTF8Encoding($false)))
}

if (-not (Test-Path $leadsPath)) { throw "No dashboard/leads.json at $leadsPath" }
$leadsDoc = Read-Json $leadsPath
if (Test-Path $ledgerPath) { $ledger = Read-Json $ledgerPath } else { $ledger = [pscustomobject]@{ note = 'Statuses set by hand on the dashboard. Never overwrite these from a scan or review.'; entries = @() } }
$entries = @($ledger.entries)

if ($Report -and -not $Rows) {
    Write-Host "MANUAL STATUS LEDGER: $($entries.Count) lead(s) protected"
    foreach ($e in ($entries | Sort-Object set_at)) {
        Write-Host ("  {0}  {1} | {2} | {3} (was {4}) set {5}" -f $e.lead_id, $e.company, $e.title, $e.status, $e.previous_status, $e.set_at)
    }
    return
}
if (-not $Rows) { throw 'Give -Rows <file.json> or -Report.' }

$incoming = Read-Json (Resolve-Path $Rows)
if ($incoming -isnot [array]) { $incoming = @($incoming) }
$leadList = @($leadsDoc.leads)
$apps = @()
if (Test-Path $trackerPath) { $apps = @(Import-Csv -Path $trackerPath -Encoding UTF8) }
$changed = 0
$same = 0
$problems = @()
$trackerJobs = @()

foreach ($row in $incoming) {
    if (-not $row.id -or -not $row.status) { continue }
    $lead = $leadList | Where-Object { $_.id -eq $row.id } | Select-Object -First 1
    if (-not $lead) { $problems += "No lead with id $($row.id) ($($row.company)); row ignored."; continue }
    $prior = $entries | Where-Object { $_.lead_id -eq $row.id } | Select-Object -First 1
    $stamp = if ($row.updated) { [string]$row.updated } else { (Get-Date).ToUniversalTime().ToString('o') }
    if ($prior -and $prior.status -eq $row.status -and [string]$prior.set_at -ge $stamp) { $same++; continue }
    if ($prior -and $prior.status -eq $row.status) {
        $prior.set_at = $stamp
        $same++
        continue
    }
    $old = [string]$lead.status
    $lead.status = [string]$row.status
    if ($lead.PSObject.Properties['status_source']) { $lead.status_source = 'manual' } else { Add-Member -InputObject $lead -NotePropertyName status_source -NotePropertyValue 'manual' }
    if ($lead.PSObject.Properties['status_set']) { $lead.status_set = $stamp } else { Add-Member -InputObject $lead -NotePropertyName status_set -NotePropertyValue $stamp }
    $entry = [pscustomobject]@{ lead_id = [string]$row.id; company = [string]$lead.company; title = [string]$lead.title; status = [string]$row.status; previous_status = $old; set_at = $stamp; synced_at = (Get-Date).ToUniversalTime().ToString('o') }
    if ($prior) { $entries = @($entries | Where-Object { $_.lead_id -ne $row.id }) }
    $entries += $entry
    $changed++
    Write-Host ("CHANGED  {0} | {1} | {2}: {3} -> {4}" -f $row.id, $lead.company, $lead.title, $old, $row.status)

    # Mirror into the tracker when this lead was reviewed there and the status is one the tracker knows.
    if ($trackerStatuses -contains [string]$row.status) {
        $link = ([string]$lead.link).Split('?')[0].TrimEnd('/').ToLower()
        $hit = $apps | Where-Object {
            ($link -and ([string]$_.url).Split('?')[0].TrimEnd('/').ToLower() -eq $link) -or
            (([string]$_.company).ToLower() -eq ([string]$lead.company).ToLower() -and ([string]$_.title).ToLower() -eq ([string]$lead.title).ToLower())
        } | Select-Object -First 1
        if ($hit) {
            $key = if ($hit.report_file) { [string]$hit.report_file } else { "$($hit.company) $($hit.title)" }
            try {
                $dayOf = (Get-Date).ToString('yyyy-MM-dd')
                try { $dayOf = [datetimeoffset]::Parse($stamp).LocalDateTime.ToString('yyyy-MM-dd') } catch { }
                & powershell -NoProfile -File $logScript -SetStatus $key -Status ([string]$row.status) -AppliedOn $dayOf | Out-Null
                $trackerJobs += "$($hit.company) - $($hit.title)"
            } catch { $problems += "Tracker not updated for $($lead.company) ($($_.Exception.Message))." }
        }
    }
}

$leadsDoc.leads = $leadList
Write-Json $leadsDoc $leadsPath 8
$ledger.entries = $entries
Write-Json $ledger $ledgerPath 6

Write-Host ""
Write-Host "Applied $changed new manual change(s); $same already in step. Ledger now protects $($entries.Count) lead(s)."
if ($trackerJobs.Count) { Write-Host "Tracker updated for: $($trackerJobs -join '; ')" }
foreach ($p in $problems) { Write-Host "WARNING: $p" }
if ($changed) { Write-Host "Next: run tools/dashboard-sync.ps1 and publish (leads and jobs datasets)." }
