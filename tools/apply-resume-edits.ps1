# Applies paragraph-level text edits to a COPY of a .docx resume and writes a before/after change list.
#
#   powershell -NoProfile -File tools/apply-resume-edits.ps1 -Source "Your Name - Resume.docx" `
#       -Edits drafts/acme.edits.json -Out "drafts/Your Name - Resume - Acme DRAFT.docx" `
#       -Changes drafts/acme.changes.md
#
# Edits JSON: { "edits": [ { "match": "text the paragraph starts with", "label": "bold lead-in (optional)",
#                            "body": "new text", "why": "reason" } ] }
# The source file is never modified. Each match must hit exactly one paragraph, or nothing is written. Only matched
# paragraphs change (bold label run + plain body run, keeping the paragraph's numbering and style); every other part of
# the file is kept as is. Keep this file ASCII-only (Windows PowerShell 5.1 reads scripts as ANSI).
param(
    [Parameter(Mandatory = $true)][string]$Source,
    [Parameter(Mandatory = $true)][string]$Edits,
    [Parameter(Mandatory = $true)][string]$Out,
    [string]$Changes
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$utf8 = New-Object System.Text.UTF8Encoding($false)
$cwd = (Get-Location).Path
if (-not [System.IO.Path]::IsPathRooted($Out)) { $Out = Join-Path $cwd $Out }
if ($Changes -and -not [System.IO.Path]::IsPathRooted($Changes)) { $Changes = Join-Path $cwd $Changes }
$srcFull = (Resolve-Path -LiteralPath $Source).ProviderPath
if ($srcFull -eq $Out) { throw 'Refusing to write over the source file.' }
$editList = @((Get-Content -LiteralPath $Edits -Raw -Encoding UTF8 | ConvertFrom-Json).edits)
if ($editList.Count -eq 0) { throw 'The edits file has no edits.' }

function Get-Plain([string]$p) {
    $t = $p -replace '<w:delText[^>]*>.*?</w:delText>', '' -replace '<w:instrText[^>]*>.*?</w:instrText>', ''
    $t = $t -replace '<w:tab[^>]*/>', ' ' -replace '<w:br[^>]*/>', ' ' -replace '<[^>]+>', ''
    return ([System.Net.WebUtility]::HtmlDecode($t) -replace '\s+', ' ').Trim()
}
function Esc([string]$s) { return $s.Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;') }

# Copy first: Word or OneDrive may lock the original.
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Out) | Out-Null
$copied = $false
for ($i = 1; $i -le 5 -and -not $copied; $i++) {
    try { Copy-Item -LiteralPath $srcFull -Destination $Out -Force -ErrorAction Stop; $copied = $true }
    catch { Start-Sleep -Milliseconds (500 * $i) }
}
if (-not $copied) { throw "Could not copy '$Source' (locked). Save and close it in Word, then retry." }

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [System.IO.Compression.ZipFile]::Open($Out, [System.IO.Compression.ZipArchiveMode]::Update)
$ok = $false
try {
    $entry = $zip.GetEntry('word/document.xml')
    if (-not $entry) { throw 'Not a .docx (no word/document.xml).' }
    $reader = New-Object System.IO.StreamReader($entry.Open(), $utf8)
    $xml = $reader.ReadToEnd()
    $reader.Close()

    $paras = @([regex]::Matches($xml, '<w:p(?:\s[^>]*?)?(?<!/)>.*?</w:p>', 'Singleline'))
    $plain = @($paras | ForEach-Object { Get-Plain $_.Value })
    $problems = @()
    $jobs = @()
    $used = @{}
    $n = 0
    foreach ($ed in $editList) {
        $n++
        $m = ("$($ed.match)" -replace '\s+', ' ').Trim()
        if (-not $m) { $problems += "edit $n has no match text"; continue }
        if (-not "$($ed.body)".Trim()) { $problems += "edit $n ('$m') has no body"; continue }
        $hits = @()
        for ($k = 0; $k -lt $paras.Count; $k++) { if ($plain[$k].StartsWith($m, [StringComparison]::Ordinal)) { $hits += $k } }
        if ($hits.Count -ne 1) { $problems += "edit $n match '$m' hit $($hits.Count) paragraphs (need exactly 1)"; continue }
        if ($used.ContainsKey($hits[0])) { $problems += "edit $n and edit $($used[$hits[0]]) hit the same paragraph"; continue }
        $used[$hits[0]] = $n
        $jobs += [pscustomobject]@{ Index = $hits[0]; Edit = $ed; Number = $n }
    }
    if ($problems.Count -gt 0) {
        Write-Host 'PROBLEMS (nothing was written):'
        foreach ($p in $problems) { Write-Host "  - $p" }
        exit 1
    }

    $sb = New-Object System.Text.StringBuilder $xml
    foreach ($j in ($jobs | Sort-Object Index -Descending)) {
        $pm = $paras[$j.Index]
        $head = [regex]::Match($pm.Value, '^(<w:p(?:\s[^>]*?)?(?<!/)>)(<w:pPr>.*?</w:pPr>)?', 'Singleline')
        $runs = ''
        if ("$($j.Edit.label)".Trim()) { $runs += '<w:r><w:rPr><w:b/><w:bCs/></w:rPr><w:t xml:space="preserve">' + (Esc ("$($j.Edit.label.Trim()): ")) + '</w:t></w:r>' }
        $runs += '<w:r><w:t xml:space="preserve">' + (Esc "$($j.Edit.body)".Trim()) + '</w:t></w:r>'
        $newP = $head.Groups[1].Value + $head.Groups[2].Value + $runs + '</w:p>'
        [void]$sb.Remove($pm.Index, $pm.Length)
        [void]$sb.Insert($pm.Index, $newP)
    }
    $newXml = $sb.ToString()
    $check = New-Object System.Xml.XmlDocument
    $check.LoadXml($newXml)   # throws if the edit broke the XML

    $entry.Delete()
    $newEntry = $zip.CreateEntry('word/document.xml', [System.IO.Compression.CompressionLevel]::Optimal)
    $writer = New-Object System.IO.StreamWriter($newEntry.Open(), $utf8)
    $writer.Write($newXml)
    $writer.Close()
    $ok = $true
}
finally {
    $zip.Dispose()
    if (-not $ok -and (Test-Path -LiteralPath $Out)) { Remove-Item -LiteralPath $Out -Force -ErrorAction SilentlyContinue }
}

if ($Changes) {
    $md = New-Object System.Text.StringBuilder
    [void]$md.AppendLine('# Resume draft: changes')
    [void]$md.AppendLine('')
    [void]$md.AppendLine("Source (untouched): ``$(Split-Path -Leaf $srcFull)``. Draft: ``$(Split-Path -Leaf $Out)``. $($jobs.Count) paragraphs changed; everything else is identical.")
    [void]$md.AppendLine('')
    foreach ($j in ($jobs | Sort-Object Number)) {
        $before = $plain[$j.Index]
        $after = "$($j.Edit.body)".Trim()
        if ("$($j.Edit.label)".Trim()) { $after = "$($j.Edit.label.Trim()): $after" }
        [void]$md.AppendLine("## $($j.Number). $(($before -split ':')[0])")
        [void]$md.AppendLine('')
        [void]$md.AppendLine("**Before:** $before")
        [void]$md.AppendLine('')
        [void]$md.AppendLine("**After:** $after")
        [void]$md.AppendLine('')
        if ("$($j.Edit.why)".Trim()) { [void]$md.AppendLine("**Why:** $($j.Edit.why)"); [void]$md.AppendLine('') }
    }
    [System.IO.File]::WriteAllText($Changes, $md.ToString(), $utf8)
}
Write-Host "Edited $($jobs.Count) paragraphs: $Out"
if ($Changes) { Write-Host "Change list: $Changes" }
