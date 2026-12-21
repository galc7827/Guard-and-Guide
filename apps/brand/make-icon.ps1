# The Guard & Guide icon (docs\DESIGN.md "The app icon"): on a deep navy plate, the score ring in
# teal closing on a white tick. Writes qac.ico (16-256 px) and qac-256.png. Run it again to redraw:
#   powershell -ExecutionPolicy Bypass -File apps\brand\make-icon.ps1
# Drawn on a 128 grid: plate corners 28; ring centred at (64,64), radius 34, a 300-degree arc whose
# gap is at the upper right; tick through (49,65) (59,75) (80,53). Each size is drawn at its own
# pixel size, with thicker lines at 16, 24 and 32 px so the ring and tick stay clear.
# -Icns also makes the Mac icon (needs the Mac, over ssh): the same picture with the Mac's rounder
# corners, set on the Mac icon grid with a soft shadow; it copies the iconset to /tmp on the Mac,
# runs iconutil there, copies QAC.icns back, and cleans up /tmp.
# Pure ASCII.
param([switch]$Icns, [string]$MacHost = 'mac')
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$here = $PSScriptRoot

$script:Plate = [Drawing.Color]::FromArgb(255, 0x0F, 0x2A, 0x3D)   # deep navy #0F2A3D
$script:Ring = [Drawing.Color]::FromArgb(255, 0x2D, 0xD4, 0xBF)    # teal #2DD4BF
$script:White = [Drawing.Color]::White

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

# Draws the icon at $Px pixels. $Mac: the Mac's rounder corners on the Mac icon grid, with a shadow.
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
            $g.FillPath((New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(10, 0x10, 0x18, 0x28))), $sh)
            $sh.Dispose()
        }
    } else {
        # Windows: the plate fills the square, with a hair of air at the bigger sizes.
        $pad = if ($Px -ge 48) { [Math]::Round($Px * 0.03) } else { 0 }
        $s = $Px - 2 * $pad
        $x0 = $pad; $y0 = $pad
        $radius = $s * 28.0 / 128.0
    }
    $plate = New-RoundRect $x0 $y0 $s $s $radius
    $g.FillPath((New-Object Drawing.SolidBrush($script:Plate)), $plate)

    # The ring and the tick, on the 128 grid of the plate. Thicker lines at the small sizes (the
    # Mac's 32 px plate is about 26 px across, so it takes the 24 px lines).
    $k = $s / 128.0
    $small = if ($Mac) { if ($Px -le 32) { 24 } else { 0 } } else { $Px }
    $ringW = 10; $tickW = 9
    if ($small -eq 16) { $ringW = 14; $tickW = 13 } elseif ($small -eq 24 -or $small -eq 32) { $ringW = 12; $tickW = 11 }
    $r = 34 * $k
    $ring = New-Object Drawing.Pen($script:Ring, [single]($ringW * $k))
    $ring.StartCap = 'Round'; $ring.EndCap = 'Round'
    # From 20 degrees above the 3 o'clock line, clockwise round to 80 degrees above it.
    $g.DrawArc($ring, [single]($x0 + 64 * $k - $r), [single]($y0 + 64 * $k - $r), [single](2 * $r), [single](2 * $r), [single]-20, [single]300)
    $tick = New-Object Drawing.Pen($script:White, [single]($tickW * $k))
    $tick.StartCap = 'Round'; $tick.EndCap = 'Round'; $tick.LineJoin = 'Round'
    $pts = [Drawing.PointF[]]@(
        (New-Object Drawing.PointF([single]($x0 + 49 * $k), [single]($y0 + 65 * $k))),
        (New-Object Drawing.PointF([single]($x0 + 59 * $k), [single]($y0 + 75 * $k))),
        (New-Object Drawing.PointF([single]($x0 + 80 * $k), [single]($y0 + 53 * $k))))
    $g.DrawLines($tick, $pts)
    $ring.Dispose(); $tick.Dispose()
    if ($g) { $g.Dispose() }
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
