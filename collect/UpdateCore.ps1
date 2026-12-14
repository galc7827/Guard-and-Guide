# Computer Check-Up Kit: the work behind the update step on Windows. Dot-sourced by
# Update-Windows.ps1 and, while the update window is open, by its background worker.
# All settings are in $global:CheckupUpd (see Initialize-Upd); progress goes to task hashtables
# that the window reads, or to the console when there is no window.

$VendorTool = @{ Dell = 'Dell Command | Update'; HP = 'HP Image Assistant'; Lenovo = 'Lenovo Client Update' }

function Initialize-Upd([hashtable]$Settings) {
    $global:CheckupUpd = $Settings
    if (-not $global:CheckupUpd.Utf8) { $global:CheckupUpd.Utf8 = New-Object System.Text.UTF8Encoding($false) }
}

function Say([string]$Text, [string]$Color = 'Gray') {
    if (-not $global:CheckupUpd.Quiet -and -not $global:CheckupUpd.Windowed) { Write-Host $Text -ForegroundColor $Color }
}

function Format-CleanText($Value) {
    if ($null -eq $Value) { return '' }
    $s = [regex]::Replace([string]$Value, '[\x00-\x1f\x7f\u2028\u2029]', ' ').Trim()
    if ($s.Length -gt 300) { $s = $s.Substring(0, 300) }
    return $s
}

