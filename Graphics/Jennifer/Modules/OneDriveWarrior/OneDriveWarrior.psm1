# OneDriveWarrior.psm1 - Jennifer's Funbench work area plugin.
# Views: Dashboard (stats), Cleanup (large / old / duplicate files), Cartoon (battle scene), GraphAPI (Microsoft Graph).
# Scanning never opens cloud-only files, so it never triggers downloads. Hashing is limited to local files.
# ASCII-only on purpose (Windows PowerShell 5.1).

$script:Ctx = $null
$script:LastScan = $null
$script:UI = @{}
$script:Refresh = $null
$script:Graph = @{ Connected = $false; Account = ''; Drive = $null; Items = $null; ItemsTitle = '' }

#region Helpers ----------------------------------------------------------------------------------

function Get-OneDriveRoot {
    foreach ($v in @($env:OneDriveCommercial, $env:OneDrive, $env:OneDriveConsumer)) {
        if ($v -and (Test-Path -LiteralPath $v)) { return $v }
    }
    return (Join-Path $env:USERPROFILE 'OneDrive')
}

function Format-FunSize([double]$Bytes) {
    if ($Bytes -ge 1TB) { return '{0:N2} TB' -f ($Bytes / 1TB) }
    if ($Bytes -ge 1GB) { return '{0:N2} GB' -f ($Bytes / 1GB) }
    if ($Bytes -ge 1MB) { return '{0:N1} MB' -f ($Bytes / 1MB) }
    if ($Bytes -ge 1KB) { return '{0:N0} KB' -f ($Bytes / 1KB) }
    return '{0:N0} B' -f $Bytes
}

function Write-OdLog([string]$Message, [string]$Level = 'Info') { & $script:Ctx.Log $Message $Level }
function Set-OdStatus([string]$Message) { & $script:Ctx.Status $Message }

# Screen tip text for the things the warrior draws (title => body).
$script:OdTips = @{
    'Files'              = 'How many files and folders the scan found under the OneDrive folder.'
    'Total size'         = 'Combined size of every file, both on this device and online-only.'
    'On this device'     = 'Space the files actually use on this disk. Pinned files always stay here.'
    'Online-only'        = 'Files that live only in the cloud. They use no disk space until opened.'
    'Duplicates'         = 'Space wasted by extra copies of the same file (same size and, if enabled, same SHA-256).'
    'Large files'        = 'Files at or above the large file threshold from Settings.'
    'Quota'              = 'Total OneDrive storage on your plan (from Microsoft Graph).'
    'Used'               = 'Storage used in the cloud (from Microsoft Graph).'
    'Remaining'          = 'Cloud storage still free (from Microsoft Graph).'
    'Recycle bin'        = 'Space used by the OneDrive online recycle bin.'
    'State'              = 'Quota state reported by OneDrive: normal, nearing, critical or exceeded.'
    'Biggest top folders' = 'Top-level folders ranked by total size.'
    'Space by age'       = 'How much space is used by files last changed in each age range.'
    'Space by file type' = 'Space used per file extension.'
    'Warrior insights'   = 'Tips the warrior worked out from the last scan.'
    'TabLarge'           = 'Biggest files first. Select some, then Free up space, Keep on device, Recycle or Reveal.'
    'TabOld'             = 'Files not changed for longer than the old file threshold.'
    'TabDups'            = 'Groups of identical files. Select extras picks every copy except the first of each group.'
    'Name'               = 'File name. Double-click a row to open its folder.'
    'Size'               = 'File size.'
    'Modified'           = 'Last changed date.'
    'State column'       = 'Local = on this device, Pinned = always kept here, Cloud = online-only.'
    'Folder'             = 'Folder, relative to the OneDrive root.'
}

function Set-OdTip($Element, [string]$Title, [string]$Text) {
    if (-not $Text) { $Text = $script:OdTips[$Title] }
    if (-not $Text) { return }
    if ($script:Ctx.Tip) { & $script:Ctx.Tip $Element $Title $Text } else { $Element.ToolTip = $Text }
}

function New-OdText {
    param([string]$Text, [double]$Size = 13, [string]$Weight = 'Normal', [string]$BrushKey, [string]$Margin = '0')
    $tb = New-Object System.Windows.Controls.TextBlock
    $tb.Text = $Text; $tb.FontSize = $Size; $tb.FontWeight = $Weight; $tb.Margin = $Margin
    $tb.TextWrapping = 'Wrap'
    if ($BrushKey) { & $script:Ctx.Bind $tb ([System.Windows.Controls.TextBlock]::ForegroundProperty) $BrushKey }
    return $tb
}

function New-OdTile {
    # A themed stat tile: caption, big number, optional hint. Returns @{ Tile; Value; Hint }.
    param([string]$Caption, [string]$Value, [string]$BrushKey = 'AccentBrush', [string]$Hint = '')
    $b = New-Object System.Windows.Controls.Border
    & $script:Ctx.Style $b 'Tile'
    $b.MinWidth = 130
    $sp = New-Object System.Windows.Controls.StackPanel
    $bar = New-Object System.Windows.Shapes.Rectangle
    $bar.Height = 6; $bar.RadiusX = 3; $bar.RadiusY = 3; $bar.Margin = '0,0,0,4'
    & $script:Ctx.Bind $bar ([System.Windows.Shapes.Shape]::FillProperty) $BrushKey
    $cap = New-OdText $Caption 12 'Bold' 'SubTextBrush'
    $val = New-OdText $Value 24 'Black' 'ControlFgBrush'
    $hintT = New-OdText $Hint 11 'Normal' 'SubTextBrush'
    foreach ($c in @($bar, $cap, $val, $hintT)) { $null = $sp.Children.Add($c) }
    $b.Child = $sp
    Set-OdTip $b $Caption
    return @{ Tile = $b; Value = $val; Hint = $hintT }
}

function New-OdBars {
    # Horizontal bar chart from items with Label / Value / Text. Colors cycle through the theme palette.
    param($Items, [string]$Title, [int]$Max = 10)
    $sp = New-Object System.Windows.Controls.StackPanel
    $sp.Margin = '4'
    $null = $sp.Children.Add((New-OdText $Title 15 'Bold' 'TextBrush' '0,0,0,6'))
    Set-OdTip $sp.Children[0] $Title
    $list = @($Items | Select-Object -First $Max)
    if ($list.Count -eq 0) { $null = $sp.Children.Add((New-OdText 'Nothing yet - press GO to scan.' 12 'Normal' 'SubTextBrush')); return $sp }
    $top = ($list | Measure-Object -Property Value -Maximum).Maximum
    if ($top -le 0) { $top = 1 }
    $pal = $script:Ctx.Theme.Palette
    $i = 0
    foreach ($it in $list) {
        $g = New-Object System.Windows.Controls.Grid
        $g.Margin = '0,2'
        foreach ($w in @('120', '*', '80')) {
            $cd = New-Object System.Windows.Controls.ColumnDefinition
            $cd.Width = if ($w -eq '*') { New-Object System.Windows.GridLength 1, 'Star' } else { New-Object System.Windows.GridLength ([double]$w) }
            $g.ColumnDefinitions.Add($cd)
        }
        $lbl = New-OdText ([string]$it.Label) 12
        $lbl.TextWrapping = 'NoWrap'; $lbl.TextTrimming = 'CharacterEllipsis'
        $sum = ($list | Measure-Object -Property Value -Sum).Sum
        $pct = if ($sum -gt 0) { '{0:N1}%' -f (100.0 * [double]$it.Value / $sum) } else { '-' }
        Set-OdTip $g ([string]$it.Label) ("{0} - {1} of what is shown in '{2}'." -f [string]$it.Text, $pct, $Title)
        $track = New-Object System.Windows.Controls.Border
        $track.Height = 16; $track.CornerRadius = 8; $track.Margin = '6,0'
        & $script:Ctx.Bind $track ([System.Windows.Controls.Border]::BackgroundProperty) 'PlaceholderBrush'
        $fill = New-Object System.Windows.Controls.Border
        $fill.CornerRadius = 8; $fill.HorizontalAlignment = 'Left'
        $fill.Background = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.ColorConverter]::ConvertFromString($pal[$i % $pal.Count]))
        $fill.Tag = [Math]::Max(0.02, [double]$it.Value / $top)
        $track.Child = $fill
        $track.Add_SizeChanged({ param($s, $e) $s.Child.Width = [Math]::Max(4, $s.ActualWidth * [double]$s.Child.Tag) })
        $val = New-OdText ([string]$it.Text) 12 'Bold'
        $val.HorizontalAlignment = 'Right'
        [System.Windows.Controls.Grid]::SetColumn($track, 1); [System.Windows.Controls.Grid]::SetColumn($val, 2)
        foreach ($c in @($lbl, $track, $val)) { $null = $g.Children.Add($c) }
        $null = $sp.Children.Add($g)
        $i++
    }
    return $sp
}

function New-OdScroll($Content) {
    $sv = New-Object System.Windows.Controls.ScrollViewer
    $sv.VerticalScrollBarVisibility = 'Auto'
    $sv.HorizontalScrollBarVisibility = 'Disabled'
    $sv.Content = $Content
    return $sv
}

function Get-OdSetting([string]$Name, $Default) {
    $v = $script:Ctx.Settings[$Name]
    if ($null -eq $v -or "$v" -eq '') { return $Default }
    return $v
}

#endregion

#region Plugin info -------------------------------------------------------------------------------

