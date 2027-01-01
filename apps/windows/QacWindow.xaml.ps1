# Guard & Guide (Windows): the window's layout (XAML), as one text for QacApp.ps1.
# The QAC look (docs\DESIGN.md, "The QAC look", Clear): a light grey sidebar, pale pages, white
# cards, one teal accent, and Segoe UI Variable Display (semibold) for headings. Pure ASCII. Dot-sourced by
# QacApp.ps1.

$script:QacXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Guard &amp; Guide" Width="1180" Height="810" MinWidth="720" MinHeight="600"
        WindowStartupLocation="CenterScreen" Background="#F7F8FA"
        FontFamily="Segoe UI Variable Text, Segoe UI" FontSize="15" Foreground="#101828"
        UseLayoutRounding="True" SnapsToDevicePixels="True">
  <Window.Resources>
    <FontFamily x:Key="Sign">Segoe UI Variable Display, Segoe UI</FontFamily>
    <!-- The focus rings (keyboard only): teal, just outside the control. -->
    <Style x:Key="Ring">
      <Setter Property="Control.Template">
        <Setter.Value>
          <ControlTemplate><Border Margin="-4" CornerRadius="13" BorderThickness="2" BorderBrush="#0F766E"/></ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="RingRow">
      <Setter Property="Control.Template">
        <Setter.Value>
          <ControlTemplate><Border Margin="2" CornerRadius="8" BorderThickness="2" BorderBrush="#0F766E"/></ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="RingLight">
      <Setter Property="Control.Template">
        <Setter.Value>
          <ControlTemplate><Border Margin="-3" CornerRadius="12" BorderThickness="2" BorderBrush="#0F766E"/></ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Card" TargetType="Border">
      <Setter Property="Background" Value="White"/>
      <Setter Property="CornerRadius" Value="16"/>
      <Setter Property="BorderBrush" Value="#E4E7EC"/>
      <Setter Property="BorderThickness" Value="1"/>
    </Style>
    <Style x:Key="H1" TargetType="TextBlock">
      <Setter Property="FontFamily" Value="{StaticResource Sign}"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="FontSize" Value="34"/>
      <Setter Property="TextWrapping" Value="Wrap"/>
    </Style>
    <Style x:Key="H2" TargetType="TextBlock">
      <Setter Property="FontFamily" Value="{StaticResource Sign}"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="FontSize" Value="20"/>
      <Setter Property="TextWrapping" Value="Wrap"/>
    </Style>
    <Style x:Key="Body" TargetType="TextBlock">
      <Setter Property="FontSize" Value="15"/>
      <Setter Property="Foreground" Value="#475467"/>
      <Setter Property="TextWrapping" Value="Wrap"/>
    </Style>
    <Style x:Key="Primary" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource Ring}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="B" CornerRadius="10" Background="#0F766E" BorderBrush="#0F766E" BorderThickness="1" Padding="20,0" MinHeight="44" MinWidth="96">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" TextElement.Foreground="White" TextElement.FontWeight="SemiBold" TextElement.FontSize="15"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="#115E59"/><Setter TargetName="B" Property="BorderBrush" Value="#115E59"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="B" Property="Background" Value="#134E4A"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Background" Value="#99CCC5"/><Setter TargetName="B" Property="BorderBrush" Value="#99CCC5"/><Setter Property="Cursor" Value="Arrow"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Secondary" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource Ring}"/>
      <Setter Property="Foreground" Value="#101828"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="B" CornerRadius="10" Background="White" BorderBrush="#D0D5DD" BorderThickness="1" Padding="20,0" MinHeight="44" MinWidth="96">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" TextElement.Foreground="{TemplateBinding Foreground}" TextElement.FontWeight="SemiBold" TextElement.FontSize="15"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="#F7F8FA"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="B" Property="Background" Value="#EAECF0"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Opacity" Value="0.5"/><Setter Property="Cursor" Value="Arrow"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- Home: the big Start button (teal, white words), and the smaller ones beside it (white, with
         an edge). The names are kept from the green look. -->
    <Style x:Key="OnGreen" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource RingLight}"/>
      <Setter Property="Foreground" Value="White"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="B" CornerRadius="12" Background="#0F766E" Padding="30,0" MinHeight="52" MinWidth="140">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" TextElement.Foreground="{TemplateBinding Foreground}" TextElement.FontWeight="SemiBold" TextElement.FontSize="17"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="#115E59"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="B" Property="Background" Value="#134E4A"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Opacity" Value="0.6"/><Setter Property="Cursor" Value="Arrow"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="OnGreenLine" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource RingLight}"/>
      <Setter Property="Foreground" Value="#101828"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="B" CornerRadius="10" Background="White" BorderBrush="#D0D5DD" BorderThickness="1" Padding="18,0" MinHeight="44">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" TextElement.Foreground="{TemplateBinding Foreground}" TextElement.FontWeight="Medium" TextElement.FontSize="14"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="#F9FAFB"/><Setter TargetName="B" Property="BorderBrush" Value="#C2C8D0"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="B" Property="Background" Value="#F2F4F7"/></Trigger>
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
      <Setter Property="BorderBrush" Value="#EAECF0"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="B" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" Padding="{TemplateBinding Padding}">
              <ContentPresenter/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="#F9FAFB"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="B" Property="Background" Value="#F7F8FA"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- Scam safety (QacLessonsPage.ps1). A whole lesson card that is a button: white, green edge on hover. -->
    <Style x:Key="RingCard">
      <Setter Property="Control.Template">
        <Setter.Value>
          <ControlTemplate><Border Margin="-4" CornerRadius="20" BorderThickness="2" BorderBrush="#0F766E"/></ControlTemplate>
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
            <Border x:Name="B" CornerRadius="16" Background="White" BorderBrush="#E4E7EC" BorderThickness="1" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Stretch" VerticalAlignment="Stretch"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="#0F766E"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="B" Property="Background" Value="#F9FAFB"/></Trigger>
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
      <Setter Property="BorderBrush" Value="#D0D5DD"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="B" CornerRadius="10" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1.5" Padding="18,12" MinHeight="48">
              <ContentPresenter HorizontalAlignment="Stretch" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="#0F766E"/></Trigger>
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
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="#E6F4F1"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- The sidebar's pages: a line icon (Tag: path data in a 24 x 24 box) and the name. -->
    <Style x:Key="Nav" TargetType="RadioButton">
      <Setter Property="Cursor" Value="Hand"/>
      <!-- Inside the item: the list scrolls, and would cut off a ring around it. -->
      <Setter Property="FocusVisualStyle" Value="{StaticResource RingRow}"/>
      <!-- Enter opens a page, as Space does. -->
      <Setter Property="KeyboardNavigation.AcceptsReturn" Value="True"/>
      <Setter Property="Margin" Value="0,0,0,4"/>
      <Setter Property="MinHeight" Value="44"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="B" CornerRadius="10" Background="Transparent" BorderBrush="Transparent" BorderThickness="1" Padding="13,0" MinHeight="{TemplateBinding MinHeight}">
              <Grid VerticalAlignment="Center">
                <Grid.ColumnDefinitions><ColumnDefinition Width="32"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                <Viewbox Width="20" Height="20" HorizontalAlignment="Left" VerticalAlignment="Center">
                  <Grid Width="24" Height="24">
                    <Path x:Name="G" Data="{Binding Tag, RelativeSource={RelativeSource TemplatedParent}}" Stroke="#667085" StrokeThickness="1.9" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round"/>
                  </Grid>
                </Viewbox>
                <TextBlock x:Name="T" Grid.Column="1" Text="{TemplateBinding Content}" FontSize="15" FontWeight="Medium" Foreground="#344054" VerticalAlignment="Center"/>
              </Grid>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="B" Property="Background" Value="#0D101828"/>
                <Setter TargetName="T" Property="Foreground" Value="#101828"/>
                <Setter TargetName="G" Property="Stroke" Value="#344054"/>
              </Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="B" Property="Background" Value="White"/>
                <Setter TargetName="B" Property="BorderBrush" Value="#E4E7EC"/>
                <Setter TargetName="G" Property="Stroke" Value="#0F766E"/>
                <Setter TargetName="T" Property="Foreground" Value="#101828"/>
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
                <Border x:Name="Track" CornerRadius="15" Background="#7D8796"/>
                <Ellipse x:Name="Knob" Width="24" Height="24" Fill="White" HorizontalAlignment="Left" Margin="3,0,0,0">
                  <Ellipse.Effect><DropShadowEffect BlurRadius="3" ShadowDepth="1" Direction="270" Opacity="0.25"/></Ellipse.Effect>
                </Ellipse>
              </Grid>
            </StackPanel>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Track" Property="Background" Value="#667085"/></Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="Track" Property="Background" Value="#0F766E"/>
                <Setter TargetName="Knob" Property="HorizontalAlignment" Value="Right"/>
                <Setter TargetName="Knob" Property="Margin" Value="0,0,3,0"/>
              </Trigger>
              <MultiTrigger>
                <MultiTrigger.Conditions><Condition Property="IsChecked" Value="True"/><Condition Property="IsMouseOver" Value="True"/></MultiTrigger.Conditions>
                <Setter TargetName="Track" Property="Background" Value="#115E59"/>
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
      <Setter Property="Foreground" Value="#101828"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ComboBox">
            <Grid>
              <ToggleButton Focusable="False" ClickMode="Press" IsChecked="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}">
                <ToggleButton.Template>
                  <ControlTemplate TargetType="ToggleButton">
                    <Border x:Name="B" Background="White" BorderBrush="#D0D5DD" BorderThickness="1" CornerRadius="8">
                      <Path HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,12,0" Data="M 0 0 L 5 5 L 10 0" Stroke="#475467" StrokeThickness="1.8" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round"/>
                    </Border>
                    <ControlTemplate.Triggers>
                      <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="#F7F8FA"/></Trigger>
                    </ControlTemplate.Triggers>
                  </ControlTemplate>
                </ToggleButton.Template>
              </ToggleButton>
              <ContentPresenter IsHitTestVisible="False" Margin="12,0,34,0" VerticalAlignment="Center" HorizontalAlignment="Left" Content="{TemplateBinding SelectionBoxItem}" ContentTemplate="{TemplateBinding SelectionBoxItemTemplate}"/>
              <Popup x:Name="PART_Popup" Placement="Bottom" IsOpen="{TemplateBinding IsDropDownOpen}" AllowsTransparency="True" Focusable="False" PopupAnimation="None">
                <Border Background="White" BorderBrush="#D0D5DD" BorderThickness="1" CornerRadius="8" Margin="0,4,0,0" MinWidth="{Binding ActualWidth, RelativeSource={RelativeSource TemplatedParent}}" MaxHeight="{TemplateBinding MaxDropDownHeight}">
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
              <Trigger Property="IsHighlighted" Value="True"><Setter TargetName="B" Property="Background" Value="#F7F8FA"/></Trigger>
              <Trigger Property="IsSelected" Value="True"><Setter TargetName="B" Property="Background" Value="#E6F4F1"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- The Passwords page's box (a hidden one and a shown one), drawn inside a rounded border. -->
    <Style x:Key="PwBox" TargetType="PasswordBox">
      <Setter Property="FontSize" Value="20"/>
      <Setter Property="Foreground" Value="#101828"/>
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
      <Setter Property="Foreground" Value="#101828"/>
      <Setter Property="VerticalContentAlignment" Value="Center"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="TextBox">
            <ScrollViewer x:Name="PART_ContentHost" Focusable="False" HorizontalScrollBarVisibility="Hidden" VerticalScrollBarVisibility="Hidden" VerticalAlignment="Center"/>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- A one-line text box (Settings > Who to ask for help): white, rounded, teal when typed in. -->
    <Style x:Key="Field" TargetType="TextBox">
      <Setter Property="FontSize" Value="15"/>
      <Setter Property="Foreground" Value="#101828"/>
      <Setter Property="MinHeight" Value="44"/>
      <Setter Property="VerticalContentAlignment" Value="Center"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="TextBox">
            <Border x:Name="B" Background="White" BorderBrush="#8A94A6" BorderThickness="1" CornerRadius="8" Padding="12,0">
              <ScrollViewer x:Name="PART_ContentHost" Focusable="False" HorizontalScrollBarVisibility="Hidden" VerticalScrollBarVisibility="Hidden" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="#667085"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="#0F766E"/><Setter TargetName="B" Property="BorderThickness" Value="2"/><Setter TargetName="B" Property="Padding" Value="11,0"/></Trigger>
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

  <Grid x:Name="Root" Background="#F7F8FA">
    <Grid.ColumnDefinitions>
      <ColumnDefinition Width="248"/>
      <ColumnDefinition Width="*"/>
    </Grid.ColumnDefinitions>

    <!-- The sidebar: light grey, with a thin edge on its right. -->
    <Border x:Name="Sidebar" Background="#F0F2F5" BorderBrush="#E4E7EC" BorderThickness="0,0,1,0" ClipToBounds="True">
      <Grid>
        <Grid x:Name="SidebarGrid" Margin="16,24,16,22">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
          <Grid x:Name="BrandRow" Margin="6,0,6,0">
            <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <!-- The app icon itself (qac.ico), so the logo here is the same picture as everywhere else. -->
            <Image x:Name="BrandLogo" Width="54" Height="54" VerticalAlignment="Center" RenderOptions.BitmapScalingMode="HighQuality"/>
            <StackPanel x:Name="BrandText" Grid.Column="1" Margin="12,0,0,0" VerticalAlignment="Center">
              <Viewbox StretchDirection="DownOnly" HorizontalAlignment="Left"><TextBlock Text="Guard &amp; Guide" FontSize="19" FontWeight="SemiBold" Foreground="#101828"/></Viewbox>
              <TextBlock Text="by ColinG" FontSize="13" FontWeight="SemiBold" Foreground="#0F766E" Margin="0,1,0,0"/>
            </StackPanel>
            <TextBlock x:Name="BrandTag" Grid.Row="1" Grid.ColumnSpan="2" Text="Helps keep this PC up to date and teaches you to stay safe online" FontSize="12.5" Foreground="#667085" TextWrapping="Wrap" Margin="0,12,0,0"/>
          </Grid>
          <!-- In a short window the list scrolls, so the card and the version line below always show. -->
          <ScrollViewer x:Name="NavScroll" Grid.Row="1" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Focusable="False">
          <StackPanel x:Name="NavList" Margin="0,46,0,0">
            <RadioButton x:Name="NavHome" Style="{StaticResource Nav}" GroupName="nav" Content="Home" IsChecked="True" Tag="M3 10.5 L12 3 L21 10.5 M5 9.5 V21 H19 V9.5 M10 21 V15 H14 V21"/>
            <RadioButton x:Name="NavOverview" Style="{StaticResource Nav}" GroupName="nav" Content="Last report" Tag="M7 3 H17 A2 2 0 0 1 19 5 V19 A2 2 0 0 1 17 21 H7 A2 2 0 0 1 5 19 V5 A2 2 0 0 1 7 3 Z M9 8 H15 M9 12 H15 M9 16 H13"/>
            <RadioButton x:Name="NavUpdates" Style="{StaticResource Nav}" GroupName="nav" Content="Updates" Tag="M20 11 A8 8 0 0 0 5.1 7.5 M4 4 V8 H8 M4 13 A8 8 0 0 0 18.9 16.5 M20 20 V16 H16"/>
            <RadioButton x:Name="NavHistory" Style="{StaticResource Nav}" GroupName="nav" Content="History" Tag="M3 12 A9 9 0 1 0 21 12 A9 9 0 1 0 3 12 Z M12 7 V12 L15 14"/>
            <RadioButton x:Name="NavSettings" Style="{StaticResource Nav}" GroupName="nav" Content="Settings" Tag="M4 6 H13 M17 6 H20 M4 12 H7 M11 12 H20 M4 18 H15 M19 18 H20 M13 6 A2 2 0 1 0 17 6 A2 2 0 1 0 13 6 Z M7 12 A2 2 0 1 0 11 12 A2 2 0 1 0 7 12 Z M15 18 A2 2 0 1 0 19 18 A2 2 0 1 0 15 18 Z"/>
            <!-- A small section label, not a page: it takes no click and no Tab. -->
            <TextBlock x:Name="NavTraining" Text="TRAINING" FontSize="12" FontWeight="SemiBold" Foreground="#667085" Margin="14,22,0,6" Focusable="False" IsHitTestVisible="False"/>
            <RadioButton x:Name="NavLessons" Style="{StaticResource Nav}" GroupName="nav" Content="Scam safety" Tag="M12 3 L20 6 V12 C20 16.5 16.6 20.2 12 21 C7.4 20.2 4 16.5 4 12 V6 Z M8.5 12 L11 14.5 L15.5 10"/>
            <RadioButton x:Name="NavPasswords" Style="{StaticResource Nav}" GroupName="nav" Content="Password strength" Tag="M7 11 H17 A2 2 0 0 1 19 13 V19 A2 2 0 0 1 17 21 H7 A2 2 0 0 1 5 19 V13 A2 2 0 0 1 7 11 Z M8 11 V8 A4 4 0 0 1 16 8 V11"/>
            <RadioButton x:Name="NavAi" Style="{StaticResource Nav}" GroupName="nav" Content="Learn about AI" Tag="M9 18 H15 M10 21 H14 M12 3 A6 6 0 0 0 8 13.5 C8.6 14.1 9 14.9 9 16 H15 C15 14.9 15.4 14.1 16 13.5 A6 6 0 0 0 12 3 Z"/>
          </StackPanel>
          </ScrollViewer>
          <!-- "Need a hand?": who to ask, when someone was added in Settings (plain text, never a link). -->
          <Border x:Name="ContactCard" Grid.Row="2" Background="White" BorderBrush="#E4E7EC" BorderThickness="1" CornerRadius="14" Padding="16,14" Visibility="Collapsed" Margin="0,0,0,16">
            <StackPanel>
              <TextBlock Text="NEED A HAND?" FontSize="12" FontWeight="SemiBold" Foreground="#667085"/>
              <TextBlock x:Name="ContactName" FontSize="15" FontWeight="SemiBold" Foreground="#101828" Margin="0,6,0,0" TextWrapping="Wrap"/>
              <TextBlock x:Name="ContactEmail" FontSize="14" Foreground="#475467" Margin="0,2,0,0" TextWrapping="Wrap"/>
            </StackPanel>
          </Border>
          <!-- In a narrow window (the sidebar a rail of icons): "Need a hand?" as a small sign, its words in a tooltip.
               (A Label: a screen reader finds it by those words. It finds no Border, and leaves out a template's "?".) -->
          <Label x:Name="ContactMini" Grid.Row="2" Width="44" Height="44" HorizontalAlignment="Center" Margin="0,0,0,12" Visibility="Collapsed" Focusable="True" IsTabStop="True" FocusVisualStyle="{StaticResource RingLight}">
            <Label.Template>
              <ControlTemplate TargetType="Label">
                <Border Background="White" BorderBrush="#E4E7EC" BorderThickness="1" CornerRadius="12">
                  <TextBlock Text="?" FontFamily="{StaticResource Sign}" FontWeight="Bold" FontSize="20" Foreground="#0F766E" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                </Border>
              </ControlTemplate>
            </Label.Template>
          </Label>
          <StackPanel Grid.Row="3">
            <TextBlock x:Name="RailStudio" Text="Craft and Logic Studio" FontSize="12" Foreground="#667085" Margin="6,0,6,2"/>
            <TextBlock x:Name="RailVersion" FontSize="12" Foreground="#667085" Margin="6,0,6,0"/>
          </StackPanel>
        </Grid>
      </Grid>
    </Border>

    <!-- The pages, one at a time. Each takes the keyboard as a whole too, so the arrow keys scroll it (Set-QacFocus). -->
    <Grid x:Name="PageArea" Grid.Column="1" Background="#F7F8FA">
      <Grid.RowDefinitions><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
      <Grid.Resources><Style TargetType="ScrollViewer"><Setter Property="FocusVisualStyle" Value="{StaticResource RingRow}"/></Style></Grid.Resources>
      <!-- Home, Last report (the overview), History and Done: native pages, drawn into ReportPanel. -->
      <ScrollViewer x:Name="ReportScroll" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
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
              <TextBlock x:Name="ChkSub" Style="{StaticResource Body}" FontSize="16" Foreground="#344054" Margin="0,8,0,0"/>
            </StackPanel>
          </Grid>
          <Border x:Name="BarPanel" Style="{StaticResource Card}" Padding="28,24" Margin="0,24,0,0">
            <StackPanel>
              <TextBlock x:Name="OverallText" FontSize="15" Foreground="#475467"/>
              <Grid x:Name="OverallBox" Height="12" Margin="0,14,0,0">
                <Border CornerRadius="6" Background="#EAECF0"/>
                <Border x:Name="OverallFill" CornerRadius="6" Background="#0F766E" HorizontalAlignment="Left" Width="0"/>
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
      <Border x:Name="UpdatesBorder" Visibility="Collapsed" Background="#F7F8FA">
        <DockPanel LastChildFill="True">
          <Border x:Name="UpdatesLock" DockPanel.Dock="Top" Visibility="Collapsed" Background="#FEF0C7" BorderBrush="#FEDF89" BorderThickness="0,0,0,1" Padding="24,12">
            <TextBlock Text="Your computer is being checked. Updates can start when the check has finished." FontSize="15" Foreground="#93370D" TextWrapping="Wrap"/>
          </Border>
          <UserControl x:Name="UpdatesHost" Focusable="True" FocusVisualStyle="{StaticResource RingRow}"/>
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
              <!-- (Goes on to a second line in a narrow window.) -->
              <WrapPanel x:Name="DayRow" Margin="0,8,0,0">
                <TextBlock Text="Remind me" VerticalAlignment="Center" FontSize="15" Margin="0,8,10,0"/>
                <ComboBox x:Name="EveryBox" Style="{StaticResource Pick}" Width="150" Margin="0,8,10,0" AutomationProperties.Name="How often"/>
                <TextBlock x:Name="DayOnText" Text="on day" VerticalAlignment="Center" FontSize="15" Margin="0,8,10,0"/>
                <ComboBox x:Name="DayBox" Style="{StaticResource Pick}" Width="80" Margin="0,8,10,0" AutomationProperties.Name="Day of the month"/>
                <ComboBox x:Name="WeekdayBox" Style="{StaticResource Pick}" Width="150" Margin="0,8,10,0" AutomationProperties.Name="Day of the week" Visibility="Collapsed"/>
                <TextBlock Text="at 10:00 AM" VerticalAlignment="Center" FontSize="15" Margin="0,8,0,0"/>
              </WrapPanel>
              <TextBlock x:Name="ReminderNote" Margin="0,12,0,0" Foreground="#067647" TextWrapping="Wrap" Visibility="Collapsed"/>
            </StackPanel>
          </Border>

          <Border Style="{StaticResource Card}" Padding="28,24" Margin="0,20,0,0">
            <StackPanel>
              <Grid>
                <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                <StackPanel Margin="0,0,24,0">
                  <TextBlock Text="Save a report" Style="{StaticResource H2}"/>
                  <TextBlock Text="Save your latest check as a PDF you can keep, print or share. The app never sends anything." Style="{StaticResource Body}" Margin="0,4,0,0"/>
                </StackPanel>
                <Button x:Name="BtnSave" Grid.Column="1" Style="{StaticResource Secondary}" Content="Save report (PDF)" VerticalAlignment="Center"/>
              </Grid>
              <TextBlock x:Name="SaveNote" Margin="0,12,0,0" Foreground="#067647" TextWrapping="Wrap" Visibility="Collapsed"/>
            </StackPanel>
          </Border>

          <!-- Who to ask for help: the sidebar's "Need a hand?" card, set here (docs\DESIGN.md). -->
          <Border Style="{StaticResource Card}" Padding="28,24" Margin="0,20,0,0">
            <StackPanel>
              <TextBlock Text="Who to ask for help" Style="{StaticResource H2}"/>
              <TextBlock Text="Add someone you trust to help with this computer. Their name and email address then show at the bottom of the sidebar." Style="{StaticResource Body}" Margin="0,4,0,0"/>
              <Grid Margin="0,18,0,0">
                <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="20"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                <StackPanel>
                  <TextBlock x:Name="ContactNameLabel" Text="Name" FontSize="14" FontWeight="SemiBold" Foreground="#344054" Margin="0,0,0,6"/>
                  <TextBox x:Name="ContactNameBox" Style="{StaticResource Field}" MaxLength="60" AcceptsReturn="False" AcceptsTab="False" AutomationProperties.LabeledBy="{Binding ElementName=ContactNameLabel}"/>
                </StackPanel>
                <StackPanel Grid.Column="2">
                  <TextBlock x:Name="ContactEmailLabel" Text="Email address" FontSize="14" FontWeight="SemiBold" Foreground="#344054" Margin="0,0,0,6"/>
                  <TextBox x:Name="ContactEmailBox" Style="{StaticResource Field}" MaxLength="300" AcceptsReturn="False" AcceptsTab="False" AutomationProperties.LabeledBy="{Binding ElementName=ContactEmailLabel}"/>
                </StackPanel>
              </Grid>
              <StackPanel Orientation="Horizontal" Margin="0,18,0,0">
                <Button x:Name="BtnContactSave" Style="{StaticResource Primary}" Content="Save" AutomationProperties.AutomationId="ContactSave"/>
                <Button x:Name="BtnContactRemove" Style="{StaticResource Secondary}" Content="Remove" Margin="12,0,0,0" Visibility="Collapsed" AutomationProperties.AutomationId="ContactRemove"/>
              </StackPanel>
              <TextBlock x:Name="ContactNote" Margin="0,12,0,0" Foreground="#067647" TextWrapping="Wrap" Visibility="Collapsed"/>
              <TextBlock Text="Kept only on this computer, where everyone who uses it can see it. It is never added to the installer or to a saved report." FontSize="13" Foreground="#667085" TextWrapping="Wrap" Margin="0,12,0,0"/>
            </StackPanel>
          </Border>

          <Border Style="{StaticResource Card}" Padding="28,24" Margin="0,20,0,0">
            <StackPanel>
              <TextBlock Text="Privacy" Style="{StaticResource H2}"/>
              <Grid Margin="0,10,0,0">
                <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                <Viewbox Width="20" Height="20" VerticalAlignment="Top" Margin="0,1,12,0">
                  <Grid Width="24" Height="24">
                    <Path Data="M7 11 H17 A2 2 0 0 1 19 13 V19 A2 2 0 0 1 17 21 H7 A2 2 0 0 1 5 19 V13 A2 2 0 0 1 7 11 Z M8 11 V8 A4 4 0 0 1 16 8 V11" Stroke="#0F766E" StrokeThickness="2" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round"/>
                  </Grid>
                </Viewbox>
                <StackPanel Grid.Column="1">
                  <TextBlock Text="Your checks stay on this computer and are never sent anywhere, not even to the makers of this app." Style="{StaticResource Body}" Foreground="#344054"/>
                  <TextBlock Text="What a check notes: this computer's name, model and serial number; its Windows version, drives, battery and security settings; its accounts and when they were last used; its programs; its Wi-Fi and network settings; its shared folders and backup; and, from its web browsers, only their add-ons, search engine and the websites allowed to send notifications." Style="{StaticResource Body}" Foreground="#344054" Margin="0,10,0,0"/>
                  <TextBlock Text="It never reads your documents, photos, email, saved passwords, browsing history or cookies. It uses the internet only to look for the updates and to get the ones you choose, from Microsoft and the makers of your programs and PC." Style="{StaticResource Body}" Foreground="#344054" Margin="0,10,0,0"/>
                </StackPanel>
              </Grid>
              <TextBlock x:Name="AboutFolder" FontSize="13" Foreground="#667085" TextWrapping="Wrap" Margin="0,10,0,0"/>
            </StackPanel>
          </Border>

          <Border Style="{StaticResource Card}" Padding="28,24" Margin="0,20,0,0">
            <StackPanel>
              <TextBlock Text="Uninstall" Style="{StaticResource H2}"/>
              <TextBlock Text="To remove this app and its reminder, open Windows Settings, then Apps, then Installed apps (on Windows 10: Apps &amp; features). Find Guard &amp; Guide in the list and choose Uninstall. You can choose to keep your past checks." Style="{StaticResource Body}" Margin="0,4,0,0"/>
            </StackPanel>
          </Border>

          <Grid x:Name="AboutLine" Margin="4,20,4,0">
            <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
            <TextBlock x:Name="AboutName" FontSize="13" Foreground="#667085"/>
            <StackPanel Grid.Column="1" Orientation="Horizontal">
              <TextBlock Text="Made to help keep your computer safe and up to date" FontSize="13" Foreground="#667085" VerticalAlignment="Center"/>
              <!-- About: small and out of the way, at the end of the line. -->
              <Button x:Name="BtnAbout" Style="{StaticResource Plain}" Content="About" FontSize="13" FontWeight="SemiBold" Foreground="#0F766E" Padding="8,2" Margin="10,0,0,0" VerticalAlignment="Center" AutomationProperties.AutomationId="About"/>
            </StackPanel>
          </Grid>
        </StackPanel>
      </ScrollViewer>

      <!-- Under the page: a check that ended while another page was open says so (Show-QacCheckNote). -->
      <Border x:Name="CheckNote" Grid.Row="1" Visibility="Collapsed" Background="White" BorderBrush="#E4E7EC" BorderThickness="0,1,0,0" Padding="40,12">
        <DockPanel MaxWidth="1000">
          <Button x:Name="BtnCheckNote" DockPanel.Dock="Right" Style="{StaticResource Secondary}" Margin="16,0,0,0"/>
          <TextBlock x:Name="CheckNoteText" FontSize="16" FontWeight="SemiBold" TextWrapping="Wrap" VerticalAlignment="Center"/>
        </DockPanel>
      </Border>
    </Grid>

    <!-- Settings > About: the app's name, its version and release date, and what it does. Nothing
         personal (no email, phone or web address). Close or Esc closes it. Under the questions
         (Overlay), so a question asked while it is open shows on top. In a window too short for the
         words, they scroll (with the arrow and page keys too) and the button stays. -->
    <Grid x:Name="AboutOverlay" Grid.ColumnSpan="2" Background="#66101828" Visibility="Collapsed" KeyboardNavigation.TabNavigation="Cycle" KeyboardNavigation.DirectionalNavigation="Contained">
      <Grid.InputBindings>
        <KeyBinding Key="Down" Command="ScrollBar.LineDownCommand" CommandTarget="{Binding ElementName=AboutScroll}"/>
        <KeyBinding Key="Up" Command="ScrollBar.LineUpCommand" CommandTarget="{Binding ElementName=AboutScroll}"/>
        <KeyBinding Key="PageDown" Command="ScrollBar.PageDownCommand" CommandTarget="{Binding ElementName=AboutScroll}"/>
        <KeyBinding Key="PageUp" Command="ScrollBar.PageUpCommand" CommandTarget="{Binding ElementName=AboutScroll}"/>
      </Grid.InputBindings>
      <Border Background="White" CornerRadius="16" Width="440" Margin="0,16" VerticalAlignment="Center" HorizontalAlignment="Center" Padding="28,26">
        <Border.Effect><DropShadowEffect BlurRadius="34" ShadowDepth="8" Direction="270" Opacity="0.22"/></Border.Effect>
        <Grid>
          <Grid.RowDefinitions><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
          <!-- (A scroll bar, in a short window, stands beside the words.) -->
          <ScrollViewer x:Name="AboutScroll" Margin="0,0,-14,0" Padding="0,0,14,0" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Focusable="False">
            <StackPanel>
              <Image x:Name="AboutLogo" Width="56" Height="56" HorizontalAlignment="Left" RenderOptions.BitmapScalingMode="HighQuality"/>
              <TextBlock x:Name="AboutTitle" Text="Guard &amp; Guide for Windows" Style="{StaticResource H2}" FontSize="22" Margin="0,16,0,0"/>
              <TextBlock x:Name="AboutVersion" FontSize="14" Foreground="#667085" Margin="0,4,0,0"/>
              <TextBlock Text="Checks this computer, helps keep it up to date, and teaches how to stay safe online." Style="{StaticResource Body}" Foreground="#344054" Margin="0,16,0,0"/>
              <TextBlock Text="Your checks stay on this computer. They are never sent anywhere." Style="{StaticResource Body}" Foreground="#344054" Margin="0,8,0,0"/>
              <TextBlock Text="It has no ads and nothing to buy. No one from Guard &amp; Guide will ever call you." Style="{StaticResource Body}" Foreground="#344054" Margin="0,8,0,0"/>
              <TextBlock Text="It works with the protection this computer already has. It is not an antivirus, and it is not made by Microsoft." Style="{StaticResource Body}" Foreground="#344054" Margin="0,8,0,0"/>
              <TextBlock Text="Free to use and share, under the MIT License." Style="{StaticResource Body}" Foreground="#667085" Margin="0,8,0,0"/>
              <TextBlock x:Name="AboutMaker" Text="Made by ColinG" Style="{StaticResource Body}" FontWeight="SemiBold" Foreground="#344054" HorizontalAlignment="Center" TextAlignment="Center" Margin="0,20,0,0"/>
              <TextBlock x:Name="AboutCredit" Text="Craft and Logic Studio" Style="{StaticResource Body}" Foreground="#667085" HorizontalAlignment="Center" TextAlignment="Center" Margin="0,2,0,0"/>
            </StackPanel>
          </ScrollViewer>
          <Button x:Name="BtnAboutClose" Grid.Row="1" Style="{StaticResource Primary}" Content="Close" HorizontalAlignment="Right" Margin="0,24,0,0" AutomationProperties.AutomationId="AboutClose"/>
        </Grid>
      </Border>
    </Grid>

    <!-- A question or notice (Show-QacDialog). While it is open, Tab stays inside it, Esc is its "No"
         (or its only button), and the arrow and page keys scroll its words. -->
    <Grid x:Name="Overlay" Grid.ColumnSpan="2" Background="#66101828" Visibility="Collapsed" KeyboardNavigation.TabNavigation="Cycle" KeyboardNavigation.DirectionalNavigation="Contained">
      <Grid.InputBindings>
        <KeyBinding Key="Down" Command="ScrollBar.LineDownCommand" CommandTarget="{Binding ElementName=DlgScroll}"/>
        <KeyBinding Key="Up" Command="ScrollBar.LineUpCommand" CommandTarget="{Binding ElementName=DlgScroll}"/>
        <KeyBinding Key="PageDown" Command="ScrollBar.PageDownCommand" CommandTarget="{Binding ElementName=DlgScroll}"/>
        <KeyBinding Key="PageUp" Command="ScrollBar.PageUpCommand" CommandTarget="{Binding ElementName=DlgScroll}"/>
      </Grid.InputBindings>
      <Border Background="White" CornerRadius="16" Width="520" Margin="0,16" VerticalAlignment="Center" HorizontalAlignment="Center" Padding="28,26">
        <Border.Effect><DropShadowEffect BlurRadius="34" ShadowDepth="8" Direction="270" Opacity="0.22"/></Border.Effect>
        <Grid>
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
          <TextBlock x:Name="DlgTitle" Style="{StaticResource H2}" FontSize="22"/>
          <ScrollViewer x:Name="DlgScroll" Grid.Row="1" Margin="0,10,-14,0" Padding="0,0,14,0" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Focusable="False">
            <StackPanel>
              <TextBlock x:Name="DlgText" Style="{StaticResource Body}" Foreground="#344054"/>
              <!-- What a button of the report is about to do, or is doing (QacFix.ps1). -->
              <StackPanel x:Name="DlgItems" Visibility="Collapsed"/>
              <UniformGrid x:Name="GradeScale" Columns="5" Rows="1" Margin="-3,18,-3,0" Visibility="Collapsed"/>
            </StackPanel>
          </ScrollViewer>
          <StackPanel Grid.Row="2" Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,24,0,0">
            <Button x:Name="DlgNo" Style="{StaticResource Secondary}" Content="Go back" Margin="0,0,12,0"/>
            <Button x:Name="DlgYes" Style="{StaticResource Primary}" Content="OK"/>
          </StackPanel>
        </Grid>
      </Border>
    </Grid>
  </Grid>
</Window>
'@
