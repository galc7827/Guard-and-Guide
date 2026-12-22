# Guard & Guide (Windows): the native report pages (Overview, the report, History), drawn
# in WPF from the report model (Get-QacReportModel, see docs\DESIGN.md), and the saved report file.
# Needs WindowParts.ps1 (Get-Brush, New-Text, New-Glyph, New-StatusIcon). Pure ASCII.
# Dot-sourced by QacApp.ps1. Buttons call Invoke-QacAction <name> (defined by QacApp.ps1).

# ------------------------------------------------------------ the QAC look --
# Shared by every page of the app (Overview, Checking, History, Settings, Passwords, Done): the
# colours, the heading typeface and the small parts of docs\DESIGN.md "The QAC look" (Clear). Needs
# WindowParts.ps1 (Get-Brush, New-Text). Window styles (Primary, Secondary, Plain, Card, Toggle,
# Pick, the focus rings) are in QacWindow.xaml.ps1; Get-QacLookStyle finds one.

$script:QacColors = @{
    green = '#0F766E'; deep = '#115E59'; paper = '#F7F8FA'; ink = '#101828'
    text2 = '#344054'; text3 = '#475467'; text4 = '#667085'; faint = '#7D8796'
    card = '#FFFFFF'; edge = '#E4E7EC'; divider = '#EAECF0'; soft = '#F9FAFB'; track = '#EAECF0'; buttonEdge = '#D0D5DD'
    good = '#15803D'; attention = '#D97706'; problem = '#B42318'; ready = '#1D5FB4'; pending = '#98A2B3'
    softGreen = '#E6F4F1'; softGreenText = '#115E59'
}
$script:QacSignFontName = 'Segoe UI Variable Display, Segoe UI'
$script:QacSignFont = $null
$script:CondColor = @{ good = '#15803D'; fair = '#D97706'; poor = '#B42318' }
# Pills (background, text) and icon tiles (background, icon).
$script:QacPills = @{ good = @('#ECFDF3', '#067647'); attention = @('#FEF0C7', '#93370D'); problem = @('#FEE4E2', '#9F1F14'); ready = @('#E6EEF9', '#1D4F91'); neutral = @('#EAECF0', '#475467') }
$script:QacTiles = @{ green = @('#F2F4F7', '#344054'); blue = @('#E6EEF9', '#1D4F91'); amber = @('#FEF0C7', '#93370D'); restart = @('#FEDF89', '#93370D'); grey = @('#F2F4F7', '#475467') }
# Line icons: path data in a 24 x 24 box, drawn with a round 2 px stroke (the mockups' icons).
$script:QacIconPaths = @{
    home = 'M3 10.5 L12 3 L21 10.5 M5 9.5 V21 H19 V9.5 M10 21 V15 H14 V21'
    updates = 'M20 11 A8 8 0 0 0 5.1 7.5 M4 4 V8 H8 M4 13 A8 8 0 0 0 18.9 16.5 M20 20 V16 H16'
    clock = 'M3 12 A9 9 0 1 0 21 12 A9 9 0 1 0 3 12 Z M12 7 V12 L15 14'
    settings = 'M4 6 H13 M17 6 H20 M4 12 H7 M11 12 H20 M4 18 H15 M19 18 H20 M13 6 A2 2 0 1 0 17 6 A2 2 0 1 0 13 6 Z M7 12 A2 2 0 1 0 11 12 A2 2 0 1 0 7 12 Z M15 18 A2 2 0 1 0 19 18 A2 2 0 1 0 15 18 Z'
    lock = 'M7 11 H17 A2 2 0 0 1 19 13 V19 A2 2 0 0 1 17 21 H7 A2 2 0 0 1 5 19 V13 A2 2 0 0 1 7 11 Z M8 11 V8 A4 4 0 0 1 16 8 V11'
    monitor = 'M5 4 H19 A2 2 0 0 1 21 6 V14 A2 2 0 0 1 19 16 H5 A2 2 0 0 1 3 14 V6 A2 2 0 0 1 5 4 Z M8 20 H16 M12 16 V20'
    apps = 'M5.5 4 H9.5 A1.5 1.5 0 0 1 11 5.5 V9.5 A1.5 1.5 0 0 1 9.5 11 H5.5 A1.5 1.5 0 0 1 4 9.5 V5.5 A1.5 1.5 0 0 1 5.5 4 Z M14.5 4 H18.5 A1.5 1.5 0 0 1 20 5.5 V9.5 A1.5 1.5 0 0 1 18.5 11 H14.5 A1.5 1.5 0 0 1 13 9.5 V5.5 A1.5 1.5 0 0 1 14.5 4 Z M5.5 13 H9.5 A1.5 1.5 0 0 1 11 14.5 V18.5 A1.5 1.5 0 0 1 9.5 20 H5.5 A1.5 1.5 0 0 1 4 18.5 V14.5 A1.5 1.5 0 0 1 5.5 13 Z M14.5 13 H18.5 A1.5 1.5 0 0 1 20 14.5 V18.5 A1.5 1.5 0 0 1 18.5 20 H14.5 A1.5 1.5 0 0 1 13 18.5 V14.5 A1.5 1.5 0 0 1 14.5 13 Z'
    shield = 'M12 3 L20 6 V12 C20 16.5 16.6 20.2 12 21 C7.4 20.2 4 16.5 4 12 V6 Z'
    drive = 'M5 13 H19 A2 2 0 0 1 21 15 V18 A2 2 0 0 1 19 20 H5 A2 2 0 0 1 3 18 V15 A2 2 0 0 1 5 13 Z M5 13 L7.5 5 H16.5 L19 13 M16 16.5 H16.01'
    globe = 'M3 12 A9 9 0 1 0 21 12 A9 9 0 1 0 3 12 Z M3 12 H21 M12 3 C14.5 5.7 15.5 8.7 15.5 12 C15.5 15.3 14.5 18.3 12 21 C9.5 18.3 8.5 15.3 8.5 12 C8.5 8.7 9.5 5.7 12 3 Z'
    user = 'M8 8 A4 4 0 1 0 16 8 A4 4 0 1 0 8 8 Z M4 21 C4 16.6 7.6 14 12 14 C16.4 14 20 16.6 20 21'
    package = 'M12 3 L20 7.5 V16.5 L12 21 L4 16.5 V7.5 Z M4 7.5 L12 12 L20 7.5 M12 12 V21'
    undo = 'M9 14 L4 9 L9 4 M4 9 H14 A6 6 0 0 1 14 21 H11'
    bell = 'M6 16 V11 A6 6 0 0 1 18 11 V16 L20 18 H4 Z M10 21 H14'
    restart = 'M4 12 A8 8 0 1 0 6.3 6.3 M4 4 V8 H8'
    chip = 'M7 5 H17 A2 2 0 0 1 19 7 V17 A2 2 0 0 1 17 19 H7 A2 2 0 0 1 5 17 V7 A2 2 0 0 1 7 5 Z M9 9 H15 V15 H9 Z M9 2 V5 M15 2 V5 M9 19 V22 M15 19 V22 M2 9 H5 M2 15 H5 M19 9 H22 M19 15 H22'
    arrow = 'M5 12 H19 M13 6 L19 12 L13 18'
    report = 'M7 3 H17 A2 2 0 0 1 19 5 V19 A2 2 0 0 1 17 21 H7 A2 2 0 0 1 5 19 V5 A2 2 0 0 1 7 3 Z M9 8 H15 M9 12 H15 M9 16 H13'
    bulb = 'M9 18 H15 M10 21 H14 M12 3 A6 6 0 0 0 8 13.5 C8.6 14.1 9 14.9 9 16 H15 C15 14.9 15.4 14.1 16 13.5 A6 6 0 0 0 12 3 Z'
    chevron = 'M9 6 L15 12 L9 18'
    chevronDown = 'M6 9 L12 15 L18 9'
    back = 'M15 6 L9 12 L15 18'
    tick = 'M5 12.5 L9.5 17 L19 7.5'
    bang = 'M12 6 V13 M12 17.5 V17.51'
    cross = 'M7 7 L17 17 M17 7 L7 17'
    down = 'M12 5 V15 M7.5 11 L12 15.5 L16.5 11'
    info = 'M12 11 V17 M12 7.5 V7.51'
    # Scam safety (apps\shared\LESSONS.md, "Icons").
    shieldCheck = 'M12 3 L20 6 V12 C20 16.5 16.6 20.2 12 21 C7.4 20.2 4 16.5 4 12 V6 Z M8.5 12 L11 14.5 L15.5 10'
    sparkle = 'M12 3 L13.8 8.2 L19 10 L13.8 11.8 L12 17 L10.2 11.8 L5 10 L10.2 8.2 Z M19 15 L19.7 17.3 L22 18 L19.7 18.7 L19 21 L18.3 18.7 L16 18 L18.3 17.3 Z'
    phone = 'M6 3 H9 L11 8 L8.5 9.5 A12 12 0 0 0 14.5 15.5 L16 13 L21 15 V18 A3 3 0 0 1 18 21 A15 15 0 0 1 3 6 A3 3 0 0 1 6 3 Z'
    video = 'M4 7 H14 A2 2 0 0 1 16 9 V15 A2 2 0 0 1 14 17 H4 A2 2 0 0 1 2 15 V9 A2 2 0 0 1 4 7 Z M16 10.5 L22 7 V17 L16 13.5'
    mail = 'M4 5 H20 A1 1 0 0 1 21 6 V18 A1 1 0 0 1 20 19 H4 A1 1 0 0 1 3 18 V6 A1 1 0 0 1 4 5 Z M3.5 6 L12 13 L20.5 6'
    chat = 'M5 4 H19 A2 2 0 0 1 21 6 V15 A2 2 0 0 1 19 17 H10 L6 20.5 V17 H5 A2 2 0 0 1 3 15 V6 A2 2 0 0 1 5 4 Z'
    bank = 'M3 9 L12 4 L21 9 Z M5 10 V17 M9.5 10 V17 M14.5 10 V17 M19 10 V17 M3 20 H21'
    warning = 'M12 3.5 L22 20 H2 Z M12 10 V14 M12 17 V17.01'
    key = 'M4 15 A4 4 0 1 0 12 15 A4 4 0 1 0 4 15 Z M11 12 L20 3 M16 7 L19 10 M18.5 4.5 L21 7'
    help = 'M3 12 A9 9 0 1 0 21 12 A9 9 0 1 0 3 12 Z M8.5 12 A3.5 3.5 0 1 0 15.5 12 A3.5 3.5 0 1 0 8.5 12 Z M5.6 5.6 L9.5 9.5 M14.5 14.5 L18.4 18.4 M18.4 5.6 L14.5 9.5 M9.5 14.5 L5.6 18.4'
}

function Get-QacSignFont {
    if (-not $script:QacSignFont) { $script:QacSignFont = New-Object Windows.Media.FontFamily($script:QacSignFontName) }
    return $script:QacSignFont
}

# A style from the window (QacWindow.xaml.ps1), or $null when there is no window (tests).
function Get-QacLookStyle([string]$Name) {
    try { if ($script:QS -and $script:QS.win) { return $script:QS.win.FindResource($Name) } } catch {}
    return $null
}

# Text in the heading typeface (headings, the score, the strength label): semibold.
function New-QacSignText([string]$Text, [double]$Size, [string]$Color = '#101828', [string]$Weight = 'SemiBold') {
    $t = New-Text $Text $Size $Color $Weight
    $t.FontFamily = Get-QacSignFont
    $t.TextWrapping = 'Wrap'
    return $t
}

# A white card (radius 16, light edge).
function New-QacCard([string]$Padding = '24,20,24,22', [string]$Background = '#FFFFFF') {
    $b = New-Object Windows.Controls.Border
    $b.Background = Get-Brush $Background
    $b.BorderBrush = Get-Brush '#E4E7EC'
    $b.BorderThickness = 1
    $b.CornerRadius = 16
    $b.Padding = $Padding
    return $b
}

# A section heading (the heading typeface, 23).
function New-QacHeading([string]$Text, [string]$Margin = '0,32,0,14', [double]$Size = 23) {
    $t = New-QacSignText $Text $Size '#101828'
    $t.Margin = $Margin
    return $t
}

# A section heading with a short note on its right ("1 thing", "Nice to have ...").
function New-QacSectionHead([string]$Title, [string]$Note = '', [string]$Margin = '0,32,0,14', [double]$Size = 23) {
    $g = New-Object Windows.Controls.Grid
    $g.Margin = $Margin
    $c0 = New-Object Windows.Controls.ColumnDefinition; $c0.Width = '*'
    $c1 = New-Object Windows.Controls.ColumnDefinition; $c1.Width = 'Auto'
    $g.ColumnDefinitions.Add($c0); $g.ColumnDefinitions.Add($c1)
    $h = New-QacSignText $Title $Size '#101828'
    [void]$g.Children.Add($h)
    if ($Note) {
        $n = New-Text $Note 14 '#667085'
        $n.VerticalAlignment = 'Bottom'; $n.Margin = '16,0,0,3'
        [Windows.Controls.Grid]::SetColumn($n, 1)
        [void]$g.Children.Add($n)
    }
    return $g
}

# A rounded pill: good, attention, problem, ready or neutral.
function New-QacPill([string]$Text, [string]$Kind = 'neutral') {
    $c = $script:QacPills[$Kind]
    if (-not $c) { $c = $script:QacPills['neutral'] }
    $b = New-Object Windows.Controls.Border
    $b.Background = Get-Brush $c[0]
    $b.CornerRadius = 13
    $b.Padding = '10,4,10,5'
    $b.HorizontalAlignment = 'Left'; $b.VerticalAlignment = 'Center'
    $b.Child = New-Text $Text 13 $c[1] 'SemiBold'
    return $b
}

# A line icon (a name from $script:QacIconPaths, or path data in a 24 x 24 box).
function New-QacIcon([string]$Name, [double]$Size = 20, [string]$Color = '#0F766E', [double]$Thick = 2) {
    $d = $script:QacIconPaths[$Name]
    if (-not $d) { $d = $Name }
    $p = New-Object Windows.Shapes.Path
    $p.Data = [Windows.Media.Geometry]::Parse($d)
    $p.Stroke = Get-Brush $Color
    $p.StrokeThickness = $Thick
    $p.StrokeStartLineCap = 'Round'; $p.StrokeEndLineCap = 'Round'; $p.StrokeLineJoin = 'Round'
    $g = New-Object Windows.Controls.Grid
    $g.Width = 24; $g.Height = 24
    [void]$g.Children.Add($p)
    $v = New-Object Windows.Controls.Viewbox
    $v.Width = $Size; $v.Height = $Size
    $v.Child = $g
    $v.IsHitTestVisible = $false
    return $v
}

# An icon on a soft square tile (40 px, radius 10): green, blue, amber, restart or grey.
function New-QacTile([string]$Icon, [string]$Kind = 'green', [double]$Size = 40) {
    $c = $script:QacTiles[$Kind]
    if (-not $c) { $c = $script:QacTiles['green'] }
    $b = New-Object Windows.Controls.Border
    $b.Width = $Size; $b.Height = $Size
    $b.CornerRadius = [Math]::Round($Size / 4)
    $b.Background = Get-Brush $c[0]
    $b.Child = New-QacIcon $Icon ([Math]::Round($Size / 2)) $c[1]
    return $b
}

