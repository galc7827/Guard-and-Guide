# Guard & Guide (Windows): the window of the installer and of the uninstaller, so both look the same:
# the header, the pages (a first page, working, done, an error), two buttons, and the work done in
# the background with its progress. Dot-sourced by Install-QacWindows.ps1 and Uninstall-QacWindows.ps1
# after QacInstallCommon.ps1; they set the words and say what the buttons do. $Source holds qac.ico
# and collect\WindowParts.ps1. Pure ASCII.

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
$parts = Find-QacFirst @((Join-Path $Source 'collect\WindowParts.ps1'), (Join-Path $Source 'apps\core\collect\WindowParts.ps1'))
if ($parts) { . $parts }

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Guard &amp; Guide" Width="580" SizeToContent="Height"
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
        <TextBlock x:Name="WelcomeTitle" FontSize="21" FontFamily="Segoe UI Variable Display, Segoe UI" FontWeight="SemiBold" Foreground="#101828"/>
        <TextBlock x:Name="WelcomeIntro" FontSize="14" Foreground="#344054" TextWrapping="Wrap" Margin="0,8,0,12"/>
        <StackPanel x:Name="Bullets" Margin="0,0,0,4"/>
        <Border x:Name="UpgradeNote" Visibility="Collapsed" Background="#E6F4F1" BorderBrush="#C2E3DC" BorderThickness="1" CornerRadius="10" Padding="14,10" Margin="0,10,0,0">
          <TextBlock x:Name="UpgradeText" FontSize="13.5" Foreground="#115E59" TextWrapping="Wrap"/>
        </Border>
        <Border x:Name="OptionCard" Visibility="Collapsed" Background="White" BorderBrush="#E4E7EC" BorderThickness="1" CornerRadius="12" Padding="14,12" Margin="0,10,0,0">
          <StackPanel>
            <CheckBox x:Name="OptionCheck" IsChecked="True" FontSize="14" FontWeight="SemiBold" Foreground="#101828" VerticalContentAlignment="Center"/>
            <TextBlock x:Name="OptionText" Visibility="Collapsed" FontSize="13" Foreground="#667085" TextWrapping="Wrap" Margin="20,4,0,0"/>
          </StackPanel>
        </Border>
        <Border x:Name="Win11Card" Visibility="Collapsed" Background="White" BorderBrush="#E4E7EC" BorderThickness="1" CornerRadius="12" Padding="14,12" Margin="0,10,0,0">
          <StackPanel>
            <CheckBox x:Name="Win11Check" FontSize="14" FontWeight="SemiBold" Foreground="#101828" VerticalContentAlignment="Center"/>
            <TextBlock x:Name="Win11Text" FontSize="13" Foreground="#667085" TextWrapping="Wrap" Margin="20,4,0,0"/>
          </StackPanel>
        </Border>
        <TextBlock x:Name="SmallPrint" Visibility="Collapsed" FontSize="13" Foreground="#667085" TextWrapping="Wrap" Margin="0,14,0,0"/>
      </StackPanel>
      <StackPanel x:Name="PageWorking" Visibility="Collapsed" VerticalAlignment="Center" Margin="0,30,0,30">
        <TextBlock x:Name="WorkTitle" FontSize="21" FontFamily="Segoe UI Variable Display, Segoe UI" FontWeight="SemiBold" Foreground="#101828"/>
        <TextBlock x:Name="WorkStep" FontSize="14" Foreground="#344054" Margin="0,8,0,14" TextWrapping="Wrap" Text="Starting"/>
        <ProgressBar x:Name="Bar" Height="8" Minimum="0" Maximum="100" Foreground="#0F766E" Background="#E6F4F1" BorderThickness="0"/>
        <TextBlock FontSize="13" Foreground="#667085" Margin="0,14,0,0" TextWrapping="Wrap" Text="Please keep this window open until it says it is done."/>
      </StackPanel>
      <StackPanel x:Name="PageDone" Visibility="Collapsed">
        <Grid>
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="*"/>
          </Grid.ColumnDefinitions>
          <ContentControl x:Name="DoneIcon" Width="40" Height="40" VerticalAlignment="Top"/>
          <StackPanel Grid.Column="1" Margin="14,0,0,0" VerticalAlignment="Center">
            <TextBlock x:Name="DoneTitle" FontSize="21" FontFamily="Segoe UI Variable Display, Segoe UI" FontWeight="SemiBold" Foreground="#101828" TextWrapping="Wrap"/>
            <TextBlock x:Name="DoneSub" FontSize="14" Foreground="#344054" Margin="0,2,0,0" TextWrapping="Wrap"/>
          </StackPanel>
        </Grid>
        <Border x:Name="WarnCard" Visibility="Collapsed" Background="#FEF0C7" BorderBrush="#FEDF89" BorderThickness="1" CornerRadius="10" Padding="14,10" Margin="0,16,0,0">
          <StackPanel>
            <TextBlock x:Name="WarnTitle" FontSize="13.5" FontWeight="SemiBold" Foreground="#93370D" Text="A few things to know"/>
            <StackPanel x:Name="WarnList" Margin="0,4,0,0"/>
          </StackPanel>
        </Border>
      </StackPanel>
      <StackPanel x:Name="PageError" Visibility="Collapsed">
        <StackPanel Orientation="Horizontal">
          <ContentControl x:Name="ErrIcon" Width="40" Height="40" VerticalAlignment="Center"/>
          <TextBlock x:Name="ErrTitle" FontSize="21" FontFamily="Segoe UI Variable Display, Segoe UI" FontWeight="SemiBold" Foreground="#101828" Margin="14,0,0,0" VerticalAlignment="Center"/>
        </StackPanel>
        <TextBlock x:Name="ErrText" FontSize="14" Foreground="#344054" TextWrapping="Wrap" Margin="0,14,0,0"/>
      </StackPanel>
    </Grid>
    <StackPanel Grid.Row="2" Orientation="Horizontal" HorizontalAlignment="Right" Margin="28,12,28,24">
      <Button x:Name="BtnSecondary" Style="{StaticResource Plain}" Content="Cancel" IsCancel="True"/>
      <Button x:Name="BtnPrimary" Style="{StaticResource Primary}" Margin="10,0,0,0"/>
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
    $row = New-Object Windows.Controls.DockPanel
    $row.Margin = '0,3,0,3'
    $dot = New-Object Windows.Shapes.Ellipse
    $dot.Width = 6; $dot.Height = 6
    $dot.Fill = (New-Object Windows.Media.BrushConverter).ConvertFromString('#0F766E')
    $dot.Margin = '2,7,12,0'
    $dot.VerticalAlignment = 'Top'
    $t = New-Object Windows.Controls.TextBlock
    $t.Text = $Text; $t.FontSize = 14
    $t.Foreground = (New-Object Windows.Media.BrushConverter).ConvertFromString('#344054')
    $t.TextWrapping = 'Wrap'
    [void]$row.Children.Add($dot); [void]$row.Children.Add($t)
    return $row
}

