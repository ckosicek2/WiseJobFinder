window.jh = (function () {
  const num = (v, d) => (v === null || v === undefined || v === '' || Number.isNaN(Number(v))) ? '' : String(Number(Number(v).toFixed(d === undefined ? 1 : d)));
  const okRows = (id) => { const d = dash.data(id); return d.status === 'ok' ? d.data : null; };
  const lane = () => (dash.params().lane === 'ic' ? 'ic' : 'leadership');
  async function save(coll, id, row) {
    let ok = true;
    try {
      const both = await Promise.all([claude.use('db'), claude.use('user')]);
      const uid = await both[1].id();
      await both[0].doc('data/users/' + uid + '/jobhunt/' + coll + '/' + id).set(Object.assign({}, row, { updated: new Date().toISOString() }));
    } catch (e) { ok = false; }
    document.querySelectorAll('.jh-unsaved').forEach((p) => { p.hidden = ok; });
    document.querySelectorAll('.jh-saved').forEach((p) => { p.hidden = !ok; });
    if (ok) setTimeout(() => { document.querySelectorAll('.jh-saved').forEach((p) => { p.hidden = true; }); }, 1800);
    return ok;
  }
  function showTip(el, tip, event, lines) {
    const box = el.getBoundingClientRect();
    tip.style('display', 'block');
    tip.selectAll('div').data(lines.filter(Boolean)).join('div').text((s) => s);
    const tw = tip.node().offsetWidth;
    const left = Math.min(Math.max(0, event.clientX - box.left + 12), Math.max(0, box.width - tw));
    tip.style('left', left + 'px').style('top', Math.max(0, event.clientY - box.top + 12) + 'px');
  }
  const pendingSaves = new Set();
  function autosave(nodes, persist, delay) {
    let timer = null;
    const flush = () => {
      if (timer) { clearTimeout(timer); timer = null; }
      pendingSaves.delete(flush);
      return persist();
    };
    nodes.filter(Boolean).forEach((n) => {
      d3.select(n)
        .on('input.autosave', () => {
          n.__dirty = true;
          if (timer) clearTimeout(timer);
          timer = setTimeout(flush, delay || 1200);
          pendingSaves.add(flush);
        })
        .on('change.autosave', flush);
    });
  }
  window.addEventListener('pagehide', () => { pendingSaves.forEach((f) => f()); });
  document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'hidden') pendingSaves.forEach((f) => f()); });
  return { num: num, okRows: okRows, lane: lane, save: save, autosave: autosave, showTip: showTip, f: { fix: '', state: 'open', stuck: false, cov: 'all', theme: '', storyTheme: '', storyReq: '', storyStatus: '' } };
})();

const jh = window.jh;

