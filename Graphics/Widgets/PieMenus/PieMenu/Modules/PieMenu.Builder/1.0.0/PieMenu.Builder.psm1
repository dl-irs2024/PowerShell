#requires -Version 5.1
<#
    PieMenu.Builder
    Code panes (syntax colors, a line-number gutter that is never copied, - % + zoom) and code
    generation: commented XAML plus PowerShell 5.1 or 7.x for a configured pie menu, either importing
    the pinned modules or embedding them (Standalone).

    The code pane is lifted from the PowerShell Animations workbench (New-CodePane, Set-CodeView,
    Set-CodeZoom, Get-PsTokenBrush, Add-CodeRun). Rules as in the other PieMenu modules: 5.1 syntax,
    ASCII only, no classes, handlers take their context from $sender.Tag.
#>
Set-StrictMode -Version 2.0
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

$Script:XamlRx = '(?<c><!--[\s\S]*?-->)|(?<b></?)(?<n>[\w:.]+)|(?<a>[\w:.]+)(?=\s*=)|(?<v>"[^"]*")|(?<e>/?>)'
$Script:CodeColors = @{}
foreach ($kv in @{ Comment = '#008000'; Var = '#001080'; Str = '#A31515'; Num = '#098658'; Param = '#0070C1'; Kw = '#0000FF'
                   Cmd = '#795E26'; Type = '#267F99'; Op = '#666666'; Tag = '#0000FF'; Elem = '#A31515'; Attr = '#E50000'; Val = '#0000FF' }.GetEnumerator()) {
    $b = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.ColorConverter]::ConvertFromString($kv.Value))
    $b.Freeze()
    $Script:CodeColors[$kv.Key] = $b
}
$Script:ZoomSteps = @(8, 9, 10, 11, 12, 13, 14, 16, 18, 20, 24, 28)
$Script:BaseFontSize = 12.0

# Visual settings that generated XAML exposes as PieMenu.<Key> resources (colors and fonts are added by type).
$Script:ResourceNumbers = @('Diameter', 'HubRadius', 'FontSize', 'IconSize', 'GapDegrees', 'ExplodeOffset', 'BorderThickness', 'GlowRadius',
    'HubStrokeThickness', 'MenuOpacity', 'WedgeOpacity', 'HoverOpacity', 'SelectionOpacity', 'DimOpacity', 'GradientStrength')

function Get-PieMenuBuilderVersion {
    <# .SYNOPSIS Version of the loaded PieMenu.Builder. #>
    $m = $ExecutionContext.SessionState.Module
    if ($m -and $m.Version -and $m.Version.Major -gt 0) { return $m.Version.ToString() }
    return '0.0'
}

function New-PieBuilderBrush {
    param([string]$Color)
    $b = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.ColorConverter]::ConvertFromString($Color))
    $b.Freeze()
    return $b
}

# ---- Code panes -----------------------------------------------------------------------------------

function Get-PiePsTokenBrush {
    param($Token)
    $c = $Script:CodeColors
    switch ([string]$Token.Kind) {
        'Comment' { return $c.Comment }
        { $_ -eq 'Variable' -or $_ -eq 'SplattedVariable' } { return $c.Var }
        { @('StringLiteral', 'StringExpandable', 'HereStringLiteral', 'HereStringExpandable') -contains $_ } { return $c.Str }
        'Number' { return $c.Num }
        'Parameter' { return $c.Param }
    }
    $f = [int]$Token.TokenFlags
    $tf = [System.Management.Automation.Language.TokenFlags]
    if ($f -band [int]$tf::CommandName) { return $c.Cmd }
    if ($f -band [int]$tf::Keyword) { return $c.Kw }
    if ($f -band [int]$tf::TypeName) { return $c.Type }
    if ($f -band ([int]$tf::BinaryOperator -bor [int]$tf::UnaryOperator -bor [int]$tf::AssignmentOperator)) { return $c.Op }
    return $null
}

function Add-PieCodeRun {
    param($Runs, [string]$Text, $Brush)
    if (-not $Text) { return }
    if ($Runs.Count -gt 0) {
        $last = $Runs[$Runs.Count - 1]
        if ([object]::ReferenceEquals($last.B, $Brush) -or $Text.Trim().Length -eq 0) { [void]$last.T.Append($Text); return }
    }
    $Runs.Add(@{ T = (New-Object System.Text.StringBuilder -ArgumentList $Text); B = $Brush })
}

