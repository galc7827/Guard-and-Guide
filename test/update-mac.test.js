'use strict';
/*
 * The Mac update step (collect/update-mac.sh, collect/mac-update/helper.js). Runs under bash with a
 * fake Mac: a test root holding the Applications folders, a fake Homebrew and a fake Microsoft
 * AutoUpdate that log what they are asked, and stub versions of the macOS tools. JavaScript for
 * Automation is not available off a Mac, so the osascript stub runs the helper under node. On
 * Windows this needs Git Bash. It proves the choices, the commands run, the safety checks and the
 * saved log, not real macOS behavior (the page itself is checked on a real Mac).
 */
// Split into 3 parts under npm test (tools/test-split.js).
const test = require('../tools/test-split.js')(3);
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const vm = require('vm');
const { spawnSync, spawn } = require('child_process');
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

// What the last check found. Paths: location null = /Applications, a folder inside it, or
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
// On disk: everything but Ghost (removed since the check); Chrome has updated itself a bit.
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
function scan() {
  return {
    schema: 'checkup/1', phase: 'pre', platform: 'macos', collectedAt: '2026-12-01T10:00:00Z',
    device: { computerName: 'Test Mac', marketingName: 'Mac mini (2024)', modelId: 'Mac16,10' },
    os: { name: 'macOS', version: '26.1' },
    updates: { scanned: true, pending: [{ label: 'macOS Tahoe 26.2-25C56', title: 'macOS Tahoe 26.2', version: '26.2', restart: true }] },
    software: { apps: APPS.map((a) => Object.assign({ icon: null }, a)), launchItems: [], plugins: ['Flash Player.plugin'] }
  };
}

// Homebrew's answers. zoom is listed by --greedy but the app has already updated itself; the
// pinned formula and the odd name are left out. (Zoom has an installer package in Homebrew's real list; here
// it stands for an app that Homebrew can remove.)
const OUTDATED = {
  formulae: [{ name: 'git', installed_versions: ['2.40.0'], current_version: '2.47.1', pinned: false },
    { name: 'pinned-thing', installed_versions: ['1.0'], current_version: '2.0', pinned: true }],
  casks: [{ name: 'google-chrome', installed_versions: ['119.0'], current_version: '131.0.2' },
    { name: 'zoom', installed_versions: ['5.0'], current_version: '6.3.0,47000' },
    { name: 'evil' + LS + 'name;rm', installed_versions: [], current_version: '9' }]
};
const CASKS = {
  casks: [{ token: 'google-chrome', name: ['Google Chrome'], artifacts: [{ app: ['Google Chrome.app'] }] },
    { token: 'zoom', name: ['Zoom'], artifacts: [{ app: ['zoom.us.app'] }] }]
};
// Homebrew's public list (formulae.brew.sh/api/cask.json), a few entries.
const INDEX = [
  { token: 'firefox', version: '133.0', artifacts: [{ app: ['Firefox.app'], target: '/Applications/Firefox.app' },
    { command_wrapper: ['firefox', { executable: '$APPDIR/Firefox.app/Contents/MacOS/firefox' }], target: '$HOMEBREW_PREFIX/bin/firefox' },
    { uninstall: [{ quit: 'org.mozilla.firefox' }] }], depends_on: { macos: { '>=': ['10.15'] } } },
  { token: 'firefox@esr', version: '128.5.0esr', artifacts: [{ app: ['Firefox.app'] }] },
  { token: 'adobe-acrobat-pro', version: '25.001.20000', artifacts: [{ app: ['Adobe Acrobat DC/Adobe Acrobat.app'] }] },
  { token: 'spotify', version: '1.2.50.335,abc', artifacts: [{ app: ['Spotify.app'] }], depends_on: { macos: { '>=': ['99'] } } },
  { token: 'google-chrome', version: '131.0.2', artifacts: [{ app: ['Google Chrome.app'], target: '/Applications/Google Chrome.app' }] },
  { token: 'mackeeper-old', version: '99', artifacts: [{ app: ['MacKeeper.app'] }], deprecated: true },
  { token: 'bad token;x', version: '99', artifacts: [{ app: ['TeamViewer.app'] }] }
];
const ESC = String.fromCharCode(27);
const MAU_LIST = ESC + '[2KChecking for updates...\n' + ESC + '[2KUpdates available:\n\tMSWD2019\tMicrosoft Word\t16.90.24120731\n\tMSau04\tMicrosoft AutoUpdate\t4.78\n';
const SU_LIST = 'Software Update Tool\n\nFinding available software\nSoftware Update found the following new or updated software:\n' +
  '* Label: macOS Tahoe 26.2-25C56\n\tTitle: macOS Tahoe 26.2, Version: 26.2, Size: 3000000KiB, Recommended: YES, Action: restart, \n' +
  '* Label: macOS Tahoe 27.0-26A1\n\tTitle: macOS Tahoe 27, Version: 27.0, Size: 15000000KiB, Recommended: YES, Action: restart, \n' +
  '* Label: Safari26.2\n\tTitle: Safari, Version: 26.2, Size: 200000KiB, Recommended: YES, \n';

// A fake Mac with the scripts copied to a fake app folder. run(script, args, input, env) runs one
// of the scripts under bash.
function makeMac(opts) {
  opts = opts || {};
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-macupd-'));
  const stub = path.join(dir, 'stub');
  const bin = path.join(dir, 'bin');
  const root = path.join(dir, 'root');
  const res = path.join(dir, 'res');
  const D = posix(stub);
  const S = (name, body) => write(path.join(bin, name), '#!/bin/bash\n' + body + '\n', 0o755);

  for (const f of ['update-mac.sh', 'rules.json']) write(path.join(res, 'collect', f), fs.readFileSync(path.join(ROOT, 'apps', 'core', 'collect', f), 'utf8'));
  for (const f of fs.readdirSync(path.join(ROOT, 'apps', 'core', 'collect', 'mac-update'))) write(path.join(res, 'collect', 'mac-update', f), fs.readFileSync(path.join(ROOT, 'apps', 'core', 'collect', 'mac-update', f), 'utf8'));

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
  const R = '"$QAC_ROOT"';
  write(path.join(stub, 'upgrade-google-chrome.sh'), 'cp "$CK_STUB/chrome-new.plist" ' + R + '"/Applications/Google Chrome.app/Contents/Info.plist"\necho "==> Upgrading google-chrome"');
  write(path.join(stub, 'chrome-new.plist'), infoPlist('com.google.Chrome', '131.0.2'));
  write(path.join(stub, 'uninstall-zoom.sh'), 'rm -rf ' + R + '/Applications/zoom.us.app\necho "==> Uninstalling Cask zoom"');
  write(path.join(stub, 'mau-install.sh'), 'cp "$CK_STUB/word-new.plist" ' + R + '"/Applications/Microsoft Word.app/Contents/Info.plist"');
  write(path.join(stub, 'word-new.plist'), infoPlist('com.microsoft.Word', '16.90.24120731'));
  if (opts.setup) opts.setup({ stub, root });

  // Homebrew (left out with opts.noBrew: it is then put in place by the installer stub) and
  // Microsoft AutoUpdate: log every call (with the settings that keep them from asking for a
  // password), answer from the stub folder.
  const BREW = '#!/bin/bash\nD="$CK_STUB"\n' +
    'echo "$* | NONINTERACTIVE=$NONINTERACTIVE SUDO_ASKPASS=$SUDO_ASKPASS" >> "$D/brew.log"\n' +
    'case "$1" in\n  outdated) cat "$D/outdated.json" ;;\n  info) cat "$D/casks.json" ;;\n  --version) echo "Homebrew 7.0.21" ;;\n' +
    '  fetch|upgrade|uninstall|install)\n    for a; do id="$a"; done\n    [ -f "$D/$1-$id.sh" ] && . "$D/$1-$id.sh"\n' +
    '    [ -f "$D/$1-$id.out" ] && cat "$D/$1-$id.out"\n    rc=0; [ -f "$D/$1-$id.rc" ] && rc=$(cat "$D/$1-$id.rc")\n    exit $rc ;;\n' +
    '  *) exit 1 ;;\nesac\n';
  write(path.join(stub, 'brew-stub'), BREW, 0o755);
  if (!opts.noBrew) write(path.join(root, 'opt', 'homebrew', 'bin', 'brew'), BREW, 0o755);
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
    'if [ "$1" = -e ] && case "$4" in *"administrator privileges"*) true ;; *) false ;; esac; then\n' +
    '  echo "$9" >> "' + D + '/admin.log"\n' +
    '  [ -f "' + D + '/admin-cancel" ] && { echo "execution error: User canceled. (-128)" >&2; exit 1; }\n' +
    '  s="${7//PATH=\\/usr\\/bin:\\/bin:\\/usr\\/sbin:\\/sbin/PATH=$CK_BIN:$PATH}"; s="${s//\\/private\\/var\\/tmp\\//' + D + '/vartmp/}"\n' +
    '  mkdir -p "' + D + '/vartmp"; o=$(sh -c "$s" qac "$8" install 2>&1); rc=$?\n' +
    '  [ "$rc" = 0 ] || { echo "execution error: $o ($rc)" >&2; exit 1; }\n  exit 0\nfi\n' +
    'if [ "$1" = -e ]; then\n  for a; do last="$a"; done\n  echo "$last" >> "' + D + '/finder.log"\n' +
    '  [ -f "' + D + '/finder-cancel" ] && { echo "execution error: User canceled. (-128)" >&2; exit 1; }\n' +
    '  mv "$last" "$QAC_ROOT/Users/pat/.Trash/" && exit 0\nfi\nexit 1');
  S('sw_vers', 'case "$1" in -productVersion) echo "${CK_OS:-26.1}" ;; -buildVersion) echo 25B78 ;; *) echo macOS ;; esac');
  S('scutil', 'case "$1" in --proxy) cat "' + D + '/proxy.txt" 2>/dev/null ;; *) echo "Test Mac" ;; esac');
  S('system_profiler', 'exit 0');
  S('ioreg', 'echo \'    "IOPlatformUUID" = "ABCD1234-EF56-7890-ABCD-1234567890AB"\'');
  S('id', 'case "$*" in -u|"-u pat") echo 501 ;; -un) echo pat ;; "-G pat") echo "${CK_GROUPS:-20 12 80}" ;; *) exit 1 ;; esac');
  S('softwareupdate', 'echo "$*" >> "' + D + '/su.log"; cat "' + D + '/su.txt"');
  // The app list for the open-app check; "ps -A -o pid= -o ppid=" (used where there is no
  // pgrep) lists the real processes from /proc, each read by itself: one that ends meanwhile (always
  // one, on a busy computer) is left out and does not cut the list short.
  S('ps', 'case "$*" in *ppid=*) for d in /proc/[0-9]*; do while read -r k v; do [ "$k" = PPid: ] && { echo "${d#/proc/} $v"; break; }; done 2>/dev/null < "$d/status"; done; exit 0 ;; esac\n' +
    'cat "' + D + '/ps.txt"');
  S('open', 'echo "$*" >> "' + D + '/open.log"');
  S('curl', 'case "$*" in *"$QAC_NET_URL"*) [ -f "' + D + '/offline" ] && exit 6; echo Success; exit 0 ;;\n' +
    '  *Homebrew.pkg*) echo "curl $*" >> "' + D + '/net.log"; [ -n "$CK_STOP_FILE" ] && touch "$CK_STOP_FILE"; [ -f "' + D + '/Homebrew.pkg" ] || exit 22\n' +
    '    while [ $# -gt 0 ]; do [ "$1" = -o ] && { shift; o="$1"; }; shift; done; cp "' + D + '/Homebrew.pkg" "$o"; exit 0 ;;\nesac\n' +
    'echo "curl $*" >> "' + D + '/net.log"; exit 6');
  S('PlistBuddy', 'k="${2#Print :}"; f="$3"; [ -f "$f" ] || exit 1\n' +
    'v=$(tr -d "\\n" < "$f" | sed -n "s/.*<key>$k<\\/key>[[:space:]]*<string>\\([^<]*\\)<\\/string>.*/\\1/p")\n[ -n "$v" ] || exit 1\necho "$v"');
  // Installing Homebrew: the Mac's kind (CK_ARM64), Homebrew's package (stub/Homebrew.pkg, from
  // the "download"), its signature as pkgutil and spctl tell it (stub/pkgsig.txt, stub/spctl.txt),
  // and macOS's installer, which puts the Homebrew stub in place. macOS's password request
  // (osascript ... with administrator privileges) runs the script it is given, with the stubs, as
  // root would; stub/admin-cancel is the password request cancelled.
  S('sysctl', 'case "$*" in *hw.optional.arm64*) echo "${CK_ARM64:-1}" ;; *) exit 1 ;; esac');
  S('pkgutil', 'echo "pkgutil $*" >> "' + D + '/pkg.log"; cat "' + D + '/pkgsig.txt"');
  S('spctl', 'echo "spctl $*" >> "' + D + '/pkg.log"; cat "' + D + '/spctl.txt" >&2');
  S('installer', 'echo "$*" >> "' + D + '/installer.log"; mkdir -p "$QAC_ROOT/opt/homebrew/bin" && cp "' + D + '/brew-stub" "$QAC_ROOT/opt/homebrew/bin/brew" && chmod +x "$QAC_ROOT/opt/homebrew/bin/brew"');

  // The folder update-mac.sh works in: the last check (scan.json) and the update log.
  const data = path.join(dir, 'data');
  write(path.join(data, 'scan.json'), JSON.stringify(opts.scan || scan(), null, 1));

  const baseEnv = Object.assign({}, process.env, {
    CK_BIN: posix(bin), CK_STUB: D, QAC_ROOT: posix(root), QAC_USER: 'pat',
    QAC_PLISTBUDDY: posix(path.join(bin, 'PlistBuddy')), QAC_INDEX_FILE: posix(path.join(stub, 'index.json')),
    QAC_NET_URL: 'http://net.test/check', QAC_OPEN_WAIT: '0', QAC_SU_TIMEOUT: '20', TZ: 'UTC', LC_ALL: 'C'
  });
  const run = (script, args, input, env) => spawnSync(bashPath, ['-c', 'export PATH="$CK_BIN:$PATH"; bash "$CK_SCRIPT" "$@"', 'bash'].concat(args),
    { env: Object.assign({}, baseEnv, { CK_SCRIPT: posix(path.join(res, 'collect', script)) }, env || {}), encoding: 'utf8', timeout: 120000, input: input || '' });
  const update = (args, env) => run('update-mac.sh', ['--data-dir', posix(data)].concat(args), '', env);
  const plan = (p) => { const f = path.join(dir, 'plan.json'); write(f, JSON.stringify(p)); return posix(f); };
  const runDir = path.join(dir, 'run');
  // The update as the app runs it (--embed): the run folder gets choices.json and progress.jsonl, and the plan.
  const start = (env) => {
    const proc = spawn(bashPath, ['-c', 'export PATH="$CK_BIN:$PATH"; bash "$CK_SCRIPT" "$@"', 'bash', '--embed', posix(runDir), '--data-dir', posix(data)],
      { env: Object.assign({}, baseEnv, { CK_SCRIPT: posix(path.join(res, 'collect', 'update-mac.sh')), QAC_HOST: 'Guard & Guide' }, env || {}), stdio: 'ignore' });
    return { proc, done: new Promise((resolve) => proc.on('exit', (c) => resolve(c))) };
  };
  const progress = () => lines(path.join(runDir, 'progress.jsonl')).map((l) => { try { return JSON.parse(l); } catch (e) { return null; } }).filter(Boolean);
  return {
    dir, stub, root, res, data, run, update, plan, runDir, start, progress,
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
      programs: 12, updatesHere: 4, newerElsewhere: 1
    });
    const by = Object.fromEntries(out.programs.map((p) => [p.name, p]));
    // (Adobe Acrobat: a newer version that its own updater installs; the report lists it under
    // Program updates, so it is suggested here too, as Keep, with how it updates)
    assert.deepEqual(Object.keys(by).sort(), ['Adobe Acrobat', 'Adobe Flash Player', 'Firefox', 'Google Chrome', 'MacKeeper', 'Microsoft Word', 'Pat\'s Tool & Co', 'TeamViewer', 'git']);
    assert.deepEqual([by['Adobe Acrobat'].newer, by['Adobe Acrobat'].canUpdate, by['Adobe Acrobat'].action], [true, false, 'keep']);
    // Firefox, which Homebrew did not install: Homebrew can install the newest version in its place.
    assert.deepEqual([by.Firefox.updater, by.Firefox.brewId, by.Firefox.brewKind, by.Firefox.handover, by.Firefox.needsBrew, by.Firefox.action],
      ['brew', 'firefox', 'cask', true, false, 'update']);

    // The same verdicts as the report (app/engine.js appReview), for every app still on the Mac.
    const report = Engine.appReview(Engine.prepare(scan())).filter((x) => x.name !== 'Ghost');
    assert.deepEqual(out.programs.filter((p) => p.kind).map((p) => [p.name, p.kind, p.verdict]).sort(),
      report.map((x) => [x.name, x.kind, x.verdict]).sort());
    assert.deepEqual([by.MacKeeper.verdict, by.MacKeeper.action, by.MacKeeper.path, by.MacKeeper.canRemove], ['remove', 'keep', '/Applications/MacKeeper.app', true], 'suggested for removal, but Remove is never set for the person');
    assert.deepEqual([by.TeamViewer.verdict, by.TeamViewer.action], ['ask', 'keep'], 'remote tools are asked about, not removed');
    assert.equal(by['Adobe Flash Player'].source, 'none');
    // A plug-in, not an app: words for what can be done, as it cannot be done here.
    assert.match(by['Adobe Flash Player'].why, /It is a browser plug-in, not an app, so it cannot be removed here\. Ask someone who knows Macs to remove it\.$/);
    assert.ok(!/Applications folder/.test(by['Adobe Flash Player'].why));

    // Homebrew: the live app version (not the one from the check) against Homebrew's newest.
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
    assert.equal(fs.existsSync(path.join(mac.data, 'update.json')), false);
  } finally {
    mac.cleanup();
  }
});

