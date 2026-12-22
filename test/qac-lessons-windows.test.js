'use strict';
// Guard & Guide, the "Scam safety" lessons on Windows (apps/windows/QacLessonsPage.ps1; what they
// show and keep: apps/shared/LESSONS.md, the words: apps/shared/lessons.json). The page is built in WPF
// without a window. Every word asserted here is read from lessons.json: this file never repeats one.
// Windows only.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');

const ROOT = path.join(__dirname, '..');
const WIN = path.join(ROOT, 'apps', 'windows');
const PAGE = path.join(WIN, 'QacLessonsPage.ps1');
const LESSONS = JSON.parse(fs.readFileSync(path.join(ROOT, 'apps', 'shared', 'lessons.json'), 'utf8'));
const SPEC = fs.readFileSync(path.join(ROOT, 'apps', 'shared', 'LESSONS.md'), 'utf8');
const skip = process.platform !== 'win32' && 'Windows only';

const tmp = () => fs.mkdtempSync(path.join(os.tmpdir(), 'qac-lessons-'));

// Runs a PowerShell snippet with the page loaded; the snippet writes one JSON value last. The data
// folder is a fresh temporary one (QAC_DATA_DIR), so nothing real is read or written.
const run = (body, dataDir, env) => {
  const script = [
    "$ErrorActionPreference = 'Stop'",
    '[Console]::OutputEncoding = [Text.Encoding]::UTF8',
    'Add-Type -AssemblyName PresentationFramework',
    ". '" + path.join(WIN, 'QacCommon.ps1') + "'",
    ". '" + path.join(ROOT, 'apps', 'core', 'collect', 'WindowParts.ps1') + "'",
    ". '" + path.join(WIN, 'QacPages.ps1') + "'",
    ". '" + path.join(WIN, 'QacPasswordPage.ps1') + "'",
    ". '" + PAGE + "'",
    // Every text on a page (a text made of runs is read whole), every button, and the names of the markers.
    'function Read-Lt($el, $list) {',
    '  if ($el -is [Windows.Controls.TextBlock]) { $t = [string]$el.Text; if (-not $t) { $t = (@($el.Inlines | ForEach-Object { if ($_ -is [Windows.Documents.Run]) { $_.Text } }) -join "") }; [void]$list.Add($t) }',
    '  if ($el -is [Windows.Controls.Button] -and $el.Content -is [string]) { [void]$list.Add([string]$el.Content) }',
    '  foreach ($ch in [Windows.LogicalTreeHelper]::GetChildren([Windows.DependencyObject]$el)) { if ($ch -is [Windows.DependencyObject]) { Read-Lt $ch $list } }',
    '}',
    'function Read-LtButtons($el, $list) {',
    '  if ($el -is [Windows.Controls.Button]) { [void]$list.Add($el) }',
    '  foreach ($ch in [Windows.LogicalTreeHelper]::GetChildren([Windows.DependencyObject]$el)) { if ($ch -is [Windows.DependencyObject]) { Read-LtButtons $ch $list } }',
    '}',
    'function Read-LtFlags($el, $list) {',
    '  $n = [Windows.Automation.AutomationProperties]::GetName($el); if ($n -like "Flag *") { [void]$list.Add($n) }',
    '  foreach ($ch in [Windows.LogicalTreeHelper]::GetChildren([Windows.DependencyObject]$el)) { if ($ch -is [Windows.DependencyObject]) { Read-LtFlags $ch $list } }',
    '}',
    'function Get-LtTexts($p) { $l = New-Object System.Collections.ArrayList; Read-Lt $p $l; return , $l.ToArray() }',
    'function Get-LtButton($p, [string]$id) { $l = New-Object System.Collections.ArrayList; Read-LtButtons $p $l; foreach ($b in $l) { if ([Windows.Automation.AutomationProperties]::GetAutomationId($b) -eq $id) { return $b } }; return $null }',
    'function Get-LtIds($p) { $l = New-Object System.Collections.ArrayList; Read-LtButtons $p $l; return , @($l | ForEach-Object { [Windows.Automation.AutomationProperties]::GetAutomationId($_) }) }',
    // The names a screen reader is given: a picture's, a button's.
    'function Get-LtPicture($p) { $l = New-Object System.Collections.ArrayList; $q = New-Object System.Collections.Queue; $q.Enqueue($p); while ($q.Count) { $e = $q.Dequeue(); if ($e -is [Windows.Controls.GroupBox]) { [void]$l.Add([Windows.Automation.AutomationProperties]::GetName($e)) }; foreach ($ch in [Windows.LogicalTreeHelper]::GetChildren([Windows.DependencyObject]$e)) { if ($ch -is [Windows.DependencyObject]) { $q.Enqueue($ch) } } }; return , $l.ToArray() }',
    'function Press-Lt($b) { $b.RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Primitives.ButtonBase]::ClickEvent))) }',
    body
  ].join('\n');
  const r = spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-Command', script],
    { encoding: 'utf8', timeout: 170000, env: Object.assign({}, process.env, { QAC_NO_MOTION: '1', QAC_MOTION: '', QAC_DATA_DIR: dataDir }, env || {}) });
  assert.equal(r.status, 0, r.stderr + r.stdout);
  return JSON.parse(r.stdout.trim().split(/\r?\n/).pop());
};