# A status dot: a circle with a white mark (good: tick, attention: "!", problem: cross, ready: down
# arrow, info: "i"), or a grey ring (pending: not yet, or not known).
function New-QacDot([string]$Kind, [double]$Size = 20) {
    $g = New-Object Windows.Controls.Grid
    $g.Width = $Size; $g.Height = $Size
    $look = @{ good = @('#15803D', 'tick', 'Good'); attention = @('#D97706', 'bang', 'Needs attention'); problem = @('#B42318', 'cross', 'Problem')
               ready = @('#1D5FB4', 'down', 'Ready to install'); info = @('#7D8796', 'info', 'Good to know') }
    $l = $look[$Kind]
    $e = New-Object Windows.Shapes.Ellipse
    $e.Width = $Size; $e.Height = $Size
    if (-not $l) {
        $e.Stroke = Get-Brush '#98A2B3'
        $e.StrokeThickness = [Math]::Max(2, $Size / 10)
        [void]$g.Children.Add($e)
        [Windows.Automation.AutomationProperties]::SetName($g, 'Not yet')
        return $g
    }
    $e.Fill = Get-Brush $l[0]
    [void]$g.Children.Add($e)
    $m = New-QacIcon $l[1] ([Math]::Round($Size * 0.6)) '#FFFFFF' 3
    $m.HorizontalAlignment = 'Center'; $m.VerticalAlignment = 'Center'
    [void]$g.Children.Add($m)
    [Windows.Automation.AutomationProperties]::SetName($g, $l[2])
    return $g
}

# A dot's status in words: Good, Needs a look, To fix, Update ready, Good to know, or Not known.
function Get-QacStatusWord([string]$Kind) {
    $w = @{ good = 'Good'; attention = 'Needs a look'; problem = 'To fix'; ready = 'Update ready'; info = 'Good to know' }[$Kind]
    if ($w) { return $w }
    return 'Not known'
}
# The same on a pill (the report's tiles).
function New-QacStatusChip([string]$Kind) { return New-QacPill (Get-QacStatusWord $Kind) $Kind }

# The title of a report item, beside its dot. A screen reader does not see the dot, so it is told the
# status with the title: "To fix: Firewall is off".
function Set-QacStatusName($Text, [string]$Status) {
    [Windows.Automation.AutomationProperties]::SetName($Text, ((Get-QacStatusWord (Get-QacDotKind $Status)) + ': ' + $Text.Text))
}

# A card's soft shadow, drawn by a plain plate behind it (an effect on the card itself would blur
# its text): the card inside a grid, over the plate.
function New-QacShadowed($Card) {
    $g = New-Object Windows.Controls.Grid
    $s = New-Object Windows.Controls.Border
    $s.Background = Get-Brush '#FFFFFF'
    $s.CornerRadius = $Card.CornerRadius
    $fx = New-Object Windows.Media.Effects.DropShadowEffect
    $fx.Color = [Windows.Media.Color]::FromRgb(0x10, 0x18, 0x28); $fx.BlurRadius = 28; $fx.ShadowDepth = 6; $fx.Direction = 270; $fx.Opacity = 0.07
    $s.Effect = $fx
    $s.IsHitTestVisible = $false
    [void]$g.Children.Add($s)
    [void]$g.Children.Add($Card)
    return $g
}

# A report status (pass, warn, fail, info, unknown) as a dot kind.
function Get-QacDotKind([string]$Status) {
    switch ($Status) { 'pass' { return 'good' } 'warn' { return 'attention' } 'fail' { return 'problem' } 'info' { return 'info' } }
    return 'pending'
}

# A button in the window's look (Primary: teal; else white with an edge), with an optional
# line icon before its words. Its click is up to the caller.
function New-QacLookButton([string]$Text, [bool]$Primary, [string]$Icon = '') {
    $b = New-Object Windows.Controls.Button
    $st = Get-QacLookStyle $(if ($Primary) { 'Primary' } else { 'Secondary' })
    if ($st) { $b.Style = $st }
    if ($Icon) {
        $sp = New-Object Windows.Controls.StackPanel
        $sp.Orientation = 'Horizontal'
        $ic = New-QacIcon $Icon 18 $(if ($Primary) { '#FFFFFF' } else { '#101828' })
        $ic.Margin = '0,0,8,0'; $ic.VerticalAlignment = 'Center'
        [void]$sp.Children.Add($ic)
        $t = New-Object Windows.Controls.TextBlock
        $t.Text = $Text; $t.VerticalAlignment = 'Center'
        if ($Primary) { $t.Foreground = Get-Brush '#FFFFFF' }
        [void]$sp.Children.Add($t)
        $b.Content = $sp
    } else { $b.Content = $Text }
    [Windows.Automation.AutomationProperties]::SetName($b, $Text)
    return $b
}

# A button that asks the app for something (Invoke-QacAction, in QacApp.ps1).
function New-QacButton([string]$Text, [bool]$Primary, [string]$Action, [string]$Arg = '', [string]$Icon = '') {
    $b = New-QacLookButton $Text $Primary $Icon
    $b.Tag = @{ action = $Action; arg = $Arg }
    [Windows.Automation.AutomationProperties]::SetAutomationId($b, ('Btn-' + $Action))
    $b.Margin = '0,0,12,0'
    $b.Add_Click({ param($s, $e) Invoke-QacAction $s.Tag.action $s.Tag.arg })
    return $b
}

# The "What to do" box: paper background, the label in bold green, then the text. To change the
# text later: $box.Tag.text.Text (the label: $box.Tag.label.Text).
function New-QacWhatToDo([string]$Text, [string]$Label = 'What to do:') {
    $b = New-Object Windows.Controls.Border
    $b.Background = Get-Brush '#F7F8FA'
    $b.CornerRadius = 10
    $b.Padding = '16,12,16,13'
    $t = New-Object Windows.Controls.TextBlock
    $t.TextWrapping = 'Wrap'
    $t.FontSize = 15
    $r1 = New-Object Windows.Documents.Run(($Label + ' '))
    $r1.FontWeight = 'Bold'; $r1.Foreground = Get-Brush '#0F766E'
    $r2 = New-Object Windows.Documents.Run($Text)
    $r2.Foreground = Get-Brush '#101828'
    $t.Inlines.Add($r1); $t.Inlines.Add($r2)
    $b.Child = $t
    $b.Tag = @{ label = $r1; text = $r2 }
    return $b
}

# The score ring: a soft grey track and over it a teal arc as long as the score, with the number
# and "out of 100" in its middle. Animate: the arc grows and the number counts up when it is shown
# (with motion). Size: the ring's width; Thick: its line.
function Get-QacArcData([double]$Size, [double]$Thick, [double]$Part) {
    $c = $Size / 2; $r = ($Size - $Thick) / 2
    $Part = [Math]::Max([double]0, [Math]::Min([double]0.9999, $Part))   # doubles: Max(0, x) would round x to a whole number
    $a = $Part * 2 * [Math]::PI
    $big = $(if ($Part -gt 0.5) { 1 } else { 0 })
    return [string]::Format([Globalization.CultureInfo]::InvariantCulture, 'M {0},{1} A {2},{2} 0 {3} 1 {4},{5}',
        $c, ($c - $r), $r, $big, ($c + $r * [Math]::Sin($a)), ($c - $r * [Math]::Cos($a)))
}

function New-QacScoreRing($Score, [double]$Size = 168, [double]$Thick = 12, [bool]$Animate = $false) {
    $g = New-Object Windows.Controls.Grid
    $g.Width = $Size; $g.Height = $Size
    $g.HorizontalAlignment = 'Center'
    $track = New-Object Windows.Shapes.Ellipse
    $track.Stroke = Get-Brush '#EAECF0'; $track.StrokeThickness = $Thick
    [void]$g.Children.Add($track)
    $n = 0
    if ("$Score" -match '^\d+$') { $n = [double]$Score }
    $arc = New-Object Windows.Shapes.Path
    $arc.Stroke = Get-Brush '#0F766E'; $arc.StrokeThickness = $Thick
    $arc.StrokeStartLineCap = 'Round'; $arc.StrokeEndLineCap = 'Round'
    $arc.Data = [Windows.Media.Geometry]::Parse((Get-QacArcData $Size $Thick ($n / 100)))
    [void]$g.Children.Add($arc)
    $sp = New-Object Windows.Controls.StackPanel
    $sp.HorizontalAlignment = 'Center'; $sp.VerticalAlignment = 'Center'
    $num = New-QacSignText ([string]$Score) ([Math]::Round($Size * 0.32)) '#101828'
    $num.HorizontalAlignment = 'Center'; $num.TextWrapping = 'NoWrap'
    $num.LineHeight = [Math]::Round($Size * 0.36); $num.LineStackingStrategy = 'BlockLineHeight'
    [void]$sp.Children.Add($num)
    $of = New-Text 'out of 100' ([Math]::Max(11, [Math]::Round($Size * 0.08))) '#667085'
    $of.HorizontalAlignment = 'Center'
    [void]$sp.Children.Add($of)
    [void]$g.Children.Add($sp)
    [Windows.Automation.AutomationProperties]::SetName($g, ('Score ' + $Score + ' out of 100'))
    $g.Tag = @{ number = $num; arc = $arc }
    if ($Animate -and $n -gt 0 -and (Test-QacMotion)) {
        $st = @{ big = $num; arc = $arc; score = $n; size = $Size; thick = $Thick; make = ${function:Get-QacArcData} }
        Start-QacTween 900 { param($p, $st) $st.big.Text = [string][int][Math]::Round($st.score * $p); $st.arc.Data = [Windows.Media.Geometry]::Parse((& $st.make $st.size $st.thick ($st.score * $p / 100))) } $st 150 $g
    }
    return $g
}

# The pages that show the score call it by this name: the ring at its full size.
function New-QacScoreSign($Score, [bool]$Animate = $false) { return New-QacScoreRing $Score 168 12 $Animate }

# A small score (before and after, History): the number on a soft grey plate, with an optional
# label above it (BEFORE, NOW). Faded: the number in grey (an older score).
function New-QacSmallSign($Text, [double]$Width = 54, [double]$NumSize = 24, [bool]$Faded = $false, [string]$Label = '', [double]$LabelSize = 9) {
    $plate = New-Object Windows.Controls.Border
    $plate.Background = Get-Brush '#F2F4F7'
    $plate.CornerRadius = [Math]::Round($NumSize / 2.2)
    $plate.MinWidth = $Width
    $plate.Padding = $(if ($Label) { '10,6,10,7' } else { '10,5,10,6' })
    $plate.HorizontalAlignment = 'Center'; $plate.VerticalAlignment = 'Center'
    $ink = $(if ($Faded) { '#667085' } else { '#101828' })
    $sp = New-Object Windows.Controls.StackPanel
    if ($Label) { $l = New-Text $Label ([Math]::Max(10, $LabelSize)) '#667085' 'SemiBold'; $l.HorizontalAlignment = 'Center'; [void]$sp.Children.Add($l) }
    $n = New-QacSignText ([string]$Text) $NumSize $ink
    $n.HorizontalAlignment = 'Center'; $n.TextWrapping = 'NoWrap'
    [void]$sp.Children.Add($n)
    $plate.Child = $sp
    return $plate
}

# A card that darkens its edge while the pointer is over it.
function Add-QacHover($Card, [string]$Edge = '#D0D5DD') {
    $Card.Tag = @{ edge = $Card.BorderBrush; hover = (Get-Brush $Edge) }
    $Card.Add_MouseEnter({ param($s, $e) if ($s.Tag -is [hashtable] -and $s.Tag.hover) { $s.BorderBrush = $s.Tag.hover } })
    $Card.Add_MouseLeave({ param($s, $e) if ($s.Tag -is [hashtable] -and $s.Tag.edge) { $s.BorderBrush = $s.Tag.edge } })
}

function New-QacWrapText([string]$Text, [double]$Size, [string]$Color, [string]$Weight = 'Normal') {
    $t = New-Text $Text $Size $Color $Weight
    $t.TextWrapping = 'Wrap'
    return $t
}

function ConvertTo-QacLocal([string]$Iso) {
    try { return [datetime]::Parse($Iso, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind).ToLocalTime() } catch { return $null }
}

# "Tuesday, December 15, 2026 at 12:54 PM"
function Format-QacLong([string]$Iso) {
    $d = ConvertTo-QacLocal $Iso
    if (-not $d) { return '' }
    $c = [Globalization.CultureInfo]::GetCultureInfo('en-US')
    return $d.ToString('dddd, MMMM d, yyyy', $c) + ' at ' + $d.ToString('h:mm tt', $c)
}

function Format-QacShort([string]$Iso) {
    $d = ConvertTo-QacLocal $Iso
    if (-not $d) { return '' }
    $c = [Globalization.CultureInfo]::GetCultureInfo('en-US')
    return $d.ToString('MMM d, yyyy', $c) + ', ' + $d.ToString('h:mm tt', $c)
}

function Format-QacInv([double]$N) { return $N.ToString('0.###', [Globalization.CultureInfo]::InvariantCulture) }

# ------------------------------------------------------------- small parts --

$script:QacMid = ' ' + [char]0x00B7 + ' '
$script:QacEn = [Globalization.CultureInfo]::GetCultureInfo('en-US')

# "December 12, 2026" (Short: "December 12" in this year), as the report's own words write a date.
function Format-QacDay($D, [bool]$Short = $false) {
    if (-not $D) { return '' }
    $d = [datetime]$D
    if ($Short -and $d.Year -eq (Get-Date).Year) { return $d.ToString('MMMM d', [Globalization.CultureInfo]::InvariantCulture) }
    return $d.ToString('MMMM d, yyyy', [Globalization.CultureInfo]::InvariantCulture)
}

# "Today, 3:42 PM", "Yesterday, 9:05 AM" or "December 12, 2026, 10:04 AM".
function Format-QacWhen([string]$Iso) {
    $d = ConvertTo-QacLocal $Iso
    if (-not $d) { return '' }
    $t = $d.ToString('h:mm tt', $script:QacEn)
    $days = ((Get-Date).Date - $d.Date).Days
    if ($days -eq 0) { return 'Today, ' + $t }
    if ($days -eq 1) { return 'Yesterday, ' + $t }
    return (Format-QacDay $d) + ', ' + $t
}

# "Last checked today, at 3:42 PM" or "Last checked 3 days ago, on December 12, 2026".
function Format-QacLastChecked([string]$Iso) {
    $d = ConvertTo-QacLocal $Iso
    if (-not $d) { return '' }
    $days = ((Get-Date).Date - $d.Date).Days
    if ($days -le 0) { return 'Last checked today, at ' + $d.ToString('h:mm tt', $script:QacEn) }
    if ($days -ge 60) { return 'Last checked on ' + (Format-QacDay $d) }
    return 'Last checked ' + (Format-QacAgo $d) + ', on ' + (Format-QacDay $d)
}

# "Checked on December 12, 2026 at 3:42 PM": a past check, opened from History.
function Format-QacCheckedOn([string]$Iso) {
    $d = ConvertTo-QacLocal $Iso
    if (-not $d) { return '' }
    return 'Checked on ' + (Format-QacDay $d) + ' at ' + $d.ToString('h:mm tt', $script:QacEn)
}

