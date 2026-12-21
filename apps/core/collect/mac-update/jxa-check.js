// Guard & Guide for Mac: prints "ok" when JavaScript for Automation can start on this Mac
// (osascript -l JavaScript jxa-check.js). Some of the Mac side uses it. On some older macOS
// versions it loads Apple's part for iPhones and iPads (MobileDevice), and a copy of that part
// made for a newer macOS stops it from loading at all; the scripts then say so plainly and use
// the app's own JavaScript engine instead. Also runs under node (the tests).
if (typeof process !== 'undefined' && process.versions && process.versions.node) process.stdout.write('ok\n');
function run() { return 'ok'; }
