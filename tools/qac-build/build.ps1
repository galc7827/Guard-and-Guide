# QAC, for development: puts the two installers on the USB stick, from the repository.
#   powershell -ExecutionPolicy Bypass -File tools\qac-build\build.ps1 -Out "Copy to USB key"
# Into <Out>\Windows\ goes the Windows installer and every file it installs (hidden there by
# make-stick.ps1), into <Out>\Mac\ the Mac installer app and the prebuilt app it installs. The
# installed files keep the layout the installers expect (collect\, qac\shared, qac\windows...).
# Files it does not make are left alone. It then checks that every copy matches its source and
# writes nothing outside <Out>.
#   -AllowMissingApp   carry on when a built file (the Windows app apps\windows\bin\QAC Computer Updater.exe,
#                      apps\shared\kb.json, the prebuilt apps\mac\bin\QAC Mac Updater.app) is
#                      not there yet (it is then left out and the build says so)
# Pure ASCII.
param(
    [Parameter(Mandatory = $true)][string]$Out,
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

# --- Windows -----------------------------------------------------------------------------------
$win = Join-Path $Out 'Windows'
[void][IO.Directory]::CreateDirectory($win)
# 'app' and 'lib' and 'WebView2' are cleared too: earlier versions of this build made them.
Clear-Managed $win @('app', 'collect', 'qac', 'lib', 'WebView2', 'qac.ico', 'QAC Computer Updater.exe', 'Install QAC Computer Updater.exe')
Copy-One (K 'apps\install\Install QAC Computer Updater.exe') (Join-Path $win 'Install QAC Computer Updater.exe')
Copy-One (K 'apps\brand\qac.ico') (Join-Path $win 'qac.ico')
$appExe = K 'apps\windows\bin\QAC Computer Updater.exe'
if (Test-Path -LiteralPath $appExe) { Copy-One $appExe (Join-Path $win 'QAC Computer Updater.exe') }
elseif ($AllowMissingApp) { Write-Warning 'apps\windows\bin\QAC Computer Updater.exe is not built yet: left out.' }
else { throw 'apps\windows\bin\QAC Computer Updater.exe is not built yet (tools\qac-launcher\build.ps1). Use -AllowMissingApp to build the rest.' }
foreach ($c in 'Assess-Windows.ps1', 'WindowParts.ps1', 'Update-Windows.ps1', 'UpdateCore.ps1', 'UpdateWindow.ps1', 'rules.json') { Copy-One (K "kit\collect\$c") (Join-Path $win "collect\$c") }
Copy-Tree (K 'kit\collect\update') (Join-Path $win 'collect\update')
$kb = K 'apps\shared\kb.json'
if (Test-Path -LiteralPath $kb) { Copy-One $kb (Join-Path $win 'qac\shared\kb.json') }
elseif ($AllowMissingApp) { Write-Warning 'apps\shared\kb.json is not there yet: left out.' }
else { throw 'apps\shared\kb.json is missing (tools\export-kb.js makes it).' }
# The Passwords page's word lists (tools\export-password.js makes them; kept in the repository).
$pwj = K 'apps\shared\password.json'
if (Test-Path -LiteralPath $pwj) { Copy-One $pwj (Join-Path $win 'qac\shared\password.json') }
else { throw 'apps\shared\password.json is missing (tools\export-password.js makes it).' }
# The Scam safety lessons' words (apps\shared\LESSONS.md; both apps read this one file).
$lsj = K 'apps\shared\lessons.json'
if (Test-Path -LiteralPath $lsj) { Copy-One $lsj (Join-Path $win 'qac\shared\lessons.json') }
else { throw 'apps\shared\lessons.json is missing.' }
Copy-Tree (K 'apps\windows') (Join-Path $win 'qac\windows') @('bin', 'lib', 'obj')
foreach ($n in 'QacInstallCommon.ps1', 'Install-QacWindows.ps1', 'Uninstall-QacWindows.ps1') { Copy-One (K "apps\install\$n") (Join-Path $win "qac\install\$n") }

# --- Mac ---------------------------------------------------------------------------------------
$mac = Join-Path $Out 'Mac'
[void][IO.Directory]::CreateDirectory($mac)
Clear-Managed $mac @('app', 'collect', 'qac', 'Install QAC Mac Updater.app')
Copy-Tree (K 'apps\install\Install QAC Mac Updater.app') (Join-Path $mac 'Install QAC Mac Updater.app')
foreach ($n in 'install-qac-mac.sh', 'uninstall-qac-mac.sh') { Copy-One (K "apps\install\$n") (Join-Path $mac "qac\install\$n") }
# The prebuilt app (it holds the kit's scripts it uses), copied as it is: nothing is built on the person's Mac.
$prebuilt = K 'apps\mac\bin\QAC Mac Updater.app'
if (Test-Path -LiteralPath $prebuilt) { Copy-Tree $prebuilt (Join-Path $mac 'qac\mac\bin\QAC Mac Updater.app') }
elseif ($AllowMissingApp) { Write-Warning 'apps\mac\bin\QAC Mac Updater.app is not built yet: left out.' }
else { throw 'apps\mac\bin\QAC Mac Updater.app is not built yet (apps\mac\build-app.sh, on the Mac). Use -AllowMissingApp to build the rest.' }

# --- Check: every copy matches its source ---------------------------------------------------------
$bad = @()
foreach ($p in $script:pairs) {
    if (-not (Test-Path -LiteralPath $p[1]) -or (Get-FileHashText $p[0]) -ne (Get-FileHashText $p[1])) { $bad += $p[1] }
}
if ($bad.Count) { throw ('These copies do not match their source: ' + ($bad -join ', ')) }
Write-Host ("Built {0} files into {1}; every copy matches its source." -f $script:pairs.Count, $Out)
