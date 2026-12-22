# ATS structural check. Answers one question about a .docx resume: can an applicant-tracking system parse it? Deterministic and
# read-only: no model, no network, and the file is never edited (it is opened with a shared read handle, or copied to a temp
# file first when Word or OneDrive holds a lock). The 2.3 MB size of the resume files is embedded fonts and is expected.
# It reports STRUCTURE only (text boxes, columns, tables, headers and footers, bullets, headings, dates, tracked changes,
# protection). It does not judge wording or keywords, and it never changes or restates a match score.
# The candidate's email, phone number and address are never printed: the report says only that one was found and where.
# Keep this file ASCII-only (Windows PowerShell 5.1 reads scripts as ANSI).
#
#   powershell -NoProfile -File tools/check-ats.ps1 -Path "tailored/best/<resume>.docx"        # score, grade, issues with fixes
#   powershell -NoProfile -File tools/check-ats.ps1 -Path "<resume>.docx" -Json                # the same as JSON
#   powershell -NoProfile -File tools/check-ats.ps1 -All                                       # every tailored/best/*.docx plus the resume of record, one line each
#
# Score: 100, minus 25 per critical issue and 8 per warn issue (info costs nothing), floor 0. Grade: A 90+, B 80+, C 70+, D 60+, F.
# Exit code is 0 always.
param(
    [string]$Path,
    [switch]$Json,
    [switch]$All,
    [string]$Root
)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
if (-not $Root) { $Root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath }
Add-Type -AssemblyName System.IO.Compression

$NsW = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main'
$EmailRx = '[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}'
$PhoneRx = '(?<![\d])(\+?1[\s.\-]?)?\(?\d{3}\)?[\s.\-]\d{3}[\s.\-]\d{4}(?![\d])'
$BulletRx = '^\s*([\u2022\u00B7\u25AA\u25AB\u25CF\u25CB\u25E6\u25A0\u25A1\u2023\u2043\u2219\u27A2\u2713\uF0B7\uF0A7\uF0D8\uF076\uF0FC]|[-*>]|\u2013|\u2014)\s+\S'
$MonthRx = '\b(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\.?,?\s+(19|20)\d{2}\b'
$NumDateRx = '\b(0?[1-9]|1[0-2])\s*[/.]\s*(19|20)\d{2}\b|\b\d{1,2}/\d{1,2}/(\d{4}|\d{2})\b'
$YearRangeRx = '\b(19|20)\d{2}\s*(-|\u2013|\u2014|to)\s*((19|20)\d{2}|Present|Current)\b'

function New-Ns([xml]$d) {
    $m = New-Object System.Xml.XmlNamespaceManager($d.NameTable)
    $m.AddNamespace('w', $NsW)
    $m.AddNamespace('mc', 'http://schemas.openxmlformats.org/markup-compatibility/2006')
    $m.AddNamespace('v', 'urn:schemas-microsoft-com:vml')
    $m.AddNamespace('wps', 'http://schemas.microsoft.com/office/word/2010/wordprocessingShape')
    $m.AddNamespace('pic', 'http://schemas.openxmlformats.org/drawingml/2006/picture')
    $m.AddNamespace('a', 'http://schemas.openxmlformats.org/drawingml/2006/main')
    return , $m
}

function Read-Zip([System.IO.Compression.ZipArchive]$z, [string]$name) {
    $e = $z.GetEntry($name)
    if ($null -eq $e) { return $null }
    $sr = New-Object System.IO.StreamReader($e.Open(), [System.Text.Encoding]::UTF8)
    try { return $sr.ReadToEnd() } finally { $sr.Dispose() }
}

function Get-ParaText($p, $m) {
    $sb = New-Object System.Text.StringBuilder
    foreach ($n in $p.SelectNodes('.//w:t[not(ancestor::w:txbxContent)] | .//w:tab[not(ancestor::w:txbxContent)]', $m)) {
        if ($n.LocalName -eq 'tab') { [void]$sb.Append(' ') } else { [void]$sb.Append($n.InnerText) }
    }
    return $sb.ToString()
}

function Get-Grade([int]$s) {
    if ($s -ge 90) { return 'A' }
    if ($s -ge 80) { return 'B' }
    if ($s -ge 70) { return 'C' }
    if ($s -ge 60) { return 'D' }
    return 'F'
}

