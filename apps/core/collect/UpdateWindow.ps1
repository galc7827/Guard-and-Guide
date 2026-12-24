# Guard & Guide: the update screens on Windows (WPF), built inside the app's window. They
# walk through the whole update step: Choose (system updates and a choice for every program),
# Update (live progress; the work runs in a background runspace using UpdateCore.ps1), and Done.
# Dot-sourced by Update-Windows.ps1 after UpdateCore.ps1.

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

$script:Arrow = ' ' + [char]0x2192 + ' '
$script:Dot = '  ' + [char]0x00B7 + '  '

$script:WindowXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Guard &amp; Guide" Width="1140" Height="790" MinWidth="960" MinHeight="620"
        WindowStartupLocation="CenterScreen" Background="#F4F5F7"
        FontFamily="Segoe UI Variable Text, Segoe UI" FontSize="13" Foreground="#101828"
        UseLayoutRounding="True" SnapsToDevicePixels="True">
  <Window.Resources>
    <!-- Which control has the keyboard (shown only when the keyboard is used). -->
    <Style x:Key="Ring">
      <Setter Property="Control.Template">
        <Setter.Value>
          <ControlTemplate><Border Margin="-4" CornerRadius="13" BorderThickness="2" BorderBrush="#2563EB"/></ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Card" TargetType="Border">
      <Setter Property="Background" Value="White"/>
      <Setter Property="BorderBrush" Value="#E4E7EC"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="CornerRadius" Value="12"/>
    </Style>
    <Style x:Key="Switch" TargetType="CheckBox">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource Ring}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <Border x:Name="Track" Width="40" Height="22" CornerRadius="11" Background="#D0D5DD">
              <Ellipse x:Name="Thumb" Width="16" Height="16" Fill="White" HorizontalAlignment="Left" Margin="3,0,0,0">
                <Ellipse.Effect><DropShadowEffect BlurRadius="3" ShadowDepth="1" Direction="270" Opacity="0.2"/></Ellipse.Effect>
              </Ellipse>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Track" Property="Background" Value="#C2C8D0"/></Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="Track" Property="Background" Value="#2563EB"/>
                <Setter TargetName="Thumb" Property="HorizontalAlignment" Value="Right"/>
                <Setter TargetName="Thumb" Property="Margin" Value="0,0,3,0"/>
              </Trigger>
              <MultiTrigger>
                <MultiTrigger.Conditions><Condition Property="IsChecked" Value="True"/><Condition Property="IsMouseOver" Value="True"/></MultiTrigger.Conditions>
                <Setter TargetName="Track" Property="Background" Value="#1D4ED8"/>
              </MultiTrigger>
              <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.45"/><Setter Property="Cursor" Value="Arrow"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="SegBase" TargetType="RadioButton">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource Ring}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="B" CornerRadius="6" Background="Transparent" Padding="5,5" MinWidth="58"
                    TextElement.Foreground="#667085" TextElement.FontWeight="SemiBold" TextElement.FontSize="12.5">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="TextElement.Foreground" Value="#344054"/></Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="B" Property="Background" Value="White"/>
                <Setter TargetName="B" Property="TextElement.Foreground" Value="{Binding BorderBrush, RelativeSource={RelativeSource TemplatedParent}}"/>
                <Setter TargetName="B" Property="Effect">
                  <Setter.Value><DropShadowEffect BlurRadius="5" ShadowDepth="1" Direction="270" Opacity="0.16"/></Setter.Value>
                </Setter>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="SegUpdate" TargetType="RadioButton" BasedOn="{StaticResource SegBase}"><Setter Property="BorderBrush" Value="#1D4ED8"/></Style>
    <Style x:Key="SegRemove" TargetType="RadioButton" BasedOn="{StaticResource SegBase}"><Setter Property="BorderBrush" Value="#B54708"/></Style>
    <Style x:Key="SegKeep" TargetType="RadioButton" BasedOn="{StaticResource SegBase}"><Setter Property="BorderBrush" Value="#101828"/></Style>
    <Style x:Key="IconButton" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="B" Width="30" Height="26" CornerRadius="6" Background="Transparent">
              <TextBlock Text="&#xE712;" FontFamily="Segoe MDL2 Assets" FontSize="14" Foreground="#475467" HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="#E4E7EC"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="B" Property="Background" Value="#E4E7EC"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Tab" TargetType="RadioButton">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource Ring}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="B" CornerRadius="8" Padding="12,6" Margin="0,0,6,0" Background="Transparent"
                    TextElement.Foreground="#475467" TextElement.FontWeight="SemiBold">
              <ContentPresenter VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="#F2F4F7"/></Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="B" Property="Background" Value="#EFF4FF"/>
                <Setter TargetName="B" Property="TextElement.Foreground" Value="#1D4ED8"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Primary" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource Ring}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="B" CornerRadius="8" Background="#2563EB" Padding="22,10" MinWidth="128">
              <ContentPresenter HorizontalAlignment="Center" TextElement.Foreground="White" TextElement.FontWeight="SemiBold" TextElement.FontSize="13.5"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="#1D4ED8"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="B" Property="Background" Value="#1E40AF"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Background" Value="#B2CCFF"/><Setter Property="Cursor" Value="Arrow"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Secondary" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource Ring}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="B" CornerRadius="8" Background="White" BorderBrush="#D0D5DD" BorderThickness="1" Padding="20,9" MinWidth="110">
              <ContentPresenter HorizontalAlignment="Center" TextElement.Foreground="#344054" TextElement.FontWeight="SemiBold" TextElement.FontSize="13.5"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="#F9FAFB"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="B" Property="Background" Value="#F2F4F7"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="SearchBox" TargetType="TextBox">
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="TextBox">
            <Border x:Name="B" CornerRadius="8" Background="White" BorderBrush="#D0D5DD" BorderThickness="1" Padding="11,0">
              <Grid>
                <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                <TextBlock Text="&#xE721;" FontFamily="Segoe MDL2 Assets" FontSize="12" Foreground="#98A2B3" VerticalAlignment="Center" Margin="0,0,9,0"/>
                <ScrollViewer x:Name="PART_ContentHost" Grid.Column="1" VerticalAlignment="Center" Margin="0,8"/>
                <TextBlock x:Name="Ph" Grid.Column="1" Text="Search programs" Foreground="#98A2B3" VerticalAlignment="Center" Margin="2,0,0,0" IsHitTestVisible="False" Visibility="Collapsed"/>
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
    <Style TargetType="ToolTip">
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ToolTip">
            <Border Background="#101828" CornerRadius="6" Padding="10,6" MaxWidth="380">
              <TextBlock Text="{TemplateBinding Content}" Foreground="White" FontSize="12" TextWrapping="Wrap"/>
            </Border>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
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
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/>
        </Grid.ColumnDefinitions>
        <Border Width="44" Height="44" CornerRadius="12">
          <Border.Background>
            <LinearGradientBrush StartPoint="0,0" EndPoint="1,1"><GradientStop Color="#3B82F6" Offset="0"/><GradientStop Color="#1D4ED8" Offset="1"/></LinearGradientBrush>
          </Border.Background>
          <TextBlock Text="&#xE895;" FontFamily="Segoe MDL2 Assets" FontSize="19" Foreground="White" HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </Border>
        <StackPanel Grid.Column="1" Margin="14,0,0,0" VerticalAlignment="Center">
          <TextBlock Text="Update and clean up" FontSize="20" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI"/>
          <TextBlock x:Name="HeadSub" Foreground="#667085" Margin="0,1,0,0" TextTrimming="CharacterEllipsis"/>
        </StackPanel>
        <StackPanel x:Name="Stepper" Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center"/>
      </Grid>
    </Border>

    <Grid Grid.Row="1">
      <ScrollViewer x:Name="ChooseScroll" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Focusable="False" Visibility="{Binding Visibility, ElementName=ChooseScreen}">
      <Grid x:Name="ChooseScreen" Margin="28,22,28,20">
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="300"/><ColumnDefinition Width="14"/><ColumnDefinition Width="*"/>
        </Grid.ColumnDefinitions>
        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
        <Border x:Name="NetBanner" Grid.ColumnSpan="3" Visibility="Collapsed" Background="#FFFAEB" BorderBrush="#FEDF89" BorderThickness="1" CornerRadius="10" Padding="16,10" Margin="0,0,0,14">
          <Grid>
            <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
            <StackPanel VerticalAlignment="Center">
              <TextBlock x:Name="NetTitle" Text="This PC is not connected to the internet" FontWeight="SemiBold" Foreground="#93370D" TextWrapping="Wrap"/>
              <TextBlock x:Name="NetText" Text="Updates need the internet. Connect to Wi-Fi first (click the network icon at the bottom right of the screen), then press Check again." Foreground="#93370D" TextWrapping="Wrap" Margin="0,2,0,0"/>
            </StackPanel>
            <Button x:Name="BtnNet" Grid.Column="1" Style="{StaticResource Secondary}" Content="Check again" Margin="16,0,0,0" VerticalAlignment="Center"/>
          </Grid>
        </Border>
        <DockPanel Grid.Row="1" Grid.Column="0">
          <StackPanel DockPanel.Dock="Top" Margin="2,0,0,12">
            <TextBlock Text="Windows and drivers" FontSize="15" FontWeight="SemiBold"/>
            <TextBlock Text="Turn on what should be updated." Foreground="#667085" Margin="0,2,0,0"/>
          </StackPanel>
          <ScrollViewer x:Name="SystemScroll" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
            <WrapPanel x:Name="SystemList"/>
          </ScrollViewer>
        </DockPanel>
        <Border x:Name="ProgramCard" Grid.Row="1" Grid.Column="2" Style="{StaticResource Card}">
          <DockPanel>
            <Border DockPanel.Dock="Top" Padding="20,16,20,12" BorderBrush="#EAECF0" BorderThickness="0,0,0,1">
              <StackPanel>
                <Grid>
                  <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                  <StackPanel VerticalAlignment="Center">
                    <TextBlock Text="Programs" FontSize="15" FontWeight="SemiBold"/>
                    <TextBlock Text="Choose what to do with each one." Foreground="#667085" Margin="0,2,0,0" TextWrapping="Wrap"/>
                  </StackPanel>
                  <TextBox x:Name="Search" AutomationProperties.Name="Search programs" Grid.Column="1" Width="230" Margin="16,0,0,0" Style="{StaticResource SearchBox}" VerticalAlignment="Center"/>
                </Grid>
                <StackPanel Orientation="Horizontal" Margin="0,14,0,0">
                  <RadioButton x:Name="TabSuggested" GroupName="tabs" Style="{StaticResource Tab}" IsChecked="True"/>
                  <RadioButton x:Name="TabUpdates" GroupName="tabs" Style="{StaticResource Tab}"/>
                  <RadioButton x:Name="TabAll" GroupName="tabs" Style="{StaticResource Tab}"/>
                </StackPanel>
              </StackPanel>
            </Border>
            <Border x:Name="WingetNote" DockPanel.Dock="Top" Visibility="Collapsed" Background="#FFFAEB" BorderBrush="#FEDF89" BorderThickness="0,0,0,1" Padding="20,10">
              <TextBlock x:Name="WingetText" TextWrapping="Wrap" Foreground="#93370D" Text="winget is not working on this PC, so programs cannot be updated here. They can still be removed, and Windows, Office and driver updates still work. To update programs, install App Installer from the Microsoft Store, then start again."/>
            </Border>
            <Grid>
              <ScrollViewer x:Name="ProgramScroll" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
                <StackPanel x:Name="ProgramList" Margin="0,4,0,8"/>
              </ScrollViewer>
              <StackPanel x:Name="EmptyState" VerticalAlignment="Center" HorizontalAlignment="Center" Visibility="Collapsed" Margin="20">
                <Border x:Name="EmptyRing" Width="52" Height="52" CornerRadius="26" Background="#ECFDF3" HorizontalAlignment="Center">
                  <TextBlock x:Name="EmptyGlyph" Text="&#xE73E;" FontFamily="Segoe MDL2 Assets" FontSize="20" Foreground="#067647" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                </Border>
                <TextBlock x:Name="EmptyTitle" Text="Nothing to suggest" FontSize="15" FontWeight="SemiBold" HorizontalAlignment="Center" Margin="0,12,0,0"/>
                <TextBlock x:Name="EmptyText" Text="Every program is up to date and nothing looks out of place." Foreground="#667085" HorizontalAlignment="Center" Margin="0,4,0,0" TextAlignment="Center" TextWrapping="Wrap" MaxWidth="340"/>
              </StackPanel>
            </Grid>
          </DockPanel>
        </Border>
      </Grid>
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
          <Grid x:Name="OverallBox" Height="8" Margin="0,24,0,0">
            <Border CornerRadius="4" Background="#EAECF0"/>
            <Border x:Name="OverallFill" CornerRadius="4" Background="#2563EB" HorizontalAlignment="Left" Width="0"/>
          </Grid>
          <TextBlock x:Name="OverallText" Foreground="#667085" Margin="0,8,0,0" FontSize="12.5"/>
          <Border x:Name="NextBox" Visibility="Collapsed" Margin="0,16,0,0" Background="#EFF4FF" BorderBrush="#D1E0FF" BorderThickness="1" CornerRadius="12" Padding="18,14">
            <Grid>
              <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
              <TextBlock Text="&#xE946;" FontFamily="Segoe MDL2 Assets" FontSize="16" Foreground="#1D4ED8" Margin="0,1,12,0"/>
              <StackPanel Grid.Column="1">
                <TextBlock Text="Next step" FontWeight="SemiBold" Foreground="#1D4ED8"/>
                <TextBlock x:Name="NextText" TextWrapping="Wrap" Foreground="#1E3A8A" Margin="0,2,0,0"/>
              </StackPanel>
            </Grid>
          </Border>
          <Border Style="{StaticResource Card}" Margin="0,16,0,0" ClipToBounds="True">
            <StackPanel x:Name="TaskList"/>
          </Border>
        </StackPanel>
      </ScrollViewer>
    </Grid>

    <Border Grid.Row="2" Background="White" BorderBrush="#E4E7EC" BorderThickness="0,1,0,0" Padding="28,14">
      <Grid>
        <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
        <TextBlock x:Name="Summary" VerticalAlignment="Center" Foreground="#475467" FontSize="13.5" TextWrapping="Wrap" Margin="0,0,16,0"/>
        <StackPanel Grid.Column="1" Orientation="Horizontal">
          <Button x:Name="BtnSecond" Style="{StaticResource Secondary}" Content="Cancel" Margin="0,0,10,0"/>
          <Button x:Name="BtnMain" Style="{StaticResource Primary}" Content="Start"/>
        </StackPanel>
      </Grid>
    </Border>

    <Grid x:Name="Overlay" Grid.RowSpan="3" Background="#66101828" Visibility="Collapsed" KeyboardNavigation.TabNavigation="Cycle" KeyboardNavigation.DirectionalNavigation="Contained">
      <Border Style="{StaticResource Card}" Width="520" VerticalAlignment="Center" HorizontalAlignment="Center" Margin="0,24" Padding="26,24" BorderThickness="0">
        <Border.Effect><DropShadowEffect BlurRadius="34" ShadowDepth="8" Direction="270" Opacity="0.22"/></Border.Effect>
        <!-- The words scroll only when the page is too low for all of them. -->
        <Grid>
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
          <TextBlock x:Name="DlgTitle" FontSize="18" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI" TextWrapping="Wrap"/>
          <ScrollViewer x:Name="DlgScroll" Grid.Row="1" VerticalScrollBarVisibility="Auto" Margin="0,12,0,0"><StackPanel x:Name="DlgBody" Margin="0,0,6,0"/></ScrollViewer>
          <StackPanel Grid.Row="2" Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,22,0,0">
            <Button x:Name="DlgGoOn" Style="{StaticResource Secondary}" Content="Go on anyway" Margin="0,0,10,0"/>
            <Button x:Name="DlgNo" Style="{StaticResource Secondary}" Content="Go back" Margin="0,0,10,0"/>
            <Button x:Name="DlgYes" Style="{StaticResource Primary}" Content="Start"/>
          </StackPanel>
        </Grid>
      </Border>
    </Grid>
  </Grid>
</Window>
'@

# ------------------------------------------------------------------ helpers --

. ([IO.Path]::Combine($PSScriptRoot, 'WindowParts.ps1'))

function New-Badge([string]$Text, [string]$Bg, [string]$Fg) {
    $b = New-Object Windows.Controls.Border
    $b.CornerRadius = 10
    $b.Background = Get-Brush $Bg
    $b.Padding = '8,1,8,2'
    $b.Margin = '0,0,8,0'
    $b.VerticalAlignment = 'Center'
    $b.Child = New-Text $Text 11.5 $Fg 'SemiBold'
    return $b
}

$script:TilePalette = @(@('#EFF4FF', '#3538CD'), @('#ECFDF3', '#067647'), @('#FEF6EE', '#B93815'), @('#F4F3FF', '#5925DC'), @('#FDF2FA', '#C11574'), @('#F0F9FF', '#026AA2'), @('#FEFBE8', '#A15C07'))

function New-AppIcon([string]$Name, [string]$DataUri) {
    if ($DataUri) {
        try {
            $bytes = [Convert]::FromBase64String($DataUri.Substring($DataUri.IndexOf(',') + 1))
            $bi = New-Object Windows.Media.Imaging.BitmapImage
            $bi.BeginInit()
            $bi.CacheOption = 'OnLoad'
            $bi.StreamSource = New-Object IO.MemoryStream(, $bytes)
            $bi.EndInit()
            $bi.Freeze()
            $img = New-Object Windows.Controls.Image
            $img.Source = $bi
            $img.Width = 32
            $img.Height = 32
            [Windows.Media.RenderOptions]::SetBitmapScalingMode($img, 'HighQuality')
            return $img
        } catch {}
    }
    $h = 0
    foreach ($c in $Name.ToCharArray()) { $h = ($h * 31 + [int]$c) % 9973 }
    $pair = $script:TilePalette[$h % $script:TilePalette.Count]
    $tile = New-Object Windows.Controls.Border
    $tile.Width = 32
    $tile.Height = 32
    $tile.CornerRadius = 8
    $tile.Background = Get-Brush $pair[0]
    $letter = ($Name -replace '[^A-Za-z0-9]', '')
    if ($letter.Length -gt 0) { $letter = $letter.Substring(0, 1).ToUpper() } else { $letter = '?' }
    $t = New-Text $letter 14 $pair[1] 'SemiBold'
    $t.HorizontalAlignment = 'Center'
    $t.VerticalAlignment = 'Center'
    $tile.Child = $t
    return $tile
}

