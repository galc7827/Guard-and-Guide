'use strict';
/*
 * The Mac start window (collect/mac-update/start.html, window.js in "start" mode) and the part of
 * collect/assess-mac.sh that serves it: the --ui run (one JSON line per step, the answers file,
 * the done message with the quick look), the typed menu that stays when the window cannot open,
 * and the orchestrator that runs BEFORE, AFTER and UPDATE for the window. Runs under bash with a
 * fake Mac (stub macOS tools); JavaScript for Automation is not available off a Mac, so the
 * osascript stub runs the helper under node and replaces the window with a small script that
 * writes the files a click would write. On Windows this needs Git Bash. It proves the protocol
 * and the file handling, not how the window looks (pictures are taken on a real Mac).
 */
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const vm = require('vm');
const { spawnSync } = require('child_process');

const ROOT = path.join(__dirname, '..');
const COLLECT = path.join(ROOT, 'collect');

function findBash() {
  if (process.platform !== 'win32') return '/bin/bash';
  const cands = [process.env.ProgramFiles, process.env['ProgramFiles(x86)'], process.env.LOCALAPPDATA && path.join(process.env.LOCALAPPDATA, 'Programs')]
    .filter(Boolean).map((d) => path.join(d, 'Git', 'bin', 'bash.exe'));
  return cands.find((p) => fs.existsSync(p)) || null;
}
const bashPath = findBash();
const skip = !bashPath && 'bash not found';
const posix = (p) => (process.platform === 'win32' ? p.replace(/\\/g, '/').replace(/^([A-Za-z]):/, (m, d) => '/' + d.toLowerCase()) : p);
function write(file, text, mode) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, text.replace(/\r\n/g, '\n'), mode ? { mode } : undefined);
}
const lines = (file) => (fs.existsSync(file) ? fs.readFileSync(file, 'utf8').split('\n').filter(Boolean) : []);
const jsonLines = (file) => lines(file).map((l) => JSON.parse(l));

const SU_TWO = 'Software Update Tool\n\nFinding available software\nSoftware Update found the following new or updated software:\n' +
  '* Label: macOS Tahoe 26.2-25C56\n\tTitle: macOS Tahoe 26.2, Version: 26.2, Size: 3000000KiB, Recommended: YES, Action: restart, \n' +
  '* Label: Safari26.2\n\tTitle: Safari, Version: 26.2, Size: 200000KiB, Recommended: YES, \n';

// What the window does in these tests (it replaces window.js): the start window writes the files a
// click would write, following CK_FAKE_STEPS; the update window (no mode) chooses nothing to do.
// Everything the window is shown is copied to the stub folder.
const FAKE_WINDOW = `
const fs = require('fs');
const [page, choices, state, preview, screen, mode] = process.argv.slice(2);
const stub = process.env.CK_STUB;
const kind = mode === 'start' ? 'start' : 'update';
fs.appendFileSync(stub + '/window-calls.log', kind + ' ' + [page, preview, screen].map((x) => String(x).split('/').pop()).join(' ') + '\\n');
if (kind === 'start') fs.copyFileSync(choices, stub + '/start.json');
const P = state + '/progress.jsonl';
const all = () => (fs.existsSync(P) ? fs.readFileSync(P, 'utf8').split('\\n').filter(Boolean) : []);
let copied = 0;
function copy() { const l = all(); while (copied < l.length) { fs.appendFileSync(stub + '/seen-' + kind + '.jsonl', l[copied] + '\\n'); copied++; } return l; }
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
async function until(fn, ms) {
  const end = Date.now() + (ms || 60000);
  while (Date.now() < end) { const l = copy(); const v = fn(l); if (v) return v; await sleep(40); }
  throw new Error('fake window: timed out');
}
const ends = (l) => l.filter((x) => x.indexOf('"t":"end"') > 0).length;
(async () => {
  fs.writeFileSync(state + '/ready', '');
  if (kind === 'update') {
    await until((l) => l.some((x) => x.indexOf('"t":"choices"') > 0));
    fs.writeFileSync(state + '/plan.json', JSON.stringify({ programs: [], macosUpdates: true, appStore: false }));
    await until((l) => ends(l) > 0);
    process.exit(0);
  }
  for (const step of JSON.parse(process.env.CK_FAKE_STEPS || '[]')) {
    if (step.plan) {
      const n = ends(copy());
      fs.writeFileSync(state + '/plan.txt.tmp', step.plan.join('\\n') + '\\n');
      fs.renameSync(state + '/plan.txt.tmp', state + '/plan.txt');
      if (step.stopAfterStep) {
        await until((l) => l.some((x) => x.indexOf('"name":"' + step.stopAfterStep + '"') > 0));
        fs.writeFileSync(state + '/stop', '');
      }
      await until((l) => ends(l) > n);
    } else if (step.open) {
      fs.writeFileSync(state + '/open', '');
      await until(() => !fs.existsSync(state + '/open'));
    } else if (step.close) break;
  }
  copy();
  process.exit(0);
})().catch((e) => { fs.appendFileSync(stub + '/window-calls.log', 'ERROR ' + e.message + '\\n'); process.exit(3); });
`;

