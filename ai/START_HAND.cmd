@echo off
setlocal
cd /d "%~dp0"
rem Reuses the Python venv already set up for LUCID_Mirror (mediapipe + opencv).
set PY=..\..\LUCID_Mirror\ai\.venv\Scripts\python.exe
if not exist "%PY%" (
  echo Run C:\processing\LUCID_Mirror\ai\SETUP_AI.cmd first.
  pause
  exit /b 1
)
"%PY%" hand_server.py
if errorlevel 1 pause