function New-PieCodePane {
    <#
    .SYNOPSIS A read-only code view: title with - % + zoom buttons, a line-number gutter and a RichTextBox.
    .DESCRIPTION
        The line numbers live in a separate gutter, so selecting and copying the code never includes them.
        Ctrl+Wheel zooms too. Returns a pane table; put .Root into the window.
    #>
    [CmdletBinding()]
    param([string]$Title = 'Code', [string]$Tip = '', [System.Windows.Style]$ButtonStyle)
    $root = New-Object System.Windows.Controls.Border
    $root.BorderBrush = New-PieBuilderBrush '#CFCFC8'
    $root.BorderThickness = [System.Windows.Thickness]::new(1)
    $root.Background = New-PieBuilderBrush '#FBFAF5'
    $dock = New-Object System.Windows.Controls.DockPanel
    $root.Child = $dock
    $head = New-Object System.Windows.Controls.Border
    $head.Background = New-PieBuilderBrush '#ECEAE2'
    $head.Padding = [System.Windows.Thickness]::new(6, 2, 6, 2)
    if ($Tip) { $head.ToolTip = $Tip }
    [System.Windows.Controls.DockPanel]::SetDock($head, [System.Windows.Controls.Dock]::Top)
    $hd = New-Object System.Windows.Controls.DockPanel
    $head.Child = $hd
    $pane = @{ Root = $root; Text = $null; Lang = 'text'; Box = $null; Gutter = $null; ZoomText = $null; Head = $null }
    $btns = New-Object System.Windows.Controls.StackPanel
    $btns.Orientation = [System.Windows.Controls.Orientation]::Horizontal
    [System.Windows.Controls.DockPanel]::SetDock($btns, [System.Windows.Controls.Dock]::Right)
    $mk = {
        param([string]$Content, [string]$ButtonTip, [int]$Direction)
        $b = New-Object System.Windows.Controls.Button
        $b.Content = $Content; $b.Width = 22; $b.Height = 20; $b.MinWidth = 22
        $b.Padding = [System.Windows.Thickness]::new(0); $b.ToolTip = $ButtonTip
        if ($ButtonStyle) { $b.Style = $ButtonStyle }
        else { $b.Background = New-PieBuilderBrush '#D5D0EA'; $b.BorderBrush = New-PieBuilderBrush '#B8B2D6' }
        $b.Tag = @{ Pane = $pane; Direction = $Direction }
        $b.Add_Click({ param($sender, $e) Set-PieCodePaneZoom -Pane $sender.Tag.Pane -Direction $sender.Tag.Direction })
        $b
    }
    $minus = & $mk '-' 'Zoom out (Ctrl+Wheel)' -1
    $plus = & $mk '+' 'Zoom in (Ctrl+Wheel)' 1
    $pct = New-Object System.Windows.Controls.TextBlock
    $pct.Text = '100%'; $pct.Width = 44
    $pct.TextAlignment = [System.Windows.TextAlignment]::Center
    $pct.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
    $pct.Cursor = [System.Windows.Input.Cursors]::Hand
    $pct.ToolTip = 'Click to reset the zoom to 100%'
    $pct.Tag = $pane
    $pct.Add_MouseLeftButtonUp({ param($sender, $e) Set-PieCodePaneZoom -Pane $sender.Tag -Direction 0 })
    $pane.ZoomText = $pct
    [void]$btns.Children.Add($minus); [void]$btns.Children.Add($pct); [void]$btns.Children.Add($plus)
    [void]$hd.Children.Add($btns)
    $tb = New-Object System.Windows.Controls.TextBlock
    $tb.Text = $Title
    $tb.FontWeight = [System.Windows.FontWeights]::SemiBold
    $tb.TextTrimming = [System.Windows.TextTrimming]::CharacterEllipsis
    $tb.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
    [void]$hd.Children.Add($tb)
    $pane.Head = $tb
    [void]$dock.Children.Add($head)
    $grid = New-Object System.Windows.Controls.Grid
    $c0 = New-Object System.Windows.Controls.ColumnDefinition
    $c0.Width = [System.Windows.GridLength]::Auto
    $c1 = New-Object System.Windows.Controls.ColumnDefinition
    $c1.Width = [System.Windows.GridLength]::new(1, [System.Windows.GridUnitType]::Star)
    $grid.ColumnDefinitions.Add($c0); $grid.ColumnDefinitions.Add($c1)
    $gb = New-Object System.Windows.Controls.Border
    $gb.Background = New-PieBuilderBrush '#F0EEE6'
    $gb.ClipToBounds = $true
    $gb.Width = 28
    $gt = New-Object System.Windows.Controls.TextBlock
    $gt.FontFamily = New-Object System.Windows.Media.FontFamily 'Consolas'
    $gt.FontSize = $Script:BaseFontSize
    $gt.Foreground = New-PieBuilderBrush '#9A9A92'
    $gt.TextAlignment = [System.Windows.TextAlignment]::Right
    $gt.Padding = [System.Windows.Thickness]::new(0, 4, 6, 0)
    $gt.VerticalAlignment = [System.Windows.VerticalAlignment]::Top
    $gt.LineStackingStrategy = [System.Windows.LineStackingStrategy]::BlockLineHeight
    $gt.RenderTransform = New-Object System.Windows.Media.TranslateTransform
    $gt.IsHitTestVisible = $false
    $gb.Child = $gt
    [void]$grid.Children.Add($gb)
    $rtb = New-Object System.Windows.Controls.RichTextBox
    $rtb.IsReadOnly = $true
    $rtb.IsReadOnlyCaretVisible = $false
    $rtb.BorderThickness = [System.Windows.Thickness]::new(0)
    $rtb.Background = New-PieBuilderBrush '#FBFAF5'
    $rtb.FontFamily = New-Object System.Windows.Media.FontFamily 'Consolas'
    $rtb.FontSize = $Script:BaseFontSize
    $rtb.HorizontalScrollBarVisibility = [System.Windows.Controls.ScrollBarVisibility]::Auto
    $rtb.VerticalScrollBarVisibility = [System.Windows.Controls.ScrollBarVisibility]::Auto
    [System.Windows.Controls.Grid]::SetColumn($rtb, 1)
    [void]$grid.Children.Add($rtb)
    [void]$dock.Children.Add($grid)
    $pane.Box = $rtb
    $pane.Gutter = $gt
    $rtb.Tag = $pane
    $rtb.AddHandler([System.Windows.Controls.ScrollViewer]::ScrollChangedEvent, [System.Windows.Controls.ScrollChangedEventHandler] {
        param($sender, $e)
        $sender.Tag.Gutter.RenderTransform.Y = - $e.VerticalOffset
    })
    $rtb.Add_PreviewMouseWheel({
        param($sender, $e)
        if ([System.Windows.Input.Keyboard]::Modifiers -band [System.Windows.Input.ModifierKeys]::Control) {
            $d = 1
            if ($e.Delta -lt 0) { $d = -1 }
            Set-PieCodePaneZoom -Pane $sender.Tag -Direction $d
            $e.Handled = $true
        }
    })
    return $pane
}

