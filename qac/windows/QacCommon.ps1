# QAC Computer Updater (Windows): the app's plain helpers, kept apart from the window so they can
# be tested. No window code here. Pure ASCII. Dot-sourced by QacApp.ps1.

$script:QacAppName = 'QAC Computer Updater'
$script:QacVersion = '1.0.0'
$script:QacAppId = 'QAC.ComputerUpdater'
$script:QacTaskName = 'QAC Computer Updater reminder'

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
function Get-QacPaths([string]$ScriptDir) {
    $root = [IO.Path]::GetFullPath([IO.Path]::Combine($ScriptDir, '..\..'))
    $data = Get-QacOverride $root 'QAC_DATA_DIR'
    if (-not $data) { $data = [IO.Path]::Combine([Environment]::GetFolderPath('CommonApplicationData'), 'QAC Computer Updater') }
    $exe = [IO.Path]::Combine($root, 'QAC Computer Updater.exe')
    if (-not [IO.File]::Exists($exe)) { $exe = [IO.Path]::Combine($root, 'qac\windows\bin\QAC Computer Updater.exe') }
    $ico = [IO.Path]::Combine($root, 'qac.ico')
    if (-not [IO.File]::Exists($ico)) { $ico = [IO.Path]::Combine($root, 'qac\brand\qac.ico') }
    return @{
        Root = $root; DataDir = $data
        ChecksDir = [IO.Path]::Combine($data, 'checks'); SettingsFile = [IO.Path]::Combine($data, 'settings.json')
        UpdateFile = [IO.Path]::Combine($data, 'update.json')
        Exe = $exe; Icon = $ico
        AssessScript = [IO.Path]::Combine($root, 'collect\Assess-Windows.ps1')
        UpdateScript = [IO.Path]::Combine($root, 'collect\Update-Windows.ps1')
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

# ------------------------------------------------------------- settings --

function Get-QacDefaultSettings { return @{ reminder = $true; reminderDay = 1 } }

function ConvertTo-QacSettings($In) {
    $s = Get-QacDefaultSettings
    if ($In -is [System.Collections.IDictionary]) {
        if ($In.ContainsKey('reminder') -and $In['reminder'] -is [bool]) { $s.reminder = $In['reminder'] }
        if ($In.ContainsKey('reminderDay')) {
            $d = 0
            if ([int]::TryParse("$($In['reminderDay'])", [ref]$d) -and $d -ge 1 -and $d -le 28) { $s.reminderDay = $d }
        }
    }
    return $s
}

# The folder the installer made for the app's data must be the real one: there, not a link to
# somewhere else, and owned by Administrators or SYSTEM (so no ordinary account could have put it
# there first). Returns '' when it is, otherwise a plain sentence for the person. A development run
# (a test folder given by QAC_DATA_DIR, never for an installed copy) only needs a folder that is there.
function Get-QacDataProblem([hashtable]$Paths) {
    $again = ' Install QAC Computer Updater again.'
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
    # it, for the monthly reminder, while the checks are for administrators only), and a file put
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

function Get-QacReminderXml([string]$Exe, [int]$Day) {
    $x = [Security.SecurityElement]
    $start = (Get-Date).Date.ToString('yyyy-MM-dd') + 'T10:00:00'
    return @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo><Description>Once a month, a friendly reminder to check this computer with QAC Computer Updater.</Description></RegistrationInfo>
  <Triggers>
    <CalendarTrigger>
      <StartBoundary>$start</StartBoundary>
      <Enabled>true</Enabled>
      <ScheduleByMonth>
        <DaysOfMonth><Day>$Day</Day></DaysOfMonth>
        <Months><January/><February/><March/><April/><May/><June/><July/><August/><September/><October/><November/><December/></Months>
      </ScheduleByMonth>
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

# Turns the monthly reminder on (for the chosen day) or off. Returns @{ ok; error }.
function Set-QacReminder([hashtable]$Paths, [bool]$On, [int]$Day) {
    $name = $Paths.TaskPrefix + $script:QacTaskName
    try {
        if ($On) {
            if (-not [IO.File]::Exists($Paths.Exe)) { return @{ ok = $false; error = 'The app program was not found.' } }
            [void](Register-ScheduledTask -TaskName $name -Xml (Get-QacReminderXml $Paths.Exe $Day) -Force -ErrorAction Stop)
        } else {
            if (Get-ScheduledTask -TaskName $name -ErrorAction SilentlyContinue) { Unregister-ScheduledTask -TaskName $name -Confirm:$false -ErrorAction Stop }
        }
        return @{ ok = $true; error = '' }
    } catch { return @{ ok = $false; error = $_.Exception.Message } }
}
