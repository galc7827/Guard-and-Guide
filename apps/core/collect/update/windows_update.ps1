# Guard & Guide: Windows Update, run by the update step.
[CmdletBinding()]
param(
    [ValidateSet('Check', 'Download', 'InstallDownloaded', 'Install')]
    [string]$Mode = 'Check',
    [switch]$IncludeDrivers
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)

$progressKey = if ($IncludeDrivers) { 'surface_updates' } else { 'windows_updates' }
function Write-StepProgress {
    param(
        [ValidateSet('running', 'downloading', 'ready', 'installing', 'done', 'bypassed', 'attention')]
        [string]$State,
        [AllowNull()]
        [Nullable[double]]$Progress,
        [string]$Message,
        [bool]$RestartRequired = $false
    )
    $payload = [ordered]@{
        marker = 'QAC_CORE_STEP_PROGRESS'
        key = $progressKey
        state = $State
        message = $Message
        progress = if ($null -eq $Progress) { $null } else { [math]::Round([double]$Progress, 2) }
        restart_required = [bool]$RestartRequired
    }
    if ($State -in @('done', 'bypassed', 'attention', 'ready')) { $script:ResultWritten = $true }
    Write-Output ('@@QAC_CORE_STEP@@' + ($payload | ConvertTo-Json -Compress))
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

    public static class Pc
    {
        [DllImport("kernel32.dll")]
        private static extern bool QueryUnbiasedInterruptTime(out ulong time);
        [DllImport("mdmregistration.dll", CharSet = CharSet.Unicode)]
        private static extern int IsDeviceRegisteredWithManagement(out bool registered, int size, System.Text.StringBuilder upn);

        // Seconds since the PC started, without the time it slept.
        public static double AwakeSeconds { get { ulong time; QueryUnbiasedInterruptTime(out time); return time / 1e7; } }
        public static bool Enrolled { get { bool registered; IsDeviceRegisteredWithManagement(out registered, 0, null); return registered; } }
    }
}
'@
}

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

# Why Windows Update could not do something, from its error code: the cause and what to do about
# it, or '' when the code says nothing a person can act on.
function Get-WuaCause {
    param([int]$Code)
    switch -Regex ('0x{0:X8}' -f $Code) {
        '^0x(8024402C|8024401C|8024001F|80246005|80072EE2|80072EE7|80072EFD|80072EFE|80240438)$' { return 'This PC lost its internet connection. Connect it and run the update step again.' }
        '^0x80072F8F$' { return 'The date or time on this PC looks wrong. Set it in Settings, under Time & language, then run the updates again.' }
        '^0x80070070$' { return 'The drive is too full. Free up some space, then run the updates again.' }
        '^0x(80070BC2|80240016)$' { return 'Windows needs a restart first. Restart the PC, then run the updates again.' }
        '^0x80070422$' { return 'The Windows Update service is switched off on this PC. Ask someone you trust to switch it on, then run the updates again.' }
        '^0x8024002E$' { return 'A setting on this PC stops it from getting updates from Microsoft. Ask whoever set up this PC.' }
        '^0x(8024001E|80246008)$' { return 'A Windows service it needs is not running. Restart the PC, then run the updates again.' }
        '^0x(80073712|800F0922|80070002|80070003)$' { return 'Some Windows files it needs are damaged or missing. Restart the PC, then run the updates again. If it keeps happening, ask someone you trust to look at it.' }
    }
    return ''
}

# What could not be done and why, for the step's result (the error itself is not shown).
# $script:Doing is what it was doing.
function Get-WuaStopText {
    param($ErrorRecord)
    $e = $ErrorRecord.Exception
    while ($e.InnerException) { $e = $e.InnerException }
    $cause = ''
    try { $cause = Get-WuaCause ([int]$e.HResult) } catch {}
    if ($cause -match 'internet connection') { return $cause }
    $text = "Windows Update could not $($script:Doing)."
    if ([string]$ErrorRecord.Exception.Message -match 'time limit') { $text = 'Windows Update took too long and was stopped.' }
    if (-not $cause) { $cause = 'Restart the PC, then run the updates again.' }
    $text = "$text $cause"
    if ($null -ne (Get-Service -Name 'DF5Serv', 'DFServ' -ErrorAction SilentlyContinue)) { $text += ' This PC has Deep Freeze: thaw it first.' }
    return $text
}