# True when one text is the other, or the start of it (a shortened copy), so it is drawn only once.
function Test-QacOverlap([string]$A, [string]$B) {
    $x = ($A.ToLowerInvariant() -replace '[\s.\u2026]+$', '').Trim()
    $y = ($B.ToLowerInvariant() -replace '[\s.\u2026]+$', '').Trim()
    if (-not $x -or -not $y) { return $false }
    if ($x -eq $y) { return $true }
    if ($x.Length -lt 8 -or $y.Length -lt 8) { return $false }
    return ($x.StartsWith($y) -or $y.StartsWith($x) -or $x.Contains($y) -or $y.Contains($x))
}

# True when Detail adds nothing to Title: the same words, or words the heading already has in it
# (whole, or as its last word: "Off" in "Firewall is off"). A detail with more in it is kept.
function Test-QacInTitle([string]$Title, [string]$Detail) {
    $t = ($Title.ToLowerInvariant() -replace '[\s.\u2026]+$', '').Trim()
    $d = ($Detail.ToLowerInvariant() -replace '[\s.\u2026]+$', '').Trim()
    if (-not $t -or -not $d) { return $false }
    if ($t -eq $d -or $t.EndsWith(' ' + $d)) { return $true }
    return ($d.Length -ge 8 -and $t.Contains($d))
}

# The detail and the explanation of a report item, with a repeated line left out: a detail that
# only says the heading again ("No backup found" under "No backup found", "Off" under "Firewall is
# off"), or a detail and an explanation that say the same.
function Get-QacTexts($Item) {
    $d = "$($Item.detail)".Trim(); $e = "$($Item.explain)".Trim()
    if ($d -and (Test-QacInTitle "$($Item.title)" $d)) { $d = '' }
    if ($d -and $e -and (Test-QacOverlap $d $e)) { if ($d.Length -ge $e.Length) { $e = '' } else { $d = '' } }
    return @{ detail = $d; explain = $e }
}

# When a card that is being added to Panel comes in (the page's cards come in one after another,
# see Invoke-QacStagger), so what is inside it can move in step.
function Get-QacStaggerDelay($Panel) { return ([Math]::Min($Panel.Children.Count, 10) * 35) }

# A note box: a tinted card with a glyph and some words.
function New-QacNote([string]$Glyph, [string]$Fill, [string]$Edge, [string]$Ink, [string]$Title, [string]$Text) {
    $b = New-Object Windows.Controls.Border
    $b.Background = Get-Brush $Fill; $b.BorderBrush = Get-Brush $Edge; $b.BorderThickness = 1; $b.CornerRadius = 12; $b.Padding = '18,14'
    $g = New-Object Windows.Controls.Grid
    $c0 = New-Object Windows.Controls.ColumnDefinition; $c0.Width = 'Auto'
    $c1 = New-Object Windows.Controls.ColumnDefinition; $c1.Width = '*'
    $g.ColumnDefinitions.Add($c0); $g.ColumnDefinitions.Add($c1)
    $gl = New-Glyph $Glyph 18 $Ink
    $gl.Margin = '0,1,14,0'; $gl.VerticalAlignment = 'Top'
    [void]$g.Children.Add($gl)
    $sp = New-Object Windows.Controls.StackPanel
    [Windows.Controls.Grid]::SetColumn($sp, 1)
    if ($Title) { [void]$sp.Children.Add((New-QacWrapText $Title 14 $Ink 'SemiBold')) }
    if ($Text) { $t = New-QacWrapText $Text 13.5 $Ink; if ($Title) { $t.Margin = '0,3,0,0' }; [void]$sp.Children.Add($t) }
    [void]$g.Children.Add($sp)
    $b.Child = $g
    return $b
}

# Grid columns from widths ('Auto', '*', '16', ...).
function Add-QacColumns($Grid, [string[]]$Widths) {
    foreach ($w in $Widths) { $cd = New-Object Windows.Controls.ColumnDefinition; $cd.Width = $w; $Grid.ColumnDefinitions.Add($cd) }
}

# Small screens (docs\DESIGN.md "Small screens"): items side by side while each still gets MinItem
# wide, else fewer to a row. Counts: how many to a row, from the most (4, 2, 1 for four tiles, so
# never three and one). Laid out again whenever its width changes.
function New-QacFlowGrid($Items, [int[]]$Counts, [double]$MinItem, [double]$Gap = 16) {
    $g = New-Object Windows.Controls.Grid
    $g.Tag = @{ counts = $Counts; min = $MinItem; gap = $Gap; n = 0 }
    foreach ($it in @($Items)) { [void]$g.Children.Add($it) }
    Set-QacFlowColumns $g $Counts[0]
    $g.Add_SizeChanged({ param($s, $e) if ($e.WidthChanged) { Update-QacFlowGrid $s } })
    return $g
}

function Get-QacFlowCount([double]$Width, [int[]]$Counts, [double]$MinItem, [double]$Gap) {
    foreach ($c in $Counts) { if ((($Width - $Gap * ($c - 1)) / $c) -ge $MinItem) { return $c } }
    return $Counts[-1]
}

function Update-QacFlowGrid($Grid) {
    $t = $Grid.Tag
    if ($Grid.ActualWidth -le 0) { return }
    Set-QacFlowColumns $Grid (Get-QacFlowCount $Grid.ActualWidth $t.counts $t.min $t.gap)
}

function Set-QacFlowColumns($Grid, [int]$N) {
    $t = $Grid.Tag
    if ($t.n -eq $N) { return }
    $t.n = $N
    $Grid.ColumnDefinitions.Clear(); $Grid.RowDefinitions.Clear()
    for ($i = 0; $i -lt $N; $i++) {
        if ($i) { $cd = New-Object Windows.Controls.ColumnDefinition; $cd.Width = "$($t.gap)"; $Grid.ColumnDefinitions.Add($cd) }
        $cd = New-Object Windows.Controls.ColumnDefinition; $cd.Width = '*'; $Grid.ColumnDefinitions.Add($cd)
    }
    $kids = @($Grid.Children)
    $rows = [int][Math]::Ceiling($kids.Count / $N)
    for ($r = 0; $r -lt $rows; $r++) {
        if ($r) { $rd = New-Object Windows.Controls.RowDefinition; $rd.Height = "$($t.gap)"; $Grid.RowDefinitions.Add($rd) }
        $rd = New-Object Windows.Controls.RowDefinition; $rd.Height = 'Auto'; $Grid.RowDefinitions.Add($rd)
    }
    for ($i = 0; $i -lt $kids.Count; $i++) {
        [Windows.Controls.Grid]::SetRow($kids[$i], [int]([Math]::Floor($i / $N) * 2))
        [Windows.Controls.Grid]::SetColumn($kids[$i], [int](($i % $N) * 2))
    }
}

# Two things on one line, the first at the left and the second at the right (a Grid with columns
# * and Auto), or the second under the first when the line is too narrow for both.
function Set-QacWrapRow($Grid) {
    if (-not $Grid) { return }
    if ($Grid.RowDefinitions.Count -lt 2) { foreach ($i in 0..1) { $rd = New-Object Windows.Controls.RowDefinition; $rd.Height = 'Auto'; $Grid.RowDefinitions.Add($rd) } }
    $Grid.Add_SizeChanged({ param($s, $e) if ($e.WidthChanged) { Update-QacWrapRow $s } })
}

function Update-QacWrapRow($Grid) {
    if ($Grid.Children.Count -lt 2 -or $Grid.ActualWidth -le 0) { return }
    $a = $Grid.Children[0]; $b = $Grid.Children[1]
    $inf = New-Object Windows.Size([double]::PositiveInfinity, [double]::PositiveInfinity)
    $a.Measure($inf); $b.Measure($inf)
    $need = $a.DesiredSize.Width + $b.DesiredSize.Width + 16
    $a.InvalidateMeasure(); $b.InvalidateMeasure()
    if ($need -le $Grid.ActualWidth) { [Windows.Controls.Grid]::SetRow($b, 0); [Windows.Controls.Grid]::SetColumn($b, 1); $b.Margin = '16,0,0,0' }
    else { [Windows.Controls.Grid]::SetRow($b, 1); [Windows.Controls.Grid]::SetColumn($b, 0); $b.Margin = '0,8,0,0' }
}

# A card whose rows (hover colours) keep to its round corners.
function Set-QacRoundClip($Card) {
    $Card.Add_SizeChanged({
        param($s, $e)
        if (-not $s.Child) { return }
        $r = [Math]::Max(0, $s.CornerRadius.TopLeft - 1)
        $rect = New-Object Windows.Rect(0, 0, [Math]::Max(0, $s.ActualWidth - 2), [Math]::Max(0, $s.ActualHeight - 2))
        $s.Child.Clip = New-Object Windows.Media.RectangleGeometry($rect, $r, $r)
    })
}

# A row button in a list card (History, the full report): the window's Plain style, or plain looks
# when there is no window (tests).
function New-QacRowButton([bool]$First, [double]$MinHeight = 68) {
    $b = New-Object Windows.Controls.Button
    $st = Get-QacLookStyle 'Plain'
    if ($st) { $b.Style = $st } else { $b.HorizontalContentAlignment = 'Stretch' }
    $b.Background = Get-Brush '#FFFFFF'
    $b.BorderBrush = Get-Brush '#EAECF0'
    $b.BorderThickness = $(if ($First) { '0' } else { '0,1,0,0' })
    $b.Padding = '22,14,22,14'
    $b.MinHeight = $MinHeight
    return $b
}

# A report item by its id, and the worst of some items (fail, then warn, then pass; $null when
# none of them is known).
function Get-QacItem($Model, [string]$Id) {
    foreach ($s in @($Model.sections)) { foreach ($i in @($s.items)) { if ($i -and "$($i.id)" -eq $Id) { return $i } } }
    return $null
}
function Get-QacWorst($Items) {
    $rank = @{ fail = 3; warn = 2; pass = 1 }
    $w = $null; $r = 0
    foreach ($i in @($Items)) {
        if (-not $i) { continue }
        $k = $rank["$($i.status)"]
        if ($k -and $k -gt $r) { $r = $k; $w = $i }
    }
    return $w
}
# For the "at a glance" tiles: the worst of the items, but when none of them is a problem and one
# could not be read, that one (status 'unknown'), so a tile never says "on" for what was not checked.
function Get-QacGlanceWorst($Items) {
    $w = Get-QacWorst $Items
    if ($w -and "$($w.status)" -ne 'pass') { return $w }
    foreach ($i in @($Items)) { if ($i -and "$($i.status)" -eq 'unknown') { return $i } }
    return $w
}
# What such a tile says then: nothing in it could be checked, or not all of it.
function Get-QacUnreadText($Items) {
    foreach ($i in @($Items)) { if ($i -and "$($i.status)" -eq 'pass') { return 'Could not check everything' } }
    return 'Could not be checked'
}

# The Programs tile's words when nothing there needs a look, as the report's Program updates says
# it: "All up to date" only when that is what it says ("No updates found" when some programs could
# not be checked, "No other programs to update" when the others are named by other items, nothing
# to do when updates are left as they are by choice).
function Get-QacProgramsGood($Au) {
    $d = "$($Au.detail)".Trim()
    if (-not $Au -or "$($Au.status)" -ne 'pass' -or -not $d) { return 'All up to date' }
    if ($d -like 'Nothing to do (left as they are*') { return 'Nothing to do (some left as they are, by choice)' }
    if ($d -match '^(All up to date|No updates found|No other programs to update)') { return $Matches[1] }
    return 'All up to date'
}

