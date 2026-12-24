<#
.SYNOPSIS
    Guard & Guide - the Windows check.

.DESCRIPTION
    Collects facts about this PC's condition, security settings, updates and
    software, and saves them as one JSON file (-ScanFile). It changes no
    settings; it only writes that file. The app runs it with -Ui and reads
    the progress lines it prints.

    Written for Windows PowerShell 2.0 and later (Windows 7 to 11).

.PARAMETER ScanFile
    Required. Run one check and save it as this file (JSON), then stop.

.PARAMETER Ui
    Report each step as a line "@@QAC@@" followed by a JSON object, so the app can show progress.

.PARAMETER NoOpen
    Accepted and ignored (the app passes it).

.PARAMETER SkipUpdateScan
    Skip the online update checks: Windows Update and winget (faster; no pending-update lists).

.PARAMETER UpdateScanTimeoutSec
    Give up on the Windows Update scan after this many seconds (default 300).

.PARAMETER ProfilesDir
    For tests only: a folder whose subfolders stand in for the user profiles on this PC.

.PARAMETER AppUpdatesFile
    For tests only: a text file of winget output, read instead of running winget.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\Assess-Windows.ps1 -Ui -ScanFile "$env:TEMP\scan.json"
#>
param(
    [switch]$SkipUpdateScan,
    [switch]$NoOpen,
    [int]$UpdateScanTimeoutSec = 300,
    [string]$ProfilesDir = '',
    [string]$AppUpdatesFile = '',
    [switch]$Ui,
    [string]$ScanFile = ''
)

# Only Windows' own modules: this runs as administrator, and any program can put a module in the person's
# Documents folder. In this order: PowerShell adds that folder again, also in the PowerShell that looks for
# updates below, when the list is the one Windows starts with.
$env:PSModulePath = $PSHOME + '\Modules;' + [Environment]::GetFolderPath('ProgramFiles') + '\WindowsPowerShell\Modules'

$ErrorActionPreference = 'Continue'
$CollectorVersion = '2.8.4'
# Saved with every check (the app's History reads it); there is only one kind of check.
$Phase = 'pre'
$ScriptPath = $MyInvocation.MyCommand.Definition
$script:Errors = New-Object System.Collections.ArrayList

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

# A question that Windows does not answer in a minute is given up, so that it cannot hold up the check.
function Get-Wmi([string]$Class, [string]$Namespace = 'root\cimv2', [string]$Filter = '') {
    if ($HasCim) {
        if ($Filter) { return Get-CimInstance -ClassName $Class -Namespace $Namespace -Filter $Filter -OperationTimeoutSec 60 -ErrorAction Stop }
        return Get-CimInstance -ClassName $Class -Namespace $Namespace -OperationTimeoutSec 60 -ErrorAction Stop
    }
    if ($Filter) { return Get-WmiObject -Class $Class -Namespace $Namespace -Filter $Filter -ErrorAction Stop }
    return Get-WmiObject -Class $Class -Namespace $Namespace -ErrorAction Stop
}

# A time as the app reads it, whatever calendar or time separator this PC's region uses.
function Format-IsoDate([datetime]$When) {
    return $When.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture)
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
        return (Format-IsoDate $d)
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
function ConvertTo-QacCoreJson($Value, [int]$Indent = 0) {
    $pad = '  ' * ($Indent + 1)
    $pad0 = '  ' * $Indent
    if ($null -eq $Value) { return 'null' }
    if ($Value -is [bool]) { if ($Value) { return 'true' } else { return 'false' } }
    if ($Value -is [string] -or $Value -is [char] -or $Value -is [guid] -or $Value -is [enum]) { return (Format-JsonString ([string]$Value)) }
    if ($Value -is [datetime]) { return '"' + (Format-IsoDate $Value) + '"' }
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
        foreach ($k in $keys) { $parts += ($pad + (Format-JsonString $k) + ': ' + (ConvertTo-QacCoreJson $Value[$k] ($Indent + 1))) }
        return "{`n" + ($parts -join ",`n") + "`n$pad0}"
    }
    if ($Value -is [System.Collections.IEnumerable]) {
        $items = @($Value)
        if ($items.Count -eq 0) { return '[]' }
        $parts = @()
        foreach ($i in $items) { $parts += ($pad + (ConvertTo-QacCoreJson $i ($Indent + 1))) }
        return "[`n" + ($parts -join ",`n") + "`n$pad0]"
    }
    return (Format-JsonString ([string]$Value))
}

# With -Ui: one line per event, "@@QAC@@" and a JSON object, in ASCII.
function Send-Ui($Message) {
    if (-not $Ui) { return }
    $j = (ConvertTo-QacCoreJson $Message) -replace "`n\s*", ''
    $sb = New-Object System.Text.StringBuilder
    foreach ($ch in $j.ToCharArray()) { if ([int]$ch -gt 126) { [void]$sb.Append(('\u{0:x4}' -f [int]$ch)) } else { [void]$sb.Append($ch) } }
    [Console]::Out.WriteLine('@@QAC@@' + $sb.ToString())
    [Console]::Out.Flush()
}


# ------------------------------------------------------------------ setup --

$IsAdmin = $false
try {
    $IsAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
} catch {}

