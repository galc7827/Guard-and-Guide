<#
.SYNOPSIS
    Computer Check-Up Kit - Windows assessment (read-only).

.DESCRIPTION
    Collects facts about this PC's condition, security settings, updates and
    software, and saves them to a JSON file for the Report Builder
    (app\report-builder.html). It makes NO changes to the computer.

    Run it twice: once BEFORE you work on the PC (phase "pre") and once AFTER
    (phase "post"). Easiest: double-click Run-Windows-Assessment.cmd, which
    asks for administrator rights so every check can run.

    Written for Windows PowerShell 2.0 and later (Windows 7 to 11).

.PARAMETER Phase
    pre = before you start work, post = after. Asked if omitted.

.PARAMETER OutDir
    Folder for the JSON file. Default: "reports" next to this script
    (falls back to the Desktop if that folder can't be written).

.PARAMETER SkipUpdateScan
    Skip the online Windows Update scan (faster; no pending-update list).

.PARAMETER UpdateScanTimeoutSec
    Give up on the Windows Update scan after this many seconds (default 300).

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\Assess-Windows.ps1 -Phase pre
#>
param(
    [string]$Phase = '',
    [string]$OutDir = '',
    [switch]$SkipUpdateScan,
    [int]$UpdateScanTimeoutSec = 300
)

$ErrorActionPreference = 'Continue'
$CollectorVersion = '1.0.0'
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

if (-not $OutDir) { $OutDir = Join-Path $ScriptDir 'reports' }
$canWrite = $false
try {
    if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force -ErrorAction Stop | Out-Null }
    $probe = Join-Path $OutDir ('.write-test-' + [guid]::NewGuid().ToString())
    [System.IO.File]::WriteAllText($probe, 'x')
    Remove-Item -LiteralPath $probe -Force
    $canWrite = $true
} catch {}
if (-not $canWrite) { $OutDir = [Environment]::GetFolderPath('Desktop') }

$SafeName = ($env:COMPUTERNAME -replace '[^A-Za-z0-9_-]', '_')

Write-Host ''
Write-Host '  Computer Check-Up Kit - Windows assessment' -ForegroundColor Cyan
Write-Host '  This only reads information. It does not change anything.' -ForegroundColor Gray
Write-Host ''

if ($Phase -ne 'pre' -and $Phase -ne 'post') {
    $default = '1'
    if (@(Get-ChildItem -Path $OutDir -Filter ($SafeName + '-pre-*.json') -ErrorAction SilentlyContinue).Count -gt 0) { $default = '2' }
    Write-Host '  1 = BEFORE  (you have not worked on this PC yet)'
    Write-Host '  2 = AFTER   (you have finished your work)'
    $answer = Read-Host ('  Which assessment is this? [default {0}]' -f $default)
    if ($null -eq $answer -or "$answer".Trim() -eq '') { $answer = $default }
    if ("$answer".Trim() -eq '2') { $Phase = 'post' } else { $Phase = 'pre' }
}

if (-not $IsAdmin) {
    Write-Host ''
    Write-Host '  Not running as administrator: some checks (BitLocker, TPM, disk health,' -ForegroundColor Yellow
    Write-Host '  restore points) will be skipped. Use Run-Windows-Assessment.cmd for all checks.' -ForegroundColor Yellow
}
Write-Host ''
Write-Host ('  Collecting ({0} assessment)...' -f $Phase.ToUpper())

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
    $list = @()
    $guest = $null
    if (Get-Command Get-LocalUser -ErrorAction SilentlyContinue) {
        foreach ($u in @(Get-LocalUser -ErrorAction Stop)) {
            $sid = "$($u.SID)"
            if ($sid -match '-501$') { $guest = [bool]$u.Enabled }
            if ($sid -match '-(500|501|503|504)$' -and -not $u.Enabled) { continue }
            $list += @{ name = "$($u.Name)"; enabled = [bool]$u.Enabled; admin = ($adminNames -contains $u.Name); lastLogon = (ConvertTo-IsoDate $u.LastLogon); passwordLastSet = (ConvertTo-IsoDate $u.PasswordLastSet); passwordRequired = [bool]$u.PasswordRequired; source = "$($u.PrincipalSource)"; builtin = ($sid -match '-(500|501|503|504)$') }
        }
    } else {
        foreach ($u in @(Get-Wmi 'Win32_UserAccount' 'root\cimv2' 'LocalAccount=True')) {
            $sid = "$($u.SID)"
            if ($sid -match '-501$') { $guest = -not $u.Disabled }
            if ($sid -match '-(500|501|503|504)$' -and $u.Disabled) { continue }
            $list += @{ name = "$($u.Name)"; enabled = (-not $u.Disabled); admin = ($adminNames -contains $u.Name); passwordRequired = [bool]$u.PasswordRequired; builtin = ($sid -match '-(500|501|503|504)$') }
        }
    }
    $script:accounts = $list
    $security.guestEnabled = $guest
    $security.adminMembers = $adminNames
}

# --------------------------------------------------------------- software --

Invoke-Section 'Installed programs' {
    $roots = @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall')
    foreach ($h in @(Get-UserHives)) { $roots += ($h + '\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall') }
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
            [void]$apps.Add(@{ name = $name; version = $ver; publisher = "$($p.Publisher)".Trim(); installDate = (ConvertTo-IsoDate $p.InstallDate) })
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
            $found += @{ name = $b.name; version = $ver; channel = $channel }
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
    collectedAt = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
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
    errors = @($script:Errors)
}

$file = Join-Path $OutDir ('{0}-{1}-{2}.json' -f $SafeName, $Phase, (Get-Date -Format 'yyyyMMdd-HHmm'))
try {
    [System.IO.File]::WriteAllText($file, (ConvertTo-CheckupJson $result), (New-Object System.Text.UTF8Encoding($false)))
} catch {
    Write-Host ('  Could not save the file: ' + $_.Exception.Message) -ForegroundColor Red
    exit 1
}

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
Write-Host ''
Write-Host '  Next: open app\report-builder.html and load this file.' -ForegroundColor Gray
Write-Host ''
