# Guard & Guide (Windows): the one window, in the QAC look (docs\DESIGN.md "The
# QAC look"). "Guard and Guide.exe" starts this (as administrator, with no console window).
# A green sidebar on the left (the QAC badge, Overview, Updates, History, Password strength, Scam safety, Learn about AI,
# Settings, and "Need a hand?" when someone to ask was added) and the page on the right:
#   Overview, the report and History: native WPF pages (QacPages.ps1) drawn from the report model.
#   Checking: this window; runs collect\Assess-Windows.ps1 in a hidden PowerShell and shows each step.
#   Updates: the update screens (collect\Update-Windows.ps1 -EmbedIn), inside this window.
#   Password strength: how strong a password is and how to make great ones (nothing typed is kept).
#   Scam safety: short lessons with drawn pictures of scams and red flags that appear one by one
#       (apps\shared\LESSONS.md). Progress is kept in lessons-progress.json, on this computer only.
#   Learn about AI: the Government of Canada's free AI course, how to check it is the government's,
#       and buttons that open it in the person's own browser (apps\shared\AI.md).
#   Settings: reminder (every day, week or month), Save report, who to ask for help (the "Need a hand?" card),
#       privacy, how to uninstall, and a small About.
# Things move a little (pages come in, the score ring sweeps, ticks pop): see "motion" in
# collect\WindowParts.ps1. Off when Windows' animations are off, and in pictures.
# See docs\DESIGN.md. Nothing leaves the computer (Learn about AI only opens its four web pages).
#
# Development and tests:
#   -Preview <png> -PreviewScreen home|home-first|overview|overview-next|overview-first|overview-failed|checking|checking-error|updates|history|history-detail|passwords|passwords-strong|passwords-empty|ai|lessons|lesson|settings|about|dialog
#       saves a picture of one page (with a sample of Pat's laptop as the data) and stops.
#       lesson: one step of a lesson, QAC_PREVIEW_LESSON=<lessonId>:<stepIndex>[:pick<N>] (or <lessonId>:done for the
#       finish screen); QAC_PREVIEW_DONE=ai,voice shows those lessons as done (nothing is saved).
#       updates-choose|updates-confirm|updates-work|updates-worklate|updates-done|updates-doneok|updates-norestore: the update
#       screens in this window, with the sample programs in the folder QAC_PREVIEW_UPDATES
#       (apps.json, winget.txt, app root), as a dry run.
#   -Auto check    starts a check as soon as the window opens, then closes it (exit 0 if one was saved).
param(
    [string]$Preview = '',
    [string]$PreviewScreen = 'overview',
    [string]$Auto = '',
    [switch]$UpdateDryRun
)

# The app's Windows calls: its taskbar id, its title bar colour, per-monitor DPI and the scales.
$script:QacNative = '[DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string id);' +
    ' [DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int value, int size);' +
    ' [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr value);' +
    ' [DllImport("user32.dll")] public static extern uint GetDpiForSystem();' +
    ' [DllImport("user32.dll")] public static extern IntPtr MonitorFromWindow(IntPtr hwnd, uint flags);' +
    ' [DllImport("shcore.dll")] public static extern int GetDpiForMonitor(IntPtr monitor, int type, out uint x, out uint y);'
# Sharp text on every screen: the window is drawn at the scale of the screen it is on (per-monitor
# DPI), not stretched by Windows into a blurry picture when that screen's scale differs from the one
# Windows started with (the Scale setting changed, or a second screen). Set before WPF loads, with
# WPF told to follow the screen. Without the call (Windows 10 before 1703) WPF keeps its usual scale.
try {
    Add-Type -Namespace QacApp -Name Taskbar -ErrorAction Stop -MemberDefinition $script:QacNative
    [AppContext]::SetSwitch('Switch.System.Windows.DoNotScaleForDpiChanges', $false)
    [void][QacApp.Taskbar]::SetProcessDpiAwarenessContext([IntPtr]::new(-4))
} catch {}
# This file's own settings are kept in $script:Q before the update script is dot-sourced (at the
# bottom, in this scope): it has parameters with the same names as some of ours.
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
Add-Type -AssemblyName System.Drawing
. ([IO.Path]::Combine($PSScriptRoot, 'QacCommon.ps1'))
# A copy installed in Program Files (it runs as administrator) takes no test switch and no QAC_ override.
$script:QacInstalled = Test-QacUnderProgramFiles ([IO.Path]::GetFullPath([IO.Path]::Combine($PSScriptRoot, '..\..')))
if ($script:QacInstalled) { $Preview = ''; $Auto = ''; $UpdateDryRun = [switch]$false }
$script:Q = @{ Preview = $Preview; PreviewScreen = $PreviewScreen; Auto = $Auto; UpdateDryRun = [bool]$UpdateDryRun; PreviewReal = (-not $script:QacInstalled -and $env:QAC_PREVIEW_REAL -eq '1') }
. ([IO.Path]::Combine($PSScriptRoot, 'QacWindow.xaml.ps1'))
# The report model is QacEngine.ps1's Get-QacReportModel. The small stand-in (QacModelStub.ps1) is
# loaded only to draw pictures (-Preview): a real run never shows made-up data.
if ($Preview) { . ([IO.Path]::Combine($PSScriptRoot, 'QacModelStub.ps1')) }
. ([IO.Path]::Combine($PSScriptRoot, 'QacEngine.ps1'))
$script:Paths = Get-QacPaths $PSScriptRoot
. ([IO.Path]::Combine($script:Paths.CoreDir, 'collect\WindowParts.ps1'))
# The update screens (collect\UpdateWindow.ps1) are drawn in this app's QAC look.
Set-QacTheme 'qac'
# Pictures show each page as it ends up, without motion (unless a moment part-way through is asked
# for while working on the app: QAC_PREVIEW_AT_MS with QAC_MOTION=1).
if ($Preview -and -not ($env:QAC_PREVIEW_AT_MS -and $env:QAC_MOTION -eq '1')) { $script:QacMotion = $false }
. ([IO.Path]::Combine($PSScriptRoot, 'QacPassword.ps1'))
. ([IO.Path]::Combine($PSScriptRoot, 'QacPages.ps1'))
. ([IO.Path]::Combine($PSScriptRoot, 'QacPasswordPage.ps1'))
. ([IO.Path]::Combine($PSScriptRoot, 'QacAiPage.ps1'))
. ([IO.Path]::Combine($PSScriptRoot, 'QacLessonsPage.ps1'))

# The app's own place on the taskbar.
function Set-QacTaskbarId {
    try {
        if (-not ('QacApp.Taskbar' -as [type])) { Add-Type -Namespace QacApp -Name Taskbar -ErrorAction Stop -MemberDefinition $script:QacNative }
        [void][QacApp.Taskbar]::SetCurrentProcessExplicitAppUserModelID($script:QacAppId)
    } catch {}
}
Set-QacTaskbarId

# Windows 11 draws the title bar in the sidebar's light grey with dark text (caption colour 35, text
# colour 36, as 0x00BBGGRR). Windows 10 does not know these and keeps its own bar: nothing to do then.
function Set-QacTitleBar($Win) {
    try {
        $h = (New-Object Windows.Interop.WindowInteropHelper($Win)).Handle
        if ($h -eq [IntPtr]::Zero -or -not ('QacApp.Taskbar' -as [type])) { return }
        $bar = 0x00F5F2F0; $ink = 0x00281810
        [void][QacApp.Taskbar]::DwmSetWindowAttribute($h, 35, [ref]$bar, 4)
        [void][QacApp.Taskbar]::DwmSetWindowAttribute($h, 36, [ref]$ink, 4)
    } catch {}
}

# What each part of the check is called. A step this window does not know is shown under the
# group that is running.
$script:ScanGroups = @(
    @{ title = 'This computer'; steps = @('Computer', 'Windows version', 'Activation', 'Storage', 'Battery') },
    @{ title = 'Windows updates'; steps = @('Update history', 'Update settings', 'Waiting updates') },
    @{ title = 'Security'; steps = @('Antivirus', 'Firewall', 'Encryption', 'Secure Boot and TPM', 'Sign-in and sharing settings', 'User accounts') },
    @{ title = 'Programs'; steps = @('Installed programs', 'Web browsers', 'Startup programs', 'Browser extensions', 'Program updates') },
    @{ title = 'Network and backup'; steps = @('Network settings', 'Network connection', 'Backup', 'Windows 11 readiness') },
    @{ title = 'Saving the check'; steps = @('Saving') }
)
$script:StepWords = @{
    'Computer' = 'Reading the model and serial number'
    'Windows version' = 'Reading the Windows version'
    'Activation' = 'Checking that Windows is activated'
    'Storage' = 'Checking the drives and free space'
    'Battery' = 'Checking the battery'
    'Update history' = 'Reading the update history'
    'Update settings' = 'Reading the update settings'
    'Waiting updates' = 'Asking Windows Update for waiting updates. This can take a few minutes.'
    'Antivirus' = 'Checking the antivirus'
    'Firewall' = 'Checking the firewall'
    'Encryption' = 'Checking drive encryption'
    'Secure Boot and TPM' = 'Checking Secure Boot and the security chip'
    'Sign-in and sharing settings' = 'Checking sign-in and sharing settings'
    'User accounts' = 'Listing the user accounts'
    'Installed programs' = 'Listing the installed programs'
    'Web browsers' = 'Checking the web browsers'
    'Startup programs' = 'Listing what starts with Windows'
    'Browser extensions' = 'Checking the browser add-ons'
    'Program updates' = 'Looking for newer versions of programs. This can take a minute.'
    'Network settings' = 'Checking the network settings'
    'Network connection' = 'Checking the network connection'
    'Backup' = 'Checking backups and restore points'
    'Windows 11 readiness' = 'Checking whether this computer can run Windows 11'
    'Saving' = 'Saving the check'
}

# ------------------------------------------------------------------ helpers --

function Format-QacElapsed([TimeSpan]$T) {
    $s = [int][Math]::Floor($T.TotalSeconds)
    if ($s -lt 60) { return "$s seconds" }
    $m = [int][Math]::Floor($s / 60)
    $rest = $s % 60
    $mw = 'minutes'; if ($m -eq 1) { $mw = 'minute' }
    if ($rest -eq 0) { return "$m $mw" }
    return "$m $mw $rest seconds"
}

