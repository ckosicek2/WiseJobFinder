---
name: setup-job-search
description: One-time setup that turns this blank kit into your own job-search system. Interviews you, builds your bullet bank from your resume, writes your config and positioning profiles, publishes your private dashboard and (with your OK) schedules the nightly lead scan. Run it first; it is safe to re-run.
argument-hint: (no arguments)
---

You are setting this kit up for the person you are talking to. Everything personal about them ends up in a handful of local files; the machinery (agents, scripts, rubric, dashboard page) is already here and is not theirs to rewrite. Work in the project root (the folder that contains `CLAUDE.md` and `config/kit.config.json`).

**Ground rules for the whole setup**
- Ask in small groups, using the `AskUserQuestion` tool when it is available. Decisions that are theirs to make (lanes, location, salary floor, schedule, how strictly years are counted, anything that creates a schedule or a published page) are asked, never assumed. Record each answer where this file says to.
- Never invent a fact about their career. Everything in the bullet bank comes from their resume text or from what they type here. Never write contact details (email, phone, address, LinkedIn URL) into any file except the resume itself.
- Do not edit their resume. Run every script exactly as written; if one prints PROBLEMS or an error, read it, fix the cause in the bank or config (not in the script), and re-run. Tell them plainly about anything you could not verify.
- Say where you are ("step 4 of 10") at the start of each step, keep each step short, and stop at the checkpoints marked **CHECKPOINT** until they say go.

## 1. Check the machine (no questions yet)

1. Confirm PowerShell: run `powershell -NoProfile -Command "$PSVersionTable.PSVersion.ToString()"`. On Windows this works. On macOS or Linux, PowerShell 7 must be installed and the command `powershell` must exist (`pwsh` is the same program: create the link with `sudo ln -s "$(which pwsh)" /usr/local/bin/powershell`). The scripts were written and tested on Windows PowerShell 5.1; say so, and if a script misbehaves on PowerShell 7, report the exact error rather than rewriting the script.
2. Check which tools you have: the built-in browser (`mcp__Claude_Browser__*`), the artifact tools (`mcp__claude-artifacts__*`, load with ToolSearch if deferred) and the scheduled-tasks tools (`mcp__scheduled-tasks__*`). If the browser is missing, reviews of LinkedIn links will need pasted job text. If the artifact tools are missing, the dashboard step is skipped (the reviews and reports still work). If the scheduled-tasks tools are missing, the nightly scan can be run by hand with `/review-resume` on pasted postings, or scheduled later.
3. Tell them in two or three lines what you found and what will therefore be skipped.
4. **Create your working files from the templates** (they are git-ignored, so nothing personal can be committed by accident). Run this once; it never overwrites a file that exists:
   ```powershell
   foreach ($p in @(@('templates/config','config'), @('templates/dashboard','dashboard'), @('templates/tracker','tracker'), @('templates/routines','routines'))) { New-Item -ItemType Directory -Force $p[1] | Out-Null; Get-ChildItem $p[0] -File | ForEach-Object { $d = Join-Path $p[1] $_.Name; if (-not (Test-Path $d)) { Copy-Item $_.FullName $d } } }
   ```
   Then check that `config/kit.config.json`, `dashboard/runs.json`, `tracker/applications.csv` and `routines/inbox.md` exist. `routines/inbox.md` is the leads inbox: tell the candidate they can drop job links there (for example the roles LinkedIn recommends to them) and the nightly scan will review them.

## 2. The resume

1. Ask them to copy their current resume (`.docx`, real bullet formatting, not typed dashes) into the project root and give you its exact file name. If the file is a PDF or Google Doc, ask them to export a `.docx` first.
2. Run `powershell -NoProfile -File tools/prepare-resume.ps1` and read `cache/resume.md`. The file name must contain the word "resume" (rename it if not): the converter and the tools find it by name. Summarize back, in plain words, the roles you see (employer or title, dates, number of bullets) and ask them to confirm it looks complete. The resume is read from `word/document.xml` only, so text boxes, headers and footers are not seen: ask whether anything important lives there.
3. Write `resume_file` in `config/kit.config.json` now.

## 3. The interview

Ask these in groups of two or three and record the answers. Offer a default for each so they can answer in one word.
1. **Name used in file names** (for example "Jordan Lee"): saved as `candidate_name`. Resumes are saved as `<name> - Resume - <Company> - <Job Title>.docx`.
2. **What they are after.** Roles they want next, level, and how much they are open to stretch roles. Then explain the two lanes and have them choose names and the mix:
   - `ic` (posture `systems-building`): hands-on and delivery roles where the work is built, run or delivered with their own hands: for example release train engineer, delivery lead, program delivery, release or platform operations, tooling and automation, technical program management.
   - `leadership` (posture `org-shaping`): director, head-of and executive roles that shape how an organization works: operating model, organization design, change, governance, running a function.
   - They may use only one lane. Set `lanes.leadership` and `lanes.ic` labels in the config to words that fit their search (for example "Director and head-of roles" and "Hands-on delivery roles"). The ids `leadership` and `ic` never change.
