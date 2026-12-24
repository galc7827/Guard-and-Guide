'use strict';
// Shares a slow test file's tests out over several files, which node --test runs at the same time
// (one process each). Under npm test (tools/run-tests.js sets QAC_TEST_SPLIT), test/<name>.test.js
// runs part 1 and test/<name>.part<k>.test.js runs part k: each takes every n-th test, in the order
// the file declares them. Run on its own (node --test test/<name>.test.js), the file runs all its
// tests and its part files run none, so a single file is still checked whole.
//   const test = require('../tools/test-split.js')(3);   // in place of require('node:test')
const nodeTest = require('node:test');

module.exports = function split(parts) {
  const on = !!process.env.QAC_TEST_SPLIT && parts > 1;
  const part = global.__qacTestPart || 1;
  let index = 0;
  const take = () => { const i = index++; return !on || i % parts === part - 1; };
  const wrap = (fn) => function () { return take() ? fn.apply(this, arguments) : undefined; };
  const test = wrap(nodeTest.test);
  for (const k of ['skip', 'todo', 'only']) test[k] = wrap(nodeTest.test[k]);
  for (const k of ['before', 'after', 'beforeEach', 'afterEach', 'describe', 'it', 'suite', 'mock', 'snapshot']) {
    if (k in nodeTest) test[k] = nodeTest[k];
  }
  test.test = test;
  return test;
};
