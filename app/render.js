/*
 * Computer Check-Up Kit - report renderer.
 *
 * renderReport(model, input) -> a complete, self-contained HTML document
 * (inline CSS, no scripts) that prints cleanly to PDF and can be emailed.
 * `model` comes from CheckupEngine.analyze(); `input` holds what the
 * technician chose in the Report Builder.
 */
(function (root, factory) {
  if (typeof module === 'object' && module.exports) module.exports = factory();
  else root.CheckupRender = factory();
}(typeof self !== 'undefined' ? self : this, function () {
  'use strict';

  function esc(v) {
    return String(v == null ? '' : v)
      .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;').replace(/'/g, '&#39;');
  }
  function para(text) {
    return String(text || '').split(/\n{2,}/).map((p) => p.trim()).filter(Boolean)
      .map((p) => '<p>' + esc(p).replace(/\n/g, '<br>') + '</p>').join('');
  }

  const PILL = {
    pass: ['Good', '&#10003;'],
    warn: ['Attention', '!'],
    fail: ['Problem', '&#10005;'],
    info: ['Note', 'i'],
    unknown: ['Not checked', '?']
  };
  const PRIORITY = [
    ['urgent', 'Important', 'Do these soon. They affect safety or could lead to lost files.'],
    ['soon', 'Recommended', 'Worth doing in the next few weeks.'],
    ['optional', 'Optional', 'Nice to have.']
  ];

  function pill(c) {
    if (!c) return '<span class="na">&ndash;</span>';
    const p = PILL[c.status] || PILL.unknown;
    return '<span class="pill ' + esc(c.status) + '"><b>' + p[1] + '</b> ' + p[0] + '</span>' +
      (c.value ? '<span class="val">' + esc(c.value) + '</span>' : '');
  }

  function gradeClass(g) {
    return g === 'A' || g === 'B' ? 'good' : g === 'C' ? 'ok' : 'bad';
  }

  function scoreBlock(label, s) {
    if (!s || s.pct == null) return '';
    return '<div class="score"><div class="grade ' + gradeClass(s.grade) + '">' + esc(s.grade) + '</div>' +
      '<div><div class="score-label">' + esc(label) + '</div><div class="score-pct">' + s.pct + '%</div></div></div>';
  }

  function tips(platform) {
    const mac = platform === 'macos';
    return [
      'Use a password manager (' + (mac ? 'iCloud Keychain / Apple Passwords' : 'the one built into your browser') + ', or Bitwarden) so every website gets its own strong password.',
      'Turn on two-step verification for your email, ' + (mac ? 'Apple ID' : 'Microsoft account') + ' and bank.',
      'Microsoft, Apple, your bank and the police will never phone you or show a pop-up asking you to call a number or install a program. Hang up or close the page, and call me instead.',
      'Restart the computer about once a week so updates can finish installing.',
      'Be careful with links and attachments in email and texts, even from people you know. When in doubt, ask.',
      'Keep your backup going: if it is a drive, leave it plugged in or connect it every week.'
    ];
  }

  function row(label, value) {
    if (value == null || value === '' || (Array.isArray(value) && !value.length)) return '';
    return '<div class="kv"><dt>' + esc(label) + '</dt><dd>' + (Array.isArray(value) ? value.map(esc).join('<br>') : esc(value)) + '</dd></div>';
  }

  function appendix(model, opts) {
    const d = model.device;
    const disk = d.disk || {};
    const gb = (x) => (x == null || x === '' ? '' : (x >= 100 ? Math.round(x) : Math.round(x * 10) / 10) + ' GB');
    const bat = d.battery;
    const browsers = d.browsers.map((b) => b.short + ' ' + b.version + (b.esr ? ' ESR' : '') + ' - ' + (b.state === 'ok' ? 'OK' + (b.note ? ' (' + b.note + ')' : '') : b.note || 'out of date'));
    const accounts = d.accounts.map((a) => a.name + (a.admin ? ' (administrator)' : ' (standard)'));
    const rp = d.restorePoints;
    const notes = [];
    if (d.elevated === false && model.platform === 'windows') notes.push('Some checks were skipped because the assessment ran without administrator rights.');
    if (d.errors && d.errors.length) notes.push(d.errors.length + ' check(s) could not run on this computer.');
    return '<section class="appendix"><h2>Computer details</h2><div class="grid">' +
      '<dl><h3>Computer</h3>' +
        row('Model', d.name) + row('Model ID', d.modelId) + (opts.serial ? row('Serial number', d.serial) : '') +
        row('Computer name', d.computerName) + row('Processor', d.cpu) + row('Memory', d.ram) +
        row('Type', d.chassis ? d.chassis.charAt(0).toUpperCase() + d.chassis.slice(1) : '') + row('Firmware', d.firmware) +
        row('Activation Lock', d.activationLock ? d.activationLock.replace(/^activation_lock_/, '') : '') +
      '</dl>' +
      '<dl><h3>System</h3>' +
        row('Operating system', d.os) + row('Build', d.osBuild) + row('Installed', d.osInstalled) + row('Last restart', d.lastBoot) +
        row('Support', model.os.supportText) +
      '</dl>' +
      '<dl><h3>Storage</h3>' +
        row('Drive', disk.name) + row('Type', disk.type) + row('Capacity', gb(disk.sizeGB)) + row('Free space', gb(disk.freeGB)) + row('Health', disk.health) +
      '</dl>' +
      (bat ? '<dl><h3>Battery</h3>' + row('Capacity', bat.pct != null ? bat.pct + '% of original' : '') + row('Charge cycles', bat.cycles != null ? String(bat.cycles) : '') + row('Condition', bat.condition) + '</dl>' : '') +
      '<dl><h3>Software</h3>' +
        row('Web browsers', browsers) + row('Programs installed', d.appCount ? String(d.appCount) : '') +
        row('Startup items', d.startupCount ? String(d.startupCount) : '') + row('Remote-control apps', d.remoteTools.length ? d.remoteTools : 'None found') +
        (rp ? row('Restore points', rp.count + (rp.latest ? ', latest ' + rp.latest.slice(0, 10) : '')) : '') +
      '</dl>' +
      '<dl><h3>User accounts</h3>' + row('Accounts', accounts) + '</dl>' +
      '</div>' + (notes.length ? '<p class="small">' + notes.map(esc).join(' ') + '</p>' : '') + '</section>';
  }

  // 2026-12-13 -> December 13, 2026 (other text is left as is).
  function longDate(v) {
    const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(v || ''));
    if (!m) return String(v || '');
    const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
    return months[+m[2] - 1] + ' ' + (+m[3]) + ', ' + m[1];
  }

  function renderReport(model, input) {
    input = input || {};
    const meta = input.meta || {};
    const opts = Object.assign({ tips: true, appendix: true, serial: true }, input.options || {});
    const d = model.device;
    const hasPost = !!model.post;
    const title = meta.deviceNickname || d.name;
    const date = longDate(meta.reportDate || '');
    const actions = (input.actions || []).filter(Boolean);
    const recs = input.recs || [];

    const preIssues = (model.checksPre || []).filter((c) => c.status === 'warn' || c.status === 'fail');
    const post = {};
    (model.checksPost || []).forEach((c) => { post[c.id] = c; });
    const fixed = hasPost ? preIssues.filter((c) => post[c.id] && post[c.id].status === 'pass').length : 0;
    const remaining = (model.checksPost || model.checksPre || []).filter((c) => c.status === 'warn' || c.status === 'fail').length;
    const sup = model.os.support.state;
    const supClass = sup === 'yes' ? 'good' : sup === 'no' ? 'bad' : 'ok';

    let html = '<!DOCTYPE html><html lang="en"><head><meta charset="utf-8">' +
      '<meta name="viewport" content="width=device-width, initial-scale=1">' +
      '<title>' + esc('Computer Check-Up Report' + (meta.client ? ' - ' + meta.client : '') + (date ? ' - ' + date : '')) + '</title>' +
      '<style>' + CSS + '</style></head><body><main class="page">';

    html += '<header class="hero"><div class="eyebrow">Computer Check-Up Report</div>' +
      '<h1>' + esc(title) + '</h1>' +
      '<div class="sub">' + esc(meta.deviceNickname ? d.name + ' · ' : '') + esc(d.os) + '</div>' +
      '<dl class="meta">' +
        (meta.client ? '<div><dt>Prepared for</dt><dd>' + esc(meta.client) + '</dd></div>' : '') +
        (meta.technician ? '<div><dt>Prepared by</dt><dd>' + esc(meta.technician) + (meta.contact ? '<br><span class="muted">' + esc(meta.contact) + '</span>' : '') + '</dd></div>' : '') +
        (date ? '<div><dt>Date</dt><dd>' + esc(date) + '</dd></div>' : '') +
      '</dl></header>';

    html += '<section class="glance">' +
      (hasPost && model.scorePre ? '<div class="card scores">' + scoreBlock('Before', model.scorePre) + '<div class="arrow">&rarr;</div>' + scoreBlock('After', model.scorePost) + '</div>'
        : '<div class="card scores">' + scoreBlock('Check-up score', model.scorePost || model.scorePre) + '</div>') +
      (hasPost ? '<div class="card stat"><div class="big good-t">' + fixed + '</div><div>' + (fixed === 1 ? 'issue' : 'issues') + ' fixed</div></div>' : '') +
      '<div class="card stat"><div class="big ' + (remaining ? 'warn-t' : 'good-t') + '">' + remaining + '</div><div>' + (remaining === 1 ? 'item needs' : 'items need') + ' attention</div></div>' +
      '<div class="card stat wide"><div class="label">System</div><div class="os">' + esc(model.os.label) + '</div>' +
        '<span class="badge ' + supClass + '">' + esc(model.os.supportText.charAt(0).toUpperCase() + model.os.supportText.slice(1)) + '</span></div>' +
      '</section>';

    html += '<section><h2>Summary</h2>' + para(input.summary || model.summary) +
      (meta.note ? '<blockquote><div class="q-label">A note' + (meta.technician ? ' from ' + esc(meta.technician) : '') + '</div>' + para(meta.note) + '</blockquote>' : '') + '</section>';

    if (actions.length) {
      html += '<section><h2>What I did</h2><ul class="done">' + actions.map((a) => '<li>' + esc(a) + '</li>').join('') + '</ul></section>';
    }

    html += '<section><h2>Check results</h2><table class="checks"><thead><tr><th class="c1">Check</th>' +
      (hasPost && model.pre ? '<th>Before</th><th>After</th>' : '<th>Result</th>') + '</tr></thead><tbody>';
    model.areas.forEach((area) => {
      const rows = model.rows.filter((r) => r.area === area.id);
      if (!rows.length) return;
      html += '<tr class="area"><td colspan="' + (hasPost && model.pre ? 3 : 2) + '">' + esc(area.label) + '</td></tr>';
      rows.forEach((r) => {
        html += '<tr><td class="c1">' + esc(r.title) + '</td>' +
          (hasPost && model.pre ? '<td>' + pill(r.pre) + '</td><td>' + pill(r.post) + '</td>' : '<td>' + pill(r.post || r.pre) + '</td>') + '</tr>';
      });
    });
    html += '</tbody></table><p class="legend">' + Object.keys(PILL).map((k) => '<span class="pill ' + k + '"><b>' + PILL[k][1] + '</b> ' + PILL[k][0] + '</span>').join(' ') + '</p></section>';

    if (recs.length) {
      html += '<section><h2>Recommendations</h2>';
      PRIORITY.forEach(([key, label, hint]) => {
        const group = recs.filter((r) => r.priority === key);
        if (!group.length) return;
        html += '<div class="rec-group"><h3 class="rg ' + key + '">' + esc(label) + ' <span class="hint">' + esc(hint) + '</span></h3>';
        group.forEach((r) => {
          html += '<article class="rec ' + key + '"><h4>' + esc(r.title) + '</h4>' + para(r.body) +
            (r.steps && r.steps.length ? '<ul>' + r.steps.map((s) => '<li>' + esc(s) + '</li>').join('') + '</ul>' : '') + '</article>';
        });
        html += '</div>';
      });
      html += '</section>';
    }

    if (opts.tips) {
      html += '<section class="tips"><h2>Staying safe</h2><ul>' + tips(model.platform).map((t) => '<li>' + esc(t) + '</li>').join('') + '</ul></section>';
    }
    if (opts.appendix) html += appendix(model, opts);

    html += '<footer>Prepared with the Computer Check-Up Kit' + (date ? ' on ' + esc(date) : '') + '. Support dates as of ' + esc(longDate(model.kbDate)) + '. ' +
      'This is a friendly, best-effort review, not a warranty or professional guarantee.</footer>';
    html += '</main></body></html>';
    return html;
  }

  const CSS = [
    ':root{--ink:#0f172a;--muted:#64748b;--line:#e2e8f0;--soft:#f8fafc;--accent:#0f766e;--accent-soft:#ccfbf1;}',
    '*{box-sizing:border-box}',
    'html{-webkit-print-color-adjust:exact;print-color-adjust:exact}',
    'body{margin:0;background:#eef2f6;color:var(--ink);font:15px/1.5 -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,Helvetica,Arial,sans-serif}',
    '.page{max-width:860px;margin:24px auto;background:#fff;padding:40px 48px;border-radius:14px;box-shadow:0 4px 24px rgba(15,23,42,.08)}',
    '.hero{border-bottom:3px solid var(--accent);padding-bottom:18px;margin-bottom:22px}',
    '.eyebrow{text-transform:uppercase;letter-spacing:.12em;font-size:12px;font-weight:700;color:var(--accent)}',
    'h1{font-size:30px;line-height:1.15;margin:6px 0 4px}',
    '.sub{color:var(--muted);font-size:15px}',
    '.meta{display:flex;flex-wrap:wrap;gap:8px 36px;margin:16px 0 0}',
    '.meta dt{font-size:11px;text-transform:uppercase;letter-spacing:.08em;color:var(--muted)}',
    '.meta dd{margin:2px 0 0;font-weight:600}',
    '.muted{color:var(--muted);font-weight:400}',
    '.glance{display:grid;grid-template-columns:auto auto auto 1fr;gap:12px;margin-bottom:8px}',
    '.card{border:1px solid var(--line);border-radius:12px;padding:12px 16px;background:var(--soft);display:flex;align-items:center;gap:12px}',
    '.card.stat{flex-direction:column;align-items:flex-start;gap:0;justify-content:center;font-size:13px;color:var(--muted)}',
    '.card.wide .os{font-weight:700;color:var(--ink);font-size:15px;margin:2px 0 6px}',
    '.label{font-size:11px;text-transform:uppercase;letter-spacing:.08em}',
    '.big{font-size:30px;font-weight:800;line-height:1.1}',
    '.good-t{color:#15803d}.warn-t{color:#b45309}',
    '.score{display:flex;align-items:center;gap:10px}',
    '.grade{width:46px;height:46px;border-radius:50%;display:flex;align-items:center;justify-content:center;font-size:22px;font-weight:800;color:#fff}',
    '.grade.good{background:#16a34a}.grade.ok{background:#d97706}.grade.bad{background:#dc2626}',
    '.score-label{font-size:11px;text-transform:uppercase;letter-spacing:.08em;color:var(--muted)}',
    '.score-pct{font-size:18px;font-weight:700}',
    '.arrow{font-size:22px;color:var(--muted)}',
    '.badge{display:inline-block;font-size:12px;font-weight:600;padding:2px 10px;border-radius:999px}',
    '.badge.good{background:#dcfce7;color:#166534}.badge.ok{background:#fef3c7;color:#92400e}.badge.bad{background:#fee2e2;color:#991b1b}',
    'section{margin-top:26px}',
    'h2{font-size:19px;margin:0 0 10px;padding-bottom:6px;border-bottom:1px solid var(--line)}',
    'p{margin:0 0 10px}',
    'blockquote{margin:12px 0 0;padding:12px 16px;background:var(--accent-soft);border-left:4px solid var(--accent);border-radius:8px}',
    '.q-label{font-size:12px;font-weight:700;color:var(--accent);text-transform:uppercase;letter-spacing:.06em;margin-bottom:4px}',
    'blockquote p:last-child{margin:0}',
    'ul.done{list-style:none;padding:0;margin:0}',
    'ul.done li{position:relative;padding:5px 0 5px 28px;border-bottom:1px dashed var(--line)}',
    'ul.done li:before{content:"\\2713";position:absolute;left:4px;top:5px;color:#16a34a;font-weight:800}',
    'table.checks{width:100%;border-collapse:collapse;font-size:13.5px}',
    'table.checks th{text-align:left;font-size:11px;text-transform:uppercase;letter-spacing:.08em;color:var(--muted);padding:6px 8px;border-bottom:2px solid var(--line)}',
    'table.checks td{padding:7px 8px;border-bottom:1px solid var(--line);vertical-align:top}',
    'table.checks td.c1{font-weight:600;width:30%}',
    'table.checks tr.area td{background:var(--soft);font-weight:700;color:var(--accent);font-size:12px;text-transform:uppercase;letter-spacing:.08em;padding-top:10px}',
    'table.checks tr{break-inside:avoid;page-break-inside:avoid}',
    '.pill{display:inline-block;font-size:11.5px;font-weight:700;padding:1px 8px;border-radius:999px;white-space:nowrap}',
    '.pill b{display:inline-block;width:1em;text-align:center}',
    '.pill.pass{background:#dcfce7;color:#166534}.pill.warn{background:#fef3c7;color:#92400e}.pill.fail{background:#fee2e2;color:#991b1b}',
    '.pill.info{background:#e0e7ff;color:#3730a3}.pill.unknown{background:#f1f5f9;color:#64748b}',
    '.val{display:block;color:#334155;margin-top:3px;font-size:12.5px}',
    '.na{color:var(--muted)}',
    '.legend{margin-top:8px;font-size:12px;color:var(--muted)}',
    '.legend .pill{margin-right:4px}',
    '.rec-group{margin-bottom:8px}',
    'h3.rg{font-size:14px;text-transform:uppercase;letter-spacing:.08em;margin:16px 0 8px}',
    'h3.rg.urgent{color:#b91c1c}h3.rg.soon{color:#b45309}h3.rg.optional{color:#475569}',
    '.hint{font-weight:400;text-transform:none;letter-spacing:0;color:var(--muted);font-size:13px;margin-left:6px}',
    '.rec{border:1px solid var(--line);border-left:5px solid #94a3b8;border-radius:10px;padding:12px 16px;margin-bottom:10px;break-inside:avoid;page-break-inside:avoid}',
    '.rec.urgent{border-left-color:#dc2626}.rec.soon{border-left-color:#d97706}',
    '.rec h4{margin:0 0 6px;font-size:15.5px}',
    '.rec ul{margin:4px 0 0;padding-left:20px}.rec li{margin:3px 0}',
    '.rec p:last-child{margin-bottom:0}',
    '.tips ul{margin:0;padding-left:20px}.tips li{margin:5px 0}',
    '.appendix .grid{display:grid;grid-template-columns:1fr 1fr;gap:6px 28px}',
    '.appendix dl{margin:0 0 12px;break-inside:avoid;page-break-inside:avoid}',
    '.appendix h3{font-size:13px;text-transform:uppercase;letter-spacing:.08em;color:var(--accent);margin:4px 0 6px}',
    '.kv{display:grid;grid-template-columns:130px 1fr;gap:8px;font-size:13px;padding:3px 0;border-bottom:1px dotted var(--line)}',
    '.kv dt{color:var(--muted)}.kv dd{margin:0;word-break:break-word}',
    '.small{font-size:12px;color:var(--muted)}',
    'footer{margin-top:30px;padding-top:12px;border-top:1px solid var(--line);font-size:11.5px;color:var(--muted)}',
    '@media (max-width:700px){.page{padding:22px 18px;margin:0;border-radius:0}.glance{grid-template-columns:1fr 1fr}.appendix .grid{grid-template-columns:1fr}table.checks td.c1{width:auto}}',
    '@page{margin:14mm 12mm}',
    '@media print{body{background:#fff;font-size:12.5px}.page{box-shadow:none;margin:0;padding:0;max-width:none;border-radius:0}h2{break-after:avoid;page-break-after:avoid}.glance{grid-template-columns:auto auto auto 1fr}}'
  ].join('\n');

  return { renderReport, esc };
}));
