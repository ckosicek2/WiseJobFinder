# Records job offers and does the arithmetic so no model ever computes pay by hand. Data lives in dashboard/offers.json
# (money figures only; the offer letter itself stays in offers/ and is never uploaded). Computes first-year cash
# (base + base x bonus percent + sign-on), the offer's position inside the posted range, and, with several offers, the gap to the best.
# Keep this file ASCII-only (Windows PowerShell 5.1 reads scripts as ANSI).
#
#   powershell -NoProfile -File tools/log-offer.ps1 -Company "Example Co" -Title "Program Director" -Base 165k -BonusPct 10 -SignOn 10000 -Equity "RSUs, 4 year vest, value not stated" -Deadline 2027-01-10 -PostedLow 102800 -PostedHigh 190204
#   powershell -NoProfile -File tools/log-offer.ps1 -Company "Example Co" -Status negotiating -Base 175k          # update the same offer
#   powershell -NoProfile -File tools/log-offer.ps1 -Show                                                        # side-by-side comparison
#
# Money accepts 185000, 185,000, $185k or 1.2M. Status is received, negotiating, accepted, declined or expired.
param(
    [string]$Company,
    [string]$Title,
    [ValidateSet('received', 'negotiating', 'accepted', 'declined', 'expired')][string]$Status,
    [string]$Base,
    [string]$BonusPct,
    [string]$SignOn,
    [string]$Equity,
    [string]$Relocation,
    [string]$Start,
    [string]$Deadline,
    [string]$Received,
    [string]$PostedLow,
    [string]$PostedHigh,
    [string]$Note,
    [switch]$Show,
    [string]$Root
)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
if (-not $Root) { $Root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath }
$path = Join-Path $Root 'dashboard/offers.json'
$utf8 = New-Object System.Text.UTF8Encoding($false)
if (Test-Path -LiteralPath $path) { $doc = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json } else {
    $doc = [pscustomobject]@{ note = 'Offers: money figures only, computed by tools/log-offer.ps1. The offer letters stay in offers/ and are never uploaded.'; offers = @() }
}
$rows = @($doc.offers)
function Norm([string]$s) { return (($s.ToLower() -replace '[^a-z0-9]+', ' ').Trim()) }
function Parse-Money([string]$s) {
    if (-not $s) { return $null }
    $t = ($s.Trim().ToLower() -replace '[\$,\s]', '')
    $mult = 1
    if ($t.EndsWith('k')) { $mult = 1000; $t = $t.TrimEnd('k') } elseif ($t.EndsWith('m')) { $mult = 1000000; $t = $t.TrimEnd('m') }
    $v = 0.0
    if (-not [double]::TryParse($t, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$v)) { throw "Cannot read '$s' as money." }
    return [math]::Round($v * $mult, 0)
}
function Money($v) { if ($null -eq $v -or "$v" -eq '') { return 'not stated' } $n = [double]$v; $txt = '$' + ([math]::Abs($n)).ToString('N0', [System.Globalization.CultureInfo]::InvariantCulture); if ($n -lt 0) { return '-' + $txt } return $txt }
function Today { return [datetime]::Today }
function Recalc($o) {
    $base = $o.base; $pct = $o.bonus_pct; $so = $o.sign_on
    $bonusAmt = $null; $first = $null; $pos = $null
    if ($null -ne $base -and "$base" -ne '') {
        $bonusAmt = if ($null -ne $pct -and "$pct" -ne '') { [math]::Round([double]$base * [double]$pct / 100, 0) } else { 0 }
        $first = [double]$base + $bonusAmt + $(if ($null -ne $so -and "$so" -ne '') { [double]$so } else { 0 })
        if ($null -ne $o.posted_low -and $null -ne $o.posted_high -and "$($o.posted_low)" -ne '' -and "$($o.posted_high)" -ne '' -and [double]$o.posted_high -gt [double]$o.posted_low) {
            $pos = [math]::Round(100 * ([double]$base - [double]$o.posted_low) / ([double]$o.posted_high - [double]$o.posted_low), 0)
        }
    }
    $o.bonus_amount = $bonusAmt; $o.first_year_cash = $first; $o.range_position_pct = $pos
}

