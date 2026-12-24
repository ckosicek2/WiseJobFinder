---
name: publish-dashboard
description: Creates your private Job Search Command Center artifact on claude.ai the first time, and afterwards pushes fresh data to it. Run it from setup, or any time you want the dashboard refreshed.
argument-hint: (no arguments)
---

The dashboard is a claude.ai artifact of the built-in "Data" type. Its page (HTML and scripts) and its data live in the artifact's own database; this project holds the source copies. Only the main Claude session can write to it (agents have no artifact access). Work in the project root.

Load the artifact tools first if they are deferred: ToolSearch with `select:mcp__claude-artifacts__create_from_type,mcp__claude-artifacts__describe_type,mcp__claude-artifacts__upload_asset,mcp__claude-artifacts__db_write,mcp__claude-artifacts__db_get,mcp__claude-artifacts__db_list,mcp__claude-artifacts__db_whoami,mcp__claude-artifacts__db_str_replace,mcp__claude-artifacts__list_types`. If these tools do not exist in this session, stop and tell the user the dashboard needs the claude.ai artifacts connector; everything else keeps working.

Read `config/kit.config.json` (if it or `dashboard/` is missing, setup step 1 has not been done: run it first). If `dashboard.slug` is non-empty the dashboard exists: skip to step 6 (refresh). Otherwise this is the first publish: do steps 1 to 8, in order, and do not skip the page check.

## 1. Create the artifact (once)

Ask the user to confirm: "I will create a private artifact called Job Search Command Center in your claude.ai account." Then call `create_from_type` with the Data type and the title `Job Search Command Center`. The type's slug is `7dfcf06e-b15d-4b48-aeaf-1d6edfc6d7a0`; if that is refused, call `list_types` with query `Data` and use the slug it returns. Keep the returned `slug` and `url`. Never make it public or share it; it holds job and score data.

## 2. Read the type's rules before writing anything

Call `describe_type` for the Data type and read its instructions, then read these files by calling `describe_type` again with its `slug` and the `file` argument set to each path: `artifact-type/reference/one-writer.md` and `artifact-type/reference/design-defaults.md` (also `features.md`, which explains "Saved rows" and the `check`, `runs` and `page` documents used in step 5). The page in `dashboard-page/` already follows them; read them so you can fix a failed page check. Write what the page needs with `db_write`. There is no way to push a file from disk into the artifact: each page file has to be sent whole as the `text` of its own document, so expect about 100 KB in six calls. Copy each file exactly (JSON-escape backslashes and quotes correctly) and do not "improve" anything; a transcription slip only shows up in the page check (the tool spelling: `write_db` means `db_write`, `batch` means one `db_write` with several `ops`). Keep each call under 64 KB.

## 3. Fill the scan panel in the page text

`dashboard-page/index.html` contains tokens in double square brackets inside the "How the nightly scan finds roles" panel: `[[SCAN_SCHEDULE]]`, `[[SCAN_BOARDS]]`, `[[SCAN_WINDOW_DAYS]]`, `[[SCAN_LOCATION]]`, `[[SCAN_QUERIES_LEADERSHIP]]`, `[[SCAN_QUERIES_IC]]`, `[[SCAN_RULES]]`, `[[SCAN_MAX_NEW]]`. Build the text from `config/kit.config.json` (`scan.*`) in plain sentences, HTML-escape `&`, `<` and `>`, and replace each token in a working copy held in memory (do not save the filled copy over the source):
- `SCAN_SCHEDULE`: "A scheduled task runs <scan.schedule> with nobody watching."
- `SCAN_BOARDS`: "LinkedIn job search (public pages, no sign-in), one search page at a time" plus each entry in `extra_boards`, plus "It also opens these company career pages every night: ..." when `company_boards` is not empty.
- `SCAN_WINDOW_DAYS`: the number `window_days`. `SCAN_MAX_NEW`: `max_new_per_night`.
- `SCAN_LOCATION`: `location_rule` as a clause that fits "in ..." grammar, ending with a period.
- `SCAN_QUERIES_LEADERSHIP` and `SCAN_QUERIES_IC`: the phrases separated by commas ("none" if the list is empty).
- `SCAN_RULES`: the `skip_rules` sentences, then `salary_rule` with the floor spelled out ("It drops a posting when the top of its stated pay is at or below $X, and keeps postings that show no pay.").
After replacing, check that no `[[` remains.

