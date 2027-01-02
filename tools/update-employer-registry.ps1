# Downloads the public employer job-board registry from the career-ops project (employers/boards/<ats>/*.ndjson) and flattens it
# into cache/employers/registry.json for tools/scan-employers.ps1. Only public registry data is fetched; nothing about the
# user or the resume is sent. Re-running is safe: it overwrites the cache. Keep this file ASCII-only.
#
#   powershell -NoProfile -File tools/update-employer-registry.ps1
#   powershell -NoProfile -File tools/update-employer-registry.ps1 -Ats greenhouse,lever
#
# Registry data: career-ops-hq/career-ops, employers/, CC BY 4.0, licensor Santiago Fernandez de Valderrama,
# https://github.com/career-ops-hq/career-ops (attribution is written to cache/employers/NOTICE.txt).
# Output rows: {ats, region, board, name, careers_url}; retired rows are skipped; deduped on careers_url.
param(
    [string[]]$Ats = @('greenhouse', 'lever', 'ashby', 'smartrecruiters', 'workable', 'workday', 'phenom', 'successfactors'),
    [string]$Root
)
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
if (-not $Root) { $Root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath }

# powershell -File passes -Ats a,b as one string; split it
$Ats = @($Ats | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim().ToLowerInvariant() } | Where-Object { $_ })
$ua = 'job-search-board-reader/1.0'
$cacheDir = Join-Path $Root 'cache\employers'
$regDir = Join-Path $cacheDir 'registry'
New-Item -ItemType Directory -Force -Path $regDir | Out-Null
$utf8 = New-Object System.Text.UTF8Encoding($false)

$wc = New-Object System.Net.WebClient
$wc.Headers['User-Agent'] = $ua
$wc.Encoding = [System.Text.Encoding]::UTF8

# 1. list the registry files
$treeUrl = 'https://api.github.com/repos/career-ops-hq/career-ops/git/trees/HEAD?recursive=1'
$treeJson = $null
try { $treeJson = $wc.DownloadString($treeUrl) } catch { Write-Host "Anonymous GitHub API failed: $($_.Exception.Message)" }
if (-not $treeJson -and (Get-Command gh -ErrorAction SilentlyContinue)) {
    $treeJson = (& gh api 'repos/career-ops-hq/career-ops/git/trees/HEAD?recursive=1') -join "`n"
}
if (-not $treeJson) { Write-Host 'Could not list the registry files.'; exit 2 }
$tree = $treeJson | ConvertFrom-Json
if ($tree.truncated) { Write-Host 'Note: the GitHub tree listing was truncated; some files may be missing.' }
$paths = @($tree.tree | Where-Object { $_.type -eq 'blob' -and $_.path -match '^employers/boards/[^/]+/[^/]+\.ndjson$' } | ForEach-Object { $_.path })
Write-Host "Registry files listed: $($paths.Count)"

# 2. download the chosen ATS files
$rows = New-Object System.Collections.ArrayList
$seen = @{}
$counts = @{}
foreach ($a in $Ats) { $counts[$a] = 0 }
$fetched = 0
foreach ($p in $paths) {
    $parts = $p.Split('/')
    $atsName = $parts[2]
    if ($Ats -notcontains $atsName) { continue }
    $dir = Join-Path $regDir $atsName
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $local = Join-Path $dir $parts[3]
    $text = $null
    try { $text = $wc.DownloadString('https://raw.githubusercontent.com/career-ops-hq/career-ops/main/' + $p) }
    catch { Write-Host "  skip $p ($($_.Exception.Message))"; continue }
    [System.IO.File]::WriteAllText($local, $text, $utf8)
    $fetched++
    foreach ($ln in ($text -split "`r?`n")) {
        if (-not $ln.Trim()) { continue }
        $o = $null
        try { $o = $ln | ConvertFrom-Json } catch { continue }
        if (-not $o -or -not $o.board) { continue }
        if ($o.retired -eq $true) { continue }
        if ($atsName -eq 'workday' -and $o.workday_host -ne 'jobs') { continue }   # the other Workday address style publishes no job list
        $url = [string]$o.careers_url
        if (-not $url) { $url = "$($o.ats)|$($o.region)|$($o.board)" }
        if ($seen.ContainsKey($url)) { continue }
        $seen[$url] = $true
        $rowAts = [string]$o.ats; if (-not $rowAts) { $rowAts = $atsName }
        $rowRegion = [string]$o.region; if (-not $rowRegion) { $rowRegion = 'us' }
        [void]$rows.Add([pscustomobject]@{ ats = $rowAts; region = $rowRegion; board = [string]$o.board; name = [string]$o.name; careers_url = $url })
        if (-not $counts.ContainsKey($rowAts)) { $counts[$rowAts] = 0 }
        $counts[$rowAts]++
    }
}
[System.IO.File]::WriteAllText((Join-Path $cacheDir 'registry.json'), (ConvertTo-Json -InputObject @($rows.ToArray()) -Depth 4 -Compress), $utf8)

$today = (Get-Date).ToString('yyyy-MM-dd')
$notice = @(
    'Employer registry data in cache/employers/ comes from the career-ops project (career-ops-hq/career-ops, employers/ folder),',
    'licensed under Creative Commons Attribution 4.0 International (CC BY 4.0).',
    'Licensor: Santiago Fernandez de Valderrama.',
    'Source: https://github.com/career-ops-hq/career-ops',
    'License: https://creativecommons.org/licenses/by/4.0/',
    "Fetched on $today. The data was reformatted into registry.json (retired rows removed, duplicates merged).",
    'Job listings themselves are read from each employer''s own public job-board API, not from the registry.'
)
[System.IO.File]::WriteAllText((Join-Path $cacheDir 'NOTICE.txt'), (($notice -join "`r`n") + "`r`n"), $utf8)

Write-Host "Files downloaded: $fetched"
foreach ($k in ($counts.Keys | Sort-Object)) { Write-Host ("  {0,-16} {1}" -f $k, $counts[$k]) }
Write-Host "Total boards: $($rows.Count)  -> cache/employers/registry.json"
