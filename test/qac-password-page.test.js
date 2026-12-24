'use strict';
// Guard & Guide, the Passwords page on Windows (apps/windows/QacPasswordPage.ps1; what it shows
// and its privacy rules: apps/shared/PASSWORD.md). The page is built in WPF without a window, checked
// with the real checker (QacPassword.ps1) in its second runspace. Windows only.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');

const ROOT = path.join(__dirname, '..');
const WIN = path.join(ROOT, 'apps', 'windows');
const PAGE = path.join(WIN, 'QacPasswordPage.ps1');
const skip = process.platform !== 'win32' && 'Windows only';

// The sidebar names the page for what it does: "Passwords" alone sounded like a place that keeps them.
test('both apps call the page "Password strength" in the sidebar', () => {
  const xaml = fs.readFileSync(path.join(WIN, 'QacWindow.xaml.ps1'), 'utf8');
  assert.match(xaml, /x:Name="NavPasswords"[^>]*Content="Password strength"/);
  const mac = fs.readFileSync(path.join(ROOT, 'apps', 'mac', 'src', 'QacMain.m'), 'utf8');
  assert.match(mac, /@\[@"passwords", @"Password strength"\]/);
  assert.doesNotMatch(xaml + mac, /Content="Passwords"|@"Passwords"/);
});

// Runs a PowerShell snippet with the page loaded; the snippet writes one JSON value last.
const run = (body, env) => {
  const script = [
    "$ErrorActionPreference = 'Stop'",
    'Add-Type -AssemblyName PresentationFramework',
    ". '" + path.join(WIN, 'QacCommon.ps1') + "'",
    ". '" + path.join(ROOT, 'apps', 'core', 'collect', 'WindowParts.ps1') + "'",
    ". '" + path.join(WIN, 'QacPassword.ps1') + "'",
    ". '" + path.join(WIN, 'QacPages.ps1') + "'",
    ". '" + PAGE + "'",
    // Every text on a page, and the lines of "What makes it easier to guess".
    'function Read-QacTexts($el, $list) { if ($el -is [Windows.Controls.TextBlock]) { [void]$list.Add([string]$el.Text) }; foreach ($ch in [Windows.LogicalTreeHelper]::GetChildren([Windows.DependencyObject]$el)) { if ($ch -is [Windows.DependencyObject]) { Read-QacTexts $ch $list } } }',
    'function Read-QacFound { $o = @(); foreach ($c in $script:QacPw.foundList.Children) { if ($c -is [Windows.Controls.TextBlock]) { $o += [string]$c.Text } else { $o += [string]$c.Children[1].Text } }; return , $o }',
    // Lets the page run (its timers and the second runspace) until Done is true.
    'function Wait-QacPw([scriptblock]$Done, [int]$Ms = 20000) { $sw = [Diagnostics.Stopwatch]::StartNew(); while (-not (& $Done) -and $sw.ElapsedMilliseconds -lt $Ms) { $f = New-Object Windows.Threading.DispatcherFrame; $t = New-Object Windows.Threading.DispatcherTimer; $t.Interval = [TimeSpan]::FromMilliseconds(20); $t.Tag = $f; $t.Add_Tick({ param($s, $e) $s.Stop(); $s.Tag.Continue = $false }); $t.Start(); [Windows.Threading.Dispatcher]::PushFrame($f) }; return [bool](& $Done) }',
    // A text's name for a screen reader, and whether a change of it is read out.
    'function Get-QacName($el) { return [Windows.Automation.AutomationProperties]::GetName($el) }',
    'function Get-QacLive($el) { return [string][Windows.Automation.AutomationProperties]::GetLiveSetting($el) }',
    'function Get-QacSegs { @($script:QacPw.segs | ForEach-Object { $_.Color.ToString() }) }',
    body
  ].join('\n');
  const r = spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', script],
    { encoding: 'utf8', timeout: 170000, env: Object.assign({}, process.env, { QAC_NO_MOTION: '1', QAC_MOTION: '' }, env || {}) });
  assert.equal(r.status, 0, r.stderr + r.stdout);
  return JSON.parse(r.stdout.trim().split(/\r?\n/).pop());
};

