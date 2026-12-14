# Layouts.psd1 - canned layouts.
#
# A layout is a bundle of geometry settings (Layout = 'HalfFan'). Canned names an item set from
# Get-PieCannedItems that the Wizard offers when the menu has no items yet; presets can use it too.
# Angles: 0 = right, 90 = down, -90 = top (screen coordinates).
@{
    Layouts = @{
        Radial     = @{ Label = 'Radial';      Tip = 'Full pie, first item at the top, clockwise.'
                        Settings = @{ StartAngle = -90; Sweep = 360; CenterFirst = $true; Direction = 'Clockwise'; RingMode = 'Independent' } }
        Compass4   = @{ Label = 'Compass 4';   Tip = 'Four directions: up, right, down, left.'; Canned = 'Compass4'
                        Settings = @{ StartAngle = -90; Sweep = 360; CenterFirst = $true; Direction = 'Clockwise'; RingMode = 'Independent'; GapDegrees = 3 } }
        Compass8   = @{ Label = 'Compass 8';   Tip = 'Eight directions, including the diagonals.'; Canned = 'Compass8'
                        Settings = @{ StartAngle = -90; Sweep = 360; CenterFirst = $true; Direction = 'Clockwise'; RingMode = 'Independent' } }
        Clock      = @{ Label = 'Clock';       Tip = 'Hours on the inner ring, minutes on the outer ring; pick both, then Done.'; Canned = 'Clock'
                        Settings = @{ StartAngle = -90; Sweep = 360; CenterFirst = $true; Direction = 'Clockwise'; RingMode = 'Independent'; SelectionMode = 'Multiple'; Diameter = 340; HubRadius = 46 } }
        Calendar   = @{ Label = 'Calendar';    Tip = 'Weekdays on the inner ring, months on the outer ring.'; Canned = 'Calendar'
                        Settings = @{ StartAngle = -90; Sweep = 360; CenterFirst = $true; Direction = 'Clockwise'; RingMode = 'Independent'; SelectionMode = 'Multiple'; Diameter = 360; HubRadius = 46 } }
        ColorWheel = @{ Label = 'Color wheel'; Tip = 'Twelve hues around the pie; hold the wheel button for any hue and saturation.'; Canned = 'ColorWheel'
                        Settings = @{ StartAngle = -90; Sweep = 360; CenterFirst = $true; Direction = 'Clockwise'; RingMode = 'Independent'; ColorBy = 'Item'; GapDegrees = 0; Value2DMode = 'ColorWheel'; DisplayMode = 'Text' } }
        Dial       = @{ Label = 'Dial';        Tip = 'A 270 degree dial from 0 to 100, like a volume knob.'; Canned = 'Dial'
                        Settings = @{ StartAngle = 135; Sweep = 270; CenterFirst = $false; Direction = 'Clockwise'; RingMode = 'Independent'; GapDegrees = 1 } }
        HalfFan    = @{ Label = 'Half fan';    Tip = 'Items across the top half, for menus opened at the bottom edge.'
                        Settings = @{ StartAngle = 180; Sweep = 180; CenterFirst = $false; Direction = 'Clockwise'; RingMode = 'Independent' } }
        QuarterFan = @{ Label = 'Quarter fan'; Tip = 'Items across a quarter circle, for menus opened in a corner.'
                        Settings = @{ StartAngle = -90; Sweep = 90; CenterFirst = $false; Direction = 'Clockwise'; RingMode = 'Independent'; HubRadius = 40 } }
        TwoRing    = @{ Label = 'Two rings';   Tip = 'Items on two concentric rings (set each item Ring to 0 or 1), colored by ring.'
                        Settings = @{ StartAngle = -90; Sweep = 360; CenterFirst = $true; Direction = 'Clockwise'; RingMode = 'Independent'; ColorBy = 'Ring'; Diameter = 360 } }
        Hierarchy  = @{ Label = 'Hierarchy';   Tip = 'Submenu children appear on the outer ring while their parent is hovered.'
                        Settings = @{ StartAngle = -90; Sweep = 360; CenterFirst = $true; Direction = 'Clockwise'; RingMode = 'Hierarchical'; Diameter = 260 } }
    }
}
