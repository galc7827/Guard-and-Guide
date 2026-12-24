# Guard & Guide: Dell and HP driver and BIOS updates, run by the update step.
[CmdletBinding()]
param()

# Only fixed, signed vendor tools may run. This script deliberately has no
# caller-supplied executable, arguments, URL, catalogue, or output path.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
$script:VendorProcessDeadlineSeconds = 600
$script:VendorApplyNoticeSeconds = 600
$script:SafetyHaltCode = 70
$script:ApplyAttempted = $false
# Set only by Invoke-VendorProcess when a read-only scan was stopped at its
# fixed deadline and is proven gone. Reset on every call, so a caller that
# ignores it still treats the stop as uncertain (the firmware safety halt).
$script:ScanStoppedCleanly = $false

# The pinned installers (the only network downloads in this script): Dell
# Command | Update, and the Microsoft .NET Desktop Runtime that version of it
# needs (10.0.8 or later). To bump one: take its version, InstallerUrl and
# InstallerSha256 from the public winget-pkgs manifest (Dell.CommandUpdate,
# Microsoft.DotNet.DesktopRuntime.10), then update these values and the tests
# together. Never point them at another host. The silent arguments are the
# makers' own, each one fixed quote-free string (ProcessStartInfo.Arguments is
# used verbatim). Unverified on a real Dell PC.
$script:DellToolPinnedVersion = '5.7.2'
$script:DotNetMinimumVersion = '10.0.8'
$script:DellToolInstallers = @{
    Dell = @{
        Host = 'dl.dell.com'
        Url = 'https://dl.dell.com/FOLDER15013494M/2/Dell-Command-Update-for-Win32_WYJ59_WIN64_5.7.2_A00.EXE'
        Sha256 = '5C20E1A352FDBC0A9759504DB37C7B8C694F4024F5F5313C5130C0959BE8D484'
        Arguments = '/passthrough /S /V/quiet /V/norestart'
    }
    Microsoft = @{
        Host = 'download.microsoft.com'
        Url = 'https://download.microsoft.com/download/91e2a7be-db21-4df0-be3e-56aa8b96af02/5fe82fec-2fb4-4a85-871a-859550d33f4c/windowsdesktop-runtime-10.0.16-win-x64.exe'
        Sha256 = 'CB64D47D25E65B95D9A33ACACABC8742BF432DB2CC687E0642765566FC3A3FD3'
        Arguments = '/install /quiet /norestart'
    }
}
$script:DellToolMaxBytes = 250MB
$script:DellToolInstallDeadlineSeconds = 900

function Write-DriverStep {
    param(
        [ValidateSet('running', 'ready', 'done', 'bypassed', 'attention')][string]$State,
        [ValidateLength(1, 180)][string]$Message,
        [bool]$RestartRequired = $false
    )
    $payload = [ordered]@{
        marker = 'QAC_CORE_STEP_PROGRESS'
        key = 'vendor_drivers'
        state = $State
        message = $Message
        progress = $null
        restart_required = $RestartRequired
    }
    [Console]::Out.WriteLine('@@QAC_CORE_STEP@@' + ($payload | ConvertTo-Json -Compress))
}

function Get-CurrentVendor {
    $computer = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
    $manufacturer = [string]$computer.Manufacturer
    if ($manufacturer -match '\A\s*Dell(?: Inc\.)?\s*\z') { return 'Dell' }
    if ($manufacturer -match '\A\s*Lenovo\s*\z') { return 'Lenovo' }
    if ($manufacturer -match '\A\s*(?:HP|Hewlett-Packard)\s*\z') { return 'HP' }
    if ($manufacturer -match '\A\s*Microsoft Corporation\s*\z') { return 'Surface' }
    return 'Unknown'
}

function Test-SafePathComponents {
    param([Parameter(Mandatory=$true)][string]$Path)
    $full = [IO.Path]::GetFullPath($Path)
    if ($full -notmatch '\A[A-Za-z]:\\') { return $false }
    $root = [IO.Path]::GetPathRoot($full)
    $cursor = $root
    foreach ($part in $full.Substring($root.Length).Split('\')) {
        if ([string]::IsNullOrWhiteSpace($part)) { return $false }
        $cursor = Join-Path $cursor $part
        $item = Get-Item -LiteralPath $cursor -Force -ErrorAction SilentlyContinue
        if ($null -eq $item -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { return $false }
    }
    return $true
}

function Get-PathAcl {
    param([Parameter(Mandatory=$true)][string]$Path)
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if ($item -is [IO.DirectoryInfo]) { return [IO.Directory]::GetAccessControl($Path) }
    if ($item -is [IO.FileInfo]) { return [IO.File]::GetAccessControl($Path) }
    throw 'Unsupported vendor installation tree item.'
}

function Test-ProtectedDirectoryAcl {
    param([Parameter(Mandatory=$true)][string]$Directory)
    # HPIA's WinGet manifest installs to C:\SWSetup\HPImageAssistant, not to
    # Program Files. Treat that exact location as protected only when its DACL
    # and every existing parent have no non-admin write/delete authority.
    $trusted = @('S-1-5-18', 'S-1-5-32-544', 'S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464')
    $genericWriteMask = [int64]0x50000000 # GENERIC_WRITE or GENERIC_ALL
    $writeMask = $genericWriteMask -bor [int64](
        [Security.AccessControl.FileSystemRights]::WriteData -bor
        [Security.AccessControl.FileSystemRights]::AppendData -bor
        [Security.AccessControl.FileSystemRights]::WriteExtendedAttributes -bor
        [Security.AccessControl.FileSystemRights]::WriteAttributes -bor
        [Security.AccessControl.FileSystemRights]::Delete -bor
        [Security.AccessControl.FileSystemRights]::DeleteSubdirectoriesAndFiles -bor
        [Security.AccessControl.FileSystemRights]::ChangePermissions -bor
        [Security.AccessControl.FileSystemRights]::TakeOwnership
    )
    $protectedLeaf = [IO.Path]::GetFullPath($Directory).TrimEnd('\')
    $cursor = $protectedLeaf
    while ($cursor -and $cursor.Length -ge 3) {
        $acl = Get-PathAcl $cursor
        try { $ownerSid = $acl.GetOwner([Security.Principal.SecurityIdentifier]).Value } catch { return $false }
        if ($ownerSid -notin $trusted) { return $false }
        foreach ($rule in $acl.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier])) {
            if ($rule.AccessControlType -ne [Security.AccessControl.AccessControlType]::Allow) { continue }
            if ($rule.PropagationFlags -band [Security.AccessControl.PropagationFlags]::InheritOnly) { continue }
            if ($rule.IdentityReference.Value -in $trusted) { continue }
            $relevantMask = if ($cursor -eq $protectedLeaf) {
                $writeMask
            } else {
                # Creating a *different* sibling in C:\ does not permit replacing
                # this fixed existing path; deleting children or changing its DACL does.
                $genericWriteMask -bor [int64](
                    [Security.AccessControl.FileSystemRights]::Delete -bor
                    [Security.AccessControl.FileSystemRights]::DeleteSubdirectoriesAndFiles -bor
                    [Security.AccessControl.FileSystemRights]::ChangePermissions -bor
                    [Security.AccessControl.FileSystemRights]::TakeOwnership
                )
            }
            if (([int64]$rule.FileSystemRights -band $relevantMask) -ne 0) { return $false }
        }
        $parent = [IO.Directory]::GetParent($cursor)
        if ($null -eq $parent) { break }
        $cursor = $parent.FullName
    }
    return $true
}

function Test-ProtectedTreeItemAcl {
    param([Parameter(Mandatory=$true)][string]$Path)
    # Every existing loadable support file has its own owner/DACL. A protected
    # parent does not protect an independently writable DLL or executable.
    $trusted = @('S-1-5-18', 'S-1-5-32-544', 'S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464')
    $writeMask = [int64]0x50000000 -bor [int64](
        [Security.AccessControl.FileSystemRights]::WriteData -bor
        [Security.AccessControl.FileSystemRights]::AppendData -bor
        [Security.AccessControl.FileSystemRights]::WriteExtendedAttributes -bor
        [Security.AccessControl.FileSystemRights]::WriteAttributes -bor
        [Security.AccessControl.FileSystemRights]::Delete -bor
        [Security.AccessControl.FileSystemRights]::DeleteSubdirectoriesAndFiles -bor
        [Security.AccessControl.FileSystemRights]::ChangePermissions -bor
        [Security.AccessControl.FileSystemRights]::TakeOwnership
    )
    $acl = Get-PathAcl $Path
    try { $ownerSid = $acl.GetOwner([Security.Principal.SecurityIdentifier]).Value } catch { return $false }
    if ($ownerSid -notin $trusted) { return $false }
    foreach ($rule in $acl.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier])) {
        if ($rule.AccessControlType -ne [Security.AccessControl.AccessControlType]::Allow) { continue }
        if ($rule.PropagationFlags -band [Security.AccessControl.PropagationFlags]::InheritOnly) { continue }
        if ($rule.IdentityReference.Value -in $trusted) { continue }
        if (([int64]$rule.FileSystemRights -band $writeMask) -ne 0) { return $false }
    }
    return $true
}

function Test-ProtectedVendorTree {
    param([Parameter(Mandatory=$true)][string]$Directory)
    # Enumerate lazily, fail closed on an unexpectedly large/changing tree,
    # and never follow a reparse point. Check all files, not just DLL suffixes:
    # vendor binaries can load helpers, configs, and native image resources.
    $root = [IO.Path]::GetFullPath($Directory).TrimEnd('\')
    if (-not (Test-SafePathComponents $root)) { return $false }
    if (-not (Test-ProtectedDirectoryAcl $root)) { return $false }
    $pending = New-Object 'System.Collections.Generic.Queue[string]'
    $pending.Enqueue($root)
    $count = 0
    $clock = [Diagnostics.Stopwatch]::StartNew()
    try {
        while ($pending.Count -gt 0) {
            $directory = $pending.Dequeue()
            foreach ($entryPath in [IO.Directory]::EnumerateFileSystemEntries($directory)) {
                $count++
                if ($count -gt 4096 -or $clock.Elapsed.TotalSeconds -gt 30 -or $entryPath.Length -gt 1024) { return $false }
                $entry = Get-Item -LiteralPath $entryPath -Force -ErrorAction Stop
                if ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) { return $false }
                if ($entry -isnot [IO.DirectoryInfo] -and $entry -isnot [IO.FileInfo]) { return $false }
                if (-not (Test-ProtectedTreeItemAcl $entry.FullName)) { return $false }
                if ($entry -is [IO.DirectoryInfo]) { $pending.Enqueue($entry.FullName) }
            }
        }
    } catch { return $false }
    return $true
}

