@echo off
setlocal
cd /d "%~dp0"
python -u tools\train_imitation.py
pause
