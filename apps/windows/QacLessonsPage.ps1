# Guard & Guide (Windows): the "Scam safety" lessons (apps\shared\LESSONS.md): a short course on
# the scams AI makes more convincing, with drawn pictures of what a scam looks like (a phone, a call,
# a computer window), red flags that appear one by one and a quick "would you fall for it?" question
# in each lesson. Drawn in WPF in the QAC look (docs\DESIGN.md) with the shared parts of QacPages.ps1
# (New-QacCard, New-QacSignText, New-QacTile, New-QacIcon, New-QacDot, New-QacPill, New-QacWhatToDo
# ...). Needs QacCommon.ps1, WindowParts.ps1, QacPages.ps1 and QacPasswordPage.ps1 (Set-QacSaid).
# Pure ASCII. Dot-sourced by QacApp.ps1 after QacAiPage.ps1.
#
# The words are never in this file: they are read at run time from qac\shared\lessons.json (the one
# source both apps read; the page's own small labels, such as "Back" and "Done", are LESSONS.md's).
# The page opens no web page and sends nothing: the pictures only show made-up addresses as plain
# text. The only thing it keeps is lessons-progress.json, next to settings.json: the ids of the
# lessons finished, written whole (a temporary file, then moved into place).

$script:QacLessonsFile = Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'shared') 'lessons.json'
$script:QacLs = @{ panel = $null; data = $null; done = @(); view = 'home'; wide = $true; waveTimer = $null; relayout = $null
                   lesson = 0; step = 0; picked = -1; saveFailed = $false }

# ------------------------------------------------------------------ the data --

function Get-QacLsValue($Obj, [string]$Key) {
    if ($Obj -is [Collections.IDictionary]) {
        # (The comma keeps a list a list when it has only one item.)
        foreach ($k in $Obj.Keys) { if ([string]$k -ceq $Key) { return , $Obj[$k] } }
    }
    return $null
}
function Get-QacLsText($Obj, [string]$Key) {
    $v = Get-QacLsValue $Obj $Key
    if ($null -eq $v) { return '' }
    return [string]$v
}
function Get-QacLsList($Obj, [string]$Key) {
    $v = Get-QacLsValue $Obj $Key
    if ($null -eq $v) { return , @() }
    return , @($v)
}

# The lessons file, read at run time: @{ file = the whole file; lessons = the lessons that have an id
# and steps }. Without a readable file there are no lessons (the page says so, calmly).
function Get-QacLessons {
    if ($null -ne $script:QacLs.data) { return $script:QacLs.data }
    $d = Read-QacJsonFile $script:QacLessonsFile
    $lessons = New-Object System.Collections.ArrayList
    foreach ($l in @(Get-QacLsList $d 'lessons')[0]) {
        if ($l -is [Collections.IDictionary] -and (Get-QacLsText $l 'id') -and @(@(Get-QacLsList $l 'steps')[0]).Count -gt 0) { [void]$lessons.Add($l) }
    }
    $script:QacLs.data = @{ file = $d; lessons = $lessons.ToArray() }
    return $script:QacLs.data
}

# ------------------------------------------------------------------ progress --

function Get-QacLessonsPaths {
    if ($script:QS -and $script:QS.paths) { return $script:QS.paths }
    return (Get-QacPaths $PSScriptRoot)
}
function Get-QacLessonsProgressFile { return [IO.Path]::Combine((Get-QacLessonsPaths).DataDir, 'lessons-progress.json') }

# The ids of the lessons done, in the lessons' order. A missing or broken file means nothing is done;
# only ids that are in lessons.json are kept.
function Read-QacLessonsDone($Lessons) {
    $known = New-Object 'System.Collections.Generic.HashSet[string]'
    foreach ($l in @($Lessons)) { [void]$known.Add((Get-QacLsText $l 'id')) }
    $got = New-Object 'System.Collections.Generic.HashSet[string]'
    try {
        $o = Read-QacJsonFile (Get-QacLessonsProgressFile)
        $list = Get-QacLsValue $o 'done'
        # Only a list of ids counts: a bare word or an object in its place is a broken file.
        if ($list -is [Collections.IEnumerable] -and $list -isnot [string] -and $list -isnot [Collections.IDictionary]) {
            foreach ($x in $list) { if ($x -is [string] -and $known.Contains($x)) { [void]$got.Add($x) } }
        }
    } catch {}
    $out = New-Object System.Collections.ArrayList
    foreach ($l in @($Lessons)) { $id = Get-QacLsText $l 'id'; if ($got.Contains($id)) { [void]$out.Add($id) } }
    return , $out.ToArray([string])
}

# Writes the ids whole: a temporary file in the same folder, then moved into place. $false when it
# could not be saved (the folder is not the one the installer made, or cannot be written).
function Write-QacLessonsDone([string[]]$Ids) {
    $tmp = ''
    try {
        $problem = Get-QacDataProblem (Get-QacLessonsPaths)
        if ($problem) { return $false }
        $file = Get-QacLessonsProgressFile
        $json = (Get-QacJson).Serialize(@{ version = 1; done = @($Ids) })
        $tmp = $file + '.' + [Guid]::NewGuid().ToString('N') + '.tmp'
        [IO.File]::WriteAllBytes($tmp, (New-Object Text.UTF8Encoding($false)).GetBytes($json))
        if ([IO.File]::Exists($file)) { [IO.File]::Replace($tmp, $file, [NullString]::Value) } else { [IO.File]::Move($tmp, $file) }
        return $true
    } catch {
        try { if ($tmp -and [IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) } } catch {}
        return $false
    }
}

# A picture (-Preview) shows the lessons named in QAC_PREVIEW_DONE as done and never saves.
function Test-QacLessonsPreview { return [bool]($script:Q -and $script:Q.Preview) }
function Get-QacLessonsPreviewDone($Lessons) {
    $want = New-Object 'System.Collections.Generic.HashSet[string]'
    foreach ($x in ("$env:QAC_PREVIEW_DONE" -split '[,\s]+')) { if ($x) { [void]$want.Add($x) } }
    $out = New-Object System.Collections.ArrayList
    foreach ($l in @($Lessons)) { $id = Get-QacLsText $l 'id'; if ($want.Contains($id)) { [void]$out.Add($id) } }
    return , $out.ToArray([string])
}

function Test-QacLessonDone([string]$Id) { return (@($script:QacLs.done) -ccontains $Id) }

# ---------------------------------------------------------------- small parts --

# Soft shadow behind a picture (on its own shape, so the picture's text stays crisp).
function New-QacLsShadow([double]$Blur = 22, [double]$Depth = 5, [double]$Opacity = 0.2) {
    $fx = New-Object Windows.Media.Effects.DropShadowEffect
    $fx.Color = [Windows.Media.Color]::FromRgb(0x15, 0x20, 0x1A); $fx.BlurRadius = $Blur; $fx.ShadowDepth = $Depth; $fx.Direction = 270; $fx.Opacity = $Opacity
    return $fx
}

# Body text with room between the lines (easier to read).
function New-QacLsBody([string]$Text, [double]$Size = 17, [string]$Color = '#344054', [string]$Weight = 'Normal') {
    $t = New-QacWrapText $Text $Size $Color $Weight
    $t.LineHeight = [Math]::Round($Size * 1.45)
    $t.LineStackingStrategy = 'BlockLineHeight'
    return $t
}

# A row of segments (one per item), lit ones in the colour. Used for the lessons done and the steps.
function New-QacLsMeter([bool[]]$On, [double]$Height, [string]$Color, [double]$Gap = 5) {
    $g = New-Object Windows.Controls.Grid
    $g.Height = $Height
    for ($i = 0; $i -lt $On.Count; $i++) {
        if ($i -gt 0) { Add-QacColumns $g @([string]$Gap) }
        Add-QacColumns $g @('*')
        $s = New-Object Windows.Controls.Border
        $s.CornerRadius = [Math]::Round($Height / 2, 1)
        $s.Background = Get-Brush $(if ($On[$i]) { $Color } else { '#EAECF0' })
        [Windows.Controls.Grid]::SetColumn($s, $i * 2)
        [void]$g.Children.Add($s)
    }
    return $g
}

# A line icon, falling back to the shield when the file names one the app does not have.
function New-QacLsIcon([string]$Name, [double]$Size, [string]$Color, [double]$Thick = 2) {
    if (-not $script:QacIconPaths.ContainsKey($Name)) { $Name = 'shieldCheck' }
    return (New-QacIcon $Name $Size $Color $Thick)
}

# The page width (the screen, margins included): 900 and more draws two columns.
function Get-QacLessonsWide {
    $P = $script:QacLs.panel
    if (-not $P -or $P.ActualWidth -le 0) { return $true }
    return (($P.ActualWidth + $P.Margin.Left + $P.Margin.Right) -ge 900)
}

function Update-QacLessonsWidth {
    $L = $script:QacLs
    $w = Get-QacLessonsWide
    if ($w -eq $L.wide) { return }
    $L.wide = $w
    if ($L.relayout) { & $L.relayout }
}

function Initialize-QacLessonsPanel($Panel) {
    if ($Panel.Tag -ne 'lessons') {
        $Panel.Tag = 'lessons'
        $Panel.Add_SizeChanged({ Update-QacLessonsWidth })
    }
}

# What a quiet quiz or step change does to the top of the page.
function Move-QacLessonsToTop {
    try { if ($script:QS -and $script:QS.LessonsScreen) { $script:QS.LessonsScreen.ScrollToTop() } } catch {}
}

