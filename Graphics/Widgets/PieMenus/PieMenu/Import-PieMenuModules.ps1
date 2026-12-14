<#
.SYNOPSIS
    Loads the pinned PieMenu modules for this process.

.DESCRIPTION
    Adds this folder's Modules directory to the front of $env:PSModulePath for the current
    process only (nothing is installed or written), then imports each module with
    -RequiredVersion taken from PieMenu.Versions.psd1, or from -Pins.

    Several versions of a module can live side by side in Modules\<Name>\<Version>\. Apps load
    exactly the version they were tested with, so a newer version never breaks them.

.EXAMPLE
    . "$PSScriptRoot\Import-PieMenuModules.ps1"                      # Core + Wpf + Builder
.EXAMPLE
    & "$PSScriptRoot\Import-PieMenuModules.ps1" -Module Core         # headless use / tests
.EXAMPLE
    & .\Import-PieMenuModules.ps1 -Pins @{ 'PieMenu.Core' = '1.0.1' } -PassThru
#>
[CmdletBinding()]
param(
    [ValidateSet('Core', 'Wpf', 'Builder')]
    [string[]]$Module = @('Core', 'Wpf', 'Builder'),

    # Overrides for individual pins, e.g. @{ 'PieMenu.Core' = '1.0.1' }.
    [hashtable]$Pins,

    # Re-import even if the module is already loaded (development use).
    [switch]$Force,

    [switch]$PassThru
)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$modulesDir = Join-Path $root 'Modules'
$pinFile = Join-Path $root 'PieMenu.Versions.psd1'

$pinTable = Import-PowerShellDataFile -Path $pinFile
if ($Pins) { foreach ($k in $Pins.Keys) { $pinTable[$k] = $Pins[$k] } }

# Prepend Modules\ to PSModulePath for this process only.
$sep = [IO.Path]::PathSeparator
$parts = @($env:PSModulePath -split [regex]::Escape([string]$sep) | Where-Object { $_ })
if ($parts -notcontains $modulesDir) {
    $env:PSModulePath = (@($modulesDir) + $parts) -join $sep
}

# Wpf needs Core, and Builder needs Core + Wpf; load in dependency order.
$order = @('Core', 'Wpf', 'Builder') | Where-Object { $Module -contains $_ }
$loaded = @()
foreach ($short in $order) {
    $name = "PieMenu.$short"
    $version = [string]$pinTable[$name]
    if (-not $version) { throw "No pinned version for $name in $pinFile" }
    $already = Get-Module -Name $name | Where-Object { $_.Version -eq [version]$version }
    if ($already -and -not $Force) {
        $loaded += $already
        continue
    }
    $loaded += Import-Module -Name $name -RequiredVersion $version -Global -Force:$Force -PassThru -ErrorAction Stop
}

if ($PassThru) { $loaded }
