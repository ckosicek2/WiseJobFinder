# Mini resume screener: an approximation of the automated first pass many applicant systems run before a person reads a resume.
#
#   powershell -NoProfile -File tools/screen-sim.ps1 -Job jobs/<job>.md -Resume "tailored/best/<file>.docx"
#   & tools/screen-sim.ps1 -Job @('jobs/a.md','jobs/b.md') -Resume @('x.docx','y.docx') -Out reports/screensim/compare.md   # several: call in-process; -File cannot pass an array
#   powershell -NoProfile -File tools/screen-sim.ps1 -Applied -Out reports/screensim/applied.md     # every applied job, with its outcome
#   powershell -NoProfile -File tools/screen-sim.ps1 -Applied -Resume "a.docx","b.docx"            # applied jobs, but screened with these resumes
#
# What it checks (each the way a literal parser or a skills ranker would, not the way a person reads):
#   1. Years: every "N+ years of <topic>" in the posting's requirements, against (a) roles whose TITLE shows the topic and
#      (b) roles whose title or text shows it (skill-duration, the way ranking tools date a skill by the role it appears in).
#   2. Title: how many of the posting title's core words appear in a recent role title.
#   3. Required and preferred terms: lexicon terms (config/screen-lexicon.json, else templates/config/screen-lexicon.json) and acronyms in the posting, found or missing.
#   4. Recency: how many of the found required terms appear in the current role.
#   5. Level: the posting's level word against the latest title (flag only).
# The grade is a heuristic. Real screens are proprietary and also use application questions the resume never sees.
# It never edits a resume, never prints contact details, and never changes a match score. Keep this file ASCII-only.
param(
    [string[]]$Job,
    [string[]]$Resume,
    [switch]$Applied,
    [string]$Out,
    [string]$Lexicon = 'config/screen-lexicon.json',
    [switch]$Json,
    [string]$Root
)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
if (-not $Root) { $Root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath }
function Get-RootPath([string]$p) { if ([System.IO.Path]::IsPathRooted($p)) { return $p }; return (Join-Path $Root $p) }
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$lexPath = Get-RootPath $Lexicon
if (-not (Test-Path -LiteralPath $lexPath)) { $lexPath = Get-RootPath 'templates/config/screen-lexicon.json' }
$lex = Get-Content -LiteralPath $lexPath -Raw -Encoding UTF8 | ConvertFrom-Json
$acroStop = @{}
foreach ($a in $lex.acronym_stop) { $acroStop["$a"] = $true }

$monRx = '(?:jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\.?'
$rangeRx = New-Object System.Text.RegularExpressions.Regex ("(?:(" + $monRx + ")\s+)?((?:19|20)\d{2})\s*(?:\p{Pd}|to)\s*(?:(?:(" + $monRx + ")\s+)?((?:19|20)\d{2})|(present|current|now))"), 'IgnoreCase'
$now = Get-Date
$stop = @{}
foreach ($w in ('a an and the of in on at to for with as or by from into across within including include includes plus least minimum min more than over years year yrs experience experiences professional progressive increasing responsibility responsibilities related relevant similar field fields role roles work working worked lead leading led manage managing managed management manager managers team teams large scale scaled complex strong proven demonstrated deep solid hands-on environment environments organization organizations organizational company companies level levels senior principal staff head director directors chief vp vice president avp assistant associate global i ii iii iv sr jr this that their our your you we who will be is are have has must should ideally preferred required equivalent combination both other etc e g ie').Split(' ')) { $stop[$w] = $true }
$titleDrop = @{}
foreach ($w in ('senior sr principal staff lead head chief director managing vp vice president avp assistant associate executive global i ii iii iv of and the for to in at')) { foreach ($x in $w.Split(' ')) { $titleDrop[$x] = $true } }