const idOf = (l) => l.id;
const progressFile = (dir) => path.join(dir, 'lessons-progress.json');
const readProgress = (dir) => JSON.parse(fs.readFileSync(progressFile(dir), 'utf8'));

test('the home shows the file\'s words: title, intro, start line, every lesson, the habits and the privacy line', { skip, timeout: 180000 }, () => {
  const dir = tmp();
  const out = run(`
    $p = New-Object Windows.Controls.StackPanel
    Show-QacLessonsPage $p
    ConvertTo-Json -Compress -Depth 4 -InputObject @{ texts = (Get-LtTexts $p); ids = (Get-LtIds $p) }`, dir);
  const t = out.texts;
  for (const w of [LESSONS.title, LESSONS.intro, LESSONS.startLine, LESSONS.habitsTitle, LESSONS.habitsNote, LESSONS.privacyLine]) assert.ok(t.includes(w), 'shows: ' + w);
  assert.ok(t.includes('Start the first lesson'));
  for (const l of LESSONS.lessons) {
    for (const w of [l.title, l.summary, l.habit, l.minutes + ' min']) assert.ok(t.includes(w), 'shows: ' + w);
  }
  assert.ok(!t.includes('Done'), 'nothing is done yet, so no "Done" pill');
  assert.ok(!t.includes(LESSONS.allDoneLine));
  assert.deepEqual(out.ids.filter((i) => i.startsWith('Lesson-card-')), LESSONS.lessons.map((l) => 'Lesson-card-' + idOf(l)), 'one card (button) per lesson, in order');
  assert.ok(out.ids.includes('Lessons-primary'));
  // The order: title, intro, then the cards' words, then the habits, then the privacy line.
  const at = (w) => t.indexOf(w);
  assert.ok(at(LESSONS.title) < at(LESSONS.intro) && at(LESSONS.intro) < at(LESSONS.startLine) && at(LESSONS.startLine) < at(LESSONS.lessons[0].title) &&
    at(LESSONS.lessons[8].summary) < at(LESSONS.habitsTitle) && at(LESSONS.habitsTitle) < at(LESSONS.habitsNote) && at(LESSONS.habitsNote) < at(LESSONS.privacyLine));
});

