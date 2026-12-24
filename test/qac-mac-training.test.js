'use strict';
/*
 * Guard & Guide for Mac: the three training pages, used on a Mac. The app's own sources are built with a
 * small driver that opens the pages without showing a window, types, pastes and presses keys, and
 * says what is then on the page, where the keyboard is, what VoiceOver is told and which words do
 * not fit. The pages' rules are apps/shared/PASSWORD.md, LESSONS.md and AI.md.
 */
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');

const ROOT = path.join(__dirname, '..');
const SRC = path.join(ROOT, 'apps', 'mac', 'src');
const skip = process.platform !== 'darwin' && 'needs a Mac (clang)';
const book = JSON.parse(fs.readFileSync(path.join(ROOT, 'apps', 'shared', 'lessons.json'), 'utf8'));

const DRIVER = String.raw`
#import "Qac.h"
#undef main
static NSMutableArray *gHeard;
// What the app tells VoiceOver is kept here instead: an announcement, or the text it sends it to.
void NSAccessibilityPostNotificationWithUserInfo(id el, NSAccessibilityNotificationName n, NSDictionary *info) {
  id to = [info[NSAccessibilityUIElementsKey] firstObject];
  [gHeard addObject:info[NSAccessibilityAnnouncementKey] ?: [to accessibilityValue] ?: @"nothing"];
}
static void Run(double s) { [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:s]]; }
static NSTextView *Editor(QApp *a) { id r = a.win.firstResponder; return [r isKindOfClass:[NSTextView class]] ? r : nil; }
// (through the app's queue, so that it is the app's current event, as a real key is)
static void Space(QApp *a) {
  [NSApp postEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:a.win.windowNumber
    context:nil characters:@" " charactersIgnoringModifiers:@" " isARepeat:NO keyCode:49] atStart:YES];
  [a.win.firstResponder keyDown:[NSApp nextEventMatchingMask:NSEventMaskKeyDown untilDate:nil inMode:NSDefaultRunLoopMode dequeue:YES]];
}
static NSButton *Button(NSView *v, NSString *title) {
  if ([v isKindOfClass:[NSButton class]] && [((NSButton *)v).title isEqualToString:title]) return (NSButton *)v;
  for (NSView *s in v.subviews) { NSButton *b = Button(s, title); if (b) return b; }
  return nil;
}
static NSString *Focus(QApp *a) {
  id r = a.win.firstResponder;
  if ([r isKindOfClass:[NSTextView class]]) r = [(NSTextView *)r delegate];
  return r == a.pwPlain && r ? @"shown box" : r == a.pwSecure && r ? @"hidden box" : [r isKindOfClass:[NSButton class]] ? ((NSButton *)r).title : @"";
}
// The words on show, in order; what VoiceOver finds, in order; the words that do not fit.
static void Walk(NSView *v, NSMutableArray *texts, NSMutableArray *said, NSMutableArray *cut) {
  if (v.hidden) return;
  if ([v isKindOfClass:[NSTextField class]] && [(NSTextField *)v stringValue].length) {
    NSTextField *t = (NSTextField *)v;
    [texts addObject:t.stringValue];
    [said addObject:[t.cell accessibilityValue] ?: @""];
    BOOL wraps = t.cell.wraps && t.lineBreakMode != NSLineBreakByTruncatingTail;
    NSSize n = [t.cell cellSizeForBounds:NSMakeRect(0, 0, wraps ? t.frame.size.width : 100000, 100000)];
    if (wraps ? n.height > t.frame.size.height + 1 : n.width > t.frame.size.width + 0.5) [cut addObject:t.stringValue];
  } else if ([v isKindOfClass:[NSButton class]]) [said addObject:[@"button: " stringByAppendingString:v.accessibilityLabel ?: @""]];
  else if (v.isAccessibilityElement) {
    [said addObject:[NSString stringWithFormat:@"%@: %@", [v.accessibilityRole isEqual:NSAccessibilityImageRole] ? @"image" : [v.accessibilityRole isEqual:NSAccessibilityStaticTextRole] ? @"text" : @"button",
      v.accessibilityLabel ?: v.accessibilityValue]];
    if (v.accessibilityChildren && !v.accessibilityChildren.count) said = [NSMutableArray array];
  }
  for (NSView *s in v.subviews) Walk(s, texts, said, cut);
}
static NSDictionary *Read(QApp *a) {
  NSMutableArray *texts = [NSMutableArray array], *said = [NSMutableArray array], *cut = [NSMutableArray array];
  Walk(a.col, texts, said, cut);
  NSMutableDictionary *o = [@{@"focus": Focus(a), @"top": @(a.scroll.contentView.bounds.origin.y), @"heard": [gHeard copy], @"texts": texts, @"said": said, @"cut": cut} mutableCopy];
  if ([a.curPage isEqualToString:@"passwords"]) {
    NSMutableArray *found = [NSMutableArray array];
    Walk(a.pwViews[@"found"], found, [NSMutableArray array], [NSMutableArray array]);
    NSView *c = a.pwViews[@"card"], *f = a.pwViews[@"found"], *k = a.pwViews[@"foundCard"];
    NSRect r = [c convertRect:c.bounds toView:a.scroll.contentView];
    NSRange sel = Editor(a).selectedRange;
    [o addEntriesFromDictionary:@{@"shown": a.pwPlain.stringValue, @"hidden": a.pwSecure.stringValue, @"name": [NSAccessibilityUnignoredDescendant(a.pwPlain.hidden ? a.pwSecure : a.pwPlain) accessibilityLabel] ?: @"", @"button": ((NSButton *)a.pwViews[@"showBtn"]).title, @"sel": @[@(sel.location), @(sel.length)], @"found": found,
      @"card": @[@(NSMinY(r) - NSMinY(a.scroll.contentView.bounds)), @(NSMaxY(r) - NSMinY(a.scroll.contentView.bounds)), @(a.scroll.contentView.bounds.size.height)],
      @"inside": @(NSMaxY([f.subviews.lastObject frame]) <= f.frame.size.height && NSMaxY(f.frame) <= k.frame.size.height)}];
  }
  [gHeard removeAllObjects];
  return o;
}
int main(int argc, const char *argv[]) {
  @autoreleasepool {
    gHeard = [NSMutableArray array];
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
    QApp *a = [[QApp alloc] init];
    NSApp.delegate = (id<NSApplicationDelegate>)a;
    [(id<NSApplicationDelegate>)a applicationDidFinishLaunching:[NSNotification notificationWithName:@"start" object:nil]];
    [a.win orderOut:nil];
    Run(0.5);
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    for (NSArray *s in [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:@(argv[1])] options:0 error:nil]) {
      NSString *c = s[0];
      id v = s.count > 1 ? s[1] : nil;
      if ([c isEqualToString:@"size"]) [a.win setContentSize:NSMakeSize([v doubleValue], [s[2] doubleValue])];
      else if ([c isEqualToString:@"show"]) [a show:v];
      else if ([c isEqualToString:@"do"]) { if ([v hasPrefix:@"pw"]) [a pwTest:v]; else [a lessonTest:v]; }
      else if ([c isEqualToString:@"end"]) [a.scroll.contentView scrollToPoint:NSMakePoint(0, a.doc.frame.size.height - a.scroll.contentView.bounds.size.height)];
      else if ([c isEqualToString:@"type"]) [Editor(a) insertText:v replacementRange:NSMakeRange(NSNotFound, 0)];
      else if ([c isEqualToString:@"accent"]) [Editor(a) setMarkedText:v selectedRange:NSMakeRange(1, 0) replacementRange:NSMakeRange(NSNotFound, 0)];
      else if ([c isEqualToString:@"caret"]) [Editor(a) setSelectedRange:NSMakeRange([v integerValue], 0)];
      else if ([c isEqualToString:@"delete"]) [Editor(a) deleteBackward:nil];
      else if ([c isEqualToString:@"paste"]) {
        NSPasteboard *pb = [NSPasteboard pasteboardWithUniqueName];
        [pb setString:v forType:NSPasteboardTypeString];
        [Editor(a) readSelectionFromPasteboard:pb type:NSPasteboardTypeString];
        [pb releaseGlobally];
      } else if ([c isEqualToString:@"space"]) { Space(a); Run(0.15); }
      else if ([c isEqualToString:@"on"]) [a.win makeFirstResponder:Button(a.col, v)];
      else if ([c isEqualToString:@"read"]) out[v] = Read(a);
    }
    printf("%s\n", [[NSString alloc] initWithData:[NSJSONSerialization dataWithJSONObject:out options:0 error:nil] encoding:NSUTF8StringEncoding].UTF8String);
    [NSApp terminate:nil];
  }
  return 0;
}
`;