test('helper choices: newer versions from Homebrew\'s public list, how each app updates, macOS updates sorted', { skip: false }, () => {
  const mac = makeMac();
  try {
    const f = (name, text) => { const p = path.join(mac.dir, name); write(p, text); return p; };
    const inputs = f('inputs.json', JSON.stringify({ user: 'pat', os: '26.1', dryRun: false, brew: 'ok', mau_state: 'ok', index_state: 'ok' }));
    const scanFile = path.join(mac.data, 'scan.json');
    const r = spawnSync(process.execPath, [HELPER, 'choices', mac.root, inputs, scanFile, path.join(ROOT, 'apps', 'core', 'collect', 'rules.json'),
      path.join(mac.stub, 'outdated.json'), path.join(mac.stub, 'casks.json'), path.join(mac.stub, 'su.txt'), path.join(mac.stub, 'mau.txt'), path.join(mac.stub, 'index.json')], { encoding: 'utf8' });
    assert.equal(r.status, 0, r.stderr);
    const c = JSON.parse(r.stdout);
    const by = Object.fromEntries(c.programs.map((p) => [p.name, p]));
    assert.deepEqual([c.label, c.os, c.model], ['Test Mac', 'macOS 26.1', 'Mac mini (2024)']);
    // Apple's own apps and apps no longer there are left out; the rest are all listed.
    assert.deepEqual(Object.keys(by).sort(), ['Adobe Acrobat', 'Adobe Flash Player', 'Firefox', 'Google Chrome', 'MacKeeper', 'Microsoft Word', 'Pat\'s Tool & Co', 'Spotify', 'TeamViewer', 'Things3', 'git', 'zoom.us']);
    // Homebrew answers here, so Firefox (directly in /Applications, a cask that only puts the app
    // in place) can be handed over to it; how it updates itself is kept for the page.
    assert.deepEqual([by.Firefox.newer, by.Firefox.available, by.Firefox.canUpdate, by.Firefox.handover, by.Firefox.how], [true, '133.0', true, true, 'It updates itself: open it and choose Check for Updates.']);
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
    // Apple's own App Store apps count too, though they are not listed; the ones that come with macOS do not.
    const ap = choicesFor({ apps: [['Pages', '14.2', 'com.apple.iWork.Pages', 'App Store'], ['Safari', '26.1', 'com.apple.Safari', 'Apple']] }).c;
    assert.deepEqual([ap.appStore.apps, ap.programs], [1, []]);

    // Offline, with no Homebrew and no AutoUpdate answer: every app is still listed, and the
    // macOS updates come from the last check.
    const inputs2 = f('inputs2.json', JSON.stringify({ user: 'pat', os: '10.13.6', brew: 'none', mau_state: 'timeout', index_state: 'offline' }));
    const r2 = spawnSync(process.execPath, [HELPER, 'choices', mac.root, inputs2, scanFile, path.join(ROOT, 'apps', 'core', 'collect', 'rules.json'), '-', '-', '-', '-', '-'], { encoding: 'utf8' });
    assert.equal(r2.status, 0, r2.stderr);
    const c2 = JSON.parse(r2.stdout);
    assert.equal(c2.programs.length, 11);
    assert.ok(c2.programs.every((p) => !p.canUpdate));
    assert.deepEqual([c2.brew.found, c2.mau.checked, c2.mau.why, c2.index.why], [false, false, 'timeout', 'offline']);
    assert.deepEqual([c2.macos.source, c2.macos.where, c2.appStore.separate], ['before', 'appstore', false]);
    assert.equal(c2.macos.pending[0].title, 'macOS Tahoe 26.2');

    // A Windows check is turned away.
    const win = f('win.json', JSON.stringify({ platform: 'windows', software: { apps: [] } }));
    const r3 = spawnSync(process.execPath, [HELPER, 'choices', mac.root, inputs, win, path.join(ROOT, 'apps', 'core', 'collect', 'rules.json'), '-', '-', '-', '-', '-'], { encoding: 'utf8' });
    assert.notEqual(r3.status, 0);
  } finally {
    mac.cleanup();
  }
});

test('helper appupdates: a Homebrew cask is named by its app, with the app\'s own version; one that updated itself is left out', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-au-'));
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
    assert.deepEqual(run(index), [['OK', '1', '1', '0'], ['U', 'formula', 'git', 'git', '2.40.0', '2.47.1'], ['U', 'cask', 'Google Chrome', 'google-chrome', '120.0', '131.0'],
      ['U', 'cask', 'Slack', 'slack', '4.40', '4.41'], ['U', 'cask', 'no-index', 'no-index', '1', '2']]);
    // Offline (no public list): the app is found by its name.
    assert.deepEqual(run('-'), [['OK', '1', '0', '0'], ['U', 'formula', 'git', 'git', '2.40.0', '2.47.1'], ['U', 'cask', 'Google Chrome', 'google-chrome', '120.0', '131.0'],
      ['U', 'cask', 'slack', 'slack', '4.40', '4.41'], ['U', 'cask', 'no-index', 'no-index', '1', '2']]);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

// What the check finds with the public list only, for apps [name, version, bundle id]: the number of apps that
// could not be compared, then [entry of the list, the version here, the newer version] for each.
function newerFor(apps, index, osVersion, arch) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-au-'));
  try {
    const f = (name, v) => { const p = path.join(dir, name); fs.writeFileSync(p, JSON.stringify(v)); return p; };
    const r = spawnSync(process.execPath, [HELPER, 'appupdates', f('apps.json', apps.map(([name, version, bundleId]) => ({ name, file: name + '.app', version, bundleId: bundleId || 'com.example.app', signer: 'Developer ID: Example' }))),
      f('index.json', index), osVersion, '-', arch || 'arm64', path.join(ROOT, 'apps', 'core', 'collect', 'rules.json')], { encoding: 'utf8' });
    assert.equal(r.status, 0, r.stderr);
    const [head, ...rows] = r.stdout.trim().split('\n').map((l) => l.split(US));
    assert.deepEqual(head.slice(0, 3), ['OK', '0', '1']);
    return [+head[3], ...rows.map((x) => [x[3], x[4], x[5]])];
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
}
// An entry of the public list that puts these apps in place; more: what is different, or added.
const entry = (token, version, files, more) => Object.assign({ token, version, artifacts: [].concat(files).map((n) => ({ app: [n + '.app'] })) }, more);
const pkgEntry = (token, version, files, quit) => ({ token, version, artifacts: [{ pkg: [token + '.pkg'] }, { uninstall: [{ quit }] }, { uninstall: [{ delete: [].concat(files).map((n) => '/Applications/' + n + '.app') }] }] });

test('helper appupdates: an app whose newer versions need a newer macOS, and a build number, are not updates', () => {
  // As Homebrew's public list has them (formulae.brew.sh/api/cask.json): versions for older macOS
  // under "variations" (never one from before macOS 11), and a cask whose version is a build number.
  const v = (version) => ({ version });
  const index = [entry('calibre', '9.20.0', 'calibre', { depends_on: { macos: {} }, variations: { ventura: v('9.6.0'), arm64_ventura: v('9.6.0'), monterey: v('7.26.0'), arm64_monterey: v('7.26.0'),
    big_sur: v('6.29.0'), arm64_big_sur: v('6.29.0'), x86_64_linux: v('1') } }), entry('android-file-transfer', '5071136', 'Android File Transfer'), entry('vlc', '3.0.21', 'VLC'),
  entry('zotero', '9.0', 'Zotero', { depends_on: { macos: { '>=': ['10.12'] } } })];
  const apps = [['calibre', '3.48.0'], ['Android File Transfer', '1.0.12'], ['VLC', '3.0.1'], ['Zotero', '5.0']];
  const VLC = ['vlc', '3.0.1', '3.0.21'], ZOTERO = ['zotero', '5.0', '9.0'];
  // macOS 10.12: calibre 9 does not run there, and no older version is listed for it. The list says nothing
  // about VLC on a macOS that old: not an update, and counted as not compared.
  assert.deepEqual(newerFor(apps, index, '10.12.6', 'x86_64'), [1, ZOTERO]);
  // macOS 12: the version listed for Monterey, on either processor. macOS 15 (newer than every one listed): the newest.
  for (const arch of ['x86_64', 'arm64']) assert.deepEqual(newerFor(apps, index, '12.7.6', arch), [0, ['calibre', '3.48.0', '7.26.0'], VLC, ZOTERO], arch);
  assert.deepEqual(newerFor(apps, index, '15.1'), [0, ['calibre', '3.48.0', '9.20.0'], VLC, ZOTERO]);
});

test('helper appupdates: the entry of the list for this app and this processor', () => {
  // Blender 5 is for Apple silicon only: the list gives Intel Macs the last one for them.
  const blender = [entry('blender', '5.0.1', 'Blender', { variations: { tahoe: { version: '4.5.5' }, sequoia: { version: '4.5.5' } } })];
  assert.deepEqual(newerFor([['Blender', '4.5.5']], blender, '26.2', 'x86_64'), [0]);
  assert.deepEqual(newerFor([['Blender', '4.5.5']], blender, '26.2', 'arm64'), [0, ['blender', '4.5.5', '5.0.1']]);
  // Two entries for Zoom, of one version: which of them it is does not matter.
  const zoom = [pkgEntry('zoom', '7.2.0.1234', 'zoom.us', 'us.zoom.xos'), pkgEntry('zoom-for-it-admins', '7.2.0.1234', 'zoom.us', 'us.zoom.xos')];
  assert.deepEqual(newerFor([['zoom.us', '6.0.4', 'us.zoom.xos']], zoom, '26.2').slice(0, 2).map((x) => x && x[2] || x), [0, '7.2.0.1234']);
  // Two lines of LibreOffice: an update when both are newer; not known when only one of them is.
  const libre = [entry('libreoffice', '26.2.1', 'LibreOffice'), entry('libreoffice-still', '25.8.4', 'LibreOffice')];
  assert.deepEqual(newerFor([['LibreOffice', '25.2.0']], libre, '26.2'), [0, ['libreoffice-still', '25.2.0', '25.8.4']]);
  assert.deepEqual(newerFor([['LibreOffice', '25.8.4']], libre, '26.2'), [1]);
  assert.deepEqual(newerFor([['LibreOffice', '26.2.1']], libre, '26.2'), [0]);
  // Teams has an entry of its own, and is in the Office package, whose version is not Teams'. The build number
  // of that package beside Word's own version says nothing.
  const office = [pkgEntry('microsoft-office', '16.104.25120811', ['Microsoft Word', 'Microsoft Teams'], 'com.microsoft.word'), pkgEntry('microsoft-word', '16.104.25120811', 'Microsoft Word', 'com.microsoft.word'),
    pkgEntry('microsoft-teams', '25306.805.4102.7211', 'Microsoft Teams', 'com.microsoft.teams2')];
  assert.deepEqual(newerFor([['Microsoft Teams', '25290.302.4044.3989', 'com.microsoft.teams2'], ['Microsoft Word', '16.104.1', 'com.microsoft.Word']], office, '26.2'),
    [0, ['microsoft-teams', '25290.302.4044.3989', '25306.805.4102.7211']]);
  assert.deepEqual(newerFor([['Microsoft Word', '16.103.4', 'com.microsoft.Word']], office, '26.2'), [0, ['microsoft-word', '16.103.4', '16.104.25120811']]);
  // Firefox's ESR line is compared with its own entry, the usual Firefox never with that one.
  const firefox = [entry('firefox', '162.0.1', 'Firefox'), entry('firefox@esr', '153.9.0esr', 'Firefox')];
  assert.deepEqual(newerFor([['Firefox', '153.8.0']], firefox, '26.2'), [0, ['firefox@esr', '153.8.0', '153.9.0esr']]);
  assert.deepEqual(newerFor([['Firefox', '153.9.0']], firefox, '26.2'), [0]);
  assert.deepEqual(newerFor([['Firefox', '162.0']], firefox, '26.2'), [0, ['firefox', '162.0', '162.0.1']]);
  // Thunderbird has an ESR line too.
  const thunderbird = [entry('thunderbird', '162.0', 'Thunderbird'), entry('thunderbird@esr', '153.9.0esr', 'Thunderbird')];
  assert.deepEqual(newerFor([['Thunderbird', '153.9.0']], thunderbird, '26.2'), [0]);
  assert.deepEqual(newerFor([['Thunderbird', '153.8.0']], thunderbird, '26.2'), [0, ['thunderbird@esr', '153.8.0', '153.9.0esr']]);
  assert.deepEqual(newerFor([['Thunderbird', '161.0']], thunderbird, '26.2'), [0, ['thunderbird', '161.0', '162.0']]);
  // Brave's file has Chromium's main number in front of Brave's own version; the list has only its own.
  const brave = [entry('brave-browser', '1.101.68.0,201.68', 'Brave Browser')];
  assert.deepEqual(newerFor([['Brave Browser', '150.1.92.141', 'com.brave.Browser']], brave, '26.2'), [0, ['brave-browser', '1.92.141', '1.101.68.0']]);
  assert.deepEqual(newerFor([['Brave Browser', '159.1.101.68', 'com.brave.Browser']], brave, '26.2'), [0]);
  // Two copies of one app: each is compared.
  assert.deepEqual(newerFor([['VLC', '3.0.1'], ['VLC', '3.0.21']], [entry('vlc', '3.0.21', 'VLC')], '26.2'), [0, ['vlc', '3.0.1', '3.0.21']]);
  // An entry that names its app twice is one entry.
  assert.deepEqual(newerFor([['Outline', '1.0']], [entry('outline', '1.2', ['Outline', 'Outline'])], '26.2'), [0, ['outline', '1.0', '1.2']]);
  // A browser with a last version for this macOS (Chrome 138 on macOS 11) is judged by that one, whatever the list has.
  const chrome = [entry('google-chrome', '159.0.7000.10', 'Google Chrome')];
  assert.deepEqual(newerFor([['Google Chrome', '138.0.7204.1', 'com.google.Chrome']], chrome, '11.7.10', 'x86_64'), [0]);
  assert.deepEqual(newerFor([['Google Chrome', '138.0.7204.1', 'com.google.Chrome']], chrome, '26.2'), [0, ['google-chrome', '138.0.7204.1', '159.0.7000.10']]);
});

test('helper appupdates: a third number that is a fix (162.0 to 162.0.1) is an update; a build number or a shorter version is not', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-au3-'));
  try {
    const f = (name, v) => { const p = path.join(dir, name); fs.writeFileSync(p, JSON.stringify(v)); return p; };
    const app = (name, version) => ({ name, file: name + '.app', version, bundleId: 'com.example.' + name.toLowerCase(), signer: 'Developer ID: Example' });
    const apps = f('apps.json', [app('Firefox', '162.0'), app('Same', '2.1'), app('Build', '1.5'), app('Short', '159'), app('Ahead', '162.1'), app('Four', '8.2'), app('Brewed', '7.3')]);
    const cask = (token, name, version) => ({ token, version, artifacts: [{ app: [name + '.app'] }] });
    const index = f('index.json', [cask('firefox', 'Firefox', '162.0.1'), cask('same', 'Same', '2.1.0'), cask('build', 'Build', '1.5.4521'),
      cask('short', 'Short', '159.1'), cask('ahead', 'Ahead', '162.0.5'), cask('four', 'Four', '8.2.3.1170')]);
    // Homebrew's own answer for a cask it installed: shown only when the app has not already updated itself.
    const outdated = f('outdated.json', { formulae: [], casks: [{ name: 'brewed', installed_versions: ['7.3'], current_version: '7.3.2' }] });
    const r = spawnSync(process.execPath, [HELPER, 'appupdates', apps, index, '26.1', outdated], { encoding: 'utf8' });
    assert.equal(r.status, 0, r.stderr);
    assert.deepEqual(r.stdout.trim().split('\n').map((l) => l.split(US)), [['OK', '1', '1', '0'], ['U', 'cask', 'Brewed', 'brewed', '7.3', '7.3.2'],
      ['U', 'app', 'Firefox', 'firefox', '162.0', '162.0.1'], ['U', 'app', 'Four', 'four', '8.2', '8.2.3.1170']]);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('update-mac.sh: update.json keeps plain words for the report; commands and error codes are shown only on the page', { skip }, () => {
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
    const run = readJson(path.join(mac.data, 'update.json')).runs[0];
    assert.deepEqual(run.programs.map((p) => [p.name, p.result, p.code, p.message]), [
      ['Google Chrome', 'failed', 1, 'It needs the Mac\'s administrator password, which this step never types.'],
      ['git', 'failed', 1, 'Homebrew could not update it. Try again later.'],
      ['Microsoft Word', 'failed', 3, 'Microsoft AutoUpdate could not update it. Open the app and choose Help > Check for Updates.']]);
    // The details are for the page only.
    assert.match(r.stdout, /Update it from the program itself, or ask someone you trust to help\./);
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
      ['uninstall --cask zoom', 'fetch --cask google-chrome', 'upgrade --cask --greedy google-chrome', 'upgrade git']);
    assert.ok(mac.log('brew').every((l) => /NONINTERACTIVE=1 SUDO_ASKPASS=\/usr\/bin\/false$/.test(l)));
    assert.deepEqual(mac.log('mau'), ['--list', '--install --apps MSau04 MSWD2019']);
    assert.deepEqual(mac.log('finder'), [posix(path.join(mac.root, 'Applications', 'MacKeeper.app'))]);
    assert.deepEqual(mac.log('open'), ['macappstore://showUpdatesPage', 'x-apple.systempreferences:com.apple.Software-Update-Settings.extension']);
    assert.deepEqual(mac.log('su').concat(mac.log('net')), [], 'a plan runs without the online checks');
    assert.ok(fs.existsSync(path.join(mac.root, 'Users', 'pat', '.Trash', 'MacKeeper.app')), 'MacKeeper is in the Trash');
    assert.ok(!fs.existsSync(path.join(mac.root, 'Applications', 'MacKeeper.app')));
    assert.ok(!fs.existsSync(path.join(mac.root, 'Applications', 'zoom.us.app')));
    for (const kept of ['Safari.app', 'TeamViewer.app', 'Firefox.app']) assert.ok(fs.existsSync(path.join(mac.root, 'Applications', kept)), kept + ' is untouched');

    const u = readJson(path.join(mac.data, 'update.json'));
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
      ['Safari', 'remove', 'failed', 'It is not one of the apps your last check found.'],
      ['passwd', 'remove', 'failed', 'Only apps in the Applications folders can be removed here.'],
      ['Sneaky', 'remove', 'failed', 'Only apps in the Applications folders can be removed here.'],
      ['Other', 'remove', 'failed', 'Only apps in the Applications folders can be removed here.'],
      ['Ghost', 'remove', 'failed', 'It is not one of the apps your last check found.'],
      ['TeamViewer', 'remove', 'failed', 'It is not one of the Homebrew apps on this Mac.'],
      ['Google Chrome', 'update', 'done', 'Updated to 131.0.2'],
      ['git', 'update', 'done', 'Updated to 2.47.1'],
      ['Injected', 'update', 'failed', 'Homebrew does not know it by that name.'],
      ['Firefox', 'update', 'failed', 'Homebrew does not list an update for it.'],
      ['Microsoft Word', 'update', 'done', 'Updated to 16.90.24120731'],
      ['Excel', 'update', 'failed', 'Microsoft AutoUpdate does not list an update for it.'],
      ['Odd', 'update', 'failed', 'Microsoft AutoUpdate does not know it by that name.']
    ]);
    // The page keeps the words the report adds itself.
    assert.match(r.stdout, /Remove Ghost\n +Not removed: it is not one of the apps your last check found\./);
    const chrome = run.programs.find((p) => p.name === 'Google Chrome');
    assert.deepEqual([chrome.id, chrome.version, chrome.available, chrome.code], ['google-chrome', '120.0.1', '131.0.2', 0]);
    assert.deepEqual([run.programs[0].id, run.programs[0].available, run.programs[2].code], ['com.mackeeper.MacKeeper', null, null]);

    // The report model reads it.
    const model = Engine.reportModel([{ at: '2026-12-16T10:00:00Z', scan: scan() }], u);
    assert.deepEqual(model.history.map((h) => h.kind), ['update', 'check']);

    // A second run is added to the same file.
    const r2 = mac.update(['--plan-file', mac.plan({ programs: [], appStore: true })]);
    assert.equal(r2.status, 0, r2.stderr + r2.stdout);
    assert.equal(readJson(path.join(mac.data, 'update.json')).runs.length, 2);
  } finally {
    mac.cleanup();
  }
});

