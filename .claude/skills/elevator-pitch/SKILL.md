---
name: elevator-pitch
description: Write or refresh the user's elevator speech for recruiters, one per resume lane (leadership and hands-on IC), from their own true facts and in plain words a non-specialist recruiter understands. Checks every number against the bullet bank, waits for the user's approval, then saves it to dashboard/pitch.json and shows it on the dashboard's Interview stories tab. Never invents a fact.
argument-hint: [leadership | ic | both] [what you want to be known for, optional]
---

Write the user's elevator speech for `$ARGUMENTS`. With no lane named, write the lane they are working in; when that is unclear, do `leadership` first and offer the other. Each lane gets its own speech, and the lanes never mix.

## 1. Read the facts

- `resume-bank/bank.json`: the only source of claims and numbers.
- The resume that lane sends out. Leadership: the master of the default job type in `config/job-families.json` (`default_family`, `master_file`), or the resume named in `config/kit.config.json` (`resume_file`) if no master is set. IC: the version marked `current` for `ic` in `dashboard/resumes.json`, or the bank's hands-on bullets if there is none.
- `config/kit.config.json` (the lane labels and target roles, if setup recorded them), `dashboard/lanes.json` (how the lane is read) and `dashboard/pitch.json` (the current speech, if any). If the user already has a speech, start from it and change only what they asked for.

Ask only what the files cannot answer, in one short message: which roles they want to hear about, and how open they are outside them. Do not ask again for anything the files or the conversation already say.

## 2. Draft it

Aim for 50 to 75 spoken words (about 20 to 30 seconds). Four parts, in this order:

1. **What they do, in plain words**, with one true measure of scale.
2. **A comparison** a recruiter outside the field already understands ("picture a ... except ...").
3. **What sets them apart**: one result or one thing they own, not a list.
4. **What they are looking for**, as kinds of work rather than one narrow title.

Rules:

- True facts only. Every number is already in the bank. Never strengthen a verb beyond the bank's own ("used" stays "used", "co-led" stays "co-led"), and never replace an official title.
- Write for the ear: short sentences, first person, contractions. No acronym or internal term unless the sentence explains it.
- No contact details, no pay, no reason for leaving, nothing negative about an employer, and nothing about age or any other protected characteristic.
- No filler ("passionate", "results-driven", "proven track record").

With it, write three short supporting lines: `audience` (who it is for and how to use it), `terms` (the words recruiters search on for this lane, comma-separated, only ones the experience truthfully supports), and `avoid` (titles that pull the wrong roles; may be blank).

Offer two versions with different openings the first time, and say which one you recommend. For a refresh, show one.

## 3. Check it

Write the draft to `drafts/elevator-pitch-<lane>.md` (the speech only) and run:

`powershell -NoProfile -File tools/check-draft-facts.ps1 -Draft drafts/elevator-pitch-<lane>.md -Resume cache/resume.md`

Run `powershell -NoProfile -File tools/prepare-resume.ps1` first if `cache/resume.md` does not exist. Fix any number it cannot find, then re-run until it prints FACTS OK. The script checks numbers only, so check each claim against its bullet yourself.

## 4. Get the user's approval

Show the speech, its word count, and the bank bullets behind each claim. Ask them to read it aloud once, and to approve or edit it. Never save a speech they have not approved. Their own wording wins, but if an edit adds a fact or number that is not in the bank, confirm it is true and add it to the bank as a `"source": "user"` bullet first, then run step 3 again.

## 5. Save and publish

1. In `dashboard/pitch.json` (copy it from `templates/dashboard/pitch.json` if it does not exist), replace the row for that lane (or add it): `lane` (`leadership` or `ic`), `audience`, `speech` (no surrounding quotation marks), `terms`, `avoid`, `bullets` (the bank ids behind it, comma-separated) and `updated` (YYYY-MM-DD). Leave the other lane's row alone. Keep the file UTF-8.
2. Run `powershell -NoProfile -File tools/dashboard-sync.ps1`. Fix any `WARNING: pitch` line first: a number that is not in the bank, a speech over 90 words, or a row held back because it looks like it contains contact details.
3. Publish the `pitch` dataset the way step 8 of `/review-resume` publishes any other (upload, `merge` on `datasets/pitch`, `-Record`, then read the page check). If the artifact has no `datasets/pitch` document yet, write it with op `set` from the `pitch` entry in `dashboard-page/datasets.manifest.json`. If there is no dashboard yet, skip this step: the speech is saved locally and `/publish-dashboard` picks it up.

## 6. Tell the user

Give the final speech, its word count and rough speaking time, and where it shows (Interview stories tab, in that lane). If the other lane has no speech yet, say so in one line.