function Get-AtsReport([string]$file) {
    $issues = New-Object System.Collections.ArrayList
    $stats = [ordered]@{}
    $add = {
        param($sev, $id, $msg, $fix)
        [void]$issues.Add([pscustomobject]@{ severity = $sev; id = $id; message = $msg; fix = $fix })
    }
    $fi = Get-Item -LiteralPath $file
    $stats['size_mb'] = [math]::Round($fi.Length / 1MB, 2)

    $fs = $null; $tmp = $null
    try { $fs = New-Object System.IO.FileStream($fi.FullName, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite) }
    catch {
        $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ('ats-' + [guid]::NewGuid().ToString('N') + '.docx')
        Copy-Item -LiteralPath $fi.FullName -Destination $tmp
        $fs = New-Object System.IO.FileStream($tmp, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::Read)
    }
    try {
        $head = New-Object byte[] 4
        [void]$fs.Read($head, 0, 4); [void]$fs.Seek(0, [System.IO.SeekOrigin]::Begin)
        if ($head[0] -eq 0xD0 -and $head[1] -eq 0xCF -and $head[2] -eq 0x11 -and $head[3] -eq 0xE0) {
            & $add 'critical' 'protected' 'The file is an encrypted or legacy binary container, not a plain .docx. An ATS cannot open it.' 'Remove the password (File > Info > Protect Document > Encrypt with Password) and save as .docx.'
            return [pscustomobject]@{ file = $fi.Name; score = 75; grade = 'C'; critical = 1; warn = 0; info = 0; stats = $stats; issues = @($issues) }
        }
        $zip = New-Object System.IO.Compression.ZipArchive($fs, [System.IO.Compression.ZipArchiveMode]::Read)
        try {
            $names = @($zip.Entries | ForEach-Object { $_.FullName })
            $docXml = Read-Zip $zip 'word/document.xml'
            if (-not $docXml) { throw 'word/document.xml not found' }
            [xml]$doc = $docXml
            $m = New-Ns $doc
            $setXml = Read-Zip $zip 'word/settings.xml'
            $styXml = Read-Zip $zip 'word/styles.xml'

            # --- protection
            $prot = $false
            if ($setXml) {
                [xml]$st = $setXml; $sm = New-Ns $st
                $dp = $st.SelectSingleNode('//w:documentProtection', $sm)
                if ($dp) {
                    $enf = $dp.GetAttribute('enforcement', $NsW)
                    if ($enf -eq '1' -or $enf -eq 'true' -or $enf -eq 'on') { $prot = $true }
                }
                if ($st.SelectSingleNode('//w:embedTrueTypeFonts', $sm) -or ($names | Where-Object { $_ -like 'word/fonts/*' })) {
                    & $add 'info' 'embedded-fonts' 'Fonts are embedded in the file (this is why the file is large). Harmless to an ATS.' 'No action needed.'
                }
            }
            if ($names -contains 'EncryptedPackage' -or $names -contains 'EncryptionInfo') { $prot = $true }
            if ($prot) { & $add 'critical' 'protected' 'The document is protected or encrypted. Many ATS parsers fail on or skip protected files.' 'Review > Restrict Editing > Stop Protection (and remove any password), then save again.' }

            # --- text boxes, shapes, WordArt, images
            $tbNodes = @($doc.SelectNodes('//w:txbxContent[not(ancestor::mc:Fallback)]', $m))
            $tbWithText = 0; $tbTexts = New-Object System.Collections.ArrayList
            foreach ($tb in $tbNodes) {
                $t = ($tb.SelectNodes('.//w:t', $m) | ForEach-Object { $_.InnerText }) -join ' '
                if ($t.Trim().Length -gt 0) { $tbWithText++; [void]$tbTexts.Add($t) }
            }
            $vmlTb = @($doc.SelectNodes('//v:textbox[not(ancestor::mc:Fallback)]', $m)).Count
            if ($tbWithText -eq 0 -and $vmlTb -gt 0 -and @($doc.SelectNodes('//v:textbox//w:t', $m)).Count -gt 0) { $tbWithText = $vmlTb }
            $stats['text_boxes'] = $tbWithText
            if ($tbWithText -gt 0) {
                & $add 'critical' 'text-boxes' "$tbWithText text box(es) or shape(s) hold text. Most ATS parsers skip text inside text boxes, so that content may be invisible to them." 'Move the text into normal paragraphs in the page body, then delete the text boxes.'
            }
            $wordArt = @($doc.SelectNodes('//v:textpath', $m)).Count + @($doc.SelectNodes('//a:prstTxWarp[@prst and @prst!="textNoShape"]', $m)).Count
            if ($wordArt -gt 0) {
                & $add 'critical' 'wordart' "$wordArt WordArt object(s) found. WordArt text is drawn as a graphic and is not read as text." 'Replace the WordArt with ordinary formatted text.'
            }
            $imgs = @($doc.SelectNodes('//pic:pic', $m)).Count + @($doc.SelectNodes('//w:body//w:pict//v:imagedata', $m)).Count
            $stats['images'] = $imgs
            if ($imgs -gt 0) {
                & $add 'warn' 'images' "$imgs image(s) in the body. An ATS cannot read any text inside an image (a logo, a skills graphic, a photo of text)." 'Remove images, or make sure nothing in them is information the employer must read. Keep all content as real text.'
            }

            # --- columns
            $multi = 0
            foreach ($c in $doc.SelectNodes('//w:sectPr/w:cols', $m)) {
                $n = $c.GetAttribute('num', $NsW)
                $nn = 0
                if ($n -and [int]::TryParse($n, [ref]$nn) -and $nn -gt 1) { $multi++ }
            }
            if ($multi -gt 0) {
                & $add 'critical' 'columns' 'The page uses more than one text column. Many ATS parsers read across the columns and scramble the order.' 'Layout > Columns > One, and use a single column for the whole resume.'
            }

            # --- tables
            $tbls = @($doc.SelectNodes('//w:body//w:tbl[not(ancestor::w:txbxContent)]', $m))
            $nested = @($doc.SelectNodes('//w:tbl//w:tbl', $m)).Count
            $stats['tables'] = $tbls.Count; $stats['nested_tables'] = $nested
            if ($nested -gt 0) {
                & $add 'critical' 'nested-tables' "$nested table(s) are nested inside other tables. Nested layout tables are a common cause of garbled or dropped text in an ATS." 'Rebuild the section as normal paragraphs (use tabs and right-aligned tab stops for dates) with no tables.'
            }
            if ($tbls.Count -gt 0) {
                $cols = ($tbls | ForEach-Object { @($_.SelectNodes('./w:tblGrid/w:gridCol', $m)).Count }) -join ','
                & $add 'warn' 'tables' "$($tbls.Count) table(s) found (column counts: $cols). A plain table is often read cell by cell and may break the order of a skills list or a role header." 'Prefer plain paragraphs or a comma-separated skills line. If a table is kept, keep it to one simple table with no merged cells.'
            }

            # --- paragraphs, headings, bullets
            $styleNum = @{}
            if ($styXml) {
                [xml]$sx = $styXml; $sxm = New-Ns $sx
                foreach ($s in $sx.SelectNodes('//w:style[w:pPr/w:numPr]', $sxm)) { $styleNum[$s.GetAttribute('styleId', $NsW)] = $true }
            }
            $paras = New-Object System.Collections.ArrayList
            foreach ($p in $doc.SelectNodes('//w:body//w:p[not(ancestor::w:txbxContent)]', $m)) {
                $txt = Get-ParaText $p $m
                $hasNum = ($null -ne $p.SelectSingleNode('./w:pPr/w:numPr', $m))
                if (-not $hasNum) {
                    $ps = $p.SelectSingleNode('./w:pPr/w:pStyle', $m)
                    if ($ps -and $styleNum.ContainsKey($ps.GetAttribute('val', $NsW))) { $hasNum = $true }
                }
                [void]$paras.Add([pscustomobject]@{ text = $txt; num = $hasNum })
            }
            $bodyText = ($paras | ForEach-Object { $_.text }) -join "`n"
            $words = @($bodyText -split '\s+' | Where-Object { $_ }).Count
            $stats['words'] = $words
            $pages = [math]::Max(1, [math]::Ceiling($words / 550.0))
            $stats['est_pages'] = $pages
            if ($pages -gt 3) {
                & $add 'warn' 'length' "About $words words, roughly $pages pages (500 to 600 words a page). Over 3 pages." 'Cut to 3 pages at most; the project rule is content over a strict 2 pages and never over 3.'
            }
            if ($fi.Length -gt 5MB) {
                & $add 'warn' 'file-size' ("The file is {0} MB. Some ATS portals reject uploads over 5 MB." -f $stats['size_mb']) 'Remove embedded fonts (File > Options > Save > untick Embed fonts) or compress images, then save again.'
            }

            # headings
            $groups = [ordered]@{
                'summary or profile'              = '^(professional |executive |career |personal )?(summary|profile|objective|overview)\b|^about( me)?$|^summary of qualifications'
                'experience'                      = 'experience|employment|work history|career history|professional background'
                'education'                       = 'education|academic|degrees?'
                'skills or certifications'        = 'skills|competencies|expertise|certifications?|credentials|qualifications|technologies'
            }
            $headIdx = @{}
            for ($i = 0; $i -lt $paras.Count; $i++) {
                $t = ($paras[$i].text).Trim()
                if ($t.Length -eq 0 -or $t.Length -gt 60) { continue }
                $wc = @($t -split '\s+').Count
                if ($wc -gt 6) { continue }
                $norm = ($t.ToLower() -replace '[^a-z& ]', ' ' -replace '\s+', ' ').Trim()
                foreach ($g in $groups.Keys) {
                    if (-not $headIdx.ContainsKey($g) -and [regex]::IsMatch($norm, $groups[$g])) { $headIdx[$g] = $i }
                }
            }
            foreach ($g in $groups.Keys) {
                if (-not $headIdx.ContainsKey($g)) {
                    & $add 'warn' 'heading' "No standard '$g' section heading found. ATS parsers sort the resume into sections by heading text." "Add a plain heading such as: $(switch ($g) { 'summary or profile' { 'Summary or Professional Summary' } 'experience' { 'Professional Experience' } 'education' { 'Education' } default { 'Skills or Certifications' } })."
                }
            }

            # typed bullets
            $typed = 0
            foreach ($p in $paras) { if (-not $p.num -and [regex]::IsMatch($p.text, $BulletRx)) { $typed++ } }
            $stats['typed_bullets'] = $typed
            if ($typed -gt 0) {
                & $add 'warn' 'typed-bullets' "$typed paragraph(s) start with a typed symbol (a dash, asterisk or bullet character) instead of Word list formatting. An ATS can read the symbol as stray text." 'Select those lines and use the Bullets button (real Word list numbering) instead of typing the symbol.'
            }

            # --- contact details by location
            $hf = New-Object System.Collections.ArrayList
            foreach ($n in $names) {
                if ($n -match '^word/(header|footer)\d*\.xml$') {
                    $kind = $Matches[1]
                    $x = Read-Zip $zip $n
                    if ($x) {
                        [xml]$hx = $x; $hm = New-Ns $hx
                        $ht = ($hx.SelectNodes('//w:t', $hm) | ForEach-Object { $_.InnerText }) -join ' '
                        $rel = Read-Zip $zip ('word/_rels/' + [System.IO.Path]::GetFileName($n) + '.rels')
                        if ($rel) { $ht = $ht + ' ' + ((([regex]::Matches($rel, 'mailto:[^"]+|tel:[^"]+')) | ForEach-Object { $_.Value -replace '^mailto:', '' -replace '^tel:', '' }) -join ' ') }
                        [void]$hf.Add([pscustomobject]@{ kind = $kind; text = $ht })
                    }
                }
            }
            $where = @{ email = New-Object System.Collections.ArrayList; phone = New-Object System.Collections.ArrayList }
            $tbAll = $tbTexts -join ' '
            foreach ($k in 'email', 'phone') {
                $rx = if ($k -eq 'email') { $EmailRx } else { $PhoneRx }
                if ([regex]::IsMatch($bodyText, $rx)) { [void]$where[$k].Add('body') }
                if ($tbAll -and [regex]::IsMatch($tbAll, $rx)) { [void]$where[$k].Add('text box') }
                foreach ($h in $hf) { if ([regex]::IsMatch($h.text, $rx) -and -not $where[$k].Contains($h.kind)) { [void]$where[$k].Add($h.kind) } }
            }
            $stats['email_found_in'] = (@($where['email']) -join '+')
            $stats['phone_found_in'] = (@($where['phone']) -join '+')
            $inBody = ($where['email'].Contains('body') -or $where['phone'].Contains('body'))
            $anywhere = ($where['email'].Count + $where['phone'].Count) -gt 0
            if (-not $inBody -and $anywhere) {
                $locs = ((@($where['email']) + @($where['phone'])) | Select-Object -Unique) -join ' and '
                & $add 'critical' 'contact-outside-body' "An email address or phone number was found only in the $locs, not in the body. Some ATS parsers skip headers, footers and text boxes, so your contact details may not be captured." 'Put your email and phone on a line at the top of the page body (not in the page header) and keep the header copy only if you want it.'
            }
            elseif (-not $anywhere) {
                & $add 'warn' 'no-contact' 'No email address or phone number was found anywhere in the document.' 'Add a contact line with your email and phone at the top of the first page body.'
            }
            elseif ($inBody) {
                foreach ($k in 'email', 'phone') {
                    if ($where[$k].Count -gt 0 -and -not $where[$k].Contains('body')) {
                        & $add 'warn' "$k-outside-body" "The $k was found only in the $(@($where[$k]) -join ' and '), not in the body. Some ATS parsers skip it there." "Add the $k to the contact line in the page body."
                    }
                }
                foreach ($k in 'email', 'phone') {
                    if ($where[$k].Count -eq 0) {
                        & $add 'warn' "no-$k" "No $k was found in the document body." "Add your $k to the contact line at the top of the first page."
                    }
                }
            }

            # --- tracked changes and comments
            $tc = @($doc.SelectNodes('//w:ins | //w:del | //w:moveFrom | //w:moveTo', $m)).Count
            $stats['tracked_changes'] = $tc
            if ($tc -gt 0) {
                & $add 'warn' 'tracked-changes' "$tc tracked change mark(s) (insertions or deletions) remain in the file. Some parsers read the deleted text as well." 'Review > Accept All Changes (or Reject), then turn off Track Changes and save.'
            }
            if ($names -contains 'word/comments.xml' -or @($doc.SelectNodes('//w:commentReference', $m)).Count -gt 0) {
                & $add 'warn' 'comments' 'The file contains comments. Comment text can leak into parsed output and shows reviewers your drafting notes.' 'Review > Delete > Delete All Comments in Document, then save.'
            }

            # --- hyperlinks
            $links = @($doc.SelectNodes('//w:hyperlink', $m)).Count
            $stats['hyperlinks'] = $links
            if ($links -gt 0) {
                & $add 'info' 'hyperlinks' "$links hyperlink(s). Fine for an ATS; keep the visible text meaningful (for example the plain URL) in case links are stripped." 'No action needed.'
            }

            # --- date style consistency across the experience section
            $startI = if ($headIdx.ContainsKey('experience')) { $headIdx['experience'] } else { 0 }
            $endI = $paras.Count
            foreach ($g in 'education', 'skills or certifications') {
                if ($headIdx.ContainsKey($g) -and $headIdx[$g] -gt $startI -and $headIdx[$g] -lt $endI) { $endI = $headIdx[$g] }
            }
            $secText = (($startI..([math]::Max($startI, $endI - 1))) | ForEach-Object { if ($_ -lt $paras.Count) { $paras[$_].text } }) -join "`n"
            $mon = [regex]::Matches($secText, $MonthRx)
            $abbr = 0; $full = 0
            foreach ($mm in $mon) { $w = ($mm.Value -split '[\s.,]+')[0]; if ($w.Length -le 3 -or $w -eq 'Sept') { $abbr++ } else { $full++ } }
            $rest = [regex]::Replace($secText, $MonthRx, ' M ')
            $numC = [regex]::Matches($rest, $NumDateRx).Count
            $rest = [regex]::Replace($rest, $NumDateRx, ' N ')
            $yrC = [regex]::Matches($rest, $YearRangeRx).Count
            $styles = New-Object System.Collections.ArrayList
            if ($mon.Count -gt 0) { [void]$styles.Add("month and year ($($mon.Count))") }
            if ($numC -gt 0) { [void]$styles.Add("numeric MM/YYYY ($numC)") }
            if ($yrC -gt 0) { [void]$styles.Add("year only ($yrC)") }
            $stats['date_styles'] = ($styles -join '; ')
            if ($styles.Count -gt 1) {
                & $add 'warn' 'date-styles' "Dates in the experience section mix styles: $($styles -join '; '). An ATS needs one consistent format to compute tenure." 'Use one format everywhere, for example Jan 2020 - Mar 2023 (month name and four-digit year).'
            }
            elseif ($abbr -gt 0 -and $full -gt 0) {
                & $add 'info' 'date-months' "Dates mix abbreviated and full month names ($abbr abbreviated, $full full). Both parse, but one style is tidier." 'Pick one: either Mar 2018 everywhere or March 2018 everywhere.'
            }
        }
        finally { $zip.Dispose() }
    }
    finally { $fs.Dispose(); if ($tmp -and (Test-Path -LiteralPath $tmp)) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue } }

    $c = @($issues | Where-Object { $_.severity -eq 'critical' }).Count
    $w = @($issues | Where-Object { $_.severity -eq 'warn' }).Count
    $i2 = @($issues | Where-Object { $_.severity -eq 'info' }).Count
    $score = [math]::Max(0, 100 - 25 * $c - 8 * $w)
    return [pscustomobject]@{ file = $fi.Name; score = [int]$score; grade = (Get-Grade ([int]$score)); critical = $c; warn = $w; info = $i2; stats = $stats; issues = @($issues) }
}

