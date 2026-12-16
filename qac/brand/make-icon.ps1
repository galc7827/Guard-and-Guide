# QAC icon: the Queen Anne Circle street sign (qac\DESIGN.md "The app icon"): a sign-green plate
# with a white inner border and "QAC" in the road-sign typeface (Bahnschrift Bold, which Windows
# has). Writes qac.ico (16-256 px) and qac-256.png. Run it again to redraw:
#   powershell -ExecutionPolicy Bypass -File qac\brand\make-icon.ps1
# Each size is drawn at its own pixel size, so the small ones stay sharp: at 16 px the border is a
# single pixel and the sign shows a bold "Q" (three letters cannot be read that small).
# -Icns also makes the Mac icon (needs the Mac, over ssh): the same sign with the Mac's rounder
# corners, set on the Mac icon grid with a soft shadow; it copies the iconset to /tmp on the Mac,
# runs iconutil there, copies QAC.icns back, and cleans up /tmp.
# Pure ASCII.
param([switch]$Icns, [string]$MacHost = 'mac')
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$here = $PSScriptRoot

$script:Green = [Drawing.Color]::FromArgb(255, 0x0E, 0x5C, 0x3A)
$script:White = [Drawing.Color]::White
$script:FontName = 'Bahnschrift'
if (-not ((New-Object Drawing.Text.InstalledFontCollection).Families | Where-Object { $_.Name -eq 'Bahnschrift' })) { $script:FontName = 'Segoe UI' }

# A rounded rectangle as a path.
function New-RoundRect([double]$X, [double]$Y, [double]$W, [double]$H, [double]$R) {
    $p = New-Object Drawing.Drawing2D.GraphicsPath
    $d = [single](2 * $R)
    $p.AddArc([single]$X, [single]$Y, $d, $d, 180, 90)
    $p.AddArc([single]($X + $W - 2 * $R), [single]$Y, $d, $d, 270, 90)
    $p.AddArc([single]($X + $W - 2 * $R), [single]($Y + $H - 2 * $R), $d, $d, 0, 90)
    $p.AddArc([single]$X, [single]($Y + $H - 2 * $R), $d, $d, 90, 90)
    $p.CloseFigure()
    return $p
}

# The letters as one path, spaced like a road sign, centred on their real outline (cap height),
# scaled so the word is $Height tall or $MaxW wide, whichever is smaller. Filled by the nonzero
# rule: the font's letters are made of overlapping outlines.
function New-WordPath([string]$Word, [double]$Cx, [double]$Cy, [double]$Height, [double]$MaxW, [double]$Track) {
    $fam = New-Object Drawing.FontFamily($script:FontName)
    $em = 1000.0
    $wp = New-Object Drawing.Drawing2D.GraphicsPath([Drawing.Drawing2D.FillMode]::Winding)
    $x = 0.0
    foreach ($ch in $Word.ToCharArray()) {
        $lp = New-Object Drawing.Drawing2D.GraphicsPath([Drawing.Drawing2D.FillMode]::Winding)
        $lp.AddString([string]$ch, $fam, [int][Drawing.FontStyle]::Bold, [single]$em, (New-Object Drawing.PointF(0, 0)), [Drawing.StringFormat]::GenericTypographic)
        $b = $lp.GetBounds()
        $m = New-Object Drawing.Drawing2D.Matrix
        $m.Translate([single]($x - $b.X), 0)
        $lp.Transform($m)
        $wp.AddPath($lp, $false)
        $x += $b.Width + $Track * $em
        $lp.Dispose()
    }
    $b = $wp.GetBounds()
    $k = [Math]::Min($Height / $b.Height, $MaxW / $b.Width)
    $m = New-Object Drawing.Drawing2D.Matrix
    $m.Translate([single]$Cx, [single]$Cy)
    $m.Scale([single]$k, [single]$k)
    $m.Translate([single](-($b.X + $b.Width / 2)), [single](-($b.Y + $b.Height / 2)))
    $wp.Transform($m)
    return $wp
}

