# Computer Check-Up Kit: the start window on Windows (WPF). "Start Check-Up (Windows).exe" (the stick's Computer Check-Up folder) opens
# it. It offers BEFORE, UPDATE and AFTER; BEFORE and AFTER show the check-up's progress and a
# quick look at what it found, and UPDATE opens the update window. The work itself runs in a
# second PowerShell (Assess-Windows.ps1 -Ui), which reports each step as one line: @@CHECKUP@@
# and a JSON object. This window shows those lines; it reads and changes nothing on the PC.
# Dot-sourced by Assess-Windows.ps1 (PowerShell 3 or later) when it is started with -Start.

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
. ([IO.Path]::Combine($PSScriptRoot, 'WindowParts.ps1'))

$script:StartXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Computer Check-Up" Width="1000" Height="780" MinWidth="820" MinHeight="600"
        WindowStartupLocation="CenterScreen" Background="#F4F5F7"
        FontFamily="Segoe UI Variable Text, Segoe UI" FontSize="13" Foreground="#101828"
        UseLayoutRounding="True" SnapsToDevicePixels="True">
  <Window.Resources>
    <Style x:Key="Card" TargetType="Border">
      <Setter Property="Background" Value="White"/>
      <Setter Property="CornerRadius" Value="12"/>
      <Setter Property="BorderBrush" Value="#E4E7EC"/>
      <Setter Property="BorderThickness" Value="1"/>
    </Style>
    <Style x:Key="Choice" TargetType="RadioButton">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="B" CornerRadius="12" Background="White" BorderBrush="#E4E7EC" BorderThickness="2" Padding="18,16,18,14">
              <ContentPresenter/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="#B2CCFF"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="#84ADFF"/></Trigger>
              <Trigger Property="IsChecked" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="#2563EB"/><Setter TargetName="B" Property="Background" Value="#F5F8FF"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Background" Value="#F9FAFB"/><Setter TargetName="B" Property="BorderBrush" Value="#EAECF0"/><Setter Property="Cursor" Value="Arrow"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Primary" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="B" CornerRadius="8" Background="#2563EB" Padding="22,10" MinWidth="128">
              <ContentPresenter HorizontalAlignment="Center" TextElement.Foreground="White" TextElement.FontWeight="SemiBold" TextElement.FontSize="13.5"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="#1D4ED8"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="B" Property="Background" Value="#1D4ED8"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="B" Property="Background" Value="#1E40AF"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Background" Value="#B2CCFF"/><Setter Property="Cursor" Value="Arrow"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Secondary" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="B" CornerRadius="8" Background="White" BorderBrush="#D0D5DD" BorderThickness="1" Padding="20,9" MinWidth="110">
              <ContentPresenter HorizontalAlignment="Center" TextElement.Foreground="#344054" TextElement.FontWeight="SemiBold" TextElement.FontSize="13.5"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="#F9FAFB"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="#84ADFF"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="B" Property="Background" Value="#F2F4F7"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Field" TargetType="TextBox">
      <Setter Property="FontSize" Value="13.5"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="TextBox">
            <Border x:Name="B" CornerRadius="8" Background="White" BorderBrush="#D0D5DD" BorderThickness="1" Padding="11,8">
              <Grid>
                <ScrollViewer x:Name="PART_ContentHost" VerticalAlignment="Top"/>
                <TextBlock x:Name="Ph" Text="{TemplateBinding Tag}" Foreground="#98A2B3" Margin="2,0,0,0" IsHitTestVisible="False" Visibility="Collapsed" VerticalAlignment="Top" TextWrapping="Wrap"/>
              </Grid>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="Text" Value=""><Setter TargetName="Ph" Property="Visibility" Value="Visible"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="#2563EB"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- Scroll bars: whenever a page or list needs one it shows, never hidden or faded: a grey
         track with a darker handle (at least 3:1 against the track). Clicking the track pages. -->
    <Style x:Key="ScrollPage" TargetType="RepeatButton">
      <Setter Property="Focusable" Value="False"/>
      <Setter Property="IsTabStop" Value="False"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RepeatButton"><Border Background="Transparent"/></ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="ScrollBar">
      <Setter Property="Width" Value="14"/>
      <Setter Property="MinWidth" Value="14"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ScrollBar">
            <Grid Background="Transparent">
              <Border x:Name="Trough" Background="#E4E7EC" CornerRadius="4" Margin="3,2"/>
              <Track x:Name="PART_Track" IsDirectionReversed="True" Margin="3,2">
                <Track.DecreaseRepeatButton><RepeatButton Style="{StaticResource ScrollPage}" Command="ScrollBar.PageUpCommand"/></Track.DecreaseRepeatButton>
                <Track.IncreaseRepeatButton><RepeatButton Style="{StaticResource ScrollPage}" Command="ScrollBar.PageDownCommand"/></Track.IncreaseRepeatButton>
                <Track.Thumb>
                  <Thumb>
                    <Thumb.Template>
                      <ControlTemplate TargetType="Thumb">
                        <Border x:Name="Handle" CornerRadius="4" Background="#707A8A"/>
                        <ControlTemplate.Triggers>
                          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Handle" Property="Background" Value="#535C6B"/></Trigger>
                          <Trigger Property="IsDragging" Value="True"><Setter TargetName="Handle" Property="Background" Value="#3F4754"/></Trigger>
                        </ControlTemplate.Triggers>
                      </ControlTemplate>
                    </Thumb.Template>
                  </Thumb>
                </Track.Thumb>
              </Track>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="Orientation" Value="Horizontal">
                <Setter TargetName="PART_Track" Property="IsDirectionReversed" Value="False"/>
                <Setter TargetName="PART_Track" Property="Margin" Value="2,3"/>
                <Setter TargetName="Trough" Property="Margin" Value="2,3"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
      <Style.Triggers>
        <Trigger Property="Orientation" Value="Horizontal">
          <Setter Property="Width" Value="Auto"/>
          <Setter Property="MinWidth" Value="0"/>
          <Setter Property="Height" Value="14"/>
          <Setter Property="MinHeight" Value="14"/>
        </Trigger>
      </Style.Triggers>
    </Style>
  </Window.Resources>

  <Grid x:Name="Root" Background="#F4F5F7">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>

    <Border Grid.Row="0" Background="White" BorderBrush="#E4E7EC" BorderThickness="0,0,0,1" Padding="28,18">
      <Grid>
        <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
        <Border Width="44" Height="44" CornerRadius="12">
          <Border.Background>
            <LinearGradientBrush StartPoint="0,0" EndPoint="1,1"><GradientStop Color="#3B82F6" Offset="0"/><GradientStop Color="#1D4ED8" Offset="1"/></LinearGradientBrush>
          </Border.Background>
          <TextBlock Text="&#xE9D9;" FontFamily="Segoe MDL2 Assets" FontSize="20" Foreground="White" HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </Border>
        <StackPanel Grid.Column="1" Margin="14,0,0,0" VerticalAlignment="Center">
          <TextBlock Text="Computer Check-Up" FontSize="20" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI"/>
          <TextBlock x:Name="HeadSub" Foreground="#667085" Margin="0,1,0,0" TextTrimming="CharacterEllipsis"/>
        </StackPanel>
      </Grid>
    </Border>

    <Grid Grid.Row="1">
      <ScrollViewer x:Name="ChooseScreen" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
        <StackPanel MaxWidth="900" Margin="28,22,28,24">
          <Border x:Name="AdminNote" Visibility="Collapsed" Background="#FFFAEB" BorderBrush="#FEDF89" BorderThickness="1" CornerRadius="10" Padding="16,12" Margin="0,0,0,18">
            <Grid>
              <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
              <TextBlock Text="&#xE7BA;" FontFamily="Segoe MDL2 Assets" FontSize="16" Foreground="#B54708" Margin="0,1,12,0"/>
              <TextBlock Grid.Column="1" TextWrapping="Wrap" Foreground="#93370D" Text="Windows did not give administrator permission, so a few checks will be skipped and Update and clean up is turned off. To fix this, close this window, open Start Check-Up again and click Yes when Windows asks."/>
            </Grid>
          </Border>
          <Border x:Name="OfflineNote" Visibility="Collapsed" Background="#FFFAEB" BorderBrush="#FEDF89" BorderThickness="1" CornerRadius="10" Padding="16,12" Margin="0,0,0,18">
            <Grid>
              <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
              <TextBlock Text="&#xE7BA;" FontFamily="Segoe MDL2 Assets" FontSize="16" Foreground="#B54708" Margin="0,1,12,0"/>
              <StackPanel Grid.Column="1">
                <TextBlock Text="This PC is not connected to the internet" FontWeight="SemiBold" Foreground="#93370D"/>
                <TextBlock TextWrapping="Wrap" Foreground="#93370D" Margin="0,2,0,0" Text="Connect to Wi-Fi first (click the network icon at the bottom right of the screen)."/>
              </StackPanel>
            </Grid>
          </Border>
          <TextBlock Text="What would you like to do?" FontSize="20" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI"/>
          <TextBlock x:Name="StatusText" Foreground="#475467" FontSize="13.5" Margin="0,4,0,0" TextWrapping="Wrap"/>
          <UniformGrid Columns="3" Margin="0,18,0,0">
            <RadioButton x:Name="ChoicePre" GroupName="phase" Style="{StaticResource Choice}" Margin="0,0,8,0"/>
            <RadioButton x:Name="ChoiceUpdate" GroupName="phase" Style="{StaticResource Choice}" Margin="4,0,4,0"/>
            <RadioButton x:Name="ChoicePost" GroupName="phase" Style="{StaticResource Choice}" Margin="8,0,0,0"/>
          </UniformGrid>

          <Border x:Name="DetailsCard" Style="{StaticResource Card}" Padding="22,18,22,20" Margin="0,16,0,0">
            <StackPanel>
              <TextBlock FontSize="15" FontWeight="SemiBold">For the report<Run Text="   Optional, and kept on the stick for next time" FontSize="13" FontWeight="Normal" Foreground="#667085"/></TextBlock>
              <Grid Margin="0,12,0,0">
                <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="16"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                <StackPanel>
                  <TextBlock Text="Owner's name" FontWeight="SemiBold" Foreground="#344054"/>
                  <TextBox x:Name="OwnerBox" Style="{StaticResource Field}" Tag="For example: Pat Smith" Margin="0,6,0,0" MaxLength="80"/>
                </StackPanel>
                <StackPanel Grid.Column="2">
                  <TextBlock Text="Nickname for this PC" FontWeight="SemiBold" Foreground="#344054"/>
                  <TextBox x:Name="NickBox" Style="{StaticResource Field}" Tag="For example: Pat's laptop" Margin="0,6,0,0" MaxLength="80"/>
                </StackPanel>
              </Grid>
              <StackPanel x:Name="NotesPanel" Margin="0,16,0,0">
                <TextBlock Text="Other work you did (optional)" FontWeight="SemiBold" Foreground="#344054"/>
                <TextBlock Text="Only things a scan can't see, one per line. Updates, removed programs and changed settings are found by comparing with BEFORE." Foreground="#667085" Margin="0,2,0,0" TextWrapping="Wrap"/>
                <TextBox x:Name="NotesBox" Style="{StaticResource Field}" Tag="For example: Cleaned the fans" Margin="0,8,0,0" Height="78" AcceptsReturn="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto" MaxLength="2000"/>
              </StackPanel>
              <Border x:Name="AgainNote" Visibility="Collapsed" Background="#F9FAFB" BorderBrush="#EAECF0" BorderThickness="1" CornerRadius="8" Padding="14,10" Margin="0,16,0,0">
                <Grid>
                  <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                  <TextBlock Text="&#xE946;" FontFamily="Segoe MDL2 Assets" FontSize="14" Foreground="#475467" Margin="0,2,10,0"/>
                  <TextBlock x:Name="AgainText" Grid.Column="1" TextWrapping="Wrap" Foreground="#475467"/>
                </Grid>
              </Border>
            </StackPanel>
          </Border>

          <Border x:Name="UpdateCard" Style="{StaticResource Card}" Padding="22,18,22,20" Margin="0,16,0,0" Visibility="Collapsed">
            <StackPanel>
              <TextBlock Text="What happens next" FontSize="15" FontWeight="SemiBold"/>
              <StackPanel x:Name="UpdateSteps" Margin="0,10,0,0"/>
            </StackPanel>
          </Border>
        </StackPanel>
      </ScrollViewer>

      <ScrollViewer x:Name="WorkScreen" Visibility="Collapsed" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
        <StackPanel MaxWidth="780" Margin="28,30,28,28">
          <Grid>
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <Grid x:Name="BigIcon" Width="60" Height="60" VerticalAlignment="Top"/>
            <StackPanel Grid.Column="1" Margin="18,2,0,0" VerticalAlignment="Center">
              <TextBlock x:Name="WorkTitle" FontSize="24" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI" TextWrapping="Wrap"/>
              <TextBlock x:Name="WorkSub" Foreground="#667085" Margin="0,4,0,0" TextWrapping="Wrap" FontSize="13.5"/>
            </StackPanel>
          </Grid>
          <StackPanel x:Name="BarPanel">
            <Grid x:Name="OverallBox" Height="8" Margin="0,24,0,0">
              <Border CornerRadius="4" Background="#EAECF0"/>
              <Border x:Name="OverallFill" CornerRadius="4" Background="#2563EB" HorizontalAlignment="Left" Width="0"/>
            </Grid>
            <TextBlock x:Name="OverallText" Foreground="#667085" Margin="0,8,0,0" FontSize="12.5"/>
          </StackPanel>
          <Border x:Name="WarnBox" Visibility="Collapsed" Margin="0,18,0,0" Background="#FFFAEB" BorderBrush="#FEDF89" BorderThickness="1" CornerRadius="12" Padding="18,14">
            <Grid>
              <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
              <TextBlock Text="&#xE7BA;" FontFamily="Segoe MDL2 Assets" FontSize="16" Foreground="#B54708" Margin="0,1,12,0"/>
              <TextBlock x:Name="WarnText" Grid.Column="1" TextWrapping="Wrap" Foreground="#93370D"/>
            </Grid>
          </Border>
          <Border x:Name="NextBox" Visibility="Collapsed" Margin="0,18,0,0" Background="#EFF4FF" BorderBrush="#D1E0FF" BorderThickness="1" CornerRadius="12" Padding="18,14">
            <Grid>
              <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
              <TextBlock Text="&#xE946;" FontFamily="Segoe MDL2 Assets" FontSize="16" Foreground="#1D4ED8" Margin="0,1,12,0"/>
              <StackPanel Grid.Column="1">
                <TextBlock Text="Next step" FontWeight="SemiBold" Foreground="#1D4ED8"/>
                <TextBlock x:Name="NextText" TextWrapping="Wrap" Foreground="#1E3A8A" Margin="0,2,0,0"/>
              </StackPanel>
            </Grid>
          </Border>
          <Border x:Name="ListCard" Style="{StaticResource Card}" Margin="0,18,0,0" ClipToBounds="True">
            <StackPanel>
              <TextBlock x:Name="ListTitle" FontSize="15" FontWeight="SemiBold" Margin="20,16,20,4" Visibility="Collapsed"/>
              <StackPanel x:Name="ListRows"/>
            </StackPanel>
          </Border>
          <TextBlock x:Name="SavedIn" Foreground="#667085" FontSize="12.5" Margin="2,14,0,0" TextWrapping="Wrap" Visibility="Collapsed"/>
        </StackPanel>
      </ScrollViewer>
    </Grid>

    <Border Grid.Row="2" Background="White" BorderBrush="#E4E7EC" BorderThickness="0,1,0,0" Padding="28,14">
      <Grid>
        <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
        <TextBlock x:Name="Summary" VerticalAlignment="Center" Foreground="#475467" FontSize="13.5" TextWrapping="Wrap" Margin="0,0,16,0"/>
        <StackPanel Grid.Column="1" Orientation="Horizontal">
          <Button x:Name="BtnClose" Style="{StaticResource Secondary}" Content="Close" Margin="0,0,10,0"/>
          <Button x:Name="BtnSecond" Style="{StaticResource Secondary}" Margin="0,0,10,0" Visibility="Collapsed"/>
          <Button x:Name="BtnMain" Style="{StaticResource Primary}" Content="Start"/>
        </StackPanel>
      </Grid>
    </Border>

    <Grid x:Name="Overlay" Grid.RowSpan="3" Background="#66101828" Visibility="Collapsed">
      <Border Background="White" CornerRadius="12" Width="500" VerticalAlignment="Center" HorizontalAlignment="Center" Padding="26,24">
        <Border.Effect><DropShadowEffect BlurRadius="34" ShadowDepth="8" Direction="270" Opacity="0.22"/></Border.Effect>
        <StackPanel>
          <TextBlock x:Name="DlgTitle" FontSize="18" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI" TextWrapping="Wrap"/>
          <TextBlock x:Name="DlgText" Foreground="#475467" TextWrapping="Wrap" Margin="0,10,0,0" FontSize="13.5"/>
          <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,22,0,0">
            <Button x:Name="DlgNo" Style="{StaticResource Secondary}" Content="Go back" Margin="0,0,10,0"/>
            <Button x:Name="DlgYes" Style="{StaticResource Primary}" Content="OK"/>
          </StackPanel>
        </StackPanel>
      </Border>
    </Grid>
  </Grid>
