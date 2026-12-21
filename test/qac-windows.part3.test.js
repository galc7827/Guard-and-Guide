'use strict';
// Part 3 of 3 of test/qac-windows.test.js under npm test (tools/test-split.js); run alone it does nothing.
if (process.env.QAC_TEST_SPLIT) {
  global.__qacTestPart = 3;
  require('./qac-windows.test.js');
}
