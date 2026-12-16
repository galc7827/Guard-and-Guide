'use strict';
/*
 * The Mac update step (collect/update-mac.sh, collect/mac-update/helper.js) and its menu entry in
 * collect/assess-mac.sh. Runs under bash with a fake Mac: a test root holding the Applications
 * folders, a fake Homebrew and a fake Microsoft AutoUpdate that log what they are asked, and stub
 * versions of the macOS tools. JavaScript for Automation is not available off a Mac, so the
 * osascript stub runs the helper under node. On Windows this needs Git Bash. It proves the
 * choices, the commands run, the safety checks and the saved log, not real macOS behavior (the
 * window itself is checked on a real Mac).
 */
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const vm = require('vm');
const { spawnSync } = require('child_process');
const Engine = require('../apps/core/app/engine.js');

const ROOT = path.join(__dirname, '..');
const HELPER = path.join(ROOT, 'apps', 'core', 'collect', 'mac-update', 'helper.js');

function findBash() {
  if (process.platform !== 'win32') return '/bin/bash';
  const cands = [process.env.ProgramFiles, process.env['ProgramFiles(x86)'], process.env.LOCALAPPDATA && path.join(process.env.LOCALAPPDATA, 'Programs')]
    .filter(Boolean).map((d) => path.join(d, 'Git', 'bin', 'bash.exe'));
  return cands.find((p) => fs.existsSync(p)) || null;
}
const bashPath = findBash();
const skip = !bashPath && 'bash not found';
// Path as bash sees it (C:\x\y -> /c/x/y under Git Bash).
const posix = (p) => (process.platform === 'win32' ? p.replace(/\\/g, '/').replace(/^([A-Za-z]):/, (m, d) => '/' + d.toLowerCase()) : p);
function write(file, text, mode) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, text.replace(/\r\n/g, '\n'), mode ? { mode } : undefined);
}
const readJson = (file) => JSON.parse(fs.readFileSync(file, 'utf8'));
const lines = (file) => (fs.existsSync(file) ? fs.readFileSync(file, 'utf8').split('\n').filter(Boolean) : []);
const infoPlist = (id, ver) => '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0">\n<dict>\n\t<key>CFBundleIdentifier</key>\n\t<string>' + id +
  '</string>\n\t<key>CFBundleShortVersionString</key>\n\t<string>' + ver + '</string>\n</dict>\n</plist>\n';
const LS = String.fromCharCode(0x2028);
const US = String.fromCharCode(31);

// What the BEFORE check-up found. Paths: location null = /Applications, a folder inside it, or
// "user" for the signed-in user's own Applications folder.
const APPS = [
  { name: 'Safari', version: '26.1', bundleId: 'com.apple.Safari', signer: 'Apple', location: null },
  { name: 'Things3', version: '3.20', bundleId: 'com.culturedcode.ThingsMac', signer: 'App Store', location: null },
  { name: 'Google Chrome', version: '119.0', bundleId: 'com.google.Chrome', signer: 'Developer ID: Google LLC', location: null },
  { name: 'MacKeeper', version: '5.9.2', bundleId: 'com.mackeeper.MacKeeper', signer: 'unsigned', location: null },
  { name: 'TeamViewer', version: '15.2', bundleId: 'com.teamviewer.TeamViewer', signer: 'Developer ID: TeamViewer', location: null },
  { name: 'Microsoft Word', version: '16.80', bundleId: 'com.microsoft.Word', signer: 'Developer ID: Microsoft Corporation', location: null },
  { name: 'Firefox', version: '120.0', bundleId: 'org.mozilla.firefox', signer: 'Developer ID: Mozilla Corporation', location: null },
  { name: 'zoom.us', version: '6.4.0', bundleId: 'us.zoom.xos', signer: 'Developer ID: Zoom', location: null },
  { name: 'Pat\'s Tool & Co', version: '1.0', bundleId: 'com.example.tool', signer: 'unsigned', location: null },
  { name: 'Adobe Acrobat', version: '24.0', bundleId: 'com.adobe.Acrobat.Pro', signer: 'Developer ID: Adobe Inc.', location: '/Applications/Adobe Acrobat DC' },
  { name: 'Spotify', version: '1.2.10', bundleId: 'com.spotify.client', signer: 'Developer ID: Spotify', location: 'user' },
  { name: 'Ghost', version: '1.0', bundleId: 'com.example.ghost', signer: 'unsigned', location: null }
];
// On disk: everything but Ghost (removed since the BEFORE check-up); Chrome has updated itself a bit.
const ON_DISK = {
  'Applications/Safari.app': ['com.apple.Safari', '26.1'],
  'Applications/Things3.app': ['com.culturedcode.ThingsMac', '3.20'],
  'Applications/Google Chrome.app': ['com.google.Chrome', '120.0.1'],
  'Applications/MacKeeper.app': ['com.mackeeper.MacKeeper', '5.9.2'],
  'Applications/TeamViewer.app': ['com.teamviewer.TeamViewer', '15.2'],
  'Applications/Microsoft Word.app': ['com.microsoft.Word', '16.80'],
  'Applications/Firefox.app': ['org.mozilla.firefox', '120.0'],
  'Applications/zoom.us.app': ['us.zoom.xos', '6.4.0'],
  'Applications/Pat\'s Tool & Co.app': ['com.example.tool', '1.0'],
  'Applications/Adobe Acrobat DC/Adobe Acrobat.app': ['com.adobe.Acrobat.Pro', '24.0'],
  'Users/pat/Applications/Spotify.app': ['com.spotify.client', '1.2.10']
};
function before() {
  return {
    schema: 'checkup/1', phase: 'pre', platform: 'macos', collectedAt: '2026-12-01T10:00:00Z',
    device: { computerName: 'Test Mac', marketingName: 'Mac mini (2024)', modelId: 'Mac16,10' },
    os: { name: 'macOS', version: '26.1' },
    updates: { scanned: true, pending: [{ label: 'macOS Tahoe 26.2-25C56', title: 'macOS Tahoe 26.2', version: '26.2', restart: true }] },
    software: { apps: APPS.map((a) => Object.assign({ icon: null }, a)), launchItems: [], plugins: ['Flash Player.plugin'] }
  };
}

// Homebrew's answers. zoom is listed by --greedy but the app has already updated itself; the
// pinned formula and the odd name are left out.
const OUTDATED = {
  formulae: [{ name: 'git', installed_versions: ['2.40.0'], current_version: '2.47.1', pinned: false },
    { name: 'pinned-thing', installed_versions: ['1.0'], current_version: '2.0', pinned: true }],
  casks: [{ name: 'google-chrome', installed_versions: ['119.0'], current_version: '131.0.2' },
    { name: 'zoom', installed_versions: ['5.0'], current_version: '6.3.0,47000' },
    { name: 'evil' + LS + 'name;rm', installed_versions: [], current_version: '9' }]
};
const CASKS = {
  casks: [{ token: 'google-chrome', name: ['Google Chrome'], artifacts: [{ app: ['Google Chrome.app'] }] },
    { token: 'zoom', name: ['Zoom'], artifacts: [{ pkg: ['zoomusInstallerFull.pkg'] }, { uninstall: [{ delete: ['/Applications/zoom.us.app'] }] }] }]
};
// Homebrew's public list (formulae.brew.sh/api/cask.json), a few entries.
const INDEX = [
  { token: 'firefox', version: '133.0', artifacts: [{ app: ['Firefox.app'] }, { uninstall: [{ quit: 'org.mozilla.firefox' }] }], depends_on: { macos: { '>=': ['10.15'] } } },
  { token: 'firefox@esr', version: '128.5.0esr', artifacts: [{ app: ['Firefox.app'] }] },
  { token: 'adobe-acrobat-pro', version: '25.001.20000', artifacts: [{ app: ['Adobe Acrobat DC/Adobe Acrobat.app'] }] },
  { token: 'spotify', version: '1.2.50.335,abc', artifacts: [{ app: ['Spotify.app'] }], depends_on: { macos: { '>=': ['99'] } } },
  { token: 'google-chrome', version: '131.0.2', artifacts: [{ app: ['Google Chrome.app'] }] },
  { token: 'mackeeper-old', version: '99', artifacts: [{ app: ['MacKeeper.app'] }], deprecated: true },
  { token: 'bad token;x', version: '99', artifacts: [{ app: ['TeamViewer.app'] }] }
];
const ESC = String.fromCharCode(27);
const MAU_LIST = ESC + '[2KChecking for updates...\n' + ESC + '[2KUpdates available:\n\tMSWD2019\tMicrosoft Word\t16.90.24120731\n\tMSau04\tMicrosoft AutoUpdate\t4.78\n';
const SU_LIST = 'Software Update Tool\n\nFinding available software\nSoftware Update found the following new or updated software:\n' +
  '* Label: macOS Tahoe 26.2-25C56\n\tTitle: macOS Tahoe 26.2, Version: 26.2, Size: 3000000KiB, Recommended: YES, Action: restart, \n' +
  '* Label: macOS Tahoe 27.0-26A1\n\tTitle: macOS Tahoe 27, Version: 27.0, Size: 15000000KiB, Recommended: YES, Action: restart, \n' +
  '* Label: Safari26.2\n\tTitle: Safari, Version: 26.2, Size: 200000KiB, Recommended: YES, \n';