function Get-FunbenchPlugin {
    @{
        Name        = 'OneDriveWarrior'
        DisplayName = 'OneDrive Warrior'
        Description = 'Battle OneDrive clutter: scan your OneDrive folder (without downloading cloud-only files), find big, old and duplicate files, free up space and peek at your drive through Microsoft Graph.'
        Version     = '1.0'
        Views       = @('Dashboard', 'Cleanup', 'Cartoon', 'GraphAPI')
        DefaultView = 'Dashboard'
        Settings    = @(
            @{ Name = 'RootPath'; Label = 'OneDrive folder'; Type = 'Path'; Default = (Get-OneDriveRoot); Description = 'Folder to scan (defaults to your OneDrive)' }
            @{ Name = 'MaxItems'; Label = 'Max items per list'; Type = 'Int'; Default = 50; Description = 'How many large / old / duplicate entries to show' }
            @{ Name = 'LargeFileMB'; Label = 'Large file threshold (MB)'; Type = 'Int'; Default = 100 }
            @{ Name = 'OldDays'; Label = 'Old file threshold (days)'; Type = 'Int'; Default = 365 }
            @{ Name = 'HashDuplicates'; Label = 'Confirm duplicates by SHA-256 (local files only)'; Type = 'Bool'; Default = $true }
            @{ Name = 'MaxHashFiles'; Label = 'Max files to hash'; Type = 'Int'; Default = 2000 }
            @{ Name = 'GraphScopes'; Label = 'Graph scopes'; Type = 'String'; Default = 'Files.Read'; Description = 'Comma separated delegated scopes for Connect-MgGraph' }
        )
    }
}

#endregion

#region Scanner (runs in a background runspace - must be self-contained) -------------------------

