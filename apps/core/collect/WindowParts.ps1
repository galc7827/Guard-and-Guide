# Guard & Guide: small WPF helpers for the update screens (UpdateWindow.ps1): themes, brushes, text, Segoe MDL2 glyphs and status circles.
# Dot-sourced after PresentationFramework is loaded.

# Themes. With no theme the screens keep their plain look. The Guard & Guide app turns
# on its own (Set-QacTheme 'qac') before it builds the update screens inside its window: then every
# colour given to Get-Brush, and every colour and heading font in a window's XAML passed through
# ConvertTo-QacThemed, is swapped for the QAC look (docs\DESIGN.md, Clear: teal for the blues). Kept when this file
# is loaded again (UpdateWindow.ps1 loads it once more).
$script:QacThemes = @{
    qac = @{
        font = 'Segoe UI Variable Display, Segoe UI'
        colors = @{
            '#2563EB' = '#0F766E'; '#1D4ED8' = '#115E59'; '#1E40AF' = '#134E4A'; '#B2CCFF' = '#99CCC5'; '#3B82F6' = '#0D9488'
            '#EFF4FF' = '#E6F4F1'; '#D1E0FF' = '#C2E3DC'; '#1E3A8A' = '#115E59'; '#84ADFF' = '#5EB3A9'; '#DCE6FB' = '#EAECF0'
            '#F5F8FF' = '#F5FAF9'; '#C7D7FE' = '#B3DBD3'; '#175CD3' = '#0F766E'
            '#12B76A' = '#15803D'; '#F79009' = '#D97706'; '#F04438' = '#B42318'; '#067647' = '#067647'; '#027A48' = '#067647'
            '#ECFDF3' = '#ECFDF3'; '#ABEFC6' = '#ABEFC6'
            '#101828' = '#101828'; '#344054' = '#344054'; '#475467' = '#475467'; '#667085' = '#667085'; '#98A2B3' = '#7D8796'
            '#D0D5DD' = '#D0D5DD'; '#E4E7EC' = '#E4E7EC'; '#EAECF0' = '#EAECF0'; '#F2F4F7' = '#EAECF0'; '#F9FAFB' = '#F9FAFB'
            '#F4F5F7' = '#F7F8FA'; '#CDD2D9' = '#D0D5DD'; '#C2C8D0' = '#C2C8D0'; '#66101828' = '#66101828'
            '#FFFAEB' = '#FFFAEB'; '#FEDF89' = '#FEDF89'; '#93370D' = '#93370D'; '#B54708' = '#93370D'
            '#FEF3F2' = '#FEE4E2'; '#E31B54' = '#B42318'; '#C01048' = '#9F1F14'
            '#C4320A' = '#93370D'; '#FEF6EE' = '#FEF0C7'; '#5925DC' = '#1D4F91'; '#F4F3FF' = '#E6EEF9'; '#026AA2' = '#1D4F91'; '#F0F9FF' = '#E6EEF9'
            '#3538CD' = '#0F766E'; '#B93815' = '#93370D'; '#C11574' = '#475467'; '#FDF2FA' = '#EAECF0'; '#FEFBE8' = '#FEF0C7'; '#A15C07' = '#93370D'
            '#EC4899' = '#1D5FB4'; '#8B5CF6' = '#B45309'; '#06B6D4' = '#0D9488'
        }
    }
}
if ($null -eq $script:QacTheme) { $script:QacTheme = '' }
function Set-QacTheme([string]$Name) {
    if ($Name -and -not $script:QacThemes.ContainsKey($Name)) { $Name = '' }
    $script:QacTheme = $Name
    $script:BrushCache = @{}
    $script:QacChoiceStyle = $null
}

# A colour as the theme has it (the same colour with no theme, or one the theme leaves alone).
function Get-QacThemeColor([string]$Hex) {
    if (-not $script:QacTheme) { return $Hex }
    $map = $script:QacThemes[$script:QacTheme].colors
    if ($map.ContainsKey($Hex)) { return $map[$Hex] }
    return $Hex
}

# A window's XAML in the theme: its colours, and its heading font.
function ConvertTo-QacThemed([string]$Xaml) {
    if (-not $script:QacTheme) { return $Xaml }
    $out = [regex]::Replace($Xaml, '#[0-9A-Fa-f]{8}(?![0-9A-Fa-f])|#[0-9A-Fa-f]{6}(?![0-9A-Fa-f])', { param($m) Get-QacThemeColor $m.Value })
    return $out.Replace('FontFamily="Segoe UI Variable Display, Segoe UI"', ('FontFamily="' + $script:QacThemes[$script:QacTheme].font + '"'))
}

