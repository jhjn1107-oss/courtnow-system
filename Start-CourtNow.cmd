@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0projects\courtnow_ai\Start-Exhibition.ps1"
if errorlevel 1 pause
