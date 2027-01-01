// Scroll bars: wherever a page or list needs one, it shows and stays visible (never hidden, faded
// or too faint to see), in both apps, on Windows and on a Mac.
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');

const ROOT = path.join(__dirname, '..');
const read = (rel) => fs.readFileSync(path.join(ROOT, rel), 'utf8');

// WCAG contrast ratio of two #RRGGBB colours.
function lum(hex) {
  const c = [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16) / 255).map((v) => (v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4)));
  return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2];
}
const contrast = (a, b) => { const x = lum(a), y = lum(b); return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05); };

const WPF = ['apps/windows/QacWindow.xaml.ps1', 'apps/core/collect/UpdateWindow.ps1'];

test('Windows windows: the scroll bar is a grey track with a darker handle (3:1 or more), and the track can be clicked', () => {
  for (const f of WPF) {
    const t = read(f);
    const m = t.match(/<Style TargetType="ScrollBar">[\s\S]*?\n {4}<\/Style>/);
    assert.ok(m, f + ': a ScrollBar style');
    const s = m[0];
    const trough = (s.match(/x:Name="Trough" Background="(#[0-9A-Fa-f]{6})"/) || [])[1];
    const handle = (s.match(/x:Name="Handle" CornerRadius="\d+" Background="(#[0-9A-Fa-f]{6})"/) || [])[1];
    assert.ok(trough && handle, f + ': a track and a handle with their own colours');
    assert.ok(contrast(handle, trough) >= 3, f + ': handle ' + handle + ' on track ' + trough + ' is ' + contrast(handle, trough).toFixed(2) + ':1');
    assert.match(s, /<Setter Property="Width" Value="1[2-9]"\/>/, f + ': wide enough to see and grab');
    assert.match(s, /PageUpCommand/, f + ': clicking above the handle pages up');
    assert.match(s, /PageDownCommand/, f + ': clicking below the handle pages down');
    assert.doesNotMatch(s, /Opacity="0|Visibility="(Hidden|Collapsed)"/, f + ': nothing in it is hidden or see-through');
  }
});

test('Windows windows: every page and list scroll area shows its scroll bar when needed (Auto), never Hidden', () => {
  for (const f of WPF) {
    const t = read(f);
    for (const sv of t.match(/<ScrollViewer\b[^>]*>/g) || []) {
      if (/PART_ContentHost/.test(sv)) continue;   // inside a one-line text box
      assert.doesNotMatch(sv, /VerticalScrollBarVisibility="(Hidden|Disabled)"/, f + ': ' + sv);
      assert.match(sv, /VerticalScrollBarVisibility="(Auto|Visible)"/, f + ': ' + sv);
    }
  }
  // The update screens switch one off only on the choose screen's outer scroller, while its two
  // columns each scroll on their own (docs\DESIGN.md "Small screens").
  const upd = read('apps/core/collect/UpdateWindow.ps1');
  for (const l of upd.split(/\r?\n/).filter((x) => /ScrollBarVisibility\s*=\s*'(Hidden|Disabled)'/.test(x))) assert.match(l, /\$S\.ChooseScroll\.VerticalScrollBarVisibility = 'Disabled'/, l);
  // The only code that hides them is for pictures taller than the screen (-Preview), where
  // nothing scrolls.
  const app = read('apps/windows/QacApp.ps1');
  for (const l of app.split(/\r?\n/).filter((x) => /ScrollBarVisibility\s*=\s*'Hidden'/.test(x))) assert.match(l, /foreach \(\$sv in/, l);
  assert.equal((app.match(/ScrollBarVisibility\s*=\s*'Hidden'/g) || []).length, 1);
  assert.match(app, /function Set-QacPreview[\s\S]*?QAC_PREVIEW_SIZE[\s\S]*?VerticalScrollBarVisibility = 'Hidden'/);
});

test('Guard & Guide for Mac: the page keeps the classic scroll bar (never the kind that fades away), with room for it', () => {
  const m = read('apps/mac/src/QacMain.m');
  assert.match(m, /- \(void\)keepScrollBars \{[\s\S]*?scrollerStyle = NSScrollerStyleLegacy/);
  assert.match(m, /\[self keepScrollBars\];\s*\[\[NSNotificationCenter defaultCenter\] addObserver:self selector:@selector\(scrollerStyleChanged:\)\s*name:NSPreferredScrollerStyleDidChangeNotification/,
    'set when the window is made, and again whenever macOS changes its scroll bar style');
  assert.match(m, /- \(void\)scrollerStyleChanged:[\s\S]*?\[self keepScrollBars\];[\s\S]*?\[self layoutContent\];/);
  assert.match(m, /self\.scroll\.autohidesScrollers = YES;/, 'hidden only while everything fits');
  // The page leaves room for the bar (it is beside the page, not over it), and the column is as
  // wide as the room beside the sidebar less its margins and the bar; the narrowest window (720,
  // with the rail of icons) still has room for the narrowest column, so no sideways scroll bar.
  assert.match(m, /contentSizeForFrameSize:self\.scroll\.frame\.size horizontalScrollerClass:nil\s*verticalScrollerClass:\(dh > clipH \+ 0\.5 \? \[NSScroller class\] : nil\)/);
  assert.match(m, /CGFloat sbw = \[NSScroller scrollerWidthForControlSize:NSControlSizeRegular scrollerStyle:NSScrollerStyleLegacy\];\s*return MAX\(kQColMin, MIN\(kQColMax, floor\(\(width - rail - sbw - 2 \* 20\) \/ 10\) \* 10\)\);/);
  assert.match(m, /self\.win\.contentMinSize = NSMakeSize\(MIN\(720, w\), MIN\(560, h\)\);/);
  const h = read('apps/mac/src/Qac.h'), num = (k) => Number((h.match(new RegExp('#define ' + k + ' ([0-9.]+)')) || [])[1]);
  assert.ok(720 - num('kQRailNarrow') - 16 - 2 * 20 >= num('kQColMin'), 'the narrowest window has room for the narrowest column');
  assert.match(m, /- \(void\)endColumn:\(CGFloat\)y \{\s*self\.col\.frame = [^\n]*\n\s*\[self placeColumn\];\s*\}/, 'one place sizes the page');
  // The list in a sheet (QacFix.m) keeps the same kind, set back with the page's, and it has room beside the lines.
  assert.match(m, /if \(self\.fixScroll && self\.fixScroll\.scrollerStyle != NSScrollerStyleLegacy\) self\.fixScroll\.scrollerStyle = NSScrollerStyleLegacy;/);
  const fix = read('apps/mac/src/QacFix.m');
  assert.match(fix, /initWithFrame:NSMakeRect\([^\n]*\[NSScroller scrollerWidthForControlSize:NSControlSizeRegular scrollerStyle:NSScrollerStyleLegacy\][\s\S]{0,120}autohidesScrollers = YES;[\s\S]{0,200}self\.fixScroll = sc;\s*\[self keepScrollBars\];/);
  // No other scroll view in the app that could fade its scroll bar.
  for (const f of fs.readdirSync(path.join(ROOT, 'apps/mac/src')).filter((x) => x.endsWith('.m'))) {
    const s = read('apps/mac/src/' + f);
    const n = (s.match(/\[NSScrollView alloc\]/g) || []).length;
    assert.equal(n, ['QacMain.m', 'QacFix.m'].includes(f) ? 1 : 0, f + ' makes ' + n + ' scroll views');
  }
});
