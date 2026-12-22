# Fact check for written drafts (cover letters, answers, interview notes, outreach notes).
# Every number in a draft must already exist in the bullet bank, the resume text or the review of the same job; a draft that
# introduces a figure the candidate never supplied is reported. It also lists tool or employer names that appear in the draft
# but nowhere in the sources, as warnings to read. Deterministic, read-only, no network. The idea (a code check behind a model
# that is told never to fabricate) follows the career-ops project's CV fact check; this is an independent implementation.
# Keep this file ASCII-only (Windows PowerShell 5.1 reads scripts as ANSI).
#
#   powershell -NoProfile -File tools/check-draft-facts.ps1 -Draft applications/<slug>.md [-Review reports/<slug>.review.json] [-Resume cache/resume.md] [-Extra file ...]
#
# Exit code 0 when every number is supported, 1 when at least one number is not. The words after "Facts used" are not checked.
param(
    [Parameter(Mandatory = $true)][string]$Draft,
    [string]$Review,
    [string]$Resume,
    [string[]]$Extra,
    [string]$Root
)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
if (-not $Root) { $Root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath }
function Full([string]$p) { if ([System.IO.Path]::IsPathRooted($p)) { return $p } return (Join-Path $Root $p) }
function ReadAll([string]$p) { $f = Full $p; if (-not (Test-Path -LiteralPath $f)) { return '' } return [System.IO.File]::ReadAllText($f, [System.Text.Encoding]::UTF8) }

$draftText = ReadAll $Draft
if (-not $draftText) { Write-Host "Cannot read the draft: $Draft"; exit 2 }
# ignore the audit section and the questions section: they quote facts and ask about unknown ones
$cut = [regex]::Match($draftText, '(?im)^##\s+(Facts used|Questions for the user|Confirm yourself)')
$body = if ($cut.Success) { $draftText.Substring(0, $cut.Index) } else { $draftText }
# the header line carries the score and the date: drop it
$body = [regex]::Replace($body, '(?im)^(DRAFT ONLY|Job:).*$', '')

$sources = New-Object System.Text.StringBuilder
[void]$sources.AppendLine((ReadAll 'resume-bank/bank.json'))
if ($Resume) { [void]$sources.AppendLine((ReadAll $Resume)) } else { [void]$sources.AppendLine((ReadAll 'cache/resume.md')) }
if ($Review) { [void]$sources.AppendLine((ReadAll $Review)) }
foreach ($x in @($Extra)) { if ($x) { [void]$sources.AppendLine((ReadAll $x)) } }
$src = $sources.ToString()

function Get-Figures([string]$t) {
    $out = New-Object System.Collections.ArrayList
    foreach ($m in [regex]::Matches($t, '\$?\d[\d,]*(\.\d+)?\s*(%|x|X|k|K|MM|M|B|\+)?')) {
        $v = $m.Value.Trim()
        $digits = ($v -replace '[^\d.]', '')
        if ($digits -eq '' ) { continue }
        [void]$out.Add([pscustomobject]@{ raw = $v; key = (($v -replace '[\s,$+]', '').ToLower()); bare = ($digits.TrimEnd('.')) })
    }
    return , $out
}
$srcFigs = Get-Figures $src
$srcKeys = @{}; $srcBare = @{}
foreach ($f in $srcFigs) { $srcKeys[$f.key] = $true; $srcBare[$f.bare] = $true }

$unsupported = New-Object System.Collections.ArrayList
$seen = @{}
foreach ($f in (Get-Figures $body)) {
    if ($seen.ContainsKey($f.key)) { continue }
    $seen[$f.key] = $true
    # years such as 2026 and small list numbers are not claims
    if ($f.bare -match '^(19|20)\d\d$') { continue }
    if ($f.bare -match '^\d$' -and $f.key -notmatch '[%xkmb+]') { continue }
    if ($srcKeys.ContainsKey($f.key) -or $srcBare.ContainsKey($f.bare)) { continue }
    [void]$unsupported.Add($f.raw)
}

# warn on capitalised tool-like words in the draft that appear nowhere in the sources
$srcLower = $src.ToLower()
$warn = New-Object System.Collections.ArrayList
$common = @('i','the','this','that','and','for','with','your','you','my','we','our','dear','best','thank','sincerely','regards','hello','hi','question','answer','source','draft','job','lane','score','why','what','how','describe','salary','notice','work','questions','cover','letter','answers','outreach','note','facts','used','confirm','posting','bank','resume','open','leave','blank','write','attestation','items','none','yes','no')
# The candidate's own name (config/kit.config.json candidate_name) is not a claim to check.
$kcPath = Join-Path $Root 'config/kit.config.json'
if (Test-Path -LiteralPath $kcPath) { $cn = "$((Get-Content -LiteralPath $kcPath -Raw -Encoding UTF8 | ConvertFrom-Json).candidate_name)"; if ($cn) { $common += @($cn.ToLower() -split '[^a-z]+' | Where-Object { $_ }) } }
foreach ($m in [regex]::Matches($body, '\b[A-Z][A-Za-z0-9]{3,}(?:[A-Z][a-z0-9]+)*\b')) {
    $w = $m.Value
    $lw = $w.ToLower()
    if ($common -contains $lw) { continue }
    if ($srcLower.Contains($lw)) { continue }
    if ($warn -notcontains $w) { [void]$warn.Add($w) }
}
$warn = @($warn | Select-Object -First 25)

if ($unsupported.Count -eq 0) { Write-Host 'FACTS OK: every number in the draft appears in the bank, the resume or the review.' } else {
    Write-Host ("FACTS FAIL: {0} number(s) in the draft appear nowhere in the bullet bank, the resume text or the review:" -f $unsupported.Count)
    foreach ($u in $unsupported) { Write-Host "  $u" }
}
if ($warn.Count -gt 0) { Write-Host ("Check these words (capitalised, not found in the sources; most are the company or role names from the posting): " + ($warn -join ', ')) }
if ($unsupported.Count -gt 0) { exit 1 } else { exit 0 }
