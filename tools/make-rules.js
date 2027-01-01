#!/usr/bin/env node
// Writes apps/core/collect/rules.json: the program patterns from apps/core/app/kb.js that the
// update scripts need (junk, remote-control, outdated and questionable programs, and the last
// browser version each system gets), so the PowerShell and Mac scripts suggest the same programs
// as the QAC apps. Run it after changing those lists; a test fails while the file is out of date.
'use strict';
const fs = require('fs');
const path = require('path');
const KB = require('../apps/core/app/kb.js');

function rules() {
  return {
    note: 'Generated from apps/core/app/kb.js by tools/make-rules.js. Do not edit by hand.',
    pups: KB.pups.map((d) => ({ name: d[0], re: d[1] })),
    remoteTools: KB.remoteTools.map((d) => ({ name: d[0], re: d[1] })),
    oldSoftware: KB.oldSoftware.map((d) => Object.assign({ name: d.name, re: d.re, platform: d.platform || null, minVersion: d.minVersion || null, update: !!d.update, why: d.why }, d.fromVersion ? { fromVersion: d.fromVersion } : {})),
    appFlags: KB.appFlags.map((d) => ({ label: d[0], re: d[1], verdict: d[2], why: d[3] })),
    // Microsoft's one-time tools for moving to another Windows: never offered an update.
    upgradeTools: KB.upgradeTools,
    // The last browser version each system gets (the update page offers no newer one there).
    browserLimits: KB.browserLimits,
    chromiumBrowsers: KB.chromiumBrowsers
  };
}
const text = () => JSON.stringify(rules(), null, 1) + '\n';

if (require.main === module) {
  fs.writeFileSync(path.join(__dirname, '..', 'apps', 'core', 'collect', 'rules.json'), text());
  console.log('Wrote apps/core/collect/rules.json');
}
module.exports = { rules, text };
