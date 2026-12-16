'use strict';
// The password checker (apps/shared/PASSWORD.md): what it says about passwords, that it keeps
// nothing, and that the PowerShell copy (apps/windows/QacPassword.ps1, the Windows app) gives exactly
// what the JavaScript one (app/password.js, the Mac app) gives.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');
const P = require('../apps/core/app/password.js');

const ROOT = path.join(__dirname, '..');
const PS_FILE = path.join(ROOT, 'apps', 'windows', 'QacPassword.ps1');
const PS = (() => {
  if (process.platform !== 'win32') return null;
  const r = spawnSync('powershell', ['-NoProfile', '-Command', '$PSVersionTable.PSVersion.Major'], { encoding: 'utf8' });
  return r.status === 0 ? 'powershell' : null;
})();

// A fixed set of passwords: the examples, typical weak ones, strong ones, odd characters.
function cases() {
  const list = P.examples.map((e) => e.text).concat([
    '', 'a', 'A', '1', '!', ' ', 'ab', 'abc', 'password', 'Password', 'PASSWORD', 'p@ssw0rd', 'P@ssw0rd!', 'Passw0rd1',
    'Summer2024!', 'qwerty123', 'Ilovemydog2024!', 'Tr0ub4dor&3', 'correcthorsebatterystaple', 'correct horse battery staple',
    'Xk9#mPq2Lz', 'Xk9#mPq2', 'aaaaaaaa', 'abcdefgh', 'zyxwvu', '987654', '1qaz2wsx3edc', 'purpleturtlebakespizza',
    'zephyr quokka marmalade', 'Biscuit2015!', 'Fluffy1990', '8675309', 'hunter2', 'dfjkqwplmzxv', 'asdfghjkl;\'', '!@#$%^&*',
    'abcabcabc', '123123123', 'abababab', 'qwertyqwerty', 'iloveyou', 'ILOVEYOU', 'iLoVeYoU', 'l!kecheese99', '$ecret5auce',
    'Moon!Kettle7-Grape-Socks', 'constructor', '__proto__', 'toString', 'hasOwnProperty', 'valueOf2020',
    'pass word', '\tTab\tbed', 'new\nline', 'trailing\n', 'café-au-lait', 'Äpfel2019', 'İstanbul', 'Kkelvin',
    'emoji😀face', '🔒🔑🔒', '١٩٩٠', 'ZZZZzzzz', 'Aa1!Aa1!',
    '19001900', '2039', '2040', '1899', 'aaa', 'aa', 'xyz', 'abcd', '0123456789', '9876543210', 'qwer', 'rewq', 'zxcvbnm,./',
    '1234567890-=', 'aZ09!@', 'MaxMax', 'BellaBella2', 'charlie-bear', 'Oreo&Cookie', 'x'.repeat(40), 'Ab3$'.repeat(12),
    'the quick brown fox jumps over the lazy dog', 'a'.repeat(130) + 'b', 'Zebra' + '-9'.repeat(70)
  ]);
  // And some made-up ones from a fixed list of characters (the same each run).
  const sets = ['abcdefghijklmnopqrstuvwxyz', 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789',
    'aeiourstlnm', '0123456789', '!@#$%^&*()-_=+[]{};:,.<>/?~ ', 'qwertyuiopasdfghjkl1234'];
  let seed = 12345;
  const rnd = (k) => { seed = (seed * 1103515245 + 12345) % 2147483648; return seed % k; };
  for (let t = 0; t < 60; t++) {
    const set = sets[t % sets.length] + (t % 4 === 0 ? sets[(t + 3) % sets.length] : '');
    let s = '';
    const len = 3 + rnd(26);
    for (let k = 0; k < len; k++) s += set[rnd(set.length)];
    list.push(s);
  }
  const words = P.lists.words.slice(0, 300);
  for (let t = 0; t < 20; t++) list.push([words[rnd(300)], words[rnd(300)], words[rnd(300)]].join(t % 2 ? '-' : '') + (t % 3 ? rnd(100) : ''));
  return list;
}

test('password.json (the Windows word lists) is current', () => {
  const r = spawnSync(process.execPath, [path.join(ROOT, 'tools', 'export-password.js'), '--check'], { encoding: 'utf8' });
  assert.equal(r.status, 0, r.stderr);
});

