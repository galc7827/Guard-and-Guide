# Guard & Guide (Windows): the Passwords page (apps\shared\PASSWORD.md, "The page"), drawn
# in WPF in the QAC look (docs\DESIGN.md) with the shared parts of QacPages.ps1 (New-QacCard,
# New-QacSignText, New-QacDot, New-QacIcon, New-QacTile, New-QacPill, New-QacWhatToDo ...).
# Needs WindowParts.ps1 and QacPages.ps1; the check itself is Get-QacPasswordCheck (QacPassword.ps1),
# run in a second runspace. Pure ASCII. Dot-sourced by QacApp.ps1 after QacPages.ps1.
#
# Type a password and see, as you type: the strength (a meter of five parts and a lock that closes
# at Strong), the reason for the rating, a checklist,
# what makes it easier to guess and the next step; then examples to compare and good habits.
# Privacy: nothing typed is saved, logged, sent, put on the clipboard or given to another program.
# The check runs in a second runspace of this same program so typing never stutters. Every change
# of the text is a new generation (gen): a result is shown only for the text it was made for, and
# the pieces of the password a result names are shown only while the box is shown and only for
# the text in the box now. The page is emptied whenever it is left and when the window closes.

$script:QacPw = $null
$script:QacPwWorker = $null
$script:QacPwFile = Join-Path $PSScriptRoot 'QacPassword.ps1'
$script:QacPwLists = Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'shared') 'password.json'
# Each strength level (the checker's colour names): the colour of the meter, lock and label, and
# its pill (background, text) in the examples.
$script:QacPwLevel = @{
    red = @{ fill = '#B42318'; pill = @('#FEE4E2', '#9F1F14') }
    orange = @{ fill = '#C2410C'; pill = @('#FCEBDD', '#9A3412') }
    yellow = @{ fill = '#B45309'; pill = @('#FEF0C7', '#93370D') }
    green = @{ fill = '#15803D'; pill = @('#ECFDF3', '#067647') }
    teal = @{ fill = '#0F766E'; pill = @('#E6F4F1', '#0F766E') }
}
$script:QacPwWaiting = '#7D8796'
$script:QacPwTrack = '#EAECF0'
# The checklist's rules before anything is typed (the titles Get-QacPasswordCheck gives them;
# test/qac-password-page.test.js checks they agree).
$script:QacPwRules = @(
    @{ id = 'length'; title = '16 characters or more' }
    @{ id = 'common'; title = 'Not a common password' }
    @{ id = 'pattern'; title = 'No easy patterns' }
)
$script:QacPwMaxLength = 64
# The habits' line icons (24 x 24, drawn like the rest of the app's icons).
$script:QacPwHabitIcons = @{
    long = 'M4 7 H11 M4 12 H20 M4 17 H15'
    phrase = 'M5 5 H19 A2 2 0 0 1 21 7 V15 A2 2 0 0 1 19 17 H11 L7 20.5 V17 H5 A2 2 0 0 1 3 15 V7 A2 2 0 0 1 5 5 Z M8 11 H8.01 M12 11 H12.01 M16 11 H16.01'
    unique = 'M4 12 A4 4 0 1 0 12 12 A4 4 0 1 0 4 12 Z M12 12 H21 M18 12 V15 M21 12 V14.5'
    manager = 'M6 4 H18 A2 2 0 0 1 20 6 V18 A2 2 0 0 1 18 20 H6 A2 2 0 0 1 4 18 V6 A2 2 0 0 1 6 4 Z M9 12 A3 3 0 1 0 15 12 A3 3 0 1 0 9 12 Z M12 9 V7'
    twostep = 'M8 2.5 H16 A2 2 0 0 1 18 4.5 V19.5 A2 2 0 0 1 16 21.5 H8 A2 2 0 0 1 6 19.5 V4.5 A2 2 0 0 1 8 2.5 Z M9.5 11.5 L11.5 13.5 L15 10 M11 18.5 H13'
    secret = 'M2.5 12 Q12 3.5 21.5 12 Q12 20.5 2.5 12 Z M9 12 A3 3 0 1 0 15 12 A3 3 0 1 0 9 12 Z M4 20 L20 4'
    personal = 'M8 7.5 A3.5 3.5 0 1 0 15 7.5 A3.5 3.5 0 1 0 8 7.5 Z M4.5 20 Q4.5 13.5 11.5 13.5 Q14 13.5 15.5 14.5 M17 16 L21 20 M21 16 L17 20'
}
# The examples' levels, once the checker has given them (they never change).
$script:QacPwExampleLevels = $null
# True when the checker's word lists cannot be read: then the page says so and rates nothing.
$script:QacPwBroken = $false

function Get-QacColor([string]$Hex) { return [Windows.Media.ColorConverter]::ConvertFromString($Hex) }

# The text in the box now (the hidden box or the shown one).
function Get-QacPasswordNow {
    $P = $script:QacPw
    if (-not $P -or -not $P.box) { return '' }
    if ($P.reveal) { return [string]$P.text.Text }
    return [string]$P.box.Password
}

# Narrator is only told of a text that changes by itself, and not given what is hidden, with WPF's newer
# accessibility features (.NET 4.7.1 to 4.8), which are off in a PowerShell program unless asked for before
# the first window.
try { foreach ($n in '', '.2', '.3') { [AppContext]::SetSwitch('Switch.UseLegacyAccessibilityFeatures' + $n, $false) } } catch {}

# A text that changes by itself, under the name Narrator knows it by. Say: Narrator reads it out now
# (otherwise when the person goes to it). The lessons use it too.
function Set-QacSaid($El, [string]$Name, [bool]$Say = $true) {
    if ([Windows.Automation.AutomationProperties]::GetName($El) -ceq $Name) { return }
    [Windows.Automation.AutomationProperties]::SetName($El, $Name)
    if (-not [Windows.Automation.AutomationProperties].GetMethod('SetLiveSetting')) { return }
    [Windows.Automation.AutomationProperties]::SetLiveSetting($El, 'Polite')
    if ($Say -and [Windows.Automation.Peers.AutomationPeer]::ListenerExists('LiveRegionChanged')) {
        $peer = [Windows.Automation.Peers.UIElementAutomationPeer]::CreatePeerForElement($El)
        if ($peer) { $peer.RaiseAutomationEvent('LiveRegionChanged') }
    }
}

