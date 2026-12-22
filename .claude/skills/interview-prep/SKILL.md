---
name: interview-prep
description: Build an interview preparation plan for one job from its review, the resume text and the interview story bank: likely questions with the true story to use, honest answers to the gaps, questions to ask them, and a red-flag check of the posting. Prepares; the candidate speaks in their own words.
argument-hint: <jobs/file.md or report slug>
---

Prepare interview material for the job in `$ARGUMENTS`.

## 1. Find the job and its review

Resolve the argument to the job file in `jobs/` and its review (`reports/<slug>.review.json`). If there is no review, run `/review-resume` first. Run `powershell -NoProfile -File tools/check-posting.ps1 -Path <job file> -Verdict` and keep the line.

## 2. Gather what the coach reads

The lane (`jobs/<job>.lane.json`), the resume text the review judged (an IC job: `cache/resume-ic-<slug>.md`; leadership: `cache/resume.md`), `dashboard/stories.json`, `resume-bank/bank.json`, `reports/screen/<slug>.screen.json` if present, `research/<company>.md` if present, and `dashboard/leads.json` for repost or closed flags (run `powershell -NoProfile -File tools/detect-reposts.ps1` for a current list if it exists).

Also read the user's saved story notes if useful: `db_list` on `data/users/<id>/jobhunt/storyprog` (`db_whoami` gives the id). These are the user's own words; use them to mark which stories are ready, and never copy them into the bullet bank.

## 3. Write the plan

Launch the `interview-coach` agent (`model: sonnet`, `effort: medium`; if the agent type is not loaded yet, use a general-purpose agent told to read and follow `.claude/agents/interview-coach.md`) with those paths, the integrity line, which story ids the user has marked ready, and the output path `interview/<slug>.md`.

## 4. Check and report

Run `powershell -NoProfile -File tools/check-draft-facts.ps1 -Draft interview/<slug>.md -Review reports/<slug>.review.json -Resume <the resume text path> -Extra dashboard/stories.json`. Fix any number it cannot support. Give the user a clickable link to `interview/<slug>.md`, the red-flag verdict in one line, and the story notes still to write. If an interview is booked, record it so the dashboard shows the countdown and whether prep exists: `powershell -NoProfile -File tools/log-interview.ps1 -Company "<company>" -Title "<title>" -Date <YYYY-MM-DD> -Time <HH:MM> -Round "<round>" -Format <phone|video|onsite> -With <interviewer role, never a name> -Prep <slug> -Ics` (it also sets the application stage and writes a calendar file the user can open, `interview/<company>-<date>.ics`). After the interview, offer `/interview-debrief`; for a mock session beforehand, offer `/interview-practice`.
