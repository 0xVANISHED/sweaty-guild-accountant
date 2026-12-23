@echo off
rem double-click to fetch the newest auction data now, instead of within 30 minutes
rem then click "Get new auction data" in the addon's window
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0auction-data.ps1"
pause