$NowIso = Format-IsoDate (Get-Date)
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

# Identify this PC: firmware serial number, else hardware UUID, else its name.
function Test-ValidId([string]$Value) {
    $v = "$Value".ToLower()
    if ($v.Length -lt 4) { return $false }
    if ($v -match 'notavailable|notapplicable|serial|tobefilled|default|^none$|^0123456789$|^123456789|^03000200040005000006000700080009$') { return $false }
    if (($v.Replace($v.Substring(0, 1), '')).Length -eq 0) { return $false }
    return $true
}
$biosSerial = ''
$sysUuid = ''
try { $biosSerial = "$(@(Get-Wmi 'Win32_BIOS')[0].SerialNumber)".Trim() } catch {}
try { $sysUuid = "$(@(Get-Wmi 'Win32_ComputerSystemProduct')[0].UUID)".Trim() } catch {}
$Key = $biosSerial -replace '[^A-Za-z0-9-]', ''
if (-not (Test-ValidId $Key)) {
    $Key = $sysUuid -replace '[^A-Za-z0-9]', ''
    if (Test-ValidId $Key) { $Key = $Key.Substring(0, [Math]::Min(12, $Key.Length)) }
    else { $Key = $env:COMPUTERNAME -replace '[^A-Za-z0-9-]', ''; if ($Key.Length -gt 24) { $Key = $Key.Substring(0, 24) } }
}
if (-not $Key) { $Key = 'unknown-pc' }

if (-not $ScanFile) {
    Send-Ui @{ t = 'fatal'; message = 'No file to save the check in (-ScanFile).' }
    Write-Host '  Assess-Windows.ps1 needs -ScanFile <file>.' -ForegroundColor Red
    exit 2
}

if (-not $IsAdmin) {
    Write-Host ''
    Write-Host '  Not running as administrator: some checks (BitLocker, TPM, disk health,' -ForegroundColor Yellow
    Write-Host '  restore points) will be skipped.' -ForegroundColor Yellow
}
Write-Host ''
Write-Host '  Collecting...'
# Every Invoke-Section below, plus the Windows Update search and saving.
Send-Ui @{ t = 'start'; total = ([regex]::Matches([IO.File]::ReadAllText($ScriptPath), "(?m)^Invoke-Section '")).Count + 2 }

$device = @{}
$osInfo = @{}
$storage = @{ volumes = @(); disks = @() }
$battery = @{ present = $false }
$updates = @{ pending = @(); recent = @(); scanned = $false }
$security = @{}
$accounts = @()
$software = @{ apps = @(); browsers = @(); startup = @(); extensions = @(); browserProfiles = @(); appUpdates = $null }
$network = @{ active = $null; proxy = @{ enabled = $null; server = $null; autoConfigUrl = $null }; hosts = @{ total = $null; entries = @() }
    wifi = $null; wifiBlocked = $null; dns = $null; shares = $null }
$backup = @{}
$win11 = @{ indicators = @() }

