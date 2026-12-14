# Themes.psd1 - color themes, border presets and font presets.
#
# Each entry is a bundle: naming it in a setting layer (Theme = 'Dark') copies its Settings into
# that layer before the layer's own keys apply, so explicit keys still win. A theme can name a
# Palette and a Border bundle too. Colors are '#RRGGBB', '#AARRGGBB', a WPF color name,
# 'SystemColors.<Name>' (Window, WindowText, Highlight, HighlightText, GrayText, Control,
# ControlText, HotTrack) or, where the schema allows it, 'Auto'.
# To add a theme, copy an entry and see EXTENDING.md.
@{
    Themes = @{
        Default = @{
            Label = 'Default (teal)'
            Tip   = 'The original MyPieMenu colors: deep teal wedges with a cyan hub ring.'
            Settings = @{
                Palette = 'None'; ColorBy = 'Index'; GradientMode = 'None'; GradientStrength = 0.25; Border = 'Standard'
                WedgeFill = '#19465D'; WedgeFillAlt = '#235872'; HoverFill = '#167D9C'; SelectedFill = '#2C8DA6'
                DisabledFill = '#48525D'; WedgeStroke = '#0E2635'
                TextColor = '#F7FAFC'; HoverText = '#FFFFFF'; DisabledText = '#B9C2CB'
                HubFill = '#102C3D'; HubStroke = '#5BD6E8'; HubText = '#F7FAFC'
                AccentColor = '#5BD6E8'; GlowColor = '#5BD6E8'; BackdropFill = '#00000000'
                MenuOpacity = 1; WedgeOpacity = 0.96; HoverOpacity = 1; SelectionOpacity = 0.95
            }
        }
        LightPastel = @{
            Label = 'Light pastel'
            Tip   = 'Soft lavender, matching the PowerShell Animations workbench.'
            Settings = @{
                Palette = 'None'; ColorBy = 'Index'; GradientMode = 'None'; GradientStrength = 0.2; Border = 'Hairline'
                WedgeFill = '#ECEAF6'; WedgeFillAlt = '#E2DEF2'; HoverFill = '#C9C1EA'; SelectedFill = '#B8AEE3'
                DisabledFill = '#F2F2F2'; WedgeStroke = '#B8B2D6'
                TextColor = '#2B2840'; HoverText = '#1A1730'; DisabledText = '#9A98A6'
                HubFill = '#D5D0EA'; HubStroke = '#8E85C2'; HubText = '#2B2840'
                AccentColor = '#6C5FB0'; GlowColor = '#8E85C2'; BackdropFill = '#00000000'
                MenuOpacity = 1; WedgeOpacity = 0.97; HoverOpacity = 1; SelectionOpacity = 0.95
            }
        }
        Dark = @{
            Label = 'Dark'
            Tip   = 'Dark gray wedges with a blue selection, like a dark-mode editor.'
            Settings = @{
                Palette = 'None'; ColorBy = 'Index'; GradientMode = 'None'; GradientStrength = 0.2; Border = 'Hairline'
                WedgeFill = '#2D2D30'; WedgeFillAlt = '#333337'; HoverFill = '#094771'; SelectedFill = '#0E639C'
                DisabledFill = '#3A3A3A'; WedgeStroke = '#1E1E1E'
                TextColor = '#E6E6E6'; HoverText = '#FFFFFF'; DisabledText = '#7A7A7A'
                HubFill = '#1E1E1E'; HubStroke = '#0E639C'; HubText = '#E6E6E6'
                AccentColor = '#3794FF'; GlowColor = '#3794FF'; BackdropFill = '#00000000'
                MenuOpacity = 1; WedgeOpacity = 0.97; HoverOpacity = 1; SelectionOpacity = 0.95
            }
        }
        HighContrast = @{
            Label = 'High contrast (system)'
            Tip   = 'Uses the Windows high contrast colors. Chosen automatically when AutoHighContrast is on.'
            Settings = @{
                Palette = 'None'; ColorBy = 'Index'; GradientMode = 'None'; GradientStrength = 0; Border = 'Bold'
                WedgeFill = 'SystemColors.Window'; WedgeFillAlt = 'SystemColors.Window'
                HoverFill = 'SystemColors.Highlight'; SelectedFill = 'SystemColors.Highlight'
                DisabledFill = 'SystemColors.Window'; WedgeStroke = 'SystemColors.WindowText'
                TextColor = 'SystemColors.WindowText'; HoverText = 'SystemColors.HighlightText'; DisabledText = 'SystemColors.GrayText'
                HubFill = 'SystemColors.Window'; HubStroke = 'SystemColors.WindowText'; HubText = 'SystemColors.WindowText'
                AccentColor = 'SystemColors.Highlight'; GlowColor = 'SystemColors.Highlight'; BackdropFill = '#00000000'
                MenuOpacity = 1; WedgeOpacity = 1; HoverOpacity = 1; SelectionOpacity = 1
            }
        }
        HCBlackYellow = @{
            Label = 'High contrast black/yellow'
            Tip   = 'Yellow on black with thick outlines, for low vision.'
            Settings = @{
                Palette = 'None'; ColorBy = 'Index'; GradientMode = 'None'; GradientStrength = 0; Border = 'Bold'
                WedgeFill = '#000000'; WedgeFillAlt = '#000000'; HoverFill = '#FFFF00'; SelectedFill = '#00FFFF'
                DisabledFill = '#000000'; WedgeStroke = '#FFFF00'
                TextColor = '#FFFF00'; HoverText = '#000000'; DisabledText = '#808080'
                HubFill = '#000000'; HubStroke = '#FFFF00'; HubText = '#FFFF00'
                AccentColor = '#00FFFF'; GlowColor = '#FFFF00'; BackdropFill = '#00000000'
                MenuOpacity = 1; WedgeOpacity = 1; HoverOpacity = 1; SelectionOpacity = 1
            }
        }
        Ocean = @{
            Label = 'Ocean (gradient)'
            Tip   = 'Blues and teals with a radial gradient and a soft glow.'
            Settings = @{
                Palette = 'Ocean'; ColorBy = 'Index'; GradientMode = 'Radial'; GradientStrength = 0.35; Border = 'Glow'
                WedgeFill = '#0B3C5D'; WedgeFillAlt = '#1D5F86'; HoverFill = 'Auto'; SelectedFill = 'Auto'
                DisabledFill = '#3E5566'; WedgeStroke = '#08263B'
                TextColor = '#F2F9FF'; HoverText = '#FFFFFF'; DisabledText = '#A9B8C4'
                HubFill = '#062538'; HubStroke = '#59C3C3'; HubText = '#F2F9FF'
                AccentColor = '#59C3C3'; GlowColor = '#3FA7D6'; BackdropFill = '#00000000'
                MenuOpacity = 1; WedgeOpacity = 0.95; HoverOpacity = 1; SelectionOpacity = 0.95
            }
        }
        Sunset = @{
            Label = 'Sunset (gradient)'
            Tip   = 'Plum, rose and orange with a linear gradient.'
            Settings = @{
                Palette = 'Sunset'; ColorBy = 'Index'; GradientMode = 'Linear'; GradientStrength = 0.4; Border = 'Standard'
                WedgeFill = '#6A2C70'; WedgeFillAlt = '#B83B5E'; HoverFill = 'Auto'; SelectedFill = 'Auto'
                DisabledFill = '#5A4A5E'; WedgeStroke = '#3E1F47'
                TextColor = '#FFF8F0'; HoverText = '#FFFFFF'; DisabledText = '#C9B8C4'
                HubFill = '#3E1F47'; HubStroke = '#F9ED69'; HubText = '#FFF8F0'
                AccentColor = '#F9ED69'; GlowColor = '#F08A5D'; BackdropFill = '#00000000'
                MenuOpacity = 1; WedgeOpacity = 0.96; HoverOpacity = 1; SelectionOpacity = 0.95
            }
        }
        OkabeIto = @{
            Label = 'Okabe-Ito (color-blind safe)'
            Tip   = 'The Okabe-Ito palette, distinguishable with common color vision deficiencies; labels pick black or white.'
            Settings = @{
                Palette = 'OkabeIto'; ColorBy = 'Index'; GradientMode = 'None'; GradientStrength = 0.2; Border = 'Standard'
                WedgeFill = '#E69F00'; WedgeFillAlt = '#56B4E9'; HoverFill = 'Auto'; SelectedFill = 'Auto'
                DisabledFill = '#BBBBBB'; WedgeStroke = '#FFFFFF'
                TextColor = 'Auto'; HoverText = 'Auto'; DisabledText = '#555555'
                HubFill = '#222222'; HubStroke = '#F0E442'; HubText = '#FFFFFF'
                AccentColor = '#F0E442'; GlowColor = '#F0E442'; BackdropFill = '#00000000'
                MenuOpacity = 1; WedgeOpacity = 1; HoverOpacity = 1; SelectionOpacity = 1
            }
        }
        Mono = @{
            Label = 'Mono'
            Tip   = 'Neutral grays.'
            Settings = @{
                Palette = 'None'; ColorBy = 'Index'; GradientMode = 'None'; GradientStrength = 0.2; Border = 'Standard'
                WedgeFill = '#3C3C3C'; WedgeFillAlt = '#464646'; HoverFill = '#6E6E6E'; SelectedFill = '#8A8A8A'
                DisabledFill = '#2E2E2E'; WedgeStroke = '#1E1E1E'
                TextColor = '#F0F0F0'; HoverText = '#FFFFFF'; DisabledText = '#8C8C8C'
                HubFill = '#2A2A2A'; HubStroke = '#BDBDBD'; HubText = '#F0F0F0'
                AccentColor = '#E0E0E0'; GlowColor = '#BDBDBD'; BackdropFill = '#00000000'
                MenuOpacity = 1; WedgeOpacity = 0.96; HoverOpacity = 1; SelectionOpacity = 0.95
            }
        }
        Glass = @{
            Label = 'Glass (translucent)'
            Tip   = 'Frosted translucent wedges that let the content show through.'
            Settings = @{
                Palette = 'None'; ColorBy = 'Index'; GradientMode = 'Radial'; GradientStrength = 0.3; Border = 'Hairline'
                WedgeFill = '#73FFFFFF'; WedgeFillAlt = '#66FFFFFF'; HoverFill = '#C0FFFFFF'; SelectedFill = '#A0BDE0FF'
                DisabledFill = '#40FFFFFF'; WedgeStroke = '#B0FFFFFF'
                TextColor = '#102030'; HoverText = '#000000'; DisabledText = '#60708090'
                HubFill = '#99FFFFFF'; HubStroke = '#E0FFFFFF'; HubText = '#102030'
                AccentColor = '#2F80ED'; GlowColor = '#80FFFFFF'; BackdropFill = '#26000000'
                MenuOpacity = 0.94; WedgeOpacity = 0.9; HoverOpacity = 1; SelectionOpacity = 0.95
            }
        }
    }

    Borders = @{
        None       = @{ Label = 'None';        Tip = 'No outlines.';                    Settings = @{ BorderThickness = 0;    BorderDash = ''; BorderDouble = $false; GlowRadius = 0;  HubStrokeThickness = 0 } }
        Hairline   = @{ Label = 'Hairline';    Tip = 'Thin outlines.';                  Settings = @{ BorderThickness = 0.75; BorderDash = ''; BorderDouble = $false; GlowRadius = 0;  HubStrokeThickness = 1 } }
        Standard   = @{ Label = 'Standard';    Tip = 'Medium outlines (the default).';  Settings = @{ BorderThickness = 1.5;  BorderDash = ''; BorderDouble = $false; GlowRadius = 0;  HubStrokeThickness = 2 } }
        Bold       = @{ Label = 'Bold';        Tip = 'Thick outlines for contrast.';    Settings = @{ BorderThickness = 3;    BorderDash = ''; BorderDouble = $false; GlowRadius = 0;  HubStrokeThickness = 3 } }
        DoubleRing = @{ Label = 'Double ring'; Tip = 'A second ring outside the pie.';  Settings = @{ BorderThickness = 1.25; BorderDash = ''; BorderDouble = $true;  GlowRadius = 0;  HubStrokeThickness = 2 } }
        Glow       = @{ Label = 'Glow';        Tip = 'Soft glow in GlowColor.';         Settings = @{ BorderThickness = 1;    BorderDash = ''; BorderDouble = $false; GlowRadius = 14; HubStrokeThickness = 2 } }
        Dashed     = @{ Label = 'Dashed';      Tip = 'Dashed outlines.';                Settings = @{ BorderThickness = 1.5;  BorderDash = '4 2'; BorderDouble = $false; GlowRadius = 0; HubStrokeThickness = 2 } }
    }

    # All families below are installed with Windows 11.
    Fonts = @{
        Default     = @{ Label = 'Segoe UI SemiBold 13 (default)'; Settings = @{ FontFamily = 'Segoe UI'; FontSize = 13; FontWeight = 'SemiBold' } }
        Modern      = @{ Label = 'Segoe UI Variable Display 13';   Settings = @{ FontFamily = 'Segoe UI Variable Display'; FontSize = 13; FontWeight = 'Medium' } }
        Condensed   = @{ Label = 'Bahnschrift 13';                 Settings = @{ FontFamily = 'Bahnschrift'; FontSize = 13; FontWeight = 'Normal' } }
        Office      = @{ Label = 'Calibri 14';                     Settings = @{ FontFamily = 'Calibri'; FontSize = 14; FontWeight = 'Normal' } }
        Classic     = @{ Label = 'Georgia 13';                     Settings = @{ FontFamily = 'Georgia'; FontSize = 13; FontWeight = 'Normal' } }
        Serif       = @{ Label = 'Cambria 14';                     Settings = @{ FontFamily = 'Cambria'; FontSize = 14; FontWeight = 'Normal' } }
        Readable    = @{ Label = 'Verdana 12';                     Settings = @{ FontFamily = 'Verdana'; FontSize = 12; FontWeight = 'Normal' } }
        Code        = @{ Label = 'Cascadia Code 12';               Settings = @{ FontFamily = 'Cascadia Code'; FontSize = 12; FontWeight = 'Normal' } }
        Mono        = @{ Label = 'Consolas 13';                    Settings = @{ FontFamily = 'Consolas'; FontSize = 13; FontWeight = 'Normal' } }
        Handwritten = @{ Label = 'Segoe Print 12';                 Settings = @{ FontFamily = 'Segoe Print'; FontSize = 12; FontWeight = 'Normal' } }
        Large       = @{ Label = 'Segoe UI SemiBold 16';           Settings = @{ FontFamily = 'Segoe UI'; FontSize = 16; FontWeight = 'SemiBold' } }
        Compact     = @{ Label = 'Segoe UI 11';                    Settings = @{ FontFamily = 'Segoe UI'; FontSize = 11; FontWeight = 'Normal' } }
    }
}
