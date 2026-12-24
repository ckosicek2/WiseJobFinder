dash.calc('judged', {
  title: 'Resume version judged',
  description: 'The resume version every score is judged on: the one picked at the top, otherwise the current version of the chosen lane.',
  inputs: ['resumes', 'reviews'],
  fn: (resumes, reviews) => {
    const p = dash.params();
    const lane = p.lane === 'ic' ? 'ic' : 'leadership';
    const inLane = resumes.filter((r) => r.lane === lane).sort((a, b) => a.order - b.order);
    let chosen = p.resume ? inLane.find((r) => r.id === p.resume) : null;
    if (!chosen) chosen = inLane.find((r) => r.current) || inLane[inLane.length - 1] || null;
    const run = chosen && chosen.run ? reviews.find((x) => x.id === chosen.run) : null;
    const row = {
      lane: lane,
      lane_label: lane === 'ic' ? 'Hands-on roles' : 'Leadership roles',
      resume_id: chosen ? chosen.id : '',
      resume_name: chosen ? chosen.name : '',
      is_current: !!(chosen && chosen.current),
      run_id: run ? run.id : '',
      run_order: run ? run.order : null,
      job: run ? run.job : '',
      score: run ? run.score : null,
      band: run ? run.band : '',
      raw: run ? run.raw : null
    };
    ['A', 'B', 'C', 'D', 'E', 'F'].forEach((c) => { row[c] = run ? run[c] : null; });
    return [row];
  }
});

dash.calc('laneruns', {
  title: 'Scoring runs in this lane',
  description: 'Every scoring run in the chosen lane, oldest first, with the version being judged marked.',
  inputs: ['reviews', 'judged'],
  fn: (reviews, judged) => {
    const j = judged[0] || {};
    return reviews.filter((r) => r.lane === j.lane).sort((a, b) => a.order - b.order)
      .map((r) => Object.assign({}, r, { judged_label: r.id === j.run_id ? 'Judged' : '', is_judged: r.id === j.run_id }));
  }
});

dash.calc('lanejobs', {
  title: 'Jobs in this lane',
  description: 'Only the reviewed jobs that belong to the lane being viewed (leadership or IC), so one lane never shows the other lane jobs, gaps or averages.',
  inputs: ['jobs', 'judged'],
  fn: (jobs, judged) => jobs.filter((x) => x.lane === (judged[0] || {}).lane)
});

dash.calc('jobscores', {
  title: 'Every job with its score on the resume used for it',
  description: 'Each reviewed job in the lane being viewed with the score from its run on the resume version judged for that lane.',
  inputs: ['lanejobs', 'jobpick'],
  fn: (jobs, picks) => jobs.map((x) => {
    const p = picks.find((q) => q.id === x.id) || {};
    return Object.assign({}, x, { judged_score: p.run_id ? p.score : null });
  })
});

dash.calc('gapsjudged', {
  title: 'Gaps on the judged resume, with history',
  description: 'Gaps in the judged resume version. Seen in versions counts the versions of the same posting, up to this one, that had the same gap. A gap in an earlier version and not in this one is closed.',
  inputs: ['gaps', 'reviews', 'judged', 'actions'],
  fn: (gaps, reviews, judged, actions) => {
    const j = judged[0] || {};
    if (!j.run_id) return [];
    const rank = { Missing: 0, Partial: 1 };
    const hist = reviews.filter((r) => r.lane === j.lane && r.job === j.job && r.order <= j.run_order);
    const order = {};
    const items = {};
    hist.forEach((r) => { order[r.id] = r.order; items[r.id] = r.items; });
    const byTag = {};
    gaps.filter((g) => order[g.run_id] !== undefined).forEach((g) => { (byTag[g.tag] = byTag[g.tag] || []).push(g); });
    const rows = [];
    Object.keys(byTag).forEach((tag) => {
      const seen = byTag[tag].slice().sort((a, b) => order[a.run_id] - order[b.run_id]);
      const last = seen[seen.length - 1];
      const same = seen.filter((g) => items[g.run_id] === items[j.run_id]);
      const first = same.length > 1 ? same[0] : seen[0];
      const open = last.run_id === j.run_id;
      let trend = 'Seen once';
      if (!open) trend = 'Closed';
      else if (seen.length > 1) {
        const dRank = rank[last.status] - rank[first.status];
        const dPts = same.length > 1 ? first.points_lost - last.points_lost : 0;
        trend = dRank > 0 || dPts >= 0.5 ? 'Improving' : (dRank < 0 || dPts <= -0.5 ? 'Getting worse' : 'Not improving');
      }
      const mine = actions.find((x) => x.id === tag);
      rows.push({
        tag: tag, state: open ? 'open' : 'closed', status: last.status, points_lost: open ? last.points_lost : 0,
        seen: seen.length, trend: trend, stuck: open && seen.length > 1 && trend !== 'Improving',
        fix_type: last.fix_type, category: last.category, requirement: last.requirement, how_to_close: last.how_to_close,
        my_state: mine && mine.state ? mine.state : 'todo'
      });
    });
    return rows.sort((a, b) => (a.state === b.state ? b.points_lost - a.points_lost : (a.state === 'open' ? -1 : 1)));
  }
});

dash.calc('catjudged', {
  title: 'Points by category, averaged over the jobs in this lane',
  description: 'Average points earned and lost in each scoring category across the reviewed jobs in the lane being viewed, each taken from the run on the resume version judged for that lane.',
  inputs: ['jobpick', 'categories', 'judged'],
  fn: (picks, cats, judged) => {
    const laneNow = (judged[0] || {}).lane;
    const scored = picks.filter((p) => p.run_id && p.lane === laneNow);
    if (!scored.length) return [];
    return cats.map((c) => {
      const earned = scored.reduce((s, p) => s + (Number(p[c.cat]) || 0), 0) / scored.length;
      return { cat: c.cat, name: c.name, weight: c.weight, earned: Math.round(earned * 10) / 10, lost: Math.round((c.weight - earned) * 10) / 10, jobs: scored.length };
    });
  }
});

dash.calc('funnel', {
  title: 'Pipeline by status',
  description: 'How many jobs in the chosen lane sit at each stage of the search.',
  inputs: ['lanejobs', 'judged'],
  fn: (jobs, judged) => {
    const j = judged[0] || {};
    const mine = jobs;
    const stages = [['Reviewed', ['Reviewed']], ['Planned', ['Planned']], ['Applied', ['Applied']], ['Interviewing', ['Interviewing']], ['Offer', ['Offer']], ['Closed', ['Rejected', 'Passed', 'Withdrawn']]];
    return stages.map((s) => ({ stage: s[0], jobs: mine.filter((x) => s[1].includes(x.status)).length }));
  }
});