# One row of the checking list: a status circle, the title and (while running) what it is doing.
function New-ListRow([string]$State, [string]$Title, [string]$Detail, [bool]$First, [bool]$Pop = $false) {
    $row = New-Object Windows.Controls.Border
    $row.Padding = '20,13,20,13'
    if (-not $First) { $row.BorderBrush = Get-Brush '#EAECF0'; $row.BorderThickness = '0,1,0,0' }
    $g = New-Object Windows.Controls.Grid
    $c0 = New-Object Windows.Controls.ColumnDefinition; $c0.Width = 'Auto'
    $c1 = New-Object Windows.Controls.ColumnDefinition; $c1.Width = '*'
    $g.ColumnDefinitions.Add($c0); $g.ColumnDefinitions.Add($c1)
    $iconBox = New-Object Windows.Controls.Grid
    $iconBox.Width = 26
    $iconBox.Margin = '0,0,14,0'
    $iconBox.VerticalAlignment = 'Top'
    $si = New-StatusIcon $State 22
    [void]$iconBox.Children.Add($si)
    if ($Pop) { Invoke-QacPop $si }
    $text = New-Object Windows.Controls.StackPanel
    $text.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($text, 1)
    $t = New-Text $Title 15 '#101828' 'SemiBold'
    $t.TextWrapping = 'Wrap'
    [void]$text.Children.Add($t)
    if ($Detail) {
        $color = '#667085'
        if ($State -eq 'running') { $color = '#0F766E' }
        $d = New-Text $Detail 13.5 $color
        $d.TextWrapping = 'Wrap'
        $d.Margin = '0,2,0,0'
        [void]$text.Children.Add($d)
    }
    [void]$g.Children.Add($iconBox)
    [void]$g.Children.Add($text)
    $row.Child = $g
    return $row
}

# The best frame of the icon file for a size, read whole so the file is not held open.
function Get-QacFrame([string]$IcoFile, [int]$Size) {
    try {
        if ([IO.File]::Exists($IcoFile)) {
            $ms = New-Object IO.MemoryStream(, [IO.File]::ReadAllBytes($IcoFile))
            $dec = [Windows.Media.Imaging.BitmapDecoder]::Create($ms, 'None', 'OnLoad')
            $best = $null
            foreach ($f in $dec.Frames) { if ($f.PixelWidth -ge $Size -and (-not $best -or $f.PixelWidth -lt $best.PixelWidth)) { $best = $f } }
            if (-not $best) { $best = $dec.Frames[$dec.Frames.Count - 1] }
            $best.Freeze()
            return $best
        }
    } catch {}
    return $null
}

function Set-BigIcon($Panel, [string]$State, [string]$Glyph = '') {
    $Panel.Children.Clear()
    if ($Glyph) {
        $e = New-Object Windows.Shapes.Ellipse
        $e.Width = 54; $e.Height = 54
        $e.Fill = Get-Brush '#E6F4F1'
        [void]$Panel.Children.Add($e)
        [void]$Panel.Children.Add((New-Glyph $Glyph 22 '#0F766E'))
        return
    }
    if ($State -eq 'running') { $pulse = New-QacPulse 54; if ($pulse) { [void]$Panel.Children.Add($pulse) } }
    [void]$Panel.Children.Add((New-StatusIcon $State 54))
}

function Set-Bar([double]$Fraction, [bool]$Now = $false) {
    $S = $script:QS
    $S.frac = $Fraction
    $w = $S.OverallBox.ActualWidth * $Fraction
    if ($w -gt 0 -and $w -lt 8) { $w = 8 }
    Set-QacWidth $S.OverallFill $w $Now
}

# A question or notice over the window. OnYes runs when the main button is pressed.
# Mode names the question ('stop': stop the check; 'stopclose': stop it and close), so it can be
# taken away when it is no longer true (Complete-QacCheck).
function Show-QacDialog([string]$Title, [string]$Text, [string]$YesText, [string]$NoText, [scriptblock]$OnYes = $null, [string]$Mode = '') {
    $S = $script:QS
    $S.dialogMode = $Mode
    $S.DlgTitle.Text = $Title
    $S.DlgText.Text = $Text
    $S.DlgYes.Content = $YesText
    if ($NoText) { $S.DlgNo.Content = $NoText; $S.DlgNo.Visibility = 'Visible' } else { $S.DlgNo.Visibility = 'Collapsed' }
    $S.dialogYes = $OnYes
    $S.Overlay.Visibility = 'Visible'
    [void]$S.DlgYes.Focus()
}

# Settings > About: a small box over the window with the app's name, its version and release date,
# what it does and who made it (a name only: no email, phone or web address). Close or Esc closes it;
# the focus goes back to About.
function Show-QacAbout {
    $S = $script:QS
    $S.AboutVersion.Text = Get-QacVersionLine
    $S.AboutOverlay.Visibility = 'Visible'
    [void]$S.BtnAboutClose.Focus()
}

function Close-QacAbout {
    $S = $script:QS
    if ($S.AboutOverlay.Visibility -ne 'Visible') { return }
    $S.AboutOverlay.Visibility = 'Collapsed'
    [void]$S.BtnAbout.Focus()
}

function Close-QacDialog([bool]$Yes) {
    $S = $script:QS
    $S.Overlay.Visibility = 'Collapsed'
    $act = $S.dialogYes
    $S.dialogYes = $null
    $S.dialogMode = ''
    if ($Yes -and $act) { & $act }
}

# ------------------------------------------------------------------- pages --

function Show-Page([string]$Name) {
    $S = $script:QS
    # Nothing typed on the Passwords page is kept once it is left.
    if ($S.page -eq 'passwords' -and $Name -ne 'passwords') { Clear-QacPasswordPage }
    # A lesson's picture that moves (a voice wave) stops when the page is left.
    if ($S.page -eq 'lessons' -and $Name -ne 'lessons') { Stop-QacLessonMotion }
    $S.page = $Name
    $S.historyDetail = $false
    # The "Your check is done" card (after Home's Start) is shown on that report only.
    if ($Name -ne 'overview') { $S.nextUpdates = $false }
    $S.ReportScroll.Visibility = 'Collapsed'
    $S.CheckScreen.Visibility = 'Collapsed'
    $S.UpdatesBorder.Visibility = 'Collapsed'
    $S.SettingsScreen.Visibility = 'Collapsed'
    $S.PasswordScreen.Visibility = 'Collapsed'
    $S.AiScreen.Visibility = 'Collapsed'
    $S.LessonsScreen.Visibility = 'Collapsed'
    $navName = $Name
    switch ($Name) {
        'home' { $S.ReportScroll.Visibility = 'Visible' }
        'overview' { $S.ReportScroll.Visibility = 'Visible' }
        'history' { $S.ReportScroll.Visibility = 'Visible' }
        'checking' { $S.CheckScreen.Visibility = 'Visible'; $navName = $(if ($S.thenUpdate -and $S.thenUpdateNav) { $S.thenUpdateNav } else { 'overview' }) }
        'updates' { $S.UpdatesBorder.Visibility = 'Visible' }
        'passwords' { $S.PasswordScreen.Visibility = 'Visible' }
        'ai' { $S.AiScreen.Visibility = 'Visible' }
        'lessons' { $S.LessonsScreen.Visibility = 'Visible' }
        'settings' { $S.SettingsScreen.Visibility = 'Visible' }
    }
    $S.navQuiet = $true
    switch ($navName) {
        'home' { $S.NavHome.IsChecked = $true }
        'overview' { $S.NavOverview.IsChecked = $true }
        'updates' { $S.NavUpdates.IsChecked = $true }
        'history' { $S.NavHistory.IsChecked = $true }
        'passwords' { $S.NavPasswords.IsChecked = $true }
        'ai' { $S.NavAi.IsChecked = $true }
        'lessons' { $S.NavLessons.IsChecked = $true }
        'settings' { $S.NavSettings.IsChecked = $true }
    }
    $S.navQuiet = $false
    if ($S.previewHold) { return }
    if (($Name -eq 'overview' -or $Name -eq 'history') -and $S.reportFailed) { Show-QacFailedPage $S.ReportPanel; $S.ReportScroll.ScrollToTop() }
    elseif ($Name -eq 'overview') { Show-QacOverviewPage $S.ReportPanel $S.model ([bool]$S.nextUpdates); $S.ReportScroll.ScrollToTop() }
    elseif ($Name -eq 'home') { Show-QacHomePage $S.ReportPanel $S.model; $S.ReportScroll.ScrollToTop() }
    elseif ($Name -eq 'history') { Show-QacHistoryPage $S.ReportPanel $S.model; $S.ReportScroll.ScrollToTop() }
    if ($Name -eq 'updates') { Start-QacUpdates }
    if ($Name -eq 'settings') { Update-SettingsPage }
    if ($Name -eq 'passwords') { Show-QacPasswordPage $S.PwPanel; $S.PasswordScreen.ScrollToTop() }
    if ($Name -eq 'ai') { Show-QacAiPage $S.AiPanel; $S.AiScreen.ScrollToTop() }
    if ($Name -eq 'lessons') { Show-QacLessonsPage $S.LessonsPanel; $S.LessonsScreen.ScrollToTop() }
    Show-PageMotion $Name
}

# Each page comes in: its cards one after another, rising a little into place.
function Show-PageMotion([string]$Name) {
    $S = $script:QS
    if (-not (Test-QacMotion)) { return }
    switch ($Name) {
        'home' { Invoke-QacStagger $S.ReportPanel }
        'overview' { Invoke-QacStagger $S.ReportPanel }
        'history' { Invoke-QacStagger $S.ReportPanel }
        'checking' { Invoke-QacFadeIn $S.CheckScreen.Content 0 10 }
        'updates' { Invoke-QacFadeIn $S.UpdatesBorder 0 8 }
        'passwords' { Invoke-QacStagger $S.PwPanel }
        'ai' { Invoke-QacStagger $S.AiPanel }
        'lessons' { Invoke-QacStagger $S.LessonsPanel }
        'settings' { Invoke-QacStagger $S.SettingsScreen.Content }
    }
}

function Invoke-QacNav([string]$Name) {
    $S = $script:QS
    if ($S.navQuiet) { return }
    # While a check runs, Overview shows it; the other pages can still be looked at.
    if ($Name -eq 'overview' -and $S.checking) { Show-Page 'checking'; return }
    # A check that went wrong while another page was being looked at: Overview shows that, once.
    if ($Name -eq 'overview' -and $S.errorUnseen) { $S.errorUnseen = $false; Show-Page 'checking'; return }
    # Checking always comes before updating (Start-QacCheckThenUpdate).
    if ($Name -eq 'updates' -and $S.page -ne 'updates') { Start-QacCheckThenUpdate 'updates'; return }
    # The page already shown: Overview and History are drawn again (from one past check, History
    # goes back to the list), and so is Scam safety (from a lesson back to the list); the others stay
    # as they are (nothing typed is lost).
    if ($Name -eq $S.page -and $Name -ne 'home' -and $Name -ne 'overview' -and $Name -ne 'history' -and $Name -ne 'lessons') { return }
    Show-Page $Name
}

