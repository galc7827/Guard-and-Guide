# Guard & Guide (Windows): the installer window. Started by
# "Install Guard and Guide <version>.exe" (no console window), as administrator.
# It installs or upgrades the app into C:\Program Files\Guard and Guide, keeping the
# person's settings and past checks. The steps themselves are in QacInstallCommon.ps1.
#
#   -Unattended         no window: install now (tests, and a quiet install)
#   -CopyWindows11      with -Unattended: also copy the Windows 11 files beside the installer (Windows 10 only)
#   -Source <folder>    the folder with the files to install (default: two folders above this script)
#   -From <folder>      where the installer exe was started from: the Windows 11 files are looked for
#                       there and one folder up (default: beside -Source)
#   -Preview <page>     development: show one page of the window (welcome, working, done, error)
#   -SavePng <file>     with -Preview: save the window as a picture and exit
#   -AutoStart          development and tests: press Install by itself and close the window when it is done (the exit code says how it went)
#                       (or at once when a newer version is already installed: exit 2, nothing changed)
#
# Exit codes: 0 installed, 2 cancelled (or closed after it said a newer version is already here),
# 3 failed (the window said why); with -Unattended a failure is 1, and 4 when a newer version is
# already installed (nothing is changed). Pure ASCII.
param(
    [switch]$Unattended,
    [switch]$CopyWindows11,
    [string]$Source,
    [string]$From,
    [string]$Preview,
    [string]$SavePng,
    [switch]$AutoStart
)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
. (Join-Path $here 'QacInstallCommon.ps1')
if (-not $Source) { $Source = Get-QacSourceRoot $here }
$Source = [IO.Path]::GetFullPath($Source)
if ($From) { $From = [IO.Path]::GetFullPath($From) }
$near = $Source
if ($From) { $near = $From }

if ($Unattended) {
    $newer = Get-QacNewerInstalled
    if ($newer) {
        Write-Output (Get-QacNewerText $newer)
        exit 4
    }
    try {
        $r = Invoke-QacInstall $Source ([bool]$CopyWindows11) $null $From
        foreach ($w in $r.warnings) { Write-Output ('Warning: ' + $w) }
        Write-Output 'Installed.'
        exit 0
    } catch {
        Write-Output ('Failed: ' + $_.Exception.Message)
        exit 1
    }
}

# Sharp text on every screen (per-monitor DPI, as the app does): drawn at the scale of the screen
# it is on, not stretched by Windows when that screen's scale differs from the one Windows started
# with. Set before WPF loads. Without the call (Windows 10 before 1703) WPF keeps its usual scale.
$script:QacInstallNative = '[DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int value, int size);' +
    ' [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr value);'
try {
    Add-Type -Namespace QacInstall -Name Dwm -ErrorAction Stop -MemberDefinition $script:QacInstallNative
    [AppContext]::SetSwitch('Switch.System.Windows.DoNotScaleForDpiChanges', $false)
    [void][QacInstall.Dwm]::SetProcessDpiAwarenessContext([IntPtr]::new(-4))
} catch { }
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$parts = Find-QacFirst @((Join-Path $Source 'collect\WindowParts.ps1'))
if ($parts) { . $parts }

