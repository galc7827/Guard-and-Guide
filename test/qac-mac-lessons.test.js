'use strict';
/*
 * QAC Mac Updater: the Scam safety lessons page (qac/shared/LESSONS.md). What can be proved off a
 * Mac is proved here from the sources: the page reads its words from lessons.json inside the app
 * (and holds none of them), handles every step kind, scene frame and scene item of the contract,
 * applies the "mac" words at every level, keeps its progress in lessons-progress.json, opens no web
 * page, and has its sidebar item, its icons and the button on the Learn about AI page. How it looks
 * was checked on a real Mac (pictures of every step).
 */
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');

const ROOT = path.join(__dirname, '..');
const MAC = path.join(ROOT, 'qac', 'mac');
const SRC = path.join(MAC, 'src');
const read = (p) => fs.readFileSync(p, 'utf8');
const lessonsSrc = read(path.join(SRC, 'QacLessons.m'));
const spec = read(path.join(ROOT, 'qac', 'shared', 'LESSONS.md'));
const book = JSON.parse(read(path.join(ROOT, 'qac', 'shared', 'lessons.json')));
const code = (s) => s.split('\n').map((l) => l.replace(/^\s*\/\/.*$/, '')).join('\n');
const lessonsCode = code(lessonsSrc);

// every string value in the words file
function strings(v, out) {
  if (typeof v === 'string') out.add(v);
  else if (Array.isArray(v)) v.forEach((x) => strings(x, out));
  else if (v && typeof v === 'object') Object.values(v).forEach((x) => strings(x, out));
  return out;
}
// what the contract says, section by section
const section = (from, to) => spec.slice(spec.indexOf(from), spec.indexOf(to));
const bullets = (text) => [...text.matchAll(/^- `([a-z]+)`/gm)].map((m) => m[1]);