$script:ScanWork = {
    param($A, $Sync)
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $cloudMask = 0x400000 -bor 0x40000 -bor 0x1000
    $pinnedMask = 0x80000
    $now = Get-Date
    $cutoff = $now.AddDays(-[int]$A.OldDays)
    $largeBytes = [int64]$A.LargeFileMB * 1MB
    $r = @{
        Root = $A.Root; Files = 0; Folders = 0; Bytes = [int64]0; LocalBytes = [int64]0; CloudOnly = 0; CloudBytes = [int64]0
        Pinned = 0; Errors = 0; Cancelled = $false; ScannedAt = $now
    }
    $exts = @{}; $tops = @{}; $bySize = @{}
    $ages = [ordered]@{ 'Last 30 days' = [int64]0; 'Last year' = [int64]0; '1-3 years' = [int64]0; 'Older' = [int64]0 }
    $large = New-Object System.Collections.Generic.List[object]
    $old = New-Object System.Collections.Generic.List[object]
    $rootLen = $A.Root.TrimEnd('\').Length + 1
    $stack = New-Object System.Collections.Generic.Stack[object]
    $stack.Push(@((New-Object System.IO.DirectoryInfo $A.Root), 0, ''))
    while ($stack.Count -gt 0) {
        if ($Sync.Cancel) { $r.Cancelled = $true; break }
        $entry = $stack.Pop()
        $dir = $entry[0]; $depth = $entry[1]; $topName = $entry[2]
        try { $items = $dir.GetFileSystemInfos() } catch { $r.Errors++; continue }
        foreach ($it in $items) {
            $attr = [int]$it.Attributes
            if ($it -is [System.IO.DirectoryInfo]) {
                $r.Folders++
                if ($depth -lt 40) {
                    $tn = if ($depth -eq 0) { $it.Name } else { $topName }
                    $stack.Push(@($it, ($depth + 1), $tn))
                }
                continue
            }
            $r.Files++
            $len = [int64]$it.Length
            $r.Bytes += $len
            $isCloud = ($attr -band $cloudMask) -ne 0
            $isPinned = ($attr -band $pinnedMask) -ne 0
            if ($isCloud) { $r.CloudOnly++; $r.CloudBytes += $len } else { $r.LocalBytes += $len }
            if ($isPinned) { $r.Pinned++ }
            $state = if ($isCloud) { 'Cloud' } elseif ($isPinned) { 'Pinned' } else { 'Local' }
            $ext = $it.Extension.ToLowerInvariant(); if (-not $ext) { $ext = '(none)' }
            if (-not $exts.ContainsKey($ext)) { $exts[$ext] = @{ Count = 0; Bytes = [int64]0 } }
            $exts[$ext].Count++; $exts[$ext].Bytes += $len
            $tk = if ($depth -eq 0) { '(root files)' } else { $topName }
            if (-not $tops.ContainsKey($tk)) { $tops[$tk] = [int64]0 }
            $tops[$tk] += $len
            $age = ($now - $it.LastWriteTime).TotalDays
            if ($age -le 30) { $ages['Last 30 days'] += $len } elseif ($age -le 365) { $ages['Last year'] += $len } elseif ($age -le 1095) { $ages['1-3 years'] += $len } else { $ages['Older'] += $len }
            $rel = if ($it.DirectoryName.Length -ge $rootLen) { $it.DirectoryName.Substring($rootLen) } else { '' }
            $row = $null
            if ($len -ge $largeBytes -or $it.LastWriteTime -lt $cutoff) {
                $row = [pscustomobject]@{ Name = $it.Name; Path = $it.FullName; Folder = $rel; Size = $len; SizeText = ''; Modified = $it.LastWriteTime; State = $state }
            }
            if ($len -ge $largeBytes) { $large.Add($row) }
            if ($it.LastWriteTime -lt $cutoff) { $old.Add($row) }
            if ($len -gt 0) {
                if (-not $bySize.ContainsKey($len)) { $bySize[$len] = New-Object System.Collections.Generic.List[object] }
                $bySize[$len].Add(@($it.FullName, $it.Name, $isCloud, $state, $rel))
            }
            if (($r.Files % 400) -eq 0) { $Sync.Message = "Scanning... $($r.Files) files, $($r.Folders) folders"; $Sync.Progress = $r.Files }
        }
    }
    $fmt = {
        param([double]$b)
        if ($b -ge 1GB) { '{0:N2} GB' -f ($b / 1GB) } elseif ($b -ge 1MB) { '{0:N1} MB' -f ($b / 1MB) } elseif ($b -ge 1KB) { '{0:N0} KB' -f ($b / 1KB) } else { '{0:N0} B' -f $b }
    }
    # Duplicates: same size, then same SHA-256 (local files only) or same name when hashing is off / file is cloud-only.
    $Sync.Message = 'Looking for duplicates...'
    $dups = New-Object System.Collections.Generic.List[object]
    $hashed = 0
    $sha = [System.Security.Cryptography.SHA256]::Create()
    foreach ($size in @($bySize.Keys)) {
        if ($Sync.Cancel) { $r.Cancelled = $true; break }
        $grp = $bySize[$size]
        if ($grp.Count -lt 2) { continue }
        $buckets = @{}
        foreach ($f in $grp) {
            $key = $null
            if ($A.Hash -and -not $f[2] -and $hashed -lt [int]$A.MaxHash) {
                try {
                    $fs = [System.IO.File]::OpenRead($f[0])
                    try { $key = 'H:' + [BitConverter]::ToString($sha.ComputeHash($fs)).Replace('-', '') } finally { $fs.Dispose() }
                    $hashed++
                } catch { $r.Errors++ }
            }
            if (-not $key) { $key = 'N:' + $f[1].ToLowerInvariant() }
            if (-not $buckets.ContainsKey($key)) { $buckets[$key] = New-Object System.Collections.Generic.List[object] }
            $buckets[$key].Add($f)
        }
        foreach ($k in $buckets.Keys) {
            $b = $buckets[$k]
            if ($b.Count -lt 2) { continue }
            $first = $true
            foreach ($f in $b) {
                $dups.Add([pscustomobject]@{
                        Name = $f[1]; Path = $f[0]; Folder = $f[4]; Size = [int64]$size; SizeText = (& $fmt $size); State = $f[3]
                        Group = $k.Substring(0, [Math]::Min(14, $k.Length)); Copies = $b.Count; Wasted = [int64]$size * ($b.Count - 1)
                        Match = $(if ($k.StartsWith('H:')) { 'SHA-256' } else { 'Name+size' }); Keep = $first
                    })
                $first = $false
            }
        }
    }
    $sha.Dispose()
    foreach ($row in $large) { $row.SizeText = & $fmt $row.Size }
    foreach ($row in $old) { $row.SizeText = & $fmt $row.Size }
    $max = [int]$A.MaxItems
    $r.Large = @($large | Sort-Object Size -Descending | Select-Object -First $max)
    $r.Old = @($old | Sort-Object Modified | Select-Object -First $max)
    $dupSorted = @($dups | Sort-Object Wasted, Group -Descending)
    $r.Dups = @($dupSorted | Select-Object -First ($max * 3))
    $r.DupWasted = [int64](($dups | Where-Object { -not $_.Keep } | Measure-Object -Property Size -Sum).Sum)
    $r.DupGroups = @($dups | Select-Object -ExpandProperty Group -Unique).Count
    $r.Hashed = $hashed
    $r.Exts = @($exts.Keys | ForEach-Object { [pscustomobject]@{ Label = $_; Value = $exts[$_].Bytes; Count = $exts[$_].Count; Text = (& $fmt $exts[$_].Bytes) } } | Sort-Object Value -Descending | Select-Object -First 12)
    $r.Tops = @($tops.Keys | ForEach-Object { [pscustomobject]@{ Label = $_; Value = $tops[$_]; Text = (& $fmt $tops[$_]) } } | Sort-Object Value -Descending | Select-Object -First 12)
    $r.Ages = @($ages.Keys | ForEach-Object { [pscustomobject]@{ Label = $_; Value = $ages[$_]; Text = (& $fmt $ages[$_]) } })
    $r.Elapsed = $sw.Elapsed.TotalSeconds
    $Sync.Message = "Scan complete: $($r.Files) files in $([Math]::Round($r.Elapsed, 1)) s"
    [pscustomobject]$r
}

function Start-OdScan {
    $root = [string](Get-OdSetting 'RootPath' (Get-OneDriveRoot))
    if (-not (Test-Path -LiteralPath $root -PathType Container)) {
        Write-OdLog "OneDrive folder not found: $root (set it in Settings)" 'Warn'
        Set-OdStatus 'OneDrive folder not found.'
        return
    }
    $args_ = @{
        Root = (Resolve-Path -LiteralPath $root).ProviderPath; OldDays = [int](Get-OdSetting 'OldDays' 365); LargeFileMB = [int](Get-OdSetting 'LargeFileMB' 100)
        Hash = [bool](Get-OdSetting 'HashDuplicates' $true); MaxHash = [int](Get-OdSetting 'MaxHashFiles' 2000); MaxItems = [int](Get-OdSetting 'MaxItems' 50)
    }
    Write-OdLog "Scanning $($args_.Root) ..."
    $ok = & $script:Ctx.RunAsync $script:ScanWork $args_ {
        param($result, $sync)
        $scan = @($result) | Where-Object { $_ -and $_.PSObject.Properties['Files'] } | Select-Object -Last 1
        if (-not $scan) { Write-OdLog 'Scan returned nothing.' 'Warn'; return }
        $script:LastScan = $scan
        $note = if ($scan.Cancelled) { ' (stopped early)' } else { '' }
        Write-OdLog ("Scan{0}: {1:N0} files, {2}, {3:N0} cloud-only, {4} duplicate groups, {5} errors" -f $note, $scan.Files, (Format-FunSize $scan.Bytes), $scan.CloudOnly, $scan.DupGroups, $scan.Errors)
        if ($script:Refresh) { & $script:Refresh }
    }
}

#endregion

#region Dashboard view ---------------------------------------------------------------------------

function Get-OdClientInfo {
    $proc = Get-Process -Name OneDrive -ErrorAction SilentlyContinue | Select-Object -First 1
    $accounts = @()
    $key = 'HKCU:\Software\Microsoft\OneDrive\Accounts'
    if (Test-Path $key) {
        foreach ($k in Get-ChildItem $key -ErrorAction SilentlyContinue) {
            $p = Get-ItemProperty $k.PSPath -ErrorAction SilentlyContinue
            if ($p -and $p.UserFolder) { $accounts += [pscustomobject]@{ Account = $k.PSChildName; Email = $p.UserEmail; Folder = $p.UserFolder } }
        }
    }
    return [pscustomobject]@{ Running = [bool]$proc; Accounts = $accounts }
}

function Get-OdInsights {
    $s = $script:LastScan
    if (-not $s) { return @('No scan yet. Press GO and let the warrior scout your OneDrive.') }
    $tips = New-Object System.Collections.Generic.List[string]
    if ($s.Files -eq 0) { $tips.Add('This folder is empty. Either very tidy or the wrong folder (check Settings).'); return $tips }
    $cloudPct = if ($s.Bytes -gt 0) { [Math]::Round(100.0 * $s.CloudBytes / $s.Bytes) } else { 0 }
    if ($s.DupWasted -gt 0) { $tips.Add(("Duplicates waste {0} across {1} groups. Cleanup > Duplicates > 'Select extras' then Recycle." -f (Format-FunSize $s.DupWasted), $s.DupGroups)) }
    if ($s.Large.Count -gt 0) {
        $lb = ($s.Large | Measure-Object -Property Size -Sum).Sum
        $tips.Add(("{0} large files hold {1}. Biggest: {2} ({3})." -f $s.Large.Count, (Format-FunSize $lb), $s.Large[0].Name, $s.Large[0].SizeText))
    }
    if ($s.Old.Count -gt 0) { $tips.Add(("{0} files have not changed in {1}+ days. Oldest: {2} ({3:yyyy-MM-dd})." -f $s.Old.Count, (Get-OdSetting 'OldDays' 365), $s.Old[0].Name, $s.Old[0].Modified)) }
    if ($cloudPct -ge 60) { $tips.Add("$cloudPct% of the data is online-only. Your disk thanks you.") }
    elseif ($s.LocalBytes -gt 1GB) { $tips.Add(("Only {0}% is online-only; {1} sits on this device. 'Free up space' on large/old files can reclaim it." -f $cloudPct, (Format-FunSize $s.LocalBytes))) }
    if ($s.Tops.Count -gt 0) { $tips.Add(("Heaviest top folder: {0} ({1})." -f $s.Tops[0].Label, $s.Tops[0].Text)) }
    if ($s.Exts.Count -gt 0) { $tips.Add(("Most space by type: {0} ({1} in {2:N0} files)." -f $s.Exts[0].Label, $s.Exts[0].Text, $s.Exts[0].Count)) }
    if ($s.Errors -gt 0) { $tips.Add("$($s.Errors) items could not be read (permissions or locks).") }
    if ($s.Cancelled) { $tips.Add('Scan was stopped early - numbers are partial.') }
    if ($tips.Count -eq 0) { $tips.Add('All clear. The warrior has nothing to fight today.') }
    return $tips
}

function New-OdDashboardBody {
    $s = $script:LastScan
    $sp = New-Object System.Windows.Controls.StackPanel
    $wrap = New-Object System.Windows.Controls.WrapPanel
    $v = { param($x) if ($s) { $x } else { '-' } }
    $tiles = @(
        (New-OdTile 'Files' (& $v ('{0:N0}' -f $s.Files)) 'AccentBrush' (& $v ('{0:N0} folders' -f $s.Folders)))
        (New-OdTile 'Total size' (& $v (Format-FunSize $s.Bytes)) 'Accent2Brush' 'everything in the folder')
        (New-OdTile 'On this device' (& $v (Format-FunSize $s.LocalBytes)) 'GoBrush' (& $v ('{0:N0} pinned' -f $s.Pinned)))
        (New-OdTile 'Online-only' (& $v (Format-FunSize $s.CloudBytes)) 'VisualizeBrush' (& $v ('{0:N0} files' -f $s.CloudOnly)))
        (New-OdTile 'Duplicates' (& $v (Format-FunSize $s.DupWasted)) 'StopBrush' (& $v ('{0} groups' -f $s.DupGroups)))
        (New-OdTile 'Large files' (& $v ('{0}' -f $s.Large.Count)) 'AnalyzeBrush' ('>= {0} MB' -f (Get-OdSetting 'LargeFileMB' 100)))
    )
    foreach ($t in $tiles) { $null = $wrap.Children.Add($t.Tile) }
    $null = $sp.Children.Add($wrap)

    $grid = New-Object System.Windows.Controls.Grid
    foreach ($i in 1..2) { $grid.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition)) }
    $left = New-Object System.Windows.Controls.StackPanel
    $right = New-Object System.Windows.Controls.StackPanel
    $null = $left.Children.Add((New-OdBars $(if ($s) { $s.Tops } else { @() }) 'Biggest top folders'))
    $null = $left.Children.Add((New-OdBars $(if ($s) { $s.Ages } else { @() }) 'Space by age'))
    $null = $right.Children.Add((New-OdBars $(if ($s) { $s.Exts } else { @() }) 'Space by file type'))
    $ins = New-Object System.Windows.Controls.Border
    & $script:Ctx.Style $ins 'Tile'
    $insSp = New-Object System.Windows.Controls.StackPanel
    $null = $insSp.Children.Add((New-OdText 'Warrior insights' 15 'Bold' 'ControlFgBrush' '0,0,0,4'))
    Set-OdTip $ins 'Warrior insights'
    $script:UI.Insights = New-OdText '' 12 'Normal' 'ControlFgBrush'
    $script:UI.Insights.Text = (Get-OdInsights | ForEach-Object { '* ' + $_ }) -join [Environment]::NewLine
    $null = $insSp.Children.Add($script:UI.Insights)
    $ins.Child = $insSp
    $null = $right.Children.Add($ins)
    [System.Windows.Controls.Grid]::SetColumn($right, 1)
    $null = $grid.Children.Add($left); $null = $grid.Children.Add($right)
    $null = $sp.Children.Add($grid)
    if ($s) { $null = $sp.Children.Add((New-OdText ("Scanned {0:yyyy-MM-dd HH:mm} in {1:N1} s, {2:N0} files hashed." -f $s.ScannedAt, $s.Elapsed, $s.Hashed) 11 'Normal' 'SubTextBrush' '4,8,4,0')) }
    return $sp
}

