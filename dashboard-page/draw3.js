const jh = window.jh;
const splitBar = (s) => String(s || '').split(' | ').map((x) => x.trim()).filter((x) => x);
const splitComma = (s) => String(s || '').split(',').map((x) => x.trim()).filter((x) => x);
const isNotQualified = (r) => typeof r.score === 'number' && r.score < 40;
if (jh.f && jh.f.leadStatus === undefined) jh.f.leadStatus = 'todo';
const leadStage = (rows) => rows.filter((r) => (jh.f.leadView === 'notq') === isNotQualified(r));
const leadView = (rows) => leadStage(rows).filter((r) => (!jh.f.leadStatus || r.lead_group === jh.f.leadStatus) && (!jh.f.leadOrigin || r.origin_group === jh.f.leadOrigin) && (!jh.f.leadFamily || (r.family || 'none') === jh.f.leadFamily) && (!jh.f.leadAge || r.age_group === jh.f.leadAge));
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
// The chosen sort is saved as a row in the prefs store, so it stays the same after a refresh.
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
const leadSortNames = { found_label: 'Added to the board', age_days: 'Age', company: 'Company', title: 'Job', origin: 'From', salary: 'Salary', location: 'Location', link: 'Link', status: 'Status', score: 'Score', risk: 'Screen risk', note: 'Notes' };
const leadFirstDir = (f) => ((f === 'score' || f === 'found_label' || f === 'salary') ? 'desc' : 'asc');
const leadSortWords = (f, dir) => {
  if (f === 'age_days') return dir === 'asc' ? 'newest first' : 'oldest first';
  if (f === 'risk') return dir === 'asc' ? 'highest risk first' : 'lowest risk first';
  if (f === 'score' || f === 'salary') return dir === 'desc' ? 'highest first' : 'lowest first';
  if (f === 'found_label') return dir === 'desc' ? 'newest first' : 'oldest first';
  return dir === 'asc' ? 'A to Z' : 'Z to A';
};
const redrawLeadSort = () => { jh.pageReset('tbl-leads'); dash.draw('leadSortNote'); dash.draw('leadsBody'); };
// Header clicks are read from the table, never written into it (the page rules reject writes inside a table outside its draw function).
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

dash.draw('leadsEmpty', (el) => {
  const rows = jh.okRows('laneleads');
  if (!rows) { el.textContent = ''; return; }
  const shown = leadView(rows).length;
  const none = { todo: 'Nothing left to review or apply for in this view.', applied: 'You have not applied for any lead in this view yet.', passed: 'No lead in this view is marked passed or closed.' };
  el.textContent = shown ? '' : (jh.f.leadView === 'notq' ? 'No lead has scored below 40 in this status view.' : (jh.f.leadStatus ? none[jh.f.leadStatus] : 'No active leads for this lane yet. New roles are added on your nightly schedule.'));
});

// The three filter menus are empty in index.html and filled here: a data-draw element must start empty and is the only thing its draw may write to.
dash.draw('leadViewSelect', (sel) => {
  const rows = jh.okRows('laneleads');
  if (!rows) return;
  const nq = rows.filter(isNotQualified).length;
  sel.replaceChildren(new Option('Active leads (' + (rows.length - nq) + ')', ''), new Option('Not qualified, score below 40 (' + nq + ')', 'notq'));
  sel.value = jh.f.leadView === 'notq' ? 'notq' : '';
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

// Job type (family) from tools/classify-family.ps1 and the lane classifier; labels come from config/job-families.json types.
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

const redrawLeads = () => { jh.pageReset('tbl-leads'); ['leadViewSelect', 'leadStatusSelect', 'leadOriginSelect', 'leadFamilySelect', 'leadAgeSelect', 'leadsBody', 'leadsEmpty'].forEach((n) => dash.draw(n)); };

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
    { f: 'found_label', cls: (v, r) => (r.is_new ? 'jh-ok' : null), widget: (td, r) => { td.textContent = addedLabel(r); } },
    { f: 'age_days', cls: (v, r) => (r.age_group === 'stale' ? 'jh-bad' : (r.age_group === 'aging' ? 'jh-warn' : null)), widget: (td, r) => {
      td.textContent = r.age_label || 'unknown';
      if (r.closed_on) {
        const d = document.createElement('div');
        d.className = 'jh-help';
        d.textContent = (r.lead_group === 'applied' ? 'posting closed ' : 'closed ') + r.closed_on;
        td.appendChild(d);
      }
    } },
    { f: 'company' }, { f: 'title' },
    { f: 'origin', cls: (v, r) => (r.origin_group === 'nightly' ? 'jh-ok' : null), widget: (td, r) => {
      td.replaceChildren();
      td.appendChild(document.createTextNode(r.origin_label || 'Earlier search'));
      if (r.found_via) { const s = document.createElement('div'); s.className = 'jh-help'; s.textContent = r.found_via; td.appendChild(s); }
    } },
    { f: 'salary' }, { f: 'location' },
    { f: 'link', widget: (td, r) => {
      td.replaceChildren();
      if (!String(r.link || '').startsWith('https://')) { td.textContent = 'no link'; return; }
      const a = document.createElement('a');
      a.href = r.link; a.target = '_blank'; a.rel = 'noopener noreferrer';
      a.textContent = 'Open on ' + (r.source || 'the web');
      td.appendChild(a);
    } },
    { f: 'status', cls: (v) => (v === 'Not checked' ? 'jh-warn' : null), widget: (td, r) => {
      // A status picked here is saved as a leadstatus row, wins over every other source, and is copied into the project by tools/apply-manual-status.ps1.
      const opts = ['New', 'Reviewed', 'Planned', 'Applied', 'Interviewing', 'Offer', 'Rejected', 'Passed', 'Withdrawn'];
      if (opts.indexOf(r.status) < 0) opts.push(r.status);
      const sel = d3.select(td).selectAll('select').data([r]).join('select').attr('class', 'dash-select jh-mini').attr('aria-label', 'Status of ' + r.company + ', ' + r.title);
      sel.selectAll('option').data(opts).join('option').attr('value', (s) => s).text((s) => s);
      sel.property('value', r.status);
      sel.on('change', function (event, d) { jh.save('leadstatus', d.id, { status: this.value, company: d.company, title: d.title }); });
      d3.select(td).selectAll('div.jh-help').data(r.status_manual ? [r] : []).join('div').attr('class', 'jh-help').text('set by you');
    } },
    { f: 'score' },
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

// Hide pay (demo mode), for showing the dashboard to someone else. Starts OFF (pay shown); the button under the title turns it on and off.
// It masks pay on the screen only: the Salary columns, the Average pay range tile, the Offers money columns and any dollar amount in lead
// notes. The numbers are still in the page's data. Remove this block to take the feature out.
(function () {
  const root = document.querySelector('.jh');
  if (!root) return;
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
    root.querySelectorAll('[data-field="pay_label"]').forEach(maskCell);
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
  const btn = document.getElementById('jh-hidepay');
  if (btn) btn.addEventListener('click', () => { jh.hidePay = !jh.hidePay; if (jh.hidePay) apply(); else reveal(); dash.draw('payToggleLabel'); });
  new MutationObserver(schedule).observe(root, { childList: true, subtree: true, characterData: true });
})();