function Get-Month([string]$m) {
    if (-not $m) { return 0 }
    $k = $m.Substring(0, 3).ToLower()
    $map = @{ jan = 1; feb = 2; mar = 3; apr = 4; may = 5; jun = 6; jul = 7; aug = 8; sep = 9; oct = 10; nov = 11; dec = 12 }
    if ($map.ContainsKey($k)) { return $map[$k] }
    return 0
}
function Get-Tokens([string]$s) {
    $t = @()
    foreach ($w in ([regex]::Split($s.ToLower(), '[^a-z0-9\+#]+'))) {
        if (-not $w) { continue }
        $w2 = $w
        if ($w2 -match '^manag') { $w2 = 'manag' }
        elseif ($w2.Length -gt 4 -and $w2.EndsWith('s') -and -not $w2.EndsWith('ss')) { $w2 = $w2.Substring(0, $w2.Length - 1) }
        $t += $w2
    }
    return $t
}
function Get-DocLines([string]$path) {
    $full = Get-RootPath $path
    if ($full.ToLower().EndsWith('.docx')) {
        $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ('screensim-' + [guid]::NewGuid().ToString() + '.docx')
        Copy-Item -LiteralPath $full -Destination $tmp -Force
        try {
            $zip = [System.IO.Compression.ZipFile]::OpenRead($tmp)
            $entry = $zip.GetEntry('word/document.xml')
            $rd = New-Object System.IO.StreamReader($entry.Open(), [System.Text.Encoding]::UTF8)
            $xml = $rd.ReadToEnd(); $rd.Close(); $zip.Dispose()
        } finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
        $lines = @()
        foreach ($m in [regex]::Matches($xml, '<w:p(?:\s[^>]*?)?(?<!/)>.*?</w:p>', 'Singleline')) {
            $t = $m.Value -replace '<w:delText[^>]*>.*?</w:delText>', '' -replace '<w:tab[^>]*/>', ' ' -replace '<w:br[^>]*/>', ' ' -replace '<[^>]+>', ''
            $t = ([System.Net.WebUtility]::HtmlDecode($t) -replace '\s+', ' ').Trim()
            if ($t) { $lines += $t }
        }
        return $lines
    }
    $out = @()
    foreach ($l in (Get-Content -LiteralPath $full -Encoding UTF8)) {
        $t = ($l -replace '^\s*(#+|-|\*)\s*', '').Trim()
        if ($t -and -not $t.StartsWith('<!--')) { $out += $t }
    }
    return $out
}
function Get-Roles($lines) {
    $roles = @()
    $cur = $null
    $inEdu = $false
    $summary = ''
    foreach ($l in $lines) {
        if ($l -match '@' -or $l -match '\(\d{3}\)\s*\d{3}') { continue }
        if ($l -match '^(EDUCATION|CERTIFICATIONS|SKILLS)') { $inEdu = $true; $cur = $null; continue }
        if ($inEdu) { continue }
        $m = $rangeRx.Match($l)
        if ($m.Success -and $m.Index -lt 160) {
            $y1 = [int]$m.Groups[2].Value; $mo1 = Get-Month $m.Groups[1].Value; if ($mo1 -eq 0) { $mo1 = 1 }
            if ($m.Groups[5].Success) { $y2 = $now.Year; $mo2 = $now.Month }
            else { $y2 = [int]$m.Groups[4].Value; $mo2 = Get-Month $m.Groups[3].Value; if ($mo2 -eq 0) { $mo2 = 12 } }
            $s = $l.Remove($m.Index, $m.Length) -replace '\(\s*(prior role)?\s*\)', ' ' -replace '\s+', ' '
            $tt = $s
            $ci = $s.IndexOf(':')
            if ($ci -gt 0) {
                $after = $s.Substring($ci + 1).Trim()
                $cut = $after.IndexOf(' ' + [char]0x2013 + ' '); if ($cut -lt 0) { $cut = $after.IndexOf(' - ') }; if ($cut -lt 0) { $cut = [Math]::Min(60, $after.Length) }
                $after = $after.Substring(0, [Math]::Min($cut, 60))
                if ($after -match '^[a-z]') { $after = '' }
                $tt = $s.Substring(0, $ci) + ' ' + $after
            }
            if ($tt.Length -gt 140) { $tt = $tt.Substring(0, 140) }
            $cur = [pscustomobject]@{ Title = $tt.Trim(' ', '-', ':'); Start = ($y1 * 12 + $mo1 - 1); End = ($y2 * 12 + $mo2); Text = $l }
            $roles += $cur
            continue
        }
        if ($cur) { $cur.Text += ' ' + $l } elseif ($roles.Count -eq 0) { $summary += ' ' + $l }
    }
    return [pscustomobject]@{ Roles = $roles; Summary = $summary }
}
function Get-UnionYears($ivs) {
    $sorted = @($ivs | Sort-Object Start)
    $tot = 0; $cs = $null; $ce = $null
    foreach ($iv in $sorted) {
        if ($null -eq $cs) { $cs = $iv.Start; $ce = $iv.End; continue }
        if ($iv.Start -le $ce) { if ($iv.End -gt $ce) { $ce = $iv.End } } else { $tot += ($ce - $cs); $cs = $iv.Start; $ce = $iv.End }
    }
    if ($null -ne $cs) { $tot += ($ce - $cs) }
    return [Math]::Round($tot / 12.0, 1)
}
function Test-Term([string]$text, $termObj) {
    foreach ($v in (@($termObj.term) + @($termObj.alts))) {
        if (-not $v) { continue }
        $cs = ($v -cmatch '^.[^a-z]*[A-Z]') -or ($v.Length -le 5 -and $v -cmatch '^[A-Z0-9&/\.\+]+s?$')
        if ($v -cmatch '^[A-Z][a-z]+$') { $cs = $false }
        $pat = '(?<![A-Za-z0-9])' + [regex]::Escape($v) + '(?![A-Za-z0-9])'
        if ($cs) { if ([regex]::IsMatch($text, $pat)) { return $true } }
        else { if ([regex]::IsMatch($text, $pat, 'IgnoreCase')) { return $true } }
    }
    return $false
}
function Get-Posting([string]$path) {
    $raw = Get-Content -LiteralPath (Get-RootPath $path) -Raw -Encoding UTF8
    $title = ''; $company = ''
    $mt = [regex]::Match($raw, '(?m)^\s*(?:\*\*)?Title(?:\*\*)?:\s*(.+)$'); if ($mt.Success) { $title = $mt.Groups[1].Value.Trim() }
    $mc = [regex]::Match($raw, '(?m)^\s*(?:\*\*)?Company(?:\*\*)?:\s*(.+)$'); if ($mc.Success) { $company = $mc.Groups[1].Value.Trim() }
    if (-not $title) { $mh = [regex]::Match($raw, '(?m)^#\s+(.+)$'); if ($mh.Success) { $title = $mh.Groups[1].Value.Trim() } }
    $title = ($title -replace '\(page text:.*$', '').Trim()
    # "Role - Company" or "Role at Company" headings: keep the role, take the company if none was given.
    $dashSplit = [regex]::Match($title, '^(.+?)\s+(?:\p{Pd}|at)\s+([A-Z][^,]{1,60})$')
    if ($dashSplit.Success) { if (-not $company) { $company = $dashSplit.Groups[2].Value.Trim() }; $title = $dashSplit.Groups[1].Value.Trim() }
    if ($company) { $company = ($company -replace '\s*\(.*$', '').Trim() }
    $body = ($raw -split "`n" | Where-Object { $_ -notmatch '^\s*(\*\*)?(Source|Company|Title|Location|Pay|Pay shown|Captured|Integrity|Salary|Posted|Work type|Note)(\*\*)?:' }) -join "`n"
    $low = $body.ToLower()
    $reqMarks = @('minimum qualifications', 'basic qualifications', 'required qualifications', 'requirements', 'what you will need', "what you'll need", 'what you need', 'what you bring', "what you'll bring", 'who you are', 'you have', 'qualifications', 'about you', 'what we are looking for', "what we're looking for", 'your experience')
    $prefMarks = @('preferred qualifications', 'desired characteristics', 'nice to have', 'nice-to-have', 'bonus points', 'preferred', 'pluses', 'it would be great if', 'even better')
    $endMarks = @('benefits', 'compensation', 'pay range', 'base pay', 'salary range', 'equal opportunity', 'equal employment', 'about the company', 'about us', 'our commitment', 'perks', 'the base salary', 'pay transparency')
    $ri = -1
    foreach ($k in $reqMarks) { $i = $low.IndexOf($k); if ($i -ge 0 -and ($ri -lt 0 -or $i -lt $ri)) { $ri = $i } }
    $pi = -1
    foreach ($k in $prefMarks) { $i = $low.IndexOf($k, [Math]::Max(0, $ri)); if ($i -ge 0 -and ($pi -lt 0 -or $i -lt $pi)) { $pi = $i } }
    $ei = $body.Length
    foreach ($k in $endMarks) { $i = $low.IndexOf($k, [Math]::Max(0, $ri)); if ($i -gt $ri -and $i -lt $ei) { $ei = $i } }
    if ($ri -lt 0) { $req = $body; $pref = '' }
    else {
        $rEnd = $ei; if ($pi -gt $ri -and $pi -lt $ei) { $rEnd = $pi }
        $req = $body.Substring($ri, $rEnd - $ri)
        if ($pi -gt $ri -and $pi -lt $ei) { $pref = $body.Substring($pi, $ei - $pi) } else { $pref = '' }
    }
    return [pscustomobject]@{ Title = $title; Company = $company; Body = $body; Req = $req; Pref = $pref; Sectioned = ($ri -ge 0) }
}
function Get-Level([string]$t) {
    $l = $t.ToLower()
    if ($l -match '\b(chief|vice president|vp|svp|evp|head of)\b') { return 'executive' }
    if ($l -match '\bassistant vice president\b|\bavp\b') { return 'executive' }
    if ($l -match '\bdirector\b') { return 'director' }
    if ($l -match '\b(principal|staff|distinguished|architect)\b') { return 'senior IC' }
    if ($l -match '\bmanager\b') { return 'manager' }
    if ($l -match '\b(senior|sr|lead)\b') { return 'senior' }
    return 'unstated'
}

