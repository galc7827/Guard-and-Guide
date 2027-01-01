# Guard & Guide: the work behind the update step on Windows. Dot-sourced by
# Update-Windows.ps1 and, while the update screens are open, by their background worker.
# All settings are in $global:QacCoreUpd (see Initialize-Upd); progress goes to task hashtables
# that the screens read, or to the console when there is no window.

$VendorTool = @{ Dell = 'Dell Command | Update'; HP = 'HP Image Assistant'; Lenovo = 'Lenovo Client Update' }
# Whether the PC maker's own update program is on this PC (Lenovo's is downloaded, not installed).
function Test-MakerTool([string]$Vendor) {
    $exe = @{ Dell = 'Dell\CommandUpdate\dcu-cli.exe'; HP = 'HP\HP Image Assistant\HPImageAssistant.exe' }[$Vendor]
    if (-not $exe) { return $true }
    foreach ($root in @($env:ProgramFiles, ${env:ProgramFiles(x86)})) {
        if ($root -and [IO.File]::Exists([IO.Path]::Combine($root, $exe))) { return $true }
    }
    return $false
}

function Initialize-Upd([hashtable]$Settings) {
    $global:QacCoreUpd = $Settings
    if (-not $global:QacCoreUpd.Utf8) { $global:QacCoreUpd.Utf8 = New-Object System.Text.UTF8Encoding($false) }
}

# A date or time as files have it: the same on every PC, whatever its own calendar and time format.
function Format-Stamp([datetime]$When, [string]$Format) { return $When.ToString($Format, [Globalization.CultureInfo]::InvariantCulture) }
function Get-IsoNow { return (Format-Stamp ([DateTime]::UtcNow) 'yyyy-MM-ddTHH:mm:ssZ') }

function Say([string]$Text, [string]$Color = 'Gray') {
    if (-not $global:QacCoreUpd.Quiet -and -not $global:QacCoreUpd.Windowed) { Write-Host $Text -ForegroundColor $Color }
}

# ------------------------------------------------------------ technical log --
# Each update run keeps a plain text log for whoever helps with the PC: every command it ran (and
# as whom), how each ended and after how long, what each printed, and winget's own log of each
# winget command. It is in the data folder's logs (administrators only, like update.json), named
# "update <yyyy-MM-dd HHmmss>.log", and the run's entry in update.json names it (log). The newest
# $UpdLogKeep are kept. Writing it never stops or changes the run.
$UpdLogKeep = 30
$UpdLogOutMax = 12000
$UpdLogDiagMax = 60000
$UpdLogIndent = '          '

