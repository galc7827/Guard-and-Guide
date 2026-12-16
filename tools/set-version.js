#!/usr/bin/env node
/*
 * Computer Check-Up Kit - one version number for everything on the stick.
 *
 * The version lives in the VERSION file at the top of the repository. Both QAC apps, their
 * installers, the check-up tools and the Start Check-Up program all carry the same number, so a
 * stick, an installed app and a saved check-up can always be told apart by version.
 *
 *   node tools/set-version.js 1.7.0    set a new version everywhere (and in VERSION)
 *   node tools/set-version.js          write the version in VERSION everywhere again
 *   node tools/set-version.js --check  only check that every place has the version in VERSION
 *
 * After a new version: add its notes at the top of CHANGELOG.md, rebuild the programs
 * (tools\launcher\build.ps1, tools\qac-installer\build.ps1, tools\qac-launcher\build.ps1 on
 * Windows; apps/mac/build-app.sh on the build Mac) and run the tests (test/version.test.js checks
 * all of this). Versions are MAJOR.MINOR.PATCH: see "Versions and updates" in README.md.
 * Pure ASCII; keeps each file's line endings.
 */
'use strict';
const fs = require('fs');
const path = require('path');

const ROOT = path.join(__dirname, '..');
const SEMVER = /^(0|[1-9]\d{0,3})\.(0|[1-9]\d{0,3})\.(0|[1-9]\d{0,3})$/;

// Every place the version is written: [file, pattern with the version as its one group, how the
// version is written there]. Each pattern must be found exactly once.
const four = (v) => v + '.0';
const PLACES = [
  ['package.json', /^  "version": "([^"]*)",$/m],
  ['apps/core/collect/Assess-Windows.ps1', /^\$CollectorVersion = '([^']*)'$/m],
  ['apps/core/collect/assess-mac.sh', /^QAC_CORE_VERSION="([^"]*)"$/m],
  ['apps/windows/QacCommon.ps1', /^\$script:QacVersion = '([^']*)'$/m],
  ['apps/install/QacInstallCommon.ps1', /^\$script:QacVersion = '([^']*)'$/m],
  ['apps/install/install-qac-mac.sh', /^VERSION="([^"]*)"$/m],
  ['apps/mac/build-app.sh', /^VERSION="([^"]*)"$/m],
  ['apps/mac/src/Qac.h', /^#define QAC_VERSION @"([^"]*)"/m],
  ['apps/install/Install QAC Mac Guardian.app/Contents/Info.plist', /<key>CFBundleShortVersionString<\/key>\s*<string>([^<]*)<\/string>/],
  ['apps/install/Install QAC Mac Guardian.app/Contents/Info.plist', /<key>CFBundleVersion<\/key>\s*<string>([^<]*)<\/string>/],
  ['tools/launcher/Launcher.cs', /^\[assembly: AssemblyVersion\("([^"]*)"\)\]/m, four],
  ['tools/launcher/Launcher.cs', /^\[assembly: AssemblyFileVersion\("([^"]*)"\)\]/m, four],
  ['tools/qac-installer/Installer.cs', /^\[assembly: AssemblyVersion\("([^"]*)"\)\]/m, four],
  ['tools/qac-installer/Installer.cs', /^\[assembly: AssemblyFileVersion\("([^"]*)"\)\]/m, four],
  ['tools/qac-launcher/QacLauncher.cs', /^\[assembly: AssemblyVersion\("([^"]*)"\)\]/m, four],
  ['tools/qac-launcher/QacLauncher.cs', /^\[assembly: AssemblyFileVersion\("([^"]*)"\)\]/m, four],
  ['tools/qac-launcher/QacLauncher.cs', /^\[assembly: AssemblyInformationalVersion\("([^"]*)"\)\]/m]
];

function readVersion() {
  const v = fs.readFileSync(path.join(ROOT, 'VERSION'), 'utf8').trim();
  if (!SEMVER.test(v)) throw new Error('VERSION must be MAJOR.MINOR.PATCH, such as 1.6.0 (it is "' + v + '").');
  return v;
}

// [{ file, want, found }] for every place.
function survey(version) {
  return PLACES.map(([file, re, form]) => {
    const text = fs.readFileSync(path.join(ROOT, file), 'utf8');
    const all = text.match(new RegExp(re.source, re.flags.replace('g', '') + 'g')) || [];
    if (all.length !== 1) throw new Error(file + ': the version should be written once (' + re + '), found ' + all.length + '.');
    return { file, re, want: (form || String)(version), found: text.match(re)[1] };
  });
}

function write(version) {
  const changed = [];
  survey(version).forEach((p) => {
    if (p.found === p.want) return;
    const f = path.join(ROOT, p.file);
    const text = fs.readFileSync(f, 'utf8');
    const m = text.match(p.re);
    const at = m.index + m[0].indexOf(m[1]);
    fs.writeFileSync(f, text.slice(0, at) + p.want + text.slice(at + m[1].length));
    changed.push(p.file);
  });
  return changed;
}

function main(args) {
  if (args[0] === '--check') {
    const v = readVersion();
    const off = survey(v).filter((p) => p.found !== p.want);
    off.forEach((p) => console.error(p.file + ' has ' + p.found + ', not ' + p.want));
    if (off.length) { console.error('Run: node tools/set-version.js'); return 1; }
    console.log('Every place has version ' + v + '.');
    return 0;
  }
  let v;
  if (args[0]) {
    if (!SEMVER.test(args[0])) { console.error('Give the version as MAJOR.MINOR.PATCH, such as 1.7.0.'); return 2; }
    v = args[0];
    fs.writeFileSync(path.join(ROOT, 'VERSION'), v + '\n');
  } else v = readVersion();
  const changed = write(v);
  console.log('Version ' + v + (changed.length ? ': updated ' + Array.from(new Set(changed)).join(', ') : ': every place already had it') + '.');
  console.log('Next: notes in CHANGELOG.md, rebuild the programs, run the tests.');
  return 0;
}

if (require.main === module) process.exitCode = main(process.argv.slice(2));
module.exports = { readVersion, survey, PLACES, SEMVER };