function Test-Admin {
    try {
        $p = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
        return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch { return $false }
}

# ------------------------------------------------------------------ winget --

# Where winget is. As WTS PC Care finds it (winget_deploy.ps1, Resolve-WinGet): the App Installer
# package's own folder (newest version), which works from any administrator account; then the
# usual command.
function Find-Winget {
    foreach ($all in @($true, $false)) {
        try {
            if ($all) { $pk = @(Get-AppxPackage -AllUsers -Name 'Microsoft.DesktopAppInstaller' -ErrorAction Stop) }
            else { $pk = @(Get-AppxPackage -Name 'Microsoft.DesktopAppInstaller' -ErrorAction Stop) }
            $pk = @($pk | Where-Object { $_.PackageFamilyName -eq 'Microsoft.DesktopAppInstaller_8wekyb3d8bbwe' -and "$($_.InstallLocation)" -ne '' } |
                Sort-Object @{ Expression = { try { [version]"$($_.Version)" } catch { [version]'0.0' } } } -Descending)
            foreach ($p in $pk) {
                $root = [IO.Path]::GetFullPath([string]$p.InstallLocation).TrimEnd('\')
                $exe = [IO.Path]::GetFullPath([IO.Path]::Combine($root, 'winget.exe'))
                if ($exe.StartsWith($root + '\', [StringComparison]::OrdinalIgnoreCase) -and [IO.File]::Exists($exe)) { return $exe }
            }
        } catch {}
    }
    try {
        $c = @(Get-Command 'winget.exe' -CommandType Application -ErrorAction Stop)
        if ($c.Count -gt 0 -and $c[0].Definition) { return $c[0].Definition }
    } catch {}
    $p = [IO.Path]::Combine("$env:LOCALAPPDATA", 'Microsoft\WindowsApps\winget.exe')
    if ("$env:LOCALAPPDATA" -ne '' -and [IO.File]::Exists($p)) { return $p }
    return $null
}

# Whether winget answers (WTS PC Care: Test-WinGetResponds).
function Test-WingetWorks([string]$Exe) {
    if (-not $Exe) { return $false }
    $r = Invoke-Quiet $Exe '--version' 30
    return (-not $r.timedOut -and $r.code -eq 0)
}

# WTS PC Care's winget repair (update\repair_winget.ps1): registers App Installer for this
# account or, failing that, repairs it with Microsoft's WinGet module after checking that every
# file of it is signed by Microsoft. Returns winget's path, or $null.
function Repair-Winget {
    $U = $global:CheckupUpd
    $script = [IO.Path]::Combine($U.ScriptDir, 'update\repair_winget.ps1')
    if (-not [IO.File]::Exists($script)) { return $null }
    Say '  winget is not working on this PC. Repairing it (this can take a few minutes)...'
    $ps = [IO.Path]::Combine($env:SystemRoot, 'System32\WindowsPowerShell\v1.0\powershell.exe')
    [void](Invoke-Quiet $ps ('-NoProfile -ExecutionPolicy Bypass -File "' + $script + '"') 600)
    $w = Find-Winget
    if (Test-WingetWorks $w) { Say '  winget is working again.' 'Green'; return $w }
    Say '  winget could not be repaired. Programs can still be removed; updating them needs winget.' 'Yellow'
    return $null
}

# The rows of winget's table(s), read from the right (names have spaces; ids and versions do
# not). The same reader as in Assess-Windows.ps1. Older winget versions cut long names, ids and
# versions short with an ellipsis; those rows are kept (Get-WingetUpdates finds the full id).
function Read-WingetTable([string]$Text) {
    $list = New-Object System.Collections.ArrayList
    $cut = [string][char]0x2026
    $idRe = '^[A-Za-z0-9][A-Za-z0-9_.+\-]*(\.[A-Za-z0-9_.+\-]+|' + $cut + ')$'
    $verRe = '^[A-Za-z0-9_.+\-]*\d[A-Za-z0-9_.+\-]*' + $cut + '?$'
    $inTable = $false
    foreach ($raw in ($Text -split "`n")) {
        $line = $raw.TrimEnd("`r")
        $cr = $line.LastIndexOf("`r")
        if ($cr -ge 0) { $line = $line.Substring($cr + 1) }
        if ($line -match '^-{10,}\s*$') { $inTable = $true; continue }
        if (-not $inTable) { continue }
        if ($line.Trim() -eq '') { $inTable = $false; continue }
        $t = @($line.Trim() -split '\s+')
        if ($t.Count -lt 4) { continue }
        $i = $t.Count - 1
        $avail = $t[$i]; $i--
        if ($avail -eq 'winget' -or $avail -eq 'msstore') { $avail = $t[$i]; $i-- }
        $ver = $t[$i]; $i--
        if ($i -ge 1 -and ($t[$i] -eq '<' -or $t[$i] -eq '>')) { $ver = $t[$i] + ' ' + $ver; $i-- }
        if ($i -lt 1) { continue }
        $id = $t[$i]; $i--
        if ($id -notmatch $idRe -or $avail -notmatch $verRe) { continue }
        $name = Format-CleanText (($t[0..$i]) -join ' ')
        if ($name -eq '') { continue }
        [void]$list.Add(@{ name = $name; id = (Format-CleanText $id); version = (Format-CleanText $ver); available = (Format-CleanText $avail) })
        if ($list.Count -ge 200) { break }
    }
    return ,$list
}

# Full winget ids of the installed programs winget knows ("winget export" never cuts them short).
function Get-WingetFullIds {
    $U = $global:CheckupUpd
    $f = [IO.Path]::Combine([IO.Path]::GetTempPath(), 'checkup-winget-' + [guid]::NewGuid().ToString('N') + '.json')
    try {
        [void](Invoke-Quiet $U.Winget ('export -o "' + $f + '" --source winget --accept-source-agreements --disable-interactivity') 180)
        if (-not [IO.File]::Exists($f)) { return @() }
        $j = [IO.File]::ReadAllText($f) | ConvertFrom-Json
        $ids = @()
        foreach ($s in @($j.Sources)) { foreach ($p in @($s.Packages)) { if ($p.PackageIdentifier) { $ids += [string]$p.PackageIdentifier } } }
        return $ids
    } catch {
        return @()
    } finally {
        try { [IO.File]::Delete($f) } catch {}
    }
}

function Get-WingetUpdates {
    $U = $global:CheckupUpd
    if ($U.AppUpdatesFile) {
        $rows = Read-WingetTable ([IO.File]::ReadAllText($U.AppUpdatesFile))
        return @{ ok = $true; list = @($rows) }
    }
    if (-not $U.Winget) { return @{ ok = $false; list = @() } }
    Say '  Asking winget which programs have newer versions...'
    $r = Invoke-Quiet $U.Winget 'upgrade --source winget --accept-source-agreements --disable-interactivity' 180
    if ($r.timedOut) { return @{ ok = $false; list = @() } }
    # Read-WingetTable returns its list as one object: wrapping it in @() would make a list of
    # one list, and every row would then be read as all of them at once.
    $rows = Read-WingetTable $r.out
    # A cut-short id is matched to the one full id it starts with, as WTS PC Care's
    # winget_verify.ps1 does; with no single match the program is not updated by winget.
    $cut = [string][char]0x2026
    if (@($rows | Where-Object { "$($_.id)".EndsWith($cut) }).Count -gt 0) {
        $full = @(Get-WingetFullIds)
        foreach ($x in $rows) {
            if (-not "$($x.id)".EndsWith($cut)) { continue }
            $pre = $x.id.Substring(0, $x.id.Length - 1)
            $m = @($full | Where-Object { $_.StartsWith($pre, [StringComparison]::OrdinalIgnoreCase) })
            if ($m.Count -eq 1) { $x.id = $m[0] } else { $x.id = '' }
        }
    }
    return @{ ok = $true; list = @($rows | Where-Object { $_.id -ne '' }) }
}

# A winget id as WTS PC Care accepts one (winget_deploy.ps1, Assert-PlanPackage), or $null.
function Get-SafeWingetId($Id) {
    $s = "$Id".Trim()
    if ($s -match '^[A-Za-z0-9][A-Za-z0-9._+-]{0,127}$') { return $s }
    return $null
}

# WTS PC Care's reading of winget's exit codes (winget_deploy.ps1): which mean nothing needed
# doing, which are worth one more try after the other programs, and what each failure means.
$WG_NO_CHANGE = @{
    '-1978335189' = 'Already up to date'                                    # 0x8A15002B
    '-1978335135' = 'Already installed'                                     # 0x8A150061
    '-1978334963' = 'Another version is already installed'                  # 0x8A15010D
    '-1978335153' = 'The version winget offers is not newer'                # 0x8A15004F
    '-1978334962' = 'A newer version is already installed'                  # 0x8A15010E
}
$WG_RETRY = @(-1978335226, -1978335224, -1978335173, -1978335168, -1978335163, -1978335157, -1978335125, -1978335123,
    -1978335098, -1978334975, -1978334974, -1978334973, -1978334972, -1978334969, -1978334959, 1618)
$WG_MESSAGES = @{
    '-1978335230' = 'winget did not accept the command. Update App Installer from the Microsoft Store, then try again.'
    '-1978335226' = 'Its installer could not start (it may have been blocked, or was still being scanned).'
    '-1978335224' = 'The download failed. Check the internet connection, then try again.'
    '-1978335216' = 'winget has no installer for this version of Windows, this kind of install or this language.'
    '-1978335215' = 'The download did not match the file winget expected, so it was not run.'
    '-1978335187' = 'The installer failed a security check and was not run.'
    '-1978335186' = 'The download was not the expected size, so it was not run.'
    '-1978335174' = 'A policy on this PC blocks winget from doing this.'
    '-1978335159' = 'Its Windows Installer package failed.'
    '-1978335157' = 'winget could not open its catalog. Check the internet connection.'
    '-1978335156' = 'winget could not check what this program needs.'
    '-1978335155' = 'This program is no longer in winget''s catalog.'
    '-1978335152' = 'winget could not tell which version is installed, so it did not update it.'
    '-1978335146' = 'Its maker does not allow it to be installed from an administrator window.'
    '-1978335140' = 'The download could not be unpacked.'
    '-1978335136' = 'Windows could not scan the download for malware, so it was not run.'
    '-1978335128' = 'A winget pin on this PC keeps it at its version.'
    '-1978335125' = 'Something it needs could not be downloaded.'
    '-1978335123' = 'winget''s service is busy. Try again later.'
    '-1978335115' = 'The catalog asked for a sign-in that winget could not do.'
    '-1978335107' = 'winget will not install a program for one account from an administrator window.'
    '-1978335098' = 'The download was empty.'
    '-1978335212' = 'winget could not find it on this PC.'
    '-1978334975' = 'It is open. Close it, then try again.'
    '-1978334974' = 'Another installer was running.'
    '-1978334973' = 'A file it uses is open. Close the program, then try again.'
    '-1978334972' = 'Something it needs is missing.'
    '-1978334971' = 'The drive is too full.'
    '-1978334970' = 'The PC does not have enough free memory.'
    '-1978334969' = 'There was no internet connection.'
    '-1978334968' = 'Its installer reported an error; its maker''s support can help.'
    '-1978334966' = 'Windows needs a restart first. Restart, then try again.'
    '-1978334965' = 'Its installer restarted Windows, or asked to, before it finished. Check it after the restart.'
    '-1978334964' = 'Its installer was cancelled.'
    '-1978334961' = 'A policy on this PC blocks its installer.'
    '-1978334960' = 'Something it needs could not be installed.'
    '-1978334959' = 'Another program is using it. Close it, then try again.'
    '-1978334957' = 'Its installer does not support this version of Windows.'
    '-1978334956' = 'Its installer cannot update the installed version. Remove it, then install the new version.'
    '1618' = 'Another installer was running.'
    '1602' = 'Its uninstaller was cancelled.'
    '1603' = 'Its Windows Installer package failed.'
}

# What an exit code means: @{ kind = ok | restart | nochange | retry | fail; message }.
function Get-ExitMeaning($Code) {
    if ($null -eq $Code) { return @{ kind = 'fail'; message = 'It could not run.' } }
    $c = [int]$Code
    if ($c -eq 0) { return @{ kind = 'ok'; message = '' } }
    if ($c -eq 3010 -or $c -eq 1641 -or $c -eq -1978334967) { return @{ kind = 'restart'; message = '' } }   # 0x8A150109
    if ($WG_NO_CHANGE.ContainsKey("$c")) { return @{ kind = 'nochange'; message = $WG_NO_CHANGE["$c"] } }
    $m = $WG_MESSAGES["$c"]
    if (-not $m) { $m = ('It did not finish (code 0x{0:X8}).' -f $c) }
    if ($WG_RETRY -contains $c) { return @{ kind = 'retry'; message = $m } }
    return @{ kind = 'fail'; message = $m }
}

# ------------------------------------------------------- installed programs --

# The uninstall lists: the PC's (64- and 32-bit) and each signed-in account's.
function Get-UninstallRoots {
    $roots = @(
        @{ path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'; scope = 'machine'; sid = $null },
        @{ path = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall'; scope = 'machine'; sid = $null })
    $seen = @{}
    try {
        foreach ($k in @(Get-ChildItem -Path 'Registry::HKEY_USERS' -ErrorAction Stop)) {
            if ($k.PSChildName -match '^S-1-(5-21|12-1)-[\d-]+$') {
                $roots += @{ path = ('Registry::HKEY_USERS\' + $k.PSChildName + '\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'); scope = 'user'; sid = $k.PSChildName }
                $seen[$k.PSChildName] = $true
            }
        }
    } catch {}
    $me = $global:CheckupUpd.MySid
    if ($me -and -not $seen.ContainsKey($me)) { $roots += @{ path = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'; scope = 'user'; sid = $me } }
    return $roots
}

# Whether a registry path is one of the uninstall entries this step reads.
function Test-UninstallKey([string]$Key) {
    return ($Key -match '^HKLM:\\SOFTWARE\\(WOW6432Node\\)?Microsoft\\Windows\\CurrentVersion\\Uninstall\\[^\\]+$' -or
        $Key -match '^Registry::HKEY_USERS\\S-1-(5-21|12-1)-[\d-]+\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\[^\\]+$' -or
        $Key -match '^HKCU:\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\[^\\]+$')
}

function Get-AccountName([string]$Sid) {
    if (-not $Sid) { return '' }
    try {
        $n = (New-Object Security.Principal.SecurityIdentifier($Sid)).Translate([Security.Principal.NTAccount]).Value
        return ($n -replace '^.*\\', '')
    } catch { return 'another account' }
}

# The accounts signed in to this PC (each has a desktop, explorer.exe), by SID.
function Get-SignedInSids {
    $h = @{}
    try {
        foreach ($p in @(Get-CimInstance -ClassName Win32_Process -Filter "Name='explorer.exe'" -ErrorAction Stop)) {
            $o = Invoke-CimMethod -InputObject $p -MethodName GetOwnerSid -ErrorAction SilentlyContinue
            if ($o -and $o.Sid) { $h["$($o.Sid)"] = $true }
        }
    } catch {}
    return $h
}

# Programs Windows and other programs rely on: they cannot be removed here.
$KeepNames = '^(Microsoft Edge|Microsoft Edge WebView2 Runtime|Microsoft Edge Update|Microsoft Update Health Tools|Windows Driver Package - .*)$'
# Drivers and runtimes: they can be removed, with a warning.
$NeededNames = '(?i)(Visual C\+\+ .*Redistributable|^Microsoft \.NET|^Microsoft Windows Desktop Runtime|^Microsoft ASP\.NET Core|DirectX|Visual Studio .*Runtime|Driver|Chipset|Realtek|^Intel|NVIDIA|^AMD |Synaptics|^ELAN|Bluetooth|Thunderbolt|Management Engine|Serial IO|Rapid Storage|Precision Touchpad)'

function Get-InstalledPrograms {
    $U = $global:CheckupUpd
    $list = @()
    if ($U.AppsFile) {
        # PowerShell 5.1 passes a parsed JSON array on as one object; a variable unrolls it.
        $parsed = (Get-Content -LiteralPath $U.AppsFile -Raw -Encoding UTF8) | ConvertFrom-Json
        foreach ($a in $parsed) {
            $test = @{ UninstallString = "$($a.uninstall)"; QuietUninstallString = "$($a.quiet)"; WindowsInstaller = $(if ($a.msi) { 1 } else { 0 }); Inno = $false
                KeyName = $(if ($a.msi) { "$($a.msi)" } elseif ($a.keyName) { "$($a.keyName)" } else { 'test' }); InstallLocation = ''; DisplayIcon = ''; DisplayVersion = "$($a.version)" }
            $sid = $null
            if ($a.account) { $sid = 'S-1-5-21-0-0-0-1001' }
            $list += @{ name = "$($a.name)"; version = "$($a.version)"; publisher = "$($a.publisher)"; scope = $(if ($a.scope) { "$($a.scope)" } else { 'machine' })
                sid = $sid; owner = "$($a.account)"; key = $null; test = $test; canRemove = ("$($a.uninstall)$($a.quiet)$($a.msi)" -ne '') }
        }
        return $list
    }
    $seen = @{}
    foreach ($root in @(Get-UninstallRoots)) {
        if (-not (Test-Path -LiteralPath $root.path -ErrorAction SilentlyContinue)) { continue }
        foreach ($key in @(Get-ChildItem -LiteralPath $root.path -ErrorAction SilentlyContinue)) {
            $p = Get-ItemProperty -LiteralPath $key.PSPath -ErrorAction SilentlyContinue
            if (-not $p) { continue }
            $name = Format-CleanText $p.DisplayName
            if ($name -eq '') { continue }
            if ($p.SystemComponent -eq 1 -or $p.ParentKeyName) { continue }
            if ("$($p.ReleaseType)" -match 'Update|Hotfix') { continue }
            $k = ($name + '|' + $root.sid).ToLower()
            if ($seen.ContainsKey($k)) { continue }
            $seen[$k] = $true
            $canRemove = ("$($p.UninstallString)$($p.QuietUninstallString)".Trim() -ne '' -and $p.NoRemove -ne 1)
            $list += @{ name = $name; version = (Format-CleanText $p.DisplayVersion); publisher = (Format-CleanText $p.Publisher); scope = $root.scope
                sid = $root.sid; owner = $(if ($root.sid) { Get-AccountName $root.sid } else { '' }); key = ($root.path + '\' + $key.PSChildName); test = $null; canRemove = $canRemove }
        }
    }
    return @($list | Sort-Object { $_.name })
}

# Runs a program with no window and returns @{ code; out; timedOut }. Like WTS PC Care, its
# output is read for at most 10 seconds after it ends: a helper it leaves running (an app an
# installer starts, a copy of an uninstaller) can hold the output open for ever.
function Invoke-Quiet([string]$Exe, [string]$Arguments, [int]$TimeoutSec) {
    $r = @{ code = $null; out = ''; timedOut = $false }
    $p = $null
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $Exe
        $psi.Arguments = $Arguments
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.RedirectStandardInput = $true
        $psi.CreateNoWindow = $true
        $psi.StandardOutputEncoding = [Text.Encoding]::UTF8
        $p = [System.Diagnostics.Process]::Start($psi)
        $p.StandardInput.Close()
        $o = $p.StandardOutput.ReadToEndAsync()
        $e = $p.StandardError.ReadToEndAsync()
        if (-not $p.WaitForExit($TimeoutSec * 1000)) {
            try { $p.Kill() } catch {}
            $r.timedOut = $true
            return $r
        }
        $r.code = $p.ExitCode
        $out = ''
        if ($o.Wait(10000)) { $out = $o.Result }
        if ($e.Wait(2000)) { $out += "`n" + $e.Result }
        $r.out = $out
    } catch {
        $r.out = $_.Exception.Message
    } finally {
        if ($p) { try { $p.Dispose() } catch {} }
    }
    return $r
}

# ----------------------------------------------------------- program review --

# Program icons recorded by the BEFORE check-up (PNG data URIs), by lower-case name.
function Get-SavedIcons {
    $out = @{}
    $U = $global:CheckupUpd
    if (-not $U.Visit) { return $out }
    $file = [IO.Path]::Combine($U.Visit, 'before.json')
    if (-not [IO.File]::Exists($file)) { return $out }
    try {
        Add-Type -AssemblyName System.Web.Extensions
        $ser = New-Object System.Web.Script.Serialization.JavaScriptSerializer
        $ser.MaxJsonLength = [int]::MaxValue
        $doc = $ser.DeserializeObject([IO.File]::ReadAllText($file, $U.Utf8))
        foreach ($a in @($doc['software']['apps'])) {
            $icon = "$($a['icon'])"
            if ($icon -match '^data:image/png;base64,[A-Za-z0-9+/]+={0,2}$' -and $icon.Length -lt 40000) { $out[("$($a['name'])").ToLower()] = $icon }
        }
    } catch {}
    return $out
}

# "1.10.2" against "1.9": numbers compared part by part, like the report's engine.
function Compare-Version([string]$A, [string]$B) {
    $pa = @([regex]::Matches($A, '\d+') | ForEach-Object { [long]$_.Value })
    $pb = @([regex]::Matches($B, '\d+') | ForEach-Object { [long]$_.Value })
    $n = [Math]::Max($pa.Count, $pb.Count)
    for ($i = 0; $i -lt $n; $i++) {
        $x = 0; $y = 0
        if ($i -lt $pa.Count) { $x = $pa[$i] }
        if ($i -lt $pb.Count) { $y = $pb[$i] }
        if ($x -ne $y) { if ($x -lt $y) { return -1 } else { return 1 } }
    }
    return 0
}

# The programs the report would question, by the same rules (collect/rules.json comes from
# app/kb.js): lower-case name -> @{ kind = pup|remote|old|flag|unknown; verdict = remove|ask|update; why }.
function Get-ProgramReview($Apps) {
    $out = @{}
    $file = [IO.Path]::Combine($global:CheckupUpd.ScriptDir, 'rules.json')
    if (-not [IO.File]::Exists($file)) { return $out }
    $rules = [IO.File]::ReadAllText($file, $global:CheckupUpd.Utf8) | ConvertFrom-Json
    $push = {
        param($app, $kind, $verdict, $why)
        $k = $app.name.ToLower()
        if (-not $out.ContainsKey($k)) { $out[$k] = @{ kind = $kind; verdict = $verdict; why = $why } }
    }
    foreach ($d in $rules.pups) {
        foreach ($a in $Apps) { if ($a.name -match $d.re) { & $push $a 'pup' 'remove' 'Slows the computer down, shows ads or pushes paid upgrades.'; break } }
    }
    foreach ($d in $rules.remoteTools) {
        foreach ($a in $Apps) { if ($a.name -match $d.re) { & $push $a 'remote' 'ask' 'Lets someone control the computer from far away. Scammers use these.'; break } }
    }
    foreach ($d in $rules.oldSoftware) {
        if ($d.platform -and $d.platform -ne 'windows') { continue }
        foreach ($a in $Apps) {
            if ($a.name -match $d.re -and (-not $d.minVersion -or ($a.version -and (Compare-Version $a.version $d.minVersion) -lt 0))) {
                & $push $a 'old' $(if ($d.update) { 'update' } else { 'remove' }) (ConvertTo-Sentence $d.why)
                break
            }
        }
    }
    foreach ($a in $Apps) {
        $hit = $null
        foreach ($f in $rules.appFlags) { if ($a.name -match $f.re) { $hit = $f; break } }
        if ($hit) { & $push $a 'flag' $hit.verdict (ConvertTo-Sentence $hit.why) }
        elseif ("$($a.publisher)".Trim() -eq '' -and $a.name -notmatch '^microsoft\b') { & $push $a 'unknown' 'ask' 'No maker is listed, so it is not clear where it came from.' }
    }
    return $out
}

function ConvertTo-Sentence([string]$Text) {
    $t = "$Text".Trim()
    if ($t -eq '') { return '' }
    $t = $t.Substring(0, 1).ToUpper() + $t.Substring(1)
    if ($t -notmatch '[.!?]$') { $t += '.' }
    return $t
}

# ------------------------------------------------------------- this computer

function Get-Windows11Source {
    $dir = [IO.Path]::Combine($global:CheckupUpd.KitRoot, 'Windows 11')
    if (-not [IO.Directory]::Exists($dir)) { return $null }
    # The ISO's files, unzipped into the folder (or one folder down), are used first.
    $cands = @($dir) + @(Get-ChildItem -LiteralPath $dir -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
    foreach ($c in $cands) {
        if ([IO.File]::Exists([IO.Path]::Combine($c, 'setup.exe')) -and [IO.Directory]::Exists([IO.Path]::Combine($c, 'sources'))) {
            return @{ kind = 'folder'; path = $c; label = [IO.Path]::GetFileName($c) }
        }
    }
    $iso = @(Get-ChildItem -LiteralPath $dir -Filter '*.iso' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
    if ($iso.Count -gt 0) { return @{ kind = 'iso'; path = $iso[0].FullName; label = $iso[0].Name } }
    return $null
}

if (-not ('CheckupKit.Cpu' -as [type])) {
    try {
        Add-Type -Namespace CheckupKit -Name Cpu -MemberDefinition '[DllImport("kernel32.dll")] public static extern bool IsProcessorFeaturePresent(uint feature);'
    } catch {}
}

function Get-Facts {
    $f = @{}
    $os = [Environment]::OSVersion.Version
    $f.build = $os.Build
    $f.windows10 = ($os.Major -eq 10 -and $os.Build -lt 22000)
    if ($global:CheckupUpd.PretendWindows10) { $f.windows10 = $true }
    $f.is64 = [Environment]::Is64BitOperatingSystem
    $f.osName = 'Windows'
    try {
        $cap = "$((Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop).Caption)" -replace '^Microsoft\s+', ''
        if ($f.windows10) { $cap = $cap -replace 'Windows 11', 'Windows 10' }
        $dv = "$((Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction Stop).DisplayVersion)"
        $f.osName = (Format-CleanText ($cap + ' ' + $dv))
    } catch {}
    # Windows 11 24H2 and later need SSE4.2 and POPCNT; every processor with AVX has both.
    $f.sse42 = $true
    try { $f.sse42 = [CheckupKit.Cpu]::IsProcessorFeaturePresent(38) -or [CheckupKit.Cpu]::IsProcessorFeaturePresent(39) -or [CheckupKit.Cpu]::IsProcessorFeaturePresent(40) } catch {}
    $f.freeGB = $null
    try { $f.freeGB = [Math]::Round((New-Object IO.DriveInfo($env:SystemDrive)).AvailableFreeSpace / 1GB, 1) } catch {}
    $f.office = $false
    foreach ($root in @($env:CommonProgramFiles, ${env:CommonProgramFiles(x86)}, $env:CommonProgramW6432)) {
        if ($root -and [IO.File]::Exists([IO.Path]::Combine($root, 'Microsoft Shared\ClickToRun\OfficeC2RClient.exe'))) { $f.office = $true }
    }
    $f.vendor = $null
    $f.model = ''
    # Who made the PC, to say why its drivers and BIOS are not updated by a maker's tool here:
    # blank when Windows does not say (often a home-built PC); virtual for a virtual machine.
    $f.maker = ''
    $f.virtual = $false
    try {
        $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
        $m = "$($cs.Manufacturer)"
        if ($global:CheckupUpd.PretendMaker) { $m = $global:CheckupUpd.PretendMaker }
        if ($m -match 'dell') { $f.vendor = 'Dell' } elseif ($m -match '^hp|hewlett') { $f.vendor = 'HP' } elseif ($m -match 'lenovo') { $f.vendor = 'Lenovo' }
        $model = "$($cs.Model)"
        if ($f.vendor -eq 'Lenovo') { try { $model = "$((Get-CimInstance -ClassName Win32_ComputerSystemProduct -ErrorAction Stop).Version)" } catch {} }
        $mk = $m -replace '(?i)\s*(inc\.?|corporation|corp\.?|ltd\.?|company)\s*$', '' -replace '(?i)^hewlett-packard$', 'HP'
        $f.virtual = ("$m $($cs.Model)" -match '(?i)vmware|virtualbox|innotek|qemu|\bkvm\b|\bxen\b|parallels|virtual machine')
        $known = @(@('^asus', 'ASUS'), @('^acer', 'Acer'), @('^micro-star|^msi\b', 'MSI'), @('^microsoft', 'Microsoft'), @('^samsung', 'Samsung'),
            @('^gigabyte', 'Gigabyte'), @('^toshiba', 'Toshiba'), @('^dynabook', 'Dynabook'), @('^lg electronics', 'LG'), @('^huawei', 'Huawei'),
            @('^fujitsu', 'Fujitsu'), @('^razer', 'Razer'), @('^medion', 'Medion'), @('^panasonic', 'Panasonic'), @('^sony', 'Sony'))
        if (-not $f.vendor) { foreach ($k in $known) { if ($m -match ('(?i)' + $k[0])) { $f.maker = $k[1]; break } } }
        if (-not $f.vendor -and -not $f.maker -and $mk -and $mk -notmatch '^(?i)(system manufacturer|to be filled.*|default string|oem|o\.e\.m\.|none|n/a)$') { $f.maker = Format-CleanText $mk }
        $show = $mk
        if (-not $f.vendor) { $show = $f.maker }
        if ($model -and $model -notmatch '^(?i)(system product name|to be filled.*|default string)$') {
            if (-not $show -or $model -match ('^(?i)' + [regex]::Escape($show))) { $f.model = Format-CleanText $model } else { $f.model = Format-CleanText ($show + ' ' + $model) }
        }
    } catch {}
    $f.win11 = Get-Windows11Source
    $f.win11Block = $null
    if ($f.windows10) {
        if (-not $f.is64) { $f.win11Block = 'Windows 11 needs 64-bit Windows; this PC runs 32-bit Windows 10.' }
        elseif (-not $f.sse42) { $f.win11Block = 'This processor is too old for Windows 11 (it lacks SSE4.2 and POPCNT).' }
        elseif ($null -ne $f.freeGB -and $f.freeGB -lt 30) { $f.win11Block = ('Setup needs about 30 GB free on drive C:. There is {0} GB.' -f $f.freeGB) }
        elseif (-not $f.win11) { $f.win11Block = 'Put the Windows 11 files (the ISO, or its files unzipped) in the "Windows 11" folder on the stick.' }
    }
    return $f
}

# ---------------------------------------------------------------- the plan --

function Get-Choices($Apps, $Updates, $Review) {
    $U = $global:CheckupUpd
    $rows = New-Object System.Collections.ArrayList
    $byName = @{}
    foreach ($a in $Apps) {
        $k = $a.name.ToLower()
        $rv = $null
        if ($Review.ContainsKey($k)) { $rv = $Review[$k] }
        $r = @{ name = $a.name; id = $null; version = $a.version; available = ''; scope = $a.scope; sid = $a.sid; owner = $a.owner; key = $a.key; test = $a.test
            canUpdate = $false; canRemove = [bool]$a.canRemove; canAct = $true; lock = ''
            kind = $(if ($rv) { $rv.kind } else { $null }); verdict = $(if ($rv) { $rv.verdict } else { $null }); why = $(if ($rv) { $rv.why } else { '' })
            action = 'keep'; suggested = [bool]$rv }
        # lock: why it cannot be changed here.
        if (-not $r.canRemove) { $r.lock = 'It has no uninstaller.' }
        # Edge and WebView2 by name, and by their uninstall entries' names in any language.
        if ($a.name -match $KeepNames -or "$($a.key)" -match '\\(Microsoft Edge|Microsoft EdgeWebView|Microsoft Edge Update)$' -or ($a.test -and "$($a.test.KeyName)" -match '^(Microsoft Edge|Microsoft EdgeWebView|Microsoft Edge Update)$')) { $r.canRemove = $false; $r.lock = 'Windows and other programs need it.' }
        elseif (-not $rv -and $a.name -match $NeededNames) { $r.kind = 'needed'; $r.why = 'Windows, devices or other programs may need it. Remove it only if you are sure.' }
        # A program installed for one account is changed as that account, without administrator
        # rights, so that account must be signed in. That includes the account running this step,
        # which may be an administrator who only approved the prompt.
        $psid = $a.sid
        if (-not $psid -and $a.scope -eq 'user') { $psid = $U.MySid }
        if ($a.scope -eq 'user' -and -not ($psid -and $U.SignedIn -and $U.SignedIn.ContainsKey($psid))) {
            $r.canAct = $false
            $r.canRemove = $false
            $who = $a.owner
            if (-not $who) { $who = Get-AccountName $psid }
            if (-not $who) { $who = 'another account' }
            $r.lock = 'Installed for ' + $who + ' only: sign in as ' + $who + ' to change it.'
        }
        if ($r.canRemove -and $rv -and $rv.verdict -eq 'remove') { $r.action = 'remove' }
        [void]$rows.Add($r)
        if (-not $byName.ContainsKey($k)) { $byName[$k] = $r }
    }
    foreach ($w in $Updates) {
        $n = $w.name.ToLower().TrimEnd([char]0x2026).TrimEnd('.')
        $r = $null
        if ($byName.ContainsKey($n)) { $r = $byName[$n] }
        if (-not $r) {
            # winget's name may be shorter ("Zoom Workplace" for "Zoom Workplace (64-bit)"), but
            # only up to a word break ("Git" is not "GitHub Desktop"), and only for the one program
            # with that version: its winget id is also used to remove it, so it must never be
            # another program ("Microsoft Teams" is not "Microsoft Teams Meeting Add-in").
            $cands = @($rows | Where-Object { $_.canAct -ne $false -and $_.name.Length -gt $n.Length -and $_.name.ToLower().StartsWith($n) -and $_.name.Substring($n.Length, 1) -notmatch '[A-Za-z0-9]' })
            $same = @($cands | Where-Object { $_.version -and $_.version -eq $w.version })
            if ($same.Count -eq 1) { $r = $same[0] }
        }
        if (-not $r) {
            $r = @{ name = $w.name; id = $null; version = $w.version; available = ''; scope = 'machine'; sid = $null; owner = ''; key = $null; test = $null
                canUpdate = $false; canRemove = $false; canAct = $true; lock = ''; kind = $null; verdict = $null; why = ''; action = 'keep'; suggested = $false }
            [void]$rows.Add($r)
        }
        if (-not $r.canAct) { continue }
        $r.id = $w.id
        $r.available = $w.available
        if ($w.version -and -not $r.version) { $r.version = $w.version }
        $r.canUpdate = [bool](Get-SafeWingetId $w.id)
        $r.suggested = $true
        if ($r.canUpdate -and $r.action -ne 'remove') { $r.action = 'update' }
    }
    foreach ($r in $rows) {
        if ($r.verdict -eq 'update' -and -not $r.canUpdate) { $r.why = $r.why + ' Update it from the maker''s website.' }
    }
    $rank = { param($r) if ($r.action -eq 'remove') { 0 } elseif ($r.verdict -eq 'ask' -or $r.verdict -eq 'update') { 1 } elseif ($r.canUpdate) { 2 } else { 3 } }
    $sorted = @($rows | Sort-Object @{ Expression = { & $rank $_ } }, @{ Expression = { $_.name } })
    return ,$sorted
}

# Who a program's installer or uninstaller runs as: a program installed for one account runs
# as that account, without administrator rights (a one-off scheduled task on its desktop), so
# files that account can change never run with administrator rights.
function Get-RunAs($P) {
    $U = $global:CheckupUpd
    $r = @{ asUser = $false; sid = $null; label = '' }
    if ($P.scope -ne 'user') { return $r }
    $sid = $P.sid
    if (-not $sid) { $sid = $U.MySid }
    if ($sid -and $U.SignedIn -and $U.SignedIn.ContainsKey($sid)) {
        $r.asUser = $true
        $r.sid = $sid
        $r.label = ' (as ' + (Get-AccountName $sid) + ', without administrator rights)'
    }
    return $r
}

# Runs a program as a signed-in account without administrator rights (a one-off scheduled
# task, removed afterwards). It shows on that account's desktop, so an uninstaller that asks
# questions can be answered. Returns its exit code, or $null if it could not run.
# Removes the one-off tasks a stopped earlier run may have left (Invoke-AsUser removes its own).
function Remove-StaleTasks {
    try {
        foreach ($t in @(Get-ScheduledTask -TaskName 'Computer Check-Up Kit *' -ErrorAction Stop)) {
            if ($t.TaskName -match '^Computer Check-Up Kit [0-9a-f]{32}$') { Unregister-ScheduledTask -TaskName $t.TaskName -TaskPath $t.TaskPath -Confirm:$false -ErrorAction SilentlyContinue }
        }
    } catch {}
}
function Invoke-AsUser([string]$Exe, [string]$Arguments, [int]$TimeoutSec, [string]$Sid) {
    $name = 'Computer Check-Up Kit ' + [guid]::NewGuid().ToString('N')
    try {
        $user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
        if ($Sid) { $user = (New-Object Security.Principal.SecurityIdentifier($Sid)).Translate([Security.Principal.NTAccount]).Value }
        if ($Arguments) { $action = New-ScheduledTaskAction -Execute $Exe -Argument $Arguments } else { $action = New-ScheduledTaskAction -Execute $Exe }
        $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
        $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Seconds $TimeoutSec)
        [void](Register-ScheduledTask -TaskName $name -Action $action -Principal $principal -Settings $settings -ErrorAction Stop)
        $t0 = Get-Date
        Start-ScheduledTask -TaskName $name -ErrorAction Stop
        $deadline = $t0.AddSeconds($TimeoutSec + 60)
        while ((Get-Date) -lt $deadline) {
            Start-Sleep -Seconds 2
            $info = Get-ScheduledTaskInfo -TaskName $name -ErrorAction Stop
            $state = (Get-ScheduledTask -TaskName $name -ErrorAction Stop).State
            # 267009: still running; 267011: not run yet.
            if ("$state" -ne 'Running' -and $info.LastRunTime -ge $t0.AddSeconds(-5) -and $info.LastTaskResult -ne 267009 -and $info.LastTaskResult -ne 267011) {
                return (ConvertTo-Signed $info.LastTaskResult)
            }
        }
        return $null
    } catch {
        return $null
    } finally {
        try { Unregister-ScheduledTask -TaskName $name -Confirm:$false -ErrorAction SilentlyContinue } catch {}
    }
}

# winget for a program installed for one account: that account's own winget command.
function Get-UserWinget([string]$Sid) {
    $U = $global:CheckupUpd
    try {
        $pf = (Get-ItemProperty -LiteralPath ('HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\' + $Sid) -ErrorAction Stop).ProfileImagePath
        $w = [IO.Path]::Combine([Environment]::ExpandEnvironmentVariables("$pf"), 'AppData\Local\Microsoft\WindowsApps\winget.exe')
        if ([IO.File]::Exists($w)) { return $w }
    } catch {}
    return $U.Winget
}

# Runs winget with no window, as the account a program belongs to. Returns @{ code; timedOut }.
function Invoke-Winget([string]$Arguments, $RunAs, [int]$TimeoutSec) {
    $U = $global:CheckupUpd
    if ($RunAs.asUser) {
        return @{ code = (Invoke-AsUser (Get-UserWinget $RunAs.sid) $Arguments $TimeoutSec $RunAs.sid); timedOut = $false }
    }
    $r = Invoke-Quiet $U.Winget $Arguments $TimeoutSec
    return @{ code = (ConvertTo-Signed $r.code); timedOut = $r.timedOut }
}

# Splits a command line from the registry into the program and its arguments.
function Split-CommandLine([string]$Text, [bool]$Expand) {
    $t = "$Text".Trim()
    if ($t -eq '') { return $null }
    if ($t.StartsWith('"')) {
        $end = $t.IndexOf('"', 1)
        if ($end -lt 2) { return $null }
        $exe = $t.Substring(1, $end - 1)
        $rest = $t.Substring($end + 1).Trim()
    } else {
        $m = [regex]::Match($t, '(?i)^(.+?\.exe)(\s+(.*))?$')
        # Not a path when it holds quotes or other characters no file name can have.
        if ($m.Success -and $m.Groups[1].Value.IndexOfAny([IO.Path]::GetInvalidPathChars()) -lt 0) { $exe = $m.Groups[1].Value; $rest = $m.Groups[3].Value.Trim() }
        else {
            $sp = $t.IndexOf(' ')
            if ($sp -lt 0) { $exe = $t; $rest = '' } else { $exe = $t.Substring(0, $sp); $rest = $t.Substring($sp + 1).Trim() }
        }
    }
    if ($Expand) { $exe = [Environment]::ExpandEnvironmentVariables($exe) }
    if ($exe -notmatch '[\\/%]') {
        # MsiExec.exe, RunDll32.exe and the like live in System32.
        $f = $exe
        if ($f -notmatch '(?i)\.exe$') { $f += '.exe' }
        try {
            $sys = [IO.Path]::Combine($env:SystemRoot, 'System32\' + $f)
            if ([IO.File]::Exists($sys)) { $exe = $sys }
        } catch {}
    }
    return @{ exe = $exe; args = $rest }
}

# Whether an uninstaller is an NSIS one (silent with /S).
function Test-NsisFile([string]$Path) {
    try {
        $fi = New-Object IO.FileInfo($Path)
        if (-not $fi.Exists -or $fi.Length -gt 50MB) { return $false }
        $fs = [IO.File]::OpenRead($Path)
        try {
            $buf = New-Object byte[] ([Math]::Min(1048576, [int]$fi.Length))
            $n = $fs.Read($buf, 0, $buf.Length)
            return ([Text.Encoding]::ASCII.GetString($buf, 0, $n).IndexOf('Nullsoft') -ge 0)
        } finally { $fs.Dispose() }
    } catch { return $false }
}

# How a program is removed without winget, from its own uninstall entry: kind msi (msiexec /x,
# silent), quiet (its QuietUninstallString), inno, nsis or chromium (its uninstaller with that
# maker's silent switch), open (its uninstaller, on screen) or none.
function Get-Remover($E, [bool]$Expand) {
    $u = "$($E.UninstallString)".Trim()
    $q = "$($E.QuietUninstallString)".Trim()
    $guid = $null
    if ("$($E.KeyName)" -match '^\{[0-9A-Fa-f-]{36}\}$' -and ($E.WindowsInstaller -eq 1 -or $u -match '(?i)msiexec')) { $guid = $E.KeyName }
    elseif ($u -match '(?i)msiexec(\.exe)?"?\s.*?/[IX]\s*(\{[0-9A-Fa-f-]{36}\})') { $guid = $Matches[2] }
    if ($guid) {
        $msi = [IO.Path]::Combine($env:SystemRoot, 'System32\msiexec.exe')
        return @{ kind = 'msi'; exe = $msi; args = ('/x ' + $guid + ' /qn /norestart'); text = ('msiexec.exe /x ' + $guid + ' /qn /norestart') }
    }
    # A program winget installed as a "portable" one: its uninstall entry is a winget command.
    # The kit builds the quiet command itself from the entry's id.
    if ($u -match '(?i)^"?winget(\.exe)?"?\s+uninstall\s+--product-code\s+"?([A-Za-z0-9][A-Za-z0-9._+-]{0,200})"?\s*$') {
        $wg = 'winget.exe'
        if ($Expand -and $global:CheckupUpd.Winget -and $global:CheckupUpd.Winget -match '\\') { $wg = $global:CheckupUpd.Winget }
        $a = 'uninstall --product-code "' + $Matches[2] + '" --silent --disable-interactivity --accept-source-agreements'
        return @{ kind = 'winget'; exe = $wg; args = $a; text = ('winget ' + $a) }
    }
    $c = Split-CommandLine $u $Expand
    # Inno Setup: its own quiet command is usually /SILENT, which can still stop on a message
    # box that nobody sees; these flags never do.
    if ($c -and ([IO.Path]::GetFileName($c.exe) -match '(?i)^unins\d{3}\.exe$' -or $E.Inno)) {
        $a = (($c.args + ' /VERYSILENT /SUPPRESSMSGBOXES /NORESTART').Trim())
        return @{ kind = 'inno'; exe = $c.exe; args = $a; text = (([IO.Path]::GetFileName($c.exe) + ' ' + $a).Trim()) }
    }
    if ($q) {
        $cq = Split-CommandLine $q $Expand
        if ($cq) { return @{ kind = 'quiet'; exe = $cq.exe; args = $cq.args; text = (([IO.Path]::GetFileName($cq.exe) + ' ' + $cq.args).Trim()) } }
    }
    if (-not $c) { return @{ kind = 'none'; text = '' } }
    $file = [IO.Path]::GetFileName($c.exe)
    $kind = 'open'
    $add = ''
    if ($file -ieq 'setup.exe' -and $c.args -match '(?i)--uninstall') { $kind = 'chromium'; $add = '--force-uninstall' }
    elseif (Test-NsisFile $c.exe) { $kind = 'nsis'; $add = '/S' }
    $a = (($c.args + ' ' + $add).Trim())
    return @{ kind = $kind; exe = $c.exe; args = $a; text = (($file + ' ' + $a).Trim()) }
}

# The program's live uninstall entry (or its test values), or $null when it is gone.
function Read-UninstallEntry($P) {
    if ($P.key) {
        if (-not (Test-UninstallKey $P.key)) { return $null }
        # (PowerShell names ignore case, so this must not be called p: that is the same as P.)
        $v = Get-ItemProperty -LiteralPath $P.key -ErrorAction SilentlyContinue
        if (-not $v) { return $null }
        return @{ UninstallString = "$($v.UninstallString)"; QuietUninstallString = "$($v.QuietUninstallString)"; WindowsInstaller = $v.WindowsInstaller
            Inno = [bool]$v.PSObject.Properties['Inno Setup: App Path']; KeyName = (Split-Path -Leaf $P.key); InstallLocation = "$($v.InstallLocation)"
            DisplayIcon = "$($v.DisplayIcon)"; DisplayVersion = "$($v.DisplayVersion)" }
    }
    return $P.test
}

# Waits up to $Seconds for a removed program's entry to go (uninstallers often hand over to a
# copy of themselves and return at once). True when it is gone.
function Wait-EntryGone($P, [int]$Seconds) {
    if (-not $P.key) { return $false }
    $deadline = (Get-Date).AddSeconds($Seconds)
    while ($true) {
        if (-not (Test-Path -LiteralPath $P.key -ErrorAction SilentlyContinue)) { return $true }
        if ((Get-Date) -ge $deadline) { return $false }
        Start-Sleep -Seconds 2
    }
}

# The program's own folder, from its entry: never a shared folder such as Program Files, a
# profile folder or Windows.
function Get-ProgramFolder($E) {
    $cands = @("$($E.InstallLocation)".Trim().Trim('"'))
    $icon = ("$($E.DisplayIcon)" -replace ',\s*-?\d+\s*$', '').Trim().Trim('"')
    if ($icon -match '(?i)\.exe$') { $cands += [IO.Path]::GetDirectoryName($icon) }
    $c = Split-CommandLine "$($E.UninstallString)" $true
    if ($c -and $c.exe -match '\\') { $cands += [IO.Path]::GetDirectoryName($c.exe) }
    $win = "$env:SystemRoot".TrimEnd('\')
    $shared = @("$env:ProgramFiles", "${env:ProgramFiles(x86)}", "$env:ProgramData", "$env:CommonProgramFiles", "${env:CommonProgramFiles(x86)}") | ForEach-Object { "$_".TrimEnd('\') }
    foreach ($f in $cands) {
        if (-not $f) { continue }
        try { $f = [IO.Path]::GetFullPath($f).TrimEnd('\') } catch { continue }
        if ($f -notmatch '^[A-Za-z]:\\[^\\]+\\[^\\]+') { continue }
        if ($win -and $f.StartsWith($win, [StringComparison]::OrdinalIgnoreCase)) { continue }
        if ($shared -contains $f) { continue }
        if ($f -match '(?i)^[A-Z]:\\Users\\[^\\]+(\\AppData(\\(Local|Roaming|LocalLow)(\\Programs|\\Temp|\\Microsoft)?)?)?$') { continue }
        if ($f -match '(?i)\\(Common Files|Installer|Package Cache|Temp)(\\|$)') { continue }
        if ([IO.Directory]::Exists($f)) { return $f }
    }
    return $null
}

# Like WTS PC Care, an open program is never closed for it: the step waits up to two minutes
# for it to be closed on screen, then tries anyway.
function Wait-ProgramClosed($Task, $E) {
    $folder = Get-ProgramFolder $E
    if (-not $folder) { return }
    $prefix = $folder + '\'
    $deadline = (Get-Date).AddSeconds(120)
    while ($true) {
        $open = @()
        try {
            $open = @(Get-CimInstance -ClassName Win32_Process -Property ProcessId, Name, ExecutablePath -ErrorAction Stop |
                Where-Object { $_.ExecutablePath -and $_.ProcessId -ne $PID -and "$($_.ExecutablePath)".StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase) })
        } catch { return }
        if ($open.Count -eq 0) { return }
        if ((Get-Date) -ge $deadline) { Set-TaskProgress $Task 'It is still open; trying anyway...' $null; return }
        $names = (@($open | ForEach-Object { "$($_.Name)" -replace '(?i)\.exe$', '' } | Select-Object -Unique) -join ', ')
        Set-TaskProgress $Task ('It is open (' + $names + '). Close it on screen; it is tried anyway in 2 minutes.') $null
        Start-Sleep -Seconds 2
    }
}

# Whether Windows Installer is busy, without touching its lock (WTS PC Care:
# Test-WindowsInstallerBusy). $true, $false, or $null when it cannot tell.
function Test-InstallerBusy {
    $h = $null
    try {
        return [bool]([Threading.Mutex]::TryOpenExisting('Global\_MSIExecute', [Security.AccessControl.MutexRights]::Synchronize, [ref]$h))
    } catch [UnauthorizedAccessException] {
        return $true
    } catch {
        return $null
    } finally {
        if ($null -ne $h) { try { $h.Dispose() } catch {} }
    }
}

# What is installing, in WTS PC Care's words (Get-InstallerBlockerTable).
function Get-InstallerBusyWith {
    $table = @(
        @('^officec2rclient$|^officeclicktorun$', 'Office updates'), @('^(dcu-cli|dellcommandupdate)$', 'Dell Command Update'),
        @('^hpimageassistant$', 'HP Image Assistant'), @('^(tvsu|systemupdate)$|^lenovovantage', 'Lenovo System Update'),
        @('^microsoftedgeupdate$', 'Microsoft Edge update'), @('^googleupdate$', 'Google Update'), @('^adobearm$', 'Adobe updater'),
        @('^(winget|windowspackagemanagerserver)$', 'another winget install'), @('^(mousocoreworker|wuauclt|usoclient)$', 'Windows Update'),
        @('^(tiworker|trustedinstaller)$', 'Windows servicing'), @('^supportassist', 'Dell SupportAssist'))
    try {
        $names = @(Get-Process -ErrorAction Stop | ForEach-Object { $_.ProcessName.ToLower() })
        foreach ($e in $table) { foreach ($n in $names) { if ($n -match $e[0]) { return $e[1] } } }
    } catch {}
    return 'another installer'
}

# Waits, at most $Seconds, while Windows Installer is busy with something else; then goes on
# and lets the installer report what it finds (as WTS PC Care does).
function Wait-InstallerIdle($Task, [int]$Seconds) {
    $deadline = (Get-Date).AddSeconds($Seconds)
    $t0 = Get-Date
    while ((Test-InstallerBusy) -eq $true) {
        if ((Get-Date) -ge $deadline) { return }
        $min = [int][Math]::Floor(((Get-Date) - $t0).TotalMinutes)
        $what = Get-InstallerBusyWith
        $msg = 'Waiting for ' + $what + ' to finish'
        if ($min -ge 1) { $msg += (' (' + $min + ' min)') }
        Set-TaskProgress $Task ($msg + '...') $null
        Start-Sleep -Seconds 3
    }
}

# Records how a program action ended, in the task (window) and update.json.
function Complete-Program($Task, $Rec, [string]$Result, [string]$Message) {
    $Rec.result = $Result
    $Rec.message = Format-CleanText $Message
    $state = 'done'
    if ($Result -eq 'failed') { $state = 'failed' }
    Set-Task $Task $state $Rec.message
}

# One more try after the other programs, for a failure that can clear (WTS PC Care retries
# these once). False when it has had its second try.
function Request-Retry($Task, $Rec, $Code, [string]$Message) {
    if ($Task.retried) { return $false }
    $Task.retry = $true
    $Rec.code = $Code
    $Rec.result = 'failed'
    $Rec.message = Format-CleanText $Message
    Set-Task $Task 'pending' ($Message + ' It is tried again after the other programs.')
    return $true
}

function Invoke-ProgramAction($Task) {
    $U = $global:CheckupUpd
    $P = $Task.item
    if (-not $Task.rec) {
        $Task.rec = @{ name = $P.name; id = $P.id; action = $P.action; version = $P.version; available = $P.available; result = 'failed'; code = $null; message = '' }
        $U.Run.programs += $Task.rec
    }
    $Task.retry = $false
    $Task.rec.code = $null
    if ($P.missing) {
        $msg = 'It is not installed on this PC.'
        if ($P.blocked) { $msg = 'It cannot be changed here. ' + $P.blocked }
        Complete-Program $Task $Task.rec 'failed' $msg
        return
    }
    # A program of one account only ever runs as that account (see Get-RunAs), never with
    # administrator rights.
    if ($P.scope -eq 'user' -and -not (Get-RunAs $P).asUser) {
        $sid = $P.sid
        if (-not $sid) { $sid = $U.MySid }
        $who = Get-AccountName $sid
        if (-not $who) { $who = 'another account' }
        Complete-Program $Task $Task.rec 'failed' ('It cannot be changed here. Installed for ' + $who + ' only: sign in as ' + $who + ' to change it.')
        return
    }
    if ($P.action -eq 'update') { Invoke-ProgramUpdate $Task $P $Task.rec } else { Invoke-ProgramRemoval $Task $P $Task.rec }
}

function Invoke-ProgramUpdate($Task, $P, $Rec) {
    $U = $global:CheckupUpd
    $id = Get-SafeWingetId $P.id
    if (-not $id) { Complete-Program $Task $Rec 'failed' 'winget does not list an update for it.'; return }
    $wa = 'upgrade --id "' + $id + '" --exact --source winget --silent --accept-package-agreements --accept-source-agreements --disable-interactivity'
    $runAs = Get-RunAs $P
    if ($U.DryRun) {
        Start-Sleep -Milliseconds 300
        Complete-Program $Task $Rec 'dry-run' ('Dry run: would run winget ' + $wa + $runAs.label)
        return
    }
    if (-not $U.Winget) { Complete-Program $Task $Rec 'failed' 'winget is not working on this PC, so it cannot be updated here.'; return }
    $entry = Read-UninstallEntry $P
    $before = $null
    if ($entry -and $P.key) { $before = $entry.DisplayVersion; Wait-ProgramClosed $Task $entry }
    Wait-InstallerIdle $Task 300
    Set-TaskProgress $Task ('Downloading and installing version ' + $P.available + '...') $null
    $r = Invoke-Winget $wa $runAs 3600
    $Rec.code = $r.code
    if ($r.timedOut) { Complete-Program $Task $Rec 'failed' 'winget was stopped after an hour.'; return }
    $m = Get-ExitMeaning $r.code
    switch ($m.kind) {
        'nochange' { Complete-Program $Task $Rec 'not-needed' $m.message; return }
        'retry' { if (Request-Retry $Task $Rec $r.code $m.message) { return }; Complete-Program $Task $Rec 'failed' $m.message; return }
        'fail' {
            if ($r.code -eq -1978334966 -or $r.code -eq -1978334965) { $U.Run.restartNeeded = $true }
            Complete-Program $Task $Rec 'failed' $m.message
            return
        }
    }
    # Check it took (as WTS PC Care's winget_verify.ps1 does): the same entry still showing the
    # same version means it did not.
    if ($before -and $P.key) {
        $now = Read-UninstallEntry $P
        if ($now -and $now.DisplayVersion -eq $before) {
            Complete-Program $Task $Rec 'failed' ('winget finished, but version ' + $before + ' is still installed. Restart the PC, then try again.')
            return
        }
    }
    $msg = 'Updated'
    if ($P.available) { $msg = 'Updated to ' + $P.available }
    if ($m.kind -eq 'restart') { $U.Run.restartNeeded = $true; $msg += ' (needs a restart)' }
    Complete-Program $Task $Rec 'done' $msg
}

function Invoke-ProgramRemoval($Task, $P, $Rec) {
    $U = $global:CheckupUpd
    $entry = Read-UninstallEntry $P
    if ($null -eq $entry) {
        if ($P.key -and (Test-UninstallKey $P.key)) { Complete-Program $Task $Rec 'not-needed' 'It was already removed.' }
        else { Complete-Program $Task $Rec 'failed' 'Its uninstall entry could not be read. Remove it in Settings > Apps.' }
        return
    }
    $runAs = Get-RunAs $P
    $id = Get-SafeWingetId $P.id
    $rm = Get-Remover $entry (-not $runAs.asUser)
    if ($U.DryRun) {
        Start-Sleep -Milliseconds 300
        if ($id -and $U.Winget) { $how = 'run winget uninstall --id "' + $id + '" --exact --silent --disable-interactivity' }
        elseif ($rm.kind -eq 'open') { $how = 'open its uninstaller on screen (' + $rm.text + ')' }
        elseif ($rm.kind -eq 'none') { $how = 'find no uninstaller' }
        else { $how = 'run ' + $rm.text }
        Complete-Program $Task $Rec 'dry-run' ('Dry run: would ' + $how + $runAs.label)
        return
    }
    if (-not $P.key) { Complete-Program $Task $Rec 'failed' 'It is not in the list of installed programs.'; return }
    Wait-ProgramClosed $Task $entry
    Wait-InstallerIdle $Task 300
    $restart = $false
    # winget first when it knows the program; its own uninstaller when winget cannot do it.
    if ($id -and $U.Winget) {
        Set-TaskProgress $Task 'Running its uninstaller (winget)...' $null
        $r = Invoke-Winget ('uninstall --id "' + $id + '" --exact --silent --disable-interactivity') $runAs 1800
        $Rec.code = $r.code
        $m = Get-ExitMeaning $r.code
        if ($m.kind -eq 'ok' -or $m.kind -eq 'restart') {
            # winget's uninstaller may hand over to a copy of itself: wait for the entry to go,
            # and never start a second uninstaller while one may still be running.
            if (Wait-EntryGone $P 180) {
                $msg = 'Removed'
                if ($m.kind -eq 'restart') { $U.Run.restartNeeded = $true; $msg += ' (needs a restart)' }
                Complete-Program $Task $Rec 'done' $msg
            } else {
                Complete-Program $Task $Rec 'failed' 'winget ran its uninstaller, but it is still installed. Remove it in Settings > Apps.'
            }
            return
        }
        # Can clear (open, or another installer running): try again later. Anything else
        # (winget does not find it, or has no uninstaller for it): its own uninstaller below.
        if ($m.kind -eq 'retry' -and $r.code -ne -1978335157 -and $r.code -ne -1978335163) {
            if (Request-Retry $Task $Rec $r.code $m.message) { return }
            Complete-Program $Task $Rec 'failed' $m.message
            return
        }
        $entry = Read-UninstallEntry $P
        if ($null -eq $entry) { Complete-Program $Task $Rec 'done' 'Removed'; return }
        $rm = Get-Remover $entry (-not $runAs.asUser)
    }
    if ($rm.kind -eq 'none') { Complete-Program $Task $Rec 'failed' 'It has no uninstaller. Remove it in Settings > Apps.'; return }
    if ($rm.kind -eq 'open') { Set-TaskProgress $Task 'Its uninstaller is open on screen. Finish it there.' $null }
    else { Set-TaskProgress $Task 'Running its uninstaller...' $null }
    $code = $null
    if ($runAs.asUser) { $code = Invoke-AsUser $rm.exe $rm.args 1800 $runAs.sid }
    elseif ($rm.kind -eq 'open') {
        try {
            $psi = New-Object System.Diagnostics.ProcessStartInfo
            $psi.FileName = $rm.exe
            $psi.Arguments = $rm.args
            $psi.UseShellExecute = $true
            $proc = [System.Diagnostics.Process]::Start($psi)
            if ($proc) {
                if ($proc.WaitForExit(1800000)) { $code = $proc.ExitCode } else { $code = 0 }
                $proc.Dispose()
            }
        } catch { $code = $null }
    } else {
        $q = Invoke-Quiet $rm.exe $rm.args 1800
        if (-not $q.timedOut) { $code = ConvertTo-Signed $q.code } else { $code = 0 }
    }
    $Rec.code = $code
    if ($null -eq $code) { Complete-Program $Task $Rec 'failed' ('Its uninstaller could not be started (' + $rm.text + '). Remove it in Settings > Apps.'); return }
    if ($rm.kind -eq 'msi') {
        if ($code -eq 1618) { if (Request-Retry $Task $Rec $code 'Another installer was running.') { return } }
        if ($code -eq 1602) { Complete-Program $Task $Rec 'failed' 'Its uninstaller was cancelled.'; return }
        if ($code -eq 3010 -or $code -eq 1641) { $restart = $true }
    }
    $wait = 180
    if ($rm.kind -eq 'open') { $wait = 600; Set-TaskProgress $Task 'Waiting for its uninstaller to finish...' $null }
    if (Wait-EntryGone $P $wait) {
        $msg = 'Removed'
        if ($restart) { $U.Run.restartNeeded = $true; $msg += ' (needs a restart)' }
        Complete-Program $Task $Rec 'done' $msg
        return
    }
    $hex = ''
    if ($code -ne 0) { $hex = (' (code {0})' -f $code) }
    Complete-Program $Task $Rec 'failed' ('Its uninstaller finished' + $hex + ', but it is still installed. Remove it in Settings > Apps.')
}

# The tasks for a plan, in the order they run: restore point, removals, program updates,
# Office, Windows Update, vendor drivers, then the Windows 11 upgrade last.
function Get-PlanTasks($Plan, $Facts) {
    $tasks = New-Object System.Collections.ArrayList
    $add = { param($kind, $title, $item) [void]$tasks.Add(@{ kind = $kind; title = $title; item = $item; state = 'pending'; detail = ''; percent = $null; rec = $null; retry = $false; retried = $false }) }
    if ($Plan.restorePoint) { & $add 'restore' 'Make a restore point' $null }
    # A program needs a name; an update also needs winget's id for it (or is reported missing).
    $progs = @($Plan.programs | Where-Object { $_ -and "$($_.name)".Trim() -ne '' })
    foreach ($p in @($progs | Where-Object { $_.action -eq 'remove' })) { & $add 'program' ('Remove ' + $p.name) $p }
    foreach ($p in @($progs | Where-Object { $_.action -eq 'update' -and ("$($_.id)".Trim() -ne '' -or $_.missing) })) { & $add 'program' ('Update ' + $p.name) $p }
    if ($Plan.office -and $Facts.office) { & $add 'office' 'Update Microsoft Office' $null }
    if ($Plan.windowsUpdates) { & $add 'windows' $(if ($Plan.includeDrivers) { 'Install Windows updates and drivers' } else { 'Install Windows updates' }) $null }
    if ($Plan.vendor -and $Facts.vendor) { & $add 'drivers' ('Update drivers and firmware (' + $VendorTool[$Facts.vendor] + ')') $null }
    if ($Plan.win11 -and $Facts.windows10 -and $Facts.win11 -and -not $Facts.win11Block) { & $add 'win11' 'Start the upgrade to Windows 11' $null }
    return ,$tasks
}

function Set-Task($Task, [string]$State, [string]$Detail) {
    $Task.detail = Format-CleanText $Detail
    $Task.percent = $null
    $Task.state = $State
    $color = 'Green'
    if ($State -eq 'attention' -or $State -eq 'failed') { $color = 'Yellow' } elseif ($State -eq 'skipped') { $color = 'Gray' }
    if ($Task.detail) { Say ('    ' + $Task.detail) $color }
}

function Set-TaskProgress($Task, [string]$Detail, $Percent) {
    $Task.detail = Format-CleanText $Detail
    $Task.percent = $Percent
    $pct = ''
    if ($null -ne $Percent) { $pct = (' ({0}%)' -f [int]([double]$Percent * 100)) }
    # The window shows the latest line; text mode prints a line only when it changes.
    $line = '    ' + $Task.detail + $pct
    if ($Task.detail -and $line -ne $Task.said) { $Task.said = $line; Say $line }
}

function New-CheckupRestorePoint($Task) {
    if ($global:CheckupUpd.DryRun) { Start-Sleep -Milliseconds 400; Set-Task $Task 'done' 'Dry run: would make a restore point'; return }
    Set-TaskProgress $Task 'Making a restore point...' $null
    $count = { @(Get-ComputerRestorePoint -ErrorAction SilentlyContinue).Count }
    $before = & $count
    try {
        Checkpoint-Computer -Description 'Before Computer Check-Up updates' -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop -WarningAction SilentlyContinue
        if ((& $count) -gt $before) { Set-Task $Task 'done' 'Made a restore point'; return }
        Set-Task $Task 'done' 'A restore point from the last 24 hours is already there'
        return
    } catch {}
    try {
        Enable-ComputerRestore -Drive ($env:SystemDrive + '\') -ErrorAction Stop
        Checkpoint-Computer -Description 'Before Computer Check-Up updates' -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop -WarningAction SilentlyContinue
        Set-Task $Task 'done' 'Turned on System Restore for drive C: and made a restore point'
    } catch {
        Set-Task $Task 'failed' ('Could not make a restore point: ' + $_.Exception.Message)
    }
}

function ConvertTo-Signed($Code) {
    if ($null -eq $Code) { return $null }
    try { return [BitConverter]::ToInt32([BitConverter]::GetBytes([uint32]([int64]$Code -band 0xFFFFFFFFL)), 0) } catch { return [int]$Code }
}

# Runs one of WTS PC Care's scripts and passes on its progress lines (@@WTS_STEP@@{json}).
# Stops a process and every process it started.
function Stop-ProcessTree([int]$Id) {
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = [IO.Path]::Combine($env:SystemRoot, 'System32\taskkill.exe')
        $psi.Arguments = ('/PID {0} /T /F' -f $Id)
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $k = [System.Diagnostics.Process]::Start($psi)
        [void]$k.WaitForExit(30000)
    } catch {}
}
# Runs one of WTS PC Care's scripts, at most 2 hours (the limit PC Care gives them).
function Invoke-CareScript($Task, [string]$Key, [string]$File, [string]$Arguments, [int]$LimitSec = 7200) {
    $U = $global:CheckupUpd
    $path = [IO.Path]::Combine($U.ScriptDir, 'update\' + $File)
    $step = @{ key = $Key; state = 'failed'; message = '' }
    $U.Run.steps += $step
    if ($U.DryRun) {
        Set-TaskProgress $Task 'Checking...' 0.4
        Start-Sleep -Milliseconds 700
        $step.state = 'done'; $step.message = ('Dry run: would run {0} {1}' -f $File, $Arguments).Trim()
        Set-Task $Task 'done' $step.message
        return
    }
    if (-not [IO.File]::Exists($path)) { $step.message = 'Missing from the kit: update\' + $File; Set-Task $Task 'failed' $step.message; return }
    $last = $null
    $p = $null
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = [IO.Path]::Combine($env:SystemRoot, 'System32\WindowsPowerShell\v1.0\powershell.exe')
        $psi.Arguments = ('-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{0}" {1}' -f $path, $Arguments).Trim()
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true
        # Its error text (PowerShell's own messages) is not shown: its result line says what happened.
        $psi.RedirectStandardError = $true
        $psi.CreateNoWindow = $true
        $psi.StandardOutputEncoding = [Text.Encoding]::UTF8
        $p = [System.Diagnostics.Process]::Start($psi)
        [void]$p.StandardError.ReadToEndAsync()
        Set-TaskProgress $Task 'Starting...' $null
        # Lines are read until the script's output ends, or 10 seconds after the script itself
        # has ended (a program it started may hold the output open).
        $read = $p.StandardOutput.ReadLineAsync()
        $endedAt = $null
        $deadline = (Get-Date).AddSeconds($LimitSec)
        $timedOut = $false
        while ($true) {
            if ((Get-Date) -gt $deadline -and -not $p.HasExited) {
                Stop-ProcessTree $p.Id
                $timedOut = $true
                break
            }
            if (-not $read.Wait(200)) {
                if ($p.HasExited) {
                    if ($null -eq $endedAt) { $endedAt = Get-Date }
                    elseif (((Get-Date) - $endedAt).TotalSeconds -ge 10) { break }
                }
                continue
            }
            $line = $read.Result
            if ($null -eq $line) { break }
            $read = $p.StandardOutput.ReadLineAsync()
            if (-not $line.StartsWith('@@WTS_STEP@@')) { continue }
            try {
                $j = $line.Substring(12) | ConvertFrom-Json
                $last = $j
                $pct = $null
                if ($null -ne $j.progress) { $pct = [double]$j.progress }
                Set-TaskProgress $Task $j.message $pct
            } catch {}
        }
        [void]$p.WaitForExit(10000)
        if ($timedOut) {
            $step.state = 'attention'
            $limit = ('{0} seconds' -f $LimitSec)
            if ($LimitSec % 3600 -eq 0) { $limit = ('{0} hours' -f ($LimitSec / 3600)) }
            $step.message = ('It did not finish within {0} and was stopped. Run the update step again, or update by hand.' -f $limit)
        } elseif ($last) {
            $state = "$($last.state)"
            if ($state -eq 'bypassed') { $state = 'done' }
            if ($state -ne 'done') { $state = 'attention' }
            if ($last.restart_required) { $U.Run.restartNeeded = $true }
            $step.state = $state
            $step.message = Format-CleanText $last.message
        } else {
            $step.message = ('It ended without saying whether it worked (exit code {0}). Run the update step again, or update by hand.' -f $p.ExitCode)
        }
    } catch {
        $step.message = 'Could not run: ' + $_.Exception.Message
    } finally {
        if ($p) { try { $p.Dispose() } catch {} }
    }
    Set-Task $Task $step.state $step.message
}

# PC Care's driver step needs HP Image Assistant already installed; winget installs it
# (machine-wide, from HP) when it is missing.
function Install-HpImageAssistant($Task) {
    $U = $global:CheckupUpd
    if ($U.DryRun -or -not $U.Winget) { return }
    $paths = @(
        [IO.Path]::Combine("$env:ProgramFiles", 'HP\HP Image Assistant\HPImageAssistant.exe'),
        [IO.Path]::Combine("${env:ProgramFiles(x86)}", 'HP\HP Image Assistant\HPImageAssistant.exe'),
        'C:\SWSetup\HPImageAssistant\HPImageAssistant.exe')
    foreach ($p in $paths) { if ([IO.File]::Exists($p)) { return } }
    Set-TaskProgress $Task 'Installing HP Image Assistant from HP...' $null
    $r = Invoke-Quiet $U.Winget 'install --id HP.ImageAssistant --exact --source winget --silent --accept-package-agreements --accept-source-agreements --disable-interactivity --scope machine' 1800
    $m = Get-ExitMeaning (ConvertTo-Signed $r.code)
    if ($r.timedOut -or ($m.kind -ne 'ok' -and $m.kind -ne 'restart' -and $m.kind -ne 'nochange')) { Set-TaskProgress $Task 'HP Image Assistant could not be installed; checking anyway...' $null }
}

function Start-Windows11Setup($Task, $Source) {
    $U = $global:CheckupUpd
    $step = @{ key = 'win11'; state = 'failed'; message = '' }
    $U.Run.steps += $step
    if ($U.DryRun) {
        Start-Sleep -Milliseconds 400
        $step.state = 'started'; $step.message = 'Dry run: would run setup.exe /product server from ' + $Source.label
        Set-Task $Task 'done' $step.message
        return
    }
    try {
        $root = $Source.path
        if ($Source.kind -eq 'iso') {
            Set-TaskProgress $Task ('Opening ' + $Source.label + '...') $null
            $img = Get-DiskImage -ImagePath $Source.path -ErrorAction SilentlyContinue
            if (-not $img -or -not $img.Attached) { $img = Mount-DiskImage -ImagePath $Source.path -PassThru -ErrorAction Stop }
            $letter = ($img | Get-Volume -ErrorAction Stop).DriveLetter
            if (-not $letter) { throw 'The ISO did not get a drive letter.' }
            $root = $letter + ':\'
        }
        $setup = [IO.Path]::Combine($root, 'setup.exe')
        if (-not [IO.File]::Exists($setup)) { throw 'setup.exe is not in the Windows 11 files.' }
        Start-Process -FilePath $setup -ArgumentList '/product server' -WorkingDirectory $root -ErrorAction Stop
        $step.state = 'started'
        $step.message = 'Windows 11 setup is open. Follow it to the end; it restarts the PC.'
        Set-Task $Task 'done' $step.message
    } catch {
        $step.message = 'Could not start Windows 11 setup: ' + $_.Exception.Message
        Set-Task $Task 'failed' $step.message
    }
}

# Restarts the PC as the Start menu does: a program with unsaved work can stop it and ask.
function Restart-CheckupPC {
    Say '  Restarting... (a program with unsaved work may ask first)'
    [void](Invoke-Quiet ([IO.Path]::Combine($env:SystemRoot, 'System32\shutdown.exe')) '/r /t 0' 30)
}
function Save-Run {
    $U = $global:CheckupUpd
    if ($U.DryRun -or -not $U.Visit -or -not [IO.Directory]::Exists($U.Visit)) { return }
    $file = [IO.Path]::Combine($U.Visit, 'update.json')
    $runs = @()
    if ([IO.File]::Exists($file)) {
        $text = $null
        # Antivirus may hold the file for a moment.
        for ($i = 0; $i -lt 3 -and $null -eq $text; $i++) {
            try { $text = [IO.File]::ReadAllText($file, $U.Utf8) } catch { Start-Sleep -Seconds 1 }
        }
        if ($null -eq $text) { throw 'update.json could not be read, so it was left as it is.' }
        $old = $null
        try { $old = $text | ConvertFrom-Json } catch {}
        if ($old -and $null -ne $old.runs) {
            # This run's entry (saved after an earlier task) is replaced; earlier runs are kept.
            $runs = @(@($old.runs) | Where-Object { $_ -and -not ($_.id -and $_.id -eq $U.Run.id) })
        } else {
            # Damaged: kept beside it under another name, never overwritten.
            [IO.File]::Move($file, [IO.Path]::Combine($U.Visit, ('update (unreadable {0}).json' -f (Get-Date -Format 'yyyy-MM-dd HHmmss'))))
        }
    }
    $runs += $U.Run
    $json = ConvertTo-Json -InputObject @{ version = 1; runs = $runs } -Depth 8
    $tmp = $file + '.tmp'
    [IO.File]::WriteAllText($tmp, $json, $U.Utf8)
    if ([IO.File]::Exists($file)) { [IO.File]::Delete($file) }
    [IO.File]::Move($tmp, $file)
}
# Saves the run so far, so a stop or power cut part-way still leaves a record of what was done.
function Save-Progress {
    $U = $global:CheckupUpd
    $U.Run.finishedAt = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    try { Save-Run } catch {
        if (-not $U.SaveWarned) { $U.SaveWarned = $true; Say ('  Could not save update.json: ' + $_.Exception.Message) 'Yellow' }
    }
}
# A run with only the winget repair, when it was repaired before anything was chosen.
function Save-WingetRepair([bool]$Ok) {
    $U = $global:CheckupUpd
    $now = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    $state = 'done'; $msg = 'Repaired winget (Microsoft''s app installer) so programs can be updated.'
    if (-not $Ok) { $state = 'failed'; $msg = 'Tried to repair winget (Microsoft''s app installer), but it still does not work.' }
    $U.Run = @{ id = [guid]::NewGuid().ToString('N'); startedAt = $now; finishedAt = $now; computer = $env:COMPUTERNAME; steps = @(@{ key = 'winget'; state = $state; message = $msg }); programs = @(); restartNeeded = $false; dryRun = $false }
    Save-Progress
}

function Invoke-PlanTask($T, $Facts) {
    $U = $global:CheckupUpd
    Say ('  ' + $T.title) 'Cyan'
    $T.state = 'running'
    try {
        switch ($T.kind) {
            'restore' { New-CheckupRestorePoint $T }
            'program' {
                # As WTS PC Care does before it installs anything: refresh winget's catalog once.
                if (-not $U.Refreshed -and -not $U.DryRun -and $U.Winget -and -not $U.AppUpdatesFile) {
                    $U.Refreshed = $true
                    Set-TaskProgress $T 'Refreshing winget''s catalog...' $null
                    [void](Invoke-Quiet $U.Winget 'source update --name winget --disable-interactivity' 180)
                }
                Invoke-ProgramAction $T
            }
            'office' { Invoke-CareScript $T 'office' 'office_update.ps1' '' }
            'windows' {
                $wa = '-Mode Install -BypassWsus'
                if ($T.title -match 'drivers') { $wa += ' -IncludeDrivers' }
                Invoke-CareScript $T 'windows-updates' 'windows_update.ps1' $wa
            }
            'drivers' {
                if ($Facts.vendor -eq 'HP') { Install-HpImageAssistant $T }
                Invoke-CareScript $T 'drivers' 'vendor_driver_update.ps1' ''
            }
            'win11' {
                $U.Run.finishedAt = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
                Start-Windows11Setup $T $Facts.win11
            }
        }
    } catch {
        $msg = 'Something unexpected went wrong, so it was stopped (' + (Format-CleanText $_.Exception.Message) + ').'
        if ($T.rec) { $T.rec.result = 'failed'; $T.rec.message = $msg }
        Set-Task $T 'failed' $msg
    }
    if ($T.state -eq 'running') { Set-Task $T 'done' $T.detail }
    if ($T.kind -eq 'restore') { $U.Run.steps += @{ key = 'restore-point'; state = $T.state; message = $T.detail } }
}

# The second try for programs whose failure can clear (WTS PC Care retries those once, after
# the others and once Windows Installer is free).
function Invoke-Retries($List, $Facts) {
    if (-not $global:CheckupUpd.DryRun) { Start-Sleep -Seconds 15 }
    foreach ($t in @($List)) {
        $t.retried = $true
        Invoke-PlanTask $t $Facts
    }
    $List.Clear()
}

function Invoke-Plan($Tasks, $Facts, $Sync) {
    $U = $global:CheckupUpd
    $U.Run = @{ id = [guid]::NewGuid().ToString('N'); startedAt = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ'); finishedAt = ''; computer = $env:COMPUTERNAME; steps = @(); programs = @(); restartNeeded = $false; dryRun = [bool]$U.DryRun }
    $U.Refreshed = $false
    if ($null -eq $U.SignedIn) { $U.SignedIn = Get-SignedInSids }
    if (-not $U.DryRun) { Remove-StaleTasks }
    try {
        $retry = New-Object System.Collections.ArrayList
        foreach ($t in $Tasks) {
            if ($t.kind -ne 'program' -and $retry.Count -gt 0) { Invoke-Retries $retry $Facts; Save-Progress }
            Invoke-PlanTask $t $Facts
            if ($t.kind -eq 'program' -and $t.retry) { [void]$retry.Add($t) }
            Save-Progress
        }
        if ($retry.Count -gt 0) { Invoke-Retries $retry $Facts }
        Save-Progress
    } finally {
        if ($Sync) { $Sync.restartNeeded = [bool]$U.Run.restartNeeded; $Sync.done = $true }
    }
    return $U.Run
}