function Join-Words([string[]]$Items) {
    $a = @($Items | Where-Object { $_ })
    if ($a.Count -eq 0) { return '' }
    if ($a.Count -eq 1) { return $a[0] }
    return (($a[0..($a.Count - 2)]) -join ', ') + ' and ' + $a[-1]
}

function Get-Plural([int]$N, [string]$One, [string]$Many) { if ($N -eq 1) { return "1 $One" } return "$N $Many" }

# ------------------------------------------------------------------ window --

# Builds the screens in the app's ContentControl ($Embed.host) and runs the whole step there.
function Show-UpdateWindow($Rows, $Facts, $Icons, [string]$Label, [bool]$HasWinget, [string]$CorePath, $Embed) {
    # In the QAC app's theme (Set-QacTheme) when it has turned one on.
    $win = [Windows.Markup.XamlReader]::Parse((Get-UpdateWindowXaml))
    $S = @{ win = $win; rows = @(); sys = @{}; tasks = $null; taskRows = @(); working = $false; finished = $false; result = @{ started = $false; restart = $false; powerHold = $false; run = $null }; filter = 'suggested'; qac = (Test-QacLook) }
    $script:UW = $S
    $find = { param($n) $win.FindName($n) }
    foreach ($n in @('HeadSub', 'Stepper', 'ChooseScreen', 'SystemList', 'Search', 'TabSuggested', 'TabUpdates', 'TabAll', 'WingetNote', 'WingetText', 'EmptyRing', 'EmptyGlyph', 'ProgramScroll', 'ProgramList', 'EmptyState', 'EmptyTitle', 'EmptyText',
            'NetBanner', 'NetTitle', 'NetText', 'BtnNet', 'WorkScreen', 'BigIcon', 'WorkTitle', 'WorkSub', 'OverallBox', 'OverallFill', 'OverallText', 'TaskList', 'NextBox', 'NextText', 'Summary', 'BtnSecond', 'BtnMain', 'Overlay', 'DlgTitle', 'DlgScroll', 'DlgBody', 'DlgGoOn', 'DlgNo', 'DlgYes',
            'HeadBar', 'HeadTitle', 'FootBar', 'ChooseScroll', 'SystemScroll', 'ProgramCard', 'HeroCard', 'HeroActions', 'ProgressCard', 'ProgTitle', 'ProgNow')) {
        $S[$n] = & $find $n
    }
    # Inside the app's window: the screens without a window of their own.
    $root = $win.Content
    $win.Content = $null
    $dict = $win.Resources
    $win.Resources = New-Object Windows.ResourceDictionary
    $root.Resources = $dict
    # The parsed window itself is never shown: dispose it so the app has no stray window.
    try { $win.Close() } catch {}
    $win = $root
    $S.win = $root
    $S.embed = $Embed
    $S.label = $Label
    $S.frac = 0.0
    $S.OverallBox.Add_SizeChanged({ Set-OverallBar $script:UW.frac $true })
    # Smaller windows: the heading and the choose screen fit themselves to the room.
    $S.win.Add_SizeChanged({ Update-UpdateFit })
    $S.ChooseScroll.Add_SizeChanged({ Update-UpdateFit })
    $S.ChooseScroll.VerticalScrollBarVisibility = 'Disabled'
    # In one column the lists inside would take the mouse wheel without scrolling (they show all of
    # themselves), so the screen scrolls first.
    $S.ChooseScroll.Add_PreviewMouseWheel({ param($s, $e) if ($script:UW.compact) { $s.ScrollToVerticalOffset($s.VerticalOffset - $e.Delta * 0.4); $e.Handled = $true } })
    $S.SystemList.Add_SizeChanged({ Update-SystemListWidth })
    # The work screen keeps the step being worked on in view, but never fights the person's scrolling.
    $S.workFollow = New-QacFollow $S.WorkScreen
    # Buttons give a little press (once for the whole program; nothing without motion).
    Register-QacPressFeedback
    $S.facts = $Facts
    $S.corePath = $CorePath
    $S.HeadSub.Text = (@($Label, $Facts.osName, $Facts.model) | Where-Object { $_ }) -join $script:Dot
    Set-Stepper 1

    # ---- Windows and drivers
    # The restore point cannot be turned off: nothing changes until Windows has made one.
    $S.sys.restore = Add-SystemCard 'E81C' '#475467' '#F2F4F7' 'Restore point first' 'So changes can be undone if something goes wrong.' $true $false '' ''
    $S.sys.restore.card.ToolTip = 'Always made before anything changes. If System Restore is off, it is turned on. If a restore point cannot be made, nothing is changed.'
    $S.sys.restore.switch.Visibility = 'Collapsed'
    $always = New-Text 'Always' 12.5 '#027A48' 'SemiBold'
    $always.Margin = '0,8,0,0'; $always.VerticalAlignment = 'Top'
    [Windows.Controls.Grid]::SetColumn($always, 2)
    [void]$S.sys.restore.card.Child.Children.Add($always)
    # In the report's words: a Windows that no longer gets security fixes is not promised any.
    $wuDesc = 'Security fixes and other updates Microsoft recommends for this PC.'
    if ($Facts.support -eq 'no') { $wuDesc = 'Updates and drivers from Microsoft. This Windows no longer gets security fixes.' }
    $wu = Add-SystemCard 'E895' '#1D4ED8' '#EFF4FF' 'Windows updates' $wuDesc $true $true '' ''
    $S.sys.windows = $wu
    $sub = New-Object Windows.Controls.Grid
    $sub.Margin = '0,10,0,0'
    $cd1 = New-Object Windows.Controls.ColumnDefinition; $cd1.Width = '*'
    $cd2 = New-Object Windows.Controls.ColumnDefinition; $cd2.Width = 'Auto'
    $sub.ColumnDefinitions.Add($cd1); $sub.ColumnDefinitions.Add($cd2)
    $subText = New-Text 'Include drivers' 12.5 '#344054' 'SemiBold'
    $subText.VerticalAlignment = 'Center'
    [void]$sub.Children.Add($subText)
    $drv = New-Object Windows.Controls.CheckBox
    $drv.Style = $win.FindResource('Switch')
    $drv.IsChecked = $true
    $drv.RenderTransform = New-Object Windows.Media.ScaleTransform(0.85, 0.85)
    $drv.RenderTransformOrigin = '1,0.5'
    [Windows.Automation.AutomationProperties]::SetName($drv, $subText.Text)
    [Windows.Controls.Grid]::SetColumn($drv, 1)
    [void]$sub.Children.Add($drv)
    [void]$wu.extra.Children.Add($sub)
    $S.sys.drivers = $drv
    $wu.switch.Add_Checked({ $script:UW.sys.drivers.IsEnabled = $true; Update-Summary })
    $wu.switch.Add_Unchecked({ $script:UW.sys.drivers.IsEnabled = $false; Update-Summary })
    if ($Facts.office -and $Facts.officeRetired) {
        # The report says this Office gets no more security fixes: no update changes that, so the step
        # starts off and says so. It still works, and it was paid for: nobody is told to remove it.
        $S.sys.office = Add-SystemCard 'E8A5' '#C4320A' '#FEF6EE' 'Microsoft Office' 'This version no longer gets security fixes, so there is nothing to update. It still works: keep it until you move to a newer Office or Microsoft 365.' $false $true '' ''
    } elseif ($Facts.office) { $S.sys.office = Add-SystemCard 'E8A5' '#C4320A' '#FEF6EE' 'Microsoft Office' 'Word, Excel, Outlook and the rest.' $true $true '' '' }
    if ($Facts.vendor) {
        # The maker's program that does this is named where it is seen; when it is not here yet, the
        # step starts off, so that it is only installed for a person who asks for it.
        $tool = 'Uses ' + $Facts.vendor + '''s own free update program, ' + $VendorTool[$Facts.vendor] + '. If it is not on this PC, it is installed and stays here.'
        if ($Facts.vendor -eq 'Dell') { $tool += ' An older edition is replaced.' }
        if ($Facts.vendor -eq 'Lenovo') { $tool = 'Uses Lenovo''s own update tool. If it is missing, it is downloaded.' }
        $S.sys.vendor = Add-SystemCard 'E7F8' '#5925DC' '#F4F3FF' ($Facts.vendor + ' drivers and BIOS') 'Keep the PC plugged in.' ([bool]$Facts.vendorReady) $true $tool 'info'
    } else {
        # No maker's tool for this PC: say so, and where its drivers and BIOS come from instead.
        $wuNote = 'Most drivers come through Windows Update, with "Include drivers" above.'
        if ($Facts.virtual) {
            $mTitle = 'Drivers and BIOS'; $mDesc = 'Not needed: this is a virtual machine.'; $mNote = 'Its drivers come with the virtual machine program and through Windows Update.'
        } elseif ($Facts.maker -eq 'Microsoft') {
            $mTitle = 'Surface drivers and firmware'; $mDesc = 'Microsoft sends these through Windows Update.'; $mNote = 'Keep "Include drivers" above turned on.'
        } elseif ($Facts.maker) {
            $mTitle = $Facts.maker + ' drivers and BIOS'; $mDesc = 'Not updated here: this app has the makers'' own update tools only for Dell, HP and Lenovo.'
            $mNote = $wuNote + ' For a BIOS update, use ' + $Facts.maker + '''s support website or app.'
        } else {
            $mTitle = 'Drivers and BIOS'; $mDesc = 'Not updated here: this PC does not say who made it (it may be home-built).'
            $mNote = $wuNote + ' For a BIOS update, use the support website of the PC''s maker (for a home-built PC, the motherboard''s maker).'
        }
        $S.sys.makerNote = Add-SystemCard 'E7F8' '#5925DC' '#F4F3FF' $mTitle $mDesc $false $false $mNote 'info'
        $S.sys.makerNote.switch.Visibility = 'Collapsed'
    }
    if ($Facts.windows10) {
        # In the report's words: only a Windows 10 that no longer gets fixes is told it does not.
        $why10 = "$($Facts.why10)"
        if (-not $why10) { $why10 = Get-Windows10Words '' }
        if ($Facts.win11Block) {
            $S.sys.win11 = Add-SystemCard 'E7F4' '#026AA2' '#F0F9FF' 'Upgrade to Windows 11' $why10 $false $false $Facts.win11Block 'warn'
        } elseif ($Facts.win11Verdict -eq 'no' -or $Facts.win11Verdict -eq 'fixable') {
            $S.win11Risk = @(('Microsoft does not support Windows 11 on this PC: ' + (Join-Words @($Facts.win11Reasons)) + '.'),
                'The app can tell setup to skip that check. The risk: this PC may stop getting updates, and some drivers or programs may stop working. Turn it on only if you accept that risk.')
            $S.sys.win11 = Add-SystemCard 'E7F4' '#B54708' '#FFFAEB' 'Windows 11 (not officially supported on this PC, but it will be installed)' $why10 $false $true ($S.win11Risk -join ' ') 'warn'
            $S.sys.win11.switch.Add_Checked({
                Show-Dialog 'Upgrade a PC that Microsoft does not support?' $script:UW.win11Risk 'Turn it on' 'Go back' 'win11risk'
            })
        } elseif ($Facts.win11Verdict -eq 'yes') {
            $S.sys.win11 = Add-SystemCard 'E7F4' '#026AA2' '#F0F9FF' 'Upgrade to Windows 11' ($why10 + ' Runs last; you click through setup.') $false $true ('Uses ' + $Facts.win11.label + '.') 'info'
        } else {
            $S.sys.win11 = Add-SystemCard 'E7F4' '#026AA2' '#F0F9FF' 'Upgrade to Windows 11' ($why10 + ' Runs last; you click through setup.') $false $true ('Uses ' + $Facts.win11.label + '. It could not be confirmed that this PC supports Windows 11, so setup skips its hardware check: the PC may not get every future update.') 'warn'
        }
    }
    foreach ($k in @('restore', 'office', 'vendor', 'win11')) { if ($S.sys[$k]) { $S.sys[$k].switch.Add_Click({ Update-Summary }) } }
    $wu.switch.Add_Click({ Update-Summary })
    $drv.Add_Click({ Update-Summary })

    # ---- programs
    $S.hasWinget = $HasWinget
    if (-not $HasWinget) { $S.WingetNote.Visibility = 'Visible' }
    $S.icons = $Icons
    $S.generation = 0
    $S.unknown = [int]$global:QacCoreUpd.Unknown
    Set-ProgramCheck $(if ($global:QacCoreUpd.CheckOk -eq $false) { 'failed' } else { 'ok' })
    $i = 0
    foreach ($r in $Rows) {
        $icon = $null
        if ($Icons.ContainsKey($r.name.ToLower())) { $icon = $Icons[$r.name.ToLower()] }
        $S.rows += (New-ProgramRow $r $icon $HasWinget $i)
        $i++
    }
    $nUpd = @($Rows | Where-Object { $_.canUpdate }).Count
    Update-SuggestedCount
    Set-TabLabel $S.TabUpdates 'Updates' $nUpd
    Set-TabLabel $S.TabAll 'All programs' $Rows.Count
    $S.TabSuggested.Add_Checked({ $script:UW.filter = 'suggested'; Update-Filter })
    $S.TabUpdates.Add_Checked({ $script:UW.filter = 'updates'; Update-Filter })
    $S.TabAll.Add_Checked({ $script:UW.filter = 'all'; Update-Filter })
    $S.Search.Add_TextChanged({ Update-Filter })
    Update-Filter
    Update-Summary

    # ---- buttons
    $S.BtnSecond.Add_Click({ Invoke-SecondButton })
    $S.BtnMain.Add_Click({ Invoke-MainButton })
    $S.BtnNet.Add_Click({ Start-BannerCheck })
    # (The run gets this setting too, so what fails in it is not put down to the internet.)
    $S.DlgGoOn.Add_Click({ $global:QacCoreUpd.NetAnyway = $true; Close-Dialog; Show-StartOnline })
    $S.DlgNo.Add_Click({ Invoke-DialogNo })
    $S.DlgYes.Add_Click({ Invoke-DialogYes })
    # In a question Esc is its "No", or its only button, and the arrow and page keys scroll its words.
    $win.Add_PreviewKeyDown({
        param($sender, $e)
        $S = $script:UW
        if ($S.Overlay.Visibility -ne 'Visible') { return }
        $e.Handled = $true
        if ($e.Key -eq 'Escape') { if ($S.DlgNo.Visibility -eq 'Visible') { Invoke-DialogNo } else { Invoke-DialogYes } }
        elseif ($e.Key -eq 'Up') { $S.DlgScroll.LineUp() }
        elseif ($e.Key -eq 'Down') { $S.DlgScroll.LineDown() }
        elseif ($e.Key -eq 'PageUp') { $S.DlgScroll.PageUp() }
        elseif ($e.Key -eq 'PageDown') { $S.DlgScroll.PageDown() }
        elseif ($e.Key -eq 'Home') { $S.DlgScroll.ScrollToTop() }
        elseif ($e.Key -eq 'End') { $S.DlgScroll.ScrollToBottom() }
        else { $e.Handled = $false }
    })
    # Back from another page, a question that is open gets the keyboard (as soon as it can be seen).
    $win.Add_IsVisibleChanged({
        [void]$script:UW.win.Dispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::Input, [Action]{
            $S = $script:UW
            if ($S.win.IsVisible -and $S.Overlay.Visibility -eq 'Visible' -and -not $S.Overlay.IsKeyboardFocusWithin) { [void]$S.dialogFirst.Focus() }
        })
    })
    # The app has no Cancel here; its own pages are the way out. Restart later and Continue come with the done screen.
    $S.BtnSecond.Visibility = 'Collapsed'
    $S.loadedOnce = $false
    $win.Add_Loaded({ if (-not $script:UW.loadedOnce) { $script:UW.loadedOnce = $true; Start-BannerCheck } })
    $Embed.host.Content = $win
    return $S
}

function Set-Stepper([int]$Active) {
    $S = $script:UW
    $S.Stepper.Children.Clear()
    $names = @('Choose', 'Update', 'Done')
    for ($i = 1; $i -le 3; $i++) {
        if ($i -gt 1) {
            $line = New-Object Windows.Controls.Border
            $line.Width = 26; $line.Height = 2; $line.CornerRadius = 1; $line.Margin = '10,0'
            $line.Background = Get-Brush $(if ($i -le $Active) { '#2563EB' } else { '#D0D5DD' })
            [void]$S.Stepper.Children.Add($line)
        }
        $sp = New-Object Windows.Controls.StackPanel
        $sp.Orientation = 'Horizontal'
        $circle = New-Object Windows.Controls.Border
        $circle.Width = 24; $circle.Height = 24; $circle.CornerRadius = 12
        if ($i -lt $Active -or ($i -eq 3 -and $Active -eq 3)) {
            $circle.Background = Get-Brush '#2563EB'
            $circle.Child = New-Glyph 'E73E' 11 '#FFFFFF'
        } elseif ($i -eq $Active) {
            $circle.Background = Get-Brush '#2563EB'
            $t = New-Text "$i" 12 '#FFFFFF' 'SemiBold'; $t.HorizontalAlignment = 'Center'; $t.VerticalAlignment = 'Center'
            $circle.Child = $t
        } else {
            $circle.BorderBrush = Get-Brush '#D0D5DD'; $circle.BorderThickness = 1.5
            $t = New-Text "$i" 12 '#667085' 'SemiBold'; $t.HorizontalAlignment = 'Center'; $t.VerticalAlignment = 'Center'
            $circle.Child = $t
        }
        [void]$sp.Children.Add($circle)
        $lbl = New-Text $names[$i - 1] 13 $(if ($i -le $Active) { '#101828' } else { '#667085' }) $(if ($i -eq $Active) { 'SemiBold' } else { 'Normal' })
        $lbl.Margin = '8,0,0,0'
        $lbl.VerticalAlignment = 'Center'
        [void]$sp.Children.Add($lbl)
        [void]$S.Stepper.Children.Add($sp)
    }
}

function Set-TabLabel($Tab, [string]$Text, [int]$Count) {
    $sp = New-Object Windows.Controls.StackPanel
    $sp.Orientation = 'Horizontal'
    $t = New-Object Windows.Controls.TextBlock
    $t.Text = $Text
    [void]$sp.Children.Add($t)
    $c = New-Object Windows.Controls.Border
    $c.CornerRadius = 9; $c.Padding = '7,0,7,1'; $c.Margin = '7,0,0,0'; $c.Background = Get-Brush '#F2F4F7'; $c.VerticalAlignment = 'Center'
    $ct = New-Text "$Count" 11.5 '#475467' 'SemiBold'
    $c.Child = $ct
    [void]$sp.Children.Add($c)
    $Tab.Content = $sp
    [Windows.Automation.AutomationProperties]::SetName($Tab, "$Text, $Count")
}

