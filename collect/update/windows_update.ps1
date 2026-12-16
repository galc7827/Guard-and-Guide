# Copied from WTS PC Care (galc7827/WTS-Onsite-Toolkit, app/powershell/windows_update.ps1, commit 45518b6),
# with its folder and product names changed for the Computer Check-Up Kit.
[CmdletBinding()]
param(
    [ValidateSet('Check', 'Download', 'InstallDownloaded', 'Install', 'Upgrade')]
    [string]$Mode = 'Check',
    [switch]$BypassWsus,
    [switch]$IncludeDrivers,
    # Mode Upgrade only: the Windows 11 version to move to and its build.
    # Onsite Tech Toolkit passes the newest version Microsoft lists for existing
    # PCs; the defaults are the built-in baseline (see the Upgrade section).
    [ValidatePattern('\A\d{2}H[12]\z')]
    [string]$TargetVersion = '26H2',
    [ValidateRange(22000, 99999)]
    [int]$TargetBuild = 26300
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)

$progressKey = if ($Mode -eq 'Upgrade') { 'windows_version' } elseif ($IncludeDrivers) { 'surface_updates' } else { 'windows_updates' }
function Write-StepProgress {
    param(
        [ValidateSet('running', 'downloading', 'ready', 'installing', 'done', 'bypassed', 'attention')]
        [string]$State,
        [AllowNull()]
        [Nullable[double]]$Progress,
        [ValidateLength(1, 180)]
        [string]$Message,
        [bool]$RestartRequired = $false
    )
    $payload = [ordered]@{
        marker = 'WTS_STEP_PROGRESS'
        key = $progressKey
        state = $State
        message = $Message
        progress = if ($null -eq $Progress) { $null } else { [math]::Round([double]$Progress, 2) }
        restart_required = [bool]$RestartRequired
    }
    if ($State -in @('done', 'bypassed', 'attention', 'ready')) { $script:ResultWritten = $true }
    Write-Output ('@@WTS_STEP@@' + ($payload | ConvertTo-Json -Compress))
}
$script:ResultWritten = $false