# The lock: the shackle is lifted while it is open and drops shut at Strong and up.
function New-QacLock($Brush) {
    $g = New-Object Windows.Controls.Grid
    $g.Width = 40; $g.Height = 50
    $sh = New-Object Windows.Shapes.Path
    $sh.Data = [Windows.Media.Geometry]::Parse('M 11 24 L 11 15 A 9 9 0 0 1 29 15 L 29 24')
    $sh.Stroke = $Brush
    $sh.StrokeThickness = 4
    $sh.StrokeStartLineCap = 'Round'; $sh.StrokeEndLineCap = 'Round'
    $mv = New-Object Windows.Media.TranslateTransform
    $mv.Y = -7
    $sh.RenderTransform = $mv
    [void]$g.Children.Add($sh)
    $body = New-Object Windows.Controls.Border
    $body.Width = 36; $body.Height = 27; $body.CornerRadius = 6
    $body.VerticalAlignment = 'Top'; $body.HorizontalAlignment = 'Center'; $body.Margin = '0,21,0,0'
    $body.Background = $Brush
    $kh = New-Object Windows.Controls.StackPanel
    $kh.HorizontalAlignment = 'Center'; $kh.VerticalAlignment = 'Center'
    $dot = New-Object Windows.Shapes.Ellipse; $dot.Width = 7; $dot.Height = 7; $dot.Fill = Get-Brush '#FFFFFF'
    $stem = New-Object Windows.Shapes.Rectangle; $stem.Width = 3; $stem.Height = 6; $stem.Fill = Get-Brush '#FFFFFF'; $stem.Margin = '0,-2,0,0'; $stem.RadiusX = 1.5; $stem.RadiusY = 1.5
    [void]$kh.Children.Add($dot); [void]$kh.Children.Add($stem)
    $body.Child = $kh
    [void]$g.Children.Add($body)
    [Windows.Automation.AutomationProperties]::SetName($g, 'Lock, open')
    $g.Tag = @{ move = $mv; closed = $false }
    return $g
}

function Set-QacLockClosed($Lock, [bool]$Closed) {
    $t = $Lock.Tag
    if ($t.closed -eq $Closed) { return }
    $t.closed = $Closed
    [Windows.Automation.AutomationProperties]::SetName($Lock, $(if ($Closed) { 'Lock, closed' } else { 'Lock, open' }))
    $to = $(if ($Closed) { 0.0 } else { -7.0 })
    $from = $t.move.Y
    $t.move.Y = $to
    if (Test-QacMotion) {
        $a = New-Object Windows.Media.Animation.DoubleAnimation($from, $to, (New-Object Windows.Duration([TimeSpan]::FromMilliseconds(320))))
        $a.EasingFunction = New-QacEase 'out'
        $a.FillBehavior = [Windows.Media.Animation.FillBehavior]::Stop
        $t.move.BeginAnimation([Windows.Media.TranslateTransform]::YProperty, $a)
    }
}

# The strength colour (lock and label) glides to its new colour.
function Set-QacPwColor([string]$Hex) {
    $P = $script:QacPw
    $to = Get-QacColor $Hex
    $from = $P.levelBrush.Color
    $P.levelBrush.Color = $to
    if ((Test-QacMotion) -and $from -ne $to) {
        $a = New-Object Windows.Media.Animation.ColorAnimation($from, $to, (New-Object Windows.Duration([TimeSpan]::FromMilliseconds(220))))
        $a.FillBehavior = [Windows.Media.Animation.FillBehavior]::Stop
        $P.levelBrush.BeginAnimation([Windows.Media.SolidColorBrush]::ColorProperty, $a)
    }
}

# The meter: five parts, the first Level + 1 in the level's colour. With motion they fill one
# after another (left to right going up, right to left going down).
function Set-QacPwMeter([int]$Level, [string]$Hex) {
    $P = $script:QacPw
    if (-not $P -or -not $P.segs) { return }
    $changed = New-Object System.Collections.ArrayList
    for ($i = 0; $i -lt 5; $i++) {
        $want = Get-QacColor $(if ($i -le $Level) { $Hex } else { $script:QacPwTrack })
        if ($P.segs[$i].Color -ne $want) { [void]$changed.Add(@($i, $want)) }
    }
    if ($Level -lt $P.meterLevel) { $changed.Reverse() }
    $P.meterLevel = $Level
    $k = 0
    foreach ($c in $changed) {
        $br = $P.segs[$c[0]]
        $from = $br.Color
        $br.Color = $c[1]
        if (Test-QacMotion) {
            $d = 40 * $k
            $a = New-Object Windows.Media.Animation.ColorAnimationUsingKeyFrames
            $a.Duration = New-Object Windows.Duration([TimeSpan]::FromMilliseconds($d + 200))
            [void]$a.KeyFrames.Add((New-Object Windows.Media.Animation.DiscreteColorKeyFrame($from, [Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::Zero))))
            [void]$a.KeyFrames.Add((New-Object Windows.Media.Animation.DiscreteColorKeyFrame($from, [Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::FromMilliseconds($d)))))
            [void]$a.KeyFrames.Add((New-Object Windows.Media.Animation.LinearColorKeyFrame($c[1], [Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::FromMilliseconds($d + 200)))))
            $a.FillBehavior = [Windows.Media.Animation.FillBehavior]::Stop
            $br.BeginAnimation([Windows.Media.SolidColorBrush]::ColorProperty, $a)
        }
        $k++
    }
}

# A checklist row's dot: met (green tick), not met (amber "!"), or waiting (grey ring).
function Set-QacPwRule($Row, $Ok, [string]$Detail) {
    $state = 'pending'
    if ($Ok -eq $true) { $state = 'good' } elseif ($Ok -eq $false) { $state = 'attention' }
    $Row.detail.Text = $Detail
    $Row.detail.Visibility = $(if ($Detail) { 'Visible' } else { 'Collapsed' })
    if ($Row.state -eq $state) { return }
    $dot = New-QacDot $state 20
    $Row.icon.Content = $dot
    # The dot is only drawn, so the title's name says it.
    [Windows.Automation.AutomationProperties]::SetName($Row.title, $Row.title.Text + $(if ($state -eq 'good') { ', met' } elseif ($state -eq 'attention') { ', not met' } else { '' }))
    if ($Row.state -ne '' -and $state -ne 'pending') { Invoke-QacPop $dot 0 240 0.8 }
    $Row.state = $state
}

