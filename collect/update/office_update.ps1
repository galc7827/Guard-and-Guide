# Copied from WTS PC Care (galc7827/WTS-Onsite-Toolkit, app/powershell/office_update.ps1, commit 45518b6),
# with its folder and product names changed for the Computer Check-Up Kit.
[CmdletBinding()]
param()

# Click-to-Run Office updating (Microsoft 365 Apps, and Office 2016, 2019, 2021 LTSC and
# 2024 LTSC, which all use the same client) is an elevated, fixed native-process boundary.
# Resolve the client only beneath Windows-reported Common Program Files roots;
# never consult PATH, the current directory, environment aliases, or user input.
$ErrorActionPreference = 'Stop'
$officeRelativePath = 'Microsoft Shared\ClickToRun\OfficeC2RClient.exe'
$officeInventoryPath = 'HKLM:\SOFTWARE\Microsoft\Office\ClickToRun\Inventory\Office\16.0'
$officeClickToRunPath = 'HKLM:\SOFTWARE\Microsoft\Office\ClickToRun'
$officeName = 'Microsoft Office'
$officeClient = $null
$seenRoots = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)

function Write-StepProgress {
    param(
        [ValidateSet('running', 'monitoring', 'done', 'bypassed', 'attention')]
        [string]$State,
        [AllowNull()]
        [Nullable[double]]$Progress,
        [ValidateLength(1, 180)]
        [string]$Message,
        [bool]$RestartRequired = $false
    )
    $payload = [ordered]@{
        marker = 'WTS_STEP_PROGRESS'
        key = 'office_update'
        state = $State
        message = $Message
        progress = if ($null -eq $Progress) { $null } else { [math]::Round([double]$Progress, 2) }
        restart_required = [bool]$RestartRequired
    }
    Write-Output ('@@WTS_STEP@@' + ($payload | ConvertTo-Json -Compress))
}

# A short, fixed name for the installed Click-to-Run Office, only for messages.
# It comes from the product release IDs Click-to-Run records (for example
# O365ProPlusRetail, ProPlus2021Volume); anything unexpected gives the plain name
# and never changes what is run.
function Get-OfficeProductName {
    $configuration = Get-ItemProperty -LiteralPath ($officeClickToRunPath + '\Configuration') -ErrorAction SilentlyContinue
    $ids = [string]$configuration.ProductReleaseIds
    if ($ids.Length -eq 0 -or $ids.Length -gt 512 -or $ids -notmatch '\A[A-Za-z0-9,._ -]+\z') { return 'Microsoft Office' }
    if ($ids -match '(?i)O365|Microsoft365|M365') { return 'Microsoft 365 Apps' }
    $year = [regex]::Match($ids, '(?<![0-9])(2016|2019|2021|2024)(?![0-9])')
    if (-not $year.Success) { return 'Microsoft Office' }
    $volume = $ids -match '(?i)Volume'
    if ($volume -and [int]$year.Value -ge 2021) { return 'Office LTSC ' + $year.Value }
    return 'Office ' + $year.Value
}

function Get-OfficeVersion {
    # Microsoft documents OfficePackageVersion as installed-version evidence.
    # Configuration\VersionToReport is telemetry and may precede installation.
    $inventory = Get-ItemProperty -LiteralPath $officeInventoryPath -ErrorAction SilentlyContinue
    $value = [string]$inventory.OfficePackageVersion
    if ($value.Length -le 32 -and $value -match '\A[0-9]+(?:\.[0-9]+){3}\z') { return $value }
    return 'unknown'
}

# Click-to-Run reports no percentage, but it does say what it is doing: the
# scenario it is running and the version it is moving to. These describe
# progress only; the installed version alone decides when the update is done.
# (Its download folder is not used: old files stay there after an update.)
function Get-OfficeUpdateActivity {
    param([string]$BeforeVersion, [int]$ElapsedSeconds, [AllowNull()][object]$CheckedAt = $null, [int]$LimitSeconds = 900)
    $clickToRun = Get-ItemProperty -LiteralPath $officeClickToRunPath -ErrorAction SilentlyContinue
    $updates = Get-ItemProperty -LiteralPath ($officeClickToRunPath + '\Updates') -ErrorAction SilentlyContinue
    $target = [string]$updates.UpdateToVersion
    if ($target.Length -gt 32 -or $target -notmatch '\A[0-9]+(?:\.[0-9]+){3}\z' -or $target -eq $BeforeVersion) { $target = '' }
    $scenario = [string]$clickToRun.ExecutingScenario
    if ($scenario -notmatch '\A[A-Za-z_]{1,32}\z') { $scenario = '' }
    $minutesLeft = [math]::Max(1, [int][math]::Ceiling(($LimitSeconds - $ElapsedSeconds) / 60))
    $limit = " Checking for up to $minutesLeft more minute$(if ($minutesLeft -ne 1) { 's' })."
    if ($target) { return "Office found version $target and is downloading and installing it.$limit" }
    if ($scenario) { return "Office is working on its update ($($scenario.ToLowerInvariant())).$limit" }
    if ($null -ne $CheckedAt) {
        $checked = ([DateTime]$CheckedAt).ToLocalTime().ToString('h:mm tt', [Globalization.CultureInfo]::InvariantCulture)
        return "Office checked for updates at $checked and found nothing newer yet; confirming before moving on."
    }
    return "Asked Office to check for updates; waiting for Click-to-Run to start the check.$limit"
}

