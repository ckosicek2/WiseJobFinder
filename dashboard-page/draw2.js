const jh = window.jh;
const num = jh.num;
const secs = Array.from(document.querySelectorAll('.jh-sec'));
const tabs = Array.from(document.querySelectorAll('.jh-tab'));

function openTab(id) {
  tabs.forEach((b) => b.setAttribute('aria-selected', b.dataset.tab === id ? 'true' : 'false'));
  secs.forEach((s) => { s.hidden = s.id !== id; });
  dash.setLink(id);
}
tabs.forEach((b) => b.addEventListener('click', () => openTab(b.dataset.tab)));
const startTab = (window.location.hash || '').replace('#', '');
if (startTab && secs.some((s) => s.id === startTab)) openTab(startTab);
window.addEventListener('beforeprint', () => secs.forEach((s) => { s.hidden = false; }));
window.addEventListener('afterprint', () => {
  const cur = tabs.find((b) => b.getAttribute('aria-selected') === 'true');
  secs.forEach((s) => { s.hidden = !cur || s.id !== cur.dataset.tab; });
});

const segs = Array.from(document.querySelectorAll('.jh-seg'));
segs.forEach((b) => b.addEventListener('click', () => dash.setParams({ lane: b.dataset.lane, resume: null })));
dash.onData(() => {
  const lane = dash.params().lane === 'ic' ? 'ic' : 'leadership';
  segs.forEach((b) => b.setAttribute('aria-pressed', b.dataset.lane === lane ? 'true' : 'false'));
  document.querySelectorAll('[data-only-lane]').forEach((p) => { p.hidden = p.dataset.onlyLane !== lane; });
  const jd = dash.data('judged');
  const row = jd.status === 'ok' && jd.data.length ? jd.data[0] : null;
  const unscored = !!row && (row.score === null || row.score === undefined);
  document.querySelectorAll('.jh-unscored').forEach((p) => { p.hidden = !unscored; });
});

const fFix = document.getElementById('f-fix');
const fState = document.getElementById('f-state');
const fStuck = document.getElementById('f-stuck');
const fCov = document.getElementById('f-cov');
const fSStatus = document.getElementById('f-sstatus');
[fFix, fState, fStuck].forEach((c) => c && c.addEventListener('change', () => {
  jh.f.fix = fFix.value; jh.f.state = fState.value; jh.f.stuck = fStuck.checked;
  dash.draw('gapsBody');
}));
if (fCov) fCov.addEventListener('change', () => { jh.f.cov = fCov.value; dash.draw('coverageBody'); });
if (fSStatus) fSStatus.addEventListener('change', () => { jh.f.storyStatus = fSStatus.value; dash.draw('storyCards'); });

function fillBody(el, rows, cols, key) {
  const pg = jh.paged(el, rows, 25);
  const tr = d3.select(el).selectAll('tr').data(pg.rows, (r) => r[key]).join('tr').attr('data-key', (r) => r[key]);
  tr.selectAll('td').data((r) => cols.map((c) => ({ c: c, r: r }))).join('td')
    .attr('class', (d) => (d.c.cls ? d.c.cls(d.r[d.c.f], d.r) : null))
    .each(function (d) {
      if (d.c.widget) { d.c.widget(this, d.r); return; }
      const v = d.r[d.c.f];
      this.textContent = (v === null || v === undefined) ? '' : (typeof v === 'number' ? num(v) : String(v));
    });
  pg.done();
}
window.fillBody = fillBody; // draw3.js uses it, and each file runs in its own scope
const gradeCls = (v) => v === 'Met' ? 'jh-ok' : (v === 'Partial' ? 'jh-warn' : (v === 'Missing' ? 'jh-bad' : null));
const long = () => 'jh-long';

