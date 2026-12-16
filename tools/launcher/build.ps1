# Computer Check-Up Kit, for development: builds "kit\Computer Check-Up\Start Check-Up (Windows).exe"
# (the same file on the stick) from Launcher.cs, with the .NET Framework 4 compiler that Windows includes. It makes
# app.ico from the Mac app's icon, and writes built.sha256, which the tests check, so a changed
# source cannot be left with an old program.
#   powershell -ExecutionPolicy Bypass -File tools\launcher\build.ps1
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$kit = Split-Path -Parent (Split-Path -Parent $here)
$exe = Join-Path $kit 'kit\Computer Check-Up\Start Check-Up (Windows).exe'
$ico = Join-Path $here 'app.ico'

# The icon: the largest PNG in the Mac icon file, resized to the sizes Windows uses.
Add-Type -AssemblyName System.Drawing
$d = [IO.File]::ReadAllBytes((Join-Path $kit 'kit\Computer Check-Up\Start Check-Up (Mac).app\Contents\Resources\AppIcon.icns'))
$best = $null
$i = 8
while ($i + 8 -le $d.Length) {
    $n = ([int]$d[$i + 4] -shl 24) -bor ([int]$d[$i + 5] -shl 16) -bor ([int]$d[$i + 6] -shl 8) -bor [int]$d[$i + 7]
    if ($n -lt 8) { break }
    if ($n -gt 16 -and $d[$i + 8] -eq 0x89 -and $d[$i + 9] -eq 0x50 -and (-not $best -or $n - 8 -gt $best.Length)) {
        $best = New-Object byte[] ($n - 8)
        [Array]::Copy($d, $i + 8, $best, 0, $n - 8)
    }
    $i += $n
}
if (-not $best) { throw 'No PNG in AppIcon.icns.' }
$source = [Drawing.Image]::FromStream((New-Object IO.MemoryStream(, $best)))
$sizes = 16, 24, 32, 48, 64, 128, 256
$pngs = foreach ($s in $sizes) {
    $bmp = New-Object Drawing.Bitmap($s, $s, [Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.InterpolationMode = 'HighQualityBicubic'
    $g.PixelOffsetMode = 'HighQuality'
    $g.DrawImage($source, 0, 0, $s, $s)
    $g.Dispose()
    $ms = New-Object IO.MemoryStream
    $bmp.Save($ms, [Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
    , $ms.ToArray()
}
$source.Dispose()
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
[IO.File]::WriteAllBytes($ico, $out.ToArray())

$csc = Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path $csc)) { $csc = Join-Path $env:SystemRoot 'Microsoft.NET\Framework\v4.0.30319\csc.exe' }
& $csc /nologo /target:winexe /platform:anycpu /optimize+ /warnaserror+ "/out:$exe" "/win32icon:$ico" "/win32manifest:$(Join-Path $here 'app.manifest')" /r:System.Windows.Forms.dll (Join-Path $here 'Launcher.cs')
if ($LASTEXITCODE) { throw "csc failed ($LASTEXITCODE)." }

# Text files are hashed without carriage returns, so line endings do not matter.
$sha = [Security.Cryptography.SHA256]::Create()
function Get-Sha([string]$File, [bool]$Text) {
    $b = [IO.File]::ReadAllBytes($File)
    if ($Text) { $b = [byte[]]@($b | Where-Object { $_ -ne 13 }) }
    return -join ($sha.ComputeHash($b) | ForEach-Object { $_.ToString('x2') })
}
$lines = @(
    (Get-Sha (Join-Path $here 'Launcher.cs') $true) + '  tools/launcher/Launcher.cs'
    (Get-Sha (Join-Path $here 'app.manifest') $true) + '  tools/launcher/app.manifest'
    (Get-Sha $ico $false) + '  tools/launcher/app.ico'
    (Get-Sha $exe $false) + '  kit/Computer Check-Up/Start Check-Up (Windows).exe'
)
[IO.File]::WriteAllText((Join-Path $here 'built.sha256'), ($lines -join "`n") + "`n")
Write-Host "Built $exe"
