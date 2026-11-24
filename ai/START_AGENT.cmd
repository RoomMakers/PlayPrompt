@echo off
setlocal
cd /d "%~dp0"
chcp 65001 >nul
set PYTHONUTF8=1
rem Reuses the Python venv already set up for LUCID_Mirror. The agent needs no extra packages.
set PY=..\..\LUCID_Mirror\ai\.venv\Scripts\python.exe
if not exist "%PY%" (
  echo Run C:\processing\LUCID_Mirror\ai\SETUP_AI.cmd first.
  pause
  exit /b 1
)
"%PY%" agent_server.py
pause
