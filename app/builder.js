/* Computer Check-Up Kit - Report Builder UI. Everything runs locally in the browser. */
(function () {
  'use strict';
  const Engine = window.CheckupEngine;
  const Render = window.CheckupRender;
  const $ = (id) => document.getElementById(id);
  const esc = Render.esc;

  const TASKS = window.CheckupKB.commonTasks;
  const PRI_LABEL = { urgent: 'Important', soon: 'Recommended', optional: 'Optional' };

  const state = {
    pre: null, post: null, preName: '', postName: '',
    model: null,
    changeSel: {}, taskSel: {}, recSel: {}, recPri: {}, custom: []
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
    try { data = JSON.parse(text.replace(/^﻿/, '')); } catch (e) { throw new Error(name + ' is not a valid assessment file (could not read it as JSON).'); }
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
      el.querySelector('.dz-body').innerHTML = 'Drop the <b>' + slot + '</b> file here, or click to choose';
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
      b.addEventListener('click', (e) => { e.preventDefault(); e.stopPropagation(); state[slot] = null; state[slot + 'Name'] = ''; afterLoad(); });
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
      ['btnPrint', 'btnDownload', 'btnSave'].forEach((id) => { $(id).disabled = true; });
      $('changes').innerHTML = '<div class="empty-note">Load both a before and an after file to list changes automatically.</div>';
      $('recs').innerHTML = '<div class="empty-note">Recommendations appear once a file is loaded.</div>';
      $('warnings').innerHTML = '';
      return;
    }
    state.model = Engine.analyze(state.pre, state.post);
    const latest = state.post || state.pre;
    if (!$('reportDate').value && latest.collectedAt) $('reportDate').value = latest.collectedAt.slice(0, 10);
    $('warnings').innerHTML = state.model.warnings.map((w) => '<div class="warn-box">' + esc(w) + '</div>').join('');
    renderChanges();
    renderRecs();
    ['btnPrint', 'btnDownload', 'btnSave'].forEach((id) => { $(id).disabled = false; });
    update(true);
  }

  function renderChanges() {
    const ch = state.model.changes;
    if (!state.pre || !state.post) {
      $('changes').innerHTML = '<div class="empty-note">Load both a before and an after file to list changes automatically.</div>';
      return;
    }
    if (!ch.length) { $('changes').innerHTML = '<div class="empty-note">No differences found between the two files.</div>'; return; }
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

  // --------------------------------------------------------- report

  function fmtLongDate(v) {
    if (!v) return '';
    const d = new Date(v + 'T12:00:00');
    if (isNaN(d)) return v;
    return d.toLocaleDateString('en-US', { year: 'numeric', month: 'long', day: 'numeric' });
  }

  function collectInput() {
    const m = state.model;
    const meta = {
      client: $('client').value.trim(),
      deviceNickname: $('nickname').value.trim(),
      technician: $('tech').value.trim(),
      contact: $('contact').value.trim(),
      reportDate: fmtLongDate($('reportDate').value),
      note: $('note').value.trim()
    };
    const actions = [];
    m.changes.forEach((c) => { if (state.changeSel[c.id]) actions.push(c.text); });
    TASKS.forEach((t, i) => { if (state.taskSel[i]) actions.push(t); });
    $('otherWork').value.split(/\r?\n/).map((s) => s.trim()).filter(Boolean).forEach((s) => actions.push(s));
    const recs = m.recs.filter((r) => state.recSel[r.id]).map((r) => Object.assign({}, r, { priority: state.recPri[r.id] || r.priority }));
    state.custom.filter((r) => r.on !== false).forEach((r) => recs.push({ id: 'custom', priority: r.priority, title: r.title, body: r.body, steps: [] }));
    const summary = Engine.summaryText(Object.assign({}, m, { meta, recs: recs.length ? recs : m.recs }));
    return {
      meta, actions, recs, summary,
      options: { tips: $('optTips').checked, appendix: $('optAppendix').checked, serial: $('optSerial').checked }
    };
  }

  function update(now) {
    if (!state.model) return;
    clearTimeout(timer);
    const run = () => {
      lastHtml = Render.renderReport(state.model, collectInput());
      const frame = $('frame');
      const y = frame.contentWindow && frame.contentWindow.scrollY;
      frame.onload = () => { if (y) frame.contentWindow.scrollTo(0, y); };
      frame.srcdoc = lastHtml;
      $('preview').classList.add('ready');
    };
    if (now) run(); else timer = setTimeout(run, 250);
  }

  function reportFileName(ext) {
    const input = collectInput();
    const who = input.meta.client || input.meta.deviceNickname || state.model.device.name;
    const date = $('reportDate').value || new Date().toISOString().slice(0, 10);
    return ('Check-Up Report - ' + who + ' - ' + date).replace(/[\\/:*?"<>|]+/g, '-') + ext;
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
    ['optTips', 'optAppendix', 'optSerial'].forEach((id) => { fields[id] = $(id).checked; });
    return {
      kind: 'checkup-work', version: 1, savedAt: new Date().toISOString(),
      pre: state.pre, post: state.post, preName: state.preName, postName: state.postName,
      fields, changeSel: state.changeSel, taskSel: state.taskSel, recSel: state.recSel, recPri: state.recPri, custom: state.custom
    };
  }

  function restoreWork(w) {
    state.pre = w.pre || null;
    state.post = w.post || null;
    state.preName = w.preName || '';
    state.postName = w.postName || '';
    state.changeSel = w.changeSel || {};
    state.taskSel = w.taskSel || {};
    state.recSel = w.recSel || {};
    state.recPri = w.recPri || {};
    state.custom = Array.isArray(w.custom) ? w.custom : [];
    const f = w.fields || {};
    ['client', 'nickname', 'tech', 'contact', 'reportDate', 'otherWork', 'note'].forEach((id) => { if (f[id] != null) $(id).value = f[id]; });
    ['optTips', 'optAppendix', 'optSerial'].forEach((id) => { if (f[id] != null) $(id).checked = !!f[id]; });
    renderTasks();
    afterLoad();
  }

  function resetSelections() {
    state.changeSel = {};
    state.taskSel = {};
    state.recSel = {};
    state.recPri = {};
    state.custom = [];
  }

  // ----------------------------------------------------------- wiring

  function init() {
    setupDrop('dropPre', 'pre');
    setupDrop('dropPost', 'post');
    renderTasks();
    $('kbNote').textContent = 'Support dates and limits are as of ' + window.CheckupKB.dataDate + ' (edit app/kb.js to update).';

    ['tech', 'contact'].forEach((id) => {
      try { $(id).value = localStorage.getItem('checkup.' + id) || ''; } catch (e) { /* storage off */ }
      $(id).addEventListener('change', () => { try { localStorage.setItem('checkup.' + id, $(id).value); } catch (e) { /* storage off */ } });
    });

    document.querySelector('.panel').addEventListener('input', () => update(false));
    document.querySelector('.panel').addEventListener('change', (e) => {
      const t = e.target;
      if (t.dataset.change) state.changeSel[t.dataset.change] = t.checked;
      else if (t.dataset.task) state.taskSel[t.dataset.task] = t.checked;
      else if (t.dataset.rec) state.recSel[t.dataset.rec] = t.checked;
      else if (t.dataset.pri) state.recPri[t.dataset.pri] = t.value;
      else if (t.dataset.custom) state.custom[+t.dataset.custom].on = t.checked;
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
      state.pre = JSON.parse(JSON.stringify(s.pre));
      state.post = JSON.parse(JSON.stringify(s.post));
      state.preName = 'sample-' + a.dataset.sample + '-pre.json';
      state.postName = 'sample-' + a.dataset.sample + '-post.json';
      $('client').value = s.meta.client || '';
      $('nickname').value = s.meta.deviceNickname || '';
      $('otherWork').value = (s.meta.otherWork || []).join('\n');
      $('note').value = s.meta.note || '';
      $('reportDate').value = '';
      (s.meta.tasks || []).forEach((i) => { state.taskSel[i] = true; });
      renderTasks();
      afterLoad();
    }));

    $('btnPrint').addEventListener('click', () => {
      update(true);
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
    $('btnDownload').addEventListener('click', () => { update(true); download(reportFileName('.html'), lastHtml, 'text/html'); });
    $('btnSave').addEventListener('click', () => {
      const who = $('client').value.trim() || (state.model && state.model.device.computerName) || 'computer';
      download(('Check-Up Work - ' + who + ' - ' + new Date().toISOString().slice(0, 10)).replace(/[\\/:*?"<>|]+/g, '-') + '.json', JSON.stringify(workData(), null, 2), 'application/json');
    });
    $('fileWork').addEventListener('change', async (e) => {
      const f = e.target.files[0];
      e.target.value = '';
      if (!f) return;
      try {
        const parsed = parseSnapshot(await readFile(f), f.name);
        if (parsed.work) restoreWork(parsed.work);
        else { const snap = parsed.snapshot; const slot = snap.phase === 'post' ? 'post' : 'pre'; state[slot] = snap; state[slot + 'Name'] = f.name; afterLoad(); }
      } catch (err) { alert(err.message); }
    });
  }

  init();
}());
