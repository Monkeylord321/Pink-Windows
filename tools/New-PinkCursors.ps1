#requires -Version 5.1
<#
.SYNOPSIS
  Recolors the stock Windows Aero cursors pink and optionally applies them.

.DESCRIPTION
  Takes the cursor files from the built-in "Windows Aero" scheme, keeps their
  exact shapes, hot spots and animation frames, and maps every pixel onto the
  Pink Windows palette. No cursor artwork is redrawn.

  The result is written as a complete cursor scheme in OutDir and, with -Apply,
  registered as the current user's active scheme.

.PARAMETER OutDir
  Directory that receives the recolored .cur / .ani files.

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

Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Text;

public static class PinkCursorRecolor
{
    private class Entry
    {
        public int W;
        public int H;
        public int HotX;
        public int HotY;
        public byte[] Blob;
    }

    private class Chunk
    {
        public string Id;
        public byte[] Data;
    }

    public static byte[] Recolor(byte[] src)
    {
        if (src == null || src.Length < 12)
            return src;

        if (src[0] == (byte)'R' && src[1] == (byte)'I' && src[2] == (byte)'F' && src[3] == (byte)'F' &&
            src[8] == (byte)'A' && src[9] == (byte)'C' && src[10] == (byte)'O' && src[11] == (byte)'N')
            return RecolorAni(src);

        return RecolorCur(src);
    }

    private static byte[] RecolorCur(byte[] src)
    {
        if (src.Length < 6)
            return src;

        int type = BitConverter.ToUInt16(src, 2);
        if (type != 1 && type != 2)
            return src;

        int count = BitConverter.ToUInt16(src, 4);
        if (count <= 0 || 6 + count * 16 > src.Length)
            return src;

        List<Entry> entries = new List<Entry>();
        for (int i = 0; i < count; i++)
        {
            int e = 6 + i * 16;
            int w = src[e];
            int h = src[e + 1];
            if (w == 0) w = 256;
            if (h == 0) h = 256;

            Entry entry = new Entry();
            entry.W = w;
            entry.H = h;
            entry.HotX = BitConverter.ToUInt16(src, e + 4);
            entry.HotY = BitConverter.ToUInt16(src, e + 6);

            int size = (int)BitConverter.ToUInt32(src, e + 8);
            int off = (int)BitConverter.ToUInt32(src, e + 12);

            if (size <= 0 || off <= 0 || off + size > src.Length)
            {
                entry.Blob = new byte[0];
            }
            else
            {
                byte[] image = new byte[size];
                Array.Copy(src, off, image, 0, size);
                byte[] recolored = RecolorImage(image);
                entry.Blob = recolored != null ? recolored : image;
            }
            entries.Add(entry);
        }

        MemoryStream ms = new MemoryStream();
        BinaryWriter bw = new BinaryWriter(ms);
        bw.Write((ushort)0);
        bw.Write((ushort)2);
        bw.Write((ushort)entries.Count);

        int offset = 6 + entries.Count * 16;
        foreach (Entry entry in entries)
        {
            bw.Write((byte)(entry.W == 256 ? 0 : entry.W));
            bw.Write((byte)(entry.H == 256 ? 0 : entry.H));
            bw.Write((byte)0);
            bw.Write((byte)0);
            bw.Write((ushort)entry.HotX);
            bw.Write((ushort)entry.HotY);
            bw.Write((uint)entry.Blob.Length);
            bw.Write((uint)offset);
            offset += entry.Blob.Length;
        }
        foreach (Entry entry in entries)
            bw.Write(entry.Blob);

        bw.Flush();
        return ms.ToArray();
    }

