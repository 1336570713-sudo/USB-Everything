# ============================================================
# USB Everything - 便携版 U 盘文件极速检索工具
# 参考 Voidtools Everything 的界面与搜索语法
# 仅索引/检索本程序所在的 U 盘，不写注册表、不写 %APPDATA%
# 依赖: Windows 自带 PowerShell 5.1 + .NET Framework 4.8
# ============================================================

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

# ---------- 路径与全局状态 ----------
$Version    = '1.0.0'
$ScriptFile = $MyInvocation.MyCommand.Path
# 由 Launcher.exe 启动时注入真实 exe 目录，保证数据落在 U 盘而非临时目录
$AppDir     = if (-not [string]::IsNullOrEmpty($env:USBEVERYTHING_ROOT)) { $env:USBEVERYTHING_ROOT } else { Split-Path -Parent $ScriptFile }
$DataDir    = Join-Path $AppDir '.usb-everything'
$ConfigFile = Join-Path $DataDir 'config.ini'
$IconPath   = Join-Path $AppDir 'assets\app.ico'
if (-not (Test-Path -LiteralPath $IconPath)) { $IconPath = Join-Path (Split-Path -Parent $ScriptFile) 'assets\app.ico' }

if (-not (Test-Path -LiteralPath $DataDir)) {
    New-Item -ItemType Directory -Path $DataDir -Force | Out-Null
    try { (Get-Item -LiteralPath $DataDir).Attributes = 'Hidden' } catch {}
}

# 每条索引记录 string[]:
# 0 RelPath | 1 Name | 2 Ext | 3 SizeText | 4 TimeText | 5 SizeLong | 6 Ticks | 7 RelLower | 8 NameLower | 9 IsDir | 10 DirRel
$script:Items    = New-Object 'System.Collections.Generic.List[object]'
$script:View     = @()
$script:Root     = ''
$script:RootName = ''
$script:IsRemovable = $false
$script:MatchCase = $false
$script:MatchPath = $false
$script:UseRegex  = $false
$script:OnlyFiles = $false
$script:OnlyFolders = $false
$script:SortCol   = 0
$script:SortAsc   = $true
$script:LastIndexed = ''
$script:IndexFile = ''
$script:Indexing  = $false
$script:SuppressDriveEvent = $false
$script:IconMap   = @{}
$script:FolderIconIdx = 0
$script:FileIconIdx   = 1
$script:IconByExt = @{}
$script:IconByPath = @{}
$script:ShellIconsReady = $false
$script:SkipDirs  = @('.usb-everything', 'system volume information', '$recycle.bin', 'recycler')

# ---------- 工具函数 ----------
function Format-Size([long]$bytes) {
    if ($bytes -lt 1024) { return "$bytes B" }
    if ($bytes -lt 1048576) { return ('{0:N1} KB' -f ($bytes / 1024)) }
    if ($bytes -lt 1073741824) { return ('{0:N1} MB' -f ($bytes / 1048576)) }
    return ('{0:N2} GB' -f ($bytes / 1073741824))
}

function Get-DriveInfo([string]$letter) {
    try {
        $v = Get-Volume -DriveLetter $letter -ErrorAction Stop
        return [pscustomobject]@{
            Removable = ($v.DriveType -eq 'Removable')
            Label     = [string]$v.FileSystemLabel
            FileSystem = [string]$v.FileSystem
            Size      = [long]$v.Size
        }
    } catch {
        return [pscustomobject]@{ Removable = $false; Label = ''; FileSystem = ''; Size = 0 }
    }
}

function Get-UsableDrives {
    $res = New-Object 'System.Collections.Generic.List[object]'
    foreach ($v in (Get-Volume | Where-Object { $_.DriveLetter })) {
        $rem = ($v.DriveType -eq 'Removable')
        $size = [long]$v.Size
        if ($rem -and $size -lt 104857600) { continue }  # 跳过 EFI 等小分区
        $res.Add([pscustomobject]@{
            Letter = ([string]$v.DriveLetter).ToUpperInvariant()
            Removable = $rem
            Label = [string]$v.FileSystemLabel
            Size = $size
        })
    }
    return $res.ToArray()
}

function Set-TargetDrive([string]$letter) {
    $info = Get-DriveInfo $letter
    $script:IsRemovable = $info.Removable
    $script:Root = $letter + ':\'
    $script:RootName = $info.Label
    $script:RootTicks = (Get-Item -LiteralPath $script:Root -Force).LastWriteTime.Ticks
    $script:IndexFile = Join-Path $DataDir ("index-" + $letter + ".tsv")
    $script:Items.Clear()
    $script:View = @()
    $script:LastIndexed = ''
}