test('qac/mac lessons: the page reads lessons.json from the app and holds none of its words', () => {
  assert.match(lessonsSrc, /#define kLsWords @"qac\/shared\/lessons\.json"/);
  assert.match(lessonsSrc, /QParseJSON\(QReadFile\(\[self\.resDir stringByAppendingPathComponent:kLsWords\]\)\)/, 'read from the app\'s Resources');
  const words = [...strings(book, new Set())].filter((s) => s.length >= 12);
  assert.ok(words.length > 100, 'the file has words');
  for (const w of words) assert.ok(!lessonsSrc.includes(w), 'the page must not copy: ' + w);
  // (the page\'s own few words are the contract\'s: buttons and labels)
  for (const w of ['All lessons', 'Back', 'Next', 'Finish lesson', 'Next lesson', 'Lesson complete', 'Right.', 'Not quite.', 'Done', 'Start the first lesson', 'Go over a lesson again']) {
    assert.ok(lessonsSrc.includes('@"' + w + '"'), w);
  }
  assert.match(lessonsSrc, /@"Continue: "/);
  assert.match(lessonsSrc, /@"%ld of %ld lessons done"/);
  assert.match(lessonsSrc, /@"LESSON %ld OF %lu"/);
  assert.match(lessonsSrc, /@"Step %ld of %lu"/);
  // the words come from the file's own keys
  for (const k of ['title', 'intro', 'startLine', 'allDoneLine', 'habitsTitle', 'habitsNote', 'privacyLine', 'summary', 'minutes', 'icon', 'habit']) {
    assert.ok(lessonsSrc.includes('@"' + k + '"'), 'reads ' + k);
  }
});

test('qac/mac lessons: the Scam safety item is in the sidebar with the shield and tick, and the icons of LESSONS.md are in the icon list', () => {
  const main = read(path.join(SRC, 'QacMain.m'));
  const ui = read(path.join(SRC, 'QacUI.m'));
  assert.match(main, /@\[@"settings", @"Settings"\],\s*@\[@"-", @"Training"\], @\[@"lessons", @"Scam safety"\], @\[@"passwords", @"Password strength"\]/);
  assert.match(main, /else if \(\[p isEqualToString:@"lessons"\]\) \[self buildLessons\];/);
  assert.match(ui, /@"lessons": @"shieldCheck"/, 'the sidebar item has the shield with a tick');
  const icons = [...section('## Icons', '## Sources').matchAll(/^- (\w+)(?: \(the sidebar\))?: (M[^\n]+)$/gm)].map((m) => [m[1], m[2].trim()]);
  assert.equal(icons.length, 10, 'the contract lists ten icons');
  assert.equal(icons[0][0], 'shieldCheck');
  const own = { phone: 'phoneCall', key: 'keyLoop' };   // (the app's own "phone" and "key" are other pictures: kept)
  for (const [name, d] of icons) assert.ok(ui.includes('@"' + (own[name] || name) + '": @[@"' + d + '"]'), 'the icon list has ' + name);
  assert.match(lessonsSrc, /@\{@"phone": @"phoneCall", @"key": @"keyLoop"\}/, 'the lessons\' phone and key are those drawings');
  // every icon the words name can be drawn
  const have = new Set(icons.map(([n]) => own[n] || n));
  for (const l of book.lessons) assert.ok(have.has(own[l.icon] || l.icon), 'icon ' + l.icon);
  assert.match(read(path.join(SRC, 'Qac.h')), /@interface QApp \(Lessons\)[\s\S]*- \(void\)buildLessons;/);
});

test('qac/mac lessons: every step kind, scene frame and scene item of LESSONS.md is handled', () => {
  const kinds = bullets(section('Step kinds', '## Pictures'));
  assert.deepEqual(kinds, ['learn', 'spot', 'quiz', 'act']);
  for (const k of kinds) {
    assert.ok(lessonsSrc.includes('@"' + k + '"'), 'step kind ' + k);
    assert.ok(book.lessons.some((l) => l.steps.some((s) => s.kind === k)), 'the words use ' + k);
  }
  assert.match(lessonsSrc, /\[kind isEqualToString:@"learn"\][\s\S]*points/);
  assert.match(lessonsSrc, /\[kind isEqualToString:@"spot"\][\s\S]*flags/);
  assert.match(lessonsSrc, /@"choices"[\s\S]*@"answer"[\s\S]*@"right"[\s\S]*@"wrong"/);
  assert.match(lessonsSrc, /@"actions"[\s\S]*@"phone"[\s\S]*@"phoneLabel"/);
  assert.match(lessonsSrc, /@"Right\." : @"Not quite\."/);
  const frames = bullets(section('`scene.frame`:', '`scene.items[]`'));
  assert.deepEqual(frames, ['phone', 'call', 'window']);
  assert.match(lessonsSrc, /\[fr isEqualToString:@"call"\] \? 1 : \[fr isEqualToString:@"window"\] \? 2 : 0/, 'phone, call, window');
  const itemKinds = [...spec.slice(spec.indexOf('`scene.items[]`'), spec.indexOf('Markers:')).matchAll(/^- `([a-z]+)`(?: \/ `([a-z]+)`)?/gm)].flatMap((m) => [m[1], m[2]]).filter(Boolean);
  assert.deepEqual(itemKinds, ['from', 'subject', 'time', 'text', 'in', 'out', 'link', 'button', 'alert', 'steps', 'wave', 'face', 'code']);
  for (const k of itemKinds) assert.ok(lessonsSrc.includes('@"' + k + '"'), 'scene item ' + k);
  // the pictures' colours of the contract (the phone's bezel, the call's dark screen, the window's border, the fake alarm)
  assert.ok(lessonsSrc.includes('0x1E2522') && lessonsSrc.includes('0x1E2B25') && lessonsSrc.includes('0xD5DAD2') && lessonsSrc.includes('kQProblem'));
  assert.match(lessonsSrc, /RR\(bx, _fk == 2 \? 12 : 36\)/, 'a phone has a radius of 36 and a window of 12');
  assert.match(lessonsSrc, /kQAttention/, 'the amber of the markers');
  // a picture is only drawn: nothing in it can be clicked or followed
  assert.ok((lessonsSrc.match(/- \(NSView \*\)hitTest:\(NSPoint\)p \{ return nil; \}/g) || []).length >= 5);
  assert.doesNotMatch(lessonsCode, /NSLinkAttributeName/);
});

test('qac/mac lessons: each "mac" object, at any depth (steps, scenes, items, flags, actions), replaces the keys beside it', () => {
  const fn = lessonsSrc.slice(lessonsSrc.indexOf('static id MacWords(id v) {'), lessonsSrc.indexOf('static NSString *IconName'));
  assert.match(fn, /isKindOfClass:\[NSArray class\]\][\s\S]*MacWords\(x\)/, 'every entry of a list');
  assert.match(fn, /for \(id k in v\) if \(!\[k isEqual:@"mac"\]\) o\[k\] = MacWords\(v\[k\]\);/, 'every value of an object, "mac" itself left out');
  assert.match(fn, /NSDictionary \*mac = D\(v\[@"mac"\]\);\s*for \(id k in mac\) o\[k\] = MacWords\(mac\[k\]\);/, 'its keys replace the others');
  assert.match(lessonsSrc, /MacWords\(raw\)/, 'applied to the whole file once it is read');
  // where the words have one (the same walk in JavaScript)
  const at = new Set();
  const walk = (v, where) => {
    if (Array.isArray(v)) v.forEach((x) => walk(x, where));
    else if (v && typeof v === 'object') {
      if (v.mac) at.add(where);
      for (const [k, x] of Object.entries(v)) if (k !== 'mac') walk(x, { steps: 'step', scene: 'scene', items: 'item', flags: 'flag', actions: 'action' }[k] || where);
    }
  };
  walk(book.lessons, 'lesson');
  for (const w of ['step', 'scene', 'item', 'flag']) assert.ok(at.has(w), 'the words have a mac on a ' + w);
});