test('every step of every lesson builds and shows its words (and its flags, choices, actions and phone)', { skip, timeout: 180000 }, () => {
  const dir = tmp();
  const out = run(`
    $p = New-Object Windows.Controls.StackPanel
    Show-QacLessonsPage $p
    $less = @((Get-QacLessons).lessons)
    $all = New-Object System.Collections.ArrayList
    for ($li = 0; $li -lt $less.Count; $li++) {
      $n = @(@(Get-QacLsList $less[$li] 'steps')[0]).Count
      for ($si = 0; $si -lt $n; $si++) {
        Show-QacLessonStep $li $si
        $fl = New-Object System.Collections.ArrayList; Read-LtFlags $p $fl
        $nx = Get-LtButton $p 'Lesson-next'
        [void]$all.Add(@{ li = $li; si = $si; texts = (Get-LtTexts $p); pictures = (Get-LtPicture $p); flags = $fl.ToArray(); ids = (Get-LtIds $p); nextText = [string]$nx.Content; nextOn = [bool]$nx.IsEnabled })
      }
    }
    ConvertTo-Json -Compress -Depth 5 -InputObject @($all.ToArray())`, dir);
  let count = 0;
  const sceneWords = (sc) => {
    const w = [];
    if (sc.title) w.push(sc.title);
    if (sc.subtitle) w.push(sc.subtitle);
    if (sc.address) w.push(sc.address);
    for (const it of sc.items || []) {
      if (!it.text) continue;
      if (it.kind === 'steps') w.push(...it.text.split('|')); else w.push(it.text);
    }
    return w;
  };
  assert.equal(out.length, LESSONS.lessons.reduce((n, l) => n + l.steps.length, 0));
  for (const r of out) {
    const lesson = LESSONS.lessons[r.li];
    const step = lesson.steps[r.si];
    const where = lesson.id + ' step ' + (r.si + 1);
    const has = (w) => assert.ok(r.texts.some((t) => t.includes(w)), where + ' shows: ' + w);
    count++;
    has(lesson.title);
    has('LESSON ' + (r.li + 1) + ' OF ' + LESSONS.lessons.length);
    has('Step ' + (r.si + 1) + ' of ' + lesson.steps.length);
    if (step.kind === 'quiz') has(step.question); else has(step.title);
    if (step.text) has(step.text);
    for (const p of step.points || []) has(p);
    for (const c of step.choices || []) has(c);
    for (const f of step.flags || []) { has(f.title); has(f.text); }
    for (const a of step.actions || []) { has(a.title); has(a.text); }
    if (step.phone) { has(step.phone); has(step.phoneLabel); }
    if (step.scene) for (const w of sceneWords(step.scene)) has(w);
    // A picture says above it that it is an example, before any of its words, and so does its name.
    if (step.scene) {
      const label = step.scene.label || LESSONS.pictureLabel;
      assert.equal(r.texts.filter((t) => t === label).length, 1, where + ': the band');
      assert.ok(r.texts.indexOf(label) < r.texts.indexOf(step.scene.title), where + ': the band comes first in the picture');
      assert.deepEqual(r.pictures, [(label === LESSONS.pictureLabel ? 'Picture, example of a scam, not real: ' : 'Picture, example, not real: ') + step.scene.title], where + ': its name');
    } else assert.deepEqual(r.pictures, [], where + ': no picture');
    // A flag has its marker in the picture and its number beside its explanation.
    const flagged = (step.scene ? step.scene.items : []).filter((i) => i.flag).length;
    assert.equal(r.flags.length, flagged + (step.flags || []).length, where + ': markers in the picture and beside the explanations');
    for (let n = 1; n <= (step.flags || []).length; n++) assert.equal(r.flags.filter((f) => f === 'Flag ' + n).length, 1 + (step.scene.items.some((i) => i.flag === n) ? 1 : 0), where + ': flag ' + n + ' is beside its explanation and beside its item');
    // The quiz answers wait: before a pick nothing explains, and Next is off.
    if (step.kind === 'quiz') {
      assert.ok(!r.texts.some((t) => t.includes(step.right) || t.includes(step.wrong)), where + ': no explanation before a pick');
      assert.equal(r.nextOn, false, where + ': Next waits for an answer');
      assert.equal(r.ids.filter((i) => i.startsWith('Lesson-choice-')).length, step.choices.length);
    } else assert.equal(r.nextOn, true);
    assert.equal(r.nextText, r.si === lesson.steps.length - 1 ? 'Finish lesson' : 'Next');
    assert.ok(r.ids.includes('Lesson-back') && r.ids.includes('Lesson-all'));
    // Windows ignores the Mac words.
    const pairs = [[step, step.mac]];
    if (step.scene) { pairs.push([step.scene, step.scene.mac]); for (const i of step.scene.items) pairs.push([i, i.mac]); }
    for (const [base, m] of pairs) for (const [k, v] of Object.entries(m || {})) for (const [b, w] of Array.isArray(v) ? v.map((x, j) => [base[k][j], x]) : [[base[k], v]]) if (w !== b) assert.ok(!r.texts.some((t) => t.includes(w)), where + ': the Mac words are not shown on Windows: ' + w);
  }
  assert.ok(count >= 34, 'the 34 steps');
});

test('the pictures are drawn only: no button, link or text box in any scene', { skip, timeout: 180000 }, () => {
  const out = run(`
    function Count-Lt($el, $o) {
      if ($el -is [Windows.Controls.Primitives.ButtonBase] -or $el -is [Windows.Controls.TextBox] -or $el -is [Windows.Documents.Hyperlink] -or $el -is [Windows.Controls.Control]) { $o.n++ }
      if ($el -is [Windows.Controls.Primitives.UniformGrid] -or $el -is [Windows.Controls.Panel] -or $el -is [Windows.Controls.Decorator] -or $el -is [Windows.Controls.ContentControl] -or $el -is [Windows.Controls.TextBlock]) {
        foreach ($ch in [Windows.LogicalTreeHelper]::GetChildren([Windows.DependencyObject]$el)) { if ($ch -is [Windows.DependencyObject]) { Count-Lt $ch $o } }
      }
    }
    $o = @{ n = 0 }; $scenes = 0; $hyper = 0
    foreach ($l in @((Get-QacLessons).lessons)) {
      foreach ($s in @(@(Get-QacLsList $l 'steps')[0])) {
        $sc = Get-QacLsValue $s 'scene'
        if ($sc -is [Collections.IDictionary]) {
          $scenes++
          $r = New-QacScene $sc
          Count-Lt $r.element $o
          $tx = New-Object System.Collections.ArrayList; Read-Lt $r.element $tx
          $hyper += @($tx | Where-Object { $_ -match 'https?://' }).Count
        }
      }
    }
    ConvertTo-Json -Compress -InputObject @{ n = $o.n; scenes = $scenes; links = $hyper }`, tmp());
  assert.equal(out.n, 0, 'nothing in a picture can be pressed or typed in');
  const scenes = LESSONS.lessons.reduce((n, l) => n + l.steps.filter((s) => s.scene).length, 0);
  assert.equal(out.scenes, scenes);
  assert.equal(out.links, 0, 'no address in a picture starts with http');
});

