@echo off
setlocal
cd /d "%~dp0"
title SysScope Installer

echo ============================================
echo   SysScope installer - checks Node.js
echo ============================================
echo.

where node >nul 2>&1
if not errorlevel 1 (
  echo   [OK] Node.js is already installed:
  node --version
  echo.
  echo   You are ready - double-click  launch.bat  to start SysScope.
  pause
  exit /b 0
)

echo   Node.js not found. Installing Node.js LTS via winget...
where winget >nul 2>&1
if errorlevel 1 (
  echo   [!!] winget was not found either. Opening the Node.js download page...
  start "" "https://nodejs.org/en/download"
  echo   Install Node.js LTS from that page, then run install.bat again.
  pause
  exit /b 1
)

winget install --id OpenJS.NodeJS.LTS -e --accept-package-agreements --accept-source-agreements
echo.
echo   If the install above succeeded, CLOSE this window, open a NEW
echo   terminal ^(so PATH refreshes^), then double-click launch.bat.
echo.
pause