// A fake Mac with the kit copied to a fake stick. run(script, args, input, env) runs one of the
// kit's scripts under bash.
function makeMac(opts) {
  opts = opts || {};
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'checkup-macupd-'));
  const stub = path.join(dir, 'stub');
  const bin = path.join(dir, 'bin');
  const root = path.join(dir, 'root');
  const kit = path.join(dir, 'stick');
  const D = posix(stub);
  const S = (name, body) => write(path.join(bin, name), '#!/bin/bash\n' + body + '\n', 0o755);

  for (const f of ['assess-mac.sh', 'update-mac.sh', 'rules.json']) write(path.join(kit, 'collect', f), fs.readFileSync(path.join(ROOT, 'apps', 'core', 'collect', f), 'utf8'));
  for (const f of fs.readdirSync(path.join(ROOT, 'apps', 'core', 'collect', 'mac-update'))) write(path.join(kit, 'collect', 'mac-update', f), fs.readFileSync(path.join(ROOT, 'apps', 'core', 'collect', 'mac-update', f), 'utf8'));

  for (const [rel, [id, ver]] of Object.entries(ON_DISK)) {
    write(path.join(root, rel, 'Contents', 'Info.plist'), infoPlist(id, ver));
    write(path.join(root, rel, 'Contents', 'MacOS', 'app'), 'bin');
  }
  fs.mkdirSync(path.join(root, 'Users', 'pat', '.Trash'), { recursive: true });

  write(path.join(stub, 'outdated.json'), JSON.stringify(OUTDATED));
  write(path.join(stub, 'casks.json'), JSON.stringify(CASKS));
  write(path.join(stub, 'index.json'), JSON.stringify(INDEX));
  write(path.join(stub, 'mau.txt'), MAU_LIST);
  write(path.join(stub, 'su.txt'), SU_LIST);
  write(path.join(stub, 'ps.txt'), '/sbin/launchd\n/usr/libexec/logd\n');
  // Updating Chrome and Word changes the version in their Info.plist; removing Zoom removes it.
  const R = '"$CHECKUP_ROOT"';
  write(path.join(stub, 'upgrade-google-chrome.sh'), 'cp "$CK_STUB/chrome-new.plist" ' + R + '"/Applications/Google Chrome.app/Contents/Info.plist"\necho "==> Upgrading google-chrome"');
  write(path.join(stub, 'chrome-new.plist'), infoPlist('com.google.Chrome', '131.0.2'));
  write(path.join(stub, 'uninstall-zoom.sh'), 'rm -rf ' + R + '/Applications/zoom.us.app\necho "==> Uninstalling Cask zoom"');
  write(path.join(stub, 'mau-install.sh'), 'cp "$CK_STUB/word-new.plist" ' + R + '"/Applications/Microsoft Word.app/Contents/Info.plist"');
  write(path.join(stub, 'word-new.plist'), infoPlist('com.microsoft.Word', '16.90.24120731'));
  if (opts.setup) opts.setup({ stub, root });

  // Homebrew and Microsoft AutoUpdate: log every call (with the settings that keep them from
  // asking for a password), answer from the stub folder.
  write(path.join(root, 'opt', 'homebrew', 'bin', 'brew'), '#!/bin/bash\nD="$CK_STUB"\n' +
    'echo "$* | NONINTERACTIVE=$NONINTERACTIVE SUDO_ASKPASS=$SUDO_ASKPASS" >> "$D/brew.log"\n' +
    'case "$1" in\n  outdated) cat "$D/outdated.json" ;;\n  info) cat "$D/casks.json" ;;\n' +
    '  upgrade|uninstall)\n    for a; do id="$a"; done\n    [ -f "$D/$1-$id.sh" ] && . "$D/$1-$id.sh"\n' +
    '    [ -f "$D/$1-$id.out" ] && cat "$D/$1-$id.out"\n    rc=0; [ -f "$D/$1-$id.rc" ] && rc=$(cat "$D/$1-$id.rc")\n    exit $rc ;;\n' +
    '  *) exit 1 ;;\nesac\n', 0o755);
  write(path.join(root, 'Library', 'Application Support', 'Microsoft', 'MAU2.0', 'Microsoft AutoUpdate.app', 'Contents', 'MacOS', 'msupdate'),
    '#!/bin/bash\nD="$CK_STUB"\necho "$*" >> "$D/mau.log"\ncase "$1" in\n  --list) cat "$D/mau.txt" ;;\n' +
    '  --install) [ -f "$D/mau-install.sh" ] && . "$D/mau-install.sh"; [ -f "$D/mau-install.out" ] && cat "$D/mau-install.out"; echo "Done" ;;\nesac\n', 0o755);

  // JavaScript for Automation runs under node; "osascript -e" is Finder moving an app to the Trash.
  // Test hooks: CK_FAIL_MODE makes one helper mode fail; stub/extra-tasks.txt is added to the
  // helper's task list (as if the helper had been fooled).
  S('osascript', 'if [ "$1" = -l ] && [ "$2" = JavaScript ]; then f="$3"; shift 3\n' +
    '  [ -n "$CK_FAIL_MODE" ] && [ "$3" = "$CK_FAIL_MODE" ] && exit 1\n' +
    '  "' + posix(process.execPath) + '" "$f" "$@"; rc=$?\n' +
    '  [ "$1" = -o ] && [ "$3" = tasks ] && [ -f "' + D + '/extra-tasks.txt" ] && cat "' + D + '/extra-tasks.txt" >> "$2"\n  exit $rc\nfi\n' +
    'if [ "$1" = -e ]; then\n  for a; do last="$a"; done\n  echo "$last" >> "' + D + '/finder.log"\n' +
    '  [ -f "' + D + '/finder-cancel" ] && { echo "execution error: User canceled. (-128)" >&2; exit 1; }\n' +
    '  mv "$last" "$CHECKUP_ROOT/Users/pat/.Trash/" && exit 0\nfi\nexit 1');
  S('sw_vers', 'case "$1" in -productVersion) echo "${CK_OS:-26.1}" ;; -buildVersion) echo 25B78 ;; *) echo macOS ;; esac');
  S('scutil', 'echo "Test Mac"');
  S('system_profiler', 'exit 0');
  S('ioreg', 'echo \'    "IOPlatformUUID" = "ABCD1234-EF56-7890-ABCD-1234567890AB"\'');
  S('id', 'case "$*" in -u|"-u pat") echo 501 ;; -un) echo pat ;; *) exit 1 ;; esac');
  S('softwareupdate', 'echo "$*" >> "' + D + '/su.log"; cat "' + D + '/su.txt"');
  // The app list for the open-app check; "ps -A -o pid= -o ppid=" (used where there is no
  // pgrep) lists the real processes from /proc.
  S('ps', 'case "$*" in *ppid=*) awk \'/^PPid:/ { f = FILENAME; gsub(/[^0-9]/, "", f); print f, $2; nextfile }\' /proc/[0-9]*/status 2>/dev/null; exit 0 ;; esac\n' +
    'cat "' + D + '/ps.txt"');
  S('open', 'echo "$*" >> "' + D + '/open.log"');
  S('curl', 'case "$*" in *"$CHECKUP_NET_URL"*) [ -f "' + D + '/offline" ] && exit 6; echo Success; exit 0 ;; esac\necho "curl $*" >> "' + D + '/net.log"; exit 6');
  S('PlistBuddy', 'k="${2#Print :}"; f="$3"; [ -f "$f" ] || exit 1\n' +
    'v=$(tr -d "\\n" < "$f" | sed -n "s/.*<key>$k<\\/key>[[:space:]]*<string>\\([^<]*\\)<\\/string>.*/\\1/p")\n[ -n "$v" ] || exit 1\necho "$v"');

  const data = path.join(kit, 'Check-Ups');
  const visit = path.join(data, 'Test Mac - ABCD1234EF56', '2026-12-01 1000');
  write(path.join(visit, 'before.json'), JSON.stringify(opts.before || before(), null, 1));

  const baseEnv = Object.assign({}, process.env, {
    CK_BIN: posix(bin), CK_STUB: D, CHECKUP_ROOT: posix(root), CHECKUP_USER: 'pat',
    CHECKUP_PLISTBUDDY: posix(path.join(bin, 'PlistBuddy')), CHECKUP_INDEX_FILE: posix(path.join(stub, 'index.json')),
    CHECKUP_NET_URL: 'http://net.test/check', CHECKUP_OPEN_WAIT: '0', CHECKUP_SU_TIMEOUT: '20', CHECKUP_BACKUP_DIR: posix(path.join(dir, 'Shared')), TZ: 'UTC', LC_ALL: 'C'
  });
  const run = (script, args, input, env) => spawnSync(bashPath, ['-c', 'export PATH="$CK_BIN:$PATH"; bash "$CK_SCRIPT" "$@"', 'bash'].concat(args),
    { env: Object.assign({}, baseEnv, { CK_SCRIPT: posix(path.join(kit, 'collect', script)) }, env || {}), encoding: 'utf8', timeout: 120000, input: input || '' });
  const update = (args, env) => run('update-mac.sh', ['--visit', posix(visit), '--nickname', 'Pat\'s Mac'].concat(args), '', env);
  const plan = (p) => { const f = path.join(dir, 'plan.json'); write(f, JSON.stringify(p)); return posix(f); };
  return {
    dir, stub, root, kit, data, visit, run, update, plan,
    log: (name) => lines(path.join(stub, name + '.log')),
    cleanup: () => fs.rmSync(dir, { recursive: true, force: true })
  };
}

