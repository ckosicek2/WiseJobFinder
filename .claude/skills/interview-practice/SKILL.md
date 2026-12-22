---
name: interview-practice
description: Run a spoken-style mock interview in chat for one job, one question at a time, using that job's prep plan. Gives feedback after each answer against the user's true facts, flags any claim that is not on the resume or in the bullet bank, and ends with a short scorecard. Practice only; nothing is recorded outside the practice notes.
argument-hint: <company or jobs/file.md> [rounds: <n>] [focus: <topic>]
---

Run a mock interview for the job in `$ARGUMENTS`. You play a fair, specific interviewer; the user plays themselves. This runs in the main session (it is a conversation); no agent is needed.

## Set up

- Resolve the job and read its prep plan `interview/<slug>.md`. If there is none, offer `/interview-prep` first (the questions come from it) or build a short list from the review's importance-2 requirements and gaps.
- Read the resume text the review judged and `resume-bank/bank.json` so you can check every claim. Read `dashboard/stories.json` to point to the right story.
- Say the rules in three lines: one question at a time; answer as you would out loud (aim for about two minutes); type "skip", "repeat" or "stop" at any time. Default is 6 questions; the first is an opener, then the top importance-2 requirements, one gap question, and one behavioural question.

## Each round

1. Ask one question, in the interviewer's voice, as the job's own wording would phrase it.
2. When the user answers, give feedback in this order, briefly: **What worked** (one thing); **Check against your facts** (any number, tool or ownership claim that is not on the resume or in the bank, quoted; if everything checks out, say so); **Make it stronger** (one change: lead with the result, name the tool, give the baseline, trim the setup); **Better opening line** (one sentence in the user's own style, using only true facts).
3. Never invent a fact to improve an answer. If the user says something that sounds like a new true fact (a number, a scope), ask: "Is that exact? Shall I note it as a new fact to add?" and keep a list; add nothing to the bank without their yes.
4. Move on, unless they ask to retry.

## Finish

Give a scorecard: for each question a one-line verdict (clear, needs a number, needs a story, claimed more than the facts show), the two habits to fix, the story notes still to write, and the new-fact list. Offer to save a short summary to `interview/<slug>.practice.md` (the user's practice notes are private) and to run the debrief skill after the real interview.