function Export-OdReport {
    $s = $script:LastScan
    if (-not $s) { Write-OdLog 'Nothing to export yet - scan first.' 'Warn'; return }
    $dir = if ($script:Ctx.SelfTest) { [System.IO.Path]::GetTempPath() } else { $script:Ctx.DataRoot }
    if (-not (Test-Path $dir)) { $null = New-Item -ItemType Directory -Path $dir -Force }
    $file = Join-Path $dir ('OneDriveWarrior-{0:yyyyMMdd-HHmmss}.html' -f (Get-Date))
    $enc = { param($x) [System.Net.WebUtility]::HtmlEncode([string]$x) }
    $rows = { param($list) ($list | ForEach-Object { '<tr><td>{0}</td><td>{1}</td><td>{2:yyyy-MM-dd}</td><td>{3}</td><td>{4}</td></tr>' -f (& $enc $_.Name), $_.SizeText, $_.Modified, $_.State, (& $enc $_.Folder) }) -join "`n" }
    $html = @"
<!DOCTYPE html><html><head><meta charset="utf-8"><title>OneDrive Warrior report</title>
<style>body{font-family:Segoe UI,sans-serif;margin:24px;background:#fafafa}h1{color:#7209B7}table{border-collapse:collapse;margin-bottom:24px}td,th{border:1px solid #ccc;padding:4px 8px}th{background:#eee}</style></head><body>
<h1>OneDrive Warrior report</h1><p>$(& $enc $s.Root) - scanned $($s.ScannedAt)</p>
<ul><li>Files: $($s.Files) in $($s.Folders) folders</li><li>Total: $(Format-FunSize $s.Bytes)</li><li>Local: $(Format-FunSize $s.LocalBytes)</li>
<li>Online-only: $(Format-FunSize $s.CloudBytes)</li><li>Duplicates waste: $(Format-FunSize $s.DupWasted) ($($s.DupGroups) groups)</li></ul>
<h2>Insights</h2><ul>$((Get-OdInsights | ForEach-Object { '<li>' + (& $enc $_) + '</li>' }) -join '')</ul>
<h2>Large files</h2><table><tr><th>Name</th><th>Size</th><th>Modified</th><th>State</th><th>Folder</th></tr>$(& $rows $s.Large)</table>
<h2>Old files</h2><table><tr><th>Name</th><th>Size</th><th>Modified</th><th>State</th><th>Folder</th></tr>$(& $rows $s.Old)</table>
</body></html>
"@
    Set-Content -LiteralPath $file -Value $html -Encoding UTF8
    Write-OdLog "Report saved: $file"
    if ($script:Ctx.SelfTest) { Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue } else { Start-Process $file }
}

function New-OdDashboard {
    $ctx = $script:Ctx
    $dock = New-Object System.Windows.Controls.DockPanel
    $head = New-Object System.Windows.Controls.StackPanel
    [System.Windows.Controls.DockPanel]::SetDock($head, 'Top')
    $null = $head.Children.Add((New-OdText 'OneDrive Warrior - Dashboard' 22 'Black' 'TextBrush'))
    $client = Get-OdClientInfo
    $cl = if ($client.Running) { 'OneDrive client is running' } else { 'OneDrive client is not running' }
    if ($client.Accounts.Count) { $cl += ' - accounts: ' + (($client.Accounts | ForEach-Object { if ($_.Email) { $_.Email } else { $_.Account } }) -join ', ') }
    $null = $head.Children.Add((New-OdText ("Folder: {0}   |   {1}" -f (Get-OdSetting 'RootPath' ''), $cl) 12 'Normal' 'SubTextBrush' '0,0,0,6'))
    Set-OdTip $head.Children[1] 'Scanned folder' 'Change the folder in Settings > Work area. The OneDrive client state comes from the registry.'
    $null = $dock.Children.Add($head)
    $script:UI.Body = New-Object System.Windows.Controls.ContentControl
    $script:UI.Body.Content = New-OdDashboardBody
    $null = $dock.Children.Add((New-OdScroll $script:UI.Body))
    $script:Refresh = { $script:UI.Body.Content = New-OdDashboardBody }

    $ctx.Labels.Go = 'SCAN'; $ctx.Labels['Go.Tip'] = 'Scan the OneDrive folder (no downloads)'
    $ctx.Labels.Analyze = 'Insights'; $ctx.Labels['Analyze.Tip'] = 'Turn the numbers into advice'
    $ctx.Labels.Visualize = 'Cartoon'; $ctx.Labels['Visualize.Tip'] = 'Watch the battle'
    $ctx.Labels.OK = 'Open folder'; $ctx.Labels['OK.Tip'] = 'Open the OneDrive folder in Explorer.'
    $ctx.Labels.P1 = 'Export report'; $ctx.Labels.P2 = 'Client status'; $ctx.Labels.P3 = 'Copy summary'; $ctx.Labels.P4 = '(free slot)'
    $ctx.Labels['P1.Tip'] = 'Save an HTML report of the last scan and open it.'; $ctx.Labels['P2.Tip'] = 'Log whether the OneDrive client runs and which accounts it has.'
    $ctx.Labels['P3.Tip'] = 'Copy a one-line summary of the last scan to the clipboard.'
    $ctx.Actions.Go = { Start-OdScan }
    $ctx.Actions.Analyze = {
        if (-not $script:LastScan) { Write-OdLog 'No scan yet - starting one. Press Insights again when it finishes.'; Start-OdScan; return }
        foreach ($t in Get-OdInsights) { Write-OdLog "Insight: $t" }
        if ($script:UI.Insights) { $script:UI.Insights.Text = (Get-OdInsights | ForEach-Object { '* ' + $_ }) -join [Environment]::NewLine }
    }
    $ctx.Actions.Visualize = { & $script:Ctx.SetView 'Cartoon' }
    $ctx.Actions.OK = {
        $root = Get-OdSetting 'RootPath' ''
        if ($script:Ctx.SelfTest) { Write-OdLog "Would open $root"; return }
        if (Test-Path -LiteralPath $root) { Start-Process explorer.exe -ArgumentList ('"{0}"' -f $root) } else { Write-OdLog "Folder not found: $root" 'Warn' }
    }
    $ctx.Actions.P1 = { Export-OdReport }
    $ctx.Actions.P2 = {
        $c = Get-OdClientInfo
        Write-OdLog ("OneDrive client running: {0}" -f $c.Running)
        foreach ($a in $c.Accounts) { Write-OdLog ("  {0}: {1} -> {2}" -f $a.Account, $a.Email, $a.Folder) }
        if (-not $c.Accounts.Count) { Write-OdLog '  No OneDrive accounts found in the registry.' }
    }
    $ctx.Actions.P3 = {
        $s = $script:LastScan
        if (-not $s) { Write-OdLog 'Scan first.' 'Warn'; return }
        $txt = "OneDrive Warrior: {0:N0} files, {1} total, {2} local, {3} online-only, {4} in duplicates." -f $s.Files, (Format-FunSize $s.Bytes), (Format-FunSize $s.LocalBytes), (Format-FunSize $s.CloudBytes), (Format-FunSize $s.DupWasted)
        try { [System.Windows.Clipboard]::SetText($txt); Write-OdLog 'Summary copied to clipboard.' } catch { Write-OdLog $txt }
    }
    return $dock
}

#endregion

#region Cleanup view -----------------------------------------------------------------------------

function New-OdListView {
    param([string[]]$Columns)
    $lv = New-Object System.Windows.Controls.ListView
    $lv.SelectionMode = 'Extended'
    $gv = New-Object System.Windows.Controls.GridView
    $widths = @{ Name = 220; SizeText = 80; Modified = 100; State = 64; Folder = 240; Copies = 56; Match = 80; Keep = 50 }
    $heads = @{ SizeText = 'Size'; Keep = 'Keep?' }
    foreach ($c in $Columns) {
        $col = New-Object System.Windows.Controls.GridViewColumn
        $title = if ($heads[$c]) { $heads[$c] } else { $c }
        $hdr = New-Object System.Windows.Controls.TextBlock
        $hdr.Text = $title
        $tipKey = if ($c -eq 'State') { 'State column' } else { $title }
        $tipText = switch ($c) { 'Copies' { 'How many identical copies exist.' } 'Match' { 'How the copies were matched: size only or SHA-256.' } 'Keep' { 'Yes = the copy Select extras leaves alone.' } default { $null } }
        Set-OdTip $hdr $title $(if ($tipText) { $tipText } else { $script:OdTips[$tipKey] })
        $col.Header = $hdr
        $b = New-Object System.Windows.Data.Binding $c
        if ($c -eq 'Modified') { $b.StringFormat = 'yyyy-MM-dd' }
        $col.DisplayMemberBinding = $b
        if ($widths[$c]) { $col.Width = $widths[$c] }
        $gv.Columns.Add($col)
    }
    $lv.View = $gv
    # Row tips show the full path as a plain themed tip.
    $rowStyle = New-Object System.Windows.Style ([System.Windows.Controls.ListViewItem])
    $baseRow = $script:Ctx.Window.TryFindResource([System.Windows.Controls.ListViewItem])
    if ($baseRow) { $rowStyle.BasedOn = $baseRow }
    $rowStyle.Setters.Add((New-Object System.Windows.Setter ([System.Windows.FrameworkElement]::ToolTipProperty), (New-Object System.Windows.Data.Binding 'Path')))
    $lv.ItemContainerStyle = $rowStyle
    $lv.Add_MouseDoubleClick({
            param($s, $e)
            $row = $s.SelectedItem
            if ($row -and -not $script:Ctx.SelfTest) { Start-Process explorer.exe -ArgumentList ('/select,"{0}"' -f $row.Path) }
        })
    return $lv
}

function Update-OdCleanup {
    $s = $script:LastScan
    $f = [string]$script:UI.Filter
    $pick = {
        param($list)
        $all = @($list | Where-Object { $_ })
        if ($f) { $all = @($all | Where-Object { $_.Name -like "*$f*" -or $_.Folder -like "*$f*" }) }
        , $all
    }
    $data = @{
        Large = $(if ($s) { & $pick $s.Large } else { @() })
        Old   = $(if ($s) { & $pick $s.Old } else { @() })
        Dups  = $(if ($s) { & $pick $s.Dups } else { @() })
    }
    $titles = @{ Large = 'Large files'; Old = 'Old files'; Dups = 'Duplicates' }
    foreach ($k in @('Large', 'Old', 'Dups')) {
        $script:UI.Lists[$k].ItemsSource = $data[$k]
        $script:UI.TabItems[$k].Header = '{0} ({1})' -f $titles[$k], $data[$k].Count
    }
    $script:UI.Empty.Visibility = if ($s) { 'Collapsed' } else { 'Visible' }
}

function Get-OdCurrentList {
    $tab = $script:UI.Tabs.SelectedItem
    foreach ($k in $script:UI.TabItems.Keys) { if ($script:UI.TabItems[$k] -eq $tab) { return $script:UI.Lists[$k] } }
    return $script:UI.Lists.Large
}

function Get-OdSelection {
    $rows = @((Get-OdCurrentList).SelectedItems | ForEach-Object { $_ })
    if ($rows.Count -eq 0) { Write-OdLog 'Select one or more files first (Ctrl/Shift-click, or "Select extras").' 'Warn' }
    return $rows
}

function Invoke-OdAttrib {
    param($Rows, [string[]]$Flags, [string]$NewState, [string]$Verb)
    $n = 0
    foreach ($r in $Rows) {
        try {
            $out = & attrib.exe @Flags $r.Path 2>&1
            if ($LASTEXITCODE -ne 0 -or "$out" -match 'denied|not') { throw "$out" }
            $r.State = $NewState; $n++
        } catch { Write-OdLog "$Verb failed for $($r.Name): $($_.Exception.Message)" 'Warn' }
    }
    (Get-OdCurrentList).Items.Refresh()
    Write-OdLog "$Verb : $n of $($Rows.Count) files."
}

function New-OdCleanup {
    $ctx = $script:Ctx
    $dock = New-Object System.Windows.Controls.DockPanel
    $head = New-OdText 'OneDrive Warrior - Cleanup' 22 'Black' 'TextBrush'
    [System.Windows.Controls.DockPanel]::SetDock($head, 'Top')
    $null = $dock.Children.Add($head)
    $hint = New-OdText 'Select files, then: Free up space (online-only), Keep on device, Recycle or Reveal. Double-click opens the folder. The Filter box narrows the lists.' 12 'Normal' 'SubTextBrush' '0,0,0,6'
    [System.Windows.Controls.DockPanel]::SetDock($hint, 'Top')
    $null = $dock.Children.Add($hint)
    $script:UI.Empty = New-OdText 'No scan yet - press SCAN.' 14 'Bold' 'AccentBrush' '0,0,0,6'
    [System.Windows.Controls.DockPanel]::SetDock($script:UI.Empty, 'Top')
    $null = $dock.Children.Add($script:UI.Empty)

    $tabs = New-Object System.Windows.Controls.TabControl
    $script:UI.Tabs = $tabs
    $script:UI.Lists = @{
        Large = New-OdListView @('Name', 'SizeText', 'Modified', 'State', 'Folder')
        Old   = New-OdListView @('Name', 'Modified', 'SizeText', 'State', 'Folder')
        Dups  = New-OdListView @('Name', 'SizeText', 'Copies', 'Keep', 'Match', 'State', 'Folder')
    }
    $script:UI.TabItems = @{}
    foreach ($k in @('Large', 'Old', 'Dups')) {
        $ti = New-Object System.Windows.Controls.TabItem
        $ti.Content = $script:UI.Lists[$k]
        $script:UI.TabItems[$k] = $ti
        $tabTitle = @{ Large = 'Large files'; Old = 'Old files'; Dups = 'Duplicates' }[$k]
        Set-OdTip $ti $tabTitle $script:OdTips["Tab$k"]
        $null = $tabs.Items.Add($ti)
    }
    $null = $dock.Children.Add($tabs)
    $script:Refresh = { Update-OdCleanup }
    Update-OdCleanup

    $ctx.Labels.Go = 'SCAN'
    $ctx.Labels.OK = 'Free up space'; $ctx.Labels['OK.Tip'] = 'Make selected files online-only (attrib +U -P). Nothing is deleted.'
    $ctx.Labels.Analyze = 'Select extras'; $ctx.Labels['Analyze.Tip'] = 'Duplicates tab: select every copy except the first. Other tabs: select all.'
    $ctx.Labels.Visualize = 'Cartoon'
    $ctx.Labels.P1 = 'Recycle'; $ctx.Labels['P1.Tip'] = 'Send selected files to the Recycle Bin'
    $ctx.Labels.P2 = 'Keep on device'; $ctx.Labels['P2.Tip'] = 'Always keep selected files on this device (attrib +P -U)'
    $ctx.Labels.P3 = 'Reveal'; $ctx.Labels.P4 = 'Export CSV'
    $ctx.Labels['P3.Tip'] = 'Show the first selected file in Explorer.'; $ctx.Labels['P4.Tip'] = 'Save the current tab as a CSV file.'
    $ctx.Labels['Visualize.Tip'] = 'Switch to the battle scene.'
    $ctx.Actions.Go = { Start-OdScan }
    $ctx.Actions.Filter = { param($text) $script:UI.Filter = $text; Update-OdCleanup }
    $ctx.Actions.Analyze = {
        $lv = Get-OdCurrentList
        $lv.SelectedItems.Clear()
        foreach ($r in @($lv.ItemsSource)) { if (-not $r.PSObject.Properties['Keep'] -or -not $r.Keep) { $null = $lv.SelectedItems.Add($r) } }
        $sum = (@($lv.SelectedItems) | Measure-Object -Property Size -Sum).Sum
        Write-OdLog ("Selected {0} files ({1})." -f $lv.SelectedItems.Count, (Format-FunSize $sum))
    }
    $ctx.Actions.OK = {
        $rows = @(Get-OdSelection | Where-Object { $_.State -ne 'Cloud' })
        if ($rows.Count -eq 0) { return }
        $sum = ($rows | Measure-Object -Property Size -Sum).Sum
        if (-not (& $script:Ctx.Confirm ("Make {0} files online-only and free about {1} on this device?" -f $rows.Count, (Format-FunSize $sum)))) { Write-OdLog 'Free up space cancelled.'; return }
        Invoke-OdAttrib $rows @('+U', '-P') 'Cloud' 'Free up space'
    }
    $ctx.Actions.P2 = {
        $rows = @(Get-OdSelection)
        if ($rows.Count -eq 0) { return }
        if (-not (& $script:Ctx.Confirm ("Always keep {0} files on this device? Online-only files will download." -f $rows.Count))) { Write-OdLog 'Keep on device cancelled.'; return }
        Invoke-OdAttrib $rows @('+P', '-U') 'Pinned' 'Keep on device'
    }
    $ctx.Actions.P1 = {
        $rows = @(Get-OdSelection)
        if ($rows.Count -eq 0) { return }
        $sum = ($rows | Measure-Object -Property Size -Sum).Sum
        if (-not (& $script:Ctx.Confirm ("Send {0} files ({1}) to the Recycle Bin?`nOneDrive will also move them to its online recycle bin." -f $rows.Count, (Format-FunSize $sum)))) { Write-OdLog 'Recycle cancelled.'; return }
        Add-Type -AssemblyName Microsoft.VisualBasic
        $gone = New-Object System.Collections.Generic.List[object]
        foreach ($r in $rows) {
            try {
                [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($r.Path, 'OnlyErrorDialogs', 'SendToRecycleBin')
                $gone.Add($r)
            } catch { Write-OdLog "Recycle failed for $($r.Name): $($_.Exception.Message)" 'Warn' }
        }
        $s = $script:LastScan
        $s.Large = @($s.Large | Where-Object { $gone -notcontains $_ })
        $s.Old = @($s.Old | Where-Object { $gone -notcontains $_ })
        $s.Dups = @($s.Dups | Where-Object { $gone -notcontains $_ })
        Update-OdCleanup
        Write-OdLog "Recycled $($gone.Count) files."
    }
    $ctx.Actions.P3 = {
        $rows = @(Get-OdSelection)
        if ($rows.Count -eq 0) { return }
        if ($script:Ctx.SelfTest) { Write-OdLog "Would reveal $($rows[0].Path)"; return }
        Start-Process explorer.exe -ArgumentList ('/select,"{0}"' -f $rows[0].Path)
    }
    $ctx.Actions.P4 = {
        $rows = @((Get-OdCurrentList).ItemsSource)
        if ($rows.Count -eq 0) { Write-OdLog 'Nothing to export.' 'Warn'; return }
        $dir = if ($script:Ctx.SelfTest) { [System.IO.Path]::GetTempPath() } else { $script:Ctx.DataRoot }
        if (-not (Test-Path $dir)) { $null = New-Item -ItemType Directory -Path $dir -Force }
        $file = Join-Path $dir ('OneDriveWarrior-{0:yyyyMMdd-HHmmss}.csv' -f (Get-Date))
        $rows | Select-Object Name, Size, SizeText, Modified, State, Folder, Path | Export-Csv -LiteralPath $file -NoTypeInformation -Encoding UTF8
        Write-OdLog "Exported $($rows.Count) rows to $file"
        if ($script:Ctx.SelfTest) { Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue }
    }
    $ctx.Actions.Visualize = { & $script:Ctx.SetView 'Cartoon' }
    return $dock
}

#endregion

#region Cartoon view -----------------------------------------------------------------------------

function ConvertTo-OdBrush([string]$Hex) { New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.ColorConverter]::ConvertFromString($Hex)) }