test('a quiz pick: the right answer turns green with a tick, a wrong pick red with a cross, the choices are disabled and the explanation shows', { skip, timeout: 180000 }, () => {
  const lesson = LESSONS.lessons.find((l) => l.steps.some((s) => s.kind === 'quiz' && s.choices.length === 3));
  const li = LESSONS.lessons.indexOf(lesson);
  const si = lesson.steps.findIndex((s) => s.kind === 'quiz' && s.choices.length === 3);
  const step = lesson.steps[si];
  const wrongPick = step.answer === 0 ? 1 : 0;
  const body = (pick) => `
    $p = New-Object Windows.Controls.StackPanel
    Show-QacLessonsPage $p
    Show-QacLessonStep ${li} ${si}
    $before = @{ texts = (Get-LtTexts $p); next = [bool](Get-LtButton $p 'Lesson-next').IsEnabled; box = [string]$script:QacLs.quizBox.Visibility }
    Press-Lt (Get-LtButton $p 'Lesson-choice-${pick}')
    $after = @{ texts = (Get-LtTexts $p); next = [bool](Get-LtButton $p 'Lesson-next').IsEnabled; box = [string]$script:QacLs.quizBox.Visibility; picked = $script:QacLs.picked
      choices = @(0..${step.choices.length - 1} | ForEach-Object { $b = Get-LtButton $p ('Lesson-choice-' + $_); @{ enabled = [bool]$b.IsEnabled; bg = [string]$b.Background; edge = [string]$b.BorderBrush; mark = $(if ($b.Tag.mark.Content) { [string][Windows.Automation.AutomationProperties]::GetName($b.Tag.mark.Content) } else { '' }); name = [Windows.Automation.AutomationProperties]::GetName($b) } })
      said = [Windows.Automation.AutomationProperties]::GetName($script:QacLs.quizBox.Child); live = [string][Windows.Automation.AutomationProperties]::GetLiveSetting($script:QacLs.quizBox.Child) }
    # A second press changes nothing.
    Press-Lt (Get-LtButton $p 'Lesson-choice-${step.answer}')
    $again = $script:QacLs.picked
    ConvertTo-Json -Compress -Depth 5 -InputObject @{ before = $before; after = $after; again = $again }`;
  const wrong = run(body(wrongPick), tmp());
  assert.equal(wrong.before.next, false); assert.equal(wrong.before.box, 'Collapsed');
  assert.ok(!wrong.before.texts.some((t) => t.includes(step.wrong)));
  assert.equal(wrong.after.picked, wrongPick);
  assert.ok(wrong.after.texts.some((t) => t.startsWith('Not quite.') && t.includes(step.wrong)), 'Not quite. and the file\'s explanation');
  assert.equal(wrong.after.box, 'Visible'); assert.equal(wrong.after.next, true);
  wrong.after.choices.forEach((c, i) => {
    assert.equal(c.enabled, false, 'choice ' + i + ' is disabled');
    if (i === step.answer) { assert.equal(c.mark, 'Good'); assert.equal(c.edge, '#FF15803D'); }
    else if (i === wrongPick) { assert.equal(c.mark, 'Problem'); assert.equal(c.edge, '#FFB42318'); }
    else assert.equal(c.mark, '');
  });
  assert.equal(wrong.again, wrongPick, 'one pick only');
  // The same in words, for a screen reader.
  assert.deepEqual(wrong.after.choices.map((c) => c.name), step.choices.map((c, i) => c + (i === step.answer ? ' Right answer.' : i === wrongPick ? ' Your answer, not right.' : '')));
  assert.equal(wrong.after.said, 'Not quite. ' + step.wrong);
  assert.equal(wrong.after.live, 'Polite', 'and it is read out');
  const right = run(body(step.answer), tmp());
  assert.ok(right.after.texts.some((t) => t.startsWith('Right.') && t.includes(step.right)), 'Right. and the file\'s explanation');
  assert.ok(!right.after.texts.some((t) => t.includes(step.wrong)));
  assert.equal(right.after.said, 'Right. ' + step.right);
  assert.deepEqual(right.after.choices.map((c) => c.name), step.choices.map((c, i) => c + (i === step.answer ? ' Right answer.' : '')));
  right.after.choices.forEach((c, i) => { assert.equal(c.enabled, false); assert.equal(c.mark, i === step.answer ? 'Good' : ''); });
});

