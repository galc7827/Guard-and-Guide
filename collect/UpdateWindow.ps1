# Computer Check-Up Kit: the update window on Windows (WPF). One window walks through the
# whole update step: Choose (system updates and a choice for every program), Update (live
# progress; the work runs in a background runspace using UpdateCore.ps1), and Done.
# Dot-sourced by Update-Windows.ps1 after UpdateCore.ps1.

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

$script:Arrow = ' ' + [char]0x2192 + ' '
$script:Dot = '  ' + [char]0x00B7 + '  '

$script:WindowXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Computer Check-Up Kit" Width="1140" Height="790" MinWidth="960" MinHeight="620"
        WindowStartupLocation="CenterScreen" Background="#F4F5F7"
        FontFamily="Segoe UI Variable Text, Segoe UI" FontSize="13" Foreground="#101828"
        UseLayoutRounding="True" SnapsToDevicePixels="True">
  <Window.Resources>
    <Style x:Key="Card" TargetType="Border">
      <Setter Property="Background" Value="White"/>
      <Setter Property="BorderBrush" Value="#E4E7EC"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="CornerRadius" Value="12"/>
    </Style>
    <Style x:Key="Switch" TargetType="CheckBox">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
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
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="B" CornerRadius="6" Background="Transparent" Padding="0,5" MinWidth="74"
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
    <Style x:Key="SegRemove" TargetType="RadioButton" BasedOn="{StaticResource SegBase}"><Setter Property="BorderBrush" Value="#C01048"/></Style>
    <Style x:Key="SegKeep" TargetType="RadioButton" BasedOn="{StaticResource SegBase}"><Setter Property="BorderBrush" Value="#101828"/></Style>
    <Style x:Key="Tab" TargetType="RadioButton">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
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
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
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
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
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
      <Grid x:Name="ChooseScreen" Margin="28,22,28,20">
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="372"/><ColumnDefinition Width="14"/><ColumnDefinition Width="*"/>
        </Grid.ColumnDefinitions>
        <DockPanel Grid.Column="0">
          <StackPanel DockPanel.Dock="Top" Margin="2,0,0,12">
            <TextBlock Text="Windows and drivers" FontSize="15" FontWeight="SemiBold"/>
            <TextBlock Text="Turn on what should be updated." Foreground="#667085" Margin="0,2,0,0"/>
          </StackPanel>
          <ScrollViewer VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
            <StackPanel x:Name="SystemList"/>
          </ScrollViewer>
        </DockPanel>
        <Border Grid.Column="2" Style="{StaticResource Card}">
          <DockPanel>
            <Border DockPanel.Dock="Top" Padding="20,16,20,12" BorderBrush="#EAECF0" BorderThickness="0,0,0,1">
              <StackPanel>
                <Grid>
                  <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                  <StackPanel VerticalAlignment="Center">
                    <TextBlock Text="Programs" FontSize="15" FontWeight="SemiBold"/>
                    <TextBlock Text="Choose to update, remove or keep each one." Foreground="#667085" Margin="0,2,0,0" TextWrapping="Wrap"/>
                  </StackPanel>
                  <TextBox x:Name="Search" Grid.Column="1" Width="230" Margin="16,0,0,0" Style="{StaticResource SearchBox}" VerticalAlignment="Center"/>
                </Grid>
                <StackPanel Orientation="Horizontal" Margin="0,14,0,0">
                  <RadioButton x:Name="TabSuggested" GroupName="tabs" Style="{StaticResource Tab}" IsChecked="True"/>
                  <RadioButton x:Name="TabUpdates" GroupName="tabs" Style="{StaticResource Tab}"/>
                  <RadioButton x:Name="TabAll" GroupName="tabs" Style="{StaticResource Tab}"/>
                </StackPanel>
              </StackPanel>
            </Border>
            <Border x:Name="WingetNote" DockPanel.Dock="Top" Visibility="Collapsed" Background="#FFFAEB" BorderBrush="#FEDF89" BorderThickness="0,0,0,1" Padding="20,10">
              <TextBlock TextWrapping="Wrap" Foreground="#93370D" Text="winget is not working on this PC, so programs cannot be updated here. They can still be removed, and Windows, Office and driver updates still work. To update programs, install App Installer from the Microsoft Store, then start again."/>
            </Border>
            <Grid>
              <ScrollViewer x:Name="ProgramScroll" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
                <StackPanel x:Name="ProgramList" Margin="0,4,0,8"/>
              </ScrollViewer>
              <StackPanel x:Name="EmptyState" VerticalAlignment="Center" HorizontalAlignment="Center" Visibility="Collapsed" Margin="20">
                <Border Width="52" Height="52" CornerRadius="26" Background="#ECFDF3" HorizontalAlignment="Center">
                  <TextBlock Text="&#xE73E;" FontFamily="Segoe MDL2 Assets" FontSize="20" Foreground="#067647" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                </Border>
                <TextBlock x:Name="EmptyTitle" Text="Nothing to suggest" FontSize="15" FontWeight="SemiBold" HorizontalAlignment="Center" Margin="0,12,0,0"/>
                <TextBlock x:Name="EmptyText" Text="Every program is up to date and nothing looks out of place." Foreground="#667085" HorizontalAlignment="Center" Margin="0,4,0,0" TextAlignment="Center" TextWrapping="Wrap" MaxWidth="340"/>
              </StackPanel>
            </Grid>
          </DockPanel>
        </Border>
      </Grid>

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
        <TextBlock x:Name="Summary" VerticalAlignment="Center" Foreground="#475467" FontSize="13.5" TextTrimming="CharacterEllipsis"/>
        <StackPanel Grid.Column="1" Orientation="Horizontal">
          <Button x:Name="BtnSecond" Style="{StaticResource Secondary}" Content="Cancel" Margin="0,0,10,0"/>
          <Button x:Name="BtnMain" Style="{StaticResource Primary}" Content="Start"/>
        </StackPanel>
      </Grid>
    </Border>

    <Grid x:Name="Overlay" Grid.RowSpan="3" Background="#66101828" Visibility="Collapsed">
      <Border Style="{StaticResource Card}" Width="520" VerticalAlignment="Center" HorizontalAlignment="Center" Padding="26,24" BorderThickness="0">
        <Border.Effect><DropShadowEffect BlurRadius="34" ShadowDepth="8" Direction="270" Opacity="0.22"/></Border.Effect>
        <StackPanel>
          <TextBlock x:Name="DlgTitle" FontSize="18" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI"/>
          <ScrollViewer x:Name="DlgScroll" MaxHeight="360" VerticalScrollBarVisibility="Auto" Margin="0,12,0,0"><StackPanel x:Name="DlgBody" Margin="0,0,6,0"/></ScrollViewer>
          <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,22,0,0">
            <Button x:Name="DlgNo" Style="{StaticResource Secondary}" Content="Go back" Margin="0,0,10,0"/>
            <Button x:Name="DlgYes" Style="{StaticResource Primary}" Content="Start"/>
          </StackPanel>
        </StackPanel>
      </Border>
    </Grid>
  </Grid>
