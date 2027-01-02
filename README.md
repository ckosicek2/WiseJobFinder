# Job Search Command Center

A job-search system that runs inside Claude Code. You give it job postings; it scores your resume against each one (0 to 100) the way a skeptical hiring panel would, tells you exactly which gaps cost points and which of them you can close with a true fact, builds a tailored resume for each role from your own bullet bank, tracks your weak spots across every review, and keeps a private dashboard of it all. Overnight it also goes looking for new roles that fit you and scores those too, so you wake up to a short, ranked list.

This repository holds only the machinery. It contains nothing about any person: the first thing it does is interview you and build your own files.

> **Status:** a working starter kit built for one person's search and generalized for others. It has been smoke-tested on Windows (bank bootstrap, baseline rebuild, scoring arithmetic, resume saving, dashboard export, and a first dashboard publish). The nightly schedule and a first review on a stranger's resume have not been run end to end by anyone but the original author. Expect to report a rough edge or two.

## What you need

- **Claude Code desktop app** (the "Code" tab), signed in to a plan with enough usage. A full three-grader review of one posting is roughly six agent runs; the nightly scan is about twenty search pages plus up to eight single-grader reviews. Start with `solo` reviews and a small `max_new_per_night`.
- **PowerShell.** Windows works out of the box (the scripts were written for Windows PowerShell 5.1). On a Mac or Linux, install PowerShell 7 and make the command `powershell` exist (`sudo ln -s "$(which pwsh)" /usr/local/bin/powershell`); that path is untested.
- **Your resume as a `.docx`** with real bullet formatting, and a file name that contains the word "resume".
- For the **dashboard**: a claude.ai account where artifacts are available. For the **nightly scan**: the scheduled-tasks feature and the built-in browser. Without those, everything else still works.
- No other software licenses are needed. Microsoft Word is optional (the scripts read and write the `.docx` directly).

## Start here (about 20 minutes, most of it answering questions)

1. Get the repo: `git clone https://github.com/ckosicek2/WiseJobFinder.git` (or download and unzip it from that page).
2. Copy your resume `.docx` into the folder, next to this README.
3. In the Claude desktop app, open the **Code** tab, choose **Select folder**, and pick this folder.
4. Type: `/setup-job-search`

Claude creates your working files from the blank templates, interviews you (who you are targeting, where, your pay floor, how strictly to count years), turns your resume into a **bullet bank** (every bullet tagged so tailoring can choose and order them), writes your positioning profiles and nightly search phrases, runs a trial review on a posting you like, creates your private dashboard and, only if you say yes, schedules the nightly scan. It asks before it creates anything persistent.

## What you use every day

| You type | What happens |
|---|---|
| `/build-my-resume` | Coaching for a weak resume (executive leader or hands-on IC, written differently), before or after setup: finds what holds each bullet back, interviews you one role at a time for the true facts that are missing, proposes clearer bullets for you to accept or reject, and builds a clean copy of your resume. Never invents a fact and never changes your file. |
| `/positioning-check` | Shows which kind of job your resume reads as today (for example agile, PMO, program, change, AI, product, operations, data, engineering management, customer success or hands-on platform) and where the same true experience would pass screens better, weighed by how many such jobs you are actually seeing. Advice only: title descriptors beside your official titles, which master resume to build first, honest rewording and questions. Offered at the end of setup. |
| `/review-resume <LinkedIn link>` | Full review: posting saved, requirements frozen, three graders and a chair, report, tailored resume, tracker, dashboard. Add `solo` for the cheaper single-grader path. |
| "Score this" and paste a posting | Same, from pasted text (use this when LinkedIn shows a sign-in wall). |
| "Mark Acme as Applied" | Updates the status everywhere (tracker, dashboard). |
| Paste links into `routines/inbox.md` | The leads inbox. The next nightly run (or any session you ask) reviews every link under Waiting first, with no cap and no date or pay rule. Use it for the roles LinkedIn recommends to you, which a signed-out scan cannot see. |
| "Schedule the nightly lead validation" | Creates a second scheduled task from `routines/lead-validation.md` that checks every night whether jobs you applied for, and your open leads, are still accepting applications. |
| "Run a 30-day backfill of the lead scan" | One-off wide sweep of postings from the last 30 days that are still open. Good for the first run. |
| "Add this to my bank: ..." | Adds a true fact as a bullet marked `source: user`, then the tailor can use it. |
| `/publish-dashboard` | Creates the dashboard the first time, refreshes it afterwards. |
| `/prepare-application <job>` | Drafts a cover letter, answers to common application questions and a short outreach note from your true facts, then checks every number. Drafts only: nothing is sent. |
| `/interview-prep <job>`, `/interview-practice <job>`, `/interview-debrief <job>` | A prep plan (likely questions, the true story for each, honest gap answers, questions to ask, a red-flag check), a mock interview in chat, and a debrief of your own notes afterwards. |
| `/offer-review <job>` | Reads an offer with you: clause by clause, questions for a lawyer, comparison with the posted range, negotiation points. Not legal or financial advice; the pay arithmetic comes from `tools/log-offer.ps1`. |
| `/elevator-pitch [leadership or ic]` | Writes your elevator speech for recruiters (20 to 30 seconds, one per lane) from your true facts in plain words, checks every number, and shows it on the dashboard once you approve it. |
| `/company-brief <company>` | A short brief on one company from public sources, searched by company name only. |

