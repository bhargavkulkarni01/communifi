@echo off
rem Double-click launcher for start.ps1 (bypasses the PowerShell execution policy for this run only).
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0start.ps1" %*
