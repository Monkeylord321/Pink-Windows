#requires -Version 5.1
<#
.SYNOPSIS
  Generates the Pink Windows bubblegum wallpaper.
#>
[CmdletBinding()]
param(
  [string]$OutPath = (Join-Path $env:ProgramData 'PinkWindows\bubblegum-pink.jpg')
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$dir = Split-Path -Parent $OutPath
if ($dir -and -not (Test-Path -LiteralPath $dir)) {
  New-Item -ItemType Directory -Force -Path $dir | Out-Null
}

$W = 3840
$H = 2160
$bmp = New-Object System.Drawing.Bitmap($W, $H)
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
$g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic

$rect = New-Object System.Drawing.Rectangle(0, 0, $W, $H)
$c1 = [System.Drawing.Color]::FromArgb(255, 255, 242, 249)
$c2 = [System.Drawing.Color]::FromArgb(255, 255, 199, 224)
$c3 = [System.Drawing.Color]::FromArgb(255, 255, 128, 184)
$brush = New-Object System.Drawing.Drawing2D.LinearGradientBrush($rect, $c1, $c3, 90.0)
$blend = New-Object System.Drawing.Drawing2D.ColorBlend(3)
$blend.Colors = @($c1, $c2, $c3)
$blend.Positions = @(0.0, 0.55, 1.0)
$brush.InterpolationColors = $blend
$g.FillRectangle($brush, $rect)

$blobs = @(
  @{x=0.14; y=0.22; r=0.30; c=255,255,255,255; a=70},
  @{x=0.82; y=0.16; r=0.26; c=255,214,236; a=110},
  @{x=0.70; y=0.78; r=0.34; c=255,120,180; a=70},
  @{x=0.28; y=0.86; r=0.28; c=232,170,255; a=80},
  @{x=0.50; y=0.48; r=0.22; c=255,255,255; a=55},
  @{x=0.92; y=0.62; r=0.18; c=255,160,205; a=90},
  @{x=0.06; y=0.62; r=0.16; c=255,190,220; a=90}
)
foreach ($b in $blobs) {
  $cx = $b.x * $W; $cy = $b.y * $H; $rad = $b.r * $W
  $col = [System.Drawing.Color]::FromArgb($b.a, $b.c[0], $b.c[1], $b.c[2])
  $path = New-Object System.Drawing.Drawing2D.GraphicsPath
  $path.AddEllipse($cx - $rad, $cy - $rad, $rad * 2, $rad * 2)
  $pgb = New-Object System.Drawing.Drawing2D.PathGradientBrush($path)
  $pgb.CenterColor = $col
  $pgb.SurroundColors = @([System.Drawing.Color]::FromArgb(0, $b.c[0], $b.c[1], $b.c[2]))
  $g.FillPath($pgb, $path)
  $pgb.Dispose(); $path.Dispose()
}

$rnd = New-Object System.Random(7)
$sparkPen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(160, 255, 255, 255), 6)
$sparkPen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
$sparkPen.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
for ($i = 0; $i -lt 26; $i++) {
  $x = $rnd.Next(80, $W - 80); $y = $rnd.Next(80, $H - 80)
  $s = $rnd.Next(10, 34)
  $g.DrawLine($sparkPen, $x - $s, $y, $x + $s, $y)
  $g.DrawLine($sparkPen, $x, $y - $s, $x, $y + $s)
}
$sparkPen.Dispose()

$topRect = New-Object System.Drawing.Rectangle(0, 0, $W, [int]($H * 0.35))
$topBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush($topRect, [System.Drawing.Color]::FromArgb(70,255,255,255), [System.Drawing.Color]::FromArgb(0,255,255,255), 90.0)
$g.FillRectangle($topBrush, $topRect)
$topBrush.Dispose()
$g.Dispose()

$codec = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' }
$encParams = New-Object System.Drawing.Imaging.EncoderParameters(1)
$encParams.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter([System.Drawing.Imaging.Encoder]::Quality, [long]95)
$bmp.Save($OutPath, $codec, $encParams)
$bmp.Dispose()
$brush.Dispose()
$encParams.Dispose()

Write-Output $OutPath