test('the page builds in the QAC look: wording, checklist, strength, the plain-language explanation, examples with their levels, habits', { skip, timeout: 180000 }, () => {
  const out = run(`
    $p = New-Object Windows.Controls.StackPanel
    Show-QacPasswordPage $p
    $Q = $script:QacPw
    $empty = New-Object System.Collections.ArrayList; Read-QacTexts $p $empty
    $emptySegs = Get-QacSegs
    Set-QacPasswordText 'Fluffy2015' $false $true
    $weak = @{ level = $Q.label.Text; lock = $Q.lock.Tag.closed; masked = (Read-QacFound); reason = $Q.reason.Text; tip = $Q.tip.Text; segs = (Get-QacSegs)
      names = @((Get-QacName $Q.label), (Get-QacName $Q.reason), (Get-QacName $Q.tipText)); live = @((Get-QacLive $Q.label), (Get-QacLive $Q.reason), (Get-QacLive $Q.tipText)); rules = @($script:QacPwRules | ForEach-Object { Get-QacName $Q.rules[$_.id].title }) }
    Set-QacPwReveal $true
    $weak.shown = (Read-QacFound)
    # Nothing to name in it, yet every combination can be tried.
    Set-QacPasswordText 'kT7#pQ' $false $true
    $short = @{ level = $Q.label.Text; found = (Read-QacFound); dot = (Get-QacName $Q.foundList.Children[0].Children[0]) }
    Set-QacPasswordText 'Moon!Kettle7-Grape-Socks' $true $true
    $strong = @{ level = $Q.label.Text; lock = $Q.lock.Tag.closed; segs = (Get-QacSegs); found = (Read-QacFound); dot = (Get-QacName $Q.foundList.Children[0].Children[0]) }
    $legacy = $true; $asked = [AppContext]::TryGetSwitch('Switch.UseLegacyAccessibilityFeatures', [ref]$legacy)
    $pills = @{}; foreach ($k in $Q.pills.Keys) { $pills[$k] = @{ text = [string]$Q.pills[$k].Child.Text; shown = [string]$Q.pills[$k].Visibility } }
    $all = New-Object System.Collections.ArrayList; Read-QacTexts $p $all
    $info = Get-QacPasswordPage
    ConvertTo-Json -Compress -Depth 6 -InputObject @{ empty = @($empty); emptySegs = $emptySegs; weak = $weak; short = $short; strong = $strong; hears = ($asked -and -not $legacy); pills = $pills; all = @($all)
      rules = @($script:QacPwRules | ForEach-Object { $_.title }); engine = @((Get-QacPasswordCheck -Text 'x').checks | ForEach-Object { $_.title })
      page = $info.page; examples = @($info.examples | ForEach-Object { $_.text }); lessons = @($info.lessons | ForEach-Object { $_.title }); mfa = @(@($info.mfa.title, $info.mfa.text, $info.mfa.note) + @($info.mfa.points))
      boxMax = $Q.box.MaxLength; textMax = $Q.text.MaxLength; undo = $Q.text.IsUndoEnabled; menu = [Windows.Controls.ContextMenuService]::GetIsEnabled($Q.text)
      spell = [Windows.Controls.SpellCheck]::GetIsEnabled($Q.text); ime = [Windows.Input.InputMethod]::GetIsInputMethodEnabled($Q.text); drop = $Q.text.AllowDrop }`);
  for (const t of [out.page.title, out.page.intro, out.page.privacy, out.page.checksTitle, out.page.foundTitle, out.page.examplesTitle, out.page.examplesNote, out.page.lessonsTitle, 'Waiting for a password', out.page.reasonTitle, out.page.prompt]) assert.ok(out.empty.includes(t), 'shows ' + t);
  for (const t of out.rules.concat(out.examples, out.lessons)) assert.ok(out.empty.includes(t), 'shows ' + t);
  // 2-step verification (MFA) has its own card, with every word of it, before the examples.
  assert.equal(out.mfa.length, 7);
  for (const t of out.mfa) assert.ok(out.empty.includes(t), 'the 2-step verification card shows ' + t);
  assert.ok(out.empty.indexOf(out.mfa[0]) < out.empty.indexOf(out.page.examplesTitle), 'the card comes before the examples');
  assert.deepEqual(out.rules, out.engine, 'the checklist before typing has the checker\'s own titles, in its order');
  // Grown-up: no wall of bricks, no typing effect, no childish words.
  assert.ok(!out.all.some((t) => /brick|wall|watch it being typed|super strong|dinosaur|blink/i.test(t)), 'no bricks or childish words');
  assert.deepEqual(out.emptySegs, Array(5).fill('#FFEAECF0'), 'the empty meter is five grey parts');
  assert.equal(out.weak.level, 'Very weak');
  assert.deepEqual(out.weak.segs, ['#FFB42318'].concat(Array(4).fill('#FFEAECF0')), 'Very weak: one red part');
  assert.equal(out.weak.lock, false);
  assert.match(out.weak.reason, /year/);
  assert.doesNotMatch(out.all.join(' '), /Time to guess|Instantly|Over 100 years/);
  assert.ok(out.weak.tip.length > 0);
  assert.deepEqual(out.weak.masked, ['Easy to guess:', 'A common word or name', 'A year'], 'under "How to improve it", what was found is not advice');
  for (const t of out.weak.masked) assert.ok(!/Fluffy|2015/.test(t), 'while hidden, no piece of the password is shown: ' + t);
  assert.ok(out.weak.shown.some((t) => t.includes('Fluffy')), 'once shown, the pieces are named');
  // For Narrator: the result says what it is and is read out when it changes; a check says if it is met.
  assert.deepEqual(out.weak.names, ['Strength: Very weak', 'What stands out: ' + out.weak.reason, 'Next step: ' + out.weak.tip]);
  assert.deepEqual(out.weak.live, ['Polite', 'Polite', 'Polite']);
  assert.equal(out.hears, true, 'the .NET features Narrator needs for this are on (they are off in PowerShell)');
  assert.deepEqual(out.weak.rules, ['16 characters or more, not met', 'Not a common password, met', 'No easy patterns, not met']);
  assert.deepEqual(out.short, { level: 'Very weak', found: ['Try a longer, randomly generated password.'], dot: 'Needs attention' }, 'no green tick on a very weak password');
  assert.equal(out.strong.level, 'Very strong');
  assert.deepEqual(out.strong.segs, Array(5).fill('#FF0F766E'), 'Very strong: all five parts in teal');
  assert.equal(out.strong.lock, true, 'the lock closes at Strong and up');
  assert.deepEqual(out.strong.found, ['No obvious pattern found.']);
  assert.equal(out.strong.dot, 'Good');
  // Each example shows its level, from the checker.
  assert.deepEqual(Object.keys(out.pills).sort(), out.examples.slice().sort());
  assert.deepEqual(out.pills['password'], { text: 'Very weak', shown: 'Visible' });
  assert.deepEqual(out.pills['canoe-lantern-velvet-onion-orbit'], { text: 'Very strong', shown: 'Visible' });
  assert.deepEqual(out.pills['Moon!Kettle7-Grape-Socks'], { text: 'Very strong', shown: 'Visible' });
  assert.equal(out.boxMax, 64); assert.equal(out.textMax, 64);
  assert.equal(out.undo, false, 'the shown box keeps no undo history');
  assert.equal(out.menu, false, 'the shown box has no Copy menu');
  assert.equal(out.spell, false, 'no spelling check on the shown box');
  assert.equal(out.ime, false, 'no input method on the shown box');
  assert.equal(out.drop, false, 'nothing is dragged in or out of the shown box');
});

