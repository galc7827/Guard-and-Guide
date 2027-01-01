# Guard & Guide (Windows): the one window, in the QAC look (docs\DESIGN.md "The
# QAC look"). "Guard and Guide.exe" starts this (as administrator, with no console window).
# A light grey sidebar on the left (Home, Last report, Updates, History, Settings, the training pages, and
# "Need a hand?" when someone to ask was added) and the page on the right:
#   Home, Last report and History: native WPF pages (QacPages.ps1) drawn from the report model.
#   Checking: this window; runs collect\Assess-Windows.ps1 in a hidden PowerShell and shows each step.
#   Updates: the update screens (collect\Update-Windows.ps1 -EmbedIn), inside this window.
#   Password strength: how strong a password is and how to make great ones (nothing typed is kept).
#   Scam safety: short lessons with drawn pictures of scams and red flags that appear one by one
#       (apps\shared\LESSONS.md). Progress is kept in lessons-progress.json, on this computer only.
#   Learn about AI: the Government of Canada's free AI course, how to check it is the government's,
#       and buttons that open it in the person's own browser (apps\shared\AI.md).
#   The report's buttons (block websites' notifications, remove extensions, turn protection on): QacFix.ps1.
#   Settings: reminder (every day, week or month), Save report, who to ask for help (the "Need a hand?" card),
#       privacy, how to uninstall, and a small About.
# Things move a little (pages come in, the score ring sweeps, ticks pop): see "motion" in
# collect\WindowParts.ps1. Off when Windows' animations are off, and in pictures.
# See docs\DESIGN.md. Nothing leaves the computer (Learn about AI only opens its four web pages).
#
# Development and tests:
#   -Preview <png> -PreviewScreen home|home-first|overview|overview-next|overview-first|overview-failed|checking|checking-error|updates|history|history-detail|history-run|passwords|passwords-strong|passwords-empty|ai|lessons|lesson|settings|about|score|dialog|fix-websites|fix-extensions|fix-extensions-2|fix-protection|fix-busy|fix-cards
#       saves a picture of one page (with a made-up laptop as the data) and stops.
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

# Only Windows' own modules: this runs as administrator, and any program can put a module in the person's
# Documents folder. In this order: PowerShell adds that folder again, for each new runspace and in every
# PowerShell started from here, when the list is the one Windows starts with.
$env:PSModulePath = $PSHOME + '\Modules;' + [Environment]::GetFolderPath('ProgramFiles') + '\WindowsPowerShell\Modules'
# Dates and numbers are written the same way on every computer. With some regional formats (a Thai or
# Persian calendar, 10.30 for a time, 9,75) a saved check could not be read back, or got a wrong score.
[Threading.Thread]::CurrentThread.CurrentCulture = [Globalization.CultureInfo]::InvariantCulture
[Globalization.CultureInfo]::DefaultThreadCurrentCulture = [Globalization.CultureInfo]::InvariantCulture

# The app's Windows calls: its taskbar id, its title bar colour, per-monitor DPI and the scales, and what
# makes Windows ask before it shuts down while updates run (Set-QacUpdatesRunning).
$script:QacNative = '[DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string id);' +
    ' [DllImport("shell32.dll")] public static extern int SHGetKnownFolderPath(ref Guid id, uint flags, IntPtr token, [MarshalAs(UnmanagedType.LPWStr)] out string path);' +
    ' [DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int value, int size);' +
    ' [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr value);' +
    ' [DllImport("user32.dll")] public static extern uint GetDpiForSystem();' +
    ' [DllImport("user32.dll")] public static extern IntPtr MonitorFromWindow(IntPtr hwnd, uint flags);' +
    ' [DllImport("shcore.dll")] public static extern int GetDpiForMonitor(IntPtr monitor, int type, out uint x, out uint y);' +
    ' [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern bool ShutdownBlockReasonCreate(IntPtr hwnd, string reason);' +
    ' [DllImport("user32.dll")] public static extern bool ShutdownBlockReasonDestroy(IntPtr hwnd);' +
    # (The report's buttons, QacFix.ps1: whether a browser is open, and its window in front.)
    ' [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindowExW(IntPtr parent, IntPtr after, string cls, string title);' +
    ' [DllImport("user32.dll")] public static extern int GetWindowThreadProcessId(IntPtr hwnd, out int pid);' +
    ' [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hwnd);' +
    ' public static bool Updating;' +
    # (0x11: Windows asks whether it may shut down or restart. 0 says no.)
    ' public static IntPtr Hook(IntPtr hwnd, int msg, IntPtr w, IntPtr l, ref bool handled) { if (msg == 0x11 && Updating) { handled = true; } return IntPtr.Zero; }'
# Sharp text on every screen: the window is drawn at the scale of the screen it is on (per-monitor
# DPI), not stretched by Windows into a blurry picture when that screen's scale differs from the one
# Windows started with (the Scale setting changed, or a second screen). Set before WPF loads, with
# WPF told to follow the screen. Without the call (Windows 10 before 1703) WPF keeps its usual scale.
try {
    Add-Type -Namespace QacApp -Name Taskbar -ErrorAction Stop -MemberDefinition $script:QacNative
    [AppContext]::SetSwitch('Switch.System.Windows.DoNotScaleForDpiChanges', $false)
    [void][QacApp.Taskbar]::SetProcessDpiAwarenessContext([IntPtr]::new(-4))
} catch {}
# A screen reader hears what the window says by itself (Invoke-QacSay), and is not given what is hidden (another
# page, a closed part of the report), only with WPF's newer accessibility features. All three sets are off in a
# PowerShell program unless asked for before WPF loads.
try { foreach ($n in '', '.2', '.3') { [AppContext]::SetSwitch('Switch.UseLegacyAccessibilityFeatures' + $n, $false) } } catch {}
# This file's own settings are kept in $script:Q before the update script is dot-sourced (at the
# bottom, in this scope): it has parameters with the same names as some of ours.
# A part that is missing or damaged, or a PC that does not let the app run: it ends here, and the program that
# started it says so ("Guard & Guide closed unexpectedly").
try {
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -AssemblyName System.Drawing
    . ([IO.Path]::Combine($PSScriptRoot, 'QacCommon.ps1'))
    # A copy installed in Program Files (it runs as administrator) takes no test switch and no QAC_ override.
    $script:QacInstalled = Test-QacUnderProgramFiles ([IO.Path]::GetFullPath([IO.Path]::Combine($PSScriptRoot, '..\..')))
    if ($script:QacInstalled) { $Preview = ''; $Auto = ''; $UpdateDryRun = [switch]$false }
    $script:Q = @{ Preview = $Preview; PreviewScreen = $PreviewScreen; Auto = $Auto; UpdateDryRun = [bool]$UpdateDryRun; PreviewReal = (-not $script:QacInstalled -and $env:QAC_PREVIEW_REAL -eq '1') }
    . ([IO.Path]::Combine($PSScriptRoot, 'QacWindow.xaml.ps1'))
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
    . ([IO.Path]::Combine($PSScriptRoot, 'QacReportPdf.ps1'))
    . ([IO.Path]::Combine($script:Paths.CoreDir, 'collect\FixParts.ps1'))
    . ([IO.Path]::Combine($PSScriptRoot, 'QacFix.ps1'))
    . ([IO.Path]::Combine($PSScriptRoot, 'QacPasswordPage.ps1'))
    . ([IO.Path]::Combine($PSScriptRoot, 'QacAiPage.ps1'))
    . ([IO.Path]::Combine($PSScriptRoot, 'QacLessonsPage.ps1'))
} catch { exit 3 }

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

