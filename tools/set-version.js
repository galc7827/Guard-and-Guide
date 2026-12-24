#!/usr/bin/env node
/*
 * Guard & Guide - one version number for both apps.
 *
 * The version lives in the VERSION file at the top of the repository. Both apps, their
 * installers and their check and update scripts all carry the same number, so an installer, an
 * installed app and a saved check can always be told apart by version.
 *
 *   node tools/set-version.js 1.7.0    set a new version everywhere (and in VERSION)
 *   node tools/set-version.js          write the version in VERSION everywhere again
 *   node tools/set-version.js --check  only check that every place has the version in VERSION
 *
 * The release date shown in each app's About is written too: the date of the version's heading in
 * CHANGELOG.md ("## 1.7.0 - 2026-12-20"), or today for a new version that has no notes yet. So is its
 * year, in the copyright line of the Mac installer (apps/mac/build-app.sh puts it in the Mac app).
 *
 * After a new version: add its notes at the top of CHANGELOG.md, rebuild the programs
 * (tools\qac-launcher\build.ps1, then tools\qac-installer\build.ps1 on Windows;
 * apps/mac/build-app.sh on a Mac) and run the tests (test/version.test.js checks all of this).
 * Versions are MAJOR.MINOR.PATCH.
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
  ['apps/install/Install Guard & Guide.app/Contents/Info.plist', /<key>CFBundleShortVersionString<\/key>\s*<string>([^<]*)<\/string>/],
  ['apps/install/Install Guard & Guide.app/Contents/Info.plist', /<key>CFBundleVersion<\/key>\s*<string>([^<]*)<\/string>/],
  ['tools/qac-installer/Installer.cs', /^\[assembly: AssemblyVersion\("([^"]*)"\)\]/m, four],
  ['tools/qac-installer/Installer.cs', /^\[assembly: AssemblyFileVersion\("([^"]*)"\)\]/m, four],
  ['tools/qac-launcher/QacLauncher.cs', /^\[assembly: AssemblyVersion\("([^"]*)"\)\]/m, four],
  ['tools/qac-launcher/QacLauncher.cs', /^\[assembly: AssemblyFileVersion\("([^"]*)"\)\]/m, four],
  ['tools/qac-launcher/QacLauncher.cs', /^\[assembly: AssemblyInformationalVersion\("([^"]*)"\)\]/m],
  ['README.md', /\*\*Install Guard and Guide ([0-9.]+)\.exe\*\*/],
  ['README.md', /\*\*Install Guard and Guide for Mac ([0-9.]+)\.zip\*\*/]
];

// Every place the release date is written (YYYY-MM-DD), or only its year, the same way.
const year = (d) => d.slice(0, 4);
const DATE_PLACES = [
  ['apps/install/Install Guard & Guide.app/Contents/Info.plist', /<string>Copyright \(c\) (\d{4}) Craft and Logic Studio\b/, year],
  ['apps/windows/QacCommon.ps1', /^\$script:QacReleaseDate = '([^']*)'$/m],
  ['apps/mac/src/Qac.h', /^#define QAC_RELEASE_DATE @"([^"]*)"/m],
  ['tools/qac-installer/Installer.cs', /^\[assembly: AssemblyCopyright\("Copyright \(c\) (\d{4}) /m, year],
  ['tools/qac-launcher/QacLauncher.cs', /^\[assembly: AssemblyCopyright\("Copyright \(c\) (\d{4}) /m, year]
];
const ISO = /^\d{4}-\d{2}-\d{2}$/;

// The date of the version's heading in CHANGELOG.md, or null when it has none yet.
function changelogDate(version) {
  const text = fs.readFileSync(path.join(ROOT, 'CHANGELOG.md'), 'utf8');
  const esc = version.replace(/\./g, '\\.');
  const m = text.match(new RegExp('^## ' + esc + ' - (\\d{4}-\\d{2}-\\d{2})\\s*$', 'm'));
  return m ? m[1] : null;
}

// Today on this computer, as YYYY-MM-DD.
function today() {
  const d = new Date();
  return d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' + String(d.getDate()).padStart(2, '0');
}

function readVersion() {
  const v = fs.readFileSync(path.join(ROOT, 'VERSION'), 'utf8').trim();
  if (!SEMVER.test(v)) throw new Error('VERSION must be MAJOR.MINOR.PATCH, such as 1.6.0 (it is "' + v + '").');
  return v;
}

// [{ file, want, found }] for every place.
function survey(version, date) {
  const places = PLACES.map((p) => [p[0], p[1], p[2], version]);
  if (date) for (const [file, re, form] of DATE_PLACES) places.push([file, re, form, date]);
  return places.map(([file, re, form, value]) => {
    const text = fs.readFileSync(path.join(ROOT, file), 'utf8');
    const all = text.match(new RegExp(re.source, re.flags.replace('g', '') + 'g')) || [];
    if (all.length !== 1) throw new Error(file + ': the version should be written once (' + re + '), found ' + all.length + '.');
    return { file, re, want: (form || String)(value), found: text.match(re)[1] };
  });
}

function write(version, date) {
  const changed = [];
  survey(version, date).forEach((p) => {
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
    const off = survey(v, changelogDate(v)).filter((p) => p.found !== p.want);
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
  // The release date: the version's CHANGELOG.md heading; a new version without notes yet: today
  // (rewrite it, with the notes, by running this again).
  const date = changelogDate(v) || (args[0] ? today() : null);
  if (date && !ISO.test(date)) { console.error('CHANGELOG.md: the date of ' + v + ' must be YYYY-MM-DD.'); return 2; }
  const changed = write(v, date);
  console.log('Version ' + v + (changed.length ? ': updated ' + Array.from(new Set(changed)).join(', ') : ': every place already had it') + '.');
  console.log('Next: notes in CHANGELOG.md, rebuild the programs, run the tests.');
  return 0;
}

if (require.main === module) process.exitCode = main(process.argv.slice(2));
module.exports = { readVersion, survey, changelogDate, PLACES, DATE_PLACES, SEMVER };