function Set-PieCodePaneText {
    <# .SYNOPSIS Shows text in a code pane with colors: Language ps (tokenizer), xaml (regex) or text. #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Pane, [AllowEmptyString()][string]$Text, [ValidateSet('ps', 'xaml', 'text')][string]$Language = 'text')
    $Text = $Text -replace "`r`n", "`n"
    $Pane.Text = $Text
    $Pane.Lang = $Language
    $rtb = $Pane.Box
    $segs = New-Object System.Collections.Generic.List[object]
    $c = $Script:CodeColors
    if ($Language -eq 'ps') {
        $tk = $null; $er = $null
        [void][System.Management.Automation.Language.Parser]::ParseInput($Text, [ref]$tk, [ref]$er)
        foreach ($t in $tk) {
            $br = Get-PiePsTokenBrush $t
            if ($br) { $segs.Add(@($t.Extent.StartOffset, $t.Extent.EndOffset, $br)) }
        }
    }
    elseif ($Language -eq 'xaml') {
        foreach ($m in [regex]::Matches($Text, $Script:XamlRx)) {
            $g = $m.Groups
            if ($g['c'].Success) { $segs.Add(@($m.Index, ($m.Index + $m.Length), $c.Comment)) }
            elseif ($g['b'].Success) {
                $segs.Add(@($g['b'].Index, ($g['b'].Index + $g['b'].Length), $c.Tag))
                $segs.Add(@($g['n'].Index, ($g['n'].Index + $g['n'].Length), $c.Elem))
            }
            elseif ($g['a'].Success) { $segs.Add(@($m.Index, ($m.Index + $m.Length), $c.Attr)) }
            elseif ($g['v'].Success) { $segs.Add(@($m.Index, ($m.Index + $m.Length), $c.Val)) }
            elseif ($g['e'].Success) { $segs.Add(@($m.Index, ($m.Index + $m.Length), $c.Tag)) }
        }
    }
    $runs = New-Object System.Collections.Generic.List[object]
    $pos = 0
    foreach ($s in $segs) {
        if ($s[0] -lt $pos -or $s[1] -le $s[0]) { continue }
        if ($s[0] -gt $pos) { Add-PieCodeRun $runs $Text.Substring($pos, $s[0] - $pos) $null }
        Add-PieCodeRun $runs $Text.Substring($s[0], $s[1] - $s[0]) $s[2]
        $pos = $s[1]
    }
    if ($pos -lt $Text.Length) { Add-PieCodeRun $runs $Text.Substring($pos) $null }

    $doc = New-Object System.Windows.Documents.FlowDocument
    $doc.FontFamily = $rtb.FontFamily
    $doc.FontSize = $rtb.FontSize
    $doc.PagePadding = [System.Windows.Thickness]::new(6, 4, 6, 4)
    $para = New-Object System.Windows.Documents.Paragraph
    $para.Margin = [System.Windows.Thickness]::new(0)
    $lh = [Math]::Round($rtb.FontSize * 1.4, 2)
    $para.LineHeight = $lh
    $para.LineStackingStrategy = [System.Windows.LineStackingStrategy]::BlockLineHeight
    foreach ($r in $runs) {
        $parts = $r.T.ToString() -split "`n"
        for ($i = 0; $i -lt $parts.Count; $i++) {
            if ($i -gt 0) { $para.Inlines.Add((New-Object System.Windows.Documents.LineBreak)) }
            if (-not $parts[$i]) { continue }
            $run = New-Object System.Windows.Documents.Run ($parts[$i])
            if ($r.B) { $run.Foreground = $r.B }
            $para.Inlines.Add($run)
        }
    }
    $lines = @($Text -split "`n")
    $max = ($lines | Measure-Object -Property Length -Maximum).Maximum
    if (-not $max) { $max = 0 }
    $doc.PageWidth = [Math]::Max(300, [double]$max * $rtb.FontSize * 0.6 + 40)
    [void]$doc.Blocks.Add($para)
    $rtb.Document = $doc
    $g = $Pane.Gutter
    $g.FontSize = $rtb.FontSize
    $g.LineHeight = $lh
    $g.Text = (1..$lines.Count) -join "`n"
    $g.Parent.Width = [Math]::Max(28, ([string]$lines.Count).Length * $rtb.FontSize * 0.62 + 14)
}

function Set-PieCodePaneZoom {
    <# .SYNOPSIS Zooms a code pane one step in (1) or out (-1), or back to 100% (0); clamps at 8 and 28 points. #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Pane, [int]$Direction = 0)
    $cur = [double]$Pane.Box.FontSize
    if ($Direction -eq 0) { $new = $Script:BaseFontSize }
    elseif ($Direction -gt 0) { $new = $Script:ZoomSteps | Where-Object { $_ -gt $cur } | Select-Object -First 1 }
    else { $new = $Script:ZoomSteps | Where-Object { $_ -lt $cur } | Select-Object -Last 1 }
    if ($null -eq $new) { return }
    $Pane.Box.FontSize = [double]$new
    $Pane.ZoomText.Text = ('{0:P0}' -f ($new / $Script:BaseFontSize)).Replace(' ', '')
    if ($null -ne $Pane.Text) { Set-PieCodePaneText -Pane $Pane -Text $Pane.Text -Language $Pane.Lang }
}