const FULL_PLAN = {
  programs: [
    { name: 'Google Chrome', id: 'google-chrome', action: 'update', kind: 'cask' },
    { name: 'git', id: 'git', action: 'update', kind: 'formula' },
    { name: 'Microsoft Word', id: 'MSWD2019', action: 'update', kind: 'msupdate' },
    { name: 'MacKeeper', action: 'remove', kind: 'app', path: '/Applications/MacKeeper.app' },
    { name: 'Zoom', id: 'zoom', action: 'remove', kind: 'cask' },
    // Each of these must be turned away.
    { name: 'Safari', action: 'remove', kind: 'app', path: '/Applications/Safari.app' },
    { name: 'passwd', action: 'remove', kind: 'app', path: '/etc/passwd' },
    { name: 'Sneaky', action: 'remove', kind: 'app', path: '/Applications/../etc/Sneaky.app' },
    { name: 'Other', action: 'remove', kind: 'app', path: '/Users/sam/Applications/Other.app' },
    { name: 'Ghost', action: 'remove', kind: 'app', path: '/Applications/Ghost.app' },
    { name: 'Injected', id: 'foo; rm -rf /', action: 'update', kind: 'cask' },
    { name: 'Firefox', id: 'firefox', action: 'update', kind: 'cask' },
    { name: 'Excel', id: 'XCEL2019', action: 'update', kind: 'msupdate' },
    { name: 'Odd', id: '$(touch x)', action: 'update', kind: 'msupdate' },
    { name: 'TeamViewer', id: 'teamviewer', action: 'remove', kind: 'cask' }
  ],
  macosUpdates: true,
  appStore: true
};

test('update-mac.sh --check-path: only apps directly in the Applications folders, never another account\'s', { skip }, () => {
  const mac = makeMac();
  try {
    const check = (p) => { const r = mac.run('update-mac.sh', ['--check-path', p]); return r.stdout.trim(); };
    for (const p of ['/Applications/MacKeeper.app', '/Applications/Adobe Acrobat DC/Adobe Acrobat.app', '/Users/pat/Applications/Spotify.app']) {
      assert.equal(check(p), 'ok', p);
    }
    const refused = {
      '/etc/passwd': 'outside the Applications folders',
      '/System/Applications/Chess.app': 'outside the Applications folders',
      'Applications/Relative.app': 'outside the Applications folders',
      '/Applications/../etc/x.app': 'not a plain path',
      '/Applications//Twice.app': 'not a plain path',
      '/Applications/Folder/./X.app': 'not a plain path',
      '/Applications/Foo.app/Contents/Bar.app': 'not directly in Applications',
      '/Applications/a/b/c.app': 'not directly in Applications',
      '/Applications/Trailing.app/': 'not directly in Applications',
      '/Applications/Utilities': 'not an app',
      '/Applications/.app': 'not an app',
      '/Users/sam/Applications/Other.app': 'belongs to another account',
      '/Users/pat/Applications/Folder/X.app': 'not directly in Applications',
      '/Applications/Tab\tName.app': 'odd characters'
    };
    for (const [p, why] of Object.entries(refused)) assert.match(check(p), new RegExp('^refused: .*' + why), p);
  } finally {
    mac.cleanup();
  }
});

test('update-mac.sh --list-only: the suggestions use the report\'s rules and every way an app can update', { skip }, () => {
  const mac = makeMac();
  try {
    const r = mac.update(['--list-only']);
    assert.equal(r.status, 0, r.stderr + r.stdout);
    assert.match(r.stdout, /^[\x00-\x7e]*$/, 'plain ASCII output');
    const out = JSON.parse(r.stdout);
    assert.deepEqual(out.facts, {
      brew: true, brewChecked: true, microsoftAutoUpdate: true, microsoftChecked: true, indexChecked: true,
      macos: '26.1', macosUpdatesIn: 'settings', macosPending: ['macOS Tahoe 26.2', 'macOS Tahoe 27', 'Safari'], appStoreApps: 1,
      programs: 12, updatesHere: 3, newerElsewhere: 2
    });
    const by = Object.fromEntries(out.programs.map((p) => [p.name, p]));
    assert.deepEqual(Object.keys(by).sort(), ['Adobe Flash Player', 'Google Chrome', 'MacKeeper', 'Microsoft Word', 'Pat\'s Tool & Co', 'TeamViewer', 'git']);

    // The same verdicts as the report (app/engine.js appReview), for every app still on the Mac.
    const report = Engine.appReview(Engine.prepare(before())).filter((x) => x.name !== 'Ghost');
    assert.deepEqual(out.programs.filter((p) => p.kind).map((p) => [p.name, p.kind, p.verdict]).sort(),
      report.map((x) => [x.name, x.kind, x.verdict]).sort());
    assert.deepEqual([by.MacKeeper.action, by.MacKeeper.path, by.MacKeeper.canRemove], ['remove', '/Applications/MacKeeper.app', true]);
    assert.deepEqual([by.TeamViewer.verdict, by.TeamViewer.action], ['ask', 'keep'], 'remote tools are asked about, not removed');
    assert.equal(by['Adobe Flash Player'].source, 'none');
    assert.match(by['Adobe Flash Player'].why, /remove it by hand/);

    // Homebrew: the live app version (not the BEFORE one) against Homebrew's newest.
    assert.deepEqual([by['Google Chrome'].updater, by['Google Chrome'].brewId, by['Google Chrome'].brewKind, by['Google Chrome'].version, by['Google Chrome'].available, by['Google Chrome'].action],
      ['brew', 'google-chrome', 'cask', '120.0.1', '131.0.2', 'update']);
    assert.deepEqual([by.git.source, by.git.brewKind, by.git.version, by.git.available, by.git.canRemove], ['formula', 'formula', '2.40.0', '2.47.1', false]);
    // Microsoft AutoUpdate's list (with its terminal codes) gives Word's update.
    assert.deepEqual([by['Microsoft Word'].updater, by['Microsoft Word'].mauId, by['Microsoft Word'].available], ['msupdate', 'MSWD2019', '16.90.24120731']);

    // Only the checks were run; nothing was changed or saved, and nothing went online.
    assert.deepEqual(mac.log('brew').map((l) => l.split(' | ')[0]), ['outdated --greedy --json=v2', 'info --json=v2 --installed --cask']);
    assert.ok(mac.log('brew').every((l) => /NONINTERACTIVE=1 SUDO_ASKPASS=\/usr\/bin\/false$/.test(l)), 'Homebrew can never ask for a password');
    assert.deepEqual(mac.log('mau'), ['--list']);
    assert.deepEqual(mac.log('su'), ['--list']);
    assert.deepEqual(mac.log('open').concat(mac.log('finder'), mac.log('net')), []);
    assert.equal(fs.existsSync(path.join(mac.visit, 'update.json')), false);
  } finally {
    mac.cleanup();
  }
});

