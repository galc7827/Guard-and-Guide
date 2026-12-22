'use strict';
// apps/shared/lessons.json, the Scam safety lessons both apps read: its shape and its rules
// (apps/shared/LESSONS.md). Each app's own tests check its page.
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const path = require('path');

const ROOT = path.join(__dirname, '..');
const RAW = fs.readFileSync(path.join(ROOT, 'apps', 'shared', 'lessons.json'), 'utf8');
const L = JSON.parse(RAW);
const SPEC = fs.readFileSync(path.join(ROOT, 'apps', 'shared', 'LESSONS.md'), 'utf8');

const KINDS = ['learn', 'spot', 'quiz', 'act'];
const FRAMES = ['phone', 'call', 'window'];
const ITEMS = ['from', 'subject', 'time', 'text', 'in', 'out', 'link', 'button', 'alert', 'steps', 'wave', 'face', 'code'];
const ICONS = ['sparkle', 'phone', 'video', 'mail', 'chat', 'bank', 'warning', 'key', 'help'];
const KEYS = {
  learn: ['kind', 'title', 'text', 'points', 'scene', 'mac'],
  spot: ['kind', 'title', 'text', 'scene', 'flags', 'mac'],
  quiz: ['kind', 'question', 'text', 'scene', 'choices', 'answer', 'right', 'wrong', 'mac'],
  act: ['kind', 'title', 'text', 'actions', 'phone', 'phoneLabel', 'mac'],
};
const CAFC = '1-888-495-8501';

// Every string in an object, with where it is.
function strings(v, at, out) {
  if (typeof v === 'string') out.push([at, v]);
  else if (Array.isArray(v)) v.forEach((x, i) => strings(x, at + '[' + i + ']', out));
  else if (v && typeof v === 'object') for (const k of Object.keys(v)) strings(v[k], at + '.' + k, out);
  return out;
}
const withMac = (o) => [o].concat(o.mac ? [Object.assign({}, o, o.mac)] : []);

test('lessons.json: plain ASCII text, the page words, version 1', () => {
  assert.ok(!/[^\x00-\x7f]/.test(RAW), 'ASCII only (straight quotes and apostrophes)');
  assert.equal(L.version, 1);
  for (const k of ['title', 'intro', 'startLine', 'allDoneLine', 'habitsTitle', 'habitsNote', 'privacyLine', 'pictureLabel']) assert.ok(typeof L[k] === 'string' && L[k].length > 3, k);
  assert.equal(L.title, 'Scam safety');
  // Only finished lessons are kept, so the promise is no more than that.
  assert.equal(L.startLine, 'Start with lesson 1. You can stop after any lesson and pick up where you left off.');
  assert.match(L.privacyLine, /only on this computer/);
});

test('lessons.json: each lesson has an id, a title, a summary, minutes, an icon, a habit and a question', () => {
  assert.ok(L.lessons.length >= 6 && L.lessons.length <= 12);
  const ids = L.lessons.map((l) => l.id);
  assert.equal(new Set(ids).size, ids.length, 'ids are unique');
  for (const l of L.lessons) {
    assert.match(l.id, /^[a-z]{2,12}$/);
    for (const k of ['title', 'summary', 'habit']) assert.ok(typeof l[k] === 'string' && l[k].length > 5, l.id + '.' + k);
    assert.ok(l.title.length <= 48, l.id + ': the title fits on a card');
    assert.ok(l.habit.length <= 110, l.id + ': the habit fits the sign');
    assert.ok(Number.isInteger(l.minutes) && l.minutes >= 1 && l.minutes <= 5, l.id + '.minutes');
    assert.ok(ICONS.includes(l.icon), l.id + ': an icon both apps draw');
    assert.ok(SPEC.includes('- ' + l.icon + ': M'), l.id + ': the icon path is in LESSONS.md');
    assert.ok(l.steps.length >= 2 && l.steps.length <= 6, l.id + ': 2 to 6 steps');
    assert.ok(l.steps.some((s) => s.kind === 'quiz'), l.id + ': a question in every lesson');
  }
});

test('lessons.json: the right answer is not always in the same place', () => {
  const at = L.lessons.flatMap((l) => l.steps).filter((s) => s.kind === 'quiz').map((s) => s.answer);
  for (const place of [0, 1, 2]) assert.ok(at.filter((x) => x === place).length <= at.length * 2 / 3, 'place ' + (place + 1) + ' in too many: ' + at);
  assert.ok(new Set(at).size === 3, 'first, second and third: ' + at);
});

test('lessons.json: every pretend picture is called an example, and of a scam when it is one', () => {
  assert.equal(L.pictureLabel, 'Example of a scam. Not real.');
  const own = [];
  for (const l of L.lessons) for (const s of l.steps) if (s.scene && s.scene.label != null) own.push([l.id, s.scene.title, s.scene.label]);
  assert.deepEqual(own, [['accounts', 'Sign-in request', 'Example. Not real.']], 'a real sign-in request is not a scam: calling it one would teach people to refuse 2-step verification');
  assert.ok(SPEC.includes(L.pictureLabel) && SPEC.includes('"Example. Not real."'), 'the contract has the words');
});