</Window>
'@

# ------------------------------------------------------------------ helpers --

$script:BrushCache = @{}
function Get-Brush([string]$Hex) {
    if (-not $script:BrushCache.ContainsKey($Hex)) {
        $b = (New-Object Windows.Media.BrushConverter).ConvertFromString($Hex)
        $b.Freeze()
        $script:BrushCache[$Hex] = $b
    }
    return $script:BrushCache[$Hex]
}

function New-Text([string]$Text, [double]$Size = 13, [string]$Color = '#101828', [string]$Weight = 'Normal') {
    $t = New-Object Windows.Controls.TextBlock
    $t.Text = $Text
    $t.FontSize = $Size
    $t.Foreground = Get-Brush $Color
    $t.FontWeight = $Weight
    return $t
}

function New-Glyph([string]$Code, [double]$Size, [string]$Color) {
    $t = New-Object Windows.Controls.TextBlock
    $t.Text = [string][char][Convert]::ToInt32($Code, 16)
    $t.FontFamily = 'Segoe MDL2 Assets'
    $t.FontSize = $Size
    $t.Foreground = Get-Brush $Color
    $t.HorizontalAlignment = 'Center'
    $t.VerticalAlignment = 'Center'
    return $t
}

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

# A status circle: pending, running (spinner), done, attention, failed.
function New-StatusIcon([string]$State, [double]$Size = 22) {
    $g = New-Object Windows.Controls.Grid
    $g.Width = $Size + 2
    $g.Height = $Size + 2
    $c = ($Size + 2) / 2
    $r = $Size / 2
    switch ($State) {
        'running' {
            $track = New-Object Windows.Shapes.Ellipse
            $track.Width = $Size; $track.Height = $Size
            $track.Stroke = Get-Brush '#DCE6FB'
            $track.StrokeThickness = [Math]::Max(2.5, $Size / 9)
            [void]$g.Children.Add($track)
            $arc = New-Object Windows.Shapes.Path
            $half = $track.StrokeThickness / 2
            $rr = $r - $half
            $arc.Data = [Windows.Media.Geometry]::Parse(('M {0},{1} A {2},{2} 0 0 1 {3},{4}' -f $c, ($c - $rr), $rr, ($c + $rr), $c).Replace(',', ' ').Replace('  ', ' '))
            $arc.Stroke = Get-Brush '#2563EB'
            $arc.StrokeThickness = $track.StrokeThickness
            $arc.StrokeStartLineCap = 'Round'
            $arc.StrokeEndLineCap = 'Round'
            $rt = New-Object Windows.Media.RotateTransform(0, $c, $c)
            $arc.RenderTransform = $rt
            $anim = New-Object Windows.Media.Animation.DoubleAnimation(0, 360, (New-Object Windows.Duration([TimeSpan]::FromSeconds(0.9))))
            $anim.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever
            $rt.BeginAnimation([Windows.Media.RotateTransform]::AngleProperty, $anim)
            [void]$g.Children.Add($arc)
        }
        'pending' {
            $e = New-Object Windows.Shapes.Ellipse
            $e.Width = $Size; $e.Height = $Size
            $e.Stroke = Get-Brush '#D0D5DD'
            $e.StrokeThickness = 2
            [void]$g.Children.Add($e)
        }
        default {
            $fill = '#12B76A'; $glyph = 'E73E'
            if ($State -eq 'attention') { $fill = '#F79009'; $glyph = $null }
            if ($State -eq 'failed') { $fill = '#F04438'; $glyph = 'E711' }
            if ($State -eq 'skipped') { $fill = '#98A2B3'; $glyph = 'E738' }
            $e = New-Object Windows.Shapes.Ellipse
            $e.Width = $Size; $e.Height = $Size
            $e.Fill = Get-Brush $fill
            [void]$g.Children.Add($e)
            if ($glyph) { [void]$g.Children.Add((New-Glyph $glyph ([Math]::Round($Size * 0.45)) '#FFFFFF')) }
            else { $t = New-Text '!' ([Math]::Round($Size * 0.6)) '#FFFFFF' 'Bold'; $t.HorizontalAlignment = 'Center'; $t.VerticalAlignment = 'Center'; [void]$g.Children.Add($t) }
        }
    }
    return $g
}