# The focus on a new page's or step's title: the button just pressed is gone, and Tab would begin again
# at the sidebar. Narrator reads the title. (Tab does not stop at it.)
function Set-QacLessonFocus($Title) {
    $Title.Focusable = $true
    $Title.FocusVisualStyle = $null
    [Windows.Input.KeyboardNavigation]::SetIsTabStop($Title, $false)
    # (Narrator is told of the focus only once the new page is laid out.)
    $Title.UpdateLayout()
    [void]$Title.Focus()
}

function Stop-QacLessonMotion {
    $t = $script:QacLs.waveTimer
    $script:QacLs.waveTimer = $null
    if ($t) { try { $t.Stop() } catch {} }
}

# ----------------------------------------------------------------------- home --

function Show-QacLessonsPage($Panel) {
    Stop-QacLessonMotion
    $L = $script:QacLs
    $L.panel = $Panel
    $L.data = $null
    $L.saveFailed = $false
    $less = @((Get-QacLessons).lessons)
    if (Test-QacLessonsPreview) { $L.done = Get-QacLessonsPreviewDone $less } else { $L.done = Read-QacLessonsDone $less }
    Initialize-QacLessonsPanel $Panel
    Show-QacLessonHome
}

function Get-QacLessonNext {
    $less = @((Get-QacLessons).lessons)
    for ($i = 0; $i -lt $less.Count; $i++) { if (-not (Test-QacLessonDone (Get-QacLsText $less[$i] 'id'))) { return $i } }
    return -1
}

# One lesson as a card that is a button: the number (a tick when done), its icon, its title and
# summary, how long it takes and "Done".
function New-QacLessonCard($Lesson, [int]$Index) {
    $id = Get-QacLsText $Lesson 'id'
    $done = Test-QacLessonDone $id
    $b = New-Object Windows.Controls.Button
    $st = Get-QacLookStyle 'CardButton'
    if ($st) { $b.Style = $st } else { $b.HorizontalContentAlignment = 'Stretch' }
    $b.Padding = '20,18,20,18'
    $b.Margin = '0,0,0,16'
    $b.Tag = $id
    $g = New-Object Windows.Controls.Grid
    Add-QacColumns $g @('Auto', 'Auto', '*')
    $num = New-Object Windows.Controls.Border
    $num.Width = 32; $num.Height = 32; $num.CornerRadius = 16
    $num.Background = Get-Brush $(if ($done) { '#15803D' } else { '#E6F4F1' })
    $num.VerticalAlignment = 'Top'; $num.Margin = '0,4,14,0'
    if ($done) { $ni = New-QacIcon 'tick' 18 '#FFFFFF' 3; $ni.HorizontalAlignment = 'Center'; $ni.VerticalAlignment = 'Center'; $num.Child = $ni }
    else { $nt = New-QacSignText ([string]($Index + 1)) 15 '#0F766E'; $nt.HorizontalAlignment = 'Center'; $nt.VerticalAlignment = 'Center'; $num.Child = $nt }
    [void]$g.Children.Add($num)
    $icon = Get-QacLsText $Lesson 'icon'
    $tile = New-QacTile $(if ($script:QacIconPaths.ContainsKey($icon)) { $icon } else { 'shieldCheck' }) 'green' 40
    $tile.VerticalAlignment = 'Top'; $tile.Margin = '0,0,14,0'
    [Windows.Controls.Grid]::SetColumn($tile, 1)
    [void]$g.Children.Add($tile)
    $tx = New-Object Windows.Controls.StackPanel
    [Windows.Controls.Grid]::SetColumn($tx, 2)
    $title = Get-QacLsText $Lesson 'title'
    [void]$tx.Children.Add((New-QacSignText $title 18 '#101828'))
    $sm = New-QacWrapText (Get-QacLsText $Lesson 'summary') 14.5 '#475467'
    $sm.Margin = '0,5,0,0'
    [void]$tx.Children.Add($sm)
    $meta = New-Object Windows.Controls.StackPanel
    $meta.Orientation = 'Horizontal'; $meta.Margin = '0,12,0,0'
    $mn = New-Text ((Get-QacLsText $Lesson 'minutes') + ' min') 13 '#667085'
    $mn.VerticalAlignment = 'Center'
    [void]$meta.Children.Add($mn)
    if ($done) { $pl = New-QacPill 'Done' 'good'; $pl.Margin = '10,0,0,0'; [void]$meta.Children.Add($pl) }
    [void]$tx.Children.Add($meta)
    [void]$g.Children.Add($tx)
    $b.Content = $g
    [Windows.Automation.AutomationProperties]::SetAutomationId($b, ('Lesson-card-' + $id))
    [Windows.Automation.AutomationProperties]::SetName($b, ($title + $(if ($done) { ', done' } else { '' })))
    $b.Add_Click({ param($s, $e) Open-QacLesson ([string]$s.Tag) 0 })
    return $b
}

# The lesson cards: two columns, or one under 900 px of page width.
function Set-QacLessonsGrid {
    $L = $script:QacLs
    $g = $L.cardGrid
    if (-not $g) { return }
    $cards = @($g.Children)
    $g.RowDefinitions.Clear()
    $rows = $(if ($L.wide) { [int][Math]::Ceiling($cards.Count / 2) } else { $cards.Count })
    for ($r = 0; $r -lt $rows; $r++) { $rd = New-Object Windows.Controls.RowDefinition; $rd.Height = 'Auto'; $g.RowDefinitions.Add($rd) }
    for ($i = 0; $i -lt $cards.Count; $i++) {
        if ($L.wide) {
            [Windows.Controls.Grid]::SetRow($cards[$i], [int][Math]::Floor($i / 2))
            [Windows.Controls.Grid]::SetColumn($cards[$i], ($i % 2) * 2)
            [Windows.Controls.Grid]::SetColumnSpan($cards[$i], 1)
        } else {
            [Windows.Controls.Grid]::SetRow($cards[$i], $i)
            [Windows.Controls.Grid]::SetColumn($cards[$i], 0)
            [Windows.Controls.Grid]::SetColumnSpan($cards[$i], 3)
        }
    }
}

function Show-QacLessonHome {
    $L = $script:QacLs
    $P = $L.panel
    Stop-QacLessonMotion
    $L.view = 'home'; $L.relayout = $null; $L.cardGrid = $null
    $L.wide = Get-QacLessonsWide
    $d = Get-QacLessons
    $file = $d.file
    $less = @($d.lessons)
    $P.Children.Clear()
    $title = Get-QacLsText $file 'title'
    if (-not $title) { $title = 'Scam safety' }
    [void]$P.Children.Add((New-QacSignText $title 34 '#101828'))
    if ($less.Count -eq 0) {
        $s = New-QacWrapText 'The lessons could not be opened. Close the app and open it again.' 16 '#475467'
        $s.Margin = '0,6,0,20'
        [void]$P.Children.Add($s)
        return
    }
    $s = New-QacWrapText (Get-QacLsText $file 'intro') 16 '#475467'
    $s.Margin = '0,6,0,20'
    [void]$P.Children.Add($s)

    # The progress card: a segment per lesson, the words, and one main button.
    $doneCount = 0
    $on = New-Object System.Collections.ArrayList
    foreach ($les in $less) { $x = Test-QacLessonDone (Get-QacLsText $les 'id'); if ($x) { $doneCount++ }; [void]$on.Add([bool]$x) }
    $next = Get-QacLessonNext
    $card = New-QacCard '28,24,28,26'
    $g = New-Object Windows.Controls.Grid
    Add-QacColumns $g @('Auto', '*')
    $tile = New-QacTile 'shieldCheck' 'green' 48
    $tile.VerticalAlignment = 'Top'; $tile.Margin = '0,0,20,0'
    [void]$g.Children.Add($tile)
    $sp = New-Object Windows.Controls.StackPanel
    [Windows.Controls.Grid]::SetColumn($sp, 1)
    if ($doneCount -eq 0) { $words = Get-QacLsText $file 'startLine' }
    elseif ($next -lt 0) { $words = Get-QacLsText $file 'allDoneLine' }
    else { $words = [string]$doneCount + ' of ' + [string]$less.Count + ' lessons done' }
    $wt = New-QacSignText $words 21 '#101828'
    $wt.Margin = '0,2,0,0'
    [void]$sp.Children.Add($wt)
    $mt = New-QacLsMeter $on.ToArray([bool]) 10 '#15803D'
    $mt.Margin = '0,16,0,0'
    [Windows.Automation.AutomationProperties]::SetName($mt, ([string]$doneCount + ' of ' + [string]$less.Count + ' lessons done'))
    [void]$sp.Children.Add($mt)
    if ($doneCount -eq 0) { $label = 'Start the first lesson'; $target = 0 }
    elseif ($next -lt 0) { $label = 'Go over a lesson again'; $target = 0 }
    else { $label = 'Continue: ' + (Get-QacLsText $less[$next] 'title'); $target = $next }
    $pb = New-QacLookButton $label $true
    $pb.HorizontalAlignment = 'Left'; $pb.Margin = '0,20,0,0'
    $pb.Tag = $target
    [Windows.Automation.AutomationProperties]::SetAutomationId($pb, 'Lessons-primary')
    $pb.Add_Click({ param($s, $e) Open-QacLesson ([string](Get-QacLsText ((Get-QacLessons).lessons[[int]$s.Tag]) 'id')) 0 })
    [void]$sp.Children.Add($pb)
    [void]$g.Children.Add($sp)
    $card.Child = $g
    [void]$P.Children.Add($card)

    # The lessons.
    $grid = New-Object Windows.Controls.Grid
    $grid.Margin = '0,16,0,0'
    Add-QacColumns $grid @('*', '16', '*')
    for ($i = 0; $i -lt $less.Count; $i++) { [void]$grid.Children.Add((New-QacLessonCard $less[$i] $i)) }
    $L.cardGrid = $grid
    $L.relayout = { Set-QacLessonsGrid }
    Set-QacLessonsGrid
    [void]$P.Children.Add($grid)

    # Your safety habits: one sentence from each lesson, ticked when that lesson is done.
    $hc = New-QacCard '28,24,28,12'
    $hs = New-Object Windows.Controls.StackPanel
    [void]$hs.Children.Add((New-QacSignText (Get-QacLsText $file 'habitsTitle') 22 '#101828'))
    $hn = New-QacWrapText (Get-QacLsText $file 'habitsNote') 15 '#475467'
    $hn.Margin = '0,6,0,18'
    [void]$hs.Children.Add($hn)
    for ($i = 0; $i -lt $less.Count; $i++) {
        $isDone = Test-QacLessonDone (Get-QacLsText $less[$i] 'id')
        $row = New-Object Windows.Controls.Grid
        $row.Margin = '0,0,0,16'
        Add-QacColumns $row @('Auto', 'Auto', '*')
        $dot = New-QacDot $(if ($isDone) { 'good' } else { 'pending' }) 22
        $dot.VerticalAlignment = 'Top'; $dot.Margin = '0,1,14,0'
        if (-not $isDone) { [Windows.Automation.AutomationProperties]::SetName($dot, 'Not done yet') }
        [void]$row.Children.Add($dot)
        $nn = New-Text (([string]($i + 1)) + '.') 15.5 '#0F766E' 'SemiBold'
        $nn.VerticalAlignment = 'Top'; $nn.Margin = '0,1,10,0'; $nn.MinWidth = 20
        [Windows.Controls.Grid]::SetColumn($nn, 1)
        [void]$row.Children.Add($nn)
        $ht = New-QacWrapText (Get-QacLsText $less[$i] 'habit') 15.5 '#344054'
        $ht.Margin = '0,1,0,0'
        [Windows.Controls.Grid]::SetColumn($ht, 2)
        [void]$row.Children.Add($ht)
        [void]$hs.Children.Add($row)
    }
    $hc.Child = $hs
    $hc.Margin = '0,0,0,0'
    [void]$P.Children.Add($hc)

    # Nothing is sent.
    $pg = New-Object Windows.Controls.Grid
    $pg.Margin = '2,22,0,0'
    Add-QacColumns $pg @('Auto', '*')
    $li = New-QacIcon 'lock' 16 '#667085'
    $li.Margin = '0,1,8,0'; $li.VerticalAlignment = 'Top'
    [void]$pg.Children.Add($li)
    $pt = New-QacWrapText (Get-QacLsText $file 'privacyLine') 13 '#667085'
    [Windows.Controls.Grid]::SetColumn($pt, 1)
    [void]$pg.Children.Add($pt)
    [void]$P.Children.Add($pg)
}

