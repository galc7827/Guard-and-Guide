# Computer Check-Up Kit: small WPF helpers shared by the start window (StartWindow.ps1) and
# the update window (UpdateWindow.ps1): themes, brushes, text, Segoe MDL2 glyphs and status circles.
# Dot-sourced after PresentationFramework is loaded.

# Themes. The kit's own windows keep their look (no theme). The QAC Computer Guardian app turns
# on its own (Set-KitTheme 'qac') before it builds the update screens inside its window: then every
# colour given to Get-Brush, and every colour and heading font in a window's XAML passed through
# ConvertTo-KitThemed, is swapped for the QAC street-sign look (docs\DESIGN.md). Kept when this file
# is loaded again (UpdateWindow.ps1 loads it once more).
$script:KitThemes = @{
    qac = @{
        font = 'Bahnschrift, Segoe UI Variable Display, Segoe UI'
        colors = @{
            '#2563EB' = '#0E5C3A'; '#1D4ED8' = '#0A4A2E'; '#1E40AF' = '#083B25'; '#B2CCFF' = '#9DBBAA'; '#3B82F6' = '#13704A'
            '#EFF4FF' = '#E6F0EA'; '#D1E0FF' = '#C9DDD1'; '#1E3A8A' = '#0A4A2E'; '#84ADFF' = '#6FA88A'; '#DCE6FB' = '#E8EBE5'
            '#F5F8FF' = '#F2F7F3'; '#C7D7FE' = '#B9D3C3'; '#175CD3' = '#0E5C3A'
            '#12B76A' = '#15803D'; '#F79009' = '#D97706'; '#F04438' = '#B42318'; '#067647' = '#166534'; '#027A48' = '#166534'
            '#ECFDF3' = '#E7F3EB'; '#ABEFC6' = '#BFE0CB'
            '#101828' = '#15201A'; '#344054' = '#36413A'; '#475467' = '#4F5B53'; '#667085' = '#5E6A62'; '#98A2B3' = '#7A857D'
            '#D0D5DD' = '#C5CCC3'; '#E4E7EC' = '#E2E5DE'; '#EAECF0' = '#EEF0EB'; '#F2F4F7' = '#EEF0EB'; '#F9FAFB' = '#FAFBF8'
            '#F4F5F7' = '#F4F5F1'; '#CDD2D9' = '#C5CCC3'; '#C2C8D0' = '#B5BDB3'; '#66101828' = '#6615201A'
            '#FFFAEB' = '#FFF7E8'; '#FEDF89' = '#F1D29A'; '#93370D' = '#8A4500'; '#B54708' = '#8A4500'
            '#FEF3F2' = '#FBE4E1'; '#E31B54' = '#B42318'; '#C01048' = '#9F1F14'
            '#C4320A' = '#8A4500'; '#FEF6EE' = '#FCEFD9'; '#5925DC' = '#1D4F91'; '#F4F3FF' = '#E6EEF9'; '#026AA2' = '#1D4F91'; '#F0F9FF' = '#E6EEF9'
            '#3538CD' = '#0E5C3A'; '#B93815' = '#8A4500'; '#C11574' = '#4F5B53'; '#FDF2FA' = '#EEF0EB'; '#FEFBE8' = '#FDF0D5'; '#A15C07' = '#8A4500'
            '#EC4899' = '#1D5FB4'; '#8B5CF6' = '#B45309'; '#06B6D4' = '#13704A'
        }
    }
}
if ($null -eq $script:KitTheme) { $script:KitTheme = '' }
function Set-KitTheme([string]$Name) {
    if ($Name -and -not $script:KitThemes.ContainsKey($Name)) { $Name = '' }
    $script:KitTheme = $Name
    $script:BrushCache = @{}
}

# A colour as the theme has it (the same colour with no theme, or one the theme leaves alone).
function Get-KitColor([string]$Hex) {
    if (-not $script:KitTheme) { return $Hex }
    $map = $script:KitThemes[$script:KitTheme].colors
    if ($map.ContainsKey($Hex)) { return $map[$Hex] }
    return $Hex
}