# Click-to-Run stamps Updates\UpdateDetectionLastRunTime each time it checks
# for a newer build. A check that ran after our request and started no update
# within two minutes means Office is already current, so setup need not wait
# the full 15 minutes. Without that stamp the full wait still applies.
function Get-OfficeDetectionTime {
    $updates = Get-ItemProperty -LiteralPath ($officeClickToRunPath + '\Updates') -ErrorAction SilentlyContinue
    $value = [string]$updates.UpdateDetectionLastRunTime
    $stamp = 0L
    if ($value.Length -le 20 -and $value -match '\A[0-9]+\z' -and [long]::TryParse($value, [ref]$stamp)) { return $stamp }
    return 0L
}

function Test-OfficeUpdateStarted {
    param([string]$BeforeVersion)
    $clickToRun = Get-ItemProperty -LiteralPath $officeClickToRunPath -ErrorAction SilentlyContinue
    $updates = Get-ItemProperty -LiteralPath ($officeClickToRunPath + '\Updates') -ErrorAction SilentlyContinue
    $target = [string]$updates.UpdateToVersion
    $hasTarget = $target.Length -le 32 -and $target -match '\A[0-9]+(?:\.[0-9]+){3}\z' -and $target -ne $BeforeVersion
    return ($hasTarget -or -not [string]::IsNullOrWhiteSpace([string]$clickToRun.ExecutingScenario))
}

# The technician can say the Office check is finished (the "It's done" button writes this
# flag). Only the app's own data folders are read, never a path from input.
function Get-OfficeDoneFlags {
    $flags = @()
    foreach ($root in @($env:ProgramData, $env:LOCALAPPDATA)) {
        if ([string]::IsNullOrWhiteSpace($root)) { continue }
        $folder = Join-Path $root 'Computer Check-Up Kit'
        # Only a real folder owned by SYSTEM, Administrators or this account is trusted.
        try {
            $item = Get-Item -LiteralPath $folder -Force -ErrorAction Stop
            if (-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { continue }
            $owner = (Get-Acl -LiteralPath $folder).GetOwner([Security.Principal.SecurityIdentifier]).Value
            $me = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
            if ($owner -notin @('S-1-5-18', 'S-1-5-32-544', $me)) { continue }
        } catch { continue }
        $flags += (Join-Path $folder 'office-done.flag')
    }
    return $flags
}

function Clear-OfficeDoneFlag {
    foreach ($flag in (Get-OfficeDoneFlags)) { Remove-Item -LiteralPath $flag -Force -ErrorAction SilentlyContinue }
}

function Test-OfficeDoneFlag {
    foreach ($flag in (Get-OfficeDoneFlags)) { if (Test-Path -LiteralPath $flag -PathType Leaf) { return $true } }
    return $false
}

# Office apps that are open hold up its update: with forceappshutdown=false (nobody's work is
# closed for them) Office waits until they are closed. Names as people know them.
$script:OfficeAppNames = [ordered]@{
    WINWORD = 'Word'; EXCEL = 'Excel'; OUTLOOK = 'Outlook'; POWERPNT = 'PowerPoint'; ONENOTE = 'OneNote'
    MSACCESS = 'Access'; MSPUB = 'Publisher'; VISIO = 'Visio'; WINPROJ = 'Project'; lync = 'Skype for Business'
}
function Get-OpenOfficeApps {
    $open = @()
    $running = @(Get-Process -Name @($script:OfficeAppNames.Keys) -ErrorAction SilentlyContinue | ForEach-Object { $_.ProcessName })
    foreach ($key in $script:OfficeAppNames.Keys) {
        if ($running -contains $key) { $open += $script:OfficeAppNames[$key] }
    }
    return $open
}

# "Word", "Word and Outlook", "Word, Excel and Outlook".
function Join-OfficeAppNames {
    param([string[]]$Names)
    $list = @($Names)
    if ($list.Count -le 1) { return ($list -join '') }
    return (($list[0..($list.Count - 2)] -join ', ') + ' and ' + $list[-1])
}

# Asks for the open Office apps to be closed, in words that fit a progress line.
function Get-OfficeAppsOpenText {
    param([string[]]$Names, [int]$MinutesLeft)
    $list = @($Names)
    $verb = if ($list.Count -eq 1) { 'is' } else { 'are' }
    $them = if ($list.Count -eq 1) { 'it' } else { 'them' }
    $text = "$(Join-OfficeAppNames $list) $verb open. Save your work and close $them so Office can finish updating."
    if ($MinutesLeft -gt 0) { $text += " Waiting up to $MinutesLeft more minute$(if ($MinutesLeft -ne 1) { 's' })." }
    if ($text.Length -gt 180) { $text = "Office apps are open. Save your work and close them so Office can finish updating." }
    return $text
}

function Get-RestartRequired {
    foreach ($path in @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending',
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired'
    )) {
        if (Test-Path -LiteralPath $path) { return $true }
    }
    return $false
}