</Window>
'@

# What each part of the check-up is called in the window. A step the window does not know is
# shown under the group that is running.
$script:ScanGroups = @(
    @{ title = 'This PC'; steps = @('Computer', 'Windows version', 'Activation', 'Storage', 'Battery') },
    @{ title = 'Windows updates'; steps = @('Update history', 'Update settings', 'Waiting updates') },
    @{ title = 'Security'; steps = @('Antivirus', 'Firewall', 'Encryption', 'Secure Boot and TPM', 'Sign-in and sharing settings', 'User accounts') },
    @{ title = 'Programs'; steps = @('Installed programs', 'Web browsers', 'Startup programs', 'Browser extensions', 'Program updates') },
    @{ title = 'Network and backup'; steps = @('Network settings', 'Network connection', 'Backup', 'Windows 11 readiness') },
    @{ title = 'Saving the check-up'; steps = @('Saving') }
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
    'Windows 11 readiness' = 'Checking whether the PC can run Windows 11'
    'Saving' = 'Saving the check-up'
}

# ------------------------------------------------------------------ helpers --

# "2026-12-13 0941" (a visit folder) as a local date and time.
function ConvertFrom-VisitName([string]$Name) {
    $m = [regex]::Match($Name, '^(\d{4})-(\d\d)-(\d\d) (\d\d)(\d\d)')
    if (-not $m.Success) { return $null }
    try { return New-Object DateTime([int]$m.Groups[1].Value, [int]$m.Groups[2].Value, [int]$m.Groups[3].Value, [int]$m.Groups[4].Value, [int]$m.Groups[5].Value, 0) } catch { return $null }
}