# What makes it easier to guess. The pieces of the password are named only while it is shown,
# and only from the check of the text in the box now (never an earlier text's pieces).
function Update-QacPwFound {
    $P = $script:QacPw
    if (-not $P -or -not $P.foundList) { return }
    $P.foundList.Children.Clear()
    $list = $P.lastFound
    if ($null -eq $list) {
        [void]$P.foundList.Children.Add((New-QacWrapText 'Type a password to see.' 14.5 '#7D8796'))
        return
    }
    if (@($list).Count -eq 0 -and $P.level -ge 3) {
        $g = New-Object Windows.Controls.Grid
        $c0 = New-Object Windows.Controls.ColumnDefinition; $c0.Width = 'Auto'
        $c1 = New-Object Windows.Controls.ColumnDefinition; $c1.Width = '*'
        $g.ColumnDefinitions.Add($c0); $g.ColumnDefinitions.Add($c1)
        $d = New-QacDot 'good' 20
        $d.Margin = '0,1,12,0'; $d.VerticalAlignment = 'Top'
        [void]$g.Children.Add($d)
        $t = New-QacWrapText 'No obvious pattern found.' 15 '#067647' 'SemiBold'
        [Windows.Controls.Grid]::SetColumn($t, 1)
        [void]$g.Children.Add($t)
        [void]$P.foundList.Children.Add($g)
        return
    }
    $named = ($P.reveal -and $P.foundGen -eq $P.gen)
    # Unnamed, the same kind of thing found more than once is one line.
    $lines = New-Object System.Collections.ArrayList
    # Nothing to name, yet not strong: suggest a practical next step.
    if (@($list).Count -eq 0) { [void]$lines.Add('Try a longer, randomly generated password.') }
    elseif ($named) { foreach ($f in @($list)) { [void]$lines.Add("$($f.shown)") } }
    else {
        $count = [ordered]@{}
        foreach ($f in @($list)) { $h = "$($f.hidden)"; if ($count.Contains($h)) { $count[$h]++ } else { $count[$h] = 1 } }
        foreach ($h in $count.Keys) { if ($count[$h] -gt 1) { [void]$lines.Add($h + ' (' + $count[$h] + ' times)') } else { [void]$lines.Add($h) } }
    }
    # Under "How to improve it" a bare list (a year) would read as something to add.
    if (@($list).Count -gt 0) {
        $t = New-QacWrapText 'Easy to guess:' 15 '#344054' 'SemiBold'
        $t.Margin = '0,0,0,10'
        [void]$P.foundList.Children.Add($t)
    }
    $i = 0
    foreach ($txt in $lines) {
        $g = New-Object Windows.Controls.Grid
        $g.Margin = '0,0,0,10'
        $c0 = New-Object Windows.Controls.ColumnDefinition; $c0.Width = 'Auto'
        $c1 = New-Object Windows.Controls.ColumnDefinition; $c1.Width = '*'
        $g.ColumnDefinitions.Add($c0); $g.ColumnDefinitions.Add($c1)
        $d = New-QacDot 'attention' 20
        $d.Margin = '0,1,12,0'; $d.VerticalAlignment = 'Top'
        [void]$g.Children.Add($d)
        if ($txt.Length -gt 0) { $txt = $txt.Substring(0, 1).ToUpper() + $txt.Substring(1) }
        $t = New-QacWrapText $txt 15 '#344054'
        [Windows.Controls.Grid]::SetColumn($t, 1)
        [void]$g.Children.Add($t)
        [void]$P.foundList.Children.Add($g)
        Invoke-QacFadeIn $g ($i * 40) 4 200
        $i++
    }
}

# Shows a check's result on the page. Only ever called with the result for the text in the box
# now (see gen), so what it found belongs to that text.
function Update-QacPasswordView($R) {
    $P = $script:QacPw
    if (-not $P -or -not $P.panel -or $null -eq $R) { return }
    $level = [int]$R.level
    $P.level = $level
    if ([bool]$R.empty) {
        $P.label.Text = 'Waiting for a password'
        Set-QacPwColor $script:QacPwWaiting
        Set-QacPwMeter -1 $script:QacPwWaiting
        Set-QacLockClosed $P.lock $false
        $P.reason.Text = "$($P.words.prompt)"
        foreach ($rule in $script:QacPwRules) { Set-QacPwRule $P.rules[$rule.id] $null '' }
        $P.lastFound = $null
    } else {
        $look = $script:QacPwLevel["$($R.color)"]
        if (-not $look) { $look = $script:QacPwLevel['red'] }
        if ($P.label.Text -ne "$($R.label)") { $P.label.Text = "$($R.label)"; Invoke-QacFadeIn $P.label 0 4 200 }
        Set-QacPwColor $look.fill
        Set-QacPwMeter $level $look.fill
        Set-QacLockClosed $P.lock ($level -ge 3)
        $P.reason.Text = "$($R.reason)"
        foreach ($ch in @($R.checks)) { $row = $P.rules["$($ch.id)"]; if ($row) { Set-QacPwRule $row ([bool]$ch.ok) "$($ch.detail)" } }
        $P.lastFound = @($R.found)
    }
    $P.foundGen = $P.gen
    $P.tip.Text = "$($R.tip)"
    $say = -not [bool]$R.empty
    Set-QacSaid $P.label $(if ($say) { "$($P.words.meterTitle): $($P.label.Text)" } else { $P.label.Text }) $say
    Set-QacSaid $P.reason "$($P.words.reasonTitle): $($P.reason.Text)" $say
    Set-QacSaid $P.tipText "Next step: $($R.tip)" $say
    Update-QacPwFound
}

# Nothing typed (what Get-QacPasswordCheck says for an empty box, without loading its lists).
function New-QacPwNothing {
    return @{ empty = $true; length = 0; bricks = @(); log10 = 0; level = -1; label = ''; color = ''; reason = ''; checks = @(); found = @()
        tip = 'Try five unrelated words or let a password manager create 16 or more random characters.' }
}

# The check runs in a second runspace of this program, one job at a time. Each job checks one or
# more texts (given as values, never as script text). While one runs, only the newest text waits
# (older ones are dropped), and a result for a text since changed, or a page since left, is thrown
# away (gen). Gen -1 is the examples' levels.
function Start-QacPwJob([string[]]$Texts, [int]$Gen) {
    $W = $script:QacPwWorker
    if (-not $W) {
        $rs = [runspacefactory]::CreateRunspace()
        $rs.Open()
        $W = @{ rs = $rs; ready = $false; job = $null; poll = $null }
        $script:QacPwWorker = $W
    }
    $ps = [powershell]::Create()
    $ps.Runspace = $W.rs
    if (-not $W.ready) {
        # The checker's own code, read as text (no script file is run in the second runspace).
        [void]$ps.AddScript([IO.File]::ReadAllText($script:QacPwFile), $false)
        [void]$ps.AddStatement()
        [void]$ps.AddCommand('Initialize-QacPassword').AddParameter('Path', $script:QacPwLists)
        [void]$ps.AddStatement()
        $W.ready = $true
    }
    $first = $true
    foreach ($t in $Texts) {
        if (-not $first) { [void]$ps.AddStatement() }
        [void]$ps.AddCommand('Get-QacPasswordCheck').AddParameter('Text', $t)
        $first = $false
    }
    $W.job = @{ ps = $ps; async = $ps.BeginInvoke(); gen = $Gen }
    if (-not $W.poll) {
        $t = New-Object Windows.Threading.DispatcherTimer
        $t.Interval = [TimeSpan]::FromMilliseconds(25)
        $t.Add_Tick({ Watch-QacPwWork })
        $W.poll = $t
    }
    $W.poll.Start()
}

