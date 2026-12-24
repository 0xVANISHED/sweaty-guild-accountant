@echo off
rem enter your Blizzard keys in the addon's settings first
if /i "%~1"=="remove" (
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0auction-data.ps1" -Remove
) else (
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0auction-data.ps1" -Setup
)
pause