$paths = Get-QacPaths
$installedVersion = Get-QacInstalledVersion
# True when the installed copy still has an earlier name (QAC Computer Guardian or older).
$oldNamed = [bool](Test-QacOldExe (Get-QacPaths))
$win11 = $null
if (Test-QacWindows10) { $win11 = Find-QacWindows11 $near }
$free = Get-QacFreeBytes $paths.Install
$win11Room = $false
if ($win11) { $win11Room = ($free -ge ($win11.Bytes + 1GB)) }

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Install Guard &amp; Guide" Width="580" SizeToContent="Height"
        WindowStartupLocation="CenterScreen" ResizeMode="CanMinimize"
        Background="#F7F8FA" FontFamily="Segoe UI Variable Text, Segoe UI" Foreground="#101828"
        UseLayoutRounding="True">
  <Window.Resources>
    <Style x:Key="Primary" TargetType="Button">
      <Setter Property="Foreground" Value="White"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Padding" Value="22,9"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="#0F766E" CornerRadius="10" Padding="{TemplateBinding Padding}" MinHeight="44">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#115E59"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Background" Value="#98A2B3"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Plain" TargetType="Button">
      <Setter Property="Foreground" Value="#101828"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Padding" Value="22,9"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="White" BorderBrush="#D0D5DD" BorderThickness="1" CornerRadius="10" Padding="{TemplateBinding Padding}" MinHeight="44">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#F7F8FA"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>
  <Grid>
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>
    <Border Grid.Row="0" Background="White" BorderBrush="#E4E7EC" BorderThickness="0,0,0,1" Padding="28,22">
      <StackPanel Orientation="Horizontal">
        <Image x:Name="Logo" Width="56" Height="56" RenderOptions.BitmapScalingMode="HighQuality"/>
        <StackPanel Margin="16,0,0,0" VerticalAlignment="Center">
          <TextBlock x:Name="HeadTitle" FontSize="23" FontFamily="Segoe UI Variable Display, Segoe UI" FontWeight="SemiBold" Foreground="#101828" Text="Guard &amp; Guide"/>
          <TextBlock x:Name="HeadSub" FontSize="13" Foreground="#667085" Margin="0,3,0,0"/>
        </StackPanel>
      </StackPanel>
    </Border>
    <Grid Grid.Row="1" Margin="28,22,28,6">
      <StackPanel x:Name="PageWelcome">
        <TextBlock x:Name="WelcomeTitle" FontSize="21" FontFamily="Segoe UI Variable Display, Segoe UI" FontWeight="SemiBold" Foreground="#101828" Text="Ready to install"/>
        <TextBlock x:Name="WelcomeIntro" FontSize="14" Foreground="#344054" TextWrapping="Wrap" Margin="0,8,0,12"/>
        <StackPanel x:Name="Bullets" Margin="0,0,0,4"/>
        <Border x:Name="UpgradeNote" Visibility="Collapsed" Background="#E6F4F1" BorderBrush="#C2E3DC" BorderThickness="1" CornerRadius="10" Padding="14,10" Margin="0,10,0,0">
          <TextBlock x:Name="UpgradeText" FontSize="13.5" Foreground="#115E59" TextWrapping="Wrap"/>
        </Border>
        <Border x:Name="Win11Card" Visibility="Collapsed" Background="White" BorderBrush="#E4E7EC" BorderThickness="1" CornerRadius="12" Padding="14,12" Margin="0,10,0,0">
          <StackPanel>
            <CheckBox x:Name="Win11Check" FontSize="14" FontWeight="SemiBold" Foreground="#101828" VerticalContentAlignment="Center"/>
            <TextBlock x:Name="Win11Text" FontSize="13" Foreground="#667085" TextWrapping="Wrap" Margin="24,4,0,0"/>
          </StackPanel>
        </Border>
      </StackPanel>
      <StackPanel x:Name="PageWorking" Visibility="Collapsed" VerticalAlignment="Center" Margin="0,30,0,30">
        <TextBlock x:Name="WorkTitle" FontSize="21" FontFamily="Segoe UI Variable Display, Segoe UI" FontWeight="SemiBold" Foreground="#101828" Text="Installing"/>
        <TextBlock x:Name="WorkStep" FontSize="14" Foreground="#344054" Margin="0,8,0,14" TextWrapping="Wrap" Text="Starting"/>
        <ProgressBar x:Name="Bar" Height="8" Minimum="0" Maximum="100" Foreground="#0F766E" Background="#E6F4F1" BorderThickness="0"/>
        <TextBlock FontSize="13" Foreground="#667085" Margin="0,14,0,0" TextWrapping="Wrap" Text="Please keep this window open until it says it is done."/>
      </StackPanel>
      <StackPanel x:Name="PageDone" Visibility="Collapsed">
        <StackPanel Orientation="Horizontal">
          <ContentControl x:Name="DoneIcon" Width="40" Height="40" VerticalAlignment="Center"/>
          <StackPanel Margin="14,0,0,0" VerticalAlignment="Center">
            <TextBlock x:Name="DoneTitle" FontSize="21" FontFamily="Segoe UI Variable Display, Segoe UI" FontWeight="SemiBold" Foreground="#101828"/>
            <TextBlock x:Name="DoneSub" FontSize="14" Foreground="#344054" Margin="0,2,0,0" TextWrapping="Wrap"/>
          </StackPanel>
        </StackPanel>
        <Border x:Name="WarnCard" Visibility="Collapsed" Background="#FEF0C7" BorderBrush="#FEDF89" BorderThickness="1" CornerRadius="10" Padding="14,10" Margin="0,16,0,0">
          <StackPanel>
            <TextBlock FontSize="13.5" FontWeight="SemiBold" Foreground="#93370D" Text="A few things to know"/>
            <StackPanel x:Name="WarnList" Margin="0,4,0,0"/>
          </StackPanel>
        </Border>
      </StackPanel>
      <StackPanel x:Name="PageError" Visibility="Collapsed">
        <StackPanel Orientation="Horizontal">
          <ContentControl x:Name="ErrIcon" Width="40" Height="40" VerticalAlignment="Center"/>
          <TextBlock FontSize="21" FontFamily="Segoe UI Variable Display, Segoe UI" FontWeight="SemiBold" Foreground="#101828" Margin="14,0,0,0" VerticalAlignment="Center" Text="It could not be installed"/>
        </StackPanel>
        <TextBlock x:Name="ErrText" FontSize="14" Foreground="#344054" TextWrapping="Wrap" Margin="0,14,0,0"/>
      </StackPanel>
    </Grid>
    <StackPanel Grid.Row="2" Orientation="Horizontal" HorizontalAlignment="Right" Margin="28,12,28,24">
      <Button x:Name="BtnSecondary" Style="{StaticResource Plain}" Content="Cancel" Margin="0,0,10,0"/>
      <Button x:Name="BtnPrimary" Style="{StaticResource Primary}" Content="Install"/>
    </StackPanel>
  </Grid>
