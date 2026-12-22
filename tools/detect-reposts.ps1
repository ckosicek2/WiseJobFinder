# Repost and ghost-job detector. A role that is listed again and again (new link each time) or that comes back after an earlier copy
# closed is a weaker lead: the employer may be fishing for a pool, keeping a pipeline warm or never filling it. This script groups
# dashboard/leads.json leads (and tracker/applications.csv rows) by company and role and flags such groups. It is deterministic,
# makes no network call and never changes a score or a status. Keep this file ASCII-only (Windows PowerShell 5.1 reads scripts as ANSI).
#
#   powershell -NoProfile -File tools/detect-reposts.ps1                 # dry run: print the flagged groups, change nothing
#   powershell -NoProfile -File tools/detect-reposts.ps1 -Days 60        # window for "listed twice close together" (default 90)
#   powershell -NoProfile -File tools/detect-reposts.ps1 -Write          # set repost + repost_note on flagged leads, remove them from the rest
#
# Matching: company names are lowercased, stripped of legal suffixes (inc, llc, ltd, corp, company ...) and reduced to letters and
# digits. Two titles are the same role when their normalised wording is equal, when one contains the other (only if the shorter has
# at least 3 meaningful words), or when their word sets overlap by at least 80 percent (shared words / words of the longer title).
# Links are compared without query strings or trailing slashes; when a link ends in a job id (LinkedIn and others) the id is the key,
# so a lead and its application row for the same posting count as one copy.
# Flagged when the same role appears with DIFFERENT links and (a) their posted-or-found dates are within -Days days of each other,
# or (b) an earlier copy has closed_on set and a later copy is still open.
# -Write: sets "repost": true and "repost_note" on flagged leads, removes both from leads no longer flagged, keeps every other field,
# the top-level keys and the key order, writes UTF-8 without BOM, and copies the old file once per day to
# dashboard/backup-leads-YYYY-MM-DD.json when that file does not already exist. Application rows are read for context and never written.
param(
    [int]$Days = 90,
    [switch]$Write,
    [string]$Root
)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
if (-not $Root) { $Root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath }
$inv = [System.Globalization.CultureInfo]::InvariantCulture
$leadsPath = Join-Path $Root 'dashboard\leads.json'
$appsPath = Join-Path $Root 'tracker\applications.csv'
if (-not (Test-Path -LiteralPath $leadsPath)) { Write-Host "Cannot read $leadsPath"; exit 2 }