function Get-PieCodePaneText {
    <# .SYNOPSIS The text a user gets when copying the whole pane (no line numbers). #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Pane)
    $d = $Pane.Box.Document
    $tr = New-Object System.Windows.Documents.TextRange ($d.ContentStart, $d.ContentEnd)
    return ($tr.Text -replace "`r`n", "`n").TrimEnd("`n")
}

function Copy-PieText {
    <# .SYNOPSIS Puts text on the clipboard, retrying while another program holds it. #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Text)
    for ($i = 0; $i -lt 5; $i++) {
        try { [System.Windows.Clipboard]::SetText($Text); return $true }
        catch { Start-Sleep -Milliseconds 60 }
    }
    return $false
}

# ---- Code generation helpers ------------------------------------------------------------------------

function ConvertTo-PieXmlText {
    param([AllowEmptyString()][string]$Text)
    return $Text.Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;').Replace('"', '&quot;')
}

function ConvertTo-PieXmlComment {
    param([AllowEmptyString()][string]$Text)
    $t = $Text
    while ($t.Contains('--')) { $t = $t.Replace('--', '- -') }
    return "<!-- $t -->"
}

function ConvertTo-PieAsciiXml {
    # Replaces non-ASCII characters with XML character references so the XAML stays ASCII.
    param([AllowEmptyString()][string]$Xml)
    $sb = New-Object System.Text.StringBuilder
    $i = 0
    while ($i -lt $Xml.Length) {
        $ch = $Xml[$i]
        if ([int]$ch -lt 128) { [void]$sb.Append($ch); $i++; continue }
        $code = [int]$ch
        $len = 1
        if ([char]::IsHighSurrogate($ch) -and $i + 1 -lt $Xml.Length) { $code = [char]::ConvertToUtf32($ch, $Xml[$i + 1]); $len = 2 }
        [void]$sb.Append('&#x' + $code.ToString('X') + ';')
        $i += $len
    }
    return $sb.ToString()
}

function Get-PieCodegenKeys {
    <#
        Keys the generated settings list, in schema order. All: every run-time setting. Changed: bundle
        names that differ from the defaults, plus keys that differ from what those bundles give.
    #>
    param([hashtable]$Resolved, [string]$Comments)
    $schema = @(Get-PieMenuSchema -Kind Settings | Where-Object { -not ($_.ContainsKey('Scope') -and $_.Scope -eq 'Codegen') })
    if ($Comments -eq 'All') { return @($schema | ForEach-Object { [string]$_.Key }) }
    $defaults = Get-PieMenuDefaultSettings
    $bundleLayer = @{}
    foreach ($e in $schema) {
        if ($e.ContainsKey('Bundle') -and -not (Test-PieSameValue $Resolved[$e.Key] $defaults[$e.Key])) { $bundleLayer[$e.Key] = $Resolved[$e.Key] }
    }
    $baseline = Merge-PieMenuSettings $bundleLayer
    $out = New-Object System.Collections.ArrayList
    foreach ($e in $schema) {
        $k = [string]$e.Key
        if ($k -eq 'Name') { [void]$out.Add($k); continue }
        if ($e.ContainsKey('Bundle')) { if ($bundleLayer.ContainsKey($k)) { [void]$out.Add($k) }; continue }
        if ($k -eq 'PaletteColors' -and $bundleLayer.ContainsKey('Palette') -and (Test-PieSameValue $Resolved[$k] $baseline[$k])) { continue }
        if (-not (Test-PieSameValue $Resolved[$k] $baseline[$k])) { [void]$out.Add($k) }
    }
    return @($out)
}

function Format-PieItemCode {
    # PowerShell source lines for item tables, one item per line, nested Children indented.
    param([object[]]$Items, [string]$Engine, [int]$Indent, [string]$Comments, $Model)
    $pad = ' ' * $Indent
    $lines = New-Object System.Collections.ArrayList
    foreach ($it in $Items) {
        $parts = New-Object System.Collections.ArrayList
        foreach ($k in $it.Keys) {
            if ($k -eq 'Children') { continue }
            [void]$parts.Add(('{0} = {1}' -f $k, (ConvertTo-PieMenuLiteral -Value $it[$k] -Engine $Engine)))
        }
        if ($Comments -eq 'All') {
            $label = [string]$it.Id
            if ($it.Contains('Label')) { $label = [string]$it.Label }
            $kind = 'Command'
            if ($it.Contains('Kind')) { $kind = [string]$it.Kind }
            elseif ($it.Contains('Children')) { $kind = 'Submenu' }
            elseif ($it.Contains('Group')) { $kind = 'Radio' }
            $note = "$pad# $label ($kind)"
            if ($it.Contains('Hint') -and $it.Hint) { $note += ': ' + [string]$it.Hint }
            if ($note -match '[^\x20-\x7E]') { $note = "$pad# $($it.Id) ($kind)" }
            [void]$lines.Add($note)
        }
        if ($it.Contains('Children') -and @($it.Children).Count -gt 0) {
            [void]$lines.Add("$pad@{ " + ($parts -join '; ') + '; Children = @(')
            foreach ($l in (Format-PieItemCode -Items @($it.Children) -Engine $Engine -Indent ($Indent + 4) -Comments $Comments)) { [void]$lines.Add($l) }
            [void]$lines.Add("$pad) }")
        }
        else { [void]$lines.Add("$pad@{ " + ($parts -join '; ') + ' }') }
    }
    return @($lines)
}