    private static byte[] RecolorImage(byte[] b)
    {
        if (b.Length < 40)
            return null;

        int biSize = BitConverter.ToInt32(b, 0);
        if (biSize < 40 || biSize > b.Length)
            return null;

        int w = BitConverter.ToInt32(b, 4);
        int hRaw = BitConverter.ToInt32(b, 8);
        int h = Math.Abs(hRaw) / 2;
        int bpp = BitConverter.ToUInt16(b, 14);
        int compression = BitConverter.ToInt32(b, 16);

        if (compression != 0 || w <= 0 || w > 1024 || h <= 0 || h > 1024)
            return null;
        if (bpp != 1 && bpp != 4 && bpp != 8 && bpp != 16 && bpp != 24 && bpp != 32)
            return null;

        bool topDown = hRaw < 0;
        int paletteCount = bpp <= 8 ? (1 << bpp) : 0;
        int paletteOff = biSize;
        int xorOff = paletteOff + paletteCount * 4;
        int xorStride = ((w * bpp + 31) / 32) * 4;
        int xorSize = xorStride * h;
        int andOff = xorOff + xorSize;
        int andStride = ((w + 31) / 32) * 4;

        if (b.Length < andOff + andStride * h)
            return null;

        bool hasAlpha = false;
        if (bpp == 32)
        {
            for (int y = 0; y < h && !hasAlpha; y++)
            {
                int row = xorOff + y * xorStride;
                for (int x = 0; x < w; x++)
                {
                    if (b[row + x * 4 + 3] != 0)
                    {
                        hasAlpha = true;
                        break;
                    }
                }
            }
        }

        int[] red = new int[w * h];
        int[] green = new int[w * h];
        int[] blue = new int[w * h];
        int[] alpha = new int[w * h];

        for (int y = 0; y < h; y++)
        {
            int srcRow = topDown ? y : (h - 1 - y);
            int rowBase = xorOff + srcRow * xorStride;
            int maskBase = andOff + srcRow * andStride;

            for (int x = 0; x < w; x++)
            {
                int pixel = y * w + x;
                int r = 0;
                int g = 0;
                int bl = 0;
                int a = 255;
                bool direct = false;

                if (bpp == 32)
                {
                    int p = rowBase + x * 4;
                    bl = b[p];
                    g = b[p + 1];
                    r = b[p + 2];
                    a = hasAlpha ? b[p + 3] : 255;
                }
                else if (bpp == 24)
                {
                    int p = rowBase + x * 3;
                    bl = b[p];
                    g = b[p + 1];
                    r = b[p + 2];
                }
                else if (bpp == 16)
                {
                    int p = rowBase + x * 2;
                    int v = b[p] | (b[p + 1] << 8);
                    r = ((v >> 10) & 31) * 255 / 31;
                    g = ((v >> 5) & 31) * 255 / 31;
                    bl = (v & 31) * 255 / 31;
                }
                else
                {
                    int bit = x * bpp;
                    int index = (b[rowBase + (bit >> 3)] >> (8 - bpp - (bit & 7))) & ((1 << bpp) - 1);
                    int p = paletteOff + index * 4;
                    bl = b[p];
                    g = b[p + 1];
                    r = b[p + 2];

                    // Windows' 1-bit beam/cross use a black stroke with a white
                    // halo. Map the stroke to hot pink and the halo to soft pink
                    // so the result reads as pink on light and dark backgrounds.
                    if (bpp == 1)
                    {
                        direct = true;
                        if (index == 0)
                        {
                            r = 0xFF; g = 0x4F; bl = 0xA3;
                        }
                        else
                        {
                            r = 0xFF; g = 0x9B; bl = 0xC7;
                        }
                    }
                }

                bool masked = ((b[maskBase + (x >> 3)] >> (7 - (x & 7))) & 1) != 0;
                if (masked)
                    a = 0;

                if (a > 0)
                {
                    if (direct)
                    {
                        red[pixel] = r;
                        green[pixel] = g;
                        blue[pixel] = bl;
                        alpha[pixel] = a;
                    }
                    else
                    {
                        int nr;
                        int ng;
                        int nb;
                        MapColor(r, g, bl, out nr, out ng, out nb);
                        red[pixel] = nr;
                        green[pixel] = ng;
                        blue[pixel] = nb;
                        alpha[pixel] = a;
                    }
                }
                else
                {
                    red[pixel] = 0;
                    green[pixel] = 0;
                    blue[pixel] = 0;
                    alpha[pixel] = 0;
                }
            }
        }

        MemoryStream ms = new MemoryStream();
        BinaryWriter bw = new BinaryWriter(ms);
        bw.Write(40);
        bw.Write(w);
        bw.Write(h * 2);
        bw.Write((ushort)1);
        bw.Write((ushort)32);
        bw.Write(0);
        bw.Write(w * h * 4);
        bw.Write(0);
        bw.Write(0);
        bw.Write(0);
        bw.Write(0);

        for (int y = h - 1; y >= 0; y--)
        {
            for (int x = 0; x < w; x++)
            {
                int pixel = y * w + x;
                bw.Write((byte)blue[pixel]);
                bw.Write((byte)green[pixel]);
                bw.Write((byte)red[pixel]);
                bw.Write((byte)alpha[pixel]);
            }
        }

        byte[] mask = new byte[andStride * h];
        for (int y = 0; y < h; y++)
        {
            for (int x = 0; x < w; x++)
            {
                if (alpha[y * w + x] == 0)
                    mask[y * andStride + (x >> 3)] |= (byte)(0x80 >> (x & 7));
            }
        }
        bw.Write(mask);
        bw.Flush();
        return ms.ToArray();
    }