function Resolve-InRoot([string]$p) {
    if (-not [System.IO.Path]::IsPathRooted($p)) { $p = Join-Path $Root $p }
    return $p
}

if ($All) {
    $files = New-Object System.Collections.ArrayList
    # The resume of record is the file named in config/kit.config.json (resume_file).
    $kcPath = Join-Path $Root 'config/kit.config.json'
    $recName = ''
    if (Test-Path -LiteralPath $kcPath) { $recName = "$((Get-Content -LiteralPath $kcPath -Raw -Encoding UTF8 | ConvertFrom-Json).resume_file)" }
    if ($recName) { $rec = Join-Path $Root $recName; if (Test-Path -LiteralPath $rec) { [void]$files.Add((Get-Item -LiteralPath $rec)) } }
    $bestDir = Join-Path $Root 'tailored\best'
    if (Test-Path -LiteralPath $bestDir) {
        foreach ($f in (Get-ChildItem -LiteralPath $bestDir -Filter '*.docx' | Where-Object { $_.Name -notlike '~$*' } | Sort-Object Name)) { [void]$files.Add($f) }
    }
    $rows = New-Object System.Collections.ArrayList
    foreach ($f in $files) {
        try { $r = Get-AtsReport $f.FullName }
        catch { $r = [pscustomobject]@{ file = $f.Name; score = 0; grade = 'F'; critical = 1; warn = 0; info = 0; stats = @{}; issues = @([pscustomobject]@{ severity = 'critical'; id = 'unreadable'; message = "Could not read the file: $($_.Exception.Message)"; fix = 'Open and re-save the file as .docx.' }) } }
        [void]$rows.Add($r)
        if (-not $Json) { Write-Host ("{0,3}  {1}  crit {2}  warn {3}  {4}" -f $r.score, $r.grade, $r.critical, $r.warn, $r.file) }
    }
    if ($Json) { $rows | ForEach-Object { [pscustomobject]@{ file = $_.file; score = $_.score; grade = $_.grade; critical = $_.critical; warn = $_.warn } } | ConvertTo-Json; return }
    $avg = if ($rows.Count) { [math]::Round((($rows | Measure-Object score -Average).Average), 1) } else { 0 }
    Write-Host "Checked $($rows.Count) file(s); average structural score $avg."
    return
}