function Resolve-VendorExecutable {
    param([ValidateSet('Dell', 'HP')][string]$Vendor)
    $relative = switch ($Vendor) {
        'Dell' { 'Dell\CommandUpdate\dcu-cli.exe' }
        'HP' { 'HP\HP Image Assistant\HPImageAssistant.exe' }
    }
    $roots = @(
        [Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFiles),
        [Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFilesX86)
    ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique
    foreach ($reportedRoot in $roots) {
        $root = [IO.Path]::GetFullPath($reportedRoot).TrimEnd('\')
        if ($root -notmatch '\A[A-Za-z]:\\') { continue }
        $candidate = [IO.Path]::GetFullPath((Join-Path $root $relative))
        if (-not $candidate.StartsWith($root + '\', [StringComparison]::OrdinalIgnoreCase)) { continue }
        if ((Test-Path -LiteralPath $candidate -PathType Leaf) -and
            (Test-SafePathComponents $candidate) -and
            (Test-ProtectedDirectoryAcl (Split-Path -Parent $candidate))) {
            return $candidate
        }
    }
    if ($Vendor -eq 'HP') {
        $candidate = 'C:\SWSetup\HPImageAssistant\HPImageAssistant.exe'
        if ((Test-Path -LiteralPath $candidate -PathType Leaf) -and
            (Test-SafePathComponents $candidate) -and
            (Test-ProtectedDirectoryAcl (Split-Path -Parent $candidate))) {
            return $candidate
        }
    }
    return $null
}

function Assert-TrustedVendorExecutable {
    param([ValidateSet('Dell', 'HP')][string]$Vendor, [Parameter(Mandatory=$true)][string]$Path)
    if (-not (Test-SafePathComponents $Path)) { throw 'The vendor executable path changed or contains a reparse point.' }
    if (-not (Test-ProtectedDirectoryAcl (Split-Path -Parent $Path))) { throw 'The vendor directory is no longer protected.' }
    if (-not (Test-ProtectedVendorTree (Split-Path -Parent $Path))) { throw 'A vendor support file or directory is not protected.' }
    Assert-VendorSignature -Vendor $Vendor -Path $Path
}

function Assert-VendorSignature {
    # Shared by the installed tool check and the check of the pinned installers.
    param([ValidateSet('Dell', 'HP', 'Microsoft')][string]$Vendor, [Parameter(Mandatory=$true)][string]$Path)
    $signature = Get-AuthenticodeSignature -LiteralPath $Path -ErrorAction Stop
    if ($signature.Status -ne [Management.Automation.SignatureStatus]::Valid -or $null -eq $signature.SignerCertificate) {
        throw 'The vendor executable has no valid Authenticode signature.'
    }
    $subject = [string]$signature.SignerCertificate.Subject
    $organization = switch ($Vendor) {
        'Dell' { 'Dell Inc\.|Dell Technologies Inc\.' }
        'HP' { 'HP Inc\.|Hewlett-Packard Company' }
        'Microsoft' { 'Microsoft Corporation' }
    }
    if ($subject -notmatch "(?:^|,\s*)O=(?:$organization)(?:,|$)") {
        throw 'The vendor executable signer does not match the detected manufacturer.'
    }
    # Installed vendor tools outlive their short-lived signing certificates.
    # Get-AuthenticodeSignature only reports Valid for an expired certificate
    # when a trusted timestamp proves it signed in time, so expiry is not
    # rechecked here; this chain adds the code-signing usage and revocation.
    $chain = New-Object Security.Cryptography.X509Certificates.X509Chain
    try {
        $chain.ChainPolicy.RevocationMode = [Security.Cryptography.X509Certificates.X509RevocationMode]::Online
        $chain.ChainPolicy.RevocationFlag = [Security.Cryptography.X509Certificates.X509RevocationFlag]::EntireChain
        $chain.ChainPolicy.VerificationFlags = [Security.Cryptography.X509Certificates.X509VerificationFlags]::IgnoreNotTimeValid -bor
            [Security.Cryptography.X509Certificates.X509VerificationFlags]::IgnoreCtlNotTimeValid
        $chain.ChainPolicy.UrlRetrievalTimeout = [TimeSpan]::FromSeconds(10)
        [void]$chain.ChainPolicy.ApplicationPolicy.Add((New-Object Security.Cryptography.Oid '1.3.6.1.5.5.7.3.3'))
        if (-not $chain.Build($signature.SignerCertificate)) { throw 'The vendor code-signing certificate chain is not valid.' }
    } finally { $chain.Dispose() }
}

function Test-DellSupportedVersion {
    param([Parameter(Mandatory=$true)][string]$Path)
    # The fixed one-shot arguments below are the documented Dell Command |
    # Update 5.x interface. Do not use them against an older installed CLI.
    $file = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    return ($file.VersionInfo.FileMajorPart -eq 5)
}

function Test-HpSupportedVersion {
    param([Parameter(Mandatory=$true)][string]$Path)
    $file = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    return ($file.VersionInfo.FileMajorPart -eq 5)
}

function Get-OsBitLockerProtection {
    # A missing, inaccessible, or indeterminate OS volume is not evidence that
    # BIOS can be flashed safely. Never change protection or recovery policy.
    try {
        $operatingSystem = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
        $drive = [string]$operatingSystem.SystemDrive
        if ($drive -notmatch '\A[A-Za-z]:\z') { return 'Unknown' }
        $volume = @(Get-CimInstance -Namespace 'root/CIMV2/Security/MicrosoftVolumeEncryption' -ClassName Win32_EncryptableVolume -Filter "DriveLetter='$drive'" -ErrorAction Stop)
        if ($volume.Count -ne 1) { return 'Unknown' }
        $result = Invoke-CimMethod -InputObject $volume[0] -MethodName GetProtectionStatus -ErrorAction Stop
        if ([int]$result.ReturnValue -ne 0) { return 'Unknown' }
        if ([int]$result.ProtectionStatus -eq 0) { return 'Off' }
        if ([int]$result.ProtectionStatus -eq 1) { return 'On' }
    } catch { }
    return 'Unknown'
}

function Get-VendorPower {
    # 'unplugged' unless mains power is confirmed: nothing is installed then.
    # 'battery' when it is under half full or not known: enough for drivers, not
    # for BIOS or firmware. Otherwise 'ready'. Dell still performs its own
    # model-specific BIOS checks.
    try {
        if (-not ('WtsVendorPowerStatus' -as [type])) {
            Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
[StructLayout(LayoutKind.Sequential)]
public struct WtsVendorPowerStatus {
    public byte ACLineStatus;
    public byte BatteryFlag;
    public byte BatteryLifePercent;
    public byte SystemStatusFlag;
    public uint BatteryLifeTime;
    public uint BatteryFullLifeTime;
}
public static class WtsVendorPower {
    [DllImport("kernel32.dll", SetLastError=true)]
    public static extern bool GetSystemPowerStatus(out WtsVendorPowerStatus status);
}
'@ -ErrorAction Stop | Out-Null
        }
        $status = New-Object WtsVendorPowerStatus
        if (-not [WtsVendorPower]::GetSystemPowerStatus([ref]$status)) { return 'unplugged' }
        if ($status.ACLineStatus -ne 1) { return 'unplugged' }
        if ($status.BatteryFlag -eq 128) { return 'ready' } # No battery (desktop).
        if ($status.BatteryFlag -eq 255 -or $status.BatteryLifePercent -eq 255) { return 'battery' }
        if ($status.BatteryLifePercent -lt 50) { return 'battery' }
        return 'ready'
    } catch { return 'unplugged' }
}

function Get-VendorProcessLabel {
    param([Parameter(Mandatory=$true)][string]$Path)
    # The wording must name the tool that is actually running (Dell or HP).
    if ([IO.Path]::GetFileName($Path) -eq 'HPImageAssistant.exe') { return 'HP' }
    return 'Dell'
}

function Get-VendorWorkText {
    # The update window goes by the last line: when it names BIOS or firmware, one
    # may still be at work, so nothing offers a restart. Progress lines therefore
    # use these words while an install that can include one runs, and never else.
    if ($script:ApplyAttempted) { return 'BIOS, firmware or driver updates' }
    return 'driver updates'
}

function Wait-ForPossibleVendorProcess {
    param([Parameter(Mandatory=$true)][string]$Path)
    $imageName = [IO.Path]::GetFileName($Path)
    if ($imageName -notin @('dcu-cli.exe', 'HPImageAssistant.exe')) {
        throw 'The vendor process image is not approved.'
    }
    $vendorLabel = Get-VendorProcessLabel -Path $Path
    # A start may fail after native creation. On that ambiguity, hold the
    # servicing lease until the exact CLI image is no longer visible; the final
    # result remains a safety halt because broker completion is not proven.
    $notified = $false
    while ($true) {
        try {
            $matching = @(Get-CimInstance -ClassName Win32_Process -Filter "Name = '$imageName'" -OperationTimeoutSec 5 -ErrorAction Stop)
            # Any same-name process with an unreadable image path is unknown,
            # not evidence that this firmware-capable vendor CLI has stopped.
            if ($matching.Count -eq 0) { return }
        } catch {
            # An unreadable process table cannot establish that firmware stopped.
        }
        if (-not $notified) {
            try {
                Write-DriverStep -State 'running' -Message "Making sure that the $vendorLabel $(Get-VendorWorkText) have ended. Leave the PC on and plugged in."
            } catch { }
            $notified = $true
        }
        Start-Sleep -Seconds 2
    }
}

function Test-VendorImageStopped {
    # One bounded, read-only check that no process with the approved vendor
    # image name remains. A query that fails or times out proves nothing.
    param([Parameter(Mandatory=$true)][string]$Path)
    $imageName = [IO.Path]::GetFileName($Path)
    if ($imageName -notin @('dcu-cli.exe', 'HPImageAssistant.exe')) { return $false }
    try {
        $matching = @(Get-CimInstance -ClassName Win32_Process -Filter "Name = '$imageName'" -OperationTimeoutSec 5 -ErrorAction Stop)
        return ($matching.Count -eq 0)
    } catch {
        return $false
    }
}

function Invoke-VendorProcess {
    param([Parameter(Mandatory=$true)][string]$Path, [Parameter(Mandatory=$true)][string[]]$Arguments, [switch]$Apply)
    $script:ScanStoppedCleanly = $false
    $deadlineReached = $false
    $process = $null
    $started = [Diagnostics.Stopwatch]::StartNew()
    try {
        # Started directly: a program without administrator rights can change what
        # Windows' file types start.
        $info = New-Object Diagnostics.ProcessStartInfo
        $info.FileName = $Path
        $info.Arguments = $Arguments -join ' '
        $info.WorkingDirectory = Split-Path -Parent $Path
        $info.UseShellExecute = $false
        $info.CreateNoWindow = $true
        $process = [Diagnostics.Process]::Start($info)
    } catch {
        if ($Apply) { Wait-ForPossibleVendorProcess -Path $Path }
        return $script:SafetyHaltCode
    }
    if ($null -eq $process) {
        if ($Apply) { Wait-ForPossibleVendorProcess -Path $Path }
        return $script:SafetyHaltCode
    }
    $noticeShown = $false
    while ($true) {
        try {
            if ($process.WaitForExit(1000)) { return [int]$process.ExitCode }
        } catch {
            if (-not $Apply) { break }
            try {
                if ($process.HasExited) { return [int]$process.ExitCode }
            } catch { }
            # Firmware may still be active. Never terminate it or release this
            # wrapper's lease because a native handle became suspect.
            Start-Sleep -Seconds 2
        }
        if ($Apply) {
            if (-not $noticeShown -and $started.Elapsed.TotalSeconds -ge $script:VendorApplyNoticeSeconds) {
                try {
                    Write-DriverStep -State 'running' -Message "Still installing $(Get-VendorProcessLabel -Path $Path) $(Get-VendorWorkText). This can take a while: leave the PC on and plugged in."
                } catch { }
                $noticeShown = $true
            }
            continue
        }
        if ($started.Elapsed.TotalSeconds -ge $script:VendorProcessDeadlineSeconds) {
            $deadlineReached = $true
            break
        }
    }
    # Only read-only scans may be stopped at their fixed deadline.
    try { $process.Kill() } catch { }
    $exited = $false
    try { $exited = [bool]$process.WaitForExit(10000) } catch { }
    # A scan counts as cleanly stopped only when it reached the fixed deadline
    # (not a handle error), the stop was confirmed, and no process with the
    # approved image name remains. The result is still the halt code.
    if (-not $Apply -and $deadlineReached -and $exited -and (Test-VendorImageStopped -Path $Path)) {
        $script:ScanStoppedCleanly = $true
    }
    return $script:SafetyHaltCode
}

function Get-PendingRestart {
    foreach ($path in @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending',
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired'
    )) {
        if (Test-Path -LiteralPath $path) { return $true }
    }
    return $false
}

function Invoke-LenovoProvider {
    # The helper is part of the checksummed update files, never resolved from
    # PSModulePath, a working directory, a profile, or caller input. It alone
    # acquires the fixed signed provider after protected-cache verification.
    $helper = Join-Path $PSScriptRoot 'lenovo_client_update.ps1'
    if (-not (Test-Path -LiteralPath $helper -PathType Leaf)) {
        throw 'The packaged Lenovo adapter is missing.'
    }
    . $helper
    $result = @(Invoke-LenovoClientUpdate)
    if ($result.Count -ne 1 -or $result[0] -isnot [int] -or $result[0] -notin @(0, 2, 70)) {
        throw 'The Lenovo adapter returned an unconfirmed result.'
    }
    return $result[0]
}

function Get-VendorFirmwareHold {
    # What keeps BIOS and firmware from being installed now, or $null. Drivers
    # need only the plug. Encryption comes first: the others pass by themselves.
    if ((Get-OsBitLockerProtection) -ne 'Off') { return 'encryption' }
    if (Get-PendingRestart) { return 'restart' }
    $power = Get-VendorPower
    if ($power -ne 'ready') { return $power }
    return $null
}

function Get-DellScanArguments {
    param(
        [Parameter(Mandatory=$true)][ValidatePattern('\A[a-z,]{1,40}\z')][string]$Types,
        [string]$ReportDirectory
    )
    $arguments = @('/scan', "-updateType=$Types", '-silent')
    if (-not [string]::IsNullOrEmpty($ReportDirectory)) {
        # The arguments are joined without quoting, so the report folder must be a
        # space-free, quote-free local path.
        if ($ReportDirectory -notmatch '\A[A-Za-z]:\\[^\s"]+\z') { throw 'The Dell report folder is not an approved space-free path.' }
        # Dell's guide asks for the path of an .xml file, not a folder.
        $arguments += "-report=$ReportDirectory\DCUApplicableUpdates.xml"
    }
    return $arguments
}

function Get-HpArguments {
    # HP's tool writes its reports to this private folder, and downloads and runs
    # HP's installers there. Without it, it would use the person's own Downloads
    # folder, where any program of theirs can change them.
    param(
        [Parameter(Mandatory=$true)][string]$Path,
        [Parameter(Mandatory=$true)][string]$Category,
        [Parameter(Mandatory=$true)][string]$Directory,
        [switch]$Install
    )
    $arguments = @('/Operation:Analyze', "/Category:$Category", '/Selection:All', '/Silent', '/Wait:0',
        "/ReportFolder:$Directory", "/SoftPaqDownloadFolder:$Directory")
    $arguments += if ($Install) { @('/InstallType:AutoInstallable', '/Action:Install', '/AutoCleanup') } else { @('/Action:List') }
    # Since 5.1.11 the tool answers 4104, not its usual codes, on a Windows version
    # HP has no list for, unless told not to. An older one does not know the option.
    if ((Get-VendorToolVersion -Path $Path) -ge [version]'5.1.11') { $arguments += '/IgnoreGenericOsError' }
    return $arguments
}

function Complete-VendorDriversOnly {
    # The drivers are done; BIOS and firmware were held back. One more scan, which
    # installs nothing, tells whether there is one at all, so nobody is told to
    # wait for an update that does not exist. Returns the exit code.
    param(
        [Parameter(Mandatory=$true)][ValidateSet('Dell', 'HP')][string]$Vendor,
        [Parameter(Mandatory=$true)][string]$Path,
        [Parameter(Mandatory=$true)][string]$Hold,
        [string]$Directory,
        [bool]$Installed
    )
    Write-DriverStep -State 'running' -Message "Looking at what else $Vendor has for this PC."
    if ($Vendor -eq 'Dell') {
        $code = (Invoke-DellScan -Path $Path -Types 'bios,firmware' -Label 'BIOS and firmware scan').Code
        $nothing = @(500)
        $tool = 'Dell Command | Update'
    } else {
        $code = Invoke-VendorProcess -Path $Path -Arguments (Get-HpArguments -Path $Path -Category 'BIOS,Firmware' -Directory $Directory)
        [Console]::Out.WriteLine(('HP BIOS and firmware scan finished with exit code {0}.' -f [int]$code))
        $nothing = @(256, 257)
        $tool = 'HP Image Assistant'
    }
    # Dell 6 and 3005: another Dell window, or Dell's own service, is at work, maybe on the BIOS.
    if (($code -eq $script:SafetyHaltCode -and -not $script:ScanStoppedCleanly) -or ($Vendor -eq 'Dell' -and $code -in @(6, 3005))) {
        Write-DriverStep -State 'attention' -Message 'Firmware update status is uncertain. Do not restart or turn off this PC. Check the vendor tool before continuing.'
        return 70
    }
    $restart = (Get-PendingRestart) -or ($Vendor -eq 'Dell' -and $code -in @(1, 5))
    $drivers = if ($Installed) { "$Vendor driver updates are installed." } else { "$Vendor found no driver updates." }
    if ($code -in $nothing -or ($code -ne 0 -and $restart)) {
        $later = if ($code -in $nothing) { '' } else { ' After the restart, run the updates again to look for BIOS updates.' }
        if ($Installed) {
            Write-DriverStep -State 'done' -RestartRequired $restart -Message ($drivers + $later)
        } elseif ($later) {
            Write-DriverStep -State 'bypassed' -RestartRequired $restart -Message ("Bypassed - $drivers" + $later)
        } else {
            Write-DriverStep -State 'bypassed' -RestartRequired $restart -Message "Bypassed - $Vendor found no updates for this PC."
        }
        return 0
    }
    $next = if ($code -ne 0) {
        "The check for $Vendor BIOS updates did not finish. Run the updates again later."
    } elseif ($Hold -eq 'restart') {
        'A BIOS or firmware update can be installed after a restart. Restart the PC, then run the updates again.'
    } elseif ($Hold -eq 'unplugged') {
        'A BIOS or firmware update needs the PC to be plugged in. Plug it in, then run the updates again.'
    } elseif ($Hold -eq 'battery') {
        'BIOS updates wait until the battery is at least half full. Leave the PC plugged in and run the updates again later.'
    } else {
        "A BIOS or firmware update is also available. To be safe with drive encryption, get it with $tool or from $Vendor's website."
    }
    Write-DriverStep -State 'attention' -RestartRequired $restart -Message "$drivers $next"
    return 2
}

function Write-VendorNotCovered {
    param([string]$Vendor)
    Write-DriverStep -State 'bypassed' -Message "Bypassed - The $Vendor update tool does not cover this model. Its drivers come through Windows Update."
}

function Write-VendorRestart {
    # Installed: only the restart that finishes it is left, so this is not a problem.
    param([string]$Vendor, [bool]$FirmwareScope)
    $text = if ($FirmwareScope) {
        "$Vendor updates are installed. Restart the PC to finish them."
    } else {
        "$Vendor driver updates are installed. Restart the PC to finish them, then run the updates again to look for BIOS updates."
    }
    Write-DriverStep -State 'done' -RestartRequired $true -Message $text
}

function Limit-StepText {
    param([string]$Text)
    if ($Text.Length -gt 180) { return ($Text.Substring(0, 177) + '...') }
    return $Text
}

function Get-DellReportRoot {
    param([ValidateSet('Dell', 'HP')][string]$Vendor = 'Dell')
    $programData = [Environment]::GetFolderPath([Environment+SpecialFolder]::CommonApplicationData)
    if ($programData -notmatch '\A[A-Za-z]:\\[^\s"]*\z' -or -not (Test-SafePathComponents $programData)) {
        throw 'The ProgramData location is unavailable or contains spaces.'
    }
    return (Join-Path $programData "QacCore$Vendor")
}

function New-DellReportSecurity {
    # SYSTEM and Administrators only: no Users, Authenticated Users or Everyone.
    $security = New-Object Security.AccessControl.DirectorySecurity
    $security.SetAccessRuleProtection($true, $false)
    $security.SetOwner((New-Object Security.Principal.SecurityIdentifier 'S-1-5-32-544'))
    $inherit = [Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit'
    foreach ($sid in @('S-1-5-18', 'S-1-5-32-544')) {
        $security.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule (
            (New-Object Security.Principal.SecurityIdentifier $sid),
            [Security.AccessControl.FileSystemRights]::FullControl, $inherit,
            [Security.AccessControl.PropagationFlags]::None, [Security.AccessControl.AccessControlType]::Allow)))
    }
    return $security
}

function Assert-DellReportFolder {
    param([Parameter(Mandatory=$true)][string]$Path)
    $owner = (Get-Acl -LiteralPath $Path).GetOwner([Security.Principal.SecurityIdentifier]).Value
    if ($owner -notin @('S-1-5-32-544', 'S-1-5-18')) { throw 'The Dell report folder has an unexpected owner.' }
    if (-not (Test-SafePathComponents $Path)) { throw 'The Dell report folder path contains a reparse point.' }
    if (-not (Test-ProtectedDirectoryAcl $Path)) { throw 'The Dell report folder is not protected.' }
}

function New-DellReportDirectory {
    # A fresh, private, space-free folder per scan under %ProgramData%\QacCoreDell.
    # Each level is created with its DACL in one call; a folder that already
    # exists with another owner, or the per-scan folder already existing, is refused.
    # The same helper makes the private Install-<guid> folder for the Dell tool installer,
    # and the one HP's tool works in (under %ProgramData%\QacCoreHP).
    param([string]$Root, [ValidateSet('Scan', 'Install')][string]$Prefix = 'Scan', [ValidateSet('Dell', 'HP')][string]$Vendor = 'Dell')
    if ([string]::IsNullOrEmpty($Root)) { $Root = Get-DellReportRoot -Vendor $Vendor }
    if (-not (Test-Path -LiteralPath $Root)) {
        [void][IO.Directory]::CreateDirectory($Root, (New-DellReportSecurity))
    }
    Assert-DellReportFolder -Path $Root
    $directory = Join-Path $Root ($Prefix + '-' + [guid]::NewGuid().ToString('N'))
    if (Test-Path -LiteralPath $directory) { throw 'The Dell report folder already exists.' }
    [void][IO.Directory]::CreateDirectory($directory, (New-DellReportSecurity))
    Assert-DellReportFolder -Path $directory
    return $directory
}

function Remove-DellReportDirectory {
    # Deletes only a per-scan folder directly under the QacCoreDell or QacCoreHP
    # root, and then the root once it is empty; never a reparse point. Best
    # effort: a leftover report is harmless private data.
    param([string]$Directory)
    try {
        if ([string]::IsNullOrEmpty($Directory)) { return }
        $full = [IO.Path]::GetFullPath($Directory)
        if ($full -notmatch '(?i)\\QacCore(?:Dell|HP)\\(?:Scan|Install)-[0-9a-f]{32}\z') { return }
        $item = Get-Item -LiteralPath $full -Force -ErrorAction Stop
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { return }
        # Read-only files too, and as much as can be when one is in use.
        Remove-Item -LiteralPath $full -Recurse -Force -ErrorAction SilentlyContinue
        [IO.Directory]::Delete((Split-Path -Parent $full))
    } catch { }
}

function ConvertTo-DellReportText {
    # Report values are untrusted. Keep only letters, digits and a few plain
    # punctuation characters (no slashes, colons or quotes, so no path or URL
    # can appear), collapse whitespace, and cap the length.
    param([string]$Value, [int]$MaxLength)
    if ($null -eq $Value) { return '' }
    $text = [regex]::Replace($Value, '\s+', ' ')
    $text = [regex]::Replace($text, "[^\p{L}\p{N} .,()&|+\-_'#]", '')
    $text = $text.Replace('|', '/')
    $text = [regex]::Replace($text, ' {2,}', ' ').Trim()
    if ($text.Length -gt $MaxLength) { $text = $text.Substring(0, $MaxLength).Trim() }
    return $text
}

function Read-DellUpdateReport {
    # Returns $null when the report is missing, ambiguous, oversized, not plain
    # XML or cannot be parsed. Otherwise returns (as one array object, so an empty
    # list is not mistaken for $null) the allowlisted fields of at most 200
    # updates. The report is untrusted and may only make a result more cautious.
    param([Parameter(Mandatory=$true)][string]$Directory)
    $stream = $null
    $reader = $null
    try {
        $folder = Get-Item -LiteralPath $Directory -Force -ErrorAction Stop
        if ($folder -isnot [IO.DirectoryInfo] -or ($folder.Attributes -band [IO.FileAttributes]::ReparsePoint)) { return $null }
        $named = Join-Path $Directory 'DCUApplicableUpdates.xml'
        $candidate = $null
        if (Test-Path -LiteralPath $named -PathType Leaf) {
            $candidate = $named
        } else {
            # Format unverified on every Dell Command | Update 5.x release: the
            # folder is fresh and private, so accept exactly one XML file in it.
            $found = @([IO.Directory]::GetFiles($Directory, '*.xml'))
            if ($found.Count -ne 1) { return $null }
            $candidate = $found[0]
        }
        $file = Get-Item -LiteralPath $candidate -Force -ErrorAction Stop
        if ($file -isnot [IO.FileInfo] -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)) { return $null }
        if ($file.Length -gt 1048576) { return $null }
        $settings = New-Object Xml.XmlReaderSettings
        $settings.DtdProcessing = [Xml.DtdProcessing]::Prohibit
        $settings.XmlResolver = $null
        $settings.MaxCharactersInDocument = 1048576
        $settings.MaxCharactersFromEntities = 1024
        $settings.IgnoreComments = $true
        $settings.IgnoreProcessingInstructions = $true
        $stream = New-Object IO.FileStream($candidate, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
        $reader = [Xml.XmlReader]::Create($stream, $settings)
        $allowed = @('release', 'name', 'type', 'category', 'urgency', 'bytes')
        $items = New-Object 'System.Collections.Generic.List[object]'
        $rootName = $null
        while ($reader.Read()) {
            if ($null -eq $rootName -and $reader.NodeType -eq [Xml.XmlNodeType]::Element) { $rootName = $reader.LocalName }
            if ($reader.NodeType -ne [Xml.XmlNodeType]::Element -or $reader.LocalName -ne 'update') { continue }
            if ($items.Count -ge 200) { break }
            $fields = @{}
            $sub = $reader.ReadSubtree()
            try {
                [void]$sub.Read()
                if (-not $sub.IsEmptyElement) {
                    [void]$sub.Read()
                    while ($sub.ReadState -eq [Xml.ReadState]::Interactive -and
                           -not ($sub.NodeType -eq [Xml.XmlNodeType]::EndElement -and $sub.Depth -eq 0)) {
                        if ($sub.NodeType -eq [Xml.XmlNodeType]::Element) {
                            $key = $sub.LocalName.ToLowerInvariant()
                            if ($sub.Depth -eq 1 -and $key -in $allowed) {
                                $fields[$key] = $sub.ReadElementContentAsString()
                            } else {
                                $sub.Skip()
                            }
                        } else {
                            [void]$sub.Read()
                        }
                    }
                }
            } finally { $sub.Close() }
            $bytes = $null
            $rawBytes = if ($fields.ContainsKey('bytes')) { ([string]$fields['bytes']).Trim() } else { '' }
            if ($rawBytes -match '\A[0-9]{1,12}\z') {
                $parsed = [int64]$rawBytes
                if ($parsed -le 68719476736) { $bytes = $parsed }
            }
            $name = ConvertTo-DellReportText -Value $fields['name'] -MaxLength 80
            if ([string]::IsNullOrEmpty($name)) { $name = 'unnamed update' }
            $items.Add([pscustomobject]@{
                Release = (ConvertTo-DellReportText -Value $fields['release'] -MaxLength 24)
                Name = $name
                Type = (ConvertTo-DellReportText -Value $fields['type'] -MaxLength 24)
                Category = (ConvertTo-DellReportText -Value $fields['category'] -MaxLength 24)
                Urgency = (ConvertTo-DellReportText -Value $fields['urgency'] -MaxLength 24)
                Bytes = $bytes
            })
        }
        # An empty list is believed only in the one expected layout; any other
        # layout is "unreadable" so it can never block an install.
        if ($items.Count -eq 0 -and -not ($rootName -ceq 'updates' -and [IO.Path]::GetFileName($candidate) -ieq 'DCUApplicableUpdates.xml')) { return $null }
        return ,@($items.ToArray())
    } catch {
        return $null
    } finally {
        if ($null -ne $reader) { try { $reader.Close() } catch { } }
        if ($null -ne $stream) { try { $stream.Dispose() } catch { } }
    }
}

function Write-DellUpdateList {
    # Technical output only: one line per update and a total, never a path.
    param([string]$Label, [object[]]$Updates)
    $list = @($Updates)
    $shown = 0
    $total = [int64]0
    foreach ($update in $list) {
        if ($null -ne $update.Bytes) { $total += [int64]$update.Bytes }
        if ($shown -ge 40) { continue }
        $shown++
        $size = if ($null -ne $update.Bytes) { '{0} MB' -f [int64][math]::Ceiling([double]$update.Bytes / 1MB) } else { 'size unknown' }
        $kind = (@($update.Type, $update.Category) | Where-Object { $_ }) -join '/'
        [Console]::Out.WriteLine(('Dell update: {0} | {1} | {2} | {3}' -f $update.Name, $kind, $update.Urgency, $size))
    }
    if ($list.Count -gt $shown) { [Console]::Out.WriteLine(('...and {0} more.' -f ($list.Count - $shown))) }
    [Console]::Out.WriteLine(('Dell {0}: {1} updates listed, about {2} MB.' -f $Label, $list.Count, [int64][math]::Ceiling([double]$total / 1MB)))
}

function Get-DellUpdateKeys {
    param([object[]]$Updates)
    return @(@($Updates) | ForEach-Object { if ($_.Release) { 'r:' + $_.Release } else { 'n:' + $_.Name } } | Sort-Object)
}

function Get-DellNameSummary {
    param([object[]]$Updates)
    $names = @(@($Updates) | Select-Object -First 2 | ForEach-Object { $_.Name })
    $text = $names -join ', '
    if ($text.Length -gt 60) { $text = $text.Substring(0, 57) + '...' }
    return $text
}

function Invoke-DellScanWithRetry {
    # A read-only scan can be retried when another Dell Command | Update window
    # or service task is busy. Never used for an apply, never on the safety halt
    # code; the caller's existing rules decide what a still-busy result means.
    param([Parameter(Mandatory=$true)][string]$Path, [Parameter(Mandatory=$true)][string[]]$Arguments)
    $attempt = 0
    while ($true) {
        $code = Invoke-VendorProcess -Path $Path -Arguments $Arguments
        if ($code -eq $script:SafetyHaltCode -or $code -notin @(6, 3003, 3004, 3005) -or $attempt -ge 3) { return $code }
        $attempt++
        [Console]::Out.WriteLine(('Dell exit {0}: another Dell Command | Update window or task was running (busy codes: 6, 3003, 3004, 3005).' -f [int]$code))
        $busy = if ($script:ApplyAttempted) { "is still busy with $(Get-VendorWorkText) (exit $code)." } else { "is busy (exit $code); close its window." }
        Write-DriverStep -State 'running' -Message "Dell Command | Update $busy Retrying $attempt of 3."
        Start-Sleep -Seconds 60
    }
}

function Invoke-DellScan {
    # One scan with a private report folder (removed afterwards). The report is
    # read only after exit 0 and only returned as extra information.
    param(
        [Parameter(Mandatory=$true)][string]$Path,
        [Parameter(Mandatory=$true)][string]$Types,
        [Parameter(Mandatory=$true)][string]$Label,
        [switch]$NoRetry
    )
    $directory = $null
    try {
        try {
            $directory = New-DellReportDirectory
        } catch {
            $directory = $null
            [Console]::Out.WriteLine('Dell scan report folder is unavailable (could not be created or failed its owner/protection check); deciding from exit codes only.')
        }
        $arguments = @(Get-DellScanArguments -Types $Types -ReportDirectory $directory)
        $code = if ($NoRetry) {
            Invoke-VendorProcess -Path $Path -Arguments $arguments
        } else {
            Invoke-DellScanWithRetry -Path $Path -Arguments $arguments
        }
        [Console]::Out.WriteLine(('Dell {0} finished with exit code {1}.' -f $Label, [int]$code))
        $updates = $null
        if (-not [string]::IsNullOrEmpty($directory) -and [int]$code -ge 100 -and [int]$code -le 115) {
            # Possible argument error from -report: run the same read-only scan once
            # more without it. No loop, never for 0/500/6/70, never for an apply.
            [Console]::Out.WriteLine(('Dell {0} rejected its arguments (exit {1}); scanning once more without a report.' -f $Label, [int]$code))
            # The rejected run may still be closing, so a busy answer here is retried
            # like any other read-only scan (seen in the field: exit 6 right after 107
            # stopped setup with the firmware warning).
            $fallbackArguments = @(Get-DellScanArguments -Types $Types)
            $code = if ($NoRetry) {
                Invoke-VendorProcess -Path $Path -Arguments $fallbackArguments
            } else {
                Invoke-DellScanWithRetry -Path $Path -Arguments $fallbackArguments
            }
            [Console]::Out.WriteLine(('Dell {0} finished with exit code {1}.' -f $Label, [int]$code))
        } elseif ([int]$code -eq 0 -and -not [string]::IsNullOrEmpty($directory)) {
            $updates = Read-DellUpdateReport -Directory $directory
        }
        return [pscustomobject]@{ Code = [int]$code; Updates = $updates }
    } finally {
        Remove-DellReportDirectory -Directory $directory
    }
}

function Get-DellOtherUpdates {
    # Informational only: application and utility updates are never installed by
    # this step and never change its result. Only an unconfirmed stop keeps the
    # firmware halt, as for any other scan.
    param([Parameter(Mandatory=$true)][string]$Path)
    $scan = Invoke-DellScan -Path $Path -Types 'application,others' -Label 'other-updates scan' -NoRetry
    if ($scan.Code -eq $script:SafetyHaltCode -and -not $script:ScanStoppedCleanly) {
        return [pscustomobject]@{ Halt = $true; Note = $null }
    }
    $note = $null
    if ($scan.Code -eq 0 -and $null -ne $scan.Updates -and @($scan.Updates).Count -gt 0) {
        Write-DellUpdateList -Label 'other updates (not installed)' -Updates $scan.Updates
        $note = ('Dell also lists {0} other app/utility updates; not installed here.' -f @($scan.Updates).Count)
    }
    return [pscustomobject]@{ Halt = $false; Note = $note }
}

function Join-StepNote {
    param([string]$Message, [string]$Note)
    if ([string]::IsNullOrEmpty($Note)) { return $Message }
    if (($Message.Length + 1 + $Note.Length) -le 180) { return "$Message $Note" }
    return $Message
}

function Get-VendorToolVersion {
    param([Parameter(Mandatory=$true)][string]$Path)
    try {
        $info = (Get-Item -LiteralPath $Path -Force -ErrorAction Stop).VersionInfo
        return (New-Object Version ([int]$info.FileMajorPart), ([int]$info.FileMinorPart), ([int]$info.FileBuildPart), ([int]$info.FilePrivatePart))
    } catch { return $null }
}

function Test-DellToolFilePresent {
    # True when a dcu-cli.exe exists at either fixed Program Files location,
    # whether or not it passed the protection checks (never-downgrade guard).
    foreach ($folder in @([Environment+SpecialFolder]::ProgramFiles, [Environment+SpecialFolder]::ProgramFilesX86)) {
        $root = [Environment]::GetFolderPath($folder)
        if ([string]::IsNullOrWhiteSpace($root)) { continue }
        if (Test-Path -LiteralPath (Join-Path $root 'Dell\CommandUpdate\dcu-cli.exe') -PathType Leaf) { return $true }
    }
    return $false
}

function Get-InstalledEntries {
    # The programs Windows lists as installed. Each is read by itself: a damaged
    # number in any of them makes Get-ItemProperty fail for the whole list.
    foreach ($list in @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall'
    )) {
        foreach ($key in @(Get-ChildItem -LiteralPath $list -ErrorAction SilentlyContinue)) {
            [pscustomobject]@{
                Key = $key.PSChildName; Name = [string]$key.GetValue('DisplayName'); Publisher = [string]$key.GetValue('Publisher')
                Version = [string]$key.GetValue('DisplayVersion'); Msi = ($key.GetValue('WindowsInstaller') -eq 1)
            }
        }
    }
}

function Test-DellUniversalEdition {
    # The Universal edition is what Dell preinstalls on many PCs. An old one is
    # replaced (ADR-061). Fails closed: any error counts as present.
    try {
        if (@(Get-AppxPackage -AllUsers -Name 'DellInc.DellCommandUpdate*' -ErrorAction Stop).Count -gt 0) { return $true }
        return (@(Get-InstalledEntries | Where-Object { $_.Name -match 'Dell Command.*Universal' }).Count -gt 0)
    } catch { return $true }
}

function Invoke-DellMsiRemove {
    # Returns the msiexec exit code, or $null when it did not finish in time.
    # It is never stopped.
    param([Parameter(Mandatory=$true)][string]$ProductCode)
    $info = New-Object Diagnostics.ProcessStartInfo
    $info.FileName = Join-Path ([Environment]::SystemDirectory) 'msiexec.exe'
    $info.Arguments = "/x $ProductCode /qn /norestart"
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $process = [Diagnostics.Process]::Start($info)
    if ($null -eq $process -or -not $process.WaitForExit($script:DellToolInstallDeadlineSeconds * 1000)) { return $null }
    return [int]$process.ExitCode
}

function Test-DellOlderThanPinned {
    param([AllowNull()][string]$Version)
    $parsed = $null
    return ([version]::TryParse($Version, [ref]$parsed) -and $parsed -lt [version]$script:DellToolPinnedVersion)
}

function Remove-DellUniversalEdition {
    # Removes only Dell's own Universal edition: MSI entries by product code
    # (never their uninstall command text) and the Store package. Everything is
    # checked before anything is removed. Returns 'removed', 'restart',
    # 'running', 'newer' or 'failed'.
    $restart = $false
    try {
        $codes = @()
        foreach ($entry in @(Get-InstalledEntries)) {
            if ($entry.Name -notmatch '\ADell Command.*Universal') { continue }
            if ($entry.Publisher -notmatch '\ADell\b') { return 'failed' }
            # A setup wrapper entry beside the MSI one: the final check decides.
            if (-not $entry.Msi) { continue }
            if ($entry.Key -notmatch '\A\{[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}\}\z') { return 'failed' }
            if (-not (Test-DellOlderThanPinned $entry.Version)) { return 'newer' }
            $codes += $entry.Key
        }
        $provisioned = @(Get-AppxProvisionedPackage -Online -ErrorAction Stop | Where-Object { $_.DisplayName -like 'DellInc.DellCommandUpdate*' })
        $installed = @(Get-AppxPackage -AllUsers -Name 'DellInc.DellCommandUpdate*' -ErrorAction Stop)
        foreach ($package in @($provisioned) + @($installed)) {
            if (-not (Test-DellOlderThanPinned ([string]$package.Version))) { return 'newer' }
        }
        foreach ($code in $codes) {
            $exit = Invoke-DellMsiRemove -ProductCode $code
            if ($null -eq $exit -or $exit -eq 1618) { return 'running' }
            if ($exit -in @(1641, 3010)) { $restart = $true }
            elseif ($exit -notin @(0, 1605)) { return 'failed' }
        }
        foreach ($package in $provisioned) {
            [void](Remove-AppxProvisionedPackage -Online -AllUsers -PackageName $package.PackageName -ErrorAction Stop)
        }
        foreach ($package in $installed) {
            Remove-AppxPackage -AllUsers -Package $package.PackageFullName -ErrorAction Stop
        }
        if ($restart) { return 'restart' }
        if (Test-DellUniversalEdition) { return 'failed' }
        return 'removed'
    } catch {
        if ($restart) { return 'restart' }
        return 'failed'
    }
}

function Test-DotNetDesktopRuntime {
    # Read-only check; nothing is installed here. On an Arm PC the x64 runtime has
    # its own folder.
    param([string]$ProgramFiles = [Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFiles))
    try {
        foreach ($shared in @('dotnet\shared', 'dotnet\x64\shared')) {
            $base = Join-Path $ProgramFiles "$shared\Microsoft.WindowsDesktop.App"
            if (-not (Test-Path -LiteralPath $base -PathType Container)) { continue }
            foreach ($folder in [IO.Directory]::GetDirectories($base, '10.*')) {
                $version = $null
                if ([version]::TryParse([IO.Path]::GetFileName($folder), [ref]$version) -and
                    $version -ge [version]$script:DotNetMinimumVersion) { return $true }
            }
        }
        return $false
    } catch { return $false }
}

function Install-DotNetDesktopRuntime {
    # Dell Command | Update does not start without it. $true only when it is there afterwards.
    $directory = $null
    $lock = $null
    $exitCode = 0
    try {
        $directory = New-DellReportDirectory -Prefix 'Install'
        $installer = Save-DellToolInstaller -Directory $directory -Maker 'Microsoft'
        $lock = [IO.File]::Open($installer, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
        if (-not (Test-DellToolInstaller -Path $installer -Stream $lock -Maker 'Microsoft')) { return $false }
        $exitCode = Invoke-DellToolInstaller -Path $installer -Lock $lock -Maker 'Microsoft'
        [Console]::Out.WriteLine(('Microsoft .NET installer finished with exit code {0}.' -f $exitCode))
        return ($null -ne $exitCode -and (Test-DotNetDesktopRuntime))
    } catch {
        return $false
    } finally {
        if ($null -ne $lock) { try { $lock.Dispose() } catch { } }
        # An installer that may still be running owns its folder.
        if ($null -ne $exitCode) { Remove-DellReportDirectory -Directory $directory }
    }
}

function Test-DellToolRunning {
    # Bounded read-only process check; an unreadable table is treated as busy.
    try {
        $filter = "Name = 'dcu-cli.exe' OR Name = 'DellCommandUpdate.exe' OR Name = 'DellCommandUpdate-ui.exe'"
        return (@(Get-CimInstance -ClassName Win32_Process -Filter $filter -OperationTimeoutSec 5 -ErrorAction Stop).Count -gt 0)
    } catch { return $true }
}

function Remove-StaleDellInstallFolders {
    # An installer still running at its deadline leaves its private folder, and so
    # does a step that was stopped; sweep such folders (strict name, older than a
    # day, private owner/DACL, not a reparse point) at the start of the next run.
    # Best effort.
    param([ValidateSet('Dell', 'HP')][string]$Vendor = 'Dell')
    try {
        $root = Get-DellReportRoot -Vendor $Vendor
        if (-not (Test-Path -LiteralPath $root -PathType Container)) { return }
        Assert-DellReportFolder -Path $root
        foreach ($entry in @([IO.Directory]::GetDirectories($root))) {
            if ([IO.Path]::GetFileName($entry) -notmatch '\A(?:Scan|Install)-[0-9a-f]{32}\z') { continue }
            try {
                $item = Get-Item -LiteralPath $entry -Force -ErrorAction Stop
                if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
                if ($item.LastWriteTimeUtc -gt [DateTime]::UtcNow.AddDays(-1)) { continue }
                Assert-DellReportFolder -Path $entry
                Remove-DellReportDirectory -Directory $entry
            } catch { }
        }
    } catch { }
}

function Get-StreamSha256Text {
    param([Parameter(Mandatory=$true)][IO.Stream]$Stream)
    $hasher = [Security.Cryptography.SHA256]::Create()
    try {
        [void]$Stream.Seek(0, [IO.SeekOrigin]::Begin)
        return ([BitConverter]::ToString($hasher.ComputeHash($Stream)).Replace('-', ''))
    } finally { $hasher.Dispose() }
}

function Invoke-DellToolHttp {
    # The whole network layer (replaced in tests). No redirects, TLS 1.2, timeouts.
    param([Parameter(Mandatory=$true)][Uri]$Uri)
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $request = [Net.HttpWebRequest]::Create($Uri)
    $request.AllowAutoRedirect = $false
    $request.Timeout = 60000
    $request.ReadWriteTimeout = 60000
    # Dell's CDN refuses default clients with 403; a browser-style token is accepted.
    $request.UserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) Guard-and-Guide'
    return $request.GetResponse()
}

function Save-DellToolInstaller {
    # The only download: the maker's one fixed URL, https, exactly its own host, no
    # redirects, size-capped and time-limited. Throws on any problem. Saved under
    # its original file name (never DellCommandUpdate.exe, which the busy check
    # looks for).
    param([Parameter(Mandatory=$true)][string]$Directory, [ValidateSet('Dell', 'Microsoft')][string]$Maker = 'Dell')
    $pin = $script:DellToolInstallers[$Maker]
    $uri = [Uri]$pin.Url
    if ($uri.Scheme -ne 'https' -or $uri.Host -ne $pin.Host) { throw 'The Dell download address is not approved.' }
    $target = Join-Path $Directory ([IO.Path]::GetFileName($uri.AbsolutePath))
    $response = $null
    $source = $null
    $output = $null
    try {
        $response = Invoke-DellToolHttp -Uri $uri
        if ([int]$response.StatusCode -ne 200 -or $response.ResponseUri.Host -ne $pin.Host) { throw 'Dell did not return the installer directly.' }
        if ($response.ContentLength -gt $script:DellToolMaxBytes) { throw 'The Dell installer is larger than allowed.' }
        $source = $response.GetResponseStream()
        $output = New-Object IO.FileStream($target, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
        $buffer = New-Object byte[] 81920
        $total = [int64]0
        $clock = [Diagnostics.Stopwatch]::StartNew()
        while (($read = $source.Read($buffer, 0, $buffer.Length)) -gt 0) {
            $total += $read
            if ($total -gt $script:DellToolMaxBytes) { throw 'The Dell installer is larger than allowed.' }
            if ($clock.Elapsed.TotalMinutes -gt 20) { throw 'The Dell download took too long.' }
            $output.Write($buffer, 0, $read)
        }
    } finally {
        if ($null -ne $output) { $output.Dispose() }
        if ($null -ne $source) { $source.Dispose() }
        if ($null -ne $response) { $response.Close() }
    }
    return $target
}

function Test-DellToolInstaller {
    # Hash first (read through the caller's locked stream), then signature; never
    # runs the file. Returns $false on any failure.
    param([Parameter(Mandatory=$true)][string]$Path, [Parameter(Mandatory=$true)][IO.Stream]$Stream, [ValidateSet('Dell', 'Microsoft')][string]$Maker = 'Dell')
    try {
        if ((Get-StreamSha256Text -Stream $Stream).ToUpperInvariant() -ne $script:DellToolInstallers[$Maker].Sha256) { return $false }
        Assert-VendorSignature -Vendor $Maker -Path $Path
        return $true
    } catch { return $false }
}

function Invoke-DellToolInstaller {
    # Returns the installer exit code, or $null when it did not finish in time or
    # its state cannot be proven. The installer is never stopped. $Lock is the
    # verified file's read-lock stream; it is released as soon as the process has
    # started. TEMP/TMP point at the private install folder.
    param([Parameter(Mandatory=$true)][string]$Path, [IO.Stream]$Lock, [ValidateSet('Dell', 'Microsoft')][string]$Maker = 'Dell')
    try {
        $info = New-Object Diagnostics.ProcessStartInfo
        $info.FileName = $Path
        $info.Arguments = $script:DellToolInstallers[$Maker].Arguments
        $info.WorkingDirectory = Split-Path -Parent $Path
        $info.UseShellExecute = $false
        $info.CreateNoWindow = $true
        $info.WindowStyle = [Diagnostics.ProcessWindowStyle]::Hidden
        $info.EnvironmentVariables['TEMP'] = $info.WorkingDirectory
        $info.EnvironmentVariables['TMP'] = $info.WorkingDirectory
        $process = $null
        try { $process = [Diagnostics.Process]::Start($info) } finally { if ($null -ne $Lock) { $Lock.Dispose() } }
        if ($null -eq $process) { return $null }
        if (-not $process.WaitForExit($script:DellToolInstallDeadlineSeconds * 1000)) { return $null }
        return [int]$process.ExitCode
    } catch { return $null }
}

function Stop-DellToolPrepare {
    # The pinned version could not be installed. An older 5.x tool that is here
    # still does the job, so go on with it ($true); without one, stop ($false).
    param([Parameter(Mandatory=$true)][string]$Message)
    $path = Resolve-VendorExecutable -Vendor 'Dell'
    if ($path -and (Test-DellSupportedVersion -Path $path)) {
        [Console]::Out.WriteLine("$Message The Dell Command | Update that is here is used.")
        return $true
    }
    Write-DriverStep -State 'attention' -Message $Message
    return $false
}

function Invoke-DellToolPrepare {
    # Returns $true to continue with the normal Dell flow, or $false after
    # writing an Attention step. Never downgrades. An old Universal edition is
    # removed only once the replacement is downloaded and verified (ADR-061).
    try {
        Remove-StaleDellInstallFolders
        # The pinned files are for Intel and AMD processors; 12 is ARM64. (The environment can say
        # AMD64 there: the app that starts this runs as an Intel program.)
        if (12 -in @(Get-CimInstance -ClassName Win32_Processor -Property Architecture -ErrorAction SilentlyContinue | ForEach-Object { $_.Architecture })) {
            return (Stop-DellToolPrepare 'This PC has an ARM processor. Dell has its own version of Dell Command | Update for it: get it from Dell''s website, then run the updates again.')
        }
        $pinned = [version]$script:DellToolPinnedVersion
        $path = Resolve-VendorExecutable -Vendor 'Dell'
        $oldVersion = if ($path) { Get-VendorToolVersion -Path $path } else { $null }
        if ($null -ne $oldVersion -and $oldVersion -ge $pinned) {
            [Console]::Out.WriteLine(('Dell Command | Update {0} is current.' -f $oldVersion))
            return $true
        }
        if (($null -eq $oldVersion) -and (Test-DellToolFilePresent)) {
            # Present but not resolvable or not readable: never risk a downgrade.
            Write-DriverStep -State 'attention' -Message 'Dell Command | Update is installed but its version or location could not be confirmed; review it manually and recheck.'
            return $false
        }
        $replaceUniversal = Test-DellUniversalEdition
        $removedNote = ''
        if (Test-DellToolRunning) {
            Write-DriverStep -State 'attention' -Message 'Close Dell Command | Update, then recheck.'
            return $false
        }
        if (-not (Test-DotNetDesktopRuntime)) {
            Write-DriverStep -State 'running' -Message 'Installing Microsoft .NET, which Dell Command | Update needs. This can take a few minutes.'
            if (-not (Install-DotNetDesktopRuntime)) {
                return (Stop-DellToolPrepare 'Microsoft .NET, which Dell Command | Update needs, could not be installed. Check the internet connection, then run the updates again.')
            }
        }
        Write-DriverStep -State 'running' -Message 'Installing Dell Command | Update from Dell. This can take a few minutes.'
        $directory = $null
        $keepFolder = $false
        $lock = $null
        $exitCode = $null
        try {
            $directory = New-DellReportDirectory -Prefix 'Install'
            $installer = $null
            try { $installer = Save-DellToolInstaller -Directory $directory } catch { $installer = $null }
            if ([string]::IsNullOrEmpty($installer)) {
                return (Stop-DellToolPrepare 'Dell Command | Update could not be downloaded. Check the internet connection, then run the updates again.')
            }
            # Keep a read-lock on the file from the hash check until the process has started.
            $lock = [IO.File]::Open($installer, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
            if (-not (Test-DellToolInstaller -Path $installer -Stream $lock)) {
                return (Stop-DellToolPrepare 'Dell Command | Update was downloaded, but it could not be confirmed that it is the right file from Dell, so it was not installed. Run the updates again later.')
            }
            if (Test-DellToolRunning) {
                Write-DriverStep -State 'attention' -Message 'Close Dell Command | Update, then recheck.'
                return $false
            }
            if ($replaceUniversal) {
                Write-DriverStep -State 'running' -Message 'Removing the older Dell Command | Update (Universal edition) before installing the current one.'
                $removal = Remove-DellUniversalEdition
                if ($removal -eq 'restart') {
                    Write-DriverStep -State 'attention' -RestartRequired $true -Message 'The older Dell Command | Update was removed; restart this PC, then recheck.'
                    return $false
                }
                if ($removal -eq 'running') {
                    Write-DriverStep -State 'attention' -Message 'The older Dell Command | Update is still being removed; wait, then recheck.'
                    return $false
                }
                if ($removal -eq 'newer') {
                    Write-DriverStep -State 'attention' -Message 'Dell Command | Update (Universal edition) is not an older version, so it was kept. Check it manually, then recheck.'
                    return $false
                }
                if ($removal -ne 'removed') {
                    Write-DriverStep -State 'attention' -Message 'Dell Command | Update (Universal edition) could not be checked or removed; remove it in Windows Settings, then recheck.'
                    return $false
                }
                [Console]::Out.WriteLine('Dell Command | Update (Universal edition) was removed.')
                $removedNote = ' The older edition was already removed.'
            }
            $keepFolder = $true # an installer that may still be running owns its folder
            $exitCode = Invoke-DellToolInstaller -Path $installer -Lock $lock
            if ($null -ne $exitCode) { $keepFolder = $false }
        } finally {
            if ($null -ne $lock) { try { $lock.Dispose() } catch { } }
            if (-not $keepFolder) { Remove-DellReportDirectory -Directory $directory }
        }
        if ($null -eq $exitCode) {
            Write-DriverStep -State 'attention' -Message 'The Dell Command | Update installer is still running; wait for it to finish, then recheck.'
            return $false
        }
        [Console]::Out.WriteLine(('Dell Command | Update installer finished with exit code {0}.' -f [int]$exitCode))
        if ([int]$exitCode -in @(2, 6, 1641, 3010)) {
            # Restart needed or started: stop here; nothing is scanned or applied this run.
            Write-DriverStep -State 'attention' -RestartRequired $true -Message 'Dell Command | Update was updated; restart this PC, then recheck.'
            return $false
        }
        if ([int]$exitCode -ne 0) {
            return (Stop-DellToolPrepare "Dell Command | Update installer ended with exit code $exitCode. Recheck or update it manually.$removedNote")
        }
        $newPath = Resolve-VendorExecutable -Vendor 'Dell'
        $newVersion = if ($newPath) { Get-VendorToolVersion -Path $newPath } else { $null }
        if ($null -eq $newVersion -or $newVersion -lt $pinned) {
            return (Stop-DellToolPrepare ('Dell Command | Update is still not at the required version after the install. Restart this PC and recheck.' + $removedNote))
        }
        $oldText = if ($null -ne $oldVersion) { [string]$oldVersion } else { 'none' }
        [Console]::Out.WriteLine(('Dell Command | Update updated from {0} to {1}.' -f $oldText, $newVersion))
        return $true
    } catch {
        return (Stop-DellToolPrepare 'Dell Command | Update could not be installed. Run the updates again later.')
    }
}

function Invoke-DriverUpdate {
    $hpFolder = $null
    try {
        $vendor = Get-CurrentVendor
        if ($vendor -eq 'Surface') {
            Write-DriverStep -State 'bypassed' -Message 'Surface drivers are serviced by the separate Windows Update step.'
            return 0
        }
        if ($vendor -eq 'Lenovo') {
            return (Invoke-LenovoProvider)
        }
        if ($vendor -eq 'Unknown') {
            Write-VendorNotCovered -Vendor "maker's"
            return 0
        }
        Write-DriverStep -State 'running' -Message "Checking the $vendor update tool."
        if ($vendor -eq 'Dell') {
            # Fixed, pinned update of the Dell tool itself; Attention (never the
            # firmware halt) when it cannot be done. No firmware is involved.
            if (-not (Invoke-DellToolPrepare)) { return 2 }
        }
        $path = Resolve-VendorExecutable -Vendor $vendor
        if ([string]::IsNullOrWhiteSpace($path)) {
            # Missing, or in a folder that other programs can change (HP's own default, C:\SWSetup).
            Write-DriverStep -State 'attention' -Message "The $vendor update tool could not be installed safely, so it was not used. Run the updates again later. If it keeps happening, ask someone you trust to look at it."
            return 2
        }
        Assert-TrustedVendorExecutable -Vendor $vendor -Path $path
        # When something holds BIOS and firmware back (same rules as Lenovo), only
        # drivers are serviced now.
        $hold = Get-VendorFirmwareHold
        $firmwareScope = $null -eq $hold
        Write-DriverStep -State 'running' -Message "Looking for $vendor updates. This can take a few minutes."
        $firstUpdates = $null
        if ($vendor -eq 'Dell') {
            $dellTypes = if ($firmwareScope) { 'bios,firmware,driver' } else { 'driver' }
            $firstScan = Invoke-DellScan -Path $path -Types $dellTypes -Label 'scan'
            $scanCode = $firstScan.Code
            $firstUpdates = $firstScan.Updates
        } else {
            Remove-StaleDellInstallFolders -Vendor 'HP'
            $hpFolder = New-DellReportDirectory -Vendor 'HP' -Prefix 'Install'
            $category = if ($firmwareScope) { 'BIOS,Drivers,Firmware' } else { 'Drivers' }
            $scanCode = Invoke-VendorProcess -Path $path -Arguments (Get-HpArguments -Path $path -Category $category -Directory $hpFolder)
            [Console]::Out.WriteLine(('{0} scan finished with exit code {1}.' -f $vendor, [int]$scanCode))
        }
        # By design: only this first, read-only scan may end
        # as Attention when it ran out of time, was confirmed stopped, and no
        # install was ever started. Every other uncertain stop keeps the halt.
        if ($scanCode -eq $script:SafetyHaltCode -and $script:ScanStoppedCleanly -and -not $script:ApplyAttempted) {
            Write-DriverStep -State 'attention' -Message "The $vendor scan didn't finish, so nothing was installed. Run setup again to retry."
            return 2
        }
        if ($scanCode -eq $script:SafetyHaltCode) {
            Write-DriverStep -State 'attention' -Message 'Firmware update status is uncertain. Do not restart or turn off this PC. Check the vendor tool before continuing.'
            return 70
        }
        if ($vendor -eq 'Dell' -and $scanCode -eq 500) {
            [Console]::Out.WriteLine('Dell scan: 0 updates in scope.')
            if (-not $firmwareScope) { return (Complete-VendorDriversOnly -Vendor $vendor -Path $path -Hold $hold) }
            # The outcome is fixed and no apply can follow, so the informational
            # application/utility scan may run now (never before an apply).
            $other = Get-DellOtherUpdates -Path $path
            if ($other.Halt) {
                Write-DriverStep -State 'attention' -Message 'Firmware update status is uncertain. Do not restart or turn off this PC. Check the vendor tool before continuing.'
                return 70
            }
            Write-DriverStep -State 'bypassed' -Message (Join-StepNote -Message 'Bypassed - Dell found no BIOS, firmware or driver updates for this PC.' -Note $other.Note)
            return 0
        }
        if ($vendor -eq 'HP' -and $scanCode -in @(256, 257)) {
            if (-not $firmwareScope) { return (Complete-VendorDriversOnly -Vendor $vendor -Path $path -Hold $hold -Directory $hpFolder) }
            Write-DriverStep -State 'bypassed' -Message 'Bypassed - HP found no BIOS, firmware or driver updates for this PC.'
            return 0
        }
        if ($vendor -eq 'Dell' -and $scanCode -in @(6, 3005)) {
            # 3005: Dell's own service is installing updates.
            [Console]::Out.WriteLine(('Dell exit {0}: another Dell Command | Update window or task was running.' -f [int]$scanCode))
            Write-DriverStep -State 'attention' -Message 'Firmware update status is uncertain. Do not restart or turn off this PC. Check the vendor tool before continuing.'
            return 70
        }
        if (($vendor -eq 'Dell' -and $scanCode -eq 7) -or ($vendor -eq 'HP' -and $scanCode -eq 4096)) {
            Write-VendorNotCovered -Vendor $vendor
            return 0
        }
        if ($vendor -eq 'Dell' -and $scanCode -in @(1, 5)) {
            Write-DriverStep -State 'attention' -RestartRequired $true -Message 'An earlier Dell update needs a restart first. Restart the PC, then run the updates again.'
            return 2
        }
        if ($scanCode -ne 0) {
            Write-DriverStep -State 'attention' -Message "The $vendor update tool could not look for updates (exit $scanCode). Check the internet connection, restart the PC, then run the updates again."
            return 2
        }
        if ($vendor -eq 'Dell') {
            if ($null -ne $firstUpdates) {
                Write-DellUpdateList -Label 'scan' -Updates $firstUpdates
                if (@($firstUpdates).Count -eq 0) {
                    Write-DriverStep -State 'attention' -Message "Dell's scan and its update list disagree; nothing was installed. Recheck."
                    return 2
                }
            } else {
                [Console]::Out.WriteLine("Dell's update list could not be read; deciding from exit codes only.")
            }
        }
        $versionOk = if ($vendor -eq 'Dell') { Test-DellSupportedVersion -Path $path } else { Test-HpSupportedVersion -Path $path }
        if (-not $versionOk) {
            $tool = if ($vendor -eq 'Dell') { 'Dell Command Update is not a verified 5.x CLI' } else { 'HP Image Assistant is not a verified 5.x release' }
            Write-DriverStep -State 'attention' -Message "$tool. Update the utility before automatic servicing."
            return 2
        }
        # Revalidate custody immediately before the first mutating launch.
        Assert-TrustedVendorExecutable -Vendor $vendor -Path $path
        if ((Get-VendorPower) -eq 'unplugged') {
            Write-DriverStep -State 'attention' -Message "$vendor updates need the PC to be plugged in. Plug it in, then run the updates again."
            return 2
        }
        if ($firmwareScope) {
            # A hold that appeared since the scan narrows the apply to drivers;
            # BIOS/firmware then wait for the next run.
            $lateHold = Get-VendorFirmwareHold
            if ($null -ne $lateHold) {
                $hold = $lateHold
                $firmwareScope = $false
            }
        }
        $script:ApplyAttempted = $firmwareScope
        $scope = if ($firmwareScope) { 'BIOS, firmware, and driver' } else { 'driver' }
        if ($vendor -eq 'Dell') {
            $types = if ($firmwareScope) { 'bios,firmware,driver' } else { 'driver' }
            $message = if ($firmwareScope) { 'Installing Dell BIOS, firmware and driver updates. This can take a while: leave the PC on and plugged in.' } else { 'Installing Dell driver updates. This can take a while: leave the PC on and plugged in.' }
            Write-DriverStep -State 'running' -Message $message
            $applyCode = Invoke-VendorProcess -Path $path -Arguments @(
                '/applyUpdates', "-updateType=$types", '-reboot=disable',
                '-autoSuspendBitLocker=disable', '-silent'
            ) -Apply
            [Console]::Out.WriteLine(('Dell apply finished with exit code {0}.' -f [int]$applyCode))
            if ($applyCode -in @(0, 500)) {
                # Exit 0 from the apply never proves that anything was installed (and
                # 500 says that it found nothing to install). Only a fresh scan that
                # finds nothing left can say so.
                $installedCount = if ($applyCode -eq 0 -and $null -ne $firstUpdates) { @($firstUpdates).Count } else { 0 }
                Write-DriverStep -State 'running' -Message "Checking whether any Dell $(Get-VendorWorkText) are left."
                $rescan = Invoke-DellScan -Path $path -Types $types -Label 'rescan'
                $rescanCode = $rescan.Code
                if ($rescanCode -eq 500) {
                    if (-not $firmwareScope) { return (Complete-VendorDriversOnly -Vendor $vendor -Path $path -Hold $hold -Installed ($applyCode -eq 0)) }
                    # Outcome fixed, nothing left to apply: informational scan only now.
                    $other = Get-DellOtherUpdates -Path $path
                    if ($other.Halt) {
                        Write-DriverStep -State 'attention' -Message 'Firmware update status is uncertain. Do not restart or turn off this PC. Check the vendor tool before continuing.'
                        return 70
                    }
                    $installedText = if ($installedCount -gt 0) { "Dell installed $installedCount updates;" } else { 'Dell ran its updates;' }
                    Write-DriverStep -State 'done' -Message (Limit-StepText (Join-StepNote -Message "$installedText a fresh Dell scan finds no BIOS, firmware, or driver updates left." -Note $other.Note))
                    return 0
                }
                if ($rescanCode -eq 0) {
                    $remaining = $rescan.Updates
                    $kindText = if ($firmwareScope) { 'BIOS/firmware/driver' } else { 'driver' }
                    if ($null -ne $remaining) { Write-DellUpdateList -Label 'rescan' -Updates $remaining }
                    $same = $null -ne $remaining -and $null -ne $firstUpdates -and @($remaining).Count -gt 0 -and
                        (@(Get-DellUpdateKeys -Updates $remaining) -join '|') -eq (@(Get-DellUpdateKeys -Updates $firstUpdates) -join '|')
                    if ($same) {
                        Write-DriverStep -State 'attention' -RestartRequired $true -Message (Limit-StepText "Dell reported success, but the same $(@($remaining).Count) updates are still listed; none were installed. Restart, then Recheck.")
                        return 2
                    }
                    $text = if ($null -ne $remaining -and @($remaining).Count -gt 0) {
                        "A fresh Dell scan still lists $(@($remaining).Count) $kindText updates ($(Get-DellNameSummary -Updates $remaining)). Restart, then Recheck."
                    } else {
                        "A fresh Dell scan still lists $kindText updates. Restart, then Recheck."
                    }
                    Write-DriverStep -State 'attention' -RestartRequired $true -Message (Limit-StepText $text)
                    return 2
                }
                if ($rescanCode -in @(1, 5)) {
                    Write-DriverStep -State 'attention' -RestartRequired $true -Message "Dell asks for a restart (exit $rescanCode) before it can confirm the result. Restart, then Recheck."
                    return 2
                }
                if (-not $firmwareScope -and $rescanCode -notin @(6, 3005)) {
                    Write-DriverStep -State 'attention' -Message "Dell's follow-up driver check ended with exit $rescanCode. Review drivers in Dell Command Update."
                    return 2
                }
                # The first scan's clean-stop exception never applies here: an
                # install already ran, so any other result keeps the firmware halt.
                Write-DriverStep -State 'attention' -Message 'Firmware update status is uncertain. Do not restart or turn off this PC. Check the vendor tool before continuing.'
                return 70
            }
            if ($applyCode -eq 1) {
                Write-VendorRestart -Vendor $vendor -FirmwareScope $firmwareScope
                return 0
            }
            if ($applyCode -eq 5) {
                # A restart was already waiting, so these may not have been installed.
                Write-DriverStep -State 'attention' -RestartRequired $true -Message 'An earlier Dell update needs a restart first. Restart the PC, then run the updates again.'
                return 2
            }
            if ($applyCode -eq 7) {
                Write-VendorNotCovered -Vendor $vendor
                return 0
            }
            if (-not $firmwareScope -and $applyCode -notin @(6, 3005)) {
                # Only drivers were in scope, so firmware cannot be mid-update, unless another
                # Dell window (6) or Dell's own service (3005) is at work.
                Write-DriverStep -State 'attention' -Message "Dell driver updates ended with exit $applyCode. Review them in Dell Command Update."
                return 2
            }
            # A CLI exit does not prove the service/broker has settled after an
            # unknown, cancellation, result-retrieval, or download failure.
            Write-DriverStep -State 'attention' -Message 'Firmware update status is uncertain. Do not restart or turn off this PC. Check the vendor tool before continuing.'
            return 70
        }
        if ($vendor -eq 'HP') {
            # HPIA 5.x /InstallType:AutoInstallable selects only SSM-compliant
            # SoftPaqs. HP's SSM deliverable contract requires automated setup
            # and controlled reboot, never a reboot by default. No unsupported
            # /NoReboot switch or direct SoftPaq launch is used here.
            $category = if ($firmwareScope) { 'BIOS,Drivers,Firmware' } else { 'Drivers' }
            $message = if ($firmwareScope) { 'Installing HP BIOS, firmware and driver updates. This can take a while: leave the PC on and plugged in.' } else { 'Installing HP driver updates. This can take a while: leave the PC on and plugged in.' }
            Write-DriverStep -State 'running' -Message $message
            $hpCode = Invoke-VendorProcess -Path $path -Arguments (Get-HpArguments -Path $path -Category $category -Directory $hpFolder -Install) -Apply
            [Console]::Out.WriteLine(('HP apply finished with exit code {0}.' -f [int]$hpCode))
            if ($hpCode -eq 3010) {
                Write-VendorRestart -Vendor $vendor -FirmwareScope $firmwareScope
                return 0
            }
            if ($hpCode -in @(256, 257)) {
                Write-DriverStep -State 'attention' -Message "HP found recommendations but none qualified for AutoInstallable application (exit $hpCode). Review manually."
                return 2
            }
            if ($hpCode -ne 0) {
                if (-not $firmwareScope) {
                    Write-DriverStep -State 'attention' -Message "HP driver SoftPaqs ended with exit $hpCode. Review them in HP Image Assistant."
                    return 2
                }
                # 3011/3020: other SoftPaqs may already have changed firmware,
                # while these codes do not establish whether a restart is safe.
                $hpFolder = $null # Kept: an installer may still be using it.
                Write-DriverStep -State 'attention' -Message 'Firmware update status is uncertain. Do not restart or turn off this PC. Check the vendor tool before continuing.'
                return 70
            }
            Write-DriverStep -State 'running' -Message "Checking whether any HP $(Get-VendorWorkText) are left."
            $remainingCode = Invoke-VendorProcess -Path $path -Arguments (Get-HpArguments -Path $path -Category $category -Directory $hpFolder)
            if ($remainingCode -in @(256, 257)) {
                if (-not $firmwareScope) { return (Complete-VendorDriversOnly -Vendor $vendor -Path $path -Hold $hold -Directory $hpFolder -Installed $true) }
                Write-DriverStep -State 'done' -Message 'HP reports eligible installation succeeded and no BIOS, firmware, or driver recommendations remain.'
                return 0
            }
            if ($remainingCode -eq 0) {
                Write-DriverStep -State 'attention' -Message "HP installed eligible SoftPaqs, but other $scope recommendations remain for later review."
                return 2
            }
            if (-not $firmwareScope) {
                Write-DriverStep -State 'attention' -Message "HP's follow-up driver check ended with exit $remainingCode. Review drivers in HP Image Assistant."
                return 2
            }
            $hpFolder = $null
            Write-DriverStep -State 'attention' -Message 'Firmware update status is uncertain. Do not restart or turn off this PC. Check the vendor tool before continuing.'
            return 70
        }
        Write-DriverStep -State 'attention' -Message 'This vendor scan returned an unsupported outcome. Review BIOS, firmware, and drivers manually.'
        return 2
    } catch {
        # Exception details can include paths or native metadata. Keep general
        # activity bounded; the signed native exit is the only success authority.
        if ($script:ApplyAttempted) {
            $hpFolder = $null
            Write-DriverStep -State 'attention' -Message 'Firmware update status is uncertain. Do not restart or turn off this PC. Check the vendor tool before continuing.'
            return 70
        }
        Write-DriverStep -State 'attention' -Message 'The update tool from the maker of this PC could not be used safely. Run the updates again later. If it keeps happening, ask someone you trust to look at it.'
        return 2
    } finally {
        Remove-DellReportDirectory -Directory $hpFolder
    }
}

if ($MyInvocation.InvocationName -ne '.') { exit (Invoke-DriverUpdate) }