function Join-Words([string[]]$Items) {
    $a = @($Items | Where-Object { $_ })
    if ($a.Count -eq 0) { return '' }
    if ($a.Count -eq 1) { return $a[0] }
    return (($a[0..($a.Count - 2)]) -join ', ') + ' and ' + $a[-1]
}

function Get-Plural([int]$N, [string]$One, [string]$Many) { if ($N -eq 1) { return "1 $One" } return "$N $Many" }

# ------------------------------------------------------------------ window --

# Shows the window and runs the whole step. Returns @{ started; restart; run }.
# PreviewFile/PreviewScreen (choose|confirm|work|done): save a picture of that screen and close.
function Show-UpdateWindow($Rows, $Facts, $Icons, [string]$Label, [bool]$HasWinget, [string]$CorePath, [string]$PreviewFile = '', [string]$PreviewScreen = '') {
    $win = [Windows.Markup.XamlReader]::Parse($script:WindowXaml)
    # Fit small laptop screens: never taller or wider than the work area.
    $wa = [Windows.SystemParameters]::WorkArea
    $maxW = $wa.Width - 24; $maxH = $wa.Height - 24
    if ($env:CHECKUP_PREVIEW_SIZE -match '^(\d+)x(\d+)$') { $maxW = [double]$Matches[1]; $maxH = [double]$Matches[2] }
    $win.MinWidth = [Math]::Min($win.MinWidth, $maxW); $win.MinHeight = [Math]::Min($win.MinHeight, $maxH)
    $win.Width = [Math]::Min($win.Width, $maxW); $win.Height = [Math]::Min($win.Height, $maxH)
    $S = @{ win = $win; rows = @(); sys = @{}; tasks = $null; taskRows = @(); working = $false; finished = $false; result = @{ started = $false; restart = $false; run = $null }; filter = 'suggested' }
    $script:UW = $S
    $find = { param($n) $win.FindName($n) }
    foreach ($n in @('HeadSub', 'Stepper', 'ChooseScreen', 'SystemList', 'Search', 'TabSuggested', 'TabUpdates', 'TabAll', 'WingetNote', 'ProgramScroll', 'ProgramList', 'EmptyState', 'EmptyTitle', 'EmptyText',
            'WorkScreen', 'BigIcon', 'WorkTitle', 'WorkSub', 'OverallBox', 'OverallFill', 'OverallText', 'TaskList', 'NextBox', 'NextText', 'Summary', 'BtnSecond', 'BtnMain', 'Overlay', 'DlgTitle', 'DlgScroll', 'DlgBody', 'DlgNo', 'DlgYes')) {
        $S[$n] = & $find $n
    }
    $S.label = $Label
    $S.frac = 0.0
    $S.OverallBox.Add_SizeChanged({ Set-OverallBar $script:UW.frac })
    $S.facts = $Facts
    $S.corePath = $CorePath
    $S.HeadSub.Text = (@($Label, $Facts.osName, $Facts.model) | Where-Object { $_ }) -join $script:Dot
    Set-Stepper 1

    # ---- Windows and drivers
    $S.sys.restore = Add-SystemCard 'E81C' '#475467' '#F2F4F7' 'Restore point first' 'A safety net if anything goes wrong.' $true $true '' ''
    $wu = Add-SystemCard 'E895' '#1D4ED8' '#EFF4FF' 'Windows updates' 'Security and quality updates from Microsoft.' $true $true '' ''
    $S.sys.windows = $wu
    $sub = New-Object Windows.Controls.Grid
    $sub.Margin = '0,10,0,0'
    $cd1 = New-Object Windows.Controls.ColumnDefinition; $cd1.Width = '*'
    $cd2 = New-Object Windows.Controls.ColumnDefinition; $cd2.Width = 'Auto'
    $sub.ColumnDefinitions.Add($cd1); $sub.ColumnDefinitions.Add($cd2)
    $subText = New-Text 'Include driver updates' 12.5 '#344054' 'SemiBold'
    $subText.VerticalAlignment = 'Center'
    [void]$sub.Children.Add($subText)
    $drv = New-Object Windows.Controls.CheckBox
    $drv.Style = $win.FindResource('Switch')
    $drv.IsChecked = $true
    $drv.RenderTransform = New-Object Windows.Media.ScaleTransform(0.85, 0.85)
    $drv.RenderTransformOrigin = '1,0.5'
    [Windows.Controls.Grid]::SetColumn($drv, 1)
    [void]$sub.Children.Add($drv)
    [void]$wu.extra.Children.Add($sub)
    $S.sys.drivers = $drv
    $wu.switch.Add_Checked({ $script:UW.sys.drivers.IsEnabled = $true; Update-Summary })
    $wu.switch.Add_Unchecked({ $script:UW.sys.drivers.IsEnabled = $false; Update-Summary })
    if ($Facts.office) { $S.sys.office = Add-SystemCard 'E8A5' '#C4320A' '#FEF6EE' 'Microsoft Office' 'Word, Excel, Outlook and the rest.' $true $true '' '' }
    if ($Facts.vendor) {
        $tool = $VendorTool[$Facts.vendor]
        $S.sys.vendor = Add-SystemCard 'E7F8' '#5925DC' '#F4F3FF' ($Facts.vendor + ' drivers and BIOS') ('Uses ' + $tool + ', installed if needed. Keep the PC plugged in.') $true $true '' ''
    }
    if ($Facts.windows10) {
        if ($Facts.win11Block) {
            $S.sys.win11 = Add-SystemCard 'E7F4' '#026AA2' '#F0F9FF' 'Upgrade to Windows 11' 'Windows 10 no longer gets security updates. Runs last, from the stick.' $false $false $Facts.win11Block 'warn'
        } else {
            $S.sys.win11 = Add-SystemCard 'E7F4' '#026AA2' '#F0F9FF' 'Upgrade to Windows 11' 'Windows 10 no longer gets security updates. Runs last, from the stick; you click through setup.' $false $true ('Uses ' + $Facts.win11.label + '. Skips the hardware check, so a PC that does not meet the requirements may not get every future update.') 'info'
        }
    }
    foreach ($k in @('restore', 'office', 'vendor', 'win11')) { if ($S.sys[$k]) { $S.sys[$k].switch.Add_Click({ Update-Summary }) } }
    $wu.switch.Add_Click({ Update-Summary })
    $drv.Add_Click({ Update-Summary })

    # ---- programs
    $S.hasWinget = $HasWinget
    if (-not $HasWinget) { $S.WingetNote.Visibility = 'Visible' }
    $i = 0
    foreach ($r in $Rows) {
        $icon = $null
        if ($Icons.ContainsKey($r.name.ToLower())) { $icon = $Icons[$r.name.ToLower()] }
        $S.rows += (New-ProgramRow $r $icon $HasWinget $i)
        $i++
    }
    $nSug = @($Rows | Where-Object { $_.suggested }).Count
    $nUpd = @($Rows | Where-Object { $_.canUpdate }).Count
    $S.TabSuggested.Content = New-TabLabel 'Suggested' $nSug
    $S.TabUpdates.Content = New-TabLabel 'Updates' $nUpd
    $S.TabAll.Content = New-TabLabel 'All programs' $Rows.Count
    $S.TabSuggested.Add_Checked({ $script:UW.filter = 'suggested'; Update-Filter })
    $S.TabUpdates.Add_Checked({ $script:UW.filter = 'updates'; Update-Filter })
    $S.TabAll.Add_Checked({ $script:UW.filter = 'all'; Update-Filter })
    $S.Search.Add_TextChanged({ Update-Filter })
    Update-Filter
    Update-Summary

    # ---- buttons
    $S.BtnSecond.Add_Click({ Invoke-SecondButton })
    $S.BtnMain.Add_Click({ Invoke-MainButton })
    $S.DlgNo.Add_Click({ $script:UW.Overlay.Visibility = 'Collapsed' })
    $S.DlgYes.Add_Click({ Invoke-DialogYes })
    $win.Add_Closing({
        param($sender, $e)
        if ($script:UW.working) {
            $e.Cancel = $true
            Show-Dialog 'Updates are still running' @('Please wait until they finish. Closing now could leave a program or Windows half-updated.') 'OK' $null 'info'
        }
    })

    if ($PreviewFile) {
        Set-PreviewState $PreviewScreen
        $win.WindowStartupLocation = 'Manual'
        $win.Left = -20000
        $win.Top = -20000
        $win.ShowInTaskbar = $false
        $win.Add_ContentRendered({
            # Let queued work (such as scrolling to the running step) finish first.
            $script:UW.win.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Background)
            $script:UW.win.UpdateLayout()
            $root = $script:UW.win.Content
            $w = [int]$root.ActualWidth; $h = [int]$root.ActualHeight
            $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap($w, $h, 96, 96, [Windows.Media.PixelFormats]::Pbgra32)
            $bmp.Render($root)
            $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
            $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
            $fs = [IO.File]::Create($script:UW.previewFile)
            try { $enc.Save($fs) } finally { $fs.Dispose() }
            $script:UW.win.Close()
        })
        $S.previewFile = $PreviewFile
    }
    [void]$win.ShowDialog()
    return $S.result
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