# Whether a work or school looks after this PC: it is joined to a domain or to Entra, or enrolled in
# device management. When it cannot be told, it counts as looked after.
function Test-ManagedPc {
    try { if ((Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop).PartOfDomain) { return $true } } catch { return $true }
    if (@(Get-ChildItem -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\CloudDomainJoin\JoinInfo' -ErrorAction SilentlyContinue).Count -gt 0) { return $true }
    # Not there on an old Windows.
    try { return [WtsPostImage.Pc]::Enrolled } catch { return $false }
}

# Short, single-line update names for progress text.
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
    $started = [WtsPostImage.Pc]::AwakeSeconds
    $lastPercent = -1
    $reportedUnavailable = $false
    try {
        $job = $Downloader.BeginDownload($callback, $callback, $null)
        while (-not $job.IsCompleted) {
            if (([WtsPostImage.Pc]::AwakeSeconds - $started) -ge $TimeoutSeconds) {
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
    # Five minutes inside the caller's 7200 seconds, so RequestAbort and CleanUp can finish.
    param($Installer, [ref]$Result, [int]$TimeoutSeconds = 6900)

    $callback = New-Object WtsPostImage.WuaCallback
    $job = $null
    $started = [WtsPostImage.Pc]::AwakeSeconds
    $lastPercent = -1
    $reportedUnavailable = $false
    try {
        $job = $Installer.BeginInstall($callback, $callback, $null)
        while (-not $job.IsCompleted) {
            if (([WtsPostImage.Pc]::AwakeSeconds - $started) -ge $TimeoutSeconds) {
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

# Updates in the Upgrades classification move the PC to a new Windows version (for example 26H2).
# They are never installed here: the result only says that one is available.
$script:UpgradesCategory = '3689BDC8-B205-4AF4-8D4A-A63924C5E9D5'
$script:NewVersion = ''
# Everything this step does fits in the caller's 7200 seconds, with five minutes to spare.
$script:StepDeadline = [WtsPostImage.Pc]::AwakeSeconds + 6900

function Get-RemainingSeconds {
    return [int][math]::Floor($script:StepDeadline - [WtsPostImage.Pc]::AwakeSeconds)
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

# Only what Windows itself would install: no Preview or other optional updates, no new Windows
# version, and drivers only when they were asked for.
function Test-WuaWanted {
    param($Update)
    if ((Test-WindowsVersionUpdate $Update) -or [string]$Update.Title -match '(?i)^(feature update to )?windows 1\d(, | )version \d\dh\d\b') {
        $script:NewVersion = Get-UpdateShortTitle ([string]$Update.Title -replace '(?i)^feature update to ', '') 45
        return $false
    }
    if ([int]$Update.Type -eq 2 -and -not $IncludeDrivers) { return $false }
    return (-not $Update.BrowseOnly -and [bool]$Update.AutoSelectOnWebSites)
}

# An update WUA marks for exclusive handling is installed on its own, after the others.
function Test-WuaInstallsAlone {
    param($Update)
    try { return ([int]$Update.InstallationBehavior.Impact -eq 2) } catch { return $false }
}

function Get-WuaKindNote {
    param($Update)
    if ([int]$Update.Type -eq 2) { return ' (driver)' }
    return ''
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
            Write-Output ("Not installed: {0} (result {1}, 0x{2:X8})" -f $title, $code, $hresult)
            $cause = Get-WuaCause $hresult
            if (-not $cause) { $cause = 'It did not install. Restart the PC, then run the updates again.' }
            $Problems.Add(("{0}: {1}" -f (Get-UpdateShortTitle $title 40), $cause))
        }
    }
}

# Installs downloaded updates: one batch for most, then each exclusive one on its own. Names go to
# $Installed and what did not install to $Problems, each with its reason and what to do; progress
# markers stream to stdout, so nothing is returned.
function Install-WuaCollection {
    param($Session, $Ready, $Installed, $Problems, [ref]$RestartRequired)
    $script:Doing = 'install the updates'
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
            Write-Output ("Installation stopped: {0}" -f $_.Exception.Message)
            $Problems.Add((Get-WuaStopText -ErrorRecord $_))
            $installResult = $null
        }
        if ($null -ne $installResult) {
            Write-Output ("Installation result code: {0}" -f $installResult.ResultCode)
            Write-Output ("Restart required: {0}" -f $installResult.RebootRequired)
            if ([bool]$installResult.RebootRequired) { $RestartRequired.Value = $true }
            Add-WuaResultNames -Updates $batch -Result $installResult -Installed $Installed -Problems $Problems
        }
    }
    foreach ($update in $alone) {
        $name = Get-UpdateShortTitle $update.Title
        if ((Get-RemainingSeconds) -lt 600) {
            $Problems.Add(("{0}: There was no time left for it. Run the updates again." -f (Get-UpdateShortTitle $update.Title 40)))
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
            Write-Output ("Installation of {0} stopped: {1}" -f $update.Title, $_.Exception.Message)
            $Problems.Add((Get-WuaStopText -ErrorRecord $_))
            continue
        }
        Write-Output ("Installation result code for {0}: {1}" -f $update.Title, $singleResult.ResultCode)
        if ([bool]$singleResult.RebootRequired) { $RestartRequired.Value = $true }
        Add-WuaResultNames -Updates $single -Result $singleResult -Installed $Installed -Problems $Problems
    }
}

function Save-WuaUpdates {
    param($Session, $Updates, $Problems)
    $script:Doing = 'download the updates'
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
        Write-Output ("Download stopped: {0}" -f $_.Exception.Message)
        $Problems.Add((Get-WuaStopText -ErrorRecord $_))
        return
    }
    $missing = 0
    for ($index = 0; $index -lt $needed.Count; $index++) { if (-not $needed.Item($index).IsDownloaded) { $missing++ } }
    if ($missing -gt 0) {
        $hresult = 0
        try { $hresult = [int]$downloadResult.HResult } catch { }
        Write-Output ("Download result code: {0}, 0x{1:X8}" -f $downloadResult.ResultCode, $hresult)
        $cause = Get-WuaCause $hresult
        if (-not $cause) { $cause = 'Restart the PC, then run the updates again.' }
        $Problems.Add(("{0} update(s) did not finish downloading. {1}" -f $missing, $cause))
    }
}

$script:Doing = 'check for updates'
$restartRequired = $false
try {
    # An update server set by a work or school is left alone, and so are the updates it holds back. On a
    # PC nobody manages, a server left behind (a former work PC) is passed by for this search only:
    # Microsoft is asked directly, and the setting itself is never changed.
    $ownServer = 0
    try { $ownServer = [int](Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU' -Name UseWUServer -ErrorAction Stop).UseWUServer } catch { }
    if ($ownServer -eq 1 -and (Test-ManagedPc)) {
        Write-StepProgress -State 'bypassed' -Progress 1 -Message 'Bypassed - Updates on this computer are managed by your work or school, so this app leaves Windows updates to them.'
        exit 0
    }

    $updateCriteria = "(IsInstalled=0 and Type='Software' and IsHidden=0)"
    if ($IncludeDrivers) { $updateCriteria += " or (IsInstalled=0 and Type='Driver' and IsHidden=0)" }
    Write-StepProgress -State 'running' -Progress $null -Message $(if ($IncludeDrivers) { 'Searching for Windows updates and drivers.' } else { 'Searching for Windows updates.' })
    $session = New-Object -ComObject Microsoft.Update.Session
    $searcher = $session.CreateUpdateSearcher()
    if ($ownServer -eq 1) {
        $searcher.ServerSelection = 2
        Write-Output 'Asking Microsoft directly: this PC is set to an update server, but no work or school manages it.'
    }
    $search = Search-WuaUpdates -Searcher $searcher -Criteria $updateCriteria
    if ([int]$search.ResultCode -notin @(2, 3)) { throw "Windows Update search was incomplete (result code $($search.ResultCode))." }
    $searchIncomplete = ([int]$search.ResultCode -eq 3)
    $collection = New-Object -ComObject Microsoft.Update.UpdateColl
    $attempted = @{}
    for ($index = 0; $index -lt $search.Updates.Count; $index++) {
        $update = $search.Updates.Item($index)
        if (-not (Test-WuaWanted $update)) { Write-Output ("Left alone: {0}" -f $update.Title); continue }
        $attempted[(Get-WuaUpdateKey $update)] = $true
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
        Write-StepProgress -State 'ready' -Progress 1 -Message 'Nothing to download now.'
        exit 0
    }

    $installedTitles = New-Object System.Collections.Generic.List[string]
    $problems = New-Object System.Collections.Generic.List[string]
    if ($collection.Count -gt 0) {
        $found = "Found {0} update(s): " -f $collection.Count
        Write-StepProgress -State 'running' -Progress $null -Message ($found + (Get-UpdateListText -Updates $collection -Budget (178 - $found.Length)))
        for ($index = 0; $index -lt $collection.Count; $index++) {
            $update = $collection.Item($index)
            if (-not $update.EulaAccepted) { $update.AcceptEula() }
        }

        if ($Mode -in @('Download', 'Install')) { Save-WuaUpdates -Session $session -Updates $collection -Problems $problems }
        $ready = New-Object -ComObject Microsoft.Update.UpdateColl
        for ($index = 0; $index -lt $collection.Count; $index++) {
            if ($collection.Item($index).IsDownloaded) { [void]$ready.Add($collection.Item($index)) }
        }
        $notDownloaded = [int]$collection.Count - [int]$ready.Count
        if ($Mode -eq 'Download') {
            if ($searchIncomplete) {
                Write-StepProgress -State 'attention' -Progress 1 -Message ("Downloaded {0} update(s); Windows Update could search only partly. The install step searches again." -f $ready.Count)
            } elseif ($notDownloaded -gt 0) {
                Write-StepProgress -State 'attention' -Progress 1 -Message ("Downloaded {0} update(s), but {1} still need download attention. Installation will continue with usable content." -f $ready.Count, $notDownloaded)
            } else {
                Write-StepProgress -State 'ready' -Progress 1 -Message ("Downloaded {0} Windows update(s). They install in a later step, after the apps." -f $ready.Count)
            }
            exit 0
        }
        if ($ready.Count -gt 0) {
            Install-WuaCollection -Session $session -Ready $ready -Installed $installedTitles -Problems $problems -RestartRequired ([ref]$restartRequired)
        }

        # Some updates are offered only once others are installed (a newer
        # cumulative update, an update that needs the latest servicing stack).
        # Search again and install what is new, up to two more passes.
        for ($round = 2; $round -le 3 -and $installedTitles.Count -gt 0; $round++) {
            if ((Get-RemainingSeconds) -lt 1200) { break }
            Write-StepProgress -State 'running' -Progress $null -Message 'Checking whether Windows Update offers more updates now that those are installed.'
            $again = $null
            try { $again = Search-WuaUpdates -Searcher $searcher -Criteria $updateCriteria } catch { Write-Output ("Search stopped: {0}" -f $_.Exception.Message) }
            if ($null -eq $again -or [int]$again.ResultCode -ne 2) { $searchIncomplete = $true }
            if ($null -eq $again -or [int]$again.ResultCode -notin @(2, 3)) { break }
            $next = New-Object -ComObject Microsoft.Update.UpdateColl
            for ($index = 0; $index -lt $again.Updates.Count; $index++) {
                $update = $again.Updates.Item($index)
                $key = Get-WuaUpdateKey $update
                if ($attempted.ContainsKey($key) -or -not (Test-WuaWanted $update)) { continue }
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
            if ($nextReady.Count -eq 0) { break }
            $installedBefore = $installedTitles.Count
            Install-WuaCollection -Session $session -Ready $nextReady -Installed $installedTitles -Problems $problems -RestartRequired ([ref]$restartRequired)
            if ($installedTitles.Count -eq $installedBefore) { break }
        }
    }

    foreach ($title in $installedTitles) { Write-Output ("Installed: {0}" -f $title) }
    # "No updates" is never claimed from a search that was only partly done.
    if ($searchIncomplete) { $problems.Add('Windows Update could check only partly. Restart the PC, then run the updates again.') }
    foreach ($note in $problems) { Write-Output ("Needs attention: {0}" -f $note) }
    if (@($problems | Where-Object { $_ -match 'needs a restart first' }).Count -gt 0) { $restartRequired = $true }
    $available = if ($script:NewVersion) { " $($script:NewVersion) is also available, in Settings > Windows Update." } else { '' }
    $restartMessage = if ($restartRequired) { ' Restart the PC, then run the updates again for anything Windows offers next.' } else { '' }
    if ($problems.Count -gt 0) {
        # The first problem with its reason and what to do, in full; its own advice may already be to restart.
        $text = if ($installedTitles.Count -gt 0) { "Installed {0} update(s); {1} need attention. " -f $installedTitles.Count, $problems.Count } else { 'No update was installed. ' }
        $text += $problems[0]
        if ($text -notmatch 'Restart the PC') { $text += $restartMessage }
        Write-StepProgress -State 'attention' -Progress 1 -RestartRequired $restartRequired -Message $text
    } elseif ($installedTitles.Count -eq 0) {
        Write-StepProgress -State 'bypassed' -Progress 1 -RestartRequired $restartRequired -Message ('Bypassed - Windows found no updates for this PC.' + ($available -replace ' also ', ' '))
    } else {
        $names = @($installedTitles | ForEach-Object { Get-UpdateShortTitle $_ 60 })
        Write-StepProgress -State 'done' -Progress 1 -RestartRequired $restartRequired -Message (("Installed {0} update(s): " -f $installedTitles.Count) + (Get-NameListText -Names $names -Budget 110) + '.' + $available + $restartMessage)
    }
} catch {
    # Its last line is the result the update window shows: never a progress line such as
    # "Downloading 2 of 5". A cause already said (a failed search) is not said again.
    Write-Output ("Stopped: {0}" -f $_.Exception.Message)
    if (-not $script:ResultWritten) {
        try { Write-StepProgress -State 'attention' -Progress 1 -RestartRequired ($restartRequired -or (Get-WuaStopText -ErrorRecord $_) -match 'needs a restart first') -Message (Get-WuaStopText -ErrorRecord $_) } catch { }
    }
    throw
}
