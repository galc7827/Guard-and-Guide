'use strict';
// Part 3 of 4 of test/collectors.test.js under npm test (tools/test-split.js); run alone it does nothing.
if (process.env.QAC_TEST_SPLIT) {
  global.__qacTestPart = 3;
  require('./collectors.test.js');
}