# A tile's items: a whole part of the report (as the list below shows it), plus these checks by id
# wherever they are. A tile then never says "Good" while the list has a problem in its part.
function Get-QacTileItems($Model, [string]$Key, [string[]]$Ids) {
    $out = New-Object System.Collections.ArrayList
    foreach ($s in @($Model.sections)) { if ("$($s.key)" -eq $Key) { foreach ($i in @($s.items)) { if ($i) { [void]$out.Add($i) } } } }
    foreach ($id in @($Ids)) {
        if (@($out | Where-Object { "$($_.id)" -eq $id }).Count -gt 0) { continue }
        $i = Get-QacItem $Model $id
        if ($i) { [void]$out.Add($i) }
    }
    return ,$out.ToArray()
}
function Get-QacBadItems($Items) { return ,@(@($Items) | Where-Object { $_ -and ("$($_.status)" -eq 'warn' -or "$($_.status)" -eq 'fail') }) }
# A problem in a tile's own words: its heading ("Firewall is off"), or for waiting updates how many
# ("3 updates waiting"). Never a vaguer word than the chip beside it.
function Get-QacTileWords($Item) {
    if ("$($Item.id)" -eq 'updates-pending' -and "$($Item.detail)".Trim()) { return "$($Item.detail)".Trim() }
    $t = "$($Item.title)".Trim()
    if ($t) { return $t }
    if ("$($Item.status)" -eq 'fail') { return 'Something to fix' }
    return 'Needs a look'
}
# The other problems in a tile, so none hides behind the one it names: "Also: 3 updates waiting",
# "Also: Firewall is off and 2 more". Waiting updates come first.
function Get-QacAlsoText($Bad, $Shown) {
    $rest = @(@($Bad) | Where-Object { $_ -and "$($_.id)" -ne "$($Shown.id)" })
    $rest = @(@($rest | Where-Object { "$($_.id)" -eq 'updates-pending' }) + @($rest | Where-Object { "$($_.id)" -ne 'updates-pending' }))
    if ($rest.Count -eq 0) { return '' }
    $first = Get-QacTileWords $rest[0]
    if ($rest.Count -eq 1) { return 'Also: ' + $first }
    return 'Also: ' + $first + ' and ' + ($rest.Count - 1) + ' more'
}
# "a", "a and b", "a, b and c".
function Join-QacList($Words) {
    $w = @(@($Words) | Where-Object { $_ } | ForEach-Object { "$_" })
    if ($w.Count -le 1) { return ($w -join '') }
    return ($w[0..($w.Count - 2)] -join ', ') + ' and ' + $w[$w.Count - 1]
}
# The sentence under the headline (as the Mac app says it): how many things the list below shows,
# then what holds the score back.
function Get-QacHeroSentence([int]$Count, $Held) {
    $held = @(@($Held) | Where-Object { $_ } | ForEach-Object { "$_" })
    $s = $(if ($Count -le 0) { 'Nothing needs your attention. Everything that was checked looks fine.' } elseif ($Count -eq 1) { '1 thing needs your attention.' } else { "$Count things need your attention." })
    if ($held.Count -gt 0) { $s += ' The score is held back most by this: ' + (Join-QacList $held) + '.' }
    return $s
}
# A flagged program's name and version, the version left out when the name has it already ("Driver
# Booster 9", "WinRAR 6.02 (64-bit)"). The screen and the saved report say the same.
function Get-QacProgramName($P) {
    $n = "$($P.name)"; $v = "$($P.version)".Trim()
    if (-not $v -or $n -match ('(^|[^\d.])' + [regex]::Escape($v.Split('.')[0]) + '(?!\d)')) { return $n }
    return $n + ' ' + $v
}
# Its advice for the verdict, then why, as whole sentences (the report's reasons are phrases: "slows
# the computer down").
function Get-QacProgramWhy($P) {
    $say = @{ remove = 'Consider removing it.'; ask = 'Check that you want it.'; update = 'Update it.' }
    $why = "$($P.why)".Trim()
    if ($why) {
        $why = $why.Substring(0, 1).ToUpperInvariant() + $why.Substring(1)
        if ($why -notmatch '[.!?]$') { $why += '.' }
    }
    return ($say["$($P.verdict)"] + ' ' + $why).Trim()
}
# The report's check "System still gets security fixes", for the Updates page's Windows 11 card:
# 'no', 'esu|<until>', 'ending|<date>', 'yes', or '' when it is not known (no check yet).
function Get-QacWindowsSupport($Model) {
    if (-not $Model) { return '' }
    $it = Get-QacItem $Model 'os-support'
    if (-not $it) { return '' }
    $d = "$($it.detail)"
    switch ("$($it.status)") {
        'fail' { return 'no' }
        'pass' { return 'yes' }
        'warn' {
            # The kind of problem is the report's variant ('esu'); the date is read from its detail.
            if ("$($it.variant)" -eq 'esu' -or $d -match 'extended updates until') {
                if ($d -match 'extended updates until (.+?)\s*$') { return 'esu|' + $Matches[1] }
                return 'esu'
            }
            if ($d -match 'support ends (.+?)\s*$') { return 'ending|' + $Matches[1] }
            return 'ending'
        }
    }
    return ''
}
# The report's Windows 11 verdict (its check "Newest system this computer can run" on Windows 10),
# for the Updates page's Windows 11 card: 'yes', 'fixable|<what to change>', 'no|<why not>',
# 'unknown', or '' when the report has no such verdict (no check yet, or not Windows 10).
function Get-QacWindows11($Model) {
    if (-not $Model) { return '' }
    $it = Get-QacItem $Model 'os-latest'
    if (-not $it) { return '' }
    $d = "$($it.detail)".Trim()
    if ($d -like 'Windows 11 upgrade available*') { return 'yes' }
    if ("$($it.variant)" -eq 'fixable') {
        if ($d -match 'after a settings change: (.+)$') { return 'fixable|' + $Matches[1] }
        return 'fixable|running in legacy BIOS mode (UEFI with Secure Boot needed)'
    }
    if ($d -match '^Windows 11 not (supported|possible yet): (.+)$') { return 'no|' + $Matches[2] }
    if ($d -like 'Windows 11 support unclear*') { return 'unknown' }
    return ''
}
# Home's step 2: how the updates stood at the last check, in the report's terms. A browser that can
# no longer be updated is not an update waiting; a waiting restart, old software an update fixes or
# a newer Windows the report says to install is never "nothing". Never "nothing" when a part of it
# could not be checked or was not looked for, nor as if all were well when Windows gets no fixes.
function Get-QacUpdatesStep($Model) {
    $bad = { param($i) $i -and ("$($i.status)" -eq 'warn' -or "$($i.status)" -eq 'fail') }
    $waiting = $false; $unknown = $false
    foreach ($id in 'updates-pending', 'app-updates') {
        $it = Get-QacItem $Model $id
        if (& $bad $it) { $waiting = $true } elseif ($it -and "$($it.status)" -eq 'unknown') { $unknown = $true }
    }
    # The report's kind of problem (variant) decides: a browser 'frozen' has no update to wait for;
    # old software 'update' (or 'mixed': some an update fixes) does.
    $br = Get-QacItem $Model 'browsers'
    if (& $bad $br) { if ("$($br.variant)" -ne 'frozen') { $waiting = $true } }
    elseif ($br -and "$($br.status)" -eq 'unknown') { $unknown = $true }
    $old = Get-QacItem $Model 'old-software'
    if ((& $bad $old) -and ("$($old.variant)" -eq 'update' -or "$($old.variant)" -eq 'mixed')) { $waiting = $true }
    # A newer Windows the report says to install ("Windows 11 upgrade available", a newer version
    # on one that no longer gets fixes) is an update waiting too.
    if (& $bad (Get-QacItem $Model 'os-latest')) { $waiting = $true }
    # Program updates not looked for (no Program updates in the report: winget was missing).
    if (-not (Get-QacItem $Model 'app-updates')) { $unknown = $true }
    $restart = & $bad (Get-QacItem $Model 'reboot')
    if ($waiting) { return 'Updates were waiting at the last check' }
    if ($restart) { return 'A restart was waiting at the last check' }
    if ($unknown) { return 'Some updates could not be checked last time' }
    # Nothing to install, but never "nothing" as if all were well beside "no longer gets security fixes".
    $sup = Get-QacItem $Model 'os-support'
    if ($sup -and "$($sup.status)" -eq 'fail') { return 'Nothing was waiting, but this Windows no longer gets security fixes' }
    return 'Nothing was waiting at the last check'
}

# ------------------------------------------------------------------ report --

# The top card: the score sign and grade, which computer, the headline, what holds the score down,
# when it was checked and (on Overview) Update now and Check again.
# The word beside a grade: A Great, B Good, C Fair, D or F Needs work ('' for no grade).
function Get-QacGradeWord([string]$Grade) {
    $w = @{ A = 'Great'; B = 'Good'; C = 'Fair'; D = 'Needs work'; F = 'Needs work' }[$Grade]
    if ($w) { return $w }
    return ''
}

# "How the score works" (the small button under the score), in the app's own box. The engine's score
# is what it says: QacScore in QacEngine.ps1.
$script:QacScoreWords = @(
    'The score is Guard & Guide''s own. It does not come from Microsoft.',
    'Everything that could be checked counts: good counts in full, needs a look counts half, and to fix counts nothing. Security updates, virus protection and a healthy drive count most, and a serious problem with one of them keeps the score low until it is fixed. Optional steps, and things that are only good to know, never count.',
    'A: 90 to 100. B: 80 to 89. C: 65 to 79. D: 50 to 64. F: below 50.')

function New-QacPrintButton([bool]$After) {
    $title = if ($After) { 'Save update results (PDF)' } else { 'Save health report (PDF)' }
    $b = New-QacButton $title $false 'printReport'
    $b.ToolTip = 'Save a copy in Downloads or another folder, then open it for printing.'
    [Windows.Automation.AutomationProperties]::SetHelpText($b, $b.ToolTip)
    return $b
}

function Add-QacHero($Panel, $Model, [bool]$Buttons, [bool]$Next = $false) {
    $card = New-QacCard '32,28,32,28'
    $card.CornerRadius = 20
    $g = New-Object Windows.Controls.Grid
    Add-QacColumns $g @('Auto', '*')
    $left = New-Object Windows.Controls.StackPanel
    $left.VerticalAlignment = 'Center'
    [void]$left.Children.Add((New-QacScoreSign $Model.score $true))
    # The word beside the grade follows the grade (as the condition and its headline do).
    $word = Get-QacGradeWord "$($Model.grade)"
    $kind = @{ A = 'good'; B = 'good'; C = 'attention'; D = 'problem'; F = 'problem' }["$($Model.grade)"]
    if (-not $kind) { $kind = 'neutral' }
    $gt = 'Grade ' + $Model.grade
    if ($word) { $gt += $script:QacMid + $word }
    $pill = New-QacPill $gt $kind
    $pill.HorizontalAlignment = 'Center'; $pill.Margin = '0,12,0,0'
    [void]$left.Children.Add($pill)
    $how = New-QacButton 'How the score works' $false 'score'
    $st = Get-QacLookStyle 'LinkButton'
    if ($st) { $how.Style = $st }
    $how.Content = New-Text 'How the score works' 13 '#0F766E' 'SemiBold'
    $how.HorizontalAlignment = 'Center'; $how.Margin = '0,4,0,0'
    [void]$left.Children.Add($how)
    [void]$g.Children.Add($left)
    $sp = New-Object Windows.Controls.StackPanel
    $sp.Margin = '32,0,0,0'; $sp.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($sp, 1)
    $who = ''
    if ($Model.computer -and $Model.computer.name) { $who = "$($Model.computer.name)" }
    if ($Model.computer -and $Model.computer.os) { if ($who) { $who += $script:QacMid }; $who += "$($Model.computer.os)" }
    if ($who) { [void]$sp.Children.Add((New-QacWrapText $who 14 '#475467')) }
    $h = New-QacSignText "$($Model.headline)" 32 '#101828'
    $h.Margin = '0,8,0,0'
    [void]$sp.Children.Add($h)
    # How many things the list below shows (the same count), then what holds the score back.
    $ht = New-QacWrapText (Get-QacHeroSentence (@($Model.attention | Where-Object { $_ }).Count) $Model.heldDownBy) 17 '#344054'
    $ht.Margin = '0,10,0,0'
    [void]$sp.Children.Add($ht)
    $when = $(if ($Buttons) { Format-QacLastChecked "$($Model.lastChecked)" } else { Format-QacCheckedOn "$($Model.lastChecked)" })
    if ($when) { $w = New-QacWrapText $when 13 '#667085'; $w.Margin = '0,10,0,0'; [void]$sp.Children.Add($w) }
    if ($Buttons) {
        $row = New-Object Windows.Controls.WrapPanel
        [void]$row.Children.Add((New-QacButton 'Update now' $true 'update' '' 'updates'))
        [void]$row.Children.Add((New-QacButton 'Check again' $false 'check'))
        if (!$Next) { [void]$row.Children.Add((New-QacPrintButton ([bool]$Model.changes.afterUpdate))) }
        # (8 px under each, so there is a gap when they do not fit side by side.)
        foreach ($b in $row.Children) { $b.Margin = '0,0,12,8' }
        $row.Margin = '0,20,0,-8'
        [void]$sp.Children.Add($row)
    }
    [void]$g.Children.Add($sp)
    $card.Child = $g
    [void]$Panel.Children.Add((New-QacShadowed $card))
}

# One "at a glance" tile: an icon, its status in words, what it is and how it is (Unread: when something
# in it could not be checked and nothing else is wrong; More: the other problems in it, under a problem).
function New-QacGlance([string]$Icon, [string]$Tile, [string]$Label, $Worst, [string]$Good, [string]$Bad, [string]$Unread = 'Could not check everything', [string]$More = '') {
    $card = New-QacCard '18,18,18,18'
    $sp = New-Object Windows.Controls.StackPanel
    $top = New-Object Windows.Controls.Grid
    Add-QacColumns $top @('*', 'Auto')
    $dot = 'pending'; $value = 'Not known yet'
    if ($Worst) {
        if ("$($Worst.status)" -eq 'pass') { $dot = 'good'; $value = $Good }
        elseif ("$($Worst.status)" -eq 'unknown') { $Tile = 'grey'; $value = $Unread }
        else { $dot = Get-QacDotKind "$($Worst.status)"; $value = $Bad }
    } else { $Tile = 'grey' }
    if ($dot -ne 'attention' -and $dot -ne 'problem') { $More = '' }
    $t = New-QacTile $Icon $Tile 40
    $t.HorizontalAlignment = 'Left'
    [void]$top.Children.Add($t)
    $d = New-QacStatusChip $dot
    $d.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($d, 1)
    [void]$top.Children.Add($d)
    [void]$sp.Children.Add($top)
    $l = New-QacWrapText $Label 13 '#667085'
    $l.Margin = '0,14,0,0'
    [void]$sp.Children.Add($l)
    $v = New-QacWrapText $value 16 '#101828' 'SemiBold'
    $v.Margin = '0,3,0,0'
    [void]$sp.Children.Add($v)
    if ($More) { $mo = New-QacWrapText $More 13 '#475467'; $mo.Margin = '0,4,0,0'; [void]$sp.Children.Add($mo); $value += '. ' + $More }
    $card.Child = $sp
    [Windows.Automation.AutomationProperties]::SetName($card, ($Label + ': ' + $value))
    return $card
}