# ------------------------------------------------------------------ internet --

# Checks the internet without freezing the window, then runs $Then with the answer.
function Invoke-NetCheck([scriptblock]$Then) {
    $S = $script:UW
    $S.netCheck = Start-NetCheck
    $S.netThen = $Then
    if (-not $S.netTimer) {
        $S.netTimer = New-Object Windows.Threading.DispatcherTimer
        $S.netTimer.Interval = [TimeSpan]::FromMilliseconds(200)
        $S.netTimer.Add_Tick({
            $ok = Get-NetCheck $script:UW.netCheck
            if ($null -eq $ok) { return }
            $script:UW.netTimer.Stop()
            # How many checks in a row found no internet.
            $script:UW.netFails = $(if ($ok) { 0 } else { 1 + $script:UW.netFails })
            & $script:UW.netThen $ok
        })
    }
    $S.netTimer.Start()
}

function Start-BannerCheck {
    $script:UW.BtnNet.IsEnabled = $false
    Invoke-NetCheck {
        param($ok)
        $S = $script:UW
        $S.BtnNet.IsEnabled = $true
        # (This check takes the place of one that Start was waiting for.)
        Update-Summary
        if ($ok) {
            $S.NetBanner.Visibility = 'Collapsed'
            # The list was made without the internet, or the check failed: look again.
            if ($S.programCheck -ne 'ok') { Update-ProgramList }
        } else {
            Set-ProgramCheck 'offline'
            $S.NetBanner.Visibility = 'Visible'
            Update-Filter
        }
    }
}

# Asks winget again, in the background, and rebuilds the program list (choices made are kept).
function Update-ProgramList {
    $S = $script:UW
    if (-not $S.hasWinget -or $S.refresh -or $S.working -or $S.finished) { return }
    $settings = @{}
    foreach ($k in $global:QacCoreUpd.Keys) { $settings[$k] = $global:QacCoreUpd[$k] }
    $settings.Windowed = $true
    $rs = [runspacefactory]::CreateRunspace()
    $rs.Open()
    $ps = [powershell]::Create()
    $ps.Runspace = $rs
    [void]$ps.AddScript({
        param($Core, $Settings)
        . $Core
        Initialize-Upd $Settings
        if (-not $Settings.AppUpdatesFile) { [void](Invoke-Quiet $Settings.Winget 'source update --name winget --disable-interactivity' 120) }
        $apps = @(Get-InstalledPrograms)
        $updates = Get-WingetUpdates
        $rows = Get-Choices $apps $updates.list (Get-ProgramReview $apps)
        @{ rows = $rows; ok = [bool]$updates.ok; unknown = $updates.unknown }
    }).AddArgument($S.corePath).AddArgument($settings)
    $S.refresh = @{ ps = $ps; async = $ps.BeginInvoke() }
    $S.BtnMain.IsEnabled = $false
    $S.Summary.Text = $(if (-not $S.netFails) { 'Connected. ' }) + 'Looking for program updates...'
    $S.WingetNote.Visibility = 'Collapsed'
    Update-Filter
    $t = New-Object Windows.Threading.DispatcherTimer
    $t.Interval = [TimeSpan]::FromMilliseconds(300)
    $S.refreshTimer = $t
    $t.Add_Tick({
        $S = $script:UW
        if (-not $S.refresh.async.IsCompleted) { return }
        $S.refreshTimer.Stop()
        $found = $null
        try { $found = @($S.refresh.ps.EndInvoke($S.refresh.async))[-1] } catch {}
        try { $S.refresh.ps.Runspace.Dispose(); $S.refresh.ps.Dispose() } catch {}
        $S.refresh = $null
        $S.unknown = [int]$found.unknown
        Set-ProgramCheck $(if ($found.ok) { 'ok' } else { 'failed' })
        if ($found.rows) { Set-ProgramRows $found.rows } else { Update-Filter }
        Update-Summary
        # Start was pressed meanwhile: now that the list is known, its question.
        if ($S.askWhenListed) { $S.askWhenListed = $false; Show-StartDialog }
    })
    $t.Start()
}

# Whether newer versions could be looked up: ok, offline or failed. Without that, nothing is
# ever called up to date.
function Set-ProgramCheck([string]$State) {
    $S = $script:UW
    $S.programCheck = $State
    if (-not $S.hasWinget) { return }
    if ($State -eq 'ok') { $S.WingetNote.Visibility = 'Collapsed'; return }
    $S.WingetText.Text = Get-CheckFailedText
    $S.WingetNote.Visibility = 'Visible'
}

function Get-CheckFailedText {
    $S = $script:UW
    $why = 'winget (Microsoft''s app installer) did not answer. To try again, close this app, open it again and choose Updates.'
    if ($S.programCheck -eq 'offline') { $why = 'this PC isn''t connected to the internet.' }
    elseif (-not $S.hasWinget) { $why = 'winget (Microsoft''s app installer) is not working on this PC.' }
    return 'Couldn''t check for program updates: ' + $why
}

# Which program a row is: its uninstall entry, or else its name and account (two people can have
# the same program).
function Get-RowKey($R) { if ($R.key) { return "$($R.key)" } return ("$($R.name)|$($R.sid)|$($R.owner)") }

function Set-ProgramRows($Rows) {
    $S = $script:UW
    $chosen = @{}
    foreach ($e in $S.rows) { if ($e.touched) { $chosen[(Get-RowKey $e.data)] = $e.data.action } }
    $S.ProgramList.Children.Clear()
    $S.rows = @()
    $i = 0
    foreach ($r in $Rows) {
        $icon = $null
        if ($S.icons.ContainsKey($r.name.ToLower())) { $icon = $S.icons[$r.name.ToLower()] }
        $was = $chosen[(Get-RowKey $r)]
        if ($was -eq 'update' -and -not $r.canUpdate) { $was = $null }
        if ($was) { $r.action = $was }
        $entry = New-ProgramRow $r $icon $S.hasWinget ($i + 10000 * ++$S.generation)
        $entry.touched = [bool]$was
        $S.rows += $entry
        $i++
    }
    Update-SuggestedCount
    Set-TabLabel $S.TabUpdates 'Updates' @($Rows | Where-Object { $_.canUpdate }).Count
    Set-TabLabel $S.TabAll 'All programs' @($Rows).Count
    Update-Filter
}

function Update-SuggestedCount {
    $S = $script:UW
    $n = @($S.rows | Where-Object { $_.data.action -ne 'ignore' -and $_.data.suggested }).Count
    # A program ignored before (not suggested) that is switched back counts again.
    $n += @($S.rows | Where-Object { $_.data.action -ne 'ignore' -and -not $_.data.suggested -and $_.data.wasSuggested }).Count
    Set-TabLabel $S.TabSuggested 'Suggested' $n
}

# Small screens (docs\DESIGN.md "Small screens"). The heading: in a narrow page its steps (Choose,
# Update, Done) go above it, so the words keep the width; in a short one it is smaller. The choose
# screen: when there is not room for both columns with a few programs showing (narrow, or short), it
# becomes one column that scrolls as a whole, the Windows cards two to a row above the programs.
function Update-UpdateFit {
    $S = $script:UW
    if (-not $S -or -not $S.win) { return }
    $w = $S.win.ActualWidth; $h = $S.win.ActualHeight
    if ($S.qac -and $S.HeadTitle -and $S.Stepper -and $w -gt 0 -and $h -gt 0) {
        $narrow = $w -lt 800
        $short = $h -lt 620
        $key = "$narrow/$short"
        if ($S.headFit -ne $key) {
            $S.headFit = $key
            $g = $S.Stepper.Parent
            if ($g.RowDefinitions.Count -lt 2) { foreach ($i in 0..1) { $rd = New-Object Windows.Controls.RowDefinition; $rd.Height = 'Auto'; $g.RowDefinitions.Add($rd) } }
            $words = $S.HeadTitle.Parent
            if ($narrow) {
                [Windows.Controls.Grid]::SetColumn($S.Stepper, 1); [Windows.Controls.Grid]::SetRow($words, 1)
                $S.Stepper.HorizontalAlignment = 'Left'; $S.Stepper.Margin = $(if ($short) { '0,0,0,8' } else { '0,0,0,14' })
            } else {
                [Windows.Controls.Grid]::SetColumn($S.Stepper, 2); [Windows.Controls.Grid]::SetRow($words, 0)
                $S.Stepper.HorizontalAlignment = 'Stretch'; $S.Stepper.Margin = '16,10,0,0'
            }
            $S.HeadTitle.FontSize = $(if ($short) { 26 } else { 34 })
            $S.HeadSub.FontSize = $(if ($short) { 14 } else { 16 })
            $S.HeadSub.Margin = $(if ($short) { '0,4,0,0' } else { '0,8,0,0' })
            if ($S.HeadBar) { $S.HeadBar.Padding = $(if ($short) { '40,16,40,0' } else { '40,30,40,4' }) }
        }
    }
    if (-not $S.ChooseScroll -or -not $S.ProgramCard) { return }
    $cw = $S.ChooseScroll.ActualWidth; $ch = $S.ChooseScroll.ActualHeight
    if ($cw -le 0 -or $ch -le 0) { return }
    $compact = ($cw -lt 760 -or $ch -lt 470)
    if ($S.compact -eq $compact) { return }
    $S.compact = $compact
    $cs = $S.ChooseScreen
    if ($compact) {
        $cs.ColumnDefinitions[0].Width = '*'; $cs.ColumnDefinitions[1].Width = '0'; $cs.ColumnDefinitions[2].Width = '0'
        $cs.RowDefinitions[1].Height = 'Auto'
        [Windows.Controls.Grid]::SetRow($S.ProgramCard, 2); [Windows.Controls.Grid]::SetColumn($S.ProgramCard, 0)
        $S.ProgramCard.Margin = '0,8,0,0'
        $S.ChooseScroll.VerticalScrollBarVisibility = 'Auto'
    } else {
        $cs.ColumnDefinitions[0].Width = '300'; $cs.ColumnDefinitions[1].Width = '14'; $cs.ColumnDefinitions[2].Width = '*'
        $cs.RowDefinitions[1].Height = '*'
        [Windows.Controls.Grid]::SetRow($S.ProgramCard, 1); [Windows.Controls.Grid]::SetColumn($S.ProgramCard, 2)
        $S.ProgramCard.Margin = '0'
        $S.ChooseScroll.ScrollToTop()
        # Two columns: each scrolls on its own (their scroll bars show when needed), so the
        # screen as a whole does not.
        $S.ChooseScroll.VerticalScrollBarVisibility = 'Disabled'
    }
    Update-SystemListWidth
}

# The Windows cards: as wide as the column, or two to a row in the one-column choose screen.
function Update-SystemListWidth {
    $S = $script:UW
    $wp = $S.SystemList
    if (-not ($wp -is [Windows.Controls.WrapPanel]) -or $wp.ActualWidth -le 0) { return }
    $w = $wp.ActualWidth
    $iw = $(if ($S.compact -and $w -ge 520) { [Math]::Floor($w / 2) } else { [Math]::Floor($w) })
    if ([double]::IsNaN($wp.ItemWidth) -or [Math]::Abs($wp.ItemWidth - $iw) -ge 1) { $wp.ItemWidth = $iw }
}

# A card on the left: icon, title, description, switch, and room for more (extra).
function Add-SystemCard([string]$Glyph, [string]$Tint, [string]$TintBg, [string]$Title, [string]$Desc, [bool]$Checked, [bool]$Enabled, [string]$Note, [string]$NoteKind) {
    $S = $script:UW
    $card = New-Object Windows.Controls.Border
    $card.Style = $S.win.FindResource('Card')
    $card.Margin = '0,0,10,8'
    $card.Padding = '14,12,14,12'
    $g = New-Object Windows.Controls.Grid
    foreach ($w in @('Auto', '*', 'Auto')) { $cd = New-Object Windows.Controls.ColumnDefinition; $cd.Width = $w; $g.ColumnDefinitions.Add($cd) }
    $tile = New-Object Windows.Controls.Border
    $tile.Width = 36; $tile.Height = 36; $tile.CornerRadius = 9; $tile.VerticalAlignment = 'Top'
    $tile.Background = Get-Brush $TintBg
    $tile.Child = New-Glyph $Glyph 16 $Tint
    [void]$g.Children.Add($tile)
    $sp = New-Object Windows.Controls.StackPanel
    $sp.Margin = '12,0,12,0'
    [Windows.Controls.Grid]::SetColumn($sp, 1)
    $head = New-Text $Title 13.5 '#101828' 'SemiBold'
    $head.TextWrapping = 'Wrap'
    [void]$sp.Children.Add($head)
    $d = New-Text $Desc 12.5 '#667085'
    $d.TextWrapping = 'Wrap'; $d.Margin = '0,2,0,0'
    [void]$sp.Children.Add($d)
    if ($Note) {
        $nb = New-Object Windows.Controls.Border
        $nb.CornerRadius = 8; $nb.Padding = '10,7'; $nb.Margin = '0,10,0,0'
        if ($NoteKind -eq 'warn') { $nb.Background = Get-Brush '#FFFAEB'; $nt = New-Text $Note 12 '#93370D' }
        else { $nb.Background = Get-Brush '#F2F4F7'; $nt = New-Text $Note 12 '#475467' }
        $nt.TextWrapping = 'Wrap'
        $nb.Child = $nt
        [void]$sp.Children.Add($nb)
    }
    $extra = New-Object Windows.Controls.StackPanel
    [void]$sp.Children.Add($extra)
    [void]$g.Children.Add($sp)
    $sw = New-Object Windows.Controls.CheckBox
    $sw.Style = $S.win.FindResource('Switch')
    $sw.IsChecked = $Checked
    $sw.IsEnabled = $Enabled
    $sw.VerticalAlignment = 'Top'
    $sw.Margin = '0,6,0,0'
    # (What a screen reader says; the same for the other controls without words of their own.)
    [Windows.Automation.AutomationProperties]::SetName($sw, $Title)
    [Windows.Controls.Grid]::SetColumn($sw, 2)
    [void]$g.Children.Add($sw)
    $card.Child = $g
    [void]$S.SystemList.Children.Add($card)
    return @{ card = $card; switch = $sw; extra = $extra }
}

# A program's name without a language tag or a version at its end, as in "Microsoft Office Home
# and Student 2021 - en-us" or "Microsoft Visual C++ v14 Redistributable (x64) - 14.50.35719".
function Get-ShortName([string]$Name) {
    $n = "$Name".Trim()
    $n = $n -replace '\s+-\s+[a-z]{2,3}-[a-z]{2,4}$', ''
    $n = $n -replace '\s+-\s+v?\d+(\.\d+)+$', ''
    if (-not $n) { return "$Name" }
    return $n
}

# The first sentence of a reason, cut at its first comma when it is long: one short line under a
# program's name. The whole reason is in the row's tooltip.
function Get-ShortLine([string]$Text) {
    $t = "$Text".Trim()
    if (-not $t) { return '' }
    $m = [regex]::Match($t, '^.+?[.!?](?=\s|$)')
    if ($m.Success) { $t = $m.Value }
    if ($t.Length -gt 72) {
        $c = $t.IndexOf(', ')
        if ($c -ge 12) { $t = $t.Substring(0, $c) + '.' }
    }
    return $t
}

