@echo off
rem Safe mode: runs the game with the simpler OpenGL renderer and a log window.
rem Put this file in the same folder as StandGame.exe.
cd /d "%~dp0"
StandGame.console.exe --rendering-method gl_compatibility --rendering-driver opengl3
echo.
echo Game closed (exit code %errorlevel%). Screenshot this window if it crashed.
pause