# For the small sizes: each letter is drawn as hinted text (snapped to the pixel grid, so its
# stems stay sharp) on the sign's green, cut to the pixels it really covers, and set on whole pixels with $GapPx
# between letters, the word centred and its letters' tops level. The largest letters that fit
# $MaxW x $MaxH are used. $Family may be a narrower cut (Condensed) so the letters can be taller.
function Get-LetterInk([string]$Ch, [string]$Family, [int]$Em) {
    $side = $Em * 3
    $t = New-Object Drawing.Bitmap($side, $side, [Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [Drawing.Graphics]::FromImage($t)
    $g.Clear($script:Green)   # on the green itself: text smoothing onto a see-through picture comes out pale
    $g.TextRenderingHint = [Drawing.Text.TextRenderingHint]::AntiAliasGridFit
    $font = New-Object Drawing.Font((New-Object Drawing.FontFamily($Family)), [single]$Em, [Drawing.FontStyle]::Bold, [Drawing.GraphicsUnit]::Pixel)
    $g.DrawString($Ch, $font, (New-Object Drawing.SolidBrush($script:White)), [single]$Em, [single]$Em, [Drawing.StringFormat]::GenericTypographic)
    $g.Dispose(); $font.Dispose()
    $x1 = $side; $y1 = $side; $x2 = -1; $y2 = -1
    for ($y = 0; $y -lt $side; $y++) { for ($x = 0; $x -lt $side; $x++) {
        if ($t.GetPixel($x, $y).G -gt 0x5C + 24) { if ($x -lt $x1) { $x1 = $x }; if ($x -gt $x2) { $x2 = $x }; if ($y -lt $y1) { $y1 = $y }; if ($y -gt $y2) { $y2 = $y } }
    } }
    $rect = New-Object Drawing.Rectangle($x1, $y1, ($x2 - $x1 + 1), ($y2 - $y1 + 1))
    $ink = $t.Clone($rect, [Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $t.Dispose()
    return @{ Bmp = $ink; W = $rect.Width; H = $rect.Height }
}
function Write-SmallWord($G, [string]$Word, [string]$Family, [double]$Cx, [double]$Cy, [double]$MaxW, [double]$MaxH, [int]$GapPx) {
    for ($em = [int]($MaxH * 2); $em -gt 4; $em--) {
        $ls = @(foreach ($ch in $Word.ToCharArray()) { Get-LetterInk ([string]$ch) $Family $em })
        $w = ($ls | ForEach-Object { $_.W } | Measure-Object -Sum).Sum + $GapPx * ($ls.Count - 1)
        $capH = ($ls | ForEach-Object { $_.H } | Measure-Object -Minimum).Minimum   # the Q's tail may hang lower
        if ($w -le $MaxW -and $capH -le $MaxH) { break }
        foreach ($l in $ls) { $l.Bmp.Dispose() }
    }
    $x = [int][Math]::Floor($Cx - $w / 2 + 0.5)
    $y = [int][Math]::Floor($Cy - $capH / 2 + 0.5)
    foreach ($l in $ls) { $G.DrawImageUnscaled($l.Bmp, $x, $y); $x += $l.W + $GapPx; $l.Bmp.Dispose() }
}

# Draws the sign at $Px pixels. $Mac: the Mac's rounder corners on the Mac icon grid, with a shadow.
function New-IconBitmap([int]$Px, [switch]$Mac) {
    $bmp = New-Object Drawing.Bitmap($Px, $Px, [Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'
    $g.PixelOffsetMode = 'HighQuality'
    $g.Clear([Drawing.Color]::Transparent)
    if ($Mac) {
        # The Mac icon grid: the plate is 824 of 1024, a little above centre, leaving room for its shadow.
        $s = $Px * 824.0 / 1024.0
        $x0 = ($Px - $s) / 2; $y0 = $x0 - $Px * 0.008
        $radius = $s * 22.0 / 88.0
        for ($i = 6; $i -ge 1; $i--) {
            $sh = New-RoundRect ($x0 - $i * $Px / 512) ($y0 + $Px * 0.012 - $i * $Px / 512 + $i * $Px / 1024) ($s + 2 * $i * $Px / 512) ($s + 2 * $i * $Px / 512) ($radius + $i * $Px / 512)
            $g.FillPath((New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(10, 0x15, 0x20, 0x1A))), $sh)
            $sh.Dispose()
        }
    } else {
        # Windows: the plate fills the square, with a hair of air at the bigger sizes.
        $pad = if ($Px -ge 48) { [Math]::Round($Px * 0.03) } else { 0 }
        $s = $Px - 2 * $pad
        $x0 = $pad; $y0 = $pad
        $radius = $s * 14.0 / 88.0
    }
    $plate = New-RoundRect $x0 $y0 $s $s $radius
    $g.FillPath((New-Object Drawing.SolidBrush($script:Green)), $plate)

    if ($Px -le 32 -and -not $Mac) {
        # Small sizes: the white border is a one-pixel ring on whole pixels, the letters hinted. At
        # 16 px only the Q (three letters cannot be read that small).
        $in = if ($Px -le 16) { 1 } else { 2 }
        $or = [Math]::Max(1.0, $radius - $in)
        $ring = New-RoundRect $in $in ($Px - 2 * $in) ($Px - 2 * $in) $or
        $ring.AddPath((New-RoundRect ($in + 1) ($in + 1) ($Px - 2 * $in - 2) ($Px - 2 * $in - 2) ([Math]::Max(0.5, $or - 1))), $false)
        $ring.FillMode = [Drawing.Drawing2D.FillMode]::Alternate
        $g.FillPath((New-Object Drawing.SolidBrush($script:White)), $ring)
        $room = $Px - 2 * $in - 2
        if ($Px -le 16) { Write-SmallWord $g 'Q' $script:FontName ($Px / 2) ($Px / 2) ($room - 2) ($room - 3) 0 }
        elseif ($Px -le 24) { Write-SmallWord $g 'QAC' ($script:FontName + ' SemiCondensed') ($Px / 2) ($Px / 2) ($room - 1) 9 1 }
        else { Write-SmallWord $g 'QAC' ($script:FontName + ' SemiCondensed') ($Px / 2) ($Px / 2) ($room - 4) 12 1 }
    } else {
        # The white inner border: 6/88 in, 3/88 wide, corners 9/88.
        $inset = $s * 6.0 / 88.0
        $bw = [Math]::Max(1.0, $s * 3.0 / 88.0)
        if ($Px -le 48 -and -not $Mac) { $inset = [Math]::Round($inset); $bw = [Math]::Max(1.0, [Math]::Round($bw)) }
        $ix = $x0 + $inset + $bw / 2; $iy = $y0 + $inset + $bw / 2; $iw = $s - 2 * $inset - $bw
        $pen = New-Object Drawing.Pen($script:White, [single]$bw)
        $pen.LineJoin = 'Round'
        $g.DrawPath($pen, (New-RoundRect $ix $iy $iw $iw ([Math]::Max(1.0, $s * 9.0 / 88.0 - $inset / 2))))
        # QAC in the road-sign letters, spaced like the sign.
        $inner = $iw - $bw
        $h = $s * 0.30; $w = $inner * 0.80; $track = 0.06
        if ($Px -le 48 -and -not $Mac) { $h = $s * 0.34; $w = $inner * 0.86; $track = 0.05 }
        $word = New-WordPath 'QAC' ($x0 + $s / 2) ($y0 + $s / 2) $h $w $track
        $g.FillPath((New-Object Drawing.SolidBrush($script:White)), $word)
    }
    $g.Dispose()
    return $bmp
}

function Get-PngBytes([Drawing.Bitmap]$Bmp) {
    $ms = New-Object IO.MemoryStream
    $Bmp.Save($ms, [Drawing.Imaging.ImageFormat]::Png)
    return , $ms.ToArray()
}

# Windows: .ico with PNG frames, and a 256 px PNG.
$sizes = 16, 24, 32, 48, 64, 128, 256
$pngs = foreach ($s in $sizes) { $b = New-IconBitmap $s; $bytes = Get-PngBytes $b; $b.Dispose(); , $bytes }
$out = New-Object IO.MemoryStream
$w = New-Object IO.BinaryWriter($out)
$w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$sizes.Count)
$offset = 6 + 16 * $sizes.Count
for ($k = 0; $k -lt $sizes.Count; $k++) {
    $side = $sizes[$k] % 256
    $w.Write([byte]$side); $w.Write([byte]$side); $w.Write([byte]0); $w.Write([byte]0)
    $w.Write([uint16]1); $w.Write([uint16]32)
    $w.Write([uint32]$pngs[$k].Length); $w.Write([uint32]$offset)
    $offset += $pngs[$k].Length
}
foreach ($p in $pngs) { $w.Write([byte[]]$p) }
$w.Flush()
[IO.File]::WriteAllBytes((Join-Path $here 'qac.ico'), $out.ToArray())
[IO.File]::WriteAllBytes((Join-Path $here 'qac-256.png'), $pngs[$sizes.Count - 1])
Write-Host 'Made qac.ico and qac-256.png'

# Mac: the iconset (kept only in the temp folder), made into QAC.icns by iconutil on the Mac.
if ($Icns) {
    $work = Join-Path ([IO.Path]::GetTempPath()) ('qac-iconset-' + [guid]::NewGuid().ToString('N'))
    $set = Join-Path $work 'QAC.iconset'
    New-Item -ItemType Directory -Path $set -Force | Out-Null
    try {
        $specs = @(@(16, 'icon_16x16'), @(32, 'icon_16x16@2x'), @(32, 'icon_32x32'), @(64, 'icon_32x32@2x'), @(128, 'icon_128x128'), @(256, 'icon_128x128@2x'), @(256, 'icon_256x256'), @(512, 'icon_256x256@2x'), @(512, 'icon_512x512'), @(1024, 'icon_512x512@2x'))
        foreach ($s in $specs) {
            $b = New-IconBitmap $s[0] -Mac
            [IO.File]::WriteAllBytes((Join-Path $set ($s[1] + '.png')), (Get-PngBytes $b))
            $b.Dispose()
        }
        $remote = '/tmp/qac-icon-' + [guid]::NewGuid().ToString('N').Substring(0, 8)
        & ssh -o BatchMode=yes $MacHost "mkdir -p $remote" ; if ($LASTEXITCODE) { throw 'ssh to the Mac failed.' }
        try {
            & scp -o BatchMode=yes -r $set "${MacHost}:$remote/" ; if ($LASTEXITCODE) { throw 'scp to the Mac failed.' }
            & ssh -o BatchMode=yes $MacHost "iconutil -c icns -o $remote/QAC.icns $remote/QAC.iconset" ; if ($LASTEXITCODE) { throw 'iconutil failed.' }
            & scp -o BatchMode=yes "${MacHost}:$remote/QAC.icns" (Join-Path $here 'QAC.icns') ; if ($LASTEXITCODE) { throw 'scp from the Mac failed.' }
        } finally {
            & ssh -o BatchMode=yes $MacHost "rm -rf $remote"
        }
        Write-Host 'Made QAC.icns'
    } finally { Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue }
}
