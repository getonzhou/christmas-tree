@echo off
cd /d "%~dp0"
if exist "%ProgramFiles%\nodejs\node.exe" set "PATH=%ProgramFiles%\nodejs;%PATH%"
where node >nul 2>nul
if errorlevel 1 (
  powershell.exe -NoProfile -File "%~dp0start-local.ps1"
) else (
  node server.js
)
pause
