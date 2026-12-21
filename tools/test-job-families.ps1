# Checks the job-type title rules against tests/job-family-fixtures.json: every fixture title must land on its expected
# type when the rules in config/job-families.json (or templates/config/job-families.json before setup) are tried in
# title_priority order, first match wins. Exits 1 on any mismatch. Run it after changing a title rule or adding a type.
#
#   powershell -NoProfile -File tools/test-job-families.ps1 [-Config <path>] [-Fixtures <path>]
#
# Keep this file ASCII-only (Windows PowerShell 5.1 reads scripts as ANSI).
param(
    [string]$Config,
    [string]$Fixtures,
    [string]$Root
)
$ErrorActionPreference = 'Stop'
if (-not $Root) { $Root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath }
if (-not $Config) {
    $Config = Join-Path $Root 'config/job-families.json'
    if (-not (Test-Path -LiteralPath $Config)) { $Config = Join-Path $Root 'templates/config/job-families.json' }
}
if (-not $Fixtures) { $Fixtures = Join-Path $Root 'tests/job-family-fixtures.json' }
$cfgObj = Get-Content -LiteralPath $Config -Raw -Encoding UTF8 | ConvertFrom-Json
$cases = @((Get-Content -LiteralPath $Fixtures -Raw -Encoding UTF8 | ConvertFrom-Json).cases)
$known = @($cfgObj.families.PSObject.Properties.Name)
foreach ($p in @($cfgObj.title_priority)) { if ($known -notcontains $p) { throw "title_priority names '$p', which is not a type in $Config" } }
foreach ($k in $known) { if (@($cfgObj.title_priority) -notcontains $k) { Write-Warning "type '$k' is not in title_priority, so no title can match it" } }
$fail = 0
foreach ($c in $cases) {
    $got = ''
    foreach ($f in @($cfgObj.title_priority)) { if ("$($c.title)" -match "(?i)$($cfgObj.families.$f.title_rx)") { $got = $f; break } }
    if (-not $got) { $got = "(none; default $($cfgObj.default_family))" }
    if ($got -ne "$($c.family)") { $fail++; Write-Host ("FAIL  {0,-60} expected {1}, got {2}" -f $c.title, $c.family, $got) }
}
Write-Host ("{0} of {1} title cases pass ({2})" -f ($cases.Count - $fail), $cases.Count, (Split-Path -Leaf $Config))
if ($fail) { exit 1 }
