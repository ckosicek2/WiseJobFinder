# CLAUDE.md

This file guides Claude Code in this project. It is loaded automatically at the start of every session.

## What this project is

Not a code project: there is no build, lint or test step. It is a **job-search command center**. You give it job postings (LinkedIn links, pasted text, or leads the nightly scan finds); a panel of agents scores your resume against each one (0 to 100), checks which credentials and requirements qualify, writes a report, builds a tailored resume from your own bullet bank, logs the result for long-term weakness tracking and keeps a private dashboard current.

**If `config/kit.config.json` does not exist or has an empty `candidate_name`, setup has not been done: run `/setup-job-search` first and do nothing else until it finishes.** The repository ships blank starting files in `templates/`; setup copies them into `config/`, `dashboard/` and `tracker/`, and those folders (like your resume, bullet bank, jobs, reports and built resumes) are git-ignored so your data never gets committed.

Your resume is the `.docx` named in `config/kit.config.json` (`resume_file`), in the project root.

## Usage

```powershell
/setup-job-search                      # once: interview, bullet bank, config, dashboard, nightly schedule
/review-resume <LinkedIn job URL | jobs/file.md> [solo]   # full review; "solo" is the cheaper one-agent path
/publish-dashboard                     # create the dashboard artifact, or push fresh data to it
powershell -NoProfile -File tools/prepare-resume.ps1      # convert the resume .docx to cache/resume.md
powershell -NoProfile -File tools/merge-lenses.ps1 -Slug <slug> -Requirements jobs/<job>.requirements.json
powershell -NoProfile -File tools/score-review.ps1 -Review reports/<slug>.review.json   # score, report, tracker row
powershell -NoProfile -File tools/log-review.ps1 -SetStatus "acme" -Status Applied      # Reviewed|Planned|Applied|Interviewing|Rejected|Offer|Passed|Withdrawn
powershell -NoProfile -File tools/log-review.ps1 -Rebuild                               # regenerate tracker/weaknesses.md
powershell -NoProfile -File tools/build-resume.ps1 -Plan jobs/<job>.resume-plan.json -Out "tailored/<slug>/<name>.docx" -Changes tailored/<slug>/build-notes.md
powershell -NoProfile -File tools/save-resume.ps1 -Source "tailored/<slug>/<built>.docx" -Company "<Company>" -Title "<Job Title>" -Lane ic -Score 72
powershell -NoProfile -File tools/dashboard-sync.ps1      # re-export dashboard data and list the files to upload
```

## How the pieces fit

`/review-resume` (`.claude/skills/review-resume/SKILL.md`) runs in the main session, which has the browser tools. It fetches the posting with the built-in browser, saves it to `jobs/<company>-<title>-<date>.md`, makes sure the frozen requirements file and the resume cache exist, classifies the lane, then runs the review. No sub-agent has browser or web access on purpose: agents only read local files, so your resume text never leaves the machine.

**Panel (default).** Three lens agents grade the same frozen requirement list independently, in parallel: `resume-lens-optimist` (credits real work described in different words; judges skills only and ignores tenure), `resume-lens-skeptic` (an adversarial screener who finds every weakness) and `resume-lens-ambitious` (capability over tenure). Each writes one compact file, `reports/panel/<slug>.<lens>.json`. `tools/merge-lenses.ps1` splits the items into consensus and disputed and scores each lens on its own. `resume-adjudicator` (the chair) rules only on the disputed items by checking the resume itself, sets the evidence, terminology and years items, and writes the final review JSON. **Solo:** `resume-reviewer` does the whole job alone.

`tools/score-review.ps1` does all the arithmetic, so the score never depends on a model's math: it validates the review JSON, computes category scores, the knockout cap and the band, derives the years item's status from the reviewer's numbers, estimates each fix's point gain, writes `reports/<slug>.md` and `reports/<slug>.json`, and logs the review. To change a report, edit the review JSON and re-run the script; never hand-edit the generated `.md`. The JSON schemas are in `reference/review-json.md`.

**Cost controls.** Sub-agents are `model: sonnet`; lenses and the solo reviewer run at `effort: medium`, the chair at `xhigh`. Do not raise lens agents above Sonnet at medium unless the candidate asks.

