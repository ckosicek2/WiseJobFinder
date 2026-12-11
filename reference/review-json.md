# review.json, requirements file and panel fields

Shared reference for the agents that write the review JSON (`resume-reviewer` alone, or `resume-adjudicator` after the panel). `tools/score-review.ps1` reads the review JSON, does all the arithmetic and renders the report; agents only grade.

## review.json

```json
{
  "date": "2026-01-15",
  "company": "Acme",
  "title": "Senior Release Train Engineer",
  "location": "Anytown, ST (or Remote)",
  "url": "https://www.linkedin.com/jobs/view/0000000000/",
  "job_file": "jobs/acme-senior-rte-....md",
  "requirements_file": "jobs/acme-senior-rte-....requirements.json",
  "resume_file": "Your Name - Resume.docx",
  "report_file": "reports/acme-senior-rte_2026-01-15.md",
  "verdict": "2-3 sentences: can this candidate credibly apply, and what decides it.",
  "confidence_note": "Optional. Use it if the posting looks truncated or dates are missing.",
  "category_notes": { "A": "one line", "B": "one line", "C": "one line", "D": "one line" },
  "years": { "item": "A1", "required": 12, "relevant": 8.0, "best_case": 8.9,
             "calculation": "Dates, overlaps and assumptions in a sentence or two.",
             "roles": [ { "role": "...", "dates": "...", "counted": "Yes/No", "note": "..." } ] },
  "grades": [
    { "id": "B1", "status": "Met", "evidence": "Quote or tight paraphrase (role) in at most 30 words." },
    { "id": "B2", "status": "Partial", "evidence": "...", "tag": "release-management", "fix_type": "EARN",
      "how_to_close": "One concrete, honest sentence." }
  ],
  "e": { "score": 0.85, "why": "...", "tag": "quantified-org-outcomes", "fix_type": "REWORD", "how_to_close": "..." },
  "f": { "score": 0.40, "why": "...", "tag": "posting-terminology-alignment", "fix_type": "REWORD", "how_to_close": "..." },
  "credentials": {
    "note": "e.g. The posting lists no degree, license or certification requirement.",
    "required": [ { "requirement": "...", "level": "Required/Preferred", "status": "...", "evidence": "..." } ],
    "listed": [ { "credential": "...", "counts": "...", "notes": "complete, expired, naming" } ]
  },
  "integrity_flags": [ "Raised as questions, not accusations." ],
  "changes_since_last": { "previous_score": 44, "bullets": [ "Closed: ...", "Did not move: ...", "New or worse: ..." ] },
  "fixes": [ { "tag": "EARN", "text": "...", "items": [ { "id": "B2", "to": "Met" }, { "id": "F", "to": 0.7 } ] } ],
  "confirm": [ "Optional. Defaults to the requirements file's attestation list." ],
  "questions": [ "Things that may be true but are not on the page." ],
  "plan_file": "jobs/<job-file-name-without-.md>.resume-plan.json",
  "panel": { "merge_file": "reports/panel/<slug>.merge.json",
             "rulings": [ { "id": "B2", "reason": "At most 25 words: why the chair ruled this way." } ] }
}
```

- Every item in the requirements file needs exactly one grade. Met and Partial need evidence. Partial and Missing need `tag`, `fix_type` and `how_to_close`. E and F need those too when their score is below 1.
- `years` applies to the one item that tests a minimum number of years. The script sets that item's status from `relevant` against `required` using the rubric's threshold. `item` and `required` default to the requirements file's `years` block.
- `fixes[].items` ties a fix to the graded items it would change: use a requirement id with `to` set to Met or Partial, or `"E"` / `"F"` with `to` set to a 0-1 score. A fix with no `items` still appears, without an estimate. Order does not matter; the script ranks by estimated gain.
- `integrity_flags`: unexplained gaps over 6 months, overlapping full-time roles, seniority that does not fit the timeline, a skill claimed with no role that could have used it, inconsistent dates or titles, vague employers, summary claims that nothing below supports. Say what to confirm, without accusing.
- `changes_since_last` only when an earlier review of the same job file exists. Score the current resume on its own evidence first, and only then read the earlier report and `tracker/applications.csv` (for `previous_score`). Be skeptical of new claims: credit only what the page shows, and flag any that is vague, unquantified or inconsistent with the rest of the resume.
- `tag` is a kebab-case name for the underlying capability, not the posting's wording. Before choosing tags, use the existing ones in `tracker/gaps.csv` whenever the gap is the same capability; that is how repeats get counted. Create a new tag only when none fits, in 1-4 words (for example `release-management`, `operating-model-design`, `years-of-experience`).
- `how_to_close` is one concrete, honest sentence on what real work or evidence would close the gap, preferably something the candidate can do in their current job. Never suggest claiming experience they lack.
- `panel` is only for the chair after a panel run. Every item in the merge file's `disputed` list needs a ruling with a reason; the script computes which lens each ruling upheld.
- `plan_file` is the resume plan the tailor wrote (`jobs/<job>.resume-plan.json`; its schema is in `.claude/agents/resume-tailor.md` and the header of `tools/build-resume.ps1`). Set it whenever the prompt gives one. The script renders it as the "Resume edit plan" section and checks that every bullet id exists in `resume-bank/bank.json`.

## Requirements file

`jobs/<job-file-name-without-.md>.requirements.json` freezes how a posting was itemized, so a re-review is scored on identical items and any score change reflects the resume, not a different reading of the posting. Shape:

```json
{
  "job_file": "jobs/....md",
  "frozen_on": "YYYY-MM-DD",
  "years": { "item": "A1", "required": 12 },
  "items": [
    { "id": "A1", "text": "...", "category": "A", "importance": 2, "knockout": true }
  ],
  "attestation": ["items that go under Confirm on the application"]
}
```

`years` names the one item that tests a minimum number of years and the minimum (use the low end of a range). Omit it if the posting states no minimum. Item rules (categories, importance, knockouts, attestation items) are in `rubric.md`.

## Lens file (panel lenses only)

Each lens writes one compact file, `reports/panel/<slug>.<lens>.json`:

```json
{
  "lens": "optimist",
  "grades": [ { "id": "B1", "status": "Met", "ev": "At most 20 words citing the resume line (role)." } ],
  "e": { "score": 0.85, "why": "At most 15 words." },
  "f": { "score": 0.40, "why": "At most 15 words." },
  "years": { "relevant": 8.0, "why": "At most 25 words: which roles you counted, with dates." },
  "case": "At most 40 words: your strongest argument.",
  "notes": [ "At most 5 notes, each at most 20 words." ]
}
```

One grade per requirement id, in the file's order. Met and Partial need `ev`. Include `years` only if the requirements file has a `years` block (the optimist lens never includes it: it judges skills only and ignores years and dates).
