@echo off
setlocal
set "editor=%LOCALAPPDATA%\Programs\Godot\4.8-stable\Godot_v4.8-stable_win64.exe"
if not exist "%editor%" (
  echo Install Godot 4.8 stable or open godot\project.godot in the editor.
  pause
  exit /b 1
)
set "needs_import="
for %%A in (wanderer strider kestrel warden) do if not exist "%~dp0godot\.godot\imported\%%A.glb-*.scn" set "needs_import=1"
for %%A in (cloud_light twill_normal brushed_roughness) do if not exist "%~dp0godot\.godot\imported\%%A.png-*.ctex" set "needs_import=1"
for %%A in ("%~dp0godot\art\fonts\*.ttf") do if not exist "%~dp0godot\.godot\imported\%%~nxA-*.fontdata" set "needs_import=1"
for %%A in ("%~dp0godot\audio\*.wav") do if not exist "%~dp0godot\.godot\imported\%%~nxA-*.sample" set "needs_import=1"
for %%A in ("%~dp0godot\audio\*.ogg") do if not exist "%~dp0godot\.godot\imported\%%~nxA-*.oggvorbisstr" set "needs_import=1"
rem Replacing a clip keeps the same cache filename. Check Godot's source hashes too.
set "audio_project=%~dp0godot"
if not defined needs_import (
  powershell.exe -NoProfile -NonInteractive -Command ^
    "$ErrorActionPreference = 'Stop'; Set-Location -LiteralPath $env:audio_project;" ^
    "foreach ($clip in Get-ChildItem -LiteralPath audio -File) {" ^
    "  if ($clip.Extension -notin '.wav', '.ogg') { continue }" ^
    "  $hash = (Get-FileHash -LiteralPath $clip.FullName -Algorithm MD5).Hash;" ^
    "  $source = Get-Content -Path ('.godot/imported/' + $clip.Name + '-*.md5') -TotalCount 1;" ^
    "  if (!$source -or $source -notmatch $hash) { exit 1 }" ^
    "}"
  if errorlevel 1 set "needs_import=1"
)
if defined needs_import (
  "%editor%" --headless --path "%~dp0godot" --import
  if errorlevel 1 exit /b 1
)
start "" "%editor%" --path "%~dp0godot"
