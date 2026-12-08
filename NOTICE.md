# Third-party notices

Pink Windows bundles or derives from the following projects.

## Windhawk

- Project: https://github.com/ramensoftware/windhawk
- Author: Ramen Software / m417z
- License: GNU General Public License v3.0

The installer downloads the official Windhawk offline package at install time.
No Windhawk binaries are stored in this repository.

## Windhawk styler mods

The files in `mods/` are unmodified copies of the upstream mod sources:

| File | Upstream author | License |
| --- | --- | --- |
| `windows-11-taskbar-styler.wh.cpp` | m417z | GPL-3.0 |
| `windows-11-start-menu-styler.wh.cpp` | m417z | GPL-3.0 |
| `windows-11-notification-center-styler.wh.cpp` | m417z | GPL-3.0 |
| `windows-11-settings-styler.wh.cpp` | m417z | GPL-3.0 |

Upstream: https://github.com/ramensoftware/windhawk-mods

Each source file keeps its original copyright and license header.

## Microsoft

Windows, Windows Terminal, and the Windows 11 shell are properties of
Microsoft Corporation. This project only changes user-facing settings and uses
documented Windhawk extension points; it does not redistribute Microsoft
binaries.

## OpenCode

The theme in `terminal/pink-bubblegum.opencode-theme.json` targets OpenCode
(https://opencode.ai). OpenCode is a separate project with its own license.
