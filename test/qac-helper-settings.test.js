'use strict';
// Settings > "Who to ask for help" in both QAC apps (qac/DESIGN.md, "Need a hand?"): both say the
// same words. Each app's own tests check how the card saves, removes and is drawn.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');

const ROOT = path.join(__dirname, '..');
const DESIGN = fs.readFileSync(path.join(ROOT, 'qac', 'DESIGN.md'), 'utf8').replace(/\r\n/g, '\n');

const WORDS = [
  'Who to ask for help',
  'Shown at the bottom of the sidebar under "Need a hand?", so people know who to call or email. Whoever looks after this computer can change it here.',
  'Name', 'Phone or email', 'Save', 'Remove',
  'Saved. The sidebar now shows it.',
  'Removed. The sidebar no longer shows anyone to ask.',
  'Fill in both the name and the phone or email.',
  'It could not be saved. Please try again.',
];

// A source's text with its string pieces joined (PowerShell '' and 'a' + 'b'; XAML &quot;;
// Objective-C "a" "b" and \").
const norm = (s) => s.replace(/'\s*\+\s*(?:\r?\n\s*)?'/g, '').replace(/''/g, "'").replace(/&quot;/g, '"')
  .replace(/"\s*(?:\r?\n\s*)?@?"/g, '').replace(/\\"/g, '"');

test('qac/DESIGN.md gives the words of Settings > Who to ask for help', () => {
  const flat = DESIGN.replace(/\n\s*/g, ' ');
  for (const w of WORDS) assert.ok(flat.includes(w), 'DESIGN.md says: ' + w);
});

const SOURCES = {
  Windows: ['qac/windows/QacWindow.xaml.ps1', 'qac/windows/QacApp.ps1', 'qac/windows/QacCommon.ps1'],
  Mac: ['qac/mac/src/QacPages.m', 'qac/mac/src/QacMain.m', 'qac/mac/src/QacModel.m'],
};
test('the Settings footer suits any technician: it names no street or neighbourhood', () => {
  const win = fs.readFileSync(path.join(ROOT, 'qac/windows/QacWindow.xaml.ps1'), 'utf8');
  const mac = fs.readFileSync(path.join(ROOT, 'qac/mac/src/QacPages.m'), 'utf8');
  assert.ok(win.includes('Text="Made to help keep your computer safe and up to date"'));
  assert.ok(mac.includes('@"Made to help keep your Mac safe and up to date"'));
  for (const [n, s] of [['Windows', win], ['Mac', mac]]) {
    const shown = s.replace(/<!--[\s\S]*?-->/g, '').replace(/\/\/.*$/gm, '');
    assert.doesNotMatch(shown, /\b(Circle|Crescent|Street|Avenue|Road|Boulevard|Court)\b|neighbou?rs?\b/, n + ' shows a street name');
  }
});

for (const [name, files] of Object.entries(SOURCES)) {
  test(name + ': Settings > Who to ask for help says the words of qac/DESIGN.md', () => {
    const text = norm(files.map((f) => fs.readFileSync(path.join(ROOT, f), 'utf8')).join('\n'));
    for (const w of WORDS) assert.ok(text.includes(w), name + ' is missing: ' + w);
  });
}
