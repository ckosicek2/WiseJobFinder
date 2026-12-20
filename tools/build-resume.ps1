# Builds a tailored resume .docx from the bullet bank and a resume plan.
#
#   powershell -NoProfile -File tools/build-resume.ps1 -Plan jobs/<job>.resume-plan.json -Out "drafts/<name>.docx" -Changes drafts/<name>.build.md
#   powershell -NoProfile -File tools/build-resume.ps1 -Plan baseline -Out "drafts/baseline.docx"    # every bullet, original order, original wording
#
# The template .docx (named in the bank) is never modified. For each bank block the old bullet paragraphs are replaced by the
# planned bullets, in plan order, using the block's own paragraph formatting; headings, dates, education and every other part of
# the file are kept. Plan JSON:
#   { "posture": "org-shaping", "posture_why": "...", "level_note": "...", "summary": "new summary text (optional)",
#     "summary_variant": "original|reworded (optional)",
#     "blocks": [ { "block": "role-a", "bullets": [ { "id": "role-a-01", "action": "lead|keep|move-down|rewrite|cut",
#                   "variant": "reworded (optional)", "label": "...", "body": "... (rewrite only)",
#                   "serves": ["B1","C2"], "reason": "..." } ] } ] }
# Every bank bullet must appear exactly once (kept, folded or cut). A rewrite or summary may not introduce a number that is not
# already in the bank. Keep this file ASCII-only (Windows PowerShell 5.1 reads scripts as ANSI).
#
# Pillars (executive rewrite): a block may carry "pillars" next to "bullets":
#   { "block": "role-a", "max_pillars": 8,
#     "pillars": [ { "label": "Short title (optional; leave empty for a plain legacy paragraph)", "body": "Finished text.",
#                    "sources": ["role-a-01", "role-a-18"], "serves": ["A1"] } ],
#     "bullets": [ { "id": "role-a-01", "action": "fold" }, ... ] }
# Pillars are written first, then any bullets that are kept as they are. Every source bullet must be marked "fold", and every
# "fold" bullet must be cited by at least one pillar. A pillar may use only numbers that appear in its source bullets (any
# wording, plus bullet_fixes), may not use participatory wording (helped, supported the effort, part of the active effort,
# navigated through), and a block may have at most max_pillars (default 8) pillars.
param(
    [Parameter(Mandatory = $true)][string]$Plan,
    [Parameter(Mandatory = $true)][string]$Out,
    [string]$Changes,
    [string]$Bank = 'resume-bank/bank.json',
    [string]$Postures = 'resume-bank/postures.json',
    [string]$Root
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
if (-not $Root) { $Root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath }
$utf8 = New-Object System.Text.UTF8Encoding($false)
function Get-RootPath([string]$p) { if ([System.IO.Path]::IsPathRooted($p)) { return $p }; return (Join-Path $Root $p) }
function Read-Json([string]$path) { return (Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json) }
function Esc([string]$s) { return $s.Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;') }
function Get-Plain([string]$p) {
    $t = $p -replace '<w:delText[^>]*>.*?</w:delText>', '' -replace '<w:instrText[^>]*>.*?</w:instrText>', ''
    $t = $t -replace '<w:tab[^>]*/>', ' ' -replace '<w:br[^>]*/>', ' ' -replace '<[^>]+>', ''
    return ([System.Net.WebUtility]::HtmlDecode($t) -replace '\s+', ' ').Trim()
}
function Get-Nums([string]$s) {
    return @([regex]::Matches("$s", '\d[\d,\.]*') | ForEach-Object { $_.Value.TrimEnd('.', ',') } | Where-Object { $_ } | Sort-Object -Unique)
}

$bankObj = Read-Json (Get-RootPath $Bank)
$posturesObj = $null
if (Test-Path -LiteralPath (Get-RootPath $Postures)) { $posturesObj = Read-Json (Get-RootPath $Postures) }
$outFull = Get-RootPath $Out
$tplFull = Get-RootPath $bankObj.template
if ($outFull -eq $tplFull) { throw 'Refusing to write over the template.' }

# ---------- the plan ----------
if ($Plan -eq 'baseline') {
    $pb = @()
    foreach ($blk in $bankObj.blocks) {
        $bl = @()
        foreach ($b in $blk.bullets) { if ($b.source -eq 'resume') { $bl += [pscustomobject]@{ id = $b.id; action = 'keep' } } }
        $pb += [pscustomobject]@{ block = $blk.id; bullets = $bl }
    }
    $planObj = [pscustomobject]@{ posture = 'baseline'; blocks = $pb }
}
else { $planObj = Read-Json (Get-RootPath $Plan) }

$byId = @{}
$blockOf = @{}
$allNums = @{}
foreach ($blk in $bankObj.blocks) {
    foreach ($b in $blk.bullets) {
        $byId["$($b.id)"] = $b
        $blockOf["$($b.id)"] = "$($blk.id)"
        foreach ($n in (Get-Nums "$($b.label) $($b.body)")) { $allNums[$n] = $true }
        foreach ($vp in @($b.variants.PSObject.Properties)) { foreach ($n in (Get-Nums "$($vp.Value.label) $($vp.Value.body)")) { $allNums[$n] = $true } }
    }
}
foreach ($sp in @($bankObj.summaries.PSObject.Properties)) { foreach ($n in (Get-Nums "$($sp.Value)")) { $allNums[$n] = $true } }

$validActions = @('lead', 'keep', 'move-down', 'rewrite', 'cut', 'fold')
$bannedPhrases = @('helped', 'helping leaders', 'help leaders', 'supported the effort', 'support the effort', 'part of the active effort', 'navigated through')
$problems = @()
$warnings = @()
$planBlocks = @{}
foreach ($pbk in @($planObj.blocks)) { $planBlocks["$($pbk.block)"] = $pbk }
$postureDef = $null
if ($posturesObj -and $planObj.posture -and $planObj.posture -ne 'baseline') {
    $postureDef = $posturesObj.postures.("$($planObj.posture)")
    if (-not $postureDef) { $problems += "unknown posture '$($planObj.posture)'" }
}
foreach ($blk in $bankObj.blocks) {
    if (-not $planBlocks.ContainsKey("$($blk.id)")) { $problems += "plan has no entry for block $($blk.id)"; continue }
    $seen = @{}
    $kept = 0
    foreach ($pbul in @($planBlocks["$($blk.id)"].bullets)) {
        $id = "$($pbul.id)"
        if (-not $byId.ContainsKey($id)) { $problems += "unknown bullet id '$id' in block $($blk.id)"; continue }
        if ($blockOf[$id] -ne "$($blk.id)") { $problems += "bullet $id belongs to block $($blockOf[$id]), not $($blk.id)"; continue }
        if ($seen.ContainsKey($id)) { $problems += "bullet $id appears twice"; continue }
        $seen[$id] = $true
        $act = "$($pbul.action)"
        if ($validActions -notcontains $act) { $problems += "bullet $id has action '$act'"; continue }
        if ($act -ne 'cut' -and $act -ne 'fold') { $kept++ }
        if ($pbul.variant -and -not $byId[$id].variants.("$($pbul.variant)")) { $problems += "bullet $id has no variant '$($pbul.variant)'" }
        elseif ($pbul.variant -and "$($pbul.action)" -ne 'rewrite') {
            # A stored variant may reword or reorder but may not add a number the original bullet does not contain.
            $origNums = @{}
            foreach ($n in (Get-Nums "$($byId[$id].label) $($byId[$id].body)")) { $origNums[$n] = $true }
            $vv2 = $byId[$id].variants.("$($pbul.variant)")
            # A variant marked user_fact holds facts the user supplied (their own numbers), so its numbers are not checked against the original.
            if (-not $vv2.user_fact) {
                foreach ($n in (Get-Nums "$($vv2.label) $($vv2.body)")) { if (-not $origNums.ContainsKey($n)) { $problems += "variant '$($pbul.variant)' of $id introduces the number '$n', which is not in the original bullet" } }
            }
        }
        if ($act -eq 'rewrite') {
            if (-not "$($pbul.body)".Trim()) { $problems += "rewrite of $id has no body" }
            else {
                $allowed = @{}
                $b = $byId[$id]
                foreach ($n in (Get-Nums "$($b.label) $($b.body)")) { $allowed[$n] = $true }
                foreach ($vp in @($b.variants.PSObject.Properties)) { foreach ($n in (Get-Nums "$($vp.Value.label) $($vp.Value.body)")) { $allowed[$n] = $true } }
                foreach ($n in (Get-Nums "$($pbul.label) $($pbul.body)")) { if (-not $allowed.ContainsKey($n)) { $problems += "rewrite of $id introduces the number '$n', which is not in that bullet" } }
            }
        }
    }
    foreach ($b in $blk.bullets) {
        if ($b.source -eq 'resume' -and -not $seen.ContainsKey("$($b.id)")) { $problems += "bullet $($b.id) is missing from the plan (keep it or mark it cut)" }
        if ($b.source -ne 'resume' -and -not $seen.ContainsKey("$($b.id)")) { $warnings += "user-added bullet $($b.id) is not in the plan" }
    }
    # Executive pillars: consolidated text built only from the bullets they cite.
    $pillarList = @($planBlocks["$($blk.id)"].pillars | Where-Object { $_ })
    $foldIds = @{}
    foreach ($pbul in @($planBlocks["$($blk.id)"].bullets)) { if ($pbul -and "$($pbul.action)" -eq 'fold') { $foldIds["$($pbul.id)"] = 0 } }
    if ($pillarList.Count -eq 0 -and $foldIds.Count -gt 0) { $problems += "block $($blk.id) has fold bullets but no pillars" }
    if ($pillarList.Count -gt 0) {
        $maxPillars = 8
        if ($planBlocks["$($blk.id)"].max_pillars) { $maxPillars = [int]$planBlocks["$($blk.id)"].max_pillars }
        if ($pillarList.Count -gt $maxPillars) { $problems += "block $($blk.id) has $($pillarList.Count) pillars; the limit is $maxPillars" }
        $kept += $pillarList.Count
        $pn = 0
        foreach ($pil in $pillarList) {
            $pn++
            $pbody = "$($pil.body)".Trim()
            if (-not $pbody) { $problems += "pillar $pn of block $($blk.id) has no body"; continue }
            $psrc = @($pil.sources | Where-Object { $_ })
            if ($psrc.Count -eq 0) { $problems += "pillar $pn of block $($blk.id) lists no sources"; continue }
            $allowedP = @{}
            foreach ($sidp in $psrc) {
                $sidp = "$sidp"
                if (-not $byId.ContainsKey($sidp)) { $problems += "pillar $pn of block $($blk.id) cites unknown bullet '$sidp'"; continue }
                if ($blockOf[$sidp] -ne "$($blk.id)") { $problems += "pillar $pn cites $sidp, which belongs to block $($blockOf[$sidp])"; continue }
                if (-not $foldIds.ContainsKey($sidp)) { $problems += "pillar $pn cites $sidp, but that bullet is not marked fold in the plan"; continue }
                $foldIds[$sidp] = $foldIds[$sidp] + 1
                $srcB = $byId[$sidp]
                foreach ($n in (Get-Nums "$($srcB.label) $($srcB.body)")) { $allowedP[$n] = $true }
                foreach ($vp in @($srcB.variants.PSObject.Properties)) { foreach ($n in (Get-Nums "$($vp.Value.label) $($vp.Value.body)")) { $allowedP[$n] = $true } }
                foreach ($bfx in @($bankObj.bullet_fixes | Where-Object { $_ -and "$($_.bullet)" -eq $sidp })) { foreach ($n in (Get-Nums "$($bfx.to)")) { $allowedP[$n] = $true } }
            }
            $ptext = "$($pil.label) $pbody"
            foreach ($n in (Get-Nums $ptext)) { if (-not $allowedP.ContainsKey($n)) { $problems += "pillar $pn of block $($blk.id) introduces the number '$n', which is not in its source bullets" } }
            foreach ($badp in $bannedPhrases) { if ($ptext.ToLower().Contains($badp)) { $problems += "pillar $pn of block $($blk.id) uses participatory wording ('$badp')" } }
        }
        foreach ($fid in @($foldIds.Keys)) { if ($foldIds[$fid] -eq 0) { $problems += "bullet $fid is marked fold but no pillar cites it" } }
    }
    if ($postureDef -and $postureDef.max_bullets.("$($blk.id)") -and $kept -gt [int]$postureDef.max_bullets.("$($blk.id)")) {
        $warnings += "block $($blk.id) keeps $kept bullets; posture '$($planObj.posture)' suggests at most $($postureDef.max_bullets.("$($blk.id)"))"
    }
}
$summaryText = $null
if ("$($planObj.summary)".Trim()) { $summaryText = "$($planObj.summary)".Trim() }
elseif ($planObj.summary_variant) {
    $summaryText = "$($bankObj.summaries.("$($planObj.summary_variant)"))"
    if (-not $summaryText) { $problems += "no summary variant '$($planObj.summary_variant)'" }
}

# Optional scannable summary: "headline" (one line: level and field), "summary_bullets" (short bullets, an optional "Label: text"
# prefix is bolded) and "technologies" (one line of tools and platforms). Together they replace the summary paragraph.
$summaryBulleted = $false
$headlineText = "$($planObj.headline)".Trim()
$techText = "$($planObj.technologies)".Trim()
$sumBullets = @($planObj.summary_bullets | Where-Object { "$_".Trim() } | ForEach-Object { "$_".Trim() })
if ($sumBullets.Count -gt 0) {
    $summaryBulleted = $true
    $summaryText = ((@($headlineText) + $sumBullets + @($techText)) | Where-Object { $_ }) -join ' '
}
if ($summaryText) {
    # Every number the summary cites must be backed by a kept bullet, so a cut cannot leave a claim with no support.
    $keptNums = @{}
    foreach ($blk in $bankObj.blocks) {
        foreach ($pbul in @($planBlocks["$($blk.id)"].bullets)) {
            if (-not $pbul -or @('cut', 'fold') -contains "$($pbul.action)") { continue }
            $bb = $byId["$($pbul.id)"]
            if (-not $bb) { continue }
            $tl = "$($bb.label) $($bb.body)"
            if ("$($pbul.action)" -eq 'rewrite') { $tl = "$($pbul.label) $($pbul.body)" }
            elseif ($pbul.variant) { $vv = $bb.variants.("$($pbul.variant)"); if ($vv) { $tl = "$($vv.label) $($vv.body)" } }
            foreach ($n in (Get-Nums $tl)) { $keptNums[$n] = $true }
        }
        foreach ($pilN in @($planBlocks["$($blk.id)"].pillars | Where-Object { $_ })) { foreach ($n in (Get-Nums "$($pilN.label) $($pilN.body)")) { $keptNums[$n] = $true } }
    }
    $freeText = [bool]("$($planObj.summary)".Trim()) -or $summaryBulleted
    foreach ($n in (Get-Nums $summaryText)) {
        if ($freeText -and -not $allNums.ContainsKey($n)) { $problems += "summary introduces the number '$n', which is not in the bank" }
        elseif (-not $keptNums.ContainsKey($n)) {
            $msg = "the summary cites '$n' but no kept bullet contains it (the claim has no support in the body)"
            if ($freeText) { $problems += $msg } else { $warnings += $msg }
        }
    }
}
if ($problems.Count -gt 0) {
    Write-Host 'PROBLEMS (nothing was written):'
    foreach ($p in $problems) { Write-Host "  - $p" }
    exit 1
}

# ---------- the template ----------
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $outFull) | Out-Null
$copied = $false
for ($i = 1; $i -le 5 -and -not $copied; $i++) {
    try { Copy-Item -LiteralPath $tplFull -Destination $outFull -Force -ErrorAction Stop; $copied = $true } catch { Start-Sleep -Milliseconds (500 * $i) }
}
if (-not $copied) { throw "Could not copy the template '$($bankObj.template)' (locked)." }

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [System.IO.Compression.ZipFile]::Open($outFull, [System.IO.Compression.ZipArchiveMode]::Update)
$ok = $false
try {
    $entry = $zip.GetEntry('word/document.xml')
    $reader = New-Object System.IO.StreamReader($entry.Open(), $utf8)
    $xml = $reader.ReadToEnd()
    $reader.Close()

    $paras = @([regex]::Matches($xml, '<w:p(?:\s[^>]*?)?(?<!/)>.*?</w:p>', 'Singleline'))
    $info = @()
    foreach ($m in $paras) { $v = $m.Value; $info += [pscustomobject]@{ Index = $m.Index; Length = $m.Length; Xml = $v; Plain = (Get-Plain $v); Bullet = ($v -match '<w:numPr>') } }
    $reps = @()

    foreach ($blk in $bankObj.blocks) {
        $hs = @(0..($info.Count - 1) | Where-Object { -not $info[$_].Bullet -and $info[$_].Plain.StartsWith("$($blk.header)", [StringComparison]::Ordinal) })
        if ($hs.Count -ne 1) { throw "Template header '$($blk.header)' matched $($hs.Count) paragraphs. The bank is out of sync with the template." }
        if ($Plan -ne 'baseline') {
            # Dates the user has stated that the template file does not carry yet (bank header_fixes). A baseline build ignores them.
            $hxml = $info[$hs[0]].Xml
            $hchanged = $false
            foreach ($hf in @($bankObj.header_fixes | Where-Object { $_ -and "$($_.block)" -eq "$($blk.id)" })) {
                if ($info[$hs[0]].Plain.Contains("$($hf.to)")) { continue }
                if (-not $hxml.Contains("$($hf.from)")) { throw "header_fixes: '$($hf.from)' was not found as one piece of text in the $($blk.id) header (it may be split across runs). Fix the bank entry." }
                $hxml = $hxml.Replace("$($hf.from)", (Esc "$($hf.to)"))
                $hchanged = $true
                $warnings += "header of block $($blk.id): '$($hf.from)' shown as '$($hf.to)' (a fact you stated; your resume file is unchanged)"
            }
            # Title descriptors for this plan only (plan role_headers: block, from, to). The official title text stays in the header;
            # the descriptor is added beside it. Never use this to replace a title with one the employer did not give.
            foreach ($rh in @($planObj.role_headers | Where-Object { $_ -and "$($_.block)" -eq "$($blk.id)" })) {
                if (-not $hxml.Contains("$($rh.from)")) { throw "role_headers: '$($rh.from)' was not found as one piece of text in the $($blk.id) header (it may be split across runs)." }
                if (-not "$($rh.to)".Contains("$($rh.from)")) { throw "role_headers: the new text for the $($blk.id) header must keep the existing text '$($rh.from)'; add a descriptor, do not replace it." }
                $hxml = $hxml.Replace("$($rh.from)", (Esc "$($rh.to)"))
                $hchanged = $true
                $warnings += "header of block $($blk.id): '$($rh.from)' shown as '$($rh.to)' (a descriptor added beside your official title; confirm it describes the work)"
            }
            if ($hchanged) { $reps += [pscustomobject]@{ Index = $info[$hs[0]].Index; Length = $info[$hs[0]].Length; Text = $hxml } }
        }
        $first = $hs[0] + 1
        $last = $first - 1
        while (($last + 1) -lt $info.Count -and $info[$last + 1].Bullet) { $last++ }
        $existing = @($first..$last | Where-Object { $info[$_].Plain }).Count
        $expected = @($blk.bullets | Where-Object { $_.source -eq 'resume' -or $_.in_template }).Count
        if ($existing -ne $expected) { throw "Block $($blk.id): the template has $existing bullets but the bank has $expected from the resume. Update the bank." }
        $ppr = [regex]::Match($info[$first].Xml, '<w:pPr>.*?</w:pPr>', 'Singleline').Value
        $newXml = ''
        $blockPillars = @($planBlocks["$($blk.id)"].pillars | Where-Object { $_ })
        foreach ($pilE in $blockPillars) {
            $pLabel = "$($pilE.label)".Trim()
            $pBody = "$($pilE.body)".Trim()
            $pRuns = ''
            if ($pLabel) { $pRuns += '<w:r><w:rPr><w:b/><w:bCs/></w:rPr><w:t xml:space="preserve">' + (Esc ($pLabel + ': ')) + '</w:t></w:r>' }
            $pRuns += '<w:r><w:t xml:space="preserve">' + (Esc $pBody) + '</w:t></w:r>'
            $newXml += '<w:p>' + $ppr + $pRuns + '</w:p>'
        }
        foreach ($pbul in @($planBlocks["$($blk.id)"].bullets)) {
            if (@('cut', 'fold') -contains "$($pbul.action)") { continue }
            $b = $byId["$($pbul.id)"]
            $label = "$($b.label)"
            $body = "$($b.body)"
            if ("$($pbul.action)" -eq 'rewrite') { $label = "$($pbul.label)"; $body = "$($pbul.body)" }
            elseif ($pbul.variant) { $vv = $b.variants.("$($pbul.variant)"); $label = "$($vv.label)"; $body = "$($vv.body)" }
            if ($Plan -ne 'baseline') {
                # Corrections the user has stated for text in a resume bullet (bank bullet_fixes). A baseline build ignores them.
                foreach ($bf in @($bankObj.bullet_fixes | Where-Object { $_ -and "$($_.bullet)" -eq "$($pbul.id)" })) {
                    if ($label.Contains("$($bf.from)") -or $body.Contains("$($bf.from)")) {
                        $label = $label.Replace("$($bf.from)", "$($bf.to)")
                        $body = $body.Replace("$($bf.from)", "$($bf.to)")
                        $warnings += "bullet $($pbul.id): '$($bf.from)' shown as '$($bf.to)' (a correction you stated; your resume file is unchanged)"
                    }
                }
            }
            $runs = ''
            if ($label.Trim()) { $runs += '<w:r><w:rPr><w:b/><w:bCs/></w:rPr><w:t xml:space="preserve">' + (Esc ($label.Trim() + ': ')) + '</w:t></w:r>' }
            $runs += '<w:r><w:t xml:space="preserve">' + (Esc $body.Trim()) + '</w:t></w:r>'
            $newXml += '<w:p>' + $ppr + $runs + '</w:p>'
        }
        if ($blockPillars.Count -gt 0) {
            $oldWords = ((@($first..$last | ForEach-Object { $info[$_].Plain }) -join ' ') -split '\s+' | Where-Object { $_ }).Count
            $newWords = ((Get-Plain $newXml) -split '\s+' | Where-Object { $_ }).Count
            $warnings += "block $($blk.id): $($blockPillars.Count) pillars, $newWords words (the same block in your resume file: $existing bullets, $oldWords words)"
        }
        $reps += [pscustomobject]@{ Index = $info[$first].Index; Length = ($info[$last].Index + $info[$last].Length) - $info[$first].Index; Text = $newXml }
    }

    if ($summaryText) {
        $sh = @(0..($info.Count - 1) | Where-Object { -not $info[$_].Bullet -and $info[$_].Plain.Length -lt 40 -and $info[$_].Plain -match '(?i)^(professional\s+)?(summary|profile)' })
        if ($sh.Count -ne 1) { throw 'Could not find exactly one SUMMARY, PROFESSIONAL SUMMARY or PROFILE heading.' }
        $si = $sh[0] + 1
        if (-not $info[$si].Plain.StartsWith("$($bankObj.summary_match)", [StringComparison]::Ordinal)) { throw 'The template summary does not match the bank. Update the bank.' }
        $head = [regex]::Match($info[$si].Xml, '^(<w:p(?:\s[^>]*?)?(?<!/)>)(<w:pPr>.*?</w:pPr>)?', 'Singleline')
        if ($summaryBulleted) {
            $bi = @(0..($info.Count - 1) | Where-Object { $info[$_].Bullet })
            if ($bi.Count -lt 1) { throw 'No bullet paragraph in the template to copy the summary bullet format from.' }
            $bpPr = [regex]::Match($info[$bi[0]].Xml, '<w:pPr>.*?</w:pPr>', 'Singleline').Value
            $sumXml = ''
            if ($headlineText) { $sumXml += $head.Groups[1].Value + $head.Groups[2].Value + '<w:r><w:rPr><w:b/><w:bCs/></w:rPr><w:t xml:space="preserve">' + (Esc $headlineText) + '</w:t></w:r></w:p>' }
            foreach ($sb1 in $sumBullets) {
                $cut = $sb1.IndexOf(': ')
                $sruns = ''
                if ($cut -gt 0 -and $cut -le 45) {
                    $sruns += '<w:r><w:rPr><w:b/><w:bCs/></w:rPr><w:t xml:space="preserve">' + (Esc $sb1.Substring(0, $cut + 2)) + '</w:t></w:r>'
                    $sruns += '<w:r><w:t xml:space="preserve">' + (Esc $sb1.Substring($cut + 2)) + '</w:t></w:r>'
                } else { $sruns += '<w:r><w:t xml:space="preserve">' + (Esc $sb1) + '</w:t></w:r>' }
                $sumXml += '<w:p>' + $bpPr + $sruns + '</w:p>'
            }
            $techLabel = "$($planObj.technologies_label)".Trim()
            if (-not $techLabel) { $techLabel = 'Technologies' }
            if ($techText) { $sumXml += $head.Groups[1].Value + $head.Groups[2].Value + '<w:r><w:rPr><w:b/><w:bCs/></w:rPr><w:t xml:space="preserve">' + (Esc ($techLabel + ': ')) + '</w:t></w:r><w:r><w:t xml:space="preserve">' + (Esc $techText) + '</w:t></w:r></w:p>' }
            $reps += [pscustomobject]@{ Index = $info[$si].Index; Length = $info[$si].Length; Text = $sumXml }
            $warnings += "summary shown as a headline, $($sumBullets.Count) bullets and a technologies line"
        } else {
            $reps += [pscustomobject]@{ Index = $info[$si].Index; Length = $info[$si].Length; Text = ($head.Groups[1].Value + $head.Groups[2].Value + '<w:r><w:t xml:space="preserve">' + (Esc $summaryText) + '</w:t></w:r></w:p>') }
        }
    }

    if ($Plan -ne 'baseline') {
        # Text the user has corrected or completed in a paragraph outside the bullet blocks (bank paragraph_fixes), for example a certification line.
        foreach ($pf in @($bankObj.paragraph_fixes | Where-Object { $_ })) {
            $hit = @(0..($info.Count - 1) | Where-Object { $info[$_].Xml.Contains("$($pf.from)") })
            if ($hit.Count -eq 0) {
                if (@(0..($info.Count - 1) | Where-Object { $info[$_].Plain.Contains("$($pf.to)") }).Count -gt 0) { continue }
                throw "paragraph_fixes: '$($pf.from)' was not found as one piece of text in any paragraph (it may be split across runs). Fix the bank entry."
            }
            if ($hit.Count -gt 1) { throw "paragraph_fixes: '$($pf.from)' matched $($hit.Count) paragraphs. Make it more specific." }
            $reps += [pscustomobject]@{ Index = $info[$hit[0]].Index; Length = $info[$hit[0]].Length; Text = ($info[$hit[0]].Xml.Replace("$($pf.from)", (Esc "$($pf.to)"))) }
            $warnings += "paragraph fix: '$($pf.from)' shown as '$($pf.to)' (a fact you stated; your resume file is unchanged)"
        }
    }

    $sb = New-Object System.Text.StringBuilder $xml
    foreach ($r in ($reps | Sort-Object Index -Descending)) {
        [void]$sb.Remove($r.Index, $r.Length)
        [void]$sb.Insert($r.Index, $r.Text)
    }
    $newDoc = $sb.ToString()
    $check = New-Object System.Xml.XmlDocument
    $check.LoadXml($newDoc)   # throws if the build broke the XML
    $entry.Delete()
    $ne = $zip.CreateEntry('word/document.xml', [System.IO.Compression.CompressionLevel]::Optimal)
    $w = New-Object System.IO.StreamWriter($ne.Open(), $utf8)
    $w.Write($newDoc)
    $w.Close()
    $ok = $true
}
finally {
    $zip.Dispose()
    if (-not $ok -and (Test-Path -LiteralPath $outFull)) { Remove-Item -LiteralPath $outFull -Force -ErrorAction SilentlyContinue }
}

# ---------- build notes ----------
if ($Changes) {
    $chFull = Get-RootPath $Changes
    $md = New-Object System.Text.StringBuilder
    [void]$md.AppendLine('# Tailored resume: build notes')
    [void]$md.AppendLine('')
    [void]$md.AppendLine("Template (untouched): ``$($bankObj.template)``. Built: ``$(Split-Path -Leaf $outFull)``. Posture: **$($planObj.posture)**.")
    if ("$($planObj.posture_why)".Trim()) { [void]$md.AppendLine(''); [void]$md.AppendLine("Why this posture: $($planObj.posture_why)") }
    if ("$($planObj.level_note)".Trim()) { [void]$md.AppendLine(''); [void]$md.AppendLine("Level calibration: $($planObj.level_note)") }
    foreach ($w in $warnings) { [void]$md.AppendLine(''); [void]$md.AppendLine("Note: $w") }
    [void]$md.AppendLine('')
    foreach ($blk in $bankObj.blocks) {
        [void]$md.AppendLine("## $($blk.header)")
        [void]$md.AppendLine('')
        [void]$md.AppendLine('| Action | Bullet | Why |')
        [void]$md.AppendLine('|---|---|---|')
        foreach ($pbul in @($planBlocks["$($blk.id)"].bullets)) {
            $b = $byId["$($pbul.id)"]
            $t = "$($b.label)"; if (-not $t) { $t = "$($b.body)" }
            if ($t.Length -gt 60) { $t = $t.Substring(0, 57) + '...' }
            $why = ("$($pbul.reason)" -replace '\|', '/').Trim()
            [void]$md.AppendLine("| $($pbul.action) | $($pbul.id): $($t -replace '\|', '/') | $why |")
        }
        foreach ($pilM in @($planBlocks["$($blk.id)"].pillars | Where-Object { $_ })) {
            $pt = "$($pilM.label)"; if (-not $pt) { $pt = "$($pilM.body)" }
            if ($pt.Length -gt 60) { $pt = $pt.Substring(0, 57) + '...' }
            [void]$md.AppendLine("| pillar | $($pt -replace '\|', '/') | folds $(@($pilM.sources) -join ', ') |")
        }
        [void]$md.AppendLine('')
    }
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $chFull) | Out-Null
    [System.IO.File]::WriteAllText($chFull, $md.ToString(), $utf8)
}
foreach ($w in $warnings) { Write-Host "NOTE: $w" }
$keptTotal = 0
foreach ($blk in $bankObj.blocks) {
    $keptTotal += @($planBlocks["$($blk.id)"].bullets | Where-Object { @('cut', 'fold') -notcontains "$($_.action)" }).Count
    $keptTotal += @($planBlocks["$($blk.id)"].pillars | Where-Object { $_ }).Count
}
Write-Host "Built: $outFull ($keptTotal bullets kept)"