test('the keyboard focus stays with the lesson: on each new title, two Tabs from Next', { skip, timeout: 180000 }, () => {
  const lesson = LESSONS.lessons[0];
  assert.deepEqual(lesson.steps.map((s) => s.kind), ['learn', 'learn', 'quiz']);
  const out = run(`
    # A window off the screen: the focus only works in one. A button stands for the sidebar.
    $w = New-Object Windows.Window
    $w.WindowStyle = 'None'; $w.ShowInTaskbar = $false; $w.ShowActivated = $false; $w.WindowStartupLocation = 'Manual'
    $w.Left = -20000; $w.Top = -20000; $w.Width = 1100; $w.Height = 700
    $all = New-Object Windows.Controls.DockPanel
    $side = New-Object Windows.Controls.Button; $side.Content = 'Scam safety'; [void]$all.Children.Add($side)
    $p = New-Object Windows.Controls.StackPanel; [void]$all.Children.Add($p)
    $w.Content = $all
    $w.Show(); [void]$side.Focus()
    $seen = New-Object System.Collections.ArrayList
    function Note-Focus { $e = [Windows.Input.Keyboard]::FocusedElement; [void]$seen.Add($(if ($e -is [Windows.Controls.TextBlock]) { $e.Text } elseif ($e -is [Windows.Controls.Button]) { 'button ' + $(if ($e.Content -is [string]) { $e.Content } else { [Windows.Automation.AutomationProperties]::GetName($e) }) } else { [string]$e })) }
    function Step-Tab { [void][Windows.Input.Keyboard]::FocusedElement.MoveFocus((New-Object Windows.Input.TraversalRequest([Windows.Input.FocusNavigationDirection]::Next))) }
    Show-QacLessonsPage $p; Note-Focus
    Press-Lt (Get-LtButton $p 'Lessons-primary'); Note-Focus; Step-Tab; Step-Tab; Note-Focus
    Press-Lt (Get-LtButton $p 'Lesson-next'); Note-Focus
    Press-Lt (Get-LtButton $p 'Lesson-next'); Note-Focus; Step-Tab; Note-Focus
    Press-Lt (Get-LtButton $p 'Lesson-choice-1'); Note-Focus
    Press-Lt (Get-LtButton $p 'Lesson-back'); Note-Focus
    Press-Lt (Get-LtButton $p 'Lesson-all'); Note-Focus
    Complete-QacLesson 0; Note-Focus
    $habit = [string][Windows.Automation.AutomationProperties]::GetLiveSetting(($p.Children[0].Children | Where-Object { $_ -is [Windows.Controls.Border] }).Child.Child)
    Press-Lt (Get-LtButton $p 'Lesson-all'); Note-Focus
    $w.Close()
    ConvertTo-Json -Compress -InputObject @{ seen = $seen.ToArray(); habit = $habit }`, tmp());
  assert.deepEqual(out.seen, ['button Scam safety', lesson.steps[0].title, 'button Next', lesson.steps[1].title, lesson.steps[2].question, 'button ' + lesson.steps[2].choices[0], 'button Finish lesson',
    lesson.steps[1].title, LESSONS.title, 'button Next lesson', LESSONS.title], 'opened from the sidebar the focus stays there; then it goes with the page');
  assert.equal(out.habit, 'Polite', 'the habit is read out at the end of a lesson');
});

test('finishing a lesson saves it at once (whole file, nothing else), the finish screen shows the habit, and the home then shows it done', { skip, timeout: 180000 }, () => {
  const dir = tmp();
  const first = LESSONS.lessons[0], second = LESSONS.lessons[1];
  const out = run(`
    $p = New-Object Windows.Controls.StackPanel
    Show-QacLessonsPage $p
    Open-QacLesson '${first.id}' 0
    $n = ${first.steps.length}
    for ($i = 0; $i -lt $n; $i++) {
      $q = Get-LtButton $p 'Lesson-choice-0'
      if ($q) { Select-QacLessonChoice ([int](Get-QacLsValue $script:QacLs.curStep 'answer')) }
      Press-Lt (Get-LtButton $p 'Lesson-next')
    }
    $fin = @{ texts = (Get-LtTexts $p); ids = (Get-LtIds $p); view = $script:QacLs.view }
    $files = @(Get-ChildItem -LiteralPath $env:QAC_DATA_DIR | ForEach-Object { $_.Name })
    $p2 = New-Object Windows.Controls.StackPanel
    Show-QacLessonsPage $p2
    $hm = @{ texts = (Get-LtTexts $p2); ids = (Get-LtIds $p2) }
    Press-Lt (Get-LtButton $p2 'Lessons-primary')
    $opened = @{ texts = (Get-LtTexts $p2) }
    ConvertTo-Json -Compress -Depth 5 -InputObject @{ fin = $fin; files = $files; home = $hm; opened = $opened }`, dir);
  assert.equal(out.fin.view, 'finish');
  assert.ok(out.fin.texts.includes('Lesson complete'));
  assert.ok(out.fin.texts.includes(first.habit), 'the lesson\'s habit on the sign');
  assert.ok(out.fin.ids.includes('Lesson-nextlesson') && out.fin.ids.includes('Lesson-all'));
  assert.ok(!out.fin.texts.includes(LESSONS.allDoneLine));
  assert.deepEqual(out.files, ['lessons-progress.json'], 'only the progress file: no temporary file is left');
  assert.deepEqual(readProgress(dir), { version: 1, done: [first.id] }, 'ids only: no answers, no times');
  assert.ok(out.home.texts.includes('1 of ' + LESSONS.lessons.length + ' lessons done'));
  assert.ok(out.home.texts.includes('Done'), 'a "Done" pill on the lesson');
  assert.ok(out.home.texts.includes('Continue: ' + second.title), 'Continue goes to the next lesson');
  assert.ok(!out.home.texts.includes(LESSONS.startLine));
  assert.ok(out.opened.texts.includes(second.title) && out.opened.texts.includes('LESSON 2 OF ' + LESSONS.lessons.length));
});

