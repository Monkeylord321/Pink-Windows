@echo off
setlocal
title Pink Windows uninstaller
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Uninstall-PinkWindows.ps1" %*
echo.
pause
