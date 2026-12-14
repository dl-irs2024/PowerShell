<#
.SYNOPSIS
    PieMenu Workbench: preset pie menus with a Builder and a Wizard next to them, live preview, and
    generated, commented XAML plus PowerShell 5.1 or 7.x for pasting into the next app.

.DESCRIPTION
    Tabs
      Presets & Builder  pick a preset, try it (right-click the preview), change any setting or item.
      Wizard             the same settings and items, step by step in a logical order.
      Settings           global mouse, keyboard and look defaults (UserData\Settings.json).
      Versions           loaded module versions, side-by-side versions on disk, pins and docs.
    The strip on top picks the target engine, Module or Standalone output and the comment style,
    and copies, saves or runs the generated script. The XAML and PowerShell panes at the bottom
    color the code and number its lines; copying never includes the numbers. - % + zoom them.

.PARAMETER SelfTest
    Exercises every tab, wizard step and preset, generates and checks code for every preset, engine
    and output mode, runs a sample of the generated scripts, and exits with 0 (pass) or 1.

.PARAMETER Snapshots
    Folder to write PNG pictures of every preset in every theme to (then exits unless -SelfTest).

.PARAMETER UserData
    Folder for Settings.json and saved presets (default: UserData next to this script).

.EXAMPLE
    powershell -NoProfile -File .\PieMenu.Workbench.ps1
.EXAMPLE
    pwsh -NoProfile -File .\PieMenu.Workbench.ps1 -SelfTest