test('after every lesson: "Go over a lesson again", the all-done line, and no "Next lesson" after the last', { skip, timeout: 180000 }, () => {
  const dir = tmp();
  fs.writeFileSync(progressFile(dir), JSON.stringify({ version: 1, done: LESSONS.lessons.map(idOf).slice(0, -1) }));
  const last = LESSONS.lessons[LESSONS.lessons.length - 1];
  const out = run(`
    $p = New-Object Windows.Controls.StackPanel
    Show-QacLessonsPage $p
    $before = @{ texts = (Get-LtTexts $p) }
    Complete-QacLesson ${LESSONS.lessons.length - 1}
    $fin = @{ texts = (Get-LtTexts $p); ids = (Get-LtIds $p) }
    $p2 = New-Object Windows.Controls.StackPanel
    Show-QacLessonsPage $p2
    $btn = Get-LtButton $p2 'Lessons-primary'
    Press-Lt $btn
    ConvertTo-Json -Compress -Depth 5 -InputObject @{ before = $before; fin = $fin; home = @{ texts = (Get-LtTexts $p2) }; first = (Get-LtTexts $p2) }`, dir);
  const n = LESSONS.lessons.length;
  assert.ok(out.before.texts.includes((n - 1) + ' of ' + n + ' lessons done'));
  assert.ok(out.before.texts.includes('Continue: ' + last.title));
  assert.ok(out.fin.texts.includes(last.habit) && out.fin.texts.includes(LESSONS.allDoneLine));
  assert.ok(!out.fin.ids.includes('Lesson-nextlesson'), 'nothing comes after the last lesson');
  assert.ok(out.fin.ids.includes('Lesson-all'));
  assert.deepEqual(readProgress(dir).done, LESSONS.lessons.map(idOf));
  assert.ok(out.first.includes('LESSON 1 OF ' + n), 'Go over a lesson again opens lesson 1');
});

test('a missing or broken progress file means nothing is done', { skip, timeout: 180000 }, () => {
  const broken = ['', '   ', '{', '{"done": ["ai"', 'not json', '[]', '["ai"]', 'null', '42', '{"version":1}', '{"done":"ai"}', '{"done":{"ai":true}}', '{"done":[1,2,null,true,{"a":1},["ai"]]}', '\u0000\u0000\u0000', '﻿{"done":'];
  const cases = broken.concat([null]);
  const dir = tmp();
  // One run for every case: each is written over the progress file (or the file is removed), then the page is built.
  const out = run(`
    $cases = ConvertFrom-Json -InputObject $env:LT_CASES
    $file = Join-Path $env:QAC_DATA_DIR 'lessons-progress.json'
    $res = New-Object System.Collections.ArrayList
    foreach ($c in @($cases)) {
      if ($null -eq $c.text) { if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file } }
      else { [IO.File]::WriteAllText($file, [string]$c.text, (New-Object Text.UTF8Encoding($false))) }
      $p = New-Object Windows.Controls.StackPanel
      Show-QacLessonsPage $p
      [void]$res.Add(@{ done = @($script:QacLs.done); texts = (Get-LtTexts $p) })
    }
    ConvertTo-Json -Compress -Depth 5 -InputObject @($res.ToArray())`, dir, { LT_CASES: JSON.stringify(cases.map((t) => ({ text: t }))) });
  assert.equal(out.length, cases.length);
  out.forEach((o, i) => {
    const shown = cases[i] === null ? 'a missing file' : JSON.stringify(cases[i]);
    assert.deepEqual(o.done, [], shown + ': nothing done');
    assert.ok(o.texts.includes(LESSONS.startLine), shown + ': the start line');
    assert.ok(!o.texts.includes('Done'), shown + ': no pill');
  });
});

test('ids that are not in lessons.json are dropped, repeats and other cases too, and the next save writes only the known ones', { skip, timeout: 180000 }, () => {
  const dir = tmp();
  const a = LESSONS.lessons[0].id, b = LESSONS.lessons[1].id, c = LESSONS.lessons[2].id;
  fs.writeFileSync(progressFile(dir), JSON.stringify({ version: 1, done: [c, 'nope', a.toUpperCase(), 7, null, a, a, '../x', b], extra: { answers: [1] } }));
  const out = run(`
    $p = New-Object Windows.Controls.StackPanel
    Show-QacLessonsPage $p
    $got = @($script:QacLs.done)
    Complete-QacLesson 3
    ConvertTo-Json -Compress -InputObject @{ got = $got; texts = (Get-LtTexts $p) }`, dir);
  assert.deepEqual(out.got, [a, b, c], 'only known ids, once each, in the lessons\' order');
  assert.deepEqual(readProgress(dir), { version: 1, done: [a, b, c, LESSONS.lessons[3].id] }, 'written whole, known ids only, nothing else kept');
});