    private static void MapColor(int r, int g, int b, out int nr, out int ng, out int nb)
    {
        int max = r;
        if (g > max) max = g;
        if (b > max) max = b;
        double v = max / 255.0;

        if (v <= 0.18)
            Blend(0x2E, 0x07, 0x1A, 0x6B, 0x1A, 0x46, v / 0.18, out nr, out ng, out nb);
        else if (v <= 0.45)
            Blend(0x6B, 0x1A, 0x46, 0xC2, 0x18, 0x5B, (v - 0.18) / 0.27, out nr, out ng, out nb);
        else if (v <= 0.70)
            Blend(0xC2, 0x18, 0x5B, 0xFF, 0x4F, 0xA3, (v - 0.45) / 0.25, out nr, out ng, out nb);
        else
            Blend(0xFF, 0x4F, 0xA3, 0xFF, 0x9B, 0xC7, (v - 0.70) / 0.30, out nr, out ng, out nb);
    }

    private static void Blend(int r1, int g1, int b1, int r2, int g2, int b2, double t,
        out int r, out int g, out int b)
    {
        if (t < 0) t = 0;
        if (t > 1) t = 1;
        r = (int)Math.Round(r1 + (r2 - r1) * t);
        g = (int)Math.Round(g1 + (g2 - g1) * t);
        b = (int)Math.Round(b1 + (b2 - b1) * t);
    }

    private static byte[] RecolorAni(byte[] src)
    {
        List<Chunk> chunks = new List<Chunk>();
        int pos = 12;

        while (pos + 8 <= src.Length)
        {
            string id = Encoding.ASCII.GetString(src, pos, 4);
            int len = BitConverter.ToInt32(src, pos + 4);
            if (len < 0 || pos + 8 + len > src.Length)
                break;

            byte[] data = new byte[len];
            Array.Copy(src, pos + 8, data, 0, len);

            if (id == "LIST" && len >= 4 && Encoding.ASCII.GetString(data, 0, 4) == "fram")
            {
                MemoryStream inner = new MemoryStream();
                BinaryWriter iw = new BinaryWriter(inner);
                iw.Write(Encoding.ASCII.GetBytes("fram"));

                int sp = 4;
                while (sp + 8 <= len)
                {
                    string sid = Encoding.ASCII.GetString(data, sp, 4);
                    int slen = BitConverter.ToInt32(data, sp + 4);
                    if (slen < 0 || sp + 8 + slen > len)
                        break;

                    byte[] payload = new byte[slen];
                    Array.Copy(data, sp + 8, payload, 0, slen);
                    if (sid == "icon")
                        payload = RecolorCur(payload);

                    WriteChunk(iw, sid, payload);
                    sp += 8 + slen;
                    if ((slen & 1) != 0)
                        sp++;
                }
                iw.Flush();
                chunks.Add(new Chunk { Id = "LIST", Data = inner.ToArray() });
            }
            else if (id == "icon")
            {
                chunks.Add(new Chunk { Id = id, Data = RecolorCur(data) });
            }
            else
            {
                chunks.Add(new Chunk { Id = id, Data = data });
            }

            pos += 8 + len;
            if ((len & 1) != 0)
                pos++;
        }

        MemoryStream body = new MemoryStream();
        BinaryWriter bw = new BinaryWriter(body);
        bw.Write(Encoding.ASCII.GetBytes("ACON"));
        foreach (Chunk chunk in chunks)
            WriteChunk(bw, chunk.Id, chunk.Data);
        bw.Flush();
        byte[] bodyBytes = body.ToArray();

        MemoryStream result = new MemoryStream();
        BinaryWriter rw = new BinaryWriter(result);
        rw.Write(Encoding.ASCII.GetBytes("RIFF"));
        rw.Write((uint)bodyBytes.Length);
        rw.Write(bodyBytes);
        rw.Flush();
        return result.ToArray();
    }

    private static void WriteChunk(BinaryWriter writer, string id, byte[] data)
    {
        writer.Write(Encoding.ASCII.GetBytes(id));
        writer.Write((uint)data.Length);
        writer.Write(data);
        if ((data.Length & 1) != 0)
            writer.Write((byte)0);
    }
}
'@

