# Reads employers' own public job-board APIs (Greenhouse, Lever, Ashby, SmartRecruiters, Workable; career sites on request) for the boards in
# cache/employers/registry.json (built by tools/update-employer-registry.ps1) and keeps only senior leadership and
# platform, delivery and program roles that match your filters, in your chosen locations or remote in the United States.
# Keep this file ASCII-only.
#
#   powershell -NoProfile -File tools/scan-employers.ps1 -Max 1500                 # one rotating batch (what the scheduler runs)
#   powershell -NoProfile -File tools/scan-employers.ps1 -Max 120 -Concurrency 6   # small test
#   powershell -NoProfile -File tools/scan-employers.ps1 -Board vercel -Ats greenhouse
#   powershell -NoProfile -File tools/scan-employers.ps1 -DryRun                   # show what would be scanned, no network call
#
# Rotation: boards never scanned first; then boards whose last scan found a fit and are 2+ days old; then the rest, oldest scan
# first. A board is skipped for 7 days after 3 consecutive failures. State: cache/employers/scan-state.json.
# Filters: config/employer-scan.json (built-in defaults are used if it is missing).
# Output: cache/employers/candidates-YYYY-MM-DD.json (merged with any earlier file of the same day, deduped on url) and
# routines/employer-candidates.tsv ("key|title|company", the shape tools/check-lead-duplicates.ps1 reads; overwritten each run).
# Safety: every response is untrusted data. Only title, location, url, date and id fields are read; nothing is executed or followed.
# Requests carry only the board id in the URL and the User-Agent 'job-search-board-reader/1.0'. Nothing about the user is sent.
# Workday (-Ats workday, never in the default list, so run it as its own call): there is no open job feed, so this reads the job list each career
# site publishes for search engines (the siteMap.xml named in its robots.txt; a site that is not named there, or is disallowed, is skipped).
# The list is newest first and often stops at 100 jobs, so visit each board every few days. Titles and places come from the job's address;
# a job whose title fits is then opened once to read its exact title, posting date, place and remote flag. No hidden search API is called.
#   powershell -NoProfile -File tools/scan-employers.ps1 -Ats workday -Max 1200    # one third of the Workday boards, run nightly
# Phenom and SuccessFactors (-Ats phenom,successfactors, also never in the default list): read the same way, from the site map on the employer's own
# career site (named in robots.txt for Phenom, at /sitemap.xml for SuccessFactors) and only where robots.txt allows it. Their lists are not in date
# order, so every fitting title is opened (up to 130 a board) and the date on the page decides.
#   powershell -NoProfile -File tools/scan-employers.ps1 -Ats phenom,successfactors,radancy -Max 1000
# Radancy is read the same way. The registry has no Radancy sites: add the ones you want to config/extra-employers.json (any system above works there too).
# Employers in that file are read on every run that names their system.
# Oracle is left out on purpose: its career sites publish no job list, only the internal address their own pages call.
# Registry data (CC BY 4.0, career-ops-hq/career-ops) is credited in cache/employers/NOTICE.txt and in docs/EMPLOYER_SCAN.md.
param(
    [int]$Max = 1500,
    [string[]]$Ats = @('greenhouse', 'lever', 'ashby', 'smartrecruiters', 'workable'),
    [string]$Board,
    [int]$Concurrency = 8,
    [int]$DelayMs = 150,
    [int]$Days = 14,
    [switch]$DryRun,
    [string]$Root
)
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
if (-not $Root) { $Root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath }
# powershell -File passes -Ats a,b as one string; split it
$Ats = @($Ats | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim().ToLowerInvariant() } | Where-Object { $_ })
$utf8 = New-Object System.Text.UTF8Encoding($false)
$clock = [System.Diagnostics.Stopwatch]::StartNew()
$today = (Get-Date).ToString('yyyy-MM-dd')
$chunkSize = 150

# ---- config (defaults are the same as config/employer-scan.json) ----
$cfg = @{
    skip_boards = @()   # boards never to read, such as one you do not want read
    title_seniority = @('director', 'head of', 'vice president', '\bvp\b', '\bsvp\b', '\bavp\b', 'chief of staff', 'principal')
    title_domain = @('transformation', 'change management', 'operating model', 'organi[sz]ation(al)? effectiveness', 'organi[sz]ation(al)? design', 'enterprise agility', 'agile', 'ways of working', 'program', 'portfolio', '\bpmo\b', 'delivery', 'enablement', 'adoption', '\bai strategy', '\bai enablement', '\bai adoption', '\bai transformation', 'governance', 'continuous improvement', 'strategy (and|&) operations', 'business operations')
    title_ic = @('technical program manager', 'program manager.*ai', 'ai.*program manager')
    title_exclude = @('\bintern\b', 'internship', 'new grad', 'co-op', 'apprentice', 'software engineer', 'software developer', '\bdeveloper\b', 'front.?end', 'back.?end', 'full.?stack', 'devops engineer', 'data scientist', 'machine learning engineer', 'research scientist', 'designer', 'copywriter', 'recruiter', 'account executive', 'sales development', '\bsdr\b', '\bbdr\b', 'customer support', '\bnurse\b', '\bdriver\b', 'technician', 'mechanic', 'warehouse', 'cashier', 'attorney', 'paralegal')
    title_exclude_override = @('director', 'head of', 'vice president', '\bvp\b', 'chief', 'principal')
    exclude_ignore_phrases = @('developer experience', 'developer productivity', 'developer platform')
    locations_local = @()
    remote_words = @('\bremote\b', 'work from home', 'telecommut', '\bwfh\b')
    us_words = @('united states', '\busa\b', '\bu\.s\b', '\bus\b', 'north america', '\bamericas\b', 'nationwide')
    non_us_words = @('canada', 'canadian', 'ontario', 'quebec', 'british columbia', 'alberta', 'toronto', 'vancouver', 'montreal', '\buk\b', 'united kingdom', 'england', 'scotland', 'wales', 'ireland', 'london', 'dublin', 'emea', 'apac', 'latam', 'latin america', '\beu\b', 'europe', 'asia', 'middle east', 'africa', 'india', 'germany', 'france', 'spain', 'italy', 'netherlands', 'poland', 'australia', 'singapore', 'japan', 'china', 'brazil', '(?<!new )mexico', 'philippines')
}
$cfgFile = Join-Path $Root 'config\employer-scan.json'
if (Test-Path -LiteralPath $cfgFile) {
    try {
        $cfgIn = [System.IO.File]::ReadAllText($cfgFile, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        foreach ($k in @($cfg.Keys)) {
            $p = $cfgIn.PSObject.Properties[$k]
            if ($p -and $null -ne $p.Value) { $cfg[$k] = @($p.Value | ForEach-Object { [string]$_ }) }
        }
    } catch { Write-Host "Could not read config/employer-scan.json ($($_.Exception.Message)); using built-in defaults." }
} else { Write-Host 'config/employer-scan.json not found; using built-in defaults.' }

# ---- registry and state ----
$regFile = Join-Path $Root 'cache\employers\registry.json'
if (-not (Test-Path -LiteralPath $regFile)) { Write-Host 'No registry. Run tools/update-employer-registry.ps1 first.'; exit 2 }
$regParsed = ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText($regFile, [System.Text.Encoding]::UTF8))
$registry = @($regParsed)
if (@($cfg.skip_boards).Count -gt 0) { $registry = @($registry | Where-Object { @($cfg.skip_boards) -notcontains $_.board }) }
# employers the registry does not list, added by hand; they are read on every run that names their system
$extraKeys = @{}
$extraFile = Join-Path $Root 'config\extra-employers.json'
if (Test-Path -LiteralPath $extraFile) {
    $exIn = ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText($extraFile, [System.Text.Encoding]::UTF8))
    $known = @{}; foreach ($r in $registry) { $known["$($r.ats)|$($r.region)|$($r.board)"] = $true }
    foreach ($e in @($exIn)) { $ek = "$($e.ats)|$($e.region)|$($e.board)"; $extraKeys[$ek] = $true; if (-not $known.ContainsKey($ek) -and @($cfg.skip_boards) -notcontains $e.board) { $registry += $e } }
}
$stateFile = Join-Path $Root 'cache\employers\scan-state.json'
$state = @{}
if (Test-Path -LiteralPath $stateFile) {
    try {
        $stIn = ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText($stateFile, [System.Text.Encoding]::UTF8))
        foreach ($pr in $stIn.PSObject.Properties) {
            $v = $pr.Value
            $state[$pr.Name] = @{ last_scanned = [string]$v.last_scanned; jobs_total = [int]$v.jobs_total; fit_count = [int]$v.fit_count; last_status = [string]$v.last_status; fails = [int]$v.fails }
        }
    } catch { Write-Host "Could not read scan-state.json ($($_.Exception.Message)); starting fresh."; $state = @{} }
}
function Save-State {
    $o = [ordered]@{}
    foreach ($k in ($state.Keys | Sort-Object)) { $o[$k] = $state[$k] }
    [System.IO.File]::WriteAllText($stateFile, (ConvertTo-Json -InputObject $o -Depth 4 -Compress), $utf8)
}