</Window>
'@
$win = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $xaml))
function El([string]$n) { return $win.FindName($n) }

# Windows 11 draws the title bar light grey with dark text, like the app (caption colour 35, text
# colour 36, as 0x00BBGGRR). Windows 10 does not know these and keeps its own bar.
$win.Add_SourceInitialized({
    try {
        if (-not ('QacInstall.Dwm' -as [type])) { Add-Type -Namespace QacInstall -Name Dwm -MemberDefinition $script:QacInstallNative }
        $h = (New-Object Windows.Interop.WindowInteropHelper($win)).Handle
        $bar = 0x00F5F2F0; $ink = 0x00281810
        [void][QacInstall.Dwm]::DwmSetWindowAttribute($h, 35, [ref]$bar, 4)
        [void][QacInstall.Dwm]::DwmSetWindowAttribute($h, 36, [ref]$ink, 4)
    } catch { }
})

# The logo: the largest picture in the icon file.
$icoFile = Find-QacFirst @((Join-Path $Source 'qac.ico'), (Join-Path $Source 'apps\brand\qac.ico'))
if ($icoFile) {
    try {
        $dec = [Windows.Media.Imaging.BitmapDecoder]::Create((New-Object Uri($icoFile)), 'None', 'OnLoad')
        $big = $dec.Frames | Sort-Object PixelWidth -Descending | Select-Object -First 1
        (El 'Logo').Source = $big
        $win.Icon = $big
    } catch { }
}

function New-Bullet([string]$Text) {
    $row = New-Object Windows.Controls.StackPanel
    $row.Orientation = 'Horizontal'
    $row.Margin = '0,3,0,3'
    $dot = New-Object Windows.Shapes.Ellipse
    $dot.Width = 6; $dot.Height = 6
    $dot.Fill = (New-Object Windows.Media.BrushConverter).ConvertFromString('#0F766E')
    $dot.Margin = '2,0,12,0'
    $dot.VerticalAlignment = 'Center'
    $t = New-Object Windows.Controls.TextBlock
    $t.Text = $Text; $t.FontSize = 14
    $t.Foreground = (New-Object Windows.Media.BrushConverter).ConvertFromString('#344054')
    $t.TextWrapping = 'Wrap'
    $t.MaxWidth = 480
    [void]$row.Children.Add($dot); [void]$row.Children.Add($t)
    return $row
}

function Show-Page([string]$Name) {
    foreach ($n in 'Welcome', 'Working', 'Done', 'Error') {
        (El ('Page' + $n)).Visibility = $(if ($n -eq $Name) { 'Visible' } else { 'Collapsed' })
    }
}

(El 'HeadSub').Text = 'Version ' + $script:QacVersion
(El 'WelcomeIntro').Text = 'Guard & Guide checks this computer for problems, helps keep it up to date, and teaches how to stay safe online.'
foreach ($b in @(
    'You will find it in the Start menu.',
    'Once a month, it reminds you to run a check. You can change how often in Settings.',
    'Your check results stay on this computer. They are never sent anywhere.'
)) { [void](El 'Bullets').Children.Add((New-Bullet $b)) }