dash.calc('levers', {
  title: 'Questions ranked by points they could unlock',
  description: 'Open questions for the chosen lane that carry points, with whether you have answered them.',
  inputs: ['questions', 'answers', 'judged'],
  fn: (questions, answers, judged) => {
    const j = judged[0] || {};
    return questions
      .filter((x) => x.lane === j.lane && x.points > 0)
      .map((x) => Object.assign({}, x, { answered: answers.some((a) => a.id === x.id && a.answer && String(a.answer).trim() !== '') }))
      .sort((a, b) => b.points - a.points);
  }
});

dash.calc('kpis', {
  title: 'Headline numbers',
  description: 'Counts and scores for the chosen lane, with every score taken from the resume version being judged.',
  inputs: ['judged', 'laneruns', 'lanejobs', 'gapsjudged', 'rules', 'questions', 'answers', 'stories', 'storyprog', 'jobpick', 'alljobs'],
  fn: (judged, runs, jobs, gaps, rules, questions, answers, stories, progress, picks, everyJob) => {
    const j = judged[0] || {};
    const appliedSet = ['Applied', 'Interviewing', 'Offer', 'Rejected', 'Withdrawn'];
    const mine = jobs;
    const first = runs.find((r) => r.job === j.job) || null;
    const rule = (name) => { const r = rules.find((x) => x.rule === name && x.job === j.job && (!x.run_id || x.run_id === j.run_id)); return r ? r.value : null; };
    const qs = questions.filter((x) => x.lane === j.lane);
    const answered = qs.filter((x) => answers.some((a) => a.id === x.id && a.answer && String(a.answer).trim() !== '')).length;
    const st = stories.filter((s) => String(s.lanes).split(',').map((x) => x.trim()).indexOf(j.lane) >= 0);
    const ready = st.filter((s) => progress.some((p) => p.id === s.id && p.status === 'ready')).length;
    const open = gaps.filter((g) => g.state === 'open');
    const scoredPicks = picks.filter((p) => p.run_id && p.lane === j.lane);
    const scoredAll = everyJob.filter((x) => x.run_id);
    return [{
      jobs_n: mine.length,
      planned: mine.filter((x) => x.status === 'Planned').length,
      applied: mine.filter((x) => appliedSet.includes(x.status)).length,
      judged_score: scoredPicks.length ? Math.round(scoredPicks.reduce((s, p) => s + p.score, 0) / scoredPicks.length) : null,
      jobs_scored: scoredPicks.length,
      all_n: scoredAll.length,
      all_avg: scoredAll.length ? Math.round(scoredAll.reduce((s, p) => s + p.score, 0) / scoredAll.length) : null,
      first_score: first ? first.score : null,
      versions_n: runs.length,
      ceiling: (rule('Related years counted (strict)') !== null && rule('Related years counted (strict)') >= 0.75 * rule('Years required')) ? 100 : rule('Ceiling while the years item is Missing'),
      years_counted: rule('Related years counted (strict)'),
      years_required: rule('Years required'),
      open_gaps: open.length,
      stuck: open.filter((g) => g.stuck === true).length,
      questions_n: qs.length,
      answered: answered,
      stories_n: st.length,
      stories_ready: ready
    }];
  }
});

dash.calc('coverjudged', {
  title: 'Requirement coverage on the judged resume',
  description: 'Each posting requirement with the grade the judged resume version earned for it, and the bullets in the latest plan that evidence it.',
  inputs: ['coverage', 'grades', 'judged'],
  fn: (coverage, grades, judged) => {
    const j = judged[0] || {};
    if (!j.run_id) return [];
    return coverage.filter((c) => c.job === j.job).map((c) => {
      const g = grades.find((x) => x.run_id === j.run_id && x.item === c.id);
      return Object.assign({}, c, { grade: g ? g.status : 'not graded' });
    });
  }
});

dash.calc('resview', {
  title: 'Resume versions in this lane',
  description: 'Every resume version in the lane being viewed, marked as judged now, current, your file or earlier.',
  inputs: ['resumes', 'judged'],
  fn: (resumes, judged) => {
    const j = judged[0] || {};
    return resumes.slice().filter((r) => r.lane === j.lane)
      .sort((a, b) => (a.lane === b.lane ? a.order - b.order : (a.lane === 'leadership' ? -1 : 1)))
      .map((r) => Object.assign({}, r, {
        lane_label: r.lane === 'ic' ? 'IC' : 'Leadership',
        state_label: r.id === j.resume_id ? (r.current ? 'Judged now, current' : 'Judged now') : (r.current ? 'Current' : (r.adopted ? 'Your file' : 'Earlier'))
      }));
  }
});

dash.calc('jobpick', {
  title: 'Run used for each job in this lane',
  description: 'For every reviewed job in the lane being viewed, its scoring run on the resume version judged for that lane, or the job latest run when that version was never scored against it. Each category note lists the gaps that cost points.',
  inputs: ['lanejobs', 'reviews', 'judged', 'gaps', 'resumes'],
  fn: (jobs, reviews, judged, gaps, resumes) => {
    const j = judged[0] || {};
    const cats = ['A', 'B', 'C', 'D', 'E', 'F'];
    return jobs.map((x) => {
      const name = x.company + ' - ' + x.title;
      const mine = reviews.filter((r) => r.job === name).sort((a, b) => a.order - b.order);
      const curOther = resumes.find((r) => r.lane === x.lane && r.current);
      const useId = x.lane === j.lane ? j.resume_id : (curOther ? curOther.id : '');
      const run = mine.find((r) => r.resume_id === useId) || mine[mine.length - 1] || null;
      const row = { id: x.id, job: name, lane: x.lane, status: x.status, run_id: run ? run.id : '', resume_name: run ? run.resume_name : '', on_judged: !!(run && run.resume_id === useId), score: run ? run.score : null };
      const lost = {};
      gaps.filter((g) => run && g.run_id === run.id).forEach((g) => { (lost[g.category] = lost[g.category] || []).push(g.tag + ' (' + g.status + ', ' + g.points_lost + ' points)'); });
      cats.forEach((c) => { row[c] = run ? run[c] : null; row['note_' + c] = (lost[c] || []).join('; '); });
      return row;
    });
  }
});

