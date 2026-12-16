# QAC, for development: puts the two installers on the USB stick, from the repository.
#   powershell -ExecutionPolicy Bypass -File tools\qac-build\build.ps1 -Out "Copy to USB key"
# Into <Out>\QAC Updater\ go both installers: the Windows one with every file it installs, and the
# Mac installer app with the prebuilt app it installs (what nobody opens is hidden there by
# make-stick.ps1). The files keep the layout the installers expect (collect\, qac\shared,
# qac\windows, qac\install, qac\mac...): each installer takes only its own. What this build made
# there before is cleared first; other files are left alone.
#   -Apps Windows or Mac   only that installer (the default is both) It then checks that every copy matches its source and
# writes nothing outside <Out>.
#   -AllowMissingApp   carry on when a built file (the Windows app apps\windows\bin\QAC Computer Updater.exe,
#                      apps\shared\kb.json, the prebuilt apps\mac\bin\QAC Mac Updater.app) is
#                      not there yet (it is then left out and the build says so)
# Pure ASCII.
param(
    [Parameter(Mandatory = $true)][string]$Out,
    [ValidateSet('Both', 'Windows', 'Mac')][string]$Apps = 'Both',
    [switch]$AllowMissingApp
)
$ErrorActionPreference = 'Stop'
$kit = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
if (-not [IO.Path]::IsPathRooted($Out)) { $Out = Join-Path (Get-Location) $Out }
$Out = [IO.Path]::GetFullPath($Out)
if ($Out.TrimEnd('\') -ieq $kit.TrimEnd('\')) { throw 'Out must not be the repository folder itself.' }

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
function K([string]$Rel) { return Join-Path $kit $Rel }

# --- The QAC Updater folder ---------------------------------------------------------------------
$qac = Join-Path $Out 'QAC Updater'
[void][IO.Directory]::CreateDirectory($qac)
# Both installers' files are cleared first ('app', 'lib' and 'WebView2' too: earlier versions of
# this build made them), so no old file stays behind and a kind that is not wanted is gone.
Clear-Managed $qac @('app', 'collect', 'qac', 'lib', 'WebView2', 'qac.ico', 'QAC Computer Updater.exe', 'Install QAC Computer Updater.exe', 'Install QAC Mac Updater.app')

# --- Windows -----------------------------------------------------------------------------------
if ($Apps -ne 'Mac') {
    Copy-One (K 'apps\install\Install QAC Computer Updater.exe') (Join-Path $qac 'Install QAC Computer Updater.exe')
    Copy-One (K 'apps\brand\qac.ico') (Join-Path $qac 'qac.ico')
    $appExe = K 'apps\windows\bin\QAC Computer Updater.exe'
    if (Test-Path -LiteralPath $appExe) { Copy-One $appExe (Join-Path $qac 'QAC Computer Updater.exe') }
    elseif ($AllowMissingApp) { Write-Warning 'apps\windows\bin\QAC Computer Updater.exe is not built yet: left out.' }
    else { throw 'apps\windows\bin\QAC Computer Updater.exe is not built yet (tools\qac-launcher\build.ps1). Use -AllowMissingApp to build the rest.' }
    foreach ($c in 'Assess-Windows.ps1', 'WindowParts.ps1', 'Update-Windows.ps1', 'UpdateCore.ps1', 'UpdateWindow.ps1', 'rules.json') { Copy-One (K "kit\collect\$c") (Join-Path $qac "collect\$c") }
    Copy-Tree (K 'kit\collect\update') (Join-Path $qac 'collect\update')
    $kb = K 'apps\shared\kb.json'
    if (Test-Path -LiteralPath $kb) { Copy-One $kb (Join-Path $qac 'qac\shared\kb.json') }
    elseif ($AllowMissingApp) { Write-Warning 'apps\shared\kb.json is not there yet: left out.' }
    else { throw 'apps\shared\kb.json is missing (tools\export-kb.js makes it).' }
    # The Passwords page's word lists (tools\export-password.js makes them; kept in the repository).
    $pwj = K 'apps\shared\password.json'
    if (Test-Path -LiteralPath $pwj) { Copy-One $pwj (Join-Path $qac 'qac\shared\password.json') }
    else { throw 'apps\shared\password.json is missing (tools\export-password.js makes it).' }
    # The Scam safety lessons' words (apps\shared\LESSONS.md; both apps read this one file).
    $lsj = K 'apps\shared\lessons.json'
    if (Test-Path -LiteralPath $lsj) { Copy-One $lsj (Join-Path $qac 'qac\shared\lessons.json') }
    else { throw 'apps\shared\lessons.json is missing.' }
    Copy-Tree (K 'apps\windows') (Join-Path $qac 'qac\windows') @('bin', 'lib', 'obj')
    foreach ($n in 'QacInstallCommon.ps1', 'Install-QacWindows.ps1', 'Uninstall-QacWindows.ps1') { Copy-One (K "apps\install\$n") (Join-Path $qac "qac\install\$n") }
}

# --- Mac ---------------------------------------------------------------------------------------
if ($Apps -ne 'Windows') {
    Copy-Tree (K 'apps\install\Install QAC Mac Updater.app') (Join-Path $qac 'Install QAC Mac Updater.app')
    foreach ($n in 'install-qac-mac.sh', 'uninstall-qac-mac.sh') { Copy-One (K "apps\install\$n") (Join-Path $qac "qac\install\$n") }
    # The prebuilt app (it holds the kit's scripts it uses), copied as it is: nothing is built on the person's Mac.
    $prebuilt = K 'apps\mac\bin\QAC Mac Updater.app'
    if (Test-Path -LiteralPath $prebuilt) { Copy-Tree $prebuilt (Join-Path $qac 'qac\mac\bin\QAC Mac Updater.app') }
    elseif ($AllowMissingApp) { Write-Warning 'apps\mac\bin\QAC Mac Updater.app is not built yet: left out.' }
    else { throw 'apps\mac\bin\QAC Mac Updater.app is not built yet (apps\mac\build-app.sh, on the Mac). Use -AllowMissingApp to build the rest.' }
}

# --- Check: every copy matches its source ---------------------------------------------------------
$bad = @()
foreach ($p in $script:pairs) {
    if (-not (Test-Path -LiteralPath $p[1]) -or (Get-FileHashText $p[0]) -ne (Get-FileHashText $p[1])) { $bad += $p[1] }
}
if ($bad.Count) { throw ('These copies do not match their source: ' + ($bad -join ', ')) }
Write-Host ("Built {0} files into {1}; every copy matches its source." -f $script:pairs.Count, $Out)
