# Guard & Guide, for development: builds "apps\windows\bin\Guard and Guide.exe" from QacLauncher.cs
# and Dialogs.cs, with the .NET Framework 4 compiler that Windows includes, and writes built.sha256,
# which the tests check, so a changed source cannot be left with an old program.
# The icon is apps\brand\qac.ico.
#   powershell -ExecutionPolicy Bypass -File tools\qac-launcher\build.ps1 [-Sign]
# -Sign: signs the program (tools\signing\sign-windows.ps1) before built.sha256 is written. For a
# release only, in the temporary copy tools\qac-build\release-windows.ps1 makes: a signed program
# names its signer, so it is never committed (the tests refuse it), and -Sign refuses to run in the
# repository itself.
param([switch]$Sign)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$repo = Split-Path -Parent (Split-Path -Parent $here)
if ($Sign -and (Test-Path -LiteralPath (Join-Path $repo '.git'))) { throw '-Sign is only for the copy tools\qac-build\release-windows.ps1 makes (a signed program is never committed): run that.' }
$bin = Join-Path $repo 'apps\windows\bin'
[void][IO.Directory]::CreateDirectory($bin)
$exe = Join-Path $bin 'Guard and Guide.exe'

$icoRel = 'apps/brand/qac.ico'
$ico = Join-Path $repo $icoRel

$csc = Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path $csc)) { $csc = Join-Path $env:SystemRoot 'Microsoft.NET\Framework\v4.0.30319\csc.exe' }
& $csc /nologo /target:winexe /platform:anycpu /optimize+ /warnaserror+ "/out:$exe" "/win32icon:$ico" "/win32manifest:$(Join-Path $here 'app.manifest')" /r:System.Windows.Forms.dll /r:System.Drawing.dll (Join-Path $here 'QacLauncher.cs') (Join-Path $here 'Dialogs.cs')
if ($LASTEXITCODE) { throw "csc failed ($LASTEXITCODE)." }
if ($Sign) { & (Join-Path $repo 'tools\signing\sign-windows.ps1') -Files $exe }

# Text files are hashed without carriage returns, so line endings do not matter.
$sha = [Security.Cryptography.SHA256]::Create()
function Get-Sha([string]$File, [bool]$Text) {
    $b = [IO.File]::ReadAllBytes($File)
    if ($Text) { $b = [byte[]]@($b | Where-Object { $_ -ne 13 }) }
    return -join ($sha.ComputeHash($b) | ForEach-Object { $_.ToString('x2') })
}
$lines = @(
    (Get-Sha (Join-Path $here 'QacLauncher.cs') $true) + '  tools/qac-launcher/QacLauncher.cs'
    (Get-Sha (Join-Path $here 'app.manifest') $true) + '  tools/qac-launcher/app.manifest'
    (Get-Sha $ico $false) + '  ' + $icoRel
    (Get-Sha $exe $false) + '  apps/windows/bin/Guard and Guide.exe'
    (Get-Sha (Join-Path $here 'Dialogs.cs') $true) + '  tools/qac-launcher/Dialogs.cs'
)
[IO.File]::WriteAllText((Join-Path $here 'built.sha256'), ($lines -join "`n") + "`n")
Write-Host "Built $exe"