dash.draw('jobMatrixBody', (el) => {
  const rows = jh.okRows('jobpick');
  if (!rows) { el.replaceChildren(); return; }
  const cell = (c) => (td, r) => {
    td.textContent = (r[c] === null || r[c] === undefined) ? '' : num(r[c]);
    td.title = r['note_' + c] ? r['note_' + c] : 'Nothing lost in this category';
  };
  const cols = [
    { f: 'job' },
    { f: 'lane' },
    { f: 'status' },
    { f: 'resume_name', widget: (td, r) => { td.textContent = r.resume_name + (r.on_judged ? '' : ' (latest run; the judged version was never scored for this job)'); } },
    { f: 'score' }
  ];
  ['A', 'B', 'C', 'D', 'E', 'F'].forEach((c) => cols.push({ f: c, widget: cell(c) }));
  fillBody(el, rows, cols, 'id');
});

dash.draw('screenBody', (el) => {
  const rows = jh.okRows('screenview');
  if (!rows) { el.replaceChildren(); return; }
  const risk = (v) => (v === 'High' ? 'jh-bad' : (v === 'Medium' ? 'jh-warn' : (v === 'Low' ? 'jh-ok' : null)));
  const fit = (v) => (v === 'Weak' ? 'jh-bad' : (v === 'Partial' ? 'jh-warn' : (v === 'Strong' ? 'jh-ok' : null)));
  fillBody(el, rows, [
    { f: 'company' },
    { f: 'title' },
    { f: 'score' },
    { f: 'overall', cls: risk, widget: (td, r) => { td.textContent = r.overall; td.title = r.reasons; } },
    { f: 'level_label' },
    { f: 'title_match', cls: fit },
    { f: 'domain_match', cls: fit },
    { f: 'narrow' },
    { f: 'referral_label' },
    { f: 'stage' },
    { f: 'days_label' }
  ], 'id');
});

dash.draw('screenEmpty', (el) => {
  const rows = jh.okRows('screenview');
  el.textContent = rows && !rows.length ? 'No job in this lane has a screen-risk check yet.' : '';
});

dash.draw('jobsBody', (el) => {
  const rows = jh.okRows('jobscores');
  if (!rows) { el.replaceChildren(); return; }
  fillBody(el, rows, [{ f: 'company' }, { f: 'title' }, { f: 'lane' }, { f: 'status' }, { f: 'posture' }, { f: 'versions' }, { f: 'drafts' }, { f: 'first_score' }, { f: 'judged_score' }, { f: 'last_date' }], 'id');
});

dash.draw('jobsEmpty', (el) => {
  const rows = jh.okRows('jobscores');
  el.textContent = rows && !rows.length ? 'No job in this lane has been reviewed yet. Send a LinkedIn link for a role that fits this resume.' : '';
});

dash.draw('runsBody', (el) => {
  const rows = jh.okRows('laneruns');
  if (!rows) { el.replaceChildren(); return; }
  fillBody(el, rows, [{ f: 'label' }, { f: 'resume_name' }, { f: 'date' }, { f: 'kind' }, { f: 'score' }, { f: 'raw' }, { f: 'e_score' }, { f: 'f_score' }, { f: 'lens_min' }, { f: 'lens_max' }, { f: 'up_skeptic' }, { f: 'disputes' }, { f: 'judged_label', cls: (v) => (v ? 'jh-ok' : null) }, { f: 'note', cls: long }], 'id');
});

dash.draw('gapsBody', (el) => {
  const all = jh.okRows('gapsjudged');
  if (!all) { el.replaceChildren(); return; }
  const rows = all.filter((g) => (!jh.f.fix || g.fix_type === jh.f.fix) && (!jh.f.state || g.state === jh.f.state) && (!jh.f.stuck || g.stuck === true));
  const progress = (td, r) => {
    const sel = d3.select(td).selectAll('select').data([r]).join('select').attr('class', 'dash-select jh-mini').attr('aria-label', 'My progress on ' + r.tag);
    sel.selectAll('option').data(['todo', 'doing', 'done']).join('option').attr('value', (s) => s).text((s) => ({ todo: 'Not started', doing: 'In progress', done: 'Done' }[s]));
    sel.property('value', r.my_state);
    sel.on('change', function (event, d) { jh.save('actions', d.tag, { state: this.value }); });
  };
  fillBody(el, rows, [{ f: 'tag' }, { f: 'state' }, { f: 'points_lost' }, { f: 'seen' }, { f: 'trend', cls: (v) => v === 'Not improving' || v === 'Getting worse' ? 'jh-bad' : (v === 'Improving' || v === 'Closed' ? 'jh-ok' : null) }, { f: 'fix_type' }, { f: 'category' }, { f: 'how_to_close', cls: long }, { f: 'my_state', widget: progress }], 'tag');
});