dash.calc('gapdetail', {
  title: 'Gaps behind the points, for the runs used',
  description: 'Every Partial or Missing requirement in the runs used for the jobs in this lane, biggest loss first.',
  inputs: ['gaps', 'jobpick', 'judged'],
  fn: (gaps, picks, judged) => {
    const runs = {};
    const laneGaps = (judged[0] || {}).lane;
    picks.forEach((p) => { if (p.run_id && p.lane === laneGaps) runs[p.run_id] = p.job; });
    return gaps.filter((g) => runs[g.run_id] !== undefined)
      .map((g) => Object.assign({}, g, { job: runs[g.run_id], key: g.run_id + '|' + g.tag }))
      .sort((a, b) => b.points_lost - a.points_lost);
  }
});

dash.calc('alljobs', {
  title: 'Score of every job in this lane on its current resume',
  description: 'Each reviewed job in the lane being viewed with the score from its run on that lane current resume version, or its latest run when the current version was never scored against it.',
  inputs: ['lanejobs', 'reviews', 'resumes'],
  fn: (jobs, reviews, resumes) => jobs.map((x) => {
    const name = x.company + ' - ' + x.title;
    const cur = resumes.find((r) => r.lane === x.lane && r.current);
    const mine = reviews.filter((r) => r.job === name).sort((a, b) => a.order - b.order);
    const run = (cur && mine.find((r) => r.resume_id === cur.id)) || mine[mine.length - 1] || null;
    return { id: x.id, job: name, lane: x.lane, status: x.status, run_id: run ? run.id : '', score: run ? run.score : null };
  })
});

dash.calc('jobprogress', {
  title: 'Jobs scored on more than one resume version',
  description: 'Only jobs in the lane being viewed that were scored on at least two different resume versions, with the first and the latest score. This is the only fair way to see whether resume changes helped, because every job is scored against the same requirements each time.',
  inputs: ['laneruns'],
  fn: (runs) => {
    const by = {};
    runs.slice().sort((a, b) => a.order - b.order).forEach((r) => { (by[r.job] = by[r.job] || []).push(r); });
    const rows = [];
    Object.keys(by).forEach((job) => {
      const v = by[job];
      const ids = {};
      v.forEach((r) => { ids[r.resume_id] = true; });
      const versions = Object.keys(ids).length;
      if (v.length < 2 || versions < 2) return;
      const first = v[0];
      const last = v[v.length - 1];
      rows.push({ id: job, job: job, runs: v.length, versions: versions, first_score: first.score, last_score: last.score, change: last.score - first.score, first_resume: first.resume_name, last_resume: last.resume_name });
    });
    return rows.sort((a, b) => b.change - a.change || a.job.localeCompare(b.job));
  }
});

dash.calc('scoredist', {
  title: 'Where job scores land',
  description: 'How many jobs in the lane being viewed fall in each score band, each job counted once at its score on that lane current resume (or its latest run).',
  inputs: ['alljobs', 'judged'],
  fn: (jobs, judged) => {
    const lane = (judged[0] || {}).lane;
    const mine = jobs.filter((x) => x.lane === lane && typeof x.score === 'number');
    if (!mine.length) return [];
    const bands = [['90 and up', 90, 1000], ['80 to 89', 80, 90], ['70 to 79', 70, 80], ['60 to 69', 60, 70], ['50 to 59', 50, 60], ['40 to 49', 40, 50], ['Below 40', -1000, 40]];
    return bands.map((b) => {
      const n = mine.filter((x) => x.score >= b[1] && x.score < b[2]).length;
      return { band: b[0], jobs: n, pct: Math.round(n / mine.length * 100), good: b[1] >= 60 };
    });
  }
});

dash.calc('screenview', {
  title: 'Screen risk and outcome per job',
  description: 'For each job in the lane being viewed that has a screen-risk check: how likely a fast first screen is to reject it (title and level gap, title words, domain, narrow passes), beside the match score and what actually happened after you applied. Extra data only: it never changes a score.',
  inputs: ['screen', 'outcomes', 'judged'],
  fn: (screen, outcomes, judged) => {
    const lane = (judged[0] || {}).lane;
    const norm = (s) => String(s || '').toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim();
    const dayN = (d) => { const p = String(d).split('-').map(Number); return Date.UTC(p[0], p[1] - 1, p[2]); };
    const rank = { high: 0, medium: 1, low: 2 };
    const cap = (s) => (s ? s.charAt(0).toUpperCase() + s.slice(1) : '');
    return screen.filter((s) => s.lane === lane).map((s) => {
      const o = outcomes.find((x) => norm(x.company) === norm(s.company) && (norm(x.title) === norm(s.title) || norm(x.title).indexOf(norm(s.title)) === 0 || norm(s.title).indexOf(norm(x.title)) === 0)) || null;
      let days = '';
      if (o && o.response_on && o.applied_on) days = String(Math.round((dayN(o.response_on) - dayN(o.applied_on)) / 86400000)) + ' days';
      return {
        id: s.id, company: s.company, title: s.title, score: s.score,
        overall: cap(s.overall), overall_rank: rank[s.overall] === undefined ? 3 : rank[s.overall], confidence: s.confidence,
        level_label: s.level_posting + ' (' + s.level_direction + ', ' + s.level_gap + ' gap)',
        title_match: cap(s.title_match), domain_match: cap(s.domain_match), narrow: s.narrow,
        referral_label: s.referral ? 'Yes' : 'No',
        stage: o ? o.stage : 'Not applied', days_label: days, reasons: s.reasons
      };
    }).sort((a, b) => b.score - a.score);
  }
});

dash.calc('appliedweek', {
  title: 'Applications in total and in the last 7 days',
  description: 'Jobs in the lane being viewed that you applied for (Applied or any later status), and how many of them were applied for in the last 7 days. A job with no recorded day counts in the total only.',
  inputs: ['lanejobs', 'applied'],
  fn: (jobs, applied) => {
    const norm = (s) => String(s || '').toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim();
    const set = ['Applied', 'Interviewing', 'Offer', 'Rejected', 'Withdrawn'];
    const mine = jobs.filter((j) => set.indexOf(j.status) >= 0);
    const t = new Date();
    const today = Date.UTC(t.getFullYear(), t.getMonth(), t.getDate());
    const dayN = (d) => { const p = String(d).split('-').map(Number); return Date.UTC(p[0], p[1] - 1, p[2]); };
    let week = 0;
    let undated = 0;
    mine.forEach((j) => {
      const a = applied.find((x) => norm(x.company) === norm(j.company) && norm(x.title) === norm(j.title));
      if (!a || !/^\d{4}-\d{2}-\d{2}$/.test(String(a.applied_on || ''))) { undated += 1; return; }
      const age = Math.round((today - dayN(a.applied_on)) / 86400000);
      if (age >= 0 && age <= 6) week += 1;
    });
    return [{ applied_total: mine.length, applied_week: week, applied_undated: undated }];
  }
});

