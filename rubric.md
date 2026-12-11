# Resume ↔ Job Match Scoring Rubric (v1)

The `resume-reviewer` agent reads this file on every run. Edit the weights or rules here to tune scoring; no other file needs to change. Weights must sum to 100.

## Categories

| ID | Category | Weight | What goes in it |
|----|----------|--------|-----------------|
| A | Must-have credentials & requirements | 30 | Anything the posting states as required / must / minimum that can be checked as a fact: degree, licenses, certifications, clearance, minimum years of experience |
| B | Core skills & tools | 25 | Required hard skills, tools, languages, platforms, methodologies, domain knowledge |
| C | Experience relevance | 25 | Duties and scope the candidate has actually performed versus the role's duties: seniority/level, team size or budget, industry/domain, recency (the last 5 years count most). Include soft skills only when the posting stresses them and the resume shows evidence |
| D | Preferred qualifications | 10 | Everything labelled preferred / nice to have / bonus / a plus |
| E | Evidence strength | 5 | Are claims backed by metrics, scale, outcomes and named technology, or only "responsible for..."? |
| F | Terminology alignment | 5 | Does the resume use the posting's own wording for titles, skills and tools, so keyword/ATS matching works? |

## Requirement items

Break the posting into atomic items (typically 8–25 total). Merge near-duplicates. Ignore boilerplate (EEO statements, benefits, company blurbs). Assign each item to A, B, C or D, and an **importance**:

- **2 = core**: in the job title or summary, repeated several times, or flagged "required" / "must".
- **1 = normal**: everything else.

## Credit per item

| Credit | Value | When |
|--------|-------|------|
| Met | 1.0 | The resume shows it directly, or through a clear equivalent (PostgreSQL ⇒ SQL, BSN ⇒ bachelor's degree, PMP ⇒ project-management certification), **and you can cite the evidence**. For years of experience: relevant years ≥ the stated minimum. |
| Partial | 0.5 | Adjacent or transferable (Tableau when the posting asks for Power BI); listed only in a skills section with no supporting use in any role; mentioned only for a role older than ~7 years; credential in progress or expected; credential expired; years of experience ≥ 75% but < 100% of the minimum; degree in a related but different field |
| Missing | 0 | Not on the resume, or years of experience < 75% of the minimum |

"Missing" means *not evidenced on the page*. It does not mean the candidate lacks it. Report those separately as questions for the candidate.

If the posting says "or equivalent experience" (or similar), a degree requirement is Met by relevant experience ≥ the stated equivalency. If it says nothing, there is no equivalency.

## Attestation items (not scored)

Some requirements only the candidate can attest to, and resumes do not normally state them: work authorization or visa sponsorship, willingness to relocate or travel, onsite/hybrid acceptance, background or drug screening. Do **not** score these, count them as Missing, treat them as knockouts, or log them as gaps. List them in the report under "Confirm on the application". The one exception is a resume that states something contradicting the requirement (for example "requires sponsorship"), which is Missing.

## Computation

`tools/score-review.ps1` implements this section. It reads the category weights, credit values, knockout cap, score bands and years threshold from this file, so change the numbers here freely. It finds them by layout, so keep the table layouts and the phrases "cap the total at **NN**" and "years of experience >= NN% but". If you change the formulas themselves (not just the numbers), update the script too.

For categories A–D:

`earned = weight × Σ(importance × credit) ÷ Σ(importance)`

For E and F, score 0–1 holistically with a one-line justification, then `earned = weight × score`.

`total = Σ earned ÷ Σ weights of categories that applied × 100`

If a category has no items (for example the posting lists nothing as preferred), leave it out of both sums instead of awarding free points. Round the final score to a whole number. Show the arithmetic in the report.

## Knockout cap

A **knockout** is a requirement the posting states as mandatory that is formal or binary: a required license, certification, clearance, a degree with no stated equivalency, or an explicit minimum number of years.

- Knockout **Missing** → cap the total at **70**, and say the resume is likely to be filtered out.
- Knockout **Partial** → no cap, but flag it prominently.

## Bands

| Score | Meaning |
|-------|---------|
| 90–100 | Strong match. Apply as is. Rare. |
| 75–89 | Good match. Small tailoring will help. |
| 60–74 | Moderate. A stretch candidacy; needs tailoring and a strong cover story. |
| 40–59 | Weak. Real gaps. |
| < 40 | Poor fit for this role. |

Calibration: a well-qualified candidate usually scores 75–85. Do not inflate. A score above 90 should mean there is almost nothing to fix.

## Experience-years math

- Count only roles relevant to the requirement being tested, not total career length.
- Strict reading (the default; the candidate can relax it in the setup interview, which edits this bullet): a role counts toward a discipline-specific years requirement only when its own resume lines show work in the posting's named disciplines (for example release management, change management, operating model, resource planning). Project or program management roles are adjacent: they do not count as related years unless their lines show that work, and adjacency earns no partial years. The reviewer's `years.relevant` must follow this rule; `years.best_case` may show a more generous reading for information only.
- Use the dates on the resume. "Present" means today's date.
- Overlapping roles are not double-counted. Gaps are not counted.
- Internships and part-time roles count pro-rata only if the resume gives hours or the posting allows it. Otherwise say the assumption.
- Always show the calculation (e.g. "Acme 2019-03→2022-06 = 3.3 yrs + Beta 2022-07→Present = 4.4 yrs → 7.7 yrs of relevant work").

## Credential validation checks

Validation means checking each credential against the posting and against the document itself. It cannot confirm that an issuer or school actually granted it. For each credential on the resume, note:

- Does it satisfy a stated requirement, an equivalency, a preferred item, or nothing in this posting?
- Is it complete (name, issuer, date; license/cert ID where relevant)?
- Is it expired, expiring within 12 months, or only in progress?
- Does the name match the posting's wording (e.g. "Security+" vs "CompTIA Security+ ce")?

## Integrity flags

Flag, without accusing: unexplained gaps over 6 months; overlapping full-time roles; seniority that does not fit the timeline (title vs. years since graduation); a skill claimed with no role that could have used it; inconsistent dates or titles; vague employers; claims in the summary that nothing below supports.