## 4. Upload the data and write the documents

1. Run `powershell -NoProfile -File tools/dashboard-sync.ps1`. It exports the data files to `dashboard/export/` and lists them (20 files, mostly empty lists at first).
2. Upload them with `upload_asset` (the file names are the names in `dashboard/export/`, for example `reviews.json`; at most 10 per call). Keep each returned `/_blob/<id>` url.
3. Call `db_whoami` and note the user `id`.
4. Read `dashboard-page/datasets.manifest.json`. In one `db_write` (op `set`, no `ifVersion` for new documents), write:
   - `dash/meta` and `dash/params` from the manifest's `dash` section (skip `dash/look` unless the artifact accepts it; it only sets the font and palette).
   - one `datasets/<id>` document per manifest entry. For file datasets set `source.url` to the uploaded blob url and `updated.at` to the current UTC time (`date -u +%Y-%m-%dT%H:%M:%SZ` from a shell). Leave store datasets exactly as the manifest has them (their path keeps the literal word `me`).
5. Write each page file as its own document: `files/index.html` (the filled copy from step 3), `files/calc.js`, `files/draw1.js`, `files/draw2.js`, `files/draw3.js`, `files/app.css`; each is `{ "text": "<the whole file>" }` (op `set`, one call per file).
6. Run `powershell -NoProfile -File tools/dashboard-sync.ps1 -Record "categories=/_blob/<id>,coverage=/_blob/<id>,..."` with every file you uploaded (one quoted, comma-separated string; use PowerShell, not Git Bash, which rewrites `/_blob/` paths).

## 5. Check the page

**The check only runs while someone has the page open.** Ask the user to open the artifact URL now (the built-in browser may show a sign-in wall; do not work around it, the user opens it in their own signed-in browser). Then wait a few seconds and read `data/users/<user id>/check` (the user id is the `id` from `db_whoami`) (and `runs` and `page` beside it if it failed). Within seconds it should say `passed`. If it says `failed`, read what threw or looks wrong, fix the page file (edit the project's source copy in `dashboard-page/`, then update the artifact document with `db_str_replace` or a new `set`), and check again. If it stays `checking` or `not_shown`, nobody has the page open: ask the user to open the artifact URL and look again. An empty dashboard (no jobs yet) is not a fault: tables are empty and the headline says "not scored yet".

## 6. Remember where it lives

Write `dashboard.url`, `dashboard.slug` and `dashboard.user_id` into `config/kit.config.json`. Tell the user the artifact URL and that it is private to them.

## 7. Refresh (every later run, and step 8 of `/review-resume`)

1. Update the hand-maintained files in `dashboard/` as step 8 of the review skill says.
   - **Resume downloads.** The Job leads board offers each lead's resume as a download only when the file was uploaded. For every resume saved to `tailored/best` that is not yet in `dashboard/resume-uploads.json` (a lead's tailored resume, and each job-type master named in `config/job-families.json`), run `upload_asset` with the name `resume.docx` (at most 13 per call). A path with a non-ASCII character, such as an en dash, must first be copied to an ASCII name in a scratch folder. Add each `file name -> /_blob/<id>` pair to `uploads` in `dashboard/resume-uploads.json`. A resume that was never uploaded shows a Copy path link instead.
2. Run `powershell -NoProfile -File tools/dashboard-sync.ps1`. If it prints `DASHBOARD CURRENT`, stop.
3. `upload_asset` the listed files, `db_list` the `datasets` collection for each document's `version`, then one `db_write` of `merge` ops on `datasets/<id>`: `{"source": {"url": "/_blob/<new id>"}, "updated": {"at": "<UTC now>", "by": "Claude"}}` with that document's `ifVersion`.
4. `dashboard-sync.ps1 -Record "id=/_blob/<id>,..."`, then read the page `check` document.

## 8. Tell the user

If you could not open the page yourself, say plainly that the first publish is not verified until they have opened it once and you have read `check`. Then one or two lines: the artifact link, what it shows today (probably nothing scored yet), and that the Job leads, Jobs, Scores and Gaps tabs fill in as reviews are logged. Mention that the page was not seen rendered if you could not open it.

**Never** put contact details in dashboard data, share or publish the artifact, or change the page files without reading the one-writer rules first.