function Get-PieModuleSource {
    # Module source for Standalone output, without #requires lines; refuses text that would end a here-string.
    param([string]$Name)
    $m = @(Get-Module -Name $Name)
    if ($m.Count -eq 0) { throw "Module $Name is not loaded; Standalone output embeds the loaded version." }
    $text = [IO.File]::ReadAllText((Join-Path $m[0].ModuleBase "$Name.psm1"))
    $text = ($text -split "`r?`n" | Where-Object { $_ -notmatch '^\s*#requires' }) -join "`r`n"
    if ($text -match "(?m)^'@") { throw "$Name source contains a line starting with '@ and cannot be embedded." }
    return $text
}

# ---- XAML ---------------------------------------------------------------------------------------------

function New-PieMenuXaml {
    param([hashtable]$Resolved, [string]$Comments, [bool]$Snapshot, $Menu, [string]$Version, [string]$Date)
    $sb = New-Object System.Text.StringBuilder
    $w = { param([string]$Line) [void]$sb.Append($Line).Append("`r`n") }
    $all = ($Comments -eq 'All')
    $name = ConvertTo-PieXmlText ([string]$Resolved.Name)
    $schema = @{}
    foreach ($e in (Get-PieMenuSchema -Kind Settings)) { $schema[$e.Key] = $e }
    $defaults = Get-PieMenuDefaultSettings
    & $w (ConvertTo-PieXmlComment "$name - window and pie menu resources. Generated by PieMenu.Builder $Version on $Date.")
    & $w (ConvertTo-PieXmlComment 'PieMenu.Wpf reads every resource named PieMenu.<Setting> (New-PieMenu -Resources $window.Resources) and lets it override the PowerShell settings, so the look can be edited here.')
    & $w ('<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"')
    & $w ('        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"')
    & $w ('        xmlns:sys="clr-namespace:System;assembly=mscorlib"')
    & $w ('        Title="{0}" Width="{1}" Height="{2}" Background="#E8EFF5"' -f $name, [int]$Resolved.WindowWidth, [int]$Resolved.WindowHeight)
    & $w ('        FontFamily="Segoe UI" FontSize="12" WindowStartupLocation="CenterScreen">')
    & $w '    <Window.Resources>'
    $count = 0
    foreach ($e in (Get-PieMenuSchema -Kind Settings)) {
        $k = [string]$e.Key
        $isColor = ($e.Type -eq 'color')
        $isFont = ($e.Type -eq 'font')
        $isNum = ($Script:ResourceNumbers -contains $k)
        if (-not ($isColor -or $isFont -or $isNum)) { continue }
        $v = $Resolved[$k]
        if (-not $all -and (Test-PieSameValue $v $defaults[$k])) { continue }
        if ($all) { & $w ('        ' + (ConvertTo-PieXmlComment ([string]$e.Tip))) }
        if ($isColor) {
            $c = [string]$v
            if ($c -eq 'Auto') { & $w ('        ' + (ConvertTo-PieXmlComment "PieMenu.$k is Auto (derived from each wedge's color), so it is set in the PowerShell settings.")); continue }
            if ($c -match '^SystemColors\.([A-Za-z]+)$') { & $w ('        <SolidColorBrush x:Key="PieMenu.{0}" Color="{{x:Static SystemColors.{1}Color}}"/>' -f $k, $Matches[1]) }
            else { & $w ('        <SolidColorBrush x:Key="PieMenu.{0}" Color="{1}"/>' -f $k, (ConvertTo-PieXmlText $c)) }
        }
        elseif ($isFont) { & $w ('        <FontFamily x:Key="PieMenu.{0}">{1}</FontFamily>' -f $k, (ConvertTo-PieXmlText ([string]$v))) }
        else { & $w ('        <sys:Double x:Key="PieMenu.{0}">{1}</sys:Double>' -f $k, ([double]$v).ToString('R', [System.Globalization.CultureInfo]::InvariantCulture)) }
        $count++
    }
    if ($count -eq 0) { & $w ('        ' + (ConvertTo-PieXmlComment 'No look settings differ from the defaults.')) }
    & $w '    </Window.Resources>'
    & $w '    <Grid>'
    & $w '        <Grid.RowDefinitions>'
    & $w '            <RowDefinition Height="Auto"/>'
    & $w '            <RowDefinition Height="*"/>'
    & $w '            <RowDefinition Height="Auto"/>'
    & $w '        </Grid.RowDefinitions>'
    $hint = 'Right-click the dark area to open the pie menu.'
    $og = ConvertFrom-PieGesture ([string]$Resolved.OpenGesture)
    if ($og -and -not $og.None) {
        # 'RightClick' reads as 'Right-click', 'Ctrl+MiddleClick' as 'Ctrl+middle-click'.
        $g = ($og.Text -replace '(Left|Right|Middle|X1|X2)(Click|DoubleClick|Press|Hold)$', '$1-$2').ToLowerInvariant()
        $hint = $g.Substring(0, 1).ToUpperInvariant() + $g.Substring(1) + ' the dark area to open the pie menu.'
    }
    & $w ('        <TextBlock Grid.Row="0" Margin="12,10,12,0" Text="{0}"/>' -f (ConvertTo-PieXmlText $hint))
    if ($all) { & $w ('        ' + (ConvertTo-PieXmlComment 'The pie menu opens on this element (Register-PieMenu -Target). Use any element of your own instead.')) }
    & $w '        <Border x:Name="PieTarget" Grid.Row="1" Margin="12" Background="#111F2E" CornerRadius="6">'
    if ($Snapshot -and $Menu) {
        $visual = Get-PieMenuVisual -Menu $Menu
        $snap = [System.Windows.Markup.XamlWriter]::Save($visual)
        & $w ('            ' + (ConvertTo-PieXmlComment 'Static picture of the pie for designers; the live menu opens on demand. Delete it if not needed.'))
        & $w '            <Viewbox x:Name="PieSnapshot" Width="180" Height="180" HorizontalAlignment="Right" VerticalAlignment="Top" Margin="12" IsHitTestVisible="False" Opacity="0.9">'
        & $w ('                ' + $snap)
        & $w '            </Viewbox>'
    }
    & $w '        </Border>'
    & $w '        <TextBlock x:Name="StatusText" Grid.Row="2" Margin="12,0,12,10" Text="Ready." FontFamily="Consolas"/>'
    & $w '    </Grid>'
    & $w '</Window>'
    return (ConvertTo-PieAsciiXml $sb.ToString())
}