# Back to the home from a lesson.
function Show-QacLessonHomeAgain {
    $P = $script:QacLs.panel
    Show-QacLessonHome
    Invoke-QacStagger $P
    Move-QacLessonsToTop
    Set-QacLessonFocus $P.Children[0]
}

# --------------------------------------------------------------- the player --

function Open-QacLesson([string]$Id, [int]$Step = 0) {
    $less = @((Get-QacLessons).lessons)
    for ($i = 0; $i -lt $less.Count; $i++) {
        if ((Get-QacLsText $less[$i] 'id') -ceq $Id) { Show-QacLessonStep $i $Step; return }
    }
}

# The small green "All lessons" link with a chevron at the left.
function New-QacLessonsBack {
    $b = New-Object Windows.Controls.Button
    $st = Get-QacLookStyle 'LinkButton'
    if ($st) { $b.Style = $st }
    $sp = New-Object Windows.Controls.StackPanel
    $sp.Orientation = 'Horizontal'
    $ic = New-QacIcon 'back' 18 '#0F766E' 2.5
    $ic.Margin = '0,0,6,0'; $ic.VerticalAlignment = 'Center'
    [void]$sp.Children.Add($ic)
    $t = New-Text 'All lessons' 15 '#0F766E' 'SemiBold'
    $t.VerticalAlignment = 'Center'
    [void]$sp.Children.Add($t)
    $b.Content = $sp
    $b.HorizontalAlignment = 'Left'
    $b.Margin = '-8,-6,0,0'
    [Windows.Automation.AutomationProperties]::SetName($b, 'All lessons')
    [Windows.Automation.AutomationProperties]::SetAutomationId($b, 'Lesson-all')
    $b.Add_Click({ Show-QacLessonHomeAgain })
    return $b
}

# The step meter, the caption and the title above a lesson's steps.
function Add-QacLessonHead($Lesson, [int]$Index, [int]$Count, [int]$Step, [int]$Steps) {
    $P = $script:QacLs.panel
    [void]$P.Children.Add((New-QacLessonsBack))
    $cap = New-Text ('LESSON ' + ($Index + 1) + ' OF ' + $Count) 12.5 '#0F766E' 'Bold'
    $cap.Margin = '0,14,0,0'
    [void]$P.Children.Add($cap)
    $t = New-QacSignText (Get-QacLsText $Lesson 'title') 28 '#101828'
    $t.Margin = '0,4,0,0'
    [void]$P.Children.Add($t)
    if ($Steps -gt 0) {
        $row = New-Object Windows.Controls.Grid
        $row.Margin = '0,16,0,20'
        Add-QacColumns $row @('*', 'Auto')
        $on = New-Object System.Collections.ArrayList
        for ($i = 0; $i -lt $Steps; $i++) { [void]$on.Add([bool]($i -le $Step)) }
        $m = New-QacLsMeter $on.ToArray([bool]) 6 '#0F766E' 4
        $m.VerticalAlignment = 'Center'; $m.Margin = '0,0,18,0'
        [void]$row.Children.Add($m)
        $sl = New-Text ('Step ' + ($Step + 1) + ' of ' + $Steps) 14 '#667085'
        $sl.VerticalAlignment = 'Center'
        [Windows.Controls.Grid]::SetColumn($sl, 1)
        [void]$row.Children.Add($sl)
        [void]$P.Children.Add($row)
    }
}

# Back and Next (or Finish lesson) under the card.
function New-QacLessonButtons([string]$NextText, [bool]$NextEnabled) {
    $L = $script:QacLs
    $row = New-Object Windows.Controls.Grid
    $row.Margin = '0,22,0,0'
    Add-QacColumns $row @('Auto', '*', 'Auto')
    $back = New-QacLookButton 'Back' $false
    [Windows.Automation.AutomationProperties]::SetAutomationId($back, 'Lesson-back')
    $back.Add_Click({ Move-QacLessonBack })
    [void]$row.Children.Add($back)
    $nx = New-QacLookButton $NextText $true
    $nx.IsEnabled = $NextEnabled
    [Windows.Automation.AutomationProperties]::SetAutomationId($nx, 'Lesson-next')
    $nx.Add_Click({ Move-QacLessonNext })
    [Windows.Controls.Grid]::SetColumn($nx, 2)
    [void]$row.Children.Add($nx)
    $L.nextBtn = $nx
    return $row
}

function Move-QacLessonBack {
    $L = $script:QacLs
    if ($L.step -le 0) { Show-QacLessonHomeAgain; return }
    Show-QacLessonStep $L.lesson ($L.step - 1)
}

function Move-QacLessonNext {
    $L = $script:QacLs
    $steps = @(@(Get-QacLsList (@((Get-QacLessons).lessons)[$L.lesson]) 'steps')[0])
    if ($L.step -ge $steps.Count - 1) { Complete-QacLesson $L.lesson; return }
    Show-QacLessonStep $L.lesson ($L.step + 1)
}

# A lesson is finished: it is marked done and saved at once, then the finish screen.
function Complete-QacLesson([int]$Index) {
    $L = $script:QacLs
    $less = @((Get-QacLessons).lessons)
    $id = Get-QacLsText $less[$Index] 'id'
    if (-not (Test-QacLessonDone $id)) {
        $mine = New-Object System.Collections.ArrayList
        foreach ($les in $less) { $x = Get-QacLsText $les 'id'; if ($x -ceq $id -or (Test-QacLessonDone $x)) { [void]$mine.Add($x) } }
        $L.done = $mine.ToArray([string])
        if (-not (Test-QacLessonsPreview)) { $L.saveFailed = -not (Write-QacLessonsDone $L.done) }
    }
    Show-QacLessonFinish $Index
}

# ------------------------------------------------------------- the step card --

# The ticked list of a learn step.
function New-QacLsPoints($Points) {
    $sp = New-Object Windows.Controls.StackPanel
    $sp.Margin = '0,16,0,0'
    foreach ($p in @($Points)) {
        $g = New-Object Windows.Controls.Grid
        $g.Margin = '0,0,0,11'
        Add-QacColumns $g @('Auto', '*')
        $d = New-QacDot 'good' 22
        $d.VerticalAlignment = 'Top'; $d.Margin = '0,2,13,0'
        [void]$g.Children.Add($d)
        $t = New-QacLsBody ([string]$p) 16.5 '#344054'
        [Windows.Controls.Grid]::SetColumn($t, 1)
        [void]$g.Children.Add($t)
        [void]$sp.Children.Add($g)
    }
    return $sp
}