if (-not $Path) { Write-Host 'Give -Path <docx> or -All.'; return }
$full = Resolve-InRoot $Path
if (-not (Test-Path -LiteralPath $full)) { Write-Host "Cannot read $full"; return }
try { $rep = Get-AtsReport $full }
catch { Write-Host "Could not read $full as a .docx: $($_.Exception.Message)"; return }
if ($Json) { $rep | ConvertTo-Json -Depth 6; return }
Write-Host "ATS structural check: $($rep.file)"
Write-Host ("Score {0}/100  Grade {1}  (critical {2}, warn {3}, info {4})" -f $rep.score, $rep.grade, $rep.critical, $rep.warn, $rep.info)
$st = $rep.stats
Write-Host ("Facts: {0} words, about {1} page(s), {2} MB, {3} table(s), {4} text box(es), {5} hyperlink(s); email in: {6}; phone in: {7}" -f $st['words'], $st['est_pages'], $st['size_mb'], $st['tables'], $st['text_boxes'], $st['hyperlinks'], $(if ($st['email_found_in']) { $st['email_found_in'] } else { 'nowhere' }), $(if ($st['phone_found_in']) { $st['phone_found_in'] } else { 'nowhere' }))
foreach ($sev in 'critical', 'warn', 'info') {
    foreach ($is in @($rep.issues | Where-Object { $_.severity -eq $sev })) {
        Write-Host ("  [{0}] {1}" -f $sev.ToUpper(), $is.message)
        Write-Host ("         Fix: {0}" -f $is.fix)
    }
}
if (@($rep.issues).Count -eq 0) { Write-Host '  No structural issues found.' }
