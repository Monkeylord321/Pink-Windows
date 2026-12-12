#requires -Version 5.1
<#
.SYNOPSIS
  Pink Windows - one-shot installer for a bubblegum-pink Windows 11 desktop.

.DESCRIPTION
  Installs Windhawk (offline package with the compiler), compiles and registers
  four Windhawk styler mods, applies the pink accent / theme / wallpaper,
  recolors the stock Windows cursors pink, recolors the Command Prompt
  (Windows Terminal + conhost fallback), and sets the matching OpenCode theme.

  The script self-elevates: run it normally and accept the single UAC prompt.

.PARAMETER WindhawkInstaller
  Optional path to a pre-downloaded windhawk_setup_offline.exe. If omitted, the
  pinned offline installer is downloaded from GitHub and checksum-verified.

.PARAMETER NoShellRestart
  Skip restarting Explorer / shell processes at the end.

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\Install-PinkWindows.ps1
#>
[CmdletBinding()]
param(
  [string]$WindhawkInstaller = '',
  [switch]$NoShellRestart
)

$ErrorActionPreference = 'Stop'

# --------------------------------------------------------------- constants ---
$HotPink          = '#FF4FA3'
$Colorization     = [uint32]3305066403   # 0xC4FF4FA3
$WindhawkVersion  = 'v1.7.3'
$WindhawkUrl      = "https://github.com/ramensoftware/windhawk/releases/download/$WindhawkVersion/windhawk_setup_offline.exe"
$WindhawkSha256   = '4d93016570f982326eebdfc9068e924ff21f6448534ea32672bb4c1d52a8193b'
$CmdProfileGuid   = '{0caa0dad-35be-5f56-a8ff-afceeeaa6101}'

$RepoRoot  = $PSScriptRoot
$Root      = Join-Path $env:ProgramData 'PinkWindows'
$BackupDir = Join-Path $Root 'backup'
$LogPath   = Join-Path $Root 'install.log'
$ModsDir   = Join-Path $RepoRoot 'mods'
$ToolsDir  = Join-Path $RepoRoot 'tools'
$ConfigDir = Join-Path $RepoRoot 'config'
$AssetsDir = Join-Path $RepoRoot 'assets'

$WindhawkDir = Join-Path $env:ProgramFiles 'Windhawk'
$WhData      = Join-Path $env:ProgramData 'Windhawk'
$Mods64      = Join-Path $WhData 'Engine\Mods\64'
$ModsSource  = Join-Path $WhData 'ModsSource'

New-Item -ItemType Directory -Force -Path $Root, $BackupDir | Out-Null
Remove-Item $LogPath -ErrorAction SilentlyContinue

# ----------------------------------------------------------------- logging ---
function Log([string]$Message) {
  $line = ('[{0}] {1}' -f (Get-Date -Format 'HH:mm:ss'), $Message)
  Add-Content -Path $LogPath -Value $line
  Write-Host $line
}

function Step([string]$Message) {
  Log ''
  Log ('=== ' + $Message)
}

function Warn([string]$Message) {
  $line = ('[{0}] WARN {1}' -f (Get-Date -Format 'HH:mm:ss'), $Message)
  Add-Content -Path $LogPath -Value $line
  Write-Host $line -ForegroundColor Yellow
}

trap {
  $msg = 'ERROR: ' + $_.Exception.Message
  Add-Content -Path $LogPath -Value $msg
  Write-Host $msg -ForegroundColor Red
  Write-Host $_.ScriptStackTrace
  exit 1
}

# --------------------------------------------------------------- elevation ---
$identity  = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
$isAdmin   = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