# What Windows only tells through its own functions. Without this type (a locked-down PC) those details are left out.
try {
    Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class QacCoreNative {
    [DllImport("kernel32.dll")] public static extern bool GetFirmwareType(ref uint firmwareType);
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode)] static extern int RegGetValue(IntPtr key, string path, string name, uint flags, IntPtr type, IntPtr data, ref uint size);
    [DllImport("wlanapi.dll")] static extern uint WlanOpenHandle(uint version, IntPtr reserved, out uint negotiated, out IntPtr handle);
    [DllImport("wlanapi.dll")] static extern uint WlanCloseHandle(IntPtr handle, IntPtr reserved);
    [DllImport("wlanapi.dll")] static extern uint WlanEnumInterfaces(IntPtr handle, IntPtr reserved, out IntPtr list);
    [DllImport("wlanapi.dll")] static extern uint WlanQueryInterface(IntPtr handle, ref Guid card, int question, IntPtr reserved, out uint size, out IntPtr data, IntPtr type);
    [DllImport("wlanapi.dll")] static extern void WlanFreeMemory(IntPtr memory);
    [DllImport("mdmregistration.dll", CharSet = CharSet.Unicode)] static extern int IsDeviceRegisteredWithManagement(out bool registered, int size, System.Text.StringBuilder upn);

    // Whether this PC is enrolled in device management.
    public static bool Enrolled { get { bool registered; IsDeviceRegisteredWithManagement(out registered, 0, null); return registered; } }

    // Whether a text value under HKEY_LOCAL_MACHINE holds something. Only its size is asked for, never the text itself.
    public static bool HasText(string path, string name) {
        uint size = 0;
        return RegGetValue(new IntPtr(unchecked((int)0x80000002)), path, name, 2, IntPtr.Zero, IntPtr.Zero, ref size) == 0 && size > 4;
    }

    // The Wi-Fi connection in use, as Windows describes it (WLAN_CONNECTION_ATTRIBUTES), or null.
    // error: 5 when Windows does not allow it (location is turned off).
    public static byte[] WifiConnection(out uint error) {
        IntPtr handle, list, data;
        uint size;
        byte[] found = null;
        error = WlanOpenHandle(2, IntPtr.Zero, out size, out handle);
        if (error != 0) return null;
        try {
            error = WlanEnumInterfaces(handle, IntPtr.Zero, out list);
            if (error != 0) return null;
            int cards = Marshal.ReadInt32(list);
            for (int i = 0; i < cards && found == null; i++) {
                // WLAN_INTERFACE_INFO: the card's id, its name (256 letters) and its state (1: connected).
                IntPtr card = new IntPtr(list.ToInt64() + 8 + 532 * i);
                if (Marshal.ReadInt32(card, 528) != 1) continue;
                Guid id = (Guid)Marshal.PtrToStructure(card, typeof(Guid));
                error = WlanQueryInterface(handle, ref id, 7, IntPtr.Zero, out size, out data, IntPtr.Zero);
                if (error != 0) continue;
                found = new byte[size];
                Marshal.Copy(data, found, 0, (int)size);
                WlanFreeMemory(data);
            }
            WlanFreeMemory(list);
        } finally { WlanCloseHandle(handle, IntPtr.Zero); }
        return found;
    }
}
'@
} catch {}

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
        $fwType = [uint32]0
        if ([QacCoreNative]::GetFirmwareType([ref]$fwType)) {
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
    # While another program reads the licence, Windows answers with nothing, and no error: ask again.
    # Still nothing: then it is not known, which is not the same as "not activated".
    $lic = @()
    for ($try = 1; $try -le 5 -and $lic.Count -eq 0; $try++) {
        if ($try -gt 1) { Start-Sleep -Seconds 2 }
        $lic = @(Get-Wmi 'SoftwareLicensingProduct' 'root\cimv2' "ApplicationID='55c92734-d682-4d71-983e-d6ec3f16059f' AND PartialProductKey IS NOT NULL")
    }
    if ($lic.Count -eq 0) { return }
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

    # Which drives warn that they may fail, by disk number. The warnings are listed by device ("<PNP ID>_0").
    $predict = @{}
    if ($IsAdmin) {
        try {
            $drives = @(Get-Wmi 'Win32_DiskDrive')
            foreach ($p in @(Get-Wmi 'MSStorageDriver_FailurePredictStatus' 'root\wmi')) {
                $drive = $drives | Where-Object { "$($p.InstanceName)".ToUpper().StartsWith("$($_.PNPDeviceID)_".ToUpper()) } | Select-Object -First 1
                if ($drive) { $predict["$($drive.Index)"] = [bool]$p.PredictFailure }
                # A warning from a drive that is not in the list: it cannot be named, but it counts.
                elseif ($p.PredictFailure) { $storage.smartPredictFailure = $true }
            }
        } catch {}
    }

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
                $disk = @{ name = "$($d.FriendlyName)".Trim(); type = $media; bus = $bus; sizeGB = (Get-Round $d.Size 1GB); health = $health; system = ("$($d.DeviceId)" -eq $sysDiskNumber); predictFailure = $predict["$($d.DeviceId)"] }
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
            $disks += @{ name = "$($d.Model)".Trim(); type = 'Unknown'; bus = "$($d.InterfaceType)"; sizeGB = (Get-Round $d.Size 1GB); health = "$($d.Status)"; system = ("$($d.Index)" -eq $sysDiskNumber); predictFailure = $predict["$($d.Index)"] }
        }
    }
    $storage.disks = $disks

    $sys = $null
    foreach ($d in $disks) { if ($d.system) { $sys = $d } }
    if (-not $sys -and $disks.Count -gt 0) { $sys = $disks[0] }
    $sysVol = $null
    foreach ($v in $vols) { if ($v.system) { $sysVol = $v } }
    $storage.system = @{}
    if ($sys) { $storage.system.name = $sys.name; $storage.system.type = $sys.type; $storage.system.health = $sys.health; $storage.system.diskSizeGB = $sys.sizeGB; $storage.system.predictFailure = $sys.predictFailure }
    if ($sysVol) { $storage.system.sizeGB = $sysVol.sizeGB; $storage.system.freeGB = $sysVol.freeGB; $storage.system.fileSystem = $sysVol.fileSystem }
}

# ---------------------------------------------------------------- battery --

