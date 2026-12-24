# The Guard & Guide icon (docs\DESIGN.md "The app icon"): a lighthouse, white on a deep navy plate,
# its lamp and its beam teal. Writes qac.ico (16 to 256 px) and qac-256.png. Run it again to redraw:
#   powershell -ExecutionPolicy Bypass -File apps\brand\make-icon.ps1
# -Icns also makes the Mac's QAC.icns: the same drawing, set on the Mac icon grid with a soft shadow;
# Apple's iconutil packs it on a Mac (over ssh, in a folder of its own under /tmp, removed after).
# -Try <folder> only writes the pictures there, to look at.
# Pure ASCII.
param([switch]$Icns, [string]$MacHost = 'mac', [string]$Try = '')
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationCore, PresentationFramework, WindowsBase
$here = $PSScriptRoot

function Get-Colour([string]$Hex) { return (New-Object Windows.Media.SolidColorBrush ([Windows.Media.ColorConverter]::ConvertFromString($Hex))) }
$script:Navy = Get-Colour '#0F2A3D'; $script:Teal = Get-Colour '#2DD4BF'; $script:White = Get-Colour '#FFFFFF'

# The parts, on a 128 grid (x from the left, y from the top): roof, lamp and gallery as left, right,
# top, bottom; tower as top left, top right, bottom left, bottom right, top, bottom; beam as left,
# right, then top and bottom at its left end, then at its right end.
$script:Grid = @{
    Roof = 30, 60, 18, 32; Lamp = 34, 56, 35, 49; Gallery = 28, 62, 53, 60
    Tower = 34, 56, 26, 64, 64, 110; Beam = 61, 112, 38, 46, 22, 62
}
# The smallest sizes are drawn by hand, in whole pixels, so they stay sharp.
$script:Small = @{
    16 = @{ Roof = 4, 8, 2, 4; Lamp = 5, 7, 4, 6; Gallery = 3, 9, 6, 7; Tower = 4, 8, 3, 9, 8, 14; Beam = 8, 14, 4.5, 5.5, 2, 8 }
    20 = @{ Roof = 5, 10, 3, 5; Lamp = 6, 9, 5, 8; Gallery = 4, 11, 8, 9; Tower = 5, 10, 4, 11, 10, 17; Beam = 10, 17, 6, 7, 3, 10 }
    24 = @{ Roof = 6, 12, 3, 6; Lamp = 7, 11, 6, 9; Gallery = 5, 13, 9, 11; Tower = 6, 12, 5, 13, 12, 21; Beam = 12, 21, 7, 8, 4, 11 }
}

# The parts in pixels, for a plate of $Side pixels at ($X, $Y): by hand, or the grid rounded to whole pixels.
function Get-Parts([double]$X, [double]$Y, [double]$Side) {
    $at = @{}
    $hand = $(if ($X -eq 0 -and $script:Small[[int]$Side]) { $script:Small[[int]$Side] } else { $null })
    foreach ($n in $script:Grid.Keys) {
        # (which of its numbers go across; the others go down)
        $across = $(if ($n -eq 'Tower') { 0, 1, 2, 3 } else { 0, 1 })
        $v = @()
        for ($i = 0; $i -lt $script:Grid[$n].Count; $i++) {
            $o = $(if ($across -contains $i) { $X } else { $Y })
            if ($hand) { $v += [double]$hand[$n][$i] }
            elseif ($Side -lt 100) { $v += $o + [Math]::Round($script:Grid[$n][$i] * $Side / 128, [MidpointRounding]::AwayFromZero) }
            else { $v += $o + $script:Grid[$n][$i] * $Side / 128 }
        }
        $at[$n] = $v
    }
    return $at
}

# A shape with softly rounded corners: drawn $R smaller all round, with an outline 2 x $R wide.
function Add-Shape($Dc, $Brush, [double]$R, [string]$Path) {
    $pen = New-Object Windows.Media.Pen $Brush, (2 * $R)
    $pen.LineJoin = 'Round'
    $Dc.DrawGeometry($Brush, $pen, [Windows.Media.Geometry]::Parse($Path))
}
function Join-Path2([object[]]$Points) {
    $c = [Globalization.CultureInfo]::InvariantCulture
    return 'M ' + ((@($Points) | ForEach-Object { ([double]$_[0]).ToString('0.###', $c) + ',' + ([double]$_[1]).ToString('0.###', $c) }) -join ' L ') + ' Z'
}