function New-TabLabel([string]$Text, [int]$Count) {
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
    return $sp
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
    [void]$sp.Children.Add((New-Text $Title 13.5 '#101828' 'SemiBold'))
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
    [Windows.Controls.Grid]::SetColumn($sw, 2)
    [void]$g.Children.Add($sw)
    $card.Child = $g
    [void]$S.SystemList.Children.Add($card)
    return @{ card = $card; switch = $sw; extra = $extra }
}

# One program: icon, name, what is known about it, and Update / Remove / Keep.
function New-ProgramRow($R, [string]$Icon, [bool]$HasWinget, [int]$Index) {
    $S = $script:UW
    $row = New-Object Windows.Controls.Border
    $row.Padding = '0,10,18,10'
    $row.Margin = '8,0,6,0'
    $row.CornerRadius = 8
    $row.Background = Get-Brush '#00FFFFFF'
    $g = New-Object Windows.Controls.Grid
    foreach ($w in @('4', '14', 'Auto', '*', 'Auto')) { $cd = New-Object Windows.Controls.ColumnDefinition; $cd.Width = $w; $g.ColumnDefinitions.Add($cd) }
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
    $name = New-Text $R.name 13.5 '#101828' 'SemiBold'
    $name.TextWrapping = 'Wrap'
    [void]$sp.Children.Add($name)
    # The badge, then the versions or the reason: on the next line when they do not fit beside it.
    $line = New-Object Windows.Controls.WrapPanel
    $line.Margin = '0,3,0,0'
    $badge = $null
    switch ($R.kind) {
        'pup' { $badge = New-Badge 'Unwanted' '#FEF3F2' '#B42318' }
        'remote' { $badge = New-Badge 'Remote access' '#FFFAEB' '#B54708' }
        'old' { $badge = New-Badge 'Outdated' '#FFFAEB' '#B54708' }
        'unknown' { $badge = New-Badge 'Unknown maker' '#F2F4F7' '#344054' }
        'needed' { $badge = New-Badge 'System' '#F2F4F7' '#344054' }
        'flag' { if ($R.verdict -eq 'remove') { $badge = New-Badge 'Not needed' '#FEF3F2' '#B42318' } else { $badge = New-Badge 'Ask the owner' '#FFFAEB' '#B54708' } }
    }
    if (-not $badge -and $R.canUpdate) { $badge = New-Badge 'Update available' '#EFF4FF' '#175CD3' }
    if ($badge) { $badge.VerticalAlignment = 'Top'; $badge.Margin = '0,1,8,2'; [void]$line.Children.Add($badge) }
    $info = @()
    if ($R.canUpdate -and $R.available) { $info += ("$($R.version)".Trim() + $script:Arrow + $R.available).Trim() }
    elseif ($R.version) { $info += "$($R.version)" }
    $tip = (("$($R.lock) " + "$($R.why)").Trim())
    if ($R.lock) { $info += $R.lock } elseif ($R.why) { $info += $R.why }
    $it = New-Text ($info -join $script:Dot) 12.5 '#667085'
    $it.TextWrapping = 'Wrap'
    $it.VerticalAlignment = 'Top'
    if ($tip) { $it.ToolTip = $tip }
    [void]$line.Children.Add($it)
    [void]$sp.Children.Add($line)
    [void]$g.Children.Add($sp)

    $entry = @{ el = $row; data = $R; bar = $bar; search = ($R.name.ToLower()) }
    $opts = @()
    if ($R.canUpdate -and $HasWinget) { $opts += , @('update', 'Update', 'SegUpdate') }
    if ($R.canRemove) { $opts += , @('remove', 'Remove', 'SegRemove') }
    if ($opts.Count -gt 0) {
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
            $rb.Tag = @{ entry = $entry; action = $o[0] }
            if ($R.action -eq $o[0]) { $rb.IsChecked = $true }
            $rb.Add_Checked({ param($sender, $e) $sender.Tag.entry.data.action = $sender.Tag.action; Set-RowLook $sender.Tag.entry; Update-Summary })
            [void]$segs.Children.Add($rb)
        }
        $seg.Child = $segs
        [void]$g.Children.Add($seg)
    } else {
        $R.action = 'keep'
        $nc = New-Text 'No change' 12.5 '#98A2B3'
        $nc.VerticalAlignment = 'Center'
        $nc.Margin = '0,0,12,0'
        $nc.ToolTip = $(if ($R.lock) { $R.lock } else { 'This program cannot be changed here.' })
        [Windows.Controls.Grid]::SetColumn($nc, 4)
        [void]$g.Children.Add($nc)
    }
    $row.Child = $g
    $row.Add_MouseEnter({ param($sender, $e) $sender.Background = Get-Brush '#F9FAFB' })
    $row.Add_MouseLeave({ param($sender, $e) $sender.Background = Get-Brush '#00FFFFFF' })
    Set-RowLook $entry
    [void]$S.ProgramList.Children.Add($row)
    return $entry
}

