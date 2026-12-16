/* Computer Check-Up Kit - Report Builder UI. Everything runs locally in the browser. */
(function () {
  'use strict';
  const Engine = window.CheckupEngine;
  const Render = window.CheckupRender;
  const $ = (id) => document.getElementById(id);
  const esc = Render.esc;

  const TASKS = window.CheckupKB.commonTasks;
  const PW_CRITERIA = window.CheckupKB.passwordCriteria;
  // Sign-in password checklist: only which criteria were ticked, never the password.
  function freshPw() { return { checked: false, changed: false, crit: {} }; }
  function cleanPw(p) {
    p = p && typeof p === 'object' ? p : {};
    const crit = {};
    PW_CRITERIA.forEach((c) => { if (p.crit && p.crit[c.id] === true) crit[c.id] = true; });
    return { checked: p.checked === true, changed: p.changed === true, crit };
  }
  const PRI_LABEL = { urgent: 'Important', soon: 'Recommended', optional: 'Optional' };

  const state = {
    pre: null, post: null, preName: '', postName: '', caseId: null, isSample: false,
    updates: null, // what the visit's update step did (update.json), or null
    scans: [], previous: null, // every scan of this visit (oldest first), and the last scan of the visit before
    model: null,
    changeSel: {}, taskSel: {}, recSel: {}, recPri: {}, custom: [],
    pw: freshPw()
  };
  let timer = null;
  let lastHtml = '';

  // ------------------------------------------------------------ files

  function readFile(file) {
    return new Promise((resolve, reject) => {
      const r = new FileReader();
      r.onload = () => resolve(String(r.result || ''));
      r.onerror = () => reject(r.error);
      r.readAsText(file);
    });
  }

  function parseSnapshot(text, name) {
    let data;
    try { data = JSON.parse(text.replace(/^\uFEFF/, '')); } catch (e) { throw new Error(name + ' is not a valid assessment file (could not read it as JSON).'); }
    if (data && data.kind === 'checkup-work') return { work: data };
    if (!data || typeof data !== 'object' || !data.platform || !data.device) throw new Error(name + ' does not look like a Check-Up Kit assessment file.');
    return { snapshot: data };
  }

  async function loadInto(slot, file) {
    try {
      const parsed = parseSnapshot(await readFile(file), file.name);
      if (parsed.work) { restoreWork(parsed.work); return; }
      const snap = parsed.snapshot;
      // Route by the phase recorded in the file when it disagrees with the drop zone.
      let target = slot;
      if (snap.phase === 'pre' || snap.phase === 'post') target = snap.phase;
      state[target] = snap;
      state[target + 'Name'] = file.name;
      state.caseId = null;
      state.isSample = false;
      state.updates = null;
      state.scans = [state.pre, state.post].filter(Boolean);
      state.previous = null;
      prefillFromVisit();
      restoreAutosave();
      afterLoad();
    } catch (e) {
      alert(e.message);
    }
  }

  function setupDrop(id, slot) {
    const el = $(id);
    const input = el.querySelector('input');
    input.addEventListener('change', () => { if (input.files[0]) loadInto(slot, input.files[0]); input.value = ''; });
    el.addEventListener('dragover', (e) => { e.preventDefault(); el.classList.add('over'); });
    el.addEventListener('dragleave', () => el.classList.remove('over'));
    el.addEventListener('drop', (e) => {
      e.preventDefault();
      el.classList.remove('over');
      const files = Array.from(e.dataTransfer.files || []);
      files.forEach((f, i) => loadInto(files.length > 1 ? (i === 0 ? 'pre' : 'post') : slot, f));
    });
  }

  function describeSlot(slot) {
    const el = $(slot === 'pre' ? 'dropPre' : 'dropPost');
    const snap = state[slot];
    const title = slot === 'pre' ? 'Before' : 'After';
    if (!snap) {
      el.classList.remove('loaded');
      el.querySelector('.dz-title').innerHTML = title + (slot === 'post' ? ' <span style="font-weight:400;color:#64748b">(optional)</span>' : '');
      el.querySelector('.dz-body').innerHTML = 'Drop the <b>' + (slot === 'pre' ? 'before' : 'after') + '</b> check-up file here, or click to choose';
      const old = el.querySelector('.dz-clear');
      if (old) old.remove();
      return;
    }
    el.classList.add('loaded');
    const d = snap.device || {};
    const os = snap.os || {};
    el.querySelector('.dz-title').textContent = title + ': ' + (d.computerName || 'computer');
    el.querySelector('.dz-body').innerHTML = esc((snap.platform === 'macos' ? 'macOS ' : '') + (os.name && snap.platform !== 'macos' ? os.name + ' ' : '') + (os.version || '')) +
      '<br>' + esc(Engine.fmtDay(snap.collectedAt)) + '<br><span style="font-size:11px">' + esc(state[slot + 'Name']) + '</span>';
    if (!el.querySelector('.dz-clear')) {
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'dz-clear';
      b.textContent = 'Remove';
      b.addEventListener('click', (e) => { e.preventDefault(); e.stopPropagation(); state[slot] = null; state[slot + 'Name'] = ''; state.scans = [state.pre, state.post].filter(Boolean); afterLoad(); });
      el.appendChild(b);
    }
  }

  // --------------------------------------------------------- analysis

  function afterLoad() {
    describeSlot('pre');
    describeSlot('post');
    if (!state.pre && !state.post) {
      state.model = null;
      $('preview').classList.remove('ready');
      ['btnPrint', 'btnDownload', 'btnEmail', 'btnSave'].forEach((id) => { $(id).disabled = true; });
      $('changes').innerHTML = '<div class="empty-note">Load both a before and an after file to list changes automatically.</div>';
      $('recs').innerHTML = '<div class="empty-note">Recommendations appear once a file is loaded.</div>';
      $('warnings').innerHTML = '';
      $('scanBox').innerHTML = '';
      return;
    }
    // A visit with only an "after" file is reported as a single check-up.
    const opts = { updates: state.updates };
    state.model = state.pre ? Engine.analyze(state.pre, state.post, opts) : Engine.analyze(state.post, null, opts);
    const latest = state.post || state.pre;
    if (!$('reportDate').value && latest.collectedAt) $('reportDate').value = Engine.localDay(latest.collectedAt);
    $('warnings').innerHTML = state.model.warnings.map((w) => '<div class="warn-box">' + esc(w) + '</div>').join('');
    renderChanges();
    renderRecs();
    renderPwVerdict();
    renderScans();
    ['btnPrint', 'btnDownload', 'btnEmail', 'btnSave'].forEach((id) => { $(id).disabled = false; });
    update(true);
  }

  function renderChanges() {
    const ch = state.model.changes;
    // Without an after file, only what the update step did is listed.
    if (!ch.length) {
      $('changes').innerHTML = '<div class="empty-note">' + (!state.pre || !state.post ? 'Load both a before and an after file to list changes automatically.' : 'No differences found between the two files.') + '</div>';
      return;
    }
    $('changes').innerHTML = ch.map((c, i) => {
      if (!(c.id in state.changeSel)) state.changeSel[c.id] = c.kind !== 'worse';
      return '<label class="' + (c.kind === 'worse' ? 'worse' : '') + '"><input type="checkbox" data-change="' + esc(c.id) + '"' + (state.changeSel[c.id] ? ' checked' : '') + '> <span>' +
        esc(c.text) + (c.kind === 'worse' ? ' <em>(got worse; left out unless ticked)</em>' : '') + '</span></label>';
    }).join('');
  }

  function renderTasks() {
    $('tasks').innerHTML = TASKS.map((t, i) => '<label><input type="checkbox" data-task="' + i + '"' + (state.taskSel[i] ? ' checked' : '') + '> <span>' + esc(t) + '</span></label>').join('');
  }

  function renderRecs() {
    const recs = state.model.recs;
    if (!recs.length) { $('recs').innerHTML = '<div class="empty-note">Nothing to recommend: everything checked looks good.</div>'; }
    else {
      $('recs').innerHTML = recs.map((r) => {
        if (!(r.id in state.recSel)) state.recSel[r.id] = true;
        const pri = state.recPri[r.id] || r.priority;
        return '<div class="rec"><input type="checkbox" id="rec-' + esc(r.id) + '" data-rec="' + esc(r.id) + '"' + (state.recSel[r.id] ? ' checked' : '') + '>' +
          '<label class="t" for="rec-' + esc(r.id) + '">' + esc(r.title) + '</label>' +
          '<div class="meta"><select aria-label="Priority" data-pri="' + esc(r.id) + '">' + Object.keys(PRI_LABEL).map((k) => '<option value="' + k + '"' + (k === pri ? ' selected' : '') + '>' + PRI_LABEL[k] + '</option>').join('') + '</select></div>' +
          (r.tech ? '<div class="tech"><b>For you:</b> ' + esc(r.tech) + '</div>' : '') + '</div>';
      }).join('');
    }
    renderCustom();
  }

  function renderCustom() {
    $('customRecs').innerHTML = state.custom.map((r, i) =>
      '<div class="rec"><input type="checkbox" id="custom-' + i + '" data-custom="' + i + '"' + (r.on !== false ? ' checked' : '') + '><label class="t" for="custom-' + i + '">' + esc(r.title) + ' <span class="chip ' + r.priority + '">' + PRI_LABEL[r.priority] + '</span></label>' +
      '<div class="meta"><button type="button" class="x" data-del="' + i + '">Remove</button></div></div>').join('');
  }

  function renderPw() {
    const pw = state.pw;
    $('pwOn').checked = pw.checked;
    $('pwChanged').checked = pw.changed;
    $('pwBox').hidden = !pw.checked;
    $('pwCrit').innerHTML = PW_CRITERIA.map((c) => '<label><input type="checkbox" data-pw="' + esc(c.id) + '"' + (pw.crit[c.id] ? ' checked' : '') + '> <span>' + esc(c.label) + '</span></label>').join('');
    renderPwVerdict();
  }

  function renderPwVerdict() {
    const r = Engine.passwordReview(state.pw, state.model ? state.model.platform : '');
    const box = $('pwVerdict');
    if (!r) { box.className = 'verdict'; box.innerHTML = ''; return; }
    box.className = 'verdict ' + r.check.status;
    box.innerHTML = '<b>' + (r.check.status === 'pass' ? 'Sufficient' : 'Not sufficient') + '</b>' + esc(r.check.value.replace(/^(Strong|Not strong) enough: /, '').replace(/ \(checked by hand\)$/, '')) +
      (r.rec ? '<br>The report will recommend: ' + esc(r.rec.title.charAt(0).toLowerCase() + r.rec.title.slice(1)) + '.' : '');
  }

  // --------------------------------------------------------- report

  // The report's content from the form, the same way the combined report reads saved work.
  function collectInput() {
    return Engine.reportInput(state.model, workData(), { previous: state.previous });
  }

  // The preview's scroll bar always shows (a browser on a Mac would fade it away until it is
  // scrolled): a grey track with a darker handle. Only in the preview; the saved report is as made.
  const PREVIEW_SCROLL_CSS = '<style>::-webkit-scrollbar{width:14px;height:14px}' +
    '::-webkit-scrollbar-track{background:#E4E7EC;border-radius:7px;border:3px solid transparent;background-clip:content-box}' +
    '::-webkit-scrollbar-thumb{min-height:28px;background:#707A8A;border-radius:7px;border:3px solid transparent;background-clip:content-box}' +
    '::-webkit-scrollbar-thumb:hover{background-color:#535C6B}::-webkit-scrollbar-corner{background:transparent}</style>';

  function showHtml(html, keepScroll) {
    lastHtml = html;
    const frame = $('frame');
    const y = keepScroll && frame.contentWindow && frame.contentWindow.scrollY;
    frame.onload = () => { if (y) frame.contentWindow.scrollTo(0, y); };
    frame.srcdoc = html.indexOf('</head>') >= 0 ? html.replace('</head>', PREVIEW_SCROLL_CSS + '</head>') : PREVIEW_SCROLL_CSS + html;
    $('preview').classList.add('ready');
  }

  function update(now) {
    if (!state.model) return;
    clearTimeout(timer);
    const run = () => {
      const keep = !combined;
      setCombined(null);
      const input = collectInput();
      showHtml(Render.renderReport(input.model, input), keep);
      autosave();
    };
    if (now) run(); else timer = setTimeout(run, 250);
  }

  function reportFileName(ext) {
    const date = $('reportDate').value || Engine.localDay(new Date());
    if (combined) return ('Check-Up Report - ' + combined.owner + ' - all computers - ' + Engine.localDay(new Date())).replace(/[\\/:*?"<>|]+/g, '-') + ext;
    const input = collectInput();
    const who = input.meta.client || input.meta.deviceNickname || state.model.device.name;
    return ('Check-Up Report - ' + who + ' - ' + date).replace(/[\\/:*?"<>|]+/g, '-') + ext;
  }

  function copyText(text, btn) {
    const old = btn.textContent;
    const done = () => { btn.textContent = 'Copied'; setTimeout(() => { btn.textContent = old; }, 1500); };
    const fallback = () => {
      const ta = document.createElement('textarea');
      ta.value = text;
      ta.style.position = 'fixed';
      ta.style.opacity = '0';
      document.body.appendChild(ta);
      ta.select();
      let ok = false;
      try { ok = document.execCommand('copy'); } catch (e) { ok = false; }
      ta.remove();
      if (ok) done(); else alert('Select the text and copy it with Ctrl+C (Cmd+C on a Mac).');
    };
    if (navigator.clipboard && window.isSecureContext) navigator.clipboard.writeText(text).then(done, fallback); else fallback();
  }

  function download(name, text, type) {
    const blob = new Blob([text], { type });
    const a = document.createElement('a');
    a.href = URL.createObjectURL(blob);
    a.download = name;
    document.body.appendChild(a);
    a.click();
    setTimeout(() => { URL.revokeObjectURL(a.href); a.remove(); }, 1000);
  }

  // ------------------------------------------------------- save/open

  function workData() {
    const fields = {};
    ['client', 'nickname', 'tech', 'contact', 'reportDate', 'otherWork', 'note'].forEach((id) => { fields[id] = $(id).value; });
    ['optTips', 'optAppendix', 'optSerial', 'optNext', 'optSince'].forEach((id) => { fields[id] = $(id).checked; });
    return {
      kind: 'checkup-work', version: 1, savedAt: new Date().toISOString(), caseId: state.caseId,
      seen: Engine.visitAnswers(state.pre, state.post),
      pre: state.pre, post: state.post, preName: state.preName, postName: state.postName, updates: state.updates,
      fields, changeSel: state.changeSel, taskSel: state.taskSel, recSel: state.recSel, recPri: state.recPri, custom: state.custom, pw: state.pw
    };
  }

  function restoreWork(w) {
    state.pre = w.pre || null;
    state.post = w.post || null;
    state.preName = w.preName || '';
    state.postName = w.postName || '';
    state.caseId = w.caseId || null;
    state.isSample = false;
    state.updates = w.updates && typeof w.updates === 'object' ? w.updates : null;
    state.scans = [state.pre, state.post].filter(Boolean);
    state.previous = null;
    applyWork(w);
    afterLoad();
    renderSaved();
  }

  // Ticks, priorities, your own recommendations and the text fields (not the assessment files).
  function applyWork(w) {
    state.changeSel = w.changeSel || {};
    state.taskSel = w.taskSel || {};
    state.recSel = w.recSel || {};
    state.recPri = w.recPri || {};
    state.custom = Array.isArray(w.custom) ? w.custom : [];
    state.pw = cleanPw(w.pw);
    renderPw();
    const f = Engine.savedFields(w, Engine.visitAnswers(state.pre, state.post));
    ['client', 'nickname', 'reportDate', 'otherWork', 'note'].forEach((id) => { if (f[id] != null) $(id).value = f[id]; });
    ['tech', 'contact'].forEach((id) => { if (f[id]) $(id).value = f[id]; }); // blank keeps your usual name
    ['optTips', 'optAppendix', 'optSerial', 'optNext', 'optSince'].forEach((id) => { if (f[id] != null) $(id).checked = !!f[id]; });
    renderTasks();
  }

  // Your edits are kept in this browser for each check-up, so closing the page loses nothing.
  function workKey() {
    if (state.isSample) return null;
    if (state.caseId) return 'checkup.work.' + state.caseId;
    const s = state.pre || state.post;
    if (!s || !s.device) return null;
    return 'checkup.work.' + (s.device.key || s.device.serial || s.device.computerName || '') + '|' + (s.collectedAt || '');
  }

  function autosave() {
    const k = workKey();
    if (!k) return;
    const w = workData();
    delete w.pre;
    delete w.post;
    delete w.updates;
    try { localStorage.setItem(k, JSON.stringify(w)); } catch (e) { /* storage full or turned off */ }
  }

  function restoreAutosave() {
    const k = workKey();
    if (!k) return false;
    let w = null;
    try { w = JSON.parse(localStorage.getItem(k) || 'null'); } catch (e) { w = null; }
    if (!w) return false;
    applyWork(w);
    return true;
  }

  // ------------------------------------------------- saved check-ups

  // Pages opened from a file can't list folders or read files directly, but they can load
  // scripts next to them. Each run of Start Check-Up writes Check-Ups/index.js (the list)
  // and Check-Ups/<computer>/<visit>/checkup-data.js (that visit's files).
  function loadScript(src) {
    return new Promise((resolve, reject) => {
      const el = document.createElement('script');
      el.charset = 'utf-8';
      el.src = src;
      el.onload = () => { el.parentNode.removeChild(el); resolve(); };
      el.onerror = () => { el.parentNode.removeChild(el); reject(new Error('Could not load ' + src)); };
      document.body.appendChild(el);
    });
  }

  function casePath(id) { return 'Check-Ups/' + String(id).split('/').map(encodeURIComponent).join('/') + '/checkup-data.js'; }

  let savedIndex = [];

  function loadIndex() {
    window.CHECKUP_INDEX = undefined;
    return loadScript('Check-Ups/index.js')
      .then(() => { savedIndex = Array.isArray(window.CHECKUP_INDEX) ? window.CHECKUP_INDEX : []; }, () => { savedIndex = []; })
      .then(renderSaved);
  }

  // Saved check-ups by computer (newest visit first), newest computer first.
  function computerGroups() {
    const groups = {};
    savedIndex.forEach((v) => {
      if (!v || !v.id) return;
      const k = v.key || String(v.id).split('/')[0];
      (groups[k] = groups[k] || []).push(v);
    });
    const latestOf = (list) => list.reduce((m, v) => { const d = v.after || v.before || ''; return d > m ? d : m; }, '');
    return Object.keys(groups).map((k) => {
      const list = groups[k].slice().sort((a, b) => String(b.id).localeCompare(String(a.id)));
      return { key: k, list, top: list[0], latest: latestOf(list) };
    }).sort((a, b) => b.latest.localeCompare(a.latest));
  }
  const ownerKey = (v) => String((v && v.owner) || '').trim().toLowerCase();

  function renderSaved() {
    const box = $('saved');
    const filter = $('savedFilter');
    if (!savedIndex.length) {
      filter.style.display = 'none';
      box.innerHTML = '<div class="empty-note">No check-ups saved on this stick yet. Run <b>Start Check-Up</b> on a computer to add one.</div>';
      return;
    }
    filter.style.display = savedIndex.length > 4 ? '' : 'none';
    const q = filter.value.trim().toLowerCase();
    const comps = computerGroups().filter(({ top }) => {
      const title = top.nickname || top.name || String(top.id).split('/')[0];
      return !q || [title, top.name, top.owner, top.model].join(' ').toLowerCase().indexOf(q) >= 0;
    });
    const pcHtml = ({ list, top }) => {
      const title = top.nickname || top.name || String(top.id).split('/')[0];
      const sub = [top.owner, top.model, top.os].filter(Boolean).join(' · ');
      return '<div class="pc"><div class="pc-name">' + esc(title) + '</div>' + (sub ? '<div class="pc-sub">' + esc(sub) + '</div>' : '') +
        list.map((v) => '<div class="visit' + (v.id === state.caseId ? ' current' : '') + '"><span>' +
          esc(Engine.fmtDay(v.before || v.after) || String(v.id).split('/')[1]) +
          (v.before ? ' <span class="tag ok">before</span>' : '') +
          (v.after ? ' <span class="tag ok">after</span>' : ' <span class="tag">no after yet</span>') +
          (v.scans > 2 ? ' <span class="tag">' + esc(String(v.scans)) + ' scans</span>' : '') +
          '</span><button type="button" data-case="' + esc(v.id) + '">Open</button></div>').join('') + '</div>';
    };
    // Computers of the same owner sit together, under one "Report for all" button.
    const owners = [];
    const byOwner = {};
    comps.forEach((c) => {
      const o = ownerKey(c.top);
      if (!byOwner[o]) { byOwner[o] = []; owners.push(o); }
      byOwner[o].push(c);
    });
    const html = owners.map((o) => {
      const cs = byOwner[o];
      if (!o || cs.length < 2) return cs.map(pcHtml).join('');
      return '<div class="owner"><div class="owner-head"><span><b>' + esc(String(cs[0].top.owner).trim()) + '</b> · ' + cs.length + ' computers</span>' +
        '<button type="button" data-owner="' + esc(o) + '">Report for all ' + cs.length + '</button></div>' + cs.map(pcHtml).join('') + '</div>';
    }).join('');
    box.innerHTML = html || '<div class="empty-note">No matches.</div>';
  }

  // ------------------------------------------------- report for several computers

  let combined = null; // { owner, count } while the preview shows one person's computers together

  function setCombined(c) {
    combined = c;
    $('preview').classList.toggle('combined', !!c);
    $('combinedNote').classList.toggle('on', !!c);
    $('combinedText').textContent = c ? 'Report for all of ' + c.owner + "'s computers (" + c.count + '). Print or download it with the buttons above.' + (c.missed ? ' Could not open: ' + c.missed + '.' : '') : '';
  }

  // Each computer's newest visit, with the choices saved for it in this browser (or the defaults).
  async function openOwnerReport(o) {
    const comps = computerGroups().filter((c) => ownerKey(c.top) === o);
    if (!comps.length) return;
    const tech = $('tech').value.trim();
    const contact = $('contact').value.trim();
    const items = [];
    const missed = [];
    for (const c of comps) {
      const id = c.top.id;
      try {
        window.CHECKUP_CASE = undefined;
        await loadScript(casePath(id));
        const cs = window.CHECKUP_CASE;
        if (!cs || (!cs.before && !cs.after)) throw new Error('no assessment files');
        const model = cs.before ? Engine.analyze(cs.before, cs.after, { updates: cs.updates }) : Engine.analyze(cs.after, null, { updates: cs.updates });
        let work = null;
        try { work = JSON.parse(localStorage.getItem('checkup.work.' + id) || 'null'); } catch (e) { work = null; }
        const latest = cs.after || cs.before;
        const prevSnap = c.list[1] ? await lastScanOf(c.list[1].id) : null;
        const input = Engine.reportInput(model, work, { tech, contact, reportDate: Engine.localDay(latest.collectedAt), previous: prevSnap ? { snapshot: prevSnap } : null });
        items.push({ model: input.model, input });
      } catch (e) {
        missed.push(c.top.nickname || c.top.name || String(id).split('/')[0]);
      }
    }
    if (!items.length) { alert('Could not open those check-ups.'); return; }
    clearTimeout(timer);
    const owner = String(comps[0].top.owner).trim();
    const meta = { client: owner, technician: tech, contact, reportDate: Engine.localDay(new Date()) };
    showHtml(Render.renderCombined(items, meta), false);
    setCombined({ owner, count: items.length, missed: missed.join(', '), inputs: items.map((i) => i.input), meta });
    ['btnPrint', 'btnDownload', 'btnEmail'].forEach((id) => { $(id).disabled = false; });
  }

  function prefillFromVisit() {
    const a = Engine.visitAnswers(state.pre, state.post);
    Object.keys(a).forEach((id) => { if (!$(id).value) $(id).value = a[id]; });
  }

  function openCase(id) {
    window.CHECKUP_CASE = undefined;
    return loadScript(casePath(id)).then(() => {
      const c = window.CHECKUP_CASE;
      if (!c || (!c.before && !c.after)) throw new Error('It has no assessment files.');
      resetSelections();
      ['client', 'nickname', 'otherWork', 'note', 'reportDate'].forEach((fid) => { $(fid).value = ''; });
      state.caseId = id;
      state.isSample = false;
      state.pre = c.before || null;
      state.post = c.after || null;
      state.updates = c.updates && typeof c.updates === 'object' ? c.updates : null;
      state.preName = c.before ? 'before.json' : '';
      state.postName = c.after ? 'after.json' : '';
      state.scans = [c.before].concat(Array.isArray(c.rechecks) ? c.rechecks : [], [c.after]).filter((x) => x && typeof x === 'object');
      state.previous = null;
      prefillFromVisit();
      restoreAutosave();
      renderTasks();
      afterLoad();
      renderSaved();
      try { history.replaceState(null, '', '#case=' + encodeURIComponent(id)); } catch (e) { /* some browsers refuse this for files */ }
      return loadPrevious(id).then(() => { if (state.previous && state.caseId === id) { renderScans(); update(true); } });
    }).catch((e) => { alert('Could not open that check-up. ' + e.message); });
  }

  // The last scan of this computer's visit before this one, to show what slipped in between.
  async function loadPrevious(id) {
    state.previous = null;
    const keyOf = (v) => v.key || String(v.id).split('/')[0];
    const when = (v) => String(v.after || v.before || '');
    const me = savedIndex.find((v) => v && v.id === id);
    if (!me) return;
    const mine = String(me.before || me.after || '');
    const older = savedIndex.filter((v) => v && v.id !== id && keyOf(v) === keyOf(me) && when(v) && when(v) < mine)
      .sort((a, b) => when(b).localeCompare(when(a)))[0];
    if (!older) return;
    const snap = await lastScanOf(older.id);
    if (snap && state.caseId === id) state.previous = { snapshot: snap, id: older.id };
  }
  async function lastScanOf(id) {
    try {
      window.CHECKUP_CASE = undefined;
      await loadScript(casePath(id));
      const c = window.CHECKUP_CASE;
      const re = c && Array.isArray(c.rechecks) ? c.rechecks : [];
      return (c && (c.after || re[re.length - 1] || c.before)) || null;
    } catch (e) { return null; } // the earlier visit could not be read: the report leaves it out
  }

  // Scans of this visit: choose which two the report compares, and see what changed since the
  // scan before the latest (to catch anything missed) and since the last check-up.
  function scanLabel(s) {
    const i = state.scans.indexOf(s);
    const posts = state.scans.filter((x) => x.phase !== 'pre');
    const d = new Date(s.collectedAt || '');
    const when = isNaN(d.getTime()) ? '' : d.toLocaleDateString([], { month: 'short', day: 'numeric' }) + ', ' + d.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
    const k = posts.indexOf(s);
    const kind = s.phase === 'pre' || (k < 0 && i === 0) ? 'Before' : posts.length > 1 ? 'After ' + (k + 1) + (k === posts.length - 1 ? ' (latest)' : '') : 'After';
    return kind + (when ? ', ' + when : '');
  }
  function cmpHtml(title, sub, d, worseLabel) {
    if (!d) return '';
    const items = (rows) => '<ul><li>' + rows.map((r) => esc(r.title) + (r.now ? ': ' + esc(r.now) : '')).join('</li><li>') + '</li></ul>';
    let h = '<div class="cmp"><div class="cmp-h">' + esc(title) + '</div><div class="cmp-sub">' + esc(sub) + '</div>';
    if (d.fixed.length) h += '<div class="cmp-row ok"><b>Fixed (' + d.fixed.length + '):</b> ' + esc(d.fixed.map((r) => r.title).join(', ')) + '</div>';
    if (d.worse.length) h += '<div class="cmp-row bad"><b>' + esc(worseLabel) + ' (' + d.worse.length + '):</b>' + items(d.worse) + '</div>';
    if (d.added.length) h += '<div class="cmp-row"><b>Programs added:</b> ' + esc(d.added.join(', ')) + '</div>';
    if (d.removed.length) h += '<div class="cmp-row"><b>Programs removed:</b> ' + esc(d.removed.join(', ')) + '</div>';
    return h;
  }
  function renderScans() {
    const box = $('scanBox');
    const scans = state.scans;
    let h = '';
    if (scans.length > 2) {
      const opts = (sel) => scans.map((s, i) => '<option value="' + i + '"' + (s === sel ? ' selected' : '') + '>' + esc(scanLabel(s)) + '</option>').join('');
      h += '<div class="scan-sel">This visit has ' + scans.length + ' scans. The report compares <select id="scanFrom" aria-label="First scan">' + opts(state.pre) +
        '</select> with <select id="scanTo" aria-label="Second scan">' + opts(state.post) + '</select></div>';
    }
    if (scans.length > 1) {
      const a = scans[scans.length - 2];
      const b = scans[scans.length - 1];
      const d = Engine.scanDiff(a, b);
      if (d) {
        h += cmpHtml('Latest scan compared with the one before', scanLabel(a) + ' to ' + scanLabel(b), d, 'New problems');
        const left = d.left.concat(d.worse);
        h += left.length ? '<div class="cmp-row left"><b>Still needs attention (' + left.length + '):</b><ul><li>' + left.map((r) => esc(r.title) + ': ' + esc(r.now)).join('</li><li>') + '</li></ul></div></div>'
          : '<div class="cmp-row ok"><b>Nothing left that needs attention.</b></div></div>';
      }
    }
    if (state.previous && scans[0]) {
      const d = Engine.scanDiff(state.previous.snapshot, scans[0]);
      if (d && d.sameComputer) {
        h += cmpHtml('Since the last check-up', 'End of the visit on ' + Engine.fmtDay(d.from) + ' to the start of this one' + ($('optSince').checked ? '. Shown in the report.' : '.'), d, 'Slipped since then');
        if (!d.worse.length) h += '<div class="cmp-row ok"><b>Nothing slipped since then.</b></div>';
        h += '</div>';
      }
    }
    box.innerHTML = h;
    const pick = () => {
      let i = Number($('scanFrom').value);
      let j = Number($('scanTo').value);
      if (i === j) return;
      if (i > j) { const k = i; i = j; j = k; }
      state.pre = scans[i];
      state.post = scans[j];
      state.preName = scanLabel(scans[i]);
      state.postName = scanLabel(scans[j]);
      afterLoad();
    };
    if ($('scanFrom')) { $('scanFrom').addEventListener('change', pick); $('scanTo').addEventListener('change', pick); }
  }

  function caseFromHash() {
    const m = /(?:^#|&)case=([^&]+)/.exec(location.hash || '');
    if (!m) return null;
    try { return decodeURIComponent(m[1]); } catch (e) { return null; }
  }

  function resetSelections() {
    state.changeSel = {};
    state.taskSel = {};
    state.recSel = {};
    state.recPri = {};
    state.custom = [];
    state.pw = freshPw();
    renderPw();
  }

  // ----------------------------------------------------------- wiring

  function init() {
    setupDrop('dropPre', 'pre');
    setupDrop('dropPost', 'post');
    renderTasks();
    renderPw();
    $('kbNote').textContent = 'The kit\'s list of support dates was last updated on ' + Engine.fmtDay(window.CheckupKB.dataDate + 'T12:00:00') + '.';

    ['tech', 'contact'].forEach((id) => {
      try { $(id).value = localStorage.getItem('checkup.' + id) || ''; } catch (e) { /* storage off */ }
      $(id).addEventListener('input', () => { try { localStorage.setItem('checkup.' + id, $(id).value); } catch (e) { /* storage off */ } });
    });

    // Edits are saved at once (and when the page closes), not only when the preview refreshes.
    window.addEventListener('pagehide', autosave);
    document.querySelector('.panel').addEventListener('input', () => { autosave(); update(false); });
    document.querySelector('.panel').addEventListener('change', (e) => {
      const t = e.target;
      if (t.dataset.change) state.changeSel[t.dataset.change] = t.checked;
      else if (t.dataset.task) state.taskSel[t.dataset.task] = t.checked;
      else if (t.dataset.rec) state.recSel[t.dataset.rec] = t.checked;
      else if (t.dataset.pri) state.recPri[t.dataset.pri] = t.value;
      else if (t.dataset.custom) state.custom[+t.dataset.custom].on = t.checked;
      else if (t.dataset.pw) { state.pw.crit[t.dataset.pw] = t.checked; renderPwVerdict(); }
      else if (t.id === 'pwOn') { state.pw.checked = t.checked; renderPw(); }
      else if (t.id === 'pwChanged') { state.pw.changed = t.checked; renderPwVerdict(); }
      else if (t.id === 'optSince') renderScans();
      autosave();
      update(false);
    });
    $('customRecs').addEventListener('click', (e) => {
      const i = e.target.dataset && e.target.dataset.del;
      if (i == null) return;
      state.custom.splice(+i, 1);
      renderCustom();
      update(true);
    });
    $('crAdd').addEventListener('click', () => {
      const title = $('crTitle').value.trim();
      if (!title) { $('crTitle').focus(); return; }
      state.custom.push({ title, body: $('crBody').value.trim(), priority: $('crPri').value, on: true });
      $('crTitle').value = '';
      $('crBody').value = '';
      renderCustom();
      update(true);
    });

    document.querySelectorAll('[data-sample]').forEach((a) => a.addEventListener('click', (e) => {
      e.preventDefault();
      const s = window.CHECKUP_SAMPLES && window.CHECKUP_SAMPLES[a.dataset.sample];
      if (!s) { alert('Sample data not found (samples.js).'); return; }
      resetSelections();
      state.caseId = null;
      state.isSample = true;
      state.pre = JSON.parse(JSON.stringify(s.pre));
      state.post = JSON.parse(JSON.stringify(s.post));
      state.updates = s.updates ? JSON.parse(JSON.stringify(s.updates)) : null;
      state.preName = 'sample-' + a.dataset.sample + '-pre.json';
      state.postName = 'sample-' + a.dataset.sample + '-post.json';
      state.scans = [state.pre, state.post];
      state.previous = null;
      $('client').value = s.meta.client || '';
      $('nickname').value = s.meta.deviceNickname || '';
      $('otherWork').value = (s.meta.otherWork || []).join('\n');
      $('note').value = s.meta.note || '';
      $('reportDate').value = '';
      (s.meta.tasks || []).forEach((i) => { state.taskSel[i] = true; });
      state.pw = cleanPw(s.meta.password);
      renderPw();
      renderTasks();
      afterLoad();
      renderSaved();
    }));

    $('savedFilter').addEventListener('input', renderSaved);
    $('saved').addEventListener('click', (e) => {
      const t = e.target && e.target.getAttribute ? e.target : null;
      if (!t) return;
      if (t.getAttribute('data-case')) openCase(t.getAttribute('data-case'));
      else if (t.getAttribute('data-owner') != null) openOwnerReport(t.getAttribute('data-owner'));
    });
    $('combinedBack').addEventListener('click', () => {
      setCombined(null);
      if (state.model) update(true);
      else { $('preview').classList.remove('ready'); ['btnPrint', 'btnDownload', 'btnEmail'].forEach((id) => { $(id).disabled = true; }); }
    });
    window.addEventListener('hashchange', () => { const id = caseFromHash(); if (id && id !== state.caseId) openCase(id); });
    loadIndex().then(() => { const id = caseFromHash(); if (id) openCase(id); });

    $('btnPrint').addEventListener('click', () => {
      if (!combined) update(true);
      const frame = $('frame');
      const go = () => {
        const old = document.title;
        document.title = reportFileName('');
        try { frame.contentWindow.focus(); frame.contentWindow.print(); } catch (err) {
          const w = window.open('', '_blank');
          if (w) { w.document.write(lastHtml); w.document.close(); w.focus(); w.print(); }
        }
        setTimeout(() => { document.title = old; }, 1000);
      };
      if (frame.contentDocument && frame.contentDocument.readyState === 'complete') setTimeout(go, 150);
      else frame.addEventListener('load', () => setTimeout(go, 150), { once: true });
    });
    $('btnDownload').addEventListener('click', () => { if (!combined) update(true); download(reportFileName('.html'), lastHtml, 'text/html'); });
    // A short message to send with the PDF, from the same content as the report.
    $('btnEmail').addEventListener('click', () => {
      const mail = combined ? Engine.emailText(combined.inputs, combined.meta) : Engine.emailText([collectInput()]);
      $('emailSubject').value = mail.subject;
      $('emailBody').value = mail.body;
      $('emailBox').hidden = false;
      $('emailBody').focus();
      $('emailBody').setSelectionRange(0, 0);
      $('emailBody').scrollTop = 0;
    });
    const closeEmail = () => { $('emailBox').hidden = true; $('btnEmail').focus(); };
    $('emailClose').addEventListener('click', closeEmail);
    $('emailBox').addEventListener('click', (e) => {
      if (e.target === $('emailBox')) { closeEmail(); return; }
      const id = e.target.getAttribute && e.target.getAttribute('data-copy');
      if (id) copyText($(id).value, e.target);
    });
    document.addEventListener('keydown', (e) => { if (e.key === 'Escape' && !$('emailBox').hidden) closeEmail(); });
    $('btnSave').addEventListener('click', () => {
      const who = $('client').value.trim() || (state.model && state.model.device.computerName) || 'computer';
      download(('Check-Up Work - ' + who + ' - ' + Engine.localDay(new Date())).replace(/[\\/:*?"<>|]+/g, '-') + '.json', JSON.stringify(workData(), null, 2), 'application/json');
    });
    $('fileWork').addEventListener('change', async (e) => {
      const f = e.target.files[0];
      e.target.value = '';
      if (!f) return;
      try {
        const parsed = parseSnapshot(await readFile(f), f.name);
        if (parsed.work) restoreWork(parsed.work);
        else { const snap = parsed.snapshot; const slot = snap.phase === 'post' ? 'post' : 'pre'; state[slot] = snap; state[slot + 'Name'] = f.name; state.caseId = null; state.isSample = false; state.updates = null; afterLoad(); }
      } catch (err) { alert(err.message); }
    });
  }

  init();
}());
