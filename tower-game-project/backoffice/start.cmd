@echo off
rem The Tower Studio's local helper (AI art jobs, smoke test, build files); opens the studio. Close this window to stop it.
cd /d "%~dp0"
python server.py --open
pause
