@echo off
rem double-click once, after entering your Blizzard keys in the addon's settings
rem run it with "remove" to stop
if /i "%~1"=="remove" (
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0auction-data.ps1" -Remove
) else (
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0auction-data.ps1" -Setup
)
pause
