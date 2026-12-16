# Sets up a USB stick (or a folder to copy onto one) from the repository, for development:
#   powershell -ExecutionPolicy Bypass -File tools\qac-build\make-stick.ps1 -Out F:\
# Three kinds (-For):
#   Me          (the default) your own stick: the check-up kit, both QAC installers, your
#               check-ups and your "QAC helper.json", as you use it.
#   Technician  a stick for another technician: the kit and the installers, with an empty
#               Check-Ups folder for their own check-ups. Nothing of yours goes on it: none of your
#               check-ups and not your QAC helper.json (-HelperName and -HelperContact put theirs
#               on it, so the apps they install show them).
#   Owner       a stick for a person you help (an end user): only the QAC installer, your QAC
#               helper.json from -From (so their app shows you as who to ask), and with -Owner NAME
#               the check-ups of that person's computers from -From, with the reports page to open
#               them. Nobody else's check-ups.
# -Apps Windows or Mac (Technician, Owner): only what is used on that kind of computer.
# -Windows11 (Technician, Owner, with Windows): copies the Windows 11 files from -From.
# A Technician or Owner stick must start empty (or be one made before for the same kind and
# person), so nothing of yours or of other people goes with it. The kind is kept in a hidden
# file, .qac-stick. Every kind: the kit's files as the repository tracks them in kit\ (Start
# Check-Up for Windows and for Mac in the "Computer Check-Up" folder; the reports page, app\ and
# collect\ at the top), the two installers in the "QAC Guardian" folder (build.ps1), an older
# stick's items removed (the Windows and Mac folders of 1.8.0, the QAC Computer Updater and QAC Mac
# Updater folders and the start apps at the top from before, tools, samples...), a short
# "Read Me First.txt", and what nobody has to open hidden (hidden on Windows is hidden on a Mac
# too: exFAT has one hidden flag and macOS uses it). It never changes an existing Check-Ups
# folder, QAC helper.json or Windows 11 files, then checks every copy.
#   -AllowMissingApp   passed on to build.ps1
# Pure ASCII.
param(
    [Parameter(Mandatory = $true)][string]$Out,
    [ValidateSet('Me', 'Technician', 'Owner')][string]$For = 'Me',
    [string]$From,
    [string]$Owner,
    [ValidateSet('Both', 'Windows', 'Mac')][string]$Apps = 'Both',
    [switch]$Windows11,
    [string]$HelperName,
    [string]$HelperContact,
    [switch]$AllowMissingApp
)
$ErrorActionPreference = 'Stop'
$kit = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
# The kit's version (VERSION), written in the guide and in the hidden .qac-stick file.
$kitVersion = ([IO.File]::ReadAllText((Join-Path $kit 'VERSION'))).Trim()
if ($kitVersion -notmatch '^\d+\.\d+\.\d+$') { throw 'VERSION is not a version (MAJOR.MINOR.PATCH).' }
function Get-Full([string]$P) {
    if (-not [IO.Path]::IsPathRooted($P)) { $P = Join-Path (Get-Location) $P }
    return [IO.Path]::GetFullPath($P)
}
$Out = Get-Full $Out
if ($Out.TrimEnd('\') -ieq $kit.TrimEnd('\')) { throw 'Out must not be the repository folder itself.' }
$norm = { param($s) ((("$s") -replace '\s+', ' ').Trim()).ToLowerInvariant() }

# --- What was asked for, checked before anything is changed ----------------------------------------
if ($Owner -and $For -ne 'Owner') { throw '-Owner is for -For Owner.' }
if ($Apps -ne 'Both' -and $For -eq 'Me') { throw '-Apps is for -For Technician or Owner (your own stick has both).' }
if (($HelperName -or $HelperContact) -and $For -ne 'Technician') { throw '-HelperName and -HelperContact are for -For Technician.' }
if ([bool]$HelperName -ne [bool]$HelperContact) { throw 'Give both -HelperName and -HelperContact (their name, and their phone or email).' }
if ($HelperName -and ($HelperName.Trim().Length -gt 60 -or $HelperContact.Trim().Length -gt 60)) { throw 'The name and the phone or email are 60 characters at most.' }
if ($Windows11 -and $For -eq 'Me') { throw '-Windows11 is for -For Technician or Owner (your own stick keeps its Windows 11 files).' }
if ($Windows11 -and $Apps -eq 'Mac') { throw '-Windows11 is for a stick with the Windows app.' }
if (($Owner -or $Windows11) -and -not $From) { throw 'Say where your things are with -From (your own stick, for example F:\).' }
if ($From) {
    $From = Get-Full $From
    if (-not [IO.Directory]::Exists($From)) { throw "$From is not there." }
    if ($From.TrimEnd('\') -ieq $Out.TrimEnd('\')) { throw '-From and -Out must be different sticks.' }
}
$win = $Apps -ne 'Mac'
$mac = $Apps -ne 'Windows'
if ($Windows11) {
    $w = (Join-Path $From 'Windows 11').TrimEnd('\')
    $files = @()
    if ([IO.Directory]::Exists($w)) { $files = @(Get-ChildItem -LiteralPath $w -Recurse -File -Force | Where-Object { $_.Name -ne 'README.txt' }) }
    if (-not @($files | Where-Object { $_.Name -ieq 'setup.exe' -or $_.Extension -ieq '.iso' }).Count) { throw "There are no Windows 11 files in $w." }
}
# The check-ups of this owner's computers: a computer goes only when every owner name saved with it
# (owner.txt and each visit's summary) is this person, so nobody else's check-ups go with them.
$cases = @()
if ($Owner) {
    $want1 = & $norm $Owner
    $src = Join-Path $From 'Check-Ups'
    $seen = @{}
    if ([IO.Directory]::Exists($src)) {
        foreach ($c in [IO.Directory]::GetDirectories($src)) {
            $found = @()
            $ot = Join-Path $c 'owner.txt'
            if ([IO.File]::Exists($ot)) { foreach ($l in [IO.File]::ReadAllLines($ot)) { if ($l.StartsWith('owner=')) { $found += $l.Substring(6) } } }
            foreach ($v in [IO.Directory]::GetDirectories($c)) {
                $sf = Join-Path $v 'summary.json'
                if (-not [IO.File]::Exists($sf)) { continue }
                try { $found += [string](ConvertFrom-Json ([IO.File]::ReadAllText($sf))).owner } catch { $found += '(unreadable)' }
            }
            $found = @($found | ForEach-Object { & $norm $_ } | Where-Object { $_ })
            foreach ($n in $found) { $seen[$n] = $true }
            if ($found.Count -and -not @($found | Where-Object { $_ -ne $want1 }).Count) { $cases += $c }
        }
    }
    if (-not $cases.Count) {
        throw ("No saved check-ups on $From name `"$Owner`" as the owner. Owners there: " + ((@($seen.Keys) | Sort-Object) -join ', '))
    }
}

# Only an empty folder, a new one, or a stick made before for the same kind (and person): never
# someone's other folder, and never your own stick turned into one for somebody else.
$system = @('System Volume Information', '$RECYCLE.BIN', '.Spotlight-V100', '.fseventsd', '.Trashes', '.TemporaryItems')
$marks = @('Check-Ups', 'Check-Up Reports.html', 'Computer Check-Up', 'QAC Guardian', 'QAC Updater', 'Start Check-Up (Windows).exe', 'Start Check-Up (Mac).app', 'QAC Computer Updater', 'QAC Mac Updater',
    'Start Check-Up (Windows).cmd', 'Start Check-Up (Mac).command')
$markerPath = Join-Path $Out '.qac-stick'
$madeOwner = ''
if (Test-Path -LiteralPath $Out) {
    $names = @(Get-ChildItem -LiteralPath $Out -Force | ForEach-Object { $_.Name } | Where-Object { $system -notcontains $_ })
    if ($names.Count) {
        $made = ''
        if (Test-Path -LiteralPath $markerPath) {
            foreach ($l in [IO.File]::ReadAllLines($markerPath)) {
                if ($l.StartsWith('for=')) { $made = $l.Substring(4).Trim() }
                if ($l.StartsWith('owner=')) { $madeOwner = $l.Substring(6).Trim() }
            }
        }
        if ($made -and $made -ne $For) { throw "$Out was made for -For $made, not -For $For. Use an empty stick." }
        if (-not $made) {
            if ($For -ne 'Me') { throw "$Out is not empty. Use an empty stick for another technician or an owner, so none of your check-ups or details go with it." }
            if (-not @($names | Where-Object { $marks -contains $_ }).Count) { throw "$Out does not look like a check-up stick. Use the stick, or an empty folder." }
        }
        if ($Owner -and $madeOwner -and $madeOwner -ne (& $norm $Owner)) { throw "$Out was made for another person's check-ups. Use an empty stick." }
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
function Remove-Here([string]$Name) {
    $p = Join-Path $Out $Name
    if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Recurse -Force; Write-Host "Removed $Name" }
}
# A folder of the stick's own goes once nothing is left in it but what a Mac adds by itself
# (.DS_Store and the ._ files it keeps on exFAT); with anything else in it, it stays and says so.
function Remove-IfEmpty([string]$Name) {
    $p = Join-Path $Out $Name
    if (-not (Test-Path -LiteralPath $p -PathType Container)) { return }
    $other = @(Get-ChildItem -LiteralPath $p -Force | Where-Object { $_.Name -ne '.DS_Store' -and -not $_.Name.StartsWith('._') })
    if ($other.Count) { Write-Warning ("Kept the $Name folder: it has other things in it (" + (($other | ForEach-Object { $_.Name }) -join ', ') + ').'); return }
    Remove-Item -LiteralPath $p -Recurse -Force
    Write-Host "Removed $Name"
}
$pairs = New-Object Collections.Generic.List[object]       # copies checked byte for byte
$sized = New-Object Collections.Generic.List[object]       # big copies (the Windows 11 files) checked by size
function Copy-Checked([string]$Src, [string]$To) {
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($To))
    if (Test-Path -LiteralPath $To) { [IO.File]::SetAttributes($To, [IO.FileAttributes]::Normal) }
    [IO.File]::Copy($Src, $To, $true)
    [IO.File]::SetAttributes($To, [IO.FileAttributes]::Normal)
    $pairs.Add(@($Src, $To))
}
function Copy-Folder([string]$Src, [string]$To) {
    foreach ($f in [IO.Directory]::GetFiles($Src)) { Copy-Checked $f ([IO.Path]::Combine($To, [IO.Path]::GetFileName($f))) }
    foreach ($d in [IO.Directory]::GetDirectories($Src)) { Copy-Folder $d ([IO.Path]::Combine($To, [IO.Path]::GetFileName($d))) }
}

# --- 0. A helper file in an older stick's installer folders ----------------------------------------
# The installers were in "QAC Computer Updater" and "QAC Mac Updater" before 1.8.0, in the
# "Windows" and "Mac" folders in 1.8.0, and in "QAC Updater" before 2.0.0; a QAC helper.json could be kept there. Those folders go
# (step 3), so it moves to the top of the stick first. A different one already at the top stops
# everything here, before any change.
$topHelper = Join-Path $Out 'QAC helper.json'
$oldHelpers = @(foreach ($n in 'QAC Computer Updater', 'QAC Mac Updater', 'Windows', 'Mac', 'QAC Updater') {
    $h = Join-Path (Join-Path $Out $n) 'QAC helper.json'
    if (Test-Path -LiteralPath $h -PathType Leaf) { $h }
})
if ($oldHelpers.Count) {
    $keep = $topHelper
    if (-not (Test-Path -LiteralPath $topHelper -PathType Leaf)) { $keep = $oldHelpers[0] }
    foreach ($h in $oldHelpers) {
        if ((Get-FileHashText $h) -ne (Get-FileHashText $keep)) {
            throw "$h is not the same as $keep. Keep the one you want at the top of the stick ($topHelper), delete the other, then run this again."
        }
    }
    if ($keep -ne $topHelper) {
        [IO.File]::SetAttributes($keep, [IO.FileAttributes]::Normal)
        Move-Item -LiteralPath $keep -Destination $topHelper
        Write-Host "Moved QAC helper.json to the top of the stick"
    }
    # The other copies are the same as the one at the top now (checked above), so they go, and
    # their old folders can then be removed.
    foreach ($h in $oldHelpers) {
        if (Test-Path -LiteralPath $h -PathType Leaf) { [IO.File]::SetAttributes($h, [IO.FileAttributes]::Normal); Remove-Item -LiteralPath $h -Force }
    }
}

# --- 1. The kit's own files ------------------------------------------------------------------------
# The repository's kit\ folder is laid out as the stick is. An owner gets only the reports page
# (when their check-ups go with it); the others get the kit, with Start Check-Up for each kind of
# computer they check, in the "Computer Check-Up" folder.
if ($For -eq 'Owner') { $want = @(); if ($Owner) { $want = @('Check-Up Reports.html', 'app') } }
else {
    $want = @('Check-Up Reports.html', 'app', 'collect')
    if ($win) { $want += 'Computer Check-Up/Start Check-Up (Windows).exe', 'Windows 11/README.txt' }
    if ($mac) { $want += 'Computer Check-Up/Start Check-Up (Mac).app' }
}
$tracked = @()
if ($want.Count) {
    $tracked = @(& git -C $kit ls-files -- @($want | ForEach-Object { 'kit/' + $_ }))
    if ($LASTEXITCODE -ne 0 -or $tracked.Count -lt 5) { throw 'Could not list the kit''s files (git ls-files).' }
}
# These folders are the kit's alone: replaced whole, so no old file stays behind.
foreach ($t in 'app', 'collect', 'Computer Check-Up\Start Check-Up (Mac).app') { $p = Join-Path $Out $t; if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Recurse -Force } }
foreach ($rel in $tracked) { $r = $rel -replace '/', '\'; Copy-Checked (Join-Path $kit $r) (Join-Path $Out $r.Substring(4)) }

# --- 2. The QAC Guardian folder ----------------------------------------------------------------------
$build = Join-Path $PSScriptRoot 'build.ps1'
if ($AllowMissingApp) { & $build -Out $Out -Apps $Apps -AllowMissingApp } else { & $build -Out $Out -Apps $Apps }

# --- 3. What an older stick had but nobody needs there ---------------------------------------------
# Before 1.8.0 the start apps were at the top and the installers in their own folders.
foreach ($n in 'tools', 'samples', 'README.md', 'Start Check-Up (Windows).cmd', 'Start Check-Up (Mac).command',
    'Start Check-Up (Windows).exe', 'Start Check-Up (Mac).app', 'QAC Computer Updater', 'QAC Mac Updater') { Remove-Here $n }
# In 1.8.0 Start Check-Up and the installer were side by side in the "Windows" and "Mac" folders:
# what it put there goes, then each folder once nothing else is in it.
foreach ($n in 'Windows\Start Check-Up.exe', 'Windows\Install QAC Computer Updater.exe', 'Windows\collect', 'Windows\qac', 'Windows\qac.ico',
    'Windows\QAC Computer Updater.exe', 'Mac\Start Check-Up.app', 'Mac\Install QAC Mac Updater.app', 'Mac\qac') { Remove-Here $n }
# Before 2.0.0 the installers were in the "QAC Updater" folder, with the old names.
foreach ($n in 'Install QAC Computer Updater.exe', 'Install QAC Mac Updater.app', 'QAC Computer Updater.exe', 'app', 'collect', 'qac', 'lib', 'WebView2', 'qac.ico') { Remove-Here ('QAC Updater\' + $n) }
foreach ($n in 'Windows', 'Mac', 'QAC Updater') { Remove-IfEmpty $n }
# Start Check-Up only for the kinds of computer this stick checks; none on an owner's stick.
if (-not $win -or $For -eq 'Owner') { Remove-Here 'Computer Check-Up\Start Check-Up (Windows).exe' }
if (-not $mac -or $For -eq 'Owner') { Remove-Here 'Computer Check-Up\Start Check-Up (Mac).app' }
if ($For -eq 'Owner') { Remove-Here 'collect'; Remove-IfEmpty 'Computer Check-Up' }
if (-not $win -and $For -ne 'Me') { Remove-Here 'Windows 11' }

# --- 4. What each kind keeps of its own ------------------------------------------------------------
$helper = Join-Path $Out 'QAC helper.json'
if ($For -eq 'Technician') {
    [void][IO.Directory]::CreateDirectory((Join-Path $Out 'Check-Ups'))
    if ($HelperName) {
        $j = '{ "name": ' + (ConvertTo-Json $HelperName.Trim()) + ', "contact": ' + (ConvertTo-Json $HelperContact.Trim()) + ' }'
        if (Test-Path -LiteralPath $helper) { [IO.File]::SetAttributes($helper, [IO.FileAttributes]::Normal) }
        [IO.File]::WriteAllText($helper, $j + "`r`n", (New-Object Text.UTF8Encoding $false))
    }
}
if ($For -eq 'Owner') {
    $fh = $null
    if ($From) { $fh = Join-Path $From 'QAC helper.json' }
    if ($fh -and (Test-Path -LiteralPath $fh)) { Copy-Checked $fh $helper }
    elseif (-not (Test-Path -LiteralPath $helper)) { Write-Warning 'No QAC helper.json (from -From): the app will not show who to ask for help until it is set in its Settings.' }
}
if ($Owner) {
    $dst = Join-Path $Out 'Check-Ups'
    $parts = @()
    foreach ($c in $cases) {
        $to = Join-Path $dst ([IO.Path]::GetFileName($c))
        Copy-Folder $c $to
        Write-Host ('Check-ups copied for ' + $Owner + ': ' + [IO.Path]::GetFileName($c))
    }
    # The reports page's list: only this person's computers.
    foreach ($c in [IO.Directory]::GetDirectories($dst)) {
        foreach ($v in [IO.Directory]::GetDirectories($c)) {
            $sf = Join-Path $v 'summary.json'
            if ([IO.File]::Exists($sf)) { $parts += ([IO.File]::ReadAllText($sf)).Trim() }
        }
    }
    [IO.File]::WriteAllText((Join-Path $dst 'index.js'), ('window.CHECKUP_INDEX = [' + ($parts -join ",`n") + "];`n"), (New-Object Text.UTF8Encoding $false))
}
if ($Windows11) {
    Write-Host ('Copying the Windows 11 files ({0:N1} GB)...' -f (($files | Measure-Object Length -Sum).Sum / 1GB))
    $wOut = Join-Path $Out 'Windows 11'
    & robocopy.exe $w $wOut /E /XF README.txt /R:1 /W:1 /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "Copying the Windows 11 files failed (robocopy $LASTEXITCODE)." }
    foreach ($f in $files) { $sized.Add(@($f.FullName, (Join-Path $wOut $f.FullName.Substring($w.Length + 1)), $f.Length)) }
}

# --- 5. The short guide ----------------------------------------------------------------------------
$hasWin = Test-Path -LiteralPath (Join-Path $Out 'QAC Guardian\Install QAC Computer Guardian.exe')
$hasMac = Test-Path -LiteralPath (Join-Path $Out 'QAC Guardian\Install QAC Mac Guardian.app')
$g = New-Object Collections.Generic.List[string]
if ($For -eq 'Owner') {
    $g.Add('QAC GUARDIAN'); $g.Add('============'); $g.Add(''); $g.Add('Open the "QAC Guardian" folder, then:')
    if ($hasWin) {
        $g.Add(''); $g.Add('ON YOUR WINDOWS PC'); $g.Add('  Double-click "Install QAC Computer Guardian". Click Yes when Windows asks.')
        $g.Add('  Afterwards, open "QAC Computer Guardian" from the Start menu.')
    }
    if ($hasMac) {
        $g.Add(''); $g.Add('ON YOUR MAC'); $g.Add('  Double-click "Install QAC Mac Guardian".'); $g.Add('  Afterwards, open "QAC Mac Guardian" from Applications.')
    }
    $g.Add(''); $g.Add('The app checks your computer, helps keep it up to date, and keeps'); $g.Add('your own check-up reports on your computer.')
    if ($Owner) { $g.Add(''); $g.Add('YOUR CHECK-UPS'); $g.Add('  Double-click "Check-Up Reports" to see the check-ups done on your'); $g.Add('  computers. They are kept in the "Check-Ups" folder.') }
} else {
    $g.Add('COMPUTER CHECK-UP STICK'); $g.Add('=======================')
    $g.Add(''); $g.Add('CHECK A COMPUTER: open the "Computer Check-Up" folder')
    if ($hasWin) { $g.Add('  On a Windows PC, double-click "Start Check-Up (Windows)".') }
    if ($hasMac) { $g.Add('  On a Mac, double-click "Start Check-Up (Mac)".') }
    $g.Add(''); $g.Add('PAST CHECK-UPS AND REPORTS'); $g.Add('  Double-click "Check-Up Reports". It opens in your web browser.'); $g.Add('  Saved check-ups are kept in the "Check-Ups" folder.')
    $g.Add(''); $g.Add('INSTALL QAC GUARDIAN FOR THE OWNER: open the "QAC Guardian" folder')
    if ($hasWin) { $g.Add('  On a Windows PC, double-click "Install QAC Computer Guardian".') }
    if ($hasMac) { $g.Add('  On a Mac, double-click "Install QAC Mac Guardian".') }
    if ($For -eq 'Technician' -and -not (Test-Path -LiteralPath $helper)) {
        $g.Add(''); $g.Add('YOUR NAME IN THE APPS'); $g.Add('  The apps you install have a "Need a hand?" box. After installing,')
        $g.Add('  put your name and phone or email in the app''s Settings, under'); $g.Add('  "Who to ask for help".')
    }
}
$g.Add('')
$g.Add('Some files on this stick are hidden because they are needed but you')
$g.Add('never have to open them. Please leave them as they are.')
$g.Add('')
$g.Add("Version $kitVersion")
$guide = Join-Path $Out 'Read Me First.txt'
if (Test-Path -LiteralPath $guide) { [IO.File]::SetAttributes($guide, [IO.FileAttributes]::Normal) }
[IO.File]::WriteAllText($guide, (($g -join "`r`n") + "`r`n"), (New-Object Text.ASCIIEncoding))

# --- 6. Hide what nobody has to open ---------------------------------------------------------------
foreach ($h in 'app', 'collect', 'QAC helper.json') { Set-Hidden (Join-Path $Out $h) $true }
foreach ($s in 'Computer Check-Up', 'QAC Guardian', 'Check-Up Reports.html', 'Read Me First.txt', 'Check-Ups',
    'Computer Check-Up\Start Check-Up (Windows).exe', 'Computer Check-Up\Start Check-Up (Mac).app',
    'QAC Guardian\Install QAC Computer Guardian.exe', 'QAC Guardian\Install QAC Mac Guardian.app') { Set-Hidden (Join-Path $Out $s) $false }
# The Windows 11 files (unzipped, here or one folder down, or the .iso) are found by the update
# step and the installer; with none there, the folder stays in sight so they can be put in it.
$w11 = Join-Path $Out 'Windows 11'
$hasW11 = (Test-Path -LiteralPath (Join-Path $w11 'setup.exe')) -or
    @(Get-ChildItem -LiteralPath $w11 -Filter '*.iso' -File -Force -ErrorAction SilentlyContinue).Count -or
    @(Get-ChildItem -LiteralPath $w11 -Directory -Force -ErrorAction SilentlyContinue | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'setup.exe') }).Count
Set-Hidden $w11 ([bool]$hasW11)
# Which kind of stick this is (and whose check-ups an owner's has), so it is updated as the same
# kind next time and never gets anyone else's check-ups.
$keepOwner = $madeOwner
if ($Owner) { $keepOwner = & $norm $Owner }
$m = "for=$For`r`nversion=$kitVersion`r`n"
if ($For -eq 'Owner' -and $keepOwner) { $m += "owner=$keepOwner`r`n" }
if (Test-Path -LiteralPath $markerPath) { [IO.File]::SetAttributes($markerPath, [IO.FileAttributes]::Normal) }
[IO.File]::WriteAllText($markerPath, $m, (New-Object Text.UTF8Encoding $false))
Set-Hidden $markerPath $true

# --- Check -----------------------------------------------------------------------------------------
$bad = @()
foreach ($p in $pairs) {
    if (-not (Test-Path -LiteralPath $p[1]) -or (Get-FileHashText $p[0]) -ne (Get-FileHashText $p[1])) { $bad += $p[1] }
}
foreach ($p in $sized) {
    if (-not (Test-Path -LiteralPath $p[1]) -or (Get-Item -LiteralPath $p[1] -Force).Length -ne $p[2]) { $bad += $p[1] }
}
if ($bad.Count) { throw ('These copies do not match their source: ' + ($bad -join ', ')) }
$shown = @(Get-ChildItem -LiteralPath $Out | ForEach-Object { $_.Name })
Write-Host ("Made a stick for {0}: copied {1} files; every copy matches its source. It shows: {2}" -f $For, ($pairs.Count + $sized.Count), ($shown -join ', '))