# The sidebar. A page opens when its item becomes checked (mouse, keyboard or a screen reader), and
# also when the item already checked is pressed again (to leave one past check in History, or the
# page that says a check went wrong). A press on an item not yet checked gives Checked and then
# Click: the page is drawn once.
function Invoke-QacNavChecked([string]$Name) {
    $S = $script:QS
    if ($S.navQuiet) { return }
    $S.navChecked = @{ name = $Name; at = [Environment]::TickCount }
    Invoke-QacNav $Name
}
function Invoke-QacNavClick([string]$Name) {
    $S = $script:QS
    $c = $S.navChecked
    $S.navChecked = $null
    if ($c -and $c.name -eq $Name -and [Math]::Abs([Environment]::TickCount - $c.at) -lt 1000) { return }
    Invoke-QacNav $Name
}

# ------------------------------------------------------------- the report --

# Each past check's result, kept while the app runs (Get-QacReportModel's Options.Cache): after a
# check, or for one past check in History, only what is new is worked out again.
$script:QacModelCache = @{}

# The report model for the checks given (the last one is what the report is about): the real
# Get-QacReportModel (QacEngine.ps1). It throws when the report cannot be made; the callers say so.
# Only a picture (-Preview, without QAC_PREVIEW_REAL=1) uses the stand-in.
function Get-QacModelFor($Checks, $Updates) {
    if (@($Checks).Count -eq 0) { return $null }
    if ($script:Q.Preview -and -not $script:Q.PreviewReal) { return (Get-QacReportModelStub $Checks $Updates @{}) }
    return (Get-QacReportModel -Checks @($Checks) -Updates @($Updates) -Options @{ Cache = $script:QacModelCache })
}

# Reads the saved checks and update runs again and makes the model for the newest check.
function Update-QacData {
    $S = $script:QS
    $S.data = @{ checks = @(Get-QacChecks $S.paths); updates = @(Get-QacUpdateRuns $S.paths) }
    $S.model = $null; $S.reportFailed = $false
    try { $S.model = Get-QacModelFor $S.data.checks $S.data.updates }
    catch { $S.reportFailed = $true }
}

# The model for one past check (the checks up to it), by its time.
# The technical log of the update run History shows at this time (its finish, or its start when it
# has none), while it is still kept: UpdateCore.ps1 writes one for each run and keeps the newest 30.
function Get-QacUpdateLogPath([string]$At) {
    $S = $script:QS
    if (-not $At -or -not $S.paths -or -not $S.data) { return $null }
    foreach ($r in @($S.data.updates)) {
        if (-not $r) { continue }
        $t = "$($r.finishedAt)"
        if (-not $t) { $t = "$($r.startedAt)" }
        if ($t -ne $At) { continue }
        $name = "$($r.log)"
        if ($name -cnotmatch '^update [0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{6}\.log$') { return $null }
        $p = [IO.Path]::Combine($S.paths.DataDir, 'logs', $name)
        if ([IO.File]::Exists($p)) { return $p }
        return $null
    }
    return $null
}

function Get-QacModelAt([string]$At) {
    $S = $script:QS
    $upTo = @()
    foreach ($c in $S.data.checks) { $upTo += $c; if ("$($c.at)" -eq $At) { try { return (Get-QacModelFor $upTo $S.data.updates) } catch { return $null } } }
    return $null
}

# What the page's buttons ask for.
function Invoke-QacAction([string]$Action, [string]$Arg) {
    $S = $script:QS
    switch ($Action) {
        'check' { Start-QacCheck $false }
        'start' { Start-QacCheckThenUpdate 'home' }
        'update' { Start-QacCheckThenUpdate 'updates' }
        # Continue to updates (on the report of the check that Start just made): the updates, never
        # another check, however long the person read the report.
        'next' { if (-not $S.checking) { Show-Page 'updates' } }
        'report' { Show-Page 'overview' }
        'page' { if (@('lessons', 'passwords', 'ai') -contains $Arg) { Show-Page $Arg } }
        'history' { Show-Page 'history' }
        'openCheck' {
            $m = Get-QacModelAt $Arg
            if ($m) { Show-QacCheckDetail $S.ReportPanel $m; $S.detailModel = $m; $S.historyDetail = $true; $S.ReportScroll.ScrollToTop(); Invoke-QacStagger $S.ReportPanel }
        }
        'openLog' {
            # Notepad from Windows' own folder. It runs as administrator, as this window does: the
            # log is in the data folder, which only administrators can read.
            $p = Get-QacUpdateLogPath $Arg
            if ($p) { try { Start-Process -FilePath ([IO.Path]::Combine([Environment]::SystemDirectory, 'notepad.exe')) -ArgumentList ('"' + $p + '"') } catch {} }
        }
        'saveReport' {
            $m = $S.model
            if ($Arg -and $Arg -ne 'latest') { $m = Get-QacModelAt $Arg }
            [void](Save-QacReportFile $m)
        }
    }
}

function Save-QacReportFile($Model) {
    $S = $script:QS
    if (-not $Model) { return $false }
    try {
        $day = (ConvertTo-QacLocal "$($Model.lastChecked)")
        $name = 'Computer report'
        if ($day) { $name += ' ' + $day.ToString('yyyy-MM-dd') }
        $dlg = New-Object Microsoft.Win32.SaveFileDialog
        $dlg.Title = 'Save report'
        $dlg.Filter = 'Text file (*.txt)|*.txt'
        $dlg.DefaultExt = '.txt'
        $dlg.AddExtension = $true
        $dlg.OverwritePrompt = $true
        $dlg.FileName = (ConvertTo-QacFileName $name '.txt')
        $docs = [Environment]::GetFolderPath('MyDocuments')
        if ($docs -and [IO.Directory]::Exists($docs)) { $dlg.InitialDirectory = $docs }
        if ($dlg.ShowDialog($S.win) -ne $true) { return $false }
        # A byte order mark, so Notepad and every printer program read it as UTF-8.
        [IO.File]::WriteAllText($dlg.FileName, (ConvertTo-QacReportText $Model), (New-Object Text.UTF8Encoding($true)))
        # Said where the button was pressed: on Settings under its button, elsewhere in a notice.
        if ($S.page -eq 'settings') {
            $S.SaveNote.Text = 'Saved: ' + $dlg.FileName
            $S.SaveNote.Foreground = Get-Brush '#067647'
            $S.SaveNote.Visibility = 'Visible'
        } else {
            Show-QacDialog 'Report saved' ('It is saved as "' + [IO.Path]::GetFileName($dlg.FileName) + '" in ' + [IO.Path]::GetDirectoryName($dlg.FileName) + '.') 'OK' ''
        }
        return $true
    } catch {
        Show-QacDialog 'The report could not be saved' ('Choose another folder and try again. (' + ($_.Exception.Message -replace '\s+', ' ') + ')') 'OK' ''
        return $false
    }
}

# ---------------------------------------------------------------- checking --

# Checking always comes before updating. Start (Home), Update now (the report) and Updates (the
# sidebar) check the computer first, then open the updates; the updates end with another check
# (QacOnDone). After Start, the report comes first, with the score and "Continue to updates"
# (Complete-QacCheck). Straight to the updates when they are already open, when a check is running (they
# open when it ends), or when the computer was checked in the last hour.
function Start-QacCheckThenUpdate([string]$Nav = 'home') {
    $S = $script:QS
    if ($S.updatesStarted -or $S.updateBusy -or $S.checking -or (Test-QacCheckedLately)) { Show-Page 'updates'; return }
    $S.thenUpdate = $true
    $S.thenUpdateNav = $Nav
    Start-QacCheck $false
    if (-not $S.checking) { $S.thenUpdate = $false }
}

# True when the newest saved check is less than an hour old.
function Test-QacCheckedLately {
    $at = Get-QacLastCheckAt
    if (-not $at) { return $false }
    $m = ((Get-Date) - $at).TotalMinutes
    return ($m -ge -5 -and $m -lt 60)
}

function Start-QacCheck([bool]$Again) {
    $S = $script:QS
    if ($S.checking) { Show-Page 'checking'; return }
    if ($S.updateBusy) {
        Show-QacDialog 'Updates are running' 'Wait for the updates to finish, then check your computer again.' 'OK' ''
        return
    }
    if (-not [IO.File]::Exists($S.paths.AssessScript)) {
        Show-ErrorScreen 'The check could not start' 'Some of the app''s files are missing. Install Guard & Guide again.'
        return
    }
    $problem = Get-QacDataProblem $S.paths
    if ($problem) {
        Show-ErrorScreen 'The app''s folder is not right' $problem
        return
    }
    # The checks folder lives inside the data folder the installer made.
    try { [void][IO.Directory]::CreateDirectory($S.paths.ChecksDir) } catch {}
    if (-not (Test-QacDataWritable $S.paths.ChecksDir)) {
        Show-ErrorScreen 'Your checks cannot be saved' ('This computer would not let the app save in its folder (' + $S.paths.DataDir + '). Close the app and open it again, and choose Yes when Windows asks for permission.')
        return
    }
    $stamp = Get-Date -Format 'yyyy-MM-dd HHmmss'
    $file = [IO.Path]::Combine($S.paths.ChecksDir, $stamp + '\scan.json')
    $S.checking = $true
    $S.errorUnseen = $false
    Set-QacUpdatesLock
    Show-Page 'checking'
    Reset-QacFollow $S.checkFollow
    $S.CheckScreen.ScrollToTop()
    $S.BtnBackReport.Visibility = 'Collapsed'
    $S.BarPanel.Visibility = 'Visible'
    $S.ListCard.Visibility = 'Visible'
    $S.BtnStop.Visibility = 'Visible'
    $S.BtnRetry.Visibility = 'Collapsed'
    Set-BigIcon $S.BigIcon 'running'
    if ($Again) { $S.ChkTitle.Text = 'Checking your computer again' } else { $S.ChkTitle.Text = 'Checking your computer' }
    $S.ChkSub.Text = 'This usually takes a few minutes. Nothing on your computer is changed, and you can keep using it.'
    if ($S.thenUpdate -and $S.thenUpdateNav -eq 'home') { $S.ChkSub.Text = 'Step 1 of 2: when the check is done, you see your score, then the updates. ' + $S.ChkSub.Text }
    elseif ($S.thenUpdate) { $S.ChkSub.Text = 'Step 1 of 2: when the check is done, the updates open. ' + $S.ChkSub.Text }
    $S.groupState = @()
    foreach ($g in $script:ScanGroups) { $S.groupState += @{ state = 'pending'; detail = '' } }
    $S.groupIndex = -1
    Set-Bar 0 $true
    $S.OverallText.Text = 'Starting...'
    $S.groupShown = $null
    Update-GroupRows
    Invoke-QacStagger $S.ListRows 30
    $extra = ''
    if ($S.paths.AssessArgs) { $extra = ' ' + $S.paths.AssessArgs }
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = [IO.Path]::Combine($PSHOME, 'powershell.exe')
    $psi.Arguments = '-NoProfile -ExecutionPolicy Bypass -File "' + $S.paths.AssessScript + '" -Ui -NoOpen -ScanFile "' + $file + '"' + $extra
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.RedirectStandardInput = $true
    $psi.WorkingDirectory = [Environment]::SystemDirectory
    $S.child = @{ file = $file; done = $null; fatal = $null; started = Get-Date; steps = 0; total = 26; step = ''; stopped = $false }
    try { $p = [Diagnostics.Process]::Start($psi) } catch {
        $S.checking = $false
        Show-ErrorScreen 'The check could not start' ('Windows would not start PowerShell: ' + $_.Exception.Message)
        return
    }
    $S.child.proc = $p
    $S.child.reader = $p.StandardOutput
    $S.child.readTask = $p.StandardOutput.ReadLineAsync()
    $S.child.errTask = $p.StandardError.ReadToEndAsync()
    $S.timer.Start()
}