# A window's XAML in the theme: its colours, and its heading font.
function ConvertTo-KitThemed([string]$Xaml) {
    if (-not $script:KitTheme) { return $Xaml }
    $out = [regex]::Replace($Xaml, '#[0-9A-Fa-f]{8}(?![0-9A-Fa-f])|#[0-9A-Fa-f]{6}(?![0-9A-Fa-f])', { param($m) Get-KitColor $m.Value })
    return $out.Replace('FontFamily="Segoe UI Variable Display, Segoe UI"', ('FontFamily="' + $script:KitThemes[$script:KitTheme].font + '"'))
}

$script:BrushCache = @{}
function Get-Brush([string]$Hex) {
    if (-not $script:BrushCache.ContainsKey($Hex)) {
        $b = (New-Object Windows.Media.BrushConverter).ConvertFromString((Get-KitColor $Hex))
        $b.Freeze()
        $script:BrushCache[$Hex] = $b
    }
    return $script:BrushCache[$Hex]
}

function New-Text([string]$Text, [double]$Size = 13, [string]$Color = '#101828', [string]$Weight = 'Normal') {
    $t = New-Object Windows.Controls.TextBlock
    $t.Text = $Text
    $t.FontSize = $Size
    $t.Foreground = Get-Brush $Color
    $t.FontWeight = $Weight
    return $t
}

function New-Glyph([string]$Code, [double]$Size, [string]$Color) {
    $t = New-Object Windows.Controls.TextBlock
    $t.Text = [string][char][Convert]::ToInt32($Code, 16)
    $t.FontFamily = 'Segoe MDL2 Assets'
    $t.FontSize = $Size
    $t.Foreground = Get-Brush $Color
    $t.HorizontalAlignment = 'Center'
    $t.VerticalAlignment = 'Center'
    return $t
}

# A status circle: pending, running (spinner), done, attention, failed, skipped, or opened (handed
# over to another window that is still running, such as Windows 11 setup).
function New-StatusIcon([string]$State, [double]$Size = 22) {
    $g = New-Object Windows.Controls.Grid
    $g.Width = $Size + 2
    $g.Height = $Size + 2
    $c = ($Size + 2) / 2
    $r = $Size / 2
    switch ($State) {
        'running' {
            $track = New-Object Windows.Shapes.Ellipse
            $track.Width = $Size; $track.Height = $Size
            $track.Stroke = Get-Brush '#DCE6FB'
            $track.StrokeThickness = [Math]::Max(2.5, $Size / 9)
            [void]$g.Children.Add($track)
            $arc = New-Object Windows.Shapes.Path
            $half = $track.StrokeThickness / 2
            $rr = $r - $half
            $arc.Data = [Windows.Media.Geometry]::Parse(('M {0},{1} A {2},{2} 0 0 1 {3},{4}' -f $c, ($c - $rr), $rr, ($c + $rr), $c).Replace(',', ' ').Replace('  ', ' '))
            $arc.Stroke = Get-Brush '#2563EB'
            $arc.StrokeThickness = $track.StrokeThickness
            $arc.StrokeStartLineCap = 'Round'
            $arc.StrokeEndLineCap = 'Round'
            $rt = New-Object Windows.Media.RotateTransform(0, $c, $c)
            $arc.RenderTransform = $rt
            $anim = New-Object Windows.Media.Animation.DoubleAnimation(0, 360, (New-Object Windows.Duration([TimeSpan]::FromSeconds(0.9))))
            $anim.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever
            $rt.BeginAnimation([Windows.Media.RotateTransform]::AngleProperty, $anim)
            [void]$g.Children.Add($arc)
        }
        'pending' {
            $e = New-Object Windows.Shapes.Ellipse
            $e.Width = $Size; $e.Height = $Size
            $e.Stroke = Get-Brush '#D0D5DD'
            $e.StrokeThickness = 2
            [void]$g.Children.Add($e)
        }
        default {
            $fill = '#12B76A'; $glyph = 'E73E'
            if ($State -eq 'attention') { $fill = '#F79009'; $glyph = $null }
            if ($State -eq 'failed') { $fill = '#F04438'; $glyph = 'E711' }
            if ($State -eq 'skipped') { $fill = '#98A2B3'; $glyph = 'E738' }
            if ($State -eq 'opened') { $fill = '#2563EB'; $glyph = 'E8A7' }
            $e = New-Object Windows.Shapes.Ellipse
            $e.Width = $Size; $e.Height = $Size
            $e.Fill = Get-Brush $fill
            [void]$g.Children.Add($e)
            if ($glyph) { [void]$g.Children.Add((New-Glyph $glyph ([Math]::Round($Size * 0.45)) '#FFFFFF')) }
            else { $t = New-Text '!' ([Math]::Round($Size * 0.6)) '#FFFFFF' 'Bold'; $t.HorizontalAlignment = 'Center'; $t.VerticalAlignment = 'Center'; [void]$g.Children.Add($t) }
        }
    }
    return $g
}

