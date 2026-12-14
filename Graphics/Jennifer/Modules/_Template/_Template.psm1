# _Template.psm1 - minimal Jennifer's Funbench work area plugin. Copy this folder, rename folder + file, and edit.
# Contract:
#   Get-FunbenchPlugin                -> @{ Name; DisplayName; Description; Views; DefaultView; Settings = @( @{ Name; Label; Type = Choice|String|Int|Bool|Path; Default; Choices; Description } ) }
#   New-FunbenchContent -Context $ctx -> a WPF UIElement
# Useful $ctx members: Settings (effective values, incl. View), Theme, Actions, Labels, Log, Status, RunAsync, CancelAsync,
#   Confirm, Style, Bind, Tip, SaveSetting, Rebuild, SetView, SelfTest, DataRoot, RebuildOnThemeChange.
# Screen tips: & $ctx.Tip $element 'Title' 'Body'  (themed, rounded). A plain string ToolTip = 'Title|Body' is converted too.
#   Shelf button tips: $ctx.Labels['Go.Tip'] = 'What Go does in this view'.
# Keep state in $script: variables (module scope). Do not use .GetNewClosure() on action scriptblocks.

$script:Ctx = $null
$script:Clicks = 0

function Get-FunbenchPlugin {
    @{
        Name        = '_Template'
        DisplayName = 'Template (sample)'
        Description = 'A tiny example plugin that shows how the work area contract works.'
        Views       = @('Hello', 'Counter')
        DefaultView = 'Hello'
        Settings    = @(
            @{ Name = 'Greeting'; Label = 'Greeting'; Type = 'String'; Default = 'Hello from a plugin!' }
            @{ Name = 'Step'; Label = 'Counter step'; Type = 'Int'; Default = 1 }
        )
    }
}

function New-FunbenchContent {
    param([Parameter(Mandatory)][hashtable]$Context)
    $script:Ctx = $Context
    $sp = New-Object System.Windows.Controls.StackPanel
    $sp.Margin = '16'
    $title = New-Object System.Windows.Controls.TextBlock
    $title.FontSize = 26; $title.FontWeight = 'Black'
    & $Context.Bind $title ([System.Windows.Controls.TextBlock]::ForegroundProperty) 'AccentBrush'
    $null = $sp.Children.Add($title)
    $script:Body = New-Object System.Windows.Controls.TextBlock
    $script:Body.FontSize = 16; $script:Body.TextWrapping = 'Wrap'; $script:Body.Margin = '0,10'
    $null = $sp.Children.Add($script:Body)
    $tb = New-Object System.Windows.Controls.TextBox
    $tb.Text = 'Themed textbox'; $tb.Width = 240; $tb.HorizontalAlignment = 'Left'
    & $Context.Tip $tb 'Themed textbox' 'Plugins get the theme styles for free. Type anything here.'
    $null = $sp.Children.Add($tb)
    $cb = New-Object System.Windows.Controls.ComboBox
    $cb.ItemsSource = @('Themed', 'dropdown', 'control'); $cb.SelectedIndex = 0; $cb.Width = 240; $cb.HorizontalAlignment = 'Left'
    $cb.ToolTip = 'Themed dropdown|A string tip in Title|Body form becomes a rich screen tip.'
    $null = $sp.Children.Add($cb)

    if ($Context.Settings.View -eq 'Counter') {
        $title.Text = 'Counter'
        $script:Body.Text = "Clicks: $script:Clicks"
        $Context.Labels.Go = '+'; $Context.Labels.Stop = 'Reset'
        $Context.Labels['Go.Tip'] = 'Add the counter step.'; $Context.Labels['Stop.Tip'] = 'Set the counter back to zero.'
        $Context.Actions.Go = { $script:Clicks += [int]$script:Ctx.Settings.Step; $script:Body.Text = "Clicks: $script:Clicks" }
        $Context.Actions.Stop = { $script:Clicks = 0; $script:Body.Text = 'Clicks: 0' }
    } else {
        $title.Text = 'Hello!'
        $script:Body.Text = [string]$Context.Settings.Greeting
        $Context.Labels.OK = 'Say hi'; $Context.Labels.P1 = 'Slow job'
        $Context.Actions.OK = { & $script:Ctx.Log "Hi! Theme is $($script:Ctx.ThemeName)." }
        $Context.Actions.P1 = {
            # Background work: the scriptblock runs in its own runspace and gets ($A, $Sync).
            $null = & $script:Ctx.RunAsync {
                param($A, $Sync)
                for ($i = 1; $i -le 5 -and -not $Sync.Cancel; $i++) { $Sync.Message = "Working $i/5"; Start-Sleep -Milliseconds 100 }
                "done after $i steps"
            } @{} { param($result, $sync) & $script:Ctx.Log "Slow job: $result" }
        }
    }
    return $sp
}

Export-ModuleMember -Function Get-FunbenchPlugin, New-FunbenchContent
