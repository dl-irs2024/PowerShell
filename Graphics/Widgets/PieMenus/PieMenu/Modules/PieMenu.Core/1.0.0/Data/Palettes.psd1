# Palettes.psd1 - color palettes for color categories.
#
# Naming a palette (Palette = 'OkabeIto') sets PaletteColors. ColorBy decides which color a
# wedge gets: Index (position), Ring, Category (item Category, in order of first use) or Item
# (the item's own Color). Colors repeat when there are more wedges than colors.
@{
    Palettes = @{
        None      = @{ Label = 'None (theme colors)';            Colors = @() }
        OkabeIto  = @{ Label = 'Okabe-Ito (color-blind safe)';   Colors = @('#E69F00', '#56B4E9', '#009E73', '#F0E442', '#0072B2', '#D55E00', '#CC79A7', '#999999') }
        Tableau10 = @{ Label = 'Tableau 10';                     Colors = @('#4E79A7', '#F28E2B', '#E15759', '#76B7B2', '#59A14F', '#EDC948', '#B07AA1', '#FF9DA7', '#9C755F', '#BAB0AC') }
        Pastel    = @{ Label = 'Pastel';                         Colors = @('#A8D8EA', '#AA96DA', '#FCBAD3', '#FFFFD2', '#B5EAD7', '#C7CEEA', '#FFDAC1', '#E2F0CB') }
        Ocean     = @{ Label = 'Ocean';                          Colors = @('#0B3C5D', '#1D5F86', '#328CC1', '#2E8B99', '#145374', '#1B6F8C', '#0F4C75', '#3282B8') }
        Sunset    = @{ Label = 'Sunset';                         Colors = @('#6A2C70', '#B83B5E', '#C9485B', '#E8505B', '#8E3B6E', '#A63D61', '#57234F', '#D35D6E') }
        Rainbow   = @{ Label = 'Rainbow';                        Colors = @('#E6194B', '#F58231', '#FFE119', '#3CB44B', '#42D4F4', '#4363D8', '#911EB4', '#F032E6') }
        Earth     = @{ Label = 'Earth';                          Colors = @('#7F5539', '#9C6644', '#B08968', '#606C38', '#283618', '#DDA15E', '#BC6C25', '#6B705C') }
        Mono      = @{ Label = 'Mono grays';                     Colors = @('#2E2E2E', '#3D3D3D', '#4C4C4C', '#5B5B5B', '#6A6A6A', '#797979') }
    }
}