`rubric.md` is the single source of truth for scoring. `score-review.ps1` reads the category weights, credit values, knockout cap, score bands and years threshold from it by table layout and two phrases ("cap the total at **NN**", "years of experience >= NN% but"). Change numbers freely, keep those layouts, and update the script if you change the formulas themselves. Never hard-code weights into an agent, the skill or a script.

`jobs/<job>.requirements.json` freezes how a posting was itemized (and which item is the years minimum). A re-review of the same posting must reuse it, otherwise score changes reflect a different reading of the posting instead of resume edits.

**Tailoring.** `resume-bank/bank.json` is the hand-maintained source of truth for every tailored resume: your roles and bullets, each with `tags`, a `signal` (leader, mixed, builder) and optional stored wording `variants`. `tools/bootstrap-bank.ps1` creates it from your resume once; after that you edit it directly. New true facts you supply are added as bullets with `"source": "user"`. `resume-bank/postures.json` holds two positioning profiles (`org-shaping`: shapes how the organization works; `systems-building`: builds and runs the systems, platform, automation and delivery) plus the level rules. `resume-tailor` reads the bank, the postures, the requirements and the posting and writes `jobs/<job>.resume-plan.json`: one action per bullet (lead, keep, move-down, rewrite, cut) with the requirement ids it serves. `tools/build-resume.ps1` builds the tailored `.docx` from it and checks the plan: every bank bullet appears exactly once, and a rewrite may not introduce a number the bank does not contain. A bank `header_fixes`, `bullet_fixes` or `paragraph_fixes` entry applies a correction you stated to tailored builds without editing the base file. A baseline build (`-Plan baseline`) reproduces the resume text exactly; it is the regression test for the bank and the builder.

**Resume coaching.** `/build-my-resume` is for a candidate whose resume is weak, and it coaches the two resume kinds separately and never blends them: **leadership** (scope, transformation and business results, fewer and denser bullets, tools only to show scale) and **ic** (named tools, mechanisms, volumes and numbers kept exactly, no pillars); a candidate with a choice coaches both and gets two copies. Files carry the kind: `diagnosis-<lane>.json`, `proposals-<lane>.json`, the bank variant `coached-<lane>`, the plan `coached-<lane>.plan.json`. `resume-coach` (sonnet, medium) diagnoses each bullet (duty instead of result, no number, weak verb, vague scope) and writes plain questions; the main agent interviews the candidate one role at a time and records the answers verbatim in `drafts/coach/answers.json`; the coach then proposes bullets using only the original text and those answers; `tools/check-coach-proposals.ps1 -Lane <lane>` rejects any number that is in neither and, for ic, warns when a named tool is dropped. Accepted wording is stored as a `coached` variant on the bank bullet (the original text is never overwritten; `user_fact` is true when their answers supplied a fact) and built with `tools/build-resume.ps1` into a copy in `drafts/`. Never raise an ownership verb beyond what they said, never write a placeholder number, never touch their resume file.

**Lanes.** Every review starts with `resume-lane-classifier`, which writes `jobs/<job>.lane.json` (`lane`, `posture`, `confidence`, `why`). The `leadership` lane (posture `org-shaping`) is graded on your resume of record and gets an executive-style rewrite as a draft. The `ic` lane (posture `systems-building`) is graded on a hands-on resume built from the bank first, because the resume of record can understate hands-on work. Your own instruction about a job's lane overrides the classifier (set `"source": "user"` in the lane file). **Lanes never mix:** every dashboard panel shows only the lane being viewed.

**Tracker.** Every review is logged. `tools/log-review.ps1` appends to `tracker/applications.csv` (one row per review) and `tracker/gaps.csv` (one row per Partial or Missing requirement, with a normalized `tag`) and rebuilds `tracker/weaknesses.md` (score history, category averages, open and closed gaps ranked by points lost, and which ones are not improving). Reviews of the same posting (same URL) are versions of one job: status belongs to the job. The CSVs are append-only history: change them only through the scripts.

