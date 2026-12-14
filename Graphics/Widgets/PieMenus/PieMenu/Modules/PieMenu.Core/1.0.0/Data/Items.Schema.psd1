# Items.Schema.psd1 - properties of a pie menu item, and the item kinds.
#
# ConvertTo-PieMenuModel fills every property below (defaults for missing ones), so renderers,
# the item editor, the code generator and SETTINGS.md all read this one table.
# Items can be given as strings ('Copy'), hashtables (@{ Label = 'Copy'; Icon = 'U+1F4C4' })
# or any object with matching properties. To add a property, see EXTENDING.md.
#
# Aliases lets callers use familiar names (Header, Text, ToolTip, Checked, IsEnabled, Items).
@{
    SchemaVersion = 1

    Kinds = @(
        @{ Name = 'Command'; Tip = 'Runs an action and closes the menu (unless StaysOpen or the menu is pinned).' }
        @{ Name = 'Toggle';  Tip = 'On/off item with a check mark. Result.States[Path] holds the new state.' }
        @{ Name = 'Radio';   Tip = 'One item per Group is checked. Result.States[Group] holds the chosen Id.' }
        @{ Name = 'Submenu'; Tip = 'Opens its Children as a cascade (Replace, Ring or Offset).' }
        @{ Name = 'Value';   Tip = 'Returns a number: ValueMin..ValueMax by the distance from the hub.' }
        @{ Name = 'Label';   Tip = 'Text only; cannot be picked.' }
    )

    Properties = @(
        @{ Name = 'Id';        Type = 'string'; Default = ''; Since = '1.0.0'
           Tip = 'Stable identifier returned in Result.Id. Defaults to the label. A / is replaced by -.' }
        @{ Name = 'Label';     Type = 'string'; Default = ''; Since = '1.0.0'
           Tip = 'Text on the wedge, in the hub and in tooltips. Defaults to the Id.' }
        @{ Name = 'Icon';      Type = 'string'; Default = ''; Since = '1.0.0'
           Tip = "Emoji or symbol as code points ('U+1F4CC', several separated by spaces) or literal text." }
        @{ Name = 'IconFont';  Type = 'font';   Default = ''; Since = '1.0.0'
           Tip = 'Font for this icon; empty uses the IconFont setting.' }
        @{ Name = 'Hint';      Type = 'string'; Default = ''; Since = '1.0.0'
           Tip = 'Longer help text for the tooltip and the hub.' }
        @{ Name = 'Kind';      Type = 'enum';   Default = 'Command'; Choices = @('Command', 'Toggle', 'Radio', 'Submenu', 'Value', 'Label'); Since = '1.0.0'
           Tip = 'Item kind. When omitted: Submenu if it has Children, Radio if it has a Group, Toggle if IsChecked is given, else Command.' }
        @{ Name = 'Group';     Type = 'string'; Default = ''; Since = '1.0.0'
           Tip = 'Radio group name. One item per group is checked.' }
        @{ Name = 'IsChecked'; Type = 'bool';   Default = $false; Since = '1.0.0'
           Tip = 'Initial state of a Toggle or Radio item.' }
        @{ Name = 'Enabled';   Type = 'bool';   Default = $true; Since = '1.0.0'
           Tip = 'Disabled items are drawn dimmed and cannot be picked.' }
        @{ Name = 'Visible';   Type = 'bool';   Default = $true; Since = '1.0.0'
           Tip = 'Hidden items are left out of the layout.' }
        @{ Name = 'Ring';      Type = 'int';    Default = 0; Min = 0; Max = 7; Since = '1.0.0'
           Tip = 'Concentric ring, 0 = innermost (RingMode Independent).' }
        @{ Name = 'Category';  Type = 'string'; Default = ''; Since = '1.0.0'
           Tip = 'Color category (ColorBy Category).' }
        @{ Name = 'Color';     Type = 'color';  Default = ''; Since = '1.0.0'
           Tip = 'Wedge color for this item (ColorBy Item), or the color a color item stands for.' }
        @{ Name = 'AccessKey'; Type = 'string'; Default = ''; Since = '1.0.0'
           Tip = 'Letter or digit that picks the item from the keyboard.' }
        @{ Name = 'Shortcut';  Type = 'string'; Default = ''; Since = '1.0.0'
           Tip = "Shortcut text shown by the context menu renderer, e.g. 'Ctrl+C' (display only)." }
        @{ Name = 'StaysOpen'; Type = 'bool';   Default = $false; Since = '1.0.0'
           Tip = 'Keep the menu open after this item is picked.' }
        @{ Name = 'Weight';    Type = 'number'; Default = 1; Min = 0.1; Max = 10; Since = '1.0.0'
           Tip = 'Relative wedge size (2 = twice as wide as a normal wedge).' }
        @{ Name = 'ValueMin';  Type = 'number'; Default = 0; Since = '1.0.0'
           Tip = 'Value items: the value at the hub edge.' }
        @{ Name = 'ValueMax';  Type = 'number'; Default = 1; Since = '1.0.0'
           Tip = 'Value items: the value at the outer edge.' }
        @{ Name = 'Children';  Type = 'items';  Default = @(); Since = '1.0.0'
           Tip = 'Child items of a Submenu.' }
        @{ Name = 'Tag';       Type = 'object'; Default = $null; Runtime = $true; Since = '1.0.0'
           Tip = 'Any application data, e.g. the original MenuItem. Not saved or generated.' }
    )

    Aliases = @{
        Header    = 'Label'
        Text      = 'Label'
        Name      = 'Id'
        ToolTip   = 'Hint'
        Checked   = 'IsChecked'
        IsEnabled = 'Enabled'
        Items     = 'Children'
        Glyph     = 'Icon'
    }
}
