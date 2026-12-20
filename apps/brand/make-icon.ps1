# QAC icon (docs\DESIGN.md "The app icon", the Clear look): a teal plate with "QAC" in white, in
# Segoe UI Bold (which Windows has). Writes qac.ico (16-256 px) and qac-256.png. Run it again to
# redraw:
#   powershell -ExecutionPolicy Bypass -File apps\brand\make-icon.ps1
# Each size is drawn at its own pixel size, so the small ones stay sharp: at 16, 24 and 32 px the
# letters are drawn pixel by pixel (bold, on whole pixels), so "QAC" reads at every size.
# -Icns also makes the Mac icon (needs the Mac, over ssh): the same plate with the Mac's rounder
# corners, set on the Mac icon grid with a soft shadow; it copies the iconset to /tmp on the Mac,
# runs iconutil there, copies QAC.icns back, and cleans up /tmp.
# Pure ASCII.
param([switch]$Icns, [string]$MacHost = 'mac')
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$here = $PSScriptRoot

$script:Plate = [Drawing.Color]::FromArgb(255, 0x0F, 0x76, 0x6E)   # teal #0F766E
$script:White = [Drawing.Color]::White
$script:FontName = 'Segoe UI'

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

# The letters as one path, a little apart, centred on their real outline (cap height),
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

# The small sizes' letters, pixel by pixel: '#' white, '+' half white (rounds a corner), '.' teal.
# Rows 0 to Cap-1 are the capitals; the Q's tail hangs below them.
$script:PixelWords = @{
    16 = @{ Cap = 6; Gap = 1; Letters = @(
        @('.##.', '#..#', '#..#', '#..#', '#.##', '.###', '...#'),
        @('.##.', '#..#', '#..#', '####', '#..#', '#..#'),
        @('.###', '#...', '#...', '#...', '#...', '.###')) }
    24 = @{ Cap = 8; Gap = 1; Letters = @(
        @('+####+', '##++##', '##..##', '##..##', '##..##', '##..##', '##++##', '+####+', '...##+', '....##'),
        @('.+##+.', '.####.', '+#..#+', '##..##', '######', '######', '##..##', '##..##'),
        @('+####', '##++#', '##...', '##...', '##...', '##...', '##++#', '+####')) }
    32 = @{ Cap = 11; Gap = 2; Letters = @(
        @('.+####+.', '+######+', '###++###', '##....##', '##....##', '##....##', '##....##', '##....##', '###++###', '+######+', '.+####+.', '....###.', '.....##+'),
        @('...##...', '..+##+..', '..####..', '.+#++#+.', '.##..##.', '+#+..+#+', '##....##', '########', '########', '##....##', '##....##'),
        @('.+#####', '+######', '###+..+', '##.....', '##.....', '##.....', '##.....', '##.....', '###+..+', '+######', '.+#####')) }
}
# The word centred on ($Cx, $Cy), on whole pixels.
function Write-PixelWord($Bmp, [int]$Key, [double]$Cx, [double]$Cy) {
    $spec = $script:PixelWords[$Key]
    $w = ($spec.Letters | ForEach-Object { $_[0].Length } | Measure-Object -Sum).Sum + $spec.Gap * ($spec.Letters.Count - 1)
    $x = [int][Math]::Floor($Cx - $w / 2)
    $y = [int][Math]::Floor($Cy - $spec.Cap / 2)
    foreach ($l in $spec.Letters) {
        for ($r = 0; $r -lt $l.Count; $r++) { for ($c = 0; $c -lt $l[$r].Length; $c++) {
            $k = $l[$r][$c]
            if ($k -eq '#') { $Bmp.SetPixel($x + $c, $y + $r, $script:White) }
            elseif ($k -eq '+') { $Bmp.SetPixel($x + $c, $y + $r, [Drawing.Color]::FromArgb(255, 0x87, 0xBA, 0xB6)) }
        } }
        $x += $l[0].Length + $spec.Gap
    }
}

# Draws the plate at $Px pixels. $Mac: the Mac's rounder corners on the Mac icon grid, with a shadow.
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
        $radius = $s * 14.0 / 88.0
    }
    $plate = New-RoundRect $x0 $y0 $s $s $radius
    $g.FillPath((New-Object Drawing.SolidBrush($script:Plate)), $plate)

    # Small sizes: bold letters drawn pixel by pixel, so they stay sharp and readable. The Mac's
    # 32 px plate is about 26 px across, so it takes the 24 px letters.
    $key = if ($Mac) { if ($Px -eq 32) { 24 } else { 0 } } elseif ($script:PixelWords.ContainsKey($Px)) { $Px } else { 0 }
    if ($key) {
        $g.Dispose(); $g = $null
        Write-PixelWord $bmp $key ($x0 + $s / 2) ($y0 + $s / 2)
    } else {
        # QAC in white, a little apart, in the middle of the plate.
        $h = $s * 0.27; $w = $s * 0.68; $track = 0.04
        if ($Px -le 48 -and -not $Mac) { $h = $s * 0.31; $w = $s * 0.78; $track = 0.04 }
        $word = New-WordPath 'QAC' ($x0 + $s / 2) ($y0 + $s / 2) $h $w $track
        $g.FillPath((New-Object Drawing.SolidBrush($script:White)), $word)
    }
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