# --------------------------------------------------------------- defaults ----
$roles = [ordered]@{
  Arrow       = 'aero_arrow.cur'
  Help        = 'aero_helpsel.cur'
  AppStarting = 'aero_working.ani'
  Wait        = 'aero_busy.ani'
  Crosshair   = 'cross_r.cur'
  IBeam       = 'beam_r.cur'
  NWPen       = 'aero_pen.cur'
  No          = 'aero_unavail.cur'
  SizeNS      = 'aero_ns.cur'
  SizeWE      = 'aero_ew.cur'
  SizeNWSE    = 'aero_nwse.cur'
  SizeNESW    = 'aero_nesw.cur'
  SizeAll     = 'aero_move.cur'
  UpArrow     = 'aero_up.cur'
  Hand        = 'aero_link.cur'
  Pin         = 'aero_pin.cur'
  Person      = 'aero_person.cur'
}

# Prefer the paths from the stock "Windows Aero" scheme so the output matches
# whatever this Windows build ships. Crosshair/IBeam are blank in that scheme,
# so they fall back to the regular system beam/cross files.
$schemeKey = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Control Panel\Cursors\Schemes'
$schemePaths = @{}
$scheme = (Get-ItemProperty -Path $schemeKey -Name 'Windows Aero' -ErrorAction SilentlyContinue).'Windows Aero'
if ($scheme) {
  $parts = $scheme -split ','
  $index = 0
  foreach ($role in $roles.Keys) {
    if ($index -lt $parts.Count -and $parts[$index]) { $schemePaths[$role] = $parts[$index] }
    $index++
  }
}

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

# Remove files from earlier runs so a .cur cannot shadow a new .ani.
foreach ($role in $roles.Keys) {
  foreach ($ext in @('.cur', '.ani')) {
    $stale = Join-Path $OutDir ($role + $ext)
    if (Test-Path -LiteralPath $stale) { Remove-Item -LiteralPath $stale -Force }
  }
}

$results = @()
foreach ($role in $roles.Keys) {
  $fallback = $roles[$role]
  $source = if ($schemePaths.ContainsKey($role)) { $schemePaths[$role] } else { Join-Path $env:WINDIR ('Cursors\' + $fallback) }
  if (-not (Test-Path -LiteralPath $source)) {
    $source = Join-Path $env:WINDIR ('Cursors\' + $fallback)
  }
  if (-not (Test-Path -LiteralPath $source)) {
    throw ('Missing stock cursor for ' + $role + ': ' + $source)
  }

  $ext = [IO.Path]::GetExtension($source).ToLowerInvariant()
  $dest = Join-Path $OutDir ($role + $ext)
  $bytes = [IO.File]::ReadAllBytes($source)
  $pink = [PinkCursorRecolor]::Recolor($bytes)
  [IO.File]::WriteAllBytes($dest, $pink)

  $results += [pscustomobject]@{
    Role   = $role
    File   = $dest
    Source = $source
    Bytes  = $pink.Length
  }
  Write-Host ('  {0,-12} {1,8:N0} bytes  <- {2}' -f $role, $pink.Length, (Split-Path $source -Leaf))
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
  $deepBrush = [Drawing.SolidBrush]::new([Drawing.ColorTranslator]::FromHtml('#C2185B'))
  $g.DrawString('Pink Windows cursors (recolored Windows Aero)', $titleFont, $deepBrush, [float]$pad, [float]10)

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
  Write-Host ('preview: {0}' -f $ContactSheet)
}

# ----------------------------------------------------------------- apply -----
if ($Apply) {
  $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Control Panel\Cursors', $true)
  if (-not $key) { throw 'Could not open HKCU\Control Panel\Cursors for writing.' }
  foreach ($result in $results) {
    $key.SetValue($result.Role, $result.File, [Microsoft.Win32.RegistryValueKind]::String)
  }
  $key.SetValue('', 'Pink Windows', [Microsoft.Win32.RegistryValueKind]::String)
  $key.SetValue('Scheme Source', 1, [Microsoft.Win32.RegistryValueKind]::DWord)
  $key.Close()

  Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class PinkWindowsCursors {
    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool SystemParametersInfo(uint uiAction, uint uiParam, IntPtr pvParam, uint fWinIni);
}
'@
  [void][PinkWindowsCursors]::SystemParametersInfo(0x0057, 0, [IntPtr]::Zero, 3)
  Write-Host ('Applied Pink Windows cursors from {0}' -f $OutDir)
}

Write-Host ('Generated {0} recolored cursors in {1}' -f $results.Count, $OutDir)