test('update-mac.sh: an app\'s own uninstaller is listed with it and goes to the Trash with it', { skip }, () => {
  const s = scan();
  s.software.apps.push({ name: 'Torch', version: '25.0', bundleId: 'com.torch.browser', signer: 'unsigned', location: null, icon: null },
    { name: 'Uninstall Torch', version: '1.0', bundleId: 'com.torch.uninstall', signer: 'unsigned', location: null, icon: null });
  const mac = makeMac({
    scan: s,
    setup: ({ root }) => {
      for (const [n, id] of [['Torch', 'com.torch.browser'], ['Uninstall Torch', 'com.torch.uninstall']]) {
        write(path.join(root, 'Applications', n + '.app', 'Contents', 'Info.plist'), infoPlist(id, '1.0'));
        write(path.join(root, 'Applications', n + '.app', 'Contents', 'MacOS', 'app'), 'bin');
      }
    }
  });
  try {
    const inputs = path.join(mac.dir, 'inputs.json');
    write(inputs, JSON.stringify({ user: 'pat', os: '26.1', brew: 'none', mau_state: 'none', index_state: 'skipped' }));
    const h = spawnSync(process.execPath, [HELPER, 'choices', mac.root, inputs, path.join(mac.data, 'scan.json'), path.join(ROOT, 'apps', 'core', 'collect', 'rules.json'), '-', '-', '-', '-', '-'], { encoding: 'utf8' });
    assert.equal(h.status, 0, h.stderr);
    const by = Object.fromEntries(JSON.parse(h.stdout).programs.map((p) => [p.name, p]));
    assert.ok(!by['Uninstall Torch'], 'no row of its own');
    assert.deepEqual(by.Torch.extras, [{ name: 'Uninstall Torch', path: '/Applications/Uninstall Torch.app', bundleId: 'com.torch.uninstall' }]);
    assert.match(by.Torch.why, /Its uninstaller, Uninstall Torch, goes with it\.$/);
    // The app plans both (as QacUpdates.m buildPlan does); both go to the Trash.
    const r = mac.update(['--plan-file', mac.plan({ programs: [
      { name: 'Torch', id: 'com.torch.browser', action: 'remove', kind: 'app', path: '/Applications/Torch.app' },
      { name: 'Uninstall Torch', id: 'com.torch.uninstall', action: 'remove', kind: 'app', path: '/Applications/Uninstall Torch.app' }
    ] })]);
    assert.equal(r.status, 0, r.stderr + r.stdout);
    for (const n of ['Torch.app', 'Uninstall Torch.app']) {
      assert.ok(fs.existsSync(path.join(mac.root, 'Users', 'pat', '.Trash', n)), n + ' is in the Trash');
      assert.ok(!fs.existsSync(path.join(mac.root, 'Applications', n)));
    }
    assert.deepEqual(readJson(path.join(mac.data, 'update.json')).runs[0].programs.map((p) => [p.name, p.action, p.result]),
      [['Torch', 'remove', 'done'], ['Uninstall Torch', 'remove', 'done']]);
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
    const run = readJson(path.join(mac.data, 'update.json')).runs[0];
    const by = Object.fromEntries(run.programs.map((p) => [p.name, p]));
    assert.deepEqual([by['Google Chrome'].result, by['Google Chrome'].message], ['failed', 'It was open, so it was skipped. Quit it, then update again.']);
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
    assert.equal(fs.existsSync(path.join(mac.data, 'update.json')), false);

    // A tampered file is kept beside the new one.
    const bad = '{"runs":[]};globalThis.HACKED=1;({"a":1}';
    write(path.join(mac.data, 'update.json'), bad);
    const r2 = mac.update(['--plan-file', mac.plan({ programs: [], appStore: true })]);
    assert.equal(r2.status, 0, r2.stderr + r2.stdout);
    assert.equal(readJson(path.join(mac.data, 'update.json')).runs.length, 1);
    const kept = fs.readdirSync(mac.data).filter((f) => /^update \(unreadable .*\)\.json$/.test(f));
    assert.equal(kept.length, 1);
    assert.equal(fs.readFileSync(path.join(mac.data, kept[0]), 'utf8'), bad);
    assert.match(r2.stdout, /The earlier update\.json could not be read\. It was kept as "update \(unreadable \.\.\.\)\.json" and a new one started\./);
  } finally {
    mac.cleanup();
  }
});

const fields = (...a) => a.join(US);
const changes = (mac) => mac.log('brew').map((l) => l.split(' | ')[0]).filter((l) => !/^(outdated|info) /.test(l));
const pause = (ms) => Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, ms);

test('update-mac.sh: a forged plan cannot add tasks, and only known tasks in the list are run', { skip }, () => {
  // An app the check never saw.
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
    assert.deepEqual(readJson(path.join(mac.data, 'update.json')).runs[0].programs.map((p) => [p.name, p.action, p.result, p.message]), [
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
  // Homebrew hangs, writing a heartbeat for up to a minute; with Chrome, when it had emptied the old app.
  const mac = makeMac({ setup: ({ stub }) => {
    write(path.join(stub, 'upgrade-git.sh'), 'i=0\nwhile [ $i -lt 240 ]; do echo . >> "$CK_STUB/beat"; sleep 0.25; i=$((i + 1)); done');
    write(path.join(stub, 'upgrade-google-chrome.sh'), 'rm -rf "$QAC_ROOT/Applications/Google Chrome.app/Contents"\nsleep 60');
  } });
  try {
    const r = mac.update(['--plan-file', mac.plan({ programs: FULL_PLAN.programs.slice(0, 2) })], { QAC_TIME_LIMIT: '4' });
    assert.equal(r.status, 0, r.stderr + r.stdout);
    assert.deepEqual(readJson(path.join(mac.data, 'update.json')).runs[0].programs.map((p) => [p.name, p.result, p.message]), [
      ['Google Chrome', 'failed', 'Stopped after an hour without finishing. The app is not there any more. Install it again from its maker\'s website.'],
      ['git', 'failed', 'Stopped after an hour without finishing.']]);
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
      // Slack was installed with Homebrew after the check and is open; notion's app is
      // nowhere to be found (neither brew info nor the public list knows it). Airfoil is closed, but the
      // app that came with it is open.
      const o = JSON.parse(JSON.stringify(OUTDATED));
      o.casks.push({ name: 'slack', installed_versions: ['4.40.0'], current_version: '4.41.105' }, { name: 'notion', installed_versions: ['3.0'], current_version: '4.1' }, { name: 'airfoil', installed_versions: ['5.12.6'], current_version: '5.13.0' });
      write(path.join(stub, 'outdated.json'), JSON.stringify(o));
      const c = JSON.parse(JSON.stringify(CASKS));
      c.casks.push({ token: 'slack', name: ['Slack'], artifacts: [{ app: ['Slack.app'] }] }, { token: 'airfoil', name: ['Airfoil'], artifacts: [{ app: ['Airfoil.app'] }, { app: ['Airfoil Satellite.app'] }] });
      write(path.join(stub, 'casks.json'), JSON.stringify(c));
      write(path.join(root, 'Applications', 'Slack.app', 'Contents', 'Info.plist'), infoPlist('com.tinyspeck.slackmacgap', '4.40.0'));
      for (const n of ['Airfoil', 'Airfoil Satellite']) write(path.join(root, 'Applications', n + '.app', 'Contents', 'Info.plist'), infoPlist('com.rogueamoeba.' + n.replace(' ', ''), '5.12.6'));
      write(path.join(stub, 'ps.txt'), '/sbin/launchd\n' + ['Slack', 'Airfoil Satellite'].map((n) => posix(path.join(root, 'Applications', n + '.app')) + '/Contents/MacOS/' + n + '\n').join(''));
    }
  });
  try {
    const r = mac.update(['--plan-file', mac.plan({ programs: [
      { name: 'Slack', id: 'slack', action: 'update', kind: 'cask' },
      { name: 'notion', id: 'notion', action: 'update', kind: 'cask' }
    ] })]);
    assert.equal(r.status, 0, r.stderr + r.stdout);
    const r2 = mac.update(['--plan-file', mac.plan({ programs: [{ name: 'notion', id: 'notion', action: 'remove', kind: 'cask' }, { name: 'Airfoil', id: 'airfoil', action: 'remove', kind: 'cask' }] })]);
    assert.equal(r2.status, 0, r2.stderr + r2.stdout);
    assert.deepEqual(changes(mac), [], 'nothing is run on an app that is open or could not be checked');
    assert.deepEqual(readJson(path.join(mac.data, 'update.json')).runs.map((x) => x.programs.map((p) => [p.name, p.action, p.result, p.message])), [[
      ['Slack', 'update', 'failed', 'It was open, so it was skipped. Quit it, then update again.'],
      ['notion', 'update', 'failed', 'Its app was not found, so it could not be checked that it is closed.']
    ], [
      ['notion', 'remove', 'failed', 'Its app was not found, so it could not be checked that it is closed.'],
      ['Airfoil', 'remove', 'failed', 'Airfoil Satellite was open, so Airfoil was not removed. Quit Airfoil Satellite, then try again.']
    ]]);
    // The page offers neither for notion, and says how to do it by hand.
    const inputs = path.join(mac.dir, 'inputs.json');
    write(inputs, JSON.stringify({ user: 'pat', os: '26.1', brew: 'ok', mau_state: 'none', index_state: 'skipped' }));
    const h = spawnSync(process.execPath, [HELPER, 'choices', mac.root, inputs, path.join(mac.data, 'scan.json'), path.join(ROOT, 'apps', 'core', 'collect', 'rules.json'),
      path.join(mac.stub, 'outdated.json'), path.join(mac.stub, 'casks.json'), '-', '-', '-'], { encoding: 'utf8' });
    assert.equal(h.status, 0, h.stderr);
    const by = Object.fromEntries(JSON.parse(h.stdout).programs.map((p) => [p.name, p]));
    assert.deepEqual([by.notion.canUpdate, by.notion.canRemove, by.notion.action], [false, false, 'keep']);
    assert.match(by.notion.how, /Update it from the program itself\./);
    assert.deepEqual([by.Slack.canUpdate, by.Slack.canRemove, by.Slack.waits], [true, true, ['/Applications/Slack.app']]);
  } finally {
    mac.cleanup();
  }
});

test('update-mac.sh: when saving fails, a readable update.json is kept as it is', { skip }, () => {
  const mac = makeMac();
  try {
    const file = path.join(mac.data, 'update.json');
    const r = mac.update(['--plan-file', mac.plan({ programs: [], appStore: true })]);
    assert.equal(r.status, 0, r.stderr + r.stdout);
    const good = fs.readFileSync(file, 'utf8');
    const r2 = mac.update(['--plan-file', mac.plan({ programs: [], appStore: true })], { CK_FAIL_MODE: 'merge' });
    assert.equal(r2.status, 1, r2.stderr + r2.stdout);
    assert.match(r2.stdout, /Could not save update\.json in /);
    assert.equal(fs.readFileSync(file, 'utf8'), good);
    assert.deepEqual(fs.readdirSync(mac.data).filter((f) => /unreadable/.test(f)), []);
  } finally {
    mac.cleanup();
  }
});