# The examples' texts, in their order.
function Get-QacPwExampleTexts {
    $out = New-Object System.Collections.ArrayList
    foreach ($x in @((Get-QacPasswordPage).examples)) { [void]$out.Add("$($x.text)") }
    return , $out.ToArray([string])
}

# So the first character typed does not wait for the checker to load, it is loaded as soon as the
# page is idle, by checking the examples (their levels go on their pills).
function Start-QacPwWarmUp {
    if ($script:QacPwExampleLevels) { return }
    $W = $script:QacPwWorker
    if ($W -and $W.job) { return }
    try { Start-QacPwJob (Get-QacPwExampleTexts) -1 } catch {}
}

# The examples' results: their level on each pill.
function Set-QacPwExampleLevels($Results) {
    $texts = Get-QacPwExampleTexts
    $res = @($Results)
    if ($res.Count -ne $texts.Count) { return }
    $levels = @{}
    for ($i = 0; $i -lt $texts.Count; $i++) {
        $r = $res[$i]
        if ($null -eq $r -or $null -eq $r.label -or $null -eq $r.color) { return }
        $levels[$texts[$i]] = @{ label = "$($r.label)"; color = "$($r.color)" }
    }
    $script:QacPwExampleLevels = $levels
    Show-QacPwExampleLevels
}

function Show-QacPwExampleLevels {
    $P = $script:QacPw
    $L = $script:QacPwExampleLevels
    if (-not $P -or -not $P.pills -or -not $L) { return }
    foreach ($k in @($P.pills.Keys)) {
        $v = $L[$k]
        $pill = $P.pills[$k]
        if (-not $v -or $pill.Visibility -eq 'Visible') { continue }
        $look = $script:QacPwLevel[$v.color]
        if (-not $look) { continue }
        $pill.Background = Get-Brush $look.pill[0]
        $pill.Child.Foreground = Get-Brush $look.pill[1]
        $pill.Child.Text = $v.label
        $pill.Visibility = 'Visible'
        Invoke-QacFadeIn $pill 0 0 200
    }
}

# For pictures and tests: the examples' levels here and now.
function Set-QacPwExampleLevelsNow {
    if ($script:QacPwExampleLevels) { Show-QacPwExampleLevels; return }
    $res = New-Object System.Collections.ArrayList
    foreach ($t in (Get-QacPwExampleTexts)) { [void]$res.Add((Get-QacPasswordCheck -Text $t)) }
    Set-QacPwExampleLevels $res
}

function Request-QacPasswordCheck {
    $P = $script:QacPw
    if (-not $P -or -not $P.panel) { return }
    $P.want = @{ text = (Get-QacPasswordNow); gen = $P.gen }
    $W = $script:QacPwWorker
    if ($W -and $W.job) { return }
    Start-QacPwWork
}

function Start-QacPwWork {
    $P = $script:QacPw
    $w = $P.want
    $P.want = $null
    if ($null -eq $w) { return }
    $text = [string]$w.text
    if ($text.Length -eq 0) { if ($w.gen -eq $P.gen) { Update-QacPasswordView (New-QacPwNothing) }; return }
    try { Start-QacPwJob @($text) $w.gen }
    catch { if ($w.gen -eq $P.gen) { Update-QacPasswordView (Get-QacPasswordCheck -Text $text) } }
    $text = $null; $w = $null
}

function Watch-QacPwWork {
    $W = $script:QacPwWorker
    if (-not $W -or -not $W.job) { if ($W -and $W.poll) { $W.poll.Stop() }; return }
    $job = $W.job
    if (-not $job.async.IsCompleted) { return }
    $W.job = $null
    $W.poll.Stop()
    $res = New-Object System.Collections.ArrayList
    try {
        $out = $job.ps.EndInvoke($job.async)
        foreach ($o in $out) { if ($o -is [psobject]) { $o = $o.psobject.BaseObject }; [void]$res.Add($o) }
        $out = $null
    } catch { $res.Clear() }
    try { $job.ps.Dispose() } catch {}
    $P = $script:QacPw
    if ($job.gen -eq -1) {
        Set-QacPwExampleLevels $res
        # The second runspace could not check them: check them here instead.
        if (-not $script:QacPwExampleLevels) {
            try { Set-QacPwExampleLevelsNow }
            catch { $script:QacPwBroken = $true; if ($P -and $P.panel) { Show-QacPasswordPage $P.panel }; return }
        }
    }
    elseif ($P -and $P.panel -and $job.gen -eq $P.gen) {
        $r = $null
        if ($res.Count -gt 0) { $r = $res[$res.Count - 1] }
        # The second runspace could not check it: check it here instead (the text has not changed).
        if ($null -eq $r) { $now = Get-QacPasswordNow; if ($now.Length -gt 0) { try { $r = Get-QacPasswordCheck -Text $now } catch {} }; $now = $null }
        Update-QacPasswordView $r
        $r = $null
    }
    $res.Clear()
    if ($P -and $P.panel) {
        if ($null -ne $P.want) { Start-QacPwWork }
        elseif (-not $script:QacPwExampleLevels) { try { Start-QacPwJob (Get-QacPwExampleTexts) -1 } catch {} }
    }
}

# When the box changes: a new text (gen), checked after a short pause in the typing.
function Invoke-QacPwChanged {
    $P = $script:QacPw
    if (-not $P -or $P.syncing -or -not $P.panel) { return }
    $P.gen++
    $text = Get-QacPasswordNow
    $P.placeholder.Visibility = $(if ($text.Length -eq 0) { 'Visible' } else { 'Collapsed' })
    if ($P.sync) { if ($text.Length -eq 0) { Update-QacPasswordView (New-QacPwNothing) } else { Update-QacPasswordView (Get-QacPasswordCheck -Text $text) }; $text = $null; return }
    if ($text.Length -eq 0) {
        $P.want = $null
        if ($P.debounce) { $P.debounce.Stop() }
        Update-QacPasswordView (New-QacPwNothing)
        return
    }
    $text = $null
    if (-not $P.debounce) {
        $t = New-Object Windows.Threading.DispatcherTimer
        $t.Interval = [TimeSpan]::FromMilliseconds(90)
        $t.Add_Tick({ param($s, $e) $s.Stop(); Request-QacPasswordCheck })
        $P.debounce = $t
    }
    $P.debounce.Stop()
    $P.debounce.Start()
}