3. **Where**: their city or metro and what remote means for them (remote anywhere in their country, remote only in certain states, hybrid within a radius). Write one plain sentence into `scan.location_rule`.
4. **Pay floor**: the top-of-range salary at or below which they want a posting dropped. Postings that show no pay are always kept. Write `scan.salary_floor` (a number) and leave `scan.salary_rule` as it is.
5. **Schedule**: what time overnight the scan should run in their time zone (default 2 a.m.). Write `scan.schedule` ("every day at 2 a.m.") and `scan.cron` (for example `0 2 * * *`).
6. **How strictly to count years of experience.** Explain: with the strict reading (the default), a role counts toward a "years of X" requirement only when its own resume lines show X; project, program or delivery roles that never mention X earn no years, so scores are lower but harder to inflate. With the standard reading, adjacent roles count for related disciplines. If they choose standard, edit the "Strict reading" bullet in `rubric.md` (under "Experience-years math") to say adjacent roles count pro-rata, and keep everything else in it.
7. **Skip rules**: kinds of roles they never want (for example "sales", "pure software engineering", "roles below senior level", "onsite outside my area"). Write them as short sentences in `scan.skip_rules`.
8. **Extra sources** (optional): other boards they check (a local tech job board) in `scan.extra_boards`, and company career pages they care about (one URL each) in `scan.company_boards`. Explain that LinkedIn public search is always used. Offer the two switches that read employers' own sites, both off by default: `scan.use_employer_boards` (about 21,000 public job feeds) and `scan.use_career_sites` (about 5,500 larger employers' career sites); `docs/EMPLOYER_SCAN.md` explains both.

## 4. The bullet bank

0. **If `resume-bank/bank.json` already exists** (they ran `/build-my-resume` first), keep it: do not run the bootstrap again and never use `-Force`. Its bullets may carry a `coached` variant and `source: user` bullets; leave them. Show them the blocks and continue with item 2. If their resume is rough, suggest `/build-my-resume` before this step and offer to run it first.
1. Otherwise run `powershell -NoProfile -File tools/bootstrap-bank.ps1 -Docx "<resume file name>"`. It prints the blocks it found (role-1, role-2 ...). Show them the list.
2. **Remove blocks that are not roles** (education, certifications, skills, awards) from `resume-bank/bank.json`: the builder leaves paragraphs that are not in the bank exactly as they are, so removing a block protects it from ever being cut. Also check each block's `header`: it must be unique, and a block whose header is a company line and whose bullets are really several roles should be left alone, not split. Ask when unsure.
3. The first block must be their current or most recent role (the tools treat it as the main one). Tell them the block ids are `role-1`, `role-2`...; you may rename them to something readable (for example `acme-rte`) as long as bullet ids keep the same prefix and `postures.json` uses the same ids.
4. **Tag every bullet.** Propose a short tag vocabulary (15 to 25 tags) drawn from their resume, for example `agile-delivery`, `release-mgmt`, `program-governance`, `tooling`, `automation`, `metrics`, `coaching`, `vendor-mgmt`, `cost-efficiency`, `scale`, `outcome-metrics`. Set each bullet's `tags` (2 to 5) and `signal`: `leader` (people, scope, strategy), `builder` (hands-on, tools, technical) or `mixed`. Do not change any label or body text, and never add a bullet yet. Show them the vocabulary and a sample of ten tagged bullets and ask them to correct anything wrong.
5. **Prove the bank rebuilds the resume.** Run `powershell -NoProfile -File tools/build-resume.ps1 -Plan baseline -Out "tailored/baseline.docx" -Changes tailored/baseline-notes.md`, then `powershell -NoProfile -File tools/prepare-resume.ps1 -Path "tailored/baseline.docx"`, copy `cache/resume.md` to `cache/resume-baseline.md`, run `powershell -NoProfile -File tools/prepare-resume.ps1 -Force` to restore the original cache, and compare the two files (ignore the first comment line). They must be identical. If not, the difference tells you what the bootstrap misread: fix the bank, not the resume.
6. **Ask for true facts that are missing.** Resumes undersell hands-on and scope detail. Ask: "What have you done that is not on the resume but is true and would matter to a hiring manager?" Add each answer as a new bullet at the end of the right block with `"source": "user"`, a label, a body in their words, tags and signal. Tell them these are the lines tailoring can use later; they are not in the resume file yet. Only add what they state; never embellish.

**CHECKPOINT:** show the final list of blocks and bullet counts; continue when they say go.

## 5. Positioning profiles

1. Copy `resume-bank/postures.example.json` to `resume-bank/postures.json`.
2. Rewrite each posture for this person: `purpose`, `pick_when`, `emphasize_tags`, `compress_tags`, `cut_first` (use only tags that exist in their bank), `summary_stance`, and replace the `<...-block-id>` keys in `max_bullets` with their real block ids (a sensible cap per block: current role 10 to 12, older blocks 3 to 5). Keep the keys `level_rules`, `postures`, `org-shaping` and `systems-building` exactly.
3. Replace "the candidate's current level" in `level_rules[0]` with their actual current level in words (for example "Release Train Engineer").
4. If only one lane matters to them, still keep both postures but write the unused one honestly (for example "stretch roles above current level").
5. Show them both postures in plain English and get a yes.
6. Rewrite `dashboard/lanes.json` so each lane's `perspective`, `decides`, `resume_rules` and `avoid` fit their search (short, in plain words), and set each lane's `name` to the labels from the config.

