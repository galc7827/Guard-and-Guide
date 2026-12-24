'use strict';
// Writes apps/shared/kb.json from apps/core/app/kb.js: the rules the QAC apps' report model reads on the
// Windows side (apps/windows/QacEngine.ps1). Regular expressions are kept as { re, flags } so
// they survive JSON. A test (test/qac-model.test.js) checks the file is current.
//   node tools/export-kb.js          write it
//   node tools/export-kb.js --check  exit 1 if it is out of date
const fs = require('fs');
const path = require('path');
const KB = require('../apps/core/app/kb.js');

function plain(v) {
  if (v instanceof RegExp) return { re: v.source, flags: v.flags };
  if (Array.isArray(v)) return v.map(plain);
  if (v && typeof v === 'object') { const o = {}; Object.keys(v).forEach((k) => { o[k] = plain(v[k]); }); return o; }
  return v;
}
const file = path.join(__dirname, '..', 'apps', 'shared', 'kb.json');
const text = JSON.stringify(plain(KB), null, 1).replace(/\r?\n/g, '\n') + '\n';
if (process.argv.includes('--check')) {
  const have = fs.existsSync(file) ? fs.readFileSync(file, 'utf8').replace(/\r\n/g, '\n') : '';
  if (have !== text) { console.error('apps/shared/kb.json is out of date: run node tools/export-kb.js'); process.exit(1); }
} else {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, text);
}
module.exports = { plain, text };