dash.draw('gapsEmpty', (el) => {
  const rows = jh.okRows('gapsjudged');
  el.textContent = rows && !rows.length ? 'This resume version has no scored gaps yet.' : '';
});

dash.draw('coverageBody', (el) => {
  const all = jh.okRows('coverjudged');
  if (!all) { el.replaceChildren(); return; }
  const rows = all.filter((r) => jh.f.cov === 'all' || (jh.f.cov === 'gap' && r.grade !== 'Met') || (jh.f.cov === 'none' && r.evidence === 'none'));
  fillBody(el, rows, [{ f: 'id' }, { f: 'text', cls: long }, { f: 'category' }, { f: 'importance' }, { f: 'grade', cls: gradeCls }, { f: 'evidence' }, { f: 'kept_bullets' }, { f: 'cut_bullets' }], 'id');
});

dash.draw('resumesBody', (el) => {
  const rows = jh.okRows('resview');
  if (!rows) { el.replaceChildren(); return; }
  fillBody(el, rows, [{ f: 'name' }, { f: 'lane_label' }, { f: 'kind' }, { f: 'posture' }, { f: 'bullets' }, { f: 'words' }, { f: 'builder_pct' }, { f: 'score' }, { f: 'state_label', cls: (v) => (String(v).indexOf('Judged') === 0 ? 'jh-ok' : null) }, { f: 'note', cls: long }], 'id');
});

dash.draw('jobCards', (el) => {
  const all = jh.okRows('lanejobs');
  if (!all) { el.textContent = '—'; return; }
  Array.from(el.childNodes).forEach((c) => { if (c.nodeType === 3) c.remove(); });
  const pgJ = jh.paged(el, all, 10);
  const jobs = pgJ.rows;
  const notes = jh.okRows('notes') || [];
  const statuses = ['Reviewed', 'Planned', 'Applied', 'Interviewing', 'Offer', 'Rejected', 'Passed', 'Withdrawn'];
  const card = d3.select(el).selectAll('article.jh-jobcard').data(jobs, (j) => j.id).join((e) => {
    const a = e.append('article').attr('class', 'jh-panel jh-jobcard');
    a.append('h4').attr('class', 'jh-h3 jh-jc-title');
    a.append('p').attr('class', 'jh-help jh-jc-meta');
    a.append('p').attr('class', 'jh-help').append('a').attr('class', 'jh-jc-link').attr('target', '_blank').attr('rel', 'noopener');
    a.append('label').attr('class', 'jh-field').text('Next step').append('input').attr('class', 'jh-in jh-jc-step').attr('type', 'text');
    a.append('label').attr('class', 'jh-field').text('Next step date').append('input').attr('class', 'jh-in jh-jc-date').attr('type', 'date');
    a.append('label').attr('class', 'jh-field').text('Notes').append('textarea').attr('class', 'jh-ta jh-jc-note');
    a.append('label').attr('class', 'jh-field').text('Status').append('select').attr('class', 'dash-select jh-jc-status');
    a.append('p').attr('class', 'jh-help jh-jc-tell');
    return a;
  });
  card.each(function (j) {
    const a = d3.select(this);
    const n = notes.find((x) => x.id === j.id) || {};
    const t = a.select('.jh-jc-title');
    t.selectAll('*').remove();
    t.append('span').attr('data-source', 'jobs').attr('data-field', 'company').attr('data-where', 'id=' + j.id).text(j.company);
    t.append('span').text(' - ');
    t.append('span').attr('data-source', 'jobs').attr('data-field', 'title').attr('data-where', 'id=' + j.id).text(j.title);
    a.select('.jh-jc-meta').text('Lane: ' + (j.lane === 'ic' ? 'IC' : 'Leadership') + '. Resume posture: ' + (j.posture || 'none yet') + '. Location: ' + (j.location || 'not listed') + '.');
    a.select('.jh-jc-link').attr('href', String(j.url || '').startsWith('https://') ? j.url : null).text('Open the posting');
    const setv = (sel, v) => {
      const node = a.select(sel).node();
      const val = v || '';
      if (node && document.activeElement !== node && !node.__dirty && node.value !== val) node.value = val;
    };
    setv('.jh-jc-step', n.next_step); setv('.jh-jc-date', n.next_date); setv('.jh-jc-note', n.note);
    const persist = () => {
      const dnode = a.select('.jh-jc-date').node();
      const snap = a.selectAll('.jh-jc-step, .jh-jc-date, .jh-jc-note').nodes().map((x) => x.value).join('|');
      return jh.save('notes', j.id, { next_step: a.select('.jh-jc-step').node().value, next_date: (dnode.value && dnode.validity.valid) ? dnode.value : '', note: a.select('.jh-jc-note').node().value }).then((ok) => {
        if (ok && a.selectAll('.jh-jc-step, .jh-jc-date, .jh-jc-note').nodes().map((x) => x.value).join('|') === snap) a.selectAll('.jh-jc-step, .jh-jc-date, .jh-jc-note').each(function () { this.__dirty = false; });
      });
    };
    jh.autosave(a.selectAll('.jh-jc-step, .jh-jc-date, .jh-jc-note').nodes(), persist);
    const sel = a.select('.jh-jc-status');
    sel.selectAll('option').data(statuses).join('option').attr('value', (s) => s).text((s) => s);
    sel.property('value', j.status);
    sel.on('change', function () { a.select('.jh-jc-tell').text('To record this, tell Claude: Mark ' + j.company + ' as ' + this.value); });
  });
  pgJ.done();
});