# The kit's own place on the taskbar. Without it Windows shows these windows as PowerShell, with
# PowerShell's icon. Set when this file is loaded, before any window is made.
$script:KitAppId = 'ComputerCheckUpKit.CheckUp'
function Set-KitTaskbarId {
    try {
        if (-not ('CheckupKit.Taskbar' -as [type])) {
            Add-Type -Namespace CheckupKit -Name Taskbar -ErrorAction Stop -MemberDefinition '[DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string id); [DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern int GetCurrentProcessExplicitAppUserModelID(out string id);'
        }
        [void][CheckupKit.Taskbar]::SetCurrentProcessExplicitAppUserModelID($script:KitAppId)
    } catch {}
}
Set-KitTaskbarId

# The kit's icon for the title bar and taskbar: the launcher's icon file in the repository
# (tools\launcher, beside kit\), read whole so it is not held open. Without the file, a blue tile with a white check-up line is drawn.
function New-KitIcon {
    try {
        $ico = [IO.Path]::GetFullPath([IO.Path]::Combine($PSScriptRoot, '..\..\tools\launcher\app.ico'))
        if ([IO.File]::Exists($ico)) {
            $ms = New-Object IO.MemoryStream(, [IO.File]::ReadAllBytes($ico))
            $decoder = [Windows.Media.Imaging.BitmapDecoder]::Create($ms, 'None', 'OnLoad')
            return $decoder.Frames[0]
        }
    } catch {}
    $dv = New-Object Windows.Media.DrawingVisual
    $dc = $dv.RenderOpen()
    $top = [Windows.Media.Color]::FromRgb(0x3B, 0x82, 0xF6)
    $bottom = [Windows.Media.Color]::FromRgb(0x1D, 0x4E, 0xD8)
    $fill = New-Object Windows.Media.LinearGradientBrush($top, $bottom, 45)
    $dc.DrawRoundedRectangle($fill, $null, (New-Object Windows.Rect(2, 2, 60, 60)), 14, 14)
    $pen = New-Object Windows.Media.Pen([Windows.Media.Brushes]::White, 5)
    $pen.StartLineCap = 'Round'; $pen.EndLineCap = 'Round'; $pen.LineJoin = 'Round'
    $dc.DrawGeometry($null, $pen, [Windows.Media.Geometry]::Parse('M 13 33 L 23 33 L 28 22 L 35 44 L 40 33 L 51 33'))
    $dc.Close()
    $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap(64, 64, 96, 96, [Windows.Media.PixelFormats]::Pbgra32)
    $bmp.Render($dv)
    $bmp.Freeze()
    return $bmp
}

# ------------------------------------------------------------------- motion --
# Short, quiet animations that make the windows feel alive: things fade in and rise into place,
# status circles pop, bars ease, the "all done" check draws itself. Each one is quick (well under
# half a second) and never holds anything up. They are off when Windows' "Show animations in
# Windows" is off (reduce motion), for pictures (-Preview) and in tests (KIT_NO_MOTION=1): then
# everything is simply shown as it ends. Every animation ends with the element exactly as it would
# be without one (FillBehavior Stop on the element's own final values).
if ($null -eq $script:KitMotion) {
    $script:KitMotion = $true
    try { $script:KitMotion = [bool][Windows.SystemParameters]::ClientAreaAnimation } catch {}
    # KIT_MOTION=1 shows the motion on a PC that has it turned off (development only).
    if ($env:KIT_NO_MOTION -eq '1') { $script:KitMotion = $false }
    elseif ($env:KIT_MOTION -eq '1') { $script:KitMotion = $true }
}
function Test-KitMotion { return [bool]$script:KitMotion }

