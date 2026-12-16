'use strict';
// Writes qac/shared/password.json from app/password.js: the word lists the Windows password
// checker (qac/windows/QacPassword.ps1) reads. A test (test/password.test.js) checks it is current.
//   node tools/export-password.js          write it
//   node tools/export-password.js --check  exit 1 if it is out of date
const fs = require('fs');
const path = require('path');
const P = require('../app/password.js');

const file = path.join(__dirname, '..', 'qac', 'shared', 'password.json');
const text = JSON.stringify(P.lists) + '\n';
if (process.argv.includes('--check')) {
  const have = fs.existsSync(file) ? fs.readFileSync(file, 'utf8').replace(/\r\n/g, '\n') : '';
  if (have !== text) { console.error('qac/shared/password.json is out of date: run node tools/export-password.js'); process.exit(1); }
} else {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, text);
}
module.exports = { text };
