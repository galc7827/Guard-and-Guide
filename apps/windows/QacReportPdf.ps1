# Local, searchable Letter PDF. PDFsharp is loaded only when a report is saved.
# Use the same title, detail and program helpers as the displayed check.
function Get-QacReportTitle($Model) {
    if ($Model.changes.afterUpdate) { return 'Computer Health After Updates' }
    if ($null -eq $Model.changes) { return 'Computer Health Before Updates' }
    return 'Computer Health Report'
}

function Get-QacPdfFileName($Model) {
    $day = ConvertTo-QacLocal "$($Model.lastChecked)"
    $name = 'Guard & Guide - ' + (Get-QacReportTitle $Model)
    if ($day) { $name += ' - ' + $day.ToString("MMM d, yyyy 'at' h-mm-ss tt", [Globalization.CultureInfo]::InvariantCulture) }
    return ConvertTo-QacFileName $name '.pdf'
}

function Write-QacReportPdf($Model, [string]$Path) {
    $ErrorActionPreference = 'Stop'
    if ($null -eq $Model.score) { throw 'Check your computer first.' }
    if (-not ('PdfSharp.Pdf.PdfDocument' -as [type])) {
        [void][Reflection.Assembly]::LoadFrom([IO.Path]::Combine($PSScriptRoot, 'PdfSharp.dll'))
    }
    Add-Type -AssemblyName PresentationCore, WindowsBase
    $doc = [PdfSharp.Pdf.PdfDocument]::new()
    $ch = $Model.changes
    $after = [bool]$ch.afterUpdate
    $doc.Info.Title = Get-QacReportTitle $Model
    $doc.Info.Author = 'Guard & Guide'
    $doc.Info.Creator = 'Guard & Guide ' + $script:QacVersion
    # For screen readers: the language, and the title in place of the file's name.
    $doc.Language = 'en-CA'
    $doc.ViewerPreferences.DisplayDocTitle = $true
    $state = @{ g = $null; y = 0; fonts = @{}; colors = @{} }
    $ink = '142A40'; $body = '354B60'; $muted = '50667A'; $teal = '086B66'; $line = 'D9E4E8'
    $labels = @{ improved = 'Improved'; limit = 'Limit'; pass = 'Good'; fail = 'To fix'; warn = 'Review'; info = 'Note'; unknown = 'Not known'; optional = 'Optional' }
    $tones = @{ improved = $teal; limit = $muted; pass = $teal; fail = 'AC3329'; warn = '924E09'; info = '275F9A'; unknown = $muted; optional = $teal }
    $fills = @{ improved = 'E3F5EF'; limit = 'EEF2F5'; pass = 'E3F5EF'; fail = 'FDEAE7'; warn = 'FFF0D8'; info = 'E9F2FF'; unknown = 'EEF2F5'; optional = 'E3F5EF' }

    function Color([string]$Hex) {
        if (!$state.colors[$Hex]) {
            $state.colors[$Hex] = [PdfSharp.Drawing.XColor]::FromArgb([Convert]::ToInt32(('FF' + $Hex),16))
        }
        return $state.colors[$Hex]
    }
    function Brush($Hex) { return [PdfSharp.Drawing.XSolidBrush]::new((Color $Hex)) }
    function Pen($Hex, $Width) { return [PdfSharp.Drawing.XPen]::new((Color $Hex), $Width) }
    function Font($Size, $Bold) {
        $key = "$Size-$Bold"
        if (!$state.fonts[$key]) {
            $style = if ($Bold) { 'Bold' } else { 'Regular' }
            $state.fonts[$key] = [PdfSharp.Drawing.XFont]::new('Segoe UI', $Size, $style, [PdfSharp.Drawing.XPdfFontOptions]::UnicodeDefault)
        }
        return $state.fonts[$key]
    }
    # PDFsharp puts one letter after another, from Segoe UI only. A line with other scripts (Chinese,
    # Arabic, Hindi), emoji or loose accents is measured and drawn by Windows, as shapes.
    $other = '[^ -~\u00A0-\u00AC\u00AE-\u024F\u0370-\u04FF\u1E00-\u1EFF\u2010-\u2022\u2026\u20AC\u2122]'
    function Shaped([string]$Text, $Font) {
        $weight = if ($Font.Bold) { [Windows.FontWeights]::Bold } else { [Windows.FontWeights]::Normal }
        $face = [Windows.Media.Typeface]::new([Windows.Media.FontFamily]::new('Segoe UI'), [Windows.FontStyles]::Normal, $weight, [Windows.FontStretches]::Normal)
        return [Windows.Media.FormattedText]::new($Text, [Globalization.CultureInfo]::InvariantCulture, 'LeftToRight', $face, $Font.Size, [Windows.Media.Brushes]::Black)
    }
    function WidthOf([string]$Text, $Font) {
        if ($Text -cmatch $other) { return (Shaped $Text $Font).Width }
        return $state.g.MeasureString($Text, $Font).Width
    }
    function Label([string]$Text, $X, $Y, $Size, $Hex, $Bold = $false, $Align = 'left') {
        if (!$Text) { return }
        $font = Font $Size $Bold
        if ($Align -ne 'left') {
            $width = WidthOf $Text $font
            if ($Align -eq 'right') { $X -= $width } else { $X -= $width / 2 }
        }
        if ($Text -cnotmatch $other) {
            $state.g.DrawString($Text, $font, (Brush $Hex), [double]$X, [double]($Y + $Size))
            return
        }
        $shaped = Shaped $Text $font
        $shapes = $shaped.BuildGeometry([Windows.Point]::new($X, $Y + $Size - $shaped.Baseline))
        $path = [PdfSharp.Drawing.XGraphicsPath]::new()
        $path.FillMode = 'Winding'
        foreach ($figure in $shapes.GetFlattenedPathGeometry(0.05, 'Absolute').Figures) {
            $points = [Collections.Generic.List[PdfSharp.Drawing.XPoint]]::new()
            $points.Add([PdfSharp.Drawing.XPoint]::new($figure.StartPoint.X, $figure.StartPoint.Y))
            foreach ($part in $figure.Segments) {
                foreach ($p in $(if ($part.Points) { $part.Points } else { $part.Point })) { $points.Add([PdfSharp.Drawing.XPoint]::new($p.X, $p.Y)) }
            }
            $path.StartFigure()
            $path.AddLines($points.ToArray())
            $path.CloseFigure()
        }
        $state.g.DrawPath((Brush $Hex), $path)
        # The letters PDFsharp does have, unseen: a search and a screen reader find them.
        $plain = ($Text -creplace $other, '').Trim()
        if ($plain) { $state.g.DrawString($plain, $font, [PdfSharp.Drawing.XBrushes]::Transparent, [double]$X, [double]($Y + $Size)) }
    }
    function Box($X, $Y, $W, $H, $Hex, $R = 6) {
        $state.g.DrawRoundedRectangle((Brush $Hex), $X, $Y, $W, $H, $R, $R)
    }
    function Rule($Y) { $state.g.DrawLine((Pen $line 0.75), 40, $Y, 572, $Y) }
    function Wrap([string]$Text, $Width, $Size, $Bold = $false) {
        $font = Font $Size $Bold
        $Text = ($Text -replace '[\s\p{Cc}]+', ' ').Trim()
        # Accents stored apart from their letters are put together: a search then finds the word. (Not in a
        # text with half a character: it stays as it is.)
        try { $Text = $Text.Normalize() } catch {}
        if (!$Text) { return }
        # Most texts fit on one line: measured once, not word by word.
        if ((WidthOf $Text $font) -le $Width) { return $Text }
        $current = ''
        foreach ($word in $Text.Split(' ')) {
            $candidate = ($current + ' ' + $word).TrimStart()
            if ((WidthOf $candidate $font) -le $Width) { $current = $candidate; continue }
            if ($current) { $current }
            $current = $word
            # Split long names at text element boundaries, including non-BMP characters.
            if ((WidthOf $word $font) -gt $Width) {
                $current = ''
                $it = [Globalization.StringInfo]::GetTextElementEnumerator($word)
                while ($it.MoveNext()) {
                    $el = $it.GetTextElement()
                    if ($current -and (WidthOf ($current + $el) $font) -gt $Width) { $current; $current = '' }
                    $current += $el
                }
            }
        }
        if ($current) { $current }
    }
    function NewPage {
        if ($state.g) { $state.g.Dispose() }
        $page = $doc.AddPage()
        $page.Size = [PdfSharp.PageSize]::Letter
        $state.g = [PdfSharp.Drawing.XGraphics]::FromPdfPage($page)
        $g = $state.g
        # A check mark and the same masthead on continuation pages.
        $g.DrawEllipse((Brush $teal), 40, 29, 19, 19)
        $check = Pen 'FFFFFF' 1.9
        $g.DrawLine($check, 45, 38, 48, 41)
        $g.DrawLine($check, 48, 41, 54, 35)
        Label 'Guard & Guide' 66 29 13 $teal $true
        Label ('Checked ' + (Format-QacShort "$($Model.lastChecked)")) 572 31 10 $muted $false right
        Rule 60
        Rule 742
        Label 'Guard & Guide did not share this report.' 306 753 9 $muted
        Label ('Guard & Guide ' + $script:QacVersion + '   /   Computer health report') 40 753 9 $muted
        Label ('Page ' + $doc.PageCount) 572 753 9 $muted $true right
        $state.y = 72
    }
    function Section([string]$Title, $Reserve) {
        if ($state.y + 44 + $Reserve -gt 730 -and $state.y -gt 72) { NewPage }
        Label $Title 40 ($state.y + 7) 16 $ink $true
        $state.y += 39
    }
    # Lay out each row before drawing it so headings stay with their first result
    # and normal findings never break across pages. Very long rows continue safely.
    function Row($Section, $Status, $Title, $Details, $Action, $Large = $false) {
        if (!$labels.ContainsKey("$Status")) { $Status = 'unknown' }
        $size = if ($Large) { 13 } else { 11.5 }
        $rows = [Collections.Generic.List[object]]::new()
        foreach ($t in (Wrap $Title 433 $size $true)) { $rows.Add(@($t,$size,$ink,$true,($size + 5))) }
        foreach ($d in $Details) {
            foreach ($t in (Wrap $d 433 10.5)) { $rows.Add(@($t,10.5,$body,$false,15)) }
        }
        if ($Action) {
            foreach ($t in (Wrap $Action 433 11 $true)) { $rows.Add(@($t,11,$teal,$true,16)) }
        }
        $height = 18
        foreach ($r in $rows) { $height += $r[4] }
        if ($Section) { Section $Section ([math]::Min(610, $height)) }
        elseif ($state.y + $height -gt 730 -and $state.y -gt 115) { NewPage }
        $pos = 0
        while ($pos -lt $rows.Count) {
            $y = $state.y
            Box 40 ($y + 8) 81 21 $fills[$Status] 10
            Label $labels[$Status] 80.5 ($y + 11) 10 $tones[$Status] $true center
            $state.y += 8
            while ($pos -lt $rows.Count -and $state.y + $rows[$pos][4] -le 724) {
                $r = $rows[$pos++]
                Label $r[0] 136 $state.y $r[1] $r[2] $r[3]
                $state.y += $r[4]
            }
            $state.y += 9
            Rule $state.y
            if ($pos -lt $rows.Count) { NewPage; Section 'Continued' 40 }
        }
    }
    try {
        NewPage
        Label $doc.Info.Title 40 73 25 $ink $true
        $state.y = 110
        $comp = $Model.computer
        $who = @($comp.name, $comp.model, $comp.os) | Where-Object { $_ } | Select-Object -Unique
        foreach ($t in (Wrap ($who -join '   /   ') 530 11)) {
            if ($state.y -gt 700) { NewPage }
            Label $t 40 $state.y 11 $muted
            $state.y += 15
        }
        # The steps are numbered: saving the files from a drive that may be failing comes before any other.
        $att = @()
        foreach ($a in @($Model.attention | Where-Object { $_ })) {
            if ($a.id -eq 'disk-health' -and $a.status -eq 'fail') { $att = @($a) + $att } else { $att += $a }
        }
        $n = $att.Count
        $summary = if (!$n) { 'No problems found in the completed checks.' } elseif ($n -eq 1) { '1 item needs attention.' } else { "$n items need attention." }
        if ($after) {
            $summary = "Before: $($ch.scoreBefore) / 100 on $(Format-QacShort $ch.from)."
            $summary += "  Now: $($Model.score) / 100."
        } elseif ($ch) { $summary += "  Previous score: $($ch.scoreBefore) / 100." }
        $heads = @(Wrap ("$($Model.headline)" -split ':')[0] 369 17 $true)
        $summaryLines = @(Wrap $summary 369 11)
        $h = [Math]::Max(122, 60 + 22 * $heads.Count + 16 * $summaryLines.Count)
        if ($state.y + $h + 16 -gt 730) { NewPage }
        $y = $state.y + 13
        Box 40 $y 532 $h 'EAF6F4' 14
        $cy = $y + $h / 2
        $score = [int]$Model.score
        $state.g.DrawEllipse((Pen 'CBDDDC' 8), 63, ($cy-42), 84, 84)
        if ($score -ge 100) { $state.g.DrawEllipse((Pen $teal 8), 63, ($cy-42), 84, 84) }
        elseif ($score -gt 0) { $state.g.DrawArc((Pen $teal 8), 63, ($cy-42), 84, 84, -90, ($score*3.6)) }
        Label "$score" 105 ($cy-24) 28 $ink $true center
        Label 'out of 100' 105 ($cy+9) 9 $muted $false center
        $top = $cy - (21 + $heads.Count * 22 + $summaryLines.Count * 16) / 2
        Label ("HEALTH SCORE    /    GRADE $($Model.grade)") 179 $top 9 $teal $true
        $top += 18
        foreach ($t in $heads) { Label $t 179 $top 17 $ink $true; $top += 22 }
        $top += 4
        foreach ($t in $summaryLines) { Label $t 179 $top 11 $body; $top += 16 }
        $state.y = $y + $h + 10
        if ($after) {
            $heading = 'What improved'
            foreach ($pair in @(@('fixed','Fixed'),@('better','Better, with more to do'))) {
                $values = @($ch.($pair[0]) | Where-Object { $_ })
                if ($values.Count) {
                    $badge = if ($pair[0] -eq 'better') { 'improved' } else { 'pass' }
                    Row $heading $badge $pair[1] @($values -join "  $([char]0x2022)  ") ''
                    $heading = ''
                }
            }
            if ($heading) { Row $heading info 'The follow-up check found no confirmed improvements.' @() '' }
            $next = @()
            $limits = @()
            foreach ($a in $att) {
                # (A drive that may be failing is no limit: saving the files comes first. Nor is a browser that gets
                # no more updates: a newer Windows helps.)
                if ($a.id -in @('storage-type','battery','memory')) {
                    $limits += $a
                } else { $next += $a }
            }
            $upgrade = Get-QacItem $Model 'os-latest'
            if ($upgrade.status -eq 'info' -and $upgrade.detail -like 'Windows 11 not supported:*') {
                $limits += @{status='info'; title='Windows 11 is not supported on this computer'; detail=[regex]::Replace($upgrade.detail, '^Windows 11 not supported: (.)', { param($m) $m.Groups[1].Value.ToUpperInvariant() })}
            }
            $remaining = if ($next.Count) { ($next.title -join "  $([char]0x2022)  ") } else { 'No other problems were found in the completed checks.' }
            $blocked = if ($limits.Count) { ($limits.title -join "  $([char]0x2022)  ") } else { 'No hardware or support limits were confirmed.' }
            $nextBadge = if ($next.Count) { $next[0].status } else { 'info' }
            $limitBadge = if ($limits.Count) { 'limit' } else { 'info' }
            Row 'What can still improve' $nextBadge $remaining @() ''
            Row 'What updates cannot fix' $limitBadge $blocked @() ''
            if ($ch.updated.Count) { Row 'Work completed' info 'Done on the Updates page' @($ch.updated -join "  $([char]0x2022)  ") '' }
            $heading = 'Next steps'
            if ($next.Count) { $att = $next } else { $att = @() }
        } else { $heading = 'What to do first' }
        $i = 0
        foreach ($a in $att) {
            $tx = Get-QacTexts $a
            $i++
            Row $heading $a.status "$i. $($a.title)" @($tx.detail,$tx.explain) $a.action $true
            $heading = ''
        }
        if ($after) {
            $heading = 'Hardware and support limits'
            foreach ($a in $limits) {
                $tx = Get-QacTexts $a
                Row $heading $a.status $a.title @($tx.detail,$tx.explain) $a.action $true
                $heading = ''
            }
        }
        if ($ch) {
            $heading = 'Changes since ' + (Format-QacShort "$($ch.from)")
            foreach ($pair in @(@('fixed','Fixed'),@('better','Improved'),@('nowCounted','Now counted'),@('newProblems','New'),@('worse','Worse'),@('leftAlone','Left as chosen'),@('notCounted','No longer counted'),@('updated','Done'))) {
                if ($after -and $pair[0] -in @('fixed','better','updated')) { continue }
                $values = @($ch.($pair[0]) | Where-Object { $_ })
                if ($values.Count) {
                    Row $heading info $pair[1] @($values -join "  $([char]0x2022)  ") ''
                    $heading = ''
                }
            }
        }
        $heading = 'Optional steps that do not affect your score'
        foreach ($a in $Model.optional) {
            $tx = Get-QacTexts $a
            Row $heading optional $a.title @($tx.detail,$tx.explain) $a.action
            $heading = ''
        }
        $heading = 'Programs to review'
        foreach ($p in $Model.programs.flagged) {
            Row $heading warn (Get-QacProgramName $p) @((Get-QacProgramWhy $p)) ''
            $heading = ''
        }
        $counts = @(0,0,0,0)
        $total = 0
        foreach ($sec in $Model.sections) {
            foreach ($item in $sec.items) {
                $k = switch ($item.status) { pass {0} fail {1} warn {1} info {2} default {3} }
                $counts[$k]++
                $total++
            }
        }
        if ($total) {
            Section 'Check results' 165
            $names = @('Good','To fix or review','Notes','Not known')
            if ($counts[2] -eq 1) { $names[2] = 'Note' }
            $colors = @($teal,'C9701C','3476B8','778899')
            $x = 40
            for ($i = 0; $i -lt 4; $i++) {
                $w = 532.0 * $counts[$i] / $total
                if ($w -gt 0) { $state.g.DrawRectangle((Brush $colors[$i]), $x, $state.y, $w, 7) }
                $x += $w
                Box (40+$i*133) ($state.y+18) 8 8 $colors[$i] 2
                Label ("$($counts[$i])  $($names[$i])") (54+$i*133) ($state.y+14) 10 $body $true
            }
            Label 'The score is Guard & Guide''s own. A result marked "Not known" could not be verified.' 40 ($state.y+35) 10 $muted
            $state.y += 56
        }
        foreach ($s in $Model.sections) {
            $heading = $s.title
            foreach ($it in $s.items) {
                $detail = "$($it.detail)".Trim()
                if ($detail -eq 'Unknown' -or (Test-QacInTitle "$($it.title)" $detail)) { $detail = '' }
                Row $heading $it.status $it.title @($detail) ''
                $heading = ''
            }
        }
        $state.g.Dispose()
        $state.g = $null
        # Finish the document before replacing a previous report.
        $stream = $null
        $temp = [IO.Path]::Combine([IO.Path]::GetDirectoryName($Path), [IO.Path]::GetRandomFileName())
        try {
            $stream = [IO.File]::Open($temp, 'CreateNew', 'Write', 'None')
            try { $doc.Save($stream, $false) } finally { $stream.Dispose() }
            if ([IO.File]::Exists($Path)) { [IO.File]::Replace($temp, $Path, [NullString]::Value) }
            else { [IO.File]::Move($temp, $Path) }
        } finally { if ($stream -and [IO.File]::Exists($temp)) { [IO.File]::Delete($temp) } }
    } finally {
        if ($state.g) { $state.g.Dispose() }
        $doc.Dispose()
    }
}
