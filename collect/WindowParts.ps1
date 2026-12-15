# Computer Check-Up Kit: small WPF helpers shared by the start window (StartWindow.ps1) and
# the update window (UpdateWindow.ps1): brushes, text, Segoe MDL2 glyphs and status circles.
# Dot-sourced after PresentationFramework is loaded.

$script:BrushCache = @{}
function Get-Brush([string]$Hex) {
    if (-not $script:BrushCache.ContainsKey($Hex)) {
        $b = (New-Object Windows.Media.BrushConverter).ConvertFromString($Hex)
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

# The kit's icon for the title bar and taskbar: the launcher's icon file, read whole so the stick
# is not held open. Without the file, a blue tile with a white check-up line is drawn.
function New-KitIcon {
    try {
        $ico = [IO.Path]::Combine([IO.Path]::GetDirectoryName($PSScriptRoot), 'tools\launcher\app.ico')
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
