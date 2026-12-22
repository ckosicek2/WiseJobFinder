const jh = window.jh;
const splitBar = (s) => String(s || '').split(' | ').map((x) => x.trim()).filter((x) => x);
const splitComma = (s) => String(s || '').split(',').map((x) => x.trim()).filter((x) => x);
const isNotQualified = (r) => typeof r.score === 'number' && r.score < 40;
if (jh.f && jh.f.leadStatus === undefined) jh.f.leadStatus = 'todo';
const isDevExcl = (r) => r.exclusion === 'developer';
const leadStage = (rows) => rows.filter((r) => (jh.f.leadView === 'devx' ? isDevExcl(r) : (!isDevExcl(r) && (jh.f.leadView === 'notq') === isNotQualified(r))));
const leadView = (rows) => leadStage(rows).filter((r) => (!jh.f.leadStatus || r.lead_group === jh.f.leadStatus) && (!jh.f.leadOrigin || r.origin_group === jh.f.leadOrigin) && (!jh.f.leadFamily || (r.family || 'none') === jh.f.leadFamily) && (!jh.f.leadAge || r.age_group === jh.f.leadAge) && (!jh.f.leadLevel || r.level_group === jh.f.leadLevel) && (!jh.f.leadPay || r.pay_group === jh.f.leadPay) && (!jh.f.leadNew || r.is_new) && (!String(jh.f.leadSearch || '').trim() || String(r.company || '').toLowerCase().indexOf(String(jh.f.leadSearch).trim().toLowerCase()) >= 0));
const fLeadLevel = document.getElementById('f-leadlevel');
if (fLeadLevel) fLeadLevel.addEventListener('change', () => { jh.f.leadLevel = fLeadLevel.value; redrawLeads(); });
const fLeadPay = document.getElementById('f-leadpay');
if (fLeadPay) fLeadPay.addEventListener('change', () => { jh.f.leadPay = fLeadPay.value; redrawLeads(); });
const fLeadNew = document.getElementById('f-leadnew');
if (fLeadNew) fLeadNew.addEventListener('change', () => { jh.f.leadNew = fLeadNew.value === '1'; redrawLeads(); });
const fLeadSearch = document.getElementById('f-leadsearch');
if (fLeadSearch) fLeadSearch.addEventListener('input', () => { jh.f.leadSearch = fLeadSearch.value; redrawLeads(); });
const fLeadAge = document.getElementById('f-leadage');
if (fLeadAge) fLeadAge.addEventListener('change', () => { jh.f.leadAge = fLeadAge.value; redrawLeads(); });
const fLeadOrigin = document.getElementById('f-leadorigin');
if (fLeadOrigin) fLeadOrigin.addEventListener('change', () => { jh.f.leadOrigin = fLeadOrigin.value; redrawLeads(); });
const fLeadFamily = document.getElementById('f-leadfamily');
if (fLeadFamily) fLeadFamily.addEventListener('change', () => { jh.f.leadFamily = fLeadFamily.value; redrawLeads(); });
const fLead = document.getElementById('f-leadview');
if (fLead) fLead.addEventListener('change', () => { jh.f.leadView = fLead.value; redrawLeads(); });
const fLeadStatus = document.getElementById('f-leadstatus');
if (fLeadStatus) fLeadStatus.addEventListener('change', () => { jh.f.leadStatus = fLeadStatus.value; redrawLeads(); });
if (jh.f.leadSort === undefined) jh.f.leadSort = null;
const loadLeadSort = () => {
  if (jh.f.leadSortLoaded) return;
  const prefs = jh.okRows('prefs');
  if (!prefs) return;
  jh.f.leadSortLoaded = true;
  const p = prefs.find((x) => x.id === 'leadsort');
  if (p && p.field && leadSortNames[p.field]) jh.f.leadSort = { f: p.field, dir: p.dir === 'asc' ? 'asc' : 'desc' };
};
const salaryTop = (s) => {
  const nums = (String(s || '').match(/\d[\d,]*(?:\.\d+)?\s*[kK]?/g) || []).map((x) => {
    const k = /[kK]\s*$/.test(x);
    const v = Number(x.replace(/[^\d.]/g, ''));
    return k ? v * 1000 : v;
  }).filter((x) => x >= 1000);
  return nums.length ? Math.max.apply(null, nums) : null;
};
const riskCell = (td, r) => {
  td.replaceChildren();
  td.textContent = r.risk || 'Not checked';
  td.title = r.risk_why || '';
  td.className = r.risk === 'High' ? 'jh-bad' : (r.risk === 'Medium' ? 'jh-warn' : '');
  if (r.risk_referral) { const d = document.createElement('div'); d.className = 'jh-help'; d.textContent = 'referral advised'; td.appendChild(d); }
};
const leadSortVal = {
  level: (r) => (typeof r.level_rank === 'number' ? r.level_rank : null),
  custom: (r) => (typeof r.custom_gain === 'number' ? r.custom_gain : null),
  risk: (r) => (typeof r.risk_rank === 'number' && r.risk_rank < 4 ? r.risk_rank : null),
  found_label: (r) => String(r.found || ''),
  score: (r) => (typeof r.score === 'number' ? r.score : null),
  salary: (r) => salaryTop(r.salary),
  age_days: (r) => (typeof r.age_days === 'number' ? r.age_days : null),
  link: (r) => String(r.source || '').toLowerCase()
};
const leadSorted = (rows) => {
  loadLeadSort();
  const s = jh.f.leadSort;
  if (!s) return rows;
  const get = leadSortVal[s.f] || ((r) => String(r[s.f] === null || r[s.f] === undefined ? '' : r[s.f]).toLowerCase());
  const dir = s.dir === 'asc' ? 1 : -1;
  const empty = (v) => v === null || v === undefined || v === '';
  return rows.map((r, i) => ({ r: r, i: i, v: get(r) })).sort((a, b) => {
    const ae = empty(a.v), be = empty(b.v);
    if (ae !== be) return ae ? 1 : -1;
    if (!ae) {
      const c = typeof a.v === 'number' ? a.v - b.v : String(a.v).localeCompare(String(b.v));
      if (c) return c * dir;
    }
    return a.i - b.i;
  }).map((x) => x.r);
};
const leadSortNames = { found_label: 'Added, age and source', age_days: 'Age', company: 'Company', title: 'Job', level: 'Level', origin: 'From', salary: 'Salary', location: 'Location', link: 'Link', status: 'Status', score: 'Score', custom: 'Custom resume', risk: 'Screen risk', note: 'Notes' };
const leadFirstDir = (f) => ((f === 'score' || f === 'found_label' || f === 'salary' || f === 'custom') ? 'desc' : 'asc');
const leadSortWords = (f, dir) => {
  if (f === 'level') return dir === 'asc' ? 'executive track first' : 'other levels first';
  if (f === 'custom') return dir === 'desc' ? 'biggest gain from a custom resume first' : 'smallest gain first';
  if (f === 'age_days') return dir === 'asc' ? 'newest first' : 'oldest first';
  if (f === 'risk') return dir === 'asc' ? 'highest risk first' : 'lowest risk first';
  if (f === 'score' || f === 'salary') return dir === 'desc' ? 'highest first' : 'lowest first';
  if (f === 'found_label') return dir === 'desc' ? 'newest first' : 'oldest first';
  return dir === 'asc' ? 'A to Z' : 'Z to A';
};
const redrawLeadSort = () => { jh.pageReset('tbl-leads'); dash.draw('leadSortNote'); dash.draw('leadsBody'); };
const leadTable = document.getElementById('tbl-leads');
if (leadTable) leadTable.addEventListener('click', (e) => {
  const th = e.target && e.target.closest ? e.target.closest('th') : null;
  const f = th && th.dataset ? th.dataset.field : '';
  if (!f || !leadSortNames[f]) return;
  const s = jh.f.leadSort;
  const first = leadFirstDir(f);
  if (!s || s.f !== f) jh.f.leadSort = { f: f, dir: first };
  else if (s.dir === first) jh.f.leadSort = { f: f, dir: first === 'asc' ? 'desc' : 'asc' };
  else jh.f.leadSort = null;
  jh.f.leadSortLoaded = true;
  jh.save('prefs', 'leadsort', { field: jh.f.leadSort ? jh.f.leadSort.f : '', dir: jh.f.leadSort ? jh.f.leadSort.dir : '' });
  redrawLeadSort();
});
dash.draw('leadSortNote', (el) => {
  loadLeadSort();
  const s = jh.f.leadSort;
  el.textContent = s ? 'Sorted by ' + leadSortNames[s.f] + ', ' + leadSortWords(s.f, s.dir) + '. Click the same column title again to reverse; a third click goes back to the default order.' : 'Click any column title to sort by it. Click Score to put the highest scores first.';
});
const addedLabel = (r) => {
  const d = String(r.found || '');
  if (!/^\d{4}-\d{2}-\d{2}$/.test(d)) return (r.is_new ? 'NEW ' : '') + d;
  const t = new Date();
  const today = Date.UTC(t.getFullYear(), t.getMonth(), t.getDate());
  const p = d.split('-').map(Number);
  const days = Math.round((today - Date.UTC(p[0], p[1] - 1, p[2])) / 86400000);
  const age = days <= 0 ? 'today' : (days === 1 ? 'yesterday' : days + ' days ago');
  return (r.is_new ? 'NEW ' : '') + d + ' (' + age + ')';
};