test('helper choices: newer versions from Homebrew\'s public list, how each app updates, macOS updates sorted', { skip: false }, () => {
  const mac = makeMac();
  try {
    const f = (name, text) => { const p = path.join(mac.dir, name); write(p, text); return p; };
    const inputs = f('inputs.json', JSON.stringify({ user: 'pat', os: '26.1', nickname: 'Pat\'s Mac', dryRun: false, brew: 'ok', mau_state: 'ok', index_state: 'ok' }));
    const beforeFile = path.join(mac.visit, 'before.json');
    const r = spawnSync(process.execPath, [HELPER, 'choices', mac.root, inputs, beforeFile, path.join(ROOT, 'apps', 'core', 'collect', 'rules.json'),
      path.join(mac.stub, 'outdated.json'), path.join(mac.stub, 'casks.json'), path.join(mac.stub, 'su.txt'), path.join(mac.stub, 'mau.txt'), path.join(mac.stub, 'index.json')], { encoding: 'utf8' });
    assert.equal(r.status, 0, r.stderr);
    const c = JSON.parse(r.stdout);
    const by = Object.fromEntries(c.programs.map((p) => [p.name, p]));
    assert.deepEqual([c.label, c.os, c.model], ['Pat\'s Mac', 'macOS 26.1', 'Mac mini (2024)']);
    // Apple's own apps and apps no longer there are left out; the rest are all listed.
    assert.deepEqual(Object.keys(by).sort(), ['Adobe Acrobat', 'Adobe Flash Player', 'Firefox', 'Google Chrome', 'MacKeeper', 'Microsoft Word', 'Pat\'s Tool & Co', 'Spotify', 'TeamViewer', 'Things3', 'git', 'zoom.us']);
    assert.deepEqual([by.Firefox.newer, by.Firefox.available, by.Firefox.canUpdate, by.Firefox.how], [true, '133.0', false, 'It updates itself: open it and choose Check for Updates.']);
    assert.deepEqual([by['Adobe Acrobat'].path, by['Adobe Acrobat'].available], ['/Applications/Adobe Acrobat DC/Adobe Acrobat.app', '25.001.20000']);
    assert.match(by['Adobe Acrobat'].how, /^Adobe's own updater/);
    assert.deepEqual([by.Spotify.path, by.Spotify.newer, by.Spotify.how], ['/Users/pat/Applications/Spotify.app', false, 'The newest version (1.2.50.335) needs macOS 99 or later.']);
    assert.deepEqual([by.Things3.store, by.Things3.how], [true, 'Updates from the App Store.']);
    // zoom updated itself past what Homebrew installed: nothing to update, but Homebrew can remove it.
    assert.deepEqual([by['zoom.us'].caskId, by['zoom.us'].canUpdate, by['zoom.us'].canRemove], ['zoom', false, true]);
    assert.ok(!c.programs.some((p) => /evil|pinned/.test(p.name)), 'odd and pinned Homebrew names are left out');
    assert.equal(c.mau.self, true, 'AutoUpdate updates itself first');
    assert.deepEqual(c.macos.pending, [
      { title: 'macOS Tahoe 26.2', version: '26.2', restart: true, major: false },
      { title: 'macOS Tahoe 27', version: '27.0', restart: true, major: true },
      { title: 'Safari', version: '26.2', restart: false, major: false }
    ]);
    assert.deepEqual([c.macos.where, c.macos.source, c.appStore.apps, c.appStore.separate], ['settings', 'now', 1, true]);

    // Offline, with no Homebrew and no AutoUpdate answer: every app is still listed, and the
    // macOS updates come from the BEFORE check-up.
    const inputs2 = f('inputs2.json', JSON.stringify({ user: 'pat', os: '10.13.6', brew: 'none', mau_state: 'timeout', index_state: 'offline' }));
    const r2 = spawnSync(process.execPath, [HELPER, 'choices', mac.root, inputs2, beforeFile, path.join(ROOT, 'apps', 'core', 'collect', 'rules.json'), '-', '-', '-', '-', '-'], { encoding: 'utf8' });
    assert.equal(r2.status, 0, r2.stderr);
    const c2 = JSON.parse(r2.stdout);
    assert.equal(c2.programs.length, 11);
    assert.ok(c2.programs.every((p) => !p.canUpdate));
    assert.deepEqual([c2.brew.found, c2.mau.checked, c2.mau.why, c2.index.why], [false, false, 'timeout', 'offline']);
    assert.deepEqual([c2.macos.source, c2.macos.where, c2.appStore.separate], ['before', 'appstore', false]);
    assert.equal(c2.macos.pending[0].title, 'macOS Tahoe 26.2');

    // A Windows check-up is turned away.
    const win = f('win.json', JSON.stringify({ platform: 'windows', software: { apps: [] } }));
    const r3 = spawnSync(process.execPath, [HELPER, 'choices', mac.root, inputs, win, path.join(ROOT, 'apps', 'core', 'collect', 'rules.json'), '-', '-', '-', '-', '-'], { encoding: 'utf8' });
    assert.notEqual(r3.status, 0);
  } finally {
    mac.cleanup();
  }
});

test('helper appupdates: a Homebrew cask is named by its app, with the app\'s own version; one that updated itself is left out', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'checkup-au-'));
  try {
    const f = (name, v) => { const p = path.join(dir, name); fs.writeFileSync(p, JSON.stringify(v)); return p; };
    const apps = f('apps.json', [
      { name: 'Google Chrome', file: 'Google Chrome.app', version: '120.0', bundleId: 'com.google.Chrome', signer: 'Developer ID: Google LLC' },
      { name: 'Firefox', file: 'Firefox.app', version: '133.0', bundleId: 'org.mozilla.firefox', signer: 'Developer ID: Mozilla Corporation' }]);
    const index = f('index.json', [
      { token: 'google-chrome', name: ['Google Chrome'], version: '131.0', artifacts: [{ app: ['Google Chrome.app'] }] },
      { token: 'firefox', name: ['Mozilla Firefox'], version: '133.0', artifacts: [{ app: ['Firefox.app'] }] },
      { token: 'slack', name: ['Slack'], version: '4.41', artifacts: [{ app: ['Slack.app'] }] }]);
    const outdated = f('outdated.json', { formulae: [{ name: 'git', installed_versions: ['2.40.0'], current_version: '2.47.1' }], casks: [
      { name: 'google-chrome', installed_versions: ['119.0'], current_version: '131.0' }, { name: 'firefox', installed_versions: ['120.0'], current_version: '133.0' },
      { name: 'slack', installed_versions: ['4.40'], current_version: '4.41' }, { name: 'no-index', installed_versions: ['1'], current_version: '2' }] });
    const run = (idx) => {
      const r = spawnSync(process.execPath, [HELPER, 'appupdates', apps, idx, '26.1', outdated], { encoding: 'utf8' });
      assert.equal(r.status, 0, r.stderr);
      return r.stdout.trim().split('\n').map((l) => l.split(US));
    };
    assert.deepEqual(run(index), [['OK', '1', '1'], ['U', 'formula', 'git', 'git', '2.40.0', '2.47.1'], ['U', 'cask', 'Google Chrome', 'google-chrome', '120.0', '131.0'],
      ['U', 'cask', 'Slack', 'slack', '4.40', '4.41'], ['U', 'cask', 'no-index', 'no-index', '1', '2']]);
    // Offline (no public list): the app is found by its name.
    assert.deepEqual(run('-'), [['OK', '1', '0'], ['U', 'formula', 'git', 'git', '2.40.0', '2.47.1'], ['U', 'cask', 'Google Chrome', 'google-chrome', '120.0', '131.0'],
      ['U', 'cask', 'slack', 'slack', '4.40', '4.41'], ['U', 'cask', 'no-index', 'no-index', '1', '2']]);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('helper appupdates: an app whose newer versions need a newer macOS, and a build number, are not updates', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'checkup-au-'));
  try {
    const f = (name, v) => { const p = path.join(dir, name); fs.writeFileSync(p, JSON.stringify(v)); return p; };
    const apps = f('apps.json', [
      { name: 'calibre', file: 'calibre.app', version: '3.48.0', bundleId: 'net.kovidgoyal.calibre', signer: 'Developer ID: Kovid Goyal' },
      { name: 'Android File Transfer', file: 'Android File Transfer.app', version: '1.0.12', bundleId: 'com.google.android.mtpviewer', signer: 'Developer ID: Google, Inc.' },
      { name: 'VLC', file: 'VLC.app', version: '3.0.1', bundleId: 'org.videolan.vlc', signer: 'Developer ID: VideoLAN' }]);
    // As Homebrew's public list has them (formulae.brew.sh/api/cask.json): versions for older macOS
    // under "variations", and a cask whose version is a build number.
    const index = f('index.json', [
      { token: 'calibre', version: '9.20.0', depends_on: { macos: {} }, artifacts: [{ app: ['calibre.app'] }],
        variations: { ventura: { version: '9.6.0' }, arm64_ventura: { version: '9.6.0' }, monterey: { version: '7.26.0' }, big_sur: { version: '6.29.0' }, x86_64_linux: { version: '1' } } },
      { token: 'android-file-transfer', version: '5071136', depends_on: { macos: {} }, artifacts: [{ app: ['Android File Transfer.app'] }] },
      { token: 'vlc', version: '3.0.21', artifacts: [{ app: ['VLC.app'] }] }]);
    const run = (osv) => {
      const r = spawnSync(process.execPath, [HELPER, 'appupdates', apps, index, osv, '-'], { encoding: 'utf8' });
      assert.equal(r.status, 0, r.stderr);
      return r.stdout.trim().split('\n').map((l) => l.split(US));
    };
    // macOS 10.12: calibre 9 does not run there, and no older version is listed for it.
    assert.deepEqual(run('10.12.6'), [['OK', '0', '1'], ['U', 'app', 'VLC', 'vlc', '3.0.1', '3.0.21']]);
    // macOS 12: the version listed for Monterey.
    assert.deepEqual(run('12.7.6'), [['OK', '0', '1'], ['U', 'app', 'calibre', 'calibre', '3.48.0', '7.26.0'], ['U', 'app', 'VLC', 'vlc', '3.0.1', '3.0.21']]);
    // macOS 15 (newer than every one listed): the newest.
    assert.deepEqual(run('15.1'), [['OK', '0', '1'], ['U', 'app', 'calibre', 'calibre', '3.48.0', '9.20.0'], ['U', 'app', 'VLC', 'vlc', '3.0.1', '3.0.21']]);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('update-mac.sh: update.json keeps plain words for the report; commands and error codes are shown only in the window', { skip }, () => {
  const mac = makeMac({
    setup: ({ stub }) => {
      write(path.join(stub, 'upgrade-google-chrome.out'), 'sudo: a terminal is required to read the password\n');
      write(path.join(stub, 'upgrade-google-chrome.rc'), '1');
      write(path.join(stub, 'upgrade-git.out'), '==> Upgrading git\nError: git: Undefined method in formula_installer.rb:123\n');
      write(path.join(stub, 'upgrade-git.rc'), '1');
      write(path.join(stub, 'mau-install.sh'), 'exit 3');
    }
  });
  try {
    const r = mac.update(['--plan-file', mac.plan({ programs: FULL_PLAN.programs.slice(0, 3) })]);
    assert.equal(r.status, 0, r.stderr + r.stdout);
    const run = readJson(path.join(mac.visit, 'update.json')).runs[0];
    assert.deepEqual(run.programs.map((p) => [p.name, p.result, p.code, p.message]), [
      ['Google Chrome', 'failed', 1, 'It needs the Mac\'s administrator password, which this step never types.'],
      ['git', 'failed', 1, 'Homebrew could not update it. Try again later.'],
      ['Microsoft Word', 'failed', 3, 'Microsoft AutoUpdate could not update it. Open the app and choose Help > Check for Updates.']]);
    // The details are for whoever runs the step.
    assert.match(r.stdout, /To do it yourself, run this in Terminal: brew upgrade --cask --greedy google-chrome/);
    assert.match(r.stdout, /\(brew upgrade git stopped with code 1\. It said: Error: git: Undefined method in formula_installer\.rb:123\)/);
    assert.match(r.stdout, /\(msupdate stopped with code 3\.\)/);
  } finally {
    mac.cleanup();
  }
});

test('update-mac.sh --plan-file: runs only what was chosen and checked, and saves update.json in the agreed shape', { skip }, () => {
  const mac = makeMac();
  try {
    const r = mac.update(['--plan-file', mac.plan(FULL_PLAN)]);
    assert.equal(r.status, 0, r.stderr + r.stdout);

    // The only changing commands: Homebrew's update and removal, AutoUpdate for Word (itself
    // first), Finder for MacKeeper, and opening the App Store and Software Update.
    assert.deepEqual(mac.log('brew').map((l) => l.split(' | ')[0]).filter((l) => !/^(outdated|info) /.test(l)),
      ['uninstall --cask zoom', 'upgrade --cask --greedy google-chrome', 'upgrade git']);
    assert.ok(mac.log('brew').every((l) => /NONINTERACTIVE=1 SUDO_ASKPASS=\/usr\/bin\/false$/.test(l)));
    assert.deepEqual(mac.log('mau'), ['--list', '--install --apps MSau04 MSWD2019']);
    assert.deepEqual(mac.log('finder'), [posix(path.join(mac.root, 'Applications', 'MacKeeper.app'))]);
    assert.deepEqual(mac.log('open'), ['macappstore://showUpdatesPage', 'x-apple.systempreferences:com.apple.Software-Update-Settings.extension']);
    assert.deepEqual(mac.log('su').concat(mac.log('net')), [], 'a plan runs without the online checks');
    assert.ok(fs.existsSync(path.join(mac.root, 'Users', 'pat', '.Trash', 'MacKeeper.app')), 'MacKeeper is in the Trash');
    assert.ok(!fs.existsSync(path.join(mac.root, 'Applications', 'MacKeeper.app')));
    assert.ok(!fs.existsSync(path.join(mac.root, 'Applications', 'zoom.us.app')));
    for (const kept of ['Safari.app', 'TeamViewer.app', 'Firefox.app']) assert.ok(fs.existsSync(path.join(mac.root, 'Applications', kept)), kept + ' is untouched');

    const u = readJson(path.join(mac.visit, 'update.json'));
    assert.deepEqual(Object.keys(u), ['version', 'runs']);
    assert.equal(u.version, 1);
    assert.equal(u.runs.length, 1);
    const run = u.runs[0];
    assert.deepEqual(Object.keys(run), ['startedAt', 'finishedAt', 'computer', 'dryRun', 'restartNeeded', 'steps', 'programs']);
    assert.match(run.startedAt, /^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$/);
    assert.ok(run.finishedAt >= run.startedAt);
    assert.deepEqual([run.computer, run.dryRun, run.restartNeeded], ['Test Mac', false, false]);
    assert.deepEqual(run.steps.map((s) => [s.key, s.state]), [['app-store', 'started'], ['macos-updates', 'started']]);
    assert.match(run.steps[1].message, /^Opened Software Update in System Settings\. .*password/);
    for (const p of run.programs) assert.deepEqual(Object.keys(p), ['name', 'id', 'action', 'version', 'available', 'result', 'code', 'message']);
    const got = run.programs.map((p) => [p.name, p.action, p.result, p.message]);
    assert.deepEqual(got, [
      ['MacKeeper', 'remove', 'done', 'Moved to the Trash'],
      ['zoom.us', 'remove', 'done', 'Removed with Homebrew'],
      ['Safari', 'remove', 'failed', 'It is not one of the apps the BEFORE check-up found.'],
      ['passwd', 'remove', 'failed', 'Only apps in the Applications folders can be removed here.'],
      ['Sneaky', 'remove', 'failed', 'Only apps in the Applications folders can be removed here.'],
      ['Other', 'remove', 'failed', 'Only apps in the Applications folders can be removed here.'],
      ['Ghost', 'remove', 'failed', 'It is not one of the apps the BEFORE check-up found.'],
      ['TeamViewer', 'remove', 'failed', 'It is not one of the Homebrew apps on this Mac.'],
      ['Google Chrome', 'update', 'done', 'Updated to 131.0.2'],
      ['git', 'update', 'done', 'Updated to 2.47.1'],
      ['Injected', 'update', 'failed', 'Homebrew does not know it by that name.'],
      ['Firefox', 'update', 'failed', 'Homebrew does not list an update for it.'],
      ['Microsoft Word', 'update', 'done', 'Updated to 16.90.24120731'],
      ['Excel', 'update', 'failed', 'Microsoft AutoUpdate does not list an update for it.'],
      ['Odd', 'update', 'failed', 'Microsoft AutoUpdate does not know it by that name.']
    ]);
    // Terminal (and the window) keep the words the report adds itself.
    assert.match(r.stdout, /Remove Ghost\n +Not removed: it is not one of the apps the BEFORE check-up found\./);
    const chrome = run.programs.find((p) => p.name === 'Google Chrome');
    assert.deepEqual([chrome.id, chrome.version, chrome.available, chrome.code], ['google-chrome', '120.0.1', '131.0.2', 0]);
    assert.deepEqual([run.programs[0].id, run.programs[0].available, run.programs[2].code], ['com.mackeeper.MacKeeper', null, null]);

    // The report model reads it.
    const model = Engine.reportModel([{ at: '2026-12-16T10:00:00Z', scan: before() }], u);
    assert.deepEqual(model.history.map((h) => h.kind), ['update', 'check']);

    // A second run is added to the same file.
    const r2 = mac.update(['--plan-file', mac.plan({ programs: [], appStore: true })]);
    assert.equal(r2.status, 0, r2.stderr + r2.stdout);
    assert.equal(readJson(path.join(mac.visit, 'update.json')).runs.length, 2);
  } finally {
    mac.cleanup();
  }
});

test('update-mac.sh: open apps are skipped, updates are checked afterwards, and blocked or cancelled work is reported', { skip }, () => {
  const mac = makeMac({
    setup: ({ stub, root }) => {
      // Chrome is open; Homebrew says macOS blocked it (and exits 0); AutoUpdate changes nothing;
      // the Finder password request is cancelled.
      write(path.join(stub, 'ps.txt'), '/sbin/launchd\n' + posix(path.join(root, 'Applications', 'Google Chrome.app')) + '/Contents/MacOS/Google Chrome --type=renderer\n');
      write(path.join(stub, 'upgrade-git.out'), 'Error: macOS blocked this. Allow it in System Settings > Privacy & Security > App Management.\n');
      fs.rmSync(path.join(stub, 'mau-install.sh'));
      write(path.join(stub, 'finder-cancel'), '');
    }
  });
  try {
    const r = mac.update(['--plan-file', mac.plan({ programs: FULL_PLAN.programs.slice(0, 4) })]);
    assert.equal(r.status, 0, r.stderr + r.stdout);
    assert.deepEqual(mac.log('brew').map((l) => l.split(' | ')[0]).filter((l) => !/^(outdated|info) /.test(l)), ['upgrade git'], 'the open app was not updated');
    const run = readJson(path.join(mac.visit, 'update.json')).runs[0];
    const by = Object.fromEntries(run.programs.map((p) => [p.name, p]));
    assert.deepEqual([by['Google Chrome'].result, by['Google Chrome'].message], ['failed', 'It was open, so it was skipped. Quit it, then run UPDATE again.']);
    assert.deepEqual([by.git.result, by.git.code], ['failed', 0]);
    assert.match(by.git.message, /App Management/);
    assert.deepEqual([by['Microsoft Word'].result, by['Microsoft Word'].message],
      ['failed', 'Microsoft AutoUpdate finished, but it is still version 16.80. Open it and choose Help > Check for Updates.']);
    assert.deepEqual([by.MacKeeper.result, by.MacKeeper.message], ['failed', 'The password request was cancelled. Drag it to the Trash in Finder if it should go.']);
    assert.ok(fs.existsSync(path.join(mac.root, 'Applications', 'MacKeeper.app')));
    assert.deepEqual(run.steps, []);
  } finally {
    mac.cleanup();
  }
});

test('update-mac.sh --dry-run changes and saves nothing; an unreadable update.json is kept, not overwritten', { skip }, () => {
  const mac = makeMac();
  try {
    const r = mac.update(['--dry-run', '--plan-file', mac.plan(FULL_PLAN)]);
    assert.equal(r.status, 0, r.stderr + r.stdout);
    assert.match(r.stdout, /Dry run: would run brew upgrade --cask --greedy google-chrome/);
    assert.match(r.stdout, /Dry run: would run msupdate --install --apps MSau04 MSWD2019/);
    assert.match(r.stdout, /Dry run: would move \/Applications\/MacKeeper.app to the Trash/);
    assert.match(r.stdout, /Dry run: would open Software Update in System Settings/);
    assert.deepEqual(mac.log('brew').map((l) => l.split(' | ')[0]).filter((l) => !/^(outdated|info) /.test(l)), []);
    assert.deepEqual(mac.log('mau'), ['--list']);
    assert.deepEqual(mac.log('open').concat(mac.log('finder')), []);
    assert.ok(fs.existsSync(path.join(mac.root, 'Applications', 'MacKeeper.app')));
    assert.equal(fs.existsSync(path.join(mac.visit, 'update.json')), false);

    // A tampered file is kept beside the new one.
    const bad = '{"runs":[]};globalThis.HACKED=1;({"a":1}';
    write(path.join(mac.visit, 'update.json'), bad);
    const r2 = mac.update(['--plan-file', mac.plan({ programs: [], appStore: true })]);
    assert.equal(r2.status, 0, r2.stderr + r2.stdout);
    assert.equal(readJson(path.join(mac.visit, 'update.json')).runs.length, 1);
    const kept = fs.readdirSync(mac.visit).filter((f) => /^update \(unreadable .*\)\.json$/.test(f));
    assert.equal(kept.length, 1);
    assert.equal(fs.readFileSync(path.join(mac.visit, kept[0]), 'utf8'), bad);
    assert.match(r2.stdout, /The earlier update\.json could not be read\. It was kept as "update \(unreadable \.\.\.\)\.json" and a new one started\./);
  } finally {
    mac.cleanup();
  }
});

const fields = (...a) => a.join(US);
const changes = (mac) => mac.log('brew').map((l) => l.split(' | ')[0]).filter((l) => !/^(outdated|info) /.test(l));
const pause = (ms) => Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, ms);

