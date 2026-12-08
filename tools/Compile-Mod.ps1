#requires -Version 5.1
<#
.SYNOPSIS
  Compiles a Windhawk .wh.cpp mod with the compiler bundled with Windhawk.

.DESCRIPTION
  Windhawk's offline installer ships a full clang/mingw toolchain under
  "C:\Program Files\Windhawk\Compiler" plus the engine import library under
  "C:\Program Files\Windhawk\Engine\<version>\64\windhawk.lib". This helper
  locates both automatically, so it keeps working after Windhawk updates.

.PARAMETER Source
  Path to the .wh.cpp file.

.PARAMETER Id
  Windhawk mod id (used for the WH_MOD_ID macro).

.PARAMETER Version
  Mod version (used for the WH_MOD_VERSION macro).

.PARAMETER Out
  Output DLL path.

.PARAMETER CompilerOptions
  Optional Windhawk @compilerOptions string. If omitted, it is read from the
  mod source header.
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)][string]$Source,
  [Parameter(Mandatory = $true)][string]$Id,
  [Parameter(Mandatory = $true)][string]$Version,
  [Parameter(Mandatory = $true)][string]$Out,
  [string]$CompilerOptions = ''
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $Source)) { throw "Source not found: $Source" }

$windhawk = Join-Path $env:ProgramFiles 'Windhawk'
$compiler = Join-Path $windhawk 'Compiler'
$clang    = Join-Path $compiler 'bin\clang++.exe'
$include  = Join-Path $compiler 'include'
$libDir   = Join-Path $compiler 'x86_64-w64-mingw32\lib'

if (-not (Test-Path -LiteralPath $clang)) {
  throw "Windhawk compiler not found: $clang`nInstall Windhawk with the offline installer first."
}
if (-not (Test-Path -LiteralPath (Join-Path $include 'windhawk_api.h'))) {
  throw "windhawk_api.h not found under $include"
}

# Find the newest engine import library (Engine\<version>\64\windhawk.lib).
$libs = @(Get-ChildItem -LiteralPath (Join-Path $windhawk 'Engine') -Recurse -Filter 'windhawk.lib' -ErrorAction SilentlyContinue |
  Where-Object { $_.FullName -match '\\64\\windhawk\.lib$' })

if ($libs.Count -eq 0) { throw "windhawk.lib not found under $windhawk\Engine" }

$lib = $libs |
  Sort-Object {
    $dir = Split-Path $_.DirectoryName -Parent
    $name = Split-Path $dir -Leaf
    try { [version]$name } catch { [version]'0.0.0' }
  } |
  Select-Object -Last 1 -ExpandProperty FullName

if (-not $CompilerOptions) {
  $headerLine = Get-Content -LiteralPath $Source -TotalCount 40 |
    Where-Object { $_ -match '@compilerOptions\s+(.+)$' } |
    Select-Object -First 1
  if ($headerLine) {
    $CompilerOptions = [regex]::Match($headerLine, '@compilerOptions\s+(.+)$').Groups[1].Value
  }
}

$linkLibs = @()
foreach ($token in ($CompilerOptions -split '\s+')) {
  if ($token -match '^-l(.+)$') { $linkLibs += $Matches[1] }
}

$defs = Join-Path $env:TEMP ("pink-windows-defs-{0}.h" -f ($Id -replace '[^A-Za-z0-9_.-]', '_'))
$defsText = @"
#define WH_MOD_ID L"$Id"
#define WH_MOD_VERSION L"$Version"
"@
[IO.File]::WriteAllText($defs, $defsText, (New-Object Text.ASCIIEncoding))

$outDir = Split-Path -Parent $Out
if ($outDir -and -not (Test-Path -LiteralPath $outDir)) {
  New-Item -ItemType Directory -Force -Path $outDir | Out-Null
}

$clangArgs = @(
  '-x', 'c++', '-std=c++23', '-target', 'x86_64-w64-mingw32',
  '-DUNICODE', '-D_UNICODE', '-DWINVER=0x0A00', '-D_WIN32_WINNT=0x0A00', '-D_WIN32_IE=0x0A00',
  '-DNTDDI_VERSION=0x0A000008', '-D__USE_MINGW_ANSI_STDIO=0', '-DWH_MOD',
  '-include', $defs, '-include', 'windhawk_api.h',
  '-Wno-pragma-pack', '-Wno-pragma-system-header-outside-header',
  '-I', $include,
  '-shared', '-O2', '-s', '-Wl,--export-all-symbols',
  '-o', $Out, $Source,
  '-x', 'none', $lib,
  '-L', $libDir
)

foreach ($l in $linkLibs) { $clangArgs += "-l$l" }

Write-Host ("  compiling {0} ..." -f (Split-Path $Source -Leaf))
$output = & $clang @clangArgs 2>&1
if ($LASTEXITCODE -ne 0) {
  $output | Select-Object -Last 30 | ForEach-Object { Write-Host $_ }
  throw "Compilation failed with exit code $LASTEXITCODE"
}
if (-not (Test-Path -LiteralPath $Out)) { throw "Compiler reported success but output is missing: $Out" }

Write-Host ("  built {0} ({1:N0} bytes)" -f (Split-Path $Out -Leaf), (Get-Item -LiteralPath $Out).Length)
