'use strict';
// The repository is public: nothing in it may name a real person, a real computer or a private
// place. These checks run over every file git tracks or would add (not the ignored ones), built
// programs included: their readable text (ASCII and UTF-16) is searched too.
// Real names and places cannot be written here (this file is public too), so they are kept in a
// file outside the repository, one per line: QAC_PRIVACY_WORDS, or ~/.qac-privacy-words.txt.
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync } = require('child_process');

const ROOT = path.join(__dirname, '..');
const tracked = () => execFileSync('git', ['ls-files', '-z'], { cwd: ROOT, encoding: 'utf8', maxBuffer: 64 << 20 }).split('\0').filter(Boolean);
// Tracked, plus new files not yet added (so a check passes before the commit, not only after).
const publicFiles = () => [...new Set(execFileSync('git', ['ls-files', '-z', '--cached', '--others', '--exclude-standard'], { cwd: ROOT, encoding: 'utf8', maxBuffer: 64 << 20 }).split('\0').filter(Boolean))]
  .filter((f) => fs.existsSync(path.join(ROOT, f)) && fs.statSync(path.join(ROOT, f)).isFile());
const TEXT = /\.(js|json|md|txt|ps1|psm1|sh|m|h|cs|xml|plist|html|css|yml|yaml|manifest|sha256|py)$/i;
const readText = (f) => { try { return fs.readFileSync(path.join(ROOT, f), 'utf8'); } catch (e) { return ''; } };
// What a reader could find in the file: its text, or for a program or picture its bytes read as
// ASCII and as UTF-16 (how Windows programs keep their strings).
const readAll = (f) => {
  if (TEXT.test(f)) return readText(f);
  try {
    const b = fs.readFileSync(path.join(ROOT, f));
    if (b.length > 64 << 20) return '';
    // Whole 2-byte units only: a last odd byte is no UTF-16 character, and Node 24.18 corrupts its
    // own memory (and dies) decoding an odd-length view that starts at an odd byte.
    const u16 = (x) => Buffer.from(x.subarray(0, x.length - (x.length % 2))).toString('utf16le');
    return b.toString('latin1') + '\n' + u16(b) + '\n' + u16(b.subarray(1));
  } catch (e) { return ''; }
};
const privateWords = () => {
  const file = process.env.QAC_PRIVACY_WORDS || path.join(os.homedir(), '.qac-privacy-words.txt');
  try { return fs.readFileSync(file, 'utf8').split(/\r?\n/).map((l) => l.trim()).filter((l) => l.length >= 4 && !l.startsWith('#')); } catch (e) { return null; }
};

test('privacy: no real checks, helper contact or built installer folder is tracked', () => {
  const files = publicFiles();
  for (const f of files) {
    assert.ok(!/(^|\/)(QAC helper|contact)\.json$/i.test(f), 'who to ask for help is never in git: ' + f);
    assert.ok(!/^Release\//i.test(f), 'no built installer folder: ' + f);
    assert.ok(!/(^|\/)\.claude\//.test(f) && !/(^|\/)\.env$/.test(f), 'no local tool settings: ' + f);
  }
});

test('privacy: email addresses are only made-up ones (example.com/org) or software ids', () => {
  // refunds@cra-secure-portal.com: the made-up scam sender in a Scam safety lesson picture (no
  // such domain is in use).
  const allowed = /@(example\.(com|org)|mozilla\.org)$|^noreply@anthropic\.com$|^refunds@cra-secure-portal\.com$/i;
  // Text and programs: in pictures, random bytes can look like an address.
  const program = (x) => /\.(exe|dll)$/i.test(x) || /\.app\/Contents\/MacOS\//.test(x);
  for (const f of publicFiles().filter((x) => TEXT.test(x) || program(x))) {
    for (const m of readAll(f).matchAll(/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/g)) {
      assert.ok(allowed.test(m[0]), f + ' has a real-looking email address');
    }
  }
});

test('privacy: nothing names this computer, its user or their home folder', (t) => {
  if (process.env.CI) return t.skip('only meaningful on a developer computer');
  const user = os.userInfo().username;
  const words = [user, os.hostname(), os.homedir()].filter((w) => w && w.length >= 4 && !/^(user|admin|administrator|root|runner|test|pat)$/i.test(w));
  for (const f of publicFiles()) {
    const s = readAll(f).toLowerCase();
    for (const w of words) assert.ok(!s.includes(w.toLowerCase()), f + ' names this computer or its user');
  }
});

// A release signature names the person it was issued to (Windows Artifact Signing, Apple Developer
// ID), so signed programs go only into releases (tools/qac-build/release-windows.ps1 and
// release-mac.ps1 build them in temporary folders), never into git.
test('privacy: no tracked program carries a release signature', () => {
  for (const f of publicFiles()) {
    assert.ok(!/(^|\/)Install QAC[^/]*\.zip$/i.test(f), f + ' is a release zip: release-mac.ps1 puts it in Release, which git ignores');
    const b = fs.readFileSync(path.join(ROOT, f));
    // Every Windows program, whatever its name: it starts with MZ and says where its PE header is.
    const pe = b.length > 0x40 && b.readUInt16LE(0) === 0x5a4d ? b.readUInt32LE(0x3c) : -1;
    if (pe > 0 && pe + 24 + 112 + 40 <= b.length && b.toString('latin1', pe, pe + 4) === 'PE\0\0') {
      const opt = pe + 24;
      const dirs = opt + (b.readUInt16LE(opt) === 0x20b ? 112 : 96);
      assert.equal(b.readUInt32LE(dirs + 4 * 8 + 4), 0, f + ' is signed: build releases with tools/qac-build/release-windows.ps1, not in the repository');
    }
    const macho = b.length > 4 && [0xfeedfacf, 0xcffaedfe, 0xcafebabe, 0xbebafeca].includes(b.readUInt32BE(0));
    if (macho) assert.ok(!b.includes('Developer ID'), f + ' is signed with a Developer ID: build releases with tools/qac-build/release-mac.ps1');
  }
});

test('privacy: no file names a word from the private list (names, streets, private projects)', (t) => {
  const words = privateWords();
  if (!words) return t.skip('no private word list on this computer');
  assert.ok(words.length, 'the private word list is empty');
  // A name with dashes (a repository's) is also found written with spaces or run together.
  // "ColinG" is the name the app's maker goes by, shown on purpose (in the app, its About and on the
  // website): only that exact word is allowed.
  const forms = (w) => [...new Set([w, w.replace(/-/g, ' '), w.replace(/-/g, '')].map((x) => x.toLowerCase()))].filter((x) => x.length >= 4);
  for (const f of publicFiles()) {
    const s = readAll(f).replace(/(?<![A-Za-z])ColinG(?![A-Za-z])/g, '').toLowerCase();
    for (const w of words) assert.ok(!forms(w).some((x) => s.includes(x)), f + ' has a word from the private list (line ' + (words.indexOf(w) + 1) + ')');
  }
});