function New-KitEase([string]$Kind = 'out') {
    if ($Kind -eq 'back') { $e = New-Object Windows.Media.Animation.BackEase; $e.Amplitude = 0.45 }
    else { $e = New-Object Windows.Media.Animation.CubicEase }
    $e.EasingMode = [Windows.Media.Animation.EasingMode]::EaseOut
    return $e
}

# From (held while it waits) to To, after Delay ms, over Ms ms; then the element's own value again.
function New-KitKeys([double]$From, [double]$To, [int]$Delay, [int]$Ms, [string]$Ease = 'out') {
    $a = New-Object Windows.Media.Animation.DoubleAnimationUsingKeyFrames
    [void]$a.KeyFrames.Add((New-Object Windows.Media.Animation.DiscreteDoubleKeyFrame($From, [Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::Zero))))
    if ($Delay -gt 0) { [void]$a.KeyFrames.Add((New-Object Windows.Media.Animation.DiscreteDoubleKeyFrame($From, [Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::FromMilliseconds($Delay))))) }
    [void]$a.KeyFrames.Add((New-Object Windows.Media.Animation.EasingDoubleKeyFrame($To, [Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::FromMilliseconds($Delay + $Ms)), (New-KitEase $Ease))))
    $a.FillBehavior = [Windows.Media.Animation.FillBehavior]::Stop
    return $a
}

# The element's own move or scale transform, made when it has none (else $null: left alone).
function Get-KitTransform($El, [string]$Kind) {
    $rt = $El.RenderTransform
    if ($Kind -eq 'move' -and $rt -is [Windows.Media.TranslateTransform] -and -not $rt.IsFrozen) { return $rt }
    if ($Kind -eq 'scale' -and $rt -is [Windows.Media.ScaleTransform] -and -not $rt.IsFrozen) { return $rt }
    if ($null -ne $rt -and -not ($rt -is [Windows.Media.MatrixTransform] -and $rt.Matrix.IsIdentity)) { return $null }
    if ($Kind -eq 'move') { $t = New-Object Windows.Media.TranslateTransform }
    else { $t = New-Object Windows.Media.ScaleTransform; $El.RenderTransformOrigin = New-Object Windows.Point(0.5, 0.5) }
    $El.RenderTransform = $t
    return $t
}

# Motion starts when its element is first shown (its Loaded event, which comes just before it is
# drawn), so what is built before the window opens still moves when the window appears.
$script:KitWait = New-Object 'System.Collections.Generic.Dictionary[object,object]'
function Start-KitAnimation($El, $Target, $Prop, $Anim) {
    if ($El.IsLoaded) { $Target.BeginAnimation($Prop, $Anim); return }
    Add-KitWaiting $El @{ target = $Target; prop = $Prop; anim = $Anim }
}

function Add-KitWaiting($El, $Item) {
    if (-not $script:KitWait.ContainsKey($El)) {
        $script:KitWait[$El] = New-Object System.Collections.ArrayList
        $El.Add_Loaded({ param($s, $e) Start-KitWaiting $s })
    }
    [void]$script:KitWait[$El].Add($Item)
}

function Start-KitWaiting($El) {
    if (-not $script:KitWait.ContainsKey($El)) { return }
    $list = $script:KitWait[$El]
    [void]$script:KitWait.Remove($El)
    foreach ($x in $list) {
        if ($x.timer) { $x.timer.Tag.start = [DateTime]::UtcNow.AddMilliseconds($x.timer.Tag.delay); $x.timer.Start() }
        else { $x.target.BeginAnimation($x.prop, $x.anim) }
    }
}

# Fades an element in and lifts it into place from Rise pixels below, after Delay ms.
function Invoke-KitFadeIn($El, [int]$Delay = 0, [double]$Rise = 12, [int]$Ms = 300) {
    if (-not $script:KitMotion -or $null -eq $El) { return }
    Start-KitAnimation $El $El ([Windows.UIElement]::OpacityProperty) (New-KitKeys 0 1 $Delay $Ms)
    if ($Rise -ne 0) {
        $t = Get-KitTransform $El 'move'
        if ($t) { Start-KitAnimation $El $t ([Windows.Media.TranslateTransform]::YProperty) (New-KitKeys $Rise 0 $Delay ($Ms + 60)) }
    }
}