test('update-mac.sh: a forged plan cannot add tasks, and only known tasks in the list are run', { skip }, () => {
  // An app the BEFORE check-up never saw.
  const mac = makeMac({ setup: ({ root }) => write(path.join(root, 'Applications', 'NotScanned.app', 'Contents', 'Info.plist'), infoPlist('com.example.notscanned', '1.0')) });
  try {
    // A kind holding a line break and a whole task line of its own.
    const forged = (...line) => 'x\n' + fields(...line);
    const r = mac.update(['--plan-file', mac.plan({ programs: [
      { name: 'A', action: 'remove', path: '/Applications/A.app', kind: forged('P', 'remove', 'app', 'NotScanned', '', '/Applications/NotScanned.app', '1.0', '', 'Remove NotScanned', '', '/Applications/NotScanned.app') },
      { name: 'B', id: 'b', action: 'update', kind: forged('P', 'update', 'cask', 'Thing', 'evil/tap/thing', '', '', '', 'Update Thing', '', '') },
      { name: 'C', id: 'c', action: 'remove', kind: forged('P', 'remove', 'cask', 'Google Chrome', 'google-chrome', '/Applications/Google Chrome.app', '', '', 'Remove Google Chrome', '', '/Applications/Google Chrome.app') }
    ] })]);
    assert.equal(r.status, 0, r.stderr + r.stdout);
    assert.deepEqual(changes(mac), []);
    assert.deepEqual(mac.log('finder'), []);
    assert.ok(fs.existsSync(path.join(mac.root, 'Applications', 'NotScanned.app')));
    assert.deepEqual(readJson(path.join(mac.visit, 'update.json')).runs[0].programs.map((p) => [p.name, p.action, p.result, p.message]), [
      ['A', 'remove', 'failed', 'Unknown kind of program.'],
      ['C', 'remove', 'failed', 'Unknown kind of program.'],
      ['B', 'update', 'failed', 'Homebrew does not know it by that name.']
    ]);

    // The task list itself: a line with an unknown action, kind or step is left out, never run.
    write(path.join(mac.stub, 'extra-tasks.txt'), [
      fields('P', 'install', 'cask', 'Google Chrome', 'google-chrome', '/Applications/Google Chrome.app', '120.0.1', '', 'Install it', '', '/Applications/Google Chrome.app'),
      fields('P', 'remove', 'thing', 'NotScanned', '', '/Applications/NotScanned.app', '1.0', '', 'Remove NotScanned', '', '/Applications/NotScanned.app'),
      fields('P', 'update', 'tap', 'git', 'git', '', '2.40.0', '2.47.1', 'Update git', '', ''),
      fields('S', 'shell', '', '', '', '', '', '', '', '', '')
    ].join('\n') + '\n');
    const r2 = mac.update(['--plan-file', mac.plan({ programs: [] })]);
    assert.equal(r2.status, 0, r2.stderr + r2.stdout);
    assert.match(r2.stdout, /Nothing was chosen/);
    assert.deepEqual(changes(mac), []);
    assert.deepEqual(mac.log('finder').concat(mac.log('open')), []);
    assert.ok(fs.existsSync(path.join(mac.root, 'Applications', 'NotScanned.app')));
  } finally {
    mac.cleanup();
  }
});