# At a glance: Windows updates, programs, protection and storage, from the report's items. Each
# tile takes in its whole part of the report, so it never says "Good" while the list below has a
# problem there; under a problem it names it (the chip's one word and the words agree), and any
# other problem in it is named too ("Also: 3 updates waiting").
function Add-QacGlance($Panel, $Model) {
    $tiles = New-Object System.Collections.ArrayList
    $isBad = { param($i) $i -and ("$($i.status)" -eq 'warn' -or "$($i.status)" -eq 'fail') }
    # Windows updates: the whole "system" part (support, updates, restart, version, activation).
    $its = Get-QacTileItems $Model 'system' @('os-support', 'updates-pending', 'updates-recent', 'updates-auto', 'reboot', 'os-latest', 'activation')
    $w = Get-QacGlanceWorst $its
    $bad = ''; $more = ''
    if (& $isBad $w) { $bad = Get-QacTileWords $w; $more = Get-QacAlsoText (Get-QacBadItems $its) $w }
    elseif ($w -and "$($w.status)" -eq 'pass') {
        # A newer version the report names as good to know (this one still gets fixes) is not "Up to date".
        $ol = Get-QacItem $Model 'os-latest'
        if ($ol -and "$($ol.status)" -eq 'info' -and "$($ol.detail)" -match '^(Newer version available|Windows 11 upgrade available)') { $w = $ol; $bad = 'Newer version available' }
    }
    [void]$tiles.Add((New-QacGlance 'monitor' 'green' 'Windows updates' $w 'Up to date' $bad (Get-QacUnreadText $its) $more))
    # Programs: how many things in that part need a look (as the Mac app says it). Program updates
    # that were not looked for (no Program updates in the report: winget was missing) or could not
    # be checked are never "All up to date", nor are updates left as they are by choice.
    $sw = Get-QacTileItems $Model 'software' @()
    $w = Get-QacGlanceWorst $sw
    $n = (Get-QacBadItems $sw).Count
    $bad = $(if ($n -eq 1) { '1 thing to look at' } else { "$n things to look at" })
    $au = Get-QacItem $Model 'app-updates'
    $swUnread = Get-QacUnreadText $sw
    # Programs were read but their updates were not looked for (no winget) or could not be: not "All up to date".
    if ($n -eq 0 -and @($sw).Count -gt 0 -and (-not $au -or "$($au.status)" -eq 'unknown')) { $w = @{ id = 'app-updates'; status = 'unknown' }; $swUnread = 'Updates not checked' }
    elseif ($n -eq 0 -and $w -and "$($w.status)" -eq 'unknown') { $swUnread = 'Some programs not checked' }
    [void]$tiles.Add((New-QacGlance 'apps' 'blue' 'Programs' $w (Get-QacProgramsGood $au) $bad $swUnread))
    # Protection: the whole "security" part. A problem's title is already a whole sentence ("Firewall is off").
    $sec = Get-QacTileItems $Model 'security' @('antivirus', 'firewall')
    $av = Get-QacItem $Model 'antivirus'; $fw = Get-QacItem $Model 'firewall'
    $w = Get-QacGlanceWorst $sec
    $bad = ''; $more = ''
    if (& $isBad $w) { $bad = Get-QacTileWords $w; $more = Get-QacAlsoText (Get-QacBadItems $sec) $w }
    $avOk = ($av -and "$($av.status)" -eq 'pass'); $fwOk = ($fw -and "$($fw.status)" -eq 'pass')
    $good = $(if ($avOk -and $fwOk) { 'Antivirus and firewall on' } else { 'Turned on' })
    $unk = @($sec | Where-Object { "$($_.status)" -eq 'unknown' })
    $unread = 'Could not check everything'
    if (@($sec | Where-Object { "$($_.status)" -eq 'pass' }).Count -eq 0) { $unread = 'Could not be checked' }
    elseif ($unk.Count -eq 1 -and "$($unk[0].id)" -eq 'firewall' -and $avOk) { $unread = 'Antivirus on. The firewall could not be checked' }
    elseif ($unk.Count -eq 1 -and "$($unk[0].id)" -eq 'antivirus' -and $fwOk) { $unread = 'Firewall on. Antivirus could not be checked' }
    elseif ($unk.Count -eq 1 -and "$($unk[0].title)".Trim()) { $unread = 'Not checked: ' + "$($unk[0].title)".Trim() }
    [void]$tiles.Add((New-QacGlance 'shield' 'green' 'Protection' $w $good $bad $unread $more))
    # Storage: "14 GB free of 476 GB", with a bar of how full the drive is. It takes in every storage
    # item (free space, the drive's health, a slow spinning drive): a problem worse than the space is
    # what it says then (a failing drive, as the Mac app does), and any other problem is named too
    # ("Also: Low on disk space"). Health not read keeps the space.
    $space = Get-QacItem $Model 'disk-space'
    $its = @(@($space, (Get-QacItem $Model 'disk-health'), (Get-QacItem $Model 'storage-type')) | Where-Object { $_ })
    $free = $null; $size = $null; $spaceText = ''
    if ($space -and "$($space.detail)" -match '^([\d.,]+) GB free of ([\d.,]+) GB') {
        $spaceText = $Matches[1] + ' GB free of ' + $Matches[2] + ' GB'
        try { $free = [double]::Parse(($Matches[1] -replace ',', ''), [Globalization.CultureInfo]::InvariantCulture); $size = [double]::Parse(($Matches[2] -replace ',', ''), [Globalization.CultureInfo]::InvariantCulture) } catch { $free = $null }
    }
    $rank = @{ fail = 3; warn = 2; pass = 1 }
    $good = $(if ($spaceText) { $spaceText } elseif ($space) { 'Plenty of space' } else { 'Drive is healthy' })
    $unread = Get-QacUnreadText $its
    $more = ''; $bad = ''
    $showBar = $true
    # The worst problem; at the same level the space comes first, then the drive's health.
    $badIts = Get-QacBadItems $its
    $worst = $null
    foreach ($i in $badIts) { if (-not $worst -or [int]$rank["$($i.status)"] -gt [int]$rank["$($worst.status)"]) { $worst = $i } }
    if ($worst) {
        $w = $worst
        if ("$($w.id)" -eq 'disk-space' -and $spaceText) { $bad = $spaceText } else { $bad = Get-QacTileWords $w }
        if ("$($w.id)" -eq 'disk-health') { $showBar = $false }
        $more = Get-QacAlsoText $badIts $w
    } elseif ($space -and "$($space.status)" -eq 'pass') {
        $w = $space
    } else {
        $w = Get-QacGlanceWorst $its
    }
    $st = New-QacGlance 'drive' 'green' 'Storage' $w $good $bad $unread $more
    if ($showBar -and $null -ne $free -and $size -gt 0 -and $free -le $size) {
        $used = [Math]::Max(0.0, [Math]::Min(1.0, 1 - $free / $size))
        $bar = New-Object Windows.Controls.Grid
        $bar.Height = 6; $bar.Margin = '0,10,0,0'
        $a = New-Object Windows.Controls.ColumnDefinition; $a.Width = New-Object Windows.GridLength([Math]::Max(0.001, $used), 'Star')
        $b = New-Object Windows.Controls.ColumnDefinition; $b.Width = New-Object Windows.GridLength([Math]::Max(0.001, 1 - $used), 'Star')
        $bar.ColumnDefinitions.Add($a); $bar.ColumnDefinitions.Add($b)
        $track = New-Object Windows.Controls.Border
        $track.Background = Get-Brush '#EAECF0'; $track.CornerRadius = 3
        [Windows.Controls.Grid]::SetColumnSpan($track, 2)
        [void]$bar.Children.Add($track)
        $fill = New-Object Windows.Controls.Border
        $fill.CornerRadius = 3
        $fill.Background = Get-Brush $(switch ("$($space.status)") { 'warn' { '#D97706' } 'fail' { '#B42318' } default { '#0F766E' } })
        [void]$bar.Children.Add($fill)
        [void]$st.Child.Children.Add($bar)
    }
    [void]$tiles.Add($st)
    # Four to a row, or two when the page is narrow. (186: the icon and "Needs a look" side by side.)
    $g = New-QacFlowGrid $tiles @(4, 2, 1) 186
    $g.Margin = '0,28,0,0'
    [void]$Panel.Children.Add($g)
}

# What the update runs between two checks did, for the "what changed" card. Each line is already a
# sentence ("Updated Zoom", "Removed CCleaner", "Made a restore point", "Installed Windows updates"):
# up to three are shown as they are; with more, the programs updated and removed are counted (the
# Office and drivers steps, "Updated Microsoft Office" and "Updated drivers", are not programs).
function Get-QacUpdatedRows($Lines) {
    $up = @(@($Lines) | Where-Object { $_ } | ForEach-Object { "$_" })
    if ($up.Count -le 3) { return $up }
    $prog = @($up | Where-Object { $_ -like 'Updated *' -and $_ -ne 'Updated drivers' -and $_ -ne 'Updated Microsoft Office' })
    $rem = @($up | Where-Object { $_ -like 'Removed *' })
    $out = New-Object System.Collections.ArrayList
    if ($prog.Count -gt 1) { [void]$out.Add(("$($prog.Count) programs updated")) } else { foreach ($x in $prog) { [void]$out.Add($x) } }
    if ($rem.Count -gt 1) { [void]$out.Add(("$($rem.Count) programs removed")) } else { foreach ($x in $rem) { [void]$out.Add($x) } }
    foreach ($x in $up) { if ($prog -notcontains $x -and $rem -notcontains $x) { [void]$out.Add($x) } }
    return $out.ToArray()
}

# What changed since the check before: the two scores as small signs, better or lower by how much,
# then what was fixed, what is new and what was updated.
function Add-QacChanges($Panel, $Model) {
    $ch = $Model.changes
    if (-not $ch) { return }
    $card = New-QacCard '28,22,28,22'
    $card.Margin = '0,28,0,0'
    $g = New-Object Windows.Controls.Grid
    Add-QacColumns $g @('Auto', '*')
    $signs = New-Object Windows.Controls.StackPanel
    # (at the top, by the heading: the list beside them can be long)
    $signs.Orientation = 'Horizontal'; $signs.VerticalAlignment = 'Top'
    [void]$signs.Children.Add((New-QacSmallSign $ch.scoreBefore 54 24 $true))
    $ar = New-QacIcon 'arrow' 22 '#667085'
    $ar.Margin = '10,0,10,0'; $ar.VerticalAlignment = 'Center'
    [void]$signs.Children.Add($ar)
    [void]$signs.Children.Add((New-QacSmallSign $ch.scoreAfter 54 24))
    [Windows.Automation.AutomationProperties]::SetName($signs, ('Score went from ' + $ch.scoreBefore + ' to ' + $ch.scoreAfter))
    [void]$g.Children.Add($signs)
    $sp = New-Object Windows.Controls.StackPanel
    $sp.Margin = '28,0,0,0'; $sp.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($sp, 1)
    $delta = [int]$ch.scoreAfter - [int]$ch.scoreBefore
    $since = ' since your check on ' + (Format-QacDay (ConvertTo-QacLocal "$($ch.from)") $true)
    $line = $(if ($delta -gt 0) { 'Better by ' + $delta + $since } elseif ($delta -lt 0) { 'Down by ' + (-$delta) + $since } else { 'The same score' + $since })
    [void]$sp.Children.Add((New-QacSignText $line 20 '#101828'))
    $rows = New-Object System.Collections.ArrayList
    foreach ($x in @($ch.fixed | Where-Object { $_ })) { [void]$rows.Add(@('good', ('Fixed: ' + $x))) }
    # Every change of the score has its cause here (the same words as the Mac app): a problem that got
    # better or worse, a check counted again, one left as it is by choice, one not counted this time.
    foreach ($x in @($ch.better | Where-Object { $_ })) { [void]$rows.Add(@('good', ('Better: ' + $x))) }
    foreach ($x in @($ch.nowCounted | Where-Object { $_ })) { [void]$rows.Add(@('good', ('Now in the score: ' + $x))) }
    # A new problem's title is a whole sentence ("Firewall is off").
    foreach ($x in @($ch.newProblems | Where-Object { $_ })) { [void]$rows.Add(@('attention', ('New: ' + $x))) }
    foreach ($x in @($ch.worse | Where-Object { $_ })) { [void]$rows.Add(@('attention', ('Worse: ' + $x))) }
    foreach ($x in @($ch.leftAlone | Where-Object { $_ })) { [void]$rows.Add(@('info', ('Left as they are, by choice: ' + $x))) }
    foreach ($x in @($ch.notCounted | Where-Object { $_ })) { [void]$rows.Add(@('info', ('Not in the score this time: ' + $x))) }
    foreach ($x in @(Get-QacUpdatedRows $ch.updated)) { [void]$rows.Add(@('good', "$x")) }
    foreach ($r in $rows) {
        $rg = New-Object Windows.Controls.Grid
        $rg.Margin = '0,10,0,0'
        Add-QacColumns $rg @('Auto', '*')
        $d = New-QacDot $r[0] 20
        $d.Margin = '0,1,10,0'; $d.VerticalAlignment = 'Top'
        [void]$rg.Children.Add($d)
        $t = New-QacWrapText $r[1] 15 '#101828'
        [Windows.Controls.Grid]::SetColumn($t, 1)
        [void]$rg.Children.Add($t)
        [void]$sp.Children.Add($rg)
    }
    if ($ch.afterUpdate -eq $true) { $n = New-QacWrapText 'An update ran between these two checks.' 13 '#667085'; $n.Margin = '0,10,0,0'; [void]$sp.Children.Add($n) }
    [void]$g.Children.Add($sp)
    $card.Child = $g
    [void]$Panel.Children.Add($card)
}

function Add-QacAttention($Panel, $Model) {
    $list = @($Model.attention | Where-Object { $_ })
    $n = $list.Count
    $note = $(if ($n -eq 1) { '1 thing' } elseif ($n -gt 1) { "$n things" } else { '' })
    [void]$Panel.Children.Add((New-QacSectionHead 'What needs your attention' $note '0,28,0,14'))
    if ($n -eq 0) {
        $card = New-QacCard '24,22,24,22'
        $g = New-Object Windows.Controls.Grid
        Add-QacColumns $g @('Auto', '*')
        $d = New-QacDot 'good' 36
        $d.Margin = '0,0,18,0'; $d.VerticalAlignment = 'Top'
        [void]$g.Children.Add($d)
        $sp = New-Object Windows.Controls.StackPanel
        [Windows.Controls.Grid]::SetColumn($sp, 1)
        [void]$sp.Children.Add((New-QacSignText 'Nothing needs your attention' 19 '#101828'))
        $t = New-QacWrapText 'Everything we checked looks fine.' 15 '#344054'
        $t.Margin = '0,6,0,0'
        [void]$sp.Children.Add($t)
        [void]$g.Children.Add($sp)
        $card.Child = $g
        [void]$Panel.Children.Add($card)
        return
    }
    $k = 0
    foreach ($a in $list) {
        $k++
        $card = New-QacCard '24,22,24,22'
        if ($k -lt $n) { $card.Margin = '0,0,0,12' }
        $g = New-Object Windows.Controls.Grid
        Add-QacColumns $g @('Auto', '*')
        $d = New-QacDot (Get-QacDotKind "$($a.status)") 36
        $d.Margin = '0,0,18,0'; $d.VerticalAlignment = 'Top'
        [void]$g.Children.Add($d)
        Invoke-QacPop $d ((Get-QacStaggerDelay $Panel) + 170)
        Add-QacHover $card
        $sp = New-Object Windows.Controls.StackPanel
        [Windows.Controls.Grid]::SetColumn($sp, 1)
        $h = New-QacSignText "$($a.title)" 19 '#101828'
        Set-QacStatusName $h "$($a.status)"
        [void]$sp.Children.Add($h)
        $tx = Get-QacTexts $a
        if ($tx.detail) { $dd = New-QacWrapText $tx.detail 15 '#101828' 'SemiBold'; $dd.Margin = '0,6,0,0'; [void]$sp.Children.Add($dd) }
        if ($tx.explain) { $e = New-QacWrapText $tx.explain 15 '#344054'; $e.Margin = '0,4,0,0'; [void]$sp.Children.Add($e) }
        if ($a.action) { $box = New-QacWhatToDo "$($a.action)"; $box.Margin = '0,12,0,0'; [void]$sp.Children.Add($box) }
        [void]$g.Children.Add($sp)
        $card.Child = $g
        [void]$Panel.Children.Add($card)
    }
}

# Extra steps that can be taken but are not expected (disk encryption): shown apart from what
# needs attention, and they never change the score.
function Add-QacOptional($Panel, $Model) {
    $list = @($Model.optional | Where-Object { $_ })
    if ($list.Count -eq 0) { return }
    [void]$Panel.Children.Add((New-QacSectionHead 'Optional extra steps' 'Nice to have. They do not change your score.' '0,28,0,14'))
    $k = 0
    foreach ($a in $list) {
        $k++
        $card = New-QacCard '24,20,24,20' '#F9FAFB'
        if ($k -lt $list.Count) { $card.Margin = '0,0,0,12' }
        $g = New-Object Windows.Controls.Grid
        Add-QacColumns $g @('Auto', '*')
        $t = New-QacTile 'lock' 'blue' 40
        $t.Margin = '0,0,18,0'; $t.VerticalAlignment = 'Top'
        [void]$g.Children.Add($t)
        Add-QacHover $card
        $sp = New-Object Windows.Controls.StackPanel
        [Windows.Controls.Grid]::SetColumn($sp, 1)
        $head = New-Object Windows.Controls.WrapPanel
        $h = New-QacSignText "$($a.title)" 18 '#101828'
        $h.Margin = '0,0,12,0'; $h.VerticalAlignment = 'Center'
        [void]$head.Children.Add($h)
        $p = New-QacPill 'Doesn''t affect your score' 'neutral'
        $p.Margin = '0,2,0,2'
        [void]$head.Children.Add($p)
        [void]$sp.Children.Add($head)
        $tx = Get-QacTexts $a
        if ($tx.detail) { $dd = New-QacWrapText $tx.detail 15 '#101828' 'SemiBold'; $dd.Margin = '0,6,0,0'; [void]$sp.Children.Add($dd) }
        if ($tx.explain) { $e = New-QacWrapText $tx.explain 15 '#344054'; $e.Margin = '0,4,0,0'; [void]$sp.Children.Add($e) }
        if ($a.action) { $box = New-QacWhatToDo "$($a.action)" 'If you want to:'; $box.Margin = '0,12,0,0'; [void]$sp.Children.Add($box) }
        [void]$g.Children.Add($sp)
        $card.Child = $g
        [void]$Panel.Children.Add($card)
    }
}

# Each part of the full report: its icon and what it covers.
$script:QacSectionLook = @{
    system = @('monitor', 'Windows version, updates and activation'); computer = @('monitor', 'Windows version, activation and storage')
    updates = @('updates', 'Windows and program updates'); security = @('shield', 'Antivirus, firewall, encryption and Secure Boot')
    access = @('user', 'Accounts, sign-in and remote access'); network = @('globe', 'Wi-Fi and internet settings')
    software = @('apps', 'Browsers and programs'); health = @('drive', 'Drives, storage and battery'); backup = @('undo', 'Copies of your files')
}

