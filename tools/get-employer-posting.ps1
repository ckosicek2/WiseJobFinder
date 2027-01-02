# Fetches the full text of ONE posting that tools/scan-employers.ps1 found, straight from the employer's public job feed
# (Greenhouse, Lever, Ashby or SmartRecruiters; for the other systems, the public job page), and saves it as a job file with the posting URL on the first line.
# It reads only the public posting; nothing about you is sent.
#
#   powershell -NoProfile -File tools/get-employer-posting.ps1 -Key gh-newsweek-4734141006 -Out jobs/newsweek-director-of-program-management-2026-12-16.md
#   (the key is the "key" field of cache/employers/candidates-<date>.json: <ats>-<board>-<id>; an optional -Candidates file may be given)
#
# Output: the job file, plus one line on screen: characters saved and any pay text found. Keep this file ASCII-only.
param(
    [Parameter(Mandatory = $true)][string]$Key,
    [Parameter(Mandatory = $true)][string]$Out,
    [string]$Candidates = '',
    [string]$Root
)

$ErrorActionPreference = 'Stop'
if (-not $Root) { $Root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath }
if (-not $Candidates) {
    $latest = Get-ChildItem -LiteralPath (Join-Path $Root 'cache/employers') -Filter 'candidates-*.json' | Sort-Object Name | Select-Object -Last 1
    if (-not $latest) { throw 'No candidates file found in cache/employers.' }
    $Candidates = $latest.FullName
}
$all = Get-Content -LiteralPath $Candidates -Raw -Encoding UTF8 | ConvertFrom-Json
$c = $all | Where-Object { $_.key -eq $Key } | Select-Object -First 1
if (-not $c) { throw "Key not found in $Candidates : $Key" }

# the { } block that follows a key in a page's own script, cut out by counting braces outside quotes
function Get-PageBlock([string]$t, [string]$marker) {
    $p = $t.IndexOf($marker); if ($p -lt 0) { return '' }
    $p = $t.IndexOf('{', $p + $marker.Length); if ($p -lt 0) { return '' }
    $depth = 0
    foreach ($m in [regex]::Matches($t.Substring($p), '"(?:[^"\\]|\\.)*"|[{}]')) {
        if ($m.Value -eq '{') { $depth++ } elseif ($m.Value -eq '}') { $depth--; if ($depth -eq 0) { return $t.Substring($p, $m.Index + 1) } }
    }
    return ''
}

function ConvertTo-PlainText([string]$html) {
    if (-not $html) { return '' }
    $t = [System.Net.WebUtility]::HtmlDecode($html)
    $t = [regex]::Replace($t, '(?i)<\s*(br|/p|/div|/h\d|/ul|/ol|/tr)\s*/?>', "`n")
    $t = [regex]::Replace($t, '(?i)<\s*li[^>]*>', "`n- ")
    $t = [regex]::Replace($t, '<[^>]+>', '')
    $t = [System.Net.WebUtility]::HtmlDecode($t)
    $t = [regex]::Replace($t, "[ `t]+", ' ')
    $t = [regex]::Replace($t, "\n\s*\n\s*\n+", "`n`n")
    return $t.Trim()
}

$board = $c.board
$id = $Key.Substring($Key.IndexOf('-' + $board + '-') + $board.Length + 2)
$ats = $c.ats
$body = ''
$pay = ''
$headers = @{ 'User-Agent' = 'job-search-board-reader/1.0' }

