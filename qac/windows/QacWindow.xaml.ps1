# QAC Computer Updater (Windows): the window's layout (XAML), as one text for QacApp.ps1.
# Pure ASCII. Dot-sourced by QacApp.ps1.

$script:QacXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="QAC Computer Updater" Width="1100" Height="760" MinWidth="900" MinHeight="600"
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
    <Style x:Key="Plain" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="F" CornerRadius="14" BorderThickness="2" BorderBrush="Transparent">
              <ContentPresenter/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="F" Property="BorderBrush" Value="#84ADFF"/></Trigger>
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
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Opacity" Value="0.5"/><Setter Property="Cursor" Value="Arrow"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Nav" TargetType="RadioButton">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Margin" Value="0,0,0,4"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="B" CornerRadius="8" Background="Transparent" Padding="12,10">
              <Grid>
                <Grid.ColumnDefinitions><ColumnDefinition Width="28"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                <TextBlock x:Name="G" Text="{TemplateBinding Tag}" FontFamily="Segoe MDL2 Assets" FontSize="16" Foreground="#667085" VerticalAlignment="Center"/>
                <TextBlock x:Name="T" Grid.Column="1" Text="{TemplateBinding Content}" FontSize="14" FontWeight="SemiBold" Foreground="#344054" VerticalAlignment="Center"/>
              </Grid>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="#F2F4F7"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="B" Property="Background" Value="#F2F4F7"/></Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="B" Property="Background" Value="#EFF4FF"/>
                <Setter TargetName="G" Property="Foreground" Value="#1D4ED8"/>
                <Setter TargetName="T" Property="Foreground" Value="#1D4ED8"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Toggle" TargetType="CheckBox">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <StackPanel Orientation="Horizontal" Background="Transparent">
              <Grid Width="44" Height="24" VerticalAlignment="Center">
                <Border x:Name="Track" CornerRadius="12" Background="#D0D5DD"/>
                <Ellipse x:Name="Knob" Width="18" Height="18" Fill="White" HorizontalAlignment="Left" Margin="3,0,0,0"/>
              </Grid>
              <ContentPresenter Margin="12,0,0,0" VerticalAlignment="Center"/>
            </StackPanel>
            <ControlTemplate.Triggers>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="Track" Property="Background" Value="#2563EB"/>
                <Setter TargetName="Knob" Property="HorizontalAlignment" Value="Right"/>
                <Setter TargetName="Knob" Property="Margin" Value="0,0,3,0"/>
              </Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="Track" Property="Opacity" Value="0.85"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="ScrollBar">
      <Setter Property="Width" Value="12"/>
      <Setter Property="MinWidth" Value="12"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ScrollBar">
            <Track x:Name="PART_Track" IsDirectionReversed="True">
              <Track.Thumb>
                <Thumb>
                  <Thumb.Template>
                    <ControlTemplate TargetType="Thumb"><Border CornerRadius="3" Background="#CDD2D9" Margin="3,4"/></ControlTemplate>
                  </Thumb.Template>
                </Thumb>
              </Track.Thumb>
            </Track>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>

  <Grid x:Name="Root" Background="#F4F5F7">
    <Grid.ColumnDefinitions>
      <ColumnDefinition Width="236"/>
      <ColumnDefinition Width="*"/>
    </Grid.ColumnDefinitions>

    <Border Background="White" BorderBrush="#E4E7EC" BorderThickness="0,0,1,0">
      <Grid Margin="16,22,16,18">
        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
        <Grid Margin="6,0,6,0">
          <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
          <Image x:Name="LogoImage" Width="40" Height="40" RenderOptions.BitmapScalingMode="HighQuality"/>
          <StackPanel Grid.Column="1" Margin="12,0,0,0" VerticalAlignment="Center">
            <TextBlock Text="QAC" FontSize="12" FontWeight="SemiBold" Foreground="#667085"/>
            <TextBlock Text="Computer Updater" FontSize="16" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI" Margin="0,-1,0,0"/>
          </StackPanel>
        </Grid>
        <StackPanel Grid.Row="1" Margin="0,28,0,0">
          <RadioButton x:Name="NavOverview" Style="{StaticResource Nav}" GroupName="nav" Tag="&#xE80F;" Content="Overview" IsChecked="True"/>
          <RadioButton x:Name="NavUpdates" Style="{StaticResource Nav}" GroupName="nav" Tag="&#xE895;" Content="Updates"/>
          <RadioButton x:Name="NavHistory" Style="{StaticResource Nav}" GroupName="nav" Tag="&#xE81C;" Content="History"/>
          <RadioButton x:Name="NavSettings" Style="{StaticResource Nav}" GroupName="nav" Tag="&#xE713;" Content="Settings"/>
        </StackPanel>
        <StackPanel Grid.Row="3" Margin="8,0,8,0">
          <TextBlock x:Name="RailScore" FontSize="13" FontWeight="SemiBold" Foreground="#344054" TextWrapping="Wrap"/>
          <TextBlock x:Name="RailWhen" FontSize="12.5" Foreground="#667085" TextWrapping="Wrap" Margin="0,2,0,0"/>
          <TextBlock x:Name="RailVersion" FontSize="12" Foreground="#98A2B3" Margin="0,12,0,0"/>
        </StackPanel>
      </Grid>
    </Border>

    <Grid x:Name="PageArea" Grid.Column="1" Background="#F4F5F7">
      <!-- Overview, the report and History: native pages, drawn into ReportPanel. -->
      <ScrollViewer x:Name="ReportScroll" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Focusable="False">
        <StackPanel x:Name="ReportPanel" MaxWidth="880" Margin="32,30,32,36"/>
      </ScrollViewer>

      <!-- Checking -->
      <ScrollViewer x:Name="CheckScreen" Visibility="Collapsed" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
        <StackPanel MaxWidth="780" Margin="32,34,32,28">
          <Grid>
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <Grid x:Name="BigIcon" Width="60" Height="60" VerticalAlignment="Top"/>
            <StackPanel Grid.Column="1" Margin="18,2,0,0" VerticalAlignment="Center">
              <TextBlock x:Name="ChkTitle" FontSize="24" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI" TextWrapping="Wrap"/>
              <TextBlock x:Name="ChkSub" Foreground="#667085" Margin="0,4,0,0" TextWrapping="Wrap" FontSize="13.5"/>
            </StackPanel>
          </Grid>
          <StackPanel x:Name="BarPanel">
            <Grid x:Name="OverallBox" Height="8" Margin="0,24,0,0">
              <Border CornerRadius="4" Background="#EAECF0"/>
              <Border x:Name="OverallFill" CornerRadius="4" Background="#2563EB" HorizontalAlignment="Left" Width="0"/>
            </Grid>
            <TextBlock x:Name="OverallText" Foreground="#667085" Margin="0,8,0,0" FontSize="12.5"/>
          </StackPanel>
          <Border x:Name="ListCard" Style="{StaticResource Card}" Margin="0,18,0,0" ClipToBounds="True">
            <StackPanel x:Name="ListRows"/>
          </Border>
          <StackPanel Orientation="Horizontal" Margin="0,20,0,0">
            <Button x:Name="BtnStop" Style="{StaticResource Secondary}" Content="Stop" Margin="0,0,10,0"/>
            <Button x:Name="BtnRetry" Style="{StaticResource Primary}" Content="Try again" Visibility="Collapsed"/>
          </StackPanel>
        </StackPanel>
      </ScrollViewer>

      <!-- Updates: the kit's update window is built in here. -->
      <Border x:Name="UpdatesBorder" Visibility="Collapsed" Background="#F4F5F7">
        <ContentControl x:Name="UpdatesHost" HorizontalContentAlignment="Stretch" VerticalContentAlignment="Stretch" IsTabStop="False"/>
      </Border>

      <!-- Settings -->
      <ScrollViewer x:Name="SettingsScreen" Visibility="Collapsed" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
        <StackPanel MaxWidth="780" Margin="32,30,32,28">
          <TextBlock Text="Settings" FontSize="24" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI"/>

          <Border Style="{StaticResource Card}" Padding="24,20,24,22" Margin="0,18,0,0">
            <StackPanel>
              <TextBlock Text="Monthly reminder" FontSize="16" FontWeight="SemiBold"/>
              <TextBlock Text="Once a month, a small notice asks if you would like to check your computer. It never starts anything by itself." Foreground="#667085" TextWrapping="Wrap" Margin="0,4,0,14"/>
              <CheckBox x:Name="ReminderBox" Style="{StaticResource Toggle}" Content="Remind me every month" FontSize="14"/>
              <StackPanel x:Name="DayRow" Orientation="Horizontal" Margin="56,14,0,0">
                <TextBlock Text="Remind me on day" VerticalAlignment="Center" Foreground="#344054" FontSize="13.5"/>
                <ComboBox x:Name="DayBox" Width="76" Margin="12,0,0,0" FontSize="13.5"/>
                <TextBlock Text="of the month, at 10:00" VerticalAlignment="Center" Foreground="#344054" FontSize="13.5" Margin="12,0,0,0"/>
              </StackPanel>
              <TextBlock x:Name="ReminderNote" Margin="56,12,0,0" Foreground="#067647" TextWrapping="Wrap" Visibility="Collapsed"/>
            </StackPanel>
          </Border>

          <Border Style="{StaticResource Card}" Padding="24,20,24,22" Margin="0,14,0,0">
            <StackPanel>
              <TextBlock Text="Save a report" FontSize="16" FontWeight="SemiBold"/>
              <TextBlock Text="Save the report of your latest check as a file you can keep or send to someone yourself. Nothing is ever sent from this computer by the app." Foreground="#667085" TextWrapping="Wrap" Margin="0,4,0,14"/>
              <Button x:Name="BtnSave" Style="{StaticResource Secondary}" Content="Save report" HorizontalAlignment="Left"/>
              <TextBlock x:Name="SaveNote" Margin="0,12,0,0" Foreground="#067647" TextWrapping="Wrap" Visibility="Collapsed"/>
            </StackPanel>
          </Border>

          <Border Style="{StaticResource Card}" Padding="24,20,24,22" Margin="0,14,0,0">
            <StackPanel>
              <TextBlock Text="About" FontSize="16" FontWeight="SemiBold"/>
              <TextBlock x:Name="AboutName" FontSize="14" FontWeight="SemiBold" Margin="0,10,0,0"/>
              <TextBlock Text="Everything stays on this computer. Checks are saved in the folder below, and nothing is sent anywhere." Foreground="#667085" TextWrapping="Wrap" Margin="0,4,0,0"/>
              <TextBlock x:Name="AboutFolder" Foreground="#475467" TextWrapping="Wrap" Margin="0,8,0,0" FontSize="12.5"/>
            </StackPanel>
          </Border>

          <Border Style="{StaticResource Card}" Padding="24,20,24,22" Margin="0,14,0,0">
            <StackPanel>
              <TextBlock Text="Uninstall" FontSize="16" FontWeight="SemiBold"/>
              <TextBlock Text="To remove this app, open Windows Settings, then Apps (on Windows 10: Apps and features). Find QAC Computer Updater in the list and choose Uninstall." Foreground="#667085" TextWrapping="Wrap" Margin="0,4,0,0"/>
            </StackPanel>
          </Border>
        </StackPanel>
      </ScrollViewer>
    </Grid>

    <Grid x:Name="Overlay" Grid.ColumnSpan="2" Background="#66101828" Visibility="Collapsed">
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
