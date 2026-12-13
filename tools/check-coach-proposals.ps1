# Checks the resume coach's proposals before the candidate sees them.
#
#   powershell -NoProfile -File tools/check-coach-proposals.ps1
#   powershell -NoProfile -File tools/check-coach-proposals.ps1 -Lane ic -Proposals drafts/coach/proposals-ic.json -Answers drafts/coach/answers.json
#
# Rejects (PROBLEMS, exit 1) any number in a proposed bullet or summary that is not in the original bullet or in the
# candidate's own answers, any bullet id that is not in the bank, and a bullet that is far too long. Warns (does not fail)
# about weak wording, about ownership verbs the original and the answers do not use, and (with -Lane ic) about a named tool or
# technical term the original has that the proposal drops, so the skill can ask the candidate. Lane is leadership or ic.
# Keep this file ASCII-only (Windows PowerShell 5.1 reads scripts as ANSI).
param(
    [string]$Lane = 'leadership',
    [string]$Proposals = 'drafts/coach/proposals.json',
    [string]$Answers = 'drafts/coach/answers.json',
    [string]$Bank = 'resume-bank/bank.json',
    [string]$Root
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
if (-not $Root) { $Root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath }
function Read-Json([string]$rel) { return (Get-Content -LiteralPath (Join-Path $Root $rel) -Raw -Encoding UTF8 | ConvertFrom-Json) }
function Get-Nums([string]$s) {
    return @([regex]::Matches("$s", '\d[\d,\.]*') | ForEach-Object { $_.Value.TrimEnd('.', ',') } | Where-Object { $_ } | Sort-Object -Unique)
}
function Get-Words([string]$s) { return @([regex]::Matches("$s".ToLower(), '[a-z]+') | ForEach-Object { $_.Value }) }

$prop = Read-Json $Proposals
$bankObj = Read-Json $Bank
$ans = $null
if (Test-Path -LiteralPath (Join-Path $Root $Answers)) { $ans = Read-Json $Answers }

$byId = @{}
foreach ($blk in @($bankObj.blocks)) { foreach ($b in @($blk.bullets)) { $byId["$($b.id)"] = $b } }
$ansBy = @{}
$allAns = ''
if ($ans) {
    foreach ($a in @($ans.answers)) { $k = "$($a.id)"; $ansBy[$k] = "$($ansBy[$k]) $($a.a)"; $allAns = "$allAns $($a.a)" }
    foreach ($nb in @($ans.new_bullets)) { $allAns = "$allAns $($nb.label) $($nb.body)" }
}

$problems = @()
$warns = @()
$weak = @('responsible for', 'worked on', 'helped', 'assisted', 'participated in', 'involved in', 'duties included', 'tasked with')
$strong = @('led', 'architected', 'owned', 'drove', 'spearheaded', 'pioneered', 'directed', 'engineered', 'founded', 'launched', 'established', 'transformed')

function Test-Text([string]$where, [string]$text, [string]$allowedText, [string]$sourceText) {
    $nums = @(Get-Nums $text)
    $okNums = @{}
    foreach ($n in @(Get-Nums $allowedText)) { $okNums[$n] = $true }
    foreach ($n in $nums) { if (-not $okNums.ContainsKey($n)) { $script:problems += "$where introduces the number '$n', which is not in the original or the candidate's answers." } }
    $wc = @(Get-Words $text).Count
    if ($wc -gt 40) { $script:problems += "$where is $wc words; keep a bullet to about 30 (40 at the very most)." }
    $low = $text.ToLower()
    foreach ($w in $weak) { if ($low -match ('\b' + [regex]::Escape($w) + '\b')) { $script:warns += "$where uses weak wording ('$w')." } }
    $srcWords = @(Get-Words $sourceText)
    foreach ($sv in $strong) {
        if ((@(Get-Words $text) -contains $sv) -and ($srcWords -notcontains $sv)) { $script:warns += "$where uses the ownership verb '$sv', which neither the original nor the answers use: ask the candidate to confirm." }
    }
}

foreach ($p in @($prop.bullets)) {
    $id = "$($p.id)"
    if (-not $byId.ContainsKey($id)) { $problems += "bullet id '$id' is not in the bank."; continue }
    $b = $byId[$id]
    $orig = "$($b.label) $($b.body)"
    foreach ($vp in @($b.variants.PSObject.Properties)) { $orig = "$orig $($vp.Value.label) $($vp.Value.body)" }
    $mine = "$($ansBy[$id])"
    Test-Text "bullet $id" "$($p.label) $($p.body)" "$orig $mine" "$orig $mine"
    if ($Lane -eq 'ic') {
        # An IC bullet keeps its named tools: warn when the original names one that the proposal no longer mentions.
        $mineText = "$($p.label) $($p.body)"
        $origOnly = "$($b.label) $($b.body)"
        $toolRx = '(?:\b[A-Z]{2,}[a-z0-9]*\b|\b[A-Z][a-z]+[A-Z][A-Za-z0-9]*\b|(?<=[a-z,] )[A-Z][A-Za-z0-9\.\+#]+)'
        foreach ($m in [regex]::Matches($origOnly, $toolRx)) {
            $tok = $m.Value.TrimEnd('.')
            if ($tok.Length -ge 2 -and $mineText.IndexOf($tok, [System.StringComparison]::OrdinalIgnoreCase) -lt 0) { $warns += "bullet $id (IC lane): the original names '$tok' and the proposal drops it; keep named tools." }
        }
    }
}
foreach ($nb in @($prop.new_bullets)) {
    Test-Text "new bullet in $($nb.block)" "$($nb.label) $($nb.body)" $allAns $allAns
}
if ($prop.summary -and "$($prop.summary.body)".Trim()) {
    $srcText = ''
    foreach ($sid in @($prop.summary.sources)) { if ($byId.ContainsKey("$sid")) { $srcText = "$srcText $($byId["$sid"].label) $($byId["$sid"].body)" } else { $problems += "summary source '$sid' is not in the bank." } }
    foreach ($sp in @($bankObj.summaries.PSObject.Properties)) { $srcText = "$srcText $($sp.Value)" }
    Test-Text 'the summary' "$($prop.summary.body)" "$srcText $allAns" "$srcText $allAns"
}

foreach ($w in $warns) { Write-Host "WARN  $w" }
if ($problems.Count -gt 0) {
    Write-Host ''
    foreach ($p in $problems) { Write-Host "PROBLEMS  $p" }
    exit 1
}
Write-Host ("OK  {0} bullet proposals, {1} new bullets, {2} warnings" -f @($prop.bullets).Count, @($prop.new_bullets).Count, $warns.Count)
