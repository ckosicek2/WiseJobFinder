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

dash.calc('newleads', {
  title: 'New leads in this lane',
  description: 'Leads from the latest nightly scan for the lane being viewed, best score first. Leads that scored below 40 are left out. Nothing from the other lane is shown.',
  inputs: ['leads', 'judged', 'newleadsmeta'],
  fn: (leads, judged, meta) => {
    const lane = (judged[0] || {}).lane;
    const latest = (meta[0] || {}).latest;
    return leads
      .filter((x) => latest && String(x.found) === latest && x.lane === lane && !(typeof x.score === 'number' && x.score < 40))
      .sort((a, b) => (typeof b.score === 'number' ? b.score : -1) - (typeof a.score === 'number' ? a.score : -1) || a.order - b.order);
  }
});

dash.calc('laneleads', {
  title: 'Job leads for this lane',
  description: 'Roles found by search in your target area or remote, for the lane being viewed, newest first and best score first within a day. Leads from the latest nightly scan are marked NEW. Each lead shows the date it was added, and its status is taken from your tracker when the same job was reviewed there, so a job you applied for always shows as applied. Nothing from the other lane is shown.',
  inputs: ['leads', 'judged', 'newleadsmeta', 'jobs', 'leadstatus'],
  fn: (leads, judged, meta, jobs, leadstatus) => {
    const latest = (meta[0] || {}).latest;
    const norm = (s) => String(s || '').toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim();
    const urlKey = (u) => String(u || '').split('?')[0].replace(/\/+$/, '').toLowerCase();
    const appliedSet = ['Applied', 'Interviewing', 'Offer', 'Rejected', 'Withdrawn'];
    const passedSet = ['Passed', 'Closed'];
    return leads.filter((x) => x.lane === (judged[0] || {}).lane)
      .map((x) => {
        const job = jobs.find((q) => (urlKey(q.url) && urlKey(q.url) === urlKey(x.link)) || (norm(q.company) === norm(x.company) && norm(q.title) === norm(x.title)));
        const man = leadstatus.find((m) => m.id === x.id && m.status);
        const status = man ? man.status : (job && (appliedSet.includes(job.status) || passedSet.includes(job.status)) ? job.status : x.status);
        const group = appliedSet.includes(status) ? 'applied' : (passedSet.includes(status) ? 'passed' : 'todo');
        const og = x.origin === 'Nightly scan' ? 'nightly' : (x.origin === 'You provided' ? 'you' : 'search');
        const ol = og === 'nightly' ? 'Nightly scan' : (og === 'you' ? 'You sent or pasted it' : 'Earlier search');
        return Object.assign({}, x, { status: status, status_manual: !!man, lead_group: group, origin_group: og, origin_label: ol });
      })
      .map((x) => Object.assign({}, x, { is_new: !!latest && String(x.found) === latest, found_label: (latest && String(x.found) === latest ? 'NEW ' : '') + (x.found || '') }))
      .sort((a, b) => String(b.found || '').localeCompare(String(a.found || '')) || (typeof b.score === 'number' ? b.score : -1) - (typeof a.score === 'number' ? a.score : -1) || a.order - b.order);
  }
});