# The icon at $Px pixels. $Mac: on the Mac icon grid (the plate 824 of 1024, a little above the middle
# for its shadow) from 128 px up; smaller ones fill more of the square, on whole pixels.
function New-Icon([int]$Px, [switch]$Mac) {
    if ($Mac) {
        $x = $(if ($Px -ge 128) { $Px * 100.0 / 1024 } elseif ($Px -ge 64) { [Math]::Round($Px * 0.07) } elseif ($Px -ge 32) { 1.0 } else { 0.0 })
        $y = $(if ($Px -ge 128) { $Px * 91.808 / 1024 } else { $x })
    } else {
        $x = $(if ($Px -ge 48) { [Math]::Round($Px * 0.03) } else { 0.0 }); $y = $x
    }
    $side = $Px - 2 * $x
    $v = New-Object Windows.Media.DrawingVisual
    if ($Mac -and $Px -ge 64) {
        # (the shadow alone, drawn first: blurred, a little lower than the plate)
        $s = New-Object Windows.Media.DrawingVisual
        $d = $s.RenderOpen()
        $k = Get-Colour '#101828'; $k.Opacity = 0.3
        $d.DrawRoundedRectangle($k, $null, (New-Object Windows.Rect $x, ($y + $Px * 10.0 / 1024), $side, $side), ($side * 28 / 128), ($side * 28 / 128))
        $d.Close()
        $b = New-Object Windows.Media.Effects.BlurEffect; $b.Radius = $Px * 24.0 / 1024; $s.Effect = $b
        [void]$v.Children.Add($s)
    }
    $m = New-Object Windows.Media.DrawingVisual
    $dc = $m.RenderOpen()
    $dc.DrawRoundedRectangle($script:Navy, $null, (New-Object Windows.Rect $x, $y, $side, $side), ($side * 28 / 128), ($side * 28 / 128))
    $p = Get-Parts $x $y $side
    $r = 2.5 * $side / 128
    foreach ($n in 'Lamp', 'Gallery') {
        $q = $p[$n]
        $dc.DrawRoundedRectangle($(if ($n -eq 'Lamp') { $script:Teal } else { $script:White }), $null, (New-Object Windows.Rect $q[0], $q[2], ($q[1] - $q[0]), ($q[3] - $q[2])), $r, $r)
    }
    $q = $p.Beam
    Add-Shape $dc $script:Teal $r (Join-Path2 @(@(($q[0] + $r), ([Math]::Min($q[2] + $r, ($q[2] + $q[3]) / 2 - 0.01))), @(($q[1] - $r), ($q[4] + 1.6 * $r)), @(($q[1] - $r), ($q[5] - 1.6 * $r)), @(($q[0] + $r), ([Math]::Max($q[3] - $r, ($q[2] + $q[3]) / 2 + 0.01)))))
    $q = $p.Tower
    Add-Shape $dc $script:White $r (Join-Path2 @(@(($q[0] + $r), ($q[4] + $r)), @(($q[1] - $r), ($q[4] + $r)), @(($q[3] - $r), ($q[5] - $r)), @(($q[2] + $r), ($q[5] - $r))))
    $q = $p.Roof
    $c = [Globalization.CultureInfo]::InvariantCulture
    $f = { param($n) ([double]$n).ToString('0.###', $c) }
    $rx = ($q[1] - $q[0]) / 2 - $r; $ry = $q[3] - $q[2] - 2 * $r
    Add-Shape $dc $script:White $r ('M ' + (& $f ($q[0] + $r)) + ',' + (& $f ($q[3] - $r)) + ' A ' + (& $f $rx) + ',' + (& $f $ry) + ' 0 0 1 ' + (& $f ($q[1] - $r)) + ',' + (& $f ($q[3] - $r)) + ' Z')
    $dc.Close()
    [void]$v.Children.Add($m)
    $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap $Px, $Px, 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
    $bmp.Render($v)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
    $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
    $ms = New-Object IO.MemoryStream
    $enc.Save($ms)
    return , $ms.ToArray()
}

$sizes = 16, 20, 24, 30, 32, 36, 40, 48, 60, 64, 72, 80, 96, 128, 256
$macSizes = @(@(16, 'icon_16x16'), @(32, 'icon_16x16@2x'), @(32, 'icon_32x32'), @(64, 'icon_32x32@2x'), @(128, 'icon_128x128'), @(256, 'icon_128x128@2x'), @(256, 'icon_256x256'), @(512, 'icon_256x256@2x'), @(512, 'icon_512x512'), @(1024, 'icon_512x512@2x'))
if ($Try) {
    New-Item -ItemType Directory -Path $Try -Force | Out-Null
    foreach ($s in $sizes) { [IO.File]::WriteAllBytes((Join-Path $Try "win-$s.png"), (New-Icon $s)) }
    foreach ($s in 16, 32, 64, 128, 256, 512, 1024) { [IO.File]::WriteAllBytes((Join-Path $Try "mac-$s.png"), (New-Icon $s -Mac)) }
    Write-Host "Pictures in $Try"
    return
}

# Windows: an .ico of PNG frames, and a 256 px PNG.
$pngs = foreach ($s in $sizes) { , (New-Icon $s) }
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

if ($Icns) {
    $work = Join-Path ([IO.Path]::GetTempPath()) ('gg-iconset-' + [guid]::NewGuid().ToString('N'))
    $set = Join-Path $work 'QAC.iconset'
    New-Item -ItemType Directory -Path $set -Force | Out-Null
    try {
        foreach ($s in $macSizes) { [IO.File]::WriteAllBytes((Join-Path $set ($s[1] + '.png')), (New-Icon $s[0] -Mac)) }
        $remote = '/tmp/gg-icon-' + [guid]::NewGuid().ToString('N').Substring(0, 8)
        & ssh -o BatchMode=yes $MacHost "mkdir -m 700 $remote"; if ($LASTEXITCODE) { throw 'ssh to the Mac failed.' }
        try {
            & scp -o BatchMode=yes -q -r $set "${MacHost}:$remote/"; if ($LASTEXITCODE) { throw 'Copying to the Mac failed.' }
            & ssh -o BatchMode=yes $MacHost "iconutil -c icns -o $remote/QAC.icns $remote/QAC.iconset"; if ($LASTEXITCODE) { throw 'iconutil failed.' }
            & scp -o BatchMode=yes -q "${MacHost}:$remote/QAC.icns" (Join-Path $here 'QAC.icns'); if ($LASTEXITCODE) { throw 'Copying from the Mac failed.' }
        } finally {
            & ssh -o BatchMode=yes $MacHost "rm -f $remote/QAC.iconset/*.png $remote/QAC.icns; rmdir $remote/QAC.iconset $remote"
        }
        Write-Host 'Made QAC.icns'
    } finally { Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue }
}