function Stop-QacCheck {
    $S = $script:QS
    if (-not $S.child -or -not $S.child.proc) { return }
    $S.child.stopped = $true
    # The whole tree: the Windows Update search runs in a PowerShell of its own.
    try { if (-not $S.child.proc.HasExited) { & ([IO.Path]::Combine([Environment]::SystemDirectory, 'taskkill.exe')) /PID $S.child.proc.Id /T /F 2>&1 | Out-Null } } catch {}
}

function Watch-QacCheck {
    $S = $script:QS
    $c = $S.child
    if (-not $c -or -not $c.proc) { $S.timer.Stop(); return }
    $n = 0
    while ($c.readTask -and $c.readTask.IsCompleted -and $n -lt 400) {
        $line = $null
        try { $line = $c.readTask.Result } catch { $line = $null }
        if ($null -eq $line) { $c.readTask = $null; break }
        $c.readTask = $c.reader.ReadLineAsync()
        Receive-QacChildLine $line
        $n++
    }
    Update-ScanText
    if ($null -eq $c.readTask -and $c.proc.HasExited) {
        $S.timer.Stop()
        Complete-QacCheck
    }
}

function Receive-QacChildLine([string]$Line) {
    $S = $script:QS
    $c = $S.child
    if (-not $Line.StartsWith('@@QAC@@')) { return }
    $m = $null
    try { $m = $Line.Substring(7) | ConvertFrom-Json } catch { return }
    switch ("$($m.t)") {
        'start' { if ($m.total -gt 0) { $c.total = [int]$m.total } }
        'step' { Set-ScanStep "$($m.name)" }
        'done' { $c.done = $m }
        'fatal' { $c.fatal = "$($m.message)" }
    }
}

function Complete-QacCheck {
    $S = $script:QS
    $c = $S.child
    $err = ''
    try { if ($c.errTask.IsCompleted) { $err = "$($c.errTask.Result)".Trim() } } catch {}
    try { $c.proc.Dispose() } catch {}
    $c.proc = $null
    $S.checking = $false
    # A "stop the check?" question still open is no longer true: it goes.
    if (($S.dialogMode -eq 'stop' -or $S.dialogMode -eq 'stopclose') -and $S.Overlay.Visibility -eq 'Visible') { Close-QacDialog $false }
    Set-QacUpdatesLock
    # Only the check page moves on to the report: a person looking at another page (Passwords,
    # Updates, Settings) is left there.
    $onCheck = ($S.page -eq 'checking')
    # A check started by Start (or Update now, or Updates) goes on to the updates; after Start, the
    # report comes first, with its score and "Continue to updates".
    $then = [bool]$S.thenUpdate
    $fromStart = ("$($S.thenUpdateNav)" -eq 'home')
    $S.thenUpdate = $false
    if ($c.stopped) {
        try { $dir = [IO.Path]::GetDirectoryName($c.file); if ([IO.Directory]::Exists($dir) -and @([IO.Directory]::GetFileSystemEntries($dir)).Count -eq 0) { [IO.Directory]::Delete($dir) } } catch {}
        if ($onCheck) { Show-Page $(if ($then) { 'home' } else { 'overview' }) }
        return
    }
    if ($c.done -and [IO.File]::Exists($c.file)) {
        $S.autoOk = $true
        Update-QacData
        if ($onCheck -and $then -and $fromStart) { $S.nextUpdates = $true; Show-Page 'overview' }
        elseif ($onCheck -and $then) { Show-Page 'updates' }
        elseif ($onCheck) { Show-Page 'overview' }
        elseif ($S.page -eq 'home') { Show-Page 'home' }
        elseif ($S.page -eq 'history' -and -not $S.historyDetail) { Show-Page 'history' }
        elseif ($S.page -eq 'updates' -and -not $S.updatesStarted) { Start-QacUpdates }
        if ($S.autoClose) { $S.closing = $true; $S.win.Close() }
        return
    }
    if ($S.page -eq 'updates' -and -not $S.updatesStarted) { Start-QacUpdates }
    if ($c.fatal) { Show-ErrorScreen 'The check could not be saved' ($c.fatal + ' Try again.') (-not $onCheck); return }
    $why = ''
    if ($err) { $why = (@($err -split "`r?`n" | Where-Object { $_.Trim() }) | Select-Object -First 2) -join ' '; $why = ($why -replace '\s+', ' ').Trim(); if ($why.Length -gt 300) { $why = $why.Substring(0, 300) + '...' } }
    $where = ''
    if ($c.step -and $script:StepWords[$c.step]) { $where = 'It stopped while: ' + $script:StepWords[$c.step].Split('.')[0] + '. ' }
    $text = $where + 'Try again. If it keeps happening, restart the computer first.'
    if ($why) { $text += ' (It said: ' + $why + ')' }
    Show-ErrorScreen 'The check stopped before it finished' $text (-not $onCheck)
}

# The check page says what went wrong, with Try again (and a way back to the last report when there
# is one). Later: another page is being looked at, so it is shown when Overview is next opened.
function Show-ErrorScreen([string]$Title, [string]$Text, [bool]$Later = $false) {
    $S = $script:QS
    $S.checking = $false
    Set-QacUpdatesLock
    if ($Later) { $S.errorUnseen = $true } else { $S.errorUnseen = $false; Show-Page 'checking' }
    # What went wrong, at the top; no more following.
    Reset-QacFollow $S.checkFollow
    $S.CheckScreen.ScrollToTop()
    Set-BigIcon $S.BigIcon 'failed'
    $S.ChkTitle.Text = $Title
    $S.ChkSub.Text = $Text
    $S.BarPanel.Visibility = 'Collapsed'
    $S.ListCard.Visibility = 'Collapsed'
    $S.BtnStop.Visibility = 'Collapsed'
    $S.BtnRetry.Visibility = 'Visible'
    $S.BtnBackReport.Visibility = $(if ($S.model -and -not $S.reportFailed) { 'Visible' } else { 'Collapsed' })
    if ($S.autoClose) { $S.closing = $true; $S.win.Close() }
}

function Update-GroupRows {
    $S = $script:QS
    $S.ListRows.Children.Clear()
    $was = $S.groupShown
    $now = @()
    $working = $null
    for ($i = 0; $i -lt $script:ScanGroups.Count; $i++) {
        $gs = $S.groupState[$i]
        $detail = $gs.detail
        if ($gs.state -eq 'done') { $detail = 'Done' } elseif ($gs.state -eq 'pending') { $detail = '' }
        # A part that has just finished: its tick pops.
        $pop = ($gs.state -eq 'done' -and $null -ne $was -and $i -lt @($was).Count -and @($was)[$i] -ne 'done')
        $row = New-ListRow $gs.state $script:ScanGroups[$i].title $detail ($i -eq 0) $pop
        [void]$S.ListRows.Children.Add($row)
        if ($gs.state -eq 'running') { $working = $row }
        $now += $gs.state
    }
    $S.groupShown = $now
    # The part being checked stays in view (unless the person has scrolled away).
    if ($working -and $S.checking) { Invoke-QacFollow $S.checkFollow $working }
}

function Set-ScanStep([string]$Name) {
    $S = $script:QS
    $c = $S.child
    $c.steps++
    $c.step = $Name
    $gi = -1
    for ($i = 0; $i -lt $script:ScanGroups.Count; $i++) { if ($script:ScanGroups[$i].steps -contains $Name) { $gi = $i } }
    if ($gi -lt 0) { $gi = [Math]::Max(0, $S.groupIndex) }
    for ($i = 0; $i -lt $script:ScanGroups.Count; $i++) {
        if ($i -lt $gi) { $S.groupState[$i].state = 'done' }
        elseif ($i -eq $gi) { $S.groupState[$i].state = 'running' }
    }
    $words = $script:StepWords[$Name]
    if (-not $words) { $words = $Name }
    $S.groupState[$gi].detail = $words
    $S.groupIndex = $gi
    Update-GroupRows
    Set-Bar ([Math]::Min(0.98, ([double]$c.steps - 1) / [Math]::Max(1, $c.total)))
}

function Update-ScanText {
    $S = $script:QS
    $c = $S.child
    if (-not $c -or -not $c.started) { return }
    $el = Format-QacElapsed ((Get-Date) - $c.started)
    $text = ''
    if ($el) { $text = $el + ' so far' }
    if ($c.steps -gt 0) {
        $text = 'Step ' + [Math]::Min($c.steps, $c.total) + ' of ' + $c.total + $(if ($text) { '  ' + [char]0x00B7 + '  ' + $text } else { '' })
    } elseif (-not $text) { $text = 'Just started' }
    $S.OverallText.Text = $text
}

# ----------------------------------------------------------------- updates --

function Show-UpdatesNote([string]$Title, [string]$Text) {
    $S = $script:QS
    $g = New-Object Windows.Controls.Grid
    $sp = New-Object Windows.Controls.StackPanel
    $sp.VerticalAlignment = 'Center'; $sp.HorizontalAlignment = 'Center'; $sp.MaxWidth = 460
    $t = New-Text $Title 22 '#101828' 'SemiBold'
    $t.HorizontalAlignment = 'Center'
    [void]$sp.Children.Add($t)
    $d = New-Text $Text 13.5 '#667085'
    $d.TextWrapping = 'Wrap'; $d.TextAlignment = 'Center'; $d.Margin = '0,8,0,0'
    [void]$sp.Children.Add($d)
    [void]$g.Children.Add($sp)
    $S.UpdatesHost.Content = $g
}

# While a check runs, updates cannot start: the update screens are greyed, with a note saying why
# (before they are opened, Start-QacUpdates says it instead). And a check never starts while
# updates run (Start-QacCheck).
function Set-QacUpdatesLock {
    $S = $script:QS
    $lock = [bool]$S.checking
    $S.UpdatesHost.IsEnabled = -not $lock
    $S.UpdatesLock.Visibility = $(if ($lock -and $S.updatesStarted) { 'Visible' } else { 'Collapsed' })
}