if (-not $isAdmin) {
  Write-Host 'Pink Windows needs administrator rights. Asking for elevation...' -ForegroundColor Magenta
  $argLine = '-NoProfile -NoExit -ExecutionPolicy Bypass -File "' + $PSCommandPath + '"'
  if ($WindhawkInstaller) { $argLine += ' -WindhawkInstaller "' + $WindhawkInstaller + '"' }
  if ($NoShellRestart)    { $argLine += ' -NoShellRestart' }
  try {
    Start-Process -FilePath 'powershell.exe' -ArgumentList $argLine -Verb RunAs -Wait | Out-Null
  } catch {
    Write-Host 'Elevation was cancelled. Nothing was changed.' -ForegroundColor Red
  }
  exit
}

# --------------------------------------------------------------- utilities ---
function Set-Value([string]$Path, [string]$Name, $Value, [string]$Type = 'String') {
  if (-not (Test-Path -LiteralPath $Path)) { New-Item -Path $Path -Force | Out-Null }
  New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType $Type -Force | Out-Null
}

function ConvertTo-Abgr([string]$Hex) {
  $h = $Hex.TrimStart('#')
  $r = [uint32][Convert]::ToInt32($h.Substring(0, 2), 16)
  $g = [uint32][Convert]::ToInt32($h.Substring(2, 2), 16)
  $b = [uint32][Convert]::ToInt32($h.Substring(4, 2), 16)
  return [uint32](0xFF000000 -bor ($b -shl 16) -bor ($g -shl 8) -bor $r)
}

function ConvertTo-Bgr([string]$Hex) {
  $h = $Hex.TrimStart('#')
  $r = [uint32][Convert]::ToInt32($h.Substring(0, 2), 16)
  $g = [uint32][Convert]::ToInt32($h.Substring(2, 2), 16)
  $b = [uint32][Convert]::ToInt32($h.Substring(4, 2), 16)
  return [uint32](($b -shl 16) -bor ($g -shl 8) -bor $r)
}

function Mix([string]$Hex, [string]$With, [double]$T) {
  $h = $Hex.TrimStart('#'); $w = $With.TrimStart('#')
  $out = ''
  for ($i = 0; $i -lt 6; $i += 2) {
    $a = [Convert]::ToInt32($h.Substring($i, 2), 16)
    $b = [Convert]::ToInt32($w.Substring($i, 2), 16)
    $v = [int][Math]::Round($a + ($b - $a) * $T)
    $out += $v.ToString('X2')
  }
  return '#' + $out
}