#>
[CmdletBinding()]
param([switch]$SelfTest, [string]$Snapshots = '', [string]$UserData = '')

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
if ([System.Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') {
    & (Get-Process -Id $PID).Path -NoProfile -STA -File $PSCommandPath @PSBoundParameters
    exit $LASTEXITCODE
}
$Script:Root = $PSScriptRoot
& (Join-Path $Script:Root 'Import-PieMenuModules.ps1')
if (-not $UserData) { $UserData = Join-Path $Script:Root 'UserData' }
$Script:Paths = @{
    UserData = $UserData
    Settings = Join-Path $UserData 'Settings.json'
    Presets  = Join-Path $UserData 'Presets'
    Output   = Join-Path $UserData 'Generated'
    Modules  = Join-Path $Script:Root 'Modules'
}

# ---- Snapshots only --------------------------------------------------------------------------------

if ($Snapshots) {
    [void](New-Item -ItemType Directory -Path $Snapshots -Force)
    $n = 0
    foreach ($p in (Get-PieMenuPreset)) {
        foreach ($t in (Get-PieMenuBundle -Kind Themes)) {
            $m = New-PieMenu -Items $p.Items -Settings @($p.Settings, @{ Theme = $t })
            [void](Save-PieMenuSnapshot -Menu $m -Path (Join-Path $Snapshots ('{0}-{1}.png' -f $p.Name, $t)) -Background '#E8EFF5')
            $n++
        }
    }
    Write-Host "SNAPSHOTS $n written to $Snapshots"
    if (-not $SelfTest) { exit 0 }
}

# ---- Window ----------------------------------------------------------------------------------------

$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="PieMenu Workbench" Width="1280" Height="900" MinWidth="900" MinHeight="600"
        Background="#F7F7F5" FontFamily="Segoe UI" FontSize="12" WindowStartupLocation="CenterScreen">
    <Window.Resources>
        <Style x:Key="PastelButton" TargetType="Button">
            <Setter Property="Background" Value="#D5D0EA"/>
            <Setter Property="Foreground" Value="#1E1E1E"/>
            <Setter Property="BorderBrush" Value="#B8B2D6"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="10,0"/>
            <Setter Property="Height" Value="24"/>
            <Setter Property="MinWidth" Value="60"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Grid x:Name="Root" RenderTransformOrigin="0.5,0.5">
                            <Grid.RenderTransform><ScaleTransform ScaleX="1" ScaleY="1"/></Grid.RenderTransform>
                            <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                                    BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="5"/>
                            <Border x:Name="Hover" Background="White" Opacity="0" CornerRadius="5" IsHitTestVisible="False"/>
                            <ContentPresenter Margin="{TemplateBinding Padding}" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Grid>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Trigger.EnterActions><BeginStoryboard><Storyboard>
                                    <DoubleAnimation Storyboard.TargetName="Hover" Storyboard.TargetProperty="Opacity" To="0.45" Duration="0:0:0.15"/>
                                </Storyboard></BeginStoryboard></Trigger.EnterActions>
                                <Trigger.ExitActions><BeginStoryboard><Storyboard>
                                    <DoubleAnimation Storyboard.TargetName="Hover" Storyboard.TargetProperty="Opacity" To="0" Duration="0:0:0.2"/>
                                </Storyboard></BeginStoryboard></Trigger.ExitActions>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Trigger.EnterActions><BeginStoryboard><Storyboard>
                                    <DoubleAnimation Storyboard.TargetName="Root" Storyboard.TargetProperty="(UIElement.RenderTransform).(ScaleTransform.ScaleX)" To="0.95" Duration="0:0:0.06"/>
                                    <DoubleAnimation Storyboard.TargetName="Root" Storyboard.TargetProperty="(UIElement.RenderTransform).(ScaleTransform.ScaleY)" To="0.95" Duration="0:0:0.06"/>
                                </Storyboard></BeginStoryboard></Trigger.EnterActions>
                                <Trigger.ExitActions><BeginStoryboard><Storyboard>
                                    <DoubleAnimation Storyboard.TargetName="Root" Storyboard.TargetProperty="(UIElement.RenderTransform).(ScaleTransform.ScaleX)" To="1" Duration="0:0:0.12"/>
                                    <DoubleAnimation Storyboard.TargetName="Root" Storyboard.TargetProperty="(UIElement.RenderTransform).(ScaleTransform.ScaleY)" To="1" Duration="0:0:0.12"/>
                                </Storyboard></BeginStoryboard></Trigger.ExitActions>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.5"/></Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style TargetType="Expander">
            <Setter Property="Margin" Value="0,0,0,6"/>
            <Setter Property="Padding" Value="6,4"/>
            <Setter Property="Background" Value="#FBFAF5"/>
            <Setter Property="BorderBrush" Value="#DCDCD6"/>
            <Setter Property="BorderThickness" Value="1"/>
        </Style>
    </Window.Resources>
    <Grid>
        <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="5"/>
            <RowDefinition Height="240"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>

        <Border Grid.Row="0" Background="#D5D0EA" Padding="12,8">
            <StackPanel>
                <TextBlock Text="PieMenu Workbench" FontSize="20" FontWeight="SemiBold" Foreground="#1E1E1E"/>
                <TextBlock x:Name="EngineText" Foreground="#444444" Margin="0,2,0,0"/>
            </StackPanel>
        </Border>

        <Border Grid.Row="1" Background="#ECEAE2" Padding="10,6" BorderBrush="#CFCFC8" BorderThickness="0,0,0,1">
            <WrapPanel>
                <TextBlock Text="Engine" VerticalAlignment="Center" Margin="0,0,6,0"/>
                <ComboBox x:Name="EngineBox" Width="64" VerticalAlignment="Center" ToolTip="PowerShell version the generated script targets"/>
                <TextBlock Text="Output" VerticalAlignment="Center" Margin="14,0,6,0"/>
                <ComboBox x:Name="ModeBox" Width="96" VerticalAlignment="Center" ToolTip="Module: import the pinned PieMenu modules. Standalone: embed them in the script."/>
                <TextBlock Text="Comments" VerticalAlignment="Center" Margin="14,0,6,0"/>
                <ComboBox x:Name="CommentsBox" Width="84" VerticalAlignment="Center" ToolTip="All: every setting with a comment. Changed: only what differs from the defaults."/>
                <TextBlock Text="Render as" VerticalAlignment="Center" Margin="14,0,6,0"/>
                <ComboBox x:Name="RenderBox" Width="104" VerticalAlignment="Center" ToolTip="Show the preview as a pie or as a standard context menu (same results)"/>
                <Button x:Name="CopyXamlBtn" Content="Copy XAML" Style="{StaticResource PastelButton}" Margin="16,0,0,0" ToolTip="Copy the XAML (window and PieMenu resources)"/>
                <Button x:Name="CopyPsBtn" Content="Copy PS" Style="{StaticResource PastelButton}" Margin="6,0,0,0" ToolTip="Copy the PowerShell part (modules, items, settings, handlers)"/>
                <Button x:Name="CopyScriptBtn" Content="Copy .ps1" Style="{StaticResource PastelButton}" Margin="6,0,0,0" ToolTip="Copy one runnable .ps1 holding the XAML and the PowerShell"/>
                <Button x:Name="SaveBtn" Content="Save .ps1" Style="{StaticResource PastelButton}" Margin="6,0,0,0" ToolTip="Save the runnable script to a file"/>
                <Button x:Name="RunBtn" Content="Run" Style="{StaticResource PastelButton}" Margin="6,0,0,0" ToolTip="Run the generated script in the chosen engine"/>
            </WrapPanel>
        </Border>

        <TabControl x:Name="MainTabs" Grid.Row="2" Margin="10">
            <TabItem x:Name="BuilderTab" Header="Presets &amp; Builder" ToolTip="Pick a preset, try it, and change any setting or item">
                <Grid Margin="6">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="230" MinWidth="160"/>
                        <ColumnDefinition Width="5"/>
                        <ColumnDefinition Width="*" MinWidth="260"/>
                        <ColumnDefinition Width="5"/>
                        <ColumnDefinition Width="400" MinWidth="280"/>
                    </Grid.ColumnDefinitions>
                    <DockPanel Grid.Column="0">
                        <TextBlock DockPanel.Dock="Top" Text="Presets" FontWeight="SemiBold" Margin="0,0,0,4"/>
                        <StackPanel DockPanel.Dock="Bottom" Orientation="Horizontal" Margin="0,6,0,0">
                            <Button x:Name="SavePresetBtn" Content="Save as preset" Style="{StaticResource PastelButton}" ToolTip="Save the current items and settings as a user preset (named by the Name setting)"/>
                            <Button x:Name="DeletePresetBtn" Content="Delete" Style="{StaticResource PastelButton}" Margin="6,0,0,0" ToolTip="Delete the selected user preset"/>
                        </StackPanel>
                        <ListBox x:Name="PresetList" ToolTip="Built-in presets, then your saved presets"/>
                    </DockPanel>
                    <GridSplitter Grid.Column="1" Width="5" HorizontalAlignment="Stretch" Background="#DCDCD6"/>
                    <DockPanel Grid.Column="2" Margin="6,0">
                        <TextBlock x:Name="PresetInfo" DockPanel.Dock="Top" TextWrapping="Wrap" Margin="0,0,0,6" Foreground="#444444"/>
                        <Border DockPanel.Dock="Bottom" Background="#ECEAE2" Padding="6,4" Margin="0,6,0,0">
                            <TextBlock x:Name="ResultText" Text="Right-click the preview to try the menu. The last result shows here." TextWrapping="Wrap" FontFamily="Consolas"/>
                        </Border>
                        <Border x:Name="PreviewArea" Background="#111F2E" CornerRadius="6" ToolTip="Right-click to open the menu; right-drag moves it, Ctrl+Wheel resizes it, middle-click pins it">
                            <Viewbox x:Name="SnapshotBox" Margin="20" StretchDirection="DownOnly" IsHitTestVisible="False" Opacity="0.5"/>
                        </Border>
                    </DockPanel>
                    <GridSplitter Grid.Column="3" Width="5" HorizontalAlignment="Stretch" Background="#DCDCD6"/>
                    <DockPanel Grid.Column="4">
                        <TextBlock DockPanel.Dock="Top" Text="Builder" FontWeight="SemiBold" Margin="0,0,0,4"/>
                        <ScrollViewer VerticalScrollBarVisibility="Auto">
                            <StackPanel x:Name="BuilderPanel"/>
                        </ScrollViewer>
                    </DockPanel>
                </Grid>
            </TabItem>
            <TabItem x:Name="WizardTab" Header="Wizard" ToolTip="All settings and items in a logical order, one step at a time">
                <Grid Margin="6">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="200"/>
                        <ColumnDefinition Width="*"/>
                    </Grid.ColumnDefinitions>
                    <ListBox x:Name="StepList" Grid.Column="0" Margin="0,0,8,0" ToolTip="Wizard steps"/>
                    <DockPanel Grid.Column="1">
                        <StackPanel DockPanel.Dock="Bottom" Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,8,0,0">
                            <Button x:Name="BackBtn" Content="Back" Style="{StaticResource PastelButton}"/>
                            <Button x:Name="NextBtn" Content="Next" Style="{StaticResource PastelButton}" Margin="6,0,0,0"/>
                            <Button x:Name="FinishBtn" Content="Finish" Style="{StaticResource PastelButton}" Margin="6,0,0,0" ToolTip="Show the result in Presets &amp; Builder; the code is in the panes below"/>
                        </StackPanel>
                        <TextBlock x:Name="StepTitle" DockPanel.Dock="Top" FontSize="16" FontWeight="SemiBold"/>
                        <TextBlock x:Name="StepTip" DockPanel.Dock="Top" Foreground="#555555" Margin="0,2,0,8" TextWrapping="Wrap"/>
                        <ScrollViewer VerticalScrollBarVisibility="Auto">
                            <Border x:Name="StepHost"/>
                        </ScrollViewer>
                    </DockPanel>
                </Grid>
            </TabItem>
            <TabItem x:Name="SettingsTab" Header="Settings" ToolTip="Global defaults: mouse, keyboard and look">
                <DockPanel Margin="6">
                    <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="0,0,0,8">
                        <Button x:Name="SaveSettingsBtn" Content="Save" Style="{StaticResource PastelButton}" ToolTip="Save the global settings to UserData\Settings.json"/>
                        <Button x:Name="LoadSettingsBtn" Content="Load" Style="{StaticResource PastelButton}" Margin="6,0,0,0" ToolTip="Reload UserData\Settings.json"/>
                        <Button x:Name="ResetSettingsBtn" Content="Reset" Style="{StaticResource PastelButton}" Margin="6,0,0,0" ToolTip="Back to the built-in defaults (not saved until Save)"/>
                        <TextBlock x:Name="SettingsPathText" VerticalAlignment="Center" Margin="12,0,0,0" Foreground="#555555"/>
                    </StackPanel>
                    <TextBlock DockPanel.Dock="Top" TextWrapping="Wrap" Margin="0,0,0,8" Foreground="#444444"
                               Text="These defaults apply to every menu that keeps 'UseGlobalInput' on, and to the look of new menus. A menu's own settings (Builder, Wizard, generated code) override them."/>
                    <ScrollViewer VerticalScrollBarVisibility="Auto">
                        <StackPanel x:Name="SettingsPanel"/>
                    </ScrollViewer>
                </DockPanel>
            </TabItem>
            <TabItem x:Name="VersionsTab" Header="Versions" ToolTip="Loaded module versions, side-by-side versions on disk, pins and docs">
                <DockPanel Margin="6">
                    <WrapPanel x:Name="DocButtons" DockPanel.Dock="Bottom" Margin="0,8,0,0"/>
                    <TextBox x:Name="VersionsText" IsReadOnly="True" FontFamily="Consolas" Background="#FBFAF5" BorderBrush="#CFCFC8"
                             VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto"/>
                </DockPanel>
            </TabItem>
        </TabControl>

        <GridSplitter Grid.Row="3" Height="5" HorizontalAlignment="Stretch" ResizeBehavior="PreviousAndNext" ResizeDirection="Rows" Background="#DCDCD6" ToolTip="Drag to resize the log and code panes"/>
        <Grid Grid.Row="4" Margin="10,0,10,0">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="0.8*" MinWidth="120"/>
                <ColumnDefinition Width="5"/>
                <ColumnDefinition Width="1.4*" MinWidth="120"/>
                <ColumnDefinition Width="5"/>
                <ColumnDefinition Width="1.6*" MinWidth="120"/>
            </Grid.ColumnDefinitions>
            <Border Grid.Column="0" BorderBrush="#CFCFC8" BorderThickness="1" Background="#FBFAF5">
                <DockPanel>
                    <Border DockPanel.Dock="Top" Background="#ECEAE2" Padding="6,3"><TextBlock Text="Log" FontWeight="SemiBold"/></Border>
                    <TextBox x:Name="LogBox" IsReadOnly="True" BorderThickness="0" Background="#FBFAF5" FontFamily="Consolas" VerticalScrollBarVisibility="Auto" TextWrapping="Wrap"/>
                </DockPanel>
            </Border>
            <GridSplitter Grid.Column="1" Width="5" HorizontalAlignment="Stretch" ResizeDirection="Columns" ResizeBehavior="PreviousAndNext" Background="#DCDCD6"/>
            <Border x:Name="XamlHost" Grid.Column="2"/>
            <GridSplitter Grid.Column="3" Width="5" HorizontalAlignment="Stretch" ResizeDirection="Columns" ResizeBehavior="PreviousAndNext" Background="#DCDCD6"/>
            <Border x:Name="PsHost" Grid.Column="4"/>
        </Grid>
        <Border Grid.Row="5" Background="#ECECEC" Padding="10,6" Margin="0,5,0,0">
            <TextBlock x:Name="StatusText" Text="Ready"/>
        </Border>
    </Grid>
</Window>
'@

$Script:Win = [System.Windows.Markup.XamlReader]::Parse($xaml)
$ui = @{}
foreach ($n in @('EngineText', 'EngineBox', 'ModeBox', 'CommentsBox', 'RenderBox', 'CopyXamlBtn', 'CopyPsBtn', 'CopyScriptBtn', 'SaveBtn', 'RunBtn',
                 'MainTabs', 'BuilderTab', 'WizardTab', 'SettingsTab', 'VersionsTab', 'PresetList', 'SavePresetBtn', 'DeletePresetBtn', 'PresetInfo',
                 'ResultText', 'PreviewArea', 'SnapshotBox', 'BuilderPanel', 'StepList', 'BackBtn', 'NextBtn', 'FinishBtn', 'StepTitle', 'StepTip',
                 'StepHost', 'SaveSettingsBtn', 'LoadSettingsBtn', 'ResetSettingsBtn', 'SettingsPathText', 'SettingsPanel', 'DocButtons', 'VersionsText',
                 'LogBox', 'XamlHost', 'PsHost', 'StatusText')) {
    $ui[$n] = $Script:Win.FindName($n)
    if (-not $ui[$n]) { throw "Workbench XAML lacks $n" }
}
$Script:ButtonStyle = $Script:Win.FindResource('PastelButton')
$Script:XamlPane = New-PieCodePane -Title 'XAML' -Tip 'Window and PieMenu.<Setting> resources; colored, numbered, - % + zoom' -ButtonStyle $Script:ButtonStyle
$Script:PsPane = New-PieCodePane -Title 'PowerShell' -Tip 'Modules, items, settings and handler stubs; Copy .ps1 gives the full runnable script' -ButtonStyle $Script:ButtonStyle
$ui.XamlHost.Child = $Script:XamlPane.Root
$ui.PsHost.Child = $Script:PsPane.Root

# ---- State -----------------------------------------------------------------------------------------

$Script:WB = [ordered]@{
    Global = @{}; Preset = $null; Items = (New-Object System.Collections.ArrayList); Layer = @{}; Resolved = $null
    Schema = [ordered]@{}; Steps = @(Get-PieMenuSchema -Kind Steps); Editors = (New-Object System.Collections.ArrayList)
    Suppress = $false; Pie = $null; Code = $null; Selected = $null; StepIndex = 0; Errors = (New-Object System.Collections.ArrayList)
    LastResult = $null; RefreshCount = 0
}
foreach ($e in (Get-PieMenuSchema -Kind Settings)) { $Script:WB.Schema[$e.Key] = $e }
$Script:InputKeys = @($Script:WB.Schema.Values | Where-Object { $_.Step -eq 'Input' -and $_.Key -ne 'UseGlobalInput' } | ForEach-Object { $_.Key })
$Script:GlobalKeys = @('Theme', 'FontPreset', 'AutoHighContrast', 'ReduceMotion') + $Script:InputKeys
$Script:Refresh = New-Object System.Windows.Threading.DispatcherTimer
$Script:Refresh.Interval = [TimeSpan]::FromMilliseconds(250)
$Script:Refresh.Add_Tick({ $Script:Refresh.Stop(); Update-Workbench })

function Write-WbLog {
    param([string]$Text)
    $ui.LogBox.AppendText(('{0:HH:mm:ss}  {1}' -f (Get-Date), $Text) + "`r`n")
    $ui.LogBox.ScrollToEnd()
}
function Set-WbStatus { param([string]$Text) $ui.StatusText.Text = $Text }
function Request-WbRefresh { $Script:Refresh.Stop(); $Script:Refresh.Start() }

if ($SelfTest -and -not $PSBoundParameters.ContainsKey('UserData')) {
    # The self-test never touches the real UserData folder.
    $t = Join-Path ([IO.Path]::GetTempPath()) ('piemenu-wb-' + [guid]::NewGuid().ToString('N'))
    $Script:Paths.UserData = $t
    $Script:Paths.Settings = Join-Path $t 'Settings.json'
    $Script:Paths.Presets = Join-Path $t 'Presets'
    $Script:Paths.Output = Join-Path $t 'Generated'
}

# ---- Schema-driven editors -------------------------------------------------------------------------

$Script:GestureChoices = @('RightClick', 'LeftClick', 'MiddleClick', 'X1Click', 'X2Click', 'LeftDoubleClick', 'RightPress', 'RightDrag', 'Ctrl+RightDrag',
    'Shift+RightDrag', 'LeftDrag', 'Ctrl+Wheel', 'Shift+Wheel', 'Wheel', 'MiddleHold', 'RightHold', 'Ctrl+MiddleClick', 'None')
$Script:FontChoices = @('Segoe UI', 'Segoe UI Variable Display', 'Bahnschrift', 'Calibri', 'Cambria', 'Consolas', 'Cascadia Code', 'Cascadia Mono',
    'Georgia', 'Verdana', 'Arial', 'Segoe Print', 'Comic Sans MS', 'Segoe UI Emoji, Segoe Fluent Icons, Segoe MDL2 Assets, Segoe UI Symbol')

function Format-WbNumber {
    param($Entry, $Value)
    if ($Entry.Type -eq 'int') { return ([int][Math]::Round([double]$Value)).ToString() }
    return ([Math]::Round([double]$Value, 3)).ToString([System.Globalization.CultureInfo]::InvariantCulture)
}

function Get-WbBundleKeys {
    # Settings a bundle sets (recursively), so picking a new bundle can drop the old explicit values.
    param([string]$Kind, [string]$Name, [int]$Depth = 0)
    $keys = New-Object System.Collections.ArrayList
    if ($Depth -gt 4 -or -not $Name) { return @() }
    try { $def = Get-PieMenuBundle -Kind $Kind -Name $Name } catch { return @() }
    if ($Kind -eq 'Palettes') { return @('PaletteColors') }
    $map = @{ Layout = 'Layouts'; Theme = 'Themes'; Border = 'Borders'; FontPreset = 'Fonts'; Palette = 'Palettes' }
    foreach ($k in $def.Settings.Keys) {
        [void]$keys.Add([string]$k)
        if ($map.ContainsKey($k)) { foreach ($n in (Get-WbBundleKeys -Kind $map[$k] -Name ([string]$def.Settings[$k]) -Depth ($Depth + 1))) { [void]$keys.Add($n) } }
    }
    return @($keys)
}

function Set-WbValue {
    # One editor changed: write the value into the menu layer (or the global layer) and refresh soon.
    param([string]$Target, [string]$Key, $Value)
    if ($Script:WB.Suppress) { return }
    if ($Target -eq 'Global') { $layer = $Script:WB.Global } else { $layer = $Script:WB.Layer }
    $entry = $Script:WB.Schema[$Key]
    if ($entry.ContainsKey('Bundle')) { foreach ($k in (Get-WbBundleKeys -Kind ([string]$entry.ChoicesFrom) -Name ([string]$Value))) { [void]$layer.Remove($k) } }
    if ($Target -eq 'Menu' -and $Key -eq 'UseGlobalInput' -and $Value) { foreach ($k in $Script:InputKeys) { [void]$layer.Remove($k) } }
    if ($Target -eq 'Menu' -and $Script:InputKeys -contains $Key) { $layer['UseGlobalInput'] = $false }
    $layer[$Key] = $Value
    Request-WbRefresh
}

function Receive-WbText {
    # A text-like editor finished editing (focus left, or Enter).
    param($Box)
    if ($Script:WB.Suppress) { return }
    $r = $Box.Tag
    $text = [string]$Box.Text
    switch ($r.Entry.Type) {
        { $_ -eq 'int' -or $_ -eq 'number' } {
            $v = ConvertTo-PieNumber $text ([double]::NaN)
            if ([double]::IsNaN($v)) { Write-WbLog "$($r.Key): '$text' is not a number"; return }
            if ($r.Slider) { $Script:WB.Suppress = $true; try { $r.Slider.Value = $v } finally { $Script:WB.Suppress = $false } }
            if ($r.Entry.Type -eq 'int') { $v = [int][Math]::Round($v) }
            Set-WbValue $r.Target $r.Key $v
        }
        'colorlist' {
            $list = @($text -split '[\s,;]+' | Where-Object { $_ })
            $bad = @($list | Where-Object { -not (Test-PieColorText -Color $_) })
            if ($bad.Count) { Write-WbLog "$($r.Key): not colors: $($bad -join ', ')"; return }
            Set-WbValue $r.Target $r.Key $list
        }
        'gesture' {
            $g = ConvertFrom-PieGesture $text
            if (-not $g) { Write-WbLog "$($r.Key): '$text' is not a mouse gesture"; return }
            Set-WbValue $r.Target $r.Key $g.Text
        }
        'key' {
            $g = ConvertFrom-PieKeyGesture $text
            if (-not $g) { Write-WbLog "$($r.Key): '$text' is not a key"; return }
            Set-WbValue $r.Target $r.Key $g.Text
        }
        default { Set-WbValue $r.Target $r.Key $text }
    }
}

function New-WbEditor {
    # One row (label + control) generated from a settings schema entry.
    param($Entry, [string]$Target)
    $key = [string]$Entry.Key
    $row = New-Object System.Windows.Controls.DockPanel
    $row.Margin = [System.Windows.Thickness]::new(0, 2, 0, 2)
    $label = New-Object System.Windows.Controls.TextBlock
    $label.Text = $key
    $label.Width = 150
    $label.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
    $label.ToolTip = [string]$Entry.Tip
    [System.Windows.Controls.DockPanel]::SetDock($label, [System.Windows.Controls.Dock]::Left)
    [void]$row.Children.Add($label)
    $rec = @{ Key = $key; Target = $Target; Entry = $Entry; Control = $null; Box = $null; Slider = $null; Swatch = $null; Row = $row }
    $tip = "$($Entry.Tip)  [$key, $($Entry.Type), default $(ConvertTo-PieMenuLiteral $Entry.Default)]"
    switch ($Entry.Type) {
        'bool' {
            $c = New-Object System.Windows.Controls.CheckBox
            $c.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
            $c.Tag = $rec
            $c.Add_Click({ param($sender, $e) Set-WbValue $sender.Tag.Target $sender.Tag.Key ([bool]$sender.IsChecked) })
        }
        { $_ -eq 'int' -or $_ -eq 'number' } {
            $c = New-Object System.Windows.Controls.StackPanel
            $c.Orientation = [System.Windows.Controls.Orientation]::Horizontal
            $sl = New-Object System.Windows.Controls.Slider
            $sl.Width = 150
            $min = -1000.0; $max = 1000.0
            if ($Entry.ContainsKey('Min')) { $min = [double]$Entry.Min }
            if ($Entry.ContainsKey('Max')) { $max = [double]$Entry.Max }
            $sl.Minimum = $min; $sl.Maximum = $max
            $sl.SmallChange = [Math]::Max(0.01, ($max - $min) / 100)
            if ($Entry.Type -eq 'int' -or ($max - $min) -ge 20) { $sl.SmallChange = 1; $sl.IsSnapToTickEnabled = ($Entry.Type -eq 'int'); $sl.TickFrequency = 1 }
            $sl.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
            $sl.Tag = $rec
            $tb = New-Object System.Windows.Controls.TextBox
            $tb.Width = 64
            $tb.Margin = [System.Windows.Thickness]::new(6, 0, 0, 0)
            $tb.Tag = $rec
            $rec.Slider = $sl; $rec.Box = $tb
            $sl.Add_ValueChanged({
                param($sender, $e)
                $r = $sender.Tag
                $r.Box.Text = Format-WbNumber $r.Entry $sender.Value
                if ($Script:WB.Suppress) { return }
                $v = [double]$sender.Value
                if ($r.Entry.Type -eq 'int') { $v = [int][Math]::Round($v) } else { $v = [Math]::Round($v, 3) }
                Set-WbValue $r.Target $r.Key $v
            })
            $tb.Add_LostFocus({ param($sender, $e) Receive-WbText $sender })
            $tb.Add_KeyDown({ param($sender, $e) if ($e.Key -eq [System.Windows.Input.Key]::Return) { Receive-WbText $sender } })
            [void]$c.Children.Add($sl)
            [void]$c.Children.Add($tb)
        }
        'enum' {
            $c = New-Object System.Windows.Controls.ComboBox
            $c.Width = 200
            foreach ($ch in (Get-PieSettingChoices -Entry $Entry)) { [void]$c.Items.Add([string]$ch) }
            $c.Tag = $rec
            $c.Add_SelectionChanged({ param($sender, $e) if ($sender.SelectedItem) { Set-WbValue $sender.Tag.Target $sender.Tag.Key ([string]$sender.SelectedItem) } })
        }
        'color' {
            $c = New-Object System.Windows.Controls.StackPanel
            $c.Orientation = [System.Windows.Controls.Orientation]::Horizontal
            $sw = New-Object System.Windows.Controls.Border
            $sw.Width = 18; $sw.Height = 18
            $sw.BorderBrush = ConvertTo-PieBrush '#888888'
            $sw.BorderThickness = [System.Windows.Thickness]::new(1)
            $sw.Margin = [System.Windows.Thickness]::new(0, 0, 6, 0)
            $tb = New-Object System.Windows.Controls.TextBox
            $tb.Width = 150
            $tb.Tag = $rec
            $rec.Box = $tb; $rec.Swatch = $sw
            $tb.Add_TextChanged({
                param($sender, $e)
                $r = $sender.Tag
                $t = [string]$sender.Text
                $auto = $r.Entry.ContainsKey('AllowAuto') -and $r.Entry.AllowAuto
                if (-not (Test-PieColorText -Color $t -AllowAuto:$auto)) { return }
                try { if ($t -ne 'Auto') { $r.Swatch.Background = ConvertTo-PieBrush $t } else { $r.Swatch.Background = $null } } catch { return }
                Set-WbValue $r.Target $r.Key $t
            })
            [void]$c.Children.Add($sw)
            [void]$c.Children.Add($tb)
        }
        { $_ -eq 'font' -or $_ -eq 'gesture' } {
            $c = New-Object System.Windows.Controls.ComboBox
            $c.IsEditable = $true
            $c.Width = 250
            $list = $Script:FontChoices
            if ($Entry.Type -eq 'gesture') { $list = $Script:GestureChoices; $c.Width = 160 }
            foreach ($x in $list) { [void]$c.Items.Add($x) }
            $c.Tag = $rec
            $rec.Box = $c
            $c.Add_LostFocus({ param($sender, $e) Receive-WbText $sender })
            $c.Add_SelectionChanged({ param($sender, $e) if ($sender.SelectedItem) { $sender.Text = [string]$sender.SelectedItem; Receive-WbText $sender } })
        }
        default {
            $c = New-Object System.Windows.Controls.TextBox
            $c.Width = 250
            if ($Entry.Type -eq 'key') { $c.Width = 120 }
            $c.Tag = $rec
            $rec.Box = $c
            $c.Add_LostFocus({ param($sender, $e) Receive-WbText $sender })
            $c.Add_KeyDown({ param($sender, $e) if ($e.Key -eq [System.Windows.Input.Key]::Return) { Receive-WbText $sender } })
        }
    }
    $c.ToolTip = $tip
    $c.HorizontalAlignment = [System.Windows.HorizontalAlignment]::Left
    [System.Windows.Automation.AutomationProperties]::SetName($c, $key)
    [void]$row.Children.Add($c)
    $rec.Control = $c
    [void]$Script:WB.Editors.Add($rec)
    return $row
}

function Set-WbEditorValue {
    param($Rec, $Value)
    $c = $Rec.Control
    switch ($Rec.Entry.Type) {
        'bool' { $c.IsChecked = (ConvertTo-PieBool $Value) }
        { $_ -eq 'int' -or $_ -eq 'number' } {
            $v = ConvertTo-PieNumber $Value 0
            $Rec.Slider.Value = Get-PieClamp $v $Rec.Slider.Minimum $Rec.Slider.Maximum
            $Rec.Box.Text = Format-WbNumber $Rec.Entry $v
        }
        'enum' {
            $want = [string]$Value
            $hit = @($c.Items | Where-Object { [string]$_ -eq $want })
            if ($hit.Count) { $c.SelectedItem = $hit[0] } else { $c.SelectedIndex = -1 }
        }
        'color' {
            $Rec.Box.Text = [string]$Value
            try { if ([string]$Value -and [string]$Value -ne 'Auto') { $Rec.Swatch.Background = ConvertTo-PieBrush ([string]$Value) } else { $Rec.Swatch.Background = $null } } catch { $Rec.Swatch.Background = $null }
        }
        'colorlist' { $c.Text = (@($Value) -join ' ') }
        default { $c.Text = [string]$Value }
    }
}

function Update-WbEditors {
    $wb = $Script:WB
    $useGlobal = ConvertTo-PieBool $wb.Resolved.UseGlobalInput
    $wb.Suppress = $true
    try {
        foreach ($r in $wb.Editors) {
            if ($r.Target -eq 'Global') { $v = $wb.GlobalResolved[$r.Key] } else { $v = $wb.Resolved[$r.Key] }
            Set-WbEditorValue $r $v
            if ($r.Target -eq 'Menu' -and $Script:InputKeys -contains $r.Key) {
                $r.Row.Opacity = 1.0
                if ($useGlobal) { $r.Row.Opacity = 0.6; $r.Control.ToolTip = "From the Settings tab (UseGlobalInput). Changing it here overrides it for this menu. $($r.Entry.Tip)" }
            }
        }
    }
    finally { $wb.Suppress = $false }
}

function New-WbStepPanel {
    # Editors for one wizard step (all settings whose Step matches).
    param([string]$Step, [string]$Target, [string[]]$Only)
    $panel = New-Object System.Windows.Controls.StackPanel
    foreach ($e in $Script:WB.Schema.Values) {
        if ($e.Step -ne $Step) { continue }
        if ($Only -and $Only -notcontains $e.Key) { continue }
        [void]$panel.Children.Add((New-WbEditor -Entry $e -Target $Target))
    }
    return $panel
}

# ---- Item editor -----------------------------------------------------------------------------------

$Script:ItemSchema = @(Get-PieMenuSchema -Kind Items | Where-Object { -not ($_.ContainsKey('Runtime') -and $_.Runtime) -and $_.Name -ne 'Children' })
$Script:IconChoices = @(foreach ($p in (Get-PieMenuPreset)) { foreach ($n in (Get-PieMenuNodes (ConvertTo-PieMenuModel @($p.Items)))) { if ($n.Icon -match '^U\+') { [string]$n.Icon } } }) | Sort-Object -Unique
$Script:ItemPropsLoading = $false
$Script:ReselectNode = $null
$Script:NewItemCount = 1

function ConvertTo-WbEditable {
    # Item tables -> editable nodes (ordered dictionaries whose Children is an ArrayList).
    param([object[]]$Items)
    $list = New-Object System.Collections.ArrayList
    foreach ($it in @($Items)) {
        if ($null -eq $it) { continue }
        $h = [ordered]@{}
        foreach ($k in $it.Keys) { if ($k -ne 'Children') { $h[[string]$k] = $it[$k] } }
        $kids = @()
        if ($it.Contains('Children')) { $kids = @($it.Children) }
        $h.Children = ConvertTo-WbEditable $kids
        [void]$list.Add($h)
    }
    return , $list
}

function ConvertTo-WbItemData {
    param($List)
    foreach ($n in $List) {
        $h = [ordered]@{}
        foreach ($k in $n.Keys) { if ($k -ne 'Children') { $h[$k] = $n[$k] } }
        if ($n.Children.Count -gt 0) { $h.Children = @(ConvertTo-WbItemData $n.Children) }
        $h
    }
}

function Get-WbItemTitle {
    param($Node)
    $label = '(item)'
    if ($Node.Contains('Label') -and $Node.Label) { $label = [string]$Node.Label } elseif ($Node.Contains('Id') -and $Node.Id) { $label = [string]$Node.Id }
    $icon = ''
    if ($Node.Contains('Icon') -and $Node.Icon) { try { $icon = (ConvertTo-PieIconText ([string]$Node.Icon)) + '  ' } catch { $icon = '' } }
    $kind = ''
    if ($Node.Contains('Kind') -and $Node.Kind -and $Node.Kind -ne 'Command') { $kind = "  [$($Node.Kind)]" }
    elseif ($Node.Children.Count -gt 0) { $kind = '  [Submenu]' }
    elseif ($Node.Contains('Group') -and $Node.Group) { $kind = '  [Radio]' }
    return "$icon$label$kind"
}

function New-WbTreeItem {
    param($Node, $List)
    $ti = New-Object System.Windows.Controls.TreeViewItem
    $ti.Header = Get-WbItemTitle $Node
    $ti.Tag = @{ Node = $Node; List = $List }
    $ti.IsExpanded = $true
    foreach ($c in $Node.Children) { [void]$ti.Items.Add((New-WbTreeItem $c $Node.Children)) }
    if ($Script:ReselectNode -and [object]::ReferenceEquals($Script:ReselectNode, $Node)) { $ti.IsSelected = $true }
    return $ti
}

function Update-WbTree {
    if ($Script:WB.Selected) { $Script:ReselectNode = $Script:WB.Selected.Node } else { $Script:ReselectNode = $null }
    $Script:Tree.Items.Clear()
    foreach ($n in $Script:WB.Items) { [void]$Script:Tree.Items.Add((New-WbTreeItem $n $Script:WB.Items)) }
    $Script:ReselectNode = $null
}

function Set-WbItemProp {
    param($Prop, $Value)
    if ($Script:ItemPropsLoading) { return }
    $sel = $Script:WB.Selected
    if (-not $sel) { return }
    $node = $sel.Node
    $name = [string]$Prop.Name
    switch ($Prop.Type) {
        'bool' { $v = [bool]$Value }
        'int' { $v = [int](ConvertTo-PieNumber $Value ([double]$Prop.Default)) }
        'number' { $v = [double](ConvertTo-PieNumber $Value ([double]$Prop.Default)) }
        default { $v = [string]$Value }
    }
    $remove = (Test-PieSameValue $v $Prop.Default) -or ($Prop.Type -ne 'bool' -and [string]$v -eq '')
    if ($remove) { [void]$node.Remove($name) } else { $node[$name] = $v }
    if ($Script:WB.SelectedItem) { $Script:WB.SelectedItem.Header = Get-WbItemTitle $node }
    Request-WbRefresh
}

function Update-WbItemProps {
    $panel = $Script:ItemPropPanel
    $panel.Children.Clear()
    $sel = $Script:WB.Selected
    if (-not $sel) {
        $t = New-Object System.Windows.Controls.TextBlock
        $t.Text = 'Select an item, or Add one.'
        $t.Foreground = ConvertTo-PieBrush '#777777'
        [void]$panel.Children.Add($t)
        return
    }
    $node = $sel.Node
    $Script:ItemPropsLoading = $true
    try {
        foreach ($p in $Script:ItemSchema) {
            $name = [string]$p.Name
            $row = New-Object System.Windows.Controls.DockPanel
            $row.Margin = [System.Windows.Thickness]::new(0, 1, 0, 1)
            $label = New-Object System.Windows.Controls.TextBlock
            $label.Text = $name
            $label.Width = 80
            $label.ToolTip = [string]$p.Tip
            $label.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
            [System.Windows.Controls.DockPanel]::SetDock($label, [System.Windows.Controls.Dock]::Left)
            [void]$row.Children.Add($label)
            $val = $p.Default
            if ($node.Contains($name)) { $val = $node[$name] }
            $ctx = @{ Prop = $p; Box = $null }
            switch ($p.Type) {
                'bool' {
                    $c = New-Object System.Windows.Controls.CheckBox
                    $c.IsChecked = (ConvertTo-PieBool $val)
                    $c.Tag = $ctx
                    $c.Add_Click({ param($sender, $e) Set-WbItemProp $sender.Tag.Prop ([bool]$sender.IsChecked) })
                }
                'enum' {
                    $c = New-Object System.Windows.Controls.ComboBox
                    $c.Width = 150
                    [void]$c.Items.Add('(inferred)')
                    foreach ($ch in $p.Choices) { [void]$c.Items.Add([string]$ch) }
                    if ($node.Contains($name) -and $node[$name]) { $c.SelectedItem = [string]$node[$name] } else { $c.SelectedIndex = 0 }
                    $c.Tag = $ctx
                    $c.Add_SelectionChanged({
                        param($sender, $e)
                        $v = [string]$sender.SelectedItem
                        if ($v -eq '(inferred)') { $v = '' }
                        Set-WbItemProp $sender.Tag.Prop $v
                    })
                }
                default {
                    $c = New-Object System.Windows.Controls.StackPanel
                    $c.Orientation = [System.Windows.Controls.Orientation]::Horizontal
                    $tb = New-Object System.Windows.Controls.TextBox
                    $tb.Width = 150
                    $tb.Text = [string]$val
                    if ($p.Type -eq 'number' -or $p.Type -eq 'int') { $tb.Width = 70; if (-not $node.Contains($name)) { $tb.Text = '' } }
                    $tb.Tag = $ctx
                    $ctx.Box = $tb
                    $tb.Add_LostFocus({ param($sender, $e) Set-WbItemProp $sender.Tag.Prop $sender.Text })
                    $tb.Add_KeyDown({ param($sender, $e) if ($e.Key -eq [System.Windows.Input.Key]::Return) { Set-WbItemProp $sender.Tag.Prop $sender.Text } })
                    [void]$c.Children.Add($tb)
                    if ($name -eq 'Icon') {
                        $pick = New-Object System.Windows.Controls.ComboBox
                        $pick.Width = 70
                        $pick.Margin = [System.Windows.Thickness]::new(4, 0, 0, 0)
                        $pick.ToolTip = 'Pick an icon used by the presets'
                        $pick.FontFamily = New-Object System.Windows.Media.FontFamily ([string](Get-PieMenuDefaultSettings).IconFont)
                        foreach ($ic in $Script:IconChoices) {
                            $ci = New-Object System.Windows.Controls.ComboBoxItem
                            $ci.Content = (ConvertTo-PieIconText $ic) + '  ' + $ic
                            $ci.Tag = $ic
                            [void]$pick.Items.Add($ci)
                        }
                        $pick.Tag = $ctx
                        $pick.Add_SelectionChanged({
                            param($sender, $e)
                            if (-not $sender.SelectedItem) { return }
                            $sender.Tag.Box.Text = [string]$sender.SelectedItem.Tag
                            Set-WbItemProp $sender.Tag.Prop ([string]$sender.SelectedItem.Tag)
                        })
                        [void]$c.Children.Add($pick)
                    }
                }
            }
            $c.ToolTip = [string]$p.Tip
            $c.HorizontalAlignment = [System.Windows.HorizontalAlignment]::Left
            [System.Windows.Automation.AutomationProperties]::SetName($c, "Item $name")
            [void]$row.Children.Add($c)
            [void]$panel.Children.Add($row)
        }
    }
    finally { $Script:ItemPropsLoading = $false }
}

function New-WbItemNode {
    $n = $Script:NewItemCount
    $Script:NewItemCount++
    return [ordered]@{ Id = "Item$n"; Label = "Item $n"; Children = (New-Object System.Collections.ArrayList) }
}

function Invoke-WbItemAction {
    param([string]$Action)
    $wb = $Script:WB
    $sel = $wb.Selected
    switch ($Action) {
        'Add' {
            $n = New-WbItemNode
            if ($sel) { $sel.List.Insert($sel.List.IndexOf($sel.Node) + 1, $n); $wb.Selected = @{ Node = $n; List = $sel.List } }
            else { [void]$wb.Items.Add($n); $wb.Selected = @{ Node = $n; List = $wb.Items } }
        }
        'Child' {
            if (-not $sel) { Invoke-WbItemAction 'Add'; return }
            $n = New-WbItemNode
            [void]$sel.Node.Children.Add($n)
            $wb.Selected = @{ Node = $n; List = $sel.Node.Children }
        }
        'Delete' { if ($sel) { $sel.List.Remove($sel.Node); $wb.Selected = $null } }
        { $_ -eq 'Up' -or $_ -eq 'Down' } {
            if (-not $sel) { return }
            $i = $sel.List.IndexOf($sel.Node)
            $j = $i - 1
            if ($Action -eq 'Down') { $j = $i + 1 }
            if ($j -lt 0 -or $j -ge $sel.List.Count) { return }
            $sel.List.RemoveAt($i)
            $sel.List.Insert($j, $sel.Node)
        }
        'Copy' {
            if (-not $sel) { return }
            $copy = (ConvertTo-WbEditable @(ConvertTo-WbItemData @($sel.Node)))[0]
            $base = 'Item'
            if ($copy.Contains('Id') -and $copy.Id) { $base = [string]$copy.Id } elseif ($copy.Contains('Label')) { $base = [string]$copy.Label }
            $copy.Id = "$base-copy"
            if ($copy.Contains('Label')) { $copy.Label = "$($copy.Label) copy" }
            $sel.List.Insert($sel.List.IndexOf($sel.Node) + 1, $copy)
            $wb.Selected = @{ Node = $copy; List = $sel.List }
        }
    }
    Update-WbTree
    Update-WbItemProps
    Request-WbRefresh
}

function New-WbItemEditor {
    $root = New-Object System.Windows.Controls.DockPanel
    $bar = New-Object System.Windows.Controls.WrapPanel
    $bar.Margin = [System.Windows.Thickness]::new(0, 0, 0, 4)
    [System.Windows.Controls.DockPanel]::SetDock($bar, [System.Windows.Controls.Dock]::Top)
    foreach ($a in @(@('Add', 'Add an item after the selected one'), @('Child', 'Add a child item (makes a submenu)'), @('Delete', 'Delete the selected item'),
                     @('Up', 'Move up'), @('Down', 'Move down'), @('Copy', 'Duplicate the selected item'))) {
        $b = New-Object System.Windows.Controls.Button
        $b.Content = $a[0]; $b.ToolTip = $a[1]; $b.Tag = $a[0]
        $b.Style = $Script:ButtonStyle
        $b.MinWidth = 44
        $b.Margin = [System.Windows.Thickness]::new(0, 0, 4, 0)
        $b.Add_Click({ param($sender, $e) Invoke-WbItemAction ([string]$sender.Tag) })
        [void]$bar.Children.Add($b)
    }
    [void]$root.Children.Add($bar)
    $grid = New-Object System.Windows.Controls.Grid
    $grid.Height = 330
    $c0 = New-Object System.Windows.Controls.ColumnDefinition
    $c0.Width = [System.Windows.GridLength]::new(170)
    $c1 = New-Object System.Windows.Controls.ColumnDefinition
    $c1.Width = [System.Windows.GridLength]::new(1, [System.Windows.GridUnitType]::Star)
    $grid.ColumnDefinitions.Add($c0); $grid.ColumnDefinitions.Add($c1)
    $Script:Tree = New-Object System.Windows.Controls.TreeView
    $Script:Tree.Margin = [System.Windows.Thickness]::new(0, 0, 6, 0)
    $Script:Tree.Add_SelectedItemChanged({
        param($sender, $e)
        $ti = $sender.SelectedItem
        if ($ti) { $Script:WB.Selected = $ti.Tag; $Script:WB.SelectedItem = $ti }
        else { if (-not $Script:ReselectNode) { $Script:WB.Selected = $null }; $Script:WB.SelectedItem = $null }
        Update-WbItemProps
    })
    [void]$grid.Children.Add($Script:Tree)
    $sv = New-Object System.Windows.Controls.ScrollViewer
    $sv.VerticalScrollBarVisibility = [System.Windows.Controls.ScrollBarVisibility]::Auto
    [System.Windows.Controls.Grid]::SetColumn($sv, 1)
    $Script:ItemPropPanel = New-Object System.Windows.Controls.StackPanel
    $sv.Content = $Script:ItemPropPanel
    [void]$grid.Children.Add($sv)
    [void]$root.Children.Add($grid)
    return $root
}

function Move-WbItemEditor {
    # The item editor is one control; it moves between the Builder and the Wizard.
    param($Container)
    $cur = $Script:ItemEditor.Parent
    if ($cur -eq $Container) { return }
    if ($cur) { $cur.Child = $null }
    $Container.Child = $Script:ItemEditor
}

# ---- Refresh -----------------------------------------------------------------------------------------

function Show-WbResult {
    param($r)
    $Script:WB.LastResult = $r
    $v = ''
    if ($null -ne $r.Value) {
        if ($r.Value -is [System.Collections.IDictionary]) { $v = '  Value: ' + (($r.Value.Keys | ForEach-Object { '{0}={1}' -f $_, $r.Value[$_] }) -join ' ') }
        else { $v = '  Value: ' + [string]$r.Value }
    }
    $extra = ''
    if ($r.Kind -eq 'Toggle' -or $r.Kind -eq 'Radio') { $extra = "  IsChecked: $($r.IsChecked)" }
    if ($r.Kind -eq 'Multi') { $extra = '  Ids: ' + ($r.Ids -join ', ') }
    $d = ''
    if ($null -ne $r.Distance) { $d = '  Distance: {0:N2}' -f $r.Distance }
    $text = '{0} {1}  Id: {2}{3}{4}{5}  [{6}]' -f $r.Kind, $r.Path, $r.Id, $extra, $v, $d, $r.Renderer
    $ui.ResultText.Text = $text
    Write-WbLog $text
}
$Script:OnResult = { param($r) Show-WbResult $r }
$Script:OnPreviewValue = { param($r) if ($r.Value -is [System.Collections.IDictionary]) { $ui.ResultText.Text = 'Value: ' + (($r.Value.Keys | ForEach-Object { '{0}={1}' -f $_, $r.Value[$_] }) -join ' ') } }
$Script:OnCancelled = { param($r) $ui.ResultText.Text = "Cancelled [$($r.Renderer)]" }
$Script:OnPieError = { param($e) Write-WbLog "Callback error: $($e.Exception.Message)"; [void]$Script:WB.Errors.Add($e) }

function Get-WbLayers { return @($Script:WB.Global, $Script:WB.Preset.Settings, $Script:WB.Layer) }

function Update-Workbench {
    # Re-resolves the settings, rebuilds the preview pie and its picture, regenerates both code panes.
    $wb = $Script:WB
    $Script:Refresh.Stop()
    $wb.RefreshCount++
    $layers = Get-WbLayers
    try {
        $wb.Resolved = Merge-PieMenuSettings $layers
        $wb.GlobalResolved = Merge-PieMenuSettings @($wb.Global)
    }
    catch { Write-WbLog "Settings: $($_.Exception.Message)"; [void]$wb.Errors.Add($_); return }
    foreach ($i in @(Test-PieMenuSettings $wb.Resolved | Where-Object { $_.Severity -eq 'Error' })) { Write-WbLog "Check: $($i.Message)" }
    $items = @(ConvertTo-WbItemData $wb.Items)
    try {
        if ($wb.Pie -and $wb.Pie.IsOpen) { Hide-PieMenu -Menu $wb.Pie }
        $wb.Pie = New-PieMenu -Items $items -Settings $layers -OnInvoke $Script:OnResult -OnToggle $Script:OnResult -OnValue $Script:OnPreviewValue `
            -OnCancel $Script:OnCancelled -OnError $Script:OnPieError
        Register-PieMenu -Menu $wb.Pie -Target $ui.PreviewArea
        $ui.SnapshotBox.Child = Get-PieMenuVisual -Menu $wb.Pie
        $wb.Code = Export-PieMenuCode -Items $items -Settings $layers -ModulesPath $Script:Paths.Modules
        Set-PieCodePaneText -Pane $Script:XamlPane -Text $wb.Code.Xaml -Language xaml
        Set-PieCodePaneText -Pane $Script:PsPane -Text $wb.Code.Ps -Language ps
        $Script:PsPane.Head.Text = "PowerShell  ($($wb.Code.Engine), $($wb.Code.Mode), comments: $($wb.Code.Comments))"
        $n = @($wb.Code.Script -split "`n").Count
        Set-WbStatus ("{0}: {1} items, theme {2}, layout {3}. Generated {4} lines for PowerShell {5} ({6})." -f $wb.Resolved.Name, @(Get-PieMenuNodes $wb.Pie.Model).Count,
            $wb.Resolved.Theme, $wb.Resolved.Layout, $n, $wb.Code.Engine, $wb.Code.Mode)
        if ($Script:CodeSummary) { $Script:CodeSummary.Text = "The generated script has $n lines: $($wb.Code.Engine), $($wb.Code.Mode) output, $($wb.Code.Comments) comments. It is shown in the panes below; copy, save or run it here or from the strip on top." }
    }
    catch { Write-WbLog "Preview: $($_.Exception.Message)"; [void]$wb.Errors.Add($_) }
    Update-WbEditors
}

# ---- Presets -----------------------------------------------------------------------------------------

function Import-WbPreset {
    param($Preset)
    $wb = $Script:WB
    $wb.Preset = $Preset
    $model = ConvertTo-PieMenuModel @($Preset.Items) -Name $Preset.Name
    $wb.Items = ConvertTo-WbEditable @(ConvertTo-PieMenuItemData -Items $model.Items)
    $wb.Layer = @{}
    $wb.Selected = $null
    $ui.PresetInfo.Text = "$($Preset.Label) - $($Preset.Description)  ($($Preset.Source))"
    Update-WbTree
    Update-WbItemProps
    Update-Workbench
    Write-WbLog "Preset $($Preset.Name) loaded"
}

function Update-WbPresetList {
    param([string]$Select = '')
    $lb = $ui.PresetList
    $presets = @(Get-PieMenuPreset -UserPath $Script:Paths.Presets)
    $cats = New-Object System.Collections.ArrayList
    foreach ($p in $presets) { if (-not ($cats -contains $p.Category)) { [void]$cats.Add($p.Category) } }
    $Script:LoadingPresets = $true
    try {
        $lb.Items.Clear()
        foreach ($cat in $cats) {
            $h = New-Object System.Windows.Controls.ListBoxItem
            $h.Content = $cat; $h.FontWeight = [System.Windows.FontWeights]::SemiBold; $h.IsEnabled = $false; $h.Focusable = $false
            [void]$lb.Items.Add($h)
            foreach ($p in @($presets | Where-Object { $_.Category -eq $cat })) {
                $it = New-Object System.Windows.Controls.ListBoxItem
                $it.Content = $p.Label; $it.ToolTip = $p.Description; $it.Tag = $p
                $it.Padding = [System.Windows.Thickness]::new(14, 1, 2, 1)
                [void]$lb.Items.Add($it)
                if ($Select -and $p.Name -eq $Select) { $lb.SelectedItem = $it }
            }
        }
        if ($Script:StartPresetBox) {
            $Script:StartPresetBox.Items.Clear()
            foreach ($p in $presets) {
                $ci = New-Object System.Windows.Controls.ComboBoxItem
                $ci.Content = "$($p.Category): $($p.Label)"; $ci.Tag = $p
                [void]$Script:StartPresetBox.Items.Add($ci)
            }
        }
    }
    finally { $Script:LoadingPresets = $false }
}

function Save-WbPreset {
    $wb = $Script:WB
    $name = [string]$wb.Resolved.Name
    $settings = @{}
    foreach ($k in $wb.Preset.Settings.Keys) { $settings[$k] = $wb.Preset.Settings[$k] }
    foreach ($k in $wb.Layer.Keys) { $settings[$k] = $wb.Layer[$k] }
    $file = Save-PieMenuPreset -Directory $Script:Paths.Presets -Preset @{
        Name = $name; Label = "$name (saved)"; Description = ('Saved from the Workbench on {0:yyyy-MM-dd HH:mm}.' -f (Get-Date))
        Settings = $settings; Items = @(ConvertTo-WbItemData $wb.Items)
    }
    Write-WbLog "Preset saved: $file"
    Update-WbPresetList -Select $name
}

# ---- Build the tabs ------------------------------------------------------------------------------------

$Script:ItemEditor = New-WbItemEditor
$Script:BuilderItemsHost = New-Object System.Windows.Controls.Border
$Script:WizardItemsHost = New-Object System.Windows.Controls.Border
$Script:StepPanels = @{}
$Script:CodeSummary = $null
$Script:StartPresetBox = $null
$Script:LoadingPresets = $false

# Strip combo boxes are editors for Engine, OutputMode, Comments and Renderer.
foreach ($pair in @(@('EngineBox', 'Engine'), @('ModeBox', 'OutputMode'), @('CommentsBox', 'Comments'), @('RenderBox', 'Renderer'))) {
    $c = $ui[$pair[0]]
    $e = $Script:WB.Schema[$pair[1]]
    foreach ($ch in $e.Choices) { [void]$c.Items.Add([string]$ch) }
    $rec = @{ Key = $pair[1]; Target = 'Menu'; Entry = $e; Control = $c; Box = $null; Slider = $null; Swatch = $null; Row = $c }
    $c.Tag = $rec
    $c.Add_SelectionChanged({ param($sender, $ev) if ($sender.SelectedItem) { Set-WbValue $sender.Tag.Target $sender.Tag.Key ([string]$sender.SelectedItem) } })
    [void]$Script:WB.Editors.Add($rec)
}

$i = 0
foreach ($st in $Script:WB.Steps) {
    $i++
    $ex = New-Object System.Windows.Controls.Expander
    $ex.Header = "$i. $($st.Label)"
    $ex.ToolTip = [string]$st.Tip
    $ex.IsExpanded = ($st.Key -eq 'Items' -or $st.Key -eq 'Layout')
    if ($st.Key -eq 'Items') { $ex.Content = $Script:BuilderItemsHost }
    else { $ex.Content = New-WbStepPanel -Step $st.Key -Target 'Menu' }
    [void]$ui.BuilderPanel.Children.Add($ex)
    [void]$ui.StepList.Items.Add("$i. $($st.Label)")
    switch ($st.Key) {
        'Start' {
            $sp = New-Object System.Windows.Controls.StackPanel
            $t = New-Object System.Windows.Controls.TextBlock
            $t.Text = 'Start from a preset (built-in or saved), then name the menu.'
            $t.Margin = [System.Windows.Thickness]::new(0, 0, 0, 4)
            [void]$sp.Children.Add($t)
            $Script:StartPresetBox = New-Object System.Windows.Controls.ComboBox
            $Script:StartPresetBox.Width = 360
            $Script:StartPresetBox.HorizontalAlignment = [System.Windows.HorizontalAlignment]::Left
            $Script:StartPresetBox.Margin = [System.Windows.Thickness]::new(0, 0, 0, 8)
            $Script:StartPresetBox.Add_SelectionChanged({
                param($sender, $ev)
                if ($Script:LoadingPresets -or -not $sender.SelectedItem) { return }
                $p = $sender.SelectedItem.Tag
                $match = @($ui.PresetList.Items | Where-Object { $_.Tag -and $_.Tag.Name -eq $p.Name -and $_.Tag.Source -eq $p.Source })
                if ($match.Count) { $ui.PresetList.SelectedItem = $match[0] } else { Import-WbPreset $p }
            })
            [void]$sp.Children.Add($Script:StartPresetBox)
            [void]$sp.Children.Add((New-WbStepPanel -Step 'Start' -Target 'Menu'))
            $Script:StepPanels[$st.Key] = $sp
        }
        'Items' { $Script:StepPanels[$st.Key] = $Script:WizardItemsHost }
        'Code' {
            $sp = New-Object System.Windows.Controls.StackPanel
            [void]$sp.Children.Add((New-WbStepPanel -Step 'Code' -Target 'Menu'))
            $Script:CodeSummary = New-Object System.Windows.Controls.TextBlock
            $Script:CodeSummary.TextWrapping = [System.Windows.TextWrapping]::Wrap
            $Script:CodeSummary.Margin = [System.Windows.Thickness]::new(0, 10, 0, 6)
            [void]$sp.Children.Add($Script:CodeSummary)
            $bp = New-Object System.Windows.Controls.StackPanel
            $bp.Orientation = [System.Windows.Controls.Orientation]::Horizontal
            foreach ($b in @(@('Copy .ps1', 'CopyScriptBtn'), @('Save .ps1', 'SaveBtn'), @('Run', 'RunBtn'))) {
                $btn = New-Object System.Windows.Controls.Button
                $btn.Content = $b[0]; $btn.Style = $Script:ButtonStyle; $btn.Tag = $b[1]
                $btn.Margin = [System.Windows.Thickness]::new(0, 0, 6, 0)
                $btn.Add_Click({ param($sender, $ev) $ui[[string]$sender.Tag].RaiseEvent((New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))) })
                [void]$bp.Children.Add($btn)
            }
            [void]$sp.Children.Add($bp)
            $Script:StepPanels[$st.Key] = $sp
        }
        default { $Script:StepPanels[$st.Key] = New-WbStepPanel -Step $st.Key -Target 'Menu' }
    }
}
Move-WbItemEditor $Script:BuilderItemsHost