dash.calc('rewritegain', {
  title: 'What the resume rewrites added',
  description: 'For each job in the lane being viewed whose first score was on the master or original resume and that was later scored on a rewritten (tailored or reworded) version, the gain from that first score to the best score on a rewritten version. Shown as the average and the median across those jobs.',
  inputs: ['laneruns', 'resumes'],
  fn: (runs, resumes) => {
    const kind = {};
    resumes.forEach((r) => { kind[r.id] = r.kind; });
    const base = ['Original', 'Master', 'Baseline'];
    const rewritten = ['Tailored', 'Reworded'];
    const by = {};
    runs.slice().sort((a, b) => a.order - b.order).forEach((r) => { (by[r.job] = by[r.job] || []).push(r); });
    const gains = [];
    Object.keys(by).forEach((job) => {
      const v = by[job];
      const first = v[0];
      if (base.indexOf(kind[first.resume_id]) < 0) return;
      const later = v.slice(1).filter((r) => r.resume_id !== first.resume_id && rewritten.indexOf(kind[r.resume_id]) >= 0);
      if (!later.length) return;
      gains.push(Math.max.apply(null, later.map((r) => r.score)) - first.score);
    });
    const sign = (n) => (n > 0 ? '+' : '') + (Math.round(n * 10) / 10);
    if (!gains.length) return [{ gain_jobs: 0, gain_up: 0, gain_label: 'not yet', gain_median_label: 'not yet' }];
    const sorted = gains.slice().sort((a, b) => a - b);
    const mid = sorted.length % 2 ? sorted[(sorted.length - 1) / 2] : (sorted[sorted.length / 2 - 1] + sorted[sorted.length / 2]) / 2;
    const avg = gains.reduce((s, g) => s + g, 0) / gains.length;
    return [{ gain_jobs: gains.length, gain_up: gains.filter((g) => g > 0).length, gain_label: sign(avg) + ' points', gain_median_label: sign(mid) }];
  }
});

dash.calc('scoreshare', {
  title: 'Share of jobs scoring 60 or higher',
  description: 'Of the scored jobs in the lane being viewed, each counted once at its score on the lane current resume (or its latest run), how many score 60 or higher and what share that is.',
  inputs: ['alljobs', 'judged'],
  fn: (jobs, judged) => {
    const lane = (judged[0] || {}).lane;
    const mine = jobs.filter((x) => x.lane === lane && typeof x.score === 'number');
    const good = mine.filter((x) => x.score >= 60).length;
    return [{ good_n: good, scored_n: mine.length, share_label: mine.length ? Math.round(good / mine.length * 100) + '%' : 'not yet' }];
  }
});

dash.calc('laneview', {
  title: 'How the viewed lane is read',
  description: 'The perspective, what decides the score, resume rules and next steps for the lane being viewed. Nothing from the other lane is shown.',
  inputs: ['lanes', 'judged'],
  fn: (lanes, judged) => lanes.filter((l) => l.lane === (judged[0] || {}).lane)
});

dash.calc('storyview', {
  title: 'Interview stories for this lane with my notes',
  description: 'Stories that fit the chosen lane, joined with the Situation, Task, Action and Result notes you saved.',
  inputs: ['stories', 'storyprog', 'judged'],
  fn: (stories, progress, judged) => {
    const j = judged[0] || {};
    return stories.filter((s) => String(s.lanes).split(',').map((x) => x.trim()).indexOf(j.lane) >= 0).map((s) => {
      const p = progress.find((x) => x.id === s.id) || {};
      return Object.assign({}, s, { star_s: p.s || '', star_t: p.t || '', star_a: p.a || '', star_r: p.r || '', status: p.status || 'todo' });
    });
  }
});

dash.calc('followups', {
  title: 'Follow-ups due on applications',
  description: 'For each application in the lane being viewed that is still open, how many days it has been since you applied (or since the last reply) and what to do next. Cadence: a first follow-up from day 7 with no reply, a second from day 14, and treat it as ghosted from day 21; after a reply, check in after 5 days of silence. Days come from the applied and reply days you told Claude; a blank day cannot be timed.',
  inputs: ['outcomes', 'lanejobs'],
  fn: (outcomes, jobs) => {
    const norm = (s) => String(s || '').toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim();
    const isDay = (d) => /^\d{4}-\d{2}-\d{2}$/.test(String(d || ''));
    const dayN = (d) => { const p = String(d).split('-').map(Number); return Date.UTC(p[0], p[1] - 1, p[2]); };
    const t = new Date();
    const today = Date.UTC(t.getFullYear(), t.getMonth(), t.getDate());
    const inLane = (o) => jobs.some((j) => norm(j.company) === norm(o.company) && norm(j.title) === norm(o.title));
    const cap = (s) => (s ? s.charAt(0).toUpperCase() + s.slice(1) : '');
    return outcomes.filter(inLane).map((o) => {
      const stage = o.stage || 'No reply';
      const ref = String(o.referral || 'unknown');
      const row = { id: o.company + '|' + o.title, company: o.company, title: o.title, applied_on: o.applied_on || '', stage: stage, referral_label: cap(ref), days: null, days_label: '', action: '', urgency: '', rank: 9 };
      if (stage === 'Rejected' || stage === 'Offer') { row.action = stage === 'Offer' ? 'Offer: see the offer notes' : 'Closed by the company'; row.urgency = 'Done'; row.rank = 8; return row; }
      const replied = stage !== 'No reply';
      const base = replied && isDay(o.response_on) ? o.response_on : (isDay(o.applied_on) ? o.applied_on : '');
      if (!base) { row.action = 'Tell Claude the day you applied so this can be timed'; row.urgency = 'Add day'; row.rank = 5; return row; }
      const days = Math.round((today - dayN(base)) / 86400000);
      row.days = days;
      row.days_label = days + (days === 1 ? ' day' : ' days') + (replied ? ' since the last reply' : ' since you applied');
      const nudge = ref === 'yes' ? ' Ask your referral contact to nudge it too.' : '';
      if (!replied) {
        if (days < 7) { row.action = 'Wait. First follow-up from day 7 (in ' + (7 - days) + (7 - days === 1 ? ' day).' : ' days).'); row.urgency = 'Wait'; row.rank = 4; }
        else if (days < 14) { row.action = 'Send a short first follow-up to the recruiter or hiring manager.' + nudge; row.urgency = 'Do now'; row.rank = 0; }
        else if (days < 21) { row.action = 'Second follow-up is due.' + nudge; row.urgency = 'Do now'; row.rank = 1; }
        else { row.action = 'No reply in 3 weeks. Treat it as ghosted: keep it open only if you have a contact, otherwise move on.' + nudge; row.urgency = 'Ghosted'; row.rank = 3; }
      } else {
        if (days >= 14) { row.action = 'Quiet for ' + days + ' days after your last contact. Check in.'; row.urgency = 'Do now'; row.rank = 0; }
        else if (days >= 5) { row.action = 'Send a thank-you or a short check-in.'; row.urgency = 'Soon'; row.rank = 2; }
        else { row.action = 'Wait. Check in after 5 days of silence.'; row.urgency = 'Wait'; row.rank = 4; }
      }
      return row;
    }).sort((a, b) => a.rank - b.rank || (b.days === null ? -1 : b.days) - (a.days === null ? -1 : a.days));
  }
});