# One part of the full report: a row (icon, name, what it covers, counts) that opens its items.
# Returns the row and the items under it.
function New-QacReportRow($Sec, [bool]$First) {
    $items = @($Sec.items | Where-Object { $_ })
    $c = @{ pass = 0; warn = 0; fail = 0; info = 0; unknown = 0 }
    foreach ($i in $items) { $s = "$($i.status)"; if ($c.ContainsKey($s)) { $c[$s]++ } else { $c.unknown++ } }
    $pills = New-Object System.Collections.ArrayList
    if ($items.Count -gt 0 -and $c.pass -eq $items.Count) { [void]$pills.Add(@('All good', 'good')) }
    else {
        if ($c.pass) { [void]$pills.Add(@(("$($c.pass) good"), 'good')) }
        if ($c.fail) { [void]$pills.Add(@(("$($c.fail) to fix"), 'problem')) }
        if ($c.warn) { [void]$pills.Add(@(("$($c.warn) to look at"), 'attention')) }
        if ($c.info) { [void]$pills.Add(@(("$($c.info) to note"), 'neutral')) }
        if ($c.unknown) { [void]$pills.Add(@(("$($c.unknown) not known"), 'neutral')) }
    }
    $look = $script:QacSectionLook["$($Sec.key)"]
    if (-not $look) { $look = @('chip', '') }
    $btn = New-QacRowButton $First
    $g = New-Object Windows.Controls.Grid
    Add-QacColumns $g @('Auto', '*', 'Auto')
    $t = New-QacTile $look[0] 'green' 40
    $t.Margin = '0,0,16,0'; $t.VerticalAlignment = 'Center'
    [void]$g.Children.Add($t)
    # The name, and its counts at the right or, when there is no room for both, under it.
    $mid = New-Object Windows.Controls.Grid
    $mid.VerticalAlignment = 'Center'
    Add-QacColumns $mid @('*', 'Auto')
    Set-QacWrapRow $mid
    [Windows.Controls.Grid]::SetColumn($mid, 1)
    $sp = New-Object Windows.Controls.StackPanel
    $sp.VerticalAlignment = 'Center'
    [void]$sp.Children.Add((New-QacWrapText "$($Sec.title)" 16 '#101828' 'SemiBold'))
    if ($look[1]) { $sub = New-QacWrapText $look[1] 14 '#667085'; $sub.Margin = '0,2,0,0'; [void]$sp.Children.Add($sub) }
    [void]$mid.Children.Add($sp)
    $pp = New-Object Windows.Controls.WrapPanel
    $pp.VerticalAlignment = 'Center'
    foreach ($p in $pills) { $pl = New-QacPill $p[0] $p[1]; $pl.Margin = '0,2,6,2'; [void]$pp.Children.Add($pl) }
    [Windows.Controls.Grid]::SetColumn($pp, 1)
    [void]$mid.Children.Add($pp)
    [void]$g.Children.Add($mid)
    $chev = New-QacIcon 'chevron' 20 '#7D8796'
    $chev.Margin = '6,0,0,0'; $chev.VerticalAlignment = 'Center'
    $chev.RenderTransformOrigin = '0.5,0.5'
    [Windows.Controls.Grid]::SetColumn($chev, 2)
    [void]$g.Children.Add($chev)
    $btn.Content = $g
    $body = New-Object Windows.Controls.StackPanel
    $body.Visibility = 'Collapsed'
    foreach ($it in $items) {
        $row = New-Object Windows.Controls.Border
        # The status icon aligns with the parent title. The child text is one step in.
        $row.Padding = '78,12,22,14'
        $row.BorderBrush = Get-Brush '#EAECF0'; $row.BorderThickness = '0,1,0,0'
        $row.Background = Get-Brush '#FFFFFF'
        $rg = New-Object Windows.Controls.Grid
        Add-QacColumns $rg @('Auto', '*')
        $d = New-QacDot (Get-QacDotKind "$($it.status)") 20
        $d.Margin = '0,1,12,0'; $d.VerticalAlignment = 'Top'
        [void]$rg.Children.Add($d)
        $is = New-Object Windows.Controls.StackPanel
        [Windows.Controls.Grid]::SetColumn($is, 1)
        $h = New-QacWrapText "$($it.title)" 15 '#101828' 'SemiBold'
        Set-QacStatusName $h "$($it.status)"
        [void]$is.Children.Add($h)
        $tx = Get-QacTexts $it
        if ($tx.detail) { $dt = New-QacWrapText $tx.detail 14 '#475467'; $dt.Margin = '0,2,0,0'; [void]$is.Children.Add($dt) }
        if ($tx.explain -and ("$($it.status)" -ne 'pass' -or -not $tx.detail)) { $x = New-QacWrapText $tx.explain 13.5 '#667085'; $x.Margin = '0,2,0,0'; [void]$is.Children.Add($x) }
        if ($it.action -and ("$($it.status)" -eq 'warn' -or "$($it.status)" -eq 'fail')) {
            $ac = New-Object Windows.Controls.TextBlock
            $ac.TextWrapping = 'Wrap'; $ac.FontSize = 14; $ac.Margin = '0,4,0,0'
            $r1 = New-Object Windows.Documents.Run('What to do: '); $r1.FontWeight = 'Bold'; $r1.Foreground = Get-Brush '#0F766E'
            $r2 = New-Object Windows.Documents.Run("$($it.action)"); $r2.Foreground = Get-Brush '#101828'
            $ac.Inlines.Add($r1); $ac.Inlines.Add($r2)
            [void]$is.Children.Add($ac)
        }
        [void]$rg.Children.Add($is)
        $row.Child = $rg
        [void]$body.Children.Add($row)
    }
    $btn.Tag = @{ body = $body; chev = $chev; name = ("$($Sec.title)" + ': ' + (@($pills | ForEach-Object { $_[0] }) -join ', ')) }
    [Windows.Automation.AutomationProperties]::SetAutomationId($btn, ('Section-' + "$($Sec.key)"))
    Set-QacRowOpen $btn $false
    $btn.Add_Click({ param($s, $e) Set-QacRowOpen $s ($s.Tag.body.Visibility -ne 'Visible') })
    return @($btn, $body)
}

# Opens or closes a part of the full report; its name says which, for a screen reader.
function Set-QacRowOpen($Btn, [bool]$Open) {
    $t = $Btn.Tag
    $t.body.Visibility = $(if ($Open) { 'Visible' } else { 'Collapsed' })
    $t.chev.RenderTransform = $(if ($Open) { New-Object Windows.Media.RotateTransform(90) } else { $null })
    [Windows.Automation.AutomationProperties]::SetName($Btn, $t.name + $(if ($Open) { ', open' } else { ', closed' }))
}

function Add-QacSections($Panel, $Model, [string]$SaveArg = '') {
    $row = New-Object Windows.Controls.Grid
    $row.Margin = '0,28,0,14'
    Add-QacColumns $row @('*', 'Auto')
    $hd = New-QacSignText 'Full report' 23 '#101828'
    $hd.VerticalAlignment = 'Center'
    [void]$row.Children.Add($hd)
    $sv = New-QacButton 'Save report (PDF)' $false 'saveReport' $SaveArg
    $sv.ToolTip = 'Save this report as a PDF'
    $sv.Margin = '0'
    [Windows.Controls.Grid]::SetColumn($sv, 1)
    [void]$row.Children.Add($sv)
    [void]$Panel.Children.Add($row)
    $card = New-QacCard '0'
    Set-QacRoundClip $card
    $sp = New-Object Windows.Controls.StackPanel
    $first = $true
    foreach ($s in @($Model.sections)) {
        if (-not $s) { continue }
        $r = New-QacReportRow $s $first
        [void]$sp.Children.Add($r[0])
        [void]$sp.Children.Add($r[1])
        $first = $false
    }
    $card.Child = $sp
    [void]$Panel.Children.Add($card)
    $fl = @($Model.programs.flagged | Where-Object { $_ })
    if ($fl.Count -gt 0) {
        [void]$Panel.Children.Add((New-QacSectionHead 'Programs to look at' '' '0,28,0,14'))
        $card = New-QacCard '0'
        $sp = New-Object Windows.Controls.StackPanel
        $first = $true
        foreach ($p in $fl) {
            $b = New-Object Windows.Controls.Border
            $b.Padding = '22,14,22,14'
            if (-not $first) { $b.BorderBrush = Get-Brush '#EAECF0'; $b.BorderThickness = '0,1,0,0' }
            $first = $false
            $pg = New-Object Windows.Controls.Grid
            Add-QacColumns $pg @('Auto', '*')
            $d = New-QacDot 'attention' 20
            $d.Margin = '0,1,14,0'; $d.VerticalAlignment = 'Top'
            [void]$pg.Children.Add($d)
            $ps = New-Object Windows.Controls.StackPanel
            [Windows.Controls.Grid]::SetColumn($ps, 1)
            [void]$ps.Children.Add((New-QacWrapText (Get-QacProgramName $p) 15 '#101828' 'SemiBold'))
            $why = Get-QacProgramWhy $p
            if ($why) { $w = New-QacWrapText $why 14 '#667085'; $w.Margin = '0,2,0,0'; [void]$ps.Children.Add($w) }
            [void]$pg.Children.Add($ps)
            $b.Child = $pg
            [void]$sp.Children.Add($b)
        }
        $card.Child = $sp
        [void]$Panel.Children.Add($card)
    }
}

# When the newest saved check was made (local time), or $null (Get-QacNextReminder skips a reminder
# that would stay quiet because of it). While its report is still being made, its folder says it.
function Get-QacLastCheckAt {
    $S = $script:QS
    if (-not $S.reportWait) { return (ConvertTo-QacLocal "$($S.model.lastChecked)") }
    $l = @(Get-QacCheckList $S.paths)
    if ($l.Count) { return $l[-1].at }
}

# The page's last line: the checks stay on the computer, and when the next reminder is.
function Add-QacFooter($Panel) {
    $g = New-Object Windows.Controls.Grid
    $g.Margin = '0,28,0,0'
    Add-QacColumns $g @('*', 'Auto')
    Set-QacWrapRow $g
    $l = New-Object Windows.Controls.StackPanel
    $l.Orientation = 'Horizontal'
    $i = New-QacIcon 'lock' 16 '#667085'
    $i.Margin = '0,0,8,0'
    [void]$l.Children.Add($i)
    [void]$l.Children.Add((New-Text 'Your checks stay on this computer. They are never sent anywhere.' 13 '#667085'))
    [void]$g.Children.Add($l)
    if ($script:QS -and $script:QS.settings) {
        $next = Get-QacNextReminder $script:QS.settings (Get-Date) (Get-QacLastCheckAt)
        $r = New-Object Windows.Controls.StackPanel
        $r.Orientation = 'Horizontal'
        $b = New-QacIcon 'bell' 16 '#667085'
        $b.Margin = '0,0,8,0'
        [void]$r.Children.Add($b)
        [void]$r.Children.Add((New-Text $(if ($next) { 'Next reminder: ' + (Format-QacDay $next) } else { 'The reminder is off' }) 13 '#667085'))
        [Windows.Controls.Grid]::SetColumn($r, 1)
        [void]$g.Children.Add($r)
    }
    [void]$Panel.Children.Add($g)
}

# ----------------------------------------------------------------- the pages --

# A page with one big card: a tile or dot, a heading, some words and a button.
function Add-QacBigCard($Panel, $Lead, [string]$Title, [string]$Text, [string]$More, $Button) {
    $card = New-QacCard '40,36,40,40'
    $card.Margin = '0,24,0,0'
    $sp = New-Object Windows.Controls.StackPanel
    $sp.HorizontalAlignment = 'Left'
    $Lead.HorizontalAlignment = 'Left'
    [void]$sp.Children.Add($Lead)
    $h = New-QacSignText $Title 34 '#101828'
    $h.Margin = '0,22,0,0'
    [void]$sp.Children.Add($h)
    $p1 = New-QacWrapText $Text 17 '#344054'
    $p1.Margin = '0,10,0,0'
    [void]$sp.Children.Add($p1)
    if ($More) { $p2 = New-QacWrapText $More 15 '#667085'; $p2.Margin = '0,8,0,0'; [void]$sp.Children.Add($p2) }
    $row = New-Object Windows.Controls.StackPanel
    $row.Orientation = 'Horizontal'; $row.Margin = '0,26,0,0'
    if ($Button) { [void]$row.Children.Add($Button); [void]$sp.Children.Add($row) }
    $card.Child = $sp
    [void]$Panel.Children.Add($card)
}

# Right after a check started by Home's Start: the check is done, the score is under this card, and
# the updates come next, when the person is ready (Continue to updates, as Update now: no second
# check, the first is under an hour old).
function Add-QacNextStep($Panel) {
    $card = New-QacCard '28,24,28,26'
    $card.Margin = '0,0,0,24'
    $g = New-Object Windows.Controls.Grid
    Add-QacColumns $g @('Auto', '*')
    $dot = New-QacDot 'good' 32
    $dot.VerticalAlignment = 'Top'; $dot.Margin = '0,2,18,0'
    [void]$g.Children.Add($dot)
    $sp = New-Object Windows.Controls.StackPanel
    [Windows.Controls.Grid]::SetColumn($sp, 1)
    [void]$sp.Children.Add((New-QacSignText 'Your check is done' 24 '#101828'))
    $t = New-QacWrapText 'Step 2 of 2: choose your updates. Nothing is changed until you choose.' 16 '#475467'
    $t.Margin = '0,6,0,0'
    [void]$sp.Children.Add($t)
    $b = New-QacButton 'Continue to updates' $true 'next' '' 'updates'
    $actions = New-Object Windows.Controls.WrapPanel
    $actions.Margin = '0,18,0,-8'
    $b.Margin = '0,0,12,8'
    [void]$actions.Children.Add($b)
    $print = New-QacPrintButton $false
    $print.Margin = '0,0,0,8'
    [void]$actions.Children.Add($print)
    [void]$sp.Children.Add($actions)
    [void]$g.Children.Add($sp)
    $card.Child = $g
    [void]$Panel.Children.Add($card)
}

# Overview: with a report, the score, at a glance, what changed, what needs attention, optional
# steps and the full report; with none, a welcome. Next: right after Home's Start, "Your check is
# done" first (Add-QacNextStep).
function Show-QacOverviewPage($Panel, $Model, [bool]$Next = $false) {
    $Panel.Children.Clear()
    if (-not $Model) {
        Add-QacBigCard $Panel (New-QacTile 'shield' 'green' 64) 'Welcome to Guard & Guide' 'This app looks over your computer, tells you in plain words how it is doing, and helps keep it up to date.' 'A check usually takes a few minutes. It only looks: it does not change your programs, files or settings, and the results stay on this computer.' (New-QacButton 'Check my computer' $true 'check')
        Add-QacFooter $Panel
        return
    }
    if ($Next) { Add-QacNextStep $Panel }
    Add-QacHero $Panel $Model $true $Next
    Add-QacGlance $Panel $Model
    Add-QacChanges $Panel $Model
    Add-QacAttention $Panel $Model
    Add-QacOptional $Panel $Model
    Add-QacSections $Panel $Model 'latest'
    Add-QacFooter $Panel
}