if ($Show -or -not $Company) {
    if (-not $rows.Count) { Write-Host 'No offers recorded yet.'; return }
    $live = @($rows | Where-Object { $_.status -in @('received', 'negotiating', 'accepted') })
    $best = ($live | Where-Object { $null -ne $_.first_year_cash } | Measure-Object -Property first_year_cash -Maximum).Maximum
    foreach ($o in ($rows | Sort-Object { - [double]$(if ($null -ne $_.first_year_cash) { $_.first_year_cash } else { 0 }) })) {
        $gap = if ($live -contains $o -and $null -ne $best -and $null -ne $o.first_year_cash) { $d = [double]$o.first_year_cash - [double]$best; if ($d -eq 0) { 'the best' } else { (Money $d) + ' vs the best' } } else { '' }
        $days = ''
        if ($o.deadline -match '^\d{4}-\d{2}-\d{2}$') { $days = ([datetime]::ParseExact($o.deadline, 'yyyy-MM-dd', $null) - (Today)).Days; $days = "$days day(s) left" }
        Write-Host ("{0} | {1} [{2}]" -f $o.company, $o.title, $o.status)
        Write-Host ("    base {0}; bonus {1}% = {2}; sign-on {3}; first-year cash {4}{5}" -f (Money $o.base), $(if ($null -ne $o.bonus_pct) { $o.bonus_pct } else { 'not stated' }), (Money $o.bonus_amount), (Money $o.sign_on), (Money $o.first_year_cash), $(if ($gap) { " ($gap)" } else { '' }))
        Write-Host ("    posted range {0} to {1}; position in range {2}; deadline {3} {4}" -f (Money $o.posted_low), (Money $o.posted_high), $(if ($null -ne $o.range_position_pct) { "$($o.range_position_pct)%" } else { 'not computed' }), $(if ($o.deadline) { $o.deadline } else { 'not stated' }), $days)
        if ($o.equity_note) { Write-Host "    equity: $($o.equity_note)" }
        if ($o.relocation) { Write-Host "    relocation: $($o.relocation)" }
    }
    Write-Host 'Equity is shown as the offer states it and is NOT in the first-year cash figure.'
    return
}

$entry = $rows | Where-Object { (Norm $_.company).Contains((Norm $Company)) -and (-not $Title -or (Norm $_.title).Contains((Norm $Title))) } | Select-Object -First 1
if (-not $entry) {
    if (-not $Title) { throw 'Give -Title for a new offer.' }
    $slug = ((Norm $Company) -replace ' ', '-') + '-' + ((Norm $Title) -replace ' ', '-')
    if ($slug.Length -gt 80) { $slug = $slug.Substring(0, 80) }
    $entry = [pscustomobject]@{ id = $slug; company = $Company; title = $Title; status = 'received'; received_on = (Get-Date -Format 'yyyy-MM-dd'); deadline = ''; start_date = ''; base = $null; bonus_pct = $null; bonus_amount = $null; sign_on = $null; equity_note = ''; relocation = ''; posted_low = $null; posted_high = $null; first_year_cash = $null; range_position_pct = $null; note = '' }
    $rows += $entry
}
if ($Status) { $entry.status = $Status }
if ($Base) { $entry.base = Parse-Money $Base }
if ($BonusPct) { $entry.bonus_pct = [double]($BonusPct -replace '%', '') }
if ($SignOn) { $entry.sign_on = Parse-Money $SignOn }
if ($Equity) { $entry.equity_note = $Equity }
if ($Relocation) { $entry.relocation = $Relocation }
if ($Start) { $entry.start_date = $Start }
if ($Deadline) { if ($Deadline -notmatch '^\d{4}-\d{2}-\d{2}$') { throw '-Deadline must be YYYY-MM-DD.' }; $entry.deadline = $Deadline }
if ($Received) { $entry.received_on = $Received }
if ($PostedLow) { $entry.posted_low = Parse-Money $PostedLow }
if ($PostedHigh) { $entry.posted_high = Parse-Money $PostedHigh }
if ($Note) { $entry.note = $Note }
Recalc $entry
$doc.offers = @($rows)
[System.IO.File]::WriteAllText($path, ($doc | ConvertTo-Json -Depth 6), $utf8)
Write-Host ("Offer saved: {0} | {1} [{2}]. First-year cash {3} (base {4} + bonus {5} + sign-on {6}); position in posted range: {7}." -f $entry.company, $entry.title, $entry.status, (Money $entry.first_year_cash), (Money $entry.base), (Money $entry.bonus_amount), (Money $entry.sign_on), $(if ($null -ne $entry.range_position_pct) { "$($entry.range_position_pct)%" } else { 'not computed' }))