// A fake Mac with the kit copied to a fake stick.
function makeMac(opts) {
  opts = opts || {};
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'checkup-startmac-'));
  const stub = path.join(dir, 'stub');
  const bin = path.join(dir, 'bin');
  const kit = path.join(dir, 'stick');
  const D = posix(stub);
  const S = (name, body) => write(path.join(bin, name), '#!/bin/bash\n' + body + '\n', 0o755);
  for (const f of ['assess-mac.sh', 'update-mac.sh', 'rules.json']) write(path.join(kit, 'collect', f), fs.readFileSync(path.join(COLLECT, f), 'utf8'));
  for (const f of fs.readdirSync(path.join(COLLECT, 'mac-update'))) write(path.join(kit, 'collect', 'mac-update', f), fs.readFileSync(path.join(COLLECT, 'mac-update', f), 'utf8'));
  fs.mkdirSync(path.join(kit, 'app'), { recursive: true });
  fs.copyFileSync(path.join(ROOT, 'app', 'open-report.html'), path.join(kit, 'app', 'open-report.html'));
  fs.copyFileSync(path.join(ROOT, 'Check-Up Reports.html'), path.join(kit, 'Check-Up Reports.html'));
  write(path.join(dir, 'fake-window.js'), FAKE_WINDOW);
  write(path.join(stub, 'su.txt'), opts.su || SU_TWO);
  write(path.join(stub, 'ps.txt'), '/sbin/launchd\n');
  fs.mkdirSync(path.join(dir, 'home'), { recursive: true });
  fs.mkdirSync(path.join(dir, 'tmp'), { recursive: true });

  // JavaScript for Automation runs under node; the windows are the fake one.
  S('osascript', 'if [ "$1" = -l ] && [ "$2" = JavaScript ]; then f="$3"; shift 3\n' +
    '  case "$f" in\n    */window.js)\n      echo "$*" >> "' + D + '/osascript-window.log"\n' +
    '      [ "$CK_WINDOW" = fail ] && { echo "Cannot open the window" >&2; exit 1; }\n' +
    '      exec "' + posix(process.execPath) + '" "$CK_FAKE_WINDOW" "$@" ;;\n' +
    '    *) exec "' + posix(process.execPath) + '" "$f" "$@" ;;\n  esac\nfi\nexit 1');
  S('sw_vers', 'case "$1" in -productVersion) echo "${CK_OS:-26.1}" ;; -buildVersion) echo 25B78 ;; *) echo macOS ;; esac');
  S('scutil', 'echo "Test Mac"');
  S('system_profiler', 'exit 0');
  S('ioreg', 'echo \'    "IOPlatformUUID" = "ABCD1234-EF56-7890-ABCD-1234567890AB"\'');
  S('id', 'case "$*" in -u|"-u pat") echo 501 ;; -un) echo pat ;; *) exit 1 ;; esac');
  S('softwareupdate', 'if [ -f "' + D + '/su-slow" ]; then sleep 30 & echo "$$ $!" > "' + D + '/su-pid"; wait; fi\ncat "' + D + '/su.txt"');
  S('fdesetup', 'echo "FileVault is Off."');
  S('open', 'echo "$*" >> "' + D + '/open.log"');
  S('curl', 'exit 6');
  S('netstat', 'exit 0');
  S('df', 'echo "Filesystem 1024-blocks Used Available Capacity Mounted on"; echo "/dev/disk1s1 487350920 274768008 212582912 56% /"');
  S('PlistBuddy', 'exit 1');
  // Only "pgrep -P PARENT" is used to find what a process started (the tree is read from /proc).
  S('pgrep', 'if [ "$1" = -P ]; then for s in /proc/[0-9]*/status; do awk -v p="$2" \'/^PPid:/ { if ($2 == p) { n = FILENAME; gsub(/[^0-9]/, "", n); print n } }\' "$s" 2>/dev/null; done; exit 0; fi\nexit 1');
  S('ps', 'case "$*" in *ppid=*) awk \'/^PPid:/ { f = FILENAME; gsub(/[^0-9]/, "", f); print f, $2; nextfile }\' /proc/[0-9]*/status 2>/dev/null; exit 0 ;; esac\ncat "' + D + '/ps.txt"');
  S('socketfilterfw', 'case "$1" in --getglobalstate) echo "Firewall is enabled. (State = 1)" ;; esac');

  const data = path.join(kit, 'Check-Ups');
  const baseEnv = Object.assign({}, process.env, {
    CK_BIN: posix(bin), CK_STUB: D, CK_FAKE_WINDOW: posix(path.join(dir, 'fake-window.js')), HOME: posix(path.join(dir, 'home')), TMPDIR: posix(path.join(dir, 'tmp')),
    CHECKUP_SOCKETFILTERFW: posix(path.join(bin, 'socketfilterfw')), CHECKUP_PLISTBUDDY: posix(path.join(bin, 'PlistBuddy')),
    CHECKUP_INDEX_FILE: 'none', CHECKUP_BACKUP_DIR: posix(path.join(dir, 'Shared')), CHECKUP_UPDATE_TIMEOUT: '20', CHECKUP_SU_TIMEOUT: '20',
    CHECKUP_OPEN_WAIT: '0', CHECKUP_USER: 'pat', TZ: 'UTC', LC_ALL: 'C'
  });
  const run = (args, input, env) => spawnSync(bashPath, ['-c', 'export PATH="$CK_BIN:$PATH"; bash "$CK_SCRIPT" "$@"', 'bash'].concat(args),
    { env: Object.assign({}, baseEnv, { CK_SCRIPT: posix(path.join(kit, 'collect', 'assess-mac.sh')) }, env || {}), encoding: 'utf8', timeout: 170000, input: input || '' });
  const visits = () => {
    const c = path.join(data, 'Test Mac - ABCD1234EF56');
    return fs.existsSync(c) ? fs.readdirSync(c).filter((n) => fs.statSync(path.join(c, n)).isDirectory()) : [];
  };
  return {
    dir, stub, kit, data, run, visits, caseDir: path.join(data, 'Test Mac - ABCD1234EF56'),
    leftovers: () => fs.readdirSync(path.join(dir, 'tmp')),
    seen: (kind) => jsonLines(path.join(stub, 'seen-' + (kind || 'start') + '.jsonl')),
    log: (name) => lines(path.join(stub, name + '.log')),
    answers: (...l) => { const f = path.join(dir, 'answers.txt'); write(f, l.join('\n') + '\n'); return posix(f); },
    cleanup: () => fs.rmSync(dir, { recursive: true, force: true })
  };
}