// Chart colors come from the --jh-s1..s3 tokens in app.css (categorical order: blue, orange, aqua), never from the host palette.
jh.sc = function (i) { return 'var(--jh-s' + (i + 1) + ')'; };
// Shared pager. Every long table body or card list calls jh.paged(el, rows, size) before it draws
// (use the returned .rows) and pg.done() after it draws. The pager lives inside the draw's own element.
jh.f.page = {};
jh.f.pageTotal = {};
jh.pageKey = function (el) {
  const t = el.closest('table');
  return t ? t.id : el.id;
};
jh.pageReset = function (key) { jh.f.page[key] = 1; };
jh.paged = function (el, rows, size) {
  const sz = size || 25;
  const key = jh.pageKey(el);
  Array.from(el.children).forEach((c) => { if (c.classList.contains('jh-pager') || c.classList.contains('jh-pagertr')) c.remove(); });
  if (jh.f.pageTotal[key] !== rows.length) { jh.f.pageTotal[key] = rows.length; jh.f.page[key] = 1; }
  const pages = Math.max(1, Math.ceil(rows.length / sz));
  const page = Math.min(Math.max(1, jh.f.page[key] || 1), pages);
  jh.f.page[key] = page;
  return {
    rows: rows.slice((page - 1) * sz, page * sz),
    done: function () { jh.drawPager(el, page, pages, rows.length, sz); }
  };
};
jh.drawPager = function (el, page, pages, total, sz) {
  if (pages <= 1) return;
  const nav = document.createElement('nav');
  nav.className = 'jh-pager';
  nav.setAttribute('aria-label', 'Pages');
  const info = document.createElement('span');
  info.className = 'jh-pageinfo';
  info.textContent = ((page - 1) * sz + 1) + ' to ' + Math.min(page * sz, total) + ' of ' + total;
  nav.appendChild(info);
  const btn = (label, target, opts) => {
    const b = document.createElement('button');
    b.type = 'button';
    b.className = 'jh-pgbtn';
    b.dataset.page = String(target);
    b.textContent = label;
    if (opts && opts.disabled) b.disabled = true;
    if (opts && opts.current) b.setAttribute('aria-current', 'page');
    if (opts && opts.aria) b.setAttribute('aria-label', opts.aria);
    nav.appendChild(b);
  };
  btn('Prev', page - 1, { disabled: page <= 1, aria: 'Previous page' });
  let last = 0;
  for (let p = 1; p <= pages; p++) {
    if (p !== 1 && p !== pages && Math.abs(p - page) > 1) continue;
    if (last && p - last > 1) { const d = document.createElement('span'); d.className = 'jh-pgdots'; d.textContent = '...'; nav.appendChild(d); }
    btn(String(p), p, { current: p === page, aria: 'Page ' + p });
    last = p;
  }
  btn('Next', page + 1, { disabled: page >= pages, aria: 'Next page' });
  const tbl = el.closest('table');
  if (tbl) {
    const tr = document.createElement('tr');
    tr.className = 'jh-pagertr';
    const td = document.createElement('td');
    td.colSpan = tbl.querySelectorAll('thead th').length || 1;
    td.appendChild(nav);
    tr.appendChild(td);
    el.appendChild(tr);
  } else {
    el.appendChild(nav);
  }
};
document.addEventListener('click', (e) => {
  const b = e.target && e.target.closest ? e.target.closest('button.jh-pgbtn') : null;
  if (!b || b.disabled) return;
  const owner = b.closest('[data-draw]');
  if (!owner) return;
  jh.f.page[jh.pageKey(owner)] = Number(b.dataset.page) || 1;
  dash.draw(owner.dataset.draw);
  const top = owner.closest('table') || owner;
  if (top.scrollIntoView) top.scrollIntoView({ block: 'start' });
});

function drawBars(el, rows, spec) {
  const root = d3.select(el);
  Array.from(el.childNodes).forEach((c) => { if (c.nodeType === 3) c.remove(); });
  const max = Math.max(1, d3.max(rows, (r) => spec.total(r)) || 1);
  const row = root.selectAll('div.jh-brow').data(rows, spec.key).join((e) => {
    const g = e.append('div').attr('class', 'jh-brow');
    g.append('div').attr('class', 'jh-barlab');
    g.append('div').attr('class', 'jh-bar');
    return g;
  });
  row.each(function (r) {
    const lab = d3.select(this).select('.jh-barlab');
    lab.selectAll('*').remove();
    spec.label(lab, r);
    d3.select(this).select('.jh-bar').selectAll('i').data(spec.parts(r)).join('i').style('width', (p) => (p.v / (spec.scale ? spec.scale(r) : max) * 100) + '%').style('background', (p) => p.color);
  });
}

function emptyNote(el, text) {
  el.replaceChildren();
  const p = document.createElement('p');
  p.className = 'jh-help';
  p.textContent = text;
  el.appendChild(p);
}

dash.draw('judgeName', (el) => {
  const rows = jh.okRows('judged');
  if (!rows || !rows.length) { el.textContent = '—'; return; }
  el.textContent = rows[0].resume_name + (rows[0].is_current ? ' (current version)' : '');
});

