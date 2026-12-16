/*
 * Computer Check-Up Kit - report renderer.
 *
 * renderReport(model, input) -> a complete, self-contained HTML document (inline CSS and
 * SVG icons, no scripts) that prints cleanly to PDF and can be emailed.
 * renderCombined(items, meta) -> one document for several computers of the same person:
 * a cover page comparing them, then each computer's report. items: [{ model, input }].
 *
 * Written for people who are not computer-savvy, and for black-and-white printers: every
 * status has its own icon shape and a word, so nothing depends on color. Color is only a
 * help on screen.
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
  const cap = (s) => (s ? s.charAt(0).toUpperCase() + s.slice(1) : '');

  // Pictures from the computer (program icons, the Mac's own picture) are PNG data URIs made
  // by the collectors. Anything else is dropped.
  const PNG_RX = /^data:image\/png;base64,[A-Za-z0-9+/]+={0,2}$/;
  function img(src, cls) {
    return typeof src === 'string' && src.length < 40000 && PNG_RX.test(src) ? '<img class="' + cls + '" src="' + src + '" alt="">' : '';
  }

  // ------------------------------------------------------------------ icons
  // Line icons drawn in currentColor, so they print black.

  const LINE = ' fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"';
  const ICON = {
    windows: '<path fill="currentColor" d="M3 3h8.4v8.4H3zM12.6 3H21v8.4h-8.4zM3 12.6h8.4V21H3zM12.6 12.6H21V21h-8.4z"/>',
    apple: '<path fill="currentColor" d="M16.37 12.73c-.02-2.33 1.9-3.45 1.99-3.5-1.08-1.59-2.77-1.8-3.37-1.83-1.43-.15-2.8.84-3.53.84-.73 0-1.85-.82-3.04-.8-1.56.02-3 .91-3.81 2.31-1.63 2.82-.42 7 1.17 9.29.78 1.12 1.7 2.38 2.91 2.33 1.17-.05 1.61-.75 3.02-.75 1.41 0 1.81.75 3.04.73 1.26-.02 2.05-1.14 2.82-2.27.89-1.3 1.25-2.56 1.27-2.62-.03-.01-2.44-.94-2.47-3.73zM14.06 5.9c.64-.78 1.08-1.86.96-2.94-.93.04-2.05.62-2.72 1.4-.6.69-1.12 1.79-.98 2.85 1.04.08 2.1-.53 2.74-1.31z"/>',
    laptop: '<g' + LINE + '><rect x="4.5" y="5" width="15" height="10.5" rx="1.5"/><path d="M2 19h20"/></g>',
    desktop: '<g' + LINE + '><rect x="3" y="4" width="18" height="12" rx="1.5"/><path d="M9 20h6M12 16v4"/></g>',
    system: '<g' + LINE + '><path d="M20 11a8 8 0 0 0-14.6-4.5M4 3.5V7h3.5M4 13a8 8 0 0 0 14.6 4.5M20 20.5V17h-3.5"/></g>',
    security: '<g' + LINE + '><path d="M12 2.8 4.5 5.6v5.9c0 4.7 3.2 8.3 7.5 9.7 4.3-1.4 7.5-5 7.5-9.7V5.6z"/><path d="m8.8 12 2.3 2.3 4.2-4.6"/></g>',
    access: '<g' + LINE + '><rect x="5" y="10.5" width="14" height="10" rx="2"/><path d="M8 10.5V7.5a4 4 0 0 1 8 0v3M12 14.5V17"/></g>',
    software: '<g' + LINE + '><rect x="3.5" y="3.5" width="7" height="7" rx="1.8"/><rect x="13.5" y="3.5" width="7" height="7" rx="1.8"/><rect x="3.5" y="13.5" width="7" height="7" rx="1.8"/><rect x="13.5" y="13.5" width="7" height="7" rx="1.8"/></g>',
    health: '<g' + LINE + '><path d="M12 20.5s-8-4.7-8-10.6A4.4 4.4 0 0 1 12 7.3a4.4 4.4 0 0 1 8 2.6c0 5.9-8 10.6-8 10.6z"/><path d="M7 12h2.5l1.5-2.5 2 5 1.5-2.5H17"/></g>',
    backup: '<g' + LINE + '><path d="M7 19h10.5a4 4 0 0 0 .6-8A6 6 0 0 0 6.5 9.5 4.8 4.8 0 0 0 7 19z"/><path d="M12 16.5V11m-2.5 2.5L12 11l2.5 2.5"/></g>',
    app: '<g' + LINE + '><rect x="3.5" y="4.5" width="17" height="15" rx="2.5"/><path d="M3.5 9h17"/></g>',
    wrench: '<g' + LINE + '><path d="M14.7 6.3a4 4 0 0 0-5.3 5.3l-5.9 5.9a1.6 1.6 0 0 0 2.3 2.3l5.9-5.9a4 4 0 0 0 5.3-5.3l-2.5 2.5-2.3-.5-.5-2.3z"/></g>',
    clipboard: '<g' + LINE + '><rect x="5" y="4" width="14" height="17" rx="2"/><path d="M9 4V2.8h6V4M8.5 12.5l2.3 2.3 4.7-4.8"/></g>',
    list: '<g' + LINE + '><path d="M9.5 6H20M9.5 12H20M9.5 18H20"/><path d="M4.5 6h.01M4.5 12h.01M4.5 18h.01" stroke-width="3.2"/></g>',
    key: '<g' + LINE + '><circle cx="8" cy="15" r="4.5"/><path d="m11.2 11.8 8.3-8.3M16.5 6.5l2.5 2.5M14 9l2 2"/></g>',
    phone: '<g' + LINE + '><rect x="6.5" y="2.5" width="11" height="19" rx="2"/><path d="m9.5 12 1.8 1.8 3.4-3.6M11 18.5h2"/></g>',
    scam: '<g' + LINE + '><path d="M5 4h4l2 5-2.5 1.5a11 11 0 0 0 5 5L15 13l5 2v4a2 2 0 0 1-2 2A16 16 0 0 1 3 6a2 2 0 0 1 2-2z"/><path d="m15 3 6 6m0-6-6 6"/></g>',
    restart: '<g' + LINE + '><path d="M12 3v8"/><path d="M6.6 6.6a7.5 7.5 0 1 0 10.8 0"/></g>',
    mail: '<g' + LINE + '><rect x="3" y="5.5" width="18" height="13" rx="2"/><path d="m3.5 6.5 8.5 6.5 8.5-6.5"/></g>',
    bulb: '<g' + LINE + '><path d="M9 18h6M10 21h4M12 3a6 6 0 0 0-3.6 10.8c.7.6 1.1 1.3 1.1 2.2h5c0-.9.4-1.6 1.1-2.2A6 6 0 0 0 12 3z"/></g>',
    arrow: '<g' + LINE + '><path d="M4 12h15M14 6.5l5.5 5.5-5.5 5.5"/></g>',
    network: '<g' + LINE + '><path d="M2.5 9a14 14 0 0 1 19 0M5.5 12.3a9.5 9.5 0 0 1 13 0M8.6 15.5a5 5 0 0 1 6.8 0"/><circle cx="12" cy="19" r="1.2" fill="currentColor"/></g>',
    addon: '<g' + LINE + '><path d="M9.5 5.5a2.5 2.5 0 0 1 5 0V7h4v4h-1.5a2.5 2.5 0 0 0 0 5H18.5v3.5h-13V16H7a2.5 2.5 0 0 0 0-5H5.5V7h4z"/></g>',
    calendar: '<g' + LINE + '><rect x="3.5" y="5" width="17" height="15" rx="2"/><path d="M3.5 10h17M8 3v4M16 3v4"/></g>',
    update: '<g' + LINE + '><path d="M12 3.5v11M7.5 10 12 14.5l4.5-4.5"/><path d="M4 15.5v3a1.5 1.5 0 0 0 1.5 1.5h13a1.5 1.5 0 0 0 1.5-1.5v-3"/></g>'
  };
  const STATUS_ICON = {
    pass: '<circle cx="12" cy="12" r="10.5" fill="currentColor"/><path d="m7.2 12.4 3.2 3.2 6.4-6.6" fill="none" stroke="#fff" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/>',
    warn: '<path d="M12 2.8 22 20.5H2z" fill="#fff" stroke="currentColor" stroke-width="2.2" stroke-linejoin="round"/><path d="M12 9.2v5" stroke="currentColor" stroke-width="2.4" stroke-linecap="round"/><circle cx="12" cy="17.3" r="1.4" fill="currentColor"/>',
    fail: '<path d="M7.87 2.02h8.26l5.85 5.85v8.26l-5.85 5.85H7.87l-5.85-5.85V7.87z" fill="currentColor"/><path d="m8.6 8.6 6.8 6.8m0-6.8-6.8 6.8" stroke="#fff" stroke-width="2.6" stroke-linecap="round"/>',
    info: '<circle cx="12" cy="12" r="10" fill="#fff" stroke="currentColor" stroke-width="2"/><path d="M12 11v6" stroke="currentColor" stroke-width="2.4" stroke-linecap="round"/><circle cx="12" cy="7.5" r="1.4" fill="currentColor"/>',
    unknown: '<circle cx="12" cy="12" r="10" fill="#fff" stroke="currentColor" stroke-width="2" stroke-dasharray="3.2 2.6"/><path d="M9.4 9.4a2.7 2.7 0 1 1 3.8 2.5c-.8.4-1.2 1-1.2 1.8v.5" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"/><circle cx="12" cy="17.5" r="1.3" fill="currentColor"/>',
    urgent: '<path d="M7.87 2.02h8.26l5.85 5.85v8.26l-5.85 5.85H7.87l-5.85-5.85V7.87z" fill="currentColor"/><path d="M12 6.8v6.4" stroke="#fff" stroke-width="2.6" stroke-linecap="round"/><circle cx="12" cy="17" r="1.5" fill="#fff"/>'
  };
  function icon(name, cls) {
    const body = ICON[name] || STATUS_ICON[name];
    return body ? '<svg class="ic ' + (cls || '') + '" viewBox="0 0 24 24" aria-hidden="true">' + body + '</svg>' : '';
  }
  const STATUS_WORD = { pass: 'Good', warn: 'Needs attention', fail: 'Problem', info: 'Note', unknown: 'Not checked' };
  function status(st, word, cls) {
    const k = STATUS_WORD[st] ? st : 'unknown';
    return '<span class="st st-' + k + (cls ? ' ' + cls : '') + '">' + icon(k) + '<b>' + esc(word || STATUS_WORD[k]) + '</b></span>';
  }

  const AREA_ICON = { system: 'system', security: 'security', access: 'access', network: 'network', software: 'software', health: 'health', backup: 'backup' };
  const PRIORITY = [
    ['urgent', 'Important: do these first', 'They affect safety, or could lead to lost files.'],
    ['soon', 'Recommended', 'Worth doing in the next few weeks.'],
    ['optional', 'Nice to have', '']
  ];
  const PRI_ICON = { urgent: 'urgent', soon: 'warn', optional: 'bulb' };
  const SUPPORT_STATUS = { yes: 'pass', ending: 'warn', esu: 'warn', no: 'fail' };

  function osIcon(model, cls) { return icon(model.platform === 'macos' ? 'apple' : 'windows', cls); }
  function deviceIcon(model, cls) {
    const d = model.device;
    return img(d.image, 'devimg ' + (cls || '')) ||
      icon(d.chassis === 'laptop' || /macbook/i.test(d.name) ? 'laptop' : 'desktop', 'devic ' + (cls || ''));
  }
  function h2(iconName, text) { return '<h2>' + (iconName ? icon(iconName, 'h2ic') : '') + esc(text) + '</h2>'; }

  function tips(platform) {
    const mac = platform === 'macos';
    return [
      ['key', 'Use a password manager (' + (mac ? 'Apple Passwords / iCloud Keychain' : 'the one built into your web browser') + ', or Bitwarden) so every website gets its own strong password.'],
      ['phone', 'Turn on two-step verification for your email, ' + (mac ? 'Apple Account' : 'Microsoft account') + ' and bank.'],
      ['scam', 'Microsoft, Apple, your bank and the police will never phone you or show a pop-up asking you to call a number or install a program. Hang up or close the page, and call me instead.'],
      ['restart', 'Restart the computer about once a week so updates can finish installing.'],
      ['mail', 'Be careful with links and attachments in email and texts, even from people you know. When in doubt, ask.'],
      ['backup', 'Keep your backup going: if it is a drive, leave it plugged in or connect it every week.']
    ];
  }

  // 2026-12-13 -> December 13, 2026 (other text is left as is).
  function longDate(v) {
    const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(v || ''));
    if (!m) return String(v || '');
    const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
    return months[+m[2] - 1] + ' ' + (+m[3]) + ', ' + m[1];
  }

  // -------------------------------------------------------------- pieces

  // Counts for the summary: problems at the first check, how many were fixed, and what is left.
  function tally(model) {
    const two = !!(model.pre && model.post);
    const bad = (c) => c.status === 'warn' || c.status === 'fail';
    const first = (model.checksPre || []).filter(bad);
    const post = {};
    (model.checksPost || []).forEach((c) => { post[c.id] = c; });
    const fixed = two ? first.filter((c) => post[c.id] && (post[c.id].status === 'pass' || post[c.id].status === 'info')).length : 0;
    const now = (two ? model.checksPost : model.checksPre || model.checksPost || []).filter(bad);
    // The words agree with the grade: D or F is always "important problems", A or B never.
    const g = ((two ? model.scorePost : model.scorePre || model.scorePost) || {}).grade;
    const overall = g === 'D' || g === 'F' || (g !== 'A' && g !== 'B' && now.some((c) => c.status === 'fail')) ? 'fail' : now.length ? 'warn' : 'pass';
    return { two, found: first.length, fixed, left: now.length, overall };
  }
  function headline(t) {
    if (t.overall === 'pass') return t.two ? 'In good shape now' : 'In good shape';
    if (t.overall === 'warn') return 'In fair shape: a few things need attention';
    return t.two ? (t.fixed ? 'Better, but some important problems remain' : 'Some important problems remain') : 'Has some important problems';
  }
  function grade(label, s) {
    if (!s || s.pct == null) return '';
    return '<div class="grade"><div class="grade-ring">' + esc(s.grade) + '</div><div><div class="grade-label">' + esc(label) + '</div><div class="grade-pct">' + s.pct + ' out of 100</div></div></div>';
  }

  // What limits the score, in plain words.
  function heldDown(s) {
    const holds = (s && s.holds) || [];
    if (!holds.length) return '';
    const more = holds.length - 3;
    return '<p class="held"><b>Held down by:</b> ' + esc(holds.slice(0, 3).join('; ') + (more > 0 ? '; and ' + more + ' more' : '')) + '.</p>';
  }

  function shortVersion(model, input, t) {
    const meta = input.meta || {};
    const grades = t.two && model.scorePre && model.scorePost
      ? grade('At the first check', model.scorePre) + icon('arrow', 'grade-arrow') + grade('Now', model.scorePost)
      : grade('Check-up score', model.scorePost || model.scorePre);
    const counts = t.two
      ? '<li><b>' + t.found + '</b> ' + (t.found === 1 ? 'thing needed' : 'things needed') + ' attention at the first check</li><li><b>' + t.fixed + '</b> fixed</li><li><b>' + t.left + '</b> still ' + (t.left === 1 ? 'needs' : 'need') + ' attention</li>'
      : '<li><b>' + t.left + '</b> ' + (t.left === 1 ? 'thing needs' : 'things need') + ' attention</li>';
    return '<section class="short">' +
      '<div class="short-head st-' + t.overall + '">' + icon(t.overall, 'big') + '<div><div class="short-kicker">The short version</div><div class="short-title">' + esc(headline(t)) + '</div></div></div>' +
      para(input.summary || model.summary) +
      '<div class="short-row"><div class="grades">' + grades + '</div><ul class="counts">' + counts + '</ul></div>' +
      heldDown(model.scorePost || model.scorePre) +
      '<p class="grade-key">Scores: A (90 or more) is excellent, B is good, C is fair, D and F need work.</p>' +
      (input.next && (input.options || {}).next !== false ? '<p class="next">' + icon('calendar', 'mid') + '<span><b>Next check-up:</b> around ' + esc(input.next.label) + (input.next.soon ? ', a bit sooner than usual, to make sure the important steps are done' : '') + '.</span></p>' : '') +
      (meta.note ? '<blockquote><div class="q-label">A note' + (meta.technician ? ' from ' + esc(meta.technician) : '') + '</div>' + para(meta.note) + '</blockquote>' : '') +
      '</section>';
  }

  // "Is it up to date?": where the system was, where it is, how far this computer can go, and
  // what new computers run; then the two answers and the details.
  function upToDate(model) {
    const u = model.updates;
    if (!u) return '';
    const two = !!u.first;
    const kind = model.platform === 'macos' ? 'Macs' : 'PCs';
    const box = (title, name, st, word, note) => '<div class="ud-box">' +
      '<div class="ud-title">' + esc(title) + '</div><div class="ud-os">' + osIcon(model, 'osic') + '<span>' + esc(name) + '</span></div>' +
      status(st, word) + (note ? '<div class="ud-note">' + esc(note) + '</div>' : '') + '</div>';
    const supBox = (title, snap) => box(title, snap.label, SUPPORT_STATUS[snap.supportState] || 'unknown',
      ({ no: 'No security fixes', yes: 'Gets security fixes', ending: 'Fixes ending soon', esu: 'Extended fixes only' })[snap.supportState] || 'Support unknown', cap(snap.support));
    const c = u.ceiling;
    const boxes = [];
    if (two) boxes.push(supBox('At the first check (' + u.first.date + ')', u.first));
    boxes.push(supBox(two ? 'Now (' + u.now.date + ')' : 'Now', u.now));
    boxes.push(c ? box('The newest this computer can run', c.name, c.at ? 'pass' : 'warn', c.at ? 'Already on it' : 'Not on it yet', c.at ? '' : cap(c.support))
      : box('The newest this computer can run', 'Not known', 'unknown', 'Could not tell', ''));
    boxes.push(box('What new ' + kind + ' run', u.newest, u.modern === 'yes' ? 'pass' : u.modern === 'not-yet' ? 'warn' : u.modern === 'no' ? 'fail' : 'unknown',
      u.modern === 'yes' ? 'This computer has it' : u.modern === 'not-yet' ? 'Can have it after an upgrade' : u.modern === 'no' ? 'This computer can\'t run it' : 'Could not tell', ''));
    const track = '<div class="ud-track">' + boxes.join(icon('arrow', 'ud-arrow')) + '</div>';

    const furthestSt = u.furthest === 'yes' ? 'pass' : u.furthest === 'no' ? 'warn' : 'unknown';
    const ceilSt = c ? c.supportState : 'unknown';
    const modernSt = u.modern === 'yes' ? 'pass' : u.modern === 'not-yet' ? 'warn' : u.modern === 'no' ? (ceilSt === 'no' ? 'fail' : ceilSt === 'yes' ? 'info' : 'warn') : 'unknown';
    const answers = '<div class="answers">' +
      '<div class="answer st-' + furthestSt + '">' + icon(furthestSt, 'mid') + '<div><div class="q">Was everything updated as far as this computer allows?</div><div>' + esc(u.furthestText) + '</div></div></div>' +
      '<div class="answer st-' + modernSt + '">' + icon(modernSt, 'mid') + '<div><div class="q">Is that as up to date as a new computer?</div><div>' + esc(u.modernText) + '</div></div></div>' +
      '</div>';

    const pend = (n) => (n == null ? 'Not checked' : n === 0 ? 'None' : String(n));
    const row = (label, a, b, ic) => '<tr><td class="c1">' + (ic || '') + esc(label) + '</td>' + (two ? '<td>' + a + '</td>' : '') + '<td>' + b + '</td></tr>';
    const bState = (v, st, note) => {
      if (v == null) return st === 'removed' ? '<span class="muted">Removed</span>' : '<span class="muted">Not installed</span>';
      const ver = esc(String(v).split(' ')[0]);
      if (st === 'ok') return status('pass', 'Up to date') + '<span class="val">Version ' + ver + '</span>';
      if (st === 'update') return status('warn', 'Update available') + '<span class="val">Version ' + ver + (note ? ': ' + esc(note) : '') + '</span>';
      if (st === 'frozen') return status('fail', 'No more fixes') + '<span class="val">Version ' + ver + (note ? ': ' + esc(note) : '') + '</span>';
      return status('warn', 'Out of date') + '<span class="val">Version ' + ver + (note ? ': ' + esc(note) : '') + '</span>';
    };
    let rows = row('Updates waiting to install', esc(pend(two ? u.first.pending : null)), esc(pend(u.now.pending))) +
      row('Last system update installed', esc(two ? u.first.last || 'Unknown' : ''), esc(u.now.last || 'Unknown'));
    if (model.platform !== 'macos' && (u.now.restart || (two && u.first.restart))) rows += row('Restart needed to finish updates', two && u.first.restart ? 'Yes' : 'No', u.now.restart ? 'Yes' : 'No');
    u.browsers.forEach((b) => {
      rows += row(b.name, bState(b.before, b.beforeState, ''), bState(b.now, b.state, b.note), img(b.icon, 'appic sm') || icon('app', 'appic sm'));
    });
    const table = '<table class="grid ud-table"><thead><tr><th class="c1"></th>' + (two ? '<th>At the first check</th><th>Now</th>' : '<th>Now</th>') + '</tr></thead><tbody>' + rows + '</tbody></table>';
    return '<section>' + h2('system', 'Is it up to date?') + track + answers + table + '</section>';
  }

  function whatIDid(actions) {
    if (!actions.length) return '';
    return '<section>' + h2('wrench', 'What I did') + '<ul class="done">' + actions.map((a) => '<li>' + icon('pass', 'sm st-pass') + '<span>' + esc(a) + '</span></li>').join('') + '</ul></section>';
  }

  function change(pre, post) {
    if (!pre || !post) return '';
    const bad = (s) => s === 'warn' || s === 'fail';
    if (bad(pre.status) && post.status === 'pass') return '<span class="tag tag-fixed">Fixed</span>';
    if (pre.status === 'fail' && post.status === 'warn') return '<span class="tag">Better</span>';
    if (pre.status === 'pass' && bad(post.status)) return '<span class="tag">Got worse</span>';
    return '';
  }
  function cell(c) {
    if (!c) return '<span class="muted">&ndash;</span>';
    return status(c.status) + (c.value ? '<span class="val">' + esc(c.value) + '</span>' : '');
  }

  function legend() {
    return '<p class="legend"><b>How to read this:</b> ' + ['pass', 'warn', 'fail', 'info', 'unknown'].map((k) => status(k)).join(' ') + '</p>';
  }

  function whatIChecked(model) {
    const two = !!(model.pre && model.post);
    let html = '<section>' + h2('clipboard', 'What I checked') + legend() +
      '<table class="grid checks"><thead><tr><th class="c1">Check</th>' + (two ? '<th>At the first check</th><th>Now</th>' : '<th>Result</th>') + '</tr></thead><tbody>';
    model.areas.forEach((area) => {
      const rows = model.rows.filter((r) => r.area === area.id);
      if (!rows.length) return;
      html += '<tr class="area"><td colspan="' + (two ? 3 : 2) + '">' + icon(AREA_ICON[area.id] || 'clipboard', 'areaic') + esc(area.label) + '</td></tr>';
      rows.forEach((r) => {
        html += '<tr><td class="c1"><b>' + esc(r.title) + '</b>' + (r.help ? '<span class="help">' + esc(r.help) + '</span>' : '') + '</td>' +
          (two ? '<td>' + cell(r.pre) + '</td><td>' + cell(r.post) + change(r.pre, r.post) + '</td>' : '<td>' + cell(r.post || r.pre) + '</td>') + '</tr>';
      });
    });
    return html + '</tbody></table></section>';
  }

  const KIND = {
    pup: 'Unwanted', remote: 'Remote control', old: 'Outdated', unknown: 'Unknown maker'
  };
  const VERDICT = { remove: 'Remove it', ask: 'Ask about it', update: 'Update it' };
  const verdictWord = (x) => (x.kind === 'old' && x.verdict === 'remove' ? 'Remove or replace it' : VERDICT[x.verdict]);
  function programs(model) {
    const p = model.programs;
    if (!p) return '';
    const two = !!(model.pre && model.post);
    const ignored = (model.ignored || []).length ? '<p><b>Left as they are, by choice:</b> ' + esc(model.ignored.join(', ')) + '.</p>' : '';
    const intro = '<p>I looked through all ' + p.total + ' programs on this computer' + (p.addons != null ? ' and its web browser extensions' : '') + ' for ones that are unwanted, outdated, unusual or risky.</p>';
    if (!p.list.length) return '<section>' + h2('software', 'Programs to look at') + intro + '<p class="all-good st-pass">' + icon('pass', 'mid') + '<b>' + (ignored ? 'Nothing else looks unusual.' : 'None of them look unusual.') + '</b></p>' + ignored + '</section>';
    const order = { removed: 0, updated: 1, off: 1, still: 2, new: 3, now: 2 };
    const list = p.list.slice().sort((a, b) => (order[a.state] - order[b.state]));
    const card = (x) => {
      const kind = x.kind === 'flag' ? (x.verdict === 'remove' ? 'Questionable' : 'Unusual') : x.kind === 'addon' ? 'Extension in ' + x.where : KIND[x.kind] || '';
      const done = x.state === 'removed' || x.state === 'updated' || x.state === 'off';
      const state = done ? status('pass', x.state === 'removed' ? 'Removed' : x.state === 'off' ? 'Turned off' : 'Updated')
        : x.state === 'still' ? status(x.verdict === 'ask' ? 'info' : 'warn', 'Still on the computer: ' + verdictWord(x).toLowerCase())
          : x.state === 'new' ? status('warn', 'New since the first check: ' + verdictWord(x).toLowerCase())
            : status(x.verdict === 'ask' ? 'info' : 'warn', verdictWord(x));
      return '<div class="prog' + (done ? ' done' : '') + '">' + (img(x.icon, 'appic') || icon(x.kind === 'addon' ? 'addon' : 'app', 'appic')) +
        '<div class="prog-body"><div class="prog-name">' + esc(x.name) + (x.version && x.name.indexOf(x.version) < 0 ? ' <span class="muted">' + esc(x.version) + '</span>' : '') + '</div>' +
        '<div class="prog-kind">' + esc(kind) + ': ' + esc(x.why) + '.</div>' + state + '</div></div>';
    };
    const removed = list.filter((x) => x.state === 'removed' || x.state === 'updated' || x.state === 'off').length;
    const summary = two ? '<p>' + (removed ? removed + ' of the ' + list.length + ' I flagged ' + (removed === 1 ? 'was' : 'were') + ' removed, updated or turned off.' : 'I flagged ' + list.length + '.') + '</p>' : '';
    return '<section>' + h2('software', 'Programs to look at') + intro + summary + '<div class="progs">' + list.map(card).join('') + '</div>' + ignored + '</section>';
  }

  // "Updates and clean-up": what the update step did with each program (removed, updated, or
  // why not), then each system step, from model.updateLog. Every text in it came from a file on
  // the stick, so all of it is escaped here.
  const STEP_ICON = { winget: 'wrench', 'restore-point': 'backup', office: 'app', 'windows-updates': 'windows', drivers: 'wrench', win11: 'windows', 'macos-updates': 'apple', 'app-store': 'app' };
  // [status, word, detail HTML (already escaped)]
  function programResult(p) {
    const msg = esc(p.message || '');
    const first = p.message ? 'The first try did not work: ' + msg : '';
    const restart = /restart/i.test(p.message || '');
    if (p.action === 'update') {
      const ver = p.version && p.available ? esc(p.version) + ' &rarr; ' + esc(p.available) : p.available ? 'Version ' + esc(p.available) : '';
      if (p.result === 'done') return ['pass', 'Updated', ver + (restart ? (ver ? ' ' : '') + '(needs a restart)' : '')];
      if (p.result === 'not-needed') return ['pass', 'Already up to date', p.version ? 'Version ' + esc(p.version) : ''];
      return p.resolved ? ['pass', 'Updated later', first] : ['warn', 'Could not update', msg];
    }
    if (p.result === 'done') return ['pass', 'Removed', restart ? 'Needs a restart to finish' : ''];
    if (p.result === 'not-needed') return ['pass', 'Already removed', ''];
    return p.resolved ? ['pass', 'Removed later', first] : ['warn', 'Could not remove', msg];
  }
  function stepResult(st) {
    const msg = esc(String(st.message || '').replace(/^bypassed\s*[-:]\s*/i, ''));
    if (st.state === 'done') return ['pass', st.noop ? 'Nothing needed' : 'Done', msg];
    if (st.state === 'started') return ['info', 'Started', msg];
    if (st.state === 'attention') return ['warn', 'Needs a second look', msg];
    return ['fail', 'Did not work', msg];
  }
  function updateLog(model) {
    const u = model.updateLog;
    if (!u || (!u.programs.length && !u.steps.length)) return '';
    const rank = (p) => (p.result === 'failed' && !p.resolved ? 3 : p.result === 'not-needed' ? 2 : p.action === 'remove' ? 0 : 1);
    const progs = u.programs.map((p, i) => [p, i]).sort((a, b) => rank(a[0]) - rank(b[0]) || a[1] - b[1]).map((x) => x[0]);
    const row = (ic, name, help, r) => '<tr><td class="c1">' + ic + '<b>' + esc(name) + '</b>' + (help ? '<span class="help">' + esc(help) + '</span>' : '') + '</td>' +
      '<td>' + status(r[0], r[1]) + (r[2] ? '<span class="val">' + r[2] + '</span>' : '') + '</td></tr>';
    let rows = '';
    if (progs.length) {
      rows += '<tr class="area"><td colspan="2">' + icon('software', 'areaic') + 'Programs</td></tr>' +
        progs.map((p) => row(img(p.icon, 'appic sm') || icon('app', 'appic sm'), p.name, '', programResult(p))).join('');
    }
    if (u.steps.length) {
      rows += '<tr class="area"><td colspan="2">' + icon('system', 'areaic') + 'System</td></tr>' +
        u.steps.map((st) => row(icon(STEP_ICON[st.key] || 'app', 'appic sm'), st.label, st.help, stepResult(st))).join('');
    }
    const updated = u.programs.some((p) => p.action === 'update') || u.steps.some((st) => st.key !== 'restore-point');
    const removed = u.programs.some((p) => p.action === 'remove');
    const what = updated && removed ? 'I updated the computer and removed programs' : updated ? 'I updated the computer' : removed ? 'I removed programs' : 'I used the update tool';
    const when = u.date ? ' on ' + u.date + (u.lastDate && u.lastDate !== u.date ? ' and ' + u.lastDate : '') : '';
    const intro = '<p>' + esc(what + ' with the Check-Up Kit' + when + (u.runs > 1 ? ', in ' + u.runs + ' rounds' : '') + '. This is what happened with each one.') + '</p>';
    const restart = u.restartPending ? '<p class="next">' + icon('restart', 'mid') + '<span><b>A restart is still needed</b> to finish installing the updates.</span></p>' : '';
    return '<section>' + h2('update', 'Updates and clean-up') + intro + restart + '<table class="grid upd"><tbody>' + rows + '</tbody></table></section>';
  }

  function recommendations(recs) {
    if (!recs.length) return '';
    let html = '<section>' + h2('list', 'Recommendations') + '<p>What to do next, most important first.</p>';
    let n = 0;
    PRIORITY.forEach(([key, label, hint]) => {
      const group = recs.filter((r) => r.priority === key);
      if (!group.length) return;
      html += '<div class="rec-group"><h3 class="rg pri-' + key + '">' + icon(PRI_ICON[key], 'mid') + '<span>' + esc(label) + (hint ? ' <span class="hint">' + esc(hint) + '</span>' : '') + '</span></h3>';
      group.forEach((r) => {
        n += 1;
        html += '<article class="rec pri-' + key + '"><h4><span class="num">' + n + '</span>' + esc(r.title) + '</h4>' + para(r.body) +
          (r.steps && r.steps.length ? '<ol>' + r.steps.map((s) => '<li>' + esc(s) + '</li>').join('') + '</ol>' : '') + '</article>';
      });
      html += '</div>';
    });
    return html + '</section>';
  }

  function stayingSafe(platform) {
    return '<section class="tips">' + h2('security', 'Staying safe') + '<ul>' + tips(platform).map(([ic, t]) => '<li>' + icon(ic, 'tipic') + '<span>' + esc(t) + '</span></li>').join('') + '</ul></section>';
  }

  function kv(label, value) {
    if (value == null || value === '' || (Array.isArray(value) && !value.length)) return '';
    return '<div class="kv"><dt>' + esc(label) + '</dt><dd>' + (Array.isArray(value) ? value.map(esc).join('<br>') : esc(value)) + '</dd></div>';
  }
  function appendix(model, opts) {
    const d = model.device;
    const disk = d.disk || {};
    const gb = (x) => (x == null || x === '' ? '' : (x >= 100 ? Math.round(x) : Math.round(x * 10) / 10) + ' GB');
    const bat = d.battery;
    const accounts = d.accounts.map((a) => a.name + (a.admin ? ' (administrator)' : ' (standard)'));
    const rp = d.restorePoints;
    const net = d.network;
    const w = (net && net.wifi) || {};
    // Every browser extension, grouped by browser (and account): "Chrome: Grammarly, Honey (turned off)".
    const exts = d.extensions;
    const extGroups = [];
    (exts || []).forEach((e) => {
      let g = extGroups.find((x) => x.where === e.where);
      if (!g) { g = { where: e.where, names: [] }; extGroups.push(g); }
      g.names.push(e.name + (e.off ? ' (turned off)' : ''));
    });
    const notes = [];
    if (d.elevated === false && model.platform === 'windows') notes.push('Some checks were skipped because the assessment ran without administrator rights.');
    if (d.errors && d.errors.length) notes.push(d.errors.length + ' check(s) could not run on this computer.');
    return '<section class="appendix">' + h2(d.chassis === 'laptop' || /macbook/i.test(d.name) ? 'laptop' : 'desktop', 'Computer details') + '<div class="cols">' +
      '<dl><h3>Computer</h3>' +
        kv('Model', d.name) + kv('Model ID', d.modelId) + (opts.serial ? kv('Serial number', d.serial) : '') +
        kv('Computer name', d.computerName) + kv('Processor', d.cpu) + kv('Memory', d.ram) +
        kv('Type', cap(d.chassis)) + kv('Firmware', d.firmware) +
        kv('Activation Lock', d.activationLock ? d.activationLock.replace(/^activation_lock_/, '') : '') +
      '</dl>' +
      '<dl><h3>System</h3>' +
        kv('Operating system', d.os) + kv('Build', d.osBuild) + kv('Installed', d.osInstalled) + kv('Last restart', d.lastBoot) +
        kv('Support', cap(model.os.supportText)) +
      '</dl>' +
      '<dl><h3>Storage</h3>' +
        kv('Drive', disk.name) + kv('Type', disk.type) + kv('Capacity', gb(disk.sizeGB)) + kv('Free space', gb(disk.freeGB) + (disk.freeGB != null && disk.sizeGB ? ' (' + Math.round((disk.freeGB / disk.sizeGB) * 100) + '%)' : '')) + kv('Health', disk.health) +
      '</dl>' +
      (bat ? '<dl><h3>Battery</h3>' + kv('Capacity', bat.pct != null ? bat.pct + '% of original' : '') + kv('Charge cycles', bat.cycles != null ? String(bat.cycles) : '') + kv('Condition', bat.condition) + '</dl>' : '') +
      '<dl><h3>Software</h3>' +
        kv('Programs installed', d.appCount ? String(d.appCount) : '') +
        kv('Startup items', d.startupCount ? String(d.startupCount) : '') +
        (exts ? kv('Browser extensions', String(exts.length)) : '') +
        (rp ? kv('Restore points', rp.count + (rp.latest ? ', latest ' + (rp.latestDay || String(rp.latest).slice(0, 10)) : '')) : '') +
      '</dl>' +
      '<dl><h3>User accounts</h3>' + kv('Accounts', accounts) + '</dl>' +
      (net ? '<dl><h3>Network</h3>' + kv('Connected by', net.active) + kv('Wi-Fi name', w.ssid) + kv('Wi-Fi type', [w.phy, w.band, w.channel ? 'channel ' + w.channel : ''].filter(Boolean).join(', ')) +
        kv('Wi-Fi signal', net.signal ? net.signal.amount : '') + kv('Wi-Fi speed', w.rateMbps ? w.rateMbps + ' Mbps' : '') + kv('DNS servers', net.dns ? net.dns.servers : []) + '</dl>' : '') +
      '</div>' +
      (extGroups.length ? '<dl class="exts"><h3>Browser extensions</h3>' + extGroups.map((g) => kv(g.where, g.names.join(', '))).join('') + '</dl>' : '') + (notes.length ? '<p class="small">' + notes.map(esc).join(' ') + '</p>' : '') + '</section>';
  }

  function header(model, meta, date) {
    const d = model.device;
    const title = meta.deviceNickname || d.name;
    return '<header class="hero"><div class="hero-pic">' + deviceIcon(model) + '</div><div class="hero-main">' +
      '<div class="eyebrow">' + osIcon(model, 'eyeic') + 'Computer Check-Up Report</div>' +
      '<h1>' + esc(title) + '</h1>' +
      '<div class="sub">' + esc(meta.deviceNickname ? d.name + ' · ' : '') + esc(d.os) + '</div>' +
      '<dl class="meta">' +
        (meta.client ? '<div><dt>Prepared for</dt><dd>' + esc(meta.client) + '</dd></div>' : '') +
        (meta.technician ? '<div><dt>Prepared by</dt><dd>' + esc(meta.technician) + (meta.contact ? '<br><span class="muted">' + esc(meta.contact) + '</span>' : '') + '</dd></div>' : '') +
        (date ? '<div><dt>Date</dt><dd>' + esc(date) + '</dd></div>' : '') +
      '</dl></div></header>';
  }

  function footer(model, date) {
    return '<footer>Prepared with the Computer Check-Up Kit' + (date ? ' on ' + esc(date) : '') + '. Support dates as of ' + esc(longDate(model.kbDate)) + '. ' +
      'This is a friendly, best-effort review, not a warranty or professional guarantee.</footer>';
  }

  // One computer's report, as a <main class="page"> block.
  function reportBody(model, input) {
    input = input || {};
    const meta = input.meta || {};
    const opts = Object.assign({ tips: true, appendix: true, serial: true }, input.options || {});
    const date = longDate(meta.reportDate || '');
    const t = tally(model);
    return '<main class="page">' + header(model, meta, date) +
      shortVersion(model, input, t) +
      upToDate(model) +
      (opts.since !== false ? sinceLast(input.sinceLast) : '') +
      whatIDid((input.actions || []).filter(Boolean)) +
      recommendations(input.recs || []) +
      whatIChecked(model) +
      (opts.updateLog !== false ? updateLog(model) : '') +
      programs(model) +
      (opts.tips ? stayingSafe(model.platform) : '') +
      (opts.appendix ? appendix(model, opts) : '') +
      footer(model, date) + '</main>';
  }

  // "Since the last check-up": what slipped between the previous visit and this one.
  function sinceLast(d) {
    if (!d) return '';
    const when = d.from ? longDate(String(d.from).slice(0, 10)) : '';
    let html = '<section>' + h2('calendar', 'Since the last check-up') +
      '<p>The last check-up was' + (when ? ' on ' + esc(when) : ' a while ago') + '. This is what had changed by the start of this one, before I did anything.</p>';
    if (d.worse.length) {
      html += '<table class="grid"><thead><tr><th>Slipped since then</th><th>At the end of the last check-up</th><th>At the start of this one</th></tr></thead><tbody>' +
        d.worse.map((r) => '<tr><td class="c1"><b>' + esc(r.title) + '</b></td><td>' + esc(r.before) + '</td><td>' + status(r.status) + '<span class="val">' + esc(r.now) + '</span></td></tr>').join('') +
        '</tbody></table>';
    } else html += '<p class="all-good st-pass">' + icon('pass', 'mid') + '<b>Nothing had slipped since the last check-up.</b></p>';
    if (d.fixed.length) html += '<p>' + status('pass', 'Sorted out in between') + esc(d.fixed.map((r) => r.title).join(', ')) + '</p>';
    if (d.added.length) html += '<p><b>Programs added since then:</b> ' + esc(d.added.slice(0, 12).join(', ') + (d.added.length > 12 ? ' and ' + (d.added.length - 12) + ' more' : '')) + '</p>';
    if (d.removed.length) html += '<p><b>Programs removed since then:</b> ' + esc(d.removed.slice(0, 12).join(', ') + (d.removed.length > 12 ? ' and ' + (d.removed.length - 12) + ' more' : '')) + '</p>';
    return html + '</section>';
  }

  function doc(title, body) {
    return '<!DOCTYPE html><html lang="en"><head><meta charset="utf-8">' +
      '<meta name="viewport" content="width=device-width, initial-scale=1">' +
      '<title>' + esc(title) + '</title><style>' + CSS + '</style></head><body>' + body + '</body></html>';
  }

  function renderReport(model, input) {
    input = input || {};
    const meta = input.meta || {};
    const date = longDate(meta.reportDate || '');
    return doc('Computer Check-Up Report' + (meta.client ? ' - ' + meta.client : '') + (date ? ' - ' + date : ''), reportBody(model, input));
  }

  // Several computers of one person: a cover page that compares them, then each report.
  function renderCombined(items, meta) {
    meta = meta || {};
    items = (items || []).filter((x) => x && x.model);
    const date = longDate(meta.reportDate || '');
    const who = meta.client || '';
    const rows = items.map(({ model, input }) => {
      const m = (input && input.meta) || {};
      const t = tally(model);
      const u = model.updates || {};
      const top = ((input && input.recs) || model.recs).find((r) => r.priority === 'urgent') || ((input && input.recs) || model.recs)[0];
      const sPre = model.scorePre;
      const sPost = model.scorePost;
      const score = t.two && sPre && sPost ? esc(sPre.grade) + ' &rarr; <b>' + esc(sPost.grade) + '</b>' : '<b>' + esc((sPost || sPre || {}).grade || '-') + '</b>';
      const furthestSt = u.furthest === 'yes' ? 'pass' : u.furthest === 'no' ? 'warn' : 'unknown';
      const modernSt = u.modern === 'yes' ? 'pass' : u.modern === 'not-yet' ? 'warn' : u.modern === 'no' ? 'fail' : 'unknown';
      return '<tr><td class="c1"><div class="fleet-pc">' + deviceIcon(model, 'sm') + '<div><b>' + esc(m.deviceNickname || model.device.name) + '</b>' +
        '<span class="val">' + osIcon(model, 'inl') + esc(model.os.label) + '</span></div></div></td>' +
        '<td class="score-cell">' + score + '</td>' +
        '<td>' + status(t.overall, t.overall === 'pass' ? 'In good shape' : t.overall === 'warn' ? 'A few things to do' : 'Important problems left') + '<span class="val">' + (t.two ? t.fixed + ' fixed, ' : '') + t.left + ' still to do</span></td>' +
        '<td>' + status(furthestSt, u.furthest === 'yes' ? 'Fully updated' : u.furthest === 'no' ? 'More updates possible' : 'Not known') +
          status(modernSt, u.modern === 'yes' ? 'As current as a new computer' : u.modern === 'not-yet' ? 'Can be as current as a new one' : u.modern === 'no' ? 'Older than new computers' : 'Not known') + '</td>' +
        '<td>' + (top ? esc(top.title) : 'Nothing urgent') + '</td></tr>';
    }).join('');
    const cover = '<main class="page cover"><header class="hero"><div class="hero-pic">' + icon('laptop', 'devic') + '</div><div class="hero-main">' +
      '<div class="eyebrow">Computer Check-Up Report</div><h1>' + esc(who ? who + ': ' : '') + items.length + ' computers</h1>' +
      '<dl class="meta">' + (who ? '<div><dt>Prepared for</dt><dd>' + esc(who) + '</dd></div>' : '') +
      (meta.technician ? '<div><dt>Prepared by</dt><dd>' + esc(meta.technician) + (meta.contact ? '<br><span class="muted">' + esc(meta.contact) + '</span>' : '') + '</dd></div>' : '') +
      (date ? '<div><dt>Date</dt><dd>' + esc(date) + '</dd></div>' : '') + '</dl></div></header>' +
      '<section>' + h2('clipboard', 'All computers at a glance') + '<p>Each computer has its own report on the pages that follow.</p>' +
      '<table class="grid fleet"><thead><tr><th class="c1">Computer</th><th>Score</th><th>Condition</th><th>Up to date?</th><th>Most important next step</th></tr></thead><tbody>' + rows + '</tbody></table>' +
      '<p class="grade-key">Scores: A (90 or more) is excellent, B is good, C is fair, D and F need work. Where there are two, the first is from the first check.</p>' +
      legend() + '</section></main>';
    return doc('Computer Check-Up Report' + (who ? ' - ' + who : '') + (date ? ' - ' + date : ''),
      cover + items.map(({ model, input }) => reportBody(model, input)).join(''));
  }

  // Black text on white. Status shapes carry the meaning; on screen they also get color.
  const CSS = [
    ':root{--ink:#111;--soft-ink:#3a3a3a;--line:#9a9a9a;--faint:#d4d4d4;--panel:#f4f4f4}',
    '*{box-sizing:border-box}',
    'html{-webkit-print-color-adjust:exact;print-color-adjust:exact}',
    'body{margin:0;background:#e9e9e9;color:var(--ink);font:16px/1.55 -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,Helvetica,Arial,sans-serif}',
    '.page{max-width:880px;margin:24px auto;background:#fff;padding:40px 48px;border-radius:12px;box-shadow:0 4px 24px rgba(0,0,0,.08)}',
    '.ic{width:1.2em;height:1.2em;flex:none;vertical-align:-.22em}',
    '.ic.sm{width:1em;height:1em}.ic.mid{width:1.6em;height:1.6em}.ic.big{width:3em;height:3em}',
    '.st{display:inline-flex;align-items:center;margin-right:.6em;white-space:nowrap}.st>.ic{margin-right:.35em}',
    '.st b{font-weight:700;color:var(--ink)}',
    '.st-pass{color:#15803d}.st-warn{color:#b45309}.st-fail{color:#b91c1c}.st-info{color:#1d4ed8}.st-unknown{color:#666}',
    '.muted{color:var(--soft-ink);font-weight:400}',
    '.hero{display:flex;align-items:center;border-bottom:3px solid var(--ink);padding-bottom:18px;margin-bottom:22px}',
    '.hero-pic{flex:none;width:92px;height:92px;display:flex;align-items:center;justify-content:center;border:2px solid var(--ink);border-radius:18px;margin-right:22px}',
    '.devimg{width:76px;height:76px;object-fit:contain}.devic{width:60px;height:60px}',
    '.devimg.sm{width:40px;height:40px}.devic.sm{width:34px;height:34px}',
    '.eyebrow{font-size:14px;font-weight:700;letter-spacing:.06em;text-transform:uppercase;display:flex;align-items:center}.eyebrow>*{margin-right:8px}',
    '.eyeic{width:20px;height:20px}',
    'h1{font-size:32px;line-height:1.15;margin:4px 0 4px}',
    '.sub{color:var(--soft-ink);font-size:16px}',
    '.meta{display:flex;flex-wrap:wrap;margin:12px 0 -6px}.meta>*{margin:0 36px 6px 0}',
    '.meta dt{font-size:13px;color:var(--soft-ink)}.meta dd{margin:0;font-weight:700}',
    'section{margin-top:30px}',
    'h2{font-size:22px;margin:0 0 12px;padding-bottom:6px;border-bottom:2px solid var(--ink);display:flex;align-items:center;break-after:avoid;page-break-after:avoid}h2>.ic{margin-right:10px}',
    '.h2ic{width:26px;height:26px}',
    'h3{font-size:17px}',
    'p{margin:0 0 10px}',
    '.short{border:2px solid var(--ink);border-radius:14px;padding:18px 22px;margin-top:0;break-inside:avoid;page-break-inside:avoid}',
    '.short-head{display:flex;align-items:center;margin-bottom:10px}.short-head>*+*{margin-left:14px}',
    '.short-kicker{font-size:14px;font-weight:700;text-transform:uppercase;letter-spacing:.06em;color:var(--soft-ink)}',
    '.short-title{font-size:24px;font-weight:800;color:var(--ink);line-height:1.2}',
    '.short-row{display:flex;flex-wrap:wrap;align-items:center;margin:6px 0 -14px}.short .short-row>*{margin:0 36px 14px 0}',
    '.grades{display:flex;align-items:center}.grades>*+*{margin-left:12px}',
    '.grade{display:flex;align-items:center}.grade>*+*{margin-left:10px}',
    '.grade-ring{width:54px;height:54px;border:3px solid var(--ink);border-radius:50%;display:flex;align-items:center;justify-content:center;font-size:28px;font-weight:800}',
    '.grade-label{font-size:14px;color:var(--soft-ink)}.grade-pct{font-weight:700}',
    '.held{margin:10px 0 0}',
    '.grade-arrow{width:28px;height:28px}',
    '.counts{list-style:none;margin:0;padding:0}.counts li{margin:2px 0}.counts b{font-size:20px}',
    '.grade-key{font-size:13px;color:var(--soft-ink);margin:10px 0 0}.next{display:flex;align-items:center;margin:10px 0 0}.next>*+*{margin-left:8px}',
    'blockquote{margin:14px 0 0;padding:12px 16px;border-left:5px solid var(--ink);background:var(--panel)}',
    '.q-label{font-weight:700;margin-bottom:4px}blockquote p:last-child{margin:0}',
    '.ud-track{display:flex;align-items:stretch;margin:4px 0 14px}.ud-track>*+*{margin-left:6px}',
    '.ud-box{flex:1 1 0;min-width:0;border:2px solid var(--ink);border-radius:12px;padding:10px 12px;display:flex;flex-direction:column;break-inside:avoid}.ud-box>*+*{margin-top:6px}',
    '.ud-title{font-size:13px;font-weight:700;color:var(--soft-ink);line-height:1.3}',
    '.ud-os>*+*{margin-left:8px}',
    '.ud-os{display:flex;align-items:center;font-weight:800;font-size:16px;line-height:1.25}',
    '.osic{width:22px;height:22px}',
    '.ud-box .st{white-space:normal;align-items:flex-start;margin:6px 0 0}',
    '.ud-note{font-size:13px;color:var(--soft-ink);line-height:1.35}',
    '.ud-arrow{width:22px;height:22px;align-self:center}',
    '.answers{display:flex;flex-direction:column;margin-bottom:16px}.answers>*+*{margin-top:10px}',
    '.answer>*+*{margin-left:12px}',
    '.answer{display:flex;align-items:flex-start;border:1px solid var(--line);border-radius:10px;padding:10px 14px;color:var(--ink);break-inside:avoid}',
    '.answer>div{color:var(--ink)}.answer .q{font-weight:800}',
    'table.grid{width:100%;border-collapse:collapse;font-size:15px}',
    'table.grid th{text-align:left;font-size:14px;padding:6px 8px;border-bottom:2px solid var(--ink)}',
    'table.grid td{padding:8px;border-bottom:1px solid var(--line);vertical-align:top}',
    'table.grid tr{break-inside:avoid;page-break-inside:avoid}',
    'table.grid td.c1{width:34%}',
    '.ud-table td.c1{font-weight:700}',
    '.appic{width:32px;height:32px;flex:none;object-fit:contain}.appic.sm{width:20px;height:20px;vertical-align:-4px;margin-right:6px}',
    'svg.appic{color:var(--soft-ink)}',
    '.val{display:block;color:var(--soft-ink);font-size:14px;margin-top:2px}',
    '.help{display:block;color:var(--soft-ink);font-size:13.5px;font-weight:400;margin-top:2px;line-height:1.4}',
    'table.checks tr.area td{background:var(--panel);font-weight:800;font-size:16px;padding-top:12px;border-bottom:2px solid var(--ink)}',
    '.areaic{width:22px;height:22px;margin-right:8px;vertical-align:-5px}',
    'table.upd tr.area td{background:var(--panel);font-weight:800;font-size:15px;border-bottom:2px solid var(--ink)}',
    'table.upd{margin-top:10px}table.upd td.c1{width:40%}table.upd td{padding:6px 8px}',
    '.tag{display:inline-block;margin-top:5px;font-size:13px;font-weight:800;border:1.5px solid var(--ink);border-radius:6px;padding:0 6px}',
    '.tag-fixed{background:var(--ink);color:#fff}',
    '.legend{font-size:14px;margin:0 0 10px;line-height:2}',
    'ul.done{list-style:none;padding:0;margin:0}',
    'ul.done li{display:flex;align-items:flex-start;padding:6px 0;border-bottom:1px dashed var(--line)}ul.done li>*+*{margin-left:10px}',
    'ul.done li .ic{margin-top:.25em}',
    '.progs{display:grid;grid-template-columns:1fr 1fr;grid-gap:10px;gap:10px}',
    '@supports not (display:grid){.prog{margin-bottom:10px}}',
    '.prog>*+*{margin-left:12px}',
    '.prog{display:flex;align-items:flex-start;border:1.5px solid var(--ink);border-radius:10px;padding:10px 12px;break-inside:avoid;page-break-inside:avoid}',
    '.prog.done{border-style:dashed}',
    '.prog-name{font-weight:800}.prog-kind{font-size:14px;color:var(--soft-ink);margin:2px 0 4px;line-height:1.4}',
    '.all-good>*+*{margin-left:10px}',
    '.all-good{display:flex;align-items:center}.all-good b{color:var(--ink)}',
    '.rec-group{margin-bottom:6px}',
    'h3.rg>*+*{margin-left:10px}',
    'h3.rg{display:flex;align-items:center;margin:18px 0 8px;break-after:avoid;page-break-after:avoid}',
    'h3.rg.pri-urgent{color:#b91c1c}h3.rg.pri-soon{color:#b45309}h3.rg.pri-optional{color:#444}',
    'h3.rg>span{color:var(--ink)}',
    '.hint{font-weight:400;font-size:15px;color:var(--soft-ink);margin-left:4px}',
    '.rec{border:1.5px solid var(--ink);border-left-width:8px;border-radius:10px;padding:12px 16px;margin-bottom:10px;break-inside:avoid;page-break-inside:avoid}',
    '.rec.pri-soon{border-left-style:double}.rec.pri-optional{border-left-width:2px;border-style:dashed}',
    '.rec h4{margin:0 0 6px;font-size:17px;display:flex;align-items:baseline}.rec h4>.num{margin-right:10px}',
    '.num{flex:none;display:inline-flex;align-items:center;justify-content:center;width:26px;height:26px;border-radius:50%;background:var(--ink);color:#fff;font-size:14px}',
    '.rec ol{margin:6px 0 0;padding-left:24px}.rec li{margin:4px 0}',
    '.rec p:last-child{margin-bottom:0}',
    '.tips ul{list-style:none;margin:0;padding:0}',
    '.tips li{display:flex;align-items:flex-start;margin:8px 0}.tips li>*+*{margin-left:12px}',
    '.tipic{width:28px;height:28px;flex:none}',
    '.appendix .cols{display:grid;grid-template-columns:1fr 1fr;grid-gap:6px 28px;gap:6px 28px}',
    '.appendix dl{margin:0 0 12px;break-inside:avoid;page-break-inside:avoid}',
    '.appendix h3{margin:4px 0 6px}',
    '.appendix dl.exts{break-inside:auto;page-break-inside:auto}',
    '.kv{display:grid;grid-template-columns:135px 1fr;grid-gap:8px;gap:8px;font-size:14.5px;padding:3px 0;border-bottom:1px dotted var(--line)}',
    '.kv dt{color:var(--soft-ink)}.kv dd{margin:0;word-break:break-word}',
    '.small{font-size:13px;color:var(--soft-ink)}',
    '.fleet td{font-size:14.5px}.fleet td.c1{width:28%}',
    '.fleet .st{display:flex;align-items:flex-start;margin:0 0 6px;white-space:normal}.fleet .st .ic{margin-top:.15em}',
    '.fleet-pc{display:flex;align-items:center}.fleet-pc>*+*{margin-left:10px}',
    '.inl{width:14px;height:14px;margin-right:5px;vertical-align:-2px}',
    '.score-cell{font-size:20px;white-space:nowrap}',
    'footer{margin-top:30px;padding-top:12px;border-top:1px solid var(--line);font-size:13px;color:var(--soft-ink)}',
    '@media (max-width:720px){.page{padding:22px 16px;margin:0;border-radius:0}.ud-track{flex-direction:column}.ud-track>*+*{margin:6px 0 0}.ud-arrow{transform:rotate(90deg)}.progs,.appendix .cols{grid-template-columns:1fr}table.grid td.c1{width:auto}.hero{flex-direction:column;align-items:flex-start}.hero-pic{margin:0 0 22px}}',
    '@page{margin:13mm 12mm}',
    '@media print{body{background:#fff;font-size:11pt;line-height:1.4}section{margin-top:20px}h2{margin-bottom:8px}' +
      'table.grid td,table.upd td{padding:4px 6px}table.checks tr.area td{padding-top:7px}ul.done li{padding:2px 0}.short{padding:12px 16px}.rec{padding:8px 12px;margin-bottom:8px}.rec h4{margin-bottom:3px}' +
      '.prog{padding:7px 10px}.ud-box{padding:8px 10px}.answer{padding:7px 12px}.answers{margin-bottom:10px}.answers>*+*{margin-top:6px}.tips li{margin:4px 0}.hero{padding-bottom:12px;margin-bottom:14px}' +
      '.page{box-shadow:none;margin:0;padding:0;max-width:none;border-radius:0}.page+.page{break-before:page;page-break-before:always}' +
      '.st-pass,.st-warn,.st-fail,.st-info,h3.rg{color:#000!important}.st-unknown{color:#444!important}svg.appic{color:#000}' +
      'img.appic,img.devimg{filter:grayscale(1) contrast(1.1)}h1{font-size:24pt}h2{font-size:15pt}.short-title{font-size:17pt}' +
      'table.grid{font-size:10pt}.help,.val,.ud-note,.prog-kind{font-size:9.5pt}.kv{font-size:9.5pt}footer{font-size:9pt}}'
  ].join('\n');

  return { renderReport, renderCombined, esc };
}));