# ---- choose the batch ----
$todayDate = [datetime]::ParseExact($today, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
function Get-AgeDays([string]$d) {
    if (-not $d) { return 9999 }
    try { return [int]($todayDate - [datetime]::ParseExact($d, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)).TotalDays } catch { return 9999 }
}
$batch = @()
if ($Board) {
    $batch = @($registry | Where-Object { $Ats -contains $_.ats -and $_.board -ieq $Board })
    if ($batch.Count -eq 0) { Write-Host "Board '$Board' not found in the registry for ATS: $($Ats -join ', ')."; exit 2 }
} else {
    $g0 = New-Object System.Collections.ArrayList
    $g1 = New-Object System.Collections.ArrayList
    $g2 = New-Object System.Collections.ArrayList
    $g3 = New-Object System.Collections.ArrayList
    $skipped = 0
    foreach ($r in $registry) {
        if ($Ats -notcontains $r.ats) { continue }
        $k = "$($r.ats)|$($r.region)|$($r.board)"
        if ($extraKeys.ContainsKey($k)) { [void]$g0.Add($r); continue }
        if (-not $state.ContainsKey($k)) { [void]$g1.Add($r); continue }
        $s = $state[$k]
        $age = Get-AgeDays $s.last_scanned
        if ($s.fails -ge 3 -and $age -lt 7) { $skipped++; continue }
        if ($s.fit_count -gt 0 -and $age -ge 2) { [void]$g2.Add([pscustomobject]@{ r = $r; ls = $s.last_scanned }) }
        else { [void]$g3.Add([pscustomobject]@{ r = $r; ls = $s.last_scanned }) }
    }
    $ordered = New-Object System.Collections.ArrayList
    foreach ($r in $g0) { [void]$ordered.Add($r) }
    foreach ($r in $g1) { [void]$ordered.Add($r) }
    foreach ($x in ($g2 | Sort-Object ls)) { [void]$ordered.Add($x.r) }
    foreach ($x in ($g3 | Sort-Object ls)) { [void]$ordered.Add($x.r) }
    $batch = @($ordered | Select-Object -First $Max)
    Write-Host ("Registry boards in scope: {0}; never scanned: {1}; fit boards due: {2}; others: {3}; skipped after failures: {4}" -f ($g0.Count + $g1.Count + $g2.Count + $g3.Count + $skipped), $g1.Count, $g2.Count, $g3.Count, $skipped)
}
Write-Host "Batch size: $($batch.Count) board(s) (-Max $Max)."
if ($DryRun) {
    $batch | Group-Object ats | ForEach-Object { Write-Host ("  {0,-16} {1}" -f $_.Name, $_.Count) }
    $batch | Select-Object -First 10 | ForEach-Object { Write-Host ("  would scan {0}/{1} ({2})" -f $_.ats, $_.board, $_.name) }
    Write-Host 'Dry run: no network call made, nothing written.'
    return
}
if ($batch.Count -eq 0) { Write-Host 'Nothing to scan.'; return }

# ---- C# helper: concurrent fetch, parse and filter ----
$cs = @'
using System;
using System.Collections;
using System.Collections.Generic;
using System.Globalization;
using System.Net;
using System.Net.Http;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Script.Serialization;

public class ScanFit {
    public string Title; public string Location; public string Url; public string Posted; public string Id;
}
public class BoardResult {
    public string Status = "ok";   // ok | gone | timeout | throttled | badshape | error
    public int JobsTotal;
    public int Capped;            // fitting titles on a site that has more of them than are opened in one visit
    public List<ScanFit> Fits = new List<ScanFit>();
}
public class ScanFilter {
    Regex sen, dom, ic, excl, exclOver, ignore, chi, rem, us, nonus;
    public int Days;
    static Regex Mk(string[] a) {
        if (a == null || a.Length == 0) return null;
        List<string> p = new List<string>();
        foreach (string s in a) { if (!string.IsNullOrEmpty(s)) p.Add("(?:" + s + ")"); }
        if (p.Count == 0) return null;
        return new Regex(string.Join("|", p.ToArray()), RegexOptions.IgnoreCase | RegexOptions.CultureInvariant, TimeSpan.FromSeconds(2));
    }
    public ScanFilter(string[] seniority, string[] domain, string[] icRe, string[] exclude, string[] excludeOverride, string[] ignorePhrases,
                      string[] localLocations, string[] remote, string[] usWords, string[] nonUsWords, int days) {
        sen = Mk(seniority); dom = Mk(domain); ic = Mk(icRe); excl = Mk(exclude); exclOver = Mk(excludeOverride); ignore = Mk(ignorePhrases);
        chi = Mk(localLocations); rem = Mk(remote); us = Mk(usWords); nonus = Mk(nonUsWords); Days = days;
    }
    static bool M(Regex r, string s) {
        if (r == null) return false;
        try { return r.IsMatch(s); } catch (RegexMatchTimeoutException) { return false; }
    }
    public bool TitleOk(string title) {
        if (string.IsNullOrEmpty(title)) return false;
        bool pass = M(ic, title) || (M(sen, title) && M(dom, title));
        if (!pass) return false;
        string t = title;
        if (ignore != null) { try { t = ignore.Replace(title, " "); } catch (RegexMatchTimeoutException) { t = title; } }
        if (M(excl, t) && !M(exclOver, title)) return false;
        return true;
    }
    // remoteFlag: the board marks the job remote. foreign: the board says the job is outside the US.
    public bool LocationOk(string loc, bool remoteFlag, bool foreign) {
        if (foreign) return false;
        string l = loc == null ? "" : loc;
        if (M(chi, l)) return true;
        bool isRemote = remoteFlag || M(rem, l);
        if (!isRemote) return false;
        if (M(us, l)) return true;
        if (M(nonus, l)) return false;
        return true;
    }
    public bool SaysRemote(string s) { return M(rem, s); }
    public bool SaysUs(string s) { return M(us, s); }
    public bool ClearlyForeign(string loc) { return M(nonus, loc) && !M(us, loc) && !M(chi, loc); }
    public bool DateOk(DateTime? posted) {
        if (!posted.HasValue) return true;
        return posted.Value >= DateTime.UtcNow.AddDays(-Days);
    }
}
public static class BoardScanner {
    static HttpClient client;
    static Dictionary<string, DateTime> nextSlot = new Dictionary<string, DateTime>();
    static object gate = new object();
    static int delayMs = 150;
    static ScanFilter filt;

    class Resp { public int Code; public string Body; public string Err; }

    static void Init() {
        if (client != null) return;
        HttpClientHandler h = new HttpClientHandler();
        h.AutomaticDecompression = DecompressionMethods.GZip | DecompressionMethods.Deflate;
        client = new HttpClient(h);
        client.Timeout = TimeSpan.FromSeconds(20);
        client.MaxResponseContentBufferSize = 40 * 1024 * 1024;
        client.DefaultRequestHeaders.TryAddWithoutValidation("User-Agent", "job-search-board-reader/1.0");
        client.DefaultRequestHeaders.TryAddWithoutValidation("Accept", "application/json");
    }

    static async Task Throttle(string host) {
        TimeSpan wait = TimeSpan.Zero;
        lock (gate) {
            DateTime now = DateTime.UtcNow;
            DateTime slot = now;
            DateTime nxt;
            if (nextSlot.TryGetValue(host, out nxt) && nxt > now) slot = nxt;
            nextSlot[host] = slot.AddMilliseconds(delayMs);
            wait = slot - now;
        }
        if (wait > TimeSpan.Zero) await Task.Delay(wait);
    }

    static async Task<Resp> Fetch(string url, string accept = null, string slotKey = null) {
        Resp r = new Resp();
        string host = slotKey != null ? slotKey : new Uri(url).Host;
        for (int attempt = 0; attempt < 2; attempt++) {
            await Throttle(host);
            try {
                HttpRequestMessage rq = new HttpRequestMessage(HttpMethod.Get, url);
                if (accept != null) rq.Headers.TryAddWithoutValidation("Accept", accept);
                using (HttpResponseMessage m = await client.SendAsync(rq, HttpCompletionOption.ResponseHeadersRead)) {
                    r.Code = (int)m.StatusCode;
                    if (r.Code == 429 || r.Code == 503) {
                        if (attempt == 0) {
                            int secs = 5;
                            try { if (m.Headers.RetryAfter != null && m.Headers.RetryAfter.Delta.HasValue) secs = Math.Min(15, Math.Max(1, (int)m.Headers.RetryAfter.Delta.Value.TotalSeconds)); } catch (Exception) { }
                            await Task.Delay(secs * 1000);
                            continue;
                        }
                        r.Err = "throttled"; return r;
                    }
                    if (!m.IsSuccessStatusCode) { r.Err = (r.Code == 404 || r.Code == 410 || r.Code == 403) ? "gone" : "error"; return r; }
                    long? len = m.Content.Headers.ContentLength;
                    if (len.HasValue && len.Value > 40L * 1024 * 1024) { r.Err = "badshape"; return r; }
                    r.Body = await m.Content.ReadAsStringAsync();
                    return r;
                }
            } catch (TaskCanceledException) { r.Err = "timeout"; return r; }
            catch (OperationCanceledException) { r.Err = "timeout"; return r; }
            catch (Exception) { r.Err = "error"; return r; }
        }
        if (r.Err == null) r.Err = "throttled";
        return r;
    }

    // ---- defensive JSON helpers ----
    static Dictionary<string, object> D(object o) { return o as Dictionary<string, object>; }
    static List<object> L(object o) {
        List<object> res = new List<object>();
        if (o == null || o is string || o is Dictionary<string, object>) return res;
        IEnumerable e = o as IEnumerable;
        if (e == null) return res;
        foreach (object x in e) res.Add(x);
        return res;
    }
    static string S(Dictionary<string, object> d, string k) {
        object v;
        if (d == null || !d.TryGetValue(k, out v) || v == null) return "";
        if (v is Dictionary<string, object> || v is IEnumerable && !(v is string)) return "";
        return Convert.ToString(v, CultureInfo.InvariantCulture);
    }
    static bool B(Dictionary<string, object> d, string k) {
        object v;
        if (d == null || !d.TryGetValue(k, out v) || v == null) return false;
        if (v is bool) return (bool)v;
        string s = Convert.ToString(v, CultureInfo.InvariantCulture);
        return string.Equals(s, "true", StringComparison.OrdinalIgnoreCase);
    }
    static string Clean(string s, int max) {
        if (s == null) return "";
        StringBuilder sb = new StringBuilder();
        foreach (char c in s) { if (c == '|' || c < ' ' || c == (char)127 || c == (char)8232 || c == (char)8233) sb.Append(' '); else sb.Append(c); }
        string t = Regex.Replace(sb.ToString(), "\\s+", " ").Trim();
        if (t.Length > max) t = t.Substring(0, max);
        return t;
    }
    static DateTime? ParseDate(string s) {
        if (string.IsNullOrEmpty(s)) return null;
        DateTime dt;
        if (DateTime.TryParse(s, CultureInfo.InvariantCulture, DateTimeStyles.AdjustToUniversal | DateTimeStyles.AssumeUniversal, out dt)) return dt;
        return null;
    }
    static DateTime? FromEpochMs(string s) {
        long ms;
        if (string.IsNullOrEmpty(s)) return null;
        if (!long.TryParse(s.Split('.')[0], NumberStyles.Integer, CultureInfo.InvariantCulture, out ms)) return null;
        if (ms <= 0) return null;
        try { return new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc).AddMilliseconds(ms); } catch (Exception) { return null; }
    }
    static string LastSeg(string url) {
        if (string.IsNullOrEmpty(url)) return "";
        string u = url; int q = u.IndexOfAny(new char[] { '?', '#' });
        if (q >= 0) u = u.Substring(0, q);
        u = u.TrimEnd('/');
        int i = u.LastIndexOf('/');
        return i >= 0 ? u.Substring(i + 1) : u;
    }
    static void Add(BoardResult br, string title, string loc, bool remoteFlag, bool foreign, DateTime? posted, string url, string id) {
        br.JobsTotal++;
        if (string.IsNullOrEmpty(url) || !url.StartsWith("https://", StringComparison.OrdinalIgnoreCase)) return;
        if (string.IsNullOrEmpty(id)) return;
        if (!filt.TitleOk(title)) return;
        if (!filt.DateOk(posted)) return;
        if (!filt.LocationOk(loc, remoteFlag, foreign)) return;
        ScanFit f = new ScanFit();
        f.Title = Clean(title, 200); f.Location = Clean(loc, 200); f.Url = url.Length > 500 ? "" : url;
        f.Posted = posted.HasValue ? posted.Value.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture) : "";
        f.Id = Clean(id, 80).Replace(' ', '_');
        if (f.Url == "" || f.Id == "") return;
        br.Fits.Add(f);
    }

    // ---- Workday: published job list (sitemap), then the page of each job whose title fits ----
    static Regex wdBoard = new Regex("^[a-z0-9][a-z0-9_-]*/wd[0-9]+/[A-Za-z0-9_-]+$", RegexOptions.IgnoreCase);
    static Regex wdLoc = new Regex("<loc>\\s*([^<\\s]+/job/[^<\\s]+)\\s*</loc>", RegexOptions.IgnoreCase);
    static Regex wdLd = new Regex("<script[^>]*application/ld\\+json[^>]*>(.*?)</script>", RegexOptions.IgnoreCase | RegexOptions.Singleline);
    static Regex wdRemote = new Regex("\\b(fully|100%|permanently) remote\\b|\\bremote (role|position|opportunity|eligible|within the (us|u\\.s\\.|united states))\\b|\\bremote[ -]eligible\\b|\\bor remote\\b|\\bthis (role|position|job) is remote\\b|\\bwork from home (role|position)\\b", RegexOptions.IgnoreCase);
    static Regex wdNotRemote = new Regex("\\b(not|isn't|no|non)[ -]+(a |an |eligible for |currently |fully )*(remote|work from home)\\b", RegexOptions.IgnoreCase);

    // robots.txt must name this site's list and must not disallow it
    // returns the list's address, or null. Some employers publish it on Workday's second host: wdN.myworkdaysite.com/recruiting/<tenant>/<site>/
    static string WdMap(string robots, string site, string mapUrl, string mapUrl2) {
        string named = null; bool star = false; bool inAgents = false;
        foreach (string raw in robots.Split('\n')) {
            string line = raw.Trim(); int c = line.IndexOf(':'); if (c < 0) continue;
            string k = line.Substring(0, c).Trim().ToLowerInvariant(); string v = line.Substring(c + 1).Trim();
            if (k == "sitemap") { if (string.Equals(v, mapUrl, StringComparison.OrdinalIgnoreCase) || (named == null && string.Equals(v, mapUrl2, StringComparison.OrdinalIgnoreCase))) named = v; continue; }
            if (k == "user-agent") { if (!inAgents) star = false; if (v == "*") star = true; inAgents = true; continue; }
            inAgents = false;
            if (k == "disallow" && star && v != "" && ("/" + site + "/").StartsWith(v, StringComparison.OrdinalIgnoreCase)) return null;
        }
        return named;
    }
    // "Director--Change-Management---Operations" -> "Director, Change Management - Operations" (the address drops punctuation)
    static string WdWords(string slug, string triple) {
        string t = Uri.UnescapeDataString(slug).Replace("---", "\u0001").Replace("--", ", ").Replace("-", " ").Replace("\u0001", triple);
        return Regex.Replace(t, "\\s+", " ").Trim();
    }
    static string WdPlace(string slug) {
        string t = WdWords(slug, " - ");
        t = Regex.Replace(t, "^([A-Z]{2}) - (.+)$", "$2, $1");
        return Regex.Replace(t, "^(.*[a-z]) ([A-Z]{2})\\b(.*)$", "$1, $2$3");
    }
    static async Task<BoardResult> ScanWorkday(string board) {
        BoardResult br = new BoardResult();
        if (!wdBoard.IsMatch(board)) { br.Status = "badshape"; return br; }
        string[] p = board.Split('/');
        string origin = "https://" + p[0] + "." + p[1] + ".myworkdayjobs.com";
        string root = origin + "/" + p[2] + "/";
        string slot = "workday-" + p[1].ToLowerInvariant();   // all employers on one Workday data centre share the delay
        Resp rb = await Fetch(origin + "/robots.txt", "text/plain", slot);
        if (rb.Err != null) { br.Status = rb.Err; return br; }
        string map = WdMap(rb.Body == null ? "" : rb.Body, p[2], root + "siteMap.xml", "https://" + p[1] + ".myworkdaysite.com/recruiting/" + p[0] + "/" + p[2] + "/siteMap.xml");
        if (map == null) { br.Status = "notlisted"; return br; }
        root = map.Substring(0, map.Length - "siteMap.xml".Length);
        Resp sm = await Fetch(map, "application/xml", slot);
        if (sm.Err != null) { br.Status = sm.Err; return br; }
        string xml = sm.Body == null ? "" : sm.Body;
        if (xml.IndexOf("<urlset", StringComparison.OrdinalIgnoreCase) < 0) { br.Status = "badshape"; return br; }
        JavaScriptSerializer js = new JavaScriptSerializer(); js.MaxJsonLength = int.MaxValue; js.RecursionLimit = 64;
        int opened = 0, old = 0; HashSet<string> seen = new HashSet<string>();
        foreach (Match m in wdLoc.Matches(xml)) {
            string url = WebUtility.HtmlDecode(m.Groups[1].Value);
            if (!url.StartsWith(root + "job/", StringComparison.OrdinalIgnoreCase) || !seen.Add(url)) continue;
            br.JobsTotal++;
            if (opened >= 25 || old >= 3) continue;
            string[] seg = url.Substring(root.Length + 4).Split('/');
            string last = seg[seg.Length - 1]; int us = last.IndexOf('_'); if (us <= 0) continue;
            string slug = last.Substring(0, us), id = last.Substring(us + 1);
            string title = WdWords(slug, " - ");
            if (!filt.TitleOk(title) && !filt.TitleOk(WdWords(slug, " & "))) continue;
            string place = seg.Length > 1 ? WdPlace(seg[0]) : "";
            if (filt.ClearlyForeign(place)) continue;
            bool remote = false, foreign = false; DateTime? posted = null;
            opened++;
            Resp pg = await Fetch(url, "text/html", slot);
            if (pg.Err == null) {
                Match ld = wdLd.Match(pg.Body == null ? "" : pg.Body);
                if (!ld.Success) continue;   // closed since the list was written
                Dictionary<string, object> j = null;
                try { j = D(js.DeserializeObject(ld.Groups[1].Value)); } catch (Exception) { }
                if (j != null) {
                    string rt = WebUtility.HtmlDecode(S(j, "title")); if (rt != "") title = rt;
                    posted = ParseDate(S(j, "datePosted"));
                    remote = string.Equals(S(j, "jobLocationType"), "TELECOMMUTE", StringComparison.OrdinalIgnoreCase);
                    List<object> spots = new List<object>();
                    if (j.ContainsKey("jobLocation")) { if (D(j["jobLocation"]) != null) spots.Add(j["jobLocation"]); else spots = L(j["jobLocation"]); }
                    StringBuilder sb = new StringBuilder(place); int home = 0, away = 0;
                    foreach (object o in spots) {
                        Dictionary<string, object> lo = D(o); Dictionary<string, object> ad = D(lo != null && lo.ContainsKey("address") ? lo["address"] : null);
                        string country = S(ad, "addressCountry"); string city = WebUtility.HtmlDecode(S(ad, "addressLocality"));
                        if (country == "" || country == "US" || country.StartsWith("United States", StringComparison.OrdinalIgnoreCase)) home++; else away++;
                        if (city != "" && !string.Equals(city, place, StringComparison.OrdinalIgnoreCase)) sb.Append("; ").Append(city);
                    }
                    foreign = away > 0 && home == 0;
                    place = sb.ToString().Trim(' ', ';');
                    string desc = WebUtility.HtmlDecode(S(j, "description"));
                    if (!remote && (filt.SaysRemote(title) || wdRemote.IsMatch(desc)) && !wdNotRemote.IsMatch(title + ". " + desc)) { remote = true; place += " (posting text says remote)"; }
                    else if (remote && !filt.SaysRemote(place)) place += " (marked remote, may be hybrid)";   // Workday sets the same mark on hybrid jobs
                }
                if (posted.HasValue && !filt.DateOk(posted)) { old++; continue; }
                old = 0;
            }
            int before = br.JobsTotal;
            Add(br, title, place, remote, foreign, posted, url, id);
            br.JobsTotal = before;
        }
        return br;
    }

    // ---- Phenom and SuccessFactors: published job list (sitemap), then the page of each job whose title fits ----
    // Neither list is in date order and its dates are not reliable, so every fitting title is opened (up to 130 a board) and the page's own date decides.
    static Regex siteHost = new Regex("^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)*\\.[a-z]{2,}$", RegexOptions.IgnoreCase);
    static Regex smUrl = new Regex("<url>(.*?)</url>", RegexOptions.IgnoreCase | RegexOptions.Singleline);
    static Regex smLoc = new Regex("<loc>\\s*(?:<!\\[CDATA\\[)?\\s*([^<\\s\\]]+)", RegexOptions.IgnoreCase);
    static Regex smItem = new Regex("<item>(.*?)</item>", RegexOptions.IgnoreCase | RegexOptions.Singleline);
    static Regex smLink = new Regex("<link>\\s*(?:<!\\[CDATA\\[)?\\s*([^<\\s\\]]+)", RegexOptions.IgnoreCase);
    static Regex smMod = new Regex("<lastmod>\\s*([^<\\s]+)", RegexOptions.IgnoreCase);
    static Regex usState = new Regex("-(A[LKZR]|C[AOT]|D[CE]|FL|GA|HI|I[ADLN]|K[SY]|LA|M[ADEINOST]|N[CDEHJMVY]|O[HKR]|PA|RI|S[CD]|T[NX]|UT|V[AT]|W[AIVY])(-[0-9]{5})?$");
    static Regex smCountry = new Regex("^(.*,\\s*)?(US|USA|United States( of America)?)\\s*(,\\s*[0-9-]{5,10})?$", RegexOptions.IgnoreCase);
    static Regex tagRx = new Regex("<[^>]+>");
    class SiteJob { public string Url; public string Slug; public string Id; public string Order; public string Area; }

    // the rules for every reader ("User-agent: *"); * is a wildcard and $ ends the path
    static bool RobotsAllow(string robots, string path) {
        bool star = false, inAgents = false; int best = -1; bool allow = true;
        foreach (string raw in robots.Split('\n')) {
            string line = raw.Trim(); int c = line.IndexOf(':'); if (c < 0 || line.StartsWith("#")) continue;
            string k = line.Substring(0, c).Trim().ToLowerInvariant(); string v = line.Substring(c + 1).Trim();
            if (k == "user-agent") { if (!inAgents) star = false; if (v == "*") star = true; inAgents = true; continue; }
            if (k != "disallow" && k != "allow") continue;
            inAgents = false;
            if (!star || v == "" || v.Length < best) continue;
            string rx = "^" + Regex.Escape(v).Replace("\\*", ".*"); if (rx.EndsWith("\\$")) rx = rx.Substring(0, rx.Length - 2) + "$";
            if (Regex.IsMatch(path, rx)) { allow = k == "allow"; best = v.Length; }
        }
        return allow;
    }
    static bool OnHost(string url, string host) {
        Uri u; return Uri.TryCreate(url, UriKind.Absolute, out u) && u.Scheme == "https" && string.Equals(u.Host, host, StringComparison.OrdinalIgnoreCase);
    }
    static bool SiteTitleOk(string slug) {
        string t = WdWords(slug, " - ");
        return filt.TitleOk(t) || filt.TitleOk(Regex.Replace(t, "\\bstrategy operations\\b", "strategy & operations", RegexOptions.IgnoreCase));
    }
    // the { } block that follows a key in a page's own script, cut out by counting braces outside quotes
    static string Block(string t, string key) {
        int p = t.IndexOf(key, StringComparison.Ordinal); if (p < 0) return null;
        p = t.IndexOf('{', p + key.Length); if (p < 0) return null;
        int depth = 0; bool q = false;
        for (int i = p; i < t.Length; i++) {
            char c = t[i];
            if (q) { if (c == '\\') i++; else if (c == '"') q = false; }
            else if (c == '"') q = true;
            else if (c == '{') depth++;
            else if (c == '}' && --depth == 0) return t.Substring(p, i - p + 1);
        }
        return null;
    }
    static string PlainText(string html) {
        string t = Regex.Replace(html, "<(script|style)[^>]*>.*?</\\1>", " ", RegexOptions.IgnoreCase | RegexOptions.Singleline);
        return Regex.Replace(WebUtility.HtmlDecode(tagRx.Replace(t, " ")), "\\s+", " ").Trim();
    }
    static async Task<BoardResult> ScanSite(string ats, string board) {
        BoardResult br = new BoardResult();
        if (!siteHost.IsMatch(board)) { br.Status = "badshape"; return br; }
        string origin = "https://" + board;
        Resp rb = await Fetch(origin + "/robots.txt", "text/plain");
        if (rb.Err != null && rb.Code != 404) { br.Status = rb.Err; return br; }
        string robots = rb.Body == null ? "" : rb.Body;
        List<string> maps = new List<string>();
        if (ats == "phenom") {
            List<string> named = new List<string>();
            foreach (string raw in robots.Split('\n')) { string line = raw.Trim(); if (line.StartsWith("sitemap:", StringComparison.OrdinalIgnoreCase)) { string v = line.Substring(8).Trim(); if (OnHost(v, board) && !named.Contains(v)) named.Add(v); } }
            if (named.Count == 0) { br.Status = "notlisted"; return br; }
            // one list per country and language: read the US and global ones, or the English ones when there is no such list
            foreach (string v in named) if (Regex.IsMatch(v, "/(us|usa|global|na|northamerica|ww|worldwide)/en/", RegexOptions.IgnoreCase) || !Regex.IsMatch(v, "/[a-z]{2}/[a-z]{2}/", RegexOptions.IgnoreCase)) maps.Add(v);
            if (maps.Count == 0) foreach (string v in named) if (v.IndexOf("/en/", StringComparison.OrdinalIgnoreCase) >= 0) maps.Add(v);
            if (maps.Count > 8) maps = maps.GetRange(0, 8);
        } else maps.Add(origin + "/sitemap.xml");   // Radancy and SuccessFactors keep it at the standard address and do not name it
        List<SiteJob> jobs = new List<SiteJob>(); HashSet<string> seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        Queue<string> todo = new Queue<string>(maps); int read = 0, good = 0; string firstErr = null;
        while (todo.Count > 0 && read < 60) {
            string mu = todo.Dequeue(); read++;
            if (!RobotsAllow(robots, new Uri(mu).PathAndQuery)) { if (firstErr == null) firstErr = "notlisted"; continue; }
            Resp sm = await Fetch(mu, "application/xml");
            if (sm.Err != null) { if (firstErr == null) firstErr = sm.Err; continue; }
            string xml = sm.Body == null ? "" : sm.Body;
            if (xml.IndexOf("<sitemapindex", StringComparison.OrdinalIgnoreCase) >= 0) {
                good++;
                foreach (Match m in smLoc.Matches(xml)) { string v = WebUtility.HtmlDecode(m.Groups[1].Value); if (OnHost(v, board)) todo.Enqueue(v); }
                continue;
            }
            // SuccessFactors publishes the same list in one of two shapes: a plain site map, or a job feed (items with a link)
            bool feed = xml.IndexOf("<rss", StringComparison.OrdinalIgnoreCase) >= 0;
            if (!feed && xml.IndexOf("<urlset", StringComparison.OrdinalIgnoreCase) < 0) { if (firstErr == null) firstErr = "badshape"; continue; }
            good++;
            foreach (Match m in (feed ? smItem : smUrl).Matches(xml)) {
                Match lm = (feed ? smLink : smLoc).Match(m.Groups[1].Value); if (!lm.Success) continue;
                string url = WebUtility.HtmlDecode(lm.Groups[1].Value); string mark = "/job/"; int at = url.IndexOf(mark, StringComparison.OrdinalIgnoreCase);
                if (at < 0 || !OnHost(url, board)) continue;
                string[] seg = url.Substring(at + mark.Length).TrimEnd('/').Split('/'); if (seg.Length < (ats == "radancy" ? 4 : 2)) continue;
                SiteJob sj = new SiteJob(); sj.Url = url;
                // Phenom: /job/<id>/<title>    SuccessFactors: /job/<City-Title-ST-zip>/<number>/
                // Radancy: /job/<city>/<title>/<company>/<id>
                bool idFirst = ats == "phenom";
                sj.Id = ats == "radancy" ? seg[3] : idFirst ? seg[0] : seg[1]; sj.Slug = ats == "radancy" ? seg[1] : idFirst ? seg[1] : seg[0]; sj.Area = ats == "radancy" ? seg[0] : "";
                if (!seen.Add(sj.Id)) continue;
                br.JobsTotal++;
                if (!SiteTitleOk(sj.Slug)) continue;
                Match mm = smMod.Match(m.Groups[1].Value);
                sj.Order = ats == "phenom" ? (mm.Success ? mm.Groups[1].Value : "") : sj.Id.PadLeft(20, '0');
                jobs.Add(sj);
            }
        }
        if (good == 0) { br.Status = firstErr == null ? "badshape" : firstErr; br.JobsTotal = 0; return br; }
        jobs.Sort((x, y) => string.CompareOrdinal(y.Order, x.Order));
        JavaScriptSerializer js = new JavaScriptSerializer(); js.MaxJsonLength = int.MaxValue; js.RecursionLimit = 64;
        int opened = 0;
        foreach (SiteJob sj in jobs) {
            if (opened >= 130) { br.Capped = jobs.Count; break; }
            if (!RobotsAllow(robots, new Uri(sj.Url).PathAndQuery)) continue;
            opened++;
            Resp pg = await Fetch(sj.Url, "text/html");
            if (pg.Err != null || pg.Body == null) continue;
            string title = "", place = "", desc = ""; DateTime? posted = null; bool remote = false; int home = 0, away = 0;
            if (ats != "successfactors") {
                Dictionary<string, object> j = null;
                foreach (Match ld in wdLd.Matches(pg.Body)) {
                    Dictionary<string, object> x = null; try { x = D(js.DeserializeObject(Regex.Replace(ld.Groups[1].Value, "[\\x00-\\x1f]", " "))); } catch (Exception) { }   // stray line breaks inside the text
                    if (x != null && S(x, "@type") == "JobPosting") { j = x; break; }
                }
                // some employers leave that block empty or list only the main place in it; the page's own job record has the rest
                Dictionary<string, object> rec = null;
                try { string bl = Block(pg.Body, "\"jobDetail\":"); if (bl != null) { Dictionary<string, object> x = D(js.DeserializeObject(bl)); x = D(x != null && x.ContainsKey("data") ? x["data"] : null); rec = D(x != null && x.ContainsKey("job") ? x["job"] : null); } } catch (Exception) { }
                if (j == null && rec == null) continue;   // closed since the list was written
                if (j == null) { j = new Dictionary<string, object>(); j["title"] = S(rec, "title"); j["datePosted"] = S(rec, "postedDate"); j["description"] = S(rec, "description"); }
                title = WebUtility.HtmlDecode(S(j, "title")); posted = ParseDate(S(j, "datePosted")); desc = PlainText(WebUtility.HtmlDecode(S(j, "description")));
                remote = string.Equals(S(j, "jobLocationType"), "TELECOMMUTE", StringComparison.OrdinalIgnoreCase);
                List<object> spots = new List<object>();
                if (j.ContainsKey("jobLocation")) { if (D(j["jobLocation"]) != null) spots.Add(j["jobLocation"]); else spots = L(j["jobLocation"]); }
                foreach (object o in spots) {
                    Dictionary<string, object> lo = D(o); Dictionary<string, object> ad = D(lo != null && lo.ContainsKey("address") ? lo["address"] : null);
                    string country = S(ad, "addressCountry");
                    if (string.Equals(country, "Remote", StringComparison.OrdinalIgnoreCase)) { }   // Radancy writes the word in the country field
                    else if (country == "" || smCountry.IsMatch(country)) home++; else away++;
                    string one = (S(ad, "addressLocality") + ", " + S(ad, "addressRegion") + (country != "" ? ", " + country : "")).Trim(' ', ',');
                    if (one != "" && place.IndexOf(one, StringComparison.OrdinalIgnoreCase) < 0) place += (place == "" ? "" : "; ") + one;
                }
                List<object> more = rec != null && rec.ContainsKey("multi_location") ? L(rec["multi_location"]) : new List<object>();
                if (more.Count == 0 && rec != null && place == "") more.Add(rec);
                foreach (object o in more) {
                    Dictionary<string, object> lo = D(o); string cs = S(lo, "cityState"), country = S(lo, "country");
                    string one = (cs + (country != "" ? ", " + country : "")).Trim(' ', ',');
                    if (one == "" || place.IndexOf(cs == "" ? one : cs, StringComparison.OrdinalIgnoreCase) >= 0) continue;
                    if (country == "" || smCountry.IsMatch(country)) home++; else away++;
                    place += (place == "" ? "" : "; ") + one;
                }
                if (place == "" && sj.Area != "") { place = WdPlace(sj.Area); if (Regex.IsMatch(place, "^united states$", RegexOptions.IgnoreCase)) { place = "United States"; home++; } }
            } else {
                if (pg.Body.IndexOf("schema.org/JobPosting", StringComparison.OrdinalIgnoreCase) < 0) continue;   // closed since the list was written
                Match tm = Regex.Match(pg.Body, "<meta[^>]*property=\"og:title\"[^>]*content=\"([^\"]*)\"", RegexOptions.IgnoreCase);
                title = tm.Success ? WebUtility.HtmlDecode(tm.Groups[1].Value).Trim() : WdWords(sj.Slug, " - ");
                Match dm = Regex.Match(pg.Body, "itemprop=\"datePosted\"[^>]*content=\"([^\"]+)\"", RegexOptions.IgnoreCase);
                if (dm.Success) {
                    DateTime dt;
                    if (DateTime.TryParseExact(Regex.Replace(dm.Groups[1].Value, " [A-Z]{2,5} (?=[0-9]{4}$)", " "), "ddd MMM dd HH:mm:ss yyyy", CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal | DateTimeStyles.AdjustToUniversal, out dt)) posted = dt; else posted = ParseDate(dm.Groups[1].Value);
                }
                string city = "", region = "";
                foreach (Match m in Regex.Matches(pg.Body, "itemprop=\"(addressLocality|addressRegion|addressCountry|streetAddress)\"[^>]*content=\"([^\"]*)\"", RegexOptions.IgnoreCase)) {
                    string k = m.Groups[1].Value.ToLowerInvariant(); string v = WebUtility.HtmlDecode(m.Groups[2].Value).Trim(); string one = "";
                    if (k == "addresslocality") city = v; else if (k == "addressregion") region = v;
                    else { if (smCountry.IsMatch(v)) home++; else if (k == "addresscountry" || Regex.IsMatch(v, ",\\s*[A-Z]{2}\\s*(,[^,]*)?$")) away++; one = k == "streetaddress" ? v : (city + ", " + region + ", " + v).Trim(' ', ','); city = ""; region = ""; }
                    if (one != "" && place.IndexOf(one, StringComparison.OrdinalIgnoreCase) < 0) place += (place == "" ? "" : "; ") + one;
                }
                if (place == "") {   // newer pages show no address fields: use the one in the job's own address
                    string sl = Uri.UnescapeDataString(sj.Slug); Match st = usState.Match(sl); place = WdWords(sj.Slug, " - ");
                    if (st.Success) { home++; place += ", " + st.Groups[1].Value + ", United States"; } else if (!filt.SaysUs(place)) away++;
                }
                int ds = pg.Body.IndexOf("itemprop=\"description\"", StringComparison.OrdinalIgnoreCase); int de = ds < 0 ? -1 : pg.Body.IndexOf("id=\"footer", ds, StringComparison.OrdinalIgnoreCase);
                if (ds >= 0) desc = PlainText("<" + (de > ds ? pg.Body.Substring(ds, de - ds) : pg.Body.Substring(ds)));
            }
            if (title == "") title = WdWords(sj.Slug, " - ");
            if (!remote && place == "United States" && !filt.SaysRemote(title) && !wdNotRemote.IsMatch(desc)) { remote = true; place += " (no city given, confirm if remote)"; }
            if (!remote && Regex.IsMatch(place, "(^|; )Virtual\\b", RegexOptions.IgnoreCase)) { remote = true; place += " (listed as virtual)"; }
            if (!remote && (filt.SaysRemote(title) || wdRemote.IsMatch(desc)) && !wdNotRemote.IsMatch(title + ". " + desc)) { remote = true; place += " (posting text says remote)"; }
            else if (remote && !filt.SaysRemote(place) && !place.EndsWith("(listed as virtual)") && !place.EndsWith("(no city given, confirm if remote)")) place += " (marked remote, may be hybrid)";
            place = Regex.Replace(place, ",(\\s*,)+", ",");
            int before = br.JobsTotal, had = br.Fits.Count;
            Add(br, title, place, remote, away > 0 && home == 0, posted, sj.Url, sj.Id);
            br.JobsTotal = before;
            // the US and global lists can carry the same job under two numbers
            if (br.Fits.Count > had) for (int i = 0; i < had; i++) if (br.Fits[i].Title == br.Fits[had].Title && br.Fits[i].Location == br.Fits[had].Location && br.Fits[i].Posted == br.Fits[had].Posted) { br.Fits.RemoveAt(had); break; }
        }
        return br;
    }

    static async Task<BoardResult> ScanOne(string ats, string region, string board) {
        BoardResult br = new BoardResult();
        string b = Uri.EscapeDataString(board);
        JavaScriptSerializer js = new JavaScriptSerializer();
        js.MaxJsonLength = int.MaxValue;
        js.RecursionLimit = 64;
        if (ats == "workday") return await ScanWorkday(board);
        if (ats == "phenom" || ats == "successfactors" || ats == "radancy") return await ScanSite(ats, board);
        if (ats == "smartrecruiters") {
            int offset = 0;
            for (int page = 0; page < 3; page++) {
                Resp rs = await Fetch("https://api.smartrecruiters.com/v1/companies/" + b + "/postings?limit=100&offset=" + offset);
                if (rs.Err != null) { if (page == 0) { br.Status = rs.Err; return br; } break; }
                Dictionary<string, object> root = null;
                string body = rs.Body == null ? "" : rs.Body.TrimStart();
                if (!body.StartsWith("{")) { br.Status = "badshape"; return br; }
                try { root = D(js.DeserializeObject(body)); } catch (Exception) { br.Status = "badshape"; return br; }
                if (root == null || !root.ContainsKey("content")) { br.Status = "badshape"; return br; }
                List<object> content = L(root["content"]);
                foreach (object o in content) {
                    Dictionary<string, object> j = D(o); if (j == null) continue;
                    Dictionary<string, object> lc = D(j.ContainsKey("location") ? j["location"] : null);
                    string country = S(lc, "country").ToLowerInvariant();
                    string loc = S(lc, "city") + ", " + S(lc, "region") + (country == "us" ? ", United States" : "");
                    bool foreign = country != "" && country != "us";
                    string id = S(j, "id");
                    Add(br, S(j, "name"), loc, B(lc, "remote"), foreign, ParseDate(S(j, "releasedDate")), "https://jobs.smartrecruiters.com/" + b + "/" + Uri.EscapeDataString(id), id);
                }
                int total = 0; int.TryParse(S(root, "totalFound"), out total);
                br.JobsTotal = Math.Max(br.JobsTotal, total);
                offset += 100;
                if (content.Count == 0 || offset >= total) break;
            }
            return br;
        }
        string url;
        if (ats == "greenhouse") url = (region == "eu" ? "https://boards-api.eu.greenhouse.io" : "https://boards-api.greenhouse.io") + "/v1/boards/" + b + "/jobs";
        else if (ats == "lever") url = (region == "eu" ? "https://api.eu.lever.co" : "https://api.lever.co") + "/v0/postings/" + b + "?mode=json";
        else if (ats == "ashby") url = "https://api.ashbyhq.com/posting-api/job-board/" + b;
        else if (ats == "workable") url = "https://apply.workable.com/api/v1/widget/accounts/" + b;
        else { br.Status = "error"; return br; }
        Resp r = await Fetch(url);
        if (r.Err != null) { br.Status = r.Err; return br; }
        string txt = r.Body == null ? "" : r.Body.TrimStart();
        if (!(txt.StartsWith("{") || txt.StartsWith("["))) { br.Status = "badshape"; return br; }
        object parsed;
        try { parsed = js.DeserializeObject(txt); } catch (Exception) { br.Status = "badshape"; return br; }
        r.Body = null; txt = null;

        if (ats == "greenhouse") {
            Dictionary<string, object> root = D(parsed);
            if (root == null || !root.ContainsKey("jobs")) { br.Status = "badshape"; return br; }
            foreach (object o in L(root["jobs"])) {
                Dictionary<string, object> j = D(o); if (j == null) continue;
                string ds = S(j, "first_published"); if (ds == "") ds = S(j, "updated_at");
                Add(br, S(j, "title"), S(D(j.ContainsKey("location") ? j["location"] : null), "name"), false, false, ParseDate(ds), S(j, "absolute_url"), S(j, "id"));
            }
        } else if (ats == "lever") {
            if (!(parsed is IEnumerable) || parsed is Dictionary<string, object>) { br.Status = "badshape"; return br; }
            foreach (object o in L(parsed)) {
                Dictionary<string, object> j = D(o); if (j == null) continue;
                Dictionary<string, object> cat = D(j.ContainsKey("categories") ? j["categories"] : null);
                StringBuilder sb = new StringBuilder(S(cat, "location"));
                if (cat != null && cat.ContainsKey("allLocations")) foreach (object x in L(cat["allLocations"])) sb.Append("; ").Append(Convert.ToString(x, CultureInfo.InvariantCulture));
                string hu = S(j, "hostedUrl");
                string wt = S(j, "workplaceType");
                Add(br, S(j, "text"), sb.ToString(), string.Equals(wt, "remote", StringComparison.OrdinalIgnoreCase), false, FromEpochMs(S(j, "createdAt")), hu, S(j, "id") != "" ? S(j, "id") : LastSeg(hu));
            }
        } else if (ats == "ashby") {
            Dictionary<string, object> root = D(parsed);
            if (root == null || !root.ContainsKey("jobs")) { br.Status = "badshape"; return br; }
            foreach (object o in L(root["jobs"])) {
                Dictionary<string, object> j = D(o); if (j == null) continue;
                StringBuilder sb = new StringBuilder(S(j, "location"));
                if (j.ContainsKey("secondaryLocations")) foreach (object x in L(j["secondaryLocations"])) { string sl = S(D(x), "location"); if (sl != "") sb.Append("; ").Append(sl); }
                bool remote = B(j, "isRemote") || string.Equals(S(j, "workplaceType"), "remote", StringComparison.OrdinalIgnoreCase);
                string ju = S(j, "jobUrl");
                Add(br, S(j, "title"), sb.ToString(), remote, false, ParseDate(S(j, "publishedAt")), ju, LastSeg(ju));
            }
        } else if (ats == "workable") {
            Dictionary<string, object> root = D(parsed);
            if (root == null || !root.ContainsKey("jobs")) { br.Status = "badshape"; return br; }
            foreach (object o in L(root["jobs"])) {
                Dictionary<string, object> j = D(o); if (j == null) continue;
                string loc = S(j, "city") + ", " + S(j, "state") + ", " + S(j, "country");
                string sc = S(j, "shortcode");
                string ju = S(j, "url");
                if (ju == "" && sc != "") ju = "https://apply.workable.com/" + b + "/j/" + Uri.EscapeDataString(sc) + "/";
                Add(br, S(j, "title"), loc, B(j, "telecommuting"), false, ParseDate(S(j, "published_on")), ju, sc != "" ? sc : LastSeg(ju));
            }
        }
        return br;
    }

    public static BoardResult[] Run(string[] ats, string[] region, string[] board, int concurrency, int delay, ScanFilter filter) {
        Init();
        delayMs = delay; filt = filter;
        int n = board.Length;
        BoardResult[] results = new BoardResult[n];
        SemaphoreSlim sem = new SemaphoreSlim(Math.Max(1, concurrency));
        List<Task> tasks = new List<Task>();
        for (int i = 0; i < n; i++) {
            int idx = i;
            tasks.Add(Task.Run(async () => {
                await sem.WaitAsync();
                try { results[idx] = await ScanOne(ats[idx], region[idx], board[idx]); }
                catch (Exception) { BoardResult f = new BoardResult(); f.Status = "error"; results[idx] = f; }
                finally { sem.Release(); }
            }));
        }
        // a hung connection must never stall the whole run: give each chunk 5 minutes, then count the rest as timeouts
        Task.WaitAll(tasks.ToArray(), 300000);
        for (int k = 0; k < n; k++) { if (results[k] == null) { BoardResult t = new BoardResult(); t.Status = "timeout"; results[k] = t; } }
        return results;
    }
}
'@
Add-Type -TypeDefinition $cs -ReferencedAssemblies 'System.Net.Http', 'System.Web.Extensions' -ErrorAction Stop