dash.draw('judgeSelect', (sel) => {
  const rs = jh.okRows('resumes');
  const jd = jh.okRows('judged');
  if (!rs || !jd || !jd.length) { sel.replaceChildren(); return; }
  const j = jd[0];
  const inLane = rs.filter((r) => r.lane === j.lane).sort((a, b) => a.order - b.order);
  sel.replaceChildren(...inLane.map((r) => new Option(r.name + (r.current ? ' (current)' : '') + (r.run ? '' : ' - not scored'), r.id)));
  sel.value = j.resume_id;
  sel.onchange = () => dash.setParams({ resume: sel.value || null });
});

dash.draw('takeaway', (el) => {
  const d = dash.data('kpis');
  const jd = dash.data('judged');
  if (d.status !== 'ok' || !d.data.length || jd.status !== 'ok' || !jd.data.length) { el.textContent = '—'; return; }
  const k = d.data[0];
  const j = jd.data[0];
  const frag = document.createDocumentFragment();
  const t = (s) => frag.appendChild(document.createTextNode(s));
  const n = (src, field, text) => { const b = document.createElement('b'); b.dataset.source = src; b.dataset.field = field; b.dataset.row = '0'; b.textContent = text; frag.appendChild(b); };
  n('kpis', 'jobs_n', String(k.jobs_n)); t(k.jobs_n === 1 ? ' job reviewed in this lane (' : ' jobs reviewed in this lane (');
  n('kpis', 'planned', String(k.planned)); t(' planned, '); n('kpis', 'applied', String(k.applied)); t(' applied). ');
  if (k.judged_score === null || k.judged_score === undefined) {
    t('The resume version ');
    n('judged', 'resume_name', j.resume_name);
    t(' has not been scored yet. Send a LinkedIn link for a role that fits it and every number here fills in.');
  } else {
    t('Judged on ');
    n('judged', 'resume_name', j.resume_name);
    t(', your resume scores ');
    n('kpis', 'judged_score', String(k.judged_score));
    if (k.jobs_scored > 1) { t(' (average of '); n('kpis', 'jobs_scored', String(k.jobs_scored)); t(' jobs)'); }
    t(', against ');
    n('kpis', 'first_score', String(k.first_score));
    t(' on the first review.');
    if (k.ceiling !== null && k.ceiling !== undefined) {
      if (k.ceiling < 100) {
        t(' The years requirement is the main brake: it limits the ceiling to ');
        n('kpis', 'ceiling', String(k.ceiling));
        t(' and only ');
      } else {
        t(' The years requirement is now Partial, so there is no cap: ');
      }
      n('kpis', 'years_counted', jh.num(k.years_counted));
      t(' of ');
      n('kpis', 'years_required', String(k.years_required));
      t(' years count.');
    }
  }
  el.replaceChildren(frag);
});

dash.draw('kpi', (el) => {
  const d = dash.data('kpis');
  if (d.status !== 'ok' || !d.data.length) { el.textContent = '—'; return; }
  const v = d.data[0][el.dataset.field];
  el.textContent = (v === null || v === undefined) ? '—' : (el.dataset.fmt === 'int' ? String(Math.round(v)) : jh.num(v));
});

dash.draw('ovkpi', (el) => {
  const d = dash.data(el.dataset.source);
  if (d.status !== 'ok' || !d.data.length) { el.textContent = '—'; return; }
  const v = d.data[0][el.dataset.field];
  el.textContent = (v === null || v === undefined) ? '—' : (el.dataset.fmt === 'int' ? String(Math.round(v)) : String(v));
});

dash.draw('leadsPerDay', (el) => {
  const d = dash.data('leadsperday');
  if (d.status !== 'ok') { el.textContent = '—'; return; }
  if (!d.data.length) { emptyNote(el, 'No leads on the board yet.'); return; }
  Array.from(el.querySelectorAll('p')).forEach((p) => p.remove());
  drawBars(el, d.data, {
    key: (r) => r.day,
    total: (r) => r.total,
    label: (lab, r) => {
      lab.append('span').text(r.day);
      lab.append('b').attr('data-source', 'leadsperday').attr('data-field', 'total').attr('data-where', 'day=' + r.day).text(String(r.total));
    },
    parts: (r) => [{ v: r.nightly, color: jh.sc(0) }, { v: r.you, color: jh.sc(2) }, { v: r.search, color: jh.sc(1) }]
  });
  const root = d3.select(el);
  root.selectAll('div.jh-legend').remove();
  const lg = root.append('div').attr('class', 'jh-legend');
  [['Nightly scan', 0], ['You sent it', 2], ['Earlier search', 1]].forEach((p) => lg.append('span').call((s) => { s.append('i').style('background', jh.sc(p[1])); s.append('span').text(p[0]); }));
});