# Opening the Updates page builds the update screens inside it (once per run). The update
# script has to be dot-sourced at the top level of this file (the loop at the bottom does it): its
# functions must stay where the window's handlers can find them. This only asks the loop to.
function Start-QacUpdates {
    $S = $script:QS
    if ($S.updatesStarted) { return }
    if ($S.checking) {
        Show-UpdatesNote 'Your computer is being checked' 'Updates can start when the check has finished.'
        return
    }
    $u = $S.paths.UpdateScript
    if (-not [IO.File]::Exists($u) -or -not ([IO.File]::ReadAllText($u)).Contains('EmbedIn')) {
        Show-UpdatesNote 'Updates could not open' 'Some of the app''s files are missing or too old. Install Guard & Guide again.'
        return
    }
    if (-not $S.frame) { return }
    $problem = Get-QacDataProblem $S.paths
    if ($problem) {
        Show-UpdatesNote 'Updates could not open' $problem
        return
    }
    $S.updatesStarted = $true
    Set-QacUpdatesLock
    $S.wantUpdates = $true
    $S.frame.Continue = $false
}

# Called by the loop, right after the update script was dot-sourced, when that failed.
function Show-UpdatesFailed([string]$Why) {
    $script:QS.updatesStarted = $false
    Show-UpdatesNote 'Updates could not open' ('Try again in a moment. (' + ($Why -replace '\s+', ' ') + ')')
}

$script:QacOnBusy = { param([bool]$busy) $script:QS.updateBusy = $busy }
# The done screen's main button: the update window is cleared, and the computer is checked again.
$script:QacOnDone = {
    param($result)
    $S = $script:QS
    $S.updateBusy = $false
    $S.UpdatesHost.Content = $null
    $S.updatesStarted = $false
    Start-QacCheck $true
}

# ---------------------------------------------------------------- settings --

function Update-SettingsPage {
    $S = $script:QS
    # A note from an earlier time is not news any more.
    $S.SaveNote.Visibility = 'Collapsed'
    # A reminder day still waiting to be saved is saved now, before the boxes are reset from the
    # settings: otherwise the waiting tick would save the old day back.
    if ($S.dayTimer -and $S.dayTimer.IsEnabled) { Save-QacReminderChoice }
    $S.quiet = $true
    $S.ReminderBox.IsChecked = [bool]$S.settings.reminder
    $S.EveryBox.SelectedIndex = $(switch ("$($S.settings.reminderEvery)") { 'day' { 0 } 'week' { 1 } default { 2 } })
    $S.DayBox.SelectedItem = [int]$S.settings.reminderDay
    $S.WeekdayBox.SelectedIndex = [Math]::Min(6, [Math]::Max(0, [int]$S.settings.reminderWeekday - 1))
    Update-QacReminderRow
    $S.DayRow.IsEnabled = [bool]$S.settings.reminder
    $S.DayRow.Opacity = $(if ($S.settings.reminder) { 1.0 } else { 0.5 })
    $S.quiet = $false
    Update-QacContactBoxes
}

# ------------------------------------------------------------ need a hand --
# The sidebar's "Need a hand?" card and Settings > "Who to ask for help" (docs\DESIGN.md): plain text
# only, never a link, kept on this computer (QacCommon.ps1).

# The sidebar card, from the saved contact: shown only when someone is set.
function Update-QacContactCard {
    $S = $script:QS
    $c = Read-QacContact $S.paths
    $S.contactText = $(if ($c) { $c.email } else { '' })
    $S.ContactName.Text = $(if ($c) { $c.name } else { '' })
    if (-not $c) { $S.ContactEmail.Text = '' }
    # The small sign the rail shows instead (Update-QacSidebarFit): the same words, in its tooltip.
    $tip = $(if ($c) { 'Need a hand? ' + $c.name + ', ' + $c.email } else { '' })
    $tt = New-Object Windows.Controls.ToolTip
    $tt.Content = $tip; $tt.PlacementTarget = $S.ContactMini; $tt.Placement = 'Right'
    $S.ContactMini.ToolTip = $tt
    [Windows.Automation.AutomationProperties]::SetName($S.ContactMini, $tip)
    # The card or the sign, by the window's width: decided there.
    $S.sidebarKey = $null
    Update-QacSidebarFit
}

# The width a line of text takes in a TextBlock's font at a given size.
function Measure-QacTextWidth($Tb, [string]$Text, [double]$Size) {
    $tf = New-Object Windows.Media.Typeface ($Tb.FontFamily, $Tb.FontStyle, $Tb.FontWeight, $Tb.FontStretch)
    $ft = New-Object Windows.Media.FormattedText ($Text, [Globalization.CultureInfo]::CurrentUICulture, [Windows.FlowDirection]::LeftToRight, $tf, $Size, [Windows.Media.Brushes]::Black)
    return $ft.WidthIncludingTrailingWhitespace
}

# An address on two lines: the name and the "@", then the domain.
function Set-QacAddressLines($Tb, [string]$First, [string]$Second) {
    $Tb.Inlines.Clear()
    $Tb.Inlines.Add((New-Object Windows.Documents.Run $First))
    $Tb.Inlines.Add((New-Object Windows.Documents.LineBreak))
    $Tb.Inlines.Add((New-Object Windows.Documents.Run $Second))
}

# The address in the card, easy to read first: on one line, its size stepping down just enough (14 to
# 12 px), then on two lines broken only after the "@"; only then smaller, to 10 px, with the card's
# sides a little narrower. Longer still, it wraps where it must.
function Set-QacContactFit {
    $S = $script:QS
    $tb = $S.ContactEmail
    $text = "$($S.contactText)"
    $S.ContactCard.Padding = '16,14'
    if (-not $text) { $tb.FontSize = 14; $tb.TextWrapping = 'Wrap'; $tb.Text = ''; return }
    $at = $text.LastIndexOf('@') + 1
    $a = $text.Substring(0, $at); $d = $text.Substring($at)
    # The room inside the card: the sidebar's width less its right edge (1 px), the sidebar's sides,
    # and the card's padding and edges, with 2 px to spare for rounding.
    $col = 248.0
    if ($S.Root) { $cw = $S.Root.ColumnDefinitions[0].Width; if ($cw.IsAbsolute) { $col = $cw.Value } }
    $m = $S.SidebarGrid.Margin; $b = $S.ContactCard.BorderThickness
    foreach ($sizes in @(@(14.0, 13.5, 13.0, 12.5, 12.0), @(11.5, 11.0, 10.5, 10.0))) {
        foreach ($pad in 16, 10) {
            $room = $col - 1 - $m.Left - $m.Right - 2 * $pad - $b.Left - $b.Right - 2
            foreach ($two in $false, $true) {
                foreach ($z in $sizes) {
                    $w = $(if ($two) { [Math]::Max((Measure-QacTextWidth $tb $a $z), (Measure-QacTextWidth $tb $d $z)) } else { Measure-QacTextWidth $tb $text $z })
                    if ($w -gt $room) { continue }
                    $S.ContactCard.Padding = "$pad,14"; $tb.FontSize = $z; $tb.TextWrapping = 'NoWrap'
                    if ($two) { Set-QacAddressLines $tb $a $d } else { $tb.Text = $text }
                    return
                }
            }
        }
    }
    $S.ContactCard.Padding = '10,14'; $tb.FontSize = 10; $tb.TextWrapping = 'Wrap'
    Set-QacAddressLines $tb $a $d
}

# Settings: the two boxes filled with who is set now, no note; Remove only when someone is.
function Update-QacContactBoxes {
    $S = $script:QS
    $c = Read-QacContact $S.paths
    Set-QacContactNote '' '#067647'
    $S.ContactNameBox.Text = $(if ($c) { $c.name } else { '' })
    $S.ContactEmailBox.Text = $(if ($c) { $c.email } else { '' })
    $S.BtnContactRemove.Visibility = $(if ($c) { 'Visible' } else { 'Collapsed' })
}

# The note under the buttons; $Box is the box to change, when there is one: it gets the cursor, and a
# screen reader says the note with it.
function Set-QacContactNote([string]$Text, [string]$Color, $Box = $null) {
    $S = $script:QS
    $S.ContactNote.Text = $Text
    $S.ContactNote.Foreground = Get-Brush $Color
    $S.ContactNote.Visibility = $(if ($Text) { 'Visible' } else { 'Collapsed' })
    foreach ($b in @($S.ContactNameBox, $S.ContactEmailBox)) {
        [Windows.Automation.AutomationProperties]::SetHelpText($b, $(if ($Box -and $b -eq $Box) { $Text } else { '' }))
    }
    if ($Box) { [void]$Box.Focus() }
}

# Settings > Who to ask for help > Save.
function Save-QacContactChoice {
    $S = $script:QS
    switch (Save-QacContact $S.paths $S.ContactNameBox.Text $S.ContactEmailBox.Text) {
        'saved' {
            Update-QacContactCard
            Update-QacContactBoxes
            Set-QacContactNote 'Saved. It now shows in the sidebar.' '#067647'
        }
        'missing' {
            Set-QacContactNote 'Enter both a name and an email address.' '#93370D' $(if (ConvertTo-QacContactName $S.ContactNameBox.Text) { $S.ContactEmailBox } else { $S.ContactNameBox })
        }
        'email' {
            Set-QacContactNote 'That does not look like an email address. It should look like name@example.com.' '#93370D' $S.ContactEmailBox
        }
        default { Set-QacContactNote 'It could not be saved. Please try again.' '#B42318' }
    }
}

# Settings > Who to ask for help > Remove.
function Remove-QacContactChoice {
    $S = $script:QS
    $r = Remove-QacContact $S.paths
    Update-QacContactCard
    Update-QacContactBoxes
    if ($r -eq 'removed') {
        Set-QacContactNote 'Removed. The sidebar no longer shows anyone to ask.' '#067647'
        [void]$S.ContactNameBox.Focus()   # (Remove, which had the focus, is gone)
    } else { Set-QacContactNote 'It could not be removed. Please try again.' '#B42318' }
}