test('quick examples use the regular private example handler and explain the result', { skip }, () => {
  const out = run(`
    $panel = New-Object Windows.Controls.StackPanel
    Show-QacPasswordPage $panel
    $q = $script:QacPw
    $result = @()
    foreach ($wrap in $panel.Children) {
        if ($wrap -isnot [Windows.Controls.WrapPanel]) { continue }
        foreach ($b in $wrap.Children) {
            $b.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
            if (!(Wait-QacPw { $q.foundGen -eq $q.gen -and $null -ne $q.lastFound })) { throw 'Example did not finish' }
            $result += @{ name = $b.Content; text = $q.text.Text; reason = $q.reason.Text; tip = $q.tip.Text }
        }
    }
    ConvertTo-Json -InputObject $result -Compress`);
  const P = require('../apps/core/app/password.js');
  assert.equal(out.length, 3);
  assert.deepEqual(out, P.examples.filter(e => e.button).map(e => {
    const r = P.check(e.text);
    return {name:e.button, text:e.text, reason:r.reason, tip:r.tip};
  }));
});

// Without its word lists the checker would call every common word strong.
test('when the word lists are missing or damaged, the page says so and rates nothing', { skip, timeout: 180000 }, () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'qac-pw-lists-'));
  try {
    for (const d of ['windows', 'shared']) fs.mkdirSync(path.join(dir, d));
    const engine = path.join(dir, 'windows', 'QacPassword.ps1'), lists = path.join(dir, 'shared', 'password.json');
    fs.copyFileSync(path.join(WIN, 'QacPassword.ps1'), engine);
    const open = () => run(`
    . '${engine}'
    $script:QacPwFile = '${engine}'; $script:QacPwLists = '${lists}'
    $p = New-Object Windows.Controls.StackPanel
    Show-QacPasswordPage $p
    $label = $script:QacPw.label
    $script:QacPw.box.Password = 'sunshine princess monkey dragon'
    $said = { foreach ($c in $p.Children) { if ((Get-QacName $c) -like 'The password checker could not*') { return $c } } }
    $ok = Wait-QacPw { $null -ne (& $said) }
    $texts = New-Object System.Collections.ArrayList; Read-QacTexts $p $texts
    # Opened again: the same words, and no new try.
    Show-QacPasswordPage $p
    [void](Wait-QacPw { $false } 300)
    $again = New-Object System.Collections.ArrayList; Read-QacTexts $p $again
    ConvertTo-Json -Compress -InputObject @{ ok = $ok; level = $label.Text; live = $(if ($ok) { Get-QacLive (& $said) }); texts = @($texts); again = @($again); busy = ($null -ne $script:QacPwWorker.job); box = ($null -ne $script:QacPw.box) }`);
    const page = require('../apps/core/app/password.js').page;
    const check = (o, what) => {
      assert.equal(o.level, 'Waiting for a password', what + ': not rated');
      assert.deepEqual(o.texts, [page.title, page.intro, page.privacy, 'The password checker could not be opened. Reinstalling Guard & Guide puts it back.'], what);
      assert.deepEqual([o.again, o.live, o.busy, o.box], [o.texts, 'Polite', false, false], what);
    };
    check(open(), 'missing');
    fs.writeFileSync(lists, fs.readFileSync(path.join(ROOT, 'apps', 'shared', 'password.json'), 'utf8').slice(0, 9000));
    check(open(), 'cut off');
  } finally { fs.rmSync(dir, { recursive: true, force: true }); }
});