# A small "pop": grows from smaller with a little overshoot (status circles, ticks, badges).
function Invoke-KitPop($El, [int]$Delay = 0, [int]$Ms = 380, [double]$From = 0.4) {
    if (-not $script:KitMotion -or $null -eq $El) { return }
    Start-KitAnimation $El $El ([Windows.UIElement]::OpacityProperty) (New-KitKeys 0 1 $Delay 120)
    $t = Get-KitTransform $El 'scale'
    if ($t) {
        Start-KitAnimation $El $t ([Windows.Media.ScaleTransform]::ScaleXProperty) (New-KitKeys $From 1 $Delay $Ms 'back')
        Start-KitAnimation $El $t ([Windows.Media.ScaleTransform]::ScaleYProperty) (New-KitKeys $From 1 $Delay $Ms 'back')
    }
}

# A panel's children come in one after another (Step ms apart); after the first Max, the rest
# come in together.
function Invoke-KitStagger($Panel, [int]$Step = 35, [int]$Max = 10, [int]$Start = 0) {
    if (-not $script:KitMotion -or $null -eq $Panel) { return }
    $i = 0
    foreach ($c in @($Panel.Children)) {
        if ($c.Visibility -ne 'Visible') { continue }
        if ($i -lt $Max) { Invoke-KitFadeIn $c ($Start + $i * $Step) }
        else { Invoke-KitFadeIn $c ($Start + $Max * $Step) 0 }
        $i++
    }
}

# Calls OnFrame with progress 0..1 (eased) for Ms ms after Delay ms, ending exactly at 1. Without
# motion it is called once, with 1. StartOn: an element; the time starts when it is first shown.
function Start-KitTween([int]$Ms, [scriptblock]$OnFrame, $State, [int]$Delay = 0, $StartOn = $null) {
    if (-not $script:KitMotion) { & $OnFrame 1.0 $State; return }
    & $OnFrame 0.0 $State
    $t = New-Object Windows.Threading.DispatcherTimer([Windows.Threading.DispatcherPriority]::Render)
    $t.Interval = [TimeSpan]::FromMilliseconds(15)
    $t.Tag = @{ start = [DateTime]::UtcNow.AddMilliseconds($Delay); delay = $Delay; ms = [double][Math]::Max(1, $Ms); frame = $OnFrame; state = $State }
    $t.Add_Tick({
        param($s, $e)
        $g = $s.Tag
        $p = ([DateTime]::UtcNow - $g.start).TotalMilliseconds / $g.ms
        if ($p -lt 0) { return }
        if ($p -ge 1) { $s.Stop(); $p = 1.0 }
        $q = 1 - [Math]::Pow(1 - $p, 3)
        try { & $g.frame $q $g.state } catch { $s.Stop() }
    })
    if ($StartOn -and -not $StartOn.IsLoaded) { Add-KitWaiting $StartOn @{ timer = $t }; return }
    $t.Start()
}

# Moves a bar's fill to a new width: eased with motion, at once without (or when Now).
function Set-KitWidth($El, [double]$Width, [bool]$Now = $false) {
    if (-not $script:KitMotion -or $Now) {
        $El.BeginAnimation([Windows.FrameworkElement]::WidthProperty, $null)
        $El.Width = $Width
        return
    }
    $from = $El.ActualWidth
    if ([double]::IsNaN($from) -or $from -lt 0) { $from = 0 }
    $El.Width = $Width
    if ([Math]::Abs($from - $Width) -lt 0.5) { return }
    $a = New-Object Windows.Media.Animation.DoubleAnimation($from, $Width, (New-Object Windows.Duration([TimeSpan]::FromMilliseconds(380))))
    $a.EasingFunction = New-KitEase
    $a.FillBehavior = [Windows.Media.Animation.FillBehavior]::Stop
    $El.BeginAnimation([Windows.FrameworkElement]::WidthProperty, $a)
}