dash.draw('lanePanel', (el) => {
  const rows = jh.okRows('laneview');
  if (!rows) { el.replaceChildren(); return; }
  if (!rows.length) { el.replaceChildren(); el.textContent = 'No perspective is written for this lane yet.'; return; }
  const r = rows[0];
  const root = d3.select(el);
  root.selectAll('*').remove();
  root.append('h3').attr('class', 'jh-h3').text(r.name);
  root.append('p').attr('class', 'jh-help').attr('data-source', 'laneview').attr('data-field', 'perspective').attr('data-row', '0').text(r.perspective);
  const blocks = [['What decides the score in this lane', r.decides, 'ul'], ['How your resume is written for this lane', r.resume_rules, 'ul'], ['Recommended next steps', r.recommendations, 'ol']];
  blocks.forEach((blk) => {
    const box = root.append('div');
    box.append('b').attr('class', 'jh-sub').text(blk[0]);
    box.append(blk[2]).attr('class', 'jh-list').selectAll('li').data(splitBar(blk[1])).join('li').text((x) => x);
  });
  root.append('p').attr('class', 'jh-help').attr('data-source', 'laneview').attr('data-field', 'avoid').attr('data-row', '0').text(r.avoid);
});

dash.draw('pitchPanel', (el) => {
  const rows = jh.okRows('pitch');
  const root = d3.select(el);
  root.selectAll('*').remove();
  if (!rows) return;
  const r = rows.find((x) => x.lane === jh.lane() && x.speech);
  if (!r) { root.append('p').attr('class', 'jh-help').text('No elevator speech for this lane yet. In Claude Code, run /elevator-pitch to write one from your own facts.'); return; }
  const cell = (sel, f) => sel.attr('data-source', 'pitch').attr('data-field', f).attr('data-where', 'id=' + r.id).text(r[f]);
  if (r.audience) cell(root.append('p').attr('class', 'jh-help'), 'audience');
  const sp = root.append('p').attr('class', 'jh-learn-text');
  sp.append('span').text('\u201c');
  cell(sp.append('span'), 'speech');
  sp.append('span').text('\u201d');
  if (!r.terms && !r.avoid) return;
  const tip = root.append('p').attr('class', 'jh-help');
  if (r.terms) { tip.append('b').text('Terms recruiters search on: '); cell(tip.append('span'), 'terms'); }
  if (r.avoid) { tip.append('b').text((r.terms ? ' ' : '') + 'Avoid as a target: '); cell(tip.append('span'), 'avoid'); }
});

