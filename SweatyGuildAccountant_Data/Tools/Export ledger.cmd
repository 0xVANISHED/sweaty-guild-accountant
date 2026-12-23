@echo off
rem double-click to turn the saved ledger into spreadsheets
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0export-ledger.ps1"
pause