function Show-WbStep {
    param([int]$Index)
    $n = $Script:WB.Steps.Count
    $Index = [Math]::Max(0, [Math]::Min($n - 1, $Index))
    $Script:WB.StepIndex = $Index
    $st = $Script:WB.Steps[$Index]
    $ui.StepTitle.Text = "Step $($Index + 1) of ${n}: $($st.Label)"
    $ui.StepTip.Text = [string]$st.Tip
    if ($st.Key -eq 'Items') { Move-WbItemEditor $Script:WizardItemsHost }
    $ui.StepHost.Child = $Script:StepPanels[$st.Key]
    if ($ui.StepList.SelectedIndex -ne $Index) { $ui.StepList.SelectedIndex = $Index }
    $ui.BackBtn.IsEnabled = ($Index -gt 0)
    $ui.NextBtn.IsEnabled = ($Index -lt $n - 1)
}
$ui.StepList.Add_SelectionChanged({ param($sender, $ev) if ($sender.SelectedIndex -ge 0 -and $sender.SelectedIndex -ne $Script:WB.StepIndex) { Show-WbStep $sender.SelectedIndex } })
$ui.BackBtn.Add_Click({ Show-WbStep ($Script:WB.StepIndex - 1) })
$ui.NextBtn.Add_Click({ Show-WbStep ($Script:WB.StepIndex + 1) })
$ui.FinishBtn.Add_Click({ Update-Workbench; $ui.MainTabs.SelectedItem = $ui.BuilderTab; Set-WbStatus 'Done: try the menu in the preview; the code is in the panes below.' })
$ui.MainTabs.Add_SelectionChanged({
    param($sender, $ev)
    if ($ev.OriginalSource -ne $sender) { return }
    if ($sender.SelectedItem -eq $ui.BuilderTab) { Move-WbItemEditor $Script:BuilderItemsHost }
    elseif ($sender.SelectedItem -eq $ui.WizardTab) { Show-WbStep $Script:WB.StepIndex }
})