function Set-RowLook($Entry) {
    switch ($Entry.data.action) {
        'update' { $Entry.bar.Background = Get-Brush '#2563EB' }
        'remove' { $Entry.bar.Background = Get-Brush '#E31B54' }
        default { $Entry.bar.Background = Get-Brush '#00FFFFFF' }
    }
}

function Update-Filter {
    $S = $script:UW
    $q = "$($S.Search.Text)".Trim().ToLower()
    $shown = 0
    foreach ($e in $S.rows) {
        $ok = $true
        if ($S.filter -eq 'suggested') { $ok = $e.data.suggested -or $e.data.action -ne 'keep' }
        elseif ($S.filter -eq 'updates') { $ok = $e.data.canUpdate }
        if ($ok -and $q) { $ok = $e.search.Contains($q) }
        if ($ok) { $e.el.Visibility = 'Visible'; $shown++ } else { $e.el.Visibility = 'Collapsed' }
    }
    if ($shown -eq 0) {
        $S.EmptyState.Visibility = 'Visible'
        if ($q) { $S.EmptyTitle.Text = 'No programs match'; $S.EmptyText.Text = 'Try another name, or look under All programs.' }
        elseif ($S.filter -eq 'updates') { $S.EmptyTitle.Text = 'Everything is up to date'; $S.EmptyText.Text = 'winget found no newer versions of the programs on this PC.' }
        else { $S.EmptyTitle.Text = 'Nothing to suggest'; $S.EmptyText.Text = 'Every program is up to date and nothing looks out of place.' }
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
    if ($S.working -or $S.finished) { return }
    $sel = Get-Selection
    $parts = @()
    if ($sel.updates.Count) { $parts += (Get-Plural $sel.updates.Count 'program to update' 'programs to update') }
    if ($sel.removals.Count) { $parts += (Get-Plural $sel.removals.Count 'program to remove' 'programs to remove') }
    if ($sel.system.Count) { $parts += (Join-Words $sel.system) }
    if ($parts.Count -eq 0) { $S.Summary.Text = 'Nothing chosen yet.'; $S.BtnMain.IsEnabled = $false }
    else { $S.Summary.Text = (Join-Words $parts) + '.'; $S.BtnMain.IsEnabled = $true }
}

function Show-Dialog([string]$Title, $Lines, [string]$YesText, [string]$NoText, [string]$Mode) {
    $S = $script:UW
    $S.DlgTitle.Text = $Title
    $S.DlgBody.Children.Clear()
    foreach ($l in $Lines) {
        if ($l -is [string]) {
            $t = New-Text $l 13 '#475467'
            $t.TextWrapping = 'Wrap'; $t.Margin = '0,0,0,8'
            [void]$S.DlgBody.Children.Add($t)
        } else { [void]$S.DlgBody.Children.Add($l) }
    }
    $S.DlgYes.Content = $YesText
    if ($NoText) { $S.DlgNo.Content = $NoText; $S.DlgNo.Visibility = 'Visible' } else { $S.DlgNo.Visibility = 'Collapsed' }
    $S.dialogMode = $Mode
    # Title, buttons and padding take about 170: the list gets the rest of the window's height.
    $h = $S.win.ActualHeight; if ($h -le 0) { $h = $S.win.Height }
    $S.DlgScroll.MaxHeight = [Math]::Max(90, [Math]::Min(360, $h - 220))
    $S.DlgScroll.ScrollToTop()
    $S.Overlay.Visibility = 'Visible'
}

# A line in the confirmation: a colored dot, a bold lead and the rest.
function New-ConfirmLine([string]$Color, [string]$Lead, [string]$Rest) {
    $g = New-Object Windows.Controls.Grid
    $g.Margin = '0,0,0,9'
    foreach ($w in @('18', '*')) { $cd = New-Object Windows.Controls.ColumnDefinition; $cd.Width = $w; $g.ColumnDefinitions.Add($cd) }
    $dot = New-Object Windows.Shapes.Ellipse
    $dot.Width = 8; $dot.Height = 8; $dot.Fill = Get-Brush $Color; $dot.VerticalAlignment = 'Top'; $dot.Margin = '0,6,0,0'; $dot.HorizontalAlignment = 'Left'
    [void]$g.Children.Add($dot)
    $t = New-Object Windows.Controls.TextBlock
    $t.TextWrapping = 'Wrap'
    $t.FontSize = 13
    $t.Foreground = Get-Brush '#344054'
    $b = New-Object Windows.Documents.Run($Lead)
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
        if ($S.result.restart) { $S.restartNow = $true }
        $S.win.Close()
        return
    }
    $sel = Get-Selection
    $lines = @()
    if ($S.sys.restore.switch.IsChecked) { $lines += (New-ConfirmLine '#667085' 'Make a restore point' 'first.') }
    if ($sel.removals.Count) { $lines += (New-ConfirmLine '#E31B54' ('Remove ' + (Get-Plural $sel.removals.Count 'program:' 'programs:')) (Join-Words @($sel.removals | ForEach-Object { $_.name }))) }
    if ($sel.updates.Count) { $lines += (New-ConfirmLine '#2563EB' ('Update ' + (Get-Plural $sel.updates.Count 'program:' 'programs:')) (Join-Words @($sel.updates | ForEach-Object { $_.name }))) }
    if ($S.sys.office -and $S.sys.office.switch.IsChecked) { $lines += (New-ConfirmLine '#C4320A' 'Update Microsoft Office.' '') }
    if ($S.sys.windows.switch.IsChecked) { $lines += (New-ConfirmLine '#1D4ED8' 'Install Windows updates' $(if ($S.sys.drivers.IsChecked) { 'and driver updates.' } else { '(no drivers).' })) }
    if ($S.sys.vendor -and $S.sys.vendor.switch.IsChecked) { $lines += (New-ConfirmLine '#5925DC' ('Update ' + $S.facts.vendor + ' drivers, BIOS and firmware.') 'Keep the PC plugged in.') }
    if ($S.sys.win11 -and $S.sys.win11.switch.IsChecked) { $lines += (New-ConfirmLine '#026AA2' 'Then start the Windows 11 upgrade.' 'Click through setup; it restarts the PC and takes about an hour.') }
    $lines += 'This can take half an hour or more. Close other programs first: a program that is open may not update. Nothing restarts without asking.'
    Show-Dialog 'Ready to start?' $lines 'Start' 'Go back' 'start'
}