## What is in this repository

| Path | What it is | Edit it? |
|---|---|---|
| `CLAUDE.md` | The rules Claude follows in this project, loaded every session | Rarely; add your own standing rules at the bottom |
| `.claude/skills/` | `/setup-job-search`, `/build-my-resume`, `/positioning-check`, `/review-resume`, `/publish-dashboard`, `/prepare-application`, `/interview-prep`, `/interview-practice`, `/interview-debrief`, `/offer-review`, `/company-brief`, `/elevator-pitch` | No |
| `.claude/agents/` | The graders (optimist, skeptic, ambitious), the chair, the solo reviewer, the lane classifier, the tailor, the resume coach, the positioning coach, the optional executive editor, the application writer, the interview coach, the offer reviewer | No (they are tuned together) |
| `rubric.md` | The scoring rules: categories and weights, credit values, the knockout cap, score bands, how years are counted | Yes, carefully: keep the table layouts; the script reads them |
| `tools/*.ps1` | The scripts that do the arithmetic, build the resume files and sync the dashboard | No |
| `routines/daily-lead-scan.md` | The prompt of the nightly scan; it reads its settings from your config | Rarely; change the config instead |
| `routines/inbox.md` | Your leads inbox (created by setup, git-ignored) | Yes: paste links here |
| `dashboard-page/` | The dashboard's page source (HTML, scripts, styles) and its data-source manifest: Overview tiles that open filtered views, Job leads with search, level, job type, age, pay-vs-average filters and one resume download per lead, Jobs with follow-ups, outcomes, interviews and offers | No |
| `reference/` | The JSON shapes the agents and scripts share, and generic reference postings for the positioning check (`reference/positioning-profiles/`) | No |
| `templates/config/job-families.json` | The job types (title rules, terms, search phrases, the master resume each type starts from); setup copies it to `config/` | Yes: add types, and set a master once you build one |
| `tests/` | Title-to-job-type test cases; run `tools/test-job-families.ps1` after changing a title rule | Yes: add a case when a title is mislabelled |
| `templates/` | Blank starting files (config, dashboard data, tracker headers) that setup copies into place | No |
| `resume-bank/postures.example.json` | The example positioning profiles that setup rewrites for you | No |

## What setup creates (all git-ignored)

These exist only on your machine; `.gitignore` keeps them out of any commit:
`config/` (your settings), `dashboard/` (runs, resume versions, leads, questions, stories, elevator speech), `tracker/` (every review and gap), `resume-bank/bank.json` and `postures.json`, `jobs/`, `reports/`, `tailored/`, `drafts/`, `cache/`, `applications/`, `interview/`, `offers/`, `research/`, your resume `.docx`, `routines/last-run.md` and `README-MINE.md`.

**Keep your data out of git.** If you want to version your own search, use a separate private repository for that folder, or remove the ignore lines you want to track and keep the repository private. Never publish a repository that contains your resume, scores, notes or dashboard ids.

## How it decides things (so you can trust or question it)