function Load-Config {
    if (-not (Test-Path -LiteralPath $ConfigFile)) { return }
    foreach ($line in [System.IO.File]::ReadAllLines($ConfigFile)) {
        if ($line -match '^([a-zA-Z0-9_]+)=(.*)$') {
            $k = $Matches[1]; $v = $Matches[2]
            switch ($k) {
                'matchCase'   { $script:MatchCase   = ($v -eq '1') }
                'matchPath'   { $script:MatchPath   = ($v -eq '1') }
                'useRegex'    { $script:UseRegex    = ($v -eq '1') }
                'onlyFiles'   { $script:OnlyFiles   = ($v -eq '1') }
                'onlyFolders' { $script:OnlyFolders = ($v -eq '1') }
                'sortCol'     { $script:SortCol     = [int]$v }
                'sortAsc'     { $script:SortAsc     = ($v -eq '1') }
            }
        }
    }
}

function Save-Config {
    $lines = @(
        "matchCase=$(if ($script:MatchCase) {1} else {0})",
        "matchPath=$(if ($script:MatchPath) {1} else {0})",
        "useRegex=$(if ($script:UseRegex) {1} else {0})",
        "onlyFiles=$(if ($script:OnlyFiles) {1} else {0})",
        "onlyFolders=$(if ($script:OnlyFolders) {1} else {0})",
        "sortCol=$($script:SortCol)",
        "sortAsc=$(if ($script:SortAsc) {1} else {0})"
    )
    [System.IO.File]::WriteAllLines($ConfigFile, $lines, (New-Object System.Text.UTF8Encoding($false)))
}

function Make-Entry([string]$rel, [long]$size, [long]$ticks, [int]$isDir) {
    $name = [System.IO.Path]::GetFileName($rel)
    if ($isDir -eq 1) { $ext = '' } else { $ext = [System.IO.Path]::GetExtension($name) }
    $timeText = ([DateTime]$ticks).ToString('yyyy-MM-dd HH:mm')
    $sizeText = if ($isDir -eq 1) { '' } else { Format-Size $size }
    $dirRel = [System.IO.Path]::GetDirectoryName($rel)
    if ([string]::IsNullOrEmpty($dirRel)) { $dirRel = '\' }
    return [string[]]@(
        $rel, $name, $ext, $sizeText, $timeText,
        $size, $ticks, $rel.ToLowerInvariant(), $name.ToLowerInvariant(), $isDir, $dirRel
    )
}

function Read-IndexCache {
    $list = New-Object 'System.Collections.Generic.List[object]'
    if (-not (Test-Path -LiteralPath $script:IndexFile)) { return $list }
    try {
        foreach ($line in [System.IO.File]::ReadAllLines($script:IndexFile)) {
            if ([string]::IsNullOrEmpty($line) -or $line.StartsWith('#')) { continue }
            $p = $line.Split("`t")
            if ($p.Length -lt 4) { continue }
            [long]$sz = 0; [long]$tk = 0; [int]$dir = 0
            [void][long]::TryParse($p[1], [ref]$sz)
            [void][long]::TryParse($p[2], [ref]$tk)
            [void][int]::TryParse($p[3], [ref]$dir)
            $list.Add((Make-Entry $p[0] $sz $tk $dir))
        }
    } catch {}
    return $list
}

function Write-IndexCache {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine("# USB-Everything index v1")
    foreach ($it in $script:Items) {
        [void]$sb.Append($it[0]).Append("`t").Append($it[5]).Append("`t").Append($it[6]).Append("`t").Append($it[9]).AppendLine()
    }
    try {
        [System.IO.File]::WriteAllText($script:IndexFile, $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))
    } catch {}
}

