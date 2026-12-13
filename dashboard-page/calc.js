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

dash.calc('newleads', {
  title: 'Apply next',
  description: 'The five best-scoring leads in the lane being viewed that you have not managed yet: no status beyond New or Reviewed, and not scored below 40.',
  inputs: ['laneleads'],
  fn: (leads) => leads
    .filter((x) => x.lead_group === 'todo' && x.age_group !== 'stale' && typeof x.score === 'number' && x.score >= 40)
    .sort((a, b) => b.score - a.score || a.order - b.order)
    .slice(0, 5)
});

dash.calc('overview', {
  title: 'Lead pipeline at a glance',
  description: 'Counts for the lane being viewed: leads not yet managed, leads kicked out by a score below 40, leads rejected by the company, leads applied or further along, the leads pulled by the last search, and the average pay range of the leads that state pay.',
  inputs: ['laneleads'],
  fn: (leads) => {
    const nums = (s) => (String(s || '').match(/\d[\d,]*(?:\.\d+)?\s*[kK]?/g) || []).map((x) => {
      const k = /[kK]\s*$/.test(x);
      const v = Number(x.replace(/[^\d.]/g, ''));
      return k ? v * 1000 : v;
    }).filter((v) => v >= 1000);
    const isNotQ = (x) => typeof x.score === 'number' && x.score < 40;
    const active = leads.filter((x) => !isNotQ(x));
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
      leads_applied: leads.filter((x) => x.lead_group === 'applied').length,
      leads_rejected: leads.filter((x) => x.status === 'Rejected').length,
      leads_new: leads.filter((x) => x.is_new).length,
      leads_applied_closed: leads.filter((x) => x.lead_group === 'applied' && x.closed_on).length,
      leads_stale: active.filter((x) => x.lead_group === 'todo' && x.age_group === 'stale').length,
      new_day: (leads.find((x) => x.is_new) || {}).found || 'none yet',
      pay_n: pays.length,
      pay_label: lo === null ? 'not shown' : k(lo) + ' to ' + k(hi)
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

dash.calc('newleadsmeta', {
  title: 'New leads from the latest nightly scan',
  description: 'The date of the most recent nightly scan, and how many leads it found that scored 40 or more (or are not scored yet), in the lane being viewed and in the other lane.',
  inputs: ['leads', 'judged'],
  fn: (leads, judged) => {
    const lane = (judged[0] || {}).lane;
    const dates = leads.filter((x) => x.origin === 'Nightly scan' && x.found).map((x) => String(x.found)).sort();
    const latest = dates.length ? dates[dates.length - 1] : '';
    const fresh = leads.filter((x) => latest && String(x.found) === latest && !(typeof x.score === 'number' && x.score < 40));
    return [{
      latest: latest,
      mine_n: fresh.filter((x) => x.lane === lane).length,
      other_n: fresh.filter((x) => x.lane !== lane).length,
      other_label: lane === 'ic' ? 'Leadership roles' : 'Hands-on roles',
      all_n: fresh.length
    }];
  }
});

dash.calc('laneleads', {
  title: 'Job leads for this lane',
  description: 'Roles found by search in your target area or remote, for the lane being viewed, newest first and best score first within a day. Leads from the latest nightly scan are marked NEW. Each lead shows the date it was added, and its status is taken from your tracker when the same job was reviewed there, so a job you applied for always shows as applied. Nothing from the other lane is shown.',
  inputs: ['leads', 'judged', 'newleadsmeta', 'jobs', 'leadstatus', 'screen'],
  fn: (leads, judged, meta, jobs, leadstatus, screen) => {
    const latest = (meta[0] || {}).latest;
    const norm = (s) => String(s || '').toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim();
    const nrm2 = (s) => norm(String(s || '').replace(/&/g, ' and '));
    const startsW = (a, b) => !!a && !!b && (a === b || a.indexOf(b + ' ') === 0 || b.indexOf(a + ' ') === 0);
    const capR = (s) => (s ? s.charAt(0).toUpperCase() + s.slice(1) : '');
    const screenFor = (x) => screen.find((q) => startsW(nrm2(q.company), nrm2(x.company)) && nrm2(q.title) === nrm2(x.title)) || screen.find((q) => startsW(nrm2(q.company), nrm2(x.company)) && startsW(nrm2(q.title), nrm2(x.title))) || null;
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
    return leads.filter((x) => x.lane === (judged[0] || {}).lane)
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
        return Object.assign({}, x, { status: status, status_manual: !!man, lead_group: group, origin_group: og, origin_label: ol, risk: risk, risk_rank: sc ? ({ high: 0, medium: 1, low: 2 }[sc.overall] === undefined ? 3 : { high: 0, medium: 1, low: 2 }[sc.overall]) : 4, risk_why: riskWhy, risk_referral: !!(sc && sc.referral) });
      })
      .map((x) => Object.assign({}, x, { is_new: !!latest && String(x.found) === latest, found_label: (latest && String(x.found) === latest ? 'NEW ' : '') + (x.found || '') }, ageOf(x)))
      .sort((a, b) => String(b.found || '').localeCompare(String(a.found || '')) || (typeof b.score === 'number' ? b.score : -1) - (typeof a.score === 'number' ? a.score : -1) || a.order - b.order);
  }
});