$filter = New-Object ScanFilter -ArgumentList (
    [string[]]$cfg.title_seniority, [string[]]$cfg.title_domain, [string[]]$cfg.title_ic, [string[]]$cfg.title_exclude,
    [string[]]$cfg.title_exclude_override, [string[]]$cfg.exclude_ignore_phrases, [string[]]$cfg.locations_local,
    [string[]]$cfg.remote_words, [string[]]$cfg.us_words, [string[]]$cfg.non_us_words, [int]$Days)

# ---- scan in chunks ----
$found = New-Object System.Collections.ArrayList
$okCount = 0; $failCount = 0; $jobsSeen = 0
$failKinds = @{}
for ($off = 0; $off -lt $batch.Count; $off += $chunkSize) {
    $slice = @($batch | Select-Object -Skip $off -First $chunkSize)
    $res = [BoardScanner]::Run([string[]]@($slice | ForEach-Object { $_.ats }), [string[]]@($slice | ForEach-Object { $_.region }), [string[]]@($slice | ForEach-Object { $_.board }), $Concurrency, $DelayMs, $filter)
    for ($i = 0; $i -lt $slice.Count; $i++) {
        $row = $slice[$i]; $br = $res[$i]
        $k = "$($row.ats)|$($row.region)|$($row.board)"
        $prev = $null; if ($state.ContainsKey($k)) { $prev = $state[$k] }
        if ($br -and $br.Status -eq 'ok') {
            $okCount++; $jobsSeen += $br.JobsTotal
            if ($br.Capped -gt 0) { Write-Host ("  note: {0} has {1} fitting titles; only the first 130 were opened" -f $row.board, $br.Capped) }
            $state[$k] = @{ last_scanned = $today; jobs_total = [int]$br.JobsTotal; fit_count = [int]$br.Fits.Count; last_status = 'ok'; fails = 0 }
            $prefix = @{ greenhouse = 'gh'; lever = 'lv'; ashby = 'ab'; smartrecruiters = 'sr'; workable = 'wk'; workday = 'wd'; phenom = 'ph'; successfactors = 'sf'; radancy = 'rd' }[[string]$row.ats]
            foreach ($f in $br.Fits) {
                $company = ([string]$row.name -replace '[|\r\n]', ' ').Trim(); if (-not $company) { $company = [string]$row.board }
                [void]$found.Add([pscustomobject][ordered]@{ company = $company; title = $f.Title; location = $f.Location; url = $f.Url; ats = [string]$row.ats; board = [string]$row.board; posted = $f.Posted; found = $today; key = ("{0}-{1}-{2}" -f $prefix, $row.board, $f.Id) })
            }
        } else {
            $failCount++
            $st = 'error'; if ($br) { $st = $br.Status }
            if ($failKinds.ContainsKey($st)) { $failKinds[$st]++ } else { $failKinds[$st] = 1 }
            $pf = 0; $pj = 0; $pc = 0
            if ($prev) { $pf = $prev.fails; $pj = $prev.jobs_total; $pc = $prev.fit_count }
            $state[$k] = @{ last_scanned = $today; jobs_total = $pj; fit_count = $pc; last_status = $st; fails = ($pf + 1) }
        }
    }
    Save-State
    Write-Host ("  chunk done: {0}/{1} boards, {2} candidate(s) so far, {3:N0}s elapsed" -f [math]::Min($off + $chunkSize, $batch.Count), $batch.Count, $found.Count, $clock.Elapsed.TotalSeconds)
}