test('update-mac.sh: a time limit stops the command and everything it started', { skip }, () => {
  // Homebrew hangs, writing a heartbeat for up to 15 seconds.
  const mac = makeMac({ setup: ({ stub }) => write(path.join(stub, 'upgrade-git.sh'), 'i=0\nwhile [ $i -lt 60 ]; do echo . >> "$CK_STUB/beat"; sleep 0.25; i=$((i + 1)); done') });
  try {
    const r = mac.update(['--plan-file', mac.plan({ programs: [FULL_PLAN.programs[1]] })], { CHECKUP_TIME_LIMIT: '2' });
    assert.equal(r.status, 0, r.stderr + r.stdout);
    const p = readJson(path.join(mac.visit, 'update.json')).runs[0].programs[0];
    assert.deepEqual([p.name, p.result, p.message], ['git', 'failed', 'Stopped after an hour without finishing.']);
    const beat = () => fs.statSync(path.join(mac.stub, 'beat')).size;
    const n = beat();
    pause(1500);
    assert.equal(beat(), n, 'Homebrew was stopped, not left running');
  } finally {
    mac.cleanup();
  }
});

test('update-mac.sh: a Homebrew cask is updated or removed only when its app can be checked to be closed', { skip }, () => {
  const mac = makeMac({
    setup: ({ stub, root }) => {
      // Slack was installed with Homebrew after the BEFORE check-up and is open; notion's app is
      // nowhere to be found (neither brew info nor the public list knows it).
      const o = JSON.parse(JSON.stringify(OUTDATED));
      o.casks.push({ name: 'slack', installed_versions: ['4.40.0'], current_version: '4.41.105' }, { name: 'notion', installed_versions: ['3.0'], current_version: '4.1' });
      write(path.join(stub, 'outdated.json'), JSON.stringify(o));
      const c = JSON.parse(JSON.stringify(CASKS));
      c.casks.push({ token: 'slack', name: ['Slack'], artifacts: [{ app: ['Slack.app'] }] });
      write(path.join(stub, 'casks.json'), JSON.stringify(c));
      write(path.join(root, 'Applications', 'Slack.app', 'Contents', 'Info.plist'), infoPlist('com.tinyspeck.slackmacgap', '4.40.0'));
      write(path.join(stub, 'ps.txt'), '/sbin/launchd\n' + posix(path.join(root, 'Applications', 'Slack.app')) + '/Contents/MacOS/Slack\n');
    }
  });
  try {
    const r = mac.update(['--plan-file', mac.plan({ programs: [
      { name: 'Slack', id: 'slack', action: 'update', kind: 'cask' },
      { name: 'notion', id: 'notion', action: 'update', kind: 'cask' }
    ] })]);
    assert.equal(r.status, 0, r.stderr + r.stdout);
    const r2 = mac.update(['--plan-file', mac.plan({ programs: [{ name: 'notion', id: 'notion', action: 'remove', kind: 'cask' }] })]);
    assert.equal(r2.status, 0, r2.stderr + r2.stdout);
    assert.deepEqual(changes(mac), [], 'nothing is run on an app that is open or could not be checked');
    assert.deepEqual(readJson(path.join(mac.visit, 'update.json')).runs.map((x) => x.programs.map((p) => [p.name, p.action, p.result, p.message])), [[
      ['Slack', 'update', 'failed', 'It was open, so it was skipped. Quit it, then run UPDATE again.'],
      ['notion', 'update', 'failed', 'Its app was not found, so it could not be checked that it is closed.']
    ], [
      ['notion', 'remove', 'failed', 'Its app was not found, so it could not be checked that it is closed.']
    ]]);
    // The window offers neither for notion, and says how to do it by hand.
    const inputs = path.join(mac.dir, 'inputs.json');
    write(inputs, JSON.stringify({ user: 'pat', os: '26.1', brew: 'ok', mau_state: 'none', index_state: 'skipped' }));
    const h = spawnSync(process.execPath, [HELPER, 'choices', mac.root, inputs, path.join(mac.visit, 'before.json'), path.join(ROOT, 'apps', 'core', 'collect', 'rules.json'),
      path.join(mac.stub, 'outdated.json'), path.join(mac.stub, 'casks.json'), '-', '-', '-'], { encoding: 'utf8' });
    assert.equal(h.status, 0, h.stderr);
    const by = Object.fromEntries(JSON.parse(h.stdout).programs.map((p) => [p.name, p]));
    assert.deepEqual([by.notion.canUpdate, by.notion.canRemove, by.notion.action], [false, false, 'keep']);
    assert.match(by.notion.how, /brew upgrade --cask notion in Terminal/);
    assert.deepEqual([by.Slack.canUpdate, by.Slack.canRemove, by.Slack.waits], [true, true, ['/Applications/Slack.app']]);
  } finally {
    mac.cleanup();
  }
});