# One program: icon, name, a badge and one short line, and Update / Remove / Keep. The versions and
# the whole reason are in its tooltip; "Don't suggest it again" is in its "..." menu.
function New-ProgramRow($R, [string]$Icon, [bool]$HasWinget, [int]$Index) {
    $S = $script:UW
    $row = New-Object Windows.Controls.Border
    $row.Padding = '0,10,18,10'
    $row.Margin = '8,0,6,0'
    $row.CornerRadius = 8
    $row.Background = Get-Brush '#00FFFFFF'
    $g = New-Object Windows.Controls.Grid
    foreach ($w in @('4', '14', 'Auto', '*', 'Auto', 'Auto')) { $cd = New-Object Windows.Controls.ColumnDefinition; $cd.Width = $w; $g.ColumnDefinitions.Add($cd) }
    $bar = New-Object Windows.Controls.Border
    $bar.CornerRadius = 2
    $bar.Margin = '0,4'
    [void]$g.Children.Add($bar)
    $iconEl = New-AppIcon $R.name $Icon
    $iconEl.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($iconEl, 2)
    [void]$g.Children.Add($iconEl)

    $sp = New-Object Windows.Controls.StackPanel
    $sp.Margin = '14,0,14,0'
    $sp.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($sp, 3)
    $name = New-Text (Get-ShortName $R.name) 13.5 '#101828' 'SemiBold'
    # One line: a long name ends in ... and is shown whole when pointed at.
    $name.TextTrimming = 'CharacterEllipsis'
    [void]$sp.Children.Add($name)
    # The badge, then one short line: on the next line when it does not fit beside the badge. Calm
    # colours: amber asks for a look, grey is for information, blue is an update.
    $line = New-Object Windows.Controls.WrapPanel
    $line.Margin = '0,3,0,0'
    $badge = $null
    switch ($R.kind) {
        'pup' { $badge = New-Badge 'You may not want it' '#FFFAEB' '#B54708' }
        'remote' { $badge = New-Badge 'Remote access' '#FFFAEB' '#B54708' }
        'old' { $badge = New-Badge $(if ($R.verdict -eq 'update') { 'Old version' } else { 'No security fixes' }) '#FFFAEB' '#B54708' }
        'unknown' { $badge = New-Badge 'Unknown maker' '#F2F4F7' '#344054' }
        'needed' { $badge = New-Badge 'System' '#F2F4F7' '#344054' }
        'flag' { if ($R.verdict -eq 'remove') { $badge = New-Badge 'Not needed' '#FFFAEB' '#B54708' } else { $badge = New-Badge 'Up to you' '#F2F4F7' '#344054' } }
    }
    if (-not $badge -and $R.canUpdate) { $badge = New-Badge 'Update available' '#EFF4FF' '#175CD3' }
    if ($badge) { $badge.VerticalAlignment = 'Top'; $badge.Margin = '0,1,8,2'; [void]$line.Children.Add($badge) }
    # Why it cannot be changed here, or why it is suggested, in a few words.
    $short = $(if ($R.lock) { Get-ShortLine $R.lock } elseif ($R.kind -ne 'unknown') { Get-ShortLine $R.why } else { '' })
    $notLooked = ''
    if ($R.unchecked -and -not $R.lock) { $notLooked = 'Installed for ' + $(if ($R.owner) { $R.owner } else { 'another account' }) + ' only, and not checked for updates.' }
    if (-not $short) { $short = $notLooked }
    $it = New-Text $short 12.5 '#667085'
    $it.TextWrapping = 'Wrap'
    $it.VerticalAlignment = 'Top'
    [void]$line.Children.Add($it)
    [void]$sp.Children.Add($line)
    # The details, for whoever points at the row: the full name, the versions and the whole reason.
    $tip = @()
    if ($name.Text -ne $R.name -or $R.name.Length -gt 28) { $tip += $R.name }
    if ($R.canUpdate -and $R.available) { $tip += ('Version ' + ("$($R.version)".Trim() + $script:Arrow + $R.available).Trim()) }
    elseif ($R.version) { $tip += ('Version ' + $R.version) }
    if ($R.lock) { $tip += $R.lock }
    if ($R.why) { $tip += $R.why }
    if ($notLooked) { $tip += $notLooked }
    if ($tip.Count) { $sp.ToolTip = ($tip -join [Environment]::NewLine) }
    [void]$g.Children.Add($sp)

    $entry = @{ el = $row; data = $R; bar = $bar; search = ($R.name.ToLower()); info = $it; short = $short; line = $line; hasBadge = [bool]$badge }
    $opts = @()
    if ($R.canUpdate -and $HasWinget) { $opts += , @('update', 'Update', 'SegUpdate') }
    if ($R.canRemove) { $opts += , @('remove', 'Remove', 'SegRemove') }
    if ($opts.Count -eq 0) { $R.action = $(if ($R.action -eq 'ignore') { 'ignore' } else { 'keep' }) }
    $fixed = $R.system -and $opts.Count -eq 0
    $opts += , @('keep', 'Keep', 'SegKeep')
    $seg = New-Object Windows.Controls.Border
    $seg.CornerRadius = 8
    $seg.Background = Get-Brush '#F2F4F7'
    $seg.Padding = '3'
    $seg.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($seg, 4)
    $segs = New-Object Windows.Controls.StackPanel
    $segs.Orientation = 'Horizontal'
    foreach ($o in $opts) {
        $rb = New-Object Windows.Controls.RadioButton
        $rb.GroupName = 'p' + $Index
        $rb.Style = $S.win.FindResource($o[2])
        $rb.Content = $o[1]
        [Windows.Automation.AutomationProperties]::SetName($rb, $o[1] + ' ' + $name.Text)
        $rb.Tag = @{ entry = $entry; action = $o[0] }
        if ($o[0] -eq 'keep') { $entry.keepBtn = $rb }
        if ($o[0] -eq 'keep' -and $opts.Count -eq 1) { $rb.ToolTip = $(if ($R.lock) { $R.lock } else { 'This program cannot be changed here.' }) }
        # A program no longer suggested is kept as it is: Keep is the choice shown for it.
        if ($R.action -eq $o[0] -or ($o[0] -eq 'keep' -and $R.action -eq 'ignore')) { $rb.IsChecked = $true }
        $rb.Add_Checked({
            param($sender, $e)
            $entry = $sender.Tag.entry
            $entry.data.action = $sender.Tag.action
            $entry.touched = $true
            Set-RowLook $entry
            Update-SuggestedCount
            Update-Summary
        })
        [void]$segs.Children.Add($rb)
    }
    $seg.Child = $segs
    if ($fixed) {
        $R.action = 'keep'
        $seg = New-Text 'No change' 12.5 '#98A2B3'
        $seg.VerticalAlignment = 'Center'
        $seg.Margin = '0,0,12,0'
        $seg.ToolTip = $R.lock
        [Windows.Controls.Grid]::SetColumn($seg, 4)
    }
    [void]$g.Children.Add($seg)
    if (-not $fixed) {
        $more = New-Object Windows.Controls.Button
        $more.Style = $S.win.FindResource('IconButton')
        $more.ToolTip = 'More'
        [Windows.Automation.AutomationProperties]::SetName($more, 'More for ' + $name.Text)
        $more.VerticalAlignment = 'Center'
        $more.Margin = '6,0,-10,0'
        $more.Tag = $entry
        $more.Add_Click({ param($sender, $e) Show-ProgramMenu $sender })
        [Windows.Controls.Grid]::SetColumn($more, 5)
        [void]$g.Children.Add($more)
    }
    $row.Child = $g
    $row.Add_MouseEnter({ param($sender, $e) $sender.Background = Get-Brush '#F9FAFB' })
    $row.Add_MouseLeave({ param($sender, $e) $sender.Background = Get-Brush '#00FFFFFF' })
    Set-RowLook $entry
    [void]$S.ProgramList.Children.Add($row)
    return $entry
}

# A row's "..." menu: stop suggesting the program (it is kept as it is), or suggest it again.
function New-ProgramMenu($Entry) {
    $menu = New-Object Windows.Controls.ContextMenu
    $mi = New-Object Windows.Controls.MenuItem
    $mi.Header = $(if ($Entry.data.action -eq 'ignore') { 'Suggest it again' } else { 'Don''t suggest it again' })
    $mi.Tag = $Entry
    $mi.Add_Click({
        param($sender, $e)
        $entry = $sender.Tag
        $ignore = $entry.data.action -ne 'ignore'
        # Keep is shown either way; choosing it first, so its own handler does not undo this.
        if ($entry.keepBtn) { $entry.keepBtn.IsChecked = $true }
        $entry.data.action = $(if ($ignore) { 'ignore' } else { 'keep' })
        $entry.touched = $true
        # Kept from now on, whether or not Start is pressed.
        Save-Choice $entry.data $entry.data.action
        Set-RowLook $entry
        Update-SuggestedCount
        Update-Summary
    })
    [void]$menu.Items.Add($mi)
    return $menu
}

function Show-ProgramMenu($Button) {
    $menu = New-ProgramMenu $Button.Tag
    $menu.PlacementTarget = $Button
    $menu.Placement = 'Bottom'
    $menu.IsOpen = $true
}

function Set-RowLook($Entry) {
    switch ($Entry.data.action) {
        'update' { $Entry.bar.Background = Get-Brush '#2563EB' }
        'remove' { $Entry.bar.Background = Get-Brush '#F79009' }
        default { $Entry.bar.Background = Get-Brush '#00FFFFFF' }
    }
    if ($Entry.info) {
        $t = $(if ($Entry.data.action -eq 'ignore') { 'Won''t be suggested again.' } else { $Entry.short })
        $Entry.info.Text = $t
        $Entry.line.Visibility = $(if ($t -or $Entry.hasBadge) { 'Visible' } else { 'Collapsed' })
    }
}

# What the look for newer versions left out, as sentences; '' when it covered every program.
function Get-NotCheckedText {
    $S = $script:UW
    $others = @($S.rows | Where-Object { $_.data.unchecked }).Count
    $t = @()
    if ($S.unknown) { $t += (Get-Plural $S.unknown 'program' 'programs') + ' could not be checked.' }
    if ($others) { $t += (Get-Plural $others 'program' 'programs') + ' of another account ' + $(if ($others -eq 1) { 'was' } else { 'were' }) + ' not checked.' }
    return ($t -join ' ')
}

function Update-Filter {
    $S = $script:UW
    $q = "$($S.Search.Text)".Trim().ToLower()
    $shown = 0
    foreach ($e in $S.rows) {
        $ok = $true
        if ($S.filter -eq 'suggested') { $ok = $e.data.action -ne 'ignore' -and ($e.data.wasSuggested -or $e.data.suggested -or $e.data.action -ne 'keep') }
        elseif ($S.filter -eq 'updates') { $ok = $e.data.canUpdate }
        if ($ok -and $q) { $ok = $e.search.Contains($q) }
        if ($ok) { $e.el.Visibility = 'Visible'; $shown++ } else { $e.el.Visibility = 'Collapsed' }
    }
    if ($shown -eq 0) {
        $S.EmptyState.Visibility = 'Visible'
        if ($q) { $S.EmptyTitle.Text = 'No programs match'; $S.EmptyText.Text = 'Try another name, or look under All programs.' }
        elseif ($S.refresh) { $S.EmptyTitle.Text = 'Looking for updates'; $S.EmptyText.Text = 'This takes a minute or so.' }
        elseif ($S.programCheck -ne 'ok' -or -not $S.hasWinget) { $S.EmptyTitle.Text = 'Updates not checked'; $S.EmptyText.Text = Get-CheckFailedText }
        else {
            $left = Get-NotCheckedText
            if ($S.filter -eq 'updates') {
                $S.EmptyTitle.Text = $(if ($left) { 'No updates found' } else { 'Everything is up to date' })
                $S.EmptyText.Text = ('winget found no newer versions of the programs on this PC. ' + $left).Trim()
            } else {
                $S.EmptyTitle.Text = 'Nothing to suggest'
                $S.EmptyText.Text = $(if ($left) { 'No updates were found and nothing looks out of place. ' + $left } else { 'Every program is up to date and nothing looks out of place.' })
            }
        }
        $look = '#FFFAEB', '#B54708', 0xE7BA
        if ($q -or ($S.programCheck -eq 'ok' -and $S.hasWinget)) { $look = '#ECFDF3', '#067647', 0xE73E }
        elseif ($S.refresh) { $look = '#EFF4FF', '#1D4ED8', 0xE721 }
        $S.EmptyRing.Background = Get-Brush $look[0]
        $S.EmptyGlyph.Foreground = Get-Brush $look[1]
        $S.EmptyGlyph.Text = [string][char]$look[2]
    } else { $S.EmptyState.Visibility = 'Collapsed' }
    $S.ProgramScroll.ScrollToTop()
}

function Get-Selection {
    $S = $script:UW
    $sel = @{ updates = @(); removals = @(); system = @() }
    foreach ($e in $S.rows) {
        if ($e.data.action -eq 'update' -and $e.data.canUpdate -and $S.hasWinget) { $sel.updates += $e.data }
        elseif ($e.data.action -eq 'remove' -and $e.data.canRemove) { $sel.removals += $e.data }
    }
    if ($S.sys.windows.switch.IsChecked) { $sel.system += 'Windows updates' }
    if ($S.sys.office -and $S.sys.office.switch.IsChecked) { $sel.system += 'Office' }
    if ($S.sys.vendor -and $S.sys.vendor.switch.IsChecked) { $sel.system += ($S.facts.vendor + ' drivers') }
    if ($S.sys.win11 -and $S.sys.win11.switch.IsChecked) { $sel.system += 'Windows 11' }
    return $sel
}

function Update-Summary {
    $S = $script:UW
    # (While programs are looked up again, Start waits for the list.)
    if ($S.working -or $S.finished -or $S.refresh) { return }
    $sel = Get-Selection
    $parts = @()
    if ($sel.updates.Count) { $parts += ('update ' + (Get-Plural $sel.updates.Count 'program' 'programs')) }
    if ($sel.removals.Count) { $parts += ('remove ' + (Get-Plural $sel.removals.Count 'program' 'programs')) }
    $sys = @()
    if ($S.sys.windows.switch.IsChecked) { $sys += 'Windows' }
    if ($S.sys.office -and $S.sys.office.switch.IsChecked) { $sys += 'Office' }
    if ($S.sys.vendor -and $S.sys.vendor.switch.IsChecked) { $sys += ($S.facts.vendor + ' drivers') }
    if ($sys.Count) { $parts += ('update ' + (Join-Words $sys)) }
    if ($S.sys.win11 -and $S.sys.win11.switch.IsChecked) { $parts += 'start the Windows 11 upgrade' }
    $S.BtnMain.IsEnabled = $true
    # Short: the restore point has its own card.
    if ($parts.Count) { $S.Summary.Text = 'Start will ' + (Join-Words $parts) + '.' }
    else { $S.Summary.Text = 'Nothing is chosen yet.'; $S.BtnMain.IsEnabled = $false }
    $S.Summary.ToolTip = $S.Summary.Text
}

# A question over the page. It has the keyboard until it is closed (Close-Dialog), first on the button
# that changes nothing.
function Show-Dialog([string]$Title, $Lines, [string]$YesText, [string]$NoText, [string]$Mode) {
    $S = $script:UW
    # Where the keyboard goes back to. (Start loses it while the internet is checked.)
    $at = [Windows.Input.Keyboard]::FocusedElement
    $S.dialogBack = $(if ($at -is [Windows.UIElement] -and $S.win.IsAncestorOf($at)) { $at } else { $S.BtnMain })
    $S.DlgTitle.Text = $Title
    $S.DlgBody.Children.Clear()
    $say = $Title
    foreach ($l in $Lines) {
        if ($l -is [string]) {
            $t = New-Text $l 13 '#475467'
            $t.TextWrapping = 'Wrap'; $t.Margin = '0,0,0,8'
            [void]$S.DlgBody.Children.Add($t)
            $say += "`n" + $l
        } else { [void]$S.DlgBody.Children.Add($l); $say += "`n" + $l.Tag }
    }
    $S.DlgYes.Content = $YesText
    if ($NoText) { $S.DlgNo.Content = $NoText; $S.DlgNo.Visibility = 'Visible' } else { $S.DlgNo.Visibility = 'Collapsed' }
    $S.DlgGoOn.Visibility = $(if ($Mode -eq 'offline' -and $S.netFails -gt 1) { 'Visible' } else { 'Collapsed' })
    $S.dialogMode = $Mode
    $S.DlgScroll.ScrollToTop()
    $S.Overlay.Visibility = 'Visible'
    # (A screen reader says the question with the button.)
    $first = $(if ($NoText) { $S.DlgNo } else { $S.DlgYes })
    [Windows.Automation.AutomationProperties]::SetHelpText($first, $say)
    $S.dialogFirst = $first
    [void]$first.Focus()
}

function Close-Dialog {
    $S = $script:UW
    $S.Overlay.Visibility = 'Collapsed'
    [void]$S.dialogBack.Focus()
}

# A line in the confirmation: a colored dot, a bold lead and the rest. (Lines of two weights have one part
# in plain Segoe UI: with the window's own font, Windows 11 spaces the letters of both as if they had one weight.)
function New-ConfirmLine([string]$Color, [string]$Lead, [string]$Rest) {
    $g = New-Object Windows.Controls.Grid
    $g.Margin = '0,0,0,9'
    $g.Tag = ($Lead + ' ' + $Rest).Trim()
    foreach ($w in @('18', '*')) { $cd = New-Object Windows.Controls.ColumnDefinition; $cd.Width = $w; $g.ColumnDefinitions.Add($cd) }
    $dot = New-Object Windows.Shapes.Ellipse
    $dot.Width = 8; $dot.Height = 8; $dot.Fill = Get-Brush $Color; $dot.VerticalAlignment = 'Top'; $dot.Margin = '0,6,0,0'; $dot.HorizontalAlignment = 'Left'
    [void]$g.Children.Add($dot)
    $t = New-Object Windows.Controls.TextBlock
    $t.TextWrapping = 'Wrap'
    $t.FontSize = 13
    $t.Foreground = Get-Brush '#344054'
    $b = New-Object Windows.Documents.Run($Lead)
    $b.FontFamily = 'Segoe UI'
    $b.FontWeight = 'SemiBold'
    $b.Foreground = Get-Brush '#101828'
    [void]$t.Inlines.Add($b)
    if ($Rest) { [void]$t.Inlines.Add((New-Object Windows.Documents.Run(' ' + $Rest))) }
    [Windows.Controls.Grid]::SetColumn($t, 1)
    [void]$g.Children.Add($t)
    return $g
}

function Invoke-MainButton {
    $S = $script:UW
    if ($S.finished) {
        Complete-Embedded ($S.BtnMain.Content -eq 'Restart now')
        return
    }
    $sel = Get-Selection
    $needsNet = $sel.updates.Count -or $S.sys.windows.switch.IsChecked -or ($S.sys.office -and $S.sys.office.switch.IsChecked) -or ($S.sys.vendor -and $S.sys.vendor.switch.IsChecked)
    if (-not $needsNet) { Show-StartDialog; return }
    if ($global:QacCoreUpd.NetAnyway) { Show-StartOnline; return }
    $S.BtnMain.IsEnabled = $false
    Invoke-NetCheck {
        param($ok)
        $S = $script:UW
        Update-Summary
        # This check takes the place of one still running for the banner.
        $S.BtnNet.IsEnabled = $true
        if ($ok) { Show-StartOnline; return }
        Set-ProgramCheck 'offline'
        $S.NetBanner.Visibility = 'Visible'
        Update-Filter
        # (Another question may have opened meanwhile, as in Show-StartDialog.)
        if ($S.Overlay.Visibility -eq 'Visible') { return }
        $lines = @('Updates need the internet. Connect to Wi-Fi first (click the network icon at the bottom right of the screen), then press Check again.')
        if ($S.netFails -gt 1) { $lines += 'If websites do open on this PC, only this check may be blocked. Then press Go on anyway.' }
        Show-Dialog 'This PC is not connected to the internet' $lines 'Check again' 'Cancel' 'offline'
    }
}

# Start, with the internet there (or the person says so).
function Show-StartOnline {
    $S = $script:UW
    $S.NetBanner.Visibility = 'Collapsed'
    # The list was made without the internet: look programs up first.
    if ($S.programCheck -eq 'offline') { Update-ProgramList }
    if ($S.refresh) { $S.askWhenListed = $true } else { Show-StartDialog }
}

# The names of the programs chosen; one that is on this PC twice also gets whose it is.
function Get-ChosenNames($Items) {
    $all = @($script:UW.rows | ForEach-Object { $_.data.name })
    return (Join-Words @($Items | ForEach-Object { $_.name + $(if ($_.owner -and @($all -eq $_.name).Count -gt 1) { ' (' + $_.owner + ')' } else { '' }) }))
}