test('pictures (-Preview) show the lessons named in QAC_PREVIEW_DONE as done and never save', { skip, timeout: 180000 }, () => {
  const dir = tmp();
  const out = run(`
    $script:Q = @{ Preview = 'x.png' }
    $p = New-Object Windows.Controls.StackPanel
    Show-QacLessonsPage $p
    $done = @($script:QacLs.done)
    Complete-QacLesson 4
    ConvertTo-Json -Compress -InputObject @{ done = $done; after = @($script:QacLs.done) }`, dir, { QAC_PREVIEW_DONE: LESSONS.lessons[0].id + ',' + LESSONS.lessons[1].id + ',nope' });
  assert.deepEqual(out.done, [LESSONS.lessons[0].id, LESSONS.lessons[1].id]);
  assert.equal(out.after.length, 3);
  assert.ok(!fs.existsSync(progressFile(dir)), 'a picture saves nothing');
});

test('the lessons page opens no web page, starts no program and sends nothing; no lesson sentence is copied into the code', () => {
  const src = fs.readFileSync(PAGE, 'utf8');
  for (const bad of [/Start-Process|Invoke-Item|Invoke-Expression|\biex\b|Process\]::Start|ProcessStartInfo|explorer/i, /Invoke-(WebRequest|RestMethod)|WebClient|HttpClient|DownloadFile|BitsTransfer|System\.Net/i,
    /Hyperlink|NavigateUri|WebBrowser|WebView|Navigate\(/i, /Clipboard|Registry|HKCU:|HKLM:/i, /Out-File|Set-Content|Add-Content|Export-/i]) assert.ok(!bad.test(src), 'the lessons page must not use ' + bad);
  assert.ok(!/[^\x00-\x7f]/.test(src), 'pure ASCII');
  assert.ok(/\r\n/.test(src) && !/[^\r]\n/.test(src), 'CRLF line endings');
  // Words come from the file at run time.
  assert.match(src, /Read-QacJsonFile \$script:QacLessonsFile/);
  assert.match(src, /'shared'\) 'lessons\.json'/);
  const words = [];
  (function walk(v) { if (typeof v === 'string') { if (v.length >= 24) words.push(v); } else if (Array.isArray(v)) v.forEach(walk); else if (v && typeof v === 'object') Object.values(v).forEach(walk); })(LESSONS);
  assert.ok(words.length > 100);
  for (const w of words) assert.ok(!src.includes(w), 'copied into the code: ' + w);
  // The one thing it keeps: the progress file, written whole.
  assert.match(src, /'lessons-progress\.json'/);
  assert.match(src, /\[IO\.File\]::Replace\(\$tmp, \$file, \[NullString\]::Value\)/);
  assert.match(src, /\[IO\.File\]::Move\(\$tmp, \$file\)/);
});

test('the icons of LESSONS.md are in the app\'s icon list, exactly', { skip, timeout: 120000 }, () => {
  const section = SPEC.slice(SPEC.indexOf('## Icons'));
  const icons = [...section.matchAll(/^- (\w+)(?: \(the sidebar\))?: (M[^\n]+)$/gm)].map((m) => [m[1], m[2].trim()]);
  assert.equal(icons.length, 10);
  const pages = fs.readFileSync(path.join(WIN, 'QacPages.ps1'), 'utf8');
  for (const [name, d] of icons) assert.ok(pages.includes("    " + name + " = '" + d + "'"), 'icon ' + name);
  // Every lesson's icon is one the app has.
  const out = run(`ConvertTo-Json -Compress -InputObject @{ has = @((Get-QacLessons).lessons | ForEach-Object { $script:QacIconPaths.ContainsKey((Get-QacLsText $_ 'icon')) }) }`, tmp());
  assert.deepEqual(out.has, LESSONS.lessons.map(() => true));
});