# 扫描指定盘符；$Incremental=$true 时利用目录 mtime 剪枝
function Build-Index([bool]$Incremental) {
    if ($script:Indexing) { return }
    $script:Indexing = $true
    try {
        $oldItems = @{}
        $oldDirs  = @{}
        if ($Incremental) {
            foreach ($it in $script:Items) {
                $oldItems[$it[0]] = $it
                if ($it[9] -eq 1) { $oldDirs[$it[0]] = $it[6] }
            }
        }
        $newList = New-Object 'System.Collections.Generic.List[object]'
        $stack = New-Object 'System.Collections.Generic.Stack[string]'
        $stack.Push('')
        $dirCount = 0
        while ($stack.Count -gt 0) {
            $rel = $stack.Pop()
            $full = if ($rel -eq '') { $script:Root } else { [System.IO.Path]::Combine($script:Root, $rel) }
            $dirTicks = 0
            try { $dirTicks = (Get-Item -LiteralPath $full -Force).LastWriteTime.Ticks } catch { continue }

            # 增量剪枝：目录 mtime 未变则整棵子树复用旧索引
            if ($Incremental -and $rel -ne '' -and $oldDirs.ContainsKey($rel) -and $oldDirs[$rel] -eq $dirTicks) {
                $prefix = $rel + '\'
                foreach ($it in $script:Items) {
                    if ($it[0].StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
                        $newList.Add($it)
                    }
                }
                continue
            }

            $dirCount++
            if ($rel -ne '') { $newList.Add((Make-Entry $rel 0 $dirTicks 1)) }

            try {
                foreach ($f in [System.IO.Directory]::EnumerateFiles($full)) {
                    $fi = $null
                    try { $fi = New-Object System.IO.FileInfo($f) } catch { continue }
                    $r = if ($rel -eq '') { $fi.Name } else { $rel + '\' + $fi.Name }
                    if ($Incremental -and $oldItems.ContainsKey($r)) {
                        $old = $oldItems[$r]
                        if ($old[5] -eq $fi.Length -and $old[6] -eq $fi.LastWriteTime.Ticks -and $old[9] -eq 0) {
                            $newList.Add($old); continue
                        }
                    }
                    $newList.Add((Make-Entry $r $fi.Length $fi.LastWriteTime.Ticks 0))
                }
            } catch {}

            try {
                foreach ($d in [System.IO.Directory]::EnumerateDirectories($full)) {
                    $name = [System.IO.Path]::GetFileName($d)
                    if ($script:SkipDirs -contains $name.ToLowerInvariant()) { continue }
                    $r = if ($rel -eq '') { $name } else { $rel + '\' + $name }
                    $stack.Push($r)
                }
            } catch {}
        }
        $script:Items = $newList
        $script:LastIndexed = (Get-Date).ToString('HH:mm:ss')
        Write-IndexCache
        Update-Status
        Update-Results
    } finally {
        $script:Indexing = $false
    }
}

# ---------- 搜索解析与过滤 ----------
function Parse-Query([string]$q) {
    $res = @{ Include = @(); Exclude = @(); Exts = $null; PathTerms = @() }
    if ([string]::IsNullOrWhiteSpace($q)) { return $res }
    if ($script:UseRegex) {
        $res.Include = @($q.Trim())
        return $res
    }
    $tokens = $q.Trim().Split([char[]]@(' ', "`t"), [StringSplitOptions]::RemoveEmptyEntries)
    foreach ($t in $tokens) {
        $tl = $t.ToLowerInvariant()
        if ($tl.StartsWith('ext:') -and $tl.Length -gt 4) {
            $res.Exts = $tl.Substring(4).Split(';') | Where-Object { $_ -ne '' }
        } elseif ($tl.StartsWith('path:')) {
            if ($tl.Length -gt 5) { $res.PathTerms += $tl.Substring(5) }
        } elseif ($t.StartsWith('-') -and $t.Length -gt 1) {
            $res.Exclude += $t.Substring(1).ToLowerInvariant()
        } else {
            $res.Include += $t.ToLowerInvariant()
        }
    }
    return $res
}

function Item-Matches([string[]]$it, $q) {
    if ($script:OnlyFiles -and $it[9] -eq 1) { return $false }
    if ($script:OnlyFolders -and $it[9] -eq 0) { return $false }
    if ($q.Include.Count -eq 0 -and $q.Exclude.Count -eq 0 -and $null -eq $q.Exts -and $q.PathTerms.Count -eq 0) { return $true }

    $targetName = if ($script:MatchCase) { $it[1] } else { $it[8] }
    $targetRel  = if ($script:MatchCase) { $it[0] } else { $it[7] }

    if ($q.Include.Count -gt 0) {
        if ($script:UseRegex) {
            $opts = [System.Text.RegularExpressions.RegexOptions]::Compiled
            if (-not $script:MatchCase) { $opts = $opts -bor [System.Text.RegularExpressions.RegexOptions]::IgnoreCase }
            $t = if ($script:MatchPath) { $targetRel } else { $targetName }
            return [System.Text.RegularExpressions.Regex]::IsMatch($t, $q.Include[0], $opts)
        }
    }

    if ($null -ne $q.Exts) {
        $e = $it[2].TrimStart('.').ToLowerInvariant()
        if ($it[9] -eq 1) {
            if ($q.Exts -notcontains 'dir') { return $false }
        } else {
            if ($q.Exts -notcontains $e -and $q.Exts -notcontains ('*.' + $e)) { return $false }
        }
    }
    foreach ($term in $q.Include) {
        $t = if ($script:MatchPath) { $targetRel } else { $targetName }
        if ($t.IndexOf($term, [StringComparison]::Ordinal) -lt 0) { return $false }
    }
    foreach ($term in $q.PathTerms) {
        if ($targetRel.IndexOf($term, [StringComparison]::Ordinal) -lt 0) { return $false }
    }
    foreach ($term in $q.Exclude) {
        $t = if ($script:MatchPath) { $targetRel } else { $targetName }
        if ($t.IndexOf($term, [StringComparison]::Ordinal) -ge 0) { return $false }
    }
    return $true
}

function Sort-View {
    if ($script:View.Count -le 1) { return }
    $col = $script:SortCol
    $n = $script:View.Count
    $keys = New-Object 'string[]' $n
    for ($i = 0; $i -lt $n; $i++) {
        $it = $script:View[$i]
        switch ($col) {
            0 { $keys[$i] = $it[8] }
            1 { $keys[$i] = $it[7] }
            2 { $keys[$i] = $it[5].ToString('D20') }
            3 { $keys[$i] = $it[6].ToString('D20') }
            4 { $keys[$i] = $it[2] }
            default { $keys[$i] = $it[8] }
        }
    }
    [Array]::Sort($keys, $script:View)
    if (-not $script:SortAsc) { [Array]::Reverse($script:View) }
}

function Update-Results {
    $query = Parse-Query $SearchBox.Text
    $list = New-Object 'System.Collections.Generic.List[object]'
    foreach ($it in $script:Items) {
        if (Item-Matches $it $query) { $list.Add($it) }
    }
    $script:View = $list.ToArray()
    Sort-View
    $ResultList.VirtualListSize = $script:View.Count
    $ResultList.Invalidate()
    Update-Status
}

function Update-Status {
    $cnt = $script:View.Count
    $total = $script:Items.Count
    $StatusLeft.Text = "找到 $cnt 项（共 $total 项）"
    $StatusRight.Text = "索引: $($script:Root)  ·  更新于 $($script:LastIndexed)  ·  $($script:RootName)"
    $form.Text = "USB Everything v$Version  -  $($script:Root)  [$cnt / $total]"
}

# ---------- 图标缓存（Windows Shell 关联图标，与 Everything 一致） ----------
$ShellIconCode = @'
using System;
using System.Drawing;
using System.Runtime.InteropServices;
public static class UsbEverythingShellIcon {
    [StructLayout(LayoutKind.Sequential)]
    public struct SHFILEINFO {
        public IntPtr hIcon;
        public int iIcon;
        public uint dwAttributes;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string szDisplayName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 80)] public string szTypeName;
    }
    [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
    private static extern IntPtr SHGetFileInfo(string pszPath, uint dwFileAttributes,
        out SHFILEINFO psfi, uint cbFileInfo, uint uFlags);
    [DllImport("user32.dll")]
    private static extern bool DestroyIcon(IntPtr hIcon);

    public static Bitmap GetIcon(string path, uint attributes, bool useFileAttributes) {
        const uint SHGFI_ICON = 0x00000100;
        const uint SHGFI_SMALLICON = 0x00000001;
        const uint SHGFI_USEFILEATTRIBUTES = 0x00000010;
        uint flags = SHGFI_ICON | SHGFI_SMALLICON;
        if (useFileAttributes) flags |= SHGFI_USEFILEATTRIBUTES;
        SHFILEINFO fi;
        IntPtr r = SHGetFileInfo(path, attributes, out fi,
            (uint)Marshal.SizeOf(typeof(SHFILEINFO)), flags);
        if (r == IntPtr.Zero || fi.hIcon == IntPtr.Zero) return null;
        try {
            using (Icon ic = (Icon)Icon.FromHandle(fi.hIcon).Clone()) { return ic.ToBitmap(); }
        } finally { DestroyIcon(fi.hIcon); }
    }
}
'@
try {
    Add-Type -TypeDefinition $ShellIconCode -ReferencedAssemblies System.Drawing -ErrorAction Stop
    $script:ShellIconsReady = $true
} catch { $script:ShellIconsReady = $false }

function Get-ShellIconBitmap([string]$path, [uint32]$attr, [bool]$useAttr) {
    if (-not $script:ShellIconsReady) { return $null }
    try { return [UsbEverythingShellIcon]::GetIcon($path, $attr, $useAttr) } catch { return $null }
}

function New-FolderBitmap {
    $bmp = New-Object System.Drawing.Bitmap(16, 16)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $brush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 248, 200, 76))
    $g.FillRectangle($brush, 1, 4, 14, 10)
    $g.FillRectangle($brush, 1, 3, 6, 2)
    $pen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(255, 205, 150, 42))
    $g.DrawRectangle($pen, 1, 4, 14, 10)
    $g.Dispose(); $brush.Dispose(); $pen.Dispose()
    return $bmp
}