function Invoke-SecondButton {
    $S = $script:UW
    $S.win.Close()
}

function Invoke-DialogYes {
    $S = $script:UW
    $S.Overlay.Visibility = 'Collapsed'
    if ($S.dialogMode -eq 'start') { Start-Work }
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
        restorePoint = [bool]$S.sys.restore.switch.IsChecked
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
    $S.ChooseScreen.Visibility = 'Collapsed'
    $S.WorkScreen.Visibility = 'Visible'
    Set-Stepper 2
    $S.WorkTitle.Text = 'Updating ' + $S.label
    $S.WorkSub.Text = 'Keep the PC plugged in and awake. You can leave it to run; this window shows each step as it goes.'
    $S.BigIcon.Children.Clear()
    [void]$S.BigIcon.Children.Add((New-StatusIcon 'running' 54))
    $S.Summary.Text = 'Working... please leave this window open.'
    $S.BtnSecond.Visibility = 'Collapsed'
    $S.BtnMain.Visibility = 'Collapsed'
    $S.TaskList.Children.Clear()
    $S.taskRows = @()
    $n = 0
    foreach ($t in $Tasks) {
        $n++
        $b = New-Object Windows.Controls.Border
        $b.Padding = '18,13,18,13'
        if ($n -lt $Tasks.Count) { $b.BorderBrush = Get-Brush '#EAECF0'; $b.BorderThickness = '0,0,0,1' }
        $g = New-Object Windows.Controls.Grid
        foreach ($w in @('Auto', '*', 'Auto')) { $cd = New-Object Windows.Controls.ColumnDefinition; $cd.Width = $w; $g.ColumnDefinitions.Add($cd) }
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
        [void]$g.Children.Add($sp)
        $pct = New-Text '' 12.5 '#1D4ED8' 'SemiBold'
        $pct.VerticalAlignment = 'Top'
        $pct.Margin = '0,3,0,0'
        [Windows.Controls.Grid]::SetColumn($pct, 2)
        [void]$g.Children.Add($pct)
        $b.Child = $g
        [void]$S.TaskList.Children.Add($b)
        $S.taskRows += @{ task = $t; el = $b; icon = $iconHost; detail = $det; pct = $pct; shown = '' }
    }
    Update-TaskRows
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
        if ($r.shown -ne $state) {
            $r.icon.Content = New-StatusIcon $state 22
            if ($state -eq 'running') {
                $r.el.Background = Get-Brush '#F5F8FF'
                # Keep the running step in view, once the window has laid it out.
                $el = $r.el
                try { [void]$el.Dispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::Loaded, [Action]{ try { $el.BringIntoView() } catch {} }.GetNewClosure()) } catch {}
            } else { $r.el.Background = Get-Brush '#00FFFFFF' }
            $r.shown = $state
        }
        $txt = "$($t.detail)"
        if ($state -eq 'pending' -and -not $txt) { $txt = 'Waiting' }
        if ($r.detail.Text -ne $txt) { $r.detail.Text = $txt }
        $color = '#667085'
        if ($state -eq 'failed') { $color = '#B42318' } elseif ($state -eq 'attention') { $color = '#B54708' }
        $r.detail.Foreground = Get-Brush $color
        if ($state -eq 'running' -and $null -ne $t.percent) { $r.pct.Text = ('{0}%' -f [int]([double]$t.percent * 100)) } else { $r.pct.Text = '' }
        if ($state -eq 'running') {
            $current = $i
            if ($null -ne $t.percent) { $doneCount += [double]$t.percent }
        } elseif ($state -ne 'pending') { $doneCount += 1 }
    }
    $total = [Math]::Max(1, $S.taskRows.Count)
    Set-OverallBar ([Math]::Min(1.0, $doneCount / $total))
    if ($current) { $S.OverallText.Text = ('Step {0} of {1}' -f $current, $S.taskRows.Count) }
}