# A soft ring that grows and fades behind a running icon, over and over (nothing without motion).
function New-KitPulse([double]$Size, [string]$Color = '#2563EB') {
    if (-not $script:KitMotion) { return $null }
    $e = New-Object Windows.Shapes.Ellipse
    $e.Width = $Size; $e.Height = $Size
    $e.Fill = Get-Brush $Color
    $e.IsHitTestVisible = $false
    $e.Opacity = 0
    $e.HorizontalAlignment = 'Center'; $e.VerticalAlignment = 'Center'
    $t = Get-KitTransform $e 'scale'
    $d = New-Object Windows.Duration([TimeSpan]::FromMilliseconds(1700))
    foreach ($p in @([Windows.Media.ScaleTransform]::ScaleXProperty, [Windows.Media.ScaleTransform]::ScaleYProperty)) {
        $a = New-Object Windows.Media.Animation.DoubleAnimation(1.0, 1.5, $d)
        $a.EasingFunction = New-KitEase
        $a.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever
        $t.BeginAnimation($p, $a)
    }
    $o = New-Object Windows.Media.Animation.DoubleAnimation(0.22, 0.0, $d)
    $o.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever
    $e.BeginAnimation([Windows.UIElement]::OpacityProperty, $o)
    return $e
}

# The big "all done" mark: a green circle that pops, and a white check that draws itself in.
function New-KitDoneMark([double]$Size = 54) {
    $g = New-Object Windows.Controls.Grid
    $g.Width = $Size + 2; $g.Height = $Size + 2
    $e = New-Object Windows.Shapes.Ellipse
    $e.Width = $Size; $e.Height = $Size
    $e.Fill = Get-Brush '#12B76A'
    [void]$g.Children.Add($e)
    $o = 1.0
    $pts = @(@((0.29 * $Size + $o), (0.52 * $Size + $o)), @((0.44 * $Size + $o), (0.67 * $Size + $o)), @((0.72 * $Size + $o), (0.37 * $Size + $o)))
    $inv = [Globalization.CultureInfo]::InvariantCulture
    $p = New-Object Windows.Shapes.Path
    $p.Data = [Windows.Media.Geometry]::Parse(('M {0} {1} L {2} {3} L {4} {5}' -f $pts[0][0].ToString($inv), $pts[0][1].ToString($inv), $pts[1][0].ToString($inv), $pts[1][1].ToString($inv), $pts[2][0].ToString($inv), $pts[2][1].ToString($inv)))
    $p.Stroke = Get-Brush '#FFFFFF'
    $p.StrokeThickness = [Math]::Max(2.5, $Size * 0.085)
    $p.StrokeStartLineCap = 'Round'; $p.StrokeEndLineCap = 'Round'; $p.StrokeLineJoin = 'Round'
    $p.IsHitTestVisible = $false
    [void]$g.Children.Add($p)
    [Windows.Automation.AutomationProperties]::SetName($g, 'Done')
    if ($script:KitMotion) {
        $len = 0.0
        for ($i = 1; $i -lt 3; $i++) { $len += [Math]::Sqrt([Math]::Pow($pts[$i][0] - $pts[$i - 1][0], 2) + [Math]::Pow($pts[$i][1] - $pts[$i - 1][1], 2)) }
        $units = $len / $p.StrokeThickness + 1
        $dash = New-Object Windows.Media.DoubleCollection
        $dash.Add($units); $dash.Add($units)
        $p.StrokeDashArray = $dash
        $p.BeginAnimation([Windows.Shapes.Shape]::StrokeDashOffsetProperty, (New-KitKeys $units 0 200 340))
        Invoke-KitPop $e 0 420 0.5
    }
    return $g
}

