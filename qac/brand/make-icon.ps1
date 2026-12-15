# QAC icon: draws the shield with a check mark and writes qac.ico (16-256 px), qac-256.png and
# an iconset folder for the Mac. Run it again to redraw:
#   powershell -ExecutionPolicy Bypass -File qac\brand\make-icon.ps1
# Then, to make the Mac icon (needs the Mac, over ssh): add -Icns, which copies the iconset to
# /tmp on the Mac, runs iconutil there, copies QAC.icns back, and cleans up /tmp.
param([switch]$Icns, [string]$MacHost = 'mac')
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$here = $PSScriptRoot

# Draws the icon at $Px pixels; $Pad is the margin as a fraction (Mac icons keep some air).
function New-IconBitmap([int]$Px, [double]$Pad) {
    $big = 1024
    $bmp = New-Object Drawing.Bitmap($big, $big, [Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'
    $g.Clear([Drawing.Color]::Transparent)
    $k = $big * (1 - 2 * $Pad)
    $o = $big * $Pad
    function P([double]$x, [double]$y) { New-Object Drawing.PointF(($o + $k * $x), ($o + $k * $y)) }
    $path = New-Object Drawing.Drawing2D.GraphicsPath
    # Shield: flat-topped crest, straight shoulders, curving down to a point.
    $path.StartFigure()
    $path.AddBezier((P 0.5 0.04), (P 0.62 0.12), (P 0.76 0.17), (P 0.9 0.17))
    $path.AddLine((P 0.9 0.17), (P 0.9 0.50))
    $path.AddBezier((P 0.9 0.50), (P 0.9 0.76), (P 0.7 0.89), (P 0.5 0.97))
    $path.AddBezier((P 0.5 0.97), (P 0.3 0.89), (P 0.1 0.76), (P 0.1 0.50))
    $path.AddLine((P 0.1 0.50), (P 0.1 0.17))
    $path.AddBezier((P 0.1 0.17), (P 0.24 0.17), (P 0.38 0.12), (P 0.5 0.04))
    $path.CloseFigure()
    # Body: the kit's blue, a little lighter at the top.
    $rect = New-Object Drawing.RectangleF($o, $o, $k, $k)
    $grad = New-Object Drawing.Drawing2D.LinearGradientBrush($rect, [Drawing.Color]::FromArgb(255, 59, 130, 246), [Drawing.Color]::FromArgb(255, 29, 78, 216), 80.0)
    $g.FillPath($grad, $path)
    # Soft light on the left half, for a little depth.
    $g.SetClip($path)
    $half = New-Object Drawing.RectangleF($o, $o, ($k / 2), $k)
    $g.FillRectangle((New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(34, 255, 255, 255))), $half)
    $g.ResetClip()
    # Check mark, a little heavier at small sizes so it stays readable.
    $w = 0.105
    if ($Px -le 32) { $w = 0.15 } elseif ($Px -le 64) { $w = 0.125 }
    $pen = New-Object Drawing.Pen([Drawing.Color]::White, [single]($k * $w))
    $pen.StartCap = 'Round'; $pen.EndCap = 'Round'; $pen.LineJoin = 'Round'
    $g.DrawLines($pen, [Drawing.PointF[]]@((P 0.31 0.53), (P 0.45 0.67), (P 0.70 0.38)))
    $g.Dispose()
    $out = New-Object Drawing.Bitmap($Px, $Px, [Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g2 = [Drawing.Graphics]::FromImage($out)
    $g2.InterpolationMode = 'HighQualityBicubic'
    $g2.PixelOffsetMode = 'HighQuality'
    $g2.CompositingQuality = 'HighQuality'
    $g2.DrawImage($bmp, 0, 0, $Px, $Px)
    $g2.Dispose(); $bmp.Dispose()
    return $out
}

function Get-PngBytes([Drawing.Bitmap]$Bmp) {
    $ms = New-Object IO.MemoryStream
    $Bmp.Save($ms, [Drawing.Imaging.ImageFormat]::Png)
    return , $ms.ToArray()
}

# Windows: .ico with PNG frames, and a 256 px PNG.
$sizes = 16, 24, 32, 48, 64, 128, 256
$pngs = foreach ($s in $sizes) { $b = New-IconBitmap $s 0.04; $bytes = Get-PngBytes $b; $b.Dispose(); , $bytes }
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
            $b = New-IconBitmap $s[0] 0.10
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