test('the result has the agreed shape, one brick per character, and nothing empty or odd', () => {
  for (const pw of cases()) {
    const r = P.check(pw);
    assert.deepEqual(Object.keys(r), ['empty', 'length', 'classes', 'bricks', 'log10', 'level', 'label', 'color', 'crack', 'compare', 'checks', 'found', 'tip']);
    assert.equal(r.length, Math.min(pw.length, 64), 'only the first 64 characters count');
    assert.equal(r.bricks.length, r.length);
    assert.ok(r.tip);
    if (!pw) { assert.equal(r.empty, true); assert.equal(r.level, -1); continue; }
    assert.ok(r.level >= 0 && r.level <= 4 && Number.isFinite(r.log10) && r.log10 >= 0, pw);
    assert.deepEqual(r.checks.map((c) => c.id), ['length', 'common', 'pattern', 'mix']);
    assert.ok(r.label && r.color && r.crack && r.compare);
    for (const f of r.found) { assert.ok(f.shown.startsWith(f.hidden + ' ("'), f.shown); assert.ok(!f.hidden.includes('"')); }
    assert.doesNotMatch(JSON.stringify(r), /NaN|undefined|Infinity/);
  }
});

test('what it says: common, personal and patterned passwords are weak; long random words are strong', () => {
  const level = (pw) => P.check(pw).level;
  for (const pw of ['password', '123456', 'qwerty123', 'P@ssw0rd!', 'Summer2024!', 'Fluffy2015', 'iloveyou', 'aaaaaaaa', 'abcdefgh', 'hunter2', 'Biscuit2015!']) {
    assert.equal(level(pw), 0, pw + ' is very weak');
  }
  assert.ok(level('Xk9#mPq2Lz') >= 3, 'ten random characters');
  assert.ok(level('maple-rocket-whisper-canyon') >= 3, 'four random words');
  assert.equal(level('Moon!Kettle7-Grape-Socks'), 4);
  // The examples climb from very weak to very strong.
  const ex = P.examples.map((e) => level(e.text));
  assert.deepEqual(ex, ex.slice().sort((a, b) => a - b));
  assert.equal(ex[0], 0); assert.equal(ex[ex.length - 1], 4);
  // A common password that is only a small part of a passphrase is not "a common password".
  const pp = P.check('purple-turtle-bakes-pizza');
  assert.equal(pp.checks.find((c) => c.id === 'common').ok, true);
  assert.ok(!pp.found.some((f) => f.kind === 'common'));
  // A strong passphrase's words are not flagged; a weaker one's are.
  const strong = P.check('maple-rocket-whisper-canyon');
  assert.deepEqual(strong.found, []);
  assert.ok(strong.bricks.every((b) => !b.weak));
  assert.ok(P.check('sunny-garden-42').found.some((x) => x.kind === 'word'));
  assert.ok(P.check('Moon!Kettle7-Grape-Socks-1999').found.some((x) => x.kind === 'year'), 'a year is still named');
  // The pieces it names.
  const f = P.check('Fluffy2015');
  assert.deepEqual(f.found.map((x) => x.shown), ['a common word or name ("Fluffy")', 'a year ("2015")']);
  assert.deepEqual(f.bricks.map((b) => b.weak), Array(10).fill(true));
  assert.equal(P.check('Fluffy2015').checks.find((c) => c.id === 'pattern').ok, false);
  assert.match(P.check('qwer!x').found.map((x) => x.hidden).join(), /keys next to each other/);
  // Names of JavaScript's own built-ins are just letters, not words on a list.
  assert.ok(!P.check('constructor').found.some((x) => x.kind === 'common' || x.kind === 'word'));
  // Only the first 64 characters count (the boxes take no more), so a huge paste is quick and a
  // long run of one letter is not "very strong".
  const t0 = Date.now();
  const huge = P.check('x'.repeat(2e6));
  assert.ok(Date.now() - t0 < 500, 'a huge paste is checked quickly');
  assert.equal(huge.length, 64); assert.equal(huge.bricks.length, 64); assert.equal(huge.level, 0);
  assert.equal(P.check('a'.repeat(200)).level, 0);
  // A word typed twice, in any alphabet, is a repeat.
  assert.ok(P.check('\u043f\u0430\u0440\u043e\u043b\u044c\u043f\u0430\u0440\u043e\u043b\u044c').found.some((x) => x.kind === 'repeat'));
  // The page's own examples are not for use, however strong they are.
  for (const e of P.examples) {
    const r = P.check(e.text);
    if (r.level >= 2) assert.match(r.tip, /example from this page, so do not use it/, e.text);
  }
  assert.doesNotMatch(P.check('Moon!Kettle7-Grape-Socks!').tip, /example/);
  // The guess time and the level agree.
  assert.equal(P.check('password').crack, 'Instantly');
  assert.match(P.check('Moon!Kettle7-Grape-Socks').crack, /years/);
});

