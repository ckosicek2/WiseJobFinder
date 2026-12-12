# Nightly lead validation

This file is the prompt of an optional scheduled task that runs about two hours before the nightly lead scan (for example at 12 a.m. when the scan runs at 2 a.m.). It checks that the jobs on the dashboard are still open to apply to. It only reads pages and edits the lead data. It never applies to anything, never messages anyone, never edits the resume or the bullet bank, and never changes a status the candidate set by hand.

Work from the project folder. Read `CLAUDE.md` first. Nobody is watching this run: never wait for an answer, never enter credentials, never work around a sign-in wall or CAPTCHA.

To schedule it, ask Claude: "schedule the nightly lead validation from routines/lead-validation.md at 12 a.m." (a scheduled task named `daily-lead-validation`; the scan task stays as it is).

## 0. Rules that always apply
- **Manual statuses are final.** Read `dashboard/manual-status.json`. A lead listed there keeps its `status` exactly as it is. You may still set `checked`, `closed_on` and a note line on it.
- **One page per visit**, with the built-in browser (`mcp__Claude_Browser__*`). Do not script bulk calls to a job site's hidden or guest API; the permission check blocks that and a block is final. If a page returns a 429 or a sign-in wall, wait, retry that one page once, then leave that lead alone for tonight (do not update its `checked`) and note it in the run log.
- **Stop one hour before the lead scan starts,** even if leads are left (for a 2 a.m. scan, stop by 1 a.m.). The scan also writes `dashboard/leads.json`, and two runs must never edit it at once. Check the time (`Get-Date`) before each page.
- **Cap: 40 page visits a night.**

## 1. Pick tonight's leads
Read `dashboard/leads.json`. Skip any lead with an `exclusion`, a score below 40, or a status of `Rejected`, `Withdrawn`, `Passed` or `Closed` (the outcome is known or the lead is already out of play). Today is `D`. Build the list in this order and stop at 40:
1. **Applied jobs, every night:** leads whose status is `Applied`, `Interviewing` or `Offer`. A lead also counts as applied when `tracker/applications.csv` (same link, or same company and title) says so.
2. **High scorers, every 3 days:** leads with status `New` or `Reviewed` and a score of 60 or more whose `checked` is empty or more than 3 days before `D`, oldest `checked` first (never-checked first).
3. **The rest, every 7 days:** leads with status `New` or `Reviewed`, a score from 40 to 59 or no score, whose `checked` is empty or more than 7 days before `D`, oldest `checked` first.

## 2. Check each posting
Open the lead's `link`. The posting is **closed** when the page says "No longer accepting applications", "This job is no longer available", expired, filled, closed or removed, shows no apply button, or the link redirects to a general search or home page. It is **open** when the job description and an apply option are showing. If you cannot tell (blank page, wall, error twice), leave the lead alone.

- **Closed, and the lead is not applied for** (status `New` or `Reviewed`): set `status` to `Closed` and `closed_on` to `D`; keep its score and note and add "Closed on <D>" to the note.
- **Closed, and the lead is applied for** (`Applied`, `Interviewing`, `Offer`): set `closed_on` to `D` and leave `status` alone. A closed posting does not mean the application was rejected (usually the role was filled or paused), so never change an applied job's status. Add "Posting closed on <D>" to the note.
- **Open:** set `checked` to `D`. If the lead had a `closed_on` (the posting reopened), remove `closed_on`.
- Set `checked` to `D` on a closed lead too.

Never put contact details in dashboard data.

## 3. Publish only if something changed
If any lead's `status`, `closed_on` or `checked` changed, follow `.claude/skills/review-resume/SKILL.md` step 8.3 to 8.7 for the `leads` dataset only: run `tools/dashboard-sync.ps1`, load the artifact tools with ToolSearch if needed (`mcp__claude-artifacts__upload_asset`, `db_list`, `db_get`, `db_write`), upload the changed files, merge each `datasets/<name>` document (`source.url`, `updated.at` from the current UTC time, `ifVersion` from `db_list`), run `dashboard-sync.ps1 -Record "name=/_blob/<id>"` from PowerShell (Git Bash rewrites `/_blob` paths), and read the page check (`data/users/<user_id>/check` in the artifact named in `config/kit.config.json`). Do not edit the page files. If the publish fails, leave the local files updated and say so in the run log.

## 4. Run log
Overwrite `routines/last-validation.md` with: date and time started and stopped, how many leads were due, how many were checked, how many were left for tomorrow, the closed leads (company, title, applied or not, link), the applied jobs whose posting closed, pages that were blocked or failed, and whether the dashboard publish succeeded. Keep it short.

## Limits
- Do not apply to anything, send any message, or edit the resume or the bullet bank.
- Do not run more than one pass; if a step fails twice, log it and stop.
- If the browser cannot be reached at all, write that in the run log and stop without changing any other file.