# The sidebar in a smaller window (docs\DESIGN.md "Small screens"). In a short window its list is a
# little tighter, and it scrolls if it still does not fit, so "Need a hand?" and the version line always
# show. In a narrow window (the page less than 960 wide) it becomes a rail of icons, each page's name
# in a tooltip, and "Need a hand?" a small sign with its words in a tooltip.
function Update-QacSidebarFit {
    $S = $script:QS
    if (-not $S -or -not $S.NavList -or -not $S.SidebarGrid) { return }
    $tight = ($S.win.ActualHeight -gt 0 -and $S.win.ActualHeight -lt 690)
    $lw = $(if ($S.Root) { $S.Root.ActualWidth } else { 0 })
    $rail = ($lw -gt 0 -and $lw -lt 960)
    $contact = [bool]"$($S.contactText)"
    $key = "$tight/$rail/$contact"
    if ($S.sidebarKey -eq $key) { return }
    $S.sidebarKey = $key
    if ($S.Root) { $S.Root.ColumnDefinitions[0].Width = $(if ($rail) { '76' } else { '248' }) }
    $side = $(if ($rail) { '12' } else { '16' })
    $S.SidebarGrid.Margin = $(if ($tight) { $side + ',14,' + $side + ',10' } else { $side + ',24,' + $side + ',22' })
    if ($S.BrandText) { $S.BrandText.Visibility = $(if ($rail) { 'Collapsed' } else { 'Visible' }) }
    if ($S.BrandRow) { $S.BrandRow.Margin = $(if ($rail) { '0' } else { '6,0,6,0' }); $S.BrandRow.HorizontalAlignment = $(if ($rail) { 'Center' } else { 'Stretch' }) }
    $S.ContactCard.Margin = $(if ($tight) { '0,0,0,10' } else { '0,0,0,16' })
    $S.ContactCard.Visibility = $(if ($contact -and -not $rail) { 'Visible' } else { 'Collapsed' })
    $S.ContactMini.Visibility = $(if ($contact -and $rail) { 'Visible' } else { 'Collapsed' })
    # Clear space between the name and the first page, so the list does not crowd the title.
    $S.NavList.Margin = $(if ($tight) { '0,30,0,0' } else { '0,46,0,0' })
    $S.NavTraining.Margin = $(if ($tight) { '14,10,0,2' } else { '14,22,0,6' })
    $S.NavTraining.Visibility = $(if ($rail) { 'Collapsed' } else { 'Visible' })
    foreach ($c in @($S.NavList.Children)) {
        if ($c -isnot [Windows.Controls.RadioButton]) { continue }
        $c.MinHeight = $(if ($tight) { 36 } else { 44 }); $c.Margin = $(if ($tight) { '0,0,0,2' } else { '0,0,0,4' })
        if ($rail) { $c.Width = 48; $c.HorizontalAlignment = 'Center'; $c.ToolTip = "$($c.Content)" }
        else { $c.Width = [double]::NaN; $c.HorizontalAlignment = 'Stretch'; $c.ClearValue([Windows.FrameworkElement]::ToolTipProperty) }
    }
    # Without the TRAINING label, a gap above the training pages.
    if ($rail) { $S.NavLessons.Margin = $(if ($tight) { '0,10,0,2' } else { '0,18,0,4' }) }
    if ($S.RailVersion) {
        $S.RailVersion.Text = $(if ($rail) { $script:QacVersion } else { 'Version ' + $script:QacVersion })
        $S.RailVersion.HorizontalAlignment = $(if ($rail) { 'Center' } else { 'Left' })
        $S.RailVersion.Margin = $(if ($rail) { '0' } else { '6,0,6,0' })
    }
    if ($contact -and -not $rail) { Set-QacContactFit }
}

# How often decides which day box shows: a day of the month, a day of the week, or none (every day).
function Get-QacReminderEvery {
    $i = $script:QS.EveryBox.SelectedIndex
    if ($i -lt 0 -or $i -gt 2) { return 'month' }
    return @('day', 'week', 'month')[$i]
}
function Update-QacReminderRow {
    $S = $script:QS
    $every = Get-QacReminderEvery
    $S.DayBox.Visibility = $(if ($every -eq 'month') { 'Visible' } else { 'Collapsed' })
    $S.WeekdayBox.Visibility = $(if ($every -eq 'week') { 'Visible' } else { 'Collapsed' })
    $S.DayOnText.Visibility = $(if ($every -eq 'day') { 'Collapsed' } else { 'Visible' })
    $S.DayOnText.Text = $(if ($every -eq 'week') { 'on' } else { 'on day' })
}

# A new reminder day is saved a moment after the last change: going through the days with the arrow
# keys does not change Windows' scheduled task at every step (which can take a second or two).
function Request-QacReminderSave {
    $S = $script:QS
    if ($S.quiet) { return }
    $S.dayTimer.Stop()
    $S.dayTimer.Start()
    $S.ReminderNote.Text = 'Saving...'
    $S.ReminderNote.Foreground = Get-Brush '#667085'
    $S.ReminderNote.Visibility = 'Visible'
}

function Save-QacReminderChoice {
    $S = $script:QS
    if ($S.dayTimer) { $S.dayTimer.Stop() }
    if ($S.quiet) { return }
    $on = ($S.ReminderBox.IsChecked -eq $true)
    $every = Get-QacReminderEvery
    $day = 1
    if ($S.DayBox.SelectedItem) { $day = [int]$S.DayBox.SelectedItem }
    $wd = [Math]::Min(7, [Math]::Max(1, $S.WeekdayBox.SelectedIndex + 1))
    $S.DayRow.IsEnabled = $on
    $S.DayRow.Opacity = $(if ($on) { 1.0 } else { 0.5 })
    # The choice is saved first: the reminder notice reads settings.json and stays quiet when the
    # reminder is off, so the choice counts even if Windows will not change its scheduled task.
    $saved = $true
    try { $S.settings = Write-QacSettings $S.paths ([ordered]@{ reminder = $on; reminderEvery = $every; reminderDay = $day; reminderWeekday = $wd }) } catch { $saved = $false; $why = $_.Exception.Message }
    if (-not $saved) {
        $S.ReminderNote.Text = 'Your choice could not be saved. Try again, or restart the computer first. (' + ($why -replace '\s+', ' ').Trim() + ')'
        $S.ReminderNote.Foreground = Get-Brush '#B42318'
    } else {
        $r = Set-QacReminder $S.paths $on $day $every $wd
        $wdName = @('Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday')[$wd - 1]
        if (-not $on) { $S.ReminderNote.Text = 'Saved. The reminder is off.' }
        elseif ($every -eq 'day') { $S.ReminderNote.Text = 'Saved. Every day at 10:00 AM, you will be reminded if your computer has not been checked that day.' }
        elseif ($every -eq 'week') { $S.ReminderNote.Text = 'Saved. Every ' + $wdName + ' at 10:00 AM, you will be reminded if your last check is 6 days old or more.' }
        else { $S.ReminderNote.Text = 'Saved. On day ' + $day + ' of each month, you will be reminded if your last check is 25 days old or more.' }
        $S.ReminderNote.Foreground = Get-Brush '#067647'
        if (-not $r.ok) {
            $S.ReminderNote.Text = 'Saved, but Windows would not change the scheduled reminder. Close the app, open it again and choose Yes when Windows asks. (' + ($r.error -replace '\s+', ' ').Trim() + ')'
            $S.ReminderNote.Foreground = Get-Brush '#93370D'
        }
    }
    $S.ReminderNote.Visibility = 'Visible'
}

# Settings > Save report: the report of the latest check.
function Invoke-QacSaveLatest {
    $S = $script:QS
    $S.SaveNote.Visibility = 'Collapsed'
    if (-not $S.model) {
        $S.SaveNote.Text = 'There is no report yet. Check your computer first.'
        $S.SaveNote.Foreground = Get-Brush '#93370D'
        $S.SaveNote.Visibility = 'Visible'
        return
    }
    [void](Save-QacReportFile $S.model)
}

# -------------------------------------------------------------------- window --

# The main screen's work area, in the window's units. With per-monitor DPI, WPF gives it at the scale
# Windows started with: when the screen's scale has changed since, it is turned into the screen's
# own, or the window would be made bigger than the screen.
function Get-QacWorkArea {
    $wa = [Windows.SystemParameters]::WorkArea
    $k = 1.0
    try {
        $sys = [double][QacApp.Taskbar]::GetDpiForSystem()
        $x = [uint32]0; $y = [uint32]0
        $mon = [QacApp.Taskbar]::MonitorFromWindow([IntPtr]::Zero, 1)
        if ([QacApp.Taskbar]::GetDpiForMonitor($mon, 0, [ref]$x, [ref]$y) -eq 0 -and $sys -gt 0 -and $x -gt 0) { $k = $sys / $x }
    } catch {}
    return New-Object Windows.Size(($wa.Width * $k), ($wa.Height * $k))
}