dash.draw('scoreChart', (el) => {
  const d = dash.data('jobprogress');
  const root = d3.select(el);
  el.replaceChildren();
  if (d.status !== 'ok') { el.textContent = '—'; return; }
  const rows = d.data;
  if (!rows.length) { emptyNote(el, 'No job in this lane has been scored on more than one resume version yet. This chart fills in when a changed resume is scored against a job that already has a score.'); return; }
  const w = Math.max(320, el.clientWidth || 340), rowH = 26, m = { t: 8, r: 44, b: 28, l: 150 };
  const h = m.t + rows.length * rowH + m.b;
  const lo = Math.max(0, Math.floor((d3.min(rows, (r) => Math.min(r.first_score, r.last_score)) - 5) / 10) * 10);
  const x = d3.scaleLinear([lo, 100], [m.l, w - m.r]);
  const col = (r) => (r.change > 0 ? 'var(--jh-good)' : (r.change < 0 ? 'var(--jh-lost)' : 'var(--jh-mute)'));
  const short = (s) => (s.length > 26 ? s.slice(0, 25) + '...' : s);
  const svg = root.append('svg').attr('class', 'jh-svg').attr('viewBox', '0 0 ' + w + ' ' + h).attr('role', 'img')
    .attr('aria-label', 'First and latest score for each job scored on more than one resume version: ' + rows.map((r) => r.job + ' ' + r.first_score + ' to ' + r.last_score).join('; '));
  svg.append('g').attr('transform', 'translate(0,' + (h - m.b) + ')').call(d3.axisBottom(x).ticks(6));
  const tip = root.append('div').attr('class', 'jh-tip').style('display', 'none');
  rows.forEach((r, i) => {
    const yy = m.t + i * rowH + rowH / 2;
    svg.append('text').attr('x', 2).attr('y', yy + 4).text(short(r.job));
    svg.append('line').attr('x1', x(r.first_score)).attr('x2', x(r.last_score)).attr('y1', yy).attr('y2', yy).attr('stroke-width', 3).style('stroke', col(r));
    svg.append('circle').attr('cx', x(r.first_score)).attr('cy', yy).attr('r', 5).attr('fill', 'var(--color-bg)').attr('stroke-width', 2).style('stroke', col(r));
    svg.append('circle').attr('cx', x(r.last_score)).attr('cy', yy).attr('r', 5).style('fill', col(r));
    svg.append('text').attr('x', w - m.r + 8).attr('y', yy + 4).text((r.change > 0 ? '+' : '') + r.change);
    svg.append('rect').attr('x', 0).attr('y', yy - rowH / 2).attr('width', w).attr('height', rowH).attr('fill', 'transparent')
      .on('mousemove', (event) => jh.showTip(el, tip, event, [r.job, 'First: ' + r.first_score + ' on ' + r.first_resume, 'Latest: ' + r.last_score + ' on ' + r.last_resume, r.runs + ' runs, ' + r.versions + ' resume versions']))
      .on('mouseleave', () => tip.style('display', 'none'));
  });
  const up = rows.filter((r) => r.change > 0).length;
  const down = rows.filter((r) => r.change < 0).length;
  const avg = rows.reduce((s, r) => s + r.change, 0) / rows.length;
  const lg = root.append('div').attr('class', 'jh-legend');
  lg.append('span').text('Hollow dot: first score. Solid dot: latest score.');
  lg.append('span').text(rows.length + ' jobs re-scored: ' + up + ' up, ' + (rows.length - up - down) + ' same, ' + down + ' down. Average change ' + (avg > 0 ? '+' : '') + jh.num(avg) + '.');
});

