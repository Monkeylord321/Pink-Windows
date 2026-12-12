#requires -Version 5.1
<#
.SYNOPSIS
  Removes Pink Windows and restores the settings that were backed up at install.

.DESCRIPTION
  Deletes the four Windhawk styler mods, restores the registry backups taken by
  the installer (including the previous cursor scheme), restores Windows
  Terminal / OpenCode config backups, and restarts the Windhawk service and
  shell.

  Self-elevates: run it normally and accept the single UAC prompt.
#>
[CmdletBinding()]
param(
  [switch]$NoShellRestart
)

$ErrorActionPreference = 'Stop'

$Root      = Join-Path $env:ProgramData 'PinkWindows'
$BackupDir = Join-Path $Root 'backup'
$LogPath   = Join-Path $Root 'uninstall.log'
$Mods64    = Join-Path $env:ProgramData 'Windhawk\Engine\Mods\64'
$ModsSource = Join-Path $env:ProgramData 'Windhawk\ModsSource'
$ModIds    = @(
  'windows-11-taskbar-styler',
  'windows-11-start-menu-styler',
  'windows-11-notification-center-styler',
  'windows-11-settings-styler'
)

New-Item -ItemType Directory -Force -Path $Root | Out-Null
Remove-Item $LogPath -ErrorAction SilentlyContinue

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

$identity  = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
$isAdmin   = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

if (-not $isAdmin) {
  Write-Host 'Pink Windows uninstall needs administrator rights. Asking for elevation...' -ForegroundColor Magenta
  $argLine = '-NoProfile -NoExit -ExecutionPolicy Bypass -File "' + $PSCommandPath + '"'
  if ($NoShellRestart) { $argLine += ' -NoShellRestart' }
  try {
    Start-Process -FilePath 'powershell.exe' -ArgumentList $argLine -Verb RunAs -Wait | Out-Null
  } catch {
    Write-Host 'Elevation was cancelled. Nothing was changed.' -ForegroundColor Red
  }
  exit
}

Log 'Pink Windows uninstaller'

# ------------------------------------------------------- remove styler mods ---
Step 'Removing Windhawk styler mods'
foreach ($id in $ModIds) {
  $key = 'HKLM:\SOFTWARE\Windhawk\Engine\Mods\' + $id
  if (Test-Path -LiteralPath $key) {
    Remove-Item -Path $key -Recurse -Force
    Log ('  removed registry key: ' + $id)
  }
  foreach ($file in @($id + '_pink.dll', $id + '.dll')) {
    $p = Join-Path $Mods64 $file
    if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force; Log ('  removed ' + $file) }
  }
  $src = Join-Path $ModsSource ($id + '.wh.cpp')
  if (Test-Path -LiteralPath $src) { Remove-Item -LiteralPath $src -Force; Log ('  removed source: ' + $id) }
}

# --------------------------------------------------------- restore registry ---
Step 'Restoring registry backups'
$map = @(
  @{ File = 'dwm.reg';           Reg = 'HKCU\Software\Microsoft\Windows\DWM' },
  @{ File = 'accent.reg';        Reg = 'HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Accent' },
  @{ File = 'desktop.reg';       Reg = 'HKCU\Control Panel\Desktop' },
  @{ File = 'personalize.reg';   Reg = 'HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' },
  @{ File = 'cursors.reg';       Reg = 'HKCU\Control Panel\Cursors' },
  @{ File = 'conhost-cmd.reg';   Reg = 'HKCU\Console\%SystemRoot%_system32_cmd.exe' },
  @{ File = 'windhawk-mods.reg'; Reg = 'HKLM\SOFTWARE\Windhawk\Engine\Mods' }
)
foreach ($m in $map) {
  $f = Join-Path $BackupDir $m.File
  if (Test-Path -LiteralPath $f) {
    $null = & reg.exe import $f 2>&1
    if ($LASTEXITCODE -eq 0) { Log ('  restored ' + $m.File) } else { Warn ('  failed to import ' + $m.File) }
  } else {
    Log ('  no backup for ' + $m.File)
  }
}