// The check-up's own steps and the groups the page puts them in.
function pageTables() {
  const html = fs.readFileSync(path.join(COLLECT, 'mac-update', 'start.html'), 'utf8');
  const take = (name, open, close) => new vm.Script('(' + new RegExp('var ' + name + ' = (\\' + open + '[\\s\\S]*?\\n  \\' + close + ');').exec(html)[1] + ')').runInNewContext({});
  return { GROUPS: take('GROUPS', '[', ']'), WORDS: take('WORDS', '{', '}'), html };
}
const STEPS = ['Computer', 'macOS version', 'Storage', 'Battery', 'Software updates', 'Waiting updates', 'Security settings', 'User accounts',
  'Installed apps', 'Browser extensions', 'Program updates', 'Network settings', 'Backups', 'Saving'];

test('--ui run: one line per step, the answers file, and the done message with the quick look', { skip }, () => {
  const mac = makeMac();
  try {
    const r = mac.run(['pre', '--ui', '--no-open', '--data', posix(mac.data), '--answers-file', mac.answers('Pat Smith', 'Pat\'s Mac', 'This note is ignored for BEFORE')]);
    assert.equal(r.status, 0, r.stderr + r.stdout);
    const msgs = r.stdout.split('\n').filter(Boolean);
    assert.ok(msgs.every((l) => /^@@CHECKUP@@\{.*\}$/.test(l)), 'only protocol lines on stdout, no text');
    const j = msgs.map((l) => JSON.parse(l.slice(11)));
    assert.deepEqual(j[0], { t: 'start', phase: 'pre', total: STEPS.length });
    assert.deepEqual(j.filter((m) => m.t === 'step').map((m) => m.name), STEPS);
    const done = j[j.length - 1];
    assert.equal(done.t, 'done');
    assert.deepEqual([done.phase, done.onStick, done.backedUp], ['pre', true, true]);
    assert.match(done.page, /Open report\.html$/);
    assert.ok(fs.existsSync(done.page) || fs.existsSync(path.join(mac.kit, done.page.replace(/^.*Check-Ups/, 'Check-Ups'))));
    const q = Object.fromEntries(done.quick.map((x) => [x.label, x]));
    assert.deepEqual(done.quick.map((x) => x.label).slice(0, 5), ['macOS', 'Waiting updates', 'FileVault', 'Firewall', 'Free disk space']);
    assert.equal(q.macOS.value, '26.1', 'the version only, no build or model codes');
    assert.deepEqual([q['Waiting updates'].value, q['Waiting updates'].tone], ['2 updates', 'warn']);
    assert.deepEqual([q.FileVault.value, q.FileVault.tone], ['Off', 'warn']);
    assert.deepEqual([q.Firewall.value, q.Firewall.tone], ['On', 'good']);
    assert.match(q['Free disk space'].value, /^202 GB free of 464 GB/);
    assert.equal(q['Free disk space'].tone, 'good');
    for (const x of done.quick) assert.ok(['good', 'warn', ''].includes(x.tone), x.label);

    // Owner and nickname are saved with the visit and remembered; notes are for AFTER only.
    assert.equal(mac.visits().length, 1);
    const visit = path.join(mac.caseDir, mac.visits()[0]);
    const before = JSON.parse(fs.readFileSync(path.join(visit, 'before.json'), 'utf8'));
    assert.deepEqual(before.visit, { owner: 'Pat Smith', nickname: 'Pat\'s Mac', notes: [] });
    assert.match(fs.readFileSync(path.join(mac.caseDir, 'owner.txt'), 'utf8'), /^owner=Pat Smith\nnickname=Pat's Mac\n$/);
    assert.deepEqual(mac.leftovers(), [], 'the scratch folder is removed');

    // AFTER: the notes, one per line; blank answers clear the names.
    const r2 = mac.run(['post', '--ui', '--no-open', '--data', posix(mac.data), '--answers-file', mac.answers('Pat Smith', '', 'Cleaned the fans', 'Showed Pat how to spot scam calls')]);
    assert.equal(r2.status, 0, r2.stderr + r2.stdout);
    const done2 = r2.stdout.split('\n').filter(Boolean).map((l) => JSON.parse(l.slice(11))).pop();
    assert.deepEqual([done2.t, done2.phase, done2.backedUp], ['done', 'post', false]);
    const after = JSON.parse(fs.readFileSync(path.join(visit, 'after.json'), 'utf8'));
    assert.deepEqual(after.visit, { owner: 'Pat Smith', nickname: null, notes: ['Cleaned the fans', 'Showed Pat how to spot scam calls'] });

    // Every step has a group and plain words on the page, and no step of the page is made up.
    const { GROUPS, WORDS } = pageTables();
    const grouped = [].concat(...GROUPS.map((g) => g.steps));
    assert.deepEqual(grouped, STEPS, 'each step is in exactly one group, in order');
    assert.deepEqual(Object.keys(WORDS), STEPS);
    assert.ok(GROUPS.length >= 5 && GROUPS.length <= 7);
    const sections = [...fs.readFileSync(path.join(COLLECT, 'assess-mac.sh'), 'utf8').matchAll(/^section "([^"]+)"/gm)].map((m) => m[1]);
    assert.deepEqual(STEPS.filter((s) => s !== 'Waiting updates' && s !== 'Saving'), sections, 'the page knows the script\'s own section names');
  } finally {
    mac.cleanup();
  }
});

test('--ui run: no waiting updates, a stick that cannot be saved to, and a failed save are told plainly', { skip }, () => {
  const mac = makeMac({ su: 'Software Update Tool\n\nFinding available software\nNo new software available.\n' });
  try {
    const r = mac.run(['pre', '--ui', '--no-open', '--data', posix(mac.data)]);
    const done = r.stdout.split('\n').filter(Boolean).map((l) => JSON.parse(l.slice(11))).pop();
    assert.deepEqual(done.quick.filter((x) => x.label === 'Waiting updates').map((x) => [x.value, x.tone]), [['None', 'good']]);
    // A visit that cannot be made: the window is told why (and nothing else is printed).
    const blocked = path.join(mac.dir, 'blocked');
    write(blocked, 'a file, not a folder');
    const r2 = mac.run(['pre', '--ui', '--no-open', '--data', posix(path.join(blocked, 'x'))]);
    assert.equal(r2.status, 1);
    const last = JSON.parse(r2.stdout.trim().split('\n').pop().slice(11));
    assert.equal(last.t, 'fatal');
    assert.match(last.message, /^Could not create the folder /);
  } finally {
    mac.cleanup();
  }
});

test('the typed menu still works unchanged: with a phase, with no window, and when the window cannot open', { skip }, () => {
  const mac = makeMac();
  try {
    const input = '1\nPat Smith\nPat\'s Mac\nn\n';
    // No window offered (the old way of starting): the same text as before.
    const a = mac.run(['--data', posix(mac.data)], input);
    assert.equal(a.status, 0, a.stderr + a.stdout);
    assert.match(a.stdout, /This Mac has no earlier check-up on this stick\./);
    assert.match(a.stdout, /1 = BEFORE .*\n +2 = UPDATE .*\n +3 = AFTER /);
    assert.match(a.stdout, /Which is this\? \[default 1\]: /);
    assert.match(a.stdout, /Owner's name \[\]: +Nickname for this Mac, e\.g\. Pat's laptop \[\]: /);
    assert.match(a.stdout, /Done\. Quick look:\n +macOS: +26\.1\n +Waiting updates: +2 updates\n +FileVault: +Off\n +Firewall: +On\n +Free disk space: +202 GB free of 464 GB \(type unknown\)\n/);
    assert.match(a.stdout, /Open the BEFORE report now, to see what needs fixing\? \[Y\/n\]: /);
    assert.deepEqual(mac.visits().length, 1);

    // --start with a phase given: text only, the window is never tried.
    const b = mac.run(['post', '--start', '--no-open', '--data', posix(mac.data), '--owner', 'Pat Smith']);
    assert.equal(b.status, 0, b.stderr + b.stdout);
    assert.match(b.stdout, /Collecting \(AFTER check-up\)\.\.\./);
    assert.ok(!/check-up window/.test(b.stdout));
    assert.deepEqual(mac.log('osascript-window'), []);

    // --start where the window cannot open: it says so, then the menu is asked as before.
    const c = mac.run(['--start', '--data', posix(mac.data)], '3\n\n\n\n\nn\n', { CK_WINDOW: 'fail' });
    assert.equal(c.status, 0, c.stderr + c.stdout);
    assert.match(c.stdout, /The check-up window could not open, so the steps are asked here instead\.\n +Cannot open the window\n/);
    assert.match(c.stdout, /Found this Mac's BEFORE check-up from /);
    assert.match(c.stdout, /Which is this\? \[default 3\]: /);
    assert.match(c.stdout, /Collecting \(AFTER check-up\)\.\.\./);
    assert.equal(mac.log('osascript-window').length, 1);

    // OS X 10.9 has no window, and CHECKUP_NO_WINDOW turns it off: the menu, with nothing said.
    for (const env of [{ CK_OS: '10.9.5' }, { CHECKUP_NO_WINDOW: '1' }]) {
      const d = mac.run(['--start', '--data', posix(mac.data)], '3\n\n\n\n\nn\n', env);
      assert.equal(d.status, 0, d.stderr + d.stdout);
      assert.match(d.stdout, /Which is this\? \[default 3\]: /);
      assert.ok(!/could not open/.test(d.stdout));
      assert.match(d.stdout, /Collecting \(AFTER check-up\)\.\.\./);
    }
    assert.equal(mac.log('osascript-window').length, 1, 'the window was not tried again');
  } finally {
    mac.cleanup();
  }
});

test('start window flow: BEFORE, open the report, UPDATE, AFTER, and the window closing ends the script', { skip }, () => {
  const mac = makeMac();
  try {
    const steps = [
      { plan: ['pre', 'Pat Smith', 'Pat\'s Mac'] },
      { open: true },
      { plan: ['update', '', 'Pat\'s Mac'] },
      { plan: ['post', 'Pat Smith', 'Pat\'s Mac', 'Cleaned the fans'] },
      { close: true }
    ];
    const r = mac.run(['--start', '--data', posix(mac.data)], '', { CK_FAKE_STEPS: JSON.stringify(steps) });
    assert.equal(r.status, 64, 'exit 64: the window did its work and was closed\n' + r.stderr + r.stdout);
    assert.match(r.stdout, /The check-up window is open\./);
    assert.ok(!/Which is this/.test(r.stdout));
    assert.ok(!/\u001b/.test(r.stdout), 'no terminal codes when output is not a terminal');
    assert.deepEqual(mac.log('window-calls').filter((l) => !/^(start|update) /.test(l)), [], mac.log('window-calls').join('\n'));
    assert.deepEqual(mac.log('window-calls').map((l) => l.split(' ')[0]), ['start', 'update']);

    // The window is first told about this Mac: no check-up yet, nothing made up.
    const start = JSON.parse(fs.readFileSync(path.join(mac.stub, 'start.json'), 'utf8'));
    assert.deepEqual(start, { computer: 'Test Mac', nickname: '', owner: '', restored: false, visit: null });

    const seen = mac.seen('start');
    const types = seen.map((m) => m.t);
    assert.deepEqual(types.filter((t) => t === 'end').length, 3);
    // BEFORE: start, the steps, done, then the new state and the end.
    const i1 = types.indexOf('end');
    assert.deepEqual(seen.slice(0, i1).map((m) => m.t).filter((t, i, a) => t !== 'step' || a[i - 1] !== 'step'), ['start', 'step', 'done', 'state']);
    assert.deepEqual(seen.slice(0, i1).filter((m) => m.t === 'step').map((m) => m.name), STEPS);
    assert.equal(seen[i1 - 2].t, 'done');
    const st1 = seen[i1 - 1];
    assert.deepEqual([st1.t, st1.computer, st1.nickname, st1.owner, st1.restored], ['state', 'Test Mac', 'Pat\'s Mac', 'Pat Smith', false]);
    assert.match(st1.visit.name, /^\d{4}-\d\d-\d\d \d{4}$/);
    assert.deepEqual([st1.visit.update, st1.visit.after], [null, null]);
    // The report was opened for the new visit.
    assert.deepEqual(mac.log('open').filter((l) => /Open report\.html$/.test(l)), [path.join(mac.caseDir, mac.visits()[0], 'Open report.html').replace(/\\/g, '/').replace(/^([A-Za-z]):/, (m, d) => '/' + d.toLowerCase())]);

    // UPDATE: the update window opens (its own page), is told nothing to do, and closes.
    const upd = seen.filter((m) => m.t === 'update-open' || m.t === 'update-end');
    assert.deepEqual(upd.map((m) => m.t), ['update-open', 'update-end']);
    assert.deepEqual([upd[1].started, upd[1].message], [true, '']);
    const i2 = types.indexOf('end', i1 + 1);
    assert.ok(Math.max(...[0, 1].map((k) => types.indexOf('update-end') - k)) < i2);
    const st2 = seen[i2 - 1];
    assert.equal(st2.t, 'state');
    assert.equal(typeof st2.visit.update, 'number', 'the update step is now recorded');
    assert.ok(fs.existsSync(path.join(mac.caseDir, mac.visits()[0], 'update.json')));
    assert.equal(mac.seen('update').filter((m) => m.t === 'end').length, 1);

    // AFTER: its notes, then the end; the state says AFTER was done.
    const last = seen[seen.length - 2];
    assert.equal(last.t, 'state');
    assert.equal(typeof last.visit.after, 'number');
    const after = JSON.parse(fs.readFileSync(path.join(mac.caseDir, mac.visits()[0], 'after.json'), 'utf8'));
    assert.deepEqual(after.visit.notes, ['Cleaned the fans']);
    assert.equal(mac.visits().length, 1);
    assert.deepEqual(mac.leftovers(), [], 'the scratch folder is removed');
  } finally {
    mac.cleanup();
  }
});

test('start window flow: Stop leaves no visit and no process behind; UPDATE needs a BEFORE check-up', { skip }, () => {
  const mac = makeMac();
  try {
    // A slow update check, so the scan is still running (and has a process under it) when Stop comes.
    write(path.join(mac.stub, 'su-slow'), '');
    const steps = [{ plan: ['update', '', ''] }, { plan: ['pre', 'Pat Smith', 'Pat\'s Mac'], stopAfterStep: 'Waiting updates' }, { close: true }];
    const t0 = Date.now();
    const r = mac.run(['--start', '--data', posix(mac.data)], '', { CK_FAKE_STEPS: JSON.stringify(steps) });
    assert.equal(r.status, 64, r.stderr + r.stdout);
    assert.ok(Date.now() - t0 < 90000, 'the 30 second wait was cut short');
    const seen = mac.seen('start');
    // UPDATE with no check-up yet: told so, nothing opened.
    const u = seen.find((m) => m.t === 'update-end');
    assert.equal(u.started, false);
    assert.match(u.message, /Do the BEFORE check-up first/);
    assert.deepEqual(mac.log('window-calls').map((l) => l.split(' ')[0]), ['start']);
    // Stopped: the end says so, there was no done line, and no visit (not even an empty folder) is kept.
    const ends = seen.filter((m) => m.t === 'end');
    assert.deepEqual(ends.map((m) => !!m.stopped), [false, true]);
    assert.ok(!seen.some((m) => m.t === 'done'));
    assert.deepEqual(mac.visits(), []);
    assert.ok(!fs.existsSync(path.join(mac.caseDir, 'owner.txt')));
    assert.deepEqual(mac.leftovers(), []);
    // Nothing from the scan is left running: the slow update check (and the sleep under it) was stopped with it.
    const pids = fs.readFileSync(path.join(mac.stub, 'su-pid'), 'utf8').trim().split(' ');
    assert.equal(pids.length, 2);
    for (const p of pids) assert.notEqual(spawnSync(bashPath, ['-c', 'kill -0 ' + p], { encoding: 'utf8' }).status, 0, 'process ' + p + ' is gone');
  } finally {
    mac.cleanup();
  }
});

test('window.js (start mode): a plan is written as plain lines, with control characters removed and only the three phases', () => {
  const js = fs.readFileSync(path.join(COLLECT, 'mac-update', 'window.js'), 'utf8');
  const src = /(function planField[^\n]*\n  function planLines[\s\S]*?\n  \}\n)/.exec(js)[1];
  const ctx = vm.createContext({});
  vm.runInContext(src, ctx);
  const planLines = (p) => JSON.parse(JSON.stringify(vm.runInContext('planLines', ctx)(p)));
  assert.deepEqual(planLines({ phase: 'post', owner: ' Pat\nSmith\u0007 ', nickname: 'Pat \'s Mac', notes: ['Cleaned the fans', '', '  ', 'Two\nlines'] }),
    ['post', 'Pat Smith', 'Pat \'s Mac', 'Cleaned the fans', 'Two lines']);
  assert.deepEqual(planLines({ phase: 'pre', owner: 'x'.repeat(200), nickname: 5, notes: ['not for BEFORE'] }), ['pre', 'x'.repeat(80), '5']);
  assert.deepEqual(planLines({ phase: 'update', owner: 'a', nickname: null }), ['update', 'a', '']);
  for (const bad of ['', 'format', 'pre; rm -rf /', undefined, 'PRE']) assert.equal(vm.runInContext('planLines', ctx)({ phase: bad }), null, String(bad));
});

test('start window files: plain ASCII scripts with LF line ends; the page loads nothing from the internet and sets Mac data as text only', () => {
  for (const f of ['collect/assess-mac.sh', 'collect/update-mac.sh', 'collect/mac-update/window.js', 'Start Check-Up (Mac).command']) {
    const b = fs.readFileSync(path.join(ROOT, f));
    assert.ok(!b.some((x) => x > 126 || (x < 32 && x !== 10)), f + ' is plain ASCII with LF line ends');
  }
  const html = fs.readFileSync(path.join(COLLECT, 'mac-update', 'start.html'), 'utf8');
  assert.ok(!/\r/.test(html));
  assert.ok(!/(src|href|action)\s*=\s*["']?(https?:)?\/\//i.test(html) && !/url\(\s*["']?(https?:)?\/\//i.test(html) && !/@import/i.test(html), 'no outside scripts, styles or pictures');
  assert.ok(!/<(script|link|img|iframe|form|object|embed)\b[^>]*\b(src|href)\b/i.test(html), 'only the one inline script');
  assert.match(html, /<meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; style-src 'unsafe-inline'; script-src 'unsafe-inline'">/);
  const window = fs.readFileSync(path.join(COLLECT, 'mac-update', 'window.js'), 'utf8');
  assert.ok(!/\beval\(|new Function\(/.test(html + window));
  // Whatever comes from the Mac is set as text: markup is only ever the page's own fixed drawings.
  const script = /<script>([\s\S]*)<\/script>/.exec(html)[1];
  for (const m of script.matchAll(/\.innerHTML\s*=\s*([^;]*);/g)) assert.match(m[1], /^\s*(svg|statusSvg)\(/, 'innerHTML only gets the fixed drawings: ' + m[0]);
  assert.ok(!/insertAdjacentHTML|document\.write|outerHTML/.test(script));
  assert.doesNotThrow(() => new vm.Script(script), 'the page script parses');
  assert.ok(!/=>|\blet\b|\bconst\b|`/.test(script), 'plain old JavaScript, for the WebKit on OS X 10.10');
  // The words the task asks for are all there.
  for (const w of ['What would you like to do?', 'There is no check-up of this Mac on this stick yet. Start with BEFORE, before you change anything.', 'STEP 1', 'STEP 2  (OPTIONAL)', 'STEP 3',
    'Next step', 'Do BEFORE first', 'For the report', 'Owner’s name', 'Nickname for this Mac', 'Other work you did (optional)', 'What happens next',
    'Start BEFORE check-up', 'Open the update window', 'Start AFTER check-up', 'Checking this Mac', 'Checking this Mac again', 'check-up saved', 'At a glance',
    'Open the report', 'Update and clean up', 'Opening the update window', 'The update window is open', 'Update step finished', 'The update window was closed', 'Stop the check-up?']) {
    assert.ok(html.includes(w), w);
  }
  // window.js stays free of running commands, and still starts the update window as before.
  assert.ok(!/doShellScript|NSAppleScript|executeAndReturnError|\.system\(/.test(window));
  assert.equal((window.match(/\$\.NSTask/g) || []).length, 1, 'screencapture for previews is the only command');
});