let dir = '';
test.after(() => { if (dir) fs.rmSync(dir, { recursive: true, force: true }); });
// Runs the steps in the app (built once) and returns what each "read" saw, by its name.
function use(steps, data) {
  if (!dir) {
    dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-training-'));
    for (const [from, to] of [['apps/core/app/password.js', 'app'], ['apps/core/app/kb.js', 'app'], ['apps/core/app/engine.js', 'app'], ['apps/shared/lessons.json', 'qac/shared']]) {
      fs.mkdirSync(path.join(dir, to), { recursive: true });
      fs.copyFileSync(path.join(ROOT, from), path.join(dir, to, path.basename(from)));
    }
    fs.writeFileSync(path.join(dir, 'driver.m'), DRIVER);
    const c = spawnSync('/usr/bin/clang', ['-fobjc-arc', '-Wall', '-Wno-deprecated-declarations', '-mmacosx-version-min=10.12', '-Dmain=QacAppMain', '-I', SRC]
      .concat(fs.readdirSync(SRC).filter((f) => f.endsWith('.m')).map((f) => path.join(SRC, f)), [path.join(dir, 'driver.m')],
        ...['Cocoa', 'JavaScriptCore', 'QuartzCore', 'CoreText'].map((f) => ['-framework', f]), ['-o', path.join(dir, 'pages')]), { encoding: 'utf8' });
    assert.equal(c.status, 0, c.stderr);
  }
  fs.writeFileSync(path.join(dir, 'steps.json'), JSON.stringify(steps));
  const r = spawnSync(path.join(dir, 'pages'), [path.join(dir, 'steps.json')], { encoding: 'utf8', timeout: 60000,
    env: Object.assign({}, process.env, { QAC_DATA_DIR: data || path.join(dir, 'data'), QAC_TEST_CONTROL: dir }) });
  assert.equal(r.status, 0, r.stderr);
  return JSON.parse(r.stdout.trim().split('\n').pop());
}

