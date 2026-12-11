# Saves a built resume under a name that carries the company and job title, and keeps the findable index current.
#
#   powershell -NoProfile -File tools/save-resume.ps1 -Source "tailored/<slug>/<built>.docx" -Company "Acme" -Title "Senior Release Train Engineer" -Lane ic -Score 72 [-Version v2] [-Status Planned] [-Note "..."]
#
# Copies the file to tailored/best/ as:  <Your Name> - Resume - <Company> - <Job Title>[ <Version>].docx  (your name comes from config/kit.config.json)
# (characters Windows or links dislike are removed: commas, parentheses, quotes, slashes; "&" becomes "and"),
# records it in tailored/best/index.json and rebuilds tailored/best/README.md, newest first, with active applications on top.
# The built file in tailored/<slug>/ is left where it is. The repo-root resume is never touched. Keep this file ASCII-only.
param(
    [Parameter(Mandatory = $true)][string]$Source,
    [Parameter(Mandatory = $true)][string]$Company,
    [Parameter(Mandatory = $true)][string]$Title,
    [string]$Lane = 'leadership',
    [double]$Score = -1,
    [string]$Version = '',
    [string]$Status = '',
    [string]$Note = '',
    [string]$Root
)

$ErrorActionPreference = 'Stop'
$utf8 = New-Object System.Text.UTF8Encoding($false)
if (-not $Root) { $Root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath }
$cfgPath = Join-Path $Root 'config/kit.config.json'
$candidateName = 'Candidate'
if (Test-Path -LiteralPath $cfgPath) { $cfgObj = Get-Content -LiteralPath $cfgPath -Raw -Encoding UTF8 | ConvertFrom-Json; if ($cfgObj.candidate_name) { $candidateName = "$($cfgObj.candidate_name)" } }
$bestDir = Join-Path $Root 'tailored/best'
New-Item -ItemType Directory -Force -Path $bestDir | Out-Null
$indexPath = Join-Path $bestDir 'index.json'
$readmePath = Join-Path $bestDir 'README.md'

function Get-Clean([string]$s) {
    $t = $s.Replace('&', 'and')
    $t = [regex]::Replace($t, '[\\/:*?"<>|,()'';]', '')
    return ([regex]::Replace($t, '\s+', ' ')).Trim()
}
function Limit-Words([string]$s, [int]$max) {
    if ($s.Length -le $max) { return $s }
    $cut = $s.Substring(0, $max)
    $sp = $cut.LastIndexOf(' ')
    if ($sp -gt 20) { $cut = $cut.Substring(0, $sp) }
    return $cut.Trim()
}

$src = if ([System.IO.Path]::IsPathRooted($Source)) { $Source } else { Join-Path $Root $Source }
if (-not (Test-Path -LiteralPath $src)) { throw "Source not found: $Source" }
$srcItem = Get-Item -LiteralPath $src
$name = (Get-Clean $candidateName) + ' - Resume - ' + (Get-Clean $Company) + ' - ' + (Limit-Words (Get-Clean $Title) 90)
if ($Version) { $name += ' ' + (Get-Clean $Version) }
$name += '.docx'
$dest = Join-Path $bestDir $name
Copy-Item -LiteralPath $src -Destination $dest -Force

$srcRel = $srcItem.FullName
if ($srcRel.StartsWith($Root, [StringComparison]::OrdinalIgnoreCase)) { $srcRel = $srcRel.Substring($Root.Length).TrimStart('\', '/') }
$srcRel = $srcRel -replace '\\', '/'

$entries = @()
if (Test-Path -LiteralPath $indexPath) { $entries = @((Get-Content -LiteralPath $indexPath -Raw -Encoding UTF8 | ConvertFrom-Json).files) }
$scoreOut = $null
if ($Score -ge 0) { $scoreOut = $Score }
$new = [pscustomobject][ordered]@{
    file = $name; company = $Company; title = $Title; version = $Version; lane = $Lane; score = $scoreOut
    built = $srcItem.LastWriteTime.ToString('yyyy-MM-dd'); status = $Status; note = $Note; source = $srcRel
}
$old = @($entries | Where-Object { $_.file -eq $name })[0]
if ($old) {
    if ($null -eq $scoreOut) { $new.score = $old.score }
    if (-not $Status) { $new.status = $old.status }
    if (-not $Note) { $new.note = $old.note }
}
$entries = @($entries | Where-Object { $_.file -ne $name }) + $new

$indexObj = [ordered]@{ note = 'Written by tools/save-resume.ps1. One row per saved resume.'; files = $entries }
[System.IO.File]::WriteAllText($indexPath, ($indexObj | ConvertTo-Json -Depth 6), $utf8)

# README: active applications first, then newest first
$active = @('Planned', 'Applied', 'Interviewing', 'Offer')
$sorted = @($entries | Sort-Object @{ Expression = { if ($active -contains "$($_.status)") { 0 } else { 1 } } }, @{ Expression = { "$($_.built)" }; Descending = $true }, @{ Expression = { "$($_.file)" } })
$sb = New-Object System.Text.StringBuilder
[void]$sb.AppendLine('# Your saved resumes, by role')
[void]$sb.AppendLine('')
[void]$sb.AppendLine(('Every file here is named `' + (Get-Clean $candidateName) + ' - Resume - <Company> - <Job Title>`, so you can tell which job it is for. Each is a draft built from your bullet bank; your own resume file in the repo root is unchanged. The score is the panel''s score for that resume against that role. Resumes for roles you are pursuing (Planned, Applied, Interviewing, Offer) are listed first. Rebuilt by `tools/save-resume.ps1`.'))
[void]$sb.AppendLine('')
[void]$sb.AppendLine('| Resume file | Company | Role | Lane | Score | Built | Status | Full build |')
[void]$sb.AppendLine('|---|---|---|---|---|---|---|---|')
foreach ($e in $sorted) {
    $sc = ''
    if ($null -ne $e.score -and "$($e.score)" -ne '') { $sc = "$($e.score)" }
    $fileCell = "``$($e.file)``"
    $statusCell = "$($e.status)"
    if ($active -contains $statusCell) { $fileCell = "**$fileCell**"; $statusCell = "**$statusCell**" }
    $ver = ''
    if ($e.version) { $ver = " ($($e.version))" }
    $roleCell = ("$($e.title)" + $ver) -replace '\|', '/'
    [void]$sb.AppendLine("| $fileCell | $($e.company) | $roleCell | $($e.lane) | $sc | $($e.built) | $statusCell | ``$($e.source)`` |")
}
[void]$sb.AppendLine('')
[void]$sb.AppendLine('The older builds of a role are kept for history. The full build of each, with its build notes and scored report, is in the folder named in the last column.')
[System.IO.File]::WriteAllText($readmePath, $sb.ToString(), $utf8)

Write-Host "Saved: $dest"
Write-Host "Index: $readmePath"