test('lessons.json: every step and picture is one the apps know how to show', () => {
  for (const l of L.lessons) l.steps.forEach((s0, i) => {
    const at = l.id + ' step ' + (i + 1);
    assert.ok(KINDS.includes(s0.kind), at + ': kind');
    for (const k of Object.keys(s0)) assert.ok(KEYS[s0.kind].includes(k), at + ': unknown key ' + k);
    for (const s of withMac(s0)) {
      if (s.kind === 'quiz') {
        assert.ok(s.question && s.right && s.wrong, at + ': question and both explanations');
        assert.ok(Array.isArray(s.choices) && s.choices.length >= 2 && s.choices.length <= 3, at + ': 2 or 3 choices');
        assert.ok(Number.isInteger(s.answer) && s.answer >= 0 && s.answer < s.choices.length, at + ': the answer is a choice');
      } else assert.ok(s.title && (s.text || s.points), at + ': a title and words');
      if (s.points) assert.ok(Array.isArray(s.points) && s.points.length >= 1 && s.points.length <= 5, at + ': 1 to 5 points');
      if (s.kind === 'act') {
        assert.ok(Array.isArray(s.actions) && s.actions.length >= 3 && s.actions.every((a) => a.title && a.text), at + ': numbered actions');
        assert.equal(s.phone, CAFC, at + ': the one real phone number');
        assert.match(s.phoneLabel, /^Canadian Anti-Fraud Centre, .*Monday to Friday, 10 a\.m\. to 4:45 p\.m\. Eastern time, closed on holidays$/, at + ': the number says whose it is and when it is answered');
      }
      if (s.kind === 'spot') assert.ok(s.scene && Array.isArray(s.flags) && s.flags.length >= 1, at + ': a picture with flags');
      if (s.scene) {
        const sc = s.scene;
        assert.ok(FRAMES.includes(sc.frame), at + ': frame');
        assert.ok(Array.isArray(sc.items) && sc.items.length >= 1 && sc.items.length <= 7, at + ': 1 to 7 items');
        const nums = [];
        for (const it0 of sc.items) for (const it of withMac(it0)) {
          assert.ok(ITEMS.includes(it.kind), at + ': item kind ' + it.kind);
          if (it.kind !== 'wave') assert.ok(typeof it.text === 'string' && it.text.length > 0, at + ': item words');
          if (it.flag != null && it === it0) nums.push(it.flag);
        }
        if (s.kind === 'spot') assert.deepEqual(nums, s.flags.map((_, n) => n + 1), at + ': markers 1, 2, 3... match the explanations');
        else assert.equal(nums.length, 0, at + ': markers only on spot steps');
      }
      if (s.flags) for (const f of s.flags) assert.ok(f.title && f.text, at + ': each flag explained');
    }
  });
});

test('lessons.json: no links, made-up addresses and phone numbers only in pictures, one real number', () => {
  for (const l of L.lessons) l.steps.forEach((s, i) => {
    for (const [at, t] of strings(s, l.id + ' step ' + (i + 1), [])) {
      assert.ok(!/https?:|www\./i.test(t), at + ': no links');
      const inPicture = at.includes('.scene.');
      for (const m of t.matchAll(/\b(?:1[ -])?\(?\d{3}\)?[ -]?\d{3}-\d{4}\b/g)) {
        if (inPicture) assert.match(m[0], /555-01\d\d$/, at + ': a made-up number (555-01xx) in a picture');
        else assert.equal(m[0], CAFC, at + ': the only real number is the Anti-Fraud Centre\'s');
      }
      for (const m of t.matchAll(/\b[a-z0-9-]+(?:\.[a-z0-9-]+)*\.(?:com|ca|net|org|info|help|top|xyz)\b/gi)) {
        if (!inPicture) assert.ok(['reportcyberandfraud.canada.ca', 'canada.ca', 'gc.ca'].includes(m[0].toLowerCase()), at + ': only official addresses outside pictures: ' + m[0]);
      }
    }
  });
});

test('lessons.json: plain words, short sentences', () => {
  for (const [at, t] of strings(L, 'lessons', [])) {
    if (at.includes('.scene.') || /\.(id|kind|icon|frame|phone)$/.test(at)) continue;
    for (const sentence of t.split(/(?<=[.!?])\s+/)) {
      const words = sentence.split(/\s+/).filter(Boolean).length;
      assert.ok(words <= 32, at + ': a sentence of ' + words + ' words is too long for plain words: ' + sentence);
    }
    assert.ok(!/\b(utilize|leverage|authenticate|credentials|malicious|phishing|deepfake)\b/i.test(t), at + ': plain words, not jargon');
  }
});