# ---- merge with earlier output ----
$empDir = Join-Path $Root 'cache\employers'
$seenUrls = @{}
foreach ($cf in (Get-ChildItem -LiteralPath $empDir -Filter 'candidates-*.json' -ErrorAction SilentlyContinue)) {
    try { $cparsed = ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText($cf.FullName, [System.Text.Encoding]::UTF8)); foreach ($c in @($cparsed)) { if ($c.url) { $seenUrls[[string]$c.url] = $true } } } catch { }
}
$todayFile = Join-Path $empDir ("candidates-$today.json")
$merged = New-Object System.Collections.ArrayList
$mergedUrls = @{}
if (Test-Path -LiteralPath $todayFile) {
    try { $tparsed = ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText($todayFile, [System.Text.Encoding]::UTF8)); foreach ($c in @($tparsed)) { if ($c.url -and -not $mergedUrls.ContainsKey([string]$c.url)) { $mergedUrls[[string]$c.url] = $true; [void]$merged.Add($c) } } } catch { }
}
$newCount = 0; $keptCount = 0
# a job page with no posting date would come back every time, so list it once only (SuccessFactors' newer pages have no date)
$found = @($found | Where-Object { -not ($_.posted -eq '' -and @('phenom', 'successfactors', 'radancy') -contains $_.ats -and $seenUrls.ContainsKey($_.url) -and -not $mergedUrls.ContainsKey($_.url)) })
foreach ($c in $found) {
    if ($mergedUrls.ContainsKey($c.url)) { continue }
    $mergedUrls[$c.url] = $true; $keptCount++
    if (-not $seenUrls.ContainsKey($c.url)) { $newCount++ }
    [void]$merged.Add($c)
}
[System.IO.File]::WriteAllText($todayFile, (ConvertTo-Json -InputObject @($merged.ToArray()) -Depth 4), $utf8)
$tsv = New-Object System.Text.StringBuilder
foreach ($c in $merged) { [void]$tsv.Append(("{0}|{1}|{2}`r`n" -f $c.key, ($c.title -replace '\|', ' '), ($c.company -replace '\|', ' '))) }
$routDir = Join-Path $Root 'routines'
New-Item -ItemType Directory -Force -Path $routDir | Out-Null
[System.IO.File]::WriteAllText((Join-Path $routDir 'employer-candidates.tsv'), $tsv.ToString(), $utf8)

# ---- summary ----
Write-Host ''
$failText = ''; if ($failKinds.Count -gt 0) { $failText = ' (' + (($failKinds.Keys | Sort-Object | ForEach-Object { "$_ $($failKinds[$_])" }) -join ', ') + ')' }
Write-Host ("Boards scanned: {0}  failed: {1}{2}  jobs seen: {3}" -f $batch.Count, $failCount, $failText, $jobsSeen)
Write-Host ("Candidates kept this run: {0}  new since earlier runs: {1}  total in today's file: {2}" -f $found.Count, $newCount, $merged.Count)
Write-Host ("Time taken: {0:N1}s" -f $clock.Elapsed.TotalSeconds)
$shown = 0
foreach ($c in $found) {
    if ($shown -ge 40) { Write-Host "  ... and $($found.Count - 40) more (see cache/employers/candidates-$today.json)"; break }
    Write-Host ("  {0} | {1} | {2} | {3}" -f $c.company, $c.title, $c.location, $c.url)
    $shown++
}