test('qac/mac lessons: progress is lessons-progress.json in the data folder, tolerant, whole, and only known ids', () => {
  assert.match(lessonsSrc, /#define kLsProgress @"lessons-progress\.json"/);
  assert.match(lessonsSrc, /\[self\.dataDir stringByAppendingPathComponent:kLsProgress\]/);
  // read: a missing or broken file is nothing done; only ids of lessons.json, in its order, once
  const rd = lessonsSrc.slice(lessonsSrc.indexOf('- (NSMutableArray *)lsDone {'), lessonsSrc.indexOf('- (BOOL)lsSave {'));
  assert.match(rd, /QParseJSON\(QReadFile\(\[self lsProgressPath\]\)\)/);
  assert.match(rd, /isKindOfClass:\[NSDictionary class\]/);
  assert.match(rd, /for \(NSDictionary \*l in \[self lsLessons\]\) if \(\[saved containsObject:l\[@"id"\]\]\) \[done addObject:l\[@"id"\]\];/);
  // written whole (QWriteFile is atomic: a temporary file, then moved into place), version 1
  const wr = lessonsSrc.slice(lessonsSrc.indexOf('- (BOOL)lsSave {'), lessonsSrc.indexOf('- (NSInteger)lsIndexOf'));
  assert.match(wr, /QWriteFile\(\[self lsProgressPath\], \[QJSON\(@\{@"version": @1, @"done": ids\}\)/);
  assert.match(read(path.join(SRC, 'QacModel.m')), /BOOL QWriteFile\(NSString \*p, NSString \*t\) \{\s*return \[t writeToFile:p atomically:YES/);
  // nothing else is kept: no answers, no times
  assert.doesNotMatch(lessonsCode, /NSUserDefaults|lsPicked.*QWriteFile|timeIntervalSince1970/);
  assert.equal((lessonsCode.match(/QWriteFile\(/g) || []).length, 1, 'one place writes');
  // finishing a lesson saves at once
  assert.match(lessonsSrc, /- \(void\)lsFinish \{[\s\S]*\[\[self lsDone\] addObject:l\[@"id"\]\]; \[self lsSave\];/);
});

test('qac/mac lessons: build-app.sh puts lessons.json into the app, and the app is given no web address to open', () => {
  const build = read(path.join(MAC, 'build-app.sh'));
  assert.match(build, /mkdir -p [^\n]*"\$R\/qac\/shared"/);
  assert.match(build, /cp "\$KIT\/qac\/shared\/lessons\.json" "\$R\/qac\/shared\/"/);
  assert.ok(fs.existsSync(path.join(MAC, 'bin', 'QAC Mac Updater.app', 'Contents', 'Resources', 'qac', 'shared', 'lessons.json')), 'the prebuilt app has it');
  // no links in the lessons: no address, nothing that opens a page, nothing sent
  assert.doesNotMatch(lessonsCode, /[a-z][a-z0-9+.-]*:\/\//i, 'no web address');
  assert.doesNotMatch(lessonsCode, /openURL|URLWithString|NSWorkspace|NSURLSession|NSURLConnection|LSOpen|NSLinkAttributeName/);
  assert.ok(!/http|www\./i.test(lessonsCode));
  assert.doesNotMatch(lessonsCode, /NSTask|launchPath/);
});

test('qac/mac lessons: Learn about AI has the secondary "Take the scam safety lessons" button, which switches page inside the app', () => {
  const ai = read(path.join(SRC, 'QacAi.m'));
  assert.match(ai, /QBtn\(c5, @"Take the scam safety lessons", 1, self, @selector\(aiLessonsPressed:\), pad, wb5 \+ 18\);/);
  assert.match(ai, /- \(void\)aiLessonsPressed:\(id\)s \{ \[self show:@"lessons"\]; \}/);
  // after the "If it happened" box, inside the Stay safe from AI scams card
  assert.ok(ai.indexOf('"If it happened:"') < ai.indexOf('Take the scam safety lessons'));
  assert.ok(ai.indexOf('Take the scam safety lessons') < ai.indexOf('Also free: courses for students and teachers'));
  assert.equal((ai.match(/@selector\(aiLinkPressed:\)/g) || []).length, 1, 'the five links still go through one selector');
  assert.match(ai, /static NSArray \*QAiLinks\(void\)/);
});

test('qac/mac lessons: the player\'s moves, motion and test commands', () => {
  const main = read(path.join(SRC, 'QacMain.m'));
  // the pictures' items fade in 40 ms apart; markers and explanations one pair at a time, 450 ms apart; all at once without motion
  assert.match(lessonsSrc, /QEnter\(v, 0\.1 \+ 0\.04 \* i\)/);
  assert.match(lessonsSrc, /BOOL motion = QMotion\(\) && self\.entering;/);
  assert.match(lessonsSrc, /timerWithTimeInterval:QDur\(0\.45\)/);
  assert.match(lessonsSrc, /if \(!motion\) self\.lsFlagsShown = total;/);
  // the wave moves only with motion, and its timer ends when it leaves the window
  assert.match(lessonsSrc, /if \(!self\.window \|\| !QMotion\(\)\) return;/);
  assert.match(lessonsSrc, /if \(!x \|\| !x\.window\) \{ \[t invalidate\]; return; \}/);
  assert.match(main, /if \(!\[p isEqualToString:@"lessons"\]\) \[self lessonsStop\];/, 'timers stop when the page changes');
  assert.match(lessonsSrc, /- \(void\)lessonsStop \{\s*\[self\.lsTimer invalidate\];/);
  assert.match(lessonsSrc, /\[self lessonsStop\];\s*NSDictionary \*book = \[self lsBook\];/, 'and when a step is drawn');
  // Back on the first step goes to the list; Next waits for an answer; the last step says Finish lesson
  assert.match(lessonsSrc, /if \(self\.lsStep <= 0\) \{ \[self lessonsOpenHome\]; \[self rebuild\]; \}/);
  assert.match(lessonsSrc, /nb\.enabled = !\(\[kind isEqualToString:@"quiz"\] && self\.lsPicked < 0\);/);
  assert.match(lessonsSrc, /last \? @"Finish lesson" : @"Next"/);
  assert.match(lessonsSrc, /BOOL more = li \+ 1 < \(NSInteger\)ls\.count;/, 'no Next lesson after the last');
  assert.match(lessonsSrc, /all && S\(book\[@"allDoneLine"\]\)\.length/);
  // one pick only
  assert.match(lessonsSrc, /self\.lsPicked >= 0 \|\| n < 0/);
  // the keyboard: Tab reaches the buttons and lesson cards, Space or Return press them
  assert.match(lessonsSrc, /- \(BOOL\)acceptsFirstResponder \{ return self\.isEnabled; \}/);
  assert.match(lessonsSrc, /isEqualToString:@" "\] \|\| \[c isEqualToString:@"\\r"\]/);
  // the test commands and the state line
  assert.match(main, /if \(\[s hasPrefix:@"lesson"\]\) \{ \[self lessonTest:s\]; continue; \}/);
  for (const c of ['lesson', 'lessonpick', 'lessonnext', 'lessonback']) assert.ok(lessonsSrc.includes('@"' + c + '"'), c);
  assert.match(lessonsSrc, /@"lessons page=%@ id=%@ step=%ld of=%lu done=%@ flags=%ld picked=%ld\\n"/);
  assert.match(main, /if \(\[self\.curPage isEqualToString:@"lessons"\]\) \[o appendString:\[self lessonState\]\];/);
  assert.doesNotMatch(lessonsCode, /NSLog/, 'nothing is logged');
});

test('qac/mac lessons: the source is plain ASCII with LF line ends and no tabs, and is in the record of the prebuilt app', () => {
  assert.match(lessonsSrc, /^[\x0a\x20-\x7e]*$/);
  const rec = read(path.join(MAC, 'bin', 'built.sha256'));
  assert.match(rec, /qac\/mac\/src\/QacLessons\.m/);
});