function Show-StartDialog {
    $S = $script:UW
    # (While the internet and the programs were looked at, everything may have been switched off, or
    # another question opened.)
    Update-Summary
    if (-not $S.BtnMain.IsEnabled -or $S.Overlay.Visibility -eq 'Visible') { return }
    $sel = Get-Selection
    # What Start does is exactly what is listed here.
    $S.plan = Get-Plan
    $lines = @()
    $lines += (New-ConfirmLine '#667085' 'Make a restore point first.' 'If System Restore is off, it is turned on. If the restore point cannot be made, nothing is changed.')
    if ($sel.removals.Count) { $lines += (New-ConfirmLine '#F79009' ('Remove ' + (Get-Plural $sel.removals.Count 'program:' 'programs:')) (Get-ChosenNames $sel.removals)) }
    if ($sel.updates.Count) { $lines += (New-ConfirmLine '#2563EB' ('Update ' + (Get-Plural $sel.updates.Count 'program:' 'programs:')) (Get-ChosenNames $sel.updates)) }
    if ($S.sys.office -and $S.sys.office.switch.IsChecked) { $lines += (New-ConfirmLine '#C4320A' 'Update Microsoft Office.' '') }
    if ($S.sys.windows.switch.IsChecked) { $lines += (New-ConfirmLine '#1D4ED8' 'Install Windows updates' $(if ($S.sys.drivers.IsChecked) { 'and driver updates.' } else { '(no drivers).' })) }
    if ($S.sys.vendor -and $S.sys.vendor.switch.IsChecked) {
        $get = @{ Dell = 'This installs Dell Command | Update from Dell, and the Microsoft .NET it needs, if they are missing, and replaces an older edition.'
                  HP = 'This installs HP Image Assistant from HP if it is missing.'; Lenovo = 'This downloads Lenovo''s own update tool if it is missing.' }[$S.facts.vendor]
        $lines += (New-ConfirmLine '#5925DC' ('Update ' + $S.facts.vendor + ' drivers, BIOS and firmware.') ($get + ' Keep the PC plugged in.'))
    }
    if ($S.sys.win11 -and $S.sys.win11.switch.IsChecked) {
        $rest = 'Click through setup; it restarts the PC and takes about an hour.'
        if ($S.win11Risk) { $rest = 'Microsoft does not support it on this PC. ' + $rest }
        $lines += (New-ConfirmLine '#026AA2' 'Then start the Windows 11 upgrade.' $rest)
    }
    $lines += 'This can take half an hour or more. A program that is open is not updated: close it first, and do not open it while it is being updated. Nothing restarts without asking.'
    if ($sel.updates.Count -or $sel.system.Count) { $lines += 'When you press Start, you also accept the licence terms of the updates listed here.' }
    Show-Dialog 'Ready to start?' $lines 'Start' 'Go back' 'start'
}

function Invoke-SecondButton {
    $S = $script:UW
    Complete-Embedded $false
}

function Invoke-DialogNo {
    $S = $script:UW
    Close-Dialog
    if ($S.dialogMode -eq 'win11risk') { $S.sys.win11.switch.IsChecked = $false; Update-Summary }
}

function Invoke-DialogYes {
    $S = $script:UW
    Close-Dialog
    if ($S.dialogMode -eq 'start') { Start-Work }
    elseif ($S.dialogMode -eq 'offline') { Invoke-MainButton }
    elseif ($S.dialogMode -eq 'close' -and $S.closeTask.canClose) { $S.closeTask.closeRequest = $true }
}

function Get-Plan {
    $S = $script:UW
    $progs = @()
    foreach ($e in $S.rows) {
        $d = $e.data
        if (($d.action -eq 'update' -and $d.canUpdate -and $S.hasWinget) -or ($d.action -eq 'remove' -and $d.canRemove)) {
            $p = @{}
            foreach ($k in $d.Keys) { $p[$k] = $d[$k] }
            $progs += $p
        }
    }
    return @{
        restorePoint = $true
        windowsUpdates = [bool]$S.sys.windows.switch.IsChecked
        includeDrivers = [bool]($S.sys.windows.switch.IsChecked -and $S.sys.drivers.IsChecked)
        office = [bool]($S.sys.office -and $S.sys.office.switch.IsChecked)
        vendor = [bool]($S.sys.vendor -and $S.sys.vendor.switch.IsChecked)
        win11 = [bool]($S.sys.win11 -and $S.sys.win11.switch.IsChecked)
        programs = $progs
    }
}

function Show-WorkScreen($Tasks) {
    $S = $script:UW
    $S.tasks = $Tasks
    $S.best = 0.0
    $S.ChooseScreen.Visibility = 'Collapsed'
    $S.WorkScreen.Visibility = 'Visible'
    Reset-QacFollow $S.workFollow
    Set-Stepper 2
    $S.WorkTitle.Text = 'Updating ' + $S.label
    $S.WorkSub.Text = 'Keep the PC plugged in. If it is a laptop, keep the lid open. You can leave it to run; this window shows each step as it goes.'
    $S.BigIcon.Children.Clear()
    $pulse = New-QacPulse 54
    if ($pulse) { [void]$S.BigIcon.Children.Add($pulse) }
    [void]$S.BigIcon.Children.Add((New-StatusIcon 'running' 54))
    $S.Summary.Text = 'Working... please leave this window open.'
    $S.BtnSecond.Visibility = 'Collapsed'
    $S.BtnMain.Visibility = 'Collapsed'
    $S.TaskList.Children.Clear()
    $S.taskRows = @()
    if ($S.qac) { Show-QacWorkLook $Tasks }
    $n = 0
    foreach ($t in $(if ($S.qac) { @() } else { $Tasks })) {
        $n++
        $b = New-Object Windows.Controls.Border
        $b.Padding = '18,13,18,13'
        if ($n -lt $Tasks.Count) { $b.BorderBrush = Get-Brush '#EAECF0'; $b.BorderThickness = '0,0,0,1' }
        $g = New-Object Windows.Controls.Grid
        foreach ($w in @('Auto', '*', 'Auto', 'Auto')) { $cd = New-Object Windows.Controls.ColumnDefinition; $cd.Width = $w; $g.ColumnDefinitions.Add($cd) }
        $iconHost = New-Object Windows.Controls.ContentControl
        $iconHost.VerticalAlignment = 'Top'
        $iconHost.Margin = '0,1,0,0'
        [void]$g.Children.Add($iconHost)
        $sp = New-Object Windows.Controls.StackPanel
        $sp.Margin = '14,0,12,0'
        [Windows.Controls.Grid]::SetColumn($sp, 1)
        [void]$sp.Children.Add((New-Text $t.title 13.5 '#101828' 'SemiBold'))
        $det = New-Text '' 12.5 '#667085'
        $det.TextWrapping = 'Wrap'
        $det.Margin = '0,2,0,0'
        [void]$sp.Children.Add($det)
        # While it runs: the stages of a program update, a thin bar, and the time it has taken.
        $live = New-Object Windows.Controls.StackPanel
        $live.Visibility = 'Collapsed'
        $live.Margin = '0,6,0,0'
        $stages = New-Object Windows.Controls.StackPanel
        $stages.Orientation = 'Horizontal'
        $stages.Margin = '0,0,0,6'
        $steps = @{}
        foreach ($name in @('Download', 'Prepare', 'Install')) {
            if ($steps.Count) { $a = New-Text ([string][char]0x2192) 12 '#98A2B3'; $a.Margin = '8,0'; [void]$stages.Children.Add($a) }
            $steps[$name] = New-Text $name 12 '#98A2B3'
            [void]$stages.Children.Add($steps[$name])
        }
        [void]$live.Children.Add($stages)
        $pb = New-Object Windows.Controls.ProgressBar
        $pb.Height = 4
        $pb.Maximum = 1
        $pb.BorderThickness = 0
        $pb.Foreground = Get-Brush '#2563EB'
        $pb.Background = Get-Brush '#DCE6FB'
        [void]$live.Children.Add($pb)
        $time = New-Text '' 12 '#667085'
        $time.Margin = '0,5,0,0'
        [void]$live.Children.Add($time)
        $close = New-Object Windows.Controls.Button
        $close.Style = $S.win.FindResource('Secondary')
        $close.Content = 'Close it for me'
        $close.HorizontalAlignment = 'Left'
        $close.Margin = '0,8,0,0'
        $close.Visibility = 'Collapsed'
        $close.Tag = $t
        $close.Add_Click({ param($sender, $e) Show-CloseDialog $sender.Tag })
        [void]$sp.Children.Add($close)
        [void]$sp.Children.Add($live)
        [void]$g.Children.Add($sp)
        $more = New-Object Windows.Controls.Button
        $more.Style = $S.win.FindResource('IconButton')
        $more.ToolTip = 'Skip'
        [Windows.Automation.AutomationProperties]::SetName($more, 'Skip: ' + $t.title)
        $more.VerticalAlignment = 'Top'
        $more.Margin = '8,-2,-6,0'
        $more.Tag = $t
        $more.Add_Click({ param($sender, $e) Show-SkipMenu $sender })
        [Windows.Controls.Grid]::SetColumn($more, 3)
        [void]$g.Children.Add($more)
        $pct = New-Text '' 12.5 '#1D4ED8' 'SemiBold'
        $pct.VerticalAlignment = 'Top'
        $pct.Margin = '0,3,0,0'
        [Windows.Controls.Grid]::SetColumn($pct, 2)
        [void]$g.Children.Add($pct)
        $b.Child = $g
        [void]$S.TaskList.Children.Add($b)
        $S.taskRows += @{ task = $t; el = $b; icon = $iconHost; detail = $det; pct = $pct; shown = ''; live = $live; stages = $stages; steps = $steps; bar = $pb; time = $time; close = $close; more = $more }
    }
    Update-TaskRows
    Invoke-QacStagger $S.TaskList 30
}

function Update-TaskRows {
    $S = $script:UW
    $doneCount = 0.0
    $current = $null
    $i = 0
    foreach ($r in $S.taskRows) {
        $i++
        $t = $r.task
        $state = "$($t.state)"
        # Skipped while waiting: shown at once; the work passes over it when it gets there.
        if ($state -eq 'pending' -and $t.skip) { $state = 'skipped' }
        # Windows 11 setup was opened and is still going in its own window: not shown as finished.
        if ($state -eq 'done' -and $t.opened) { $state = 'opened' }
        if ($r.shown -ne $state) {
            $r.icon.Content = $(if ($r.qac) { New-QacTaskMark $state } else { New-StatusIcon $state 22 })
            # A step that has just finished: its tick pops.
            if ($state -eq 'done' -and $r.shown -ne '') { Invoke-QacPop $r.icon.Content }
            if ($state -eq 'running') {
                $r.el.Background = Get-Brush $(if ($r.qac) { '#F9FAFB' } else { '#F5F8FF' })
            } else { $r.el.Background = Get-Brush '#00FFFFFF' }
            $r.shown = $state
        }
        $txt = "$($t.detail)"
        if ($state -eq 'pending' -and -not $txt) { $txt = 'Waiting' }
        if ($state -eq 'skipped' -and "$($t.state)" -ne 'skipped') { $txt = $(if ($t.skip -eq 'ignore') { 'Ignored: not suggested again' } else { 'Skipped' }) }
        if ($state -eq 'running' -and $t.skip) { $txt = 'Stopping...' }
        if ($r.qac) { $txt = Set-QacTaskWord $r $state $txt }
        if ($state -eq 'running' -and (Test-WindowOpen $t)) {
            $txt = $script:WindowOpenWords
            $r.detail.Visibility = 'Visible'
            # A screen reader says it once for each program.
            if (-not $r.said -and (Get-Command Invoke-QacSay -ErrorAction SilentlyContinue)) { Invoke-QacSay $txt }
            $r.said = $true
        }
        if ($r.detail.Text -ne $txt) { $r.detail.Text = $txt }
        $color = '#667085'
        if ($state -eq 'failed') { $color = '#B42318' } elseif ($state -eq 'attention') { $color = '#B54708' }
        $r.detail.Foreground = Get-Brush $color
        if ($state -eq 'running' -and $null -ne $t.percent) { $r.pct.Text = ('{0}%' -f [int]([double]$t.percent * 100)) } else { $r.pct.Text = '' }
        Update-LiveRow $r $state
        if ($state -eq 'running') {
            $current = $i
            # A program's download is half of its step, its installer the other half.
            if ($t.kind -ne 'program') { $doneCount += [double]$t.percent }
            elseif ($t.stage -eq 'Install') { $doneCount += 0.5 }
            else { $doneCount += [double]$t.percent / 2 }
        } elseif ($state -ne 'pending') { $doneCount += 1 }
    }
    # What is done never goes back, also when a program is tried a second time.
    $S.best = [Math]::Max([double]$S.best, [Math]::Min(1.0, $doneCount / [Math]::Max(1, $S.taskRows.Count)))
    Set-OverallBar $S.best
    if ($current) { $S.OverallText.Text = ('Step {0} of {1}' -f $current, $S.taskRows.Count) }
    # The running step stays in view as it changes and grows (unless the person has scrolled away).
    if ($current -and -not $S.finished) { Invoke-QacFollow $S.workFollow $S.taskRows[$current - 1].el }
    if ($S.qac) { Update-QacProgress $current $S.best }
    # The question whether to close a program goes when the step has stopped waiting for it.
    if ($S.dialogMode -eq 'close' -and -not $S.closeTask.canClose) { $S.dialogMode = ''; Close-Dialog }
}

function Format-Elapsed([double]$Seconds) {
    $s = [int][Math]::Floor([Math]::Max(0, $Seconds))
    if ($s -lt 60) { return "$s s" }
    if ($s -lt 3600) { return ('{0} min {1} s' -f [Math]::Floor($s / 60), ($s % 60)) }
    return ('{0} h {1} min' -f [Math]::Floor($s / 3600), [Math]::Floor(($s % 3600) / 60))
}

# The running row's stages, bar and time, and which rows have the skip and close buttons.
function Update-LiveRow($Row, [string]$State) {
    $t = $Row.task
    $skippable = -not $t.skip -and (Test-Skippable $t)
    $Row.more.Visibility = $(if ($skippable) { 'Visible' } else { 'Hidden' })
    if ($Row.qac) { $Row.bar.Visibility = $(if ($State -eq 'running') { 'Visible' } else { 'Collapsed' }) }
    $Row.close.Visibility = $(if ($State -eq 'running' -and $t.canClose -and -not $t.closeRequest) { 'Visible' } else { 'Collapsed' })
    if ($State -ne 'running') { $Row.live.Visibility = 'Collapsed'; return }
    $Row.live.Visibility = 'Visible'
    $stage = "$($t.stage)"
    $Row.stages.Visibility = $(if ($stage) { 'Visible' } else { 'Collapsed' })
    foreach ($name in $Row.steps.Keys) {
        $on = $name -eq $stage
        $Row.steps[$name].Foreground = Get-Brush $(if ($on) { '#1D4ED8' } else { '#98A2B3' })
        $Row.steps[$name].FontWeight = $(if ($on) { 'Bold' } else { 'Normal' })
    }
    $known = $null -ne $t.percent
    $Row.bar.IsIndeterminate = -not $known
    if ($known) { $Row.bar.Value = [double]$t.percent }
    $text = ''
    if ($t.startedAt) { $text = Format-Elapsed ((Get-Date) - $t.startedAt).TotalSeconds }
    $quiet = 0
    if ($t.newsAt -and -not $t.canClose) { $quiet = [int][Math]::Floor(((Get-Date) - $t.newsAt).TotalMinutes) }
    $Row.time.Foreground = Get-Brush $(if ($quiet -ge 3) { '#B54708' } else { '#667085' })
    if ($quiet -ge 3) { $text += $script:Dot + ('Still working (no news for {0} min)' -f $quiet) }
    $Row.time.Text = $text
}

# A running system step (Windows, Office, drivers, BIOS) is never stopped part-way, and the restore
# point is always made.
function Test-Skippable($Task) {
    return ($Task.kind -ne 'restore' -and ($Task.state -eq 'pending' -or ($Task.state -eq 'running' -and $Task.kind -eq 'program')))
}

function New-SkipMenu($Task) {
    $menu = New-Object Windows.Controls.ContextMenu
    $choices = @(, @('skip', 'Skip this one'))
    if ($Task.kind -eq 'program') { $choices += , @('ignore', 'Skip and ignore from now on') }
    foreach ($c in $choices) {
        $mi = New-Object Windows.Controls.MenuItem
        $mi.Header = $c[1]
        $mi.Tag = @{ task = $Task; how = $c[0] }
        # (The step may have started, or ended, while the menu was open.)
        $mi.Add_Click({ param($sender, $e) if (Test-Skippable $sender.Tag.task) { $sender.Tag.task.skip = $sender.Tag.how }; Update-TaskRows })
        [void]$menu.Items.Add($mi)
    }
    return $menu
}

function Show-SkipMenu($Button) {
    $menu = New-SkipMenu $Button.Tag
    $menu.PlacementTarget = $Button
    $menu.Placement = 'Bottom'
    $menu.IsOpen = $true
}

function Show-CloseDialog($Task) {
    $script:UW.closeTask = $Task
    $name = "$($Task.item.name)"
    Show-Dialog ('Close ' + $name + '?') @('Anything not saved in it may be lost. Windows services it uses are left running.') 'Close it' 'Go back' 'close'
}

# The bar eases to its new place (at once when the window is resized).
function Set-OverallBar([double]$Fraction, [bool]$Now = $false) {
    $S = $script:UW
    $S.frac = $Fraction
    $w = $S.OverallBox.ActualWidth * $Fraction
    if ($w -gt 0 -and $w -lt 8) { $w = 8 }
    Set-QacWidth $S.OverallFill $w $Now
}

function Start-Work {
    $S = $script:UW
    $tasks = Get-PlanTasks $S.plan $S.facts
    Show-WorkScreen $tasks
    $S.workStartedAt = Get-Date
    $S.working = $true
    $S.result.started = $true
    if ($S.embed) { Send-EmbedBusy $true }
    $sync = [hashtable]::Synchronized(@{ done = $false; restartNeeded = $false; powerHold = $false })
    $S.sync = $sync
    $settings = @{}
    foreach ($k in $global:QacCoreUpd.Keys) { $settings[$k] = $global:QacCoreUpd[$k] }
    $settings.Windowed = $true
    $S.settings = $settings
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'
    $rs.Open()
    $ps = [powershell]::Create()
    $ps.Runspace = $rs
    [void]$ps.AddScript({
        param($Core, $Settings, $Tasks, $Facts, $Sync)
        . $Core
        Initialize-Upd $Settings
        [void](Invoke-Plan $Tasks $Facts $Sync)
    }).AddArgument($S.corePath).AddArgument($settings).AddArgument($tasks).AddArgument($S.facts).AddArgument($sync)
    $S.ps = $ps
    Start-FrontWatch
    $S.async = $ps.BeginInvoke()
    $timer = New-Object Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(300)
    $timer.Add_Tick({ Watch-Work })
    $S.timer = $timer
    $timer.Start()
}

# The windows that installers and uninstallers open come to the front instead of opening behind this one
# (QacCore.Front in UpdateCore.ps1): looked for while the work runs and for two minutes after it, as
# Windows 11's setup shows its window only after a while. Not in a dry run. If any of it fails, the
# updates run on without it.
$script:WindowOpenWords = 'It has a window open. If it asks you something, answer it there.'