## 6. Queries for the nightly scan

1. From their targets and bank, propose 8 to 12 job-title phrases per lane (title words only, the way a recruiter would title the role, including common variants, for example "release train engineer", "senior RTE", "agile delivery lead", "program delivery manager"). Explain that the scan searches by title words and then judges fit by reading each description, so a missing title variant is the main way a good role gets missed.
2. Put them in `scan.leadership_queries` and `scan.ic_queries` (empty list is fine for a lane they do not use).
3. Show the whole `scan` section back and ask for corrections.

## 7. Trial review

1. Ask them to paste one real posting they like (or a LinkedIn link). Run `/review-resume <link or file> solo` and walk through the report: score and band, credentials that qualify and do not, top fixes tagged REWORD, ADD-IF-TRUE or EARN, and the questions for them. Explain that the score is computed by a script from the graders' item grades, not by a model, and that a stretch role scoring 60 to 75 is normal.
2. Ask whether the grades look fair. If they think a grade is wrong, find the cited line in the resume together; do not change the rubric to chase a number.
3. **Record the first run on the dashboard files.** Follow step 8 of `/review-resume` for this run: add a `dashboard/runs.json` entry (order 1, `lane` from the classifier, `resume_id` `rv1`, `items`, `kind` logged, the score and the category points from `reports/<slug>.json`) and a `dashboard/resumes.json` entry `rv1` named "Your resume file" (kind Original, `run` `r1`, `current` true, `adopted` true, lane from the classifier). Add a second `current` version for the other lane only once a resume exists for it.
4. If the review finished without errors, tell them the full panel (`/review-resume <link>`) is the same flow with three independent graders and a chair, and costs several times more usage.

## 8. The dashboard

1. Explain what it is (a private page with their scores, leads, gaps and interview-story notes) and that it needs a claude.ai account with artifacts. Ask whether to create it now.
2. If yes, run the `/publish-dashboard` skill. Do not skip its page check.
3. If no, tell them step 8 of `/review-resume` and `/publish-dashboard` can be run any time; the local files keep working without it.

## 9. The nightly scan

1. Read `routines/daily-lead-scan.md` aloud in summary: where it looks, how it picks candidates (title phrases) and decides fit (the description), that it adds at most `max_new_per_night` leads, scores each solo, never applies and never edits their resume. State the usage cost honestly: roughly twenty search pages plus up to `max_new_per_night` solo reviews a night plus anything in the leads inbox, so it will use a meaningful part of their plan; they can lower `max_new_per_night`, shorten the query lists or schedule it less often.
2. **Ask before creating the schedule.** If they agree, create a scheduled task with the `mcp__scheduled-tasks__create_scheduled_task` tool: name `daily-lead-scan`, the cron from `scan.cron` (their local time zone), working folder this project's root, and the prompt: `Read routines/daily-lead-scan.md in this project and follow it exactly. Nobody is watching this run.`
3. Tell them the first run needs the right permissions: run the task once by hand from the scheduled-tasks screen while they watch, approve the prompts for the browser, PowerShell and artifact tools, and choose "always allow" for each so the 2 a.m. run is not blocked. A run that stops on a permission prompt does nothing until they open the app.
4. After that run, check `routines/last-run.md` with them: queries run, postings seen per query, leads added, anything blocked.

## 9b. Positioning check

Offer `/positioning-check` now, before they score many jobs: it shows which job type their resume reads as (for example agile), how the same experience screens against PMO, program, change, AI, product and other job types, and which master resume to build first. It never adds a fact and never replaces a title. If they have no saved postings yet, it uses the generic reference postings in `reference/positioning-profiles/` and says demand is unknown; suggest they paste 2 or 3 real postings for the types they are considering first.

## 9c. Elevator speech

Offer `/elevator-pitch`: a 20 to 30 second introduction for recruiters, one per lane, written from their bullet bank and shown on the dashboard's Interview stories tab once they approve it. It is optional and can be run any time.

## 10. Hand-over

1. Write a short `README-MINE.md` in the project root with: their lanes and labels, the files that are theirs (`config/kit.config.json`, `resume-bank/`, `dashboard/*.json`, `tracker/`, `jobs/`, `reports/`, `tailored/`), the three commands they will use daily (`/review-resume <link>`, "Mark <company> as Applied", `/publish-dashboard`) and how to add a true fact ("tell Claude: add this to my bank: ...").
2. Tell them what is not done (anything skipped in step 1), and what to do first tomorrow morning: open the dashboard, look at the leads the scan added, and ask for a full panel review on the best one.
3. Do not commit, push or share anything.