test('update-mac.sh: when saving fails, a readable update.json is kept as it is', { skip }, () => {
  const mac = makeMac();
  try {
    const file = path.join(mac.visit, 'update.json');
    const r = mac.update(['--plan-file', mac.plan({ programs: [], appStore: true })]);
    assert.equal(r.status, 0, r.stderr + r.stdout);
    const good = fs.readFileSync(file, 'utf8');
    const r2 = mac.update(['--plan-file', mac.plan({ programs: [], appStore: true })], { CK_FAIL_MODE: 'merge' });
    assert.equal(r2.status, 1, r2.stderr + r2.stdout);
    assert.match(r2.stdout, /Could not save update\.json in /);
    assert.equal(fs.readFileSync(file, 'utf8'), good);
    assert.deepEqual(fs.readdirSync(mac.visit).filter((f) => /unreadable/.test(f)), []);
  } finally {
    mac.cleanup();
  }
});

test('assess-mac.sh: 2 = UPDATE in the menu, then its log is in the report data; it needs a BEFORE check-up', { skip }, () => {
  const mac = makeMac();
  try {
    const loadCase = () => { const ctx = { window: {} }; vm.runInNewContext(fs.readFileSync(path.join(mac.visit, 'checkup-data.js'), 'utf8'), ctx); return JSON.parse(JSON.stringify(ctx.window.CHECKUP_CASE)); };
    const args = ['--data', posix(mac.data), '--no-open', '--plan-file', mac.plan({ programs: [FULL_PLAN.programs[0]], appStore: true })];
    // Started with no phase: a BEFORE with no update yet makes UPDATE the default.
    // The page that opens the report is read-only here (a copy from a locked stick).
    write(path.join(mac.kit, 'app', 'open-report.html'), '<!doctype html><title>Open report</title>');
    write(path.join(mac.visit, 'Open report.html'), 'old');
    fs.chmodSync(path.join(mac.visit, 'Open report.html'), 0o444);
    const r = mac.run('assess-mac.sh', args, '\n');
    assert.equal(r.status, 0, r.stderr + r.stdout);
    assert.doesNotMatch(r.stdout, /Could not add the update log/);
    assert.equal(fs.readFileSync(path.join(mac.visit, 'Open report.html'), 'utf8'), '<!doctype html><title>Open report</title>', 'a read-only copy is replaced');
    assert.match(r.stdout, /1 = BEFORE[\s\S]*2 = UPDATE[\s\S]*3 = AFTER/);
    assert.match(r.stdout, /\[default 2\]/);
    assert.match(r.stdout, /choose 3 = AFTER/);
    let kase = loadCase();
    assert.equal(kase.before.phase, 'pre');
    assert.equal(kase.after, null);
    assert.equal(kase.updates.runs.length, 1);
    assert.equal(kase.updates.runs[0].programs[0].name, 'Google Chrome');
    assert.equal(Engine.reportModel([{ at: kase.before.collectedAt, scan: kase.before }], kase.updates).history.filter((h) => h.kind === 'update').length, 1);

    // After an update the default is AFTER; "update" also works as a word.
    const r2 = mac.run('assess-mac.sh', args, '2\n');
    assert.match(r2.stdout, /The update step has run on this visit/);
    assert.match(r2.stdout, /\[default 3\]/);
    const r3 = mac.run('assess-mac.sh', ['update'].concat(args));
    assert.equal(r3.status, 0, r3.stderr + r3.stdout);
    assert.equal(loadCase().updates.runs.length, 3);

    // A tampered log is left out of the report data.
    write(path.join(mac.visit, 'update.json'), '{"runs":[]};globalThis.HACKED=1;({"a":1}');
    const r4 = mac.run('assess-mac.sh', ['update', '--data', posix(mac.data), '--list-only']);
    assert.equal(r4.status, 0, r4.stderr + r4.stdout);
    assert.equal(JSON.parse(r4.stdout).facts.programs, 12, '--list-only prints only the JSON');
    const r5 = mac.run('assess-mac.sh', ['update', '--data', posix(mac.data), '--dry-run', '--plan-file', mac.plan({ programs: [] })]);
    assert.equal(r5.status, 0, r5.stderr + r5.stdout);
    const r6 = mac.run('assess-mac.sh', ['update', '--data', posix(mac.data), '--plan-file', mac.plan({ programs: [] })]);
    assert.equal(r6.status, 0, r6.stderr + r6.stdout);
    kase = loadCase();
    assert.equal(kase.updates, null);
    assert.equal(vm.runInNewContext('typeof HACKED', {}), 'undefined');

    // No BEFORE check-up on the stick: UPDATE says so and stops.
    const r7 = mac.run('assess-mac.sh', ['update', '--data', posix(path.join(mac.dir, 'empty')), '--plan-file', mac.plan({ programs: [] })]);
    assert.equal(r7.status, 1);
    assert.match(r7.stdout, /Run the BEFORE check-up first/);
    // From the menu it offers to run BEFORE; saying no changes nothing, and says what to do.
    const r8 = mac.run('assess-mac.sh', ['--data', posix(path.join(mac.dir, 'empty')), '--no-open'], '2\nn\n');
    assert.equal(r8.status, 1);
    assert.match(r8.stdout, /Run the BEFORE check-up now\? \[Y\/n\]: +Nothing was changed\. Run Start Check-Up again and choose 1 = BEFORE first\./);
    assert.deepEqual(fs.existsSync(path.join(mac.dir, 'empty')) ? fs.readdirSync(path.join(mac.dir, 'empty')) : [], []);
  } finally {
    mac.cleanup();
  }
});

