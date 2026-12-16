'use strict';
/*
 * The Mac start window (collect/mac-update/start.html, window.js in "start" mode) and the part of
 * collect/assess-mac.sh that serves it: the --ui run (one JSON line per step, the answers file,
 * the done message with the quick look), the typed menu that stays when the window cannot open,
 * and the orchestrator that runs BEFORE, AFTER and UPDATE for the window. Runs under bash with a
 * fake Mac (stub macOS tools); JavaScript for Automation is not available off a Mac, so the
 * osascript stub runs the helper under node and replaces the window with a small script that
 * writes the files a click would write. The windows made into their own apps (osacompile, then
 * open) and the Mac dialogs used where no window opens are stand-ins too. On Windows this needs
 * Git Bash. It proves the protocol and the file handling, not how the window looks (pictures are
 * taken on a real Mac).
 */
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const vm = require('vm');
const { spawnSync } = require('child_process');

const ROOT = path.join(__dirname, '..');
const COLLECT = path.join(ROOT, 'kit', 'collect');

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
// The kit in the repository (kit/) is laid out as the stick is: the app in the Computer Check-Up folder.
const KIT = path.join(ROOT, 'kit');
const APP = path.join('Computer Check-Up', 'Start Check-Up (Mac).app');
const LAUNCHER = path.join(APP, 'Contents', 'MacOS', 'Start Check-Up');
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
  fs.writeFileSync(state + '/pid', process.pid + '\\n');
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
    } else if (step.net) {
      fs.writeFileSync(state + '/netcheck', '');
      await until((l) => l.some((x) => x.indexOf('"t":"net"') > 0));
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
  fs.copyFileSync(path.join(ROOT, 'kit', 'app', 'open-report.html'), path.join(kit, 'app', 'open-report.html'));
  fs.copyFileSync(path.join(ROOT, 'kit', 'Check-Up Reports.html'), path.join(kit, 'Check-Up Reports.html'));
  write(path.join(dir, 'fake-window.js'), FAKE_WINDOW);
  write(path.join(stub, 'su.txt'), opts.su || SU_TWO);
  write(path.join(stub, 'ps.txt'), '/sbin/launchd\n');
  fs.mkdirSync(path.join(dir, 'home'), { recursive: true });
  fs.mkdirSync(path.join(dir, 'tmp'), { recursive: true });

  // JavaScript for Automation runs under node; the windows are the fake one. CK_JXA=broken makes
  // it fail to start as on a Mac whose MobileDevice part was made for a newer macOS (what it then
  // runs is logged), and the AppleScript start window is the fake one too.
  // Mac dialogs (osascript -e): each is logged, and answered from dialog-answers.txt in turn
  // (CANCEL is the Cancel button); the message with Stop waits, or says Stop if press-stop exists.
  S('osascript', 'if [ "$1" = -e ]; then\n' +
    '  s="$*"; printf "%s\\n" "$s" >> "' + D + '/dialogs.log"\n' +
    '  case "$s" in *\'buttons {"Stop"}\'*)\n' +
    '    if [ -f "' + D + '/press-stop" ]; then sleep 1; echo Stop; exit 0; fi\n' +
    '    sleep 30; exit 0 ;;\n  esac\n' +
    '  a=$(head -n 1 "' + D + '/dialog-answers.txt" 2>/dev/null); tail -n +2 "' + D + '/dialog-answers.txt" > "' + D + '/da.tmp" 2>/dev/null; mv "' + D + '/da.tmp" "' + D + '/dialog-answers.txt"\n' +
    '  [ "$a" = CANCEL ] && { echo "execution error: User canceled. (-128)" >&2; exit 1; }\n' +
    '  printf "%s\\n" "$a"; exit 0\nfi\n' +
    'if [ "$1" = -l ] && [ "$2" = JavaScript ]; then f="$3"; shift 3\n' +
    '  if [ "$CK_JXA" = broken ]; then\n' +
    '    case "$f" in */jxa-check.js) ;; *) echo "$f" >> "' + D + '/jxa-while-broken.log" ;; esac\n' +
    '    printf "%s\\n" "dyld: Symbol not found: __os_crash_fmt" "  Referenced from: /System/Library/PrivateFrameworks/MobileDevice.framework/Versions/A/MobileDevice" "osascript: can\'t open JavaScript scripting component." >&2\n' +
    '    exit 1\n  fi\n' +
    '  case "$f" in\n    */window.js)\n      echo "$*" >> "' + D + '/osascript-window.log"\n' +
    '      [ "$CK_WINDOW" = fail ] && { echo "Cannot open the window" >&2; exit 1; }\n' +
    '      exec "' + posix(process.execPath) + '" "$CK_FAKE_WINDOW" "$@" ;;\n' +
    '    *) exec "' + posix(process.execPath) + '" "$f" "$@" ;;\n  esac\nfi\n' +
    'if [ "$1" = -l ] && [ "$2" = AppleScript ]; then f="$3"; shift 3\n' +
    '  echo "${f##*/} $*" >> "' + D + '/osascript-applescript.log"\n' +
    '  [ "$CK_WINDOW" = fail ] && { echo "start-window.applescript: execution error: Cannot open (-2700)" >&2; exit 1; }\n' +
    '  exec "' + posix(process.execPath) + '" "$CK_FAKE_WINDOW" "$@" start\nfi\nexit 1');
  S('sw_vers', 'case "$1" in -productVersion) echo "${CK_OS:-26.1}" ;; -buildVersion) echo 25B78 ;; *) echo macOS ;; esac');
  S('scutil', 'echo "Test Mac"');
  S('system_profiler', 'exit 0');
  S('ioreg', 'echo \'    "IOPlatformUUID" = "ABCD1234-EF56-7890-ABCD-1234567890AB"\'');
  S('id', 'case "$*" in -u|"-u pat") echo 501 ;; -un) echo pat ;; *) exit 1 ;; esac');
  S('softwareupdate', 'if [ -f "' + D + '/su-slow" ]; then sleep 30 & echo "$$ $!" > "' + D + '/su-pid"; wait; fi\ncat "' + D + '/su.txt"');
  S('fdesetup', 'echo "FileVault is Off."');
  // A window made into its own app (CK_APP=1): osacompile makes an empty app, and "open -W" runs
  // the fake window with the inputs from args.txt next to it (logged, and kept in the stub folder).
  S('osacompile', '[ "$CK_APP" = 1 ] || exit 1\nlang=; out=\nwhile [ $# -gt 1 ]; do case "$1" in -l) lang=$2; shift 2 ;; -o) out=$2; shift 2 ;; *) shift ;; esac; done\n' +
    'mkdir -p "$out/Contents/MacOS" "$out/Contents/Resources" && : > "$out/Contents/MacOS/applet" && : > "$out/Contents/Resources/applet.icns"\n' +
    'echo "$lang ${1##*/} ${out##*/}" >> "' + D + '/osacompile.log"');
  S('codesign', 'echo "$*" >> "' + D + '/codesign.log"');
  S('open', 'if [ "$1" = -W ] && [ "$2" = -n ]; then app="$3"; d="${app%/*}"; n="${app##*/}"; a=()\n' +
    '  while IFS= read -r l; do a[${#a[@]}]="$l"; done < "$d/args.txt"\n' +
    '  cp "$d/args.txt" "' + D + '/args-$n.txt"; cmp -s "$d/$n/Contents/Resources/applet.icns" "$CK_ICON" && echo "$n" >> "' + D + '/icon.log"\n' +
    '  case "$n" in "Computer Check-Up.app") exec "' + posix(process.execPath) + '" "$CK_FAKE_WINDOW" "${a[@]:0:5}" start ;;\n' +
    '    *) exec "' + posix(process.execPath) + '" "$CK_FAKE_WINDOW" "${a[@]:0:6}" ;; esac\nfi\n' +
    'echo "$*" >> "' + D + '/open.log"');
  // Internet: the "are you online" page answers Success, unless the stub folder says offline.
  // Anything else fails as with no connection.
  S('curl', 'echo "curl $*" >> "' + D + '/curl.log"\ncase "$*" in *"$CHECKUP_NET_URL"*) [ -f "' + D + '/offline" ] && exit 6; echo "<BODY>Success</BODY>"; exit 0 ;; esac\nexit 6');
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
    CHECKUP_NET_URL: 'http://net.test/check', CHECKUP_INDEX_FILE: 'none', CHECKUP_BACKUP_DIR: posix(path.join(dir, 'Shared')), CHECKUP_UPDATE_TIMEOUT: '20', CHECKUP_SU_TIMEOUT: '20',
    CHECKUP_OPEN_WAIT: '0', CHECKUP_USER: 'pat', TZ: 'UTC', LC_ALL: 'C',
    CK_ICON: posix(path.join(KIT, APP, 'Contents', 'Resources', 'AppIcon.icns'))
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
    // The Start Check-Up app on the stick, and running it as macOS would (no Terminal, no input).
    addApp: () => { for (const p of [LAUNCHER, path.join(APP, 'Contents', 'Info.plist'), path.join(APP, 'Contents', 'Resources', 'AppIcon.icns')]) { fs.mkdirSync(path.dirname(path.join(kit, p)), { recursive: true }); fs.copyFileSync(path.join(KIT, p), path.join(kit, p)); } },
    runApp: (env) => spawnSync(bashPath, ['-c', 'export PATH="$CK_BIN:$PATH"; bash "$CK_APP_EXE" < /dev/null'],
      { env: Object.assign({}, baseEnv, { CK_APP_EXE: posix(path.join(kit, LAUNCHER)) }, env || {}), encoding: 'utf8', timeout: 170000 }),
    dialogAnswers: (...l) => write(path.join(stub, 'dialog-answers.txt'), l.join('\n') + '\n'),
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
    assert.match(c.stdout, /The check-up window could not open, so the steps are asked here instead\.\n +\(What macOS said: Cannot open the window\)\n/);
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

test('where JavaScript for Automation cannot start (a MobileDevice part made for a newer macOS): the AppleScript window, said plainly, and recorded', { skip }, () => {
  const mac = makeMac();
  try {
    // A Chrome profile, so there are browser extensions that cannot be read.
    fs.mkdirSync(path.join(mac.dir, 'home', 'Library', 'Application Support', 'Google', 'Chrome', 'Default'), { recursive: true });
    const steps = [{ plan: ['pre', 'Pat Smith', 'Pat\'s Mac'] }, { plan: ['update', '', 'Pat\'s Mac'] }, { close: true }];
    const r = mac.run(['--start', '--data', posix(mac.data)], '', { CK_JXA: 'broken', CK_FAKE_STEPS: JSON.stringify(steps) });
    assert.equal(r.status, 64, r.stderr + r.stdout);
    assert.match(r.stdout, /The check-up window is open\./);
    // The same window and page, through AppleScript; window.js is not tried, and nothing else
    // tried JavaScript for Automation after the first check said it does not start.
    assert.deepEqual(mac.log('osascript-window'), []);
    assert.equal(mac.log('osascript-applescript').length, 1);
    assert.match(mac.log('osascript-applescript')[0], /^start-window\.applescript \S+\/collect\/mac-update\/start\.html \S+\/start\/start\.json \S+\/start - choose$/);
    assert.deepEqual(mac.log('jxa-while-broken'), []);
    assert.deepEqual(mac.log('window-calls').map((l) => l.split(' ')[0]), ['start'], 'no update window');

    // Said once in the window, plainly, before anything else.
    const seen = mac.seen('start');
    assert.equal(seen[0].t, 'notice');
    assert.equal(seen[0].title, 'A part of macOS is not working');
    assert.match(seen[0].message, /^This Mac's part for iPhones and iPads \(MobileDevice\) was made for a newer macOS/);
    assert.match(seen[0].message, /BEFORE and AFTER still work, and the report says how to fix it\.$/);
    assert.equal(seen.filter((m) => m.t === 'notice').length, 1);

    // BEFORE works, and records it; the checks that need it say why they were not done.
    assert.ok(seen.some((m) => m.t === 'done'));
    const before = JSON.parse(fs.readFileSync(path.join(mac.caseDir, mac.visits()[0], 'before.json'), 'utf8'));
    assert.deepEqual([before.os.scripting, before.os.scriptingSaid], ['mobiledevice', 'dyld: Symbol not found: __os_crash_fmt']);
    assert.equal(before.software.appUpdates.reason, 'parts');
    assert.ok(before.errors.includes('Browser extensions: not read, because a part of macOS that this check uses does not start (see Damaged parts of macOS)'), JSON.stringify(before.errors));

    // UPDATE cannot run: the window says why, in words.
    const u = seen.find((m) => m.t === 'update-end');
    assert.equal(u.started, false);
    assert.equal(u.message, 'The update step cannot run on this Mac: its part for iPhones and iPads (MobileDevice) was made for a newer macOS, and it stops a part this step needs. The check-up report says how to fix it. Update the programs by hand for now, then choose AFTER.');

    // And if even that window cannot open: the typed menu, with the reason in words.
    const c = mac.run(['--start', '--data', posix(mac.data)], '3\n\n\n\n\nn\n', { CK_JXA: 'broken', CK_WINDOW: 'fail' });
    assert.equal(c.status, 0, c.stderr + c.stdout);
    assert.match(c.stdout, /The check-up window could not open, so the steps are asked here instead\.\n  This Mac's part for iPhones and iPads \(MobileDevice\) was made for a newer macOS.*\n  \(What macOS said: start-window\.applescript: execution error: Cannot open \(-2700\)\)\n/);
    assert.ok(!/dyld|Referenced from/.test(c.stdout), 'no raw system messages');
    assert.match(c.stdout, /Collecting \(AFTER check-up\)\.\.\./);
    assert.deepEqual(mac.log('jxa-while-broken'), []);
  } finally {
    mac.cleanup();
  }
});

test('each window opens as its own app, made on the Mac: the page copied off the stick, the kit\'s icon, and closing ends the script', { skip }, () => {
  const mac = makeMac();
  try {
    mac.addApp();
    const steps = [{ plan: ['pre', 'Pat Smith', 'Pat\'s Mac'] }, { plan: ['update', '', 'Pat\'s Mac'] }, { close: true }];
    const r = mac.run(['--start', '--data', posix(mac.data)], '', { CK_APP: '1', CK_FAKE_STEPS: JSON.stringify(steps) });
    assert.equal(r.status, 64, r.stderr + r.stdout);
    // Both windows were made into apps on the Mac and opened with open, never through osascript.
    assert.deepEqual(mac.log('osacompile'), ['AppleScript start-window.applescript Computer Check-Up.app', 'JavaScript window.js Update and Clean Up.app']);
    assert.deepEqual(mac.log('icon'), ['Computer Check-Up.app', 'Update and Clean Up.app'], 'each shows the kit\'s icon');
    assert.equal(mac.log('codesign').length, 2, 'sealed again after the icon was set');
    assert.ok(mac.log('codesign').every((l) => /^--force --sign - .*\.app$/.test(l)));
    assert.deepEqual(mac.log('osascript-window'), []);
    assert.deepEqual(mac.log('osascript-applescript'), []);
    assert.deepEqual(mac.log('window-calls').map((l) => l.split(' ').slice(0, 2).join(' ')), ['start start.html', 'update window.html']);
    // Their inputs: the page as a copy in the scratch folder (not on the stick), and the script to
    // watch (a process number).
    const tmp = posix(path.join(mac.dir, 'tmp'));
    const a1 = lines(path.join(mac.stub, 'args-Computer Check-Up.app.txt'));
    assert.equal(a1.length, 6);
    assert.ok(a1[0].startsWith(tmp + '/') && a1[0].endsWith('/start/start.html'), a1[0]);
    assert.deepEqual(a1.slice(3, 5), ['-', 'choose']);
    assert.match(a1[5], /^\d+$/);
    const a2 = lines(path.join(mac.stub, 'args-Update and Clean Up.app.txt'));
    assert.equal(a2.length, 7);
    assert.ok(a2[0].startsWith(tmp + '/') && a2[0].endsWith('/window/window.html'), a2[0]);
    assert.deepEqual([a2[3], a2[5]], ['-', 'update']);
    assert.match(a2[6], /^\d+$/);
    assert.ok(fs.existsSync(path.join(mac.caseDir, mac.visits()[0], 'update.json')));
    assert.deepEqual(mac.leftovers(), [], 'the apps and the scratch folder are removed');
  } finally {
    mac.cleanup();
  }
});

test('the Start Check-Up app: no Terminal and no typed menu; where the window cannot open, Mac dialogs run BEFORE, UPDATE and AFTER', { skip }, () => {
  const mac = makeMac();
  try {
    mac.addApp();
    // The window is off (as where it cannot open); the update window opens as usual.
    mac.dialogAnswers('BEFORE check-up', 'Pat "PJ" Smith', 'Pat\'s laptop', 'Open the report',
      'Update and clean up',
      'AFTER check-up', 'Pat "PJ" Smith', 'Pat\'s laptop', 'Cleaned the fans', 'Close');
    const r = mac.runApp({ CHECKUP_NO_WINDOW: '1' });
    assert.equal(r.status, 0, r.stderr + r.stdout);
    assert.equal(r.stdout + r.stderr, '', 'nothing is written where a Terminal would show it');
    const said = fs.readFileSync(path.join(mac.dir, 'tmp', 'checkup-start.log'), 'utf8');
    assert.ok(!/Which is this|\[default/.test(said), 'no typed menu:\n' + said);
    const d = mac.log('dialogs');
    const lists = d.filter((l) => /choose from list/.test(l));
    assert.equal(lists.length, 4, d.join('\n'));
    assert.match(lists[0], /There is no check-up of this Mac on this stick yet\. Start with BEFORE, before you change anything\..*default items \{"BEFORE check-up"\}/);
    assert.match(lists[1], /This Mac's BEFORE check-up is from \d{4}-\d\d-\d\d at \d\d:\d\d\. What would you like to do\?.*default items \{"Update and clean up"\}/);
    assert.match(lists[2], /default items \{"AFTER check-up"\}/);
    assert.ok(lists.every((l) => /OK button name "Continue" cancel button name "Close"/.test(l)));
    // Names typed in a dialog come back as its default, quotes and all.
    assert.ok(d.some((l) => l.includes('default answer "Pat \\"PJ\\" Smith"')), 'the owner\'s name, quoted safely');
    assert.deepEqual(d.filter((l) => /buttons \{"Stop"\}/.test(l)).map((l) => /Checking this Mac \((\w+) check-up\)/.exec(l)[1]), ['BEFORE', 'AFTER']);
    assert.ok(d.some((l) => /"BEFORE check-up saved".*buttons \{"Close", "Open the report"\}/.test(l)));
    assert.ok(d.some((l) => /"AFTER check-up saved"/.test(l)));
    assert.ok(d.every((l) => /with title "Computer Check-Up"/.test(l)));
    // What was saved: one visit with BEFORE, the update step and AFTER, as from the window.
    assert.equal(mac.visits().length, 1);
    const visit = path.join(mac.caseDir, mac.visits()[0]);
    assert.deepEqual(JSON.parse(fs.readFileSync(path.join(visit, 'before.json'), 'utf8')).visit, { owner: 'Pat "PJ" Smith', nickname: 'Pat\'s laptop', notes: [] });
    assert.ok(fs.existsSync(path.join(visit, 'update.json')));
    assert.deepEqual(JSON.parse(fs.readFileSync(path.join(visit, 'after.json'), 'utf8')).visit.notes, ['Cleaned the fans']);
    assert.deepEqual(mac.log('open').filter((l) => /Open report\.html$/.test(l)).length, 1, 'the report opened once, when asked');
    assert.deepEqual(mac.leftovers().filter((n) => n !== 'checkup-start.log'), [], 'the scratch folder is removed');
  } finally {
    mac.cleanup();
  }
});

test('Mac dialogs: Stop keeps nothing, UPDATE and AFTER need a BEFORE first, Cancel goes back, and the app alone says where the kit is', { skip }, () => {
  const mac = makeMac();
  try {
    mac.addApp();
    // Stop while the check-up runs (a slow update check keeps it running).
    write(path.join(mac.stub, 'su-slow'), '');
    write(path.join(mac.stub, 'press-stop'), '');
    mac.dialogAnswers('Update and clean up', 'OK', 'AFTER check-up', 'OK', 'BEFORE check-up', 'CANCEL', 'BEFORE check-up', '', '', 'OK');
    const r = mac.runApp({ CHECKUP_NO_WINDOW: '1' });
    assert.equal(r.status, 0, r.stderr + r.stdout);
    const d = mac.log('dialogs');
    assert.ok(d.some((l) => /"Do the BEFORE check-up first".*The update step uses what the BEFORE check-up found/.test(l)));
    assert.ok(d.some((l) => /"Do the BEFORE check-up first".*AFTER compares this Mac with its BEFORE check-up/.test(l)));
    assert.equal(d.filter((l) => /Owner's name/.test(l)).length, 2, 'Cancel at the owner\'s name went back to the choice');
    assert.ok(d.some((l) => /"The check-up was stopped".*"Nothing was saved\."/.test(l)), d.join('\n'));
    assert.deepEqual(mac.visits(), [], 'nothing kept of a stopped check-up');
    assert.deepEqual(mac.leftovers().filter((n) => n !== 'checkup-start.log'), []);

    // The app copied alone (or opened from a temporary copy): a dialog says where it belongs.
    const alone = path.join(mac.dir, 'alone');
    fs.mkdirSync(path.join(alone, APP, 'Contents', 'MacOS'), { recursive: true });
    fs.copyFileSync(path.join(KIT, LAUNCHER), path.join(alone, LAUNCHER));
    fs.rmSync(path.join(mac.stub, 'dialogs.log'));
    const a = mac.runApp({ CK_APP_EXE: posix(path.join(alone, LAUNCHER)) });
    assert.equal(a.status, 1);
    assert.equal(a.stdout + a.stderr, '');
    assert.deepEqual(mac.log('dialogs').map((l) => /Start Check-Up cannot find the rest of the kit\./.test(l)), [true]);
  } finally {
    mac.cleanup();
  }
});

test('no internet: the window is told, the dialogs offer Check again or going on without it, and nothing online is asked', { skip }, () => {
  const mac = makeMac();
  try {
    mac.addApp();
    write(path.join(mac.stub, 'offline'), '');
    const w = mac.run(['--start', '--data', posix(mac.data)], '', { CK_FAKE_STEPS: JSON.stringify([{ net: true }, { close: true }]) });
    assert.equal(w.status, 64, w.stderr + w.stdout);
    assert.deepEqual(mac.seen('start').filter((m) => m.t === 'net'), [{ t: 'net', ok: false }]);

    mac.dialogAnswers('BEFORE check-up', 'Continue without internet', '', '', 'Close', 'Update and clean up', 'CANCEL');
    const r = mac.runApp({ CHECKUP_NO_WINDOW: '1' });
    assert.equal(r.status, 0, r.stderr + r.stdout);
    const d = mac.log('dialogs');
    assert.ok(d.some((l) => /"This Mac is not connected to the internet".*without the internet it can.*buttons \{"Continue without internet", "Check again"\}/.test(l)), d.join('\n'));
    assert.ok(d.some((l) => /"Updates need the internet\..*buttons \{"Cancel", "Check again"\}/.test(l)), d.join('\n'));
    const before = JSON.parse(fs.readFileSync(path.join(mac.caseDir, mac.visits()[0], 'before.json'), 'utf8'));
    assert.deepEqual([before.updates.scanned, before.updates.scanError], [false, 'Not connected to the internet']);
    assert.ok(!fs.existsSync(path.join(mac.caseDir, mac.visits()[0], 'update.json')), 'UPDATE was cancelled');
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

test('the Start Check-Up app: a script app that runs natively on either chip, stays out of the Dock, and opens no Terminal', () => {
  assert.ok(!fs.existsSync(path.join(KIT, 'Computer Check-Up', 'Start Check-Up.command')), 'no Terminal launcher');
  const plist = fs.readFileSync(path.join(KIT, APP, 'Contents', 'Info.plist'), 'utf8');
  const key = (k) => new RegExp('<key>' + k + '</key>\\s*([\\s\\S]*?)\\s*(?=<key>|</dict>)').exec(plist)[1];
  assert.equal(key('CFBundleExecutable'), '<string>Start Check-Up</string>');
  assert.equal(key('CFBundlePackageType'), '<string>APPL</string>');
  assert.equal(key('CFBundleIconFile'), '<string>AppIcon</string>');
  assert.equal(key('LSUIElement'), '<true/>');
  assert.equal(key('LSMinimumSystemVersion'), '<string>10.9</string>');
  assert.match(key('LSArchitecturePriority'), /^<array>\s*<string>arm64<\/string>\s*<string>x86_64<\/string>\s*<\/array>$/, 'Apple silicon first: no Rosetta needed');
  assert.ok(!/@|\.local\b/i.test(plist), 'no address or computer name in the app');
  for (const who of [os.userInfo().username, os.hostname()]) if (who && who.length >= 4) assert.ok(!plist.toLowerCase().includes(who.toLowerCase()), 'nothing about this computer or its user in the app');
  const icns = fs.readFileSync(path.join(KIT, APP, 'Contents', 'Resources', 'AppIcon.icns'));
  assert.equal(icns.subarray(0, 4).toString('latin1'), 'icns');
  assert.equal(icns.readUInt32BE(4), icns.length);
  const exe = fs.readFileSync(path.join(KIT, LAUNCHER), 'utf8');
  assert.match(exe, /^#!\/bin\/bash\n/);
  assert.match(exe, /\nexec \/bin\/bash \.\/collect\/assess-mac\.sh --start --gui > "\$LOG" 2>&1 < \/dev\/null\n$/);
  assert.ok(!/Terminal|\bread\b|osascript -l/.test(exe.replace(/^#.*$/gm, '')), 'asks nothing in a Terminal');
  const attrs = fs.readFileSync(path.join(ROOT, '.gitattributes'), 'utf8');
  assert.match(attrs, /^kit\/\*\/\*\.app\/\*\* text eol=lf$/m);
  assert.match(attrs, /^\*\.icns binary$/m);
});

test('start window files: plain ASCII scripts with LF line ends; the page loads nothing from the internet and sets Mac data as text only', () => {
  for (const f of ['collect/assess-mac.sh', 'collect/update-mac.sh', 'collect/mac-update/window.js', 'collect/mac-update/start-window.applescript', 'collect/mac-update/jxa-check.js', 'collect/mac-update/extensions.js', 'collect/mac-update/window-app.sh', LAUNCHER, path.join(APP, 'Contents', 'Info.plist'), 'tools/make-mac-icon.sh', 'tools/make-mac-icon.applescript']) {
    const b = fs.readFileSync(f.startsWith('tools/') ? path.join(ROOT, f) : path.join(KIT, f));
    assert.ok(!b.some((x) => x > 126 || (x < 32 && x !== 10 && !(x === 9 && f.endsWith('.plist')))), f + ' is plain ASCII with LF line ends');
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
    'Open the report', 'Update and clean up', 'Opening the update window', 'The update window is open', 'Update step finished', 'The update window was closed', 'Stop the check-up?',
    'The update step could not start', 'The update step could not finish']) {
    assert.ok(html.includes(w), w);
  }
  // window.js stays free of running commands, and still starts the update window as before.
  assert.ok(!/doShellScript|NSAppleScript|executeAndReturnError|\.system\(/.test(window));
  assert.equal((window.match(/\$\.NSTask/g) || []).length, 1, 'screencapture for previews is the only command');
  // The AppleScript window runs three fixed commands: kill -0 or ps (is assess-mac.sh still
  // there?, with a number) and screencapture for previews, with the picture's path quoted. It puts
  // the page's data in as JSON text only, and turns on the title channel the page then uses.
  const as = fs.readFileSync(path.join(COLLECT, 'mac-update', 'start-window.applescript'), 'utf8');
  assert.deepEqual([...as.matchAll(/do shell script ([^\n]*)/g)].map((m) => m[1]), [
    '"/usr/sbin/screencapture -x -o -l" & ((theWin\'s windowNumber()) as integer) & " " & quoted form of previewPath',
    '"/bin/kill -0 " & watchPid',
    '"/bin/ps -o ppid= -p " & myPid & " | /usr/bin/tr -d \' \'") is "1" then set quitting to true']);
  assert.match(as, /set watchPid to \(item 6 of args\) as integer/);
  assert.match(as, /property watchPid : 0\n/);
  assert.ok(!/run script|load script|NSTask|NSAppleScript|\btell application\b/.test(as));
  assert.match(as, /set boot to "window\.CK_TITLE_HOST = true; window\.CK_DATA = " & \(my jsSafe\(pageData\)\) & ";"/);
  assert.match(as, /if not \(\(pageData's hasPrefix:"\{"\) as boolean\) then error/);
  assert.match(html, /\|\| window\.CK_TITLE_HOST === true;/);
  // Opened as an app, macOS sometimes says a window in front is hidden, and WebKit then draws
  // nothing. Both windows turn that check off, and as apps give way to osascript where they can't.
  assert.match(window, /web\._setWindowOcclusionDetectionEnabled\(false\)/);
  assert.match(window, /if \(AS_APP && !\$\.WKWebView\.instancesRespondToSelector\('_setWindowOcclusionDetectionEnabled:'\)\) \{[^}]*\$\.exit\(3\);/);
  assert.match(as, /theWeb's setValue:false forKey:"windowOcclusionDetectionEnabled"/);
  assert.match(as, /if asApp and not \(\(current application's WKWebView's instancesRespondToSelector:"_setWindowOcclusionDetectionEnabled:"\) as boolean\) then return ""/);
});

test('the start page talks to either window: script messages, and its last few messages in the title', () => {
  const html = fs.readFileSync(path.join(COLLECT, 'mac-update', 'start.html'), 'utf8');
  const hostExpr = /var HOST = ([^\n]*);\n/.exec(html)[1];
  const sendSrc = /\n  (function send\(msg\) \{[\s\S]*?\n  \})\n/.exec(html)[1];
  const page = (win) => {
    const ctx = { document: { title: '' }, S: { seq: 0, sent: [] }, JSON };
    ctx.window = Object.assign({}, win);
    vm.runInNewContext('var HOST = ' + hostExpr + ';\n' + sendSrc, ctx);
    return ctx;
  };
  const titled = (ctx) => (ctx.document.title.indexOf('CKMSG ') === 0 ? JSON.parse(ctx.document.title.slice(6)) : null);

  // The AppleScript window: no script messages; the page is told the title is read.
  const a = page({ CK_TITLE_HOST: true });
  assert.equal(a.HOST, true, 'a real window, not the demo');
  for (let i = 1; i <= 8; i++) a.send({ type: i === 1 ? 'ready' : 'open' });
  // The last six, in order, so that a look every fifth of a second misses none.
  assert.deepEqual(titled(a).map((m) => m.seq), [3, 4, 5, 6, 7, 8]);
  a.send({ type: 'start', plan: { phase: 'pre', owner: 'Pat Smith', nickname: 'Pat\'s Mac', notes: [] } });
  assert.deepEqual(titled(a).slice(-1), [{ type: 'start', plan: { phase: 'pre', owner: 'Pat Smith', nickname: 'Pat\'s Mac', notes: [] }, seq: 9 }]);

  // window.js: script messages, and the same list in the title.
  const posted = [];
  const b = page({ webkit: { messageHandlers: { checkup: { postMessage: (m) => posted.push(JSON.parse(JSON.stringify(m))) } } } });
  assert.equal(b.HOST, true);
  assert.equal(b.send({ type: 'ready' }), true);
  assert.deepEqual(posted, [{ type: 'ready', seq: 1 }]);
  assert.deepEqual(titled(b), [{ type: 'ready', seq: 1 }]);

  // Opened in a browser (no window): the demo. Only exactly true counts.
  assert.equal(page({}).HOST, false);
  assert.equal(page({ CK_TITLE_HOST: 'yes' }).HOST, false);

  // window.js reads a list in the title as well as one message (the update page still sends one).
  const js = fs.readFileSync(path.join(COLLECT, 'mac-update', 'window.js'), 'utf8');
  assert.match(js, /if \(Object\.prototype\.toString\.call\(got\) === '\[object Array\]'\) got\.forEach\(function \(one\) \{ onMessage\(one\); \}\);\n\s+else onMessage\(got\);/);
});