dash.calc('followupmeta', {
  title: 'How many follow-ups are due',
  description: 'Counts of open applications that need a follow-up now, are likely ghosted, or cannot be timed because the applied day is missing, in the lane being viewed.',
  inputs: ['followups'],
  fn: (rows) => [{
    due_n: rows.filter((r) => r.urgency === 'Do now').length,
    soon_n: rows.filter((r) => r.urgency === 'Soon').length,
    ghost_n: rows.filter((r) => r.urgency === 'Ghosted').length,
    nodate_n: rows.filter((r) => r.urgency === 'Add day').length,
    open_n: rows.filter((r) => r.urgency !== 'Done').length
  }]
});

dash.calc('funnelstats', {
  title: 'What happened after you applied',
  description: 'For applications in the lane being viewed: how many got any reply, how many reached a recruiter screen or beyond, and how many were rejected, split by referral, match score band and screen-risk rating, with the median days to a reply. Counts are shown as they are; below 10 applications a group is marked too few to read, so no pattern should be drawn from it yet.',
  inputs: ['outcomes', 'lanejobs', 'alljobs', 'screen'],
  fn: (outcomes, jobs, alljobs, screen) => {
    const norm = (s) => String(s || '').toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim();
    const isDay = (d) => /^\d{4}-\d{2}-\d{2}$/.test(String(d || ''));
    const dayN = (d) => { const p = String(d).split('-').map(Number); return Date.UTC(p[0], p[1] - 1, p[2]); };
    const startsW = (a, b) => !!a && !!b && (a === b || a.indexOf(b + ' ') === 0 || b.indexOf(a + ' ') === 0);
    const mine = outcomes.filter((o) => jobs.some((j) => norm(j.company) === norm(o.company) && norm(j.title) === norm(o.title)));
    const advanced = ['Recruiter screen', 'Interview', 'Final round', 'Offer'];
    const scoreOf = (o) => { const a = alljobs.find((x) => norm(x.job) === norm(o.company + ' ' + o.title) || norm(x.job).indexOf(norm(o.company)) === 0 && startsW(norm(String(x.job).split(' - ').slice(1).join(' - ')), norm(o.title))); return a && typeof a.score === 'number' ? a.score : null; };
    const riskOf = (o) => { const s = screen.find((q) => startsW(norm(q.company), norm(o.company)) && startsW(norm(q.title), norm(o.title))); return s ? s.overall : ''; };
    const groups = [
      ['All applications', () => true],
      ['With a referral', (o) => o.referral === 'yes'],
      ['No referral', (o) => o.referral === 'no'],
      ['Referral not known', (o) => !o.referral || o.referral === 'unknown'],
      ['Match score 80 and up', (o) => { const s = scoreOf(o); return s !== null && s >= 80; }],
      ['Match score 70 to 79', (o) => { const s = scoreOf(o); return s !== null && s >= 70 && s < 80; }],
      ['Match score below 70', (o) => { const s = scoreOf(o); return s !== null && s < 70; }],
      ['Screen risk high', (o) => riskOf(o) === 'high'],
      ['Screen risk medium', (o) => riskOf(o) === 'medium'],
      ['Screen risk low', (o) => riskOf(o) === 'low']
    ];
    return groups.map((g) => {
      const set = mine.filter(g[1]);
      const replied = set.filter((o) => o.stage && o.stage !== 'No reply');
      const adv = set.filter((o) => advanced.indexOf(o.stage) >= 0);
      const rej = set.filter((o) => o.stage === 'Rejected');
      const lat = set.filter((o) => isDay(o.applied_on) && isDay(o.response_on)).map((o) => Math.round((dayN(o.response_on) - dayN(o.applied_on)) / 86400000)).sort((a, b) => a - b);
      const med = lat.length ? (lat.length % 2 ? lat[(lat.length - 1) / 2] : (lat[lat.length / 2 - 1] + lat[lat.length / 2]) / 2) : null;
      const pct = (k) => (set.length ? k + ' of ' + set.length + ' (' + Math.round(k / set.length * 100) + '%)' : '0');
      return { id: g[0], group: g[0], n: set.length, replied: replied.length, replied_label: pct(replied.length), advanced_label: pct(adv.length), rejected_label: pct(rej.length), waiting: set.filter((o) => !o.stage || o.stage === 'No reply').length, median_days: med === null ? 'not enough dates' : med + (med === 1 ? ' day' : ' days'), reading: set.length === 0 ? 'No applications' : (set.length < 10 ? 'Too few to read' : 'Directional only') };
    }).filter((r) => r.n > 0 || r.group === 'All applications');
  }
});

