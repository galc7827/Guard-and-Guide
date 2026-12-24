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

// Weak passwords that once passed for strong ones, by what hides them (see the tests below).
const ACCENTS = ['Montr\u00e9al2026!', 'Fran\u00e7ois1985!', 'Th\u00e9r\u00e8se2026!', 'Qu\u00e9bec2026!', 'cr\u00e8me br\u00fbl\u00e9e', 'for\u00eat rivi\u00e8re', '\u00c9lise2015', 's\u0153ur',
  'Bucure\u0219ti2026!', '\u0110\u01b0\u1eddng ph\u1ed1 H\u00e0 N\u1ed9i'];
const DOUBLED = ['Buddy&Max22Buddy&Max22', 'PatSmith#1PatSmith#1', 'Winnipeg204Winnipeg204', 'Tr0ub4dor&3Tr0ub4dor&3', 'Winnipeg204 Winnipeg204'];
const KNOWN = ['to be or not to be', 'To Be, or Not to Be!', 'may the force be with you', 'the lord is my shepherd', 'there is no place like home', 'keep calm and carry on',
  'one two three four five six', 'correct horse battery staple', 'I love you so much', 'the quick brown fox jumps over the lazy dog', '\u00eatre ou ne pas \u00eatre', 'Je me souviens',
  'Keep Calm & Carry On', 'May The F0rce Be With You!', 'correct horse b@ttery staple'];
const COLUMNS = ['1qaz!QAZ2wsx@WSX', '2wsx3edc4rfv5tgb6yhn', '#EDC4rfv%TGB6yhn', 'zaq1!QAZxsw2@WSX', 'qazwsxedcrfv', 'zse4xdr5cft6vgy7', '*IK<9ol.0p;/8ik,'];
const FOREIGN = ['\u0410\u043b\u0435\u043a\u0441\u0430\u043d\u0434\u0440\u0430 1985', '\u0439\u0446\u0443\u043a\u0435\u043d\u0433\u0448\u0449\u0437\u0445\u044a',
  '\u044d\u043b\u0435\u043a\u0442\u0440\u043e\u0441\u0442\u0430\u043d\u0446\u0438\u044f', '\u043f\u0430\u0440\u043e\u043b\u044c', '\u6211\u7231\u4f60', '\ud55c\uad6d\uc0ac\ub791'];
const NUMBERED = ['Rosie-0731849265', 'Buddy0731849265!', 'patsmith0731849265', 'FluffyandMax120585'];
const WRITTEN = ['Pat Smith 12/05/85', 'Pat Smith 12 May 85', 'PatSmith-05-12-85', 'Rosie (073) 184-9265', 'Rosie: 073-184-9265'];
const NUMBERS = ['0731849265', '073-184-9265', '(073) 184-9265', '+1 (073) 184-9265', '12/05/85 14/07/88', '7305182946603817', '7305 1829 4660 3817'];
const MOSTLY_NUMBERS = ['7305182946603817a', '0731849265018273!', '073*184*9265*2468'];
const SURNAMES = ['Famille Lefebvre!', 'Buddy & Krawczyk 68', 'Kowalczyk-Rosie-75', 'Fluffy & Suzuki 68', 'Fitzhugh-Buddy-68'];
const CAPITALS = ['MyDogRexIsTheBest!', 'WINNIPEGjetsROCK', 'wInNiPeGjEtSfAnS', 'MyC4tFlu5fyIsB3st', 'mYdOGsNAmeISrex!', 'thEBEatLESabbEY1', 'MApleSYrUPandBACon', 'sASkaTOonHocKEy!!'];
// Random letters and numbers, as a password manager makes them (the last has WXY in it by chance).
const RANDOM = ['RREgYvxQaLHAePX5', 'YUqKJ9LLGUgz4FEb', 'KaVWjOfgkWD0fPAs', 'busxAjkSDNqy4PE0', 'OewpYdgOhCyHqpx6', 'i3qBLuFnEWXYko5m'];

