@echo off
setlocal
set "editor=%LOCALAPPDATA%\Programs\Godot\4.8-stable\Godot_v4.8-stable_win64.exe"
if not exist "%editor%" (
  echo Open godot\project.godot in Godot 4.8 stable.
  pause
  exit /b 1
)
start "" "%editor%" --editor --path "%~dp0godot"
