---
name: interview-debrief
description: After an interview, turn the user's own notes into a debrief: what was asked against what was prepared, where answers were thin and which true fact would have helped, new facts to confirm for the bullet bank, and a draft follow-up note. Records the interview as done. Drafts only; nothing is sent.
argument-hint: <company or jobs/file.md> (then paste or dictate your notes)
---

Debrief the interview for `$ARGUMENTS`.

## 1. Collect

- Resolve the job (job file, review, prep plan `interview/<slug>.md` if it exists).
- Ask the user for their notes in their own words: what was asked, how it went, who was there (roles only, never names), what was said about next steps and dates. Save them to `interview/<slug>.debrief.notes.txt` (private: never copy into `jobs/`, `reports/` or the dashboard).
- Record the interview as done: `powershell -NoProfile -File tools/log-interview.ps1 -Company "<company>" -Date <date> -Status done -Note "<one line, no names>"`. If it was not recorded before, give `-Title`, `-Round`, `-Format` and `-With` too.

## 2. Write the debrief

Launch the `interview-coach` agent in debrief mode (`model: sonnet`, `effort: medium`; if the agent type is not loaded yet, use a general-purpose agent told to read and follow `.claude/agents/interview-coach.md`, Debrief mode section). Its prompt starts with the word "debrief" and gives the notes file, the prep plan path, the job file, the review JSON, the resume text path and the output path `interview/<slug>.debrief.md`.

## 3. Check and report

Run `powershell -NoProfile -File tools/check-draft-facts.ps1 -Draft interview/<slug>.debrief.md -Review reports/<slug>.review.json -Resume <the resume text path> -Extra interview/<slug>.debrief.notes.txt`. Link `interview/<slug>.debrief.md`. List the new facts the coach asks about; only on the user's yes add each to `resume-bank/bank.json` as a `"source": "user"` bullet. Offer to log any next-step date as a follow-up (`tools/log-outcome.ps1 -Note`). The follow-up note is a draft: the user sends it.
