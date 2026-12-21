'use strict';
// Part 4 of 4 of test/collectors.test.js under npm test (tools/test-split.js); run alone it does nothing.
if (process.env.QAC_TEST_SPLIT) {
  global.__qacTestPart = 4;
  require('./collectors.test.js');
}