test('Mac password page: a chosen example comes into view; what is typed or pasted over it is hidden; Show and Hide keep the caret', { skip }, () => {
  const out = use([['size', 1240, 820], ['show', 'passwords'], ['end'], ['read', 'far'],
    ['do', 'pwexample 0'], ['read', 'chosen'],
    ['type', 'F'], ['type', 'l'], ['type', 'uffy2015'], ['read', 'typed'],
    ['do', 'pwexample 2'], ['caret', 9], ['delete'], ['read', 'deleted'], ['caret', 2], ['paste', 'MyOwn'], ['type', '1'], ['read', 'pasted'],
    // an accent waits for its letter in the shown box, then the letter is hidden
    ['do', 'pwexample 0'], ['accent', '\u00b4'], ['read', 'accent'], ['type', '\u00e9'], ['read', 'letter'],
    ['do', 'pwexample 0'], ['paste', 'Moon!Kettle7-Grape-Socks'.repeat(3)], ['read', 'long'],
    ['do', 'pwshow'], ['do', 'pwexample 0'], ['type', 'mine'], ['read', 'asked'],
    ['caret', 2], ['do', 'pwhide'], ['type', '7'], ['type', '!'], ['read', 'hid'],
    ['on', 'Show'], ['space'], ['read', 'key'], ['space'], ['read', 'key again']]);
  const box = (o) => [o.shown, o.hidden, o.button, o.focus];
  assert.ok(out.far.card[1] < 0, 'at the examples the box is out of sight: ' + out.far.card);
  assert.ok(out.chosen.card[0] >= 0 && out.chosen.card[1] <= out.chosen.card[2], 'the box and its rating are in view: ' + out.chosen.card);
  assert.deepEqual(box(out.chosen), ['password', '', 'Hide', 'shown box']);
  assert.deepEqual(out.chosen.sel, [0, 8], 'all of it is selected');
  assert.deepEqual(box(out.typed), ['', 'Fluffy2015', 'Show', 'hidden box'], 'the person\'s own password is hidden, in the order it was typed');
  assert.ok(out.typed.found.length > 0 && out.typed.found.every((t) => !/Fluffy|2015/.test(t)), 'its pieces are not named: ' + out.typed.found);
  assert.deepEqual(box(out.deleted), ['P@ssw0rd', '', 'Hide', 'shown box'], 'a letter of the example deleted: still the example');
  assert.deepEqual(box(out.pasted), ['', 'P@MyOwn1ssw0rd', 'Show', 'hidden box']);
  assert.deepEqual(box(out.accent), ['\u00b4', '', 'Hide', 'shown box']);
  assert.deepEqual(box(out.letter), ['', '\u00e9', 'Show', 'hidden box']);
  assert.deepEqual(box(out.long), ['', 'Moon!Kettle7-Grape-Socks'.repeat(3).slice(0, 64), 'Show', 'hidden box'], 'a long paste is cut at 64');
  assert.deepEqual(out.long.heard, ['Strength: Very weak. This is based on a commonly used password.', 'Strength: Fair. Repeating the same text adds length without much extra protection.'], 'the example, then the person\'s own');
  assert.deepEqual(box(out.asked), ['mine', '', 'Hide', 'shown box'], 'Show was pressed: it stays shown');
  assert.deepEqual(box(out.hid), ['', 'mi7!ne', 'Show', 'hidden box'], 'typing goes on where the caret was');
  assert.deepEqual(box(out.key), ['mi7!ne', '', 'Hide', 'Hide'], 'Show pressed with the keyboard keeps it');
  assert.deepEqual(box(out['key again']).concat(out['key again'].top), ['', 'mi7!ne', 'Show', 'Show', out.key.top], 'so the next press hides it again');
});