function Invoke-Screen([string]$jobPath, [string]$resumePath) {
    $post = Get-Posting $jobPath
    $lines = Get-DocLines $resumePath
    $parsed = Get-Roles $lines
    $roles = @($parsed.Roles)
    $resumeText = ($lines | Where-Object { $_ -notmatch '@' }) -join "`n"
    $curRole = $null; if ($roles.Count -gt 0) { $curRole = ($roles | Sort-Object End, Start -Descending)[0] }
    $totalYears = Get-UnionYears $roles

    # 1. Years requirements
    $yrs = @()
    $seg = $post.Req; if (-not $seg.Trim()) { $seg = $post.Body }
    foreach ($m in [regex]::Matches($seg, '(\d{1,2})\s*\+?\s*(?:or more\s+|plus\s+)?(?:years|yrs)\b(?:\x27|\p{Pf})?\s*(?:of\s+)?(?:experience\s+)?(?:(?:in|with|as|leading|managing|across|working in|delivering)\s+)?([^.;\n\(]{3,110})', 'IgnoreCase')) {
        $n = [int]$m.Groups[1].Value
        if ($n -lt 1 -or $n -gt 30) { continue }
        $topic = $m.Groups[2].Value.Trim()
        foreach ($cutw in @(',', ' including ', ' with ', ' where ', ' that ', ' who ')) { $cx = $topic.ToLower().IndexOf($cutw); if ($cx -gt 2) { $topic = $topic.Substring(0, $cx) } }
        # "program or portfolio management" is two alternatives; a role matches when it shows every distinctive word of one of them.
        $alts = @()
        foreach ($altText in ([regex]::Split($topic, '\s+or\s+|/', 'IgnoreCase'))) {
            $at = @(Get-Tokens $altText | Where-Object { -not $stop.ContainsKey($_) -and $_ -ne 'manag' -and $_.Length -gt 1 } | Select-Object -Unique)
            if ($at.Count -gt 3) { $at = $at[0..2] }
            if ($at.Count) { $alts += , $at }
        }
        if ($alts.Count -gt 1) {
            # "program or portfolio management": a one-word alternative borrows the shared tail of the last one.
            $tail = @($alts[$alts.Count - 1] | Select-Object -Skip 1)
            for ($ai = 0; $ai -lt $alts.Count - 1; $ai++) { if (@($alts[$ai]).Count -eq 1 -and $tail.Count) { $alts[$ai] = @(@($alts[$ai]) + $tail) } }
        }
        $tok = @($alts | ForEach-Object { $_ } | Select-Object -Unique)
        $byTitle = @(); $bySkill = @()
        foreach ($r in $roles) {
            $tt = @(Get-Tokens $r.Title); $bt = @(Get-Tokens $r.Text)
            if ($alts.Count -eq 0) { $byTitle += $r; $bySkill += $r; continue }
            $okT = $false; $okB = $false
            foreach ($al in $alts) {
                if (@($al | Where-Object { $tt -notcontains $_ }).Count -eq 0) { $okT = $true }
                if (@($al | Where-Object { $bt -notcontains $_ }).Count -eq 0) { $okB = $true }
            }
            if ($okT) { $byTitle += $r }
            if ($okB -or $okT) { $bySkill += $r }
        }
        $yt = Get-UnionYears $byTitle; $ys = Get-UnionYears $bySkill
        $yrs += [pscustomobject]@{ Need = $n; Topic = $topic; Words = ($tok -join ' '); TitleYears = $yt; SkillYears = $ys; Total = $totalYears }
    }

    # 2. Title
    $tRaw = $post.Title
    $core = $tRaw
    $ci = $tRaw.IndexOfAny([char[]]@(',', '(', '|'))
    if ($ci -gt 0) { $core = $tRaw.Substring(0, $ci) }
    $coreTok = @(Get-Tokens $core | Where-Object { -not $titleDrop.ContainsKey($_) })
    if ($coreTok.Count -eq 0) { $coreTok = @(Get-Tokens $tRaw | Where-Object { -not $titleDrop.ContainsKey($_) -and -not $stop.ContainsKey($_) }) }
    $bestTitle = 0; $bestRole = ''
    foreach ($r in $roles) {
        if (($now.Year * 12 + $now.Month) - $r.End -gt 120) { continue }
        $tt = @(Get-Tokens $r.Title)
        $hit = @($coreTok | Where-Object { $tt -contains $_ }).Count
        $sc = 0; if ($coreTok.Count -gt 0) { $sc = [Math]::Round(100.0 * $hit / $coreTok.Count) }
        if ($curRole -and $r -ne $curRole) { $sc = [Math]::Round($sc * 0.8) }
        if ($sc -gt $bestTitle) { $bestTitle = $sc; $bestRole = $r.Title }
    }

    # 3. Terms
    $terms = @()
    foreach ($t in $lex.terms) {
        $inReq = Test-Term $post.Req $t; $inPref = Test-Term $post.Pref $t; $inBody = Test-Term $post.Body $t
        if (-not ($inReq -or $inPref -or $inBody)) { continue }
        $where = 'duties'; if ($inReq) { $where = 'required' } elseif ($inPref) { $where = 'preferred' }
        if (-not $post.Sectioned) { $where = 'required' }
        $found = Test-Term $resumeText $t
        $recent = $false; if ($curRole) { $recent = Test-Term ($curRole.Text + ' ' + $parsed.Summary) $t }
        $terms += [pscustomobject]@{ Term = $t.term; Where = $where; Found = $found; Recent = $recent }
    }
    $known = @{}; foreach ($t in $lex.terms) { foreach ($v in (@($t.term) + @($t.alts))) { if ($v) { $known["$v"] = $true } } }
    $acSeen = @{}
    foreach ($m in [regex]::Matches(($post.Req + ' ' + $post.Pref), '(?<![A-Za-z0-9])([A-Z][A-Z0-9&/\+]{1,4})(?![A-Za-z0-9])')) {
        $a = $m.Groups[1].Value
        if ($acroStop.ContainsKey($a) -or $known.ContainsKey($a) -or $acSeen.ContainsKey($a)) { continue }
        $acSeen[$a] = $true
        $ao = [pscustomobject]@{ term = $a; alts = @() }
        $terms += [pscustomobject]@{ Term = $a; Where = 'required'; Found = (Test-Term $resumeText $ao); Recent = $false }
    }
    $req = @($terms | Where-Object { $_.Where -eq 'required' }); $pref = @($terms | Where-Object { $_.Where -eq 'preferred' }); $duty = @($terms | Where-Object { $_.Where -eq 'duties' })
    $covReq = 100; if ($req.Count) { $covReq = [Math]::Round(100.0 * @($req | Where-Object Found).Count / $req.Count) }
    $covPref = $null; if ($pref.Count) { $covPref = [Math]::Round(100.0 * @($pref | Where-Object Found).Count / $pref.Count) }
    $covDuty = $null; if ($duty.Count) { $covDuty = [Math]::Round(100.0 * @($duty | Where-Object Found).Count / $duty.Count) }
    $foundReq = @($req | Where-Object Found)
    $recency = 100; if ($foundReq.Count) { $recency = [Math]::Round(100.0 * @($foundReq | Where-Object Recent).Count / $foundReq.Count) }

    # 4. Years score and knockouts
    $yScore = 100; $knock = @(); $warn = @()
    if ($yrs.Count) {
        $sum = 0
        foreach ($y in $yrs) {
            $ratio = [Math]::Min(1.0, $y.SkillYears / $y.Need); $sum += $ratio
            if ($y.SkillYears -lt 0.75 * $y.Need) { $knock += ("{0}+ years of '{1}': the parser dates about {2} years to roles that mention it" -f $y.Need, $y.Topic, $y.SkillYears) }
            elseif ($y.TitleYears -lt $y.Need) { $warn += ("{0}+ years of '{1}': only {2} years sit under a matching job title (a title-literal parser sees that; a skills ranker sees {3})" -f $y.Need, $y.Topic, $y.TitleYears, $y.SkillYears) }
        }
        $yScore = [Math]::Round(100.0 * $sum / $yrs.Count)
    }

    # 5. Level
    $pl = Get-Level $tRaw; $cl = 'unstated'; if ($curRole) { $cl = Get-Level $curRole.Title }
    $levelNote = ''
    if ($pl -eq 'senior IC' -and @('executive', 'director') -contains $cl) { $levelNote = 'Posting is a senior individual-contributor title; your latest title reads as ' + $cl + ' (manager-to-IC).' }
    elseif ($pl -eq 'executive' -and @('manager', 'senior', 'senior IC') -contains $cl) { $levelNote = 'Posting is executive level; your latest title reads as ' + $cl + ' (step-up).' }

    $wReq = 0.35; $wPref = 0.10; $wDuty = 0.05
    if ($null -eq $covPref) { $wReq += 0.10; $covPrefV = 0 } else { $covPrefV = $covPref }
    if ($null -eq $covDuty) { $wReq += 0.05; $covDutyV = 0 } else { $covDutyV = $covDuty }
    $score = [Math]::Round($wReq * $covReq + $wPref * $covPrefV + $wDuty * $covDutyV + 0.20 * $bestTitle + 0.20 * $yScore + 0.10 * $recency)
    $grade = 'D'; if ($score -ge 80) { $grade = 'A' } elseif ($score -ge 65) { $grade = 'B' } elseif ($score -ge 50) { $grade = 'C' }
    $verdict = 'likely passes the automated screen'
    if ($knock.Count -or $grade -eq 'D') { $verdict = 'likely auto-rejected' } elseif ($grade -eq 'C' -or $bestTitle -lt 40) { $verdict = 'at risk' }
    return [pscustomobject]@{
        Job = $jobPath; Company = $post.Company; Title = $tRaw; Resume = [System.IO.Path]::GetFileName($resumePath)
        Score = $score; Grade = $grade; Verdict = $verdict; TitleScore = $bestTitle; TitleRole = $bestRole; CoreTitle = ($coreTok -join ' ')
        CovReq = $covReq; CovPref = $covPref; CovDuty = $covDuty; Recency = $recency; YearsScore = $yScore; TotalYears = $totalYears
        Years = $yrs; Knockouts = $knock; Warnings = $warn; Level = $levelNote; Sectioned = $post.Sectioned
        MissingReq = @($req | Where-Object { -not $_.Found } | ForEach-Object { $_.Term }); MissingPref = @($pref | Where-Object { -not $_.Found } | ForEach-Object { $_.Term })
        MissingDuty = @($duty | Where-Object { -not $_.Found } | ForEach-Object { $_.Term }); FoundReq = @($foundReq | ForEach-Object { $_.Term })
        Roles = @($roles | ForEach-Object { '{0} ({1:N1} yrs)' -f $_.Title, (($_.End - $_.Start) / 12.0) })
    }
}

