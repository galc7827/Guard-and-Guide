# QAC Computer Guardian (Windows): the install, upgrade and uninstall steps, as functions.
# Dot-sourced by Install-QacWindows.ps1, Uninstall-QacWindows.ps1 and the tests. It is also
# installed into the app's qac\install folder, so the app can call Set-QacReminder from Settings.
# Pure ASCII. Nothing in here shows a window.
#
# Test overrides (so a test never touches the real Program Files, ProgramData, Start menu,
# Apps & features or Task Scheduler). They are honoured ONLY when this process is not running as
# an administrator: an environment variable of a standard user can reach an elevated process, so
# an elevated install or uninstall ignores every one of them and always uses the real places.
#   QAC_INSTALL_DIR     the install folder           QAC_DATA_DIR      the data folder
#   QAC_STARTMENU_DIR   the Start menu Programs dir  QAC_UNINSTALL_KEY the Apps & features key
#   QAC_TASK_PREFIX     put in front of the task name
#   QAC_FAKE_BUILD      pretend the Windows build number (a Windows 10 PC is below 22000)
#   QAC_FAKE_FREE_BYTES pretend the free space on the install drive

$script:QacVersion = '2.0.0'
$script:QacName = 'QAC Computer Guardian'
$script:QacAppId = 'QAC.ComputerUpdater'
$script:QacExeName = 'QAC Computer Guardian.exe'
$script:QacUninstallExeName = 'Uninstall QAC Computer Guardian.exe'
$script:QacHelperName = 'QAC helper.json'
# Its name before 2.0.0. An install under that name is moved over and its leftovers removed
# (Move-QacOldData, Remove-QacOldInstall). The Apps & features key and the AppId never changed.
$script:QacOldName = 'QAC Computer Updater'

