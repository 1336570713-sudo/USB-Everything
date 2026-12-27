# ============================================================
# build_icon.ps1 - 生成 USB Everything 检索程序图标
# 输出: assets/app.png (512x512) 与 assets/app.ico (多尺寸 PNG-in-ICO)
# 仅依赖 Windows 自带 PowerShell 5.1 + System.Drawing
# ============================================================
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$Assets = Join-Path $Root 'assets'
if (-not (Test-Path -LiteralPath $Assets)) { New-Item -ItemType Directory -Path $Assets -Force | Out-Null }

function New-RoundedPath([int]$x, [int]$y, [int]$w, [int]$h, [int]$r) {
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath
    $p.AddArc($x, $y, $r * 2, $r * 2, 180, 90)
    $p.AddArc($x + $w - $r * 2, $y, $r * 2, $r * 2, 270, 90)
    $p.AddArc($x + $w - $r * 2, $y + $h - $r * 2, $r * 2, $r * 2, 0, 90)
    $p.AddArc($x, $y + $h - $r * 2, $r * 2, $r * 2, 90, 90)
    $p.CloseFigure()
    return $p
}

function Render-BaseIcon {
    $S = 512
    $bmp = New-Object System.Drawing.Bitmap($S, $S, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
    $g.Clear([System.Drawing.Color]::Transparent)

    # 圆角蓝色渐变底
    $bg = New-RoundedPath 20 20 472 472 104
    $grad = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
        (New-Object System.Drawing.Point(20, 20)),
        (New-Object System.Drawing.Point(492, 492)),
        [System.Drawing.Color]::FromArgb(255, 46, 128, 255),
        [System.Drawing.Color]::FromArgb(255, 14, 62, 190))
    $g.FillPath($grad, $bg)
    $border = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(120, 255, 255, 255), 4)
    $g.DrawPath($border, $bg)

    # 顶部柔和高光
    $gl = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
        (New-Object System.Drawing.Point(256, 20)),
        (New-Object System.Drawing.Point(256, 492)),
        [System.Drawing.Color]::FromArgb(48, 255, 255, 255),
        [System.Drawing.Color]::FromArgb(0, 255, 255, 255))
    $hl = New-RoundedPath 20 20 472 472 104
    $g.FillPath($gl, $hl)

    # 放大镜镜片（半透明浅蓝）
    $cx = 214; $cy = 214; $r = 112
    $glass = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(70, 235, 245, 255))
    $g.FillEllipse($glass, $cx - $r, $cy - $r, $r * 2, $r * 2)

    # 镜片内的 U 盘：银色 USB 接头 + 白色机身 + 三条文件线
    $usb = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(240, 255, 255, 255))
    $metal = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 196, 216, 240))
    $g.FillRectangle($metal, 188, 142, 52, 38)                 # 接头
    $body = New-RoundedPath 164 176 100 112 18
    $g.FillPath($usb, $body)
    $line = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(255, 24, 92, 200), 8)
    $line.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
    $line.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
    $g.DrawLine($line, 186, 212, 242, 212)
    $g.DrawLine($line, 186, 236, 232, 236)
    $g.DrawLine($line, 186, 260, 220, 260)

    # 放大镜白色圆环与手柄
    $lw = New-Object System.Drawing.Pen([System.Drawing.Color]::White, 28)
    $g.DrawEllipse($lw, $cx - $r, $cy - $r, $r * 2, $r * 2)
    $handle = New-Object System.Drawing.Pen([System.Drawing.Color]::White, 38)
    $handle.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
    $handle.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
    $g.DrawLine($handle, 296, 296, 404, 404)

    # 右下角青色"极速"星芒
    $spark = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 92, 240, 220))
    $g.FillEllipse($spark, 374, 112, 34, 34)
    $spark2 = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(210, 180, 255, 240))
    $g.FillEllipse($spark2, 416, 156, 18, 18)

    $g.Dispose()
    return $bmp
}

function Save-PngBytes([System.Drawing.Image]$img, [int]$size) {
    $target = New-Object System.Drawing.Bitmap($size, $size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($target)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $g.DrawImage($img, 0, 0, $size, $size)
    $g.Dispose()
    $ms = New-Object System.IO.MemoryStream
    $target.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
    $target.Dispose()
    return $ms.ToArray()
}

function Write-Ico([string]$path, [int[]]$sizes, [byte[][]]$pngs) {
    $ms = New-Object System.IO.MemoryStream
    $bw = New-Object System.IO.BinaryWriter($ms)
    $bw.Write([uint16]0)
    $bw.Write([uint16]1)
    $bw.Write([uint16]$sizes.Count)
    $offset = 6 + 16 * $sizes.Count
    for ($i = 0; $i -lt $sizes.Count; $i++) {
        $dim = if ($sizes[$i] -ge 256) { 0 } else { [byte]$sizes[$i] }
        $bw.Write([byte]$dim); $bw.Write([byte]$dim)
        $bw.Write([byte]0); $bw.Write([byte]0)
        $bw.Write([uint16]1); $bw.Write([uint16]32)
        $bw.Write([uint32]$pngs[$i].Length)
        $bw.Write([uint32]$offset)
        $offset += $pngs[$i].Length
    }
    for ($i = 0; $i -lt $pngs.Count; $i++) { $bw.Write($pngs[$i]) }
    [System.IO.File]::WriteAllBytes($path, $ms.ToArray())
    $bw.Dispose(); $ms.Dispose()
}

$base = Render-BaseIcon
$png512 = Save-PngBytes $base 512
[System.IO.File]::WriteAllBytes((Join-Path $Assets 'app.png'), $png512)

$sizes = @(16, 24, 32, 48, 64, 128, 256)
$pngs = New-Object 'System.Collections.Generic.List[byte[]]'
foreach ($s in $sizes) { $pngs.Add((Save-PngBytes $base $s)) }
Write-Ico (Join-Path $Assets 'app.ico') $sizes $pngs.ToArray()
$base.Dispose()

$icoSize = (Get-Item (Join-Path $Assets 'app.ico')).Length
$pngSize = (Get-Item (Join-Path $Assets 'app.png')).Length
Write-Output "Generated assets/app.ico ($icoSize bytes) and assets/app.png ($pngSize bytes)"
