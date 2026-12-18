# QAC Computer Guardian (Windows): the window's layout (XAML), as one text for QacApp.ps1.
# The QAC look (docs\DESIGN.md, "The QAC look"): the street sign's green sidebar, paper pages,
# white cards and the road-sign typeface (Bahnschrift) for headings. Pure ASCII. Dot-sourced by
# QacApp.ps1.

$script:QacXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="QAC Computer Guardian" Width="1180" Height="800" MinWidth="720" MinHeight="600"
        WindowStartupLocation="CenterScreen" Background="#F4F5F1"
        FontFamily="Segoe UI Variable Text, Segoe UI" FontSize="15" Foreground="#15201A"
        UseLayoutRounding="True" SnapsToDevicePixels="True">
  <Window.Resources>
    <FontFamily x:Key="Sign">Bahnschrift, Segoe UI Variable Display, Segoe UI</FontFamily>
    <!-- The focus rings (keyboard only): green, just outside the control. -->
    <Style x:Key="Ring">
      <Setter Property="Control.Template">
        <Setter.Value>
          <ControlTemplate><Border Margin="-4" CornerRadius="13" BorderThickness="2" BorderBrush="#0E5C3A"/></ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="RingRow">
      <Setter Property="Control.Template">
        <Setter.Value>
          <ControlTemplate><Border Margin="2" CornerRadius="8" BorderThickness="2" BorderBrush="#0E5C3A"/></ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="RingLight">
      <Setter Property="Control.Template">
        <Setter.Value>
          <ControlTemplate><Border Margin="-3" CornerRadius="12" BorderThickness="2" BorderBrush="White"/></ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Card" TargetType="Border">
      <Setter Property="Background" Value="White"/>
      <Setter Property="CornerRadius" Value="16"/>
      <Setter Property="BorderBrush" Value="#E2E5DE"/>
      <Setter Property="BorderThickness" Value="1"/>
    </Style>
    <Style x:Key="H1" TargetType="TextBlock">
      <Setter Property="FontFamily" Value="{StaticResource Sign}"/>
      <Setter Property="FontWeight" Value="Bold"/>
      <Setter Property="FontSize" Value="34"/>
      <Setter Property="TextWrapping" Value="Wrap"/>
    </Style>
    <Style x:Key="H2" TargetType="TextBlock">
      <Setter Property="FontFamily" Value="{StaticResource Sign}"/>
      <Setter Property="FontWeight" Value="Bold"/>
      <Setter Property="FontSize" Value="20"/>
      <Setter Property="TextWrapping" Value="Wrap"/>
    </Style>
    <Style x:Key="Body" TargetType="TextBlock">
      <Setter Property="FontSize" Value="15"/>
      <Setter Property="Foreground" Value="#4F5B53"/>
      <Setter Property="TextWrapping" Value="Wrap"/>
    </Style>
    <Style x:Key="Primary" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource Ring}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="B" CornerRadius="10" Background="#0E5C3A" BorderBrush="#0E5C3A" BorderThickness="1" Padding="20,0" MinHeight="44" MinWidth="96">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" TextElement.Foreground="White" TextElement.FontWeight="SemiBold" TextElement.FontSize="15"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="#0A4A2E"/><Setter TargetName="B" Property="BorderBrush" Value="#0A4A2E"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="B" Property="Background" Value="#083B25"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Background" Value="#9DBBAA"/><Setter TargetName="B" Property="BorderBrush" Value="#9DBBAA"/><Setter Property="Cursor" Value="Arrow"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Secondary" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource Ring}"/>
      <Setter Property="Foreground" Value="#15201A"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="B" CornerRadius="10" Background="White" BorderBrush="#C5CCC3" BorderThickness="1" Padding="20,0" MinHeight="44" MinWidth="96">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" TextElement.Foreground="{TemplateBinding Foreground}" TextElement.FontWeight="SemiBold" TextElement.FontSize="15"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="#F4F5F1"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="B" Property="Background" Value="#EEF0EB"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Opacity" Value="0.5"/><Setter Property="Cursor" Value="Arrow"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- Home: the big Start button on the green band (white, green words), and the smaller ones
         beside it (a white line on the green). -->
    <Style x:Key="OnGreen" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource RingLight}"/>
      <Setter Property="Foreground" Value="#0E5C3A"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="B" CornerRadius="10" Background="White" Padding="30,0" MinHeight="52" MinWidth="140">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" TextElement.Foreground="{TemplateBinding Foreground}" TextElement.FontWeight="SemiBold" TextElement.FontSize="17"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="#E6F0EA"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="B" Property="Background" Value="#DCE8E1"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Opacity" Value="0.6"/><Setter Property="Cursor" Value="Arrow"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="OnGreenLine" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource RingLight}"/>
      <Setter Property="Foreground" Value="White"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="B" CornerRadius="9" Background="Transparent" BorderBrush="#99FFFFFF" BorderThickness="1" Padding="18,0" MinHeight="40">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" TextElement.Foreground="{TemplateBinding Foreground}" TextElement.FontWeight="Medium" TextElement.FontSize="14"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="#1AFFFFFF"/><Setter TargetName="B" Property="BorderBrush" Value="White"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="B" Property="Background" Value="#2EFFFFFF"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- A whole card or row that is a button (History, the report rows, the examples). -->
    <Style x:Key="Plain" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource RingRow}"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="BorderBrush" Value="#EEF0EB"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="B" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" Padding="{TemplateBinding Padding}">
              <ContentPresenter/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="#FAFBF8"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="B" Property="Background" Value="#F4F5F1"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- Scam safety (QacLessonsPage.ps1). A whole lesson card that is a button: white, green edge on hover. -->
    <Style x:Key="RingCard">
      <Setter Property="Control.Template">
        <Setter.Value>
          <ControlTemplate><Border Margin="-4" CornerRadius="20" BorderThickness="2" BorderBrush="#0E5C3A"/></ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="CardButton" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource RingCard}"/>
      <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
      <Setter Property="VerticalContentAlignment" Value="Stretch"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="B" CornerRadius="16" Background="White" BorderBrush="#E2E5DE" BorderThickness="1" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Stretch" VerticalAlignment="Stretch"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="#0E5C3A"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="B" Property="Background" Value="#FAFBF8"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- A quiz answer: a full-width white button with its words at the left; the page turns its edge
         and fill green (right) or red (wrong) once one is picked. -->
    <Style x:Key="Choice" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource Ring}"/>
      <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
      <Setter Property="Background" Value="White"/>
      <Setter Property="BorderBrush" Value="#C5CCC3"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="B" CornerRadius="10" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1.5" Padding="18,12" MinHeight="48">
              <ContentPresenter HorizontalAlignment="Stretch" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="#0E5C3A"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter Property="Cursor" Value="Arrow"/><Setter TargetName="B" Property="BorderBrush" Value="{Binding BorderBrush, RelativeSource={RelativeSource TemplatedParent}}"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- A small text button (the lessons' "All lessons" link): green words, a soft tile on hover. -->
    <Style x:Key="LinkButton" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource RingRow}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="B" CornerRadius="8" Background="Transparent" Padding="8,6,12,6" MinHeight="36">
              <ContentPresenter VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="#E6F0EA"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- The sidebar's pages: a line icon (Tag: path data in a 24 x 24 box) and the name. -->
    <Style x:Key="Nav" TargetType="RadioButton">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource RingLight}"/>
      <Setter Property="Margin" Value="0,0,0,4"/>
      <Setter Property="MinHeight" Value="44"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="B" CornerRadius="10" Background="Transparent" Padding="14,0" MinHeight="{TemplateBinding MinHeight}">
              <Grid VerticalAlignment="Center">
                <Grid.ColumnDefinitions><ColumnDefinition Width="32"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                <Viewbox Width="20" Height="20" HorizontalAlignment="Left" VerticalAlignment="Center">
                  <Grid Width="24" Height="24">
                    <Path x:Name="G" Data="{Binding Tag, RelativeSource={RelativeSource TemplatedParent}}" Stroke="#E2ECE6" StrokeThickness="2" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round"/>
                  </Grid>
                </Viewbox>
                <TextBlock x:Name="T" Grid.Column="1" Text="{TemplateBinding Content}" FontSize="15" FontWeight="Medium" Foreground="#E2ECE6" VerticalAlignment="Center"/>
              </Grid>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="B" Property="Background" Value="#1AFFFFFF"/>
                <Setter TargetName="T" Property="Foreground" Value="White"/>
                <Setter TargetName="G" Property="Stroke" Value="White"/>
              </Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="B" Property="Background" Value="White"/>
                <Setter TargetName="G" Property="Stroke" Value="#0E5C3A"/>
                <Setter TargetName="T" Property="Foreground" Value="#0E5C3A"/>
                <Setter TargetName="T" Property="FontWeight" Value="SemiBold"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- An on/off switch. -->
    <Style x:Key="Toggle" TargetType="CheckBox">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource Ring}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <StackPanel Orientation="Horizontal" Background="Transparent">
              <Grid Width="52" Height="30" VerticalAlignment="Center">
                <Border x:Name="Track" CornerRadius="15" Background="#C5CCC3"/>
                <Ellipse x:Name="Knob" Width="24" Height="24" Fill="White" HorizontalAlignment="Left" Margin="3,0,0,0">
                  <Ellipse.Effect><DropShadowEffect BlurRadius="3" ShadowDepth="1" Direction="270" Opacity="0.25"/></Ellipse.Effect>
                </Ellipse>
              </Grid>
              <ContentPresenter Margin="12,0,0,0" VerticalAlignment="Center"/>
            </StackPanel>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Track" Property="Background" Value="#B5BDB3"/></Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="Track" Property="Background" Value="#0E5C3A"/>
                <Setter TargetName="Knob" Property="HorizontalAlignment" Value="Right"/>
                <Setter TargetName="Knob" Property="Margin" Value="0,0,3,0"/>
              </Trigger>
              <MultiTrigger>
                <MultiTrigger.Conditions><Condition Property="IsChecked" Value="True"/><Condition Property="IsMouseOver" Value="True"/></MultiTrigger.Conditions>
                <Setter TargetName="Track" Property="Background" Value="#0A4A2E"/>
              </MultiTrigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- A drop-down list (the reminder's day). -->
    <Style x:Key="Pick" TargetType="ComboBox">
      <Setter Property="FocusVisualStyle" Value="{StaticResource Ring}"/>
      <Setter Property="MinHeight" Value="40"/>
      <Setter Property="FontSize" Value="15"/>
      <Setter Property="FontWeight" Value="Medium"/>
      <Setter Property="Foreground" Value="#15201A"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ComboBox">
            <Grid>
              <ToggleButton Focusable="False" ClickMode="Press" IsChecked="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}">
                <ToggleButton.Template>
                  <ControlTemplate TargetType="ToggleButton">
                    <Border x:Name="B" Background="White" BorderBrush="#C5CCC3" BorderThickness="1" CornerRadius="8">
                      <Path HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,12,0" Data="M 0 0 L 5 5 L 10 0" Stroke="#4F5B53" StrokeThickness="1.8" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round"/>
                    </Border>
                    <ControlTemplate.Triggers>
                      <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="#F4F5F1"/></Trigger>
                    </ControlTemplate.Triggers>
                  </ControlTemplate>
                </ToggleButton.Template>
              </ToggleButton>
              <ContentPresenter IsHitTestVisible="False" Margin="12,0,34,0" VerticalAlignment="Center" HorizontalAlignment="Left" Content="{TemplateBinding SelectionBoxItem}" ContentTemplate="{TemplateBinding SelectionBoxItemTemplate}"/>
              <Popup x:Name="PART_Popup" Placement="Bottom" IsOpen="{TemplateBinding IsDropDownOpen}" AllowsTransparency="True" Focusable="False" PopupAnimation="None">
                <Border Background="White" BorderBrush="#C5CCC3" BorderThickness="1" CornerRadius="8" Margin="0,4,0,0" MinWidth="{Binding ActualWidth, RelativeSource={RelativeSource TemplatedParent}}" MaxHeight="{TemplateBinding MaxDropDownHeight}">
                  <ScrollViewer Margin="4" VerticalScrollBarVisibility="Auto"><ItemsPresenter KeyboardNavigation.DirectionalNavigation="Contained"/></ScrollViewer>
                </Border>
              </Popup>
            </Grid>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="ComboBoxItem">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ComboBoxItem">
            <Border x:Name="B" CornerRadius="6" Padding="10,6" Background="Transparent"><ContentPresenter/></Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsHighlighted" Value="True"><Setter TargetName="B" Property="Background" Value="#F4F5F1"/></Trigger>
              <Trigger Property="IsSelected" Value="True"><Setter TargetName="B" Property="Background" Value="#E6F0EA"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- The Passwords page's box (a hidden one and a shown one), drawn inside a rounded border. -->
    <Style x:Key="PwBox" TargetType="PasswordBox">
      <Setter Property="FontSize" Value="20"/>
      <Setter Property="Foreground" Value="#15201A"/>
      <Setter Property="VerticalContentAlignment" Value="Center"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="PasswordBox">
            <ScrollViewer x:Name="PART_ContentHost" Focusable="False" HorizontalScrollBarVisibility="Hidden" VerticalScrollBarVisibility="Hidden" VerticalAlignment="Center"/>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="PwText" TargetType="TextBox">
      <Setter Property="FontSize" Value="20"/>
      <Setter Property="Foreground" Value="#15201A"/>
      <Setter Property="VerticalContentAlignment" Value="Center"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="TextBox">
            <ScrollViewer x:Name="PART_ContentHost" Focusable="False" HorizontalScrollBarVisibility="Hidden" VerticalScrollBarVisibility="Hidden" VerticalAlignment="Center"/>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- A one-line text box (Settings > Who to ask for help): white, rounded, green when typed in. -->
    <Style x:Key="Field" TargetType="TextBox">
      <Setter Property="FontSize" Value="15"/>
      <Setter Property="Foreground" Value="#15201A"/>
      <Setter Property="MinHeight" Value="44"/>
      <Setter Property="VerticalContentAlignment" Value="Center"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="TextBox">
            <Border x:Name="B" Background="White" BorderBrush="#C5CCC3" BorderThickness="1" CornerRadius="8" Padding="12,0">
              <ScrollViewer x:Name="PART_ContentHost" Focusable="False" HorizontalScrollBarVisibility="Hidden" VerticalScrollBarVisibility="Hidden" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="#9AA59C"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="#0E5C3A"/><Setter TargetName="B" Property="BorderThickness" Value="2"/><Setter TargetName="B" Property="Padding" Value="11,0"/></Trigger>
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
              <Border x:Name="Trough" Background="#E2E6DF" CornerRadius="4" Margin="3,2"/>
              <Track x:Name="PART_Track" IsDirectionReversed="True" Margin="3,2">
                <Track.DecreaseRepeatButton><RepeatButton Style="{StaticResource ScrollPage}" Command="ScrollBar.PageUpCommand"/></Track.DecreaseRepeatButton>
                <Track.IncreaseRepeatButton><RepeatButton Style="{StaticResource ScrollPage}" Command="ScrollBar.PageDownCommand"/></Track.IncreaseRepeatButton>
                <Track.Thumb>
                  <Thumb>
                    <Thumb.Template>
                      <ControlTemplate TargetType="Thumb">
                        <Border x:Name="Handle" CornerRadius="4" Background="#6E7A6D"/>
                        <ControlTemplate.Triggers>
                          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Handle" Property="Background" Value="#4F5A4E"/></Trigger>
                          <Trigger Property="IsDragging" Value="True"><Setter TargetName="Handle" Property="Background" Value="#3E483D"/></Trigger>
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

  <Grid x:Name="Root" Background="#F4F5F1">
    <Grid.ColumnDefinitions>
      <ColumnDefinition Width="248"/>
      <ColumnDefinition Width="*"/>
    </Grid.ColumnDefinitions>

    <!-- The sidebar: the street sign's green, with a faded Q
         in its top corner. -->
    <Border x:Name="Sidebar" Background="#0E5C3A" ClipToBounds="True">
      <Grid>
        <Canvas IsHitTestVisible="False">
          <Viewbox Width="360" Height="360" Canvas.Left="-90" Canvas.Top="-70" Opacity="0.08">
            <Grid Width="100" Height="100">
              <Path Data="M24 18 Q34 12 46 14 Q56 16 61 28 L73 58 Q76 68 67 73 L50 83 Q40 89 33 80 L16 40 Q12 26 24 18 Z" Stroke="White" StrokeThickness="9" StrokeLineJoin="Round" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
              <Path Data="M69 65 Q76 78 88 88" Stroke="White" StrokeThickness="9" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
            </Grid>
          </Viewbox>
        </Canvas>
        <Grid x:Name="SidebarGrid" Margin="16,24,16,22">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
          <Grid x:Name="BrandRow" Margin="6,0,6,0">
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <Border BorderBrush="White" BorderThickness="2" CornerRadius="7" Padding="8,5,8,3" VerticalAlignment="Center">
              <TextBlock Text="QAC" FontFamily="{StaticResource Sign}" FontWeight="Bold" FontSize="22" Foreground="White"/>
            </Border>
            <StackPanel x:Name="BrandText" Grid.Column="1" Margin="12,0,0,0" VerticalAlignment="Center">
              <Viewbox StretchDirection="DownOnly" HorizontalAlignment="Left"><TextBlock Text="Computer Guardian" FontSize="15" FontWeight="SemiBold" Foreground="White"/></Viewbox>
              <TextBlock Text="Keeps this PC safer by keeping it up to date" FontSize="12" Foreground="#C4D8CC" TextWrapping="Wrap" Margin="0,2,0,0"/>
            </StackPanel>
          </Grid>
          <!-- In a short window the list scrolls, so the card and the version line below always show. -->
          <ScrollViewer x:Name="NavScroll" Grid.Row="1" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Focusable="False">
          <StackPanel x:Name="NavList" Margin="0,28,0,0">
            <RadioButton x:Name="NavHome" Style="{StaticResource Nav}" GroupName="nav" Content="Home" IsChecked="True" Tag="M3 10.5 L12 3 L21 10.5 M5 9.5 V21 H19 V9.5 M10 21 V15 H14 V21"/>
            <RadioButton x:Name="NavOverview" Style="{StaticResource Nav}" GroupName="nav" Content="Last report" Tag="M7 3 H17 A2 2 0 0 1 19 5 V19 A2 2 0 0 1 17 21 H7 A2 2 0 0 1 5 19 V5 A2 2 0 0 1 7 3 Z M9 8 H15 M9 12 H15 M9 16 H13"/>
            <RadioButton x:Name="NavUpdates" Style="{StaticResource Nav}" GroupName="nav" Content="Updates" Tag="M20 11 A8 8 0 0 0 5.1 7.5 M4 4 V8 H8 M4 13 A8 8 0 0 0 18.9 16.5 M20 20 V16 H16"/>
            <RadioButton x:Name="NavHistory" Style="{StaticResource Nav}" GroupName="nav" Content="History" Tag="M3 12 A9 9 0 1 0 21 12 A9 9 0 1 0 3 12 Z M12 7 V12 L15 14"/>
            <RadioButton x:Name="NavSettings" Style="{StaticResource Nav}" GroupName="nav" Content="Settings" Tag="M4 6 H13 M17 6 H20 M4 12 H7 M11 12 H20 M4 18 H15 M19 18 H20 M13 6 A2 2 0 1 0 17 6 A2 2 0 1 0 13 6 Z M7 12 A2 2 0 1 0 11 12 A2 2 0 1 0 7 12 Z M15 18 A2 2 0 1 0 19 18 A2 2 0 1 0 15 18 Z"/>
            <!-- A small section label, not a page: it takes no click and no Tab. -->
            <TextBlock x:Name="NavTraining" Text="TRAINING" FontSize="12" FontWeight="SemiBold" Foreground="#BFD4C8" Margin="14,22,0,6" Focusable="False" IsHitTestVisible="False"/>
            <RadioButton x:Name="NavLessons" Style="{StaticResource Nav}" GroupName="nav" Content="Scam safety" Tag="M12 3 L20 6 V12 C20 16.5 16.6 20.2 12 21 C7.4 20.2 4 16.5 4 12 V6 Z M8.5 12 L11 14.5 L15.5 10"/>
            <RadioButton x:Name="NavPasswords" Style="{StaticResource Nav}" GroupName="nav" Content="Password strength" Tag="M7 11 H17 A2 2 0 0 1 19 13 V19 A2 2 0 0 1 17 21 H7 A2 2 0 0 1 5 19 V13 A2 2 0 0 1 7 11 Z M8 11 V8 A4 4 0 0 1 16 8 V11"/>
            <RadioButton x:Name="NavAi" Style="{StaticResource Nav}" GroupName="nav" Content="Learn about AI" Tag="M9 18 H15 M10 21 H14 M12 3 A6 6 0 0 0 8 13.5 C8.6 14.1 9 14.9 9 16 H15 C15 14.9 15.4 14.1 16 13.5 A6 6 0 0 0 12 3 Z"/>
          </StackPanel>
          </ScrollViewer>
          <!-- "Need a hand?": who set the app up, from "QAC helper.json" (plain text, never a link). -->
          <Border x:Name="HelperCard" Grid.Row="3" Background="#0A4A2E" CornerRadius="12" Padding="16,14" Visibility="Collapsed" Margin="0,0,0,16">
            <StackPanel>
              <TextBlock Text="NEED A HAND?" FontSize="12" FontWeight="SemiBold" Foreground="#BFD4C8"/>
              <TextBlock x:Name="HelperName" FontSize="15" FontWeight="SemiBold" Foreground="White" Margin="0,6,0,0" TextWrapping="Wrap"/>
              <TextBlock x:Name="HelperContact" FontSize="14" Foreground="#DCE8E1" Margin="0,2,0,0" TextWrapping="Wrap"/>
            </StackPanel>
          </Border>
          <!-- In a narrow window (the sidebar a rail of icons): "Need a hand?" as a small sign, its words in a tooltip. -->
          <Border x:Name="HelperMini" Grid.Row="3" Background="#0A4A2E" CornerRadius="10" Width="44" Height="44" HorizontalAlignment="Center" Margin="0,0,0,12" Visibility="Collapsed" Focusable="True" FocusVisualStyle="{StaticResource RingLight}">
            <TextBlock Text="?" FontFamily="{StaticResource Sign}" FontWeight="Bold" FontSize="20" Foreground="White" HorizontalAlignment="Center" VerticalAlignment="Center"/>
          </Border>
          <TextBlock x:Name="RailVersion" Grid.Row="4" FontSize="12" Foreground="#BFD4C8" Margin="6,0,6,0"/>
        </Grid>
      </Grid>
    </Border>

    <Grid x:Name="PageArea" Grid.Column="1" Background="#F4F5F1">
      <!-- Home, Last report (the overview), History and Done: native pages, drawn into ReportPanel. -->
      <ScrollViewer x:Name="ReportScroll" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Focusable="False">
        <StackPanel x:Name="ReportPanel" MaxWidth="1000" Margin="40,32,40,48"/>
      </ScrollViewer>

      <!-- Checking -->
      <ScrollViewer x:Name="CheckScreen" Visibility="Collapsed" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
        <StackPanel MaxWidth="1000" Margin="40,32,40,48">
          <Grid>
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <Grid x:Name="BigIcon" Width="58" Height="58" VerticalAlignment="Top" Margin="0,0,20,0"/>
            <StackPanel Grid.Column="1" VerticalAlignment="Center">
              <TextBlock x:Name="ChkTitle" Style="{StaticResource H1}"/>
              <TextBlock x:Name="ChkSub" Style="{StaticResource Body}" FontSize="16" Foreground="#36413A" Margin="0,8,0,0"/>
            </StackPanel>
          </Grid>
          <Border x:Name="BarPanel" Style="{StaticResource Card}" Padding="28,24" Margin="0,24,0,0">
            <StackPanel>
              <TextBlock x:Name="OverallText" FontSize="15" Foreground="#4F5B53"/>
              <Grid x:Name="OverallBox" Height="12" Margin="0,14,0,0">
                <Border CornerRadius="6" Background="#E8EBE5"/>
                <Border x:Name="OverallFill" CornerRadius="6" Background="#0E5C3A" HorizontalAlignment="Left" Width="0"/>
              </Grid>
            </StackPanel>
          </Border>
          <Border x:Name="ListCard" Style="{StaticResource Card}" Margin="0,24,0,0" ClipToBounds="True">
            <StackPanel x:Name="ListRows"/>
          </Border>
          <StackPanel Orientation="Horizontal" Margin="0,24,0,0">
            <Button x:Name="BtnStop" Style="{StaticResource Secondary}" Content="Stop" Margin="0,0,12,0"/>
            <Button x:Name="BtnRetry" Style="{StaticResource Primary}" Content="Try again" Visibility="Collapsed" Margin="0,0,12,0"/>
            <Button x:Name="BtnBackReport" Style="{StaticResource Secondary}" Content="Back to your report" Visibility="Collapsed"/>
          </StackPanel>
        </StackPanel>
      </ScrollViewer>

      <!-- Updates: the update screens are built in here, in the QAC theme. -->
      <!-- While a check runs, the update screens are greyed and UpdatesLock says why (QacApp.ps1). -->
      <Border x:Name="UpdatesBorder" Visibility="Collapsed" Background="#F4F5F1">
        <DockPanel LastChildFill="True">
          <Border x:Name="UpdatesLock" DockPanel.Dock="Top" Visibility="Collapsed" Background="#FDF0D5" BorderBrush="#F2D39B" BorderThickness="0,0,0,1" Padding="24,12">
            <TextBlock Text="Your computer is being checked. Updates can start when the check has finished." FontSize="15" Foreground="#8A4500" TextWrapping="Wrap"/>
          </Border>
          <ContentControl x:Name="UpdatesHost" HorizontalContentAlignment="Stretch" VerticalContentAlignment="Stretch" IsTabStop="False"/>
        </DockPanel>
      </Border>

      <!-- Passwords: how strong a password is and how to make good ones (QacPages.ps1). Nothing
           typed is kept: the page is emptied whenever it is left. -->
      <ScrollViewer x:Name="PasswordScreen" Visibility="Collapsed" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
        <StackPanel x:Name="PwPanel" MaxWidth="1000" Margin="40,32,40,48"/>
      </ScrollViewer>

      <!-- Learn about AI: the Government of Canada's free AI course (QacAiPage.ps1, apps\shared\AI.md).
           Its buttons only open the course's web pages, through Explorer. -->
      <ScrollViewer x:Name="AiScreen" Visibility="Collapsed" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
        <StackPanel x:Name="AiPanel" MaxWidth="1000" Margin="40,32,40,48"/>
      </ScrollViewer>

      <!-- Scam safety: short lessons on the scams AI makes more convincing (QacLessonsPage.ps1,
           apps\shared\LESSONS.md). Drawn pictures only: no links, nothing is sent. -->
      <ScrollViewer x:Name="LessonsScreen" Visibility="Collapsed" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
        <StackPanel x:Name="LessonsPanel" MaxWidth="1000" Margin="40,32,40,48"/>
      </ScrollViewer>

      <!-- Settings -->
      <ScrollViewer x:Name="SettingsScreen" Visibility="Collapsed" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
        <StackPanel MaxWidth="1000" Margin="40,32,40,48">
          <TextBlock Text="Settings" Style="{StaticResource H1}"/>

          <Border Style="{StaticResource Card}" Padding="28,24" Margin="0,20,0,0">
            <StackPanel>
              <Grid>
                <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                <StackPanel Margin="0,0,20,0">
                  <TextBlock Text="Reminder" Style="{StaticResource H2}"/>
                  <TextBlock Text="A small notice asks if you would like to check your computer, unless it was checked recently. It never starts anything by itself." Style="{StaticResource Body}" Margin="0,4,0,0"/>
                </StackPanel>
                <CheckBox x:Name="ReminderBox" Grid.Column="1" Style="{StaticResource Toggle}" VerticalAlignment="Top" AutomationProperties.Name="Remind me to check this computer"/>
              </Grid>
              <StackPanel x:Name="DayRow" Orientation="Horizontal" Margin="0,16,0,0">
                <TextBlock Text="Remind me" VerticalAlignment="Center" FontSize="15"/>
                <ComboBox x:Name="EveryBox" Style="{StaticResource Pick}" Width="150" Margin="10,0,0,0" AutomationProperties.Name="How often"/>
                <TextBlock x:Name="DayOnText" Text="on day" VerticalAlignment="Center" FontSize="15" Margin="10,0,0,0"/>
                <ComboBox x:Name="DayBox" Style="{StaticResource Pick}" Width="80" Margin="10,0,0,0" AutomationProperties.Name="Day of the month"/>
                <ComboBox x:Name="WeekdayBox" Style="{StaticResource Pick}" Width="150" Margin="10,0,0,0" AutomationProperties.Name="Day of the week" Visibility="Collapsed"/>
                <TextBlock Text="at 10:00 AM" VerticalAlignment="Center" FontSize="15" Margin="10,0,0,0"/>
              </StackPanel>
              <TextBlock x:Name="ReminderNote" Margin="0,12,0,0" Foreground="#166534" TextWrapping="Wrap" Visibility="Collapsed"/>
            </StackPanel>
          </Border>

          <Border Style="{StaticResource Card}" Padding="28,24" Margin="0,20,0,0">
            <StackPanel>
              <Grid>
                <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                <StackPanel Margin="0,0,24,0">
                  <TextBlock Text="Save a report" Style="{StaticResource H2}"/>
                  <TextBlock Text="Save your latest check as a file you can keep, print, or send to someone yourself. The app never sends anything." Style="{StaticResource Body}" Margin="0,4,0,0"/>
                </StackPanel>
                <Button x:Name="BtnSave" Grid.Column="1" Style="{StaticResource Secondary}" Content="Save report" VerticalAlignment="Center"/>
              </Grid>
              <TextBlock x:Name="SaveNote" Margin="0,12,0,0" Foreground="#166534" TextWrapping="Wrap" Visibility="Collapsed"/>
            </StackPanel>
          </Border>

          <!-- Who to ask for help: the sidebar's "Need a hand?" card, changeable here (docs\DESIGN.md). -->
          <Border Style="{StaticResource Card}" Padding="28,24" Margin="0,20,0,0">
            <StackPanel>
              <TextBlock Text="Who to ask for help" Style="{StaticResource H2}"/>
              <TextBlock Text="Shown at the bottom of the sidebar under &quot;Need a hand?&quot;, so people know who to call or email. Whoever looks after this computer can change it here." Style="{StaticResource Body}" Margin="0,4,0,0"/>
              <Grid Margin="0,18,0,0">
                <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="20"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                <StackPanel>
                  <TextBlock x:Name="HelperNameLabel" Text="Name" FontSize="14" FontWeight="SemiBold" Foreground="#36413A" Margin="0,0,0,6"/>
                  <TextBox x:Name="HelperNameBox" Style="{StaticResource Field}" MaxLength="60" AcceptsReturn="False" AcceptsTab="False" AutomationProperties.LabeledBy="{Binding ElementName=HelperNameLabel}"/>
                </StackPanel>
                <StackPanel Grid.Column="2">
                  <TextBlock x:Name="HelperContactLabel" Text="Phone or email" FontSize="14" FontWeight="SemiBold" Foreground="#36413A" Margin="0,0,0,6"/>
                  <TextBox x:Name="HelperContactBox" Style="{StaticResource Field}" MaxLength="60" AcceptsReturn="False" AcceptsTab="False" AutomationProperties.LabeledBy="{Binding ElementName=HelperContactLabel}"/>
                </StackPanel>
              </Grid>
              <StackPanel Orientation="Horizontal" Margin="0,18,0,0">
                <Button x:Name="BtnHelperSave" Style="{StaticResource Primary}" Content="Save" AutomationProperties.AutomationId="HelperSave"/>
                <Button x:Name="BtnHelperRemove" Style="{StaticResource Secondary}" Content="Remove" Margin="12,0,0,0" Visibility="Collapsed" AutomationProperties.AutomationId="HelperRemove"/>
              </StackPanel>
              <TextBlock x:Name="HelperNote" Margin="0,12,0,0" Foreground="#166534" TextWrapping="Wrap" Visibility="Collapsed"/>
            </StackPanel>
          </Border>

          <Border Style="{StaticResource Card}" Padding="28,24" Margin="0,20,0,0">
            <StackPanel>
              <TextBlock Text="Privacy" Style="{StaticResource H2}"/>
              <Grid Margin="0,10,0,0">
                <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                <Viewbox Width="20" Height="20" VerticalAlignment="Top" Margin="0,1,12,0">
                  <Grid Width="24" Height="24">
                    <Path Data="M7 11 H17 A2 2 0 0 1 19 13 V19 A2 2 0 0 1 17 21 H7 A2 2 0 0 1 5 19 V13 A2 2 0 0 1 7 11 Z M8 11 V8 A4 4 0 0 1 16 8 V11" Stroke="#0E5C3A" StrokeThickness="2" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round"/>
                  </Grid>
                </Viewbox>
                <TextBlock Grid.Column="1" Text="Your checks stay on this computer and are never sent anywhere. The app never reads your saved passwords, browsing history, cookies or personal files. From your web browsers, it notes only their add-ons, search engine and the websites allowed to send you notifications." Style="{StaticResource Body}" Foreground="#36413A"/>
              </Grid>
              <TextBlock x:Name="AboutFolder" FontSize="13" Foreground="#5E6A62" TextWrapping="Wrap" Margin="0,10,0,0"/>
            </StackPanel>
          </Border>

          <Border Style="{StaticResource Card}" Padding="28,24" Margin="0,20,0,0">
            <StackPanel>
              <TextBlock Text="Uninstall" Style="{StaticResource H2}"/>
              <TextBlock Text="To remove this app and its reminder, open Windows Settings, then Apps (on Windows 10: Apps and features). Find QAC Computer Guardian in the list and choose Uninstall. You can choose to keep your past checks." Style="{StaticResource Body}" Margin="0,4,0,0"/>
            </StackPanel>
          </Border>

          <Grid x:Name="AboutLine" Margin="4,20,4,0">
            <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
            <TextBlock x:Name="AboutName" FontSize="13" Foreground="#5E6A62"/>
            <TextBlock Grid.Column="1" Text="Made to help keep your computer safe and up to date" FontSize="13" Foreground="#5E6A62"/>
          </Grid>
        </StackPanel>
      </ScrollViewer>
    </Grid>

    <Grid x:Name="Overlay" Grid.ColumnSpan="2" Background="#6615201A" Visibility="Collapsed">
      <Border Background="White" CornerRadius="16" Width="520" VerticalAlignment="Center" HorizontalAlignment="Center" Padding="28,26">
        <Border.Effect><DropShadowEffect BlurRadius="34" ShadowDepth="8" Direction="270" Opacity="0.22"/></Border.Effect>
        <StackPanel>
          <TextBlock x:Name="DlgTitle" Style="{StaticResource H2}" FontSize="22"/>
          <TextBlock x:Name="DlgText" Style="{StaticResource Body}" Foreground="#36413A" Margin="0,10,0,0"/>
          <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,24,0,0">
            <Button x:Name="DlgNo" Style="{StaticResource Secondary}" Content="Go back" Margin="0,0,12,0"/>
            <Button x:Name="DlgYes" Style="{StaticResource Primary}" Content="OK"/>
          </StackPanel>
        </StackPanel>
      </Border>
    </Grid>
  </Grid>
</Window>
'@