# Settings tab: global defaults.
foreach ($grp in @(@('Look', @('Theme', 'FontPreset', 'AutoHighContrast', 'ReduceMotion')), @('Mouse & Keyboard', $Script:InputKeys))) {
    $ex = New-Object System.Windows.Controls.Expander
    $ex.Header = $grp[0]
    $ex.IsExpanded = $true
    $sp = New-Object System.Windows.Controls.StackPanel
    foreach ($k in $grp[1]) { [void]$sp.Children.Add((New-WbEditor -Entry $Script:WB.Schema[$k] -Target 'Global')) }
    $ex.Content = $sp
    [void]$ui.SettingsPanel.Children.Add($ex)
}
$ui.SettingsPathText.Text = $Script:Paths.Settings
$ui.SaveSettingsBtn.Add_Click({
    Export-PieMenuSettings -Settings $Script:WB.Global -Path $Script:Paths.Settings
    Write-WbLog "Global settings saved to $($Script:Paths.Settings)"
})
$ui.LoadSettingsBtn.Add_Click({
    $Script:WB.Global = Import-PieMenuSettings -Path $Script:Paths.Settings
    [void]$Script:WB.Global.Remove('SchemaVersion')
    Write-WbLog "Global settings loaded ($($Script:WB.Global.Count) keys)"
    Update-Workbench
})
$ui.ResetSettingsBtn.Add_Click({ $Script:WB.Global = @{}; Write-WbLog 'Global settings reset to the defaults (not saved yet)'; Update-Workbench })