dash.draw('questions', (el) => {
  const all = jh.okRows('questions');
  if (!all) { el.textContent = '—'; return; }
  Array.from(el.childNodes).forEach((c) => { if (c.nodeType === 3) c.remove(); });
  const pgQ = jh.paged(el, all.filter((q) => q.lane === jh.lane()), 10);
  const qs = pgQ.rows;
  const ans = jh.okRows('answers') || [];
  const card = d3.select(el).selectAll('article.jh-q').data(qs, (r) => r.id).join((e) => {
    const a = e.append('article').attr('class', 'jh-panel jh-q');
    const hd = a.append('div').attr('class', 'jh-q-head');
    hd.append('b').attr('class', 'jh-q-topic');
    hd.append('span').attr('class', 'jh-q-pts');
    a.append('p').attr('class', 'jh-q-text');
    a.append('p').attr('class', 'jh-help jh-q-unlocks');
    a.append('textarea').attr('class', 'jh-ta').attr('placeholder', 'Type only what is true. Leave blank if it does not apply.').attr('aria-label', 'Your answer');
    return a;
  });
  card.each(function (r) {
    const a = d3.select(this);
    a.select('.jh-q-topic').attr('data-source', 'questions').attr('data-field', 'topic').attr('data-where', 'id=' + r.id).text(r.topic);
    const pts = a.select('.jh-q-pts');
    pts.selectAll('*').remove();
    if (r.points > 0) {
      pts.append('span').text('worth up to +');
      pts.append('b').attr('data-source', 'questions').attr('data-field', 'points').attr('data-where', 'id=' + r.id).text(num(r.points));
    } else {
      pts.append('span').text('no score change');
    }
    a.select('.jh-q-text').attr('data-source', 'questions').attr('data-field', 'question').attr('data-where', 'id=' + r.id).text(r.question);
    a.select('.jh-q-unlocks').text('Unlocks: ' + r.unlocks + (r.points_note ? ' (' + r.points_note + ')' : ''));
    const ta = a.select('textarea').node();
    const saved = (ans.find((x) => x.id === r.id) || {}).answer || '';
    if (document.activeElement !== ta && !ta.__dirty && ta.value !== saved) ta.value = saved;
    jh.autosave([ta], () => { const snap = ta.value; return jh.save('answers', r.id, { answer: snap }).then((ok) => { if (ok && ta.value === snap) ta.__dirty = false; }); });
  });
  pgQ.done();
});