dash.draw('storyTheme', (sel) => {
  const rows = jh.okRows('storyview') || [];
  const themes = Array.from(new Set(rows.map((r) => r.theme)));
  sel.replaceChildren(new Option('All themes', ''), ...themes.map((t) => new Option(t)));
  sel.value = themes.indexOf(jh.f.storyTheme) >= 0 ? jh.f.storyTheme : '';
  sel.onchange = () => { jh.f.storyTheme = sel.value; dash.draw('storyCards'); };
});

dash.draw('storyReq', (sel) => {
  const rows = jh.okRows('storyview') || [];
  const ids = [];
  rows.forEach((r) => splitComma(r.serves).forEach((x) => { if (ids.indexOf(x) < 0) ids.push(x); }));
  ids.sort();
  sel.replaceChildren(new Option('All requirements', ''), ...ids.map((t) => new Option(t)));
  sel.value = ids.indexOf(jh.f.storyReq) >= 0 ? jh.f.storyReq : '';
  sel.onchange = () => { jh.f.storyReq = sel.value; dash.draw('storyCards'); };
});

dash.draw('storyEmpty', (el) => {
  const rows = jh.okRows('storyview');
  el.textContent = rows && !rows.length ? 'No stories for this lane yet. They are written from your resume facts after a posting that fits this lane is reviewed.' : '';
});

dash.draw('storyCards', (el) => {
  const rows = jh.okRows('storyview');
  if (!rows) { el.replaceChildren(); return; }
  const show = rows.filter((r) => (!jh.f.storyTheme || r.theme === jh.f.storyTheme) && (!jh.f.storyReq || splitComma(r.serves).indexOf(jh.f.storyReq) >= 0) && (!jh.f.storyStatus || r.status === jh.f.storyStatus));
  const fields = [['s', 'Situation'], ['t', 'Task'], ['a', 'Action: what you did, not the team'], ['r', 'Result, with its baseline']];
  const pgS = jh.paged(el, show, 5);
  const card = d3.select(el).selectAll('article.jh-story').data(pgS.rows, (r) => r.id).join((e) => {
    const a = e.append('article').attr('class', 'jh-panel jh-story');
    a.append('div').attr('class', 'jh-learn-theme jh-st-theme');
    a.append('h4').attr('class', 'jh-h3 jh-st-title');
    a.append('p').attr('class', 'jh-st-head');
    a.append('p').attr('class', 'jh-help jh-st-nums');
    a.append('div').attr('class', 'jh-st-lists');
    const star = a.append('div').attr('class', 'jh-st-star');
    fields.forEach((f) => {
      star.append('label').attr('class', 'jh-field').text(f[1]).append('textarea').attr('class', 'jh-ta jh-st-' + f[0]);
    });
    a.append('label').attr('class', 'jh-field').text('Status').append('select').attr('class', 'dash-select jh-st-status');
    return a;
  });
  card.each(function (r) {
    const a = d3.select(this);
    a.select('.jh-st-theme').text(r.theme + ' - answers ' + r.serves);
    a.select('.jh-st-title').attr('data-source', 'storyview').attr('data-field', 'title').attr('data-where', 'id=' + r.id).text(r.title);
    a.select('.jh-st-head').attr('data-source', 'storyview').attr('data-field', 'headline').attr('data-where', 'id=' + r.id).text(r.headline);
    a.select('.jh-st-nums').text('Numbers from your resume: ' + r.numbers);
    const lists = a.select('.jh-st-lists');
    lists.selectAll('*').remove();
    [['Questions to expect', r.questions], ['Be ready for these probes', r.probes], ['Prompts for your notes', r.prompts]].forEach((blk) => {
      const box = lists.append('div');
      box.append('b').attr('class', 'jh-sub').text(blk[0]);
      box.append('ul').selectAll('li').data(splitBar(blk[1])).join('li').text((x) => x);
    });
    const saved = { s: r.star_s, t: r.star_t, a: r.star_a, r: r.star_r };
    const tas = [];
    fields.forEach((f) => {
      const node = a.select('.jh-st-' + f[0]).node();
      tas.push(node);
      if (document.activeElement !== node && !node.__dirty && node.value !== saved[f[0]]) node.value = saved[f[0]];
    });
    const sel = a.select('.jh-st-status');
    sel.selectAll('option').data([['todo', 'Not started'], ['drafting', 'Drafting'], ['ready', 'Ready to tell']]).join('option').attr('value', (o) => o[0]).text((o) => o[1]);
    sel.property('value', r.status);
    const persist = () => {
      const snap = tas.map((x) => x.value).join('|');
      return jh.save('storyprog', r.id, { s: tas[0].value, t: tas[1].value, a: tas[2].value, r: tas[3].value, status: sel.property('value') }).then((ok) => { if (ok && tas.map((x) => x.value).join('|') === snap) tas.forEach((x) => { x.__dirty = false; }); });
    };
    jh.autosave(tas, persist);
    sel.on('change', persist);
  });
  pgS.done();
});

