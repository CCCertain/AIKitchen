@echo off
setlocal
chcp 65001 > nul
py -3 -c "import sys; raise SystemExit(sys.version_info < (3, 10))" > nul 2>&1
if not errorlevel 1 (
  py -3 -X utf8 "%~dp0server.py" --open
) else (
  python -X utf8 "%~dp0server.py" --open
)
if errorlevel 1 pause
