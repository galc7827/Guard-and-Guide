# Sets up the USB stick (or a folder to copy onto one) from the repository, for development:
#   powershell -ExecutionPolicy Bypass -File tools\qac-build\make-stick.ps1 -Out F:\
# 1. Copies the check-up kit's own files as the repository tracks them: the two Start Check-Up
#    apps, Check-Up Reports.html, the app and collect folders and the note in Windows 11.
# 2. Makes the two QAC folders (build.ps1).
# 3. Removes what an older stick had but nobody needs there: tools, samples, README.md and the
#    old .cmd and .command launchers.
# 4. Writes "Read Me First.txt" (from the file beside this script).
# 5. Hides the folders and files nobody has to open, so the stick shows only what a person uses.
#    Hidden on Windows is hidden on a Mac too: exFAT has one hidden flag and macOS uses it.
#    The Windows 11 folder is hidden only when it holds the Windows 11 files.
# It never changes the Check-Ups folder, QAC helper.json or the Windows 11 files (it only hides
# them), then checks that every copy matches its source.
#   -AllowMissingApp   passed on to build.ps1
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

# Only an empty folder, a new one or a check-up stick: never someone's other folder.
$system = @('System Volume Information', '$RECYCLE.BIN', '.Spotlight-V100', '.fseventsd', '.Trashes', '.TemporaryItems')
$marks = @('Start Check-Up (Windows).exe', 'Start Check-Up (Mac).app', 'Check-Ups', 'QAC Computer Updater', 'QAC Mac Updater',
    'Start Check-Up (Windows).cmd', 'Start Check-Up (Mac).command')
if (Test-Path -LiteralPath $Out) {
    $names = @(Get-ChildItem -LiteralPath $Out -Force | ForEach-Object { $_.Name } | Where-Object { $system -notcontains $_ })
    if ($names.Count -and -not @($names | Where-Object { $marks -contains $_ }).Count) {
        throw "$Out does not look like a check-up stick. Use the stick, or an empty folder."
    }
}
[void][IO.Directory]::CreateDirectory($Out)

$sha = [Security.Cryptography.SHA256]::Create()
function Get-FileHashText([string]$File) {
    $s = [IO.File]::OpenRead($File)
    try { return -join ($sha.ComputeHash($s) | ForEach-Object { $_.ToString('x2') }) } finally { $s.Dispose() }
}
function Set-Hidden([string]$Path, [bool]$Hide) {
    if (-not (Test-Path -LiteralPath $Path)) { return }
    $a = [IO.File]::GetAttributes($Path)
    if ($Hide) { $b = $a -bor [IO.FileAttributes]::Hidden } else { $b = $a -band (-bnot [IO.FileAttributes]::Hidden) }
    if ($b -ne $a) { [IO.File]::SetAttributes($Path, $b) }
}

# --- 1. The kit's own files ------------------------------------------------------------------------
$tracked = @(& git -C $kit ls-files -- 'Start Check-Up (Windows).exe' 'Check-Up Reports.html' 'Start Check-Up (Mac).app' 'app' 'collect' 'Windows 11/README.txt')
if ($LASTEXITCODE -ne 0 -or $tracked.Count -lt 10) { throw 'Could not list the kit''s files (git ls-files).' }
# These folders are the kit's alone: replaced whole, so no old file stays behind.
foreach ($t in 'app', 'collect', 'Start Check-Up (Mac).app') {
    $p = Join-Path $Out $t
    if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Recurse -Force }
}
$pairs = New-Object Collections.Generic.List[object]
foreach ($rel in $tracked) {
    $r = $rel -replace '/', '\'
    $from = Join-Path $kit $r
    $to = Join-Path $Out $r
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($to))
    if (Test-Path -LiteralPath $to) { [IO.File]::SetAttributes($to, [IO.FileAttributes]::Normal) }
    [IO.File]::Copy($from, $to, $true)
    [IO.File]::SetAttributes($to, [IO.FileAttributes]::Normal)
    $pairs.Add(@($from, $to))
}

# --- 2. The two QAC folders ------------------------------------------------------------------------
$build = Join-Path $PSScriptRoot 'build.ps1'
if ($AllowMissingApp) { & $build -Out $Out -AllowMissingApp } else { & $build -Out $Out }

# --- 3. What an older stick had but nobody needs there ---------------------------------------------
foreach ($n in 'tools', 'samples', 'README.md', 'Start Check-Up (Windows).cmd', 'Start Check-Up (Mac).command') {
    $p = Join-Path $Out $n
    if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Recurse -Force; Write-Host "Removed $n" }
}

# --- 4. The short guide ----------------------------------------------------------------------------
$guide = Join-Path $Out 'Read Me First.txt'
$text = ([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Read Me First.txt')) -replace "`r`n", "`n") -replace "`n", "`r`n"
if (Test-Path -LiteralPath $guide) { [IO.File]::SetAttributes($guide, [IO.FileAttributes]::Normal) }
[IO.File]::WriteAllText($guide, $text, (New-Object Text.ASCIIEncoding))

# --- 5. Hide what nobody has to open ---------------------------------------------------------------
foreach ($h in 'app', 'collect', 'QAC helper.json',
    'QAC Computer Updater\collect', 'QAC Computer Updater\qac', 'QAC Computer Updater\qac.ico', 'QAC Computer Updater\QAC Computer Updater.exe',
    'QAC Mac Updater\qac') { Set-Hidden (Join-Path $Out $h) $true }
foreach ($s in 'Start Check-Up (Windows).exe', 'Start Check-Up (Mac).app', 'Check-Up Reports.html', 'Read Me First.txt', 'Check-Ups',
    'QAC Computer Updater', 'QAC Mac Updater', 'QAC Computer Updater\Install QAC Computer Updater.exe', 'QAC Mac Updater\Install QAC Mac Updater.app') { Set-Hidden (Join-Path $Out $s) $false }
# The Windows 11 files (unzipped, here or one folder down, or the .iso) are found by the update
# step; with none there, the folder stays in sight so they can be put in it.
$w11 = Join-Path $Out 'Windows 11'
$hasW11 = (Test-Path -LiteralPath (Join-Path $w11 'setup.exe')) -or
    @(Get-ChildItem -LiteralPath $w11 -Filter '*.iso' -File -Force -ErrorAction SilentlyContinue).Count -or
    @(Get-ChildItem -LiteralPath $w11 -Directory -Force -ErrorAction SilentlyContinue | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'setup.exe') }).Count
Set-Hidden $w11 ([bool]$hasW11)

# --- Check -----------------------------------------------------------------------------------------
$bad = @()
foreach ($p in $pairs) {
    if (-not (Test-Path -LiteralPath $p[1]) -or (Get-FileHashText $p[0]) -ne (Get-FileHashText $p[1])) { $bad += $p[1] }
}
if ($bad.Count) { throw ('These copies do not match their source: ' + ($bad -join ', ')) }
$shown = @(Get-ChildItem -LiteralPath $Out | ForEach-Object { $_.Name })
Write-Host ("Copied {0} kit files; every copy matches its source. The stick shows: {1}" -f $pairs.Count, ($shown -join ', '))