test('update-mac.sh: an ignored program is recorded, stays ignored in a later run, and helpers do not count as the app being open', { skip }, () => {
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
    const run = readJson(path.join(mac.data, 'update.json')).runs[0];
    assert.deepEqual(run.programs.map((p) => [p.name, p.action, p.result, p.message]), [
      ['Google Chrome', 'update', 'done', 'Updated to 131.0.2'], ['MacKeeper', 'ignore', 'done', 'Ignored: not suggested again']]);
    assert.ok(fs.existsSync(path.join(mac.root, 'Applications', 'MacKeeper.app')), 'ignoring changes nothing');
    // A later run: the log is kept with the last check, Ignore is preselected and it is not suggested.
    const data2 = path.join(mac.dir, 'data2');
    write(path.join(data2, 'scan.json'), fs.readFileSync(path.join(mac.data, 'scan.json'), 'utf8'));
    write(path.join(data2, 'update.json'), fs.readFileSync(path.join(mac.data, 'update.json'), 'utf8'));
    const l = mac.run('update-mac.sh', ['--data-dir', posix(data2), '--list-only']);
    assert.equal(l.status, 0, l.stderr + l.stdout);
    assert.ok(!JSON.parse(l.stdout).programs.some((p) => p.name === 'MacKeeper'), l.stdout);
    // Set back to Keep: recorded, and suggested again from then on. (Keep says nothing of one that was not ignored.)
    const k = mac.run('update-mac.sh', ['--data-dir', posix(data2), '--plan-file', mac.plan({ programs: ['MacKeeper', 'Firefox'].map((name) => ({ name, action: 'keep', path: '/Applications/' + name + '.app' })) })]);
    assert.equal(k.status, 0, k.stderr + k.stdout);
    assert.deepEqual(readJson(path.join(data2, 'update.json')).runs[1].programs.map((p) => [p.name, p.action, p.result, p.message]), [['MacKeeper', 'keep', 'done', 'Suggested again']]);
    assert.equal(choicesFor({ apps: [['MacKeeper', '5.9.2', 'com.mackeeper.MacKeeper', 'unsigned']], runs: [readJson(path.join(data2, 'update.json')).runs] }).by.MacKeeper.suggested, true);
  } finally {
    mac.cleanup();
  }
});

test('update-mac.sh: a program can be skipped while it runs (and ignored), and "Quit it for me" closes the open app', { skip }, () => {
  const mac = makeMac({
    setup: ({ stub, root }) => {
      // git hangs; Skip (and ignore) is chosen for it while it runs.
      write(path.join(stub, 'upgrade-git.sh'), 'for d in "$TMPDIR"/qac-update.*/state; do echo ignore > "$d/skip-1"; done\nsleep 30');
      write(path.join(stub, 'ps.txt'), posix(path.join(root, 'Applications', 'Google Chrome.app')) + '/Contents/MacOS/Google Chrome\n');
    }
  });
  try {
    fs.mkdirSync(path.join(mac.dir, 'tmp'));
    // "ps" also presses the button; the polite quit (osascript -e) then closes the app.
    write(path.join(mac.dir, 'bin', 'ps'), '#!/bin/bash\ncase "$*" in *ppid=*) exit 0 ;; esac\nfor d in "$TMPDIR"/qac-update.*/state; do [ -f "$CK_STUB/asked" ] || echo quit > "$d/quit-0"; done\ncat "$CK_STUB/ps.txt"\n', 0o755);
    write(path.join(mac.dir, 'bin', 'osascript'), fs.readFileSync(path.join(mac.dir, 'bin', 'osascript'), 'utf8')
      .replace('if [ "$1" = -e ]; then\n', 'if [ "$1" = -e ]; then\n  case "$*" in *"to quit"*) for a; do last="$a"; done; echo "$last" >> "$CK_STUB/asked"; : > "$CK_STUB/ps.txt"; exit 0 ;; esac\n'), 0o755);
    const t0 = Date.now();
    const r = mac.update(['--plan-file', mac.plan({ programs: FULL_PLAN.programs.slice(0, 2) })], { TMPDIR: posix(path.join(mac.dir, 'tmp')), QAC_OPEN_WAIT: '30' });
    assert.equal(r.status, 0, r.stderr + r.stdout);
    assert.ok(Date.now() - t0 < 60000, 'the hung update was stopped');
    assert.deepEqual(lines(path.join(mac.stub, 'asked')), ['com.google.Chrome']);
    assert.deepEqual(readJson(path.join(mac.data, 'update.json')).runs[0].programs.map((p) => [p.name, p.action, p.result, p.message]), [
      ['Google Chrome', 'update', 'done', 'Updated to 131.0.2'], ['git', 'ignore', 'done', 'Ignored: not suggested again']]);
  } finally {
    mac.cleanup();
  }
});

test('update-mac.sh: Skip stops a download; once Homebrew changes an app, it is left to finish', { skip }, () => {
  const press = (i, what) => 'for d in "$TMPDIR"/qac-update.*/state; do echo ' + what + ' > "$d/skip-' + i + '"; done\n';
  const slack = '"$QAC_ROOT/Applications/Slack.app/Contents"';
  const mac = makeMac({
    setup: ({ stub, root }) => {
      const o = JSON.parse(JSON.stringify(OUTDATED)), c = JSON.parse(JSON.stringify(CASKS)), s = cask2('slack', 'Slack', '4.40.0', '4.41.105');
      o.casks.push(s.o);
      c.casks.push(s.c);
      write(path.join(stub, 'outdated.json'), JSON.stringify(o));
      write(path.join(stub, 'casks.json'), JSON.stringify(c));
      write(path.join(root, 'Applications', 'Slack.app', 'Contents', 'Info.plist'), infoPlist('com.tinyspeck.slackmacgap', '4.40.0'));
      write(path.join(stub, 'slack-new.plist'), infoPlist('com.tinyspeck.slackmacgap', '4.41.105'));
      // Skip is chosen when Zoom is removed already, while Chrome downloads, and while Slack is replaced
      // (Homebrew empties the old app first, then puts the new one in its place).
      write(path.join(stub, 'uninstall-zoom.sh'), 'rm -rf "$QAC_ROOT/Applications/zoom.us.app"\n' + press(0, 'skip') + 'sleep 2');
      write(path.join(stub, 'fetch-google-chrome.sh'), press(1, 'skip') + 'sleep 30');
      write(path.join(stub, 'upgrade-slack.sh'), 'rm -rf ' + slack + '\n' + press(2, 'ignore') + 'sleep 2\nmkdir -p ' + slack + ' && cp "$CK_STUB/slack-new.plist" ' + slack + '/Info.plist');
    }
  });
  try {
    fs.mkdirSync(path.join(mac.dir, 'tmp'));
    const r = mac.update(['--plan-file', mac.plan({ programs: [FULL_PLAN.programs[4], FULL_PLAN.programs[0], { name: 'Slack', id: 'slack', action: 'update', kind: 'cask' }] })], { TMPDIR: posix(path.join(mac.dir, 'tmp')) });
    assert.equal(r.status, 0, r.stderr + r.stdout);
    assert.deepEqual(changes(mac), ['uninstall --cask zoom', 'fetch --cask google-chrome', 'fetch --cask slack', 'upgrade --cask --greedy slack']);
    // What happened is said, and "do not suggest it again" counts though it came too late to skip it.
    assert.deepEqual(readJson(path.join(mac.data, 'update.json')).runs[0].programs.map((p) => [p.name, p.action, p.result, p.message]), [
      ['zoom.us', 'remove', 'done', 'Removed with Homebrew'], ['Google Chrome', 'update', 'skipped', 'Skipped'],
      ['Slack', 'update', 'done', 'Updated to 4.41.105'], ['Slack', 'ignore', 'done', 'Ignored: not suggested again']]);
    assert.match(fs.readFileSync(path.join(mac.root, 'Applications', 'Google Chrome.app', 'Contents', 'Info.plist'), 'utf8'), /120\.0\.1/, 'Chrome is as it was');
  } finally {
    mac.cleanup();
  }
});

test('update-mac.sh: an app opened again during the download is not replaced; one left open is told in the words of its task', { skip }, () => {
  const mac = makeMac({
    setup: ({ stub, root }) => {
      const open = (n) => posix(path.join(root, 'Applications', n + '.app')) + '/Contents/MacOS/' + n;
      write(path.join(stub, 'ps.txt'), open('MacKeeper') + '\n');
      write(path.join(stub, 'fetch-google-chrome.sh'), 'echo "' + open('Google Chrome') + '" > "$CK_STUB/ps.txt"');
    }
  });
  try {
    const r = mac.update(['--plan-file', mac.plan({ programs: [FULL_PLAN.programs[3], FULL_PLAN.programs[0]] })]);
    assert.equal(r.status, 0, r.stderr + r.stdout);
    assert.deepEqual(changes(mac), ['fetch --cask google-chrome'], 'downloaded, and nothing more');
    assert.deepEqual(readJson(path.join(mac.data, 'update.json')).runs[0].programs.map((p) => [p.name, p.result, p.message]), [
      ['MacKeeper', 'failed', 'It was open, so it was not removed. Quit it, then try again.'],
      ['Google Chrome', 'failed', 'It was open, so it was skipped. Quit it, then update again.']]);
  } finally {
    mac.cleanup();
  }
});

// Functions of update-mac.sh, run by themselves: BODY, with stand-ins for the macOS tools, gets ARGS.
function shell(names, body, args) {
  const text = fs.readFileSync(path.join(ROOT, 'apps', 'core', 'collect', 'update-mac.sh'), 'utf8').replace(/\r\n/g, '\n');
  const fns = names.map((n) => new RegExp('^' + n + '\\(\\) \\{(?:.*\\}|\\n[\\s\\S]*?\\n\\})$', 'm').exec(text)[0]);
  const r = spawnSync(bashPath, ['-c', fns.concat(body).join('\n'), 'bash'].concat(args || []), { encoding: 'utf8' });
  assert.equal(r.status, 0, r.stderr);
  return r.stdout.split('\n').filter(Boolean);
}