dash.draw('scoreDist', (el) => {
  const d = dash.data('scoredist');
  if (d.status !== 'ok') { el.textContent = '—'; return; }
  if (!d.data.length) { emptyNote(el, 'No scored jobs in this lane yet.'); return; }
  Array.from(el.querySelectorAll('p')).forEach((p) => p.remove());
  drawBars(el, d.data, {
    key: (r) => r.band,
    total: (r) => r.jobs,
    label: (lab, r) => {
      lab.append('span').text(r.band);
      const v = lab.append('span');
      v.append('b').attr('data-source', 'scoredist').attr('data-field', 'jobs').attr('data-where', 'band=' + r.band).text(String(r.jobs));
      v.append('span').text(' (' + r.pct + '%)');
    },
    parts: (r) => [{ v: r.jobs, color: r.good ? 'var(--jh-s1)' : 'var(--jh-mute)' }]
  });
});

dash.draw('categoryChart', (el) => {
  const d = dash.data('catjudged');
  if (d.status !== 'ok') { el.textContent = '—'; return; }
  if (!d.data.length) { emptyNote(el, 'Not scored yet.'); return; }
  Array.from(el.querySelectorAll('p')).forEach((p) => p.remove());
  drawBars(el, d.data, {
    key: (r) => r.cat,
    total: (r) => r.weight,
    scale: (r) => r.weight,
    label: (lab, r) => {
      lab.append('span').text(r.cat + '. ' + r.name);
      const v = lab.append('span');
      v.append('b').attr('data-source', 'catjudged').attr('data-field', 'earned').attr('data-where', 'cat=' + r.cat).text(jh.num(r.earned));
      v.append('span').text(' of ');
      v.append('b').attr('data-source', 'catjudged').attr('data-field', 'weight').attr('data-where', 'cat=' + r.cat).text(jh.num(r.weight));
    },
    parts: (r) => [{ v: r.earned, color: jh.sc(0) }, { v: r.lost, color: 'var(--cds-chart-grid)' }]
  });
  let tip = d3.select(el).select('.jh-tip');
  if (tip.empty()) tip = d3.select(el).append('div').attr('class', 'jh-tip').style('display', 'none');
  const gapRows = jh.okRows('gapdetail') || [];
  const worst = d.data.slice().sort((a, b) => b.lost - a.lost)[0];
  const chosen = d.data.find((c) => c.cat === jh.f.cat) || worst;
  d3.select(el).selectAll('div.jh-brow').classed('jh-sel', (r) => r.cat === chosen.cat).style('cursor', 'pointer')
    .on('mousemove', (event, r) => {
      const mine = gapRows.filter((g) => g.category === r.cat).slice(0, 3).map((g) => g.tag + ': ' + g.status + ', ' + jh.num(g.points_lost) + ' points lost');
      const head = jh.num(r.earned) + ' of ' + jh.num(r.weight) + ' points (average of ' + r.jobs + (r.jobs === 1 ? ' job)' : ' jobs)');
      jh.showTip(el, tip, event, [r.cat + '. ' + r.name, head].concat(mine.length ? mine : ['Nothing lost here']).concat(['Click to see every gap in this category']));
    })
    .on('mouseleave', () => tip.style('display', 'none'))
    .on('click', (event, r) => { jh.f.cat = r.cat; dash.draw('catDetail'); dash.draw('categoryChart'); });
});

