@echo off
rem Builds build\StandGame-<commit>.zip for playtesting. See docs\playtest-builds.md.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\build_windows.ps1" %*
if errorlevel 1 (echo. & echo Build FAILED. Scroll up for the error.) else (explorer "%~dp0build")
pause
