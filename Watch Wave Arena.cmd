@echo off
setlocal
set "editor=%LOCALAPPDATA%\Programs\Godot\4.8-stable\Godot_v4.8-stable_win64.exe"
if defined GODOT set "editor=%GODOT%"
if not exist "%editor%" (
  where godot.exe >nul 2>&1
  if errorlevel 1 (
    echo Install Godot 4.8 stable or set GODOT to its executable path.
    pause
    exit /b 1
  )
  set "editor=godot.exe"
)
"%editor%" --headless --path "%~dp0godot" --import
if errorlevel 1 goto error
"%editor%" --path "%~dp0godot" --script res://tools/wave_arena_demo.gd -- replay "%~dp0docs\arena\wave10"
if not errorlevel 1 exit /b 0
:error
echo Replay failed. Check that you are using Godot 4.8 stable.
pause
exit /b 1