dash.draw('catDetail', (el) => {
  const cats = dash.data('catjudged');
  const gd = dash.data('gapdetail');
  el.replaceChildren();
  if (cats.status !== 'ok' || gd.status !== 'ok') { el.textContent = '—'; return; }
  if (!cats.data.length) { emptyNote(el, 'Not scored yet, so there are no gaps to show.'); return; }
  const pick = cats.data.find((c) => c.cat === jh.f.cat) || cats.data.slice().sort((a, b) => b.lost - a.lost)[0];
  const root = d3.select(el);
  root.append('h3').attr('class', 'jh-h3').text(pick.cat + '. ' + pick.name + ': ' + jh.num(pick.earned) + ' of ' + jh.num(pick.weight) + ' points, ' + jh.num(pick.lost) + ' lost');
  const items = gd.data.filter((g) => g.category === pick.cat);
  if (!items.length) { root.append('p').attr('class', 'jh-help').text('No requirement lost points in this category.'); return; }
  const li = root.append('ul').attr('class', 'jh-list').selectAll('li').data(items, (g) => g.key).join('li');
  li.each(function (g) {
    const s = d3.select(this);
    s.append('b').attr('data-source', 'gapdetail').attr('data-field', 'tag').attr('data-where', 'key=' + g.key).text(g.tag);
    s.append('span').text(': ');
    s.append('span').attr('data-source', 'gapdetail').attr('data-field', 'status').attr('data-where', 'key=' + g.key).text(g.status);
    s.append('span').text(', ');
    s.append('b').attr('data-source', 'gapdetail').attr('data-field', 'points_lost').attr('data-where', 'key=' + g.key).text(jh.num(g.points_lost));
    s.append('span').text(' points lost in ' + g.job + '.');
    s.append('span').attr('class', 'jh-sub').attr('data-source', 'gapdetail').attr('data-field', 'requirement').attr('data-where', 'key=' + g.key).text(g.requirement);
    s.append('span').attr('class', 'jh-sub').attr('data-source', 'gapdetail').attr('data-field', 'how_to_close').attr('data-where', 'key=' + g.key).text('To close it (' + g.fix_type + '): ' + g.how_to_close);
  });
});

dash.draw('funnelChart', (el) => {
  const d = dash.data('funnel');
  if (d.status !== 'ok') { el.textContent = '—'; return; }
  drawBars(el, d.data, {
    key: (r) => r.stage,
    total: (r) => r.jobs,
    label: (lab, r) => {
      lab.append('span').text(r.stage);
      lab.append('b').attr('data-source', 'funnel').attr('data-field', 'jobs').attr('data-where', 'stage=' + r.stage).text(String(r.jobs));
    },
    parts: (r) => [{ v: r.jobs, color: jh.sc(0) }]
  });
});

dash.draw('panelChart', (el) => {
  const rv = dash.data('laneruns');
  const root = d3.select(el);
  el.replaceChildren();
  if (rv.status !== 'ok') { el.textContent = '—'; return; }
  const rows = rv.data.filter((r) => r.lens_min !== null && r.lens_min !== undefined);
  if (!rows.length) { emptyNote(el, 'No panel runs in this lane yet.'); return; }
  const w = Math.max(300, el.clientWidth || 320), rowH = 34, m = { t: 8, r: 16, b: 28, l: 78 };
  const h = m.t + rows.length * rowH + m.b;
  const x = d3.scaleLinear([30, 75], [m.l, w - m.r]);
  const svg = root.append('svg').attr('class', 'jh-svg').attr('viewBox', '0 0 ' + w + ' ' + h).attr('role', 'img')
    .attr('aria-label', 'Lens score range and final score by run: ' + rows.map((r) => r.short + ' ' + r.lens_min + ' to ' + r.lens_max + ', final ' + r.score).join('; '));
  svg.append('g').attr('transform', 'translate(0,' + (h - m.b) + ')').call(d3.axisBottom(x).ticks(6));
  const tip = root.append('div').attr('class', 'jh-tip').style('display', 'none');
  rows.forEach((r, i) => {
    const yy = m.t + i * rowH + rowH / 2;
    svg.append('text').attr('x', 2).attr('y', yy + 4).text(r.short + (r.is_judged ? ' *' : ''));
    svg.append('line').attr('x1', x(r.lens_min)).attr('x2', x(r.lens_max)).attr('y1', yy).attr('y2', yy).style('stroke', 'var(--cds-chart-axis)').attr('stroke-width', 3);
    [['lens_optimist', 0], ['lens_skeptic', 2], ['lens_ambitious', 1]].forEach((p) => {
      svg.append('circle').attr('cx', x(r[p[0]])).attr('cy', yy).attr('r', 5).style('fill', jh.sc(p[1]));
    });
    svg.append('path').attr('d', d3.symbol().type(d3.symbolDiamond).size(110)()).attr('transform', 'translate(' + x(r.score) + ',' + yy + ')').style('fill', 'var(--color-fg)');
    svg.append('rect').attr('x', 0).attr('y', yy - rowH / 2).attr('width', w).attr('height', rowH).attr('fill', 'transparent')
      .on('mousemove', (event) => jh.showTip(el, tip, event, [r.label, 'Resume version: ' + r.resume_name, 'Optimist ' + r.lens_optimist + ', skeptic ' + r.lens_skeptic + ', ambitious ' + r.lens_ambitious, 'Final ' + r.score + '. Skeptic upheld ' + r.up_skeptic + ' of ' + r.disputes + ' disputes.']))
      .on('mouseleave', () => tip.style('display', 'none'));
  });
  const lg = root.append('div').attr('class', 'jh-legend');
  [['Optimist', 0], ['Skeptic', 2], ['Ambitious', 1]].forEach((p) => lg.append('span').call((s) => { s.append('i').style('background', jh.sc(p[1])); s.append('span').text(p[0]); }));
  lg.append('span').text('Diamond: final score');
  lg.append('span').text('* judged version');
});

