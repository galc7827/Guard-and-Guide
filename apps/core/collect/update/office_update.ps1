# Guard & Guide: Microsoft Office (Click-to-Run) update, run by the update step.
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
        marker = 'QAC_CORE_STEP_PROGRESS'
        key = 'office_update'
        state = $State
        message = $Message
        progress = if ($null -eq $Progress) { $null } else { [math]::Round([double]$Progress, 2) }
        restart_required = [bool]$RestartRequired
    }
    Write-Output ('@@QAC_CORE_STEP@@' + ($payload | ConvertTo-Json -Compress))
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
# for a newer build. A check that ran after our request, found no newer version
# and left Office idle for two minutes means it is already current, so nobody
# need wait the full 15 minutes. Without that stamp the full wait still applies.
function Get-OfficeDetectionTime {
    $updates = Get-ItemProperty -LiteralPath ($officeClickToRunPath + '\Updates') -ErrorAction SilentlyContinue
    $value = [string]$updates.UpdateDetectionLastRunTime
    $stamp = 0L
    if ($value.Length -le 20 -and $value -match '\A[0-9]+\z' -and [long]::TryParse($value, [ref]$stamp)) { return $stamp }
    return 0L
}

# 'update' once Office moves to another version, 'busy' while it runs anything
# (a plain check too), or $null.
function Get-OfficeWork {
    param([string]$BeforeVersion)
    $clickToRun = Get-ItemProperty -LiteralPath $officeClickToRunPath -ErrorAction SilentlyContinue
    $updates = Get-ItemProperty -LiteralPath ($officeClickToRunPath + '\Updates') -ErrorAction SilentlyContinue
    $target = [string]$updates.UpdateToVersion
    if ($target.Length -le 32 -and $target -match '\A[0-9]+(?:\.[0-9]+){3}\z' -and $target -ne $BeforeVersion) { return 'update' }
    if (-not [string]::IsNullOrWhiteSpace([string]$clickToRun.ExecutingScenario)) { return 'busy' }
    return $null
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
$beforeVersion = Get-OfficeVersion
$detectionBefore = 0L
try { $detectionBefore = Get-OfficeDetectionTime } catch {}
Write-Output "$officeName version $beforeVersion was detected."
Write-StepProgress -State 'running' -Progress $null -Message "Asking $officeName to check for updates."
# Started directly: a program without administrator rights can change what Windows' file types start.
$process = New-Object Diagnostics.Process
$process.StartInfo.FileName = $officeClient
$process.StartInfo.Arguments = '/update user displaylevel=false forceappshutdown=false'
$process.StartInfo.UseShellExecute = $false
$process.StartInfo.CreateNoWindow = $true
[void]$process.Start()
# It only hands the request over. One that takes longer than this is left alone:
# the version below tells whether Office was updated.
if ($process.WaitForExit(300000) -and $process.ExitCode -ne 0) {
    Write-Output "$officeName Click-to-Run update request failed with exit code $($process.ExitCode)."
    Write-StepProgress -State 'attention' -Progress 1 -Message 'Office could not start its update. Close all Office apps (including Outlook), check the internet connection, then run the updates again.'
    exit 1
}

Write-StepProgress -State 'monitoring' -Progress $null -Message 'Office is checking for updates. This can take up to 15 minutes.'
$lastActivity = ''
$updateStarted = $false
$checkedAt = $null
# The passes are counted, not the clock: it can be set, and it goes on while the
# PC sleeps. $quiet is how long Office has been idle.
$elapsed = 0
$quiet = 0
$reported = 0
# A large update on a slow link can take longer than 15 minutes; while
# Click-to-Run shows one in progress, keep watching for up to 45.
$monitorLimitSeconds = 900
while ($elapsed -lt $monitorLimitSeconds) {
    Start-Sleep -Seconds 10
    $elapsed += 10
    $afterVersion = Get-OfficeVersion
    if ($afterVersion -ne 'unknown' -and $beforeVersion -ne 'unknown' -and $afterVersion -ne $beforeVersion) {
        $restartRequired = Get-RestartRequired
        $restartSummary = if ($restartRequired) { 'A restart is required.' } else { 'No restart is currently required.' }
        Write-StepProgress -State 'done' -Progress 1 -RestartRequired $restartRequired -Message "$officeName installed version changed from $beforeVersion to $afterVersion. $restartSummary"
        exit 0
    }
    $work = 'busy'
    try { $work = Get-OfficeWork -BeforeVersion $beforeVersion } catch {}
    if ($work -eq 'update') { $updateStarted = $true }
    if ($null -eq $work) { $quiet += 10 } else { $quiet = 0 }
    # Without a known starting version success cannot be proven, so no extension.
    if ($beforeVersion -ne 'unknown') {
        if ($updateStarted) { $monitorLimitSeconds = 2700 }
        # Office works without naming a version yet: never stop in the middle of that.
        elseif ($work -eq 'busy') { $monitorLimitSeconds = [math]::Min(2700, [math]::Max($monitorLimitSeconds, $elapsed + 180)) }
    }
    if ($null -eq $checkedAt) {
        $detectionNow = 0L
        try { $detectionNow = Get-OfficeDetectionTime } catch {}
        if ($detectionNow -gt $detectionBefore) { $checkedAt = [DateTime]::UtcNow; $quiet = 0 }
    }
    if (-not $updateStarted -and $null -ne $checkedAt -and $quiet -ge 120 -and $beforeVersion -ne 'unknown') {
        $restartRequired = Get-RestartRequired
        Write-StepProgress -State 'done' -Progress 1 -RestartRequired $restartRequired -Message "$officeName $beforeVersion is already up to date; Click-to-Run checked and found no newer version."
        exit 0
    }
    $activity = 'Office is still working on its update.'
    try { $activity = Get-OfficeUpdateActivity -BeforeVersion $beforeVersion -ElapsedSeconds $elapsed -CheckedAt $checkedAt -LimitSeconds $monitorLimitSeconds } catch {}
    # Once Office has an update to install, open Office apps hold it up: ask for them to be closed.
    $openApps = @()
    if ($updateStarted) { try { $openApps = @(Get-OpenOfficeApps) } catch {} }
    if ($openApps.Count -gt 0) {
        $left = [math]::Max(1, [int][math]::Ceiling(($monitorLimitSeconds - $elapsed) / 60))
        $activity = Get-OfficeAppsOpenText -Names $openApps -MinutesLeft $left
    }
    # Report what Office is doing as it changes, and at least every 30 seconds.
    if ($activity -ne $lastActivity -or $elapsed - $reported -ge 30) {
        Write-StepProgress -State 'monitoring' -Progress $null -Message $activity
        $lastActivity = $activity
        $reported = $elapsed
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
    Write-StepProgress -State 'attention' -Progress 1 -RestartRequired $restartRequired -Message ('Office did not start its update within {0} minutes. Close all Office apps (including Outlook), then run the updates again.' -f [int]($monitorLimitSeconds / 60))
}