# ---------- JSON writer that reproduces the file's layout (2-space indent, CRLF, "key": value) ----------
function ConvertTo-JsonText($v, [int]$level) {
    $pad = '  ' * $level; $pad1 = '  ' * ($level + 1)
    if ($null -eq $v) { return 'null' }
    if ($v -is [string]) {
        $sb = New-Object System.Text.StringBuilder
        [void]$sb.Append('"')
        foreach ($ch in $v.ToCharArray()) {
            $c = [int]$ch
            if ($ch -eq '"') { [void]$sb.Append('\"') }
            elseif ($ch -eq '\') { [void]$sb.Append('\\') }
            elseif ($c -eq 10) { [void]$sb.Append('\n') }
            elseif ($c -eq 13) { [void]$sb.Append('\r') }
            elseif ($c -eq 9) { [void]$sb.Append('\t') }
            elseif ($c -eq 8) { [void]$sb.Append('\b') }
            elseif ($c -eq 12) { [void]$sb.Append('\f') }
            elseif ($c -lt 32) { [void]$sb.Append(('\u{0:x4}' -f $c)) }
            else { [void]$sb.Append($ch) }
        }
        [void]$sb.Append('"')
        return $sb.ToString()
    }
    if ($v -is [bool]) { if ($v) { return 'true' } else { return 'false' } }
    if ($v -is [double] -or $v -is [single] -or $v -is [decimal]) { return ([System.Convert]::ToString($v, $inv)) }
    if ($v -is [int] -or $v -is [long] -or $v -is [int16] -or $v -is [byte]) { return ([System.Convert]::ToString($v, $inv)) }
    if ($v -is [System.Management.Automation.PSCustomObject]) {
        $props = @($v.PSObject.Properties)
        if ($props.Count -eq 0) { return '{}' }
        $parts = foreach ($p in $props) { $pad1 + (ConvertTo-JsonText ([string]$p.Name) 0) + ': ' + (ConvertTo-JsonText $p.Value ($level + 1)) }
        return "{`r`n" + ($parts -join ",`r`n") + "`r`n" + $pad + '}'
    }
    if ($v -is [System.Collections.IEnumerable]) {
        $items = @($v)
        if ($items.Count -eq 0) { return '[]' }
        $parts = foreach ($it in $items) { $pad1 + (ConvertTo-JsonText $it ($level + 1)) }
        return "[`r`n" + ($parts -join ",`r`n") + "`r`n" + $pad + ']'
    }
    return (ConvertTo-JsonText ([string]$v) $level)
}

# ---------- normalisation ----------
$legal = @('inc', 'incorporated', 'llc', 'ltd', 'limited', 'corp', 'corporation', 'company', 'co', 'plc', 'lp', 'llp')
function Get-CompanyKey([string]$name) {
    if (-not $name) { return '' }
    $w = @(($name.ToLower() -replace '[^a-z0-9 ]', ' ') -split '\s+' | Where-Object { $_ -and ($legal -notcontains $_) })
    return (($w -join '') -replace '[^a-z0-9]', '')
}
$stop = @('of', 'and', 'the', 'for', 'in', 'to', 'a', 'an', 'at', 'with', 'remote')
$syn = @{ 'sr' = 'senior'; 'jr' = 'junior'; 'mgr' = 'manager'; 'dir' = 'director'; 'eng' = 'engineer' }
function Get-TitleWords([string]$t) {
    if (-not $t) { return , @() }
    $s = $t.ToLower() -replace '&', ' and ' -replace '[^a-z0-9 ]', ' '
    $out = New-Object System.Collections.ArrayList
    foreach ($w in ($s -split '\s+')) {
        if (-not $w) { continue }
        if ($syn.ContainsKey($w)) { $w = $syn[$w] }
        if ($stop -notcontains $w) { [void]$out.Add($w) }
    }
    return , @($out)
}
function Test-SameRole($a, $b) {
    if ($a.Count -eq 0 -or $b.Count -eq 0) { return $false }
    $sa = ' ' + ($a -join ' ') + ' '; $sb2 = ' ' + ($b -join ' ') + ' '
    if ($sa -eq $sb2) { return $true }
    $short = if ($a.Count -le $b.Count) { $a } else { $b }
    $longS = if ($a.Count -le $b.Count) { $sb2 } else { $sa }
    if ($short.Count -ge 3 -and $longS.Contains(' ' + ($short -join ' ') + ' ')) { return $true }
    $setA = @($a | Select-Object -Unique); $setB = @($b | Select-Object -Unique)
    $common = @($setA | Where-Object { $setB -contains $_ }).Count
    $den = [math]::Max($setA.Count, $setB.Count)
    return (($common / [double]$den) -ge 0.8)
}
function Get-LinkKey([string]$u) {
    if (-not $u -or $u.Trim() -notmatch '^(?i)https?://') { return '' }   # a missing or non-URL link cannot prove two copies differ
    $x = $u.Trim() -replace '[?#].*$', ''
    $x = $x.TrimEnd('/')
    $m = [regex]::Match($x, '(\d{6,})$')
    if ($m.Success) { return 'id:' + $m.Groups[1].Value }
    $m = [regex]::Match($x, '/(\d{6,})(/|$)')
    if ($m.Success) { return 'id:' + $m.Groups[1].Value }
    return $x.ToLower()
}
function Get-Date2([string]$s) {
    if (-not $s) { return $null }
    $d = [datetime]::MinValue
    if ([datetime]::TryParseExact($s.Trim(), 'yyyy-MM-dd', $inv, [System.Globalization.DateTimeStyles]::None, [ref]$d)) { return $d }
    if ([datetime]::TryParse($s.Trim(), $inv, [System.Globalization.DateTimeStyles]::None, [ref]$d)) { return $d }
    return $null
}
function Get-Prop($o, [string]$n) { $p = $o.PSObject.Properties[$n]; if ($p) { return $p.Value } else { return $null } }

# ---------- load ----------
$rawText = [System.IO.File]::ReadAllText($leadsPath, (New-Object System.Text.UTF8Encoding($false)))
$data = $rawText | ConvertFrom-Json
$recs = New-Object System.Collections.ArrayList
foreach ($l in @($data.leads)) {
    $dt = Get-Date2 ([string](Get-Prop $l 'posted')); if (-not $dt) { $dt = Get-Date2 ([string](Get-Prop $l 'found')) }
    $st = [string](Get-Prop $l 'status'); $co = [string](Get-Prop $l 'closed_on')
    [void]$recs.Add([pscustomobject]@{
            id = [string]$l.id; kind = 'lead'; company = [string]$l.company; title = [string]$l.title
            ckey = (Get-CompanyKey ([string]$l.company)); words = (Get-TitleWords ([string]$l.title))
            lkey = (Get-LinkKey ([string]$l.link)); date = $dt
            closed = [bool]$co; closed_on = $co; open = (-not $co -and $st -ne 'Closed')
        })
}
if (Test-Path -LiteralPath $appsPath) {
    $seenUrl = @{}
    foreach ($r in (Import-Csv -LiteralPath $appsPath)) {
        $lk = Get-LinkKey ([string]$r.url)
        if (-not $lk -or $seenUrl.ContainsKey($lk)) { continue }
        $seenUrl[$lk] = $true
        [void]$recs.Add([pscustomobject]@{
                id = ('app' + [string]$r.seq); kind = 'app'; company = [string]$r.company; title = [string]$r.title
                ckey = (Get-CompanyKey ([string]$r.company)); words = (Get-TitleWords ([string]$r.title))
                lkey = $lk; date = (Get-Date2 ([string]$r.date))
                closed = $false; closed_on = ''; open = $true
            })
    }
}

# ---------- group: company, then role cluster (union-find on title similarity) ----------
$flagged = New-Object System.Collections.ArrayList   # group rows
$byCo = $recs | Where-Object { $_.ckey } | Group-Object ckey
foreach ($cg in $byCo) {
    $items = @($cg.Group | Where-Object { $_.lkey })
    if ($items.Count -lt 2) { continue }
    $parent = 0..($items.Count - 1)
    function Find-Root([int]$i) { while ($parent[$i] -ne $i) { $parent[$i] = $parent[$parent[$i]]; $i = $parent[$i] }; return $i }
    for ($i = 0; $i -lt $items.Count; $i++) {
        for ($j = $i + 1; $j -lt $items.Count; $j++) {
            if (Test-SameRole $items[$i].words $items[$j].words) { $ri = Find-Root $i; $rj = Find-Root $j; if ($ri -ne $rj) { $parent[$rj] = $ri } }
        }
    }
    $clusters = @{}
    for ($i = 0; $i -lt $items.Count; $i++) { $r = Find-Root $i; if (-not $clusters.ContainsKey($r)) { $clusters[$r] = New-Object System.Collections.ArrayList }; [void]$clusters[$r].Add($items[$i]) }
    foreach ($cl in $clusters.Values) {
        # one representative per distinct link
        $reps = New-Object System.Collections.ArrayList
        foreach ($k in ($cl | Group-Object lkey)) {
            $g = @($k.Group)
            $lead = @($g | Where-Object { $_.kind -eq 'lead' })
            $rep = if ($lead.Count -gt 0) { $lead[0] } else { $g[0] }
            $anyClosed = @($g | Where-Object { $_.closed }).Count -gt 0
            $dates = @($g | Where-Object { $_.date } | ForEach-Object { $_.date } | Sort-Object)
            [void]$reps.Add([pscustomobject]@{
                    ids = @($g | ForEach-Object { $_.id }); leadIds = @($lead | ForEach-Object { $_.id })
                    company = $rep.company; title = $rep.title
                    date = $(if ($dates.Count) { $dates[0] } else { $null })
                    closed = $anyClosed; closed_on = $(if ($anyClosed) { ($g | Where-Object { $_.closed } | Select-Object -First 1).closed_on } else { '' })
                    open = (@($g | Where-Object { $_.open }).Count -gt 0 -and -not $anyClosed)
                })
        }
        if ($reps.Count -lt 2) { continue }
        $hit = @{}; $ruleA = $false; $ruleB = $false; $bNote = ''
        for ($i = 0; $i -lt $reps.Count; $i++) {
            for ($j = $i + 1; $j -lt $reps.Count; $j++) {
                $x = $reps[$i]; $y = $reps[$j]
                if (-not ($x.date -and $y.date)) { continue }
                $early = if ($x.date -le $y.date) { $x } else { $y }; $late = if ($x.date -le $y.date) { $y } else { $x }
                $a = ([math]::Abs(($x.date - $y.date).TotalDays) -le $Days)
                $b = ($early.closed -and $late.open -and $late.date -ge $early.date)
                if ($a -or $b) {
                    $hit[$i] = $true; $hit[$j] = $true
                    if ($a) { $ruleA = $true }
                    if ($b) { $ruleB = $true; if (-not $bNote) { $bNote = [string]$early.closed_on } }
                }
            }
        }
        if ($hit.Count -eq 0) { continue }
        $mem = @($hit.Keys | Sort-Object | ForEach-Object { $reps[$_] } | Sort-Object { $_.date })
        $first = $mem[0].date; $last = $mem[$mem.Count - 1].date
        $span = [int][math]::Round(($last - $first).TotalDays)
        $reasons = New-Object System.Collections.ArrayList
        if ($ruleA) { [void]$reasons.Add(("Same role listed {0} times in {1} days" -f $mem.Count, $span)) }
        if ($ruleB) { [void]$reasons.Add(("an earlier copy closed{0} and a newer copy is open" -f $(if ($bNote) { " on $bNote" } else { '' }))) }
        $reason = ($reasons -join '; ')
        $note = $reason.Substring(0, 1).ToUpper() + $reason.Substring(1)
        if ($ruleB -and -not $ruleA) { $note = 'Earlier copy of this role closed' + $(if ($bNote) { " on $bNote" } else { '' }) + ' and a newer copy is open' }
        [void]$flagged.Add([pscustomobject]@{
                company = $mem[0].company; title = $mem[0].title
                ids = @($mem | ForEach-Object { $_.ids } | ForEach-Object { $_ })
                leadIds = @($mem | ForEach-Object { $_.leadIds } | ForEach-Object { $_ })
                dates = (($mem | ForEach-Object { $_.date.ToString('yyyy-MM-dd') }) -join ', ')
                reason = $reason; note = ($note.TrimEnd('.') + '.')
            })
    }
}

# ---------- report ----------
$leadCount = @($data.leads).Count
Write-Host "Checked $leadCount lead(s) and $(@($recs | Where-Object { $_.kind -eq 'app' }).Count) application row(s); window $Days day(s)."
if ($flagged.Count -eq 0) { Write-Host 'No reposts flagged.' }
else {
    Write-Host "Flagged $($flagged.Count) group(s):"
    foreach ($f in ($flagged | Sort-Object company, title)) {
        Write-Host ("  {0} | {1}" -f $f.company, $f.title)
        Write-Host ("      ids: {0}   dates: {1}" -f ($f.ids -join ', '), $f.dates)
        Write-Host ("      why: {0}" -f $f.reason)
    }
}

# ---------- write ----------
if (-not $Write) { Write-Host 'Dry run: nothing written. Add -Write to set repost and repost_note on the flagged leads.'; return }

$noteById = @{}
foreach ($f in $flagged) { foreach ($id in $f.leadIds) { if ($id) { $noteById[$id] = $f.note } } }
$changed = 0
foreach ($l in @($data.leads)) {
    $id = [string]$l.id
    $hasR = $null -ne $l.PSObject.Properties['repost']; $hasN = $null -ne $l.PSObject.Properties['repost_note']
    if ($noteById.ContainsKey($id)) {
        if ($hasR) { if ($l.repost -ne $true) { $l.repost = $true; $changed++ } } else { $l | Add-Member -NotePropertyName 'repost' -NotePropertyValue $true; $changed++ }
        if ($hasN) { if ($l.repost_note -ne $noteById[$id]) { $l.repost_note = $noteById[$id]; $changed++ } } else { $l | Add-Member -NotePropertyName 'repost_note' -NotePropertyValue $noteById[$id]; $changed++ }
    }
    else {
        if ($hasR) { [void]$l.PSObject.Properties.Remove('repost'); $changed++ }
        if ($hasN) { [void]$l.PSObject.Properties.Remove('repost_note'); $changed++ }
    }
}
$endsNl = $rawText.EndsWith("`n")
$outText = ConvertTo-JsonText $data 0
if ($endsNl) { $outText += "`r`n" }
# safety: the writer must reproduce the untouched file exactly before it is trusted with a changed one
$check = ConvertTo-JsonText ($rawText | ConvertFrom-Json) 0
if ($endsNl) { $check += "`r`n" }
if ($check -ne $rawText) { Write-Host 'Refusing to write: the JSON writer does not reproduce the existing file layout exactly.'; exit 2 }
if ($changed -eq 0) { Write-Host 'No change to leads.json.'; return }
$bak = Join-Path (Split-Path -Parent $leadsPath) ('backup-leads-' + (Get-Date).ToString('yyyy-MM-dd') + '.json')
if (-not (Test-Path -LiteralPath $bak)) { Copy-Item -LiteralPath $leadsPath -Destination $bak; Write-Host "Backup: $bak" }
[System.IO.File]::WriteAllText($leadsPath, $outText, (New-Object System.Text.UTF8Encoding($false)))
Write-Host "Wrote $leadsPath ($changed field change(s); $($noteById.Count) lead(s) flagged)."