dash.draw('levers', (el) => {
  const rows = jh.okRows('levers');
  if (!rows) { el.textContent = '—'; return; }
  Array.from(el.childNodes).forEach((c) => { if (c.nodeType === 3) c.remove(); });
  const li = d3.select(el).selectAll('li').data(rows.slice(0, Number(el.dataset.limit) || 6), (r) => r.id).join('li');
  li.each(function (r) {
    const s = d3.select(this);
    s.selectAll('*').remove();
    s.append('span').text('+');
    s.append('b').attr('data-source', 'levers').attr('data-field', 'points').attr('data-where', 'id=' + r.id).text(jh.num(r.points));
    s.append('span').text(' ');
    s.append('span').attr('data-source', 'levers').attr('data-field', 'topic').attr('data-where', 'id=' + r.id).text(r.topic);
    s.append('span').attr('class', 'jh-sub').text(r.answered ? 'answered' : 'open');
  });
  if (!rows.length) el.textContent = 'No open questions for this lane.';
});

dash.draw('stuckList', (el) => {
  const rows = jh.okRows('gapsjudged');
  if (!rows) { el.textContent = '—'; return; }
  const stuck = rows.filter((g) => g.stuck === true).sort((a, b) => b.points_lost - a.points_lost).slice(0, Number(el.dataset.limit) || 6);
  if (!stuck.length) { el.replaceChildren(); el.textContent = rows.length ? 'None. Every repeated gap is improving or closed.' : 'No gaps to show for this resume version.'; return; }
  Array.from(el.childNodes).forEach((c) => { if (c.nodeType === 3) c.remove(); });
  const li = d3.select(el).selectAll('li').data(stuck, (g) => g.tag).join('li');
  li.each(function (g) {
    const s = d3.select(this);
    s.selectAll('*').remove();
    s.append('b').attr('data-source', 'gapsjudged').attr('data-field', 'tag').attr('data-where', 'tag=' + g.tag).text(g.tag);
    s.append('span').text(': ');
    s.append('span').attr('data-source', 'gapsjudged').attr('data-field', 'points_lost').attr('data-where', 'tag=' + g.tag).text(jh.num(g.points_lost));
    s.append('span').text(' points lost, seen in ');
    s.append('span').attr('data-source', 'gapsjudged').attr('data-field', 'seen').attr('data-where', 'tag=' + g.tag).text(String(g.seen));
    s.append('span').text(' versions. ');
    s.append('span').attr('class', 'jh-sub').attr('data-source', 'gapsjudged').attr('data-field', 'fix_type').attr('data-where', 'tag=' + g.tag).text(g.fix_type);
  });
});