foreach ($specialFolder in @(
    [Environment+SpecialFolder]::CommonProgramFiles,
    [Environment+SpecialFolder]::CommonProgramFilesX86
)) {
    $reportedRoot = [Environment]::GetFolderPath($specialFolder)
    if ([string]::IsNullOrWhiteSpace($reportedRoot)) { continue }

    $trustedRoot = [IO.Path]::GetFullPath($reportedRoot).TrimEnd('\')
    if (-not [IO.Path]::IsPathRooted($trustedRoot)) {
        throw 'Windows returned an invalid Common Program Files directory.'
    }
    if (-not $seenRoots.Add($trustedRoot)) { continue }

    $candidate = [IO.Path]::GetFullPath((Join-Path $trustedRoot $officeRelativePath))
    if (-not $candidate.StartsWith($trustedRoot + '\', [StringComparison]::OrdinalIgnoreCase)) {
        throw 'The Office update client resolved outside Common Program Files.'
    }
    if (Test-Path -LiteralPath $candidate -PathType Leaf) {
        $officeClient = $candidate
        break
    }
}

# Whatever stops this script part-way, its last line says so in plain words: without it the update
# window would show the last progress line ("Starting...") as if that were the result.
trap {
    Write-Output ("Stopped: {0}" -f $_.Exception.Message)
    Write-StepProgress -State 'attention' -Progress 1 -Message 'Office could not finish its update. Close all Office apps (including Outlook), then run the updates again.'
    exit 1
}

if ($null -eq $officeClient) {
    Write-StepProgress -State 'bypassed' -Progress 1 -Message 'Bypassed - Click-to-Run Office (Microsoft 365, 2021 or later) is not installed, so no Office change was needed.'
    exit 0
}

try { $officeName = Get-OfficeProductName } catch { $officeName = 'Microsoft Office' }
$officeArguments = @('/update', 'user', 'displaylevel=false', 'forceappshutdown=false')
$beforeVersion = Get-OfficeVersion
try { Clear-OfficeDoneFlag } catch {}
$detectionBefore = 0L
try { $detectionBefore = Get-OfficeDetectionTime } catch {}
Write-Output "$officeName version $beforeVersion was detected."
Write-StepProgress -State 'running' -Progress $null -Message "Asking $officeName to check for updates."
$process = Start-Process -FilePath $officeClient -ArgumentList $officeArguments -WindowStyle Hidden -Wait -PassThru
if ($null -eq $process -or $process.ExitCode -ne 0) {
    $exitCode = if ($null -eq $process) { 'unavailable' } else { [string]$process.ExitCode }
    Write-Output "$officeName Click-to-Run update request failed with exit code $exitCode."
    Write-StepProgress -State 'attention' -Progress 1 -Message 'Office could not start its update. Close all Office apps (including Outlook), check the internet connection, then run the updates again.'
    exit 1
}

Write-StepProgress -State 'monitoring' -Progress $null -Message 'Office is checking for updates. This can take up to 15 minutes.'
$monitorStarted = [DateTime]::UtcNow
$afterVersion = $beforeVersion
$lastActivity = ''
$lastReported = [DateTime]::MinValue
$updateStarted = $false
$detectionSeenAt = $null
# A large update on a slow link can take longer than 15 minutes; while
# Click-to-Run shows one in progress, keep watching for up to 45.
$monitorLimitSeconds = 900
while (([DateTime]::UtcNow - $monitorStarted).TotalSeconds -lt $monitorLimitSeconds) {
    Start-Sleep -Seconds 10
    $afterVersion = Get-OfficeVersion
    if ($afterVersion -ne 'unknown' -and $beforeVersion -ne 'unknown' -and $afterVersion -ne $beforeVersion) {
        $restartRequired = Get-RestartRequired
        $restartSummary = if ($restartRequired) { 'A restart is required.' } else { 'No restart is currently required.' }
        Write-StepProgress -State 'done' -Progress 1 -RestartRequired $restartRequired -Message "$officeName installed version changed from $beforeVersion to $afterVersion. $restartSummary"
        exit 0
    }
    try { if (Test-OfficeUpdateStarted -BeforeVersion $beforeVersion) { $updateStarted = $true } } catch { $updateStarted = $true }
    # Without a known starting version success cannot be proven, so no extension.
    if ($updateStarted -and $beforeVersion -ne 'unknown') { $monitorLimitSeconds = 2700 }
    if (-not $updateStarted -and $null -eq $detectionSeenAt -and $detectionBefore -gt 0) {
        $detectionNow = 0L
        try { $detectionNow = Get-OfficeDetectionTime } catch {}
        if ($detectionNow -gt $detectionBefore) { $detectionSeenAt = [DateTime]::UtcNow }
    }
    if (-not $updateStarted -and $null -ne $detectionSeenAt -and ([DateTime]::UtcNow - $detectionSeenAt).TotalSeconds -ge 120 -and $beforeVersion -ne 'unknown') {
        $restartRequired = Get-RestartRequired
        Write-StepProgress -State 'done' -Progress 1 -RestartRequired $restartRequired -Message "$officeName $beforeVersion is already up to date; Click-to-Run checked and found no newer version."
        exit 0
    }
    # The technician saw Office finish its own check. Honoured only while no update has started.
    $doneByTechnician = $false
    try { $doneByTechnician = Test-OfficeDoneFlag } catch {}
    if ($doneByTechnician -and -not $updateStarted) {
        try { Clear-OfficeDoneFlag } catch {}
        $restartRequired = Get-RestartRequired
        Write-StepProgress -State 'done' -Progress 1 -RestartRequired $restartRequired -Message "$officeName ${afterVersion}: marked finished by the technician; Office had started no update."
        exit 0
    }
    $activity = 'Office is still working on its update.'
    $elapsed = [int]([DateTime]::UtcNow - $monitorStarted).TotalSeconds
    try { $activity = Get-OfficeUpdateActivity -BeforeVersion $beforeVersion -ElapsedSeconds $elapsed -CheckedAt $detectionSeenAt -LimitSeconds $monitorLimitSeconds } catch {}
    # Once Office has an update to install, open Office apps hold it up: ask for them to be closed.
    $openApps = @()
    if ($updateStarted) { try { $openApps = @(Get-OpenOfficeApps) } catch {} }
    if ($openApps.Count -gt 0) {
        $left = [math]::Max(1, [int][math]::Ceiling(($monitorLimitSeconds - $elapsed) / 60))
        $activity = Get-OfficeAppsOpenText -Names $openApps -MinutesLeft $left
    }
    # Report what Office is doing as it changes, and at least every 30 seconds.
    if ($activity -ne $lastActivity -or ([DateTime]::UtcNow - $lastReported).TotalSeconds -ge 30) {
        Write-StepProgress -State 'monitoring' -Progress $null -Message $activity
        $lastActivity = $activity
        $lastReported = [DateTime]::UtcNow
    }
}

$afterVersion = Get-OfficeVersion
$restartRequired = Get-RestartRequired
# Open Office apps are named as the reason only once Office started its update;
# before that, an open app may not be why it stopped.
$openApps = @()
if ($updateStarted) { try { $openApps = @(Get-OpenOfficeApps) } catch {} }
Write-Output "No installed version change (Office $afterVersion; waited $([int]($monitorLimitSeconds / 60)) minutes)."
if ($openApps.Count -gt 0) {
    $verb = if ($openApps.Count -eq 1) { 'was' } else { 'were' }
    $text = "Office did not finish updating because $(Join-OfficeAppNames $openApps) $verb open. Close all Office apps (including Outlook), then run the updates again."
    if ($text.Length -gt 180) { $text = 'Office did not finish updating because Office apps were open. Close all Office apps (including Outlook), then run the updates again.' }
    Write-StepProgress -State 'attention' -Progress 1 -RestartRequired $restartRequired -Message $text
} elseif ($updateStarted) {
    Write-StepProgress -State 'attention' -Progress 1 -RestartRequired $restartRequired -Message ('Office did not finish updating within {0} minutes. Restart the PC, then run the updates again.' -f [int]($monitorLimitSeconds / 60))
} else {
    Write-StepProgress -State 'attention' -Progress 1 -RestartRequired $restartRequired -Message 'Office did not start its update within 15 minutes. Close all Office apps (including Outlook), then run the updates again.'
}