test('Mac password page: shortcut examples explain risk without a countdown', { skip }, () => {
  const steps = [['size', 720, 560], ['show', 'passwords']];
  const examples = require('../apps/core/app/password.js').examples.filter(e => e.button);
  assert.equal(examples.length, 3);
  for (const e of examples) steps.push(['on', e.button], ['space'], ['read', e.button]);
  const states = use(steps);
  for (const e of examples) {
    const q = states[e.button];
    assert.equal(q.shown, e.text);
    assert.deepEqual(q.cut, []);
    assert.ok(q.texts.includes(require('../apps/core/app/password.js').check(e.text).reason));
    assert.ok(q.found.join(' ').includes('This example is public.'));
    assert.doesNotMatch(q.said.concat(q.heard).join(' '), /Time to guess|Instantly|Over 100 years/i);
  }
});

test('Mac password page: VoiceOver is told the result and whether each check is met; equal findings are one line; no green tick below Strong', { skip }, () => {
  const out = use([['show', 'passwords'], ['read', 'empty'], ['do', 'pwexample 0'], ['read', 'weak'], ['do', 'pw kT7#pQ'], ['read', 'short'],
    ['do', 'pwhide'], ['do', 'pw blue dog red cat'], ['read', 'same'], ['do', 'pw Moon!Kettle7-Grape-Socks'], ['read', 'strong']]);
  for (const t of ['Waiting for a password', 'What stands out', '16 characters or more']) assert.ok(out.empty.said.includes(t), t + ' in ' + out.empty.said.slice(0, 14));
  for (const t of ['Strength: Very weak', 'This is based on a commonly used password.', '16 characters or more, not met', 'Not a common password, not met', 'No easy patterns, met']) {
    assert.ok(out.weak.said.includes(t), t + ' in ' + out.weak.said.slice(0, 18));
  }
  assert.deepEqual(out.weak.heard, ['Strength: Very weak. This is based on a commonly used password.'], 'said when it changes');
  for (const [k, q] of Object.entries(out)) assert.equal(q.name, 'Type a password', k + ': the box keeps its name once something is typed');
  assert.equal(out.short.found[0], 'Try a longer, randomly generated password.');
  assert.deepEqual(out.same.found, ['Easy to guess:', 'A common word or name (4 times)', 'Next step: Use a passphrase generator to pick five unrelated words. Picture them together to remember them.']);
  assert.equal(out.strong.found[0], 'No obvious pattern found.');
});