function Add-OdShape {
    param($Canvas, $Shape, [double]$X, [double]$Y)
    [System.Windows.Controls.Canvas]::SetLeft($Shape, $X)
    [System.Windows.Controls.Canvas]::SetTop($Shape, $Y)
    $null = $Canvas.Children.Add($Shape)
    return $Shape
}

function New-OdPath([string]$Data, [string]$Fill, [string]$Stroke, [double]$Thick = 3) {
    $p = New-Object System.Windows.Shapes.Path
    $p.Data = [System.Windows.Media.Geometry]::Parse($Data)
    if ($Fill) { $p.Fill = ConvertTo-OdBrush $Fill }
    if ($Stroke) { $p.Stroke = ConvertTo-OdBrush $Stroke; $p.StrokeThickness = $Thick }
    $p.StrokeLineJoin = 'Round'; $p.StrokeStartLineCap = 'Round'; $p.StrokeEndLineCap = 'Round'
    return $p
}

function New-OdEllipse([double]$W, [double]$H, [string]$Fill, [string]$Stroke, [double]$Thick = 3) {
    $e = New-Object System.Windows.Shapes.Ellipse
    $e.Width = $W; $e.Height = $H
    if ($Fill) { $e.Fill = ConvertTo-OdBrush $Fill }
    if ($Stroke) { $e.Stroke = ConvertTo-OdBrush $Stroke; $e.StrokeThickness = $Thick }
    return $e
}