dash.calc('interviewview', {
  title: 'Interviews for the lane being viewed',
  description: 'Interviews you recorded for jobs in the lane being viewed: upcoming first (soonest first), then past ones (latest first), with how many days away each is and whether a prep plan and a debrief exist. Interviewer names are never stored, only their role.',
  inputs: ['interviews', 'lanejobs'],
  fn: (interviews, jobs) => {
    const norm = (s) => String(s || '').toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim();
    const dayN = (d) => { const p = String(d).split('-').map(Number); return Date.UTC(p[0], p[1] - 1, p[2]); };
    const t = new Date();
    const today = Date.UTC(t.getFullYear(), t.getMonth(), t.getDate());
    return interviews.filter((i) => jobs.some((j) => norm(j.company) === norm(i.company) && norm(j.title) === norm(i.title))).map((i) => {
      const ok = /^\d{4}-\d{2}-\d{2}$/.test(String(i.date || ''));
      const d = ok ? Math.round((dayN(i.date) - today) / 86400000) : null;
      const upcoming = i.status === 'scheduled' && d !== null && d >= 0;
      let when = i.date || '';
      if (d !== null) when = i.date + (i.time ? ' ' + i.time : '') + (d === 0 ? ' (today)' : (d === 1 ? ' (tomorrow)' : (d > 1 ? ' (in ' + d + ' days)' : ' (' + (-d) + (d === -1 ? ' day ago)' : ' days ago)'))));
      return {
        id: i.id, company: i.company, title: i.title, when_label: when, round: i.round, format: i.format, with_role: i.with_role,
        status_label: i.status === 'scheduled' && d !== null && d < 0 ? 'scheduled (date passed: mark it done)' : i.status,
        prep_label: i.prep_ready ? 'Prep plan ready' : (upcoming ? 'No prep yet: ask Claude to run /interview-prep' : 'No prep plan'),
        debrief_label: i.debrief_done ? 'Debrief written' : (i.status === 'done' ? 'Not yet: ask Claude for a debrief' : ''),
        upcoming: upcoming, days: d, note: i.note,
        sort_key: (upcoming ? '0' : '1') + (upcoming ? String(1000000 + d).slice(-7) : String(1000000 - (d === null ? 0 : d)).slice(-7))
      };
    }).sort((a, b) => a.sort_key.localeCompare(b.sort_key));
  }
});

dash.calc('interviewmeta', {
  title: 'Next interview',
  description: 'The next scheduled interview in the lane being viewed and how far away it is, or a note that none is booked.',
  inputs: ['interviewview'],
  fn: (rows) => {
    const next = rows.filter((r) => r.upcoming).sort((a, b) => a.days - b.days)[0];
    return [{ next_label: next ? next.company + ', ' + (next.round || 'interview') + ': ' + next.when_label + (next.prep_label.indexOf('ready') >= 0 ? '' : '. No prep plan yet') : 'none booked', upcoming_n: rows.filter((r) => r.upcoming).length }];
  }
});

dash.calc('offerview', {
  title: 'Offers for the lane being viewed',
  description: 'Offers you recorded for jobs in the lane being viewed: base, first-year cash (base plus bonus plus sign-on, computed by tools/log-offer.ps1, never by a model), where the base sits inside the posted range, and the response deadline. Equity is shown in the offer words and is not in the first-year figure.',
  inputs: ['offers', 'lanejobs'],
  fn: (offers, jobs) => {
    const norm = (s) => String(s || '').toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim();
    const startsW = (a, b) => !!a && !!b && (a === b || a.indexOf(b + ' ') === 0 || b.indexOf(a + ' ') === 0);
    const dayN = (d) => { const p = String(d).split('-').map(Number); return Date.UTC(p[0], p[1] - 1, p[2]); };
    const t = new Date();
    const today = Date.UTC(t.getFullYear(), t.getMonth(), t.getDate());
    const money = (v) => (v === null || v === undefined || v === '' ? 'not stated' : '$' + Math.round(Number(v)).toLocaleString('en-US'));
    return offers.filter((o) => jobs.some((j) => startsW(norm(j.company), norm(o.company)) && startsW(norm(j.title), norm(o.title)))).map((o) => {
      let dl = o.deadline || 'not stated';
      if (/^\d{4}-\d{2}-\d{2}$/.test(String(o.deadline || ''))) { const d = Math.round((dayN(o.deadline) - today) / 86400000); dl = o.deadline + (d < 0 ? ' (passed)' : (d === 0 ? ' (today)' : ' (' + d + (d === 1 ? ' day left)' : ' days left)'))); }
      return {
        id: o.id, company: o.company, title: o.title, status: o.status, base_label: money(o.base), first_year_label: money(o.first_year_cash),
        bonus_label: o.bonus_pct === null || o.bonus_pct === undefined || o.bonus_pct === '' ? 'not stated' : o.bonus_pct + '%', sign_on_label: money(o.sign_on),
        range_label: o.range_position_pct === null || o.range_position_pct === undefined ? 'not computed' : o.range_position_pct + '% of the way up the posted range',
        deadline_label: dl, equity_note: o.equity_note || 'not stated'
      };
    });
  }
});

dash.calc('newleadsmeta', {
  title: 'New leads from the latest nightly scan',
  description: 'The date of the most recent nightly scan, and how many leads it found that scored 40 or more (or are not scored yet), in the lane being viewed and in the other lane.',
  inputs: ['leads', 'judged'],
  fn: (leads, judged) => {
    const lane = (judged[0] || {}).lane;
    const dates = leads.filter((x) => x.origin === 'Nightly scan' && x.found).map((x) => String(x.found)).sort();
    const latest = dates.length ? dates[dates.length - 1] : '';
    const fresh = leads.filter((x) => latest && String(x.found) === latest && !x.exclusion && !(typeof x.score === 'number' && x.score < 40));
    return [{
      latest: latest,
      mine_n: fresh.filter((x) => x.lane === lane).length,
      other_n: fresh.filter((x) => x.lane !== lane).length,
      other_label: lane === 'ic' ? 'Leadership roles' : 'Hands-on roles',
      all_n: fresh.length
    }];
  }
});

dash.calc('newleads', {
  title: 'Apply next',
  description: 'The five best-scoring leads in the lane being viewed that you have not managed yet: no status beyond New or Reviewed, not set aside as a developer role, and not scored below 40.',
  inputs: ['laneleads'],
  fn: (leads) => leads
    .filter((x) => x.lead_group === 'todo' && !x.exclusion && x.age_group !== 'stale' && typeof x.score === 'number' && x.score >= 40)
    .sort((a, b) => b.score - a.score || a.order - b.order)
    .slice(0, 5)
});