# page: what is showing. exit: the exit code when the window is closed now.
$state = @{ exit = 2; page = 'welcome' }

function Show-Page([string]$Name) {
    foreach ($n in 'Welcome', 'Working', 'Done', 'Error') {
        (El ('Page' + $n)).Visibility = $(if ($n -eq $Name) { 'Visible' } else { 'Collapsed' })
    }
    $state.page = $Name.ToLowerInvariant()
}

# The two buttons; an empty text hides one.
function Set-QacButtons([string]$Primary, [string]$Secondary) {
    foreach ($b in @(@('BtnPrimary', $Primary), @('BtnSecondary', $Secondary))) {
        $e = El $b[0]
        if ($b[1]) { $e.Content = $b[1]; $e.Visibility = 'Visible' } else { $e.Visibility = 'Collapsed' }
    }
}

# The last page. $Icon: done, or attention when something is left to do. Things go in a list below.
function Show-QacDone([string]$Icon, [string]$Title, [string]$Text, [string[]]$Things) {
    Show-Page 'Done'
    if (Get-Command New-StatusIcon -ErrorAction SilentlyContinue) { (El 'DoneIcon').Content = New-StatusIcon $Icon 38 }
    (El 'DoneTitle').Text = $Title
    (El 'DoneSub').Text = $Text
    (El 'DoneSub').Visibility = $(if ($Text) { 'Visible' } else { 'Collapsed' })
    (El 'WarnList').Children.Clear()
    (El 'WarnCard').Visibility = $(if ($Things) { 'Visible' } else { 'Collapsed' })
    foreach ($w in $Things) {
        $t = New-Object Windows.Controls.TextBlock
        $t.Text = $w; $t.FontSize = 13; $t.TextWrapping = 'Wrap'; $t.Margin = '0,4,0,0'
        $t.Foreground = (New-Object Windows.Media.BrushConverter).ConvertFromString('#93370D')
        [void](El 'WarnList').Children.Add($t)
    }
}

