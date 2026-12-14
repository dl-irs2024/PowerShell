# Settings.Schema.psd1 - every pie menu setting, in wizard order.
#
# One entry per setting. The Workbench Builder and Wizard generate their controls from this table,
# the code generator writes one comment per setting from Tip, SETTINGS.md is generated from it,
# and Test-PieMenuSettings validates against it. To add a setting, see EXTENDING.md.
#
# Fields
#   Key         setting name (PascalCase, unique)
#   Step        wizard step (see Steps)
#   Type        bool | int | number | string | enum | color | colorlist | font | gesture | key
#   Default     value used when no layer sets the key
#   Min, Max    numeric range (int, number)
#   Choices     allowed values (enum)
#   ChoicesFrom enum values come from a data table: Layouts | Themes | Borders | Fonts | Palettes
#   Bundle      the key names a bundle: setting it applies that bundle's settings first
#   Scope       Menu (default; used at run time) | Codegen (used only by the code generator)
#   AllowAuto   color may be 'Auto' (derived from the wedge color)
#   Tip         one-line help: tooltip, generated comment and SETTINGS.md text (ASCII only)
#   Since       module version that added the key
@{
    SchemaVersion = 1

    Steps = @(
        @{ Key = 'Start';        Label = 'Start';                Tip = 'Pick a preset to start from and name the menu.' }
        @{ Key = 'Items';        Label = 'Items';                Tip = 'Add, nest and order the menu items.' }
        @{ Key = 'Layout';       Label = 'Layout & Structure';   Tip = 'Angles, size, rings and cascades.' }
        @{ Key = 'Presentation'; Label = 'Presentation';         Tip = 'Labels, icons, fonts, crowding and animation.' }
        @{ Key = 'Theme';        Label = 'Theme';                Tip = 'Colors, palettes, gradients, borders and transparency.' }
        @{ Key = 'Behavior';     Label = 'Behavior';             Tip = 'Selection, pin and tear-off, and value picking.' }
        @{ Key = 'Input';        Label = 'Mouse & Keyboard';     Tip = 'Mouse buttons, wheel, modifiers and keys.' }
        @{ Key = 'Code';         Label = 'Code';                 Tip = 'Target engine and output style of the generated code.' }
    )

    Settings = @(
        # ---- Start ----------------------------------------------------------------------------
        @{ Key = 'Name'; Step = 'Start'; Type = 'string'; Default = 'MyPieMenu'; Since = '1.0.0'
           Tip = 'Menu name. Used in the generated variable names, comments and window title.' }
        @{ Key = 'Description'; Step = 'Start'; Type = 'string'; Default = ''; Since = '1.0.0'
           Tip = 'Optional one-line description, copied into the generated header comment.' }

        # ---- Layout & Structure ---------------------------------------------------------------
        @{ Key = 'Layout'; Step = 'Layout'; Type = 'enum'; ChoicesFrom = 'Layouts'; Bundle = 'Layouts'; Default = 'Radial'; Since = '1.0.0'
           Tip = 'Canned layout. Sets the start angle, sweep, direction and ring defaults; each can still be changed.' }
        @{ Key = 'StartAngle'; Step = 'Layout'; Type = 'number'; Default = -90; Min = -360; Max = 360; Since = '1.0.0'
           Tip = 'Angle of the first item in degrees: 0 = right, 90 = down, -90 = top.' }
        @{ Key = 'Direction'; Step = 'Layout'; Type = 'enum'; Choices = @('Clockwise', 'CounterClockwise'); Default = 'Clockwise'; Since = '1.0.0'
           Tip = 'Order in which items go around the pie.' }
        @{ Key = 'Sweep'; Step = 'Layout'; Type = 'number'; Default = 360; Min = 30; Max = 360; Since = '1.0.0'
           Tip = 'Degrees used by the items: 360 = full pie, 180 = half fan, 90 = quarter fan.' }
        @{ Key = 'CenterFirst'; Step = 'Layout'; Type = 'bool'; Default = $true; Since = '1.0.0'
           Tip = 'Full pies only: center the first item on StartAngle instead of starting it there.' }
        @{ Key = 'GapDegrees'; Step = 'Layout'; Type = 'number'; Default = 2; Min = 0; Max = 20; Since = '1.0.0'
           Tip = 'Visual gap between wedges in degrees (the gap is still clickable).' }
        @{ Key = 'Diameter'; Step = 'Layout'; Type = 'number'; Default = 300; Min = 120; Max = 1200; Since = '1.0.0'
           Tip = 'Outer diameter of the pie in device-independent pixels.' }
        @{ Key = 'MinDiameter'; Step = 'Layout'; Type = 'number'; Default = 160; Min = 100; Max = 800; Since = '1.0.0'
           Tip = 'Smallest diameter allowed when resizing with the mouse or keys.' }
        @{ Key = 'MaxDiameter'; Step = 'Layout'; Type = 'number'; Default = 720; Min = 200; Max = 1600; Since = '1.0.0'
           Tip = 'Largest diameter allowed when resizing or auto-fitting labels.' }
        @{ Key = 'HubRadius'; Step = 'Layout'; Type = 'number'; Default = 54; Min = 16; Max = 260; Since = '1.0.0'
           Tip = 'Radius of the center hub. A larger hub leaves room for longer hover labels.' }
        @{ Key = 'RingGap'; Step = 'Layout'; Type = 'number'; Default = 4; Min = 0; Max = 40; Since = '1.0.0'
           Tip = 'Space between concentric rings.' }
        @{ Key = 'RingMode'; Step = 'Layout'; Type = 'enum'; Choices = @('Independent', 'Hierarchical'); Default = 'Independent'; Since = '1.0.0'
           Tip = 'Independent: each item sits on the ring named by its Ring property. Hierarchical: the outer ring shows the children of the hovered item.' }
        @{ Key = 'ChildSweep'; Step = 'Layout'; Type = 'number'; Default = 36; Min = 10; Max = 120; Since = '1.0.0'
           Tip = 'Hierarchical rings and Ring cascades: minimum degrees per child wedge.' }
        @{ Key = 'HitBeyondRing'; Step = 'Layout'; Type = 'bool'; Default = $true; Since = '1.0.0'
           Tip = 'Pointing past the outer edge still picks the wedge in that direction.' }
        @{ Key = 'CascadeMode'; Step = 'Layout'; Type = 'enum'; Choices = @('Replace', 'Ring', 'Offset'); Default = 'Offset'; Since = '1.0.0'
           Tip = 'Replace: the submenu takes the place of its parent. Ring: it opens as an outer arc. Offset: it opens as a new pie beside the parent.' }
        @{ Key = 'CascadeDirection'; Step = 'Layout'; Type = 'enum'; Choices = @('Auto', 'Wedge', 'DownRight', 'Custom'); Default = 'Auto'; Since = '1.0.0'
           Tip = 'Offset cascades: Auto keeps the new pie on screen and off the data under the pointer; Wedge follows the wedge; DownRight; Custom uses CascadeAngle.' }
        @{ Key = 'CascadeAngle'; Step = 'Layout'; Type = 'number'; Default = 35; Min = -360; Max = 360; Since = '1.0.0'
           Tip = 'Custom cascade direction in degrees (35 = slightly down and to the right).' }
        @{ Key = 'CascadeOffset'; Step = 'Layout'; Type = 'number'; Default = 0.85; Min = 0.3; Max = 2; Since = '1.0.0'
           Tip = 'Distance between parent and child centers, as a fraction of the two radii added together.' }
        @{ Key = 'CascadeScale'; Step = 'Layout'; Type = 'number'; Default = 0.85; Min = 0.4; Max = 1.2; Since = '1.0.0'
           Tip = 'Size of an Offset cascade relative to its parent.' }
        @{ Key = 'LockParent'; Step = 'Layout'; Type = 'bool'; Default = $true; Since = '1.0.0'
           Tip = 'Freeze the parent pie while a cascade is open, so it cannot be clicked.' }
        @{ Key = 'DimParent'; Step = 'Layout'; Type = 'bool'; Default = $true; Since = '1.0.0'
           Tip = 'Dim the parent pie while a cascade is open.' }
        @{ Key = 'DimOpacity'; Step = 'Layout'; Type = 'number'; Default = 0.45; Min = 0.05; Max = 1; Since = '1.0.0'
           Tip = 'Opacity of a dimmed parent pie.' }
        @{ Key = 'HoverOpen'; Step = 'Layout'; Type = 'bool'; Default = $false; Since = '1.0.0'
           Tip = 'Open a submenu by resting the pointer on it.' }
        @{ Key = 'HoverOpenMs'; Step = 'Layout'; Type = 'int'; Default = 450; Min = 100; Max = 3000; Since = '1.0.0'
           Tip = 'How long the pointer must rest on a submenu before it opens.' }
        @{ Key = 'HoverCue'; Step = 'Layout'; Type = 'bool'; Default = $true; Since = '1.0.0'
           Tip = 'Show a progress arc on the wedge while the hover delay runs.' }

        # ---- Presentation ---------------------------------------------------------------------
        @{ Key = 'DisplayMode'; Step = 'Presentation'; Type = 'enum'; Choices = @('Text', 'Icon', 'IconAndText'); Default = 'IconAndText'; Since = '1.0.0'
           Tip = 'What each wedge shows. In Icon mode the label appears on hover (hub, tooltip).' }
        @{ Key = 'ShowHubLabel'; Step = 'Presentation'; Type = 'bool'; Default = $true; Since = '1.0.0'
           Tip = 'Show the hovered item label and hint in the hub.' }
        @{ Key = 'ShowTooltips'; Step = 'Presentation'; Type = 'bool'; Default = $true; Since = '1.0.0'
           Tip = 'Show a tooltip with the label and hint on each wedge.' }
        @{ Key = 'AutoFit'; Step = 'Presentation'; Type = 'bool'; Default = $true; Since = '1.0.0'
           Tip = 'When labels do not fit, grow the pie up to MaxDiameter, then shrink the font down to MinFontSize.' }
        @{ Key = 'Overflow'; Step = 'Presentation'; Type = 'enum'; Choices = @('None', 'FloatingLabels', 'SplitRings', 'More'); Default = 'FloatingLabels'; Since = '1.0.0'
           Tip = 'Too many items: FloatingLabels draws labels outside with leader lines; SplitRings adds rings; More moves the rest into a submenu.' }
        @{ Key = 'MaxItemsPerRing'; Step = 'Presentation'; Type = 'int'; Default = 12; Min = 2; Max = 48; Since = '1.0.0'
           Tip = 'Items per ring before SplitRings or More applies.' }
        @{ Key = 'FloatingGap'; Step = 'Presentation'; Type = 'number'; Default = 16; Min = 4; Max = 80; Since = '1.0.0'
           Tip = 'Distance from the outer edge to a floating label.' }
        @{ Key = 'Explode'; Step = 'Presentation'; Type = 'enum'; Choices = @('None', 'Hover', 'Selected', 'All'); Default = 'Hover'; Since = '1.0.0'
           Tip = 'Which wedges move outward: none, the hovered one, checked or selected ones, or all (exploded view).' }
        @{ Key = 'ExplodeOffset'; Step = 'Presentation'; Type = 'number'; Default = 6; Min = 0; Max = 40; Since = '1.0.0'
           Tip = 'How far an exploded wedge moves out.' }
        @{ Key = 'FontPreset'; Step = 'Presentation'; Type = 'enum'; ChoicesFrom = 'Fonts'; Bundle = 'Fonts'; Default = 'Default'; Since = '1.0.0'
           Tip = 'Font preset. Sets FontFamily, FontSize and FontWeight.' }
        @{ Key = 'FontFamily'; Step = 'Presentation'; Type = 'font'; Default = 'Segoe UI'; Since = '1.0.0'
           Tip = 'Label font family (a comma-separated fallback list is allowed).' }
        @{ Key = 'FontSize'; Step = 'Presentation'; Type = 'number'; Default = 13; Min = 8; Max = 36; Since = '1.0.0'
           Tip = 'Label font size.' }
        @{ Key = 'MinFontSize'; Step = 'Presentation'; Type = 'number'; Default = 9; Min = 6; Max = 20; Since = '1.0.0'
           Tip = 'Smallest font size AutoFit may use.' }
        @{ Key = 'FontWeight'; Step = 'Presentation'; Type = 'enum'; Choices = @('Normal', 'Medium', 'SemiBold', 'Bold'); Default = 'SemiBold'; Since = '1.0.0'
           Tip = 'Label font weight.' }
        @{ Key = 'IconFont'; Step = 'Presentation'; Type = 'font'; Default = 'Segoe UI Emoji, Segoe Fluent Icons, Segoe MDL2 Assets, Segoe UI Symbol'; Since = '1.0.0'
           Tip = 'Font fallback list for icons. WPF draws emoji in one color, tinted with the text color.' }
        @{ Key = 'IconSize'; Step = 'Presentation'; Type = 'number'; Default = 20; Min = 8; Max = 56; Since = '1.0.0'
           Tip = 'Icon size.' }
        @{ Key = 'ShowCheckMarks'; Step = 'Presentation'; Type = 'bool'; Default = $true; Since = '1.0.0'
           Tip = 'Show check marks on toggle items and dots on radio items.' }
        @{ Key = 'ShowChevrons'; Step = 'Presentation'; Type = 'bool'; Default = $true; Since = '1.0.0'
           Tip = 'Show a chevron on the outer edge of submenu wedges.' }
        @{ Key = 'Animation'; Step = 'Presentation'; Type = 'enum'; Choices = @('None', 'Fade', 'Scale', 'FadeScale'); Default = 'Fade'; Since = '1.0.0'
           Tip = 'Open animation.' }
        @{ Key = 'AnimationMs'; Step = 'Presentation'; Type = 'int'; Default = 120; Min = 0; Max = 1000; Since = '1.0.0'
           Tip = 'Open animation length in milliseconds.' }
        @{ Key = 'ReduceMotion'; Step = 'Presentation'; Type = 'bool'; Default = $false; Since = '1.0.0'
           Tip = 'Turn off animations and explode motion.' }

        # ---- Theme ----------------------------------------------------------------------------
        @{ Key = 'Theme'; Step = 'Theme'; Type = 'enum'; ChoicesFrom = 'Themes'; Bundle = 'Themes'; Default = 'Default'; Since = '1.0.0'
           Tip = 'Color theme. Sets every color below plus the palette, gradient and border.' }
        @{ Key = 'AutoHighContrast'; Step = 'Theme'; Type = 'bool'; Default = $true; Since = '1.0.0'
           Tip = 'Switch to the HighContrast theme (Windows system colors) when Windows high contrast is on.' }
        @{ Key = 'Palette'; Step = 'Theme'; Type = 'enum'; ChoicesFrom = 'Palettes'; Bundle = 'Palettes'; Default = 'None'; Since = '1.0.0'
           Tip = 'Color palette for color categories. None alternates WedgeFill and WedgeFillAlt.' }
        @{ Key = 'PaletteColors'; Step = 'Theme'; Type = 'colorlist'; Default = @(); Since = '1.0.0'
           Tip = 'The palette colors themselves (set by Palette; may be edited).' }
        @{ Key = 'ColorBy'; Step = 'Theme'; Type = 'enum'; Choices = @('Index', 'Ring', 'Category', 'Item'); Default = 'Index'; Since = '1.0.0'
           Tip = 'How wedges pick palette colors: by position, by ring, by item Category, or by item Color.' }
        @{ Key = 'GradientMode'; Step = 'Theme'; Type = 'enum'; Choices = @('None', 'Radial', 'Linear'); Default = 'None'; Since = '1.0.0'
           Tip = 'Shade each wedge with a gradient made from its own color.' }
        @{ Key = 'GradientStrength'; Step = 'Theme'; Type = 'number'; Default = 0.25; Min = 0; Max = 1; Since = '1.0.0'
           Tip = 'How strong the gradient is.' }
        @{ Key = 'Border'; Step = 'Theme'; Type = 'enum'; ChoicesFrom = 'Borders'; Bundle = 'Borders'; Default = 'Standard'; Since = '1.0.0'
           Tip = 'Border preset. Sets the border thickness, dash, double ring and glow.' }
        @{ Key = 'BorderThickness'; Step = 'Theme'; Type = 'number'; Default = 1.5; Min = 0; Max = 10; Since = '1.0.0'
           Tip = 'Wedge outline thickness.' }
        @{ Key = 'BorderDash'; Step = 'Theme'; Type = 'string'; Default = ''; Since = '1.0.0'
           Tip = "Dash pattern such as '4 2'; empty = solid." }
        @{ Key = 'BorderDouble'; Step = 'Theme'; Type = 'bool'; Default = $false; Since = '1.0.0'
           Tip = 'Draw a second ring just outside the pie.' }
        @{ Key = 'GlowRadius'; Step = 'Theme'; Type = 'number'; Default = 0; Min = 0; Max = 40; Since = '1.0.0'
           Tip = 'Glow around the pie in GlowColor; 0 = off.' }
        @{ Key = 'HubStrokeThickness'; Step = 'Theme'; Type = 'number'; Default = 2; Min = 0; Max = 10; Since = '1.0.0'
           Tip = 'Hub outline thickness.' }
        @{ Key = 'WedgeFill'; Step = 'Theme'; Type = 'color'; Default = '#19465D'; Since = '1.0.0'
           Tip = 'Wedge color (even positions when no palette is used).' }
        @{ Key = 'WedgeFillAlt'; Step = 'Theme'; Type = 'color'; Default = '#235872'; Since = '1.0.0'
           Tip = 'Wedge color for odd positions when no palette is used.' }
        @{ Key = 'HoverFill'; Step = 'Theme'; Type = 'color'; AllowAuto = $true; Default = '#167D9C'; Since = '1.0.0'
           Tip = "Hovered wedge color. 'Auto' lightens the wedge's own color." }
        @{ Key = 'SelectedFill'; Step = 'Theme'; Type = 'color'; AllowAuto = $true; Default = '#2C8DA6'; Since = '1.0.0'
           Tip = "Checked or selected wedge color. 'Auto' blends the wedge color with AccentColor." }
        @{ Key = 'DisabledFill'; Step = 'Theme'; Type = 'color'; Default = '#48525D'; Since = '1.0.0'
           Tip = 'Disabled wedge color.' }
        @{ Key = 'WedgeStroke'; Step = 'Theme'; Type = 'color'; Default = '#0E2635'; Since = '1.0.0'
           Tip = 'Wedge outline color.' }
        @{ Key = 'TextColor'; Step = 'Theme'; Type = 'color'; AllowAuto = $true; Default = '#F7FAFC'; Since = '1.0.0'
           Tip = "Label and icon color. 'Auto' picks black or white for contrast with each wedge." }
        @{ Key = 'HoverText'; Step = 'Theme'; Type = 'color'; AllowAuto = $true; Default = '#FFFFFF'; Since = '1.0.0'
           Tip = 'Label color on the hovered wedge.' }
        @{ Key = 'DisabledText'; Step = 'Theme'; Type = 'color'; Default = '#B9C2CB'; Since = '1.0.0'
           Tip = 'Label color on disabled wedges.' }
        @{ Key = 'HubFill'; Step = 'Theme'; Type = 'color'; Default = '#102C3D'; Since = '1.0.0'
           Tip = 'Hub color.' }
        @{ Key = 'HubStroke'; Step = 'Theme'; Type = 'color'; Default = '#5BD6E8'; Since = '1.0.0'
           Tip = 'Hub outline color.' }
        @{ Key = 'HubText'; Step = 'Theme'; Type = 'color'; Default = '#F7FAFC'; Since = '1.0.0'
           Tip = 'Hub label color.' }
        @{ Key = 'AccentColor'; Step = 'Theme'; Type = 'color'; Default = '#5BD6E8'; Since = '1.0.0'
           Tip = 'Accent for the hover-delay cue, pin and focus marks.' }
        @{ Key = 'GlowColor'; Step = 'Theme'; Type = 'color'; Default = '#5BD6E8'; Since = '1.0.0'
           Tip = 'Glow color (see GlowRadius).' }
        @{ Key = 'BackdropFill'; Step = 'Theme'; Type = 'color'; Default = '#00000000'; Since = '1.0.0'
           Tip = 'Disc drawn behind the wedges; transparent by default.' }
        @{ Key = 'MenuOpacity'; Step = 'Theme'; Type = 'number'; Default = 1; Min = 0.1; Max = 1; Since = '1.0.0'
           Tip = 'Opacity of the whole menu.' }
        @{ Key = 'WedgeOpacity'; Step = 'Theme'; Type = 'number'; Default = 0.96; Min = 0.05; Max = 1; Since = '1.0.0'
           Tip = 'Opacity of wedges that are not hovered or selected.' }
        @{ Key = 'HoverOpacity'; Step = 'Theme'; Type = 'number'; Default = 1; Min = 0.05; Max = 1; Since = '1.0.0'
           Tip = 'Opacity of the hovered wedge.' }
        @{ Key = 'SelectionOpacity'; Step = 'Theme'; Type = 'number'; Default = 0.95; Min = 0.05; Max = 1; Since = '1.0.0'
           Tip = 'Opacity of checked and selected wedges.' }

        # ---- Behavior -------------------------------------------------------------------------
        @{ Key = 'SelectionMode'; Step = 'Behavior'; Type = 'enum'; Choices = @('Single', 'Multiple'); Default = 'Single'; Since = '1.0.0'
           Tip = 'Multiple: clicks select items and the hub shows Done (n) to finish.' }
        @{ Key = 'CloseOnInvoke'; Step = 'Behavior'; Type = 'bool'; Default = $true; Since = '1.0.0'
           Tip = 'Close the menu after a command is picked (pinned menus stay open).' }
        @{ Key = 'StaysOpenOnToggle'; Step = 'Behavior'; Type = 'bool'; Default = $true; Since = '1.0.0'
           Tip = 'Keep the menu open after a toggle or radio item is picked.' }
        @{ Key = 'LightDismiss'; Step = 'Behavior'; Type = 'bool'; Default = $true; Since = '1.0.0'
           Tip = 'Close the menu when the user clicks outside it.' }
        @{ Key = 'ShowPin'; Step = 'Behavior'; Type = 'bool'; Default = $true; Since = '1.0.0'
           Tip = 'Show the pin button on the hub ring. A pinned menu stays open like a torn-off menu.' }
        @{ Key = 'ShowMoveHandle'; Step = 'Behavior'; Type = 'bool'; Default = $true; Since = '1.0.0'
           Tip = 'Show the move handle on the hub ring.' }
        @{ Key = 'AllowTearOff'; Step = 'Behavior'; Type = 'bool'; Default = $true; Since = '1.0.0'
           Tip = 'Allow tearing the menu off into its own small window.' }
        @{ Key = 'TearOffTopmost'; Step = 'Behavior'; Type = 'bool'; Default = $false; Since = '1.0.0'
           Tip = 'Keep torn-off menus above other windows.' }
        @{ Key = 'DistanceValue'; Step = 'Behavior'; Type = 'bool'; Default = $true; Since = '1.0.0'
           Tip = 'Return the 0-1 distance from the hub with every pick (Result.Distance).' }
        @{ Key = 'Value2DMode'; Step = 'Behavior'; Type = 'enum'; Choices = @('None', 'ColorWheel', 'DualIndex', 'XY'); Default = 'ColorWheel'; Since = '1.0.0'
           Tip = 'What the value gesture returns: a color (angle = hue, distance = saturation), a column/row pair, or raw X/Y.' }
        @{ Key = 'ValueColumns'; Step = 'Behavior'; Type = 'int'; Default = 8; Min = 1; Max = 64; Since = '1.0.0'
           Tip = 'DualIndex: number of columns around the pie.' }
        @{ Key = 'ValueRows'; Step = 'Behavior'; Type = 'int'; Default = 5; Min = 1; Max = 32; Since = '1.0.0'
           Tip = 'DualIndex: number of rows from the hub to the edge.' }
        @{ Key = 'Renderer'; Step = 'Behavior'; Type = 'enum'; Choices = @('Pie', 'ContextMenu'); Default = 'Pie'; Since = '1.0.0'
           Tip = 'Show the menu as a pie or as a standard context menu; both return the same results.' }

        # ---- Mouse & Keyboard -----------------------------------------------------------------
        @{ Key = 'UseGlobalInput'; Step = 'Input'; Type = 'bool'; Default = $true; Since = '1.0.0'
           Tip = 'Use the mouse and keyboard bindings from the Settings tab. Turn off to give this menu its own.' }
        @{ Key = 'OpenGesture'; Step = 'Input'; Type = 'gesture'; Default = 'RightClick'; Since = '1.0.0'
           Tip = 'Opens the menu on its target (Register-PieMenu).' }
        @{ Key = 'OpenMode'; Step = 'Input'; Type = 'enum'; Choices = @('Click', 'PressDragRelease'); Default = 'Click'; Since = '1.0.0'
           Tip = 'Click: open, then click an item. PressDragRelease: hold the button, move toward an item and release.' }
        @{ Key = 'InvokeGesture'; Step = 'Input'; Type = 'gesture'; Default = 'LeftClick'; Since = '1.0.0'
           Tip = 'Picks the item under the pointer.' }
        @{ Key = 'MoveGesture'; Step = 'Input'; Type = 'gesture'; Default = 'RightDrag'; Since = '1.0.0'
           Tip = 'Moves the open menu.' }
        @{ Key = 'ResizeGesture'; Step = 'Input'; Type = 'gesture'; Default = 'Ctrl+Wheel'; Since = '1.0.0'
           Tip = 'Resizes the open menu.' }
        @{ Key = 'WheelAction'; Step = 'Input'; Type = 'enum'; Choices = @('None', 'CycleItems', 'CycleRings', 'Resize'); Default = 'CycleItems'; Since = '1.0.0'
           Tip = 'What the plain mouse wheel does while the menu is open.' }
        @{ Key = 'PinGesture'; Step = 'Input'; Type = 'gesture'; Default = 'MiddleClick'; Since = '1.0.0'
           Tip = 'Pins or unpins the menu.' }
        @{ Key = 'ValueGesture'; Step = 'Input'; Type = 'gesture'; Default = 'MiddleHold'; Since = '1.0.0'
           Tip = 'Hold to pick a 2D value (see Value2DMode); release to commit.' }
        @{ Key = 'HoldMs'; Step = 'Input'; Type = 'int'; Default = 300; Min = 100; Max = 2000; Since = '1.0.0'
           Tip = 'A button held this long is a Hold; released sooner it is a Click.' }
        @{ Key = 'DragThreshold'; Step = 'Input'; Type = 'number'; Default = 4; Min = 1; Max = 40; Since = '1.0.0'
           Tip = 'Pixels the pointer must move with a button down before it counts as a drag.' }
        @{ Key = 'ResizeStep'; Step = 'Input'; Type = 'number'; Default = 20; Min = 2; Max = 200; Since = '1.0.0'
           Tip = 'Diameter change per wheel notch or Ctrl+Plus / Ctrl+Minus.' }
        @{ Key = 'RememberSize'; Step = 'Input'; Type = 'bool'; Default = $true; Since = '1.0.0'
           Tip = 'Reopen the menu at the size it was last resized to.' }
        @{ Key = 'KeyboardNav'; Step = 'Input'; Type = 'bool'; Default = $true; Since = '1.0.0'
           Tip = 'Arrow keys and the number pad point at items; Tab moves to the next item.' }
        @{ Key = 'AccessKeys'; Step = 'Input'; Type = 'bool'; Default = $true; Since = '1.0.0'
           Tip = 'Letters and digits pick items (the AccessKey property, else the first letter of the label).' }
        @{ Key = 'EscBack'; Step = 'Input'; Type = 'bool'; Default = $true; Since = '1.0.0'
           Tip = 'Esc closes the open cascade first, then the menu.' }
        @{ Key = 'PinKey'; Step = 'Input'; Type = 'key'; Default = 'Ctrl+P'; Since = '1.0.0'
           Tip = 'Key that pins or unpins the open menu.' }

        # ---- Code -----------------------------------------------------------------------------
        @{ Key = 'Engine'; Step = 'Code'; Type = 'enum'; Choices = @('5.1', '7.x'); Default = '5.1'; Scope = 'Codegen'; Since = '1.0.0'
           Tip = 'PowerShell version the generated script targets.' }
        @{ Key = 'OutputMode'; Step = 'Code'; Type = 'enum'; Choices = @('Module', 'Standalone'); Default = 'Module'; Scope = 'Codegen'; Since = '1.0.0'
           Tip = 'Module: import the pinned PieMenu modules. Standalone: embed the module source in the script.' }
        @{ Key = 'Comments'; Step = 'Code'; Type = 'enum'; Choices = @('All', 'Changed'); Default = 'All'; Scope = 'Codegen'; Since = '1.0.0'
           Tip = 'All: list every setting with a comment. Changed: only settings that differ from the defaults.' }
        @{ Key = 'IncludeSnapshot'; Step = 'Code'; Type = 'bool'; Default = $false; Scope = 'Codegen'; Since = '1.0.0'
           Tip = 'Add a static picture of the pie to the XAML (for designers).' }
        @{ Key = 'WindowWidth'; Step = 'Code'; Type = 'number'; Default = 820; Min = 300; Max = 3000; Scope = 'Codegen'; Since = '1.0.0'
           Tip = 'Width of the generated sample window.' }
        @{ Key = 'WindowHeight'; Step = 'Code'; Type = 'number'; Default = 540; Min = 200; Max = 2000; Scope = 'Codegen'; Since = '1.0.0'
           Tip = 'Height of the generated sample window.' }
    )
}