dash.calc('overview', {
  title: 'Lead pipeline at a glance',
  description: 'Counts for the lane being viewed: leads not yet managed, leads kicked out by a score below 40, leads set aside as developer roles, leads rejected by the company, leads applied or further along, the average pay range of the leads that state pay, and how many leads pay above and below the average midpoint.',
  inputs: ['laneleads', 'leads'],
  fn: (leads, allLeads) => {
    const nums = (s) => (String(s || '').match(/\d[\d,]*(?:\.\d+)?\s*[kK]?/g) || []).map((x) => {
      const k = /[kK]\s*$/.test(x);
      const v = Number(x.replace(/[^\d.]/g, ''));
      return k ? v * 1000 : v;
    }).filter((v) => v >= 1000);
    const isDev = (x) => x.exclusion === 'developer';
    const isNotQ = (x) => !isDev(x) && typeof x.score === 'number' && x.score < 40;
    const active = leads.filter((x) => !isDev(x) && !isNotQ(x));
    const pays = leads.map((x) => nums(x.salary)).filter((n) => n.length);
    const avg = (a) => (a.length ? a.reduce((s, v) => s + v, 0) / a.length : null);
    const lo = avg(pays.map((n) => Math.min.apply(null, n)));
    const hi = avg(pays.map((n) => Math.max.apply(null, n)));
    const k = (v) => '$' + Math.round(v / 1000) + 'K';
    return [{
      leads_all: leads.length,
      leads_active: active.length,
      leads_todo: active.filter((x) => x.lead_group === 'todo').length,
      leads_notq: leads.filter(isNotQ).length,
      leads_devx: leads.filter(isDev).length,
      leads_applied: leads.filter((x) => x.lead_group === 'applied').length,
      leads_rejected: leads.filter((x) => x.status === 'Rejected').length,
      leads_new: leads.filter((x) => x.is_new).length,
      leads_applied_closed: leads.filter((x) => x.lead_group === 'applied' && x.closed_on).length,
      leads_stale: active.filter((x) => x.lead_group === 'todo' && x.age_group === 'stale').length,
      leads_lost: leads.filter((x) => !isDev(x) && (isNotQ(x) || x.status === 'Closed')).length,
      leads_missed: leads.filter((x) => x.status === 'Closed').length,
      leads_missed_good: leads.filter((x) => x.status === 'Closed' && typeof x.score === 'number' && x.score >= 70).length,
      leads_missed_all: allLeads.filter((x) => x.status === 'Closed').length,
      new_day: (leads.find((x) => x.is_new) || {}).found || 'none yet',
      pay_n: pays.length,
      pay_label: lo === null ? 'not shown' : k(lo) + ' to ' + k(hi),
      pay_avg_label: lo === null ? 'not shown' : k((lo + hi) / 2),
      pay_above: leads.filter((x) => x.pay_group === 'above').length,
      pay_below: leads.filter((x) => x.pay_group === 'below').length
    }];
  }
});

dash.calc('leadsperday', {
  title: 'Leads added per day',
  description: 'How many leads went on the board each day in the lane being viewed (the last 10 days that have leads), split by how they were found.',
  inputs: ['laneleads'],
  fn: (leads) => {
    const by = {};
    leads.forEach((x) => {
      const d = String(x.found || '').slice(0, 10);
      if (!/^\d{4}-\d{2}-\d{2}$/.test(d)) return;
      const r = by[d] = by[d] || { day: d, nightly: 0, you: 0, search: 0, total: 0 };
      r[x.origin_group] += 1;
      r.total += 1;
    });
    return Object.keys(by).sort().slice(-10).reverse().map((d) => by[d]);
  }
});