// Hide pay (demo mode). Starts OFF at every page load (pay shown); the button under the title turns it on. It masks pay on the screen only
// (the Salary columns, the Average pay range tile, the Offers money columns and any dollar amount in lead notes and in the scan explainer).
// To remove it for good, delete this block.
(function () {
  const root = document.querySelector('.jh');
  const title = document.getElementById('jh-title');
  if (!root || !title) return;
  jh.hidePay = false;
  const PAY_FIELDS = ['salary', 'base_label', 'bonus_label', 'sign_on_label', 'first_year_label', 'range_label', 'equity_note'];
  const SCOPES = ['#leads', '#panel-newleads', '#panel-offers', '#panel-lane', '#jh-take'];
  const dash2 = String.fromCharCode(8211) + String.fromCharCode(8212);
  const MONEY = new RegExp('\\$\\s?\\d[\\d,]*(?:\\.\\d+)?(?:\\s?[kKmM]{1,2}\\b)?(?:\\s?(?:-|to|and|[' + dash2 + '])\\s?\\$?\\s?\\d[\\d,]*(?:\\.\\d+)?(?:\\s?[kKmM]{1,2}\\b)?)?', 'g');
  const MASK = '[pay hidden]';
  const saved = new Map();
  let queued = false;
  const maskCell = (td) => {
    if (td.textContent === MASK) return;
    td.dataset.payOrig = td.textContent;
    td.textContent = MASK;
  };
  const apply = () => {
    queued = false;
    if (!jh.hidePay) return;
    root.querySelectorAll('table').forEach((t) => {
      const idx = [];
      Array.from(t.querySelectorAll('thead th')).forEach((h, i) => { if (PAY_FIELDS.indexOf(h.dataset.field) >= 0) idx.push(i); });
      if (!idx.length) return;
      t.querySelectorAll('tbody tr').forEach((tr) => { idx.forEach((i) => { if (tr.children[i]) maskCell(tr.children[i]); }); });
    });
    root.querySelectorAll('[data-field="pay_label"], [data-field="pay_avg_label"]').forEach(maskCell);
    saved.forEach((v, n) => { if (!n.isConnected) saved.delete(n); });
    SCOPES.forEach((sel) => {
      root.querySelectorAll(sel).forEach((scope) => {
        const w = document.createTreeWalker(scope, NodeFilter.SHOW_TEXT, null);
        const hits = [];
        while (w.nextNode()) {
          const n = w.currentNode;
          const p = n.parentNode;
          if (p && /^(SCRIPT|STYLE|TEXTAREA)$/.test(p.nodeName)) continue;
          MONEY.lastIndex = 0;
          if (MONEY.test(n.nodeValue)) hits.push(n);
        }
        hits.forEach((n) => { saved.set(n, n.nodeValue); MONEY.lastIndex = 0; n.nodeValue = n.nodeValue.replace(MONEY, MASK); });
      });
    });
  };
  const reveal = () => {
    saved.forEach((v, n) => { if (n.isConnected) n.nodeValue = v; });
    saved.clear();
    root.querySelectorAll('[data-pay-orig]').forEach((td) => { td.textContent = td.dataset.payOrig; delete td.dataset.payOrig; });
  };
  const schedule = () => { if (jh.hidePay && !queued) { queued = true; requestAnimationFrame(apply); } };
  dash.draw('payToggleLabel', (el) => { el.textContent = jh.hidePay ? 'Pay is hidden. Click to show it' : 'Hide pay'; });
  dash.draw('payFloor', (el) => { el.textContent = jh.hidePay ? 'your minimum' : '$170,000'; });
  const btn = document.getElementById('jh-hidepay');
  if (btn) btn.addEventListener('click', () => { jh.hidePay = !jh.hidePay; if (jh.hidePay) apply(); else reveal(); dash.draw('payToggleLabel'); dash.draw('payFloor'); });
  new MutationObserver(schedule).observe(root, { childList: true, subtree: true, characterData: true });
  apply();
})();

// Clickable tiles: an element with data-go='<tab id>' opens that tab; on the leads tab, data-filters='view=notq;status=todo;origin=nightly;new=1;sort=salary'
// sets those filters first (every filter not named is reset to All). Used by the Overview tiles.
jh.go = function (el) {
  const tab = el.dataset.go;
  const spec = {};
  String(el.dataset.filters || '').split(';').forEach((p) => { const i = p.indexOf('='); if (i > 0) spec[p.slice(0, i).trim()] = p.slice(i + 1).trim(); });
  if (tab === 'leads') {
    jh.f.leadView = spec.view || '';
    jh.f.leadStatus = spec.status || '';
    jh.f.leadOrigin = spec.origin || '';
    jh.f.leadFamily = spec.family || '';
    jh.f.leadAge = spec.age || '';
    jh.f.leadLevel = spec.level || '';
    jh.f.leadPay = spec.pay || '';
    jh.f.leadNew = spec.new === '1';
    jh.f.leadSearch = '';
    if (spec.sort) { jh.f.leadSort = { f: spec.sort, dir: spec.dir === 'asc' ? 'asc' : 'desc' }; jh.f.leadSortLoaded = true; }
  }
  const b = document.querySelector('.jh-tab[data-tab="' + tab + '"]');
  if (b) b.click();
  if (tab === 'leads') { redrawLeads(); dash.draw('leadSortNote'); }
  window.scrollTo(0, 0);
};
document.addEventListener('click', (e) => {
  const g = e.target && e.target.closest ? e.target.closest('[data-go]') : null;
  if (g && !e.target.closest('a, button, select, input')) jh.go(g);
});
document.addEventListener('keydown', (e) => {
  if ((e.key === 'Enter' || e.key === ' ') && e.target && e.target.matches && e.target.matches('[data-go]')) { e.preventDefault(); jh.go(e.target); }
});

