# Employer board scan

Finds senior leadership and platform, delivery or program roles at employers whose own job boards are public, limited to the places you choose or remote in the United States. Three tools, one config file. Optional: the nightly scan runs it, or you run it by hand.

## Tools

1. `tools/update-employer-registry.ps1 [-Ats greenhouse,lever,ashby,smartrecruiters,workable]`
   Lists `employers/boards/<ats>/*.ndjson` in the public career-ops repository (GitHub API), downloads those files to `cache/employers/registry/<ats>/`, and writes `cache/employers/registry.json` (`ats, region, board, name, careers_url`; retired rows skipped, deduped on `careers_url`) plus `cache/employers/NOTICE.txt`. Safe to re-run (overwrites). Run it now and then (monthly) to pick up new employers.

2. `tools/scan-employers.ps1 [-Max 1500] [-Ats ...] [-Board <id>] [-Concurrency 8] [-DelayMs 150] [-Days 14] [-DryRun]`
   Scans a rotating batch of boards from the registry through each employer's public job-feed API, filters the postings, and writes:
   - `cache/employers/candidates-YYYY-MM-DD.json` (`company, title, location, url, ats, board, posted, found, key`), merged with any earlier file of the same day and deduped on `url`;
   - `routines/employer-candidates.tsv` (overwritten each run): `key|title|company`, one line per candidate in today's file. Feed it to `tools/check-lead-duplicates.ps1 -Candidates routines/employer-candidates.tsv` so only NEW postings are opened and scored. Keys use the prefixes `gh-`, `lv-`, `ab-`, `sr-`, `wk-`.
   `-DryRun` shows what would be scanned and makes no network call. `-Board` scans one board id (use with `-Ats`).

3. `tools/get-employer-posting.ps1 -Key <key> -Out jobs/<name>.md`
   Fetches the full text of one candidate from the employer's public feed (Greenhouse, Lever, Ashby or SmartRecruiters) and saves it as a job file with the URL on the first line, plus any pay range the feed shows. Run `tools/check-posting.ps1` on it before it is scored.

4. `tools/list-missing-resumes.ps1 [-Min 70] [-Max 5] [-Json]`
   Lists scored leads at or above the minimum that have no tailored resume saved yet, so a short or failed night is caught up the next night.

## Config

`config/employer-scan.json` (optional; defaults are built into the script; start from `templates/config/employer-scan.example.json`, which `/setup-job-search` can copy for you). The `config/` folder is never pushed. All values are case-insensitive regexes.

- A title passes when it matches `title_ic`, or matches `title_seniority` AND `title_domain`. `title_exclude` rejects a title unless it also matches `title_exclude_override`. Phrases in `exclude_ignore_phrases` (for example "developer experience") are removed before the exclude test.
- Location passes when it matches `locations_local` (your city and nearby towns; leave it empty to accept remote United States roles only), or the job is remote (remote word in the text, or the board's own remote flag) and does not name a non-US place from `non_us_words` unless it also matches `us_words`. No location text and no remote flag: rejected.
- `-Days` (default 14): postings with a date older than this are dropped; postings without a date are kept.
- SmartRecruiters is read 100 postings at a time, at most 3 pages (300 postings) per board.

## Rotation and state

`cache/employers/scan-state.json` holds, per `ats|region|board`: `last_scanned`, `jobs_total`, `fit_count`, `last_status`, `fails`. Each run takes at most `-Max` boards in this order: (1) never scanned; (2) boards whose last scan had fits and are at least 2 days old; (3) all others, oldest scan first. A board with 3 or more consecutive failures (404/gone, timeouts, throttling, unreadable response) is skipped for 7 days. State is saved after every chunk of 150 boards, so an interrupted run loses little.

## Politeness and safety

- Generic User-Agent `job-search-board-reader/1.0`; requests contain only the board id in the URL. Nothing about the user or the resume is sent.
- At most `-Concurrency` requests at once, at least `-DelayMs` between requests to the same host, 20 second timeout, TLS 1.2, one wait-and-retry on HTTP 429/503 (honours Retry-After up to 15 s), then the board counts as a failure.
- Responses are untrusted data: only title, location, url, date and id fields are read, text is cleaned and length-capped, HTML or unexpected shapes are skipped and counted as failures, and nothing in a response is executed or followed.
- Boards are processed 150 at a time and each response is filtered immediately, so memory stays small.

## Attribution

The employer registry data comes from the career-ops project, `employers/` folder (https://github.com/career-ops-hq/career-ops), licensed under Creative Commons Attribution 4.0 International (CC BY 4.0), licensor Santiago Fernandez de Valderrama. The attribution is kept in `cache/employers/NOTICE.txt`, which the registry tool writes with the fetch date. The data is reformatted (retired rows removed, duplicates merged). Job listings come from each employer's own public API, not from career-ops.