# Show or hide what is typed (hidden is the safe default). The same text moves from one box to the
# other (no new generation), so what was found for it may now be named.
function Set-QacPwReveal([bool]$On) {
    $P = $script:QacPw
    if ($P.reveal -eq $On) { return }
    $P.syncing = $true
    try {
        if ($On) {
            $P.text.Text = $P.box.Password
            $P.box.Clear()
            $P.box.Visibility = 'Collapsed'; $P.text.Visibility = 'Visible'
            $P.text.CaretIndex = $P.text.Text.Length
        } else {
            $at = $P.text.CaretIndex
            $P.box.Password = $P.text.Text
            $P.text.Clear()
            $P.text.Visibility = 'Collapsed'; $P.box.Visibility = 'Visible'
            # The hidden box starts at its beginning: what is typed next belongs where the caret was.
            for ($i = 0; $i -lt $at; $i++) { [Windows.Documents.EditingCommands]::MoveRightByCharacter.Execute($null, $P.box) }
        }
    } finally { $P.syncing = $false }
    $P.reveal = $On
    $P.byExample = $false
    $P.showBtn.Content = $(if ($On) { "$($P.words.hide)" } else { "$($P.words.show)" })
    Update-QacPwFound
}

# Empties both boxes and what was found, in one step and before anything else is shown, so nothing
# of the text before can appear next to a new one (a check still running for it is thrown away).
function Reset-QacPwText {
    $P = $script:QacPw
    if ($P.debounce) { $P.debounce.Stop() }
    $P.syncing = $true
    try { $P.box.Clear(); $P.text.Clear() } finally { $P.syncing = $false }
    $P.gen++
    $P.want = $null
    $P.lastFound = $null
    $P.foundGen = -1
    $P.placeholder.Visibility = 'Visible'
    Update-QacPwFound
}

# An example goes into the box at once, shown (it is nobody's password). The box is far above the
# examples, so it and its rating are brought into view.
function Select-QacPwExample([string]$Text) {
    $P = $script:QacPw
    if (-not $P -or -not $P.text) { return }
    $byExample = ($P.byExample -or -not $P.reveal)
    Reset-QacPwText
    Set-QacPwReveal $true
    $P.byExample = $false
    $P.text.Text = $Text
    $P.byExample = $byExample
    $P.placeholder.Visibility = 'Collapsed'
    $P.text.SelectAll()
    [void]$P.text.Focus()
    $P.card.BringIntoView([Windows.Rect]::new(0, -16, $P.card.ActualWidth, $P.card.ActualHeight + 32))
}

# The box is shown only because an example was chosen (Show was not pressed). What is then typed or
# pasted is the person's own, so the box is hidden again.
function Hide-QacPwTyped($Changes) {
    $P = $script:QacPw
    if (-not $P -or $P.syncing -or -not $P.byExample) { return }
    foreach ($c in $Changes) {
        if ($c.AddedLength -eq 0) { continue }
        $P.text.CaretIndex = $c.Offset + $c.AddedLength
        Set-QacPwReveal $false
        [void]$P.box.Focus()
        return
    }
}

# Puts a text in the box (pictures and tests). Sync: checked here and now.
function Set-QacPasswordText([string]$Text, [bool]$Reveal, [bool]$Sync = $false) {
    $P = $script:QacPw
    if (-not $P -or -not $P.box) { return }
    Reset-QacPwText
    Set-QacPwReveal $Reveal
    $P.sync = $Sync
    try { if ($P.reveal) { $P.text.Text = $Text; $P.text.CaretIndex = $Text.Length } else { $P.box.Password = $Text } } finally { $P.sync = $false }
    if ($Sync) { Set-QacPwExampleLevelsNow }
}

# Empties the page: the box, the shown copy, what was found, any check waiting (a check still
# running is thrown away when it ends). Closing: the second runspace goes too.
function Clear-QacPasswordPage([bool]$Closing = $false) {
    $P = $script:QacPw
    if ($P) {
        if ($P.debounce) { $P.debounce.Stop() }
        $P.gen++
        $P.want = $null
        $P.lastFound = $null
        $P.foundGen = -1
        $P.syncing = $true
        try { if ($P.box) { $P.box.Clear() }; if ($P.text) { $P.text.Clear() } } catch {}
        if ($P.panel) { $P.panel.Children.Clear() }
        $P.box = $null; $P.text = $null; $P.panel = $null; $P.foundList = $null; $P.segs = $null; $P.pills = $null
    }
    $W = $script:QacPwWorker
    if ($Closing -and $W) {
        if ($W.poll) { $W.poll.Stop() }
        if ($W.job) { try { $W.job.ps.Dispose() } catch {} }
        try { $W.rs.Dispose() } catch {}
        $script:QacPwWorker = $null
    }
}

# Two equal columns (the checklist and what was found; the habits).
function New-QacPwColumns {
    $g = New-Object Windows.Controls.Grid
    foreach ($w in @('*', '*')) { $c = New-Object Windows.Controls.ColumnDefinition; $c.Width = $w; $g.ColumnDefinitions.Add($c) }
    return $g
}

