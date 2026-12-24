@echo off
cd /d "%~dp0"
python tools\studio\server.py
if errorlevel 1 pause
