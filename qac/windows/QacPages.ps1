# QAC Computer Updater (Windows): the native report pages (Overview, the report, History), drawn
# in WPF from the report model (Get-QacReportModel, see qac\DESIGN.md), and the saved report file.
# Needs WindowParts.ps1 (Get-Brush, New-Text, New-Glyph, New-StatusIcon). Pure ASCII.
# Dot-sourced by QacApp.ps1. Buttons call Invoke-QacAction <name> (defined by QacApp.ps1).

$script:CondColor = @{ good = '#12B76A'; fair = '#F79009'; poor = '#F04438' }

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

function New-QacCard([string]$Padding = '24,20,24,22') {
    $b = New-Object Windows.Controls.Border
    $b.Background = Get-Brush '#FFFFFF'
    $b.BorderBrush = Get-Brush '#E4E7EC'
    $b.BorderThickness = 1
    $b.CornerRadius = 12
    $b.Padding = $Padding
    return $b
}

function New-QacHeading([string]$Text, [string]$Margin = '0,28,0,10') {
    $t = New-Text $Text 18 '#101828' 'SemiBold'
    $t.FontFamily = New-Object Windows.Media.FontFamily('Segoe UI Variable Display, Segoe UI')
    $t.Margin = $Margin
    return $t
}

function New-QacButton([string]$Text, [bool]$Primary, [string]$Action, [string]$Arg = '') {
    $b = New-Object Windows.Controls.Button
    $b.Content = $Text
    $b.Style = $script:QS.win.FindResource($(if ($Primary) { 'Primary' } else { 'Secondary' }))
    $b.Tag = @{ action = $Action; arg = $Arg }
    [Windows.Automation.AutomationProperties]::SetAutomationId($b, ('Btn-' + $Action))
    $b.Margin = '0,0,10,0'
    $b.Add_Click({ param($s, $e) Invoke-QacAction $s.Tag.action $s.Tag.arg })
    return $b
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

# The detail and the explanation of a report item, with a repeated line left out.
function Get-QacTexts($Item) {
    $d = "$($Item.detail)".Trim(); $e = "$($Item.explain)".Trim()
    if ($d -and $e -and (Test-QacOverlap $d $e)) { if ($d.Length -ge $e.Length) { $e = '' } else { $d = '' } }
    return @{ detail = $d; explain = $e }
}

# A status circle for a report item: pass, warn, fail or info.
function New-QacItemIcon([string]$Status, [double]$Size = 22) {
    switch ($Status) {
        'pass' { return New-StatusIcon 'done' $Size }
        'warn' { return New-StatusIcon 'attention' $Size }
        'fail' { return New-StatusIcon 'failed' $Size }
        default {
            $g = New-Object Windows.Controls.Grid
            $g.Width = $Size + 2; $g.Height = $Size + 2
            $e = New-Object Windows.Shapes.Ellipse
            $e.Width = $Size; $e.Height = $Size
            $e.Fill = Get-Brush '#EAECF0'
            [void]$g.Children.Add($e)
            [void]$g.Children.Add((New-Glyph 'E946' ([Math]::Round($Size * 0.5)) '#475467'))
            return $g
        }
    }
}

# The score ring: a grey track, an arc in the condition's colour, the score and grade in the middle.
function New-QacRing($Score, [string]$Grade, [string]$Condition, [double]$Size = 128) {
    $g = New-Object Windows.Controls.Grid
    $g.Width = $Size; $g.Height = $Size
    $thick = [Math]::Round($Size * 0.085)
    $r = ($Size - $thick) / 2
    $c = $Size / 2
    $color = $script:CondColor[$Condition]
    if (-not $color) { $color = '#98A2B3' }
    $track = New-Object Windows.Shapes.Ellipse
    $track.Width = $Size - $thick; $track.Height = $Size - $thick
    $track.Stroke = Get-Brush '#EAECF0'
    $track.StrokeThickness = $thick
    [void]$g.Children.Add($track)
    if ($null -ne $Score) {
        $deg = [Math]::Max(2, [Math]::Min(359.9, 3.6 * [double]$Score))
        $rad = $deg * [Math]::PI / 180
        $x = $c + $r * [Math]::Sin($rad)
        $y = $c - $r * [Math]::Cos($rad)
        $large = 0; if ($deg -gt 180) { $large = 1 }
        $path = 'M {0},{1} A {2},{2} 0 {3},1 {4},{5}' -f (Format-QacInv $c), (Format-QacInv ($c - $r)), (Format-QacInv $r), $large, (Format-QacInv $x), (Format-QacInv $y)
        $arc = New-Object Windows.Shapes.Path
        $arc.Data = [Windows.Media.Geometry]::Parse($path)
        $arc.Stroke = Get-Brush $color
        $arc.StrokeThickness = $thick
        $arc.StrokeStartLineCap = 'Round'
        $arc.StrokeEndLineCap = 'Round'
        [void]$g.Children.Add($arc)
    }
    $sp = New-Object Windows.Controls.StackPanel
    $sp.VerticalAlignment = 'Center'; $sp.HorizontalAlignment = 'Center'
    $big = New-Text ([string]$Score) ([Math]::Round($Size * 0.31)) '#101828' 'Bold'
    $big.HorizontalAlignment = 'Center'
    [void]$sp.Children.Add($big)
    if ($Grade) {
        $gt = New-Text ('Grade ' + $Grade) ([Math]::Round($Size * 0.1)) '#667085' 'SemiBold'
        $gt.HorizontalAlignment = 'Center'
        $gt.Margin = '0,-2,0,0'
        [void]$sp.Children.Add($gt)
    }
    [void]$g.Children.Add($sp)
    return $g
}

function New-QacWrapText([string]$Text, [double]$Size, [string]$Color, [string]$Weight = 'Normal') {
    $t = New-Text $Text $Size $Color $Weight
    $t.TextWrapping = 'Wrap'
    return $t
}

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

# ------------------------------------------------------------------ report --

# The top card: ring, plain headline, when and which computer, and (on Overview) the two buttons.
function Add-QacHero($Panel, $Model, [bool]$Buttons) {
    $card = New-QacCard '28,24,28,26'
    $g = New-Object Windows.Controls.Grid
    $c0 = New-Object Windows.Controls.ColumnDefinition; $c0.Width = 'Auto'
    $c1 = New-Object Windows.Controls.ColumnDefinition; $c1.Width = '*'
    $g.ColumnDefinitions.Add($c0); $g.ColumnDefinitions.Add($c1)
    $ring = New-QacRing $Model.score "$($Model.grade)" "$($Model.condition)" 132
    $ring.VerticalAlignment = 'Top'
    [void]$g.Children.Add($ring)
    $sp = New-Object Windows.Controls.StackPanel
    $sp.Margin = '28,4,0,0'
    [Windows.Controls.Grid]::SetColumn($sp, 1)
    $h = New-QacWrapText "$($Model.headline)" 23 '#101828' 'SemiBold'
    $h.FontFamily = New-Object Windows.Media.FontFamily('Segoe UI Variable Display, Segoe UI')
    [void]$sp.Children.Add($h)
    $when = "Last checked $(Format-QacAgo (ConvertTo-QacLocal "$($Model.lastChecked)"))"
    $who = ''
    if ($Model.computer -and $Model.computer.name) { $who = "$($Model.computer.name)" }
    if ($Model.computer -and $Model.computer.os) { if ($who) { $who += '  ' + [char]0x00B7 + '  ' }; $who += "$($Model.computer.os)" }
    $sub = $when
    if ($who) { $sub += '  ' + [char]0x00B7 + '  ' + $who }
    $s = New-QacWrapText $sub 13.5 '#667085'
    $s.Margin = '0,6,0,0'
    [void]$sp.Children.Add($s)
    $held = @($Model.heldDownBy | Where-Object { $_ })
    if ($held.Count -gt 0) {
        $ht = New-QacWrapText ('Held down by: ' + ($held -join '; ')) 13.5 '#475467'
        $ht.Margin = '0,10,0,0'
        [void]$sp.Children.Add($ht)
    }
    if ($Buttons) {
        $row = New-Object Windows.Controls.StackPanel
        $row.Orientation = 'Horizontal'
        $row.Margin = '0,20,0,0'
        [void]$row.Children.Add((New-QacButton 'Check my computer' $true 'check'))
        [void]$row.Children.Add((New-QacButton 'Update now' $false 'update'))
        [void]$sp.Children.Add($row)
    }
    [void]$g.Children.Add($sp)
    $card.Child = $g
    [void]$Panel.Children.Add($card)
}

function Add-QacChanges($Panel, $Model) {
    $ch = $Model.changes
    if (-not $ch) { return }
    [void]$Panel.Children.Add((New-QacHeading ('What changed since your check on ' + (Format-QacShort "$($ch.from)"))))
    $card = New-QacCard '24,20,24,22'
    $sp = New-Object Windows.Controls.StackPanel
    $delta = [int]$ch.scoreAfter - [int]$ch.scoreBefore
    $line = 'Your score went from ' + $ch.scoreBefore + ' to ' + $ch.scoreAfter
    if ($delta -gt 0) { $line += ': better by ' + $delta + '.' } elseif ($delta -lt 0) { $line += ': lower by ' + (-$delta) + '.' } else { $line = 'Your score stayed at ' + $ch.scoreAfter + '.' }
    $t = New-QacWrapText $line 15 '#101828' 'SemiBold'
    [void]$sp.Children.Add($t)
    foreach ($grp in @(@('fixed', 'Fixed', 'pass'), @('newProblems', 'New problems', 'warn'), @('updated', 'Updated', 'pass'))) {
        $items = @($ch.($grp[0]) | Where-Object { $_ })
        if ($items.Count -eq 0) { continue }
        $hd = New-Text $grp[1] 13 '#667085' 'SemiBold'
        $hd.Margin = '0,14,0,4'
        [void]$sp.Children.Add($hd)
        foreach ($it in $items) {
            $r = New-Object Windows.Controls.Grid
            $a = New-Object Windows.Controls.ColumnDefinition; $a.Width = 'Auto'
            $b = New-Object Windows.Controls.ColumnDefinition; $b.Width = '*'
            $r.ColumnDefinitions.Add($a); $r.ColumnDefinitions.Add($b)
            $r.Margin = '0,3,0,3'
            $ic = New-QacItemIcon $grp[2] 18
            $ic.Margin = '0,1,10,0'; $ic.VerticalAlignment = 'Top'
            [void]$r.Children.Add($ic)
            $tx = New-QacWrapText "$it" 13.5 '#344054'
            [Windows.Controls.Grid]::SetColumn($tx, 1)
            [void]$r.Children.Add($tx)
            [void]$sp.Children.Add($r)
        }
    }
    if ($ch.afterUpdate -eq $true) { $n = New-QacWrapText 'An update ran between these two checks.' 13 '#667085'; $n.Margin = '0,12,0,0'; [void]$sp.Children.Add($n) }
    if ([int]$ch.stillOpen -gt 0) { $n = New-QacWrapText ("$($ch.stillOpen) " + $(if ([int]$ch.stillOpen -eq 1) { 'thing is' } else { 'things are' }) + ' still open.') 13 '#667085'; $n.Margin = '0,10,0,0'; [void]$sp.Children.Add($n) }
    $card.Child = $sp
    [void]$Panel.Children.Add($card)
}

function Add-QacAttention($Panel, $Model) {
    [void]$Panel.Children.Add((New-QacHeading 'What needs your attention'))
    $list = @($Model.attention)
    if ($list.Count -eq 0) {
        [void]$Panel.Children.Add((New-QacNote 'E73E' '#ECFDF3' '#ABEFC6' '#067647' 'Nothing needs your attention' 'Everything we checked looks fine.'))
        return
    }
    foreach ($a in $list) {
        $card = New-QacCard '20,16,22,18'
        $card.Margin = '0,0,0,10'
        $g = New-Object Windows.Controls.Grid
        $c0 = New-Object Windows.Controls.ColumnDefinition; $c0.Width = 'Auto'
        $c1 = New-Object Windows.Controls.ColumnDefinition; $c1.Width = '*'
        $g.ColumnDefinitions.Add($c0); $g.ColumnDefinitions.Add($c1)
        $ic = New-QacItemIcon "$($a.status)" 26
        $ic.Margin = '0,1,16,0'; $ic.VerticalAlignment = 'Top'
        [void]$g.Children.Add($ic)
        $sp = New-Object Windows.Controls.StackPanel
        [Windows.Controls.Grid]::SetColumn($sp, 1)
        [void]$sp.Children.Add((New-QacWrapText "$($a.title)" 15 '#101828' 'SemiBold'))
        $tx = Get-QacTexts $a
        if ($tx.detail) { $dd = New-QacWrapText $tx.detail 13.5 '#344054' 'SemiBold'; $dd.Margin = '0,3,0,0'; [void]$sp.Children.Add($dd) }
        if ($tx.explain) { $e = New-QacWrapText $tx.explain 13.5 '#475467'; $e.Margin = '0,4,0,0'; [void]$sp.Children.Add($e) }
        if ($a.action) {
            $box = New-Object Windows.Controls.Border
            $box.Background = Get-Brush '#EFF4FF'; $box.CornerRadius = 8; $box.Padding = '12,9'; $box.Margin = '0,10,0,0'
            $inner = New-Object Windows.Controls.TextBlock
            $inner.TextWrapping = 'Wrap'
            $r1 = New-Object Windows.Documents.Run('What to do: '); $r1.FontWeight = 'SemiBold'; $r1.Foreground = Get-Brush '#1D4ED8'
            $r2 = New-Object Windows.Documents.Run("$($a.action)"); $r2.Foreground = Get-Brush '#1E3A8A'
            $inner.Inlines.Add($r1); $inner.Inlines.Add($r2)
            $inner.FontSize = 13.5
            $box.Child = $inner
            [void]$sp.Children.Add($box)
        }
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
    [void]$Panel.Children.Add((New-QacHeading 'Optional extra steps' '0,28,0,2'))
    $sub = New-QacWrapText 'Not needed, and they do not change your score. Do them only if you want to.' 13 '#667085'
    $sub.Margin = '0,0,0,10'
    [void]$Panel.Children.Add($sub)
    foreach ($a in $list) {
        $card = New-QacCard '20,16,22,18'
        $card.Margin = '0,0,0,10'
        $g = New-Object Windows.Controls.Grid
        $c0 = New-Object Windows.Controls.ColumnDefinition; $c0.Width = 'Auto'
        $c1 = New-Object Windows.Controls.ColumnDefinition; $c1.Width = '*'
        $g.ColumnDefinitions.Add($c0); $g.ColumnDefinitions.Add($c1)
        $ic = New-QacItemIcon 'info' 26
        $ic.Margin = '0,1,16,0'; $ic.VerticalAlignment = 'Top'
        [void]$g.Children.Add($ic)
        $sp = New-Object Windows.Controls.StackPanel
        [Windows.Controls.Grid]::SetColumn($sp, 1)
        [void]$sp.Children.Add((New-QacWrapText "$($a.title)" 15 '#101828' 'SemiBold'))
        $tx = Get-QacTexts $a
        if ($tx.detail) { $dd = New-QacWrapText $tx.detail 13.5 '#344054' 'SemiBold'; $dd.Margin = '0,3,0,0'; [void]$sp.Children.Add($dd) }
        if ($tx.explain) { $e = New-QacWrapText $tx.explain 13.5 '#475467'; $e.Margin = '0,4,0,0'; [void]$sp.Children.Add($e) }
        if ($a.action) {
            $box = New-Object Windows.Controls.Border
            $box.Background = Get-Brush '#F2F4F7'; $box.CornerRadius = 8; $box.Padding = '12,9'; $box.Margin = '0,10,0,0'
            $inner = New-Object Windows.Controls.TextBlock
            $inner.TextWrapping = 'Wrap'
            $r1 = New-Object Windows.Documents.Run('If you want to: '); $r1.FontWeight = 'SemiBold'; $r1.Foreground = Get-Brush '#344054'
            $r2 = New-Object Windows.Documents.Run("$($a.action)"); $r2.Foreground = Get-Brush '#344054'
            $inner.Inlines.Add($r1); $inner.Inlines.Add($r2)
            $inner.FontSize = 13.5
            $box.Child = $inner
            [void]$sp.Children.Add($box)
        }
        [void]$g.Children.Add($sp)
        $card.Child = $g
        [void]$Panel.Children.Add($card)
    }
}

# A section of the report: a header you can click to open or close its items.
function New-QacSection($Sec, [bool]$Open) {
    $items = @($Sec.items)
    $worst = 'pass'
    foreach ($i in $items) { if ($i.status -eq 'fail') { $worst = 'fail' } elseif ($i.status -eq 'warn' -and $worst -ne 'fail') { $worst = 'warn' } }
    if ($worst -eq 'pass' -and @($items | Where-Object { $_.status -eq 'pass' }).Count -eq 0) { $worst = 'info' }
    $card = New-QacCard '0'
    $card.Margin = '0,0,0,10'
    $card.ClipToBounds = $true
    $outer = New-Object Windows.Controls.StackPanel
    $head = New-Object Windows.Controls.Border
    $head.Padding = '20,15,20,15'
    $head.Background = Get-Brush '#FFFFFF'
    $head.Cursor = [Windows.Input.Cursors]::Hand
    $hg = New-Object Windows.Controls.Grid
    foreach ($w in @('Auto', '*', 'Auto', 'Auto')) { $cd = New-Object Windows.Controls.ColumnDefinition; $cd.Width = $w; $hg.ColumnDefinitions.Add($cd) }
    $ic = New-QacItemIcon $worst 24
    $ic.Margin = '0,0,14,0'
    [void]$hg.Children.Add($ic)
    $tt = New-Text "$($Sec.title)" 15 '#101828' 'SemiBold'
    $tt.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($tt, 1)
    [void]$hg.Children.Add($tt)
    $n = $items.Count
    $cnt = New-Text ($n.ToString() + $(if ($n -eq 1) { ' item' } else { ' items' })) 12.5 '#667085'
    $cnt.VerticalAlignment = 'Center'; $cnt.Margin = '0,0,12,0'
    [Windows.Controls.Grid]::SetColumn($cnt, 2)
    [void]$hg.Children.Add($cnt)
    $chev = New-Glyph $(if ($Open) { 'E70E' } else { 'E70D' }) 12 '#667085'
    [Windows.Controls.Grid]::SetColumn($chev, 3)
    [void]$hg.Children.Add($chev)
    $head.Child = $hg
    $body = New-Object Windows.Controls.StackPanel
    $body.Visibility = $(if ($Open) { 'Visible' } else { 'Collapsed' })
    $first = $true
    foreach ($it in $items) {
        $row = New-Object Windows.Controls.Border
        $row.Padding = '20,13,22,14'
        $row.BorderBrush = Get-Brush '#EAECF0'; $row.BorderThickness = '0,1,0,0'
        $g = New-Object Windows.Controls.Grid
        $a = New-Object Windows.Controls.ColumnDefinition; $a.Width = 'Auto'
        $b = New-Object Windows.Controls.ColumnDefinition; $b.Width = '*'
        $g.ColumnDefinitions.Add($a); $g.ColumnDefinitions.Add($b)
        $ii = New-QacItemIcon "$($it.status)" 22
        $ii.Margin = '0,0,16,0'; $ii.VerticalAlignment = 'Top'
        [void]$g.Children.Add($ii)
        $sp = New-Object Windows.Controls.StackPanel
        [Windows.Controls.Grid]::SetColumn($sp, 1)
        [void]$sp.Children.Add((New-QacWrapText "$($it.title)" 14 '#101828' 'SemiBold'))
        $tx = Get-QacTexts $it
        if ($tx.detail) { $d = New-QacWrapText $tx.detail 13 '#667085'; $d.Margin = '0,2,0,0'; [void]$sp.Children.Add($d) }
        if ($tx.explain -and ($it.status -ne 'pass' -or -not $tx.detail)) { $x = New-QacWrapText $tx.explain 12.5 '#98A2B3'; $x.Margin = '0,2,0,0'; [void]$sp.Children.Add($x) }
        if ($it.action -and ($it.status -eq 'warn' -or $it.status -eq 'fail')) {
            $ac = New-QacWrapText ('What to do: ' + $it.action) 13 '#1D4ED8'
            $ac.Margin = '0,4,0,0'
            [void]$sp.Children.Add($ac)
        }
        [void]$g.Children.Add($sp)
        $row.Child = $g
        [void]$body.Children.Add($row)
        $first = $false
    }
    $head.Tag = @{ body = $body; chev = $chev }
    $head.Add_MouseLeftButtonUp({
        param($s, $e)
        $t = $s.Tag
        if ($t.body.Visibility -eq 'Visible') { $t.body.Visibility = 'Collapsed'; $t.chev.Text = [string][char][Convert]::ToInt32('E70D', 16) }
        else { $t.body.Visibility = 'Visible'; $t.chev.Text = [string][char][Convert]::ToInt32('E70E', 16) }
    })
    $head.Add_MouseEnter({ param($s, $e) $s.Background = Get-Brush '#F9FAFB' })
    $head.Add_MouseLeave({ param($s, $e) $s.Background = Get-Brush '#FFFFFF' })
    [void]$outer.Children.Add($head)
    [void]$outer.Children.Add($body)
    $card.Child = $outer
    return $card
}

function Add-QacSections($Panel, $Model, [string]$SaveArg = '') {
    $row = New-Object Windows.Controls.Grid
    $c0 = New-Object Windows.Controls.ColumnDefinition; $c0.Width = '*'
    $c1 = New-Object Windows.Controls.ColumnDefinition; $c1.Width = 'Auto'
    $row.ColumnDefinitions.Add($c0); $row.ColumnDefinitions.Add($c1)
    $hd = New-QacHeading 'Your full report'
    [void]$row.Children.Add($hd)
    $sv = New-QacButton 'Save report' $false 'saveReport' $SaveArg
    $sv.Margin = '0,22,0,6'; $sv.Padding = '0'
    [Windows.Controls.Grid]::SetColumn($sv, 1)
    [void]$row.Children.Add($sv)
    [void]$Panel.Children.Add($row)
    foreach ($s in @($Model.sections)) {
        $open = @($s.items | Where-Object { $_.status -eq 'warn' -or $_.status -eq 'fail' }).Count -gt 0
        [void]$Panel.Children.Add((New-QacSection $s $open))
    }
    $fl = @($Model.programs.flagged)
    if ($fl.Count -gt 0) {
        [void]$Panel.Children.Add((New-QacHeading 'Programs to look at'))
        $card = New-QacCard '24,8,24,12'
        $sp = New-Object Windows.Controls.StackPanel
        $say = @{ remove = 'Consider removing it'; ask = 'Check that you want it'; update = 'Update it' }
        foreach ($p in $fl) {
            $b = New-Object Windows.Controls.StackPanel
            $b.Margin = '0,10,0,6'
            $nm = "$($p.name)"; if ($p.version) { $nm += ' ' + $p.version }
            [void]$b.Children.Add((New-QacWrapText $nm 14 '#101828' 'SemiBold'))
            $why = "$($p.why)"; $v = $say["$($p.verdict)"]
            if ($v) { $why = ($v + '. ' + $why).Trim() }
            if ($why) { $w = New-QacWrapText $why 13 '#667085'; $w.Margin = '0,2,0,0'; [void]$b.Children.Add($w) }
            [void]$sp.Children.Add($b)
        }
        $card.Child = $sp
        [void]$Panel.Children.Add($card)
    }
}

# ----------------------------------------------------------------- the pages --

# Overview: with a report, the hero, what changed, what needs attention and the full report; with
# none, a welcome.
function Show-QacOverviewPage($Panel, $Model) {
    $Panel.Children.Clear()
    if (-not $Model) {
        $card = New-QacCard '40,36,40,40'
        $card.Margin = '0,40,0,0'
        $sp = New-Object Windows.Controls.StackPanel
        $sp.HorizontalAlignment = 'Left'
        $tile = New-Object Windows.Controls.Border
        $tile.Width = 64; $tile.Height = 64; $tile.CornerRadius = 16; $tile.HorizontalAlignment = 'Left'
        $tile.Background = Get-Brush '#EFF4FF'
        $tile.Child = New-Glyph 'E9D9' 30 '#1D4ED8'
        [void]$sp.Children.Add($tile)
        $h = New-QacWrapText 'Welcome to QAC Computer Updater' 28 '#101828' 'SemiBold'
        $h.FontFamily = New-Object Windows.Media.FontFamily('Segoe UI Variable Display, Segoe UI')
        $h.Margin = '0,20,0,0'
        [void]$sp.Children.Add($h)
        $p1 = New-QacWrapText 'This app looks over your computer, tells you in plain words how it is doing, and helps keep it up to date.' 15 '#344054'
        $p1.Margin = '0,10,0,0'
        [void]$sp.Children.Add($p1)
        $p2 = New-QacWrapText 'A check takes about a minute. It only looks: it does not change anything, and nothing leaves your computer.' 13.5 '#667085'
        $p2.Margin = '0,8,0,0'
        [void]$sp.Children.Add($p2)
        $row = New-Object Windows.Controls.StackPanel
        $row.Orientation = 'Horizontal'; $row.Margin = '0,26,0,0'
        [void]$row.Children.Add((New-QacButton 'Check my computer' $true 'check'))
        [void]$sp.Children.Add($row)
        $card.Child = $sp
        [void]$Panel.Children.Add($card)
        return
    }
    Add-QacHero $Panel $Model $true
    Add-QacChanges $Panel $Model
    Add-QacAttention $Panel $Model
    Add-QacOptional $Panel $Model
    Add-QacSections $Panel $Model 'latest'
}

# Overview or History when the saved checks are there but the report could not be made from them.
function Show-QacFailedPage($Panel) {
    $Panel.Children.Clear()
    $card = New-QacCard '40,36,40,40'
    $card.Margin = '0,40,0,0'
    $sp = New-Object Windows.Controls.StackPanel
    $sp.HorizontalAlignment = 'Left'
    $tile = New-Object Windows.Controls.Border
    $tile.Width = 64; $tile.Height = 64; $tile.CornerRadius = 16; $tile.HorizontalAlignment = 'Left'
    $tile.Background = Get-Brush '#FFFAEB'
    $tile.Child = New-Glyph 'E7BA' 30 '#B54708'
    [void]$sp.Children.Add($tile)
    $h = New-QacWrapText 'The report could not be made' 28 '#101828' 'SemiBold'
    $h.FontFamily = New-Object Windows.Media.FontFamily('Segoe UI Variable Display, Segoe UI')
    $h.Margin = '0,20,0,0'
    [void]$sp.Children.Add($h)
    $p1 = New-QacWrapText 'Your past checks are still saved, but the report could not be drawn from them. Checking again usually fixes this.' 15 '#344054'
    $p1.Margin = '0,10,0,0'
    [void]$sp.Children.Add($p1)
    $row = New-Object Windows.Controls.StackPanel
    $row.Orientation = 'Horizontal'; $row.Margin = '0,26,0,0'
    [void]$row.Children.Add((New-QacButton 'Check again' $true 'check'))
    [void]$sp.Children.Add($row)
    $card.Child = $sp
    [void]$Panel.Children.Add($card)
}

# History: past checks and update runs, newest first. A check opens to its own report.
function Show-QacHistoryPage($Panel, $Model) {
    $Panel.Children.Clear()
    $t = New-Text 'History' 24 '#101828' 'SemiBold'
    $t.FontFamily = New-Object Windows.Media.FontFamily('Segoe UI Variable Display, Segoe UI')
    [void]$Panel.Children.Add($t)
    $s = New-QacWrapText 'Your past checks and updates, newest first. Open a check to see its report and what changed since the one before.' 13.5 '#667085'
    $s.Margin = '0,4,0,18'
    [void]$Panel.Children.Add($s)
    $list = @()
    if ($Model) { $list = @($Model.history) }
    if ($list.Count -eq 0) {
        [void]$Panel.Children.Add((New-QacNote 'E946' '#F9FAFB' '#EAECF0' '#475467' 'Nothing here yet' 'Your checks and updates will be listed here.'))
        return
    }
    foreach ($h in $list) {
        $isCheck = ("$($h.kind)" -eq 'check')
        $card = New-QacCard '18,14,20,14'
        $card.Margin = '0,0,0,10'
        $g = New-Object Windows.Controls.Grid
        foreach ($w in @('Auto', '*', 'Auto')) { $cd = New-Object Windows.Controls.ColumnDefinition; $cd.Width = $w; $g.ColumnDefinitions.Add($cd) }
        if ($isCheck) {
            $cond = 'good'; if ([int]$h.score -lt 60) { $cond = 'poor' } elseif ([int]$h.score -lt 80) { $cond = 'fair' }
            $lead = New-QacRing $h.score "$($h.grade)" $cond 56
        } else {
            $lead = New-Object Windows.Controls.Grid
            $lead.Width = 56; $lead.Height = 56
            $e = New-Object Windows.Shapes.Ellipse
            $e.Width = 48; $e.Height = 48; $e.Fill = Get-Brush '#ECFDF3'
            [void]$lead.Children.Add($e)
            [void]$lead.Children.Add((New-Glyph 'E895' 20 '#067647'))
        }
        $lead.Margin = '0,0,18,0'
        [void]$g.Children.Add($lead)
        $sp = New-Object Windows.Controls.StackPanel
        $sp.VerticalAlignment = 'Center'
        [Windows.Controls.Grid]::SetColumn($sp, 1)
        $title = 'Check'; if (-not $isCheck) { $title = 'Updates' }
        [void]$sp.Children.Add((New-QacWrapText ($title + '  ' + [char]0x00B7 + '  ' + (Format-QacShort "$($h.at)")) 14.5 '#101828' 'SemiBold'))
        $sm = New-QacWrapText "$($h.summary)" 13 '#667085'
        $sm.Margin = '0,2,0,0'
        [void]$sp.Children.Add($sm)
        [void]$g.Children.Add($sp)
        if ($isCheck) {
            $go = New-Glyph 'E76C' 14 '#98A2B3'
            [Windows.Controls.Grid]::SetColumn($go, 2)
            [void]$g.Children.Add($go)
        }
        $card.Child = $g
        if ($isCheck) {
            # A button, so it can be reached and pressed with the keyboard and by assistive tools.
            $btn = New-Object Windows.Controls.Button
            $btn.Style = $script:QS.win.FindResource('Plain')
            $btn.Content = $card
            $btn.Tag = @{ action = 'openCheck'; arg = "$($h.at)" }
            [Windows.Automation.AutomationProperties]::SetAutomationId($btn, ('History-' + "$($h.at)"))
            [Windows.Automation.AutomationProperties]::SetName($btn, ($title + ' ' + (Format-QacShort "$($h.at)")))
            $btn.Add_Click({ param($s, $e) Invoke-QacAction $s.Tag.action $s.Tag.arg })
            [void]$Panel.Children.Add($btn)
        } else {
            [void]$Panel.Children.Add($card)
        }
    }
}

# One past check's own report, with a way back.
function Show-QacCheckDetail($Panel, $Model) {
    $Panel.Children.Clear()
    $row = New-Object Windows.Controls.StackPanel
    $row.Orientation = 'Horizontal'; $row.Margin = '0,0,0,16'
    [void]$row.Children.Add((New-QacButton 'Back to History' $false 'history'))
    [void]$Panel.Children.Add($row)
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
    [void]$L.Add('QAC COMPUTER UPDATER')
    [void]$L.Add('Computer report')
    [void]$L.Add($rule)
    if ($Model.computer -and $Model.computer.name) { [void]$L.Add("Computer:      $($Model.computer.name)") }
    if ($Model.computer -and $Model.computer.model) { [void]$L.Add("Model:         $($Model.computer.model)") }
    if ($Model.computer -and $Model.computer.os) { [void]$L.Add("Windows:       $($Model.computer.os)") }
    [void]$L.Add('Checked:       ' + (Format-QacLong "$($Model.lastChecked)"))
    [void]$L.Add($rule)
    [void]$L.Add('')
    [void]$L.Add("SCORE: $($Model.score) out of 100 (grade $($Model.grade))")
    foreach ($x in (ConvertTo-QacWrapped "$($Model.headline)" 76 '')) { [void]$L.Add($x) }
    $held = @($Model.heldDownBy | Where-Object { $_ })
    if ($held.Count -gt 0) { foreach ($x in (ConvertTo-QacWrapped ('Held down by: ' + ($held -join '; ')) 76 '')) { [void]$L.Add($x) } }
    [void]$L.Add('')
    $ch = $Model.changes
    if ($ch) {
        [void]$L.Add('WHAT CHANGED SINCE ' + (Format-QacShort "$($ch.from)").ToUpper())
        [void]$L.Add("  Score: $($ch.scoreBefore) -> $($ch.scoreAfter)")
        foreach ($grp in @(@('fixed', 'Fixed'), @('newProblems', 'New problems'), @('updated', 'Updated'))) {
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
            foreach ($x in (ConvertTo-QacWrapped ('- ' + $a.title + ': ' + $a.detail) 74 '  ')) { [void]$L.Add($x) }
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
            if (-not $mark) { $mark = '[i] ' }
            $tl = @(ConvertTo-QacWrapped ("$($it.title)") 70 '       ')
            if ($tl.Count -gt 0) { $tl[0] = '  ' + $mark + ' ' + $tl[0].Substring(7) }
            foreach ($x in $tl) { [void]$L.Add($x) }
            if ($it.detail) { foreach ($x in (ConvertTo-QacWrapped "$($it.detail)" 70 '       ')) { [void]$L.Add($x) } }
            if ($it.action -and ($it.status -eq 'warn' -or $it.status -eq 'fail')) { foreach ($x in (ConvertTo-QacWrapped ('What to do: ' + $it.action) 70 '       ')) { [void]$L.Add($x) } }
        }
    }
    $fl = @($Model.programs.flagged)
    if ($fl.Count -gt 0) {
        [void]$L.Add('')
        [void]$L.Add('PROGRAMS TO LOOK AT')
        foreach ($p in $fl) {
            $nm = "$($p.name)"; if ($p.version) { $nm += ' ' + $p.version }
            foreach ($x in (ConvertTo-QacWrapped $nm 70 '       ')) { [void]$L.Add('  ' + $x.Substring(2)) }
            if ($p.why) { foreach ($x in (ConvertTo-QacWrapped "$($p.why)" 70 '       ')) { [void]$L.Add($x) } }
        }
    }
    [void]$L.Add('')
    [void]$L.Add($rule)
    [void]$L.Add('Made by QAC Computer Updater on this computer. Nothing was sent anywhere.')
    return ($L -join $nl) + $nl
}