function Add-BitmapToIconList([System.Drawing.Bitmap]$bmp) {
    # PowerShell 5.1 会把 Add(Image) 绑定到 void 重载，因此用 Count-1 取新索引
    # 不主动 Dispose 位图：WinForms ImageList 在绘制时仍可能引用它
    [void]$IconList.Images.Add([System.Drawing.Image]$bmp)
    return ($IconList.Images.Count - 1)
}

function Get-IconIndex([string]$ext, [int]$isDir, [string]$fullPath) {
    if ($isDir -eq 1) { return $script:FolderIconIdx }
    $key = $ext.ToLowerInvariant()
    $exists = -not [string]::IsNullOrEmpty($fullPath) -and [System.IO.File]::Exists($fullPath)

    # exe / lnk 按真实路径取图标：显示程序自身图标和快捷方式箭头
    if (($key -eq '.exe' -or $key -eq '.lnk') -and $exists) {
        if ($script:IconByPath.ContainsKey($fullPath)) { return $script:IconByPath[$fullPath] }
        $bmp = Get-ShellIconBitmap $fullPath 0 $false
        if ($null -eq $bmp) {
            try {
                $ic = [System.Drawing.Icon]::ExtractAssociatedIcon($fullPath)
                if ($null -ne $ic) { $bmp = $ic.ToBitmap(); $ic.Dispose() }
            } catch {}
        }
        if ($null -ne $bmp) {
            $idx = Add-BitmapToIconList $bmp
            $script:IconByPath[$fullPath] = $idx
            return $idx
        }
    }

    if ($script:IconByExt.ContainsKey($key)) { return $script:IconByExt[$key] }
    $idx = $script:FileIconIdx
    $bmp = Get-ShellIconBitmap ('__icon__' + $key) 0x80 $true
    if ($null -eq $bmp -and $exists) {
        try {
            $ic = [System.Drawing.Icon]::ExtractAssociatedIcon($fullPath)
            if ($null -ne $ic) { $bmp = $ic.ToBitmap(); $ic.Dispose() }
        } catch {}
    }
    if ($null -ne $bmp) { $idx = Add-BitmapToIconList $bmp }
    $script:IconByExt[$key] = $idx
    return $idx
}