dash.draw('qEmpty', (el) => {
  const all = jh.okRows('questions');
  el.textContent = all && !all.some((q) => q.lane === jh.lane()) ? 'No questions for this lane yet. They appear after a posting that fits this lane is reviewed.' : '';
});

dash.draw('themeSelect', (sel) => {
  const rows = (jh.okRows('learnings') || []).filter((r) => !r.lane || r.lane === 'both' || r.lane === jh.lane());
  const themes = Array.from(new Set(rows.map((r) => r.theme)));
  sel.replaceChildren(new Option('All themes', ''), ...themes.map((t) => new Option(t)));
  sel.value = jh.f.theme || '';
  sel.onchange = () => { jh.f.theme = sel.value; dash.draw('learningCards'); };
});

dash.draw('tailorBox', (el) => {
  const prefs = jh.okRows('prefs');
  if (!prefs) return;
  const row = prefs.find((x) => x.id === 'tailor');
  const cur = row && row.min_score !== null && row.min_score !== undefined && Number.isFinite(Number(row.min_score)) ? Number(row.min_score) : 70;
  let inp = el.querySelector('input');
  if (!inp) {
    el.replaceChildren();
    const lab = document.createElement('label');
    lab.className = 'jh-field';
    lab.appendChild(document.createTextNode('Minimum score for a tailored resume '));
    inp = document.createElement('input');
    inp.type = 'number';
    inp.min = '0';
    inp.max = '100';
    inp.step = '1';
    inp.className = 'jh-in jh-num';
    inp.setAttribute('aria-label', 'Minimum score for a tailored resume');
    lab.appendChild(inp);
    const help = document.createElement('p');
    help.className = 'jh-help';
    help.textContent = 'Every night, each new lead that scores at least this gets a tailored resume built and saved in tailored/best, up to the nightly limit in your config. Set it to 0 to turn this off. A change is picked up by the next nightly run.';
    el.appendChild(lab);
    el.appendChild(help);
    inp.addEventListener('change', () => {
      let v = Math.round(Number(inp.value));
      if (!Number.isFinite(v)) v = 70;
      v = Math.min(100, Math.max(0, v));
      inp.value = String(v);
      jh.save('prefs', 'tailor', { min_score: v });
    });
  }
  if (document.activeElement !== inp) inp.value = String(cur);
});

dash.draw('learningCards', (el) => {
  const rows = jh.okRows('learnings');
  if (!rows) { el.textContent = '—'; return; }
  Array.from(el.childNodes).forEach((c) => { if (c.nodeType === 3) c.remove(); });
  const show = rows.filter((r) => (!r.lane || r.lane === 'both' || r.lane === jh.lane()) && (!jh.f.theme || r.theme === jh.f.theme));
  const pgL = jh.paged(el, show, 10);
  const card = d3.select(el).selectAll('article.jh-learn').data(pgL.rows, (r) => r.id).join('article').attr('class', 'jh-panel jh-learn');
  card.each(function (r) {
    const a = d3.select(this);
    a.selectAll('*').remove();
    a.append('div').attr('class', 'jh-learn-theme').attr('data-source', 'learnings').attr('data-field', 'theme').attr('data-where', 'id=' + r.id).text(r.theme);
    a.append('p').attr('class', 'jh-learn-text').attr('data-source', 'learnings').attr('data-field', 'learning').attr('data-where', 'id=' + r.id).text(r.learning);
    const src = a.append('p').attr('class', 'jh-help');
    src.append('span').text('Evidence: ');
    src.append('span').attr('data-source', 'learnings').attr('data-field', 'evidence').attr('data-where', 'id=' + r.id).text(r.evidence);
    src.append('span').text(' Source: ');
    src.append('span').attr('data-source', 'learnings').attr('data-field', 'source').attr('data-where', 'id=' + r.id).text(r.source);
  });
  pgL.done();
});