function Initialize-QacWindow {
    $win = [Windows.Markup.XamlReader]::Parse($script:QacXaml)
    $paths = $script:Paths
    $S = @{ win = $win; paths = $paths; page = 'home'; thenUpdate = $false; thenUpdateNav = ''; nextUpdates = $false; checking = $false; updateBusy = $false; updatesStarted = $false; wantUpdates = $false
            data = $null; model = $null; detailModel = $null; frac = 0.0; closing = $false; exit = $false; navQuiet = $false; quiet = $false
            frame = $null; child = $null; dialogYes = $null; dialogMode = ''; autoOk = $false; autoClose = $false; previewHold = $false
            settings = (Read-QacSettings $paths) }
    $script:QS = $S
    foreach ($n in @('NavHome', 'NavOverview', 'NavUpdates', 'NavHistory', 'NavPasswords', 'NavLessons', 'NavAi', 'NavSettings', 'NavList', 'NavTraining', 'SidebarGrid', 'PasswordScreen', 'PwPanel', 'AiScreen', 'AiPanel', 'LessonsScreen', 'LessonsPanel', 'ContactCard', 'ContactName', 'ContactEmail', 'ContactMini', 'BrandRow', 'BrandText', 'NavScroll', 'AboutLine', 'Root', 'RailVersion', 'PageArea', 'ReportScroll', 'ReportPanel',
            'CheckScreen', 'BigIcon', 'ChkTitle', 'ChkSub', 'BarPanel', 'OverallBox', 'OverallFill', 'OverallText', 'ListCard', 'ListRows', 'BtnStop', 'BtnRetry',
            'UpdatesBorder', 'UpdatesHost', 'SettingsScreen', 'ReminderBox', 'DayRow', 'EveryBox', 'DayOnText', 'DayBox', 'WeekdayBox', 'ReminderNote', 'BtnSave', 'SaveNote', 'AboutName', 'AboutFolder', 'BtnAbout', 'AboutOverlay', 'AboutVersion', 'BtnAboutClose',
            'ContactNameBox', 'ContactEmailBox', 'BtnContactSave', 'BtnContactRemove', 'ContactNote',
            'Overlay', 'DlgTitle', 'DlgText', 'DlgNo', 'DlgYes', 'BtnBackReport', 'UpdatesLock')) {
        $S[$n] = $win.FindName($n)
    }
    $icon = Get-QacFrame $paths.Icon 32
    if ($icon) { try { $win.Icon = $icon } catch {} }
    # The sidebar logo: the icon's 128 px picture, drawn smaller (sharp at any display scaling).
    $logo = Get-QacFrame $paths.Icon 128
    if ($logo) { try { $win.FindName('BrandLogo').Source = $logo; $win.FindName('AboutLogo').Source = $logo } catch {} }
    $S.RailVersion.Text = 'Version ' + $script:QacVersion
    Update-QacContactCard
    $win.Add_SourceInitialized({ Set-QacTitleBar $script:QS.win })
    $win.Add_SizeChanged({ Update-QacSidebarFit })
    # The page's width (its own units: on a short screen it is drawn a touch smaller) decides the rail.
    $S.Root.Add_SizeChanged({ Update-QacSidebarFit })
    # The check page keeps the part being checked in view, but never fights the person's scrolling.
    $S.checkFollow = New-QacFollow $S.CheckScreen
    # With the keyboard, the "Need a hand?" sign's words show while it has the focus.
    $S.ContactMini.Add_GotKeyboardFocus({ param($s, $e) if ($s.ToolTip -is [Windows.Controls.ToolTip]) { $s.ToolTip.IsOpen = $true } })
    $S.ContactMini.Add_LostKeyboardFocus({ param($s, $e) if ($s.ToolTip -is [Windows.Controls.ToolTip]) { $s.ToolTip.IsOpen = $false } })
    Set-QacWrapRow $S.AboutLine
    $S.AboutName.Text = $script:QacAppName + ', version ' + $script:QacVersion
    $S.AboutFolder.Text = 'Saved checks: ' + $paths.DataDir
    foreach ($d in 1..28) { [void]$S.DayBox.Items.Add($d) }
    foreach ($e in 'Every day', 'Every week', 'Every month') { [void]$S.EveryBox.Items.Add($e) }
    foreach ($w in 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday') { [void]$S.WeekdayBox.Items.Add($w) }
    $wa = Get-QacWorkArea
    $maxW = $wa.Width - 24; $maxH = $wa.Height - 24
    if ($env:QAC_PREVIEW_SIZE -match '^(\d+)x(\d+)$') { $maxW = [double]$Matches[1]; $maxH = [double]$Matches[2] }
    $win.MinWidth = [Math]::Min($win.MinWidth, $maxW); $win.MinHeight = [Math]::Min($win.MinHeight, $maxH)
    $win.Width = [Math]::Min($win.Width, $maxW); $win.Height = [Math]::Min($win.Height, $maxH)
    if ($env:QAC_PREVIEW_SIZE) { $win.Width = $maxW; $win.Height = $maxH }
    # A short screen (a laptop at 1280 x 720 after Windows' scaling, or 1366 x 768): everything a
    # touch smaller, so more fits. The pages are laid out for about 760 high; never below 88%.
    $fit = [Math]::Max(0.88, [Math]::Min(1.0, $maxH / 760))
    if ($fit -lt 0.995) { $win.FindName('Root').LayoutTransform = New-Object Windows.Media.ScaleTransform($fit, $fit) }

    $S.NavHome.Add_Checked({ Invoke-QacNavChecked 'home' })
    $S.NavOverview.Add_Checked({ Invoke-QacNavChecked 'overview' })
    $S.NavUpdates.Add_Checked({ Invoke-QacNavChecked 'updates' })
    $S.NavHistory.Add_Checked({ Invoke-QacNavChecked 'history' })
    $S.NavPasswords.Add_Checked({ Invoke-QacNavChecked 'passwords' })
    $S.NavLessons.Add_Checked({ Invoke-QacNavChecked 'lessons' })
    $S.NavAi.Add_Checked({ Invoke-QacNavChecked 'ai' })
    $S.NavSettings.Add_Checked({ Invoke-QacNavChecked 'settings' })
    $S.NavHome.Add_Click({ Invoke-QacNavClick 'home' })
    $S.NavOverview.Add_Click({ Invoke-QacNavClick 'overview' })
    $S.NavUpdates.Add_Click({ Invoke-QacNavClick 'updates' })
    $S.NavHistory.Add_Click({ Invoke-QacNavClick 'history' })
    $S.NavPasswords.Add_Click({ Invoke-QacNavClick 'passwords' })
    $S.NavLessons.Add_Click({ Invoke-QacNavClick 'lessons' })
    $S.NavAi.Add_Click({ Invoke-QacNavClick 'ai' })
    $S.NavSettings.Add_Click({ Invoke-QacNavClick 'settings' })
    $S.BtnStop.Add_Click({ Show-QacDialog 'Stop the check?' 'Nothing has been saved yet. You can check again later.' 'Stop the check' 'Keep going' { Stop-QacCheck } 'stop' })
    $S.BtnRetry.Add_Click({ Start-QacCheck $false })
    $S.BtnBackReport.Add_Click({ $script:QS.errorUnseen = $false; Show-Page 'overview' })
    $S.ReminderBox.Add_Click({ Save-QacReminderChoice })
    $dayTimer = New-Object Windows.Threading.DispatcherTimer
    $dayTimer.Interval = [TimeSpan]::FromMilliseconds(700)
    $dayTimer.Add_Tick({ Save-QacReminderChoice })
    $S.dayTimer = $dayTimer
    $S.DayBox.Add_SelectionChanged({ Request-QacReminderSave })
    $S.WeekdayBox.Add_SelectionChanged({ Request-QacReminderSave })
    $S.EveryBox.Add_SelectionChanged({ if (-not $script:QS.quiet) { Update-QacReminderRow }; Request-QacReminderSave })
    $S.BtnSave.Add_Click({ Invoke-QacSaveLatest })
    $S.BtnContactSave.Add_Click({ Save-QacContactChoice })
    $S.BtnContactRemove.Add_Click({ Remove-QacContactChoice })
    # Enter in either box saves.
    foreach ($tb in @($S.ContactNameBox, $S.ContactEmailBox)) {
        $tb.Add_KeyDown({ param($s, $e) if ($e.Key -eq 'Return') { $e.Handled = $true; Save-QacContactChoice } })
    }
    $S.BtnAbout.Add_Click({ Show-QacAbout })
    $S.BtnAboutClose.Add_Click({ Close-QacAbout })
    $win.Add_PreviewKeyDown({ param($s, $e) if ($e.Key -eq 'Escape' -and $script:QS.AboutOverlay.Visibility -eq 'Visible' -and $script:QS.Overlay.Visibility -ne 'Visible') { $e.Handled = $true; Close-QacAbout } })
    $S.DlgYes.Add_Click({ Close-QacDialog $true })
    $S.DlgNo.Add_Click({ $script:QS.dialogMode = ''; Close-QacDialog $false })
    $S.OverallBox.Add_SizeChanged({ Set-Bar $script:QS.frac $true })
    Register-QacPressFeedback
    $timer = New-Object Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(150)
    $timer.Add_Tick({ Watch-QacCheck })
    $S.timer = $timer

    $win.Add_Closing({
        param($sender, $e)
        $S = $script:QS
        if ($S.closing) { return }
        if ($S.updateBusy) {
            $e.Cancel = $true
            Show-QacDialog 'Updates are still running' 'Closing now could leave an update half done. Wait for the updates to finish, then close this window.' 'OK' ''
            return
        }
        if ($S.checking) {
            $e.Cancel = $true
            # Already asking this; any other question is replaced by it.
            if ($S.Overlay.Visibility -eq 'Visible' -and $S.dialogMode -eq 'stopclose') { return }
            Show-QacDialog 'Stop the check and close?' 'Nothing has been saved yet. You can check again later.' 'Stop and close' 'Keep going' { $script:QS.closing = $true; Stop-QacCheck; $script:QS.win.Close() } 'stopclose'
        }
    })
    $win.Add_Closed({
        $S = $script:QS
        try { Clear-QacPasswordPage $true } catch {}
        try { Stop-QacLessonMotion } catch {}
        # A reminder day picked just before closing is still saved.
        try { if ($S.dayTimer.IsEnabled) { Save-QacReminderChoice } } catch {}
        $S.exit = $true
        try { $S.timer.Stop() } catch {}
        try { $S.frame.Continue = $false } catch {}
    })
}

# For pictures of each page (-Preview): where the web page goes, the plain note is drawn.
function Set-QacPreview([string]$Screen) {
    $S = $script:QS
    $S.previewHold = $true
    # A picture taller than the screen: no scroll bars, so the page is as wide as it will be drawn.
    if ($env:QAC_PREVIEW_SIZE -match '^(\d+)x(\d+)$' -and [double]$Matches[2] -gt ((Get-QacWorkArea).Height - 24)) {
        foreach ($sv in @($S.ReportScroll, $S.CheckScreen, $S.PasswordScreen, $S.AiScreen, $S.LessonsScreen, $S.SettingsScreen)) { $sv.VerticalScrollBarVisibility = 'Hidden' }
    }
    # Pat's laptop: two sample checks and an update run, through the same model code as the real data.
    $S.data = @{ checks = @(Get-QacSampleChecks); updates = @(@{ startedAt = (Get-Date).AddDays(-30).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ'); finishedAt = (Get-Date).AddDays(-30).AddMinutes(20).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ') }) }
    # QAC_PREVIEW_REAL=1: the real report model, from the saved checks when there are any, else from the samples.
    if ($script:Q.PreviewReal -and @(Get-QacChecks $S.paths).Count -gt 0) { Update-QacData }
    else { $S.model = Get-QacModelFor $S.data.checks $S.data.updates }
    if ($Screen -eq 'overview-first' -or $Screen -eq 'home-first') { $S.model = $null }
    if ($Screen -eq 'overview-failed') { $S.model = $null; $S.reportFailed = $true }
    switch ($Screen) {
        'checking' {
            Show-Page 'checking'
            $S.checking = $true
            Set-BigIcon $S.BigIcon 'running'
            $S.ChkTitle.Text = 'Checking your computer'
            $S.ChkSub.Text = 'This usually takes a few minutes. Nothing on your computer is changed, and you can keep using it.'
            $S.groupState = @(); foreach ($g in $script:ScanGroups) { $S.groupState += @{ state = 'pending'; detail = '' } }
            $S.groupIndex = -1
            $S.child = @{ steps = 0; total = 26; started = (Get-Date).AddSeconds(-74); file = '' }
            foreach ($n in @('Computer', 'Windows version', 'Activation', 'Storage', 'Battery', 'Update history', 'Update settings', 'Waiting updates')) { Set-ScanStep $n }
            Update-ScanText
        }
        'checking-error' { Show-ErrorScreen 'The check stopped before it finished' 'It stopped while: Asking Windows Update for waiting updates. Try again. If it keeps happening, restart the computer first.' }
        { $_ -like 'updates-*' } { }
        'updates' { Show-Page 'updates'; Show-UpdatesNote 'Looking for updates' 'Checking your programs, Windows and drivers. This takes a minute or so.' }
        'settings' { Show-Page 'settings'; Update-SettingsPage
            # (Further down the page: QAC_PREVIEW_SCROLL, pixels.)
            if ("$env:QAC_PREVIEW_SCROLL" -match '^\d+$') { [void]$S.win.Dispatcher.BeginInvoke([Action]{ $script:QS.SettingsScreen.ScrollToVerticalOffset([double]$env:QAC_PREVIEW_SCROLL) }, [Windows.Threading.DispatcherPriority]::Loaded) } }
        'overview-failed' { Show-Page 'overview'; Show-QacFailedPage $S.ReportPanel }
        'overview-next' { Show-Page 'overview'; Show-QacOverviewPage $S.ReportPanel $S.model $true }
        { $_ -eq 'home' -or $_ -eq 'home-first' } { Show-Page 'home'; Show-QacHomePage $S.ReportPanel $S.model }
        'history' { Show-Page 'history'; Show-QacHistoryPage $S.ReportPanel $S.model }
        'history-detail' { Show-Page 'history'; Show-QacCheckDetail $S.ReportPanel $S.model }
        'passwords' { Show-Page 'passwords'; Show-QacPasswordPage $S.PwPanel; Set-QacPasswordText 'Fluffy2015' $true $true }
        'passwords-strong' { Show-Page 'passwords'; Show-QacPasswordPage $S.PwPanel; Set-QacPasswordText 'maple-rocket-whisper-canyon' $true $true
            # (Further down the page, for a look at the examples and habits: QAC_PREVIEW_SCROLL, pixels.)
            if ("$env:QAC_PREVIEW_SCROLL" -match '^\d+$') { [void]$S.win.Dispatcher.BeginInvoke([Action]{ $script:QS.PasswordScreen.ScrollToVerticalOffset([double]$env:QAC_PREVIEW_SCROLL) }, [Windows.Threading.DispatcherPriority]::Loaded) } }
        'passwords-empty' { Show-Page 'passwords'; Show-QacPasswordPage $S.PwPanel; Set-QacPwExampleLevelsNow }
        'ai' { Show-Page 'ai'; Show-QacAiPage $S.AiPanel
            # (Further down the page: QAC_PREVIEW_SCROLL, pixels.)
            if ("$env:QAC_PREVIEW_SCROLL" -match '^\d+$') { [void]$S.win.Dispatcher.BeginInvoke([Action]{ $script:QS.AiScreen.ScrollToVerticalOffset([double]$env:QAC_PREVIEW_SCROLL) }, [Windows.Threading.DispatcherPriority]::Loaded) } }
        'lessons' { Show-Page 'lessons'; Show-QacLessonsPage $S.LessonsPanel
            # (Further down the page: QAC_PREVIEW_SCROLL, pixels.)
            if ("$env:QAC_PREVIEW_SCROLL" -match '^\d+$') { [void]$S.win.Dispatcher.BeginInvoke([Action]{ $script:QS.LessonsScreen.ScrollToVerticalOffset([double]$env:QAC_PREVIEW_SCROLL) }, [Windows.Threading.DispatcherPriority]::Loaded) } }
        'lesson' { Show-Page 'lessons'; Show-QacLessonPreview $S.LessonsPanel "$env:QAC_PREVIEW_LESSON"
            if ("$env:QAC_PREVIEW_SCROLL" -match '^\d+$') { [void]$S.win.Dispatcher.BeginInvoke([Action]{ $script:QS.LessonsScreen.ScrollToVerticalOffset([double]$env:QAC_PREVIEW_SCROLL) }, [Windows.Threading.DispatcherPriority]::Loaded) } }
        'about' { Show-Page 'settings'; Update-SettingsPage; Show-QacAbout }
        'dialog' { Show-Page 'overview'; Show-QacOverviewPage $S.ReportPanel $S.model; Show-QacDialog 'Stop the check?' 'Nothing has been saved yet. You can check again later.' 'Stop the check' 'Keep going' $null 'stop' }
        default { Show-Page 'overview'; Show-QacOverviewPage $S.ReportPanel $S.model }
    }
    $win = $S.win
    $win.WindowStartupLocation = 'Manual'
    $win.Left = -20000
    $win.Top = -20000
    $win.ShowInTaskbar = $false
    if ($Screen -like 'updates-*') {
        # The real update window, built inside this one; the picture is taken after a wait (live),
        # or once the sample programs are in and the screen asked for is shown.
        $S.previewHold = $false
        $S.previewUpd = $Screen.Substring(8)
        $S.win.Add_ContentRendered({
            $S = $script:QS
            if ($S.liveStarted) { return }
            $S.liveStarted = $true
            Show-Page 'updates'
            $t = New-Object Windows.Threading.DispatcherTimer
            if ($S.previewUpd -eq 'live') {
                $t.Interval = [TimeSpan]::FromSeconds([int]$(if ($env:QAC_PREVIEW_WAIT) { $env:QAC_PREVIEW_WAIT } else { 25 }))
                $t.Add_Tick({ $this.Stop(); Save-QacPicture })
            } else {
                $t.Interval = [TimeSpan]::FromMilliseconds(400)
                $t.Tag = @{ n = 0; shown = $false }
                $t.Add_Tick({
                    $g = $this.Tag; $g.n++
                    if ($g.shown) { $this.Stop(); Save-QacPicture; return }
                    if ($script:UW -and @($script:UW.rows).Count -gt 0 -and $script:UW.win.IsLoaded) { Set-PreviewState $script:QS.previewUpd; $g.shown = $true }
                    elseif ($g.n -gt 150) { $this.Stop(); Save-QacPicture }
                })
            }
            $t.Start()
            $S.liveTimer = $t
        })
        return
    }
    $win.Add_ContentRendered({ Save-QacPictureSoon })
}

