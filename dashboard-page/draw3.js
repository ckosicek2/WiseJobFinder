const jh = window.jh;
const splitBar = (s) => String(s || '').split(' | ').map((x) => x.trim()).filter((x) => x);
const splitComma = (s) => String(s || '').split(',').map((x) => x.trim()).filter((x) => x);
const isNotQualified = (r) => typeof r.score === 'number' && r.score < 40;
if (jh.f && jh.f.leadStatus === undefined) jh.f.leadStatus = 'todo';
const leadStage = (rows) => rows.filter((r) => (jh.f.leadView === 'notq') === isNotQualified(r));
const leadView = (rows) => leadStage(rows).filter((r) => (!jh.f.leadStatus || r.lead_group === jh.f.leadStatus) && (!jh.f.leadOrigin || r.origin_group === jh.f.leadOrigin));
const fLeadOrigin = document.getElementById('f-leadorigin');
if (fLeadOrigin) fLeadOrigin.addEventListener('change', () => { jh.f.leadOrigin = fLeadOrigin.value; dash.draw('leadsBody'); dash.draw('leadsEmpty'); });
const fLead = document.getElementById('f-leadview');
if (fLead) fLead.addEventListener('change', () => { jh.f.leadView = fLead.value; dash.draw('leadsBody'); dash.draw('leadsEmpty'); });
const fLeadStatus = document.getElementById('f-leadstatus');
if (fLeadStatus) fLeadStatus.addEventListener('change', () => { jh.f.leadStatus = fLeadStatus.value; dash.draw('leadsBody'); dash.draw('leadsEmpty'); });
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
  const card = d3.select(el).selectAll('article.jh-story').data(show, (r) => r.id).join((e) => {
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
});

dash.draw('leadsEmpty', (el) => {
  const rows = jh.okRows('laneleads');
  if (!rows) { el.textContent = ''; return; }
  const nq = rows.filter(isNotQualified).length;
  if (fLead) { fLead.options[0].text = 'Active leads (' + (rows.length - nq) + ')'; fLead.options[1].text = 'Not qualified, score below 40 (' + nq + ')'; }
  const staged = leadStage(rows);
  const cnt = (g) => staged.filter((r) => r.lead_group === g).length;
  if (fLeadStatus) {
    const names = { todo: 'To review or apply', applied: 'Applied or further along', passed: 'Passed or closed' };
    Array.from(fLeadStatus.options).forEach((o) => { o.text = o.value ? names[o.value] + ' (' + cnt(o.value) + ')' : 'All statuses (' + staged.length + ')'; });
    if (fLeadStatus.value !== (jh.f.leadStatus || '')) fLeadStatus.value = jh.f.leadStatus || '';
  }
  if (fLeadOrigin) {
    const on = { nightly: 'Nightly scan', you: 'You sent or pasted it', search: 'Earlier search' };
    Array.from(fLeadOrigin.options).forEach((o) => { o.text = o.value ? on[o.value] + ' (' + staged.filter((r) => r.origin_group === o.value).length + ')' : 'All sources (' + staged.length + ')'; });
    if (fLeadOrigin.value !== (jh.f.leadOrigin || '')) fLeadOrigin.value = jh.f.leadOrigin || '';
  }
  const shown = leadView(rows).length;
  const none = { todo: 'Nothing left to review or apply for in this view.', applied: 'You have not applied for any lead in this view yet.', passed: 'No lead in this view is marked passed or closed.' };
  el.textContent = shown ? '' : (jh.f.leadView === 'notq' ? 'No lead has scored below 40 in this status view.' : (jh.f.leadStatus ? none[jh.f.leadStatus] : 'No active leads for this lane yet. New roles are added on your nightly schedule.'));
});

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
  t('. Best score first. Leads that scored below 40 are left out. The Job leads tab lists everything, newest first.');
  el.replaceChildren(frag);
});

dash.draw('newLeadsBody', (el) => {
  const rows = jh.okRows('newleads');
  if (!rows) { el.replaceChildren(); return; }
  const tr = d3.select(el).selectAll('tr').data(rows, (r) => r.id).join('tr').attr('data-key', (r) => r.id);
  const cols = [{ f: 'score' }, { f: 'company' }, { f: 'title' }, { f: 'salary' }, { f: 'location' }, { f: 'link', widget: leadLink }, { f: 'note', cls: () => 'jh-long' }];
  tr.selectAll('td').data((r) => cols.map((c) => ({ c: c, r: r }))).join('td')
    .attr('class', (d) => (d.c.cls ? d.c.cls(d.r[d.c.f], d.r) : null))
    .each(function (d) {
      if (d.c.widget) { d.c.widget(this, d.r); return; }
      const v = d.r[d.c.f];
      this.textContent = (v === null || v === undefined) ? '' : (typeof v === 'number' ? jh.num(v) : String(v));
    });
});

dash.draw('leadsBody', (el) => {
  const rows = jh.okRows('laneleads');
  if (!rows) { el.replaceChildren(); return; }
  const tr = d3.select(el).selectAll('tr').data(leadView(rows), (r) => r.id).join('tr').attr('data-key', (r) => r.id);
  const cols = [
    { f: 'found_label', cls: (v, r) => (r.is_new ? 'jh-ok' : null), widget: (td, r) => { td.textContent = addedLabel(r); } },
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
    { f: 'status', cls: (v) => (v === 'Not checked' ? 'jh-warn' : null) },
    { f: 'score' },
    { f: 'note', cls: () => 'jh-long' }
  ];
  tr.selectAll('td').data((r) => cols.map((c) => ({ c: c, r: r }))).join('td')
    .attr('class', (d) => (d.c.cls ? d.c.cls(d.r[d.c.f], d.r) : null))
    .each(function (d) {
      if (d.c.widget) { d.c.widget(this, d.r); return; }
      const v = d.r[d.c.f];
      this.textContent = (v === null || v === undefined) ? '' : (typeof v === 'number' ? jh.num(v) : String(v));
    });
});