function Format-When($When, [switch]$Long) {
    if (-not $When) { return '' }
    $c = [Globalization.CultureInfo]::GetCultureInfo('en-US')
    $time = $When.ToString('h:mm tt', $c)
    if ($When.Date -eq (Get-Date).Date) { return 'today at ' + $time }
    if ($When.Date -eq (Get-Date).Date.AddDays(-1)) { return 'yesterday at ' + $time }
    if ($Long) { return $When.ToString('dddd, MMMM d', $c) + ' at ' + $time }
    return $When.ToString('MMM d', $c) + ', ' + $time
}

function Format-Elapsed([TimeSpan]$T) {
    $s = [int][Math]::Floor($T.TotalSeconds)
    if ($s -lt 60) { return "$s seconds" }
    $m = [int][Math]::Floor($s / 60)
    $rest = $s % 60
    $mw = 'minutes'; if ($m -eq 1) { $mw = 'minute' }
    if ($rest -eq 0) { return "$m $mw" }
    return "$m $mw $rest seconds"
}

# A big round icon for the top of the progress and result screens.
function Set-BigIcon([string]$State, [string]$Glyph = '') {
    $S = $script:SW
    $S.BigIcon.Children.Clear()
    if ($Glyph) {
        $e = New-Object Windows.Shapes.Ellipse
        $e.Width = 54; $e.Height = 54
        $e.Fill = Get-Brush '#EFF4FF'
        [void]$S.BigIcon.Children.Add($e)
        [void]$S.BigIcon.Children.Add((New-Glyph $Glyph 22 '#1D4ED8'))
        return
    }
    [void]$S.BigIcon.Children.Add((New-StatusIcon $State 54))
}

function Set-Bar([double]$Fraction) {
    $S = $script:SW
    $S.frac = $Fraction
    $w = $S.OverallBox.ActualWidth * $Fraction
    if ($w -gt 0 -and $w -lt 8) { $w = 8 }
    $S.OverallFill.Width = $w
}

function Set-Buttons([string]$Main, [string]$Second, [bool]$Close = $true) {
    $S = $script:SW
    if ($Main) { $S.BtnMain.Content = $Main; $S.BtnMain.Visibility = 'Visible' } else { $S.BtnMain.Visibility = 'Collapsed' }
    if ($Second) { $S.BtnSecond.Content = $Second; $S.BtnSecond.Visibility = 'Visible' } else { $S.BtnSecond.Visibility = 'Collapsed' }
    if ($Close) { $S.BtnClose.Visibility = 'Visible' } else { $S.BtnClose.Visibility = 'Collapsed' }
}

function Show-Dialog([string]$Title, [string]$Text, [string]$YesText, [string]$NoText, [string]$Mode) {
    $S = $script:SW
    $S.DlgTitle.Text = $Title
    $S.DlgText.Text = $Text
    $S.DlgYes.Content = $YesText
    if ($NoText) { $S.DlgNo.Content = $NoText; $S.DlgNo.Visibility = 'Visible' } else { $S.DlgNo.Visibility = 'Collapsed' }
    $S.dialogMode = $Mode
    $S.Overlay.Visibility = 'Visible'
    [void]$S.DlgYes.Focus()
}

# One choice card: icon, step label, title, what it does, and a status line at the bottom.
function Set-ChoiceContent($Radio, [string]$Glyph, [string]$Tint, [string]$TintBg, [string]$Step, [string]$Title, [string]$Text) {
    $g = New-Object Windows.Controls.Grid
    foreach ($h in @('Auto', '*', 'Auto')) { $rd = New-Object Windows.Controls.RowDefinition; $rd.Height = $h; $g.RowDefinitions.Add($rd) }
    # The top: a tinted icon, and next to it the step (with "Next step" on the right) and the title.
    $top = New-Object Windows.Controls.Grid
    $tc0 = New-Object Windows.Controls.ColumnDefinition; $tc0.Width = 'Auto'
    $tc1 = New-Object Windows.Controls.ColumnDefinition; $tc1.Width = '*'
    $top.ColumnDefinitions.Add($tc0); $top.ColumnDefinitions.Add($tc1)
    $tile = New-Object Windows.Controls.Border
    $tile.Width = 40; $tile.Height = 40; $tile.CornerRadius = 10
    $tile.Background = Get-Brush $TintBg
    $tile.VerticalAlignment = 'Top'
    $tile.Child = New-Glyph $Glyph 17 $Tint
    [void]$top.Children.Add($tile)
    $right = New-Object Windows.Controls.Grid
    $right.Margin = '12,0,0,0'
    [Windows.Controls.Grid]::SetColumn($right, 1)
    # A fixed height, so the titles line up whether or not "Next step" is shown.
    $rr0 = New-Object Windows.Controls.RowDefinition; $rr0.Height = '20'
    $rr1 = New-Object Windows.Controls.RowDefinition; $rr1.Height = 'Auto'
    $right.RowDefinitions.Add($rr0); $right.RowDefinitions.Add($rr1)
    $st = New-Text $Step 11.5 '#667085' 'SemiBold'
    $st.VerticalAlignment = 'Center'
    [void]$right.Children.Add($st)
    $badge = New-Object Windows.Controls.Border
    $badge.CornerRadius = 10
    $badge.Background = Get-Brush '#2563EB'
    $badge.Padding = '9,1,9,2'
    $badge.HorizontalAlignment = 'Right'
    $badge.VerticalAlignment = 'Center'
    $badge.Visibility = 'Collapsed'
    $badge.Child = New-Text 'Next step' 11.5 '#FFFFFF' 'SemiBold'
    [void]$right.Children.Add($badge)
    $t = New-Text $Title 17 '#101828' 'SemiBold'
    $t.Margin = '0,1,0,0'
    $t.TextWrapping = 'Wrap'
    [Windows.Controls.Grid]::SetRow($t, 1)
    [void]$right.Children.Add($t)
    [void]$top.Children.Add($right)
    [void]$g.Children.Add($top)
    $d = New-Text $Text 13 '#475467'
    $d.Margin = '0,12,0,0'
    $d.TextWrapping = 'Wrap'
    [Windows.Controls.Grid]::SetRow($d, 1)
    [void]$g.Children.Add($d)
    $note = New-Object Windows.Controls.StackPanel
    $note.Orientation = 'Horizontal'
    $note.Margin = '0,12,0,0'
    [Windows.Controls.Grid]::SetRow($note, 2)
    [void]$g.Children.Add($note)
    $Radio.Content = $g
    return @{ radio = $Radio; badge = $badge; note = $note; title = $t; text = $d; tile = $tile }
}

function Set-ChoiceNote($Card, [string]$Kind, [string]$Text) {
    $Card.note.Children.Clear()
    if (-not $Text) { $Card.note.Visibility = 'Collapsed'; return }
    $Card.note.Visibility = 'Visible'
    $color = '#067647'; $glyph = 'E73E'
    if ($Kind -eq 'blocked') { $color = '#B54708'; $glyph = 'E72E' }
    if ($Kind -eq 'warn') { $color = '#B54708'; $glyph = 'E7BA' }
    $i = New-Glyph $glyph 12 $color
    $i.Margin = '0,1,7,0'
    $i.VerticalAlignment = 'Top'
    [void]$Card.note.Children.Add($i)
    $t = New-Text $Text 12.5 $color 'SemiBold'
    $t.TextWrapping = 'Wrap'
    $t.MaxWidth = 230
    [void]$Card.note.Children.Add($t)
}

# A row in the progress or result list: a status circle or colored dot, a title and a detail.
function New-ListRow([string]$State, [string]$Title, [string]$Detail, [bool]$First, [string]$Value = '', [string]$Tone = '') {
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
    $text = New-Object Windows.Controls.StackPanel
    $text.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($text, 1)
    if ($Value -or $Tone) {
        # A fact: a colored dot, the label on the left and the value next to it.
        $row.Padding = '20,10,20,10'
        $dot = New-Object Windows.Shapes.Ellipse
        $dot.Width = 10; $dot.Height = 10
        $dot.Margin = '0,5,0,0'
        $dot.VerticalAlignment = 'Top'
        $dot.HorizontalAlignment = 'Left'
        $fill = '#98A2B3'
        if ($Tone -eq 'good') { $fill = '#12B76A' } elseif ($Tone -eq 'warn') { $fill = '#F79009' }
        $dot.Fill = Get-Brush $fill
        [void]$iconBox.Children.Add($dot)
        $iconBox.Width = 14
        $line = New-Object Windows.Controls.Grid
        $l0 = New-Object Windows.Controls.ColumnDefinition; $l0.Width = '190'
        $l1 = New-Object Windows.Controls.ColumnDefinition; $l1.Width = '*'
        $line.ColumnDefinitions.Add($l0); $line.ColumnDefinitions.Add($l1)
        $lt = New-Text $Title 13.5 '#475467'
        $lt.TextWrapping = 'Wrap'
        [void]$line.Children.Add($lt)
        $vt = New-Text $Value 13.5 '#101828' 'SemiBold'
        $vt.TextWrapping = 'Wrap'
        [Windows.Controls.Grid]::SetColumn($vt, 1)
        [void]$line.Children.Add($vt)
        [void]$text.Children.Add($line)
    } else {
        [void]$iconBox.Children.Add((New-StatusIcon $State 22))
        $t = New-Text $Title 14 '#101828' 'SemiBold'
        $t.TextWrapping = 'Wrap'
        [void]$text.Children.Add($t)
        if ($Detail) {
            $color = '#667085'
            if ($State -eq 'running') { $color = '#1D4ED8' }
            $d = New-Text $Detail 12.5 $color
            $d.TextWrapping = 'Wrap'
            $d.Margin = '0,2,0,0'
            [void]$text.Children.Add($d)
        }
    }
    [void]$g.Children.Add($iconBox)
    [void]$g.Children.Add($text)
    $row.Child = $g
    return $row
}