function Start-OdBob($Element, [double]$From, [double]$To, [double]$Seconds) {
    $tt = New-Object System.Windows.Media.TranslateTransform
    $Element.RenderTransform = $tt
    $a = New-Object System.Windows.Media.Animation.DoubleAnimation $From, $To, (New-Object System.Windows.Duration ([TimeSpan]::FromSeconds($Seconds)))
    $a.AutoReverse = $true
    $a.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever
    $ease = New-Object System.Windows.Media.Animation.SineEase
    $a.EasingFunction = $ease
    $tt.BeginAnimation([System.Windows.Media.TranslateTransform]::YProperty, $a)
    return $tt
}

function New-OdWarrior {
    param($T)
    $c = New-Object System.Windows.Controls.Canvas
    $c.Width = 220; $c.Height = 300
    $o = $T.Outline
    $null = Add-OdShape $c (New-OdEllipse 150 26 '#33000000' $null) 30 270
    $null = Add-OdShape $c (New-OdPath 'M 70,150 L 60,270 L 95,270 L 105,190 L 120,270 L 155,270 L 145,150 Z' $T.Accent2 $o 4) 0 0
    $null = Add-OdShape $c (New-OdEllipse 110 120 $T.Accent $o 4) 52 100
    $null = Add-OdShape $c (New-OdEllipse 84 84 '#FFE0BD' $o 4) 66 30
    $null = Add-OdShape $c (New-OdPath 'M 62,72 C 62,20 154,20 154,72 L 146,74 C 140,44 76,44 70,74 Z' $T.Palette[1] $o 4) 0 0
    $null = Add-OdShape $c (New-OdPath 'M 108,26 C 100,0 130,-6 136,14 C 124,8 116,14 112,28 Z' $T.Palette[0] $o 3) 0 0
    $null = Add-OdShape $c (New-OdEllipse 12 14 '#FFFFFF' $o 2) 88 70
    $null = Add-OdShape $c (New-OdEllipse 12 14 '#FFFFFF' $o 2) 114 70
    $null = Add-OdShape $c (New-OdEllipse 5 6 $o $null) 93 75
    $null = Add-OdShape $c (New-OdEllipse 5 6 $o $null) 119 75
    $null = Add-OdShape $c (New-OdPath 'M 96,96 C 104,104 116,104 124,96' $null $o 3) 0 0
    $sword = New-Object System.Windows.Controls.Canvas
    $null = Add-OdShape $sword (New-OdPath 'M 0,0 L 10,0 L 12,-110 L 5,-124 L -2,-110 Z' '#E8EEF5' $o 3) 0 0
    $null = Add-OdShape $sword (New-OdPath 'M -14,0 L 24,0 L 24,8 L -14,8 Z' $T.Accent2 $o 3) 0 0
    $null = Add-OdShape $sword (New-OdPath 'M 1,8 L 9,8 L 9,30 L 1,30 Z' $o $null) 0 0
    $rot = New-Object System.Windows.Media.RotateTransform 20, 5, 20
    $sword.RenderTransform = $rot
    $null = Add-OdShape $c $sword 170 150
    $null = Add-OdShape $c (New-OdPath 'M 0,40 C 0,20 18,12 30,20 C 36,4 64,4 70,22 C 86,18 98,30 94,46 C 94,58 84,64 74,64 L 18,64 C 6,64 0,54 0,40 Z' $T.Palette[2] $o 4) 10 130
    $null = Add-OdShape $c (New-OdPath 'M 26,46 C 26,36 36,32 42,36 C 46,28 60,28 62,38 C 70,36 76,42 74,50 L 30,50 C 27,50 26,48 26,46 Z' '#FFFFFF' $null) 10 130
    $script:UI.Sword = $rot
    $c.Background = [System.Windows.Media.Brushes]::Transparent
    Set-OdTip $c 'The OneDrive Warrior' 'Your hero. Attack! swings the sword, Victory dance celebrates. Real cleanup happens in the Cleanup view.'
    return $c
}

function New-OdMonster {
    param([string]$Name, [double]$Bytes, [double]$Scale, [string]$Color, $T, [int]$Seed, [bool]$Unknown)
    $s = 70 + 110 * $Scale
    $c = New-Object System.Windows.Controls.Canvas
    $c.Width = $s + 40; $c.Height = $s + 70
    $o = $T.Outline
    $rng = New-Object System.Random $Seed
    $null = Add-OdShape $c (New-OdEllipse ($s * 0.9) 18 '#33000000' $null) ($s * 0.1) ($s - 4)
    $w = $s; $h = $s
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $body = [string]::Format($inv, 'M {0},{1} C {2},{3} {4},{5} {6},{7} C {8},{9} {10},{11} {12},{13} C {14},{15} {16},{17} {0},{1} Z',
        ($w * 0.5), 0, ($w * 1.05), ($h * 0.05), ($w * 1.05), ($h * 0.95), ($w * 0.75), $h, ($w * 0.55), ($h * 1.02), ($w * 0.25), ($h * 1.04), 0, ($h * 0.8), (-$w * 0.05), ($h * 0.3), ($w * 0.15), ($h * 0.02))
    $fill = if ($Unknown) { '#B0B0B0' } else { $Color }
    $null = Add-OdShape $c (New-OdPath $body $fill $o 4) 0 0
    foreach ($ex in @(0.32, 0.62)) {
        $er = $s * (0.14 + $rng.NextDouble() * 0.05)
        $null = Add-OdShape $c (New-OdEllipse $er $er '#FFFFFF' $o 2.5) ($w * $ex - $er / 2) ($h * 0.28)
        $null = Add-OdShape $c (New-OdEllipse ($er * 0.45) ($er * 0.45) $o $null) ($w * $ex - $er * 0.1) ($h * 0.28 + $er * 0.35)
    }
    $mouth = [string]::Format($inv, 'M {0},{1} L {2},{3} L {4},{1} L {5},{3} L {6},{1} L {7},{3} L {8},{1}', ($w * 0.25), ($h * 0.62), ($w * 0.33), ($h * 0.72), ($w * 0.41), ($w * 0.5), ($w * 0.59), ($w * 0.67), ($w * 0.75))
    $null = Add-OdShape $c (New-OdPath $mouth '#FFFFFF' $o 2.5) 0 0
    $label = New-Object System.Windows.Controls.TextBlock
    $label.Text = if ($Unknown) { "$Name`n???" } else { "$Name`n$(Format-FunSize $Bytes)" }
    $label.TextAlignment = 'Center'; $label.FontWeight = 'Bold'; $label.FontSize = 15
    $lw = [Math]::Max($s + 40, 170); $label.Width = $lw
    & $script:Ctx.Bind $label ([System.Windows.Controls.TextBlock]::ForegroundProperty) 'TextBrush'
    $null = Add-OdShape $c $label (($s - $lw) / 2) ($s + 8)
    $what = @{ 'Duplicate Dragon' = 'Feeds on extra copies of the same file. Defeat it on Cleanup > Duplicates with Select extras, then Recycle.'
        'Mega-File Ogre' = 'Grows with every huge file. Shrink it on Cleanup > Large files with Free up space.'
        'Ancient Dust Bunny' = 'Made of files nobody touched in ages. Sweep it on Cleanup > Old files.' }[$Name]
    $hp = if ($Unknown) { 'Strength unknown - press SCAN.' } else { "Strength: $(Format-FunSize $Bytes)." }
    Set-OdTip $c $Name "$what $hp"
    return $c
}