# WUA requires callbacks even when this script polls the asynchronous job.
# The fixed no-op callback is held until End* and CleanUp have completed.
if (-not ('WtsPostImage.WuaCallback' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

namespace WtsPostImage
{
    [ComVisible(true)]
    [Guid("4C366E3F-7EAC-4BD5-B88F-6E3537C5F335")]
    [InterfaceType(ComInterfaceType.InterfaceIsIDispatch)]
    public interface IWuaCallback
    {
        [DispId(0)]
        void Invoke(
            [MarshalAs(UnmanagedType.IDispatch)] object job,
            [MarshalAs(UnmanagedType.IDispatch)] object args);
    }

    [ComVisible(true)]
    [Guid("B2F80312-B731-454C-827A-A2FF1B2BB084")]
    [ClassInterface(ClassInterfaceType.None)]
    public sealed class WuaCallback : IWuaCallback
    {
        public void Invoke(object job, object args) { }
    }
}
'@
}

# A search that Windows Update cannot run ends the step. Say why in plain words
# and with the code, because the step otherwise stays on "Searching" with no cause.
function Search-WuaUpdates {
    # Result code 3 is "succeeded with errors": part of the search failed (one
    # source or one driver scan), but what it found is usable. Try again, then
    # hand back the best result; the caller says so and never calls it complete.
    param($Searcher, [string]$Criteria)
    $result = $Searcher.Search($Criteria)
    for ($attempt = 2; $attempt -le 3 -and [int]$result.ResultCode -eq 3; $attempt++) {
        try {
            foreach ($warning in @($result.Warnings)) { [Console]::Out.WriteLine(('Windows Update search warning 0x{0:X8}.' -f [int]$warning.HResult)) }
        } catch { }
        Start-Sleep -Seconds 30
        try { $next = $Searcher.Search($Criteria) } catch { break }
        # A retry that fails outright never replaces a usable partial result.
        if ([int]$next.ResultCode -notin @(2, 3)) { break }
        $result = $next
    }
    return $result
}

# Why the step stopped part-way, in plain words, for its last line (the throw itself is not shown).
function Get-WuaStopText {
    param($ErrorRecord)
    $lost = 'This PC lost its internet connection. Connect it and run the update step again.'
    $reason = ''
    try { $reason = Get-WuaFailureReason -ErrorRecord $ErrorRecord } catch {}
    if ($reason -eq $lost) { return $lost }
    $text = [string]$ErrorRecord.Exception.Message
    if ($text -match 'time limit') { return 'Windows Update took too long and was stopped. Restart the PC, then run the update step again.' }
    if ($text -match '(?i)download') { return 'Windows Update could not download the updates. Restart the PC, then run the update step again.' }
    if ($text -match '(?i)install') { return 'Windows Update could not install the updates. Restart the PC, then run the update step again.' }
    if ($text -match '(?i)search') { return 'Windows Update could not check for updates. Restart the PC, then run the update step again.' }
    return 'Windows Update stopped before it finished. Restart the PC, then run the update step again.'
}

function Get-WuaFailureReason {
    param($ErrorRecord)
    $code = 0
    try { $code = [int]$ErrorRecord.Exception.HResult } catch {}
    $hex = '0x{0:X8}' -f $code
    $network = @('0x8024402C', '0x80244010', '0x80244016', '0x80244017', '0x8024401C', '0x80244022', '0x80072EE2', '0x80072EE7', '0x80072EFD', '0x80072EFE', '0x80072F8F', '0x80240438')
    $cause = if ($hex -in $network) { 'there is no internet connection' }
        elseif ($hex -eq '0x80070422') { 'the Windows Update service is switched off' }
        elseif ($hex -eq '0x80070005') { 'access was denied (run as administrator)' }
        elseif ($hex -in @('0x8024001E', '0x80246008')) { 'a Windows Update service is not running' }
        elseif ($hex -in @('0x80070BC2', '0x80240016')) { 'a restart is needed first' }
        elseif ($hex -in @('0x80073712', '0x800F0922', '0x80070002', '0x80070003')) { 'Windows Update files are damaged or missing' }
        else { 'Windows Update reported an error' }
    $deepFreeze = ''
    if ($hex -notin $network -and $null -ne (Get-Service -Name 'DF5Serv', 'DFServ' -ErrorAction SilentlyContinue)) {
        $deepFreeze = ' This PC has Deep Freeze: thaw it, then run Fix Deep Freeze update problem.'
    }
    if ($hex -in $network) { return 'This PC lost its internet connection. Connect it and run the update step again.' }
    $text = "Windows Update could not search ($hex): $cause.$deepFreeze"
    if ($text.Length -gt 178) { $text = $text.Substring(0, 175).TrimEnd() + '...' }
    return $text
}

# Short, single-line update names for progress text (180-character markers).
function Get-UpdateShortTitle {
    param([AllowNull()][string]$Title, [int]$Limit = 90)
    $clean = [regex]::Replace([string]$Title, '[\x00-\x1F\x7F]', ' ').Trim()
    $clean = [regex]::Replace($clean, '\s+-\s+Current Channel \(Broad\)\z', '')
    if ([string]::IsNullOrWhiteSpace($clean)) { return 'Windows update' }
    if ($clean.Length -gt $Limit) { return $clean.Substring(0, $Limit - 3).TrimEnd() + '...' }
    return $clean
}

function Get-NameListText {
    # The result is never longer than $Budget. The "; and more" ending counts
    # toward it (it once did not, and a long list crashed the step message).
    param([string[]]$Names, [int]$Budget)
    $all = @($Names) -join '; '
    if ($all.Length -le $Budget) { return $all }
    $ending = '; and more'
    $text = ''
    foreach ($name in $Names) {
        $next = if ($text) { "$text; $name" } else { $name }
        if (($next.Length + $ending.Length) -gt $Budget) { break }
        $text = $next
    }
    if ($text) { return $text + $ending }
    return 'several updates'
}

function Get-UpdateListText {
    param($Updates, [int]$Budget)
    $names = @()
    for ($index = 0; $index -lt $Updates.Count; $index++) { $names += (Get-UpdateShortTitle $Updates.Item($index).Title 60) }
    return Get-NameListText -Names $names -Budget $Budget
}

function Get-WuaPhaseMessage {
    param([string]$Verb, $Updates, $Progress)
    if ($null -eq $Updates -or [int]$Updates.Count -lt 1) {
        $done = if ($Verb -eq 'Installing') { 'installed' } else { 'downloaded' }
        $percent = [math]::Max(0, [math]::Min(100, [int]$Progress.PercentComplete))
        return ("Windows Update reports {0}% {1} for this batch; this is not a time estimate." -f $percent, $done)
    }
    $count = [int]$Updates.Count
    $current = [math]::Max(0, [math]::Min($count - 1, [int]$Progress.CurrentUpdateIndex))
    $overall = [math]::Max(0, [math]::Min(100, [int]$Progress.PercentComplete))
    $name = Get-UpdateShortTitle $Updates.Item($current).Title
    $message = "$Verb $($current + 1) of ${count}: $name ($overall% of all)"
    if ($message.Length -gt 180) { $message = $message.Substring(0, 177) + '...' }
    return $message
}

function Invoke-WuaDownload {
    param($Downloader, [ref]$Result, [int]$TimeoutSeconds = 5400)

    $callback = New-Object WtsPostImage.WuaCallback
    $job = $null
    $started = [DateTime]::UtcNow
    $lastPercent = -1
    $reportedUnavailable = $false
    try {
        $job = $Downloader.BeginDownload($callback, $callback, $null)
        while (-not $job.IsCompleted) {
            if (([DateTime]::UtcNow - $started).TotalSeconds -ge $TimeoutSeconds) {
                throw 'Windows Update download exceeded its protected time limit and was asked to stop.'
            }
            try {
                $nativeProgress = $job.GetProgress()
                $percent = [math]::Max(0, [math]::Min(100, [int]$nativeProgress.PercentComplete))
                $phase = Get-WuaPhaseMessage -Verb 'Downloading' -Updates $Downloader.Updates -Progress $nativeProgress
                if ($phase -ne $lastPercent) {
                    $lastPercent = $phase
                    Write-StepProgress -State 'downloading' -Progress ([double]$percent / 100) -Message $phase
                }
            } catch [Runtime.InteropServices.COMException] {
                if (-not $reportedUnavailable) {
                    $reportedUnavailable = $true
                    Write-StepProgress -State 'downloading' -Progress $null -Message 'Windows Update is downloading, but its percentage is temporarily unavailable.'
                }
            }
            Start-Sleep -Milliseconds 700
        }
        $Result.Value = $Downloader.EndDownload($job)
    } catch {
        if ($null -ne $job) {
            try {
                if (-not $job.IsCompleted) { [void]$job.RequestAbort() }
            } catch { }
        }
        throw
    } finally {
        if ($null -ne $job) { $job.CleanUp() }
        [GC]::KeepAlive($callback)
    }
}

function Invoke-WuaInstall {
    # Keep a five-minute recovery margin inside the TaskRunner's 7200-second
    # process deadline so RequestAbort, CleanUp, and WSUS restoration can finish.
    param($Installer, [ref]$Result, [int]$TimeoutSeconds = 6900)

    $callback = New-Object WtsPostImage.WuaCallback
    $job = $null
    $started = [DateTime]::UtcNow
    $lastPercent = -1
    $reportedUnavailable = $false
    try {
        $job = $Installer.BeginInstall($callback, $callback, $null)
        while (-not $job.IsCompleted) {
            if (([DateTime]::UtcNow - $started).TotalSeconds -ge $TimeoutSeconds) {
                throw 'Windows Update installation exceeded its protected time limit and was asked to stop.'
            }
            try {
                $nativeProgress = $job.GetProgress()
                $percent = [math]::Max(0, [math]::Min(100, [int]$nativeProgress.PercentComplete))
                $phase = Get-WuaPhaseMessage -Verb 'Installing' -Updates $Installer.Updates -Progress $nativeProgress
                if ($phase -ne $lastPercent) {
                    $lastPercent = $phase
                    Write-StepProgress -State 'installing' -Progress ([double]$percent / 100) -Message $phase
                }
            } catch [Runtime.InteropServices.COMException] {
                if (-not $reportedUnavailable) {
                    $reportedUnavailable = $true
                    Write-StepProgress -State 'installing' -Progress $null -Message 'Windows Update is installing, but its percentage is temporarily unavailable.'
                }
            }
            Start-Sleep -Milliseconds 700
        }
        $Result.Value = $Installer.EndInstall($job)
    } catch {
        if ($null -ne $job) {
            try {
                if (-not $job.IsCompleted) { [void]$job.RequestAbort() }
            } catch { }
        }
        throw
    } finally {
        if ($null -ne $job) { $job.CleanUp() }
        [GC]::KeepAlive($callback)
    }
}

# Updates in the Upgrades classification move the PC to a new Windows version
# (for example 26H2). They install too (owner decision 2026-11-05), each on its
# own after the other updates, as does any update WUA marks for exclusive
# handling (InstallationBehavior.Impact 2).
$script:UpgradesCategory = '3689BDC8-B205-4AF4-8D4A-A63924C5E9D5'
# Every install and the Windows Settings pass share the TaskRunner's 7200-second
# process deadline, keeping the five-minute recovery margin for cleanup.
$script:StepDeadline = [DateTime]::UtcNow.AddSeconds(6900)

function Get-RemainingSeconds {
    return [int][math]::Floor(($script:StepDeadline - [DateTime]::UtcNow).TotalSeconds)
}

function Get-WuaUpdateKey {
    param($Update)
    return ([string]$Update.Identity.UpdateID).ToLowerInvariant()
}

function Test-WindowsVersionUpdate {
    param($Update)
    foreach ($category in @($Update.Categories)) {
        if ([string]::Equals([string]$category.CategoryID, $script:UpgradesCategory, [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    return $false
}

function Test-WuaInstallsAlone {
    param($Update)
    if (Test-WindowsVersionUpdate $Update) { return $true }
    try { return ([int]$Update.InstallationBehavior.Impact -eq 2) } catch { return $false }
}

function Get-WuaKindNote {
    param($Update)
    if (Test-WindowsVersionUpdate $Update) { return ' (Windows version update)' }
    $notes = @()
    if ([int]$Update.Type -eq 2) { $notes += 'driver' }
    if ($Update.BrowseOnly -or -not $Update.AutoSelectOnWebSites) { $notes += 'optional' }
    if ($notes.Count -eq 0) { return '' }
    return ' (' + ($notes -join ', ') + ')'
}

function Add-WuaResultNames {
    param($Updates, $Result, $Installed, $Problems)
    for ($index = 0; $index -lt $Updates.Count; $index++) {
        $title = [string]$Updates.Item($index).Title
        $code = [int]$Result.ResultCode
        $hresult = 0
        try {
            $entry = $Result.GetUpdateResult($index)
            $code = [int]$entry.ResultCode
            $hresult = [int]$entry.HResult
        } catch { }
        if ($code -in @(2, 3)) {
            $Installed.Add($title)
        } else {
            $Problems.Add(("{0} (result {1}, 0x{2:X8})" -f $title, $code, $hresult))
        }
    }
}

# Installs downloaded updates: one batch for most, then each version or
# exclusive update on its own. Names go to $Installed and failures to
# $Problems; progress markers stream to stdout, so nothing is returned.
# -FailHard keeps the first pass's rule that a failed batch stops the step
# for a retry; follow-up passes record the failure and carry on.
function Install-WuaCollection {
    param($Session, $Ready, $Installed, $Problems, [ref]$RestartRequired, [ref]$ResultCode, [switch]$FailHard)
    $batch = New-Object -ComObject Microsoft.Update.UpdateColl
    $alone = New-Object System.Collections.ArrayList
    for ($index = 0; $index -lt $Ready.Count; $index++) {
        $update = $Ready.Item($index)
        if (Test-WuaInstallsAlone $update) { [void]$alone.Add($update) } else { [void]$batch.Add($update) }
    }
    if ($batch.Count -gt 0) {
        Write-StepProgress -State 'installing' -Progress $null -Message ("Starting installation for {0} downloaded Windows update(s)." -f $batch.Count)
        $installer = $Session.CreateUpdateInstaller()
        $installer.Updates = $batch
        $installResult = $null
        try {
            Invoke-WuaInstall -Installer $installer -Result ([ref]$installResult) -TimeoutSeconds ([math]::Max(60, (Get-RemainingSeconds)))
        } catch {
            if ($FailHard) { throw }
            $Problems.Add(("Windows Update installation stopped: {0}" -f $_.Exception.Message))
            $installResult = $null
        }
        if ($null -ne $installResult) {
            Write-Output ("Installation result code: {0}" -f $installResult.ResultCode)
            Write-Output ("Restart required: {0}" -f $installResult.RebootRequired)
            # PowerShell names ignore case: a local $restartRequired would
            # replace the [ref] parameter and the caller would never see it.
            $batchRestart = [bool]$installResult.RebootRequired
            if ($batchRestart) { $RestartRequired.Value = $true }
            $installResultCode = [int]$installResult.ResultCode
            $ResultCode.Value = $installResultCode
            if ($installResultCode -notin @(2, 3)) {
                if ($FailHard) {
                    Write-StepProgress -State 'attention' -Progress 1 -RestartRequired $batchRestart -Message ("Windows Update installation did not complete (result code {0}). Review update history, then retry." -f $installResultCode)
                    throw "Windows Update installation failed (result code $installResultCode). Review update history, then retry."
                }
                $Problems.Add(("Windows Update installation did not complete (result code {0})" -f $installResultCode))
            } else {
                Add-WuaResultNames -Updates $batch -Result $installResult -Installed $Installed -Problems $Problems
            }
        }
    }
    foreach ($update in $alone) {
        $name = Get-UpdateShortTitle $update.Title
        if ((Get-RemainingSeconds) -lt 600) {
            $Problems.Add(("{0} (not started: setup ran out of time; run it again)" -f $update.Title))
            continue
        }
        $single = New-Object -ComObject Microsoft.Update.UpdateColl
        [void]$single.Add($update)
        Write-StepProgress -State 'installing' -Progress $null -Message ("Installing {0} on its own, after the other updates." -f $name)
        $installer = $Session.CreateUpdateInstaller()
        $installer.Updates = $single
        $singleResult = $null
        try {
            Invoke-WuaInstall -Installer $installer -Result ([ref]$singleResult) -TimeoutSeconds ([math]::Max(60, (Get-RemainingSeconds)))
        } catch {
            $Problems.Add(("{0} ({1})" -f $update.Title, $_.Exception.Message))
            continue
        }
        Write-Output ("Installation result code for {0}: {1}" -f $update.Title, $singleResult.ResultCode)
        if ([bool]$singleResult.RebootRequired) { $RestartRequired.Value = $true }
        Add-WuaResultNames -Updates $single -Result $singleResult -Installed $Installed -Problems $Problems
    }
}

function Save-WuaUpdates {
    param($Session, $Updates, $Problems)
    $needed = New-Object -ComObject Microsoft.Update.UpdateColl
    for ($index = 0; $index -lt $Updates.Count; $index++) {
        if (-not $Updates.Item($index).IsDownloaded) { [void]$needed.Add($Updates.Item($index)) }
    }
    if ($needed.Count -eq 0) { return }
    Write-StepProgress -State 'downloading' -Progress $null -Message ("Starting download for {0} Windows update(s)." -f $needed.Count)
    $downloader = $Session.CreateUpdateDownloader()
    $downloader.Updates = $needed
    $downloadResult = $null
    try {
        Invoke-WuaDownload -Downloader $downloader -Result ([ref]$downloadResult) -TimeoutSeconds ([math]::Max(60, [math]::Min(5400, (Get-RemainingSeconds) - 600)))
    } catch {
        $Problems.Add(("Windows Update download stopped: {0}" -f $_.Exception.Message))
        return
    }
    if ([int]$downloadResult.ResultCode -notin @(2, 3)) {
        $Problems.Add(("Windows Update download did not finish (result code {0})" -f $downloadResult.ResultCode))
    }
}

# Windows Settings shows some offers only to someone who checks for updates
# ("seeker" offers: monthly Preview updates, new Windows versions, some
# drivers), and WUA's search does not return them. After WUA finishes, this
# asks the Settings update engine (Windows.Management.Update) to check the
# same way, then approves each remaining offer through Microsoft's Windows
# Update administrator API so Windows installs it. The registration sets no
# approval gates, opts out of automatic restart, never replaces another
# administrator, and is always removed in finally.
$script:SettingsAdministratorName = 'Computer Check-Up Kit'

function Get-SettingsOfferKey {
    param([string]$UpdateId)
    return ([string]$UpdateId).Split(':')[0].ToLowerInvariant()
}

function Wait-SettingsScan {
    param($Manager, $Administrator, [int]$TimeoutSeconds = 300)
    $before = $Manager.LastSuccessfulScanTimestamp
    if ($null -ne $Administrator) { $Administrator.StartAdministratorScan() } else { $Manager.StartScan($true) }
    $started = [DateTime]::UtcNow
    Start-Sleep -Seconds 3
    while (($Manager.IsScanning -or $Manager.LastSuccessfulScanTimestamp -eq $before) -and ([DateTime]::UtcNow - $started).TotalSeconds -lt $TimeoutSeconds) {
        Start-Sleep -Seconds 3
    }
    return (-not $Manager.IsScanning)
}

function Get-SettingsUpdateState {
    param($Manager, $Administrator)
    $state = @{}
    $lists = @()
    if ($null -ne $Administrator) {
        try { $lists += , @($Administrator.GetUpdates()) } catch { }
    }
    try { $lists += , @($Manager.GetApplicableUpdates()) } catch { }
    foreach ($list in $lists) {
        foreach ($item in $list) {
            if ($null -ne $item -and -not $state.ContainsKey([string]$item.UpdateId)) { $state[[string]$item.UpdateId] = $item }
        }
    }
    return $state
}

# Why Windows is holding an offer (WindowsUpdateAttentionRequiredReason), in
# plain words; never Windows' own name for it.
function Get-SettingsReasonText {
    param([string]$Reason)
    switch ($Reason) {
        { $_ -in @('', 'None', 'SeekerUpdate', 'BlockedByAdminApproval') } { return 'waiting to start' }
        'UserEngaged' { return 'Windows waits until it thinks nobody is using the computer' }
        { $_ -in @('NeedNetwork', 'NeedNonMeteredNetwork', 'NeedUserAgreementForMeteredNetwork') } { return 'needs a normal internet connection, not a metered one' }
        'NeedMoreSpace' { return 'needs more free disk space' }
        'BatterySaverEnabled' { return 'battery saver is on' }
        'BlockedByBattery' { return 'the battery is low; plug in the charger' }
        'BlockedByActiveHours' { return 'Windows waits until active hours end' }
        { $_ -in @('ScheduledForMaintenance', 'PolicyScheduledInstallTime', 'DeferredForSustainableTime') } { return 'Windows has scheduled it for later' }
        { $_ -in @('NeedUserInteraction', 'NeedUserInteractionForEula', 'NeedUserInteractionForCta', 'NeedUserAgreementForPolicy') } { return 'Windows wants someone to approve it in Settings' }
        { $_ -in @('OtherUpdate', 'Exclusivity', 'BlockedBySerialization', 'ConflictClass', 'WaitingForLeadingUpdate', 'OtherUpdateReverting') } { return 'waiting for another update to finish' }
        { $_ -in @('BlockedByTooManyAttempts', 'BlockedByFailure', 'Demotion', 'BlockedByPostRebootFailure') } { return 'it failed recently, so Windows will try again later' }
        { $_ -in @('BlockedByAppClose', 'BlockedByAppRestart') } { return 'waiting for an open program to close' }
        'CompatibilityError' { return 'Windows found a problem that stops it on this computer' }
        'RepairInProgress' { return 'Windows is repairing itself first' }
        { $_ -in @('ReadyToReboot', 'ExternalReboot') } { return 'needs a restart' }
        default { return 'Windows is holding it for now' }
    }
}

function Get-SettingsProgressMessage {
    param($Item, [string]$Title)
    $name = Get-UpdateShortTitle $Title
    $progress = $Item.ActionProgress
    if ($null -eq $progress) {
        return ("Windows Settings: {0} ({1})." -f $name, (Get-SettingsReasonText ([string]$Item.AttentionRequiredInfo.Reason)))
    }
    $verb = switch -Regex ([string]$progress.Action) {
        'Download' { 'Downloading' }
        'Install' { 'Installing' }
        default { 'Working on' }
    }
    $percent = [double]$progress.Progress
    if ($percent -le 1) { $percent = $percent * 100 }
    return ("Windows Settings: {0} {1} ({2}%)" -f $verb, $name, [int][math]::Max(0, [math]::Min(100, $percent)))
}

# Right after Settings' own check Windows can return an offer before its name
# has loaded (seen on a 26H2 VM); later reads of the same offer carry it. Until
# then it is called what it is, never by its ID (the log lists the ID).
function Get-SettingsOfferTitle {
    param($Offer, $Item)
    foreach ($candidate in @($Item, $Offer)) {
        if ($null -ne $candidate -and -not [string]::IsNullOrWhiteSpace([string]$candidate.Title)) { return [string]$candidate.Title }
    }
    return 'An optional Windows update'
}

# Waits while Windows works on the approved offers. An offer Windows holds with
# no progress at all (for example "UserEngaged": Windows decided someone is
# using the PC, seen on a real run with nobody at it), or whose percentage
# stops moving, is waited on for StallSeconds only (twice that while Windows
# shows a percentage: an install can sit still for a while during servicing),
# so the update step always finishes; it is then listed with what is known and
# how to finish it from Settings. A download or install that keeps moving is
# waited for.
function Watch-SettingsOffers {
    param($Manager, $Administrator, $Offers, [datetime]$Deadline, $Outcome, [int]$PollSeconds = 5, [int]$IdleSeconds = 300, [int]$StallSeconds = 300)
    $open = [ordered]@{}
    foreach ($offer in $Offers) { $open[[string]$offer.UpdateId] = Get-SettingsOfferTitle -Offer $offer -Item $null }
    $started = [DateTime]::UtcNow
    $sawActivity = $false
    $lastMessage = ''
    $state = @{}
    $seen = @{}
    $stalled = $false
    $stillFor = 0
    $lastNews = ''
    $newsAt = $started
    while ($open.Count -gt 0 -and [DateTime]::UtcNow -lt $Deadline) {
        Start-Sleep -Seconds $PollSeconds
        $state = Get-SettingsUpdateState -Manager $Manager -Administrator $Administrator
        $completed = @{}
        try {
            foreach ($done in @($Manager.GetMostRecentCompletedUpdates(50))) { $completed[[string]$done.UpdateId] = $true }
        } catch { }
        $message = ''
        $fraction = $null
        foreach ($id in @($open.Keys)) {
            $title = $open[$id]
            $item = $state[$id]
            if ($null -eq $item) {
                # An offer can drop out of the lists while Windows re-scans,
                # so only one already seen in them counts as gone.
                if ($completed.ContainsKey($id)) {
                    $Outcome.Installed.Add($title)
                    $open.Remove($id)
                } elseif ($seen.ContainsKey($id)) {
                    $Outcome.Pending.Add(("{0} (no longer offered; check update history)" -f $title))
                    $open.Remove($id)
                }
                continue
            }
            $seen[$id] = $true
            if (-not [string]::IsNullOrWhiteSpace([string]$item.Title)) { $open[$id] = [string]$item.Title }
            $title = $open[$id]
            $reason = [string]$item.AttentionRequiredInfo.Reason
            $action = [string]$item.CurrentAction
            if ($reason -eq 'ReadyToReboot' -or $action -match 'Reboot|Restart|Commit') {
                $Outcome.Installed.Add($title)
                $Outcome.Restart = $true
                $open.Remove($id)
                continue
            }
            $result = $item.ActionResult
            if ($null -ne $result -and -not $result.Succeeded) {
                $code = if ($null -ne $result.ExtendedError) { '0x{0:X8}' -f $result.ExtendedError.HResult } else { 'no error code' }
                $Outcome.Failed.Add(("{0} ({1} failed, {2})" -f $title, [string]$result.Action, $code))
                $open.Remove($id)
                continue
            }
            if ($null -ne $item.ActionProgress -or ($reason -and $reason -notin @('None', 'SeekerUpdate'))) { $sawActivity = $true }
            if (-not $message) {
                $message = Get-SettingsProgressMessage -Item $item -Title $title
                if ($null -ne $item.ActionProgress) {
                    $value = [double]$item.ActionProgress.Progress
                    $fraction = if ($value -le 1) { $value } else { $value / 100 }
                }
            }
        }
        if ($message -and $message -ne $lastMessage) {
            $lastMessage = $message
            Write-StepProgress -State 'installing' -Progress $fraction -Message $message
        }
        if (-not $sawActivity -and ([DateTime]::UtcNow - $started).TotalSeconds -ge $IdleSeconds) { break }
        # Any download or install moving, or any change in why Windows waits, is news.
        $news = ''
        foreach ($id in @($open.Keys)) {
            $item = $state[$id]
            if ($null -eq $item) { continue }
            $news += ('{0}|{1}|{2}|{3};' -f $id, [string]$item.CurrentAction, $(if ($null -ne $item.ActionProgress) { [string]$item.ActionProgress.Progress } else { '' }), [string]$item.AttentionRequiredInfo.Reason)
        }
        if ($news -ne $lastNews) { $lastNews = $news; $newsAt = [DateTime]::UtcNow }
        # Nothing new for StallSeconds: Windows is holding it. An offer with a
        # percentage gets twice as long, since Windows may still be working on it.
        $working = $false
        foreach ($id in @($open.Keys)) {
            if ($null -ne $state[$id] -and $null -ne $state[$id].ActionProgress) { $working = $true }
        }
        $limit = if ($working) { 2 * $StallSeconds } else { $StallSeconds }
        $stillFor = ([DateTime]::UtcNow - $newsAt).TotalSeconds
        if ($sawActivity -and $stillFor -ge $limit) {
            $stalled = $true
            break
        }
    }
    foreach ($id in @($open.Keys)) {
        $item = $state[$id]
        $reason = if ($null -ne $item) { [string]$item.AttentionRequiredInfo.Reason } else { '' }
        if (-not $sawActivity) {
            $Outcome.Pending.Add(("{0} (Windows did not start it; select Download & install in Settings > Windows Update)" -f $open[$id]))
        } elseif ($reason -eq 'ExternalReboot') {
            $Outcome.Restart = $true
            $Outcome.Pending.Add(("{0} (Windows needs a restart before it installs this)" -f $open[$id]))
        } elseif ($stalled -and $null -ne $item -and $null -ne $item.ActionProgress) {
            $value = [double]$item.ActionProgress.Progress
            if ($value -le 1) { $value = $value * 100 }
            # Only what is known: it did not move for that long (Windows may still be on it).
            $noun = if ([string]$item.ActionProgress.Action -match 'Download') { 'download' } else { 'install' }
            $minutes = [int][math]::Round($stillFor / 60)
            $span = if ($stillFor -lt 60) { '{0} seconds' -f [int]$stillFor } elseif ($minutes -eq 1) { '1 minute' } else { '{0} minutes' -f $minutes }
            $Outcome.Pending.Add(("{0} (its {1} stayed at {2}% for {3}; Windows may finish it by itself, or install it later from Settings > Windows Update)" -f $open[$id], $noun, [int][math]::Max(0, [math]::Min(100, $value)), $span))
        } elseif ($null -ne $item -and $null -ne $item.ActionProgress) {
            # Windows carries on after the step ends (seen on a lab VM: the
            # Preview update kept installing once the time limit passed).
            $value = [double]$item.ActionProgress.Progress
            if ($value -le 1) { $value = $value * 100 }
            $verb = if ([string]$item.ActionProgress.Action -match 'Download') { 'downloading' } else { 'installing' }
            $Outcome.Pending.Add(("{0} (still {1} in Windows Update, {2}%; it continues in the background)" -f $open[$id], $verb, [int][math]::Max(0, [math]::Min(100, $value))))
        } elseif ($stalled) {
            $Outcome.Pending.Add(("{0} (Windows did not start it: {1}. Install it later from Settings > Windows Update > Download & install)" -f $open[$id], (Get-SettingsReasonText $reason)))
        } else {
            $Outcome.Pending.Add(("{0} (still in progress in Windows Update: {1})" -f $open[$id], (Get-SettingsReasonText $reason)))
        }
    }
}

function Invoke-SettingsOffers {
    param([hashtable]$Handled, $Outcome, [switch]$FeatureOnly)
    try {
        $null = [Windows.Management.Update.WindowsUpdateManager, Windows.Management.Update, ContentType=WindowsRuntime]
        $null = [Windows.Management.Update.WindowsUpdateAdministrator, Windows.Management.Update, ContentType=WindowsRuntime]
        $manager = [Windows.Management.Update.WindowsUpdateManager]::new('ComputerCheckUpKit')
    } catch {
        Write-Output 'The Windows Settings update engine is not available on this Windows version; the Windows Update results stand.'
        return
    }
    $budget = [math]::Min(3600, (Get-RemainingSeconds) - 300)
    if ($budget -lt 300) {
        $Outcome.Pending.Add('Offers listed only in Windows Settings (setup ran out of time; run it again)')
        return
    }
    $deadline = [DateTime]::UtcNow.AddSeconds($budget)
    Write-StepProgress -State 'running' -Progress $null -Message 'Checking Windows Settings for updates it offers only on request, such as Preview updates.'
    $offers = @()
    try {
        $scanned = Wait-SettingsScan -Manager $manager -Administrator $null
        foreach ($item in @($manager.GetApplicableUpdates())) {
            if ($FeatureOnly -and -not $item.IsFeatureUpdate) { continue }
            if ($item.IsSeeker -and -not $Handled.ContainsKey((Get-SettingsOfferKey $item.UpdateId))) { $offers += $item }
        }
    } catch {
        Write-Output ("The Windows Settings check did not finish: {0}" -f $_.Exception.Message)
        return
    }
    Write-Output ("Windows Settings check finished: {0}; offers the Windows Update search did not return: {1}" -f $scanned, $offers.Count)
    foreach ($offer in $offers) {
        Write-Output ("  - {0} [{1}]{2}" -f (Get-SettingsOfferTitle -Offer $offer -Item $null), $offer.UpdateId, $(if ($offer.IsFeatureUpdate) { ' (Windows version update)' } else { '' }))
    }
    if ($offers.Count -eq 0) { return }

    $existing = ''
    try { $existing = [string][Windows.Management.Update.WindowsUpdateAdministrator]::GetRegisteredAdministratorName() } catch { }
    if ($existing -and $existing -ne $script:SettingsAdministratorName) {
        foreach ($offer in $offers) { $Outcome.Pending.Add(("{0} (Windows Update on this PC is managed by {1})" -f (Get-SettingsOfferTitle -Offer $offer -Item $null), $existing)) }
        return
    }
    $registered = $false
    try {
        if ($existing -eq $script:SettingsAdministratorName) {
            # Left over from an interrupted run: remove it before registering.
            [void][Windows.Management.Update.WindowsUpdateAdministrator]::UnregisterForAdministration($script:SettingsAdministratorName)
        }
        $status = [Windows.Management.Update.WindowsUpdateAdministrator]::RegisterForAdministration($script:SettingsAdministratorName, [Windows.Management.Update.WindowsUpdateAdministratorOptions]::None)
        Write-Output ("Windows Update administrator registration: {0}" -f $status)
        if ([string]$status -ne 'Succeeded') {
            foreach ($offer in $offers) { $Outcome.Pending.Add(("{0} (Windows did not allow approval: {1})" -f (Get-SettingsOfferTitle -Offer $offer -Item $null), $status)) }
            return
        }
        $registered = $true
        $administrator = [Windows.Management.Update.WindowsUpdateAdministrator]::GetRegisteredAdministrator($script:SettingsAdministratorName).Administrator
        [void](Wait-SettingsScan -Manager $manager -Administrator $administrator)
        $fresh = Get-SettingsUpdateState -Manager $manager -Administrator $administrator
        $approved = New-Object System.Collections.ArrayList
        foreach ($offer in $offers) {
            $name = Get-SettingsOfferTitle -Offer $offer -Item $fresh[[string]$offer.UpdateId]
            try {
                $data = [Windows.Management.Update.WindowsUpdateApprovalData]::new()
                $data.Seeker = $false
                $data.OptOutOfAutoReboot = $true
                $administrator.ApproveWindowsUpdate([string]$offer.UpdateId, $data)
                [void]$approved.Add($offer)
                Write-Output ("Approved from Windows Settings: {0}" -f $name)
            } catch {
                $Outcome.Pending.Add(("{0} (Windows did not accept the approval: {1})" -f $name, $_.Exception.Message))
            }
        }
        if ($approved.Count -eq 0) { return }
        try { $administrator.StartAdministratorScan() } catch { }
        Watch-SettingsOffers -Manager $manager -Administrator $administrator -Offers $approved -Deadline $deadline -Outcome $Outcome
    } catch {
        $Outcome.Pending.Add(("Offers listed only in Windows Settings ({0})" -f $_.Exception.Message))
    } finally {
        if ($registered) {
            try {
                Write-Output ("Windows Update administrator removed: {0}" -f [Windows.Management.Update.WindowsUpdateAdministrator]::UnregisterForAdministration($script:SettingsAdministratorName))
            } catch {
                $Outcome.Failed.Add('The temporary Windows Update administrator could not be removed; run setup again')
            }
        }
    }
}

# Windows version upgrade (Mode Upgrade, owner request 2026-11-06). The
# baseline is the newest Windows 11 version this release was built for and the
# only version the pinned enablement package below installs; change it
# together with app/toolkit/windows_version.py and the package pins.
$script:BaselineWindowsVersion = '26H2'
$script:BaselineWindowsBuild = 26300
# The version this run moves to (owner request 2026-11-11): -TargetVersion and
# -TargetBuild, which Onsite Tech Toolkit reads from Microsoft's release
# information, never older than the baseline. A newer version always comes
# from Windows Update.
function Get-WindowsVersionRank {
    param([string]$Version)
    return [int]$Version.Substring(0, 2) * 10 + [int]$Version.Substring(3, 1)
}
$script:TargetWindowsVersion = $TargetVersion.ToUpperInvariant()
$script:TargetWindowsBuild = $TargetBuild
if ((Get-WindowsVersionRank $script:TargetWindowsVersion) -le (Get-WindowsVersionRank $script:BaselineWindowsVersion) -or
    $script:TargetWindowsBuild -le $script:BaselineWindowsBuild) {
    $script:TargetWindowsVersion = $script:BaselineWindowsVersion
    $script:TargetWindowsBuild = $script:BaselineWindowsBuild
}
# Versions asked for in this run, newest first; a fallback adds the baseline.
$script:UpgradeVersions = New-Object System.Collections.Generic.List[string]
$script:UpgradeVersions.Add($script:TargetWindowsVersion)
# 24H2 and 25H2 share 26H2's servicing branch, so Microsoft's small 26H2
# enablement package turns 26H2 on. Each file is fixed by URL, size and SHA-256
# (its Microsoft file name carries the matching SHA-1) and must also carry a
# valid Microsoft Corporation signature. Other versions use Windows Update.
$script:EnablementKb = 'KB5121794'
$script:EnablementSourceBuilds = @(26100, 26200)
$script:EnablementPackages = @{
    'AMD64' = @{
        Uri = 'https://catalog.sf.dl.delivery.mp.microsoft.com/filestreamingservice/files/94520a88-858f-4832-a57d-7211f6d84a4e/public/Windows11.0-KB5121794-x64_5e20a3cce48d6611b16bdec42b07167f5456586a.msu'
        Size = 177535
        Sha256 = 'BF43EB13B7EBDE920C2201473BFD5C531B45E0F46ACD8E0843F27F9744FB4B43'
    }
    'ARM64' = @{
        Uri = 'https://catalog.sf.dl.delivery.mp.microsoft.com/filestreamingservice/files/9d8dc3d0-9cbf-4eb1-9411-722e3e6a19b3/public/Windows11.0-KB5121794-arm64_77a76caf2d362bb293a4d18058388f2717365abe.msu'
        Size = 178969
        Sha256 = '367E77739B3B09DC8C48553F9853BF53042F052DDAADC07ED025B83BB1D53A9D'
    }
}
# Windows Update offers a newer version on request when these policies name
# it; the deferral and block values that would hide it are lifted meanwhile.
# Every value is put back in the main finally block.
$script:TargetPolicyPath = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'
$script:TargetPolicyNames = @('ProductVersion', 'TargetReleaseVersion', 'TargetReleaseVersionInfo', 'DeferFeatureUpdates', 'DeferFeatureUpdatesPeriodInDays', 'DisableOSUpgrade')

function Get-WindowsVersionFacts {
    $current = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $environment = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment'
    $build = 0
    [void][int]::TryParse([string]$current.CurrentBuildNumber, [ref]$build)
    $family = if ($build -ge 22000) { 'Windows 11' } else { 'Windows 10' }
    $version = [string]$current.DisplayVersion
    $name = if ($version -match '\A\d{2}H\d\z') { "$family $version" } else { "$family build $build" }
    return @{
        Build = $build
        Ubr = [int]$current.UBR
        Name = $name
        Edition = [string]$current.EditionID
        Client = ([string]$current.InstallationType -eq 'Client')
        Architecture = [string]$environment.PROCESSOR_ARCHITECTURE
    }
}

function Test-RestartPending {
    foreach ($key in @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending',
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired'
    )) {
        if (Test-Path -LiteralPath $key) { return $true }
    }
    return $false
}

function New-UpgradeWorkFolder {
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
    $windows = [Environment]::GetFolderPath([Environment+SpecialFolder]::Windows)
    $path = Join-Path $windows ('Temp\CheckUpKit-WindowsVersion-' + [guid]::NewGuid().ToString('N'))
    if (Test-Path -LiteralPath $path) { throw 'The upgrade work folder already exists.' }
    # Created with its administrators-only DACL in one call, so no other
    # account can replace the package between verification and DISM.
    [void][IO.Directory]::CreateDirectory($path, $security)
    $owner = (Get-Acl -LiteralPath $path).GetOwner([Security.Principal.SecurityIdentifier]).Value
    if ($owner -notin @('S-1-5-32-544', 'S-1-5-18')) { throw 'The upgrade work folder has an unexpected owner.' }
    return $path
}

function Receive-EnablementPackage {
    param([hashtable]$Package, [string]$Path)
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $request = [Net.HttpWebRequest][Net.WebRequest]::Create($Package.Uri)
    $request.Method = 'GET'
    $request.Timeout = 60000
    $request.ReadWriteTimeout = 60000
    $request.AllowAutoRedirect = $false
    $response = $null
    $source = $null
    $target = $null
    try {
        $response = [Net.HttpWebResponse]$request.GetResponse()
        if ($response.ResponseUri.AbsoluteUri -ne $Package.Uri -or $response.ContentLength -gt $Package.Size) {
            throw 'The response was not the pinned Microsoft file.'
        }
        $source = $response.GetResponseStream()
        $target = [IO.File]::Open($Path, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
        $buffer = New-Object byte[] 65536
        $total = 0L
        while (($read = $source.Read($buffer, 0, $buffer.Length)) -gt 0) {
            $total += $read
            if ($total -gt $Package.Size) { throw 'The download is larger than the pinned file.' }
            $target.Write($buffer, 0, $read)
        }
    } finally {
        if ($null -ne $target) { $target.Dispose() }
        if ($null -ne $source) { $source.Dispose() }
        if ($null -ne $response) { $response.Dispose() }
    }
}

function Test-EnablementPackage {
    param([hashtable]$Package, [string]$Path)
    if ((Get-Item -LiteralPath $Path -Force).Length -ne $Package.Size) { return $false }
    if ((Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash -ne $Package.Sha256) { return $false }
    $signature = Get-AuthenticodeSignature -LiteralPath $Path
    return ($signature.Status -eq [Management.Automation.SignatureStatus]::Valid -and
        $null -ne $signature.SignerCertificate -and
        $signature.SignerCertificate.Subject -match '(?:^|,\s*)CN=Microsoft Corporation(?:,|$)' -and
        $signature.SignerCertificate.Subject -match '(?:^|,\s*)O=Microsoft Corporation(?:,|$)')
}

function Test-EnablementPending {
    # Installed but not yet active: the build changes only after the restart.
    $pattern = '{0}|{1}Enablement' -f [regex]::Escape($script:EnablementKb), $script:BaselineWindowsVersion
    try {
        return [bool](@(Get-WindowsPackage -Online -ErrorAction Stop) | Where-Object {
            $_.PackageName -match $pattern -and [string]$_.PackageState -in @('InstallPending', 'Installed')
        })
    } catch {
        return $false
    }
}

function Install-EnablementPackage {
    param([string]$Path)
    $dism = Join-Path ([Environment]::SystemDirectory) 'dism.exe'
    $process = Start-Process -FilePath $dism -ArgumentList @('/Online', '/Add-Package', "/PackagePath:`"$Path`"", '/Quiet', '/NoRestart') -WindowStyle Hidden -Wait -PassThru
    return [int]$process.ExitCode
}

function Test-EnablementSource {
    param([hashtable]$Facts)
    return ($script:EnablementSourceBuilds -contains $Facts.Build -and $null -ne $script:EnablementPackages[$Facts.Architecture])
}

# Writes the final marker itself, or sets $script:UpgradeRoute to
# 'WindowsUpdate' when the upgrade must come from Windows Update with the
# target-version policy. Called as a statement so its markers reach stdout.
function Invoke-WindowsVersionUpgrade {
    param([hashtable]$Facts)
    $script:UpgradeRoute = 'Handled'
    $newest = "Windows 11 $script:TargetWindowsVersion"
    Write-Output ("Windows version: {0} (build {1}.{2}, {3}, {4})" -f $Facts.Name, $Facts.Build, $Facts.Ubr, $Facts.Edition, $Facts.Architecture)
    Write-Output ("Target: {0} (build {1}); built-in baseline: Windows 11 {2}." -f $newest, $script:TargetWindowsBuild, $script:BaselineWindowsVersion)
    if (-not $Facts.Client) {
        Write-StepProgress -State 'bypassed' -Progress 1 -Message 'Bypassed - this is not a Windows client PC, so its Windows version is left as it is.'
        return
    }
    if ($Facts.Edition -match '\A(IoT)?EnterpriseSN?\z') {
        Write-StepProgress -State 'bypassed' -Progress 1 -Message ("Bypassed - {0} is an LTSC edition, which stays on its Windows version." -f $Facts.Name)
        return
    }
    # A build at or above the target's is current; this also covers versions
    # that ship only on new devices (26H1, build 28000).
    if ($Facts.Build -ge $script:TargetWindowsBuild) {
        Write-StepProgress -State 'bypassed' -Progress 1 -Message ("Bypassed - {0} is already on the newest Windows version." -f $Facts.Name)
        return
    }
    if ($Facts.Build -lt 19041) {
        Write-StepProgress -State 'attention' -Progress 1 -Message ("{0} is too old to upgrade from here. Update it to Windows 10 22H2 first, then run setup again." -f $Facts.Name)
        return
    }
    # The pinned package installs only the baseline version.
    if ($script:TargetWindowsVersion -ne $script:BaselineWindowsVersion -or -not (Test-EnablementSource -Facts $Facts)) {
        Write-Output ("{0} gets {1} from Windows Update." -f $Facts.Name, $newest)
        $script:UpgradeRoute = 'WindowsUpdate'
        return
    }
    Invoke-EnablementUpgrade -Facts $Facts
}

# The pinned baseline enablement package. Writes the final marker itself, or
# sets $script:UpgradeRoute to 'WindowsUpdate' when Windows Update must
# install the baseline instead.
function Invoke-EnablementUpgrade {
    param([hashtable]$Facts)
    $script:UpgradeRoute = 'Handled'
    $newest = "Windows 11 $script:BaselineWindowsVersion"
    $package = $script:EnablementPackages[$Facts.Architecture]
    if ($script:EnablementSourceBuilds -notcontains $Facts.Build -or $null -eq $package) {
        $script:UpgradeRoute = 'WindowsUpdate'
        return
    }
    Write-StepProgress -State 'running' -Progress $null -Message ("Checking whether {0} is already installed and waiting for a restart." -f $newest)
    if (Test-EnablementPending) {
        Write-StepProgress -State 'done' -Progress 1 -RestartRequired $true -Message ("{0} is installed and waits for a restart. Restart to finish the upgrade from {1}." -f $newest, $Facts.Name)
        return
    }
    $folder = $null
    try {
        $folder = New-UpgradeWorkFolder
        $path = Join-Path $folder ([IO.Path]::GetFileName(([Uri]$package.Uri).AbsolutePath))
        Write-StepProgress -State 'downloading' -Progress $null -Message ("Downloading Microsoft's {0} enablement package ({1})." -f $newest, $script:EnablementKb)
        $verified = $false
        try {
            Receive-EnablementPackage -Package $package -Path $path
            $verified = Test-EnablementPackage -Package $package -Path $path
            if (-not $verified) { Write-Output 'The download was not the pinned, Microsoft-signed enablement package.' }
        } catch {
            Write-Output ("The enablement package download failed: {0}" -f $_.Exception.Message)
        }
        if (-not $verified) {
            Write-Output 'Using Windows Update for the upgrade instead.'
            $script:UpgradeRoute = 'WindowsUpdate'
            return
        }
        Write-StepProgress -State 'installing' -Progress $null -Message ("Installing {0} with Windows servicing. This takes a few minutes; the PC does not restart now." -f $newest)
        $exitCode = Install-EnablementPackage -Path $path
        Write-Output ("DISM exit code: {0} (0x{1:X8})" -f $exitCode, $exitCode)
        if ($exitCode -in @(0, 3010)) {
            Write-StepProgress -State 'done' -Progress 1 -RestartRequired $true -Message ("Installed {0} ({1}). Restart to finish the upgrade from {2}." -f $newest, $script:EnablementKb, $Facts.Name)
            return
        }
        # 0x800F081E: the package does not apply yet; it needs a newer monthly update.
        if ($exitCode -eq -2146498530) {
            if (Test-RestartPending) {
                Write-StepProgress -State 'attention' -Progress 1 -RestartRequired $true -Message ("{0} needs Windows updates that wait for a restart. Restart, then run setup again to finish the upgrade." -f $newest)
                return
            }
            Write-Output 'The enablement package needs a newer monthly update first; using Windows Update.'
            $script:UpgradeRoute = 'WindowsUpdate'
            return
        }
        Write-StepProgress -State 'attention' -Progress 1 -Message ("{0} did not install (Windows servicing error 0x{1:X8}). Restart, then run setup again." -f $newest, $exitCode)
        return
    } finally {
        if ($folder) { Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

function Get-TargetPolicyState {
    $state = @{ KeyExisted = (Test-Path -LiteralPath $script:TargetPolicyPath); Values = @{} }
    if ($state.KeyExisted) {
        $key = Get-Item -LiteralPath $script:TargetPolicyPath
        foreach ($name in $script:TargetPolicyNames) {
            if ($key.GetValueNames() -contains $name) {
                $state.Values[$name] = @{ Value = $key.GetValue($name, $null, 'DoNotExpandEnvironmentNames'); Kind = $key.GetValueKind($name) }
            }
        }
    }
    return $state
}

function Set-TargetPolicy {
    param([ValidatePattern('\A\d{2}H[12]\z')][string]$Version = $script:TargetWindowsVersion)
    if (-not (Test-Path -LiteralPath $script:TargetPolicyPath)) { [void](New-Item -Path $script:TargetPolicyPath -Force) }
    foreach ($name in @('DeferFeatureUpdates', 'DeferFeatureUpdatesPeriodInDays', 'DisableOSUpgrade')) {
        Remove-ItemProperty -LiteralPath $script:TargetPolicyPath -Name $name -ErrorAction SilentlyContinue
    }
    Set-ItemProperty -LiteralPath $script:TargetPolicyPath -Name ProductVersion -Value 'Windows 11' -Type String
    Set-ItemProperty -LiteralPath $script:TargetPolicyPath -Name TargetReleaseVersion -Value 1 -Type DWord
    Set-ItemProperty -LiteralPath $script:TargetPolicyPath -Name TargetReleaseVersionInfo -Value $Version -Type String
}

# Whether a Windows Update search result offers the version asked for: any
# update whose title names it (for example "Windows 11, version 26H2").
function Test-VersionOffered {
    param($Updates, [string]$Version)
    $pattern = '\b{0}\b' -f [regex]::Escape($Version)
    for ($index = 0; $index -lt $Updates.Count; $index++) {
        if ([string]$Updates.Item($index).Title -match $pattern) { return $true }
    }
    return $false
}

# A newer target that Windows Update does not offer this PC yet: a PC below
# the baseline still moves to the baseline in this step.
function Test-BaselineFallback {
    param($Updates, [hashtable]$Facts)
    return ($script:TargetWindowsVersion -ne $script:BaselineWindowsVersion -and
        $Facts.Build -lt $script:BaselineWindowsBuild -and
        -not (Test-VersionOffered -Updates $Updates -Version $script:TargetWindowsVersion))
}

function Restore-TargetPolicy {
    param([hashtable]$State)
    if (-not (Test-Path -LiteralPath $script:TargetPolicyPath)) { return }
    foreach ($name in $script:TargetPolicyNames) {
        if ($State.Values.ContainsKey($name)) {
            Set-ItemProperty -LiteralPath $script:TargetPolicyPath -Name $name -Value $State.Values[$name].Value -Type $State.Values[$name].Kind
        } else {
            Remove-ItemProperty -LiteralPath $script:TargetPolicyPath -Name $name -ErrorAction SilentlyContinue
        }
    }
    if (-not $State.KeyExisted) {
        $key = Get-Item -LiteralPath $script:TargetPolicyPath
        if ($key.ValueCount -eq 0 -and $key.SubKeyCount -eq 0) { Remove-Item -LiteralPath $script:TargetPolicyPath -Force }
    }
}

function Write-UpgradeOutcome {
    param($Installed, $Problems, [bool]$RestartRequired, [string]$From, [switch]$SearchIncomplete)
    # Name the version Windows Update actually installed: the target, or the
    # baseline after a fallback.
    $version = $null
    $upgrade = @()
    foreach ($candidate in $script:UpgradeVersions) {
        $pattern = '\b{0}\b' -f [regex]::Escape($candidate)
        $upgrade = @($Installed | Where-Object { $_ -match $pattern })
        if ($upgrade.Count -gt 0) { $version = $candidate; break }
    }
    $asked = "Windows 11 {0}" -f $script:UpgradeVersions[$script:UpgradeVersions.Count - 1]
    $others = $Installed.Count - $upgrade.Count
    if ($null -ne $version) {
        $state = if ($Problems.Count -gt 0) { 'attention' } else { 'done' }
        $tail = if ($Problems.Count -gt 0) { "; {0} other item(s) need attention" -f $Problems.Count } elseif ($others -gt 0) { " and {0} other update(s)" -f $others } else { '' }
        Write-StepProgress -State $state -Progress 1 -RestartRequired $true -Message ("Windows Update installed Windows 11 {0}{1}. Restart to finish the upgrade from {2}." -f $version, $tail, $From)
    } elseif ($RestartRequired) {
        Write-StepProgress -State 'attention' -Progress 1 -RestartRequired $true -Message ("Installed {0} update(s) that {1} needs first. Restart, then run setup again to finish the upgrade." -f $Installed.Count, $asked)
    } elseif ($SearchIncomplete -and $Problems.Count -gt 0) {
        $text = "{0} was not installed: {1}" -f $asked, (@($Problems)[0])
        if ($text.Length -gt 178) { $text = $text.Substring(0, 175).TrimEnd() + '...' }
        Write-StepProgress -State 'attention' -Progress 1 -Message $text
    } elseif ($SearchIncomplete) {
        Write-StepProgress -State 'attention' -Progress 1 -Message ("Windows Update could search only partly and did not find {0}. Restart this PC, then check again." -f $asked)
    } else {
        $names = 'Windows 11 ' + ($script:UpgradeVersions -join ' or ')
        Write-Output "Microsoft's Windows 11 Installation Assistant (https://www.microsoft.com/software-download/windows11) can still upgrade this PC; it restarts the PC by itself when it finishes."
        Write-StepProgress -State 'attention' -Progress 1 -Message ("Windows Update did not offer {0} for this PC, even when asked. It may be on hold for this hardware; see the technical log." -f $names)
    }
}

$policyPath = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU'
$policyExists = Test-Path -LiteralPath $policyPath
$propertyExisted = $false
$originalValue = $null
if ($policyExists) {
    $property = Get-ItemProperty -LiteralPath $policyPath -Name UseWUServer -ErrorAction SilentlyContinue
    if ($null -ne $property -and $null -ne $property.UseWUServer) {
        $propertyExisted = $true
        $originalValue = [int]$property.UseWUServer
    }
}
$policyChanged = $false
$targetPolicyState = $null
$targetPolicyChanged = $false
$upgradeFrom = ''
if ($Mode -eq 'Upgrade') {
    $facts = Get-WindowsVersionFacts
    $upgradeFrom = $facts.Name
    Invoke-WindowsVersionUpgrade -Facts $facts
    if ($script:UpgradeRoute -ne 'WindowsUpdate') { exit 0 }
}

try {
    if ($Mode -eq 'Upgrade') {
        $targetPolicyState = Get-TargetPolicyState
        $targetPolicyChanged = $true
        Set-TargetPolicy -Version $script:TargetWindowsVersion
        Write-Output ("Temporarily asking Windows Update for Windows 11 {0} (target-version policy)." -f $script:TargetWindowsVersion)
    }
    if ($Mode -in @('Download', 'InstallDownloaded', 'Install', 'Upgrade') -and $BypassWsus -and $policyExists) {
        if (-not $propertyExisted -or $originalValue -ne 0) {
            Set-ItemProperty -LiteralPath $policyPath -Name UseWUServer -Value 0 -Type DWord
            $policyChanged = $true
            Restart-Service -Name wuauserv -Force
            Write-Output 'Temporarily bypassing WSUS for this update session.'
        }
    }
    if ($targetPolicyChanged -and -not $policyChanged) { Restart-Service -Name wuauserv -Force }

    # Every update Windows offers installs (owner decisions 2026-11-05):
    # drivers, browse-only offers such as monthly Preview updates, and Windows
    # version updates. Offers that Windows Settings lists only on request are
    # handled after this search by Invoke-SettingsOffers.
    $updateCriteria = "(IsInstalled=0 and Type='Software' and IsHidden=0) or (IsInstalled=0 and Type='Driver' and IsHidden=0) or (IsInstalled=0 and IsHidden=0 and BrowseOnly=1)"
    Write-StepProgress -State 'running' -Progress $null -Message 'Searching for Windows updates, including optional updates and drivers.'
    try {
        $session = New-Object -ComObject Microsoft.Update.Session
        $searcher = $session.CreateUpdateSearcher()
        $search = Search-WuaUpdates -Searcher $searcher -Criteria $updateCriteria
    } catch {
        $reason = Get-WuaFailureReason -ErrorRecord $_
        Write-StepProgress -State 'attention' -Progress 1 -Message $reason
        throw $reason
    }
    if ([int]$search.ResultCode -notin @(2, 3)) {
        Write-StepProgress -State 'attention' -Progress 1 -Message ("Windows Update search was incomplete (result code {0}). Check the network and Windows Update service, then retry." -f $search.ResultCode)
        throw "Windows Update search was incomplete (result code $($search.ResultCode)). Check the network and Windows Update service, then retry."
    }
    $searchIncomplete = ([int]$search.ResultCode -eq 3)
    if ($Mode -eq 'Upgrade' -and -not $searchIncomplete -and (Test-BaselineFallback -Updates $search.Updates -Facts $facts)) {
        # Windows Update does not offer the newer target to this PC yet, and
        # the PC is older than the baseline: move it to the baseline instead,
        # with the pinned package where it applies, otherwise Windows Update.
        # The policies set above are restored in finally either way.
        Write-Output ("Windows Update does not offer Windows 11 {0} to this PC yet; using Windows 11 {1} instead." -f $script:TargetWindowsVersion, $script:BaselineWindowsVersion)
        $script:UpgradeVersions.Add($script:BaselineWindowsVersion)
        if (Test-EnablementSource -Facts $facts) {
            Invoke-EnablementUpgrade -Facts $facts
            if ($script:UpgradeRoute -ne 'WindowsUpdate') { exit 0 }
        }
        Set-TargetPolicy -Version $script:BaselineWindowsVersion
        Restart-Service -Name wuauserv -Force
        Write-Output ("Temporarily asking Windows Update for Windows 11 {0} (target-version policy)." -f $script:BaselineWindowsVersion)
        Write-StepProgress -State 'running' -Progress $null -Message ("Searching Windows Update for Windows 11 {0}." -f $script:BaselineWindowsVersion)
        $session = New-Object -ComObject Microsoft.Update.Session
        $searcher = $session.CreateUpdateSearcher()
        $search = Search-WuaUpdates -Searcher $searcher -Criteria $updateCriteria
        if ([int]$search.ResultCode -eq 3) { $searchIncomplete = $true }
        if ([int]$search.ResultCode -notin @(2, 3)) {
            throw "Windows Update search was incomplete (result code $($search.ResultCode)). Check the network and Windows Update service, then retry."
        }
    }
    $collection = New-Object -ComObject Microsoft.Update.UpdateColl
    $attempted = @{}
    $optionalCount = 0
    for ($index = 0; $index -lt $search.Updates.Count; $index++) {
        $update = $search.Updates.Item($index)
        # The Windows version step takes only the Windows version update; the
        # other updates and drivers belong to the Install Windows updates step.
        if ($Mode -eq 'Upgrade' -and -not (Test-WindowsVersionUpdate $update)) { continue }
        $attempted[(Get-WuaUpdateKey $update)] = $true
        if ($update.BrowseOnly -or -not $update.AutoSelectOnWebSites -or (Test-WindowsVersionUpdate $update)) { $optionalCount++ }
        [void]$collection.Add($update)
    }
    Write-Output ("Applicable updates: {0}" -f $collection.Count)
    for ($index = 0; $index -lt $collection.Count; $index++) {
        Write-Output ("  - {0}{1}" -f $collection.Item($index).Title, (Get-WuaKindNote $collection.Item($index)))
    }
    if ($Mode -eq 'Check' -and $searchIncomplete) {
        Write-StepProgress -State 'attention' -Progress 1 -Message ("Windows Update could search only partly. Applicable updates found: {0}." -f $collection.Count)
        exit 0
    }
    if ($Mode -eq 'Check') {
        Write-StepProgress -State 'done' -Progress 1 -Message ("Windows Update check finished. Applicable updates: {0}." -f $collection.Count)
        exit 0
    }
    if ($collection.Count -eq 0 -and $Mode -eq 'Download') {
        if ($searchIncomplete) {
            Write-StepProgress -State 'attention' -Progress 1 -Message 'Windows Update could search only partly; nothing to download yet. The install step searches again.'
            exit 0
        }
        Write-StepProgress -State 'ready' -Progress 1 -Message 'Nothing to download now. The install step also checks offers Windows Settings lists only on request, such as Preview updates.'
        exit 0
    }

    $installedTitles = New-Object System.Collections.Generic.List[string]
    $problems = New-Object System.Collections.Generic.List[string]
    $restartRequired = $false
    $installResultCode = 2
    if ($collection.Count -gt 0) {
        $found = "Found {0} update(s), {1} optional: " -f $collection.Count, $optionalCount
        Write-StepProgress -State 'running' -Progress $null -Message ($found + (Get-UpdateListText -Updates $collection -Budget (178 - $found.Length)))
        for ($index = 0; $index -lt $collection.Count; $index++) {
            $update = $collection.Item($index)
            if (-not $update.EulaAccepted) { $update.AcceptEula() }
        }

        $downloadAttention = $false
        if ($Mode -in @('Download', 'Install', 'Upgrade')) {
            $needed = New-Object -ComObject Microsoft.Update.UpdateColl
            for ($index = 0; $index -lt $collection.Count; $index++) {
                if (-not $collection.Item($index).IsDownloaded) { [void]$needed.Add($collection.Item($index)) }
            }
            if ($needed.Count -gt 0) {
                Write-StepProgress -State 'downloading' -Progress $null -Message ("Starting download for {0} Windows update(s)." -f $needed.Count)
                $downloader = $session.CreateUpdateDownloader()
                $downloader.Updates = $needed
                $downloadResult = $null
                Invoke-WuaDownload -Downloader $downloader -Result ([ref]$downloadResult)
                if ([int]$downloadResult.ResultCode -eq 3) {
                    $downloadAttention = $true
                } elseif ([int]$downloadResult.ResultCode -ne 2) {
                    throw "Windows Update download failed (result code $($downloadResult.ResultCode)). Retry to process remaining updates."
                }
            }
        }

        $ready = New-Object -ComObject Microsoft.Update.UpdateColl
        for ($index = 0; $index -lt $collection.Count; $index++) {
            if ($collection.Item($index).IsDownloaded) { [void]$ready.Add($collection.Item($index)) }
        }
        $notDownloaded = [int]$collection.Count - [int]$ready.Count
        if ($Mode -eq 'Download') {
            if ($searchIncomplete) {
                Write-StepProgress -State 'attention' -Progress 1 -Message ("Downloaded {0} update(s); Windows Update could search only partly. The install step searches again." -f $ready.Count)
            } elseif ($downloadAttention -or $notDownloaded -gt 0) {
                Write-StepProgress -State 'attention' -Progress 1 -Message ("Downloaded {0} update(s), but {1} still need download attention. Installation will continue with usable content." -f $ready.Count, $notDownloaded)
            } else {
                Write-StepProgress -State 'ready' -Progress 1 -Message ("Downloaded {0} Windows update(s). They install in a later step, after the apps." -f $ready.Count)
            }
            exit 0
        }
        if ($ready.Count -eq 0) {
            $problems.Add('No Windows updates were downloaded and ready to install; retry Windows Update afterward')
        } else {
            Install-WuaCollection -Session $session -Ready $ready -Installed $installedTitles -Problems $problems -RestartRequired ([ref]$restartRequired) -ResultCode ([ref]$installResultCode) -FailHard
        }
        if ($installResultCode -eq 3 -or $downloadAttention -or $notDownloaded -gt 0) {
            Write-Output 'The first Windows Update pass finished with items that need attention.'
            if ($notDownloaded -gt 0 -and $ready.Count -gt 0) { $problems.Add(("{0} update(s) did not finish downloading" -f $notDownloaded)) }
        }

        # Some updates are offered only once others are installed (a newer
        # cumulative update, an update that needs the latest servicing stack).
        # Search again and install what is new, up to two more passes.
        for ($round = 2; $round -le 3 -and $installedTitles.Count -gt 0; $round++) {
            if ((Get-RemainingSeconds) -lt 1200) { break }
            Write-StepProgress -State 'running' -Progress $null -Message 'Checking whether Windows Update offers more updates now that those are installed.'
            $again = Search-WuaUpdates -Searcher $searcher -Criteria $updateCriteria
            if ([int]$again.ResultCode -eq 3) { $searchIncomplete = $true }
            if ([int]$again.ResultCode -notin @(2, 3)) {
                $problems.Add(("The follow-up Windows Update search was incomplete (result code {0})" -f $again.ResultCode))
                break
            }
            $next = New-Object -ComObject Microsoft.Update.UpdateColl
            for ($index = 0; $index -lt $again.Updates.Count; $index++) {
                $update = $again.Updates.Item($index)
                if ($Mode -eq 'Upgrade' -and -not (Test-WindowsVersionUpdate $update)) { continue }
                $key = Get-WuaUpdateKey $update
                if ($attempted.ContainsKey($key)) { continue }
                $attempted[$key] = $true
                if (-not $update.EulaAccepted) { $update.AcceptEula() }
                [void]$next.Add($update)
            }
            if ($next.Count -eq 0) { break }
            Write-Output ("Follow-up pass {0}: {1} more update(s)" -f $round, $next.Count)
            for ($index = 0; $index -lt $next.Count; $index++) {
                Write-Output ("  - {0}{1}" -f $next.Item($index).Title, (Get-WuaKindNote $next.Item($index)))
            }
            $more = "Windows Update now offers {0} more: " -f $next.Count
            Write-StepProgress -State 'running' -Progress $null -Message ($more + (Get-UpdateListText -Updates $next -Budget (178 - $more.Length)))
            Save-WuaUpdates -Session $session -Updates $next -Problems $problems
            $nextReady = New-Object -ComObject Microsoft.Update.UpdateColl
            for ($index = 0; $index -lt $next.Count; $index++) {
                if ($next.Item($index).IsDownloaded) { [void]$nextReady.Add($next.Item($index)) }
            }
            if ($nextReady.Count -lt $next.Count) { $problems.Add(("{0} follow-up update(s) did not finish downloading" -f ($next.Count - $nextReady.Count))) }
            if ($nextReady.Count -eq 0) { break }
            $installedBefore = $installedTitles.Count
            $roundResultCode = 2
            Install-WuaCollection -Session $session -Ready $nextReady -Installed $installedTitles -Problems $problems -RestartRequired ([ref]$restartRequired) -ResultCode ([ref]$roundResultCode)
            if ($installedTitles.Count -eq $installedBefore) { break }
        }
    }

    # Install modes only: approval lets Windows download and install at once,
    # so it never runs in the Download mode that overlaps the apps and Office.
    $settingsOutcome = @{
        Installed = New-Object System.Collections.Generic.List[string]
        Pending = New-Object System.Collections.Generic.List[string]
        Failed = New-Object System.Collections.Generic.List[string]
        Restart = $false
    }
    if ($Mode -in @('Install', 'InstallDownloaded', 'Upgrade')) {
        Invoke-SettingsOffers -Handled $attempted -Outcome $settingsOutcome -FeatureOnly:($Mode -eq 'Upgrade')
    }
    foreach ($title in $settingsOutcome.Installed) { $installedTitles.Add($title) }
    foreach ($note in @($settingsOutcome.Failed) + @($settingsOutcome.Pending)) { $problems.Add($note) }
    if ($settingsOutcome.Restart) { $restartRequired = $true }

    foreach ($title in $installedTitles) { Write-Output ("Installed: {0}" -f $title) }
    foreach ($note in $problems) { Write-Output ("Needs attention: {0}" -f $note) }
    $restartMessage = if ($restartRequired) { ' Restart, then run setup again for anything Windows offers next.' } else { '' }
    $installedNames = @($installedTitles | ForEach-Object { Get-UpdateShortTitle $_ 60 })
    # A partial search is not a problem once the new Windows version is in; for
    # everything else it is, so "no updates" is never claimed from one.
    if ($searchIncomplete -and $Mode -ne 'Upgrade') {
        $note = 'Windows Update could search only partly; check again after a restart'
        $problems.Add($note)
        Write-Output ("Needs attention: {0}" -f $note)
    }
    if ($Mode -eq 'Upgrade') {
        Write-UpgradeOutcome -Installed $installedTitles -Problems $problems -RestartRequired $restartRequired -From $upgradeFrom -SearchIncomplete:$searchIncomplete
    } elseif ($installedTitles.Count -eq 0 -and $problems.Count -eq 0) {
        Write-StepProgress -State 'bypassed' -Progress 1 -RestartRequired $restartRequired -Message 'Bypassed - Windows found no updates for this PC, including optional, Preview and Windows version updates.'
    } elseif ($problems.Count -gt 0) {
        $prefix = "Installed {0} update(s); {1} need attention: " -f $installedTitles.Count, $problems.Count
        $problemNames = @($problems | ForEach-Object { Get-UpdateShortTitle $_ 70 })
        Write-StepProgress -State 'attention' -Progress 1 -RestartRequired $restartRequired -Message ($prefix + (Get-NameListText -Names $problemNames -Budget (178 - $prefix.Length - $restartMessage.Length)) + '.' + $restartMessage)
    } else {
        $installedPrefix = "Installed {0} update(s): " -f $installedTitles.Count
        Write-StepProgress -State 'done' -Progress 1 -RestartRequired $restartRequired -Message ($installedPrefix + (Get-NameListText -Names $installedNames -Budget (178 - $installedPrefix.Length - $restartMessage.Length)) + '.' + $restartMessage)
    }
} catch {
    # Its last line is the result the update window shows: never a progress line such as
    # "Downloading 2 of 5". A cause already said (a failed search) is not said again.
    Write-Output ("Stopped: {0}" -f $_.Exception.Message)
    if (-not $script:ResultWritten) {
        try { Write-StepProgress -State 'attention' -Progress 1 -RestartRequired ([bool]$restartRequired) -Message (Get-WuaStopText -ErrorRecord $_) } catch { }
    }
    throw
} finally {
    # A Windows version update that is installed and waiting for its restart
    # must not have the Windows Update service stopped under it: that ended
    # the upgrade with 0x8024001E ("service or system was being shut down"),
    # so the PC stayed on its old version after every restart (ADR-034). The
    # policy values are still put back; the service reads them at its next scan.
    $keepUpdateService = ($Mode -eq 'Upgrade' -and [bool]$restartRequired)
    if ($targetPolicyChanged) {
        try {
            Restore-TargetPolicy -State $targetPolicyState
            Write-Output 'Restored the previous Windows version policy.'
        } catch {
            Write-Output ("The previous Windows version policy could not be fully restored: {0}" -f $_.Exception.Message)
        }
    }
    if ($policyChanged) {
        if ($propertyExisted) {
            Set-ItemProperty -LiteralPath $policyPath -Name UseWUServer -Value $originalValue -Type DWord
        } else {
            Remove-ItemProperty -LiteralPath $policyPath -Name UseWUServer -ErrorAction SilentlyContinue
        }
        if ($keepUpdateService) {
            Write-Output 'Left the Windows Update service running so the Windows version update can finish at the restart.'
        } else {
            Restart-Service -Name wuauserv -Force
        }
        Write-Output 'Restored the previous WSUS policy state.'
    } elseif ($targetPolicyChanged -and -not $keepUpdateService) {
        Restart-Service -Name wuauserv -Force
    }
}