# An amber numbered marker (a flag's number).
function New-QacMarker([int]$N) {
    $m = New-Object Windows.Controls.Border
    $m.Width = 22; $m.Height = 22; $m.CornerRadius = 11
    $m.Background = Get-Brush '#D97706'
    $m.VerticalAlignment = 'Top'
    $t = New-Text ([string]$N) 12.5 '#FFFFFF' 'Bold'
    $t.HorizontalAlignment = 'Center'; $t.VerticalAlignment = 'Center'
    $m.Child = $t
    [Windows.Automation.AutomationProperties]::SetName($m, ('Flag ' + $N))
    return $m
}

# A quiz answer: a full-width button; the page colours it once one is picked.
function New-QacLsChoice([string]$Text, [int]$Index) {
    $b = New-Object Windows.Controls.Button
    $st = Get-QacLookStyle 'Choice'
    if ($st) { $b.Style = $st } else { $b.HorizontalContentAlignment = 'Stretch'; $b.Padding = '16,10,16,10' }
    $b.Margin = '0,0,0,10'
    $g = New-Object Windows.Controls.Grid
    Add-QacColumns $g @('*', 'Auto')
    $t = New-QacWrapText $Text 16.5 '#101828'
    $t.VerticalAlignment = 'Center'
    [void]$g.Children.Add($t)
    $mark = New-Object Windows.Controls.ContentControl
    $mark.IsTabStop = $false; $mark.VerticalAlignment = 'Center'; $mark.Margin = '14,0,0,0'
    [Windows.Controls.Grid]::SetColumn($mark, 1)
    [void]$g.Children.Add($mark)
    $b.Content = $g
    $b.Tag = @{ index = $Index; mark = $mark }
    [Windows.Automation.AutomationProperties]::SetAutomationId($b, ('Lesson-choice-' + $Index))
    [Windows.Automation.AutomationProperties]::SetName($b, $Text)
    $b.Add_Click({ param($s, $e) Select-QacLessonChoice ([int]$s.Tag.index) })
    return $b
}

# One pick: the right answer turns green with a tick, a wrong pick turns red with a cross, the others
# are disabled, and the "What to do" box says why (Narrator reads it out). Nothing is scored or kept.
function Select-QacLessonChoice([int]$N) {
    $L = $script:QacLs
    if ($L.picked -ge 0 -or -not $L.choices -or $N -lt 0 -or $N -ge $L.choices.Count) { return }
    $L.picked = $N
    $step = $L.curStep
    $answer = [int](Get-QacLsValue $step 'answer')
    for ($i = 0; $i -lt $L.choices.Count; $i++) {
        $b = $L.choices[$i]
        if ($i -eq $answer) {
            $b.Background = Get-Brush '#ECFDF3'; $b.BorderBrush = Get-Brush '#15803D'
            $dot = New-QacDot 'good' 24
            $b.Tag.mark.Content = $dot
            [Windows.Automation.AutomationProperties]::SetName($b, [Windows.Automation.AutomationProperties]::GetName($b) + ' Right answer.')
            Invoke-QacPop $dot 0 300 0.6
        } elseif ($i -eq $N) {
            $b.Background = Get-Brush '#FEE4E2'; $b.BorderBrush = Get-Brush '#B42318'
            $dot = New-QacDot 'problem' 24
            $b.Tag.mark.Content = $dot
            [Windows.Automation.AutomationProperties]::SetName($b, [Windows.Automation.AutomationProperties]::GetName($b) + ' Your answer, not right.')
            Invoke-QacPop $dot 0 300 0.6
        } else { $b.Opacity = 0.55 }
        $b.IsEnabled = $false
    }
    $right = ($N -eq $answer)
    $box = $L.quizBox
    $box.Tag.label.Text = $(if ($right) { 'Right. ' } else { 'Not quite. ' })
    $box.Tag.label.Foreground = Get-Brush $(if ($right) { '#0F766E' } else { '#93370D' })
    $box.Tag.text.Text = Get-QacLsText $step $(if ($right) { 'right' } else { 'wrong' })
    $box.Visibility = 'Visible'
    Invoke-QacFadeIn $box 0 6 240
    if ($L.nextBtn) { $L.nextBtn.IsEnabled = $true; [void]$L.nextBtn.Focus() }
    Set-QacSaid $box.Child ($box.Tag.label.Text + $box.Tag.text.Text)
}

# The step card's text side (and, for a quiz, its answers and the box that explains).
function New-QacLsStepText($Step, [string]$Kind, $Marks) {
    $L = $script:QacLs
    $sp = New-Object Windows.Controls.StackPanel
    $sp.MaxWidth = 700; $sp.HorizontalAlignment = 'Left'
    $text = Get-QacLsText $Step 'text'
    if ($Kind -eq 'quiz') {
        [void]$sp.Children.Add((New-QacSignText (Get-QacLsText $Step 'question') 24 '#101828'))
    } else {
        [void]$sp.Children.Add((New-QacSignText (Get-QacLsText $Step 'title') 24 '#101828'))
    }
    if ($text) { $t = New-QacLsBody $text 17 '#344054'; $t.Margin = '0,12,0,0'; [void]$sp.Children.Add($t) }
    switch ($Kind) {
        'learn' {
            $pts = @(@(Get-QacLsList $Step 'points')[0])
            if ($pts.Count -gt 0) { [void]$sp.Children.Add((New-QacLsPoints $pts)) }
        }
        'spot' {
            $flags = @(@(Get-QacLsList $Step 'flags')[0])
            $list = New-Object Windows.Controls.StackPanel
            $list.Margin = '0,22,0,0'
            $n = 0
            foreach ($f in $flags) {
                $n++
                $row = New-Object Windows.Controls.Grid
                $row.Margin = '0,0,0,16'
                Add-QacColumns $row @('Auto', '*')
                $mk = New-QacMarker $n
                $mk.Margin = '0,1,14,0'
                [void]$row.Children.Add($mk)
                $col = New-Object Windows.Controls.StackPanel
                [Windows.Controls.Grid]::SetColumn($col, 1)
                [void]$col.Children.Add((New-QacLsBody (Get-QacLsText $f 'title') 16.5 '#101828' 'SemiBold'))
                $ft = New-QacLsBody (Get-QacLsText $f 'text') 15.5 '#475467'
                $ft.Margin = '0,2,0,0'
                [void]$col.Children.Add($ft)
                [void]$row.Children.Add($col)
                [void]$list.Children.Add($row)
                # The picture's marker and this explanation come in together, one pair at a time.
                $delay = 650 + ($n - 1) * 450
                Invoke-QacFadeIn $row $delay 6 280
                if ($Marks -and $Marks.ContainsKey($n)) { Invoke-QacPop $Marks[$n] $delay 380 0.4 }
            }
            [void]$sp.Children.Add($list)
        }
        'quiz' {
            $choices = @(@(Get-QacLsList $Step 'choices')[0])
            $L.choices = New-Object System.Collections.ArrayList
            $cp = New-Object Windows.Controls.StackPanel
            $cp.Margin = '0,20,0,0'
            for ($i = 0; $i -lt $choices.Count; $i++) {
                $b = New-QacLsChoice ([string]$choices[$i]) $i
                [void]$L.choices.Add($b)
                [void]$cp.Children.Add($b)
            }
            [void]$sp.Children.Add($cp)
            $box = New-QacWhatToDo '' 'Right.'
            $box.Margin = '0,8,0,0'
            $box.Visibility = 'Collapsed'
            $L.quizBox = $box
            [void]$sp.Children.Add($box)
        }
        'act' {
            $list = New-Object Windows.Controls.StackPanel
            $list.Margin = '0,20,0,0'
            $n = 0
            foreach ($a in @(@(Get-QacLsList $Step 'actions')[0])) {
                $n++
                $row = New-Object Windows.Controls.Grid
                $row.Margin = '0,0,0,16'
                Add-QacColumns $row @('Auto', '*')
                $num = New-Object Windows.Controls.Border
                $num.Width = 32; $num.Height = 32; $num.CornerRadius = 16
                $num.Background = Get-Brush '#E6F4F1'
                $num.VerticalAlignment = 'Top'; $num.Margin = '0,0,16,0'
                $nt = New-QacSignText ([string]$n) 15 '#0F766E'
                $nt.HorizontalAlignment = 'Center'; $nt.VerticalAlignment = 'Center'
                $num.Child = $nt
                [void]$row.Children.Add($num)
                $col = New-Object Windows.Controls.StackPanel
                $col.Margin = '0,3,0,0'
                [Windows.Controls.Grid]::SetColumn($col, 1)
                [void]$col.Children.Add((New-QacLsBody (Get-QacLsText $a 'title') 16.5 '#101828' 'SemiBold'))
                $at = New-QacLsBody (Get-QacLsText $a 'text') 15.5 '#475467'
                $at.Margin = '0,2,0,0'
                [void]$col.Children.Add($at)
                [void]$row.Children.Add($col)
                [void]$list.Children.Add($row)
            }
            [void]$sp.Children.Add($list)
        }
    }
    return $sp
}

# The phone number of an "act" step: a white plate in the heading typeface, plain text (never a link).
function New-QacLsPhoneSign([string]$Number, [string]$Label) {
    $wrap = New-Object Windows.Controls.StackPanel
    $wrap.Width = 330
    $plate = New-Object Windows.Controls.Border
    $plate.Background = Get-Brush '#FFFFFF'; $plate.CornerRadius = 14; $plate.Padding = 5
    $plate.Effect = New-QacLsShadow 18 4 0.16
    $in = New-Object Windows.Controls.Border
    $in.BorderBrush = Get-Brush '#101828'; $in.BorderThickness = 3; $in.CornerRadius = 10; $in.Padding = '10,20,10,18'
    $t = New-QacSignText $Number 34 '#101828'
    $t.HorizontalAlignment = 'Center'; $t.TextAlignment = 'Center'
    $in.Child = $t
    $plate.Child = $in
    [void]$wrap.Children.Add($plate)
    if ($Label) {
        $lt = New-QacWrapText $Label 14.5 '#475467'
        $lt.TextAlignment = 'Center'; $lt.Margin = '0,14,0,0'
        [void]$wrap.Children.Add($lt)
    }
    return $wrap
}