function Start-FrontWatch {
    Stop-FrontWatch
    if ($global:QacCoreUpd.DryRun) { return }
    try {
        $window = [Windows.Window]::GetWindow($script:UW.win)
        $h = (New-Object Windows.Interop.WindowInteropHelper($window)).Handle
        if ($h -eq [IntPtr]::Zero) { return }
        [QacCore.Front]::Begin($h)
        $script:UpdFront = @{ task = $null; open = 0; timer = $null; window = $window; pressed = $null; onKey = [Windows.Input.KeyEventHandler]{ Save-FrontKey } }
        $window.AddHandler([Windows.Input.Keyboard]::PreviewKeyDownEvent, $script:UpdFront.onKey, $true)
    } catch {}
}

# When the person last pressed a key in the app.
function Save-FrontKey { if ($script:UpdFront) { $script:UpdFront.pressed = [Diagnostics.Stopwatch]::StartNew() } }

function Stop-FrontWatch {
    $F = $script:UpdFront
    if ($F -and $F.timer) { $F.timer.Stop() }
    if ($F -and $F.window) { try { $F.window.RemoveHandler([Windows.Input.Keyboard]::PreviewKeyDownEvent, $F.onKey) } catch {} }
    $script:UpdFront = $null
    try { [QacCore.Front]::End() } catch {}
}

function Watch-Front {
    $F = $script:UpdFront
    if (-not $F) { return }
    try {
        $now = $script:UW.tasks | Where-Object { $_.state -eq 'running' } | Select-Object -First 1
        if (-not [object]::ReferenceEquals($now, $F.task)) {
            $F.task = $now
            [QacCore.Front]::Step([bool]($now -and $now.kind -eq 'program' -and $now.item.action -eq 'update'))
        }
        # While the person types something in the app, the keyboard stays there; also for 3 seconds after
        # any key, or an Enter meant for a button here would answer the installer.
        $at = [Windows.Input.Keyboard]::FocusedElement
        [QacCore.Front]::Typing = $at -is [Windows.Controls.Primitives.TextBoxBase] -or $at -is [Windows.Controls.PasswordBox] -or
            ($F.pressed -and $F.pressed.Elapsed.TotalSeconds -lt 3)
        $F.open = [QacCore.Front]::Look()
    } catch { $F.open = 0 }
}

# Whether the line under a running program's name says that it has a window open. (Not when that line
# says so already, or asks whether to close the program.)
function Test-WindowOpen($Task) {
    $F = $script:UpdFront
    return ($F -and $F.open -gt 0 -and [object]::ReferenceEquals($F.task, $Task) -and $Task.kind -eq 'program' -and
        -not $Task.canClose -and "$($Task.detail)" -notlike 'Its uninstaller is open on screen*')
}

function Watch-Work {
    $S = $script:UW
    Watch-Front
    Update-TaskRows
    if (-not $S.sync.done -and -not $S.async.IsCompleted) { return }
    $S.timer.Stop()
    if ($script:UpdFront) {
        $after = New-Object Windows.Threading.DispatcherTimer
        $after.Interval = [TimeSpan]::FromMilliseconds(300)
        $after.Tag = [Diagnostics.Stopwatch]::StartNew()
        $after.Add_Tick({ param($sender, $e) if ($sender.Tag.Elapsed.TotalMinutes -lt 2) { Watch-Front } else { Stop-FrontWatch } })
        $script:UpdFront.timer = $after
        $after.Start()
    }
    $err = ''
    try { [void]$S.ps.EndInvoke($S.async) } catch { $err = $_.Exception.GetBaseException().Message }
    if (-not $err -and $S.ps.Streams.Error.Count -gt 0) { $err = "$($S.ps.Streams.Error[0])" }
    foreach ($t in $S.tasks) {
        if ($t.state -eq 'running' -or $t.state -eq 'pending') {
            $t.detail = $(if ($t.state -eq 'running') { 'Something unexpected went wrong, so it was stopped.' } else { 'It did not run.' }) + ' Run the updates again.'
            $t.state = 'failed'
            if ($err) { $t.detail += ' Technical details: ' + (Format-CleanText $err); $err = '' }
        }
    }
    try { $S.ps.Runspace.Dispose(); $S.ps.Dispose() } catch {}
    $S.working = $false
    $S.result.run = $S.settings.Run
    $S.result.restart = [bool]$S.sync.restartNeeded
    $S.result.powerHold = [bool]$S.sync.powerHold
    Show-DoneScreen
    if ($S.embed) { Send-EmbedBusy $false }
}

# Why nothing was updated although nothing went wrong, or '': the person skipped everything they had
# chosen, or nothing was changed and a step was left alone.
function Get-NothingDone($Tasks) {
    $chosen = @($Tasks | Where-Object { $_.kind -ne 'restore' })
    if ($chosen.Count -and -not @($chosen | Where-Object { $_.state -ne 'skipped' }).Count) { return 'You skipped everything you chose.' }
    if (@($chosen | Where-Object { $_.leftAlone }).Count -and -not (Test-AnyDone @($chosen | Where-Object { -not $_.noop }))) { return 'Below is why.' }
    return ''
}

# Whether anything that was chosen is done. (Not a Windows 11 setup that is still going in its own window.)
function Test-AnyDone($Tasks) { return @($Tasks | Where-Object { $_.kind -ne 'restore' -and $_.state -eq 'done' -and -not $_.opened }).Count -gt 0 }

function Show-DoneScreen {
    $S = $script:UW
    $S.finished = $true
    Update-TaskRows
    Set-Stepper 3
    $bad = @($S.tasks | Where-Object { $_.state -eq 'failed' -or $_.state -eq 'attention' }).Count
    # Whether all the rest was done: not when some of it was skipped or left alone, or there was nothing else.
    $rest = (Test-AnyDone $S.tasks) -and @($S.tasks | Where-Object { $_.state -eq 'skipped' -or $_.leftAlone }).Count -eq 0
    $nothing = Get-NothingDone $S.tasks
    $win11 = @($S.tasks | Where-Object { $_.kind -eq 'win11' -and $_.state -eq 'done' }).Count -gt 0
    $setup = @($S.tasks | Where-Object { $_.kind -eq 'win11' -and $_.state -eq 'done' -and $_.opened }) | Select-Object -First 1
    $setupText = ''
    if ($setup) {
        $setupText = 'Windows 11 setup is open in its own window'
        if ($setup.serverSetup) { $setupText += ' (called Windows Server Setup: this is normal here, and it installs Windows 11)' }
        $setupText += '. Follow it to the end: it can take an hour or more, and the PC restarts during it.'
    }
    $S.BigIcon.Children.Clear()
    $noRestore = @($S.tasks | Where-Object { $_.kind -eq 'restore' -and $_.state -ne 'done' }) | Select-Object -First 1
    if ($noRestore) {
        [void]$S.BigIcon.Children.Add((New-StatusIcon 'attention' 54))
        $S.WorkTitle.Text = 'Nothing was updated'
        $S.WorkSub.Text = 'Windows could not make a restore point, so nothing was changed on this PC. Below is why, and what to do.'
        $win11 = $false; $setup = $null
    } elseif ($bad -gt 0) {
        [void]$S.BigIcon.Children.Add((New-StatusIcon 'attention' 54))
        $S.WorkTitle.Text = 'Done, with ' + (Get-Plural $bad 'thing' 'things') + ' to check'
        $names = @($S.tasks | Where-Object { $_.state -eq 'failed' -or $_.state -eq 'attention' } | ForEach-Object { "$($_.title)" })
        $list = ($names | Select-Object -First 3) -join ', '
        if ($names.Count -gt 3) { $list += ' and ' + ($names.Count - 3) + ' more' }
        $tail = 'Each is marked below with what happened, and your history lists them too.'
        if ($names.Count -eq 1) { $tail = 'It is marked below with what happened, and your history lists it too.' }
        $S.WorkSub.Text = $(if ($rest) { 'Everything else finished. ' } else { '' }) + 'Needs a look: ' + $list + '. ' + $tail
        if ($setup) { $S.WorkSub.Text += ' ' + $setupText }
    } elseif ($setup) {
        [void]$S.BigIcon.Children.Add((New-StatusIcon 'opened' 54))
        $S.WorkTitle.Text = 'Windows 11 setup is still running'
        $S.WorkSub.Text = $(if ($rest) { 'Everything else you chose has finished. ' } else { '' }) + $setupText
    } elseif ($nothing) {
        [void]$S.BigIcon.Children.Add((New-StatusIcon 'skipped' 54))
        $S.WorkTitle.Text = 'Nothing was updated'
        $S.WorkSub.Text = $nothing
    } else {
        # Only here, when all of it went well: the tick draws itself and a little confetti.
        if (Test-QacMotion) {
            [void]$S.BigIcon.Children.Add((New-QacDoneMark 54))
            Add-QacCelebration $S.BigIcon
        } else { [void]$S.BigIcon.Children.Add((New-StatusIcon 'done' 54)) }
        $S.WorkTitle.Text = 'All done'
        $S.WorkSub.Text = 'Everything you chose has finished.'
    }
    Set-OverallBar 1
    $S.OverallText.Text = 'Finished ' + (Get-Date).ToString('h:mm tt')
    if ($setup) { $S.OverallText.Text = 'Everything else finished ' + (Get-Date).ToString('h:mm tt') + $script:Dot + 'Windows 11 setup is still running' }
    $S.NextBox.Visibility = 'Visible'
    # A firmware update that may still be running: no restart now (the drivers step says so too).
    $hold = [bool]$S.result.powerHold
    if ($win11) { $S.NextText.Text = 'When Windows 11 setup has finished and the PC has restarted, open this app again and press Check again. Press Continue to check it now.' }
    elseif ($hold) { $S.NextText.Text = $FirmwareHoldWords + ' Press Continue: this app checks your computer again and shows what changed. If the report asks for a restart, wait until that hour has passed.' }
    elseif ($S.result.restart) { $S.NextText.Text = 'Restart the PC to finish installing the updates. Press Later and this app checks your computer now; after the restart, open this app again and press Check again to see everything that changed.' }
    else { $S.NextText.Text = 'Press Continue. This app checks your computer again by itself and shows what changed.' }
    if ($noRestore) { $S.NextText.Text = 'Press Continue. You can run the updates again once a restore point can be made.' }
    # Done: the result at the top, and no more following.
    Reset-QacFollow $S.workFollow
    $S.WorkScreen.ScrollToTop()
    $S.Summary.Text = 'Saved in your history.'
    if ($global:QacCoreUpd.DryRun) { $S.Summary.Text = 'Dry run: nothing was changed.' }
    $S.BtnMain.Visibility = 'Visible'
    if ($S.result.restart -and -not $win11 -and -not $hold) {
        $S.BtnMain.Content = 'Restart now'
        $S.BtnSecond.Content = 'Restart later'
        $S.BtnSecond.Visibility = 'Visible'
    } else {
        $S.BtnMain.Content = 'Continue'
        $S.BtnSecond.Visibility = 'Collapsed'
    }
    if ($S.qac) { Show-QacDoneLook ([bool]$noRestore) ($bad -gt 0) ([bool]$setup) ([bool]$win11) }
    if (Get-Command Invoke-QacSay -ErrorAction SilentlyContinue) { Invoke-QacSay ($S.WorkTitle.Text + '. ' + $S.WorkSub.Text) }
}

# For pictures of each screen during development (-Preview).
function Set-PreviewState([string]$Screen) {
    $S = $script:UW
    if (-not (Test-Internet)) { Set-ProgramCheck 'offline'; $S.NetBanner.Visibility = 'Visible'; Update-Filter }
    if ($Screen -eq 'confirm' -or $Screen -eq 'offline') { Invoke-MainButton; return }
    if ($Screen -eq 'risk') { if ($S.sys.win11) { $S.sys.win11.switch.IsChecked = $true }; return }
    if ($Screen -eq 'win11' -and $S.sys.win11) { $S.sys.win11.switch.IsChecked = $true; $S.Overlay.Visibility = 'Collapsed' }
    # doneok: the end when everything went well.
    $ok = $Screen -eq 'doneok'
    if ($ok) { $Screen = 'done' }
    if ($Screen -ne 'work' -and $Screen -ne 'worklate' -and $Screen -ne 'done' -and $Screen -ne 'hold' -and $Screen -ne 'open' -and $Screen -ne 'win11' -and $Screen -ne 'norestore') { return }
    $plan = Get-Plan
    $tasks = Get-PlanTasks $plan $S.facts
    Show-WorkScreen $tasks
    $n = $tasks.Count
    $at = [Math]::Floor($n / 2)
    if ($Screen -eq 'norestore') {
        foreach ($t in $tasks) { $t.state = 'skipped'; $t.detail = 'Not started: no restore point could be made' }
        $tasks[0].state = 'failed'
        $tasks[0].detail = 'Could not make a restore point (System Restore is turned off by an administrator), so nothing was updated. Check that System Protection is on for drive C: (search Start for "Create a restore point"), then try again.'
        Update-TaskRows
        $S.working = $false
        Show-DoneScreen
        return
    }
    for ($i = 0; $i -lt $n; $i++) { if ($tasks[$i].kind -eq 'program' -and $tasks[$i].item.action -eq 'update') { $at = $i; break } }
    # worklate: a step low in the list is running (the Windows updates), so the screen has followed it down.
    if ($Screen -eq 'worklate') { for ($i = 0; $i -lt $n; $i++) { if ($tasks[$i].kind -eq 'windows') { $at = $i } } }
    for ($i = 0; $i -lt $n; $i++) {
        $t = $tasks[$i]
        if ($Screen -eq 'done' -or $Screen -eq 'win11' -or $Screen -eq 'hold' -or $i -lt $at) {
            $t.state = 'done'
            if ($t.kind -eq 'program' -and $t.item.action -eq 'update') { $t.detail = 'Updated to ' + $t.item.available }
            elseif ($t.kind -eq 'program') { $t.detail = 'Removed' }
            elseif ($t.kind -eq 'restore') { $t.detail = 'Made a restore point' }
            else { $t.detail = 'Finished' }
            if ($t.kind -eq 'win11') { $t.opened = $true; $t.serverSetup = $S.facts.win11Verdict -ne 'yes'; $t.detail = Get-Win11OpenText $t.serverSetup }
            if ($Screen -eq 'done' -and -not $ok -and $t.kind -eq 'windows') { $t.state = 'attention'; $t.detail = '2 updates installed; 1 could not install (0x800F0922). Try again after the restart.' }
        } elseif ($i -eq $at) {
            $t.state = 'running'
            $t.stage = 'Download'; $t.percent = 0.42; $t.detail = 'Version ' + $t.item.available
            $t.startedAt = (Get-Date).AddSeconds(-130); $t.newsAt = (Get-Date)
            if ($t.kind -ne 'program') { $t.stage = ''; $t.detail = 'Installing 1 of 3 updates' }
            if ($Screen -eq 'open') {
                $t.stage = ''; $t.percent = $null; $t.canClose = $true
                $t.detail = 'EA app is running (it may be hidden in the tray: the small icons at the bottom right, next to the clock). Right-click its icon there and choose Quit, or press Close it for me.'
            }
        } elseif ($i -eq $at + 1 -and $Screen -eq 'work') { $t.skip = 'skip' }
    }
    if ($Screen -eq 'hold') {
        # A firmware update that may still be running, while Windows also wants a restart.
        $last = $tasks[$n - 1]
        $last.state = 'attention'
        $last.detail = Get-TaskText 'Firmware update status is uncertain. Do not restart or turn off this PC. Check the vendor tool before continuing.'
    }
    Update-TaskRows
    if ($Screen -eq 'done' -or $Screen -eq 'win11' -or $Screen -eq 'hold') {
        $S.working = $false
        $S.result.restart = $true
        $S.result.powerHold = ($Screen -eq 'hold')
        Show-DoneScreen
    }
}

# ------------------------------------------------------------------ the QAC app's look --
# Inside Guard & Guide (Set-QacTheme 'qac', with its pages' parts from apps\windows\QacPages.ps1
# loaded), these screens follow its mockups (docs\DESIGN.md "The QAC look"): a page heading, the
# progress in a card, the steps grouped (Safety first, Programs, Windows and drivers) as rows with a
# tile and a status on the right, and the end as a card (done, or nothing was updated) with the
# restart card and every step.

function Test-QacLook { return ($script:QacTheme -eq 'qac' -and [bool](Get-Command New-QacDot -ErrorAction SilentlyContinue)) }