test('guess times are realistic: a present-day attacker, words priced as attackers guess them, no huge numbers', () => {
  // Never more than "Over 100 years", however long or random.
  for (const pw of ['xK9#mP2$vL7!qR4@nW8z', 'Moon!Kettle7-Grape-Socks', 'q'.repeat(3) + 'Zr8!Wm2#Lk5@Xt9$Hb3%Pv7^', 'my cat likes warm sunny windows']) {
    const r = P.check(pw);
    assert.equal(r.crack, 'Over 100 years', pw);
    assert.equal(r.compare, 'Very hard to guess, even for criminals with powerful computers.', pw);
  }
  const words = JSON.stringify(P.examples.concat(['Ilovemygrandkids2024', 'BlueHouseGreenCar77', 'correcthorsebattery'].map((t) => ({ text: t }))).map((e) => P.check(e.text)));
  assert.doesNotMatch(words, /Thousands|Millions|Billions|Trillions|Out of reach/);
  // About a trillion guesses a second: 10^12 guesses is a second, 10^16.94 about a day.
  const at = (pw) => P.check(pw);
  assert.equal(at('kT7#pQ').label, 'Very weak', 'six random characters');
  assert.match(at('Ilovemygrandkids2024').crack, /^(Instantly|About \d+ (second|minute|hour)s?)$/, 'twenty characters of everyday words fall fast');
  assert.ok(at('Ilovemygrandkids2024').level <= 1);
  // The same separator again costs little, so four words with one separator are weaker than with
  // four different ones.
  assert.ok(at('maple-rocket-whisper-canyon').log10 < at('maple-rocket!whisper#canyon').log10);
  assert.deepEqual(at('maple-rocket-whisper-canyon').found, [], 'a separator is not named as a weakness');
  // The real risk is said plainly.
  assert.match(P.lessons.find((l) => l.id === 'unique').text, /stolen, not guessed/);
});

test('the page, lessons and examples are plain words, and the page says nothing is kept', () => {
  assert.match(P.page.privacy, /not|Nothing/);
  assert.match(P.page.privacy, /saved or sent anywhere/);
  assert.ok(P.lessons.length >= 5 && P.lessons.every((l) => l.id && l.title && l.text));
  assert.match(P.page.examplesNote, /only examples: do not use them/);
  const text = JSON.stringify([P.page, P.lessons, P.mfa, P.examples]);
  assert.doesNotMatch(text, /\b(entropy|brute|hash|bits|zxcvbn)\b/i);
});

test('2-step verification (MFA) is urged on its own card, not as one habit among many', () => {
  assert.match(P.mfa.title, /^Turn on 2-step verification wherever you can$/);
  assert.match(P.mfa.text, /multi-factor authentication \(MFA\)/, 'both names people will see');
  assert.match(P.mfa.points.join(' '), /email/);
  assert.match(P.mfa.points.join(' '), /security settings/);
  assert.match(P.mfa.points.join(' '), /Never read a code out to someone who contacted you/);
  assert.match(P.mfa.note, /^A 2023 Microsoft study found/, 'the figure says where it comes from');
  assert.ok(!P.lessons.some((l) => /two-step|2-step/i.test(l.title)), 'not repeated as a habit');
  assert.equal(P.lessons.length % 2, 0, 'the habits fill two columns evenly');
  assert.match(P.check('Lantern!Orbit9-Pebble-Tundra').tip, /turn on 2-step verification/, 'a very strong password still needs it');
  for (const s of [P.mfa.text, ...P.mfa.points, P.mfa.note]) {
    for (const sentence of s.split(/(?<=\.)\s+/)) assert.ok(sentence.split(/\s+/).length <= 32, 'short sentences: ' + sentence);
  }
});