test('choosing an example or showing the box never shows pieces of an earlier password (each result belongs to its own text)', { skip, timeout: 180000 }, () => {
  const out = run(`
    $p = New-Object Windows.Controls.StackPanel
    Show-QacPasswordPage $p
    $Q = $script:QacPw
    # Everything the shown box ever holds, and what was found at each of those moments.
    $script:seen = New-Object System.Collections.ArrayList
    $script:foundSeen = New-Object System.Collections.ArrayList
    $Q.text.Add_TextChanged({ [void]$script:seen.Add([string]$script:QacPw.text.Text); foreach ($t in (Read-QacFound)) { [void]$script:foundSeen.Add($t) } })
    # A password typed hidden and checked; then an example is chosen.
    Set-QacPasswordText 'Fluffy2015' $false $true
    $before = Read-QacFound
    Select-QacPwExample 'password'
    $right = Read-QacFound
    $ok1 = Wait-QacPw { $script:QacPw.foundGen -eq $script:QacPw.gen -and $null -ne $script:QacPw.lastFound }
    $after = @{ found = (Read-QacFound); level = $Q.label.Text; text = $Q.text.Text }
    foreach ($t in (Read-QacFound)) { [void]$script:foundSeen.Add($t) }
    $seen1 = @($script:seen); $foundSeen1 = @($script:foundSeen)
    # A password typed hidden, then changed (not checked yet), then shown: its pieces wait for its own check.
    Set-QacPasswordText 'Fluffy2015' $false $true
    $Q.box.Password = 'Fluffy2015x'
    Set-QacPwReveal $true
    $early = Read-QacFound
    $ok2 = Wait-QacPw { $script:QacPw.foundGen -eq $script:QacPw.gen }
    $late = Read-QacFound
    Clear-QacPasswordPage $true
    ConvertTo-Json -Compress -Depth 4 -InputObject @{ before = $before; right = $right; ok1 = $ok1; after = $after; seen = $seen1; foundSeen = $foundSeen1; early = $early; ok2 = $ok2; late = $late }`);
  assert.ok(out.before.length > 0 && out.before.every((t) => !/Fluffy|2015/.test(t)), 'hidden: found, not named');
  assert.ok(out.right.every((t) => !/Fluffy|2015/.test(t)), 'right after choosing the example, nothing of the earlier password: ' + out.right);
  assert.ok(out.seen.every((t) => t === '' || t === 'password'), 'the shown box only ever held the example: ' + out.seen);
  assert.ok(out.foundSeen.every((t) => !/Fluffy|2015/.test(t)), 'no piece of the earlier password at any moment: ' + out.foundSeen);
  assert.equal(out.ok1, true, 'the example was checked');
  assert.equal(out.after.text, 'password');
  assert.equal(out.after.level, 'Very weak');
  assert.ok(out.after.found.some((t) => t.includes('("password")')), 'the example\'s own pieces are named: ' + out.after.found);
  assert.ok(out.early.length > 0 && out.early.every((t) => !/Fluffy|2015/.test(t)), 'shown before its own check: not named yet: ' + out.early);
  assert.equal(out.ok2, true, 'the changed text was checked');
  assert.ok(out.late.some((t) => t.includes('Fluffy')), 'after its own check, its pieces are named: ' + out.late);
});

