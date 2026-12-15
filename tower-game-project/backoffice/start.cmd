@echo off
rem Tower backoffice: opens http://127.0.0.1:8765 in your browser. Close this window to stop it.
cd /d "%~dp0"
python server.py --open
pause