dash.draw('interviewBody', (el) => {
  const rows = jh.okRows('interviewview');
  if (!rows) { el.replaceChildren(); return; }
  fillBody(el, rows, [{ f: 'when_label' }, { f: 'company' }, { f: 'title' }, { f: 'round' }, { f: 'format' }, { f: 'with_role' }, { f: 'status_label', cls: (v) => (String(v).indexOf('date passed') >= 0 ? 'jh-warn' : null) }, { f: 'prep_label', cls: (v) => (String(v).indexOf('ready') >= 0 ? 'jh-ok' : (String(v).indexOf('No prep yet') === 0 ? 'jh-warn' : null)) }, { f: 'debrief_label' }], 'id');
});

dash.draw('interviewEmpty', (el) => {
  const rows = jh.okRows('interviewview');
  el.textContent = rows && !rows.length ? 'No interview is recorded for this lane yet. When one is booked, tell Claude the company, date, time and round, for example: Acme recruiter screen on Dec 22 at 2 pm by video.' : '';
});

dash.draw('offerBody', (el) => {
  const rows = jh.okRows('offerview');
  if (!rows) { el.replaceChildren(); return; }
  fillBody(el, rows, [{ f: 'company' }, { f: 'title' }, { f: 'status' }, { f: 'base_label' }, { f: 'bonus_label' }, { f: 'sign_on_label' }, { f: 'first_year_label' }, { f: 'range_label' }, { f: 'deadline_label', cls: (v) => (/\((today|[1-3] days? left)\)/.test(String(v)) ? 'jh-warn' : null) }, { f: 'equity_note', cls: () => 'jh-long' }], 'id');
});

dash.draw('offerEmpty', (el) => {
  const rows = jh.okRows('offerview');
  el.textContent = rows && !rows.length ? 'No offer is recorded for this lane yet.' : '';
});

dash.draw('followupBody', (el) => {
  const rows = jh.okRows('followups');
  if (!rows) { el.replaceChildren(); return; }
  const urg = (v) => (v === 'Do now' ? 'jh-warn' : (v === 'Ghosted' ? 'jh-bad' : (v === 'Done' ? 'jh-ok' : null)));
  fillBody(el, rows, [{ f: 'company' }, { f: 'title' }, { f: 'applied_on' }, { f: 'days_label' }, { f: 'stage' }, { f: 'referral_label' }, { f: 'urgency', cls: urg }, { f: 'action', cls: () => 'jh-long' }], 'id');
});

dash.draw('followupEmpty', (el) => {
  const rows = jh.okRows('followups');
  el.textContent = rows && !rows.length ? 'No application in this lane is waiting on a follow-up. Applications appear here once their status is Applied and the applied day is recorded.' : '';
});

dash.draw('funnelBody', (el) => {
  const rows = jh.okRows('funnelstats');
  if (!rows) { el.replaceChildren(); return; }
  fillBody(el, rows, [{ f: 'group' }, { f: 'n' }, { f: 'replied_label' }, { f: 'advanced_label' }, { f: 'rejected_label' }, { f: 'waiting' }, { f: 'median_days' }, { f: 'reading', cls: (v) => (v === 'Too few to read' ? 'jh-warn' : null) }], 'id');
});

dash.draw('leadsEmpty', (el) => {
  const rows = jh.okRows('laneleads');
  if (!rows) { el.textContent = ''; return; }
  const shown = leadView(rows).length;
  const none = { todo: 'Nothing left to review or apply for in this view.', applied: 'You have not applied for any lead in this view yet.', passed: 'No lead in this view is marked passed or closed.' };
  const q = String(jh.f.leadSearch || '').trim().toLowerCase();
  const anyMatch = q ? rows.filter((r) => String(r.company || '').toLowerCase().indexOf(q) >= 0).length : 0;
  el.textContent = shown ? '' : (q ? (anyMatch ? anyMatch + (anyMatch === 1 ? ' lead matches' : ' leads match') + ' that company name under other filters. Set Application status to All statuses, or switch the View, to see ' + (anyMatch === 1 ? 'it.' : 'them.') : 'No lead matches that company name.') : jh.f.leadView === 'devx' ? 'No lead is set aside for needing hands-on coding.' : jh.f.leadView === 'notq' ? 'No lead has scored below 40 in this status view.' : (jh.f.leadStatus ? none[jh.f.leadStatus] : 'No active leads for this lane yet. New roles are added every night'));
});