Invoke-Section 'Battery' {
    $bats = @(Get-Wmi 'Win32_Battery')
    if ($bats.Count -eq 0) { return }
    $battery.present = $true
    $battery.chargePct = $bats[0].EstimatedChargeRemaining
    $tmp = Join-Path $env:TEMP ('qac-battery-' + [guid]::NewGuid().ToString() + '.xml')
    try {
        & powercfg.exe /batteryreport /xml /output "$tmp" 2>&1 | Out-Null
        if (Test-Path -LiteralPath $tmp -ErrorAction SilentlyContinue) {
            [xml]$x = Get-Content -LiteralPath $tmp -ErrorAction Stop | Out-String
            # A laptop with two batteries: the one that holds the least of its original capacity.
            $all = @($x.BatteryReport.Batteries.Battery | Where-Object { $_ })
            $b = $all | Sort-Object { if ("$($_.DesignCapacity)" -match '^[1-9]\d*$' -and "$($_.FullChargeCapacity)" -match '^\d+$') { [double]$_.FullChargeCapacity / [double]$_.DesignCapacity } else { 9 } } | Select-Object -First 1
            if ($b) {
                $battery.batteries = $all.Count
                if ("$($b.DesignCapacity)" -match '^\d+$') { $battery.designCapacity = [int]$b.DesignCapacity }
                if ("$($b.FullChargeCapacity)" -match '^\d+$') { $battery.fullChargeCapacity = [int]$b.FullChargeCapacity }
                # Windows writes 0 when the battery does not say.
                if ("$($b.CycleCount)" -match '^[1-9]\d*$') { $battery.cycleCount = [int]$b.CycleCount }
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
        try { $n = [int](@(Get-Wmi 'BatteryCycleCount' 'root\wmi')[0].CycleCount); if ($n -gt 0) { $battery.cycleCount = $n } } catch {}
    }
}

# ---------------------------------------------------------------- updates --

Invoke-Section 'Update history' {
    $recent = @()
    $lastQuality = $null
    # Updates of other programs (.NET, Office, ...), of the updater itself, and what only prepares Windows 10
    # for paid updates say nothing about Windows' own security fixes.
    $otherKbs = @{}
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
                if ($recent.Count -lt 25) { $recent += @{ title = $title; date = (Format-IsoDate $when) } }
                if ($title -match '\.NET|Office|Visual|SQL|Skype|Servicing Stack|Licensing Preparation|for Microsoft (?!Windows)') {
                    if ($title -match 'KB\d+') { $otherKbs[$Matches[0]] = $true }
                } elseif ($title -match 'Cumulative Update|Security Update|Quality Rollup') {
                    if ($null -eq $lastQuality -or $when -gt $lastQuality) { $lastQuality = $when }
                }
            }
        }
    } catch { Add-Err 'Update history' $_.Exception.Message }
    # Windows' own record of its monthly security updates is exact, and the same in every language; everything
    # else has another name in it. The titles above and the dates below are for a PC that has none in it.
    $rollup = $null
    try {
        $record = Get-Item -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\Packages' -ErrorAction Stop
        foreach ($name in @($record.GetSubKeyNames() -like 'Package_for_RollupFix~*')) {
            $p = $record.OpenSubKey($name)
            # 112: installed. One that waits for a restart is 96, one replaced by a newer one 80.
            if ($p.GetValue('CurrentState') -lt 112 -or -not $p.GetValue('InstallTimeHigh')) { continue }
            $when = [datetime]::FromFileTimeUtc([long]$p.GetValue('InstallTimeHigh') * 4294967296 + ([long]$p.GetValue('InstallTimeLow') -band 4294967295))
            if ($null -eq $rollup -or $when -gt $rollup) { $rollup = $when }
        }
    } catch {}
    if ($rollup) { $lastQuality = $rollup }
    try {
        foreach ($hf in @(if (-not $rollup) { Get-HotFix -ErrorAction Stop })) {
            if (-not $hf.InstalledOn -or $otherKbs.ContainsKey("$($hf.HotFixID)")) { continue }
            $d = $null
            try { $d = [datetime]$hf.InstalledOn } catch {}
            if (-not $d -or $d.Year -lt 1990) { continue }
            if ($null -eq $lastQuality -or $d.ToUniversalTime() -gt $lastQuality) { $lastQuality = $d.ToUniversalTime() }
        }
    } catch {}
    $updates.recent = $recent
    if ($lastQuality) { $updates.lastInstalled = Format-IsoDate $lastQuality }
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