function Backup-Registry([string]$RegPath, [string]$FileName) {
  $out = Join-Path $BackupDir $FileName
  if (Test-Path -LiteralPath $out) {
    Log ('  backup already exists: ' + $FileName)
    return
  }

  # Use redirected files rather than PowerShell's native stderr stream.
  # In Windows PowerShell 5.1, redirecting a native command's stderr with
  # 2>&1 can create a NativeCommandError record and terminate this script
  # when the global $ErrorActionPreference is set to Stop.
  $stdout = Join-Path $BackupDir ($FileName + '.stdout.tmp')
  $stderr = Join-Path $BackupDir ($FileName + '.stderr.tmp')

  try {
    $arguments = 'export "{0}" "{1}" /y' -f $RegPath, $out
    $process = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\reg.exe') `
      -ArgumentList $arguments -Wait -PassThru -NoNewWindow `
      -RedirectStandardOutput $stdout -RedirectStandardError $stderr

    if ($process.ExitCode -eq 0 -and (Test-Path -LiteralPath $out)) {
      Log ('  saved ' + $FileName)
    } else {
      $detail = ''
      if (Test-Path -LiteralPath $stderr) {
        $detail = (Get-Content -LiteralPath $stderr -Raw -ErrorAction SilentlyContinue).Trim()
      }
      if ($detail) {
        Warn ('  skipped unavailable registry key ' + $RegPath + ': ' + $detail)
      } else {
        Warn ('  skipped unavailable registry key ' + $RegPath + ' (reg.exe exit code ' + $process.ExitCode + ')')
      }
      if (Test-Path -LiteralPath $out) {
        Remove-Item -LiteralPath $out -Force -ErrorAction SilentlyContinue
      }
    }
  } catch {
    Warn ('  registry backup failed for ' + $RegPath + ': ' + $_.Exception.Message)
  } finally {
    Remove-Item -LiteralPath $stdout, $stderr -Force -ErrorAction SilentlyContinue
  }
}

function Backup-File([string]$Path, [string]$Suffix = '.pink.bak') {
  if (-not (Test-Path -LiteralPath $Path)) { return }
  $bak = $Path + $Suffix
  if (-not (Test-Path -LiteralPath $bak)) {
    Copy-Item -LiteralPath $Path -Destination $bak -Force
    Log ('  backed up ' + (Split-Path $Path -Leaf))
  }
}

function Save-Json([string]$Path, $Object) {
  $json = $Object | ConvertTo-Json -Depth 64
  [IO.File]::WriteAllText($Path, $json, (New-Object Text.UTF8Encoding($false)))
}

# Windows Terminal's settings.json is JSON with comments and trailing commas on
# a fresh profile. ConvertFrom-Json (PS 5.1) rejects both, so strip them first.
function ConvertFrom-Jsonc([string]$Text) {
  $sb = New-Object System.Text.StringBuilder
  $inString = $false
  $escaped = $false
  $i = 0
  while ($i -lt $Text.Length) {
    $c = $Text[$i]
    if ($inString) {
      [void]$sb.Append($c)
      if ($escaped) { $escaped = $false }
      elseif ($c -eq '\') { $escaped = $true }
      elseif ($c -eq '"') { $inString = $false }
      $i++
      continue
    }
    if ($c -eq '"') { $inString = $true; [void]$sb.Append($c); $i++; continue }
    if ($c -eq '/' -and ($i + 1) -lt $Text.Length) {
      $n = $Text[$i + 1]
      if ($n -eq '/') {
        $i += 2
        while ($i -lt $Text.Length -and $Text[$i] -ne "`n" -and $Text[$i] -ne "`r") { $i++ }
        continue
      }
      if ($n -eq '*') {
        $i += 2
        while (($i + 1) -lt $Text.Length -and -not ($Text[$i] -eq '*' -and $Text[$i + 1] -eq '/')) { $i++ }
        $i += 2
        continue
      }
    }
    [void]$sb.Append($c)
    $i++
  }
  $clean = [regex]::Replace($sb.ToString(), ',(\s*[}\]])', '$1')
  return ($clean | ConvertFrom-Json)
}

function Test-WindhawkCompiler {
  return (Test-Path -LiteralPath (Join-Path $WindhawkDir 'Compiler\bin\clang++.exe'))
}

function Get-EngineLib {
  $libs = @(Get-ChildItem -LiteralPath (Join-Path $WindhawkDir 'Engine') -Recurse -Filter 'windhawk.lib' -ErrorAction SilentlyContinue |
    Where-Object { $_.FullName -match '\\64\\windhawk\.lib$' })
  if ($libs.Count -eq 0) { return $null }
  return ($libs | Sort-Object {
      $dir = Split-Path $_.DirectoryName -Parent
      try { [version](Split-Path $dir -Leaf) } catch { [version]'0.0.0' }
    } | Select-Object -Last 1 -ExpandProperty FullName)
}

# ------------------------------------------------------------------- start ---
Log 'Pink Windows installer'
Log ('PowerShell ' + $PSVersionTable.PSVersion + ' on ' + [Environment]::OSVersion.VersionString)

if (-not (Test-Path -LiteralPath (Join-Path $ConfigDir 'mod-settings.json'))) {
  throw "config\mod-settings.json not found next to the installer. Extract the whole archive."
}
$manifest = Get-Content -LiteralPath (Join-Path $ConfigDir 'mod-settings.json') -Raw | ConvertFrom-Json
$modIds = @($manifest.PSObject.Properties.Name)

# ------------------------------------------------------- 1. backup settings ---
Step '1/10  Backing up current settings (first run only)'
Backup-Registry 'HKCU\Software\Microsoft\Windows\DWM' 'dwm.reg'
Backup-Registry 'HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Accent' 'accent.reg'
Backup-Registry 'HKCU\Control Panel\Desktop' 'desktop.reg'
Backup-Registry 'HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'personalize.reg'
Backup-Registry 'HKCU\Control Panel\Cursors' 'cursors.reg'
Backup-Registry 'HKCU\Console\%SystemRoot%_system32_cmd.exe' 'conhost-cmd.reg'
Backup-Registry 'HKLM\SOFTWARE\Windhawk\Engine\Mods' 'windhawk-mods.reg'

# ------------------------------------------------------- 2. install Windhawk ---
Step '2/10  Installing Windhawk (engine + compiler)'

if (Test-WindhawkCompiler) {
  Log '  Windhawk compiler already present - skipping installer'
} else {
  $installer = $WindhawkInstaller
  if (-not $installer) {
    $installer = Join-Path $Root 'windhawk_setup_offline.exe'
  }

  if (-not (Test-Path -LiteralPath $installer)) {
    Log '  downloading Windhawk offline installer (about 142 MB)...'
    $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
    if ($curl) {
      & curl.exe -L --fail --retry 3 -o $installer $WindhawkUrl
      if ($LASTEXITCODE -ne 0) { throw 'Download failed (curl).' }
    } else {
      [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
      Invoke-WebRequest -Uri $WindhawkUrl -OutFile $installer -UseBasicParsing
    }
  }

  Log '  verifying SHA-256...'
  $hash = (Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash.ToLower()
  if ($hash -ne $WindhawkSha256) {
    throw "Windhawk installer checksum mismatch. Expected $WindhawkSha256, got $hash. Delete $installer and retry."
  }
  Log '  checksum OK'

  Log '  running silent install...'
  $proc = Start-Process -FilePath $installer -ArgumentList '/S' -Wait -PassThru
  Log ('  installer exit code: ' + $proc.ExitCode)

  $deadline = (Get-Date).AddMinutes(5)
  while (-not (Test-WindhawkCompiler) -and (Get-Date) -lt $deadline) {
    Start-Sleep -Seconds 3
  }
  if (-not (Test-WindhawkCompiler)) {
    throw "Windhawk compiler did not appear under $WindhawkDir\Compiler. Run the offline installer manually, then retry."
  }
  Log '  Windhawk compiler installed'
}

$engineLib = Get-EngineLib
if (-not $engineLib) { throw "windhawk.lib not found under $WindhawkDir\Engine" }
Log ('  engine library: ' + $engineLib)

# ------------------------------------------------------- 3. compile stylers ---
Step '3/10  Compiling styler mods'
New-Item -ItemType Directory -Force -Path $Mods64, $ModsSource | Out-Null

foreach ($id in $modIds) {
  $source = Join-Path $ModsDir ($id + '.wh.cpp')
  if (-not (Test-Path -LiteralPath $source)) { throw "Missing mod source: $source" }
  $version = [string]$manifest.$id.version
  $out = Join-Path $Mods64 ($id + '_pink.dll')
  Log ('  compiling ' + $id + ' ...')
  & (Join-Path $ToolsDir 'Compile-Mod.ps1') -Source $source -Id $id -Version $version -Out $out
  Copy-Item -LiteralPath $source -Destination (Join-Path $ModsSource ($id + '.wh.cpp')) -Force
  Log ('  compiled ' + (Split-Path $out -Leaf))
}

# --------------------------------------------------------- 4. register mods ---
Step '4/10  Registering styler mods and pink settings'

foreach ($id in $modIds) {
  $mod = $manifest.$id
  $dllName = $id + '_pink.dll'
  $key = 'HKLM:\SOFTWARE\Windhawk\Engine\Mods\' + $id
  if (-not (Test-Path -LiteralPath $key)) { New-Item -Path $key -Force | Out-Null }

  Set-Value $key 'LibraryFileName' $dllName 'String'
  Set-Value $key 'Include'         ([string]$mod.include) 'String'
  Set-Value $key 'Exclude'         ([string]$mod.exclude) 'String'
  Set-Value $key 'Architecture'    ([string]$mod.architecture) 'String'
  Set-Value $key 'Version'         ([string]$mod.version) 'String'
  Set-Value $key 'Disabled'        0 'DWord'
  Set-Value $key 'SettingsChangeTime' ([int][DateTimeOffset]::UtcNow.ToUnixTimeSeconds()) 'DWord'

  $settingsKey = Join-Path $key 'Settings'
  if (-not (Test-Path -LiteralPath $settingsKey)) { New-Item -Path $settingsKey -Force | Out-Null }

  $item = Get-Item -LiteralPath $settingsKey
  foreach ($name in @($item.GetValueNames())) {
    Remove-ItemProperty -Path $settingsKey -Name $name -ErrorAction SilentlyContinue
  }

  $count = 0
  foreach ($prop in $mod.settings.PSObject.Properties) {
    $name  = $prop.Name
    $value = [string]$prop.Value.value
    $type  = [string]$prop.Value.type
    switch ($type) {
      'Binary' { $bytes = [Convert]::FromBase64String($value); Set-Value $settingsKey $name $bytes 'Binary' }
      'DWord'  { Set-Value $settingsKey $name ([int]$value) 'DWord' }
      'QWord'  { Set-Value $settingsKey $name ([long]$value) 'QWord' }
      default  { Set-Value $settingsKey $name $value 'String' }
    }
    $count++
  }
  Log ('  ' + $id + ': ' + $count + ' settings')
}

# --------------------------------------------------------- 5. wallpaper/theme ---
Step '5/10  Applying wallpaper, theme file and pink accent'

$wallpaper = Join-Path $Root 'bubblegum-pink.jpg'
if (-not (Test-Path -LiteralPath $wallpaper)) {
  Log '  generating wallpaper...'
  & (Join-Path $ToolsDir 'New-Wallpaper.ps1') -OutPath $wallpaper | Out-Null
} else {
  Log '  wallpaper already present'
}

$themePath = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Themes\Pink Windows.theme'
$themeDir = Split-Path -Parent $themePath
New-Item -ItemType Directory -Force -Path $themeDir | Out-Null

$themeText = @'
; Pink Windows theme
[Theme]
DisplayName=Pink Windows
SetLogonBackground=0

[Control Panel\Desktop]
Wallpaper=__WALLPAPER__
TileWallpaper=0
WallpaperStyle=10
PicturePosition=4

[VisualStyles]
AutoColorization=0
ColorizationColor=0XC4FF4FA3
SystemMode=Light
AppMode=Light
VisualStyleVersion=10

[boot]
SCRNSAVE.EXE=

[MasterThemeSelector]
MTSM=RJSPBS

[Sounds]
SchemeName=@mmres.dll,-800
'@
$themeText = $themeText.Replace('__WALLPAPER__', $wallpaper)
[IO.File]::WriteAllText($themePath, $themeText, (New-Object Text.ASCIIEncoding))
Log ('  theme file: ' + $themePath)

Set-Value 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes' 'CurrentTheme' $themePath 'String'

$desk = 'HKCU:\Control Panel\Desktop'
Set-Value $desk 'WallPaper'      $wallpaper 'String'
Set-Value $desk 'WallpaperStyle' '10' 'String'
Set-Value $desk 'TileWallpaper'  '0' 'String'

Add-Type -TypeDefinition @'
using System.Runtime.InteropServices;
public static class PinkWindowsWallpaper {
    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    public static extern int SystemParametersInfo(int uAction, int uParam, string lpvParam, int fuWinIni);
}
'@
$null = [PinkWindowsWallpaper]::SystemParametersInfo(20, 0, $wallpaper, 3)

$accentAbgr = ConvertTo-Abgr $HotPink
$dwm = 'HKCU:\Software\Microsoft\Windows\DWM'
Set-Value $dwm 'AccentColor'              ([uint32]$accentAbgr) 'DWord'
Set-Value $dwm 'AccentColorInactive'      ([uint32]$accentAbgr) 'DWord'
Set-Value $dwm 'ColorizationColor'        $Colorization 'DWord'
Set-Value $dwm 'ColorizationAfterglow'    $Colorization 'DWord'
Set-Value $dwm 'ColorPrevalence'          1 'DWord'
Set-Value $dwm 'EnableWindowColorization' 1 'DWord'

$acc = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Accent'
if (Test-Path -LiteralPath $acc) {
  $palette = @(
    (Mix $HotPink '#FFFFFF' 0.75),
    (Mix $HotPink '#FFFFFF' 0.50),
    (Mix $HotPink '#FFFFFF' 0.25),
    $HotPink,
    (Mix $HotPink '#000000' 0.15),
    (Mix $HotPink '#000000' 0.30),
    (Mix $HotPink '#000000' 0.45),
    $HotPink
  )
  $bytes = New-Object byte[] 32
  for ($i = 0; $i -lt 8; $i++) {
    $b = [BitConverter]::GetBytes([uint32](ConvertTo-Abgr $palette[$i]))
    [Array]::Copy($b, 0, $bytes, $i * 4, 4)
  }
  Set-Value $acc 'AccentPalette'   $bytes 'Binary'
  Set-Value $acc 'StartColorMenu'  ([uint32]$accentAbgr) 'DWord'
  Set-Value $acc 'AccentColorMenu' ([uint32]$accentAbgr) 'DWord'
}

$pers = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
Set-Value $pers 'AppsUseLightTheme'    1 'DWord'
Set-Value $pers 'SystemUsesLightTheme' 1 'DWord'
Log ('  accent ABGR = 0x{0:X8}' -f $accentAbgr)

# ------------------------------------------------------------ 6. cursors -----
Step '6/10  Recoloring the stock Windows cursors pink'

$cursorScript = Join-Path $ToolsDir 'New-PinkCursors.ps1'
if (Test-Path -LiteralPath $cursorScript) {
  $cursorDir = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Cursors\Pink Windows'
  & $cursorScript -OutDir $cursorDir -Apply -ContactSheet '' | Out-Null
  Log ('  cursors -> ' + $cursorDir)
} else {
  Warn '  New-PinkCursors.ps1 not found - skipping cursors'
}

# ------------------------------------------------------ 7. Command Prompt ---
Step '7/10  Recoloring the Command Prompt'

$scheme = [ordered]@{
  name                = 'Pink Bubblegum'
  background          = '#7A2358'
  foreground          = '#FFD6EA'
  cursorColor         = '#FF4FA3'
  selectionBackground = '#A33A72'
  black               = '#7A2358'
  red                 = '#FF5C8A'
  green               = '#5BE3A6'
  yellow              = '#FFD166'
  blue                = '#7AA2FF'
  purple              = '#FF4FA3'
  cyan                = '#63E6E2'
  white               = '#FFD6EA'
  brightBlack         = '#7A5A6A'
  brightRed           = '#FF8FB8'
  brightGreen         = '#8FF5C8'
  brightYellow        = '#FFE49A'
  brightBlue          = '#A9C4FF'
  brightPurple        = '#FF8FC4'
  brightCyan          = '#A6F5F2'
  brightWhite         = '#FFFFFF'
}

$wtSettings = Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json'
if (Test-Path -LiteralPath $wtSettings) {
  Backup-File $wtSettings
  try {
    $wt = ConvertFrom-Jsonc (Get-Content -LiteralPath $wtSettings -Raw)

    $schemes = @($wt.schemes)
    $existing = $schemes | Where-Object { $_.name -eq 'Pink Bubblegum' } | Select-Object -First 1
    if ($existing) {
      foreach ($k in $scheme.Keys) { $existing | Add-Member -NotePropertyName $k -NotePropertyValue $scheme[$k] -Force }
    } else {
      $newScheme = [pscustomobject]$scheme
      $wt.schemes = @($schemes) + $newScheme
    }

    $profiles = @($wt.profiles.list)
    $cmd = $profiles | Where-Object { ([string]$_.guid).ToLower() -eq $CmdProfileGuid } | Select-Object -First 1
    if (-not $cmd) {
      $cmd = [pscustomobject]@{
        commandline = '%SystemRoot%\System32\cmd.exe'
        guid        = $CmdProfileGuid
        hidden      = $false
        name        = 'Command Prompt'
      }
      $wt.profiles.list = @($profiles) + $cmd
      $profiles = @($wt.profiles.list)
      $cmd = $profiles | Where-Object { ([string]$_.guid).ToLower() -eq $CmdProfileGuid } | Select-Object -First 1
    }
    $cmd | Add-Member -NotePropertyName 'colorScheme' -NotePropertyValue 'Pink Bubblegum' -Force
    $cmd | Add-Member -NotePropertyName 'font' -NotePropertyValue ([pscustomobject]@{ face = 'Consolas'; size = 11 }) -Force

    Save-Json $wtSettings $wt
    Log '  Windows Terminal: Pink Bubblegum scheme applied to Command Prompt'
  } catch {
    Warn ('  could not update Windows Terminal settings: ' + $_.Exception.Message)
  }
} else {
  Log '  Windows Terminal not found - skipping (conhost fallback will be used)'
}

# conhost fallback so cmd.exe is pink even outside Windows Terminal
$conhost = 'HKCU:\Console\%SystemRoot%_system32_cmd.exe'
New-Item -Path $conhost -Force | Out-Null
$conhostTable = [ordered]@{
  'ColorTable00' = '#7A2358'
  'ColorTable01' = '#FF5C8A'
  'ColorTable02' = '#5BE3A6'
  'ColorTable03' = '#FFD166'
  'ColorTable04' = '#7AA2FF'
  'ColorTable05' = '#FF4FA3'
  'ColorTable06' = '#63E6E2'
  'ColorTable07' = '#FFD6EA'
  'ColorTable08' = '#7A5A6A'
  'ColorTable09' = '#FF8FB8'
  'ColorTable10' = '#8FF5C8'
  'ColorTable11' = '#FFE49A'
  'ColorTable12' = '#A9C4FF'
  'ColorTable13' = '#FF8FC4'
  'ColorTable14' = '#A6F5F2'
  'ColorTable15' = '#FFFFFF'
}
foreach ($name in $conhostTable.Keys) {
  Set-Value $conhost $name ([uint32](ConvertTo-Bgr $conhostTable[$name])) 'DWord'
}
Set-Value $conhost 'ScreenColors' 7 'DWord'
Set-Value $conhost 'PopupColors' 245 'DWord'
Set-Value $conhost 'FaceName' 'Consolas' 'String'
Set-Value $conhost 'FontFamily' 54 'DWord'
Set-Value $conhost 'FontWeight' 400 'DWord'
Set-Value $conhost 'FontSize' 1179648 'DWord'
Set-Value $conhost 'CursorSize' 25 'DWord'
Set-Value $conhost 'QuickEdit' 1 'DWord'
Set-Value $conhost 'InsertMode' 1 'DWord'
Log '  conhost: pink palette written for cmd.exe'

# ------------------------------------------------------------- 8. OpenCode ---
Step '8/10  Applying the OpenCode pink theme'

$ocDir = Join-Path $env:USERPROFILE '.config\opencode'
$ocThemes = Join-Path $ocDir 'themes'
$ocThemeSrc = Join-Path $RepoRoot 'terminal\pink-bubblegum.opencode-theme.json'
$ocCli = Join-Path $ocDir 'cli.json'

New-Item -ItemType Directory -Force -Path $ocThemes | Out-Null
Copy-Item -LiteralPath $ocThemeSrc -Destination (Join-Path $ocThemes 'pink-bubblegum.json') -Force

if (Test-Path -LiteralPath $ocCli) {
  Backup-File $ocCli
  try {
    $cli = ConvertFrom-Jsonc (Get-Content -LiteralPath $ocCli -Raw)
  } catch {
    $cli = [pscustomobject]@{}
  }
} else {
  $cli = [pscustomobject]@{}
}
$cli | Add-Member -NotePropertyName '$schema' -NotePropertyValue 'https://opencode.ai/v2/cli.json' -Force
$cli | Add-Member -NotePropertyName 'theme' -NotePropertyValue ([pscustomobject]@{ name = 'pink-bubblegum'; mode = 'light' }) -Force
Save-Json $ocCli $cli
Log '  OpenCode theme installed (restart OpenCode to see it)'

# ------------------------------------------------------- 9. restart engine ---
Step '9/10  Restarting Windhawk and the shell'

$svc = Get-Service -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq 'Windhawk' -or $_.DisplayName -like 'Windhawk*' } | Select-Object -First 1
if ($svc) {
  try {
    if ($svc.Status -eq 'Stopped') { Start-Service -Name $svc.Name }
    Restart-Service -Name $svc.Name -Force
    Start-Sleep -Seconds 3
    Log ('  service ' + $svc.Name + ': ' + (Get-Service $svc.Name).Status)
  } catch {
    Warn ('  service restart failed: ' + $_.Exception.Message)
  }
} else {
  Warn '  Windhawk service not found'
}

if (-not $NoShellRestart) {
  foreach ($name in @('StartMenuExperienceHost', 'ShellExperienceHost', 'SearchHost', 'SearchApp', 'ShellHost')) {
    Get-Process -Name $name -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  }
  Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
  Start-Sleep -Seconds 2
  if (-not (Get-Process -Name explorer -ErrorAction SilentlyContinue)) {
    Start-Process explorer.exe
  }
  Log '  shell restarted'
} else {
  Log '  shell restart skipped (-NoShellRestart)'
}

# --------------------------------------------------------- 10. verification ---
Step '10/10  Verification'

foreach ($id in $modIds) {
  $key = 'HKLM:\SOFTWARE\Windhawk\Engine\Mods\' + $id
  $dll = (Get-ItemProperty -Path $key -ErrorAction SilentlyContinue).LibraryFileName
  $exists = $false
  if ($dll) { $exists = Test-Path -LiteralPath (Join-Path $Mods64 $dll) }
  Log ('  mod ' + $id + ' -> ' + $dll + ' [' + $(if ($exists) { 'ok' } else { 'MISSING' }) + ']')
}

$d = Get-ItemProperty $dwm
Log ('  AccentColor=0x{0:X8}  ColorizationColor=0x{1:X8}' -f ([uint32]$d.AccentColor), ([uint32]$d.ColorizationColor))
Log ('  theme=' + (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes').CurrentTheme)
Log ('  wallpaper=' + (Get-ItemProperty $desk).WallPaper)

$cur = Get-ItemProperty 'HKCU:\Control Panel\Cursors' -ErrorAction SilentlyContinue
$curArrow = $cur.Arrow
$curOk = $curArrow -and (Test-Path -LiteralPath $curArrow)
Log ('  cursor scheme=' + $cur.'(default)' + ' [' + $(if ($curOk) { 'ok' } else { 'MISSING' }) + ']')

Log ''
Log 'Pink Windows is installed.'
Log ('Log file: ' + $LogPath)
Log 'If the taskbar or Start menu still looks default, sign out and back in once.'
