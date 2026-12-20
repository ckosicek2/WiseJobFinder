---
name: positioning-check
description: Checks whether your resume is positioned for the job type your experience actually fits. Shows which type your resume reads as today (for example agile, PMO, program, change, AI, product, operations, data, engineering management, customer success or hands-on platform), screens it against sample postings of every type, weighs that by how many such jobs you are actually seeing, and has a coach explain where the same true experience would pass filters better - descriptors beside official titles, which master resume to build first, honest rewording and questions. Never adds a fact and never edits your resume. Offered on first run and any time you ask "am I positioned right?"
argument-hint: "[<resume .docx or .md> ...]  (default: the resume named in config/kit.config.json; give two or more to compare versions)"
---

Strong candidates are often rejected before anyone reads their work because their titles and wording come from one discipline (agile, Scrum, a company-specific title) while employers screen for another name for the same work (PMO, program management, transformation). This skill measures that gap for any resume and turns it into a short, honest plan. Work in the project root.

**Ground rules**
- Never invent a fact. The screener's missing words are questions, never edits. Official titles are never replaced; a descriptor may be added beside one only after the candidate confirms it.
- Screen scores come from `tools/screen-sim.ps1`, an imitation of a literal first-pass screen. It is uncalibrated until outcomes are logged. Screen scores are not match scores and never change one. Say so once in the reply.
- No contact details in any output. No agent considers age or any other protected characteristic.
- Agents run at `model: sonnet`, `effort: medium`.

## When it runs
- **First run:** when a session starts, a resume is present and `reports/positioning/` has no `.json` yet, offer this check before scoring jobs. `/setup-job-search` (step 9b) and `/build-my-resume` offer it too.
- **On request:** "am I positioned right", "why am I being rejected", "should I target PMO instead", or `/positioning-check`.
- **After you build a master resume** for a job type, to check it and to update `config/job-families.json`.

## 1. Inputs
1. Resume(s): the arguments, else `resume_file` in `config/kit.config.json`. Two or more resumes give a side-by-side comparison (useful for "old framing vs new framing").
2. Postings: the check uses your saved postings that `tools/classify-family.ps1` has labelled (newest first, up to `-Sample` per type) plus the generic reference postings in `reference/positioning-profiles/` (three levels per type; not real postings). If `jobs/` has postings without a `.family.json`, run `powershell -NoProfile -File tools/classify-family.ps1 -All -Write` first.
3. **No saved postings yet?** Ask the candidate which two or three job types they are considering and to paste 2 or 3 real postings for each (or a LinkedIn link, read with the browser as `/review-resume` step 1 does). Save each to `jobs/<company>-<title>-<YYYY-MM-DD>.md` with the source on the first line, run `powershell -NoProfile -File tools/check-posting.ps1 -Path <file> -Verdict` if the kit has it, and label them with `tools/classify-family.ps1 -All -Write`. If they would rather not, run the check anyway: the report then says demand is unknown and lists search phrases per type.

## 2. Measure
Run `powershell -NoProfile -File tools/positioning-check.ps1 [-Resume "<file>"] -Out reports/positioning/positioning-<YYYY-MM-DD>.md`. For several resumes, call it in-process from a scratch `.ps1` with `& tools/positioning-check.ps1 -Resume @('a.docx','b.docx') ...` (`-File` cannot pass an array). It writes the `.md` table and a `.json` beside it: what the resume reads as, average screen, title match, required-term coverage, pass and knockout rates, your postings of each type (demand), expected passes (demand x pass rate), the words most often missing, and replies by job type and resume once outcomes are logged. With many saved postings it can take a few minutes; run it in the background then.

## 3. Advise
Prepare the resume text (`powershell -NoProfile -File tools/prepare-resume.ps1`, or `-Path "<file>"` then copy `cache/resume.md` to `cache/resume-positioning-<n>.md` and restore with `tools/prepare-resume.ps1 -Force`). Launch `resume-positioning-coach` (`model: sonnet`, `effort: medium`; if the agent type is not loaded yet, a general-purpose agent told to read and follow `.claude/agents/resume-positioning-coach.md`) with: the `.json` path, the resume text path, `config/job-families.json`, `resume-bank/bank.json` if it exists, any goal the candidate stated, and the output path `reports/positioning/advice-<YYYY-MM-DD>.md`.

## 4. Tell the candidate
In a few lines: what the resume reads as, which job type the experience screens best for and how many such jobs they are seeing, the positioning gap (or that there is none), the top two moves and the questions. Link both files (`[positioning table](reports/positioning/...)`, `[advice](reports/positioning/...)`).

## 5. Next steps (only with the candidate's yes)
1. **Confirm descriptors and answer questions.** True new facts go into the bank as `"source": "user"` bullets.
2. **Build the recommended master.** Write a plan for it (start from a copy of an existing plan in `resume-bank/plans/` or the newest `jobs/*.resume-plan.exec.json`, reorder pillars toward the type, add the confirmed `role_headers` descriptors and a headline and strengths line in that type's vocabulary), build it with `tools/build-resume.ps1`, check it with the builder's own checks, and score it as a draft (`-NoLog`) on one or two postings of that type.
3. **Route jobs to it.** Set `master`, `master_plan` and `master_file` for that type in `config/job-families.json`. From then on every leadership job of that type starts from this master (`tools/make-family-plan.ps1`, `/review-resume` step 6).
4. **Close the loop.** Log every reply and rejection with `tools/log-outcome.ps1`, and run this check again after 10 to 20 applications: the "What happened after you applied" section shows whether the repositioned resume gets more replies than the old one. Groups under 5 are too few to read.