$showInstalled = $installedVersion
if ($Preview -eq 'welcome-upgrade') { $showInstalled = 'an earlier version'; $oldNamed = $false }
if ($Preview -eq 'welcome-rename') { $showInstalled = '2.6.3'; $oldNamed = $true }
if ($Preview -eq 'welcome-same') { $showInstalled = $script:QacVersion }
if ($Preview -eq 'welcome-newer') { $showInstalled = '99.0.0' }
# Compared with this installer's version: an older installer never quietly puts an older version back.
$versionCmp = $null
if ($showInstalled) { $versionCmp = Compare-QacVersion $showInstalled $script:QacVersion }
$newerInstalled = ($versionCmp -eq 1)
if ($newerInstalled) {
    (El 'WelcomeTitle').Text = 'A newer version is already here'
    (El 'WelcomeIntro').Visibility = 'Collapsed'
    (El 'Bullets').Visibility = 'Collapsed'
    (El 'UpgradeNote').Visibility = 'Visible'
    (El 'UpgradeText').Text = (Get-QacNewerText $showInstalled) + ' You can close this window.'
    (El 'BtnPrimary').Visibility = 'Collapsed'
    (El 'BtnSecondary').Content = 'Close'
    (El 'BtnSecondary').Margin = '0'
} elseif ($versionCmp -eq 0) {
    (El 'WelcomeTitle').Text = 'Ready to install again'
    (El 'UpgradeNote').Visibility = 'Visible'
    (El 'UpgradeText').Text = 'This version of Guard & Guide is already on this computer. This will install it again. Your settings and past checks are kept.'
    (El 'BtnPrimary').Content = 'Install again'
} elseif ($showInstalled) {
    (El 'WelcomeTitle').Text = 'Ready to update'
    (El 'UpgradeNote').Visibility = 'Visible'
    (El 'UpgradeText').Text = 'Guard & Guide is already on this computer. This will update it. Your settings and past checks are kept.'
    if ($oldNamed) { (El 'UpgradeText').Text = 'QAC Computer Guardian is on this computer. This will update it to Guard & Guide, its new name. Your settings and past checks are kept.' }
    (El 'BtnPrimary').Content = 'Update'
}

$sampleWin11 = ($Preview -like 'welcome*' -and $Preview -ne 'welcome-plain')
if ($sampleWin11 -and -not $win11) { $win11 = @{ Dir = 'sample'; Bytes = [long]8.5GB }; $win11Room = $true; $free = [long]120GB }
if ($win11 -and -not $newerInstalled) {
    (El 'Win11Card').Visibility = 'Visible'
    if ($win11Room) {
        (El 'Win11Check').Content = 'Also copy the Windows 11 files found next to the installer (' + (Format-QacSize $win11.Bytes) + ')'
        (El 'Win11Text').Text = 'Only needed if you want to upgrade this computer to Windows 11 later. This computer has ' + (Format-QacSize $free) + ' free.'
    } else {
        (El 'Win11Check').Content = 'Copy the Windows 11 files found next to the installer (' + (Format-QacSize $win11.Bytes) + ')'
        (El 'Win11Check').IsEnabled = $false
        (El 'Win11Text').Text = 'There is not enough room on this computer: it has ' + (Format-QacSize $free) + ' free, and these files need ' + (Format-QacSize ($win11.Bytes + 1GB)) + '.'
    }
}

# Icons for the last pages, from the app's window helpers when they are there.
if (Get-Command New-StatusIcon -ErrorAction SilentlyContinue) {
    (El 'DoneIcon').Content = New-StatusIcon 'done' 38
    (El 'ErrIcon').Content = New-StatusIcon 'failed' 38
}

Show-Page 'Welcome'
$state = @{ exit = 2; page = $(if ($newerInstalled) { 'newer' } else { 'welcome' }) }

function Show-Done($result) {
    Show-Page 'Done'
    $state.page = 'done'
    $word = $(if ($result.reinstalled) { 'installed again' } elseif ($result.upgraded) { 'updated' } else { 'installed' })
    (El 'DoneTitle').Text = 'Guard & Guide is ' + $word
    (El 'DoneSub').Text = 'You can find it in the Start menu.'
    (El 'WarnList').Children.Clear()
    if ($result.warnings.Count) {
        (El 'WarnCard').Visibility = 'Visible'
        foreach ($w in $result.warnings) {
            $t = New-Object Windows.Controls.TextBlock
            $t.Text = $w; $t.FontSize = 13; $t.TextWrapping = 'Wrap'; $t.Margin = '0,4,0,0'
            $t.Foreground = (New-Object Windows.Media.BrushConverter).ConvertFromString('#93370D')
            [void](El 'WarnList').Children.Add($t)
        }
    }
    (El 'BtnPrimary').Content = 'Open Guard & Guide'
    (El 'BtnPrimary').Visibility = 'Visible'
    (El 'BtnSecondary').Content = 'Close'
    (El 'BtnSecondary').Visibility = 'Visible'
    $state.exit = 0
}

