#requires -Version 5.1
<#
.SYNOPSIS
  Generates and optionally applies the Pink Windows cursor set.

.DESCRIPTION
  Draws every standard Windows cursor role in the Pink Windows palette, writes
  multi-resolution .cur files (32 px and 48 px), and can register them as the
  current user's cursor scheme.

.PARAMETER OutDir
  Directory that receives the .cur files.

.PARAMETER Apply
  Register the generated cursors in HKCU and activate them immediately.

.PARAMETER ContactSheet
  Path of a PNG preview sheet with every generated cursor.
#>
[CmdletBinding()]
param(
  [string]$OutDir = (Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Cursors\Pink Windows'),
  [switch]$Apply,
  [string]$ContactSheet = (Join-Path $env:TEMP 'pink-cursors-preview.png')
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$Deep   = [Drawing.ColorTranslator]::FromHtml('#C2185B')
$Hot    = [Drawing.ColorTranslator]::FromHtml('#FF4FA3')
$Soft   = [Drawing.ColorTranslator]::FromHtml('#FFB6D9')
$Pale   = [Drawing.ColorTranslator]::FromHtml('#FFE4F1')
$White  = [Drawing.Color]::White

# ------------------------------------------------------------- primitives ----
function New-Pen([Drawing.Color]$Color, [double]$Width) {
  $p = [Drawing.Pen]::new($Color, [float]$Width)
  $p.LineJoin = [Drawing.Drawing2D.LineJoin]::Round
  $p.StartCap = [Drawing.Drawing2D.LineCap]::Round
  $p.EndCap   = [Drawing.Drawing2D.LineCap]::Round
  return $p
}

function Draw-FilledPath($g, $path, [double]$s, [Drawing.Color]$fill) {
  $white = New-Pen ([Drawing.Color]::FromArgb(235, 255, 255, 255)) (4.0 * $s)
  $g.DrawPath($white, $path)
  $deep = New-Pen $Deep (2.4 * $s)
  $g.DrawPath($deep, $path)
  $brush = [Drawing.SolidBrush]::new($fill)
  $g.FillPath($brush, $path)
  $brush.Dispose(); $white.Dispose(); $deep.Dispose()
}

function Draw-FillOnly($g, $pts, [double]$s, [Drawing.Color]$fill) {
  $pf = [Drawing.PointF[]]::new($pts.Count)
  for ($i = 0; $i -lt $pts.Count; $i++) {
    $pf[$i] = [Drawing.PointF]::new([float]($pts[$i][0] * $s), [float]($pts[$i][1] * $s))
  }
  $path = [Drawing.Drawing2D.GraphicsPath]::new()
  $path.AddPolygon($pf)
  $path.CloseFigure()
  $brush = [Drawing.SolidBrush]::new($fill)
  $g.FillPath($brush, $path)
  $brush.Dispose(); $path.Dispose()
}

function Draw-FilledPolygon($g, $pts, [double]$s, [Drawing.Color]$fill) {
  $pf = [Drawing.PointF[]]::new($pts.Count)
  for ($i = 0; $i -lt $pts.Count; $i++) {
    $pf[$i] = [Drawing.PointF]::new([float]($pts[$i][0] * $s), [float]($pts[$i][1] * $s))
  }
  $path = [Drawing.Drawing2D.GraphicsPath]::new()
  $path.AddPolygon($pf)
  $path.CloseFigure()
  Draw-FilledPath $g $path $s $fill
  $path.Dispose()
}

function Draw-FilledEllipse($g, [double]$x, [double]$y, [double]$w, [double]$h, [double]$s, [Drawing.Color]$fill) {
  $path = [Drawing.Drawing2D.GraphicsPath]::new()
  $path.AddEllipse([float]($x * $s), [float]($y * $s), [float]($w * $s), [float]($h * $s))
  Draw-FilledPath $g $path $s $fill
  $path.Dispose()
}

function Draw-CasedLine($g, [double]$x1, [double]$y1, [double]$x2, [double]$y2, [double]$s, [double]$width, [Drawing.Color]$core) {
  $white = New-Pen ([Drawing.Color]::FromArgb(235, 255, 255, 255)) (($width + 2.6) * $s)
  $deep  = New-Pen $Deep (($width + 1.3) * $s)
  $hot   = New-Pen $core ($width * $s)
  $g.DrawLine($white, [float]($x1 * $s), [float]($y1 * $s), [float]($x2 * $s), [float]($y2 * $s))
  $g.DrawLine($deep,  [float]($x1 * $s), [float]($y1 * $s), [float]($x2 * $s), [float]($y2 * $s))
  $g.DrawLine($hot,   [float]($x1 * $s), [float]($y1 * $s), [float]($x2 * $s), [float]($y2 * $s))
  $white.Dispose(); $deep.Dispose(); $hot.Dispose()
}

# --------------------------------------------------------------- drawings ----
function Draw-ArrowShape($g, [double]$s) {
  Draw-FilledPolygon $g @(
    @(3, 2), @(3, 26), @(10, 19), @(14, 29), @(19, 27), @(15, 18), @(25, 18)
  ) $s $Hot
  $hl = New-Pen ([Drawing.Color]::FromArgb(160, 255, 255, 255)) (1.1 * $s)
  $g.DrawLine($hl, [float](5 * $s), [float](5 * $s), [float](5 * $s), [float](18 * $s))
  $hl.Dispose()
}

function Draw-HourglassShape($g, [double]$s) {
  Draw-FilledPolygon $g @(
    @(8, 5), @(24, 5), @(17.5, 16), @(24, 27), @(8, 27), @(14.5, 16)
  ) $s $Soft
  Draw-FillOnly $g @(@(9.6, 7.2), @(22.4, 7.2), @(16.4, 14.6)) $s $Hot
  Draw-FillOnly $g @(@(16.4, 17.4), @(22.4, 24.8), @(9.6, 24.8)) $s $Hot
}

function Draw-DoubleArrow($g, [double]$s, [double]$angle) {
  $state = $g.Save()
  $g.TranslateTransform([float](16 * $s), [float](16 * $s))
  $g.RotateTransform([float]$angle)
  $g.TranslateTransform([float](-16 * $s), [float](-16 * $s))
  Draw-FilledPolygon $g @(
    @(16, 2), @(9, 11), @(13, 11), @(13, 21), @(9, 21),
    @(16, 30), @(23, 21), @(19, 21), @(19, 11), @(23, 11)
  ) $s $Hot
  $g.Restore($state)
}

function Draw-HandShape($g, [double]$s) {
  Draw-FilledEllipse $g 8 16 16 12 $s $Pale
  Draw-FilledPolygon $g @(@(13, 4), @(19, 4), @(19, 19), @(13, 19)) $s $Pale
  Draw-FilledEllipse $g 6 14 7 11 $s $Pale
  Draw-FilledPolygon $g @(@(20, 17), @(23, 17), @(23, 25), @(20, 25)) $s $Pale
  Draw-FilledPolygon $g @(@(23, 18), @(26, 18), @(26, 25), @(23, 25)) $s $Pale
  Draw-FilledPolygon $g @(@(10, 25), @(24, 25), @(24, 30), @(10, 30)) $s $Hot
}

function Draw-CursorShape([string]$Role, $g, [double]$s) {
  switch ($Role) {
    'Arrow' {
      Draw-ArrowShape $g $s
    }
    'Help' {
      Draw-ArrowShape $g $s
      Draw-FilledEllipse $g 19 19 12 12 $s $Pale
      $font = [Drawing.Font]::new('Segoe UI', [float](11 * $s), [Drawing.FontStyle]::Bold, [Drawing.GraphicsUnit]::Pixel)
      $fmt = [Drawing.StringFormat]::new()
      $fmt.Alignment = [Drawing.StringAlignment]::Center
      $fmt.LineAlignment = [Drawing.StringAlignment]::Center
      $brush = [Drawing.SolidBrush]::new($Deep)
      $rect = [Drawing.RectangleF]::new([float](19 * $s), [float](19 * $s), [float](12 * $s), [float](12 * $s))
      $g.DrawString('?', $font, $brush, $rect, $fmt)
      $brush.Dispose(); $fmt.Dispose(); $font.Dispose()
    }
    'AppStarting' {
      Draw-ArrowShape $g $s
      $state = $g.Save()
      $g.TranslateTransform([float](18 * $s), [float](18 * $s))
      $g.ScaleTransform([float]0.4, [float]0.4)
      Draw-HourglassShape $g $s
      $g.Restore($state)
    }
    'Wait' {
      Draw-HourglassShape $g $s
    }
    'Crosshair' {
      Draw-CasedLine $g 16 2 16 12 $s 1.3 $Hot
      Draw-CasedLine $g 16 20 16 30 $s 1.3 $Hot
      Draw-CasedLine $g 2 16 12 16 $s 1.3 $Hot
      Draw-CasedLine $g 20 16 30 16 $s 1.3 $Hot
      Draw-FilledEllipse $g 14 14 4 4 $s $Hot
    }
    'IBeam' {
      Draw-CasedLine $g 16 5 16 27 $s 1.2 $Hot
      Draw-CasedLine $g 11 5 21 5 $s 1.2 $Hot
      Draw-CasedLine $g 11 27 21 27 $s 1.2 $Hot
    }
    'NWPen' {
      Draw-CasedLine $g 10 24 23 9 $s 4.0 $Soft
      Draw-FilledPolygon $g @(@(7, 27), @(11, 21), @(14, 24)) $s $Hot
      Draw-FilledEllipse $g 21 7 5 5 $s $Hot
      $hl = New-Pen ([Drawing.Color]::FromArgb(160, 255, 255, 255)) (1.0 * $s)
      $g.DrawLine($hl, [float](12 * $s), [float](23 * $s), [float](22 * $s), [float](10 * $s))
      $hl.Dispose()
    }
    'No' {
      Draw-FilledEllipse $g 5 5 22 22 $s $Pale
      Draw-CasedLine $g 9 9 23 23 $s 2.2 $Hot
    }
    'SizeNS'  { Draw-DoubleArrow $g $s 0 }
    'SizeWE'  { Draw-DoubleArrow $g $s 90 }
    'SizeNWSE'{ Draw-DoubleArrow $g $s 45 }
    'SizeNESW'{ Draw-DoubleArrow $g $s -45 }
    'SizeAll' {
      Draw-DoubleArrow $g $s 0
      Draw-DoubleArrow $g $s 90
    }
    'UpArrow' {
      Draw-FilledPolygon $g @(
        @(16, 3), @(8, 14), @(12, 14), @(12, 28), @(20, 28), @(20, 14), @(24, 14)
      ) $s $Hot
    }
    'Hand' {
      Draw-HandShape $g $s
    }
    'Pin' {
      Draw-FilledEllipse $g 10 5 12 12 $s $Hot
      Draw-FilledPolygon $g @(@(13, 15), @(19, 15), @(19, 18), @(13, 18)) $s $Soft
      Draw-CasedLine $g 16 18 16 30 $s 1.2 $Deep
    }
    'Person' {
      Draw-ArrowShape $g $s
      Draw-FilledEllipse $g 22 20 5 5 $s $Pale
      Draw-FilledPolygon $g @(@(20, 25), @(28, 25), @(28, 30), @(20, 30)) $s $Pale
    }
    default { Draw-ArrowShape $g $s }
  }
}

# ------------------------------------------------------------- CUR writer ----
function Get-BgraTopDown([Drawing.Bitmap]$bmp) {
  $w = $bmp.Width; $h = $bmp.Height
  $rect = [Drawing.Rectangle]::new(0, 0, $w, $h)
  $data = $bmp.LockBits($rect, [Drawing.Imaging.ImageLockMode]::ReadOnly, [Drawing.Imaging.PixelFormat]::Format32bppArgb)
  $stride = [Math]::Abs($data.Stride)
  $raw = New-Object byte[] ($stride * $h)
  [Runtime.InteropServices.Marshal]::Copy($data.Scan0, $raw, 0, $raw.Length)
  $topDown = $data.Stride -gt 0
  $bmp.UnlockBits($data)
  if ($topDown) { return $raw }
  $out = New-Object byte[] ($stride * $h)
  for ($y = 0; $y -lt $h; $y++) {
    [Array]::Copy($raw, (($h - 1 - $y) * $stride), $out, ($y * $stride), $stride)
  }
  return $out
}

function Write-CursorFile([string]$Path, [string]$Role, [int]$HotX, [int]$HotY) {
  $sizes = @(32, 48)
  $images = @()
  foreach ($size in $sizes) {
    $factor = 4
    $big = [Drawing.Bitmap]::new($size * $factor, $size * $factor, [Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [Drawing.Graphics]::FromImage($big)
    $g.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $g.CompositingQuality = [Drawing.Drawing2D.CompositingQuality]::HighQuality
    $g.Clear([Drawing.Color]::Transparent)
    $s = ($size * $factor) / 32.0
    Draw-CursorShape $Role $g $s
    $g.Dispose()

    $small = [Drawing.Bitmap]::new($size, $size, [Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $gs = [Drawing.Graphics]::FromImage($small)
    $gs.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $gs.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $gs.CompositingQuality = [Drawing.Drawing2D.CompositingQuality]::HighQuality
    $gs.DrawImage($big, 0, 0, $size, $size)
    $gs.Dispose(); $big.Dispose()

    $images += [pscustomobject]@{
      Bitmap = $small
      Size   = $size
      HotX   = [int][Math]::Round($HotX * $size / 32.0)
      HotY   = [int][Math]::Round($HotY * $size / 32.0)
    }
  }

  $blobs = [System.Collections.Generic.List[byte[]]]::new()
  foreach ($img in $images) {
    $pixels = Get-BgraTopDown $img.Bitmap
    $size   = $img.Size
    $xorSize = $size * $size * 4
    $andStride = [int]([Math]::Ceiling($size / 32.0) * 4)
    $andSize = $andStride * $size

    $ms = [IO.MemoryStream]::new()
    $bw = [IO.BinaryWriter]::new($ms)
    $bw.Write([uint32]40)
    $bw.Write([int32]$size)
    $bw.Write([int32]($size * 2))
    $bw.Write([uint16]1)
    $bw.Write([uint16]32)
    $bw.Write([uint32]0)
    $bw.Write([uint32]$xorSize)
    $bw.Write([int32]0); $bw.Write([int32]0); $bw.Write([uint32]0); $bw.Write([uint32]0)

    for ($row = 0; $row -lt $size; $row++) {
      $srcRow = $size - 1 - $row
      $bw.Write($pixels, ($srcRow * $size * 4), ($size * 4))
    }

    $and = New-Object byte[] $andSize
    for ($row = 0; $row -lt $size; $row++) {
      $srcRow = $size - 1 - $row
      for ($x = 0; $x -lt $size; $x++) {
        $a = $pixels[(($srcRow * $size + $x) * 4) + 3]
        if ($a -eq 0) {
          $and[($row * $andStride) + [int][Math]::Floor($x / 8)] = $and[($row * $andStride) + [int][Math]::Floor($x / 8)] -bor (0x80 -shr ($x % 8))
        }
      }
    }
    $bw.Write($and)
    $bw.Flush()
    $blobs.Add($ms.ToArray())
    $bw.Dispose(); $ms.Dispose()
    $img.Bitmap.Dispose()
  }

  $ms = [IO.MemoryStream]::new()
  $bw = [IO.BinaryWriter]::new($ms)
  $bw.Write([uint16]0)
  $bw.Write([uint16]2)
  $bw.Write([uint16]$images.Count)

  $offset = 6 + 16 * $images.Count
  for ($i = 0; $i -lt $images.Count; $i++) {
    $img = $images[$i]
    $blob = $blobs[$i]
    $bw.Write([byte]$img.Size)
    $bw.Write([byte]$img.Size)
    $bw.Write([byte]0)
    $bw.Write([byte]0)
    $bw.Write([uint16]$img.HotX)
    $bw.Write([uint16]$img.HotY)
    $bw.Write([uint32]$blob.Length)
    $bw.Write([uint32]$offset)
    $offset += $blob.Length
  }
  foreach ($blob in $blobs) { $bw.Write($blob) }
  $bw.Flush()
  [IO.File]::WriteAllBytes($Path, $ms.ToArray())
  $bw.Dispose(); $ms.Dispose()

  return [pscustomobject]@{ Role = $Role; File = $Path; HotX = $HotX; HotY = $HotY; Bytes = (Get-Item $Path).Length }
}

# ----------------------------------------------------------------- table -----
$cursors = @(
  @{ Role = 'Arrow';        File = 'Arrow.cur';        HotX = 2;  HotY = 2  },
  @{ Role = 'Help';         File = 'Help.cur';         HotX = 2;  HotY = 2  },
  @{ Role = 'AppStarting';  File = 'AppStarting.cur';  HotX = 2;  HotY = 2  },
  @{ Role = 'Wait';         File = 'Wait.cur';         HotX = 16; HotY = 16 },
  @{ Role = 'Crosshair';    File = 'Crosshair.cur';    HotX = 16; HotY = 16 },
  @{ Role = 'IBeam';        File = 'IBeam.cur';        HotX = 16; HotY = 16 },
  @{ Role = 'NWPen';        File = 'NWPen.cur';        HotX = 7;  HotY = 27 },
  @{ Role = 'No';           File = 'No.cur';           HotX = 16; HotY = 16 },
  @{ Role = 'SizeNS';       File = 'SizeNS.cur';       HotX = 16; HotY = 16 },
  @{ Role = 'SizeWE';       File = 'SizeWE.cur';       HotX = 16; HotY = 16 },
  @{ Role = 'SizeNWSE';     File = 'SizeNWSE.cur';     HotX = 16; HotY = 16 },
  @{ Role = 'SizeNESW';     File = 'SizeNESW.cur';     HotX = 16; HotY = 16 },
  @{ Role = 'SizeAll';      File = 'SizeAll.cur';      HotX = 16; HotY = 16 },
  @{ Role = 'UpArrow';      File = 'UpArrow.cur';      HotX = 16; HotY = 3  },
  @{ Role = 'Hand';         File = 'Hand.cur';         HotX = 16; HotY = 4  },
  @{ Role = 'Pin';          File = 'Pin.cur';          HotX = 16; HotY = 30 },
  @{ Role = 'Person';       File = 'Person.cur';       HotX = 2;  HotY = 2  }
)

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

$results = @()
foreach ($c in $cursors) {
  $path = Join-Path $OutDir $c.File
  $results += Write-CursorFile $path $c.Role $c.HotX $c.HotY
  Write-Host ("  {0,-12} {1,7:N0} bytes" -f $c.Role, $results[-1].Bytes)
}

# ------------------------------------------------------------ contact sheet --
if ($ContactSheet) {
  $cols = 6
  $cell = 104
  $pad = 18
  $rows = [Math]::Ceiling($results.Count / $cols)
  $W = $cols * $cell + $pad * 2
  $H = $rows * ($cell + 22) + $pad * 2 + 34
  $bmp = [Drawing.Bitmap]::new($W, $H)
  $g = [Drawing.Graphics]::FromImage($bmp)
  $g.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::AntiAlias
  $g.Clear([Drawing.ColorTranslator]::FromHtml('#FFE4F1'))
  $titleFont = [Drawing.Font]::new('Segoe UI', 18, [Drawing.FontStyle]::Bold, [Drawing.GraphicsUnit]::Pixel)
  $labelFont = [Drawing.Font]::new('Segoe UI', 10, [Drawing.FontStyle]::Regular, [Drawing.GraphicsUnit]::Pixel)
  $deepBrush = [Drawing.SolidBrush]::new($Deep)
  $g.DrawString('Pink Windows cursors', $titleFont, $deepBrush, [float]$pad, [float]10)

  Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class PinkCursorPreview {
    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    public static extern IntPtr LoadCursorFromFile(string path);
    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool DrawIconEx(IntPtr hdc, int x, int y, IntPtr h, int cx, int cy, uint step, IntPtr flicker, uint flags);
    [DllImport("user32.dll")]
    public static extern bool DestroyCursor(IntPtr h);
}
'@

  for ($i = 0; $i -lt $results.Count; $i++) {
    $col = $i % $cols
    $row = [Math]::Floor($i / $cols)
    $x = $pad + $col * $cell
    $y = $pad + 34 + $row * ($cell + 22)
    $h = [PinkCursorPreview]::LoadCursorFromFile($results[$i].File)
    if ($h -ne [IntPtr]::Zero) {
      $hdc = $g.GetHdc()
      [void][PinkCursorPreview]::DrawIconEx($hdc, $x, $y, $h, $cell - 20, $cell - 20, 0, [IntPtr]::Zero, 3)
      $g.ReleaseHdc($hdc)
      [void][PinkCursorPreview]::DestroyCursor($h)
    }
    $g.DrawString($results[$i].Role, $labelFont, $deepBrush, [float]$x, [float]($y + $cell - 18))
  }
  $g.Dispose()
  $bmp.Save($ContactSheet, [Drawing.Imaging.ImageFormat]::Png)
  $bmp.Dispose()
  $titleFont.Dispose(); $labelFont.Dispose(); $deepBrush.Dispose()
  Write-Host ("preview: {0}" -f $ContactSheet)
}

# ----------------------------------------------------------------- apply -----
if ($Apply) {
  $key = 'HKCU:\Control Panel\Cursors'
  New-Item -Path $key -Force | Out-Null
  foreach ($c in $cursors) {
    $path = Join-Path $OutDir $c.File
    New-ItemProperty -Path $key -Name $c.Role -Value $path -PropertyType String -Force | Out-Null
  }
  $k = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Control Panel\Cursors', $true)
  if (-not $k) { throw 'Could not open HKCU\Control Panel\Cursors for writing.' }
  $k.SetValue('', 'Pink Windows', [Microsoft.Win32.RegistryValueKind]::String)
  $k.SetValue('Scheme Source', 1, [Microsoft.Win32.RegistryValueKind]::DWord)
  $k.Close()

  Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class PinkWindowsCursors {
    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool SystemParametersInfo(uint uiAction, uint uiParam, IntPtr pvParam, uint fWinIni);
}
'@
  [void][PinkWindowsCursors]::SystemParametersInfo(0x0057, 0, [IntPtr]::Zero, 3)
  Write-Host ("Applied Pink Windows cursors from {0}" -f $OutDir)
}

Write-Host ("Generated {0} cursors in {1}" -f $results.Count, $OutDir)
