# QAC Computer Guardian (Windows): the app's plain helpers, kept apart from the window so they can
# be tested. No window code here. Pure ASCII. Dot-sourced by QacApp.ps1.

$script:QacAppName = 'QAC Computer Guardian'
$script:QacVersion = '2.0.0'
$script:QacAppId = 'QAC.ComputerUpdater'
$script:QacTaskName = 'QAC Computer Guardian reminder'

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

# Every place the app reads or writes. Root is the install folder (or the kit's folder in
# development): the folder that holds collect\, app\ and qac\.
# Root is the install folder (it holds QAC Computer Guardian.exe, collect\ and qac\), or in the
# development checkout the repository (apps\windows is two folders down, the kit's scripts are in
# apps\core\collect). Kit is the folder that holds collect\: the install folder, or the checkout's kit\.
function Get-QacPaths([string]$ScriptDir) {
    $root = [IO.Path]::GetFullPath([IO.Path]::Combine($ScriptDir, '..\..'))
    $kitDir = $root
    if (-not [IO.File]::Exists([IO.Path]::Combine($root, 'collect\Assess-Windows.ps1')) -and -not (Test-QacUnderProgramFiles $root)) {
        $kitDir = [IO.Path]::Combine($root, 'kit')
    }
    $data = Get-QacOverride $root 'QAC_DATA_DIR'
    if (-not $data) { $data = [IO.Path]::Combine([Environment]::GetFolderPath('CommonApplicationData'), 'QAC Computer Guardian') }
    $exe = [IO.Path]::Combine($root, 'QAC Computer Guardian.exe')
    if (-not [IO.File]::Exists($exe)) { $exe = [IO.Path]::Combine($root, 'apps\windows\bin\QAC Computer Guardian.exe') }
    $ico = [IO.Path]::Combine($root, 'qac.ico')
    if (-not [IO.File]::Exists($ico)) { $ico = [IO.Path]::Combine($root, 'apps\brand\qac.ico') }
    # "Need a hand?": the installer's clean copy of the helper file, in the install folder.
    $helper = Get-QacOverride $root 'QAC_HELPER_FILE'
    if (-not $helper) { $helper = [IO.Path]::Combine($root, 'QAC helper.json') }
    return @{
        Root = $root; Kit = $kitDir; DataDir = $data
        ChecksDir = [IO.Path]::Combine($data, 'checks'); SettingsFile = [IO.Path]::Combine($data, 'settings.json')
        UpdateFile = [IO.Path]::Combine($data, 'update.json')
        Exe = $exe; Icon = $ico; HelperFile = $helper
        AssessScript = [IO.Path]::Combine($kitDir, 'collect\Assess-Windows.ps1')
        UpdateScript = [IO.Path]::Combine($kitDir, 'collect\Update-Windows.ps1')
        TaskPrefix = (Get-QacOverride $root 'QAC_TASK_PREFIX')
        AssessArgs = (Get-QacOverride $root 'QAC_ASSESS_ARGS')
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

# ------------------------------------------------------------ need a hand --
# The person who set the app up ("QAC helper.json": { "name": "...", "contact": "..." }, copied
# into the install folder by the installer). The sidebar shows it as plain text, never as a link,
# and only when the file is valid: not a link, under 4 KB, one JSON object whose name and contact
# are both texts. Each text loses control and invisible formatting characters (such as
# right-to-left overrides), has its runs of spaces made one, and is cut to 60 characters (the same
# rules as the installer, apps\install\QacInstallCommon.ps1).

function ConvertTo-QacHelperLine([string]$Text) {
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
        if ($c -eq [char]0xFFFD) { continue }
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

# @{ name; contact } (clean texts) from the helper file, or $null when there is none or it is not valid.
function Read-QacHelperCard([string]$Path) {
    try {
        if (-not $Path) { return $null }
        $file = New-Object IO.FileInfo ([IO.Path]::GetFullPath($Path))
        if (-not $file.Exists) { return $null }
        if (($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { return $null }
        if ($file.Length -lt 2 -or $file.Length -ge 4096) { return $null }
        $o = Read-QacJsonFile $file.FullName
        if ($null -eq $o -or -not $o.ContainsKey('name') -or -not $o.ContainsKey('contact')) { return $null }
        if ($o['name'] -isnot [string] -or $o['contact'] -isnot [string]) { return $null }
        $name = ConvertTo-QacHelperLine $o['name']
        $contact = ConvertTo-QacHelperLine $o['contact']
        if (-not $name -or -not $contact) { return $null }
        return @{ name = $name; contact = $contact }
    } catch {}
    return $null
}

# Settings > "Who to ask for help" (docs\DESIGN.md, "Need a hand?"): the helper file is changeable,
# so other technicians can share the app with their own people. The file is written as
# {"name":"...","contact":"..."} (UTF-8, no BOM), never through a link, and never half written.

# True when the helper file's place holds something that must not be written through or replaced:
# a link (reparse point) or a folder.
function Test-QacHelperBlocked([string]$Full) {
    try { $a = [IO.File]::GetAttributes($Full) } catch { return $false }
    return (($a -band [IO.FileAttributes]::ReparsePoint) -ne 0) -or (($a -band [IO.FileAttributes]::Directory) -ne 0)
}

# Saves who to ask for help: both texts cleaned as the app does when it reads them, written to a
# temporary file in the same folder, then put in place. 'saved'; 'missing' when either text is empty
# after cleaning (nothing is written); 'failed' when it could not be written (nothing changed).
function Save-QacHelperCard([string]$Path, [string]$Name, [string]$Contact) {
    $n = ConvertTo-QacHelperLine $Name
    $c = ConvertTo-QacHelperLine $Contact
    if (-not $n -or -not $c) { return 'missing' }
    $tmp = $null
    try {
        if (-not $Path) { return 'failed' }
        $full = [IO.Path]::GetFullPath($Path)
        $dir = [IO.Path]::GetDirectoryName($full)
        if (-not [IO.Directory]::Exists($dir)) { return 'failed' }
        if (Test-QacHelperBlocked $full) { return 'failed' }
        # Cleaning leaves no control characters, so only the backslash and the quote need escaping.
        $q = { param([string]$s) '"' + $s.Replace('\', '\\').Replace('"', '\"') + '"' }
        $json = '{"name":' + (& $q $n) + ',"contact":' + (& $q $c) + '}'
        $tmp = [IO.Path]::Combine($dir, '.QAC helper.' + [Guid]::NewGuid().ToString('N') + '.tmp')
        [IO.File]::WriteAllText($tmp, $json, (New-Object Text.UTF8Encoding($false)))
        # (No backup copy: [NullString]::Value, since PowerShell would pass $null as an empty path.)
        if ([IO.File]::Exists($full)) { [IO.File]::Replace($tmp, $full, [NullString]::Value) } else { [IO.File]::Move($tmp, $full) }
        $tmp = $null
        return 'saved'
    } catch {
        return 'failed'
    } finally {
        if ($tmp) { try { [IO.File]::Delete($tmp) } catch {} }
    }
}

# Removes who to ask for help (the sidebar then shows no "Need a hand?" card). 'removed' (also when
# none was set) or 'failed'. A link in its place is removed itself, never what it points to.
function Remove-QacHelperCard([string]$Path) {
    try {
        if (-not $Path) { return 'failed' }
        $full = [IO.Path]::GetFullPath($Path)
        try { $a = [IO.File]::GetAttributes($full) } catch [IO.FileNotFoundException] { return 'removed' } catch [IO.DirectoryNotFoundException] { return 'removed' }
        if (($a -band [IO.FileAttributes]::Directory) -ne 0) { return 'failed' }
        [IO.File]::Delete($full)
        return 'removed'
    } catch {
        return 'failed'
    }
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
    $again = ' Install QAC Computer Guardian again.'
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

# ------------------------------------------------------- checks and runs --

function ConvertFrom-QacStamp([string]$Name) {
    $m = [regex]::Match($Name, '^(\d{4})-(\d\d)-(\d\d) (\d\d)(\d\d)(\d\d)')
    if (-not $m.Success) { return $null }
    try { return New-Object DateTime([int]$m.Groups[1].Value, [int]$m.Groups[2].Value, [int]$m.Groups[3].Value, [int]$m.Groups[4].Value, [int]$m.Groups[5].Value, [int]$m.Groups[6].Value) } catch { return $null }
}

# Saved checks, oldest first: @{ at = local time; dir; file }. Only folders named by their time
# that hold a scan.json.
function Get-QacCheckList([hashtable]$Paths) {
    $list = @()
    if (Get-QacDataProblem $Paths) { return $list }
    if (-not [IO.Directory]::Exists($Paths.ChecksDir)) { return $list }
    foreach ($d in [IO.Directory]::GetDirectories($Paths.ChecksDir)) {
        $when = ConvertFrom-QacStamp ([IO.Path]::GetFileName($d))
        $f = [IO.Path]::Combine($d, 'scan.json')
        if ($when -and [IO.File]::Exists($f)) { $list += @{ at = $when; dir = $d; file = $f } }
    }
    return @($list | Sort-Object { $_.at })
}

function Get-QacUpdateRuns([hashtable]$Paths) {
    if (Get-QacDataProblem $Paths) { return @() }
    $o = Read-QacJsonFile $Paths.UpdateFile
    if ($o -and $o.ContainsKey('runs') -and $o['runs'] -is [System.Collections.IEnumerable] -and $o['runs'] -isnot [string]) { return @($o['runs']) }
    return @()
}

# The saved checks as the report model reads them, oldest first: @( @{ at = ISO (UTC); scan = <parsed scan> } ).
# A damaged scan is left out. At most the newest 100.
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

function Get-QacChecks([hashtable]$Paths) {
    $out = @()
    $all = @(Get-QacCheckList $Paths)
    if ($all.Count -gt 100) { $all = @($all | Select-Object -Last 100) }
    foreach ($c in $all) {
        $scan = Read-QacJsonFile $c.file
        if ($scan) { $out += @{ at = $c.at.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ'); scan = $scan } }
    }
    return $out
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
    if (-not $n) { $n = 'Computer check-up' }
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

function Get-QacReminderXml([string]$Exe, [int]$Day, [string]$Every = 'month', [int]$Weekday = 1) {
    $x = [Security.SecurityElement]
    $start = (Get-Date).Date.ToString('yyyy-MM-dd') + 'T10:00:00'
    $schedule = Get-QacScheduleXml $Every $Day $Weekday
    return @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo><Description>A friendly reminder to check this computer with QAC Computer Guardian.</Description></RegistrationInfo>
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
    <ExecutionTimeLimit>PT2H</ExecutionTimeLimit>
  </Settings>
  <Actions Context="Users">
    <Exec><Command>$($x::Escape($Exe))</Command><Arguments>--reminder</Arguments></Exec>
  </Actions>
</Task>
"@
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
