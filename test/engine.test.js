'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');
const Engine = require('../app/engine.js');

const sample = (f) => JSON.parse(fs.readFileSync(path.join(__dirname, '..', 'samples', f), 'utf8'));
const clone = (o) => JSON.parse(JSON.stringify(o));
const ids = (list) => list.map((x) => x.id);
const texts = (m) => m.changes.map((c) => c.text).join('\n');

test('2011 MacBook Pro: Sierra is unsupported and High Sierra is the ceiling', () => {
  const m = Engine.analyze(sample('mac-2011-pre.json'), sample('mac-2011-post.json'));
  assert.equal(m.osPre.support.state, 'no');
  assert.equal(m.osPre.upgrade.target, '10.13');
  assert.equal(m.osPre.upgrade.atNewest, false);
  assert.equal(m.os.upgrade.atNewest, true);
  assert.equal(m.os.support.state, 'no');
  assert.equal(m.device.name, 'MacBook Pro (13-inch, Early 2011)');
  assert.deepEqual(m.warnings, []);
});

test('2011 MacBook Pro: recommendations cover the browser and hardware limits', () => {
  const m = Engine.analyze(sample('mac-2011-pre.json'), sample('mac-2011-post.json'));
  const r = ids(m.recs);
  for (const id of ['mac-unsupported', 'browser-esr', 'repair-or-replace', 'encryption']) assert.ok(r.includes(id), 'missing rec ' + id);
  assert.equal(m.recs[0].id, 'mac-unsupported');
  // An unsupported Mac needing an SSD, memory and a battery gets one repair-or-replace item, not three.
  for (const id of ['ssd-upgrade', 'ram-upgrade', 'battery']) assert.ok(!r.includes(id), 'folded into repair-or-replace: ' + id);
  const rr = m.recs.find((x) => x.id === 'repair-or-replace');
  assert.equal(rr.title, 'Repair or replace? Put the money toward a new computer');
  assert.match(rr.body, /about 15 years old, needs a solid-state drive \(SSD\), more memory and a new battery\. Because it can no longer get security updates/);
  assert.match(rr.body, /banking or email/);
  assert.ok(!rr.steps.some((x) => /^If you replace it/.test(x)), 'buying advice is already in mac-unsupported');
  assert.match(rr.steps.join('\n'), /If you keep it: Replace the hard drive with an SSD.*up to 16 GB.*Replace the battery/);
  const esr = m.recs.find((x) => x.id === 'browser-esr');
  assert.match(esr.body, /Firefox ESR 115/);
  assert.match(esr.body, /March 2027/);
  // Fixed items must not be recommended again.
  for (const id of ['firewall', 'auto-login', 'guest', 'remote-services', 'remote-tools', 'pups', 'backup']) assert.ok(!r.includes(id), 'unexpected rec ' + id);
});