test('a chosen example comes into view with its rating, and what is typed over it goes into the hidden box', { skip, timeout: 180000 }, () => {
  const out = run(`
    $p = New-Object Windows.Controls.StackPanel
    $sv = New-Object Windows.Controls.ScrollViewer; $sv.Content = $p
    # A window off the screen: the focus and the scrolling only work in one.
    $w = New-Object Windows.Window
    $w.WindowStyle = 'None'; $w.ShowInTaskbar = $false; $w.ShowActivated = $false; $w.WindowStartupLocation = 'Manual'
    $w.Left = -20000; $w.Top = -20000; $w.Width = 960; $w.Height = 700; $w.Content = $sv
    Show-QacPasswordPage $p
    $w.Show()
    $Q = $script:QacPw
    function Read-Box { return @{ shown = $Q.text.Text; hidden = $Q.box.Password; reveal = $Q.reveal; button = [string]$Q.showBtn.Content; focus = [Windows.Input.Keyboard]::FocusedElement.GetType().Name } }
    function Send-Text([string]$T) { [void][Windows.Input.TextCompositionManager]::StartComposition([Windows.Input.TextComposition]::new([Windows.Input.InputManager]::Current, [Windows.Input.Keyboard]::FocusedElement, $T)) }
    $sv.ScrollToEnd(); $sv.UpdateLayout()
    $far = $Q.card.TranslatePoint((New-Object Windows.Point), $sv).Y
    Select-QacPwExample 'password'; $sv.UpdateLayout()
    $chosen = Read-Box; $chosen.selected = $Q.text.SelectedText; $chosen.top = $Q.card.TranslatePoint((New-Object Windows.Point), $sv).Y; $chosen.height = $Q.card.ActualHeight
    # Typed over it, letter by letter.
    $Q.sync = $true
    foreach ($c in 'F', 'l', 'uffy2015') { Send-Text $c }
    $typed = Read-Box; $typed.found = (Read-QacFound); $typed.level = $Q.label.Text
    # Another example; a letter of it deleted (it stays shown), then a password pasted in the middle.
    Select-QacPwExample 'P@ssw0rd!'
    $Q.text.Select(8, 1); $Q.text.SelectedText = ''
    $deleted = Read-Box
    $Q.text.Select(2, 0); $Q.text.SelectedText = 'MyOwn'
    $pasted = Read-Box
    Send-Text '1'; Send-Text '2'
    $on = $Q.box.Password
    # Show pressed: the box stays shown, also after an example.
    Set-QacPwReveal $true
    Select-QacPwExample 'password'
    Send-Text 'mine'
    $asked = Read-Box
    # Hide pressed: what is typed next goes on from the same place, not in front.
    $press = { $Q.showBtn.RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Primitives.ButtonBase]::ClickEvent))) }
    & $press; Send-Text '-7'; Send-Text '!'
    $hid = Read-Box
    $Q.sync = $false
    Clear-QacPasswordPage $true
    $w.Close()
    ConvertTo-Json -Compress -Depth 4 -InputObject @{ far = $far; view = $sv.ViewportHeight; chosen = $chosen; typed = $typed; deleted = $deleted; pasted = $pasted; on = $on; asked = $asked; hid = $hid }`);
  assert.ok(out.far < -300, 'at the examples the box is far above, out of sight: ' + out.far);
  assert.ok(out.chosen.top >= 0 && out.chosen.top + out.chosen.height <= out.view, 'the box and its rating are in view: ' + out.chosen.top);
  delete out.chosen.top; delete out.chosen.height;
  assert.deepEqual(out.chosen, { shown: 'password', hidden: '', reveal: true, button: 'Hide', focus: 'TextBox', selected: 'password' });
  assert.ok(out.typed.found.length > 0 && out.typed.found.every((t) => !/Fluffy|2015/.test(t)), 'its pieces are not named: ' + out.typed.found);
  delete out.typed.found;
  assert.deepEqual(out.typed, { shown: '', hidden: 'Fluffy2015', reveal: false, button: 'Show', focus: 'PasswordBox', level: 'Very weak' }, 'the person\'s own password is hidden, in the order it was typed');
  assert.deepEqual(out.deleted, { shown: 'P@ssw0rd', hidden: '', reveal: true, button: 'Hide', focus: 'TextBox' });
  assert.deepEqual(out.pasted, { shown: '', hidden: 'P@MyOwnssw0rd', reveal: false, button: 'Show', focus: 'PasswordBox' });
  assert.equal(out.on, 'P@MyOwn12ssw0rd', 'typing goes on where the caret was');
  assert.deepEqual(out.asked, { shown: 'mine', hidden: '', reveal: true, button: 'Hide', focus: 'TextBox' });
  assert.deepEqual(out.hid, { shown: '', hidden: 'mine-7!', reveal: false, button: 'Show', focus: 'PasswordBox' });
});