// Every accented letter past the engine's own table (Vietnamese, Romanian...), 64 to a text.
const PAST_TABLE = Array.from({ length: 0x1F00 - 0x180 }, (_, k) => String.fromCharCode(0x180 + k)).filter((c) => /[a-z]/i.test(c.normalize('NFD')[0])).join('').match(/.{1,64}/g);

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
  ], ACCENTS, DOUBLED, KNOWN, COLUMNS, FOREIGN, NUMBERED, WRITTEN, NUMBERS, MOSTLY_NUMBERS, SURNAMES, CAPITALS, RANDOM, PAST_TABLE, P.lists.common, P.lists.phrases.slice(0, 20), [
    'mary had a little lamb its fleece was white as snow', 'Live, Laugh & Love', 'a&b&and&c', 'we go to it at 5 or 6', 'canoe-wanderer-velvet-onion-orbit', 'ababc', 'xabab7',
    'my cat is on the mat', 'My-Cat_is.on the mat', 'an on', 'to be', 'I am I', 'xx to yy to zz', 'a.b.a', 'maple-the-Zoe-ab', 'kuz<5er<go',
    'dark-park-hot-robot', 'maple-maple', 'maple-maple-maple', 'maple-maple?', 'map.map', 'abab-abab', 'Ab3$Ab3$Ab3', 'xyzxyzxyzxy',
    'peach-banana-ninja', 'default', 'maple-12345-X7#kQ9!mZ2&p', 'password12345!', 'administratorX7#kQ9!mZ2&p', 'chocolatecake', 'Sunshine&Rain',
    'maple-rocket-whisper-canyon', 'apple-rocket-window-river', '\u00e9lev\u00e9 \u00e9lev\u00e9', '\u00d7\u00d7\u00f7\u00f7\u00d7\u00d7', '\u0160kola \u017e\u00e1k',
    '\ud83d\ude00\ud83d\ude01\ud83d\ude00\ud83d\ude01', 'e\u0301te\u0301', 'x'.repeat(63) + '\ud83d\ude00',
    'maple-qwerty-rocket', 'mapleasdfghrocket', 'password\u00ad', 'Moon!Kettle7-Grape-Socks\u200d', '\ufeffFluffy2015!'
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
    assert.deepEqual(Object.keys(r), ['empty', 'length', 'classes', 'bricks', 'log10', 'level', 'label', 'color', 'reason', 'checks', 'found', 'tip']);
    assert.equal(r.length, Math.min(pw.length, 64), 'only the first 64 characters count');
    assert.equal(r.bricks.length, r.length);
    assert.ok(r.tip);
    if (!pw) { assert.equal(r.empty, true); assert.equal(r.level, -1); continue; }
    assert.ok(r.level >= 0 && r.level <= 4 && Number.isFinite(r.log10) && r.log10 >= 0, pw);
    assert.deepEqual(r.checks.map((c) => c.id), ['length', 'common', 'pattern']);
    assert.ok(r.label && r.color && r.reason);
    for (const f of r.found) { assert.ok(f.shown.startsWith(f.hidden + ' ("'), f.shown); assert.ok(!f.hidden.includes('"')); }
    assert.doesNotMatch(JSON.stringify(r), /NaN|undefined|Infinity/);
  }
});

test('what it says: common, personal and patterned passwords are weak; long random words are strong', () => {
  const level = (pw) => P.check(pw).level;
  for (const pw of ['password', '123456', 'qwerty123', 'P@ssw0rd!', 'Summer2024!', 'Fluffy2015', 'iloveyou', 'aaaaaaaa', 'abcdefgh', 'hunter2', 'Biscuit2015!']) {
    assert.equal(level(pw), 0, pw + ' is very weak');
  }
  assert.ok(level('Xk9#mPq2Lz') < 3, 'ten random characters');
  for (const pw of RANDOM) assert.ok(level(pw) >= 3, pw + ' is random, not words: ' + P.check(pw).log10);
  assert.match(P.lists.pairs, /^[0-9]{676}$/, 'a digit for each pair of letters');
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
    assert.match(r.tip, /example is public/, e.text);
  }
  assert.doesNotMatch(P.check('Moon!Kettle7-Grape-Socks!').tip, /example/);
});

const met = (pw, id) => P.check(pw).checks.find((c) => c.id === id);