# ----------------------------------------------------------------- internet --

# A 5-second request to Microsoft's connection test page (tests point CHECKUP_NET_URL elsewhere).
function New-NetCheck {
    $url = 'http://www.msftconnecttest.com/connecttest.txt'
    if ($env:CHECKUP_NET_URL) { $url = $env:CHECKUP_NET_URL }
    $job = @{ client = $null; task = $null; until = (Get-Date).AddSeconds(5) }
    try {
        $job.client = New-Object Net.WebClient
        $job.task = $job.client.DownloadStringTaskAsync([Uri]$url)
    } catch {}
    return $job
}

# $null while still waiting; $true or $false once it is known.
function Get-NetAnswer($Job) {
    if (-not $Job.task) { return $false }
    if (-not $Job.task.IsCompleted) {
        if ((Get-Date) -lt $Job.until) { return $null }
        try { $Job.client.CancelAsync() } catch {}
        return $false
    }
    $ok = $false
    try { $ok = (-not $Job.task.IsFaulted) -and (-not $Job.task.IsCanceled) -and ("$($Job.task.Result)".Trim() -eq 'Microsoft Connect Test') } catch {}
    try { $Job.client.Dispose() } catch {}
    return $ok
}

function Set-OfflineNote([bool]$Online) {
    $S = $script:SW
    if ($Online) { $S.OfflineNote.Visibility = 'Collapsed' } else { $S.OfflineNote.Visibility = 'Visible' }
}

# The banner on the first screen; while offline it looks again every few seconds.
function Start-BannerCheck {
    $S = $script:SW
    if ($S.state.Preview -or $S.banner) { return }
    $S.bannerNext = $null
    $S.banner = New-NetCheck
    $S.netTimer.Start()
}

# Before BEFORE, AFTER and UPDATE: is the internet there?
function Request-Start([string]$Phase) {
    $S = $script:SW
    if ($S.netStart) { return }
    $S.netStart = New-NetCheck
    $S.netStart.phase = $Phase
    $S.netStart.mode = $S.mode
    $S.netStart.summary = $S.Summary.Text
    $S.mode = 'netcheck'
    $S.Summary.Text = 'Checking the internet connection...'
    $S.ChooseScreen.IsEnabled = $false
    $S.BtnMain.IsEnabled = $false
    $S.BtnSecond.IsEnabled = $false
    $S.netTimer.Start()
}

function Watch-Net {
    $S = $script:SW
    if ($S.netStart) {
        $ok = Get-NetAnswer $S.netStart
        if ($null -ne $ok) { Complete-NetStart $ok }
    }
    if ($S.banner) {
        $ok = Get-NetAnswer $S.banner
        if ($null -ne $ok) {
            $S.banner = $null
            Set-OfflineNote $ok
            if (-not $ok) { $S.bannerNext = (Get-Date).AddSeconds(8) }
        }
    } elseif ($S.bannerNext -and (Get-Date) -ge $S.bannerNext -and $S.mode -eq 'choose') { Start-BannerCheck }
    if (-not $S.netStart -and -not $S.banner -and -not $S.bannerNext) { $S.netTimer.Stop() }
}

function Complete-NetStart([bool]$Online) {
    $S = $script:SW
    $job = $S.netStart
    $S.netStart = $null
    $S.mode = $job.mode
    $S.Summary.Text = $job.summary
    $S.ChooseScreen.IsEnabled = $true
    $S.BtnMain.IsEnabled = $true
    $S.BtnSecond.IsEnabled = $true
    Set-OfflineNote $Online
    if ($Online) { Start-Phase $job.phase } else { Show-OfflineDialog $job.phase }
}

function Show-OfflineDialog([string]$Phase) {
    $S = $script:SW
    $S.offlinePhase = $Phase
    $title = 'This PC is not connected to the internet'
    if ($Phase -eq 'update') {
        Show-Dialog $title 'Updates need the internet. Connect to Wi-Fi first (click the network icon at the bottom right of the screen), then press Check again.' 'Check again' 'Cancel' 'offline'
    } else {
        Show-Dialog $title 'The check-up still works, but without the internet it can''t look for system and program updates. Connect to Wi-Fi first (click the network icon at the bottom right of the screen), then press Check again.' 'Check again' 'Continue without internet' 'offline'
    }
}

function Start-Phase([string]$Phase) {
    $S = $script:SW
    $S.phase = $Phase
    if ($Phase -eq 'update') { Start-Update } else { Start-Scan }
}

# -------------------------------------------------------- how the update went --

# The latest run in a visit's update.json, or $null. A run that only repaired winget, before
# anything was chosen, is not an update step.
function Read-UpdateRun([string]$Visit) {
    $file = [IO.Path]::Combine($Visit, 'update.json')
    if (-not [IO.File]::Exists($file)) { return $null }
    $data = $null
    try { $data = [IO.File]::ReadAllText($file) | ConvertFrom-Json } catch { return $null }
    $runs = @(@($data.runs) | Where-Object {
            $_ -and (@(@($_.programs) | Where-Object { $_ }).Count -gt 0 -or @(@($_.steps) | Where-Object { $_ -and $_.key -ne 'winget' }).Count -gt 0)
        })
    if ($runs.Count -eq 0) { return $null }
    return $runs[$runs.Count - 1]
}