# Home: what the app is for, first. Checking and updating go together, always in that order, so one
# button does both (Start: the check, then the updates, which end with another check), with the two
# steps and how they stood at the last check under it. Then the training pages, and the footer.
function Show-QacHomePage($Panel, $Model) {
    $Panel.Children.Clear()
    $hero = New-Object Windows.Controls.Border
    $hero.Background = Get-Brush '#FFFFFF'
    $hero.BorderBrush = Get-Brush '#E4E7EC'; $hero.BorderThickness = 1
    $hero.CornerRadius = 20
    $root = New-Object Windows.Controls.Grid
    $g = New-Object Windows.Controls.Grid
    $g.Margin = '34,30,34,26'
    Add-QacColumns $g @('*', 'Auto')
    foreach ($i in 0..1) { $rd = New-Object Windows.Controls.RowDefinition; $rd.Height = 'Auto'; $g.RowDefinitions.Add($rd) }
    $left = New-Object Windows.Controls.StackPanel
    $who = ''
    if ($Model -and $Model.computer -and $Model.computer.name) { $who = "$($Model.computer.name)" }
    if ($Model -and $Model.computer -and $Model.computer.os) { if ($who) { $who += $script:QacMid }; $who += "$($Model.computer.os)" }
    if ($who) { $m = New-QacWrapText $who 14 '#667085'; $m.Margin = '0,0,0,6'; [void]$left.Children.Add($m) }
    $h = New-QacSignText 'Check and update this computer' 32 '#101828'
    $h.TextWrapping = 'Wrap'
    [void]$left.Children.Add($h)
    $sub = New-QacWrapText 'One button does both, in order: it checks the computer first and shows your score, then opens the updates for you to choose.' 16 '#475467'
    $sub.Margin = '0,10,0,0'
    [void]$left.Children.Add($sub)
    $start = New-QacHomeButton 'Start' 'OnGreen' 'start' 'updates'
    $start.HorizontalAlignment = 'Left'; $start.Margin = '0,22,0,22'
    [void]$left.Children.Add($start)
    [void]$g.Children.Add($left)
    $right = New-Object Windows.Controls.StackPanel
    $right.Margin = '28,62,0,0'; $right.VerticalAlignment = 'Top'
    [Windows.Controls.Grid]::SetColumn($right, 1)
    if ($Model) { $b = New-QacHomeButton 'See the last report' 'OnGreenLine' 'report'; $b.Margin = '0,0,0,10'; [void]$right.Children.Add($b) }
    [void]$right.Children.Add((New-QacHomeButton 'Only check' 'OnGreenLine' 'check'))
    [void]$g.Children.Add($right)
    # The two steps, joined, and how they stood at the last check.
    $s1 = 'Not checked yet'
    $s2 = 'Opens after you see your score'
    if ($Model) {
        $at = ConvertTo-QacLocal "$($Model.lastChecked)"
        if ($at) { $s1 = 'Last checked ' + (Format-QacAgo $at) }
        if ("$($Model.score)" -ne '') {
            $word = Get-QacGradeWord "$($Model.grade)"
            $s1 += $script:QacMid + 'score ' + $Model.score
            if ($word) { $s1 += ', ' + $word }
        }
        $s2 = Get-QacUpdatesStep $Model
    }
    $track = New-Object Windows.Controls.Border
    $track.Background = Get-Brush '#F7F8FA'
    $track.BorderBrush = Get-Brush '#EAECF0'; $track.BorderThickness = 1
    $track.CornerRadius = 12; $track.Padding = '16,12,16,12'
    [Windows.Controls.Grid]::SetRow($track, 1); [Windows.Controls.Grid]::SetColumnSpan($track, 2)
    $tg = New-Object Windows.Controls.Grid
    Add-QacColumns $tg @('Auto', '*', 'Auto', 'Auto', '*')
    $steps = @(@('1', 'Check my computer', $s1, 0), @('2', 'Update it', $s2, 3))
    foreach ($st in $steps) {
        $n = New-Object Windows.Controls.Border
        $n.Width = 28; $n.Height = 28; $n.CornerRadius = 14; $n.Background = Get-Brush '#E6F4F1'
        $n.VerticalAlignment = 'Center'; $n.Margin = '0,0,12,0'
        $nt = New-QacSignText $st[0] 15 '#0F766E'
        $nt.HorizontalAlignment = 'Center'; $nt.VerticalAlignment = 'Center'
        $n.Child = $nt
        [Windows.Controls.Grid]::SetColumn($n, $st[3])
        [void]$tg.Children.Add($n)
        $tx = New-Object Windows.Controls.StackPanel
        $tx.VerticalAlignment = 'Center'
        [void]$tx.Children.Add((New-Text $st[1] 15 '#101828' 'SemiBold'))
        $d = New-QacWrapText $st[2] 13 '#667085'
        $d.Margin = '0,2,0,0'
        [void]$tx.Children.Add($d)
        [Windows.Controls.Grid]::SetColumn($tx, $st[3] + 1)
        [void]$tg.Children.Add($tx)
    }
    $line = New-Object Windows.Controls.Border
    $line.Width = 40; $line.Height = 2; $line.Background = Get-Brush '#D0D5DD'
    $line.Margin = '16,0,16,0'; $line.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($line, 2)
    [void]$tg.Children.Add($line)
    $track.Child = $tg
    [void]$g.Children.Add($track)
    [void]$root.Children.Add($g)
    $hero.Child = $root
    Set-QacRoundClip $hero
    [void]$Panel.Children.Add((New-QacShadowed $hero))
    # Training.
    [void]$Panel.Children.Add((New-QacHeading 'Training'))
    $items = New-Object System.Collections.ArrayList
    $list = @(@('lessons', 'shieldCheck', 'Scam safety', 'Short lessons on spotting scams by phone, email and text'),
              @('passwords', 'lock', 'Password strength', 'See how strong a password is, and how to make a better one'),
              @('ai', 'bulb', 'Learn about AI', 'What it is, what it is good for, and how to use it safely'))
    foreach ($it in $list) { [void]$items.Add((New-QacHomeTile $it[0] $it[1] $it[2] $it[3])) }
    # Three to a row, or one under another when the page is narrow.
    [void]$Panel.Children.Add((New-QacFlowGrid $items @(3, 1) 210))
    Add-QacFooter $Panel
}

# A Home button: Start (OnGreen: teal, with the updates icon) or the smaller ones beside it (OnGreenLine:
# white with an edge). The style names are kept from the green look.
function New-QacHomeButton([string]$Text, [string]$Style, [string]$Action, [string]$Icon = '') {
    $b = New-Object Windows.Controls.Button
    $st = Get-QacLookStyle $Style
    if ($st) { $b.Style = $st }
    if ($Icon) {
        $sp = New-Object Windows.Controls.StackPanel
        $sp.Orientation = 'Horizontal'
        $ic = New-QacIcon $Icon 20 '#FFFFFF' 2.2
        $ic.Margin = '0,0,10,0'; $ic.VerticalAlignment = 'Center'
        [void]$sp.Children.Add($ic)
        $t = New-Text $Text 17 '#FFFFFF' 'SemiBold'
        $t.VerticalAlignment = 'Center'
        [void]$sp.Children.Add($t)
        $b.Content = $sp
    } else { $b.Content = $Text }
    [Windows.Automation.AutomationProperties]::SetName($b, $Text)
    [Windows.Automation.AutomationProperties]::SetAutomationId($b, ('Btn-' + $Action))
    $b.Tag = @{ action = $Action; arg = '' }
    $b.Add_Click({ param($s, $e) Invoke-QacAction $s.Tag.action $s.Tag.arg })
    return $b
}

# A training tile on Home: a whole card that opens its page.
function New-QacHomeTile([string]$Page, [string]$Icon, [string]$Title, [string]$Text) {
    $b = New-Object Windows.Controls.Button
    $st = Get-QacLookStyle 'CardButton'
    if ($st) { $b.Style = $st } else { $b.HorizontalContentAlignment = 'Stretch' }
    $b.Padding = '20,18,20,20'
    $b.Tag = @{ action = 'page'; arg = $Page }
    [Windows.Automation.AutomationProperties]::SetName($b, $Title)
    [Windows.Automation.AutomationProperties]::SetAutomationId($b, ('Tile-' + $Page))
    $g = New-Object Windows.Controls.Grid
    Add-QacColumns $g @('*', 'Auto')
    $sp = New-Object Windows.Controls.StackPanel
    $tile = New-QacTile $Icon 'green' 40
    $tile.HorizontalAlignment = 'Left'; $tile.Margin = '0,0,0,14'
    [void]$sp.Children.Add($tile)
    [void]$sp.Children.Add((New-QacSignText $Title 18 '#101828'))
    $d = New-QacWrapText $Text 14 '#475467'
    $d.Margin = '0,6,0,0'
    [void]$sp.Children.Add($d)
    [void]$g.Children.Add($sp)
    $go = New-QacIcon 'arrow' 18 '#667085'
    $go.VerticalAlignment = 'Top'; $go.Margin = '12,2,0,0'
    [Windows.Controls.Grid]::SetColumn($go, 1)
    [void]$g.Children.Add($go)
    $b.Content = $g
    $b.Add_Click({ param($s, $e) Invoke-QacAction $s.Tag.action $s.Tag.arg })
    return $b
}

# While the report is being made (Update-QacData), or History's older checks.
function Show-QacLoadingPage($Panel, [string]$Title = 'Getting your report ready', [string]$Text = 'This takes a moment.') {
    $Panel.Children.Clear()
    Add-QacBigCard $Panel (New-QacTile 'shield' 'green' 64) $Title $Text '' $null
}

# Overview or History when the saved checks are there but the report could not be made from them.
function Show-QacFailedPage($Panel) {
    $Panel.Children.Clear()
    Add-QacBigCard $Panel (New-QacDot 'attention' 64) 'The report could not be made' 'Your past checks are still saved, but the report could not be drawn from them. Checking again usually fixes this.' '' (New-QacButton 'Check again' $true 'check')
}

# History: the scores so far as small signs, oldest to newest (the last five checks). Cut: there are
# older checks than these (Get-QacChecks keeps to the newest), so the oldest is not the first.
function Add-QacScoreSoFar($Panel, $Checks, [bool]$Cut = $false) {
    $card = New-QacCard '28,22,28,22'
    $card.Margin = '0,24,0,0'
    $g = New-Object Windows.Controls.Grid
    Add-QacColumns $g @('Auto', '*')
    $l = New-Object Windows.Controls.StackPanel
    $l.VerticalAlignment = 'Center'; $l.Margin = '0,0,20,0'
    [void]$l.Children.Add((New-QacSignText 'Your score so far' 20 '#101828'))
    $newest = $Checks[0]; $oldest = $Checks[$Checks.Count - 1]
    $d = [int]$newest.score - [int]$oldest.score
    $day = 'your check on ' + (Format-QacDay (ConvertTo-QacLocal "$($oldest.at)") $true)
    $from = $(if ($Cut) { $day } else { 'this app was set up' })
    $note = $(if ($Checks.Count -lt 2) { 'Your first check. The next ones will show here too.' }
              elseif ($d -gt 0) { 'Up ' + $d + $(if ($d -eq 1) { ' point' } else { ' points' }) + ' since ' + $from }
              elseif ($d -lt 0) { 'Down ' + (-$d) + $(if ($d -eq -1) { ' point' } else { ' points' }) + ' since ' + $from }
              elseif ($Cut) { 'The same as ' + $day }
              else { 'The same as when this app was set up' })
    $n = New-QacWrapText $note 15 '#475467'
    $n.Margin = '0,4,0,0'
    [void]$l.Children.Add($n)
    [void]$g.Children.Add($l)
    $row = New-Object Windows.Controls.StackPanel
    $row.Orientation = 'Horizontal'
    $show = @($Checks | Select-Object -First 5)
    [array]::Reverse($show)
    $said = New-Object System.Collections.ArrayList
    for ($i = 0; $i -lt $show.Count; $i++) {
        $h = $show[$i]
        if ($i -gt 0) {
            $line = New-Object Windows.Controls.Border
            $line.Width = 36; $line.Height = 2; $line.Background = Get-Brush '#D0D5DD'
            $line.Margin = '12,0,12,20'; $line.VerticalAlignment = 'Center'
            [void]$row.Children.Add($line)
        }
        $col = New-Object Windows.Controls.StackPanel
        [void]$col.Children.Add((New-QacSmallSign $h.score 56 24))
        $dt = ConvertTo-QacLocal "$($h.at)"
        $today = ($dt -and $dt.Date -eq (Get-Date).Date)
        $lab = $(if ($today) { 'Today' } elseif ($dt) { $dt.ToString('MMM d', [Globalization.CultureInfo]::InvariantCulture) } else { '' })
        $t = New-Text $lab 12 $(if ($today) { '#101828' } else { '#667085' }) $(if ($today) { 'SemiBold' } else { 'Normal' })
        $t.HorizontalAlignment = 'Center'; $t.Margin = '0,6,0,0'
        [void]$col.Children.Add($t)
        [void]$row.Children.Add($col)
        [void]$said.Add(("$($h.score) " + $(if ($today) { 'today' } elseif ($dt) { 'on ' + (Format-QacDay $dt $true) } else { '' })).Trim())
    }
    $vb = New-Object Windows.Controls.Viewbox
    $vb.StretchDirection = 'DownOnly'; $vb.HorizontalAlignment = 'Right'; $vb.VerticalAlignment = 'Center'
    $vb.Child = $row
    [Windows.Automation.AutomationProperties]::SetName($vb, ('Score ' + ($said -join ', ')))
    [Windows.Controls.Grid]::SetColumn($vb, 1)
    [void]$g.Children.Add($vb)
    $card.Child = $g
    [void]$Panel.Children.Add($card)
}