# ---------- 界面构建 ----------
$form = New-Object System.Windows.Forms.Form
$form.Text = 'USB Everything'
$form.StartPosition = 'CenterScreen'
$form.Size = New-Object System.Drawing.Size(1000, 660)
$form.MinimumSize = New-Object System.Drawing.Size(620, 400)
$form.KeyPreview = $true
$form.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)
$form.BackColor = [System.Drawing.Color]::FromArgb(250, 250, 250)
$script:AppIcon = $null
try {
    if (-not [string]::IsNullOrEmpty($env:USBEVERYTHING_EXE) -and [System.IO.File]::Exists($env:USBEVERYTHING_EXE)) {
        $script:AppIcon = [System.Drawing.Icon]::ExtractAssociatedIcon($env:USBEVERYTHING_EXE)
    }
    if ($null -eq $script:AppIcon -and [System.IO.File]::Exists($IconPath)) {
        $script:AppIcon = [System.Drawing.Icon]::new($IconPath)
    }
    if ($null -ne $script:AppIcon) { $form.Icon = $script:AppIcon }
} catch {}

$IconList = New-Object System.Windows.Forms.ImageList
$IconList.ImageSize = New-Object System.Drawing.Size(16, 16)
$IconList.ColorDepth = [System.Windows.Forms.ColorDepth]::Depth32Bit
$folderBmp = Get-ShellIconBitmap 'folder' 0x10 $true
if ($null -eq $folderBmp) { $folderBmp = New-FolderBitmap }
[void]$IconList.Images.Add([System.Drawing.Image]$folderBmp)
$genericBmp = Get-ShellIconBitmap '__icon__.txt' 0x80 $true
if ($null -eq $genericBmp) { $genericBmp = [System.Drawing.SystemIcons]::Application.ToBitmap() }
[void]$IconList.Images.Add([System.Drawing.Image]$genericBmp)

# 顶部搜索栏（双行布局：先设定与窗体一致的初始宽度，避免 Anchor 以 Panel 默认 200px 计算负边距）
$TopPanel = New-Object System.Windows.Forms.Panel
$TopPanel.Dock = 'Top'
$TopPanel.Size = New-Object System.Drawing.Size(984, 84)
$TopPanel.BackColor = [System.Drawing.Color]::FromArgb(245, 246, 248)

