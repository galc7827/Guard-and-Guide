<#
.SYNOPSIS
    Computer Check-Up Kit - Windows assessment, and the start of the update step.

.DESCRIPTION
    Collects facts about this PC's condition, security settings, updates and
    software. Each PC gets its own folder in Check-Ups on the USB stick (found
    again by serial number), with one subfolder per visit holding before.json
    and after.json. The BEFORE and AFTER check-ups change no settings; they only
    save their own files.

    Run it BEFORE you work on the PC (phase "pre"), then optionally UPDATE (phase
    "update": opens the update window, Update-Windows.ps1, which updates and removes
    the programs you choose and installs Windows, Office and driver updates), then
    AFTER (phase "post"). Easiest: double-click "Start Check-Up (Windows)" in the Computer
    Check-Up folder on the stick, which asks for administrator rights so every check can run.

    Written for Windows PowerShell 2.0 and later (Windows 7 to 11).

.PARAMETER Phase
    pre = before you start work, update = update and clean up, post = after. Asked if omitted.

.PARAMETER DataDir
    Where the Check-Ups folder is. Default: Check-Ups at the top of the stick
    (falls back to Desktop\Check-Up Kit if the stick can't be written).

.PARAMETER Owner
    Owner's name. Nickname: e.g. "Pat's laptop". Notes: things you did.
    Asked when the script is started without -Phase.

.PARAMETER SkipUpdateScan
    Skip the online update checks: Windows Update and winget (faster; no pending-update lists).

.PARAMETER UpdateScanTimeoutSec
    Give up on the Windows Update scan after this many seconds (default 300).

.PARAMETER ProfilesDir
    For tests only: a folder whose subfolders stand in for the user profiles on this PC.

.PARAMETER AppUpdatesFile
    For tests only: a text file of winget output, read instead of running winget.

.PARAMETER Start
    Open the start window (StartWindow.ps1): "Start Check-Up (Windows).exe" (the stick's Computer Check-Up folder) uses this. Where
    the window cannot open (PowerShell 2), message boxes run a simple check-up instead.

.PARAMETER Ui
    For the start window: report each step as a line "@@CHECKUP@@" and a JSON object.

.PARAMETER Answers
    For the start window: the owner, nickname and notes typed there, one per line (UTF-8, Base64).

.PARAMETER UpdateDryRun
    For tests: the update step shows everything but changes nothing (it then needs no
    administrator permission).

.PARAMETER ScanFile
    For the QAC Computer Updater app: run one check and save it as this file (JSON), then stop. It
    keeps no BEFORE/AFTER folders, no copy on this PC and no list of check-ups, and asks nothing.
    Used with -Ui, so the app can show each step.

.PARAMETER Preview
    For development and tests, with -Start: save a picture of one screen of the start window
    (PreviewScreen: choose, after, update, scan, done, updated, error, offline, offline-update or
    offline-banner) and stop.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\Assess-Windows.ps1 -Phase pre
#>
param(
    [string]$Phase = '',
    [Alias('OutDir')][string]$DataDir = '',
    [string]$Owner = '',
    [string]$Nickname = '',
    [string[]]$Notes = @(),
    [switch]$SkipUpdateScan,
    [switch]$NoOpen,
    [int]$UpdateScanTimeoutSec = 300,
    [string]$BackupDir = '',
    [string]$ProfilesDir = '',
    [string]$AppUpdatesFile = '',
    [switch]$Start,
    [switch]$Ui,
    [string]$Answers = '',
    [string]$Preview = '',
    [string]$PreviewScreen = 'choose',
    [switch]$UpdateDryRun,
    [string]$ScanFile = ''
)

$ErrorActionPreference = 'Continue'
$CollectorVersion = '1.10.0'
if ($ScanFile -and -not $Phase) { $Phase = 'pre' }
$Interactive = -not $Phase
$ScriptPath = $MyInvocation.MyCommand.Definition
$ScriptDir = Split-Path -Parent $ScriptPath
$script:Errors = New-Object System.Collections.ArrayList
$GivenDataDir = $DataDir
$GivenBackupDir = $BackupDir

# ---------------------------------------------------------------- helpers --

function Add-Err([string]$Where, [string]$Message) {
    [void]$script:Errors.Add(('{0}: {1}' -f $Where, $Message))
}

function Invoke-Section([string]$Name, [scriptblock]$Block) {
    Send-Ui @{ t = 'step'; name = $Name }
    Write-Host ('  - {0}' -f $Name)
    try { & $Block } catch { Add-Err $Name $_.Exception.Message }
}

$HasCim = [bool](Get-Command Get-CimInstance -ErrorAction SilentlyContinue)

function Get-Wmi([string]$Class, [string]$Namespace = 'root\cimv2', [string]$Filter = '') {
    if ($HasCim) {
        if ($Filter) { return Get-CimInstance -ClassName $Class -Namespace $Namespace -Filter $Filter -ErrorAction Stop }
        return Get-CimInstance -ClassName $Class -Namespace $Namespace -ErrorAction Stop
    }
    if ($Filter) { return Get-WmiObject -Class $Class -Namespace $Namespace -Filter $Filter -ErrorAction Stop }
    return Get-WmiObject -Class $Class -Namespace $Namespace -ErrorAction Stop
}

function ConvertTo-IsoDate($Value) {
    if ($null -eq $Value) { return $null }
    $s = "$Value".Trim()
    if ($s -eq '') { return $null }
    try {
        if ($Value -is [datetime]) { $d = $Value }
        elseif ($s -match '^\d{14}\.\d{6}[+-]\d{3}$') { $d = [Management.ManagementDateTimeConverter]::ToDateTime($s) }
        elseif ($s -match '^\d{8}$') { $d = [datetime]::ParseExact($s, 'yyyyMMdd', [Globalization.CultureInfo]::InvariantCulture) }
        else { $d = [datetime]::Parse($s, [Globalization.CultureInfo]::InvariantCulture) }
        if ($d.Year -lt 1990 -or $d.Year -gt 2100) { return $null }
        return $d.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    } catch { return $null }
}

function Get-RegValue([string]$Path, [string]$Name) {
    try {
        $p = Get-ItemProperty -Path $Path -Name $Name -ErrorAction Stop
        return $p.$Name
    } catch { return $null }
}

function Get-Round($Bytes, [double]$Unit) {
    if ($null -eq $Bytes -or "$Bytes" -eq '') { return $null }
    return [math]::Round(([double]$Bytes) / $Unit, 1)
}

function Get-UserHives {
    # Registry hives of signed-in users, so per-user settings and apps are found
    # even when the script runs elevated under a different admin account.
    $list = @()
    try {
        foreach ($k in @(Get-ChildItem -Path 'Registry::HKEY_USERS' -ErrorAction Stop)) {
            # Local and Microsoft accounts (S-1-5-21-...) and work or school accounts (S-1-12-1-...).
            if ($k.PSChildName -match '^S-1-(5-21|12-1)-[\d-]+$') { $list += ('Registry::HKEY_USERS\' + $k.PSChildName) }
        }
    } catch {}
    return $list
}

function Format-JsonString([string]$Text) {
    if ($null -eq $Text) { return 'null' }
    if ($Text -notmatch '[\x00-\x1f"\\]') { return '"' + $Text + '"' }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('"')
    foreach ($ch in $Text.ToCharArray()) {
        $code = [int]$ch
        if ($code -eq 34) { [void]$sb.Append('\"') }
        elseif ($code -eq 92) { [void]$sb.Append('\\') }
        elseif ($code -eq 10) { [void]$sb.Append('\n') }
        elseif ($code -eq 13) { [void]$sb.Append('\r') }
        elseif ($code -eq 9) { [void]$sb.Append('\t') }
        elseif ($code -lt 32) { [void]$sb.Append(('\u{0:x4}' -f $code)) }
        else { [void]$sb.Append($ch) }
    }
    [void]$sb.Append('"')
    return $sb.ToString()
}

# Small JSON writer (ConvertTo-Json does not exist in PowerShell 2.0).
function ConvertTo-CheckupJson($Value, [int]$Indent = 0) {
    $pad = '  ' * ($Indent + 1)
    $pad0 = '  ' * $Indent
    if ($null -eq $Value) { return 'null' }
    if ($Value -is [bool]) { if ($Value) { return 'true' } else { return 'false' } }
    if ($Value -is [string] -or $Value -is [char] -or $Value -is [guid] -or $Value -is [enum]) { return (Format-JsonString ([string]$Value)) }
    if ($Value -is [datetime]) { return '"' + $Value.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ') + '"' }
    if ($Value -is [int] -or $Value -is [long] -or $Value -is [int16] -or $Value -is [byte] -or
        $Value -is [uint16] -or $Value -is [uint32] -or $Value -is [uint64] -or $Value -is [sbyte]) { return [string]$Value }
    if ($Value -is [double] -or $Value -is [single] -or $Value -is [decimal]) {
        $d = [double]$Value
        if ([double]::IsNaN($d) -or [double]::IsInfinity($d)) { return 'null' }
        return $d.ToString('R', [Globalization.CultureInfo]::InvariantCulture)
    }
    if ($Value -is [System.Collections.IDictionary]) {
        $keys = @($Value.Keys | ForEach-Object { [string]$_ } | Sort-Object)
        if ($keys.Count -eq 0) { return '{}' }
        $parts = @()
        foreach ($k in $keys) { $parts += ($pad + (Format-JsonString $k) + ': ' + (ConvertTo-CheckupJson $Value[$k] ($Indent + 1))) }
        return "{`n" + ($parts -join ",`n") + "`n$pad0}"
    }
    if ($Value -is [System.Collections.IEnumerable]) {
        $items = @($Value)
        if ($items.Count -eq 0) { return '[]' }
        $parts = @()
        foreach ($i in $items) { $parts += ($pad + (ConvertTo-CheckupJson $i ($Indent + 1))) }
        return "[`n" + ($parts -join ",`n") + "`n$pad0]"
    }
    return (Format-JsonString ([string]$Value))
}

# For the start window (-Ui): one line per event, "@@CHECKUP@@" and a JSON object, in ASCII.
function Send-Ui($Message) {
    if (-not $Ui) { return }
    $j = (ConvertTo-CheckupJson $Message) -replace "`n\s*", ''
    $sb = New-Object System.Text.StringBuilder
    foreach ($ch in $j.ToCharArray()) { if ([int]$ch -gt 126) { [void]$sb.Append(('\u{0:x4}' -f [int]$ch)) } else { [void]$sb.Append($ch) } }
    [Console]::Out.WriteLine('@@CHECKUP@@' + $sb.ToString())
    [Console]::Out.Flush()
}

# Start Check-Up runs this with no console window, so what it has to say there is a message box.
function Show-Box([string]$Text, [string]$Buttons = 'OK') {
    Add-Type -AssemblyName System.Windows.Forms
    return "$([Windows.Forms.MessageBox]::Show($Text, 'Computer Check-Up', $Buttons, 'Information'))"
}
$script:SimpleCheckup = $false

# ------------------------------------------------------------------ setup --

$IsAdmin = $false
try {
    $IsAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
} catch {}

$KitDir = Split-Path -Parent $ScriptDir
$NowIso = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
$NowStamp = Get-Date -Format 'yyyy-MM-dd HHmm'
$Utf8 = New-Object System.Text.UTF8Encoding($false)

$script:JsonParser = $null
function Initialize-JsonParser {
    try {
        Add-Type -AssemblyName System.Web.Extensions -ErrorAction Stop
        $s = New-Object System.Web.Script.Serialization.JavaScriptSerializer
        $s.MaxJsonLength = [int]::MaxValue
        $s.RecursionLimit = 1000
        $script:JsonParser = $s
        return $true
    } catch { return $false }
}

function ConvertTo-JsSafe([string]$Text) { $bs = [string][char]92; return $Text.Replace([string][char]0x2028, $bs + 'u2028').Replace([string][char]0x2029, $bs + 'u2029') }
function Get-TopString([string]$File, [string]$Name) {
    if (-not [IO.File]::Exists($File)) { return $null }
    $m = [regex]::Match([IO.File]::ReadAllText($File), '"' + $Name + '":\s*"([^"]*)"')
    if ($m.Success) { return $m.Groups[1].Value }
    return $null
}
# A scan file's text, or $null when it is not a complete JSON object (cut off or damaged).
# Strict: only text the JSON reader accepts as one object (the update log always needs this).
function Read-ScanText([string]$Path, [switch]$Strict) {
    try {
        if ($null -eq $script:JsonParser) { [void](Initialize-JsonParser) }
        $t = ([IO.File]::ReadAllText($Path)).Trim()
        if ($t.Length -gt 0 -and [int][char]$t[0] -eq 65279) { $t = $t.Substring(1) }
        if ($t.StartsWith('{') -and $t.EndsWith('}') -and $null -ne $script:JsonParser -and ($script:JsonParser.DeserializeObject($t) -is [System.Collections.IDictionary])) { return $t }
        if ($t.StartsWith('{') -and $t.EndsWith('}') -and $null -eq $script:JsonParser -and -not $Strict) { return $t }
    } catch {}
    return $null
}
# Writes a visit's checkup-data.js (its scans and its update log) and returns the number of scans.
function Write-CaseData([string]$V) {
    $id = $V.Substring($DataDir.Length).TrimStart('\', '/').Replace('\', '/')
    $b = [IO.Path]::Combine($V, 'before.json')
    $a = [IO.Path]::Combine($V, 'after.json')
    $u = [IO.Path]::Combine($V, 'update.json')
    $bj = 'null'
    if ([IO.File]::Exists($b)) { $bt = Read-ScanText $b; if ($bt) { $bj = $bt } }
    $aj = 'null'
    if ([IO.File]::Exists($a)) { $at = Read-ScanText $a; if ($at) { $aj = $at } }
    $uj = 'null'
    # The update log is written out again from what the reader understood, so nothing from the
    # file itself reaches the report page's script.
    if ([IO.File]::Exists($u)) {
        $ut = Read-ScanText $u -Strict
        if ($ut) {
            try { $uj = $script:JsonParser.Serialize($script:JsonParser.DeserializeObject($ut)).Replace([string][char]0x2028, '\u2028').Replace([string][char]0x2029, '\u2029') } catch { $uj = 'null' }
        }
    }
    # Earlier AFTER scans of this visit (kept as "after (replaced ...).json"), oldest first.
    $rc = @()
    foreach ($rf in @([IO.Directory]::GetFiles($V, 'after (replaced*.json'))) {
        $rt = Read-ScanText $rf
        if ($rt) { $rc += @{ at = "$(Get-TopString $rf 'collectedAt')"; json = $rt } }
    }
    $rc = @($rc | Sort-Object { $_.at })
    $rj = (@($rc | ForEach-Object { $_.json })) -join ','
    $scans = $rc.Count
    if ([IO.File]::Exists($b)) { $scans++ }
    if ([IO.File]::Exists($a)) { $scans++ }
    $js = 'window.CHECKUP_CASE = {"id":' + (Format-JsonString $id) + ',"before":' + $bj + ',"after":' + $aj + ',"rechecks":[' + $rj + '],"updates":' + $uj + "};`n"
    [IO.File]::WriteAllText([IO.Path]::Combine($V, 'checkup-data.js'), (ConvertTo-JsSafe $js), $Utf8)
    return $scans
}

# File work below uses .NET calls: PowerShell's own cmdlets treat [ ] in names as wildcards.
function Test-Writable([string]$Dir) {
    try {
        [void][IO.Directory]::CreateDirectory($Dir)
        $probe = [IO.Path]::Combine($Dir, '.write-test-' + [guid]::NewGuid().ToString())
        [IO.File]::WriteAllText($probe, 'x')
        [IO.File]::Delete($probe)
        return $true
    } catch { return $false }
}

# Where check-ups are kept: the Check-Ups folder next to "Check-Up Reports.html" on the stick.
# If the stick can't be written, use a copy of the kit's report page on the Desktop instead.
$OnStick = $true
if (-not $DataDir -and -not $ScanFile) {
    $DataDir = [IO.Path]::Combine($KitDir, 'Check-Ups')
    if (-not (Test-Writable $DataDir)) {
        $OnStick = $false
        $fallback = [IO.Path]::Combine([Environment]::GetFolderPath('Desktop'), 'Check-Up Kit')
        try {
            [void][IO.Directory]::CreateDirectory([IO.Path]::Combine($fallback, 'app'))
            [IO.File]::Copy([IO.Path]::Combine($KitDir, 'Check-Up Reports.html'), [IO.Path]::Combine($fallback, 'Check-Up Reports.html'), $true)
            foreach ($af in [IO.Directory]::GetFiles([IO.Path]::Combine($KitDir, 'app'))) {
                if ($af -match '\.(js|html)$') { [IO.File]::Copy($af, [IO.Path]::Combine([IO.Path]::Combine($fallback, 'app'), [IO.Path]::GetFileName($af)), $true) }
            }
        } catch {}
        $DataDir = [IO.Path]::Combine($fallback, 'Check-Ups')
    }
}
if ($DataDir) { try { [void][IO.Directory]::CreateDirectory($DataDir) } catch {} }
$Template = [IO.Path]::Combine($KitDir, 'app\open-report.html')
if (-not $BackupDir) { $BackupDir = [IO.Path]::Combine($env:ProgramData, 'Check-Up Kit') }

# Identify this PC: firmware serial number, else hardware UUID, else its name.
function Test-ValidId([string]$Value) {
    $v = "$Value".ToLower()
    if ($v.Length -lt 4) { return $false }
    if ($v -match 'notavailable|notapplicable|serial|tobefilled|default|^none$|^0123456789$|^123456789|^03000200040005000006000700080009$') { return $false }
    if (($v.Replace($v.Substring(0, 1), '')).Length -eq 0) { return $false }
    return $true
}
$ComputerLabel = $env:COMPUTERNAME
$biosSerial = ''
$sysUuid = ''
try { $cs0 = @(Get-Wmi 'Win32_ComputerSystem')[0]; if ("$($cs0.DNSHostName)".Trim()) { $ComputerLabel = "$($cs0.DNSHostName)".Trim() } } catch {}
try { $biosSerial = "$(@(Get-Wmi 'Win32_BIOS')[0].SerialNumber)".Trim() } catch {}
try { $sysUuid = "$(@(Get-Wmi 'Win32_ComputerSystemProduct')[0].UUID)".Trim() } catch {}
$Key = $biosSerial -replace '[^A-Za-z0-9-]', ''
if (-not (Test-ValidId $Key)) {
    $Key = $sysUuid -replace '[^A-Za-z0-9]', ''
    if (Test-ValidId $Key) { $Key = $Key.Substring(0, [Math]::Min(12, $Key.Length)) }
    else { $Key = $env:COMPUTERNAME -replace '[^A-Za-z0-9-]', ''; if ($Key.Length -gt 24) { $Key = $Key.Substring(0, 24) } }
}
if (-not $Key) { $Key = 'unknown-pc' }

# Folder name: "<computer name> - <id>"; found again by the id even if the PC is renamed.
$Nice = ($ComputerLabel -replace '[\\/:*?"<>|\x00-\x1f]', '').Trim(' ', '.')
if (-not $Nice) { $Nice = 'PC' }
$Case = $null
if ($DataDir) { foreach ($d in [IO.Directory]::GetDirectories($DataDir)) { if ([IO.Path]::GetFileName($d).EndsWith(' - ' + $Key)) { $Case = $d } } }
if (-not $Case) { $Case = [IO.Path]::Combine($DataDir, $Nice + ' - ' + $Key) }

function Get-LatestVisit {
    $last = $null
    if ([IO.Directory]::Exists($Case)) {
        $dirs = @([IO.Directory]::GetDirectories($Case))
        [Array]::Sort($dirs, [StringComparer]::Ordinal)
        foreach ($v in $dirs) { if ([IO.File]::Exists([IO.Path]::Combine($v, 'before.json'))) { $last = $v } }
    }
    return $last
}

# A copy of the BEFORE file is also kept on this PC until the AFTER run, in case the
# stick is lost or swapped. Put it back on the stick if it is missing there.
$BackupFile = [IO.Path]::Combine($BackupDir, $Key + '-before.json')
$BackupVisitFile = [IO.Path]::Combine($BackupDir, $Key + '-visit.txt')
$Restored = $null
if (-not $ScanFile -and [IO.File]::Exists($BackupFile) -and [IO.File]::Exists($BackupVisitFile)) {
    $bv = ([IO.File]::ReadAllText($BackupVisitFile)).Trim()
    if ($bv) {
        $bvDir = [IO.Path]::Combine($Case, $bv)
        if (-not [IO.File]::Exists([IO.Path]::Combine($bvDir, 'before.json'))) {
            try { [void][IO.Directory]::CreateDirectory($bvDir); [IO.File]::Copy($BackupFile, [IO.Path]::Combine($bvDir, 'before.json')); $Restored = $bvDir } catch {}
        }
    }
}
$Visit = Get-LatestVisit

function Read-Kv([string]$File, [string]$Name) {
    if (-not [IO.File]::Exists($File)) { return '' }
    foreach ($line in [IO.File]::ReadAllLines($File)) { if ($line.StartsWith($Name + '=')) { return $line.Substring($Name.Length + 1) } }
    return ''
}
if (-not $Owner) { $Owner = Read-Kv ([IO.Path]::Combine($Case, 'owner.txt')) 'owner' }
if (-not $Nickname) { $Nickname = Read-Kv ([IO.Path]::Combine($Case, 'owner.txt')) 'nickname' }
# From the start window: what was typed there replaces what was kept (a cleared box clears it).
if ($Answers) {
    try {
        $al = @(([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($Answers))).Split([char]10))
        $Owner = $al[0].Trim()
        $Nickname = ''
        if ($al.Count -gt 1) { $Nickname = $al[1].Trim() }
        $Notes = @($al | Select-Object -Skip 2 | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    } catch {}
}

# Start Check-Up: the start window, which runs each step in a second PowerShell (-Ui). It needs
# PowerShell 3 and .NET 4.5; without them (or if it cannot open), message boxes are used.
if ($Start -and -not $Phase) {
    $startProblem = ''
    if ($PSVersionTable.PSVersion.Major -ge 3 -and [IO.StreamReader].GetMethod('ReadLineAsync')) {
        $passArgs = @()
        if ($GivenDataDir) { $passArgs += @('-DataDir', ('"' + $GivenDataDir.TrimEnd('\') + '"')) }
        if ($GivenBackupDir) { $passArgs += @('-BackupDir', ('"' + $GivenBackupDir.TrimEnd('\') + '"')) }
        if ($ProfilesDir) { $passArgs += @('-ProfilesDir', ('"' + $ProfilesDir.TrimEnd('\') + '"')) }
        if ($AppUpdatesFile) { $passArgs += @('-AppUpdatesFile', ('"' + $AppUpdatesFile + '"')) }
        if ($SkipUpdateScan) { $passArgs += '-SkipUpdateScan' }
        if ($UpdateDryRun) { $passArgs += '-UpdateDryRun' }
        if ($UpdateScanTimeoutSec -ne 300) { $passArgs += @('-UpdateScanTimeoutSec', [string]$UpdateScanTimeoutSec) }
        try {
            . ([IO.Path]::Combine($ScriptDir, 'StartWindow.ps1'))
            $code = Show-StartWindow @{
                Script = $ScriptPath; Case = $Case; Restored = [bool]$Restored; Owner = $Owner; Nickname = $Nickname; Computer = $ComputerLabel
                IsAdmin = ($IsAdmin -or [bool]$UpdateDryRun); CanUpdate = ($PSVersionTable.PSVersion.Major -ge 5); PassArgs = $passArgs; Preview = $Preview; PreviewScreen = $PreviewScreen
            }
            exit $code
        } catch { $startProblem = $_.Exception.Message }
    }
    if ($Preview) { Write-Host ('The start window could not open: ' + $startProblem); exit 1 }
    $choice = Show-Box "The check-up window cannot open on this PC, so a simple check-up runs instead. It only looks; nothing is changed.`n`nHave you already worked on this PC today?`n`nYes: run the AFTER check-up.`nNo: run the BEFORE check-up." 'YesNoCancel'
    if ($choice -ne 'Yes' -and $choice -ne 'No') { exit 0 }
    $Phase = 'pre'
    if ($choice -eq 'Yes') { $Phase = 'post' }
    $Interactive = $false
    $script:SimpleCheckup = $true
    [void](Show-Box 'The check-up starts when you press OK. It takes about 1 to 5 minutes; a message appears when it is done.')
}

Write-Host ''
Write-Host '  Computer Check-Up Kit - Windows check-up' -ForegroundColor Cyan
Write-Host '  BEFORE and AFTER only read information. UPDATE changes only what you choose.' -ForegroundColor Gray
Write-Host ''

if ($Phase -ne 'pre' -and $Phase -ne 'post' -and $Phase -ne 'update') {
    $default = '1'
    if ($Visit) {
        $vparts = ([IO.Path]::GetFileName($Visit)).Split(' ')
        $vt = $vparts[1]
        Write-Host ("  Found this PC's BEFORE check-up from {0} at {1}:{2}." -f $vparts[0], $vt.Substring(0, 2), $vt.Substring(2, 2))
        if ($Restored) { Write-Host '  (It was missing from the stick, so it was restored from the copy kept on this PC.)' -ForegroundColor Gray }
        $default = '2'
        if ([IO.File]::Exists([IO.Path]::Combine($Visit, 'update.json'))) {
            Write-Host '  The update step has run on this visit.'
            $default = '3'
        } elseif ([IO.File]::Exists([IO.Path]::Combine($Visit, 'after.json'))) {
            $default = '3'
        }
    } else {
        Write-Host '  This PC has no earlier check-up on this stick.'
    }
    Write-Host ''
    Write-Host '  1 = BEFORE  (you have not worked on this PC yet; starts a new check-up)'
    Write-Host '  2 = UPDATE  (update and clean up: pick the programs to update or remove, plus Windows updates)'
    Write-Host '  3 = AFTER   (you have finished your work; run it again after more work, earlier scans are kept and compared)'
    $answer = Read-Host ('  Which is this? [default {0}]' -f $default)
    if ($null -eq $answer -or "$answer".Trim() -eq '') { $answer = $default }
    switch ("$answer".Trim()) {
        '2' { $Phase = 'update' }
        '3' { $Phase = 'post' }
        default { $Phase = 'pre' }
    }
}

# UPDATE: the update window does the work; then the visit's report data picks up its log.
if ($Phase -eq 'update') {
    if (-not $Visit) {
        Send-Ui @{ t = 'refused'; message = 'Do the BEFORE check-up first: the update step uses what it found.' }
        Write-Host ''
        Write-Host '  Run the BEFORE check-up first (1): the update step uses what it found.' -ForegroundColor Yellow
        exit 1
    }
    if ($PSVersionTable.PSVersion.Major -lt 5) {
        Send-Ui @{ t = 'refused'; message = 'The update step needs Windows 10 or 11. Update this PC by hand, then do the AFTER check-up.' }
        Write-Host ''
        Write-Host '  The update step needs Windows 10 or 11 (PowerShell 5). Update this PC by hand, then run AFTER.' -ForegroundColor Yellow
        exit 1
    }
    $label = $Nickname
    if (-not $label) { $label = $ComputerLabel }
    $global:CheckupRestartByCaller = $true
    $global:CheckupRestartRequested = $false
    $global:CheckupUi = [bool]$Ui
    $global:CheckupUpdateStarted = $false
    $global:CheckupRestartNeeded = $false
    $LASTEXITCODE = 0
    & ([IO.Path]::Combine($ScriptDir, 'Update-Windows.ps1')) -Visit $Visit -Nickname $label -KitRoot $KitDir -DryRun:$UpdateDryRun
    $updExit = $LASTEXITCODE
    try { [void](Write-CaseData $Visit) } catch {
        Write-Host ('  Could not add the update log to the report: ' + $_.Exception.Message) -ForegroundColor Yellow
        Send-Ui @{ t = 'warn'; message = ('What was done could not be added to the report (' + $_.Exception.Message + ').') }
    }
    # Not started (no administrator rights, or no BEFORE data): no "next" step to suggest.
    if ($updExit -eq 1) { Write-Host ''; exit 1 }
    Send-Ui @{ t = 'update-end'; code = [int]$updExit; started = [bool]$global:CheckupUpdateStarted; restartNeeded = [bool]$global:CheckupRestartNeeded }
    Write-Host ''
    Write-Host '  Next: when your work is done, run Start Check-Up again and choose 3 = AFTER.' -ForegroundColor Gray
    Write-Host ''
    if ($global:CheckupRestartRequested) {
        # As the Start menu restarts: a program with unsaved work can stop it and ask.
        Send-Ui @{ t = 'restarting' }
        Write-Host '  Restarting... (a program with unsaved work may ask first)'
        & ([IO.Path]::Combine($env:SystemRoot, 'System32\shutdown.exe')) /r /t 0
    }
    exit 0
}

if ($Interactive) {
    Write-Host ''
    Write-Host '  Press Enter to keep what is in [brackets], or to leave it blank.' -ForegroundColor Gray
    $a = Read-Host ("  Owner's name [{0}]" -f $Owner)
    if ("$a".Trim()) { $Owner = "$a".Trim() }
    $a = Read-Host ("  Nickname for this PC, e.g. Pat's laptop [{0}]" -f $Nickname)
    if ("$a".Trim()) { $Nickname = "$a".Trim() }
    if ($Phase -eq 'post') {
        Write-Host '  Updates, removed programs and changed settings are found automatically by' -ForegroundColor Gray
        Write-Host '  comparing with the BEFORE check-up, and the report says what is still left to do.' -ForegroundColor Gray
        Write-Host '  Optional: add work a scan can''t see, e.g. "Cleaned the fans" or "Showed Pat how'
        Write-Host '  to spot scam calls". One item per line; press Enter on an empty line to finish.'
        $typed = @()
        while ($true) {
            $line = Read-Host '    -'
            if (-not "$line".Trim()) { break }
            $typed += "$line".Trim()
        }
        $Notes = @($Notes) + $typed
    }
}
$Owner = "$Owner" -replace '[\r\n]', ''
$Nickname = "$Nickname" -replace '[\r\n]', ''

if (-not $IsAdmin) {
    Write-Host ''
    Write-Host '  Not running as administrator: some checks (BitLocker, TPM, disk health,' -ForegroundColor Yellow
    Write-Host '  restore points) will be skipped. Use "Start Check-Up (Windows)" in the stick''s Computer Check-Up folder for all checks.' -ForegroundColor Yellow
}
Write-Host ''
$phaseWord = 'BEFORE'
if ($Phase -eq 'post') { $phaseWord = 'AFTER' }
Write-Host ('  Collecting ({0} check-up)...' -f $phaseWord)
# Every Invoke-Section below, plus the Windows Update search and saving.
Send-Ui @{ t = 'start'; phase = $Phase; total = ([regex]::Matches([IO.File]::ReadAllText($ScriptPath), "(?m)^Invoke-Section '")).Count + 2 }

$device = @{}
$osInfo = @{}
$storage = @{ volumes = @(); disks = @() }
$battery = @{ present = $false }
$updates = @{ pending = @(); recent = @(); scanned = $false }
$security = @{}
$accounts = @()
$software = @{ apps = @(); browsers = @(); startup = @(); extensions = @(); browserProfiles = @(); appUpdates = $null }
$network = @{ active = $null; proxy = @{ enabled = $null; server = $null; autoConfigUrl = $null }; hosts = @{ total = $null; entries = @() }
    wifi = $null; wifiBlocked = $null; dns = @{ servers = @(); manual = @() }; shares = @() }
$backup = @{}
$win11 = @{ indicators = @() }

# ----------------------------------------------------------------- device --

Invoke-Section 'Computer' {
    $cs = Get-Wmi 'Win32_ComputerSystem'
    $bios = Get-Wmi 'Win32_BIOS'
    $cpu = @(Get-Wmi 'Win32_Processor')[0]
    $device.computerName = $env:COMPUTERNAME
    $device.manufacturer = "$($cs.Manufacturer)".Trim()
    $device.model = "$($cs.Model)".Trim()
    try {
        $csp = Get-Wmi 'Win32_ComputerSystemProduct'
        $ver = "$($csp.Version)".Trim()
        if ($device.manufacturer -match 'lenovo' -and $ver -and $ver -notmatch '^(none|to be filled)') { $device.model = $ver + ' (' + $device.model + ')' }
    } catch {}
    $device.serial = "$($bios.SerialNumber)".Trim()
    $device.key = $Key
    $device.cpu = ("$($cpu.Name)" -replace '\s+', ' ').Trim()
    $device.cpuCores = $cpu.NumberOfCores
    $device.cpuThreads = $cpu.NumberOfLogicalProcessors
    $arch = $env:PROCESSOR_ARCHITEW6432
    if (-not $arch) { $arch = $env:PROCESSOR_ARCHITECTURE }
    $device.arch = $arch
    # Installed memory: the sum of the memory chips. TotalPhysicalMemory is what Windows can use,
    # which leaves out memory kept for built-in graphics (up to 2 GB on some AMD laptops), so an
    # 8 GB PC would read 6 or 7 GB. It is only used when the chips are not listed (some virtual PCs).
    $usable = $cs.TotalPhysicalMemory
    $installed = $null
    try {
        $sum = [double]0
        foreach ($m in @(Get-Wmi 'Win32_PhysicalMemory')) { if ($m -and $m.Capacity) { $sum += [double]$m.Capacity } }
        if ($sum -gt 0) { $installed = $sum }
    } catch {}
    if ($null -eq $installed -or ("$usable" -ne '' -and $installed -lt [double]$usable)) { $installed = $usable }
    $device.ramGB = Get-Round $installed 1GB
    $device.firmware = "$($bios.SMBIOSBIOSVersion)".Trim()
    $device.firmwareDate = ConvertTo-IsoDate $bios.ReleaseDate
    $device.chassis = 'desktop'
    try {
        $laptopTypes = @(8, 9, 10, 11, 12, 14, 18, 21, 30, 31, 32)
        foreach ($t in @((Get-Wmi 'Win32_SystemEnclosure').ChassisTypes)) { if ($laptopTypes -contains [int]$t) { $device.chassis = 'laptop' } }
        if ($cs.PCSystemType -eq 2) { $device.chassis = 'laptop' }
    } catch {}
    $device.firmwareMode = $null
    try {
        if (-not ('CheckupFirmware' -as [type])) {
            Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class CheckupFirmware {
    [DllImport("kernel32.dll")] public static extern bool GetFirmwareType(ref uint firmwareType);
}
'@
        }
        $fwType = [uint32]0
        if ([CheckupFirmware]::GetFirmwareType([ref]$fwType)) {
            if ($fwType -eq 1) { $device.firmwareMode = 'Legacy BIOS' } elseif ($fwType -eq 2) { $device.firmwareMode = 'UEFI' }
        }
    } catch {}
}

# --------------------------------------------------------------------- os --

Invoke-Section 'Windows version' {
    $os = Get-Wmi 'Win32_OperatingSystem'
    $cv = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $osInfo.name = ("$($os.Caption)" -replace '^Microsoft\s+', '').Trim()
    $osInfo.version = "$($os.Version)"
    $osInfo.build = [int]$os.BuildNumber
    $osInfo.ubr = Get-RegValue $cv 'UBR'
    $dv = Get-RegValue $cv 'DisplayVersion'
    if (-not $dv) { $dv = Get-RegValue $cv 'ReleaseId' }
    $osInfo.displayVersion = $dv
    $osInfo.edition = Get-RegValue $cv 'EditionID'
    $osInfo.installationType = Get-RegValue $cv 'InstallationType'
    $osInfo.arch = "$($os.OSArchitecture)"
    $osInfo.installDate = ConvertTo-IsoDate $os.InstallDate
    $osInfo.lastBoot = ConvertTo-IsoDate $os.LastBootUpTime
    $osInfo.language = "$($os.MUILanguages | Select-Object -First 1)"
}

Invoke-Section 'Activation' {
    $lic = @(Get-Wmi 'SoftwareLicensingProduct' 'root\cimv2' "ApplicationID='55c92734-d682-4d71-983e-d6ec3f16059f' AND PartialProductKey IS NOT NULL")
    $osInfo.activated = $false
    $esu = @()
    foreach ($l in $lic) {
        if ("$($l.Name)" -match 'ESU') { $esu += @{ name = "$($l.Name)"; licensed = ($l.LicenseStatus -eq 1) } }
        elseif ($l.LicenseStatus -eq 1) { $osInfo.activated = $true }
    }
    $osInfo.esuLicenses = $esu
}

# ---------------------------------------------------------------- storage --

Invoke-Section 'Storage' {
    $vols = @()
    foreach ($v in @(Get-Wmi 'Win32_LogicalDisk' 'root\cimv2' 'DriveType=3')) {
        $vols += @{ name = "$($v.DeviceID)"; label = "$($v.VolumeName)"; fileSystem = "$($v.FileSystem)"; sizeGB = (Get-Round $v.Size 1GB); freeGB = (Get-Round $v.FreeSpace 1GB); system = ("$($v.DeviceID)" -eq $env:SystemDrive) }
    }
    $storage.volumes = $vols

    $sysDiskNumber = $null
    try { $sysDiskNumber = "$((Get-Partition -DriveLetter ($env:SystemDrive.TrimEnd(':')) -ErrorAction Stop).DiskNumber)" } catch {}

    $predict = @{}
    if ($IsAdmin) {
        try {
            foreach ($p in @(Get-Wmi 'MSStorageDriver_FailurePredictStatus' 'root\wmi')) { $predict["$($p.InstanceName)"] = [bool]$p.PredictFailure }
        } catch {}
    }
    $anyPredict = $false
    foreach ($k in $predict.Keys) { if ($predict[$k]) { $anyPredict = $true } }

    $disks = @()
    $gotPhysical = $false
    if (Get-Command Get-PhysicalDisk -ErrorAction SilentlyContinue) {
        try {
            foreach ($d in @(Get-PhysicalDisk -ErrorAction Stop)) {
                $media = "$($d.MediaType)"
                if ($media -eq '3') { $media = 'HDD' } elseif ($media -eq '4') { $media = 'SSD' } elseif ($media -eq '5') { $media = 'SCM' } elseif ($media -eq '0') { $media = 'Unspecified' }
                $bus = "$($d.BusType)"
                if ($bus -eq '17') { $bus = 'NVMe' } elseif ($bus -eq '11') { $bus = 'SATA' } elseif ($bus -eq '7') { $bus = 'USB' }
                if ($media -eq 'Unspecified' -and $bus -eq 'NVMe') { $media = 'SSD' }
                $health = "$($d.HealthStatus)"
                if ($health -eq '0') { $health = 'Healthy' } elseif ($health -eq '1') { $health = 'Warning' } elseif ($health -eq '2') { $health = 'Unhealthy' }
                $disk = @{ name = "$($d.FriendlyName)".Trim(); type = $media; bus = $bus; sizeGB = (Get-Round $d.Size 1GB); health = $health; system = ("$($d.DeviceId)" -eq $sysDiskNumber) }
                if ($IsAdmin) {
                    try {
                        $rc = $d | Get-StorageReliabilityCounter -ErrorAction Stop
                        $disk.wearPct = $rc.Wear
                        $disk.temperatureC = $rc.Temperature
                        $disk.powerOnHours = $rc.PowerOnHours
                        $disk.readErrorsUncorrected = $rc.ReadErrorsUncorrected
                    } catch {}
                }
                $disks += $disk
            }
            $gotPhysical = $true
        } catch { Add-Err 'Storage' ('Get-PhysicalDisk: ' + $_.Exception.Message) }
    }
    if (-not $gotPhysical) {
        foreach ($d in @(Get-Wmi 'Win32_DiskDrive')) {
            $disks += @{ name = "$($d.Model)".Trim(); type = 'Unknown'; bus = "$($d.InterfaceType)"; sizeGB = (Get-Round $d.Size 1GB); health = "$($d.Status)"; system = ("$($d.Index)" -eq $sysDiskNumber) }
        }
    }
    if ($predict.Count -gt 0) { $storage.smartPredictFailure = $anyPredict }
    $storage.disks = $disks

    $sys = $null
    foreach ($d in $disks) { if ($d.system) { $sys = $d } }
    if (-not $sys -and $disks.Count -gt 0) { $sys = $disks[0] }
    $sysVol = $null
    foreach ($v in $vols) { if ($v.system) { $sysVol = $v } }
    $storage.system = @{}
    if ($sys) { $storage.system.name = $sys.name; $storage.system.type = $sys.type; $storage.system.health = $sys.health; $storage.system.diskSizeGB = $sys.sizeGB }
    if ($predict.Count -gt 0) { $storage.system.predictFailure = $anyPredict }
    if ($sysVol) { $storage.system.sizeGB = $sysVol.sizeGB; $storage.system.freeGB = $sysVol.freeGB; $storage.system.fileSystem = $sysVol.fileSystem }
}

# ---------------------------------------------------------------- battery --

Invoke-Section 'Battery' {
    $bats = @(Get-Wmi 'Win32_Battery')
    if ($bats.Count -eq 0) { return }
    $battery.present = $true
    $battery.chargePct = $bats[0].EstimatedChargeRemaining
    $tmp = Join-Path $env:TEMP ('checkup-battery-' + [guid]::NewGuid().ToString() + '.xml')
    try {
        & powercfg.exe /batteryreport /xml /output "$tmp" 2>&1 | Out-Null
        if (Test-Path -LiteralPath $tmp -ErrorAction SilentlyContinue) {
            [xml]$x = Get-Content -LiteralPath $tmp -ErrorAction Stop | Out-String
            $b = @($x.BatteryReport.Batteries.Battery)[0]
            if ($b) {
                if ("$($b.DesignCapacity)" -match '^\d+$') { $battery.designCapacity = [int]$b.DesignCapacity }
                if ("$($b.FullChargeCapacity)" -match '^\d+$') { $battery.fullChargeCapacity = [int]$b.FullChargeCapacity }
                if ("$($b.CycleCount)" -match '^\d+$') { $battery.cycleCount = [int]$b.CycleCount }
                $battery.manufacturer = "$($b.Manufacturer)".Trim()
                $battery.chemistry = "$($b.Chemistry)".Trim()
            }
        }
    } finally {
        if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
    }
    if (-not $battery.designCapacity -and $IsAdmin) {
        try { $battery.designCapacity = [int](@(Get-Wmi 'BatteryStaticData' 'root\wmi')[0].DesignedCapacity) } catch {}
        try { $battery.fullChargeCapacity = [int](@(Get-Wmi 'BatteryFullChargedCapacity' 'root\wmi')[0].FullChargedCapacity) } catch {}
        try { $battery.cycleCount = [int](@(Get-Wmi 'BatteryCycleCount' 'root\wmi')[0].CycleCount) } catch {}
    }
}

# ---------------------------------------------------------------- updates --

Invoke-Section 'Update history' {
    $recent = @()
    $lastQuality = $null
    try {
        $searcher = (New-Object -ComObject Microsoft.Update.Session).CreateUpdateSearcher()
        $count = $searcher.GetTotalHistoryCount()
        if ($count -gt 0) {
            $hist = $searcher.QueryHistory(0, [Math]::Min($count, 300))
            foreach ($h in $hist) {
                if ($h.ResultCode -ne 2 -or -not $h.Title) { continue }
                $title = "$($h.Title)"
                if ($title -match 'Security Intelligence Update|Definition Update|KB2267602|Antimalware platform') { continue }
                $when = [datetime]::SpecifyKind($h.Date, [DateTimeKind]::Utc)
                if ($recent.Count -lt 25) { $recent += @{ title = $title; date = $when.ToString('yyyy-MM-ddTHH:mm:ssZ') } }
                if ($title -match 'Cumulative Update|Security Update|Quality Rollup|Servicing Stack|Extended Security') {
                    if ($null -eq $lastQuality -or $when -gt $lastQuality) { $lastQuality = $when }
                }
            }
        }
    } catch { Add-Err 'Update history' $_.Exception.Message }
    try {
        foreach ($hf in @(Get-HotFix -ErrorAction Stop)) {
            if (-not $hf.InstalledOn) { continue }
            $d = $null
            try { $d = [datetime]$hf.InstalledOn } catch {}
            if (-not $d -or $d.Year -lt 1990) { continue }
            if ($null -eq $lastQuality -or $d.ToUniversalTime() -gt $lastQuality) { $lastQuality = $d.ToUniversalTime() }
        }
    } catch {}
    $updates.recent = $recent
    if ($lastQuality) { $updates.lastInstalled = $lastQuality.ToString('yyyy-MM-ddTHH:mm:ssZ') }
}

Invoke-Section 'Update settings' {
    $au = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU'
    $updates.policyNoAutoUpdate = Get-RegValue $au 'NoAutoUpdate'
    $updates.policyAUOptions = Get-RegValue $au 'AUOptions'
    $ux = 'HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings'
    $pause = $null
    foreach ($n in @('PauseUpdatesExpiryTime', 'PauseQualityUpdatesEndTime', 'PauseFeatureUpdatesEndTime')) {
        $v = ConvertTo-IsoDate (Get-RegValue $ux $n)
        if ($v -and (-not $pause -or $v -gt $pause)) { $pause = $v }
    }
    $updates.pausedUntil = $pause
    try { $updates.serviceStartMode = "$((Get-Wmi 'Win32_Service' 'root\cimv2' "Name='wuauserv'").StartMode)" } catch {}
    try { $updates.notificationLevel = (New-Object -ComObject Microsoft.Update.AutoUpdate).Settings.NotificationLevel } catch {}
    $reboot = $false
    if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending' -ErrorAction SilentlyContinue) { $reboot = $true }
    if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired' -ErrorAction SilentlyContinue) { $reboot = $true }
    try { if ((New-Object -ComObject Microsoft.Update.SystemInfo).RebootRequired) { $reboot = $true } } catch {}
    $updates.rebootPending = $reboot
}

Send-Ui @{ t = 'step'; name = 'Waiting updates' }
if ($SkipUpdateScan) {
    $updates.scanError = 'Skipped (-SkipUpdateScan)'
} else {
    Write-Host ('  - Checking Windows Update for waiting updates (up to {0} min)' -f [math]::Ceiling($UpdateScanTimeoutSec / 60)) -NoNewline
    try {
        $job = Start-Job -ScriptBlock {
            # A failed search (no internet, for one) is reported as such, not as "nothing waiting".
            try {
                $session = New-Object -ComObject Microsoft.Update.Session
                $session.ClientApplicationID = 'Computer Check-Up Kit'
                $result = $session.CreateUpdateSearcher().Search('IsInstalled=0 and IsHidden=0')
                foreach ($u in $result.Updates) {
                    $cats = @(); foreach ($c in $u.Categories) { $cats += $c.Name }
                    $kbs = @(); foreach ($k in $u.KBArticleIDs) { $kbs += ('KB' + $k) }
                    '{0}|{1}|{2}|{3}|{4}' -f ("$($u.Title)" -replace '\|', '/'), ($cats -join ', '), $u.MsrcSeverity, ($kbs -join ','), $u.Type
                }
            } catch {
                $hr = ''
                try { $hr = '0x{0:X8}' -f $_.Exception.HResult } catch {}
                'FAILED|' + $hr + '|' + ("$($_.Exception.Message)" -replace '[\r\n|]+', ' ')
            }
        }
        $deadline = (Get-Date).AddSeconds($UpdateScanTimeoutSec)
        while ($job.State -eq 'Running' -and (Get-Date) -lt $deadline) { Start-Sleep -Seconds 3; Write-Host '.' -NoNewline }
        Write-Host ''
        if ($job.State -eq 'Completed') {
            $pending = @()
            $failed = $null
            foreach ($line in @(Receive-Job $job -ErrorAction SilentlyContinue)) {
                $f = "$line".Split('|')
                if ($f[0] -eq 'FAILED') { $failed = $f; continue }
                if ($f.Count -lt 5) { continue }
                $pending += @{ title = $f[0]; categories = $f[1]; severity = $f[2]; kb = $f[3]; driver = ($f[4] -eq '2') }
            }
            if ($failed) {
                # The report shows the reason in plain words; the code is kept for the technician.
                $code = "$($failed[1])"
                if (-not $code -and ($failed -join ' ') -match '0x([0-9A-Fa-f]{8})') { $code = '0x' + $Matches[1].ToUpper() }
                $updates.scanDetail = (("$code " + ($failed[2..($failed.Count - 1)] -join ' ')).Trim())
                if ($code -match '^0x(8024402C|80072EE7|80072EFD|80072EFE|80072F8F|8024401C|8024402F|80244022|8024401B|80244007)$') { $updates.scanError = 'This PC is not connected to the internet' }
                elseif ($code -match '^0x(80070422|8024A000)$') { $updates.scanError = 'The Windows Update service is turned off' }
                else { $updates.scanError = 'Windows Update gave an error' }
            } else {
                $updates.pending = $pending
                $updates.scanned = $true
            }
        } elseif ($job.State -eq 'Running') {
            Stop-Job $job
            $updates.scanError = 'Windows Update took too long to answer'
        } else {
            $reason = $job.ChildJobs[0].JobStateInfo.Reason
            $updates.scanDetail = "$reason"
            $updates.scanError = 'Windows Update gave an error'
        }
        Remove-Job $job -Force -ErrorAction SilentlyContinue
    } catch {
        Write-Host ''
        $updates.scanError = $_.Exception.Message
    }
}

# --------------------------------------------------------------- security --

Invoke-Section 'Antivirus' {
    $avs = @()
    try {
        foreach ($a in @(Get-Wmi 'AntiVirusProduct' 'root\SecurityCenter2')) {
            $hex = '{0:X6}' -f [int]$a.productState
            $enabled = ($hex.Substring(2, 2) -eq '10' -or $hex.Substring(2, 2) -eq '11')
            $upToDate = ($hex.Substring(4, 2) -eq '00')
            $avs += @{ name = "$($a.displayName)"; enabled = $enabled; upToDate = $upToDate; productState = [int]$a.productState }
        }
    } catch { Add-Err 'Antivirus' ('Security Center: ' + $_.Exception.Message) }
    $security.antivirus = $avs
    if (Get-Command Get-MpComputerStatus -ErrorAction SilentlyContinue) {
        try {
            $mp = Get-MpComputerStatus -ErrorAction Stop
            $def = @{
                serviceEnabled = [bool]$mp.AMServiceEnabled
                antivirusEnabled = [bool]$mp.AntivirusEnabled
                realtime = [bool]$mp.RealTimeProtectionEnabled
                signatureAgeDays = $mp.AntivirusSignatureAge
                signatureUpdated = (ConvertTo-IsoDate $mp.AntivirusSignatureLastUpdated)
                quickScanAgeDays = $mp.QuickScanAge
                fullScanAgeDays = $mp.FullScanAge
                runningMode = "$($mp.AMRunningMode)"
            }
            if ($null -ne $mp.IsTamperProtected) { $def.tamperProtected = [bool]$mp.IsTamperProtected }
            try { $def.puaProtection = [int](Get-MpPreference -ErrorAction Stop).PUAProtection } catch {}
            $security.defender = $def
        } catch { Add-Err 'Antivirus' ('Defender: ' + $_.Exception.Message) }
    }
    $smart = Get-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' 'EnableSmartScreen'
    if ($null -eq $smart) { $smart = Get-RegValue 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer' 'SmartScreenEnabled' }
    $security.smartScreen = "$smart"
}

Invoke-Section 'Firewall' {
    $fw = @{ profiles = @{}; products = @() }
    $got = $false
    if (Get-Command Get-NetFirewallProfile -ErrorAction SilentlyContinue) {
        try {
            $profs = $null
            try { $profs = @(Get-NetFirewallProfile -PolicyStore ActiveStore -ErrorAction Stop) } catch { $profs = @(Get-NetFirewallProfile -ErrorAction Stop) }
            foreach ($p in $profs) { $fw.profiles["$($p.Name)"] = ("$($p.Enabled)" -eq 'True' -or "$($p.Enabled)" -eq '1') }
            $got = $true
        } catch {}
    }
    if (-not $got) {
        $map = @{ Domain = 'DomainProfile'; Private = 'StandardProfile'; Public = 'PublicProfile' }
        foreach ($k in $map.Keys) {
            $v = Get-RegValue ('HKLM:\SYSTEM\CurrentControlSet\Services\SharedAccess\Parameters\FirewallPolicy\' + $map[$k]) 'EnableFirewall'
            if ($null -ne $v) { $fw.profiles[$k] = ([int]$v -eq 1) }
        }
    }
    try {
        foreach ($f in @(Get-Wmi 'FirewallProduct' 'root\SecurityCenter2')) {
            $hex = '{0:X6}' -f [int]$f.productState
            $fw.products += @{ name = "$($f.displayName)"; enabled = ($hex.Substring(2, 2) -eq '10' -or $hex.Substring(2, 2) -eq '11') }
        }
    } catch {}
    $vals = @($fw.profiles.Values)
    if ($vals.Count -gt 0) { $fw.enabled = -not ($vals -contains $false) } else { $fw.enabled = $null }
    $security.firewall = $fw
}

Invoke-Section 'Encryption' {
    $enc = @{ method = 'BitLocker'; enabled = $null }
    $done = $false
    if ($IsAdmin -and (Get-Command Get-BitLockerVolume -ErrorAction SilentlyContinue)) {
        try {
            $bl = Get-BitLockerVolume -MountPoint $env:SystemDrive -ErrorAction Stop
            $enc.status = "$($bl.VolumeStatus)"
            $enc.protection = "$($bl.ProtectionStatus)"
            $enc.enabled = ("$($bl.ProtectionStatus)" -eq 'On')
            $enc.percent = $bl.EncryptionPercentage
            $enc.protectors = @($bl.KeyProtector | ForEach-Object { "$($_.KeyProtectorType)" })
            $done = $true
        } catch { Add-Err 'Encryption' $_.Exception.Message }
    }
    if (-not $done) {
        try {
            $shell = New-Object -ComObject Shell.Application
            $v = $shell.NameSpace($env:SystemDrive + '\').Self.ExtendedProperty('System.Volume.BitLockerProtection')
            if ($null -ne $v) {
                $enc.shellValue = [int]$v
                if (@(1, 3, 6) -contains [int]$v) { $enc.enabled = $true; $enc.status = 'On' }
                elseif ([int]$v -eq 2) { $enc.enabled = $false; $enc.status = 'Off' }
                elseif ([int]$v -eq 5) { $enc.enabled = $false; $enc.status = 'Suspended' }
            }
        } catch {}
    }
    $security.encryption = $enc
}

Invoke-Section 'Secure Boot and TPM' {
    $sb = $null
    try { $sb = [bool](Confirm-SecureBootUEFI -ErrorAction Stop) } catch {
        $v = Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State' 'UEFISecureBootEnabled'
        if ($null -ne $v) { $sb = ([int]$v -eq 1) }
    }
    $security.secureBoot = $sb
    $tpm = @{ present = $null }
    try {
        $t = @(Get-Wmi 'Win32_Tpm' 'root\cimv2\Security\MicrosoftTpm')
        if ($t.Count -gt 0) {
            $tpm.present = $true
            $tpm.version = ("$($t[0].SpecVersion)".Split(',')[0]).Trim()
            $tpm.enabled = [bool]$t[0].IsEnabled_InitialValue
            $tpm.activated = [bool]$t[0].IsActivated_InitialValue
        } else { $tpm.present = $false }
    } catch {
        try {
            $out = & tpmtool.exe getdeviceinformation 2>$null | Out-String
            if ($out -match 'TPM Present:\s*(\w+)') { $tpm.present = ($Matches[1] -eq 'True') }
            if ($out -match 'TPM Version:\s*([\d.]+)') { $tpm.version = $Matches[1] }
        } catch {}
    }
    $security.tpm = $tpm
    $hvci = Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity' 'Enabled'
    if ($null -ne $hvci) { $security.memoryIntegrity = ([int]$hvci -eq 1) }
}

Invoke-Section 'Sign-in and sharing settings' {
    $sys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
    $security.uac = @{ enabled = ((Get-RegValue $sys 'EnableLUA') -ne 0); consentPromptAdmin = (Get-RegValue $sys 'ConsentPromptBehaviorAdmin'); secureDesktop = (Get-RegValue $sys 'PromptOnSecureDesktop') }
    $wl = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'
    $auto = "$(Get-RegValue $wl 'AutoAdminLogon')"
    $security.autoLogin = @{
        enabled = ($auto -eq '1')
        user = $(if ($auto -eq '1') { "$(Get-RegValue $wl 'DefaultUserName')" } else { $null })
        storedPassword = ($null -ne (Get-RegValue $wl 'DefaultPassword') -and "$(Get-RegValue $wl 'DefaultPassword')" -ne '')
    }
    $deny = Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server' 'fDenyTSConnections'
    $ra = Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\Remote Assistance' 'fAllowToGetHelp'
    $security.remoteAccess = @{ rdp = ($null -ne $deny -and [int]$deny -eq 0); remoteAssistance = ($null -ne $ra -and [int]$ra -eq 1) }
    $smb1 = $null
    if (Get-Command Get-SmbServerConfiguration -ErrorAction SilentlyContinue) {
        try { $smb1 = [bool](Get-SmbServerConfiguration -ErrorAction Stop).EnableSMB1Protocol } catch {}
    }
    if ($null -eq $smb1) {
        $v = Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters' 'SMB1'
        if ($null -ne $v) { $smb1 = ([int]$v -ne 0) }
        elseif ($osInfo.build -and $osInfo.build -lt 9600) { $smb1 = $true }
    }
    $security.smb1 = $smb1
}

Invoke-Section 'User accounts' {
    $adminNames = @()
    try {
        $adminGroup = (New-Object System.Security.Principal.SecurityIdentifier('S-1-5-32-544')).Translate([System.Security.Principal.NTAccount]).Value.Split('\')[-1]
        $grp = [ADSI]('WinNT://' + $env:COMPUTERNAME + '/' + $adminGroup + ',group')
        foreach ($m in @($grp.psbase.Invoke('Members'))) {
            $adminNames += $m.GetType().InvokeMember('Name', 'GetProperty', $null, $m, $null)
        }
    } catch { Add-Err 'User accounts' ('Administrators group: ' + $_.Exception.Message) }
    # When each account's profile was last loaded or unloaded (signed in or out). A cross-check
    # on LastLogon, which can lag for some sign-in methods. Older Windows: the NTUSER.DAT date.
    $profileUse = @{}
    try {
        foreach ($k in @(Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList' -ErrorAction Stop)) {
            # Local and Microsoft accounts only (not the system's service profiles).
            if ($k.PSChildName -notmatch '^S-1-5-21-') { continue }
            $p = Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction SilentlyContinue
            if (-not $p) { continue }
            $best = $null
            foreach ($pair in @(@('LocalProfileLoadTimeHigh', 'LocalProfileLoadTimeLow'), @('LocalProfileUnloadTimeHigh', 'LocalProfileUnloadTimeLow'))) {
                $hi = $p.($pair[0]); $lo = $p.($pair[1])
                if ($null -eq $hi -or $null -eq $lo) { continue }
                $h = [int64]$hi; if ($h -lt 0) { $h += 4294967296 }
                $l = [int64]$lo; if ($l -lt 0) { $l += 4294967296 }
                $ft = $h * 4294967296 + $l
                if ($ft -le 0) { continue }
                try { $d = [DateTime]::FromFileTimeUtc($ft); if ($null -eq $best -or $d -gt $best) { $best = $d } } catch { }
            }
            if ($null -eq $best -and $p.ProfileImagePath) {
                $hive = Join-Path ([Environment]::ExpandEnvironmentVariables("$($p.ProfileImagePath)")) 'NTUSER.DAT'
                $item = Get-Item -LiteralPath $hive -Force -ErrorAction SilentlyContinue
                if ($item) { $best = $item.LastWriteTimeUtc }
            }
            if ($null -ne $best) { $profileUse[$k.PSChildName] = $best }
        }
    } catch { Add-Err 'User accounts' ('Profiles: ' + $_.Exception.Message) }
    $list = @()
    $guest = $null
    if (Get-Command Get-LocalUser -ErrorAction SilentlyContinue) {
        foreach ($u in @(Get-LocalUser -ErrorAction Stop)) {
            $sid = "$($u.SID)"
            if ($sid -match '-501$') { $guest = [bool]$u.Enabled }
            if ($sid -match '-(500|501|503|504)$' -and -not $u.Enabled) { continue }
            $list += @{ name = "$($u.Name)"; enabled = [bool]$u.Enabled; admin = ($adminNames -contains $u.Name); lastLogon = (ConvertTo-IsoDate $u.LastLogon); profileLastUsed = (ConvertTo-IsoDate $profileUse[$sid]); passwordLastSet = (ConvertTo-IsoDate $u.PasswordLastSet); passwordRequired = [bool]$u.PasswordRequired; source = "$($u.PrincipalSource)"; builtin = ($sid -match '-(500|501|503|504)$') }
        }
    } else {
        foreach ($u in @(Get-Wmi 'Win32_UserAccount' 'root\cimv2' 'LocalAccount=True')) {
            $sid = "$($u.SID)"
            if ($sid -match '-501$') { $guest = -not $u.Disabled }
            if ($sid -match '-(500|501|503|504)$' -and $u.Disabled) { continue }
            # LastLogin is missing (and throws) for an account that never signed in.
            $last = $null
            try { $last = ([ADSI]('WinNT://' + $env:COMPUTERNAME + '/' + $u.Name + ',user')).psbase.InvokeGet('LastLogin') } catch { }
            $list += @{ name = "$($u.Name)"; enabled = (-not $u.Disabled); admin = ($adminNames -contains $u.Name); lastLogon = (ConvertTo-IsoDate $last); profileLastUsed = (ConvertTo-IsoDate $profileUse[$sid]); passwordRequired = [bool]$u.PasswordRequired; builtin = ($sid -match '-(500|501|503|504)$') }
        }
    }
    $script:accounts = $list
    $security.guestEnabled = $guest
    $security.adminMembers = $adminNames
}

# --------------------------------------------------------------- software --

# Windows Installer's "packed" form of a product code ({GUID} uninstall key name), or $null.
function Get-PackedGuid([string]$Guid) {
    $h = $Guid.Trim().Trim('{', '}').Replace('-', '')
    if ($h -notmatch '^[0-9A-Fa-f]{32}$') { return $null }
    $out = ''
    foreach ($part in @(@(0, 8), @(8, 4), @(12, 4))) {
        $c = $h.Substring($part[0], $part[1]).ToCharArray()
        [Array]::Reverse($c)
        $out += (-join $c)
    }
    for ($i = 16; $i -lt 32; $i += 2) { $out += $h.Substring($i + 1, 1) + $h.Substring($i, 1) }
    return $out.ToUpper()
}

# 32x32 PNG data URI of the icon named by an uninstall entry's DisplayIcon, or $null. Never throws.
$script:iconCache = @{}
function Get-AppIconUri([string]$DisplayIcon) {
    $ico = $null; $src = $null; $bmp = $null; $g = $null; $ms = $null; $pms = $null
    try {
        $p = "$DisplayIcon".Trim()
        if ($p -eq '') { return $null }
        if ($p.StartsWith('"')) {
            $e = $p.IndexOf('"', 1)
            if ($e -gt 0) { $p = $p.Substring(1, $e - 1) } else { $p = $p.Trim('"') }
        } else {
            $p = $p -replace ',\s*-?\d+\s*$', ''
        }
        $p = [Environment]::ExpandEnvironmentVariables($p.Trim().Trim('"'))
        if ($p -eq '') { return $null }
        if ($script:iconCache.ContainsKey($p)) { return $script:iconCache[$p] }
        $script:iconCache[$p] = $null
        if (-not (Test-Path -LiteralPath $p -PathType Leaf -ErrorAction SilentlyContinue)) { return $null }
        if ([IO.Path]::GetExtension($p).ToLower() -eq '.ico') {
            # Newer .ico files keep each size as a PNG, which System.Drawing.Icon reads as noise:
            # those are read as PNG pictures (the size nearest 32, larger first).
            $b = [IO.File]::ReadAllBytes($p)
            if ($b.Length -gt 22 -and [BitConverter]::ToUInt16($b, 2) -eq 1) {
                $n = [BitConverter]::ToUInt16($b, 4)
                $best = -1; $bestScore = [int]::MaxValue
                for ($i = 0; $i -lt $n -and (6 + 16 * $i + 16) -le $b.Length; $i++) {
                    $o = 6 + 16 * $i
                    $w = [int]$b[$o]; if ($w -eq 0) { $w = 256 }
                    if ($w -ge 32) { $score = $w - 32 } else { $score = 1000 + 32 - $w }
                    if ($score -lt $bestScore) { $bestScore = $score; $best = $o }
                }
                if ($best -ge 0) {
                    $size = [BitConverter]::ToUInt32($b, $best + 8); $off = [BitConverter]::ToUInt32($b, $best + 12)
                    if ($off + 8 -le $b.Length -and $size -le ($b.Length - $off) -and $b[$off] -eq 0x89 -and $b[$off + 1] -eq 0x50 -and $b[$off + 2] -eq 0x4E -and $b[$off + 3] -eq 0x47) {
                        $pms = New-Object System.IO.MemoryStream($b, [int]$off, [int]$size)
                        $src = [System.Drawing.Image]::FromStream($pms)
                    }
                }
            }
            if (-not $src) { $ico = New-Object System.Drawing.Icon($p, 32, 32) }
        }
        else { $ico = [System.Drawing.Icon]::ExtractAssociatedIcon($p) }
        if (-not $src -and -not $ico) { return $null }
        if (-not $src) { $src = $ico.ToBitmap() }
        $bmp = New-Object System.Drawing.Bitmap(32, 32)
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
        $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $g.DrawImage($src, 0, 0, 32, 32)
        $ms = New-Object System.IO.MemoryStream
        $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
        $uri = 'data:image/png;base64,' + [Convert]::ToBase64String($ms.ToArray())
        if ($uri.Length -ge 20000) { return $null }
        $script:iconCache[$p] = $uri
        return $uri
    } catch {
        return $null
    } finally {
        if ($ms) { $ms.Dispose() }
        if ($g) { $g.Dispose() }
        if ($bmp) { $bmp.Dispose() }
        if ($src) { $src.Dispose() }
        if ($pms) { $pms.Dispose() }
        if ($ico) { $ico.Dispose() }
    }
}

Invoke-Section 'Installed programs' {
    $roots = @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall')
    $userRoots = @{}
    foreach ($h in @(Get-UserHives)) { $ur = ($h + '\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'); $roots += $ur; $userRoots[$ur] = $true }
    $iconsOk = $false
    try { [void][Reflection.Assembly]::LoadWithPartialName('System.Drawing'); $iconsOk = $true } catch {}
    $iconCount = 0
    $seen = @{}
    $apps = New-Object System.Collections.ArrayList
    foreach ($root in $roots) {
        if (-not (Test-Path -Path $root -ErrorAction SilentlyContinue)) { continue }
        foreach ($key in @(Get-ChildItem -Path $root -ErrorAction SilentlyContinue)) {
            $p = Get-ItemProperty -Path $key.PSPath -ErrorAction SilentlyContinue
            if (-not $p) { continue }
            $name = "$($p.DisplayName)".Trim()
            if ($name -eq '') { continue }
            if ($p.SystemComponent -eq 1 -or $p.ParentKeyName) { continue }
            if ("$($p.ReleaseType)" -match 'Update|Hotfix') { continue }
            $ver = "$($p.DisplayVersion)".Trim()
            $id = ($name + '|' + $ver).ToLower()
            if ($seen.ContainsKey($id)) { continue }
            $seen[$id] = $true
            $icon = $null
            $iconFile = "$($p.DisplayIcon)".Trim()
            # Windows Installer (MSI) programs often list no DisplayIcon; their icon is kept with
            # the installer's product registration instead.
            if ($iconFile -eq '' -and $iconsOk) {
                $packed = Get-PackedGuid $key.PSChildName
                if ($packed) {
                    $pi = Get-ItemProperty -Path ('HKLM:\SOFTWARE\Classes\Installer\Products\' + $packed) -ErrorAction SilentlyContinue
                    if ($pi) { $iconFile = "$($pi.ProductIcon)".Trim() }
                }
            }
            if ($iconsOk -and $iconCount -lt 300 -and $iconFile -ne '') {
                $iconCount++
                $icon = Get-AppIconUri $iconFile
            }
            $scope = 'machine'
            if ($userRoots.ContainsKey($root)) { $scope = 'user' }
            $loc = "$($p.InstallLocation)".Trim()
            if ($loc -eq '') { $loc = $null }
            [void]$apps.Add(@{ name = $name; version = $ver; publisher = "$($p.Publisher)".Trim(); installDate = (ConvertTo-IsoDate $p.InstallDate); icon = $icon; scope = $scope; location = $loc })
        }
    }
    $software.apps = @($apps | Sort-Object { $_.name })
}

Invoke-Section 'Web browsers' {
    $pf = $env:ProgramFiles
    $pf86 = ${env:ProgramFiles(x86)}
    if (-not $pf86) { $pf86 = $pf }
    $profiles = @()
    try { foreach ($pr in @(Get-Wmi 'Win32_UserProfile')) { if (-not $pr.Special -and $pr.LocalPath) { $profiles += "$($pr.LocalPath)" } } } catch {}
    $defs = @(
        @{ name = 'Google Chrome'; rel = 'Google\Chrome\Application\chrome.exe'; user = 'AppData\Local\Google\Chrome\Application\chrome.exe' },
        @{ name = 'Microsoft Edge'; rel = 'Microsoft\Edge\Application\msedge.exe'; user = '' },
        @{ name = 'Mozilla Firefox'; rel = 'Mozilla Firefox\firefox.exe'; user = 'AppData\Local\Mozilla Firefox\firefox.exe' },
        @{ name = 'Brave'; rel = 'BraveSoftware\Brave-Browser\Application\brave.exe'; user = 'AppData\Local\BraveSoftware\Brave-Browser\Application\brave.exe' },
        @{ name = 'Opera'; rel = 'Opera\opera.exe'; user = 'AppData\Local\Programs\Opera\opera.exe' },
        @{ name = 'Vivaldi'; rel = 'Vivaldi\Application\vivaldi.exe'; user = 'AppData\Local\Vivaldi\Application\vivaldi.exe' }
    )
    $found = @()
    $seen = @{}
    foreach ($b in $defs) {
        $paths = @((Join-Path $pf $b.rel))
        if ($pf86 -ne $pf) { $paths += (Join-Path $pf86 $b.rel) }
        if ($b.user) { foreach ($pr in $profiles) { $paths += (Join-Path $pr $b.user) } }
        foreach ($path in $paths) {
            if (-not (Test-Path -LiteralPath $path -ErrorAction SilentlyContinue)) { continue }
            $item = Get-Item -LiteralPath $path -ErrorAction SilentlyContinue
            if (-not $item) { continue }
            $vi = $item.VersionInfo
            $ver = "$($vi.ProductVersion)".Trim()
            if (-not $ver) { $ver = "$($vi.FileVersion)".Trim() }
            $channel = $null
            if ($b.name -eq 'Mozilla Firefox') {
                $cp = Join-Path (Split-Path -Parent $path) 'defaults\pref\channel-prefs.js'
                if (Test-Path -LiteralPath $cp -ErrorAction SilentlyContinue) {
                    $t = Get-Content -LiteralPath $cp -ErrorAction SilentlyContinue | Out-String
                    if ($t -match 'app\.update\.channel"\s*,\s*"([^"]+)"') { $channel = $Matches[1] }
                }
            }
            $id = ($b.name + '|' + $ver)
            if ($seen.ContainsKey($id)) { continue }
            $seen[$id] = $true
            $found += @{ name = $b.name; version = $ver; channel = $channel; icon = (Get-AppIconUri $path) }
        }
    }
    $software.browsers = $found
}

Invoke-Section 'Startup programs' {
    $items = @()
    foreach ($s in @(Get-Wmi 'Win32_StartupCommand')) {
        $items += @{ name = "$($s.Name)"; command = "$($s.Command)"; location = "$($s.Location)" }
    }
    $software.startup = $items
}

# ------------------------------------------------- extensions and network --
# Read-only: extension folders and manifests, a few fields of each browser profile's
# Preferences / Secure Preferences, Firefox's extensions.json, the proxy settings and
# the hosts file. Never history, cookies, passwords, autofill, bookmarks or sessions.

# (Initialize-JsonParser is defined near the top: the update step uses it too.)

# Parsed JSON (dictionaries, object[] and scalars), or $null on any problem.
# Files larger than MaxBytes are skipped, so a huge or hostile file cannot stall the check-up.
function Read-JsonFile([string]$Path, [long]$MaxBytes = 1048576) {
    $fs = $null
    try {
        if (-not [IO.File]::Exists($Path)) { return $null }
        $fs = New-Object System.IO.FileStream($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]'ReadWrite, Delete')
        if ($fs.Length -gt $MaxBytes) { return $null }
        $sr = New-Object System.IO.StreamReader($fs, [Text.Encoding]::UTF8, $true)
        $t = $sr.ReadToEnd()
        $fs.Dispose()
        $fs = $null
        if ($t.Length -gt 0 -and [int][char]$t[0] -eq 65279) { $t = $t.Substring(1) }
        $obj = $script:JsonParser.DeserializeObject($t)
        return ,$obj
    } catch {
        return $null
    } finally {
        if ($fs) { $fs.Dispose() }
    }
}

# IDictionary.Contains by reflection: PowerShell hides it on the generic Dictionary the parser returns.
$script:DictContains = [System.Collections.IDictionary].GetMethod('Contains')
function Get-JKey($Obj, [string]$Key) {
    if ($Obj -is [System.Collections.IDictionary]) {
        if ($script:DictContains.Invoke($Obj, @($Key))) { return ,$Obj[$Key] }
    }
    return $null
}

function Get-JPath($Obj, [string[]]$Keys) {
    $c = $Obj
    foreach ($k in $Keys) {
        $c = Get-JKey $c $k
        if ($null -eq $c) { return $null }
    }
    return ,$c
}

function Format-CleanText($Value) {
    if ($null -eq $Value) { return '' }
    $s = [regex]::Replace([string]$Value, '[\x00-\x1f\x7f\u2028\u2029]', ' ').Trim()
    if ($s.Length -gt 300) { $s = $s.Substring(0, 300) }
    return $s
}

# Host name of a Chrome content-setting key such as "https://news.example:443,*"; $null if none.
function Get-NotifHost([string]$Key) {
    $k = $Key
    $c = $k.IndexOf(',')
    if ($c -ge 0) { $k = $k.Substring(0, $c) }
    $k = $k -replace '^[A-Za-z][A-Za-z0-9+.\-]*://', ''
    $k = $k -replace '^\[\*\.\]', ''
    $k = $k -replace '^\*\.', ''
    $k = $k -replace '[/?#].*$', ''
    $k = $k -replace ':\d+$', ''
    $k = $k.Trim().ToLower()
    if ($k -eq '' -or $k.Length -gt 253 -or $k -notmatch '^[^\s:/\\*,\[\]@]+$') { return $null }
    return $k
}

function Get-UrlHost([string]$Url) {
    if ($Url -match '^[A-Za-z][A-Za-z0-9+.\-]*://(?:[^/@?#\\\s]*@)?([^/:?#\[\]{}\\@\s]{1,253})(?:[/:?#\\]|$)') { return $Matches[1].ToLower() }
    return $null
}

function Compare-VerName([string]$A, [string]$B) {
    $pa = @($A -split '[._\-]')
    $pb = @($B -split '[._\-]')
    $n = [Math]::Max($pa.Count, $pb.Count)
    for ($i = 0; $i -lt $n; $i++) {
        $x = [long]0
        $y = [long]0
        if ($i -lt $pa.Count) { [void][long]::TryParse($pa[$i], [ref]$x) }
        if ($i -lt $pb.Count) { [void][long]::TryParse($pb[$i], [ref]$y) }
        if ($x -gt $y) { return 1 }
        if ($x -lt $y) { return -1 }
    }
    return 0
}

# Extension name: the manifest's, or the translated text when it is a __MSG_key__ placeholder.
function Resolve-ExtName($Manifest, [string]$VerDir) {
    $name = Get-JKey $Manifest 'name'
    if (-not ($name -is [string])) { return '' }
    if ($name -notmatch '^__MSG_(.+)__$') { return $name }
    $key = $Matches[1].ToLower()
    $locs = @()
    $dl = Get-JKey $Manifest 'default_locale'
    if ($dl -is [string] -and $dl -ne '') { $locs += $dl }
    $locs += 'en'
    $locs += 'en_US'
    foreach ($loc in $locs) {
        if ($loc -match '[\\/:]|\.\.') { continue }
        $msgs = Read-JsonFile ([IO.Path]::Combine($VerDir, '_locales\' + $loc + '\messages.json'))
        if (-not ($msgs -is [System.Collections.IDictionary])) { continue }
        foreach ($mk in @($msgs.Keys)) {
            if (([string]$mk).ToLower() -ne $key) { continue }
            $m = Get-JKey (Get-JKey $msgs ([string]$mk)) 'message'
            if ($m -is [string] -and $m.Trim() -ne '') { return $m }
        }
    }
    return $name
}

# File of the icon to show (size 32, else 48, else the nearest at least 16), or $null.
function Get-ManifestIconPath($Manifest, [string]$VerDir) {
    $icons = Get-JKey $Manifest 'icons'
    if (-not ($icons -is [System.Collections.IDictionary])) { return $null }
    $pairs = @()
    foreach ($k in @($icons.Keys)) {
        $rel = $icons[$k]
        if ($rel -is [string] -and ([string]$k) -match '^\d{1,5}$') { $pairs += @{ size = [int]([string]$k); rel = $rel } }
    }
    $order = @()
    foreach ($want in @(32, 48)) { foreach ($p in $pairs) { if ($p.size -eq $want) { $order += $p } } }
    foreach ($p in @($pairs | Where-Object { $_.size -ge 16 -and $_.size -ne 32 -and $_.size -ne 48 } | Sort-Object { $_.size })) { $order += $p }
    foreach ($p in @($pairs | Where-Object { $_.size -lt 16 } | Sort-Object { $_.size } -Descending)) { $order += $p }
    foreach ($p in $order) {
        $rel = [string]$p.rel
        if ($rel -match '(^|[\\/])\.\.([\\/]|$)' -or $rel.Contains(':')) { continue }
        $full = [IO.Path]::Combine($VerDir, $rel.TrimStart('/', '\').Replace('/', '\'))
        if ([IO.File]::Exists($full)) { return $full }
    }
    return $null
}

# 32x32 PNG data URI of an image file (anything System.Drawing can decode), or $null. Never throws.
function Get-ImageFileIconUri([string]$Path) {
    $ms = $null; $src = $null; $bmp = $null; $g = $null; $out = $null
    try {
        if ((New-Object System.IO.FileInfo($Path)).Length -gt 3145728) { return $null }
        $ms = New-Object System.IO.MemoryStream(, [IO.File]::ReadAllBytes($Path))
        $src = [System.Drawing.Image]::FromStream($ms)
        $bmp = New-Object System.Drawing.Bitmap(32, 32)
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
        $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $g.DrawImage($src, 0, 0, 32, 32)
        $out = New-Object System.IO.MemoryStream
        $bmp.Save($out, [System.Drawing.Imaging.ImageFormat]::Png)
        $uri = 'data:image/png;base64,' + [Convert]::ToBase64String($out.ToArray())
        if ($uri.Length -ge 20000) { return $null }
        return $uri
    } catch {
        return $null
    } finally {
        if ($out) { $out.Dispose() }
        if ($g) { $g.Dispose() }
        if ($bmp) { $bmp.Dispose() }
        if ($src) { $src.Dispose() }
        if ($ms) { $ms.Dispose() }
    }
}

# 'true' / 'false' / $null from the profile's extensions.settings entries for one extension.
function Get-ExtEnabled($SettingsList, [string]$Id) {
    $found = $false
    $off = $false
    foreach ($st in $SettingsList) {
        $e = Get-JKey $st $Id
        if (-not ($e -is [System.Collections.IDictionary])) { continue }
        $found = $true
        $state = Get-JKey $e 'state'
        if ($null -ne $state -and "$state" -eq '0') { $off = $true }
        $dr = Get-JKey $e 'disable_reasons'
        if ($dr -is [System.Collections.IList]) { if ($dr.Count -gt 0) { $off = $true } }
        elseif ($null -ne $dr -and $dr -isnot [string] -and $dr -isnot [bool]) {
            try { if ([double]$dr -ne 0) { $off = $true } } catch {}
        }
    }
    if (-not $found) { return $null }
    return (-not $off)
}

function Get-ExtOverrides($Manifest) {
    $o = @()
    $cso = Get-JKey $Manifest 'chrome_settings_overrides'
    if ($cso -is [System.Collections.IDictionary]) {
        if ((Get-JKey $cso 'search_provider') -is [System.Collections.IDictionary]) { $o += 'search' }
        $hp = Get-JKey $cso 'homepage'
        if ($hp -is [string] -and $hp.Trim() -ne '') { $o += 'homepage' }
        $sp = Get-JKey $cso 'startup_pages'
        if ($sp -is [System.Collections.IList] -and $sp.Count -gt 0) { $o += 'startup' }
    }
    $cuo = Get-JKey $Manifest 'chrome_url_overrides'
    if ($cuo -is [System.Collections.IDictionary]) {
        $nt = Get-JKey $cuo 'newtab'
        if ($null -ne $nt -and "$nt" -ne '') { $o += 'newtab' }
    }
    return ,$o
}

# One Chromium "User Data" folder: every profile's extensions plus its notification and search settings.
function Read-ChromiumData([string]$Browser, [string]$UserName, [string]$DataRoot, $ExtList, $ProfList) {
    $profDirs = @()
    foreach ($d in @([IO.Directory]::GetDirectories($DataRoot))) {
        $leaf = [IO.Path]::GetFileName($d)
        if ($leaf -match '^(Default|Profile \d+)$') { $profDirs += $d }
    }
    $profDirs = @($profDirs | Sort-Object { $l = [IO.Path]::GetFileName($_); if ($l -eq 'Default') { 0 } else { [int]($l -replace '\D', '') } })
    foreach ($pd in $profDirs) {
        $profName = [IO.Path]::GetFileName($pd)
        $prefs = Read-JsonFile ([IO.Path]::Combine($pd, 'Preferences')) 33554432
        $sprefs = Read-JsonFile ([IO.Path]::Combine($pd, 'Secure Preferences')) 33554432
        if ($prefs -is [System.Collections.IDictionary]) {
            $hosts = New-Object System.Collections.ArrayList
            $ex = Get-JPath $prefs @('profile', 'content_settings', 'exceptions', 'notifications')
            if ($ex -is [System.Collections.IDictionary]) {
                foreach ($nk in @($ex.Keys)) {
                    if ($hosts.Count -ge 50) { break }
                    $e = $ex[$nk]
                    if (-not ($e -is [System.Collections.IDictionary])) { continue }
                    $setting = Get-JKey $e 'setting'
                    if ($null -eq $setting -or "$setting" -ne '1') { continue }
                    $h = Get-NotifHost ([string]$nk)
                    if ($h -and -not $hosts.Contains($h)) { [void]$hosts.Add($h) }
                }
            }
            $td = Get-JPath $prefs @('default_search_provider_data', 'template_url_data')
            $sn = Get-JKey $td 'short_name'
            $searchName = $null
            if ($sn -is [string] -and (Format-CleanText $sn) -ne '') { $searchName = Format-CleanText $sn }
            $searchHost = $null
            $su = Get-JKey $td 'url'
            if ($su -is [string]) { $searchHost = Get-UrlHost $su }
            [void]$ProfList.Add(@{ browser = $Browser; user = $UserName; profile = $profName; notifications = @($hosts); search = $searchName; searchHost = $searchHost })
        }
        $settingsList = @((Get-JPath $sprefs @('extensions', 'settings')), (Get-JPath $prefs @('extensions', 'settings')))
        $extRoot = [IO.Path]::Combine($pd, 'Extensions')
        if (-not [IO.Directory]::Exists($extRoot)) { continue }
        $perProfile = 0
        $idDirs = @([IO.Directory]::GetDirectories($extRoot))
        [Array]::Sort($idDirs, [StringComparer]::Ordinal)
        foreach ($idDir in $idDirs) {
            if ($perProfile -ge 60 -or $script:extTotal -ge 200) { break }
            try {
                $id = [IO.Path]::GetFileName($idDir)
                if ($id -cnotmatch '^[a-z]{32}$') { continue }
                $verDir = $null
                $verName = $null
                foreach ($vd in @([IO.Directory]::GetDirectories($idDir))) {
                    $vn = [IO.Path]::GetFileName($vd)
                    if (-not [IO.File]::Exists([IO.Path]::Combine($vd, 'manifest.json'))) { continue }
                    if ($null -eq $verName -or (Compare-VerName $vn $verName) -gt 0) { $verName = $vn; $verDir = $vd }
                }
                if (-not $verDir) { continue }
                $manifest = Read-JsonFile ([IO.Path]::Combine($verDir, 'manifest.json'))
                if (-not ($manifest -is [System.Collections.IDictionary])) { continue }
                $name = ''
                try { $name = Format-CleanText (Resolve-ExtName $manifest $verDir) } catch {}
                if ($name -eq '') { $name = $id }
                $ver = Get-JKey $manifest 'version'
                if ($ver -is [string] -and $ver.Trim() -ne '') { $ver = Format-CleanText $ver } else { $ver = Format-CleanText $verName }
                $icon = $null
                if ($script:extIconsOk) {
                    try {
                        $ip = Get-ManifestIconPath $manifest $verDir
                        if ($ip) { $icon = Get-ImageFileIconUri $ip }
                    } catch { $icon = $null }
                }
                [void]$ExtList.Add(@{
                    browser = $Browser; user = $UserName; profile = $profName; id = $id; name = $name; version = $ver
                    enabled = (Get-ExtEnabled $settingsList $id); overrides = (Get-ExtOverrides $manifest); icon = $icon
                })
                $perProfile++
                $script:extTotal++
            } catch {}
        }
    }
}

# Firefox: extensions installed into the profile (not built-in or system ones).
function Read-FirefoxData([string]$UserName, [string]$ProfilesRoot, $ExtList) {
    foreach ($pd in @([IO.Directory]::GetDirectories($ProfilesRoot))) {
        $data = Read-JsonFile ([IO.Path]::Combine($pd, 'extensions.json')) 16777216
        $addons = Get-JKey $data 'addons'
        if (-not ($addons -is [System.Collections.IList])) { continue }
        $perProfile = 0
        foreach ($a in $addons) {
            if ($perProfile -ge 60 -or $script:extTotal -ge 200) { break }
            try {
                if (-not ($a -is [System.Collections.IDictionary])) { continue }
                if ("$(Get-JKey $a 'type')" -ne 'extension' -or "$(Get-JKey $a 'location')" -ne 'app-profile') { continue }
                $name = Format-CleanText (Get-JKey (Get-JKey $a 'defaultLocale') 'name')
                $id = Format-CleanText (Get-JKey $a 'id')
                if ($id -eq '') { continue }
                if ($name -eq '') { $name = $id }
                $act = Get-JKey $a 'active'
                $en = $null
                if ($act -is [bool]) { $en = $act }
                [void]$ExtList.Add(@{
                    browser = 'Mozilla Firefox'; user = $UserName; profile = [IO.Path]::GetFileName($pd); id = $id; name = $name
                    version = (Format-CleanText (Get-JKey $a 'version')); enabled = $en; overrides = @(); icon = $null
                })
                $perProfile++
                $script:extTotal++
            } catch {}
        }
    }
}

# Folders of the accounts to look at: -ProfilesDir (tests), else every user profile on this PC.
function Get-CheckupUserDirs {
    $list = New-Object System.Collections.ArrayList
    $skip = @('public', 'default', 'default user', 'all users', 'defaultuser0')
    if ($ProfilesDir) {
        try { foreach ($d in [IO.Directory]::GetDirectories($ProfilesDir)) { [void]$list.Add($d) } } catch {}
        return $list
    }
    $seen = @{}
    try {
        foreach ($k in @(Get-ChildItem -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList' -ErrorAction Stop)) {
            if ($k.PSChildName -notmatch '^S-1-(5-21|12-1)-[\d-]+$') { continue }
            $pp = [Environment]::ExpandEnvironmentVariables("$(Get-RegValue $k.PSPath 'ProfileImagePath')")
            if ($pp -and [IO.Directory]::Exists($pp) -and $skip -notcontains ([IO.Path]::GetFileName($pp)).ToLower() -and -not $seen.ContainsKey($pp.ToLower())) {
                $seen[$pp.ToLower()] = $true
                [void]$list.Add($pp)
            }
        }
    } catch {}
    if ($list.Count -eq 0) {
        try {
            $users = [IO.Path]::Combine([IO.Path]::GetPathRoot($env:SystemRoot), 'Users')
            foreach ($d in [IO.Directory]::GetDirectories($users)) {
                if ($skip -notcontains ([IO.Path]::GetFileName($d)).ToLower()) { [void]$list.Add($d) }
            }
        } catch {}
    }
    return $list
}

Invoke-Section 'Browser extensions' {
    if (-not (Initialize-JsonParser)) { Add-Err 'Browser extensions' 'JSON reader not available'; return }
    $script:extIconsOk = $false
    try { [void][Reflection.Assembly]::LoadWithPartialName('System.Drawing'); $script:extIconsOk = $true } catch {}
    $script:extTotal = 0
    $extList = New-Object System.Collections.ArrayList
    $profList = New-Object System.Collections.ArrayList
    $chromium = @(
        @{ name = 'Google Chrome'; rel = 'AppData\Local\Google\Chrome\User Data' },
        @{ name = 'Microsoft Edge'; rel = 'AppData\Local\Microsoft\Edge\User Data' },
        @{ name = 'Brave'; rel = 'AppData\Local\BraveSoftware\Brave-Browser\User Data' }
    )
    foreach ($ud in @(Get-CheckupUserDirs)) {
        $userName = [IO.Path]::GetFileName($ud)
        foreach ($b in $chromium) {
            try {
                $root = [IO.Path]::Combine($ud, $b.rel)
                if ([IO.Directory]::Exists($root)) { Read-ChromiumData $b.name $userName $root $extList $profList }
            } catch {}
        }
        try {
            $ff = [IO.Path]::Combine($ud, 'AppData\Roaming\Mozilla\Firefox\Profiles')
            if ([IO.Directory]::Exists($ff)) { Read-FirefoxData $userName $ff $extList }
        } catch {}
    }
    $software.extensions = @($extList)
    $software.browserProfiles = @($profList)
}

# Programs with newer versions, from winget (Windows 10 and 11). winget only lists them here:
# nothing is installed or changed, though it refreshes its own catalog. Only the "winget" source
# is used, so no Microsoft Store terms are needed, and none are accepted for the owner.
function Find-Winget {
    # This check runs as administrator. winget's usual shortcut, in the person's own
    # AppData\Local\Microsoft\WindowsApps, and anything else on Path can be replaced by any program
    # they run, so as administrator only the App Installer's own folder under Program Files is used
    # (only administrators can change it), and only a winget.exe signed by Microsoft.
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
        if ($all -and -not $IsAdmin) { continue }
        try {
            if ($all) { $pk = @(Get-AppxPackage -AllUsers -Name 'Microsoft.DesktopAppInstaller' -ErrorAction Stop) }
            else { $pk = @(Get-AppxPackage -Name 'Microsoft.DesktopAppInstaller' -ErrorAction Stop) }
            $pk = @($pk | Where-Object { $_.PackageFamilyName -eq 'Microsoft.DesktopAppInstaller_8wekyb3d8bbwe' -and "$($_.InstallLocation)" -ne '' } |
                Sort-Object @{ Expression = { try { [version]"$($_.Version)" } catch { [version]'0.0' } } } -Descending)
            foreach ($p in $pk) {
                $exe = [IO.Path]::GetFullPath([IO.Path]::Combine([string]$p.InstallLocation, 'winget.exe'))
                if ($exe.StartsWith($apps, [StringComparison]::OrdinalIgnoreCase) -and (& $signed $exe)) { return $exe }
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
    if ($IsAdmin) { return $null }
    # Not administrator: the person's own winget, which runs with their own rights only.
    try {
        $c = @(Get-Command 'winget.exe' -CommandType Application -ErrorAction Stop)
        if ($c.Count -gt 0 -and $c[0].Definition) { return $c[0].Definition }
    } catch {}
    $p = [IO.Path]::Combine("$env:LOCALAPPDATA", 'Microsoft\WindowsApps\winget.exe')
    if ("$env:LOCALAPPDATA" -ne '' -and [IO.File]::Exists($p)) { return $p }
    return $null
}

# The rows of winget's table(s): Name, Id, Version, Available (and Source, when all sources are
# listed). Read from the right, because names have spaces and ids, versions never do.
function Read-WingetTable([string]$Text) {
    $list = New-Object System.Collections.ArrayList
    # Older winget versions cut long names, ids and versions short with an ellipsis; those
    # rows are kept.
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

function Invoke-WingetUpgrade([string]$Exe) {
    $r = @{ tool = 'winget'; checked = $false; reason = 'failed'; detail = $null; list = @() }
    $p = $null
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $Exe
        $psi.Arguments = 'upgrade --source winget --disable-interactivity'
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.RedirectStandardInput = $true
        $psi.CreateNoWindow = $true
        $psi.StandardOutputEncoding = [Text.Encoding]::UTF8
        $psi.StandardErrorEncoding = [Text.Encoding]::UTF8
        $p = [System.Diagnostics.Process]::Start($psi)
        $p.StandardInput.Close()
        $outTask = $p.StandardOutput.ReadToEndAsync()
        $errTask = $p.StandardError.ReadToEndAsync()
        if (-not $p.WaitForExit(90000)) {
            try { $p.Kill() } catch {}
            $r.reason = 'timeout'
            return $r
        }
        $text = "$($outTask.Result)"
        if ($text.Length -gt 1048576) { $text = $text.Substring(0, 1048576) }
        $code = $p.ExitCode
        # 0x8A150014: no installed package matched; 0x8A15002B: no applicable upgrade.
        if ($text -match '(?m)^-{10,}\s*$' -or $code -eq 0 -or $code -eq -1978335212 -or $code -eq -1978335189) {
            $r.checked = $true
            $r.reason = $null
            $rows = Read-WingetTable $text
            $r.list = @($rows)
        } else {
            $msg = @(("$text`n$($errTask.Result)" -split "`n") | ForEach-Object { $_.Trim() } | Where-Object { $_ -match '[A-Za-z]' })
            if ($msg.Count -gt 0) { $r.detail = Format-CleanText $msg[0] }
        }
    } catch {
        $r.detail = Format-CleanText $_.Exception.Message
    } finally {
        if ($p) { try { $p.Dispose() } catch {} }
    }
    return $r
}

Invoke-Section 'Program updates' {
    if ($AppUpdatesFile) {
        $rows = Read-WingetTable ([IO.File]::ReadAllText($AppUpdatesFile))
        $software.appUpdates = @{ tool = 'winget'; checked = $true; reason = $null; detail = $null; list = @($rows) }
        return
    }
    $wg = Find-Winget
    if (-not $wg) { return }
    if ($SkipUpdateScan) { $software.appUpdates = @{ tool = 'winget'; checked = $false; reason = 'skipped'; detail = $null; list = @() }; return }
    Write-Host '  - Asking winget which programs have newer versions'
    $software.appUpdates = Invoke-WingetUpgrade $wg
}

Invoke-Section 'Network settings' {
    $px = $null
    try { $px = Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction Stop } catch {}
    if ($px) {
        $en = ($px.ProxyEnable -eq 1)
        $network.proxy.enabled = $en
        $srv = "$($px.ProxyServer)".Trim()
        if ($en -and $srv -ne '') { $network.proxy.server = Format-CleanText $srv }
        $pac = "$($px.AutoConfigURL)".Trim()
        if ($pac -ne '') { $network.proxy.autoConfigUrl = Format-CleanText $pac }
    }
    $hostsFile = [IO.Path]::Combine($env:SystemRoot, 'System32\drivers\etc\hosts')
    $loopIps = @('127.0.0.1', '::1', '255.255.255.255', 'fe80::1%lo0')
    $loopNames = @('localhost', 'localhost.localdomain', 'broadcasthost', 'ip6-localhost', 'ip6-loopback', 'local')
    if ([IO.File]::Exists($hostsFile) -and (New-Object IO.FileInfo($hostsFile)).Length -le 33554432) {
        $entries = @()
        $total = 0
        foreach ($line in [IO.File]::ReadAllLines($hostsFile)) {
            $t = $line
            $hash = $t.IndexOf('#')
            if ($hash -ge 0) { $t = $t.Substring(0, $hash) }
            $parts = @($t.Trim() -split '\s+' | Where-Object { $_ -ne '' })
            if ($parts.Count -lt 2) { continue }
            for ($i = 1; $i -lt $parts.Count; $i++) {
                if ($loopIps -contains $parts[0].ToLower() -and $loopNames -contains $parts[$i].ToLower()) { continue }
                $total++
                if ($entries.Count -lt 50) { $entries += @{ ip = (Format-CleanText $parts[0]); host = (Format-CleanText $parts[$i]) } }
            }
        }
        $network.hosts.total = $total
        $network.hosts.entries = @($entries)
    }
}

function Add-Unique($List, [string]$Value, [int]$Max) {
    $v = (Format-CleanText $Value)
    if ($v -ne '' -and $List.Count -lt $Max -and -not $List.Contains($v)) { [void]$List.Add($v) }
}

function Get-NetshValue([string]$Text, [string]$Label) {
    $m = [regex]::Match($Text, '(?m)^\s*' + $Label + '\s*:\s*(.*?)\s*$')
    if ($m.Success) { return $m.Groups[1].Value }
    return ''
}

Invoke-Section 'Network connection' {
    $cfgs = @()
    try { $cfgs = @(Get-Wmi 'Win32_NetworkAdapterConfiguration' 'root\cimv2' 'IPEnabled=True') } catch {}
    # The connection carrying the default route.
    try {
        $gw = @($cfgs | Where-Object { @($_.DefaultIPGateway).Count -gt 0 -and "$(@($_.DefaultIPGateway)[0])" -ne '' } | Sort-Object { if ($null -ne $_.IPConnectionMetric) { [int]$_.IPConnectionMetric } else { 9999 } })
        if ($gw.Count -gt 0) {
            $nic = $null
            try { $nic = @(Get-Wmi 'Win32_NetworkAdapter' 'root\cimv2' ("DeviceID='" + $gw[0].Index + "'"))[0] } catch {}
            $conn = ''
            $desc = "$($gw[0].Description)"
            if ($nic) { $conn = "$($nic.NetConnectionID)".Trim(); $desc = "$($nic.Name) $($nic.AdapterType)" }
            if (("$conn $desc") -match 'Wi-?Fi|Wireless|WLAN|802\.11') { $network.active = 'Wi-Fi' }
            elseif ($conn -match '^Ethernet( \d+)?$') { $network.active = 'Ethernet' }
            elseif ($conn -ne '') { $network.active = (Format-CleanText $conn) }
            elseif ($desc.Trim() -ne '') { $network.active = (Format-CleanText $desc) }
        }
    } catch {}
    # DNS servers in use, and those typed in by hand (not handed out by the router).
    try {
        $servers = New-Object System.Collections.ArrayList
        foreach ($c in $cfgs) { foreach ($s in @($c.DNSServerSearchOrder)) { Add-Unique $servers "$s" 20 } }
        $manual = New-Object System.Collections.ArrayList
        foreach ($base in @('HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces', 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters\Interfaces')) {
            foreach ($k in @(Get-ChildItem -Path $base -ErrorAction SilentlyContinue)) {
                $ns = "$(Get-RegValue $k.PSPath 'NameServer')"
                foreach ($s in @($ns -split '[,\s;]+')) { Add-Unique $manual $s 20 }
            }
        }
        $network.dns.servers = @($servers)
        $network.dns.manual = @($manual)
    } catch {}
    # Wi-Fi details from netsh (read-only). Windows 11 24H2 can refuse without location permission.
    if ($network.active -eq 'Wi-Fi') {
        try {
            $txt = ''
            if (Get-Command netsh -ErrorAction SilentlyContinue) { $txt = (& netsh wlan show interfaces 2>&1 | Out-String) }
            if ($txt -match 'location' -and $txt -match 'permission') {
                $network.wifiBlocked = 'location'
            } elseif ($txt -match '(?m)^\s*SSID\s*:') {
                $ssid = Format-CleanText (Get-NetshValue $txt 'SSID')
                $ch = Format-CleanText (Get-NetshValue $txt 'Channel')
                $band = Format-CleanText (Get-NetshValue $txt 'Band')
                if ($band -eq '' -and $ch -match '^\d+$') { if ([int]$ch -le 14) { $band = '2.4 GHz' } else { $band = '5 GHz' } }
                $sig = $null
                if ((Get-NetshValue $txt 'Signal') -match '^(\d+)') { $sig = [int]$Matches[1] }
                $rate = $null
                $rv = Get-NetshValue $txt 'Receive rate \(Mbps\)'
                if ($rv -match '^[\d.]+$') { $rate = [double]::Parse($rv, [Globalization.CultureInfo]::InvariantCulture) }
                $w = @{ ssid = $ssid; security = (Format-CleanText (Get-NetshValue $txt 'Authentication')); cipher = (Format-CleanText (Get-NetshValue $txt 'Cipher'))
                        signal = $sig; rssi = $null; noise = $null; channel = $ch; band = $band; phy = (Format-CleanText (Get-NetshValue $txt 'Radio type')); rateMbps = $rate }
                foreach ($wk in @($w.Keys)) { if ($w[$wk] -is [string] -and $w[$wk] -eq '') { $w[$wk] = $null } }
                $network.wifi = $w
            }
        } catch {}
    }
    # Folders this PC shares with others (not the built-in admin shares).
    try {
        $sh = @()
        foreach ($s in @(Get-Wmi 'Win32_Share')) {
            if ($sh.Count -ge 30) { break }
            if ($s.Type -eq 0 -and "$($s.Name)" -notmatch '\$$') { $sh += @{ name = (Format-CleanText $s.Name); path = (Format-CleanText $s.Path) } }
        }
        $network.shares = @($sh)
    } catch {}
}

# ----------------------------------------------------------------- backup --

Invoke-Section 'Backup' {
    $oneDrive = $false
    $folderBackup = $false
    foreach ($h in @(Get-UserHives)) {
        $acct = $h + '\Software\Microsoft\OneDrive\Accounts'
        if (Test-Path -Path $acct -ErrorAction SilentlyContinue) {
            foreach ($a in @(Get-ChildItem -Path $acct -ErrorAction SilentlyContinue)) {
                if ((Get-ItemProperty -Path $a.PSPath -ErrorAction SilentlyContinue).UserFolder) { $oneDrive = $true }
            }
        }
        $usf = Get-ItemProperty -Path ($h + '\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders') -ErrorAction SilentlyContinue
        if ($usf -and ("$($usf.Personal)" -match 'OneDrive' -or "$($usf.Desktop)" -match 'OneDrive' -or "$($usf.'My Pictures')" -match 'OneDrive')) { $folderBackup = $true }
    }
    $backup.oneDriveSignedIn = $oneDrive
    $backup.oneDriveFolderBackup = $folderBackup
    $fh = $false
    try {
        foreach ($pr in @(Get-Wmi 'Win32_UserProfile')) {
            if ($pr.Special -or -not $pr.LocalPath) { continue }
            if (Test-Path -LiteralPath (Join-Path "$($pr.LocalPath)" 'AppData\Local\Microsoft\Windows\FileHistory\Configuration\Config1.xml') -ErrorAction SilentlyContinue) { $fh = $true }
        }
    } catch {}
    $backup.fileHistoryConfigured = $fh
    if ($IsAdmin -and (Get-Command Get-ComputerRestorePoint -ErrorAction SilentlyContinue)) {
        try {
            $rps = @(Get-ComputerRestorePoint -ErrorAction Stop)
            $latest = $null
            foreach ($rp in $rps) { $d = ConvertTo-IsoDate $rp.CreationTime; if ($d -and (-not $latest -or $d -gt $latest)) { $latest = $d } }
            $backup.restorePoints = @{ count = $rps.Count; latest = $latest }
        } catch {}
    }
}

Invoke-Section 'Windows 11 readiness' {
    $base = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\TargetVersionUpgradeExperienceIndicators'
    $ind = @()
    if (Test-Path -Path $base -ErrorAction SilentlyContinue) {
        foreach ($k in @(Get-ChildItem -Path $base -ErrorAction SilentlyContinue)) {
            $p = Get-ItemProperty -Path $k.PSPath -ErrorAction SilentlyContinue
            if ($p -and ($p.UpgEx -or $p.RedReason)) { $ind += @{ key = $k.PSChildName; upgEx = "$($p.UpgEx)"; redReason = "$($p.RedReason)" } }
        }
    }
    $win11.indicators = $ind
}

# ----------------------------------------------------------------- output --

$result = @{
    schema = 'checkup/1'
    collector = @{ name = 'Assess-Windows.ps1'; version = $CollectorVersion; psVersion = "$($PSVersionTable.PSVersion)" }
    phase = $Phase
    platform = 'windows'
    collectedAt = $NowIso
    elevated = $IsAdmin
    device = $device
    os = $osInfo
    storage = $storage
    battery = $battery
    updates = $updates
    security = $security
    accounts = $accounts
    software = $software
    network = $network
    backup = $backup
    win11 = $win11
    visit = @{ owner = $(if ($Owner) { $Owner } else { $null }); nickname = $(if ($Nickname) { $Nickname } else { $null }); notes = @($Notes | Where-Object { "$_".Trim() }) }
    errors = @($script:Errors)
}

Send-Ui @{ t = 'step'; name = 'Saving' }
# The QAC app: one scan saved as the file it asked for (written whole, then moved into place).
if ($ScanFile) {
    $tmp = $ScanFile + '.tmp'
    try {
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($ScanFile))
        [IO.File]::WriteAllText($tmp, (ConvertTo-CheckupJson $result), $Utf8)
        if ([IO.File]::Exists($ScanFile)) { [IO.File]::Delete($ScanFile) }
        [IO.File]::Move($tmp, $ScanFile)
    } catch {
        try { if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) } } catch {}
        Send-Ui @{ t = 'fatal'; message = ('It could not be written to ' + $ScanFile + ' (' + $_.Exception.Message + ').') }
        exit 1
    }
    Send-Ui @{ t = 'done'; phase = $Phase; file = $ScanFile }
    exit 0
}
# A new BEFORE starts a new visit folder; AFTER goes into the latest one.
if ($Phase -eq 'pre' -or -not $Visit) {
    $Visit = [IO.Path]::Combine($Case, $NowStamp)
    $n = 2
    while ([IO.Directory]::Exists($Visit)) { $Visit = [IO.Path]::Combine($Case, ('{0} ({1})' -f $NowStamp, $n)); $n++ }
}
$name = 'before'
if ($Phase -eq 'post') { $name = 'after' }
$file = [IO.Path]::Combine($Visit, $name + '.json')
try {
    [void][IO.Directory]::CreateDirectory($Visit)
    if ([IO.File]::Exists($file)) {
        $rp = [IO.Path]::Combine($Visit, ('{0} (replaced {1}).json' -f $name, $NowStamp))
        $rn = 2
        while ([IO.File]::Exists($rp)) { $rp = [IO.Path]::Combine($Visit, ('{0} (replaced {1} {2}).json' -f $name, $NowStamp, $rn)); $rn++ }
        try { [IO.File]::Move($file, $rp) } catch {
            Send-Ui @{ t = 'fatal'; message = ('The earlier ' + $name.ToUpper() + ' scan could not be kept (' + $_.Exception.Message + '). Close any program that has it open, then try again.') }
            Write-Host ('  Could not keep the earlier scan (' + $_.Exception.Message + '). Close any program that has it open, then run this again.') -ForegroundColor Red
            if ($script:SimpleCheckup) { [void](Show-Box 'The check-up could not be saved. Check that the USB stick is not locked or full, then try again.') }
            exit 1
        }
    }
    [IO.File]::WriteAllText($file, (ConvertTo-CheckupJson $result), $Utf8)
} catch {
    Send-Ui @{ t = 'fatal'; message = ('It could not be written to ' + $file + ' (' + $_.Exception.Message + ').') }
    Write-Host ('  Could not save the file: ' + $_.Exception.Message) -ForegroundColor Red
    if ($script:SimpleCheckup) { [void](Show-Box 'The check-up could not be saved. Check that the USB stick is not locked or full, then try again.') }
    exit 1
}
try { [IO.File]::WriteAllText([IO.Path]::Combine($Case, 'owner.txt'), ("owner={0}`nnickname={1}`n" -f $Owner, $Nickname), $Utf8) } catch {}

# Keep (BEFORE) or clean up (AFTER) the copy on this PC.
$BackedUp = $false
if ($Phase -eq 'pre') {
    try {
        [void][IO.Directory]::CreateDirectory($BackupDir)
        [IO.File]::Copy($file, $BackupFile, $true)
        [IO.File]::WriteAllText($BackupVisitFile, [IO.Path]::GetFileName($Visit), $Utf8)
        $BackedUp = $true
    } catch {}
} elseif ($OnStick -and [IO.File]::Exists([IO.Path]::Combine($Visit, 'before.json'))) {
    try {
        if ([IO.File]::Exists($BackupFile)) { [IO.File]::Delete($BackupFile) }
        if ([IO.File]::Exists($BackupVisitFile)) { [IO.File]::Delete($BackupVisitFile) }
        if ([IO.Directory]::Exists($BackupDir) -and @([IO.Directory]::GetFileSystemEntries($BackupDir)).Count -eq 0) { [IO.Directory]::Delete($BackupDir) }
    } catch {}
}

# Files the report page reads: this visit's data, a summary for the list, and the list itself.
# (Write-CaseData, which writes checkup-data.js, is near the top: the update step uses it too.)
function Write-VisitFiles([string]$V) {
    $id = $V.Substring($DataDir.Length).TrimStart('\', '/').Replace('\', '/')
    $b = [IO.Path]::Combine($V, 'before.json')
    $a = [IO.Path]::Combine($V, 'after.json')
    $scans = Write-CaseData $V
    if ([IO.File]::Exists($Template)) { try { [IO.File]::Copy($Template, [IO.Path]::Combine($V, 'Open report.html'), $true) } catch {} }
    $maker = "$($device.manufacturer)" -replace ',?\s+(Inc\.?|Corporation|Corp\.?|Co\.,? ?Ltd\.?|Ltd\.?|LLC)$', ''
    $summary = @{
        id = $id; key = $Key; name = $ComputerLabel; platform = 'windows'
        owner = $(if ($Owner) { $Owner } else { $null }); nickname = $(if ($Nickname) { $Nickname } else { $null })
        model = ("$maker $($device.model)").Trim(); os = ("$($osInfo.name) $($osInfo.displayVersion)").Trim()
        before = (Get-TopString $b 'collectedAt'); after = (Get-TopString $a 'collectedAt'); scans = $scans
    }
    [IO.File]::WriteAllText([IO.Path]::Combine($V, 'summary.json'), (ConvertTo-JsSafe (ConvertTo-CheckupJson $summary)) + "`n", $Utf8)
}
function Write-Index {
    $parts = @()
    foreach ($c in [IO.Directory]::GetDirectories($DataDir)) {
        foreach ($v in [IO.Directory]::GetDirectories($c)) {
            $sf = [IO.Path]::Combine($v, 'summary.json')
            if ([IO.File]::Exists($sf)) { $parts += ([IO.File]::ReadAllText($sf)).Trim() }
        }
    }
    [IO.File]::WriteAllText([IO.Path]::Combine($DataDir, 'index.js'), ('window.CHECKUP_INDEX = [' + ($parts -join ",`n") + "];`n"), $Utf8)
}
try {
    Write-VisitFiles $Visit
    if ($Restored -and $Restored -ne $Visit) { Write-VisitFiles $Restored }
    Write-Index
} catch {
    Write-Host ('  Could not update the list of check-ups: ' + $_.Exception.Message) -ForegroundColor Yellow
    Send-Ui @{ t = 'warn'; message = ('The check-up was saved, but the list of check-ups on the stick could not be updated (' + $_.Exception.Message + '). Open the report from the check-up''s own folder.') }
}

# ---------------------------------------------------------------- summary --

# A short look at what was found, in plain words (the report has the rest). Tone: good, warn
# or '' (just a fact).
$script:Quick = @()
function Add-Quick([string]$Label, [string]$Value, [string]$Tone = '') { $script:Quick += @{ label = $Label; value = $Value; tone = $Tone } }
$winName = ('{0} {1}' -f $osInfo.name, $osInfo.displayVersion).Trim()
if ($winName) { Add-Quick 'Windows' $winName }
if ($updates.scanned) {
    $n = @($updates.pending).Count
    if ($n -eq 0) { Add-Quick 'Waiting updates' 'None' 'good' } elseif ($n -eq 1) { Add-Quick 'Waiting updates' '1 update' 'warn' } else { Add-Quick 'Waiting updates' ("$n updates") 'warn' }
} elseif ($SkipUpdateScan) { Add-Quick 'Waiting updates' 'Not checked' }
else { Add-Quick 'Waiting updates' ('Not checked: ' + $updates.scanError) }
if ($updates.lastInstalled) {
    $lu = $updates.lastInstalled.Substring(0, 10)
    try { $lu = [DateTime]::ParseExact($updates.lastInstalled, 'yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture).ToString('MMMM d, yyyy', [Globalization.CultureInfo]::GetCultureInfo('en-US')) } catch {}
    Add-Quick 'Last update installed' $lu
}
$avs = @($security.antivirus)
if ($avs.Count -gt 0) {
    $avText = @($avs | ForEach-Object { $st = 'off'; if ($_.enabled) { $st = 'on' }; '{0} ({1})' -f $_.name, $st }) -join ', '
    $avTone = 'warn'; if (@($avs | Where-Object { $_.enabled }).Count -gt 0) { $avTone = 'good' }
    Add-Quick 'Antivirus' $avText $avTone
}
if ($null -ne $security.firewall.enabled) { if ($security.firewall.enabled) { Add-Quick 'Firewall' 'On' 'good' } else { Add-Quick 'Firewall' 'Off for at least one kind of network' 'warn' } }
if ($null -ne $security.encryption.enabled) { if ($security.encryption.enabled) { Add-Quick 'Drive encryption' 'On (BitLocker)' 'good' } else { Add-Quick 'Drive encryption' 'Off' } }
if ($storage.system.freeGB) {
    $fTone = 'good'
    if ($storage.system.sizeGB -and ($storage.system.freeGB -lt 15 -or $storage.system.freeGB -lt ($storage.system.sizeGB * 0.1))) { $fTone = 'warn' }
    Add-Quick ('Free space on ' + $env:SystemDrive) ('{0} GB free of {1} GB' -f $storage.system.freeGB, $storage.system.sizeGB) $fTone
}
$nSkip = @($script:Errors).Count
if ($nSkip -gt 0) {
    $skipText = "$nSkip"
    if (-not $IsAdmin) { $skipText += ' (they need administrator permission)' }
    Add-Quick 'Checks that could not run' $skipText
}

Write-Host ''
Write-Host '  Done. Quick look:' -ForegroundColor Cyan
foreach ($q in $script:Quick) {
    $color = 'White'
    if ($q.tone -eq 'good') { $color = 'Green' } elseif ($q.tone -eq 'warn') { $color = 'Yellow' }
    Write-Host ('  {0,-26}' -f $q.label) -NoNewline
    Write-Host $q.value -ForegroundColor $color
}
Write-Host ''
Write-Host '  Saved to:' -ForegroundColor Cyan
Write-Host ('  ' + $file)
if (-not $OnStick) {
    Write-Host ''
    Write-Host '  NOTE: the USB stick could not be written (it may be locked or full).' -ForegroundColor Yellow
    Write-Host '  Everything was saved on this PC instead, in Desktop\Check-Up Kit.' -ForegroundColor Yellow
    Write-Host '  Copy its Check-Ups folder onto the stick later.' -ForegroundColor Yellow
}
if ($BackedUp) { Write-Host '  A backup copy is kept on this PC until the AFTER check-up.' -ForegroundColor Gray }
Send-Ui @{ t = 'done'; phase = $Phase; file = $file; visit = $Visit; page = [IO.Path]::Combine($Visit, 'Open report.html'); onStick = [bool]$OnStick; backedUp = [bool]$BackedUp; quick = $script:Quick }
Write-Host ''
if ($Phase -eq 'pre') {
    Write-Host '  Next: to update programs and Windows or remove programs, run Start Check-Up again and choose' -ForegroundColor Gray
    Write-Host '  2 = UPDATE. When all your work is done, run it again and choose 3 = AFTER.' -ForegroundColor Gray
}
else {
    Write-Host '  The report compares this with the BEFORE check-up: what changed, and what is still recommended.' -ForegroundColor Gray
    Write-Host '  To see any saved check-up later, open "Check-Up Reports.html" on the stick.' -ForegroundColor Gray
}
Write-Host ''
if ($Interactive -and -not $NoOpen) {
    $q = 'Open the before-and-after report now?'
    if ($Phase -eq 'pre') { $q = 'Open the BEFORE report now, to see what needs fixing?' }
    $a = Read-Host ('  {0} [Y/n]' -f $q)
    if ("$a".Trim() -notmatch '^(n|no)$') {
        $page = [IO.Path]::Combine($Visit, 'Open report.html')
        # explorer.exe opens it in the default browser as the signed-in user, not as administrator.
        try { Start-Process -FilePath 'explorer.exe' -ArgumentList ('"' + $page + '"') } catch { Write-Host ('  Open this file to see it: ' + $page) }
    }
    Write-Host ''
}
if ($script:SimpleCheckup) {
    try { Start-Process -FilePath 'explorer.exe' -ArgumentList ('"' + [IO.Path]::Combine($Visit, 'Open report.html') + '"') } catch {}
    [void](Show-Box ('The check-up is saved, and the report opens in the web browser. If it does not, open this file: ' + [IO.Path]::Combine($Visit, 'Open report.html')))
}