switch ($ats) {
    'greenhouse' {
        $r = Invoke-RestMethod -Uri "https://boards-api.greenhouse.io/v1/boards/$board/jobs/$id`?pay_transparency=true" -Headers $headers -TimeoutSec 60
        $body = ConvertTo-PlainText $r.content
        if ($r.pay_input_ranges) {
            $pay = ($r.pay_input_ranges | ForEach-Object { "{0} {1:N0} - {2:N0} {3}" -f $_.title, ($_.min_cents / 100), ($_.max_cents / 100), $_.currency_type }) -join '; '
        }
    }
    'lever' {
        $r = Invoke-RestMethod -Uri "https://api.lever.co/v0/postings/$board/$id" -Headers $headers -TimeoutSec 60
        $parts = @($r.descriptionPlain)
        foreach ($l in $r.lists) { $parts += ($l.text); $parts += (ConvertTo-PlainText $l.content) }
        $parts += $r.additionalPlain
        $body = ($parts | Where-Object { $_ }) -join "`n`n"
        if ($r.salaryRange) { $pay = "{0} - {1} {2} {3}" -f $r.salaryRange.min, $r.salaryRange.max, $r.salaryRange.currency, $r.salaryRange.interval }
    }
    'ashby' {
        $r = Invoke-RestMethod -Uri "https://api.ashbyhq.com/posting-api/job-board/$board`?includeCompensation=true" -Headers $headers -TimeoutSec 60
        $j = $r.jobs | Where-Object { $_.id -eq $id } | Select-Object -First 1
        if (-not $j) { throw "Posting $id not found on the Ashby board $board (it may have closed)." }
        $body = $j.descriptionPlain
        if ($j.compensation -and $j.compensation.compensationTierSummary) { $pay = $j.compensation.compensationTierSummary }
    }
    'smartrecruiters' {
        $r = Invoke-RestMethod -Uri "https://api.smartrecruiters.com/v1/companies/$board/postings/$id" -Headers $headers -TimeoutSec 60
        $secs = @()
        foreach ($p in $r.jobAd.sections.PSObject.Properties) { if ($p.Value.text) { $secs += ("## " + $p.Value.title + "`n" + (ConvertTo-PlainText $p.Value.text)) } }
        $body = $secs -join "`n`n"
    }
    'workday' {
        if ($c.url -notmatch '^https://([a-z0-9_-]+\.wd\d+\.myworkdayjobs\.com/[^/]+|wd\d+\.myworkdaysite\.com/recruiting/[^/]+/[^/]+)/job/') { throw "Not a Workday job page: $($c.url)" }
        $wc = New-Object System.Net.WebClient
        $wc.Encoding = [System.Text.Encoding]::UTF8
        $wc.Headers['User-Agent'] = $headers['User-Agent']
        $wc.Headers['Accept'] = 'text/html'
        $page = $wc.DownloadString($c.url)
        $ld = [regex]::Match($page, '(?is)<script[^>]*application/ld\+json[^>]*>(.*?)</script>')
        if (-not $ld.Success) { throw "Posting $id is no longer on the Workday page (it may have closed)." }
        $j = $ld.Groups[1].Value | ConvertFrom-Json
        $body = ConvertTo-PlainText $j.description
    }
    { @('phenom', 'successfactors', 'radancy') -contains $_ } {
        if ($board -notmatch '^[a-z0-9.-]+$' -or -not ([string]$c.url).StartsWith("https://$board/", [StringComparison]::OrdinalIgnoreCase) -or $c.url -notmatch '/job/') { throw "Not a job page on $board : $($c.url)" }
        $wc = New-Object System.Net.WebClient
        $wc.Encoding = [System.Text.Encoding]::UTF8
        $wc.Headers['User-Agent'] = $headers['User-Agent']
        $wc.Headers['Accept'] = 'text/html'
        $page = $wc.DownloadString($c.url)
        $html = ''
        if ($ats -ne 'successfactors') {
            foreach ($m in [regex]::Matches($page, '(?is)<script[^>]*application/ld\+json[^>]*>(.*?)</script>')) {
                try { $j = [regex]::Replace($m.Groups[1].Value, '[\x00-\x1f]', ' ') | ConvertFrom-Json; if ($j.'@type' -eq 'JobPosting') { $html = [string]$j.description; break } } catch { }
            }
            if (-not $html) { $b = Get-PageBlock $page '"jobDetail":'; if ($b) { try { $html = [string]($b | ConvertFrom-Json).data.job.description } catch { } } }
        } else {
            $p0 = $page.IndexOf('itemprop="description"')
            if ($p0 -ge 0) {
                $p1 = $page.IndexOf('id="footer', $p0); if ($p1 -lt 0) { $p1 = $page.Length }
                $html = [regex]::Replace('<' + $page.Substring($p0, $p1 - $p0), '(?is)<(script|style)[^>]*>.*?</\1>', ' ')
            }
        }
        if (-not $html) { throw "Posting $id is no longer on the page (it may have closed)." }
        $body = ConvertTo-PlainText ([regex]::Replace($html, '<[^<>]*$', ''))
    }
    default { throw "ATS not supported by this helper: $ats" }
}

if (-not $pay) {
    $m = [regex]::Match($body, '\$\s?\d{2,3}(,\d{3})?(\.\d+)?\s?[kK]?\s*(-|to|and|\u2013|\u2014)\s*\$?\s?\d{2,3}(,\d{3})?(\.\d+)?\s?[kK]?')
    if ($m.Success) { $pay = $m.Value }
}

$lines = @()
$lines += $c.url
$lines += ''
$lines += "# $($c.title)"
$lines += "Company: $($c.company)"
$lines += "Location: $($c.location)"
$lines += "Posted: $($c.posted)"
$lines += "Source: Employer board ($ats)"
$lines += "Pay: " + $(if ($pay) { $pay } else { 'not shown' })
$lines += ''
$lines += $body
$text = ($lines -join "`n")
$outPath = if ([System.IO.Path]::IsPathRooted($Out)) { $Out } else { Join-Path $Root $Out }
[System.IO.File]::WriteAllText($outPath, $text, (New-Object System.Text.UTF8Encoding($false)))
"Saved {0} ({1} characters). Pay: {2}" -f $Out, $text.Length, $(if ($pay) { $pay } else { 'not shown' })
