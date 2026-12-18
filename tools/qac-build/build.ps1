# QAC, for development: puts the two installers in a folder, from the repository.
#   powershell -ExecutionPolicy Bypass -File tools\qac-build\build.ps1 -Out Release
# Into <Out>\QAC Guardian\ go the two installers, each one whole, so either can be copied on its
# own: "Install QAC Computer Guardian <version>.exe" carries the files it installs inside itself
# (tools\qac-installer\build.ps1), and "Install QAC Mac Guardian.app" gets its install scripts and
# the prebuilt app in its Contents/Resources/qac. What this build made there before is cleared
# first (also the files that versions before 1.9.1 kept beside the installers); other files are
# left alone.
# It then checks that every copy matches its source, and writes nothing outside <Out>.
#   -Apps Windows or Mac   only that installer (the default is both)
#   -AllowMissingApp       carry on when the prebuilt Mac app (apps\mac\bin\QAC Mac Guardian.app) is
#                          not there yet (it is then left out and the build says so)
# Pure ASCII.
param(
    [Parameter(Mandatory = $true)][string]$Out,
    [ValidateSet('Both', 'Windows', 'Mac')][string]$Apps = 'Both',
    [switch]$AllowMissingApp
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
if (-not [IO.Path]::IsPathRooted($Out)) { $Out = Join-Path (Get-Location) $Out }
$Out = [IO.Path]::GetFullPath($Out)
if ($Out.TrimEnd('\') -ieq $repo.TrimEnd('\')) { throw 'Out must not be the repository folder itself.' }

$sha = [Security.Cryptography.SHA256]::Create()
function Get-FileHashText([string]$File) {
    $s = [IO.File]::OpenRead($File)
    try { return -join ($sha.ComputeHash($s) | ForEach-Object { $_.ToString('x2') }) } finally { $s.Dispose() }
}

$script:pairs = New-Object Collections.Generic.List[object]   # source, destination
function Copy-One([string]$From, [string]$To) {
    if (-not (Test-Path -LiteralPath $From)) { throw "Missing source: $From" }
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($To))
    [IO.File]::Copy($From, $To, $true)
    [IO.File]::SetAttributes($To, [IO.FileAttributes]::Normal)
    $script:pairs.Add(@($From, $To))
}
function Copy-Tree([string]$From, [string]$To, [string[]]$SkipTop = @(), [string[]]$SkipNames = @()) {
    if (-not (Test-Path -LiteralPath $From)) { throw "Missing source folder: $From" }
    foreach ($f in [IO.Directory]::GetFiles($From)) {
        $n = [IO.Path]::GetFileName($f)
        if ($SkipNames -contains $n) { continue }
        Copy-One $f ([IO.Path]::Combine($To, $n))
    }
    foreach ($d in [IO.Directory]::GetDirectories($From)) {
        $n = [IO.Path]::GetFileName($d)
        if ($SkipTop -contains $n) { continue }
        Copy-Tree $d ([IO.Path]::Combine($To, $n)) @() $SkipNames
    }
}
function Clear-Managed([string]$Root, [string[]]$Names) {
    foreach ($n in $Names) {
        $p = Join-Path $Root $n
        if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Recurse -Force }
    }
}
function K([string]$Rel) { return Join-Path $repo $Rel }

# --- The QAC Guardian folder ---------------------------------------------------------------------
$qac = Join-Path $Out 'QAC Guardian'
[void][IO.Directory]::CreateDirectory($qac)
# Both installers are cleared first, with what earlier versions put beside them ('collect', 'qac',
# 'qac.ico', 'QAC Computer Guardian.exe'; 'app', 'lib' and 'WebView2' before that), so no old file
# stays behind and a kind that is not wanted is gone.
Clear-Managed $qac @('app', 'collect', 'qac', 'lib', 'WebView2', 'qac.ico', 'QAC Computer Guardian.exe', 'Install QAC Computer Guardian.exe', 'Install QAC Mac Guardian.app')
# The Windows installer's name carries its version (since 2.4.0): installers of other versions go too.
foreach ($old in [IO.Directory]::GetFiles($qac, 'Install QAC Computer Guardian *.exe')) {
    if ([IO.Path]::GetFileName($old) -match '^Install QAC Computer Guardian [0-9.]+\.exe$') { Remove-Item -LiteralPath $old -Force }
}

# --- Windows -----------------------------------------------------------------------------------
# One file: the files it installs are built into it (tools\qac-installer\build.ps1).
if ($Apps -ne 'Mac') {
    $winName = 'Install QAC Computer Guardian ' + ([IO.File]::ReadAllText((K 'VERSION'))).Trim() + '.exe'
    Copy-One (K ('apps\install\' + $winName)) (Join-Path $qac $winName)
}

# --- Mac ---------------------------------------------------------------------------------------
# One app: its install scripts and the prebuilt app (it holds the check and update scripts it uses) go inside
# it, copied as they are: nothing is built on the person's Mac.
if ($Apps -ne 'Windows') {
    $inst = Join-Path $qac 'Install QAC Mac Guardian.app'
    $res = Join-Path $inst 'Contents\Resources\qac'
    Copy-Tree (K 'apps\install\Install QAC Mac Guardian.app') $inst
    foreach ($n in 'install-qac-mac.sh', 'uninstall-qac-mac.sh') { Copy-One (K "apps\install\$n") (Join-Path $res "install\$n") }
    $prebuilt = K 'apps\mac\bin\QAC Mac Guardian.app'
    if (Test-Path -LiteralPath $prebuilt) { Copy-Tree $prebuilt (Join-Path $res 'mac\bin\QAC Mac Guardian.app') }
    elseif ($AllowMissingApp) { Write-Warning 'apps\mac\bin\QAC Mac Guardian.app is not built yet: left out.' }
    else { throw 'apps\mac\bin\QAC Mac Guardian.app is not built yet (apps\mac\build-app.sh, on the Mac). Use -AllowMissingApp to build the rest.' }
}

# --- Check: every copy matches its source ---------------------------------------------------------
$bad = @()
foreach ($p in $script:pairs) {
    if (-not (Test-Path -LiteralPath $p[1]) -or (Get-FileHashText $p[0]) -ne (Get-FileHashText $p[1])) { $bad += $p[1] }
}
if ($bad.Count) { throw ('These copies do not match their source: ' + ($bad -join ', ')) }
Write-Host ("Built {0} files into {1}; every copy matches its source." -f $script:pairs.Count, $Out)
