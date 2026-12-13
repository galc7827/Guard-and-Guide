<#
.SYNOPSIS
    Computer Check-Up Kit - Windows assessment (read-only).

.DESCRIPTION
    Collects facts about this PC's condition, security settings, updates and
    software. Each PC gets its own folder in Check-Ups on the USB stick (found
    again by serial number), with one subfolder per visit holding before.json
    and after.json. It changes no settings; it only saves its own files.

    Run it twice: once BEFORE you work on the PC (phase "pre") and once AFTER
    (phase "post"). Easiest: double-click "Start Check-Up (Windows).cmd" at the
    top of the stick, which asks for administrator rights so every check can run.

    Written for Windows PowerShell 2.0 and later (Windows 7 to 11).

.PARAMETER Phase
    pre = before you start work, post = after. Asked if omitted.

.PARAMETER DataDir
    Where the Check-Ups folder is. Default: Check-Ups at the top of the stick
    (falls back to Desktop\Check-Up Kit if the stick can't be written).

.PARAMETER Owner
    Owner's name. Nickname: e.g. "Pat's laptop". Notes: things you did.
    Asked when the script is started without -Phase.

.PARAMETER SkipUpdateScan
    Skip the online Windows Update scan (faster; no pending-update list).

.PARAMETER UpdateScanTimeoutSec
    Give up on the Windows Update scan after this many seconds (default 300).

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
    [string]$BackupDir = ''
)

$ErrorActionPreference = 'Continue'
$CollectorVersion = '1.3.0'
$Interactive = -not $Phase
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$script:Errors = New-Object System.Collections.ArrayList

# ---------------------------------------------------------------- helpers --

function Add-Err([string]$Where, [string]$Message) {
    [void]$script:Errors.Add(('{0}: {1}' -f $Where, $Message))
}

