# QAC Computer Updater, for development: builds "Install QAC Computer Updater.exe" (into
# apps\install) from Installer.cs, with the .NET Framework 4 compiler that Windows includes, and
# writes built.sha256, which the tests check, so a changed source cannot be left with an old
# program. The icon is apps\brand\qac.ico (redraw it with apps\brand\make-icon.ps1).
#   powershell -ExecutionPolicy Bypass -File tools\qac-installer\build.ps1
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$kit = Split-Path -Parent (Split-Path -Parent $here)
$exe = Join-Path $kit 'apps\install\Install QAC Computer Updater.exe'
$ico = Join-Path $kit 'apps\brand\qac.ico'
if (-not (Test-Path $ico)) { throw 'apps\brand\qac.ico is missing: run apps\brand\make-icon.ps1 first.' }

$csc = Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path $csc)) { $csc = Join-Path $env:SystemRoot 'Microsoft.NET\Framework\v4.0.30319\csc.exe' }
& $csc /nologo /target:winexe /platform:anycpu /optimize+ /warnaserror+ "/out:$exe" "/win32icon:$ico" "/win32manifest:$(Join-Path $here 'app.manifest')" /r:System.Windows.Forms.dll (Join-Path $here 'Installer.cs')
if ($LASTEXITCODE) { throw "csc failed ($LASTEXITCODE)." }

# Text files are hashed without carriage returns, so line endings do not matter.
$sha = [Security.Cryptography.SHA256]::Create()
function Get-Sha([string]$File, [bool]$Text) {
    $b = [IO.File]::ReadAllBytes($File)
    if ($Text) { $b = [byte[]]@($b | Where-Object { $_ -ne 13 }) }
    return -join ($sha.ComputeHash($b) | ForEach-Object { $_.ToString('x2') })
}
$lines = @(
    (Get-Sha (Join-Path $here 'Installer.cs') $true) + '  tools/qac-installer/Installer.cs'
    (Get-Sha (Join-Path $here 'app.manifest') $true) + '  tools/qac-installer/app.manifest'
    (Get-Sha $ico $false) + '  apps/brand/qac.ico'
    (Get-Sha $exe $false) + '  apps/install/Install QAC Computer Updater.exe'
)
[IO.File]::WriteAllText((Join-Path $here 'built.sha256'), ($lines -join "`n") + "`n")
Write-Host "Built $exe"