dash.draw('leadViewSelect', (sel) => {
  const rows = jh.okRows('laneleads');
  if (!rows) return;
  const dx = rows.filter(isDevExcl).length;
  const nq = rows.filter((r) => !isDevExcl(r) && isNotQualified(r)).length;
  sel.replaceChildren(new Option('Active leads (' + (rows.length - nq - dx) + ')', ''), new Option('Not qualified, score below 40 (' + nq + ')', 'notq'), new Option('Developer exclusion, needs hands-on coding (' + dx + ')', 'devx'));
  sel.value = (jh.f.leadView === 'notq' || jh.f.leadView === 'devx') ? jh.f.leadView : '';
});

dash.draw('leadStatusSelect', (sel) => {
  const rows = jh.okRows('laneleads');
  if (!rows) return;
  const staged = leadStage(rows);
  const names = [['todo', 'To review or apply'], ['applied', 'Applied or further along'], ['passed', 'Passed or closed']];
  sel.replaceChildren(...names.map((n) => new Option(n[1] + ' (' + staged.filter((r) => r.lead_group === n[0]).length + ')', n[0])), new Option('All statuses (' + staged.length + ')', ''));
  sel.value = jh.f.leadStatus || '';
});

dash.draw('leadOriginSelect', (sel) => {
  const rows = jh.okRows('laneleads');
  if (!rows) return;
  const staged = leadStage(rows);
  const on = [['nightly', 'Nightly scan'], ['you', 'You sent or pasted it'], ['search', 'Earlier search']];
  sel.replaceChildren(new Option('All sources (' + staged.length + ')', ''), ...on.map((n) => new Option(n[1] + ' (' + staged.filter((r) => r.origin_group === n[0]).length + ')', n[0])));
  sel.value = jh.f.leadOrigin || '';
});

// Job type (family) from tools/classify-family.ps1 and the lane classifier; it picks the master resume a rewrite starts from.
dash.draw('leadFamilySelect', (sel) => {
  const rows = jh.okRows('laneleads');
  if (!rows) return;
  const staged = leadStage(rows);
  const names = { pmo: 'PMO and process excellence', program: 'Program and project', change: 'Change and transformation', ai: 'AI enablement', agile: 'Agile', product: 'Product', operations: 'Business operations', data: 'Data and analytics', 'engineering-management': 'Engineering management', 'customer-success': 'Customer success', platform: 'Hands-on platform', none: 'Not labeled yet' };
  const keys = Array.from(new Set(staged.map((r) => r.family || 'none')));
  sel.replaceChildren(new Option('All job types (' + staged.length + ')', ''), ...keys.map((k) => new Option((names[k] || k) + ' (' + staged.filter((r) => (r.family || 'none') === k).length + ')', k)));
  sel.value = jh.f.leadFamily || '';
});

dash.draw('leadAgeSelect', (sel) => {
  const rows = jh.okRows('laneleads');
  if (!rows) return;
  const staged = leadStage(rows);
  const on = [['fresh', 'Fresh, 21 days or less'], ['aging', 'Aging, 22 to 45 days'], ['stale', 'Stale, over 45 days']];
  sel.replaceChildren(new Option('All ages (' + staged.length + ')', ''), ...on.map((n) => new Option(n[1] + ' (' + staged.filter((r) => r.age_group === n[0]).length + ')', n[0])));
  sel.value = jh.f.leadAge || '';
});

dash.draw('leadLevelSelect', (sel) => {
  const rows = jh.okRows('laneleads');
  if (!rows) return;
  const staged = leadStage(rows);
  sel.replaceChildren(new Option('All levels (' + staged.length + ')', ''), new Option('Executive track: AVP, VP, Director, Head of (' + staged.filter((r) => r.level_group === 'exec').length + ')', 'exec'), new Option('Other levels: principal, lead, manager (' + staged.filter((r) => r.level_group === 'other').length + ')', 'other'));
  sel.value = jh.f.leadLevel || '';
});

dash.draw('leadPaySelect', (sel) => {
  const rows = jh.okRows('laneleads');
  if (!rows) return;
  const staged = leadStage(rows);
  const n = (g) => staged.filter((r) => r.pay_group === g).length;
  sel.replaceChildren(new Option('All pay (' + staged.length + ')', ''), new Option('Above average pay (' + n('above') + ')', 'above'), new Option('Below average pay (' + n('below') + ')', 'below'), new Option('No pay shown (' + n('none') + ')', 'none'));
  sel.value = jh.f.leadPay || '';
});

dash.draw('leadNewSelect', (sel) => {
  const rows = jh.okRows('laneleads');
  if (!rows) return;
  const staged = leadStage(rows);
  sel.replaceChildren(new Option('All leads (' + staged.length + ')', ''), new Option('Added by the last scan only (' + staged.filter((r) => r.is_new).length + ')', '1'));
  sel.value = jh.f.leadNew ? '1' : '';
});

dash.draw('leadSearchBox', (el) => { const v = jh.f.leadSearch || ''; if (el.value !== v) el.value = v; });

const redrawLeads = () => { jh.pageReset('tbl-leads'); ['leadSearchBox', 'leadViewSelect', 'leadStatusSelect', 'leadOriginSelect', 'leadFamilySelect', 'leadNewSelect', 'leadAgeSelect', 'leadLevelSelect', 'leadsBody', 'leadsEmpty'].forEach((n) => dash.draw(n)); };

const openLeads = document.getElementById('open-leads');
if (openLeads) openLeads.addEventListener('click', () => { const b = document.querySelector('.jh-tab[data-tab="leads"]'); if (b) b.click(); });