test('update-mac.sh: an open app counts as open whatever its name in launchctl\'s list; an agent of its own is not the app', { skip }, () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-open-'));
  try {
    const app = path.join(dir, 'Google Chrome.app');
    write(path.join(app, 'Contents', 'Info.plist'), 'x');
    const open = { 'application.com.google.Chrome.24182441.24182447': 1, 'com.google.Chrome.6928': 1, 'com.google.Chrome.6928.7001': 1, '[0x0-0x1b01b].com.google.Chrome': 1,
      'com.google.Chrome.agent': 0, 'com.google.Chrome.6928.agent': 0, 'com.google.Keystone.Agent': 0 };
    assert.deepEqual(shell(['app_bundle_id', 'app_open'], [
      'ps() { echo "  501 $APP/Contents/MacOS/Google Chrome"; }',
      'launchctl() { printf "PID\\tStatus\\tLabel\\n-\\t0\\tcom.example.other\\n501\\t0\\t%s\\n" "$L"; }',
      'plist() { case "$2" in *Identifier) echo com.google.Chrome ;; *) echo "Google Chrome" ;; esac; }',
      'PLISTBUDDY=plist; APP=$1; shift',
      'for L; do if app_open "$APP"; then echo "$L 1"; else echo "$L 0"; fi; done'
    ], [posix(app)].concat(Object.keys(open))), Object.keys(open).map((l) => l + ' ' + open[l]));
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('update-mac.sh: what went wrong with Homebrew, in plain words: 1Password is not a password request, and the advice fits the task', { skip }, () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-fail-'));
  try {
    const PASSWORD = 'It needs the Mac\'s administrator password, which this step never types.';
    const cases = [
      ['update', 'curl: (56) Recv failure: Connection reset by peer\nError: Download failed on Cask \'1password\' with message: https://downloads.1password.com/mac/1Password.zip', 'Could not download it. Check the internet connection, then try again.|'],
      ['update', 'Error: 1password: SHA256 mismatch', 'The download was not what Homebrew expected, so it was not installed. Try again later.|'],
      ['update', 'Error: 1password: no such file', 'Homebrew could not update it. Try again later.|(brew x stopped with code 1. It said: Error: 1password: no such file)'],
      ['update', '==> Upgrading zoom\nsudo: a terminal is required to read the password', PASSWORD + '|Update it from the program itself, or ask someone you trust to help.'],
      ['remove', 'Error: Failure while executing; it said: a password is required', PASSWORD + '|Drag it to the Trash in Finder, or ask someone you trust to help.']
    ];
    const args = [].concat(...cases.map(([verb, text], i) => { const f = path.join(dir, i + '.txt'); write(f, text + '\n'); return [verb, posix(f)]; }));
    assert.deepEqual(shell(['error_line', 'brew_failure'], ['net_ok() { :; }', 'while [ $# -gt 0 ]; do brew_failure "$2" "$1" x 1; echo "$FAIL_MSG|$FAIL_DETAIL"; shift 2; done'], args), cases.map((c) => c[2]));
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('update-mac.sh: on a network with a web proxy, curl and Homebrew are told of it (as the check does)', { skip }, () => {
  const net = (f) => /^net_page\(\)[\s\S]*?^net_ok\(\) \{\n[\s\S]*?^\}$/m.exec(fs.readFileSync(path.join(ROOT, 'apps', 'core', 'collect', f), 'utf8').replace(/\r\n/g, '\n'))[0];
  assert.equal(net('update-mac.sh'), net('assess-mac.sh'));
  assert.deepEqual(shell(['net_page', 'web_proxy', 'net_ok'], [
    'unset http_proxy https_proxy',
    'curl() { [ "$http_proxy" = http://proxy.example.com:8080 ] && echo Success; }',
    'scutil() { printf "<dictionary> {\\n  HTTPEnable : 1\\n  HTTPPort : 8080\\n  HTTPProxy : proxy.example.com\\n  HTTPSEnable : %s\\n  HTTPSPort : 8443\\n  HTTPSProxy : proxy.example.com\\n}\\n" "$ON"; }',
    'for ON in 0 1; do net_ok; echo "$? $(env | grep "_proxy=" | grep "^http" | sort | tr "\\n" " ")"; done'
  ]), ['0 http_proxy=http://proxy.example.com:8080 ', '0 http_proxy=http://proxy.example.com:8080 ']);
});

test('update-mac.sh: Check again forgets the web proxy of another network, and Go on anyway goes on where the internet cannot be tried', { skip }, () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-net-'));
  try {
    // PROXY: the one in the network settings; WAY: the way out of this network (none: directly).
    const looks = (own) => shell(['web_proxy', 'net_ok', 'net_again'], [
      'STATE="$1"; unset http_proxy https_proxy; ' + (own ? 'export http_proxy=' + own + '; ' : '') + 'OWN_PROXY="$http_proxy"',
      'net_page() { [ "${http_proxy:-}" = "$WAY" ]; }',
      'scutil() { [ -z "$PROXY" ] || printf "HTTPEnable : 1\nHTTPPort : 8080\nHTTPProxy : %s\n" "$PROXY"; }',
      'look() { printf %s "$1" > "$STATE/netcheck"; net_again; echo "$? ${http_proxy:-none}$([ -e "$STATE/netcheck" ] && echo " still asked")"; }',
      'PROXY=proxy.example.com WAY=http://proxy.example.com:8080; look',
      'PROXY= WAY=; look',
      'PROXY= WAY=http://only-a-proxy-file-knows.example.com; look; look go; look'
    ], [posix(dir)]);
    assert.deepEqual(looks(), ['0 http://proxy.example.com:8080', '0 none', '1 none', '0 none', '0 none']);
    // One that was set before the app is not touched.
    assert.equal(looks('http://mine.example.com')[2], '1 http://proxy.example.com:8080');
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('update-mac.sh: without internet it waits; Go on anyway goes on, and Start then goes on too', { skip }, async () => {
  const mac = makeMac({ setup: ({ stub }) => write(path.join(stub, 'offline'), '') });
  fs.mkdirSync(mac.runDir, { recursive: true });
  const net = () => mac.progress().filter((l) => l.t === 'net').map((l) => l.ok);
  const press = async (word, n) => { write(path.join(mac.runDir, 'netcheck'), word); await waitFor(() => net().length === n, 30000, 'an answer to "' + word + '"'); };
  const run = mac.start();
  try {
    await waitFor(() => net().length === 1, 30000, 'the first answer');
    await press('', 2);
    await press('go', 3);
    assert.deepEqual(net(), [false, false, true]);
    await waitFor(() => mac.progress().some((l) => l.t === 'choices'), 60000, 'the choices');
    await press('', 4);
    assert.equal(net()[3], true);
    write(path.join(mac.runDir, 'plan.json'), JSON.stringify({ programs: [] }));
    assert.equal(await run.done, 0);
  } finally {
    run.proc.kill();
    mac.cleanup();
  }
});

test('Mac update files: plain ASCII scripts with LF line ends', () => {
  const core = path.join(ROOT, 'apps', 'core', 'collect');
  const files = ['update-mac.sh', 'assess-mac.sh'].concat(fs.readdirSync(path.join(core, 'mac-update')).map((n) => 'mac-update/' + n));
  for (const f of files) {
    const b = fs.readFileSync(path.join(core, f));
    assert.ok(!b.some((x) => x > 126 || (x < 32 && x !== 10)), f + ' is plain ASCII with LF line ends');
  }
});

test('helper choices: the Guard & Guide app itself (also under its earlier name) is never listed (updated by its own installer, never flagged or removed)', () => {
  const mac = makeMac();
  try {
    const scanFile = path.join(mac.data, 'scan.json');
    const saved = JSON.parse(fs.readFileSync(scanFile, 'utf8'));
    saved.software.apps.push({ name: 'Guard & Guide', version: '2.7.0', bundleId: 'com.qac.macupdater', signer: 'unsigned', location: null });
    saved.software.apps.push({ name: 'QAC Mac Guardian', version: '1.0.1', bundleId: 'com.qac.macupdater', signer: 'unsigned', location: null });
    saved.software.apps.push({ name: 'Not QAC', version: '1.0', bundleId: 'com.qac.macupdater', signer: 'unsigned', location: null });
    fs.writeFileSync(scanFile, JSON.stringify(saved));
    for (const n of ['Guard & Guide', 'QAC Mac Guardian', 'Not QAC']) {
      write(path.join(mac.root, 'Applications', n + '.app', 'Contents', 'Info.plist'), '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0"><dict><key>CFBundleShortVersionString</key><string>1.0.1</string></dict></plist>\n');
    }
    const inputs = path.join(mac.dir, 'inputs.json');
    write(inputs, JSON.stringify({ user: 'pat', os: '10.12.6', brew: 'none', mau_state: 'none', index_state: 'offline' }));
    const r = spawnSync(process.execPath, [HELPER, 'choices', mac.root, inputs, scanFile, path.join(ROOT, 'apps', 'core', 'collect', 'rules.json'), '-', '-', '-', '-', '-'], { encoding: 'utf8' });
    assert.equal(r.status, 0, r.stderr);
    const names = JSON.parse(r.stdout).programs.map((p) => p.name);
    assert.ok(!names.includes('Guard & Guide'), 'the app itself is not listed');
    assert.ok(!names.includes('QAC Mac Guardian'), 'nor under its earlier name');
    assert.ok(names.includes('Not QAC'), 'another app using the same id is still listed');
  } finally {
    mac.cleanup();
  }
});

test('helper choices: Update is ticked only for what the report says to update; a retired app (the old Teams, Office 2011) is never offered Update', () => {
  // What the report says of each (app/engine.js appReview), and what Homebrew, Microsoft AutoUpdate
  // and the public index list for them.
  const apps = [
    ['TeamViewer', '15.2', 'com.teamviewer.TeamViewer', 'Developer ID: TeamViewer'],   // remote tool: ask
    ['Pat\'s Tool & Co', '1.0', 'com.example.tool', 'unsigned'],                       // unknown developer: ask
    ['MacKeeper', '5.9.2', 'com.mackeeper.MacKeeper', 'Developer ID: Kromtech'],        // unwanted: remove
    ['7-Zip', '24.00', 'org.7-zip.7zip', 'Developer ID: Example'],                      // old, a free update fixes it
    ['Microsoft Word', '16.80', 'com.microsoft.Word', 'Developer ID: Microsoft Corporation'],
    ['Microsoft Teams classic', '1.6.00.4472', 'com.microsoft.teams', 'Developer ID: Microsoft Corporation'],   // retired
    ['Microsoft Teams', '24295.606.3238.6194', 'com.microsoft.teams2', 'Developer ID: Microsoft Corporation'],
    ['Microsoft Excel', '14.7.7', 'com.microsoft.Excel', 'Developer ID: Microsoft Corporation']                 // Office 2011: retired
  ];
  const mac = makeMac({
    scan: Object.assign(scan(), { software: { apps: apps.map(([name, version, bundleId, signer]) => ({ name, version, bundleId, signer, location: null, icon: null })), launchItems: [], plugins: [] } }),
    setup: ({ root }) => {
      for (const [name, version, bundleId] of apps) {
        write(path.join(root, 'Applications', name + '.app', 'Contents', 'Info.plist'), infoPlist(bundleId, version));
        write(path.join(root, 'Applications', name + '.app', 'Contents', 'MacOS', 'app'), 'bin');
      }
    }
  });
  try {
    const f = (name, text) => { const p = path.join(mac.dir, name); write(p, text); return p; };
    const cask = (token, app, from, to) => ({ c: { token, name: [app], artifacts: [{ app: [app + '.app'] }] }, o: { name: token, installed_versions: [from], current_version: to } });
    const cs = [cask('teamviewer', 'TeamViewer', '15.2', '15.60'), cask('mackeeper', 'MacKeeper', '5.9.2', '6.0'), cask('seven-zip', '7-Zip', '24.00', '25.01'),
      cask('microsoft-teams-classic', 'Microsoft Teams classic', '1.6.00.4472', '1.7.00.1864')];
    const mau = ESC + '[2KUpdates available:\n\tMSWD2019\tMicrosoft Word\t16.90.24120731\n\tTEAMS10\tMicrosoft Teams classic\t1.7.00.1864\n';
    const index = [
      { token: 'pats-tool', version: '2.0', artifacts: [{ app: ['Pat\'s Tool & Co.app'], target: '/Applications/Pat\'s Tool & Co.app' }] },
      { token: 'microsoft-excel', version: '16.90', artifacts: [{ app: ['Microsoft Excel.app'], target: '/Applications/Microsoft Excel.app' }] }
    ];
    const args = [HELPER, 'choices', mac.root, f('in.json', JSON.stringify({ user: 'pat', os: '26.1', dryRun: false, brew: 'ok', mau_state: 'ok', index_state: 'ok' })), path.join(mac.data, 'scan.json'),
      path.join(ROOT, 'apps', 'core', 'collect', 'rules.json'), f('out.json', JSON.stringify({ formulae: [], casks: cs.map((x) => x.o) })), f('casks.json', JSON.stringify({ casks: cs.map((x) => x.c) })),
      f('su.txt', 'No new software available.\n'), f('mau.txt', mau), f('index.json', JSON.stringify(index))];
    const r = spawnSync(process.execPath, args, { encoding: 'utf8' });
    assert.equal(r.status, 0, r.stderr);
    const text = r.stdout;
    const c = JSON.parse(text);
    const by = Object.fromEntries(c.programs.map((p) => [p.name, p]));
    const row = (n) => [by[n].kind, by[n].verdict, by[n].canUpdate, by[n].action];
    // The same verdicts as the report (whose "keep", an old Office that still works, is "remove" here: no update),
    // and the same reasons, as sentences.
    const report = Engine.appReview(Engine.prepare(JSON.parse(fs.readFileSync(path.join(mac.data, 'scan.json'), 'utf8'))));
    const said = (why) => why[0].toUpperCase() + why.slice(1).replace(/\.$/, '') + '.';
    assert.deepEqual(c.programs.filter((p) => p.kind).map((p) => [p.name, p.kind, p.verdict, p.why]).sort(), report.map((x) => [x.name, x.kind, x.verdict === 'keep' ? 'remove' : x.verdict, said(x.why)]).sort());
    // Asked about (a remote tool, an unknown developer): it can be updated, but Keep until the person chooses.
    assert.deepEqual(row('TeamViewer'), ['remote', 'ask', true, 'keep']);
    assert.deepEqual([...row('Pat\'s Tool & Co'), by['Pat\'s Tool & Co'].handover], ['unknown', 'ask', true, 'keep', true]);
    // Unwanted: Keep (nothing is removed unless the person chooses it), and never offered Update:
    // the report says to remove it, so its Homebrew update is not offered (before, Update was a
    // choice here beside the report's "Remove these unwanted apps").
    assert.deepEqual(row('MacKeeper'), ['pup', 'remove', false, 'keep']);
    assert.deepEqual([by.MacKeeper.brewId, by.MacKeeper.newer, by.MacKeeper.available, by.MacKeeper.how], [null, false, '', '']);
    // Old, and a free update fixes it: Update, as the report says.
    assert.deepEqual(row('7-Zip'), ['old', 'update', true, 'update']);
    assert.deepEqual(row('Microsoft Word'), [null, null, true, 'update']);
    // Retired: never offered Update, nor said to update itself, from any of the three.
    for (const n of ['Microsoft Teams classic', 'Microsoft Excel']) {
      const p = by[n];
      assert.deepEqual([p.kind, p.verdict, p.canUpdate, p.action, p.updater, p.mauId, p.brewId, p.newer, p.available, p.how, !!p.handover],
        ['old', 'remove', false, 'keep', null, null, null, false, '', '', false], n);
      assert.match(p.why, /retired|no more security fixes/, n);
    }
    assert.deepEqual([by['Microsoft Teams classic'].caskId, by['Microsoft Teams classic'].canRemove], ['microsoft-teams-classic', true], 'it can still be removed');
    // The old Teams' AutoUpdate id is not given to the new Teams.
    assert.deepEqual([by['Microsoft Teams'].kind, by['Microsoft Teams'].canUpdate, by['Microsoft Teams'].mauId], [null, false, null]);
    // A plan that asks to update a retired app anyway is turned away.
    const r2 = spawnSync(process.execPath, [HELPER, 'tasks', f('choices.json', text), f('plan.json', JSON.stringify({ programs: [
      { name: 'Microsoft Teams classic', id: 'TEAMS10', action: 'update', kind: 'msupdate' },
      { name: 'Microsoft Teams classic', id: 'microsoft-teams-classic', action: 'update', kind: 'cask' }] }))], { encoding: 'utf8' });
    assert.equal(r2.status, 0, r2.stderr);
    // (in the order they would run: Homebrew, then Microsoft AutoUpdate)
    assert.deepEqual(r2.stdout.split('\n').filter(Boolean).map((l) => [l.split(US)[0], l.split(US)[8]]), [
      ['X', 'Not updated: Homebrew does not list an update for it.'],
      ['X', 'Not updated: Microsoft AutoUpdate does not list an update for it.']
    ]);
  } finally {
    mac.cleanup();
  }
});

// The helper's choices for a Mac with these apps ([name, version, bundleId, signer, folder]: the
// folder inside /Applications, or none), and what Homebrew, Microsoft AutoUpdate and the public
// index said; RUNS: earlier update runs (each a list of runs, as in an update.json).
function choicesFor(o) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-choices-'));
  try {
    const root = path.join(dir, 'root');
    const apps = o.apps.map(([name, version, bundleId, signer, folder]) => ({ name, version, bundleId, signer, location: folder || null, icon: null }));
    for (const a of apps) write(path.join(root, (a.location || '/Applications').replace(/^\//, ''), a.name + '.app', 'Contents', 'Info.plist'), infoPlist(a.bundleId, a.version));
    const s = Object.assign(scan(), { os: { name: 'macOS', version: o.os || '26.1' } });
    s.software = Object.assign({ launchItems: [], plugins: [], browsers: [] }, o.software || {}, { apps });
    const f = (n, text) => { const p = path.join(dir, n); write(p, text); return p; };
    const inp = Object.assign({ user: 'pat', os: o.os || '26.1', dryRun: false, brew: o.outdated ? 'ok' : 'none', mau_state: o.mau ? 'ok' : 'none', index_state: o.index ? 'ok' : 'skipped' }, o.inp || {});
    const args = [HELPER, 'choices', root, f('in.json', JSON.stringify(inp)), f('scan.json', JSON.stringify(s)), path.join(ROOT, 'apps', 'core', 'collect', 'rules.json'),
      o.outdated ? f('out.json', JSON.stringify(o.outdated)) : '-', o.casks ? f('casks.json', JSON.stringify(o.casks)) : '-',
      f('su.txt', 'No new software available.\n'), o.mau ? f('mau.txt', o.mau) : '-', o.index ? f('index.json', JSON.stringify(o.index)) : '-'];
    (o.runs || []).forEach((runs, i) => args.push(f('update' + i + '.json', JSON.stringify({ version: 1, runs }))));
    const r = spawnSync(process.execPath, args, { encoding: 'utf8' });
    assert.equal(r.status, 0, r.stderr);
    const c = JSON.parse(r.stdout);
    return { c, scan: s, by: Object.fromEntries(c.programs.map((p) => [p.name + (p.path && /Office 2011/.test(p.path) ? ' (2011)' : ''), p])) };
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
}
const MS = 'Developer ID: Microsoft Corporation';
const cask2 = (token, app, from, to) => ({ c: { token, name: [app], artifacts: [{ app: [app + '.app'] }] }, o: { name: token, installed_versions: [from], current_version: to } });

test('helper choices: Office 2011 beside a current Office is matched by the app found, not by name (each copy its own row)', () => {
  // Office 2011 in its own folder (as Microsoft installs it) and Microsoft 365 in /Applications;
  // the check lists /Applications first.
  const { c, by } = choicesFor({
    apps: [['Microsoft Excel', '16.90', 'com.microsoft.Excel', MS], ['Microsoft Word', '16.90', 'com.microsoft.Word', MS],
      ['Microsoft Excel', '14.7.7', 'com.microsoft.Excel', MS, '/Applications/Microsoft Office 2011'], ['Microsoft Word', '14.7.7', 'com.microsoft.Word', MS, '/Applications/Microsoft Office 2011']],
    mau: ESC + '[2KUpdates available:\n\tMSWD2019\tMicrosoft Word\t16.92.24120731\n\tXCEL2019\tMicrosoft Excel\t16.92.24120731\n',
    index: [{ token: 'microsoft-excel', version: '16.92', artifacts: [{ app: ['Microsoft Excel.app'], target: '/Applications/Microsoft Excel.app' }] }]
  });
  assert.equal(c.programs.length, 4, 'four apps, four rows');
  // The current ones: their own versions and their updates, never "No security fixes" or a retired app's Remove.
  for (const [n, id] of [['Microsoft Excel', 'XCEL2019'], ['Microsoft Word', 'MSWD2019']]) {
    assert.deepEqual([by[n].path, by[n].version, by[n].kind, by[n].verdict, by[n].canUpdate, by[n].mauId, by[n].action], ['/Applications/' + n + '.app', '16.90', null, null, true, id, 'update'], n);
  }
  // The 2011 copies: No security fixes, their own path and version, Keep, never an update.
  for (const n of ['Microsoft Excel (2011)', 'Microsoft Word (2011)']) {
    assert.deepEqual([by[n].version, by[n].kind, by[n].verdict, by[n].canUpdate, by[n].newer, by[n].mauId, by[n].action, by[n].canRemove], ['14.7.7', 'old', 'remove', false, false, null, 'keep', true], n);
    assert.match(by[n].path, /^\/Applications\/Microsoft Office 2011\/Microsoft (Excel|Word)\.app$/);
  }
  // Beside Office 2016 (retired too): each copy its own reason. The last updates AutoUpdate has for Office 2016
  // are there to choose, not ticked; Office 2011 never gets them.
  const pair = [['Microsoft Word', '16.16.10', 'com.microsoft.Word', MS], ['Microsoft Word', '14.7.7', 'com.microsoft.Word', MS, '/Applications/Microsoft Office 2011']];
  for (const apps of [pair, pair.slice().reverse()]) {
    const both = choicesFor({ apps, os: '10.14.6', mau: ESC + '[2KUpdates available:\n\tMSWD15\tMicrosoft Word\t16.16.27.20101200\n' }).by;
    const row = (n) => [both[n].version, both[n].kind, both[n].verdict, both[n].canUpdate, both[n].mauId, both[n].available, both[n].action];
    assert.deepEqual(row('Microsoft Word'), ['16.16.10', 'old', 'remove', true, 'MSWD15', '16.16.27.20101200', 'keep']);
    assert.match(both['Microsoft Word'].why, /^Support ended in October 2020, /);
    assert.deepEqual(row('Microsoft Word (2011)'), ['14.7.7', 'old', 'remove', false, null, '', 'keep']);
    assert.match(both['Microsoft Word (2011)'].why, /^Support ended in 2017, /);
  }
  // Beside a current Office, whichever is listed first: each id goes to its own copy, and never an older version to a newer one.
  const last = ['16.16.10', 'MSWD15', '16.16.27.20101200', 'keep'], cur = ['16.90', 'MSWD2019', '16.92.24120731', 'update'];
  const rowsOf = (versions, listed) => choicesFor({ os: '10.14.6', apps: versions.map((v, i) => ['Microsoft Word', v, 'com.microsoft.Word', MS, i ? '/Applications/Microsoft Office' : null]),
    mau: ESC + '[2KUpdates available:\n' + listed.map((x) => '\t' + x[1] + '\tMicrosoft Word\t' + x[2] + '\n').join('') }).c.programs.map((p) => [p.version, p.mauId, p.available, p.canUpdate && p.action]).sort();
  for (const versions of [['16.16.10', '16.90'], ['16.90', '16.16.10']]) {
    for (const listed of [[cur], [last], [cur, last]]) assert.deepEqual(rowsOf(versions, listed), [last, cur].map((x) => (listed.includes(x) ? x : [x[0], null, '', false])), versions + ': ' + listed.map((x) => x[1]));
  }
  // (a Microsoft 365 left at such a version, the only copy: the current one can be chosen)
  assert.deepEqual(rowsOf(['16.16.10'], [cur]), [['16.16.10', 'MSWD2019', '16.92.24120731', 'keep']]);
});

test('helper choices: an app the report says to remove (unwanted, not needed) is never offered Update nor said to update itself', () => {
  const cs = [cask2('mackeeper', 'MacKeeper', '5.9.2', '6.0'), cask2('ccleaner', 'CCleaner', '2.0', '2.9')];
  const { by } = choicesFor({
    apps: [['MacKeeper', '5.9.2', 'com.mackeeper.MacKeeper', 'Developer ID: Kromtech'], ['CCleaner', '2.0', 'com.piriform.ccleaner', 'Developer ID: Piriform'],
      ['MacBooster 8', '8.0', 'com.iobit.MacBooster', 'Developer ID: IObit'], ['Disk Cleaner Pro', '3.1', 'com.example.diskcleaner', 'App Store'],
      ['uTorrent', '1.8.7', 'com.bittorrent.uTorrent', 'Developer ID: BitTorrent'], ['AppCleaner', '3.6', 'net.freemacsoft.AppCleaner', 'Developer ID: FreeMacSoft']],
    outdated: { formulae: [], casks: cs.map((x) => x.o) }, casks: { casks: cs.map((x) => x.c) },
    index: [{ token: 'macbooster', version: '8.2.0', artifacts: [{ app: ['MacBooster 8.app'], target: '/Applications/MacBooster 8.app' }] },
      { token: 'utorrent', version: '1.9.0', artifacts: [{ app: ['uTorrent.app'], target: '/Applications/uTorrent.app' }] },
      { token: 'appcleaner', version: '3.7', artifacts: [{ app: ['AppCleaner.app'], target: '/Applications/AppCleaner.app' }] }]
  });
  for (const n of ['MacKeeper', 'CCleaner', 'MacBooster 8', 'Disk Cleaner Pro']) {
    const p = by[n];
    assert.equal(p.verdict, 'remove', n);
    assert.deepEqual([p.canUpdate, p.newer, p.available, p.updater, p.brewId, p.how, p.action, p.canRemove, p.suggested], [false, false, '', null, null, '', 'keep', true, true], n);
  }
  // Asked about (uTorrent): its update can still be chosen, as Keep; an ordinary app: Update.
  assert.deepEqual([by.uTorrent.verdict, by.uTorrent.canUpdate, by.uTorrent.action], ['ask', true, 'keep']);
  assert.deepEqual([by.AppCleaner.verdict, by.AppCleaner.canUpdate, by.AppCleaner.action], [null, true, 'update']);
});

test('helper choices: a new main version that may have to be bought is not ticked, and says so', () => {
  const ccc = (version) => ({ apps: [['Carbon Copy Cloner', version, 'com.bombich.ccc', 'Developer ID: Bombich Software, Inc.']] });
  const list = [{ token: 'carbon-copy-cloner', version: '7.2.3,8321', artifacts: [{ app: ['Carbon Copy Cloner.app'], target: '/Applications/Carbon Copy Cloner.app' }] }];
  const brew = cask2('carbon-copy-cloner', 'Carbon Copy Cloner', '6.1.11', '7.2.3');
  const row = (o) => { const p = choicesFor(o).by['Carbon Copy Cloner']; return [p.canUpdate, p.available, p.action, p.why]; };
  const WHY = 'Version 7 is a new main version and may need a new licence. Check with its maker first.';
  // Taken over by Homebrew, or its own already.
  assert.deepEqual(row(Object.assign(ccc('6.1.11'), { index: list, inp: { brew_can: true } })), [true, '7.2.3', 'keep', WHY]);
  assert.deepEqual(row(Object.assign(ccc('6.1.11'), { outdated: { formulae: [], casks: [brew.o] }, casks: { casks: [brew.c] } })), [true, '7.2.3', 'keep', WHY]);
  assert.deepEqual(row(Object.assign(ccc('7.1.0'), { index: list, inp: { brew_can: true } })), [true, '7.2.3', 'update', '']);
  const dash = choicesFor({ apps: [['Dash', '7.3.5', 'com.kapeli.dashdoc', 'Developer ID: Kapeli']], index: [{ token: 'dash', version: '8.2.0', artifacts: [{ app: ['Dash.app'], target: '/Applications/Dash.app' }] }], inp: { brew_can: true } }).by.Dash;
  assert.deepEqual([dash.canUpdate, dash.action, dash.why], [true, 'keep', WHY.replace('7', '8')]);
});

test('helper: Homebrew removes all the apps of a cask together, so each of them says which go with it, and one task removes them', () => {
  const { c, by } = choicesFor({
    apps: [['Airfoil', '5.12.6', 'com.rogueamoeba.Airfoil', 'Developer ID: Rogue Amoeba'], ['Airfoil Satellite', '5.12.6', 'com.rogueamoeba.AirfoilSatellite', 'Developer ID: Rogue Amoeba'], ['VLC', '3.0.21', 'org.videolan.vlc', 'Developer ID: VideoLAN']],
    outdated: { formulae: [], casks: [{ name: 'airfoil', installed_versions: ['5.12.6'], current_version: '5.13.0' }] },
    casks: { casks: [{ token: 'airfoil', name: ['Airfoil'], artifacts: [{ app: ['Airfoil.app'] }, { app: ['Airfoil Satellite.app'] }] }, cask2('vlc', 'VLC').c] }
  });
  assert.deepEqual(['Airfoil', 'Airfoil Satellite', 'VLC'].map((n) => [by[n].caskId, by[n].also, by[n].why, by[n].canUpdate]), [
    ['airfoil', ['Airfoil Satellite'], 'Removing it also removes Airfoil Satellite, which came with it.', true],
    ['airfoil', ['Airfoil'], 'Removing it also removes Airfoil, which came with it.', false],
    ['vlc', [], '', false]]);
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-tasks-'));
  try {
    const f = (n, v) => { const p = path.join(dir, n); write(p, JSON.stringify(v)); return p; };
    const p = (name, action) => ({ name, id: 'airfoil', action, kind: 'cask', path: '/Applications/' + name + '.app' });
    const r = spawnSync(process.execPath, [HELPER, 'tasks', f('c.json', c), f('p.json', { programs: [p('Airfoil Satellite', 'remove'), p('Airfoil', 'remove'), p('Airfoil', 'update')] })], { encoding: 'utf8' });
    assert.equal(r.status, 0, r.stderr);
    assert.deepEqual(r.stdout.split('\n').filter(Boolean).map((l) => l.split(US)), [['P', 'remove', 'cask', 'Airfoil Satellite', 'airfoil', '/Applications/Airfoil Satellite.app', '5.12.6', '',
      'Remove Airfoil Satellite and Airfoil', '', '/Applications/Airfoil Satellite.app\x1e/Applications/Airfoil.app']]);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('helper choices: the apps in a folder that Homebrew installs go together, like the apps of a cask; those of an installer package are apps of their own', () => {
  // SketchUp, as `brew info` names it: its newest folder. Homebrew replaces and deletes the whole folder.
  const APPS3 = ['LayOut', 'SketchUp', 'Style Builder'], T = 'Developer ID: Trimble Inc.';
  const rowsFor = (folder) => choicesFor({
    apps: APPS3.map((n) => [n, '27.0.300', 'com.sketchup.' + n.replace(' ', ''), T, folder]).concat([['LayOut', '24.0.500', 'com.sketchup.LayOut', T]]),
    outdated: { formulae: [], casks: [{ name: 'sketchup', installed_versions: ['2027.0.300.211'], current_version: '2027.1.100.90' }] },
    casks: { casks: [{ token: 'sketchup', name: ['SketchUp'], artifacts: [{ suite: ['SketchUp 2027'], target: '/Applications/SketchUp 2027' }] }] }
  }).c.programs;
  const inside = '/Applications/SketchUp 2027/', at = (rows, p) => rows.find((r) => r.path === p);
  let rows = rowsFor('/Applications/SketchUp 2027');
  for (const n of APPS3) {
    const r = at(rows, inside + n + '.app'), others = APPS3.filter((x) => x !== n);
    assert.deepEqual([r.caskId, r.also.slice().sort(), r.why], ['sketchup', others, 'Removing it also removes ' + r.also.join(' and ') + ', which came with it.'], n);
    assert.deepEqual(r.waits.slice().sort(), APPS3.map((x) => inside + x + '.app'), n + ': waits until all of them are closed');
    assert.equal(r.canUpdate, n === 'SketchUp', n);
  }
  assert.deepEqual([at(rows, '/Applications/LayOut.app').caskId, at(rows, '/Applications/LayOut.app').also], [null, []], 'one of the same name elsewhere is not a part of it');
  // The folder of an older version: Homebrew would delete that one, and nothing says which apps are in it.
  rows = rowsFor('/Applications/SketchUp 2026');
  assert.deepEqual(rows.filter((r) => r.path).map((r) => [r.caskId, r.also, r.canRemove, r.canUpdate]), [0, 1, 2, 3].map(() => [null, [], true, false]));
  assert.deepEqual(rows.filter((r) => !r.path).map((r) => [r.name, r.canRemove, r.canUpdate]), [['SketchUp', false, false]]);
  // Office: Homebrew needs the Mac's password for it, which is never typed here. Each app goes to the Trash on its own.
  const OFFICE = ['Microsoft Excel', 'Microsoft PowerPoint'];
  const { by } = choicesFor({ apps: OFFICE.map((n) => [n, '16.100.1', 'com.microsoft.' + n.slice(10), MS]),
    outdated: { formulae: [], casks: [{ name: 'microsoft-office', installed_versions: ['16.100.25081015'], current_version: '16.118.26121439' }] },
    casks: { casks: [Object.assign({ name: ['Microsoft Office'] }, pkgEntry('microsoft-office', '16.118.26121439', OFFICE, 'com.microsoft.autoupdate2'))] } });
  assert.deepEqual(OFFICE.map((n) => [by[n].caskId, by[n].also, by[n].why, by[n].canRemove, by[n].canUpdate, by[n].waits.length]), OFFICE.map(() => [null, [], '', true, false, 1]));
  assert.deepEqual([by['Microsoft Excel'].available, by['Microsoft Excel'].how], ['16.118.26121439', 'Microsoft AutoUpdate keeps it current: open it and choose Help > Check for Updates.']);
});

test('helper choices: Microsoft AutoUpdate\'s old Teams id is never given to the new Teams, and the new Teams id passes over an old Teams', () => {
  // Only the new Teams is here, and AutoUpdate still lists the old Teams' id (TEAMS10).
  let { by } = choicesFor({ apps: [['Microsoft Teams', '24295.606.3238.6194', 'com.microsoft.teams2', MS]], mau: ESC + '[2KUpdates available:\n\tTEAMS10\tMicrosoft Teams classic\t1.7.00.1864\n' });
  assert.deepEqual([by['Microsoft Teams'].canUpdate, by['Microsoft Teams'].mauId, by['Microsoft Teams'].available], [false, null, '']);
  // The old Teams is named "Microsoft Teams" (1.6) and the new one "Microsoft Teams (work or school)":
  // the new Teams' id (TEAMS21) goes to the new one, never to the retired one.
  ({ by } = choicesFor({ apps: [['Microsoft Teams', '1.6.00.4472', 'com.microsoft.teams', MS], ['Microsoft Teams (work or school)', '23285.3604.2469.4152', 'com.microsoft.teams2', MS]],
    mau: ESC + '[2KUpdates available:\n\tTEAMS21\tMicrosoft Teams (work or school)\t24295.606.3238.6194\n' }));
  assert.deepEqual([by['Microsoft Teams'].kind, by['Microsoft Teams'].verdict, by['Microsoft Teams'].canUpdate, by['Microsoft Teams'].mauId], ['old', 'remove', false, null]);
  assert.deepEqual([by['Microsoft Teams (work or school)'].canUpdate, by['Microsoft Teams (work or school)'].mauId, by['Microsoft Teams (work or school)'].action], [true, 'TEAMS21', 'update']);
});

test('helper choices: a browser that gets no more updates on this macOS (the report: no longer updated) is offered no newer version', () => {
  const G = 'Developer ID: Google LLC';
  const older = { scan: null, os: '10.14.6' };
  const cs = [cask2('google-chrome', 'Google Chrome', '116.0.5845.187', '159.0.7000.10')];
  // Chrome 116 on macOS 10.14 (its last version there), Homebrew still lists the newest.
  let r = choicesFor(Object.assign({}, older, { apps: [['Google Chrome', '116.0.5845.187', 'com.google.Chrome', G]], software: { browsers: [{ name: 'Google Chrome', version: '116.0.5845.187' }] },
    outdated: { formulae: [], casks: cs.map((x) => x.o) }, casks: { casks: cs.map((x) => x.c) } }));
  const engine = Engine.reportModel([{ at: r.scan.collectedAt, scan: r.scan }], []);
  const bi = engine.sections.reduce((a, s) => a.concat(s.items), []).find((x) => x.id === 'browsers');
  assert.equal(bi.variant, 'frozen', 'the report calls it no longer updated');
  const ch = r.by['Google Chrome'];
  assert.deepEqual([ch.canUpdate, ch.newer, ch.available, ch.brewId, ch.action, ch.how], [false, false, '', null, 'keep', 'No newer version of it runs on this version of macOS.']);
  // Brave follows Chrome's limits; its cask names no macOS floor.
  const BRAVE = 'Developer ID: Brave Software', brave = [{ token: 'brave-browser', version: '1.101.68.0,201.68', artifacts: [{ app: ['Brave Browser.app'], target: '/Applications/Brave Browser.app' }] }];
  r = choicesFor(Object.assign({}, older, { apps: [['Brave Browser', '116.1.57.64', 'com.brave.Browser', BRAVE]], software: { browsers: [{ name: 'Brave', version: '116.1.57.64' }] }, index: brave }));
  assert.deepEqual([r.by['Brave Browser'].version, r.by['Brave Browser'].newer, r.by['Brave Browser'].canUpdate, r.by['Brave Browser'].how], ['1.57.64', false, false, 'No newer version of it runs on this version of macOS.']);
  // One that is behind its last version for this macOS can still get that one; Opera's own numbers say nothing about it.
  r = choicesFor(Object.assign({}, older, { apps: [['Google Chrome', '110.0.5481.177', 'com.google.Chrome', G], ['Brave Browser', '110.1.48.171', 'com.brave.Browser', BRAVE], ['Opera', '96.0.4693.31', 'com.operasoftware.Opera', 'Developer ID: Opera Software AS']] }));
  const STILL = 'A newer version still runs on this version of macOS: open it and choose Check for Updates.';
  assert.deepEqual(['Google Chrome', 'Brave Browser', 'Opera'].map((n) => [r.by[n].how, r.by[n].newer, r.by[n].suggested, r.by[n].canUpdate, !!r.by[n].unsure]),
    [[STILL, true, true, false, false], [STILL, true, true, false, false], ['Its newest versions do not run on this version of macOS.', false, false, false, true]]);
  // On a current macOS Brave is updated: its own version against the one that Homebrew lists.
  for (const [how, o] of [['the public list', { index: brave, inp: { brew_can: true } }],
    ['Homebrew', { outdated: { formulae: [], casks: [{ name: 'brave-browser', installed_versions: ['1.92.141.0'], current_version: '1.101.68.0,201.68' }] }, casks: { casks: [Object.assign({ name: ['Brave'] }, brave[0])] } }]]) {
    const b = choicesFor(Object.assign({ apps: [['Brave Browser', '150.1.92.141', 'com.brave.Browser', BRAVE]] }, o)).by['Brave Browser'];
    assert.deepEqual([b.version, b.available, b.canUpdate, b.action], ['1.92.141', '1.101.68.0', true, 'update'], how);
  }
  // Firefox on 10.14 still gets its ESR line (until the date the knowledge base gives): not frozen, and updated
  // by itself; the newest one in the list is not for this macOS.
  r = choicesFor(Object.assign({}, older, { apps: [['Firefox', '102.0', 'org.mozilla.firefox', 'Developer ID: Mozilla Corporation']], software: { browsers: [{ name: 'Mozilla Firefox', version: '102.0' }] },
    index: [entry('firefox', '162.0.1', 'Firefox', { depends_on: { macos: { '>=': ['10.15'] } } })] }));
  assert.deepEqual([r.by.Firefox.newer, r.by.Firefox.available, r.by.Firefox.canUpdate, r.by.Firefox.how], [false, '', false, 'It updates itself: open it and choose Check for Updates.']);
  // Where the list does not say whether the newest version runs on this macOS, or which of its entries the app
  // is, the page says how to find out, and offers nothing.
  r = choicesFor(Object.assign({}, older, { apps: [['VLC', '3.0.1', 'org.videolan.vlc', 'Developer ID: VideoLAN']], index: [entry('vlc', '3.0.21', 'VLC')] }));
  assert.deepEqual([r.by.VLC.newer, r.by.VLC.canUpdate, r.by.VLC.unsure, r.by.VLC.how], [false, false, true, 'There may be a newer version. It updates itself: open it and choose Check for Updates.']);
  // Another app with the word in its name is not the browser; and on a current macOS Chrome is updated.
  r = choicesFor({ apps: [['Google Chrome', '120.0', 'com.google.Chrome', G], ['Chrome Remote Desktop Host', '1.0', 'com.google.chromeremotedesktop', G]], software: { browsers: [{ name: 'Google Chrome', version: '120.0' }] },
    outdated: { formulae: [], casks: [cask2('google-chrome', 'Google Chrome', '120.0', '131.0').o] }, casks: { casks: [cask2('google-chrome', 'Google Chrome', '120.0', '131.0').c] } });
  assert.deepEqual([r.by['Google Chrome'].canUpdate, r.by['Google Chrome'].action, !!r.by['Google Chrome'].frozen, !!r.by['Chrome Remote Desktop Host'].frozen], [true, 'update', false, false]);
});

test('helper choices: "Ignore" follows the report\'s rule: a later update or removal (done or failed) ends it, a skipped one does not, a dry run counts for nothing', () => {
  const cs = [cask2('teamviewer', 'TeamViewer', '15.2', '15.60')];
  const base = { apps: [['TeamViewer', '15.2', 'com.teamviewer.TeamViewer', 'Developer ID: TeamViewer']], outdated: { formulae: [], casks: cs.map((x) => x.o) }, casks: { casks: cs.map((x) => x.c) } };
  const ign = { startedAt: '2026-11-01T10:00:00Z', finishedAt: '2026-11-01T10:01:00Z', steps: [], programs: [{ name: 'TeamViewer', id: 'com.teamviewer.TeamViewer', action: 'ignore', result: 'done', message: 'Ignored: not suggested again' }] };
  const then = (action, result, extra) => Object.assign({ startedAt: '2026-11-20T10:00:00Z', finishedAt: '2026-11-20T10:05:00Z', steps: [], programs: [{ name: 'TeamViewer', id: 'teamviewer', action, result, message: 'x' }] }, extra || {});
  const state = (runs) => { const p = choicesFor(Object.assign({}, base, { runs: [runs] })).by.TeamViewer; return [!!p.ignored, p.action, p.suggested]; };
  // The report (app/engine.js) says the same for each.
  const reportIgnores = (runs) => Engine.reportModel([{ at: '2026-12-01T10:00:00Z', scan: Object.assign(scan(), { software: { apps: [{ name: 'TeamViewer', version: '15.2', bundleId: 'com.teamviewer.TeamViewer', signer: 'Developer ID: TeamViewer', location: null }], launchItems: [], plugins: [] } }) }], runs).programs.leftAlone.includes('TeamViewer');
  for (const [runs, ignored] of [[[ign], true], [[ign, then('update', 'failed')], false], [[ign, then('update', 'done')], false], [[ign, then('remove', 'failed')], false],
    [[ign, then('update', 'skipped')], true], [[ign, then('update', 'failed', { dryRun: true })], true], [[Object.assign({}, ign, { programs: [Object.assign({}, ign.programs[0], { result: 'failed' })] })], false]]) {
    assert.deepEqual(state(runs), ignored ? [true, 'ignore', false] : [false, 'keep', true], JSON.stringify(runs.map((r) => r.programs[0].action + '/' + r.programs[0].result + (r.dryRun ? '/dry' : ''))));
    assert.equal(reportIgnores(runs), ignored, 'the report agrees');
  }
});

test('helper choices: an app with a newer version that cannot be updated here is still suggested (the report lists it), as Keep with how it updates', () => {
  // An Intel Mac (or one older than macOS 15) without Homebrew: newer versions from the public list.
  const idx = [{ token: 'vlc', version: '3.0.21', artifacts: [{ app: ['VLC.app'], target: '/Applications/VLC.app' }] },
    { token: 'spotify', version: '1.2.50.335', artifacts: [{ app: ['Spotify.app'], target: '/Applications/Spotify.app' }] }];
  const { c, by } = choicesFor({ os: '14.7', apps: [['VLC', '3.0.18', 'org.videolan.vlc', 'Developer ID: VideoLAN'], ['Spotify', '1.2.10.100', 'com.spotify.client', 'Developer ID: Spotify']],
    index: idx, inp: { brew: 'none', brew_can: false } });
  for (const n of ['VLC', 'Spotify']) {
    assert.deepEqual([by[n].newer, by[n].canUpdate, by[n].suggested, by[n].action, by[n].how], [true, false, true, 'keep', 'It updates itself: open it and choose Check for Updates.'], n);
  }
  assert.equal(c.programs.filter((p) => p.suggested).length, 2, 'the Suggested tab is not empty beside "Updates 2"');
  // Homebrew installed it, but did not answer in time: compared with the public list, as any other app.
  const vlc = choicesFor({ apps: [['VLC', '3.0.18', 'org.videolan.vlc', 'Developer ID: VideoLAN']], casks: { casks: [cask2('vlc', 'VLC').c] }, index: idx, inp: { brew: 'timeout' } }).by.VLC;
  assert.deepEqual([vlc.caskId, vlc.newer, vlc.available, vlc.canUpdate], ['vlc', true, '3.0.21', false]);
});

test('helper choices: a flagged program found only as a part that starts with the Mac says what can be done', () => {
  const { by } = choicesFor({ apps: [], software: { launchItems: [{ name: 'com.teamviewer.teamviewer_service' }, { name: 'com.mackeeper.MacKeeper.Helper' }] } });
  for (const n of ['TeamViewer', 'MacKeeper']) {
    assert.equal(by[n].source, 'none', n);
    assert.match(by[n].why, /Only a part of it that starts with the Mac was found, not the app itself, so it cannot be removed here\. Ask someone who knows Macs to remove it\.$/, n);
    assert.doesNotMatch(by[n].why, /uninstall it/, n);
    assert.deepEqual([by[n].canUpdate, by[n].canRemove], [false, false], n);
  }
});

// ------------------------------------------------------------------ installing Homebrew

// What pkgutil --check-signature and spctl -a -vv -t install say about Homebrew's own package
// (the signer's name here is made up; the team is Homebrew's).
const PKG_SIG = 'Package "Homebrew.pkg":\n   Status: signed by a developer certificate issued by Apple for distribution\n' +
  '   Notarization: trusted by the Apple notary service\n   Signed with a trusted timestamp on: 2026-12-11 12:54:40 +0000\n   Certificate Chain:\n' +
  '    1. Developer ID Installer: Homebrew Maintainer (927JGANW46)\n       Expires: 2029-07-02 15:50:33 +0000\n' +
  '    2. Developer ID Certification Authority\n       Expires: 2031-09-17 00:00:00 +0000\n    3. Apple Root CA\n       Expires: 2035-02-09 21:40:36 +0000\n';
const SPCTL_OK = 'Homebrew.pkg: accepted\nsource=Notarized Developer ID\norigin=Developer ID Installer: Homebrew Maintainer (927JGANW46)\n';
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
async function waitFor(fn, ms, what) {
  const end = Date.now() + (ms || 30000);
  for (;;) {
    const v = fn();
    if (v) return v;
    if (Date.now() > end) throw new Error('timed out waiting for ' + what);
    await sleep(100);
  }
}
// The index with more kinds of casks: one with an installer package, one with its own install
// steps, one that needs another cask; MacKeeper (which the report says to remove) has one too.
const INDEX_MORE = INDEX.concat([
  { token: 'teamviewer', version: '99.0', artifacts: [{ pkg: ['Install TeamViewer.pkg'] }, { uninstall: [{ delete: ['/Applications/TeamViewer.app'] }] }] },
  { token: 'pats-tool', version: '2.0', artifacts: [{ app: ['Pat\'s Tool & Co.app'] }, { postflight: null }] },
  { token: 'mackeeper', version: '6.0', artifacts: [{ app: ['MacKeeper.app'] }] },
  { token: 'zoom', version: '7.0', artifacts: [{ app: ['zoom.us.app'] }], depends_on: { cask: ['zoom-helper'] } }
]);

test('helper: Homebrew can be installed on Apple silicon with macOS 15 or later, and then takes over only apps it can simply put in place', { skip: false }, () => {
  const mac = makeMac();
  try {
    const f = (name, text) => { const p = path.join(mac.dir, name); write(p, text); return p; };
    const idx = f('index-more.json', JSON.stringify(INDEX_MORE));
    const rules = path.join(ROOT, 'apps', 'core', 'collect', 'rules.json');
    const choicesFor = (inp) => {
      const r = spawnSync(process.execPath, [HELPER, 'choices', mac.root, f('in.json', JSON.stringify(inp)), path.join(mac.data, 'scan.json'), rules, '-', '-', '-', '-', idx], { encoding: 'utf8' });
      assert.equal(r.status, 0, r.stderr);
      return r.stdout;
    };
    const base = { user: 'pat', os: '26.1', dryRun: false, brew: 'none', mau_state: 'none', index_state: 'ok' };
    const text = choicesFor(Object.assign({ brew_can: true }, base));
    const c = JSON.parse(text);
    const by = Object.fromEntries(c.programs.map((p) => [p.name, p]));
    assert.deepEqual(c.brew, { found: false, checked: false, why: null, canInstall: true });
    // Firefox and Chrome: casks that only put the app in /Applications. Chosen, once Homebrew is in.
    for (const [n, token] of [['Firefox', 'firefox'], ['Google Chrome', 'google-chrome']]) {
      assert.deepEqual([by[n].canUpdate, by[n].handover, by[n].needsBrew, by[n].updater, by[n].brewId, by[n].brewKind, by[n].action, by[n].suggested],
        [true, true, true, 'brew', token, 'cask', 'update', true], n);
      assert.equal(by[n].how, 'It updates itself: open it and choose Check for Updates.', n + ': how it updates itself, for when Homebrew is not installed');
    }
    assert.deepEqual(by.Firefox.waits, ['/Applications/Firefox.app']);
    // Newer, but not handed over: an installer package, its own install steps, another cask
    // needed, an app in a folder or in the user's own Applications.
    for (const n of ['TeamViewer', 'Pat\'s Tool & Co', 'zoom.us', 'Adobe Acrobat']) {
      assert.deepEqual([by[n].newer, by[n].canUpdate, !!by[n].handover], [true, false, false], n);
    }
    // One the report says to remove (MacKeeper, unwanted) is offered no newer version at all, nor
    // said to update itself: the report says to remove it.
    assert.deepEqual([by.MacKeeper.newer, by.MacKeeper.canUpdate, !!by.MacKeeper.handover, by.MacKeeper.how], [false, false, false, '']);
    assert.equal(by.MacKeeper.action, 'keep', 'suggested for removal, but Remove is never set for the person');
    assert.equal(by.Spotify.canUpdate, false);

    // An Intel Mac, or one older than macOS 15: nothing to install, and nothing handed over.
    const c2 = JSON.parse(choicesFor(Object.assign({ brew_can: false }, base)));
    assert.equal(c2.brew.canInstall, false);
    assert.ok(c2.programs.every((p) => !p.canUpdate && !p.handover));
    // Homebrew answering is not "can be installed", whatever brew_can says.
    assert.equal(JSON.parse(choicesFor(Object.assign({}, base, { brew: 'ok', brew_can: true }))).brew.canInstall, false);

    // The plan: Homebrew is installed first, and the app handed over is its own kind of task.
    const cf = f('choices.json', text);
    const tasks = (plan, choicesFile) => {
      const r = spawnSync(process.execPath, [HELPER, 'tasks', choicesFile || cf, f('plan.json', JSON.stringify(plan))], { encoding: 'utf8' });
      assert.equal(r.status, 0, r.stderr);
      return r.stdout.split('\n').filter(Boolean).map((l) => l.split(US));
    };
    const FF = { name: 'Firefox', id: 'firefox', action: 'update', kind: 'cask', path: '/Applications/Firefox.app' };
    assert.deepEqual(tasks({ installHomebrew: true, programs: [FF] }), [
      ['S', 'homebrew'],
      ['P', 'update', 'handover', 'Firefox', 'firefox', '/Applications/Firefox.app', '120.0', '133.0', 'Update Firefox', '', '/Applications/Firefox.app']
    ]);
    // Without installing Homebrew it is refused; so is a plan that names the kind itself.
    const t2 = tasks({ programs: [FF] });
    assert.deepEqual([t2.length, t2[0][0], t2[0][8]], [1, 'X', 'Not updated: Homebrew is not on this Mac, and installing it was not chosen.']);
    assert.deepEqual(tasks({ installHomebrew: true, programs: [Object.assign({}, FF, { kind: 'handover' })] }).map((l) => [l[0], l[1]]), [['S', 'homebrew'], ['X', 'update']]);
    // Where Homebrew cannot be installed, asking for it adds nothing.
    const cf2 = f('choices2.json', JSON.stringify(c2));
    assert.deepEqual(tasks({ installHomebrew: true, programs: [FF] }, cf2).map((l) => [l[0], l[8]]), [['X', 'Not updated: Homebrew does not list an update for it.']]);

    // Handed over only when Homebrew puts the new version exactly where the old one is (TeamViewer in /Applications).
    const TV = { app: ['TeamViewer.app'], target: '/Applications/TeamViewer.app' };
    for (const [why, artifacts, handover, more] of [
      ['renamed into place', [{ app: ['TV.app', { target: 'TeamViewer.app' }], target: '/Applications/TeamViewer.app' }], true],
      ['the cask quits this app', [TV, { uninstall: [{ quit: 'com.teamviewer.TeamViewer' }] }], true],
      ['the cask quits another app (a different app of the same name)', [TV, { uninstall: [{ quit: 'com.example.other' }] }], false],
      ['another source\'s cask (owner/repo/name)', [TV], false, { token: 'someone/tap/teamviewer' }],
      ['a name in capitals', [TV], false, { token: 'TeamViewer' }],
      ['the index does not say where the app goes', [{ app: ['TeamViewer.app'] }], false],
      ['other parts on another macOS', [TV], false, { variations: { sonoma: { artifacts: [{ pkg: ['TeamViewer.pkg'] }] } } }],
      ['the same parts on another macOS', [TV], true, { variations: { sonoma: { version: '98.0' }, x86_64_linux: { artifacts: [] } } }],
      ['put in the user\'s own Applications', [{ app: ['TeamViewer.app'], target: '/Users/pat/Applications/TeamViewer.app' }], false],
      ['put in a folder', [{ app: ['TeamViewer.app'], target: '/Applications/TeamViewer/TeamViewer.app' }], false],
      ['two apps', [{ app: ['TeamViewer.app'] }, { app: ['TeamViewer Host.app'] }], false],
      ['a command link outside Homebrew\'s folder', [{ app: ['TeamViewer.app'] }, { binary: ['tv'], target: '/usr/local/bin/tv' }], false],
      ['a command link that climbs out of it', [{ app: ['TeamViewer.app'] }, { command_wrapper: ['tv'], target: '$HOMEBREW_PREFIX/../../etc/tv' }], false],
      ['run when installed', [{ app: ['TeamViewer.app'] }, { generate_completions_from_executable: ['tv'] }], false],
      ['another part with the app', [{ app: ['TeamViewer.app'], pkg: ['x.pkg'] }], false]
    ]) {
      const idx2 = f('index-tv.json', JSON.stringify(INDEX.concat([Object.assign({ token: 'teamviewer', version: '99.0', artifacts }, more || {})])));
      const r = spawnSync(process.execPath, [HELPER, 'choices', mac.root, f('in.json', JSON.stringify(Object.assign({ brew_can: true }, base))), path.join(mac.data, 'scan.json'), rules, '-', '-', '-', '-', idx2], { encoding: 'utf8' });
      assert.equal(r.status, 0, r.stderr);
      const tv = JSON.parse(r.stdout).programs.find((p) => p.name === 'TeamViewer');
      assert.deepEqual([tv.newer, !!tv.handover, tv.canUpdate], [true, handover, handover], why);
    }
  } finally {
    mac.cleanup();
  }
});

test('update-mac.sh: only Homebrew\'s own package is installed (signed by Homebrew\'s team, notarized and accepted by Apple)', { skip }, () => {
  const text = fs.readFileSync(path.join(ROOT, 'apps', 'core', 'collect', 'update-mac.sh'), 'utf8').replace(/\r\n/g, '\n');
  const m = /\nIFS= read -r -d '' BREW_ROOT_SCRIPT <<'QACROOT' \|\| true\n([\s\S]*?)\nQACROOT\n/.exec(text);
  assert.ok(m, 'the script installing the package is a fixed text');
  const script = m[1];
  // Fixed commands as root, the team pinned, checked again on a copy only root can change.
  assert.match(script, /^set -u\nif \[ "\$\{2:-\}" = install \]; then PATH=\/usr\/bin:\/bin:\/usr\/sbin:\/sbin; export PATH; fi\nteam=927JGANW46\n/);
  assert.match(script, /w=\$\(mktemp -d \/private\/var\/tmp\/qac-homebrew\.XXXXXX\)[^\n]*\ntrap 'rm -rf "\$w"' EXIT\ncp "\$src" "\$w\/Homebrew\.pkg"[^\n]*\nverify "\$w\/Homebrew\.pkg"[^\n]*\ninstaller -pkg "\$w\/Homebrew\.pkg" -target \/ 1>&2$/);
  assert.ok(!/curl|osascript|sudo|eval/.test(script), 'nothing but checking and installing');

  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-brewsig-'));
  try {
    const bin = path.join(dir, 'bin');
    write(path.join(bin, 'pkgutil'), '#!/bin/bash\ncat "$CK_STUB/pkgsig.txt"\n', 0o755);
    write(path.join(bin, 'spctl'), '#!/bin/bash\ncat "$CK_STUB/spctl.txt" >&2\nexit "$(cat "$CK_STUB/spctl.rc" 2>/dev/null || echo 0)"\n', 0o755);
    write(path.join(dir, 'Homebrew.pkg'), 'pkg');
    const check = (sig, gk, rc) => {
      write(path.join(dir, 'pkgsig.txt'), sig);
      write(path.join(dir, 'spctl.txt'), gk);
      write(path.join(dir, 'spctl.rc'), String(rc || 0));
      const r = spawnSync(bashPath, ['-c', 'export PATH="$CK_BIN:$PATH"; sh -c "$S" qac "$1" check', 'bash', posix(path.join(dir, 'Homebrew.pkg'))],
        { env: Object.assign({}, process.env, { CK_BIN: posix(bin), CK_STUB: posix(dir), S: script }), encoding: 'utf8' });
      return [r.status, r.stderr.trim()];
    };
    assert.deepEqual(check(PKG_SIG, SPCTL_OK), [0, '']);
    const refused = [
      ['another team', PKG_SIG.replace('(927JGANW46)', '(ABCDE12345)'), SPCTL_OK],
      ['the team only further up the chain', PKG_SIG.replace('(927JGANW46)', '(ABCDE12345)').replace('2. Developer ID Certification Authority', '2. Developer ID Installer: X (927JGANW46)'), SPCTL_OK],
      ['not notarized', PKG_SIG.replace('   Notarization: trusted by the Apple notary service\n', ''), SPCTL_OK],
      ['not a Developer ID certificate', PKG_SIG.replace('signed by a developer certificate issued by Apple for distribution', 'signed by a certificate trusted by macOS'), SPCTL_OK],
      ['Gatekeeper rejects it', PKG_SIG, SPCTL_OK.replace(': accepted', ': rejected'), 3],
      ['Gatekeeper: not notarized', PKG_SIG, SPCTL_OK.replace('source=Notarized Developer ID', 'source=Developer ID')],
      ['Gatekeeper: another team', PKG_SIG, SPCTL_OK.replace('(927JGANW46)', '(ABCDE12345)')],
      ['the team followed by more', PKG_SIG.replace('(927JGANW46)', '(927JGANW46) x'), SPCTL_OK]
    ];
    for (const [why, sig, gk, rc] of refused) assert.deepEqual(check(sig, gk, rc), [3, 'QAC-NOT-HOMEBREW'], why);
    // No package there: nothing is checked or installed.
    const r = spawnSync(bashPath, ['-c', 'sh -c "$S" qac "$1" install', 'bash', posix(path.join(dir, 'missing.pkg'))], { env: Object.assign({}, process.env, { S: script }), encoding: 'utf8' });
    assert.deepEqual([r.status, r.stderr.trim()], [3, 'QAC-NO-FILE']);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

// Runs the update in the app's way (--embed): the choices, then the plan. The Mac has no Homebrew
// yet; its package, signature and Firefox's new version are in the stub folder.
const BREW_PLAN = { installHomebrew: true, programs: [{ name: 'Firefox', id: 'firefox', action: 'update', kind: 'cask', path: '/Applications/Firefox.app' }], macosUpdates: false, appStore: false };
async function brewRun(t) {
  t = t || {};
  const mac = makeMac({
    noBrew: true,
    setup: ({ stub }) => {
      write(path.join(stub, 'Homebrew.pkg'), 'x'.repeat(1100000));
      write(path.join(stub, 'pkgsig.txt'), PKG_SIG);
      write(path.join(stub, 'spctl.txt'), SPCTL_OK);
      write(path.join(stub, 'install-firefox.sh'), 'mkdir -p "$QAC_ROOT/Applications/Firefox.app/Contents/MacOS" && cp "$CK_STUB/firefox-new.plist" "$QAC_ROOT/Applications/Firefox.app/Contents/Info.plist"\necho "==> Installing Cask firefox"');
      write(path.join(stub, 'firefox-new.plist'), infoPlist('org.mozilla.firefox', '133.0'));
      if (t.setup) t.setup(stub);
    }
  });
  fs.mkdirSync(mac.runDir, { recursive: true });
  const run = mac.start(typeof t.env === 'function' ? t.env(mac) : t.env);
  try {
    await waitFor(() => mac.progress().some((l) => l.t === 'choices'), 60000, 'the choices');
  } catch (e) {
    run.proc.kill();
    mac.cleanup();
    throw e;
  }
  const choices = readJson(path.join(mac.runDir, 'choices.json'));
  write(path.join(mac.runDir, 'plan.json'), JSON.stringify(t.plan || BREW_PLAN));
  const code = await run.done;
  const ff = path.join(mac.root, 'Applications', 'Firefox.app', 'Contents', 'Info.plist');
  return { mac, choices, code, run: () => readJson(path.join(mac.data, 'update.json')).runs[0], firefox: () => (fs.existsSync(ff) ? /<string>([^<]*)<\/string>\s*<\/dict>/.exec(fs.readFileSync(ff, 'utf8'))[1] : null) };
}

test('update-mac.sh: when chosen, the newest Homebrew is downloaded, checked, installed with macOS\'s own password request, then takes over an app', { skip }, async () => {
  const { mac, choices, code, run, firefox } = await brewRun();
  try {
    assert.equal(code, 0);
    assert.deepEqual(mac.progress().filter((l) => l.t === 'check' && l.key === 'brew').map((l) => l.state), ['absent']);
    assert.equal(choices.brew.canInstall, true);
    const ffRow = choices.programs.find((r) => r.name === 'Firefox');
    assert.deepEqual([ffRow.canUpdate, ffRow.handover, ffRow.needsBrew], [true, true, true]);
    assert.deepEqual(mac.progress().filter((l) => l.t === 'tasks').map((l) => l.tasks), [[{ title: 'Install Homebrew', kind: 'step', key: 'homebrew' }, { title: 'Update Firefox', kind: 'program' }]]);
    // Downloaded now, from Homebrew's newest release, over HTTPS only.
    const net = mac.log('net');
    assert.equal(net.length, 1);
    assert.match(net[0], / --proto =https --proto-redir =https .* https:\/\/github\.com\/Homebrew\/brew\/releases\/latest\/download\/Homebrew\.pkg$/);
    // Checked before the password is asked, and again as root on a copy, which is installed.
    assert.equal(mac.log('pkg').filter((l) => /^pkgutil --check-signature /.test(l)).length, 2);
    assert.equal(mac.log('pkg').filter((l) => /^spctl -a -vv -t install /.test(l)).length, 2);
    assert.deepEqual(mac.log('admin'), ['Guard & Guide wants to install Homebrew, a free tool that installs and updates apps.']);
    assert.deepEqual(mac.log('installer').map((l) => l.replace(/qac-homebrew\.[^/]+/, 'X')), ['-pkg ' + posix(mac.stub) + '/vartmp/X/Homebrew.pkg -target /']);
    assert.deepEqual(fs.readdirSync(path.join(mac.stub, 'vartmp')), [], 'the copy is removed');
    // Then Firefox: the old one to the Trash, the newest from Homebrew, which can never ask for a password.
    assert.deepEqual(mac.log('brew').map((l) => l.split(' | ')[0]), ['--version', 'fetch --cask firefox', 'install --cask firefox']);
    // It can be skipped while it downloads, not once the app is being changed.
    const said = mac.progress().filter((l) => l.t === 'task' && l.i === 1 && l.state === 'running' && l.detail).map((l) => l.detail + (l.noSkip ? ' (no Skip)' : ''));
    assert.deepEqual(said.filter((x, i) => said.indexOf(x) === i), ['Downloading version 133.0...', 'Moving the old version to the Trash... (no Skip)', 'Homebrew is installing version 133.0... (no Skip)']);
    assert.ok(mac.log('brew').every((l) => /NONINTERACTIVE=1 SUDO_ASKPASS=\/usr\/bin\/false$/.test(l)));
    assert.equal(firefox(), '133.0');
    assert.ok(fs.existsSync(path.join(mac.root, 'Users', 'pat', '.Trash', 'Firefox.app')), 'the old version is in the Trash');
    const r = run();
    assert.deepEqual(r.steps.map((s) => [s.key, s.state, s.message]), [['homebrew', 'done', 'Installed Homebrew 7.0.21. The Updates page uses it to update your apps.']]);
    assert.deepEqual(r.programs.map((p) => [p.name, p.id, p.action, p.result]), [['Firefox', 'firefox', 'update', 'done']]);
    assert.equal(r.programs[0].message, 'Updated to 133.0 with Homebrew. The old version is in the Trash.');
  } finally {
    mac.cleanup();
  }
});

test('update-mac.sh: a package that is not Homebrew\'s, or a cancelled password request, installs nothing and leaves the apps alone', { skip }, async () => {
  for (const [why, setup, msg, asked] of [
    ['signed by someone else', (stub) => write(path.join(stub, 'spctl.txt'), SPCTL_OK.replace('(927JGANW46)', '(ABCDE12345)')), /^Not installed: the download is not Homebrew's own installer/, false],
    ['the password request cancelled', (stub) => write(path.join(stub, 'admin-cancel'), ''), /^Not installed: the password request was cancelled\.$/, true],
    ['the download failed', (stub) => fs.rmSync(path.join(stub, 'Homebrew.pkg')), /^Homebrew could not be downloaded just now\./, false]
  ]) {
    const { mac, code, run, firefox } = await brewRun({ setup });
    try {
      assert.equal(code, 0, why);
      assert.deepEqual(mac.log('installer'), [], why + ': nothing installed');
      assert.equal(mac.log('admin').length, asked ? 1 : 0, why + ': the password is asked only for Homebrew\'s own package');
      assert.equal(fs.existsSync(path.join(mac.root, 'opt', 'homebrew')), false, why);
      assert.equal(firefox(), '120.0', why + ': Firefox is untouched');
      const r = run();
      assert.deepEqual([r.steps[0].key, r.steps[0].state], ['homebrew', 'failed'], why);
      assert.match(r.steps[0].message, msg, why);
      assert.deepEqual(r.programs.map((p) => [p.name, p.result, p.message]), [['Firefox', 'failed', 'Homebrew is not on this Mac.']], why);
      assert.deepEqual(mac.log('brew'), [], why);
    } finally {
      mac.cleanup();
    }
  }
});

test('update-mac.sh: when Homebrew cannot install the new version, the old one is put back; it is not touched before the new one is downloaded', { skip }, async () => {
  for (const [verb, back] of [['fetch', ''], ['install', ' The old version was put back.']]) {
    const { mac, code, run, firefox } = await brewRun({
      setup: (stub) => {
        fs.rmSync(path.join(stub, 'install-firefox.sh'));
        write(path.join(stub, verb + '-firefox.out'), '==> Downloading https://download.mozilla.org/firefox.dmg\nError: Download failed on Cask \'firefox\'\n');
        write(path.join(stub, verb + '-firefox.rc'), '1');
      }
    });
    try {
      assert.equal(code, 0);
      assert.equal(firefox(), '120.0', 'the old version is in Applications');
      assert.equal(fs.existsSync(path.join(mac.root, 'Users', 'pat', '.Trash', 'Firefox.app')), false);
      const r = run();
      assert.deepEqual(r.steps.map((s) => [s.key, s.state]), [['homebrew', 'done']]);
      assert.deepEqual(r.programs.map((p) => [p.name, p.result, p.message]),
        [['Firefox', 'failed', 'Could not download it. Check the internet connection, then try again.' + back]]);
    } finally {
      mac.cleanup();
    }
  }
});

test('update-mac.sh: when Homebrew\'s app of that name is a different app, it is removed again and the person\'s own goes back', { skip }, async () => {
  const { mac, code, run, firefox } = await brewRun({
    setup: (stub) => {
      write(path.join(stub, 'firefox-new.plist'), infoPlist('com.example.notfirefox', '133.0'));
      write(path.join(stub, 'uninstall-firefox.sh'), 'rm -rf "$QAC_ROOT/Applications/Firefox.app"');
    }
  });
  try {
    assert.equal(code, 0);
    assert.equal(firefox(), '120.0', 'the person\'s own Firefox is back');
    assert.deepEqual(mac.log('brew').map((l) => l.split(' | ')[0]), ['--version', 'fetch --cask firefox', 'install --cask firefox', 'uninstall --cask firefox']);
    assert.equal(fs.existsSync(path.join(mac.root, 'Users', 'pat', '.Trash', 'Firefox.app')), false);
    const r = run();
    assert.deepEqual(r.programs.map((p) => [p.name, p.result, p.message]),
      [['Firefox', 'failed', 'Homebrew\'s firefox is a different app with the same name. It was left as it was.']]);
  } finally {
    mac.cleanup();
  }
});

test('update-mac.sh: stopped while Homebrew downloads, the password is not asked and nothing is changed', { skip }, async () => {
  const { mac, code, run, firefox } = await brewRun({ env: (m) => ({ CK_STOP_FILE: posix(path.join(m.runDir, 'stop')) }) });
  try {
    assert.equal(code, 0);
    assert.equal(mac.log('net').length, 1, 'it was downloading');
    assert.deepEqual([mac.log('admin'), mac.log('installer'), mac.log('brew')], [[], [], []]);
    assert.equal(firefox(), '120.0');
    const r = run();
    assert.deepEqual(r.steps.map((s) => [s.key, s.state, s.message]), [['homebrew', 'skipped', 'Not installed: stopped by you.']]);
    assert.deepEqual(r.programs.map((p) => [p.name, p.result]), [['Firefox', 'skipped']]);
  } finally {
    mac.cleanup();
  }
});

test('update-mac.sh: Homebrew is offered only on Apple silicon with macOS 15 or later, to an administrator, and never where it is already', { skip }, async () => {
  for (const [why, env, state, can] of [
    ['an Intel Mac', { CK_ARM64: '0' }, 'none', false],
    ['macOS 14', { CK_OS: '14.7.1' }, 'none', false],
    ['an account that is not an administrator', { CK_GROUPS: '20 12 61' }, 'none', false],
    ['Apple silicon on macOS 15', { CK_OS: '15.0' }, 'absent', true]
  ]) {
    const { mac, choices, code } = await brewRun({ env, plan: { programs: [] } });
    try {
      assert.equal(code, 0, why);
      assert.deepEqual(mac.progress().filter((l) => l.t === 'check' && l.key === 'brew').map((l) => l.state), [state], why);
      assert.equal(choices.brew.canInstall, can, why);
      assert.equal(choices.programs.find((r) => r.name === 'Firefox').canUpdate, can, why);
    } finally {
      mac.cleanup();
    }
  }
  // Homebrew already here: for someone who is not an administrator it counts as not there, as it could not change
  // an app. An app (Chrome, which Homebrew installed) says how it updates itself, and goes to the Trash.
  const mac = makeMac();
  try {
    const r = mac.update(['--list-only'], { CK_GROUPS: '20 12 61' });
    assert.equal(r.status, 0, r.stderr);
    const out = JSON.parse(r.stdout);
    assert.deepEqual([out.facts.brew, mac.log('brew')], [false, []]);
    for (const n of ['Firefox', 'Google Chrome']) {
      const p = out.programs.find((x) => x.name === n);
      assert.deepEqual([p.newer, p.canUpdate, p.caskId, p.canRemove, p.how], [true, false, null, true, 'It updates itself: open it and choose Check for Updates.'], n);
    }
  } finally {
    mac.cleanup();
  }
});