# "1 minute 12 seconds", or '' in the first second.
function Format-QacElapsed([TimeSpan]$T) {
    $s = [int][Math]::Floor($T.TotalSeconds)
    $words = foreach ($p in @(@([Math]::Floor($s / 60), 'minute'), @(($s % 60), 'second'))) { if ($p[0]) { "$($p[0]) $($p[1])" + $(if ($p[0] -ne 1) { 's' }) } }
    return ($words -join ' ')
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
# taken away when it is no longer true (Complete-QacCheck). Closed, the focus goes back where it was.
function Show-QacDialog([string]$Title, [string]$Text, [string]$YesText, [string]$NoText, [scriptblock]$OnYes = $null, [string]$Mode = '') {
    $S = $script:QS
    if ($S.Overlay.Visibility -ne 'Visible') { try { $S.dialogBack = [Windows.Input.Keyboard]::FocusedElement } catch { $S.dialogBack = $null } }
    $S.dialogMode = $Mode
    $S.DlgTitle.Text = $Title
    $S.DlgText.Text = $Text
    $S.DlgText.Visibility = $(if ($Text) { 'Visible' } else { 'Collapsed' })
    $S.GradeScale.Visibility = 'Collapsed'
    $S.DlgItems.Children.Clear(); $S.DlgItems.Visibility = 'Collapsed'
    $S.DlgYes.Visibility = 'Visible'; $S.DlgYes.IsEnabled = $true
    if ($Mode -eq 'score') {
        if (!$S.GradeScale.Children.Count) {
            # Keep one source of truth for the spoken ranges and the visual key.
            foreach ($part in ($script:QacScoreWords[2].TrimEnd('.') -split '\. ')) {
                $letter, $range = $part -split ': '
                $tile = New-Object Windows.Controls.Border
                $tile.Background = Get-Brush '#EFF6F5'; $tile.CornerRadius = 8
                $tile.Padding = '0,8'; $tile.Margin = '3,0'
                $stack = New-Object Windows.Controls.StackPanel
                $grade = New-Text $letter 20 '#115E59' 'SemiBold'
                $grade.HorizontalAlignment = 'Center'
                $points = New-Text ($range -replace ' to ', [string][char]0x2013) 14 '#344054'
                $points.HorizontalAlignment = 'Center'
                [void]$stack.Children.Add($grade)
                [void]$stack.Children.Add($points)
                $tile.Child = $stack
                [Windows.Automation.AutomationProperties]::SetName($tile, $part)
                [void]$S.GradeScale.Children.Add($tile)
            }
        }
        $S.GradeScale.Visibility = 'Visible'
        $Text += "`n`n" + $script:QacScoreWords[2]
    }
    $S.DlgYes.Content = $YesText
    if ($NoText) { $S.DlgNo.Content = $NoText; $S.DlgNo.Visibility = 'Visible' } else { $S.DlgNo.Visibility = 'Collapsed' }
    $S.dialogYes = $OnYes
    $S.Overlay.Visibility = 'Visible'
    if ($S.DlgScroll) { $S.DlgScroll.ScrollToTop() }
    # (A screen reader says the question with the button.)
    [Windows.Automation.AutomationProperties]::SetHelpText($S.DlgYes, $Title + "`n" + $Text)
    [void]$S.DlgYes.Focus()
}

# Settings > About: a small box over the window with the app's name, its version and release date,
# what it does and who made it (a name only: no email, phone or web address). Close or Esc closes it;
# the focus goes back to About.
function Show-QacAbout {
    $S = $script:QS
    $S.AboutVersion.Text = Get-QacVersionLine
    $S.AboutOverlay.Visibility = 'Visible'
    # (It opens at its first line, and a screen reader says its words with the button.)
    $words = $S.AboutVersion.Parent
    $words.Parent.ScrollToTop()
    [Windows.Automation.AutomationProperties]::SetHelpText($S.BtnAboutClose, (@($words.Children | Where-Object { $_ -is [Windows.Controls.TextBlock] } | ForEach-Object { $_.Text }) -join "`n"))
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
    # (While a button of the report is at work, its box stays: QacFix.ps1.)
    if ($S.fixBusy) { return }
    $S.Overlay.Visibility = 'Collapsed'
    $act = $S.dialogYes; $back = $S.dialogBack
    $S.dialogYes = $null; $S.dialogBack = $null
    $S.dialogMode = ''
    if ($back) { [void]$back.Focus() }
    if ($Yes -and $act) { & $act }
}

# A message that ends with the computer's own words for what went wrong, on a line of their own: what
# happened and what to do come first.
function Add-QacDetails([string]$Text, [string]$Why) {
    $w = ($Why -replace '\s+', ' ').Trim()
    if (-not $w) { return $Text }
    if ($w.Length -gt 300) { $w = $w.Substring(0, 300) + '...' }
    return $Text + "`n`nTechnical details: " + $w
}

# For a screen reader only: says what has changed by itself.
function Invoke-QacSay([string]$Text) {
    try { [Windows.Automation.Peers.UIElementAutomationPeer]::CreatePeerForElement($script:QS.win).RaiseNotificationEvent('Other', 'ImportantMostRecent', $Text, 'page') } catch {}
}

# A note under a button on Settings.
function Show-QacNote($Note, [string]$Text, [string]$Color) {
    $Note.Text = $Text
    $Note.Foreground = Get-Brush $Color
    $Note.Visibility = 'Visible'
    Invoke-QacSay $Text
}

# ------------------------------------------------------------------- pages --

function Show-Page([string]$Name) {
    $S = $script:QS
    # Nothing typed on the Passwords page is kept once it is left.
    if ($S.page -eq 'passwords' -and $Name -ne 'passwords') { Clear-QacPasswordPage }
    # A lesson's picture that moves (a voice wave) stops when the page is left.
    if ($S.page -eq 'lessons' -and $Name -ne 'lessons') { Stop-QacLessonMotion }
    # The "Your check is done" card (after Home's Start) is shown on that report only, until it is left.
    if ($Name -ne 'overview' -and ($S.page -eq 'overview' -or $Name -eq 'updates')) { $S.nextUpdates = $false }
    # What a check that has ended has to say is seen here.
    if ($Name -eq 'overview' -or $Name -eq 'checking') { $S.CheckNote.Visibility = 'Collapsed' }
    $S.page = $Name
    $S.historyDetail = $false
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
    if ($S.ReportScroll.Visibility -eq 'Visible') {
        # The report is still being made: the page is drawn when it is ready (Watch-QacReport).
        if ($Name -eq 'history' -and $S.historyWait) { Show-QacLoadingPage $S.ReportPanel 'Getting your past checks ready' 'With many checks, this can take a minute.' }
        elseif ($Name -ne 'history' -and $S.reportWait) { Show-QacLoadingPage $S.ReportPanel }
        elseif ($Name -eq 'home') { Show-QacHomePage $S.ReportPanel $S.model }
        elseif ($(if ($Name -eq 'history') { $S.historyFailed } else { $S.reportFailed })) { Show-QacFailedPage $S.ReportPanel }
        elseif ($Name -eq 'overview') { Show-QacOverviewPage $S.ReportPanel $S.model ([bool]$S.nextUpdates) }
        else { Show-QacHistoryPage $S.ReportPanel $S.model ([bool]$S.data.cut) }
        $S.ReportScroll.ScrollToTop()
    }
    if ($Name -eq 'updates') { Start-QacUpdates }
    if ($Name -eq 'settings') { Update-SettingsPage }
    if ($Name -eq 'passwords') { Show-QacPasswordPage $S.PwPanel; $S.PasswordScreen.ScrollToTop() }
    if ($Name -eq 'ai') { Show-QacAiPage $S.AiPanel; $S.AiScreen.ScrollToTop() }
    if ($Name -eq 'lessons') { Show-QacLessonsPage $S.LessonsPanel; $S.LessonsScreen.ScrollToTop() }
    # The page's name, for a screen reader; and the keyboard goes with the page.
    $to = @{ checking = $S.CheckScreen; updates = $S.UpdatesHost; passwords = $S.PasswordScreen; ai = $S.AiScreen; lessons = $S.LessonsScreen; settings = $S.SettingsScreen }[$Name]
    if (-not $to) { $to = $S.ReportScroll }
    $title = $(if ($Name -eq 'checking') { 'Checking your computer' } else { @($S.NavList.Children | Where-Object { $_.IsChecked }) | Select-Object -First 1 -ExpandProperty Content })
    [Windows.Automation.AutomationProperties]::SetName($to, "$title")
    Set-QacFocus $to
    Show-PageMotion $Name
}

# Gives the keyboard to a page or a button when what had it is gone (a button of the last page, a check
# that has ended): Tab goes on from there, and the arrow keys scroll the page. The sidebar keeps it.
function Set-QacFocus($To) {
    $S = $script:QS
    if ($S.Overlay.Visibility -eq 'Visible') { return }
    $at = [Windows.Input.Keyboard]::FocusedElement
    if ($at -is [Windows.UIElement] -and $at.IsVisible -and ($S.SidebarGrid.IsAncestorOf($at) -or $To.IsAncestorOf($at))) { return }
    # (The update screens cannot take it while they are greyed: then their item in the sidebar.)
    if (-not $To.IsEnabled) { $To = $S.NavUpdates }
    [void]$To.Focus()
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
    # Checking always comes before updating (Start-QacCheckThenUpdate). Pressed again on its own page, a list
    # made in the last hour stays (Start-QacUpdates looks once more when looking failed).
    if ($Name -eq 'updates' -and -not ($S.page -eq 'updates' -and (Test-QacUpdatesFresh))) { Start-QacCheckThenUpdate 'updates'; return }
    if ($Name -eq 'updates') { Start-QacUpdates; return }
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
# check, or for one past check in History, only what is new is worked out again. (Shared with the
# second runspace of Update-QacData.)
$script:QacModelCache = [hashtable]::Synchronized(@{})

# The report model for the checks given (the last one is what the report is about): the real
# Get-QacReportModel (QacEngine.ps1). It throws when the report cannot be made; the callers say so.
function Get-QacModelFor($Checks, $Updates) {
    if (@($Checks).Count -eq 0) { return $null }
    $m = Get-QacReportModel -Checks @($Checks) -Updates @($Updates) -Options @{ Cache = $script:QacModelCache; kept = @(Get-QacKept $script:QS.paths) }
    Hide-QacRestart $m $Updates
    return $m
}

# Reads the saved checks and update runs again and makes the report. A second runspace of this
# program does it, so the window never waits (a hundred checks can take a minute): first the newest
# check, with the one before it for what changed; then all of them, for History. Watch-QacReport
# hands each over when it is ready.
function Update-QacData {
    $S = $script:QS
    $S.reportWait = $true; $S.historyWait = $true
    # One at a time: this is asked again when the one being made is done.
    if ($S.reportJob) { $S.reportAgain = $true; return }
    # Nothing saved yet: nothing to make.
    if (@(Get-QacCheckList $S.paths).Count -eq 0) { Receive-QacReport (New-QacNoReport $false); return }
    try {
        if (-not $S.reportSpace) { $S.reportSpace = [runspacefactory]::CreateRunspace(); $S.reportSpace.Open() }
        $ps = [powershell]::Create()
        $ps.Runspace = $S.reportSpace
        $out = [hashtable]::Synchronized(@{})
        [void]$ps.AddScript($script:QacReportWork).AddArgument($S.paths).AddArgument($script:QacModelCache).AddArgument($out)
        $S.reportJob = @{ ps = $ps; out = $out; async = $ps.BeginInvoke() }
        $S.reportTimer.Start()
    } catch { $S.reportJob = $null; Receive-QacReport (New-QacNoReport $true) }
}

# A report without a check in it: there is none yet, or (Failed) it could not be made.
function New-QacNoReport([bool]$Failed) { return @{ checks = @(); updates = @(); model = $null; failed = $Failed; cut = $false; all = $true } }

# What the second runspace does. Each report it hands over has the checks, the update runs and the
# model; failed: it could not be made; all: every check is in it, or (cut) the newest 100.
$script:QacReportWork = {
    param($Paths, $Cache, $Out)
    if (-not $script:QacMostChecks) {
        . ([IO.Path]::Combine($Paths.AppDir, 'QacCommon.ps1'))
        . ([IO.Path]::Combine($Paths.AppDir, 'QacEngine.ps1'))
    }
    $runs = @(Get-QacUpdateRuns $Paths); $kept = @(Get-QacKept $Paths)
    $saved = @(Get-QacCheckList $Paths).Count
    foreach ($most in 2, $script:QacMostChecks) {
        $r = @{ checks = @(Get-QacChecks $Paths $most); updates = $runs; model = $null; failed = $false; cut = ($saved -gt $most); all = ($most -gt 2 -or $saved -le 2) }
        if ($r.checks.Count) { try { $r.model = Get-QacReportModel -Checks $r.checks -Updates $runs -Options @{ Cache = $Cache; kept = $kept }; Hide-QacRestart $r.model $runs } catch {}; $r.failed = ($null -eq $r.model.score) }
        $Out.report = $r
        if ($r.all) { return }
        # The older checks can wait: the rest of the computer goes first.
        [Threading.Thread]::CurrentThread.Priority = 'BelowNormal'
    }
}

# Every moment while the report is made: hands over what is ready.
function Watch-QacReport {
    $S = $script:QS
    $J = $S.reportJob
    $end = $J.async.IsCompleted
    # (What another check has made old already is left out.)
    if (-not $S.reportAgain) {
        $r = $J.out.report
        if ($r -and ($S.reportWait -or $r.all)) { Receive-QacReport $r }
        elseif ($end) { Receive-QacReport (New-QacNoReport $true) }
    }
    if ($end) {
        $S.reportTimer.Stop()
        try { $J.ps.Dispose() } catch {}
        $S.reportJob = $null
        if ($S.reportAgain) { $S.reportAgain = $false; Update-QacData }
    }
}

# A report that is ready: the page that waits for it is drawn. History waits for all the checks.
function Receive-QacReport($R) {
    $S = $script:QS
    $page = ''
    if ($S.reportWait) {
        $S.reportWait = $false
        $S.model = $R.model; $S.reportFailed = $R.failed
        if (@('home', 'overview', 'updates') -contains $S.page) { $page = $S.page }
    }
    if ($R.all -and $S.historyWait) {
        $S.historyWait = $false
        $S.data = $R; $S.historyFailed = $R.failed
        # (The same report, now with all of History in it.)
        if ($R.model) { $S.model = $R.model }
        if ($S.page -eq 'history' -and -not $S.historyDetail) { $page = 'history' }
    }
    # (Drawn again, a report stays where the person was reading.)
    $at = $S.ReportScroll.VerticalOffset
    if ($page -eq 'updates') { Start-QacUpdates } elseif ($page) { Show-Page $page; $S.ReportScroll.ScrollToVerticalOffset($at) }
    if ($page -eq 'overview' -and $R.model) { Invoke-QacSay ("$($R.model.headline). Score $($R.model.score) out of 100.") }
}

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

# The model for one past check, by its time: that check, with the one before it for what changed.
function Get-QacModelAt([string]$At) {
    $S = $script:QS
    $two = @()
    foreach ($c in $S.data.checks) {
        $two = @($two | Select-Object -Last 1) + $c
        if ("$($c.at)" -eq $At) { try { return (Get-QacModelFor $two $S.data.updates) } catch { return $null } }
    }
    return $null
}

# One past check's report, in place of History's list.
function Open-QacCheck([string]$At) {
    $S = $script:QS
    if ($S.page -ne 'history') { return }
    $m = Get-QacModelAt $At
    if (-not $m) { Show-Page 'history'; return }
    Show-QacCheckDetail $S.ReportPanel $m; $S.detailModel = $m
    Show-QacOpened
}

# What was opened from History is drawn in place of its list: it starts at the top, with the keyboard.
function Show-QacOpened {
    $S = $script:QS
    $S.historyDetail = $true
    $S.ReportScroll.ScrollToTop()
    Set-QacFocus $S.ReportScroll
    Invoke-QacStagger $S.ReportPanel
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
        # (While a check runs, the sidebar's Last report shows the check: this button still opens the report.)
        'report' { if ($S.checking) { Show-Page 'overview' } else { Invoke-QacNav 'overview' } }
        'fix' { Show-QacFix $Arg }
        'score' { Show-QacDialog 'How the score works' ($script:QacScoreWords[0..1] -join "`n`n") 'Close' '' $null 'score' }
        'page' { if (@('lessons', 'passwords', 'ai') -contains $Arg) { Show-Page $Arg } }
        'history' { Show-Page 'history' }
        'openCheck' {
            # Making its report takes a second or two: the page says so first.
            $S.openAt = $Arg
            Show-QacLoadingPage $S.ReportPanel
            $S.ReportScroll.ScrollToTop()
            [void]$S.win.Dispatcher.BeginInvoke([Action]{ Open-QacCheck $script:QS.openAt }, [Windows.Threading.DispatcherPriority]::Background)
        }
        'openRun' {
            $entry = @($S.model.history | Where-Object { $_ -and "$($_.kind)" -ne 'check' -and "$($_.at)" -eq $Arg })[0]
            $run = @($S.data.updates | Where-Object { $_ -and $(if ("$($_.finishedAt)") { "$($_.finishedAt)" } else { "$($_.startedAt)" }) -eq $Arg })[0]
            Show-QacRunDetail $S.ReportPanel $entry $run (Get-QacUpdateLogPath $Arg)
            Show-QacOpened
        }
        'openLog' {
            # Notepad from Windows' own folder. It runs as administrator, as this window does: the
            # log is in the data folder, which only administrators can read.
            $p = Get-QacUpdateLogPath $Arg
            if (-not $p) { return }
            try {
                # (Started directly: Start-Process goes by Windows' file types, which any program can change.)
                $start = New-Object Diagnostics.ProcessStartInfo ([IO.Path]::Combine([Environment]::SystemDirectory, 'notepad.exe')), ('"' + $p + '"')
                $start.UseShellExecute = $false
                [void][Diagnostics.Process]::Start($start)
            } catch {}
        }
        'printReport' { [void](Save-QacReportFile $S.model $true) }
        'saveReport' {
            $m = $S.model
            if ($Arg -and $Arg -ne 'latest') { $m = Get-QacModelAt $Arg }
            [void](Save-QacReportFile $m)
        }
    }
}

function Get-QacDownloadsFolder {
    # With a separate administrator account, this app runs as that account on the person's desktop
    # (Explorer is theirs): their Downloads, not the administrator's.
    try {
        $me = [Security.Principal.WindowsIdentity]::GetCurrent().Name
        $session = [Diagnostics.Process]::GetCurrentProcess().SessionId
        $desktop = Get-Process explorer -IncludeUserName -ErrorAction Stop | Where-Object { $_.SessionId -eq $session -and $_.UserName -ne $me } | Select-Object -First 1
        $sid = ([Security.Principal.NTAccount]$desktop.UserName).Translate([Security.Principal.SecurityIdentifier]).Value
        $user = (Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$sid").ProfileImagePath
        # Where they moved it, read as it is written: %USERPROFILE% in it is theirs, not this account's.
        $moved = ''
        try { $moved = (Get-Item "Registry::HKEY_USERS\$sid\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders").GetValue('{374DE290-123F-4565-9164-39C4925E467B}', '', 'DoNotExpandEnvironmentNames').Replace('%USERPROFILE%', $user) } catch {}
        # (Never a folder on a server: this account would sign in to it.)
        foreach ($theirs in $moved, [IO.Path]::Combine($user, 'Downloads')) { if ($theirs -match '^[A-Za-z]:\\' -and [IO.Directory]::Exists($theirs)) { return $theirs } }
    } catch {}
    # FOLDERID_Downloads follows the user's redirected or renamed Downloads folder.
    $id = [Guid]'374DE290-123F-4565-9164-39C4925E467B'
    [string]$folder = ''
    try {
        if ([QacApp.Taskbar]::SHGetKnownFolderPath([ref]$id, 0, [IntPtr]::Zero, [ref]$folder) -eq 0 -and $folder) { return $folder }
    } catch {}
    return [IO.Path]::Combine([Environment]::GetFolderPath('UserProfile'), 'Downloads')
}

function New-QacReportDialog($Model, [bool]$Print) {
    $dlg = New-Object Microsoft.Win32.SaveFileDialog
    $dlg.Title = if ($Print) { 'Save and open your report for printing' } else { 'Save your report as a PDF' }
    $dlg.Filter = 'PDF document (*.pdf)|*.pdf'
    $dlg.DefaultExt = '.pdf'
    $dlg.AddExtension = $true
    $dlg.OverwritePrompt = $true
    $dlg.FileName = Get-QacPdfFileName $Model
    $dlg.InitialDirectory = Get-QacDownloadsFolder
    return $dlg
}

function Save-QacReportFile($Model, [bool]$Print = $false) {
    $S = $script:QS
    if (-not $Model -or $null -eq $Model.score) { return $false }
    try {
        $dlg = New-QacReportDialog $Model $Print
        if ($dlg.ShowDialog($S.win) -ne $true) { return $false }
        if ([IO.Path]::GetExtension($dlg.FileName) -ine '.pdf') {
            Show-QacDialog 'The report could not be saved' 'Choose a file name ending in .pdf. Then try again.' 'OK' ''
            return $false
        }
        # (On an old computer it takes a few seconds.)
        [Windows.Input.Mouse]::OverrideCursor = [Windows.Input.Cursors]::Wait
        try { Write-QacReportPdf $Model $dlg.FileName } finally { [Windows.Input.Mouse]::OverrideCursor = $null }
        if ($Print) {
            try {
                # Use the desktop shell to open only the PDF just saved, with no print job sent.
                $start = New-Object Diagnostics.ProcessStartInfo
                $start.FileName = [IO.Path]::Combine([Environment]::GetFolderPath('Windows'), 'explorer.exe')
                $start.Arguments = '"' + $dlg.FileName + '"'
                $start.UseShellExecute = $false
                [void][Diagnostics.Process]::Start($start)
            } catch {
                Show-QacDialog 'Report saved' ('Open "' + $dlg.FileName + '" and choose Print.') 'OK' ''
            }
            return $true
        }
        # Said where the button was pressed: on Settings under its button, elsewhere in a notice.
        if ($S.page -eq 'settings') { Show-QacNote $S.SaveNote ('Saved: ' + $dlg.FileName) '#067647' }
        else {
            Show-QacDialog 'Report saved' ('It is saved as "' + [IO.Path]::GetFileName($dlg.FileName) + '" in ' + [IO.Path]::GetDirectoryName($dlg.FileName) + '.') 'OK' ''
        }
        return $true
    } catch {
        Show-QacDialog 'The report could not be saved' (Add-QacDetails 'Close the report if it is open, or choose another folder. Then try again.' $_.Exception.Message) 'OK' ''
        return $false
    }
}

# ---------------------------------------------------------------- checking --

# Checking always comes before updating. Start (Home), Update now (the report) and Updates (the
# sidebar) check the computer first, then open the updates; the updates end with another check
# (QacOnDone). After Start, the report comes first, with the score and "Continue to updates"
# (Complete-QacCheck). Straight to the updates while updates run or their last page waits for an
# answer ("Restart now"), when a check is running (they open when it ends), or when the computer
# was checked in the last hour.
function Start-QacCheckThenUpdate([string]$Nav = 'home') {
    $S = $script:QS
    if ($S.updateBusy -or ($S.updatesStarted -and $script:UW.finished)) { Show-Page 'updates'; return }
    $lately = ($S.checking -or (Test-QacCheckedLately))
    # Updates found after an older check, or more than an hour ago, may not be the right ones any more.
    if (-not $lately -or -not (Test-QacUpdatesFresh)) { Clear-QacUpdates }
    if ($lately) { Show-Page 'updates'; return }
    $S.thenUpdate = $true
    $S.thenUpdateNav = $Nav
    # The report, with its score, comes before the updates after Start, and after the first check ever.
    $S.scoreFirst = ($Nav -eq 'home' -or -not @(Get-QacCheckList $S.paths).Count)
    Start-QacCheck $false
    if (-not $S.checking) { $S.thenUpdate = $false }
}

# A check that has just ended: programs found for updating before it may be gone or new meanwhile (removed by the
# person, for one), so that list goes, and is made again when Updates opens. Not while updates run, or while
# their last page waits for an answer ("Restart now").
function Clear-QacOldUpdates {
    $S = $script:QS
    if ($S.updatesStarted -and -not $S.updateBusy -and -not $script:UW.finished) { Clear-QacUpdates }
}

# True when the update screens were opened less than an hour ago.
function Test-QacUpdatesFresh {
    $S = $script:QS
    return ($S.updatesStarted -and ((Get-Date) - $S.updatesAt).TotalMinutes -lt 60)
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
    # (What Try again does, should this one fail.)
    $S.checkFor = $(if ($S.thenUpdate) { $S.thenUpdateNav } else { '' })
    if (-not [IO.File]::Exists($S.paths.AssessScript)) {
        Show-ErrorScreen 'The check could not start' 'Some of the app''s files are missing. Install Guard & Guide again.'
        return
    }
    $problem = Get-QacDataProblem $S.paths
    if ($problem) {
        Show-ErrorScreen 'Your checks cannot be saved yet' $problem
        return
    }
    # The checks folder lives inside the data folder the installer made.
    try { [void][IO.Directory]::CreateDirectory($S.paths.ChecksDir) } catch {}
    if (-not (Test-QacDataWritable $S.paths.ChecksDir)) {
        Show-ErrorScreen 'Your checks cannot be saved' ('This computer would not let the app save in its folder (' + $S.paths.DataDir + '). Close the app and open it again. When Windows asks, check that it says Guard & Guide, then choose Yes.')
        return
    }
    $stamp = Get-Date -Format 'yyyy-MM-dd HHmmss'
    $file = [IO.Path]::Combine($S.paths.ChecksDir, $stamp + '\scan.json')
    $S.checking = $true
    $S.errorUnseen = $false
    $S.nextUpdates = $false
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
    if ($S.thenUpdate -and $S.scoreFirst) { $S.ChkSub.Text = 'Step 1 of 2: when the check is done, you see your score, then the updates. ' + $S.ChkSub.Text }
    elseif ($S.thenUpdate) { $S.ChkSub.Text = 'Step 1 of 2: when the check is done, the updates open. ' + $S.ChkSub.Text }
    Invoke-QacSay ($S.ChkTitle.Text + '. ' + $S.ChkSub.Text)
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
    $S.child = @{ file = $file; done = $null; fatal = $null; clock = [Diagnostics.Stopwatch]::StartNew(); steps = 0; total = 26; step = ''; stopped = $false }
    try { $p = [Diagnostics.Process]::Start($psi) } catch {
        $S.checking = $false
        Show-ErrorScreen 'The check could not start' (Add-QacDetails 'Try again. If it keeps happening, restart the computer first.' $_.Exception.Message)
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
    # report comes first, with its score and "Continue to updates" (not when they open at once, on their page).
    $then = [bool]$S.thenUpdate
    $S.thenUpdate = $false
    if ($c.stopped) {
        try { $dir = [IO.Path]::GetDirectoryName($c.file); if ([IO.Directory]::Exists($dir) -and @([IO.Directory]::GetFileSystemEntries($dir)).Count -eq 0) { [IO.Directory]::Delete($dir) } } catch {}
        if ($onCheck) { Show-Page $(if ($then) { 'home' } else { 'overview' }) }
        return
    }
    if ($c.done -and [IO.File]::Exists($c.file)) {
        $S.autoOk = $true
        if ($S.autoClose) { $S.closing = $true; $S.win.Close(); return }
        # What the last report's buttons did is in this one.
        $S.fixDone = @{}
        Clear-QacOldUpdates
        # The page it goes on to, or the one being looked at, shows the new report when it is ready.
        Update-QacData
        $S.nextUpdates = ($then -and $S.scoreFirst -and $S.page -ne 'updates')
        if ($onCheck) { Show-Page $(if ($then -and -not $S.scoreFirst) { 'updates' } else { 'overview' }) }
        elseif ($S.page -eq 'updates' -and -not $S.updatesStarted) { Start-QacUpdates }
        else { Show-QacCheckNote 'Your check is done.' 'See your report' }
        return
    }
    if ($S.page -eq 'updates' -and -not $S.updatesStarted) { Start-QacUpdates }
    $again = 'Try again. If it keeps happening, restart the computer first.'
    if ($c.fatal) { Show-ErrorScreen 'The check could not be saved' (Add-QacDetails $again $c.fatal) (-not $onCheck); return }
    $why = @($err -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -First 2) -join ' '
    if ($c.step -and $script:StepWords[$c.step]) { $again = 'It stopped while: ' + $script:StepWords[$c.step].Split('.')[0] + '. ' + $again }
    Show-ErrorScreen 'The check stopped before it finished' (Add-QacDetails $again $why) (-not $onCheck)
}

# A check that ended while another page was being looked at: a line at the bottom says so, with a button to
# what it found. It stays until that is opened, or until another check starts.
function Show-QacCheckNote([string]$Text, [string]$Button) {
    $S = $script:QS
    $S.CheckNoteText.Text = $Text
    $S.BtnCheckNote.Content = $Button
    $S.CheckNote.Visibility = 'Visible'
    Invoke-QacSay $Text
}

# The check page says what went wrong, with Try again (and a way back to the last report when there
# is one). Later: another page is being looked at, so it is shown when Last report is next opened.
function Show-ErrorScreen([string]$Title, [string]$Text, [bool]$Later = $false) {
    $S = $script:QS
    $S.checking = $false
    Set-QacUpdatesLock
    if ($Later) { $S.errorUnseen = $true; Show-QacCheckNote 'The check did not finish.' 'See what happened' }
    else { $S.errorUnseen = $false; Show-Page 'checking'; Invoke-QacSay ($Title + '. ' + $Text) }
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
    if (-not $Later) { Set-QacFocus $S.BtnRetry }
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
    if (-not $c -or -not $c.clock) { return }
    $el = Format-QacElapsed $c.clock.Elapsed
    $text = ''
    if ($el) { $text = $el + ' so far' }
    if ($c.steps -gt 0) {
        $text = 'Step ' + [Math]::Min($c.steps, $c.total) + ' of ' + $c.total + $(if ($text) { '  ' + [char]0x00B7 + '  ' + $text } else { '' })
    } elseif (-not $text) { $text = 'Just started' }
    $S.OverallText.Text = $text
}

# ----------------------------------------------------------------- updates --

# (Again: a "Try again" button under the words.)
function Show-UpdatesNote([string]$Title, [string]$Text, [bool]$Again = $false) {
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
    if ($Again) {
        $b = New-QacButton 'Try again' $true 'update'
        $b.HorizontalAlignment = 'Center'; $b.Margin = '0,20,0,0'
        [void]$sp.Children.Add($b)
    }
    [void]$g.Children.Add($sp)
    $S.UpdatesHost.Content = $g
    Invoke-QacSay ($Title + '. ' + $Text)
}

# While a check runs, updates cannot start: the update screens are greyed, with a note saying why
# (before they are opened, Start-QacUpdates says it instead, on a page that still takes the keyboard).
# And a check never starts while updates run (Start-QacCheck).
function Set-QacUpdatesLock {
    $S = $script:QS
    $lock = ([bool]$S.checking -and [bool]$S.updatesStarted)
    $S.UpdatesHost.IsEnabled = -not $lock
    $S.UpdatesLock.Visibility = $(if ($lock) { 'Visible' } else { 'Collapsed' })
}

# Opening the Updates page builds the update screens inside it (once per run). The update
# script has to be dot-sourced at the top level of this file (the loop at the bottom does it): its
# functions must stay where the window's handlers can find them. This only asks the loop to.
function Start-QacUpdates {
    $S = $script:QS
    # Open already: they stay as they are. (Not when looking for them failed, and their page still says so,
    # Show-EmbedLoading in UpdateWindow.ps1: then this looks once more.)
    $E = $script:UWE
    if ($S.updatesStarted -and $E -and $E.timer -and -not $E.timer.IsEnabled -and $S.UpdatesHost.Content -eq $E.loading) { Clear-QacUpdates }
    if ($S.updatesStarted) { if ($S.checking) { Invoke-QacSay $S.UpdatesLock.Child.Text }; return }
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
    # The updates use what the last check found: they open when its report is ready (Watch-QacReport).
    if ($S.reportWait) {
        Show-UpdatesNote 'Getting your report ready' 'The updates open right after. This takes a moment.'
        return
    }
    $problem = Get-QacDataProblem $S.paths
    if ($problem) {
        Show-UpdatesNote 'Updates could not open' $problem
        return
    }
    $S.updatesStarted = $true; $S.updatesAt = Get-Date
    Set-QacUpdatesLock
    $S.wantUpdates = $true
    $S.frame.Continue = $false
}

# Called by the loop, right after the update script was dot-sourced, when that failed.
function Show-UpdatesFailed([string]$Why) {
    $script:QS.updatesStarted = $false
    Show-UpdatesNote 'Updates could not open' (Add-QacDetails 'Try again. If it keeps happening, restart the computer first.' $Why) $true
}

# Takes the update screens away: the next time, they are made again with what is new.
function Clear-QacUpdates {
    $S = $script:QS
    try { $script:UWE.timer.Stop() } catch {}
    $S.UpdatesHost.Content = $null
    $S.updatesStarted = $false
    Set-QacUpdatesLock
}

# While updates run, Windows asks before it shuts down or restarts. (The update run keeps the computer awake.)
function Set-QacUpdatesRunning([bool]$On) {
    try {
        [QacApp.Taskbar]::Updating = $On
        $h = (New-Object Windows.Interop.WindowInteropHelper($script:QS.win)).Handle
        if ($On) { [void][QacApp.Taskbar]::ShutdownBlockReasonCreate($h, 'Updates are still running. Stopping now could leave an update half done.') }
        else { [void][QacApp.Taskbar]::ShutdownBlockReasonDestroy($h) }
    } catch {}
}

$script:QacOnBusy = {
    param([bool]$busy)
    $script:QS.updateBusy = $busy
    Set-QacUpdatesRunning $busy
    # The run is in update.json now: History shows it.
    if (-not $busy) { Update-QacData }
}
# The done screen's main button: the update window is cleared, and the computer is checked again.
$script:QacOnDone = {
    param($result)
    $script:QS.updateBusy = $false
    Clear-QacUpdates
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
    if ($Box) { [void]$Box.Focus() } elseif ($Text) { Invoke-QacSay $Text }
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
    $contact = [bool]"$($S.contactText)"
    # Short: the list would not fit with its full spacing (sooner with the card under it, by the card's height).
    $tight = ($S.win.ActualHeight -gt 0 -and $S.win.ActualHeight / [Math]::Max(1.0, $S.scale) -lt $(if ($contact) { 710 + [Math]::Max(93, $S.ContactCard.ActualHeight) } else { 694 }))
    $lw = $(if ($S.Root) { $S.Root.ActualWidth } else { 0 })
    $rail = ($lw -gt 0 -and $lw -lt 960)
    $key = "$tight/$rail/$contact"
    if ($S.sidebarKey -eq $key) { return }
    $S.sidebarKey = $key
    if ($S.Root) { $S.Root.ColumnDefinitions[0].Width = $(if ($rail) { '76' } else { '248' }) }
    $side = $(if ($rail) { '12' } else { '16' })
    $S.SidebarGrid.Margin = $(if ($tight) { $side + ',14,' + $side + ',10' } else { $side + ',24,' + $side + ',22' })
    foreach ($n in 'BrandText', 'BrandTag', 'RailStudio') { if ($S[$n]) { $S[$n].Visibility = $(if ($rail) { 'Collapsed' } else { 'Visible' }) } }
    if ($S.BrandLogo) { $S.BrandLogo.Width = $(if ($rail) { 40 } elseif ($tight) { 46 } else { 54 }); $S.BrandLogo.Height = $S.BrandLogo.Width }
    if ($S.BrandTag) { $S.BrandTag.Margin = $(if ($tight) { '0,8,0,0' } else { '0,12,0,0' }) }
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
        Show-QacNote $S.ReminderNote (Add-QacDetails 'Your choice could not be saved. Try again, or restart the computer first.' $why) '#B42318'
        return
    }
    $r = Set-QacReminder $S.paths $on $day $every $wd
    $wdName = @('Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday')[$wd - 1]
    if (-not $r.ok) { Show-QacNote $S.ReminderNote (Add-QacDetails 'Saved, but Windows would not change the scheduled reminder. Close the app and open it again. When Windows asks, check that it says Guard & Guide, then choose Yes.' $r.error) '#93370D' }
    elseif (-not $on) { Show-QacNote $S.ReminderNote 'Saved. The reminder is off.' '#067647' }
    elseif ($every -eq 'day') { Show-QacNote $S.ReminderNote 'Saved. Every day at 10:00 AM, you will be reminded if your computer has not been checked that day.' '#067647' }
    elseif ($every -eq 'week') { Show-QacNote $S.ReminderNote ('Saved. Every ' + $wdName + ' at 10:00 AM, you will be reminded if your last check is 6 days old or more.') '#067647' }
    else { Show-QacNote $S.ReminderNote ('Saved. On day ' + $day + ' of each month, you will be reminded if your last check is 25 days old or more.') '#067647' }
}

# Settings > Save report: the report of the latest check.
function Invoke-QacSaveLatest {
    $S = $script:QS
    $S.SaveNote.Visibility = 'Collapsed'
    if ($S.reportWait) { Show-QacNote $S.SaveNote 'Your report is still being made. Try again in a moment.' '#93370D' }
    elseif (-not $S.model -or $null -eq $S.model.score) { Show-QacNote $S.SaveNote 'There is no report yet. Check your computer first.' '#93370D' }
    else { [void](Save-QacReportFile $S.model) }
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

# Windows' "Text size" (its Settings, Accessibility): 1 to 2.25.
function Get-QacTextSize {
    try { return [Math]::Max(1.0, [Math]::Min(2.25, [int][Microsoft.Win32.Registry]::GetValue('HKEY_CURRENT_USER\Software\Microsoft\Accessibility', 'TextScaleFactor', 100) / 100)) } catch { return 1.0 }
}

# How large everything is drawn: a touch smaller on a short screen, and larger with Windows' "Text size", as
# far as the window has the room (the pages need 704).
function Update-QacScale {
    $S = $script:QS
    $w = $(if ($S.win.ActualWidth) { $S.win.ActualWidth } else { $S.win.Width })
    $k = [Math]::Round([Math]::Max($S.fit, [Math]::Min($S.fit * $S.textSize, ($w - 16) / 704)), 2)
    if ($k -eq $S.scale) { return }
    $S.scale = $k
    $S.Root.LayoutTransform = New-Object Windows.Media.ScaleTransform($k, $k)
}

function Initialize-QacWindow {
    $win = [Windows.Markup.XamlReader]::Parse($script:QacXaml)
    $paths = $script:Paths
    $S = @{ win = $win; paths = $paths; page = 'home'; thenUpdate = $false; thenUpdateNav = ''; scoreFirst = $false; nextUpdates = $false; checking = $false; updateBusy = $false; updatesStarted = $false; wantUpdates = $false
            data = $null; model = $null; detailModel = $null; frac = 0.0; closing = $false; exit = $false; navQuiet = $false; quiet = $false
            fix = $null; fixDone = @{}; fixBusy = $false
            frame = $null; child = $null; dialogYes = $null; dialogMode = ''; autoOk = $false; autoClose = $false; previewHold = $false
            settings = (Read-QacSettings $paths); fit = 1.0; textSize = 1.0; scale = 1.0 }
    $script:QS = $S
    # The reminder is on only when Windows has its task too (setting it up can fail when the app is installed):
    # Settings then shows it off, and turning it on sets it up.
    if ($script:QacInstalled -and $S.settings.reminder -and (Test-QacReminderTask $paths) -eq $false) { $S.settings.reminder = $false }
    foreach ($n in @('NavHome', 'NavOverview', 'NavUpdates', 'NavHistory', 'NavPasswords', 'NavLessons', 'NavAi', 'NavSettings', 'NavList', 'NavTraining', 'SidebarGrid', 'PasswordScreen', 'PwPanel', 'AiScreen', 'AiPanel', 'LessonsScreen', 'LessonsPanel', 'ContactCard', 'ContactName', 'ContactEmail', 'ContactMini', 'BrandRow', 'BrandText', 'BrandTag', 'BrandLogo', 'RailStudio', 'NavScroll', 'AboutLine', 'Root', 'RailVersion', 'PageArea', 'ReportScroll', 'ReportPanel',
            'CheckScreen', 'BigIcon', 'ChkTitle', 'ChkSub', 'BarPanel', 'OverallBox', 'OverallFill', 'OverallText', 'ListCard', 'ListRows', 'BtnStop', 'BtnRetry',
            'CheckNote', 'CheckNoteText', 'BtnCheckNote', 'UpdatesBorder', 'UpdatesHost', 'SettingsScreen', 'ReminderBox', 'DayRow', 'EveryBox', 'DayOnText', 'DayBox', 'WeekdayBox', 'ReminderNote', 'BtnSave', 'SaveNote', 'AboutName', 'AboutFolder', 'BtnAbout', 'AboutOverlay', 'AboutVersion', 'BtnAboutClose',
            'ContactNameBox', 'ContactEmailBox', 'BtnContactSave', 'BtnContactRemove', 'ContactNote',
            'Overlay', 'DlgTitle', 'DlgScroll', 'DlgText', 'DlgItems', 'GradeScale', 'DlgNo', 'DlgYes', 'BtnBackReport', 'UpdatesLock')) {
        $S[$n] = $win.FindName($n)
    }
    $icon = Get-QacFrame $paths.Icon 32
    if ($icon) { try { $win.Icon = $icon } catch {} }
    # The sidebar logo: the icon's 128 px picture, drawn smaller (sharp at any display scaling).
    $logo = Get-QacFrame $paths.Icon 128
    if ($logo) { try { $win.FindName('BrandLogo').Source = $logo; $win.FindName('AboutLogo').Source = $logo } catch {} }
    $S.RailStudio.Text = Get-QacStudioLine
    $S.RailVersion.Text = 'Version ' + $script:QacVersion
    Update-QacContactCard
    $win.Add_SourceInitialized({
        Set-QacTitleBar $script:QS.win
        # Windows asks this window before it shuts down or restarts (Set-QacUpdatesRunning). Kept in QS: the
        # window itself does not keep it.
        try {
            $script:QS.endHook = [Delegate]::CreateDelegate([Windows.Interop.HwndSourceHook], [QacApp.Taskbar].GetMethod('Hook'))
            [Windows.Interop.HwndSource]::FromVisual($script:QS.win).AddHook($script:QS.endHook)
        } catch {}
    })
    $win.Add_SizeChanged({ Update-QacScale; Update-QacSidebarFit })
    # The page's width (its own units: on a short screen it is drawn a touch smaller) decides the rail.
    $S.Root.Add_SizeChanged({ Update-QacSidebarFit })
    $S.ContactCard.Add_SizeChanged({ Update-QacSidebarFit })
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
    $S.fit = [Math]::Max(0.88, [Math]::Min(1.0, $maxH / 760))
    $S.textSize = $(if ($script:Q.Preview) { 1.0 } else { Get-QacTextSize })
    Update-QacScale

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
    # Try again: the same check, with the updates after it when it was begun that way.
    $S.BtnRetry.Add_Click({ if ($script:QS.checkFor) { Start-QacCheckThenUpdate $script:QS.checkFor } else { Start-QacCheck $false } })
    $S.BtnBackReport.Add_Click({ $script:QS.errorUnseen = $false; Show-Page 'overview' })
    $S.BtnCheckNote.Add_Click({ Invoke-QacNav 'overview' })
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
    $S.DlgNo.Add_Click({ Close-QacDialog $false })
    # Esc in a question is its "No", or its only button.
    $win.Add_PreviewKeyDown({ param($s, $e) if ($e.Key -eq 'Escape' -and $script:QS.Overlay.Visibility -eq 'Visible') { $e.Handled = $true; Close-QacDialog ($script:QS.DlgNo.Visibility -ne 'Visible') } })
    $S.OverallBox.Add_SizeChanged({ Set-Bar $script:QS.frac $true })
    Register-QacPressFeedback
    $timer = New-Object Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(150)
    $timer.Add_Tick({ Watch-QacCheck })
    $S.timer = $timer
    $S.reportTimer = New-Object Windows.Threading.DispatcherTimer
    $S.reportTimer.Interval = [TimeSpan]::FromMilliseconds(100)
    $S.reportTimer.Add_Tick({ Watch-QacReport })
    $S.fixTimer = New-Object Windows.Threading.DispatcherTimer
    $S.fixTimer.Interval = [TimeSpan]::FromMilliseconds(150)
    $S.fixTimer.Add_Tick({ Watch-QacFixWork })
    $S.fixLook = New-Object Windows.Threading.DispatcherTimer
    $S.fixLook.Interval = [TimeSpan]::FromSeconds(1)
    $S.fixLook.Add_Tick({ Update-QacFixExtensions })

    $win.Add_Closing({
        param($sender, $e)
        $S = $script:QS
        if ($S.closing) { return }
        # (A few seconds of work that a button of the report started: its box is open.)
        if ($S.fixBusy) { $e.Cancel = $true; return }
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
        try { $S.fixTimer.Stop(); $S.fixLook.Stop() } catch {}
        try { $S.reportTimer.Stop(); if ($S.reportJob) { $S.reportJob.ps.Stop() } } catch {}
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
    # A made-up laptop: two sample checks and the update run between them (only in the repository,
    # test\fixtures\samples), through the same report code as real ones.
    $from = [IO.Path]::Combine($PSScriptRoot, '..\..\test\fixtures\samples')
    $samples = @(foreach ($f in @(@('windows10-pre.json', 31), @('windows10-post.json', 3))) {
        @{ at = (Get-Date).AddDays(-$f[1]).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ'); scan = (Read-QacJsonFile ([IO.Path]::Combine($from, $f[0]))) }
    })
    $run = (Read-QacJsonFile ([IO.Path]::Combine($from, 'windows10-update.json'))).runs[0]
    $run.startedAt = (Get-Date).AddDays(-30).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    $run.finishedAt = (Get-Date).AddDays(-30).AddMinutes(20).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    $S.data = @{ checks = $samples; updates = @($run) }
    # QAC_PREVIEW_REAL=1: the saved checks instead, when there are any.
    if ($script:Q.PreviewReal -and @(Get-QacCheckList $S.paths).Count -gt 0) { $S.data = @{ checks = @(Get-QacChecks $S.paths); updates = @(Get-QacUpdateRuns $S.paths) } }
    $S.model = Get-QacModelFor $S.data.checks $S.data.updates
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
            $S.child = @{ steps = 0; total = 26; clock = @{ Elapsed = [TimeSpan]::FromSeconds(74) }; file = '' }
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
        'history-run' { Show-Page 'history'; Show-QacRunDetail $S.ReportPanel $S.model.history[1] $S.data.updates[0] }
        'passwords' { Show-Page 'passwords'; Show-QacPasswordPage $S.PwPanel; Set-QacPasswordText 'Fluffy2015!' $true $true }
        'passwords-strong' { Show-Page 'passwords'; Show-QacPasswordPage $S.PwPanel; Set-QacPasswordText 'canoe-lantern-velvet-onion-orbit' $true $true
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
        'score' { Show-Page 'overview'; Show-QacOverviewPage $S.ReportPanel $S.model; Invoke-QacAction 'score' '' }
        { $_ -like 'fix-*' } { Set-QacFixPreview $Screen.Substring(4) }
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
    $root = $S.win.Content
    # On a short screen the page is drawn a touch smaller (its LayoutTransform): the picture is the
    # window's size, not the page's own.
    $sc = 1.0
    if ($root.LayoutTransform -is [Windows.Media.ScaleTransform]) { $sc = $root.LayoutTransform.ScaleY }
    # A picture wider or taller than the screen (QAC_PREVIEW_SIZE): Windows keeps the window to the screen,
    # so the page is laid out past the window's edges, at the size asked for, just for the picture.
    # (0.0: with a plain 0 PowerShell takes the Min for whole numbers, and at 125 % the picture gets a line too many.)
    if ($env:QAC_PREVIEW_SIZE -match '^(\d+)x(\d+)$') {
        $root.Margin = New-Object Windows.Thickness(0, 0, [Math]::Min(0.0, $S.win.ActualWidth - [int]$Matches[1]), [Math]::Min(0.0, $root.ActualHeight * $sc - [int]$Matches[2]))
    }
    $S.win.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Background)
    if (-not (Test-QacMotion)) { Set-Bar $S.frac $true }
    $S.win.UpdateLayout()
    $w = [int][Math]::Round($root.ActualWidth * $sc); $h = [int][Math]::Round($root.ActualHeight * $sc)
    $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap($w, $h, 96, 96, [Windows.Media.PixelFormats]::Pbgra32)
    $bmp.Render($root)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
    $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
    $fs = [IO.File]::Create($script:Q.Preview)
    try { $enc.Save($fs) } finally { $fs.Dispose() }
    $S.closing = $true
    $S.win.Close()
}

# When the app opens: the report from the saved checks, then the check -Auto check asks for.
function Open-QacFirstReport {
    $S = $script:QS
    Update-QacData
    if ($script:Q.Auto -eq 'check' -and -not $S.autoStarted) { $S.autoStarted = $true; Start-QacCheck $false }
}

# ---------------------------------------------------------------------- run --

Initialize-QacWindow
if (-not $script:QS -or -not $script:QS.win) { exit 3 }
if ($script:Q.Preview) {
    Set-QacPreview $script:Q.PreviewScreen
} else {
    # The window shows at once ("Getting your report ready"); the saved checks are read and the
    # report made as soon as it has drawn.
    $script:QS.reportWait = $true; $script:QS.historyWait = $true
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
            $ua.CheckedAt = "$($script:QS.model.lastChecked)"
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