# Whether a work or school looks after this PC (the same rule as in update\windows_update.ps1): it is joined to a
# domain or to Entra, or enrolled in device management. When it cannot be told, it counts as looked after.
function Test-ManagedPc {
    try { if ((Get-Wmi 'Win32_ComputerSystem').PartOfDomain) { return $true } } catch { return $true }
    if (@(Get-ChildItem -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\CloudDomainJoin\JoinInfo' -ErrorAction SilentlyContinue).Count -gt 0) { return $true }
    # Not there on an old Windows.
    try { return [QacCoreNative]::Enrolled } catch { return $false }
}

Send-Ui @{ t = 'step'; name = 'Waiting updates' }
if ($SkipUpdateScan) {
    $updates.scanError = 'Skipped (-SkipUpdateScan)'
} else {
    Write-Host ('  - Checking Windows Update for waiting updates (up to {0} min)' -f [math]::Ceiling($UpdateScanTimeoutSec / 60)) -NoNewline
    try {
        # An update server set by a work or school is asked as usual. One left behind on a PC that nobody manages
        # (a former work PC) is passed by, as the updates in this app do: Microsoft is asked.
        $direct = ((Get-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU' 'UseWUServer') -eq 1 -and -not (Test-ManagedPc))
        $job = Start-Job -ArgumentList $direct -ScriptBlock {
            param($Direct)
            # Its own process, for when it takes too long (below).
            'PID|' + $PID
            # A failed search (no internet, for one) is reported as such, not as "nothing waiting".
            try {
                $session = New-Object -ComObject Microsoft.Update.Session
                $session.ClientApplicationID = 'Guard and Guide'
                $searcher = $session.CreateUpdateSearcher()
                if ($Direct) { $searcher.ServerSelection = 2 }
                $result = $searcher.Search('IsInstalled=0 and IsHidden=0')
                $found = @(foreach ($u in $result.Updates) {
                    # Only what Windows installs without being asked, as the updates in this app do: no previews
                    # or other optional updates, and no new Windows version (that has a line of its own in the
                    # report). Not the virus list either: it is new several times a day and updates itself.
                    if ($u.BrowseOnly -or -not $u.AutoSelectOnWebSites) { continue }
                    # (By number and kind too: the titles are in the language of Windows.)
                    if ("$($u.Title)" -match 'KB2267602|Security Intelligence Update|Definition Update|^(Feature update to )?Windows 1\d(, | )version \d\dH\d') { continue }
                    $kinds = @($u.Categories | ForEach-Object { "$($_.CategoryID)" })
                    if ($kinds -contains '3689bdc8-b205-4af4-8d4a-a63924c5e9d5' -or $kinds -contains 'e0789628-ce08-4437-be74-2495b842f43b') { continue }
                    $cats = @(); foreach ($c in $u.Categories) { $cats += $c.Name }
                    $kbs = @(); foreach ($k in $u.KBArticleIDs) { $kbs += ('KB' + $k) }
                    '{0}|{1}|{2}|{3}|{4}' -f ("$($u.Title)" -replace '\|', '/'), ($cats -join ', '), $u.MsrcSeverity, ($kbs -join ','), $u.Type
                })
                # 2: the whole search went well. After one that was only partly done (3), "none" would be a guess.
                if ($found.Count -eq 0 -and [int]$result.ResultCode -ne 2) { 'FAILED||The search was only partly done (result code ' + $result.ResultCode + ')' }
                $found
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
                # The report shows the reason in plain words; the code is kept for support.
                $code = "$($failed[1])"
                if (-not $code -and ($failed -join ' ') -match '0x([0-9A-Fa-f]{8})') { $code = '0x' + $Matches[1].ToUpper() }
                $updates.scanDetail = (("$code " + ($failed[2..($failed.Count - 1)] -join ' ')).Trim())
                if ($code -match '^0x(8024402C|80072EE7|80072EFD|80072EE2|80072EFE|80240438|8024401B|8024401C|8024402F)$') { $updates.scanError = 'This PC is not connected to the internet' }
                elseif ($code -eq '0x80072F8F') { $updates.scanError = 'The date or time on this PC looks wrong' }
                elseif ($code -match '^0x(80070422|8024A000)$') { $updates.scanError = 'The Windows Update service is turned off' }
                else { $updates.scanError = 'Windows Update gave an error' }
            } else {
                $updates.pending = $pending
                $updates.scanned = $true
            }
        } elseif ($job.State -eq 'Running') {
            # Stop-Job alone waits until Windows Update answers: end the search's own process first.
            if ("$(@(Receive-Job $job -ErrorAction SilentlyContinue)[0])" -match '^PID\|(\d+)$') { Stop-Process -Id ([int]$Matches[1]) -Force -ErrorAction SilentlyContinue }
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
    # With the firewall's service stopped or removed nothing is filtered, whatever its saved settings say.
    $service = 'unknown'
    try { $service = "$((Get-Wmi 'Win32_Service' 'root\cimv2' "Name='MpsSvc'").State)" } catch {}
    if ($service -match '^(Stop|$)') {
        foreach ($k in @('Domain', 'Private', 'Public')) { $fw.profiles[$k] = $false }
        $got = $true
    }
    if (-not $got -and (Get-Command Get-NetFirewallProfile -ErrorAction SilentlyContinue)) {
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
            $enc.protectors = @($bl.KeyProtector | Where-Object { $_ } | ForEach-Object { "$($_.KeyProtectorType)" })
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
    $stored = $null
    try { $stored = [QacCoreNative]::HasText('SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon', 'DefaultPassword') } catch {}
    $security.autoLogin = @{
        enabled = ($auto -eq '1')
        user = $(if ($auto -eq '1') { "$(Get-RegValue $wl 'DefaultUserName')" } else { $null })
        storedPassword = $stored
    }
    # A policy (a work PC) goes before the PC's own setting.
    $deny = Get-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services' 'fDenyTSConnections'
    if ($null -eq $deny) { $deny = Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server' 'fDenyTSConnections' }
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
                # (Not Join-Path: it gives nothing for an account whose drive is gone, and that would end the loop.)
                $hive = [Environment]::ExpandEnvironmentVariables("$($p.ProfileImagePath)") + '\NTUSER.DAT'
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
            $builtin = $sid -match '-(500|501|503|504)$'
            # Windows does not keep the day an account was made. For one that was never used, the day its password was set stands in for it (not for Windows' own accounts: those came with it).
            $created = $null
            if (-not $u.LastLogon -and -not $profileUse[$sid] -and -not $builtin) { $created = ConvertTo-IsoDate $u.PasswordLastSet }
            $list += @{ name = "$($u.Name)"; enabled = [bool]$u.Enabled; admin = ($adminNames -contains $u.Name); created = $created; lastLogon = (ConvertTo-IsoDate $u.LastLogon); profileLastUsed = (ConvertTo-IsoDate $profileUse[$sid]); passwordLastSet = (ConvertTo-IsoDate $u.PasswordLastSet); passwordRequired = [bool]$u.PasswordRequired; source = "$($u.PrincipalSource)"; builtin = $builtin }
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
        # Only from this PC's own drives: any program can write a network path there, and this runs as administrator.
        if ($p -notmatch '^[A-Za-z]:\\' -or (New-Object IO.DriveInfo($p.Substring(0, 1))).DriveType -eq 'Network') { return $null }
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
            # A number that a program saved in the wrong size stops Get-ItemProperty: then the values are read one by one.
            try { $p = Get-ItemProperty -LiteralPath $key.PSPath -ErrorAction Stop }
            catch { $p = @{}; try { foreach ($n in $key.GetValueNames()) { $p[$n] = $key.GetValue($n) } } catch {} }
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
                if ($packed) { $iconFile = "$(Get-RegValue ('HKLM:\SOFTWARE\Classes\Installer\Products\' + $packed) 'ProductIcon')".Trim() }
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
# Files larger than MaxBytes are skipped, so a huge or hostile file cannot stall the check.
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
            # The browsers keep the search engine in Secure Preferences on most PCs.
            $td = Get-JPath $sprefs @('default_search_provider_data', 'template_url_data')
            if (-not ($td -is [System.Collections.IDictionary])) { $td = Get-JPath $prefs @('default_search_provider_data', 'template_url_data') }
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
                # Firefox's own hidden add-ons (New Tab) are part of Firefox.
                if ((Get-JKey $a 'hidden') -eq $true -or (Get-JKey $a 'isSystem') -eq $true) { continue }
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
function Get-QacCoreUserDirs {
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
    foreach ($ud in @(Get-QacCoreUserDirs)) {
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
# is used, so no Microsoft Store terms are needed, and none are accepted for the user.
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

function Invoke-WingetUpgrade([string]$Exe, [string]$Quiet = ' --disable-interactivity') {
    $r = @{ tool = 'winget'; checked = $false; reason = 'failed'; detail = $null; list = @() }
    $p = $null
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $Exe
        $psi.Arguments = 'upgrade --source winget' + $Quiet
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
        # 0x8A150002: winget from before 1.4 does not know --disable-interactivity.
        if ($code -eq -1978335230 -and $Quiet) { return (Invoke-WingetUpgrade $Exe '') }
        # 0x8A150014: no installed package matched; 0x8A15002B: no applicable upgrade. When winget
        # could not read its list it can end with these too, but then it says so (in every language with its
        # list's name at the end, or the command 'source reset'): nothing was checked.
        if ($text -match '(?m)^-{10,}\s*$' -or (($code -eq 0 -or $code -eq -1978335212 -or $code -eq -1978335189) -and $text -notmatch '(?m)source reset|[:.\uFF1A]\W*winget\W*$')) {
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
    # Of every signed-in account: the check can run as another administrator. The first one with a proxy counts
    # (one that is on without an address does nothing).
    $hives = @(Get-UserHives)
    if ($hives.Count -eq 0) { $hives = @('HKCU:') }
    foreach ($h in $hives) {
        $px = $null
        try { $px = Get-ItemProperty -LiteralPath ($h + '\Software\Microsoft\Windows\CurrentVersion\Internet Settings') -ErrorAction Stop } catch {}
        if (-not $px) { continue }
        $en = ($px.ProxyEnable -eq 1)
        $srv = "$($px.ProxyServer)".Trim()
        $pac = "$($px.AutoConfigURL)".Trim()
        $network.proxy.enabled = $en
        if ($en -and $srv -ne '') { $network.proxy.server = Format-CleanText $srv }
        if ($pac -ne '') { $network.proxy.autoConfigUrl = Format-CleanText $pac }
        if (($en -and $srv -ne '') -or $pac -ne '') { break }
    }
    $hostsFile = [IO.Path]::Combine($env:SystemRoot, 'System32\drivers\etc\hosts')
    if ([IO.File]::Exists($hostsFile) -and (New-Object IO.FileInfo($hostsFile)).Length -le 33554432) {
        $loop = '^(127\.0\.0\.1|::1|255\.255\.255\.255|fe80::1%lo0)$'
        $loopNames = '^(localhost|localhost\.localdomain|broadcasthost|ip6-localhost|ip6-loopback|local)$'
        # Lines that send a website somewhere else are kept first (up to 50 lines in all): a long list
        # of blocked websites (127.x, 0.0.0.0), of devices at home or of a private network (100.64 to 100.127,
        # Tailscale) must not hide one.
        $near = '^(127\.|0\.0\.0\.0$|::1?$|10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.|169\.254\.|100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7])\.|fe80:|f[cd][0-9a-f]{2}:)'
        $away = @()
        $other = @()
        $total = 0
        $blank = [char[]](' ', "`t")
        foreach ($line in [IO.File]::ReadAllLines($hostsFile)) {
            $parts = $line.Split('#')[0].Split($blank, [StringSplitOptions]::RemoveEmptyEntries)
            if ($parts.Length -lt 2) { continue }
            $ip = $parts[0]
            $isNear = $ip -match $near
            $isLoop = $ip -match $loop
            for ($i = 1; $i -lt $parts.Length; $i++) {
                if ($isLoop -and $parts[$i] -match $loopNames) { continue }
                $total++
                if (-not $isNear) { if ($away.Count -lt 50) { $away += @{ ip = (Format-CleanText $ip); host = (Format-CleanText $parts[$i]) } } }
                elseif ($other.Count -lt 50) { $other += @{ ip = (Format-CleanText $ip); host = (Format-CleanText $parts[$i]) } }
            }
        }
        $network.hosts.total = $total
        $network.hosts.entries = @(($away + $other) | Select-Object -First 50)
    }
}

function Add-Unique($List, [string]$Value, [int]$Max) {
    $v = (Format-CleanText $Value)
    if ($v -ne '' -and $List.Count -lt $Max -and -not $List.Contains($v)) { [void]$List.Add($v) }
}

# What the report uses of Windows' answer about the Wi-Fi connection in use (WLAN_CONNECTION_ATTRIBUTES),
# with the English names that netsh prints. netsh itself answers in the language of the PC.
function Read-WifiConnection([byte[]]$Raw) {
    $kinds = @{ 1 = 'Open'; 2 = 'Shared'; 3 = 'WPA-Enterprise'; 4 = 'WPA-Personal'; 5 = 'WPA-None'; 6 = 'WPA2-Enterprise'; 7 = 'WPA2-Personal'
        8 = 'WPA3-Enterprise 192 Bits'; 9 = 'WPA3-Personal'; 10 = 'OWE'; 11 = 'WPA3-Enterprise' }
    $ciphers = @{ 0 = 'None'; 1 = 'WEP'; 2 = 'TKIP'; 4 = 'CCMP'; 5 = 'WEP'; 8 = 'GCMP'; 9 = 'GCMP-256'; 10 = 'CCMP-256'; 257 = 'WEP' }
    $ssid = Format-CleanText ([Text.Encoding]::UTF8.GetString($Raw, 524, [Math]::Min(32, [BitConverter]::ToInt32($Raw, 520))))
    if ($ssid -eq '') { $ssid = $null }
    $security = $kinds[[BitConverter]::ToInt32($Raw, 596)]
    $cipher = $ciphers[[BitConverter]::ToInt32($Raw, 600)]
    # Most networks with a WEP password say "Open" here.
    if ($cipher -eq 'WEP') { $security = 'WEP' }
    return @{ ssid = $ssid; security = $security; cipher = $cipher
        signal = [BitConverter]::ToInt32($Raw, 576); rssi = $null; noise = $null; channel = $null; band = $null; phy = $null; rateMbps = $null }
}

Invoke-Section 'Network connection' {
    # (dns and shares stay null when Windows gives no answer: the report says that they were not checked.)
    $cfgs = @(); $answer = $false
    try { $cfgs = @(Get-Wmi 'Win32_NetworkAdapterConfiguration' 'root\cimv2' 'IPEnabled=True'); $answer = $true } catch {}
    # The connections with a way to the internet: the first one is in use. A VPN can come before the
    # Wi-Fi it goes through (one that shows 0.0.0.0 as its gateway is left out).
    $onWifi = $false
    try {
        $gw = @($cfgs | Where-Object { @(@($_.DefaultIPGateway) -notmatch '^(|0\.0\.0\.0|::)$').Count -gt 0 } | Sort-Object { if ($null -ne $_.IPConnectionMetric) { [int]$_.IPConnectionMetric } else { 9999 } })
        foreach ($c in $gw) {
            $nic = $null
            try { $nic = @(Get-Wmi 'Win32_NetworkAdapter' 'root\cimv2' ("DeviceID='" + $c.Index + "'"))[0] } catch {}
            $conn = ''
            $desc = "$($c.Description)"
            if ($nic) { $conn = "$($nic.NetConnectionID)".Trim(); $desc = "$($nic.Name) $($nic.AdapterType)" }
            if (("$conn $desc") -match 'Wi-?Fi|Wireless|WLAN|802\.11') { $name = 'Wi-Fi'; $onWifi = $true }
            elseif ($conn -match '^Ethernet( \d+)?$') { $name = 'Ethernet' }
            elseif ($conn -ne '') { $name = Format-CleanText $conn }
            else { $name = Format-CleanText $desc }
            if (-not $network.active -and $name -ne '') { $network.active = $name }
        }
    } catch {}
    # DNS servers in use, and those typed in by hand (not handed out by the router).
    try {
        $servers = New-Object System.Collections.ArrayList
        foreach ($c in $cfgs) { foreach ($s in @($c.DNSServerSearchOrder)) { Add-Unique $servers "$s" 20 } }
        $manual = New-Object System.Collections.ArrayList
        # Only of the connections in use: addresses stay behind on cards that are off or gone.
        foreach ($c in @($cfgs | Where-Object { $_.SettingID })) {
            $own = New-Object System.Collections.ArrayList
            foreach ($base in @('Tcpip', 'Tcpip6')) {
                $key = 'HKLM:\SYSTEM\CurrentControlSet\Services\' + $base + '\Parameters\Interfaces\' + $c.SettingID
                # NameServer is set for the network card, ProfileNameServer for one network (Windows 11).
                foreach ($n in @('NameServer', 'ProfileNameServer')) {
                    foreach ($s in @("$(Get-RegValue $key $n)" -split '[,\s;]+')) { Add-Unique $own $s 20 }
                }
            }
            if ($own.Count -eq 0) { continue }
            # A VPN writes its own addresses there, for the card it adds (not a part of the PC: ROOT\ or SWD\).
            $part = ''
            try { $part = "$(@(Get-Wmi 'Win32_NetworkAdapter' 'root\cimv2' ("DeviceID='" + $c.Index + "'"))[0].PNPDeviceID)" } catch {}
            if ($part -match '^(ROOT|SWD)\\') { continue }
            foreach ($s in $own) { Add-Unique $manual $s 20 }
        }
        if ($answer) { $network.dns = @{ servers = @($servers); manual = @($manual) } }
    } catch {}
    # The Wi-Fi in use, also under a VPN (not beside a cable). Windows 11 can refuse while location is off.
    if ($onWifi -and $network.active -ne 'Ethernet') {
        try {
            $code = [uint32]0
            $raw = [QacCoreNative]::WifiConnection([ref]$code)
            if ($raw) { $network.wifi = Read-WifiConnection $raw }
            elseif ($code -eq 5) { $network.wifiBlocked = 'location' }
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
        $signedIn = $false
        $acct = $h + '\Software\Microsoft\OneDrive\Accounts'
        if (Test-Path -LiteralPath $acct -ErrorAction SilentlyContinue) {
            foreach ($a in @(Get-ChildItem -LiteralPath $acct -ErrorAction SilentlyContinue)) {
                if ((Get-ItemProperty -LiteralPath $a.PSPath -ErrorAction SilentlyContinue).UserFolder) { $signedIn = $true; $oneDrive = $true }
            }
        }
        # The folders can stay inside OneDrive's after signing out of it: then nothing is copied.
        if (-not $signedIn) { continue }
        $usf = Get-ItemProperty -LiteralPath ($h + '\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders') -ErrorAction SilentlyContinue
        if ($usf -and ("$($usf.Personal)" -match 'OneDrive' -or "$($usf.Desktop)" -match 'OneDrive')) { $folderBackup = $true }
    }
    $backup.oneDriveSignedIn = $oneDrive
    $backup.oneDriveFolderBackup = $folderBackup
    # File History: whether an account has it set up, whether it is still on, and up to when it has
    # saved the files. Of several accounts: one where it is on, with the latest save. Nothing is saved when
    # Windows gives no answer: the report says that it was not checked.
    $fh = $null
    try {
        foreach ($pr in @(Get-Wmi 'Win32_UserProfile')) {
            if ($pr.Special -or -not $pr.LocalPath) { continue }
            # (Not Join-Path: it gives nothing for an account whose drive is gone, and that would end the loop.)
            $cfg = "$($pr.LocalPath)\AppData\Local\Microsoft\Windows\FileHistory\Configuration\Config1.xml"
            if (-not (Test-Path -LiteralPath $cfg -ErrorAction SilentlyContinue)) { continue }
            $on = ("$(Get-Content -LiteralPath $cfg -TotalCount 500 -ErrorAction SilentlyContinue)" -notmatch '<DPStatus>\s*disabled\s*<')
            $saved = Get-RegValue ('Registry::HKEY_USERS\' + $pr.SID + '\Software\Microsoft\Windows\CurrentVersion\FileHistory') 'ProtectedUpToTime'
            $last = $null
            try { $last = ConvertTo-IsoDate ([DateTime]::FromFileTimeUtc([int64]$saved)) } catch {}
            if (-not $fh -or ($on -and -not $fh.on) -or ($on -eq $fh.on -and "$last" -gt "$($fh.last)")) { $fh = @{ on = $on; last = $last } }
        }
        $backup.fileHistoryConfigured = [bool]$fh
        if ($fh) { $backup.fileHistoryOn = $fh.on; $backup.fileHistoryLast = $fh.last }
    } catch {}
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
            $p = Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction SilentlyContinue
            if ($p -and ($p.UpgEx -or $p.RedReason)) { $ind += @{ key = $k.PSChildName; upgEx = "$($p.UpgEx)"; redReason = "$($p.RedReason)" } }
        }
    }
    $win11.indicators = $ind
}

# ----------------------------------------------------------------- output --

# The saved check keeps the shape the app's History has always read (schema, phase and visit stay).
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
    visit = @{ owner = $null; nickname = $null; notes = @() }
    errors = @($script:Errors)
}

Send-Ui @{ t = 'step'; name = 'Saving' }
# One check saved as the file the app asked for (written whole, then moved into place).
$tmp = $ScanFile + '.tmp'
try {
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($ScanFile))
    [IO.File]::WriteAllText($tmp, (ConvertTo-QacCoreJson $result), $Utf8)
    if ([IO.File]::Exists($ScanFile)) { [IO.File]::Delete($ScanFile) }
    [IO.File]::Move($tmp, $ScanFile)
} catch {
    try { if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) } } catch {}
    Send-Ui @{ t = 'fatal'; message = ('It could not be written to ' + $ScanFile + ' (' + $_.Exception.Message + ').') }
    exit 1
}
Send-Ui @{ t = 'done'; file = $ScanFile }
exit 0
