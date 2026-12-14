@{
    RootModule           = 'PieMenu.Wpf.psm1'
    ModuleVersion        = '1.0.0'
    GUID                 = '84fcc57c-a99d-46ed-9049-8d9202523911'
    Author               = 'PieMenus project'
    Copyright            = ''
    Description          = 'WPF renderer for PieMenu.Core: pie menus in a Popup or torn-off window, cascades, pin, move, resize, 2D values, and a standard ContextMenu renderer that returns the same results.'
    PowerShellVersion    = '5.1'
    CompatiblePSEditions = @('Desktop', 'Core')
    RequiredModules      = @(
        @{ ModuleName = 'PieMenu.Core'; RequiredVersion = '1.0.0'; GUID = '8ab3c889-ce5f-4545-ad2f-13d5798d5bc8' }
    )
    FunctionsToExport    = @(
        'Get-PieMenuWpfVersion', 'New-PieMenu', 'Show-PieMenu', 'Hide-PieMenu', 'Register-PieMenu', 'Unregister-PieMenu',
        'Set-PieMenuSettings', 'Set-PieMenuTheme', 'Set-PieMenuDiameter', 'Move-PieMenu', 'Switch-PieMenuPin', 'Invoke-PieMenuTearOff',
        'Invoke-PiePointer', 'Invoke-PieKey', 'Get-PieMenuPoint', 'Save-PieMenuSnapshot', 'Get-PieMenuVisual',
        'ConvertTo-PieContextMenu', 'Show-PieContextMenu', 'ConvertFrom-WpfContextMenu', 'Invoke-PieWpfMenuItem',
        'ConvertFrom-PieResources', 'ConvertTo-PieBrush', 'ConvertTo-PieWpfColor', 'New-PieSectorGeometry'
    )
    CmdletsToExport      = @()
    VariablesToExport    = @()
    AliasesToExport      = @()
    PrivateData          = @{
        PSData = @{
            Tags         = @('PieMenu', 'Menu', 'WPF', 'UI')
            ReleaseNotes = 'See CHANGELOG.md in the PieMenu folder.'
        }
    }
}