function New-OdCartoon {
    $ctx = $script:Ctx
    $ctx.RebuildOnThemeChange = $true
    $T = $ctx.Theme
    $s = $script:LastScan
    $cv = New-Object System.Windows.Controls.Canvas
    $cv.Width = 960; $cv.Height = 460
    $sky = New-Object System.Windows.Shapes.Rectangle
    $sky.Width = 960; $sky.Height = 460; $sky.RadiusX = 24; $sky.RadiusY = 24
    $sky.Fill = New-Object System.Windows.Media.LinearGradientBrush ([System.Windows.Media.ColorConverter]::ConvertFromString($T.Palette[4])), ([System.Windows.Media.ColorConverter]::ConvertFromString($T.Palette[3])), 90
    $sky.Opacity = 0.35
    $null = Add-OdShape $cv $sky 0 0
    $null = Add-OdShape $cv (New-OdPath 'M 0,380 C 200,330 380,400 560,360 C 720,326 860,370 960,350 L 960,436 C 960,450 950,460 936,460 L 24,460 C 10,460 0,450 0,436 Z' $T.Palette[5] $T.Outline 3) 0 0
    $null = Add-OdShape $cv (New-OdEllipse 70 70 $T.Palette[3] $T.Outline 3) 860 24
    foreach ($cl in @(@(160, 30, 1.0), @(470, 60, 0.8))) {
        $cloud = New-OdPath 'M 0,40 C 0,20 18,12 30,20 C 36,4 64,4 70,22 C 86,18 98,30 94,46 C 94,58 84,64 74,64 L 18,64 C 6,64 0,54 0,40 Z' '#FFFFFF' $T.Outline 2
        $cloud.Opacity = 0.85
        $cloud.RenderTransform = New-Object System.Windows.Media.ScaleTransform $cl[2], $cl[2]
        $null = Add-OdShape $cv $cloud $cl[0] $cl[1]
    }
    $hero = New-OdWarrior $T
    $null = Add-OdShape $cv $hero 40 130
    $script:UI.Hero = $hero

    $root = [string](Get-OdSetting 'RootPath' '')
    $freePct = 0; $driveTxt = 'Disk: unknown'
    try {
        $di = New-Object System.IO.DriveInfo ([System.IO.Path]::GetPathRoot($root))
        $freePct = [Math]::Round(100.0 * $di.AvailableFreeSpace / $di.TotalSize)
        $driveTxt = "Disk HP: {0}% free ({1})" -f $freePct, (Format-FunSize $di.AvailableFreeSpace)
    } catch { }
    $hpBack = New-Object System.Windows.Shapes.Rectangle
    $hpBack.Width = 200; $hpBack.Height = 18; $hpBack.RadiusX = 9; $hpBack.RadiusY = 9
    $hpBack.Fill = ConvertTo-OdBrush '#55000000'; $hpBack.Stroke = ConvertTo-OdBrush $T.Outline; $hpBack.StrokeThickness = 2
    $null = Add-OdShape $cv $hpBack 50 100
    $hp = New-Object System.Windows.Shapes.Rectangle
    $hp.Width = [Math]::Max(10, 196 * $freePct / 100); $hp.Height = 14; $hp.RadiusX = 7; $hp.RadiusY = 7
    $hp.Fill = ConvertTo-OdBrush $(if ($freePct -lt 15) { $T.Stop } elseif ($freePct -lt 35) { $T.Analyze } else { $T.Ok })
    $null = Add-OdShape $cv $hp 52 102
    $hpT = New-Object System.Windows.Controls.TextBlock
    $hpT.Text = $driveTxt; $hpT.FontWeight = 'Bold'; $hpT.FontSize = 13
    & $ctx.Bind $hpT ([System.Windows.Controls.TextBlock]::ForegroundProperty) 'TextBrush'
    $null = Add-OdShape $cv $hpT 50 78
    foreach ($hpEl in @($hpBack, $hp, $hpT)) { Set-OdTip $hpEl 'Disk HP' "Free space on the drive that holds the OneDrive folder. $driveTxt. Green is healthy, red means under 15% free." }

    $mons = @(
        @{ Name = 'Duplicate Dragon'; Bytes = $(if ($s) { [double]$s.DupWasted } else { 0 }) }
        @{ Name = 'Mega-File Ogre'; Bytes = $(if ($s) { [double](($s.Large | Measure-Object -Property Size -Sum).Sum) } else { 0 }) }
        @{ Name = 'Ancient Dust Bunny'; Bytes = $(if ($s) { [double](($s.Old | Measure-Object -Property Size -Sum).Sum) } else { 0 }) }
    )
    $maxB = ($mons | ForEach-Object { $_.Bytes } | Measure-Object -Maximum).Maximum
    if (-not $maxB) { $maxB = 1 }
    $x = 330
    $i = 0
    $script:UI.Monsters = @()
    foreach ($m in $mons) {
        $scale = if ($s) { [Math]::Sqrt($m.Bytes / $maxB) } else { 0.4 }
        $mon = New-OdMonster $m.Name $m.Bytes $scale $T.Palette[(6 + $i) % $T.Palette.Count] $T (7 + $i) (-not $s)
        $y = 400 - (70 + 110 * $scale)
        $null = Add-OdShape $cv $mon $x $y
        $null = Start-OdBob $mon 0 (-8 - 4 * $i) (0.9 + 0.3 * $i)
        $script:UI.Monsters += , @{ El = $mon; Name = $m.Name; Bytes = $m.Bytes }
        $x += 70 + 110 * $scale + 70
        $i++
    }
    $bubble = New-Object System.Windows.Controls.Border
    $bubble.Background = ConvertTo-OdBrush '#F8FFFFFF'; $bubble.BorderBrush = ConvertTo-OdBrush $T.Outline; $bubble.BorderThickness = 3
    $bubble.CornerRadius = 16; $bubble.Padding = '10,6'; $bubble.MaxWidth = 300
    $bt = New-Object System.Windows.Controls.TextBlock
    $bt.TextWrapping = 'Wrap'; $bt.FontSize = 13; $bt.Foreground = ConvertTo-OdBrush '#222222'
    $bt.Text = if ($s) { @(Get-OdInsights)[0] } else { 'Press SCAN and I will find the monsters hiding in your OneDrive!' }
    $bubble.Child = $bt
    $null = Add-OdShape $cv $bubble 250 20
    Set-OdTip $bubble 'Warrior says' 'Battle report picks a new insight from the last scan.'
    $script:UI.Bubble = $bt

    $vb = New-Object System.Windows.Controls.Viewbox
    $vb.Stretch = 'Uniform'
    $vb.Child = $cv
    $script:Refresh = { & $script:Ctx.Rebuild }

    $ctx.Labels.Go = 'SCAN'
    $ctx.Labels.Analyze = 'Battle report'
    $ctx.Labels.Visualize = 'Attack!'; $ctx.Labels['Visualize.Tip'] = 'Swing the sword at the biggest monster'
    $ctx.Labels.OK = 'Victory dance'
    $ctx.Labels.P1 = 'To Cleanup'; $ctx.Labels.P2 = 'Dashboard'
    $ctx.Actions.Go = { Start-OdScan }
    $ctx.Actions.Analyze = {
        foreach ($m in $script:UI.Monsters) { Write-OdLog ("{0}: {1} of clutter" -f $m.Name, (Format-FunSize $m.Bytes)) }
        $tips = @(Get-OdInsights)
        $script:UI.Bubble.Text = $tips[(Get-Random -Maximum $tips.Count)]
    }
    $ctx.Actions.Visualize = {
        $d = New-Object System.Windows.Duration ([TimeSpan]::FromMilliseconds(220))
        $a = New-Object System.Windows.Media.Animation.DoubleAnimation 20, 110, $d
        $a.AutoReverse = $true
        $script:UI.Sword.BeginAnimation([System.Windows.Media.RotateTransform]::AngleProperty, $a)
        $big = $script:UI.Monsters | Sort-Object { $_.Bytes } -Descending | Select-Object -First 1
        if ($big) {
            $f = New-Object System.Windows.Media.Animation.DoubleAnimation 1, 0.35, $d
            $f.AutoReverse = $true; $f.RepeatBehavior = New-Object System.Windows.Media.Animation.RepeatBehavior 3
            $big.El.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $f)
            $script:UI.Bubble.Text = "Take that, $($big.Name)! (Use Cleanup to finish the job.)"
        }
    }
    $ctx.Actions.OK = {
        $tt = New-Object System.Windows.Media.TranslateTransform
        $script:UI.Hero.RenderTransform = $tt
        $a = New-Object System.Windows.Media.Animation.DoubleAnimation 0, -40, (New-Object System.Windows.Duration ([TimeSpan]::FromMilliseconds(180)))
        $a.AutoReverse = $true; $a.RepeatBehavior = New-Object System.Windows.Media.Animation.RepeatBehavior 3
        $tt.BeginAnimation([System.Windows.Media.TranslateTransform]::YProperty, $a)
        $script:UI.Bubble.Text = 'Victory! Well... a small one. Coffee break?'
    }
    $ctx.Actions.P1 = { & $script:Ctx.SetView 'Cleanup' }
    $ctx.Actions.P2 = { & $script:Ctx.SetView 'Dashboard' }
    return $vb
}

#endregion

#region Graph API view ---------------------------------------------------------------------------

function Test-OdGraph {
    param([switch]$NeedConnection)
    if ($script:Ctx.SelfTest) { Write-OdLog 'Graph call skipped in SelfTest (no network / sign-in).'; return $false }
    if (-not (Get-Module -ListAvailable -Name Microsoft.Graph.Authentication)) {
        Write-OdLog 'Microsoft.Graph.Authentication is not installed. Press "Install help".' 'Warn'; return $false
    }
    if ($NeedConnection -and -not $script:Graph.Connected) { Write-OdLog 'Connect first (GO).' 'Warn'; return $false }
    return $true
}

function Get-OdGraphItems {
    param([string]$Uri, [string]$Title)
    if (-not (Test-OdGraph -NeedConnection)) { return }
    try {
        $resp = Invoke-MgGraphRequest -Method GET -Uri $Uri
        $rows = foreach ($v in @($resp.value)) {
            $item = if ($v.remoteItem) { $v.remoteItem } else { $v }
            $size = [double]$item.size
            [pscustomobject]@{
                Name = $item.name; Size = $size; SizeText = (Format-FunSize $size)
                Modified = $(try { [datetime]$item.lastModifiedDateTime } catch { $null })
                Type = $(if ($item.folder) { 'Folder' } else { 'File' }); WebUrl = $item.webUrl
            }
        }
        $script:Graph.Items = @($rows)
        $script:Graph.ItemsTitle = $Title
        Write-OdLog "$Title : $(@($rows).Count) items"
        Update-OdGraph
    } catch { Write-OdLog "Graph request failed: $($_.Exception.Message)" 'Warn' }
}