function Invoke-Section([string]$Name, [scriptblock]$Block) {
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
            if ($k.PSChildName -match '^S-1-5-21-[\d-]+$') { $list += ('Registry::HKEY_USERS\' + $k.PSChildName) }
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

# ------------------------------------------------------------------ setup --

$IsAdmin = $false
try {
    $IsAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
} catch {}

$KitDir = Split-Path -Parent $ScriptDir
$NowIso = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
$NowStamp = Get-Date -Format 'yyyy-MM-dd HHmm'
$Utf8 = New-Object System.Text.UTF8Encoding($false)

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
if (-not $DataDir) {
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
try { [void][IO.Directory]::CreateDirectory($DataDir) } catch {}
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
foreach ($d in [IO.Directory]::GetDirectories($DataDir)) { if ([IO.Path]::GetFileName($d).EndsWith(' - ' + $Key)) { $Case = $d } }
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
if ([IO.File]::Exists($BackupFile) -and [IO.File]::Exists($BackupVisitFile)) {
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

Write-Host ''
Write-Host '  Computer Check-Up Kit - Windows check-up' -ForegroundColor Cyan
Write-Host '  This only reads information. It does not change any settings.' -ForegroundColor Gray
Write-Host ''

if ($Phase -ne 'pre' -and $Phase -ne 'post') {
    $default = '1'
    if ($Visit) {
        $vparts = ([IO.Path]::GetFileName($Visit)).Split(' ')
        $vt = $vparts[1]
        Write-Host ("  Found this PC's BEFORE check-up from {0} at {1}:{2}." -f $vparts[0], $vt.Substring(0, 2), $vt.Substring(2, 2))
        if ($Restored) { Write-Host '  (It was missing from the stick, so it was restored from the copy kept on this PC.)' -ForegroundColor Gray }
        $default = '2'
    } else {
        Write-Host '  This PC has no earlier check-up on this stick.'
    }
    Write-Host ''
    Write-Host '  1 = BEFORE  (you have not worked on this PC yet; starts a new check-up)'
    Write-Host '  2 = AFTER   (you have finished your work)'
    $answer = Read-Host ('  Which is this? [default {0}]' -f $default)
    if ($null -eq $answer -or "$answer".Trim() -eq '') { $answer = $default }
    if ("$answer".Trim() -eq '2') { $Phase = 'post' } else { $Phase = 'pre' }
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
    Write-Host '  restore points) will be skipped. Use "Start Check-Up (Windows).cmd" for all checks.' -ForegroundColor Yellow
}
Write-Host ''
$phaseWord = 'BEFORE'
if ($Phase -eq 'post') { $phaseWord = 'AFTER' }
Write-Host ('  Collecting ({0} check-up)...' -f $phaseWord)

$device = @{}
$osInfo = @{}
$storage = @{ volumes = @(); disks = @() }
$battery = @{ present = $false }
$updates = @{ pending = @(); recent = @(); scanned = $false }
$security = @{}
$accounts = @()
$software = @{ apps = @(); browsers = @(); startup = @() }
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
    $device.ramGB = Get-Round $cs.TotalPhysicalMemory 1GB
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
        if (Test-Path -LiteralPath $tmp) {
            [xml]$x = Get-Content -LiteralPath $tmp | Out-String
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
    if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') { $reboot = $true }
    if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') { $reboot = $true }
    try { if ((New-Object -ComObject Microsoft.Update.SystemInfo).RebootRequired) { $reboot = $true } } catch {}
    $updates.rebootPending = $reboot
}

if ($SkipUpdateScan) {
    $updates.scanError = 'Skipped (-SkipUpdateScan)'
} else {
    Write-Host ('  - Checking Windows Update for waiting updates (up to {0} min)' -f [math]::Ceiling($UpdateScanTimeoutSec / 60)) -NoNewline
    try {
        $job = Start-Job -ScriptBlock {
            $session = New-Object -ComObject Microsoft.Update.Session
            $session.ClientApplicationID = 'Computer Check-Up Kit'
            $result = $session.CreateUpdateSearcher().Search('IsInstalled=0 and IsHidden=0')
            foreach ($u in $result.Updates) {
                $cats = @(); foreach ($c in $u.Categories) { $cats += $c.Name }
                $kbs = @(); foreach ($k in $u.KBArticleIDs) { $kbs += ('KB' + $k) }
                '{0}|{1}|{2}|{3}|{4}' -f ("$($u.Title)" -replace '\|', '/'), ($cats -join ', '), $u.MsrcSeverity, ($kbs -join ','), $u.Type
            }
        }
        $deadline = (Get-Date).AddSeconds($UpdateScanTimeoutSec)
        while ($job.State -eq 'Running' -and (Get-Date) -lt $deadline) { Start-Sleep -Seconds 3; Write-Host '.' -NoNewline }
        Write-Host ''
        if ($job.State -eq 'Completed') {
            $pending = @()
            foreach ($line in @(Receive-Job $job)) {
                $f = "$line".Split('|')
                if ($f.Count -lt 5) { continue }
                $pending += @{ title = $f[0]; categories = $f[1]; severity = $f[2]; kb = $f[3]; driver = ($f[4] -eq '2') }
            }
            $updates.pending = $pending
            $updates.scanned = $true
        } elseif ($job.State -eq 'Running') {
            Stop-Job $job
            $updates.scanError = 'Windows Update scan timed out'
        } else {
            $reason = $job.ChildJobs[0].JobStateInfo.Reason
            $updates.scanError = 'Windows Update scan failed: ' + "$reason"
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
    $ico = $null; $src = $null; $bmp = $null; $g = $null; $ms = $null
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
        if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { return $null }
        if ([IO.Path]::GetExtension($p).ToLower() -eq '.ico') { $ico = New-Object System.Drawing.Icon($p, 32, 32) }
        else { $ico = [System.Drawing.Icon]::ExtractAssociatedIcon($p) }
        if (-not $ico) { return $null }
        $src = $ico.ToBitmap()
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
        if (-not (Test-Path -Path $root)) { continue }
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
            if (-not (Test-Path -LiteralPath $path)) { continue }
            $vi = (Get-Item -LiteralPath $path).VersionInfo
            $ver = "$($vi.ProductVersion)".Trim()
            if (-not $ver) { $ver = "$($vi.FileVersion)".Trim() }
            $channel = $null
            if ($b.name -eq 'Mozilla Firefox') {
                $cp = Join-Path (Split-Path -Parent $path) 'defaults\pref\channel-prefs.js'
                if (Test-Path -LiteralPath $cp) {
                    $t = Get-Content -LiteralPath $cp | Out-String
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

# ----------------------------------------------------------------- backup --

Invoke-Section 'Backup' {
    $oneDrive = $false
    $folderBackup = $false
    foreach ($h in @(Get-UserHives)) {
        $acct = $h + '\Software\Microsoft\OneDrive\Accounts'
        if (Test-Path -Path $acct) {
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
            if (Test-Path -LiteralPath (Join-Path "$($pr.LocalPath)" 'AppData\Local\Microsoft\Windows\FileHistory\Configuration\Config1.xml')) { $fh = $true }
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
    if (Test-Path -Path $base) {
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
    backup = $backup
    win11 = $win11
    visit = @{ owner = $(if ($Owner) { $Owner } else { $null }); nickname = $(if ($Nickname) { $Nickname } else { $null }); notes = @($Notes | Where-Object { "$_".Trim() }) }
    errors = @($script:Errors)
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
    if ([IO.File]::Exists($file)) { try { [IO.File]::Move($file, [IO.Path]::Combine($Visit, ('{0} (replaced {1}).json' -f $name, $NowStamp))) } catch {} }
    [IO.File]::WriteAllText($file, (ConvertTo-CheckupJson $result), $Utf8)
} catch {
    Write-Host ('  Could not save the file: ' + $_.Exception.Message) -ForegroundColor Red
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
function ConvertTo-JsSafe([string]$Text) { $bs = [string][char]92; return $Text.Replace([string][char]0x2028, $bs + 'u2028').Replace([string][char]0x2029, $bs + 'u2029') }
function Get-TopString([string]$File, [string]$Name) {
    if (-not [IO.File]::Exists($File)) { return $null }
    $m = [regex]::Match([IO.File]::ReadAllText($File), '"' + $Name + '":\s*"([^"]*)"')
    if ($m.Success) { return $m.Groups[1].Value }
    return $null
}
function Write-VisitFiles([string]$V) {
    $id = $V.Substring($DataDir.Length).TrimStart('\', '/').Replace('\', '/')
    $b = [IO.Path]::Combine($V, 'before.json')
    $a = [IO.Path]::Combine($V, 'after.json')
    $bj = 'null'
    if ([IO.File]::Exists($b)) { $bj = ([IO.File]::ReadAllText($b)).Trim() }
    $aj = 'null'
    if ([IO.File]::Exists($a)) { $aj = ([IO.File]::ReadAllText($a)).Trim() }
    $js = 'window.CHECKUP_CASE = {"id":' + (Format-JsonString $id) + ',"before":' + $bj + ',"after":' + $aj + "};`n"
    [IO.File]::WriteAllText([IO.Path]::Combine($V, 'checkup-data.js'), (ConvertTo-JsSafe $js), $Utf8)
    if ([IO.File]::Exists($Template)) { try { [IO.File]::Copy($Template, [IO.Path]::Combine($V, 'Open report.html'), $true) } catch {} }
    $maker = "$($device.manufacturer)" -replace ',?\s+(Inc\.?|Corporation|Corp\.?|Co\.,? ?Ltd\.?|Ltd\.?|LLC)$', ''
    $summary = @{
        id = $id; key = $Key; name = $ComputerLabel; platform = 'windows'
        owner = $(if ($Owner) { $Owner } else { $null }); nickname = $(if ($Nickname) { $Nickname } else { $null })
        model = ("$maker $($device.model)").Trim(); os = ("$($osInfo.name) $($osInfo.displayVersion)").Trim()
        before = (Get-TopString $b 'collectedAt'); after = (Get-TopString $a 'collectedAt')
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
} catch { Write-Host ('  Could not update the list of check-ups: ' + $_.Exception.Message) -ForegroundColor Yellow }

# ---------------------------------------------------------------- summary --

function Show-Line([string]$Label, [string]$Value, [string]$Color = 'White') {
    Write-Host ('  {0,-18}' -f $Label) -NoNewline
    Write-Host $Value -ForegroundColor $Color
}

Write-Host ''
Write-Host '  Done. Quick look:' -ForegroundColor Cyan
Show-Line 'Windows' ('{0} {1} (build {2}.{3})' -f $osInfo.name, $osInfo.displayVersion, $osInfo.build, $osInfo.ubr)
if ($updates.scanned) {
    $n = @($updates.pending).Count
    if ($n -eq 0) { Show-Line 'Waiting updates' 'none' 'Green' } else { Show-Line 'Waiting updates' ([string]$n) 'Yellow' }
} else { Show-Line 'Waiting updates' ('not checked - ' + $updates.scanError) 'Gray' }
if ($updates.lastInstalled) { Show-Line 'Last update' $updates.lastInstalled.Substring(0, 10) }
$avText = @($security.antivirus | ForEach-Object { $s = 'off'; if ($_.enabled) { $s = 'on' }; '{0} ({1})' -f $_.name, $s }) -join ', '
if ($avText) { Show-Line 'Antivirus' $avText }
if ($null -ne $security.firewall.enabled) { if ($security.firewall.enabled) { Show-Line 'Firewall' 'on' 'Green' } else { Show-Line 'Firewall' 'OFF (at least one profile)' 'Yellow' } }
if ($null -ne $security.encryption.enabled) { if ($security.encryption.enabled) { Show-Line 'BitLocker' 'on' 'Green' } else { Show-Line 'BitLocker' 'off' 'Yellow' } }
if ($storage.system.freeGB) { Show-Line ('Drive ' + $env:SystemDrive) ('{0} GB free of {1} GB ({2})' -f $storage.system.freeGB, $storage.system.sizeGB, $storage.system.type) }
if (@($script:Errors).Count -gt 0) { Show-Line 'Skipped checks' ([string]@($script:Errors).Count) 'Gray' }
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
Write-Host ''
if ($Phase -eq 'pre') { Write-Host '  Next: do your work, then run Start Check-Up again and choose AFTER.' -ForegroundColor Gray }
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