# History: past checks and update runs, newest first. A check opens to its own report, an update run to what
# it did. Cut: there are older checks than the model has.
function Show-QacHistoryPage($Panel, $Model, [bool]$Cut = $false) {
    $Panel.Children.Clear()
    [void]$Panel.Children.Add((New-QacSignText 'History' 34 '#101828'))
    $list = @()
    if ($Model) { $list = @($Model.history | Where-Object { $_ }) }
    $checks = @($list | Where-Object { "$($_.kind)" -eq 'check' })
    $what = $(if ($Cut) { "Your last $($checks.Count) checks and the updates" } else { 'Every check and update' })
    $s = New-QacWrapText ($what + ' on this computer, newest first. Open a check to see its full report.') 16 '#344054'
    $s.Margin = '0,8,0,0'
    [void]$Panel.Children.Add($s)
    if ($list.Count -eq 0) {
        Add-QacBigCard $Panel (New-QacTile 'clock' 'grey' 64) 'Nothing here yet' 'Your checks and updates will be listed here.' '' (New-QacButton 'Check my computer' $true 'check')
        return
    }
    if ($checks.Count -gt 0) { Add-QacScoreSoFar $Panel $checks $Cut }
    $card = New-QacCard '0'
    $card.Margin = '0,24,0,0'
    Set-QacRoundClip $card
    $sp = New-Object Windows.Controls.StackPanel
    for ($i = 0; $i -lt $list.Count; $i++) {
        $h = $list[$i]
        $isCheck = ("$($h.kind)" -eq 'check')
        $older = $null; $prevCheck = $null
        if ($i + 1 -lt $list.Count) { $older = $list[$i + 1] }
        for ($j = $i + 1; $j -lt $list.Count; $j++) { if ("$($list[$j].kind)" -eq 'check') { $prevCheck = $list[$j]; break } }
        $g = New-Object Windows.Controls.Grid
        Add-QacColumns $g @('Auto', '*', 'Auto', 'Auto')
        $lead = New-Object Windows.Controls.Grid
        $lead.Width = 54; $lead.Margin = '0,0,16,0'; $lead.VerticalAlignment = 'Center'
        if ($isCheck) {
            [void]$lead.Children.Add((New-QacSmallSign $h.score 48 20))
            $title = 'Check'
            if (-not $prevCheck -and -not $Cut) { $title = 'First check' }
            elseif ($older -and "$($older.kind)" -ne 'check') { $title = 'Check after updates' }
        } else {
            $t = New-QacTile 'package' 'green' 40
            $t.HorizontalAlignment = 'Center'
            [void]$lead.Children.Add($t)
            $title = 'Updates'
        }
        [void]$g.Children.Add($lead)
        $tx = New-Object Windows.Controls.StackPanel
        $tx.VerticalAlignment = 'Center'
        [Windows.Controls.Grid]::SetColumn($tx, 1)
        [void]$tx.Children.Add((New-QacWrapText $title 16 '#101828' 'SemiBold'))
        $when = Format-QacWhen "$($h.at)"
        $sub = $when
        if ("$($h.summary)") { if ($sub) { $sub += $script:QacMid }; $sub += "$($h.summary)" }
        $sm = New-QacWrapText $sub 14 '#667085'
        $sm.Margin = '0,2,0,0'
        [void]$tx.Children.Add($sm)
        [void]$g.Children.Add($tx)
        if ($isCheck -and $prevCheck) {
            $d = [int]$h.score - [int]$prevCheck.score
            if ($d -ne 0) {
                $p = New-QacPill $(if ($d -gt 0) { '+' + $d } else { '-' + (-$d) }) $(if ($d -gt 0) { 'good' } else { 'attention' })
                $p.Margin = '12,0,12,0'
                [Windows.Controls.Grid]::SetColumn($p, 2)
                [void]$g.Children.Add($p)
            }
        }
        $go = New-QacIcon 'chevron' 20 '#7D8796'
        $go.VerticalAlignment = 'Center'
        [Windows.Controls.Grid]::SetColumn($go, 3)
        [void]$g.Children.Add($go)
        # A button, so it can be reached and pressed with the keyboard and by assistive tools.
        $btn = New-QacRowButton ($i -eq 0) 84
        $btn.Content = $g
        $btn.Tag = @{ action = $(if ($isCheck) { 'openCheck' } else { 'openRun' }); arg = "$($h.at)" }
        [Windows.Automation.AutomationProperties]::SetAutomationId($btn, ('History-' + "$($h.at)"))
        [Windows.Automation.AutomationProperties]::SetName($btn, ($title + ', ' + $when + ', ' + $(if ($isCheck) { "score $($h.score)" } else { "$($h.summary)" })))
        $btn.Add_Click({ param($s, $e) Invoke-QacAction $s.Tag.action $s.Tag.arg })
        [void]$sp.Children.Add($btn)
    }
    $card.Child = $sp
    [void]$Panel.Children.Add($card)
}

# The way back, at the top of what was opened from History.
function Add-QacBackToHistory($Panel) {
    $b = New-QacButton 'Back to History' $false 'history' '' 'back'
    $b.HorizontalAlignment = 'Left'; $b.Margin = '0,0,0,20'
    [void]$Panel.Children.Add($b)
}

# One update run ($Entry: its line in History): each program and step with the words saved for it (as the Mac
# app lists them), then the technical log, for whoever helps with the PC, while it is kept ($Log).
$script:QacRunSteps = @{ 'restore-point' = 'Restore point'; winget = 'Programs'; office = 'Microsoft Office'; 'windows-updates' = 'Windows updates'; drivers = 'Drivers'; win11 = 'Windows 11' }
function Show-QacRunDetail($Panel, $Entry, $Run, [string]$Log = '') {
    $Panel.Children.Clear()
    Add-QacBackToHistory $Panel
    [void]$Panel.Children.Add((New-QacSignText 'Updates' 34 '#101828'))
    $s = New-QacWrapText ((Format-QacWhen "$($Entry.at)") + $script:QacMid + $Entry.summary) 16 '#344054'
    $s.Margin = '0,8,0,0'
    [void]$Panel.Children.Add($s)
    [void]$Panel.Children.Add((New-QacHeading 'What was done'))
    $rows = New-Object System.Collections.ArrayList
    foreach ($p in @($Run.programs | Where-Object { $_ })) { [void]$rows.Add(@("$($p.name)", "$($p.message)", "$($p.result)")) }
    foreach ($x in @($Run.steps | Where-Object { $_ })) {
        $n = $script:QacRunSteps["$($x.key)"]
        [void]$rows.Add(@($(if ($n) { $n } else { "$($x.key)" }), "$($x.message)", "$($x.state)"))
    }
    if ($Run.restartNeeded) { [void]$rows.Add(@('Restart', 'The computer needed a restart to finish.', '')) }
    if (-not $rows.Count) { [void]$rows.Add(@('Nothing was changed in this update.', '', '')) }
    $card = New-QacCard '0'
    $sp = New-Object Windows.Controls.StackPanel
    foreach ($r in $rows) {
        $b = New-Object Windows.Controls.Border
        $b.Padding = '22,14,22,14'
        if ($sp.Children.Count) { $b.BorderBrush = Get-Brush '#EAECF0'; $b.BorderThickness = '0,1,0,0' }
        $g = New-Object Windows.Controls.Grid
        Add-QacColumns $g @('Auto', '*')
        $d = New-QacDot $(if ($r[2] -eq 'done') { 'good' } elseif ($r[2] -eq 'failed') { 'attention' } else { 'info' }) 20
        $d.Margin = '0,1,14,0'; $d.VerticalAlignment = 'Top'
        [void]$g.Children.Add($d)
        $tx = New-Object Windows.Controls.StackPanel
        [Windows.Controls.Grid]::SetColumn($tx, 1)
        [void]$tx.Children.Add((New-QacWrapText $r[0] 15 '#101828' 'SemiBold'))
        $m = $(if ($r[1]) { $r[1] } elseif ($r[2] -eq 'failed') { 'It could not be finished.' } else { '' })
        if ($m) { $t = New-QacWrapText $m 14 '#667085'; $t.Margin = '0,2,0,0'; [void]$tx.Children.Add($t) }
        [void]$g.Children.Add($tx)
        $b.Child = $g
        [void]$sp.Children.Add($b)
    }
    $card.Child = $sp
    [void]$Panel.Children.Add($card)
    if (-not $Log) { return }
    $lt = New-Object Windows.Controls.TextBlock
    $lt.FontSize = 14; $lt.Margin = '2,14,0,0'
    $hl = New-Object Windows.Documents.Hyperlink
    [void]$hl.Inlines.Add('Technical log')
    $hl.Foreground = Get-Brush '#344054'
    $hl.Tag = "$($Entry.at)"
    [Windows.Automation.AutomationProperties]::SetAutomationId($hl, ('Log-' + $hl.Tag))
    $hl.Add_Click({ param($s, $e) Invoke-QacAction 'openLog' $s.Tag })
    [void]$lt.Inlines.Add($hl)
    [void]$Panel.Children.Add($lt)
}

# One past check's own report, with a way back.
function Show-QacCheckDetail($Panel, $Model) {
    $Panel.Children.Clear()
    Add-QacBackToHistory $Panel
    if (-not $Model) { return }
    Add-QacHero $Panel $Model $false
    Add-QacChanges $Panel $Model
    Add-QacAttention $Panel $Model
    Add-QacOptional $Panel $Model
    Add-QacSections $Panel $Model "$($Model.lastChecked)"
}

# ----------------------------------------------------------- the saved report --

function ConvertTo-QacWrapped([string]$Text, [int]$Width, [string]$Indent) {
    $out = @()
    $line = ''
    foreach ($w in ($Text -split '\s+')) {
        if (-not $w) { continue }
        if ($line.Length -gt 0 -and ($line.Length + 1 + $w.Length) -gt $Width) { $out += ($Indent + $line); $line = $w }
        elseif ($line.Length -eq 0) { $line = $w } else { $line += ' ' + $w }
    }
    if ($line.Length -gt 0) { $out += ($Indent + $line) }
    return $out
}

# The report as a clean plain-text page (Notepad, or any printer): readable with nothing else.
function ConvertTo-QacReportText($Model) {
    $nl = "`r`n"
    $L = New-Object System.Collections.ArrayList
    $rule = '-' * 78
    [void]$L.Add('GUARD & GUIDE')
    [void]$L.Add('Computer report')
    [void]$L.Add($rule)
    if ($Model.computer -and $Model.computer.name) { [void]$L.Add("Computer:      $($Model.computer.name)") }
    if ($Model.computer -and $Model.computer.model) { [void]$L.Add("Model:         $($Model.computer.model)") }
    if ($Model.computer -and $Model.computer.os) { [void]$L.Add("Windows:       $($Model.computer.os)") }
    [void]$L.Add('Checked:       ' + (Format-QacLong "$($Model.lastChecked)"))
    [void]$L.Add($rule)
    # What the marks below mean.
    [void]$L.Add('[X] to fix   [!] needs a look   [OK] good   [i] good to know   [?] not known')
    [void]$L.Add('')
    [void]$L.Add("SCORE: $($Model.score) out of 100 (grade $($Model.grade))")
    foreach ($x in (ConvertTo-QacWrapped "$($Model.headline)" 76 '')) { [void]$L.Add($x) }
    # The same sentence as the screen: how many things need attention, then what holds the score back.
    foreach ($x in (ConvertTo-QacWrapped (Get-QacHeroSentence (@($Model.attention | Where-Object { $_ }).Count) $Model.heldDownBy) 76 '')) { [void]$L.Add($x) }
    [void]$L.Add('')
    $ch = $Model.changes
    if ($ch) {
        [void]$L.Add('WHAT CHANGED SINCE ' + (Format-QacShort "$($ch.from)").ToUpper())
        [void]$L.Add("  Score: $($ch.scoreBefore) -> $($ch.scoreAfter)")
        # Each is a whole sentence: "Fixed: Firewall", "New: Firewall is off", "Done: Removed CCleaner".
        foreach ($grp in @(@('fixed', 'Fixed'), @('better', 'Better'), @('nowCounted', 'Now in the score'), @('newProblems', 'New'), @('worse', 'Worse'), @('leftAlone', 'Left as they are, by choice'), @('notCounted', 'Not in the score this time'), @('updated', 'Done'))) {
            foreach ($it in @($ch.($grp[0]) | Where-Object { $_ })) { foreach ($x in (ConvertTo-QacWrapped ($grp[1] + ': ' + $it) 74 '  ')) { [void]$L.Add($x) } }
        }
        [void]$L.Add('')
    }
    [void]$L.Add('WHAT NEEDS YOUR ATTENTION')
    $att = @($Model.attention)
    if ($att.Count -eq 0) { [void]$L.Add('  Nothing needs your attention.') }
    $n = 0
    foreach ($a in $att) {
        $n++
        $mark = '[!]'; if ($a.status -eq 'fail') { $mark = '[X]' }
        foreach ($x in (ConvertTo-QacWrapped ("$n. $mark $($a.title)") 74 '  ')) { [void]$L.Add($x) }
        $tx = Get-QacTexts $a
        if ($tx.detail) { foreach ($x in (ConvertTo-QacWrapped $tx.detail 70 '       ')) { [void]$L.Add($x) } }
        if ($tx.explain) { foreach ($x in (ConvertTo-QacWrapped $tx.explain 70 '       ')) { [void]$L.Add($x) } }
        if ($a.action) { foreach ($x in (ConvertTo-QacWrapped ('What to do: ' + $a.action) 70 '       ')) { [void]$L.Add($x) } }
        [void]$L.Add('')
    }
    $opt = @($Model.optional | Where-Object { $_ })
    if ($opt.Count -gt 0) {
        [void]$L.Add('')
        [void]$L.Add('OPTIONAL EXTRA STEPS (they do not change the score)')
        foreach ($a in $opt) {
            # (Some details are empty: then the title alone, never a bare "Title:".)
            $line = '- ' + $a.title
            if ("$($a.detail)".Trim() -ne '') { $line += ': ' + $a.detail }
            foreach ($x in (ConvertTo-QacWrapped $line 74 '  ')) { [void]$L.Add($x) }
            if ($a.action) { foreach ($x in (ConvertTo-QacWrapped ('If you want to: ' + $a.action) 70 '       ')) { [void]$L.Add($x) } }
        }
        [void]$L.Add('')
    }
    [void]$L.Add('')
    [void]$L.Add('FULL REPORT')
    [void]$L.Add($rule)
    foreach ($s in @($Model.sections)) {
        [void]$L.Add('')
        [void]$L.Add("$($s.title)".ToUpper())
        foreach ($it in @($s.items)) {
            $mark = @{ pass = '[OK]'; warn = '[!] '; fail = '[X] '; info = '[i] ' }["$($it.status)"]
            if (-not $mark) { $mark = '[?] ' }
            $tl = @(ConvertTo-QacWrapped ("$($it.title)") 70 '       ')
            if ($tl.Count -gt 0) { $tl[0] = '  ' + $mark + ' ' + $tl[0].Substring(7) }
            foreach ($x in $tl) { [void]$L.Add($x) }
            if ($it.detail -and -not (Test-QacInTitle "$($it.title)" "$($it.detail)")) { foreach ($x in (ConvertTo-QacWrapped "$($it.detail)" 70 '       ')) { [void]$L.Add($x) } }
            if ($it.action -and ($it.status -eq 'warn' -or $it.status -eq 'fail')) { foreach ($x in (ConvertTo-QacWrapped ('What to do: ' + $it.action) 70 '       ')) { [void]$L.Add($x) } }
        }
    }
    $fl = @($Model.programs.flagged)
    if ($fl.Count -gt 0) {
        [void]$L.Add('')
        [void]$L.Add('PROGRAMS TO LOOK AT')
        foreach ($p in $fl) {
            $tl = @(ConvertTo-QacWrapped (Get-QacProgramName $p) 70 '       ')
            if ($tl.Count -gt 0) { $tl[0] = '  -    ' + $tl[0].Substring(7) }
            foreach ($x in $tl) { [void]$L.Add($x) }
            # The verdict's advice as the screen shows it ("Consider removing it. ..."), then why.
            $why = Get-QacProgramWhy $p
            if ($why) { foreach ($x in (ConvertTo-QacWrapped $why 70 '       ')) { [void]$L.Add($x) } }
        }
    }
    [void]$L.Add('')
    [void]$L.Add($rule)
    foreach ($x in (ConvertTo-QacWrapped ('Made by Guard & Guide ' + $script:QacVersion + ' on this computer. This report was not sent to anyone. The score is Guard & Guide''s own.') 76 '')) { [void]$L.Add($x) }
    return ($L -join $nl) + $nl
}