# ---- PowerShell ---------------------------------------------------------------------------------------

function New-PieMenuPs {
    param([object[]]$ItemData, $Model, [hashtable]$Resolved, [string]$Mode, [string]$Engine, [string]$Comments, [string]$ModulesPath, [hashtable]$Versions)
    $sb = New-Object System.Text.StringBuilder
    $w = { param([string]$Line) [void]$sb.Append($Line).Append("`r`n") }
    $all = ($Comments -eq 'All')
    $lit = { param($V) ConvertTo-PieMenuLiteral -Value $V -Engine $Engine }

    if ($all) {
        & $w '# This part expects $window (the window loaded from the XAML), $target (the element the menu opens on)'
        & $w '# and $status (a TextBlock for messages); the runnable script sets all three before it.'
    }
    if ($Mode -eq 'Module') {
        & $w '#region PieMenu modules (pinned versions)'
        if ($all) {
            & $w '# Load exactly the versions this code was generated with, so a newer PieMenu version cannot break it.'
            & $w '# $PieMenuModules is the folder that holds PieMenu.Core\<version>, PieMenu.Wpf\<version>, ...'
            & $w '# Change it after copying the modules elsewhere, or leave it empty when they are installed in $env:PSModulePath.'
        }
        & $w ('$PieMenuModules = {0}' -f (& $lit $ModulesPath))
        & $w 'if ($PieMenuModules -and (Test-Path -LiteralPath $PieMenuModules)) {'
        & $w '    $env:PSModulePath = $PieMenuModules + [IO.Path]::PathSeparator + $env:PSModulePath'
        & $w '}'
        & $w ('Import-Module -Name PieMenu.Core -RequiredVersion {0} -ErrorAction Stop' -f $Versions['PieMenu.Core'])
        & $w ('Import-Module -Name PieMenu.Wpf -RequiredVersion {0} -ErrorAction Stop' -f $Versions['PieMenu.Wpf'])
        & $w '#endregion'
    }
    else {
        & $w ('#region PieMenu modules (embedded: PieMenu.Core {0}, PieMenu.Wpf {1})' -f $Versions['PieMenu.Core'], $Versions['PieMenu.Wpf'])
        if ($all) {
            & $w '# Standalone: the module source and its data are embedded, so this script needs no other files.'
            & $w '# Module output (the default) stays smaller and can move to a newer pinned version later.'
        }
        & $w '$pieMenuCoreSource = @'''
        & $w (Get-PieModuleSource 'PieMenu.Core')
        & $w '''@'
        & $w 'New-Module -Name PieMenu.Core -ScriptBlock ([scriptblock]::Create($pieMenuCoreSource)) | Import-Module -Global -Force'
        $base = (@(Get-Module -Name PieMenu.Core))[0].ModuleBase
        foreach ($d in @('Settings.Schema', 'Items.Schema', 'Themes', 'Palettes', 'Layouts')) {
            $text = [IO.File]::ReadAllText((Join-Path (Join-Path $base 'Data') "$d.psd1"))
            & $w ("Set-PieMenuData -Name '{0}' -Value (" -f $d)
            & $w $text.TrimEnd()
            & $w ')'
        }
        & $w '$pieMenuWpfSource = @'''
        & $w (Get-PieModuleSource 'PieMenu.Wpf')
        & $w '''@'
        & $w 'New-Module -Name PieMenu.Wpf -ScriptBlock ([scriptblock]::Create($pieMenuWpfSource)) | Import-Module -Global -Force'
        & $w '#endregion'
    }
    & $w ''

    # Items
    & $w '#region Pie menu items'
    if ($all) {
        & $w '# Items are hashtables (or plain strings). Id comes back as $result.Id; Path joins the Ids of nested'
        & $w '# items, for example ''Rotate/+15''. Icons are code points (''U+1F4CC''). Kinds: Command, Toggle, Radio,'
        & $w '# Submenu, Value, Label. Every property is listed in SETTINGS.md (Item properties).'
    }
    & $w '$items = @('
    foreach ($l in (Format-PieItemCode -Items $ItemData -Engine $Engine -Indent 4 -Comments $Comments)) { & $w $l }
    & $w ')'
    & $w '#endregion'
    & $w ''

    # Settings
    & $w '#region Pie menu settings'
    if ($all) {
        & $w '# One settings layer for this menu. Layout, Theme, Border, FontPreset and Palette are bundles: they apply'
        & $w '# first and the other keys override them. Remove a line to use the default. Reference: SETTINGS.md.'
    }
    else { & $w '# Only the settings that differ from the defaults (all settings: SETTINGS.md).' }
    & $w '$settings = [ordered]@{'
    $keys = @(Get-PieCodegenKeys -Resolved $Resolved -Comments $Comments)
    $schema = @{}
    foreach ($e in (Get-PieMenuSchema -Kind Settings)) { $schema[$e.Key] = $e }
    $steps = @{}
    foreach ($st in (Get-PieMenuSchema -Kind Steps)) { $steps[$st.Key] = $st.Label }
    $lastStep = ''
    foreach ($k in $keys) {
        $e = $schema[$k]
        if ($all -and $e.Step -ne $lastStep) { & $w ('    # ---- {0} ----' -f $steps[$e.Step]); $lastStep = $e.Step }
        if ($all) { & $w ('    # ' + [string]$e.Tip) }
        & $w ('    {0} = {1}' -f $k, (& $lit $Resolved[$k]))
    }
    & $w '}'
    & $w '#endregion'
    & $w ''

    # Menu and handlers
    $nodes = @(Get-PieMenuNodes -Model $Model | Where-Object { -not $_.Synthetic })
    $commands = @($nodes | Where-Object { $_.Kind -eq 'Command' -or $_.Kind -eq 'Value' })
    $toggles = @($nodes | Where-Object { $_.Kind -eq 'Toggle' })
    $radios = @($nodes | Where-Object { $_.Kind -eq 'Radio' })
    $groups = @($radios | ForEach-Object { [string]$_.Group } | Select-Object -Unique)
    & $w '#region Pie menu and handlers'
    if ($all) {
        & $w '# Every handler receives a PieMenuResult: Id, Path, Label, Kind, Item, Items/Ids (multi-select), IsChecked,'
        & $w '# States (toggles by Path, radio groups by Group), Value, Ring, Distance (0..1 from the hub), Renderer.'
        & $w '# The standard ContextMenu renderer (Renderer = ''ContextMenu'') returns the same results.'
    }
    & $w '$pie = New-PieMenu -Items $items -Settings $settings -Resources $window.Resources -OnInvoke {'
    & $w '    param($result)'
    & $w '    $status.Text = ''{0} {1}'' -f $result.Kind, $result.Path'
    if ([string]$Resolved.SelectionMode -eq 'Multiple') {
        if ($all) { & $w '    # Multi-select: Done in the hub returns every picked item in $result.Items (Ids in $result.Ids).' }
        & $w '    if ($result.Kind -eq ''Multi'') { $status.Text = ''Picked: '' + ($result.Ids -join '', ''); return }'
    }
    if ($commands.Count -gt 0) {
        & $w '    switch ($result.Path) {'
        foreach ($n in $commands) {
            $note = [string]$n.Label
            if ($n.Hint) { $note = "$note - $($n.Hint)" }
            if ($n.Kind -eq 'Value') { $note = "$note (`$result.Value is $($n.ValueMin)..$($n.ValueMax))" }
            if ($note -match '[^\x20-\x7E]') { $note = [string]$n.Id }
            & $w ('        {0} {{ <# {1} #> }}' -f (& $lit ([string]$n.Path)), $note.Replace('#>', '# >'))
        }
        & $w '    }'
    }
    & $w '}'
    if ($toggles.Count -gt 0 -or $radios.Count -gt 0) {
        & $w '$pie.Callbacks.OnToggle = {'
        & $w '    param($result)'
        & $w '    $status.Text = ''{0} = {1}'' -f $result.Path, $result.IsChecked'
        if ($toggles.Count -gt 0) {
            & $w '    switch ($result.Path) {'
            foreach ($n in $toggles) { & $w ('        {0} {{ <# $result.IsChecked is the new state #> }}' -f (& $lit ([string]$n.Path))) }
            & $w '    }'
        }
        foreach ($g in $groups) {
            & $w ('    if ($result.Item.Group -eq {0}) {{ <# $result.States[{0}] holds the chosen Id #> }}' -f (& $lit $g))
        }
        & $w '}'
    }
    if ([string]$Resolved.Value2DMode -ne 'None') {
        if ($all) { & $w ('# Live 2D value while the {0} gesture is held ({1}); the final value arrives in OnInvoke.' -f $Resolved.ValueGesture, $Resolved.Value2DMode) }
        & $w '$pie.Callbacks.OnValue = { param($result) $status.Text = ''Value: '' + (($result.Value.GetEnumerator() | ForEach-Object { ''{0}={1}'' -f $_.Key, $_.Value }) -join '' '') }'
    }
    if ($all) { & $w ('# Opens on {0}; while it is open: {1} moves it, {2} resizes it, {3} pins it.' -f $Resolved.OpenGesture, $Resolved.MoveGesture, $Resolved.ResizeGesture, $Resolved.PinGesture) }
    & $w 'Register-PieMenu -Menu $pie -Target $target'
    & $w '#endregion'
    return $sb.ToString()
}

function Export-PieMenuCode {
    <#
    .SYNOPSIS Generates commented XAML and PowerShell (5.1 or 7.x) for a pie menu.
    .DESCRIPTION
        Returns Xaml (the window with PieMenu.<Setting> resources), Ps (the PowerShell part: modules,
        items, settings, menu and handler stubs), Script (a complete runnable .ps1 holding both) and the
        resolved Settings. -Engine, -Mode and -Comments default to the Engine, OutputMode and Comments
        settings. Module mode imports the pinned modules from -ModulesPath; Standalone embeds them.
    .EXAMPLE
        $code = Export-PieMenuCode -Items (Get-PieMenuPreset Edit).Items -Settings @{ Theme = 'Dark' } -Engine 7.x
        Set-Content -Path .\EditMenu.ps1 -Value $code.Script
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Items,
        [AllowNull()][object[]]$Settings = @(),
        [ValidateSet('', '5.1', '7.x')][string]$Engine = '',
        [ValidateSet('', 'Module', 'Standalone')][string]$Mode = '',
        [ValidateSet('', 'All', 'Changed')][string]$Comments = '',
        [string]$ModulesPath = '',
        [switch]$IncludeSnapshot,
        [string]$Date = ''
    )
    $resolved = Merge-PieMenuSettings $Settings
    if (-not $Engine) { $Engine = [string]$resolved.Engine }
    if (-not $Mode) { $Mode = [string]$resolved.OutputMode }
    if (-not $Comments) { $Comments = [string]$resolved.Comments }
    if (-not $Date) { $Date = (Get-Date).ToString('yyyy-MM-dd') }
    if (-not $ModulesPath) {
        $core = @(Get-Module -Name PieMenu.Core)
        if ($core.Count) { $ModulesPath = Split-Path -Parent (Split-Path -Parent $core[0].ModuleBase) }
    }
    $versions = @{ 'PieMenu.Core' = (Get-PieMenuCoreVersion); 'PieMenu.Wpf' = (Get-PieMenuWpfVersion); 'PieMenu.Builder' = (Get-PieMenuBuilderVersion) }
    $model = ConvertTo-PieMenuModel $Items -Name ([string]$resolved.Name)
    $itemData = @(ConvertTo-PieMenuItemData -Items $model.Items)
    $menu = $null
    if ($IncludeSnapshot -or (ConvertTo-PieBool $resolved.IncludeSnapshot)) { $menu = New-PieMenu -Model $model -Settings $Settings }
    $xaml = New-PieMenuXaml -Resolved $resolved -Comments $Comments -Snapshot ([bool]$menu) -Menu $menu -Version $versions['PieMenu.Builder'] -Date $Date
    $ps = New-PieMenuPs -ItemData $itemData -Model $model -Resolved $resolved -Mode $Mode -Engine $Engine -Comments $Comments -ModulesPath $ModulesPath -Versions $versions

    $sb = New-Object System.Text.StringBuilder
    $w = { param([string]$Line) [void]$sb.Append($Line).Append("`r`n") }
    if ($Engine -eq '7.x') { & $w '#requires -Version 7.2' } else { & $w '#requires -Version 5.1' }
    $title = [string]$resolved.Name
    $engineText = 'Windows PowerShell 5.1'
    if ($Engine -eq '7.x') { $engineText = 'PowerShell 7.2 or later' }
    & $w '<#'
    & $w ("    {0} - pie menu" -f $title)
    if ($resolved.Description) { & $w ('    ' + [string]$resolved.Description) }
    & $w ("    Generated by PieMenu.Builder {0} on {1} for {2}." -f $versions['PieMenu.Builder'], $Date, $engineText)
    & $w ("    Modules: PieMenu.Core {0}, PieMenu.Wpf {1} ({2})." -f $versions['PieMenu.Core'], $versions['PieMenu.Wpf'], $(if ($Mode -eq 'Module') { 'imported with -RequiredVersion' } else { 'embedded' }))
    & $w ("    Output: {0}. Comments: {1}." -f $Mode, $Comments)
    & $w '    Run this file as is, or paste the XAML into your window and the PowerShell part after loading it.'
    & $w '#>'
    & $w '$ErrorActionPreference = ''Stop'''
    & $w ''
    if ($Comments -eq 'All') { & $w '# WPF needs a single-threaded apartment. Both engines start in STA by default; restart in STA otherwise.' }
    & $w 'if ([System.Threading.Thread]::CurrentThread.GetApartmentState() -ne ''STA'') {'
    & $w '    & (Get-Process -Id $PID).Path -NoProfile -STA -File $PSCommandPath'
    & $w '    exit $LASTEXITCODE'
    & $w '}'
    & $w 'Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase'
    & $w ''
    & $w '#region Window (XAML)'
    & $w '$xaml = @'''
    & $w $xaml.TrimEnd()
    & $w '''@'
    & $w '$window = [System.Windows.Markup.XamlReader]::Parse($xaml)'
    & $w '$target = $window.FindName(''PieTarget'')'
    & $w '$status = $window.FindName(''StatusText'')'
    & $w '#endregion'
    & $w ''
    [void]$sb.Append($ps)
    & $w ''
    & $w '[void]$window.ShowDialog()'
    $script = $sb.ToString()
    return [ordered]@{ Xaml = $xaml; Ps = $ps; Script = $script; Settings = $resolved; Engine = $Engine; Mode = $Mode; Comments = $Comments }
}

Export-ModuleMember -Function @(
    'Get-PieMenuBuilderVersion', 'New-PieCodePane', 'Set-PieCodePaneText', 'Set-PieCodePaneZoom', 'Get-PieCodePaneText', 'Copy-PieText',
    'Export-PieMenuCode', 'ConvertTo-PieAsciiXml'
)