$script:BrushCache = @{}
function Get-Brush([string]$Hex) {
    if (-not $script:BrushCache.ContainsKey($Hex)) {
        $b = (New-Object Windows.Media.BrushConverter).ConvertFromString((Get-QacThemeColor $Hex))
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

# What to do with a program, a website or an extension: a few words on a grey track (Update, Remove, Keep), one of them
# chosen. Options: lists of @(key, word, the chosen word's colour). About: what it is for, after the word, for a screen
# reader. Then gets Data and the key each time the person chooses. The words' own buttons are in its Tag, by key.
$script:QacChoiceStyle = $null
function New-QacChoice($Options, [string]$Chosen, [string]$About, [scriptblock]$Then, $Data) {
    if (-not $script:QacChoiceStyle) {
        $script:QacChoiceStyle = [Windows.Markup.XamlReader]::Parse(@'
<Style xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" TargetType="RadioButton">
  <Setter Property="Cursor" Value="Hand"/>
  <Setter Property="FocusVisualStyle" Value="{DynamicResource Ring}"/>
  <Setter Property="Template">
    <Setter.Value>
      <ControlTemplate TargetType="RadioButton">
        <Border x:Name="B" CornerRadius="6" Background="Transparent" Padding="5,5" MinWidth="58"
                TextElement.Foreground="#667085" TextElement.FontWeight="SemiBold" TextElement.FontSize="12.5">
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="TextElement.Foreground" Value="#344054"/></Trigger>
          <Trigger Property="IsChecked" Value="True">
            <Setter TargetName="B" Property="Background" Value="White"/>
            <Setter TargetName="B" Property="TextElement.Foreground" Value="{Binding BorderBrush, RelativeSource={RelativeSource TemplatedParent}}"/>
            <Setter TargetName="B" Property="Effect">
              <Setter.Value><DropShadowEffect BlurRadius="5" ShadowDepth="1" Direction="270" Opacity="0.16"/></Setter.Value>
            </Setter>
          </Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate>
    </Setter.Value>
  </Setter>
</Style>
'@)
    }
    $track = New-Object Windows.Controls.Border
    $track.CornerRadius = 8; $track.Background = Get-Brush '#F2F4F7'; $track.Padding = '3'; $track.VerticalAlignment = 'Center'
    $words = New-Object Windows.Controls.StackPanel
    $words.Orientation = 'Horizontal'
    $track.Child = $words; $track.Tag = @{}
    foreach ($o in $Options) {
        $b = New-Object Windows.Controls.RadioButton
        $b.Style = $script:QacChoiceStyle; $b.BorderBrush = Get-Brush $o[2]; $b.Content = $o[1]
        [Windows.Automation.AutomationProperties]::SetName($b, "$($o[1]) $About")
        $b.IsChecked = ($o[0] -eq $Chosen)
        $b.Tag = @{ key = $o[0]; then = $Then; data = $Data }
        $b.Add_Checked({ param($s, $e) & $s.Tag.then $s.Tag.data $s.Tag.key })
        [void]$words.Children.Add($b)
        $track.Tag[$o[0]] = $b
    }
    return $track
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
            # Numbers with a point, also where the PC's region writes 2,5.
            $arc.Data = [Windows.Media.Geometry]::Parse([string]::Format([Globalization.CultureInfo]::InvariantCulture, 'M {0} {1} A {2} {2} 0 0 1 {3} {4}', $c, ($c - $rr), $rr, ($c + $rr), $c))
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

# A place of its own on the taskbar. Without it Windows shows these windows as PowerShell, with
# PowerShell's icon. Set when this file is loaded, before any window is made (the app sets its own
# afterwards).
$script:QacCoreAppId = 'QAC.ComputerGuardian.Window'
function Set-QacCoreTaskbarId {
    try {
        if (-not ('QacCore.Taskbar' -as [type])) {
            Add-Type -Namespace QacCore -Name Taskbar -ErrorAction Stop -MemberDefinition '[DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string id);'
        }
        [void][QacCore.Taskbar]::SetCurrentProcessExplicitAppUserModelID($script:QacCoreAppId)
    } catch {}
}
Set-QacCoreTaskbarId

# ------------------------------------------------------------------- motion --
# Short, quiet animations that make the windows feel alive: things fade in and rise into place,
# status circles pop, bars ease, the "all done" check draws itself. Each one is quick (well under
# half a second) and never holds anything up. They are off when Windows' "Show animations in
# Windows" is off (reduce motion), for pictures (-Preview) and in tests (QAC_NO_MOTION=1): then
# everything is simply shown as it ends. Every animation ends with the element exactly as it would
# be without one (FillBehavior Stop on the element's own final values).
if ($null -eq $script:QacMotion) {
    $script:QacMotion = $true
    try { $script:QacMotion = [bool][Windows.SystemParameters]::ClientAreaAnimation } catch {}
    # QAC_MOTION=1 shows the motion on a PC that has it turned off (development only).
    if ($env:QAC_NO_MOTION -eq '1') { $script:QacMotion = $false }
    elseif ($env:QAC_MOTION -eq '1') { $script:QacMotion = $true }
}
function Test-QacMotion { return [bool]$script:QacMotion }

function New-QacEase([string]$Kind = 'out') {
    if ($Kind -eq 'back') { $e = New-Object Windows.Media.Animation.BackEase; $e.Amplitude = 0.45 }
    else { $e = New-Object Windows.Media.Animation.CubicEase }
    $e.EasingMode = [Windows.Media.Animation.EasingMode]::EaseOut
    return $e
}

# From (held while it waits) to To, after Delay ms, over Ms ms; then the element's own value again.
function New-QacKeys([double]$From, [double]$To, [int]$Delay, [int]$Ms, [string]$Ease = 'out') {
    $a = New-Object Windows.Media.Animation.DoubleAnimationUsingKeyFrames
    [void]$a.KeyFrames.Add((New-Object Windows.Media.Animation.DiscreteDoubleKeyFrame($From, [Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::Zero))))
    if ($Delay -gt 0) { [void]$a.KeyFrames.Add((New-Object Windows.Media.Animation.DiscreteDoubleKeyFrame($From, [Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::FromMilliseconds($Delay))))) }
    [void]$a.KeyFrames.Add((New-Object Windows.Media.Animation.EasingDoubleKeyFrame($To, [Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::FromMilliseconds($Delay + $Ms)), (New-QacEase $Ease))))
    $a.FillBehavior = [Windows.Media.Animation.FillBehavior]::Stop
    return $a
}

# The element's own move or scale transform, made when it has none (else $null: left alone).
function Get-QacTransform($El, [string]$Kind) {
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
$script:QacWait = New-Object 'System.Collections.Generic.Dictionary[object,object]'
function Start-QacAnimation($El, $Target, $Prop, $Anim) {
    if ($El.IsLoaded) { $Target.BeginAnimation($Prop, $Anim); return }
    Add-QacWaiting $El @{ target = $Target; prop = $Prop; anim = $Anim }
}

function Add-QacWaiting($El, $Item) {
    if (-not $script:QacWait.ContainsKey($El)) {
        $script:QacWait[$El] = New-Object System.Collections.ArrayList
        $El.Add_Loaded({ param($s, $e) Start-QacWaiting $s })
    }
    [void]$script:QacWait[$El].Add($Item)
}

function Start-QacWaiting($El) {
    if (-not $script:QacWait.ContainsKey($El)) { return }
    $list = $script:QacWait[$El]
    [void]$script:QacWait.Remove($El)
    foreach ($x in $list) {
        if ($x.timer) { $x.timer.Tag.start = [DateTime]::UtcNow.AddMilliseconds($x.timer.Tag.delay); $x.timer.Start() }
        else { $x.target.BeginAnimation($x.prop, $x.anim) }
    }
}

# Fades an element in and lifts it into place from Rise pixels below, after Delay ms.
function Invoke-QacFadeIn($El, [int]$Delay = 0, [double]$Rise = 12, [int]$Ms = 300) {
    if (-not $script:QacMotion -or $null -eq $El) { return }
    Start-QacAnimation $El $El ([Windows.UIElement]::OpacityProperty) (New-QacKeys 0 1 $Delay $Ms)
    if ($Rise -ne 0) {
        $t = Get-QacTransform $El 'move'
        if ($t) { Start-QacAnimation $El $t ([Windows.Media.TranslateTransform]::YProperty) (New-QacKeys $Rise 0 $Delay ($Ms + 60)) }
    }
}

# A small "pop": grows from smaller with a little overshoot (status circles, ticks, badges).
function Invoke-QacPop($El, [int]$Delay = 0, [int]$Ms = 380, [double]$From = 0.4) {
    if (-not $script:QacMotion -or $null -eq $El) { return }
    Start-QacAnimation $El $El ([Windows.UIElement]::OpacityProperty) (New-QacKeys 0 1 $Delay 120)
    $t = Get-QacTransform $El 'scale'
    if ($t) {
        Start-QacAnimation $El $t ([Windows.Media.ScaleTransform]::ScaleXProperty) (New-QacKeys $From 1 $Delay $Ms 'back')
        Start-QacAnimation $El $t ([Windows.Media.ScaleTransform]::ScaleYProperty) (New-QacKeys $From 1 $Delay $Ms 'back')
    }
}

# A panel's children come in one after another (Step ms apart); after the first Max, the rest
# come in together.
function Invoke-QacStagger($Panel, [int]$Step = 35, [int]$Max = 10, [int]$Start = 0) {
    if (-not $script:QacMotion -or $null -eq $Panel) { return }
    $i = 0
    foreach ($c in @($Panel.Children)) {
        if ($c.Visibility -ne 'Visible') { continue }
        if ($i -lt $Max) { Invoke-QacFadeIn $c ($Start + $i * $Step) }
        else { Invoke-QacFadeIn $c ($Start + $Max * $Step) 0 }
        $i++
    }
}

# Calls OnFrame with progress 0..1 (eased) for Ms ms after Delay ms, ending exactly at 1. Without
# motion it is called once, with 1. StartOn: an element; the time starts when it is first shown.
function Start-QacTween([int]$Ms, [scriptblock]$OnFrame, $State, [int]$Delay = 0, $StartOn = $null) {
    if (-not $script:QacMotion) { & $OnFrame 1.0 $State; return }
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
    if ($StartOn -and -not $StartOn.IsLoaded) { Add-QacWaiting $StartOn @{ timer = $t }; return }
    $t.Start()
}

# Moves a bar's fill to a new width: eased with motion, at once without (or when Now).
function Set-QacWidth($El, [double]$Width, [bool]$Now = $false) {
    if (-not $script:QacMotion -or $Now) {
        $El.BeginAnimation([Windows.FrameworkElement]::WidthProperty, $null)
        $El.Width = $Width
        return
    }
    $from = $El.ActualWidth
    if ([double]::IsNaN($from) -or $from -lt 0) { $from = 0 }
    $El.Width = $Width
    if ([Math]::Abs($from - $Width) -lt 0.5) { return }
    $a = New-Object Windows.Media.Animation.DoubleAnimation($from, $Width, (New-Object Windows.Duration([TimeSpan]::FromMilliseconds(380))))
    $a.EasingFunction = New-QacEase
    $a.FillBehavior = [Windows.Media.Animation.FillBehavior]::Stop
    $El.BeginAnimation([Windows.FrameworkElement]::WidthProperty, $a)
}

# A soft ring that grows and fades behind a running icon, over and over (nothing without motion).
function New-QacPulse([double]$Size, [string]$Color = '#2563EB') {
    if (-not $script:QacMotion) { return $null }
    $e = New-Object Windows.Shapes.Ellipse
    $e.Width = $Size; $e.Height = $Size
    $e.Fill = Get-Brush $Color
    $e.IsHitTestVisible = $false
    $e.Opacity = 0
    $e.HorizontalAlignment = 'Center'; $e.VerticalAlignment = 'Center'
    $t = Get-QacTransform $e 'scale'
    $d = New-Object Windows.Duration([TimeSpan]::FromMilliseconds(1700))
    foreach ($p in @([Windows.Media.ScaleTransform]::ScaleXProperty, [Windows.Media.ScaleTransform]::ScaleYProperty)) {
        $a = New-Object Windows.Media.Animation.DoubleAnimation(1.0, 1.5, $d)
        $a.EasingFunction = New-QacEase
        $a.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever
        $t.BeginAnimation($p, $a)
    }
    $o = New-Object Windows.Media.Animation.DoubleAnimation(0.22, 0.0, $d)
    $o.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever
    $e.BeginAnimation([Windows.UIElement]::OpacityProperty, $o)
    return $e
}

# The big "all done" mark: a green circle that pops, and a white check that draws itself in.
function New-QacDoneMark([double]$Size = 54) {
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
    if ($script:QacMotion) {
        $len = 0.0
        for ($i = 1; $i -lt 3; $i++) { $len += [Math]::Sqrt([Math]::Pow($pts[$i][0] - $pts[$i - 1][0], 2) + [Math]::Pow($pts[$i][1] - $pts[$i - 1][1], 2)) }
        $units = $len / $p.StrokeThickness + 1
        $dash = New-Object Windows.Media.DoubleCollection
        $dash.Add($units); $dash.Add($units)
        $p.StrokeDashArray = $dash
        $p.BeginAnimation([Windows.Shapes.Shape]::StrokeDashOffsetProperty, (New-QacKeys $units 0 200 340))
        Invoke-QacPop $e 0 420 0.5
    }
    return $g
}

# A short, light burst of confetti from the middle of a small element (once; nothing stays). Only
# for a real success, and nothing at all without motion.
function Add-QacCelebration($Target) {
    if (-not $script:QacMotion -or $null -eq $Target) { return }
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
        $mv.BeginAnimation([Windows.Media.TranslateTransform]::XProperty, (New-QacKeys 0 ([Math]::Cos($angle) * $dist) $delay 820))
        $mv.BeginAnimation([Windows.Media.TranslateTransform]::YProperty, (New-QacKeys 0 ([Math]::Sin($angle) * $dist + 16) $delay 900))
        $rot.BeginAnimation([Windows.Media.RotateTransform]::AngleProperty, (New-QacKeys 0 ($rnd.Next(180, 540)) $delay 900))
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
function Register-QacPressFeedback {
    if ([AppDomain]::CurrentDomain.GetData('QacPressFeedback')) { return }
    [AppDomain]::CurrentDomain.SetData('QacPressFeedback', $true)
    $h = [Windows.Input.MouseButtonEventHandler]{
        param($s, $e)
        if (-not $script:QacMotion) { return }
        try {
            $t = Get-QacTransform $s 'scale'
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

# ------------------------------------------------------------------------- following the work
# A screen that shows work as it happens (the check, the updates) keeps the step being worked on in
# view: when it changes or grows, the screen scrolls just enough to show it. It never fights the
# person: once they scroll by hand (the mouse wheel, the scroll bar, the keys, a finger) it stops
# following, and follows again when they scroll back to the bottom or to that step, or after 15
# seconds without them scrolling. Only the person's own input marks a scroll as theirs: the screen's
# own scrolls, and the list growing, come with none.

# Starts following on a ScrollViewer. Returns its state, for Invoke-QacFollow and Reset-QacFollow.
function New-QacFollow($Scroll) {
    $st = @{ sv = $Scroll; target = $null; paused = $false; dragging = $false; touching = $false
        lastHand = [DateTime]::MinValue; handUntil = [DateTime]::MinValue; pauseSeconds = 15.0 }
    # The person's hand is on it: holding the scroll bar or the screen, or scrolled a moment ago.
    $st.busy = { $st.dragging -or $st.touching -or [DateTime]::UtcNow -lt $st.handUntil }.GetNewClosure()
    # The step being followed is in full view, or the screen is at its bottom.
    $st.inView = {
        $sv = $st.sv
        if ($sv.ScrollableHeight -le 0 -or $sv.VerticalOffset -ge $sv.ScrollableHeight - 4) { return $true }
        $el = $st.target
        if (-not $el -or -not $el.IsVisible) { return $false }
        try {
            $r = $el.TransformToAncestor($sv).TransformBounds((New-Object Windows.Rect 0, 0, $el.ActualWidth, $el.ActualHeight))
            return ($r.Top -ge -1 -and $r.Bottom -le $sv.ViewportHeight + 1)
        } catch { return $false }
    }.GetNewClosure()
    # Paused: after 15 seconds without the person scrolling, it follows again.
    $t = New-Object Windows.Threading.DispatcherTimer
    $t.Interval = [TimeSpan]::FromMilliseconds(500)
    $t.Add_Tick({
        param($s, $e)
        if (-not $st.paused) { $s.Stop(); return }
        if ((& $st.busy) -or ([DateTime]::UtcNow - $st.lastHand).TotalSeconds -lt $st.pauseSeconds) { return }
        $st.paused = $false
        $s.Stop()
        $el = $st.target
        try { if ($el -and $el.IsVisible) { $el.BringIntoView() } } catch {}
    }.GetNewClosure())
    $st.timer = $t
    # The person's input. A scroll right after it (or while they hold the bar or the screen) is theirs.
    $soon = { param([double]$Seconds) $st.handUntil = [DateTime]::UtcNow.AddSeconds($Seconds) }.GetNewClosure()
    $Scroll.AddHandler([Windows.UIElement]::PreviewMouseWheelEvent, [Windows.Input.MouseWheelEventHandler]{ param($s, $e) & $soon 1 }.GetNewClosure(), $true)
    $Scroll.AddHandler([Windows.UIElement]::PreviewKeyDownEvent, [Windows.Input.KeyEventHandler]{
        param($s, $e)
        if (@('Up', 'Down', 'PageUp', 'PageDown', 'Home', 'End', 'Space', 'Tab') -contains [string]$e.Key) { & $soon 1 }
    }.GetNewClosure(), $true)
    $Scroll.AddHandler([Windows.UIElement]::PreviewMouseDownEvent, [Windows.Input.MouseButtonEventHandler]{
        param($s, $e)
        $d = $e.OriginalSource
        while ($d -and -not [object]::ReferenceEquals($d, $s)) {
            if ($d -is [Windows.Controls.Primitives.ScrollBar]) { $st.dragging = $true; return }
            $d = $(if ($d -is [Windows.Media.Visual]) { [Windows.Media.VisualTreeHelper]::GetParent($d) } else { $null })
        }
    }.GetNewClosure(), $true)
    $letGo = [Windows.Input.MouseButtonEventHandler]{ param($s, $e) if ($st.dragging) { $st.dragging = $false; & $soon 0.5 } }.GetNewClosure()
    $Scroll.AddHandler([Windows.UIElement]::PreviewMouseUpEvent, $letGo, $true)
    $Scroll.AddHandler([Windows.Input.Mouse]::LostMouseCaptureEvent, [Windows.Input.MouseEventHandler]{ param($s, $e) if ($st.dragging) { $st.dragging = $false; & $soon 0.5 } }.GetNewClosure(), $true)
    $Scroll.AddHandler([Windows.UIElement]::PreviewTouchDownEvent, [EventHandler[Windows.Input.TouchEventArgs]]{ param($s, $e) $st.touching = $true }.GetNewClosure(), $true)
    # A flick keeps the screen moving for a moment after the finger lifts.
    $Scroll.AddHandler([Windows.UIElement]::PreviewTouchUpEvent, [EventHandler[Windows.Input.TouchEventArgs]]{ param($s, $e) $st.touching = $false; & $soon 3 }.GetNewClosure(), $true)
    $Scroll.AddHandler([Windows.UIElement]::ManipulationDeltaEvent, [EventHandler[Windows.Input.ManipulationDeltaEventArgs]]{ param($s, $e) & $soon 3 }.GetNewClosure(), $true)
    # A scroll of this screen (not of a list inside it) by the person: following stops, unless it
    # left the step in view or the screen at its bottom.
    $Scroll.Add_ScrollChanged({
        param($s, $e)
        if (-not [object]::ReferenceEquals($e.OriginalSource, $s) -or $e.VerticalChange -eq 0) { return }
        if (-not (& $st.busy)) { return }
        $st.lastHand = [DateTime]::UtcNow
        $st.paused = -not (& $st.inView)
        if ($st.paused) { $st.timer.Start() } else { $st.timer.Stop() }
    }.GetNewClosure())
    return $st
}

# Follows an element (the step being worked on): it is scrolled into view, just enough, once the
# screen has laid it out; not while the person has taken over.
function Invoke-QacFollow($Follow, $El) {
    if (-not $Follow -or -not $El) { return }
    $st = $Follow
    $st.target = $El
    if (& $st.busy) { return }
    if ($st.paused) {
        if (([DateTime]::UtcNow - $st.lastHand).TotalSeconds -lt $st.pauseSeconds) { return }
        $st.paused = $false
        $st.timer.Stop()
    }
    [void]$El.Dispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::Loaded, [Action]{
        if ($st.paused -or (& $st.busy) -or -not [object]::ReferenceEquals($st.target, $El)) { return }
        try { if ($El.IsVisible) { $El.BringIntoView() } } catch {}
    }.GetNewClosure())
}

# Stops following (the work is done, or starts again): nothing followed, nothing paused.
function Reset-QacFollow($Follow) {
    if (-not $Follow) { return }
    $Follow.target = $null
    $Follow.paused = $false
    $Follow.timer.Stop()
}