# ---------- which pairs to screen ----------
$pairs = @()
if ($Applied) {
    $oc = @((Get-Content -LiteralPath (Get-RootPath 'dashboard/outcomes.json') -Raw -Encoding UTF8 | ConvertFrom-Json).outcomes)
    $apps = @(Import-Csv -LiteralPath (Get-RootPath 'tracker/applications.csv'))
    # The resume of record is the .docx named in config/kit.config.json (resume_file).
    $recordResume = ''
    $kc = Get-RootPath 'config/kit.config.json'
    if (Test-Path -LiteralPath $kc) { $recordResume = "$((Get-Content -LiteralPath $kc -Raw -Encoding UTF8 | ConvertFrom-Json).resume_file)" }
    if (-not $recordResume -and -not $Resume) { throw 'No resume_file in config/kit.config.json: run /setup-job-search, or pass -Resume.' }
    $idx = @(); $ip = Get-RootPath 'tailored/best/index.json'
    if (Test-Path -LiteralPath $ip) { $idx = @((Get-Content -LiteralPath $ip -Raw -Encoding UTF8 | ConvertFrom-Json).files) }
    foreach ($o in $oc) {
        $row = @($apps | Where-Object { $_.company -eq $o.company -and $_.title -eq $o.title -and $_.job_file } | Select-Object -Last 1)
        if (-not $row.Count) { $row = @($apps | Where-Object { $_.company -eq $o.company -and $_.job_file } | Select-Object -Last 1) }
        if (-not $row.Count -or -not (Test-Path -LiteralPath (Get-RootPath $row[0].job_file))) { Write-Host "skip (no saved posting): $($o.company) - $($o.title)"; continue }
        $resList = @($Resume)
        $basis = 'given'
        if (-not $Resume) {
            $tw = @(Get-Tokens $o.title | Where-Object { -not $stop.ContainsKey($_) })
            $cand = @($idx | Where-Object { "$($_.company)" -eq "$($o.company)" -and -not ("$($_.note)" -match 'Superseded') })
            $pick = $null
            foreach ($c in $cand) { $ct = @(Get-Tokens "$($c.title)"); $hit = @($tw | Where-Object { $ct -contains $_ }).Count; if ($hit -ge [Math]::Max(1, [Math]::Floor($tw.Count / 2))) { $pick = $c } }
            if ($pick) { $resList = @('tailored/best/' + $pick.file); $basis = 'saved tailored resume (assumed)' } else { $resList = @($recordResume); $basis = 'resume of record (assumed)' }
        }
        foreach ($rz in $resList) { $pairs += [pscustomobject]@{ Job = $row[0].job_file; Resume = $rz; Outcome = "$($o.stage)"; Applied = "$($o.applied_on)"; Replied = "$($o.response_on)"; Basis = $basis } }
    }
} else {
    if (-not $Job -or -not $Resume) { throw 'Give -Job and -Resume, or -Applied.' }
    foreach ($j in $Job) { foreach ($rz in $Resume) { $pairs += [pscustomobject]@{ Job = $j; Resume = $rz; Outcome = ''; Applied = ''; Replied = ''; Basis = 'given' } } }
}