# Versions tab.
function Update-WbVersions {
    $lines = New-Object System.Collections.ArrayList
    [void]$lines.Add(("PowerShell {0} ({1})  {2}" -f $PSVersionTable.PSVersion, $PSVersionTable.PSEdition, (Get-Process -Id $PID).Path))
    [void]$lines.Add('')
    [void]$lines.Add('Loaded modules')
    foreach ($m in @(Get-Module -Name 'PieMenu.*' | Sort-Object Name)) { [void]$lines.Add(('  {0,-16} {1,-8} {2}' -f $m.Name, $m.Version, $m.ModuleBase)) }
    [void]$lines.Add('')
    [void]$lines.Add('Pinned in PieMenu.Versions.psd1 (what the Demo, Workbench, tests and generated code load)')
    $pins = Import-PowerShellDataFile -Path (Join-Path $Script:Root 'PieMenu.Versions.psd1')
    foreach ($k in ($pins.Keys | Sort-Object)) { [void]$lines.Add(('  {0,-16} {1}' -f $k, $pins[$k])) }
    [void]$lines.Add('')
    [void]$lines.Add('Side-by-side versions on disk (Modules\<Name>\<Version>)')
    foreach ($d in @(Get-ChildItem -Path $Script:Paths.Modules -Directory | Sort-Object Name)) {
        $vs = @(Get-ChildItem -Path $d.FullName -Directory | ForEach-Object { $_.Name })
        [void]$lines.Add(('  {0,-16} {1}' -f $d.Name, ($vs -join ', ')))
    }
    [void]$lines.Add('')
    [void]$lines.Add("User data:          $($Script:Paths.UserData)")
    [void]$lines.Add("Saved presets:      $($Script:Paths.Presets)")
    [void]$lines.Add("Generated scripts:  $($Script:Paths.Output)")
    [void]$lines.Add('')
    [void]$lines.Add('How to add a version or a setting: VERSIONING.md and EXTENDING.md (buttons below).')
    $ui.VersionsText.Text = $lines -join "`r`n"
    $ui.DocButtons.Children.Clear()
    foreach ($doc in @('README.md', 'VERSIONING.md', 'EXTENDING.md', 'SETTINGS.md', 'SPEC_COVERAGE.md', 'CHANGELOG.md', 'TEST_CHECKLIST.md')) {
        $path = Join-Path $Script:Root $doc
        if (-not (Test-Path -LiteralPath $path)) { continue }
        $b = New-Object System.Windows.Controls.Button
        $b.Content = $doc; $b.Tag = $path; $b.Style = $Script:ButtonStyle
        $b.Margin = [System.Windows.Thickness]::new(0, 0, 6, 0)
        $b.ToolTip = "Open $path"
        $b.Add_Click({ param($sender, $ev) Start-Process -FilePath ([string]$sender.Tag) })
        [void]$ui.DocButtons.Children.Add($b)
    }
}

