'use strict';
// tools/site-version.js: the website says the latest released version, never one that cannot be downloaded.
const test = require('node:test');
const assert = require('node:assert/strict');
const { setRelease } = require('../tools/site-version.js');

const L = 'https://github.com/galc7827/Guard-and-Guide/releases/';
const PAGE = '<p>Version <span data-release="version">2.8.2</span>, released <time data-release="date" datetime="2026-12-22">December 22, 2026</time></p>\n' +
  '<a href="' + L + 'tag/v2.8.2" data-file="v2.8.2/Install.Guard.and.Guide.2.8.2.exe">Windows</a>\n' +
  '<a href="' + L + 'tag/v2.8.2" data-file="v2.8.2/Install.Guard.and.Guide.for.Mac.2.8.2.zip">Mac</a>\n' +
  '<a href="' + L + 'tag/v2.8.2">Notes</a> <span data-release="version">2.8.2</span> Windows 10.0.2.8.2\n';
const release = (v, more) => Object.assign({ tag_name: 'v' + v, draft: false, prerelease: false, published_at: '2027-01-06T02:30:00Z',
  assets: [{ name: 'Install.Guard.and.Guide.' + v + '.exe' }, { name: 'Install.Guard.and.Guide.for.Mac.' + v + '.zip' }, { name: 'SHA256-Mac.txt' }] }, more);

test('the website: the version, its date and every download link follow the newest published release', () => {
  const now = setRelease(PAGE, release('2.10.0'));
  assert.deepEqual([now.version, now.date], ['2.10.0', 'January 5, 2027'], 'the day in the Eastern time zone');
  assert.equal(now.html, PAGE.replace(/2026-12-22/, '2027-01-05').replace('December 22, 2026', 'January 5, 2027')
    .replace(/(version">|\/v|"v|Guide\.|Mac\.)2\.8\.2/g, '$12.10.0'), 'nothing else on the page changes');
  assert.equal(setRelease(now.html, release('2.10.0')).html, now.html, 'the same again changes nothing');
});

test('the website: nothing is written for a draft, a pre-release, a release without both installers, or a page without a place for it', () => {
  for (const more of [{ draft: true }, { prerelease: true }, { tag_name: 'nightly' }, { assets: release('2.9.0').assets.slice(0, 1) }, { assets: [] }, { published_at: '' }]) {
    assert.throws(() => setRelease(PAGE, release('2.9.0', more)), Error, JSON.stringify(more));
  }
  for (const gone of [/<span data-release.*?<\/span>/g, /<time.*?<\/time>/, /<a [^>]*exe">Windows<\/a>/, /<a [^>]*zip">Mac<\/a>/, new RegExp(L + 'tag/', 'g')]) {
    assert.throws(() => setRelease(PAGE.replace(gone, ''), release('2.9.0')), /The page has no place for/, String(gone));
  }
  assert.throws(() => setRelease(PAGE + '<a href="' + L + 'download/v2.8.2/Install.Guard.and.Guide.2.8.2.exe">', release('2.9.0')), /bots would download it/, 'no link that bots can follow');
});