# True when this process is elevated. Cached: the answer cannot change while it runs.
function Test-QacAdmin {
    if ($null -eq $script:QacIsAdmin) {
        $id = [Security.Principal.WindowsIdentity]::GetCurrent()
        $script:QacIsAdmin = (New-Object Security.Principal.WindowsPrincipal($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    }
    return $script:QacIsAdmin
}

# A test override from the environment: ignored when elevated.
function Get-QacOverride([string]$Name) {
    if (Test-QacAdmin) { return $null }
    $v = [Environment]::GetEnvironmentVariable($Name)
    if ($v) { return $v }
    return $null
}

# The 64-bit Program Files folder, also when this PowerShell happens to be a 32-bit one.
function Get-QacProgramFiles64 {
    $pf = [Environment]::GetFolderPath('ProgramFiles')
    if ([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess) {
        $pf = Join-Path ([IO.Path]::GetPathRoot([Environment]::GetFolderPath('Windows'))) 'Program Files'
    }
    return $pf
}

function Get-QacPaths {
    # The program, data and Start menu folders come from Windows itself (known folders), never from
    # environment variables, which an ordinary user could have set before asking for permission
    # (not even GetFolderPath('CommonPrograms'): Windows expands it from %ProgramData%).
    $pf = Get-QacProgramFiles64
    $install = Get-QacOverride 'QAC_INSTALL_DIR'
    if (-not $install) { $install = Join-Path $pf $script:QacName }
    $data = Get-QacOverride 'QAC_DATA_DIR'
    if (-not $data) { $data = Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) $script:QacName }
    $start = Get-QacOverride 'QAC_STARTMENU_DIR'
    if (-not $start) { $start = Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) 'Microsoft\Windows\Start Menu\Programs' }
    $key = Get-QacOverride 'QAC_UNINSTALL_KEY'
    if (-not $key) { $key = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\QACComputerUpdater' }
    $prefix = Get-QacOverride 'QAC_TASK_PREFIX'
    if (-not $prefix) { $prefix = '' }
    $full = [IO.Path]::GetFullPath($install)
    return @{
        Install = $full
        Data = [IO.Path]::GetFullPath($data)
        StartMenuDir = $start
        Shortcut = Join-Path $start ($script:QacName + '.lnk')
        UninstallKey = $key
        TaskName = $prefix + $script:QacName + ' reminder'
        Exe = Join-Path $full $script:QacExeName
        UninstallExe = Join-Path $full $script:QacUninstallExeName
        # Where an install from before 2.0.0 is: the same places, under the old name.
        OldInstall = Join-Path ([IO.Path]::GetDirectoryName($full)) $script:QacOldName
        OldExe = Join-Path (Join-Path ([IO.Path]::GetDirectoryName($full)) $script:QacOldName) ($script:QacOldName + '.exe')
        OldData = Join-Path ([IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($data))) $script:QacOldName
        OldShortcut = Join-Path $start ($script:QacOldName + '.lnk')
        OldTaskName = $prefix + $script:QacOldName + ' reminder'
        IsOverridden = [bool]((Get-QacOverride 'QAC_INSTALL_DIR') -or (Get-QacOverride 'QAC_DATA_DIR'))
    }
}

function Get-QacWindowsBuild {
    $fake = Get-QacOverride 'QAC_FAKE_BUILD'
    if ($fake) { return [int]$fake }
    return [Environment]::OSVersion.Version.Build
}

# Windows 10 builds are below 22000.
function Test-QacWindows10 { return ((Get-QacWindowsBuild) -lt 22000) }

# The folder that holds the files to install: the folder the installer exe unpacked them into
# (tools\qac-build\windows-payload.ps1 lists them). This script lives in <source>\qac\install.
function Get-QacSourceRoot([string]$ScriptDir) {
    return [IO.Path]::GetFullPath((Join-Path $ScriptDir '..\..'))
}

# True when $Path is the same folder as $Folder or inside it.
function Test-QacInsideFolder([string]$Path, [string]$Folder) {
    $a = [IO.Path]::GetFullPath($Path).TrimEnd('\') + '\'
    $b = [IO.Path]::GetFullPath($Folder).TrimEnd('\') + '\'
    return $a.StartsWith($b, [StringComparison]::OrdinalIgnoreCase)
}

# The first of these that exists, or $null.
function Find-QacFirst([string[]]$Paths) {
    foreach ($p in $Paths) { if ($p -and (Test-Path -LiteralPath $p)) { return $p } }
    return $null
}

# Each is next to the installer on the stick, or (pictures from the repository) in apps\.
function Get-QacSourceFiles([string]$Source) {
    $r = @{}
    $r.Exe = Find-QacFirst @((Join-Path $Source $script:QacExeName), (Join-Path $Source 'apps\windows\bin\QAC Computer Guardian.exe'))
    $r.Icon = Find-QacFirst @((Join-Path $Source 'qac.ico'), (Join-Path $Source 'apps\brand\qac.ico'))
    $r.InstallerExe = Find-QacFirst @((Join-Path $Source 'Install QAC Computer Guardian.exe'), (Join-Path $Source 'apps\install\Install QAC Computer Guardian.exe'))
    return $r
}

# The app's programs that are running from this install folder: the exe, and the PowerShell
# that shows the window (it keeps running if the exe was closed from the outside).
function Get-QacRunning([string]$Install) {
    $found = @()
    foreach ($proc in @(Get-Process -Name $script:QacName, $script:QacOldName -ErrorAction SilentlyContinue)) {
        try { if ($proc.Path -and $proc.Path.StartsWith($Install, [StringComparison]::OrdinalIgnoreCase)) { $found += $proc } } catch { }
    }
    try {
        $prefix = (Join-Path $Install 'qac\windows\')
        foreach ($c in @(Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" -ErrorAction Stop)) {
            if ($c.CommandLine -and $c.CommandLine.IndexOf($prefix, [StringComparison]::OrdinalIgnoreCase) -ge 0) { $found += $c }
        }
    } catch { }
    return $found
}

# Plain words for what is missing, or $null when everything needed is there.
function Test-QacSource([string]$Source) {
    $f = Get-QacSourceFiles $Source
    $missing = @()
    if (-not $f.Exe) { $missing += 'the program itself' }
    foreach ($d in 'collect', 'qac\shared', 'qac\windows') { if (-not (Test-Path -LiteralPath (Join-Path $Source $d))) { $missing += $d } }
    foreach ($j in 'kb.json', 'password.json', 'lessons.json') { if (-not (Test-Path -LiteralPath (Join-Path $Source "qac\shared\$j"))) { $missing += "qac\shared\$j" } }
    foreach ($c in 'Assess-Windows.ps1', 'Update-Windows.ps1', 'UpdateCore.ps1', 'UpdateWindow.ps1', 'WindowParts.ps1') {
        if (-not (Test-Path -LiteralPath (Join-Path $Source "collect\$c"))) { $missing += "collect\$c" }
    }
    if ($missing.Count) { return 'Some of the installer''s files are missing (' + ($missing -join ', ') + '). Set up the USB stick again, then open the installer from its QAC Guardian folder.' }
    return $null
}

# False for a folder on the drive Windows is on. A test can allow that drive (QAC_W11_ANY_DRIVE,
# like every test setting honoured only when not running as administrator).
function Test-QacOffSystemDrive([string]$Path) {
    $p = $Path
    if ($p.StartsWith('\\?\') -or $p.StartsWith('\\.\')) { $p = $p.Substring(4) }
    $sys = [IO.Path]::GetPathRoot([Environment]::GetFolderPath('Windows'))
    if ([IO.Path]::GetPathRoot($p) -ine $sys) { return $true }
    return [bool](Get-QacOverride 'QAC_W11_ANY_DRIVE')
}

# Every file in a folder and the folders in it, never through a link (a junction or symbolic
# link can point anywhere, such as at folders only administrators can read).
function Get-QacPlainFiles([string]$Dir) {
    $todo = New-Object 'System.Collections.Generic.Stack[string]'
    $todo.Push($Dir)
    while ($todo.Count -gt 0) {
        foreach ($e in (New-Object IO.DirectoryInfo -ArgumentList $todo.Pop()).GetFileSystemInfos()) {
            if ($e.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
            if ($e -is [IO.DirectoryInfo]) { $todo.Push($e.FullName) } else { $e }
        }
    }
}

# The part of the Windows 11 files on the stick that can be copied: its folder and size.
# Never from the drive Windows is on: an installer copied into Downloads must not pick up a
# "Windows 11" folder some other program put there, since the app later runs its setup.exe as
# administrator. Never through a link either.
function Find-QacWindows11([string]$Source) {
    foreach ($c in @((Join-Path $Source '..\Windows 11'), (Join-Path $Source 'Windows 11'))) {
        if (-not (Test-Path -LiteralPath $c -PathType Container)) { continue }
        $dir = [IO.Path]::GetFullPath($c)
        if (-not (Test-QacOffSystemDrive $dir)) { continue }
        if ([IO.File]::GetAttributes($dir) -band [IO.FileAttributes]::ReparsePoint) { continue }
        try { $files = @(Get-QacPlainFiles $dir | Where-Object { $_.Name -ne 'README.txt' }) } catch { continue }
        $usable = $files | Where-Object { $_.Name -ieq 'setup.exe' -or $_.Extension -ieq '.iso' }
        if (-not $usable) { continue }
        $size = [long]0
        foreach ($x in $files) { $size += $x.Length }
        return @{ Dir = $dir; Bytes = $size }
    }
    return $null
}

function Get-QacFreeBytes([string]$Path) {
    $fake = Get-QacOverride 'QAC_FAKE_FREE_BYTES'
    if ($fake) { return [long]$fake }
    $root = [IO.Path]::GetPathRoot([IO.Path]::GetFullPath($Path))
    if ($root.StartsWith('\\')) { return [long]::MaxValue }
    return (New-Object IO.DriveInfo($root)).AvailableFreeSpace
}

function Format-QacSize([long]$Bytes) {
    if ($Bytes -ge 1GB) { return ('{0:N1} GB' -f ($Bytes / 1GB)) }
    return ('{0:N0} MB' -f ($Bytes / 1MB))
}

function Get-QacInstalledVersion {
    $p = Get-QacPaths
    if ((Test-Path -LiteralPath $p.Exe) -or (Test-Path -LiteralPath $p.OldExe)) {
        try { $v = (Get-ItemProperty -LiteralPath $p.UninstallKey -ErrorAction Stop).DisplayVersion; if ($v) { return [string]$v } } catch { }
        return 'an earlier version'
    }
    return $null
}

# Compares two version numbers such as 1.0.0 and 1.2: -1 when A is older than B, 0 when the same,
# 1 when A is newer. Missing parts count as 0 (1.0 is 1.0.0). $null when either is not a plain
# version number (such as 'an earlier version'), so nothing is decided from it.
function Compare-QacVersion([string]$A, [string]$B) {
    $re = '^[0-9]{1,9}(\.[0-9]{1,9}){0,3}$'
    if ($A -notmatch $re -or $B -notmatch $re) { return $null }
    $x = $A.Split('.'); $y = $B.Split('.')
    for ($i = 0; $i -lt 4; $i++) {
        $p = 0; $q = 0
        if ($i -lt $x.Count) { $p = [int]$x[$i] }
        if ($i -lt $y.Count) { $q = [int]$y[$i] }
        if ($p -lt $q) { return -1 }
        if ($p -gt $q) { return 1 }
    }
    return 0
}

# The installed version when it is newer than this installer's, else $null. An installer from an
# older USB stick must not quietly put an older version back.
function Get-QacNewerInstalled {
    $v = Get-QacInstalledVersion
    if ($v -and (Compare-QacVersion $v $script:QacVersion) -eq 1) { return $v }
    return $null
}

# What to tell the person when this computer already has a newer version: nothing is changed.
function Get-QacNewerText([string]$Installed) {
    return ('This computer already has a newer version of QAC Computer Guardian (' + $Installed + '). This USB stick has an older one (' + $script:QacVersion + '), so nothing was changed.')
}

# --- Files -------------------------------------------------------------------------------------

# Removes one file or folder (and what is inside it) WITHOUT ever following a junction or a
# symbolic link: a link is removed itself, whatever it points to is left alone.
function Remove-QacTreeOnce([string]$Path) {
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if (-not $item) { return }
    $attr = [IO.File]::GetAttributes($Path)
    $isLink = (($attr -band [IO.FileAttributes]::ReparsePoint) -ne 0)
    $isDir = (($attr -band [IO.FileAttributes]::Directory) -ne 0)
    if (($attr -band [IO.FileAttributes]::ReadOnly) -ne 0) { [IO.File]::SetAttributes($Path, ($attr -band (-bnot [IO.FileAttributes]::ReadOnly))) }
    if ($isDir) {
        if (-not $isLink) {
            foreach ($child in [IO.Directory]::GetFileSystemEntries($Path)) { Remove-QacTreeOnce $child }
        }
        [IO.Directory]::Delete($Path, $false)
    } else {
        [IO.File]::Delete($Path)
    }
}

# Removes a link (junction or symbolic link) itself, never what it points to.
function Remove-QacLink([string]$Path) {
    $attr = [IO.File]::GetAttributes($Path)
    if (($attr -band [IO.FileAttributes]::ReadOnly) -ne 0) { [IO.File]::SetAttributes($Path, ($attr -band (-bnot [IO.FileAttributes]::ReadOnly))) }
    if (($attr -band [IO.FileAttributes]::Directory) -ne 0) { [IO.Directory]::Delete($Path) } else { [IO.File]::Delete($Path) }
}

# $true when something (a file, a folder or a link, even a broken one) is at the path.
function Test-QacExists([string]$Path) {
    try { [void][IO.File]::GetAttributes($Path); return $true } catch { return $false }
}

function Remove-QacTree([string]$Path) {
    for ($i = 0; $i -lt 4; $i++) {
        try { Remove-QacTreeOnce $Path; return } catch { Start-Sleep -Milliseconds 400 }
    }
    Remove-QacTreeOnce $Path
}

function Copy-QacTree([string]$From, [string]$To, [string[]]$SkipTop = @()) {
    [void][IO.Directory]::CreateDirectory($To)
    foreach ($f in [IO.Directory]::GetFiles($From)) {
        $t = [IO.Path]::Combine($To, [IO.Path]::GetFileName($f))
        [IO.File]::Copy($f, $t, $true)
        [IO.File]::SetAttributes($t, [IO.FileAttributes]::Normal)
    }
    foreach ($d in [IO.Directory]::GetDirectories($From)) {
        $n = [IO.Path]::GetFileName($d)
        if ($SkipTop -contains $n) { continue }
        Copy-QacTree $d ([IO.Path]::Combine($To, $n))
    }
}

function Copy-QacFile([string]$From, [string]$To) {
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($To))
    [IO.File]::Copy($From, $To, $true)
    [IO.File]::SetAttributes($To, [IO.FileAttributes]::Normal)
}

# Copies a folder with a running byte count (the Windows 11 files are many gigabytes).
function Copy-QacBig([string]$From, [string]$To, [scriptblock]$OnBytes) {
    $buf = New-Object byte[] (4MB)
    $done = [long]0
    foreach ($f in @(Get-QacPlainFiles $From)) {
        if ($f.Name -eq 'README.txt' -and $f.DirectoryName -eq $From) { continue }
        $rel = $f.FullName.Substring($From.Length).TrimStart('\')
        $dest = Join-Path $To $rel
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dest))
        $in = [IO.File]::OpenRead($f.FullName)
        try {
            $out = [IO.File]::Create($dest)
            try {
                while (($n = $in.Read($buf, 0, $buf.Length)) -gt 0) {
                    $out.Write($buf, 0, $n)
                    $done += $n
                    if ($OnBytes) { & $OnBytes $done }
                }
            } finally { $out.Dispose() }
        } finally { $in.Dispose() }
    }
}

function Copy-QacProgramFiles([string]$Source, [string]$Install) {
    $f = Get-QacSourceFiles $Source
    # The old program files go; the Windows 11 folder stays.
    foreach ($d in 'app', 'collect', 'qac', 'lib') { Remove-QacTree (Join-Path $Install $d) }
    [void][IO.Directory]::CreateDirectory($Install)
    Copy-QacFile $f.Exe (Join-Path $Install $script:QacExeName)
    if ($f.Icon) { Copy-QacFile $f.Icon (Join-Path $Install 'qac.ico') }
    $col = Join-Path $Install 'collect'
    foreach ($c in 'Assess-Windows.ps1', 'WindowParts.ps1', 'Update-Windows.ps1', 'UpdateCore.ps1', 'UpdateWindow.ps1', 'rules.json') {
        $src = Join-Path $Source "collect\$c"
        if (Test-Path -LiteralPath $src) { Copy-QacFile $src (Join-Path $col $c) }
    }
    $upd = Join-Path $Source 'collect\update'
    if (Test-Path -LiteralPath $upd) { Copy-QacTree $upd (Join-Path $col 'update') }
    # The update knowledge, the Passwords page's word lists and the Scam safety lessons' words.
    foreach ($j in 'kb.json', 'password.json', 'lessons.json') { Copy-QacFile (Join-Path $Source "qac\shared\$j") (Join-Path $Install "qac\shared\$j") }
    Copy-QacTree (Join-Path $Source 'qac\windows') (Join-Path $Install 'qac\windows') @('bin', 'lib', 'obj')
    # The install scripts, so Settings can reach the reminder and the uninstaller can run.
    $ins = Join-Path $Install 'qac\install'
    foreach ($n in 'QacInstallCommon.ps1', 'Install-QacWindows.ps1', 'Uninstall-QacWindows.ps1') {
        Copy-QacFile (Join-Path $Source "qac\install\$n") (Join-Path $ins $n)
    }
    if ($f.InstallerExe) { Copy-QacFile $f.InstallerExe (Join-Path $Install $script:QacUninstallExeName) }
}

# --- "Need a hand?" ------------------------------------------------------------------------------
# Whoever set the app up can put "QAC helper.json" ({ "name": "...", "contact": "..." }) at the top
# of the USB stick, or in its QAC Guardian folder. It is their own file: never in the
# repository, never made or copied by the build. The installer writes a clean copy (the two texts
# only) into the install folder, where the app reads it and shows the "Need a hand?" card (the app's
# Settings can change it too). A file that is a link, 4 KB or more, not JSON, or without a text name
# and contact is skipped quietly and an older copy in the install folder removed; with no file on the
# stick at all, the installed copy stays.

# A helper text as it may be shown: control and invisible formatting characters (such as
# right-to-left overrides) and broken surrogates dropped, runs of spaces made one, trimmed, at most
# 60 characters.
function ConvertTo-QacHelperText([string]$Text) {
    $sb = New-Object Text.StringBuilder
    $space = $false
    for ($i = 0; $i -lt $Text.Length; $i++) {
        $c = $Text[$i]
        if ([char]::IsHighSurrogate($c)) {
            if ($i + 1 -lt $Text.Length -and [char]::IsLowSurrogate($Text[$i + 1])) {
                if ($space -and $sb.Length) { [void]$sb.Append(' ') }
                $space = $false
                [void]$sb.Append($c).Append($Text[$i + 1]); $i++
            }
            continue
        }
        if ($c -eq [char]0xFFFD) { continue }   # what a JSON reader puts for a broken character
        $cat = [Globalization.CharUnicodeInfo]::GetUnicodeCategory($c)
        if ($cat -eq 'Control' -or $cat -eq 'Format' -or $cat -eq 'Surrogate' -or $cat -eq 'LineSeparator' -or $cat -eq 'ParagraphSeparator' -or $cat -eq 'PrivateUse' -or $cat -eq 'OtherNotAssigned') {
            if ([char]::IsWhiteSpace($c)) { $space = $true }
            continue
        }
        if ([char]::IsWhiteSpace($c)) { $space = $true; continue }
        if ($space -and $sb.Length) { [void]$sb.Append(' ') }
        $space = $false
        [void]$sb.Append($c)
    }
    $t = $sb.ToString()
    if ($t.Length -gt 60) {
        $cut = 60
        if ([char]::IsLowSurrogate($t[$cut])) { $cut-- }
        $t = $t.Substring(0, $cut).TrimEnd()
    }
    return $t
}

# The helper from the stick, as @{ name; contact } (clean texts), or $null.
function Read-QacHelper([string]$Source) {
    foreach ($c in @((Join-Path $Source ('..\' + $script:QacHelperName)), (Join-Path $Source $script:QacHelperName))) {
        try {
            $file = New-Object IO.FileInfo ([IO.Path]::GetFullPath($c))
            if (-not $file.Exists) { continue }
            if (($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
            if ($file.Length -lt 2 -or $file.Length -ge 4096) { continue }
            $j = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($file.FullName)) -ErrorAction Stop
            if ($j -isnot [Management.Automation.PSCustomObject]) { continue }
            $n = $j.PSObject.Properties['name']
            $k = $j.PSObject.Properties['contact']
            if ($null -eq $n -or $null -eq $k -or $n.Value -isnot [string] -or $k.Value -isnot [string]) { continue }
            $name = ConvertTo-QacHelperText $n.Value
            $contact = ConvertTo-QacHelperText $k.Value
            if (-not $name -or -not $contact) { continue }
            return [ordered]@{ name = $name; contact = $contact }
        } catch { continue }
    }
    return $null
}

# Puts the helper's clean copy into the install folder. With no helper file on the stick, the one
# already installed stays (it may have been set in the app's Settings); a helper file that is not
# valid is skipped and the installed one removed. $true when copied.
function Copy-QacHelper([string]$Source, [string]$Install) {
    $dest = Join-Path $Install $script:QacHelperName
    $offered = $false
    foreach ($c in @((Join-Path $Source ('..\' + $script:QacHelperName)), (Join-Path $Source $script:QacHelperName))) {
        if (Test-QacExists ([IO.Path]::GetFullPath($c))) { $offered = $true }
    }
    if (-not $offered) { return $false }
    $h = Read-QacHelper $Source
    if (Test-QacExists $dest) { Remove-QacTree $dest }
    if ($null -eq $h) { return $false }
    $json = ConvertTo-Json -InputObject $h -Compress
    [IO.File]::WriteAllText($dest, $json, (New-Object Text.UTF8Encoding($false)))
    return $true
}

# --- Data folder -------------------------------------------------------------------------------
# C:\ProgramData\QAC Computer Guardian holds what the elevated app trusts (checks, settings,
# update.json), so only Administrators and SYSTEM may write there, and it is made so that no
# standard user could have prepared it:
#  - a junction or symbolic link in its place is removed (never followed);
#  - a folder that someone else owns is renamed aside, never used;
#  - a new folder is created in one step with its final owner (Administrators) and permissions.
# Users get only what the reminder needs: the names of the folders in checks\ and
# settings.json. The checks themselves (accounts, programs, serial number) and update.json
# are Administrators and SYSTEM only.
# (In a test, not elevated, the person running the test is the owner and keeps full control so
# the folder can be removed.)

function Get-QacSid([string]$Sid) { return (New-Object Security.Principal.SecurityIdentifier($Sid)) }

function Get-QacTrustedOwners {
    $t = @('S-1-5-32-544', 'S-1-5-18')
    if (-not (Test-QacAdmin)) { $t += [Security.Principal.WindowsIdentity]::GetCurrent().User.Value }
    return $t
}

# $true for a real folder (not a link) owned by one of the trusted owners.
function Test-QacFolderTrusted([string]$Path, [string[]]$TrustedOwners) {
    try {
        $attr = [IO.File]::GetAttributes($Path)
        if (($attr -band [IO.FileAttributes]::Directory) -eq 0) { return $false }
        if (($attr -band [IO.FileAttributes]::ReparsePoint) -ne 0) { return $false }
        $acl = (New-Object IO.DirectoryInfo($Path)).GetAccessControl([Security.AccessControl.AccessControlSections]'Owner')
        $owner = $acl.GetOwner([Security.Principal.SecurityIdentifier]).Value
        return ($TrustedOwners -contains $owner)
    } catch { return $false }
}

# Makes whatever is at $Path safe to replace: a link goes, a folder or file someone else
# prepared is renamed aside. Returns $true when something was moved or removed.
function Clear-QacUntrusted([string]$Path, [bool]$WantFolder, [string[]]$TrustedOwners) {
    if (-not (Test-QacExists $Path)) { return $false }
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    $isLink = (([IO.File]::GetAttributes($Path) -band [IO.FileAttributes]::ReparsePoint) -ne 0)
    if ($isLink) { Remove-QacLink $Path; return $true }
    $ok = $false
    if ($WantFolder) { $ok = (Test-QacFolderTrusted $Path $TrustedOwners) }
    else {
        try {
            $owner = (New-Object IO.FileInfo($Path)).GetAccessControl([Security.AccessControl.AccessControlSections]'Owner').GetOwner([Security.Principal.SecurityIdentifier]).Value
            $ok = ($TrustedOwners -contains $owner) -and ($item -is [IO.FileInfo])
        } catch { $ok = $false }
    }
    if ($ok) { return $false }
    $aside = $Path + '.rejected-' + [guid]::NewGuid().ToString('N').Substring(0, 8)
    if ($WantFolder) { [IO.Directory]::Move($Path, $aside) } else { [IO.File]::Move($Path, $aside) }
    return $true
}

# The permission lists. $Users is what ordinary users get ('none', 'list' or 'read').
function New-QacSecurity([bool]$IsDirectory, [string]$Users, [bool]$Inherit) {
    if ($IsDirectory) { $acl = New-Object Security.AccessControl.DirectorySecurity } else { $acl = New-Object Security.AccessControl.FileSecurity }
    if (Test-QacAdmin) { $acl.SetOwner((Get-QacSid 'S-1-5-32-544')) }
    $acl.SetAccessRuleProtection($true, $false)
    $allow = [Security.AccessControl.AccessControlType]::Allow
    $none = [Security.AccessControl.PropagationFlags]::None
    $full = [Security.AccessControl.FileSystemRights]::FullControl
    $both = [Security.AccessControl.InheritanceFlags]'ContainerInherit,ObjectInherit'
    $noInh = [Security.AccessControl.InheritanceFlags]::None
    foreach ($sid in 'S-1-5-32-544', 'S-1-5-18') {
        if ($IsDirectory) { $rule = New-Object Security.AccessControl.FileSystemAccessRule((Get-QacSid $sid), $full, $both, $none, $allow) }
        else { $rule = New-Object Security.AccessControl.FileSystemAccessRule((Get-QacSid $sid), $full, $allow) }
        $acl.AddAccessRule($rule)
    }
    if ($Users -eq 'list' -or $Users -eq 'listSub') {
        # 'listSub' (for checks\): the same rule also applies to the folders made inside it, so the
        # reminder can tell whether a check exists in one. Files inside stay Administrators/SYSTEM only.
        $r = [Security.AccessControl.FileSystemRights]'ListDirectory, ReadAttributes, Synchronize'
        $inh = $noInh
        if ($Users -eq 'listSub') { $inh = [Security.AccessControl.InheritanceFlags]::ContainerInherit }
        $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule((Get-QacSid 'S-1-5-32-545'), $r, $inh, $none, $allow)))
    } elseif ($Users -eq 'read') {
        $r = [Security.AccessControl.FileSystemRights]'Read, Synchronize'
        $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule((Get-QacSid 'S-1-5-32-545'), $r, $allow)))
    }
    if (-not (Test-QacAdmin)) {
        $me = [Security.Principal.WindowsIdentity]::GetCurrent().User
        if ($IsDirectory) { $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule($me, $full, $both, $none, $allow))) }
        else { $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule($me, $full, $allow))) }
    }
    return $acl
}

# $true when the permissions of a folder or file are what this installer would have set: nobody but
# Administrators, SYSTEM (and, in a test, the person running it) can change it, and Users only read.
function Test-QacAclSafe([string]$Path, [bool]$IsDirectory) {
    try {
        if ($IsDirectory) { $acl = (New-Object IO.DirectoryInfo($Path)).GetAccessControl() } else { $acl = (New-Object IO.FileInfo($Path)).GetAccessControl() }
        if (-not $acl.AreAccessRulesProtected) { return $false }
        $me = $null
        if (-not (Test-QacAdmin)) { $me = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value }
        $readOnly = [int][Security.AccessControl.FileSystemRights]'ReadData, ReadExtendedAttributes, ReadAttributes, ReadPermissions, Synchronize'
        foreach ($r in $acl.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier])) {
            if ($r.AccessControlType -ne [Security.AccessControl.AccessControlType]::Allow) { continue }
            $sid = $r.IdentityReference.Value
            if ($sid -eq 'S-1-5-32-544' -or $sid -eq 'S-1-5-18' -or ($me -and $sid -eq $me)) { continue }
            if ($sid -eq 'S-1-5-32-545' -and (([int]$r.FileSystemRights -band (-bnot $readOnly)) -eq 0)) { continue }
            return $false
        }
        return $true
    } catch { return $false }
}

# Gives a folder or file whatever it inherits from its parent, and nothing of its own: used on
# the checks that are already there when upgrading, so they get the current rules. Links are left alone.
function Reset-QacInherited([string]$Path) {
    $attr = [IO.File]::GetAttributes($Path)
    if (($attr -band [IO.FileAttributes]::ReparsePoint) -ne 0) { return }
    $isDir = (($attr -band [IO.FileAttributes]::Directory) -ne 0)
    if ($isDir) { $o = New-Object IO.DirectoryInfo($Path) } else { $o = New-Object IO.FileInfo($Path) }
    $acl = $o.GetAccessControl([Security.AccessControl.AccessControlSections]'Access')
    foreach ($r in @($acl.GetAccessRules($true, $false, [Security.Principal.SecurityIdentifier]))) { [void]$acl.RemoveAccessRuleSpecific($r) }
    $acl.SetAccessRuleProtection($false, $false)
    $o.SetAccessControl($acl)
    if ($isDir) { foreach ($c in [IO.Directory]::GetFileSystemEntries($Path)) { Reset-QacInherited $c } }
}

# Sets aside (or removes, for links) every file and folder inside that a stranger owns.
function Clear-QacChildren([string]$Path, [string[]]$TrustedOwners) {
    foreach ($c in [IO.Directory]::GetFileSystemEntries($Path)) {
        $isDir = (([IO.File]::GetAttributes($c) -band [IO.FileAttributes]::Directory) -ne 0)
        $moved = Clear-QacUntrusted $c $isDir $TrustedOwners
        $stillDir = $false
        if (-not $moved -and $isDir) { $stillDir = (([IO.File]::GetAttributes($c) -band [IO.FileAttributes]::ReparsePoint) -eq 0) }
        if ($stillDir) { Clear-QacChildren $c $TrustedOwners }
    }
}

# Makes one folder safe. A trusted folder that is already there (a real folder owned by
# Administrators or SYSTEM) gets the permissions set. Anything else at the path (a link, or a folder
# someone else made) is removed or set aside, and a new folder is created with its final owner and
# permissions in one step. Whatever is at the path afterwards is checked, and if it is not exactly
# what was made, the install stops: a folder that turned up in between is never adopted.
function Initialize-QacFolder([string]$Path, [string]$Users) {
    $trusted = Get-QacTrustedOwners
    $bad = 'The folder ' + $Path + ' could not be made safe, because something else was put there while it was being set up. Run the installer again.'
    if ((Test-QacExists $Path) -and (Test-QacFolderTrusted $Path $trusted)) {
        $acl = New-QacSecurity $true $Users $true
        (New-Object IO.DirectoryInfo($Path)).SetAccessControl($acl)
    } else {
        [void](Clear-QacUntrusted $Path $true $trusted)
        $acl = New-QacSecurity $true $Users $true
        [void][IO.Directory]::CreateDirectory($Path, $acl)
    }
    if (-not ((Test-QacFolderTrusted $Path $trusted) -and (Test-QacAclSafe $Path $true))) { throw $bad }
}

function Initialize-QacDataFolder([string]$Data, [string]$DefaultSettings) {
    $parent = [IO.Path]::GetDirectoryName($Data)
    if ($parent -and -not (Test-Path -LiteralPath $parent)) { [void][IO.Directory]::CreateDirectory($parent) }
    $trusted = Get-QacTrustedOwners
    Initialize-QacFolder $Data 'list'
    Initialize-QacFolder (Join-Path $Data 'checks') 'listSub'
    # Anything a stranger left inside an existing folder goes aside; what is there gets the current rules.
    Clear-QacChildren $Data $trusted
    $settings = Join-Path $Data 'settings.json'
    $sec = New-QacSecurity $false 'read' $false
    if (Test-QacExists $settings) {
        (New-Object IO.FileInfo($settings)).SetAccessControl($sec)
    } else {
        $fs = New-Object IO.FileStream($settings, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None, 4096, [IO.FileOptions]::None, $sec)
        try { $b = [Text.Encoding]::ASCII.GetBytes($DefaultSettings); $fs.Write($b, 0, $b.Length) } finally { $fs.Dispose() }
    }
    foreach ($n in (Join-Path $Data 'update.json')) { if (Test-QacExists $n) { Reset-QacInherited $n } }
    foreach ($c in [IO.Directory]::GetFileSystemEntries((Join-Path $Data 'checks'))) { Reset-QacInherited $c }
}

function Get-QacSettings([string]$Data) {
    $s = @{ reminder = $true; reminderEvery = 'month'; reminderDay = 1; reminderWeekday = 1 }
    $f = Join-Path $Data 'settings.json'
    if (Test-Path -LiteralPath $f) {
        try {
            $j = Get-Content -LiteralPath $f -Raw -ErrorAction Stop | ConvertFrom-Json
            if ($null -ne $j.reminder) { $s.reminder = [bool]$j.reminder }
            if ($j.reminderDay) { $s.reminderDay = [int]$j.reminderDay }
            if (@('day', 'week') -contains "$($j.reminderEvery)") { $s.reminderEvery = "$($j.reminderEvery)" }
            if ($j.reminderWeekday) { $s.reminderWeekday = [int]$j.reminderWeekday }
        } catch { }
    }
    $s.reminderDay = [Math]::Min(28, [Math]::Max(1, [int]$s.reminderDay))
    $s.reminderWeekday = [Math]::Min(7, [Math]::Max(1, [int]$s.reminderWeekday))
    return $s
}

# --- Start menu shortcut with the app's identity -------------------------------------------------

function Initialize-QacShortcutType {
    if ('QacShell.Shortcut' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace QacShell
{
    [StructLayout(LayoutKind.Sequential, Pack = 4)]
    public struct PropertyKey { public Guid fmtid; public uint pid; }

    [StructLayout(LayoutKind.Explicit, Size = 24)]
    public struct PropVariant
    {
        [FieldOffset(0)] public ushort vt;
        [FieldOffset(8)] public IntPtr p;
    }

    [ComImport, Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IPropertyStore
    {
        void GetCount(out uint c);
        void GetAt(uint i, out PropertyKey k);
        void GetValue(ref PropertyKey k, out PropVariant v);
        void SetValue(ref PropertyKey k, ref PropVariant v);
        void Commit();
    }

    public static class Shortcut
    {
        [DllImport("shell32.dll", CharSet = CharSet.Unicode, PreserveSig = false)]
        private static extern void SHGetPropertyStoreFromParsingName(string path, IntPtr bc, int flags, ref Guid riid, out IPropertyStore ps);

        private static PropertyKey AppIdKey()
        {
            PropertyKey k = new PropertyKey();
            k.fmtid = new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3");
            k.pid = 5;
            return k;
        }

        public static void SetAppId(string lnk, string id)
        {
            Guid iid = new Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99");
            IPropertyStore ps;
            SHGetPropertyStoreFromParsingName(lnk, IntPtr.Zero, 2, ref iid, out ps);
            PropVariant v = new PropVariant();
            v.vt = 31;
            v.p = Marshal.StringToCoTaskMemUni(id);
            try
            {
                PropertyKey k = AppIdKey();
                ps.SetValue(ref k, ref v);
                ps.Commit();
            }
            finally { Marshal.FreeCoTaskMem(v.p); Marshal.ReleaseComObject(ps); }
        }

        public static string GetAppId(string lnk)
        {
            Guid iid = new Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99");
            IPropertyStore ps;
            SHGetPropertyStoreFromParsingName(lnk, IntPtr.Zero, 0, ref iid, out ps);
            try
            {
                PropVariant v;
                PropertyKey k = AppIdKey();
                ps.GetValue(ref k, out v);
                if (v.vt != 31 || v.p == IntPtr.Zero) { return null; }
                return Marshal.PtrToStringUni(v.p);
            }
            finally { Marshal.ReleaseComObject(ps); }
        }
    }
}
'@
}

function New-QacShortcut {
    $p = Get-QacPaths
    Initialize-QacShortcutType
    [void][IO.Directory]::CreateDirectory($p.StartMenuDir)
    $sh = New-Object -ComObject WScript.Shell
    try {
        $l = $sh.CreateShortcut($p.Shortcut)
        $l.TargetPath = $p.Exe
        $l.WorkingDirectory = $p.Install
        $l.Description = 'Check this computer and keep it up to date'
        $l.IconLocation = (Join-Path $p.Install 'qac.ico') + ',0'
        $l.Save()
    } finally { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($sh) }
    [QacShell.Shortcut]::SetAppId($p.Shortcut, $script:QacAppId)
}

function Get-QacShortcutAppId {
    $p = Get-QacPaths
    Initialize-QacShortcutType
    return [QacShell.Shortcut]::GetAppId($p.Shortcut)
}

# --- Apps & features entry -----------------------------------------------------------------------

function Get-QacFolderKb([string]$Path) {
    $n = [long]0
    foreach ($f in (Get-ChildItem -LiteralPath $Path -Recurse -File -Force -ErrorAction SilentlyContinue)) {
        # The Windows 11 files are not part of the app's size.
        if ($f.FullName -like (Join-Path $Path 'Windows 11\*')) { continue }
        $n += $f.Length
    }
    return [int]([Math]::Ceiling($n / 1KB))
}

function Set-QacUninstallEntry {
    $p = Get-QacPaths
    [void](New-Item -Path $p.UninstallKey -Force)
    $q = '"' + $p.UninstallExe + '" --uninstall'
    $vals = @{
        DisplayName = $script:QacName
        DisplayVersion = $script:QacVersion
        Publisher = 'QAC'
        InstallLocation = $p.Install
        DisplayIcon = (Join-Path $p.Install 'qac.ico')
        UninstallString = $q
        QuietUninstallString = $q
    }
    foreach ($k in $vals.Keys) { Set-ItemProperty -LiteralPath $p.UninstallKey -Name $k -Value $vals[$k] -Type String }
    Set-ItemProperty -LiteralPath $p.UninstallKey -Name NoModify -Value 1 -Type DWord
    Set-ItemProperty -LiteralPath $p.UninstallKey -Name NoRepair -Value 1 -Type DWord
    Set-ItemProperty -LiteralPath $p.UninstallKey -Name EstimatedSize -Value (Get-QacFolderKb $p.Install) -Type DWord
}

# --- Reminder -------------------------------------------------------------------------------------

# Every day, every week on the chosen weekday (1 Monday to 7 Sunday), or every month on the chosen
# day (1 to 28), at 10:00 (the app's Settings writes the same schedule).
function Get-QacTaskXml([string]$Exe, [int]$Day, [string]$Every = 'month', [int]$Weekday = 1) {
    $Day = [Math]::Min(28, [Math]::Max(1, $Day))
    $Weekday = [Math]::Min(7, [Math]::Max(1, $Weekday))
    $e = [Security.SecurityElement]::Escape($Exe)
    $months = 'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'
    $m = ($months | ForEach-Object { "<$_ />" }) -join ''
    $schedule = "<ScheduleByMonth>`r`n        <DaysOfMonth><Day>$Day</Day></DaysOfMonth>`r`n        <Months>$m</Months>`r`n      </ScheduleByMonth>"
    if ($Every -eq 'day') { $schedule = '<ScheduleByDay><DaysInterval>1</DaysInterval></ScheduleByDay>' }
    if ($Every -eq 'week') {
        $n = @('Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday')[$Weekday - 1]
        $schedule = "<ScheduleByWeek><WeeksInterval>1</WeeksInterval><DaysOfWeek><$n /></DaysOfWeek></ScheduleByWeek>"
    }
    return @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.4" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo>
    <Description>A friendly reminder to check this computer with QAC Computer Guardian.</Description>
  </RegistrationInfo>
  <Triggers>
    <CalendarTrigger>
      <StartBoundary>2026-01-01T10:00:00</StartBoundary>
      <Enabled>true</Enabled>
      $schedule
    </CalendarTrigger>
  </Triggers>
  <Principals>
    <Principal id="Author">
      <GroupId>S-1-5-32-545</GroupId>
      <RunLevel>LeastPrivilege</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <StartWhenAvailable>true</StartWhenAvailable>
    <AllowStartOnDemand>true</AllowStartOnDemand>
    <ExecutionTimeLimit>PT1H</ExecutionTimeLimit>
    <Enabled>true</Enabled>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>$e</Command>
      <Arguments>--reminder</Arguments>
    </Exec>
  </Actions>
</Task>
"@
}

function Remove-QacReminder {
    $p = Get-QacPaths
    if (Get-ScheduledTask -TaskName $p.TaskName -ErrorAction SilentlyContinue) {
        Unregister-ScheduledTask -TaskName $p.TaskName -Confirm:$false -ErrorAction Stop
    }
}

# Turns the reminder on (how often, and on which day, at 10:00) or off. Needs administrator permission.
function Set-QacReminder([bool]$Enabled, [int]$Day = 1, [string]$Every = 'month', [int]$Weekday = 1) {
    $p = Get-QacPaths
    if (-not $Enabled) { Remove-QacReminder; return }
    $xml = Get-QacTaskXml $p.Exe $Day $Every $Weekday
    [void](Register-ScheduledTask -TaskName $p.TaskName -Xml $xml -Force -ErrorAction Stop)
}

# --- From QAC Computer Updater (before 2.0.0) ---------------------------------------------------

# The old data folder becomes the new one: only a real folder owned by Administrators or SYSTEM,
# and only when there is no trusted new one yet (one that someone else prepared is put aside
# first). Initialize-QacDataFolder then sets its permissions again.
function Move-QacOldData($p) {
    $trusted = Get-QacTrustedOwners
    if (-not (Test-QacFolderTrusted $p.OldData $trusted)) { return }
    if ((Test-QacExists $p.Data) -and -not (Test-QacFolderTrusted $p.Data $trusted)) { [void](Clear-QacUntrusted $p.Data $true $trusted) }
    if (Test-QacExists $p.Data) { return }
    [IO.Directory]::Move($p.OldData, $p.Data)
}

# The old reminder, Start menu shortcut and program folder go. The Windows 11 files and the
# helper file in the old program folder move to the new one first.
function Remove-QacOldInstall($p) {
    $failed = @()
    try {
        if (Get-ScheduledTask -TaskName $p.OldTaskName -ErrorAction SilentlyContinue) { Unregister-ScheduledTask -TaskName $p.OldTaskName -Confirm:$false -ErrorAction Stop }
    } catch { $failed += 'the old reminder' }
    try { if (Test-QacExists $p.OldShortcut) { Remove-QacTree $p.OldShortcut } } catch { $failed += 'the old Start menu shortcut' }
    try {
        if (Test-QacExists $p.OldInstall) {
            if (([IO.File]::GetAttributes($p.OldInstall) -band [IO.FileAttributes]::ReparsePoint) -ne 0) { Remove-QacLink $p.OldInstall }
            else {
                foreach ($n in 'Windows 11', $script:QacHelperName) {
                    $from = Join-Path $p.OldInstall $n
                    $to = Join-Path $p.Install $n
                    if ((Test-QacExists $from) -and -not (Test-QacExists $to)) { Move-Item -LiteralPath $from -Destination $to -ErrorAction Stop }
                }
                Remove-QacTree $p.OldInstall
            }
        }
    } catch { $failed += $p.OldInstall }
    if ($failed.Count) { throw ($failed -join ', ') }
}

# --- Install -------------------------------------------------------------------------------------

# Installs or upgrades. $Report is called with (percent, plain text). $Stick is the folder the
# installer exe was started from (the stick's QAC Guardian folder): "QAC helper.json" and the
# Windows 11 files are looked for there and one folder up; without it, beside $Source. Returns
# @{ ok; warnings; upgraded; install } and throws a plain-worded error when it cannot finish.
function Invoke-QacInstall([string]$Source, [bool]$CopyWindows11 = $false, [scriptblock]$Report = $null, [string]$Stick = '') {
    $near = $Source
    if ($Stick) { $near = $Stick }
    $p = Get-QacPaths
    function Step([int]$Pct, [string]$Text) { if ($Report) { & $Report $Pct $Text } }
    $warnings = New-Object Collections.Generic.List[string]

    Step 2 'Checking this computer'
    $problem = Test-QacSource $Source
    if ($problem) { throw $problem }
    if (-not $p.IsOverridden -and -not (Test-QacAdmin)) { throw 'The installer needs permission to change this computer. Open it again and choose Yes when Windows asks.' }
    if (Test-QacInsideFolder $Source $p.Install) { throw 'This is the copy of the program that is already installed. Open the installer from the QAC Guardian folder on the USB stick instead.' }
    if (Test-QacInsideFolder $near $p.Install) { throw 'This is the copy of the program that is already installed. Open the installer from the QAC Guardian folder on the USB stick instead.' }
    $newer = Get-QacNewerInstalled
    if ($newer) { throw (Get-QacNewerText $newer) }
    $old = [bool](Test-Path -LiteralPath $p.OldExe)
    $upgraded = [bool]((Test-Path -LiteralPath $p.Exe) -or $old)
    $same = ($upgraded -and (Compare-QacVersion (Get-QacInstalledVersion) $script:QacVersion) -eq 0)
    $running = @(Get-QacRunning $p.Install) + @(Get-QacRunning $p.OldInstall)
    if ($running.Count) { throw 'QAC Computer Guardian is open. Close it, then run the installer again.' }

    Step 10 'Setting up the folder for your checks'
    try { Move-QacOldData $p } catch { $warnings.Add('Your past checks could not be moved from ' + $p.OldData + '.') }
    try { Initialize-QacDataFolder $p.Data '{"reminder":true,"reminderDay":1}' }
    catch { throw ('The folder for your checks could not be set up safely (' + $_.Exception.Message + ').') }

    Step 20 'Copying the program'
    try { Copy-QacProgramFiles $Source $p.Install }
    catch { throw ('The program files could not be copied (' + $_.Exception.Message + '). Close any window that shows QAC Computer Guardian and try again.') }

    # "Need a hand?": optional, so a problem here never stops the install.
    try { [void](Copy-QacHelper $near $p.Install) } catch { }

    if ($old -or (Test-QacExists $p.OldInstall) -or (Test-QacExists $p.OldShortcut)) {
        Step 40 'Removing the old version'
        try { Remove-QacOldInstall $p } catch { $warnings.Add('Some of the old version could not be removed (' + $_.Exception.Message + ').') }
    }

    Step 45 'Adding it to the Start menu'
    try { New-QacShortcut } catch { $warnings.Add('The Start menu shortcut could not be added. You can still open the program from its folder.') }

    Step 55 'Adding it to Apps and features'
    try { Set-QacUninstallEntry } catch { $warnings.Add('It could not be added to the list of installed apps, so it will not show under Apps and features.') }

    Step 62 'Setting up the reminder'
    $s = Get-QacSettings $p.Data
    try { Set-QacReminder $s.reminder $s.reminderDay $s.reminderEvery $s.reminderWeekday }
    catch { $warnings.Add('The reminder could not be set up. You can turn it on later in the app''s Settings.') }

    if ($CopyWindows11 -and (Test-QacWindows10)) {
        $w = Find-QacWindows11 $near
        $dest = Join-Path $p.Install 'Windows 11'
        if (-not $w) {
            $warnings.Add('The Windows 11 files were not found on the USB stick, so they were not copied.')
        } elseif (Test-Path -LiteralPath (Join-Path $dest 'setup.exe')) {
            Step 95 'The Windows 11 files are already on this computer'
        } elseif ((Get-QacFreeBytes $p.Install) -lt ($w.Bytes + 1GB)) {
            $warnings.Add('There was not enough room on this computer for the Windows 11 files (' + (Format-QacSize $w.Bytes) + '), so they were not copied.')
        } else {
            Step 75 ('Copying the Windows 11 files (' + (Format-QacSize $w.Bytes) + '). This can take a while')
            $total = [Math]::Max(1, $w.Bytes)
            $onBytes = { param($b) $pct = 75 + [int](20 * $b / $total); Step $pct ('Copying the Windows 11 files (' + (Format-QacSize $b) + ' of ' + (Format-QacSize $total) + ')') }
            try { Copy-QacBig $w.Dir $dest $onBytes }
            catch {
                $warnings.Add('The Windows 11 files could not be copied (' + $_.Exception.Message + ').')
                Remove-QacTree $dest
            }
        }
    }

    Step 100 'Done'
    return @{ ok = $true; warnings = @($warnings); upgraded = $upgraded; reinstalled = [bool]$same; install = $p.Install }
}

# --- Uninstall -----------------------------------------------------------------------------------

# Removes everything. With $KeepChecks the past checks (checks folder and update.json) stay in
# the data folder; the program, shortcut, entry, task, settings and the window's cache go.
function Invoke-QacUninstall([bool]$KeepChecks, [scriptblock]$Report = $null) {
    $p = Get-QacPaths
    function Step([int]$Pct, [string]$Text) { if ($Report) { & $Report $Pct $Text } }
    $warnings = New-Object Collections.Generic.List[string]
    if (-not $p.IsOverridden -and -not (Test-QacAdmin)) { throw 'Removing the program needs permission to change this computer. Open the uninstaller again and choose Yes when Windows asks.' }
    $running = @(Get-QacRunning $p.Install)
    if ($running.Count) { throw 'QAC Computer Guardian is open. Close it, then run the uninstaller again.' }

    Step 10 'Removing the reminder'
    try { Remove-QacReminder } catch { $warnings.Add('The reminder could not be removed.') }
    Step 30 'Removing the Start menu shortcut'
    try { if (Test-Path -LiteralPath $p.Shortcut) { Remove-Item -LiteralPath $p.Shortcut -Force -ErrorAction Stop } } catch { $warnings.Add('The Start menu shortcut could not be removed.') }
    Step 45 'Removing it from Apps and features'
    try { if (Test-Path -LiteralPath $p.UninstallKey) { Remove-Item -LiteralPath $p.UninstallKey -Recurse -Force -ErrorAction Stop } } catch { $warnings.Add('The entry under Apps and features could not be removed.') }
    Step 60 'Removing the program'
    try { Remove-QacTree $p.Install } catch { $warnings.Add('Some of the program''s files could not be removed from ' + $p.Install + '.') }
    Step 85 'Removing its saved settings'
    try {
        if (Test-QacExists $p.Data) {
            if ((([IO.File]::GetAttributes($p.Data) -band [IO.FileAttributes]::ReparsePoint) -ne 0)) {
                Remove-QacLink $p.Data
            } elseif (-not (Test-QacFolderTrusted $p.Data (Get-QacTrustedOwners))) {
                $warnings.Add('The folder ' + $p.Data + ' is not owned by Administrators, so it was left alone.')
            } elseif ($KeepChecks) {
                foreach ($n in 'settings.json', 'lessons-progress.json') { Remove-QacTree (Join-Path $p.Data $n) }
                if (-not (Get-ChildItem -LiteralPath $p.Data -Force -ErrorAction SilentlyContinue)) { Remove-QacTree $p.Data }
            } else {
                Remove-QacTree $p.Data
            }
        }
    } catch { $warnings.Add('Some of the saved settings could not be removed from ' + $p.Data + '.') }
    Step 100 'Done'
    return @{ ok = $true; warnings = @($warnings); keptChecks = $KeepChecks }
}
