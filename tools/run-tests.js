'use strict';
// npm test: runs node --test on test/*.test.js with the slow files split into parts that run at
// the same time (tools/test-split.js), slowest first so they do not finish last. Any arguments are
// passed on to node --test (for example --test-name-pattern); file names among them replace the
// list, still split.
// Node runs one file fewer than there are processor cores at once; QAC_TEST_JOBS=<n> (or
// --test-concurrency) runs fewer, for a PC that is busy with other work. (Needs Node 20.10 or later.)
const fs = require('fs');
const path = require('path');
const { spawnSync } = require('child_process');

const ROOT = path.join(__dirname, '..');
// Slowest first (seconds in a full run on the build PC, roughly); the rest follow by name.
const SLOW = ['qac-install', 'collectors', 'update', 'qac-windows', 'update-mac', 'qac-model', 'qac-mac', 'qac-lessons-windows'];
const args = process.argv.slice(2);
const named = args.filter((a) => /\.test\.js$/.test(a));
const options = args.filter((a) => !/\.test\.js$/.test(a));
let files = named.length ? named.map((f) => path.resolve(f)) : fs.readdirSync(path.join(ROOT, 'test'))
  .filter((f) => f.endsWith('.test.js')).map((f) => path.join(ROOT, 'test', f));
// A named file brings its parts with it.
if (named.length) {
  for (const f of named) {
    const base = path.basename(f, '.test.js');
    for (const p of fs.readdirSync(path.dirname(path.resolve(f)))) {
      if (p.startsWith(base + '.part') && p.endsWith('.test.js')) files.push(path.join(path.dirname(path.resolve(f)), p));
    }
  }
}
const rank = (f) => { const i = SLOW.indexOf(path.basename(f).replace(/(\.part\d+)?\.test\.js$/, '')); return i < 0 ? SLOW.length : i; };
files = Array.from(new Set(files)).sort((a, b) => rank(a) - rank(b) || a.localeCompare(b));
const jobs = Number(process.env.QAC_TEST_JOBS) || 0;
const [major, minor] = process.versions.node.split('.').map(Number);
const hasConcurrency = major > 20 || (major === 20 && minor >= 10);
if (jobs && hasConcurrency && !options.some((o) => o.startsWith('--test-concurrency'))) options.unshift('--test-concurrency=' + jobs);
const r = spawnSync(process.execPath, ['--test'].concat(options, files), {
  stdio: 'inherit', cwd: ROOT, env: Object.assign({}, process.env, { QAC_TEST_SPLIT: '1' }),
});
process.exit(r.status === null ? 1 : r.status);