const leadLink = (td, r) => {
  td.replaceChildren();
  if (!String(r.link || '').startsWith('https://')) { td.textContent = 'no link'; return; }
  const a = document.createElement('a');
  a.href = r.link; a.target = '_blank'; a.rel = 'noopener noreferrer';
  a.textContent = 'Open on ' + (r.source || 'the web');
  td.appendChild(a);
};

dash.draw('newLeadsNote', (el) => {
  const m = jh.okRows('newleadsmeta');
  if (!m || !m.length) { el.textContent = ''; return; }
  const r = m[0];
  const frag = document.createDocumentFragment();
  const t = (s) => frag.appendChild(document.createTextNode(s));
  const n = (field, text) => { const b = document.createElement('b'); b.dataset.source = 'newleadsmeta'; b.dataset.field = field; b.dataset.row = '0'; b.textContent = text; frag.appendChild(b); };
  if (!r.latest) { t('No nightly scan has added a lead yet.'); el.replaceChildren(frag); return; }
  t('Found by the nightly scan on '); n('latest', String(r.latest)); t(': '); n('mine_n', String(r.mine_n)); t(' in this lane');
  if (r.other_n) { t(', and '); n('other_n', String(r.other_n)); t(' more under ' + r.other_label + ' (switch the lane above to see them)'); }
  t('. The Job leads tab lists every lead, newest first.');
  el.replaceChildren(frag);
});

dash.draw('newLeadsBody', (el) => {
  const rows = jh.okRows('newleads');
  if (!rows) { el.replaceChildren(); return; }
  const pg = jh.paged(el, rows, 25);
  const tr = d3.select(el).selectAll('tr').data(pg.rows, (r) => r.id).join('tr').attr('data-key', (r) => r.id);
  const cols = [{ f: 'score' }, { f: 'risk', widget: riskCell }, { f: 'company' }, { f: 'title' }, { f: 'salary' }, { f: 'location' }, { f: 'link', widget: leadLink }, { f: 'note', cls: () => 'jh-long' }];
  tr.selectAll('td').data((r) => cols.map((c) => ({ c: c, r: r }))).join('td')
    .attr('class', (d) => (d.c.cls ? d.c.cls(d.r[d.c.f], d.r) : null))
    .each(function (d) {
      if (d.c.widget) { d.c.widget(this, d.r); return; }
      const v = d.r[d.c.f];
      this.textContent = (v === null || v === undefined) ? '' : (typeof v === 'number' ? jh.num(v) : String(v));
    });
  pg.done();
});