function Show-Error([string]$Message) {
    Show-Page 'Error'
    $state.page = 'error'
    (El 'ErrText').Text = $Message
    (El 'BtnPrimary').Content = 'Try again'
    (El 'BtnPrimary').Visibility = 'Visible'
    (El 'BtnSecondary').Content = 'Close'
    (El 'BtnSecondary').Visibility = 'Visible'
    $state.exit = 3
}

$sync = [hashtable]::Synchronized(@{ pct = 0; text = 'Starting'; done = $false; result = $null; error = $null })
$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(150)
$timer.Add_Tick({
    (El 'Bar').Value = $sync.pct
    (El 'WorkStep').Text = $sync.text
    if ($sync.done) {
        $timer.Stop()
        if ($sync.error) { Show-Error $sync.error } else { Show-Done $sync.result }
        if ($AutoStart) { $win.Close() }
    }
})

function Start-Install {
    Show-Page 'Working'
    $state.page = 'working'
    (El 'WorkTitle').Text = $(if ($versionCmp -eq 0 -or -not $installedVersion) { 'Installing' } else { 'Updating' })
    (El 'BtnPrimary').Visibility = 'Collapsed'
    (El 'BtnSecondary').Visibility = 'Collapsed'
    $copy = [bool]((El 'Win11Check').IsChecked -and (El 'Win11Check').IsEnabled)
    $sync.pct = 0; $sync.text = 'Starting'; $sync.done = $false; $sync.result = $null; $sync.error = $null
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'MTA'
    $rs.Open()
    $ps = [powershell]::Create()
    $ps.Runspace = $rs
    [void]$ps.AddScript({
        param($common, $src, $copyWin11, $sync, $from)
        $ErrorActionPreference = 'Stop'
        try {
            . $common
            $rep = { param($pct, $text) $sync.pct = $pct; $sync.text = $text }
            $sync.result = Invoke-QacInstall $src $copyWin11 $rep $from
        } catch { $sync.error = $_.Exception.Message }
        $sync.done = $true
    }).AddArgument((Join-Path $here 'QacInstallCommon.ps1')).AddArgument($Source).AddArgument($copy).AddArgument($sync).AddArgument([string]$From)
    [void]$ps.BeginInvoke()
    $timer.Start()
}

(El 'BtnPrimary').Add_Click({
    switch ($state.page) {
        'welcome' { Start-Install }
        'error' { Start-Install }
        'done' {
            try { Start-Process -FilePath $paths.Exe -WorkingDirectory $paths.Install } catch { }
            $win.Close()
        }
    }
})
(El 'BtnSecondary').Add_Click({ $win.Close() })
$win.Add_Closing({ param($s, $e) if ($state.page -eq 'working') { $e.Cancel = $true } })

if ($Preview) {
    switch -Wildcard ($Preview) {
        'working' { Show-Page 'Working'; (El 'Bar').Value = 55; (El 'WorkStep').Text = 'Adding it to the Start menu'; (El 'BtnPrimary').Visibility = 'Collapsed'; (El 'BtnSecondary').Visibility = 'Collapsed' }
        'done' { Show-Done @{ upgraded = $false; warnings = @() } }
        'done-warn' { Show-Done @{ upgraded = $true; warnings = @('The reminder could not be set up. You can turn it on later in the app''s Settings.') } }
        'error' { Show-Error 'Guard & Guide is open. Close it, then run the installer again.' }
    }
    if ($SavePng) {
        $win.Show()
        $win.UpdateLayout()
        $dispatcher = $win.Dispatcher
        $dispatcher.Invoke([Action]{}, 'Background')
        $content = $win.Content
        $w = [int]$win.ActualWidth; $h = [int]$win.ActualHeight
        $rtb = New-Object Windows.Media.Imaging.RenderTargetBitmap($w, $h, 96, 96, [Windows.Media.PixelFormats]::Pbgra32)
        $rtb.Render($content)
        $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
        $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($rtb))
        $fs = [IO.File]::Create($SavePng)
        $enc.Save($fs); $fs.Close()
        $win.Close()
        exit 0
    }
}

if ($AutoStart) { $win.Add_ContentRendered({ if ($state.page -eq 'welcome') { Start-Install } elseif ($state.page -eq 'newer') { $win.Close() } }) }
[void]$win.ShowDialog()
exit $state.exit
