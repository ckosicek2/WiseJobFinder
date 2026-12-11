# Keeps the Job Search Command Center in step with the repo. It does not talk to the artifact (only the Claude session can);
# it works out WHICH data files need uploading, and remembers what was published.
#
#   powershell -NoProfile -File tools/dashboard-sync.ps1
#       Re-runs tools/export-dashboard-data.ps1, compares each dashboard/export/*.json with what was last published
#       (dashboard/published.json) and prints the files to upload. Nothing printed as CHANGED or NEW means the page is current.
#   powershell -NoProfile -File tools/dashboard-sync.ps1 -Record "reviews=/_blob/<id>,gaps=/_blob/<id>"
#       After uploading, records each file url and hash so the next run knows it is published. Use one quoted,
#       comma-separated string (powershell -File does not take several values for one parameter).
#   -NoExport skips the export step (use when the export just ran).
#
# A dataset document in the artifact has the same id as its file name (reviews.json is datasets/reviews).
# Keep this file ASCII-only.
param(
    [string]$Root,
    [string[]]$Record,
    [switch]$NoExport
)

$ErrorActionPreference = 'Stop'
if (-not $Root) { $Root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath }
$exportDir = Join-Path $Root 'dashboard/export'
$manifestPath = Join-Path $Root 'dashboard/published.json'
$utf8 = New-Object System.Text.UTF8Encoding($false)

$published = @{}
if (Test-Path -LiteralPath $manifestPath) {
    $mfObj = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($mfObj.files) {
        foreach ($pp in $mfObj.files.PSObject.Properties) { $published[$pp.Name] = @{ sha256 = "$($pp.Value.sha256)"; url = "$($pp.Value.url)"; at = "$($pp.Value.at)" } }
    }
}

function Get-Sha([string]$path) { return (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLower() }

if ($Record) {
    $Record = @($Record | ForEach-Object { $_ -split "," } | Where-Object { $_.Trim() })
    foreach ($entry in $Record) {
        $cut = $entry.IndexOf('=')
        if ($cut -lt 1) { throw "Bad -Record entry '$entry'. Use name=/_blob/<id>" }
        $nm = $entry.Substring(0, $cut).Trim()
        $ur = $entry.Substring($cut + 1).Trim()
        $fp = Join-Path $exportDir "$nm.json"
        if (-not (Test-Path -LiteralPath $fp)) { throw "No export file for '$nm' ($fp)" }
        $published[$nm] = @{ sha256 = (Get-Sha $fp); url = $ur; at = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ') }
        Write-Host "RECORDED $nm -> $ur"
    }
    $outObj = [ordered]@{ note = 'What was last uploaded to the dashboard artifact. Written by tools/dashboard-sync.ps1 -Record; do not edit by hand.'; files = $published }
    [System.IO.File]::WriteAllText($manifestPath, (ConvertTo-Json -InputObject $outObj -Depth 5), $utf8)
    return
}

if (-not $NoExport) {
    $exportLog = @(& powershell -NoProfile -File (Join-Path $PSScriptRoot 'export-dashboard-data.ps1') -Root $Root 2>&1)
    if ($LASTEXITCODE -ne 0) { $exportLog | ForEach-Object { Write-Host $_ }; throw 'export-dashboard-data.ps1 failed' }
    foreach ($ln in $exportLog) { if ("$ln" -match 'WARNING') { Write-Host "$ln" } }
}

$todo = @()
foreach ($f in (Get-ChildItem -LiteralPath $exportDir -Filter '*.json' | Sort-Object Name)) {
    $nm = [System.IO.Path]::GetFileNameWithoutExtension($f.Name)
    $sha = Get-Sha $f.FullName
    $state = 'same'
    if (-not $published.ContainsKey($nm)) { $state = 'NEW' }
    elseif ($published[$nm].sha256 -ne $sha) { $state = 'CHANGED' }
    Write-Host ("{0,-8} {1}" -f $state, $nm)
    if ($state -ne 'same') { $todo += $f.FullName }
}
if ($todo.Count -eq 0) { Write-Host 'DASHBOARD CURRENT: nothing to upload.' }
else {
    Write-Host ("UPLOAD {0} file(s):" -f $todo.Count)
    foreach ($t in $todo) { Write-Host "  $t" }
    Write-Host 'Then merge each matching datasets/<name> document (source.url, updated.at) and run this script with -Record.'
}
