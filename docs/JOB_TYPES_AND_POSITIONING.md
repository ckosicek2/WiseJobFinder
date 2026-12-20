# Job types and positioning

## The problem this solves

Automated first-pass screens read titles and words literally. A leader whose titles say "Release Train Engineer", "Agile Operations" or a company-specific name can be doing exactly the work a "PMO Director", "Program Director" or "Transformation Lead" posting asks for, and still be filtered out before a person reads the resume, because the words do not match. The same thing happens to a customer success leader applying to operations roles, or a product owner applying to program roles.

Two pieces in this kit address it:

1. **Job types (routing).** Every posting gets a job type. Once you build a master resume for a type, every tailored resume for that type starts from it, in that type's vocabulary.
2. **The positioning check.** It shows which type your resume reads as today, how the same experience screens against postings of every type, and how many such jobs you are actually seeing, then a coach turns that into a short, honest plan.

Neither one ever adds a fact, changes a number or replaces an official title.

## Job types

`config/job-families.json` (copied from `templates/config/` by setup) defines the types. The starter set:

| Type | What it covers |
|---|---|
| `pmo` | PMO, portfolio management, process excellence, ways of working, governance |
| `program` | Program, project and technical program management, delivery |
| `change` | Change management, transformation, organizational effectiveness, organization design |
| `ai` | AI enablement, AI adoption, AI transformation |
| `agile` | Agile delivery, coaching, scaled agile, release trains |
| `product` | Product management and product operations |
| `operations` | Business and strategy operations, chief of staff |
| `data` | Data, analytics and business intelligence leadership |
| `engineering-management` | Engineering managers and engineering leadership |
| `customer-success` | Customer success, implementation, professional services |
| `platform` | Hands-on platform, systems and tooling (the IC lane) |

Each type has:

- `title_rx`: a title rule. Rules are tried in `title_priority` order and the first match wins, so put narrow types (platform, PMO) before broad ones (change, operations).
- `terms`: words whose density in the posting confirms or questions the title.
- `search_queries`: phrases for finding postings of that type.
- `lane`: a hint (`leadership` or `ic`).
- `master`, `master_plan`, `master_file`: empty until you build a master resume for the type.

Add, rename or remove types freely. After any change to a title rule, run:

```powershell
powershell -NoProfile -File tools/test-job-families.ps1
```

It checks every case in `tests/job-family-fixtures.json` (title in, expected type out). When a title is mislabelled, add a case first, then fix the rule until every case passes.

### How a posting gets its type

1. `tools/classify-family.ps1 -Job jobs/<job>.md -Write` labels it from the title and the term density and writes `jobs/<job>.family.json` (`family_source: rules`). With `-Screen`, it also runs the mini screener against every master resume you have built and records which one screens best. `-All -Write` labels every saved posting; add `-Leads` to put the type on the dashboard's leads.
2. The lane classifier agent reads that file and decides on meaning (`family_source: agent`), saying when it overrules the rules.
3. Your own instruction wins: set `"family_source": "user"` and the type in `jobs/<job>.lane.json`.

### How the type picks the resume

For a leadership posting, `/review-resume` step 6 gives the executive editor the master plan of the job's type as its baseline. `tools/make-family-plan.ps1 -Job jobs/<job>` copies that master plan (headline, summary, strengths line, title descriptors, every block), swaps in the editor's pillars and optional overrides, and writes `jobs/<job>.resume-plan.exec.json`. With no master for the type, it falls back to the tailor's plan for the job. The builder's checks still apply to everything (no new numbers, no participatory wording, at most 8 pillars, dates kept).

## The positioning check

Run `/positioning-check` (it is offered at the end of setup and on first run). Under the hood:

```powershell
powershell -NoProfile -File tools/positioning-check.ps1 -Out reports/positioning/positioning-<date>.md
```

It reports, for your resume (or several, to compare versions):

- **Reads as:** the type your headline and role titles signal.
- **Screens as:** the mini screener's average score, title match, required-term coverage, pass rate and knockout rate against postings of every type: your own saved postings of that type plus three generic reference postings per type in `reference/positioning-profiles/` (written for the kit, not real postings). A type tested on only one or two postings is marked "too few to compare".
- **Demand:** how many of your saved postings fall in each type, and expected passes (demand x pass rate). A type can screen well and have very few openings. With no saved postings, the report says demand is unknown and lists search phrases per type.
- **Words most often missing:** vocabulary the postings use that your resume does not. These are questions to check against your real experience, never words to paste in.
- **What happened after you applied:** once you log outcomes with `tools/log-outcome.ps1`, replies and positive replies by job type and by resume used (groups under 5 are too few to read).

The `resume-positioning-coach` agent then writes `reports/positioning/advice-<date>.md`: where your experience genuinely fits (with the resume lines that show it), the positioning gap, and ranked moves:

1. A headline in the target type's vocabulary, from true facts only.
2. A short descriptor beside an official title (for example `Release Train Engineer | Program Delivery Lead`), only where that role's own lines support it, and only after you confirm it. The builder enforces that the official title text stays.
3. Which master resume to build first and second, and which types to avoid.
4. Rewording of existing lines (same facts, same numbers).
5. Questions (ADD-IF-TRUE) and gaps wording cannot fix (EARN: years minimums, credentials, domain).

## Building a master for a type

1. Confirm the descriptors and answer the questions; new true facts go into the bank as `"source": "user"` bullets.
2. Write a plan for the master: copy an existing plan, reorder pillars toward the type, add `role_headers` (`block`, `from` = the exact header text, `to` = the same text plus the descriptor), a `headline`, `summary_bullets` and a `technologies` line (`technologies_label` sets its label, for example "Core strengths").
3. Build it with `tools/build-resume.ps1`, read the build notes, and score it as a draft (`-NoLog`) on one or two postings of that type.
4. Set `master`, `master_plan` and `master_file` for the type in `config/job-families.json`. Re-run `/positioning-check` to compare the master with your old resume.

## Honest limits

- The mini screener (`tools/screen-sim.ps1`) imitates a literal first-pass screen: title words, years dated to roles whose titles match, required terms. Real applicant systems are proprietary and also use application questions the resume never sees. It is uncalibrated until you log outcomes; treat its numbers as a comparison between your own resume versions, not as a prediction.
- Screen grades and positioning results never change a match score.
- Title rules are English and pattern-based. They will mislabel some titles; that is what the test cases and the agent's second opinion are for.
- A descriptor helps a literal screen, and some recruiters dislike them. Keep it short, true to the role's own lines, and optional.
