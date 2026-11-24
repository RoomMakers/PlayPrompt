@echo off
rem Starts the hand tracker and the scene agent, each in its own window.
cd /d "%~dp0"
start "HandVR hand tracker" cmd /c START_HAND.cmd
start "HandVR agent" cmd /c START_AGENT.cmd
