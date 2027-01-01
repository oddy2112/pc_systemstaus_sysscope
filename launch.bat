@echo off
setlocal
cd /d "%~dp0"
title SysScope

where node >nul 2>&1
if errorlevel 1 (
  echo.
  echo   [SysScope] Node.js was not found on this PC.
  echo   Run  install.bat  first ^(it installs Node.js for you^), then launch again.
  echo.
  pause
  exit /b 1
)

echo Starting SysScope collector...
start "SysScope server - leave this open" /min cmd /c "node server.js"

echo Waiting for the collector...
powershell -NoProfile -Command "for($i=0;$i -lt 40;$i++){ try{ Invoke-RestMethod 'http://127.0.0.1:8917/api/health' -TimeoutSec 1 ^| Out-Null; exit 0 }catch{ Start-Sleep -Milliseconds 500 } }; exit 1"
if errorlevel 1 (
  echo.
  echo   [SysScope] The collector did not start. Is port 8917 already in use?
  echo   Try:  set PORT=8920 ^&^& node server.js   then open http://127.0.0.1:8920/
  echo.
  pause
  exit /b 1
)

start "" "http://127.0.0.1:8917/"
echo.
echo   SysScope is running at http://127.0.0.1:8917/
echo   Close the "SysScope server" window when you are done.
echo.
pause