- **Scores come from a script, not a model.** The graders grade each requirement of the posting (Met, Partial, Missing) and cite the resume line; `tools/score-review.ps1` adds the grades up with the weights in `rubric.md`. A well-qualified candidate usually lands at 75 to 85. A role scoring 55 to 70 is a stretch you can still apply to.
- **It never invents anything.** A gap is either REWORD (you already have the fact, say it in the posting's words), ADD-IF-TRUE (you may have the fact; it asks, you answer) or EARN (you would have to do the thing). Tailored resumes only choose, order and tighten facts already in your bank; the builder refuses a number the bank does not contain.
- **Two lanes, never mixed.** Hands-on and delivery roles (`ic`) are judged on a resume built to show hands-on work; leadership roles (`leadership`) on your resume of record plus an executive-style rewrite. Use one or both.
- **The nightly scan searches by job-title phrases, then judges fit from the description.** It runs the phrases in your config on LinkedIn's public search (plus The Ladders if you set `scan.use_ladders` to true in your config, and any other boards and company career pages you add), opens each promising posting, and compares what it asks for with your bank and profiles. A role with an unusual title that none of your phrases reach can be missed, so tune the phrases over the first week. It skips postings whose top pay is at or below your floor, keeps postings with no pay, and adds at most `max_new_per_night`.
- **Any other job site is your choice.** Add its address to `scan.extra_boards` and the nightly scan opens it in the browser like the other sources. None is set up for you, and the kit has no built-in paid job service.
- **Optional: the nightly scan can also read about 21,000 employers' own public job feeds.** Set `scan.use_employer_boards` to true and copy `templates/config/employer-scan.example.json` to `config/employer-scan.json` with your title and location filters. `tools/scan-employers.ps1` rotates through the list (Greenhouse, Lever, Ashby, SmartRecruiters, Workable), `tools/get-employer-posting.ps1` fetches a candidate's full text, and nothing about you is sent. See `docs/EMPLOYER_SCAN.md`. To also read about 5,500 larger employers' career sites (Workday, Phenom, SuccessFactors), set `scan.use_career_sites` to true as well; employers the list does not have can be added in `config/extra-employers.json`, and `skip_boards` names any site you do not want read. The employer list comes from the career-ops project (CC BY 4.0, https://github.com/career-ops-hq/career-ops, licensor Santiago Fernandez de Valderrama); the data is reformatted and credited in `cache/employers/NOTICE.txt`.
- **Job types and positioning.** Many strong candidates are screened out because their titles and wording come from one discipline while employers search for another name for the same work: an agile leader with "Release Train Engineer" and "Agile Operations" titles applying to roles screened for "PMO" or "Program". Every posting gets a job type (`tools/classify-family.ps1`, rules in `config/job-families.json`, checked by the lane classifier), and once you build a master resume for a type, every tailored resume for that type starts from it. `/positioning-check` measures the gap for your resume: what it reads as, how it screens against postings of every type (`tools/screen-sim.ps1`, a mini screener that imitates a literal first-pass screen) and how many such jobs you are seeing, then a coach turns that into advice. It never adds a fact and never replaces a title; a descriptor goes beside a title only after you confirm it. The screener is an uncalibrated imitation until you log what happened after you applied (`tools/log-outcome.ps1`); the check then shows replies by job type and resume version. See `docs/JOB_TYPES_AND_POSITIONING.md`.
- **Your resume stays on your machine.** The agents have no web access on purpose. The dashboard holds job titles, companies, scores and your notes, never contact details. Keep the artifact private.

## Limits you should know

- The first scan needs your permission approvals ("always allow" for the browser, PowerShell and artifact tools) or the scheduled run will wait for you. Run it once by hand and approve.
- LinkedIn changes its pages and sometimes shows a sign-in wall; the scan logs what it could not read in `routines/last-run.md` and moves on. It never signs in and never works around a wall. Job boards have their own terms of use for automated access; read them and decide whether you are comfortable.
- The scan reads public pages one at a time, the way you would; it does not apply to anything or message anyone. Check that a posting is still open before you apply.
- Scores are a screening estimate by AI graders. They are useful for ordering roles and finding what to fix, not a prediction of any employer's decision.
- Years of experience are counted strictly by default (a role counts only when its own lines show the posting's discipline). You can relax this during setup.

## Updating

Pull the latest version (`git pull`). Your own files are git-ignored, so an update only touches the machinery. If you edited `rubric.md` or `CLAUDE.md`, resolve those two files by hand.

## License

MIT. See [LICENSE](LICENSE). You are free to use, change and share this kit. Your own resume, bank, reports and dashboard stay private on your machine (they are git-ignored).