dash.draw('leadsBody', (el) => {
  const rows = jh.okRows('laneleads');
  if (!rows) { el.replaceChildren(); return; }
  const pg = jh.paged(el, leadSorted(leadView(rows)), 25);
  const tr = d3.select(el).selectAll('tr').data(pg.rows, (r) => r.id).join('tr').attr('data-key', (r) => r.id).order();
  const cols = [
    { f: 'found_label', cls: (v, r) => (r.is_new ? 'jh-ok' : null), widget: (td, r) => {
      td.replaceChildren();
      td.appendChild(document.createTextNode(addedLabel(r)));
      const age = document.createElement('div');
      age.className = 'jh-help ' + (r.age_group === 'stale' ? 'jh-bad' : (r.age_group === 'aging' ? 'jh-warn' : ''));
      age.textContent = 'Age: ' + (r.age_label || 'unknown');
      td.appendChild(age);
      if (r.closed_on) {
        const d = document.createElement('div');
        d.className = 'jh-help jh-bad';
        d.textContent = (r.lead_group === 'applied' ? 'posting closed ' : 'closed ') + r.closed_on;
        td.appendChild(d);
      }
      const src = document.createElement('div');
      src.className = 'jh-help';
      if (r.repost) { const rp = document.createElement('div'); rp.className = 'jh-help jh-warn'; rp.textContent = 'Reposted: ' + (r.repost_note || 'this role was listed again under a new link'); td.appendChild(rp); }
      src.textContent = 'From: ' + (r.origin_label || 'Earlier search') + (r.found_via ? ', ' + r.found_via : '');
      td.appendChild(src);
    } },
    { f: 'company' }, { f: 'title' },
    { f: 'level', cls: (v, r) => (r.level_group === 'exec' ? 'jh-ok' : null), widget: (td, r) => {
      td.replaceChildren();
      const b = document.createElement(r.level_group === 'exec' ? 'b' : 'span');
      b.textContent = r.level_group === 'exec' ? 'Executive track' : 'Other level';
      td.appendChild(b);
      const s = document.createElement('div');
      s.className = 'jh-help';
      s.textContent = r.level_label;
      td.appendChild(s);
    } },
    { f: 'salary', cls: (v, r) => (r.pay_group === 'above' ? 'jh-ok' : null), widget: (td, r) => {
      td.replaceChildren();
      td.appendChild(document.createTextNode(r.salary || 'not shown'));
      if (r.pay_group !== 'above' && r.pay_group !== 'below') return;
      const s = document.createElement(r.pay_group === 'above' ? 'b' : 'div');
      s.className = 'jh-help';
      s.style.display = 'block';
      s.textContent = r.pay_cmp;
      td.appendChild(s);
    } }, { f: 'location' },
    { f: 'link', widget: (td, r) => {
      td.replaceChildren();
      if (!String(r.link || '').startsWith('https://')) { td.textContent = 'no link'; return; }
      const a = document.createElement('a');
      a.href = r.link; a.target = '_blank'; a.rel = 'noopener noreferrer';
      a.textContent = 'Open on ' + (r.source || 'the web');
      td.appendChild(a);
    } },
    { f: 'status', cls: (v) => (v === 'Not checked' ? 'jh-warn' : null), widget: (td, r) => {
      const opts = ['New', 'Reviewed', 'Planned', 'Applied', 'Interviewing', 'Offer', 'Rejected', 'Passed', 'Withdrawn'];
      if (opts.indexOf(r.status) < 0) opts.push(r.status);
      const sel = d3.select(td).selectAll('select').data([r]).join('select').attr('class', 'dash-select jh-mini').attr('aria-label', 'Status of ' + r.company + ', ' + r.title);
      sel.selectAll('option').data(opts).join('option').attr('value', (s) => s).text((s) => s);
      sel.property('value', r.status);
      sel.on('change', function (event, d) { jh.save('leadstatus', d.id, { status: this.value, company: d.company, title: d.title }); });
      d3.select(td).selectAll('div.jh-help').data(r.status_manual ? [r] : []).join('div').attr('class', 'jh-help').text('set by you');
    } },
    { f: 'score' },
    { f: 'custom', cls: (v, r) => (typeof r.custom_gain === 'number' && r.custom_gain >= 5 ? 'jh-ok' : null), widget: (td, r) => {
      td.textContent = r.custom_label || '';
      td.title = r.custom_why || '';
      // One link per file: the tailored resume, then the generic resume (the master of the lead's job type, from config/job-families.json).
      const addLink = (r, linkText, pathText) => {
      if (!r.custom_file) return;
      const box = document.createElement('div');
      box.className = 'jh-help';
      const a = document.createElement('a');
      const note = document.createElement('span');
      if (r.custom_url) {
        // The page runs in a sandboxed frame that blocks <a download>; files are offered through the downloads capability instead.
        a.href = '#';
        a.textContent = linkText;
        a.title = r.custom_file;
        a.addEventListener('click', async (e) => {
          e.preventDefault();
          if (a.dataset.busy) return;
          a.dataset.busy = '1';
          note.textContent = ' preparing...';
          try {
            const dl = (typeof claude !== 'undefined' && claude.use) ? await claude.use('downloads') : null;
            if (!dl) { note.textContent = ' downloads are not available in this view; open the dashboard on claude.ai in a browser'; return; }
            const res = await fetch(r.custom_url);
            if (!res.ok) throw { code: 'fetch', message: 'file not found (' + res.status + ')' };
            const blob = await res.blob();
            note.textContent = ' confirm the save in the prompt';
            await dl.save({ filename: r.custom_file, data: blob });
            note.textContent = ' saved';
          } catch (err) {
            const code = err && err.code;
            note.textContent = code === 'declined' ? ' save cancelled'
              : code === 'rate_limited' ? ' another save prompt is open; try again in a moment'
              : code === 'fetch' ? ' ' + err.message + '; ask Claude to re-upload this resume'
              : ' download failed (' + (code || (err && err.message) || 'unknown') + ')';
          } finally {
            delete a.dataset.busy;
            setTimeout(() => { if (note.textContent !== ' saved') return; note.textContent = ''; }, 4000);
          }
        });
        box.appendChild(a);
        box.appendChild(note);
        td.appendChild(box);
        return;
      }
      a.href = 'file:///' + encodeURI(String(r.custom_path || '').replace(/\\/g, '/'));
      a.textContent = 'Copy path: ' + pathText;
      a.title = r.custom_file + '. Not uploaded to the dashboard. Click to copy its full path, then paste it in File Explorer or the Open box in Word.';
      a.addEventListener('click', (e) => {
        e.preventDefault();
        const txt = String(r.custom_path || '');
        const fallback = () => { const t = document.createElement('textarea'); t.value = txt; document.body.appendChild(t); t.select(); try { document.execCommand('copy'); } catch (err) { /* ignore */ } t.remove(); };
        if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(txt).catch(fallback); else fallback();
        note.textContent = ' path copied';
        setTimeout(() => { note.textContent = ''; }, 2500);
      });
      box.appendChild(a);
      box.appendChild(note);
      td.appendChild(box);
      };
      // Offer only the file to use: the tailored resume when it is the recommendation ("Use custom", a gain of 5 points or more),
      // the generic master when the tailored one is not needed (scored, gain under 5). Untested or missing files fall back to what exists.
      const useCustom = !!r.custom_file && typeof r.custom_gain === 'number' && r.custom_gain >= 5;
      const hasGeneric = !!r.generic_file && r.generic_file !== r.custom_file;
      const skipCustom = typeof r.custom_gain === 'number' && r.custom_gain < 5 && hasGeneric;
      if (!skipCustom) addLink(r, 'Download tailored resume', 'tailored resume');
      if (!useCustom && hasGeneric) addLink({ custom_file: r.generic_file, custom_url: r.generic_url, custom_path: r.generic_path }, 'Download generic: ' + r.generic_name, 'generic ' + r.generic_name);
    } },
    { f: 'risk', widget: riskCell },
    { f: 'note', cls: () => 'jh-long' }
  ];
  tr.selectAll('td').data((r) => cols.map((c) => ({ c: c, r: r }))).join('td')
    .attr('class', (d) => (d.c.cls ? d.c.cls(d.r[d.c.f], d.r) : null))
    .each(function (d) {
      if (d.c.widget) { d.c.widget(this, d.r); return; }
      const v = d.r[d.c.f];
      this.textContent = (v === null || v === undefined) ? '' : (typeof v === 'number' ? jh.num(v) : String(v));
    });
  pg.done();
});