dash.calc('laneleads', {
  title: 'Job leads for this lane',
  description: 'Roles found by search in your target area or remote, for the lane being viewed, newest first and best score first within a day. Leads from the latest nightly scan are marked NEW. Each lead shows the date it was added, and its status is taken from your tracker when the same job was reviewed there, so a job you applied for always shows as applied. Nothing from the other lane is shown.',
  inputs: ['leads', 'judged', 'newleadsmeta', 'jobs', 'leadstatus', 'screen', 'reviews', 'resumefiles'],
  fn: (leads, judged, meta, jobs, leadstatus, screen, reviews, resumefiles) => {
    const fileFor = (x) => {
      const hits = resumefiles.filter((f) => startsW(nrm2(f.company), nrm2(x.company)) && (nrm2(f.title) === nrm2(x.title) || startsW(nrm2(f.title), nrm2(x.title))));
      if (!hits.length) return { custom_file: '', custom_path: '', custom_url: '' };
      const best = hits.slice().sort((a, b) => String(b.built || '').localeCompare(String(a.built || '')) || String(b.version || '').localeCompare(String(a.version || '')))[0];
      return { custom_file: best.file, custom_path: best.path, custom_url: best.url || '' };
    };
    // Generic resume: the master resume of the lead's job type (resumefiles rows carry master_for, from config/job-families.json).
    const masterName = (f) => String(f || '').replace(/^.* - Resume - Master - /, '').replace(/\.docx$/i, '');
    const genericFor = (x) => {
      const none = { generic_file: '', generic_url: '', generic_path: '', generic_name: '', generic_family: '' };
      if (x.lane === 'ic') return none;
      const fam = String(x.family || '');
      const has = (f, k) => String(f.master_for || '').split(',').indexOf(k) >= 0;
      const m = (fam && resumefiles.find((f) => has(f, fam))) || resumefiles.find((f) => has(f, 'default'));
      if (!m) return none;
      return { generic_file: m.file, generic_url: m.url || '', generic_path: m.path || '', generic_name: masterName(m.file), generic_family: (fam && has(m, fam)) ? fam : 'default' };
    };
    const latest = (meta[0] || {}).latest;
    const norm = (s) => String(s || '').toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim();
    const nrm2 = (s) => norm(String(s || '').replace(/&/g, ' and '));
    const startsW = (a, b) => !!a && !!b && (a === b || a.indexOf(b + ' ') === 0 || b.indexOf(a + ' ') === 0);
    const capR = (s) => (s ? s.charAt(0).toUpperCase() + s.slice(1) : '');
    const screenFor = (x) => screen.find((q) => startsW(nrm2(q.company), nrm2(x.company)) && nrm2(q.title) === nrm2(x.title)) || screen.find((q) => startsW(nrm2(q.company), nrm2(x.company)) && startsW(nrm2(q.title), nrm2(x.title))) || null;
    const levelOf = (t) => {
      const s = String(t || '').toLowerCase();
      if (/\b(chief|evp|svp)\b|executive vice president|senior vice president|\bvice president\b|\bvp\b/.test(s)) return { level_label: 'VP and above', level_group: 'exec', level_rank: 0 };
      if (/\bavp\b|assistant vice president/.test(s)) return { level_label: 'AVP', level_group: 'exec', level_rank: 1 };
      if (/\bmanaging director\b/.test(s)) return { level_label: 'Managing Director', level_group: 'exec', level_rank: 2 };
      if (/\bhead of\b|^head\b/.test(s)) return { level_label: 'Head of', level_group: 'exec', level_rank: 3 };
      if (/director/.test(s)) return { level_label: 'Director', level_group: 'exec', level_rank: 4 };
      return { level_label: 'Manager, lead or principal', level_group: 'other', level_rank: 6 };
    };
    const draftKey = (r) => { const j = String(r.job || ''); const i = j.indexOf(' - '); return i < 0 ? ['', nrm2(j)] : [nrm2(j.slice(0, i)), nrm2(j.slice(i + 3))]; };
    const customOf = (x) => {
      if (x.lane === 'ic') return { custom_label: 'IC build already used', custom_gain: null, custom_why: 'This lead is scored on the hands-on resume built for it, so there is no separate generic score to compare.' };
      if (typeof x.score !== 'number') return { custom_label: 'Not scored', custom_gain: null, custom_why: 'The lead has no score yet.' };
      const ds = reviews.filter((r) => r.kind === 'draft' && r.lane === x.lane && typeof r.score === 'number' && (() => { const k = draftKey(r); return startsW(k[0], nrm2(x.company)) && (k[1] === nrm2(x.title) || startsW(k[1], nrm2(x.title))); })());
      if (!ds.length) return { custom_label: 'Not tested', custom_gain: null, custom_why: 'No custom resume has been built and scored for this lead yet. Ask Claude to build one to see whether it gains 5 points or more.' };
      const best = ds.reduce((a, b) => (b.score > a.score ? b : a));
      const gain = Math.round((best.score - x.score) * 10) / 10;
      const sign = gain > 0 ? '+' : '';
      return { custom_label: gain >= 5 ? 'Use custom (+' + gain + ')' : 'Resume file is fine (' + sign + gain + ')', custom_gain: gain, custom_why: 'Best custom build scored ' + best.score + (best.resume_name ? ' (' + best.resume_name + ')' : '') + ' against ' + x.score + ' on your resume. Use the custom resume when it gains 5 points or more.' };
    };
    const urlKey = (u) => String(u || '').split('?')[0].replace(/\/+$/, '').toLowerCase();
    const appliedSet = ['Applied', 'Interviewing', 'Offer', 'Rejected', 'Withdrawn'];
    const passedSet = ['Passed', 'Closed'];
    const t0 = new Date();
    const today0 = Date.UTC(t0.getFullYear(), t0.getMonth(), t0.getDate());
    const dayOf = (d) => { const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(d || '')); return m ? Date.UTC(+m[1], +m[2] - 1, +m[3]) : null; };
    const ageOf = (x) => {
      const posted = dayOf(x.posted);
      const base = posted !== null ? posted : dayOf(x.found);
      if (base === null) return { age_days: null, age_group: '', age_label: '' };
      const days = Math.max(0, Math.round((today0 - base) / 86400000));
      const group = days <= 21 ? 'fresh' : (days <= 45 ? 'aging' : 'stale');
      const basis = posted === null ? ' since added' : (x.posted_basis === 'estimated' ? ' (estimated)' : '');
      return { age_days: days, age_group: group, age_label: (days === 0 ? 'today' : days + (days === 1 ? ' day' : ' days')) + basis + (group === 'stale' ? ', stale' : (group === 'aging' ? ', aging' : '')) };
    };
    const payNums = (s) => (String(s || '').match(/\d[\d,]*(?:\.\d+)?\s*[kK]?/g) || []).map((v) => { const kk = /[kK]\s*$/.test(v); const n = Number(v.replace(/[^\d.]/g, '')); return kk ? n * 1000 : n; }).filter((n) => n >= 1000);
    const payK = (v) => '$' + Math.round(v / 1000) + 'K';
    // Pay against the lane's average: each lead's midpoint ((low + high) / 2 of the pay it states) against the average midpoint of every
    // lead in this lane that states pay (the same leads as the Average pay range tile). No pay stated = 'none'.
    const payCompare = (rows) => {
      const mids = rows.map((x) => { const n = payNums(x.salary); return n.length ? (Math.min.apply(null, n) + Math.max.apply(null, n)) / 2 : null; });
      const have = mids.filter((m) => m !== null);
      const avg = have.length ? have.reduce((s, v) => s + v, 0) / have.length : null;
      return rows.map((x, i) => {
        const m = mids[i];
        if (m === null || avg === null) return Object.assign({}, x, { pay_mid: null, pay_avg: avg, pay_group: 'none', pay_cmp: 'No pay shown' });
        const g = m >= avg ? 'above' : 'below';
        return Object.assign({}, x, { pay_mid: m, pay_avg: avg, pay_group: g, pay_cmp: (g === 'above' ? 'Above' : 'Below') + ' average by ' + payK(Math.abs(m - avg)) + ' (midpoint ' + payK(m) + ' vs ' + payK(avg) + ')' });
      });
    };
    return payCompare(leads.filter((x) => x.lane === (judged[0] || {}).lane)
      .map((x) => {
        const job = jobs.find((q) => (urlKey(q.url) && urlKey(q.url) === urlKey(x.link)) || (norm(q.company) === norm(x.company) && norm(q.title) === norm(x.title)));
        const man = leadstatus.find((m) => m.id === x.id && m.status);
        const status = man ? man.status : (job && (appliedSet.includes(job.status) || passedSet.includes(job.status)) ? job.status : x.status);
        const group = appliedSet.includes(status) ? 'applied' : (passedSet.includes(status) ? 'passed' : 'todo');
        const og = x.origin === 'Nightly scan' ? 'nightly' : (x.origin === 'You provided' ? 'you' : 'search');
        const ol = og === 'nightly' ? 'Nightly scan' : (og === 'you' ? 'You sent or pasted it' : 'Earlier search');
        const sc = screenFor(x);
        const risk = sc ? capR(sc.overall) : 'Not checked';
        const riskWhy = sc ? [].concat(sc.reasons || []).join(' | ') : 'No screen-risk check has been run for this lead yet.';
        return Object.assign({}, x, { status: status, status_manual: !!man, lead_group: group, origin_group: og, origin_label: ol, risk: risk, risk_rank: sc ? ({ high: 0, medium: 1, low: 2 }[sc.overall] === undefined ? 3 : { high: 0, medium: 1, low: 2 }[sc.overall]) : 4, risk_why: riskWhy, risk_referral: !!(sc && sc.referral) }, levelOf(x.title), customOf(x), fileFor(x), genericFor(x));
      })
      .map((x) => Object.assign({}, x, { is_new: !!latest && String(x.found) === latest, found_label: (latest && String(x.found) === latest ? 'NEW ' : '') + (x.found || '') }, ageOf(x)))
      .sort((a, b) => String(b.found || '').localeCompare(String(a.found || '')) || (typeof b.score === 'number' ? b.score : -1) - (typeof a.score === 'number' ? a.score : -1) || a.order - b.order));
  }
});