# Text on the left and the picture on the right (page 900 wide or more), or the picture under the text.
function Set-QacLessonStepGrid {
    $L = $script:QacLs
    $g = $L.stepGrid
    if (-not $g) { return }
    $tx = $L.stepText; $pic = $L.stepPic
    $g.RowDefinitions.Clear(); $g.ColumnDefinitions.Clear()
    if (-not $pic) {
        Add-QacColumns $g @('*')
        [Windows.Controls.Grid]::SetColumn($tx, 0); [Windows.Controls.Grid]::SetRow($tx, 0); [Windows.Controls.Grid]::SetColumnSpan($tx, 1)
        return
    }
    if ($L.wide) {
        Add-QacColumns $g @('*', '36', 'Auto')
        [Windows.Controls.Grid]::SetRow($tx, 0); [Windows.Controls.Grid]::SetColumn($tx, 0); [Windows.Controls.Grid]::SetColumnSpan($tx, 1)
        [Windows.Controls.Grid]::SetRow($pic, 0); [Windows.Controls.Grid]::SetColumn($pic, 2); [Windows.Controls.Grid]::SetColumnSpan($pic, 1)
        $pic.Margin = '0,0,0,0'; $pic.HorizontalAlignment = 'Right'
    } else {
        Add-QacColumns $g @('*')
        $r0 = New-Object Windows.Controls.RowDefinition; $r0.Height = 'Auto'
        $r1 = New-Object Windows.Controls.RowDefinition; $r1.Height = 'Auto'
        $g.RowDefinitions.Add($r0); $g.RowDefinitions.Add($r1)
        [Windows.Controls.Grid]::SetRow($tx, 0); [Windows.Controls.Grid]::SetColumn($tx, 0); [Windows.Controls.Grid]::SetColumnSpan($tx, 1)
        [Windows.Controls.Grid]::SetRow($pic, 1); [Windows.Controls.Grid]::SetColumn($pic, 0); [Windows.Controls.Grid]::SetColumnSpan($pic, 1)
        $pic.Margin = '0,28,0,4'; $pic.HorizontalAlignment = 'Center'
    }
}

# One step of a lesson (the page's content is replaced). Pick: a quiz with that answer already picked
# (pictures and tests).
function Show-QacLessonStep([int]$LessonIndex, [int]$StepIndex, [int]$Pick = -1) {
    $L = $script:QacLs
    $P = $L.panel
    Stop-QacLessonMotion
    $less = @((Get-QacLessons).lessons)
    if ($LessonIndex -lt 0 -or $LessonIndex -ge $less.Count) { Show-QacLessonHome; return }
    $lesson = $less[$LessonIndex]
    $steps = @(@(Get-QacLsList $lesson 'steps')[0])
    if ($StepIndex -lt 0) { $StepIndex = 0 }
    if ($StepIndex -ge $steps.Count) { $StepIndex = $steps.Count - 1 }
    $step = $steps[$StepIndex]
    $kind = Get-QacLsText $step 'kind'
    $L.view = 'step'; $L.lesson = $LessonIndex; $L.step = $StepIndex; $L.curStep = $step; $L.picked = -1
    $L.choices = $null; $L.quizBox = $null; $L.nextBtn = $null
    $L.wide = Get-QacLessonsWide
    $P.Children.Clear()
    Add-QacLessonHead $lesson $LessonIndex $less.Count $StepIndex $steps.Count

    # The picture: a drawn scene, or the phone sign of an "act" step.
    $pic = $null; $marks = @{}; $scene = $null
    $sc = Get-QacLsValue $step 'scene'
    if ($sc -is [Collections.IDictionary]) {
        $scene = New-QacScene $sc
        # A group with a name, so that Narrator does not read the picture's words as the app's own.
        $pic = New-Object Windows.Controls.GroupBox
        $plain = New-Object Windows.Controls.ControlTemplate([Windows.Controls.GroupBox])
        $plain.VisualTree = New-Object Windows.FrameworkElementFactory([Windows.Controls.ContentPresenter])
        $pic.Template = $plain
        $pic.Content = $scene.element
        [Windows.Automation.AutomationProperties]::SetName($pic, ('Picture, ' + (Get-QacSceneLabel $sc).ToLowerInvariant().TrimEnd('.').Replace('. ', ', ') + ': ' + (Get-QacLsText $sc 'title')))
        $marks = $scene.markers
    } elseif ($kind -eq 'act' -and (Get-QacLsText $step 'phone')) {
        $pic = New-QacLsPhoneSign (Get-QacLsText $step 'phone') (Get-QacLsText $step 'phoneLabel')
    }
    $tx = New-QacLsStepText $step $kind $marks

    $card = New-QacCard '32,30,32,30'
    $g = New-Object Windows.Controls.Grid
    $L.stepGrid = $g; $L.stepText = $tx; $L.stepPic = $pic
    [void]$g.Children.Add($tx)
    if ($pic) { $pic.VerticalAlignment = 'Top'; [void]$g.Children.Add($pic) }
    Set-QacLessonStepGrid
    $L.relayout = { Set-QacLessonStepGrid }
    $card.Child = $g
    [void]$P.Children.Add($card)

    $last = ($StepIndex -ge $steps.Count - 1)
    $enabled = ($kind -ne 'quiz')
    [void]$P.Children.Add((New-QacLessonButtons $(if ($last) { 'Finish lesson' } else { 'Next' }) $enabled))
    Invoke-QacFadeIn $card 0 8 220
    if ($scene -and $scene.wave) { Start-QacSceneWave $scene.wave }
    Move-QacLessonsToTop
    Set-QacLessonFocus $tx.Children[0]
    if ($kind -eq 'quiz' -and $Pick -ge 0) { Select-QacLessonChoice $Pick }
}

# ------------------------------------------------------------- the finish screen --

function Show-QacLessonFinish([int]$Index) {
    $L = $script:QacLs
    $P = $L.panel
    Stop-QacLessonMotion
    $less = @((Get-QacLessons).lessons)
    if ($Index -lt 0 -or $Index -ge $less.Count) { Show-QacLessonHome; return }
    $lesson = $less[$Index]
    $L.view = 'finish'; $L.lesson = $Index; $L.relayout = $null
    $P.Children.Clear()
    $col = New-Object Windows.Controls.StackPanel
    $col.HorizontalAlignment = 'Center'; $col.MaxWidth = 640; $col.Margin = '0,40,0,0'
    $circle = New-Object Windows.Controls.Grid
    $circle.Width = 88; $circle.Height = 88; $circle.HorizontalAlignment = 'Center'
    $e = New-Object Windows.Shapes.Ellipse
    $e.Width = 88; $e.Height = 88; $e.Fill = Get-Brush '#15803D'
    [void]$circle.Children.Add($e)
    $tk = New-QacIcon 'tick' 48 '#FFFFFF' 3
    $tk.HorizontalAlignment = 'Center'; $tk.VerticalAlignment = 'Center'
    [void]$circle.Children.Add($tk)
    [void]$col.Children.Add($circle)
    $h = New-QacSignText 'Lesson complete' 32 '#101828'
    $h.HorizontalAlignment = 'Center'; $h.TextAlignment = 'Center'; $h.Margin = '0,22,0,0'
    [void]$col.Children.Add($h)
    # The habit, on a white sign (as the password page's "Time to guess" sign).
    $plate = New-Object Windows.Controls.Border
    $plate.Background = Get-Brush '#FFFFFF'; $plate.CornerRadius = 14; $plate.Padding = 5
    $plate.Margin = '0,26,0,0'
    $plate.Effect = New-QacLsShadow 18 4 0.16
    $in = New-Object Windows.Controls.Border
    $in.BorderBrush = Get-Brush '#101828'; $in.BorderThickness = 2; $in.CornerRadius = 10; $in.Padding = '30,24,30,24'
    $ht = New-QacSignText (Get-QacLsText $lesson 'habit') 23 '#101828'
    $ht.TextAlignment = 'Center'; $ht.LineHeight = 32; $ht.LineStackingStrategy = 'BlockLineHeight'
    $in.Child = $ht
    $plate.Child = $in
    [void]$col.Children.Add($plate)
    $allDone = ((Get-QacLessonNext) -lt 0)
    if ($allDone) {
        $ad = New-QacLsBody (Get-QacLsText (Get-QacLessons).file 'allDoneLine') 16.5 '#344054'
        $ad.TextAlignment = 'Center'; $ad.Margin = '0,22,0,0'
        [void]$col.Children.Add($ad)
    }
    if ($L.saveFailed) {
        $sf = New-QacWrapText 'Your progress could not be saved on this computer.' 13.5 '#93370D'
        $sf.TextAlignment = 'Center'; $sf.Margin = '0,14,0,0'
        [void]$col.Children.Add($sf)
    }
    $row = New-Object Windows.Controls.WrapPanel
    $row.HorizontalAlignment = 'Center'; $row.Margin = '0,28,0,0'
    $first = $null
    if ($Index -lt $less.Count - 1) {
        $nl = New-QacLookButton 'Next lesson' $true
        $nl.Margin = '0,0,12,8'
        $nl.Tag = $Index + 1
        [Windows.Automation.AutomationProperties]::SetAutomationId($nl, 'Lesson-nextlesson')
        $nl.Add_Click({ param($s, $e) Show-QacLessonStep ([int]$s.Tag) 0 })
        [void]$row.Children.Add($nl)
        $first = $nl
    }
    $al = New-QacLookButton 'All lessons' $(-not $first)
    $al.Margin = '0,0,0,8'
    [Windows.Automation.AutomationProperties]::SetAutomationId($al, 'Lesson-all')
    $al.Add_Click({ Show-QacLessonHomeAgain })
    [void]$row.Children.Add($al)
    [void]$col.Children.Add($row)
    [void]$P.Children.Add($col)
    Invoke-QacPop $circle 0 420 0.5
    Invoke-QacFadeIn $h 120 8 260
    Invoke-QacFadeIn $plate 220 8 280
    Move-QacLessonsToTop
    $col.UpdateLayout()
    if ($first) { [void]$first.Focus() } else { [void]$al.Focus() }
    Set-QacSaid $ht $ht.Text
}

