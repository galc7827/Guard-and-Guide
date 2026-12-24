# Guard & Guide, for development: builds "Install Guard and Guide <version> (not signed).exe" (into
# apps\install) from Installer.cs and the launcher's Dialogs.cs, with the .NET Framework 4 compiler
# that Windows includes. Every file it installs (tools\qac-build\windows-payload.ps1 lists them) is
# built into it, so the exe works on its own: build the app (tools\qac-launcher\build.ps1) first. So is
# "Uninstall Guard and Guide.exe": the same program built first, with no files inside. It writes
# built.sha256, which the tests check, so a changed source or installed file cannot be left with an
# old program. The icon is apps\brand\qac.ico (redraw it with apps\brand\make-icon.ps1).
#   powershell -ExecutionPolicy Bypass -File tools\qac-installer\build.ps1 [-Sign]
# -Sign: signs the uninstaller and the installer (tools\signing\sign-windows.ps1) before built.sha256 is written, and
# refuses to sign around an unsigned app (build that with -Sign first). For a release only, in the
# temporary copy tools\qac-build\release-windows.ps1 makes: a signed program names its signer, so it
# is never committed (the tests refuse it), and -Sign refuses to run in the repository itself.
param([switch]$Sign)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$repo = Split-Path -Parent (Split-Path -Parent $here)
if ($Sign -and (Test-Path -LiteralPath (Join-Path $repo '.git'))) { throw '-Sign is only for the copy tools\qac-build\release-windows.ps1 makes (a signed program is never committed): run that.' }
# Its name carries the version (VERSION), so a copy says which one it is. The one people download has the
# plain name, "Install Guard and Guide 2.7.0.exe"; without -Sign it ends with "(not signed)", so the two
# are never mistaken. Any other installer in apps\install is removed once it is built.
$version = ([IO.File]::ReadAllText((Join-Path $repo 'VERSION'))).Trim()
if ($version -notmatch '^[0-9]+\.[0-9]+\.[0-9]+$') { throw 'VERSION is not a version such as 2.4.0.' }
$name = 'Install Guard and Guide ' + $version + $(if (-not $Sign) { ' (not signed)' }) + '.exe'
$exe = Join-Path $repo ('apps\install\' + $name)
$ico = Join-Path $repo 'apps\brand\qac.ico'
if (-not (Test-Path $ico)) { throw 'apps\brand\qac.ico is missing: run apps\brand\make-icon.ps1 first.' }

# The files it installs, built in as resources named payload/<path in the install layout>.
$payload = @(& (Join-Path $repo 'tools\qac-build\windows-payload.ps1'))
if ($payload.Count -lt 20) { throw 'The list of files to install is too short.' }
$res = @($payload | ForEach-Object { '/resource:' + $_.Repo + ',payload/' + ($_.Rel -replace '\\', '/') })
if ($Sign) {
    foreach ($p in $payload) {
        if ($p.Repo -match '\.exe$' -and (Get-AuthenticodeSignature -LiteralPath $p.Repo).Status -ne 'Valid') {
            throw "$($p.RepoRel) is not signed: run tools\qac-launcher\build.ps1 -Sign first."
        }
    }
}

$csc = Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path $csc)) { $csc = Join-Path $env:SystemRoot 'Microsoft.NET\Framework\v4.0.30319\csc.exe' }
function Build-One([string]$File, [string[]]$With) {
    & $csc /nologo /target:winexe /platform:anycpu /optimize+ /warnaserror+ "/out:$File" "/win32icon:$ico" "/win32manifest:$(Join-Path $here 'app.manifest')" /r:System.Windows.Forms.dll /r:System.Drawing.dll @With (Join-Path $here 'Installer.cs') (Join-Path $repo 'tools\qac-launcher\Dialogs.cs')
    if ($LASTEXITCODE) { throw "csc failed ($LASTEXITCODE)." }
    if ($Sign) { & (Join-Path $repo 'tools\signing\sign-windows.ps1') -Files $File }
}
$temp = Join-Path ([IO.Path]::GetTempPath()) ('qac-setup-' + [Guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($temp)
try {
    $un = Join-Path $temp 'Uninstall Guard and Guide.exe'
    Build-One $un @()
    Build-One $exe ($res + ('/resource:' + $un + ',payload/' + [IO.Path]::GetFileName($un)))
}
finally { Remove-Item -LiteralPath $temp -Recurse -Force }
# Older builds go, also those under the app's earlier name (QAC Computer Guardian, before 2.7.0).
foreach ($old in [IO.Directory]::GetFiles((Join-Path $repo 'apps\install'), 'Install *.exe')) {
    $n = [IO.Path]::GetFileName($old)
    if ($n -ne $name -and $n -match '^Install (Guard and Guide|QAC Computer Guardian)( [0-9.]+)?( \(not signed\))?\.exe$') { Remove-Item -LiteralPath $old -Force }
}

# Text files are hashed without carriage returns, so line endings do not matter.
$sha = [Security.Cryptography.SHA256]::Create()
function Get-Sha([string]$File, [bool]$Text) {
    $b = [IO.File]::ReadAllBytes($File)
    if ($Text) { $l1 = [Text.Encoding]::GetEncoding(28591); $b = $l1.GetBytes($l1.GetString($b).Replace([string][char]13, '')) }
    return -join ($sha.ComputeHash($b) | ForEach-Object { $_.ToString('x2') })
}
$lines = @(
    (Get-Sha (Join-Path $here 'Installer.cs') $true) + '  tools/qac-installer/Installer.cs'
    (Get-Sha (Join-Path $here 'app.manifest') $true) + '  tools/qac-installer/app.manifest'
    (Get-Sha $ico $false) + '  apps/brand/qac.ico'
    (Get-Sha (Join-Path $repo 'tools\qac-launcher\Dialogs.cs') $true) + '  tools/qac-launcher/Dialogs.cs'
    foreach ($p in $payload) { (Get-Sha $p.Repo ($p.Repo -match '\.(ps1|json)$|\\LICENSE$')) + '  ' + $p.RepoRel }
    (Get-Sha $exe $false) + '  apps/install/' + $name
)
[IO.File]::WriteAllText((Join-Path $here 'built.sha256'), ($lines -join "`n") + "`n")
Write-Host "Built $exe"