$results = @()
foreach ($p in $pairs) {
    $r = Invoke-Screen $p.Job $p.Resume
    $r | Add-Member -NotePropertyName Outcome -NotePropertyValue $p.Outcome
    $r | Add-Member -NotePropertyName Basis -NotePropertyValue $p.Basis
    $r | Add-Member -NotePropertyName AppliedOn -NotePropertyValue $p.Applied
    $r | Add-Member -NotePropertyName RepliedOn -NotePropertyValue $p.Replied
    $results += $r
}
if ($Json) { $results | ConvertTo-Json -Depth 6; return }

# ---------- report ----------
$sb = New-Object System.Text.StringBuilder
[void]$sb.AppendLine('# Mini screener results (' + $now.ToString('yyyy-MM-dd') + ')')
[void]$sb.AppendLine('')
[void]$sb.AppendLine('An approximation of an automated first-pass screen: literal title and keyword matching, years dated to the roles that show a skill, and recency. Real screens are proprietary and also use application questions the resume never sees. This grade is separate from the 0-100 match score and never changes it.')
[void]$sb.AppendLine('')
[void]$sb.AppendLine('| Company | Role | Resume | Outcome | Screen | Grade | Title | Req terms | Years | Recency | Verdict |')
[void]$sb.AppendLine('|---|---|---|---|---|---|---|---|---|---|---|')
foreach ($r in $results) {
    [void]$sb.AppendLine(('| {0} | {1} | {2} | {3} | {4} | {5} | {6} | {7}% | {8} | {9}% | {10} |' -f $r.Company, $r.Title, $r.Resume, $r.Outcome, $r.Score, $r.Grade, $r.TitleScore, $r.CovReq, $r.YearsScore, $r.Recency, $r.Verdict))
}
foreach ($r in $results) {
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine(('## {0} - {1} ({2})' -f $r.Company, $r.Title, $r.Resume))
    if ($r.Outcome) { [void]$sb.AppendLine(('Outcome: {0} (applied {1}, reply {2}); resume basis: {3}.' -f $r.Outcome, $r.AppliedOn, $r.RepliedOn, $r.Basis)) }
    [void]$sb.AppendLine(('Screen {0} ({1}): {2}.' -f $r.Score, $r.Grade, $r.Verdict))
    [void]$sb.AppendLine(('- Title: core words "{0}"; best recent role match {1}% ("{2}").' -f $r.CoreTitle, $r.TitleScore, $r.TitleRole))
    if ($r.Years.Count) { foreach ($y in $r.Years) { [void]$sb.AppendLine(('- Years: needs {0}+ of "{1}"; under a matching title {2}; roles that mention it {3}; total career {4}.' -f $y.Need, $y.Topic, $y.TitleYears, $y.SkillYears, $y.Total)) } }
    else { [void]$sb.AppendLine('- Years: no "N+ years" requirement found.') }
    foreach ($k in $r.Knockouts) { [void]$sb.AppendLine('- KNOCKOUT RISK: ' + $k) }
    foreach ($w in $r.Warnings) { [void]$sb.AppendLine('- Title-years warning: ' + $w) }
    if ($r.Level) { [void]$sb.AppendLine('- Level: ' + $r.Level) }
    [void]$sb.AppendLine(('- Required terms found {0}%: missing {1}.' -f $r.CovReq, $(if ($r.MissingReq.Count) { ($r.MissingReq -join ', ') } else { 'none' })))
    if ($null -ne $r.CovPref) { [void]$sb.AppendLine(('- Preferred terms found {0}%: missing {1}.' -f $r.CovPref, $(if ($r.MissingPref.Count) { ($r.MissingPref -join ', ') } else { 'none' }))) }
    if ($r.MissingDuty.Count) { [void]$sb.AppendLine('- Duties terms missing: ' + ($r.MissingDuty -join ', ') + '.') }
    [void]$sb.AppendLine(('- Recency: {0}% of the found required terms appear in your current role or summary.' -f $r.Recency))
    if (-not $r.Sectioned) { [void]$sb.AppendLine('- Note: the posting has no clear requirements heading, so every term was treated as required.') }
    [void]$sb.AppendLine('- Roles the parser found: ' + ($r.Roles -join '; ') + '.')
}
$text = $sb.ToString()
if ($Out) {
    $of = Get-RootPath $Out
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $of) | Out-Null
    [System.IO.File]::WriteAllText($of, $text, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "Wrote $Out"
    foreach ($r in $results) { Write-Host ('{0,-26} {1,-48} {2,-12} screen {3,3} {4} {5}' -f $r.Company.Substring(0, [Math]::Min(26, $r.Company.Length)), $r.Title.Substring(0, [Math]::Min(48, $r.Title.Length)), $r.Outcome, $r.Score, $r.Grade, $r.Verdict) }
} else { Write-Output $text }