# A picture (-Preview) of one step: spec is "<lessonId>:<stepIndex>", with ":pick<N>" for a quiz with
# answer N picked, or "<lessonId>:done" for the finish screen. Nothing is saved.
function Show-QacLessonPreview($Panel, [string]$Spec) {
    Show-QacLessonsPage $Panel
    $parts = $Spec.Split(':')
    $less = @((Get-QacLessons).lessons)
    $idx = -1
    for ($i = 0; $i -lt $less.Count; $i++) { if ((Get-QacLsText $less[$i] 'id') -ceq $parts[0]) { $idx = $i } }
    if ($idx -lt 0) { return }
    if ($parts.Count -gt 1 -and $parts[1] -eq 'done') { Show-QacLessonFinish $idx; return }
    $step = 0
    if ($parts.Count -gt 1) { [void][int]::TryParse($parts[1], [ref]$step) }
    $pick = -1
    if ($parts.Count -gt 2 -and $parts[2] -match '^pick(\d+)$') { $pick = [int]$Matches[1] }
    Show-QacLessonStep $idx $step $pick
}

# ------------------------------------------------------------ the pictures --
# A realistic but plain mock of a phone, a call or a computer window, in greys with one accent, drawn
# from the lesson file (no image files). Items come in one after another (40 ms apart); a numbered
# marker sits beside each flagged item and pops in with its explanation.

$script:QacSceneInk = '#101828'

function New-QacSceneText([string]$Text, [double]$Size, [string]$Color, [string]$Weight = 'Normal') {
    $t = New-QacWrapText $Text $Size $Color $Weight
    $t.LineHeight = [Math]::Round($Size * 1.4)
    $t.LineStackingStrategy = 'BlockLineHeight'
    return $t
}

# A message bubble: from them (grey, at the left) or from you (green, at the right).
function New-QacBubble([string]$Text, [bool]$Mine, [double]$MaxWidth, [bool]$Dark) {
    $b = New-Object Windows.Controls.Border
    $b.CornerRadius = $(if ($Mine) { '16,16,4,16' } else { '16,16,16,4' })
    $b.Padding = '13,9,13,10'
    $b.MaxWidth = $MaxWidth
    $b.HorizontalAlignment = $(if ($Mine) { 'Right' } else { 'Left' })
    $b.Background = Get-Brush $(if ($Mine) { '#0F766E' } elseif ($Dark) { '#344054' } else { '#EAECF0' })
    $b.Child = New-QacSceneText $Text 14 $(if ($Mine -or $Dark) { '#FFFFFF' } else { '#101828' })
    return $b
}

# A video tile: a dark panel with a head-and-shoulders outline and the name.
function New-QacFaceTile([string]$Name, [double]$Height, [double]$LabelHeight = 30) {
    $b = New-Object Windows.Controls.Border
    $b.Background = Get-Brush '#344054'; $b.CornerRadius = 10; $b.Height = $Height
    $g = New-Object Windows.Controls.Grid
    $r0 = New-Object Windows.Controls.RowDefinition; $r0.Height = '*'
    $r1 = New-Object Windows.Controls.RowDefinition; $r1.Height = 'Auto'
    $g.RowDefinitions.Add($r0); $g.RowDefinitions.Add($r1)
    $vb = New-Object Windows.Controls.Viewbox
    $vb.Stretch = 'Uniform'; $vb.Margin = '0,10,0,6'
    $cv = New-Object Windows.Controls.Canvas
    $cv.Width = 100; $cv.Height = 75
    $head = New-Object Windows.Shapes.Ellipse
    $head.Width = 28; $head.Height = 28; $head.Fill = Get-Brush '#667085'
    [Windows.Controls.Canvas]::SetLeft($head, 36); [Windows.Controls.Canvas]::SetTop($head, 8)
    [void]$cv.Children.Add($head)
    $sh = New-Object Windows.Shapes.Path
    $sh.Data = [Windows.Media.Geometry]::Parse('M 18 75 C 18 50 34 42 50 42 C 66 42 82 50 82 75 Z')
    $sh.Fill = Get-Brush '#667085'
    [void]$cv.Children.Add($sh)
    $vb.Child = $cv
    [void]$g.Children.Add($vb)
    $lb = New-Object Windows.Controls.Border
    $lb.MinHeight = $LabelHeight; $lb.CornerRadius = '0,0,10,10'; $lb.Padding = '9,5,9,6'
    $lb.Background = Get-Brush '#1D2939'
    $lb.Child = New-QacWrapText $Name 12 '#FFFFFF' 'SemiBold'
    $lb.Child.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetRow($lb, 1)
    [void]$g.Children.Add($lb)
    $b.Child = $g
    return $b
}

# The voice wave: 24 bars. With motion they rise and fall gently while the picture is shown.
function New-QacWave([bool]$Dark) {
    $row = New-Object Windows.Controls.StackPanel
    $row.Orientation = 'Horizontal'; $row.HorizontalAlignment = 'Center'; $row.Height = 44
    $bars = New-Object System.Collections.ArrayList
    for ($i = 0; $i -lt 24; $i++) {
        $h = 8 + [Math]::Round(24 * [Math]::Abs([Math]::Sin($i * 0.55 + 0.6) * [Math]::Cos($i * 0.21)))
        $b = New-Object Windows.Controls.Border
        $b.Width = 4; $b.Height = $h; $b.CornerRadius = 2; $b.VerticalAlignment = 'Center'
        $b.Margin = $(if ($i -eq 0) { '0' } else { '3,0,0,0' })
        $b.Background = Get-Brush $(if ($Dark) { '#5FD3C4' } else { '#0F766E' })
        $b.Tag = $h
        [void]$row.Children.Add($b)
        [void]$bars.Add($b)
    }
    $row.Tag = $bars
    return $row
}

function Start-QacSceneWave($Bars) {
    if (-not (Test-QacMotion) -or -not $Bars -or @($Bars).Count -eq 0) { return }
    Stop-QacLessonMotion
    $t = New-Object Windows.Threading.DispatcherTimer
    $t.Interval = [TimeSpan]::FromMilliseconds(80)
    $t.Tag = @{ bars = @($Bars); t0 = [DateTime]::UtcNow }
    $t.Add_Tick({
        param($s, $e)
        $g = $s.Tag
        $sec = ([DateTime]::UtcNow - $g.t0).TotalSeconds
        $i = 0
        foreach ($b in $g.bars) {
            $base = [double]$b.Tag
            $b.Height = [Math]::Max(5, $base * (0.72 + 0.28 * [Math]::Sin($sec * 3.2 + $i * 0.7)))
            $i++
        }
    })
    $script:QacLs.waveTimer = $t
    $t.Start()
}

