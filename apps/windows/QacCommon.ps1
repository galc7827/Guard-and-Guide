# Guard & Guide (Windows): the app's plain helpers, kept apart from the window so they can
# be tested. No window code here. Pure ASCII. Dot-sourced by QacApp.ps1.

# The name people see; file, folder and task names use 'Guard and Guide' (an '&' breaks command lines).
$script:QacAppName = 'Guard & Guide'
$script:QacVersion = '2.9.0'
# The release date of this version (written by tools/set-version.js from CHANGELOG.md).
$script:QacReleaseDate = '2027-01-01'
$script:QacAppId = 'QAC.ComputerUpdater'
$script:QacTaskName = 'Guard and Guide reminder'

function Test-QacUnderProgramFiles([string]$Path) {
    # The folders Windows names, never an environment variable (a user can set those).
    foreach ($pf in @([Environment]::GetFolderPath('ProgramFiles'), [Environment]::GetFolderPath('ProgramFilesX86'))) {
        if ($pf -and $Path.TrimEnd('\').StartsWith($pf.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    return $false
}

# A test override (QAC_DATA_DIR and so on) counts only for a copy that is NOT installed in
# Program Files: the installed app runs as administrator and ignores them.
function Get-QacOverride([string]$Root, [string]$Name) {
    if (Test-QacUnderProgramFiles $Root) { return '' }
    $v = [Environment]::GetEnvironmentVariable($Name)
    if ($v) { return $v }
    return ''
}

# Every place the app reads or writes. Root is the install folder (it holds Guard and Guide.exe,
# collect\ and qac\), or in the development checkout the repository (apps\windows is two folders
# down). CoreDir is the folder that holds collect\: the install folder, or the checkout's apps\core.
function Get-QacPaths([string]$ScriptDir) {
    $root = [IO.Path]::GetFullPath([IO.Path]::Combine($ScriptDir, '..\..'))
    $coreDir = $root
    if (-not [IO.File]::Exists([IO.Path]::Combine($root, 'collect\Assess-Windows.ps1')) -and -not (Test-QacUnderProgramFiles $root)) {
        $coreDir = [IO.Path]::Combine($root, 'apps\core')
    }
    $data = Get-QacOverride $root 'QAC_DATA_DIR'
    if (-not $data) { $data = [IO.Path]::Combine([Environment]::GetFolderPath('CommonApplicationData'), 'Guard and Guide') }
    $exe = [IO.Path]::Combine($root, 'Guard and Guide.exe')
    if (-not [IO.File]::Exists($exe)) { $exe = [IO.Path]::Combine($root, 'apps\windows\bin\Guard and Guide.exe') }
    $ico = [IO.Path]::Combine($root, 'qac.ico')
    if (-not [IO.File]::Exists($ico)) { $ico = [IO.Path]::Combine($root, 'apps\brand\qac.ico') }
    return @{
        Root = $root; CoreDir = $coreDir; DataDir = $data
        ChecksDir = [IO.Path]::Combine($data, 'checks'); SettingsFile = [IO.Path]::Combine($data, 'settings.json')
        UpdateFile = [IO.Path]::Combine($data, 'update.json')
        ContactFile = [IO.Path]::Combine($data, 'contact.json')
        KeptFile = [IO.Path]::Combine($data, 'kept.json')
        Exe = $exe; Icon = $ico
        AssessScript = [IO.Path]::Combine($coreDir, 'collect\Assess-Windows.ps1')
        UpdateScript = [IO.Path]::Combine($coreDir, 'collect\Update-Windows.ps1')
        FixScript = [IO.Path]::Combine($coreDir, 'collect\Fix-Windows.ps1')
        TaskPrefix = (Get-QacOverride $root 'QAC_TASK_PREFIX')
        AssessArgs = (Get-QacOverride $root 'QAC_ASSESS_ARGS')
        AppDir = $ScriptDir
    }
}

# ----------------------------------------------------------------- JSON --

$script:QacJson = $null
function Get-QacJson {
    if ($null -eq $script:QacJson) {
        Add-Type -AssemblyName System.Web.Extensions
        $s = New-Object System.Web.Script.Serialization.JavaScriptSerializer
        $s.MaxJsonLength = [int]::MaxValue
        $s.RecursionLimit = 200
        $script:QacJson = $s
    }
    return $script:QacJson
}

# A JSON file as parsed data, or $null when it is missing or not one complete JSON object.
function Read-QacJsonFile([string]$Path) {
    try {
        if (-not [IO.File]::Exists($Path)) { return $null }
        $t = ([IO.File]::ReadAllText($Path)).Trim()
        if ($t.Length -gt 0 -and [int][char]$t[0] -eq 65279) { $t = $t.Substring(1) }
        if (-not ($t.StartsWith('{') -and $t.EndsWith('}'))) { return $null }
        $o = (Get-QacJson).DeserializeObject($t)
        if ($o -is [System.Collections.IDictionary]) { return $o }
    } catch {}
    return $null
}

# ---------------------------------------------------------------- about --
# Settings > About's version line: "Version 2.6.3, released 20 December 2026" (in English, whatever the
# computer's language), or just "Version 2.6.3" when the release date is missing or not a date.
function Get-QacVersionLine([string]$Version = $script:QacVersion, [string]$Released = $script:QacReleaseDate) {
    $line = 'Version ' + $Version
    $d = [datetime]::MinValue
    if ($Released -and [datetime]::TryParseExact($Released, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$d)) {
        $line += ', released ' + $d.ToString('d MMMM yyyy', [Globalization.CultureInfo]::GetCultureInfo('en-US'))
    }
    return $line
}

# The last lines of the sidebar: who publishes the app, with the year of this version's release date
# (so the year changes by itself with a version released in a new year).
function Get-QacStudioLine([string]$Released = $script:QacReleaseDate) {
    if ($Released -match '^(2\d{3})-\d{2}-\d{2}$') { return $Matches[1] + ' Craft and Logic Studio' }
    return 'Craft and Logic Studio'
}

# ------------------------------------------------------------- settings --

# settings.json: reminder (on or off), reminderEvery (day, week or month; month when missing, so
# older files keep working), reminderDay (1 to 28) and reminderWeekday (1 Monday to 7 Sunday).
function Get-QacDefaultSettings { return [ordered]@{ reminder = $true; reminderEvery = 'month'; reminderDay = 1; reminderWeekday = 1 } }

function ConvertTo-QacSettings($In) {
    $s = Get-QacDefaultSettings
    if ($In -is [System.Collections.IDictionary]) {
        # (By its keys: a hashtable, an ordered one and the JSON reader's dictionary all have them.)
        $keys = @($In.Keys | ForEach-Object { "$_" })
        if ($keys -contains 'reminder' -and $In['reminder'] -is [bool]) { $s.reminder = $In['reminder'] }
        if ($keys -contains 'reminderEvery' -and @('day', 'week', 'month') -contains "$($In['reminderEvery'])") { $s.reminderEvery = "$($In['reminderEvery'])" }
        if ($keys -contains 'reminderDay') {
            $d = 0
            if ([int]::TryParse("$($In['reminderDay'])", [ref]$d) -and $d -ge 1 -and $d -le 28) { $s.reminderDay = $d }
        }
        if ($keys -contains 'reminderWeekday') {
            $d = 0
            if ([int]::TryParse("$($In['reminderWeekday'])", [ref]$d) -and $d -ge 1 -and $d -le 7) { $s.reminderWeekday = $d }
        }
    }
    return $s
}

# Was the computer checked recently enough (last check $Last) that the reminder at $At stays quiet?
# Every day: checked that same day. Every week: under 6 days before. Every month: under 25 days.
function Test-QacRecentCheck([string]$Every, $Last, [datetime]$At) {
    if ($null -eq $Last) { return $false }
    if ($Every -eq 'day') { return ([datetime]$Last).Date -eq $At.Date }
    $limit = 25
    if ($Every -eq 'week') { $limit = 6 }
    return (($At - [datetime]$Last).TotalDays -lt $limit)
}

# The next reminder that will really show (10:00 every day, on the chosen weekday, or on the chosen
# day of the month), or $null when it is off. One too soon after the last check ($Last) is skipped.
function Get-QacNextReminder($Settings, [datetime]$Now, $Last = $null) {
    if (-not $Settings -or -not $Settings.reminder) { return $null }
    $every = "$($Settings.reminderEvery)"
    if ($every -ne 'day' -and $every -ne 'week') { $every = 'month' }
    if ($every -eq 'month') {
        $day = [int]$Settings.reminderDay
        if ($day -lt 1 -or $day -gt 28) { $day = 1 }
        $at = New-Object DateTime($Now.Year, $Now.Month, $day, 10, 0, 0)
    } else {
        $at = $Now.Date.AddHours(10)
        if ($every -eq 'week') {
            # Here 1 is Monday and 7 Sunday; .NET counts Sunday as 0.
            $wd = [int]$Settings.reminderWeekday
            if ($wd -lt 1 -or $wd -gt 7) { $wd = 1 }
            $at = $at.AddDays((($wd % 7) - [int]$at.DayOfWeek + 7) % 7)
        }
    }
    $next = { param($d) if ($every -eq 'month') { $d.AddMonths(1) } elseif ($every -eq 'week') { $d.AddDays(7) } else { $d.AddDays(1) } }
    if ($at -le $Now) { $at = & $next $at }
    for ($i = 0; $i -lt 3 -and (Test-QacRecentCheck $every $Last $at); $i++) { $at = & $next $at }
    return $at
}

# The folder the installer made for the app's data must be the real one: there, not a link to
# somewhere else, and owned by Administrators or SYSTEM (so no ordinary account could have put it
# there first). Returns '' when it is, otherwise a plain sentence for the person. A development run
# (a test folder given by QAC_DATA_DIR, never for an installed copy) only needs a folder that is there.
function Get-QacDataProblem([hashtable]$Paths) {
    $again = ' Install Guard & Guide again.'
    try {
        $dir = $Paths.DataDir
        if (-not [IO.Directory]::Exists($dir)) { return 'The folder where your checks are kept was not found.' + $again }
        $installed = (Test-QacUnderProgramFiles $Paths.Root)
        $toCheck = @($dir)
        if ([IO.Directory]::Exists($Paths.ChecksDir)) { $toCheck += $Paths.ChecksDir }
        foreach ($d in $toCheck) {
            if (([IO.File]::GetAttributes($d) -band [IO.FileAttributes]::ReparsePoint) -ne 0) { return 'The folder where your checks are kept is not the one the installer made.' + $again }
        }
        if ($installed) {
            $owner = (New-Object IO.DirectoryInfo($dir)).GetAccessControl([Security.AccessControl.AccessControlSections]'Owner').GetOwner([Security.Principal.SecurityIdentifier]).Value
            if ($owner -ne 'S-1-5-32-544' -and $owner -ne 'S-1-5-18') { return 'The folder where your checks are kept is not the one the installer made.' + $again }
        }
        return ''
    } catch { return 'The folder where your checks are kept could not be checked.' + $again }
}

function Read-QacSettings([hashtable]$Paths) { return (ConvertTo-QacSettings (Read-QacJsonFile $Paths.SettingsFile)) }

function Write-QacSettings([hashtable]$Paths, $Settings) {
    $s = ConvertTo-QacSettings $Settings
    # The installer makes the data folder (with the right permissions); the app never does.
    $problem = Get-QacDataProblem $Paths
    if ($problem) { throw $problem }
    # Written in place: the installer gives this file its own permissions (every account may read
    # it, for the reminder, while the checks are for administrators only), and a file put
    # in its place would take the folder's instead. A damaged file reads as the defaults.
    $bytes = (New-Object Text.UTF8Encoding($false)).GetBytes((Get-QacJson).Serialize($s))
    $mode = [IO.FileMode]::CreateNew
    if ([IO.File]::Exists($Paths.SettingsFile)) { $mode = [IO.FileMode]::Truncate }
    $fs = New-Object IO.FileStream($Paths.SettingsFile, $mode, [IO.FileAccess]::Write, [IO.FileShare]::None)
    try { $fs.Write($bytes, 0, $bytes.Length) } finally { $fs.Dispose() }
    return $s
}

# --------------------------------------------------------- need a hand --
# Someone to ask for help (docs\DESIGN.md, "Need a hand?"): a name and an email address, added in
# Settings and kept in contact.json in the data folder, on this computer only. The sidebar shows them
# as plain text, never as a link. There is none until someone adds one: the installer never reads,
# copies or makes this file, and no report or log says what is in it.

# One line of plain text: control and invisible formatting characters (such as right-to-left
# overrides) and broken characters dropped, runs of spaces made one, trimmed.
function ConvertTo-QacPlainLine([string]$Text) {
    $sb = New-Object Text.StringBuilder
    $space = $false
    for ($i = 0; $i -lt $Text.Length; $i++) {
        $c = $Text[$i]
        $pair = ''
        if ([char]::IsHighSurrogate($c)) {
            if ($i + 1 -ge $Text.Length -or -not [char]::IsLowSurrogate($Text[$i + 1])) { continue }
            $pair = $Text.Substring($i, 2)
            $cat = [Globalization.CharUnicodeInfo]::GetUnicodeCategory($Text, $i)
            $i++
        } else {
            if ($c -eq [char]0xFFFD) { continue }   # what a JSON reader puts for a broken character
            if ([char]::IsWhiteSpace($c)) { $space = $true; continue }
            $pair = [string]$c
            $cat = [Globalization.CharUnicodeInfo]::GetUnicodeCategory($c)
        }
        if ($cat -eq 'Control' -or $cat -eq 'Format' -or $cat -eq 'Surrogate') { continue }
        if ($space -and $sb.Length) { [void]$sb.Append(' ') }
        $space = $false
        [void]$sb.Append($pair)
    }
    return $sb.ToString()
}

# The name as it is kept and shown: one plain line, at most 60 characters.
function ConvertTo-QacContactName([string]$Text) {
    $t = ConvertTo-QacPlainLine $Text
    if ($t.Length -gt 60) {
        # (never cut inside a character: an accent or the second half of an emoji goes with its letter)
        $cut = [Globalization.StringInfo]::ParseCombiningCharacters($t) | Where-Object { $_ -le 60 } | Select-Object -Last 1
        $t = $t.Substring(0, $cut).TrimEnd()
    }
    return $t
}

# Is this one email address (name@example.com)? Never cut to fit: a shortened address is a wrong one.
function Test-QacEmail([string]$Text) {
    if ($Text.Length -gt 254) { return $false }
    return [regex]::IsMatch($Text, '^[\p{L}\p{N}.!#$%&''*+/=?^_`{|}~-]{1,64}@[\p{L}\p{N}-]+(\.[\p{L}\p{N}-]+)+\z')
}

# Something in a file's place that must not be read, written through or replaced: a link or a folder.
function Test-QacFileBlocked([string]$Path) {
    try { $a = [IO.File]::GetAttributes($Path) } catch { return $false }
    return (($a -band [IO.FileAttributes]::ReparsePoint) -ne 0) -or (($a -band [IO.FileAttributes]::Directory) -ne 0)
}

# Saves a small file of the app's data. It is written beside its place first, then put there whole. $false when that
# was not possible (what was there stays).
function Save-QacDataFile([hashtable]$Paths, [string]$File, $Data) {
    $tmp = $null
    try {
        if ((Get-QacDataProblem $Paths) -or (Test-QacFileBlocked $File)) { return $false }
        $tmp = [IO.Path]::Combine($Paths.DataDir, '.' + [IO.Path]::GetFileNameWithoutExtension($File) + '-' + [Guid]::NewGuid().ToString('N') + '.tmp')
        [IO.File]::WriteAllText($tmp, (Get-QacJson).Serialize($Data), (New-Object Text.UTF8Encoding($false)))
        # (No backup copy: [NullString]::Value, since PowerShell would pass $null as an empty path.)
        if ([IO.File]::Exists($File)) { [IO.File]::Replace($tmp, $File, [NullString]::Value) } else { [IO.File]::Move($tmp, $File) }
        $tmp = $null
        return $true
    } catch { return $false }
    finally { if ($tmp) { try { [IO.File]::Delete($tmp) } catch {} } }
}

# @{ name; email }, or $null when no one is set or the file is not a valid one.
function Read-QacContact([hashtable]$Paths) {
    try {
        if (Get-QacDataProblem $Paths) { return $null }
        if (Test-QacFileBlocked $Paths.ContactFile) { return $null }
        $file = New-Object IO.FileInfo ($Paths.ContactFile)
        if (-not $file.Exists -or $file.Length -gt 4096) { return $null }
        $o = Read-QacJsonFile $file.FullName
        if ($null -eq $o -or -not $o.ContainsKey('name') -or -not $o.ContainsKey('email')) { return $null }
        if ($o['name'] -isnot [string] -or $o['email'] -isnot [string]) { return $null }
        $name = ConvertTo-QacContactName $o['name']
        $email = ConvertTo-QacPlainLine $o['email']
        if (-not $name -or -not (Test-QacEmail $email)) { return $null }
        return @{ name = $name; email = $email }
    } catch {}
    return $null
}

# Keeps who to ask: 'saved'; 'missing' (the name or the address is empty) or 'email' (not an email
# address), and nothing is written; 'failed' (it could not be written, and what was there stays).
function Save-QacContact([hashtable]$Paths, [string]$Name, [string]$Email) {
    $n = ConvertTo-QacContactName $Name
    $e = ConvertTo-QacPlainLine $Email
    if (-not $n -or -not $e) { return 'missing' }
    if (-not (Test-QacEmail $e)) { return 'email' }
    if (Save-QacDataFile $Paths $Paths.ContactFile ([ordered]@{ name = $n; email = $e })) { return 'saved' }
    return 'failed'
}

# Removes who to ask: 'removed' (also when no one was set) or 'failed'. A link in its place is
# removed itself, never what it points to.
function Remove-QacContact([hashtable]$Paths) {
    try {
        if (Get-QacDataProblem $Paths) { return 'failed' }
        $f = $Paths.ContactFile
        if ([IO.Directory]::Exists($f)) { return 'failed' }
        [IO.File]::Delete($f)
        return 'removed'
    } catch { return 'failed' }
}

# ------------------------------------------------------- checks and runs --

function ConvertFrom-QacStamp([string]$Name) {
    $m = [regex]::Match($Name, '^(\d{4})-(\d\d)-(\d\d) (\d\d)(\d\d)(\d\d)')
    if (-not $m.Success) { return $null }
    try { return New-Object DateTime([int]$m.Groups[1].Value, [int]$m.Groups[2].Value, [int]$m.Groups[3].Value, [int]$m.Groups[4].Value, [int]$m.Groups[5].Value, [int]$m.Groups[6].Value) } catch { return $null }
}

# Saved checks, oldest first: @{ at = local time; dir; file }. Only folders named by their time
# that hold a scan.json. A name that cannot be right (up to 2.7.0 it was written in the computer's own
# calendar: 2569 or 1405 for 2026), or is later than its file (another time zone), gives way to the file's
# own time. One still ahead was saved while the clock was wrong: it is left out, or it would stay the
# newest until that day.
function Get-QacCheckList([hashtable]$Paths) {
    $list = @()
    if (Get-QacDataProblem $Paths) { return $list }
    if (-not [IO.Directory]::Exists($Paths.ChecksDir)) { return $list }
    $now = Get-Date
    foreach ($d in [IO.Directory]::GetDirectories($Paths.ChecksDir)) {
        $when = ConvertFrom-QacStamp ([IO.Path]::GetFileName($d))
        $f = [IO.Path]::Combine($d, 'scan.json')
        if (-not $when -or -not [IO.File]::Exists($f)) { continue }
        $saved = [IO.File]::GetLastWriteTime($f)
        if ($when.Year -lt 2020 -or $saved -lt $when) { $when = $saved }
        if ($when -le $now) { $list += @{ at = $when; dir = $d; file = $f } }
    }
    return @($list | Sort-Object { $_.at })
}

function Get-QacUpdateRuns([hashtable]$Paths) {
    if (Get-QacDataProblem $Paths) { return @() }
    $o = Read-QacJsonFile $Paths.UpdateFile
    if ($o -and $o.ContainsKey('runs') -and $o['runs'] -is [System.Collections.IEnumerable] -and $o['runs'] -isnot [string]) { return @($o['runs']) }
    return @()
}

# The websites and browser extensions the person chose to keep, so that they are not suggested again (QacFix.ps1):
# kept.json {version:1, kept:[{kind: website or extension, name, id, browser, user, at, until}]}. until: when they chose
# otherwise.
function Get-QacKept([hashtable]$Paths) {
    if ((Get-QacDataProblem $Paths) -or (Test-QacFileBlocked $Paths.KeptFile)) { return @() }
    $o = Read-QacJsonFile $Paths.KeptFile
    if ($o -and $o.ContainsKey('kept') -and $o['kept'] -is [object[]]) { return @($o['kept']) }
    return @()
}

# For an hour after a run whose firmware update may still be finishing, a report does not say to restart the
# computer, unless Windows was started since. It goes by the saved run, as the updates do (Test-FirmwareHold in
# UpdateCore.ps1), so also after the app was closed.
function Hide-QacRestart($Model, $Runs) {
    $end = $null
    foreach ($r in @($Runs)) {
        if (@($r.steps | Where-Object { $_.key -eq 'drivers' -and $_.message -match 'Firmware update status is uncertain' }).Count) {
            try { $end = [datetime]::Parse($r.finishedAt, [Globalization.CultureInfo]::InvariantCulture) } catch {}
        }
    }
    # (Abs: the clock may have been set back a little since. A run far ahead was saved while it was wrong.)
    if (-not $end -or [Math]::Abs(((Get-Date) - $end).TotalMinutes) -ge 60) { return }
    if ((Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue).LastBootUpTime -gt $end) { return }
    $restart = 'restart (the (PC|computer)|if it asks)'
    $leaveOn = 'A firmware update may still be finishing. Leave this PC on and plugged in for at least an hour before you restart it or turn it off.'
    foreach ($i in @($Model.attention) + @($Model.sections | ForEach-Object { $_.items })) { if ($i.action -match $restart) { $i.action = $leaveOn } }
    foreach ($i in @($Model.optional)) { if ($i.action -match $restart) { $i.action = '' } }
}

# True when checks can be saved in this folder, which must already be there (the installer makes
# it, the app never does). A copy installed in Program Files keeps its data in ProgramData, which
# only an administrator can write.
function Test-QacDataWritable([string]$Dir) {
    try {
        if (-not [IO.Directory]::Exists($Dir)) { return $false }
        $f = [IO.Path]::Combine($Dir, '.write-test-' + [Guid]::NewGuid().ToString('N'))
        [IO.File]::WriteAllText($f, 'x')
        [IO.File]::Delete($f)
        return $true
    } catch { return $false }
}

# The saved checks as the report model reads them, oldest first: @( @{ at = ISO (UTC); scan = <parsed scan> } ).
# A damaged scan is left out. Only the newest ones: at most $Most, or 100.
$script:QacMostChecks = 100
function Get-QacChecks([hashtable]$Paths, [int]$Most = $script:QacMostChecks) {
    $out = New-Object System.Collections.ArrayList
    $all = @(Get-QacCheckList $Paths)
    for ($i = $all.Count - 1; $i -ge 0 -and $out.Count -lt $Most; $i--) {
        $scan = Read-QacJsonFile $all[$i].file
        if ($scan) { $out.Insert(0, @{ at = $all[$i].at.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture); scan = $scan }) }
    }
    return $out.ToArray()
}

function Format-QacAgo($When) {
    if (-not $When) { return 'not checked yet' }
    $d = ((Get-Date).Date - ([datetime]$When).Date).Days
    if ($d -le 0) { return 'today' }
    if ($d -eq 1) { return 'yesterday' }
    if ($d -lt 60) { return "$d days ago" }
    return ([datetime]$When).ToString('MMMM d, yyyy', [Globalization.CultureInfo]::GetCultureInfo('en-US'))
}

# A file name for the save dialog: letters, numbers and a few marks, ending in the extension.
function ConvertTo-QacFileName([string]$Name, [string]$Ext = '.txt') {
    $n = ($Name -replace '[\x00-\x1f\\/:*?"<>|]', ' ').Trim(' ', '.')
    $n = ($n -replace '\s+', ' ')
    if ($n.EndsWith($Ext, [StringComparison]::OrdinalIgnoreCase)) { $n = $n.Substring(0, $n.Length - $Ext.Length).Trim(' ', '.') }
    if (-not $n) { $n = 'Computer report' }
    if ($n.Length -gt 100) { $n = $n.Substring(0, 100).Trim() }
    return $n + $Ext
}

# ------------------------------------------------------------- reminder --

# The task's schedule: every day, every week on the chosen weekday (1 Monday to 7 Sunday), or every
# month on the chosen day (1 to 28), at 10:00.
function Get-QacScheduleXml([string]$Every, [int]$Day, [int]$Weekday) {
    if ($Every -eq 'day') { return '<ScheduleByDay><DaysInterval>1</DaysInterval></ScheduleByDay>' }
    if ($Every -eq 'week') {
        if ($Weekday -lt 1 -or $Weekday -gt 7) { $Weekday = 1 }
        $n = @('Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday')[$Weekday - 1]
        return '<ScheduleByWeek><WeeksInterval>1</WeeksInterval><DaysOfWeek><' + $n + ' /></DaysOfWeek></ScheduleByWeek>'
    }
    $Day = [Math]::Min(28, [Math]::Max(1, $Day))
    return '<ScheduleByMonth><DaysOfMonth><Day>' + $Day + '</Day></DaysOfMonth><Months><January/><February/><March/><April/><May/><June/><July/><August/><September/><October/><November/><December/></Months></ScheduleByMonth>'
}

# A notice nobody answers is closed after three days (P3D, as the installer sets it): left open for ever in
# one account, it could keep the next reminder from the others.
function Get-QacReminderXml([string]$Exe, [int]$Day, [string]$Every = 'month', [int]$Weekday = 1) {
    $x = [Security.SecurityElement]
    $start = (Get-Date).ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture) + 'T10:00:00'
    $schedule = Get-QacScheduleXml $Every $Day $Weekday
    return @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo><Author>Craft and Logic Studio</Author><Description>Shows the reminder you chose in Guard &amp; Guide. It never starts a check by itself. To turn it off, open Guard &amp; Guide, then Settings.</Description></RegistrationInfo>
  <Triggers>
    <CalendarTrigger>
      <StartBoundary>$start</StartBoundary>
      <Enabled>true</Enabled>
      $schedule
    </CalendarTrigger>
  </Triggers>
  <Principals>
    <Principal id="Users"><GroupId>S-1-5-32-545</GroupId><RunLevel>LeastPrivilege</RunLevel></Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <StartWhenAvailable>true</StartWhenAvailable>
    <AllowStartOnDemand>true</AllowStartOnDemand>
    <Enabled>true</Enabled>
    <Hidden>false</Hidden>
    <ExecutionTimeLimit>P3D</ExecutionTimeLimit>
  </Settings>
  <Actions Context="Users">
    <Exec><Command>$($x::Escape($Exe))</Command><Arguments>--reminder</Arguments></Exec>
  </Actions>
</Task>
"@
}

# Is the reminder's task in Windows, and switched on? ($null when Windows does not say.)
function Test-QacReminderTask([hashtable]$Paths) {
    try {
        $svc = New-Object -ComObject 'Schedule.Service'
        $svc.Connect()
        foreach ($t in $svc.GetFolder('\').GetTasks(1)) { if ($t.Name -eq ($Paths.TaskPrefix + $script:QacTaskName)) { return [bool]$t.Enabled } }
        return $false
    } catch { return $null }
}

# Turns the reminder on (how often, and on which day) or off. Returns @{ ok; error }.
function Set-QacReminder([hashtable]$Paths, [bool]$On, [int]$Day, [string]$Every = 'month', [int]$Weekday = 1) {
    $name = $Paths.TaskPrefix + $script:QacTaskName
    try {
        if ($On) {
            if (-not [IO.File]::Exists($Paths.Exe)) { return @{ ok = $false; error = 'The app program was not found.' } }
            [void](Register-ScheduledTask -TaskName $name -Xml (Get-QacReminderXml $Paths.Exe $Day $Every $Weekday) -Force -ErrorAction Stop)
        } else {
            if (Get-ScheduledTask -TaskName $name -ErrorAction SilentlyContinue) { Unregister-ScheduledTask -TaskName $name -Confirm:$false -ErrorAction Stop }
        }
        return @{ ok = $true; error = '' }
    } catch { return @{ ok = $false; error = $_.Exception.Message } }
}
