@echo off
rem afterwards, click "Get new auction data" in the addon's window
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0auction-data.ps1"
pause