# One item as an element. Dark: white words on the call screen. Phone: inside a narrow screen.
function New-QacSceneItem($Item, [string]$Frame, $Out) {
    $kind = Get-QacLsText $Item 'kind'
    $text = Get-QacLsText $Item 'text'
    $dark = ($Frame -eq 'call')
    $phone = ($Frame -ne 'window')
    $ink = $(if ($dark) { '#FFFFFF' } else { '#101828' })
    switch ($kind) {
        'from' {
            $t = New-Object Windows.Controls.TextBlock
            $t.TextWrapping = 'Wrap'; $t.FontSize = 13.5
            $r1 = New-Object Windows.Documents.Run('From  '); $r1.Foreground = Get-Brush '#7D8796'; $r1.FontSize = 12.5
            $r2 = New-Object Windows.Documents.Run($text); $r2.Foreground = Get-Brush $ink; $r2.FontWeight = 'SemiBold'
            $t.Inlines.Add($r1); $t.Inlines.Add($r2)
            return $t
        }
        'subject' { return (New-QacSceneText $text 15.5 $ink 'Bold') }
        'time' {
            $t = New-Text $text 12 $(if ($dark) { '#C2C8D0' } else { '#7D8796' })
            if ($phone) { $t.HorizontalAlignment = 'Center' }
            return $t
        }
        'text' {
            if ($dark) { $t = New-QacSceneText $text 16 '#F5F7FA'; $t.TextAlignment = 'Center'; return $t }
            return (New-QacSceneText $text 14 '#344054')
        }
        'in' { return (New-QacBubble $text $false $(if ($phone) { 190 } else { 290 }) $dark) }
        'out' { return (New-QacBubble $text $true $(if ($phone) { 190 } else { 290 }) $dark) }
        'link' {
            $t = New-QacSceneText $text 14 '#1D5FB4'
            $t.TextDecorations = [Windows.TextDecorations]::Underline
            return $t
        }
        'button' {
            $b = New-Object Windows.Controls.Border
            $b.Background = Get-Brush '#1D5FB4'; $b.CornerRadius = 8; $b.Padding = '20,10,20,11'
            $b.HorizontalAlignment = $(if ($phone) { 'Stretch' } else { 'Left' })
            $t = New-QacWrapText $text 14 '#FFFFFF' 'SemiBold'
            $t.HorizontalAlignment = 'Center'; $t.TextAlignment = 'Center'
            $b.Child = $t
            return $b
        }
        'alert' {
            $b = New-Object Windows.Controls.Border
            $b.Background = Get-Brush '#B42318'; $b.CornerRadius = 8; $b.Padding = '12,10,12,11'
            $g = New-Object Windows.Controls.Grid
            Add-QacColumns $g @('Auto', '*')
            $ic = New-QacIcon 'warning' 22 '#FFFFFF' 2
            $ic.Margin = '0,0,10,0'; $ic.VerticalAlignment = 'Center'
            [void]$g.Children.Add($ic)
            $t = New-QacSceneText $text 14.5 '#FFFFFF' 'Bold'
            $t.VerticalAlignment = 'Center'
            [Windows.Controls.Grid]::SetColumn($t, 1)
            [void]$g.Children.Add($t)
            $b.Child = $g
            return $b
        }
        'steps' {
            $b = New-Object Windows.Controls.Border
            $b.Background = Get-Brush '#F7F8FA'; $b.BorderBrush = Get-Brush '#E4E7EC'; $b.BorderThickness = 1; $b.CornerRadius = 8; $b.Padding = '12,11,12,3'
            $sp = New-Object Windows.Controls.StackPanel
            $n = 0
            foreach ($line in $text.Split('|')) {
                $n++
                $g = New-Object Windows.Controls.Grid
                $g.Margin = '0,0,0,8'
                Add-QacColumns $g @('Auto', '*')
                $c = New-Object Windows.Controls.Border
                $c.Width = 20; $c.Height = 20; $c.CornerRadius = 10; $c.Background = Get-Brush '#475467'; $c.VerticalAlignment = 'Top'; $c.Margin = '0,1,10,0'
                $nt = New-Text ([string]$n) 11.5 '#FFFFFF' 'Bold'
                $nt.HorizontalAlignment = 'Center'; $nt.VerticalAlignment = 'Center'
                $c.Child = $nt
                [void]$g.Children.Add($c)
                $lt = New-QacSceneText $line 13.5 '#101828'
                [Windows.Controls.Grid]::SetColumn($lt, 1)
                [void]$g.Children.Add($lt)
                [void]$sp.Children.Add($g)
            }
            $b.Child = $sp
            return $b
        }
        'wave' {
            $w = New-QacWave $dark
            $Out.wave = $w.Tag
            return $w
        }
        'face' { return (New-QacFaceTile $text 150) }
        'code' {
            $b = New-Object Windows.Controls.Border
            $b.Background = Get-Brush $(if ($dark) { '#344054' } else { '#F7F8FA' }); $b.CornerRadius = 10; $b.Padding = '16,10,16,10'; $b.HorizontalAlignment = 'Center'
            $b.Child = New-QacSignText $text 34 $ink
            return $b
        }
    }
    return (New-QacSceneText $text 14 '#344054')
}

# The items of a scene as a column. A flagged item has its marker in the gutter at the right (in a
# call, the same gutter at the left keeps the words centred). Consecutive faces share a grid.
function New-QacSceneBody($Items, [string]$Frame, $Out) {
    $sp = New-Object Windows.Controls.StackPanel
    $hasFlags = $false
    foreach ($it in $Items) { if ($null -ne (Get-QacLsValue $it 'flag')) { $hasFlags = $true } }
    $centre = ($Frame -eq 'call')
    $i = 0; $n = 0
    while ($i -lt $Items.Count) {
        $it = $Items[$i]
        $kind = Get-QacLsText $it 'kind'
        $flag = Get-QacLsValue $it 'flag'
        $row = New-Object Windows.Controls.Grid
        $row.Margin = '0,0,0,11'
        if ($hasFlags) { if ($centre) { Add-QacColumns $row @('30', '*', '30') } else { Add-QacColumns $row @('*', '30') } }
        $cell = $(if ($hasFlags -and $centre) { 1 } else { 0 })
        $addMarker = $true
        if ($kind -eq 'face') {
            $j = $i
            while ($j -lt $Items.Count -and (Get-QacLsText $Items[$j] 'kind') -eq 'face') { $j++ }
            $count = $j - $i
            $addMarker = ($count -eq 1)
            if ($count -eq 1) {
                $el = New-QacFaceTile (Get-QacLsText $it 'text') 168 30
            } else {
                $el = New-Object Windows.Controls.Primitives.UniformGrid
                $el.Columns = $(if ($count -eq 2 -or $count -eq 4) { 2 } else { 3 })
                for ($k = $i; $k -lt $j; $k++) {
                    $tile = New-QacFaceTile (Get-QacLsText $Items[$k] 'text') 112 40
                    $tile.Margin = '3'
                    $kf = Get-QacLsValue $Items[$k] 'flag'
                    if ($null -ne $kf) {
                        $g2 = New-Object Windows.Controls.Grid
                        $g2.Children.Add($tile) | Out-Null
                        $mk = New-QacMarker ([int]$kf)
                        $mk.HorizontalAlignment = 'Right'; $mk.Margin = '0,8,8,0'
                        [void]$g2.Children.Add($mk)
                        $Out.markers[[int]$kf] = $mk
                        [void]$el.Children.Add($g2)
                    } else { [void]$el.Children.Add($tile) }
                }
                $el.Margin = '-3,0,-3,0'
            }
            $i = $j
        } else {
            $el = New-QacSceneItem $it $Frame $Out
            $i++
        }
        [Windows.Controls.Grid]::SetColumn($el, $cell)
        [void]$row.Children.Add($el)
        if ($null -ne $flag -and $addMarker) {
            $mk = New-QacMarker ([int]$flag)
            $mk.Margin = '8,1,0,0'; $mk.HorizontalAlignment = 'Left'
            [Windows.Controls.Grid]::SetColumn($mk, $(if ($centre) { 2 } else { 1 }))
            [void]$row.Children.Add($mk)
            $Out.markers[[int]$flag] = $mk
        }
        Invoke-QacFadeIn $el ($n * 40) 4 220
        $n++
        [void]$sp.Children.Add($row)
    }
    return $sp
}

# The dark rounded phone around a screen (radius 36, 10 px bezel). The shadow is on its own shape
# behind, so the screen's words stay crisp.
function New-QacPhoneShell($Screen, [double]$Width, [string]$Bezel = '#1D2939') {
    $root = New-Object Windows.Controls.Grid
    $root.Width = $Width
    $sh = New-Object Windows.Controls.Border
    $sh.Background = Get-Brush $Bezel; $sh.CornerRadius = 36
    $sh.Effect = New-QacLsShadow 24 6 0.24
    [void]$root.Children.Add($sh)
    $bz = New-Object Windows.Controls.Border
    $bz.Background = Get-Brush $Bezel; $bz.CornerRadius = 36; $bz.Padding = 10
    $bz.Child = $Screen
    [void]$root.Children.Add($bz)
    return $root
}

# The camera dot at the top and the home bar at the bottom of a phone screen.
function New-QacPhoneDot([string]$Color) {
    $d = New-Object Windows.Shapes.Ellipse
    $d.Width = 10; $d.Height = 10; $d.Fill = Get-Brush $Color
    $d.HorizontalAlignment = 'Center'
    return $d
}
function New-QacHomeBar([string]$Color) {
    $b = New-Object Windows.Controls.Border
    $b.Width = 96; $b.Height = 4; $b.CornerRadius = 2; $b.Background = Get-Brush $Color
    $b.HorizontalAlignment = 'Center'; $b.Margin = '0,8,0,9'
    return $b
}

# What the band above a picture says: the file's words, or the scene's own (a picture that is not of a scam).
function Get-QacSceneLabel($Scene) {
    $own = Get-QacLsText $Scene 'label'
    if ($own) { return $own }
    return (Get-QacLsText (Get-QacLessons).file 'pictureLabel')
}

# The band above a picture and the picture under it: a pretend warning is never taken for a real one.
function Add-QacSceneBand($Scene, $Picture) {
    $band = New-Object Windows.Controls.Border
    $band.Background = Get-Brush '#FEF0C7'; $band.CornerRadius = 8; $band.Padding = '12,7,12,8'
    $band.Margin = '0,0,0,12'; $band.Width = $Picture.Width
    $t = New-QacWrapText (Get-QacSceneLabel $Scene) 14 '#93370D' 'SemiBold'
    $t.TextAlignment = 'Center'
    $band.Child = $t
    $sp = New-Object Windows.Controls.StackPanel
    [void]$sp.Children.Add($band)
    [void]$sp.Children.Add($Picture)
    return $sp
}

