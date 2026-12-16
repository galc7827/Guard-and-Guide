// Scroll bars: wherever a page or list needs one, it shows and stays visible (never hidden, faded
// or too faint to see), in every window of the kit and both QAC apps, on Windows and on a Mac.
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

const WPF = ['apps/windows/QacWindow.xaml.ps1', 'apps/core/collect/StartWindow.ps1', 'apps/core/collect/UpdateWindow.ps1'];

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
  // The only code that hides them is for pictures taller than the screen (-Preview), where
  // nothing scrolls.
  const app = read('apps/windows/QacApp.ps1');
  for (const l of app.split(/\r?\n/).filter((x) => /ScrollBarVisibility\s*=\s*'Hidden'/.test(x))) assert.match(l, /foreach \(\$sv in/, l);
  assert.equal((app.match(/ScrollBarVisibility\s*=\s*'Hidden'/g) || []).length, 1);
  assert.match(app, /function Set-QacPreview[\s\S]*?QAC_PREVIEW_SIZE[\s\S]*?VerticalScrollBarVisibility = 'Hidden'/);
});

test('QAC Mac Guardian: the page keeps the classic scroll bar (never the kind that fades away), with room for it', () => {
  const m = read('apps/mac/src/QacMain.m');
  assert.match(m, /- \(void\)keepScrollBars \{[\s\S]*?scrollerStyle = NSScrollerStyleLegacy/);
  assert.match(m, /\[self keepScrollBars\];\s*\[\[NSNotificationCenter defaultCenter\] addObserver:self selector:@selector\(scrollerStyleChanged:\)\s*name:NSPreferredScrollerStyleDidChangeNotification/,
    'set when the window is made, and again whenever macOS changes its scroll bar style');
  assert.match(m, /- \(void\)scrollerStyleChanged:[\s\S]*?\[self keepScrollBars\];[\s\S]*?\[self layoutContent\];/);
  assert.match(m, /self\.scroll\.autohidesScrollers = YES;/, 'hidden only while everything fits');
  // The page leaves room for the bar (it is beside the page, not over it), and the narrowest
  // window still has room for the column, its margins and the bar, so no sideways scroll bar.
  assert.match(m, /contentSizeForFrameSize:self\.scroll\.frame\.size horizontalScrollerClass:nil\s*verticalScrollerClass:\(dh > clipH \+ 0\.5 \? \[NSScroller class\] : nil\)/);
  assert.match(m, /scrollerWidthForControlSize:NSControlSizeRegular scrollerStyle:NSScrollerStyleLegacy\];\s*self\.win\.contentMinSize = NSMakeSize\(MIN\(kQRailW \+ QW \+ 2 \* 20 \+ sbw, w\)/);
  assert.match(m, /- \(void\)endColumn:\(CGFloat\)y \{\s*self\.col\.frame = [^\n]*\n\s*\[self placeColumn\];\s*\}/, 'one place sizes the page');
  // No other scroll view in the app that could fade its scroll bar.
  for (const f of fs.readdirSync(path.join(ROOT, 'apps/mac/src')).filter((x) => x.endsWith('.m'))) {
    const s = read('apps/mac/src/' + f);
    const n = (s.match(/\[NSScrollView alloc\]/g) || []).length;
    assert.equal(n, f === 'QacMain.m' ? 1 : 0, f + ' makes ' + n + ' scroll views');
  }
});

const WEB = ['apps/core/collect/mac-update/start.html', 'apps/core/collect/mac-update/window.html', 'kit/Check-Up Reports.html'];

function webRules(t) {
  const rule = (sel) => { const m = t.match(new RegExp('(^|\\n)\\s*' + sel.replace(/[-:]/g, (c) => '\\' + c) + '\\s*\\{([^}]*)\\}')); return m ? m[2] : null; };
  return { bar: rule('::-webkit-scrollbar'), track: rule('::-webkit-scrollbar-track'), thumb: rule('::-webkit-scrollbar-thumb') };
}

test('web windows and the reports page: scroll bars are styled for every scroll area (always shown), a track with a darker handle', () => {
  for (const f of WEB) {
    const t = read(f);
    const r = webRules(t);
    assert.ok(r.bar && r.track && r.thumb, f + ': the scroll bar, its track and its handle are styled for the whole page (not only in a browser preview)');
    assert.doesNotMatch(t, /body\.framed ::-webkit-scrollbar/, f + ': not only in the browser preview');
    assert.match(r.bar, /width:\s*1[2-9]px/, f);
    const tr = (r.track.match(/background:\s*(#[0-9A-Fa-f]{6})/) || [])[1];
    const th = (r.thumb.match(/background:\s*(#[0-9A-Fa-f]{6})/) || [])[1];
    assert.ok(tr && th, f + ': colours for the track and the handle');
    assert.ok(contrast(th, tr) >= 3, f + ': handle ' + th + ' on track ' + tr + ' is ' + contrast(th, tr).toFixed(2) + ':1');
    assert.doesNotMatch(t, /scrollbar-width:\s*none|::-webkit-scrollbar\s*\{[^}]*display:\s*none/, f + ': never hidden');
  }
});

test('report preview: its scroll bar is shown too, and the saved report is left exactly as made', () => {
  const b = read('apps/core/app/builder.js');
  const css = (b.match(/const PREVIEW_SCROLL_CSS = ([\s\S]*?);\r?\n/) || [])[1];
  assert.ok(css, 'the preview has its own scroll bar style');
  const tr = (css.match(/scrollbar-track\{background:(#[0-9A-Fa-f]{6})/) || [])[1];
  const th = (css.match(/scrollbar-thumb\{min-height:\d+px;background:(#[0-9A-Fa-f]{6})/) || [])[1];
  assert.ok(tr && th && contrast(th, tr) >= 3);
  assert.match(b, /lastHtml = html;[\s\S]*?frame\.srcdoc = html\.indexOf\('<\/head>'\) >= 0 \? html\.replace\('<\/head>', PREVIEW_SCROLL_CSS \+ '<\/head>'\)/);
  assert.doesNotMatch(read('apps/core/app/render.js'), /webkit-scrollbar/, 'the report itself (saved, printed, emailed) is unchanged');
});
