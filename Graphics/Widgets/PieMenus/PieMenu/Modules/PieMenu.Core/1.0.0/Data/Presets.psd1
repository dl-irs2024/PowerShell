# Presets.psd1 - built-in pie menu presets shown in the Workbench gallery.
#
# A preset is a starting point: a settings layer plus items. Items are listed inline, or
# Canned names a generated item set (Get-PieCannedItems: Compass4, Compass8, Clock, Calendar,
# Months, Weekdays, ColorWheel, Dial). Icons are code points ('U+1F4CC') so this file stays ASCII.
# User presets are saved as JSON in UserData\Presets and appear after these. See EXTENDING.md.
@{
    Presets = @(
        @{
            Name = 'Edit'; Label = 'Edit (basic)'; Category = 'Basics'
            Description = 'A plain edit menu with icons, access keys and shortcut text; Properties is disabled.'
            Settings = @{ Name = 'EditMenu' }
            Items = @(
                @{ Id = 'Cut';        Icon = 'U+2702';  AccessKey = 'T'; Shortcut = 'Ctrl+X' }
                @{ Id = 'Copy';       Icon = 'U+1F4C4'; AccessKey = 'C'; Shortcut = 'Ctrl+C' }
                @{ Id = 'Paste';      Icon = 'U+1F4CB'; AccessKey = 'P'; Shortcut = 'Ctrl+V' }
                @{ Id = 'Delete';     Icon = 'U+1F5D1'; AccessKey = 'D'; Shortcut = 'Del' }
                @{ Id = 'SelectAll';  Label = 'Select all'; Icon = 'U+25A3'; AccessKey = 'A'; Shortcut = 'Ctrl+A' }
                @{ Id = 'Undo';       Icon = 'U+21B6';  AccessKey = 'U'; Shortcut = 'Ctrl+Z' }
                @{ Id = 'Redo';       Icon = 'U+21B7';  AccessKey = 'R'; Shortcut = 'Ctrl+Y' }
                @{ Id = 'Properties'; Icon = 'U+2699';  AccessKey = 'O'; Shortcut = 'Alt+Enter'; Enabled = $false; Hint = 'Disabled example' }
            )
        }
        @{
            Name = 'Transform'; Label = 'Transform (demo)'; Category = 'Basics'
            Description = 'The matrix transform menu from the demo: cascades, View toggles, Fill radio colors, an Opacity value by distance, and Reset.'
            Settings = @{ Name = 'TransformMenu'; HoverOpen = $true }
            Items = @(
                @{ Id = 'Rotate'; Icon = 'U+21BB'; Hint = 'Rotate the shape'; Children = @(
                    @{ Id = '+15'; Hint = 'Rotate 15 degrees clockwise' }
                    @{ Id = '+45'; Hint = 'Rotate 45 degrees clockwise' }
                    @{ Id = '+90'; Hint = 'Rotate 90 degrees clockwise' }
                    @{ Id = '-90'; Hint = 'Rotate 90 degrees counterclockwise' }
                    @{ Id = '-45'; Hint = 'Rotate 45 degrees counterclockwise' }
                    @{ Id = '-15'; Hint = 'Rotate 15 degrees counterclockwise' }
                ) }
                @{ Id = 'Scale'; Icon = 'U+21D4'; Hint = 'Scale the shape'; Children = @(
                    @{ Id = 'Up';   Label = 'x 1.25'; Icon = 'U+2795' }
                    @{ Id = 'Down'; Label = 'x 0.8';  Icon = 'U+2796' }
                    @{ Id = 'Wide'; Label = 'Wider';  Icon = 'U+2194' }
                    @{ Id = 'Tall'; Label = 'Taller'; Icon = 'U+2195' }
                ) }
                @{ Id = 'Shear'; Icon = 'U+25B1'; Hint = 'Shear the shape'; Children = @(
                    @{ Id = 'Left';  Icon = 'U+2190' }
                    @{ Id = 'Right'; Icon = 'U+2192' }
                    @{ Id = 'Up';    Icon = 'U+2191' }
                    @{ Id = 'Down';  Icon = 'U+2193' }
                ) }
                @{ Id = 'Mirror'; Icon = 'U+21C4'; Hint = 'Mirror the shape'; Children = @(
                    @{ Id = 'X'; Label = 'Flip X' }
                    @{ Id = 'Y'; Label = 'Flip Y' }
                ) }
                @{ Id = 'View'; Icon = 'U+1F441'; Hint = 'Show or hide helpers'; Children = @(
                    @{ Id = 'Grid'; Kind = 'Toggle'; IsChecked = $true;  Icon = 'U+25A6'; AccessKey = 'G' }
                    @{ Id = 'Axes'; Kind = 'Toggle'; IsChecked = $true;  Icon = 'U+271A'; AccessKey = 'A' }
                    @{ Id = 'Snap'; Kind = 'Toggle'; IsChecked = $false; Icon = 'U+1F9F2'; AccessKey = 'S' }
                ) }
                @{ Id = 'Fill'; Icon = 'U+1F3A8'; Hint = 'Fill color'; Children = @(
                    @{ Id = 'Teal';  Group = 'Fill'; Color = '#2BB3C0'; IsChecked = $true }
                    @{ Id = 'Amber'; Group = 'Fill'; Color = '#F2A541' }
                    @{ Id = 'Rose';  Group = 'Fill'; Color = '#E0607E' }
                    @{ Id = 'Lime';  Group = 'Fill'; Color = '#8BC34A' }
                ) }
                @{ Id = 'Opacity'; Kind = 'Value'; ValueMin = 0.2; ValueMax = 1; Icon = 'U+25D0'; Hint = 'Click nearer the edge for more opacity' }
                @{ Id = 'Reset'; Icon = 'U+21BA'; Color = '#71513C'; Hint = 'Back to the identity matrix' }
            )
        }
        @{
            Name = 'Compass8'; Label = 'Compass 8'; Category = 'Layouts'
            Description = 'Eight directions; the arrow keys and number pad point at them.'
            Settings = @{ Name = 'CompassMenu'; Layout = 'Compass8' }
            Canned = 'Compass8'
        }
        @{
            Name = 'Compass4'; Label = 'Compass 4'; Category = 'Layouts'
            Description = 'Four large directional wedges.'
            Settings = @{ Name = 'DirectionMenu'; Layout = 'Compass4'; Diameter = 260 }
            Canned = 'Compass4'
        }
        @{
            Name = 'Clock'; Label = 'Clock (two rings)'; Category = 'Layouts'
            Description = 'Pick an hour on the inner ring and minutes on the outer ring, then Done.'
            Settings = @{ Name = 'TimeMenu'; Layout = 'Clock' }
            Canned = 'Clock'
        }
        @{
            Name = 'Calendar'; Label = 'Calendar (two rings)'; Category = 'Layouts'
            Description = 'Weekdays on the inner ring, months on the outer ring (names follow the current culture).'
            Settings = @{ Name = 'DateMenu'; Layout = 'Calendar' }
            Canned = 'Calendar'
        }
        @{
            Name = 'ColorWheel'; Label = 'Color wheel'; Category = 'Layouts'
            Description = 'Twelve hues. Hold the wheel button anywhere for a continuous hue and saturation pick.'
            Settings = @{ Name = 'ColorMenu'; Layout = 'ColorWheel'; TextColor = 'Auto'; HoverFill = 'Auto'; HoverText = 'Auto' }
            Canned = 'ColorWheel'
        }
        @{
            Name = 'Dial'; Label = 'Dial 0-100'; Category = 'Layouts'
            Description = 'A 270 degree dial. Result.Distance adds a fine value between the steps.'
            Settings = @{ Name = 'DialMenu'; Layout = 'Dial'; DisplayMode = 'Text' }
            Canned = 'Dial'
        }
        @{
            Name = 'BrowserFan'; Label = 'Half fan (bottom edge)'; Category = 'Layouts'
            Description = 'Five items on a half circle, for menus opened near the bottom of a window.'
            Settings = @{ Name = 'FanMenu'; Layout = 'HalfFan'; Theme = 'Dark' }
            Items = @(
                @{ Id = 'Back';      Icon = 'U+2190' }
                @{ Id = 'Reload';    Icon = 'U+21BB' }
                @{ Id = 'Home';      Icon = 'U+2302' }
                @{ Id = 'Bookmarks'; Icon = 'U+2605' }
                @{ Id = 'Forward';   Icon = 'U+2192' }
            )
        }
        @{
            Name = 'CornerFan'; Label = 'Quarter fan (corner)'; Category = 'Layouts'
            Description = 'Three items on a quarter circle, for menus opened in the lower-left corner.'
            Settings = @{ Name = 'CornerMenu'; Layout = 'QuarterFan'; Diameter = 260 }
            Items = @(
                @{ Id = 'Settings'; Icon = 'U+2699' }
                @{ Id = 'Search';   Icon = 'U+1F50D' }
                @{ Id = 'Notes';    Icon = 'U+1F4DD' }
            )
        }
        @{
            Name = 'TwoRings'; Label = 'Two rings by category'; Category = 'Structure'
            Description = 'File commands on the inner ring, view and option items on the outer ring, colored by category.'
            Settings = @{ Name = 'RingMenu'; Layout = 'TwoRing'; ColorBy = 'Category'; Palette = 'Tableau10'; TextColor = 'Auto'; HoverFill = 'Auto'; HoverText = 'Auto' }
            Items = @(
                @{ Id = 'New';     Icon = 'U+2795';  Category = 'File' }
                @{ Id = 'Open';    Icon = 'U+1F4C2'; Category = 'File' }
                @{ Id = 'Save';    Icon = 'U+1F4BE'; Category = 'File' }
                @{ Id = 'Print';   Icon = 'U+1F5A8'; Category = 'File' }
                @{ Id = 'ZoomIn';  Label = 'Zoom in';     Icon = 'U+1F50D'; Category = 'View'; Ring = 1 }
                @{ Id = 'ZoomOut'; Label = 'Zoom out';    Icon = 'U+1F50E'; Category = 'View'; Ring = 1 }
                @{ Id = 'Fit';     Label = 'Fit';         Icon = 'U+26F6';  Category = 'View'; Ring = 1 }
                @{ Id = 'Full';    Label = 'Full screen'; Icon = 'U+1F5A5'; Category = 'View'; Ring = 1 }
                @{ Id = 'Grid';    Kind = 'Toggle';       Icon = 'U+25A6';  Category = 'Options'; Ring = 1 }
                @{ Id = 'Rulers';  Kind = 'Toggle';       Icon = 'U+1F4CF'; Category = 'Options'; Ring = 1 }
            )
        }
        @{
            Name = 'Hierarchy'; Label = 'Hierarchical rings'; Category = 'Structure'
            Description = 'The outer ring shows the children of the hovered item, like a sunburst.'
            Settings = @{ Name = 'SunburstMenu'; Layout = 'Hierarchy'; Theme = 'LightPastel' }
            Items = @(
                @{ Id = 'File';  Icon = 'U+1F4C1'; Children = @('New', 'Open', 'Save', 'Close') }
                @{ Id = 'Edit';  Icon = 'U+270F';  Children = @('Cut', 'Copy', 'Paste') }
                @{ Id = 'View';  Icon = 'U+1F441'; Children = @('Zoom in', 'Zoom out', 'Fit') }
                @{ Id = 'Tools'; Icon = 'U+1F527'; Children = @('Options', 'Plug-ins') }
                @{ Id = 'Help';  Icon = 'U+2753';  Children = @('Docs', 'About') }
            )
        }
        @{
            Name = 'Reactions'; Label = 'Emoji reactions (icons only)'; Category = 'Presentation'
            Description = 'Symbols only; the label appears in the hub and tooltip on hover.'
            Settings = @{ Name = 'ReactionMenu'; DisplayMode = 'Icon'; IconSize = 28; Diameter = 280; Theme = 'LightPastel' }
            Items = @(
                @{ Id = 'Like';  Icon = 'U+1F44D' }
                @{ Id = 'Love';  Icon = 'U+2764' }
                @{ Id = 'Laugh'; Icon = 'U+1F602' }
                @{ Id = 'Wow';   Icon = 'U+1F62E' }
                @{ Id = 'Sad';   Icon = 'U+1F622' }
                @{ Id = 'Angry'; Icon = 'U+1F621' }
                @{ Id = 'Party'; Icon = 'U+1F389' }
                @{ Id = 'Eyes';  Label = 'Watching'; Icon = 'U+1F440' }
            )
        }
        @{
            Name = 'ViewToggles'; Label = 'Toggles and radio units'; Category = 'Presentation'
            Description = 'Four toggles and a radio group; the menu stays open while you flip them.'
            Settings = @{ Name = 'ViewMenu'; Theme = 'Dark'; StaysOpenOnToggle = $true; Explode = 'Selected' }
            Items = @(
                @{ Id = 'Grid';   Kind = 'Toggle'; IsChecked = $true;  Icon = 'U+25A6';  AccessKey = 'G' }
                @{ Id = 'Axes';   Kind = 'Toggle'; IsChecked = $true;  Icon = 'U+271A';  AccessKey = 'A' }
                @{ Id = 'Snap';   Kind = 'Toggle'; IsChecked = $false; Icon = 'U+1F9F2'; AccessKey = 'S' }
                @{ Id = 'Rulers'; Kind = 'Toggle'; IsChecked = $false; Icon = 'U+1F4CF'; AccessKey = 'R' }
                @{ Id = 'px'; Label = 'Pixels';      Group = 'Units'; IsChecked = $true }
                @{ Id = 'mm'; Label = 'Millimeters'; Group = 'Units' }
                @{ Id = 'in'; Label = 'Inches';      Group = 'Units' }
            )
        }
        @{
            Name = 'MapLayers'; Label = 'Map layers (multi-select)'; Category = 'Presentation'
            Description = 'Click several layers, then Done in the hub; Result.Items lists them.'
            Settings = @{ Name = 'LayerMenu'; SelectionMode = 'Multiple'; Theme = 'Ocean' }
            Items = @(
                @{ Id = 'Buildings'; Icon = 'U+1F3E0' }
                @{ Id = 'Trees';     Icon = 'U+1F333' }
                @{ Id = 'Water';     Icon = 'U+1F4A7' }
                @{ Id = 'Roads';     Icon = 'U+1F6E3' }
                @{ Id = 'Labels';    Icon = 'U+1F3F7' }
                @{ Id = 'Terrain';   Icon = 'U+26F0' }
            )
        }
        @{
            Name = 'Exploded'; Label = 'Exploded view'; Category = 'Presentation'
            Description = 'Every wedge pulled out from the center, with a rainbow palette.'
            Settings = @{ Name = 'ShapeMenu'; Explode = 'All'; ExplodeOffset = 10; GapDegrees = 4; Palette = 'Rainbow'; TextColor = 'Auto'; HoverFill = 'Auto'; HoverText = 'Auto' }
            Items = @(
                @{ Id = 'Circle';   Icon = 'U+25CF' }
                @{ Id = 'Square';   Icon = 'U+25A0' }
                @{ Id = 'Triangle'; Icon = 'U+25B2' }
                @{ Id = 'Diamond';  Icon = 'U+25C6' }
                @{ Id = 'Star';     Icon = 'U+2605' }
                @{ Id = 'Heart';    Icon = 'U+2665' }
            )
        }
        @{
            Name = 'Elements'; Label = 'Crowded: 24 items'; Category = 'Presentation'
            Description = 'Too many items for the ring: AutoFit grows the pie, then labels float outside with leader lines.'
            Settings = @{ Name = 'ElementMenu'; MaxDiameter = 460; Overflow = 'FloatingLabels'; MaxItemsPerRing = 24; GapDegrees = 1; HubRadius = 60 }
            Items = @(
                @{ Id = 'H';  Label = 'Hydrogen';   Icon = 'H' },  @{ Id = 'He'; Label = 'Helium';     Icon = 'He' }
                @{ Id = 'Li'; Label = 'Lithium';    Icon = 'Li' }, @{ Id = 'Be'; Label = 'Beryllium';  Icon = 'Be' }
                @{ Id = 'B';  Label = 'Boron';      Icon = 'B' },  @{ Id = 'C';  Label = 'Carbon';     Icon = 'C' }
                @{ Id = 'N';  Label = 'Nitrogen';   Icon = 'N' },  @{ Id = 'O';  Label = 'Oxygen';     Icon = 'O' }
                @{ Id = 'F';  Label = 'Fluorine';   Icon = 'F' },  @{ Id = 'Ne'; Label = 'Neon';       Icon = 'Ne' }
                @{ Id = 'Na'; Label = 'Sodium';     Icon = 'Na' }, @{ Id = 'Mg'; Label = 'Magnesium';  Icon = 'Mg' }
                @{ Id = 'Al'; Label = 'Aluminium';  Icon = 'Al' }, @{ Id = 'Si'; Label = 'Silicon';    Icon = 'Si' }
                @{ Id = 'P';  Label = 'Phosphorus'; Icon = 'P' },  @{ Id = 'S';  Label = 'Sulfur';     Icon = 'S' }
                @{ Id = 'Cl'; Label = 'Chlorine';   Icon = 'Cl' }, @{ Id = 'Ar'; Label = 'Argon';      Icon = 'Ar' }
                @{ Id = 'K';  Label = 'Potassium';  Icon = 'K' },  @{ Id = 'Ca'; Label = 'Calcium';    Icon = 'Ca' }
                @{ Id = 'Sc'; Label = 'Scandium';   Icon = 'Sc' }, @{ Id = 'Ti'; Label = 'Titanium';   Icon = 'Ti' }
                @{ Id = 'V';  Label = 'Vanadium';   Icon = 'V' },  @{ Id = 'Cr'; Label = 'Chromium';   Icon = 'Cr' }
            )
        }
        @{
            Name = 'DataDrill'; Label = 'Data drill-down (2D value)'; Category = 'Values'
            Description = 'Months around the pie. Hold the wheel button: the angle picks the month and the distance one of four years.'
            Settings = @{ Name = 'DrillMenu'; Value2DMode = 'DualIndex'; ValueColumns = 12; ValueRows = 4; Theme = 'Mono'; Diameter = 320 }
            Canned = 'Months'
        }
    )
}
