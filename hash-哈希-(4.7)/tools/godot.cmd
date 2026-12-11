@echo off
rem Generic Godot launcher for Windows (cmd / PowerShell / double-click).
rem Forwards everything to godot.ps1 sitting next to this file, bypassing
rem the execution policy so it works on a fresh machine without setup.
rem
rem   tools\godot.cmd --headless --script res://tests/test_rules.gd
rem   tools\godot.cmd res://scenes/Main.tscn -- --endless
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0godot.ps1" %*
exit /b %ERRORLEVEL%
