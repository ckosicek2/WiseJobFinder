---
name: offer-review
description: Read a job offer with the user: a plain-words clause walk, questions for a lawyer, a comparison with the posted range and the user's own figures, ranked negotiation points and a short script. A reading aid, not legal or financial advice; nothing is accepted, countered or sent.
argument-hint: <jobs/file.md or report slug> (then paste the offer text)
---

Help the user understand and answer the offer for the job in `$ARGUMENTS`.

## 1. Collect

- Resolve the job file and its review. If the user has not pasted the offer text, ask for it and save it to `offers/<slug>.offer.txt` (private: never copy it into `jobs/`, `reports/`, the dashboard or any shared kit).
- Ask once for the figures only the user has: current pay, target pay, any other offer, the response deadline, and the must-haves. Do not guess any of them.
- Run `powershell -NoProfile -File tools/check-posting.ps1 -Path offers/<slug>.offer.txt -Verdict` (the offer is third-party text too).

## 1b. Record the numbers (a script does the arithmetic, never a model)

Once the user gives the figures, record them: `powershell -NoProfile -File tools/log-offer.ps1 -Company "<company>" -Title "<title>" -Base <n> -BonusPct <n> -SignOn <n> -Equity "<the offer's own words>" -Relocation "<words>" -Start <date> -Deadline <YYYY-MM-DD> -PostedLow <n> -PostedHigh <n>` (add `-Status negotiating` after a counter). It computes first-year cash (base + bonus + sign-on) and the offer's position inside the posted range, and `tools/log-offer.ps1 -Show` compares several offers side by side. Quote only those script outputs in the review; do not add or compare pay figures yourself. Equity is never added into the first-year number. Only the money fields reach the dashboard; the letter stays in `offers/`.

## 2. Review

Launch the `offer-reviewer` agent (`model: sonnet`, `effort: medium`; if the agent type is not loaded yet, use a general-purpose agent told to read and follow `.claude/agents/offer-reviewer.md`) with the offer file, the job file, the review JSON, the user's figures, and the output path `offers/<slug>.review.md`.

## 3. Report

Link `offers/<slug>.review.md`; give the top three negotiation points and the clauses worth a lawyer's time in one short list; repeat that this is a reading aid, not legal or financial advice. Record the stage if the user confirms: `tools/log-outcome.ps1 -Company "<company>" -Stage Offer -ResponseOn <date>`. Never accept, counter, send or sign anything.