# A short, light burst of confetti from the middle of a small element (once; nothing stays). Only
# for a real success, and nothing at all without motion.
function Add-KitCelebration($Target) {
    if (-not $script:KitMotion -or $null -eq $Target) { return }
    $cv = New-Object Windows.Controls.Canvas
    $cv.IsHitTestVisible = $false
    $cv.ClipToBounds = $false
    [Windows.Controls.Panel]::SetZIndex($cv, -1)
    $w = [double]$Target.Width; $h = [double]$Target.Height
    if ([double]::IsNaN($w) -or $w -le 0) { $w = 60 }
    if ([double]::IsNaN($h) -or $h -le 0) { $h = 60 }
    $colors = @('#2563EB', '#12B76A', '#F79009', '#EC4899', '#8B5CF6', '#06B6D4')
    $rnd = New-Object Random
    $n = 18
    for ($i = 0; $i -lt $n; $i++) {
        $angle = ($i * 360.0 / $n + $rnd.Next(-9, 10)) * [Math]::PI / 180
        $dist = 42 + $rnd.Next(0, 30)
        if ($i % 3 -eq 0) { $piece = New-Object Windows.Shapes.Ellipse; $piece.Width = 6; $piece.Height = 6 }
        else { $piece = New-Object Windows.Shapes.Rectangle; $piece.Width = 5; $piece.Height = 9; $piece.RadiusX = 1.5; $piece.RadiusY = 1.5 }
        $piece.Fill = Get-Brush $colors[$i % $colors.Count]
        $piece.Opacity = 0
        [Windows.Controls.Canvas]::SetLeft($piece, $w / 2 - 3)
        [Windows.Controls.Canvas]::SetTop($piece, $h / 2 - 4)
        $rot = New-Object Windows.Media.RotateTransform
        $mv = New-Object Windows.Media.TranslateTransform
        $tg = New-Object Windows.Media.TransformGroup
        $tg.Children.Add($rot); $tg.Children.Add($mv)
        $piece.RenderTransform = $tg
        $piece.RenderTransformOrigin = New-Object Windows.Point(0.5, 0.5)
        $delay = 120 + $rnd.Next(0, 80)
        $mv.BeginAnimation([Windows.Media.TranslateTransform]::XProperty, (New-KitKeys 0 ([Math]::Cos($angle) * $dist) $delay 820))
        $mv.BeginAnimation([Windows.Media.TranslateTransform]::YProperty, (New-KitKeys 0 ([Math]::Sin($angle) * $dist + 16) $delay 900))
        $rot.BeginAnimation([Windows.Media.RotateTransform]::AngleProperty, (New-KitKeys 0 ($rnd.Next(180, 540)) $delay 900))
        $fade = New-Object Windows.Media.Animation.DoubleAnimationUsingKeyFrames
        [void]$fade.KeyFrames.Add((New-Object Windows.Media.Animation.DiscreteDoubleKeyFrame(0, [Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::Zero))))
        [void]$fade.KeyFrames.Add((New-Object Windows.Media.Animation.DiscreteDoubleKeyFrame(1, [Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::FromMilliseconds($delay)))))
        [void]$fade.KeyFrames.Add((New-Object Windows.Media.Animation.LinearDoubleKeyFrame(1, [Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::FromMilliseconds($delay + 520)))))
        [void]$fade.KeyFrames.Add((New-Object Windows.Media.Animation.LinearDoubleKeyFrame(0, [Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::FromMilliseconds($delay + 900)))))
        $fade.FillBehavior = [Windows.Media.Animation.FillBehavior]::Stop
        $piece.BeginAnimation([Windows.UIElement]::OpacityProperty, $fade)
        [void]$cv.Children.Add($piece)
    }
    [void]$Target.Children.Add($cv)
    # Taken away again once it has finished.
    $t = New-Object Windows.Threading.DispatcherTimer
    $t.Interval = [TimeSpan]::FromMilliseconds(1400)
    $t.Tag = @{ host = $Target; canvas = $cv }
    $t.Add_Tick({ param($s, $e) $s.Stop(); try { $s.Tag.host.Children.Remove($s.Tag.canvas) } catch {} })
    $t.Start()
}

# A light press on any button: it dips a little and comes back. Once per program.
function Register-KitPressFeedback {
    if ([AppDomain]::CurrentDomain.GetData('KitPressFeedback')) { return }
    [AppDomain]::CurrentDomain.SetData('KitPressFeedback', $true)
    $h = [Windows.Input.MouseButtonEventHandler]{
        param($s, $e)
        if (-not $script:KitMotion) { return }
        try {
            $t = Get-KitTransform $s 'scale'
            if (-not $t) { return }
            foreach ($p in @([Windows.Media.ScaleTransform]::ScaleXProperty, [Windows.Media.ScaleTransform]::ScaleYProperty)) {
                $a = New-Object Windows.Media.Animation.DoubleAnimation(1.0, 0.965, (New-Object Windows.Duration([TimeSpan]::FromMilliseconds(90))))
                $a.AutoReverse = $true
                $a.FillBehavior = [Windows.Media.Animation.FillBehavior]::Stop
                $t.BeginAnimation($p, $a)
            }
        } catch {}
    }
    [Windows.EventManager]::RegisterClassHandler([Windows.Controls.Primitives.ButtonBase], [Windows.UIElement]::PreviewMouseLeftButtonDownEvent, $h, $true)
}