# The picture is taken when the window has drawn; while working on the motion, a moment part-way
# through can be asked for instead (QAC_PREVIEW_AT_MS, with QAC_MOTION=1).
function Save-QacPictureSoon {
    $ms = 0
    if ((Test-QacMotion) -and "$env:QAC_PREVIEW_AT_MS" -match '^\d+$') { $ms = [int]$env:QAC_PREVIEW_AT_MS }
    if ($ms -le 0) { Save-QacPicture; return }
    $t = New-Object Windows.Threading.DispatcherTimer
    $t.Interval = [TimeSpan]::FromMilliseconds($ms)
    $t.Add_Tick({ param($s, $e) $s.Stop(); Save-QacPicture })
    $t.Start()
}

function Save-QacPicture {
    $S = $script:QS
    $S.win.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Background)
    if (-not (Test-QacMotion)) { Set-Bar $S.frac $true }
    $S.win.UpdateLayout()
    $root = $S.win.Content
    # On a short screen the page is drawn a touch smaller (its LayoutTransform): the picture is the
    # window's size, not the page's own.
    $sc = 1.0
    if ($root.LayoutTransform -is [Windows.Media.ScaleTransform]) { $sc = $root.LayoutTransform.ScaleY }
    $w = [int][Math]::Round($root.ActualWidth * $sc); $h = [int][Math]::Round($root.ActualHeight * $sc)
    # A picture taller than the screen (QAC_PREVIEW_SIZE): Windows keeps the window to the screen,
    # so the page is laid out again at the size asked for, just for the picture.
    if ($env:QAC_PREVIEW_SIZE -match '^(\d+)x(\d+)$' -and [int]$Matches[2] -gt $h) {
        $h = [int]$Matches[2]
        $root.Measure((New-Object Windows.Size($w, $h)))
        # (No layout pass after this: the window would put the page back to its own size.)
        $root.Arrange((New-Object Windows.Rect(0, 0, $w, $h)))
    }
    $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap($w, $h, 96, 96, [Windows.Media.PixelFormats]::Pbgra32)
    $bmp.Render($root)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
    $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
    $fs = [IO.File]::Create($script:Q.Preview)
    try { $enc.Save($fs) } finally { $fs.Dispose() }
    $S.closing = $true
    $S.win.Close()
}

# When the app opens: the report from the saved checks (Overview or History is drawn again if it
# is still the page shown), then the check -Auto check asks for.
function Open-QacFirstReport {
    $S = $script:QS
    Update-QacData
    if ($S.page -eq 'home' -or $S.page -eq 'overview' -or $S.page -eq 'history') { Show-Page $S.page }
    if ($script:Q.Auto -eq 'check' -and -not $S.autoStarted) { $S.autoStarted = $true; Start-QacCheck $false }
}

# ---------------------------------------------------------------------- run --

Initialize-QacWindow
if ($script:Q.Preview) {
    Set-QacPreview $script:Q.PreviewScreen
} else {
    # The window shows at once ("Getting your report ready"); the saved checks are read and the
    # report made as soon as it has drawn.
    Show-QacLoadingPage $script:QS.ReportPanel
    if ($script:Q.Auto -eq 'check') { $script:QS.autoClose = $true }
    $script:QS.win.Add_ContentRendered({
        if ($script:QS.loadStarted) { return }
        $script:QS.loadStarted = $true
        [void]$script:QS.win.Dispatcher.BeginInvoke([Action]{ Open-QacFirstReport }, [Windows.Threading.DispatcherPriority]::Background)
    })
}
$script:QS.win.Show()

# The window runs in this loop, so the update script can be dot-sourced right here, at the
# top level of the file, when the Updates page is opened.
while (-not $script:QS.exit) {
    $script:QS.frame = New-Object Windows.Threading.DispatcherFrame
    [Windows.Threading.Dispatcher]::PushFrame($script:QS.frame)
    if ($script:QS.wantUpdates -and -not $script:QS.exit) {
        $script:QS.wantUpdates = $false
        try {
            # Tests only (never an installed copy): -UpdateDryRun shows the whole Updates page but changes nothing.
            $ua = @{}; if ($script:Q.UpdateDryRun -and -not (Test-QacUnderProgramFiles $script:Paths.Root)) { $ua.DryRun = $true }
            # What the last check found about Windows support and Windows 11, so the Updates page says the same as the report.
            $ua.WindowsSupport = Get-QacWindowsSupport $script:QS.model
            $ua.Windows11 = Get-QacWindows11 $script:QS.model
            # Pictures of the update screens (never an installed copy: it takes no -Preview): sample programs, a dry run.
            $fx = "$env:QAC_PREVIEW_UPDATES"
            if ($script:Q.Preview -and $script:QS.previewUpd -and $script:QS.previewUpd -ne 'live' -and $fx -and [IO.Directory]::Exists($fx)) {
                $ua.DryRun = $true; $ua.AppsFile = [IO.Path]::Combine($fx, 'apps.json'); $ua.AppUpdatesFile = [IO.Path]::Combine($fx, 'winget.txt')
                $ua.ComputerName = "Pat's laptop"; $ua.PretendWindows10 = $true; $ua.PretendCpu = 'Intel(R) Core(TM) i7-7700HQ CPU @ 2.80GHz'
            }
            . ([IO.Path]::Combine($script:Paths.CoreDir, 'collect\Update-Windows.ps1')) @ua -EmbedIn $script:QS.UpdatesHost -OwnerWindow $script:QS.win -DataDir $script:Paths.DataDir -AppRoot $script:Paths.Root -OnFinished $script:QacOnDone -OnBusy $script:QacOnBusy
        } catch { Show-UpdatesFailed $_.Exception.Message }
        Set-QacTaskbarId
    }
}
if ($script:Q.Auto -eq 'check') { if ($script:QS.autoOk) { exit 0 } else { exit 1 } }
exit 0