function ConvertFrom-RunTime($Value) {
    if (-not $Value) { return $null }
    if ($Value -is [DateTime]) { return $Value.ToLocalTime() }
    try { return [DateTime]::Parse("$Value", [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind).ToLocalTime() } catch { return $null }
}

# kind: 'done' (all worked), 'failed' (something did not work) or 'stopped' (nothing finished).
# The restore point alone is a safety net, not a change.
function Get-UpdateOutcome($Run) {
    $names = @{ 'restore-point' = 'Restore point (the safety net)'; 'windows-updates' = 'Windows updates'; 'office' = 'Office updates'; 'drivers' = 'Driver and firmware updates'; 'win11' = 'Windows 11 setup'; 'winget' = 'Microsoft''s app installer' }
    $failed = @()
    $finished = 0
    foreach ($s in @($Run.steps)) {
        if (-not $s) { continue }
        if ($s.state -eq 'failed' -or $s.state -eq 'attention') {
            $t = $names["$($s.key)"]; if (-not $t) { $t = "$($s.key)" }
            $failed += @{ title = $t; detail = "$($s.message)"; state = "$($s.state)" }
        } elseif (($s.state -eq 'done' -or $s.state -eq 'started') -and $s.key -ne 'restore-point' -and $s.key -ne 'winget') { $finished++ }
    }
    foreach ($p in @($Run.programs)) {
        if (-not $p) { continue }
        if ($p.result -eq 'failed') {
            $verb = 'Update '; if ($p.action -eq 'remove') { $verb = 'Remove ' } elseif ($p.action -eq 'ignore') { $verb = '' }
            $failed += @{ title = $verb + "$($p.name)"; detail = "$($p.message)"; state = 'failed' }
        } elseif (($p.result -eq 'done' -or $p.result -eq 'not-needed') -and $p.action -ne 'ignore') { $finished++ }
    }
    $kind = 'stopped'
    if ($failed.Count -gt 0) { $kind = 'failed' } elseif ($finished -gt 0) { $kind = 'done' }
    return @{ kind = $kind; failed = $failed }
}

function Get-FailedWords([int]$Count) {
    if ($Count -eq 1) { return '1 thing did not work' }
    return "$Count things did not work"
}

# ------------------------------------------------------------------- state --

# What is on the stick for this PC now: the latest visit and what has been done in it.
function Update-VisitState {
    $S = $script:SW
    $st = $S.state
    $visit = $null
    if ([IO.Directory]::Exists($st.Case)) {
        $dirs = @([IO.Directory]::GetDirectories($st.Case))
        [Array]::Sort($dirs, [StringComparer]::Ordinal)
        foreach ($v in $dirs) { if ([IO.File]::Exists([IO.Path]::Combine($v, 'before.json'))) { $visit = $v } }
    }
    $S.visit = $visit
    $S.beforeAt = $null; $S.updateAt = $null; $S.afterAt = $null; $S.update = $null
    if ($visit) {
        $S.beforeAt = ConvertFrom-VisitName ([IO.Path]::GetFileName($visit))
        $u = [IO.Path]::Combine($visit, 'update.json')
        $a = [IO.Path]::Combine($visit, 'after.json')
        $run = Read-UpdateRun $visit
        if ($run) {
            $S.update = Get-UpdateOutcome $run
            $S.updateAt = ConvertFrom-RunTime $run.finishedAt
            if (-not $S.updateAt) { $S.updateAt = [IO.File]::GetLastWriteTime($u) }
        }
        if ([IO.File]::Exists($a)) { $S.afterAt = [IO.File]::GetLastWriteTime($a) }
    }
}

function Show-ChooseScreen([string]$Select = '') {
    $S = $script:SW
    $st = $S.state
    Update-VisitState
    $S.mode = 'choose'
    $S.WorkScreen.Visibility = 'Collapsed'
    $S.ChooseScreen.Visibility = 'Visible'
    $S.ChooseScreen.ScrollToTop()
    if (-not $st.IsAdmin) { $S.AdminNote.Visibility = 'Visible' }
    Start-BannerCheck

    $who = 'This PC'
    if ($S.NickBox.Text.Trim()) { $who = $S.NickBox.Text.Trim() }
    if ($S.visit) {
        $line = $who + ' has a BEFORE check-up from ' + (Format-When $S.beforeAt -Long) + '.'
        # The update step counts as the latest thing when it ran after the last AFTER check-up.
        $updLatest = $S.update -and (-not $S.afterAt -or $S.updateAt -gt $S.afterAt)
        if ($updLatest -and $S.update.kind -eq 'failed') { $line += ' The update step finished, but ' + (Get-FailedWords $S.update.failed.Count) + '.' }
        elseif ($S.afterAt) { $line += ' AFTER was last done ' + (Format-When $S.afterAt) + '.' }
        elseif ($S.update -and $S.update.kind -eq 'stopped') { $line += ' The update step was stopped: nothing was changed.' }
        elseif ($S.update) { $line += ' The update step has been done.' }
        # Said once: after a new BEFORE it is no longer that visit.
        if ($st.Restored -and -not $S.restoredShown) { $line += ' (It was missing from the stick, so it was put back from the copy kept on this PC.)'; $S.restoredShown = $true }
        $S.StatusText.Text = $line
    } else {
        $S.StatusText.Text = 'There is no check-up of this PC on this stick yet. Start with BEFORE, before you change anything.'
    }

    # Which choices can be used now, and which one is next.
    $blockUpdate = ''
    if (-not $st.IsAdmin) { $blockUpdate = 'Needs administrator permission. Close this window and open Start Check-Up again, then press Yes when Windows asks for permission.' }
    elseif (-not $S.visit) { $blockUpdate = 'Do BEFORE first' }
    elseif (-not $st.CanUpdate) { $blockUpdate = 'Needs Windows 10 or 11' }
    $S.cards.pre.radio.IsEnabled = $true
    $S.cards.update.radio.IsEnabled = -not $blockUpdate
    $S.cards.post.radio.IsEnabled = [bool]$S.visit
    if ($S.visit) { Set-ChoiceNote $S.cards.pre 'done' ('Done ' + (Format-When $S.beforeAt)) } else { Set-ChoiceNote $S.cards.pre '' '' }
    if ($blockUpdate) { Set-ChoiceNote $S.cards.update 'blocked' $blockUpdate }
    elseif ($S.update -and $S.update.kind -eq 'failed') { Set-ChoiceNote $S.cards.update 'warn' ('Finished ' + (Format-When $S.updateAt) + ': ' + (Get-FailedWords $S.update.failed.Count)) }
    elseif ($S.update -and $S.update.kind -eq 'stopped') { Set-ChoiceNote $S.cards.update 'warn' ('Stopped ' + (Format-When $S.updateAt) + ': nothing was changed') }
    elseif ($S.update) { Set-ChoiceNote $S.cards.update 'done' ('Done ' + (Format-When $S.updateAt)) }
    else { Set-ChoiceNote $S.cards.update '' '' }
    if (-not $S.visit) { Set-ChoiceNote $S.cards.post 'blocked' 'Do BEFORE first' }
    elseif ($S.afterAt) { Set-ChoiceNote $S.cards.post 'done' ('Done ' + (Format-When $S.afterAt)) }
    else { Set-ChoiceNote $S.cards.post '' '' }

    $next = 'pre'
    if ($S.visit) {
        $next = 'post'
        # An update step that failed or was stopped is still the next thing to do, unless AFTER came later.
        $toDo = (-not $S.update -and -not $S.afterAt) -or ($S.update -and $S.update.kind -ne 'done' -and (-not $S.afterAt -or $S.updateAt -gt $S.afterAt))
        if ($toDo -and -not $blockUpdate) { $next = 'update' }
    }
    foreach ($k in @('pre', 'update', 'post')) { if ($k -eq $next) { $S.cards[$k].badge.Visibility = 'Visible' } else { $S.cards[$k].badge.Visibility = 'Collapsed' } }
    if (-not $Select) { $Select = $next }
    if (-not $S.cards[$Select].radio.IsEnabled) { $Select = $next }
    $S.cards[$Select].radio.IsChecked = $true
    Update-ChooseDetails
}

function Update-ChooseDetails {
    $S = $script:SW
    $phase = 'pre'
    if ($S.cards.update.radio.IsChecked) { $phase = 'update' } elseif ($S.cards.post.radio.IsChecked) { $phase = 'post' }
    $S.phase = $phase
    if ($S.mode -ne 'choose') { return }
    if ($phase -eq 'update') {
        $S.DetailsCard.Visibility = 'Collapsed'
        $S.UpdateCard.Visibility = 'Visible'
        $S.Summary.Text = 'Nothing changes until you press Start in the update window.'
        if ($S.update -and $S.update.kind -ne 'done') { Set-Buttons 'Try the update step again' '' } else { Set-Buttons 'Open the update window' '' }
    } else {
        $S.DetailsCard.Visibility = 'Visible'
        $S.UpdateCard.Visibility = 'Collapsed'
        if ($phase -eq 'post') { $S.NotesPanel.Visibility = 'Visible' } else { $S.NotesPanel.Visibility = 'Collapsed' }
        if ($phase -eq 'pre' -and $S.visit) {
            $S.AgainText.Text = 'This PC already has a BEFORE check-up from ' + (Format-When $S.beforeAt) + '. Doing BEFORE again starts a new check-up; the earlier one stays on the stick.'
            $S.AgainNote.Visibility = 'Visible'
        } else { $S.AgainNote.Visibility = 'Collapsed' }
        $S.Summary.Text = 'This only looks; nothing on the PC is changed. It takes about 1 to 5 minutes.'
        if ($phase -eq 'post') { Set-Buttons 'Start AFTER check-up' '' } else { Set-Buttons 'Start BEFORE check-up' '' }
    }
}

# ------------------------------------------------------------ the 2nd PowerShell --

function Start-Child([string]$Phase) {
    $S = $script:SW
    $st = $S.state
    $args2 = @('-Phase', $Phase, '-Ui', '-NoOpen')
    if ($Phase -ne 'update') {
        $notes = @($S.NotesBox.Text -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        if ($Phase -ne 'post') { $notes = @() }
        $text = (@(($S.OwnerBox.Text -replace '[\r\n]', '').Trim(), ($S.NickBox.Text -replace '[\r\n]', '').Trim()) + $notes) -join "`n"
        $args2 += @('-Answers', [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($text)))
    }
    $args2 += $st.PassArgs
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = [IO.Path]::Combine($PSHOME, 'powershell.exe')
    $psi.Arguments = '-NoProfile -ExecutionPolicy Bypass -File "' + $st.Script + '" ' + ($args2 -join ' ')
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.RedirectStandardInput = $true
    $psi.WorkingDirectory = $env:SystemRoot
    $S.child = @{ phase = $Phase; done = $null; fatal = $null; warn = @(); refused = $null; updateEnd = $null; restarting = $false; windowOpen = $false; started = Get-Date; stepStarted = Get-Date; steps = 0; total = 26; step = ''; stopped = $false }
    try { $p = [Diagnostics.Process]::Start($psi) } catch {
        Show-ErrorScreen 'The check-up could not start' ('Windows would not start PowerShell: ' + $_.Exception.Message) $Phase
        return
    }
    $S.child.proc = $p
    $S.child.reader = $p.StandardOutput
    $S.child.readTask = $p.StandardOutput.ReadLineAsync()
    $S.child.errTask = $p.StandardError.ReadToEndAsync()
    $S.timer.Start()
}

function Stop-Child {
    $S = $script:SW
    if (-not $S.child -or -not $S.child.proc) { return }
    $S.child.stopped = $true
    # The whole tree: the Windows Update search runs in a PowerShell of its own.
    try { if (-not $S.child.proc.HasExited) { & ([IO.Path]::Combine($env:SystemRoot, 'System32\taskkill.exe')) /PID $S.child.proc.Id /T /F 2>&1 | Out-Null } } catch {}
}

function Watch-Child {
    $S = $script:SW
    $c = $S.child
    if (-not $c -or -not $c.proc) { $S.timer.Stop(); return }
    $n = 0
    while ($c.readTask -and $c.readTask.IsCompleted -and $n -lt 400) {
        $line = $null
        try { $line = $c.readTask.Result } catch { $line = $null }
        if ($null -eq $line) { $c.readTask = $null; break }
        $c.readTask = $c.reader.ReadLineAsync()
        Receive-ChildLine $line
        $n++
    }
    if ($S.mode -eq 'scan') { Update-ScanText }
    if ($null -eq $c.readTask -and $c.proc.HasExited) {
        $S.timer.Stop()
        Complete-Child
    }
}

function Receive-ChildLine([string]$Line) {
    $S = $script:SW
    $c = $S.child
    # Anything else is what the check-up prints for the console; the window shows its own words.
    if (-not $Line.StartsWith('@@CHECKUP@@')) { return }
    $m = $null
    try { $m = $Line.Substring(11) | ConvertFrom-Json } catch { return }
    switch ("$($m.t)") {
        'start' { if ($m.total -gt 0) { $c.total = [int]$m.total } }
        'step' { Set-ScanStep "$($m.name)" }
        'done' { $c.done = $m }
        'fatal' { $c.fatal = "$($m.message)" }
        'warn' { $c.warn += "$($m.message)" }
        'refused' { $c.refused = "$($m.message)" }
        'ask' { Show-Dialog "$($m.title)" "$($m.text)" "$($m.yes)" "$($m.no)" 'ask' }
        'update-window' {
            $c.windowOpen = $true
            $S.WorkTitle.Text = 'The update window is open'
            $S.WorkSub.Text = 'Choose what to update or remove there, then press Start. When the update window closes, this window shows the next step.'
            Set-BigIcon '' 'E895'
            # Bring it to the front: this window was the one in front when it was asked for.
            try { Add-Type -AssemblyName Microsoft.VisualBasic; [Microsoft.VisualBasic.Interaction]::AppActivate($c.proc.Id) } catch {}
        }
        'status' { if ($S.mode -eq 'update') { $S.WorkSub.Text = "$($m.text)" } }
        'update-end' { $c.updateEnd = $m }
        'restarting' { $c.restarting = $true; Show-RestartScreen }
    }
}

function Complete-Child {
    $S = $script:SW
    $c = $S.child
    $code = -1
    try { $code = $c.proc.ExitCode } catch {}
    $err = ''
    try { if ($c.errTask.IsCompleted) { $err = "$($c.errTask.Result)".Trim() } } catch {}
    try { $c.proc.Dispose() } catch {}
    $c.proc = $null
    if ($S.previewHold) { return }
    if ($c.stopped) {
        Show-ChooseScreen $c.phase
        $S.Summary.Text = 'The check-up was stopped. Nothing was saved.'
        return
    }
    if ($c.phase -eq 'update') {
        if ($c.restarting) { return }
        if ($c.refused) { Show-ErrorScreen 'The update step could not start' $c.refused 'update'; return }
        if (-not $c.updateEnd) {
            $why = Get-ChildProblem $c $err
            Show-ErrorScreen 'The update step stopped unexpectedly' $why 'update'
            return
        }
        Show-UpdateResult $c.updateEnd $c.warn
        return
    }
    if ($c.done) { Show-ScanResult $c.done $c.warn; return }
    if ($c.fatal) { Show-ErrorScreen 'The check-up could not be saved' $c.fatal $c.phase; return }
    Show-ErrorScreen 'The check-up stopped before it finished' (Get-ChildProblem $c $err) $c.phase
}

# The last thing the second PowerShell said, for an unexpected stop.
function Get-ChildProblem($C, [string]$Err) {
    $why = ''
    if ($Err) { $why = (@($Err -split "`r?`n" | Where-Object { $_.Trim() }) | Select-Object -First 2) -join ' ' }
    $why = ($why -replace '\s+', ' ').Trim()
    if ($why.Length -gt 300) { $why = $why.Substring(0, 300) + '...' }
    $where = ''
    if ($C.step -and $script:StepWords[$C.step]) { $where = 'It stopped while: ' + $script:StepWords[$C.step].Split('.')[0] + '. ' }
    if ($why) { return $where + 'Try again. If it keeps happening, restart the PC first. (It said: ' + $why + ')' }
    return $where + 'Try again. If it keeps happening, restart the PC first.'
}

# ------------------------------------------------------------------ screens --

function Show-WorkLayout {
    $S = $script:SW
    $S.ChooseScreen.Visibility = 'Collapsed'
    $S.WorkScreen.Visibility = 'Visible'
    $S.WorkScreen.ScrollToTop()
    $S.WarnBox.Visibility = 'Collapsed'
    $S.NextBox.Visibility = 'Collapsed'
    $S.SavedIn.Visibility = 'Collapsed'
    $S.ListTitle.Visibility = 'Collapsed'
    $S.ListRows.Children.Clear()
    $S.ListCard.Visibility = 'Visible'
    $S.BarPanel.Visibility = 'Visible'
}

function Start-Scan {
    $S = $script:SW
    $phase = $S.phase
    Show-WorkLayout
    $S.mode = 'scan'
    Set-BigIcon 'running'
    if ($phase -eq 'post') { $S.WorkTitle.Text = 'Checking this PC again' } else { $S.WorkTitle.Text = 'Checking this PC' }
    $S.WorkSub.Text = 'This takes about 1 to 5 minutes. Nothing on the PC is changed, and you can keep using it.'
    $S.groupState = @()
    foreach ($g in $script:ScanGroups) { $S.groupState += @{ state = 'pending'; detail = '' } }
    $S.groupIndex = -1
    Set-Bar 0
    $S.OverallText.Text = 'Starting...'
    Update-GroupRows
    $S.Summary.Text = 'This only looks; nothing is changed.'
    Set-Buttons '' 'Stop' $false
    Start-Child $phase
}

function Update-GroupRows {
    $S = $script:SW
    $S.ListRows.Children.Clear()
    for ($i = 0; $i -lt $script:ScanGroups.Count; $i++) {
        $gs = $S.groupState[$i]
        $detail = $gs.detail
        if ($gs.state -eq 'done') { $detail = 'Done' } elseif ($gs.state -eq 'pending') { $detail = '' }
        [void]$S.ListRows.Children.Add((New-ListRow $gs.state $script:ScanGroups[$i].title $detail ($i -eq 0)))
    }
}

function Set-ScanStep([string]$Name) {
    $S = $script:SW
    $c = $S.child
    $c.steps++
    $c.step = $Name
    $c.stepStarted = Get-Date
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
    $S = $script:SW
    $c = $S.child
    if (-not $c) { return }
    $text = (Format-Elapsed ((Get-Date) - $c.started)) + ' so far'
    if ($c.steps -gt 0) { $text = 'Step ' + [Math]::Min($c.steps, $c.total) + ' of ' + $c.total + '  ' + [char]0x00B7 + '  ' + $text }
    $S.OverallText.Text = $text
}

function Show-ScanResult($Done, $Warn) {
    $S = $script:SW
    Show-WorkLayout
    $S.mode = 'result'
    $phase = "$($Done.phase)"
    $S.lastPage = "$($Done.page)"
    $S.BarPanel.Visibility = 'Collapsed'
    $when = Get-Date
    $word = 'BEFORE'; if ($phase -eq 'post') { $word = 'AFTER' }
    $S.WorkTitle.Text = $word + ' check-up saved'
    $warns = @()
    if ($Done.onStick) {
        $S.WorkSub.Text = 'Saved on the USB stick at ' + $when.ToString('h:mm tt', [Globalization.CultureInfo]::GetCultureInfo('en-US')) + '.'
    } else {
        $S.WorkSub.Text = 'Saved on this PC at ' + $when.ToString('h:mm tt', [Globalization.CultureInfo]::GetCultureInfo('en-US')) + ', because the USB stick could not be written.'
        $warns += 'The USB stick could not be written: it may be locked or full. Everything was saved on this PC instead, in Desktop > Check-Up Kit. Copy its Check-Ups folder onto the stick later.'
    }
    foreach ($w in @($Warn)) { if ($w) { $warns += $w } }
    if ($warns.Count -gt 0) {
        Set-BigIcon 'attention'
        $S.WarnText.Text = $warns -join "`n`n"
        $S.WarnBox.Visibility = 'Visible'
    } else { Set-BigIcon 'done' }
    $S.NextBox.Visibility = 'Visible'
    if ($phase -eq 'post') {
        $S.NextText.Text = 'Open the report. It shows what changed since BEFORE and what is still recommended, ready to print or to copy into an email.'
    } elseif ($S.state.IsAdmin -and $S.state.CanUpdate) {
        $S.NextText.Text = 'Open the report to see what needs attention. Then choose Update and clean up to update programs and Windows, and do any other work. When everything is finished, do the AFTER check-up.'
    } else {
        $next = 'Open the report to see what needs attention, and do your work on the PC. When everything is finished, do the AFTER check-up.'
        if (-not $S.state.IsAdmin) { $next += ' To use Update and clean up, close this window and open Start Check-Up again, then press Yes when Windows asks for permission.' }
        $S.NextText.Text = $next
    }
    $S.ListTitle.Text = 'At a glance'
    $S.ListTitle.Visibility = 'Visible'
    $first = $true
    foreach ($q in @($Done.quick)) {
        if (-not $q) { continue }
        [void]$S.ListRows.Children.Add((New-ListRow '' "$($q.label)" '' $first "$($q.value)" "$($q.tone)"))
        $first = $false
    }
    if ($first) { $S.ListCard.Visibility = 'Collapsed' }
    if ($Done.backedUp) {
        $S.SavedIn.Text = 'A copy of BEFORE is also kept on this PC until AFTER, in case the stick is lost.'
        $S.SavedIn.Visibility = 'Visible'
    }
    $S.Summary.Text = 'The full details are in the report.'
    $S.resultPhase = $phase
    if ($phase -eq 'pre' -and $S.state.IsAdmin -and $S.state.CanUpdate) { Set-Buttons 'Open the report' 'Update and clean up' } else { Set-Buttons 'Open the report' '' }
    $S.NickBox.Text = $S.NickBox.Text.Trim()
    $nick = $S.NickBox.Text
    if ($nick) { $S.HeadSub.Text = $nick + '  ' + [char]0x00B7 + '  ' + $S.state.Computer } else { $S.HeadSub.Text = $S.state.Computer }
    [void]$S.BtnMain.Focus()
}

function Start-Update {
    $S = $script:SW
    Show-WorkLayout
    $S.mode = 'update'
    $S.ListCard.Visibility = 'Collapsed'
    $S.BarPanel.Visibility = 'Collapsed'
    Set-BigIcon 'running'
    $S.WorkTitle.Text = 'Opening the update window'
    $S.WorkSub.Text = 'Looking at the programs on this PC and checking for newer versions. This can take a minute.'
    $S.Summary.Text = 'Nothing changes until you press Start in the update window.'
    Set-Buttons '' '' $false
    Start-Child 'update'
}

function Show-UpdateResult($End, $Warn = @()) {
    $S = $script:SW
    # What this run saved (nothing is saved in a dry run, or when the stick cannot be written).
    Update-VisitState
    $outcome = $null
    if ($End.started -and $S.visit) {
        $run = Read-UpdateRun $S.visit
        if ($run) {
            $at = ConvertFrom-RunTime $run.startedAt
            if (-not $S.child -or -not $S.child.started -or ($at -and $at -ge $S.child.started.AddMinutes(-2))) { $outcome = Get-UpdateOutcome $run }
        }
    }
    Show-WorkLayout
    $S.mode = 'result'
    $S.resultPhase = 'update'
    $S.ListCard.Visibility = 'Collapsed'
    $S.BarPanel.Visibility = 'Collapsed'
    $w = @(@($Warn) | Where-Object { $_ })
    $restart = 'Restart the PC to finish installing the updates, then open Start Check-Up again. '
    if (-not $End.started) {
        Set-BigIcon '' 'E946'
        $S.WorkTitle.Text = 'The update window was closed'
        $S.WorkSub.Text = 'Nothing was changed.'
        $S.Summary.Text = ''
        Set-Buttons 'Back to start' ''
    } elseif ($outcome -and $outcome.kind -eq 'stopped') {
        Set-BigIcon '' 'E946'
        $S.WorkTitle.Text = 'The update step was stopped'
        $S.WorkSub.Text = 'Nothing was changed.'
        $S.Summary.Text = ''
        Set-Buttons 'Try the update step again' 'Back to start'
    } elseif ($outcome -and $outcome.kind -eq 'failed') {
        Set-BigIcon 'attention'
        $S.WorkTitle.Text = 'Finished: ' + (Get-FailedWords $outcome.failed.Count)
        $S.WorkSub.Text = 'What was done is saved with this check-up, and the report lists it.'
        $S.ListCard.Visibility = 'Visible'
        $S.ListTitle.Text = 'What did not work'
        $S.ListTitle.Visibility = 'Visible'
        $first = $true
        foreach ($f in $outcome.failed) {
            $detail = "$($f.detail)"
            if ($detail.Length -gt 220) { $detail = $detail.Substring(0, 220) + '...' }
            [void]$S.ListRows.Children.Add((New-ListRow $f.state $f.title $detail $first))
            $first = $false
        }
        $S.NextBox.Visibility = 'Visible'
        $next = 'Make sure this PC is connected to the internet, then press Try the update step again. Or leave these and do the AFTER check-up when your work is done.'
        if ($End.restartNeeded) { $next = $restart + $next }
        $S.NextText.Text = $next
        $S.Summary.Text = ''
        Set-Buttons 'Try the update step again' 'Go to AFTER check-up'
    } else {
        Set-BigIcon 'done'
        $S.WorkTitle.Text = 'Update step finished'
        $S.WorkSub.Text = 'What was done is saved with this check-up, and the report lists it.'
        $S.NextBox.Visibility = 'Visible'
        if ($End.restartNeeded) {
            $S.NextText.Text = $restart + 'Do the AFTER check-up when all your work is done.'
        } else {
            $S.NextText.Text = 'When all your work is done, do the AFTER check-up. It checks the PC again and makes the before-and-after report.'
        }
        $S.Summary.Text = ''
        Set-Buttons 'Go to AFTER check-up' ''
    }
    if ($End.started -and $w.Count -gt 0) { Set-BigIcon 'attention'; $S.WarnText.Text = $w -join "`n`n"; $S.WarnBox.Visibility = 'Visible' }
    try { $S.win.Activate() } catch {}
    [void]$S.BtnMain.Focus()
}

function Show-RestartScreen {
    $S = $script:SW
    Show-WorkLayout
    $S.mode = 'restarting'
    $S.ListCard.Visibility = 'Collapsed'
    $S.BarPanel.Visibility = 'Collapsed'
    Set-BigIcon 'running'
    $S.WorkTitle.Text = 'Restarting the PC'
    $S.WorkSub.Text = 'After it restarts, open Start Check-Up again and do the AFTER check-up when all your work is done.'
    $S.Summary.Text = ''
    Set-Buttons '' '' $false
}

function Show-ErrorScreen([string]$Title, [string]$Text, [string]$Phase) {
    $S = $script:SW
    Show-WorkLayout
    $S.mode = 'result'
    $S.resultPhase = 'error'
    $S.retryPhase = $Phase
    $S.ListCard.Visibility = 'Collapsed'
    $S.BarPanel.Visibility = 'Collapsed'
    Set-BigIcon 'failed'
    $S.WorkTitle.Text = $Title
    $S.WorkSub.Text = $Text
    $S.Summary.Text = 'Nothing on the PC was changed.'
    Set-Buttons 'Back to start' ''
    try { $S.win.Activate() } catch {}
}

# ------------------------------------------------------------------ buttons --

function Invoke-MainButton {
    $S = $script:SW
    switch ($S.mode) {
        'choose' { Request-Start $S.phase }
        'result' {
            if ($S.resultPhase -eq 'pre' -or $S.resultPhase -eq 'post') {
                if ($S.lastPage) {
                    # explorer.exe opens it in the default browser as the signed-in user, not as administrator.
                    try { Start-Process -FilePath 'explorer.exe' -ArgumentList ('"' + $S.lastPage + '"') } catch {
                        Show-Dialog 'The report could not be opened' ('Open this file to see it: ' + $S.lastPage) 'OK' '' 'info'
                    }
                }
            } elseif ($S.resultPhase -eq 'update') {
                if ($S.BtnMain.Content -eq 'Try the update step again') { Request-Start 'update' }
                elseif ($S.BtnMain.Content -eq 'Back to start') { Show-ChooseScreen } else { Show-ChooseScreen 'post' }
            } else { Show-ChooseScreen $S.retryPhase }
        }
    }
}

function Invoke-SecondButton {
    $S = $script:SW
    if ($S.mode -eq 'scan') {
        Show-Dialog 'Stop the check-up?' 'Nothing has been saved yet. You can start it again later.' 'Stop' 'Keep going' 'stop'
    } elseif ($S.mode -eq 'result' -and $S.resultPhase -eq 'pre') {
        $S.cards.update.radio.IsChecked = $true
        $S.phase = 'update'
        Request-Start 'update'
    } elseif ($S.mode -eq 'result' -and $S.resultPhase -eq 'update') {
        if ($S.BtnSecond.Content -eq 'Back to start') { Show-ChooseScreen } else { Show-ChooseScreen 'post' }
    }
}

function Invoke-DialogAnswer([bool]$Yes) {
    $S = $script:SW
    $S.Overlay.Visibility = 'Collapsed'
    switch ($S.dialogMode) {
        'stop' { if ($Yes) { Stop-Child } }
        'offline' {
            if ($Yes) { Request-Start $S.offlinePhase }
            elseif ($S.offlinePhase -ne 'update') { Start-Phase $S.offlinePhase }
        }
        'close' { if ($Yes) { Stop-Child; $S.closing = $true; $S.win.Close() } }
        'ask' {
            $answer = 'no'; if ($Yes) { $answer = 'yes' }
            try { $S.child.proc.StandardInput.WriteLine($answer); $S.child.proc.StandardInput.Flush() } catch {}
        }
    }
}

# ------------------------------------------------------------------- window --

# State: Script, Case, Visit, Restored, Owner, Nickname, Computer, IsAdmin, CanUpdate,
# PassArgs (arguments for the second PowerShell), Preview (a PNG file) and PreviewScreen.
function Show-StartWindow($State) {
    $win = [Windows.Markup.XamlReader]::Parse($script:StartXaml)
    try { $win.Icon = New-KitIcon } catch {}
    $wa = [Windows.SystemParameters]::WorkArea
    $maxW = $wa.Width - 24; $maxH = $wa.Height - 24
    if ($env:CHECKUP_PREVIEW_SIZE -match '^(\d+)x(\d+)$') { $maxW = [double]$Matches[1]; $maxH = [double]$Matches[2] }
    $win.MinWidth = [Math]::Min($win.MinWidth, $maxW); $win.MinHeight = [Math]::Min($win.MinHeight, $maxH)
    $win.Width = [Math]::Min($win.Width, $maxW); $win.Height = [Math]::Min($win.Height, $maxH)
    $S = @{ win = $win; state = $State; mode = 'choose'; phase = 'pre'; child = $null; frac = 0.0; closing = $false; previewHold = $false; banner = $null; bannerNext = $null; netStart = $null }
    $script:SW = $S
    foreach ($n in @('HeadSub', 'ChooseScreen', 'AdminNote', 'OfflineNote', 'StatusText', 'ChoicePre', 'ChoiceUpdate', 'ChoicePost', 'DetailsCard', 'OwnerBox', 'NickBox', 'NotesPanel', 'NotesBox', 'AgainNote', 'AgainText',
            'UpdateCard', 'UpdateSteps', 'WorkScreen', 'BigIcon', 'WorkTitle', 'WorkSub', 'BarPanel', 'OverallBox', 'OverallFill', 'OverallText', 'WarnBox', 'WarnText', 'NextBox', 'NextText',
            'ListCard', 'ListTitle', 'ListRows', 'SavedIn', 'Summary', 'BtnClose', 'BtnSecond', 'BtnMain', 'Overlay', 'DlgTitle', 'DlgText', 'DlgNo', 'DlgYes')) {
        $S[$n] = $win.FindName($n)
    }
    $label = $State.Computer
    if ($State.Nickname) { $label = $State.Nickname + '  ' + [char]0x00B7 + '  ' + $State.Computer }
    $S.HeadSub.Text = $label
    $S.OwnerBox.Text = "$($State.Owner)"
    $S.NickBox.Text = "$($State.Nickname)"

    $S.cards = @{}
    $S.cards.pre = Set-ChoiceContent $S.ChoicePre 'E721' '#1D4ED8' '#EFF4FF' 'STEP 1' 'BEFORE check-up' 'Do this first, before you change anything. It looks the PC over and saves what it finds.'
    $S.cards.update = Set-ChoiceContent $S.ChoiceUpdate 'E895' '#067647' '#ECFDF3' 'STEP 2  (OPTIONAL)' 'Update and clean up' 'Choose programs to update or remove, and install Windows, Office and driver updates.'
    $S.cards.post = Set-ChoiceContent $S.ChoicePost 'E8A5' '#5925DC' '#F4F3FF' 'STEP 3' 'AFTER check-up' 'Do this when your work is done. It checks the PC again and makes the before-and-after report.'
    foreach ($r in @($S.ChoicePre, $S.ChoiceUpdate, $S.ChoicePost)) { $r.Add_Checked({ Update-ChooseDetails }) }

    $first = $true
    foreach ($line in @(
            'The update window opens and lists programs with newer versions, and programs that may not be needed.',
            'You choose Update, Remove or Keep for each one, and which Windows, Office and driver updates to install.',
            'Nothing changes until you press Start there. A restore point is made first, as a safety net.')) {
        $g = New-Object Windows.Controls.Grid
        $c0 = New-Object Windows.Controls.ColumnDefinition; $c0.Width = 'Auto'
        $c1 = New-Object Windows.Controls.ColumnDefinition; $c1.Width = '*'
        $g.ColumnDefinitions.Add($c0); $g.ColumnDefinitions.Add($c1)
        if (-not $first) { $g.Margin = '0,8,0,0' }
        $i = New-Glyph 'E73E' 12 '#067647'
        $i.Margin = '0,3,10,0'
        $i.VerticalAlignment = 'Top'
        [void]$g.Children.Add($i)
        $t = New-Text $line 13.5 '#344054'
        $t.TextWrapping = 'Wrap'
        [Windows.Controls.Grid]::SetColumn($t, 1)
        [void]$g.Children.Add($t)
        [void]$S.UpdateSteps.Children.Add($g)
        $first = $false
    }

    $S.OverallBox.Add_SizeChanged({ Set-Bar $script:SW.frac })
    $S.BtnMain.Add_Click({ Invoke-MainButton })
    $S.BtnSecond.Add_Click({ Invoke-SecondButton })
    $S.BtnClose.Add_Click({ $script:SW.win.Close() })
    $S.DlgYes.Add_Click({ Invoke-DialogAnswer $true })
    $S.DlgNo.Add_Click({ Invoke-DialogAnswer $false })
    $timer = New-Object Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(150)
    $timer.Add_Tick({ Watch-Child })
    $S.timer = $timer
    $netTimer = New-Object Windows.Threading.DispatcherTimer
    $netTimer.Interval = [TimeSpan]::FromMilliseconds(150)
    $netTimer.Add_Tick({ Watch-Net })
    $S.netTimer = $netTimer
    $win.Add_Closing({
        param($sender, $e)
        $S = $script:SW
        if ($S.closing -or -not $S.child -or -not $S.child.proc) { return }
        # A question from the update step stays until it is answered: the update step waits for it.
        if ($S.Overlay.Visibility -eq 'Visible' -and $S.dialogMode -eq 'ask') { $e.Cancel = $true; return }
        $e.Cancel = $true
        if ($S.mode -eq 'scan') { Show-Dialog 'Stop the check-up and close?' 'Nothing has been saved yet. You can start it again later.' 'Stop and close' 'Keep going' 'close' }
        elseif ($S.mode -eq 'update' -and -not $S.child.windowOpen) { Show-Dialog 'Stop opening the update window and close?' 'Nothing has been changed.' 'Stop and close' 'Keep waiting' 'close' }
        elseif ($S.mode -eq 'update') { Show-Dialog 'The update step is still open' 'Finish or close the update window first. This window shows the next step when it closes.' 'OK' '' 'info' }
    })

    Show-ChooseScreen
    if ($State.Preview) { Set-StartPreview $State.PreviewScreen }
    [void]$win.ShowDialog()
    return 0
}

# For pictures of each screen during development and in the tests (-Preview).
function Set-StartPreview([string]$Screen) {
    $S = $script:SW
    $S.previewHold = $true
    # Every screen but the first as with administrator permission (as Start Check-Up runs).
    if ($Screen -ne 'choose' -and $Screen -ne 'done-noadmin') {
        $S.state.IsAdmin = $true
        $S.state.CanUpdate = $true
        $S.AdminNote.Visibility = 'Collapsed'
        Show-ChooseScreen
    }
    switch ($Screen) {
        'after' { $S.cards.post.radio.IsChecked = $true; $S.NotesBox.Text = "Cleaned the fans`r`nShowed Pat how to spot scam calls" }
        'update' { $S.cards.update.radio.IsChecked = $true }
        'scan' {
            Show-WorkLayout
            $S.mode = 'scan'
            Set-BigIcon 'running'
            $S.WorkTitle.Text = 'Checking this PC'
            $S.WorkSub.Text = 'This takes about 1 to 5 minutes. Nothing on the PC is changed, and you can keep using it.'
            $S.groupState = @(); foreach ($g in $script:ScanGroups) { $S.groupState += @{ state = 'pending'; detail = '' } }
            $S.child = @{ steps = 0; total = 26; started = (Get-Date).AddSeconds(-74); stepStarted = Get-Date }
            foreach ($n in @('Computer', 'Windows version', 'Activation', 'Storage', 'Battery', 'Update history', 'Update settings', 'Waiting updates')) { Set-ScanStep $n }
            Update-ScanText
            $S.Summary.Text = 'This only looks; nothing is changed.'
            Set-Buttons '' 'Stop' $false
        }
        { $_ -eq 'done' -or $_ -eq 'done-noadmin' } {
            if ($Screen -eq 'done-noadmin') { $S.state.IsAdmin = $false }
            $q = @(
                @{ label = 'Windows'; value = 'Windows 11 Pro 24H2'; tone = 'good' },
                @{ label = 'Waiting updates'; value = '3 updates'; tone = 'warn' },
                @{ label = 'Antivirus'; value = 'Microsoft Defender Antivirus (on)'; tone = 'good' },
                @{ label = 'Firewall'; value = 'On'; tone = 'good' },
                @{ label = 'Drive encryption'; value = 'Off'; tone = '' },
                @{ label = 'Free space on C:'; value = '212 GB free of 476 GB'; tone = 'good' })
            $d = New-Object PSObject -Property @{ phase = 'pre'; page = 'x'; onStick = $true; backedUp = $true; visit = 'E:\Check-Ups\PAT-LAPTOP - 5CG1234ABC\2026-12-14 0941'; quick = @($q | ForEach-Object { New-Object PSObject -Property $_ }) }
            Show-ScanResult $d @()
        }
        'updated' { Show-UpdateResult (New-Object PSObject -Property @{ started = $true; restartNeeded = $false }) }
        'offline' { Set-OfflineNote $false; Show-OfflineDialog 'pre' }
        'offline-update' { Set-OfflineNote $false; $S.cards.update.radio.IsChecked = $true; Show-OfflineDialog 'update' }
        'offline-banner' { Set-OfflineNote $false }
        'error' { Show-ErrorScreen 'The check-up stopped before it finished' 'Try again. If it keeps happening, restart the PC first.' 'pre' }
    }
    $win = $S.win
    $win.WindowStartupLocation = 'Manual'
    $win.Left = -20000
    $win.Top = -20000
    $win.ShowInTaskbar = $false
    $win.Add_ContentRendered({
        $S = $script:SW
        $S.win.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Background)
        Set-Bar $S.frac
        $S.win.UpdateLayout()
        $root = $S.win.Content
        $w = [int]$root.ActualWidth; $h = [int]$root.ActualHeight
        $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap($w, $h, 96, 96, [Windows.Media.PixelFormats]::Pbgra32)
        $bmp.Render($root)
        $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
        $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
        $fs = [IO.File]::Create($S.state.Preview)
        try { $enc.Save($fs) } finally { $fs.Dispose() }
        $S.closing = $true
        $S.win.Close()
    })
}