test('update-mac.sh: an ignored program is recorded, stays ignored in a later visit, and helpers do not count as the app being open', { skip }, () => {
  const mac = makeMac({
    setup: ({ stub, root }) => {
      // Only Chrome's helpers and a login item run, not Chrome itself.
      const app = posix(path.join(root, 'Applications', 'Google Chrome.app')) + '/Contents/';
      write(path.join(stub, 'ps.txt'), app + 'Frameworks/Helper.app/Contents/MacOS/Google Chrome Helper\n' + app + 'MacOS/Google Chrome Updater --agent\n');
    }
  });
  try {
    const r = mac.update(['--plan-file', mac.plan({ programs: [FULL_PLAN.programs[0], { name: 'MacKeeper', action: 'ignore', path: '/Applications/MacKeeper.app' },
      { name: 'Not listed', action: 'ignore', path: '/Applications/Nope.app' }] })]);
    assert.equal(r.status, 0, r.stderr + r.stdout);
    const run = readJson(path.join(mac.visit, 'update.json')).runs[0];
    assert.deepEqual(run.programs.map((p) => [p.name, p.action, p.result, p.message]), [
      ['Google Chrome', 'update', 'done', 'Updated to 131.0.2'], ['MacKeeper', 'ignore', 'done', 'Ignored: not suggested again']]);
    assert.ok(fs.existsSync(path.join(mac.root, 'Applications', 'MacKeeper.app')), 'ignoring changes nothing');
    // A later visit of the same Mac: Ignore is preselected and it is not suggested.
    const visit2 = path.join(path.dirname(mac.visit), '2026-12-14 0900');
    write(path.join(visit2, 'before.json'), fs.readFileSync(path.join(mac.visit, 'before.json'), 'utf8'));
    const l = mac.run('update-mac.sh', ['--visit', posix(visit2), '--list-only']);
    assert.equal(l.status, 0, l.stderr + l.stdout);
    assert.ok(!JSON.parse(l.stdout).programs.some((p) => p.name === 'MacKeeper'), l.stdout);
    const state = (runs) => {
      const f = path.join(mac.dir, 'state.json');
      write(f, JSON.stringify({ version: 1, runs }));
      return JSON.parse(spawnSync(process.execPath, [HELPER, 'state', f], { encoding: 'utf8' }).stdout);
    };
    const run1 = (...results) => ({ finishedAt: '2026-12-14T19:53:00Z', steps: [], programs: results.map((x) => ({ action: 'update', result: x })) });
    assert.deepEqual(state([run1('failed'), run1('done', 'skipped')]), { state: 'done', bad: 0, at: '2026-12-14T19:53:00Z' });
    assert.deepEqual([state([run1('done', 'failed', 'failed')]).state, state([run1('done', 'failed', 'failed')]).bad], ['problems', 2]);
    assert.equal(state([run1('skipped', 'skipped')]).state, 'stopped');
  } finally {
    mac.cleanup();
  }
});

test('update-mac.sh: a program can be skipped while it runs (and ignored), and "Quit it for me" closes the open app', { skip }, () => {
  const mac = makeMac({
    setup: ({ stub, root }) => {
      // git hangs; Skip (and ignore) is chosen for it while it runs.
      write(path.join(stub, 'upgrade-git.sh'), 'for d in "$TMPDIR"/checkup-update.*/window; do echo ignore > "$d/skip-1"; done\nsleep 30');
      write(path.join(stub, 'ps.txt'), posix(path.join(root, 'Applications', 'Google Chrome.app')) + '/Contents/MacOS/Google Chrome\n');
    }
  });
  try {
    fs.mkdirSync(path.join(mac.dir, 'tmp'));
    // "ps" also presses the button; the polite quit (osascript -e) then closes the app.
    write(path.join(mac.dir, 'bin', 'ps'), '#!/bin/bash\ncase "$*" in *ppid=*) exit 0 ;; esac\nfor d in "$TMPDIR"/checkup-update.*/window; do [ -f "$CK_STUB/asked" ] || echo quit > "$d/quit-0"; done\ncat "$CK_STUB/ps.txt"\n', 0o755);
    write(path.join(mac.dir, 'bin', 'osascript'), fs.readFileSync(path.join(mac.dir, 'bin', 'osascript'), 'utf8')
      .replace('if [ "$1" = -e ]; then\n', 'if [ "$1" = -e ]; then\n  case "$*" in *"to quit"*) for a; do last="$a"; done; echo "$last" >> "$CK_STUB/asked"; : > "$CK_STUB/ps.txt"; exit 0 ;; esac\n'), 0o755);
    const t0 = Date.now();
    const r = mac.update(['--plan-file', mac.plan({ programs: FULL_PLAN.programs.slice(0, 2) })], { TMPDIR: posix(path.join(mac.dir, 'tmp')), CHECKUP_OPEN_WAIT: '30' });
    assert.equal(r.status, 0, r.stderr + r.stdout);
    assert.ok(Date.now() - t0 < 60000, 'the hung update was stopped');
    assert.deepEqual(lines(path.join(mac.stub, 'asked')), ['com.google.Chrome']);
    assert.deepEqual(readJson(path.join(mac.visit, 'update.json')).runs[0].programs.map((p) => [p.name, p.action, p.result, p.message]), [
      ['Google Chrome', 'update', 'done', 'Updated to 131.0.2'], ['git', 'ignore', 'done', 'Ignored: not suggested again']]);
  } finally {
    mac.cleanup();
  }
});

test('Mac update files: plain ASCII scripts with LF line ends; the window loads nothing from the internet', () => {
  for (const f of ['update-mac.sh', 'mac-update/helper.js', 'mac-update/window.js']) {
    const b = fs.readFileSync(path.join(ROOT, 'apps', 'core', 'collect', f));
    assert.ok(!b.some((x) => x > 126 || (x < 32 && x !== 10)), f + ' is plain ASCII with LF line ends');
  }
  const html = fs.readFileSync(path.join(ROOT, 'apps', 'core', 'collect', 'mac-update', 'window.html'), 'utf8');
  assert.ok(!/\r/.test(html));
  assert.ok(!/(src|href)\s*=\s*["']?(https?:)?\/\//i.test(html), 'no outside scripts, styles or pictures');
  assert.ok(!/\beval\(|new Function\(/.test(html + fs.readFileSync(path.join(ROOT, 'apps', 'core', 'collect', 'mac-update', 'window.js'), 'utf8')));
});

test('helper choices: the QAC Mac Guardian app itself is never listed (updated from the stick, never flagged or removed)', () => {
  const mac = makeMac();
  try {
    const beforeFile = path.join(mac.visit, 'before.json');
    const before = JSON.parse(fs.readFileSync(beforeFile, 'utf8'));
    before.software.apps.push({ name: 'QAC Mac Guardian', version: '1.0.1', bundleId: 'com.qac.macupdater', signer: 'unsigned', location: null });
    before.software.apps.push({ name: 'Not QAC', version: '1.0', bundleId: 'com.qac.macupdater', signer: 'unsigned', location: null });
    fs.writeFileSync(beforeFile, JSON.stringify(before));
    for (const n of ['QAC Mac Guardian', 'Not QAC']) {
      write(path.join(mac.root, 'Applications', n + '.app', 'Contents', 'Info.plist'), '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0"><dict><key>CFBundleShortVersionString</key><string>1.0.1</string></dict></plist>\n');
    }
    const inputs = path.join(mac.dir, 'inputs.json');
    write(inputs, JSON.stringify({ user: 'pat', os: '10.12.6', brew: 'none', mau_state: 'none', index_state: 'offline' }));
    const r = spawnSync(process.execPath, [HELPER, 'choices', mac.root, inputs, beforeFile, path.join(ROOT, 'apps', 'core', 'collect', 'rules.json'), '-', '-', '-', '-', '-'], { encoding: 'utf8' });
    assert.equal(r.status, 0, r.stderr);
    const names = JSON.parse(r.stdout).programs.map((p) => p.name);
    assert.ok(!names.includes('QAC Mac Guardian'), 'the app itself is not listed');
    assert.ok(names.includes('Not QAC'), 'another app using the same id is still listed');
  } finally {
    mac.cleanup();
  }
});