function Update-OdGraph {
    $g = $script:Graph
    $modOk = [bool](Get-Module -ListAvailable -Name Microsoft.Graph.Authentication)
    $script:UI.GStatus.Text = if ($g.Connected) { "Connected as $($g.Account)" } elseif ($modOk) { 'Module installed - press CONNECT to sign in.' } else { 'Microsoft.Graph.Authentication is not installed - press "Install help".' }
    $q = if ($g.Drive) { $g.Drive.quota } else { $null }
    $script:UI.GTiles.Total.Value.Text = if ($q) { Format-FunSize $q.total } else { '-' }
    $script:UI.GTiles.Used.Value.Text = if ($q) { Format-FunSize $q.used } else { '-' }
    $script:UI.GTiles.Free.Value.Text = if ($q) { Format-FunSize $q.remaining } else { '-' }
    $script:UI.GTiles.Bin.Value.Text = if ($q) { Format-FunSize $q.deleted } else { '-' }
    $script:UI.GTiles.State.Value.Text = if ($q) { [string]$q.state } else { '-' }
    $script:UI.GTiles.Total.Hint.Text = if ($g.Drive) { [string]$g.Drive.driveType } else { 'drive type' }
    $script:UI.GListTitle.Text = if ($g.ItemsTitle) { $g.ItemsTitle } else { 'Items' }
    $script:UI.GList.ItemsSource = @($g.Items)
}

function New-OdGraphView {
    $ctx = $script:Ctx
    $dock = New-Object System.Windows.Controls.DockPanel
    $top = New-Object System.Windows.Controls.StackPanel
    [System.Windows.Controls.DockPanel]::SetDock($top, 'Top')
    $null = $top.Children.Add((New-OdText 'OneDrive Warrior - Microsoft Graph' 22 'Black' 'TextBrush'))
    $script:UI.GStatus = New-OdText '' 12 'Bold' 'AccentBrush' '0,0,0,4'
    $null = $top.Children.Add($script:UI.GStatus)
    $null = $top.Children.Add((New-OdText ("Scopes: {0}. Uses Connect-MgGraph / Invoke-MgGraphRequest against /me/drive (read-only)." -f (Get-OdSetting 'GraphScopes' 'Files.Read')) 11 'Normal' 'SubTextBrush'))
    Set-OdTip $script:UI.GStatus 'Connection' 'Whether you are signed in to Microsoft Graph, and as whom.'
    Set-OdTip $top.Children[2] 'Graph scopes' 'Delegated permissions requested at sign-in. Change them in Settings > Work area.'
    $wrap = New-Object System.Windows.Controls.WrapPanel
    $script:UI.GTiles = @{
        Total = New-OdTile 'Quota' '-' 'AccentBrush'
        Used  = New-OdTile 'Used' '-' 'StopBrush'
        Free  = New-OdTile 'Remaining' '-' 'GoBrush'
        Bin   = New-OdTile 'Recycle bin' '-' 'AnalyzeBrush'
        State = New-OdTile 'State' '-' 'VisualizeBrush'
    }
    foreach ($k in @('Total', 'Used', 'Free', 'Bin', 'State')) { $null = $wrap.Children.Add($script:UI.GTiles[$k].Tile) }
    $null = $top.Children.Add($wrap)
    $script:UI.GListTitle = New-OdText 'Items' 15 'Bold' 'TextBrush' '4,6,0,2'
    Set-OdTip $script:UI.GListTitle 'Graph items' 'Results of the last Recent, Shared with me or Root items request. Select one and press Open in browser.'
    $null = $top.Children.Add($script:UI.GListTitle)
    $null = $dock.Children.Add($top)
    $lv = New-Object System.Windows.Controls.ListView
    $gv = New-Object System.Windows.Controls.GridView
    $gTips = @{ Name = 'Item name in OneDrive.'; Type = 'File or folder.'; SizeText = 'Size reported by OneDrive.'; Modified = 'Last modified in the cloud.'; WebUrl = 'Link that opens the item in the browser.' }
    foreach ($c in @(@('Name', 260), @('Type', 70), @('SizeText', 90), @('Modified', 140), @('WebUrl', 300))) {
        $col = New-Object System.Windows.Controls.GridViewColumn
        $hdr = New-Object System.Windows.Controls.TextBlock
        $hdr.Text = if ($c[0] -eq 'SizeText') { 'Size' } else { $c[0] }
        Set-OdTip $hdr $hdr.Text $gTips[$c[0]]
        $col.Header = $hdr
        $col.DisplayMemberBinding = New-Object System.Windows.Data.Binding $c[0]
        $col.Width = $c[1]
        $gv.Columns.Add($col)
    }
    $lv.View = $gv
    $script:UI.GList = $lv
    $null = $dock.Children.Add($lv)
    $script:Refresh = { Update-OdGraph }
    Update-OdGraph

    $ctx.Labels.Go = 'CONNECT'; $ctx.Labels['Go.Tip'] = 'Connect-MgGraph with the configured scopes'
    $ctx.Labels.Analyze = 'Quota'; $ctx.Labels['Analyze.Tip'] = 'Refresh the quota tiles from /me/drive.'
    $ctx.Labels.Visualize = 'Recent'; $ctx.Labels['Visualize.Tip'] = 'List your recently used files.'
    $ctx.Labels.OK = 'Install help'; $ctx.Labels['OK.Tip'] = 'Copy the Install-Module command for Microsoft.Graph.Authentication.'
    $ctx.Labels.P1 = 'Shared with me'; $ctx.Labels.P2 = 'Root items'; $ctx.Labels.P3 = 'Disconnect'; $ctx.Labels.P4 = 'Open in browser'
    $ctx.Labels['P1.Tip'] = 'List items other people shared with you.'; $ctx.Labels['P2.Tip'] = 'List the top-level items, largest first.'
    $ctx.Labels['P3.Tip'] = 'Sign out of Microsoft Graph.'; $ctx.Labels['P4.Tip'] = 'Open the selected item in your browser.'
    $ctx.Actions.OK = {
        $cmd = 'Install-Module Microsoft.Graph.Authentication -Scope CurrentUser'
        if (Get-Module -ListAvailable -Name Microsoft.Graph.Authentication) { Write-OdLog 'Microsoft.Graph.Authentication is already installed.'; return }
        try { [System.Windows.Clipboard]::SetText($cmd); Write-OdLog "Copied to clipboard: $cmd" } catch { Write-OdLog "Run: $cmd" }
    }
    $ctx.Actions.Go = {
        if (-not (Test-OdGraph)) { return }
        try {
            Import-Module Microsoft.Graph.Authentication -ErrorAction Stop
            $scopes = @((Get-OdSetting 'GraphScopes' 'Files.Read') -split '[,; ]+' | Where-Object { $_ })
            Set-OdStatus 'Signing in to Microsoft Graph...'
            Connect-MgGraph -Scopes $scopes -NoWelcome -ErrorAction Stop
            $mc = Get-MgContext
            $script:Graph.Connected = [bool]$mc
            $script:Graph.Account = if ($mc) { $mc.Account } else { '' }
            Write-OdLog "Graph connected: $($script:Graph.Account)"
            $script:Graph.Drive = Invoke-MgGraphRequest -Method GET -Uri 'https://graph.microsoft.com/v1.0/me/drive'
            Update-OdGraph
        } catch { Write-OdLog "Connect failed: $($_.Exception.Message)" 'Warn' }
    }
    $ctx.Actions.Analyze = {
        if (-not (Test-OdGraph -NeedConnection)) { return }
        try { $script:Graph.Drive = Invoke-MgGraphRequest -Method GET -Uri 'https://graph.microsoft.com/v1.0/me/drive'; Update-OdGraph; Write-OdLog 'Quota refreshed.' }
        catch { Write-OdLog "Quota failed: $($_.Exception.Message)" 'Warn' }
    }
    $ctx.Actions.Visualize = { Get-OdGraphItems 'https://graph.microsoft.com/v1.0/me/drive/recent' 'Recent files' }
    $ctx.Actions.P1 = { Get-OdGraphItems 'https://graph.microsoft.com/v1.0/me/drive/sharedWithMe' 'Shared with me' }
    $ctx.Actions.P2 = {
        Get-OdGraphItems 'https://graph.microsoft.com/v1.0/me/drive/root/children?$top=200&$select=name,size,lastModifiedDateTime,webUrl,folder' 'Root items (largest first)'
        if ($script:Graph.Items) { $script:Graph.Items = @($script:Graph.Items | Sort-Object Size -Descending); Update-OdGraph }
    }
    $ctx.Actions.P3 = {
        if ($script:Ctx.SelfTest) { Write-OdLog 'Disconnect skipped in SelfTest.'; return }
        if ($script:Graph.Connected) { try { $null = Disconnect-MgGraph -ErrorAction Stop } catch { } }
        $script:Graph = @{ Connected = $false; Account = ''; Drive = $null; Items = $null; ItemsTitle = '' }
        Update-OdGraph
        Write-OdLog 'Graph disconnected.'
    }
    $ctx.Actions.P4 = {
        $row = $script:UI.GList.SelectedItem
        if (-not $row -or -not $row.WebUrl) { Write-OdLog 'Select an item with a web URL first.' 'Warn'; return }
        if ($script:Ctx.SelfTest) { return }
        Start-Process $row.WebUrl
    }
    return $dock
}

#endregion

#region Entry point ------------------------------------------------------------------------------

function New-FunbenchContent {
    param([Parameter(Mandatory)][hashtable]$Context)
    $script:Ctx = $Context
    $script:UI = @{}
    $script:Refresh = $null
    switch ($Context.Settings.View) {
        'Cleanup' { return New-OdCleanup }
        'Cartoon' { return New-OdCartoon }
        'GraphAPI' { return New-OdGraphView }
        default { return New-OdDashboard }
    }
}

Export-ModuleMember -Function Get-FunbenchPlugin, New-FunbenchContent

#endregion