$DriveCombo = New-Object System.Windows.Forms.ComboBox
$DriveCombo.DropDownStyle = 'DropDownList'
$DriveCombo.Size = New-Object System.Drawing.Size(84, 28)
$DriveCombo.Location = New-Object System.Drawing.Point(10, 8)
$DriveCombo.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)
$DriveCombo.Anchor = [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Top
$TopPanel.Controls.Add($DriveCombo)

$SearchIcon = New-Object System.Windows.Forms.PictureBox
$SearchIcon.Size = New-Object System.Drawing.Size(16, 16)
$SearchIcon.Location = New-Object System.Drawing.Point(99, 14)
$SearchIcon.Anchor = [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Top
$SearchIcon.SizeMode = 'Zoom'
try {
    if ([System.IO.File]::Exists($IconPath)) {
        $SearchIcon.Image = ([System.Drawing.Icon]::new($IconPath, 16, 16)).ToBitmap()
    } elseif ($null -ne $script:AppIcon) {
        $SearchIcon.Image = $script:AppIcon.ToBitmap()
    }
} catch {}
$TopPanel.Controls.Add($SearchIcon)

$SearchBox = New-Object System.Windows.Forms.TextBox
$SearchBox.Location = New-Object System.Drawing.Point(122, 8)
$SearchBox.Size = New-Object System.Drawing.Size(852, 28)
$SearchBox.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 11)
$SearchBox.Anchor = [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right -bor [System.Windows.Forms.AnchorStyles]::Top
$TopPanel.Controls.Add($SearchBox)

# 第二行：筛选按钮靠左排列，窗口缩小时也不会被挤出可视范围
$BtnCase = New-Object System.Windows.Forms.CheckBox
$BtnCase.Text = 'Aa'; $BtnCase.Appearance = 'Button'; $BtnCase.AutoSize = $true
$BtnCase.Location = New-Object System.Drawing.Point(10, 46)
$BtnCase.Anchor = [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Top
$TopPanel.Controls.Add($BtnCase)

$BtnPath = New-Object System.Windows.Forms.CheckBox
$BtnPath.Text = '路径'; $BtnPath.Appearance = 'Button'; $BtnPath.AutoSize = $true
$BtnPath.Location = New-Object System.Drawing.Point(56, 46)
$BtnPath.Anchor = [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Top
$TopPanel.Controls.Add($BtnPath)

$BtnRegex = New-Object System.Windows.Forms.CheckBox
$BtnRegex.Text = '.*'; $BtnRegex.Appearance = 'Button'; $BtnRegex.AutoSize = $true
$BtnRegex.Location = New-Object System.Drawing.Point(112, 46)
$BtnRegex.Anchor = [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Top
$TopPanel.Controls.Add($BtnRegex)

$BtnFiles = New-Object System.Windows.Forms.CheckBox
$BtnFiles.Text = '仅文件'; $BtnFiles.Appearance = 'Button'; $BtnFiles.AutoSize = $true
$BtnFiles.Location = New-Object System.Drawing.Point(152, 46)
$BtnFiles.Anchor = [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Top
$TopPanel.Controls.Add($BtnFiles)

$BtnFolders = New-Object System.Windows.Forms.CheckBox
$BtnFolders.Text = '仅文件夹'; $BtnFolders.Appearance = 'Button'; $BtnFolders.AutoSize = $true
$BtnFolders.Location = New-Object System.Drawing.Point(220, 46)
$BtnFolders.Anchor = [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Top
$TopPanel.Controls.Add($BtnFolders)

$BtnRebuild = New-Object System.Windows.Forms.Button
$BtnRebuild.Text = '重建索引 (F5)'; $BtnRebuild.AutoSize = $true
$BtnRebuild.Location = New-Object System.Drawing.Point(300, 46)
$BtnRebuild.Anchor = [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Top
$TopPanel.Controls.Add($BtnRebuild)

# 停靠顺序：Fill 先加入，Top / Bottom 后加入，确保停靠计算时 Fill 占据剩余区域
# 结果列表（虚拟模式，支持大索引）
$ResultList = New-Object System.Windows.Forms.ListView
$ResultList.Dock = 'Fill'
$ResultList.View = 'Details'
$ResultList.VirtualMode = $true
$ResultList.FullRowSelect = $true
$ResultList.GridLines = $false
$ResultList.SmallImageList = $IconList
$ResultList.HideSelection = $false
$ResultList.MultiSelect = $true
[void]$ResultList.Columns.Add('名称', 290)
[void]$ResultList.Columns.Add('路径', 400)
[void]$ResultList.Columns.Add('大小', 95, 'Right')
[void]$ResultList.Columns.Add('修改日期', 145)
[void]$ResultList.Columns.Add('类型', 90)
$form.Controls.Add($ResultList)

# 状态栏
$StatusBar = New-Object System.Windows.Forms.StatusStrip
$StatusLeft = New-Object System.Windows.Forms.ToolStripStatusLabel
$StatusLeft.Text = '就绪'
$StatusSpring = New-Object System.Windows.Forms.ToolStripStatusLabel
$StatusSpring.Spring = $true
$StatusRight = New-Object System.Windows.Forms.ToolStripStatusLabel
$StatusRight.Text = ''
[void]$StatusBar.Items.Add($StatusLeft)
[void]$StatusBar.Items.Add($StatusSpring)
[void]$StatusBar.Items.Add($StatusRight)
$form.Controls.Add($StatusBar)

$form.Controls.Add($TopPanel)

# 右键菜单
$Ctx = New-Object System.Windows.Forms.ContextMenuStrip
$MiOpen = $Ctx.Items.Add('打开 (Enter)')
$MiFolder = $Ctx.Items.Add('打开所在文件夹 (Ctrl+Enter)')
[void]$Ctx.Items.Add('-')
$MiCopyPath = $Ctx.Items.Add('复制完整路径 (Ctrl+C)')
$MiCopyFile = $Ctx.Items.Add('复制文件...')
[void]$Ctx.Items.Add('-')
$MiRefresh = $Ctx.Items.Add('刷新索引')
$MiRebuild = $Ctx.Items.Add('重建索引 (F5)')
$ResultList.ContextMenuStrip = $Ctx

function Get-SelectedEntry {
    if ($ResultList.SelectedIndices.Count -eq 0) { return $null }
    return $script:View[$ResultList.SelectedIndices[0]]
}

function Open-Entry([int]$mode) {
    $it = Get-SelectedEntry
    if ($null -eq $it) { return }
    $full = [System.IO.Path]::Combine($script:Root, $it[0])
    if ($mode -eq 0) {
        if ($it[9] -eq 1) { Start-Process 'explorer.exe' -ArgumentList "`"$full`"" }
        else { try { Start-Process -FilePath $full } catch {} }
    } else {
        $parent = if ($it[9] -eq 1) { $full } else { [System.IO.Path]::GetDirectoryName($full) }
        Start-Process 'explorer.exe' -ArgumentList "`"$parent`""
    }
}

$MiOpen.Add_Click({ Open-Entry 0 })
$MiFolder.Add_Click({ Open-Entry 1 })
$MiCopyPath.Add_Click({
    $it = Get-SelectedEntry
    if ($null -ne $it) {
        [System.Windows.Forms.Clipboard]::SetText([System.IO.Path]::Combine($script:Root, $it[0]))
    }
})
$MiCopyFile.Add_Click({
    $it = Get-SelectedEntry
    if ($null -ne $it -and $it[9] -eq 0) {
        $files = New-Object System.Collections.Specialized.StringCollection
        [void]$files.Add([System.IO.Path]::Combine($script:Root, $it[0]))
        [System.Windows.Forms.Clipboard]::SetFileDropList($files)
    }
})
$MiRefresh.Add_Click({ Build-Index $true })
$MiRebuild.Add_Click({ Build-Index $false })

# ---------- 事件 ----------
$Debounce = New-Object System.Windows.Forms.Timer
$Debounce.Interval = 120
$Debounce.Add_Tick({ $Debounce.Stop(); Update-Results })
$SearchBox.Add_TextChanged({ $Debounce.Stop(); $Debounce.Start() })

$WatchTimer = New-Object System.Windows.Forms.Timer
$WatchTimer.Interval = 20000
$WatchTimer.Add_Tick({ Build-Index $true })

foreach ($cb in @($BtnCase, $BtnPath, $BtnRegex, $BtnFiles, $BtnFolders)) {
    $cb.Add_CheckedChanged({
        $script:MatchCase   = $BtnCase.Checked
        $script:MatchPath   = $BtnPath.Checked
        $script:UseRegex    = $BtnRegex.Checked
        $script:OnlyFiles   = $BtnFiles.Checked
        $script:OnlyFolders = $BtnFolders.Checked
        Save-Config
        Update-Results
    })
}

$BtnRebuild.Add_Click({ Build-Index $false })

$ResultList.Add_RetrieveVirtualItem({
    param($s, $e)
    $idx = $e.ItemIndex
    if ($idx -lt 0 -or $idx -ge $script:View.Count) { return }
    $it = $script:View[$idx]
    $li = New-Object System.Windows.Forms.ListViewItem($it[1])
    [void]$li.SubItems.Add($it[10])
    [void]$li.SubItems.Add($it[3])
    [void]$li.SubItems.Add($it[4])
    [void]$li.SubItems.Add($it[2].TrimStart('.'))
    $li.ImageIndex = Get-IconIndex $it[2] $it[9] ([System.IO.Path]::Combine($script:Root, $it[0]))
    $e.Item = $li
})

$ResultList.Add_ColumnClick({
    param($s, $e)
    $col = $e.Column
    if ($script:SortCol -eq $col) { $script:SortAsc = -not $script:SortAsc }
    else { $script:SortCol = $col; $script:SortAsc = $true }
    Save-Config
    Sort-View
    $ResultList.Invalidate()
})

$ResultList.Add_DoubleClick({ Open-Entry 0 })

$form.Add_KeyDown({
    param($s, $e)
    if ($e.Control -and $e.KeyCode -eq 'F') { $SearchBox.Focus(); $SearchBox.SelectAll(); $e.Handled = $true }
    elseif ($e.KeyCode -eq 'F5') { Build-Index $false; $e.Handled = $true }
    elseif ($e.KeyCode -eq 'Escape' -and $SearchBox.Text -ne '') { $SearchBox.Text = ''; $SearchBox.Focus(); $e.Handled = $true }
})

$SearchBox.Add_KeyDown({
    param($s, $e)
    if ($e.KeyCode -eq 'Enter') { Open-Entry 0; $e.Handled = $true }
    elseif ($e.KeyCode -eq 'Escape') { if ($SearchBox.Text -ne '') { $SearchBox.Text = '' } else { $form.Close() }; $e.Handled = $true }
    elseif ($e.Control -and $e.KeyCode -eq 'C' -and $SearchBox.SelectedText -eq '') { $e.Handled = $false }
})

$ResultList.Add_KeyDown({
    param($s, $e)
    if ($e.KeyCode -eq 'Enter') {
        if ($e.Control) { Open-Entry 1 } else { Open-Entry 0 }
        $e.Handled = $true
    } elseif ($e.Control -and $e.KeyCode -eq 'C') {
        $it = Get-SelectedEntry
        if ($null -ne $it) { [System.Windows.Forms.Clipboard]::SetText([System.IO.Path]::Combine($script:Root, $it[0])) }
        $e.Handled = $true
    } elseif ($e.KeyCode -eq 'F5') { Build-Index $false; $e.Handled = $true }
})

# 托盘图标（Everything 风格）
$Tray = New-Object System.Windows.Forms.NotifyIcon
$Tray.Text = "USB Everything v$Version"
try {
    if ([System.IO.File]::Exists($IconPath)) { $Tray.Icon = [System.Drawing.Icon]::new($IconPath, 16, 16) }
    elseif ($null -ne $script:AppIcon) { $Tray.Icon = $script:AppIcon }
    else { $Tray.Icon = [System.Drawing.SystemIcons]::Application }
} catch { $Tray.Icon = [System.Drawing.SystemIcons]::Application }
$TrayMenu = New-Object System.Windows.Forms.ContextMenuStrip
$MiTrayShow = $TrayMenu.Items.Add('显示 / 隐藏')
$MiTrayRebuild = $TrayMenu.Items.Add('重建索引')
[void]$TrayMenu.Items.Add('-')
$MiTrayExit = $TrayMenu.Items.Add('退出')
$Tray.ContextMenuStrip = $TrayMenu
$Tray.Visible = $true
function Toggle-Window {
    if ($form.Visible) { $form.Hide() } else { $form.Show(); $form.Activate() }
}
$Tray.Add_DoubleClick({ Toggle-Window })
$MiTrayShow.Add_Click({ Toggle-Window })
$MiTrayRebuild.Add_Click({ Build-Index $false })
$MiTrayExit.Add_Click({ $Tray.Visible = $false; $form.Close() })

$form.Add_FormClosing({
    Save-Config
    $WatchTimer.Stop(); $Debounce.Stop()
    $Tray.Visible = $false
    $Tray.Dispose()
})

# ---------- 盘符选择与启动 ----------
Load-Config
$BtnCase.Checked    = $script:MatchCase
$BtnPath.Checked    = $script:MatchPath
$BtnRegex.Checked   = $script:UseRegex
$BtnFiles.Checked   = $script:OnlyFiles
$BtnFolders.Checked = $script:OnlyFolders

$DriveCombo.Add_SelectedIndexChanged({
    if ($script:SuppressDriveEvent) { return }
    $l = $DriveCombo.SelectedItem.ToString().Substring(0, 1)
    Set-TargetDrive $l
    $cached = Read-IndexCache
    if ($cached.Count -gt 0 -and (Test-Path -LiteralPath $script:IndexFile)) {
        $script:Items = $cached
        $script:LastIndexed = (Get-Item -LiteralPath $script:IndexFile).LastWriteTime.ToString('HH:mm:ss')
        Update-Status
        Update-Results
        Build-Index $true
    } else {
        Build-Index $false
    }
})

$allDrives = Get-UsableDrives
$selfLetter = ([System.IO.Path]::GetPathRoot($AppDir)).Substring(0, 1).ToUpperInvariant()
$selfInfo = Get-DriveInfo $selfLetter
$removable = @($allDrives | Where-Object { $_.Removable })

$script:SuppressDriveEvent = $true
$ordered = @($removable) + @($allDrives | Where-Object { -not $_.Removable })
foreach ($d in $ordered) {
    $label = if ([string]::IsNullOrWhiteSpace($d.Label)) { $d.Letter } else { $d.Label }
    $tag = if ($d.Removable) { 'U盘' } else { '本地盘' }
    [void]$DriveCombo.Items.Add("$($d.Letter): $label [$tag]")
}
$chosen = $selfLetter
if (-not $selfInfo.Removable -and $removable.Count -gt 0) {
    $chosen = ($removable | Sort-Object Size -Descending)[0].Letter
}
$idx = 0
for ($i = 0; $i -lt $DriveCombo.Items.Count; $i++) {
    if ($DriveCombo.Items[$i].ToString().StartsWith($chosen + ':')) { $idx = $i; break }
}
$DriveCombo.SelectedIndex = $idx
$script:SuppressDriveEvent = $false

Set-TargetDrive $chosen
$cached = Read-IndexCache
if ($cached.Count -gt 0 -and (Test-Path -LiteralPath $script:IndexFile)) {
    $script:Items = $cached
    $script:LastIndexed = (Get-Item -LiteralPath $script:IndexFile).LastWriteTime.ToString('HH:mm:ss')
    Update-Status
    Update-Results
    Build-Index $true
} else {
    Build-Index $false
}
$WatchTimer.Start()
$form.Add_Shown({ $SearchBox.Focus() })

[void]$form.ShowDialog()
