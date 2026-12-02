@echo off
setlocal
chcp 65001 > nul
set PYTHONIOENCODING=utf-8
py -3 -c "import sys; raise SystemExit(sys.version_info < (3, 10))" > nul 2>&1
if not errorlevel 1 (
    py -3 "%~dp0run_demo.py"
) else (
    echo Please install Python 3.10 or newer and run run_demo.py in PyCharm.
)
pause
