# Labels each job posting with a job type (family) from config/job-families.json (templates/config/job-families.json before setup).
# The family picks the master resume a tailored build starts from (see the config). This is a rules-based first pass:
# the title decides when a title rule matches, and the density of each family's terms in the posting text confirms or
# questions it. With -Screen it also runs tools/screen-sim.ps1 against each family's master resume and records which
# master screens best, as a second opinion. The resume-lane-classifier agent reads the result and may overrule it on
# meaning; a user instruction overrules both (set "family_source": "user" in jobs/<job>.lane.json).
#
#   powershell -NoProfile -File tools/classify-family.ps1 -Job jobs/<job>.md [-Screen] [-Write]
#   powershell -NoProfile -File tools/classify-family.ps1 -All [-Screen] [-Write] [-Leads]
#
# -Write writes jobs/<job>.family.json and adds family fields to jobs/<job>.lane.json unless an agent or the user set them.
# -Leads also sets "family" on each lead in dashboard/leads.json whose link matches a job file's source URL.
# Never reads or prints contact details; it reads postings only.
param(
    [string[]]$Job,
    [switch]$All,
    [switch]$Screen,
    [switch]$Write,
    [switch]$Leads,
    [switch]$Json,
    [string]$Root
)
$ErrorActionPreference = 'Stop'
if (-not $Root) { $Root = Split-Path -Parent $PSScriptRoot }
function Get-FamilyConfigPath([string]$r) { $p = Join-Path $r 'config\job-families.json'; if (-not (Test-Path -LiteralPath $p)) { $p = Join-Path $r 'templates\config\job-families.json' }; return $p }
$cfgPath = Get-FamilyConfigPath $Root
$cfg = Get-Content -LiteralPath $cfgPath -Raw -Encoding UTF8 | ConvertFrom-Json
$famNames = @($cfg.families.PSObject.Properties.Name)