function Start-UpdLog($Tasks) {
    $U = $global:QacCoreUpd
    $U.LogFile = $null
    if (($U.DryRun -and -not $U.SaveDryRun) -or -not $U.DataDir -or -not [IO.Directory]::Exists($U.DataDir)) { return }
    try {
        $dir = [IO.Path]::Combine($U.DataDir, 'logs')
        [void][IO.Directory]::CreateDirectory($dir)
        $now = Get-Date
        $name = 'update ' + (Format-Stamp $now 'yyyy-MM-dd HHmmss') + '.log'
        $file = [IO.Path]::Combine($dir, $name)
        $me = [Security.Principal.WindowsIdentity]::GetCurrent()
        $admin = (New-Object Security.Principal.WindowsPrincipal($me)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
        $win = ''
        try {
            $cv = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction Stop
            $win = ('{0} {1} (build {2}.{3})' -f $cv.ProductName, $cv.DisplayVersion, $cv.CurrentBuild, $cv.UBR).Trim()
            # Windows 11 still calls itself Windows 10 here.
            if ([int]$cv.CurrentBuild -ge 22000) { $win = $win -replace '^Windows 10', 'Windows 11' }
        } catch {}
        $head = @(
            'Guard & Guide: technical log of one update run',
            ('Started  ' + (Format-Stamp $now 'yyyy-MM-dd HH:mm:ss zzz')),
            ('Computer ' + $env:COMPUTERNAME + ', ' + $win),
            ('Account  ' + $me.Name + $(if ($admin) { ' (administrator)' } else { ' (not administrator)' })),
            ('winget   ' + $(if ($U.Winget) { $U.Winget } else { 'not found' })))
        if ($U.DryRun) { $head += 'Dry run  nothing is changed' }
        $head += ('Plan     ' + ((@($Tasks) | ForEach-Object { "$($_.title)" }) -join '; '))
        # A byte order mark, so Notepad reads it as UTF-8.
        [IO.File]::WriteAllText($file, (($head -join "`r`n") + "`r`n"), (New-Object System.Text.UTF8Encoding($true)))
        $U.LogFile = $file
        $U.Run.log = $name
        foreach ($f in @([IO.Directory]::GetFiles($dir, 'update *.log') | Sort-Object -Descending | Select-Object -Skip $UpdLogKeep)) {
            try { [IO.File]::Delete($f) } catch {}
        }
    } catch { $U.LogFile = $null }
}

# One line, with the time.
function Write-UpdLog([string]$Text) {
    $U = $global:QacCoreUpd
    if (-not $U.LogFile) { return }
    try {
        $line = ''
        if ($Text) { $line = (Format-Stamp (Get-Date) 'HH:mm:ss') + '  ' + ($Text -replace '[\r\n]+', ' ') }
        [IO.File]::AppendAllText($U.LogFile, $line + "`r`n", $U.Utf8)
    } catch {}
}

# A block of text (what a command printed), under a heading and set in from the times.
function Write-UpdLogBlock([string]$Title, [string]$Text) {
    $U = $global:QacCoreUpd
    if (-not $U.LogFile -or -not $Text) { return }
    try {
        $sb = New-Object System.Text.StringBuilder
        [void]$sb.Append($UpdLogIndent).Append($Title).Append(":`r`n")
        foreach ($l in ($Text -replace "`r`n", "`n").Split("`n")) { [void]$sb.Append($UpdLogIndent).Append('| ').Append($l.TrimEnd()).Append("`r`n") }
        [IO.File]::AppendAllText($U.LogFile, $sb.ToString(), $U.Utf8)
    } catch {}
}

# What a program printed, as it was left on screen: a line redrawn with carriage returns (winget's
# progress) keeps its last state, spinners, colour codes and repeated lines go, and only the end
# is kept when it is long.
function Format-UpdLogOutput([string]$Text, [int]$Max = $UpdLogOutMax) {
    if (-not $Text) { return '' }
    $Text = [regex]::Replace($Text, '\x1B\[[0-9;?]*[A-Za-z]|\x1B\][^\x07]*\x07', '')
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($line in ($Text -replace "`r`n", "`n").Split("`n")) {
        $parts = @($line.Split("`r") | Where-Object { $_.Trim() })
        if ($parts.Count -eq 0) { continue }
        $l = [regex]::Replace($parts[$parts.Count - 1], '[\x00-\x08\x0B\x0C\x0E-\x1F]', '').TrimEnd()
        if ($l -match '^\s*[-\\|/]\s*$' -or -not $l.Trim()) { continue }
        if ($out.Count -gt 0 -and $out[$out.Count - 1] -eq $l) { continue }
        $out.Add($l)
    }
    $s = $out -join "`r`n"
    if ($s.Length -gt $Max) { $s = '(the start is left out)' + "`r`n" + $s.Substring($s.Length - $Max) }
    return $s
}

# An exit code as a number, and in hex when it is an error code (winget's and Windows' are).
function Format-UpdCode($Code) {
    if ($null -eq $Code) { return 'none' }
    try { $n = [int64]$Code } catch { return "$Code" }
    if ($n -lt 0 -or $n -gt 0xFFFF) { return ('{0} (0x{1:X8})' -f $n, ($n -band 0xFFFFFFFFL)) }
    return "$n"
}

function Write-UpdLogRun([string]$Exe, [string]$Arguments, [string]$As = '') {
    $line = 'Run: "' + $Exe + '"'
    if ($Arguments) { $line += ' ' + $Arguments }
    if ($As) { $line += '  [' + $As + ']' }
    Write-UpdLog $line
}

# How a command ended, after how long, and what it printed.
function Write-UpdLogEnd($Code, [datetime]$Started, [string]$How = '', [string]$Output = '') {
    if (-not $global:QacCoreUpd.LogFile) { return }
    $line = 'Exit code ' + (Format-UpdCode $Code)
    if ($How) { $line = $How }
    Write-UpdLog ($line + ', after ' + [int][Math]::Round(((Get-Date) - $Started).TotalSeconds) + ' s')
    Write-UpdLogBlock 'Output' (Format-UpdLogOutput $Output)
}

function Read-SharedText([string]$Path) {
    $fs = New-Object IO.FileStream($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
    try { $sr = New-Object IO.StreamReader($fs, [Text.Encoding]::UTF8, $true); return $sr.ReadToEnd() } finally { $fs.Dispose() }
}

# winget's own log of what it just did (in the DiagOutputDir of the account it ran as), added to
# the run's log: it has what winget's output leaves out, such as the address it downloaded from
# and the installer's own exit code.
function Add-WingetLogs([datetime]$Since, [string]$Sid = '') {
    $U = $global:QacCoreUpd
    if (-not $U.LogFile) { return }
    try {
        $local = [Environment]::GetFolderPath('LocalApplicationData')
        if ($Sid -and $Sid -ne [Security.Principal.WindowsIdentity]::GetCurrent().User.Value) {
            $pf = (Get-ItemProperty -LiteralPath ('HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\' + $Sid) -ErrorAction Stop).ProfileImagePath
            $local = [IO.Path]::Combine([Environment]::ExpandEnvironmentVariables("$pf"), 'AppData\Local')
        }
        $dir = [IO.Path]::Combine($local, 'Packages\Microsoft.DesktopAppInstaller_8wekyb3d8bbwe\LocalState\DiagOutputDir')
        # Tests only (Update-Windows.ps1 never sets it): another folder.
        if ($U.WingetLogDir) { $dir = $U.WingetLogDir }
        $files = @()
        if ([IO.Directory]::Exists($dir)) { $files = @([IO.Directory]::GetFiles($dir, 'WinGet-*.log') | Where-Object { [IO.File]::GetLastWriteTime($_) -ge $Since.AddSeconds(-2) } | Sort-Object) }
        if ($files.Count -eq 0) { Write-UpdLog ('winget''s own log: none written in ' + $dir); return }
        foreach ($f in $files) {
            $text = (Read-SharedText $f).TrimEnd()
            if ($text.Length -gt $UpdLogDiagMax) { $text = '(the start is left out)' + "`r`n" + $text.Substring($text.Length - $UpdLogDiagMax) }
            Write-UpdLogBlock ('winget''s own log, ' + [IO.Path]::GetFileName($f)) $text
        }
    } catch { Write-UpdLog ('winget''s own log could not be read: ' + $_.Exception.Message) }
}

# A task's result line: its state, what it says, and for a program the last exit code.
function Write-UpdLogResult($Task) {
    $line = 'Result: ' + $Task.state
    if ($Task.detail) { $line += ' - ' + $Task.detail }
    if ($Task.rec -and $null -ne $Task.rec.code) { $line += ' (exit code ' + (Format-UpdCode $Task.rec.code) + ')' }
    Write-UpdLog $line
}

function Format-CleanText($Value) {
    if ($null -eq $Value) { return '' }
    $s = [regex]::Replace([string]$Value, '[\x00-\x1f\x7f\u2028\u2029]', ' ').Trim()
    if ($s.Length -gt 300) { $s = $s.Substring(0, 300) }
    return $s
}

# What the vendor scripts write when a BIOS or firmware update may still be running. While it is
# on screen nothing offers to restart the PC ($U.PowerHold).
$FirmwareHoldPattern = '(?i)Firmware update status is uncertain'
$FirmwareHoldWords = 'A firmware update may still be finishing. Leave this PC on and plugged in for at least an hour before you restart it or turn it off.'
# A step that found nothing to do, or installed nothing (the app's engine has such a rule too, QAC_NOOP).
$NoopPattern = '(?i)^bypassed\b|already (up to date|there|on the newest)|no (office )?change was needed|found no updates|nothing to (do|install|download)|nothing was installed|had started no update'
# Left alone without a look, or only a part looked at, so nothing says it is up to date.
$LeftAlonePattern = '(?i)managed by your work or school|does not cover this model|to look for BIOS updates'

# The scripts' words, for the people who use Guard & Guide: no error codes, package ids or
# specialist wording ("verify before handoff", "SoftPaqs"), and a next step they can take.
# update.json keeps both: the scripts' own words (message), which the report reads, and these (words),
# which History shows.
function Get-PlainStepText([string]$Text) {
    $s = "$Text".Trim()
    if (-not $s) { return '' }
    if ($s -match $FirmwareHoldPattern) { return $FirmwareHoldWords }
    $again = 'Run the updates again later. If it keeps happening, ask someone you trust to look at it.'
    $s = $s -replace '^Bypassed\s*-\s*', ''
    # Lenovo's summary: no list of package ids, and its counts in plain words.
    $s = $s -replace '\s*Review:\s*[A-Za-z0-9_.-]+(?:,\s*[A-Za-z0-9_.-]+)*\.?$', ''
    $s = $s -replace '\b(\d+) need review\b', '$1 did not install'
    $s = $s -replace '\b(\d+) not eligible\b', '$1 skipped'
    $s = [regex]::Replace($s, '\b(\d+) BIOS/firmware wait\b', { param($m) $m.Groups[1].Value + ' BIOS or firmware update' + $(if ($m.Groups[1].Value -eq '1') { '' } else { 's' }) + ' waiting' })
    # Package ids (Lenovo's are letters and digits, such as n2ixr23w).
    $s = $s -replace '\bLenovo (?:package|update) (?=[A-Za-z0-9_.-]*\d)[A-Za-z0-9_.-]{4,20}\b', 'A Lenovo update'
    $s = $s -replace '\bLenovo (driver|BIOS/firmware update) (?=[A-Za-z0-9_.-]*\d)[A-Za-z0-9_.-]{4,20}\b', 'A Lenovo $1'
    $s = $s -replace '\bLenovo (?=[A-Za-z0-9_.-]*\d)[A-Za-z0-9_.-]{4,20} (needs|was|is)\b', 'A Lenovo update $1'
    # Error and exit codes.
    $s = $s -replace '\((?:exit|code|error)(?: code)? -?(?:0x[0-9a-f]+|\d+),\s*', '('
    $s = $s -replace ',\s*(?:0x[0-9a-f]{8}|no error code)\)', ')'
    $s = $s -replace '\s*\((?:scan |result |exit |error |Windows servicing error )?(?:exit|code|error)(?: code)?\s+-?(?:0x[0-9a-f]+|\d+)\)', ''
    $s = $s -replace '\s*\((?:0x[0-9a-f]{8}|-\d{6,})\)', ''
    $s = $s -replace '\b(?:ended|stopped|finished|failed) with (?:exit|result|error)(?: code)? -?(?:0x[0-9a-f]+|\d+)', 'did not finish'
    $s = $s -replace '\s*with exit -?\d+', ''
    # Upper-case reason names (Lenovo's INSTALLER_FAILURE); short words such as (BIOS) stay.
    $s = $s -creplace '\s*\((?=[A-Z_]*_|[A-Z]{6})[A-Z_]{3,40}\)', ''
    $s = $s -creplace ',\s*(?=[A-Z_]*_|[A-Z]{6})[A-Z_]{3,40}\)', ')'
    # Specialist words, said as a step people can take.
    $s = $s -replace '\s*;?\s*(?:Restart if needed; )?verify before handoff', ''
    $s = $s -replace '\s*;?\s*see the technical log', ''
    $s = $s -replace '\brequests a full shutdown, not a restart\.\s*Inspect the vendor result before any power action\.?', 'needs a full shutdown instead of a restart. When the updates are done, shut the PC down from the Start menu, then turn it on again.'
    $s = $s -replace 'Inspect the vendor result before any power action\.?', 'Leave the PC on for now and do not restart it.'
    $s = $s -replace '(?:Stop servicing and )?recheck afterward\.?', 'Run the updates again after the restart.'
    $s = $s -replace 'Recheck remaining recommendations afterward\.?', 'Run the updates again after the restart.'
    $s = $s -replace 'but none qualified for AutoInstallable application', 'but none could be installed without help'
    $s = $s -replace '(Dell Command Update|HP Image Assistant) is not a verified 5\.x (?:CLI|release)\. Update the utility before automatic servicing\.?', '$1 is too old to update this PC by itself. Update $1, then run the updates again.'
    $s = $s -replace 'Verify the utility and review this PC manually\.?', $again
    $s = $s -replace '\b(?:Review|Verify|Check) (?:them |it |drivers |vendor updates |BIOS, firmware, and drivers )?(?:manually|in (?:Dell Command \| Update|Dell Command Update|HP Image Assistant|Lenovo Vantage|the vendor tool))(?: and recheck| and retry|, then recheck)?\.?', $again
    $s = $s -replace '\b(?:Review (?:and retry|the installation and retry|update history, then retry)|Recheck or update it manually)\.?', $again
    $s = $s -replace ';\s*(?:review manually|review vendor results|verify in the vendor tool)\.?', ('. ' + $again)
    $s = $s -replace 'Check the network and Windows Update service, then retry\.?', 'Check the internet connection, restart the PC, then run the updates again.'
    $s = $s -replace ',? then retry\b', ', then run the updates again'
    $s = $s -replace '\bremain for later review', 'are still waiting'
    # Case is kept, so a sentence still starts with a capital.
    $s = $s -creplace '\bRun setup again to retry\b', 'Run the updates again'
    $s = $s -creplace '\bRun setup again\b', 'Run the updates again'
    $s = $s -creplace '\brun setup again\b', 'run the updates again'
    $s = $s -replace '(?:,|;)? then Recheck\b', ', then run the updates again'
    $s = $s -replace '\b(?:and|then|or) recheck\b', 'and run the updates again'
    $s = $s -creplace '\bRecheck\b', 'Run the updates again'
    $s = $s -creplace '\brecheck\b', 'run the updates again'
    $s = $s -replace '\b(?:AutoInstallable|eligible) ', ''
    $s = $s -replace '\bSoftPaqs?\b', 'updates'
    $s = $s -replace '\brecommendations\b', 'updates'
    $s = $s -replace '\bClick-to-Run(?: Office)?\b', 'Office'
    # update(s): the right form for its number.
    $s = [regex]::Replace($s, '\b(\d+) ((?:[A-Za-z-]+ )?[A-Za-z-]+)\(s\)', { param($m) $m.Groups[1].Value + ' ' + $m.Groups[2].Value + $(if ($m.Groups[1].Value -eq '1') { '' } else { 's' }) })
    $s = $s -replace '([A-Za-z])\(s\)', '$1s'
    $s = $s -replace '; 1 need attention', '; 1 needs attention'
    $s = $s -replace ';\s+run the updates again', '. Run the updates again'
    # No space before a mark that ends a clause (".NET" keeps its space).
    $s = $s -replace '\s+([.,;:])(?=\s|$)', '$1'
    $s = $s -replace '\.(?:\s*\.)+', '.'
    $s = $s -replace '\s{2,}', ' '
    $s = $s.Trim()
    # (not a name such as iTunes)
    if ($s -cmatch '^[a-z](?![A-Z])') { $s = $s.Substring(0, 1).ToUpperInvariant() + $s.Substring(1) }
    return $s
}

function Test-Admin {
    try {
        $p = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
        return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch { return $false }
}

# ---------------------------------------------------------------- internet --

$NetLostWords = 'This PC lost its internet connection. Connect it and run the update step again.'
# A copied script that ended part-way, its last line only progress.
$StoppedWords = 'It stopped before it finished. Restart the PC, then run the update step again.'
# Windows' and winget's "no connection" error codes.
$NetCodes = '(?i)0x8024402C|0x80072EE7|0x80072EFD|0x80072EFE|0x80072EE2|0x80240438|0x8024401C|-2147012889|-2147012867|-2147012894|-2147012866|-1978334969'

# Starts a check of the internet, without waiting for it: Windows' own test page and, where that
# is blocked (some ad blockers do), Microsoft's website. It runs in the background: looking up an
# address can hold its thread for many seconds when the internet is down.
function Start-NetCheck {
    $urls = @('http://www.msftconnecttest.com/connecttest.txt', 'https://www.microsoft.com/')
    if ($env:QAC_NET_URL) { $urls = $env:QAC_NET_URL.Split('|') }
    $c = @{ ps = [powershell]::Create(); run = $null; until = (Get-Date).AddSeconds(8) }
    [void]$c.ps.AddScript({
        param($Urls)
        $tls = [Net.ServicePointManager]::SecurityProtocol
        if ([int]$tls -ne 0) { [Net.ServicePointManager]::SecurityProtocol = $tls -bor [Net.SecurityProtocolType]::Tls12 }
        foreach ($url in $Urls) {
            # A public network's sign-in page can answer for any address, but not over https.
            $secure = $url -like 'https:*'
            try {
                $q = [Net.WebRequest]::Create($url)
                $q.CachePolicy = New-Object Net.Cache.RequestCachePolicy([Net.Cache.RequestCacheLevel]::NoCacheNoStore)
                $q.Timeout = 3000
                if ($secure) { $q.Method = 'HEAD' }
                $a = $q.GetResponse()
                try { $text = (New-Object IO.StreamReader($a.GetResponseStream())).ReadToEnd() } finally { $a.Close() }
                if ($secure -or $text -match 'Microsoft Connect Test') { return $true }
            } catch {
                # A refusal is an answer too (407 is the network's own).
                $no = $_.Exception.InnerException.Response
                if ($secure -and $no -and [int]$no.StatusCode -ne 407) { return $true }
            }
        }
        return $false
    }).AddArgument($urls)
    try { $c.run = $c.ps.BeginInvoke() } catch {}
    return $c
}

# $null while the check is still running; then whether this PC is online.
function Get-NetCheck($Check) {
    if (-not $Check.run) { return $false }
    if (-not $Check.run.IsCompleted) {
        if ((Get-Date) -lt $Check.until) { return $null }
        try { [void]$Check.ps.BeginStop($null, $null) } catch {}
        return $false
    }
    try { return [bool]@($Check.ps.EndInvoke($Check.run))[-1] } catch { return $false } finally { $Check.ps.Dispose() }
}

# (After "Go on anyway" in UpdateWindow.ps1 the PC counts as online: the network blocks only this check.)
function Test-Internet {
    if ($global:QacCoreUpd.NetAnyway) { return $true }
    $c = Start-NetCheck
    while ($null -eq ($ok = Get-NetCheck $c)) { Start-Sleep -Milliseconds 100 }
    return $ok
}

# ------------------------------------------------------------------ winget --

# Where winget is: the App Installer
# package's own folder (newest version), which works from any administrator account; then the
# usual command. The update step runs as administrator, and winget's usual shortcut (in the
# person's own AppData\Local\Microsoft\WindowsApps) and anything else on Path can be replaced by
# any program they run: as administrator only the App Installer's folder under Program Files is
# used (only administrators can change it), and only a winget.exe signed by Microsoft (as
# Assess-Windows.ps1 Find-Winget).
function Find-Winget {
    $isAdmin = Test-Admin
    $signed = {
        param([string]$Exe)
        try {
            if (-not [IO.File]::Exists($Exe)) { return $false }
            $sig = Get-AuthenticodeSignature -FilePath $Exe -ErrorAction Stop
            return ($sig.Status -eq 'Valid' -and "$($sig.SignerCertificate.Subject)" -match 'O=Microsoft Corporation')
        } catch { return $false }
    }
    $apps = [IO.Path]::GetFullPath([IO.Path]::Combine("$env:ProgramFiles", 'WindowsApps')).TrimEnd('\') + '\'
    foreach ($all in @($true, $false)) {
        if ($all -and -not $isAdmin) { continue }
        try {
            if ($all) { $pk = @(Get-AppxPackage -AllUsers -Name 'Microsoft.DesktopAppInstaller' -ErrorAction Stop) }
            else { $pk = @(Get-AppxPackage -Name 'Microsoft.DesktopAppInstaller' -ErrorAction Stop) }
            $pk = @($pk | Where-Object { $_.PackageFamilyName -eq 'Microsoft.DesktopAppInstaller_8wekyb3d8bbwe' -and "$($_.InstallLocation)" -ne '' } |
                Sort-Object @{ Expression = { try { [version]"$($_.Version)" } catch { [version]'0.0' } } } -Descending)
            foreach ($p in $pk) {
                $exe = [IO.Path]::GetFullPath([IO.Path]::Combine([string]$p.InstallLocation, 'winget.exe'))
                if ($isAdmin) {
                    if ($exe.StartsWith($apps, [StringComparison]::OrdinalIgnoreCase) -and (& $signed $exe)) { return $exe }
                } elseif ([IO.File]::Exists($exe)) { return $exe }
            }
        } catch {}
    }
    # The newest App Installer folder, when the package list is not available.
    try {
        $dirs = @([IO.Directory]::GetDirectories($apps, 'Microsoft.DesktopAppInstaller_*_8wekyb3d8bbwe'))
        [Array]::Sort($dirs, [StringComparer]::OrdinalIgnoreCase)
        [Array]::Reverse($dirs)
        foreach ($d in $dirs) {
            $exe = [IO.Path]::Combine($d, 'winget.exe')
            if (& $signed $exe) { return $exe }
        }
    } catch {}
    if ($isAdmin) { return $null }
    # Not administrator: the person's own winget, which runs with their own rights only.
    try {
        $c = @(Get-Command 'winget.exe' -CommandType Application -ErrorAction Stop)
        if ($c.Count -gt 0 -and $c[0].Definition) { return $c[0].Definition }
    } catch {}
    $p = [IO.Path]::Combine("$env:LOCALAPPDATA", 'Microsoft\WindowsApps\winget.exe')
    if ("$env:LOCALAPPDATA" -ne '' -and [IO.File]::Exists($p)) { return $p }
    return $null
}

# Whether winget answers.
function Test-WingetWorks([string]$Exe) {
    if (-not $Exe) { return $false }
    $r = Invoke-Quiet $Exe '--version' 30
    return (-not $r.timedOut -and $r.code -eq 0)
}

# The rows of winget's table(s), read from the right (names have spaces; ids and versions do
# not). The same reader as in Assess-Windows.ps1. Older winget versions cut long names, ids and
# versions short with an ellipsis; those rows are kept (Get-WingetUpdates finds the full id).
function Read-WingetTable([string]$Text) {
    $list = New-Object System.Collections.ArrayList
    $cut = [string][char]0x2026
    $idRe = '^[A-Za-z0-9][A-Za-z0-9_.+\-]*(\.[A-Za-z0-9_.+\-]+|' + $cut + ')$'
    $verRe = '^[A-Za-z0-9_.+\-]*\d[A-Za-z0-9_.+\-]*( \(\d+\)?)?' + $cut + '?$'
    $inTable = $false
    foreach ($raw in ($Text -split "`n")) {
        $line = $raw.TrimEnd("`r")
        $cr = $line.LastIndexOf("`r")
        if ($cr -ge 0) { $line = $line.Substring($cr + 1) }
        if ($line -match '^-{10,}\s*$') { $inTable = $true; continue }
        if (-not $inTable) { continue }
        if ($line.Trim() -eq '') { $inTable = $false; continue }
        # A version with its build number, "6.0.4 (38135)", is one column.
        $t = @(($line.Trim() -replace ('\s+(\(\d+(?:\)|' + $cut + '))(?=\s|$)'), ([string][char]1 + '$1')) -split '\s+' | ForEach-Object { $_.Replace([char]1, ' ') })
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

# How many installed programs winget could not tell the version of. It leaves them out of its
# table and names its own switch for them in that line, whatever the language.
function Get-UnknownCount([string]$Text) {
    if ($Text -match '(\d+)[^\r\n]*--include-unknown') { return [int]$Matches[1] }
    return 0
}

# Full winget ids of the installed programs winget knows ("winget export" never cuts them short).
function Get-WingetFullIds {
    $U = $global:QacCoreUpd
    $f = [IO.Path]::Combine([IO.Path]::GetTempPath(), 'qac-winget-' + [guid]::NewGuid().ToString('N') + '.json')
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
    $U = $global:QacCoreUpd
    if ($U.AppUpdatesFile) {
        $text = [IO.File]::ReadAllText($U.AppUpdatesFile)
        $rows = Read-WingetTable $text
        return @{ ok = $true; list = @($rows); unknown = (Get-UnknownCount $text) }
    }
    if (-not $U.Winget) { return @{ ok = $false; list = @() } }
    Say '  Asking winget which programs have newer versions...'
    $r = Invoke-Quiet $U.Winget 'upgrade --source winget --accept-source-agreements --disable-interactivity' 180
    if ($r.timedOut) { return @{ ok = $false; list = @() } }
    # "Nothing to update" has its own exit codes. A source it could not read is a failed check: winget says so
    # in every language with that source's name at the end, or the command 'source reset'.
    $code = ConvertTo-Signed $r.code
    $failed = (@(0, -1978335189, -1978335212) -notcontains $code) -or "$($r.out)" -match '(?m)source reset|[:.\uFF1A]\W*winget\W*$'
    # Read-WingetTable returns its list as one object: wrapping it in @() would make a list of
    # one list, and every row would then be read as all of them at once.
    $rows = Read-WingetTable $r.out
    # A cut-short id is matched to the one full id it starts with;
    # with no single match the program is not updated by winget.
    $cut = [string][char]0x2026
    if (@($rows | Where-Object { "$($_.id)".EndsWith($cut) }).Count -gt 0) {
        $full = @(Get-WingetFullIds)
        $taken = @{}
        foreach ($x in $rows) { if (-not "$($x.id)".EndsWith($cut)) { $taken["$($x.id)".ToLower()] = $true } }
        foreach ($x in $rows) {
            if (-not "$($x.id)".EndsWith($cut)) { continue }
            $pre = $x.id.Substring(0, $x.id.Length - 1)
            $m = @($full | Where-Object { $_.StartsWith($pre, [StringComparison]::OrdinalIgnoreCase) -and -not $taken.ContainsKey($_.ToLower()) })
            # Two programs with one cut-short id (Visual C++ x64 and x86): the one whose last part
            # ("x64") is a word in winget's name for it.
            if ($m.Count -gt 1) {
                $nm = "$($x.name)".ToLower()
                $byWord = @($m | Where-Object { $seg = $_.Split('.')[-1].ToLower(); $seg.Length -ge 2 -and $nm -match ('(^|[^a-z0-9])' + [regex]::Escape($seg) + '([^a-z0-9]|$)') })
                if ($byWord.Count -eq 1) { $m = $byWord }
            }
            if ($m.Count -eq 1) { $x.id = $m[0]; $taken[$m[0].ToLower()] = $true } else { $x.id = '' }
        }
    }
    # One whose id could not be told is still listed (the report names its update too), without an
    # id: it is not updated by winget here.
    $list = @($rows)
    return @{ ok = (-not $failed -or $list.Count -gt 0); list = $list; unknown = (Get-UnknownCount $r.out) }
}

# A winget id in the form that is accepted, or $null.
function Get-SafeWingetId($Id) {
    $s = "$Id".Trim()
    if ($s -match '^[A-Za-z0-9][A-Za-z0-9._+-]{0,127}$') { return $s }
    return $null
}

# How winget's exit codes are read: which mean nothing needed
# doing, which are worth one more try after the other programs, and what each failure means.
$WG_NO_CHANGE = @{
    '-1978335189' = 'Already up to date'                                    # 0x8A15002B
    '-1978335135' = 'Already installed'                                     # 0x8A150061
    '-1978334963' = 'Another version is already installed'                  # 0x8A15010D
    '-1978335153' = 'The version winget offers is not newer'                # 0x8A15004F
    '-1978334962' = 'A newer version is already installed'                  # 0x8A15010E
    '-1978335090' = 'The newer version is another kind of installer'        # 0x8A15008E
}
# The same answers while a newer version is out: winget has none it can install here.
$NoUpdateHere = 'It cannot be updated from here. Update it from inside the program, or from its maker''s website.'
$WG_RETRY = @(-1978335226, -1978335224, -1978335173, -1978335168, -1978335163, -1978335157, -1978335125, -1978335123,
    -1978335098, -1978334975, -1978334974, -1978334973, -1978334972, -1978334969, -1978334959, 1618)
$WG_MESSAGES = @{
    '-1978335230' = 'winget did not accept the command. Update App Installer from the Microsoft Store, then try again.'
    '-1978335226' = 'Its installer reported an error. Restart the PC and try again, or update it from its maker''s website.'
    '-1978335224' = 'The download failed. Check the internet connection, then try again.'
    '-1978335216' = 'winget has no installer for this version of Windows, this kind of install or this language.'
    '-1978335215' = 'The download was not the one expected, so it was not run. Get it from its maker''s website, or try again in a few days.'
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
    if ($c -eq -2147012721) { return @{ kind = 'fail'; message = 'The date or time on this PC looks wrong. Set it in Settings, under Time & language, then run the updates again.' } }   # 0x80072F8F
    if ("$c" -match $NetCodes -or ('0x{0:X8}' -f $c) -match $NetCodes) { return @{ kind = 'retry'; message = $NetLostWords } }
    if ($c -eq 3010 -or $c -eq 1641 -or $c -eq -1978334967) { return @{ kind = 'restart'; message = '' } }   # 0x8A150109
    if ($WG_NO_CHANGE.ContainsKey("$c")) { return @{ kind = 'nochange'; message = $WG_NO_CHANGE["$c"] } }
    # A web error from its download: winget gives the web status as 0x8019xxxx (404 is 0x80190194).
    if (('0x{0:X8}' -f $c) -match '^0x8019([0-9A-F]{4})$') {
        $st = [Convert]::ToInt32($Matches[1], 16)
        if ($st -eq 404 -or $st -eq 410) { return @{ kind = 'fail'; message = 'Its maker no longer offers this download. Update it from the maker''s website, or remove it.' } }
        if ($st -eq 429 -or $st -ge 500) { return @{ kind = 'retry'; message = 'Its maker''s download site is busy. Try again later.' } }
        return @{ kind = 'fail'; message = 'Its download could not be reached. Try again later.' }
    }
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
    $me = $global:QacCoreUpd.MySid
    if ($me -and -not $seen.ContainsKey($me)) { $roots += @{ path = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'; scope = 'user'; sid = $me } }
    return $roots
}

# The values of an uninstall entry, or $null when it is gone. A number that a program saved in the wrong
# size stops Get-ItemProperty: then the values are read one by one.
function Get-EntryValues([string]$Path) {
    try { return Get-ItemProperty -LiteralPath $Path -ErrorAction Stop } catch {}
    try {
        $key = Get-Item -LiteralPath $Path -ErrorAction Stop
        $v = @{}
        foreach ($n in $key.GetValueNames()) { $v[$n] = $key.GetValue($n) }
        return $v
    } catch { return $null }
}

# Whether a registry path is one of the uninstall entries this step reads.
function Test-UninstallKey([string]$Key) {
    return ($Key -match '^HKLM:\\SOFTWARE\\(WOW6432Node\\)?Microsoft\\Windows\\CurrentVersion\\Uninstall\\[^\\]+$' -or
        $Key -match '^Registry::HKEY_USERS\\S-1-(5-21|12-1)-[\d-]+\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\[^\\]+$' -or
        $Key -match '^HKCU:\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\[^\\]+$')
}

# An account's own folder (C:\Users\Pat), or '' when it is not known.
function Get-ProfileFolder([string]$Sid) {
    try { return [Environment]::ExpandEnvironmentVariables("$((Get-ItemProperty -LiteralPath ('HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\' + $Sid) -ErrorAction Stop).ProfileImagePath)") } catch { return '' }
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
$KeepNames = '^(Microsoft Edge|Microsoft Edge WebView2 Runtime|Microsoft Edge Update|Microsoft Update Health Tools|Windows Driver Package - .*|Microsoft GameInput|.*Compatibility (Fix )?Database.*|(Security )?Update for (Microsoft Windows|Windows|x64-based Windows).*)$'
# Drivers and runtimes: they can be removed, with a warning.
$NeededNames = '(?i)(Visual C\+\+ .*Redistributable|^Microsoft \.NET|^Microsoft Windows Desktop Runtime|^Microsoft ASP\.NET Core|DirectX|Visual Studio .*Runtime|Driver|Chipset|Realtek|^Intel|NVIDIA|^AMD |Synaptics|^ELAN|Bluetooth|Thunderbolt|Management Engine|Serial IO|Rapid Storage|Precision Touchpad)'

# A Windows compatibility database (sdbinst), by how it is uninstalled.
function Test-SystemPart([string]$Uninstall, [string]$KeyName) {
    return ($Uninstall -match '(?i)sdbinst(\.exe)?"?\s' -or $KeyName -match '(?i)\.sdb$')
}

function Get-InstalledPrograms {
    $U = $global:QacCoreUpd
    $list = @()
    if ($U.AppsFile) {
        # PowerShell 5.1 passes a parsed JSON array on as one object; a variable unrolls it.
        $parsed = (Get-Content -LiteralPath $U.AppsFile -Raw -Encoding UTF8) | ConvertFrom-Json
        foreach ($a in $parsed) {
            $test = @{ UninstallString = "$($a.uninstall)"; QuietUninstallString = "$($a.quiet)"; WindowsInstaller = $(if ($a.msi) { 1 } else { 0 }); Inno = $false
                KeyName = $(if ($a.msi) { "$($a.msi)" } elseif ($a.keyName) { "$($a.keyName)" } else { 'test' }); InstallLocation = "$($a.location)"; DisplayIcon = "$($a.icon)"; DisplayVersion = "$($a.version)"
                Publisher = "$($a.publisher)"; NoRemove = [int][bool]$a.noRemove; Real = [bool]$a.real }
            $sid = $null
            if ($a.account) { $sid = 'S-1-5-21-0-0-0-1001' }
            $list += @{ name = "$($a.name)"; version = "$($a.version)"; publisher = "$($a.publisher)"; scope = $(if ($a.scope) { "$($a.scope)" } else { 'machine' })
                sid = $sid; owner = "$($a.account)"; key = $null; test = $test; system = (Test-SystemPart $test.UninstallString $test.KeyName); canRemove = ("$($a.uninstall)$($a.quiet)$($a.msi)" -ne '' -and -not $a.noRemove) }
        }
        return $list
    }
    $seen = @{}
    foreach ($root in @(Get-UninstallRoots)) {
        if (-not (Test-Path -LiteralPath $root.path -ErrorAction SilentlyContinue)) { continue }
        foreach ($key in @(Get-ChildItem -LiteralPath $root.path -ErrorAction SilentlyContinue)) {
            $p = Get-EntryValues $key.PSPath
            if (-not $p) { continue }
            $name = Format-CleanText $p.DisplayName
            if ($name -eq '') { continue }
            if ($p.SystemComponent -eq 1) { continue }
            # Updates of other programs, and this app itself: its uninstaller does not run while it is open. (Not in
            # one account's list, which that account can write: winget takes all of those for programs.)
            if (-not $root.sid -and ($p.ParentKeyName -or "$($p.ReleaseType)" -match 'Update|Hotfix' -or $key.PSChildName -eq 'QACComputerUpdater')) { continue }
            $k = ($name + '|' + $root.sid).ToLower()
            if ($seen.ContainsKey($k)) { continue }
            $seen[$k] = $true
            $canRemove = ("$($p.UninstallString)$($p.QuietUninstallString)".Trim() -ne '' -and $p.NoRemove -ne 1)
            $list += @{ name = $name; version = (Format-CleanText $p.DisplayVersion); publisher = (Format-CleanText $p.Publisher); scope = $root.scope
                sid = $root.sid; owner = $(if ($root.sid) { Get-AccountName $root.sid } else { '' }); key = ($root.path + '\' + $key.PSChildName); test = $null; canRemove = $canRemove
                system = (Test-SystemPart "$($p.UninstallString)" $key.PSChildName) }
        }
    }
    return @($list | Sort-Object { $_.name })
}

# winget from before 1.4 refuses --disable-interactivity with this code: the same command without it, or
# nothing. (Its input is closed, so it cannot wait for an answer.)
function Get-OldWingetCommand([string]$Arguments, $Code) {
    $quiet = ' --disable-interactivity'
    if ((ConvertTo-Signed $Code) -eq -1978335230 -and $Arguments.Contains($quiet)) { return $Arguments.Replace($quiet, '') }
}

# Runs a program with no window and returns @{ code; out; timedOut }. Its
# output is read for at most 10 seconds after it ends: a helper it leaves running (an app an
# installer starts, a copy of an uninstaller) can hold the output open for ever.
function Invoke-Quiet([string]$Exe, [string]$Arguments, [int]$TimeoutSec) {
    $r = @{ code = $null; out = ''; timedOut = $false }
    $p = $null
    $t0 = Get-Date
    Write-UpdLogRun $Exe $Arguments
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
        $how = ''
        if ($r.timedOut) { $how = 'Stopped: it ran past its time limit (' + $TimeoutSec + ' s)' } elseif ($null -eq $r.code) { $how = 'Could not run it' }
        Write-UpdLogEnd $r.code $t0 $how $r.out
    }
    $old = Get-OldWingetCommand $Arguments $r.code
    if ($old) { return Invoke-Quiet $Exe $old $TimeoutSec }
    return $r
}

# ----------------------------------------------------------- program review --

# "1.10.2" against "1.9": numbers compared part by part, like the app's engine.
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

# The app's rules about programs (collect/rules.json, made from the knowledge base, kb.js), or $null
# without that file. Read once.
function Get-ProgramRules {
    $U = $global:QacCoreUpd
    if (-not $U.Rules) {
        $file = [IO.Path]::Combine($U.ScriptDir, 'rules.json')
        if ([IO.File]::Exists($file)) { $U.Rules = [IO.File]::ReadAllText($file, $U.Utf8) | ConvertFrom-Json }
    }
    return $U.Rules
}

# Microsoft's one-time tools for moving to another Windows, by name or by winget's id: never an update.
function Test-UpgradeTool([string]$Name, [string]$Id = '') {
    $t = (Get-ProgramRules).upgradeTools
    return [bool]($t -and ($Name -match $t.re -or @($t.ids) -contains $Id))
}

# The programs the app's check would question, by the same rules:
# lower-case name -> @{ kind = pup|remote|old|flag|unknown; verdict = remove|ask|update; why }.
function Get-ProgramReview($Apps) {
    $out = @{}
    $rules = Get-ProgramRules
    if (-not $rules) { return $out }
    $push = {
        param($app, $kind, $verdict, $why)
        $k = $app.name.ToLower()
        if (-not $out.ContainsKey($k)) { $out[$k] = @{ kind = $kind; verdict = $verdict; why = $why } }
    }
    foreach ($a in $Apps) { if (Test-UpgradeTool $a.name) { & $push $a 'flag' 'remove' (ConvertTo-Sentence $rules.upgradeTools.why) } }
    foreach ($d in $rules.pups) {
        foreach ($a in $Apps) { if ($a.name -match $d.re) { & $push $a 'pup' 'remove' 'Many people do not want this kind of program: it may show ads, change browser settings or push paid upgrades. Keep it if you use it.' } }
    }
    foreach ($d in $rules.remoteTools) {
        foreach ($a in $Apps) { if ($a.name -match $d.re) { & $push $a 'remote' 'ask' 'Helpers and IT companies use programs like this, and so do scammers. If you do not know who put it there, uninstall it.' } }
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
    # The virus protection Windows Security Center names (Malwarebytes, Norton, ...) is known: not a
    # program to ask about, as in the app's check (engine.js appReview).
    $av = @(Get-AntivirusNames)
    foreach ($a in $Apps) {
        if (Test-AntivirusProgram $a.name $av) { continue }
        $hit = $null
        foreach ($f in $rules.appFlags) { if ($a.name -match $f.re) { $hit = $f; break } }
        if ($hit) { & $push $a 'flag' $hit.verdict (ConvertTo-Sentence $hit.why) }
        elseif ("$($a.publisher)".Trim() -eq '' -and $a.name -notmatch '^microsoft\b') { & $push $a 'unknown' 'ask' 'No maker is listed, so it is not clear where it came from.' }
    }
    return $out
}

# The names of the virus protection Windows Security Center knows, lower-case (not Defender, which
# is part of Windows). Read once; tests set AntivirusNames.
function Get-AntivirusNames {
    $U = $global:QacCoreUpd
    if ($null -eq $U.AntivirusNames) {
        $names = @()
        try { foreach ($p in @(Get-CimInstance -Namespace 'root\SecurityCenter2' -ClassName AntiVirusProduct -ErrorAction Stop)) { $names += "$($p.displayName)" } } catch {}
        $U.AntivirusNames = $names
    }
    return @(@($U.AntivirusNames) | ForEach-Object { "$_".ToLower().Trim() } | Where-Object { $_.Length -ge 3 -and $_ -notmatch 'defender' })
}
# Whether a program is one of them: its name starts with one (Malwarebytes version 5.2), or is the
# same name but for spaces and marks.
function Test-AntivirusProgram([string]$Name, $Names) {
    $n = "$Name".ToLower().Trim()
    $plain = $n -replace '[^a-z0-9]', ''
    foreach ($v in @($Names)) {
        if ($n.StartsWith($v, [StringComparison]::Ordinal)) { return $true }
        if ($plain -and $plain -eq ($v -replace '[^a-z0-9]', '')) { return $true }
    }
    return $false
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
    $dir = [IO.Path]::Combine($global:QacCoreUpd.AppRoot, 'Windows 11')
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

# What is asked of Windows directly, compiled once. QacCore.Front: while the updates run, it brings the
# windows that installers and uninstallers open to the front. (Windows lets only the program the person
# is using do that by itself; these are started from here, so their windows opened behind this app.)
# UpdateWindow.ps1 uses it. If it does not compile, the updates run without it. QacCore.Bin: a folder to the
# Recycle Bin (Remove-ProgramByHand). QacCore.Exact: what a key or a shortcut really is.
if (-not ('QacCore.Native' -as [type])) {
    $nativeMembers = '[DllImport("kernel32.dll")] public static extern bool IsProcessorFeaturePresent(uint feature);' +
        '[DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint flags);' +
        '[DllImport("mdmregistration.dll")] static extern int IsDeviceRegisteredWithManagement(out bool registered, int size, IntPtr upn);' +
        'public static bool Enrolled { get { bool registered; IsDeviceRegisteredWithManagement(out registered, 0, IntPtr.Zero); return registered; } }' +
        # (Windows forgets the request when the thread that made it ends.)
        'public static void StayAwakeFor(int minutes) { new System.Threading.Thread(delegate() { SetThreadExecutionState(0x80000001); System.Threading.Thread.Sleep(minutes * 60000); }) { IsBackground = true }.Start(); }'
    try {
        Add-Type -ErrorAction Stop -TypeDefinition (@'
using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
namespace QacCore {
public static class Native {
@NATIVE@
}

// What one look sees (a process, a window, all of it) and, once decided, what comes of it.
public class FrontProcess {
    public int Id, Parent;
    public long Start;                 // 0: Windows does not say
    public string Name = "", File = "";   // File: with its folder; nothing when Windows does not say
    public int Member;                 // 2: of the run, 1: perhaps (who started it is not known), 0: not
    public int Step;                   // the step it came with
    public bool Updating;              // which updates a program
    internal bool Placed;
    internal FrontProcess Copy() { FrontProcess c = (FrontProcess)MemberwiseClone(); c.Placed = false; return c; }
}
public class FrontWindow {
    public IntPtr Handle;
    public int Process, Left, Top, Right, Bottom;
    public bool Visible, Minimized, Cloaked, Tool, NoActivate, Topmost, Hung;
    public bool Old, Seen;             // open before the run; brought forward already (or in front by itself)
    public int Lifts;
    public string Do = "";             // focus, show, lift, or nothing
    internal FrontWindow Copy() { return (FrontWindow)MemberwiseClone(); }
}
public class FrontView {
    public FrontProcess[] Processes = new FrontProcess[0];
    public FrontWindow[] Windows = new FrontWindow[0];     // the highest on the screen first
    public int App, Scheduler, Step, InFrontProcess;
    public IntPtr AppWindow, InFront;
    public long Since;
    public string Asked = " ";         // what the Task Scheduler was asked to start
    public string Homes = "";          // where the programs being updated are installed
    public bool Updating;              // this step updates a program
    public bool Typing;                // the person is typing in the app
    public int Open;                   // how many windows the installer of this step has open
}

public static class Front {
    const int Perhaps = 1, Full = 2, MostLifts = 3;
    const long Slack = 20000000;       // 2 seconds
    const string Never = " explorer dwm sihost shellexperiencehost startmenuexperiencehost searchhost searchapp searchui textinputhost" +
        " shellhost applicationframehost systemsettings lockapp logonui consent taskmgr runtimebroker conhost openconsole" +
        " windowsterminal notepad ";
    const string Browsers = " msedge chrome firefox brave opera vivaldi iexplore browser duckduckgo librewolf waterfox whale arc" +
        " chromium avastbrowser avgbrowser ccleanerbrowser ";
    static readonly string[] InstallerNames = { "setup", "install", "unins", "update", "upgrade", "remove", "redist", ".tmp", "winget" };

    public static bool Typing;         // set before a look: the person is typing in the app

    static FrontView last;             // the look before; null: no run
    static IntPtr window;
    static int app, scheduler, step;
    static bool updating;
    static long since;
    static volatile string asked = " ", homes = "";

    // The run starts: what is running and open now is not its own.
    public static void Begin(IntPtr appWindow) {
        End();
        try {
            GetWindowThreadProcessId(appWindow, out app);
            if (app == 0) { return; }
            window = appWindow;
            since = DateTime.UtcNow.ToFileTimeUtc();
            scheduler = SchedulerId();
            FrontView v = Decide(See(), null);
            foreach (FrontWindow w in v.Windows) { w.Old = w.Visible; w.Seen = false; }
            last = v;
        } catch (Exception) { }
    }

    // The next step; whether it updates a program.
    public static void Step(bool updates) { step++; updating = updates; }

    // A scheduled task of the run is about to start this program (Invoke-AsUser). Nothing else that the
    // Task Scheduler starts is of the run.
    public static void Asked(string file) { asked += Bare(Path.GetFileName(file)) + " "; }

    // The folder of a program that is about to be updated (Invoke-ProgramUpdate): what starts from there
    // is the program, not its installer.
    public static void Home(string folder) { homes += folder.ToLowerInvariant() + "\\|"; }

    public static void End() { last = null; app = scheduler = step = 0; updating = false; asked = " "; homes = ""; }

    // One look, about 3 times a second: brings forward what must be, and returns how many windows the
    // installer of this step has open.
    public static int Look() {
        if (last == null) { return 0; }
        try {
            last = Decide(See(), last);
            foreach (string what in new string[] { "lift", "show", "focus" }) {
                // The lowest first, so their order stays.
                for (int i = last.Windows.Length - 1; i >= 0; i--) {
                    FrontWindow w = last.Windows[i];
                    if (w.Do != what) { continue; }
                    // Above every window, but not kept there; never waiting for the program it belongs to.
                    // (One that keeps itself above the others may have just stopped that: only to the top.)
                    SetWindowPos(w.Handle, new IntPtr(w.Topmost ? 0 : -1), 0, 0, 0, 0, 0x4013);
                    if (!w.Topmost) { SetWindowPos(w.Handle, new IntPtr(-2), 0, 0, 0, 0, 0x4013); }
                    if (what == "focus") { SetForegroundWindow(w.Handle); }
                }
            }
            return last.Open;
        } catch (Exception) { return 0; }
    }

    // Which processes belong to the run, and what to do with each window. It asks Windows nothing: all it
    // goes by is what this look sees and the answer to the look before. Returns a new view.
    public static FrontView Decide(FrontView now, FrontView before) {
        FrontView v = new FrontView();
        v.App = now.App; v.Scheduler = now.Scheduler; v.Step = now.Step; v.InFrontProcess = now.InFrontProcess;
        v.AppWindow = now.AppWindow; v.InFront = now.InFront; v.Since = now.Since; v.Typing = now.Typing;
        v.Asked = now.Asked; v.Homes = now.Homes; v.Updating = now.Updating;
        v.Processes = Array.ConvertAll<FrontProcess, FrontProcess>(now.Processes, delegate(FrontProcess x) { return x.Copy(); });
        v.Windows = Array.ConvertAll<FrontWindow, FrontWindow>(now.Windows, delegate(FrontWindow x) { return x.Copy(); });
        Dictionary<int, FrontProcess> here = new Dictionary<int, FrontProcess>(), was = new Dictionary<int, FrontProcess>();
        Dictionary<IntPtr, FrontWindow> had = new Dictionary<IntPtr, FrontWindow>();
        foreach (FrontProcess p in v.Processes) { here[p.Id] = p; }
        if (before != null) {
            foreach (FrontProcess p in before.Processes) { was[p.Id] = p; }
            foreach (FrontWindow w in before.Windows) { had[w.Handle] = w; }
        }
        foreach (FrontProcess p in v.Processes) { Place(p, v, here, before == null ? null : was); }

        bool appInFront = v.AppWindow != IntPtr.Zero && v.InFront == v.AppWindow;
        FrontWindow own = null, first = null;     // the app's window, once it is reached; the highest new one
        foreach (FrontWindow w in v.Windows) {
            FrontWindow k;
            FrontProcess p;
            w.Do = "";
            // (One that was hidden and shows again counts as new.)
            if (had.TryGetValue(w.Handle, out k) && k.Process == w.Process) { w.Old = k.Old; w.Seen = k.Seen && w.Visible; w.Lifts = k.Lifts; }
            if (w.Handle == v.AppWindow) { own = w; }
            if (w.Old || !here.TryGetValue(w.Process, out p) || p.Member == 0) { continue; }
            if (!w.Visible || w.Cloaked || w.Tool || w.NoActivate) { continue; }
            if (!w.Minimized && (w.Right - w.Left < 100 || w.Bottom - w.Top < 60)) { continue; }
            bool current = p.Member == Full && p.Step == v.Step;
            if (current) { v.Open++; }
            if (w.Minimized || w.Hung) { continue; }
            if (!w.Seen) {
                w.Seen = true;
                if (w.Process == v.InFrontProcess) { continue; }
                w.Do = "show";
                if (first == null) { first = w; }
            } else if (current && w.Lifts < MostLifts && appInFront && own != null && Covers(own, w)) {
                w.Lifts++;
                w.Do = "lift";
            }
        }
        // The keyboard goes there only from the app itself: never from what the person is typing.
        if (first != null && appInFront && !v.Typing) { first.Do = "focus"; }
        return v;
    }

    // Whether a process belongs to the run: once decided, it stays so. (was: the look before; null: the first.)
    static void Place(FrontProcess p, FrontView v, Dictionary<int, FrontProcess> here, Dictionary<int, FrontProcess> was) {
        if (p.Placed) { return; }
        p.Placed = true;
        FrontProcess q = null;
        if (was != null && was.TryGetValue(p.Id, out q) && q.Start == p.Start) { p.Member = q.Member; p.Step = q.Step; p.Updating = q.Updating; return; }
        p.Member = 0;
        p.Step = v.Step;
        p.Updating = v.Updating;
        string name = Bare(p.Name);
        // What the first look finds, with an earlier start, ran before. (Later the PC's clock may be set back.)
        if (p.Id == v.App || p.Start == 0 || was == null && p.Start < v.Since - Slack || Has(Never, name)) { return; }
        // Who started it: by its id, which Windows gives out again, so it must be the older of the two.
        // One that has ended since the look before still counts.
        if (!here.TryGetValue(p.Parent, out q) || q == p || q.Start > p.Start) {
            if (was == null || !was.TryGetValue(p.Parent, out q) || q.Start > p.Start) { q = null; }
        }
        string from = "";
        if (q != null) {
            Place(q, v, here, was);
            from = Bare(q.Name);
            if (from == "explorer") { return; }   // the person started it
            if (q.Id == v.App || q.Id == v.Scheduler && Has(v.Asked, name)) { p.Member = Full; return; }
            if (q.Member != 0 && from != "msiexec") { p.Step = q.Step; p.Updating = q.Updating; }
            if (q.Member != 0 && from == "winget") { p.Member = Full; return; }
        }
        // Not an installer's: the page that one opens in the browser, and a program that starts again after
        // its update (or whose starter is not known).
        bool installer = IsInstaller(name);
        if (Has(Browsers, name) || !installer && (q == null || p.Updating) && IsInstalled(p.File, v.Homes)) { return; }
        if (name == "msiexec" || from == "msiexec") { p.Member = Full; }
        else if (q == null) { p.Member = installer ? Full : Perhaps; }
        else if (q.Member != 0) { p.Member = q.Member == Full || installer ? Full : Perhaps; }
    }

    static bool Has(string names, string name) { return names.Contains(" " + name + " "); }

    // Whether a program is where installed programs are, or in the folder of one being updated; installers
    // run from a folder for temporary files.
    static bool IsInstalled(string file, string homes) {
        string f = file.ToLowerInvariant();
        if (f.Contains("\\temp\\")) { return false; }
        foreach (string home in homes.Split('|')) { if (home != "" && f.StartsWith(home, StringComparison.Ordinal)) { return true; } }
        return f.Contains("\\program files\\") || f.Contains("\\program files (x86)\\") || f.Contains("\\appdata\\");
    }

    static string Bare(string name) {
        string n = name.ToLowerInvariant();
        return n.EndsWith(".exe", StringComparison.Ordinal) ? n.Substring(0, n.Length - 4) : n;
    }

    // (Un_A and Au_: the copies an uninstaller made with NSIS runs as.)
    static bool IsInstaller(string name) {
        foreach (string s in InstallerNames) { if (name.IndexOf(s, StringComparison.Ordinal) >= 0) { return true; } }
        return name.StartsWith("un_", StringComparison.Ordinal) || name.StartsWith("au_", StringComparison.Ordinal);
    }

    // Whether half of the lower window or more is behind the upper one.
    static bool Covers(FrontWindow upper, FrontWindow lower) {
        long w = Math.Min(upper.Right, lower.Right) - Math.Max(upper.Left, lower.Left);
        long h = Math.Min(upper.Bottom, lower.Bottom) - Math.Max(upper.Top, lower.Top);
        return w > 0 && h > 0 && w * h * 2 >= (long)(lower.Right - lower.Left) * (lower.Bottom - lower.Top);
    }

    // ---- what Windows says

    static FrontView See() {
        FrontView v = new FrontView();
        v.App = app; v.AppWindow = window; v.Scheduler = scheduler; v.Since = since; v.Step = step; v.Typing = Typing;
        v.Asked = asked; v.Homes = homes; v.Updating = updating;
        v.InFront = GetForegroundWindow();
        GetWindowThreadProcessId(v.InFront, out v.InFrontProcess);
        List<FrontWindow> windows = new List<FrontWindow>();
        EnumWindows(delegate(IntPtr h, IntPtr x) {
            FrontWindow w = new FrontWindow();
            w.Handle = h;
            GetWindowThreadProcessId(h, out w.Process);
            Info i = new Info();
            i.Size = Marshal.SizeOf(typeof(Info));
            if (GetWindowInfo(h, ref i) && (i.Style & 0x10000000) != 0) {
                int cloaked;
                w.Visible = true;
                w.Minimized = (i.Style & 0x20000000) != 0;
                w.Topmost = (i.ExStyle & 0x8) != 0;
                w.Tool = (i.ExStyle & 0x80) != 0;
                w.NoActivate = (i.ExStyle & 0x8000000) != 0;
                w.Cloaked = DwmGetWindowAttribute(h, 14, out cloaked, 4) == 0 && cloaked != 0;
                w.Hung = IsHungAppWindow(h);
                w.Left = i.Left; w.Top = i.Top; w.Right = i.Right; w.Bottom = i.Bottom;
            }
            windows.Add(w);
            return true;
        }, IntPtr.Zero);
        v.Windows = windows.ToArray();
        Dictionary<int, FrontProcess> known = new Dictionary<int, FrontProcess>();
        if (last != null) { foreach (FrontProcess p in last.Processes) { known[p.Id] = p; } }
        List<FrontProcess> processes = new List<FrontProcess>();
        StringBuilder file = new StringBuilder(1024);
        IntPtr all = CreateToolhelp32Snapshot(2, 0);
        Entry e = new Entry();
        e.Size = Marshal.SizeOf(typeof(Entry));
        for (bool more = Process32First(all, ref e); more; more = Process32Next(all, ref e)) {
            FrontProcess p = new FrontProcess(), k;
            p.Id = e.Id; p.Parent = e.Parent; p.Name = e.Name;
            processes.Add(p);
            // When it started and its file are asked once, not at every look.
            if (known.TryGetValue(p.Id, out k) && k.Parent == p.Parent && k.Name == p.Name) { p.Start = k.Start; p.File = k.File; continue; }
            IntPtr h = OpenProcess(0x1000, false, p.Id);
            if (h == IntPtr.Zero) { continue; }
            long ended, kernel, user;
            GetProcessTimes(h, out p.Start, out ended, out kernel, out user);
            int size = file.Capacity;
            if (QueryFullProcessImageName(h, 0, file, ref size)) { p.File = file.ToString(); }
            CloseHandle(h);
        }
        CloseHandle(all);
        if (processes.Count == 0) { throw new InvalidOperationException(); }   // look again next time
        v.Processes = processes.ToArray();
        return v;
    }

    // The Task Scheduler's process: it starts the programs that run as another account (Invoke-AsUser).
    static int SchedulerId() {
        IntPtr manager = OpenSCManager(null, null, 1), service = OpenService(manager, "Schedule", 4);
        int[] state = new int[9];
        int need;
        bool ok = QueryServiceStatusEx(service, 0, state, 36, out need);
        CloseServiceHandle(service);
        CloseServiceHandle(manager);
        return ok ? state[7] : 0;
    }

    [StructLayout(LayoutKind.Sequential)]
    struct Info { public int Size, Left, Top, Right, Bottom, InLeft, InTop, InRight, InBottom, Style, ExStyle, Status, EdgeX, EdgeY, Kind; }
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct Entry { public int Size, Uses, Id; public IntPtr Heap; public int Module, Threads, Parent, Priority, Flags; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string Name; }
    delegate bool Each(IntPtr h, IntPtr x);
    [DllImport("user32.dll")] static extern bool EnumWindows(Each each, IntPtr x);
    [DllImport("user32.dll")] static extern int GetWindowThreadProcessId(IntPtr h, out int process);
    [DllImport("user32.dll")] static extern bool GetWindowInfo(IntPtr h, ref Info info);
    [DllImport("user32.dll")] static extern bool IsHungAppWindow(IntPtr h);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int t, int flags);
    [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr h, int what, out int value, int size);
    [DllImport("kernel32.dll")] static extern IntPtr CreateToolhelp32Snapshot(int what, int process);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, EntryPoint = "Process32FirstW")] static extern bool Process32First(IntPtr all, ref Entry e);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, EntryPoint = "Process32NextW")] static extern bool Process32Next(IntPtr all, ref Entry e);
    [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(int access, bool inherit, int process);
    [DllImport("kernel32.dll")] static extern bool GetProcessTimes(IntPtr h, out long start, out long end, out long kernel, out long user);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern bool QueryFullProcessImageName(IntPtr h, int how, StringBuilder file, ref int size);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode)] static extern IntPtr OpenSCManager(string machine, string database, int access);
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode)] static extern IntPtr OpenService(IntPtr manager, string name, int access);
    [DllImport("advapi32.dll")] static extern bool QueryServiceStatusEx(IntPtr service, int level, [Out] int[] state, int size, out int need);
    [DllImport("advapi32.dll")] static extern bool CloseServiceHandle(IntPtr h);
}

// A folder to the Recycle Bin, as a whole and never deleted for good: Windows says when it would do that instead (the
// Recycle Bin is off, or the folder is too large for it), and then it is left as it is.
public static class Bin {
    // "kept": it is in the Recycle Bin. "full": that cannot take it. "gone": it went, but is not in there. Else Windows' error
    // (most often something in it is in use), and it is still there.
    public static string Send(string folder) {
        string said = "";
        System.Threading.Thread t = new System.Threading.Thread(delegate() {
            try {
                Sink sink = new Sink();
                IItem item;
                Guid id = typeof(IItem).GUID;
                SHCreateItemFromParsingName(folder, IntPtr.Zero, ref id, out item);
                IOperation op = (IOperation)new Operation();
                op.SetFlags(0x180614);     // to the Recycle Bin, without a window or a question; stop at the first error
                op.Delete(item, sink);
                int result = op.Perform();
                if (sink.Full) said = "full";
                else if (sink.Kept) said = "kept";
                else said = Directory.Exists(folder) ? "0x" + result.ToString("X8") : "gone";
            } catch (Exception e) { said = e.Message; }
        });
        t.SetApartmentState(System.Threading.ApartmentState.STA);
        t.Start();
        t.Join();
        return said;
    }

    class Sink : ISink {
        public bool Full, Kept;
        // Asked before each deletion (again when the folder turns out to be too large). 0x80: to the Recycle Bin.
        public int PreDelete(int how, IntPtr item) { Full = (how & 0x80) == 0; return Full ? unchecked((int)0x80004004) : 0; }
        public int PostDelete(int how, IntPtr item, int result, IntPtr there) { Kept = result >= 0 && there != IntPtr.Zero; return 0; }
        public int Start() { return 0; }
        public int Finish(int result) { return 0; }
        public int PreRename(int how, IntPtr item, IntPtr name) { return 0; }
        public int PostRename(int how, IntPtr item, IntPtr name, int result, IntPtr there) { return 0; }
        public int PreMove(int how, IntPtr item, IntPtr to, IntPtr name) { return 0; }
        public int PostMove(int how, IntPtr item, IntPtr to, IntPtr name, int result, IntPtr there) { return 0; }
        public int PreCopy(int how, IntPtr item, IntPtr to, IntPtr name) { return 0; }
        public int PostCopy(int how, IntPtr item, IntPtr to, IntPtr name, int result, IntPtr there) { return 0; }
        public int PreNew(int how, IntPtr to, IntPtr name) { return 0; }
        public int PostNew(int how, IntPtr to, IntPtr name, IntPtr template, int kind, int result, IntPtr there) { return 0; }
        public int Progress(int all, int done) { return 0; }
        public int ResetTimer() { return 0; }
        public int PauseTimer() { return 0; }
        public int ResumeTimer() { return 0; }
    }

    // IShellItem, IFileOperation and IFileOperationProgressSink: every method, in Windows' order.
    [ComImport, Guid("43826d1e-e718-42ee-bc55-a1e261c37bfe"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IItem { }
    [ComImport, Guid("3ad05575-8857-4850-9277-11b85bdb8e09")]
    class Operation { }
    [ComImport, Guid("947aab5f-0a5c-4c13-b4d6-4bf7836fc9f8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IOperation {
        void Advise(ISink sink, out int cookie);
        void Unadvise(int cookie);
        void SetFlags(int flags);
        void SetMessage(IntPtr text);
        void SetDialog(IntPtr dialog);
        void SetProperties(IntPtr list);
        void SetWindow(IntPtr window);
        void Apply(IntPtr item);
        void ApplyAll(IntPtr items);
        void Rename(IntPtr item, IntPtr name, IntPtr sink);
        void RenameAll(IntPtr items, IntPtr name);
        void Move(IntPtr item, IntPtr to, IntPtr name, IntPtr sink);
        void MoveAll(IntPtr items, IntPtr to);
        void Copy(IntPtr item, IntPtr to, IntPtr name, IntPtr sink);
        void CopyAll(IntPtr items, IntPtr to);
        void Delete(IItem item, ISink sink);
        void DeleteAll(IntPtr items);
        void New(IntPtr to, int kind, IntPtr name, IntPtr template, IntPtr sink);
        [PreserveSig] int Perform();
    }
    [ComImport, Guid("04b0f1a7-9490-44bc-96e1-4296a31252e2"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface ISink {
        [PreserveSig] int Start();
        [PreserveSig] int Finish(int result);
        [PreserveSig] int PreRename(int how, IntPtr item, IntPtr name);
        [PreserveSig] int PostRename(int how, IntPtr item, IntPtr name, int result, IntPtr there);
        [PreserveSig] int PreMove(int how, IntPtr item, IntPtr to, IntPtr name);
        [PreserveSig] int PostMove(int how, IntPtr item, IntPtr to, IntPtr name, int result, IntPtr there);
        [PreserveSig] int PreCopy(int how, IntPtr item, IntPtr to, IntPtr name);
        [PreserveSig] int PostCopy(int how, IntPtr item, IntPtr to, IntPtr name, int result, IntPtr there);
        [PreserveSig] int PreDelete(int how, IntPtr item);
        [PreserveSig] int PostDelete(int how, IntPtr item, int result, IntPtr there);
        [PreserveSig] int PreNew(int how, IntPtr to, IntPtr name);
        [PreserveSig] int PostNew(int how, IntPtr to, IntPtr name, IntPtr template, int kind, int result, IntPtr there);
        [PreserveSig] int Progress(int all, int done);
        [PreserveSig] int ResetTimer();
        [PreserveSig] int PauseTimer();
        [PreserveSig] int ResumeTimer();
    }
    [DllImport("shell32.dll", CharSet = CharSet.Unicode, PreserveSig = false)]
    static extern void SHCreateItemFromParsingName(string path, IntPtr context, ref Guid id, out IItem item);
}

// For what is taken away: only the very thing that was meant, never what a link leads to.
public static class Exact {
    // What Windows itself calls an open key (\REGISTRY\MACHINE\SOFTWARE\...): another name than was asked for when a link led there.
    public static string KeyName(Microsoft.Win32.SafeHandles.SafeRegistryHandle key) {
        byte[] b = new byte[8192];
        int size, said = NtQueryKey(key, 3, b, b.Length, out size);
        if (said != 0) throw new IOException("Windows did not say where this key is: 0x" + said.ToString("X8"));
        return Encoding.Unicode.GetString(b, 4, BitConverter.ToInt32(b, 0));
    }

    // A shortcut's bytes; and the shortcut deleted, when it still has these. The folder can be a person's own, who could make it
    // lead elsewhere meanwhile: so the file is held open, looked at and deleted as the same file.
    public static byte[] Read(string file) { using (FileStream f = Hold(file, 0x80000000)) return All(f); }
    public static void Delete(string file, byte[] was) {
        using (FileStream f = Hold(file, 0x80010000)) {
            if (Convert.ToBase64String(All(f)) != Convert.ToBase64String(was)) throw new IOException("It has changed.");
            int yes = 1;
            if (!SetFileInformationByHandle(f.SafeFileHandle, 4, ref yes, 4)) throw new System.ComponentModel.Win32Exception();
        }
    }
    static FileStream Hold(string file, uint rights) {
        // (0x00200000: a link itself, not what it leads to.)
        Microsoft.Win32.SafeHandles.SafeFileHandle h = CreateFile(file, rights, 7, IntPtr.Zero, 3, 0x00200000, IntPtr.Zero);
        if (h.IsInvalid) throw new System.ComponentModel.Win32Exception();
        StringBuilder real = new StringBuilder(32800);
        int n = GetFinalPathNameByHandle(h, real, real.Capacity, 0);
        if (n == 0 || !string.Equals(real.ToString(), "\\\\?\\" + file, StringComparison.OrdinalIgnoreCase)) { h.Dispose(); throw new IOException("It leads elsewhere."); }
        return new FileStream(h, FileAccess.Read);
    }
    static byte[] All(FileStream f) {
        if (f.Length > 1048576) throw new IOException("It is too large for a shortcut.");
        byte[] b = new byte[(int)f.Length];
        for (int at = 0, n; at < b.Length; at += n) { n = f.Read(b, at, b.Length - at); if (n == 0) throw new EndOfStreamException(); }
        return b;
    }
    [DllImport("ntdll.dll")]
    static extern int NtQueryKey(Microsoft.Win32.SafeHandles.SafeRegistryHandle key, int what, byte[] to, int size, out int needed);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern Microsoft.Win32.SafeHandles.SafeFileHandle CreateFile(string name, uint rights, int share, IntPtr security, int how, int flags, IntPtr template);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern int GetFinalPathNameByHandle(Microsoft.Win32.SafeHandles.SafeFileHandle file, StringBuilder path, int size, int flags);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool SetFileInformationByHandle(Microsoft.Win32.SafeHandles.SafeFileHandle file, int what, ref int info, int size);
}
}
'@.Replace('@NATIVE@', $nativeMembers))
    } catch { try { Add-Type -Namespace QacCore -Name Native -MemberDefinition $nativeMembers } catch {} }
}

# While the updates run, the PC does not go to sleep by itself (the screen may turn off).
function Set-StayAwake([bool]$On) {
    try { [void][QacCore.Native]::SetThreadExecutionState($(if ($On) { 0x80000001L } else { 0x80000000L })) } catch {}
}

# A time limit counts only the time the PC is awake: what passes between two looks counts for at
# most 10 seconds, so a PC that slept does not cut off an installer when it wakes.
function New-AwakeClock { return @{ at = (Get-Date); ran = 0.0 } }
function Get-AwakeSeconds($Clock) {
    $now = Get-Date
    $Clock.ran += [Math]::Max(0.0, [Math]::Min(10.0, ($now - $Clock.at).TotalSeconds))
    $Clock.at = $now
    return $Clock.ran
}

# The app's own Windows 11 rules (engine.js, cpuWin11 and win11Eligibility).
function Test-CpuWin11([string]$Cpu) {
    $c = ($Cpu.ToLower() -replace '\(r\)|\(tm\)', '' -replace '\s+', ' ')
    if (-not $c.Trim()) { return $null }
    # Microsoft's list starts at the Snapdragon 850.
    if ($c -match 'snapdragon 835') { return $false }
    if ($c -match 'core ultra|snapdragon|ryzen ai|qualcomm') { return $true }
    if ($c -match 'intel.*core [3579] \d{3}[a-z]' -or $c -match '\b(n100|n200|n95|n97|n150|n250|n300|n305|n355)\b') { return $true }
    # The Core X desktop processors of the 7th generation (i7-7800X, i9-7980XE) are on the list too.
    if ($c -match 'core i[79]-7[89]\d\dx') { return $true }
    if ($c -match 'core i[3579]-(\d{3,5})') {
        $n = $Matches[1]
        if ($n.Length -eq 3) { $gen = 1 }
        elseif ($n.Length -eq 5 -or $n[0] -eq '1') { $gen = [int]$n.Substring(0, 2) }
        else { $gen = [int]$n.Substring(0, 1) }
        return ($gen -ge 8)
    }
    if ($c -match 'core i[3579] cpu|core2|core 2|pentium (dual|d |4)|celeron m|athlon (ii|64)|phenom|opteron|sempron|turion|\bfx-|\ba\d{1,2}-\d{4}|\be\d-\d{4}') { return $false }
    # Of the 2000 series, those with built-in graphics (2400G, 2500U) are not on Microsoft's list.
    if ($c -match 'ryzen.*?\b(\d)\d{3}([a-z]*)\b') { return ([int]$Matches[1] -ge 2 -and "$($Matches[1])$($Matches[2])" -notmatch '^2(ge?|u|h)$') }
    return $null
}

# verdict yes | no | fixable | unknown, with the reasons in plain words.
function Get-Win11Eligibility([string]$Cpu, $TpmPresent, [string]$TpmVersion, $RamGB, $DiskGB, [bool]$Legacy, $Indicators, $SecureBoot = $null) {
    $blockers = @()
    $fixable = @()
    $says = ''
    $ok = Test-CpuWin11 $Cpu
    # Windows keeps an answer for each release (NI23H2, GE25H2, ...; UNV: for any). The newest release
    # counts, not the last name.
    $release = { if ($_.key -eq 'UNV') { 10000 } elseif ($_.key -match '^[A-Z]{2}(\d\d)H([12])$') { [int]($Matches[1] + $Matches[2]) } else { 0 } }
    $ind = @($Indicators | Where-Object { $_ -and ($_.upgEx -or $_.redReason) } | Sort-Object $release, { "$($_.key)" })
    # A processor that Windows 11 supports nearly always has the chip built in: turned off, when it is not found.
    $noTpm = 'no TPM 2.0 security chip'
    if ($TpmPresent -eq $false -and $ok -eq $true -and -not ("$($ind[-1].upgEx)" -match 'red' -and "$($ind[-1].redReason)" -match '\b(cpufms|cpumodel|cpucores|cpuspeed|processor)\b')) {
        $noTpm += ' found (it may be turned off in the startup settings)'
    }
    if ($ind.Count -gt 0) {
        $latest = $ind[-1]
        if ("$($latest.upgEx)" -match 'red') { $says = 'red' } elseif ("$($latest.upgEx)" -match 'green|yellow') { $says = 'green' }
        foreach ($x in @("$($latest.redReason)" -split '[\s,;]+' | Where-Object { $_ -and $_ -ne 'none' })) {
            switch -Regex ($x) {
                # (There now, so that answer is from before it was turned on. Secure Boot too.)
                '^(tpmversion|tpm)$' { if (-not $TpmPresent -or $TpmVersion -notmatch '^2') { $blockers += $noTpm }; break }
                '^(cpufms|cpumodel)$' { $blockers += 'processor is not on Microsoft''s supported list'; break }
                '^cpucores$' { $blockers += 'processor has too few cores'; break }
                '^cpuspeed$' { $blockers += 'processor is too slow'; break }
                '^processor$' { $blockers += 'processor is not supported'; break }
                '^(uefisecureboot|secureboot|securebootcapable|uefi)$' { if ($SecureBoot -ne $true) { $fixable += 'Secure Boot / UEFI not turned on' }; break }
                '^memory$' { $blockers += 'less than 4 GB of memory'; break }
                '^systemdrivesize$' { $blockers += 'drive smaller than 64 GB'; break }
                '^(directx|wddm)$' { $blockers += 'graphics not supported'; break }
                default { $blockers += $x }
            }
        }
    }
    if ($TpmPresent -eq $false) { $blockers += $noTpm }
    elseif ($TpmVersion -and $TpmVersion -notmatch '^2') { $blockers += ('TPM is version ' + $TpmVersion + ' (2.0 needed)') }
    if ($Legacy) { $fixable += 'running in legacy BIOS mode (UEFI with Secure Boot needed)' }
    if ($null -ne $RamGB -and $RamGB -lt 3.8) { $blockers += 'less than 4 GB of memory' }
    # A drive sold as 64 GB is 58 to 60 here (in units of 1024). Windows' own "ready" goes before both rules.
    if ($null -ne $DiskGB -and $DiskGB -gt 0 -and $DiskGB -lt 55 -and $says -ne 'green') { $blockers += 'drive smaller than 64 GB' }
    if ($ok -eq $false -and $says -ne 'green' -and -not (@($blockers) -match 'processor')) { $blockers += ('processor (' + $Cpu + ') is not on Microsoft''s supported list') }
    $verdict = 'unknown'
    if ($blockers.Count) { $verdict = 'no' }
    elseif ($fixable.Count) { $verdict = 'fixable' }
    elseif ($says -eq 'green' -or ($ok -eq $true -and $TpmVersion -match '^2')) { $verdict = 'yes' }
    return @{ verdict = $verdict; reasons = @(@($blockers) + @($fixable) | Select-Object -Unique) }
}

# What this PC says about the things Windows 11 needs.
function Get-Win11Readiness {
    $cpu = ''; $tpmPresent = $null; $tpmVersion = ''; $ram = $null; $disk = $null; $legacy = $false; $secureBoot = $null; $ind = @()
    try { $cpu = ("$((@(Get-CimInstance -ClassName Win32_Processor -ErrorAction Stop))[0].Name)" -replace '\s+', ' ').Trim() } catch {}
    if ($global:QacCoreUpd.PretendCpu) { $cpu = $global:QacCoreUpd.PretendCpu }
    try {
        $t = @(Get-CimInstance -Namespace 'root\cimv2\Security\MicrosoftTpm' -ClassName Win32_Tpm -ErrorAction Stop)
        if ($t.Count -gt 0) { $tpmPresent = $true; $tpmVersion = ("$($t[0].SpecVersion)".Split(',')[0]).Trim() } else { $tpmPresent = $false }
    } catch {}
    try { $ram = [Math]::Round((Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop).TotalPhysicalMemory / 1GB, 1) } catch {}
    # The whole drive, or at least the part Windows is on.
    try { $disk = [Math]::Round((Get-Partition -DriveLetter $env:SystemDrive.TrimEnd(':') -ErrorAction Stop | Get-Disk -ErrorAction Stop).Size / 1GB, 1) }
    catch { try { $disk = [Math]::Round((New-Object IO.DriveInfo($env:SystemDrive)).TotalSize / 1GB, 1) } catch {} }
    try { $secureBoot = ((Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State' -ErrorAction Stop).UEFISecureBootEnabled -eq 1) } catch {}
    try { $legacy = ((Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control' -ErrorAction Stop).PEFirmwareType -eq 1) } catch {}
    try {
        foreach ($k in @(Get-ChildItem -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\TargetVersionUpgradeExperienceIndicators' -ErrorAction Stop)) {
            $p = Get-ItemProperty -Path $k.PSPath -ErrorAction SilentlyContinue
            if ($p -and ($p.UpgEx -or $p.RedReason)) { $ind += @{ key = $k.PSChildName; upgEx = "$($p.UpgEx)"; redReason = "$($p.RedReason)" } }
        }
    } catch {}
    return Get-Win11Eligibility $cpu $tpmPresent $tpmVersion $ram $disk $legacy $ind $secureBoot
}

# Why the Windows 11 card is there on Windows 10, in the report's words (its check "System still
# gets security fixes"): the app passes what its last check found, as 'no', 'esu|<until>',
# 'ending|<date>' or 'yes' (Update-Windows.ps1 -WindowsSupport). Not known (no check yet): nothing
# is said about security fixes, since Windows 10 with extended updates still gets them.
function Get-Windows10Words([string]$Support) {
    $state = "$Support".Split('|')[0].Trim()
    $date = ''
    if ("$Support".Contains('|')) { $date = "$Support".Substring("$Support".IndexOf('|') + 1).Trim() }
    switch ($state) {
        'no' { return 'Windows 10 no longer gets security fixes.' }
        'esu' { if ($date) { return 'Windows 10 only gets extended security fixes, until ' + $date + '.' } else { return 'Windows 10 only gets extended security fixes.' } }
        'ending' { if ($date) { return 'Windows 10 stops getting security fixes on ' + $date + '.' } else { return 'Windows 10 stops getting security fixes soon.' } }
        'yes' { return 'Windows 10 still gets security fixes. Windows 11 is the newer Windows.' }
    }
    return 'Windows 11 is the newer Windows.'
}

# Windows 11 24H2 and later need SSE4.2 and POPCNT; every processor with AVX has both. Windows 10
# before version 2004 cannot say.
function Test-Sse42([int]$Build) {
    if ($Build -lt 19041) { return $true }
    try { return ([QacCore.Native]::IsProcessorFeaturePresent(38) -or [QacCore.Native]::IsProcessorFeaturePresent(39) -or [QacCore.Native]::IsProcessorFeaturePresent(40)) } catch { return $true }
}

function Get-Facts {
    $f = @{}
    $os = [Environment]::OSVersion.Version
    $f.build = $os.Build
    $f.windows10 = ($os.Major -eq 10 -and $os.Build -lt 22000)
    if ($global:QacCoreUpd.PretendWindows10) { $f.windows10 = $true }
    $f.why10 = Get-Windows10Words "$($global:QacCoreUpd.WindowsSupport)"
    # The report's state ('no', 'esu', 'ending', 'yes'; '' with no check yet), for the Windows updates card.
    $f.support = "$($global:QacCoreUpd.WindowsSupport)".Split('|')[0].Trim()
    $f.is64 = [Environment]::Is64BitOperatingSystem
    $f.osName = 'Windows'
    try {
        $cap = "$((Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop).Caption)" -replace '^Microsoft\s+', ''
        if ($f.windows10) { $cap = $cap -replace 'Windows 11', 'Windows 10' }
        $dv = "$((Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction Stop).DisplayVersion)"
        $f.osName = (Format-CleanText ($cap + ' ' + $dv))
    } catch {}
    $f.sse42 = Test-Sse42 $f.build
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
        if ($global:QacCoreUpd.PretendMaker) { $m = $global:QacCoreUpd.PretendMaker }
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
    $f.vendorReady = Test-MakerTool $f.vendor
    $f.win11 = Get-Windows11Source
    $f.win11Block = $null
    if ($f.windows10) {
        if (-not $f.is64) { $f.win11Block = 'Windows 11 needs 64-bit Windows; this PC runs 32-bit Windows 10.' }
        elseif (-not $f.sse42) { $f.win11Block = 'This processor is too old for Windows 11 (it lacks SSE4.2 and POPCNT).' }
        elseif ($null -ne $f.freeGB -and $f.freeGB -lt 30) { $f.win11Block = ('Setup needs about 30 GB free on drive C:. There is {0} GB.' -f $f.freeGB) }
        elseif (-not $f.win11) {
            $f.win11Block = 'The Windows 11 files are not installed with this app, so the upgrade cannot be offered here.'
        }
    }
    # Only a PC Microsoft supports gets plain setup; any other has its check skipped, and is told so.
    # The report's verdict when the app passes one (the card then says what the report says);
    # without a check, this PC's own answer by the same rules.
    $f.win11Verdict = ''
    $f.win11Reasons = @()
    if ($f.windows10) {
        $rep = "$($global:QacCoreUpd.Windows11)".Trim()
        $rv = $rep.Split('|')[0].Trim()
        if (@('yes', 'no', 'fixable', 'unknown') -contains $rv) {
            $f.win11Verdict = $rv
            if ($rep.Contains('|')) { $f.win11Reasons = @($rep.Substring($rep.IndexOf('|') + 1).Trim()) }
        } else {
            $el = Get-Win11Readiness
            $f.win11Verdict = $el.verdict
            $f.win11Reasons = $el.reasons
        }
    }
    return $f
}

# Whether the Office on this PC is only a retired one (Office 2016 and the like, the report's
# "Programs that no longer get security fixes"): its Office step then has nothing to update. A Microsoft 365 or
# newer Office beside it keeps the step.
function Test-OfficeRetired($Rows) {
    $retired = @($Rows | Where-Object { $_.kind -eq 'old' -and $_.verdict -eq 'remove' -and "$($_.name)" -match '(?i)\boffice\b' -and "$($_.name)" -notmatch '(?i)teams' })
    if ($retired.Count -eq 0) { return $false }
    $current = @($Rows | Where-Object { $_.kind -ne 'old' -and ("$($_.name)" -match '(?i)^microsoft (365|office 365)\b' -or "$($_.name)" -match '(?i)^microsoft office\b.*\b(2024|ltsc 2024)\b') })
    return ($current.Count -eq 0)
}

# ---------------------------------------------------------------- the plan --

# Programs the person chose to leave alone (in update.json in the data folder, oldest first).
# "Suggest it again", or choosing update or remove later, ends it. By name and winget id.
function Get-IgnoredPrograms {
    $U = $global:QacCoreUpd
    $out = @{}
    if (-not $U.DataDir -or -not [IO.Directory]::Exists($U.DataDir)) { return $out }
    $file = [IO.Path]::Combine($U.DataDir, 'update.json')
    if (-not [IO.File]::Exists($file)) { return $out }
    try { $doc = [IO.File]::ReadAllText($file, $U.Utf8) | ConvertFrom-Json } catch { return $out }
    foreach ($run in @($doc.runs)) {
        if (-not $run -or ($run.dryRun -eq $true -and $run.id -ne 'choices')) { continue }
        foreach ($p in @($run.programs)) {
            if (-not $p) { continue }
            foreach ($k in @("$($p.name)".ToLower(), "$($p.id)".ToLower())) {
                if (-not $k) { continue }
                if ($p.action -eq 'ignore') { $out[$k] = $true }
                elseif (@('update', 'remove', 'keep') -contains $p.action -and $p.result -ne 'skipped') { $out.Remove($k) }
            }
        }
    }
    return $out
}

function Get-Choices($Apps, $Updates, $Review) {
    $U = $global:QacCoreUpd
    $rows = New-Object System.Collections.ArrayList
    $byName = @{}
    foreach ($a in $Apps) {
        $k = $a.name.ToLower()
        $rv = $null
        if ($Review.ContainsKey($k)) { $rv = $Review[$k] }
        $r = @{ name = $a.name; id = $null; version = $a.version; available = ''; scope = $a.scope; sid = $a.sid; owner = $a.owner; key = $a.key; test = $a.test
            canUpdate = $false; canRemove = [bool]$a.canRemove; canAct = $true; lock = ''; note = ''; gone = $false
            kind = $(if ($rv) { $rv.kind } else { $null }); verdict = $(if ($rv) { $rv.verdict } else { $null }); why = $(if ($rv) { $rv.why } else { '' })
            action = 'keep'; suggested = [bool]$rv }
        # lock: why it cannot be changed here.
        if (-not $r.canRemove) { $r.lock = 'It has no uninstaller.' }
        # Edge and WebView2 by name, and by their uninstall entries' names in any language.
        if ($a.system -or $a.name -match $KeepNames -or "$($a.key)" -match '\\(Microsoft Edge|Microsoft EdgeWebView|Microsoft Edge Update)$' -or ($a.test -and "$($a.test.KeyName)" -match '^(Microsoft Edge|Microsoft EdgeWebView|Microsoft Edge Update)$')) {
            # A part of Windows: never removed, and nothing to suggest about it.
            $r.canRemove = $false; $r.system = $true; $r.lock = 'Windows and other programs need it.'; $r.kind = $null; $r.verdict = $null; $r.why = ''; $r.suggested = $false
        }
        elseif (-not $rv -and $a.name -match $NeededNames) { $r.kind = 'needed'; $r.why = 'Windows, devices or other programs may need it. Remove it only if you are sure.' }
        # Its uninstaller is missing: whether it can go all the same, and what Remove then does (note).
        $other = $null
        if (-not $r.system) { try { $other = Get-OtherRemoval $a (Read-UninstallEntry $a) } catch {} }
        if ($other) {
            $r.canRemove = [bool]$other.how; $r.lock = $other.lock; $r.note = $other.note; $r.gone = ($other.how -eq 'entry')
            # (Its files are gone: nothing to update.)
            if ($r.gone -and $r.verdict -eq 'update') { $r.kind = $null; $r.verdict = $null; $r.why = '' }
        }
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
        # winget only looked at the programs of the whole PC and of the account it ran as.
        $r.unchecked = [bool]($a.sid -and $U.MySid -and $a.sid -ne $U.MySid)
        # Never set to Remove for the person, whatever the rules say: the reason shows, and only they
        # choose Remove.
        [void]$rows.Add($r)
        $byName[$k] = @($byName[$k] | Where-Object { $_ }) + $r
    }
    # Of several programs that fit a row of winget's: those of the whole PC or of the account it ran
    # as (it knows no others), and of these the ones with the version it names.
    $nearest = {
        param($Cands, [string]$Version)
        $own = @($Cands | Where-Object { -not $_.sid -or $_.sid -eq $U.MySid })
        if ($own.Count -gt 0) { $Cands = $own }
        $same = @($Cands | Where-Object { $_.version -and $_.version -eq $Version })
        if ($same.Count -gt 0) { $Cands = $same }
        return $Cands
    }
    foreach ($w in $Updates) {
        # winget cuts long names short with an ellipsis ("Microsoft Office Professional Plus 2016 - e..."):
        # what is left is matched to the one program whose name starts with it.
        $cutName = $w.name.EndsWith([string][char]0x2026) -or $w.name.EndsWith('...')
        $n = $w.name.ToLower().TrimEnd([char]0x2026).TrimEnd('.').TrimEnd()
        $r = $null
        if ($byName.ContainsKey($n)) { $r = @(& $nearest $byName[$n] $w.version)[0] }
        if (-not $r -and $cutName -and $n.Length -ge 3) {
            # (Another account's program counts too: it is then left alone, never listed twice.)
            $cands = @(& $nearest @($rows | Where-Object { $_.name.Length -gt $n.Length -and $_.name.ToLower().StartsWith($n) }) $w.version)
            if ($cands.Count -eq 1) { $r = $cands[0] }
        }
        if (-not $r) {
            # winget's name may be shorter ("Zoom Workplace" for "Zoom Workplace (64-bit)"), but
            # only up to a word break ("Git" is not "GitHub Desktop"), and only for the one program
            # with that version: its winget id is also used to remove it, so it must never be
            # another program ("Microsoft Teams" is not "Microsoft Teams Meeting Add-in").
            $cands = @($rows | Where-Object { $_.canAct -ne $false -and $_.name.Length -gt $n.Length -and $_.name.ToLower().StartsWith($n) -and $_.name.Substring($n.Length, 1) -notmatch '[A-Za-z0-9]' })
            $same = @(& $nearest @($cands | Where-Object { $_.version -and $_.version -eq $w.version }) $w.version)
            if ($same.Count -eq 1) { $r = $same[0] }
        }
        # Microsoft's one-time upgrade tools: suggested for removal (also under another language's name), never
        # an update, and not listed when only winget knows of one: there is nothing to do about it here.
        if (Test-UpgradeTool $w.name $w.id) {
            if ($r -and $r.canAct) { $r.kind = 'flag'; $r.verdict = 'remove'; $r.why = ConvertTo-Sentence (Get-ProgramRules).upgradeTools.why; $r.suggested = $true }
            continue
        }
        if (-not $r) {
            $r = @{ name = $w.name; id = $null; version = $w.version; available = ''; scope = 'machine'; sid = $null; owner = ''; key = $null; test = $null
                canUpdate = $false; canRemove = $false; canAct = $true; lock = ''; kind = $null; verdict = $null; why = ''; action = 'keep'; suggested = $false }
            # Only winget knows it: the report's rules still apply, by winget's name (a retired
            # program is never offered an update, an unwanted one never ticked).
            $wr = Get-ProgramReview @(@{ name = $w.name; version = $w.version; publisher = 'winget' })
            $wk = $w.name.ToLower()
            if ($wr.ContainsKey($wk)) { $r.kind = $wr[$wk].kind; $r.verdict = $wr[$wk].verdict; $r.why = $wr[$wk].why }
            [void]$rows.Add($r)
        }
        if (-not $r.canAct) { continue }
        $r.id = $w.id
        $r.available = $w.available
        if ($w.version -and -not $r.version) { $r.version = $w.version }
        # A retired program (outdated, and no update fixes it) is not updated, even when winget's
        # catalog still lists a version: its maker took the download away (the old Teams).
        # Nor is one whose files are gone.
        $r.canUpdate = [bool](Get-SafeWingetId $w.id) -and -not ($r.kind -eq 'old' -and $r.verdict -eq 'remove') -and -not $r.gone
        $r.suggested = $true
        # Update is ticked only for what the report says to update. One the rules suggest removing
        # is left as it is (Keep) until the person chooses, and so is one the report says to ask
        # about (a remote-control app, a program with no maker, an unusual one): the report says to
        # uninstall it if nobody knows it, so updating it is the person's choice too.
        if ($r.canUpdate -and $r.verdict -ne 'remove' -and $r.verdict -ne 'ask') { $r.action = 'update' }
    }
    foreach ($r in $rows) {
        if ($r.verdict -eq 'update' -and -not $r.canUpdate) { $r.why = ($r.why + ' Update it from the maker''s website.').Trim() }
        # A newer version winget lists but cannot name for sure (its id was cut short like another's).
        elseif ($r.available -and -not $r.id -and -not $r.canUpdate -and -not ($r.kind -eq 'old' -and $r.verdict -eq 'remove')) {
            $r.why = ($r.why + ' A newer version (' + $r.available + ') is out, but winget could not tell which program it is for here. Update it from the maker''s website.').Trim()
        }
    }
    $ignored = Get-IgnoredPrograms
    foreach ($r in $rows) {
        $r.wasSuggested = $r.suggested
        if ($ignored.ContainsKey($r.name.ToLower()) -or ($r.id -and $ignored.ContainsKey("$($r.id)".ToLower()))) { $r.action = 'ignore'; $r.suggested = $false }
    }
    $rank = { param($r) if ($r.action -eq 'remove' -or $r.verdict -eq 'remove') { 0 } elseif ($r.verdict -eq 'ask' -or $r.verdict -eq 'update') { 1 } elseif ($r.canUpdate) { 2 } else { 3 } }
    $sorted = @($rows | Sort-Object @{ Expression = { & $rank $_ } }, @{ Expression = { $_.name } })
    return ,$sorted
}

# Who a program's installer or uninstaller runs as: a program installed for one account runs
# as that account, without administrator rights (a one-off scheduled task on its desktop), so
# files that account can change never run with administrator rights.
function Get-RunAs($P) {
    $U = $global:QacCoreUpd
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

# Removes the one-off tasks a stopped earlier run may have left (Invoke-AsUser removes its own).
function Remove-StaleTasks {
    try {
        # Also those of versions before 2.7.0, named after the app's earlier name.
        foreach ($t in @(Get-ScheduledTask -TaskName 'Guard and Guide *' -ErrorAction SilentlyContinue) + @(Get-ScheduledTask -TaskName 'QAC Computer Guardian *' -ErrorAction SilentlyContinue)) {
            if ($t.TaskName -match '^(Guard and Guide|QAC Computer Guardian) [0-9a-f]{32}$') { Unregister-ScheduledTask -TaskName $t.TaskName -TaskPath $t.TaskPath -Confirm:$false -ErrorAction SilentlyContinue }
        }
    } catch {}
}
# Whether a program would open a console window.
function Test-ConsoleExe([string]$Exe) {
    if ([IO.Path]::GetFileName($Exe) -match '(?i)^(winget|cmd|powershell|pwsh|cscript)(\.exe)?$') { return $true }
    try {
        $fs = New-Object IO.FileStream($Exe, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
        try {
            $br = New-Object IO.BinaryReader($fs)
            $fs.Position = 0x3C
            $pe = $br.ReadInt32()
            $fs.Position = $pe + 92
            return ($br.ReadUInt16() -eq 3)
        } finally { $fs.Dispose() }
    } catch { return $false }
}

# A console program started by a scheduled task shows a black window: wscript runs it hidden
# and passes its exit code back. Returns @{ exe; args; dir } (dir: to delete afterwards).
# Its folder is locked from the start (ProgramData lets every account add files to a new folder):
# only SYSTEM, Administrators and this account can change it, and the account it runs as ($Sid)
# can only read it. run.vbs is made new, so a file someone else put there first is never used.
function Get-HiddenCommand([string]$Exe, [string]$Arguments, [string]$Sid = '') {
    $dir = [IO.Path]::Combine($env:ProgramData, 'GuardAndGuide-update-' + [guid]::NewGuid().ToString('N'))
    if ([IO.Directory]::Exists($dir)) { throw 'The folder for the hidden start already exists.' }
    $inherit = [Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit'
    $none = [Security.AccessControl.PropagationFlags]::None
    $allow = [Security.AccessControl.AccessControlType]::Allow
    $sec = New-Object Security.AccessControl.DirectorySecurity
    $sec.SetAccessRuleProtection($true, $false)
    $me = [Security.Principal.WindowsIdentity]::GetCurrent().User
    $full = @((New-Object Security.Principal.SecurityIdentifier('S-1-5-18')), (New-Object Security.Principal.SecurityIdentifier('S-1-5-32-544')), $me)
    foreach ($id in $full) { $sec.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule($id, [Security.AccessControl.FileSystemRights]::FullControl, $inherit, $none, $allow))) }
    if ($Sid -and $Sid -ne $me.Value) {
        $reader = New-Object Security.Principal.SecurityIdentifier($Sid)
        $sec.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule($reader, [Security.AccessControl.FileSystemRights]::ReadAndExecute, $inherit, $none, $allow)))
    }
    [void][IO.Directory]::CreateDirectory($dir, $sec)
    $vbs = [IO.Path]::Combine($dir, 'run.vbs')
    $line = ('"' + $Exe + '" ' + $Arguments).Trim().Replace('"', '""')
    $enc = [Text.Encoding]::Unicode
    $bytes = $enc.GetPreamble() + $enc.GetBytes('WScript.Quit CreateObject("WScript.Shell").Run("' + $line + '", 0, True)')
    $fs = New-Object IO.FileStream($vbs, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
    try { $fs.Write($bytes, 0, $bytes.Length) } finally { $fs.Dispose() }
    return @{ exe = [IO.Path]::Combine($env:SystemRoot, 'System32\wscript.exe'); args = ('//B //Nologo "' + $vbs + '"'); dir = $dir }
}

# The program a hidden start (Get-HiddenCommand) is running: its process id, or 0.
function Get-HiddenProgram([string]$Dir) {
    try {
        $all = @(Get-CimInstance -ClassName Win32_Process -Property ProcessId, ParentProcessId, Name, CommandLine -ErrorAction Stop)
        $start = @($all | Where-Object { $_.Name -eq 'wscript.exe' -and "$($_.CommandLine)".Contains($Dir) })
        if ($start.Count -gt 0) { return [int]@($all | Where-Object { $_.ParentProcessId -eq $start[0].ProcessId })[0].ProcessId }
    } catch {}
    return 0
}

# Whether winget has started an installer: a program of its own, other than a console's helper.
function Test-InstallerStarted([int]$Id) {
    return (@(Get-CimInstance -ClassName Win32_Process -Filter ('ParentProcessId=' + $Id) -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'conhost.exe' }).Count -gt 0)
}

# Runs a program as a signed-in account without administrator rights (a one-off scheduled
# task, removed afterwards). It shows on that account's desktop, so an uninstaller that asks
# questions can be answered, and one that is open there is left open when it is skipped. Windows
# would end only the hidden start with its task, so winget and what it started are stopped here, by
# the rules of Invoke-Watched ($Whole too). Returns the same: @{ code; timedOut; skipped }.
function Invoke-AsUser([string]$Exe, [string]$Arguments, [int]$TimeoutSec, [string]$Sid, $Task = $null, [bool]$Whole = $false) {
    $r = @{ code = $null; timedOut = $false; skipped = $false }
    $name = 'Guard and Guide ' + [guid]::NewGuid().ToString('N')
    $hidden = $null
    $t0 = Get-Date
    $how = ''
    $runExe = $Exe; $runArgs = $Arguments
    try {
        $user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
        if ($Sid) { $user = (New-Object Security.Principal.SecurityIdentifier($Sid)).Translate([Security.Principal.NTAccount]).Value }
        Write-UpdLogRun $runExe $runArgs ('as ' + $user + ', through a scheduled task, so what it prints is not kept')
        if (Test-ConsoleExe $Exe) { $hidden = Get-HiddenCommand $Exe $Arguments $Sid; $Exe = $hidden.exe; $Arguments = $hidden.args }
        if ($Arguments) { $action = New-ScheduledTaskAction -Execute $Exe -Argument $Arguments } else { $action = New-ScheduledTaskAction -Execute $Exe }
        $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
        # No time limit of Windows' own: it would count the time the PC sleeps.
        $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero)
        [void](Register-ScheduledTask -TaskName $name -Description 'One update, started by Guard & Guide. It is removed when the update is done.' -Action $action -Principal $principal -Settings $settings -ErrorAction Stop)
        $t0 = Get-Date
        try { [QacCore.Front]::Asked($Exe) } catch {}   # its windows come to the front
        Start-ScheduledTask -TaskName $name -ErrorAction Stop
        $clock = New-AwakeClock
        $skippedAt = $null
        $misses = 0
        $program = 0
        $atWork = $Whole
        while ($true) {
            Start-Sleep -Seconds 2
            $info = Get-ScheduledTaskInfo -TaskName $name -ErrorAction Stop
            $state = (Get-ScheduledTask -TaskName $name -ErrorAction Stop).State
            # 267009: still running; 267011: not run yet.
            if ("$state" -ne 'Running' -and $info.LastRunTime -ge $t0.AddSeconds(-5) -and $info.LastTaskResult -ne 267009 -and $info.LastTaskResult -ne 267011) {
                $r.code = ConvertTo-Signed $info.LastTaskResult
                return $r
            }
            $ran = Get-AwakeSeconds $clock
            $skip = $Task -and $Task.skip
            $due = $skip -or $ran -ge $TimeoutSec
            if ($atWork -and -not $due) { continue }
            if ($hidden) {
                if ($due -or -not $program) { $program = Get-HiddenProgram $hidden.dir }
                # Once its installer was seen, winget is at work to the end: it still has to note it down.
                if ($program -and -not $atWork) { $atWork = Test-InstallerStarted $program }
                # Not there: it is about to start, or it has ended and its start is ending too, which can take
                # a while on a busy PC. The task's result tells.
                if ($due -and -not $program -and ($misses++) -lt $(if ("$state" -eq 'Running') { 30 } else { 3 })) { continue }
            }
            if (-not $due) { continue }
            if ($skip) {
                if ($null -eq $skippedAt) { $skippedAt = $ran }
                if (-not $atWork -or $ran -ge $skippedAt + $FinishSec) { $r.skipped = $true; $how = 'Stopped: skipped from the window' }
            }
            if (-not $r.skipped -and $ran -ge $TimeoutSec) { $r.timedOut = $true; $how = 'Stopped: it ran past its time limit (' + $TimeoutSec + ' s)' }
            if ($r.skipped -or $r.timedOut) {
                if ($program) { Stop-ProcessTree $program } elseif ($hidden) { Stop-ScheduledTask -TaskName $name -ErrorAction SilentlyContinue }
                return $r
            }
        }
    } catch {
        $how = 'Could not run it: ' + $_.Exception.Message
        return $r
    } finally {
        try { Unregister-ScheduledTask -TaskName $name -Confirm:$false -ErrorAction SilentlyContinue } catch {}
        if ($hidden) { try { [IO.Directory]::Delete($hidden.dir, $true) } catch {} }
        Write-UpdLogEnd $r.code $t0 $how
    }
}

# winget for a program installed for one account: that account's own winget command.
function Get-UserWinget([string]$Sid) {
    $U = $global:QacCoreUpd
    try {
        $pf = (Get-ItemProperty -LiteralPath ('HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\' + $Sid) -ErrorAction Stop).ProfileImagePath
        $w = [IO.Path]::Combine([Environment]::ExpandEnvironmentVariables("$pf"), 'AppData\Local\Microsoft\WindowsApps\winget.exe')
        if ([IO.File]::Exists($w)) { return $w }
    } catch {}
    return $U.Winget
}

# What winget's output says about where an update is: its stage and, while downloading, how far.
function Read-WingetNews($Task, [string]$Text) {
    if ($Text -match '(?i)Starting package (un)?install|Successfully (un)?installed') { $Task.stage = 'Install'; $Task.percent = $null; return }
    if ($Task.stage -eq 'Install') { return }
    if ($Text -match '(?i)verified installer hash|Extracting archive') { $Task.stage = 'Prepare'; $Task.percent = $null; return }
    if ($Task.stage -ne 'Download') { return }
    $m = [regex]::Matches($Text, '(\d+(?:[.,]\d+)?)\s*(B|KB|MB|GB)\s*/\s*(\d+(?:[.,]\d+)?)\s*(B|KB|MB|GB)')
    if ($m.Count -gt 0) {
        $g = $m[$m.Count - 1].Groups
        $unit = @{ B = 1.0; KB = 1KB; MB = 1MB; GB = 1GB }
        $done = [double]($g[1].Value.Replace(',', '.')) * $unit[$g[2].Value]
        $all = [double]($g[3].Value.Replace(',', '.')) * $unit[$g[4].Value]
        if ($all -gt 0) { $Task.percent = [Math]::Min(1.0, $done / $all) }
    }
}

# Like Invoke-Quiet (no window), but passing on news as it comes, and stopping the program with
# everything it started when the task is skipped. An installer that is already at work ($Whole: the
# program itself is one) is not cut off, which could leave a broken program: it gets up to
# $FinishSec to finish. Returns @{ code; timedOut; skipped }.
$FinishSec = 600
function Invoke-Watched($Task, [string]$Exe, [string]$Arguments, [int]$TimeoutSec, [bool]$Whole = $false) {
    $r = @{ code = $null; timedOut = $false; skipped = $false }
    $p = $null
    $t0 = Get-Date
    $all = New-Object System.Text.StringBuilder
    $errRead = $null
    $fail = ''
    Write-UpdLogRun $Exe $Arguments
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
        $errRead = $p.StandardError.ReadToEndAsync()
        $buf = New-Object char[] 4096
        $read = $p.StandardOutput.ReadAsync($buf, 0, $buf.Length)
        $tail = ''
        $clock = New-AwakeClock
        $skippedAt = $null
        $endedAt = $null
        $lastLook = Get-Date
        $open = $true
        while ($true) {
            $ran = Get-AwakeSeconds $clock
            if (-not $p.HasExited) {
                if ($Task.skip -and $null -eq $skippedAt) {
                    $skippedAt = $ran
                    $r.skipped = (-not $Whole -and $Task.stage -ne 'Install' -and -not (Test-InstallerStarted $p.Id) -and -not $p.HasExited)
                }
                if ($null -ne $skippedAt -and $ran -ge $skippedAt + $FinishSec) { $r.skipped = $true }
                $r.timedOut = (-not $r.skipped -and $ran -ge $TimeoutSec)
                if ($r.skipped -or $r.timedOut) { Stop-ProcessTree $p.Id; return $r }
            }
            if ($p.HasExited) {
                if ($null -eq $endedAt) { $endedAt = Get-Date }
                if (-not $open -or ((Get-Date) - $endedAt).TotalSeconds -ge 10) { break }
            } elseif (($Task.stage -eq 'Download' -or $Task.stage -eq 'Prepare') -and ((Get-Date) - $lastLook).TotalSeconds -ge 3) {
                # winget may say nothing (or speak another language): an installer it started shows it.
                $lastLook = Get-Date
                if (Test-InstallerStarted $p.Id) { $Task.stage = 'Install'; $Task.percent = $null; $Task.newsAt = Get-Date }
            }
            if (-not $open) { Start-Sleep -Milliseconds 200; continue }
            if (-not $read.Wait(200)) { continue }
            if ($read.Result -le 0) { $open = $false; continue }
            $chunk = New-Object string($buf, 0, $read.Result)
            $tail += $chunk
            if ($tail.Length -gt 600) { $tail = $tail.Substring($tail.Length - 600) }
            if ($global:QacCoreUpd.LogFile) { [void]$all.Append($chunk); if ($all.Length -gt 400000) { [void]$all.Remove(0, $all.Length - 200000) } }
            $Task.newsAt = Get-Date
            if ($Task.stage) { Read-WingetNews $Task $tail }
            $read = $p.StandardOutput.ReadAsync($buf, 0, $buf.Length)
        }
        $r.code = $p.ExitCode
    } catch {
        $fail = $_.Exception.Message
    } finally {
        $how = ''
        if ($r.skipped) { $how = 'Stopped: skipped from the window' }
        elseif ($r.timedOut) { $how = 'Stopped: it ran past its time limit (' + $TimeoutSec + ' s)' }
        elseif ($null -eq $r.code) { $how = 'Could not run it: ' + $fail }
        $out = $all.ToString()
        try { if ($errRead -and $errRead.Wait(1000) -and $errRead.Result) { $out += "`n" + $errRead.Result } } catch {}
        if ($p) { try { $p.Dispose() } catch {} }
        Write-UpdLogEnd $r.code $t0 $how $out
    }
    return $r
}

# Runs winget with no window, as the account a program belongs to. Returns @{ code; timedOut; skipped }.
function Invoke-Winget($Task, [string]$Arguments, $RunAs, [int]$TimeoutSec) {
    $U = $global:QacCoreUpd
    $t0 = Get-Date
    if ($RunAs.asUser) {
        $Task.stage = ''
        $r = Invoke-AsUser (Get-UserWinget $RunAs.sid) $Arguments $TimeoutSec $RunAs.sid $Task
    } else { $r = Invoke-Watched $Task $U.Winget $Arguments $TimeoutSec }
    Add-WingetLogs $t0 $RunAs.sid
    $old = Get-OldWingetCommand $Arguments $r.code
    if ($old) { return Invoke-Winget $Task $old $RunAs $TimeoutSec }
    return @{ code = (ConvertTo-Signed $r.code); timedOut = $r.timedOut; skipped = $r.skipped }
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

# The files a command line names: also right behind a switch, with spaces but no quotes, or without
# their ending, which Windows adds. And what it names that is not there: someone could put it there.
function Get-NamedFiles([string]$Line) {
    foreach ($m in [regex]::Matches([Environment]::ExpandEnvironmentVariables($Line), '(?i)(?=((?:[a-z]:[\\/]|(?<![^\s"])\\\\)[^"<>|?*]+))')) {
        $path = ''
        $there = $false
        foreach ($part in [regex]::Split($m.Groups[1].Value, '(?=[\s,;&''])')) {
            $path += $part
            if ([IO.Directory]::Exists($path)) { $there = $true }
            foreach ($end in '', '.exe', '.com', '.bat', '.cmd', '.dll') { if ([IO.File]::Exists($path + $end)) { $there = $true; $path + $end } }
        }
        if (-not $there -and $path -notmatch '^.://') { $path }   # (not steam://...)
    }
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
    # The app builds the quiet command itself from the entry's id.
    if ($u -match '(?i)^"?winget(\.exe)?"?\s+uninstall\s+--product-code\s+"?([A-Za-z0-9][A-Za-z0-9._+-]{0,200})"?\s*$') {
        $wg = 'winget.exe'
        if ($Expand -and $global:QacCoreUpd.Winget -and $global:QacCoreUpd.Winget -match '\\') { $wg = $global:QacCoreUpd.Winget }
        $a = 'uninstall --product-code "' + $Matches[2] + '" --silent --disable-interactivity --accept-source-agreements' + $(if ($Expand) { ' --scope machine' })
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
        $v = Get-EntryValues $P.key
        if (-not $v) { return $null }
        return @{ UninstallString = "$($v.UninstallString)"; QuietUninstallString = "$($v.QuietUninstallString)"; WindowsInstaller = $v.WindowsInstaller
            Inno = ($null -ne $v.'Inno Setup: App Path'); KeyName = (Split-Path -Leaf $P.key); InstallLocation = "$($v.InstallLocation)"
            DisplayIcon = "$($v.DisplayIcon)"; DisplayVersion = "$($v.DisplayVersion)"; DisplayName = "$($v.DisplayName)"; Sid = $P.sid
            Publisher = "$($v.Publisher)"; NoRemove = $v.NoRemove }
    }
    return $P.test
}

# Whether a program's entry is gone. (Not when all of an account's part of the registry is: then it signed out.)
function Test-EntryGone($P) {
    if (Test-Path -LiteralPath $P.key -ErrorAction SilentlyContinue) { return $false }
    return ("$($P.key)" -notmatch '(?i)^(.*HKEY_USERS\\S-1-[\d-]+)\\' -or (Test-Path -LiteralPath ($Matches[1] + '\Software') -ErrorAction SilentlyContinue))
}

# Waits up to $Seconds for a removed program's entry to go (uninstallers often hand over to a
# copy of themselves and return at once). True when it is gone.
function Wait-EntryGone($P, [int]$Seconds, $Task = $null) {
    if (-not $P.key) { return $false }
    $deadline = (Get-Date).AddSeconds($Seconds)
    while ($true) {
        if ($Task -and $Task.skip) { return (Test-EntryGone $P) }
        if (Test-EntryGone $P) { return $true }
        if ((Get-Date) -ge $deadline) { return $false }
        Start-Sleep -Seconds 2
    }
}

# Where the program's Start menu shortcut leads, for an entry that names no folder (Zoom, Google Chrome).
# The shortcut's name begins the program's: "Zoom Workplace" for "Zoom Workplace (64-bit)" ($Same: is the same).
function Get-ShortcutFolders($E, [bool]$Same = $false) {
    if (-not $E.DisplayName) { return }
    try {
        $data = $env:ProgramData
        if ($E.Sid) {
            $data = Get-ProfileFolder $E.Sid
            if (-not $data) { return }
            $data = [IO.Path]::Combine($data, 'AppData\Roaming')
        }
        $data += '\Microsoft\Windows\Start Menu\Programs'
        if (-not (Test-LocalFolder $data)) { return }
        $links = @(Get-ChildItem -LiteralPath $data -Filter '*.lnk' -Recurse -ErrorAction SilentlyContinue |
            Where-Object { $E.DisplayName -match ('^' + [regex]::Escape($_.BaseName) + $(if ($Same) { '$' } else { '(?!\w)' })) } | Sort-Object { $_.BaseName.Length } -Descending)
        $shell = New-Object -ComObject WScript.Shell
        foreach ($l in $links) {
            $target = $shell.CreateShortcut($l.FullName).TargetPath
            if ($target -match '(?i)\.exe$') { [IO.Path]::GetDirectoryName($target) }
        }
    } catch {}
}

# The folders an uninstall entry names (its own, its icon's, its uninstaller's), then $More: never a shared folder
# such as Program Files, a profile folder or Windows.
function Get-NamedFolders($E, $More = @()) {
    $cands = @("$($E.InstallLocation)".Trim().Trim('"'))
    $icon = ("$($E.DisplayIcon)" -replace ',\s*-?\d+\s*$', '').Trim().Trim('"')
    if ($icon -match '(?i)\.exe$') { $cands += $icon + '\..' }
    $c = Split-CommandLine "$($E.UninstallString)" $true
    if ($c -and $c.exe -match '\\') { $cands += $c.exe + '\..' }
    $cands += @($More)
    $win = "$env:SystemRoot".TrimEnd('\')
    $shared = @("$env:ProgramFiles", "${env:ProgramFiles(x86)}", "$env:ProgramData", "$env:CommonProgramFiles", "${env:CommonProgramFiles(x86)}") | ForEach-Object { "$_".TrimEnd('\') }
    foreach ($f in $cands) {
        $f = [Environment]::ExpandEnvironmentVariables("$f")
        if ($f -notmatch '^[A-Za-z]:[\\/]') { continue }
        try { $f = [IO.Path]::GetFullPath($f).TrimEnd('\') } catch { continue }
        if ($f -notmatch '^[A-Za-z]:\\[^\\]') { continue }
        # (C:\Windows10Upgrade is not in C:\Windows.)
        if ($win -and ($f + '\').StartsWith($win + '\', [StringComparison]::OrdinalIgnoreCase)) { continue }
        if ($shared -contains $f) { continue }
        if ($f -match '(?i)^[A-Z]:\\(Program Files( \(x86\))?|Users(\\[^\\]+(\\AppData(\\(Local|Roaming|LocalLow)(\\Programs|\\Temp|\\Microsoft)?)?)?)?)$') { continue }
        if ($f -match '(?i)\\(Common Files|Installer|Package Cache|Temp)(\\|$)') { continue }
        $f
    }
}

# The program's own folder, from its entry or else its shortcut: the first of these that is there.
function Get-ProgramFolder($E, [bool]$Same = $false) {
    foreach ($f in @(Get-NamedFolders $E @(Get-ShortcutFolders $E $Same))) { if ([IO.Directory]::Exists($f)) { return $f } }
    return $null
}

# The program's own processes among those given: in its folder and on someone's desktop, not a
# service, and not one of the helpers that keep running after it is closed.
$HelperNames = '(?i)(service|svc|helper|agent|updat|crash|handler|notif|broker|daemon|subprocess|background|watchdog|telemetry|setup|install|webview)'
# Browsers that update beside the running copy, which goes on until it is opened again: they can
# stay open for an update.
$UpdatesWhileOpen = '(?i)^(chrome|msedge|brave)\.exe$'
function Select-AppProcesses($Processes, [string]$Folder, $ServiceIds) {
    $prefix = $Folder.TrimEnd('\') + '\'
    return @($Processes | Where-Object {
        $_.ExecutablePath -and $_.ProcessId -ne $PID -and $_.SessionId -ne 0 -and -not $ServiceIds.ContainsKey([int]$_.ProcessId) -and
        "$($_.ExecutablePath)".StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase) -and
        ("$($_.Name)" -replace '(?i)\.exe$', '') -notmatch $HelperNames
    })
}

function Get-AppProcesses([string]$Folder) {
    if (-not $Folder) { return @() }
    try {
        $services = @{}
        foreach ($s in @(Get-CimInstance -ClassName Win32_Service -Property ProcessId -ErrorAction SilentlyContinue)) { if ($s.ProcessId) { $services[[int]$s.ProcessId] = $true } }
        $all = @(Get-CimInstance -ClassName Win32_Process -Property ProcessId, Name, ExecutablePath, SessionId -ErrorAction Stop)
        return @(Select-AppProcesses $all $Folder $services)
    } catch { return @() }
}

# Those of this session: another account's open programs are never closed from here.
function Get-OwnAppProcesses([string]$Folder) {
    $here = [Diagnostics.Process]::GetCurrentProcess().SessionId
    return @(Get-AppProcesses $Folder | Where-Object { $_.SessionId -eq $here })
}

# Asks the program's windows to close, then stops what is left of it. Services are not touched.
function Close-AppProcesses([string]$Folder) {
    $asked = $false
    foreach ($x in @(Get-OwnAppProcesses $Folder)) {
        try { if ((Get-Process -Id $x.ProcessId -ErrorAction Stop).CloseMainWindow()) { $asked = $true } } catch {}
    }
    if ($asked) {
        for ($i = 0; $i -lt 10 -and @(Get-OwnAppProcesses $Folder).Count -gt 0; $i++) { Start-Sleep -Milliseconds 500 }
    }
    foreach ($x in @(Get-OwnAppProcesses $Folder)) { try { Stop-Process -Id $x.ProcessId -Force -ErrorAction Stop } catch {} }
}

# Whose program is running: the account's name.
function Get-ProcessUser([int]$Id) {
    try {
        $o = Invoke-CimMethod -InputObject (Get-CimInstance -ClassName Win32_Process -Filter ('ProcessId=' + $Id) -ErrorAction Stop) -MethodName GetOwner -ErrorAction Stop
        if ($o.User) { return "$($o.User)" }
    } catch {}
    return 'someone else'
}

# An open program is left alone, since its silent installer would close it, unsaved work and all.
# The step waits up to two minutes for it to be closed, by hand or with "Close it for me" (not
# again on the second try). Returns '' when it is closed, else that it is open, and for whom when
# that is another account in its own session.
function Wait-ProgramClosed($Task, $E, [string]$Name = '') {
    $Task.closeRequest = $false
    $folder = Get-ProgramFolder $E
    if (-not $folder) { return '' }
    if (-not $Name) { $Name = 'The program' }
    $here = [Diagnostics.Process]::GetCurrentProcess().SessionId
    $clock = New-AwakeClock
    try {
        while (-not $Task.skip) {
            $open = @(Get-AppProcesses $folder)
            if ($Task.item.action -eq 'update') { $open = @($open | Where-Object { $_.Name -notmatch $UpdatesWhileOpen }) }
            if ($open.Count -eq 0) { return '' }
            $others = @($open | Where-Object { $_.SessionId -ne $here })
            if ($others.Count -gt 0) { return ('It is open for ' + (Get-ProcessUser $others[0].ProcessId)) }
            if ($Task.closeRequest) {
                $Task.closeRequest = $false
                $Task.canClose = $false
                Set-TaskProgress $Task ('Closing ' + $Name + '...') $null
                Close-AppProcesses $folder
                continue
            }
            if ($Task.retried -or (Get-AwakeSeconds $clock) -ge 120) { return 'It is open' }
            $Task.canClose = $true
            Set-TaskProgress $Task ($Name + ' is running (it may be hidden in the tray: the small icons at the bottom right, next to the clock). Right-click its icon there and choose Quit, or press Close it for me.') $null
            Start-Sleep -Seconds 2
        }
        return ''
    } finally { $Task.canClose = $false; $Task.closeRequest = $false }
}

# Whether Windows Installer is busy, without touching its lock. $true, $false, or $null when it cannot tell.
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

# What is installing, in plain words.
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
# and lets the installer report what it finds.
function Wait-InstallerIdle($Task, [int]$Seconds) {
    $deadline = (Get-Date).AddSeconds($Seconds)
    $t0 = Get-Date
    while (-not $Task.skip -and (Test-InstallerBusy) -eq $true) {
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
    # Nothing needed doing (already up to date, already removed): not counted as a change.
    $Task.noop = ($Result -eq 'not-needed')
    Set-Task $Task $state $Rec.message
}

# Skipped from the window: 'skip' this time, or 'ignore' (and not suggested again).
function Set-Skipped($Task) {
    $msg = 'Skipped'
    if ($Task.skip -eq 'ignore') { $msg = 'Ignored: not suggested again' }
    if ($Task.skip -eq 'norestore') { $msg = 'Not started: no restore point could be made' }
    if ($Task.kind -eq 'program') {
        if (-not $Task.rec) {
            $P = $Task.item
            $Task.rec = @{ name = $P.name; id = $P.id; action = $P.action; version = $P.version; available = $P.available; result = 'skipped'; code = $null; message = '' }
            $global:QacCoreUpd.Run.programs += $Task.rec
        }
        $Task.rec.result = 'skipped'
        if ($Task.skip -eq 'ignore') { $Task.rec.action = 'ignore'; $Task.rec.result = 'done' }
        $Task.rec.message = $msg
    }
    $Task.retry = $false
    Set-Task $Task 'skipped' $msg
}

# One more try after the other programs, for a failure that can clear (these are retried
# once). False when it has had its second try.
function Request-Retry($Task, $Rec, $Code, [string]$Message) {
    if ($Task.retried) { return $false }
    $Task.retry = $true
    $Rec.code = $Code
    $Rec.result = 'failed'
    $Rec.message = Format-CleanText $Message
    # (Without what the person can do about it: nothing is needed yet.)
    Set-Task $Task 'pending' (($Message -replace '(?<=\.) (Check|Close|Connect|Restart|Try) .*$') + ' It is tried again after the other programs.')
    return $true
}

# Not done, with something to do about it.
function Set-NeedsLook($Task, $Rec, [string]$Message) {
    $Rec.result = 'failed'
    $Rec.message = Format-CleanText $Message
    Set-Task $Task 'attention' $Rec.message
}

# A program that is open is not changed ($Open: from Wait-ProgramClosed): it is tried once more after
# the others, then left as it is.
function Set-LeftOpen($Task, $Rec, [string]$Open, [string]$Done) {
    if (Request-Retry $Task $Rec $null ($Open + '.')) { return }
    $next = 'Quit it (it may be hidden next to the clock), then try again.'
    if ($Open -ne 'It is open') { $next = 'Ask them to close it, then try again.' }
    Set-NeedsLook $Task $Rec ($Open + ', so it was not ' + $Done + '. ' + $next)
}

function Invoke-ProgramAction($Task) {
    $U = $global:QacCoreUpd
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
    if ($Task.skip) { Set-Skipped $Task; return }
    if ($P.action -eq 'update') { Invoke-ProgramUpdate $Task $P $Task.rec } else { Invoke-ProgramRemoval $Task $P $Task.rec }
}

function Invoke-ProgramUpdate($Task, $P, $Rec) {
    $U = $global:QacCoreUpd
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
    # winget may run the old version's uninstaller first, as administrator too.
    if ($entry -and -not $runAs.asUser -and (Test-OpenUninstaller $entry)) {
        Set-NeedsLook $Task $Rec 'Anyone on this PC could change its uninstaller, which an update may run, so this app does not update it. Update it from inside the program, or from its maker''s website.'
        return
    }
    # Its folder, so that it is not taken for its own installer when it starts again.
    $folder = Get-ProgramFolder $entry
    if ($folder) { try { [QacCore.Front]::Home($folder) } catch {} }
    $before = $null
    if ($entry -and $P.key) {
        $before = $entry.DisplayVersion
        $open = Wait-ProgramClosed $Task $entry $P.name
        if ($open) { Set-LeftOpen $Task $Rec $open 'updated'; return }
    }
    Wait-InstallerIdle $Task 300
    if ($Task.skip) { Set-Skipped $Task; return }
    $Task.stage = 'Download'
    Set-TaskProgress $Task ('Version ' + $P.available) $null
    $r = Invoke-Winget $Task $wa $runAs 3600
    if ($r.skipped) { Set-Skipped $Task; return }
    $Rec.code = $r.code
    if ($r.timedOut) { Complete-Program $Task $Rec 'failed' 'winget was stopped after an hour.'; return }
    $m = Get-ExitMeaning $r.code
    if (($m.kind -eq 'retry' -or $m.kind -eq 'fail') -and -not (Test-Internet)) { $m = @{ kind = 'retry'; message = $NetLostWords } }
    switch ($m.kind) {
        'nochange' {
            $now = Read-UninstallEntry $P
            $have = "$($P.version)"
            if ($now -and $now.DisplayVersion) { $have = $now.DisplayVersion }
            if ($P.available -and $have -and (Compare-Version $have $P.available) -lt 0) { Set-NeedsLook $Task $Rec $NoUpdateHere; return }
            Complete-Program $Task $Rec 'not-needed' $m.message
            return
        }
        'retry' { if (Request-Retry $Task $Rec $r.code $m.message) { return }; Complete-Program $Task $Rec 'failed' $m.message; return }
        'fail' {
            if ($r.code -eq -1978334966 -or $r.code -eq -1978334965) { $U.Run.restartNeeded = $true }
            Complete-Program $Task $Rec 'failed' $m.message
            return
        }
    }
    # Check it took: the same entry still showing the
    # same version means it did not.
    $changed = $true
    if ($before -and $P.key) {
        Set-TaskProgress $Task 'Checking the new version...' $null
        $changed = Wait-NewVersion $Task $P $before
    }
    if (-not $changed -and $m.kind -ne 'restart') { Set-NeedsLook $Task $Rec (Get-UnchangedAdvice $P.name); return }
    $msg = 'Updated'
    if ($P.available) { $msg = 'Updated to ' + $P.available }
    if ($m.kind -eq 'restart') { $U.Run.restartNeeded = $true; $msg += ' (needs a restart)' }
    Complete-Program $Task $Rec 'done' $msg
}

# Waits for the installed version to change: some installers go on after they return, and some
# add a new entry beside the old one. Skipped: its installer ended well, so it is taken as updated.
function Wait-NewVersion($Task, $P, [string]$Before) {
    $U = $global:QacCoreUpd
    $sec = 90
    if ($null -ne $U.VersionWaitSec) { $sec = $U.VersionWaitSec }
    $deadline = (Get-Date).AddSeconds($sec)
    while ($true) {
        $now = Read-UninstallEntry $P
        if (-not $now -or $now.DisplayVersion -ne $Before) { return $true }
        if ($P.available) {
            $other = @(Get-InstalledPrograms | Where-Object { $_.name -eq $P.name -and $_.version -and (Compare-Version $_.version $P.available) -ge 0 })
            if ($other.Count -gt 0) { return $true }
        }
        if ($Task.skip) { return $true }
        if ((Get-Date) -ge $deadline) { return $false }
        Start-Sleep -Seconds 3
    }
}

# The installer ran, but the version stayed: the next step, in plain words.
function Get-UnchangedAdvice([string]$Name) {
    if ($Name -match '(?i)^EA app|^EA Desktop|Steam|Epic Games|Battle\.net|Ubisoft|GOG GALAXY|Rockstar|Riot|Discord|Spotify|OneDrive|Adobe|Zoom|Microsoft Teams') {
        return ($Name + ' updates itself: open it and let it finish updating.')
    }
    return 'Its installer ran, but the version did not change. Try it again and answer anything it asks, or get the new version from its maker''s website.'
}

# SYSTEM, Administrators and Windows' own installer.
$TrustedSids = '^S-1-5-(18|32-544|80-956008885-3418522649-1831038044-1853292631-2271478464)$'

# Whether anyone but an administrator could change a file or put another in its place: by their
# rights on it, on its folder, and to rename or delete what is in the folders above. For one that is
# not there: whether they could add it.
function Test-OpenToOthers([string]$File) {
    $can = [Security.AccessControl.FileSystemRights]
    $sid = [Security.Principal.SecurityIdentifier]
    # (The first number is Windows' general "all" and "write" rights.)
    $swap = 0x50000000 -bor [int]($can::Delete -bor $can::DeleteSubdirectoriesAndFiles -bor $can::ChangePermissions -bor $can::TakeOwnership)
    try {
        $path = [IO.Path]::GetFullPath($File)
        $level = 0
        $add = [int]$can::WriteData
        if (-not [IO.File]::Exists($path)) {
            $level = 1
            $add = $add -bor [int]$can::AppendData   # (add a folder)
            while (-not [IO.Directory]::Exists($path)) { $path = [IO.Path]::GetDirectoryName($path) }
        }
        for (; $path; $level++) {
            if ($level -eq 0) { $acl = [IO.File]::GetAccessControl($path) } else { $acl = [IO.Directory]::GetAccessControl($path) }
            if ($acl.GetOwner($sid).Value -notmatch $TrustedSids) { return $true }
            $need = $swap
            if ($level -lt 2) { $need = $swap -bor $add }
            foreach ($rule in $acl.GetAccessRules($true, $true, $sid)) {
                if ($rule.AccessControlType -ne 'Allow' -or ($rule.PropagationFlags -band [Security.AccessControl.PropagationFlags]::InheritOnly)) { continue }
                if ($rule.IdentityReference.Value -notmatch $TrustedSids -and ([int]$rule.FileSystemRights -band $need)) { return $true }
            }
            $path = [IO.Path]::GetDirectoryName($path)
        }
        return $false
    } catch { return $true }
}

# The same for a key of the registry (-Deep: and all keys in it). Two names in the rights are nobody: S-1-3-0, whoever makes a
# key, and S-1-5-13, people on an old terminal server, whom Windows lets change the list of programs.
function Test-KeyOpen($Key, [switch]$Deep) {
    $can = [Security.AccessControl.RegistryRights]
    $sid = [Security.Principal.SecurityIdentifier]
    $need = 0x50000000 -bor [int]($can::SetValue -bor $can::CreateSubKey -bor $can::Delete -bor $can::ChangePermissions -bor $can::TakeOwnership)
    $acl = $Key.GetAccessControl()
    if ($acl.GetOwner($sid).Value -notmatch $TrustedSids) { return $true }
    foreach ($rule in $acl.GetAccessRules($true, $true, $sid)) {
        if ($rule.AccessControlType -ne 'Allow' -or ($rule.PropagationFlags -band [Security.AccessControl.PropagationFlags]::InheritOnly)) { continue }
        $who = $rule.IdentityReference.Value
        if ($who -notmatch $TrustedSids -and 'S-1-3-0', 'S-1-5-13' -notcontains $who -and ([int]$rule.RegistryRights -band $need)) { return $true }
    }
    foreach ($n in $(if ($Deep) { $Key.GetSubKeyNames() })) {
        $k = $Key.OpenSubKey($n)
        try { if (Test-KeyOpen $k -Deep) { return $true } } finally { if ($k) { $k.Dispose() } }
    }
    return $false
}

# Whether others could make a key lead to another one, which would then be deleted: they can change it, a key in it or one above
# it. (Or it cannot be looked at.)
function Test-KeyOpenToOthers($Key) {
    try {
        for ($at = $Key.Name; ($at = $at.Substring(0, $at.LastIndexOf('\'))).Contains('\'); ) { if (Test-KeyOpen (Get-Item -LiteralPath ('Registry::' + $at) -ErrorAction Stop)) { return $true } }
        return (Test-KeyOpen $Key -Deep)
    } catch { return $true }
}

# Whether others could change what a program's uninstall commands run: a file they name, or a program they
# name without its folder, which Windows then looks for in more places (not winget: it is started from its own).
function Test-OpenUninstaller($E) {
    $rm = Get-Remover $E $true
    foreach ($line in $E.UninstallString, $E.QuietUninstallString) {
        $c = Split-CommandLine $line $true
        if ($c -and $c.exe -notmatch '^([A-Z]:|\\)[\\/]' -and -not ($rm.kind -eq 'winget' -and $rm.exe -match '\\')) { return $true }
        if (@(Get-NamedFiles $line | Where-Object { Test-OpenToOthers $_ }).Count -gt 0) { return $true }
    }
    return $false
}

# ------------------------------------ programs without a working uninstaller --
# Some name no uninstaller, or its file is gone. Such a program of the whole PC can still go when the person chooses it:
# with its own uninstaller when that is found in its folder, else by hand. Its folder then goes to the Recycle Bin, never
# away for good: a person's own files can be in it.

# Whether a work or school looks after this PC (the same rule as in update\windows_update.ps1): it is joined to a domain or
# to Entra, or enrolled in device management. When it cannot be told, it counts as looked after. Its programs may be meant
# to stay, so they are not taken away by hand. Read once; tests set Managed.
function Test-ManagedPc {
    $U = $global:QacCoreUpd
    if ($null -eq $U.Managed) {
        $U.Managed = $true
        try {
            $U.Managed = [bool]((Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop).PartOfDomain -or
                @(Get-ChildItem -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\CloudDomainJoin\JoinInfo' -ErrorAction SilentlyContinue).Count -gt 0)
            # Not there on an old Windows.
            if (-not $U.Managed) { try { $U.Managed = [QacCore.Native]::Enrolled } catch {} }
        } catch {}
    }
    return $U.Managed
}

# Where programs live, and where they leave something behind (tests: throwaway places). users: each signed-in account's part
# of the registry. starts: the Startup folders. $Sid: only what is that account's.
function Get-RemovalPlaces([string]$Sid) {
    $users = @(Get-UninstallRoots | Where-Object { $_.scope -eq 'user' -and (-not $Sid -or $_.sid -eq $Sid) })
    $r = @{ sid = $Sid; registry = 'HKLM:\SOFTWARE'; services = 'HKLM:\SYSTEM\CurrentControlSet\Services'; installer = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Installer\Folders'
        users = @($users | ForEach-Object { $_.path -replace '(?i)\\Microsoft\\Windows\\CurrentVersion\\Uninstall$', '' })
        programs = @([Environment]::GetFolderPath('ProgramFiles'), [Environment]::GetFolderPath('ProgramFilesX86') | Where-Object { $_ } | Select-Object -Unique)
        links = @([Environment]::GetFolderPath('CommonPrograms'), [Environment]::GetFolderPath('CommonDesktopDirectory'))
        starts = @([Environment]::GetFolderPath('CommonStartup')) + @($users | ForEach-Object { Get-ProfileFolder $_.sid } | Where-Object { $_ } | ForEach-Object { $_ + '\AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Startup' }) }
    if ($Sid) { $r.registry = ''; $r.services = ''; $r.links = @(); $r.starts = @($r.starts | Select-Object -Skip 1) }
    return $r
}

# Whether a path is one of these folders, or in one.
function Test-Inside([string]$Path, $Folders) {
    foreach ($f in $Folders) { if (($Path.TrimEnd('\') + '\').StartsWith($f.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) { return $true } }
    return $false
}

# Whether a folder is on a fixed drive of this PC, and neither it nor one above it is a link. A place that someone else may
# have written is only looked at there: the network would be told who the administrator is.
function Test-LocalFolder([string]$Folder) {
    try {
        if ($Folder -notmatch '^[A-Za-z]:\\' -or ([IO.DriveInfo]$Folder.Substring(0, 1)).DriveType -ne 'Fixed') { return $false }
        $at = $Folder.Substring(0, 3)
        foreach ($part in $Folder.Substring(3).Split('\')) {
            $at = [IO.Path]::Combine($at, $part)
            if (([int][IO.File]::GetAttributes($at) -band 0x410) -ne 0x10) { return $false }
        }
        return $true
    } catch { return $false }
}

# Whether a file that Find-StartedFile gave was deleted since. (Not when it only cannot be seen any more: its drive is away,
# there is a link in its place, or this app may not look.)
function Test-FileGone([string]$File) {
    $at = $File.Substring(0, 3)
    if (-not (Test-LocalFolder $at)) { return $false }
    foreach ($part in $File.Substring(3).Split('\')) {
        $at = [IO.Path]::Combine($at, $part)
        try { if ([int][IO.File]::GetAttributes($at) -band 0x400) { return $false } }
        catch [IO.FileNotFoundException], [IO.DirectoryNotFoundException] { return $true }
        catch { return $false }
    }
    return $false
}

# Folders in Program Files that are Windows' own or shared by programs: nothing in them is taken away by hand.
$SharedFolders = '(?i)^(Common Files|WindowsApps|ModifiableWindowsApps|dotnet|Microsoft.*|Windows.*|Internet Explorer|Reference Assemblies|Uninstall Information|InstallShield Installation Information|MSBuild|PackageManagement|PowerShell|IIS.*|Hyper-V|RUXIM|UNP|rempl|Online Services)$'

# Folders that hold only a part of a program: its own folder is the one above.
$PartFolders = '(?i)^(application|app|bin|program|x64|x86|win32|win64|(un)?inst.*|setup.*)$'

function Test-HasDriver([string]$Folder) {
    return (@(Get-ChildItem -LiteralPath $Folder -Filter '*.sys' -Recurse -Force -ErrorAction SilentlyContinue | Select-Object -First 1).Count -gt 0)
}

# A path without the part that every program has there: C:\Program Files, an account's folder.
function Get-PathBelow([string]$Path, $Places) {
    foreach ($p in $Places.programs) { if (Test-Inside $Path @($p)) { return $Path.Substring([Math]::Min($Path.Length, $p.TrimEnd('\').Length + 1)) } }
    return ($Path -replace '(?i)^[A-Z]:\\(Program Files( \(x86\))?\\|ProgramData\\|Users\\[^\\]+\\(AppData\\(Local|Roaming|LocalLow)\\(Programs\\)?)?)?', '')
}

# Whether a text has a word of a program's name.
function Test-NameIn([string]$Name, [string]$Text) {
    foreach ($m in [regex]::Matches($Name, '[\p{L}\p{Nd}]{3,}')) { if ($Text -match ('(?<!\p{L})' + $m.Value)) { return $true } }
    return $false
}

# Words that say nothing about which program it is.
$CommonWords = '(?i)^(the|and|for|with|bit|x86|x64|win32|win64|version|edition|release|english|free|pro|plus|professional|standard|home|personal|business|enterprise|windows|microsoft|computer|desktop|mobile|web|net|online|internet|network|cloud|' +
    'software|systems?|programs?|apps?|applications?|common|shared|public|user|users|data|local|files?|folders?|services?|servers?|clients?|agents?|hosts?|helpers?|assistant|managers?|management|manage|tools?|toolkit|utility|utilities|support|runtime|drivers?|device|devices|' +
    'plugins?|addin|extensions?|components?|modules?|packages?|library|libraries|framework|platform|engine|core|suite|tests?|database|config|configuration|control|center|centre|security|updates?|updater|upgrade|maintenance|setup|install|installer|launcher|bin|lib|main|new|start|startup|tray|video|audio|sound|graphics)$'

# The words of a program's name that no other program on this PC has in its own ($Others: their uninstall entries). None for
# one of Microsoft's.
function Get-OwnWords([string]$Name, $Others) {
    if ($Name -match '(?i)^\s*(Microsoft|Windows)\b') { return }
    foreach ($m in [regex]::Matches($Name, '[\p{L}\p{Nd}]{3,}')) {
        if ($m.Value -match '\p{L}' -and $m.Value -notmatch $CommonWords -and -not @($Others | Where-Object { Test-NameIn $m.Value $_.DisplayName }).Count) { $m.Value }
    }
}

# Whether a file is this program's, by one of those words in its path, in what it says about itself ($Its: its version
# details) or in the name of what starts it ($Also). Never what is Microsoft's.
function Test-OwnFile([string]$File, $Its, $Words, [string]$Also, $Places) {
    $below = Get-PathBelow $File $Places
    if ($Its.CompanyName -match '(?i)^\s*Microsoft\b' -or $below -match '(?i)^(Common Files\\)?(Microsoft|Windows)') { return $false }
    $says = $below, $Also, $Its.ProductName, $Its.FileDescription, $Its.CompanyName -join ' | '
    # (Zoom: also ZoomUpdater, but not zooming.)
    foreach ($w in $Words) { if ([regex]::IsMatch($says, '(?<!\p{L})(?i:' + $w + ')(?!\p{Ll})')) { return $true } }
    return $false
}

# Whether a folder is not only this program's: it is a shared one or this app's, has no word of the program's name in its path
# (an entry can show another program's icon), or another program ($Others: their uninstall entries) names it or something in
# it, or has its own folder above it.
function Test-SharedFolder([string]$Folder, [string]$Name, $Others, $Places) {
    $below = Get-PathBelow $Folder $Places
    $leaf = [IO.Path]::GetFileName($Folder)
    # (An "uninstall" folder holds an uninstaller, not the program.)
    if ($below.Split('\')[0] -match $SharedFolders -or $leaf -match '(?i)^(un)?inst|^setup' -or (Test-Inside "$($global:QacCoreUpd.ScriptDir)" @($Folder))) { return $true }
    if (-not (Test-NameIn $Name $below)) { return $true }
    $in = $Folder + '\'
    foreach ($o in $Others) {
        foreach ($text in $o.InstallLocation, $o.DisplayIcon, $o.UninstallString, $o.QuietUninstallString) {
            if ([Environment]::ExpandEnvironmentVariables("$text").Replace('/', '\').Replace('\\', '\').IndexOf($in, [StringComparison]::OrdinalIgnoreCase) -ge 0) { return $true }
        }
        $named = @(Get-NamedFolders $o)
        foreach ($n in $named) {
            $up = [IO.Path]::GetDirectoryName($n)
            if ([IO.Path]::GetFileName($n) -match $PartFolders -and $Places.programs -notcontains $up) { $n = $up }
            if ((Test-Inside $Folder @($n)) -or (Test-Inside $n @($Folder))) { return $true }
        }
        # One that names no folder may be in this one, when it is a folder of their maker's: "Example" for "Example Reader".
        if (-not $named.Count -and $leaf -ne $Name -and $o.DisplayName -match ('^' + [regex]::Escape($leaf) + '(?!\w)')) { return $true }
    }
    return $false
}

# Folders in this one that Windows Installer put files in, for any program: those often name no folder in their entries.
function Get-InstallerFolders([string]$Folder, $Places) {
    $k = Get-Item -LiteralPath $Places.installer -ErrorAction SilentlyContinue
    if ($k) { foreach ($n in $k.GetValueNames()) { if ($n.StartsWith($Folder + '\', [StringComparison]::OrdinalIgnoreCase)) { $n } } }
}

# Why a program's folder cannot go to the Recycle Bin: '' when it can, 'driver' when a driver is in it, else 'no'. It must be
# below Program Files, only this program's, not lead elsewhere, and only administrators can change it.
function Get-FolderRefusal([string]$Folder, [string]$Name, $Others, $Places) {
    if (-not @($Places.programs | Where-Object { (Test-Inside $Folder @($_)) -and $Folder.Length -gt $_.Length + 1 }).Count) { return 'no' }
    for ($d = $Folder; $d; $d = [IO.Path]::GetDirectoryName($d)) {
        if ([IO.Directory]::Exists($d) -and ([IO.File]::GetAttributes($d) -band [IO.FileAttributes]::ReparsePoint)) { return 'no' }
    }
    if ((Test-OpenToOthers $Folder) -or (Test-SharedFolder $Folder $Name $Others $Places) -or @(Get-InstallerFolders $Folder $Places).Count) { return 'no' }
    if (Test-HasDriver $Folder) { return 'driver' }
    return ''
}

# What the uninstall entries of all programs but this one name, hidden ones too.
function Get-OtherEntries([string]$Key) {
    foreach ($root in @(Get-UninstallRoots)) {
        foreach ($k in @(Get-ChildItem -LiteralPath $root.path -ErrorAction SilentlyContinue)) {
            if (($root.path + '\' + $k.PSChildName) -eq $Key) { continue }
            $e = @{}
            foreach ($n in 'DisplayName', 'InstallLocation', 'DisplayIcon', 'UninstallString', 'QuietUninstallString') { $e[$n] = "$($k.GetValue($n))" }
            $e
        }
    }
}

# A program's own uninstaller, still in its folder though its entry does not name it: a Chromium browser keeps one with each
# version, Inno Setup one beside the program. $null when there is none, or others could change it.
function Find-OwnUninstaller([string]$Folder) {
    $r = $null
    $versions = @(Get-ChildItem -LiteralPath ($Folder + '\Application') -ErrorAction SilentlyContinue | Where-Object { $_.PSIsContainer -and $_.Name -match '^\d+(\.\d+){1,3}$' } | Sort-Object { [version]$_.Name } -Descending)
    foreach ($v in $versions) {
        $exe = $v.FullName + '\Installer\setup.exe'
        if (-not $r -and [IO.File]::Exists($exe)) { $r = @{ exe = $exe; args = '--uninstall --force-uninstall --system-level' } }
    }
    $exe = $Folder + '\unins000.exe'
    if (-not $r -and [IO.File]::Exists($exe) -and [IO.File]::Exists($Folder + '\unins000.dat')) { $r = @{ exe = $exe; args = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART' } }
    if ($r -and (Test-OpenToOthers $r.exe)) { return $null }
    return $r
}

# Whether a folder is really gone, and not only closed to this app: the first one above it that is there can be looked into,
# and is on a built-in drive (another one may only be unplugged).
function Test-FolderGone([string]$Folder) {
    try {
        if ((New-Object IO.DriveInfo ([IO.Path]::GetPathRoot($Folder))).DriveType -ne 'Fixed') { return $false }
        for ($d = $Folder; $d; $d = [IO.Path]::GetDirectoryName($d)) {
            if ([IO.Directory]::Exists($d)) { [void][IO.Directory]::GetFileSystemEntries($d); return ($d -ne $Folder) }
        }
    } catch {}
    return $false
}

# How a program of the whole PC can go whose uninstaller is missing, or that Windows offers no Remove for. $null: like any
# other program. Else how: 'named' with its uninstaller, which is there; 'own' with one found in its folder (exe, args);
# 'folder' by hand; 'entry' only its entry is left; '' not at all, and lock says why. folders: what goes by hand. note: what
# the list says about it.
function Get-OtherRemoval($P, $E) {
    # (The made-up programs of a test list are looked for only when it says they are real.)
    if (-not $E -or $P.scope -ne 'machine' -or ($P.test -and -not $P.test.Real)) { return $null }
    # Windows Installer and winget know their programs themselves.
    if ((Get-Remover $E $true).kind -match '^(msi|winget)$' -or $E.WindowsInstaller -eq 1 -or "$($E.QuietUninstallString)" -match '(?i)msiexec') { return $null }
    # The files its commands name, and the one they start when that is not there. A helper of Windows, such as rundll32,
    # only runs what else is named.
    $files = @(foreach ($line in $E.UninstallString, $E.QuietUninstallString) {
        Get-NamedFiles "$line"
        $c = Split-CommandLine "$line" $true
        if ($c -and $c.exe -match '^([A-Z]:|\\)[\\/]' -and -not [IO.File]::Exists($c.exe)) { $c.exe }
    })
    $mine = @($files | Where-Object { -not (Test-Inside $_ @([Environment]::GetFolderPath('Windows'))) })
    if ($mine.Count) { $files = $mine }
    $there = @($files | Where-Object { [IO.File]::Exists($_) }).Count -gt 0
    $missing = -not $there -and ($files.Count -gt 0 -or "$($E.UninstallString)$($E.QuietUninstallString)".Trim() -eq '')
    if (-not $missing -and $E.NoRemove -ne 1) { return $null }
    $r = @{ how = ''; exe = ''; args = ''; folders = @(); note = ''; lock = 'It has no uninstaller.' }
    # Never what Windows, devices or other programs need, or what a work or school may want to stay.
    if ((Test-ManagedPc) -or $P.name -match $KeepNames -or $P.name -match $NeededNames -or (Test-SystemPart "$($E.UninstallString)" "$($E.KeyName)")) { return $r }
    if (("$($E.Publisher)" -match '(?i)^Microsoft\b' -or $P.name -match '(?i)^(Microsoft|Windows)\b') -and -not (Test-UpgradeTool $P.name)) { return $r }
    $makers = 'Remove it with its maker''s own removal tool.'
    if (Test-AntivirusProgram $P.name @(Get-AntivirusNames)) { $r.lock = $makers; return $r }
    $own = Get-ProgramFolder $E $true
    if (-not $missing) {
        if ($own -and (Test-HasDriver $own)) { $r.lock = $makers }
        elseif ($there) { $r.how = 'named'; $r.lock = ''; $r.note = 'Windows does not offer to remove it, but its uninstaller is there.' }
        return $r
    }
    # Its folder, or where it was: gone when nothing it names is there any more. A browser's program is in its folder's
    # Application.
    $places = Get-RemovalPlaces
    $was = @(Get-NamedFolders $E)
    $gone = -not $own
    if ($gone) {
        $icon = [Environment]::ExpandEnvironmentVariables(("$($E.DisplayIcon)" -replace ',\s*-?\d+\s*$', '').Trim().Trim('"'))
        if (-not $was.Count -or [IO.File]::Exists($icon) -or @($was | Where-Object { -not (Test-FolderGone $_) }).Count) { return $r }
        $own = $was[0]
    }
    # (Its icon's folder can be a part of its uninstaller's.)
    if (-not "$($E.InstallLocation)".Trim()) { foreach ($f in $was) { if (Test-Inside $own @($f)) { $own = $f } } }
    $up = [IO.Path]::GetDirectoryName($own)
    if ([IO.Path]::GetFileName($own) -eq 'Application' -and $places.programs -notcontains $up) { $own = $up }
    $others = @(Get-OtherEntries $P.key)
    $why = Get-FolderRefusal $own $P.name $others $places
    if (-not $why) {
        $r.folders = @($own)
        # The same folder under the other Program Files: its updater often lives there.
        foreach ($a in $places.programs) {
            foreach ($b in $places.programs) {
                if ($a -eq $b -or -not (Test-Inside $own @($a))) { continue }
                $twin = $b + $own.Substring($a.Length)
                $no = Get-FolderRefusal $twin $P.name $others $places
                if ($no -eq 'driver') { $why = $no } elseif (-not $no) { $r.folders += $twin }
            }
        }
    }
    if ($why -eq 'driver') { $r.folders = @(); $r.lock = $makers; return $r }
    if ($why -and -not $gone) { return $r }
    $r.lock = ''
    if (@($r.folders | Where-Object { [IO.Directory]::Exists($_) }).Count -eq 0) {
        $r.how = 'entry'; $r.note = 'Only its name is left in the list of programs.'
        return $r
    }
    $r.how = 'folder'; $r.note = 'It has no uninstaller, so Remove moves its folder to the Recycle Bin.'
    $self = @($r.folders | ForEach-Object { Find-OwnUninstaller $_ } | Where-Object { $_ })[0]
    if ($self) { $r.how = 'own'; $r.exe = $self.exe; $r.args = $self.args; $r.note = 'Its own uninstaller is still in its folder, so Remove uses that.' }
    return $r
}

# ---- which entries are a program's: only what leads into its folders, and nowhere else. In doubt an entry stays.

# Variables that mean the same place for everyone on this PC.
$PcVariables = 'SystemRoot', 'windir', 'SystemDrive', 'ProgramFiles', 'ProgramFiles(x86)', 'ProgramW6432', 'CommonProgramFiles', 'CommonProgramFiles(x86)', 'CommonProgramW6432', 'ProgramData', 'ALLUSERSPROFILE', 'PUBLIC'

# A text of the registry with its variables filled in, as far as they are known. $At is the key it is from: an account's own
# variables count only in its own part, and Program Files not in the 32-bit part, where it can be either.
function Expand-PlaceText([string]$Text, [string]$At) {
    if ($Text.IndexOf('%') -lt 0) { return $Text }
    $of = $(if ($At -match '(?i)^HKEY_USERS\\(S-1-[\d-]+)\\') { Get-ProfileFolder $Matches[1] } elseif ($At -match '(?i)^HKEY_CURRENT_USER\\') { [Environment]::GetFolderPath('UserProfile') })
    return [regex]::Replace($Text, '%([A-Za-z_][\w()]*)%', {
        param($m)
        $n = $m.Groups[1].Value
        $v = ''
        if ($PcVariables -contains $n) { if ($At -notmatch '(?i)\\WOW6432Node\\' -or $n -notmatch '(?i)^(Common)?ProgramFiles$') { $v = [Environment]::GetEnvironmentVariable($n) } }
        elseif ($of) { $v = switch ($n) { 'USERPROFILE' { $of } 'APPDATA' { $of + '\AppData\Roaming' } 'LOCALAPPDATA' { $of + '\AppData\Local' } } }
        if ($v) { $v } else { $m.Value }
    })
}

# The places on a drive or the network that such a text names, each up to its closing quote, the next sign no file name can
# have or the next place. '?' for one that cannot be told: an unknown variable, a way back up (..), a short name (PROGRA~1) of something that is
# gone, a path as Linux writes it.
$PlaceStarts = '(?i)(?<![a-z0-9])[a-z]:[\\/]|(?<![^\s"''=,;(@])\\\\(?![\\.?])|(?<odd>%[a-z_][\w()]+%|\\Device\\|(?<!\w)~[\\/]|(?<![\w:/.~\\-])/([\w.~-]+/)+)'
function Get-NamedPlaces([string]$Text, [string]$At) {
    $t = Expand-PlaceText $Text $At
    for ($m = [regex]::Match($t, $PlaceStarts); $m.Success; $m = $next) {
        $next = $m.NextMatch()
        if ($m.Groups['odd'].Success) { '?'; continue }
        $p = [regex]::Split($t.Substring($m.Index, $(if ($next.Success) { $next.Index } else { $t.Length }) - $m.Index), '["<>|?*\x00-\x1f]')[0]
        if ($m.Index -gt 0 -and $t[$m.Index - 1] -eq "'") { $p = $p.Split("'")[0] }
        # (A list: C:\One;C:\Two.)
        $p = [regex]::Split($p, ';(?=\s*(?:$|[A-Za-z]:[\\/]|%|\\\\))')[0]
        $p = $(if ($p.StartsWith('\\')) { '\' }) + [regex]::Replace($p.Replace('/', '\'), '\\{2,}', '\').TrimEnd(' ')
        if ($p -match '\\\.{1,2}(\\|$)') { '?'; continue }
        if ($p -match '^[A-Za-z]:\\.*~\d') {
            $at = $p.Substring(0, 3)
            foreach ($part in $p.Substring(3).Split('\')) {
                if ($part -notmatch '~\d') { $at = $at.TrimEnd('\') + '\' + $part; continue }
                try { $is = @(if (Test-LocalFolder $at) { [IO.Directory]::GetFileSystemEntries($at, $part) }) } catch { $is = @() }
                if ($is.Count -ne 1) { $at = '?'; break }
                $at = $is[0]
            }
            $p = $at
        }
        $p
    }
}

# Where a text leads: 1 into these folders, 2 elsewhere, 3 both, 0 nowhere (or only to what is Windows' own).
function Get-TextLeads([string]$Text, $Folders, [string]$At) {
    $r = 0
    foreach ($p in @(Get-NamedPlaces $Text $At)) {
        if (Test-Inside $p $Folders) { $r = $r -bor 1 } elseif (-not (Test-Inside $p @("$env:SystemRoot"))) { $r = $r -bor 2 }
    }
    return $r
}

# The same for a command, when what it starts is in these folders, else 0. Some of Windows' own programs only start what they
# are given.
$Starters = '(?i)^(rundll32|regsvr32|wscript|cscript|mshta|cmd|powershell|explorer)\.exe$'
function Get-LineLeads([string]$Line, $Folders, [string]$At) {
    $leads = Get-TextLeads $Line $Folders $At
    if (-not ($leads -band 1)) { return 0 }
    try {
        $c = Split-CommandLine (Expand-PlaceText $Line $At) $false
        if (-not $c) { return 0 }
        if ((Get-TextLeads $c.exe $Folders $At) -eq 1) { return $leads }
        # (Not more than one thing.)
        if ((Test-Inside $c.exe @("$env:SystemRoot")) -and [IO.Path]::GetFileName($c.exe) -match $Starters -and $c.args -notmatch '[&|;<>^\r\n]') { return $leads }
    } catch {}
    return 0
}

# The file that a command starts, when that is certain: written with its ending, and there, on a drive of this PC. Never another
# one with a similar name. For those programs of Windows it is the first file they are given.
function Find-StartedFile([string]$Line, [string]$At) {
    $t = Expand-PlaceText $Line $At
    $c = Split-CommandLine $t $false
    if (-not $c) { return }
    $file = $c.exe
    if ((Test-Inside $file @("$env:SystemRoot")) -and [IO.Path]::GetFileName($file) -match $Starters) {
        $m = [regex]::Match($c.args, '(?i)"([a-z]:[\\/][^"]+)"|(?<!\S)([a-z]:[\\/][^\s",]+)')
        $file = $m.Groups[1].Value + $m.Groups[2].Value
    # (Without quotes, and more of a path behind it: it cannot be told where its name ends.)
    } elseif (-not $t.TrimStart().StartsWith('"') -and $c.args -match '\\') { return }
    $file = @(Get-NamedPlaces ('"' + $file + '"') $At)
    if ($file.Count -ne 1 -or $file[0] -notmatch '^[A-Za-z]:\\.*[^\\]\.[A-Za-z0-9]{2,4}$') { return }
    try { if ((Test-LocalFolder ([IO.Path]::GetDirectoryName($file[0]))) -and -not ([int][IO.File]::GetAttributes($file[0]) -band 0x410)) { return $file[0] } } catch {}
}

# Whether a key is really where its name says, and not where a link leads.
function Test-TrueKey($Key) {
    $name = $Key.Name.TrimEnd('\') -replace '^HKEY_LOCAL_MACHINE\\', '\REGISTRY\MACHINE\' -replace '^HKEY_USERS\\', '\REGISTRY\USER\' -replace '^HKEY_CURRENT_USER\\', ('\REGISTRY\USER\' + [Security.Principal.WindowsIdentity]::GetCurrent().User.Value + '\')
    return (([QacCore.Exact]::KeyName($Key.Handle) -replace '(?i)^(\\REGISTRY\\MACHINE\\SYSTEM\\)ControlSet\d+\\', '$1CurrentControlSet\') -eq $name)
}

# Where a key leads with all in it, the names of its values too. Something in it that cannot be read or saved, or a link to
# another part of the registry, counts as elsewhere.
function Get-KeyLeads($Key, $Folders) {
    try {
        if (-not (Test-TrueKey $Key)) { return 3 }
        $r = 0
        foreach ($n in $Key.GetValueNames()) {
            $kind = "$($Key.GetValueKind($n))"
            if ('String', 'ExpandString', 'MultiString', 'DWord', 'QWord', 'Binary', 'None' -notcontains $kind -or $n -match '[\r\n\0]') { return 3 }
            $r = $r -bor (Get-TextLeads $n $Folders $Key.Name)
            $v = $Key.GetValue($n, $null, 'DoNotExpandEnvironmentNames')
            if ($kind -like '*String') { foreach ($x in $v) { $r = $r -bor (Get-TextLeads "$x" $Folders $Key.Name) } }
            # (A path in other data counts only when it leads elsewhere.)
            if ($kind -eq 'Binary') {
                foreach ($x in [Text.Encoding]::Unicode.GetString($v), [Text.Encoding]::GetEncoding(28591).GetString($v)) {
                    foreach ($m in [regex]::Matches($x, '(?<![A-Za-z0-9])[A-Za-z]:\\[\w ][^"<>|?*\x00-\x1f]+')) { $r = $r -bor ((Get-TextLeads $m.Value $Folders '') -band 2) }
                }
            }
        }
        foreach ($n in $Key.GetSubKeyNames()) {
            $k = $Key.OpenSubKey($n)
            if (-not $k) { return 3 }
            try { $r = $r -bor (Get-KeyLeads $k $Folders) } finally { $k.Dispose() }
        }
        return $r
    } catch { return 3 }
}

# Windows' own names for kinds of files and addresses, the parts of the registry that are not one maker's, and the parts of a
# program's own key where other programs register themselves.
$WindowsClasses = '(?i)^(\W.*|\w+file|https?|ftp|mailto|folder|directory|drive|unknown)$'
$SharedKeys = '(?i)^(Classes|Clients|Microsoft.*|ODBC|Policies|RegisteredApplications|Windows.*|WOW6432Node)$'
$SharedParts = '(?i)^\[.*\\([\w ]*Extensions?|NativeMessagingHosts|Plug-?ins?|Add-?(ins?|ons?)|Components?|Modules?|Providers?|Hosts?)(\\.*)?\]$'

# All that starts with Windows or at a sign-in: services, tasks, the Run lists, what runs when an account first signs in, the
# Startup folders. lines: the commands it runs. also: what else must not lead elsewhere. at: the key it is from. path: its
# key or file; value: which value of that key; whole: all of the key counts.
function Get-StartEntries($Places) {
    foreach ($s in @(if ($Places.services) { Get-CimInstance -ClassName Win32_Service -ErrorAction SilentlyContinue })) {
        # (One that only keeps another program running names that in its key.)
        @{ kind = 'service'; name = "$($s.DisplayName)"; item = $s; lines = @("$($s.PathName)"); path = $Places.services + '\' + $s.Name; whole = $true }
    }
    foreach ($t in @(Get-ScheduledTask -ErrorAction SilentlyContinue)) {
        if ($Places.sid) {
            $who = "$($t.Principal.UserId)"
            try { if ($who -notmatch '^S-1-') { $who = (New-Object Security.Principal.NTAccount($who)).Translate([Security.Principal.SecurityIdentifier]).Value } } catch { continue }
            if ($who -ne $Places.sid) { continue }
        }
        # (All it does, not only a part: one that starts no program has an empty line.)
        $does = @($t.Actions)
        @{ kind = 'task'; name = "$($t.TaskName)"; item = $t; lines = @($does | ForEach-Object { if ($_.Execute) { '"' + "$($_.Execute)".Trim().Trim('"') + '" ' + $_.Arguments } else { '' } }); also = @($does | ForEach-Object { "$($_.WorkingDirectory)" }) }
    }
    $win = '\Microsoft\Windows\CurrentVersion\'
    $both = @(if ($Places.registry) { $Places.registry; $Places.registry + '\WOW6432Node' })
    foreach ($part in $both + @($Places.users)) {
        foreach ($sub in 'Run', 'RunOnce') {
            $k = Get-Item -LiteralPath ($part + $win + $sub) -ErrorAction SilentlyContinue
            if (-not $k -or -not (Test-TrueKey $k)) { continue }
            foreach ($n in $k.GetValueNames()) { @{ kind = 'value'; name = $n; path = $k.PSPath; value = $n; at = $k.Name; lines = @("$($k.GetValue($n, $null, 'DoNotExpandEnvironmentNames'))") } }
        }
    }
    foreach ($part in $both) {
        foreach ($k in @(Get-ChildItem -LiteralPath ($part + '\Microsoft\Active Setup\Installed Components') -ErrorAction SilentlyContinue)) {
            @{ kind = 'key'; name = $k.PSChildName; path = $k.PSPath; at = $k.Name; lines = @("$($k.GetValue('StubPath', $null, 'DoNotExpandEnvironmentNames'))"); whole = $true }
        }
    }
    Get-ShortcutEntries $Places.starts
}

# ($Deep: in the folders below as well. Windows starts only what is in a Startup folder itself.)
function Get-ShortcutEntries($Places, [switch]$Deep) {
    $shell = New-Object -ComObject WScript.Shell
    foreach ($f in @(foreach ($p in $Places) { if ($p -and (Test-LocalFolder $p)) { Get-ChildItem -LiteralPath $p -Filter '*.lnk' -Recurse:$Deep -ErrorAction SilentlyContinue | Where-Object { -not ([int]$_.Attributes -band 0x400) } | ForEach-Object { $_.FullName } } }) | Select-Object -Unique) {
        try { $s = $shell.CreateShortcut($f); @{ kind = 'shortcut'; name = [IO.Path]::GetFileNameWithoutExtension($f); path = $f; lines = @('"' + $s.TargetPath + '" ' + $s.Arguments); also = @("$($s.IconLocation)") } } catch {}
    }
}

# Where such an entry leads: 0 when what it starts is not in these folders, else as Get-TextLeads.
function Get-EntryLeads($Entry, $Folders) {
    $r = 0
    foreach ($line in $Entry.lines) { $one = Get-LineLeads $line $Folders $Entry.at; $r = $r -bor $(if ($one) { $one } else { 2 }) }
    if (-not ($r -band 1)) { return 0 }
    foreach ($x in $Entry.also) { $r = $r -bor ((Get-TextLeads $x $Folders '') -band 2) }
    if ($Entry.whole) { $k = Get-Item -LiteralPath $Entry.path -ErrorAction SilentlyContinue; $r = $r -bor $(if ($k) { Get-KeyLeads $k $Folders } else { 2 }) }
    return $r
}

# What outside its folders is only this program's: what starts it, its shortcuts for all accounts, its firewall rules, what
# registers it as a browser, for kinds of files or by its file's name, and its own key (named as its folder is below Program
# Files, Maker\Program). Each leads into its folders by itself. When it also leads elsewhere it is not only this program's:
# then it is marked leave.
function Get-ProgramTraces($Folders, $Places, [string]$Name) {
    $found = {
        param([string]$Kind, [string]$Shown, [int]$Leads, $Where)
        if (-not ($Leads -band 1)) { return }
        # (PowerShell would read a / in the name of a key as the start of another one.)
        $t = @{ kind = $Kind; name = $Shown; leave = ($Leads -ne 1 -or "$($Where.path)" -match '^(.*::)?HKEY_.*/') }
        foreach ($n in $Where.Keys) { $t[$n] = $Where[$n] }
        $t
    }
    # A whole key, when what it starts ($Line) is in these folders.
    $whole = {
        param([string]$Shown, $Key, $Line)
        $leads = Get-LineLeads "$Line" $Folders $Key.Name
        if ($leads -band 1) { & $found 'key' $Shown ($leads -bor (Get-KeyLeads $Key $Folders)) @{ path = 'Registry::' + $Key.Name } }
    }
    $opens = { param($Key) $k = $Key.OpenSubKey('shell\open\command'); if ($k) { try { $k.GetValue('', $null, 'DoNotExpandEnvironmentNames') } finally { $k.Dispose() } } }
    $links = @(Get-StartEntries $Places)
    $seen = @($links | Where-Object { $_.kind -eq 'shortcut' } | ForEach-Object { $_.path })
    foreach ($s in $links + @(Get-ShortcutEntries $Places.links -Deep | Where-Object { $seen -notcontains $_.path })) {
        $leads = Get-EntryLeads $s $Folders
        if ($leads -band 1) { $s.leave = ($leads -ne 1 -or ($s.kind -eq 'key' -and $s.name.Contains('/'))); $s }
    }
    $both = $Places.registry, ($Places.registry + '\WOW6432Node')
    $rules = Get-Item -LiteralPath ($Places.services + '\SharedAccess\Parameters\FirewallPolicy\FirewallRules') -ErrorAction SilentlyContinue
    foreach ($n in $(if ($rules) { $rules.GetValueNames() })) {
        $x = "$($rules.GetValue($n))"
        if ($x -notmatch '(?i)\|App=([^|]+)\|') { continue }
        $exe = @(Get-NamedPlaces $Matches[1] '')[0]
        $leads = Get-TextLeads $Matches[1] $Folders ''
        if (-not ($leads -band 1)) { continue }
        # A person can make a rule for it that is meant for something else: its own has its name, or the one Windows gives it.
        $shown = $(if ($x -match '(?i)\|Name=([^|]+)\|') { $Matches[1] } else { $n })
        $says = $shown + ' ' + $(if ($x -match '(?i)\|EmbedCtxt=([^|]+)\|') { $Matches[1] })
        $names = @([IO.Path]::GetFileName($exe), [IO.Path]::GetFileNameWithoutExtension($exe)) + @(try { [Diagnostics.FileVersionInfo]::GetVersionInfo($exe).FileDescription } catch {})
        if (-not ($names -contains $shown -or (Test-NameIn $Name $says) -or ($shown -like '@*' -and (Get-TextLeads $shown $Folders '') -eq 1))) { $leads = 3 }
        & $found 'firewall rule' $shown $leads @{ path = $rules.PSPath; value = $n }
    }
    # Its own keys, and which keys go.
    $goes = @()
    foreach ($o in @(foreach ($f in $Folders) { foreach ($p in $Places.programs) { if (Test-Inside $f @($p)) { $f.Substring($p.TrimEnd('\').Length + 1) } } }) | Select-Object -Unique) {
        # (Never one with a single name: that can be a maker's, for all its programs.)
        if ($o -notmatch '\\' -or $o.Split('\')[0] -match $SharedKeys) { continue }
        foreach ($part in $both) {
            $k = Get-Item -LiteralPath ($part + '\' + $o) -ErrorAction SilentlyContinue
            if (-not $k) { continue }
            $leads = Get-KeyLeads $k $Folders
            if ($leads -eq 1 -and @(Get-RegLines $k | Where-Object { $_ -match $SharedParts }).Count) { $leads = 3 }
            $t = & $found 'key' $o $leads @{ path = 'Registry::' + $k.Name }
            if ($t) { $t; if (-not $t.leave) { $goes += $k.Name + '\' } }
        }
    }
    foreach ($k in @(Get-ChildItem -LiteralPath ($Places.registry + '\Clients\StartMenuInternet') -ErrorAction SilentlyContinue)) {
        $t = & $whole $k.PSChildName $k (& $opens $k)
        if ($t) { $t; if (-not $t.leave) { $goes += $k.Name + '\' } }
    }
    # What it said it can open: it is registered under its name, with a class of its own for each kind of file and address.
    # its: 1 a class that goes, 2 one that stays, 0 there is none. (Not with Get-Item: that takes long among the thousands.)
    $classes = Get-Item -LiteralPath ($Places.registry + '\Classes') -ErrorAction SilentlyContinue
    $known = Get-Item -LiteralPath ($Places.registry + '\RegisteredApplications') -ErrorAction SilentlyContinue
    $its = @{}
    $done = @{}
    foreach ($n in $(if ($known -and $classes) { $known.GetValueNames() })) {
        $to = "$($known.GetValue($n))".Trim('\')
        if ($to -notmatch '(?i)^SOFTWARE\\(.+)$') { continue }
        $can = $Places.registry + '\' + $Matches[1]
        $mine = @(); $stays = 0
        foreach ($part in 'FileAssociations', 'URLAssociations') {
            $k = Get-Item -LiteralPath ($can + '\' + $part) -ErrorAction SilentlyContinue
            foreach ($what in $(if ($k) { $k.GetValueNames() })) {
                $class = "$($k.GetValue($what))"
                if ($class -match $WindowsClasses -or ($class + $what) -match '[\\/]') { continue }
                if (-not $its.ContainsKey($class)) {
                    $its[$class] = 2
                    try {
                        $c = $classes.OpenSubKey($class)
                        if (-not $c) { $its[$class] = 0 }
                        else { try { $t = & $whole $class $c (& $opens $c); if ($t) { $t; if (-not $t.leave) { $its[$class] = 1 } } } finally { $c.Dispose() } }
                    } catch {}
                }
                if ($its[$class] -eq 1) { $mine += , @($class, $what) } elseif ($its[$class] -eq 2) { $stays++ }
            }
        }
        $k = Get-Item -LiteralPath $can -ErrorAction SilentlyContinue
        $leads = 0
        if ($k -and @($goes | Where-Object { ($k.Name + '\').StartsWith($_, [StringComparison]::OrdinalIgnoreCase) }).Count) { $leads = 1 }
        elseif ($mine.Count) { $leads = $(if ($stays -or -not $k -or ((Get-KeyLeads $k $Folders) -band 2)) { 3 } else { 1 }) }
        & $found 'value' $n $leads @{ path = $known.PSPath; value = $n }
        foreach ($m in $mine) {
            $with = $m[1] + '\OpenWithProgids'
            if ($done[$with + '\' + $m[0]]) { continue }
            $done[$with + '\' + $m[0]] = $true
            $k = $classes.OpenSubKey($with)
            if ($k) { try { if ($k.GetValueNames() -contains $m[0] -and (Test-TrueKey $k)) { & $found 'value' ($m[1] + ' ' + $m[0]) 1 @{ path = 'Registry::' + $k.Name; value = $m[0] } } } finally { $k.Dispose() } }
        }
    }
    $apps = $(if ($classes) { $classes.OpenSubKey('Applications') })
    foreach ($n in $(if ($apps) { $apps.GetSubKeyNames() })) { try { $k = $apps.OpenSubKey($n); if ($k) { & $whole $n $k (& $opens $k) } } catch {} finally { if ($k) { $k.Dispose() } } }
    foreach ($k in @(Get-ChildItem -LiteralPath ($Places.registry + '\Microsoft\Windows\CurrentVersion\App Paths') -ErrorAction SilentlyContinue)) { & $whole $k.PSChildName $k $k.GetValue('', $null, 'DoNotExpandEnvironmentNames') }
}

# ---- a copy first: what is taken out of the registry can be put back

function Format-RegHex([int]$Type, $Bytes) {
    $s = [BitConverter]::ToString([byte[]]@($Bytes)).ToLowerInvariant().Replace('-', ',')
    return $(if ($Type -eq 3) { 'hex:' } else { 'hex({0:x}):' -f $Type }) + ($s -replace '((?:..,){25})(?=.)', "`$1\`r`n  ")
}

# A key of the registry with all in it, or only one of its values, as lines of a .reg file. Throws when a value cannot be
# written down.
function Get-RegLines($Key, $Only = $null) {
    ''
    '[' + $Key.Name + ']'
    $utf = [Text.Encoding]::Unicode
    foreach ($n in $(if ($null -ne $Only) { @($Only) } else { $Key.GetValueNames() })) {
        $v = $Key.GetValue($n, $null, 'DoNotExpandEnvironmentNames')
        $kind = $Key.GetValueKind($n)
        if ($null -eq $v -or $n -match '[\r\n\0]') { throw ('The value "' + $n + '" of ' + $Key.Name + ' cannot be saved.') }
        $text = switch ("$kind") {
            'String' { if ("$v" -match '[\x00-\x1f]') { Format-RegHex 1 $utf.GetBytes("$v" + [char]0) } else { '"' + "$v".Replace('\', '\\').Replace('"', '\"') + '"' } }
            'ExpandString' { Format-RegHex 2 $utf.GetBytes("$v" + [char]0) }
            'MultiString' { Format-RegHex 7 $utf.GetBytes((@($v | ForEach-Object { $_ + [char]0 }) -join '') + [char]0) }
            # (Some programs save a number in the wrong size.)
            'DWord' { if ($v -is [int]) { 'dword:{0:x8}' -f $v } else { Format-RegHex 4 $(if ($v -is [long]) { [BitConverter]::GetBytes($v) } else { $v }) } }
            'QWord' { Format-RegHex 11 $(if ($v -is [long]) { [BitConverter]::GetBytes($v) } else { $v }) }
            'Binary' { Format-RegHex 3 $v }
            'None' { Format-RegHex 0 $v }
            default { throw ('The value "' + $n + '" of ' + $Key.Name + ' cannot be saved.') }
        }
        $(if ($n) { '"' + $n.Replace('\', '\\').Replace('"', '\"') + '"' } else { '@' }) + '=' + $text
    }
    if ($null -ne $Only) { return }
    foreach ($n in $Key.GetSubKeyNames()) {
        $k = $null
        try { $k = $Key.OpenSubKey($n) } catch {}
        if (-not $k) { '; (' + $Key.Name + '\' + $n + ' could not be read)'; continue }
        try { Get-RegLines $k } finally { $k.Dispose() }
    }
}

# What a trace holds now, in the way it is saved: lines of a .reg file, a task as Windows writes it down, a shortcut's bytes.
function Get-TraceText($Trace) {
    switch ($Trace.kind) {
        'task' { return "$(Export-ScheduledTask -TaskName $Trace.item.TaskName -TaskPath $Trace.item.TaskPath -ErrorAction Stop)" }
        'shortcut' { return [Convert]::ToBase64String([QacCore.Exact]::Read($Trace.path)) }
        default { return (@(Get-RegLines (Get-Item -LiteralPath $Trace.path -ErrorAction Stop) $Trace.value) -join "`r`n") }
    }
}

# Whether it is still there, as it was read (was). A service writes into its own key: what it runs must be the same.
function Test-SameTrace($Trace) {
    try {
        if ($Trace.kind -ne 'service') { return ((Get-TraceText $Trace) -ceq $Trace.was) }
        $k = Get-Item -LiteralPath $Trace.path -ErrorAction Stop
        # (DeleteFlag: it is deleted already, and goes at the next restart.)
        return ($null -eq $k.GetValue('DeleteFlag') -and $Trace.was.Contains(@(Get-RegLines $k 'ImagePath')[-1]))
    } catch { return $false }
}

# Saves what is taken out for a program (its traces, its uninstall entry among them) in the folder "removed" of the app's data: a
# .reg file, which Registry Editor puts back (File, Import), its tasks as Task Scheduler saves them, and its shortcuts. Each
# file is read again to see that it is all there. Returns that folder, or '' when nothing of the registry or a task was saved.
# Throws when it cannot be saved.
function Save-RemovedCopy($Traces, [string]$Name) {
    foreach ($t in $Traces) { if ($null -eq $t.was) { $t.was = Get-TraceText $t } }
    if (@($Traces).Count -eq 0) { return '' }
    $data = $global:QacCoreUpd.DataDir
    if (-not $data) { throw 'There is no folder to save it in.' }
    $dir = [IO.Path]::Combine($data, 'removed')
    [void][IO.Directory]::CreateDirectory($dir)
    $safe = { param($Text) $s = ("$Text" -replace '[^\p{L}\p{Nd} ._()-]', '_').Trim(); $s.Substring(0, [Math]::Min($s.Length, 80)) }
    $text = { param([string]$Text) , [byte[]]([Text.Encoding]::Unicode.GetPreamble() + [Text.Encoding]::Unicode.GetBytes($Text)) }
    # (Never over another copy: two tasks can have the same name, and two programs can go in the same second.)
    $write = {
        param([string]$To, [string]$End, [byte[]]$Bytes)
        $free = $To + $End
        for ($i = 2; [IO.File]::Exists($free); $i++) { $free = $To + ' (' + $i + ')' + $End }
        $f = [IO.File]::Open($free, 'CreateNew', 'Write', 'None')
        try { $f.Write($Bytes, 0, $Bytes.Length); $f.Flush($true) } finally { $f.Dispose() }
        if ([Convert]::ToBase64String([IO.File]::ReadAllBytes($free)) -cne [Convert]::ToBase64String($Bytes)) { throw ('It cannot be read back: ' + $free) }
    }
    $file = $dir + '\' + (Format-Stamp (Get-Date) 'yyyy-MM-dd HHmmss') + ' ' + (& $safe $Name)
    foreach ($t in $Traces) {
        if ($t.kind -eq 'task') { & $write ($file + ', task ' + (& $safe $t.name)) '.xml' (& $text $t.was) }
        if ($t.kind -eq 'shortcut') { & $write ($file + ', shortcut ' + (& $safe $t.name)) '.lnk' ([Convert]::FromBase64String($t.was)) }
    }
    $lines = @($Traces | Where-Object { 'task', 'shortcut' -notcontains $_.kind } | ForEach-Object { $_.was })
    if ($lines.Count) { & $write $file '.reg' (& $text (((@('Windows Registry Editor Version 5.00') + $lines) -join "`r`n") + "`r`n")) }
    Write-UpdLog ('Saved a copy of what is taken out: ' + $file)
    return $(if ($lines.Count -or @($Traces | Where-Object { $_.kind -eq 'task' }).Count) { $dir } else { '' })
}

# Deletes a trace, when it is still just what was saved.
function Remove-ProgramTrace($Trace) {
    if (-not (Test-SameTrace $Trace)) { throw 'It has changed.' }
    switch ($Trace.kind) {
        # (16: it goes at the next restart.)
        'service' { $code = (Invoke-CimMethod -InputObject $Trace.item -MethodName Delete -ErrorAction Stop).ReturnValue; if ($code -ne 0 -and $code -ne 16) { throw ('Windows answered ' + $code) } }
        'task' { Unregister-ScheduledTask -InputObject $Trace.item -Confirm:$false -ErrorAction Stop }
        # (By their exact names: these commands read [ ] * ? in one as a pattern.)
        'firewall rule' { Remove-NetFirewallRule -Name ([WildcardPattern]::Escape($Trace.value)) -ErrorAction Stop }
        'value' { $k = (Get-Item -LiteralPath $Trace.path -ErrorAction Stop).OpenSubKey('', $true); try { $k.DeleteValue($Trace.value) } finally { $k.Dispose() } }
        'key' {
            if (Test-KeyOpenToOthers (Get-Item -LiteralPath $Trace.path -ErrorAction Stop)) { throw 'Others can change it.' }
            Remove-Item -LiteralPath $Trace.path -Recurse -Force -ErrorAction Stop
        }
        'shortcut' { [QacCore.Exact]::Delete($Trace.path, [Convert]::FromBase64String($Trace.was)) }
    }
}

# Whether it went by itself meanwhile.
function Test-TraceGone($Trace) {
    try {
        if ($Trace.kind -eq 'shortcut') { return (-not [IO.File]::Exists($Trace.path)) }
        if ($Trace.kind -eq 'task') { return (@(Get-ScheduledTask -ErrorAction Stop | Where-Object { $_.TaskName -eq $Trace.item.TaskName -and $_.TaskPath -eq $Trace.item.TaskPath }).Count -eq 0) }
        $k = Get-Item -LiteralPath $Trace.path -ErrorAction SilentlyContinue
        return (-not $k -or ($null -ne $Trace.value -and $k.GetValueNames() -notcontains $Trace.value) -or ($Trace.kind -eq 'service' -and $null -ne $k.GetValue('DeleteFlag')))
    } catch { return $false }
}

# Deletes these traces, each by itself. Returns the names of those that stayed.
function Remove-ProgramTraces($Traces) {
    foreach ($t in $Traces) {
        if (Test-TraceGone $t) { continue }
        try { [void](Remove-ProgramTrace $t); Write-UpdLog ('Deleted its ' + $t.kind + ' "' + $t.name + '"') }
        catch { $t.name; Write-UpdLog ('Its ' + $t.kind + ' "' + $t.name + '" could not be deleted: ' + $_.Exception.Message) }
    }
}

function Stop-ProgramServices($Traces) {
    foreach ($t in $Traces) {
        if ($t.kind -ne 'service' -or $t.item.State -eq 'Stopped') { continue }
        Write-UpdLog ('Stopping its service "' + $t.name + '"')
        try { [void](Invoke-CimMethod -InputObject $t.item -MethodName StopService -ErrorAction Stop) } catch {}
    }
}

# Ends what still runs from these folders: helpers in the background, and services, which get a moment to stop by themselves.
function Stop-FolderPrograms($Folders) {
    for ($i = 0; $i -lt 15; $i++) {
        $on = @(Get-CimInstance -ClassName Win32_Process -Property ProcessId, Name, ExecutablePath -ErrorAction SilentlyContinue | Where-Object { $_.ExecutablePath -and $_.ProcessId -ne $PID -and (Test-Inside $_.ExecutablePath $Folders) })
        if ($on.Count -eq 0) { return }
        if ($i -ge 3) { foreach ($x in $on) { Write-UpdLog ('Ending ' + $x.Name); try { Stop-Process -Id $x.ProcessId -Force -ErrorAction Stop } catch {} } }
        Start-Sleep -Milliseconds 700
    }
}

# Takes a program away by hand ($Folders from Get-OtherRemoval, $Key its uninstall entry). First a copy is saved of what goes
# from the registry. Its services are stopped and its folders go to the Recycle Bin; only when they are gone is what led to
# them deleted, and its entry last. So if that cannot be done, the program is as it was after a restart. Returns
# @{ ok; moved; text; copy }: how many folders went to the Recycle Bin, what stopped it or stayed behind, and where the copy is.
function Remove-ProgramByHand($Folders, [string]$Key, $Places, [string]$Name) {
    $r = @{ ok = $false; moved = 0; text = ''; copy = '' }
    $entry = $null
    try {
        $all = @(if (@($Folders).Count) { Get-ProgramTraces $Folders $Places $Name })
        $traces = @($all | Where-Object { -not $_.leave })
        if (Test-Path -LiteralPath $Key) { $entry = @{ kind = 'key'; name = $Name; path = $Key } }
        $r.copy = Save-RemovedCopy (@($traces) + @($entry | Where-Object { $_ })) $Name
    } catch {
        Write-UpdLog ('A copy could not be saved: ' + $_.Exception.Message)
        $r.text = 'A copy of its registry entries could not be saved first, so it was left as it is.'
        return $r
    }
    foreach ($t in $all) { if ($t.leave) { Write-UpdLog ('Left alone, because it also leads elsewhere: the ' + $t.kind + ' "' + $t.name + '"') } }
    if (@($Folders).Count) {
        Stop-ProgramServices $all
        Stop-FolderPrograms $Folders
    }
    foreach ($f in $Folders) {
        for ($i = 0; [IO.Directory]::Exists($f); $i++) {
            if ($i -ge 4) { $r.text = 'Something in its folder is still in use. Restart this PC, then remove it again.'; return $r }
            if ($i) { Start-Sleep -Seconds 2 }
            $said = [QacCore.Bin]::Send($f)
            Write-UpdLog ('To the Recycle Bin: "' + $f + '": ' + $said)
            if ($said -eq 'full') { $r.text = 'The Recycle Bin on this PC cannot take its folder, so it was left as it is.'; return $r }
            if ($said -eq 'kept') { $r.moved++ }
        }
    }
    $stayed = @(Remove-ProgramTraces $traces)
    if ($entry) {
        try { Remove-ProgramTrace $entry; Write-UpdLog ('Deleted its uninstall entry ' + $Key) }
        catch { Write-UpdLog ('Its uninstall entry could not be deleted: ' + $_.Exception.Message); $r.text = 'Its files are gone, but its name could not be taken out of the list of programs.'; return $r }
    }
    $r.ok = $true
    if ($stayed.Count) { $r.text = 'What could not be removed: ' + (($stayed | Select-Object -Unique) -join ', ') + '.' }
    return $r
}

# ---- after any uninstaller: what still starts the program with Windows

# Before a program's own uninstaller runs ($E: its uninstall entry): what starts it with Windows or at a sign-in. That is what
# starts something in its folders (folders: where programs are put, and no other program uses them). Many programs do not say
# where they are, or are in a folder that a person uses for other things as well: so also what starts a file elsewhere that
# is this program's by its name (file). It counts only when the uninstaller deletes that file. For a program of one account,
# only that account's own.
function Get-ProgramStarts($P, $E) {
    $r = @{ folders = @(); places = $null; found = @() }
    try {
        $r.places = Get-RemovalPlaces $(if ($P.scope -eq 'user') { $(if ($P.sid) { $P.sid } else { $global:QacCoreUpd.MySid }) } else { '' })
        $others = @(Get-OtherEntries $P.key)
        $words = @(Get-OwnWords $P.name $others)
        $homes = @(if ($r.places.sid) { "$(Get-ProfileFolder $r.places.sid)\AppData" } else { @($r.places.programs) + "$env:ProgramData" })
        foreach ($f in @(Get-NamedFolders $E @(Get-ShortcutFolders $E $true))) {
            # (A part of it, such as Application or bin: its own folder is the one above.)
            if ([IO.Path]::GetFileName($f) -match $PartFolders) { foreach ($up in @(Get-NamedFolders @{ InstallLocation = [IO.Path]::GetDirectoryName($f) })) { $f = $up } }
            if ($r.folders -contains $f -or -not (Test-Inside $f $homes)) { continue }
            if (-not (Test-SharedFolder $f $P.name $others $r.places)) { $r.folders += $f }
        }
        foreach ($s in @(Get-StartEntries $r.places)) {
            if (-not ((Get-TextLeads ($s.lines -join ' ') @() $s.at) -band 2)) { continue }
            try {
                $leads = Get-EntryLeads $s $r.folders
                if (-not $leads) {
                    # (Not when it does more than one thing.)
                    $s.file = $(if (@($s.lines).Count -eq 1) { Find-StartedFile $s.lines[0] $s.at })
                    if (-not $s.file -or (Test-Inside $s.file @("$env:SystemRoot")) -or -not (Test-OwnFile $s.file ([Diagnostics.FileVersionInfo]::GetVersionInfo($s.file)) $words $s.name $r.places)) { continue }
                    $leads = Get-EntryLeads $s @([IO.Path]::GetDirectoryName($s.file))
                }
                if ($leads -eq 1) { $s.was = Get-TraceText $s; $r.found += $s }
                elseif (-not $s.file) { Write-UpdLog ('Left alone, because it also leads elsewhere: the ' + $s.kind + ' "' + $s.name + '"') }
            } catch { Write-UpdLog ('The ' + $s.kind + ' "' + $s.name + '" could not be read: ' + $_.Exception.Message) }
        }
    } catch { Write-UpdLog ('What starts it with Windows could not be read: ' + $_.Exception.Message); $r.found = @() }
    return $r
}

# After its uninstaller is done: what it left of that goes too, with a copy saved first. Returns what there is to say about it.
function Remove-LeftStarts($Task, $P, $Starts) {
    $left = @($Starts.found)
    # (It may still be taking it out itself, or deleting its files.)
    for ($i = 0; ; $i++) {
        $left = @($left | Where-Object { Test-SameTrace $_ })
        if (-not $left.Count) { return '' }
        if ($i -ge 5 -or ($i -ge 2 -and -not @($left | Where-Object { -not $_.file -or (Test-FileGone $_.file) }).Count)) { break }
        Start-Sleep -Seconds 1
    }
    $others = @(Get-OtherEntries $P.key)
    foreach ($f in $Starts.folders) {
        if (-not (Test-SharedFolder $f $P.name $others $Starts.places) -and -not @(Get-InstallerFolders $f $Starts.places | Where-Object { [IO.Directory]::Exists($_) }).Count) { continue }
        Write-UpdLog ('What starts something in "' + $f + '" was left alone, because another program uses that folder')
        $left = @($left | Where-Object { $_.file -or -not (Get-EntryLeads $_ @($f)) })
    }
    $left = @($left | Where-Object { -not $_.file -or (Test-FileGone $_.file) })
    if (-not $left.Count) { return '' }
    Set-TaskProgress $Task 'Taking out what still starts it with Windows...' $null
    try { $copy = Save-RemovedCopy $left $P.name } catch {
        Write-UpdLog ('A copy could not be saved: ' + $_.Exception.Message)
        return 'What still starts it with Windows was left as it is, because a copy of it could not be saved first.'
    }
    Stop-ProgramServices $left
    $stayed = @(Remove-ProgramTraces $left)
    if ($stayed.Count) { return 'What still starts it with Windows could not be removed: ' + (($stayed | Select-Object -Unique) -join ', ') + '.' }
    return 'What still started it with Windows was removed too.' + $(if ($copy) { ' A copy of it is in ' + $copy + '.' })
}

function Complete-Removal($Task, $P, $Rec, [string]$Message, $Starts) {
    $more = ''
    try { $more = Remove-LeftStarts $Task $P $Starts } catch { Write-UpdLog ('What starts it with Windows could not be looked at: ' + $_.Exception.Message) }
    Complete-Program $Task $Rec 'done' $(if ($more) { $Message + '. ' + $more } else { $Message })
}

# Removes a program whose uninstaller is missing ($Other: from Get-OtherRemoval).
function Invoke-OtherRemoval($Task, $P, $Rec, $Other) {
    $U = $global:QacCoreUpd
    if (-not $Other.how) { Complete-Program $Task $Rec 'failed' $Other.lock; return }
    Write-UpdLog ('It has no working uninstaller. How it goes: ' + $Other.how + $(if ($Other.folders.Count) { ', ' + ($Other.folders -join ', ') }))
    # The Recycle Bin of the account this runs as: another one's when an administrator only approved the prompt.
    $who = $(if ($U.MySid -and $U.SignedIn -and -not $U.SignedIn.ContainsKey($U.MySid)) { Get-AccountName $U.MySid })
    $bin = 'the Recycle Bin' + $(if ($who) { ' of ' + $who }) + '.'
    $end = 'It had no uninstaller, so its folder is in ' + $bin
    if ($Other.how -eq 'own') {
        Set-TaskProgress $Task 'Running its uninstaller...' $null
        $q = Invoke-Watched $Task $Other.exe $Other.args 1800 $true
        if ($q.skipped) { Set-Skipped $Task; return }
        $Rec.code = ConvertTo-Signed $q.code
        $gone = $null -ne $q.code -and (Wait-EntryGone $P 60)
        if ($Task.skip -and -not $gone) { Set-Skipped $Task; return }
        # (It may still be deleting its last files.)
        for ($i = 0; $gone -and $i -lt 10 -and @($Other.folders | Where-Object { [IO.Directory]::Exists($_) }).Count; $i++) { Start-Sleep -Seconds 1 }
        $end = $(if ($gone) { 'What its uninstaller left is in ' } else { 'Its uninstaller did not finish, so its folder is in ' }) + $bin
    }
    Set-TaskProgress $Task $(if ($Other.how -eq 'entry') { 'Taking its name out of the list of programs...' } else { 'Moving its folder to the Recycle Bin...' }) $null
    $done = Remove-ProgramByHand $Other.folders $P.key (Get-RemovalPlaces) $P.name
    if (-not $done.ok) { Complete-Program $Task $Rec 'failed' $done.text; return }
    $msg = 'Removed. ' + $end
    if ($Other.how -eq 'entry') { $msg = 'Removed from the list of programs.' } elseif ($done.moved -eq 0) { $msg = 'Removed' }
    foreach ($x in $done.text, $(if ($done.copy) { 'A copy of its registry entries is in ' + $done.copy + '.' })) { if ($x) { $msg = $msg.TrimEnd('.') + '. ' + $x } }
    Complete-Program $Task $Rec 'done' $msg
}

function Invoke-ProgramRemoval($Task, $P, $Rec) {
    $U = $global:QacCoreUpd
    $entry = Read-UninstallEntry $P
    if ($null -eq $entry) {
        if ($P.key -and (Test-UninstallKey $P.key) -and (Test-EntryGone $P)) { Complete-Program $Task $Rec 'not-needed' 'It was already removed.' }
        else { Complete-Program $Task $Rec 'failed' 'Its uninstall entry could not be read. Remove it in Settings > Apps.' }
        return
    }
    $runAs = Get-RunAs $P
    $id = Get-SafeWingetId $P.id
    $rm = Get-Remover $entry (-not $runAs.asUser)
    $wa = 'uninstall --id "' + $id + '" --exact --silent --disable-interactivity'
    # As administrator, winget must not run what the entry of one account says: that account can change it.
    if (-not $runAs.asUser) { $wa += ' --scope machine' }
    # Its uninstaller is missing: how it can go all the same.
    $other = Get-OtherRemoval $P $entry
    if ($other.how -eq 'named') { $other = $null }
    if ($U.DryRun) {
        Start-Sleep -Milliseconds 300
        if ($other) {
            $how = switch ($other.how) {
                'own' { 'run ' + [IO.Path]::GetFileName($other.exe) + ' ' + $other.args + ', then move what is left to the Recycle Bin (' + ($other.folders -join ', ') + ')' }
                'folder' { 'move its folder to the Recycle Bin (' + ($other.folders -join ', ') + ')' }
                'entry' { 'take its name out of the list of programs' }
                default { 'find no uninstaller' }
            }
        }
        elseif ($id -and $U.Winget) { $how = 'run winget ' + $wa }
        elseif ($rm.kind -eq 'open') { $how = 'open its uninstaller on screen (' + $rm.text + ')' }
        elseif ($rm.kind -eq 'none') { $how = 'find no uninstaller' }
        else { $how = 'run ' + $rm.text }
        Complete-Program $Task $Rec 'dry-run' ('Dry run: would ' + $how + $runAs.label)
        return
    }
    if (-not $P.key) { Complete-Program $Task $Rec 'failed' 'It is not in the list of installed programs.'; return }
    # Its own uninstaller would run as administrator (winget runs it too).
    if (-not $other.how -and -not $runAs.asUser -and (Test-OpenUninstaller $entry)) {
        Complete-Program $Task $Rec 'failed' 'Anyone on this PC could change its uninstaller, so this app does not run it. Remove it in Settings > Apps.'
        return
    }
    if ($other -and -not $other.how) { Invoke-OtherRemoval $Task $P $Rec $other; return }
    $open = Wait-ProgramClosed $Task $entry $P.name
    if ($open) { Set-LeftOpen $Task $Rec $open 'removed'; return }
    Wait-InstallerIdle $Task 300
    if ($Task.skip) { Set-Skipped $Task; return }
    $starts = $(if (-not $other) { Get-ProgramStarts $P $entry })
    $restart = $false
    # winget first when it knows the program; its own uninstaller when winget cannot do it.
    if ($id -and $U.Winget -and -not $other) {
        Set-TaskProgress $Task 'Running its uninstaller (winget)...' $null
        $r = Invoke-Winget $Task $wa $runAs 1800
        if ($r.skipped) { Set-Skipped $Task; return }
        $Rec.code = $r.code
        $m = Get-ExitMeaning $r.code
        if ($m.kind -eq 'ok' -or $m.kind -eq 'restart') {
            # winget's uninstaller may hand over to a copy of itself: wait for the entry to go,
            # and never start a second uninstaller while one may still be running.
            $gone = Wait-EntryGone $P 180
            if ($Task.skip -and -not $gone) { Set-Skipped $Task; return }
            if ($gone) {
                $msg = 'Removed'
                if ($m.kind -eq 'restart') { $U.Run.restartNeeded = $true; $msg += ' (needs a restart)' }
                Complete-Removal $Task $P $Rec $msg $starts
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
        if ($null -eq $entry) {
            if (Test-EntryGone $P) { Complete-Removal $Task $P $Rec 'Removed' $starts }
            else { Complete-Program $Task $Rec 'failed' 'Its uninstall entry could not be read. Remove it in Settings > Apps.' }
            return
        }
        $rm = Get-Remover $entry (-not $runAs.asUser)
        # (The attempt may have deleted its uninstaller.)
        $other = Get-OtherRemoval $P $entry
        if ($other.how -eq 'named') { $other = $null }
    }
    if ($other) { Invoke-OtherRemoval $Task $P $Rec $other; return }
    if ($rm.kind -eq 'none') { Complete-Program $Task $Rec 'failed' 'It has no uninstaller. Remove it in Settings > Apps.'; return }
    if ($rm.kind -eq 'open') { Set-TaskProgress $Task 'Its uninstaller is open on screen. Finish it there.' $null }
    else { Set-TaskProgress $Task 'Running its uninstaller...' $null }
    $code = $null
    if ($rm.kind -eq 'open' -and -not $runAs.asUser -and -not (Test-ConsoleExe $rm.exe)) {
        $t0 = Get-Date
        Write-UpdLogRun $rm.exe $rm.args 'opened on screen'
        try {
            $psi = New-Object System.Diagnostics.ProcessStartInfo
            $psi.FileName = $rm.exe
            $psi.Arguments = $rm.args
            # Not by Windows' file types: a program without administrator rights can change what those start.
            $psi.UseShellExecute = $false
            $proc = [System.Diagnostics.Process]::Start($psi)
            if ($proc) {
                # Skipped: its window stays open, to be finished or closed there.
                $until = (Get-Date).AddMinutes(30)
                while (-not $proc.WaitForExit(500) -and -not $Task.skip -and (Get-Date) -lt $until) {}
                if ($proc.HasExited) { $code = $proc.ExitCode } else { $code = 0 }
                $proc.Dispose()
            }
            Write-UpdLogEnd $code $t0
        } catch { $code = $null; Write-UpdLogEnd $null $t0 ('Could not run it: ' + $_.Exception.Message) }
    } else {
        # Not on a screen: it is not cut off when it is skipped.
        $unseen = ($rm.kind -ne 'open' -or (Test-ConsoleExe $rm.exe))
        if ($runAs.asUser) { $q = Invoke-AsUser $rm.exe $rm.args 1800 $runAs.sid $Task $unseen } else { $q = Invoke-Watched $Task $rm.exe $rm.args 1800 $true }
        if ($q.skipped) { Set-Skipped $Task; return }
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
    if ($rm.kind -eq 'open') { $wait = 600; Set-TaskProgress $Task 'Waiting for its uninstaller to finish. If you closed or cancelled it, choose Skip this one in its menu (the three dots).' $null }
    $gone = Wait-EntryGone $P $wait $(if ($rm.kind -eq 'open') { $Task })
    if ($Task.skip -and -not $gone) { Set-Skipped $Task; return }
    if ($gone) {
        $msg = 'Removed'
        if ($restart) { $U.Run.restartNeeded = $true; $msg += ' (needs a restart)' }
        Complete-Removal $Task $P $Rec $msg $starts
        return
    }
    $hex = ''
    if ($code -ne 0) { $hex = (' (code {0})' -f $code) }
    Complete-Program $Task $Rec 'failed' ('Its uninstaller finished' + $hex + ', but it is still installed. Remove it in Settings > Apps.')
}

# The tasks for a plan, in the order they run: restore point, removals, program updates,
# Office, Windows Update, vendor drivers, then the Windows 11 upgrade last. The restore point is
# always first when anything is to be changed, whatever the plan says.
function Get-PlanTasks($Plan, $Facts) {
    $tasks = New-Object System.Collections.ArrayList
    $add = { param($kind, $title, $item) [void]$tasks.Add(@{ kind = $kind; title = $title; item = $item; state = 'pending'; detail = ''; percent = $null; rec = $null; retry = $false; retried = $false
        stage = ''; startedAt = $null; newsAt = $null; skip = ''; canClose = $false; closeRequest = $false; noop = $false }) }
    # A program needs a name; an update also needs winget's id for it (or is reported missing).
    $progs = @($Plan.programs | Where-Object { $_ -and "$($_.name)".Trim() -ne '' })
    foreach ($p in @($progs | Where-Object { $_.action -eq 'remove' })) { & $add 'program' ('Remove ' + $p.name) $p }
    # winget's own update (App Installer) comes last: the others need winget.
    $ups = @($progs | Where-Object { $_.action -eq 'update' -and ("$($_.id)".Trim() -ne '' -or $_.missing) })
    foreach ($p in @($ups | Where-Object { $_.id -ne 'Microsoft.AppInstaller' }) + @($ups | Where-Object { $_.id -eq 'Microsoft.AppInstaller' })) { & $add 'program' ('Update ' + $p.name) $p }
    if ($Plan.office -and $Facts.office) { & $add 'office' 'Update Microsoft Office' $null }
    if ($Plan.windowsUpdates) { & $add 'windows' $(if ($Plan.includeDrivers) { 'Install Windows updates and drivers' } else { 'Install Windows updates' }) $null }
    if ($Plan.vendor -and $Facts.vendor) { & $add 'drivers' ('Update drivers and firmware (' + $VendorTool[$Facts.vendor] + ')') $null }
    if ($Plan.win11 -and $Facts.windows10 -and $Facts.win11 -and -not $Facts.win11Block) {
        $title = 'Start the upgrade to Windows 11'
        if ($Facts.win11Verdict -eq 'no' -or $Facts.win11Verdict -eq 'fixable') { $title += ' (not officially supported on this PC, but it will be installed)' }
        & $add 'win11' $title $null
    }
    if ($tasks.Count -gt 0 -or $Plan.restorePoint) { $tasks.Insert(0, @{ kind = 'restore'; title = 'Make a restore point'; item = $null; state = 'pending'; detail = ''; percent = $null; rec = $null; retry = $false; retried = $false
        stage = ''; startedAt = $null; newsAt = $null; skip = ''; canClose = $false; closeRequest = $false; noop = $false }) }
    return ,$tasks
}

# What a task's row shows: the scripts' words are made plain.
function Get-TaskText([string]$Detail) {
    $s = Format-CleanText $Detail
    $s = Format-CleanText (Get-PlainStepText $s)
    return $s
}

function Set-Task($Task, [string]$State, [string]$Detail) {
    $Task.detail = Get-TaskText $Detail
    $Task.percent = $null
    $Task.stage = ''
    $Task.canClose = $false
    $Task.state = $State
    $color = 'Green'
    if ($State -eq 'attention' -or $State -eq 'failed') { $color = 'Yellow' } elseif ($State -eq 'skipped') { $color = 'Gray' }
    if ($Task.detail) { Say ('    ' + $Task.detail) $color }
}

function Set-TaskProgress($Task, [string]$Detail, $Percent) {
    $new = Get-TaskText $Detail
    if ($new -ne $Task.detail -or $Percent -ne $Task.percent) { $Task.newsAt = Get-Date }
    if ($new -and $new -ne $Task.logged -and $global:QacCoreUpd.LogFile) {
        $Task.logged = $new
        $Task.logCount = 1 + [int]$Task.logCount
        if ($Task.logCount -le 400) { Write-UpdLog $new } elseif ($Task.logCount -eq 401) { Write-UpdLog '(further progress lines left out)' }
    }
    $Task.detail = $new
    $Task.percent = $Percent
    $pct = ''
    if ($null -ne $Percent) { $pct = (' ({0}%)' -f [int]([double]$Percent * 100)) }
    # The window shows the latest line; text mode prints a line only when it changes.
    $line = '    ' + $Task.detail + $pct
    if ($Task.detail -and $line -ne $Task.said) { $Task.said = $line; Say $line }
}

# The restore point: always made, fresh, and checked before anything else runs. Nothing is
# updated, removed or installed unless Windows confirms a new restore point from this run
# ($U.RestoreOk; Invoke-PlanTask refuses every other task without it).
# Windows makes at most one restore point a day by itself; this value (in minutes) lifts that
# for this run only, and is put back as it was afterwards.
function Get-RestoreFrequency {
    try { return (Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore' -Name 'SystemRestorePointCreationFrequency' -ErrorAction Stop).SystemRestorePointCreationFrequency } catch { return $null }
}
function Set-RestoreFrequency($Minutes) {
    try {
        if ($null -eq $Minutes) { Remove-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore' -Name 'SystemRestorePointCreationFrequency' -ErrorAction Stop }
        else { New-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore' -Name 'SystemRestorePointCreationFrequency' -PropertyType DWord -Value ([int]$Minutes) -Force -ErrorAction Stop | Out-Null }
    } catch {}
}
function Get-NewestRestoreNumber {
    $n = 0
    foreach ($p in @(Get-ComputerRestorePoint -ErrorAction SilentlyContinue)) { if ($p -and [int64]$p.SequenceNumber -gt $n) { $n = [int64]$p.SequenceNumber } }
    return $n
}
# Makes a restore point and confirms that Windows has it: @{ ok; message; help }.
function New-VerifiedRestorePoint([string]$Description) {
    $U = $global:QacCoreUpd
    if ($U.DryRun) {
        if ($U.PretendNoRestore) { return @{ ok = $false; message = 'Dry run: pretended that no restore point could be made'; help = '' } }
        return @{ ok = $true; message = 'Dry run: would make a restore point' }
    }
    $before = Get-NewestRestoreNumber
    $made = {
        $found = @(Get-ComputerRestorePoint -ErrorAction SilentlyContinue | Where-Object { $_ -and [int64]$_.SequenceNumber -gt $before -and "$($_.Description)" -eq $Description })
        return ($found.Count -gt 0)
    }
    $freq = Get-RestoreFrequency
    Set-RestoreFrequency 0
    $why = ''
    $turnedOn = $false
    try {
        try {
            Checkpoint-Computer -Description $Description -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop -WarningAction SilentlyContinue
        } catch {
            # System Restore is off for the system drive: turn it on, then try once more.
            $why = Format-CleanText $_.Exception.Message
            try {
                Enable-ComputerRestore -Drive ($env:SystemDrive + '\') -ErrorAction Stop
                $turnedOn = $true
                Checkpoint-Computer -Description $Description -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop -WarningAction SilentlyContinue
                $why = ''
            } catch { $why = Format-CleanText $_.Exception.Message }
        }
    } finally { Set-RestoreFrequency $freq }
    if (& $made) {
        if ($turnedOn) { return @{ ok = $true; message = 'Turned on System Restore for drive ' + $env:SystemDrive + ' and made a restore point' } }
        return @{ ok = $true; message = 'Made a restore point' }
    }
    if (-not $why) { $why = 'Windows did not make it' }
    # Short enough that the advice after it is not cut off.
    if ($why.Length -gt 120) { $why = $why.Substring(0, 117).TrimEnd() + '...' }
    return @{ ok = $false; message = 'Could not make a restore point (' + $why.TrimEnd('.') + ')'; help = 'Check that System Protection is on for drive ' + $env:SystemDrive + ' (search Start for "Create a restore point"), then try again.' }
}

function Get-RestorePointName {
    return 'Before Guard & Guide updates'
}

function New-QacCoreRestorePoint($Task) {
    $U = $global:QacCoreUpd
    Set-TaskProgress $Task 'Making a restore point...' $null
    $r = New-VerifiedRestorePoint (Get-RestorePointName)
    $U.RestoreOk = [bool]$r.ok
    if ($r.ok) { Set-Task $Task 'done' $r.message }
    else { Set-Task $Task 'failed' (($r.message + ', so nothing was updated. ' + $r.help).Trim()) }
}

function ConvertTo-Signed($Code) {
    if ($null -eq $Code) { return $null }
    try { return [BitConverter]::ToInt32([BitConverter]::GetBytes([uint32]([int64]$Code -band 0xFFFFFFFFL)), 0) } catch { return [int]$Code }
}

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
# Runs one of the update scripts and passes on its progress lines (@@QAC_CORE_STEP@@{json}),
# at most 2 hours.
function Invoke-QacCoreScript($Task, [string]$Key, [string]$File, [string]$Arguments, [int]$LimitSec = 7200) {
    $U = $global:QacCoreUpd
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
    if (-not [IO.File]::Exists($path)) { $step.message = 'Missing from the app: update\' + $File; Set-Task $Task 'failed' $step.message; return }
    $last = $null
    $p = $null
    $t0 = Get-Date
    $other = New-Object System.Text.StringBuilder
    $errRead = $null
    $how = ''
    $firmware = $false
    $flashing = $false
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = [IO.Path]::Combine($env:SystemRoot, 'System32\WindowsPowerShell\v1.0\powershell.exe')
        $psi.Arguments = ('-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{0}" {1}' -f $path, $Arguments).Trim()
        Write-UpdLogRun $psi.FileName $psi.Arguments
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true
        # Its error text (PowerShell's own messages) is not shown: its result line says what happened.
        $psi.RedirectStandardError = $true
        $psi.CreateNoWindow = $true
        $psi.StandardOutputEncoding = [Text.Encoding]::UTF8
        $p = [System.Diagnostics.Process]::Start($psi)
        $errRead = $p.StandardError.ReadToEndAsync()
        Set-TaskProgress $Task 'Starting...' $null
        # Lines are read until the script's output ends, or 10 seconds after the script itself
        # has ended (a program it started may hold the output open).
        $read = $p.StandardOutput.ReadLineAsync()
        $endedAt = $null
        $clock = New-AwakeClock
        $timedOut = $false
        $flashing = $false
        while ($true) {
            if ((Get-AwakeSeconds $clock) -gt $LimitSec -and -not $p.HasExited) {
                # A BIOS or firmware update is never cut off: it goes on by itself.
                $flashing = $firmware
                if (-not $flashing) { Stop-ProcessTree $p.Id }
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
            if (-not $line.StartsWith('@@QAC_CORE_STEP@@')) {
                if ($global:QacCoreUpd.LogFile -and $other.Length -lt 200000) { [void]$other.Append($line).Append("`n") }
                continue
            }
            try {
                $j = $line.Substring(17) | ConvertFrom-Json
                $last = $j
                # Whether this is BIOS or firmware work. (The line about one that takes long may not say so: then
                # it is still what it was.)
                $named = $Key -eq 'drivers' -and "$($j.message)" -match '(?i)BIOS|firmware'
                if ($named -or "$($j.message)" -notmatch 'longer than expected') { $firmware = $named }
                $pct = $null
                if ($null -ne $j.progress) { $pct = [double]$j.progress }
                Set-TaskProgress $Task $j.message $pct
                $Task.newsAt = Get-Date
            } catch {}
        }
        [void]$p.WaitForExit(10000)
        if ($global:QacCoreUpd.LogFile) {
            if ($flashing) { $how = 'Left running: it ran past its time limit (' + $LimitSec + ' s) with firmware work going on' }
            elseif ($timedOut) { $how = 'Stopped: it ran past its time limit (' + $LimitSec + ' s)' } elseif (-not $p.HasExited) { $how = 'Still running when its output ended' }
            $code = $null
            if ($p.HasExited) { $code = $p.ExitCode }
            $out = $other.ToString()
            try { if ($errRead.Wait(1000) -and $errRead.Result) { $out += $errRead.Result } } catch {}
            Write-UpdLogEnd $code $t0 $how $out
            if ($last) { Write-UpdLog ('Its last step line: ' + ($last | ConvertTo-Json -Compress)) }
        }
        if ($timedOut) {
            $step.state = 'attention'
            $limit = ('{0} seconds' -f $LimitSec)
            if ($LimitSec % 3600 -eq 0) { $limit = ('{0} hours' -f ($LimitSec / 3600)) }
            $step.message = ('It did not finish within {0} and was stopped. Run the update step again, or update by hand.' -f $limit)
            if ($flashing) { $step.message = 'Firmware update status is uncertain. Do not restart or turn off this PC. The update tool is still working.' }
        } elseif ($last -and "$($last.state)" -notin @('done', 'bypassed', 'attention', 'ready')) {
            # Its last line was progress ("Downloading 2 of 5..."): it stopped part-way, and that
            # line is not what happened.
            $step.state = 'failed'
            $step.message = $StoppedWords
            if ($last.restart_required) { $U.Run.restartNeeded = $true }
            # Stopped while BIOS or firmware work may have been going on: never "restart the PC".
            if ($firmware) {
                $step.state = 'attention'
                $step.message = 'Firmware update status is uncertain. Do not restart or turn off this PC. The update tool stopped part-way.'
            }
        } elseif ($last) {
            $state = "$($last.state)"
            if ($state -eq 'bypassed') { $state = 'done' }
            if ($state -ne 'done') { $state = 'attention' }
            if ($last.restart_required) { $U.Run.restartNeeded = $true }
            $step.state = $state
            $step.message = Format-CleanText $last.message
            $Task.noop = ("$($last.state)" -eq 'bypassed' -or ($state -eq 'done' -and $step.message -match $NoopPattern))
            $Task.leftAlone = ($step.message -match $LeftAlonePattern)
        } else {
            $step.message = ('It ended without saying whether it worked (exit code {0}). Run the update step again, or update by hand.' -f $p.ExitCode)
        }
    } catch {
        $step.message = 'Could not run: ' + $_.Exception.Message
        Write-UpdLogEnd $null $t0 $step.message
    } finally {
        # One left running keeps its output open, so writing to it does not fail.
        if ($flashing) { $U.LeftRunning = $p } elseif ($p) { try { $p.Dispose() } catch {} }
    }
    # A firmware update that may still be running: nothing offers to restart the PC.
    if ($step.message -match $FirmwareHoldPattern) { $U.PowerHold = $true }
    # Offline: that is the reason, unless its own words matter more (updates it did install, or the
    # firmware warning not to turn the PC off).
    $keep = ($step.message -match '(?i)^(installed|lenovo:) [1-9]|^(dell|hp) driver updates are installed|^hp installed') -or ($step.message -match $FirmwareHoldPattern)
    if ($step.state -ne 'done' -and -not $keep -and ($step.message -match $NetCodes -or -not (Test-Internet))) { $step.message = $NetLostWords }
    Set-Task $Task $step.state $step.message
    # History shows these, the words on screen; the report reads the script's own (message).
    $step.words = "$($Task.detail)"
}

# The HP driver step needs HP Image Assistant; winget installs it, from HP, when it is missing. It goes
# into Program Files: anyone can change HP's own folder for it (C:\SWSetup), so a copy there is not used.
function Install-HpImageAssistant($Task) {
    $U = $global:QacCoreUpd
    if ($U.DryRun -or -not $U.Winget) { return }
    $folder = 'HP\HP Image Assistant'
    foreach ($p in "$env:ProgramFiles", "${env:ProgramFiles(x86)}") { if ([IO.File]::Exists([IO.Path]::Combine($p, $folder, 'HPImageAssistant.exe'))) { return } }
    Set-TaskProgress $Task 'Installing HP Image Assistant from HP...' $null
    $t0 = Get-Date
    # For HP's installer: silent, only unpack, into this folder.
    $own = '/s /e /f \"' + [IO.Path]::Combine("$env:ProgramFiles", $folder) + '\"'
    $r = Invoke-Quiet $U.Winget ('install --id HP.ImageAssistant --exact --source winget --silent --accept-package-agreements --accept-source-agreements --disable-interactivity --override "' + $own + '"') 1800
    Add-WingetLogs $t0
    $m = Get-ExitMeaning (ConvertTo-Signed $r.code)
    if ($r.timedOut -or ($m.kind -ne 'ok' -and $m.kind -ne 'restart' -and $m.kind -ne 'nochange')) { Set-TaskProgress $Task 'HP Image Assistant could not be installed; checking anyway...' $null }
}

# What the update window says once Windows 11 setup is open. Setup started with /product server
# calls its window "Windows Server Setup", which would worry anyone, so the text says why.
function Get-Win11OpenText([bool]$SkipCheck) {
    $text = 'Windows 11 setup is open in its own window. Follow it to the end: it can take an hour or more, and the PC restarts during it.'
    if ($SkipCheck) { $text += ' That window is called Windows Server Setup: this is normal here, and it installs Windows 11, not Windows Server.' }
    return $text
}

function Start-Windows11Setup($Task, $Source, [bool]$SkipCheck) {
    $U = $global:QacCoreUpd
    $step = @{ key = 'win11'; state = 'failed'; message = '' }
    $U.Run.steps += $step
    if ($U.DryRun) {
        Start-Sleep -Milliseconds 400
        $step.state = 'started'; $step.message = 'Dry run: would run setup.exe' + $(if ($SkipCheck) { ' /product server' } else { '' }) + ' from ' + $Source.label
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
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $setup
        if ($SkipCheck) { $psi.Arguments = '/product server' }
        $psi.WorkingDirectory = $root
        $psi.UseShellExecute = $false   # as in Invoke-ProgramRemoval
        Write-UpdLogRun $setup $psi.Arguments 'opened on screen; it carries on by itself'
        [void][System.Diagnostics.Process]::Start($psi)
        $step.state = 'started'
        $step.message = Get-Win11OpenText $SkipCheck
        $Task.opened = $true
        $Task.serverSetup = $SkipCheck
        Set-Task $Task 'done' $step.message
    } catch {
        $step.message = 'Could not start Windows 11 setup: ' + $_.Exception.Message
        Set-Task $Task 'failed' $step.message
    }
}

# Restarts the PC as the Start menu does: a program with unsaved work can stop it and ask. Returns
# '', or why Windows did not.
function Restart-QacCorePC {
    Say '  Restarting... (a program with unsaved work may ask first)'
    $r = Invoke-Quiet ([IO.Path]::Combine($env:SystemRoot, 'System32\shutdown.exe')) '/r /t 0' 30
    if ($r.code -eq 0) { return '' }
    if ($r.code -ne 1191) { return 'Windows did not restart. Restart it from the Start menu.' }
    # 1191: another account is signed in too, and may have work open.
    $here = [Diagnostics.Process]::GetCurrentProcess().SessionId
    $who = @()
    try { $who = @(Get-CimInstance -ClassName Win32_Process -Filter "Name='explorer.exe'" -ErrorAction Stop | Where-Object { $_.SessionId -ne $here } | ForEach-Object { Get-ProcessUser $_.ProcessId } | Select-Object -Unique) } catch {}
    $names = 'Someone else is'
    if ($who.Count -eq 1) { $names = $who[0] + ' is' } elseif ($who.Count -gt 1) { $names = ($who -join ' and ') + ' are' }
    return ($names + ' also signed in to this PC. Ask them to save their work and sign out, then press Restart now again. Or restart from the Start menu.')
}
# Whether runs are kept. SaveDryRun is for tests only: a dry run is saved (marked dryRun) so the
# file can be checked.
function Test-SavesRuns {
    $U = $global:QacCoreUpd
    return ((-not $U.DryRun -or $U.SaveDryRun) -and $U.DataDir -and [IO.Directory]::Exists($U.DataDir))
}
# The runs in update.json. A damaged file is kept beside it under another name, never overwritten.
function Read-SavedRuns {
    $U = $global:QacCoreUpd
    $file = [IO.Path]::Combine($U.DataDir, 'update.json')
    if (-not [IO.File]::Exists($file)) { return @() }
    $text = $null
    # Antivirus may hold the file for a moment.
    for ($i = 0; $i -lt 3 -and $null -eq $text; $i++) {
        try { $text = [IO.File]::ReadAllText($file, $U.Utf8) } catch { Start-Sleep -Seconds 1 }
    }
    if ($null -eq $text) { throw 'update.json could not be read, so it was left as it is.' }
    $old = $null
    try { $old = $text | ConvertFrom-Json } catch {}
    if ($old -and $null -ne $old.runs) { return @(@($old.runs) | Where-Object { $_ }) }
    [IO.File]::Move($file, [IO.Path]::Combine($U.DataDir, ('update (unreadable {0}).json' -f (Format-Stamp (Get-Date) 'yyyy-MM-dd HHmmss'))))
    return @()
}
function Write-SavedRuns($Runs) {
    $U = $global:QacCoreUpd
    $file = [IO.Path]::Combine($U.DataDir, 'update.json')
    $json = ConvertTo-Json -InputObject @{ version = 1; runs = @($Runs) } -Depth 8
    $tmp = $file + '.tmp'
    [IO.File]::WriteAllText($tmp, $json, $U.Utf8)
    if ([IO.File]::Exists($file)) { [IO.File]::Delete($file) }
    [IO.File]::Move($tmp, $file)
}
function Save-Run {
    $U = $global:QacCoreUpd
    if (-not (Test-SavesRuns)) { return }
    # This run's entry (saved after an earlier task) is replaced; earlier runs are kept.
    $runs = @(Read-SavedRuns | Where-Object { -not ($_.id -and $_.id -eq $U.Run.id) })
    Write-SavedRuns ($runs + $U.Run)
}
# Keeps a choice at once, whether or not Start is pressed: 'ignore' (not suggested again) or 'keep'
# (suggested again). Choices have entries of their own in update.json (marked dryRun, so they are not
# taken for a run), with the time of the check they were made on: the report counts them from that check on.
function Save-Choice($P, [string]$Action) {
    if (-not (Test-SavesRuns)) { return }
    $check = "$($global:QacCoreUpd.CheckedAt)"
    try {
        $runs = @(Read-SavedRuns)
        $last = @($runs)[-1]
        if ($last.id -ne 'choices' -or "$($last.startedAt)" -ne $check) { $last = [pscustomobject]@{ id = 'choices'; dryRun = $true; startedAt = $check; finishedAt = '' }; $runs += $last }
        Add-Member -InputObject $last -MemberType NoteProperty -Name 'finishedAt' -Value (Get-IsoNow) -Force
        $programs = @($last.programs | Where-Object { $_ }) + @{ name = $P.name; id = $P.id; action = $Action; version = $P.version; available = $P.available; result = 'done'; code = $null; message = '' }
        Add-Member -InputObject $last -MemberType NoteProperty -Name 'programs' -Value $programs -Force
        Write-SavedRuns $runs
    } catch { Say ('  Could not save the choice: ' + $_.Exception.Message) 'Yellow' }
}
# Saves the run so far, so a stop or power cut part-way still leaves a record of what was done.
function Save-Progress {
    $U = $global:QacCoreUpd
    $U.Run.finishedAt = Get-IsoNow
    try { Save-Run } catch {
        if (-not $U.SaveWarned) { $U.SaveWarned = $true; Say ('  Could not save update.json: ' + $_.Exception.Message) 'Yellow' }
    }
}
# Whether a firmware update of an earlier run may still be finishing: that run ended less than an hour ago,
# and Windows did not start since.
function Test-FirmwareHold {
    if (-not (Test-SavesRuns)) { return $false }
    try {
        $since = (Get-Date).AddHours(-1)
        $started = (Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop).LastBootUpTime
        if ($started -gt $since) { $since = $started }
        $since = Format-Stamp $since.ToUniversalTime() 'yyyy-MM-ddTHH:mm:ssZ'
        $steps = @(Read-SavedRuns | Where-Object { $_.finishedAt -gt $since } | ForEach-Object { $_.steps })
        return (@($steps | Where-Object { $_.key -eq 'drivers' -and $_.message -match $FirmwareHoldPattern }).Count -gt 0)
    } catch { return $false }
}
function Invoke-PlanTask($T, $Facts) {
    $U = $global:QacCoreUpd
    Write-UpdLog ''
    Write-UpdLog ('== ' + $T.title + $(if ($T.retried) { ' (second try)' } else { '' }) + ' ==')
    if ($T.kind -eq 'program' -and $T.item) {
        $P = $T.item
        Write-UpdLog ('Program: ' + $P.action + ' "' + $P.name + '", winget id ' + $(if ($P.id) { $P.id } else { 'none' }) + ', version ' + $P.version + $(if ($P.available) { ' to ' + $P.available } else { '' }) + ', installed for ' + $(if ($P.scope -eq 'user') { 'one account' } else { 'the whole PC' }))
    }
    if ($T.kind -ne 'restore' -and -not $U.RestoreOk) {
        $T.skip = 'norestore'
        Say ('  ' + $T.title) 'Cyan'
        Set-Skipped $T
        Write-UpdLogResult $T
        return
    }
    if ($T.skip) { Set-Skipped $T; Write-UpdLogResult $T; return }
    Say ('  ' + $T.title) 'Cyan'
    $T.startedAt = Get-Date
    $T.newsAt = $T.startedAt
    $T.state = 'running'
    # winget's folder changes when App Installer is updated.
    if ("$($U.Winget)" -match '\\' -and -not [IO.File]::Exists($U.Winget)) { $U.Winget = Find-Winget }
    try {
        switch ($T.kind) {
            'restore' { New-QacCoreRestorePoint $T }
            'program' {
                # Before it installs anything: refresh winget's catalog once.
                if (-not $U.Refreshed -and -not $U.DryRun -and $U.Winget -and -not $U.AppUpdatesFile) {
                    $U.Refreshed = $true
                    Set-TaskProgress $T 'Refreshing winget''s catalog...' $null
                    [void](Invoke-Quiet $U.Winget 'source update --name winget --disable-interactivity' 180)
                }
                Invoke-ProgramAction $T
            }
            'office' { Invoke-QacCoreScript $T 'office' 'office_update.ps1' '' }
            'windows' {
                $wa = '-Mode Install'
                if ($T.title -match 'drivers') { $wa += ' -IncludeDrivers' }
                Invoke-QacCoreScript $T 'windows-updates' 'windows_update.ps1' $wa
            }
            'drivers' {
                if ($Facts.vendor -eq 'HP') { Install-HpImageAssistant $T }
                Invoke-QacCoreScript $T 'drivers' 'vendor_driver_update.ps1' ''
            }
            'win11' {
                if ($U.PowerHold) {
                    # Its setup restarts the PC.
                    $hold = 'Not started: a firmware update may still be finishing. Leave this PC on for at least an hour, restart it, then start the upgrade again.'
                    $U.Run.steps += @{ key = 'win11'; state = 'attention'; message = $hold }
                    Set-Task $T 'attention' $hold
                } else {
                    $U.Run.finishedAt = Get-IsoNow
                    Start-Windows11Setup $T $Facts.win11 ($Facts.win11Verdict -ne 'yes')
                }
            }
        }
    } catch {
        Write-UpdLog ('Unexpected error: ' + $_.Exception.Message)
        Write-UpdLogBlock 'Where' $_.ScriptStackTrace
        $msg = 'Something unexpected went wrong, so it was stopped. Run the updates again. Technical details: ' + (Format-CleanText $_.Exception.GetBaseException().Message)
        if ($T.rec) { $T.rec.result = 'failed'; $T.rec.message = $msg }
        Set-Task $T 'failed' $msg
    }
    if ($T.state -eq 'running') { Set-Task $T 'done' $T.detail }
    # "Ignore" was chosen too late to stop it: it is still not suggested again.
    if ($T.skip -eq 'ignore' -and $T.rec -and $T.rec.action -ne 'ignore' -and -not $T.retry) { Add-IgnoreRecord $T.item }
    Write-UpdLogResult $T
    if ($T.kind -eq 'restore') { $U.Run.steps += @{ key = 'restore-point'; state = $T.state; message = $T.detail } }
}

# The second try for programs whose failure can clear (retried once, after
# the others and once Windows Installer is free).
function Invoke-Retries($List, $Facts) {
    if (-not $global:QacCoreUpd.DryRun) { Start-Sleep -Seconds 15 }
    foreach ($t in @($List)) {
        $t.retried = $true
        Invoke-PlanTask $t $Facts
    }
    $List.Clear()
}

function Add-IgnoreRecord($P) {
    $global:QacCoreUpd.Run.programs += @{ name = $P.name; id = $P.id; action = 'ignore'; version = $P.version; available = $P.available; result = 'done'; code = $null; message = 'Ignored: not suggested again' }
}

function Invoke-Plan($Tasks, $Facts, $Sync) {
    $U = $global:QacCoreUpd
    $U.Run = @{ id = [guid]::NewGuid().ToString('N'); startedAt = (Get-IsoNow); finishedAt = ''; computer = $env:COMPUTERNAME; steps = @(); programs = @(); restartNeeded = $false; dryRun = [bool]$U.DryRun }
    $U.Refreshed = $false
    $U.RestoreOk = $false
    $U.PowerHold = Test-FirmwareHold
    if ($null -eq $U.SignedIn) { $U.SignedIn = Get-SignedInSids }
    Start-UpdLog $Tasks
    if (-not $U.DryRun) { Set-StayAwake $true; Remove-StaleTasks }
    try {
        # Programs left alone from now on (chosen on the first screen).
        foreach ($x in @($U.Ignores)) { if ($x) { Add-IgnoreRecord $x } }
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
        Set-StayAwake $false
        # A firmware update may still be finishing: the hour that the window asks for.
        if ($U.PowerHold) { try { [QacCore.Native]::StayAwakeFor(60) } catch {} }
        Write-UpdLog ''
        Write-UpdLog ('Finished. Restart needed: ' + $(if ($U.Run.restartNeeded) { 'yes' } else { 'no' }))
        $U.LogFile = $null
        if ($Sync) { $Sync.restartNeeded = [bool]$U.Run.restartNeeded; $Sync.powerHold = [bool]$U.PowerHold; $Sync.done = $true }
    }
    return $U.Run
}