function Show-QacError([string]$Title, [string]$Message) {
    Show-Page 'Error'
    if (Get-Command New-StatusIcon -ErrorAction SilentlyContinue) { (El 'ErrIcon').Content = New-StatusIcon 'failed' 38 }
    (El 'ErrTitle').Text = $Title
    (El 'ErrText').Text = $Message
    Set-QacButtons 'Try again' 'Close'
    $state.exit = 3
}

# The work runs in the background (Start-QacWork). $Work finds the steps of QacInstallCommon.ps1, the
# values given as $a, and two blocks to pass on: $report shows how far it is, and $stop says whether
# to stop (from when it is first asked, a "Stop copying" button shows). What $Work returns goes to
# $OnDone; its error goes to $OnError, in our own words or else as $ErrorElse.
$sync = [hashtable]::Synchronized(@{ })
$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(150)
$timer.Add_Tick({
    (El 'Bar').Value = $sync.pct
    (El 'WorkStep').Text = $(if ($sync.stop) { 'Stopping' } else { $sync.text })
    if ($sync.done) {
        $timer.Stop()
        if ($sync.error) { & $script:QacOnError $sync.error } else { & $script:QacOnDone $sync.result }
        if ($AutoStart) { $win.Close() }
    } else { Set-QacButtons '' $(if ($sync.canStop -and -not $sync.stop) { 'Stop copying' } else { '' }) }
})

function Start-QacWork([string]$Title, [scriptblock]$Work, [hashtable]$Values, [scriptblock]$OnDone, [scriptblock]$OnError, [string]$ErrorElse) {
    Show-Page 'Working'
    (El 'WorkTitle').Text = $Title
    Set-QacButtons '' ''
    $script:QacOnDone = $OnDone; $script:QacOnError = $OnError
    foreach ($k in 'done', 'canStop', 'stop') { $sync[$k] = $false }
    $sync.pct = 0; $sync.text = 'Starting'; $sync.result = $null; $sync.error = $null
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'MTA'
    $rs.Open()
    $ps = [powershell]::Create()
    $ps.Runspace = $rs
    [void]$ps.AddScript({
        param($common, $work, $a, $sync, $errorElse)
        $ErrorActionPreference = 'Stop'
        try {
            . $common
            $report = { param($pct, $text) $sync.pct = $pct; $sync.text = $text }
            $stop = { $sync.canStop = $true; $sync.stop }
            $sync.result = . ([scriptblock]::Create($work))
        } catch { $sync.error = Get-QacErrorText $_ $errorElse }
        $sync.done = $true
    }).AddArgument((Join-Path $PSScriptRoot 'QacInstallCommon.ps1')).AddArgument([string]$Work).AddArgument($Values).AddArgument($sync).AddArgument($ErrorElse)
    [void]$ps.BeginInvoke()
    $timer.Start()
}

(El 'BtnSecondary').Add_Click({ if ($state.page -ne 'working') { $win.Close() } elseif ($sync.canStop) { $sync.stop = $true } })
$win.Add_Closing({ param($s, $e) if ($state.page -eq 'working') { $e.Cancel = $true } })

# Development: saves the window as a picture (its page is set already) and ends.
function Save-QacPicture([string]$File) {
    $win.Show()
    $win.UpdateLayout()
    $win.Dispatcher.Invoke([Action]{}, 'Background')
    $rtb = New-Object Windows.Media.Imaging.RenderTargetBitmap([int]$win.ActualWidth, [int]$win.ActualHeight, 96, 96, [Windows.Media.PixelFormats]::Pbgra32)
    $rtb.Render($win.Content)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
    $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($rtb))
    $fs = [IO.File]::Create($File)
    $enc.Save($fs); $fs.Close()
    $win.Close()
}
