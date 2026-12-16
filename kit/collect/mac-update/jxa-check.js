// Computer Check-Up Kit: prints "ok" when JavaScript for Automation can start on this Mac
// (osascript -l JavaScript jxa-check.js). Most of the Mac side uses it. On some older macOS
// versions it loads Apple's part for iPhones and iPads (MobileDevice), and a copy of that part
// made for a newer macOS stops it from loading at all; assess-mac.sh and update-mac.sh then say
// so plainly, and the check-up window opens through start-window.applescript instead. Also
// runs under node (the tests).
if (typeof process !== 'undefined' && process.versions && process.versions.node) process.stdout.write('ok\n');
function run() { return 'ok'; }
