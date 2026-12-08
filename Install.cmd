@echo off
setlocal
title Pink Windows installer
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install-PinkWindows.ps1" %*
echo.
pause
