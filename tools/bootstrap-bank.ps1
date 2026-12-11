# Builds resume-bank/bank.json from your resume .docx so the tailoring tools have something to work from.
#
#   powershell -NoProfile -File tools/bootstrap-bank.ps1 -Docx "Your Name - Resume.docx"
#   powershell -NoProfile -File tools/bootstrap-bank.ps1 -Docx "Your Name - Resume.docx" -Force   # overwrite an existing bank
#
# What it does: reads word/document.xml, takes every non-bullet paragraph that is followed by bullet paragraphs as a
# "block" (a role header plus its bullets), and writes each bullet to the bank exactly as the resume has it. A bullet that
# starts with a bold lead-in ending in a colon becomes label + body. Blocks are named role-1, role-2 ... in document order
# and bullets role-1-01, role-1-02 ... The file also records the summary paragraph under the "PROFESSIONAL SUMMARY" (or
# SUMMARY / PROFILE) heading.
#
# Tags and signal are left empty / "mixed" on purpose: /setup-job-search has Claude read every bullet and fill them in with
# you. The resume file itself is never changed. Copies first, so Word and OneDrive locks do not matter.
# Keep this file ASCII-only (Windows PowerShell 5.1 reads scripts as ANSI).
param(
    [Parameter(Mandatory = $true)][string]$Docx,
    [string]$Out = 'resume-bank/bank.json',
    [string]$Root,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$utf8 = New-Object System.Text.UTF8Encoding($false)
if (-not $Root) { $Root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath }
function Get-RootPath([string]$p) { if ([System.IO.Path]::IsPathRooted($p)) { return $p }; return (Join-Path $Root $p) }
function Get-Plain([string]$p) {
    $t = $p -replace '<w:delText[^>]*>.*?</w:delText>', '' -replace '<w:instrText[^>]*>.*?</w:instrText>', ''
    $t = $t -replace '<w:tab[^>]*/>', ' ' -replace '<w:br[^>]*/>', ' ' -replace '<[^>]+>', ''
    return ([System.Net.WebUtility]::HtmlDecode($t) -replace '\s+', ' ').Trim()
}

$docxFull = Get-RootPath $Docx
if (-not (Test-Path -LiteralPath $docxFull)) { throw "Resume not found: $docxFull" }
$outFull = Get-RootPath $Out
if ((Test-Path -LiteralPath $outFull) -and -not $Force) { throw "$Out already exists. Use -Force to replace it (the old file is kept as $Out.bak)." }
$rootNorm = $Root.TrimEnd('\', '/')
if (-not (Split-Path -Parent $docxFull).TrimEnd('\', '/').Equals($rootNorm, [StringComparison]::OrdinalIgnoreCase)) {
    throw "Put the resume .docx in the project root ($Root) first; the builder looks for it there."
}

$tmp = Join-Path ([System.IO.Path]::GetTempPath()) ('bank-' + [guid]::NewGuid().ToString('N') + '.docx')
$copied = $false
for ($i = 1; $i -le 5 -and -not $copied; $i++) {
    try { Copy-Item -LiteralPath $docxFull -Destination $tmp -Force -ErrorAction Stop; $copied = $true } catch { Start-Sleep -Milliseconds (500 * $i) }
}
if (-not $copied) { throw 'Could not copy the resume (locked). Close it in Word and retry.' }

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$xml = ''
$zip = [System.IO.Compression.ZipFile]::OpenRead($tmp)
try {
    $entry = $zip.GetEntry('word/document.xml')
    if (-not $entry) { throw 'Not a .docx (no word/document.xml).' }
    $reader = New-Object System.IO.StreamReader($entry.Open(), $utf8)
    $xml = $reader.ReadToEnd()
    $reader.Close()
}
finally { $zip.Dispose(); Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }

$paras = @([regex]::Matches($xml, '<w:p(?:\s[^>]*?)?(?<!/)>.*?</w:p>', 'Singleline'))
$info = @()
foreach ($m in $paras) {
    $v = $m.Value
    $info += [pscustomobject]@{ Xml = $v; Plain = (Get-Plain $v); Bullet = ($v -match '<w:numPr>') }
}

# summary paragraph: the first non-bullet paragraph after a SUMMARY / PROFILE heading
$summaryText = ''
for ($i = 0; $i -lt ($info.Count - 1); $i++) {
    if (-not $info[$i].Bullet -and $info[$i].Plain.Length -lt 40 -and $info[$i].Plain -match '(?i)^(professional\s+)?(summary|profile)') {
        for ($j = $i + 1; $j -lt $info.Count; $j++) {
            if (-not $info[$j].Bullet -and $info[$j].Plain.Length -gt 40) { $summaryText = $info[$j].Plain; break }
        }
        break
    }
}
$summaryMatch = ''
if ($summaryText) { $summaryMatch = $summaryText.Substring(0, [Math]::Min(40, $summaryText.Length)) }

function Get-Label([string]$pXml, [string]$plain) {
    # leading bold runs, joined; a label only if they end in a colon
    $lead = ''
    foreach ($r in [regex]::Matches($pXml, '<w:r(?:\s[^>]*?)?>.*?</w:r>', 'Singleline')) {
        $rx = $r.Value
        $txt = Get-Plain $rx
        if (-not $txt) { continue }
        $isBold = ($rx -match '<w:b/>') -or ($rx -match '<w:b\s+w:val="(1|true)"\s*/>')
        if ($isBold) { $lead += (([System.Net.WebUtility]::HtmlDecode(($rx -replace '<w:delText[^>]*>.*?</w:delText>', '' -replace '<w:tab[^>]*/>', ' ' -replace '<[^>]+>', '')))) } else { break }
    }
    $lead = ($lead -replace '\s+', ' ').Trim()
    if ($lead.EndsWith(':') -and $lead.Length -gt 1 -and $plain.StartsWith($lead, [StringComparison]::Ordinal)) { return $lead }
    return ''
}

$blocks = @()
$blockNo = 0
$i = 0
while ($i -lt $info.Count) {
    if (-not $info[$i].Bullet -and ($i + 1) -lt $info.Count -and $info[$i + 1].Bullet -and $info[$i].Plain) {
        $blockNo++
        $bid = "role-$blockNo"
        $header = $info[$i].Plain
        $bullets = @()
        $j = $i + 1
        $n = 0
        while ($j -lt $info.Count -and $info[$j].Bullet) {
            $n++
            $plain = $info[$j].Plain
            if ($plain) {
                $lab = Get-Label $info[$j].Xml $plain
                $body = $plain
                $label = ''
                if ($lab) { $label = $lab.TrimEnd(':').Trim(); $body = $plain.Substring($lab.Length).Trim() }
                $bullets += [ordered]@{ id = ('{0}-{1:D2}' -f $bid, $n); label = $label; body = $body; tags = @(); signal = 'mixed'; source = 'resume' }
            }
            $j++
        }
        $blocks += [ordered]@{ id = $bid; header = $header; bullets = $bullets }
        $i = $j
    }
    else { $i++ }
}
if ($blocks.Count -eq 0) { throw 'No role blocks found: the resume has no bullet paragraphs under a header. Use real bullet formatting (not typed dashes) and retry.' }

# every header must match exactly one non-bullet paragraph (the builder finds a block by its header text)
foreach ($b in $blocks) {
    $hits = @($info | Where-Object { -not $_.Bullet -and $_.Plain.StartsWith("$($b.header)", [StringComparison]::Ordinal) }).Count
    if ($hits -ne 1) { Write-Host "WARNING: header '$($b.header)' matches $hits paragraphs; the builder needs exactly 1. Shorten or edit the header text in the bank so it is unique." }
}

$bank = [ordered]@{
    note          = 'Hand-maintained source of truth for every tailored resume. Add new TRUE facts as bullets with source "user". Never change a number or strengthen a verb without the candidate confirming it.'
    template      = (Split-Path -Leaf $docxFull)
    header_fixes  = @()
    summary_match = $summaryMatch
    summaries     = [ordered]@{ original = $summaryText }
    blocks        = $blocks
    bullet_fixes  = @()
    paragraph_fixes = @()
}
if ((Test-Path -LiteralPath $outFull) -and $Force) { Copy-Item -LiteralPath $outFull -Destination ($outFull + '.bak') -Force }
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $outFull) | Out-Null
[System.IO.File]::WriteAllText($outFull, (ConvertTo-Json -InputObject $bank -Depth 10), $utf8)

Write-Host "Wrote $Out from $(Split-Path -Leaf $docxFull)"
foreach ($b in $blocks) { Write-Host ("  {0}: {1}  ({2} bullets)" -f $b.id, $b.header, @($b.bullets).Count) }
if ($summaryText) { Write-Host 'Summary paragraph recorded.' } else { Write-Host 'NOTE: no summary paragraph found (no SUMMARY or PROFILE heading); tailored builds will leave the summary as it is.' }
Write-Host 'Next: have Claude fill in each bullet''s tags and signal (see /setup-job-search), then run tools/build-resume.ps1 -Plan baseline to prove the bank rebuilds your resume.'