test('Mac lessons: the keyboard and VoiceOver go on with the lesson; every picture is called an example; an answer says if it is right', { skip }, () => {
  const l = book.lessons[0], steps = l.steps;
  assert.deepEqual(steps.map((s) => s.kind === 'quiz'), [false, false, true], 'the first lesson ends with its question');
  const q = steps[2], wrong = q.choices.findIndex((c, i) => i !== q.answer);
  const out = use([['size', 720, 560], ['show', 'lessons'], ['read', 'home'], ['on', 'Start the first lesson'], ['space'], ['read', 's0'], ['space'], ['read', 's1'], ['space'], ['read', 's2'],
    ['on', q.choices[wrong]], ['space'], ['read', 'answer'], ['space'], ['read', 'done'], ['on', 'All lessons'], ['space'], ['read', 'list'],
    ['do', 'lesson popups 0'], ['read', 'popups'], ['do', 'lesson accounts 1'], ['read', 'accounts'], ['do', 'lesson video 0'], ['read', 'video']]);
  assert.equal(out.home.focus, '', 'opened from the sidebar: the keyboard stays there');
  assert.deepEqual([out.s0.focus, out.s0.heard], ['Next', [steps[0].title]]);
  assert.deepEqual([out.s1.focus, out.s1.heard], ['Next', [steps[1].title]]);
  assert.deepEqual([out.s2.focus, out.s2.heard], [q.choices[0], [q.question]], 'a question: its first answer');
  assert.deepEqual([out.answer.focus, out.answer.heard], ['Finish lesson', ['Not quite. ' + q.wrong]]);
  assert.ok(out.answer.said.includes('button: ' + q.choices[q.answer] + ' Right answer.'));
  assert.ok(out.answer.said.includes('button: ' + q.choices[wrong] + ' Your answer, not right.'));
  assert.deepEqual([out.done.focus, out.done.heard], ['Next lesson', ['Lesson complete']]);
  assert.ok(out.done.said.includes('text: ' + l.habit), 'the habit, drawn as a sign, is read');
  assert.ok(!out.done.texts.some((t) => /could not be saved/.test(t)));
  assert.deepEqual([out.list.focus, out.list.heard], ['Continue: ' + book.lessons[1].title, [book.title]]);
  // (the button that goes on is far down in this small window: the page still opens at its top)
  for (const k of ['s0', 's1', 's2', 'done', 'list']) assert.equal(out[k].top, 0, k);
  // The band over a picture, and its name.
  const image = (o) => o.said.find((t) => t.startsWith('image: '));
  assert.ok(out.popups.texts.includes('Example of a scam. Not real.') && !out.popups.said.includes('Example of a scam. Not real.'), 'on show, and read once');
  assert.match(image(out.popups), /^image: Picture, example of a scam, not real: Security alert \S+ .*infected/);
  assert.match(image(out.accounts), /^image: Picture, example, not real: Sign-in request/);
  assert.match(image(out.video), /^image: Picture, example of a scam, not real: Video call Chief financial officer, Colleague/);
});

test('Mac lessons: progress that cannot be saved is said on the finish screen', { skip }, () => {
  const out = use([['show', 'lessons']]);   // (builds the pages)
  assert.deepEqual(out, {});
  const file = path.join(dir, 'a-file');
  fs.writeFileSync(file, '');
  const bad = use([['do', 'lesson ai done'], ['read', 'done']], path.join(file, 'data'));
  assert.ok(bad.done.texts.includes('Your progress could not be saved on this Mac.'), String(bad.done.texts));
});

test('Mac training pages: no words are cut off, from the usual window down to the smallest', { skip }, () => {
  const steps = [];
  for (const [w, h] of [[1240, 820], [960, 700], [720, 560]]) {
    const see = (n) => steps.push(['read', w + ' ' + n]);
    steps.push(['size', w, h], ['show', 'ai']); see('ai');
    steps.push(['show', 'passwords']); see('passwords');
    for (const t of ['kT7#pQ', 'blue dog red cat', 'Sunny1985!qwerty,1234 Pat', 'chocolatecake', 'Moon!Kettle7-Grape-Socks']) { steps.push(['do', 'pw ' + t]); see('hidden ' + t); }
    steps.push(['do', 'pwshow'], ['do', 'pw Sunny1985!qwerty,1234 Pat']); see('shown');
    steps.push(['show', 'lessons']); see('lessons');
    for (const l of book.lessons) {
      l.steps.forEach((s, i) => {
        steps.push(['do', 'lesson ' + l.id + ' ' + i]); see(l.id + ':' + i);
        if (s.kind === 'quiz') { steps.push(['do', 'lessonpick 0']); see(l.id + ':' + i + ' answered'); }
      });
      steps.push(['do', 'lesson ' + l.id + ' done']); see(l.id + ' done');
    }
  }
  const out = use(steps);
  assert.ok(Object.keys(out).length > 100);
  for (const [k, o] of Object.entries(out)) {
    assert.deepEqual(o.cut, [], k);
    if ('inside' in o) assert.ok(o.inside, k + ': the next step is inside its card');
  }
});