function Set-OverallBar([double]$Fraction) {
    $S = $script:UW
    $S.frac = $Fraction
    $w = $S.OverallBox.ActualWidth * $Fraction
    if ($w -gt 0 -and $w -lt 8) { $w = 8 }
    $S.OverallFill.Width = $w
}

function Start-Work {
    $S = $script:UW
    $plan = Get-Plan
    $tasks = Get-PlanTasks $plan $S.facts
    Show-WorkScreen $tasks
    $S.working = $true
    $S.result.started = $true
    $sync = [hashtable]::Synchronized(@{ done = $false; restartNeeded = $false })
    $S.sync = $sync
    $settings = @{}
    foreach ($k in $global:CheckupUpd.Keys) { $settings[$k] = $global:CheckupUpd[$k] }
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
    $S.async = $ps.BeginInvoke()
    $timer = New-Object Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(300)
    $timer.Add_Tick({ Watch-Work })
    $S.timer = $timer
    $timer.Start()
}

function Watch-Work {
    $S = $script:UW
    Update-TaskRows
    if (-not $S.sync.done -and -not $S.async.IsCompleted) { return }
    $S.timer.Stop()
    $err = ''
    try { [void]$S.ps.EndInvoke($S.async) } catch { $err = $_.Exception.Message }
    if (-not $err -and $S.ps.Streams.Error.Count -gt 0) { $err = "$($S.ps.Streams.Error[0])" }
    foreach ($t in $S.tasks) {
        if ($t.state -eq 'running' -or ($t.state -eq 'pending' -and -not $S.sync.done)) {
            $t.state = 'failed'
            if ($err) { $t.detail = 'Something unexpected went wrong, so it was stopped (' + (Format-CleanText $err) + ').' } else { $t.detail = 'Did not run' }
        }
    }
    try { $S.ps.Runspace.Dispose(); $S.ps.Dispose() } catch {}
    $S.working = $false
    $S.result.run = $S.settings.Run
    $S.result.restart = [bool]$S.sync.restartNeeded
    Show-DoneScreen
}

