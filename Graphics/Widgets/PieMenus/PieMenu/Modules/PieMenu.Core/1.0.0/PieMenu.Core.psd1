@{
    RootModule           = 'PieMenu.Core.psm1'
    ModuleVersion        = '1.0.0'
    GUID                 = '8ab3c889-ce5f-4545-ad2f-13d5798d5bc8'
    Author               = 'PieMenus project'
    Copyright            = ''
    Description          = 'UI-free pie menu model: items, schema-driven settings, layouts, hit testing, gestures and the session state machine that returns PieMenuResult objects. No WPF needed.'
    PowerShellVersion    = '5.1'
    CompatiblePSEditions = @('Desktop', 'Core')
    FunctionsToExport    = @(
        'Get-PieMenuCoreVersion', 'Get-PieMenuData', 'Set-PieMenuData', 'Get-PieMenuSchema', 'Get-PieMenuBundle', 'Get-PieSettingChoices',
        'Copy-PieMenuObject', 'ConvertTo-PieHashtable', 'ConvertTo-PieBool', 'ConvertTo-PieNumber', 'Get-PieClamp',
        'ConvertFrom-PieColor', 'ConvertTo-PieColorText', 'Test-PieColorText', 'Get-PieColorBlend', 'Get-PieLuminance',
        'Get-PieContrastColor', 'Get-PieAutoColor', 'ConvertFrom-PieHsv', 'ConvertTo-PieIconText',
        'Get-PieMenuDefaultSettings', 'Merge-PieMenuSettings', 'Update-PieMenuSettings', 'Compare-PieMenuSettings', 'Test-PieSameValue',
        'Test-PieMenuSettings', 'Export-PieMenuSettings', 'Import-PieMenuSettings',
        'ConvertTo-PieMenuModel', 'Get-PieMenuNodes', 'Get-PieMenuNode', 'Get-PieMenuLevel', 'ConvertTo-PieMenuItemData',
        'Get-PieCannedItems', 'Get-PieMenuPreset', 'Save-PieMenuPreset',
        'Get-PieLayout', 'Get-PieHit', 'Select-PieWedgeByAngle', 'Select-PieNextWedge', 'Find-PieAccessKeyItem',
        'Get-PieCascadePlacement', 'Get-PieValue2D',
        'ConvertFrom-PieGesture', 'ConvertTo-PieGestureText', 'Resolve-PieGesture', 'ConvertFrom-PieKeyGesture', 'Resolve-PieKey',
        'New-PieSession', 'Invoke-PieAction', 'New-PieMenuResult', 'Test-PieItemChecked', 'Test-PieItemSelected', 'Invoke-PieCallback',
        'ConvertTo-PieMenuLiteral', 'Export-PieMenuSettingsDoc'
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
