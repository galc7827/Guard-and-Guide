'use strict';
// The website's latest released version: writes the version, its date and the download links into the
// page, from the newest published release on GitHub (never a draft or a pre-release). Run it after
// a release is published:
//   node tools/site-version.js <folder of the website>
// It changes index.html only, and only when the release has both installers and the page has every
// place it fills in:
//   <span data-release="version">, <time data-release="date" datetime="...">, the links to the
//   release, and data-file="v.../<installer>" on the two download buttons. The buttons link to the
//   release and site.js puts in the file for a real visitor: bots follow every link they can read,
//   and each download by a bot counts.
const fs = require('fs');
const path = require('path');

const REPO = 'galc7827/Guard-and-Guide';
const LINK = 'https://github.com/' + REPO + '/releases/';
const names = (v) => ({ windows: 'Install.Guard.and.Guide.' + v + '.exe', mac: 'Install.Guard.and.Guide.for.Mac.' + v + '.zip' });

// The page with the version and date of RELEASE (what GitHub says about it) in every place.
function setRelease(html, release) {
  const m = /^v(\d+\.\d+\.\d+)$/.exec(release.tag_name || '');
  if (!m || release.draft || release.prerelease) throw new Error('Not a published version: ' + release.tag_name);
  const v = m[1], files = (release.assets || []).map((a) => a.name);
  for (const n of Object.values(names(v))) if (!files.includes(n)) throw new Error('The release has no ' + n);
  const at = new Date(release.published_at);
  if (isNaN(at)) throw new Error('The release has no date');
  // The day in the Eastern time zone, not in UTC.
  const zone = { timeZone: 'America/New_York' };
  const day = at.toLocaleDateString('en-CA', zone);
  const words = at.toLocaleDateString('en-US', Object.assign({ year: 'numeric', month: 'long', day: 'numeric' }, zone));
  const fill = (what, re, to) => { let n = 0; html = html.replace(re, (...a) => { n++; return to(...a); }); if (!n) throw new Error('The page has no place for ' + what); };
  fill('the version', /(<span data-release="version">)[^<]*(<\/span>)/g, (all, a, b) => a + v + b);
  fill('the date', /<time data-release="date"[^>]*>[^<]*<\/time>/g, () => '<time data-release="date" datetime="' + day + '">' + words + '</time>');
  const old = LINK.replace(/[.]/g, '\\.');
  if (html.includes(LINK + 'download/')) throw new Error('The page links straight to an installer, so bots would download it');
  fill('the Windows installer', /data-file="v[\d.]+\/Install\.Guard\.and\.Guide\.[\d.]+\.exe"/g, () => 'data-file="v' + v + '/' + names(v).windows + '"');
  fill('the Mac installer', /data-file="v[\d.]+\/Install\.Guard\.and\.Guide\.for\.Mac\.[\d.]+\.zip"/g, () => 'data-file="v' + v + '/' + names(v).mac + '"');
  fill('the release', new RegExp(old + 'tag/v\\d+\\.\\d+\\.\\d+', 'g'), () => LINK + 'tag/v' + v);
  return { html, version: v, date: words };
}

async function main(folder) {
  if (!folder) throw new Error('Usage: node tools/site-version.js <folder of the website>');
  const file = path.join(folder, 'index.html');
  const before = fs.readFileSync(file, 'utf8');
  const r = await fetch('https://api.github.com/repos/' + REPO + '/releases/latest', { headers: { accept: 'application/vnd.github+json', 'user-agent': 'site-version' } });
  if (!r.ok) throw new Error('GitHub did not say what the latest release is (' + r.status + ')');
  const now = setRelease(before, await r.json());
  if (now.html === before) { console.log('The page already says ' + now.version + ', ' + now.date + '.'); return; }
  fs.writeFileSync(file + '.new', now.html);
  fs.renameSync(file + '.new', file);
  console.log('The page now says ' + now.version + ', ' + now.date + '.');
}

if (require.main === module) main(process.argv[2]).catch((e) => { console.error(e.message); process.exitCode = 1; });
module.exports = { setRelease };