test('weak passwords in disguise are weak: accents, typed twice, famous phrases, keyboard columns, other alphabets', () => {
  // An accent is the first thing guessing software leaves out or puts in.
  const plain = (t) => t.normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace('\u0153', 'o');
  for (const pw of ACCENTS) {
    const a = P.check(pw); const b = P.check(plain(pw));
    assert.ok(a.level <= 1 && Math.abs(a.log10 - b.log10) < 1, pw + ' ' + a.log10 + ' is close to ' + plain(pw) + ' ' + b.log10);
  }
  // The table of accented letters agrees with Unicode's own.
  assert.equal(P.lists.fold.length, 192);
  for (let k = 0; k < 192; k++) {
    const d = String.fromCharCode(0xC0 + k).normalize('NFD')[0].toLowerCase();
    if (/[a-z]/.test(d)) assert.equal(P.lists.fold[k], d, 'U+' + (0xC0 + k).toString(16));
    else assert.match(P.lists.fold[k], /[a-z.]/);
  }
  // Typing a password twice, also with something in between, adds next to nothing.
  for (const pw of DOUBLED) {
    const half = pw.slice(0, Math.floor(pw.length / 2)); const r = P.check(pw);
    assert.ok(r.log10 - P.check(half).log10 < 3 && r.level <= 1, pw + ' ' + r.log10);
    assert.equal(met(pw, 'pattern').ok, false, pw);
    assert.ok(r.found.some((f) => f.kind === 'repeat'), pw);
  }
  // Sayings, quotes and titles, with any capitals, spaces and symbols.
  for (const pw of KNOWN.concat(P.lists.phrases)) {
    const r = P.check(pw);
    assert.equal(r.level, 0, pw + ' ' + r.log10);
    assert.equal(met(pw, 'common').ok, false, pw);
  }
  assert.deepEqual(P.check('To Be, or Not to Be!').found.map((f) => f.shown), ['a well-known phrase ("To Be, or Not to Be")']);
  assert.equal(met('to be or not to be', 'common').detail, 'It is built on a phrase many people know.');
  assert.match(P.check('to be or not to be').reason, /familiar phrase/);
  // Such a phrase is still one when the text goes on.
  const on = P.check('mary had a little lamb its fleece was white as snow');
  assert.ok(on.level <= 2, 'level ' + on.level); assert.match(on.reason, /familiar phrase/); assert.equal(met('mary had a little lamb its fleece was white as snow', 'common').ok, false);
  assert.match(P.lessons.find((l) => l.id === 'phrase').text, /Avoid sayings, quotes and song lyrics\./);
  // A sentence of very short words is not random letters.
  assert.ok(P.check('my cat is on the mat').level <= 2);
  assert.ok(P.check('my cat likes warm sunny windows').level >= 3);
  for (const pw of COLUMNS) {
    assert.equal(P.check(pw).level, 0, pw);
    assert.equal(met(pw, 'pattern').ok, false, pw);
    assert.ok(P.check(pw).found.some((f) => f.kind === 'keyboard'), pw);
  }
  for (const pw of FOREIGN) assert.equal(P.check(pw).level, 0, pw + ' ' + P.check(pw).log10);
  assert.deepEqual(P.check(FOREIGN[0]).found.map((f) => f.kind), ['wordlike', 'year'], 'the whole name is one piece');
  // A name with a phone number or a birthday, and a number alone: ten choices for each digit.
  for (const pw of NUMBERED) assert.ok(P.check(pw).level <= 1, pw + ' ' + P.check(pw).log10);
  // Also as people write them, with signs or the month's name.
  for (const pw of WRITTEN) assert.ok(P.check(pw).level <= 2, pw + ' ' + P.check(pw).log10);
  for (const pw of NUMBERS) {
    assert.ok(P.check(pw).level <= 2, pw + ' ' + P.check(pw).log10);
    assert.match(P.check(pw).reason, /^This uses only numbers/, pw);
  }
  // The reason speaks of familiar words only when there are some.
  for (const pw of MOSTLY_NUMBERS) assert.match(P.check(pw).reason, /^This is mostly numbers/, pw);
  for (const pw of ['to be in a tub or a', 'we go to it at 5 or 6']) assert.match(P.check(pw).reason, /^Familiar words/, pw);
  // A surname whose letters seldom meet in other words is a name, not random letters.
  for (const pw of SURNAMES) assert.ok(P.check(pw).level <= 1, pw + ' ' + P.check(pw).log10);
  // Capitals on whole words, at the start of each word, on every other letter or anywhere.
  for (const pw of CAPITALS) assert.ok(P.check(pw).level <= 1, pw + ' ' + P.check(pw).log10);
});