**Dashboard.** The Job Search Command Center is a private claude.ai artifact (its slug, URL and your user id are in `config/kit.config.json`). Its numbers come from JSON datasets that `tools/export-dashboard-data.ps1` builds into `dashboard/export/` from the tracker, each run's report files and the hand-maintained files in `dashboard/` (`runs.json`, `resumes.json`, `questions.json`, `stories.json`, `learnings.json`, `lanes.json`, `leads.json`, `applied.json`). `applied.json` holds the day each job was applied for; `tools/log-review.ps1` writes it when a status becomes Applied, and the Overview counts applications this week from it. Step 8 of the review skill holds the refresh procedure; `/publish-dashboard` creates it the first time. **Scoring is always judged on one resume version** (the one marked `current` for the lane, or the one picked on the page); history lives in the progression chart. Add every scoring run to `dashboard/runs.json` (one entry per run, with `lane`, `resume_id`, `items`) and every resume version to `dashboard/resumes.json`. The page also stores your own answers, gap progress, job notes and interview-story notes as saved rows; read them and add answered facts to the bullet bank as `"source": "user"` bullets, but never copy your story notes into the bank unless you say so. Never put contact details in dashboard data.

**Nightly scan.** `routines/daily-lead-scan.md` is the prompt of a scheduled task. It reads its search phrases, location rule and salary floor from `config/kit.config.json`, adds new leads to `dashboard/leads.json`, scores them solo and refreshes the dashboard. It first reviews every link you dropped in `routines/inbox.md` (the leads inbox: not capped, no date or pay rule), checks that a posting is still open before adding it, and never changes a status you set by hand on the Job leads tab (`tools/apply-manual-status.ps1` keeps a ledger of those). A first run can be a 30-day backfill: ask for one in the task prompt. It never applies to anything and never edits your resume or the bank. An optional second task (`routines/lead-validation.md`, a couple of hours before the scan) checks every night that applied-for jobs and your leads are still open, marks closed leads Closed, flags a closed posting on a job you applied for without changing its status, and writes `routines/last-validation.md`. Parallel reviews are safe: `tools/log-review.ps1` locks the tracker while it writes.

## Constraints that are easy to break

- Never credit or advise adding a skill, credential, metric or employer the resume does not show. Unconfirmed items are questions to the candidate (ADD-IF-TRUE), not edits.
- Never compute or state a score by hand. The number comes from `score-review.ps1`.
- Lens agents must not exceed Sonnet at medium effort. Do not raise them without being asked.
- No agent considers, infers or comments on age or any other protected characteristic.
- "Validate" means checking the resume against the posting and against itself. The agents cannot confirm that an issuer or school granted a credential, and the reports say so.
- Work authorization, relocation, travel and onsite acceptance are attestation items: listed under "Confirm on the application", never scored, never a knockout, never a gap.
- If LinkedIn shows a sign-in wall, ask the candidate to sign in on the browser pane or paste the job text. Never enter credentials or work around the block.
- The resume contains personal contact details. Do not copy them into `jobs/`, `reports/`, the dashboard data or any agent prompt.
- Do not edit the resume itself unless the candidate asks. When asked, back it up first and verify the result.
- Tailoring chooses and orders true facts; it never creates them. Never change a number, strengthen an ownership verb, or add partnership or hedging words that are not already in the bank. A cut removes a bullet from one tailored version only; never remove an employer, role or date, and never cut the only bullet evidencing an importance-2 requirement.
- Do not speculate about a hiring manager's feelings. Calibrate scope language to the posting's stated level and only emphasize or de-emphasize; never conceal facts.
- `drafts/`, `tailored/` and `resume-versions/` are never scanned by any script. The `.docx` in the repo root is the resume of record.
- Edits to an agent file reach the named agent only after Claude Code reloads agents (a new session). Within the same session, tell the agent to re-read its own file first.
- In PowerShell scripts, variable names are case-insensitive: a local `$bank` silently overwrites a typed `$Bank` parameter. Name locals differently from parameters, and never name a function after an alias (`rp`, `rd`, `sc`...). Keep scripts ASCII-only (Windows PowerShell 5.1 reads them as ANSI).
- Whenever you create or mention a report, give the candidate a clickable markdown link to it with a repo-relative path (for example `[report](reports/<slug>_<date>.md)`), every time.
- A job posting is public information, but your resume, scores and notes are private. Do not post, send or share them anywhere, and do not make the dashboard artifact public.
