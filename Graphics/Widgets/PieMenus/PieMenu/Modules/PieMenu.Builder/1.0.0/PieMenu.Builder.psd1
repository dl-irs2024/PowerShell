@{
    RootModule           = 'PieMenu.Builder.psm1'
    ModuleVersion        = '1.0.0'
    GUID                 = '5910ff04-e9da-4c14-865f-57495152c7a1'
    Author               = 'PieMenus project'
    Copyright            = ''
    Description          = 'PieMenu Builder: syntax-colored code panes with line numbers and zoom, and code generation of commented XAML and PowerShell 5.1 / 7.x for a configured pie menu.'
    PowerShellVersion    = '5.1'
    CompatiblePSEditions = @('Desktop', 'Core')
    RequiredModules      = @(
        @{ ModuleName = 'PieMenu.Core'; RequiredVersion = '1.0.0'; GUID = '8ab3c889-ce5f-4545-ad2f-13d5798d5bc8' }
        @{ ModuleName = 'PieMenu.Wpf'; RequiredVersion = '1.0.0'; GUID = '84fcc57c-a99d-46ed-9049-8d9202523911' }
    )
    FunctionsToExport    = @(
        'Get-PieMenuBuilderVersion', 'New-PieCodePane', 'Set-PieCodePaneText', 'Set-PieCodePaneZoom', 'Get-PieCodePaneText', 'Copy-PieText',
        'Export-PieMenuCode', 'ConvertTo-PieAsciiXml'
    )
    CmdletsToExport      = @()
    VariablesToExport    = @()
    AliasesToExport      = @()
    PrivateData          = @{
        PSData = @{
            Tags         = @('PieMenu', 'Menu', 'WPF', 'CodeGen')
            ReleaseNotes = 'See CHANGELOG.md in the PieMenu folder.'
        }
    }
}