test('apps/core/app/password.js keeps nothing: no storage, no network, no logging, no timers', () => {
  const src = fs.readFileSync(path.join(ROOT, 'apps', 'core', 'app', 'password.js'), 'utf8');
  assert.doesNotMatch(src, /localStorage|sessionStorage|indexedDB|document\.cookie|XMLHttpRequest|fetch\(|WebSocket|console\.|setTimeout|setInterval|require\('(fs|http|https|net)'\)/);
  assert.doesNotMatch(src, /[^\x00-\x7f]/, 'pure ASCII');
  const ps = fs.readFileSync(PS_FILE, 'utf8');
  assert.doesNotMatch(ps, /Out-File|Set-Content|Add-Content|Export-(Csv|Clixml)|Invoke-WebRequest|Invoke-RestMethod|Net\.WebClient|Write-Host|Write-Output|Write-Verbose|Start-Transcript|Set-Clipboard|\[IO\.File\]::Write|\[Windows\.Clipboard\]/);
  assert.doesNotMatch(ps, /[^\x00-\x7f]/, 'pure ASCII');
  // PowerShell's module logging records what commands are given: no command (New-Object, a
  // pipeline) may be handed anything from the password, not even its length.
  assert.doesNotMatch(ps, /New-Object|\| *(Where-Object|ForEach-Object|Select-Object|Sort-Object|Out-String)/);
});

test('PowerShell gives exactly what JavaScript gives, and quickly enough to follow typing', { skip: PS ? false : 'needs Windows PowerShell 5.1, which the app runs on' }, (t) => {
  const list = cases();
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-pw-'));
  try {
    const input = path.join(tmp, 'cases.json');
    fs.writeFileSync(input, JSON.stringify(list));
    const script = path.join(tmp, 'run.ps1');
    fs.writeFileSync(script, [
      '$ErrorActionPreference = "Stop"',
      ". '" + PS_FILE.replace(/'/g, "''") + "'",
      "$cases = [IO.File]::ReadAllText('" + input.replace(/'/g, "''") + "', [Text.Encoding]::UTF8) | ConvertFrom-Json",
      'Initialize-QacPassword',
      '$out = New-Object System.Collections.ArrayList',
      // The first check compiles the script (the app does it when the page opens); then each key.
      '$null = Get-QacPasswordCheck "warm up"',
      '$sw = [Diagnostics.Stopwatch]::StartNew(); $null = Get-QacPasswordCheck "Moon!Kettle7-Grape-Socks"; $ms = $sw.ElapsedMilliseconds',
      '$sw.Restart(); $null = Get-QacPasswordCheck ("a" * 64); $worst = $sw.ElapsedMilliseconds',
      'foreach ($c in $cases) { [void]$out.Add((Get-QacPasswordCheck ([string]$c))) }',
      '[Console]::OutputEncoding = [Text.Encoding]::UTF8',
      '[Console]::Out.Write((ConvertTo-Json -Depth 8 -Compress -InputObject @{ ms = $ms; worst = $worst; results = $out.ToArray(); page = (Get-QacPasswordPage) }))'
    ].join('\r\n'));
    const r = spawnSync(PS, ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', script], { encoding: 'utf8', maxBuffer: 256 * 1024 * 1024 });
    assert.equal(r.status, 0, 'PowerShell failed: ' + (r.stderr || '').slice(0, 2000));
    const got = JSON.parse(r.stdout);
    assert.equal(got.results.length, list.length);
    const bad = [];
    list.forEach((pw, i) => {
      const want = JSON.parse(JSON.stringify(P.check(pw)));
      try { assert.deepEqual(got.results[i], want); } catch (e) { bad.push(JSON.stringify(pw) + ': ' + e.message.split('\n').slice(0, 12).join(' ')); }
    });
    assert.deepEqual(bad.slice(0, 5), []);
    assert.deepEqual(got.page, JSON.parse(JSON.stringify({ page: P.page, lessons: P.lessons, mfa: P.mfa, examples: P.examples })));
    t.diagnostic('PowerShell: ' + got.ms + ' ms for a 24-character password');
    assert.ok(got.ms < 150, 'one check took ' + got.ms + ' ms');
    // The slowest kind of input there is (64 of one letter) still keeps up (the app checks in the background).
    t.diagnostic('PowerShell, slowest input: ' + got.worst + ' ms');
    assert.ok(got.worst < 800, 'the slowest input took ' + got.worst + ' ms');
  } finally { fs.rmSync(tmp, { recursive: true, force: true }); }
});