# If the cursor backup was missing or points at deleted files, fall back to
# the stock Windows Aero scheme so the pointer never becomes invisible.
$curKey = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Control Panel\Cursors', $true)
if ($curKey) {
  $arrow = $curKey.GetValue('Arrow')
  if (-not $arrow -or -not (Test-Path -LiteralPath $arrow)) {
    $fallback = [ordered]@{
      Arrow = 'aero_arrow.cur'; Help = 'aero_helpsel.cur'; AppStarting = 'aero_working.ani'
      Wait = 'aero_busy.ani'; Crosshair = ''; IBeam = ''; NWPen = 'aero_pen.cur'
      No = 'aero_unavail.cur'; SizeNS = 'aero_ns.cur'; SizeWE = 'aero_ew.cur'
      SizeNWSE = 'aero_nwse.cur'; SizeNESW = 'aero_nesw.cur'; SizeAll = 'aero_move.cur'
      UpArrow = 'aero_up.cur'; Hand = 'aero_link.cur'; Pin = 'aero_pin.cur'
      Person = 'aero_person.cur'
    }
    foreach ($name in $fallback.Keys) {
      $file = $fallback[$name]
      $value = if ($file) { Join-Path $env:WINDIR ('Cursors\' + $file) } else { '' }
      $curKey.SetValue($name, $value, [Microsoft.Win32.RegistryValueKind]::String)
    }
    $curKey.SetValue('', 'Windows Aero', [Microsoft.Win32.RegistryValueKind]::String)
    Log '  previous cursor scheme unavailable - restored Windows Aero'
  }
  $curKey.Close()
}

# ------------------------------------------------------------ restore files ---
Step 'Restoring Windows Terminal and OpenCode config'
$wtSettings = Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json'
if (Test-Path -LiteralPath ($wtSettings + '.pink.bak')) {
  Copy-Item -LiteralPath ($wtSettings + '.pink.bak') -Destination $wtSettings -Force
  Remove-Item -LiteralPath ($wtSettings + '.pink.bak') -Force
  Log '  Windows Terminal settings restored'
}

$ocDir = Join-Path $env:USERPROFILE '.config\opencode'
$ocCli = Join-Path $ocDir 'cli.json'
if (Test-Path -LiteralPath ($ocCli + '.pink.bak')) {
  Copy-Item -LiteralPath ($ocCli + '.pink.bak') -Destination $ocCli -Force
  Remove-Item -LiteralPath ($ocCli + '.pink.bak') -Force
  Log '  OpenCode cli.json restored'
}
$ocTheme = Join-Path $ocDir 'themes\pink-bubblegum.json'
if (Test-Path -LiteralPath $ocTheme) { Remove-Item -LiteralPath $ocTheme -Force; Log '  OpenCode theme removed' }

$themeFile = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Themes\Pink Windows.theme'
if (Test-Path -LiteralPath $themeFile) { Remove-Item -LiteralPath $themeFile -Force; Log '  Pink Windows theme file removed' }

# Re-apply the restored wallpaper value (registry import alone does not repaint).
$desk = Get-ItemProperty 'HKCU:\Control Panel\Desktop' -ErrorAction SilentlyContinue
if ($desk -and $desk.WallPaper -and (Test-Path -LiteralPath $desk.WallPaper)) {
  Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class PinkWindowsUnwall {
    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    public static extern int SystemParametersInfo(int uAction, int uParam, string lpvParam, int fuWinIni);
    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool SystemParametersInfo(uint uiAction, uint uiParam, IntPtr pvParam, uint fWinIni);
}
'@
  $null = [PinkWindowsUnwall]::SystemParametersInfo(20, 0, $desk.WallPaper, 3)
  Log '  wallpaper restored'
}

# Re-apply the restored cursor scheme so the change takes effect immediately.
$null = [PinkWindowsUnwall]::SystemParametersInfo([uint32]0x0057, [uint32]0, [IntPtr]::Zero, [uint32]3)
Log '  cursor scheme re-applied'

$cursorDir = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Cursors\Pink Windows'
if (Test-Path -LiteralPath $cursorDir) {
  Remove-Item -LiteralPath $cursorDir -Recurse -Force
  Log '  pink cursor files removed'
}

# --------------------------------------------------------------- restart ------
Step 'Restarting Windhawk and the shell'
$svc = Get-Service -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq 'Windhawk' -or $_.DisplayName -like 'Windhawk*' } | Select-Object -First 1
if ($svc) {
  try {
    Restart-Service -Name $svc.Name -Force
    Start-Sleep -Seconds 2
    Log ('  service ' + $svc.Name + ': ' + (Get-Service $svc.Name).Status)
  } catch {
    Warn ('  service restart failed: ' + $_.Exception.Message)
  }
}

if (-not $NoShellRestart) {
  foreach ($name in @('StartMenuExperienceHost', 'ShellExperienceHost', 'SearchHost', 'SearchApp', 'ShellHost')) {
    Get-Process -Name $name -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  }
  Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
  Start-Sleep -Seconds 2
  if (-not (Get-Process -Name explorer -ErrorAction SilentlyContinue)) { Start-Process explorer.exe }
  Log '  shell restarted'
}

Log ''
Log 'Pink Windows has been removed. Windhawk itself was left installed.'
Log 'Log file: ' + $LogPath
