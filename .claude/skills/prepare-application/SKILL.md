---
name: prepare-application
description: Draft the written parts of one application (cover letter, answers to common application questions, and an outreach note to a referral or recruiter) for a job that already has a review, from true facts only, then check every number in the draft against the bullet bank. Drafts only: nothing is sent, submitted or filled in.
argument-hint: <jobs/file.md or report slug> [referral: <who, by role>]
---

Prepare the written application material for the job in `$ARGUMENTS`. It is a draft for the user to read and edit: never send, submit, fill in a form field, or contact anyone.

## 1. Find the job and its review

- Resolve the argument to a job file in `jobs/` and the review slug in `reports/` (`reports/<slug>.review.json`). If the job has no review yet, say so and run `/review-resume` first (the drafts depend on its grades and lane).
- Run `powershell -NoProfile -File tools/check-posting.ps1 -Path <job file> -Verdict` and keep the verdict line. A WARN means: tell the user, and pass the line to the writer.
- Note the lane (`jobs/<job>.lane.json`) and which resume text the review judged: an IC job was judged on `cache/resume-ic-<slug>.md`; a leadership job on `cache/resume.md`.

## 2. Company brief (only if useful)

If `research/<company>.md` does not exist and the user wants a sharper letter, offer `/company-brief <company>` first. Do not block on it.

## 3. Write the drafts

Launch the `application-writer` agent (`model: sonnet`, `effort: medium`; if the agent type is not loaded yet, use a general-purpose agent told to read and follow `.claude/agents/application-writer.md`). Its prompt: the job file, the requirements file, the review JSON, the resume text path, `resume-bank/bank.json`, the company brief path if it exists, the integrity line, the contact's role if the user gave one (never a name unless the user typed it), and the output path `applications/<slug>.md`.

## 4. Check the facts

Run `powershell -NoProfile -File tools/check-draft-facts.ps1 -Draft applications/<slug>.md -Review reports/<slug>.review.json -Resume <the resume text path>`. If it prints FACTS FAIL, send the writer one follow-up naming the numbers (or fix the line yourself) and re-run until it passes. Say plainly which words it flagged for the user to read.

## 5. Tell the user

Give a clickable link to `applications/<slug>.md`, the cover letter's word count, the outreach note's character count, and the questions the writer needs answered (gaps against must-haves, notice period). Remind them: location, travel, on-call and work authorization are theirs to answer on the application. Do not add the drafts to the dashboard; they hold personal wording. Never copy contact details into the drafts.