# The window's XAML: in the QAC look its header, cards, buttons and work screen are reshaped first;
# then every colour and heading font goes through the theme (ConvertTo-QacThemed).
$script:QacXamlEdits = @(
    @('<Setter Property="CornerRadius" Value="12"/>', '<Setter Property="CornerRadius" Value="16"/>'),
    @('<Border x:Name="B" CornerRadius="8" Background="#2563EB" Padding="22,10" MinWidth="128">', '<Border x:Name="B" CornerRadius="10" Background="#2563EB" Padding="20,0" MinHeight="44" MinWidth="96">'),
    @('<ContentPresenter HorizontalAlignment="Center" TextElement.Foreground="White" TextElement.FontWeight="SemiBold" TextElement.FontSize="13.5"/>', '<ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" TextElement.Foreground="White" TextElement.FontWeight="SemiBold" TextElement.FontSize="15"/>'),
    @('<Border x:Name="B" CornerRadius="8" Background="White" BorderBrush="#D0D5DD" BorderThickness="1" Padding="20,9" MinWidth="110">', '<Border x:Name="B" CornerRadius="10" Background="White" BorderBrush="#D0D5DD" BorderThickness="1" Padding="20,0" MinHeight="44" MinWidth="96">'),
    @('<ContentPresenter HorizontalAlignment="Center" TextElement.Foreground="#344054" TextElement.FontWeight="SemiBold" TextElement.FontSize="13.5"/>', '<ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" TextElement.Foreground="#101828" TextElement.FontWeight="SemiBold" TextElement.FontSize="15"/>'),
    @('<Border Grid.Row="0" Background="White" BorderBrush="#E4E7EC" BorderThickness="0,0,0,1" Padding="28,18">', '<Border x:Name="HeadBar" Grid.Row="0" Background="Transparent" BorderThickness="0" Padding="40,30,40,4">'),
    @('<Border Width="44" Height="44" CornerRadius="12">', '<Border Width="44" Height="44" CornerRadius="12" Visibility="Collapsed">'),
    @('<StackPanel Grid.Column="1" Margin="14,0,0,0" VerticalAlignment="Center">', '<StackPanel Grid.Column="1" Margin="0" VerticalAlignment="Center">'),
    @('<TextBlock Text="Update and clean up" FontSize="20" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI"/>', '<TextBlock x:Name="HeadTitle" Text="Update your computer" FontSize="34" FontWeight="Bold" FontFamily="Segoe UI Variable Display, Segoe UI" TextWrapping="Wrap"/>'),
    @('<TextBlock x:Name="HeadSub" Foreground="#667085" Margin="0,1,0,0" TextTrimming="CharacterEllipsis"/>', '<TextBlock x:Name="HeadSub" Foreground="#344054" FontSize="16" Margin="0,8,0,0" TextWrapping="Wrap"/>'),
    @('<StackPanel x:Name="Stepper" Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center"/>', '<StackPanel x:Name="Stepper" Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Top" Margin="16,10,0,0"/>'),
    @('<Grid x:Name="ChooseScreen" Margin="28,22,28,20">', '<Grid x:Name="ChooseScreen" Margin="40,22,40,20">'),
    @('<StackPanel MaxWidth="780" Margin="28,30,28,28">', '<StackPanel MaxWidth="1000" Margin="40,22,40,40">'),
    @(@'
          <Grid>
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <Grid x:Name="BigIcon" Width="60" Height="60" VerticalAlignment="Top"/>
            <StackPanel Grid.Column="1" Margin="18,2,0,0" VerticalAlignment="Center">
              <TextBlock x:Name="WorkTitle" FontSize="24" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI" TextWrapping="Wrap"/>
              <TextBlock x:Name="WorkSub" Foreground="#667085" Margin="0,4,0,0" TextWrapping="Wrap" FontSize="13.5"/>
            </StackPanel>
          </Grid>
'@, @'
          <Border x:Name="HeroCard" Style="{StaticResource Card}" Padding="32,28" Visibility="Collapsed">
            <Grid>
              <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
              <Grid x:Name="BigIcon" Width="68" Height="68" VerticalAlignment="Center"/>
              <StackPanel Grid.Column="1" Margin="24,0,0,0" VerticalAlignment="Center">
                <TextBlock x:Name="WorkTitle" FontSize="34" FontWeight="Bold" FontFamily="Segoe UI Variable Display, Segoe UI" TextWrapping="Wrap"/>
                <TextBlock x:Name="WorkSub" Foreground="#344054" Margin="0,8,0,0" TextWrapping="Wrap" FontSize="16"/>
              </StackPanel>
              <StackPanel x:Name="HeroActions" Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center" Margin="24,0,0,0"/>
            </Grid>
          </Border>
'@),
    @(@'
          <Grid x:Name="OverallBox" Height="8" Margin="0,24,0,0">
            <Border CornerRadius="4" Background="#EAECF0"/>
            <Border x:Name="OverallFill" CornerRadius="4" Background="#2563EB" HorizontalAlignment="Left" Width="0"/>
          </Grid>
          <TextBlock x:Name="OverallText" Foreground="#667085" Margin="0,8,0,0" FontSize="12.5"/>
'@, @'
          <Border x:Name="ProgressCard" Style="{StaticResource Card}" Padding="28,22,28,24">
            <StackPanel>
              <Grid>
                <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                <TextBlock x:Name="ProgTitle" Text="Getting ready" FontSize="22" FontWeight="Bold" FontFamily="Segoe UI Variable Display, Segoe UI" TextWrapping="Wrap"/>
                <TextBlock x:Name="OverallText" Grid.Column="1" Foreground="#475467" FontSize="15" VerticalAlignment="Bottom" Margin="16,0,0,2"/>
              </Grid>
              <Grid x:Name="OverallBox" Height="12" Margin="0,14,0,0">
                <Border CornerRadius="6" Background="#EAECF0"/>
                <Border x:Name="OverallFill" CornerRadius="6" Background="#2563EB" HorizontalAlignment="Left" Width="0"/>
              </Grid>
              <TextBlock x:Name="ProgNow" Foreground="#344054" FontSize="15" Margin="0,14,0,0" TextWrapping="Wrap"/>
            </StackPanel>
          </Border>
'@),
    @(@'
          <Border Style="{StaticResource Card}" Margin="0,16,0,0" ClipToBounds="True">
            <StackPanel x:Name="TaskList"/>
          </Border>
'@, @'
          <StackPanel x:Name="TaskList" Margin="0,2,0,0"/>
'@),
    @('<Border Grid.Row="2" Background="White" BorderBrush="#E4E7EC" BorderThickness="0,1,0,0" Padding="28,14">', '<Border x:Name="FootBar" Grid.Row="2" Background="White" BorderBrush="#E4E7EC" BorderThickness="0,1,0,0" Padding="40,14">')
)

function Get-UpdateWindowXaml {
    $x = $script:WindowXaml
    if (Test-QacLook) {
        $crlf = [string][char]13 + [char]10
        $lf = [string][char]10
        $x = $x.Replace($crlf, $lf)
        foreach ($e in $script:QacXamlEdits) {
            $from = $e[0].Replace($crlf, $lf)
            if (-not $x.Contains($from)) { throw ('The update window is not as the QAC look expects: ' + $from.Trim().Substring(0, [Math]::Min(60, $from.Trim().Length))) }
            $x = $x.Replace($from, $e[1].Replace($crlf, $lf))
        }
    }
    return (ConvertTo-QacThemed $x)
}

# The work screen: the page heading says what is happening; the steps are grouped.
function Show-QacWorkLook($Tasks) {
    $S = $script:UW
    $S.HeadTitle.Text = 'Updating your computer'
    $S.HeadSub.Text = 'You can keep using your computer while this runs. Please leave it plugged in. If it is a laptop, keep the lid open.'
    $S.HeroCard.Visibility = 'Collapsed'
    $S.ProgressCard.Visibility = 'Visible'
    $S.FootBar.Visibility = 'Collapsed'
    $groups = New-Object System.Collections.Specialized.OrderedDictionary
    foreach ($t in $Tasks) {
        $name = switch ("$($t.kind)") { 'restore' { 'Safety first' } 'program' { 'Programs' } default { 'Windows and drivers' } }
        if (-not $groups.Contains($name)) { $groups[$name] = New-Object System.Collections.ArrayList }
        [void]$groups[$name].Add($t)
    }
    foreach ($name in @($groups.Keys)) {
        $sec = New-Object Windows.Controls.StackPanel
        $sec.Margin = '0,24,0,0'
        $h = New-QacSignText $name 18 '#475467'
        $h.Margin = '2,0,0,10'
        [void]$sec.Children.Add($h)
        $card = New-QacCard '0'
        $list = New-Object Windows.Controls.StackPanel
        $card.Child = $list
        $items = $groups[$name]
        for ($i = 0; $i -lt $items.Count; $i++) { [void]$list.Children.Add((New-QacTaskRow $items[$i] ($i -eq 0) ($i -eq $items.Count - 1))) }
        [void]$sec.Children.Add($card)
        [void]$S.TaskList.Children.Add($sec)
    }
    if (@($Tasks | Where-Object { $_.kind -eq 'windows' -or $_.kind -eq 'drivers' -or $_.kind -eq 'office' }).Count) {
        [void]$S.TaskList.Children.Add((New-QacInfoNote 'Windows may need to restart once, at the end. Nothing restarts without asking, so you can save your work first.'))
    }
}

# A blue note (a blue "i" and the words), as under the steps in the mockup.
function New-QacInfoNote([string]$Text) {
    $b = New-Object Windows.Controls.Border
    $b.Background = Get-Brush '#E6EEF9'
    $b.CornerRadius = 12
    $b.Padding = '18,14,18,14'
    $b.Margin = '0,24,0,0'
    $g = New-Object Windows.Controls.Grid
    foreach ($w in @('Auto', '*')) { $cd = New-Object Windows.Controls.ColumnDefinition; $cd.Width = $w; $g.ColumnDefinitions.Add($cd) }
    $dot = New-Object Windows.Controls.Grid
    $dot.Width = 22; $dot.Height = 22
    $dot.VerticalAlignment = 'Top'
    $e = New-Object Windows.Shapes.Ellipse
    $e.Fill = Get-Brush '#1D5FB4'
    [void]$dot.Children.Add($e)
    $i = New-QacIcon 'info' 14 '#FFFFFF' 2.6
    $i.HorizontalAlignment = 'Center'; $i.VerticalAlignment = 'Center'
    [void]$dot.Children.Add($i)
    [void]$g.Children.Add($dot)
    $t = New-Text $Text 15 '#1E3A60'
    $t.TextWrapping = 'Wrap'
    $t.Margin = '12,1,0,0'
    [Windows.Controls.Grid]::SetColumn($t, 1)
    [void]$g.Children.Add($t)
    $b.Child = $g
    return $b
}

# One step as a row: its tile, what it is (and while it runs: its stages and time), and on the right
# its status (a mark and a word; the bar while it runs) and the skip button.
function New-QacTaskRow($T, [bool]$First, [bool]$Last) {
    $S = $script:UW
    $b = New-Object Windows.Controls.Border
    $b.Padding = '22,14,14,14'
    $b.MinHeight = 68
    if (-not $First) { $b.BorderBrush = Get-Brush '#EAECF0'; $b.BorderThickness = '0,1,0,0' }
    $top = $(if ($First) { 15 } else { 0 }); $bottom = $(if ($Last) { 15 } else { 0 })
    $b.CornerRadius = New-Object Windows.CornerRadius($top, $top, $bottom, $bottom)
    $g = New-Object Windows.Controls.Grid
    foreach ($w in @('Auto', '*', 'Auto', 'Auto')) { $cd = New-Object Windows.Controls.ColumnDefinition; $cd.Width = $w; $g.ColumnDefinitions.Add($cd) }
    $icon = switch ("$($T.kind)") { 'restore' { 'undo' } 'program' { 'package' } 'office' { 'apps' } 'drivers' { 'chip' } default { 'monitor' } }
    $tile = New-QacTile $icon $(if ($T.kind -eq 'restore') { 'green' } else { 'grey' })
    $tile.VerticalAlignment = 'Top'
    [void]$g.Children.Add($tile)
    $sp = New-Object Windows.Controls.StackPanel
    $sp.Margin = '16,0,16,0'
    $sp.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($sp, 1)
    $title = New-Text $T.title 16 '#101828' 'SemiBold'
    $title.TextWrapping = 'Wrap'
    [void]$sp.Children.Add($title)
    $det = New-Text '' 14 '#667085'
    $det.TextWrapping = 'Wrap'
    $det.Margin = '0,2,0,0'
    [void]$sp.Children.Add($det)
    $live = New-Object Windows.Controls.StackPanel
    $live.Visibility = 'Collapsed'
    $live.Margin = '0,6,0,0'
    $stages = New-Object Windows.Controls.StackPanel
    $stages.Orientation = 'Horizontal'
    $steps = @{}
    foreach ($name in @('Download', 'Prepare', 'Install')) {
        if ($steps.Count) { $a = New-Text ([string][char]0x2192) 13 '#7D8796'; $a.Margin = '8,0'; [void]$stages.Children.Add($a) }
        $steps[$name] = New-Text $name 13 '#7D8796'
        [void]$stages.Children.Add($steps[$name])
    }
    [void]$live.Children.Add($stages)
    $time = New-Text '' 13 '#667085'
    $time.Margin = '0,4,0,0'
    [void]$live.Children.Add($time)
    $close = New-Object Windows.Controls.Button
    $close.Style = $S.win.FindResource('Secondary')
    $close.Content = 'Close it for me'
    $close.HorizontalAlignment = 'Left'
    $close.Margin = '0,10,0,0'
    $close.Visibility = 'Collapsed'
    $close.Tag = $T
    $close.Add_Click({ param($sender, $e) Show-CloseDialog $sender.Tag })
    [void]$sp.Children.Add($close)
    [void]$sp.Children.Add($live)
    [void]$g.Children.Add($sp)
    # The status: a mark and a word, with the bar under them while it runs.
    $st = New-Object Windows.Controls.StackPanel
    $st.VerticalAlignment = 'Center'
    $st.MinWidth = 150
    [Windows.Controls.Grid]::SetColumn($st, 2)
    $line = New-Object Windows.Controls.StackPanel
    $line.Orientation = 'Horizontal'
    $line.HorizontalAlignment = 'Right'
    $iconHost = New-Object Windows.Controls.ContentControl
    $iconHost.VerticalAlignment = 'Center'
    $iconHost.Focusable = $false
    [void]$line.Children.Add($iconHost)
    $word = New-Text '' 14 '#667085'
    $word.Margin = '8,0,0,0'
    $word.VerticalAlignment = 'Center'
    [void]$line.Children.Add($word)
    $pct = New-Text '' 14 '#0F766E' 'SemiBold'
    $pct.Margin = '8,0,0,0'
    $pct.VerticalAlignment = 'Center'
    [void]$line.Children.Add($pct)
    [void]$st.Children.Add($line)
    $pb = New-Object Windows.Controls.ProgressBar
    $pb.Height = 6
    $pb.Width = 150
    $pb.Maximum = 1
    $pb.BorderThickness = 0
    $pb.HorizontalAlignment = 'Right'
    $pb.Margin = '0,8,0,0'
    $pb.Foreground = Get-Brush '#0F766E'
    $pb.Background = Get-Brush '#E4E7EC'
    $pb.Visibility = 'Collapsed'
    [void]$st.Children.Add($pb)
    [void]$g.Children.Add($st)
    $more = New-Object Windows.Controls.Button
    $more.Style = $S.win.FindResource('IconButton')
    $more.ToolTip = 'Skip'
    [Windows.Automation.AutomationProperties]::SetName($more, 'Skip: ' + $T.title)
    $more.VerticalAlignment = 'Center'
    $more.Margin = '10,0,0,0'
    $more.Tag = $T
    $more.Add_Click({ param($sender, $e) Show-SkipMenu $sender })
    [Windows.Controls.Grid]::SetColumn($more, 3)
    [void]$g.Children.Add($more)
    $b.Child = $g
    $S.taskRows += @{ task = $T; el = $b; icon = $iconHost; detail = $det; pct = $pct; shown = ''; live = $live; stages = $stages; steps = $steps; bar = $pb; time = $time; close = $close; more = $more; word = $word; qac = $true }
    return $b
}

# A step's status mark (the app's dots; the spinner while it runs; a clock while it waits).
function New-QacTaskMark([string]$State) {
    switch ($State) {
        'running' { return (New-StatusIcon 'running' 18) }
        'pending' { return (New-QacIcon 'clock' 18 '#667085') }
        'done' { return (New-QacDot 'good' 20) }
        'attention' { return (New-QacDot 'attention' 20) }
        'failed' { return (New-QacDot 'problem' 20) }
        'opened' { return (New-QacDot 'ready' 20) }
    }
    return (New-QacDot 'pending' 20)
}

# A step's status word; returns the detail to show under its name ("Waiting" is the word here).
function Set-QacTaskWord($Row, [string]$State, [string]$Detail) {
    $t = $Row.task
    $item = $t.item
    $words = @{ pending = @('Waiting', '#667085', 'Normal'); done = @('Done', '#067647', 'SemiBold'); attention = @('Needs a look', '#93370D', 'SemiBold')
                failed = @('Did not work', '#9F1F14', 'SemiBold'); opened = @('Open', '#1D4F91', 'SemiBold'); skipped = @('Skipped', '#667085', 'Normal') }
    $w = $words[$State]
    if ($State -eq 'running') {
        $verb = 'Working'
        if ($t.kind -eq 'program') { $verb = $(if ($item.action -eq 'remove') { 'Removing' } else { 'Installing' }) }
        if ($t.skip) { $verb = 'Stopping' }
        $w = @($verb, '#0F766E', 'SemiBold')
    }
    if ($State -eq 'failed' -and $t.kind -eq 'restore') { $w = @('Could not be made', '#9F1F14', 'SemiBold') }
    if ($State -eq 'skipped') {
        if ("$($t.state)" -eq 'skipped' -and "$($t.detail)" -like 'Not started*') { $w = @('Not started', '#667085', 'Normal') }
        elseif ($t.skip -eq 'ignore') { $w = @('Ignored', '#667085', 'Normal') }
    }
    if (-not $w) { $w = @('', '#667085', 'Normal') }
    if ($Row.word.Text -ne $w[0]) { $Row.word.Text = $w[0] }
    $Row.word.Foreground = Get-Brush $w[1]
    $Row.word.FontWeight = $w[2]
    # Under the name: what it changes, while it waits; the news, once there is some.
    $plain = "$($t.detail)"
    if ($State -eq 'skipped') { $plain = $(if ($t.skip -eq 'ignore') { 'Not suggested again' } else { '' }) }
    if ($State -eq 'running' -and $t.skip) { $plain = 'Stopping as soon as it is safe' }
    # While it waits: what it will do. Once it ends without news (skipped, for one): only the versions.
    if (-not $plain -and $t.kind -eq 'program' -and $item.action -eq 'update' -and $item.version -and $item.available) { $plain = $(if ($State -eq 'pending') { 'Will update it from version ' } else { 'Version ' }) + $item.version + ' to ' + $item.available }
    if (-not $plain -and $t.kind -eq 'program' -and $item.action -eq 'remove' -and $State -eq 'pending') { $plain = 'Will remove it' }
    $Row.detail.Visibility = $(if ($plain) { 'Visible' } else { 'Collapsed' })
    return $plain
}

# The progress card: which step of how many, how far along, and what is happening now.
function Update-QacProgress($Current, [double]$Fraction) {
    $S = $script:UW
    if (-not $S.ProgTitle) { return }
    $n = $S.taskRows.Count
    $t = $null
    $verb = 'Working on'
    $what = ''
    if ($Current) {
        $t = $S.taskRows[$Current - 1].task
        $what = "$($t.title)"
        if ($t.kind -eq 'program' -and "$($t.item.name)") {
            $what = "$($t.item.name)"
            $verb = $(if ($t.item.action -eq 'remove') { 'Removing' } else { 'Installing' })
        } elseif ($t.kind -ne 'restore') { $verb = 'Installing' }
    }
    if ($Current) { $S.ProgTitle.Text = ('{0} {1} of {2}' -f $verb, $Current, $n) }
    elseif (@($S.tasks | Where-Object { $_.retry -and $_.state -eq 'pending' }).Count) { $S.ProgTitle.Text = 'Trying again...' }
    $S.OverallText.Text = ('{0}% done' -f [int][Math]::Floor($Fraction * 100))
    $S.ProgNow.Inlines.Clear()
    if ($Current) {
        $lead = $(if ($t.kind -eq 'program' -and "$($t.item.name)") { 'Now ' + $verb.ToLower() + ' ' } else { 'Now: ' })
        $r = New-Object Windows.Documents.Run($lead)
        $r.FontFamily = 'Segoe UI'   # as in New-ConfirmLine
        $S.ProgNow.Inlines.Add($r)
        $r = New-Object Windows.Documents.Run($what)
        $r.FontWeight = 'SemiBold'
        $S.ProgNow.Inlines.Add($r)
        $S.ProgNow.Visibility = 'Visible'
    } else { $S.ProgNow.Visibility = 'Collapsed' }
}

# The done card's line when all went well: what really changed (a step that found nothing to do,
# noop, is not an update) and how long it took ($Time), or that everything was already up to date.
function Get-QacDoneLine($Tasks, [string]$Time = '') {
    $changed = @($Tasks | Where-Object { $_.state -eq 'done' -and $_.kind -ne 'restore' -and -not $_.noop })
    $rem = @($changed | Where-Object { $_.kind -eq 'program' -and $_.item.action -eq 'remove' }).Count
    # The steps of Windows, Dell and Lenovo say how many updates they installed; any other step is one.
    $upd = $changed.Count - $rem
    foreach ($t in $changed) { if ("$($t.detail)" -match '(?i)^(?:dell )?installed (\d+) update|^lenovo: (\d+) installed') { $upd += [int]("$($Matches[1])$($Matches[2])") - 1 } }
    $noop = @($Tasks | Where-Object { $_.state -eq 'done' -and $_.kind -ne 'restore' -and $_.noop }).Count
    $skipped = @($Tasks | Where-Object { $_.state -eq 'skipped' }).Count
    $parts = @()
    if ($upd) { $parts += (Get-Plural $upd 'update' 'updates') + ' installed' }
    if ($rem) { $parts += (Get-Plural $rem 'program' 'programs') + ' removed' }
    $tail = $(if ($skipped) { ", $skipped skipped" } else { '' })
    if ($parts.Count) { return ($parts -join ' and ') + $Time + $tail }
    if ($noop) { return $(if ($skipped) { 'Everything else was already up to date' } else { 'Everything was already up to date' }) + $tail }
    return 'Everything you chose is done' + $Time
}

# The end, as the mockups have it: a card that says how it went (with its button), the restart
# card when Windows needs one, what to do when nothing could be changed, and every step.
function Show-QacDoneLook([bool]$NoRestore, [bool]$Bad, [bool]$Setup, [bool]$Win11) {
    $S = $script:UW
    $S.HeadBar.Visibility = 'Collapsed'
    $S.ProgressCard.Visibility = 'Collapsed'
    $S.NextBox.Visibility = 'Collapsed'
    $S.FootBar.Visibility = 'Collapsed'
    $S.HeroCard.Visibility = 'Visible'
    $S.BigIcon.Children.Clear()
    $nothing = -not $NoRestore -and (Get-NothingDone $S.tasks)
    if ($NoRestore -or $Bad) { [void]$S.BigIcon.Children.Add((New-QacDot 'attention' 64)) }
    elseif ($Setup) { [void]$S.BigIcon.Children.Add((New-QacDot 'ready' 64)) }
    elseif ($nothing) { [void]$S.BigIcon.Children.Add((New-QacDot 'info' 64)) }
    elseif (Test-QacMotion) { [void]$S.BigIcon.Children.Add((New-QacDoneMark 64)); Add-QacCelebration $S.BigIcon }
    else { [void]$S.BigIcon.Children.Add((New-QacDot 'good' 64)) }
    $tasks = @($S.tasks)
    # The "Leave this PC on" card below says it; the card above does not say it again.
    $next = $S.NextText.Text
    if ($S.result.powerHold) { $next = $next.Replace($FirmwareHoldWords, '').Trim() }
    if ($NoRestore) {
        $S.WorkTitle.Text = 'Nothing was updated'
        $S.WorkSub.Text = 'A restore point could not be made, so nothing was changed on this PC.'
    } elseif (-not $Bad -and -not $Setup -and -not $nothing) {
        $time = ''
        if ($S.workStartedAt) { $time = ' in ' + (Get-Plural ([int][Math]::Max(1, [Math]::Round(((Get-Date) - $S.workStartedAt).TotalMinutes))) 'minute' 'minutes') }
        $S.WorkTitle.Text = 'Your updates are done'
        $S.WorkSub.Text = (Get-QacDoneLine $tasks $time) + '. ' + $next
    } else { $S.WorkSub.Text = $S.WorkSub.Text + ' ' + $next }
    if ($global:QacCoreUpd.DryRun -and -not $NoRestore) { $S.WorkSub.Text += ' (Dry run: nothing was changed.)' }
    # The buttons leave the bar at the bottom: the restart card has them, or else the card above.
    foreach ($btn in @($S.BtnSecond, $S.BtnMain)) { if ($btn.Parent -is [Windows.Controls.Panel]) { $btn.Parent.Children.Remove($btn) } }
    $S.HeroActions.Children.Clear()
    $S.TaskList.Children.Clear()
    if ($S.result.powerHold) {
        # Never "Restart now" while a firmware update may still be running.
        $S.BtnMain.Margin = '0'; [void]$S.HeroActions.Children.Add($S.BtnMain)
        [void]$S.TaskList.Children.Add((New-QacNoteCard 'info' 'Leave this PC on' $FirmwareHoldWords @()))
    } elseif ($S.result.restart -and -not $Win11) {
        $S.BtnSecond.Content = 'Later'
        [void]$S.TaskList.Children.Add((New-QacNoteCard 'restart' 'Restart to finish' 'Windows needs to restart to finish installing updates. Save anything you are working on first.' @($S.BtnMain, $S.BtnSecond)))
    } else { $S.BtnMain.Margin = '0'; [void]$S.HeroActions.Children.Add($S.BtnMain) }
    if ($NoRestore) {
        $rp = @($tasks | Where-Object { $_.kind -eq 'restore' })[0]
        $help = ''
        if ($rp -and "$($rp.detail)" -match ', so nothing was updated\. (.+)$') { $help = $Matches[1] }
        if (-not $help) { $help = 'You can run the updates again once a restore point can be made.' }
        [void]$S.TaskList.Children.Add((New-QacNoteCard 'info' 'What to do' $help @()))
    }
    # (A step that found nothing to do, noop, updated nothing.)
    $h = New-QacSignText $(if (Test-AnyDone @($tasks | Where-Object { -not $_.noop })) { 'What was updated' } else { 'What happened' }) 20 '#101828'
    $h.Margin = '2,26,0,10'
    [void]$S.TaskList.Children.Add($h)
    $card = New-QacCard '0'
    $list = New-Object Windows.Controls.StackPanel
    $card.Child = $list
    for ($i = 0; $i -lt $tasks.Count; $i++) { [void]$list.Children.Add((New-QacDoneRow $tasks[$i] ($i -eq 0))) }
    [void]$S.TaskList.Children.Add($card)
    Reset-QacFollow $S.workFollow
    $S.WorkScreen.ScrollToTop()
    Invoke-QacStagger $S.TaskList 40
}

# The amber card (Restart to finish, What to do): a tile, a heading and words, and its buttons.
function New-QacNoteCard([string]$Icon, [string]$Title, [string]$Text, $Buttons) {
    $b = New-Object Windows.Controls.Border
    $b.Background = Get-Brush '#FFFAEB'
    $b.BorderBrush = Get-Brush '#FEDF89'
    $b.BorderThickness = 1
    $b.CornerRadius = 16
    $b.Padding = '24,20,24,20'
    $b.Margin = '0,20,0,0'
    $g = New-Object Windows.Controls.Grid
    foreach ($w in @('Auto', '*', 'Auto')) { $cd = New-Object Windows.Controls.ColumnDefinition; $cd.Width = $w; $g.ColumnDefinitions.Add($cd) }
    $tile = New-QacTile $Icon 'restart'
    $tile.VerticalAlignment = 'Top'
    [void]$g.Children.Add($tile)
    $sp = New-Object Windows.Controls.StackPanel
    $sp.Margin = '18,0,18,0'
    $sp.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($sp, 1)
    [void]$sp.Children.Add((New-QacSignText $Title 19 '#101828'))
    $tx = New-Text $Text 15 '#4A3A1E'
    $tx.TextWrapping = 'Wrap'
    $tx.Margin = '0,4,0,0'
    [void]$sp.Children.Add($tx)
    [void]$g.Children.Add($sp)
    $bp = New-Object Windows.Controls.StackPanel
    $bp.Orientation = 'Horizontal'
    $bp.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($bp, 2)
    $k = 0
    foreach ($btn in @($Buttons)) {
        if ($null -eq $btn) { continue }
        $btn.Margin = $(if ($k) { '10,0,0,0' } else { '0' })
        [void]$bp.Children.Add($btn)
        $k++
    }
    [void]$g.Children.Add($bp)
    $b.Child = $g
    return $b
}

# One step at the end: its mark, its name (and what went wrong, when something did), and on the
# right what came of it.
function New-QacDoneRow($T, [bool]$First) {
    $b = New-Object Windows.Controls.Border
    $b.Padding = '22,14,22,14'
    $b.MinHeight = 56
    if (-not $First) { $b.BorderBrush = Get-Brush '#EAECF0'; $b.BorderThickness = '0,1,0,0' }
    $g = New-Object Windows.Controls.Grid
    foreach ($w in @('Auto', '*', 'Auto')) { $cd = New-Object Windows.Controls.ColumnDefinition; $cd.Width = $w; $g.ColumnDefinitions.Add($cd) }
    $state = "$($T.state)"
    if ($state -eq 'done' -and $T.opened) { $state = 'opened' }
    $dot = New-QacTaskMark $(if ($state -eq 'pending' -or $state -eq 'running') { 'skipped' } else { $state })
    $dot.VerticalAlignment = 'Top'
    $dot.Margin = '0,1,0,0'
    [void]$g.Children.Add($dot)
    $sp = New-Object Windows.Controls.StackPanel
    $sp.Margin = '14,0,16,0'
    $sp.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($sp, 1)
    $nm = New-Text $T.title 15 '#101828' 'SemiBold'
    $nm.TextWrapping = 'Wrap'
    [void]$sp.Children.Add($nm)
    $detail = "$($T.detail)"
    $right = ''; $rc = '#667085'; $rw = 'Normal'
    switch ($state) {
        'done' { $right = $detail; $detail = '' }
        'opened' { $right = 'Open in its own window'; $rc = '#1D4F91'; $rw = 'SemiBold' }
        'attention' { $right = 'Needs a look'; $rc = '#93370D'; $rw = 'SemiBold' }
        'failed' {
            $right = $(if ($T.kind -eq 'restore') { 'Could not be made' } else { 'Did not work' }); $rc = '#9F1F14'; $rw = 'SemiBold'
            if ($T.kind -eq 'restore' -and $detail -match '^(.+?), so nothing was updated\.') { $detail = $Matches[1] + '.' }
        }
        default {
            if ($detail -like 'Not started*') { $right = 'Not started'; $detail = '' }
            elseif ($T.skip -eq 'ignore') { $right = 'Ignored'; $detail = 'Not suggested again' }
            else { $right = 'Skipped'; if ($detail -eq 'Skipped') { $detail = '' } }
        }
    }
    if ($detail) {
        $d = New-Text $detail 14 '#667085'
        $d.TextWrapping = 'Wrap'
        $d.Margin = '0,2,0,0'
        [void]$sp.Children.Add($d)
    }
    [void]$g.Children.Add($sp)
    $r = New-Text $right 14 $rc $rw
    $r.VerticalAlignment = 'Center'
    $r.TextWrapping = 'Wrap'
    $r.MaxWidth = 260
    $r.TextAlignment = 'Right'
    [Windows.Controls.Grid]::SetColumn($r, 2)
    [void]$g.Children.Add($r)
    $b.Child = $g
    return $b
}

# ------------------------------------------------------------------ inside the QAC app --

function Send-EmbedBusy([bool]$Busy) {
    $S = $script:UW
    if (-not $S.embed -or -not $S.embed.onBusy) { return }
    try { & $S.embed.onBusy $Busy } catch {}
}

# The done screen's button: tell the app (it checks the computer again), or restart the PC.
function Complete-Embedded([bool]$RestartNow) {
    $S = $script:UW
    if ($S.completed) { return }
    if ($RestartNow -and -not $global:QacCoreUpd.DryRun) {
        $why = Restart-QacCorePC
        if ($why) { Show-Dialog 'This PC did not restart' @($why) 'OK' '' 'note' }
        return
    }
    $S.completed = $true
    if ($S.embed.onFinished) {
        $r = @{ run = $S.result.run; restart = [bool]$S.result.restart; powerHold = [bool]$S.result.powerHold }
        try { & $S.embed.onFinished $r } catch {}
    }
}

# Shows "Looking for updates" in the app's ContentControl, gathers what the update screens need
# in a background runspace (the window never freezes), then builds the screens there.
function Start-EmbeddedUpdate($Embed) {
    $E = @{ embed = $Embed; tries = 0 }
    $script:UWE = $E
    Show-EmbedLoading $true ''
    $settings = @{}
    foreach ($k in $global:QacCoreUpd.Keys) { $settings[$k] = $global:QacCoreUpd[$k] }
    $settings.Windowed = $true
    $rs = [runspacefactory]::CreateRunspace()
    $rs.Open()
    $ps = [powershell]::Create()
    $ps.Runspace = $rs
    [void]$ps.AddScript({
        param($Core, $Settings)
        . $Core
        Initialize-Upd $Settings
        $U = $global:QacCoreUpd
        $U.MySid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        $U.SignedIn = Get-SignedInSids
        if ($U.AppUpdatesFile) { $U.Winget = 'winget.exe' }
        else {
            $w = Find-Winget
            if (-not (Test-WingetWorks $w)) { $w = $null }
            $U.Winget = $w
        }
        $apps = @(Get-InstalledPrograms)
        $updates = Get-WingetUpdates
        $U.CheckOk = [bool]$updates.ok
        $rows = Get-Choices $apps $updates.list (Get-ProgramReview $apps)
        $facts = Get-Facts
        $facts.officeRetired = Test-OfficeRetired $rows
        @{ rows = @($rows); facts = $facts; icons = @{}; winget = $U.Winget; mySid = $U.MySid; signedIn = $U.SignedIn; checkOk = [bool]$updates.ok; unknown = $updates.unknown }
    }).AddArgument($Embed.corePath).AddArgument($settings)
    $E.ps = $ps
    $E.async = $ps.BeginInvoke()
    $t = New-Object Windows.Threading.DispatcherTimer
    $t.Interval = [TimeSpan]::FromMilliseconds(250)
    $E.timer = $t
    $t.Add_Tick({ Watch-EmbedGather })
    $t.Start()
}

function Show-EmbedLoading([bool]$Busy, [string]$Problem) {
    $E = $script:UWE
    $g = New-Object Windows.Controls.Grid
    $g.Background = Get-Brush '#F4F5F7'
    $sp = New-Object Windows.Controls.StackPanel
    $sp.VerticalAlignment = 'Center'
    $sp.HorizontalAlignment = 'Center'
    $sp.MaxWidth = 460
    $title = 'Looking for updates'
    if ($Problem) { $title = 'Could not look for updates' }
    $tt = New-Text $title 22 '#101828' 'SemiBold'
    if (Test-QacLook) { $tt.FontFamily = Get-QacSignFont; $tt.FontSize = 28; $tt.FontWeight = 'Bold' }
    $tt.HorizontalAlignment = 'Center'
    [void]$sp.Children.Add($tt)
    $sub = 'Checking your programs, Windows and drivers. This takes a minute or so.'
    if ($Problem) { $sub = $Problem }
    $st = New-Text $sub 13.5 '#667085'
    $st.TextWrapping = 'Wrap'; $st.TextAlignment = 'Center'; $st.Margin = '0,8,0,0'
    [void]$sp.Children.Add($st)
    if ($Busy) {
        $pb = New-Object Windows.Controls.ProgressBar
        $pb.IsIndeterminate = $true; $pb.Height = 5; $pb.Width = 320; $pb.Margin = '0,22,0,0'; $pb.BorderThickness = 0
        $pb.Foreground = Get-Brush '#2563EB'; $pb.Background = Get-Brush '#DCE6FB'
        [void]$sp.Children.Add($pb)
    } else {
        if (Test-QacLook) { $again = New-QacLookButton 'Try again' $true }
        else { $again = New-Object Windows.Controls.Button; $again.Content = 'Try again'; $again.Padding = '20,8' }
        $again.HorizontalAlignment = 'Center'; $again.Margin = '0,20,0,0'
        $again.Add_Click({ Start-EmbeddedUpdate $script:UWE.embed })
        [void]$sp.Children.Add($again)
        $E.again = $again
    }
    [void]$g.Children.Add($sp)
    $E.embed.host.Content = $g
    $E.loading = $g
    if (Get-Command Invoke-QacSay -ErrorAction SilentlyContinue) { Invoke-QacSay ($title + '. ' + $sub) }
}

# What to do comes first, the computer's own words last.
function Show-EmbedFailed([string]$Why) {
    Show-EmbedLoading $false ("Try again. If it keeps happening, restart the computer first.`n`nTechnical details: " + (Format-CleanText $Why))
}

function Watch-EmbedGather {
    $E = $script:UWE
    if (-not $E.async.IsCompleted) { return }
    $E.timer.Stop()
    $found = $null
    $err = ''
    try { $found = @($E.ps.EndInvoke($E.async))[-1] } catch { $err = $_.Exception.GetBaseException().Message }
    if (-not $err -and $E.ps.Streams.Error.Count -gt 0 -and -not $found.facts) { $err = "$($E.ps.Streams.Error[0])" }
    try { $E.ps.Runspace.Dispose(); $E.ps.Dispose() } catch {}
    if (-not $found.facts) {
        if (-not $err) { $err = 'No answer came back.' }
        Show-EmbedFailed $err
        return
    }
    $U = $global:QacCoreUpd
    $U.MySid = $found.mySid; $U.SignedIn = $found.signedIn; $U.Winget = $found.winget; $U.CheckOk = $found.checkOk; $U.Unknown = $found.unknown
    try {
        [void](Show-UpdateWindow @($found.rows) $found.facts $found.icons $E.embed.label ([bool]$found.winget) $E.embed.corePath $E.embed $E.embed)
        if (Get-Command Invoke-QacSay -ErrorAction SilentlyContinue) { Invoke-QacSay ('Choose your updates. ' + $script:UW.Summary.Text) }
    } catch {
        Show-EmbedFailed $_.Exception.Message
    }
}