function Show-DoneScreen {
    $S = $script:UW
    $S.finished = $true
    Update-TaskRows
    Set-Stepper 3
    $bad = @($S.tasks | Where-Object { $_.state -eq 'failed' -or $_.state -eq 'attention' }).Count
    $win11 = @($S.tasks | Where-Object { $_.kind -eq 'win11' -and $_.state -eq 'done' }).Count -gt 0
    $S.BigIcon.Children.Clear()
    if ($bad -gt 0) {
        [void]$S.BigIcon.Children.Add((New-StatusIcon 'attention' 54))
        $S.WorkTitle.Text = 'Done, with ' + (Get-Plural $bad 'thing' 'things') + ' to check'
        $names = @($S.tasks | Where-Object { $_.state -eq 'failed' -or $_.state -eq 'attention' } | ForEach-Object { "$($_.title)" })
        $list = ($names | Select-Object -First 3) -join ', '
        if ($names.Count -gt 3) { $list += ' and ' + ($names.Count - 3) + ' more' }
        $tail = 'Each is marked below with what to do, and the report lists them too.'
        if ($names.Count -eq 1) { $tail = 'It is marked below with what to do, and the report lists it too.' }
        $S.WorkSub.Text = 'Everything else finished. Needs a look: ' + $list + '. ' + $tail
    } else {
        [void]$S.BigIcon.Children.Add((New-StatusIcon 'done' 54))
        $S.WorkTitle.Text = 'All done'
        $S.WorkSub.Text = 'Everything you chose has finished.'
    }
    Set-OverallBar 1
    $S.OverallText.Text = 'Finished ' + (Get-Date).ToString('h:mm tt')
    $S.NextBox.Visibility = 'Visible'
    if ($win11) {
        $S.NextText.Text = 'Windows 11 setup is open. Follow it to the end; it restarts the PC. Then open Start Check-Up again and choose AFTER to check the PC and finish the report.'
    } elseif ($S.result.restart) {
        $S.NextText.Text = 'Restart the PC to finish installing the updates. Then open Start Check-Up again and choose AFTER to check the PC and finish the report.'
    } else {
        $S.NextText.Text = 'Open Start Check-Up again and choose AFTER. It checks the PC again and adds what changed to the report.'
    }
    $S.WorkScreen.ScrollToTop()
    $S.Summary.Text = 'Saved with this check-up.'
    if ($global:CheckupUpd.DryRun) { $S.Summary.Text = 'Dry run: nothing was changed.' }
    $S.BtnMain.Visibility = 'Visible'
    if ($S.result.restart -and -not $win11) {
        $S.BtnMain.Content = 'Restart now'
        $S.BtnSecond.Content = 'Restart later'
        $S.BtnSecond.Visibility = 'Visible'
    } else {
        $S.BtnMain.Content = 'Close'
        $S.BtnSecond.Visibility = 'Collapsed'
    }
}

# For pictures of each screen during development (-Preview).
function Set-PreviewState([string]$Screen) {
    $S = $script:UW
    if ($Screen -eq 'confirm') { Invoke-MainButton; return }
    if ($Screen -ne 'work' -and $Screen -ne 'done') { return }
    $plan = Get-Plan
    $tasks = Get-PlanTasks $plan $S.facts
    Show-WorkScreen $tasks
    $n = $tasks.Count
    for ($i = 0; $i -lt $n; $i++) {
        $t = $tasks[$i]
        if ($Screen -eq 'done' -or $i -lt [Math]::Floor($n / 2)) {
            $t.state = 'done'
            if ($t.kind -eq 'program' -and $t.item.action -eq 'update') { $t.detail = 'Updated to ' + $t.item.available }
            elseif ($t.kind -eq 'program') { $t.detail = 'Removed' }
            elseif ($t.kind -eq 'restore') { $t.detail = 'Made a restore point' }
            else { $t.detail = 'Finished' }
            if ($Screen -eq 'done' -and $t.kind -eq 'windows') { $t.state = 'attention'; $t.detail = '2 updates installed; 1 could not install (0x800F0922). Try again after the restart.' }
        } elseif ($i -eq [Math]::Floor($n / 2)) {
            $t.state = 'running'; $t.detail = 'Downloading and installing...'; $t.percent = 0.42
        }
    }
    Update-TaskRows
    if ($Screen -eq 'done') {
        $S.working = $false
        $S.result.restart = $true
        Show-DoneScreen
    }
}