test('the sidebar: Scam safety is in the Training group (after the TRAINING label) with the shield and the tick; the window holds the page', () => {
  const xaml = fs.readFileSync(path.join(WIN, 'QacWindow.xaml.ps1'), 'utf8');
  const shield = SPEC.match(/shieldCheck \(the sidebar\): (M[^\n]+)/)[1].trim();
  const item = xaml.match(/<RadioButton x:Name="NavLessons" Style="\{StaticResource Nav\}" GroupName="nav" Content="Scam safety" Tag="([^"]+)"\/>/);
  assert.ok(item, 'the sidebar item');
  assert.equal(item[1], shield);
  assert.match(xaml, /<ScrollViewer x:Name="LessonsScreen" Visibility="Collapsed" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">\s*<StackPanel x:Name="LessonsPanel" MaxWidth="1000" Margin="40,32,40,48"\/>/);
  const app = fs.readFileSync(path.join(WIN, 'QacApp.ps1'), 'utf8');
  assert.match(app, /\. \(\[IO\.Path\]::Combine\(\$PSScriptRoot, 'QacAiPage\.ps1'\)\)\r?\n[ \t]*\. \(\[IO\.Path\]::Combine\(\$PSScriptRoot, 'QacLessonsPage\.ps1'\)\)/);
  assert.match(app, /\$S\.NavLessons\.Add_Checked\(\{ Invoke-QacNavChecked 'lessons' \}\)/);
  assert.match(app, /\$S\.NavLessons\.Add_Click\(\{ Invoke-QacNavClick 'lessons' \}\)/);
  assert.match(app, /'lessons' \{ \$S\.NavLessons\.IsChecked = \$true \}/);
  assert.match(app, /'lessons' \{ \$S\.LessonsScreen\.Visibility = 'Visible' \}/);
  assert.match(app, /if \(\$Name -eq 'lessons'\) \{ Show-QacLessonsPage \$S\.LessonsPanel/);
  assert.match(app, /'lessons' \{ Invoke-QacStagger \$S\.LessonsPanel \}/);
  for (const n of ['NavLessons', 'LessonsScreen', 'LessonsPanel']) assert.ok(new RegExp("'" + n + "'").test(app), n + ' is looked up');
  assert.match(app, /\$S\.LessonsScreen, \$S\.SettingsScreen\)/, 'its scroll bar is hidden in a picture taller than the screen, like the others');
  // The preview screens.
  assert.match(app, /passwords-empty\|ai\|lessons\|lesson\|settings\|about\|score\|dialog/);
  assert.match(app, /'lessons' \{ Show-Page 'lessons'; Show-QacLessonsPage \$S\.LessonsPanel/);
  assert.match(app, /'lesson' \{ Show-Page 'lessons'; Show-QacLessonPreview \$S\.LessonsPanel "\$env:QAC_PREVIEW_LESSON"/);
  // Leaving the page stops its moving picture.
  assert.match(app, /if \(\$S\.page -eq 'lessons' -and \$Name -ne 'lessons'\) \{ Stop-QacLessonMotion \}/);
});

test('the window builds with the page parts, and the Learn about AI card has the button that opens the lessons inside the app', { skip, timeout: 180000 }, () => {
  const out = run(`
    . '${path.join(WIN, 'QacAiPage.ps1')}'
    . '${path.join(WIN, 'QacWindow.xaml.ps1')}'
    $w = [Windows.Markup.XamlReader]::Parse($script:QacXaml)
    $script:QS = @{ win = $w }
    $styles = @('CardButton', 'Choice', 'LinkButton', 'RingCard') | Where-Object { -not $w.TryFindResource($_) }
    $p = New-Object Windows.Controls.StackPanel
    Show-QacAiPage $p
    $script:shown = New-Object System.Collections.ArrayList
    function Show-Page([string]$Name) { [void]$script:shown.Add($Name) }
    $b = Get-LtButton $p 'Ai-lessons'
    $links = New-Object System.Collections.ArrayList; Read-LtButtons $p $links
    $before = $script:shown.Count
    Press-Lt $b
    $texts = Get-LtTexts $p
    # It sits at the end of the "Stay safe from AI scams" card, after its box.
    $card = $b.Parent
    $kids = @($card.Children | ForEach-Object { $_.GetType().Name })
    ConvertTo-Json -Compress -Depth 4 -InputObject @{ styles = @($styles); content = [string]$b.Content; name = [Windows.Automation.AutomationProperties]::GetName($b); shown = @($script:shown); before = $before
      ids = @($links | ForEach-Object { [Windows.Automation.AutomationProperties]::GetAutomationId($_) }); last = ($card.Children[$card.Children.Count - 1] -eq $b)
      boxBefore = [string]$card.Children[$card.Children.Count - 2].Child.Inlines.FirstInline.Text }`, tmp());
  assert.deepEqual(out.styles, [], 'the window has the lessons\' styles');
  assert.equal(out.content, 'Take the scam safety lessons');
  assert.equal(out.before, 0);
  assert.deepEqual(out.shown, ['lessons'], 'it switches to the Scam safety page, inside the app');
  assert.deepEqual(out.ids, ['Ai-course', 'Ai-proof', 'Ai-lessons', 'Ai-students', 'Ai-teachers'], 'the four web buttons stay, and this one comes in the scam card');
  assert.equal(out.last, true, 'the last thing in its card');
  assert.equal(out.boxBefore.trim(), 'If it happened:', 'right after the card\'s box');
  const ai = fs.readFileSync(path.join(WIN, 'QacAiPage.ps1'), 'utf8');
  assert.doesNotMatch(ai.slice(ai.indexOf('Take the scam safety lessons') - 300, ai.indexOf('Take the scam safety lessons') + 400), /Open-QacAiLink|http/, 'not a web link');
});