test('privacy: the page is emptied when it is left and when the window closes; nothing is saved, logged, sent or copied', { skip, timeout: 180000 }, () => {
  const out = run(`
    $p = New-Object Windows.Controls.StackPanel
    Show-QacPasswordPage $p
    Set-QacPasswordText 'Fluffy2015' $true $true
    $Q = $script:QacPw
    $before = @{ children = $p.Children.Count; found = @($Q.lastFound).Count; text = $Q.text.Text }
    $box = $Q.box; $shown = $Q.text
    Clear-QacPasswordPage
    $after = @{ children = $p.Children.Count; box = ($null -eq $Q.box); text = ($null -eq $Q.text); found = ($null -eq $Q.lastFound); want = ($null -eq $Q.want)
      oldBox = $box.Password; oldText = $shown.Text }
    Show-QacPasswordPage $p
    $Q2 = $script:QacPw
    $again = @{ box = $Q2.box.Password; text = $Q2.text.Text; reveal = $Q2.reveal; label = $Q2.label.Text; same = [object]::ReferenceEquals($Q, $Q2) }
    Clear-QacPasswordPage $true
    ConvertTo-Json -Compress -Depth 4 -InputObject @{ before = $before; after = $after; again = $again; worker = ($null -eq $script:QacPwWorker) }`);
  assert.ok(out.before.children > 5 && out.before.found > 0 && out.before.text === 'Fluffy2015');
  assert.deepEqual(out.after, { children: 0, box: true, text: true, found: true, want: true, oldBox: '', oldText: '' }, 'left: the boxes are emptied and nothing found is kept');
  assert.deepEqual(out.again, { box: '', text: '', reveal: false, label: 'Waiting for a password', same: false }, 'back again: empty and hidden');
  assert.equal(out.worker, true, 'closing ends the second runspace');
  // The app empties it whenever the page is left and when the window closes.
  const app = fs.readFileSync(path.join(WIN, 'QacApp.ps1'), 'utf8');
  assert.match(app, /\. \(\[IO\.Path\]::Combine\(\$PSScriptRoot, 'QacPasswordPage\.ps1'\)\)/);
  assert.match(app, /if \(\$S\.page -eq 'passwords' -and \$Name -ne 'passwords'\) \{ Clear-QacPasswordPage \}/);
  assert.match(app, /\$win\.Add_Closed\(\{\r?\n\s+\$S = \$script:QS\r?\n\s+try \{ Clear-QacPasswordPage \$true \} catch \{\}/);
  // The page's code never writes, logs, sends or copies anything, and copying from the shown box is cancelled.
  const pw = fs.readFileSync(PAGE, 'utf8').split(/\r?\n/).filter((l) => !/^\s*#/.test(l)).join('\n');
  assert.ok(pw.length > 5000);
  for (const bad of [/Clipboard/i, /Out-File|Set-Content|Add-Content|WriteAll|AppendAll|\[IO\.File\]::(?!ReadAllText)/i, /Write-(Host|Output|Verbose|Debug|Information|Warning)/i, /Start-Process|Invoke-(WebRequest|RestMethod)|Net\.WebClient|HttpClient/i, /ConvertTo-Json|Export-|Start-Transcript/i, /Write-QacLog|Add-QacLog/i]) assert.ok(!bad.test(pw), 'the Passwords page code must not use ' + bad);
  assert.match(pw, /AddCopyingHandler\(\$text, \[Windows\.DataObjectCopyingEventHandler\]\{ param\(\$sender, \$e\) \$e\.CancelCommand\(\) \}\)/);
  // The text reaches the second runspace only as a value: the only script it is given is the checker's own file.
  assert.deepEqual(pw.match(/AddScript\([^)]*\)/g), ['AddScript([IO.File]::ReadAllText($script:QacPwFile)'], 'one AddScript, the checker file');
  assert.match(pw, /AddCommand\('Get-QacPasswordCheck'\)\.AddParameter\('Text', \$t\)/);
  assert.ok(fs.readFileSync(PAGE).every((x) => x < 128), 'pure ASCII');
});