# Strip buttons.
function Get-WbEngineExe {
    param([string]$Engine)
    if ($Engine -eq '7.x') {
        $c = Get-Command -Name pwsh.exe -ErrorAction SilentlyContinue
        if ($c) { return $c.Source }
        $p = Join-Path $env:ProgramFiles 'PowerShell\7\pwsh.exe'
        if (Test-Path -LiteralPath $p) { return $p }
        return $null
    }
    return (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe')
}
function Get-WbScriptName { return (([string]$Script:WB.Resolved.Name) -replace '[^A-Za-z0-9_.-]', '_') + '.ps1' }

function Start-WbEngine {
    <#
        Starts a PowerShell engine. Windows PowerShell started from PowerShell 7 would inherit 7's module
        path and load its incompatible core modules, so it gets the machine and user PSModulePath instead.
    #>
    param([string]$Exe, [string[]]$Arguments, [hashtable]$Extra = @{})
    $saved = $env:PSModulePath
    $isDesktopChild = ([IO.Path]::GetFileName($Exe) -ieq 'powershell.exe')
    try {
        if ($isDesktopChild -and $PSVersionTable.PSEdition -eq 'Core') {
            $env:PSModulePath = (@([Environment]::GetEnvironmentVariable('PSModulePath', 'User'), [Environment]::GetEnvironmentVariable('PSModulePath', 'Machine')) |
                Where-Object { $_ }) -join [IO.Path]::PathSeparator
        }
        return (Start-Process -FilePath $Exe -ArgumentList $Arguments -PassThru @Extra)
    }
    finally { $env:PSModulePath = $saved }
}
$ui.CopyXamlBtn.Add_Click({ if (Copy-PieText $Script:WB.Code.Xaml) { Set-WbStatus 'XAML copied to the clipboard.' } })
$ui.CopyPsBtn.Add_Click({ if (Copy-PieText $Script:WB.Code.Ps) { Set-WbStatus 'PowerShell part copied to the clipboard.' } })
$ui.CopyScriptBtn.Add_Click({ if (Copy-PieText $Script:WB.Code.Script) { Set-WbStatus 'Runnable script copied to the clipboard.' } })
$ui.SaveBtn.Add_Click({
    $dlg = New-Object Microsoft.Win32.SaveFileDialog
    $dlg.Filter = 'PowerShell script (*.ps1)|*.ps1'
    $dlg.FileName = Get-WbScriptName
    if ($dlg.ShowDialog($Script:Win)) {
        [IO.File]::WriteAllText($dlg.FileName, $Script:WB.Code.Script, (New-Object System.Text.UTF8Encoding($true)))
        Write-WbLog "Saved $($dlg.FileName)"
    }
})
$ui.RunBtn.Add_Click({
    [void](New-Item -ItemType Directory -Path $Script:Paths.Output -Force)
    $file = Join-Path $Script:Paths.Output (Get-WbScriptName)
    [IO.File]::WriteAllText($file, $Script:WB.Code.Script, (New-Object System.Text.UTF8Encoding($true)))
    $exe = Get-WbEngineExe $Script:WB.Code.Engine
    if (-not $exe) { Write-WbLog 'PowerShell 7 (pwsh.exe) was not found.'; return }
    [void](Start-WbEngine -Exe $exe -Arguments @('-NoProfile', '-File', ('"{0}"' -f $file)))
    Write-WbLog "Started $file in $exe"
})
$ui.SavePresetBtn.Add_Click({ Save-WbPreset })
$ui.DeletePresetBtn.Add_Click({
    $it = $ui.PresetList.SelectedItem
    if (-not $it -or -not $it.Tag -or $it.Tag.Source -ne 'User') { Write-WbLog 'Select a saved (user) preset to delete.'; return }
    Remove-Item -LiteralPath $it.Tag.File
    Write-WbLog "Deleted preset $($it.Tag.File)"
    Update-WbPresetList -Select 'Edit'
})
$ui.PresetList.Add_SelectionChanged({ param($sender, $ev) if (-not $Script:LoadingPresets -and $sender.SelectedItem -and $sender.SelectedItem.Tag) { Import-WbPreset $sender.SelectedItem.Tag } })

# ---- Start --------------------------------------------------------------------------------------------

$Script:WB.Global = Import-PieMenuSettings -Path $Script:Paths.Settings
[void]$Script:WB.Global.Remove('SchemaVersion')
$ui.EngineText.Text = ('PowerShell {0} ({1})   PieMenu.Core {2}   PieMenu.Wpf {3}   PieMenu.Builder {4}' -f $PSVersionTable.PSVersion, $PSVersionTable.PSEdition,
    (Get-PieMenuCoreVersion), (Get-PieMenuWpfVersion), (Get-PieMenuBuilderVersion))
Update-WbVersions
Update-WbPresetList -Select 'Transform'
if (-not $Script:WB.Preset) { Import-WbPreset (Get-PieMenuPreset -Name 'Transform') }
Show-WbStep 0
$ui.MainTabs.SelectedItem = $ui.BuilderTab
Write-WbLog 'Workbench ready. Right-click the preview to try the menu.'

# ---- Self-test ----------------------------------------------------------------------------------------

if ($SelfTest) {
    $errors = New-Object System.Collections.ArrayList
    $counts = [ordered]@{ Tabs = 0; Steps = 0; Presets = 0; Generated = 0; ChildRuns = 0 }
    $check = { param([bool]$Ok, [string]$What) if (-not $Ok) { [void]$errors.Add($What) } }
    $pump = {
        param([int]$Ms = 0)
        $end = [DateTime]::Now.AddMilliseconds($Ms)
        do { [System.Windows.Threading.Dispatcher]::CurrentDispatcher.Invoke([Action] { }, [System.Windows.Threading.DispatcherPriority]::Background); if ($Ms) { Start-Sleep -Milliseconds 10 } }
        while ([DateTime]::Now -lt $end)
    }
    $editor = { param([string]$Key, [string]$Target = 'Menu') @($Script:WB.Editors | Where-Object { $_.Key -eq $Key -and $_.Target -eq $Target -and $_.Row -ne $_.Control })[0] }
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ('piemenu-wbtest-' + [guid]::NewGuid().ToString('N'))
    [void](New-Item -ItemType Directory -Path $tmp -Force)
    try {
        $Script:Win.Show()
        & $pump 200
        $pins = Import-PowerShellDataFile -Path (Join-Path $Script:Root 'PieMenu.Versions.psd1')
        foreach ($k in $pins.Keys) { & $check ([string](Get-Module -Name $k).Version -eq [string]$pins[$k]) "$k loaded at the pinned version" }

        # Tabs and wizard steps.
        foreach ($tab in @($ui.BuilderTab, $ui.WizardTab, $ui.SettingsTab, $ui.VersionsTab, $ui.BuilderTab)) {
            $ui.MainTabs.SelectedItem = $tab; & $pump; $counts.Tabs++
        }
        & $check ($Script:ItemEditor.Parent -eq $Script:BuilderItemsHost) 'item editor sits in the Builder'
        $ui.MainTabs.SelectedItem = $ui.WizardTab
        for ($s = 0; $s -lt $Script:WB.Steps.Count; $s++) {
            Show-WbStep $s; & $pump; $counts.Steps++
            & $check ($null -ne $ui.StepHost.Child) "wizard step $s has a panel"
            if ($Script:WB.Steps[$s].Key -eq 'Items') { & $check ($Script:ItemEditor.Parent -eq $Script:WizardItemsHost) 'item editor moves into the Wizard' }
        }
        $ui.NextBtn.RaiseEvent((New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
        Show-WbStep 0
        $ui.NextBtn.RaiseEvent((New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
        & $check ($Script:WB.StepIndex -eq 1) 'Next moves on'
        $ui.FinishBtn.RaiseEvent((New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
        & $pump
        & $check ($ui.MainTabs.SelectedItem -eq $ui.BuilderTab) 'Finish returns to the Builder'
        & $check ($ui.VersionsText.Text -like "*PieMenu.Core     $($pins['PieMenu.Core'])*") 'Versions tab lists the loaded Core'

        # Every preset through the gallery.
        foreach ($it in @($ui.PresetList.Items | Where-Object { $_.Tag })) {
            $ui.PresetList.SelectedItem = $it
            & $pump
            $counts.Presets++
            & $check ($Script:WB.Preset.Name -eq $it.Tag.Name) "preset $($it.Tag.Name) loaded"
            & $check ($null -ne $Script:WB.Pie -and $Script:WB.Code.Script.Length -gt 1000) "preset $($it.Tag.Name) has a preview and code"
            & $check ($null -ne $ui.SnapshotBox.Child) "preset $($it.Tag.Name) picture"
        }

        # Code for every preset, engine and output mode.
        $samples = @{ 'Transform|5.1|Module' = 1; 'Clock|5.1|Standalone' = 1; 'Elements|7.x|Module' = 1; 'Calendar|7.x|Standalone' = 1 }
        foreach ($p in (Get-PieMenuPreset)) {
            foreach ($engine in '5.1', '7.x') {
                foreach ($mode in 'Module', 'Standalone') {
                    $code = Export-PieMenuCode -Items $p.Items -Settings @(@{}, $p.Settings) -Engine $engine -Mode $mode -ModulesPath $Script:Paths.Modules
                    $counts.Generated++
                    $tk = $null; $pe = $null
                    [void][System.Management.Automation.Language.Parser]::ParseInput($code.Script, [ref]$tk, [ref]$pe)
                    & $check ($pe.Count -eq 0) "$($p.Name) $engine $mode parses ($($pe.Count) errors)"
                    if ($engine -eq '5.1') { & $check ($code.Script -notmatch '[^\x00-\x7F]') "$($p.Name) 5.1 $mode is ASCII" }
                    & $check ($code.Script -like '*# ---- Layout & Structure ----*' -and $code.Xaml -like '*<!-- *') "$($p.Name) $engine $mode has PowerShell and XAML comments"
                    $x = [System.Windows.Markup.XamlReader]::Parse($code.Xaml)
                    & $check ($null -ne $x.FindName('PieTarget') -and $null -ne $x.FindName('StatusText')) "$($p.Name) $engine $mode XAML loads with its named elements"
                    $x.Close()
                    $key = "$($p.Name)|$engine|$mode"
                    if ($samples.ContainsKey($key)) {
                        $exe = Get-WbEngineExe $engine
                        if (-not $exe) { [void]$errors.Add("no engine for $engine"); continue }
                        $swap = @(
                            '$window.Show()'
                            'Show-PieMenu -Menu $pie -Target $target -At ([System.Windows.Point]::new(120, 120))'
                            '[System.Windows.Threading.Dispatcher]::CurrentDispatcher.Invoke([Action] { }, ''Background'')'
                            '$ok = $pie.IsOpen -and $pie.Levels.Count -ge 1'
                            'Hide-PieMenu -Menu $pie'
                            '$window.Close()'
                            'if ($ok) { ''GENERATED SCRIPT OK'' } else { ''GENERATED SCRIPT FAILED'' }'
                        ) -join "`r`n"
                        $file = Join-Path $tmp ($key.Replace('|', '-').Replace('.', '') + '.ps1')
                        [IO.File]::WriteAllText($file, $code.Script.Replace('[void]$window.ShowDialog()', $swap), (New-Object System.Text.UTF8Encoding($true)))
                        $outFile = "$file.out.txt"
                        $proc = Start-WbEngine -Exe $exe -Arguments @('-NoProfile', '-NonInteractive', '-File', ('"{0}"' -f $file)) `
                            -Extra @{ WindowStyle = 'Hidden'; RedirectStandardOutput = $outFile; RedirectStandardError = "$file.err.txt" }
                        if (-not $proc.WaitForExit(120000)) { $proc.Kill(); [void]$errors.Add("$key timed out") }
                        $txt = ''
                        if (Test-Path -LiteralPath $outFile) { $txt = [IO.File]::ReadAllText($outFile) }
                        & $check ($txt -like '*GENERATED SCRIPT OK*') "$key generated script runs ($($txt.Trim()) $([IO.File]::ReadAllText("$file.err.txt").Trim()))"
                        $counts.ChildRuns++
                    }
                }
            }
        }

        # Code panes: numbers stay out of the copied text; zoom steps, clamps and resets.
        $pane = $Script:PsPane
        $text = ($Script:WB.Code.Ps -replace "`r`n", "`n").TrimEnd("`n")
        Set-PieCodePaneText -Pane $pane -Text $text -Language ps
        $nLines = @($text -split "`n").Count
        & $check (@($pane.Gutter.Text -split "`n").Count -eq $nLines) 'gutter has one number per line'
        & $check ((Get-PieCodePaneText -Pane $pane) -ceq $text) 'copied text equals the code, without line numbers'
        Set-PieCodePaneZoom -Pane $pane -Direction 1
        & $check ($pane.Box.FontSize -eq 13 -and $pane.ZoomText.Text -eq '108%') "zoom in one step ($($pane.ZoomText.Text))"
        for ($z = 0; $z -lt 20; $z++) { Set-PieCodePaneZoom -Pane $pane -Direction 1 }
        & $check ($pane.Box.FontSize -eq 28) 'zoom clamps at 28'
        for ($z = 0; $z -lt 30; $z++) { Set-PieCodePaneZoom -Pane $pane -Direction -1 }
        & $check ($pane.Box.FontSize -eq 8) 'zoom clamps at 8'
        Set-PieCodePaneZoom -Pane $pane -Direction 0
        & $check ($pane.Box.FontSize -eq 12 -and $pane.ZoomText.Text -eq '100%') 'zoom resets'

        # Editors write the menu layer; bundles restyle; code follows.
        Import-WbPreset (Get-PieMenuPreset -Name 'Transform')
        $r = & $editor 'Theme'
        $r.Control.SelectedItem = 'Dark'
        Update-Workbench
        & $check ($Script:WB.Resolved.Theme -eq 'Dark' -and $Script:WB.Code.Ps -like "*Theme = 'Dark'*") 'theme editor -> settings and code'
        $r = & $editor 'Diameter'
        $r.Slider.Value = 360
        Update-Workbench
        & $check ($Script:WB.Resolved.Diameter -eq 360) 'number editor'
        $r = & $editor 'HoverFill'
        $r.Box.Text = '#FF8800'
        Update-Workbench
        & $check ($Script:WB.Resolved.HoverFill -eq '#FF8800' -and $Script:WB.Code.Xaml -like '*PieMenu.HoverFill" Color="#FF8800"*') 'color editor -> XAML resource'
        $ui.CommentsBox.SelectedItem = 'Changed'
        Update-Workbench
        & $check ($Script:WB.Code.Comments -eq 'Changed' -and $Script:WB.Code.Ps -notlike '*# ---- Layout & Structure ----*') 'Changed comments'
        $ui.CommentsBox.SelectedItem = 'All'
        $ui.EngineBox.SelectedItem = '7.x'
        Update-Workbench
        & $check ($Script:WB.Code.Script -like '#requires -Version 7.2*') 'engine switch'
        $ui.EngineBox.SelectedItem = '5.1'

        # Item editor.
        Update-WbTree
        $Script:Tree.Items[0].IsSelected = $true
        & $pump
        $before = $Script:WB.Items.Count
        Invoke-WbItemAction 'Add'
        & $check ($Script:WB.Items.Count -eq $before + 1) 'item added'
        $labelProp = @($Script:ItemSchema | Where-Object { $_.Name -eq 'Label' })[0]
        Set-WbItemProp $labelProp 'Zebra crossing'
        Update-Workbench
        & $check ($Script:WB.Code.Ps -like "*Label = 'Zebra crossing'*") 'item label in the code'
        Invoke-WbItemAction 'Child'
        Update-Workbench
        & $check ($Script:WB.Code.Ps -like "*Children = @(*Item*") 'child item makes a submenu'
        $Script:WB.Selected = @{ Node = $Script:WB.Items[1]; List = $Script:WB.Items }
        Invoke-WbItemAction 'Delete'
        & $check ($Script:WB.Items.Count -eq $before) 'item deleted'

        # Global settings: Settings tab, save, load, reset.
        $g = & $editor 'MoveGesture' 'Global'
        $g.Box.Text = 'ctrl+rightdrag'
        Receive-WbText $g.Box
        Update-Workbench
        & $check ($Script:WB.Resolved.MoveGesture -eq 'Ctrl+RightDrag') 'global input applies to menus that use it'
        $ui.SaveSettingsBtn.RaiseEvent((New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
        & $check (Test-Path -LiteralPath $Script:Paths.Settings) 'Settings.json saved'
        $ui.ResetSettingsBtn.RaiseEvent((New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
        & $check ($Script:WB.Resolved.MoveGesture -eq 'RightDrag') 'reset'
        $ui.LoadSettingsBtn.RaiseEvent((New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
        & $check ($Script:WB.Resolved.MoveGesture -eq 'Ctrl+RightDrag') 'load'
        $ui.ResetSettingsBtn.RaiseEvent((New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent)))

        # Try the preview menu.
        Import-WbPreset (Get-PieMenuPreset -Name 'Edit')
        $pie = $Script:WB.Pie
        $pie.InjectOnly = $true
        Show-PieMenu -Menu $pie -Target $ui.PreviewArea -At ([System.Windows.Point]::new(200, 160))
        & $pump
        $pt = Get-PieMenuPoint -Menu $pie -Path 'Paste'
        Invoke-PiePointer -Menu $pie -Action Down -X $pt.X -Y $pt.Y -Button Left
        Invoke-PiePointer -Menu $pie -Action Up -X $pt.X -Y $pt.Y -Button Left
        & $pump
        & $check ($ui.ResultText.Text -like 'Command Paste*') "preview result: $($ui.ResultText.Text)"

        # Save and delete a user preset.
        $ui.SavePresetBtn.RaiseEvent((New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
        $saved = @($ui.PresetList.Items | Where-Object { $_.Tag -and $_.Tag.Source -eq 'User' })
        & $check ($saved.Count -eq 1) 'saved preset appears in the gallery'
        if ($saved.Count) {
            $ui.PresetList.SelectedItem = $saved[0]
            & $pump
            $ui.DeletePresetBtn.RaiseEvent((New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
            & $check (@($ui.PresetList.Items | Where-Object { $_.Tag -and $_.Tag.Source -eq 'User' }).Count -eq 0) 'user preset deleted'
        }
        & $check ($Script:WB.Errors.Count -eq 0) ("workbench errors: " + (($Script:WB.Errors | ForEach-Object { $_.Exception.Message }) -join '; '))
    }
    catch { [void]$errors.Add("exception: $($_.Exception.Message) [line $($_.InvocationInfo.ScriptLineNumber)]") }
    finally {
        try { if ($Script:WB.Pie) { Hide-PieMenu -Menu $Script:WB.Pie } } catch { }
        $Script:Win.Close()
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
        if ($Script:Paths.UserData -like '*piemenu-wb-*') { Remove-Item -LiteralPath $Script:Paths.UserData -Recurse -Force -ErrorAction SilentlyContinue }
    }
    $ver = $PSVersionTable.PSVersion.ToString()
    $summary = ($counts.GetEnumerator() | ForEach-Object { '{0}={1}' -f $_.Key.ToLowerInvariant(), $_.Value }) -join ' '
    if ($errors.Count -eq 0) { Write-Host "WORKBENCH SELFTEST OK $summary errors=0 (PowerShell $ver)" -ForegroundColor Green; exit 0 }
    foreach ($e in $errors) { Write-Host "FAIL  $e" -ForegroundColor Red }
    Write-Host "WORKBENCH SELFTEST FAILED $summary errors=$($errors.Count) (PowerShell $ver)" -ForegroundColor Red
    exit 1
}

[void]$Script:Win.ShowDialog()