test('the checklist judges the whole password: no tick against what anyone can see', () => {
  // Every password on the app's own list is said to be common; the plain patterns on it, also a pattern.
  for (const pw of P.lists.common) assert.equal(met(pw, 'common').ok, false, pw);
  for (const pw of ['123456', '12345678', '1234', '123123', '111111', '000000', '654321', 'abc', 'qwerty', 'qwertyuiop', 'asdfghjkl', '1qaz2wsx', 'aaaaaa', 'hello123', 'xyz', 'lmnop', 'abab']) assert.equal(met(pw, 'pattern').ok, false, pw);
  // Not a chance pattern inside a word.
  for (const pw of ['default', 'banana', 'peach-banana-ninja', 'dark-park-hot-robot', 'password', 'canoe-wanderer-velvet-onion-orbit']) assert.equal(met(pw, 'pattern').ok, true, pw);
  assert.ok(P.check('canoe-wanderer-velvet-onion-orbit').level >= 3, 'five random words, one with "er" twice');
  // A common password typed again and again is still that password.
  for (const pw of ['Password1!Password1!', 'letmein-letmein-letmein', 'letmein-letmein', 'password password password', 'Hockey!Hockey!Hockey!', 'qwerty qwerty qwerty']) {
    assert.equal(met(pw, 'common').ok, false, pw); assert.equal(met(pw, 'pattern').ok, false, pw);
    assert.equal(P.check(pw).level, 0, pw);
  }
  // What it says of a password that only has a common one in it.
  assert.equal(met('monkey', 'common').detail, 'It is one of the passwords people use most, so it is guessed first.');
  assert.match(P.check('monkey').tip, /five unrelated words/);
  assert.equal(met('chocolatecake', 'common').detail, 'It is built on one of the passwords people use most.');
  assert.match(P.check('chocolatecake').reason, /commonly used password/);
  const long = P.check('administratorX7#kQ9!mZ2&p');
  assert.ok(long.level < 3); assert.match(long.reason, /commonly used password/);
  assert.deepEqual(P.check('password12345!').found.map((f) => f.hidden), ['a very common password', 'a very common password'], '12345 is not a word or a name');
  assert.deepEqual(P.check('maple-qwerty-rocket').found.map((f) => f.hidden), ['a word or name', 'a very common password', 'a common word or name'], 'nor is qwerty');
});

test('a practical target with no compulsory character mix or time promises', () => {
  const five = P.examples.find(e => e.button === 'Five random words');
  assert.equal(five.text.split('-').length, 5);
  assert.ok(P.check(five.text).level >= 3);
  assert.match(P.lessons.find(l => l.id === 'manager').text, /16 characters/);
  assert.match(P.lessons.find(l => l.id === 'phrase').text, /five unrelated words/);
  assert.match(P.lessons.find(l => l.id === 'long').text, /AI.*limits attempts/);
  for (const text of ['Xk9#mPq2Lz', 'j8Tb5mRy!bjJ1rB', 'Moon!Kettle7-Grape-Socks'.repeat(2), 'ILoveMyFamily2026!', 'apple-rocket-window-river']) {
    assert.ok(P.check(text).level < 3, text);
  }
  assert.ok(P.check('xK9#mP2$vL7!qR4@nW8z').level >= 3);
  assert.equal(met('xK9#mP2$vL7!qR4@','length').ok, true);
  assert.equal(met('j8Tb5mRy!bjJ1rB','length').ok, false);
  assert.match(P.check('Fluffy2015!').reason, /year/);
  assert.match(P.check('ILoveMyFamily2026!').reason, /familiar phrase/);
  assert.match(P.check('apple-rocket-window-river').tip, /five unrelated words/);
  assert.ok(P.check('Ilovemygrandkids2024').level <= 1);
  assert.ok(P.check('maple-rocket-whisper-canyon').log10 < P.check('maple-rocket!whisper#canyon').log10);
  assert.match(P.lessons.find(l => l.id === 'unique').text, /stolen password/);
  for (const text of cases()) {
    const r = P.check(text);
    assert.ok(!('crack' in r || 'compare' in r));
    assert.doesNotMatch([r.reason, r.label, r.tip].join(' '), /instantly|\d+ (seconds?|minutes?|hours?|days?|years?)/i);
    if (r.level >= 3) assert.ok(r.checks.every(c => c.ok), text);
  }
});

test('the page, lessons and examples are plain words, and the page says nothing is kept', () => {
  assert.match(P.page.privacy, /^This app does not save or send what you type, and it is cleared when you leave this page\./);
  // A workplace's own logging can record more than this app does, so the page does not promise for it.
  assert.match(P.page.privacy, /On a work or school computer, try a password like yours, not the real one\.$/);
  assert.ok(P.lessons.length >= 5 && P.lessons.every((l) => l.id && l.title && l.text));
  assert.match(P.page.examplesNote, /examples are public. Never use one/);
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
