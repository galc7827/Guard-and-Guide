'use strict';
// No contact in either QAC app (2.6.3, docs/DESIGN.md "No contact in the app"): the "Need a hand?"
// card and Settings > "Who to ask for help" are gone, so an app passed from person to person never
// spreads anyone's name, phone or email. Each app's own tests check its installer deletes an old
// "QAC helper.json".
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');

const ROOT = path.join(__dirname, '..');
const DESIGN = fs.readFileSync(path.join(ROOT, 'docs', 'DESIGN.md'), 'utf8').replace(/\r\n/g, '\n');

// Every source file of both apps and their installers (not the built programs).
function sources() {
  const out = [];
  const walk = (d) => {
    for (const e of fs.readdirSync(path.join(ROOT, d), { withFileTypes: true })) {
      const p = d + '/' + e.name;
      if (e.isDirectory()) { if (e.name !== 'bin' && !e.name.endsWith('.app')) walk(p); }
      else if (/\.(ps1|m|h|sh|js|cs|json|plist)$/i.test(e.name)) out.push(p);
    }
  };
  for (const d of ['apps/windows', 'apps/mac/src', 'apps/mac', 'apps/install', 'apps/core', 'apps/shared', 'tools/qac-installer']) {
    if (fs.existsSync(path.join(ROOT, d))) walk(d);
  }
  return [...new Set(out)];
}

test('docs/DESIGN.md says the apps show no contact, and that installing deletes an old "QAC helper.json"', () => {
  const flat = DESIGN.replace(/\n\s*/g, ' ');
  assert.ok(flat.includes('**No contact in the app.**'));
  assert.ok(flat.includes('Installing over an older version deletes the `QAC helper.json`'));
  assert.ok(!/Who to ask for help", a card/.test(flat), 'no Settings card described');
});

test('neither app shows "Need a hand?" or "Who to ask for help", nor asks for a phone or email', () => {
  const files = sources();
  assert.ok(files.length > 20, 'the sources were found');
  for (const f of files) {
    const s = fs.readFileSync(path.join(ROOT, f), 'utf8');
    assert.doesNotMatch(s, /need a hand/i, f + ' still has "Need a hand"');
    assert.doesNotMatch(s, /Who to ask for help/i, f + ' still has "Who to ask for help"');
    assert.doesNotMatch(s, /"Phone or email"|'Phone or email'|Text="Phone or email"/, f + ' still asks for a phone or email');
  }
});

test('"QAC helper.json" is named only by the installers and uninstallers, to delete it', () => {
  for (const f of sources()) {
    const s = fs.readFileSync(path.join(ROOT, f), 'utf8');
    if (!/QAC helper\.json/.test(s)) continue;
    assert.match(f, /^apps\/install\//, f + ' names the helper file: only the installers may, to delete it');
  }
});

test('the Settings footer suits anyone who shares the app: it names no street or neighbourhood', () => {
  const win = fs.readFileSync(path.join(ROOT, 'apps/windows/QacWindow.xaml.ps1'), 'utf8');
  const mac = fs.readFileSync(path.join(ROOT, 'apps/mac/src/QacPages.m'), 'utf8');
  assert.ok(win.includes('Text="Made to help keep your computer safe and up to date"'));
  assert.ok(mac.includes('@"Made to help keep your Mac safe and up to date"'));
  for (const [n, s] of [['Windows', win], ['Mac', mac]]) {
    const shown = s.replace(/<!--[\s\S]*?-->/g, '').replace(/\/\/.*$/gm, '');
    assert.doesNotMatch(shown, /\b(Circle|Crescent|Street|Avenue|Road|Boulevard|Court)\b|neighbou?rs?\b/, n + ' shows a street name');
  }
});

// About (docs/DESIGN.md): a button at the end of Settings' footer, the same words in both apps, and
// no email, phone or web address in it.
const ABOUT = {
  Windows: { files: ['apps/windows/QacWindow.xaml.ps1', 'apps/windows/QacApp.ps1', 'apps/windows/QacPages.ps1'], words: ['Guard & Guide for Windows', 'Checks this computer, helps keep it up to date, and teaches how to stay safe online.', 'Your checks stay on this computer. They are never sent anywhere.', 'Free and open source, under the MIT License.', 'Craft and Logic Studio'] },
  Mac: { files: ['apps/mac/src/QacPages.m', 'apps/mac/src/QacMain.m'], words: ['Guard & Guide for Mac', 'Checks this Mac, helps keep it up to date, and teaches how to stay safe online.', 'Your checks stay on this Mac. They are never sent anywhere.', 'Free and open source, under the MIT License.', 'Craft and Logic Studio'] },
};
test('About: docs/DESIGN.md gives its words', () => {
  const flat = DESIGN.replace(/\n\s*/g, ' ');
  assert.ok(flat.includes('**About.**'));
  for (const a of Object.values(ABOUT)) for (const w of a.words) assert.ok(flat.includes('"' + w + '"'), 'DESIGN.md says: ' + w);
});
for (const [name, a] of Object.entries(ABOUT)) {
  test(name + ': About says the words of docs/DESIGN.md, with a Close button', () => {
    const text = a.files.filter((f) => fs.existsSync(path.join(ROOT, f))).map((f) => fs.readFileSync(path.join(ROOT, f), 'utf8')).join('\n');
    for (const w of a.words.slice(1)) assert.ok(text.includes(w), name + ' is missing: ' + w);
    assert.match(text, /About/);
    assert.match(text, /Close/);
  });
}