test('2011 MacBook Pro: the "what I did" list reflects the visit', () => {
  const t = texts(Engine.analyze(sample('mac-2011-pre.json'), sample('mac-2011-post.json')));
  assert.match(t, /Upgraded from macOS 10\.12\.6 Sierra to macOS 10\.13\.6 High Sierra, the newest version this Mac can run/);
  assert.match(t, /Removed unwanted software: MacKeeper/);
  assert.match(t, /Removed remote-control software: TeamViewer/);
  assert.match(t, /Turned on the firewall/);
  assert.match(t, /Turned off automatic sign-in/);
  assert.match(t, /Set up backups \(Time Machine/);
  assert.match(t, /Freed up 77 GB/);
  assert.doesNotMatch(t, /Changed: /, 'nothing got worse');
});

test('2011 MacBook Pro: score improves and summary mentions the key next step', () => {
  const m = Engine.analyze(sample('mac-2011-pre.json'), sample('mac-2011-post.json'));
  assert.ok(m.scorePost.pct > m.scorePre.pct);
  assert.match(m.summary, /can no longer get security updates/);
});

test('Windows 10 laptop: unsupported before, on ESU after, not Windows 11 capable', () => {
  const m = Engine.analyze(sample('windows10-pre.json'), sample('windows10-post.json'));
  assert.equal(m.osPre.support.state, 'no');
  assert.equal(m.os.support.state, 'esu');
  assert.equal(m.os.upgrade.elig.verdict, 'no');
  assert.equal(m.device.name, 'Dell Inspiron 5559');
  const r = ids(m.recs);
  assert.ok(r.includes('win10-esu-plan'));
  assert.ok(!r.includes('win11-upgrade'));
  const rr = m.recs.find((x) => x.id === 'repair-or-replace');
  assert.ok(rr && !r.includes('ssd-upgrade') && !r.includes('battery'), 'SSD and battery are offered as repair-or-replace');
  assert.match(rr.body, /This PC, about 8 years old, needs a solid-state drive \(SSD\) and a new battery\. Because it cannot run Windows 11, and Windows 10 updates end on October 12, 2027/);
  assert.doesNotMatch(rr.body, /banking/, 'it still gets updates until 2027');
  assert.match(rr.steps[0], /^If you replace it: pick one that comes with Windows 11, with at least 8 GB of memory/);
  assert.ok(!r.includes('antivirus'), 'Defender is working after the visit');
  assert.ok(!r.includes('disk-space'), '96 GB free is plenty');
});

test('Windows 10 laptop: renamed program counts as an update, McAfee removal is listed', () => {
  const t = texts(Engine.analyze(sample('windows10-pre.json'), sample('windows10-post.json')));
  assert.match(t, /WinRAR 6\.02\.0 to 7\.13\.0/);
  assert.doesNotMatch(t, /Removed outdated, unsafe software: WinRAR/);
  assert.match(t, /Installed: Malwarebytes version 5\.2\.10\.204(\n|$)/, 'version is not repeated');
  assert.match(t, /McAfee LiveSafe/);
  assert.match(t, /Removed remote-control software: AnyDesk/);
  assert.match(t, /Installed 4 updates: 2026-12 Cumulative Update,/, 'update titles are shortened');
});

test('Windows 10 before ESU: the out-of-date antivirus is flagged', () => {
  const m = Engine.analyze(sample('windows10-pre.json'));
  const av = m.recs.find((x) => x.id === 'antivirus');
  assert.ok(av, 'antivirus rec');
  assert.match(av.body, /McAfee/);
  assert.equal(m.post, null);
});

test('single snapshot produces checks and recommendations without a diff', () => {
  const m = Engine.analyze(sample('mac-2011-pre.json'));
  assert.deepEqual(m.changes, []);
  assert.ok(m.recs.length > 5);
  assert.ok(ids(m.recs).includes('mac-upgrade'));
});

test('different computers produce a warning', () => {
  const m = Engine.analyze(sample('mac-2011-pre.json'), sample('windows10-post.json'));
  assert.ok(m.warnings.length >= 1);
});

test('free space thresholds scale with drive size', () => {
  const base = sample('windows10-post.json');
  const status = (free, size) => {
    const s = clone(base);
    s.storage.system.freeGB = free;
    s.storage.system.sizeGB = size;
    s.storage.volumes[0].freeGB = free;
    s.storage.volumes[0].sizeGB = size;
    return Engine.analyze(s).checksPre.find((c) => c.id === 'disk-space').status;
  };
  assert.equal(status(96.4, 914), 'pass');
  assert.equal(status(41.2, 914), 'warn');
  assert.equal(status(30, 120), 'pass');
  assert.equal(status(15, 120), 'warn');
  assert.equal(status(6, 120), 'fail');
});

test('cpuWin11 recognizes supported and unsupported processors', () => {
  const cases = [
    ['Intel(R) Core(TM) i5-6200U CPU @ 2.30GHz', false],
    ['Intel(R) Core(TM) i7-4790 CPU @ 3.60GHz', false],
    ['Intel(R) Core(TM) i7-8550U CPU @ 1.80GHz', true],
    ['Intel(R) Core(TM) i7-10700 CPU @ 2.90GHz', true],
    ['12th Gen Intel(R) Core(TM) i5-12400', true],
    ['Intel(R) Core(TM) Ultra 7 155H', true],
    ['AMD Ryzen 5 1600 Six-Core Processor', false],
    ['AMD Ryzen 7 3700X 8-Core Processor', true],
    ['AMD A10-9600P RADEON R5', false]
  ];
  for (const [cpu, want] of cases) assert.equal(Engine.cpuWin11(cpu), want, cpu);
});

test('battery health uses design vs full-charge capacity', () => {
  const pre = sample('windows10-pre.json');
  const c = Engine.analyze(pre).checksPre.find((x) => x.id === 'battery');
  assert.equal(c.status, 'fail');
  assert.match(c.value, /57%/);
});

// A supported Windows 11 PC built from the Windows 10 sample, so only the hardware decides.
function win11Pc(opts) {
  const s = clone(sample('windows10-post.json'));
  Object.assign(s.os, { name: 'Windows 11 Pro', version: '10.0.26200', build: 26200, displayVersion: '25H2', edition: 'Professional' });
  s.device.cpu = 'Intel(R) Core(TM) i5-8265U CPU @ 1.60GHz';
  s.win11 = { indicators: [] };
  s.device.firmwareDate = opts.firmware + '-06-01T00:00:00Z';
  if (!opts.hdd) s.storage.system.type = 'SSD';
  if (!opts.battery) s.battery.fullChargeCapacity = s.battery.designCapacity;
  if (opts.failing) s.storage.system.predictFailure = true;
  if (opts.ram) s.device.ramGB = opts.ram;
  return s;
}
const recIds = (s) => ids(Engine.analyze(s).recs);

test('repair or replace: several fixes on an older PC become one recommendation', () => {
  const m = Engine.analyze(win11Pc({ firmware: 2018, hdd: true, battery: true }));
  const r = ids(m.recs);
  assert.ok(r.includes('repair-or-replace'));
  assert.ok(!r.includes('ssd-upgrade') && !r.includes('battery'));
  const rr = m.recs.find((x) => x.id === 'repair-or-replace');
  assert.equal(rr.title, 'Repair or replace? A new computer may make more sense');
  assert.match(rr.body, /^This PC, about 8 years old, needs a solid-state drive \(SSD\) and a new battery\. Each fix helps on its own/);
  assert.equal(rr.priority, 'soon');
  assert.match(rr.steps.join('\n'), /If you replace it:[\s\S]*If you keep it:[\s\S]*Moving to a new one:/);
});

test('repair or replace: a newer PC, or a single fix, keeps the separate repairs', () => {
  let r = recIds(win11Pc({ firmware: 2024, hdd: true, battery: true }));
  assert.ok(!r.includes('repair-or-replace') && r.includes('ssd-upgrade') && r.includes('battery'), 'two fixes on a 2-year-old PC');
  r = recIds(win11Pc({ firmware: 2016, battery: true }));
  assert.ok(!r.includes('repair-or-replace') && r.includes('battery'), 'only a battery on an old PC');
  r = recIds(win11Pc({ firmware: 2016 }));
  assert.ok(!r.includes('repair-or-replace'), 'nothing to fix');
});

test('repair or replace: a failing drive on an old PC; urgent backup stays separate', () => {
  let m = Engine.analyze(win11Pc({ firmware: 2017, failing: true }));
  let r = ids(m.recs);
  assert.ok(r.includes('repair-or-replace') && r.includes('disk-failing'));
  assert.equal(m.recs[0].id, 'disk-failing');
  assert.match(m.recs[0].body, /replace the drive or the computer/);
  assert.match(m.recs.find((x) => x.id === 'repair-or-replace').body, /needs a new drive\./);
  m = Engine.analyze(win11Pc({ firmware: 2023, failing: true }));
  r = ids(m.recs);
  assert.ok(!r.includes('repair-or-replace') && r.includes('disk-failing'), 'a newer PC just needs a new drive');
  assert.match(m.recs[0].title, /back up now and replace it/);
});