# A scene: @{ element; markers (flag number -> marker); wave (the bars, when there is a voice wave) }.
function New-QacScene($Scene) {
    $frame = Get-QacLsText $Scene 'frame'
    $items = @(@(Get-QacLsList $Scene 'items')[0] | Where-Object { $_ -is [Collections.IDictionary] })
    $out = @{ markers = @{}; wave = $null; element = $null }
    $title = Get-QacLsText $Scene 'title'
    $subtitle = Get-QacLsText $Scene 'subtitle'
    $body = New-QacSceneBody $items $frame $out
    $flagged = $false
    foreach ($it in $items) { if ($null -ne (Get-QacLsValue $it 'flag')) { $flagged = $true } }
    if ($frame -eq 'phone') {
        $screen = New-Object Windows.Controls.Border
        $screen.Background = Get-Brush '#FFFFFF'; $screen.CornerRadius = 27; $screen.MinHeight = 410
        $dock = New-Object Windows.Controls.DockPanel
        $dock.LastChildFill = $true
        $hb = New-QacHomeBar '#D0D5DD'
        [Windows.Controls.DockPanel]::SetDock($hb, 'Bottom')
        [void]$dock.Children.Add($hb)
        $top = New-Object Windows.Controls.Border
        $top.Background = Get-Brush '#F7F8FA'; $top.BorderBrush = Get-Brush '#E4E7EC'; $top.BorderThickness = '0,0,0,1'; $top.CornerRadius = '27,27,0,0'
        $top.Padding = '16,10,16,12'
        $ts = New-Object Windows.Controls.StackPanel
        [void]$ts.Children.Add((New-QacPhoneDot '#1D2939'))
        $tt = New-Text $title 15.5 '#101828' 'SemiBold'
        $tt.HorizontalAlignment = 'Center'; $tt.Margin = '0,12,0,0'
        [void]$ts.Children.Add($tt)
        if ($subtitle) { $st = New-Text $subtitle 12.5 '#667085'; $st.HorizontalAlignment = 'Center'; $st.Margin = '0,1,0,0'; [void]$ts.Children.Add($st) }
        $top.Child = $ts
        [Windows.Controls.DockPanel]::SetDock($top, 'Top')
        [void]$dock.Children.Add($top)
        $body.Margin = $(if ($flagged) { '14,16,8,10' } else { '14,16,14,10' })
        [void]$dock.Children.Add($body)
        $screen.Child = $dock
        $out.element = New-QacPhoneShell $screen 300
    } elseif ($frame -eq 'call') {
        $screen = New-Object Windows.Controls.Border
        $screen.Background = Get-Brush '#1D2939'; $screen.CornerRadius = 27; $screen.MinHeight = 560
        $g = New-Object Windows.Controls.Grid
        foreach ($h in @('Auto', 'Auto', '*', 'Auto', 'Auto')) { $rd = New-Object Windows.Controls.RowDefinition; $rd.Height = $h; $g.RowDefinitions.Add($rd) }
        $head = New-Object Windows.Controls.StackPanel
        $head.Margin = '16,12,16,0'
        [void]$head.Children.Add((New-QacPhoneDot '#0C111D'))
        $av = New-Object Windows.Controls.Grid
        $av.Width = 84; $av.Height = 84; $av.Margin = '0,34,0,0'
        $ae = New-Object Windows.Shapes.Ellipse
        $ae.Width = 84; $ae.Height = 84; $ae.Fill = Get-Brush '#344054'
        [void]$av.Children.Add($ae)
        if ($title -match '^\p{L}') { $ai = New-QacSignText ($title.Substring(0, 1).ToUpperInvariant()) 38 '#FFFFFF'; $ai.HorizontalAlignment = 'Center'; $ai.VerticalAlignment = 'Center'; [void]$av.Children.Add($ai) }
        else { $ai = New-QacIcon 'user' 42 '#FFFFFF' 2; $ai.HorizontalAlignment = 'Center'; $ai.VerticalAlignment = 'Center'; [void]$av.Children.Add($ai) }
        [void]$head.Children.Add($av)
        $ct = New-QacSignText $title 27 '#FFFFFF'
        $ct.HorizontalAlignment = 'Center'; $ct.TextAlignment = 'Center'; $ct.Margin = '0,16,0,0'
        [void]$head.Children.Add($ct)
        if ($subtitle) { $cs = New-Text $subtitle 15 '#C2C8D0'; $cs.HorizontalAlignment = 'Center'; $cs.Margin = '0,4,0,0'; [void]$head.Children.Add($cs) }
        [void]$g.Children.Add($head)
        $body.Margin = '14,26,14,0'
        [Windows.Controls.Grid]::SetRow($body, 1)
        [void]$g.Children.Add($body)
        $btns = New-Object Windows.Controls.StackPanel
        $btns.Orientation = 'Horizontal'; $btns.HorizontalAlignment = 'Center'; $btns.Margin = '0,18,0,6'
        foreach ($b in @(@('#D92D20', $true), @('#1FA35C', $false))) {
            $c = New-Object Windows.Controls.Grid
            $c.Width = 60; $c.Height = 60; $c.Margin = $(if ($b[1]) { '0,0,48,0' } else { '0' })
            $ce = New-Object Windows.Shapes.Ellipse
            $ce.Width = 60; $ce.Height = 60; $ce.Fill = Get-Brush $b[0]
            [void]$c.Children.Add($ce)
            $pi = New-QacIcon 'phone' 28 '#FFFFFF' 2
            $pi.HorizontalAlignment = 'Center'; $pi.VerticalAlignment = 'Center'
            if ($b[1]) { $pi.RenderTransformOrigin = New-Object Windows.Point(0.5, 0.5); $pi.RenderTransform = New-Object Windows.Media.RotateTransform(135) }
            [void]$c.Children.Add($pi)
            [void]$btns.Children.Add($c)
        }
        [Windows.Controls.Grid]::SetRow($btns, 3)
        [void]$g.Children.Add($btns)
        $hb = New-QacHomeBar '#667085'
        [Windows.Controls.Grid]::SetRow($hb, 4)
        [void]$g.Children.Add($hb)
        $screen.Child = $g
        $out.element = New-QacPhoneShell $screen 300 '#0C111D'
    } else {
        $root = New-Object Windows.Controls.Grid
        $root.Width = 360
        $sh = New-Object Windows.Controls.Border
        $sh.Background = Get-Brush '#FFFFFF'; $sh.CornerRadius = 12
        $sh.Effect = New-QacLsShadow 18 3 0.18
        [void]$root.Children.Add($sh)
        $win = New-Object Windows.Controls.Border
        $win.Background = Get-Brush '#FFFFFF'; $win.CornerRadius = 12; $win.BorderBrush = Get-Brush '#D0D5DD'; $win.BorderThickness = 1
        $dock = New-Object Windows.Controls.DockPanel
        $dock.LastChildFill = $true
        $bar = New-Object Windows.Controls.Border
        $bar.Background = Get-Brush '#EAECF0'; $bar.BorderBrush = Get-Brush '#D0D5DD'; $bar.BorderThickness = '0,0,0,1'; $bar.CornerRadius = '11,11,0,0'; $bar.Padding = '13,10,13,10'
        $bg = New-Object Windows.Controls.Grid
        Add-QacColumns $bg @('Auto', '*', 'Auto')
        $dots = New-Object Windows.Controls.StackPanel
        $dots.Orientation = 'Horizontal'; $dots.VerticalAlignment = 'Center'
        for ($i = 0; $i -lt 3; $i++) { $dt = New-Object Windows.Shapes.Ellipse; $dt.Width = 10; $dt.Height = 10; $dt.Fill = Get-Brush '#C2C8D0'; $dt.Margin = $(if ($i -eq 0) { '0' } else { '6,0,0,0' }); [void]$dots.Children.Add($dt) }
        [void]$bg.Children.Add($dots)
        $wt = New-Text $title 13 '#475467' 'SemiBold'
        $wt.HorizontalAlignment = 'Center'; $wt.VerticalAlignment = 'Center'; $wt.TextTrimming = 'CharacterEllipsis'; $wt.Margin = '10,0,10,0'
        [Windows.Controls.Grid]::SetColumn($wt, 1)
        [void]$bg.Children.Add($wt)
        $sp = New-Object Windows.Controls.Border
        $sp.Width = 46
        [Windows.Controls.Grid]::SetColumn($sp, 2)
        [void]$bg.Children.Add($sp)
        $bar.Child = $bg
        [Windows.Controls.DockPanel]::SetDock($bar, 'Top')
        [void]$dock.Children.Add($bar)
        $address = Get-QacLsText $Scene 'address'
        if ($address) {
            $ab = New-Object Windows.Controls.Border
            $ab.Padding = '12,9,12,9'; $ab.BorderBrush = Get-Brush '#E4E7EC'; $ab.BorderThickness = '0,0,0,1'
            $pill = New-Object Windows.Controls.Border
            $pill.Background = Get-Brush '#F7F8FA'; $pill.CornerRadius = 8; $pill.Padding = '10,6,10,6'
            $ag = New-Object Windows.Controls.Grid
            Add-QacColumns $ag @('Auto', '*')
            $li = New-QacIcon 'lock' 15 '#667085' 2
            $li.Margin = '0,0,8,0'; $li.VerticalAlignment = 'Center'
            [void]$ag.Children.Add($li)
            $at = New-Text $address 13 '#344054'
            $at.TextWrapping = 'Wrap'; $at.VerticalAlignment = 'Center'
            [Windows.Controls.Grid]::SetColumn($at, 1)
            [void]$ag.Children.Add($at)
            $pill.Child = $ag
            $ab.Child = $pill
            [Windows.Controls.DockPanel]::SetDock($ab, 'Top')
            [void]$dock.Children.Add($ab)
        }
        $body.Margin = $(if ($flagged) { '18,16,8,8' } else { '18,16,18,8' })
        [void]$dock.Children.Add($body)
        $win.Child = $dock
        [void]$root.Children.Add($win)
        $out.element = $root
    }
    $out.element = Add-QacSceneBand $Scene $out.element
    return $out
}