# Builds the page afresh (nothing from before is kept).
function Show-QacPasswordPage($Panel) {
    Clear-QacPasswordPage
    $Panel.Children.Clear()
    $info = Get-QacPasswordPage
    $words = $info.page
    $gen = 0; if ($script:QacPw) { $gen = [int]$script:QacPw.gen + 1 }
    $P = @{ panel = $Panel; gen = $gen; reveal = $false; byExample = $false; level = -1; syncing = $false; sync = $false; want = $null; debounce = $null
            lastFound = $null; foundGen = -1; words = $words; rules = @{}; pills = @{}; meterLevel = -1
            levelBrush = (New-Object Windows.Media.SolidColorBrush((Get-QacColor $script:QacPwWaiting))) }
    $script:QacPw = $P

    $t = New-QacSignText "$($words.title)" 34 '#101828'
    [void]$Panel.Children.Add($t)
    $s = New-QacWrapText "$($words.intro)" 16 '#475467'
    $s.Margin = '0,6,0,20'
    [void]$Panel.Children.Add($s)

    # The privacy note.
    $note = New-Object Windows.Controls.Border
    $note.Background = Get-Brush '#E6F4F1'; $note.CornerRadius = 12; $note.Padding = '18,14'
    $ng = New-Object Windows.Controls.Grid
    $n0 = New-Object Windows.Controls.ColumnDefinition; $n0.Width = 'Auto'
    $n1 = New-Object Windows.Controls.ColumnDefinition; $n1.Width = '*'
    $ng.ColumnDefinitions.Add($n0); $ng.ColumnDefinitions.Add($n1)
    $ni = New-QacIcon 'lock' 20 '#115E59'
    $ni.Margin = '0,1,14,0'; $ni.VerticalAlignment = 'Top'
    [void]$ng.Children.Add($ni)
    $nt = New-QacWrapText "$($words.privacy)" 15 '#115E59'
    [Windows.Controls.Grid]::SetColumn($nt, 1)
    [void]$ng.Children.Add($nt)
    $note.Child = $ng
    [void]$Panel.Children.Add($note)
    if ($script:QacPwBroken) {
        $s = New-QacWrapText 'The password checker could not be opened. Reinstalling Guard & Guide puts it back.' 16 '#475467'
        $s.Margin = '0,20,0,20'
        [void]$Panel.Children.Add($s)
        Set-QacSaid $s $s.Text
        return
    }

    $choices = New-Object Windows.Controls.WrapPanel
    $choices.Margin = '0,14,0,-8'
    foreach ($ex in $info.examples) {
        if (!$ex.button) { continue }
        $choice = New-QacLookButton "$($ex.button)" $false
        $choice.Tag = $ex.text
        $choice.Margin = '0,0,8,8'
        $choice.Add_Click({ param($sender, $e) Select-QacPwExample ([string]$sender.Tag) })
        [void]$choices.Children.Add($choice)
    }
    [void]$Panel.Children.Add($choices)

    # The box and the result.
    $card = New-QacCard '28,24,28,26'
    $card.Margin = '0,16,0,0'
    $main = New-Object Windows.Controls.StackPanel
    $row = New-Object Windows.Controls.Grid
    $c0 = New-Object Windows.Controls.ColumnDefinition; $c0.Width = '*'
    $c1 = New-Object Windows.Controls.ColumnDefinition; $c1.Width = 'Auto'
    $row.ColumnDefinitions.Add($c0); $row.ColumnDefinitions.Add($c1)
    $edge = New-Object Windows.Controls.Border
    $edge.CornerRadius = 10; $edge.BorderThickness = 2; $edge.BorderBrush = Get-Brush '#D0D5DD'; $edge.Background = Get-Brush '#FFFFFF'
    $edge.Padding = '14,0'; $edge.Height = 52
    $edge.Add_IsKeyboardFocusWithinChanged({ param($sender, $e) $sender.BorderBrush = Get-Brush $(if ($sender.IsKeyboardFocusWithin) { '#0F766E' } else { '#D0D5DD' }) })
    $inner = New-Object Windows.Controls.Grid
    $box = New-Object Windows.Controls.PasswordBox
    $st = Get-QacLookStyle 'PwBox'; if ($st) { $box.Style = $st } else { $box.FontSize = 20; $box.BorderThickness = 0 }
    $box.MaxLength = $script:QacPwMaxLength
    $box.VerticalAlignment = 'Center'
    [Windows.Automation.AutomationProperties]::SetName($box, "$($words.placeholder)")
    [Windows.Automation.AutomationProperties]::SetAutomationId($box, 'PwBox')
    $text = New-Object Windows.Controls.TextBox
    $st = Get-QacLookStyle 'PwText'; if ($st) { $text.Style = $st } else { $text.FontSize = 20; $text.BorderThickness = 0 }
    $text.MaxLength = $script:QacPwMaxLength
    $text.VerticalAlignment = 'Center'
    $text.Visibility = 'Collapsed'
    # Kept to this page: no undo history, no menu, no copy, cut or drag out, no spelling or input helpers.
    $text.IsUndoEnabled = $false
    $text.AllowDrop = $false
    [Windows.Controls.ContextMenuService]::SetIsEnabled($text, $false)
    [Windows.Controls.SpellCheck]::SetIsEnabled($text, $false)
    [Windows.Input.InputMethod]::SetIsInputMethodEnabled($text, $false)
    [Windows.DataObject]::AddCopyingHandler($text, [Windows.DataObjectCopyingEventHandler]{ param($sender, $e) $e.CancelCommand() })
    [Windows.Automation.AutomationProperties]::SetName($text, "$($words.placeholder)")
    [Windows.Automation.AutomationProperties]::SetAutomationId($text, 'PwText')
    $ph = New-Text "$($words.placeholder)" 18 '#7D8796'
    $ph.VerticalAlignment = 'Center'; $ph.IsHitTestVisible = $false; $ph.Margin = '2,0,0,0'
    [void]$inner.Children.Add($ph)
    [void]$inner.Children.Add($box)
    [void]$inner.Children.Add($text)
    $edge.Child = $inner
    [void]$row.Children.Add($edge)
    $sb = New-QacLookButton "$($words.show)" $false
    $sb.Margin = '12,0,0,0'; $sb.VerticalAlignment = 'Center'; $sb.MinWidth = 96
    [Windows.Automation.AutomationProperties]::SetAutomationId($sb, 'PwShow')
    [Windows.Controls.Grid]::SetColumn($sb, 1)
    $sb.Add_Click({
        $P = $script:QacPw
        if (-not $P -or -not $P.box) { return }
        Set-QacPwReveal (-not $P.reveal)
        if ($P.reveal) { [void]$P.text.Focus() } else { [void]$P.box.Focus() }
    })
    [void]$row.Children.Add($sb)
    [void]$main.Children.Add($row)
    $box.Add_PasswordChanged({ Invoke-QacPwChanged })
    $text.Add_TextChanged({ param($sender, $e) Hide-QacPwTyped $e.Changes; Invoke-QacPwChanged })
    $P.card = $card; $P.box = $box; $P.text = $text; $P.placeholder = $ph; $P.showBtn = $sb

    $line = New-Object Windows.Controls.Border
    $line.Height = 1; $line.Background = Get-Brush '#EAECF0'; $line.Margin = '0,24,0,22'
    [void]$main.Children.Add($line)

    # The lock, the strength and its meter; a plain explanation.
    $res = New-Object Windows.Controls.Grid
    foreach ($w in @('Auto', '*', 'Auto')) { $cd = New-Object Windows.Controls.ColumnDefinition; $cd.Width = $w; $res.ColumnDefinitions.Add($cd) }
    $lock = New-QacLock $P.levelBrush
    $lock.Margin = '0,0,18,0'; $lock.VerticalAlignment = 'Center'
    [void]$res.Children.Add($lock)
    $mid = New-Object Windows.Controls.StackPanel
    $mid.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($mid, 1)
    [void]$mid.Children.Add((New-Text "$($words.meterTitle)" 14 '#667085' 'SemiBold'))
    $label = New-QacSignText 'Waiting for a password' 28 '#101828' 'Bold'
    $label.Foreground = $P.levelBrush
    $label.Margin = '0,2,0,0'
    [Windows.Automation.AutomationProperties]::SetAutomationId($label, 'PwLevel')
    [void]$mid.Children.Add($label)
    $meter = New-Object Windows.Controls.Grid
    $meter.Margin = '0,12,0,0'; $meter.Height = 10
    [Windows.Automation.AutomationProperties]::SetName($meter, 'Strength meter')
    $segs = @()
    for ($i = 0; $i -lt 5; $i++) {
        $cd = New-Object Windows.Controls.ColumnDefinition; $cd.Width = '*'; $meter.ColumnDefinitions.Add($cd)
        $br = New-Object Windows.Media.SolidColorBrush((Get-QacColor $script:QacPwTrack))
        $seg = New-Object Windows.Controls.Border
        $seg.CornerRadius = 4; $seg.Background = $br
        $seg.Margin = $(if ($i -lt 4) { '0,0,6,0' } else { '0' })
        [Windows.Controls.Grid]::SetColumn($seg, $i)
        [void]$meter.Children.Add($seg)
        $segs += $br
    }
    [void]$mid.Children.Add($meter)
    [void]$res.Children.Add($mid)
    $right = New-Object Windows.Controls.StackPanel
    $right.Margin = '28,0,0,0'; $right.Width = 250; $right.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($right, 2)
    [void]$right.Children.Add((New-QacSignText "$($words.reasonTitle)" 18 '#101828'))
    $reason = New-QacWrapText '' 15 '#344054'
    $reason.Margin = '0,5,0,0'
    [Windows.Automation.AutomationProperties]::SetAutomationId($reason, 'PwReason')
    [void]$right.Children.Add($reason)
    [void]$res.Children.Add($right)
    [void]$main.Children.Add($res)
    $card.Child = $main
    [void]$Panel.Children.Add($card)
    $P.lock = $lock; $P.label = $label; $P.segs = $segs; $P.reason = $reason

    # The checklist; what makes it easier to guess, and the next step.
    $two = New-QacPwColumns
    $two.Margin = '0,16,0,0'
    $ck = New-QacCard '24,22,24,14'
    $ck.Margin = '0,0,8,0'
    $cks = New-Object Windows.Controls.StackPanel
    $h = New-QacSignText "$($words.checksTitle)" 19 '#101828'
    $h.Margin = '0,0,0,14'
    [void]$cks.Children.Add($h)
    foreach ($rule in $script:QacPwRules) {
        $g = New-Object Windows.Controls.Grid
        $g.Margin = '0,0,0,12'
        $d0 = New-Object Windows.Controls.ColumnDefinition; $d0.Width = 'Auto'
        $d1 = New-Object Windows.Controls.ColumnDefinition; $d1.Width = '*'
        $g.ColumnDefinitions.Add($d0); $g.ColumnDefinitions.Add($d1)
        $ih = New-Object Windows.Controls.ContentControl
        $ih.Margin = '0,1,12,0'; $ih.VerticalAlignment = 'Top'; $ih.IsTabStop = $false
        [void]$g.Children.Add($ih)
        $sp = New-Object Windows.Controls.StackPanel
        [Windows.Controls.Grid]::SetColumn($sp, 1)
        $tt = New-QacWrapText $rule.title 15 '#101828' 'SemiBold'
        [void]$sp.Children.Add($tt)
        $dt = New-QacWrapText '' 14 '#667085'
        $dt.Margin = '0,2,0,0'; $dt.Visibility = 'Collapsed'
        [void]$sp.Children.Add($dt)
        [void]$g.Children.Add($sp)
        [void]$cks.Children.Add($g)
        $P.rules[$rule.id] = @{ icon = $ih; title = $tt; detail = $dt; state = '' }
        Set-QacPwRule $P.rules[$rule.id] $null ''
    }
    $ck.Child = $cks
    [void]$two.Children.Add($ck)
    $fc = New-QacCard '24,22,24,22'
    $fc.Margin = '8,0,0,0'
    [Windows.Controls.Grid]::SetColumn($fc, 1)
    $fs = New-Object Windows.Controls.StackPanel
    $h2 = New-QacSignText "$($words.foundTitle)" 19 '#101828'
    $h2.Margin = '0,0,0,14'
    [void]$fs.Children.Add($h2)
    $fl = New-Object Windows.Controls.StackPanel
    [void]$fs.Children.Add($fl)
    $tipBox = New-QacWhatToDo '' 'Next step:'
    $tipBox.Margin = '0,8,0,0'
    [Windows.Automation.AutomationProperties]::SetAutomationId($tipBox.Child, 'PwTip')
    [void]$fs.Children.Add($tipBox)
    $fc.Child = $fs
    [void]$two.Children.Add($fc)
    [void]$Panel.Children.Add($two)
    $P.foundList = $fl; $P.tip = $tipBox.Tag.text; $P.tipText = $tipBox.Child

    # Good password habits.
    [void]$Panel.Children.Add((New-QacHeading "$($words.lessonsTitle)" '0,32,0,14'))
    $lg = New-Object Windows.Controls.Primitives.UniformGrid
    $lg.Columns = 2
    $i = 0
    foreach ($l in @($info.lessons)) {
        $lc = New-QacCard '22,20,22,22'
        $lc.Margin = $(if ($i % 2 -eq 0) { '0,0,8,16' } else { '8,0,0,16' })
        $g = New-Object Windows.Controls.Grid
        $f0 = New-Object Windows.Controls.ColumnDefinition; $f0.Width = 'Auto'
        $f1 = New-Object Windows.Controls.ColumnDefinition; $f1.Width = '*'
        $g.ColumnDefinitions.Add($f0); $g.ColumnDefinitions.Add($f1)
        $path = $script:QacPwHabitIcons["$($l.id)"]
        if (-not $path) { $path = $script:QacPwHabitIcons['long'] }
        $ic = New-QacTile $path 'green' 40
        $ic.Margin = '0,0,16,0'; $ic.VerticalAlignment = 'Top'
        [void]$g.Children.Add($ic)
        $sp = New-Object Windows.Controls.StackPanel
        [Windows.Controls.Grid]::SetColumn($sp, 1)
        [void]$sp.Children.Add((New-QacWrapText "$($l.title)" 16 '#101828' 'SemiBold'))
        $lt = New-QacWrapText "$($l.text)" 14.5 '#475467'
        $lt.Margin = '0,4,0,0'
        [void]$sp.Children.Add($lt)
        [void]$g.Children.Add($sp)
        $lc.Child = $g
        [void]$lg.Children.Add($lc)
        $i++
    }
    [void]$Panel.Children.Add($lg)
    # 2-step verification (MFA): the one step that protects an account even when its password is
    # stolen. Its own card, framed in sign green, so it is not lost among the habits below.
    if ($info.mfa) {
        $m = $info.mfa
        $mc = New-QacCard '26,24,28,24'
        $mc.Margin = '0,16,0,0'
        $mc.BorderBrush = Get-Brush '#0F766E'
        $mc.BorderThickness = '2'
        [Windows.Automation.AutomationProperties]::SetAutomationId($mc, 'PwMfa')
        $mg = New-Object Windows.Controls.Grid
        $m0 = New-Object Windows.Controls.ColumnDefinition; $m0.Width = 'Auto'
        $m1 = New-Object Windows.Controls.ColumnDefinition; $m1.Width = '*'
        $mg.ColumnDefinitions.Add($m0); $mg.ColumnDefinitions.Add($m1)
        $mt = New-QacTile $script:QacPwHabitIcons['twostep'] 'green' 48
        $mt.Margin = '0,0,20,0'; $mt.VerticalAlignment = 'Top'
        [void]$mg.Children.Add($mt)
        $ms = New-Object Windows.Controls.StackPanel
        [Windows.Controls.Grid]::SetColumn($ms, 1)
        [void]$ms.Children.Add((New-QacSignText "$($m.title)" 21 '#101828'))
        $mx = New-QacWrapText "$($m.text)" 15 '#344054'
        $mx.Margin = '0,8,0,6'
        [void]$ms.Children.Add($mx)
        foreach ($pt in @($m.points)) {
            $pg = New-Object Windows.Controls.Grid
            $pg.Margin = '0,8,0,0'
            $p0 = New-Object Windows.Controls.ColumnDefinition; $p0.Width = 'Auto'
            $p1 = New-Object Windows.Controls.ColumnDefinition; $p1.Width = '*'
            $pg.ColumnDefinitions.Add($p0); $pg.ColumnDefinitions.Add($p1)
            $pd = New-QacDot 'good' 18
            $pd.Margin = '0,1,12,0'; $pd.VerticalAlignment = 'Top'
            [void]$pg.Children.Add($pd)
            $px = New-QacWrapText "$pt" 15 '#101828'
            [Windows.Controls.Grid]::SetColumn($px, 1)
            [void]$pg.Children.Add($px)
            [void]$ms.Children.Add($pg)
        }
        $mn = New-QacWrapText "$($m.note)" 13 '#667085'
        $mn.Margin = '0,14,0,0'
        [void]$ms.Children.Add($mn)
        [void]$mg.Children.Add($ms)
        $mc.Child = $mg
        [void]$Panel.Children.Add($mc)
    }

    # Examples: rows like the report's, each with its level; one goes into the box when chosen.
    $note2 = "$($words.examplesNote)"
    if (-not $note2) { $note2 = 'Select one to see how it rates. These are only examples: do not use them.' }
    [void]$Panel.Children.Add((New-QacHeading "$($words.examplesTitle)" '0,32,0,4'))
    $en = New-QacWrapText $note2 14.5 '#667085'
    $en.Margin = '0,0,0,14'
    [void]$Panel.Children.Add($en)
    $ec = New-QacCard '0'
    $rows = New-Object Windows.Controls.StackPanel
    # Rows are clipped to the card's round corners.
    $rows.Add_SizeChanged({ param($sender, $e) $sender.Clip = New-Object Windows.Media.RectangleGeometry((New-Object Windows.Rect(0, 0, $sender.ActualWidth, $sender.ActualHeight)), 15, 15) })
    $plain = Get-QacLookStyle 'Plain'
    $i = 0
    foreach ($x in @($info.examples)) {
        $b = New-Object Windows.Controls.Button
        if ($plain) { $b.Style = $plain }
        $b.HorizontalContentAlignment = 'Stretch'
        $b.Padding = '24,14,22,14'
        $b.BorderBrush = Get-Brush '#EAECF0'
        $b.BorderThickness = $(if ($i -gt 0) { '0,1,0,0' } else { '0' })
        $g = New-Object Windows.Controls.Grid
        foreach ($w in @('*', 'Auto', 'Auto')) { $cd = New-Object Windows.Controls.ColumnDefinition; $cd.Width = $w; $g.ColumnDefinitions.Add($cd) }
        $sp = New-Object Windows.Controls.StackPanel
        $sp.VerticalAlignment = 'Center'
        $code = New-Text "$($x.text)" 15.5 '#101828' 'SemiBold'
        $code.FontFamily = New-Object Windows.Media.FontFamily('Cascadia Mono, Consolas')
        [void]$sp.Children.Add($code)
        $nt2 = New-QacWrapText "$($x.note)" 14 '#667085'
        $nt2.Margin = '0,3,0,0'
        [void]$sp.Children.Add($nt2)
        [void]$g.Children.Add($sp)
        $pill = New-QacPill ' ' 'neutral'
        $pill.Margin = '16,0,14,0'
        $pill.Visibility = 'Collapsed'
        [Windows.Controls.Grid]::SetColumn($pill, 1)
        [void]$g.Children.Add($pill)
        $chev = New-QacIcon 'chevron' 20 '#7D8796'
        $chev.VerticalAlignment = 'Center'
        [Windows.Controls.Grid]::SetColumn($chev, 2)
        [void]$g.Children.Add($chev)
        $b.Content = $g
        $b.Tag = "$($x.text)"
        [Windows.Automation.AutomationProperties]::SetName($b, ('Try ' + $x.text))
        $b.Add_Click({ param($sender, $e) Select-QacPwExample ([string]$sender.Tag) })
        [void]$rows.Children.Add($b)
        $P.pills["$($x.text)"] = $pill
        $i++
    }
    $ec.Child = $rows
    [void]$Panel.Children.Add($ec)

    Update-QacPasswordView (New-QacPwNothing)
    Show-QacPwExampleLevels
    # Load the checker while the page is idle, so the first character does not wait for it.
    try { [void]$Panel.Dispatcher.BeginInvoke([Action]{ Start-QacPwWarmUp }, [Windows.Threading.DispatcherPriority]::ApplicationIdle) } catch {}
}
