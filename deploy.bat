@echo off
rem Copies GearScoreTBCClassic into the local WoW Forever and/or Anniversary AddOns folder.
rem Double-click for a menu, or run: deploy.bat forever ^| anniversary ^| both
setlocal
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\deploy.ps1" %*
echo.
pause