function Get-FullPath([string]$p) { if ([System.IO.Path]::IsPathRooted($p)) { return $p } return (Join-Path $Root $p) }
function Get-RelPath([string]$p) { $f = (Resolve-Path -LiteralPath $p).Path; if ($f.StartsWith($Root)) { return ($f.Substring($Root.Length).TrimStart('\') -replace '\\', '/') } return $f }

function Read-Posting([string]$path) {
    $raw = Get-Content -LiteralPath $path -Raw -Encoding UTF8
    $title = ''; $url = ''
    $mt = [regex]::Match($raw, '(?m)^\s*(?:\*\*)?Title(?:\*\*)?:\s*(.+)$'); if ($mt.Success) { $title = $mt.Groups[1].Value.Trim() }
    if (-not $title) { $mh = [regex]::Match($raw, '(?m)^#\s+(.+)$'); if ($mh.Success) { $title = $mh.Groups[1].Value.Trim() } }
    $title = ($title -replace '\(page text:.*$', '').Trim()
    $ds = [regex]::Match($title, '^(.+?)\s+(?:\p{Pd}|at)\s+([A-Z][^,]{1,60})$'); if ($ds.Success) { $title = $ds.Groups[1].Value.Trim() }
    $mu = [regex]::Match($raw, '(?m)^\s*(?:Source:\s*)?(https?://\S+)'); if ($mu.Success) { $url = $mu.Groups[1].Value.Trim() }
    $body = ($raw -split "`n" | Where-Object { $_ -notmatch '^\s*(\*\*)?(Source|Company|Title|Location|Pay|Pay shown|Captured|Integrity|Salary|Posted|Work type|Note)(\*\*)?:' }) -join "`n"
    return [pscustomobject]@{ Title = $title; Url = $url; Body = $body }
}

function Get-TermCount([string]$text, [string]$term) {
    # Short all-caps terms (AI, HR, PMO, TPM) match case-sensitively so "ai" inside words never counts.
    $esc = [regex]::Escape($term)
    $opt = [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
    if ($term -cmatch '^[A-Z]{2,5}s?$') { $opt = [System.Text.RegularExpressions.RegexOptions]::None }
    return [regex]::Matches($text, "(?<![A-Za-z])$esc(?![A-Za-z])", $opt).Count
}

function Get-UrlKey([string]$u) {
    if (-not $u) { return '' }
    $x = $u.ToLower() -replace '[?#].*$', '' -replace '/+$', ''
    $li = [regex]::Match($x, 'linkedin\.com/jobs/view/(?:.*-)?(\d{6,})'); if ($li.Success) { return 'li:' + $li.Groups[1].Value }
    return ($x -replace '^https?://(www\.)?', '')
}

function Classify([string]$path) {
    $p = Read-Posting $path
    $words = [Math]::Max(1, ([regex]::Matches($p.Body, '\S+')).Count)
    $dens = [ordered]@{}
    foreach ($f in $famNames) {
        $n = 0; foreach ($t in @($cfg.families.$f.terms)) { $n += Get-TermCount $p.Body $t }
        $dens[$f] = [Math]::Round(1000.0 * $n / $words, 1)
    }
    $titleFam = ''
    foreach ($f in @($cfg.title_priority)) {
        if ($p.Title -match "(?i)$($cfg.families.$f.title_rx)") { $titleFam = $f; break }
    }
    $ranked = @($dens.GetEnumerator() | Where-Object { $_.Key -ne 'platform' } | Sort-Object Value -Descending)
    $bodyFam = $ranked[0].Key; $top = [double]$ranked[0].Value
    $conf = 'medium'; $why = ''
    if ($titleFam) {
        $fam = $titleFam
        $own = [double]$dens[$titleFam]
        if ($titleFam -eq $bodyFam) { $conf = 'high'; $why = "title matches $titleFam and the text uses $titleFam terms most" }
        elseif ($titleFam -eq 'platform') { $conf = 'medium'; $why = "title reads as hands-on platform work; text leans $bodyFam" }
        elseif ($top -gt 0 -and $own -lt 0.4 * $top) { $conf = 'low'; $why = "title matches $titleFam but the text is mostly $bodyFam terms ($top vs $own per 1,000 words)" }
        else { $conf = 'medium'; $why = "title matches $titleFam; text leans $bodyFam ($top vs $own per 1,000 words)" }
    } else {
        $fam = $bodyFam; if (-not $fam -or $top -eq 0) { $fam = $cfg.default_family; $conf = 'low' }
        $why = "no title rule matched; text uses $fam terms most"
        if ($ranked.Count -gt 1 -and $top -gt 0 -and ([double]$ranked[1].Value) -ge 0.8 * $top) { $conf = 'low' }
    }
    $screenRes = $null; $screenBest = ''
    if ($Screen) {
        $masters = [ordered]@{}
        foreach ($f in $famNames) { $mf = "$($cfg.families.$f.master_file)"; if ($mf -and (Test-Path -LiteralPath (Get-FullPath $mf))) { if ($masters.Contains($mf)) { $masters[$mf] = "$($masters[$mf])/$f" } else { $masters[$mf] = $f } } }
        if ($masters.Count) {
            $rows = @((& (Join-Path $PSScriptRoot 'screen-sim.ps1') -Job $path -Resume @($masters.Keys) -Json -Root $Root | Out-String | ConvertFrom-Json) | ForEach-Object { $_ })
            $screenRes = [ordered]@{}
            foreach ($r in $rows) {
                $key = @($masters.Keys | Where-Object { [System.IO.Path]::GetFileName($_) -eq $r.Resume })[0]
                if ($key) { $screenRes[[System.IO.Path]::GetFileNameWithoutExtension($key) -replace '^.* - Resume - ', ''] = [int]$r.Score }
            }
            $best = @($rows | Sort-Object Score -Descending)[0]
            $bk = @($masters.Keys | Where-Object { [System.IO.Path]::GetFileName($_) -eq $best.Resume })[0]
            if ($bk) { $screenBest = $masters[$bk] }
        }
    }
    $f = $cfg.families.$fam
    return [pscustomobject]@{
        job_file = (Get-RelPath $path); title = $p.Title; url = $p.Url
        family = $fam; family_label = "$($f.label)"; lane_hint = "$($f.lane)"; confidence = $conf; why = $why
        title_family = $titleFam; text_family = $bodyFam; density = $dens
        master = "$($f.master)"; master_plan = "$($f.master_plan)"; master_file = "$($f.master_file)"
        screen = $screenRes; screen_best_family = $screenBest
        source = 'rules'; checked = (Get-Date -Format 'yyyy-MM-dd')
    }
}

function Save-JsonFile([string]$p, $obj) {
    $text = $obj | ConvertTo-Json -Depth 12
    [System.IO.File]::WriteAllText($p, $text, (New-Object System.Text.UTF8Encoding($false)))
}

$paths = @()
if ($All) { $paths = @(Get-ChildItem -LiteralPath (Join-Path $Root 'jobs') -Filter '*.md' | Where-Object { $_.Name -notmatch '\.(pillars|requirements|lane|family)\.' } | ForEach-Object { $_.FullName }) }
foreach ($j in @($Job | ForEach-Object { "$_" -split ',' })) { if ($j.Trim()) { $paths += (Get-FullPath $j.Trim()) } }   # -File passes a list as one string: split on commas
if (-not $paths.Count) { throw 'Give -Job <jobs/file.md> (one or more) or -All.' }

$results = @()
foreach ($p in $paths) {
    try { $results += Classify $p } catch { Write-Warning "skipped $p : $($_.Exception.Message)" }
}

if ($Write) {
    foreach ($r in $results) {
        $base = (Get-FullPath $r.job_file) -replace '\.md$', ''
        Save-JsonFile "$base.family.json" $r
        $lanePath = "$base.lane.json"
        if (Test-Path -LiteralPath $lanePath) {
            $lane = Get-Content -LiteralPath $lanePath -Raw -Encoding UTF8 | ConvertFrom-Json
            $src = "$($lane.family_source)"
            if (-not $src -or $src -eq 'rules') {
                foreach ($k in @('family', 'family_confidence', 'family_source', 'family_why')) { if ($lane.PSObject.Properties.Name -contains $k) { $lane.PSObject.Properties.Remove($k) } }
                $lane | Add-Member -NotePropertyName family -NotePropertyValue $r.family
                $lane | Add-Member -NotePropertyName family_confidence -NotePropertyValue $r.confidence
                $lane | Add-Member -NotePropertyName family_source -NotePropertyValue 'rules'
                $lane | Add-Member -NotePropertyName family_why -NotePropertyValue $r.why
                Save-JsonFile $lanePath $lane
            }
        }
    }
}

if ($Leads) {
    $leadsPath = Join-Path $Root 'dashboard\leads.json'
    $ld = Get-Content -LiteralPath $leadsPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $byUrl = @{}; foreach ($r in $results) { $k = Get-UrlKey $r.url; if ($k) { $byUrl[$k] = $r } }
    # Prefer the lane file's family when an agent or the user set it.
    $set = 0; $unmatched = 0
    foreach ($l in @($ld.leads)) {
        $r = $byUrl[(Get-UrlKey "$($l.link)")]
        if (-not $r) { $unmatched++; continue }
        $fam = $r.family
        $lanePath = (Get-FullPath $r.job_file) -replace '\.md$', '.lane.json'
        if (Test-Path -LiteralPath $lanePath) { $lj = Get-Content -LiteralPath $lanePath -Raw -Encoding UTF8 | ConvertFrom-Json; if ($lj.family -and "$($lj.family_source)" -ne 'rules') { $fam = "$($lj.family)" } }
        foreach ($k in @('family', 'job_file')) { if ($l.PSObject.Properties.Name -contains $k) { $l.PSObject.Properties.Remove($k) } }
        $l | Add-Member -NotePropertyName family -NotePropertyValue $fam
        $l | Add-Member -NotePropertyName job_file -NotePropertyValue $r.job_file
        $set++
    }
    if ($Write) { Save-JsonFile $leadsPath $ld; Write-Host "leads.json: family set on $set leads ($unmatched leads have no saved posting)" }
    else { Write-Host "leads: $set would get a family, $unmatched have no saved posting (add -Write to save)" }
}

if ($Json) { $results | ConvertTo-Json -Depth 8; return }
foreach ($r in $results) {
    $s = ''; if ($r.screen) { $s = ' | screen: ' + (($r.screen.GetEnumerator() | ForEach-Object { "$($_.Key -replace '^Master - ', '') $($_.Value)" }) -join ', ') + " (best $($r.screen_best_family))" }
    '{0,-8} {1,-6} {2,-70} {3}{4}' -f $r.family, $r.confidence, ($r.title.Substring(0, [Math]::Min(70, $r.title.Length))), $r.why, $s
}
$grp = $results | Group-Object family | Sort-Object Count -Descending | ForEach-Object { "$($_.Name) $($_.Count)" }
'TOTAL ' + $results.Count + ': ' + ($grp -join ', ')
